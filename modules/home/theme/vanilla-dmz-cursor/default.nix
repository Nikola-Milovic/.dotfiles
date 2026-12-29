{
  config,
  lib,
  pkgs,
  namespace,
  ...
}:
let
  inherit (lib) mkEnableOption mkForce mkIf;

  cfg = config.${namespace}.theme.vanilla-dmz-cursor;
in
{
  options.${namespace}.theme.vanilla-dmz-cursor = {
    enable = mkEnableOption "vanilla dmz cursor";
  };

  config = mkIf cfg.enable {
    ${namespace}.theme.gtk.cursor = mkForce {
      package = pkgs.vanilla-dmz;
      name = "Vanilla-DMZ";
    };
  };
}
