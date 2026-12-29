{
  config,
  lib,
  pkgs,
  namespace,
  ...
}:
let
  inherit (lib) mkDefault mkEnableOption mkIf;

  cfg = config.${namespace}.security.polkit;
in
{
  options.${namespace}.security.polkit = {
    enable = mkEnableOption "polkit";
  };

  config = mkIf cfg.enable {
    environment.systemPackages = with pkgs; [ polkit_gnome ];

    security.polkit = {
      enable = true;
      extraArgs = mkDefault [ "--log-level=notice" ];

      extraConfig = ''
        /* Log authorization checks. */
        polkit.addRule(function(action, subject) {
          polkit.log("user " + subject.user + " is attempting action " + action.id + " from PID " + subject.pid);
        });

        /* Allow active local wheel users to manage power state without prompting. */
        polkit.addRule(function(action, subject) {
          if (
            subject.isInGroup("wheel")
            && subject.local
            && subject.active
            && [
              "org.freedesktop.login1.reboot",
              "org.freedesktop.login1.reboot-multiple-sessions",
              "org.freedesktop.login1.power-off",
              "org.freedesktop.login1.power-off-multiple-sessions",
              "org.freedesktop.login1.suspend",
              "org.freedesktop.login1.suspend-multiple-sessions",
              "org.freedesktop.login1.hibernate",
              "org.freedesktop.login1.hibernate-multiple-sessions",
            ].indexOf(action.id) !== -1
          ) {
            return polkit.Result.YES;
          }
        });
      '';
    };

    systemd = {
      user.services.polkit-gnome-authentication-agent-1 = {
        after = [ "graphical-session.target" ];
        description = "polkit-gnome-authentication-agent-1";
        wantedBy = [ "graphical-session.target" ];
        wants = [ "graphical-session.target" ];
        serviceConfig = {
          Type = "simple";
          ExecStart = "${pkgs.polkit_gnome}/libexec/polkit-gnome-authentication-agent-1";
          Restart = "on-failure";
          RestartSec = 1;
          TimeoutStopSec = 10;
        };
      };
    };
  };
}
