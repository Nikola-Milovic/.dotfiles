{
  config,
  lib,
  pkgs,
  namespace,
  ...
}:
let
  inherit (lib) mkEnableOption;

  cfg = config.${namespace}.programs.rustdesk;
in
{
  options.${namespace}.programs.rustdesk = {
    enable = mkEnableOption "rustdesk host service (root supervisor + uinput)";
  };

  config = lib.mkIf cfg.enable {
    # On Wayland the per-user `rustdesk --server` injects input through uinput,
    # but it never opens /dev/uinput itself: it talks over IPC to the root
    # `rustdesk --service`, which owns the uinput devices and spawns the
    # `--server` process into the active seat0 session (sudo -E -u <user>).
    # Installing only the client package leaves this machine uncontrollable.
    hardware.uinput.enable = true;

    # Adapted from upstream res/rustdesk.service.
    systemd.services.rustdesk = {
      description = "RustDesk";
      after = [
        "network.target"
        "systemd-user-sessions.service"
      ];
      wantedBy = [ "multi-user.target" ];
      # The supervisor shells out (sudo, sh -c, ps/pgrep, awk, xargs, loginctl,
      # getent, ...) and the user `--server` it spawns with `sudo -E` inherits
      # this PATH, so give it the wrappers (setuid sudo) and the system profile.
      path = [
        "/run/wrappers"
        "/run/current-system/sw"
      ];
      environment = {
        PULSE_LATENCY_MSEC = "60";
        PIPEWIRE_LATENCY = "1024/48000";
      };
      serviceConfig = {
        Type = "simple";
        ExecStart = "${pkgs.rustdesk}/bin/rustdesk --service";
        ExecStop = "${pkgs.procps}/bin/pkill -f \"rustdesk --\"";
        KillMode = "mixed";
        TimeoutStopSec = 30;
        User = "root";
        LimitNOFILE = 100000;
      };
    };
  };
}
