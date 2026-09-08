{
  config,
  lib,
  pkgs,
  namespace,
  ...
}:
let
  inherit (lib) mkEnableOption mkIf;

  cfg = config.${namespace}.gamedev;
in
{
  options.${namespace}.gamedev = {
    enable = mkEnableOption "game development tools";
  };

  config = mkIf cfg.enable {
    home.packages = [ pkgs.godot_4 ];

    ${namespace}.impermanence.directories = [
      ".config/godot"
      ".local/share/godot"
    ];
  };
}
