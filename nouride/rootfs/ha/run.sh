#!/bin/sh
# Home Assistant wrapper for the official Nouride image.
#
# Reads the app options written by the Supervisor, exports the environment
# variables Nouride reads, does as root what the upstream entrypoint does as
# root (but keeps this app's own files root's alone), starts the optional
# cloudflared / Tailscale helpers in the background, then execs the upstream
# entrypoint as the `bun` user, where it supervises the daemon.
set -eu

DATA=/app/.nouride
OPTIONS="$DATA/options.json"
# This app's own state inside the data folder (Tailscale node, markers):
# root's, and left out of what is handed to the daemon's user.
HA_DIR="$DATA/.ha"
RUN_DIR=/tmp/ha
ENTRYPOINT=/usr/local/bin/docker-entrypoint.sh

log() { echo "[ha-nouride] $*"; }
die() { echo "[ha-nouride] ERROR: $*" >&2; exit 1; }

# opt NAME -> value as text; empty when unset or null. Booleans print true/false.
opt() {
  jq -r --arg k "$1" 'if has($k) and .[$k] != null then .[$k] | tostring else "" end' "$OPTIONS"
}

# forever NAME COMMAND... -> run COMMAND in the background, restarting it
# whenever it exits. The delay doubles (10s up to 5 min) while it keeps failing
# quickly, e.g. with a bad token or no network yet. Nouride itself runs in the
# foreground, so the app stops only when the daemon's supervisor does.
forever() {
  name="$1"
  shift
  (
    delay=10
    while :; do
      started="$(date +%s)"
      "$@" || true
      [ "$(($(date +%s) - started))" -ge 60 ] && delay=10
      log "$name exited; restarting in ${delay}s"
      sleep "$delay"
      delay=$((delay * 2))
      [ "$delay" -gt 300 ] && delay=300
    done
  ) &
}

# Anything but the daemon (`docker run <image> nouride status`, a shell) runs
# as upstream runs it.
for last in "$@"; do :; done
if [ "${last:-}" != "start" ]; then
  exec "$ENTRYPOINT" "$@"
fi

[ "$(id -u)" = 0 ] || die "This image has to start as root, as Home Assistant starts it."
[ -f "$OPTIONS" ] || die "$OPTIONS not found. Is this running as a Home Assistant app?"
[ -L "$OPTIONS" ] && die "$OPTIONS is a symbolic link. Restart the app so Home Assistant writes it again."

# The data folder belongs to the daemon's user, and the agents' commands run
# as that user too. options.json holds the tunnel token and auth keys, so keep
# it root's alone.
chown root:root "$OPTIONS"
chmod 0600 "$OPTIONS"

# --- Address -----------------------------------------------------------------------
# Webhook URLs and MCP sign-in redirects are built from NOURIDE_PUBLIC_URL, and
# the first-run message names it.
domain="$(opt domain)"
url=""
host=""
if [ -n "$domain" ]; then
  case "$domain" in
    http://* | https://*) url="$domain" ;;
    *) url="https://$domain" ;;
  esac
  url="$(printf '%s' "${url%/}" | tr '[:upper:]' '[:lower:]')"
  hostport="${url#*://}"
  case "$hostport" in
    "" | :* | *[!a-z0-9.:-]*) die "'domain' must be a hostname such as nouride.example.com, optionally with a port, and no path." ;;
  esac
  host="${hostport%%:*}"
  case "$url" in
    http://*) log "WARNING: 'domain' uses http://. Browsers then send your password and session cookie unencrypted." ;;
  esac
  export NOURIDE_PUBLIC_URL="$url"
  log "Public address: $url"
else
  log "Public address: none (set 'domain' for webhooks and MCP sign-ins to reach Nouride)"
fi

# --- Fixed choices for running inside Home Assistant -----------------------------
log_level="$(opt log_level)"
export LOG_LEVEL="${log_level:-info}"

if [ "$(opt system_packages)" = "false" ]; then
  export NOURIDE_SYSTEM_PACKAGES=off
  log "System packages: off (agents can't install Alpine packages)"
else
  export NOURIDE_SYSTEM_PACKAGES=on
  log "System packages: on (agents ask before installing Alpine packages)"
fi

# --- Extra environment variables (applied last, so they override) ----------------
count="$(jq '(.env_vars // []) | length' "$OPTIONS")"
i=0
while [ "$i" -lt "$count" ]; do
  name="$(jq -r ".env_vars[$i].name" "$OPTIONS")"
  value="$(jq -r ".env_vars[$i].value" "$OPTIONS")"
  case "$name" in
    "" | [0-9]* | *[!A-Za-z0-9_]*) die "env_vars: invalid variable name '$name'" ;;
    HOST | PORT | PATH | HOME | NOURIDE_HOME | NOURIDE_CONFIG | NOURIDE_DATA_DIR | NOURIDE_AGENTS_DIR | NOURIDE_CONTAINER_SUPERVISOR | NOURIDE_SUPERVISOR_MODE)
      die "env_vars: $name is set by the app and can't be changed." ;;
    NOURIDE_PUBLIC_URL) die "env_vars: set NOURIDE_PUBLIC_URL with the 'domain' option instead." ;;
    LOG_LEVEL) die "env_vars: set LOG_LEVEL with the 'log_level' option instead." ;;
    NOURIDE_SYSTEM_PACKAGES) die "env_vars: set NOURIDE_SYSTEM_PACKAGES with the 'system_packages' option instead." ;;
    *) export "$name=$value" ;;
  esac
  log "env_vars: set $name"
  i=$((i + 1))
done

# --- The data folder -----------------------------------------------------------------
# What the upstream entrypoint does as root, with this app's files left out:
# the folders the daemon expects, and everything not yet the daemon's user's
# handed to it. system-packages stays root's, as upstream keeps it.
mkdir -p "$DATA/data" "$DATA/agents" "$DATA/workspace/shared" "$HA_DIR"
chown root:root "$HA_DIR"
chmod 0700 "$HA_DIR"
find "$DATA" \( -path "$DATA/system-packages" -o -path "$OPTIONS" -o -path "$HA_DIR" \) -prune \
  -o ! -user bun -exec chown -h bun:bun {} +

# A lock left by a daemon that did not exit cleanly. Only this container
# starts daemons on this folder, so whoever held it is gone.
rm -f "$DATA/data/nouride.lock"

# --- Lost first-run password ----------------------------------------------------------
# Once per time the option is turned on: a marker remembers that this was done,
# and turning the option off removes it.
reset_marker="$HA_DIR/users-reset"
if [ "$(opt reset_users)" = "true" ]; then
  if [ -e "$reset_marker" ]; then
    log "reset_users is still on, but the accounts were already reset. Turn it off."
  else
    if [ -f "$DATA/data/nouride.db" ]; then
      log "reset_users: removing every dashboard account, so this start makes a new admin and prints its password"
      # The CLI runs as `bun` by itself; a snapshot of the database is kept first.
      NOURIDE_HOME=/app /usr/local/bin/nouride users reset || die "nouride users reset failed (see above)"
    else
      log "reset_users: no database yet, so there is nothing to reset"
    fi
    : > "$reset_marker"
    log "reset_users: done. Turn the option off again."
  fi
else
  rm -f "$reset_marker"
fi

# --- Helper programs -----------------------------------------------------------------
mkdir -p "$RUN_DIR"
chmod 0700 "$RUN_DIR"
rm -f "$RUN_DIR"/cloudflared.token "$RUN_DIR"/tailscale.authkey

# Agents install Alpine packages through nouride-pkg, served by root; what they
# installed is installed again at every start. Upstream's entrypoint starts it
# here too.
pkg=/usr/local/lib/nouride-pkg/container/nouride-pkg-container
if [ "$NOURIDE_SYSTEM_PACKAGES" != "off" ] && [ -x "$pkg" ]; then
  "$pkg" start || log "nouride-pkg: the package service did not start, so agents can't install system packages"
fi

tunnel_token="$(opt cloudflare_tunnel_token)"
if [ -n "$tunnel_token" ]; then
  (umask 077 && printf '%s' "$tunnel_token" > "$RUN_DIR/cloudflared.token")
  # In a container cloudflared serves its metrics on every address, which
  # other apps on the Supervisor's network could read. Keep them on loopback.
  forever cloudflared /usr/local/bin/cloudflared tunnel --no-autoupdate --metrics 127.0.0.1:0 run --token-file "$RUN_DIR/cloudflared.token"
  log "Cloudflare Tunnel: enabled (point the tunnel's public hostname at http://localhost:$PORT)"
else
  log "Cloudflare Tunnel: disabled"
fi

if [ "$(opt tailscale)" = "true" ]; then
  mkdir -p "$HA_DIR/tailscale"
  chmod 0700 "$HA_DIR/tailscale"
  ts_auth_key="$(opt tailscale_auth_key)"
  if [ -n "$ts_auth_key" ]; then
    (umask 077 && printf '%s' "$ts_auth_key" > "$RUN_DIR/tailscale.authkey")
  fi
  ts_hostname="$(opt tailscale_hostname)"
  ts_funnel="$(opt tailscale_funnel)"
  # tailscaled is chatty; its own log only goes to the Log tab at log_level debug.
  if [ "$LOG_LEVEL" = "debug" ]; then ts_log=/proc/self/fd/1; else ts_log=/dev/null; fi
  # shellcheck disable=SC2016 # $1 and $2 are expanded by the inner sh
  forever tailscaled sh -c 'exec /usr/local/bin/tailscaled --tun=userspace-networking --statedir="$2" --socket=/tmp/ha/tailscaled.sock >"$1" 2>&1' tailscaled "$ts_log" "$HA_DIR/tailscale"
  (
    until TS_HOSTNAME="${ts_hostname:-nouride}" TS_FUNNEL="${ts_funnel:-false}" TS_PORT="$PORT" PUBLIC_HOST="$host" /ha/tailscale-up.sh; do
      log "Tailscale setup failed; retrying in 30s"
      sleep 30
    done
  ) &
  log "Tailscale: enabled as '${ts_hostname:-nouride}' (funnel: ${ts_funnel:-false})"
else
  log "Tailscale: disabled"
fi

log "Starting Nouride${url:+ for $url}"
# As `bun`, the upstream entrypoint skips its root half (done above) and
# supervises the daemon: a restart from the dashboard starts it again here.
exec su-exec bun "$ENTRYPOINT" "$@"
