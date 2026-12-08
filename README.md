# Deploy and Host solidtime on Railway

[![Deploy on Railway](https://railway.com/button.svg)](https://railway.com/deploy/solidtime-server?referralCode=sLjDXb&utm_medium=integration&utm_source=button&utm_campaign=solidtime)

[solidtime](https://github.com/solidtime-io/solidtime) is a modern open-source time tracker for freelancers and agencies: a timer and timesheet, projects, clients, tasks and tags, billable rates per member or project, a team in organizations with roles, and reports you can share or export. This template runs the official image, pinned to a release, as a web service, a queue worker and a scheduler on its own Postgres, and creates your account on the first boot.

## About Hosting solidtime

- **Yours from the first second.** The first account is created from `SOLIDTIME_ADMIN_EMAIL` and the generated `SOLIDTIME_ADMIN_PASSWORD` before the public port opens, and sign-up is invite-only: people get an account by accepting an invitation to your organization. Nobody can register on their own.
- **Four services, the way upstream runs it.** solidtime (the web app and API on Laravel Octane), a worker for the job queue (invitation emails, project time totals), a scheduler for the minute-by-minute housekeeping (running-timer reminders, expiring reports), and Postgres, which also carries the queue, cache and sessions. Uploads and exports sit on a volume, so everything survives redeploys and upgrades.
- **Secrets generated.** The Laravel key and the Postgres password are generated at deploy; the RSA key pair behind API tokens is made on the first boot and kept on the volume.
- **A clear page instead of a crash loop.** If a key or the first account's details are malformed, the database is unreachable, or a service has too little memory, the web service shows a page that says what to fix (the worker and scheduler say it in their logs).

## Common Use Cases

- Freelancers tracking billable hours per client and project, with rates and exportable reports
- Agencies and small teams logging time across projects, with roles for owners, managers and employees
- Shared report links for clients, and CSV or Excel exports for invoicing
- A self-hosted Toggl or Clockify replacement with an API and the solidtime desktop app

## Dependencies for solidtime Hosting

- Postgres (included)

### Deployment Dependencies

- [solidtime on GitHub](https://github.com/solidtime-io/solidtime)
- [solidtime self-hosting documentation](https://docs.solidtime.io/self-hosting/intro)
- [Template source on GitHub](https://github.com/two-workspaces/solidtime)

### Implementation Details

**Sign in.** Wait for the first deploy (the first boot runs the database migrations, about a minute), open the solidtime service's domain, and log in with `SOLIDTIME_ADMIN_EMAIL` and `SOLIDTIME_ADMIN_PASSWORD` from its **Variables** tab. Change the password in your profile: editing the variable later has no effect. The same account opens the instance admin panel at `/admin`.

**Invite your team.** Open **Members > Invite member** and enter an email. Without email set up, the invitation is written to the **worker** service's logs: copy the link from there and send it yourself. The invited person opens the link and registers with that email address; solidtime then asks them to confirm the address, and without email that confirmation link is in the **solidtime** service's logs. Once confirmed they land in your organization. To close sign-up completely set `APP_ENABLE_REGISTRATION=off`; to let anyone with the link sign up, `on`.

**Email (optional).** On the solidtime service set `MAIL_MAILER=smtp` and `MAIL_HOST`, `MAIL_PORT`, `MAIL_USERNAME`, `MAIL_PASSWORD`, `MAIL_FROM_ADDRESS`, then redeploy solidtime and the worker (the worker reads them from solidtime). Railway opens outbound SMTP on the Pro plan only.

**PDF exports.** solidtime renders PDF reports through a separate Gotenberg service, which this template leaves out to keep the bill down; CSV, Excel and ODS exports work without it. To add PDF: create a service from the `gotenberg/gotenberg:8` image in the same project, and set `GOTENBERG_URL=http://${{gotenberg.RAILWAY_PRIVATE_DOMAIN}}:3000` on the solidtime service.

**Custom domain.** Add it to the solidtime service, set `APP_URL` to `https://your.domain`, and redeploy solidtime, the worker and the scheduler.

**Desktop app and API.** The solidtime desktop app and API clients connect to your `APP_URL`; create API tokens in your profile.

**Memory.** Measured on Railway: the web service uses about 0.25 GB at rest and 0.3 GB under steady use, the worker about 0.13 GB, the scheduler about 0.1 GB and Postgres under 0.2 GB, so every service fits the 0.5 GB per-service limit of Railway's Free plan. Below 400 MB (web) or 200 MB (worker, scheduler) a service shows what to change instead of being killed mid-request.

**Upgrades.** The template pins a solidtime release. Each new release is tested and pushed to the template's repository, and Railway offers it to your deploys as an update; the web service runs any new migrations on its next boot before it opens the port.

## Why Deploy solidtime on Railway?

Railway is a singular platform to deploy your infrastructure stack. Railway will host your infrastructure so you don't have to deal with configuration, while allowing you to vertically and horizontally scale it.

By deploying solidtime on Railway, you are one step closer to supporting a complete full-stack application with minimal burden. Host your servers, databases, AI agents, and more on Railway.

---

solidtime is a trademark of its owners; this is an independent community template, not an official solidtime product. solidtime is licensed under AGPL-3.0; the template's own files are MIT.
