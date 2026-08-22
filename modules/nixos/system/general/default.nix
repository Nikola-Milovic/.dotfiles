{
  options,
  config,
  lib,
  pkgs,
  namespace,
  ...
}:
let
  inherit (lib)
    mkEnableOption
    types
    mkIf
    mkForce
    ;
  inherit (lib.${namespace}) mkOpt;
  cfg = config.${namespace}.system.general;
in
{
  options.${namespace}.system.general = with types; {
    gcRetentionDays = mkOpt str "3d" "How many days of GC-able data to retain";
    maxJobs = mkOpt int 0 "Max jobs to allow nix";
    cores = mkOpt int 0 "Number of logical cores the system has";
  };

  config = {
    boot.initrd.systemd.enable = true;
    boot.initrd.systemd.emergencyAccess = true;
    boot.initrd.supportedFilesystems = mkIf config.${namespace}.system.disko.btrfs.enable (mkForce [
      "btrfs"
    ]);
    boot.loader.systemd-boot.enable = true;
    boot.loader.efi.canTouchEfiVariables = true;

    # https://github.com/NixOS/nixpkgs/pull/338181#issuecomment-2344510691
    boot = {
      kernel.sysctl."kernel.sysrq" = 244;
      tmp.useTmpfs = true;
    };

    services.earlyoom = {
      enable = true;
      enableNotifications = true;

      freeMemThreshold = 15;
      freeMemKillThreshold = 5;

      # Ignore swap as a trigger so the large swapfile cannot make earlyoom
      # wait until the desktop is already swap-thrashing.
      freeSwapThreshold = 100;
      freeSwapKillThreshold = 100;

      extraArgs = [
        "--sort-by-rss"
        "--prefer"
        "^MainThread$"
        "--avoid"
        "^(sway|foot|btop|\\.qemu-system-x8)$"
      ];
    };

    systemd.services.nix-daemon = {
      environment.TMPDIR = "/var/tmp";
    };

    systemd.settings.Manager.DefaultLimitNOFILE = 8192; # Unity recommends at least 4096

    system.stateVersion = "24.05";

    users = {
      mutableUsers = false;

      users = {
        root.hashedPassword = "$6$SS1zHvFP7bqY6yqo$g3R63sGjSlt8dAZh.oGznVg90GtSciNJDZU.BXb2SrVi.qHjnfcuiYRzwKdEoFq/gpJmQOWQ7Gr7ZVELKKXcr.";
      };
    };

    time.timeZone = "Europe/Belgrade";

    nix.settings.experimental-features = [
      "nix-command"
      "flakes"
    ];

    environment.systemPackages = with pkgs; [
      nixfmt
      wget
      vim
      git
      ghostty.terminfo
    ];
    environment.enableAllTerminfo = true;

    nix.gc = mkIf (config.${namespace}.programs.nh.enable == false) {
      automatic = true;
      dates = "weekly";
      options = "--delete-older-than ${cfg.gcRetentionDays}";
    };

    nix.settings = {
      cores = cfg.cores;
      max-jobs = if cfg.maxJobs > 0 then cfg.maxJobs else "auto";
    };

    services.xserver.displayManager.lightdm.enable = mkForce false;
  };
}
