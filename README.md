# Sallyport

Guarded Android/UEFI boot-slot companion. Phase 0 is **read-only audit** and
is intentionally unable to write any Android partition.

## Why

NixOS on pagani is booted through Mu-Silicium UEFI + systemd-boot from the ESP,
while LineageOS stays on the active `_b` A/B slot. Recovery-based persistence
is blocked by `pvmfw` (testlog 5.202). Sallyport is designed to eventually
stage a UEFI boot image into the **inactive** boot slot on explicit user
request, and restore stock state before any OTA can be affected.

## Components

- `android/` — KernelSU module `sallyport` (`sallyportctl`, `service.sh`,
  `module.prop`, device profiles).
- `nixos/` — NixOS oneshot `sallyport-boot.service` for ESP boot-success
  handshake.
- `bootctl/` — pinned AOSP `bootctl` sources/patch and prebuilt AArch64 AIDL
  binary used for slot HAL read-only checks.

## Safety rules for Phase 0

- Only read-only HAL commands are called (`hal-info`, `get-*`,
  `is-slot-*`); `arm`/`restore` are refused by `sallyportctl`.
- Device profile allowlist (`profiles/pagani-lineage-23.2.env`) checks exact
  device/model/board/SDK/Lineage version/build incremental/fingerprint/
  verified-boot-state and partition sizes; mismatches report
  `unsupported_or_blocked` with `audit.blocked_reason`.
- `audit.result=supported_ready` requires profile match + valid HAL queries +
  active/current slot consistency + merge `none` + active slot
  bootable/successful + OTA prefs idle.
- No writes to boot/vendor_boot/init_boot/dtbo/pvmfw/GPT/misc/vbmeta/firmware.
- Audit output is kept under `/data/adb/sallyport/status.env` and logs only.
- Phase 0 does **not** mount/read ESP, classify inactive boot images, backup
  boot or implement arm/restore; those are Phase 1 gates.
- For temporary local tests, path overrides require
  `SALLYPORT_DEV_OVERRIDE=1`; installed module runs ignore override env vars.

## Build

```sh
nix build .#sallyport-android-module
nix flake check
```

Install the zip as a KernelSU module, then run `su -c 'sh /data/adb/modules/sallyport/sallyportctl audit'`.
The module's `service.sh` performs the same read-only audit after
`sys.boot_completed=1`.

After the first `arm --confirm` has written Mu-Silicium to inactive `boot_a`,
subsequent entries from Android can use `rearm --confirm`: it verifies the
inactive boot partition still matches the known Mu-Silicium hash and that the
stock backup is intact, updates only the ESP `state.env` to `armed`, and
switches the active slot without writing `boot_a`. `restore --confirm`
remains the way to return `boot_a` to stock and ESP state to clean.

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

## Non-goals (Phase 0)

- No boot slot switching, boot image backup/flashing, or slot restoration.
- No mutations to `vbmeta`, `misc`, GPT, firmware/ARB, recovery, pvmfw.
- No support for devices outside the pagani profile.
