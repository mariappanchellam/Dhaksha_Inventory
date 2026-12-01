@echo off
title Dhaksha Inventory Server
rem Starts the Dhaksha Inventory server. Keep this window open while the site is in use.
rem Web site: http://localhost:8080  (or http://<this-pc-address>:8080 from other PCs)
set "DATA=%PROGRAMDATA%\DhakshaInventory"
if not exist "%DATA%" mkdir "%DATA%"
cd /d "%~dp0"
dhaksha_server.exe --web-root web --port 8080 --database "%DATA%\dhaksha_inventory.db"
echo.
echo The server has stopped.
pause
