# Single sign-on in front of nginx virtual hosts: oauth2-proxy in nginx
# auth_request mode, against an OIDC provider (Pocket ID). A vhost opts in with
# `local.services.nginx.virtualHosts.<name>.sso = true`.
{
  config,
  lib,
  isLinux,
  ...
}: let
  cfg = config.local.services.sso;
  ssoVhosts = lib.filterAttrs (_: v: v.sso) config.local.services.nginx.virtualHosts;
in
  {
    options.local.services.sso = {
      enable = lib.mkEnableOption "oauth2-proxy single sign-on for nginx virtual hosts";

      domain = lib.mkOption {
        type = lib.types.str;
        example = "sso.example.com";
        description = ''
          Virtual host serving oauth2-proxy's `/oauth2/` endpoints. Every
          protected vhost redirects here to sign in, so it needs its own
          `local.services.nginx.virtualHosts` entry (no proxyPass).
        '';
      };

      issuerUrl = lib.mkOption {
        type = lib.types.str;
        example = "https://auth.example.com";
        description = "OIDC issuer URL; oauth2-proxy fetches discovery from it at startup";
      };

      cookieDomain = lib.mkOption {
        type = lib.types.str;
        example = ".example.com";
        description = ''
          Parent domain the session cookie is set on, so one sign-in covers
          every protected vhost beneath it. Also the only domain oauth2-proxy
          redirects back to after sign-in.
        '';
      };

      allowedGroups = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [];
        example = ["admins"];
        description = ''
          Provider groups allowed through. Empty admits any user the provider
          signs in.
        '';
      };

      environmentFile = lib.mkOption {
        type = lib.types.path;
        description = ''
          EnvironmentFile with OAUTH2_PROXY_CLIENT_ID, OAUTH2_PROXY_CLIENT_SECRET
          and OAUTH2_PROXY_COOKIE_SECRET. The cookie secret must decode to 16,
          24 or 32 bytes: `openssl rand -base64 32 | tr -- '+/' '-_'`.
        '';
      };
    };

    config.warnings =
      lib.optional (!isLinux && cfg.enable)
      "local.services.sso is only supported on NixOS (Linux). This option has no effect on darwin.";
  }
  // lib.optionalAttrs isLinux {
    config = lib.mkIf cfg.enable {
      services.oauth2-proxy = {
        enable = true;
        provider = "oidc";
        oidcIssuerUrl = cfg.issuerUrl;
        keyFile = cfg.environmentFile;
        scope = "openid email profile groups";
        redirectURL = "https://${cfg.domain}/oauth2/callback";
        # Authorisation is by group, not email domain.
        email.domains = ["*"];
        cookie.domain = cfg.cookieDomain;
        # nginx auth_request needs these headers to pass X-User/X-Email on.
        setXauthrequest = true;
        # auth_request mode: oauth2-proxy only answers yes/no, nginx proxies.
        upstream = ["static://202"];
        extraConfig = {
          # Pocket ID only verifies emails by sending mail, and access here is
          # decided by group membership, which only an admin can grant.
          insecure-oidc-allow-unverified-email = true;
          whitelist-domain = cfg.cookieDomain;
          skip-provider-button = true;
          code-challenge-method = "S256";
        };
        nginx = {
          inherit (cfg) domain;
          virtualHosts =
            lib.mapAttrs (_: _: {
              allowed_groups =
                if cfg.allowedGroups == []
                then null
                else cfg.allowedGroups;
            })
            ssoVhosts;
        };
      };
    };
  }
