# Sallyport

Guarded Android/UEFI boot-slot companion for pagani. It keeps Android and a
UEFI environment (Mu-Silicium UEFI -> ESP systemd-boot -> payload) in opposite
A/B slots and switches between them with a tiny persistent `boot-next` token
on the ESP.

## Model

- **Targets**: `android` and the **UEFI environment** (not NixOS itself). NixOS is
  the UEFI payload that currently hosts Sallyport's management agent.
- **Dynamic slots**: the current booted slot is the running side; the other slot
  is the switch target. No fixed `a=UEFI`/`b=Android` assumption. The Android
  profile still guards device/build/OTA/active-slot safety; only the inactive
  target slot is ever written.
- **Payload management is separate from switching**:
  - `payload update --confirm` installs the bundled un-padded Mu-Silicium boot
    image into the other slot (zero-padded to partition size, full readback
    hash check, per-slot immutable stock backup), without changing active slot.
  - `boot one-time --confirm` switches to the other slot and writes
    `boot-next=<current slot>`. The target-side agent consumes it after boot
    success and switches active back for the next reboot.
  - `boot switch --confirm` clears `boot-next` and switches to the other slot;
    the target stays active persistently.
  - `decommission --confirm` explicitly restores that slot's stock backup and
    clears `boot-next`; it is not a switch fallback.
- **ESP only stores one token**: `/EFI/sallyport/boot-next` is empty/absent
  (do nothing) or one letter `a`/`b` (seed active slot). There is no state
  machine/channel/reader guard/checksum on the ESP. Logs/backups/descriptors
  stay in local persistent storage.
- **Ordering**: `one-time` writes the token before `set-active-slot`; `switch`
  clears the token before `set-active-slot`. Failures roll back best-effort.
  Agents consume the token once per boot after boot success and retry only on
  the next boot if applying/clearing failed.
- **Bundled payload**: the KernelSU module zip carries the un-padded Mu-Silicium
  boot image and `payload/uefi/manifest.env` (raw/padded sizes and hashes).
  `outdated` payloads show a warning and require explicit extra confirmation
  (`--allow-outdated` / WebUI second confirmation), never auto-flash; missing or
  unknown payloads block switching and prompt `payload update`. Custom images
  and online downloads are not supported in v1.
- **WebUI**: offline Material Design 3/Material You UI using vendored MDUI 2.1.5
  (`webroot/`), plus `service.sh` boot-completed agent.

## Install (KernelSU module zip)

Build the module zip and install it through KernelSU Manager (or `ksud module
install`) rather than copying files into `/data/adb/modules/sallyport`:

```sh
nix build .#sallyport-android
# Install the resulting sallyport-android-0.3.0.zip in KernelSU Manager
# (Modules -> Install from storage), or via ksud module install <zip>.
```

The zip contains `customize.sh` which requests KernelSU hot install and runs
`set_perm` for `service.sh`, `sallyportctl`, and `bin/bootctl-aidl-arm64`,
so executable bits/SELinux context are handled by KernelSU. Updating the zip
updates scripts, WebUI, payload image, and manifest together. Writes to an
actual boot partition still happen only through `sallyportctl payload update`
(guarded, explicit confirmation, readback); KernelSU module installation does
not flash boot slots.

## Android commands

```sh
su -c '/data/adb/modules/sallyport/sallyportctl status'
su -c '/data/adb/modules/sallyport/sallyportctl status --json'
su -c '/data/adb/modules/sallyport/sallyportctl payload update --confirm'
su -c '/data/adb/modules/sallyport/sallyportctl boot one-time --confirm'
su -c '/data/adb/modules/sallyport/sallyportctl boot switch --confirm'
su -c '/data/adb/modules/sallyport/sallyportctl decommission --confirm'
```

`service.sh` waits for `sys.boot_completed=1` once, runs `sallyportctl agent`
to consume `boot-next`, then records `status` output to
`/data/adb/sallyport/service.log`.

Legacy `arm`/`rearm`/`restore`/`disarm` are removed; the commands now fail with
guidance to use `payload update`, `boot one-time|switch`, or `decommission`.

## NixOS side

`nixosModules.default` provides `services.sallyport.enable` and installs
`sallyportctl` in `environment.systemPackages`. `sallyport-boot.service` runs
`agent` at stage2: it caches the current booted slot, reads `boot-next`, and if
it is `a`/`b` applies it with patched qbootctl, verifies active slot, then clears
the token. Empty token does nothing; invalid token fails closed and is
preserved. NixOS does **not** validate Android payloads (deliberately: only the
token and active/current slots are considered). `sallyportctl boot one-time|switch`
is available on NixOS for symmetric switching; `boot switch` / `boot one-time`
never reboot automatically (`reboot_required=yes`).

The module applies `nixos/qbootctl-pr7.patch` plus `nixos/qbootctl-pagani.patch`
to nixpkgs qbootctl 0.2.2 locally.

## Build and tests

```sh
nix flake check
nix build .#sallyport-android
```

Checks include BusyBox `sh -n` syntax, version consistency, payload manifest
and padded-hash verification, MDUI asset hashes, zip layout, and offline unit
tests (`tests/run-tests.sh`) with mock bootctl/qbootctl/device/ESP files.

## Safety / limitations

- No writes to `vbmeta`, `pvmfw`, ABL, GPT, `misc`, or firmware/ARB; no kexec.
- Profile mismatch, OTA busy, active/current mismatch (for payload/decommission),
  or malformed/unknown `boot-next` fails closed.
- First version supports only the bundled Mu-Silicium payload and only NixOS as
  the UEFI management payload; other UEFI payloads cannot auto-consume
  `boot-next`.
- WebUI and KernelSU module install path are offline-verified only; hardware
  testing is still required before relying on them on the phone.


## License

Sallyport is licensed under **GPL-3.0-only** (see `LICENSE`). Bundled
third-party components retain their own licenses: AOSP `bootctl` source/NOTICE
under Apache-2.0 (`bootctl/NOTICE`) and vendored MDUI 2.1.5 under MIT
(`webroot/mdui-LICENSE`). The qbootctl patches apply to GPL-3.0-or-later
qbootctl; see their headers/upstream.
