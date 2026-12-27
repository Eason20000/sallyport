# NixOS side of Sallyport: boot success handshake (Phase 0, no block-device writes).
# Reads /boot/EFI/sallyport/state.env; if armed, records boot success on ESP.
# Slot restoration (qbootctl) is intentionally not implemented in Phase 0.

set -eu

STATE_DIR=/boot/EFI/sallyport
STATE_FILE="$STATE_DIR/state.env"
TMP_FILE="$STATE_DIR/.state.env.tmp.$$"

log() { printf 'sallyport-boot: %s\n' "$*"; }
fail_log() { log "$*"; exit 1; }

rm -f "$TMP_FILE" 2>/dev/null || true
trap 'rm -f "$TMP_FILE"' EXIT INT TERM HUP

if [ ! -f "$STATE_FILE" ]; then
  log "no state file, nothing to do"
  exit 0
fi

state=""
target_slot=""
previous_active_slot=""
expected_uefi_sha256=""
armed_at=""
device_profile=""
seen=" "
duplicate=0
cr=$(printf '\r')

while IFS='=' read -r k v || [ -n "${k:-}" ]; do
  case "$k" in
    ''|'#'*)
      continue
      ;;
    state|target_slot|previous_active_slot|expected_uefi_sha256|armed_at|device_profile)
      case " $seen " in
        *" $k "*) duplicate=1 ;;
      esac
      seen="$seen$k "
      case "$v" in
        *"$cr"*) fail_log "state file contains CR; refusing to modify state" ;;
      esac
      case "$k" in
        state) state=$v ;;
        target_slot) target_slot=$v ;;
        previous_active_slot) previous_active_slot=$v ;;
        expected_uefi_sha256) expected_uefi_sha256=$v ;;
        armed_at) armed_at=$v ;;
        device_profile) device_profile=$v ;;
      esac
      ;;
    *)
      if [ "$k" = "state" ] || [ -z "$k" ]; then
        :
      fi
      # Unknown keys are only rejected when the file claims to be armed;
      # booted/clean files may contain nixos_* fields from a handshake.
      unknown=1
      ;;
  esac
done < "$STATE_FILE"

if [ "$duplicate" = "1" ]; then
  fail_log "state file has duplicate keys; refusing to modify state"
fi

if [ "$state" != "armed" ]; then
  log "state=$state; no handshake action"
  exit 0
fi

if [ "${unknown:-0}" = "1" ]; then
  fail_log "armed state contains unknown fields; refusing to modify state"
fi

valid_slot() { case "$1" in a|b) return 0;; *) return 1;; esac; }
if ! valid_slot "$target_slot" || ! valid_slot "$previous_active_slot" || [ "$target_slot" = "$previous_active_slot" ]; then
  fail_log "armed state has invalid target_slot/previous_active_slot"
fi
case "$expected_uefi_sha256" in
  *[!0-9a-fA-F]*) fail_log "armed state has invalid expected_uefi_sha256" ;;
esac
if [ "${#expected_uefi_sha256}" -ne 64 ]; then
  fail_log "armed state has invalid expected_uefi_sha256 length"
fi

slot_restore_result=pending_phase1
slot_restore_rc=0
if [ "${SALLYPORT_RESTORE_SLOT:-0}" = "1" ]; then
  if [ -z "${SALLYPORT_QBOOTCTL:-}" ] || [ ! -x "$SALLYPORT_QBOOTCTL" ]; then
    fail_log "slot restore enabled but qbootctl is unavailable"
  fi
  case "$previous_active_slot" in
    a) prev_idx=0 ;;
    b) prev_idx=1 ;;
    *) fail_log "invalid previous_active_slot for qbootctl" ;;
  esac
  if restore_out=$("$SALLYPORT_QBOOTCTL" -s "$prev_idx" 2>&1); then
    slot_restore_result=done
    log "qbootctl restored active slot $prev_idx (previous Android slot $previous_active_slot)"
  else
    slot_restore_result=failed
    slot_restore_rc=1
    log "qbootctl restore active slot $prev_idx failed rc=$? output=$restore_out"
  fi
fi

boot_id=$(cat /proc/sys/kernel/random/boot_id 2>/dev/null || echo unknown)
kernel=$(uname -r 2>/dev/null || echo unknown)
system_link=$(readlink /nix/var/nix/profiles/system 2>/dev/null || echo unknown)
case "$system_link" in
  system-*-link) generation=${system_link#system-} ; generation=${generation%-link} ;;
  *) generation=$system_link ;;
esac
toplevel=$(basename "$(readlink -f /run/current-system 2>/dev/null || echo unknown)")
now=$(date -u +%Y-%m-%dT%H:%M:%SZ)

{
  printf 'state=booted\n'
  printf 'target_slot=%s\n' "$target_slot"
  printf 'previous_active_slot=%s\n' "$previous_active_slot"
  printf 'expected_uefi_sha256=%s\n' "$expected_uefi_sha256"
  printf 'armed_at=%s\n' "$armed_at"
  printf 'device_profile=%s\n' "$device_profile"
  printf 'nixos_boot_ok=1\n'
  printf 'nixos_boot_id=%s\n' "$boot_id"
  printf 'nixos_kernel=%s\n' "$kernel"
  printf 'nixos_generation=%s\n' "$generation"
  printf 'nixos_toplevel=%s\n' "$toplevel"
  printf 'nixos_booted_at=%s\n' "$now"
  printf 'slot_restore=%s\n' "$slot_restore_result"
} > "$TMP_FILE"

sync
mv -f "$TMP_FILE" "$STATE_FILE"
sync
trap - EXIT INT TERM HUP
log "recorded booted state target_slot=$target_slot previous_active_slot=$previous_active_slot generation=$generation toplevel=$toplevel slot_restore=$slot_restore_result"
if [ "$slot_restore_rc" != "0" ]; then
  fail_log "slot restore failed after recording booted state"
fi
