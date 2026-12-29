# CLAUDE.md

Guidance for Claude Code when working in this repository. See [AGENTS.md](AGENTS.md) for the full, canonical repository guide (keep this file in sync with it).

## Mandatory Rules

- Before changing Nix, Home Manager, or nix-darwin configuration, verify option and package names against current upstream docs or local evaluated options. This repo tracks `26.11`, so use `26.11` option/package references unless `flake.nix` says otherwise.
- Prefer official or primary sources: NixOS options/package search, Home Manager options, nix-darwin options, upstream module source, or the package's own repository/docs.
- Keep changes scoped. Do not refactor modules, rename hosts, or move package ownership unless explicitly requested.
- Never disable impermanence on NixOS.
- Preserve the `custom` namespace for all repo-defined modules and options.
- Main branch is `master`. Do not revert user changes unless explicitly asked.

## Repository Overview

Personal Snowfall Lib flake managing:

- NixOS hosts (`workstation`, `vm`) with Home Manager and impermanence
- Apple Silicon MacBook (`macbook`) with nix-darwin, Home Manager, and Homebrew-managed GUI apps
- Shared terminal, development, theme, and app modules under `custom.*`
- SOPS/age secrets under `secrets/` (configured in `.sops.yaml`, accessed via `config.sops.secrets.<name>`)

## Package Policy

- **Linux / NixOS**: use nixpkgs, flake inputs, overlays, or local packages; keep persistent app state declared through impermanence modules.
- **macOS / Darwin**: use nixpkgs/Home Manager for CLI tools and shell integrations; use nix-darwin-managed Homebrew (`modules/darwin/apps/*`, bootstrapped via `nix-homebrew`) for GUI apps and casks rather than nixpkgs `.app` bundles.
- `worktrunk` is intentionally split: Linux uses `pkgs.worktrunk` from nixpkgs, macOS uses the Homebrew formula.

## Common Commands

Use `just` recipes as the main entry points:

```sh
just switch          # Darwin: Home Manager then sudo darwin-rebuild; Linux: sudo nixos-rebuild
just hm-switch       # standalone Home Manager profile
just darwin-switch   # sudo darwin-rebuild for macbook
just nixos-switch    # sudo nixos-rebuild for workstation
```

Development shells, formatting, and custom packages:

```sh
nix develop .#nix    # nixfmt, nixd, sops
nix develop .#go
nix develop .#lua
nix fmt              # format Nix files via nixfmt-tree
nix run .#backup     # snapshot /persist before risky changes
```

See [AGENTS.md](AGENTS.md) for architecture layout, impermanence paths, Darwin notes, and hardware context.
