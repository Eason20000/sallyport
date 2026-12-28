# SPDX-License-Identifier: GPL-3.0-only
{ lib, pkgs, config, ... }:
let
  cfg = config.services.sallyport;
  # qbootctl 0.2.2 needs upstream PR #7 plus the pagani/OPlus swap-list fixes.
  qbootctl = pkgs.qbootctl.overrideAttrs (old: {
    patches = (old.patches or [ ]) ++ [
      ./qbootctl-pr7.patch
      ./qbootctl-pagani.patch
    ];
  });
  sallyportctl = pkgs.writeShellScriptBin "sallyportctl" ''
    export PATH="${lib.makeBinPath [ pkgs.coreutils ]}:''${PATH:-/run/current-system/sw/bin}"
    export SALLYPORT_QBOOTCTL="${qbootctl}/bin/qbootctl"
    export SALLYPORT_BOOT_DIR="${cfg.bootDir}"
    export SALLYPORT_STATE_DIR="${cfg.stateDir}"
    ${builtins.readFile ./sallyportctl}
  '';
in
{
  options.services.sallyport = {
    enable = lib.mkEnableOption "Sallyport UEFI boot-next token agent";
    bootDir = lib.mkOption {
      type = lib.types.str;
      default = "/boot";
      description = "Mount point of the ESP containing EFI/sallyport/boot-next.";
    };
    stateDir = lib.mkOption {
      type = lib.types.str;
      default = "/run/sallyport";
      description = "Runtime directory for the booted-slot cache and Sallyport logs.";
    };
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [ sallyportctl ];

    systemd.services.sallyport-boot = {
      description = "Sallyport boot-next token agent";
      wantedBy = [ "multi-user.target" ];
      after = [ "local-fs.target" "boot.mount" ];
      requires = [ "boot.mount" ];
      unitConfig.RequiresMountsFor = [ cfg.bootDir ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = "${sallyportctl}/bin/sallyportctl agent";
        UMask = "0077";
        PrivateTmp = true;
        ProtectHome = true;
      };
    };
  };
}
