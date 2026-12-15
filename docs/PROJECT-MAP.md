# Карта чата и архитектуры проектов

> Визуальная сводка всех задач, сервисов, репозиториев и сетевых потоков, собранных в рамках этой сессии.

---

## 1. Общая карта чата и проектов

```mermaid
flowchart LR
    U["Пользователь"] --> P1["1. FreeLLMAPI Proxy"]
    U --> P2["2. VPN-шлюз (Windows + Cloudflare + Xray)"]
    U --> P3["3. Locus Real Estate (Firebase + Netlify)"]

    subgraph FreeLLM["FreeLLMAPI (localhost:3001)"]
        NJS["Node.js v22.22.2"]
        FLM["freellmapi (6 healthy ключей)"]
        NJS --> FLM
    end
    P1 --> FreeLLM

    subgraph VPN["VPN-шлюз (the-real-AI/VPN)"]
        WIN["Windows Сервер (start-vpn.bat / .ps1)"]
        MAC["macOS Клиент (connect-mac.command)"]
        MOB["Android / iOS (vless://)"]
        WSK["Мониторинг (watch-vpn.bat + Wireshark)"]
        WIN --> MAC
        WIN --> MOB
        WIN --> WSK
    end
    P2 --> VPN

    subgraph Locus["Locus Real Estate (the-real-AI/locus-real-estate)"]
        FB["Firebase Auth (locus-c003c, Email/Password)"]
        NET["Netlify (index.html: w-full адаптация, убран Сардор М.)"]
        FB --> NET
    end
    P3 --> Locus
```

---

## 2. Архитектура VPN-шлюза и автосинхронизации

```mermaid
flowchart TD
    subgraph Clients["Клиентские устройства"]
        AND["Android (v2rayNG / Hiddify)"]
        IOS["iOS (V2Box / Streisand)"]
        MAC["macOS без sudo (connect-mac.command)"]
    end

    GH["GitHub: the-real-AI/VPN (latest.txt)"]
    CF["Cloudflare Quick Tunnel (*.trycloudflare.com:443, TLS)"]

    subgraph Windows["Windows-сервер (Desktop\\VPN)"]
        BAT["start-vpn.bat -> start-vpn.ps1"]
        CFD["bin\\cloudflared.exe"]
        XRY["bin\\xray.exe (127.0.0.1:10000, VLESS + WS /vpn)"]
        LOG["xray.log"]
        MON["watch-vpn.bat (VPN Live Monitor)"]
        WSH["wireshark-capture.bat (SNI / DNS / .pcapng)"]

        BAT --> CFD
        BAT --> XRY
        BAT -->|"Публикует latest.txt"| GH
        CFD -->|"HTTP/WS localhost:10000"| XRY
        XRY --> LOG
        LOG --> MON
    end

    MAC -->|"1. Скачивает latest.txt (raw.githubusercontent.com)"| GH
    MAC -->|"2. Локальный SOCKS5 :10808 + HTTP :10809"| CF
    AND -->|"vless:// (TLS + WS)"| CF
    IOS -->|"vless:// (TLS + WS)"| CF
    CF --> CFD
    XRY -->|"Выход в интернет"| NET["Интернет"]
    NET -.->|"Захват пакетов (Wi-Fi / Loopback)"| WSH
```

---

## 3. Автоматическое подключение macOS без прав администратора (`connect-mac.command`)

```mermaid
sequenceDiagram
    participant Win as Windows (start-vpn.ps1)
    participant GH as GitHub (latest.txt)
    participant Mac as macOS (connect-mac.command)
    participant Term as Терминал macOS

    Win->>GH: Публикует свежий vless:// (при старте сервера)
    Mac->>GH: Скачивает latest.txt (без API-лимитов)
    Mac->>Mac: Обновляет DEFAULT_VLESS и качает xray (без sudo)
    Mac->>Mac: Запускает xray (SOCKS5 :10808, HTTP :10809)
    Mac->>Term: Сверяет IP без VPN и IP через VPN
    Mac->>Term: Включает Системный прокси (если доступно без пароля)
    Mac->>Term: Экспортирует ALL_PROXY / HTTP_PROXY / HTTPS_PROXY
    Term-->>Mac: curl и браузеры идут через туннель
```

> **Примечание по Настройкам macOS:**
> - **Настройки → Сеть → VPN** (встроенный клиент Apple) поддерживает только `IKEv2` / `L2TP` / `Cisco IPSec` и **не работает с VLESS + WebSocket** напрямую.
> - **Настройки → Сеть → Wi-Fi → Подробнее → Прокси** поддерживает `SOCKS5 (127.0.0.1:10808)` и `HTTP/HTTPS (127.0.0.1:10809)` — `connect-mac.command` теперь пытается включать их автоматически через `networksetup` (и выключать при выходе), если система не заблокирована паролем администратора.

---

## 4. Сводка ключевых файлов и ссылок

| Проект | Файл / Ресурс | Назначение |
|---|---|---|
| **VPN (Windows)** | `start-vpn.bat` / `start-vpn.ps1` | Запуск Xray + Cloudflare Tunnel, очистка proxy-переменных, автопубликация `latest.txt` |
| **VPN (Windows)** | `watch-vpn.bat` | Живой монитор подключений (`accepted tcp:...` из `xray.log`) |
| **VPN (Windows)** | `wireshark-capture.bat` / `docs/WIRESHARK-GUIDE.md` | Перехват трафика в Wireshark (SNI-домены, DNS, `.pcapng`) |
| **VPN (macOS)** | `connect-mac.command` | 1-клик клиент без `sudo`: автоскачивание `latest.txt`, проверка IP, прокси в Терминале |
| **VPN (GitHub)** | `https://github.com/the-real-AI/VPN` | Публичный репозиторий проекта + `docs/PROJECT-HISTORY.md` |
| **FreeLLMAPI** | `C:\Users\GG\.gemini\antigravity\scratch\freellmapi` | Локальный LLM-прокси (`localhost:3001/v1`) на Node.js `v22.22.2` |
| **Locus Real Estate** | `https://github.com/the-real-AI/locus-real-estate` | Firebase Auth (`locus-c003c`), адаптивная вёрстка `index.html`, убрана заглушка «Сардор М.» |
