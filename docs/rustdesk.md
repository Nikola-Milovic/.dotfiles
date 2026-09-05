# RustDesk

The private production ID/relay server is `rustdesk-prod.tail469983.ts.net`.
Tailscale must be connected on both computers. The server runs in the infra
repository's `platform/rustdesk` component with retained, encrypted storage.

## Client setup

On the MacBook, apply the configuration with `just switch`, open RustDesk,
and run `rustdesk-configure`. Homebrew owns the macOS app; Home Manager
provides the setup command. It uses RustDesk 1.4.9's supported `--option`
interface and requests sudo to update the active user's network settings.

The workstation was configured live on 2026-09-05 and successfully registered
with the private server. Its settings persist in `.config/rustdesk`. After
a rebuild, `rustdesk-configure` can reapply them if needed.

Manual network settings on either client:

- ID server: `rustdesk-prod.tail469983.ts.net`
- Relay server: `rustdesk-prod.tail469983.ts.net:21117`
- Key: `9DFUNlWkOhsqaKw4iptm97LLCUsjpEV33S22j2BMIwo=` (public) <!-- gitleaks:allow -->
- API server: empty

Connect from the MacBook to the workstation's RustDesk ID. Force relay for
one session to verify the new relay, then restore automatic selection for
direct peer connections when available.

The Sway capture patches and their removal conditions are documented in
[Pins and patches](pins-and-patches.md). The buffer-starvation fix was
activated through a temporary user-service override; `just nixos-switch`
makes the repository configuration survive reboot.
