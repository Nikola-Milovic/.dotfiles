{ channels, ... }:
final: prev:
# Tracked in docs/pins-and-patches.md (channel pin + pipewire override).
let
  # Pinned separately from `unstable`: the package depends on the unfree
  # libsciter, so it must come through a snowfall channel (allowUnfree) and not
  # a bare `inputs.*.legacyPackages` reference.
  rdPkgs = channels.nixpkgs-rustdesk;
in
{
  # nixpkgs' (Sciter) rustdesk lists gstreamer + gst-plugins-base but not
  # pipewire, so the wrapper's GST_PLUGIN_SYSTEM_PATH_1_0 has no `pipewiresrc`
  # and Wayland capture dies with "Failed to create element from factory name".
  # rustdesk-flutter in the same tree has pipewire in buildInputs; mirror that.
  # Use the channel's own pipewire so the plugin matches that channel's gstreamer.
  #
  # TODO: Remove the override when nixpkgs' rustdesk (Sciter) derivation lists
  # pipewire in buildInputs (check pkgs/by-name/ru/rustdesk/package.nix on the
  # channel in use). Checked 2026-09-04: nixpkgs master rustdesk 1.4.9 still
  # does not.
  rustdesk = rdPkgs.rustdesk.overrideAttrs (old: {
    buildInputs = (old.buildInputs or [ ]) ++ [ rdPkgs.pipewire ];
  });
}
