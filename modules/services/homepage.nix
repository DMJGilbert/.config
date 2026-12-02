{
  config,
  lib,
  isLinux,
  ...
}: let
  cfg = config.local.services.homepage;
in
  {
    options.local.services.homepage = {
      enable = lib.mkEnableOption "Homepage dashboard";

      listenPort = lib.mkOption {
        type = lib.types.port;
        default = 8082;
        description = "Port for Homepage to bind to";
      };

      allowedHost = lib.mkOption {
        type = lib.types.str;
        default = "homepage.gilberts.one";
        description = "External hostname for Homepage (used in allowedHosts)";
      };

      secretsFile = lib.mkOption {
        type = lib.types.nullOr lib.types.path;
        default = null;
        description = "Path to an env file with HOMEPAGE_VAR_* values (e.g. a sops template). Systemd reads this before starting the service.";
      };
    };

    config.warnings =
      lib.optional (!isLinux && cfg.enable)
      "local.services.homepage is only supported on NixOS (Linux). This option has no effect on darwin.";
  }
  // lib.optionalAttrs isLinux {
    config = lib.mkIf cfg.enable {
      systemd.services.homepage-dashboard.serviceConfig = lib.mkIf (cfg.secretsFile != null) {
        EnvironmentFile = cfg.secretsFile;
      };

      services.homepage-dashboard = {
        enable = true;
        openFirewall = false;
        inherit (cfg) listenPort;
        allowedHosts = "${cfg.allowedHost},localhost:${toString cfg.listenPort},127.0.0.1:${toString cfg.listenPort}";

        settings = {
          title = "Gilbert's Homelab";
          theme = "dark";
          color = "slate";
          headerStyle = "clean";
          layout = {
            Media = {icon = "mdi-television-play";};
            Downloads = {icon = "mdi-download";};
            Network = {icon = "mdi-network";};
            System = {icon = "mdi-server";};
          };
        };

        widgets = [
          {
            resources = {
              cpu = true;
              memory = true;
              disk = "/";
              uptime = true;
              cputemp = true;
              network = true;
            };
          }
          {
            search = {
              provider = "google";
              target = "_blank";
            };
          }
        ];

        services = [
          {
            Media = [
              {
                Jellyfin = {
                  href = "https://jellyfin.gilberts.one";
                  description = "Media Server";
                  icon = "jellyfin.svg";
                  widget = {
                    type = "jellyfin";
                    url = "http://127.0.0.1:8096";
                    key = "{{HOMEPAGE_VAR_JELLYFIN_API_KEY}}";
                    # Jellyfin 10.12+ dropped the /emby routes and api_key
                    # query auth that version 1 uses.
                    version = 2;
                    enableBlocks = true;
                    enableNowPlaying = true;
                  };
                };
              }
              {
                Seerr = {
                  href = "https://jellyseerr.gilberts.one";
                  description = "Media Requests";
                  icon = "seerr.svg";
                  widget = {
                    type = "seerr";
                    url = "http://127.0.0.1:5055";
                    key = "{{HOMEPAGE_VAR_JELLYSEERR_API_KEY}}";
                  };
                };
              }
              {
                Dispatcharr = {
                  href = "https://dispatcharr.gilberts.one";
                  description = "IPTV Stream Proxy";
                  icon = "dispatcharr.svg";
                  siteMonitor = "http://127.0.0.1:9191";
                };
              }
            ];
          }
          {
            Downloads = [
              {
                iPlayarr = {
                  href = "https://iplayarr.gilberts.one";
                  description = "BBC iPlayer Bridge";
                  icon = "sh-iplayarr.svg";
                  siteMonitor = "http://127.0.0.1:4404/ping";
                };
              }
              {
                Pinchflat = {
                  href = "https://pinchflat.gilberts.one";
                  description = "YouTube Archiver";
                  icon = "pinchflat.png";
                  siteMonitor = "http://127.0.0.1:8945";
                };
              }
              {
                Sonarr = {
                  href = "https://sonarr.gilberts.one";
                  description = "TV Series";
                  icon = "sonarr.svg";
                  widget = {
                    type = "sonarr";
                    url = "http://127.0.0.1:8989";
                    key = "{{HOMEPAGE_VAR_SONARR_API_KEY}}";
                  };
                };
              }
              {
                Radarr = {
                  href = "https://radarr.gilberts.one";
                  description = "Movies";
                  icon = "radarr.svg";
                  widget = {
                    type = "radarr";
                    url = "http://127.0.0.1:7878";
                    key = "{{HOMEPAGE_VAR_RADARR_API_KEY}}";
                  };
                };
              }
              {
                Prowlarr = {
                  href = "https://prowlarr.gilberts.one";
                  description = "Indexer Manager";
                  icon = "prowlarr.svg";
                  widget = {
                    type = "prowlarr";
                    url = "http://127.0.0.1:9696";
                    key = "{{HOMEPAGE_VAR_PROWLARR_API_KEY}}";
                  };
                };
              }
              {
                qBittorrent = {
                  href = "https://qbittorrent.gilberts.one";
                  description = "Torrent Client (VPN)";
                  icon = "qbittorrent.svg";
                  widget = {
                    type = "qbittorrent";
                    url = "http://10.200.200.2:8081";
                    username = "{{HOMEPAGE_VAR_QBITTORRENT_USERNAME}}";
                    password = "{{HOMEPAGE_VAR_QBITTORRENT_PASSWORD}}";
                  };
                };
              }
            ];
          }
          {
            Network = [
              {
                "Technitium DNS" = {
                  href = "https://dns.gilberts.one";
                  description = "DNS & Ad Blocking";
                  icon = "technitium.svg";
                  widget = {
                    type = "technitium";
                    url = "http://127.0.0.1:5380";
                    key = "{{HOMEPAGE_VAR_TECHNITIUM_API_KEY}}";
                  };
                };
              }
              {
                "Uptime Kuma" = {
                  href = "https://kuma.gilberts.one";
                  description = "Uptime Monitoring";
                  icon = "uptime-kuma.svg";
                  widget = {
                    type = "uptimekuma";
                    url = "http://127.0.0.1:3001";
                    slug = "home";
                  };
                };
              }
              {
                "Pocket ID" = {
                  href = "https://auth.gilberts.one";
                  description = "Passkey Sign-in";
                  icon = "pocket-id.svg";
                  siteMonitor = "http://127.0.0.1:1411";
                };
              }
            ];
          }
          {
            System = [
              {
                "Home Assistant" = {
                  href = "https://home.gilberts.one";
                  description = "Home Automation";
                  icon = "home-assistant.svg";
                  widget = {
                    type = "homeassistant";
                    url = "http://127.0.0.1:8123";
                    key = "{{HOMEPAGE_VAR_HASS_TOKEN}}";
                  };
                };
              }
              {
                Glances = {
                  href = "https://glances.gilberts.one";
                  description = "System Monitor";
                  icon = "glances.svg";
                  widget = {
                    type = "glances";
                    url = "http://127.0.0.1:61208";
                    version = 4;
                    metric = "fs:/";
                  };
                };
              }
              {
                "Zigbee2MQTT" = {
                  href = "https://zigbee2mqtt.gilberts.one";
                  description = "Zigbee Gateway";
                  icon = "zigbee2mqtt.svg";
                  siteMonitor = "http://127.0.0.1:8080";
                };
              }
            ];
          }
        ];
      };
    };
  }
