# Using Dhaksha Inventory from anywhere in the world

A server started on an office PC is only reachable inside that office network.
To reach it from anywhere, the server must be reachable on a **public IP
address**. If you already have one (for example the address you use for
streaming), you can use the same address - Dhaksha Inventory only needs one
free TCP port (8080 by default, any other port works too) and does not disturb
other services on that machine.

There are two possible situations. Find out which one is yours first.

## Situation A - the server runs in the cloud (recommended)

Use the cloud machine that has the public IP address. Nothing has to be
changed in the office network and no port forwarding is needed.

### Linux cloud machine (Ubuntu 22.04+ / Debian 12+)

Log in to the machine (SSH) and run:

```bash
wget https://github.com/mariappanchellam/Dhaksha_Inventory/releases/download/latest/dhaksha-inventory_amd64.deb
sudo apt install ./dhaksha-inventory_amd64.deb
sudo dhaksha-inventory setup-code
```

The server now runs as a service and starts again after every reboot.

### Windows cloud machine

Run `DhakshaInventory-Setup.exe`, tick *Start the server automatically when
Windows starts*, then start it from the Start menu. In *Windows Defender
Firewall → Advanced settings → Inbound Rules → Dhaksha Inventory → Properties
→ Advanced* tick **Public**.

### Open the port in the cloud firewall

The cloud provider blocks all ports by default. On AWS: *EC2 → Instances →
your instance → Security → Security group → Edit inbound rules → Add rule*:
type *Custom TCP*, port `8080`, source `0.0.0.0/0`. If 8080 is already used by
another service on that machine choose another port (Linux: `PORT=` in
`/etc/default/dhaksha-inventory`, then `sudo systemctl restart dhaksha-inventory`).

### First use

1. From any browser open `http://YOUR-PUBLIC-IP:8080`.
2. *Inventory Officer → Create an account* with the setup code.
3. *Settings → Generate a new code* (so the old code cannot be reused).
4. *Parts → Choose the Excel price list…* and pick the `.xlsx` file from your
   own computer - it is uploaded to the cloud server.
5. Customers open the same address, create an account and tell you their key
   fingerprint; you approve them under *Users*.

To move data you already entered on an office PC, stop both servers and copy
the single file `dhaksha_inventory.db`
(Windows: `C:\ProgramData\DhakshaInventory\`, Linux: `/var/lib/dhaksha-inventory/`)
to the same place on the cloud machine.

## Situation B - only if no cloud machine is available: port forwarding

The server keeps running on the office PC; the router forwards outside
connections to it.

1. Give the server PC a fixed address inside the office (router setting
   "DHCP reservation" / "static lease"), e.g. `192.168.1.10`.
2. In the router open **Port forwarding / Virtual server / NAT** and add:
   external port `8080` (TCP) → `192.168.1.10`, internal port `8080`.
   If port 8080 is already used by the streaming service choose another
   external port, e.g. `8090` → `192.168.1.10:8080`.
3. On the server PC the Windows Firewall rule from the installer must allow
   public networks too: *Windows Defender Firewall → Advanced settings →
   Inbound Rules → Dhaksha Inventory → Properties → Advanced → tick Public*.
4. From outside the office (e.g. a phone on mobile data) open
   `http://YOUR-PUBLIC-IP:8080`.

The PC must stay switched on and the server window must stay open (or use the
*start automatically* option).

## What customers type

* Browser: `http://YOUR-PUBLIC-IP:8080`
* Windows customer application / Android app: the same address in the
  *Server address* field.

## HTTPS - do this before real use

Over plain `http://` the passwords are still never transmitted (see
[PUBLIC_KEY_AUTH.md](PUBLIC_KEY_AUTH.md)), but everything else is readable by
anyone on the path: the requests, the customer names, and the session token
that keeps a user signed in. Somebody who captures that token can act as that
user until it expires. Use plain http only for a first test.

For HTTPS you need a **name** instead of a bare number, because certificates
are issued for names:

1. Create a DNS record such as `inventory.yourcompany.com` → your public IP
   (in the DNS settings of your domain).
2. Easiest: install [Caddy](https://caddyserver.com) on the server machine. Its
   whole configuration file (`Caddyfile`) is:

   ```
   inventory.yourcompany.com {
       reverse_proxy localhost:8080
   }
   ```

   Caddy obtains and renews the certificate by itself. Open ports **80 and
   443** to the outside (instead of 8080) and set Dhaksha Inventory to listen
   only locally: Linux `/etc/default/dhaksha-inventory` → `ADDRESS=127.0.0.1`.
3. Everybody now uses `https://inventory.yourcompany.com`.

Alternatively the server can do HTTPS itself if you already have certificate
files: `--cert fullchain.pem --key privkey.pem` (Linux: `EXTRA_ARGS` in
`/etc/default/dhaksha-inventory`).

## Checklist for an internet-facing server

* HTTPS is on.
* The officer password is long and not used anywhere else.
* The officer setup code was regenerated after the officer account was created
  (*Settings → Generate a new code*), so nobody else can create an officer.
* `dhaksha_inventory.db` is backed up regularly.
* New customer accounts need approval (*Settings*, on by default); compare the
  key fingerprint before approving. Accounts can be blocked under *Users*.
