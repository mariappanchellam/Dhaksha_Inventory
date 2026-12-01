@echo off
rem Starts the Dhaksha Inventory server. Keep this window open while the site is in use.
rem Then open http://localhost:8080 in a browser (or http://<this-pc-address>:8080 from other PCs).
cd /d "%~dp0"
dhaksha_server.exe --web-root web --port 8080 --database dhaksha_inventory.db
pause
