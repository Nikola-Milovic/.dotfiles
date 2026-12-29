{
  config,
  lib,
  pkgs,
  namespace,
  ...
}:
let
  inherit (lib)
    types
    mkIf
    mkForce
    mkEnableOption
    ;
  inherit (lib.${namespace}) mkOpt;

  cfg = config.${namespace}.hardware.audio;
in
{
  options.${namespace}.hardware.audio = with types; {
    enable = mkEnableOption "Audio";
    extra-packages = mkOpt (listOf package) [
      pkgs.easyeffects
    ] "Additional packages to install.";
  };

  config = mkIf cfg.enable {
    environment.systemPackages =
      with pkgs;
      [
        pulsemixer
        pavucontrol
        pipewire.jack
      ]
      ++ cfg.extra-packages;

    custom = {
      user.extraGroups = [ "audio" ];
    };

    security.rtkit.enable = true;

    # Disable audio power saving to prevent crackling
    boot.extraModprobeConfig = ''
      options snd_hda_intel power_save=0
    '';

    services.pipewire = {
      enable = true;
      alsa.enable = true;
      audio.enable = true;
      pulse.enable = true;
      wireplumber.enable = true;
      wireplumber.extraConfig = {
        "10-default-audio-device" = {
          "monitor.alsa.rules" = [
            {
              matches = [
                {
                  "media.class" = "Audio/Sink";
                  "node.description" = "~Ryzen HD Audio Controller.*";
                }
              ];
              actions = {
                update-props = {
                  "priority.driver" = 1500;
                  "priority.session" = 1500;
                };
              };
            }
          ];
        };
      };
    };

    services.pulseaudio.enable = mkForce false;
  };
}
