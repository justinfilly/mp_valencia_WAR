// =====================================================================
//  WAR build: 1.0.17
//  WAR - Stage 2: Deliver the power cells  (port of BO4 mission_ctf.gsc)
//
//  Radiant:
//    trigger_radius  targetname war_battery_pickup_trigger   (one per cell, 2 recommended)
//        Ctrl+K -> a script_model (the visible cell). target/targetname and
//        linkto/linkname both work; if nothing is linked, the closest
//        script_model within 128 units of the trigger is used.
//    trigger_radius  targetname war_battery_deposit_trigger  (one or more delivery points)
//    Either trigger can instead be a script_struct with the same targetname
//    (optional KVPs radius / height; defaults 48/64 pickup, 96/96 deposit).
//        target -> optional script_model / brushmodel visuals
//
//  Cells are registered as the defenders' flag (only attackers can carry
//  them), so attackers get the take/capture waypoint and defenders get defend.
//  Attackers pick a cell up by walking over it, carry it to any deposit
//  trigger. If the carrier dies the cell drops; a dropped cell returns
//  to its start after scr_war_battery_reset_time seconds.
//
//  Dvars:
//    scr_war_cells_per_deposit   cells each delivery point needs before it
//                                closes (default 1)
//
//  Every delivery point must be filled before the stage is complete. A full
//  delivery point hides its marker and stops accepting cells. You need at
//  least (delivery points x cells per deposit) pickup triggers.
//    scr_war_battery_reset_time  seconds before a dropped cell resets (default 30)
// =====================================================================

#using scripts\shared\gameobjects_shared;
#using scripts\shared\util_shared;

#using scripts\mp\war\war_util;

#insert scripts\shared\shared.gsh;

#precache( "objective", "allies_flag" );
#precache( "objective", "axis_flag" );
#precache( "objective", "allies_base" );
#precache( "objective", "axis_base" );

#namespace war_ctf;

function start()
{
	level endon( "war_stage_over" );
	level endon( "game_ended" );

	level.war_batteries = [];
	level.war_deposits = [];
	level.war_cells_delivered = 0;

	reset_time = war_util::dvar_float( "scr_war_battery_reset_time", 30 );

	pickup_triggers = war_util::get_war_triggers( "war_battery_pickup_trigger", 48, 64 );
	deposit_triggers = war_util::get_war_triggers( "war_battery_deposit_trigger", 96, 96 );

	if ( !pickup_triggers.size || !deposit_triggers.size )
	{
		war_util::map_error( "Stage 2 needs war_battery_pickup_trigger AND war_battery_deposit_trigger triggers - stage skipped" );
		wait 1;
		level notify( "war_mission_complete" );
		return;
	}

	level.war_cells_per_deposit = war_util::dvar_int( "scr_war_cells_per_deposit", 1 );
	if ( level.war_cells_per_deposit < 1 )
		level.war_cells_per_deposit = 1;

	// every delivery point must be filled
	level.war_cells_needed = deposit_triggers.size * level.war_cells_per_deposit;

	if ( pickup_triggers.size < level.war_cells_needed )
	{
		war_util::map_error( "Stage 2 has " + deposit_triggers.size + " delivery points x " + level.war_cells_per_deposit
		                   + " cells but only " + pickup_triggers.size + " power cells - add more cells" );

		// still playable: spread the cells we have across the delivery points
		level.war_cells_needed = pickup_triggers.size;
	}

	// --- power cells (carry objects owned by the attackers) ---
	used_models = [];

	for ( i = 0; i < pickup_triggers.size; i++ )
	{
		battery = create_battery( pickup_triggers[i], reset_time, used_models );

		foreach ( v in battery.visuals )
			used_models[ used_models.size ] = v;

		battery.batteryIndex = i + 1;
		level.war_batteries[ level.war_batteries.size ] = battery;
	}

	// --- delivery points (markers only - delivery is detected by script) ---
	foreach ( trig in deposit_triggers )
	{
		visuals = get_visuals( trig );
		deposit = gameobjects::create_use_object( game["defenders"], trig, visuals, ( 0, 0, 0 ), istring( game["defenders"] + "_base" ) );
		deposit gameobjects::allow_use( "none" );
		deposit gameobjects::set_visible_team( "any" );
		deposit gameobjects::set_model_visibility( true );
		deposit.war_trigger = trig;
		deposit.war_filled = 0;
		deposit.war_capacity = level.war_cells_per_deposit;
		deposit.war_complete = false;
		deposit.war_index = level.war_deposits.size + 1;
		level.war_deposits[ level.war_deposits.size ] = deposit;
	}

	war_util::hud_set_progress( "CELLS DELIVERED (OF " + level.war_cells_needed + "):", 0 );

	level thread watch_deposits();
}

// Visuals linked with target -> targetname (Ctrl+K "connect").
// Used for deposit points (optional visuals).
function get_visuals( trigger )
{
	visuals = [];

	if ( !isdefined( trigger.target ) )
		return visuals;

	targets = GetEntArray( trigger.target, "targetname" );
	best = get_closest_ent( targets, trigger.origin, undefined );

	if ( isdefined( best ) )
		visuals[0] = best;

	return visuals;
}

// The cell model for a pickup trigger. Tries, in order:
//   1. trigger target       -> model targetname
//   2. trigger linkto       -> model linkname        (BO3 Radiant Ctrl+K link)
//   3. trigger script_linkto -> model script_linkname
//   4. the closest script_model within 128 units of the trigger
function get_cell_visuals( trigger, used )
{
	visuals = get_visuals( trigger );
	if ( visuals.size )
		return visuals;

	models = GetEntArray( "script_model", "classname" );
	candidates = [];

	foreach ( model in models )
	{
		if ( is_used( used, model ) )
			continue;

		if ( isdefined( trigger.war_linkto ) && isdefined( model.linkname ) && model.linkname == trigger.war_linkto )
			candidates[ candidates.size ] = model;
		else if ( isdefined( trigger.linkto ) && isdefined( model.linkname ) && model.linkname == trigger.linkto )
			candidates[ candidates.size ] = model;
		else if ( isdefined( trigger.script_linkto ) && isdefined( model.script_linkname ) && model.script_linkname == trigger.script_linkto )
			candidates[ candidates.size ] = model;
	}

	best = get_closest_ent( candidates, trigger.origin, undefined );

	if ( !isdefined( best ) )
	{
		// nothing linked - take the nearest free script_model under/near the trigger
		free_models = [];
		foreach ( model in models )
		{
			if ( is_used( used, model ) )
				continue;

			if ( isdefined( model.targetname ) && model.targetname == "war_escort_van" )
				continue;

			free_models[ free_models.size ] = model;
		}

		best = get_closest_ent( free_models, trigger.origin, 128 );
	}

	if ( isdefined( best ) )
		visuals[0] = best;

	return visuals;
}

function get_closest_ent( ents, origin, max_dist )
{
	best = undefined;
	best_dist = undefined;

	if ( isdefined( max_dist ) )
		best_dist = max_dist * max_dist;

	foreach ( ent in ents )
	{
		if ( !isdefined( ent ) )
			continue;

		dist = DistanceSquared( ent.origin, origin );
		if ( !isdefined( best_dist ) || dist <= best_dist )
		{
			best = ent;
			best_dist = dist;
		}
	}

	return best;
}

function is_used( used, ent )
{
	foreach ( u in used )
	{
		if ( u == ent )
			return true;
	}

	return false;
}

function create_battery( trigger, reset_time, used )
{
	visuals = get_cell_visuals( trigger, used );

	if ( !visuals.size )
	{
		war_util::map_error( "Power cell trigger at " + trigger.origin + " has no linked or nearby script_model - using an invisible cell" );
		model = Spawn( "script_model", trigger.origin );
		model SetModel( "tag_origin" );
		visuals[0] = model;
	}

	// The cell is registered as the DEFENDERS' flag that only the enemy
	// (attackers) can carry. That way the stock flag waypoint tells
	// attackers to take it and tells defenders to defend it.
	battery = gameobjects::create_carry_object( game["defenders"], trigger, visuals, ( 0, 0, 0 ), istring( game["defenders"] + "_flag" ) );
	battery gameobjects::allow_carry( "enemy" );           // attackers only
	battery gameobjects::set_visible_team( "any" );
	battery gameobjects::set_model_visibility( true );

	battery.allowWeapons = true;                           // carrier can still shoot
	battery.war_delivered = false;

	if ( reset_time > 0 )
		battery.autoResetTime = reset_time;

	battery.onPickup = &on_pickup;
	battery.onDrop   = &on_drop;
	battery.onReset  = &on_reset;

	return battery;
}

function on_pickup( player )
{
	if ( !isdefined( player ) )
		return;

	player.war_cell = self;

	war_util::announce( "^2" + player.name + " has a power cell!", "^1Enemy has a power cell!" );
	war_util::score_event( player, "flag_grab", "ctf_flag_grab" );
}

function on_drop( player )
{
	if ( isdefined( player ) )
		player.war_cell = undefined;

	if ( self.war_delivered )
		return;

	war_util::announce_small( "^1Power cell dropped!", "^2Power cell dropped!" );
}

function on_reset()
{
	if ( self.war_delivered )
		return;

	war_util::announce_small( "Power cell returned to its start", "Power cell returned to its start" );
}

function watch_deposits()
{
	level endon( "war_stage_over" );
	level endon( "game_ended" );

	while ( true )
	{
		foreach ( battery in level.war_batteries )
		{
			if ( battery.war_delivered )
				continue;

			carrier = battery.carrier;
			if ( !war_util::is_valid_player( carrier, game["attackers"] ) )
				continue;

			foreach ( deposit in level.war_deposits )
			{
				if ( !( carrier IsTouching( deposit.war_trigger ) ) )
					continue;

				if ( deposit.war_complete )
				{
					carrier thread tell_deposit_full();
					continue;
				}

				deliver( battery, carrier, deposit );
				break;
			}
		}

		wait 0.1;
	}
}

// throttled "this point is done" message for a carrier standing in a full deposit
function tell_deposit_full()
{
	if ( isdefined( self.war_full_msg_time ) && GetTime() < self.war_full_msg_time )
		return;

	self.war_full_msg_time = GetTime() + 3000;
	self IPrintLnBold( "^3This delivery point is complete - take the cell to the other one" );
}

function deliver( battery, player, deposit )
{
	battery.war_delivered = true;

	battery gameobjects::return_home();
	battery gameobjects::allow_carry( "none" );
	battery gameobjects::set_visible_team( "none" );
	battery gameobjects::set_model_visibility( false );

	player.war_cell = undefined;

	level.war_cells_delivered++;
	deposit.war_filled++;

	war_util::score_event( player, "flag_capture", "ctf_flag_capture", "capture" );
	war_util::add_capture_stat( player );
	war_util::hud_set_progress_value( level.war_cells_delivered );

	// close the delivery point once it has all its cells
	if ( deposit.war_filled >= deposit.war_capacity )
	{
		deposit.war_complete = true;
		deposit gameobjects::set_visible_team( "none" );
	}

	open_points = 0;
	foreach ( d in level.war_deposits )
	{
		if ( !d.war_complete )
			open_points++;
	}

	if ( level.war_cells_delivered >= level.war_cells_needed || open_points == 0 )
	{
		level notify( "war_mission_complete" );
		return;
	}

	war_util::announce( "^2Power cell delivered! (" + level.war_cells_delivered + "/" + level.war_cells_needed + ") - " + open_points + " delivery point(s) left",
	                    "^1Power cell delivered! (" + level.war_cells_delivered + "/" + level.war_cells_needed + ") - " + open_points + " delivery point(s) left to defend" );
}

function cleanup()
{
	if ( isdefined( level.war_batteries ) )
	{
		foreach ( battery in level.war_batteries )
		{
			if ( !isdefined( battery ) )
				continue;

			battery.war_delivered = true;   // silence the reset callback

			if ( isdefined( battery.carrier ) )
				battery gameobjects::return_home();

			battery gameobjects::allow_carry( "none" );
			battery gameobjects::set_visible_team( "none" );
			battery gameobjects::set_model_visibility( false );
			battery gameobjects::disable_object();
		}
	}

	if ( isdefined( level.war_deposits ) )
	{
		foreach ( deposit in level.war_deposits )
		{
			if ( !isdefined( deposit ) )
				continue;

			deposit gameobjects::allow_use( "none" );
			deposit gameobjects::set_visible_team( "none" );
			deposit gameobjects::disable_object();
		}
	}
}
