{
  config,
  pkgs,
  lib,
  namespace,
  ...
}:
let
  inherit (lib) types;
  inherit (lib.${namespace}) mkOpt;

  cfg = config.${namespace}.user;
in
{
  options.${namespace}.user = with types; {
    name = mkOpt str "nikola" "The name to use for the user account.";
    fullName = mkOpt str "Nikola Milovic" "The full name of the user.";
    group = mkOpt str "users" "The user's group.";
    email = mkOpt str "nikolamilovic2001@gmail.com" "The email of the user.";
    hashedPassword = mkOpt str "password" "The hashed password to use when the user is first created.";
    extraGroups = mkOpt (listOf str) [ ] "Groups for the user to be assigned.";
    extraOptions = mkOpt attrs { } "Extra options passed to `users.users.<name>`.";
  };

  config = {
    assertions = [
      {
        assertion = cfg.name != null;
        message = "${namespace}.user.name must be set";
      }
      {
        assertion = cfg.hashedPassword != null;
        message = "${namespace}.user.hashedPassword must be set";
      }
    ];

    users.users.${cfg.name} = {
      isNormalUser = true;

      inherit (cfg) name hashedPassword;

      createHome = true;

      home = "/home/${cfg.name}";
      group = cfg.group;

      shell = pkgs.bash;

      # Arbitrary user ID to use for the user. Since I only
      # have a single user on my machines this won't ever collide.
      # However, if you add multiple users you'll need to change this
      # so each user has their own unique uid (or leave it out for the
      # system to select).
      uid = 1000;

      extraGroups = [
        "wheel"
        "systemd-journal"
        "audio"
        "video"
        "input"
        "power"
        "nix"
      ]
      ++ cfg.extraGroups;
    }
    // cfg.extraOptions;
  };
}
