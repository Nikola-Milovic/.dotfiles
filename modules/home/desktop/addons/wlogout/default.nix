{
  config,
  lib,
  namespace,
  pkgs,
  ...
}:
let
  inherit (lib)
    getExe
    getExe'
    mkIf
    mkEnableOption
    ;
  inherit (lib.${namespace}) mkBoolOpt;

  cfg = config.${namespace}.desktop.addons.wlogout;

  lockAndIdle = pkgs.writeShellApplication {
    name = "lock-and-idle";
    text = ''
      idle_pid=""

      cleanup() {
        if [[ -n "$idle_pid" ]]; then
          kill "$idle_pid" 2>/dev/null || true
          wait "$idle_pid" 2>/dev/null || true
        fi

        ${getExe' config.wayland.windowManager.sway.package "swaymsg"} "output * power on" >/dev/null 2>&1 || true
      }

      trap cleanup EXIT INT TERM

      ${getExe pkgs.swayidle} -w \
        timeout ${toString cfg.monitorOffDelay} '${getExe' config.wayland.windowManager.sway.package "swaymsg"} "output * power off"' \
        resume '${getExe' config.wayland.windowManager.sway.package "swaymsg"} "output * power on"' &
      idle_pid=$!

      ${getExe config.programs.swaylock.package}
    '';
  };
in
{
  options.${namespace}.desktop.addons.wlogout = {
    enable = mkEnableOption "wlogout";
    monitorOffDelay = lib.mkOption {
      type = lib.types.ints.positive;
      default = 30;
      description = "Seconds to wait before powering off outputs after locking from wlogout.";
    };
  };

  config = mkIf cfg.enable {
    programs.wlogout = {
      enable = true;
      package = pkgs.wlogout;

      layout = [
        {
          label = "lock";
          action = getExe lockAndIdle;
          text = "Lock";
          keybind = "l";
        }
        {
          label = "hibernate";
          action = "systemctl hibernate";
          text = "Hibernate";
          keybind = "h";
        }
        {
          label = "logout";
          action = "${getExe' config.wayland.windowManager.sway.package "swaymsg"} exit";
          text = "Logout";
          keybind = "e";
        }
        {
          label = "shutdown";
          action = "systemctl poweroff";
          text = "Shutdown";
          keybind = "s";
        }
        {
          label = "suspend";
          action = "systemctl suspend";
          text = "Suspend";
          keybind = "u";
        }
        {
          label = "reboot";
          action = "systemctl reboot";
          text = "Reboot";
          keybind = "r";
        }
      ];
      style = # css
        ''
          * {
            background-image: none;
            font-family: MonaspiceNe Nerd Font;
            font-size: 20px;
          }
          window {
            background-color: rgba(36, 39, 58, 0.9);
          }
          button {
            color: #cad3f5;
            background-color: #1e2030;
            border-style: solid;
            border-width: 2px;
            background-repeat: no-repeat;
            background-position: center;
            background-size: 15%;
          }

          button:focus,
          button:active,
          button:hover {
            background-color: #181926;
            outline-style: none;
          }

          #lock {
            background-image: image(
              url("${config.programs.wlogout.package}/share/wlogout/icons/lock.png"),
              url("/usr/local/share/wlogout/icons/lock.png")
            );
            color: #8aadf4;
          }

          #logout {
            background-image: image(
              url("${config.programs.wlogout.package}/share/wlogout/icons/logout.png"),
              url("/usr/local/share/wlogout/icons/logout.png")
            );
            color: #8aadf4;
          }

          #suspend {
            background-image: image(
              url("/${config.programs.wlogout.package}/share/wlogout/icons/suspend.png"),
              url("/usr/local/share/wlogout/icons/suspend.png")
            );
            color: #8aadf4;
          }

          #hibernate {
            background-image: image(
              url("/${config.programs.wlogout.package}/share/wlogout/icons/hibernate.png"),
              url("/usr/local/share/wlogout/icons/hibernate.png")
            );
            color: #8aadf4;
          }

          #shutdown {
            background-image: image(
              url("/${config.programs.wlogout.package}/share/wlogout/icons/shutdown.png"),
              url("/usr/local/share/wlogout/icons/shutdown.png")
            );
            color: #8aadf4;
          }

          #reboot {
            background-image: image(
              url("/${config.programs.wlogout.package}/share/wlogout/icons/reboot.png"),
              url("/usr/local/share/wlogout/icons/reboot.png")
            );
            color: #8aadf4;
          }
        '';
    };
  };
}
