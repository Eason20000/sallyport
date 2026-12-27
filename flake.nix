{
  description = "Sallyport: guarded Android/UEFI boot-slot companion (Phase 0 read-only skeleton)";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/cdaea047fcab9e534ffff5011e32872ec500665d";

  outputs =
    { self, nixpkgs }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
      ];
      forAllSystems = f: nixpkgs.lib.genAttrs systems (system: f (import nixpkgs { inherit system; }));
      version = "0.1.0-phase0";
    in
    {
      packages = forAllSystems (
        pkgs:
        let
          bootctl = pkgs.runCommand "bootctl-aidl-arm64-${version}" { } ''
            install -Dm755 ${./bootctl/prebuilt/bootctl-aidl-arm64} $out/bin/bootctl-aidl-arm64
            echo "61fab63406afe1818d7fa8a0d4b094352f15a7dd6ce6cf20f62e88818674dd54  $out/bin/bootctl-aidl-arm64" | sha256sum -c -
            install -Dm644 ${./bootctl/NOTICE} $out/share/doc/sallyport/bootctl-NOTICE
            install -Dm644 ${./bootctl/PROVENANCE.md} $out/share/doc/sallyport/bootctl-PROVENANCE.md
          '';
          androidModule = pkgs.runCommand "sallyport-android-${version}.zip" {
            nativeBuildInputs = [ pkgs.zip ];
          } ''
            mkdir -p stage/bin stage/profiles stage/sallyport
            cp ${./android/module.prop} stage/module.prop
            cp ${./android/service.sh} stage/service.sh
            cp ${./android/sallyportctl} stage/sallyportctl
            cp ${./android/profiles/pagani-lineage-23.2.env} stage/profiles/pagani-lineage-23.2.env
            cp ${bootctl}/bin/bootctl-aidl-arm64 stage/bin/bootctl-aidl-arm64
            cp ${./bootctl/NOTICE} stage/sallyport/NOTICE
            cp ${./bootctl/PROVENANCE.md} stage/sallyport/PROVENANCE.md
            chmod 755 stage/service.sh stage/sallyportctl stage/bin/bootctl-aidl-arm64
            (
              cd stage
              TZ=UTC zip -q -r -9 "$out" .
            )
          '';
        in
        {
          inherit bootctl;
          sallyport-android-module = androidModule;
          sallyport-android = androidModule;
          default = androidModule;
        }
      );

      nixosModules.default = import ./nixos/module.nix;

      checks = forAllSystems (
        pkgs:
        let
          module = self.packages.${pkgs.stdenv.hostPlatform.system}.sallyport-android-module;
        in
        {
          shell-syntax = pkgs.runCommand "sallyport-shell-syntax" { } ''
            for f in ${./android/sallyportctl} ${./android/service.sh} ${./nixos/sallyport-boot.sh}; do
              sh -n "$f"
            done
            touch $out
          '';
          module-zip-layout = pkgs.runCommand "sallyport-module-zip-layout" {
            nativeBuildInputs = [ pkgs.unzip ];
          } ''
            unzip -l ${module} | grep -q 'module.prop'
            unzip -l ${module} | grep -q 'service.sh'
            unzip -l ${module} | grep -q 'sallyportctl'
            unzip -l ${module} | grep -q 'bin/bootctl-aidl-arm64'
            unzip -l ${module} | grep -q 'profiles/pagani-lineage-23.2.env'
            touch $out
          '';
        }
      );

      formatter = forAllSystems (pkgs: pkgs.nixfmt-tree);
    };
}
