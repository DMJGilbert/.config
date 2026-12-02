{
  config,
  lib,
  isLinux,
  ...
}: let
  cfg = config.local.services.seerr;
in
  {
    options.local.services.seerr = {
      enable = lib.mkEnableOption "Seerr media request management";

      port = lib.mkOption {
        type = lib.types.port;
        default = 5055;
        description = "Port for the Seerr web interface";
      };
    };

    config.warnings =
      lib.optional (!isLinux && cfg.enable)
      "local.services.seerr is only supported on NixOS (Linux). This option has no effect on darwin.";
  }
  // lib.optionalAttrs isLinux {
    config = lib.mkIf cfg.enable {
      services.seerr = {
        enable = true;
        openFirewall = false;
        inherit (cfg) port;
      };
    };
  }
