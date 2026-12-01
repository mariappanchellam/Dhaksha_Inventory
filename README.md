# Dhaksha Inventory

Web based spare-part request system written entirely in **Qt 6 / C++ / QML**.

* **Customers** sign in from anywhere, pick parts from an illustrated
  catalogue, fill in date, service engineer, customer type and CRM ticket
  number, and submit. A submitted request is locked.
* The **inventory officer / head** sees every request from every customer,
  filters them, and moves them from *Pending* to *Completed*. A dashboard and a
  "sent items" ledger show everything that left the store.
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
| `docs/` | Explanation of the public/private key method |
| `samples/` | Example CSV for importing your parts list |

## Download ready-made builds

Every push to `main` is built automatically (Windows first, then the web
site, Linux and Android) and published on the
[Releases page](https://github.com/mariappanchellam/Dhaksha_Inventory/releases/tag/latest):

| File | Use |
|------|-----|
| `DhakshaInventory-windows-x64.zip` | Unzip, double-click `start_server.bat`, open `http://localhost:8080` |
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
2. Customers choose *Customer → Create an account* themselves.
3. In the officer login open **Parts → Import CSV** to load your real part
   list (save the Excel sheet as CSV; see `samples/parts_import_example.csv`),
   and upload a photo for each part with **Edit → Upload photo**. Parts
   without a photo get a generated illustration. The 40 parts present after
   the first start are **sample data**.
4. Under **Settings** maintain the *customer type* and *service engineer*
   drop-down lists.

Server options: `--port`, `--address`, `--database`, `--web-root`,
`--cert` / `--key` (PEM files, enables HTTPS), `--origin`.

### Putting it on the internet

* Run it on a machine with a public address and **always use HTTPS**: either
  pass `--cert` and `--key`, or (recommended) put nginx / Caddy in front and
  forward to port 8080.
* Back up the single database file regularly.
* Many customers can use it at the same time; requests are stored in SQLite
  transactions one after another.

## What the two logins can do

| | Customer | Inventory officer |
|--|----------|-------------------|
| Browse catalogue with images, search, categories | ✔ | ✔ (and edit) |
| Submit request (date, service engineer, customer type, CRM ticket, priority, location, remarks, parts + quantities) | ✔ | |
| Change a submitted request | ✘ never | ✘ never (only status, note, courier) |
| See requests | own only | all customers |
| Filters: status, text search, customer, customer type, engineer, priority, date range, sort | ✔ | ✔ |
| Pending → Processing → Dispatched → Completed, or Reject with reason | view only | ✔ |
| Dashboard, sent-items ledger with CSV export, stock levels, users | | ✔ |

Stock is reduced automatically, once, when a request is marked dispatched or
completed.

## Screenshots

| Login (two separate logins) | Customer: catalogue + request form |
|---|---|
| ![login](docs/screenshots/login.png) | ![catalogue](docs/screenshots/customer_catalogue.png) |

| Officer dashboard | Request detail with signature check |
|---|---|
| ![dashboard](docs/screenshots/officer_dashboard.png) | ![detail](docs/screenshots/request_detail.png) |

![sent items](docs/screenshots/sent_items.png)
