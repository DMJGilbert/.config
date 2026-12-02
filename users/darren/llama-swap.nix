{lib, ...}: {
  options.local.llama-swap.port = lib.mkOption {
    type = lib.types.port;
    default = 8080;
    description = ''
      Loopback port of the llama-swap server that claude-local and opencode
      talk to. Set from `local.features.llama-swap.port` when
      home-manager runs inside nix-darwin; the default serves standalone use.
    '';
  };
}
