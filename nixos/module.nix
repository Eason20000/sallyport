{ lib, pkgs, config, ... }:
let
  cfg = config.services.sallyport;
  # qbootctl 0.2.2 can brick slot switching from A back to B because it writes
  # the real/placeholder type GUIDs to fixed _a/_b entries instead of moving
  # the real GUID to the requested slot. Apply upstream PR #7 in-place so the
  # fix is local to Sallyport and does not alter other packages/devices.
  qbootctl = pkgs.qbootctl.overrideAttrs (old: {
    patches = (old.patches or [ ]) ++ [ ./qbootctl-pr7.patch ];
    # OnePlus/LineageOS bootctl swaps oplus_sec_a/b too; include it so a
    # future A -> B restore moves its real GUID back to slot b as well.
    postPatch = (old.postPatch or "") + ''
      substituteInPlace gpt-utils.h \
        --replace-fail '"uefisecapp_a", "vendor_boot_a"' '"uefisecapp_a", "oplus_sec_a", "vendor_boot_a"'
    '';
  });
  sallyportBoot = pkgs.writeShellScript "sallyport-boot" ''
    export PATH="${lib.makeBinPath [ pkgs.coreutils ]}:''${PATH:-/run/current-system/sw/bin}"
    export SALLYPORT_QBOOTCTL="${qbootctl}/bin/qbootctl"
    export SALLYPORT_RESTORE_SLOT="${if cfg.restoreSlot then "1" else "0"}"
    ${builtins.readFile ./sallyport-boot.sh}
  '';
in
{
  options.services.sallyport = {
    enable = lib.mkEnableOption "Sallyport UEFI boot companion NixOS handshake";
    restoreSlot = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Restore the previous Android active slot with qbootctl after a successful Sallyport handshake.";
    };
  };

  config = lib.mkIf cfg.enable {
    systemd.services.sallyport-boot = {
      description = "Sallyport boot-success handshake";
      wantedBy = [ "multi-user.target" ];
      after = [ "local-fs.target" "boot.mount" ];
      requires = [ "boot.mount" ];
      unitConfig.RequiresMountsFor = [ "/boot" ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = sallyportBoot;
      };
    };
  };
}
