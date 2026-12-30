{
  lib,
  namespace,
  ...
}:
with lib.${namespace};
{
  custom = {
    user = enabled;

    programming = enabled;

    programs = {
      graphical.rustdesk = enabled;
      terminal = {
        ssh = enabled;
        git = enabled;
        starship = enabled;
        devenv = enabled;
        bash = enabled;
        common = enabled;
        vim = enabled;
        home-manager = enabled;
      };
    };

    security.sops = {
      enable = true;
      defaultSopsFile = lib.snowfall.fs.get-file "secrets/users/nikola/secrets.yaml";
    };

    services = {
      ssd-guard = enabled;
    };

    desktop.wms.aerospace = disabled;
  };
}
