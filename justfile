set shell := ["bash", "-eu", "-o", "pipefail", "-c"]

home := "nikola"
darwin_host := "macbook"
nixos_host := "workstation"

hm := "github:nix-community/home-manager/release-26.11"
darwin_rebuild := "github:nix-darwin/nix-darwin/nix-darwin-26.11#darwin-rebuild"

default:
    @printf '%s\n' 'switch' 'hm-switch' 'darwin-switch' 'brew-update' 'nixos-switch'

switch:
    case "$(uname -s)" in \
      Darwin) \
        "{{just_executable()}}" --justfile "{{justfile()}}" hm-switch; \
        "{{just_executable()}}" --justfile "{{justfile()}}" darwin-switch; \
        ;; \
      Linux) \
        "{{just_executable()}}" --justfile "{{justfile()}}" nixos-switch; \
        ;; \
      *) \
        echo "Unsupported system: $(uname -s)" >&2; \
        exit 1; \
        ;; \
    esac

hm-switch home=home:
    if command -v home-manager >/dev/null 2>&1; then \
      home-manager switch --flake .#{{home}}; \
    else \
      nix run {{hm}} -- switch --flake .#{{home}}; \
    fi

darwin-switch host=darwin_host:
    if darwin_rebuild_bin="$(command -v darwin-rebuild 2>/dev/null)"; then \
      sudo "$darwin_rebuild_bin" switch --flake .#{{host}}; \
    else \
      sudo nix run {{darwin_rebuild}} -- switch --flake .#{{host}}; \
    fi

# Refresh Homebrew and the official tap pins for review before darwin-switch.
brew-update:
    nix flake update nix-homebrew homebrew-core homebrew-cask

nixos-switch host=nixos_host:
    sudo nixos-rebuild switch --flake .#{{host}}
