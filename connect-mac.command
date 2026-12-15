#!/bin/bash
set -e

RAW_URL="https://raw.githubusercontent.com/the-real-AI/VPN/main/latest.txt?t=$(date +%s)"
REMOTE_URL="https://api.github.com/repos/the-real-AI/VPN/contents/latest.txt"
DEFAULT_VLESS="vless://3086ae3c-0d90-4ba6-b0c3-f655b3933e7d@salvation-realty-appears-freely.trycloudflare.com:443?encryption=none&security=tls&sni=salvation-realty-appears-freely.trycloudflare.com&type=ws&host=salvation-realty-appears-freely.trycloudflare.com&path=%2Fvpn#Cloudflare-VPN"

DATA_DIR="$HOME/.local/share/locus-vpn"
XRAY_BIN="$DATA_DIR/xray"
CFG_FILE="$DATA_DIR/client.json"
LOG_FILE="$DATA_DIR/xray-client.log"
SOCKS_PORT=10808
HTTP_PORT=10809

mkdir -p "$DATA_DIR"

# 1. Auto-fetch latest vless:// from GitHub (uncached)
echo "Получение актуальной ссылки с сервера..."
REMOTE_VLESS="$(curl -fsSL -H "Cache-Control: no-cache" "$RAW_URL" 2>/dev/null | tr -d '\r\n' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')" || true
if [[ "$REMOTE_VLESS" != vless://* ]]; then
  REMOTE_VLESS="$(curl -fsSL -H "Accept: application/vnd.github.raw" -H "User-Agent: Locus-VPN-Mac" "$REMOTE_URL" 2>/dev/null | tr -d '\r\n' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')" || true
fi

CLIP=""
if command -v pbpaste >/dev/null 2>&1; then
  CLIP="$(pbpaste | tr -d '\r\n' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
fi

if [[ "$REMOTE_VLESS" == vless://* ]]; then
  VLESS_URL="$REMOTE_VLESS"
  # Update DEFAULT_VLESS inside this .command file as fallback
  if [ -w "$0" ]; then
    python3 - "$0" "$VLESS_URL" << 'PYSELF' || true
import re, sys
p, u = sys.argv[1], sys.argv[2]
with open(p, "r", encoding="utf-8") as f:
    txt = f.read()
new_txt = re.sub(r'^DEFAULT_VLESS=".*"$', f'DEFAULT_VLESS="{u}"', txt, flags=re.M)
if new_txt != txt:
    with open(p, "w", encoding="utf-8", newline="\n") as f:
        f.write(new_txt)
PYSELF
  fi
  echo "[OK] Получена свежая ссылка с сервера."
elif [[ "$CLIP" == vless://* ]]; then
  VLESS_URL="$CLIP"
  echo "[OK] Используется ссылка vless:// из буфера обмена."
elif [[ "$DEFAULT_VLESS" == vless://* ]]; then
  VLESS_URL="$DEFAULT_VLESS"
  echo "[OK] Используется сохранённая ссылка из файла."
else
  echo "Не удалось получить ссылку автоматически."
  read -r -p "Вставьте ссылку vless:// и нажмите Enter: " VLESS_URL
  VLESS_URL="$(echo "$VLESS_URL" | tr -d '\r\n' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
fi

if [[ "$VLESS_URL" != vless://* ]]; then
  echo "[ОШИБКА] Неверная ссылка: должна начинаться с vless://"
  read -r -p "Нажмите Enter для выхода..."
  exit 1
fi

# 2. Download Xray for macOS if missing (no sudo required)
if [ ! -x "$XRAY_BIN" ]; then
  ARCH="$(uname -m)"
  if [ "$ARCH" = "arm64" ]; then
    ASSET="Xray-macos-arm64-v8a.zip"
  else
    ASSET="Xray-macos-64.zip"
  fi
  echo "Скачивание Xray-core ($ASSET)..."
  TMP_ZIP="$DATA_DIR/xray.zip"
  curl -fsSL "https://github.com/XTLS/Xray-core/releases/latest/download/$ASSET" -o "$TMP_ZIP"
  unzip -qo "$TMP_ZIP" xray -d "$DATA_DIR"
  rm -f "$TMP_ZIP"
  chmod +x "$XRAY_BIN"
  xattr -d com.apple.quarantine "$XRAY_BIN" >/dev/null 2>&1 || true
  echo "[OK] Xray установлен в $XRAY_BIN"
fi

# 3. Parse vless:// URL and generate client.json
python3 - "$VLESS_URL" "$CFG_FILE" "$SOCKS_PORT" "$HTTP_PORT" << 'PYEOF'
import json, sys, urllib.parse

url, cfg_path, socks_port, http_port = sys.argv[1], sys.argv[2], int(sys.argv[3]), int(sys.argv[4])
p = urllib.parse.urlparse(url)
qs = urllib.parse.parse_qs(p.query)

uuid = p.username or ""
host = p.hostname or ""
port = p.port or 443
ws_path = qs.get("path", ["/vpn"])[0]
sni = qs.get("sni", [host])[0]
ws_host = qs.get("host", [host])[0]

if not uuid or not host:
    raise SystemExit("Invalid VLESS URL")

cfg = {
    "log": {"loglevel": "warning"},
    "inbounds": [
        {"listen": "127.0.0.1", "port": socks_port, "protocol": "socks", "settings": {"udp": True}},
        {"listen": "127.0.0.1", "port": http_port, "protocol": "http"}
    ],
    "outbounds": [
        {
            "protocol": "vless",
            "settings": {
                "vnext": [{"address": host, "port": port, "users": [{"id": uuid, "encryption": "none"}]}]
            },
            "streamSettings": {
                "network": "ws",
                "security": "tls",
                "tlsSettings": {"serverName": sni},
                "wsSettings": {"path": ws_path, "host": ws_host}
            }
        }
    ]
}

with open(cfg_path, "w", encoding="utf-8") as f:
    json.dump(cfg, f, indent=2)
print(f"[OK] Подключение к {host}:{port} (path={ws_path})")
PYEOF

# 4. Stop old xray client if running
pkill -f "$CFG_FILE" >/dev/null 2>&1 || true
sleep 0.3

# 5. Start Xray in background
"$XRAY_BIN" run -c "$CFG_FILE" >"$LOG_FILE" 2>&1 &
XRAY_PID=$!

NET_SVC=""
if command -v networksetup >/dev/null 2>&1; then
  NET_SVC="$(networksetup -listallnetworkservices 2>/dev/null | grep -E '^(Wi-Fi|Ethernet|USB.*LAN)' | head -n 1 || true)"
fi

cleanup() {
  if [ -n "$NET_SVC" ]; then
    networksetup -setsocksfirewallproxystate "$NET_SVC" off >/dev/null 2>&1 || true
    networksetup -setwebproxystate "$NET_SVC" off >/dev/null 2>&1 || true
    networksetup -setsecurewebproxystate "$NET_SVC" off >/dev/null 2>&1 || true
  fi
  if kill -0 "$XRAY_PID" >/dev/null 2>&1; then
    kill "$XRAY_PID" >/dev/null 2>&1 || true
  fi
}
trap cleanup EXIT INT TERM

# Wait for SOCKS5 port
READY=0
for _ in $(seq 1 20); do
  if lsof -i :$SOCKS_PORT -sTCP:LISTEN >/dev/null 2>&1; then
    READY=1
    break
  fi
  sleep 0.5
done

if [ "$READY" -ne 1 ]; then
  echo "[ОШИБКА] Xray не смог запуститься. Лог:"
  cat "$LOG_FILE"
  read -r -p "Нажмите Enter для выхода..."
  exit 1
fi

echo "[OK] Прокси активен: socks5://127.0.0.1:$SOCKS_PORT (HTTP: 127.0.0.1:$HTTP_PORT)"
if [ -n "$NET_SVC" ]; then
  if networksetup -setsocksfirewallproxy "$NET_SVC" 127.0.0.1 "$SOCKS_PORT" >/dev/null 2>&1; then
    networksetup -setsocksfirewallproxystate "$NET_SVC" on >/dev/null 2>&1 || true
    networksetup -setwebproxy "$NET_SVC" 127.0.0.1 "$HTTP_PORT" >/dev/null 2>&1 || true
    networksetup -setwebproxystate "$NET_SVC" on >/dev/null 2>&1 || true
    networksetup -setsecurewebproxy "$NET_SVC" 127.0.0.1 "$HTTP_PORT" >/dev/null 2>&1 || true
    networksetup -setsecurewebproxystate "$NET_SVC" on >/dev/null 2>&1 || true
    echo "[OK] Системный прокси macOS ($NET_SVC) включён автоматически."
  fi
fi

DIRECT_IP="$(curl -fsSL --max-time 5 --noproxy "*" https://api.ipify.org 2>/dev/null || echo "не определён")"
VPN_IP="$(curl -fsSL --max-time 8 --socks5-hostname "127.0.0.1:$SOCKS_PORT" https://api.ipify.org 2>/dev/null || echo "ошибка")"

echo ""
echo "=== Проверка IP ==="
echo "IP без VPN   : $DIRECT_IP"
echo "IP через VPN : $VPN_IP"
if [ "$DIRECT_IP" = "$VPN_IP" ] && [ "$VPN_IP" != "ошибка" ]; then
  echo "[!] IP совпадают, потому что Mac и Windows-сервер сейчас в одном Wi-Fi/сети."
  echo "    Чтобы увидеть другой IP, подключите Mac к раздаче 4G/5G или включите внешний VPN/WARP на Windows."
fi

export ALL_PROXY="socks5h://127.0.0.1:$SOCKS_PORT"
export all_proxy="socks5h://127.0.0.1:$SOCKS_PORT"
export HTTP_PROXY="http://127.0.0.1:$HTTP_PORT"
export http_proxy="http://127.0.0.1:$HTTP_PORT"
export HTTPS_PROXY="http://127.0.0.1:$HTTP_PORT"
export https_proxy="http://127.0.0.1:$HTTP_PORT"
export NO_PROXY="localhost,127.0.0.1"

echo ""
echo "Терминал настроен на VPN! Проверьте: curl https://api.ipify.org"
echo "Введите 'exit' или закройте окно, чтобы отключить VPN."
echo ""
"${SHELL:-/bin/zsh}" -i