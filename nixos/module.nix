{ lib, pkgs, config, ... }:
let
  cfg = config.services.sallyport;
  sallyportBoot = pkgs.writeShellScript "sallyport-boot" ''
    export PATH="${lib.makeBinPath [ pkgs.coreutils ]}:''${PATH:-/run/current-system/sw/bin}"
    ${builtins.readFile ./sallyport-boot.sh}
  '';
in
{
  options.services.sallyport = {
    enable = lib.mkEnableOption "Sallyport UEFI boot companion NixOS handshake";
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
