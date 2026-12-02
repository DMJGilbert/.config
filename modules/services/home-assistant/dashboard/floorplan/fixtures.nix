# Home Assistant entities behind the things drawn in the flat, keyed by
# their `name` in geometry.nix.
#
# A door's pin drops onto its threshold while its contact sensor reads
# open; a device glows, with a pool of light on the floor, while its state
# is in `active`, or for a numeric sensor while it reads `above` a value.
let
  inherit (import ./states.nix) playing cleaning;
  # A room header's marker (see `focus` below).
  marker = kind: name: entity: at: {inherit kind name entity at;};
in {
  doors.front = "binary_sensor.myggbett_door_window_sensor_door";

  # Badges for who's home, in seat order (geometry.nix seats): on the sofa
  # while home, in bed while `bedtime` is on, outside the front door while
  # away.
  people = [
    {
      name = "darren";
      entity = "person.darren";
      initial = "D";
    }
    {
      name = "lorraine";
      entity = "person.lorraine";
      initial = "L";
    }
  ];
  bedtime = "binary_sensor.bedtime";

  # Windows glow with daylight while the sun is up.
  daylight = "sun.sun";

  # Rain falls over the outdoor room `area` while the forecast reports it.
  rain = {
    entity = "weather.forecast_home";
    area = "balcony";
    states = ["rainy" "pouring" "lightning-rainy"];
  };

  devices = {
    bedroom_tv = {
      entity = "media_player.bedroom_tv";
      active = playing;
    };
    living_room_tv = {
      entity = "media_player.living_room_tv";
      active = playing;
    };
    yoto = {
      entity = "media_player.robynnes_yoto_player";
      active = playing;
    };
    # Glows warm while heating, cool otherwise, from its climate entity.
    dyson = {
      entity = "fan.dyson";
      active = ["on"];
      mode = "climate.dyson";
    };
    # Running while the plug draws more than standby power.
    washing_machine = {
      entity = "sensor.washing_machine_power";
      above = 5;
    };
    # The Fingerbot presses the extractor's switch.
    extractor = {
      entity = "switch.fingerbot_extractor_switch";
      active = ["on"];
    };
    robovac = {
      entity = "vacuum.robovac";
      active = cleaning;
    };
  };

  # Room view headers: the floorplan zooms to `rooms` (the room and any zones
  # open to it) and fades the rest of the flat. Markers stand where things
  # are, `at` [x y height] cm in geometry.nix's reference frame. Lights are
  # usually marked on the floor or furniture under them, as one drawn at
  # ceiling height rises up the screen into the markers behind; the markers
  # placed higher say why. Tapping a light toggles it and holding it opens
  # its details; a switch, fan, vacuum or media player opens its details on
  # a tap, so a stray tap cannot turn it off. A marker lights up while its
  # entity's state is in `markerActive` for its kind. The room's climate
  # readings and last motion (tiles.nix) show as tiles under the header.
  markerActive = {
    light = ["on"];
    switch = ["on"];
    fan = ["on"];
    vacuum = cleaning;
    media = playing;
  };
  focus = {
    living_room = {
      rooms = ["living_room" "dining"];
      markers = [
        # Floor lamp by the window, at the sofa's end.
        (marker "light" "Sofa" "light.kajplats_e27_ws_g95_clear_806lm" [1058 815 0])
        (marker "light" "Ceiling" "light.living_room" [884 805 0])
        # Hangs over the dining table; marked on its top.
        (marker "light" "Dining" "light.dining_room" [800 554 75])
        # Above the screen, clear of the plug's marker under it.
        (marker "media" "TV" "media_player.living_room_tv" [1003 634 175])
        # On the purifier (geometry.nix device `dyson`), halfway up: above it,
        # it would rise into the TV's marker.
        (marker "fan" "Dyson" "fan.dyson" [1050 688 50])
        # The plug under the TV that powers the media setup.
        (marker "switch" "Media" "switch.media_switch_socket_1" [1003 650 15])
      ];
    };
    bedroom = {
      rooms = ["bedroom"];
      markers = [
        (marker "light" "Ceiling" "light.bedroom" [689 232 0])
        (marker "light" "Above Bed" "light.above_bed" [801 242 50])
        # Wall lamps either side of the bed; Darren's is mounted up the wall.
        (marker "light" "Darren" "light.darren_switch" [908 384 60])
        (marker "light" "Lorraine" "light.lorraine_switch" [765 320 0])
        # Above the screen on the unit at the foot of the bed.
        (marker "media" "TV" "media_player.bedroom_tv" [799 171 150])
        # On its dock under the window.
        (marker "vacuum" "RoboVac" "vacuum.robovac" [670 134 9])
      ];
    };
    # Along the L of the counters, on their tops: down the hob run, round
    # the corner and along the sink run.
    kitchen = {
      rooms = ["kitchen"];
      markers = [
        (marker "light" "Kitchen" "light.kitchen" [509 780 90])
        (marker "light" "Sink" "light.kitchen_sink" [509 949 90])
        (marker "light" "Kitchen 2" "light.kitchen_2" [615 949 90])
      ];
    };
    # In a line across the middle of the room near the ceiling, in step with
    # the bath, basin and toilet below them.
    bathroom = {
      rooms = ["bathroom"];
      markers = [
        (marker "light" "Bath" "light.bath" [285 890 120])
        (marker "light" "Sink" "light.bathroom_sink" [359 890 120])
        (marker "light" "Toilet" "light.toilet" [430 890 120])
        # On the extractor above the bath, which the Fingerbot switches.
        (marker "switch" "Extractor" "switch.fingerbot_extractor_switch" [300 804 125])
      ];
    };
    hallway = {
      rooms = ["hallway"];
      markers = [
        (marker "light" "Door" "light.door" [355 640 0])
        # Inside the bedroom door (geometry.nix openings).
        (marker "light" "Ceiling" "light.hallway" [565 605 0])
      ];
    };
    girls_room = {
      rooms = ["girls_room"];
      markers = [
        (marker "light" "Ceiling" "light.girls_room" [285 295 0])
        # On the wall beside the Yoto, at its height on screen and far enough
        # along that their labels clear each other.
        (marker "light" "Fairy Lights" "light.fairy_lights" [110 170 30])
        # On the cabinet beside the bed.
        (marker "media" "Yoto" "media_player.robynnes_yoto_player" [145 280 65])
      ];
    };
  };
}
