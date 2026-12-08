@echo off
title VPN Gateway (Xray + Cloudflare Tunnel)
powershell -ExecutionPolicy Bypass -File "%~dp0start-vpn.ps1"
pause
