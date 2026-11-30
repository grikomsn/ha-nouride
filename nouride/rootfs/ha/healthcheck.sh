#!/bin/sh
# Docker HEALTHCHECK: healthy while the daemon answers HTTP on its port.
#
# /health itself answers 503 while the daemon starts (which can include long
# database migrations) and while it is "degraded" (a chat app disconnected, a
# model provider down). A restart helps with neither, so any HTTP answer
# counts. What it catches is a daemon that stopped answering, or one the
# entrypoint can't start again.
out="$(wget -q -T 10 -O /dev/null "http://127.0.0.1:${PORT:-18254}/health" 2>&1)" && exit 0
case "$out" in
  *"server returned error"*) exit 0 ;;
esac
echo "Nouride does not answer on port ${PORT:-18254}: $out"
exit 1
