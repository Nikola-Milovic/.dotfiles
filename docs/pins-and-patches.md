---
description: Register of version pins, overlays, and source patches that exist only to work around upstream bugs, with the condition for removing each one.
updated_at: 2026-09-05
---

# Pins and patches

Every entry here is a deviation from plain nixpkgs that should disappear once
upstream catches up. When you touch one of these files, check whether its
removal condition is met. Keep this list in sync with the `TODO` comments at
the locations named below.

## xdg-desktop-portal-wlr: stream drives the PipeWire graph (c613a8bc)

- Where: `modules/nixos/desktop/addons/xdg-portal/default.nix` (overlay,
  `fetchpatch` of upstream commit c613a8bc7cfb).
- Why: nixpkgs packages xdg-desktop-portal-wlr 0.8.2. With PipeWire 1.6 the
  portal stream never received a process callback, so OBS and other portal
  clients recorded solid black frames.
- Remove when: nixpkgs ships an xdg-desktop-portal-wlr release whose source
  contains commit c613a8bc7cfb (upstream master is already 0.9.0-dev with it).
- Verify after removal: record a few seconds in OBS via the portal and check
  the frames contain the desktop, not black.

## xdg-desktop-portal-wlr: destroy stale ext-image-copy frame (PR #380)

- Where: `modules/nixos/desktop/addons/xdg-portal/default.nix` (overlay) and
  `modules/nixos/desktop/addons/xdg-portal/ext-image-copy-destroy-stale-frame.patch`.
- Why: with sway 1.12 / wlroots 0.20 the portal uses the ext-image-copy-capture
  backend. When a PipeWire consumer disconnects and another one connects a few
  milliseconds later (RustDesk does this: a resolution probe followed by the
  real capturer, and again on every "switch to refresh"), the portal creates a
  new capture frame while the previous one is still pending. wlroots answers
  with a `duplicate_frame` protocol error, the portal exits, its PipeWire node
  vanishes, and WirePlumber relinks the consumer to the default video source,
  which is the webcam.
- Upstream: https://github.com/emersion/xdg-desktop-portal-wlr/pull/380
  (opened 2026-04-12, unmerged as of 2026-09-04). The patch file is that change
  rebased onto 0.8.2 + c613a8bc.
- Remove when: nixpkgs ships a release containing PR #380 or an equivalent
  guard in `ext_register_frame_cb`, or RustDesk stops reopening the stream.
- Verify after removal: connect with RustDesk, confirm the picture is DP-2 and
  not the webcam, and check `journalctl --user -u xdg-desktop-portal-wlr` shows
  no exit during the connection.

## xdg-desktop-portal-wlr: recover from PipeWire buffer starvation

- Where: `modules/nixos/desktop/addons/xdg-portal/default.nix` (overlay).
- Why: capture can freeze when the portal runs out of PipeWire buffers;
  restarting capture by changing RustDesk codecs briefly restores the image.
  This is a suspected cause of the remaining freeze, pending a remote test.
- Upstream: stable backport [830900057221](https://github.com/emersion/xdg-desktop-portal-wlr/commit/8309000572212af2cd2705955d04c79db475a29a)
  of d24d6a1b7263, included in 0.8.4. It retries graph processing at the
  negotiated frame rate until a buffer becomes available.
- Remove when: the packaged portal includes this fix (0.8.4 or later).
- Verify after removal: keep a RustDesk connection active with screen changes
  for several minutes, then switch codecs and reconnect; video must keep updating.

## RustDesk: separate nixpkgs channel plus pipewire in buildInputs

- Where: `flake.nix` input `nixpkgs-rustdesk` and `overlays/rustdesk/default.nix`.
- Why: the `unstable` input was stale and nixos-26.05 ships RustDesk 1.4.7; a
  pinned newer nixpkgs commit provides 1.4.9. Separately, the nixpkgs (Sciter)
  `rustdesk` derivation does not list `pipewire` in `buildInputs`, so the
  wrapper's `GST_PLUGIN_SYSTEM_PATH_1_0` lacks `pipewiresrc` and Wayland
  capture fails with "Failed to create element from factory name".
- Remove the channel when: the regular `unstable` input (or the stable channel
  in use) packages RustDesk >= 1.4.9. Then point the overlay at that channel
  or drop it.
- Remove the pipewire override when: nixpkgs' `rustdesk` derivation has
  `pipewire` in `buildInputs` (checked 2026-09-04 on nixpkgs master: it does
  not).
- Verify after removal: `rustdesk --server` log must not contain "Failed to
  create element from factory name" and a remote session must show DP-2.

## Linux 6.19 kernel pin

- Where: `systems/x86_64-linux/workstation/default.nix`
  (`boot.kernelPackages` from the `nixpkgs-kernel-619` input).
- Why: Linux 7.0.x reaches systemd poweroff but leaves the machine physically
  powered on; 6.19.10 powers off cleanly.
- Remove when: a 7.x kernel powers the workstation off correctly.
- Verify after removal: `systemctl poweroff` turns the machine off.
