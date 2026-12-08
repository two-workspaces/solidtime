<?php
// First boot only: create the owner from SOLIDTIME_ADMIN_* before the public port opens,
// the same way upstream's `php artisan admin:user:create` does, but with the password from
// the variable instead of a random one printed to the log. Does nothing once any real user exists.
declare(strict_types=1);

chdir('/var/www/html');
require '/var/www/html/vendor/autoload.php';
$app = require '/var/www/html/bootstrap/app.php';
$app->make(Illuminate\Contracts\Console\Kernel::class)->bootstrap();

use App\Enums\Weekday;
use App\Models\User;
use App\Service\UserService;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;

if (User::query()->where('is_placeholder', '=', false)->exists()) {
    echo "solidtime: users exist, owner not created again\n";
    exit(0);
}

$email = Str::lower((string) getenv('SOLIDTIME_ADMIN_EMAIL'));
$name = (string) (getenv('SOLIDTIME_ADMIN_NAME') ?: 'Admin');
$password = (string) getenv('SOLIDTIME_ADMIN_PASSWORD');

DB::transaction(function () use ($name, $email, $password): void {
    app(UserService::class)->createUser(
        name: $name,
        email: $email,
        password: $password,
        timezone: 'UTC',
        weekStart: Weekday::Monday,
        currency: null,
        verifyEmail: true,
    );
});
echo "solidtime: created the owner {$email}\n";
