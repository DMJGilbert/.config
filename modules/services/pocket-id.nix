{
  config,
  lib,
  isLinux,
  ...
}: let
  cfg = config.local.services.pocketId;
in
  {
    options.local.services.pocketId = {
      enable = lib.mkEnableOption "Pocket ID passkey OIDC provider";

      port = lib.mkOption {
        type = lib.types.port;
        default = 1411;
        description = "Port Pocket ID listens on, behind nginx";
      };

      url = lib.mkOption {
        type = lib.types.str;
        example = "https://auth.example.com";
        description = "Public URL users and OIDC clients reach Pocket ID at";
      };

      encryptionKeyFile = lib.mkOption {
        type = lib.types.path;
        description = ''
          File holding the key Pocket ID encrypts its stored secrets with
          (`openssl rand -base64 32`). Losing it makes those secrets
          unreadable, so it is kept outside the data directory.
        '';
      };
    };

    config.warnings =
      lib.optional (!isLinux && cfg.enable)
      "local.services.pocketId is only supported on NixOS (Linux). This option has no effect on darwin.";
  }
  // lib.optionalAttrs isLinux {
    config = lib.mkIf cfg.enable {
      services.pocket-id = {
        enable = true;
        settings = {
          APP_URL = cfg.url;
          PORT = cfg.port;
          TRUST_PROXY = true;
          ANALYTICS_DISABLED = true;
        };
        credentials.ENCRYPTION_KEY = cfg.encryptionKeyFile;
      };
    };
  }
