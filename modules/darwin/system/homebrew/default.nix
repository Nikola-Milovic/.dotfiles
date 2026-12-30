{
  config,
  inputs,
  lib,
  namespace,
  pkgs,
  ...
}:
let
  inherit (lib) mkIf;
  inherit (lib.${namespace}) mkBoolOpt;

  cfg = config.${namespace}.system.homebrew;
in
{
  options.${namespace}.system.homebrew = {
    enable = mkBoolOpt false "Whether to install and manage Homebrew through nix-homebrew.";
    enableRosetta = mkBoolOpt false "Whether to install the Intel Homebrew prefix for Rosetta packages.";
    mutableTaps = mkBoolOpt false "Whether to allow imperative Homebrew tap changes.";
  };

  # nix-homebrew skips fetching brew itself, but manual updates still run
  # git init in the read-only core tap. Keep the upstream package and version.
  # TODO: Remove once nix-homebrew handles explicit updates with immutable taps.
  options.nix-homebrew.package = lib.mkOption {
    apply =
      brew:
      if !cfg.enable || config.nix-homebrew.mutableTaps then
        brew
      else
        pkgs.applyPatches {
          src = brew;
          inherit (brew) version;
          postPatch = ''
            substituteInPlace Library/Homebrew/cmd/update.sh \
              --replace-fail '  homebrew-command-enable-debug' '  if [[ -z "$HOMEBREW_QUIET" ]]; then
                echo "Skipping brew update. Nix pins Homebrew and its taps." >&2
                echo "In the dotfiles repo, run just brew-update, review flake.lock, then run just darwin-switch." >&2
              fi
              return 0'
          '';
        };
  };

  config = mkIf cfg.enable {
    nix-homebrew = {
      enable = true;
      enableRosetta = cfg.enableRosetta;
      user = config.system.primaryUser;
      autoMigrate = true;
      mutableTaps = cfg.mutableTaps;
      taps = {
        "homebrew/homebrew-core" = inputs.homebrew-core;
        "homebrew/homebrew-cask" = inputs.homebrew-cask;
      };
    };

    homebrew = {
      enable = true;
      taps = builtins.attrNames config.nix-homebrew.taps;
      onActivation = {
        autoUpdate = false;
        upgrade = false;
        cleanup = "none";
      };
    };
  };
}
