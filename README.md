# Sallyport

Guarded Android/UEFI boot-slot companion. It keeps the active Android `_b`
slot intact while allowing an explicit, guarded switch to the inactive `boot_a`
slot carrying Mu-Silicium UEFI for a NixOS boot, then handshakes back to
Android on the ESP.

## Why

NixOS on pagani is booted through Mu-Silicium UEFI + systemd-boot from the ESP,
while LineageOS stays on the active `_b` A/B slot. Recovery-based persistence
is blocked by `pvmfw` (pagani testlog 5.202). Sallyport stages Mu-Silicium into
the **inactive** boot slot only on explicit user request, records the handshake
on the ESP, restores the Android active slot with a patched qbootctl, and can
restore stock `boot_a` and clean ESP state before any OTA is affected.

## Components

- `android/` — KernelSU module `sallyport` (`sallyportctl`, `service.sh`,
  `module.prop`, device profiles).
- `nixos/` — NixOS oneshot `sallyport-boot.service` for ESP boot-success
  handshake and patched qbootctl slot restoration.
- `bootctl/` — pinned AOSP `bootctl` sources/patch and prebuilt AArch64 AIDL
  binary used for slot HAL queries.

## Safety model

- Every operation starts with a strict device profile allowlist
  (`profiles/pagani-lineage-23.2.env`): exact device/model/board/SDK/Lineage
  version/build incremental/fingerprint/verified-boot-state and partition
  sizes; mismatches report `unsupported_or_blocked` with
  `audit.blocked_reason`.
- `audit.result=supported_ready` requires profile match + valid HAL queries +
  active/current slot consistency + merge `none` + active slot
  bootable/successful + OTA prefs idle + readable ESP + recognized inactive
  boot class.
- Writes are explicit and guarded:
  - `arm --confirm`: requires inactive boot `stock-known`; backs it up, writes
    zero-padded Mu-Silicium, verifies full readback, writes ESP
    `state=armed`, switches active slot.
  - `rearm --confirm`: requires inactive boot already matches the known
    Mu-Silicium hash and the stock backup is intact; updates only ESP
    `state.env=armed` and switches active slot — **no boot partition write**.
  - `restore --confirm`: writes back the verified stock backup, verifies full
    readback, sets ESP `state=clean`. Does not change the active slot.
- No writes to `vendor_boot`, `init_boot`, `dtbo`, `pvmfw`, GPT, `misc`,
  `vbmeta`, firmware/ARB, or recovery. The active Android slot remains `_b`
  outside the explicit armed window.
- Audit output is kept under `/data/adb/sallyport/status.env` and logs only.
- Installed modules ignore path override environment variables; temporary
  local staging requires `SALLYPORT_DEV_OVERRIDE=1`.

## Build

```sh
nix build .#sallyport-android-module
nix flake check
```

Install the zip as a KernelSU module, then run `su -c 'sh /data/adb/modules/sallyport/sallyportctl audit'`.
The module's `service.sh` performs the read-only audit after
`sys.boot_completed=1`.

For temporary local staging tests (not installed module):

```sh
SALLYPORT_DEV_OVERRIDE=1 \
SALLYPORT_MODDIR=/data/local/tmp/sallyport-stage \
SALLYPORT_DATA_DIR=/data/local/tmp/sallyport-data \
  sh /data/local/tmp/sallyport-stage/sallyportctl audit
```

## NixOS side

`nixosModules.default` provides `services.sallyport.enable`; when armed state
exists on `/boot/EFI/sallyport/state.env`, the oneshot records `state=booted`
and boot metadata on the ESP. When `services.sallyport.restoreSlot = true`,
it restores the previous Android active slot with qbootctl.

**qbootctl safety:** nixpkgs qbootctl 0.2.2 has the upstream slot-switching bug
fixed by linux-msm/qbootctl PR #7 (switching back from `_a` to `_b` left the
real partition type GUID on `_a` and the inactive placeholder
`77036CD4-03D5-42BB-8ED1-37E5A88BAA34` on `_b`). The NixOS module applies
`nixos/qbootctl-pr7.patch` plus `nixos/qbootctl-pagani.patch` locally via
`pkgs.qbootctl.overrideAttrs`. The pagani follow-up patch covers the additional
partitions swapped by OnePlus/Android bootctl (`oplus_sec`, `recovery`,
`uefi`, `pvmfw`, etc.), swaps both-real GUID pairs on real slot changes, and
skips non-existent/mismatched partition pairs instead of aborting. Do not use
unpatched qbootctl 0.2.2 for A -> B slot restoration.

## Non-goals

- No support for devices outside the pagani profile.
- No mutations to `vbmeta`, `misc`, GPT, firmware/ARB, recovery, `pvmfw`, or
  the active Android boot slot content.
- No kexec or Android-kernel-loading path.
