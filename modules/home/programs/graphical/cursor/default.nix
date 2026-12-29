{
  pkgs,
  config,
  namespace,
  lib,
  ...
}:
let
  inherit (lib) mkIf;
  inherit (lib.${namespace}) mkBoolOpt;

  cfg = config.${namespace}.programs.graphical.cursor;
in
{
  options.${namespace}.programs.graphical.cursor = {
    enable = mkBoolOpt false "Enable cursor";
  };

  config = mkIf cfg.enable {
    ${namespace}.impermanence.directories = [
      ".cursor"
      ".config/Cursor"
    ];

    home.packages = [ pkgs.appimage-run ];

    programs.bash.shellAliases = {
      cursor = "appimage-run ~/files/cursor-latest.AppImage";
    };
  };
}
