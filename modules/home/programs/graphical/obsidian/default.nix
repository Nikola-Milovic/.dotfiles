{
  pkgs,
  config,
  namespace,
  lib,
  ...
}:
let
  inherit (lib) mkIf mkEnableOption;
  cfg = config.${namespace}.programs.graphical.obsidian;
in
{
  options.${namespace}.programs.graphical.obsidian = {
    enable = mkEnableOption "obsidian";
  };

  config = mkIf cfg.enable {
    ${namespace}.impermanence.directories = [ ".config/obsidian" ];

    home.packages = [ pkgs.obsidian ];
  };
}
