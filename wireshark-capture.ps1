$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$capturesDir = Join-Path $root 'captures'
if (-not (Test-Path $capturesDir)) {
    New-Item -ItemType Directory -Path $capturesDir -Force | Out-Null
}

$wsPaths = @(
    'C:\Program Files\Wireshark\Wireshark.exe',
    'C:\Program Files (x86)\Wireshark\Wireshark.exe'
)
$wiresharkExe = $wsPaths | Where-Object { Test-Path $_ } | Select-Object -First 1

if (-not $wiresharkExe) {
    $cmd = Get-Command wireshark -ErrorAction SilentlyContinue
    if ($cmd) { $wiresharkExe = $cmd.Source }
}

if (-not $wiresharkExe) {
    Write-Host "[!] Wireshark не найден на этом ПК." -ForegroundColor Yellow
    Write-Host "Для перехвата трафика на Windows нужен Wireshark + драйвер Npcap (требуются права администратора)."
    $ans = Read-Host "Скачать и запустить официальный установщик Wireshark сейчас? (y/n)"
    if ($ans -match '^(y|yes|д|да)$') {
        $ProgressPreference = 'SilentlyContinue'
        $dlUrl = 'https://2.na.dl.wireshark.org/win64/Wireshark-latest-x64.exe'
        $installer = Join-Path $env:TEMP 'Wireshark-installer.exe'
        Write-Host "Скачивание Wireshark ($dlUrl)..."
        Invoke-WebRequest -Uri $dlUrl -OutFile $installer
        Write-Host "Запуск установщика... (При установке обязательно оставьте галочку 'Npcap' и 'Support loopback traffic')" -ForegroundColor Cyan
        Start-Process -FilePath $installer -Wait
        $wiresharkExe = $wsPaths | Where-Object { Test-Path $_ } | Select-Object -First 1
        if (-not $wiresharkExe) {
            throw "Wireshark всё ещё не найден. Перезапустите скрипт после завершения установки."
        }
    } else {
        exit 0
    }
}

$tsharkExe = Join-Path (Split-Path $wiresharkExe -Parent) 'tshark.exe'
if (-not (Test-Path $tsharkExe)) {
    throw "tshark.exe не найден рядом с $wiresharkExe"
}

Write-Host "Доступные сетевые интерфейсы:" -ForegroundColor Cyan
$ifaces = & $tsharkExe -D
$ifaces | ForEach-Object { Write-Host "  $_" }

# Try to auto-select active physical interface (Wi-Fi / Ethernet) or Loopback
$defaultIface = ($ifaces | Where-Object { $_ -match 'Wi-Fi|Ethernet|Беспроводная' } | Select-Object -First 1)
if (-not $defaultIface) {
    $defaultIface = ($ifaces | Select-Object -First 1)
}
$defaultNum = if ($defaultIface -match '^(\d+)\.') { $Matches[1] } else { '1' }

Write-Host ""
$choice = Read-Host "Введите номер интерфейса для захвата (Enter = $defaultNum)"
if ([string]::IsNullOrWhiteSpace($choice)) { $choice = $defaultNum }

$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$pcapFile = Join-Path $capturesDir "vpn-traffic-$stamp.pcapng"
$displayFilter = 'tls.handshake.extensions_server_name or http.request or dns'

Write-Host ""
Write-Host "Запуск Wireshark на интерфейсе #$choice..." -ForegroundColor Green
Write-Host "Файл записи   : $pcapFile"
Write-Host "Фильтр показа : $displayFilter"
Write-Host ""

Start-Process -FilePath $wiresharkExe -ArgumentList @(
    '-i', $choice,
    '-k',
    '-w', $pcapFile,
    '-Y', $displayFilter
)
