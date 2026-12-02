# Using Dhaksha Inventory from anywhere in the world

A server started on an office PC is only reachable inside that office network.
To reach it from anywhere, the server must be reachable on a **public IP
address**. If you already have one (for example the address you use for
streaming), you can use the same address - Dhaksha Inventory only needs one
free TCP port (8080 by default, any other port works too) and does not disturb
other services on that machine.

There are two possible situations. Find out which one is yours first.

## Situation A - the public IP belongs to a server (cloud VM / hosted machine)

Typical for AWS, Azure, a data-centre machine. Install Dhaksha Inventory **on
that machine**.

1. Copy the installer to the server and install it:
   * Linux (Ubuntu / Debian): `sudo apt install ./dhaksha-inventory_amd64.deb`
     - it runs as a service and starts on boot.
   * Windows Server: run `DhakshaInventory-Setup.exe`, tick *Start the server
     automatically*, start it from the Start menu.
2. Open the port in the provider's firewall. On AWS this is the instance's
   **Security Group**: add an *Inbound rule*, type *Custom TCP*, port `8080`,
   source `0.0.0.0/0` (anywhere). On Linux with `ufw`: `sudo ufw allow 8080/tcp`.
3. From any browser in the world open `http://YOUR-PUBLIC-IP:8080`.
4. Create the officer account with the setup code
   (`sudo dhaksha-inventory setup-code` on Linux, *Show officer setup code* on
   Windows) and import the Excel price list under *Parts*.

To move the data you already entered on the office PC, stop both servers and
copy the single file `dhaksha_inventory.db`
(Windows: `C:\ProgramData\DhakshaInventory\`, Linux: `/var/lib/dhaksha-inventory/`)
to the same place on the new machine.

## Situation B - the public IP is the address of your office internet line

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
* Unknown customer accounts can be blocked under *Users*.
