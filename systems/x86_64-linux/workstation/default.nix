{
  pkgs,
  lib,
  namespace,
  ...
}:
let
  inherit (lib.${namespace})
    disabled
    enabled
    ;
in
{
  imports = [ ./hardware-configuration.nix ];

  # Keep Sway, xdg-desktop-portal-wlr, and capture clients on the GPU driving
  # the monitor. Otherwise wlroots renders on the iGPU and screen capture
  # crosses GPUs, producing black or corrupted DMA-BUF frames.
  environment.sessionVariables.WLR_DRM_DEVICES = "/dev/dri/rx7700xt-card";
  environment.systemPackages = [ pkgs.gpu-screen-recorder-gtk ];
  services.udev.extraRules = ''
    SUBSYSTEM=="drm", KERNEL=="card[0-9]", ATTRS{vendor}=="0x1002", ATTRS{device}=="0x747e", SYMLINK+="dri/rx7700xt-card"
  '';

  # Install the recorder and create the capability wrapper required for
  # promptless direct KMS capture, bypassing the desktop portal.
  programs.gpu-screen-recorder.enable = true;

  # Monitor NVMe SMART critical warnings, temperature, and media errors.
  services.smartd = {
    enable = true;
    notifications.systembus-notify.enable = true;
  };

  # --------------
  custom = {
    virtualisation.kvm = enabled;
    system = {
      general = {
        gcRetentionDays = "3d";
      };

      keyboard.layout = "dvorak";

      fonts = enabled;
      # NEVER DISABLE IMPERMANENCE
      impermanence = {
        enable = true;
        device = "/dev/disk/by-partlabel/nixos-root";
        userDirectories = [ ".config/gpu-screen-recorder" ];
      };

      disko.btrfs = {
        enable = true;
        swapSize = "64G";
        device = "/dev/disk/by-id/nvme-CT2000T500SSD8_240646EA8F78";
      };
    };

    programs = {
      nh = enabled;
      vpn = enabled;
      calibre = enabled;
      nix-ld = enabled;
      mkcert = enabled;
      rustdesk = enabled;
    };

    security = {
      keyring = enabled;
      polkit = enabled;
    };

    desktop = {
      displaymanager.tuigreet = enabled;
      wms.sway = enabled;
      # RustDesk (and any other unattended screencast client) must not be
      # blocked by the on-screen output chooser.
      addons.xdg-portal.screencastOutput = "DP-2";
    };

    services = {
      ups = enabled;
      ssh = enabled;
      tailscale = {
        enable = true;
        zellijWeb.enable = true;
      };
      docker = enabled;
      networkmon = disabled;
      ollama = {
        enable = true;
        acceleration = "rocm";
        rocmOverrideGfx = "11.0.0"; # RX 7000 series
        loadModels = [ "llama3.2:3b" ];
      };
    };

    user = {
      hashedPassword = "$6$lP/WAcHvSHwBHxMn$ou44X10FVP3kHaTrIBSpwZGA0jlf5YSLp2lha9fSeJcOLaw5lvWD9BuH3lyNs3qlASqfe/TVtDSkpj5PzpWJK1";
      fullName = "Nikola Milovic";
      extraOptions.linger = true;
      extraGroups = [
        "wheel"
        "video"
      ];
    };

    hardware = {
      gpu.amd = {
        enable = true;
        enableRocmSupport = true;
      };
      opentablet = enabled;
      cpu.amd = enabled;
      opengl = enabled;
      networking = enabled;
      audio = enabled;
      i2c = enabled;
    };
  };
}
