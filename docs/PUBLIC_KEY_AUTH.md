# Public key / private key authentication - how it works in Dhaksha Inventory

This note teaches the idea first, then shows exactly where each step lives in
the code so you can follow it in Qt Creator.

## 1. The idea in one picture

A **key pair** is two numbers that are created together:

| Key | Who has it | What it can do |
|-----|------------|----------------|
| **Private key** | Only the user. It never leaves the user's device. | **Create** a signature |
| **Public key** | Anybody. The server stores it. | **Check** a signature |

The mathematics (here: the Ed25519 elliptic curve) guarantees two things:

1. A signature that the public key accepts can only have been made with the
   matching private key.
2. Knowing the public key does **not** let you calculate the private key.

Think of a wax seal: everybody knows what your seal looks like (public key) and
can recognise it, but only you own the stamp (private key) that makes it.

### Why this is better than a normal password login

With a normal login the browser sends the password to the server and the server
keeps a password hash. Whoever steals that database, or listens on the wire,
gets something they can use to log in.

With public-key login the server holds **nothing secret about the user**. A
stolen database contains public keys only - and a public key cannot sign.

## 2. Login = "prove you own the private key" (challenge - response)

```
   Browser (customer / officer)                      Dhaksha server
   ----------------------------                      --------------
1. user types user name + password
2. password --Argon2id--> private key
   (done locally, ~1 second, on purpose)
3. "I am ravi, let me in"            ───────────►
                                                     4. makes 32 random bytes
                                     ◄───────────       (the "challenge" / nonce)
5. signature = Sign(private key,
                    "login" + ravi + nonce)
6. sends ONLY the signature          ───────────►
                                                     7. Verify(public key of ravi,
                                                               same text, signature)
                                                     8. OK -> issues a session token
                                     ◄───────────       valid for 12 hours
9. every later request carries the token
```

Important details:

* **The nonce is new every time and can be used once.** Someone who records a
  login cannot replay it later - the old signature does not match the next
  challenge.
* **The password is never transmitted**, not even in hashed form. It is only
  the local "key to the key".
* The session token is random; the database stores only its hash.

## 3. Where does the private key come from?

A private key is just 32 secret bytes. Asking users to carry a key file around
is impractical for a web site that must work "from any corner of the world", so
the key is **derived from the user name and password every time you sign in**:

```
seed        = Argon2id(password, salt = hash(user name), 32 MiB, 3 passes)
private key,
public key  = Ed25519 key pair made from that seed
```

* Same user name + same password -> same key pair, on any computer or phone.
* Argon2id is deliberately slow and memory hungry, so guessing passwords is
  expensive for an attacker.
* The key exists only in memory while you are signed in and is wiped on sign
  out.

Consequences you should know:

* There is **no "forgot password"**. A new password means a new key pair, i.e.
  a new account (the officer can block the old one).
* The password should be long (the app requires 10+ characters), because the
  public key is, in effect, a very slow password hash.

## 4. Registration

The browser derives the key pair and sends the **public key** plus a
"proof of possession": a signature over `register + user name + public key`.
The server verifies it and stores the public key. That is all it keeps.

An **inventory officer** account additionally needs the *officer setup code*
which the server prints on first start (and which the officer can regenerate
under *Settings*).

## 4a. "How do we give the public key to the customer?" - you don't

Nobody hands out keys. This is the part that is different from, say, SSH keys
or licence files:

| Question | Answer |
|----------|--------|
| Who creates a customer's key pair? | The customer's own browser / app, at the moment they choose their password. |
| Who has the customer's **private** key? | Only the customer (it is recreated from the password each time they sign in). |
| Who has the customer's **public** key? | The server. The app sent it automatically when the account was created. |
| What does the inventory officer give the customer? | Only the **web address** of the server. |
| What does the customer give the officer? | Nothing is required. To be safe, the short **key fingerprint** (see below). |

So with the server in the cloud the flow is exactly the same as on a local
network: the keys are made on each user's device and the public halves meet on
the server.

### Approval: deciding who may use an internet-facing server

On the internet anybody can open the sign-up form. Therefore a new customer
account is **locked until the inventory officer approves it** (*Users →
Approve*; can be switched off under *Settings*).

1. The customer creates an account. The app shows a **key fingerprint**, e.g.
   `A747-742B-7495-59F0` - a short checksum of their public key.
2. The customer tells the officer the fingerprint (phone, WhatsApp, e-mail).
3. The officer opens *Users*, finds the waiting account, compares the
   fingerprint shown there with the one the customer read out, and presses
   *Approve*.

Comparing the fingerprint is what proves that the public key stored on the
server really belongs to that person, and not to somebody who registered an
account in their name. It is the same idea as checking a certificate
fingerprint.

An officer account can only be created with the **officer setup code**. On a
cloud server generate a new code right after creating your officer account
(*Settings → Generate a new code*).

## 5. Bonus: every request is digitally signed

Login proves *who is connected*. A signature on a document proves *who wrote
it and that it has not changed*. The app uses the same key pair for this:

1. The customer's browser builds the request as JSON text
   (date, engineer, customer type, CRM ticket, parts ...).
2. It signs that exact text with the private key.
3. The server verifies the signature and stores **text + signature**.
4. Whenever anybody opens the request, the server verifies it again and the
   screen shows **"Digital signature verified"**.

If anyone altered a stored request - even directly in the database - the
signature would stop matching and the screen would show a red warning. Together
with the database triggers that reject updates, this is what makes a submitted
request **non-modifiable** and **non-repudiable** (the customer cannot later
say "I did not order that").

## 6. Three small rules that keep signatures safe

* **Different prefix for each purpose** ("domain separation"). The signed text
  always starts with `dhaksha-inventory/v1/login`, `/register` or `/request`,
  so a login signature can never be reused as a request signature.
* **Never sign something the other side fully chooses without a prefix.**
* **Use HTTPS in production.** Signatures stop impersonation, but HTTPS is
  still required so nobody can read the traffic, steal a session token, or
  hand the browser a modified copy of the application itself.

## 7. Code map

| Step | File | Function |
|------|------|----------|
| Derive key pair from password | `shared/crypto.cpp` | `deriveKeyPair()` |
| Sign / verify | `shared/crypto.cpp` | `sign()`, `verify()` |
| Texts that get signed | `shared/crypto.cpp` | `loginMessage()`, `registerMessage()`, `requestMessage()` |
| Client login flow | `client/Backend.cpp` | `login()`, `startChallenge()` |
| Client registration | `client/Backend.cpp` | `registerAccount()` |
| Client signs a request | `client/Backend.cpp` | `submitRequest()` |
| Server: store public key, hold new customers for approval | `server/ApiServer.cpp` | `handleRegister()` |
| Server: issue challenge | `server/ApiServer.cpp` | `handleChallenge()` |
| Server: verify, open session | `server/ApiServer.cpp` | `handleLogin()` |
| Server: verify signed request | `server/ApiServer.cpp` | `handleSubmit()` |
| Server: check token on each call | `server/ApiServer.cpp` | `authenticate()`, `guarded()` |

The cryptographic primitives come from **Monocypher** (`third_party/monocypher`),
a small audited C library: Argon2id, EdDSA on Curve25519 (with BLAKE2b) and
BLAKE2b hashing. No cryptography was hand-written for this project.

## 8. Try it yourself

1. Start the server and create two accounts.
2. Open *Users* in the officer login: each account shows its public-key
   fingerprint. The same fingerprint appears in the top bar of that user.
3. Open the SQLite file: `sqlite3 dhaksha_inventory.db "select username, hex(public_key) from users"`
   - you will find public keys, and no passwords anywhere.
4. Try `update requests set crm_ticket='X' where id=1;` - SQLite refuses with
   *"submitted requests are immutable"*.
