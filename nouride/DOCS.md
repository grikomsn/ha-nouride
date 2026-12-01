# Nouride

This app runs [Nouride](https://nouride.com) on Home Assistant. Nouride runs
a few AI agents, each with its own personality, model, chat apps and tools,
in one small daemon. You chat with them on Telegram, Discord, WhatsApp or the
web dashboard; commands that change the system or can't be undone wait for
your yes; missions, schedules and webhooks let an agent work on its own. Its
conversations, memory and keys stay in this app's data folder.

You can open the dashboard on your home network, or publish it over HTTPS
without opening router ports, using either of:

- **Cloudflare Tunnel** on a domain or subdomain of your choice
  (`nouride.example.com`).
- **Tailscale** as its own tailnet node (`nouride.tail1234.ts.net`), with
  Serve for tailnet devices only, or Funnel for the public internet.

> This app is not made or supported by the Nouride team. Report problems with
> the app here, and problems in Nouride itself
> [upstream](https://github.com/nouverse/nouride/issues).

## Before you start

**Pick how you'll reach it.**

| You want | Use | `domain` |
| --- | --- | --- |
| Only devices on your home network | Port `18254` (see [Home network](#home-network)) | empty |
| Your own devices anywhere | Tailscale Serve | `nouride.<tailnet>.ts.net` |
| Anywhere, plus webhooks from other services | Cloudflare Tunnel | `nouride.example.com` |
| Your own devices, plus public webhooks | Tailscale Funnel | `nouride.<tailnet>.ts.net` |

Chat apps (Telegram, Discord, WhatsApp) connect out from Nouride, so they
work with any of these, also without a public address.

**Nouride needs a model.** Setup asks for an API key from a provider such as
Anthropic or OpenAI, or signs in to a Claude, ChatGPT, Copilot, Gemini or
Kiro subscription you already have through Nougate, the gateway built into
Nouride.

## Install

1. In Home Assistant go to **Settings → Apps → Install app**, open the
   three-dot menu, choose **Repositories** and add
   `https://github.com/grikomsn/ha-nouride`.
2. Install **Nouride**. Home Assistant downloads the prebuilt image
   (`ghcr.io/grikomsn/ha-nouride`, signed with Cosign).
3. Fill in the options below, then start the app and watch the **Log** tab.

## Options

| Option | Description |
| --- | --- |
| `domain` | The address you open Nouride at from outside, for example `nouride.example.com`. `https://` is added for you. Webhook URLs and the redirects of MCP servers that sign in are built from it, so they need it. Leave empty if you only use it on your home network. |
| `log_level` | `debug`, `info` (default), `warn` or `error`. `debug` also shows the Tailscale daemon's log. |
| `system_packages` | On by default, as upstream. Agents may ask to install Alpine packages, and you approve each one; they are installed again after every update. Off means only what the image ships. |
| `reset_users` | Gets you back in when the first-run password is lost. See [Lost the password](#lost-the-password). |
| `cloudflare_tunnel_token` | Turns on the built-in Cloudflare Tunnel. |
| `tailscale`, `tailscale_auth_key`, `tailscale_hostname`, `tailscale_funnel` | Turn on the built-in Tailscale node. |
| `env_vars` | Any other [Nouride setting](https://nouride.com/en/docs/reference/environment/) or credential, applied last. `HOST`, `PORT`, `HOME` and the data folder are set by the app; `NOURIDE_PUBLIC_URL`, `LOG_LEVEL` and `NOURIDE_SYSTEM_PACKAGES` come from the options above. |

Nouride's clock and schedules follow Home Assistant's time zone.

## First run

1. Open the dashboard (`https://<domain>/dashboard/`, or on your home
   network, see below) and sign in with the account the **Log** tab shows:

   ```text
     Nouride is ready. Open the dashboard to finish setting it up:

       https://nouride.example.com/dashboard/

       username  admin
       password  413c093610311704191c
   ```

   The password is made once, on the first start, and has to be changed at
   the first sign-in. To choose the account yourself instead, add
   `INITIAL_ADMIN_USERNAME` and `INITIAL_ADMIN_PASSWORD` to `env_vars` before
   the first start.
2. Follow the setup: connect a model, name your first agent, and connect a
   chat app if you want one.
3. Agents that work inside Claude Code or Codex, approvals, missions,
   schedules, skills and memory are all set up from the dashboard. See
   [Nouride's docs](https://nouride.com/en/docs/start/first-run/).

### Lost the password

Nouride prints the first-run password once. If it is gone from the log
before you signed in, or nobody can sign in any more:

1. Turn on `reset_users` and restart the app. Every dashboard account is
   removed (a snapshot of the database is kept first), and the **Log** tab
   shows a new `admin` account and password.
2. Turn `reset_users` off again. While it stays on nothing more is reset, but
   the next time you turn it on, it resets again.

Chats, agents, memory and secrets are kept. Only the dashboard accounts and
their sign-ins go.

## Home network

Enable the `18254/tcp` port under the app's **Network** settings, then open
`http://homeassistant.local:18254/dashboard/` (or the port you picked). This
is plain HTTP: the password and session cookie cross your home network
unencrypted, so use one of the HTTPS options below for anything else.

## Option A: Cloudflare Tunnel on your own domain

Needs a domain whose DNS is on Cloudflare.

1. In the Cloudflare dashboard open **Zero Trust → Networks → Connectors
   (Tunnels) → Create a tunnel**, choose **Cloudflared**, and name it.
2. Copy the token from the install command (the long string after
   `--token`). Skip the install step; this app runs cloudflared itself.
3. Add a **published application** (public hostname) route:
   - Subdomain and domain: whatever you want, e.g. `nouride` + `example.com`.
   - Service: `HTTP` and `localhost:18254`.
   Cloudflare creates the DNS record for you.
4. In the app, set `cloudflare_tunnel_token` to the token and `domain` to the
   hostname from step 3, then (re)start the app. The log should show
   `Registered tunnel connection`.

Each tunnel token should be used by one running app only. If two apps run
with the same token, Cloudflare splits requests between them.

**Cloudflare Access** in front of the hostname adds a second sign-in to the
dashboard, but services that send webhooks can't pass it. If you use
webhooks, add a bypass policy for the path `/hooks/*`.

## Option B: Tailscale Serve or Funnel

The app joins your tailnet as a separate machine (default name `nouride`), so
Nouride gets its own `https://nouride.<tailnet>.ts.net` address on port 443.
This is independent of the Tailscale app you may already run for Home
Assistant.

1. In the Tailscale admin console under **DNS**, enable **MagicDNS** and
   **HTTPS Certificates**.
2. For Funnel (public internet), allow it in the tailnet policy file, for
   example:

   ```json
   "nodeAttrs": [{ "target": ["autogroup:member"], "attr": ["funnel"] }]
   ```

3. In the app, turn on `tailscale` and optionally set `tailscale_hostname`
   and `tailscale_funnel`. Either paste an auth key into `tailscale_auth_key`,
   or leave it empty and open the login URL that appears in the **Log** tab.
4. Set `domain` to the full name, e.g. `nouride.tail1234.ts.net`. The log
   prints it once the node is up; restart the app after changing `domain`.
5. In the Tailscale admin console, disable key expiry for the new machine so
   it doesn't drop off the tailnet.

If a machine with the same name already exists in your tailnet, the new one
gets a suffix like `nouride-1`. Remove the old machine first to keep the
name.

With Serve, everything works from tailnet devices, including MCP servers
that sign in (your browser handles the redirect). Services outside the
tailnet can't reach it, so public webhooks need Funnel. The first Funnel
request can take a few minutes while Tailscale provisions the certificate and
public DNS.

## Using another proxy

To reach Nouride through something else, such as the community
**Cloudflared** app or nginx, enable this app's `18254/tcp` port in
**Network** and point the proxy at `http://homeassistant:<host port>`. Set
`domain` to the address people open through that proxy.

## Nougate

Nougate, the LLM gateway inside Nouride, stays off until you choose **Use a
subscription you already have → Through Nougate** in setup, or turn it on from
its page in the dashboard. Its accounts and settings are kept in the data
folder with everything else. Enable the `18256/tcp` port only for other tools
on your network that call the gateway with a gateway key.

## What agents can do in here

Agents' commands run inside this app's container as the `bun` user, not on
Home Assistant itself. The image carries Python 3, git, ffmpeg, Node.js with
npx, ripgrep and the other tools the built-in skills need; an agent installs
more for itself into the data folder, or asks you to approve an Alpine
package (`system_packages`). They can't reach this app's options or its
Tailscale node, which stay root's.

From the container, Home Assistant is at `http://homeassistant:8123`. To let
an agent use it, give it a
[long-lived access token](https://www.home-assistant.io/docs/authentication/#your-account-profile)
as a secret in the dashboard, and only to the agent that needs it: whoever
holds the token can do what your Home Assistant account can.

A coding CLI agent (Claude Code, Codex) takes 200 to 350 MB of memory while
it works, on top of Nouride's own 70 MB or so.

## Backups and updates

- Home Assistant backups include this app's data folder: `config.toml`, the
  database, agent packs, memory, the agents' workspace, the secret store and
  the key that unlocks it, and the Tailscale state. The app is stopped while
  it is backed up (`backup: cold`) so the database is copied consistently.
- Because the key travels with the secret store, a backup that includes this
  app holds every API key and bot token you gave Nouride. Set a backup
  password. To keep the key out of backups, set your own
  `NOURIDE_ENCRYPTION_KEY` (`openssl rand -base64 32`) in `env_vars`; Nouride
  moves to it at the next start, and you have to keep it somewhere safe.
- Updates come through Home Assistant. Nouride's own **Update** page shows
  Docker commands that don't apply here; ignore them.
- The app version is the Nouride release it is built on (`0.8.50`), with a
  fourth number for changes to this packaging only (`0.8.50.1`). Updates
  download a new prebuilt image and can migrate the database, so let Home
  Assistant back the app up before updating. Release notes:
  <https://github.com/grikomsn/ha-nouride/releases>.
- New Nouride releases usually reach this app within a few hours. To take
  them without asking, turn on **Auto update** on the app's Info tab. Keep
  backups turned on if you do.

## Moving from another Nouride

Since 0.8.41, Nouride moves as one file. On the old machine, export it from
**Settings → Export and import** in the dashboard. Then sign in to this app
for the first time, import the file on the same page, and press **Go live**.
See [Move Nouride to another machine](https://nouride.com/en/docs/deployment/move-to-another-machine/)
for what the file holds and what to sign in to again.

## Troubleshooting

- **App stops right after start:** the log says which option is wrong.
- **"Too many sign-in attempts":** ten wrong passwords for one account within
  15 minutes make it wait. It refills by itself; nothing is locked.
- **Webhooks or MCP sign-ins point at `127.0.0.1` or `localhost`:** set
  `domain`.
- **`tailscale serve failed`:** enable HTTPS certificates for the tailnet.
  **`tailscale funnel failed`:** add the `funnel` node attribute.
- **Anything about Nouride itself:** see Nouride's
  [troubleshooting](https://nouride.com/en/docs/start/troubleshooting/).
