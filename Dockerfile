# One image, three Railway services: SOLIDTIME_ROLE picks web, worker or scheduler.
FROM solidtime/solidtime:0.23.0

USER root
COPY --chmod=755 railway-entrypoint.sh /usr/local/bin/railway-entrypoint.sh
COPY railway-seed.php railway-notice.php railway-wait.php /usr/local/share/railway/

# The entrypoint starts as root only to hand the Railway volume to the app user (uid 1000),
# then runs everything as that user.
ENTRYPOINT ["/usr/local/bin/railway-entrypoint.sh"]
