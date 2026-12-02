{
  config,
  lib,
  pkgs,
  isLinux,
  ...
}: let
  cfg = config.local.services.jellyfin;
in
  {
    options.local.services.jellyfin = {
      enable = lib.mkEnableOption "Jellyfin media server";

      openFirewall = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "Open Jellyfin ports in the firewall (not needed when behind nginx)";
      };

      vaapi = {
        enable = lib.mkEnableOption ''
          VA-API hardware transcoding. Jellyfin's transcoding settings are then
          managed here: its encoding.xml is rewritten on every start, and
          changes made in the dashboard are discarded
        '';

        device = lib.mkOption {
          type = lib.types.path;
          default = "/dev/dri/renderD128";
          description = "VA-API render node";
        };
      };
    };

    config.warnings =
      lib.optional (!isLinux && cfg.enable)
      "local.services.jellyfin is only supported on NixOS (Linux). This option has no effect on darwin.";
  }
  // lib.optionalAttrs isLinux {
    config = lib.mkIf cfg.enable {
      services.jellyfin =
        {
          enable = true;
          inherit (cfg) openFirewall;
        }
        // lib.optionalAttrs cfg.vaapi.enable {
          forceEncodingConfig = true;
          hardwareAcceleration = {
            enable = true;
            type = "vaapi";
            inherit (cfg.vaapi) device;
          };
          # Codecs the Radeon 780M (radeonsi) reports in `vainfo`.
          transcoding = {
            enableHardwareEncoding = true;
            hardwareDecodingCodecs = {
              h264 = true;
              hevc = true;
              hevc10bit = true;
              vp9 = true;
              av1 = true;
            };
            hardwareEncodingCodecs = {
              hevc = true;
              av1 = true;
            };
          };
        };

      users.users.jellyfin.extraGroups =
        ["video" "render"]
        ++ lib.optional config.local.services.mediaStorage.enable
        config.local.services.mediaStorage.group;

      environment.systemPackages = [pkgs.libva-utils];
    };
  }
