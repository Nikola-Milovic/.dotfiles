{
  mkShell,
  pkgs,
  ...
}:
mkShell {
  packages = with pkgs; [
    nixfmt
    nixd
    sops
  ];

  shellHook = ''
    echo "Nix dev environment"
  '';
}
