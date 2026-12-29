{
  options,
  inputs,
  system,
  pkgs,
  config,
  namespace,
  lib,
  ...
}:
with lib;
with lib.${namespace};
let
  cfg = config.${namespace}.programs.terminal.bash;
in
{
  options.${namespace}.programs.terminal.bash = with types; {
    enable = mkBoolOpt false "Enable Bash";
  };

  config = mkIf cfg.enable {

    programs.bash = {
      enable = true;
      enableCompletion = true;

      initExtra = mkIf pkgs.stdenv.hostPlatform.isDarwin ''
        if [ -d /Applications/Ghostty.app/Contents/Resources/terminfo ]; then
          export TERMINFO_DIRS="/Applications/Ghostty.app/Contents/Resources/terminfo:$TERMINFO_DIRS"
        fi
      '';

      shellAliases = {
        c = "clear";
        less = "less -x4RFsX";
      };

      sessionVariables = {
        PAGER = "less";
        LESS = "-R";
        LESSOPEN = "| ${pkgs.source-highlight}/bin/src-hilite-lesspipe.sh %s";
        VITEST_MAX_WORKERS = "8";
      };
    };

    home.packages = with pkgs; [
      source-highlight
    ];

    home.file."Library/Application Support/com.mitchellh.ghostty/config.ghostty" =
      mkIf pkgs.stdenv.hostPlatform.isDarwin
        {
          force = true;
          text = ''
            command = /run/current-system/sw/bin/bash
          '';
        };
  };
}
