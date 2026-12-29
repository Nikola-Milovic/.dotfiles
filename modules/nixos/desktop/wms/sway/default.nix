{
  config,
  lib,
  namespace,
  ...
}:
let
  inherit (lib) mkIf mkEnableOption;
  inherit (lib.${namespace}) enabled;

  cfg = config.${namespace}.desktop.wms.sway;
in
{
  options.${namespace}.desktop.wms.sway = {
    enable = mkEnableOption "Sway";
  };

  config = mkIf cfg.enable {
    custom = {
      desktop.addons.xdg-portal = enabled;
    };

    # Home Manager provides swaylock, but PAM authentication must be
    # configured at the NixOS level.
    security.pam.services.swaylock = { };

    services.libinput = enabled;
  };
}
