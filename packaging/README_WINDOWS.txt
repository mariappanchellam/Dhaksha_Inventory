Dhaksha Inventory - Windows package
===================================

1. Unzip this folder anywhere, e.g. C:\DhakshaInventory
2. Double-click  start_server.bat
   - Windows Firewall may ask for permission: allow it.
   - The first start prints an "officer setup code". Note it down.
3. Open  http://localhost:8080  in Chrome / Edge / Firefox.
   - Inventory Officer > Create an account > enter the setup code.
   - Customers choose Customer > Create an account.

Customers do NOT install anything: they only open the web address of the
PC that runs start_server.bat.

Files
-----
dhaksha_server.exe      the server (database + web site)
web\                    the web site (QML compiled to WebAssembly)
dhaksha_inventory.exe   optional desktop version of the same user interface
dhaksha_inventory.db    created on first start - this is ALL your data, back it up

For use over the internet you must put HTTPS in front of the server
(see README.md in the source repository).
