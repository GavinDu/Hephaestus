#!/bin/bash
# Start the local fake backend for the simulator and CI.
#
# It builds the generator server at the commit pinned in generator.ref,
# serves it with only fake data (the shipped sample games plus made-up
# creators, games, likes and comments from seed.py), and puts an HTTPS
# front on https://localhost:8443 with a throwaway local certificate.
# Nothing here talks to the live Replit backend or calls a paid model.
#
# Usage:
#   tools/fake-backend/run.sh                   # start, seed, leave running
#   tools/fake-backend/run.sh --simulator UDID  # also trust the certificate in that simulator
#   tools/fake-backend/run.sh --stop            # stop a running fake backend
#
# A second, empty server on https://localhost:8444 has real sessions and a
# made-up access code (practice-code), for trying the sign-in itself. The
# main one can't: it trusts the X-User-ID header, which real sessions turn off.
#
# Then launch the app (Debug build) with the environment variable
#   HEPHAESTUS_BACKEND_URL=https://localhost:8443
# In Xcode: Product > Scheme > Edit Scheme > Run > Arguments > Environment Variables.
# In CI the UI tests pass it on with TEST_RUNNER_HEPHAESTUS_BACKEND_URL.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
WORK="${FAKE_BACKEND_DIR:-${RUNNER_TEMP:-/tmp}/hephaestus-fake-backend}"
HTTP_PORT="${FAKE_BACKEND_HTTP_PORT:-8080}"
HTTPS_PORT="${FAKE_BACKEND_HTTPS_PORT:-8443}"
SIGN_IN_HTTP_PORT="${FAKE_SIGN_IN_HTTP_PORT:-8081}"
SIGN_IN_HTTPS_PORT="${FAKE_SIGN_IN_HTTPS_PORT:-8444}"
REF="${GENERATOR_REF:-$(tr -d '[:space:]' < "$HERE/generator.ref")}"
SIMULATOR=""

stop() {
  for f in "$WORK/server.pid" "$WORK/sign-in-server.pid" "$WORK/tlsproxy.pid"; do
    [ -f "$f" ] && kill "$(cat "$f")" 2>/dev/null || true
    rm -f "$f"
  done
}

while [ $# -gt 0 ]; do
  case "$1" in
    --simulator) SIMULATOR="$2"; shift 2 ;;
    --stop) stop; echo "fake backend stopped"; exit 0 ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
done

command -v go >/dev/null 2>&1 || { echo "Go is required (https://go.dev/dl/)" >&2; exit 1; }
mkdir -p "$WORK"
stop

SRC="$WORK/generator"
if [ ! -d "$SRC/.git" ]; then
  git init -q "$SRC"
  git -C "$SRC" remote add origin https://github.com/GavinDu/html5-game-generator
fi
if [ "$(git -C "$SRC" rev-parse -q --verify HEAD 2>/dev/null || true)" != "$REF" ]; then
  git -C "$SRC" fetch -q --depth 1 origin "$REF"
  git -C "$SRC" checkout -q --force FETCH_HEAD
fi
echo "==> generator at $(git -C "$SRC" rev-parse --short HEAD)"

(cd "$SRC" && go build -o "$WORK/server" ./cmd/server)
(cd "$HERE/tlsproxy" && go build -o "$WORK/tlsproxy" main.go)

# Fresh fake state on every start, so runs never depend on each other.
rm -rf "$WORK/state"
mkdir -p "$WORK/state/telemetry" "$WORK/state/sign-in/telemetry"
(
  cd "$SRC"
  PORT="$HTTP_PORT" \
  INVENTORY_DIR="$SRC/inventory" \
  DQ_STORE_FILE="$WORK/state/store.json" \
  DQ_SOCIAL_STATE_FILE="$WORK/state/social.json" \
  DQ_TELEMETRY_DIR="$WORK/state/telemetry" \
  DQ_ALLOW_INSECURE_USER_ID=true \
  DQ_MODERATION_TOKEN=fake-moderator \
  DQ_POSTER_BACKFILL=true \
  DQ_LLM_PROVIDER=heuristic \
  nohup "$WORK/server" > "$WORK/server.log" 2>&1 &
  echo $! > "$WORK/server.pid"
)
(
  cd "$SRC"
  PORT="$SIGN_IN_HTTP_PORT" \
  INVENTORY_DIR="$SRC/inventory" \
  DQ_STORE_FILE="$WORK/state/sign-in/store.json" \
  DQ_SOCIAL_STATE_FILE="$WORK/state/sign-in/social.json" \
  DQ_TELEMETRY_DIR="$WORK/state/sign-in/telemetry" \
  DQ_AUTH_HMAC_SECRET=fake-signing-secret-for-local-tests-only \
  DQ_WEB_ACCESS_CODE=practice-code \
  DQ_LLM_PROVIDER=heuristic \
  nohup "$WORK/server" > "$WORK/sign-in-server.log" 2>&1 &
  echo $! > "$WORK/sign-in-server.pid"
)
nohup "$WORK/tlsproxy" -listen "127.0.0.1:$HTTPS_PORT" -upstream "http://127.0.0.1:$HTTP_PORT" \
  -sign-in-listen "127.0.0.1:$SIGN_IN_HTTPS_PORT" -sign-in-upstream "http://127.0.0.1:$SIGN_IN_HTTP_PORT" \
  -ca-out "$WORK/ca.pem" > "$WORK/tlsproxy.log" 2>&1 &
echo $! > "$WORK/tlsproxy.pid"

python3 "$HERE/seed.py" --base "http://localhost:$HTTP_PORT" --summary "$WORK/seed.json"

for i in $(seq 1 40); do
  [ -s "$WORK/ca.pem" ] && curl -s -o /dev/null --cacert "$WORK/ca.pem" "https://localhost:$HTTPS_PORT/healthz" && break
  sleep 0.5
done
code=$(curl -s -o /dev/null -w '%{http_code}' --cacert "$WORK/ca.pem" "https://localhost:$HTTPS_PORT/v1/feed?scope=for_you")
[ "$code" = "200" ] || { echo "fake backend feed returned HTTP $code" >&2; tail -20 "$WORK/server.log" "$WORK/tlsproxy.log" >&2; exit 1; }
for i in $(seq 1 40); do
  sign_in=$(curl -s --cacert "$WORK/ca.pem" "https://localhost:$SIGN_IN_HTTPS_PORT/v1/auth/web" || true)
  case "$sign_in" in *'"web_sign_in":true'*) break ;; esac
  sleep 0.5
done
case "$sign_in" in
  *'"web_sign_in":true'*) ;;
  *) echo "sign-in practice server is not ready: $sign_in" >&2; tail -20 "$WORK/sign-in-server.log" >&2; exit 1 ;;
esac

if [ -n "$SIMULATOR" ]; then
  xcrun simctl keychain "$SIMULATOR" add-root-cert "$WORK/ca.pem"
  echo "==> trusted the fake backend certificate in simulator $SIMULATOR"
  # Make the simulator evaluate the new certificate once before any test,
  # so the first app request doesn't pay for it. On a slow runner that first
  # handshake can outlast the app's 20 s request limit, so wait until a
  # request really got through instead of a fixed time.
  warmed=""
  for i in $(seq 0 119); do
    [ $((i % 30)) -eq 0 ] && { xcrun simctl openurl "$SIMULATOR" "https://localhost:$HTTPS_PORT/healthz" || true; }
    if grep -q "simulator warm-up request served" "$WORK/tlsproxy.log"; then warmed="$i"; break; fi
    sleep 1
  done
  if [ -n "$warmed" ]; then
    echo "==> simulator reached the fake backend after about ${warmed}s"
  else
    echo "==> warning: the simulator did not reach the fake backend in 120s; the first feed requests may fail"
  fi
  xcrun simctl terminate "$SIMULATOR" com.apple.mobilesafari || true
fi

echo "==> fake backend ready: https://localhost:$HTTPS_PORT (logs in $WORK)"
echo "    HEPHAESTUS_BACKEND_URL=https://localhost:$HTTPS_PORT"
echo "    or, to try the access code sign-in (code: practice-code), https://localhost:$SIGN_IN_HTTPS_PORT"
if [ -n "${GITHUB_ENV:-}" ]; then
  echo "HEPHAESTUS_BACKEND_URL=https://localhost:$HTTPS_PORT" >> "$GITHUB_ENV"
  echo "TEST_RUNNER_HEPHAESTUS_BACKEND_URL=https://localhost:$HTTPS_PORT" >> "$GITHUB_ENV"
  echo "TEST_RUNNER_HEPHAESTUS_SIGN_IN_BACKEND_URL=https://localhost:$SIGN_IN_HTTPS_PORT" >> "$GITHUB_ENV"
  echo "FAKE_BACKEND_DIR=$WORK" >> "$GITHUB_ENV"
fi
