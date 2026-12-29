{
  pkgs,
  config,
  namespace,
  lib,
  ...
}:
let
  inherit (lib) mkEnableOption mkIf;

  cfg = config.${namespace}.services.docker;
in
{
  options.${namespace}.services.docker = {
    enable = mkEnableOption "Docker";
  };

  config = mkIf cfg.enable {
    ${namespace} = {
      user.extraGroups = [ "docker" ];
      system.impermanence = {
        directories = [ "/var/lib/docker" ];
        userDirectories = [
          ".local/share/docker"
          ".docker"
        ];
      };
    };

    users.users.${config.${namespace}.user.name}.packages = [ pkgs.docker-compose ];

    virtualisation.docker = {
      enable = true;
      enableOnBoot = true;
      autoPrune = {
        enable = true;
        dates = "weekly";
      };
      daemon.settings = {
        insecure-registries = [ "100.65.28.102:5000" ];
      };
    };
  };
}
