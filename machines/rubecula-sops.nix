{config, ...}: {
  sops = {
    secrets = {
      "DARREN_PASSWORD" = {
        sopsFile = ../secrets/rubecula.yaml;
        mode = "0400";
        owner = "root";
      };
      "NAMECHEAP_API_USER" = {sopsFile = ../secrets/rubecula.yaml;};
      "NAMECHEAP_API_KEY" = {sopsFile = ../secrets/rubecula.yaml;};
      "MULLVAD_WG_PRIVATE_KEY" = {
        sopsFile = ../secrets/rubecula.yaml;
        mode = "0400";
        owner = "root";
      };
      "MULLVAD_WG_ADDRESS" = {sopsFile = ../secrets/rubecula.yaml;};
      "MULLVAD_WG_PEER_PUBKEY" = {sopsFile = ../secrets/rubecula.yaml;};
      "MULLVAD_WG_PEER_ENDPOINT" = {sopsFile = ../secrets/rubecula.yaml;};
      "MULLVAD_WG_DNS" = {sopsFile = ../secrets/rubecula.yaml;};
      "IPLAYARR_API_KEY" = {sopsFile = ../secrets/rubecula.yaml;};
      # Homepage widget API keys — add values via: sops secrets/rubecula.yaml
      "JELLYFIN_API_KEY" = {sopsFile = ../secrets/rubecula.yaml;};
      "JELLYSEERR_API_KEY" = {sopsFile = ../secrets/rubecula.yaml;};
      "SONARR_API_KEY" = {sopsFile = ../secrets/rubecula.yaml;};
      "RADARR_API_KEY" = {sopsFile = ../secrets/rubecula.yaml;};
      "PROWLARR_API_KEY" = {sopsFile = ../secrets/rubecula.yaml;};
      "QBITTORRENT_USERNAME" = {sopsFile = ../secrets/rubecula.yaml;};
      "QBITTORRENT_PASSWORD" = {sopsFile = ../secrets/rubecula.yaml;};
      "TECHNITIUM_API_KEY" = {sopsFile = ../secrets/rubecula.yaml;};
      # Pocket ID's at-rest encryption key: `openssl rand -base64 32`. Losing it
      # makes the secrets Pocket ID stores unreadable, so keep a copy off-box.
      "POCKET_ID_ENCRYPTION_KEY" = {sopsFile = ../secrets/rubecula.yaml;};
      # oauth2-proxy's client in Pocket ID (OIDC Clients → oauth2-proxy).
      "OAUTH2_PROXY_CLIENT_ID" = {sopsFile = ../secrets/rubecula.yaml;};
      # Home Assistant's public client in Pocket ID (no secret; PKCE).
      "HASS_OIDC_CLIENT_ID" = {sopsFile = ../secrets/rubecula.yaml;};
      "OAUTH2_PROXY_CLIENT_SECRET" = {sopsFile = ../secrets/rubecula.yaml;};
      # Signs session cookies: `openssl rand -base64 32 | tr -- '+/' '-_'`.
      "OAUTH2_PROXY_COOKIE_SECRET" = {sopsFile = ../secrets/rubecula.yaml;};
      # Webhook ID for the opencode overnight notification automation; any
      # random string, also written to ryukyu's opencode-web notify-url.
      "OPENCODE_WEBHOOK_ID" = {sopsFile = ../secrets/rubecula.yaml;};
      # restic repository encryption key. Read by restic-backups-state.service,
      # which runs as root. Losing this makes existing backups unreadable, so
      # keep a copy somewhere that is not rubecula.
      "RESTIC_PASSWORD" = {
        sopsFile = ../secrets/rubecula.yaml;
        mode = "0400";
        owner = "root";
      };
      # System-level HASS_TOKEN for homepage template — uses key= to avoid name collision
      # with the user-level "HASS_TOKEN" declared in users/darren/sops.nix
      "HASS_TOKEN_SYSTEM" = {
        sopsFile = ../secrets/claude.yaml;
        key = "HASS_TOKEN";
      };
    };
    templates = {
      # HA resolves `!secret` in configuration.yaml from this file.
      "hass-secrets.yaml" = {
        content = ''
          opencode_webhook_id: ${config.sops.placeholder."OPENCODE_WEBHOOK_ID"}
          auth_oidc_client_id: ${config.sops.placeholder."HASS_OIDC_CLIENT_ID"}
        '';
        path = "/var/lib/hass/secrets.yaml";
        owner = "hass";
        mode = "0400";
      };
      "iplayarr-env" = {
        content = ''
          API_KEY=${config.sops.placeholder."IPLAYARR_API_KEY"}
        '';
        owner = "iplayarr";
      };
      "homepage-env" = {
        content = ''
          HOMEPAGE_VAR_JELLYFIN_API_KEY=${config.sops.placeholder."JELLYFIN_API_KEY"}
          HOMEPAGE_VAR_JELLYSEERR_API_KEY=${config.sops.placeholder."JELLYSEERR_API_KEY"}
          HOMEPAGE_VAR_SONARR_API_KEY=${config.sops.placeholder."SONARR_API_KEY"}
          HOMEPAGE_VAR_RADARR_API_KEY=${config.sops.placeholder."RADARR_API_KEY"}
          HOMEPAGE_VAR_PROWLARR_API_KEY=${config.sops.placeholder."PROWLARR_API_KEY"}
          HOMEPAGE_VAR_QBITTORRENT_USERNAME=${config.sops.placeholder."QBITTORRENT_USERNAME"}
          HOMEPAGE_VAR_QBITTORRENT_PASSWORD=${config.sops.placeholder."QBITTORRENT_PASSWORD"}
          HOMEPAGE_VAR_TECHNITIUM_API_KEY=${config.sops.placeholder."TECHNITIUM_API_KEY"}
          HOMEPAGE_VAR_HASS_TOKEN=${config.sops.placeholder."HASS_TOKEN_SYSTEM"}
        '';
        mode = "0400";
      };
      "cross-seed-secrets" = {
        content = ''
          {
            "torznab": [
              "http://localhost:9696/1/api?apikey=${config.sops.placeholder."PROWLARR_API_KEY"}",
              "http://localhost:9696/2/api?apikey=${config.sops.placeholder."PROWLARR_API_KEY"}",
              "http://localhost:9696/3/api?apikey=${config.sops.placeholder."PROWLARR_API_KEY"}",
              "http://localhost:9696/4/api?apikey=${config.sops.placeholder."PROWLARR_API_KEY"}",
              "http://localhost:9696/5/api?apikey=${config.sops.placeholder."PROWLARR_API_KEY"}",
              "http://localhost:9696/6/api?apikey=${config.sops.placeholder."PROWLARR_API_KEY"}",
              "http://localhost:9696/7/api?apikey=${config.sops.placeholder."PROWLARR_API_KEY"}",
              "http://localhost:9696/8/api?apikey=${config.sops.placeholder."PROWLARR_API_KEY"}"
            ],
            "torrentClients": ["qbittorrent:http://${config.sops.placeholder."QBITTORRENT_USERNAME"}:${config.sops.placeholder."QBITTORRENT_PASSWORD"}@10.200.200.2:8081"]
          }
        '';
        owner = "cross-seed";
        mode = "0400";
      };
      "oauth2-proxy-env" = {
        content = ''
          OAUTH2_PROXY_CLIENT_ID=${config.sops.placeholder."OAUTH2_PROXY_CLIENT_ID"}
          OAUTH2_PROXY_CLIENT_SECRET=${config.sops.placeholder."OAUTH2_PROXY_CLIENT_SECRET"}
          OAUTH2_PROXY_COOKIE_SECRET=${config.sops.placeholder."OAUTH2_PROXY_COOKIE_SECRET"}
        '';
        mode = "0400";
      };
      "namecheap-acme-env" = {
        content = ''
          NAMECHEAP_API_USER=${config.sops.placeholder."NAMECHEAP_API_USER"}
          NAMECHEAP_API_KEY=${config.sops.placeholder."NAMECHEAP_API_KEY"}
        '';
        owner = "acme";
      };
      # Read by notify-failure@.service, which runs under DynamicUser — root
      # ownership with the default 0400 is correct here, systemd passes it in.
      "hass-notify-env" = {
        content = ''
          HASS_TOKEN=${config.sops.placeholder."HASS_TOKEN_SYSTEM"}
        '';
      };
      "wg-mullvad.conf" = {
        content = ''
          [Interface]
          PrivateKey = ${config.sops.placeholder."MULLVAD_WG_PRIVATE_KEY"}

          [Peer]
          PublicKey  = ${config.sops.placeholder."MULLVAD_WG_PEER_PUBKEY"}
          Endpoint   = ${config.sops.placeholder."MULLVAD_WG_PEER_ENDPOINT"}
          AllowedIPs = 0.0.0.0/0
          PersistentKeepalive = 25
        '';
        mode = "0400";
        owner = "root";
      };
    };
  };
}
