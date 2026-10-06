{ zellijPkgs }:
let
  # nixos-unstable's `zellij` is a wrapper; the build overrides the unwrapped binary.
  zellijPackage = zellijPkgs.zellij-unwrapped;
  # Zellij embeds precompiled built-in plugins, so rebuild the status bar WASM
  # with the extra quit-prefix hint before building the host binary.
  # Must match the release's rust-toolchain.toml channel.
  rustVersion = "1.95.0";
  bootstrapRust =
    zellijPkgs.callPackage "${zellijPkgs.path}/pkgs/development/compilers/rust/bootstrap.nix"
      {
        version = rustVersion;
        hashes = {
          x86_64-unknown-linux-gnu = "a47ac940abd12399d59ad15c877e7113fa35f2b9ec7e6a8a045d4fd8b9741dea";
          aarch64-apple-darwin = "ec23ad2e0e15a7397d2c3c232356149cc871b7df7f47e25c2acb1070157f5398";
        };
      };
  wasiStdArchive = zellijPkgs.fetchurl {
    url = "https://static.rust-lang.org/dist/2026-04-16/rust-std-${rustVersion}-wasm32-wasip1.tar.xz";
    hash = "sha256-huW22Yx1ILucOtT4y7vxS+ryMLDwa0N9s5jjxPfa5D4=";
  };
  wasiStd =
    zellijPkgs.runCommand "rust-std-wasm32-wasip1-${rustVersion}"
      {
        nativeBuildInputs = [ zellijPkgs.xz ];
      }
      ''
        mkdir -p "$out/lib/rustlib"
        tar -xf ${wasiStdArchive}
        cp -r \
          rust-std-${rustVersion}-wasm32-wasip1/rust-std-wasm32-wasip1/lib/rustlib/wasm32-wasip1 \
          "$out/lib/rustlib/"
      '';
  rustcWithWasiUnwrapped = bootstrapRust.rustc-unwrapped.overrideAttrs (oldAttrs: {
    installPhase = oldAttrs.installPhase + ''
      cp -r ${wasiStd}/lib/rustlib/wasm32-wasip1 "$out/lib/rustlib/"
    '';
  });
  statusBarRustPlatform = zellijPkgs.makeRustPlatform {
    cargo = bootstrapRust.cargo;
    rustc = zellijPkgs.wrapRustc rustcWithWasiUnwrapped;
  };
  statusBar = statusBarRustPlatform.buildRustPackage {
    pname = "zellij-status-bar";
    inherit (zellijPackage) version src cargoDeps;
    patches = [ ./show-session-quit-hint.patch ];
    buildPhase = ''
      runHook preBuild
      cargo build --offline --release --package status-bar --target wasm32-wasip1
      runHook postBuild
    '';
    doCheck = false;
    installPhase = ''
      runHook preInstall
      mkdir -p "$out"
      cp target/wasm32-wasip1/release/status-bar.wasm "$out/"
      runHook postInstall
    '';
  };
in
zellijPackage.overrideAttrs (oldAttrs: {
  postPatch = (oldAttrs.postPatch or "") + ''
    cp ${statusBar}/status-bar.wasm zellij-utils/assets/plugins/status-bar.wasm
  '';
})
