{
  config,
  pkgs,
  lib,
  namespace,
  ...
}:
let
  inherit (lib) mkIf;
  inherit (lib.${namespace}) mkBoolOpt;
  cfg = config.${namespace}.desktop.addons.wallpapers;
  inherit (pkgs.custom) wallpapers;
in
{
  options.${namespace}.desktop.addons.wallpapers = {
    enable = mkBoolOpt false "Whether or not to add wallpapers to ~/pictures/wallpapers.";
  };

  config = mkIf cfg.enable {
    home.file = lib.listToAttrs (
      map (
        name:
        let
          wallpaper = wallpapers.${name};
        in
        {
          name = "pictures/wallpapers/${wallpaper.fileName}";
          value.source = wallpaper;
        }
      ) wallpapers.names
    );
  };
}
