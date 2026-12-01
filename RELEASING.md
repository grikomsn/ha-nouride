# Releasing

Home Assistant decides everything from `version` in
[`nouride/config.yaml`](nouride/config.yaml): the version users see, the
image tag the Supervisor pulls, and whether an update is offered.

## Version scheme

```text
<Nouride tag>[.<revision>]
0.8.50     Nouride 0.8.50
0.8.50.1   same Nouride, first packaging change (scripts, Tailscale, cloudflared, jq, options)
0.8.51     next Nouride release (revision resets)
```

Don't use a suffix like `0.8.50-1`: the Supervisor compares versions with
[AwesomeVersion](https://github.com/ludeeus/awesomeversion), which reads `-1`
as a pre-release, so `0.8.50-1` sorts *below* `0.8.50` and users never see
the update. The four-part form sorts correctly (checked with awesomeversion
25.8.0, the version the Supervisor pins).

## What CI enforces

`Version and changelog` in [CI](.github/workflows/ci.yaml) runs
[`check_version.py`](.github/scripts/check_version.py) on every pull request:

- `version` is the Nouride tag from the Dockerfile, optionally plus
  `.<revision>`.
- `nouride/CHANGELOG.md` has a `## <version>` section.
- If the Dockerfile instructions, `rootfs/`, or the options in `config.yaml`
  changed, `version` must be higher than on `main`. The error message names
  the version to use. Edits to comments, docs, translations, icons and the
  `image` key don't need a bump.

`lint` runs ShellCheck and yamllint.

The amd64 build also runs [`smoke_test.sh`](.github/scripts/smoke_test.sh),
which starts the image with an `options.json` the way the Supervisor does and
checks that:

- Nouride answers `/health` on the dashboard port, the image's `HEALTHCHECK`
  passes, and the daemon runs as `bun` with the app's options in its
  environment;
- `options.json` and the app's `.ha/` folder are root's alone, `bun` can't
  read the options, and Nouride's own data is `bun`'s; the system package
  service listens; cloudflared and Tailscale run;
- the log shows a first-run password and the public address, the API needs a
  sign-in, a wrong password is refused and the printed one signs in;
- after a restart the account is kept and no new password is printed;
- `reset_users` removes the accounts once and prints a new password, does
  nothing more while left on, and is armed again when turned off.

To run it yourself: `docker build -t ha-nouride:dev nouride` and then
`.github/scripts/smoke_test.sh ha-nouride:dev`.

## Nouride updates (Sync Nouride)

The [Sync Nouride workflow](.github/workflows/sync-nouride.yaml) runs every
two hours (or from the Actions tab) and keeps one pull request, `Nouride
<version>`, on the `sync/nouride` branch. Its
[script](.github/scripts/sync_nouride.py):

1. Takes the newest Nouride release whose multi-arch image is on GHCR, as
   long as the current version meets its **upgrade floor** (the
   `# nouride-min-version:` line in the release's `CHECKSUMS`). A release
   whose floor is above the current version waits until the floor's own
   release has shipped here. Docker has no updater that steps an install
   through a floor, so skipping that release would leave every Home Assistant
   install on data the newer image refuses.
2. Updates the Dockerfile `FROM` (tag and index digest), `version` in
   `config.yaml`, the version in `README.md`, and adds a CHANGELOG section
   linking each Nouride release it covers.
3. Turns on auto-merge, so it merges once CI and the smoke test pass and the
   Release workflow publishes it. It labels the PR **needs-review** and leaves
   it for you instead when the floor went up, or the upstream image's
   entrypoint, CMD, environment, user, working directory or ports changed,
   or the commands in `scripts/docker-entrypoint.sh` changed. The PR says
   which. Check those against `run.sh` and the Dockerfile (see below), then
   merge.

If a newer release comes out while the PR is open, the next run moves the
same PR forward. Nouride ships often, so one PR may carry several releases;
the Supervisor only cares that the version goes up.

It needs the `NOURIDE_SYNC_TOKEN` secret: a fine-grained token for this
repository with Contents and Pull requests set to read and write. A pull
request or merge made with the workflow's own `GITHUB_TOKEN` would start
neither CI nor the Release workflow. When the token expires, the workflow
fails at checkout; create a new one and replace the secret. Auto-merge
waits for the checks that the `main` ruleset requires (`lint`, `Version and
changelog` and both `build` jobs).

## Other dependency updates (Renovate)

[Renovate](renovate.json) opens PRs on Monday mornings (UTC):

| PR | What it changes | What you do |
| --- | --- | --- |
| **GitHub Actions** | Action versions and commit SHAs | Nothing. It merges itself when CI passes. |
| **Tailscale, cloudflared and jq** | Dockerfile tag and digest | Bump `version` to the next revision (CI names it) and add a CHANGELOG section. |

The packaging leans on a few things in Nouride's image that a release could
change. The sync PR checks most of them; for a **needs-review** PR, look for
them in its release notes (and in
`scripts/docker-entrypoint.sh` and the `Dockerfile` upstream):

- **The entrypoint's root half.** Upstream's `docker-entrypoint.sh` creates
  `data/`, `agents/` and `workspace/shared/`, hands everything but
  `system-packages/` to `bun`, starts `nouride-pkg-container`, then runs
  itself again as `bun`. `run.sh` does the same as root (leaving out
  `options.json` and `.ha/`) and starts the entrypoint as `bun` directly.
  If upstream adds a root step, add it to `run.sh`.
- **The CMD.** Setting `ENTRYPOINT` clears the upstream image's `CMD`, so the
  Dockerfile repeats it (`bun --smol --no-install run nouride.bundle.js
  start`). The entrypoint only supervises a command whose last word is
  `start`.
- **The data folder.** Everything is under `/app/.nouride`, and the daemon
  runs as uid 1000 (`bun`).
- **`HOST`, `PORT` and `/health`.** The image sets `HOST=0.0.0.0`; `/health`
  answers on `PORT` once the port is bound, 503 while starting or degraded.
- **The first-run banner** (`  password  <value>`) and
  `nouride users reset`, which the smoke test and `reset_users` use.

## Publishing

Merging to `main` runs the [Release workflow](.github/workflows/release.yaml)
when `version` has no `v<version>` tag yet. It:

1. Builds `amd64` and `aarch64` images natively with Home Assistant's
   [builder actions](https://github.com/home-assistant/builder) and pushes
   `ghcr.io/grikomsn/{amd64,aarch64}-ha-nouride:<version>`.
2. Publishes the multi-arch image `ghcr.io/grikomsn/ha-nouride:<version>`
   (and `latest`). Every image is signed with Cosign (keyless, GitHub OIDC).
3. Creates the `v<version>` tag and a GitHub release with the CHANGELOG
   section.

Tags are never overwritten: if a version is already published, the build is
skipped.

The Supervisor downloads images anonymously, so the
`ghcr.io/grikomsn/ha-nouride` package must be public (GitHub → package
settings → Change visibility), and so must this repository for Home Assistant
to add it.

Because `image:` is set in `config.yaml`, there is a window of a few minutes
between the merge and the end of the build where a Supervisor may already
offer the update but can't download it yet. Merge only when CI is green, so
that the release build doesn't fail.

To check a published image's signature (needs Cosign 3 or later; the builder
signs with Cosign 3, and Cosign 2 reports "no signatures found"):

```sh
cosign verify ghcr.io/grikomsn/ha-nouride:<version> \
  --certificate-identity-regexp '^https://github\.com/grikomsn/ha-nouride/' \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com
```
