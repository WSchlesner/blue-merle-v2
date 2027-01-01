# Blue Merle v2

[![Build (script)](https://github.com/WSchlesner/blue-merle-v2/actions/workflows/build.yml/badge.svg)](https://github.com/WSchlesner/blue-merle-v2/actions/workflows/build.yml)
[![Build (SDK)](https://github.com/WSchlesner/blue-merle-v2/actions/workflows/sdk-build.yml/badge.svg)](https://github.com/WSchlesner/blue-merle-v2/actions/workflows/sdk-build.yml)
[![License: GPL-2.0](https://img.shields.io/badge/License-GPL--2.0-blue.svg)](#license)
[![Platform](https://img.shields.io/badge/platform-GL--E5800%20(Mudi%207)-orange.svg)](#compatibility)

**Anonymity enhancements for the GL-iNet GL-E5800 (Mudi 7) 5G mobile hotspot** - dual-slot IMEI rotation, MAC/BSSID/SSID/hostname/password randomization, a two-stage SIM-swap flow, and volatile client-MAC storage, controlled from the command line, GL's admin panel, a LuCI admin page, or the device's touchscreen.

A ground-up rewrite of [SRLabs' blue-merle](https://github.com/srlabs/blue-merle) for the Mudi 7. The original targeted the GL-E750 Mudi; the Mudi 7 ships with a completely different modem (Quectel RG650V-NA, integrated MHI instead of USB), a rewritten `gl_modem` wrapper, dual SIM + eSIM support, a touchscreen instead of a hardware switch, and a new UCI layout - so almost all of it had to be rewritten.

> **Legal note:** changing your device's IMEI is restricted or unlawful in some jurisdictions. This software is provided for lawful privacy research and personal use where permitted. You are responsible for compliance with your local laws.

<!-- ──────────────────────────────────────────────────────────────────────────
     MEDIA STILL TO CAPTURE - drop files into assets/ with these exact names,
     then delete each placeholder comment where the file is referenced below:

       assets/videos/sim-swap-flow.mp4             - optional: full two-stage SIM-swap walkthrough (link, not embedded)
     ────────────────────────────────────────────────────────────────────── -->

---

## Table of Contents

- [What's New in 1.2.1](#whats-new-in-121)
- [Features](#features)
- [Compatibility](#compatibility)
- [Quick Start](#quick-start)
- [Usage](#usage)
  - [GL admin panel page](#gl-admin-panel-page)
  - [LuCI admin page](#luci-admin-page)
  - [Command line](#command-line)
  - [Touchscreen trigger](#touchscreen-trigger)
  - [Health check](#health-check)
- [Privacy Settings and Stored Traces](#privacy-settings-and-stored-traces)
- [How It Works](#how-it-works)
  - [What it protects (and what it can't)](#what-it-protects-and-what-it-cant)
  - [Boot sequence](#boot-sequence)
  - [IMEI rotation](#imei-rotation)
  - [IMEI modes](#imei-modes)
  - [SIM-swap flow](#sim-swap-flow)
  - [MAC, BSSID, and SSID randomization](#mac-bssid-and-ssid-randomization)
  - [Volatile client MACs](#volatile-client-macs)
  - [Splash screens](#splash-screens)
- [Configuration Reference](#configuration-reference)
- [Building from Source](#building-from-source)
- [Uninstalling](#uninstalling)
- [Known Gaps](#known-gaps)
- [Project Status](#project-status)
- [Repository Layout](#repository-layout)
- [Acknowledgements](#acknowledgements)
- [License](#license)

---

## What's New in 1.2.1

**Upgrading from 1.0.0? Read [Upgrading from v1.0.0](#upgrading-from-v100) first.**

- The **IMEI prefix (TAC) list is replaced**. In the public database used to check it, the 1.2.0 prefixes belonged to other devices or were not listed. Update if you use random or deterministic mode, then rotate the IMEIs.
- The list now holds 16 prefixes of 5G phones and one hotspot. See [IMEI modes](#imei-modes).
- In deterministic mode the same SIM now gets a different IMEI than before.

### Earlier: 1.2.0

- A **Blue Merle page in GL's own admin panel**, under Applications. LuCI no longer has to be enabled. See [GL admin panel page](#gl-admin-panel-page).
- It shows the current identity and network state, runs the four actions and changes the same settings as the LuCI page.
- Wi-Fi passwords, factory values and the IMSI appear only when you ask for them.
- Installing or removing the package reloads GL's web server, so the panel picks up the change.

Upgrading from 1.1.0 is a normal `opkg install`. Your identity and settings are kept.

### Earlier: 1.1.0

Fixed since 1.0.0:

- With a repeater network connected, wireless rotation and restore could leave the Wi-Fi chip's **built-in MAC** on the air, and other saved networks kept their old MAC.
- During a SIM swap, the temporary IMEIs could register on the network before the final ones were written.
- Airplane mode is now respected: rotation, restore, SIM swap and startup leave the radio off. 1.0.0 turns it back on.
- Upgrading no longer restores, and transmits, the factory identity.
- IMEIs are blanked in GL's eSIM log, and splash frames show even when the screen is asleep.
- Restore Factory turns off **Randomize identity on boot**, so the next startup keeps the restored identity.
- A static IMEI with a wrong check digit is refused by the router, not only by the admin page.
- A word without `--` is refused. In 1.0.0 it was ignored, so `blue-merle sim-swap -h` started a SIM swap.
- Installing the SDK package no longer rotates the wireless identity on the spot.

New:

- Firmware 4.10.x support.
- LAN MAC, USB serial and IPv6 local prefix rotation.
- [Privacy settings](#privacy-settings-and-stored-traces): log level, system log kept in memory, forgetting saved repeater networks and records of other SIMs.
- A cancel screen before the touchscreen SIM swap starts.
- A random IMEI never repeats the current, previous or factory one.
- `blue-merle status` lists the USB serial and IPv6 prefix.
- [Tests](#tests) and a [check of the touchscreen program](#verifying-the-touch-daemon) run on GitHub before every build.

---

## Features

| Feature | Description |
|---|---|
| **Dual IMEI rotation** | Both modem IMEI slots (SIM 1 + SIM 2/eSIM) rotated independently via `AT+EGMR`, persisted to modem NV |
| **Three IMEI modes** | Per-slot: **Random** (Luhn-valid, 5G TAC), **Deterministic** (stable hash of the SIM's IMSI), or **Static** (user-supplied) |
| **Consistent wireless identity** | One router identity per rotation: all BSSIDs share a single prefix and the SSID carries the matching brand name - no mixed vendors across bands |
| **Wireless/system rotation** | BSSIDs, Wi-Fi and LAN MACs, SSID, hostname, Wi-Fi passwords, USB serial and IPv6 local prefix, on demand or on every boot |
| **Stored-trace cleanup** | System log kept in memory by default; identifiers cleared from GL's logs when identity changes |
| **Airplane mode respected** | No Blue Merle operation turns the radio on while airplane mode is on |
| **Two-stage SIM swap** | Throwaway IMEIs written before poweroff; final IMEIs written on next boot *before* the modem first attaches - neither real identity bridges the swap |
| **Volatile client MACs** | `tmpfs` mounted over GL-iNet's client-MAC database - connected-device history never reaches flash |
| **Network visibility** | Per-slot registration state, operator, and signal in the CLI and both web pages |
| **Health check** | `blue-merle check` - read-only self-test of the modem, generator, frames, and services |
| **Control surfaces** | CLI over SSH, a page in GL's admin panel, a LuCI admin page, and a 2-second touchscreen long-press for SIM swap (with a 5-second cancel) |
| **GL-iNet UI sync** | Settings → About Device shows the new IMEI automatically after every rotation |
| **Splash screens** | Eight full-screen status frames written straight to the framebuffer during operations |

---

## Compatibility

| | |
|---|---|
| **Device** | GL-iNet GL-E5800 (Mudi 7) |
| **Firmware** | GL.iNet 4.10.x (OpenWrt 23.05.4); 1.2.0 is tested on 4.10.4. 4.8.3 and 4.8.5 still install, but were last tested with 1.0.0 |
| **Modem firmware** | `RG650VNA01ACR02A04G8G` (same on 4.8.3, 4.8.5 and 4.10.4) |
| **Region** | Tested on the North American model (GL-E5800NA) only |
| **Architecture** | `aarch64_cortex-a53` |
| **Dependencies** | `luci-base`, `lua`, `luabitop` - all present in stock firmware |

The installer verifies the device model and firmware version before touching anything. Unknown firmware versions prompt for confirmation (interactive SSH installs only; non-interactive installs on unknown firmware abort safely).

> **Firmware upgrades remove the package without running its uninstall hooks.** Factory state survives in `/etc/config/blue-merle`, but the modem keeps its rotated IMEIs and GL-iNet's own BSSID randomization stays disabled until you reinstall blue-merle (or restore manually). The system log may also stay set to memory until you reinstall. Reinstall after every firmware upgrade, then repeat the [startup radio test](#sim-swap-flow).

---

## Quick Start

**1. Enable LuCI (optional).** GL's admin panel has its own Blue Merle page, so skip this unless you also want the LuCI one. LuCI is bundled with the firmware, off by default, and needs no internet:

1. Open the GL-iNet web UI at `http://192.168.8.1`
2. Go to **System → Advanced Settings**
3. Click **Install Now** - this just starts the `uhttpd` web server
4. LuCI is now at `http://192.168.8.1:8080`

**2. Install the package.** Each release has two packages with the same features. Download one from the [Releases page](https://github.com/WSchlesner/blue-merle-v2/releases) (or [build it](#building-from-source)):

| Package | Built with | Touchscreen program | Version shown |
|---|---|---|---|
| `blue-merle-v2_<version>-Script-Release.ipk` | `build-ipk.sh`, which packages the files as they are | The committed binary, which [you can verify](#verifying-the-touch-daemon) | 1.2.1 |
| `blue-merle-v2_<version>-SDK-Release.ipk` | The OpenWrt SDK | Compiled from source on GitHub | 1.2.1-1 |

Either works, and the commands below use the Script package. Stay with one kind: `opkg` treats the SDK package as the newer of the two and will not install the Script one over it.

```sh
scp -O blue-merle-v2_1.2.1-Script-Release.ipk root@192.168.8.1:/tmp/
ssh root@192.168.8.1 opkg install /tmp/blue-merle-v2_1.2.1-Script-Release.ipk
```

Expected output:

```
Installing blue-merle-v2 (1.2.1) to root...
Firmware 4.10.4 confirmed supported.
Configuring blue-merle-v2.
blue-merle: capturing factory state...
  IMEI (slot 1):   352000067890125
  IMEI (slot 2):   352000067890133
  WiFi MAC (2.4g): a8:22:42:1a:2b:3c
  SSID:            GL-E5800-1a2b
  Hostname:        GL-E5800
  WiFi keys saved: main + guest
blue-merle: factory state saved to /etc/config/blue-merle
blue-merle: installation complete. Rotate identity via: blue-merle rotate
```

The original device identity is captured **once** at install time and is never overwritten - reinstalls and upgrades preserve it.

**3. Verify and rotate:**

```sh
ssh root@192.168.8.1
blue-merle check     # everything should PASS
blue-merle rotate    # first identity rotation
```

The page is under **Applications → Blue Merle** in GL's admin panel, and under **Services → Blue Merle** in LuCI. Both show the installed version: GL's page at the top, LuCI at the bottom.

> **After installing or upgrading**, open the LuCI page in a private window, or clear the browser's cache for the site. The browser can keep running the previous page, and a hard refresh does not always replace it.

### Upgrading from v1.0.0

v1.0.0 restores your **factory identity** whenever its package is removed, and `opkg` removes the old package during an upgrade. Your factory IMEIs would be written back to the modem and seen by your carrier. To prevent that, run this **before** installing the new version:

```sh
ssh root@192.168.8.1 'chmod -x /usr/bin/blue-merle'
```

The old removal script then skips the restore. It still prints `uninstalled. Factory identity restored.`, but nothing is restored. Your current identity and saved factory values are kept, and the new version installs a working copy of the command. Then install as above, and run `blue-merle check`.

Your 1.0.0 options are kept. New settings start at their defaults, so the system log moves to memory during the upgrade.

If you do not finish the upgrade, undo the step with `chmod +x /usr/bin/blue-merle`.

This is needed only when leaving v1.0.0. Later versions do not restore during an upgrade. Removing the package, or reinstalling the *same* version with `--force-reinstall`, still restores factory values.

If a firmware update already removed Blue Merle, there is nothing to prepare: just install.

---

## Usage

### GL admin panel page

**Applications → Blue Merle** in GL's own admin panel (`http://192.168.8.1`). Nothing has to be enabled first.

![Blue Merle page in GL's admin panel](assets/screenshots/gl-page-status.png)

| Section | Contents |
|---|---|
| **Blue Merle** | Installed version, radio state, last rotation times, and any warning or error. |
| **Identity** | Current IMEIs, Wi-Fi names, BSSIDs, Wi-Fi and LAN MACs, hostname, USB serial, IPv6 local prefix and each SIM's network state. Wi-Fi passwords are masked until you press **Show passwords**. Factory values and the IMSI are only loaded when you press **Show factory values**. |
| **Actions** | Rotate IMEIs, Rotate Wireless/System, SIM Swap and Restore Factory, each after a confirmation, with the command log. |
| **Settings** | The same settings as the LuCI page. Every change saves at once. |

![Factory values shown beside the current ones](assets/screenshots/gl-page-factory.png)

![Actions and settings on the GL admin panel page](assets/screenshots/gl-page-settings.png)

*The identifiers, carrier name and signal strengths in the first two pictures are examples.*

A rotation restarts the Mudi's local network for a few seconds. When a SIM swap powers the Mudi off, the panel returns to its login page.

### LuCI admin page

**Services → Blue Merle** (`http://192.168.8.1:8080`):

![Blue Merle LuCI admin page](assets/screenshots/luci-admin-page.png)

| Section | Contents |
|---|---|
| **IMEI** | Current vs. factory IMEI per slot, IMSI, and live network state (registration / operator / signal - loaded asynchronously). Rotated values are highlighted green. |
| **Wireless/System Identity** | Current vs. factory SSID, BSSIDs, Wi-Fi and LAN MACs, hostname, USB serial, IPv6 local prefix, and the main/guest Wi-Fi passwords (masked, with Show/Hide). |
| **Rotation Options** | Boot-rotation master toggle + per-feature checkboxes; per-slot IMEI mode radios (Random / Deterministic / Static) with inline-validated static IMEI fields; re-attach timeout; touchscreen trigger toggle. Every control saves instantly. |
| **Privacy & Logging** | Blue Merle log level, where GL's system log is kept, forgetting saved repeater networks and records of other SIMs. See [Privacy Settings](#privacy-settings-and-stored-traces). |
| **Actions** | Rotate IMEIs, Rotate Wireless/System, SIM Swap (double-confirmed - powers the device off), Restore Factory. Last-rotation timestamps below. |
| **Last Command Log** | Output of the most recent operation (`/tmp/blue-merle.log`). |

A rotation restarts the Mudi's local network for a few seconds. The page reloads once the Mudi answers again.

### Command line

```sh
blue-merle status            # identity + network registration overview
blue-merle check             # health check (see below)
blue-merle rotate            # rotate both IMEIs, cycle RF, wait for re-attach
blue-merle rotate-wireless   # rotate wireless/system identifiers immediately
blue-merle sim-swap          # stage 1 of the SIM-swap flow (powers off!)
blue-merle restore           # restore every factory value
blue-merle install           # (re-)capture factory state - idempotent
blue-merle help              # full usage, including per-slot mode flags
```

Per-slot IMEI modes can be set for a single run (`--slot1=deterministic --slot2=random`, or `--random`/`--deterministic`/`--static` for both) - invalid modes, unknown options and stray words are refused rather than silently ignored. Persistent mode defaults live in UCI (see [Configuration Reference](#configuration-reference)).

Example `rotate`:

```
blue-merle: disabling RF before IMEI write...
blue-merle: generating IMEIs (slot1=random, slot2=random)...
  Slot 1 IMEI: 354491081234567
  Slot 2 IMEI: 860371059876543
  Slot 1 IMEI confirmed: 354491081234567
  Slot 2 IMEI confirmed: 860371059876543
blue-merle: cycling modem RF for network re-attach...
blue-merle: done.
```

`status` includes a Network section - the first place to look when a SIM won't connect:

```
=== Network ===
  Slot 1: registered (home), operator T-Mobile, signal -77 dBm
  Slot 2: not registered (idle), operator -, signal -
```

<p align="center"><img src="assets/screenshots/gl-about-device.webp" width="280" alt="The Mudi's About Device screen showing both IMEIs"></p>

*GL-iNet's own About Device screen shows the rotated IMEIs automatically. The last digits are covered, and the photo is cropped for this page, so it looks a little blurry.*

### Touchscreen trigger

Hold the **clock in the top-left corner** of the home screen for **2 seconds** to start a SIM swap, no laptop needed. A confirmation screen appears: **tap anywhere within 5 seconds to cancel**. Without a tap the swap starts and the Mudi powers off.

The trigger also works while the Mudi is locked, so anyone holding it can start a SIM swap without your PIN. If that matters to you, switch **Touchscreen Trigger** off.

| From the home screen | From the lock screen |
|:---:|:---:|
| <img src="assets/videos/touchscreen-trigger-unlocked.gif" width="240" alt="Holding the clock on the home screen, then tapping to cancel"> | <img src="assets/videos/touchscreen-trigger-locked.gif" width="240" alt="Holding the clock on the lock screen, then tapping to cancel"> |

*Both clips show a tap cancelling the SIM swap. The wait on the Cancelled screen is shortened.*

The `blue-merle-touch` daemon (a small statically linked C binary, source in `src/`) reads `/dev/input/event0` without grabbing it, so the stock `gl_screen` UI keeps working normally. Guards against accidental triggers:

- 2-second hold required - quick taps are logged and ignored
- 10-second cooldown between triggers
- Blocked while a sim-swap is already in progress (stage file present)
- The 5-second cancel screen

Toggle it under **Touchscreen trigger** on either web page; the choice persists across restarts and reinstalls. Over SSH, save the choice too, or the next install turns the trigger back on:

```sh
uci set blue-merle.options.touch_enabled=0 && uci commit blue-merle
/etc/init.d/blue-merle-touch stop && /etc/init.d/blue-merle-touch disable
```

To turn it back on, set `1`, then `enable` and `start` the service.

### Health check

`blue-merle check` is a read-only self-test - run it any time something seems off, or after a firmware update:

```
=== blue-merle health check ===

Modem:
  PASS  gl_modem present
  PASS  AT socket present (/tmp/modem.CPU.AT.sock)
  PASS  modem answers AT commands
  PASS  IMEI readable (slot 1: 352000067890125)

IMEI generator:
  PASS  lua generator produces valid IMEIs (sample: 356767107342622)
  PASS  TAC pool present (16 TACs)
  PASS  OUI pool present (20 router identities)

Splash frames:
  PASS  all 8 frames present
  PASS  framebuffer present (/dev/fb0)

Services:
  PASS  blue-merle-usb enabled
  PASS  blue-merle-volatile-macs enabled
  PASS  blue-merle-radio-guard enabled
  PASS  blue-merle-wireless enabled
  PASS  blue-merle-sim-swap enabled
  PASS  blue-merle-touch enabled and running
  PASS  client-MAC database is RAM-backed (tmpfs mounted)

State:
  PASS  factory state saved

Result: all checks passed.
```

Exit code is non-zero if anything FAILs, so it can be scripted.

---

## Privacy Settings and Stored Traces

The router records identifiers in places that outlive a rotation. These settings, under **Privacy & Logging** on the admin page, control what is kept.

| Setting | Default | What it does |
|---|---|---|
| **Blue-Merle log level** | Min | No Logs, Min or Verbose. No level records IMEIs, IMSIs, SIM card numbers or MACs. The admin page's **Last command log** is separate: it shows new IMEIs and is held in memory only. |
| **System log** | Keep in memory only | GL's system log is kept in RAM: it is lost at every restart and emptied on IMEI rotation, SIM swap and Restore Factory. **Keep on storage** leaves it on flash with MACs, long numbers and the repeater's lines removed at startup and after each rotation. |
| **Forget saved repeater networks** | Off | Off, on IMEI rotation and SIM swap, or on every rotation including startup. Forgetting also disconnects and clears the Wi-Fi client's files. |
| **Forget records of SIMs not inserted** | Off | Removes GL's APN and PIN records for other SIMs on IMEI rotation and SIM swap. A disabled eSIM profile counts as not inserted. |

Choose storage for the system log while reproducing a problem, then switch back. Lines written after a cleanup, such as the SIM card number or a connected device's MAC logged on reconnect, stay until the next one.

Cleared without a setting:

- GL's Wi-Fi driver command log (every MAC used): on each wireless/system rotation and restore.
- The kernel log and the hotspot's debug logs: on IMEI rotation, SIM swap and Restore Factory.
- IMEIs in GL's eSIM log: at install, at startup and after IMEI changes.
- The client-MAC database never reaches flash ([Volatile client MACs](#volatile-client-macs)).

**Restore Factory** forgets saved repeater networks and records of other SIMs, and cleans the logs, whatever the settings say. Removing the package does not forget networks, and puts GL's own log settings back.

### Repeater networks you keep

Each saved network gets a new random MAC on every wireless/system rotation, including the one at startup. Captive portals and MAC allow-lists will see a new device. A MAC you set by hand in GL's page is left alone.

### USB serial

A computer connected to the USB port sees the Mudi's serial. With **Randomize identity on boot** on, it changes before USB starts. After **Rotate Wireless/System** or **Restore Factory** it applies at once if nothing is plugged into USB; otherwise the connection is left alone and it applies at the next restart. The computer also sees the product name, "Mudi 7 (GL-E5800)".

---

## How It Works

### What it protects (and what it can't)

Blue Merle reduces the **device-identity** trail a mobile hotspot leaves behind: the IMEI broadcast to cell towers, the Wi-Fi MACs/BSSIDs/SSID visible to anyone scanning nearby, the hostname, and the on-flash history of clients that connected. It cannot anonymize what it doesn't control:

- **The SIM is an identity.** The IMSI/ICCID identify the subscriber regardless of IMEI. Rotating the IMEI without swapping the SIM only unlinks the *hardware*; use the SIM-swap flow (new SIM + new IMEI + new location, together) for a clean break.
- **Location and usage patterns correlate.** Re-appearing in the same place, at the same times, with the same traffic patterns can re-link identities no rotation can hide.
- **Upstream traffic is out of scope.** Use a VPN/Tor on top; blue-merle handles the radio identity layer only.

The deterministic IMEI mode trades unlinkability for consistency - see [IMEI modes](#imei-modes).

### Boot sequence

| Priority | Service | What it does |
|---|---|---|
| S03 | `blue-merle-usb` | If boot rotation is enabled: a new USB serial, before GL sets up USB (S04). |
| S9 | `blue-merle-volatile-macs` | Mounts `tmpfs` over `/etc/oui-tertf/` before GL-iNet's client tracker starts - the client-MAC database lives in RAM and evaporates at every reboot. |
| S10 | `blue-merle-wireless` | Puts the system log where the setting says and cleans it. If boot rotation is enabled: rotates MACs, SSID, hostname, Wi-Fi passwords and the IPv6 prefix *before* the APs come up. |
| S16 | `blue-merle-radio-guard` | Only with a SIM swap pending or airplane mode on: turns the radio off before it registers. |
| S23 | `gl_cellular_manager` | GL-iNet's modem init daemon - the first point in boot where the AT socket accepts commands. |
| S25 | `blue-merle-sim-swap` | Only when a sim-swap is pending: waits for the AT socket, disables RF, writes the final IMEIs, re-enables RF. The throwaway IMEI from Stage 1 is replaced before the modem ever attaches. Exits instantly on normal boots. |
| S80 | `gl_screen` | GL-iNet's touchscreen UI daemon. |
| S81 | `blue-merle-touch` | The long-press trigger daemon (procd-managed, auto-respawns). |

### IMEI rotation

1. RF off (`AT+CFUN=4`) - the old IMEI stops transmitting before anything is written
2. Both slots written via `AT+EGMR` (field 7 = Slot 1, field 11 = Slot 2/eSIM), then saved to the modem's backup with `AT+QPRTPARA=1`
3. Both IMEIs read back to confirm the write
4. RF on (`AT+CFUN=1`) + automatic operator re-attach (`AT+COPS=0`), unless airplane mode is on
5. Registration polled via `AT+CEREG?` until attached or the configured timeout (default 120 s)
6. `gl_cellular_manager` restarted so GL-iNet's cached IMEI (Settings → About Device) matches the modem
7. Logs cleared again, since re-attaching records the new identity

A re-attach timeout is **non-fatal**: the warning screen is shown, RF stays on, and the modem keeps retrying in the background - relevant for factory-fresh SIMs whose first activation can take the carrier several minutes.

If a *write* fails, blue-merle deliberately leaves RF **off** rather than transmitting a half-rotated identity, shows the error screen, and prints recovery steps (re-run, `blue-merle restore`, or `gl_modem -B CPU -U 1 AT 'AT+CFUN=1'` to force RF back on).

### IMEI modes

**Random** (default) - a TAC from `tac_pool.json` + 6 random serial digits + Luhn check digit. The pool holds prefixes of 5G devices sold in North America: iPhone, Galaxy and Pixel phones and one Inseego hotspot, each with at least n2, n5, n66 and n77. Two sources agree on the model of each prefix: the community [MoazEb TAC database](https://github.com/MoazEb/tac-database), and either a Swappa listing or an imei.info lookup. Neither is the official GSMA database, so treat the matches as likely, not certain. Band support is from the maker for the iPhones, Pixels and hotspot, and unconfirmed by the maker for the Galaxy phones. This matters: carriers can compare a reported IMEI's expected capabilities against the cell it connects on, and a 4G-only TAC on a 5G NR cell is a contradiction. A Mudi 7 user [reported on the GL.iNet forum](https://forum.gl-inet.com/t/sim-registration-suggestions-of-mudi7-gl-e5800-for-parts-of-europe/68449) being throttled to about 10 Mbps after changing the IMEI; we have not reproduced it. Don't add LTE-only TACs to the pool.

**Deterministic** - `IMEI = luhn(tac_pool[djb2(IMSI) % n] + serial(djb2(IMSI)))`. The same SIM always maps to the same IMEI, useful when a carrier flags frequent IMEI changes on one subscription. **Privacy trade-off:** djb2 is a public, unkeyed hash - anyone who once observes the IMEI+IMSI pairing can re-derive the link forever. Random is strictly better for unlinkability.

**Static** - a user-supplied 15-digit IMEI, its Luhn check digit validated on the router. Written verbatim on every rotation.

A random IMEI never equals the current one, the one from before a SIM swap, the factory one or the other slot's. Deterministic and Static fall back to Random (with a warning) if the IMSI cannot be read, or the static IMEI is unset or has a wrong check digit, so a rotation never fails for those reasons.

### SIM-swap flow

The modem turns its radio on by itself a few seconds into startup. When a SIM swap is unfinished, `blue-merle-radio-guard` (S16) turns it off first, so the temporary IMEIs are never transmitted; the completion step then writes the final IMEIs and turns it on. The same applies when airplane mode is on, which GL's firmware otherwise applies only after the SIMs have registered. Both web pages warn if the radio was already on.

**The margin is small, so retest this after every Mudi 7 firmware update.** On firmware 4.10.4 the modem first answers commands about 36 seconds into startup, the guard's radio-off command goes out by about 38 seconds, and without the guard the radio comes on somewhere between 35 and 39 seconds. The guard found the radio still off in all 7 tested startups, but it has at most a few seconds to spare, and a firmware update can change that. After updating, restart with airplane mode on and again during a SIM swap: the Blue Merle web page must show no startup warning, and the SIMs must not register while airplane mode is on.

The problem with a naive swap: if the modem ever holds *old SIM + new IMEI* (or vice versa), the two identities become linkable. Blue Merle splits the swap across a power cycle so they never coexist on air:

1. **Stage 1** (`blue-merle sim-swap`, touchscreen, or either web page): RF off → random **throwaway** IMEIs written to both slots → state saved → device powers off
2. You swap SIM(s) - and ideally location - while it's off
3. **Stage 2** (S25, automatic on next boot): final IMEIs (per your configured modes) are written *before* the modem's first attach; the throwaway IMEIs never register

If Stage 2 can't reach the modem it leaves the pending state in place and retries next boot - the modem keeps the harmless throwaway identity in the meantime.

<!-- PLACEHOLDER: assets/videos/sim-swap-flow.mp4 - optional full walkthrough:
     trigger → poweroff → SIM swap → boot → Stage 2 splash → new identity in LuCI. Link it here. -->

### MAC, BSSID, and SSID randomization

Every rotation picks **one router identity** - a vendor OUI plus its SSID brand - from the curated pool in `oui_pool.json`:

- All six AP interfaces (`wifi2g/5g/6g` + guests) get the same prefix with random NIC bytes, as one consumer router would. Mixing vendors across bands is a fingerprinting flag no real device exhibits.
- The SSID becomes `<brand>-XXXX` to match (e.g., a Netgear OUI broadcasts `NETGEAR-A3F1`). Vendors whose factory SSIDs aren't brand-prefixed (Google Nest, Meraki) use a generic `HOME-XXXX`, plausible with any OUI.
- The **STA (repeater) interface** gets a *client*-class OUI (Apple/Intel/Samsung laptops and phones) - upstream networks see a client device, not a router.
- The **locally-administered bit** is set on every generated MAC: the Qualcomm `ath11k` driver requires it for runtime channel changes on AP interfaces (GL-iNet's channel co-location in repeater mode breaks without it). This changes the first byte of the vendor's prefix (`a0` becomes `a2`), so **an OUI lookup will not match the brand in the SSID**. Someone who checks can tell the address was generated.

GL-iNet's own `random_bssid` feature is disabled at install (it generates UA MACs on its own schedule) and re-enabled at uninstall. Hostname becomes `router-XXXX`; main and guest networks get independent random 12-hex-character passwords.

The **LAN MAC** (visible to wired and Wi-Fi clients) is rotated too. It takes effect when Wi-Fi reloads after **Rotate Wireless/System**, `blue-merle rotate-wireless` or a restore, and at startup for a rotation on boot.

### Volatile client MACs

GL-iNet's `gl_clients` daemon keeps a persistent database of every client MAC that ever connected, at `/etc/oui-tertf/client.db` on flash. At S9 blue-merle deletes the on-flash copy and mounts a `tmpfs` over the directory - the daemon keeps writing without knowing it's writing to RAM, and the history starts empty every boot.

(The old file is unlinked, not overwritten: the Mudi 7's overlay is ext4 on eMMC, whose flash translation layer remaps writes - overwrite-in-place tools like `shred` are ineffective there. The tmpfs mount is the real protection.)

### Splash screens

During operations, blue-merle stops `gl_screen` and writes pre-rendered frames (240×320 RGB565) directly to `/dev/fb0`:

| SIM Swap? | Cancelled | SIM Swap | Rotating |
|:---:|:---:|:---:|:---:|
| <img src="screens/previews/confirm.png" width="180" alt="SIM Swap? screen"> | <img src="screens/previews/cancelled.png" width="180" alt="Cancelled screen"> | <img src="screens/previews/simswap.png" width="180" alt="SIM Swap screen"> | <img src="screens/previews/rotating.png" width="180" alt="Rotating screen"> |
| <img src="assets/screenshots/device-confirm.webp" width="180" alt="SIM Swap? screen on the Mudi 7"> | <img src="assets/screenshots/device-cancelled.webp" width="180" alt="Cancelled screen on the Mudi 7"> | <img src="assets/screenshots/device-simswap.webp" width="180" alt="SIM Swap screen on the Mudi 7"> | <img src="assets/screenshots/device-rotating.webp" width="180" alt="Rotating screen on the Mudi 7"> |

| Done | Restoring | Warning | Error |
|:---:|:---:|:---:|:---:|
| <img src="screens/previews/done.png" width="180" alt="Done screen"> | <img src="screens/previews/restoring.png" width="180" alt="Restoring screen"> | <img src="screens/previews/warning.png" width="180" alt="Warning screen"> | <img src="screens/previews/error.png" width="180" alt="Error screen"> |
| <img src="assets/screenshots/device-done.webp" width="180" alt="Done screen on the Mudi 7"> | <img src="assets/screenshots/device-restoring.webp" width="180" alt="Restoring screen on the Mudi 7"> | <img src="assets/screenshots/device-warning.webp" width="180" alt="Warning screen on the Mudi 7"> | <img src="assets/screenshots/device-error.webp" width="180" alt="Error screen on the Mudi 7"> |

*In each pair, the top picture is the screen as it is drawn and the bottom one is a photo of it on the Mudi 7. The photos are cropped and straightened for this page, so some of them look blurry.*

| Frame | Shown when |
|---|---|
| `confirm` | The clock was held on the touchscreen. Tap anywhere within 5 seconds to cancel |
| `cancelled` | That tap cancelled the SIM swap. Nothing was changed |
| `simswap` | SIM swap Stage 1: the Mudi is about to turn off |
| `rotating` | An IMEI rotation, or SIM swap Stage 2 at the next startup |
| `done` | A rotation or restore finished and the modem re-registered, or Stage 2 wrote the final IMEIs |
| `restoring` | Restore Factory in progress |
| `warning` | Soft failure: IMEIs written but no re-registration within the timeout (the modem keeps trying) |
| `error` | Hard failure: the IMEIs could not be generated or written. **The radio is left off** until recovered |

Frames are generated by `screens/generate.py` (Python 3, Pillow and the DejaVu fonts, dev-side only - the device never needs Python) and committed as binaries. To modify: edit the `FRAMES` list, run `python3 generate.py`, commit the regenerated `.rgb565` files and PNG previews.

Implementation note: `gl_screen` respawns via procd, so a plain `stop` would repaint over our frame within seconds - `_screen_splash` first removes it from procd's watch list (`ubus call service delete`), then stops it, then writes the frame. A separate GL-iNet boot process draws a progress bar at a fixed screen position during early boot; the `rotating`/`done` layouts leave that row empty so Stage 2 splashes aren't overdrawn.

---

## Configuration Reference

Everything lives in `/etc/config/blue-merle` (standard UCI, readable by root only). The `factory` section records the original values once; the `options` section is yours:

```
config blue-merle 'options'
    option randomize_on_boot    '1'        # rotate wireless identity at every boot
    option randomize_mac        '1'        # per-feature toggles for boot + rotate-wireless
    option randomize_ssid       '1'
    option randomize_hostname   '1'
    option randomize_password   '1'
    option rotate_usb           '1'        # USB serial
    option rotate_ipv6          '1'        # IPv6 local prefix
    option log_level            'min'      # none | min | verbose
    option syslog_store         'memory'   # memory | storage
    option clear_repeater       'off'      # off | identity | all
    option clear_sim_records    '0'
    option imei_mode_slot1      'random'   # random | deterministic | static
    option imei_mode_slot2      'random'
    option static_imei_slot1    ''         # used when the slot's mode is 'static'
    option static_imei_slot2    ''
    option register_timeout     '120'      # seconds to wait for re-attach (10-600)
    option touch_enabled        '1'        # touchscreen trigger preference
```

All values are editable from either web page (changes apply instantly) or via `uci set blue-merle.options.<name>=<value> && uci commit blue-merle`. The admin page validates every value before saving it. A value set with `uci` is not checked when saved: an invalid IMEI mode or static IMEI falls back to Random.

---

## Building from Source

Three paths, depending on your workflow:

### 1. `build-ipk.sh` - no SDK required

```sh
git clone https://github.com/WSchlesner/blue-merle-v2.git
cd blue-merle-v2
./build-ipk.sh
```

Needs `bash`, `tar`, `gzip`, `ar` and `file`. Produces `blue-merle-v2_1.2.1-Script-Local.ipk` from the `files/` tree and `src/gl-page/`, bundling the pre-compiled `blue-merle-touch` binary. **Use for:** day-to-day development and offline builds.

### 2. OpenWrt SDK - `Makefile`

A standard OpenWrt package recipe that compiles `src/blue-merle-touch.c` from source (no committed-binary trust required):

```sh
# Use the 23.05.4 ipq807x/generic SDK - the same OpenWrt release the GL-E5800
# firmware is based on, and the same aarch64_cortex-a53 musl ABI. (The
# GL-E5800's SoC has no upstream SDK of its own; another 23.05.4
# aarch64_cortex-a53 target should work too, but has not been tried.)
curl -fLO https://downloads.openwrt.org/releases/23.05.4/targets/ipq807x/generic/openwrt-sdk-23.05.4-ipq807x-generic_gcc-12.3.0_musl.Linux-x86_64.tar.xz
tar -xJf openwrt-sdk-23.05.4-*.tar.xz && cd openwrt-sdk-23.05.4-*/

ln -s /path/to/blue-merle-v2 package/blue-merle-v2
make defconfig
make package/blue-merle-v2/compile V=s
```

Output: `bin/packages/aarch64_cortex-a53/base/blue-merle-v2_1.2.1-1_aarch64_cortex-a53.ipk`. **Use for:** reproducible/auditable builds or opkg feed submission.

### 3. GitHub Actions - both build paths, automatically

Two build workflows run on every pull request into `main`, push to `main`, and release tag. Each first runs the [tests](#tests) and the [touch daemon check](#verifying-the-touch-daemon) ([`tests.yml`](.github/workflows/tests.yml)), and builds only if they pass:

| Workflow | What it does | Output |
|---|---|---|
| [`build.yml`](.github/workflows/build.yml) | Fast path - runs `build-ipk.sh` (bundles the pre-compiled touch daemon) | `blue-merle-v2_<version>-Script-{CI\|Release}.ipk` |
| [`sdk-build.yml`](.github/workflows/sdk-build.yml) | Downloads the pinned 23.05.4 SDK (checksum-verified) and compiles everything from source via the `Makefile` | `blue-merle-v2_<version>-SDK-{CI\|Release}.ipk` |

Both upload their IPK as a workflow artifact (retained 30 days). On a `v*.*.*` tag, a GitHub Release is created with **both** IPKs attached - the SDK build is the fully-from-source option:

```sh
git tag v1.2.1 && git push origin v1.2.1
```

The full release procedure - version bumping, tagging rules, and a command
reference - is documented in [docs/RELEASING.md](docs/RELEASING.md).

### Rebuilding the touch daemon

If you change `src/blue-merle-touch.c`, cross-compile the static aarch64 binary (Docker + QEMU binfmt). Installing a release needs none of this.

On an x86 computer, Docker first needs ARM emulation registered (lasts until the computer restarts):

```sh
docker run --privileged --rm tonistiigi/binfmt --install arm64
```

Then build:

```sh
docker run --rm --platform linux/arm64 \
  -v $(pwd)/src:/src -v $(pwd)/files/usr/bin:/out \
  alpine:3.20 \
  sh -c 'apk add --no-cache gcc musl-dev linux-headers && \
         gcc -O2 -s -static -o /out/blue-merle-touch /src/blue-merle-touch.c'
```

Commit the resulting binary so path 1 and CI can bundle it, and put its new
SHA-256 in the section below. The `-s` flag strips debug symbols at link time -
`build-ipk.sh` refuses to package an unstripped binary.

### Verifying the touch daemon

`blue-merle-touch` is the only compiled program in this repository; everything else is script you can read as it is. You do not have to trust the committed binary: you can check that it is built from [`src/blue-merle-touch.c`](src/blue-merle-touch.c). With ARM emulation registered (above), run this from the repository root:

```sh
docker run --rm --platform linux/arm64 -v "$PWD:/r:ro" alpine:3.20 sh /r/tests/verify_touch.sh
```

It rebuilds the program and compares the two byte for byte. Expected SHA-256:

```
31cc816703750d8933f18dea4f6df0e3e6e5a9c5fd2174504254673db973a95d  files/usr/bin/blue-merle-touch
```

GitHub runs the same check before every build, so a program that does not match the source cannot be built or released.

To check the copy inside a downloaded `Script` package:

```sh
tar -xzOf blue-merle-v2_<version>-Script-Release.ipk ./data.tar.gz | tar -xzO ./usr/bin/blue-merle-touch | sha256sum
```

The `SDK` package does not use the committed binary: it compiles the source with the OpenWrt toolchain, so its program has a different hash. Choose it if you would rather not run the committed one, or [build it yourself](#2-openwrt-sdk---makefile).

### Tests

The tests need no router. They run in a throwaway Alpine container, whose shell closely matches the router's:

```sh
docker run --rm -v "$PWD:/r:ro" alpine:3.20 sh /r/tests/ci.sh
```

This checks the syntax of the shell, Lua, JSON and JavaScript files, runs the unit tests (`tests/*_test.sh`), then runs the real scripts end to end against a fake router and modem (`tests/e2e/`). GitHub runs the same command before every build. The tests cannot show how real firmware or a real modem behaves, so test each new firmware update on a device.

### Development deploy

`./deploy.sh [host]` (default `root@192.168.8.1`) copies the working tree straight onto a device over SCP and re-registers the services - fast iteration without rebuilding the IPK. It does **not** run factory capture; run `blue-merle install` manually if needed.

---

## Uninstalling

```sh
opkg remove blue-merle-v2
```

`prerm` stops and disables all services and **restores the full factory identity** (IMEIs, MACs, SSIDs, passwords, hostname, USB serial, IPv6 prefix) and GL's log settings, and removes both web pages; `postrm` re-enables GL-iNet's BSSID randomization and removes runtime state. With airplane mode on, the factory IMEIs are written but not transmitted. Factory state in `/etc/config/blue-merle` is intentionally left behind so a future reinstall keeps the original values - delete it for a clean slate:

```sh
rm /etc/config/blue-merle
```

---

## Known Gaps

Blue Merle does not change these:

- **Device ID and Device S/N** come from the factory partition. GL's services can read them; whether they send them has not been checked.
- **USB:** the diagnostic function holds a fixed hardware serial. A Linux computer was offered only the network connection, so it could not read it; Windows and macOS have not been checked.
- **GL's own records:** the eSIM database keeps SIM card numbers, and the traffic classifier (`netifyd`) keeps a permanent agent ID.

---

## Project Status

1.2.1 changes the IMEI prefix list. The SDK-built package was installed as an upgrade from 1.2.0 on a GL-E5800NA with firmware 4.10.4. After one IMEI rotation both SIMs registered on the network with new IMEIs from the list. How carriers treat these identities over time has not been tested.

1.2.0 adds the GL admin panel page. On the same router it was used for both rotations, a SIM swap, the settings and the hidden values, in all three panel themes, and installed as an upgrade from 1.1.0, then as the SDK-built package. Restore Factory has not been run from the new page.

1.1.0 was tested on a GL-E5800NA with firmware 4.10.4 and live SIMs: IMEI rotation in all three modes and re-registration, airplane mode, SIM swap, Restore Factory, upgrade from 1.0.0, wireless/system rotation by hand and at startup, saved repeater networks, the USB serial with and without a computer connected, the log settings, the touchscreen trigger and its cancel screen, and installing the SDK-built package.

**Future testing:**

- [ ] The EU model (Blue Merle has only been tested on the North American model)

---

## Repository Layout

```
blue-merle-v2/
├── build-ipk.sh                 IPK builder (no SDK; control scripts inlined)
├── Makefile                     OpenWrt SDK package recipe
├── deploy.sh                    dev deploy over SCP
├── src/blue-merle-touch.c       touchscreen daemon (C, statically linked)
├── src/gl-page/                 the GL admin panel page, joined into one file when packaged
├── screens/
│   ├── generate.py              RGB565 frame generator (dev-side, Python+Pillow)
│   └── previews/                PNG previews of the frames (embedded above)
├── tests/                       ci.sh, unit tests, fake-router run, touch program check (no router)
├── docs/RELEASING.md            how to cut a release
├── docs/releases/               release notes, one file per version
├── assets/                      README screenshots and videos
└── files/                       package payload (mirrors the device filesystem)
    ├── usr/bin/blue-merle       CLI entry point (ash)
    ├── usr/bin/blue-merle-touch pre-compiled touch daemon
    ├── usr/libexec/blue-merle   backend for both web pages (JSON)
    ├── usr/lib/oui-httpd/rpc/   what the GL admin panel page may ask for
    ├── usr/share/oui/menu.d/    its entry in the GL panel's menu
    ├── lib/blue-merle/
    │   ├── functions.sh         AT helpers, IMEI/MAC/SSID generation, RF and splash control
    │   ├── privacy.sh           logging, saved networks, factory IDs, cleanup
    │   ├── syslog.sh            where GL's system log is kept and what is cleared
    │   ├── usb.sh               the USB serial a computer sees
    │   ├── prune_records.lua    removes records of SIMs that are not inserted
    │   ├── imei_generate.lua    TAC-pool IMEI generator (random + deterministic)
    │   └── luhn.lua             Luhn checksum module
    ├── etc/init.d/              usb (S03), volatile-macs (S9), wireless (S10),
    │                            radio-guard (S16), sim-swap stage 2 (S25), touch (S81)
    ├── usr/share/blue-merle/
    │   ├── tac_pool.json        5G TACs for IMEI generation
    │   ├── oui_pool.json        router + client OUIs with SSID brand mapping
    │   └── screens/*.rgb565     pre-rendered splash frames
    └── www/…/blue_merle.js      LuCI2 admin page (vanilla JS view)
```

---

## Acknowledgements

- **[SRLabs](https://www.srlabs.de) / [srlabs/blue-merle](https://github.com/srlabs/blue-merle)** - the original design, threat model, and v1 implementation this port is built on.

## License

**GPL-2.0-only** - see [LICENSE](LICENSE).

The original [SRLabs blue-merle](https://github.com/srlabs/blue-merle) is licensed under the BSD 3-Clause License; code derived from it (`files/lib/blue-merle/luhn.lua`) retains SRLabs' copyright, and their full BSD notice is reproduced in [NOTICE](NOTICE) as its terms require. BSD 3-Clause code may be incorporated into a GPL-2.0 work; the combined project is distributed under GPL-2.0-only.
