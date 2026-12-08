<?php
// Small checks the entrypoint runs before Laravel boots, without Laravel.
//   php railway-wait.php key            exit 0 when APP_KEY is base64: + 32 bytes
//   php railway-wait.php db SECONDS     exit 0 once Postgres accepts a login
//   php railway-wait.php migrated SECONDS  exit 0 once the web service has run every migration
//   php railway-wait.php users          print the number of real (non-placeholder) users
$mode = $argv[1] ?? '';
$limit = (int) ($argv[2] ?? 120);

if ($mode === 'key') {
    $k = getenv('APP_KEY') ?: '';
    if (strncmp($k, 'base64:', 7) !== 0) exit(1);
    $raw = base64_decode(substr($k, 7), true);
    exit($raw !== false && strlen($raw) === 32 ? 0 : 1);
}

function pdo(): PDO {
    $dsn = sprintf('pgsql:host=%s;port=%s;dbname=%s;sslmode=%s',
        getenv('DB_HOST'), getenv('DB_PORT') ?: '5432', getenv('DB_DATABASE'), getenv('DB_SSL_MODE') ?: 'prefer');
    return new PDO($dsn, getenv('DB_USERNAME'), getenv('DB_PASSWORD'), [PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION, PDO::ATTR_TIMEOUT => 5]);
}

$start = time();
$last = '';
while (true) {
    try {
        $db = pdo();
        if ($mode === 'db') exit(0);
        if ($mode === 'users') {
            $t = $db->query("select to_regclass('public.users')")->fetchColumn();
            echo $t ? (int) $db->query('select count(*) from users where is_placeholder = false')->fetchColumn() : 0;
            exit(0);
        }
        if ($mode === 'migrated') {
            $want = count(glob('/var/www/html/database/migrations/*.php'));
            $t = $db->query("select to_regclass('public.migrations')")->fetchColumn();
            $have = $t ? (int) $db->query('select count(*) from migrations')->fetchColumn() : 0;
            if ($have >= $want) exit(0);
            $last = "$have of $want migrations applied by the web service";
        }
    } catch (Throwable $e) {
        $last = $e->getMessage();
    }
    if (time() - $start >= $limit) {
        fwrite(STDERR, $last . "\n");
        exit(1);
    }
    sleep(3);
}
