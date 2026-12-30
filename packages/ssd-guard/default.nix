{ pkgs, lib }:
pkgs.writeShellApplication {
  name = "ssd-guard";
  runtimeInputs = lib.optionals pkgs.stdenv.hostPlatform.isLinux [ pkgs.libnotify ];
  text = ''
    exec ${pkgs.python3}/bin/python3 ${./ssd_guard.py} "$@"
  '';
  meta = {
    description = "Runaway log killer/truncator, pileup guard, and NVMe SSD write-burst watchdog";
    mainProgram = "ssd-guard";
    platforms = lib.platforms.unix;
  };
}
