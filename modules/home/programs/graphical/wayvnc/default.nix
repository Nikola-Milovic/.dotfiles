{
  config,
  lib,
  pkgs,
  namespace,
  ...
}:
let
  inherit (lib)
    getExe
    mkEnableOption
    mkIf
    mkOption
    types
    ;

  cfg = config.${namespace}.programs.graphical.wayvnc;
in
{
  options.${namespace}.programs.graphical.wayvnc = {
    enable = mkEnableOption "wayvnc";
    address = mkOption {
      type = types.str;
      default = "localhost:5900";
      description = "Address and port on which WayVNC listens.";
    };
    output = mkOption {
      type = types.nullOr types.str;
      default = null;
      description = "Sway output captured by WayVNC, or the first output when unset.";
    };
  };

  config = mkIf cfg.enable {
    home.packages = [ pkgs.wayvnc ];

    systemd.user.services.wayvnc = {
      Unit = {
        Description = "WayVNC server for the active Sway session";
        Documentation = "man:wayvnc(1)";
        PartOf = [ "graphical-session.target" ];
        After = [ "graphical-session-pre.target" ];
        StartLimitIntervalSec = 0;
      };

      Service = {
        ExecStart = lib.concatStringsSep " " (
          [ (getExe pkgs.wayvnc) ]
          ++ lib.optionals (cfg.output != null) [ "--output=${cfg.output}" ]
          ++ [ cfg.address ]
        );
        Restart = "on-failure";
        RestartSec = 2;
      };

      Install.WantedBy = [ "graphical-session.target" ];
    };
  };
}
