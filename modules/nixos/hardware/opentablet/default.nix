{
  lib,
  namespace,
  config,
  ...
}:
let
  inherit (lib) mkIf mkEnableOption;
  cfg = config.${namespace}.hardware.opentablet;
in
{
  options.${namespace}.hardware.opentablet = {
    enable = mkEnableOption "support for opentablet";
  };

  config = mkIf cfg.enable {
    hardware.opentabletdriver = {
      enable = true;
      daemon.enable = true;
    };

    ${namespace}.system.impermanence.userDirectories = [ ".config/OpenTabletDriver" ];
  };
}
