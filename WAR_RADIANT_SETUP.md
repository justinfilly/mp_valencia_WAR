# WAR v1.0.17 for mp_valencia — Radiant setup (Black Ops 3 Mod Tools)

See INSTALL_AND_RUN.txt for installing and running the mod. This file covers only what to place in the map.

## 2. General Radiant rules

* Leave **script_gameobjectname** blank on every WAR entity. If you fill it in, BO3 deletes entities that aren't flagged for the gametype being played.
* Add KVPs in the Entity Info window (N key), using the key/value boxes.
* **script_struct** = Entity Browser → `script_struct`. **script_model** = Entity Browser → `script_model`, then pick the model.
* For **trigger_radius**, set `radius` and `height` KVPs (for example radius 300, height 128). Place its origin on the floor.
* Use the **Z** axis to set every struct's facing (angles). Spawns face their yaw.

## 3. Spawns (all 3 stages)

Keep the stock `mp_tdm_spawn`, `mp_tdm_spawn_allies_start`, `mp_tdm_spawn_axis_start` and `mp_global_intermission` entities from the template. WAR uses them for map bounds and as a fallback.

For each stage, place **script_structs** (8–12 per team per stage is a good number):

| targetname | Use |
|---|---|
| `war_spawn_attacker_1` | Attackers during stage 1 |
| `war_spawn_defender_1` | Defenders during stage 1 |
| `war_spawn_attacker_2` | Attackers during stage 2 |
| `war_spawn_defender_2` | Defenders during stage 2 |
| `war_spawn_attacker_3` | Attackers during stage 3 |
| `war_spawn_defender_3` | Defenders during stage 3 |

* Rotate each struct so it faces the action.
* Lift each struct a few units off the floor.
* As the stages advance, move both teams' spawns forward through the map.
* If a stage has no structs, the previous stage's spawns are used, then TDM spawns.

Attackers are **axis** by default. Use `scr_war_attackers allies` to swap.

## Triggers can be script_structs instead

Every WAR trigger (`war_koth_trigger`, `war_battery_pickup_trigger`, `war_battery_deposit_trigger`) can be a plain **script_struct** with the same `targetname` instead of a `trigger_radius`. The script creates the trigger in game at the struct's position.

To set the size, add two KVPs to the struct: `radius` and `height`. Defaults are 256/128 for the zone, 48/64 for a cell and 96/96 for a deposit.

Use this if your `trigger_radius` entities aren't showing up in game. The load check counts both kinds.

## 4. Stage 1 — Capture the zone

1. Place a **trigger_radius**, then set:
   * `targetname` = `war_koth_trigger`
   * `radius` = for example `256`, `height` = for example `128`
2. *(Optional)* Place a **script_origin** at the zone center with `targetname` = `war_koth_center`. This controls where the waypoint sits. Without it, the waypoint uses the trigger origin.
3. *(Optional)* Add edge marker FX. Place **script_structs** around the zone's edge, about every 64–96 units, with `targetname` = `war_koth_fx`.
   * Rotate them so the marker points the way you want.
   * Add `script_noteworthy` = `window` to any struct that sits in a window or doorway.
4. *(Optional)* Add zone visuals. Give a script_model/brushmodel a targetname such as `war_koth_visual`, then set the trigger's `target` = `war_koth_visual` (select the trigger, then the model, and press **Ctrl+K**).

Attackers stand in the zone to capture it (45 s by default). With both teams inside, the capture is contested and paused, and progress is kept. With only defenders inside, progress drains back down.

## 5. Stage 2 — Deliver the power cells

For each power cell (2 recommended):

1. Place a **script_model** for the cell (any small crate/battery model) and give it a unique `targetname`, for example `war_cell_model_1`.
2. Place a **trigger_radius** on top of it:
   * `targetname` = `war_battery_pickup_trigger`
   * `radius` = `48`, `height` = `64`
3. Select the trigger, then the model, and press **Ctrl+K**. That sets the trigger's `target` to the model.

For each delivery point (1 or more):

4. Place a **trigger_radius**:
   * `targetname` = `war_battery_deposit_trigger`
   * `radius` = `96`, `height` = `96`
5. *(Optional)* Ctrl+K it to a script_model/brushmodel for a visual marker.

Attackers walk over a cell to pick it up and carry it into a delivery trigger. If the carrier dies, the cell drops and returns to its start after 30 s.

Each delivery point takes **one** cell (`scr_war_cells_per_deposit`), then closes and its marker disappears. The stage is complete when **every** delivery point is filled. Place at least as many cells as delivery points: 2 cells and 2 delivery points is the standard setup.

## 6. Stage 3 — Escort the van

1. **Van:** place a **script_model**, choose a van xmodel (search the Model Browser for `van`), and set:
   * `targetname` = `war_escort_van`
   * The front of the van should point along the model's +X axis. If it drives sideways or backwards, set `scr_war_van_yaw_offset` to `90`, `-90` or `180`.
   * Make sure the model has collision; otherwise defenders can't shoot it.
2. *(Optional)* **Van clip:** build a player-clip brush around the van, select it, right-click → **script → brushmodel**, and set `targetname` = `war_escort_van_clip`. Build it around the van where it sits in Radiant. It's linked to the van before the van moves.
3. **Path:** place **script_structs** along the route on the ground:
   * First node: `targetname` = `war_escort_path_start`
   * Select the start node, then the next node, and press **Ctrl+K**. Then select that node and the one after it, and press **Ctrl+K** again. Keep chaining to the last node.
   * The **last node is the goal**. No extra trigger is needed.
   * Put a node at every corner. The van drives in straight lines between nodes and turns toward the next one.
   * Keep the route wide enough for the van, and give it gentle slopes only. The van follows each node's height.

You can place the van anywhere. It snaps to `war_escort_path_start` when stage 3 begins.

## 7. Gates (optional, like the BO4 prototype)

Gates open (drop) when a stage begins:

| targetname | Opens when |
|---|---|
| `war_gate_1` | Stage 1 starts (blocks spawn rooms during prematch) |
| `war_gate_2` | Stage 2 starts |
| `war_gate_3` | Stage 3 starts |

Make each gate a **script_brushmodel** (or script_model). Optional KVPs:

* `script_int` = drop distance (default 500)
* `script_float` = move time (default 1.5)

You can use several pieces with the same targetname.

## 8. Compile and test

Follow INSTALL_AND_RUN.txt: build the map, build the `war` mod, load the mod, and play mp_valencia in **Team Deathmatch**. The on-screen load check lists every WAR entity it found.
4. Bots help with testing: `set bot_maxAllies 3; set bot_maxAxis 3`. Bots won't play the objectives.

## 9. Tuning dvars (console or server cfg, set before the map loads)

| Dvar | Default | Meaning |
|---|---|---|
| scr_war_attackers | axis | Attacking team |
| scr_war_boots_on_ground | 1 | 1 = no thrust jump / boost / wall run |
| scr_war_stage1_time / 2 / 3 | 300 / 300 / 360 | Stage time limit (s) |
| scr_war_stage1_tickets / 2 / 3 | 75 | Attacker tickets per stage |
| scr_war_ticket_death_cost | 1 | Tickets lost per attacker death |
| scr_war_ticket_drain_time | 0 | Seconds between ticket drains (0 = off) |
| scr_war_ticket_drain_amount | 1 | Tickets per drain |
| scr_war_play_all_stages | 0 | 1 = keep playing after a failed stage |
| scr_war_transition_time | 6 | Pause between stages (s) |
| scr_war_koth_capture_time | 45 | Zone capture time (s) |
| scr_war_koth_decay_rate | 1 | Drain speed with only defenders in the zone (1 = capture speed) |
| scr_war_koth_idle_decay | 0 | Drain speed with nobody in the zone (0 = hold) |
| scr_war_koth_player_bonus | 0 | Extra capture speed per extra attacker (0.25 = +25%) |
| scr_war_cells_per_deposit | 1 | Cells each delivery point needs before it closes |
| scr_war_battery_reset_time | 30 | Dropped cell reset time (s) |
| scr_war_van_speed | 80 | Van speed (units/s) |
| scr_war_van_radius | 250 | Escort radius |
| scr_war_van_min_players | 1 | Attackers needed to move the van |
| scr_war_van_player_bonus | 0 | Extra speed per extra escort (0.1 = +10%) |
| scr_war_van_contest | 0 | 1 = defenders near the van stop it |
| scr_war_van_health | 2500 | Damage to disable it (0 = can't be disabled) |
| scr_war_van_disable_time | 10 | Seconds disabled |
| scr_war_van_yaw_offset | 0 | Rotate the van model if it faces the wrong way |

## 10. If something doesn't link or compile

* **Unknown objective** (`hardpoint`, `allies_flag`, `axis_flag`, `allies_base`, `axis_base`, `escort_robot`, `escort_goal`): open `share\raw\scripts\mp\gametypes\koth.gsc`, `ctf.gsc` and `escort.gsc` in your BO3 folder and copy the exact objective names they use. Put them in the `#precache( "objective", ... )` line and the matching `istring( ... )` call.
* **fx not found** for `ui/fx_koth_marker_*`: delete those 8 `fx,` lines from `mods\war\zone_source\mp_mod.zone`. The edge markers will just not show.
