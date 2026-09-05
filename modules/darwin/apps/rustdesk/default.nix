{
  config,
  lib,
  namespace,
  ...
}:
{
  options.${namespace}.apps.rustdesk.enable = lib.mkEnableOption "RustDesk through Homebrew";

  config = lib.mkIf config.${namespace}.apps.rustdesk.enable {
    homebrew = {
      enable = true;
      casks = [ "rustdesk" ];
    };
  };
}
