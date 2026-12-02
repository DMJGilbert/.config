final: prev: {
  # Fix direnv build: CGO_ENABLED=0 conflicts with -linkmode=external in Makefile
  direnv = prev.direnv.overrideAttrs (old: {
    env = (old.env or {}) // {CGO_ENABLED = 1;};
  });

  cross-seed = final.callPackage ./cross-seed.nix {};
  hass-catppuccin = final.callPackage ./hass-catppuccin.nix {};
  lovelace-layout-card = final.callPackage ./lovelace-layout-card.nix {};
  ha-floorplan = final.callPackage ./ha-floorplan.nix {};
}
