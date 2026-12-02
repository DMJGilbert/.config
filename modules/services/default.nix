{...}: {
  imports = [
    ./backup.nix
    ./failure-notify.nix
    ./technitium-dns-server.nix
    ./home-assistant
    ./impermanence.nix
    ./jellyfin.nix
    ./seerr.nix
    ./matter-server.nix
    ./media-storage.nix
    ./nginx.nix
    ./prowlarr.nix
    ./qbittorrent-vpn.nix
    ./qbittorrent.nix
    ./radarr.nix
    ./sonarr.nix
    ./tailscale.nix
    ./homepage.nix
    ./dispatcharr.nix
    ./iplayarr.nix
    ./media-transcode.nix
    ./pinchflat.nix
    ./pocket-id.nix
    ./sso.nix
  ];
}
