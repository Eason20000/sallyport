#!/system/bin/sh
# SPDX-License-Identifier: GPL-3.0-only
# KernelSU late_start service: after boot completes, consume optional boot-next
# token once and record a read-only audit. It never polls boot-next repeatedly.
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
/system/bin/sh "$MODDIR/sallyportctl" agent >> "$DATA_DIR/service.log" 2>&1
agent_rc=$?
/system/bin/sh "$MODDIR/sallyportctl" status >> "$DATA_DIR/service.log" 2>&1 || true
exit "$agent_rc"
