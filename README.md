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
  device/model/board/SDK/Lineage version/verified-boot-state and partition
  sizes; mismatches report `unsupported_or_blocked`.
- No writes to boot/vendor_boot/init_boot/dtbo/pvmfw/GPT/misc/vbmeta/firmware.
- Audit output is kept under `/data/adb/sallyport/status.env` and logs only.

## Build

```sh
nix build .#sallyport-android-module
nix flake check
```

Install the zip as a KernelSU module, then run `su -c 'sh /data/adb/modules/sallyport/sallyportctl audit'`.
The module's `service.sh` performs the same read-only audit after
`sys.boot_completed=1`.

## NixOS side

`nixosModules.default` provides `services.sallyport.enable`; when armed state
exists on `/boot/EFI/sallyport/state.env`, the oneshot records `state=booted`
and boot metadata on the ESP. Slot restoration (`qbootctl`) is intentionally
not implemented in Phase 0 and remains a Phase 1 gate.

## Non-goals (Phase 0)

- No boot slot switching, boot image backup/flashing, or slot restoration.
- No mutations to `vbmeta`, `misc`, GPT, firmware/ARB, recovery, pvmfw.
- No support for devices outside the pagani profile.
