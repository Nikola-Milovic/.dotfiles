{ channels, ... }:
final: prev: {
  inherit (channels.unstable)
    ollama
    ollama-cpu
    ollama-cuda
    ollama-rocm
    ollama-vulkan
    tailscale
    ;
}
