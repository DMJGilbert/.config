# Isometric floorplan cards: the drawings and stylesheet are built from
# geometry.nix, tiles.nix and fixtures.nix, and the ha-floorplan rules that
# animate them are generated from the same data, so element ids cannot drift
# apart.
#
# `files` is served at `baseUrl`. `homeCard` is the whole flat with a strip
# of tiles per room and the home strip (home-tiles.nix) below them, for the
# home view; `popups` are the pop-ups its room tiles open, listing a room's
# lights or controlling its media. `roomHeaders.<view path>` is the header
# card of each room view, with a `focus` in fixtures.nix, its readings as
# tiles under it. `rooms` are the room views (dashboard/rooms.nix), to catch
# a room linking nowhere or titled differently from its drawing. The home
# strip's tiles open the pop-up at `homePopup`, which the home view defines.
# `widgetSensors` summarise each room for an iOS Custom widget, `widgetHome`
# the household for another; `widgetEntities` are what should refresh them.
# Devices in watched.nix get a pin on the home view while offline, and
# `offlineTemplate` counts them for the home strip's offline tile, whose
# pop-up is among `popups`.
{
  lib,
  pkgs,
  rooms,
  baseUrl ? "/local/floorplan",
  homePopup ? "#floorplan-home",
}: let
  geometry = import ./geometry.nix;
  tiles = import ./tiles.nix;
  homeTiles = import ./home-tiles.nix;
  fixtures = import ./fixtures.nix;
  watched = import ./watched.nix;

  # Every device the home view pins while offline: the room headers' light
  # and switch markers where they stand, then watched.nix's own devices.
  watchedDevices = let
    markers = lib.concatMap (spec: lib.filter (m: lib.elem m.kind ["light" "switch"]) spec.markers) (lib.attrValues fixtures.focus);
    fromMarkers =
      map (m: {
        entity = watched.behind.${m.entity} or m.entity;
        inherit (m) at;
      })
      markers;
    devices = fromMarkers ++ watched.devices;
    entities = map (d: d.entity) devices;
  in
    assert lib.assertMsg (lib.allUnique entities) "floorplan watched: an entity is watched twice; a marker's light or switch is already watched";
    assert lib.assertMsg (lib.all (d: (d ? at) != (d ? room)) devices) "floorplan watched: each device needs exactly one of `at` or `room`";
    assert lib.assertMsg (lib.all (d: !(d ? room) || lib.elem d.room (map (r: r.id) geometry.rooms)) watched.devices) "floorplan watched: a device's room is not in geometry.nix"; devices;
  watchedEntities = map (d: d.entity) watchedDevices;
  offlineSensor = "sensor.devices_offline";
  offlinePopup = "#floorplan-offline";

  doorNames = map (o: o.name) (lib.filter (o: o.type == "door" && o ? name) geometry.openings);
  doorRules =
    lib.mapAttrsToList (
      name: entity:
        assert lib.assertMsg (lib.elem name doorNames) "floorplan fixtures: no door named `${name}` in geometry.nix"; {
          inherit entity;
          element = "door.${name}";
          state_action = markOn ["door.${name}"] ["on"];
        }
    )
    fixtures.doors;

  deviceNames = map (d: d.name) geometry.devices;
  deviceRules = lib.concatLists (lib.mapAttrsToList (
      name: device: let
        parts = ["device.${name}" "device.${name}.glow"];
      in
        assert lib.assertMsg (lib.elem name deviceNames) "floorplan fixtures: no device named `${name}` in geometry.nix";
          [
            {
              inherit (device) entity;
              element = "device.${name}";
              state_action =
                markWhen parts
                (
                  if device ? above
                  then activeAbove device.above
                  else activeWhen device.active
                );
            }
          ]
          # A climate entity's mode colours the device: data-mode heat or cool.
          ++ lib.optional (device ? mode) {
            entity = device.mode;
            element = "device.${name}.glow";
            state_action = datasetSet "mode" parts "\${entity.state === \"heat\" ? \"heat\" : \"cool\"}";
          }
    )
    fixtures.devices);

  roomIds = map (r: r.id) geometry.rooms;
  roomName = id: (lib.findFirst (r: r.id == id) null geometry.rooms).name;
  viewNames = lib.listToAttrs (map (room: lib.nameValuePair room.path room.name) rooms);
  checked =
    lib.mapAttrs (
      id: room:
        assert lib.assertMsg (lib.elem id roomIds) "floorplan tiles: no room `${id}` in geometry.nix";
        assert lib.assertMsg (viewNames ? ${room.view}) "floorplan tiles: ${id} links to missing view `${room.view}`";
        assert lib.assertMsg (room.tiles != []) "floorplan tiles: ${id} has no tiles; drop the room instead"; room
    )
    tiles;

  markerKinds = lib.attrNames fixtures.markerActive;
  # Headers are keyed by view, and rooms can share one (dining opens the
  # living room's), so two foci on one view would leave only one header.
  focusViews = map (id: checked.${id}.view or id) (lib.attrNames fixtures.focus);
  focus = assert lib.assertMsg (lib.allUnique focusViews) "floorplan focus: two rooms with a focus open the same view; give the view one focus listing both rooms";
    lib.mapAttrs (
      id: spec:
        assert lib.assertMsg (checked ? ${id}) "floorplan focus: ${id} has no room view in tiles.nix";
        assert lib.assertMsg (viewNames.${checked.${id}.view} == roomName id) "floorplan focus: view `${checked.${id}.view}` is titled `${viewNames.${checked.${id}.view}}` but geometry.nix names ${id} `${roomName id}`";
        assert lib.assertMsg (lib.all (m: lib.elem m.kind markerKinds) spec.markers) "floorplan focus: ${id} has a marker kind not in markerActive"; spec
    )
    fixtures.focus;

  json = name: value: pkgs.writeText name (builtins.toJSON value);
  python = pkgs.python3.withPackages (ps: [ps.shapely]);

  # Room headers are cropped taller on phones than on wider screens, whose
  # cards are wide and short.
  headerAspects = {
    portrait = 1.1;
    landscape = 2.4;
  };

  files = pkgs.runCommand "hass-floorplan" {nativeBuildInputs = [python];} ''
    mkdir $out
    render() {
      python ${./render.py} ${json "geometry.json" geometry} "$@" \
        --tiles ${json "tiles.json" checked}
    }
    # Who's home shows on the home view only; room headers leave it out.
    for layout in landscape portrait; do
      render "$out/$layout.svg" --layout "$layout" --home ${json "home.json" homeTiles} \
        --people ${json "people.json" fixtures.people} \
        --offline ${json "watched.json" watchedDevices}
    done
    ${lib.concatStrings (lib.mapAttrsToList (id: spec:
      lib.concatStrings (lib.mapAttrsToList (layout: aspect: ''
          render $out/focus-${id}-${layout}.svg --layout scene --focus ${json "focus-${id}.json" (focusSpec id spec)} --aspect ${toString aspect}
        '')
        headerAspects))
    focus)}
    cp ${./floorplan.css} $out/floorplan.css
  '';

  # /local is served with a long max-age; the store hash changes the URL
  # exactly when the files change.
  url = file: "${baseUrl}/${file}?v=${builtins.substring 11 8 "${files}"}";

  # ha-floorplan evaluates these in a sandboxed interpreter, so they keep to
  # plain expressions.
  activeWhen = states: "\${${builtins.toJSON states}.includes(entity.state) ? \"1\" : \"0\"}";
  activeAbove = limit: "\${parseFloat(entity.state) > ${toString limit} ? \"1\" : \"0\"}";
  labelText = tile: ''> return ${builtins.toJSON tile.labels}[entity.state] || "–";'';

  # Comfort bands for the readings by each room's name; outside them the
  # reading is coloured (floorplan.css).
  comfort = {
    temperature = {
      below = 18;
      low = "cold";
      above = 23;
      high = "warm";
      text = ''> const v = parseFloat(entity.state); return isNaN(v) ? "–" : v.toFixed(1) + "°";'';
    };
    humidity = {
      below = 40;
      low = "dry";
      above = 60;
      high = "damp";
      text = ''> const v = parseFloat(entity.state); return isNaN(v) ? "–" : v.toFixed(0) + "%";'';
    };
  };

  # Which side of its comfort band a reading is on, for data-level.
  comfortLevel = band: "\${parseFloat(entity.state) < ${toString band.below} ? \"${band.low}\" : parseFloat(entity.state) > ${toString band.above} ? \"${band.high}\" : \"ok\"}";

  climateRules = id: room: let
    reading = kind: element: let
      band = comfort.${kind};
    in {
      entity = room.climate.${kind};
      inherit element;
      state_action = [
        {
          service = "floorplan.text_set";
          service_data.text = band.text;
        }
        {
          service = "floorplan.dataset_set";
          service_data = {
            key = "level";
            value = comfortLevel band;
          };
        }
      ];
    };
  in
    lib.optionals (room ? climate) [
      (reading "temperature" "${id}.temp")
      (reading "humidity" "${id}.humidity")
    ];

  datasetSet = key: elements: value: {
    service = "floorplan.dataset_set";
    service_data = {inherit elements key value;};
  };
  markWhen = datasetSet "on";
  markOn = elements: states: markWhen elements (activeWhen states);

  popupHash = id: kind: "#floorplan-${id}-${kind}";

  # A light with its state and toggle (dashboard.yaml light_card).
  lightItem = entity: {
    type = "custom:button-card";
    template = "light_card";
    inherit entity;
    variables.item_entity = entity;
  };

  # One bubble-card pop-up per room and kind of tile it has: the room's
  # lights with their toggles, or controls for each of its media players.
  popupContent = {
    lights = room:
      if lib.hasPrefix "group." room.lights
      then [
        {
          type = "custom:auto-entities";
          card.type = "vertical-stack";
          card_param = "cards";
          filter = {
            include = [
              {
                group = room.lights;
                options = lightItem "this.entity_id";
              }
            ];
            exclude = [
              {entity_id = "*coordinator*";}
              {state = "unavailable";}
            ];
          };
          sort.method = "friendly_name";
          show_empty = true;
        }
      ]
      else [(lightItem room.lights)];
    media = room:
      map (tile: {
        type = "media-control";
        inherit (tile) entity;
      }) (lib.filter (tile: tile.popup == "media") room.tiles);
  };
  popupTitle = {
    lights = name: "${name} Lights";
    media = name: "${name} Media";
  };
  popupIcon = {
    lights = "fp:lamp";
    media = "fp:tv";
  };

  roomPopups = id: room:
    map (kind: {
      type = "custom:bubble-card";
      card_type = "pop-up";
      hash = popupHash id kind;
      name = popupTitle.${kind} (roomName id);
      icon = popupIcon.${kind};
      styles = ''
        .bubble-pop-up-container {
          background: var(--card-background-color);
        }
      '';
      cards = popupContent.${kind} room;
    }) (lib.unique (map (tile: tile.popup) room.tiles));

  # Rules for a room in a drawing; `home` for the home view's, which has the
  # room's strip of tiles, motion rings and countdown, not for a header.
  roomRules = home: id: room: let
    navigate = {
      action = "navigate";
      navigation_path = "/lovelace-home/room-${room.view}";
    };
    tileRule = k: tile: let
      element = "${id}.tile${toString k}";
      openPopup = {
        action = "navigate";
        navigation_path = popupHash id tile.popup;
      };
    in {
      inherit (tile) entity;
      # Taps and holds bind to the tile's hit rect, which has no children, so
      # each fires once; render.py explains why.
      element = "${element}.hit";
      tap_action =
        if tile.toggle or false
        then {
          action = "call-service";
          # homeassistant.toggle expands a group and toggles each member, so
          # a room with some lights on would swap which ones are lit. Switch
          # the whole group by its own state instead.
          service = "\${entity.state === \"on\" ? \"homeassistant.turn_off\" : \"homeassistant.turn_on\"}";
          service_data.entity_id = tile.entity;
        }
        else openPopup;
      hold_action = openPopup;
      state_action = [
        (markOn [element] tile.active)
        {
          service = "floorplan.text_set";
          service_data = {
            element = "${element}.text";
            text = labelText tile;
          };
        }
      ];
    };
  in
    [
      {
        entity = room.lights;
        element = "${id}.floor";
        tap_action = navigate;
        # The countdown ring shows only while lit: the timer also runs after
        # the lights have been switched off by hand.
        state_action =
          markOn
          (map (part: "${id}.${part}") (["floor"] ++ lib.optionals home (["leader" "anchor" "strip"] ++ lib.optional (room ? timer) "countdown")))
          ["on"];
      }
    ]
    ++ lib.optionals home (
      [
        {
          # The name's hit rect, which has no children, so a tap fires once.
          element = "${id}.title.hit";
          tap_action = navigate;
        }
      ]
      ++ lib.imap0 tileRule room.tiles
      ++ climateRules id room
      ++ lib.optional (room ? motion) {
        entity = room.motion;
        element = "${id}.motion";
        state_action = markOn ["${id}.motion"] ["on"];
      }
      ++ lib.optional (room ? timer) {
        entity = room.timer;
        element = "${id}.countdown";
        state_action = [
          {
            service = "floorplan.style_set";
            service_data.style = countdownStyle;
          }
          (datasetSet "run" ["${id}.countdown"] countdownRun)
        ];
      }
    );

  # A room header's readings, as wide tiles under it: temperature and
  # humidity where the room has climate sensors, coloured outside their
  # comfort bands, and when its motion sensor last saw someone. A tile's
  # `detail` is plain text; its `level` is a comfort band.
  infoTiles = id: let
    room = checked.${id};
    reading = kind: icon: label: {
      inherit icon;
      entity = room.climate.${kind};
      inherit (comfort.${kind}) text;
      detail = label;
      level = comfort.${kind};
    };
  in
    lib.optionals (room ? climate) [
      (reading "temperature" "thermometer" "Temperature")
      (reading "humidity" "humidity" "Humidity")
    ]
    ++ lib.optional (room ? motion) {
      icon = "motion";
      entity = room.motion;
      # The weekday and time, or the date and time once over six days old.
      # ha-floorplan re-renders text only when the state changes, so the text
      # never says "today": a dashboard left open past midnight would keep
      # showing yesterday's time as today's.
      text = ''
        > if (entity.state === "on") return "Now";
        if (entity.state !== "off") return "Unavailable";
        const t = new Date(entity.last_changed);
        const pad = function (n) { return ("0" + n).slice(-2); };
        const time = pad(t.getHours()) + ":" + pad(t.getMinutes());
        if (Date.now() - t.getTime() < 6 * 86400000) return ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"][t.getDay()] + " " + time;
        return t.getDate() + " " + ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"][t.getMonth()] + " " + time;
      '';
      detail = "Last motion";
    };
  infoId = id: "${id}.info";
  focusSpec = id: spec:
    spec
    // {
      id = infoId id;
      tiles = map (tile: {inherit (tile) icon;}) (infoTiles id);
    };
  # Rules for a strip of wide tiles (render.py info_strip) with id prefix
  # `strip`: each tile shows its `text` and `detail`, its value coloured by
  # its comfort band where it has a `level`, or while above zero where it is
  # an `alert`, and runs `tapAction tile` on a tap.
  wideTileRules = strip: tapAction:
    lib.imap0 (k: tile: let
      element = "${strip}.tile${toString k}";
      textSet = line: text: {
        service = "floorplan.text_set";
        service_data = {
          element = "${element}.${line}";
          inherit text;
        };
      };
    in {
      inherit (tile) entity;
      element = "${element}.hit";
      tap_action = tapAction tile;
      state_action =
        [
          (textSet "text" tile.text)
          (textSet "detail" tile.detail)
        ]
        ++ lib.optional (tile ? level) (datasetSet "level" ["${element}.text"] (comfortLevel tile.level))
        ++ lib.optional (tile.alert or false) (datasetSet "alert" ["${element}.text"] "\${parseInt(entity.state) > 0 ? \"1\" : \"0\"}");
    });

  # A room header's readings open their sensor's details.
  infoRules = id: wideTileRules (infoId id) (_: {action = "more-info";}) (infoTiles id);

  # The home strip's tiles open the home pop-up, or their own.
  homeRules =
    wideTileRules "home" (tile: {
      action = "navigate";
      navigation_path = tile.popup or homePopup;
    })
    homeTiles.tiles;

  # A watched device's pin shows while it is offline; tapping it opens the
  # device's details.
  offlineRules =
    map (entity: {
      inherit entity;
      element = "offline.${entity}.hit";
      tap_action.action = "more-info";
      state_action = markOn ["offline.${entity}"] watched.offlineStates;
    })
    watchedEntities;

  # A marker's state line: a light's brightness, a fan's speed, otherwise
  # the state itself.
  stateName = ''> const s = String(entity.state); return s.charAt(0).toUpperCase() + s.slice(1);'';
  markerText = {
    light = ''> if (entity.state !== "on") return entity.state === "off" ? "Off" : "Unavailable"; const b = (entity.attributes || {}).brightness; return b ? Math.round(b / 2.55) + "%" : "On";'';
    switch = ''> return { on: "On", off: "Off" }[entity.state] || "Unavailable";'';
    fan = ''> if (entity.state !== "on") return entity.state === "off" ? "Off" : "Unavailable"; const p = (entity.attributes || {}).percentage; return p ? p + "%" : "On";'';
    vacuum = stateName;
    media = stateName;
  };
  markerRule = marker: let
    element = "marker.${marker.entity}";
    details = {action = "more-info";};
  in
    {
      inherit (marker) entity;
      # Bound to the marker's hit disc, which has no children, so a tap fires
      # once; render.py explains why.
      element = "${element}.hit";
      tap_action =
        if marker.kind == "light"
        then {
          action = "call-service";
          service = "homeassistant.toggle";
          service_data.entity_id = marker.entity;
        }
        else details;
    }
    # Holding a light opens its details (brightness, colour). With a hold
    # action the tap waits for a short click (overlays/ha-floorplan.nix), so
    # a hold does not toggle it as well.
    // lib.optionalAttrs (marker.kind == "light") {hold_action = details;}
    // {
      state_action = [
        (markOn [element] fixtures.markerActive.${marker.kind})
        {
          service = "floorplan.text_set";
          service_data = {
            element = "${element}.state";
            text = markerText.${marker.kind};
          };
        }
      ];
    };

  # A timer only reports when it starts, pauses, restarts or ends, so the
  # ring drains by a CSS animation: these give it the timer's length and
  # the seconds left (attributes duration, finishes_at, remaining).
  countdownStyle = ''
    > const hms = function (s) { const p = String(s || "0:0:0").split(":"); return p[0] * 3600 + p[1] * 60 + p[2] * 1; };
    const a = entity.attributes || {};
    const total = hms(a.duration) || 1;
    let left = total;
    if (entity.state === "active") { left = (Date.parse(a.finishes_at) - Date.now()) / 1000 || 0; }
    if (entity.state === "paused") { left = hms(a.remaining); }
    return "--fp-total: " + total + "; --fp-left: " + Math.max(0, Math.min(total, left));
  '';
  # A restarted timer must restart the animation, which only happens when
  # the animation's name changes: alternate between two identical ones.
  countdownRun = "\${entity.state === \"active\" ? (element.dataset.run === \"a\" ? \"b\" : \"a\") : entity.state === \"paused\" ? \"paused\" : \"off\"}";

  outdoorIds = map (r: r.id) (lib.filter (r: r.outdoor or false) geometry.rooms);
  sceneRules = [
    {
      entity = fixtures.daylight;
      element = "fp-scene";
      state_action = datasetSet "daylight" ["fp-scene"] (activeWhen ["above_horizon"]);
    }
    (
      assert lib.assertMsg (lib.elem fixtures.rain.area outdoorIds) "floorplan fixtures: rain area `${fixtures.rain.area}` is not an outdoor room"; {
        inherit (fixtures.rain) entity;
        element = "${fixtures.rain.area}.rain";
        state_action = markOn ["${fixtures.rain.area}.rain"] fixtures.rain.states;
      }
    )
  ];

  personRules =
    map (person: {
      inherit (person) entity;
      element = person.entity;
      state_action = markOn [person.entity] ["home"];
    })
    fixtures.people
    ++ [
      {
        entity = fixtures.bedtime;
        element = (lib.head fixtures.people).entity;
        state_action = datasetSet "bedtime" (map (p: p.entity) fixtures.people) (activeWhen ["on"]);
      }
    ];
  # Rules for what a drawing shows of the flat: `home` for the home view's
  # drawings, which have the strips and people; room headers have neither.
  flatRules = home: lib.concatLists (lib.mapAttrsToList (roomRules home) checked) ++ doorRules ++ deviceRules ++ lib.optionals home personRules ++ sceneRules;

  floorplanCard = {
    image,
    rules,
  }: {
    type = "custom:floorplan-card";
    # floorplan.css paints the drawing's hidden-line fills in the page
    # background, so the card takes that background too, inside whatever
    # card holds it.
    card_mod.style = ''
      ha-card {
        background: var(--primary-background-color);
        border: none;
        border-radius: 0;
        box-shadow: none;
      }
    '';
    config = {
      inherit image rules;
      stylesheet = url "floorplan.css";
    };
  };

  # A drawing cut for phones below 768 px and for wider screens above.
  bySize = portrait: landscape: {
    sizes = [
      {
        min_width = 0;
        location = url portrait;
        cache = true;
      }
      {
        min_width = 768;
        location = url landscape;
        cache = true;
      }
    ];
  };
  homeCard = floorplanCard {
    image = bySize "portrait.svg" "landscape.svg";
    rules = flatRules true ++ homeRules ++ offlineRules;
  };
  roomHeaders = lib.mapAttrs' (id: spec:
    lib.nameValuePair checked.${id}.view (floorplanCard {
      image = bySize "focus-${id}-portrait.svg" "focus-${id}-landscape.svg";
      rules = flatRules false ++ map markerRule spec.markers ++ infoRules id;
    }))
  focus;

  # One template sensor per room for the iOS app's Custom widget, which shows
  # an entity's icon and state but no drawing: the state reads like the
  # room's strip ("On · 21° · Motion") and the icon follows motion, then the
  # lights. `navigation_path` is the room view a widget item opens.
  widgetSensors =
    lib.mapAttrsToList (id: room: let
      vars =
        {inherit (room) lights;}
        // lib.optionalAttrs (room ? climate) {temperature = room.climate.temperature;}
        // lib.optionalAttrs (room ? motion) {inherit (room) motion;};
      motion = room ? motion;
    in {
      name = roomName id;
      unique_id = "widget_${id}";
      default_entity_id = "sensor.widget_${id}";
      variables = vars;
      state = ''
        {%- set parts = [{'on': 'On', 'off': 'Off'}.get(states(lights), '–')] %}
        ${lib.optionalString (room ? climate) ''
          {%- set t = states(temperature) | float(none) %}
          {%- if t is not none %}{% set parts = parts + [(t | round(0) | int) ~ '°'] %}{% endif %}
        ''}
        ${lib.optionalString motion ''
          {%- if is_state(motion, 'on') %}{% set parts = parts + ['Motion'] %}{% endif %}
        ''}
        {{- parts | join(' · ') }}'';
      icon = ''
        {%- if ${
          if motion
          then "is_state(motion, 'on')"
          else "false"
        } %}mdi:motion-sensor
        {%- elif is_state(lights, 'on') %}mdi:lightbulb-on
        {%- else %}mdi:lightbulb-outline{% endif %}'';
      attributes.navigation_path = "/lovelace-home/room-${room.view}";
    })
    checked;

  # The household as a whole for a second widget: how many lights and media
  # players are on and the rooms' average temperature.
  homeView = "/lovelace-home/home";
  homeSensor = "sensor.widget_home";
  rooms' = lib.attrValues checked;
  mediaTiles = lib.unique (map (t: {inherit (t) entity active;}) (lib.filter (t: t.popup == "media") (lib.concatMap (r: r.tiles) rooms')));
  roomTemperatures = map (r: r.climate.temperature) (lib.filter (r: r ? climate) rooms');
  # Every light switched on, groups aside (the Nix module's template sensor).
  lightsOnCount = "sensor.total_turned_on_lights_count_template";
  widgetHome = [
    {
      name = "Home";
      unique_id = "widget_home";
      default_entity_id = homeSensor;
      variables = {
        lights = lightsOnCount;
        media = mediaTiles;
        temperatures = roomTemperatures;
      };
      # A media player counts while its tile lights up, so an idle Yoto,
      # which is never off, does not.
      state = ''
        {%- set n = states(lights) | int(none) %}
        {%- set lights_text = '–' if n is none else 'Off' if n == 0 else '1 light' if n == 1 else n ~ ' lights' %}
        {%- set ns = namespace(m=0) %}
        {%- for p in media %}{% if states(p.entity) in p.active %}{% set ns.m = ns.m + 1 %}{% endif %}{% endfor %}
        {%- set media_text = ns.m ~ ' media' if ns.m else 'No media' %}
        {%- set temps = temperatures | map('states') | map('float', none) | reject('none') | list %}
        {%- set parts = [lights_text, media_text] + ([((temps | sum / temps | count) | round(0) | int) ~ '°'] if temps else []) %}
        {{- parts | join(' · ') }}'';
      icon = "{{ 'mdi:home-lightbulb' if states(lights) | int(0) > 0 else 'mdi:home' }}";
      attributes.navigation_path = homeView;
    }
  ];

  # How many watched devices are offline, for the home strip's offline tile:
  # their entity ids and names as attributes, for its pop-up and its detail
  # line, and how many are watched.
  offlineTemplate = assert lib.assertMsg (lib.any (t: t.entity == offlineSensor) homeTiles.tiles) "floorplan: no home tile reads ${offlineSensor}"; let
    offline = "watched | select('is_state', ${builtins.toJSON watched.offlineStates}) | list";
  in {
    name = "Devices Offline";
    unique_id = "devices_offline";
    default_entity_id = offlineSensor;
    variables = {watched = watchedEntities;};
    state = "{{ ${offline} | count }}";
    state_class = "measurement";
    icon = "{{ 'mdi:lan-disconnect' if (${offline}) else 'mdi:lan-check' }}";
    attributes = {
      entities = "{{ ${offline} }}";
      names = "{{ ${offline} | map('state_attr', 'friendly_name') | list }}";
      watched = "{{ watched | count }}";
    };
  };

  # The offline tile's pop-up: the watched devices offline now.
  offlinePopupCard = {
    type = "custom:bubble-card";
    card_type = "pop-up";
    hash = offlinePopup;
    name = "Offline Devices";
    icon = "mdi:lan-disconnect";
    styles = ''
      .bubble-pop-up-container {
        background: var(--card-background-color);
      }
    '';
    cards = [
      {
        type = "custom:auto-entities";
        card.type = "entities";
        filter.template = "{{ state_attr('${offlineSensor}', 'entities') or [] }}";
        sort.method = "friendly_name";
        "else" = {
          type = "markdown";
          content = "All watched devices are online.";
        };
      }
    ];
  };

  # What the widgets show changes with these; room temperatures are left to
  # iOS's own refreshes. The home sensor stands
  # in for its media players, which flip between playing and paused without
  # changing what it reads; it also changes as the average temperature moves
  # a degree, which shows on the widget.
  widgetEntities = lib.unique (
    lib.concatMap (room: [room.lights] ++ lib.optional (room ? motion) room.motion) rooms'
    ++ [homeSensor]
  );

  # render.py's tests, and that every element each card's rules target is in
  # each drawing it loads: the rules and drawings are generated apart, so
  # only a build can catch an id that drifted.
  drawingsOf = card: map (size: lib.last (lib.splitString "/" (lib.head (lib.splitString "?" size.location)))) card.config.image.sizes;
  testCards = lib.mapAttrs (_: card: {
    inherit (card.config) rules;
    drawings = drawingsOf card;
  }) ({home = homeCard;} // roomHeaders);
  tests =
    pkgs.runCommand "hass-floorplan-tests" {
      nativeBuildInputs = [(pkgs.python3.withPackages (ps: [ps.shapely ps.pytest]))];
      FLOORPLAN_FILES = files;
      FLOORPLAN_CARDS = json "cards.json" testCards;
    } ''
      cp ${./render.py} render.py
      cp ${./test_render.py} test_render.py
      python -m pytest -q -p no:cacheprovider test_render.py
      touch $out
    '';
in {
  inherit files homeCard roomHeaders tests widgetSensors widgetHome widgetEntities offlineTemplate;
  # The pop-ups open on top of the home view, so they live with its other
  # pop-ups rather than inside the floorplan card.
  popups = {
    type = "vertical-stack";
    cards = lib.concatLists (lib.mapAttrsToList roomPopups checked) ++ [offlinePopupCard];
  };
}
