# Ranch entry and kitchen

The front door is the ranch's only exterior door. Its open leaf was already excluded
from collision. The player walked on the slab at 0 m and encountered an 11 cm
stoop on exit (9 cm above the approach). Floor snapping doesn't step up a riser.
The walkway, stoop, threshold and finished floors now meet at +2 cm. The rug and
its border are decorative.

The old east opening at x 8–10 ran behind the fridge and range. The new opening
at x 5.85–7.45 leaves solid wall behind the kitchen. The west opening now lines
up with the passage beside the sofa. I moved the dining table forward, cut the
range out of the cabinet run and added turning space at the foot of both beds.
Equipment and hotspots stayed in place.

The rebuilt GLB cleared a 0.56 m wide, 1.8 m high sweep at the entry, both hall
approaches, along the hall and through the four rear openings. This checks house
geometry only. Godot import, screenshots and both test runs are pending engine access.

# Phase 2b commercial models

All changes are additive. No existing model parts were renamed, moved or resized.
The inventories below come from the exported GLB node names. Triangle counts include
repeated mesh instances. Filtered builds, Sculta previews and bounds checks are complete.
Godot import, screenshots and regression tests remain pending.

## Restaurant

All restaurant nodes are new. The outside front-left floor corner is (0, 0, 0).
The 10.4 x 8.4 m footprint gives 10 x 8 m clear inside the 0.2 m walls. The back
wall starts at y 8.2. Place the separate cooler at (6, 4.4, 0) in Sculta coordinates.
The ladder is the only equipment in the reserved area beside it. Its deck spans
x 8.55 to 9.35 and y 6.1 to 7.1 at z 1.3. The left side opens toward the cooler.

restaurant.gd swings rb_back_door outward by 100 degrees on its exported left
hinge at (1, 0, 0). Keep rb_rollup and rb_kitchen_doors closed. The script supplies
floor and stair collision. Skip mesh collision for rb_platform_ladder, rb_drains
and rb_mats. The four room lights now line up with rb_lights. Check stair ascent
and door clearance in Godot, especially the transition from the ramp to the treads.

## Inventory

Load each base name and its underscore suffixes together at their shared origin.
The seven new bases are item_evap_fan_motor, item_defrost_timer, item_coil_cleaner,
item_thermistor, item_torch_kit, item_nitrogen and item_brazing_rod. Include
item_defrost_timer_dial with its case and item_nitrogen_regulator with the bottle.
The brush, wand, motor bracket, rotor and torch components are part of their base meshes.
The combined preview overlaps inventory objects by design. Separate previews were checked.

## Walk-in

The five additions are wic_defrost_timer, wic_defrost_timer_dial, wic_cond_coil,
wic_disconnect and wic_disconnect_handle. The timer sits at x 2.32 and z 1.48.
Keep the dial's exported pivot and rotate around Godot Z. The rear coil spans
the existing cleaning hotspot and takes the dirt material override. The original
internal fins remain in wic_condensing_unit. walkin_unit.gd moves the red handle
between Godot Y 2.656 and 2.584 with disconnect_on. Its hotspot is on the +X face.

## restaurant_backroom.glb (32 parts, 59174 triangles)

```
rb_alley
rb_back_door
rb_ceiling
rb_conduit
rb_crates
rb_desk
rb_drains
rb_dry_storage
rb_dumpster
rb_extinguisher
rb_facing
rb_floor
rb_frames
rb_gas_meter
rb_grease_bin
rb_hand_sink
rb_kitchen_doors
rb_lights
rb_mats
rb_mop_sink
rb_panel
rb_platform_ladder
rb_prep_tables
rb_racks
rb_rollup
rb_roof
rb_sign
rb_sink3
rb_trash
rb_wallpack
rb_walls
rb_water_heater
```

## items.glb (72 parts, 78508 triangles)

```
item_brazing_rod
item_cap_35_5
item_cap_35_5_band
item_cap_35_5_insulators
item_cap_35_5_label
item_cap_35_5_marks
item_cap_35_5_stripes
item_cap_35_5_tabs
item_cap_40_5
item_cap_40_5_band
item_cap_40_5_insulators
item_cap_40_5_label
item_cap_40_5_marks
item_cap_40_5_stripes
item_cap_40_5_tabs
item_cap_45_5
item_cap_45_5_band
item_cap_45_5_insulators
item_cap_45_5_label
item_cap_45_5_marks
item_cap_45_5_stripes
item_cap_45_5_tabs
item_coil_cleaner
item_contactor
item_contactor_coil
item_contactor_housing
item_contactor_screws
item_contactor_tag
item_contactor_terminals
item_cylinder_410a
item_cylinder_454b
item_cylinder_454b_band
item_defrost_sensor
item_defrost_timer
item_defrost_timer_dial
item_emery_cloth
item_evap_fan_motor
item_filter_16x25
item_filter_16x25_grid
item_filter_16x25_media
item_filter_16x25_print
item_flame_sensor
item_igniter
item_micron_gauge
item_micron_gauge_screen
item_nitrile_gloves
item_nitrogen
item_nitrogen_regulator
item_recovery_machine
item_recovery_machine_controls
item_recovery_machine_gauges
item_recovery_tank
item_recovery_tank_top
item_scale
item_scale_display
item_tape_foil
item_tape_foil_core
item_thermistor
item_thermostat
item_thermostat_buttons
item_thermostat_print
item_thermostat_screen
item_thermostat_trim
item_torch_kit
item_vacuum_pump
item_vacuum_pump_sight_glass
item_valve_core
item_valve_core_pin
item_valve_core_seal
item_valve_core_tin
item_valve_core_tool
item_valve_core_tool_shaft
```

## walkin_cooler.glb (33 parts, 53812 triangles)

```
wic_compressor
wic_cond_coil
wic_cond_fan
wic_condensing_unit
wic_crates
wic_cu_cap
wic_cu_contactor
wic_cu_panel
wic_defrost_timer
wic_defrost_timer_dial
wic_disconnect
wic_disconnect_handle
wic_door
wic_door_frame
wic_drain_line
wic_evap_coil
wic_evap_fan_1
wic_evap_fan_2
wic_evap_fans
wic_evaporator
wic_floor
wic_lineset
wic_panels
wic_receiver
wic_service_valves
wic_shelves
wic_sight_glass
wic_stock
wic_strip_curtain
wic_thermometer
wic_trim
wic_tstat
wic_tstat_screen
```
