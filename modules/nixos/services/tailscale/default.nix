{
  config,
  namespace,
  lib,
  ...
}:
with lib;
with lib.${namespace};
let
  cfg = config.${namespace}.services.tailscale;
in
{
  options.${namespace}.services.tailscale = with types; {
    enable = mkEnableOption "Tailscale";

    zellijWeb = {
      enable = mkEnableOption "private HTTPS access to the Zellij web client through Tailscale Serve";
      port = mkOpt port 8082 "Local Zellij web server port proxied by Tailscale Serve";
    };
  };

  config = mkIf cfg.enable {
    services.tailscale.enable = true;
    ${namespace}.system.impermanence.directories = [
      "/var/lib/tailscale"
    ];

    systemd.services.tailscale-serve-zellij = mkIf cfg.zellijWeb.enable {
      description = "Expose the Zellij web client privately with Tailscale Serve";
      documentation = [
        "https://tailscale.com/kb/1242/tailscale-serve"
        "https://zellij.dev/documentation/web-client.html"
      ];
      after = [ "tailscaled.service" ];
      wants = [ "tailscaled.service" ];
      wantedBy = [ "multi-user.target" ];

      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = "${lib.getExe config.services.tailscale.package} serve --bg --yes --https=443 http://127.0.0.1:${toString cfg.zellijWeb.port}";
        ExecStop = "${lib.getExe config.services.tailscale.package} serve --https=443 off";
        Restart = "on-failure";
        RestartSec = 5;
      };
    };
  };
}
