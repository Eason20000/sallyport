# NixOS side of Sallyport: boot success handshake (Phase 0, no block-device writes).
# Reads /boot/EFI/sallyport/state.env; if armed, records boot success on ESP.
# Slot restoration (qbootctl) is intentionally not implemented in Phase 0.

set -eu

STATE_DIR=/boot/EFI/sallyport
STATE_FILE="$STATE_DIR/state.env"
TMP_FILE="$STATE_DIR/.state.env.tmp.$$"

log() { printf 'sallyport-boot: %s\n' "$*"; }

if [ ! -f "$STATE_FILE" ]; then
  log "no state file, nothing to do"
  exit 0
fi

state=""
target_slot=""
previous_active_slot=""
expected_uefi_sha256=""
while IFS='=' read -r k v; do
  case "$k" in
    state) state="$v" ;;
    target_slot) target_slot="$v" ;;
    previous_active_slot) previous_active_slot="$v" ;;
    expected_uefi_sha256) expected_uefi_sha256="$v" ;;
  esac
done < "$STATE_FILE"

if [ "$state" != "armed" ]; then
  log "state=$state; no handshake action"
  exit 0
fi

if [ -z "$target_slot" ] || [ -z "$previous_active_slot" ] || [ -z "$expected_uefi_sha256" ]; then
  log "armed state missing required fields; refusing to modify state"
  exit 0
fi

boot_id=$(cat /proc/sys/kernel/random/boot_id 2>/dev/null || echo unknown)
kernel=$(uname -r 2>/dev/null || echo unknown)
generation=$(basename "$(readlink -f /run/current-system 2>/dev/null || echo unknown)")
now=$(date -u +%Y-%m-%dT%H:%M:%SZ)

{
  printf 'state=booted\n'
  printf 'target_slot=%s\n' "$target_slot"
  printf 'previous_active_slot=%s\n' "$previous_active_slot"
  printf 'expected_uefi_sha256=%s\n' "$expected_uefi_sha256"
  printf 'nixos_boot_ok=1\n'
  printf 'nixos_boot_id=%s\n' "$boot_id"
  printf 'nixos_kernel=%s\n' "$kernel"
  printf 'nixos_generation=%s\n' "$generation"
  printf 'nixos_booted_at=%s\n' "$now"
  printf 'slot_restore=pending_phase1\n'
} > "$TMP_FILE"

sync
mv "$TMP_FILE" "$STATE_FILE"
sync
log "recorded booted state target_slot=$target_slot previous_active_slot=$previous_active_slot generation=$generation"
log "slot restoration not implemented in Phase 0; Android companion must handle recovery state"
