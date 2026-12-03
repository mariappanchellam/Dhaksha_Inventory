# Dhaksha Inventory

Web based spare-part request system written entirely in **Qt 6 / C++ / QML**.

* **Customers / service engineers** sign in from anywhere and fill the
  *Spares Request*: ticket number, engineer name, drone serial no., location,
  urgency, date and customer type; then search the master list by part code or
  description, add spares with quantities, and submit. A submitted request is
  locked. It can be copied as text (WhatsApp / e-mail) or downloaded as CSV.
* The **inventory officer / head** sees every request from every customer,
  filters them, and moves them from *Pending* to *Completed*. A dashboard and a
  "sent items" ledger (with HSN, GST and MRP value) show everything that left
  the store.
* The **spares master list** is imported from the company price list (part
  code, description, HSN, GST rate, dealer price, customer price, MRP, activity
  reference, hours, storage location). Dealer prices are only ever sent to the
  officer login.
* Sign-in uses **public key / private key** authentication, and every request
  is digitally signed. See [docs/PUBLIC_KEY_AUTH.md](docs/PUBLIC_KEY_AUTH.md).

```
 Browser (QML compiled to WebAssembly)            Linux / Windows machine
┌───────────────────────────────────┐   HTTPS   ┌──────────────────────────────┐
│ client/  QML user interface       │ ◄───────► │ server/  dhaksha_server      │
│          Backend.cpp (signing)    │   JSON    │  QtHttpServer REST API       │
└───────────────────────────────────┘           │  QtSql + SQLite database     │
                                                │  also serves the web page    │
                                                └──────────────────────────────┘
```

| Folder | Contents |
|--------|----------|
| `server/` | `dhaksha_server`: REST API, SQLite database, serves the web client |
| `client/` | QML user interface + `Backend` C++ class. Builds for the browser (WebAssembly) and as a desktop app |
| `shared/` | Crypto helpers used by both sides |
| `third_party/monocypher/` | Monocypher crypto library (BSD-2-Clause / CC0) |
| `third_party/miniz/` | miniz unzip library (MIT), used to read Excel files |
| `docs/` | Explanation of the public/private key method |
| `samples/` | Example CSV for importing your parts list |
| `data/` | `dhaksha_spares_list_random_prices.xlsx`: the 316 spares (real part codes, descriptions, HSN, GST) with **random, not real, prices** - ready to import under *Parts* |

## Download ready-made builds

Every push to `main` is built automatically (Windows first, then the web
site, Linux and Android) and published on the
[Releases page](https://github.com/mariappanchellam/Dhaksha_Inventory/releases/tag/latest):

| File | Use |
|------|-----|
| `DhakshaInventory-Setup.exe` | **Windows installer**: Start menu / desktop shortcuts, firewall rule, uninstaller. Data in `C:\ProgramData\DhakshaInventory` |
| `DhakshaSparesRequest-Setup.exe` | **Customer application for Windows** (optional): asks for the server address, no administrator rights. Silent: `/S /SERVER=http://host:8080` |
| `DhakshaInventory-windows-x64.zip` | Windows without installation: unzip, double-click `start_server.bat`, open `http://localhost:8080` |
| `dhaksha-inventory_amd64.deb` | **Linux installer** (Ubuntu 22.04+/Debian 12+): `sudo apt install ./dhaksha-inventory_amd64.deb`. Runs as a service, starts on boot |
| `DhakshaInventory-linux-x64.tar.gz` | Any other Linux, no installation: extract, run `./start_server.sh` |
| `DhakshaInventory-android-arm64.apk` | Optional phone app; type the server address on its sign-in screen |

After installing the Linux package:

```bash
sudo dhaksha-inventory setup-code   # code for creating the inventory officer account
sudo dhaksha-inventory status       # is the service running?
sudo dhaksha-inventory backup       # copy of the database
```

Port and HTTPS options are in `/etc/default/dhaksha-inventory`; the database is
`/var/lib/dhaksha-inventory/dhaksha_inventory.db` and is kept when the package
is removed.

Customers need none of these: they only open the server's web address in a
browser. The Android APK is signed with a new throw-away key on every build,
so uninstall the old version before installing a newer one.

## Build

Requirements: Qt **6.8 or newer** (developed with 6.11.1) with the *Qt HTTP
Server* module, CMake, Ninja. For the web site additionally the Qt
*WebAssembly (single-threaded)* kit and the Emscripten version that Qt version
asks for (4.0.7 for Qt 6.11). On Linux install the OpenGL headers
(`sudo apt install libgl-dev`).

```bash
# 1. server (+ desktop version of the client)
QT_DESKTOP=~/Qt/6.11.1/gcc_64 scripts/build_server.sh
```

```bash
# 2. web client
source ~/emsdk/emsdk_env.sh
QT_DESKTOP=~/Qt/6.11.1/gcc_64 QT_WASM=~/Qt/6.11.1/wasm_singlethread scripts/build_web.sh
```

In Qt Creator you can simply open the top-level `CMakeLists.txt` with the
desktop kit (builds server + desktop client) and with the WebAssembly kit
(builds the web client).

## Run

```bash
build/desktop/server/dhaksha_server --web-root build/web --port 8080 --database dhaksha_inventory.db
```

Open `http://localhost:8080`.

1. On the first start the server prints an **officer setup code**. Choose
   *Inventory Officer → Create an account* and enter it. That is the inventory
   head login.
2. Customers choose *Customer → Create an account* themselves. The account
   stays locked until the officer approves it under *Users* (switch this off in
   *Settings* if you do not want it).
3. **Load the price list.** The program ships with an empty master list (the
   company price list is deliberately not part of this repository). In the
   officer login open **Parts → Choose the Excel price list…** and pick the
   `.xlsx` file as it is. The sheet with the columns `Material` and
   `Material Description` is found automatically; `HSN`, `GST Rate`,
   `Delaer Price (DP)`, `Customer Sale Price (Inc. GST)`, `MRP ...`,
   `Activity Reference`, `hours` and `S/Location` are read as well. A CSV
   export works too (see `samples/parts_import_example.csv`). Re-importing a
   newer price list updates prices and keeps photos. Alternatively start the
   server once with `--import-parts pricelist.xlsx`.
4. Upload a photo per part with **Parts → Edit → Upload photo**. Parts without
   a photo show a generated illustration for their category.
5. Under **Settings** maintain the *customer type* and *engineer* lists, decide
   whether customers may see the MRP, and switch stock tracking on if you keep
   stock quantities in the system.

Server options: `--port`, `--address`, `--database`, `--web-root`,
`--cert` / `--key` (PEM files, enables HTTPS), `--origin`, `--import-parts`,
`--print-setup-code`.

### Putting it on the internet

Step-by-step guide (public IP, port forwarding, HTTPS):
[docs/INTERNET_ACCESS.md](docs/INTERNET_ACCESS.md).

* Run it on a machine with a public address and **always use HTTPS**: either
  pass `--cert` and `--key`, or (recommended) put nginx / Caddy in front and
  forward to port 8080.
* Back up the single database file regularly.
* Many customers can use it at the same time; requests are stored in SQLite
  transactions one after another.

## What the two logins can do

| | Customer | Inventory officer |
|--|----------|-------------------|
| Search the spares master list (list or picture view, categories) | ✔ | ✔ (and edit, import) |
| Submit request (ticket number, engineer, drone serial no., location, full delivery address, contact phone, urgency, date, customer type, remarks, spares + quantities) | ✔ | |
| See dealer price / customer price | ✘ | ✔ |
| Decide the warranty type of each requested item: **ZA-FOC** (free of cost, counts as ₹ 0) or **ZB-Paid** (list price) | view only | ✔ until the request is completed |
| Change a submitted request | ✘ never | ✘ never (only status, note, courier) |
| See requests | own only | all customers |
| Filters: status, text search (ticket, drone serial, part ...), customer, customer type, engineer, urgency, date range, sort | ✔ | ✔ |
| Pending → Processing → Dispatched → Completed, or Reject with reason | view only | ✔ |
| Dashboard, sent-items ledger with CSV export, stock levels, users | | ✔ |

With stock tracking switched on (Settings), stock is reduced automatically,
once, when a request is marked dispatched or completed.
