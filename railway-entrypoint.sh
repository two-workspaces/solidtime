#!/bin/sh
# Railway wrapper for solidtime. One image runs as three services, picked by SOLIDTIME_ROLE:
#   web        migrations, first owner, then Laravel Octane (FrankenPHP) on $PORT
#   worker     the database queue (invitation mails, project time totals)
#   scheduler  Laravel's scheduler, once a minute (reminders, cleanup)
# Anything misconfigured shows a page (web) or idles with the reason in the log (others)
# instead of crash-looping.
set -u
ROLE="${SOLIDTIME_ROLE:-web}"
APP=/var/www/html
SHARE=/usr/local/share/railway
KEYS="$APP/storage/app/.railway"

as_app() { setpriv --reuid=1000 --regid=1000 --clear-groups -- "$@"; }

notice() {
  echo "solidtime ($ROLE): $1" >&2
  if [ "$ROLE" = web ]; then
    export RAILWAY_NOTICE="$1"
    exec setpriv --reuid=1000 --regid=1000 --clear-groups -- php -S "0.0.0.0:${PORT:-8000}" "$SHARE/railway-notice.php"
  fi
  # Idle without exiting: a restart loop would hide the reason and count as failed deploys.
  trap 'exit 0' TERM INT
  while :; do sleep 3600 & wait $!; done
}

case "$ROLE" in web|worker|scheduler) ;; *) ROLE=web; notice "SOLIDTIME_ROLE must be web, worker or scheduler (got \"${SOLIDTIME_ROLE}\")." ;; esac

# Memory: under these limits the service is OOM-killed mid-request (measured on Railway).
MIN_MB=400; [ "$ROLE" = web ] || MIN_MB=200
if [ -r /sys/fs/cgroup/memory.max ]; then
  max=$(cat /sys/fs/cgroup/memory.max)
  if [ "$max" != max ] && [ "$max" -lt $((MIN_MB * 1024 * 1024)) ]; then
    notice "This service has $((max / 1024 / 1024)) MB of memory; solidtime's $ROLE needs at least $MIN_MB MB. Raise it in Settings > Resources (Free plan services get 512 MB)."
  fi
fi

# Shared settings every role checks.
php "$SHARE/railway-wait.php" key || notice "APP_KEY must be \"base64:\" followed by 32 random bytes in base64 (the template generates one). Changing it later signs everyone out and breaks encrypted data."
case "${APP_URL:-}" in https://*|http://*) ;; *) notice "APP_URL must be the public address with https://, e.g. https://\${{RAILWAY_PUBLIC_DOMAIN}} (got \"${APP_URL:-}\")." ;; esac
for v in DB_HOST DB_DATABASE DB_USERNAME DB_PASSWORD; do
  eval "val=\${$v:-}"
  [ -n "$val" ] || notice "$v is empty: it should point at the bundled Postgres (\${{Postgres.PGHOST}} and friends)."
done
case "${APP_ENABLE_REGISTRATION:-invite-only}" in on|off|invite-only|true|false|1|0) ;; *) notice "APP_ENABLE_REGISTRATION must be invite-only, off or on (got \"${APP_ENABLE_REGISTRATION}\")." ;; esac

php "$SHARE/railway-wait.php" db 180 || notice "Can't reach Postgres at ${DB_HOST}:${DB_PORT:-5432} after 3 minutes. Check that the Postgres service is running and the DB_* variables point at it."

if [ "$ROLE" = web ]; then
  # Uploads, imports and exports live on the volume at storage/app.
  mkdir -p "$APP/storage/app/public" "$KEYS"
  chown -R 1000:1000 "$APP/storage/app"

  # Passport (API tokens) needs an RSA key pair that can't come from a template variable:
  # make it once, keep it on the volume. Set PASSPORT_PRIVATE_KEY/PUBLIC_KEY to use your own.
  if [ -z "${PASSPORT_PRIVATE_KEY:-}" ]; then
    if [ ! -s "$KEYS/oauth-private.key" ]; then
      as_app php -r '$k = openssl_pkey_new(["private_key_bits" => 4096, "private_key_type" => OPENSSL_KEYTYPE_RSA]);
        openssl_pkey_export($k, $priv); $pub = openssl_pkey_get_details($k)["key"];
        $d = $argv[1]; umask(077); file_put_contents("$d/oauth-private.key", $priv); file_put_contents("$d/oauth-public.key", $pub);' "$KEYS" \
        || notice "Could not create the API token keys on the volume at $KEYS."
      echo "solidtime: created the API token key pair on the volume"
    fi
    PASSPORT_PRIVATE_KEY="$(cat "$KEYS/oauth-private.key")"; PASSPORT_PUBLIC_KEY="$(cat "$KEYS/oauth-public.key")"
    export PASSPORT_PRIVATE_KEY PASSPORT_PUBLIC_KEY
  fi

  as_app php artisan migrate --force --no-interaction || notice "Database migrations failed; the deploy log above says why."

  if [ "$(php "$SHARE/railway-wait.php" users)" = 0 ]; then
    printf '%s' "${SOLIDTIME_ADMIN_EMAIL:-}" | grep -Eq '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' \
      || notice "SOLIDTIME_ADMIN_EMAIL must be an email address for the first account (got \"${SOLIDTIME_ADMIN_EMAIL:-}\")."
    pw="${SOLIDTIME_ADMIN_PASSWORD:-}"
    [ "${#pw}" -ge 12 ] \
      || notice "SOLIDTIME_ADMIN_PASSWORD must be at least 12 characters (the template generates one)."
    as_app php "$SHARE/railway-seed.php" || notice "Creating the first account failed; the deploy log above says why."
  fi
  # The owner gets the instance admin panel (/admin) unless SUPER_ADMINS says otherwise.
  export SUPER_ADMINS="${SUPER_ADMINS:-${SOLIDTIME_ADMIN_EMAIL:-}}"

  as_app php artisan storage:link --force >/dev/null 2>&1
  as_app php artisan optimize:clear >/dev/null
  as_app php artisan optimize >/dev/null || notice "php artisan optimize failed; the deploy log above says why."

  echo "solidtime: web on port ${PORT:-8000} with ${SOLIDTIME_WEB_WORKERS:-2} workers"
  # Admin API on loopback only; worker count pinned (Octane's "auto" counts the host's CPUs).
  exec setpriv --reuid=1000 --regid=1000 --clear-groups -- php artisan octane:frankenphp \
    --host=0.0.0.0 --port="${PORT:-8000}" --admin-host=127.0.0.1 --admin-port=2019 \
    --workers="${SOLIDTIME_WEB_WORKERS:-2}" --max-requests=500 --log-level=WARN \
    --caddyfile="$APP/docker/prod/deployment/octane/FrankenPHP/Caddyfile"
fi

# worker and scheduler: start only after the web service has migrated the database.
php "$SHARE/railway-wait.php" migrated 900 || notice "The database isn't migrated yet after 15 minutes: check the web service's deploy log."
as_app php artisan optimize >/dev/null || notice "php artisan optimize failed; the deploy log above says why."

if [ "$ROLE" = worker ]; then
  echo "solidtime: queue worker started"
  # queue:work exits on --max-time to free memory; run it again rather than let the service stop.
  exec setpriv --reuid=1000 --regid=1000 --clear-groups -- sh -c '
    trap "kill \$pid 2>/dev/null; wait \$pid; exit 0" TERM INT
    while :; do
      php artisan queue:work --sleep=3 --tries=3 --max-time=3600 --memory=192 & pid=$!
      wait $pid; sleep 2
    done'
fi

echo "solidtime: scheduler started"
as_app php artisan schedule:clear-cache >/dev/null 2>&1
exec setpriv --reuid=1000 --regid=1000 --clear-groups -- supercronic -quiet -overlapping /etc/supercronic/laravel
