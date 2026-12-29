{
  config,
  lib,
  pkgs,
  namespace,
  ...
}:
let
  inherit (lib) mkEnableOption mkIf;
  cfg = config.${namespace}.desktop.filemanagers.nemo;
in
{
  options.${namespace}.desktop.filemanagers.nemo = {
    enable = mkEnableOption "Nemo file manager";
  };

  config = mkIf cfg.enable {
    ${namespace}.desktop.wms.sway.filemanager = pkgs.nemo;
    home.packages = [ pkgs.nemo ];
  };
}
