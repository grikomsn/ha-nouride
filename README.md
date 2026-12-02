<img src="assets/icon.svg" width="64" height="64" alt="">

# ha-nouride

A Home Assistant app repository for self-hosting
**[Nouride](https://nouride.com)**, which runs a few AI agents on a box you
own (each with its own model, chat apps and tools, on Telegram, Discord,
WhatsApp or the web dashboard), on Home Assistant OS, with optional:

- **Cloudflare Tunnel** to serve it on your own domain or subdomain, and
- **Tailscale Serve/Funnel** to serve it on your tailnet or the internet.

No router ports need to be opened for either.

## Install

[![Add repository to Home Assistant](https://my.home-assistant.io/badges/supervisor_add_addon_repository.svg)](https://my.home-assistant.io/redirect/supervisor_add_addon_repository/?repository_url=https%3A%2F%2Fgithub.com%2Fgrikomsn%2Fha-nouride)

Or add `https://github.com/grikomsn/ha-nouride` under **Settings → Apps →
Install app → ⋮ → Repositories**, then install **Nouride**.

## Apps

| App | Description |
| --- | --- |
| [Nouride](nouride/) | Nouride 0.8.54 with built-in cloudflared and Tailscale. [Docs](nouride/DOCS.md) |

## How it fits together

```text
Browsers, webhooks ─HTTPS─> Cloudflare edge ──tunnel──> cloudflared ──────┐
Tailnet devices ────HTTPS─> Tailscale Serve (nouride.<tailnet>.ts.net) ───┼─> Nouride :18254 ─> /app/.nouride
Home network ───────HTTP──> homeassistant.local:18254 (optional) ─────────┘   (one app container)
Nouride ──────────────────> model providers, Telegram, Discord, WhatsApp (outbound only)
```

The app's Dockerfile starts from the official `ghcr.io/nouverse/nouride`
image, adds the `tailscale`, `cloudflared` and `jq` binaries from their
official images, and wraps the upstream entrypoint with
[`run.sh`](nouride/rootfs/ha/run.sh), which turns the app's options into
Nouride's environment variables. The Supervisor mounts the app's data folder
at `/app/.nouride`, where Nouride keeps everything.

Nouride's daemon, and every command its agents run, use the image's `bun`
user, which owns that folder. `run.sh` does the root part of the upstream
entrypoint itself so that the app's `options.json` (tunnel token, auth keys)
and Tailscale state stay root's alone, then hands over to the upstream
entrypoint as `bun`. A new Nouride needs no setup gate: it prints a one-time
admin password in the Log tab and makes you change it at the first sign-in.
The [smoke test](.github/scripts/smoke_test.sh) checks all of that, including
signing in and the `reset_users` recovery, on every build.

## Releases

Versions follow Nouride (`0.8.50`), with a fourth number for packaging-only
changes (`0.8.50.1`). Each release publishes Cosign-signed `amd64`/`aarch64`
images to `ghcr.io/grikomsn/ha-nouride` and a
[GitHub release](https://github.com/grikomsn/ha-nouride/releases).
Dependencies are kept current by Renovate. See [RELEASING.md](RELEASING.md).

## License and trademarks

The packaging in this repository (Dockerfile, scripts, configuration and
docs) is [MIT licensed](LICENSE). The image it builds contains Nouride
(Functional Source License 1.1, Apache 2.0 future license, source at
<https://github.com/nouverse/nouride>) and the Alpine components the upstream
image ships, plus Tailscale (BSD-3-Clause), cloudflared (Apache-2.0) and jq
(MIT). Nouride's license allows running it for yourself, at home and at work;
it does not allow offering it to others as a competing commercial product.

This is an unofficial community project. It is not affiliated with or endorsed
by Nouverse Technologies, the Nouride project, Tailscale Inc., Cloudflare,
Inc. or the Home Assistant project. "Nouride" is a trademark of Nouverse; the
name is used here only to say what this app runs.

Security issues: see [SECURITY.md](SECURITY.md).
