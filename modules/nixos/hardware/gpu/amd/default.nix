{
  config,
  lib,
  pkgs,
  namespace,
  ...
}:
let
  inherit (lib) mkEnableOption mkIf;

  cfg = config.${namespace}.hardware.gpu.amd;
in
{
  options.${namespace}.hardware.gpu.amd = {
    enable = mkEnableOption "support for amdgpu";
    enableRocmSupport = mkEnableOption "support for rocm";
    enableNvtop = mkEnableOption "install nvtop for amd";
  };

  config = mkIf cfg.enable {
    environment.systemPackages =
      with pkgs;
      [
        clinfo
        lact
        amdgpu_top
      ]
      ++ lib.optionals cfg.enableNvtop [
        nvtopPackages.amd
      ];

    # Enables amdgpu in stage 1 and OpenCL via ROCm (RADV is the default Vulkan driver).
    hardware = {
      amdgpu = {
        initrd.enable = true;
        opencl.enable = true;
      };

      graphics.extraPackages = with pkgs; [
        vulkan-validation-layers
        vulkan-extension-layer
      ];
    };

    nixpkgs.config.rocmSupport = cfg.enableRocmSupport;
  };
}
