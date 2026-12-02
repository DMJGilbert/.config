{
  pkgs,
  lib,
  config,
  modulesPath,
  ...
}: {
  imports = [
    (modulesPath + "/installer/scan/not-detected.nix")
    ./shared.nix
    ./rubecula-sops.nix
  ];

  # Enable hardware, features, and services via feature-flag modules
  local = {
    hardware = {
      amdGraphics.enable = true;
      server.enable = true;
    };

    profiles.server.enable = true;

    features = {
      ccache.enable = true;
    };

    services = {
      mediaStorage.enable = true;
      jellyfin = {
        enable = true;
        vaapi.enable = true;
      };
      sonarr.enable = true;
      radarr.enable = true;
      prowlarr.enable = true;
      seerr.enable = true;
      qbittorrent = {
        enable = true;
        webUIAddress = "0.0.0.0";
      };
      qbittorrentVpn.enable = true;
      homepage = {
        enable = true;
        secretsFile = config.sops.templates."homepage-env".path;
      };
      mediaTranscode = {
        enable = true;
        watchDirs = [
          "/var/lib/media/tv"
          "/var/lib/media/movies"
          "/var/lib/media/youtube"
        ];
      };
      pinchflat.enable = true;
      pocketId = {
        enable = true;
        url = "https://auth.gilberts.one";
        encryptionKeyFile = config.sops.secrets."POCKET_ID_ENCRYPTION_KEY".path;
      };
      sso = {
        enable = true;
        domain = "sso.gilberts.one";
        issuerUrl = config.local.services.pocketId.url;
        cookieDomain = ".gilberts.one";
        allowedGroups = ["admin"];
        environmentFile = config.sops.templates."oauth2-proxy-env".path;
      };
      dispatcharr.enable = true;
      iplayarr = {
        enable = true;
        apiKeyFile = config.sops.templates."iplayarr-env".path;
      };
      homeAssistant = {
        enable = true;
        dashboard.enable = true;
      };
      # Uncomment after migrating to disko btrfs layout (see disko/rubecula.nix):
      # impermanence.enable = true;
      backup = {
        enable = true;
        # No second disk in this machine today, so the repository shares the
        # system disk. That covers a bad deploy, a deleted directory or app
        # corruption — but NOT the disk failing. Move this to a separate device
        # and drop acknowledgeSameDisk when one is available.
        repository = "/var/backup/restic";
        acknowledgeSameDisk = true;
        passwordFile = config.sops.secrets."RESTIC_PASSWORD".path;
      };
      # Surfaces any systemd unit failure as a phone notification. Added after
      # the wildcard certificate's renewal unit failed nightly for 27 days
      # without anyone noticing.
      failureNotify = {
        enable = true;
        notifyService = "notify/mobile_app_hatchling";
        tokenFile = config.sops.templates."hass-notify-env".path;
      };
      technitiumDnsServer = {
        enable = true;
        blockLists = [
          "https://raw.githubusercontent.com/StevenBlack/hosts/master/hosts"
        ];
        zones = {
          "gilberts.one" = [
            {
              domain = "*.gilberts.one";
              type = "A";
              value = "192.168.68.101";
            }
          ];
        };
      };
      nginx = {
        enable = true;
        acme = {
          acceptTerms = true;
          email = "dmjgilbert@gmail.com";
        };
        # Admin and *arr UIs are restricted to these ranges (internalOnly below).
        # Certificates are issued over DNS-01 (security.acme.certs."gilberts.one"),
        # so refusing HTTP from the public internet does not affect renewal.
        internalSources = [
          "100.64.0.0/10" # Tailscale CGNAT
          "192.168.68.0/24" # LAN
        ];
        virtualHosts = {
          "home.gilberts.one" = {
            forceSSL = true;
            useACMEHost = "gilberts.one";
            extraConfig = ''
              proxy_buffering off;
            '';
            proxyPass = "http://127.0.0.1:8123";
            proxyWebsockets = true;
          };
          "auth.gilberts.one" = {
            forceSSL = true;
            useACMEHost = "gilberts.one";
            internalOnly = true;
            proxyPass = "http://127.0.0.1:${toString config.local.services.pocketId.port}";
          };
          "dns.gilberts.one" = {
            forceSSL = true;
            useACMEHost = "gilberts.one";
            internalOnly = true;
            proxyPass = "http://127.0.0.1:5380";
            proxyWebsockets = true;
          };
          "sso.gilberts.one" = {
            forceSSL = true;
            useACMEHost = "gilberts.one";
            internalOnly = true;
          };
          "glances.gilberts.one" = {
            forceSSL = true;
            useACMEHost = "gilberts.one";
            internalOnly = true;
            sso = true;
            proxyPass = "http://127.0.0.1:61208";
            proxyWebsockets = true;
          };
          "kuma.gilberts.one" = {
            forceSSL = true;
            useACMEHost = "gilberts.one";
            internalOnly = true;
            sso = true;
            # Push monitors; the token in the path identifies and authorises them.
            ssoBypass = ["/api/push/"];
            extraConfig = ''
              proxy_buffering off;
            '';
            proxyPass = "http://127.0.0.1:3001";
            proxyWebsockets = true;
          };
          "sonarr.gilberts.one" = {
            forceSSL = true;
            useACMEHost = "gilberts.one";
            internalOnly = true;
            sso = true;
            ssoBypass = ["/api/" "/feed/"];
            proxyPass = "http://127.0.0.1:8989";
            proxyWebsockets = true;
          };
          "radarr.gilberts.one" = {
            forceSSL = true;
            useACMEHost = "gilberts.one";
            internalOnly = true;
            sso = true;
            ssoBypass = ["/api/" "/feed/"];
            proxyPass = "http://127.0.0.1:7878";
            proxyWebsockets = true;
          };
          "prowlarr.gilberts.one" = {
            forceSSL = true;
            useACMEHost = "gilberts.one";
            internalOnly = true;
            sso = true;
            # Per-indexer Torznab feeds and grabs, keyed by apikey.
            ssoBypass = ["/api/" "~ ^/[0-9]+/(api|download)"];
            proxyPass = "http://127.0.0.1:9696";
            proxyWebsockets = true;
          };
          "jellyseerr.gilberts.one" = {
            forceSSL = true;
            useACMEHost = "gilberts.one";
            internalOnly = true;
            proxyPass = "http://127.0.0.1:5055";
            proxyWebsockets = true;
          };
          "qbittorrent.gilberts.one" = {
            forceSSL = true;
            useACMEHost = "gilberts.one";
            internalOnly = true;
            # qBittorrent sees nginx at 10.200.200.1, inside its auth-bypass
            # subnet, so this is the only login in front of the WebUI.
            sso = true;
            extraConfig = ''
              proxy_buffering off;
              client_max_body_size 100M;
            '';
            proxyPass = "http://10.200.200.2:8081";
            proxyWebsockets = true;
          };
          "pinchflat.gilberts.one" = {
            forceSSL = true;
            useACMEHost = "gilberts.one";
            internalOnly = true;
            sso = true;
            proxyPass = "http://127.0.0.1:8945";
            proxyWebsockets = true;
          };
          "dispatcharr.gilberts.one" = {
            forceSSL = true;
            useACMEHost = "gilberts.one";
            internalOnly = true;
            proxyPass = "http://127.0.0.1:9191";
            proxyWebsockets = true;
          };
          "iplayarr.gilberts.one" = {
            forceSSL = true;
            useACMEHost = "gilberts.one";
            internalOnly = true;
            sso = true;
            # Newznab/SABnzbd emulation for the *arrs and the Live TV playlist,
            # both keyed by iPlayarr's API key.
            ssoBypass = ["/api" "/tv/"];
            proxyPass = "http://127.0.0.1:4404";
            proxyWebsockets = true;
          };
          "homepage.gilberts.one" = {
            forceSSL = true;
            useACMEHost = "gilberts.one";
            internalOnly = true;
            sso = true;
            proxyPass = "http://127.0.0.1:8082";
            proxyWebsockets = true;
          };
          "jellyfin.gilberts.one" = {
            forceSSL = true;
            useACMEHost = "gilberts.one";
            extraConfig = ''
              proxy_buffering off;
              client_max_body_size 20M;
            '';
            proxyPass = "http://127.0.0.1:8096";
            proxyWebsockets = true;
          };
          "zigbee2mqtt.gilberts.one" = {
            forceSSL = true;
            useACMEHost = "gilberts.one";
            internalOnly = true;
            sso = true;
            proxyPass = "http://127.0.0.1:8080";
            proxyWebsockets = true;
          };
        };
      };
    };
  };

  users.users.cross-seed.uid = 566;

  boot = {
    # Latest kernel for best AMD Ryzen 8845HS + MediaTek MT7922 WiFi support
    kernelPackages = pkgs.linuxPackages_latest;
    # Prevent blank/white screen issues on Radeon 780M iGPU
    kernelParams = ["amdgpu.sg_display=0"];
    loader = {
      systemd-boot.enable = true;
      efi.canTouchEfiVariables = true;
      efi.efiSysMountPoint = "/boot";
    };
  };

  hardware.bluetooth = {
    enable = true;
    powerOnBoot = true;
  };

  networking = {
    networkmanager.enable = true;
    hostName = "rubecula";

    # Firewall with explicit port allowlist
    firewall = {
      enable = true;
      allowedTCPPorts = [
        22 # SSH
        53 # DNS TCP (Technitium)
        80 # HTTP (ACME + nginx redirect)
        443 # HTTPS (nginx)
        21064 # HomeKit Accessory Protocol (HAP)
      ];
      allowedUDPPorts = [
        53 # DNS (Technitium)
      ];
    };
  };

  time.timeZone = "Europe/London";

  programs.git.enable = true;

  # Minimal system-wide tooling. `glances` is provided by services.glances; gcc
  # and nmap are dev/diagnostic tools — install ad-hoc via `nix shell nixpkgs#<pkg>`
  # when actually needed, rather than living in the persistent system closure.
  # dix lets `nh os switch --target-host` diff generations on this host.
  environment.systemPackages = with pkgs; [vim unzip dix];

  # Glances system monitoring API - HA Glances integration connects to localhost:61208
  # Web UI accessible via Tailscale SSH tunnel: ssh -L 61208:localhost:61208 rubecula
  # Route FlareSolverr's headless browser through the VPN namespace to bypass ISP blocks
  systemd.services.flaresolverr.environment.PROXY_URL = "socks5://10.200.200.2:1080";

  services = {
    glances = {
      enable = true;
      openFirewall = false;
    };

    # SSO on their vhosts is the login; their ports are not reachable off-box.
    # `External` is not offered in the web UI, only via config/env.
    sonarr.settings.auth.method = "External";
    radarr.settings.auth.method = "External";
    prowlarr.settings.auth.method = "External";

    cross-seed = {
      enable = true;
      group = "media";
      settings = {
        delay = 30;
        dataDirs = [
          "/var/lib/media/downloads/complete"
          "/var/lib/media/tv"
          "/var/lib/media/movies"
        ];
        torrentDir = "/var/lib/qBittorrent/qBittorrent/data/BT_backup";
        linkDirs = ["/var/lib/media/cross-seeds"];
        linkType = "hardlink";
        outputDir = null;
        port = 2468;
        action = "inject";
        includeEpisodes = false;
        includeNonVideos = false;
        duplicateCategories = false;
        matchMode = "safe";
        skipRecheck = false;
      };
      settingsFile = config.sops.templates."cross-seed-secrets".path;
    };
    recyclarr = {
      enable = true;
      schedule = "04:00";
      configuration = {
        sonarr.gilberts-sonarr = {
          base_url = "http://localhost:8989";
          api_key._secret = config.sops.secrets."SONARR_API_KEY".path;
          quality_definition.type = "series";
          quality_profiles = [
            {
              trash_id = "9d142234e45d6143785ac55f5a9e8dc9"; # WEB-1080p (Alternative)
              reset_unmatched_scores.enabled = true;
            }
          ];
        };
        radarr.gilberts-radarr = {
          base_url = "http://localhost:7878";
          api_key._secret = config.sops.secrets."RADARR_API_KEY".path;
          delete_old_custom_formats = true;
          quality_definition.type = "movie";
          quality_profiles = [
            {
              trash_id = "d1d67249d3890e49bc12e275d989a7e9"; # HD Bluray + WEB
              reset_unmatched_scores.enabled = true;
            }
          ];
        };
      };
    };
    uptime-kuma = {
      enable = true;
      settings = {
        HOST = "127.0.0.1";
        PORT = "3001";
      };
    };
    openssh = {
      enable = true;
      settings = {
        PasswordAuthentication = false;
        KbdInteractiveAuthentication = false;
        PermitRootLogin = "no";
      };
    };
    mosquitto = {
      enable = true;
      listeners = [
        {
          address = "127.0.0.1";
          omitPasswordAuth = true;
          acl = ["topic readwrite #"];
          settings.allow_anonymous = true;
        }
      ];
    };
    flaresolverr = {
      enable = true;
      openFirewall = false;
    };
    zigbee2mqtt = {
      enable = true;
      settings = {
        permit_join = false;
        mqtt.server = "mqtt://localhost";
        serial = {
          port = "/dev/zigbee";
          adapter = "zstack";
        };
        frontend = {
          port = 8080;
          host = "127.0.0.1";
        };
      };
    };
  };

  users.users.zigbee2mqtt.extraGroups = ["dialout"];

  security.acme.certs."gilberts.one" = {
    extraDomainNames = ["*.gilberts.one"];
    group = "nginx";
    dnsProvider = "namecheap";
    webroot = lib.mkForce null;
    environmentFile = config.sops.templates."namecheap-acme-env".path;
    # Technitium serves a primary authoritative zone for gilberts.one (see
    # technitiumDnsServer.zones above) purely for the split-horizon
    # *.gilberts.one -> LAN A record. Because rubecula resolves through
    # Technitium, lego's DNS-01 propagation check asked *this host* for the
    # _acme-challenge TXT record — which only ever exists at Namecheap — and
    # timed out every run. Pin the check to a public resolver so it follows the
    # real delegation instead of the local override.
    dnsResolver = "1.1.1.1:53";
  };

  system.stateVersion = "26.05";
}
