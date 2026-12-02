@echo off
title VPN Live Monitor
powershell -NoExit -Command "$root = '%~dp0'.TrimEnd('\'); Get-Content (Join-Path $root 'connection-info.txt'); Write-Host ''; Write-Host '=== Live Connections (xray.log) ===' -ForegroundColor Cyan; Get-Content (Join-Path $root 'xray.log') -Tail 25 -Wait | Where-Object { $_ -match 'accepted' }"
