@echo off
title Wireshark VPN Traffic Capture
powershell -ExecutionPolicy Bypass -File "%~dp0wireshark-capture.ps1"
pause
