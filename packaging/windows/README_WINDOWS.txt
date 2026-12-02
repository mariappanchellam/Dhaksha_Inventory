Dhaksha Inventory for Windows
=============================

1. Start menu > Dhaksha Inventory > "Start Dhaksha Inventory Server"
   (or the desktop shortcut). Keep the black window open while the site is in use.
2. Start menu > Dhaksha Inventory > "Open Dhaksha Inventory"  ->  http://localhost:8080
3. First time only: Start menu > Dhaksha Inventory > "Show officer setup code".
   On the web site choose Inventory Officer > Create an account and enter the code.
4. In the officer login open Parts > "Choose the Excel price list" and pick your
   price list .xlsx file. Until this is done the spares list is empty.

Other computers and phones on the network open  http://<name-or-address-of-this-PC>:8080
Customers do NOT install anything.

Data: C:\ProgramData\DhakshaInventory\dhaksha_inventory.db  - this file is ALL your
data. Back it up. It is kept when the program is uninstalled or updated.

For use over the internet put HTTPS in front of the server (see README.md of the
source repository).
