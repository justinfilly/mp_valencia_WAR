// =====================================================================
//  WAR build: 1.0.17
//  WAR - Stage 1: Capture the zone  (port of BO4 mission_koth.gsc)
//
//  Radiant:
//    trigger_radius   targetname war_koth_trigger   (the capture zone)
//      - OR a script_struct with targetname war_koth_trigger (+ optional
//        KVPs radius / height, default 256 / 128); the trigger is spawned in script
//    script_origin    targetname war_koth_center    (optional - waypoint position)
//    script_struct    targetname war_koth_fx        (optional - edge marker FX,
//                     script_noteworthy "window" = window marker variant)
//                     Colours: white = empty, blue = allies on point,
//                     orange = axis on point, contested = both.
//    Any script_model/brushmodel the trigger targets is treated as zone visuals.
//
//  Capture rules (handled by this script, not the stock gameobject):
//    only attackers in zone  -> progress goes up
//    both teams in zone      -> contested, progress paused (kept)
//    only defenders in zone  -> progress drains back down
//    nobody in zone          -> progress holds (or drains, see idle decay)
//
//  Dvars:
//    scr_war_koth_capture_time   seconds of uncontested capture (default 45)
//    scr_war_koth_decay_rate     drain speed with only defenders in the zone,
//                                1 = same speed as capturing (default 1)
//    scr_war_koth_idle_decay     drain speed with nobody in the zone (default 0 = hold)
//    scr_war_koth_player_bonus   extra capture speed per extra attacker, 0.25 = +25% (default 0)
// =====================================================================

#using scripts\codescripts\struct;

#using scripts\shared\gameobjects_shared;
#using scripts\shared\util_shared;

#using scripts\mp\war\war_util;

#insert scripts\shared\shared.gsh;

#precache( "objective", "hardpoint" );

#precache( "fx", "ui/fx_koth_marker_neutral" );
#precache( "fx", "ui/fx_koth_marker_blue" );
#precache( "fx", "ui/fx_koth_marker_orng" );
#precache( "fx", "ui/fx_koth_marker_contested" );
#precache( "fx", "ui/fx_koth_marker_neutral_window" );
#precache( "fx", "ui/fx_koth_marker_blue_window" );
#precache( "fx", "ui/fx_koth_marker_orng_window" );
#precache( "fx", "ui/fx_koth_marker_contested_window" );

#namespace war_koth;

function start()
{
	level endon( "war_stage_over" );
	level endon( "game_ended" );

	level.war_koth_capture_time = war_util::dvar_float( "scr_war_koth_capture_time", 45 );
	level.war_koth_decay_rate   = war_util::dvar_float( "scr_war_koth_decay_rate", 1 );
	level.war_koth_idle_decay   = war_util::dvar_float( "scr_war_koth_idle_decay", 0 );
	level.war_koth_player_bonus = war_util::dvar_float( "scr_war_koth_player_bonus", 0 );

	if ( level.war_koth_capture_time <= 0 )
		level.war_koth_capture_time = 45;

	trigs = war_util::get_war_triggers( "war_koth_trigger", 256, 128 );
	trig = trigs[0];

	if ( !isdefined( trig ) )
	{
		war_util::map_error( "No trigger_radius or script_struct with targetname war_koth_trigger - stage 1 skipped" );
		wait 1;
		level notify( "war_mission_complete" );
		return;
	}

	visuals = [];
	if ( isdefined( trig.target ) )
		visuals = GetEntArray( trig.target, "targetname" );

	obj = gameobjects::create_use_object( game["defenders"], trig, visuals, ( 0, 0, 0 ), istring( "hardpoint" ) );

	center = GetEnt( "war_koth_center", "targetname" );
	if ( isdefined( center ) )
		obj gameobjects::set_objective_entity( center );

	// The gameobject is only used for the waypoint marker. Capture progress
	// is handled by watch_zone() - the stock use logic reset progress and
	// locked the zone when a defender contested it.
	obj gameobjects::set_visible_team( "any" );
	obj gameobjects::set_model_visibility( true );
	obj gameobjects::allow_use( "none" );

	level.war_koth = obj;
	level.war_koth_trig = trig;

	set_zone_fx( 0 );

	war_util::hud_set_progress( "ZONE CAPTURE %:", 0 );

	level thread watch_zone( obj, trig );
}

// ---------------------------------------------------------------------
//  Zone edge markers (server side FX - no client script needed)
//  state: 0 empty, 1 allies on point, 2 axis on point, 3 contested
// ---------------------------------------------------------------------

function get_marker_fx( state, is_window )
{
	names = [];
	names[0] = "ui/fx_koth_marker_neutral";
	names[1] = "ui/fx_koth_marker_blue";
	names[2] = "ui/fx_koth_marker_orng";
	names[3] = "ui/fx_koth_marker_contested";

	name = names[ state ];
	if ( is_window )
		name = name + "_window";

	return name;
}

function clear_zone_fx()
{
	if ( isdefined( level.war_zone_fx ) )
	{
		foreach ( fx in level.war_zone_fx )
		{
			if ( isdefined( fx ) )
				fx Delete();
		}
	}

	level.war_zone_fx = [];
}

function set_zone_fx( state )
{
	clear_zone_fx();

	points = struct::get_array( "war_koth_fx", "targetname" );

	foreach ( point in points )
	{
		is_window = ( isdefined( point.script_noteworthy ) && point.script_noteworthy == "window" );

		angles = ( 0, 0, 0 );
		if ( isdefined( point.angles ) )
			angles = point.angles;

		fx = SpawnFx( get_marker_fx( state, is_window ), point.origin, AnglesToForward( angles ), AnglesToUp( angles ) );
		TriggerFx( fx );
		level.war_zone_fx[ level.war_zone_fx.size ] = fx;
	}
}

function team_state( team )
{
	if ( team == "allies" )
		return 1;

	return 2;
}

function watch_zone( obj, trig )
{
	level endon( "war_stage_over" );
	level endon( "game_ended" );

	tick = 0.1;
	progress = 0;          // seconds of capture banked
	last_state = -1;
	last_pct = -1;
	last_label = "";
	was_contested = false;

	while ( true )
	{
		attackers = war_util::get_players_touching( trig, game["attackers"] );
		defenders = war_util::get_players_touching( trig, game["defenders"] );

		num_attackers = attackers.size;
		num_defenders = defenders.size;

		// ---- capture progress ----
		label = "ZONE CAPTURE %:";
		contested = false;

		if ( num_attackers > 0 && num_defenders > 0 )
		{
			contested = true;
			label = "ZONE CONTESTED %:";
		}
		else if ( num_attackers > 0 )
		{
			rate = 1 + ( level.war_koth_player_bonus * ( num_attackers - 1 ) );
			progress += tick * rate;
			label = "CAPTURING ZONE %:";
		}
		else if ( num_defenders > 0 )
		{
			if ( progress > 0 && level.war_koth_decay_rate > 0 )
			{
				progress -= tick * level.war_koth_decay_rate;
				label = "DEFENDERS RECLAIMING %:";
			}
		}
		else if ( progress > 0 && level.war_koth_idle_decay > 0 )
		{
			progress -= tick * level.war_koth_idle_decay;
		}

		if ( progress < 0 )
			progress = 0;

		if ( contested && !was_contested )
			war_util::announce_small( "^1Zone contested!", "^2Zone contested - hold it!" );
		was_contested = contested;

		// ---- captured ----
		if ( progress >= level.war_koth_capture_time )
		{
			war_util::hud_set_progress( "ZONE CAPTURE %:", 100 );
			on_zone_captured( attackers );
			return;
		}

		// ---- edge FX colour ----
		state = 0;
		if ( contested )
			state = 3;
		else if ( num_attackers > 0 )
			state = team_state( game["attackers"] );
		else if ( num_defenders > 0 )
			state = team_state( game["defenders"] );

		if ( state != last_state )
		{
			set_zone_fx( state );
			last_state = state;
		}

		// ---- HUD ----
		pct = int( ( progress / level.war_koth_capture_time ) * 100 );
		if ( pct > 99 )
			pct = 99;

		if ( label != last_label )
		{
			war_util::hud_set_progress( label, pct );
			last_label = label;
			last_pct = pct;
		}
		else if ( pct != last_pct )
		{
			war_util::hud_set_progress_value( pct );
			last_pct = pct;
		}

		wait tick;
	}
}

function on_zone_captured( capturers )
{
	foreach ( p in capturers )
	{
		war_util::score_event( p, "koth_secure", "koth_capture", "hq_secure", "capture" );
		war_util::add_capture_stat( p );
	}

	level notify( "war_mission_complete" );
}

function cleanup()
{
	clear_zone_fx();

	if ( isdefined( level.war_koth ) )
	{
		obj = level.war_koth;
		obj gameobjects::allow_use( "none" );
		obj gameobjects::set_visible_team( "none" );
		obj gameobjects::set_model_visibility( false );
		obj gameobjects::disable_object();
	}
}
