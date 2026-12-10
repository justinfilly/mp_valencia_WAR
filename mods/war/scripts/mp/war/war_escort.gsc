// =====================================================================
//  WAR build: 1.0.17
//  WAR - Stage 3: Escort the van  (replaces the BO4 robot in mission_escort.gsc)
//
//  The BO4 version used an AI robot actor walking the navmesh. BO3 usermaps
//  have no escort robot, so the van is a script_model driven along a path
//  of script_structs. No vehicle asset, AI or navmesh is required.
//
//  Radiant:
//    script_model       targetname war_escort_van          (any van xmodel; front of the model = +X)
//    script_brushmodel  targetname war_escort_van_clip     (optional - player clip that rides with the van)
//    script_struct      targetname war_escort_path_start   (first node, where the van starts)
//        Ctrl+K -> next script_struct -> next ... -> last struct (the goal)
//        (target/targetname, linkto/linkname and script_linkto/script_linkname
//         links all work, in either direction)
//
//  The van moves while at least scr_war_van_min_players attackers are within
//  scr_war_van_radius of it. Defenders can shoot it to disable it for a while.
//
//  Dvars:
//    scr_war_van_speed            units per second              (default 80)
//    scr_war_van_radius           escort radius                 (default 250)
//    scr_war_van_min_players      attackers needed to move it   (default 1)
//    scr_war_van_player_bonus     extra speed per extra escort, 0.1 = +10% (default 0)
//    scr_war_van_contest          1 = defenders near the van stop it (default 0)
//    scr_war_van_health           damage to disable it, 0 = can't be disabled (default 2500)
//    scr_war_van_disable_time     seconds disabled              (default 10)
//    scr_war_van_yaw_offset       degrees, if your van model faces the wrong way (default 0)
// =====================================================================

#using scripts\codescripts\struct;

#using scripts\shared\gameobjects_shared;
#using scripts\shared\util_shared;

#using scripts\mp\war\war_util;

#insert scripts\shared\shared.gsh;

#precache( "objective", "escort_robot" );
#precache( "objective", "escort_goal" );

#namespace war_escort;

#define WAR_UNITS_PER_METER 39.37
#define WAR_VAN_TICK 0.1

function load_settings()
{
	level.war_van_speed        = war_util::dvar_float( "scr_war_van_speed", 80 );
	level.war_van_radius       = war_util::dvar_float( "scr_war_van_radius", 250 );
	level.war_van_min_players  = war_util::dvar_int( "scr_war_van_min_players", 1 );
	level.war_van_bonus        = war_util::dvar_float( "scr_war_van_player_bonus", 0 );
	level.war_van_contest      = war_util::dvar_int( "scr_war_van_contest", 0 );
	level.war_van_health       = war_util::dvar_int( "scr_war_van_health", 2500 );
	level.war_van_disable_time = war_util::dvar_float( "scr_war_van_disable_time", 10 );
	level.war_van_yaw_offset   = war_util::dvar_float( "scr_war_van_yaw_offset", 0 );

	if ( level.war_van_min_players < 1 )
		level.war_van_min_players = 1;
}

function start()
{
	level endon( "war_stage_over" );
	level endon( "game_ended" );

	load_settings();

	van = GetEnt( "war_escort_van", "targetname" );
	if ( !isdefined( van ) )
	{
		war_util::map_error( "No script_model with targetname war_escort_van - stage 3 skipped" );
		wait 1;
		level notify( "war_mission_complete" );
		return;
	}

	path = get_path();
	if ( path.size < 2 )
	{
		reason = "";
		if ( isdefined( level.war_path_debug ) )
			reason = " (" + level.war_path_debug + ")";

		war_util::map_error( "Van path needs war_escort_path_start + at least one more linked script_struct" + reason + " - stage 3 skipped" );
		wait 1;
		level notify( "war_mission_complete" );
		return;
	}

	level.war_van = van;
	level.war_van_path = path;

	van.war_disabled = false;
	van.war_damage = 0;

	// Link the clip BEFORE moving the van so it keeps its Radiant offset
	clip = GetEnt( "war_escort_van_clip", "targetname" );
	if ( isdefined( clip ) )
		clip LinkTo( van );

	// Put the van on the first node, facing the second
	van.origin = path[0];
	van.angles = ( 0, VectorToAngles( path[1] - path[0] )[1] + level.war_van_yaw_offset, 0 );

	// Waypoint that follows the van
	van_trig = Spawn( "trigger_radius", van.origin, 0, level.war_van_radius, 128 );
	van_trig EnableLinkTo();
	van_trig LinkTo( van );
	level.war_van_trig = van_trig;

	van_obj = gameobjects::create_use_object( game["attackers"], van_trig, [], ( 0, 0, 0 ), istring( "escort_robot" ) );
	van_obj gameobjects::set_objective_entity( van );
	van_obj gameobjects::allow_use( "none" );
	van_obj gameobjects::set_visible_team( "any" );
	level.war_van_obj = van_obj;

	// Waypoint on the goal
	goal_origin = path[ path.size - 1 ];
	goal_trig = Spawn( "trigger_radius", goal_origin, 0, 64, 128 );
	goal_obj = gameobjects::create_use_object( game["defenders"], goal_trig, [], ( 0, 0, 0 ), istring( "escort_goal" ) );
	goal_obj gameobjects::allow_use( "none" );
	goal_obj gameobjects::set_visible_team( "any" );
	level.war_van_goal_obj = goal_obj;

	level thread van_damage_watch( van );
	level thread van_move_loop( van, path );
}

// Builds an array of origins starting at war_escort_path_start.
//
// Supports every way Radiant links script_structs:
//   target        -> targetname        (Ctrl+K on entities)
//   linkto        -> linkname          (Ctrl+K on script_structs in BO3 Radiant)
//   script_linkto -> script_linkname
// and either linking order (start -> next, or next -> start).
function get_path()
{
	path = [];
	level.war_path_debug = undefined;

	node = struct::get( "war_escort_path_start", "targetname" );
	if ( !isdefined( node ) )
	{
		level.war_path_debug = "war_escort_path_start not found";
		return path;
	}

	// ---- forward: follow the start node's outgoing links ----
	path = walk_path( node, true );
	if ( path.size >= 2 )
		return path;

	// ---- backward: follow nodes that link TO the start node ----
	path = walk_path( node, false );
	if ( path.size >= 2 )
		return path;

	link = "none";
	if ( isdefined( node.target ) )
		link = "target=" + node.target;
	else if ( isdefined( node.linkto ) )
		link = "linkto=" + node.linkto;
	else if ( isdefined( node.script_linkto ) )
		link = "script_linkto=" + node.script_linkto;

	level.war_path_debug = "start found, no linked node found (" + link + ")";
	return path;
}

function walk_path( start, forward )
{
	path = [];
	path[ path.size ] = start.origin;

	visited = [];
	visited[ visited.size ] = start;

	current = start;
	while ( path.size < 512 )
	{
		if ( forward )
			next_node = get_next_node( current, visited );
		else
			next_node = get_prev_node( current, visited );

		if ( !isdefined( next_node ) )
			break;

		visited[ visited.size ] = next_node;
		path[ path.size ] = next_node.origin;
		current = next_node;
	}

	return path;
}

// node's outgoing link -> the struct it points at
function get_next_node( node, visited )
{
	if ( isdefined( node.target ) )
	{
		next_node = find_struct( "targetname", node.target, visited );
		if ( isdefined( next_node ) )
			return next_node;
	}

	if ( isdefined( node.linkto ) )
	{
		next_node = find_struct( "linkname", node.linkto, visited );
		if ( isdefined( next_node ) )
			return next_node;
	}

	if ( isdefined( node.script_linkto ) )
	{
		next_node = find_struct( "script_linkname", node.script_linkto, visited );
		if ( isdefined( next_node ) )
			return next_node;
	}

	return undefined;
}

// a struct whose outgoing link points at node
function get_prev_node( node, visited )
{
	if ( isdefined( node.targetname ) )
	{
		prev = find_struct( "target", node.targetname, visited );
		if ( isdefined( prev ) )
			return prev;
	}

	if ( isdefined( node.linkname ) )
	{
		prev = find_struct( "linkto", node.linkname, visited );
		if ( isdefined( prev ) )
			return prev;
	}

	if ( isdefined( node.script_linkname ) )
	{
		prev = find_struct( "script_linkto", node.script_linkname, visited );
		if ( isdefined( prev ) )
			return prev;
	}

	return undefined;
}

// Finds an unvisited struct whose <key> equals <value>.
// targetname uses the fast struct lookup; other keys scan every struct.
function find_struct( key, value, visited )
{
	if ( key == "targetname" )
	{
		foreach ( s in struct::get_array( value, "targetname" ) )
		{
			if ( !is_visited( visited, s ) )
				return s;
		}
		return undefined;
	}

	if ( !isdefined( level.struct ) )
		return undefined;

	foreach ( s in level.struct )
	{
		if ( !isdefined( s ) || is_visited( visited, s ) )
			continue;

		field = get_struct_field( s, key );
		if ( isdefined( field ) && field == value )
			return s;
	}

	return undefined;
}

function get_struct_field( s, key )
{
	switch ( key )
	{
		case "target":          return s.target;
		case "targetname":      return s.targetname;
		case "linkto":          return s.linkto;
		case "linkname":        return s.linkname;
		case "script_linkto":   return s.script_linkto;
		case "script_linkname": return s.script_linkname;
	}

	return undefined;
}

function is_visited( visited, node )
{
	foreach ( v in visited )
	{
		if ( v == node )
			return true;
	}

	return false;
}

function remaining_distance( path, index, pos )
{
	if ( index >= path.size - 1 )
		return 0;

	dist = Distance( pos, path[ index + 1 ] );

	for ( i = index + 1; i < path.size - 1; i++ )
		dist += Distance( path[i], path[i + 1] );

	return dist;
}

function van_move_loop( van, path )
{
	level endon( "war_stage_over" );
	level endon( "game_ended" );

	index = 0;
	pos = path[0];
	was_moving = false;
	half_way_announced = false;

	total = remaining_distance( path, 0, pos );
	war_util::hud_set_progress( "VAN DISTANCE TO GOAL (m):", int( total / WAR_UNITS_PER_METER ) );

	while ( true )
	{
		escorts = war_util::get_players_near( van.origin, level.war_van_radius, game["attackers"] );

		blocked = false;
		if ( level.war_van_contest )
			blocked = ( war_util::get_players_near( van.origin, level.war_van_radius, game["defenders"] ).size > 0 );

		moving = ( !van.war_disabled && !blocked && escorts.size >= level.war_van_min_players );

		if ( moving != was_moving )
		{
			if ( moving )
				war_util::announce_small( "^2The van is moving", "^1The van is moving!" );
			was_moving = moving;
		}

		if ( moving )
		{
			step = level.war_van_speed * WAR_VAN_TICK * ( 1 + ( level.war_van_bonus * ( escorts.size - 1 ) ) );

			while ( step > 0 && index < path.size - 1 )
			{
				next_node = path[ index + 1 ];
				d = Distance( pos, next_node );

				if ( d <= step )
				{
					pos = next_node;
					step -= d;
					index++;
				}
				else
				{
					pos = pos + ( VectorNormalize( next_node - pos ) * step );
					step = 0;
				}
			}

			van MoveTo( pos, WAR_VAN_TICK );

			if ( index < path.size - 1 )
			{
				yaw = VectorToAngles( path[ index + 1 ] - pos )[1] + level.war_van_yaw_offset;
				if ( abs( AngleClamp180( yaw - van.angles[1] ) ) > 1 )
					van RotateTo( ( 0, yaw, 0 ), 0.5 );
			}

			credit_escorts( escorts );

			if ( index >= path.size - 1 )
			{
				wait WAR_VAN_TICK;
				van_reached_goal( escorts );
				return;
			}
		}

		remaining = remaining_distance( path, index, pos );
		war_util::hud_set_progress_value( int( remaining / WAR_UNITS_PER_METER ) );

		if ( !half_way_announced && total > 0 && remaining <= ( total * 0.5 ) )
		{
			half_way_announced = true;
			war_util::announce_small( "^2The van is half way there!", "^1The van is half way to the goal!" );
		}

		wait WAR_VAN_TICK;
	}
}

function credit_escorts( escorts )
{
	foreach ( player in escorts )
	{
		if ( !isdefined( player.war_escort_time ) )
			player.war_escort_time = 0;

		player.war_escort_time += WAR_VAN_TICK;

		// score every 3 seconds of escorting
		if ( player.war_escort_time >= 3 )
		{
			player.war_escort_time = 0;
			war_util::score_event( player, "escort_robot_escort", "escort" );
		}
	}
}

function van_reached_goal( escorts )
{
	foreach ( player in escorts )
	{
		war_util::score_event( player, "escort_robot_escort_goal", "escort_robot_escort", "capture" );
		war_util::add_capture_stat( player );
	}

	war_util::hud_set_progress_value( 0 );
	war_util::announce( "^2The van reached the goal!", "^1The van reached the goal!" );

	level notify( "war_mission_complete" );
}

// ---------------------------------------------------------------------
//  Defenders can disable the van with damage (BO4 "shutdownDamage")
// ---------------------------------------------------------------------

function van_damage_watch( van )
{
	level endon( "war_stage_over" );
	level endon( "game_ended" );

	if ( level.war_van_health <= 0 )
		return;

	van SetCanDamage( true );
	van.health = 999999;

	while ( true )
	{
		van waittill( "damage", damage, attacker );

		van.health = 999999;

		if ( van.war_disabled )
			continue;

		if ( !isdefined( attacker ) || !IsPlayer( attacker ) || !isdefined( attacker.team ) || attacker.team != game["defenders"] )
			continue;

		van.war_damage += damage;

		if ( van.war_damage >= level.war_van_health )
			van thread van_disable( attacker );
	}
}

function van_disable( attacker )
{
	level endon( "war_stage_over" );
	level endon( "game_ended" );

	self.war_disabled = true;
	self MoveTo( self.origin, 0.05 );   // stop any in-flight move

	war_util::score_event( attacker, "escort_robot_disable", "destroyed_vehicle" );
	war_util::announce( "^1The van has been disabled!", "^2Van disabled! (" + int( level.war_van_disable_time ) + "s)" );

	wait level.war_van_disable_time;

	self.war_damage = 0;
	self.war_disabled = false;

	war_util::announce_small( "^2The van is back online", "^1The van is back online!" );
}

function cleanup()
{
	if ( isdefined( level.war_van_obj ) )
	{
		level.war_van_obj gameobjects::set_visible_team( "none" );
		level.war_van_obj gameobjects::disable_object();
	}

	if ( isdefined( level.war_van_goal_obj ) )
	{
		level.war_van_goal_obj gameobjects::set_visible_team( "none" );
		level.war_van_goal_obj gameobjects::disable_object();
	}

	if ( isdefined( level.war_van ) )
		level.war_van SetCanDamage( false );
}
