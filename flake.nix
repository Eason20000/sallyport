# SPDX-License-Identifier: GPL-3.0-only
{
  description = "Sallyport: guarded Android/UEFI boot-slot companion";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/cdaea047fcab9e534ffff5011e32872ec50066565d";

  outputs =
    { self, nixpkgs }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
      ];
      forAllSystems = f: nixpkgs.lib.genAttrs systems (system: f (import nixpkgs { inherit system; }));
      version = "0.3.0";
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
          payload = pkgs.runCommand "sallyport-payload-mu-silicium-pagani-${version}" { } ''
            mkdir -p $out/share/sallyport/payload/uefi
            cp ${./payloads/mu-silicium-pagani/manifest.env} $out/share/sallyport/payload/uefi/manifest.env
            cp ${./payloads/mu-silicium-pagani/mu-silicium-pagani.img} $out/share/sallyport/payload/uefi/mu-silicium-pagani.img
            cp ${./payloads/mu-silicium-pagani/PROVENANCE.md} $out/share/sallyport/payload/uefi/PROVENANCE.md
          '';
          androidModule = pkgs.runCommand "sallyport-android-${version}.zip" {
            nativeBuildInputs = [ pkgs.zip ];
          } ''
            mkdir -p stage/bin stage/profiles stage/payload/uefi stage/webroot stage/sallyport
            cp ${./android/module.prop} stage/module.prop
            cp ${./android/service.sh} stage/service.sh
            cp ${./android/customize.sh} stage/customize.sh
            cp ${./android/sallyportctl} stage/sallyportctl
            cp ${./android/profiles/pagani-lineage-23.2.env} stage/profiles/pagani-lineage-23.2.env
            cp ${bootctl}/bin/bootctl-aidl-arm64 stage/bin/bootctl-aidl-arm64
            cp ${./payloads/mu-silicium-pagani/manifest.env} stage/payload/uefi/manifest.env
            cp ${./payloads/mu-silicium-pagani/mu-silicium-pagani.img} stage/payload/uefi/mu-silicium-pagani.img
            cp ${./payloads/mu-silicium-pagani/PROVENANCE.md} stage/payload/uefi/PROVENANCE.md
            cp ${./webroot/index.html} stage/webroot/index.html
            cp ${./webroot/app.js} stage/webroot/app.js
            cp ${./webroot/style.css} stage/webroot/style.css
            cp ${./webroot/kernelsu.js} stage/webroot/kernelsu.js
            cp ${./webroot/mdui.global.js} stage/webroot/mdui.global.js
            cp ${./webroot/mdui.css} stage/webroot/mdui.css
            cp ${./webroot/mdui-LICENSE} stage/webroot/mdui-LICENSE
            cp ${./webroot/MDUI-PROVENANCE.md} stage/webroot/MDUI-PROVENANCE.md
            cp ${./webroot/NOTICE} stage/webroot/NOTICE
            cp ${./bootctl/NOTICE} stage/sallyport/NOTICE
            cp ${./bootctl/PROVENANCE.md} stage/sallyport/PROVENANCE.md
            cp ${./LICENSE} stage/sallyport/LICENSE
            chmod 755 stage/service.sh stage/sallyportctl stage/bin/bootctl-aidl-arm64 stage/customize.sh
            (
              cd stage
              TZ=UTC zip -q -r -9 "$out" .
            )
          '';
        in
        {
          inherit bootctl payload;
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
          sh = "${pkgs.busybox}/bin/sh";
        in
        {
          shell-syntax = pkgs.runCommand "sallyport-shell-syntax" { } ''
            for f in ${./android/sallyportctl} ${./android/service.sh} ${./android/customize.sh} ${./nixos/sallyportctl}; do
              ${sh} -n "$f"
            done
            touch $out
          '';
          version-consistency = pkgs.runCommand "sallyport-version-consistency" {
            nativeBuildInputs = [ pkgs.gnugrep ];
          } ''
            grep -q '^version=${version}$' ${./android/module.prop}
            grep -q '^versionCode=3$' ${./android/module.prop}
            grep -q '^VERSION=${version}$' ${./android/sallyportctl}
            grep -q '^VERSION=${version}$' ${./nixos/sallyportctl}
            touch $out
          '';
          payload-manifest = pkgs.runCommand "sallyport-payload-manifest" {
            nativeBuildInputs = [ pkgs.coreutils pkgs.gnugrep pkgs.gnused ];
          } ''
            manifest=${./payloads/mu-silicium-pagani/manifest.env}
            image=${./payloads/mu-silicium-pagani/mu-silicium-pagani.img}
            raw_size=$(sed -n 's/^PAYLOAD_RAW_SIZE=//p' "$manifest")
            raw_sha=$(sed -n 's/^PAYLOAD_RAW_SHA256=//p' "$manifest")
            pad_size=$(sed -n 's/^PAYLOAD_PADDED_SIZE=//p' "$manifest")
            pad_sha=$(sed -n 's/^PAYLOAD_PADDED_SHA256=//p' "$manifest")
            test "$(wc -c < "$image")" = "$raw_size"
            test "$(sha256sum "$image" | cut -d' ' -f1)" = "$raw_sha"
            test $((pad_size % 4096)) -eq 0
            raw_blocks=$(( (raw_size + 4095) / 4096 ))
            total_blocks=$(( pad_size / 4096 ))
            zero_blocks=$(( total_blocks - raw_blocks ))
            actual_pad=$({ dd if="$image" bs=4096 conv=sync 2>/dev/null; dd if=/dev/zero bs=4096 count="$zero_blocks" 2>/dev/null; } | sha256sum | cut -d' ' -f1)
            test "$actual_pad" = "$pad_sha"
            touch $out
          '';
          shellcheck = pkgs.runCommand "sallyport-shellcheck" {
            nativeBuildInputs = [ pkgs.shellcheck ];
          } ''
            shellcheck -s sh ${./android/sallyportctl}
            shellcheck -s sh ${./android/service.sh}
            shellcheck -s sh ${./android/customize.sh}
            shellcheck -s sh ${./nixos/sallyportctl}
            shellcheck -s bash ${./tests/run-tests.sh}
            touch $out
          '';
          webui-assets = pkgs.runCommand "sallyport-webui-assets" { } ''
            echo "3c7d103eedf6ba0f2ff8304258d2becd66cbb3a2bafc5f41a2004ac0e5801fef  ${./webroot/mdui.global.js}" | sha256sum -c -
            echo "6ec44497a312b98164ba82fdbc445268f68e44147cb3a7730d53ac83e1ce20d6  ${./webroot/mdui.css}" | sha256sum -c -
            grep -q 'mdui.global.js' ${./webroot/index.html}
            grep -q 'mdui.css' ${./webroot/index.html}
            grep -q 'class="mdui-theme-auto"' ${./webroot/index.html}
            grep -q 'content="light dark"' ${./webroot/index.html}
            grep -q 'color-scheme: light dark' ${./webroot/index.html}
            grep -q 'background: Canvas' ${./webroot/index.html}
            grep -q 'setTheme("auto")' ${./webroot/app.js}
            ! grep -q 'mdui-theme-dark' ${./webroot/index.html}
            touch $out
          '';
          module-zip-layout = pkgs.runCommand "sallyport-module-zip-layout" {
            nativeBuildInputs = [ pkgs.unzip pkgs.gnugrep ];
          } ''
            unzip -l ${module} | grep -q 'module.prop'
            unzip -l ${module} | grep -q 'service.sh'
            unzip -l ${module} | grep -q 'customize.sh'
            unzip -l ${module} | grep -q 'sallyportctl'
            unzip -l ${module} | grep -q 'bin/bootctl-aidl-arm64'
            unzip -l ${module} | grep -q 'profiles/pagani-lineage-23.2.env'
            unzip -l ${module} | grep -q 'payload/uefi/manifest.env'
            unzip -l ${module} | grep -q 'payload/uefi/mu-silicium-pagani.img'
            unzip -l ${module} | grep -q 'webroot/index.html'
            unzip -l ${module} | grep -q 'webroot/mdui.global.js'
            unzip -l ${module} | grep -q 'webroot/mdui.css'
            touch $out
          '';
          unit-tests = pkgs.runCommand "sallyport-unit-tests" {
            nativeBuildInputs = [
              pkgs.bash
              pkgs.busybox
              pkgs.coreutils
              pkgs.gnugrep
              pkgs.gnused
            ];
          } ''
            export SALLYPORT_TEST_SH=${pkgs.busybox}/bin/sh
            export SALLYPORT_TEST_ROOT=${./.}
            ${pkgs.bash}/bin/bash ${./tests/run-tests.sh}
            touch $out
          '';
        }
      );

      formatter = forAllSystems (pkgs: pkgs.nixfmt-tree);
    };
}
