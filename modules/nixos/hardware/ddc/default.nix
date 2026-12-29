{
  config,
  lib,
  namespace,
  ...
}:
let
  inherit (lib) mkEnableOption mkIf;

  cfg = config.${namespace}.hardware.i2c;
in
{
  options.${namespace}.hardware.i2c = {
    enable = mkEnableOption "i2c";
  };

  # https://github.com/NixOS/nixpkgs/issues/292049
  config = mkIf cfg.enable { hardware.i2c.enable = true; };
}
