#!/usr/bin/env bash
set -euo pipefail

PORT="${PORT:-10000}"
CARRIER_MODE="${CARRIER_MODE:-websocket}"
PING_INTERVAL_MINUTES="${PING_INTERVAL_MINUTES:-13}"

RAW_RENDER="${RENDER_EXTERNAL_URL:-}"
RAW_RENDER="${RAW_RENDER#https://}"
RAW_RENDER="${RAW_RENDER#http://}"
RENDER_HOST="$(echo "${RAW_RENDER%%/*}" | tr '[:upper:]' '[:lower:]')"

RAW_WORKER="${WORKER_HOSTNAME:-${PUBLIC_HOSTNAME:-}}"
RAW_WORKER="${RAW_WORKER#https://}"
RAW_WORKER="${RAW_WORKER#http://}"
WORKER_HOST="$(echo "${RAW_WORKER%%/*}" | tr '[:upper:]' '[:lower:]')"

if [ -z "$RENDER_HOST" ] && [ -n "$WORKER_HOST" ]; then
  RENDER_HOST="$WORKER_HOST"
  WORKER_HOST=""
fi
if [ -z "$RENDER_HOST" ]; then
  RENDER_HOST="localhost"
  echo "[WARN] RENDER_EXTERNAL_URL / PUBLIC_HOSTNAME is not set."
fi
if [ "$WORKER_HOST" = "$RENDER_HOST" ]; then
  WORKER_HOST=""
fi

SECRET="${PROXY_SECRET:-}"
if [ -z "$SECRET" ]; then
  SECRET="$(python3 -c 'import secrets; print(secrets.token_hex(16))')"
  echo "[WARN] PROXY_SECRET is not set! Generated a temporary secret for this run."
  echo "[WARN] Set PROXY_SECRET=$SECRET in Render Environment Variables so your link stays permanent across restarts."
fi

# Accept 32-char hex, 34-char dd+hex, or deterministically convert any custom passphrase into 32-char hex
if [[ "$SECRET" =~ ^[0-9a-fA-F]{32}$ ]]; then
  MTPROXY_USER_SECRET="$(echo "$SECRET" | tr '[:upper:]' '[:lower:]')"
  TPROXY_SECRET="$MTPROXY_USER_SECRET"
elif [[ "$SECRET" =~ ^[dD][dD][0-9a-fA-F]{32}$ ]]; then
  TPROXY_SECRET="$(echo "$SECRET" | tr '[:upper:]' '[:lower:]')"
  MTPROXY_USER_SECRET="${TPROXY_SECRET:2}"
else
  MTPROXY_USER_SECRET="$(python3 -c 'import hashlib, sys; print(hashlib.sha256(sys.argv[1].encode("utf-8")).hexdigest()[:32])' "$SECRET")"
  TPROXY_SECRET="$MTPROXY_USER_SECRET"
  echo "[INFO] Converted custom PROXY_SECRET passphrase into 32-char hex secret: $TPROXY_SECRET"
fi

export RENDER_HOST_RESOLVED="$RENDER_HOST"
export WORKER_HOST_RESOLVED="$WORKER_HOST"
export CARRIER_MODE

mkdir -p /etc/tproxy-server /etc/caddy
chmod 0700 /etc/tproxy-server

python3 - "$TPROXY_SECRET" "$MTPROXY_USER_SECRET" <<'PY'
import hashlib, json, os, sys

tproxy_secret = sys.argv[1]
mtproxy_secret = sys.argv[2]
render_host = os.environ["RENDER_HOST_RESOLVED"]
worker_host = os.environ["WORKER_HOST_RESOLVED"]
carrier_mode = os.environ["CARRIER_MODE"]

token_key = hashlib.sha256(("tproxy-token-key:" + tproxy_secret).encode("utf-8")).digest()
with open("/etc/tproxy-server/token.key", "wb") as f:
    f.write(token_key)
os.chmod("/etc/tproxy-server/token.key", 0o600)

profiles_data = {
    "profiles": [
        {
            "name": "default",
            "secret": tproxy_secret,
            "backend": "127.0.0.1:2398",
            "carrier_mode": carrier_mode,
        }
    ]
}
with open("/etc/tproxy-server/profiles.json", "w", encoding="utf-8") as f:
    json.dump(profiles_data, f, indent=2)
os.chmod("/etc/tproxy-server/profiles.json", 0o600)

def write_tproxy_config(path, hostname, listen_addr, admin_addr):
    cfg = {
        "public_hostname": hostname,
        "base_path": "",
        "listen": listen_addr,
        "admin_listen": admin_addr,
        "public_dir": "/srv/tproxy-site",
        "token_key_file": "/etc/tproxy-server/token.key",
        "profiles_file": "/etc/tproxy-server/profiles.json",
    }
    with open(path, "w", encoding="utf-8") as f:
        json.dump(cfg, f, indent=2)
    os.chmod(path, 0o600)

write_tproxy_config(
    "/etc/tproxy-server/config-render.json",
    render_host,
    "127.0.0.1:8080",
    "127.0.0.1:8081",
)

if worker_host:
    write_tproxy_config(
        "/etc/tproxy-server/config-worker.json",
        worker_host,
        "127.0.0.1:8090",
        "127.0.0.1:8091",
    )

mtproxy_cfg = f'''PORT = 2398
LISTEN_ADDR_IPV4 = "127.0.0.1"
LISTEN_ADDR_IPV6 = ""
TLS_DOMAIN = "www.cloudflare.com"
USERS = {{
    "default": "{mtproxy_secret}",
}}
MODES = {{
    "classic": True,
    "secure": True,
    "tls": False,
}}
'''
with open("/opt/mtprotoproxy/config.py", "w", encoding="utf-8") as f:
    f.write(mtproxy_cfg)
PY

if [ -n "$WORKER_HOST" ]; then
  cat > /etc/caddy/Caddyfile <<EOF
{
    auto_https off
    admin off
}

:${PORT} {
    @worker header X-Public-Host ${WORKER_HOST}
    handle @worker {
        reverse_proxy 127.0.0.1:8090 {
            header_up Host ${WORKER_HOST}
            header_up -X-Public-Host
        }
    }
    handle {
        reverse_proxy 127.0.0.1:8080 {
            header_up Host ${RENDER_HOST}
        }
    }
}
EOF
else
  cat > /etc/caddy/Caddyfile <<EOF
{
    auto_https off
    admin off
}

:${PORT} {
    reverse_proxy 127.0.0.1:8080 {
        header_up Host ${RENDER_HOST}
    }
}
EOF
fi

wait_for_port() {
  local host="$1"
  local port="$2"
  local name="$3"
  python3 - "$host" "$port" "$name" <<'PY'
import socket, sys, time
host, port, name = sys.argv[1], int(sys.argv[2]), sys.argv[3]
for _ in range(40):
    try:
        with socket.create_connection((host, port), timeout=1):
            sys.exit(0)
    except OSError:
        time.sleep(0.25)
print(f"[ERROR] Timed out waiting for {name} on {host}:{port}", file=sys.stderr)
sys.exit(1)
PY
}

echo "[INFO] Starting mtprotoproxy backend on 127.0.0.1:2398..."
(cd /opt/mtprotoproxy && exec python3 mtprotoproxy.py) &
MT_PID=$!
wait_for_port 127.0.0.1 2398 "mtprotoproxy"

echo "[INFO] Starting tproxy-server (Render host: ${RENDER_HOST}) on 127.0.0.1:8080..."
/usr/local/bin/tproxy-server -config /etc/tproxy-server/config-render.json &
TP_RENDER_PID=$!
wait_for_port 127.0.0.1 8080 "tproxy-server (render)"

TP_WORKER_PID=""
if [ -n "$WORKER_HOST" ]; then
  echo "[INFO] Starting tproxy-server (Worker host: ${WORKER_HOST}) on 127.0.0.1:8090..."
  /usr/local/bin/tproxy-server -config /etc/tproxy-server/config-worker.json &
  TP_WORKER_PID=$!
  wait_for_port 127.0.0.1 8090 "tproxy-server (worker)"
fi

caddy run --config /etc/caddy/Caddyfile --adapter caddyfile &
CADDY_PID=$!

# Render anti-sleep self-ping loop (always ping Render's own URL directly)
KEEPALIVE_PID=""
if [ "$RENDER_HOST" != "localhost" ]; then
  python3 - "$RENDER_HOST" "$PING_INTERVAL_MINUTES" <<'PY' &
import sys, time, urllib.request
host = sys.argv[1]
try:
    minutes = max(1, int(sys.argv[2]))
except ValueError:
    minutes = 13
url = f"https://{host}/"
time.sleep(30)
while True:
    try:
        with urllib.request.urlopen(url, timeout=15) as resp:
            resp.read(64)
    except Exception:
        pass
    time.sleep(minutes * 60)
PY
  KEEPALIVE_PID=$!
fi

echo "============================================================"
echo "Telegram WEB Proxy on Render is READY!"
echo "Carrier Mode : ${CARRIER_MODE}"
echo "Ping Every   : ${PING_INTERVAL_MINUTES} min"
echo "Secret       : ${TPROXY_SECRET}"
echo "--- Direct Render Link (ADSL / Direct) ---"
echo "Web Link     : https://t.me/webproxy?server=${RENDER_HOST}&secret=${TPROXY_SECRET}"
echo "App Link     : tg://webproxy?server=${RENDER_HOST}&secret=${TPROXY_SECRET}"
if [ -n "$WORKER_HOST" ]; then
  echo "--- Cloudflare Worker Link (Mobile / Dual) ---"
  echo "Web Link     : https://t.me/webproxy?server=${WORKER_HOST}&secret=${TPROXY_SECRET}"
  echo "App Link     : tg://webproxy?server=${WORKER_HOST}&secret=${TPROXY_SECRET}"
fi
echo "============================================================"

cleanup() {
  kill "$CADDY_PID" "$TP_RENDER_PID" "$MT_PID" ${TP_WORKER_PID:+"$TP_WORKER_PID"} ${KEEPALIVE_PID:+"$KEEPALIVE_PID"} 2>/dev/null || true
}
trap cleanup EXIT INT TERM

if [ -n "$TP_WORKER_PID" ]; then
  wait -n "$MT_PID" "$TP_RENDER_PID" "$TP_WORKER_PID" "$CADDY_PID"
else
  wait -n "$MT_PID" "$TP_RENDER_PID" "$CADDY_PID"
fi
STATUS=$?
if ! kill -0 "$MT_PID" 2>/dev/null; then
  echo "[ERROR] mtprotoproxy exited with status $STATUS"
elif ! kill -0 "$TP_RENDER_PID" 2>/dev/null; then
  echo "[ERROR] tproxy-server (render) exited with status $STATUS"
elif [ -n "$TP_WORKER_PID" ] && ! kill -0 "$TP_WORKER_PID" 2>/dev/null; then
  echo "[ERROR] tproxy-server (worker) exited with status $STATUS"
elif ! kill -0 "$CADDY_PID" 2>/dev/null; then
  echo "[ERROR] caddy exited with status $STATUS"
fi
exit 1
