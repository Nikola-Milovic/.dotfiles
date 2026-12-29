{
  config,
  lib,
  namespace,
  ...
}:
let
  inherit (lib)
    mkEnableOption
    mkForce
    mkIf
    types
    ;
  inherit (lib.${namespace}) mkOpt;

  cfg = config.${namespace}.hardware.networking;
in
{
  options.${namespace}.hardware.networking = {
    enable = mkEnableOption "Networking";
    hosts = mkOpt types.attrs { } "An attribute set to merge with `networking.hosts`";
  };

  config = mkIf cfg.enable {
    custom.user.extraGroups = [ "networkmanager" ];

    environment.etc.hosts.mode = "0644";

    networking = {
      firewall = {
        enable = true;
        # Avoid strict rpfilter drops on tunneled traffic (e.g. tailscale0 + docker bridges).
        checkReversePath = "loose";
        # Local network interface used for mobile development to connect to the host machine
        trustedInterfaces = [
          "enp119s0"
          "tailscale0"
          "docker0"
          "br-+"
        ];
      };

      nameservers = mkForce [
        "1.1.1.1"
        "9.9.9.9"
        "8.8.8.8"
      ];

      hosts = cfg.hosts // {
        "127.0.0.1" = [
          "local.test"
          "host.docker.internal"
        ]
        ++ (cfg.hosts."127.0.0.1" or [ ]);
      };

      networkmanager = {
        enable = true;
        dhcp = "internal";

        # Try and solve the issue of NM attaching the router as the default NS
        dns = "none";
        settings = {
          main = {
            rc-manager = "unmanaged";
          };
        };
      };
    };
  };
}
