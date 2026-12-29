{
  pkgs,
  config,
  namespace,
  lib,
  ...
}:
let
  inherit (lib) mkEnableOption mkIf;
  cfg = config.${namespace}.programs.vpn;
in
{
  options.${namespace}.programs.vpn = {
    enable = mkEnableOption "vpn";
  };

  config = mkIf cfg.enable {
    # sudo nmcli connection import type openvpn file
    networking.networkmanager.plugins = [ pkgs.networkmanager-openvpn ];

    ${namespace}.system.impermanence.directories = [ "/root/.cert/nm-openvpn" ];
  };
}
