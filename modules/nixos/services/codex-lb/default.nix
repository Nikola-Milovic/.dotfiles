{
  config,
  lib,
  namespace,
  ...
}:
let
  inherit (lib) mkEnableOption mkIf;
  cfg = config.${namespace}.services.codex-lb;
in
{
  options.${namespace}.services.codex-lb = {
    enable = mkEnableOption "codex-lb proxy";
  };

  config = mkIf cfg.enable {
    ${namespace}.services.docker.enable = true;

    virtualisation.oci-containers = {
      backend = "docker";
      containers.codex-lb = {
        image = "ghcr.io/soju06/codex-lb:latest";
        autoStart = true;
        networks = [ "host" ];
        volumes = [ "codex-lb-data:/var/lib/codex-lb" ];
      };
    };

    systemd.services = {
      codex-lb-resources = {
        description = "Create codex-lb Docker volume";
        requires = [ "docker.service" ];
        after = [ "docker.service" ];
        path = [ config.virtualisation.docker.package ];
        serviceConfig.Type = "oneshot";
        script = ''
          docker volume inspect codex-lb-data >/dev/null 2>&1 \
            || docker volume create codex-lb-data >/dev/null
        '';
      };

      docker-codex-lb = {
        requires = [ "codex-lb-resources.service" ];
        after = [ "codex-lb-resources.service" ];
      };
    };
  };
}
