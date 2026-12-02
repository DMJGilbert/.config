{
  config,
  lib,
  pkgs,
  isLinux,
  ...
}: let
  cfg = config.local.services.homeAssistant;
  theme = pkgs.hass-catppuccin;

  # Import extracted modules
  automations = import ./automations.nix {
    inherit lib;
    inherit (floorplan) widgetEntities;
  };
  customComponents = import ./custom-components.nix {inherit pkgs;};

  # Jinja that picks, among `entities`, the one whose `start` (an aware
  # datetime expression in `e`, or none to skip it) comes first, and renders
  # the `output` template from that one's `start` and `detail`, or "none"
  # when none qualifies.
  nextOf = entities: start: detail: output: ''
    {% set ns = namespace(start=none, detail=none) %}
    {% for e in ${builtins.toJSON entities} %}
      {% set s = ${start} %}
      {% if s is not none and (ns.start is none or s < ns.start) %}
        {% set ns.start = s %}
        {% set ns.detail = ${detail} %}
      {% endif %}
    {% endfor %}
    {% set start, detail = ns.start, ns.detail %}
    {% if start is none %}none{% else %}${output}{% endif %}
  '';
  # When, as a floorplan tile shows it. It reads now(), so Home Assistant
  # renders it again every minute and the tile keeps up: today, tomorrow,
  # the weekday within the week, else the date; with the time, unless
  # `allDay`.
  whenLabel = live: allDay: ''
    {% set n = now() %}
    {%- set time = ''' if ${allDay} else ' ' ~ start.strftime('%H:%M') %}
    {%- if ${live} %}Live
    {%- elif start <= n %}Now
    {%- elif start.date() == n.date() %}Today{{ time }}
    {%- elif start.date() == (n + timedelta(days=1)).date() %}Tomorrow{{ time }}
    {%- elif (start - n).days < 6 %}{{ start.strftime('%a') }}{{ time }}
    {%- else %}{{ start.day }} {{ start.strftime('%b') }}{{ time }}{% endif %}'';
  calendars = ["calendar.family" "calendar.events" "calendar.calendar" "calendar.home"];
  # Calendars give start_time as local "YYYY-MM-DD HH:MM:SS". An all-day
  # event under way would read "Now" all day and hide what comes next, so
  # those are skipped once started.
  calendarStart = let
    at = "strptime(state_attr(e, 'start_time'), '%Y-%m-%d %H:%M:%S').replace(tzinfo=now().tzinfo)";
  in "${at} if state_attr(e, 'message') and state_attr(e, 'start_time') and not (state_attr(e, 'all_day') and ${at} <= now()) else none";
  # Every Liverpool fixture, from a Remote Calendar (configured in the UI) of
  # https://matchcalendar.football/team/liverpool/liverpool-no-scores.ics;
  # each event is titled "Liverpool v Brighton" and spans the match.
  liverpoolCalendar = "calendar.liverpool";

  # Dashboard file paths - these are relative to the module directory
  moduleDir = ./.;
  # dashboard.yaml holds the button-card templates; its views list is the
  # home view and one view per room in rooms.nix, each included by the file
  # name viewsDir gives it.
  dashboardYaml = pkgs.writeText "home.yaml" (
    builtins.readFile "${moduleDir}/dashboard.yaml"
    + "\nviews:\n"
    + lib.concatMapStrings (file: "  - !include /var/lib/hass/views/${file}.yaml\n")
    (["home"] ++ map (room: "room-${room.path}") rooms)
  );

  roomView = import ./dashboard/room-view.nix {inherit lib;};
  rooms = import ./dashboard/rooms.nix;
  floorplan = import ./dashboard/floorplan {inherit lib pkgs rooms;};
  # Room views are generated from rooms.nix; the home view is hand-written
  # and includes the generated floorplan card and its pop-ups.
  viewsDir = pkgs.linkFarm "hass-dashboard-views" (
    [
      {
        name = "home.yaml";
        path = ./views/home.yaml;
      }
      {
        name = "floorplan-card.yaml";
        path = (pkgs.formats.yaml {}).generate "floorplan-card.yaml" floorplan.homeCard;
      }
      {
        name = "floorplan-popups.yaml";
        path = (pkgs.formats.yaml {}).generate "floorplan-popups.yaml" floorplan.popups;
      }
    ]
    ++ map (view: {
      name = "${view.path}.yaml";
      path = (pkgs.formats.yaml {}).generate "${view.path}.yaml" view;
    }) (map (roomView.mkView floorplan.roomHeaders) rooms)
  );
  icons = import ./dashboard/icons {inherit pkgs;};
  templatesDir = "${moduleDir}/templates";

  # Single source of truth for Lovelace custom modules: each entry pairs a
  # package with its JS entrypoint filename. Order matters — it's the load
  # order delivered to the frontend. `card_mod:` styling comes from the UIX
  # custom component, which registers its own frontend module.
  lovelaceModules = with pkgs.home-assistant-custom-lovelace-modules; [
    {
      pkg = bubble-card;
      js = "bubble-card.js";
    }
    {
      pkg = auto-entities;
      js = "auto-entities.js";
    }
    {
      pkg = button-card;
      js = "button-card.js";
    }
    {
      pkg = pkgs.lovelace-layout-card;
      js = "layout-card.js";
    }
    {
      pkg = pkgs.ha-floorplan;
      js = "floorplan.js";
    }
  ];
in
  # Only define options on all platforms; config only on Linux
  {
    options.local.services.homeAssistant = {
      enable = lib.mkEnableOption "Home Assistant home automation";

      matterServer = {
        enable = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Enable Matter server for Thread/Matter device support";
        };
      };

      dashboard = {
        enable = lib.mkEnableOption "YAML-mode Lovelace dashboard";
      };
    };

    # Warn if enabled on unsupported platform
    config.warnings =
      lib.optional (!isLinux && cfg.enable)
      "local.services.homeAssistant is only supported on NixOS (Linux). This option has no effect on darwin.";
  }
  // lib.optionalAttrs isLinux {
    # NixOS-specific config - these options don't exist on darwin
    config = lib.mkIf cfg.enable {
      # Ensure hass user can access serial devices (for Zigbee USB dongle)
      users.users.hass.extraGroups = ["dialout"];

      # Dashboard file symlinks (conditional on dashboard.enable)
      systemd.tmpfiles.rules = lib.mkIf cfg.dashboard.enable [
        "L+ /var/lib/hass/www/floorplan - - - - ${floorplan.files}"
        "L+ /var/lib/hass/www/fp-icons - - - - ${icons}"
        "L+ /var/lib/hass/views - - - - ${viewsDir}"
        "L+ /var/lib/hass/templates - - - - ${templatesDir}"
      ];

      # A YAML dashboard is re-read only when its file's mtime is newer than
      # HA's cached copy, and every store path has an mtime of 1970, so a
      # symlinked dashboard stays stale until HA restarts. A real copy takes
      # its mtime from each activation; the views and templates it includes
      # are re-read along with it.
      system.activationScripts.hassDashboard = lib.mkIf cfg.dashboard.enable {
        deps = ["users" "groups"];
        text = ''
          rm -f /var/lib/hass/home.yaml
          install -D -m 0644 -o hass -g hass ${dashboardYaml} /var/lib/hass/home.yaml
        '';
      };

      # icloud3 refreshes its event log card and theme with shutil.copy, which
      # carries the Nix store's read-only mode onto the copies, so every later
      # overwrite fails with EACCES. Restoring owner write before each start
      # lets the refresh succeed. Failure is tolerated: preStart failing would
      # stop Home Assistant starting over a cosmetic icloud3 error.
      systemd.services.home-assistant.preStart = lib.mkAfter ''
        for dir in www/icloud3 themes/icloud3_theme; do
          if [ -d "${config.services.home-assistant.configDir}/$dir" ]; then
            chmod -R u+w "${config.services.home-assistant.configDir}/$dir" || true
          fi
        done
      '';

      # Enable Matter server when configured (for Thread/Matter devices)
      local.services.matterServer.enable = cfg.matterServer.enable;

      services = {
        # Zigbee USB dongle configuration
        udev.extraRules = ''
          # Sonoff Zigbee 3.0 USB Dongle Plus - disable autosuspend and set permissions
          SUBSYSTEM=="tty", ATTRS{idVendor}=="10c4", ATTRS{idProduct}=="ea60", MODE="0660", GROUP="dialout", SYMLINK+="zigbee"
          SUBSYSTEM=="usb", ATTRS{idVendor}=="10c4", ATTRS{idProduct}=="ea60", ATTR{power/autosuspend}="-1"
        '';

        # Disable services that interfere with USB serial devices
        brltty.enable = false;

        home-assistant = {
          enable = true;

          # Custom Lovelace modules (derived from lovelaceModules)
          customLovelaceModules = map (m: m.pkg) lovelaceModules;

          # Custom components (HACS-style) - imported from custom-components.nix
          inherit customComponents;

          # Extra Python packages
          extraPackages = python3Packages:
            with python3Packages; [
              isal
              zlib-ng
            ];

          # Extra components from nixpkgs
          extraComponents = [
            "esphome"
            "met"
            "google_translate"
            "calendar"
            "caldav"
            "local_calendar"
            "remote_calendar"
            "radio_browser"
            "light"
            "blueprint"
            "lovelace"
            "tailscale"
            "bluetooth"
            "automation"
            "tplink"
            "nmap_tracker"
            "onvif"
            "hue"
            "apple_tv"
            "weatherkit"
            "webostv"
            "homekit"
            "homekit_controller"
            "zeroconf"
            "tuya"
            "twinkly"
            "mqtt"
            "icloud"
            "systemmonitor"
            "energy"
            "matter"
            "thread"
            "london_underground"
            "glances"
            "uptime_kuma"
            "jellyfin"
            "sonarr"
            "radarr"
            "qbittorrent"
            "yoto"
            # Bluetooth discovery finds these devices nearby and loads their
            # config flows; without the components every flow fails to import.
            "oralb"
            "thermopro"
          ];

          # Main Home Assistant configuration
          config = {
            default_config = {};
            logger = {};
            homeassistant = {
              name = "Home";
              country = "GB";
              radius = 50;
              unit_system = "metric";
              time_zone = "Europe/London";
              internal_url = "https://home.gilberts.one";
              external_url = "https://home.gilberts.one";
            };
            # nginx on this host terminates TLS and forwards X-Forwarded-For;
            # without trusting it every client, including failed logins, is
            # recorded as 127.0.0.1.
            http = {
              use_x_forwarded_for = true;
              trusted_proxies = ["127.0.0.1" "::1"];
            };
            # Sign-in through Pocket ID, alongside the password login. The
            # mobile app signs in at /auth/oidc/device.
            auth_oidc = {
              client_id = "!secret auth_oidc_client_id";
              discovery_url = "https://auth.gilberts.one/.well-known/openid-configuration";
              display_name = "Pocket ID";
              # Pocket ID's group name. Applied only when the sign-in creates
              # a new HA user; linked users keep their existing role.
              roles.admin = "admin";
              # Links a sign-in to the HA user with the same username, so
              # Pocket ID usernames must only be given to that HA user's owner.
              features.automatic_user_linking = true;
            };
            mobile_app = {};
            # Automations notify this group rather than a device, so recipients
            # change here alone.
            notify = [
              {
                platform = "group";
                name = "family";
                services = [{service = "mobile_app_hatchling";}];
              }
            ];
            frontend =
              {
                themes = "!include ${theme}/${theme.pname}.yaml";
              }
              # Dashboard resources load in parallel, unawaited, so an icon
              # drawn before its set registers stays blank. Extra modules
              # load at frontend startup, before any dashboard renders.
              // lib.optionalAttrs cfg.dashboard.enable {
                extra_module_url = ["/local/fp-icons/fp-icons.js?v=${builtins.substring 11 8 "${icons}"}"];
              };

            # Recorder was previously undeclared, so retention ran on HA's
            # defaults and /var/lib/hass reached 3.9GB — 76% of everything worth
            # backing up on this host. Declaring it makes the trade-off visible.
            #
            # purge_keep_days matches the upstream default: the size problem is
            # not how long rows are kept, it is which entities write them.
            # Zigbee link-quality and RSSI sensors update on every mesh poll and
            # have essentially no historical value, so they are excluded rather
            # than shortening history for everything.
            #
            # To find the current worst offenders:
            #   sudo sqlite3 /var/lib/hass/home-assistant_v2.db \
            #     "SELECT m.entity_id, COUNT(*) c FROM states s
            #      JOIN states_meta m ON s.metadata_id = m.metadata_id
            #      GROUP BY m.entity_id ORDER BY c DESC LIMIT 25;"
            recorder = {
              purge_keep_days = 10;
              auto_purge = true;
              # Batch writes; the default of 1s is a commit per state change.
              commit_interval = 5;
              exclude = {
                entity_globs = [
                  "sensor.*_linkquality"
                  "sensor.*_rssi"
                  "sensor.*_last_seen"
                ];
              };
            };

            history = {};
            config = {};
            system_health = {};
            lovelace =
              {
                resource_mode = "yaml";
                # /local is served with a 31-day max-age and every store file
                # has the same mtime, so browsers keep a stale module for a
                # month. The store-path hash in the query string changes the
                # URL exactly when the module changes.
                resources =
                  map (m: {
                    url = "/local/nixos-lovelace-modules/${m.js}?v=${builtins.substring 11 8 "${m.pkg}"}";
                    type = "module";
                  })
                  lovelaceModules
                  # icloud3 copies its event log card into www/icloud3 itself.
                  # It registers the card only when no resource has this URL,
                  # and registering fails while resources are YAML-managed.
                  ++ [
                    {
                      url = "/local/icloud3/icloud3-event-log-card.js";
                      type = "module";
                    }
                  ];
              }
              // lib.optionalAttrs cfg.dashboard.enable {
                dashboards = {
                  lovelace-home = {
                    mode = "yaml";
                    filename = "home.yaml";
                    title = "Fleming Place";
                    icon = "mdi:home-assistant";
                    show_in_sidebar = true;
                    require_admin = false;
                  };
                };
              };
            ffmpeg = {};
            energy = {};
            template = [
              {
                sensor = {
                  name = "Total Turned On Lights Count Template";
                  state = "{{ states.light | rejectattr('attributes.entity_id', 'defined') | selectattr('state', 'eq', 'on') | list | count }}";
                };
              }
              {
                sensor = {
                  name = "Total Active Motion Sensors Count Template";
                  state = "{{ states.binary_sensor | selectattr('attributes.device_class', 'eq', 'motion') |
            selectattr('state', 'eq', 'on') | list | count + states.binary_sensor |
            selectattr('attributes.device_class', 'eq', 'occupancy') | selectattr('state', 'eq', 'on') | list | count
            }}";
                };
              }
              {
                sensor = {
                  name = "Washing Machine Power";
                  unique_id = "washing_machine_power";
                  state = "{{ states('sensor.sonoff_10022b2169_power') }}";
                  unit_of_measurement = "W";
                  device_class = "power";
                  state_class = "measurement";
                };
              }
              # The floorplan's home strip shows when the next of these is;
              # each tile reads one entity, so the earliest is picked here.
              # The state is the start, ISO with its offset; `label` is the
              # tile's short form of it.
              {
                sensor = {
                  name = "Next Event";
                  unique_id = "next_event";
                  state = nextOf calendars calendarStart "none" "{{ start.isoformat() }}";
                  attributes = {
                    message = nextOf calendars calendarStart "state_attr(e, 'message')" "{{ detail }}";
                    label = nextOf calendars calendarStart "state_attr(e, 'all_day')" (whenLabel "false" "detail");
                  };
                };
              }
              {
                sensor = {
                  name = "Next Liverpool Match";
                  unique_id = "next_liverpool_match";
                  state = nextOf [liverpoolCalendar] calendarStart "none" "{{ start.isoformat() }}";
                  attributes = {
                    matchup = nextOf [liverpoolCalendar] calendarStart "state_attr(e, 'message')" "{{ detail }}";
                    # The calendar is on while a match is being played.
                    label = nextOf [liverpoolCalendar] calendarStart "is_state(e, 'on')" (whenLabel "detail" "false");
                  };
                };
              }
              # The floorplan moves people at home from the sofa to bed while
              # this is on.
              {
                binary_sensor = {
                  name = "Bedtime";
                  unique_id = "bedtime";
                  state = "{{ now().hour >= 22 or now().hour < 7 }}";
                };
              }
              {
                sensor = {
                  name = "Total Media Players Playing Template";
                  state = "{{ states.media_player | selectattr('state', 'eq', 'playing') | list | count }}";
                };
              }
              {
                light = [
                  {
                    name = "Darren Switch";
                    unique_id = "darren_switch_light";
                    state = "{{ is_state('switch.darren_switch', 'on') }}";
                    turn_on.action = "switch.turn_on";
                    turn_on.target.entity_id = "switch.darren_switch";
                    turn_off.action = "switch.turn_off";
                    turn_off.target.entity_id = "switch.darren_switch";
                  }
                  {
                    name = "Lorraine Switch";
                    unique_id = "lorraine_switch_light";
                    state = "{{ is_state('switch.lorraine_switch', 'on') }}";
                    turn_on.action = "switch.turn_on";
                    turn_on.target.entity_id = "switch.lorraine_switch";
                    turn_off.action = "switch.turn_off";
                    turn_off.target.entity_id = "switch.lorraine_switch";
                  }
                  {
                    name = "Fairy Lights";
                    unique_id = "fairy_lights_light";
                    state = "{{ is_state('switch.fairy_lights', 'on') }}";
                    turn_on.action = "switch.turn_on";
                    turn_on.target.entity_id = "switch.fairy_lights";
                    turn_off.action = "switch.turn_off";
                    turn_off.target.entity_id = "switch.fairy_lights";
                  }
                ];
              }
              {sensor = floorplan.widgetSensors ++ floorplan.widgetHome ++ [floorplan.offlineTemplate];}
            ];
            group = {
              hallway_lights = {
                name = "Hallway Lights";
                entities = [
                  "light.door"
                  "light.hallway"
                ];
              };
              living_room_lights = {
                name = "Living Room Lights";
                entities = [
                  "light.living_room"
                  "light.dining_room"
                  "light.kajplats_e27_ws_g95_clear_806lm"
                ];
              };
              kitchen_lights = {
                name = "Kitchen Lights";
                entities = [
                  "light.kitchen"
                  "light.kitchen_sink"
                  "light.kitchen_2"
                ];
              };
              bathroom_lights = {
                name = "Bathroom Lights";
                entities = [
                  "light.bath"
                  "light.bathroom_sink"
                  "light.toilet"
                ];
              };
              bedroom_lights = {
                name = "Bedroom Lights";
                entities = [
                  "light.above_bed"
                  "light.bedroom"
                  "light.darren_switch"
                  "light.lorraine_switch"
                ];
              };
              girls_room_lights = {
                name = "Girls' Room Lights";
                entities = [
                  "light.girls_room"
                  "light.fairy_lights"
                ];
              };
            };
            scene = {};
            input_boolean = {
              outdoor_lights = {
                name = "Outdoor Lights";
                icon = "mdi:string-lights";
              };
            };
            # Each counts down from the last motion (or button press, door opening)
            # in its room; the matching automation turns the lights off when it
            # finishes. restore keeps a running or paused countdown across HA
            # restarts so the lights are not left on.
            timer = {
              bathroom_lights = {
                name = "Bathroom lights off";
                icon = "mdi:timer-outline";
                duration = "00:05:00";
                restore = true;
              };
              hallway_lights = {
                name = "Hallway lights off";
                icon = "mdi:timer-outline";
                duration = "00:01:00";
                restore = true;
              };
              living_room_lights = {
                name = "Living room lights off";
                icon = "mdi:timer-outline";
                duration = "00:05:00";
                restore = true;
              };
            };
            script = {
              robynnes_playlist = {
                alias = "Robynnes Playlist";
                icon = "mdi:account-music";
                sequence = [
                  {
                    action = "media_player.play_media";
                    target.entity_id = "media_player.living_room";
                    data = {
                      media_content_id = "https://music.apple.com/gb/playlist/robynnes/pl.u-vxJXsWbo9Pl";
                      media_content_type = "url";
                    };
                  }
                  {delay.seconds = 3;}
                  {
                    action = "remote.send_command";
                    target.entity_id = "remote.living_room";
                    data = {
                      command = ["right" "select"];
                      delay_secs = 1;
                    };
                  }
                ];
              };
              play_media = {
                alias = "Play Media";
                icon = "mdi:video";
                fields = {
                  media_url = {
                    description = "URL of media to play";
                    example = "https://example.com/video.mp4";
                  };
                };
                sequence = [
                  {
                    action = "media_player.play_media";
                    target.entity_id = "media_player.living_room";
                    data = {
                      media_content_id = "{{ media_url }}";
                      media_content_type = "url";
                    };
                  }
                  {delay.seconds = 5;}
                  {
                    action = "remote.send_command";
                    target.entity_id = "remote.living_room";
                    data = {
                      command = "select";
                      delay_secs = 0.4;
                    };
                  }
                ];
              };
            };

            # Automations - imported from automations.nix
            "automation manual" = automations;
          };
        };
      };
    };
  }
