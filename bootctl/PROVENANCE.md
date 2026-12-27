# bootctl source and artifact provenance

Sallyport uses AOSP `bootctl` (Apache-2.0) as a thin CLI over the vendor
`android.hardware.boot.IBootControl/default` AIDL HAL. We do not reimplement
GPT/misc slot parsing.

## Sources

Fetched from LineageOS `lineage-23.2`:

- `system/extras/bootctl/bootctl.cpp`
  - repo: `LineageOS/android_system_extras`
  - commit: `52c6bff46ba509eae3ae016e6cd7724d377d5da1`
  - upstream original in `source/bootctl.orig.cpp`
    (sha256 `66161c14a7533d236f0a7eed1d5085bc92f978d0432c78d3cfb6d2f1095b965f`),
    patched source in `source/bootctl.cpp`
    (sha256 `cba26874edbc161e89624f087d8183018aad10d583c921b83ba92350185cb715`);
    `bootctl-minimal.patch` applies with `patch` to the upstream file.
  - `bootctl/NOTICE`: same commit (included here for Apache-2.0 compliance)
- `hardware/interfaces/boot/aidl/client/include/BootControlClient.h`
  - repo: `LineageOS/android_hardware_interfaces`
  - commit: `82c9b52a80f1a7bd9cd6797d52d586334bfa6a0d`
- `MergeStatus.h`: minimal ABI-compatible enum definition derived from
  `hardware/interfaces/boot/aidl/android/hardware/boot/MergeStatus.aidl`
  (`int32_t` backing, AIDL stable enum values 0..4).

## Minimal patch

`bootctl-minimal.patch` removes only:
- the unused HIDL 1.2 include (`<android/hardware/boot/1.2/IBootControl.h>`),
- the unused `using android::sp;` alias.

All bootctl command parsing and HAL calls are unchanged.

## Prebuilt binary

`prebuilt/bootctl-aidl-arm64` was built on 2026-12-27 with:

- nixpkgs `androidenv` NDK `27.2.12479018`
  (`/nix/store/dnz41z8m7zd0irgd5pz7jn77dbvdhw6h9-android-sdk-ndk-27.2.12479018`)
- target `aarch64-linux-android35`, `-std=c++17 -O2 -fPIE`, linked against the
  device's `/system/lib64/libc++.so` (namespace `__1`, `_LIBCPP_NO_ABI_TAG`,
  sha256 `dd327fb7c8d4abcb0fbb5bb839a946d365102af120466b956637e3559f4353e8`)
  and `/system/lib64/libboot_control_client.so` (AOSP Apache-2.0,
  sha256 `dccd3175156beabefcaee6f30b2fd5667362bd5688aee49e2558b6ba5024e385`),
  matching the Android 16 AIDL-only vendor boot HAL. The build also used the
  device `libc++.so` ABI namespace override in a temporary `__config_site`
  and `-D_LIBCPP_NO_ABI_TAG`; this is a bootstrap artifact, not yet a fully
  self-contained Nix source build.
- sha256: `61fab63406afe1818d7fa8a0d4b094352f15a7dd6ce6cf20f62e88818674dd54`
- file: ELF64 AArch64 DYN; NEEDED `libc++.so`, `libboot_control_client.so`,
  `libm.so`, `libdl.so`, `libc.so`.

The same binary passed HAL checks on the pagani LineageOS `_b` boot
(2026-12-27, testlog 5.204): `hal-info` -> AIDL IBootControl, slots=2,
current=1, active=1, merge=none, suffix _a/_b.

Long term this artifact should be produced by adding `bootctl` to a
LineageOS/robotnix `PRODUCT_PACKAGES` build and pinned by hash here; the
current prebuilt is a bootstrap artifact used by both audit and guarded
slot-switching paths.
