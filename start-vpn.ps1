$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$root = $PSScriptRoot
$binDir = Join-Path $root 'bin'
$xrayExe = Join-Path $binDir 'xray.exe'
$cfExe = Join-Path $binDir 'cloudflared.exe'
$configPath = Join-Path $binDir 'config.json'
$xrayLog = Join-Path $root 'xray.log'
$xrayErrLog = Join-Path $root 'xray.err.log'
$cfLog = Join-Path $root 'cloudflared.log'
$cfErrLog = Join-Path $root 'cloudflared.err.log'
$infoFile = Join-Path $root 'connection-info.txt'

if (-not (Test-Path $binDir)) {
    New-Item -ItemType Directory -Path $binDir -Force | Out-Null
}

# 1. Auto-download cloudflared.exe if missing
if (-not (Test-Path $cfExe)) {
    Write-Host "Downloading cloudflared.exe..."
    Invoke-WebRequest 'https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-windows-amd64.exe' -OutFile $cfExe
}

# 2. Auto-download xray.exe if missing
if (-not (Test-Path $xrayExe)) {
    Write-Host "Downloading Xray-core..."
    $xrayRel = Invoke-RestMethod 'https://api.github.com/repos/XTLS/Xray-core/releases/latest'
    $asset = $xrayRel.assets | Where-Object { $_.name -eq 'Xray-windows-64.zip' } | Select-Object -First 1
    $zipPath = Join-Path $env:TEMP 'xray.zip'
    $extPath = Join-Path $env:TEMP 'xray_ext'
    Invoke-WebRequest $asset.browser_download_url -OutFile $zipPath
    Expand-Archive $zipPath -DestinationPath $extPath -Force
    Move-Item (Join-Path $extPath 'xray.exe') $xrayExe -Force
    if (Test-Path (Join-Path $extPath 'geoip.dat')) { Move-Item (Join-Path $extPath 'geoip.dat') (Join-Path $binDir 'geoip.dat') -Force }
    if (Test-Path (Join-Path $extPath 'geosite.dat')) { Move-Item (Join-Path $extPath 'geosite.dat') (Join-Path $binDir 'geosite.dat') -Force }
    Remove-Item $zipPath, $extPath -Recurse -Force -ErrorAction SilentlyContinue
}

# 3. Auto-generate ./bin/config.json if missing
if (-not (Test-Path $configPath)) {
    Write-Host "Generating ./bin/config.json..."
    $uuid = (& $xrayExe uuid).Trim()
    $cfgJson = @"
{
  "log": {
    "loglevel": "warning"
  },
  "inbounds": [
    {
      "listen": "127.0.0.1",
      "port": 10000,
      "protocol": "vless",
      "settings": {
        "clients": [
          {
            "id": "$uuid",
            "level": 0
          }
        ],
        "decryption": "none"
      },
      "streamSettings": {
        "network": "ws",
        "security": "none",
        "wsSettings": {
          "path": "/vpn"
        }
      }
    }
  ],
  "outbounds": [
    {
      "protocol": "freedom",
      "tag": "direct"
    }
  ]
}
"@
    [System.IO.File]::WriteAllText($configPath, $cfgJson, [System.Text.UTF8Encoding]::new($false))
}

$cfg = Get-Content $configPath -Raw | ConvertFrom-Json
$inbound = $cfg.inbounds[0]
$port = [int]$inbound.port
$uuid = $inbound.settings.clients[0].id
$wsPath = $inbound.streamSettings.wsSettings.path
if (-not $wsPath) { $wsPath = '/vpn' }
$encodedPath = [System.Uri]::EscapeDataString($wsPath)

# Stop any previous instances
Get-Process -Name 'xray','cloudflared' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
Start-Sleep -Milliseconds 300

# Ensure xray/cloudflared connect directly without inheriting local proxy/cert env vars
foreach ($v in @('HTTP_PROXY','HTTPS_PROXY','ALL_PROXY','http_proxy','https_proxy','all_proxy','SSL_CERT_FILE','SSL_CERT_DIR')) {
    Remove-Item "Env:$v" -ErrorAction SilentlyContinue
}

Remove-Item $xrayLog, $xrayErrLog, $cfLog, $cfErrLog, $infoFile -Force -ErrorAction SilentlyContinue

Write-Host "Starting Xray on 127.0.0.1:$port..."
$xrayProc = Start-Process -FilePath $xrayExe -ArgumentList @('run', '-c', $configPath) -WorkingDirectory $binDir -RedirectStandardOutput $xrayLog -RedirectStandardError $xrayErrLog -NoNewWindow -PassThru

Start-Sleep -Milliseconds 500
if ($xrayProc.HasExited) {
    throw "Xray failed to start. Check $xrayLog"
}

Write-Host "Starting Cloudflare Quick Tunnel (http://127.0.0.1:$port)..."
$cfProc = Start-Process -FilePath $cfExe -ArgumentList @('tunnel', '--url', "http://127.0.0.1:$port", '--no-autoupdate') -WorkingDirectory $binDir -RedirectStandardOutput $cfLog -RedirectStandardError $cfErrLog -NoNewWindow -PassThru

$domain = $null
for ($i = 0; $i -lt 60; $i++) {
    Start-Sleep -Milliseconds 500
    if ($cfProc.HasExited) {
        throw "cloudflared exited unexpectedly. Check $cfErrLog"
    }
    foreach ($logFile in @($cfErrLog, $cfLog)) {
        if (Test-Path $logFile) {
            $content = Get-Content $logFile -Raw -ErrorAction SilentlyContinue
            if ($content -match 'https://([a-zA-Z0-9-]+\.trycloudflare\.com)') {
                $domain = $Matches[1]
                break
            }
        }
    }
    if ($domain) { break }
}

if (-not $domain) {
    Stop-Process -Id $xrayProc.Id, $cfProc.Id -Force -ErrorAction SilentlyContinue
    throw "Timed out waiting for *.trycloudflare.com URL. Check $cfErrLog"
}

$vlessUrl = "vless://${uuid}@${domain}:443?encryption=none&security=tls&sni=${domain}&type=ws&host=${domain}&path=${encodedPath}#Cloudflare-VPN"

$summary = @"
=== VPN Gateway Running ===
Cloudflare URL : https://$domain
Address        : $domain
Port           : 443
UUID           : $uuid
Transport      : ws
WebSocket Path : $wsPath
TLS            : tls
VLESS Link     :
$vlessUrl
"@

$summary | Set-Content -Path $infoFile -Encoding UTF8

# Auto-publish latest VLESS link to GitHub if .gh-token exists (so Mac fetches it automatically)
$ghTokenFile = Join-Path $root '.gh-token'
if (Test-Path $ghTokenFile) {
    try {
        $ghToken = (Get-Content $ghTokenFile -Raw).Trim()
        if ($ghToken) {
            $ghHeaders = @{
                Authorization = "Bearer $ghToken"
                Accept        = 'application/vnd.github+json'
                'User-Agent'  = 'Locus-VPN-Sync'
            }
            $ghUrl = 'https://api.github.com/repos/the-real-AI/VPN/contents/latest.txt'
            $bodyObj = @{
                message = "Update latest.txt"
                content = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($vlessUrl + "`n"))
                branch  = 'main'
            }
            try {
                $existing = Invoke-RestMethod -Uri $ghUrl -Headers $ghHeaders -Method Get -ErrorAction Stop
                if ($existing.sha) { $bodyObj.sha = $existing.sha }
            } catch {}
            Invoke-RestMethod -Uri $ghUrl -Headers $ghHeaders -Method Put -ContentType 'application/json; charset=utf-8' -Body ($bodyObj | ConvertTo-Json) | Out-Null
            Write-Host "[OK] Published latest VLESS link to GitHub (latest.txt)"
        }
    } catch {
        Write-Host "[WARN] Could not publish latest.txt to GitHub: $($_.Exception.Message)"
    }
}

# Update connect-mac.command with the latest VLESS link (preserve LF line endings)
$macCmdPath = Join-Path $root 'connect-mac.command'
if (Test-Path $macCmdPath) {
    $macText = [System.IO.File]::ReadAllText($macCmdPath)
    $macText = [regex]::Replace($macText, '(?m)^DEFAULT_VLESS=".*"$', "DEFAULT_VLESS=`"$vlessUrl`"")
    $macText = $macText -replace "`r`n", "`n"
    [System.IO.File]::WriteAllText($macCmdPath, $macText, [System.Text.UTF8Encoding]::new($false))
}

Write-Host ""
Write-Host $summary
Write-Host "Press Ctrl+C to stop VPN gateway..."

try {
    while (-not $xrayProc.HasExited -and -not $cfProc.HasExited) {
        Start-Sleep -Seconds 2
    }
} finally {
    Stop-Process -Id $xrayProc.Id, $cfProc.Id -Force -ErrorAction SilentlyContinue
}
