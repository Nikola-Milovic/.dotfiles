{
  lib,
  config,
  osConfig ? { },
  pkgs,
  namespace,
  ...
}:
let
  inherit (lib) mkIf;
  inherit (lib.${namespace}) mkBoolOpt;
  cfg = config.${namespace}.programming;
  osProgrammingEnabled = lib.attrByPath [ namespace "programming" "enable" ] false osConfig;
in
{
  options.${namespace}.programming = {
    enable = mkBoolOpt osProgrammingEnabled "R U PROGRAMMING?";
  };

  config = mkIf cfg.enable {
    home.packages = with pkgs; [
      devbox
      nodejs_24
    ];
    home.sessionPath = [
      "$HOME/.local/bin"
      "$HOME/.cargo/bin"
    ];
    ${namespace}.impermanence = mkIf pkgs.stdenv.hostPlatform.isLinux {
      directories = [
        ".config/hcloud"
        ".config/claude"
        ".config/stripe"
        ".codex"
        ".claude"
        ".local/share/mkcert"
      ];
      files = [
        ".claude.json"
      ];
    };
  };
}
