{
  options,
  pkgs,
  inputs,
  system,
  config,
  namespace,
  lib,
  ...
}:
with lib;
with lib.${namespace};
let
  cfg = config.${namespace}.programs.terminal.common;
  zellijPkgs = inputs.nixpkgs-zellij.legacyPackages.${system};
  zellijWithQuitHint = import ./zellij/package.nix { inherit zellijPkgs; };
in
{
  options.${namespace}.programs.terminal.common = with types; {
    enable = mkBoolOpt false "Enable common terminal cli's";

    zellijWebServer = {
      enable = mkBoolOpt false "Run the Zellij web server as an always-on user service";
      port = mkOpt port 8082 "Local port used by the Zellij web server";
    };
  };

  config = mkIf cfg.enable {
    home.packages =
      (with pkgs; [
        file
        which
        tree
        bottom
        hyperfine
        tokei
        just
        eza
        procs

        # disk size analyzers, I prefer ncdu
        # dust
        # dua
        ncdu

        sqlite
        rsync

        zip
        libarchive

        dig
        inetutils
        lsof

        custom.codex-resets
        custom.herdr

        inputs.desloppify.packages.${system}.default
      ])
      ++ [
        # Aliases do not apply in scripts; keep `unzip` on PATH as bsdunzip.
        (pkgs.runCommand "unzip" { } ''
          mkdir -p $out/bin
          ln -s ${lib.getExe' pkgs.libarchive "bsdunzip"} $out/bin/unzip
        '')
      ]
      ++ optionals pkgs.stdenv.isLinux [
        inputs.worktrunk.packages.${system}.worktrunk
      ];

    # TODO: add superfile instead of yazi
    #https://superfile.netlify.app/list/theme-list/

    # https://github.com/nix-community/nix-index-database
    programs.nix-index.enable = false;

    ${namespace}.impermanence = mkIf pkgs.stdenv.isLinux {
      files = [ ".config/pet/snippet.toml" ];
      directories = [
        ".cache/tealdeer"
        ".local/share/atuin"
        # Herdr server socket plus restorable workspace/tab/pane layout.
        ".config/herdr"
        ".local/share/zellij"
        ".local/share/zoxide"
      ];
    };

    systemd.user.services.zellij-web = mkIf (pkgs.stdenv.isLinux && cfg.zellijWebServer.enable) {
      Unit = {
        Description = "Zellij web server";
        Documentation = "https://zellij.dev/documentation/web-client.html";
        RequiresMountsFor = [ "${config.home.homeDirectory}/.local/share/zellij" ];
      };

      Service = {
        Type = "simple";
        ExecStart = "${lib.getExe config.programs.zellij.package} web --start --ip 127.0.0.1 --port ${toString cfg.zellijWebServer.port}";
        Restart = "always";
        RestartSec = 3;
        UMask = "0077";
      };

      Install.WantedBy = [ "default.target" ];
    };

    home.shellAliases = {
      # sed="sd" -- can't do this because sd is not compatible with sed's commands that Unix by default uses
      # unzip="bsdtar" -- bsdtar is tar(1), not unzip(1). bsdunzip is the Info-ZIP-compatible CLI.
      unzip = "bsdunzip";
      htop = "btm";
      ps = "procs";
      time = "hyperfine";
      cloc = "tokei";
      cd = "z";
      c = "clear";
      cat = "bat";
      ls = "eza";
      # find = "fd";
      # grep = "rg";
      top = "btm";

      diskusage = "ncdu /";

      # tmux = "zellij";
      zj = "zellij";
    };

    # worktrunk (wt) shell integration & completions
    programs.bash.initExtra = ''
      if command -v wt >/dev/null 2>&1; then
        eval "$(command wt config shell init bash)"
      fi

      # CODEX_LB_API_KEY for the codex-lb model provider. Codex has no dotenv
      # support, so env_key needs a real exported variable. The file is kept
      # out of the Nix store because the store is world-readable.
      if [ -r "$HOME/.codex/env" ]; then
        . "$HOME/.codex/env"
      fi
    '';

    programs = {
      fd = enabled;
      bat = enabled;
      ripgrep = enabled;
      fzf = enabled;
      jq = enabled;

      tmux = {
        enable = true;
        shell = "${pkgs.bash}/bin/bash";
      };

      # maybe add pet snippets to a gist
      pet = {
        enable = true;
      };

      tealdeer = {
        enable = true;
        settings.update = {
          auto_update = true;
        };
      };

      # 0.45.1 via a dedicated pin. openai/codex#33037 (Codex freeze on focus gain)
      # is fixed in Codex >= the 2026-07-27 release. Still open upstream:
      # zellij-org/zellij#5365 (Codex input can stop after detach/reattach; PR #5375).
      zellij = {
        enable = true;
        package = zellijWithQuitHint;
      };
      zoxide = {
        enable = true;
        enableBashIntegration = true;
      };

      yazi = {
        enable = true;
        enableBashIntegration = true;
        shellWrapperName = "yy";
        settings = {
          manager = {
            sort_by = "extension";
            show_hidden = true;
            show_symlink = true;
          };
        };
      };

      atuin = {
        enable = true;
        enableBashIntegration = true;
        flags = [ "--disable-up-arrow" ];
      };
    };

    xdg.configFile."zellij" = {
      source = config.lib.file.mkOutOfStoreSymlink (./zellij);
      recursive = true;
    };

    # Read-only store file: Herdr's settings UI cannot persist changes; edit here.
    xdg.configFile."herdr/config.toml".source = ./herdr/config.toml;
  };
}
