---
description: Register of version pins, overlays, and source patches that exist only to work around upstream bugs, with the condition for removing each one.
updated_at: 2026-12-30
---

# Pins and patches

Every entry here is a deviation from plain nixpkgs that should disappear once
upstream catches up. When you touch one of these files, check whether its
removal condition is met. Keep this list in sync with the `TODO` comments at
the locations named below.

## Homebrew updates with immutable taps

`modules/darwin/system/homebrew/default.nix` makes explicit `brew update`
skip Git operations when taps are immutable. Homebrew otherwise tries to
create `.git` inside the read-only `homebrew-core` snapshot even with
`HOMEBREW_NO_AUTO_UPDATE=1`.

Run `just brew-update` to refresh the nix-homebrew, core and cask pins.
Review `git diff -- flake.lock` before applying them with `just darwin-switch`.
This leaves automatic package upgrades disabled.

Remove the patch once upstream skips Git initialization for immutable taps.
Verify that `brew update` succeeds without creating `.git` in the core tap
and that `brew info worktrunk` still reads the pinned formula.

## RustDesk: pipewire in buildInputs

- Where: `overlays/rustdesk/default.nix`.
- Why: the nixpkgs (Sciter) `rustdesk` derivation lists `gstreamer` and
  `gst-plugins-base` in `buildInputs`, but not `pipewire`, so the wrapper's
  `GST_PLUGIN_SYSTEM_PATH_1_0` lacks `pipewiresrc` and Wayland capture fails
  with "Failed to create element from factory name".
- Remove when: nixpkgs' `rustdesk` derivation has `pipewire` in `buildInputs`
  (checked 2026-12-29 on `nixos-26.11` RustDesk 1.5.0: it still does not).
- Verify after removal: `rustdesk --server` log must not contain "Failed to
  create element from factory name" and a remote session must show DP-2.
