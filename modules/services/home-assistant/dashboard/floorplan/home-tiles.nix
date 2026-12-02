# The home's own strip on the floorplan: wide tiles for the household as a
# whole, drawn below the rooms across the drawing's width (render.py). Each
# tile shows two ha-floorplan templates beside its icon, a `text` and a
# `detail` under it; tapping a tile opens the home pop-up with the full
# weather, fixture and calendar lines, or the pop-up at its `popup` hash.
# An `alert` tile's value turns the warning colour while its state is above
# zero.
let
  # A line cut to what a tile has room for. Templates that use it must not
  # declare `line` themselves.
  fit = expr: ''const line = String(${expr}); return line.length > 24 ? line.slice(0, 23) + "…" : line;'';
  # A sensor attribute, or `fallback` while nothing is coming up.
  upcoming = attr: fallback: ''> const v = (entity.attributes || {}).${attr}; ${fit ''!v || v === "none" ? "${fallback}" : v''}'';

  # ha-floorplan re-renders text only when the entity changes, so when
  # something starts ("Now", "Tomorrow 14:30") is worked out by Home
  # Assistant in the sensor's `label` attribute (the Nix module), which it
  # renders again every minute. It reads "none" when nothing is coming up.
  label = ''> const l = (entity.attributes || {}).label; return !l || l === "none" ? "" : l;'';

  conditions = {
    clear-night = "Clear";
    partlycloudy = "Partly cloudy";
    lightning-rainy = "Thunder and rain";
    snowy-rainy = "Sleet";
    windy-variant = "Windy";
    exceptional = "Warning";
  };
in {
  tiles = [
    {
      icon = "weather";
      entity = "weather.forecast_home";
      text = ''
        > const a = entity.attributes || {};
        const state = String(entity.state);
        const condition = ${builtins.toJSON conditions}[state] || state.charAt(0).toUpperCase() + state.slice(1).split("-").join(" ");
        const t = a.temperature;
        ${fit ''(t === undefined || t === null ? "" : Math.round(t) + "° · ") + condition''}
      '';
      detail = ''> const a = entity.attributes || {}; return a.humidity === undefined ? "" : a.humidity + "% humidity";'';
    }
    {
      icon = "football";
      entity = "sensor.next_liverpool_match";
      text = upcoming "matchup" "No fixtures";
      detail = label;
    }
    {
      icon = "calendar";
      entity = "sensor.next_event";
      text = upcoming "message" "No events";
      detail = label;
    }
    # Watched devices (watched.nix) that are offline, named under the count.
    # Tapping it lists them rather than opening the home pop-up.
    {
      icon = "warning";
      entity = "sensor.devices_offline";
      popup = "#floorplan-offline";
      alert = true;
      text = ''> const n = parseInt(entity.state); return isNaN(n) ? "–" : n === 0 ? "All online" : n + " offline";'';
      detail = ''
        > const a = entity.attributes || {};
        const names = a.names || [];
        ${fit ''names.length ? names.join(", ") : (a.watched || 0) + " devices watched"''}
      '';
    }
  ];
}
