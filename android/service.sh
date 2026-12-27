#!/system/bin/sh
# KernelSU late_start service: perform one read-only audit after Android boot.
# The service itself never writes boot/slot/misc/GPT partitions.
set -u
umask 077
PATH=/system/bin:/vendor/bin:/data/adb/ksu/bin:${PATH:-}

case "$0" in
  */*) MODDIR=${0%/*} ;;
  *) MODDIR=$(pwd) ;;
esac
DATA_DIR=/data/adb/sallyport
mkdir -p "$DATA_DIR" 2>/dev/null || true
chmod 700 "$DATA_DIR" 2>/dev/null || true

i=0
while [ "$(getprop sys.boot_completed 2>/dev/null | tr -d '\r\n')" != "1" ]; do
  i=$((i + 1))
  [ "$i" -ge 180 ] && { echo "sallyport: timeout waiting for boot_completed" >> "$DATA_DIR/sallyport.log"; exit 0; }
  sleep 5
done

[ -r "$MODDIR/sallyportctl" ] || { echo "sallyport: missing sallyportctl" >> "$DATA_DIR/sallyport.log"; exit 1; }
exec /system/bin/sh "$MODDIR/sallyportctl" audit >> "$DATA_DIR/service.log" 2>&1
