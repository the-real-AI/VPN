# VPN-шлюз через Cloudflare Tunnel + Xray (Windows)

Локальный VPN/прокси-шлюз на базе **Xray-core** (`VLESS + WebSocket`) и **Cloudflare Quick Tunnel** (`*.trycloudflare.com`) без проброса портов и без привязки банковской карты.

## Быстрый запуск (1 шаг)

1. Скачайте и распакуйте репозиторий.
2. Запустите `start-vpn.ps1` в PowerShell:
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\start-vpn.ps1
   ```
   При первом запуске скрипт автоматически:
   - скачает `xray.exe` и `cloudflared.exe` в `./bin`;
   - сгенерирует `./bin/config.json` со случайным UUID v4 (`127.0.0.1:10000`, путь `/vpn`);
   - запустит оба процесса и выведет готовый домен `*.trycloudflare.com` и ссылку `vless://...`.
3. Скопируйте ссылку `vless://...` и импортируйте её на телефон в **v2rayNG** (Android) или **V2Box / Streisand** (iOS).

## Мониторинг трафика

Запустите `watch-vpn.bat`, чтобы видеть активные подключения с телефона в отдельном окне.
