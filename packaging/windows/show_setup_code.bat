@echo off
title Dhaksha Inventory - officer setup code
cd /d "%~dp0"
echo Officer setup code (needed once, to create the inventory officer account):
echo.
dhaksha_server.exe --database "%PROGRAMDATA%\DhakshaInventory\dhaksha_inventory.db" --print-setup-code
echo.
pause
