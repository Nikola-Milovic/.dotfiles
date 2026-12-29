{ ... }:
final: prev:
# Tracked in docs/pins-and-patches.md (pipewire override).
{
  # nixpkgs' (Sciter) rustdesk lists gstreamer + gst-plugins-base but not
  # pipewire, so the wrapper's GST_PLUGIN_SYSTEM_PATH_1_0 has no `pipewiresrc`
  # and Wayland capture dies with "Failed to create element from factory name".
  # rustdesk-flutter in the same tree has pipewire in buildInputs; mirror that.
  #
  # TODO: Remove the override when nixpkgs' rustdesk (Sciter) derivation lists
  # pipewire in buildInputs (check pkgs/by-name/ru/rustdesk/package.nix on the
  # channel in use). Checked 2026-12-29: nixos-26.11 rustdesk 1.5.0 still
  # does not.
  rustdesk = prev.rustdesk.overrideAttrs (old: {
    buildInputs = (old.buildInputs or [ ]) ++ [ prev.pipewire ];
  });
}
