#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-only
# Offline unit tests for android/sallyportctl and nixos/sallyportctl using mock
# bootctl/qbootctl/device files. No real partitions or root are touched.
set -u

ROOT=${SALLYPORT_TEST_ROOT:-$(cd "$(dirname "$0")/.." && pwd)}
SH=${SALLYPORT_TEST_SH:-sh}
if command -v "$SH" >/dev/null 2>&1; then SH=$(command -v "$SH"); fi
TMP=$(mktemp -d "${TMPDIR:-/tmp}/sallyport-test.XXXXXX")
trap 'rm -rf "$TMP"' EXIT
FAILS=0

pass() { printf 'ok - %s\n' "$*"; }
fail_test() { printf 'not ok - %s\n' "$*" >&2; FAILS=$((FAILS + 1)); }
assert_eq() {
  name=$1 expected=$2 actual=$3
  if [ "$expected" = "$actual" ]; then
    pass "$name"
  else
    fail_test "$name: expected [$expected] got [$actual]"
  fi
}
assert_contains() {
  name=$1 needle=$2 haystack=$3
  case "$haystack" in
    *"$needle"*) pass "$name" ;;
    *) fail_test "$name: missing [$needle] in output: $haystack" ;;
  esac
}
assert_not_contains() {
  name=$1 needle=$2 haystack=$3
  case "$haystack" in
    *"$needle"*) fail_test "$name: unexpected [$needle] in output: $haystack" ;;
    *) pass "$name" ;;
  esac
}

sha() { sha256sum "$1" | cut -d' ' -f1; }

MOCK=$TMP/mock
mkdir -p "$MOCK"
PROPS=$TMP/props.env
BCTL_STATE=$TMP/bootctl.state
BCTL_LOG=$TMP/bootctl.log
NIX_QSTATE=$TMP/nix-qbootctl.state
NIX_QLOG=$TMP/nix-qbootctl.log
OTA=$TMP/ota
mkdir -p "$OTA"
printf '%s\n' '-1' > "$OTA/update-state-next-operation"
export MOCK_PROPS="$PROPS" MOCK_BOOTCTL_STATE="$BCTL_STATE" MOCK_BOOTCTL_LOG="$BCTL_LOG"
export MOCK_NIX_QSTATE="$NIX_QSTATE" MOCK_NIX_QLOG="$NIX_QLOG"
: > "$BCTL_LOG"
: > "$NIX_QLOG"

cat > "$MOCK/id" <<'EOF'
#!/bin/sh
if [ "${1:-}" = "-u" ]; then echo 0; else echo 0; fi
EOF
cat > "$MOCK/getprop" <<'EOF'
#!/bin/sh
[ -f "$MOCK_PROPS" ] || exit 0
while IFS='=' read -r k v; do
  if [ "$k" = "$1" ]; then printf '%s' "$v"; exit 0; fi
done < "$MOCK_PROPS"
exit 0
EOF
cat > "$MOCK/bootctl-aidl-arm64" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >> "$MOCK_BOOTCTL_LOG"
getval() {
  while IFS='=' read -r k v; do
    if [ "$k" = "$1" ]; then printf '%s' "$v"; return 0; fi
  done < "$MOCK_BOOTCTL_STATE"
  return 1
}
case "${1:-}" in
  hal-info) printf '%s\n' 'android.hardware.boot@aidl::IBootControl/default' ;;
  get-number-slots) printf '%s\n' 2 ;;
  get-current-slot) getval current; printf '\n' ;;
  get-active-boot-slot) getval active; printf '\n' ;;
  get-snapshot-merge-status) printf '%s\n' none ;;
  get-suffix) getval "suffix$2"; printf '\n' ;;
  is-slot-bootable)
    v=$(getval "bootable$2" || echo 0); printf '%s\n' "$v"; [ "$v" = 1 ] || exit 70 ;;
  is-slot-marked-successful)
    v=$(getval "successful$2" || echo 0); printf '%s\n' "$v"; [ "$v" = 1 ] || exit 70 ;;
  set-active-boot-slot)
    if [ "${MOCK_BOOTCTL_FAIL_SET:-0}" = "1" ]; then exit 1; fi
    tmp="$MOCK_BOOTCTL_STATE.tmp.$$"
    while IFS='=' read -r k v; do
      if [ "$k" = "active" ]; then printf 'active=%s\n' "$2"; else printf '%s=%s\n' "$k" "$v"; fi
    done < "$MOCK_BOOTCTL_STATE" > "$tmp"
    mv -f "$tmp" "$MOCK_BOOTCTL_STATE"
    ;;
  *) exit 1 ;;
esac
EOF
cat > "$MOCK/qbootctl" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >> "$MOCK_NIX_QLOG"
getv() {
  while IFS='=' read -r k v; do
    if [ "$k" = "$1" ]; then printf '%s' "$v"; return 0; fi
  done < "$MOCK_NIX_QSTATE"
  return 1
}
case "${1:-}" in
  -a) printf 'Active slot: _%s\n' "$(getv active)" ;;
  -c) printf 'Current slot: _%s\n' "$(getv current)" ;;
  -s)
    if [ "${MOCK_NIX_FAIL_SET:-0}" = "1" ]; then echo 'set failed' >&2; exit 1; fi
    case "$2" in a|0) new=a ;; b|1) new=b ;; *) exit 1 ;; esac
    tmp="$MOCK_NIX_QSTATE.tmp.$$"
    while IFS='=' read -r k v; do
      if [ "$k" = "active" ]; then printf 'active=%s\n' "$new"; else printf '%s=%s\n' "$k" "$v"; fi
    done < "$MOCK_NIX_QSTATE" > "$tmp"
    mv -f "$tmp" "$MOCK_NIX_QSTATE"
    printf 'SLOT %s: Set as active slot\n' "$new"
    ;;
  *) exit 1 ;;
esac
EOF
chmod 755 "$MOCK/id" "$MOCK/getprop" "$MOCK/bootctl-aidl-arm64" "$MOCK/qbootctl"
for mf in "$MOCK/id" "$MOCK/getprop" "$MOCK/bootctl-aidl-arm64" "$MOCK/qbootctl"; do
  sed -i "1c #!$SH" "$mf"
done
export PATH="$MOCK:$PATH"

# Disable host /data OTA checks by using dev fallback; still ensure /data path if exists is ignored?
# Script checks real /data first; use dev override and SALLYPORT_OTA_PREFS only if /data missing.
# On dev hosts /data usually missing; if present, create safe fallback not needed here.

write_props() {
  cur=$1; act=$2; suffix=$3
  cat > "$PROPS" <<EOF
ro.product.device=OP60F5L1
ro.product.model=PKX110
ro.product.name=PKX110
ro.product.board=sun
ro.board.platform=sun
ro.boot.hardware=qcom
ro.build.ab_update=true
ro.build.version.release=16
ro.build.version.sdk=36
ro.product.cpu.abi=arm64-v8a
ro.lineage.build.version=23.2
ro.lineage.version=23.2-20261220-EXPERIMENTAL-pagani
ro.build.version.incremental=2026122011
ro.build.fingerprint=OnePlus/PKX110/OP60F5L1:16/AP3A.240617.008/V.202606302245:user/release-keys
ro.boot.verifiedbootstate=orange
ro.boot.slot_suffix=$suffix
EOF
  cat > "$BCTL_STATE" <<EOF
current=$cur
active=$act
suffix0=_a
suffix1=_b
bootable0=1
bootable1=1
successful0=1
successful1=1
EOF
}

# ---------- Android test fixture ----------
ADIR=$TMP/android
mkdir -p "$ADIR/dev" "$ADIR/esp/EFI/sallyport" "$ADIR/data" "$ADIR/mod/payload/uefi"
DEV=$ADIR/dev
ESP=$ADIR/esp
DATA=$ADIR/data
BOOT_SIZE=16384
ESP_SIZE=4096
make_file() { # path size markerbyte
  p=$1; sz=$2; m=${3:-0}
  dd if=/dev/zero of="$p" bs=1 count=0 seek="$sz" 2>/dev/null
  if [ "$m" != "0" ]; then printf '%s' "$m" | dd of="$p" bs=1 seek="$((sz/2))" conv=notrunc 2>/dev/null; fi
}
make_file "$DEV/boot_a" "$BOOT_SIZE" A
make_file "$DEV/boot_b" "$BOOT_SIZE" B
make_file "$DEV/esp" "$ESP_SIZE" E
make_file "$DEV/vendor_boot_a" 4096 V
make_file "$DEV/vendor_boot_b" 4096 V
make_file "$DEV/init_boot_a" 4096 I
make_file "$DEV/init_boot_b" 4096 I
make_file "$DEV/dtbo_a" 4096 D
make_file "$DEV/dtbo_b" 4096 D
make_file "$DEV/pvmfw_a" 4096 P
make_file "$DEV/pvmfw_b" 4096 P
STOCK_A=$(sha "$DEV/boot_a")
STOCK_B=$(sha "$DEV/boot_b")
write_props 1 1 _b

{ echo 'PROFILE_ID=test-pagani'; echo 'EXPECTED_PRODUCT_DEVICE=OP60F5L1'; echo 'EXPECTED_PRODUCT_MODEL=PKX110'; echo 'EXPECTED_PRODUCT_NAME=PKX110'; echo 'EXPECTED_BOARD=sun'; echo 'EXPECTED_PLATFORM=sun'; echo 'EXPECTED_HARDWARE=qcom'; echo 'EXPECTED_AB_UPDATE=true'; echo 'EXPECTED_ANDROID_RELEASE=16'; echo 'EXPECTED_ANDROID_SDK=36'; echo 'EXPECTED_CPU_ABI=arm64-v8a'; echo 'EXPECTED_LINEAGE_BUILD_VERSION=23.2'; echo 'EXPECTED_LINEAGE_VERSION=23.2-20261220-EXPERIMENTAL-pagani'; echo 'EXPECTED_BUILD_INCREMENTAL=2026122011'; echo 'EXPECTED_BUILD_FINGERPRINT=OnePlus/PKX110/OP60F5L1:16/AP3A.240617.008/V.202606302245:user/release-keys'; echo 'EXPECTED_VERIFIEDBOOTSTATE=orange'; echo "EXPECTED_BOOT_SIZE=$BOOT_SIZE"; echo 'EXPECTED_VENDOR_BOOT_SIZE=4096'; echo 'EXPECTED_INIT_BOOT_SIZE=4096'; echo 'EXPECTED_DTBO_SIZE=4096'; echo 'EXPECTED_PVMFW_SIZE=4096'; echo "EXPECTED_ESP_SIZE=$ESP_SIZE"; echo "KNOWN_STOCK_BOOT_A_SHA256=$STOCK_A"; echo "KNOWN_STOCK_BOOT_B_SHA256=$STOCK_B"; } > "$ADIR/profile.env"

RAW="$ADIR/mod/payload/uefi/mu-silicium-pagani.img"
make_file "$RAW" 8192 R
RAW_SHA=$(sha "$RAW")
PAD="$ADIR/padded.ref"
{ cat "$RAW"; dd if=/dev/zero bs=4096 count=2 2>/dev/null; } > "$PAD"
PAD_SHA=$(sha "$PAD")
cat > "$ADIR/mod/payload/uefi/manifest.env" <<EOF
PAYLOAD_ID=test-payload
PAYLOAD_NAME=Test payload
PAYLOAD_VERSION=1
PAYLOAD_VERSION_CODE=1
PAYLOAD_FORMAT=boot-v4
PAYLOAD_RAW_SIZE=8192
PAYLOAD_RAW_SHA256=$RAW_SHA
PAYLOAD_PADDED_SIZE=$BOOT_SIZE
PAYLOAD_PADDED_SHA256=$PAD_SHA
EOF

export SALLYPORT_DEV_OVERRIDE=1
export SALLYPORT_MODDIR="$ADIR/mod"
export SALLYPORT_DATA_DIR="$DATA"
export SALLYPORT_PROFILE="$ADIR/profile.env"
export SALLYPORT_BOOTCTL="$MOCK/bootctl-aidl-arm64"
export SALLYPORT_SKIP_BOOTCTL_HASH=1
export SALLYPORT_DEV_DIR="$DEV"
export SALLYPORT_ESP_DIR="$ESP"
export SALLYPORT_OTA_PREFS="$OTA"

SAL=$ROOT/android/sallyportctl
run_sal() {
  set +e
  OUT=$("$SH" "$SAL" "$@" 2>&1)
  RC=$?
  set -e
  return 0
}

# Initial audit
run_sal status --json
assert_eq "android status rc" 0 "$RC"
assert_contains "android initial audit ready" '"auditResult":"supported_ready"' "$OUT"
assert_contains "android initial payload stock" '"payloadClass":"stock-known"' "$OUT"
assert_contains "android initial boot-next empty" '"bootNext":""' "$OUT"

# Missing payload blocks switch
: > "$BCTL_LOG"
run_sal boot switch --confirm
assert_eq "switch blocked without payload rc" 1 "$RC"
assert_contains "switch prompts payload update" 'payload update' "$OUT"
assert_not_contains "switch refused did not set active" 'set-active-boot-slot' "$(cat "$BCTL_LOG")"

# payload update writes target boot_a, creates stock backup, leaves active
run_sal payload update --confirm
assert_eq "payload update rc" 0 "$RC"
assert_eq "payload update wrote padded hash" "$PAD_SHA" "$(sha "$DEV/boot_a")"
assert_eq "payload update stock backup" "$STOCK_A" "$(sha "$DATA/backups/stock/boot_a.img")"
assert_eq "payload update active unchanged" 1 "$(grep '^active=' "$BCTL_STATE" | cut -d= -f2)"
assert_contains "payload update output" 'payload.update.ok' "$OUT"

# status shows up-to-date target a
run_sal status --json
assert_contains "status payload up-to-date" '"payloadClass":"up-to-date"' "$OUT"

# switch to other slot
: > "$BCTL_LOG"
run_sal boot switch --confirm
assert_eq "switch rc" 0 "$RC"
assert_eq "switch active now slot a" 0 "$(grep '^active=' "$BCTL_STATE" | cut -d= -f2)"
assert_eq "switch token empty" "" "$(tr -d ' \r\n' < "$ESP/EFI/sallyport/boot-next")"
assert_contains "switch called set-active" 'set-active-boot-slot 0' "$(cat "$BCTL_LOG")"

# reset active to current for one-time test
write_props 1 1 _b
: > "$BCTL_LOG"
run_sal boot one-time --confirm
assert_eq "one-time rc" 0 "$RC"
assert_eq "one-time token is current b" b "$(tr -d ' \r\n' < "$ESP/EFI/sallyport/boot-next")"
assert_eq "one-time active target a" 0 "$(grep '^active=' "$BCTL_STATE" | cut -d= -f2)"
assert_contains "one-time output" 'mode=one-time' "$OUT"
assert_contains "one-time output active target" 'active_slot=a' "$OUT"
assert_contains "one-time output token b" 'token=b' "$OUT"

# rollback if set-active fails: token restored empty, active unchanged
write_props 1 1 _b
printf '%s\n' '' > "$ESP/EFI/sallyport/boot-next"
: > "$BCTL_LOG"
MOCK_BOOTCTL_FAIL_SET=1 run_sal boot one-time --confirm
assert_eq "one-time fail rc" 1 "$RC"
assert_eq "one-time fail token restored empty" "" "$(tr -d ' \r\n' < "$ESP/EFI/sallyport/boot-next")"
assert_eq "one-time fail active unchanged" 1 "$(grep '^active=' "$BCTL_STATE" | cut -d= -f2)"

# Agent empty token does not call set-active
write_props 1 1 _b
: > "$BCTL_LOG"
run_sal agent
assert_eq "agent empty rc" 0 "$RC"
assert_contains "agent empty noop" 'action=none' "$OUT"
assert_not_contains "agent empty no set-active" 'set-active-boot-slot' "$(cat "$BCTL_LOG")"

# Agent applies token b and clears it (current slot a)
write_props 0 0 _a
printf '%s\n' b > "$ESP/EFI/sallyport/boot-next"
: > "$BCTL_LOG"
run_sal agent
assert_eq "agent apply rc" 0 "$RC"
assert_eq "agent active b" 1 "$(grep '^active=' "$BCTL_STATE" | cut -d= -f2)"
assert_eq "agent cleared token" "" "$(tr -d ' \r\n' < "$ESP/EFI/sallyport/boot-next")"
assert_contains "agent apply output" 'action=apply' "$OUT"
assert_contains "android agent output token b" 'token=b' "$OUT"
assert_contains "agent set-active b" 'set-active-boot-slot 1' "$(cat "$BCTL_LOG")"

# Agent refuses invalid token and preserves it
write_props 1 1 _b
printf '%s\n' c > "$ESP/EFI/sallyport/boot-next"
: > "$BCTL_LOG"
run_sal agent
assert_eq "agent invalid rc" 1 "$RC"
assert_eq "agent invalid token preserved" c "$(tr -d ' \r\n' < "$ESP/EFI/sallyport/boot-next")"
assert_not_contains "agent invalid no set-active" 'set-active-boot-slot' "$(cat "$BCTL_LOG")"

# Outdated classification and --allow-outdated
printf '%s\n' '' > "$ESP/EFI/sallyport/boot-next"
make_file "$DEV/boot_a" "$BOOT_SIZE" O
OLD_SHA=$(sha "$DEV/boot_a")
OLD_NAME=$(printf '0%.0s' $(seq 1 64))
mkdir -p "$DATA/payloads"
cat > "$DATA/payloads/slot-a.env" <<EOF
SLOT_SUFFIX=_a
SLOT_SHA256=$OLD_SHA
PAYLOAD_VERSION=0.9
RAW_SHA256=$OLD_NAME
EOF
write_props 1 1 _b
run_sal status --json
assert_contains "status outdated" '"payloadClass":"outdated"' "$OUT"
run_sal boot switch --confirm
assert_eq "switch outdated without flag rc" 1 "$RC"
assert_contains "switch outdated prompt" '--allow-outdated' "$OUT"
run_sal boot switch --confirm --allow-outdated
assert_eq "switch outdated with flag rc" 0 "$RC"
assert_eq "switch outdated active target a" 0 "$(grep '^active=' "$BCTL_STATE" | cut -d= -f2)"

# active != current blocks payload update/decommission
write_props 1 1 _b
write_props 1 0 _b
run_sal payload update --confirm
assert_eq "payload update active mismatch refused" 1 "$RC"

# decommission restores stock backup and clears descriptor/token
write_props 1 1 _b
printf '%s\n' b > "$ESP/EFI/sallyport/boot-next"
# target slot a currently old payload; backup stock valid from earlier
run_sal decommission --confirm
assert_eq "decommission rc" 0 "$RC"
assert_eq "decommission restored stock a" "$STOCK_A" "$(sha "$DEV/boot_a")"
assert_eq "decommission cleared token" "" "$(tr -d ' \r\n' < "$ESP/EFI/sallyport/boot-next")"
if [ -e "$DATA/payloads/slot-a.env" ]; then fail_test "decommission removed descriptor"; else pass "decommission removed descriptor"; fi
assert_contains "decommission output" 'decommission.ok' "$OUT"

# legacy backup migration: remove new per-slot backup and legacy restore works
write_props 1 1 _b
mkdir -p "$DATA/backups"
cp "$DATA/backups/stock/boot_a.img" "$DATA/backups/boot_a.img"
cp "$DATA/backups/stock/boot_a.img.sha256" "$DATA/backups/boot_a.img.sha256"
rm -rf "$DATA/backups/stock"
make_file "$DEV/boot_a" "$BOOT_SIZE" O
mkdir -p "$DATA/payloads"
cat > "$DATA/payloads/slot-a.env" <<EOF
SLOT_SUFFIX=_a
SLOT_SHA256=$(sha "$DEV/boot_a")
PAYLOAD_VERSION=0.9
RAW_SHA256=$(printf '0%.0s' $(seq 1 64))
EOF
run_sal decommission --confirm
assert_eq "legacy backup decommission rc" 0 "$RC"
assert_eq "legacy backup restored stock a" "$STOCK_A" "$(sha "$DEV/boot_a")"
assert_eq "legacy backup migrated to per-slot" "$STOCK_A" "$(sha "$DATA/backups/stock/boot_a.img")"
assert_contains "legacy migration output" 'backup.migrate=legacy_to_stock_dir' "$OUT"

# decommission already stock still clears token without backup requirement
write_props 1 1 _b
printf '%s\n' a > "$ESP/EFI/sallyport/boot-next"
rm -rf "$DATA/backups"
run_sal decommission --confirm
assert_eq "decommission already-stock rc" 0 "$RC"
assert_eq "decommission already-stock token cleared" "" "$(tr -d ' \r\n' < "$ESP/EFI/sallyport/boot-next")"

# ---------- NixOS script fixture ----------
NDIR=$TMP/nix
mkdir -p "$NDIR/boot/EFI/sallyport" "$NDIR/state"
printf 'current=b\nactive=b\n' > "$NIX_QSTATE"
: > "$NIX_QLOG"
NSAL=$ROOT/nixos/sallyportctl
export SALLYPORT_BOOT_DIR="$NDIR/boot"
export SALLYPORT_STATE_DIR="$NDIR/state"
export SALLYPORT_QBOOTCTL="$MOCK/qbootctl"
export SALLYPORT_ALLOW_NONROOT=1
export SALLYPORT_OTA_PREFS="$OTA"

run_nix() {
  set +e
  OUT=$("$SH" "$NSAL" "$@" 2>&1)
  RC=$?
  set -e
  return 0
}

run_nix agent
assert_eq "nix agent empty rc" 0 "$RC"
assert_contains "nix agent empty noop" 'action=none' "$OUT"
assert_not_contains "nix agent empty no set" '-s ' "$(cat "$NIX_QLOG")"
assert_eq "nix booted slot cached" b "$(tr -d ' \r\n' < "$NDIR/state/boot-slot")"

printf '%s\n' a > "$NDIR/boot/EFI/sallyport/boot-next"
: > "$NIX_QLOG"
run_nix agent
assert_eq "nix agent apply rc" 0 "$RC"
assert_eq "nix agent active a" a "$(grep '^active=' "$NIX_QSTATE" | cut -d= -f2)"
assert_eq "nix agent token cleared" "" "$(tr -d ' \r\n' < "$NDIR/boot/EFI/sallyport/boot-next")"
assert_contains "nix agent output" 'action=apply' "$OUT"
assert_contains "nix agent output token a" 'token=a' "$OUT"

# NixOS one-time from booted b -> token b, active target a
printf '%s\n' '' > "$NDIR/boot/EFI/sallyport/boot-next"
printf 'current=b\nactive=b\n' > "$NIX_QSTATE"
printf 'b\n' > "$NDIR/state/boot-slot"
: > "$NIX_QLOG"
run_nix boot one-time --confirm
assert_eq "nix one-time rc" 0 "$RC"
assert_eq "nix one-time token b" b "$(tr -d ' \r\n' < "$NDIR/boot/EFI/sallyport/boot-next")"
assert_eq "nix one-time active a" a "$(grep '^active=' "$NIX_QSTATE" | cut -d= -f2)"
assert_contains "nix one-time output" 'mode=one-time' "$OUT"
assert_contains "nix one-time output token b" 'token=b' "$OUT"

# NixOS switch from booted a -> clear token, active target b
printf '%s\n' a > "$NDIR/boot/EFI/sallyport/boot-next"
printf 'current=a\nactive=a\n' > "$NIX_QSTATE"
printf 'a\n' > "$NDIR/state/boot-slot"
run_nix boot switch --confirm
assert_eq "nix switch rc" 0 "$RC"
assert_eq "nix switch token empty" "" "$(tr -d ' \r\n' < "$NDIR/boot/EFI/sallyport/boot-next")"
assert_eq "nix switch active b" b "$(grep '^active=' "$NIX_QSTATE" | cut -d= -f2)"

# NixOS set-active failure rollback preserves active and previous token
printf '%s\n' b > "$NDIR/boot/EFI/sallyport/boot-next"
printf 'current=a\nactive=a\n' > "$NIX_QSTATE"
printf 'a\n' > "$NDIR/state/boot-slot"
set +e
MOCK_NIX_FAIL_SET=1 "$SH" "$NSAL" boot one-time --confirm >/dev/null 2>&1
rc=$?
set -e
assert_eq "nix one-time fail rc" 1 "$rc"
assert_eq "nix one-time fail token preserved" b "$(tr -d ' \r\n' < "$NDIR/boot/EFI/sallyport/boot-next")"
assert_eq "nix one-time fail active unchanged" a "$(grep '^active=' "$NIX_QSTATE" | cut -d= -f2)"

# invalid token refused and preserved
printf '%s\n' x > "$NDIR/boot/EFI/sallyport/boot-next"
: > "$NIX_QLOG"
run_nix agent
assert_eq "nix invalid token rc" 1 "$RC"
assert_eq "nix invalid token preserved" x "$(tr -d ' \r\n' < "$NDIR/boot/EFI/sallyport/boot-next")"
assert_not_contains "nix invalid no set" '-s ' "$(cat "$NIX_QLOG")"

if [ "$FAILS" -ne 0 ]; then
  printf 'FAILED: %s\n' "$FAILS" >&2
  exit 1
fi
printf 'all tests passed\n'
