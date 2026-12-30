{
  config,
  lib,
  pkgs,
  namespace,
  ...
}:
let
  inherit (lib)
    mkEnableOption
    mkIf
    mkOption
    types
    ;
  inherit (pkgs.stdenv.hostPlatform) isDarwin isLinux;
  cfg = config.${namespace}.services.ssd-guard;
  ssdGuardExe = lib.getExe pkgs.custom.ssd-guard;
  extraDirArgs = lib.concatMapStringsSep " " (
    d: "--watch-dir ${lib.escapeShellArg d}"
  ) cfg.extraWatchDirectories;
  commonEnv = {
    SSD_GUARD_WARN_LOG_MIB = toString cfg.warnLogSizeMiB;
    SSD_GUARD_MAX_PLAYER_LOG_MIB = toString cfg.maxUnityPlayerLogMiB;
    SSD_GUARD_WARN_WRITE_10M_GIB = toString cfg.warnWrite10mGiB;
    SSD_GUARD_WARN_WRITE_60M_GIB = toString cfg.warnWrite60mGiB;
    SSD_GUARD_WARN_FREE_GIB = toString cfg.warnFreeSpaceGiB;
  };
in
{
  options.${namespace}.services.ssd-guard = {
    enable = mkEnableOption "runaway log, disk pileup, and NVMe SSD write-burst watchdog";

    interval = mkOption {
      type = types.str;
      default = "2min";
      description = "How often the systemd user timer runs ssd-guard on Linux.";
    };

    darwinIntervalSeconds = mkOption {
      type = types.ints.positive;
      default = 300;
      description = "How often the launchd user agent runs ssd-guard on macOS (in seconds).";
    };

    warnLogSizeMiB = mkOption {
      type = types.ints.positive;
      default = 512;
      description = "Send a desktop alert when any watched .log file reaches this size in MiB.";
    };

    maxUnityPlayerLogMiB = mkOption {
      type = types.ints.positive;
      default = 2048;
      description = "Hard cap in MiB above which runaway Unity Player.log writers are stopped and closed huge logs are truncated.";
    };

    warnWrite10mGiB = mkOption {
      type = types.ints.positive;
      default = 25;
      description = "Alert when an SSD writes at least this many GiB within 10 minutes.";
    };

    warnWrite60mGiB = mkOption {
      type = types.ints.positive;
      default = 80;
      description = "Alert when an SSD writes at least this many GiB within 60 minutes.";
    };

    warnFreeSpaceGiB = mkOption {
      type = types.ints.positive;
      default = 30;
      description = "Alert when free disk space on / drops below this many GiB.";
    };

    extraWatchDirectories = mkOption {
      type = types.listOf types.str;
      default = [ ];
      description = "Additional directories to watch for oversized .log files.";
    };
  };

  config = mkIf cfg.enable {
    home.packages = [ pkgs.custom.ssd-guard ];

    systemd.user.services.ssd-guard = mkIf isLinux {
      Unit = {
        Description = "Protect NVMe SSDs from runaway log files, low space, and abnormal write bursts";
      };

      Service = {
        Type = "oneshot";
        ExecStart = "${ssdGuardExe} check${
          lib.optionalString (cfg.extraWatchDirectories != [ ]) " ${extraDirArgs}"
        }";
        Environment = lib.mapAttrsToList (k: v: "${k}=${v}") commonEnv;
      };
    };

    systemd.user.timers.ssd-guard = mkIf isLinux {
      Unit = {
        Description = "Periodic NVMe SSD write-burst and runaway log check";
      };

      Timer = {
        OnBootSec = "2min";
        OnUnitActiveSec = cfg.interval;
        Unit = "ssd-guard.service";
      };

      Install = {
        WantedBy = [ "timers.target" ];
      };
    };

    launchd.agents.ssd-guard = mkIf isDarwin {
      enable = true;
      config = {
        ProgramArguments = [
          ssdGuardExe
          "check"
        ]
        ++ lib.concatMap (d: [
          "--watch-dir"
          d
        ]) cfg.extraWatchDirectories;
        StartInterval = cfg.darwinIntervalSeconds;
        RunAtLoad = true;
        ProcessType = "Background";
        LowPriorityIO = true;
        EnvironmentVariables = commonEnv;
      };
    };
  };
}
