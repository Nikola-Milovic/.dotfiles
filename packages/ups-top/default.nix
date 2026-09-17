{ pkgs, lib }:
pkgs.writeShellApplication {
  name = "ups_top";
  runtimeInputs = [ pkgs.nut ];
  text = ''
    exec ${pkgs.python3}/bin/python3 ${./ups_top.py} "$@"
  '';
  meta = {
    description = "Live, read-only NUT UPS dashboard";
    mainProgram = "ups_top";
    platforms = lib.platforms.linux;
  };
}
