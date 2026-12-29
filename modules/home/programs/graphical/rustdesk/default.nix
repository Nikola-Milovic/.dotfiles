{
  config,
  lib,
  pkgs,
  namespace,
  ...
}:
let
  inherit (lib) mkEnableOption mkIf;

  cfg = config.${namespace}.programs.graphical.rustdesk;
  server = "rustdesk-prod.tail469983.ts.net";
  publicKey = "9DFUNlWkOhsqaKw4iptm97LLCUsjpEV33S22j2BMIwo=";
  rustdeskBinary =
    if pkgs.stdenv.hostPlatform.isDarwin then
      "/Applications/RustDesk.app/Contents/MacOS/RustDesk"
    else
      "${pkgs.rustdesk}/bin/rustdesk";
  configure = pkgs.writeShellApplication {
    name = "rustdesk-configure";
    runtimeInputs = [ pkgs.coreutils ];
    text = ''
      # RustDesk 1.4.9's supported --option CLI routes root requests to the
      # active user's IPC server. Keep the app running so no root-only
      # fallback config is written instead of the user's live settings.
      if [[ ! -S "/tmp/RustDesk-$(id -u)/ipc" ]]; then
        echo "Open RustDesk, connect Tailscale, then run rustdesk-configure again." >&2
        exit 1
      fi
      sudo -v
      sudo ${lib.escapeShellArg rustdeskBinary} --option custom-rendezvous-server ${lib.escapeShellArg server}
      sudo ${lib.escapeShellArg rustdeskBinary} --option relay-server ${lib.escapeShellArg "${server}:21117"}
      sudo ${lib.escapeShellArg rustdeskBinary} --option key ${lib.escapeShellArg publicKey}
      sudo ${lib.escapeShellArg rustdeskBinary} --option api-server ""
      echo "RustDesk configured for ${server}. Tailscale must be connected."
    '';
  };
in
{
  options.${namespace}.programs.graphical.rustdesk = {
    enable = mkEnableOption "rustdesk";
  };

  config = mkIf cfg.enable {
    ${namespace}.impermanence.directories = mkIf pkgs.stdenv.hostPlatform.isLinux [
      ".config/rustdesk"
    ];
    # Darwin installs the app through custom.apps.rustdesk (Homebrew).
    home.packages = lib.optionals pkgs.stdenv.hostPlatform.isLinux [ pkgs.rustdesk ] ++ [ configure ];
  };
}
