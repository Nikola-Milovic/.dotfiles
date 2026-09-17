{
  config,
  lib,
  pkgs,
  namespace,
  ...
}:
{
  options.${namespace}.services.ups.enable =
    lib.mkEnableOption "Local monitoring-only Eaton UPS support";

  config = lib.mkIf config.${namespace}.services.ups.enable {
    power.ups = {
      enable = true;
      mode = "standalone";
      openFirewall = false;
      upsd.listen = [ { address = "127.0.0.1"; } ];
      upsmon = {
        enable = false;
        # Do not install the shutdown-time UPS kill-power service either.
        settings.POWERDOWNFLAG = null;
      };
      ups.eaton = {
        driver = "usbhid-ups";
        port = "auto";
        description = "Eaton Ellipse ECO 1200";
        shutdownOrder = -1;
        directives = [
          "vendorid = 0463"
          "productid = ffff"
        ];
      };
    };

    # NUT's sockets/runtime files are recreated at boot; no durable state needed.
    environment.systemPackages = [ pkgs.custom.ups-top ];
  };
}
