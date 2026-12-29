{
  mkShell,
  pkgs,
  ...
}:
mkShell {
  packages = with pkgs; [
    go
    gopls
    golangci-lint-langserver
    golangci-lint
    gofumpt
    gotools
    gomodifytags
  ];
}
