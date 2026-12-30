{
  config,
  lib,
  pkgs,
  namespace,
  ...
}:
let
  inherit (lib)
    mkEnableOption
    mkIf
    mkMerge
    mkOption
    types
    ;
  inherit (lib.${namespace}) capitalize;

  cfg = config.${namespace}.theme.catppuccin;
  palette = (import ./colors.nix).colors;
  fzfColors = {
    "bg+" = palette.surface0.hex;
    bg = palette.base.hex;
    spinner = palette.rosewater.hex;
    hl = palette.blue.hex;
    fg = palette.text.hex;
    header = palette.blue.hex;
    info = palette.blue.hex;
    pointer = palette.blue.hex;
    marker = palette.blue.hex;
    "fg+" = palette.text.hex;
    prompt = palette.blue.hex;
    "hl+" = palette.blue.hex;
  };

  catppuccinAccents = [
    "rosewater"
    "flamingo"
    "pink"
    "mauve"
    "red"
    "maroon"
    "peach"
    "yellow"
    "green"
    "teal"
    "sky"
    "sapphire"
    "blue"
    "lavender"
  ];

  catppuccinFlavors = [
    "latte"
    "frappe"
    "macchiato"
    "mocha"
  ];
in
{
  options.${namespace}.theme.catppuccin = {
    enable = mkEnableOption "Enable catppuccin theme for applications.";

    accent = mkOption {
      type = types.enum catppuccinAccents;
      default = "blue";
      description = ''
        An optional theme accent.
      '';
    };

    flavor = mkOption {
      type = types.enum catppuccinFlavors;
      default = "macchiato";
      description = ''
        An optional theme flavor.
      '';
    };

    package = mkOption {
      type = types.package;
      default = pkgs.catppuccin.override {
        inherit (cfg) accent;
        variant = cfg.flavor;
      };
    };
  };

  config = mkMerge [
    {
      catppuccin = {
        # NOTE: Need some customization and merging of configuration files so cant just enable all
        enable = cfg.enable;
        autoEnable = false;
      };
    }

    (mkIf cfg.enable {
      ${namespace} = {
        theme = {
          gtk = mkIf pkgs.stdenv.hostPlatform.isLinux {
            cursor = {
              name = "catppuccin-${cfg.flavor}-${cfg.accent}-cursors";
              package = pkgs.catppuccin-cursors."${cfg.flavor}${capitalize cfg.accent}";
              size = 32;
            };

            icon = {
              name = "Papirus-Dark";
              package = pkgs.catppuccin-papirus-folders.override {
                inherit (cfg) accent flavor;
              };
            };

            theme = {
              name = "catppuccin-${cfg.flavor}-${cfg.accent}-standard";
              package = pkgs.catppuccin-gtk.override {
                accents = [ cfg.accent ];
                variant = cfg.flavor;
              };
            };
          };

          qt = mkIf pkgs.stdenv.hostPlatform.isLinux {
            theme = {
              name = "catppuccin-${cfg.flavor}-${cfg.accent}";
              package = pkgs.catppuccin-kvantum.override {
                inherit (cfg) accent;
                variant = cfg.flavor;
              };
            };

            settings = {
              Appearance = {
                color_scheme_path = "${pkgs.catppuccin}/qt5ct/Catppuccin-${capitalize cfg.flavor}.conf";
              };
            };
          };
        };
      };

      catppuccin = {
        inherit (cfg) flavor accent;

        bat.enable = true;
        bottom.enable = true;
        btop.enable = true;
        delta.enable = true;
        foot.enable = true;
        gh-dash.enable = true;
        gitui.enable = true;
        glamour.enable = true;
        k9s.enable = true;
        sway.enable = true;
        waybar.enable = true;
        zellij.enable = true;
      };

      programs.fzf.colors = fzfColors;

      # Upstream catppuccin/lazygit still places `authorColors` under `gui`
      # instead of `gui.theme`, causing lazygit >= 0.66 to attempt an in-place
      # migration against a read-only /nix/store path via LG_CONFIG_FILE.
      programs.lazygit.settings.gui.theme = {
        activeBorderColor = [
          palette.${cfg.accent}.hex
          "bold"
        ];
        inactiveBorderColor = [ palette.subtext0.hex ];
        searchingActiveBorderColor = [ palette.yellow.hex ];
        optionsTextColor = [ palette.blue.hex ];
        selectedLineBgColor = [ palette.surface0.hex ];
        inactiveViewSelectedLineBgColor = [ palette.overlay0.hex ];
        cherryPickedCommitFgColor = [ palette.${cfg.accent}.hex ];
        cherryPickedCommitBgColor = [ palette.surface1.hex ];
        markedBaseCommitFgColor = [ palette.blue.hex ];
        markedBaseCommitBgColor = [ palette.yellow.hex ];
        unstagedChangesColor = [ palette.red.hex ];
        defaultFgColor = [ palette.text.hex ];
        authorColors."*" = palette.lavender.hex;
      };

      # Clear any inherited read-only LG_CONFIG_FILE in existing sessions.
      programs.bash.initExtra = ''
        case "''${LG_CONFIG_FILE-}" in
          *-catppuccin-lazygit-*) unset LG_CONFIG_FILE ;;
        esac
      '';

      wayland.windowManager.sway = {
        config.colors = {
          background = "$base";

          focused = {
            childBorder = "$lavender";
            background = "$base";
            text = "$text";
            indicator = "$rosewater";
            border = "$lavender";
          };

          focusedInactive = {
            childBorder = "$overlay0";
            background = "$base";
            text = "$text";
            indicator = "$rosewater";
            border = "$overlay0";
          };

          unfocused = {
            childBorder = "$overlay0";
            background = "$base";
            text = "$text";
            indicator = "$rosewater";
            border = "$overlay0";
          };

          urgent = {
            childBorder = "$peach";
            background = "$base";
            text = "$peach";
            indicator = "$overlay0";
            border = "$peach";
          };

          placeholder = {
            childBorder = "$overlay0";
            background = "$base";
            text = "$text";
            indicator = "$overlay0";
            border = "$overlay0";
          };
        };
      };
    })
  ];
}
