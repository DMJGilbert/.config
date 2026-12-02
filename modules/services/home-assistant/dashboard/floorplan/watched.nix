# Devices the floorplan watches for dropping off their network. While one's
# entity is in `offlineStates`, a warning pin stands where it is on the home
# view, and the home strip's offline tile counts it.
#
# Every light and switch marker in fixtures.nix `focus` is watched at its
# marker's spot. `behind` swaps a marker's entity for the one that goes
# unavailable with the device: a template light reads off, never
# unavailable, when the switch under it drops.
#
# `devices` are the rest. Each `entity` must go unavailable with the device:
# a button's battery, not its event entities, which read unknown until first
# pressed. A device stands on the floor under `at` [x y height] cm in
# geometry.nix's reference frame, like a marker, or round its `room`'s
# centre, spread apart from the room's others.
{
  offlineStates = ["unavailable" "unknown"];

  behind = {
    "light.darren_switch" = "switch.darren_switch";
    "light.lorraine_switch" = "switch.lorraine_switch";
    "light.fairy_lights" = "switch.fairy_lights";
  };

  devices = [
    # On the hallway floor inside the front door (geometry.nix openings).
    {
      entity = "binary_sensor.myggbett_door_window_sensor_door";
      at = [265 735 0];
    }
    {
      entity = "binary_sensor.hallway_motion_sensor_occupancy";
      room = "hallway";
    }
    {
      entity = "sensor.hallway_temp_sensor_temperature";
      room = "hallway";
    }
    {
      entity = "binary_sensor.living_room_motion_sensor_occupancy";
      room = "living_room";
    }
    # BILRESA scroll wheel.
    {
      entity = "sensor.bilresa_scroll_wheel_battery";
      room = "living_room";
    }
    # ALPSTUGA air quality monitor.
    {
      entity = "sensor.alpstuga_air_quality_monitor_temperature";
      room = "bedroom";
    }
    {
      entity = "sensor.bathroom_bathroom_sensor_temperature";
      room = "bathroom";
    }
    # BILRESA dual button, which switches the bathroom lights.
    {
      entity = "sensor.bathroom_buttons_battery";
      room = "bathroom";
    }
    {
      entity = "binary_sensor.bathroom_motion_sensor_occupancy";
      room = "bathroom";
    }
    {
      entity = "sensor.girls_room_temp_sensor_temperature";
      room = "girls_room";
    }
  ];
}
