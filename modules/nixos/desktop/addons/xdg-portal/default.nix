{
  options,
  config,
  lib,
  pkgs,
  namespace,
  ...
}:
let
  inherit (lib)
    mkEnableOption
    mkOption
    types
    mkIf
    ;
  cfg = config.${namespace}.desktop.addons.xdg-portal;
in
{
  options.${namespace}.desktop.addons.xdg-portal = with types; {
    enable = mkEnableOption "xdg portal";
    screencastOutput = mkOption {
      type = nullOr str;
      default = null;
      example = "DP-2";
      description = ''
        Output that xdg-desktop-portal-wlr screencasts without prompting
        (chooser_type=none). null keeps the interactive slurp chooser, which
        is drawn on the physical screen and therefore unusable for unattended
        remote access (RustDesk).
      '';
    };
  };

  config = mkIf cfg.enable {
    xdg = {
      portal = {
        enable = true;
        wlr = {
          enable = true;
          # NixOS starts xdg-desktop-portal-wlr with --config pointing at the
          # ini generated from these settings, and xdpw then ignores every
          # other config location, so this is the only place that works.
          settings = mkIf (cfg.screencastOutput != null) {
            screencast = {
              chooser_type = "none";
              output_name = cfg.screencastOutput;
            };
          };
        };
        config = {
          common = {
            default = [ "gtk" ];
            "org.freedesktop.impl.portal.Secret" = [ "gnome-keyring" ];
          };
        };
        # wlr.enable already adds xdg-desktop-portal-wlr. Listing it here as
        # well creates duplicate systemd user-unit links when it is overlaid.
        extraPortals = with pkgs; [
          xdg-desktop-portal-gtk
        ];

        # https://github.com/NixOS/nixpkgs/pull/179204
        # gtkUsePortal = true;
      };
    };
  };
}
