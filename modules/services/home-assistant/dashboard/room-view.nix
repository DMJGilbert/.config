# Builds the room views of the YAML-mode dashboard. Each room shows only its
# floorplan header (dashboard/floorplan), its lights, media and readings
# drawn on it.
{lib}: {
  # `headers` are the floorplan headers by view path (dashboard/floorplan
  # roomHeaders). Room views are subviews, reached from the home view: they
  # stay out of the top bar, which shows a back arrow home instead of tabs.
  mkView = headers: room:
    assert lib.assertMsg (headers ? ${room.path}) "room view ${room.path}: no floorplan header; add a focus for it in dashboard/floorplan/fixtures.nix"; {
      title = room.name;
      path = "room-${room.path}";
      inherit (room) icon;
      subview = true;
      back_path = "/lovelace-home/home";
      panel = true;
      cards = [
        {
          type = "custom:layout-card";
          layout_type = "custom:grid-layout";
          layout = {
            "grid-template-columns" = "1fr";
            margin = "0 auto";
          };
          card_mod.style = ''
            :host {
              max-width: 600px !important;
              margin: 0 auto !important;
              display: block !important;
            }
            @media (min-width: 768px) {
              :host { max-width: 800px !important; }
            }
            @media (min-width: 1200px) {
              :host { max-width: 1200px !important; }
            }
          '';
          # The header shows the room's lights, media and readings, straight
          # on the page.
          cards = [headers.${room.path}];
        }
      ];
    };
}
