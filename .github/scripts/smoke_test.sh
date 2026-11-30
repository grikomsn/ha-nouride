#!/bin/sh
# Starts the image the way the Supervisor does (the app's data folder at
# /app/.nouride, with options.json in it) and checks what the packaging relies
# on: that Nouride starts as the `bun` user with the app's options, prints a
# first-run password and signs in with nothing else, keeps options.json and
# the app's own state away from that user (and so from the agents' commands),
# keeps its data over a restart, and that `reset_users` gets a locked-out
# owner back in once.
#
# Usage: smoke_test.sh IMAGE
set -eu

image="$1"
name=ha-nouride-smoke
host=nouride.example.test
port="${SMOKE_PORT:-28254}"
base="http://127.0.0.1:$port"
jar="$(mktemp)"

cleanup() {
  docker rm -f "$name" >/dev/null 2>&1 || true
  docker volume rm -f "$name" >/dev/null 2>&1 || true
}
fail() {
  echo "FAIL: $*" >&2
  docker logs "$name" 2>&1 | tail -n 80 >&2 || true
  cleanup
  rm -f "$jar"
  exit 1
}
# status ARGS... -> the HTTP status of a curl request to the dashboard port.
status() { curl -s -o /dev/null -w '%{http_code}' --max-time 40 "$@" || true; }
# expect CODE DESCRIPTION CURL-ARGS...
expect() {
  want="$1"
  what="$2"
  shift 2
  got="$(status "$@")"
  [ "$got" = "$want" ] || fail "$what: got ${got:-no answer}, expected $want"
  echo "ok: $what ($got)"
}
# options RESET_USERS -> the options.json the Supervisor would write.
options() {
  cat <<EOF
{"domain":"$host","log_level":"info","system_packages":true,"reset_users":$1,"cloudflare_tunnel_token":"","tailscale":false,"tailscale_hostname":"nouride","tailscale_funnel":false,"env_vars":[{"name":"NOURIDE_WA_LOG_LEVEL","value":"warn"}]}
EOF
}
# wait_ready DESCRIPTION -> waits until /health answers 200.
wait_ready() {
  i=0
  until [ "$(status "$base/health")" = "200" ]; do
    i=$((i + 1))
    [ "$i" -ge 90 ] && fail "$1: Nouride did not answer /health"
    docker inspect -f '{{.State.Running}}' "$name" 2>/dev/null | grep -q true || fail "$1: the container stopped"
    sleep 2
  done
  echo "ok: $1: /health answers after ~$((i * 2))s"
}
# passwords -> every first-run password the log shows, oldest first.
passwords() { docker logs "$name" 2>/dev/null | sed -n 's/^ *password  \([^ ]*\)$/\1/p'; }
# login PASSWORD -> the HTTP status of a sign-in as admin (the cookie goes to $jar).
login() {
  status -c "$jar" -H 'Content-Type: application/json' \
    -d "{\"username\":\"admin\",\"password\":\"$1\"}" "$base/api/control/auth/login"
}

cleanup
options false | docker run --rm -i -v "$name:/app/.nouride" --entrypoint sh "$image" -c 'cat > /app/.nouride/options.json'
docker run -d --init --name "$name" -v "$name:/app/.nouride" -p "127.0.0.1:$port:18254" "$image" >/dev/null

wait_ready "first start"

docker exec "$name" /ha/healthcheck.sh || fail "the image's HEALTHCHECK command fails"
echo "ok: the image's HEALTHCHECK command passes"

# The daemon itself, not the init, wrapper or entrypoint that carry the same arguments.
user="$(docker exec "$name" ps -o user,args | awk '$2 == "bun" && /nouride\.bundle\.js start/ { print $1; exit }')"
[ "$user" = "bun" ] || fail "the daemon runs as '${user:-nobody}', expected bun"
# The daemon makes itself non-dumpable, so its own environ can't be read; the
# entrypoint that supervises it, as bun, hands it the same environment.
pid="$(docker exec "$name" pgrep -f 'docker-entrypoint\.sh bun ' | head -n 1)"
environ="$(docker exec -u bun "$name" sh -c "tr '\0' '\n' < /proc/$pid/environ")"
for want in "NOURIDE_PUBLIC_URL=https://$host" PORT=18254 HOST=0.0.0.0 LOG_LEVEL=info NOURIDE_SYSTEM_PACKAGES=on NOURIDE_WA_LOG_LEVEL=warn; do
  printf '%s\n' "$environ" | grep -qx "$want" || fail "the daemon's environment has no $want"
done
echo "ok: the daemon runs as bun, with the app's options in its environment"

mode="$(docker exec "$name" stat -c '%a %U' /app/.nouride/options.json)"
[ "$mode" = "600 root" ] || fail "options.json is '$mode', expected '600 root'"
mode="$(docker exec "$name" stat -c '%a %U' /app/.nouride/.ha)"
[ "$mode" = "700 root" ] || fail "the app's own folder is '$mode', expected '700 root'"
docker exec -u bun "$name" cat /app/.nouride/options.json >/dev/null 2>&1 && fail "the bun user can read options.json"
mode="$(docker exec "$name" stat -c '%U' /app/.nouride/data/nouride.db)"
[ "$mode" = "bun" ] || fail "the database belongs to '$mode', expected bun"
echo "ok: options.json and the app's folder are root's alone; Nouride's data is bun's"

docker exec "$name" test -S /run/nouride-pkg.sock || fail "the system package service is not listening"
echo "ok: the system package service is listening"
docker exec "$name" cloudflared --version >/dev/null || fail "cloudflared does not run"
docker exec "$name" tailscale version >/dev/null || fail "tailscale does not run"
echo "ok: cloudflared and tailscale run"

docker logs "$name" 2>&1 | grep -q "https://$host" || fail "the first-run message does not name the public address"
[ "$(passwords | wc -l)" -eq 1 ] || fail "expected one first-run password in the log"
first="$(passwords | tail -n 1)"
echo "ok: the log shows a first-run password and the public address"

expect 401 "the API needs a sign-in" "$base/api/control/auth/me"
got="$(login wrong-password-0000)"
[ "$got" = 401 ] || fail "a wrong password: got $got, expected 401"
got="$(login "$first")"
[ "$got" = 200 ] || fail "signing in with the first-run password: got $got, expected 200"
expect 200 "the session cookie signs in" -b "$jar" "$base/api/control/auth/me"

docker restart "$name" >/dev/null
wait_ready "after a restart"
[ "$(passwords | wc -l)" -eq 1 ] || fail "a restart printed a new first-run password"
got="$(login "$first")"
[ "$got" = 200 ] || fail "after a restart the password does not sign in: got $got"
echo "ok: after a restart the account is kept and no new password is printed"

options true | docker exec -i "$name" sh -c 'cat > /app/.nouride/options.json'
docker restart "$name" >/dev/null
wait_ready "with reset_users on"
docker logs "$name" 2>&1 | grep -q 'reset_users: removing every dashboard account' || fail "reset_users did not reset the accounts"
[ "$(passwords | wc -l)" -eq 2 ] || fail "reset_users did not lead to a new first-run password"
second="$(passwords | tail -n 1)"
[ "$(login "$first")" = 401 ] || fail "after reset_users the old password still signs in"
[ "$(login "$second")" = 200 ] || fail "after reset_users the new password does not sign in"
echo "ok: reset_users removes the accounts and a new password is printed"

docker restart "$name" >/dev/null
wait_ready "with reset_users still on"
[ "$(passwords | wc -l)" -eq 2 ] || fail "reset_users left on reset the accounts again"
[ "$(login "$second")" = 200 ] || fail "reset_users left on removed the new account"
echo "ok: reset_users left on does not reset again"

options false | docker exec -i "$name" sh -c 'cat > /app/.nouride/options.json'
docker restart "$name" >/dev/null
wait_ready "with reset_users off again"
docker exec "$name" test -e /app/.nouride/.ha/users-reset && fail "turning reset_users off did not clear its marker"
echo "ok: turning reset_users off arms it again"

cleanup
rm -f "$jar"
echo "All checks passed."
