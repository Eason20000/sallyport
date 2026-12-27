#!/system/bin/sh
# KernelSU late_start service: perform one read-only audit after Android boot.
# Never writes boot/slot/misc/GPT partitions.
set -u

case "$0" in
  */*) MODDIR=${0%/*} ;;
  *) MODDIR=$(pwd) ;;
esac
DATA_DIR=${SALLYPORT_DATA_DIR:-/data/adb/sallyport}
mkdir -p "$DATA_DIR" 2>/dev/null || true

i=0
while [ "$(getprop sys.boot_completed 2>/dev/null | tr -d '\r\n')" != "1" ]; do
  i=$((i + 1))
  [ "$i" -ge 180 ] && { echo "sallyport: timeout waiting for boot_completed" >> "$DATA_DIR/sallyport.log"; exit 0; }
  sleep 5
done

exec sh "$MODDIR/sallyportctl" audit >> "$DATA_DIR/service.log" 2>&1
