# Security policy

This repository packages Nouride as a Home Assistant app. Nouride holds the
API keys and bot tokens of the services its agents use, and its agents run
commands, so please report security problems privately.

## What to report here

Problems in this repository's own code: the [Dockerfile](nouride/Dockerfile),
the wrapper scripts in [`nouride/rootfs/ha/`](nouride/rootfs/ha/), and the
app configuration. For example:

- A way for the `bun` user, which the daemon and every command an agent runs
  use, to read the app's `options.json` (tunnel token, Tailscale auth key,
  `env_vars`), to reach the app's `.ha/` folder or Tailscale socket, or to
  get root through anything the wrapper runs as root.
- Secrets leaking into the Log tab (tunnel token, Tailscale auth key,
  `env_vars` values), other than the first-run password Nouride prints by
  design.
- `reset_users` resetting accounts when it shouldn't, or not when it should.
- Wrong file permissions, or Tailscale or Cloudflare settings that expose more
  than the docs say.

Report them through
[GitHub private vulnerability reporting](https://github.com/grikomsn/ha-nouride/security/advisories/new).
Please don't open a public issue.

## What to report upstream

- Nouride: security@nouverse.tech
- Tailscale: <https://tailscale.com/security>
- cloudflared: <https://www.cloudflare.com/disclosure/>

## Supported versions

Only the latest release of the app gets fixes. It tracks the latest Nouride
release, so security fixes from upstream reach you through normal app
updates.
