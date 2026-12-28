#!/system/bin/sh
# SPDX-License-Identifier: GPL-3.0-only
# KernelSU module installer hook: preserve executable bits and allow hot install
# of updated module files/WebUI/payload (boot scripts still take effect next boot).
export MODULE_HOT_INSTALL_REQUEST=true
set_perm "$MODPATH/service.sh" 0 0 0755
set_perm "$MODPATH/sallyportctl" 0 0 0755
set_perm "$MODPATH/bin/bootctl-aidl-arm64" 0 0 0755
set_perm "$MODPATH/payload/uefi/mu-silicium-pagani.img" 0 0 0644
