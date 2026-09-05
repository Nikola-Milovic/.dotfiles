{
  options,
  config,
  osConfig ? { },
  lib,
  pkgs,
  namespace,
  ...
}:
let
  inherit (lib)
    types
    mkIf
    optionalString
    getExe
    ;
  inherit (lib.${namespace}) enabled mkOpt mkBoolOpt;
  cfg = config.${namespace}.desktop.wms.sway;
  osSwayEnabled = lib.attrByPath [ namespace "desktop" "wms" "sway" "enable" ] false osConfig;
  # Standalone Home Manager evaluations do not receive NixOS' `osConfig`.
  # Keep them aligned with the Linux hosts' default keyboard choice.
  osKeyboardXkb = lib.attrByPath [ namespace "system" "keyboard" "xkb" ] {
    layout = "us";
    variant = "dvorak";
  } osConfig;
in
{
  options.${namespace}.desktop.wms.sway = with types; {
    enable = mkBoolOpt osSwayEnabled "Sway";
    modifier = mkOpt str "Mod1" "Modifier key to use";
    extraConfig = mkOpt str "" "Additional configuration for the Sway config file.";
    keyboardLayout = mkOpt str osKeyboardXkb.layout "xkb_layout to use.";
    keyboardVariant = mkOpt str osKeyboardXkb.variant "xkb_variant to use.";
    term = mkOpt package pkgs.foot "The terminal to use.";
    filemanager = mkOpt package pkgs.nemo "The file manager to use.";
    launcherCmd = mkOpt str "" "The launcher command to use.";
    wallpaper = mkOpt (nullOr package) null "The wallpaper to display.";
  };

  imports = lib.snowfall.fs.get-non-default-nix-files ./.;

  config = mkIf cfg.enable {
    # Desktop additions
    custom = {
      desktop = {
        filemanagers.nemo = enabled;
        addons = {
          gammastep = enabled;
          foot = enabled;
          wofi = enabled;
          wallpapers = enabled;
          wlogout = enabled;
          mako = enabled;
        };
      };

      theme = {
        gtk = enabled;
        qt = enabled;
      };
    };

    home = {
      packages = with pkgs; [
        # xwaylandvideobridge
        swaylock
        swayidle
        xwayland
        sway-contrib.grimshot
        swaylock-fancy

        custom.monitor-control
        custom.gammastep-helper

        grim # screenshot functionality
        slurp # screenshot functionality

        wl-clipboard
        wf-recorder
        libinput
        playerctl
        brightnessctl
        glib # for gsettings
        # gtk3.out # for gtk-launch
        gnome-control-center
      ];

      sessionVariables = {
        SDL_VIDEODRIVER = "wayland";
        _JAVA_AWT_WM_NONREPARENTING = 1;
        MOZ_ENABLE_WAYLAND = 1;
        XDG_SESSION_TYPE = "wayland";
        NIXOS_OZONE_WL = "1";
        XDG_SESSION_DESKTOP = "sway";
        XDG_CURRENT_DESKTOP = "sway";
      };
    };

    wayland.windowManager.sway = {
      enable = true;
      wrapperFeatures.gtk = true;
      xwayland = true;

      # RustDesk's root service discovers the session (DISPLAY, WAYLAND_DISPLAY,
      # DBUS_SESSION_BUS_ADDRESS) by reading the environment of xdg-desktop-portal.
      # With Xwayland running it takes its Xwayland code path, which only accepts
      # the result when XAUTHORITY is also set; otherwise every variable stays
      # empty and `rustdesk --server` cannot reach the compositor. Sway never sets
      # XAUTHORITY. $HOME/.Xauthority is libXau's built-in default, so exporting
      # it changes nothing for X clients.
      extraSessionCommands = ''
        export XAUTHORITY="$HOME/.Xauthority"
      '';

      checkConfig = false;

      systemd = {
        enable = true;
        xdgAutostart = true;

        variables = [ "--all" ];
      };

      inherit (cfg) extraConfig;

      config = {
        modifier = cfg.modifier;
        bars = [ ];
        # Use Mouse+$mod to drag floating windows to their wanted position
        floating.modifier = cfg.modifier;
        terminal = getExe cfg.term;
        menu = cfg.launcherCmd;
        input = {
          "*" = {
            xkb_layout = cfg.keyboardLayout;
          }
          // lib.optionalAttrs (cfg.keyboardVariant != "") {
            xkb_variant = cfg.keyboardVariant;
          };
        };

        window = {
          titlebar = false;
          border = 0;
        };
        floating = {
          titlebar = false;
          border = 0;
        };

        gaps = {
          inner = 8;
          vertical = 0;
          outer = 0;
          smartGaps = true;
          smartBorders = "no_gaps";
        };

        fonts = {
          names = [ "JetBrainsMono Nerd Font" ];
          size = 10.0;
        };

        output = mkIf (cfg.wallpaper != null) {
          "*" = {
            bg = "${cfg.wallpaper.gnomeFilePath or cfg.wallpaper} fill";
          };
        };

        startup = [
          # Launch services waiting for the systemd target sway-session.target
          { command = "systemctl --user import-environment; systemctl --user start sway-session.target"; }
          # Do not start a second session bus here. systemd already provides
          # dbus-broker on $XDG_RUNTIME_DIR/bus and pam_systemd exports
          # DBUS_SESSION_BUS_ADDRESS. A manual dbus-daemon on the same socket
          # path hijacks the bus: the portals then get D-Bus-activated outside
          # systemd, so they run without their unit's --config, do not log to
          # the journal, and `systemctl --user restart` cannot reach them.
          # Notification daemon
          { command = "mako"; }
        ];
      };
    };
  };
}
