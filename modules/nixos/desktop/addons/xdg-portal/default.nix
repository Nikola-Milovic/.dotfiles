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
    mkOption
    types
    mkIf
    ;
  cfg = config.${namespace}.desktop.addons.xdg-portal;
in
{
  options.${namespace}.desktop.addons.xdg-portal = with types; {
    enable = mkEnableOption "xdg portal";
    screencastOutput = mkOption {
      type = nullOr str;
      default = null;
      example = "DP-2";
      description = ''
        Output that xdg-desktop-portal-wlr screencasts without prompting
        (chooser_type=none). null keeps the interactive slurp chooser, which
        is drawn on the physical screen and therefore unusable for unattended
        remote access (RustDesk).
      '';
    };
  };

  config = mkIf cfg.enable {
    # These patches are tracked in docs/pins-and-patches.md.
    nixpkgs.overlays = [
      (final: prev: {
        xdg-desktop-portal-wlr = prev.xdg-desktop-portal-wlr.overrideAttrs (oldAttrs: {
          patches = (oldAttrs.patches or [ ]) ++ [
            (prev.fetchpatch {
              # TODO: Remove this override after nixpkgs packages an
              # xdg-desktop-portal-wlr release containing c613a8bc7cfb
              # (and preferably the follow-up to 0.8.3, which upstream warns
              # can occasionally stall screen recording).
              #
              # Why this is here:
              # - nixpkgs b3fe958 packages xdg-desktop-portal-wlr 0.8.2.
              # - With PipeWire 1.6.6, both the portal and OBS video nodes
              #   reached "running", but had QUANT=0 and RATE=0 because
              #   neither node drove the graph.
              # - Consequently, the portal received no process callback,
              #   never requested a frame from Sway, and OBS recorded a
              #   one-color black frame. GPU selection, DMA-BUF modifiers,
              #   SHM fallback, and the legacy screencopy protocol were all
              #   tested and ruled out.
              # - This upstream patch marks the portal stream as a PipeWire
              #   driver, requests the first frame when streaming starts,
              #   and triggers processing after each ext-image-copy frame.
              #
              # Before removing it, verify the packaged source contains this
              # commit, rebuild, and make a short OBS recording. A working
              # frame should contain real image data rather than solid black.
              url = "https://github.com/emersion/xdg-desktop-portal-wlr/commit/c613a8bc7cfbcf5615b59906e247b30b190c8662.patch";
              hash = "sha256-JgxCK6ItToU7UXoLP84JFtsXQDjDErz6Ri4VNpxtMOM=";
            })
            # TODO: Remove once nixpkgs packages an xdg-desktop-portal-wlr
            # release that contains upstream PR #380 ("screencast/ext_image_copy:
            # destroy stale frame before creating a new one"), or an equivalent
            # guard in ext_register_frame_cb.
            #
            # Why this is here:
            # - RustDesk opens the portal stream twice in quick succession
            #   (a resolution probe, then the real capturer) and again on every
            #   "switch to refresh". Each reconnect makes xdpw request a new
            #   ext-image-copy frame while the previous one is still pending.
            # - wlroots 0.20 answers that with a duplicate_frame protocol
            #   error, xdpw exits, its PipeWire node disappears, and
            #   WirePlumber relinks RustDesk to the default video source: the
            #   webcam. That is the "camera instead of DP-2" symptom.
            # - The patch destroys the stale frame first. It is the PR #380
            #   change rebased onto 0.8.2 + c613a8bc (see the patch header).
            ./ext-image-copy-destroy-stale-frame.patch
            (prev.fetchurl {
              # TODO: Remove when the packaged portal includes the 0.8.4
              # buffer-starvation fix. This is upstream's stable backport of
              # d24d6a1b7263: retry graph processing when buffers run out,
              # instead of leaving RustDesk's image frozen until reconnect.
              url = "https://github.com/emersion/xdg-desktop-portal-wlr/commit/8309000572212af2cd2705955d04c79db475a29a.patch";
              hash = "sha256-4NqPyLMKt/71/BlgEi1kr+6vE31lHOZ4ON7zrymwJbE=";
            })
          ];
        });
      })
    ];

    xdg = {
      portal = {
        enable = true;
        wlr = {
          enable = true;
          # NixOS starts xdg-desktop-portal-wlr with --config pointing at the
          # ini generated from these settings, and xdpw then ignores every
          # other config location, so this is the only place that works.
          settings = mkIf (cfg.screencastOutput != null) {
            screencast = {
              chooser_type = "none";
              output_name = cfg.screencastOutput;
            };
          };
        };
        config = {
          common = {
            default = [ "gtk" ];
            "org.freedesktop.impl.portal.Secret" = [ "gnome-keyring" ];
          };
        };
        # wlr.enable already adds xdg-desktop-portal-wlr. Listing it here as
        # well creates duplicate systemd user-unit links when it is overlaid.
        extraPortals = with pkgs; [
          xdg-desktop-portal-gtk
        ];

        # https://github.com/NixOS/nixpkgs/pull/179204
        # gtkUsePortal = true;
      };
    };
  };
}
