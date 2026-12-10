// =====================================================================
//  WAR build: 1.0.17
//  WAR - core gametype logic (Black Ops 3 mod tools port)
//
//  Ported from the BO4 prototype war.gsc. Three stages, played in order:
//    Stage 1 - Capture the zone      (war_koth.gsc)
//    Stage 2 - Deliver power cells   (war_ctf.gsc)
//    Stage 3 - Escort the van        (war_escort.gsc)
//
//  Attackers get a pool of tickets per stage. Each attacker death costs
//  tickets. If the tickets or the stage timer run out, the stage fails.
//  By default a failed stage ends the match (defenders win); set
//  scr_war_play_all_stages 1 to always play all three and score by stages.
//
//  Tunable dvars (set in console / server cfg before loading the map):
//    scr_war_attackers            "allies" or "axis"     (default axis)
//    scr_war_stage1_time          seconds                (default 300)
//    scr_war_stage2_time          seconds                (default 300)
//    scr_war_stage3_time          seconds                (default 360)
//    scr_war_stage1_tickets       tickets                (default 75)
//    scr_war_stage2_tickets       tickets                (default 75)
//    scr_war_stage3_tickets       tickets                (default 75)
//    scr_war_ticket_death_cost    tickets lost per death (default 1)
//    scr_war_ticket_drain_time    seconds between drains, 0 = off (default 0)
//    scr_war_ticket_drain_amount  tickets per drain      (default 1)
//    scr_war_play_all_stages      0 / 1                  (default 0)
//    scr_war_transition_time      seconds between stages (default 6)
//  Mission specific dvars are listed at the top of each mission file.
// =====================================================================

#using scripts\codescripts\struct;

#using scripts\shared\array_shared;
#using scripts\shared\callbacks_shared;
#using scripts\shared\gameobjects_shared;
#using scripts\shared\math_shared;
#using scripts\shared\util_shared;

#using scripts\mp\gametypes\_globallogic;
#using scripts\mp\gametypes\_globallogic_audio;
#using scripts\mp\gametypes\_globallogic_score;
#using scripts\mp\gametypes\_spawning;
#using scripts\mp\gametypes\_spawnlogic;

#using scripts\mp\_util;

#using scripts\mp\war\war_util;
#using scripts\mp\war\war_koth;
#using scripts\mp\war\war_ctf;
#using scripts\mp\war\war_escort;

#insert scripts\shared\shared.gsh;

#precache( "string", "OBJECTIVES_TDM" );
#precache( "string", "OBJECTIVES_TDM_SCORE" );
#precache( "string", "OBJECTIVES_TDM_HINT" );
#precache( "string", "MP_SCORE_LIMIT_REACHED" );
#precache( "string", "MP_TIME_LIMIT_REACHED" );

#namespace war;

#define WAR_VERSION "1.0.17"
#define WAR_DEFAULT_ATTACKERS "axis"

// ---------------------------------------------------------------------
//  Gametype entry (called from scripts\mp\gametypes\tdm.gsc)
// ---------------------------------------------------------------------

function main()
{
	globallogic::init();

	util::registerTimeLimit( 0, 1440 );
	util::registerScoreLimit( 0, 50000 );
	util::registerRoundLimit( 0, 10 );
	util::registerRoundSwitch( 0, 9 );
	util::registerRoundWinLimit( 0, 10 );
	util::registerNumLives( 0, 100 );

	globallogic::registerFriendlyFireDelay( level.gameType, 15, 0, 1440 );

	level.teamBased = true;
	level.overrideTeamScore = true;
	level.scoreRoundWinBased = false;

	level.onStartGameType = &on_start_gametype;
	level.onSpawnPlayer   = &on_spawn_player;
	level.onPlayerKilled  = &on_player_killed;
	level.onTimeLimit     = &on_time_limit;

	gameobjects::register_allowed_gameobject( level.gameType );
	gameobjects::register_allowed_gameobject( "war" );

	globallogic_audio::set_leader_gametype_dialog( "startTeamDeathmatch", "hcStartTeamDeathmatch", "gameBoost", "gameBoost" );

	globallogic::setvisiblescoreboardcolumns( "score", "kills", "deaths", "captures", "assists" );

	// Snapshot the map BEFORE Callback_StartGameType runs the stock
	// gameobject cleanup (which deletes ents whose script_gameobjectname
	// doesn't match the gametype). Compared against later in the load check.
	level.war_early_scan = scan_war_entities();

	load_settings();
	setup_boots_on_ground();

	level.war_stage_index = 1;
	level.war_mission_active = false;
	level.war_tickets = 0;
}

function load_settings()
{
	level.war_stage_time = [];
	level.war_stage_time[1] = war_util::dvar_int( "scr_war_stage1_time", 300 );
	level.war_stage_time[2] = war_util::dvar_int( "scr_war_stage2_time", 300 );
	level.war_stage_time[3] = war_util::dvar_int( "scr_war_stage3_time", 360 );

	level.war_stage_tickets = [];
	level.war_stage_tickets[1] = war_util::dvar_int( "scr_war_stage1_tickets", 75 );
	level.war_stage_tickets[2] = war_util::dvar_int( "scr_war_stage2_tickets", 75 );
	level.war_stage_tickets[3] = war_util::dvar_int( "scr_war_stage3_tickets", 75 );

	level.war_ticket_death_cost   = war_util::dvar_int( "scr_war_ticket_death_cost", 1 );
	level.war_ticket_drain_time   = war_util::dvar_float( "scr_war_ticket_drain_time", 0 );
	level.war_ticket_drain_amount = war_util::dvar_int( "scr_war_ticket_drain_amount", 1 );
	level.war_play_all_stages     = war_util::dvar_int( "scr_war_play_all_stages", 0 );
	level.war_transition_time     = war_util::dvar_float( "scr_war_transition_time", 6 );
}

// ---------------------------------------------------------------------
//  Boots on the ground - no BO3 exo movement
//  Disables thrust (double) jumping, boost and wall running for every
//  player, re-applied on every spawn. Normal jumping, sprinting, sliding
//  and mantling still work.
//  Turn off with: scr_war_boots_on_ground 0
// ---------------------------------------------------------------------

function setup_boots_on_ground()
{
	level.war_boots_on_ground = war_util::dvar_int( "scr_war_boots_on_ground", 1 );

	if ( !level.war_boots_on_ground )
		return;

	// movement dvars (server side) - belt and braces with the per-player calls below
	SetDvar( "doublejump_enabled", "0" );
	SetDvar( "wallrun_enabled", "0" );
	SetDvar( "juke_enabled", "0" );

	callback::on_spawned( &apply_boots_on_ground );
}

function apply_boots_on_ground()
{
	if ( !isdefined( self ) || !IsPlayer( self ) )
		return;

	self AllowDoubleJump( false );
	self AllowWallRun( false );
}

function setup_teams()
{
	// Default attackers = axis (swapped so the attacking team uses the
	// side of the map that suits mp_valencia). scr_war_attackers overrides.
	attackers = GetDvarString( "scr_war_attackers" );
	if ( attackers != "allies" && attackers != "axis" )
		attackers = WAR_DEFAULT_ATTACKERS;

	game["attackers"] = attackers;
	game["defenders"] = util::getOtherTeam( attackers );
}

// ---------------------------------------------------------------------
//  Start of game
// ---------------------------------------------------------------------

function on_start_gametype()
{
	if ( !isdefined( game["switchedsides"] ) )
		game["switchedsides"] = false;

	setup_teams();

	foreach ( team in level.teams )
	{
		util::setObjectiveText( team, &"OBJECTIVES_TDM" );
		util::setObjectiveHintText( team, &"OBJECTIVES_TDM_HINT" );

		if ( level.splitscreen )
			util::setObjectiveScoreText( team, &"OBJECTIVES_TDM" );
		else
			util::setObjectiveScoreText( team, &"OBJECTIVES_TDM_SCORE" );
	}

	setClientNameMode( "auto_change" );

	// Stock TDM spawns are kept as a fallback (and for map bounds / center)
	spawning::create_map_placed_influencers();

	level.spawnMins = ( 0, 0, 0 );
	level.spawnMaxs = ( 0, 0, 0 );

	foreach ( team in level.teams )
	{
		spawnlogic::add_spawn_points( team, "mp_tdm_spawn" );
		spawnlogic::place_spawn_points( spawning::getTDMStartSpawnName( team ) );
	}

	spawning::updateAllSpawnPoints();

	level.spawn_start = [];
	foreach ( team in level.teams )
		level.spawn_start[ team ] = spawnlogic::get_spawnpoint_array( spawning::getTDMStartSpawnName( team ) );

	level.mapCenter = math::find_box_center( level.spawnMins, level.spawnMaxs );
	setMapCenter( level.mapCenter );

	spawnpoint = spawnlogic::get_random_intermission_point();
	setDemoIntermissionPoint( spawnpoint.origin, spawnpoint.angles );

	// WAR runs its own per-stage clock
	level.timeLimitOverride = true;

	level.war_stages_won = [];
	foreach ( team in level.teams )
		level.war_stages_won[ team ] = 0;

	cache_war_spawns();

	war_util::hud_create_build_label( WAR_VERSION );

	level thread run_stages();
}

// ---------------------------------------------------------------------
//  Load check - shows what WAR found in the map (console + screen).
//  Turn the on-screen part off with: scr_war_debug 0
// ---------------------------------------------------------------------

function report_map_setup()
{
	level endon( "game_ended" );

	lines = [];
	lines[ lines.size ] = "^3WAR v" + WAR_VERSION + " loaded - attackers: " + game["attackers"]
	                    + "  Boots on ground: " + yes_no( level.war_boots_on_ground );
	lines[ lines.size ] = "Zone trigger: "   + yes_no( war_util::count_war_objects( "war_koth_trigger" ) > 0 )
	                    + "  Zone FX: "      + struct::get_array( "war_koth_fx", "targetname" ).size;
	lines[ lines.size ] = "Cells: "          + war_util::count_war_objects( "war_battery_pickup_trigger" )
	                    + "  Deposits: "     + war_util::count_war_objects( "war_battery_deposit_trigger" );
	lines[ lines.size ] = "Van: "            + yes_no( isdefined( GetEnt( "war_escort_van", "targetname" ) ) )
	                    + "  Path start: "   + yes_no( isdefined( struct::get( "war_escort_path_start", "targetname" ) ) );
	lines[ lines.size ] = "Spawns A/D: "     + level.war_spawns[ "attacker_1" ].size + "/" + level.war_spawns[ "defender_1" ].size
	                    + "  "               + level.war_spawns[ "attacker_2" ].size + "/" + level.war_spawns[ "defender_2" ].size
	                    + "  "               + level.war_spawns[ "attacker_3" ].size + "/" + level.war_spawns[ "defender_3" ].size;

	// --- map scan: before vs after the stock gameobject cleanup ---
	early = level.war_early_scan;
	late = scan_war_entities();

	lines[ lines.size ] = "^3MAP SCAN^7  war_ ents at load: " + early.war_count
	                    + "  after cleanup: " + late.war_count
	                    + "  (all trig/model ents: " + early.total + " -> " + late.total + ")";
	lines[ lines.size ] = "war_ names at load: " + join_list( early.war_names, 8 );
	lines[ lines.size ] = "war_ structs: " + count_war_structs()
	                    + "   Gate 1 ents: " + GetEntArray( "war_gate_1", "targetname" ).size;

	if ( early.gameobjectnames.size )
		lines[ lines.size ] = "^1DELETED - clear script_gameobjectname on: ^7" + join_list( early.gameobjectnames, 6 );

	/#
	foreach ( line in lines )
		PrintLn( "WAR: " + line );
	#/

	if ( war_util::dvar_int( "scr_war_debug", 1 ) == 0 )
		return;

	wait 1;

	foreach ( player in level.players )
	{
		if ( !isdefined( player ) )
			continue;

		foreach ( line in lines )
			player IPrintLn( line );
	}
}

// ---------------------------------------------------------------------
//  Entity scan helpers (diagnostics)
// ---------------------------------------------------------------------

function get_scan_entities()
{
	class_list = [];
	class_list[ class_list.size ] = "trigger_radius";
	class_list[ class_list.size ] = "trigger_multiple";
	class_list[ class_list.size ] = "trigger_use";
	class_list[ class_list.size ] = "trigger_use_touch";
	class_list[ class_list.size ] = "script_model";
	class_list[ class_list.size ] = "script_brushmodel";
	class_list[ class_list.size ] = "script_origin";

	ents = [];
	foreach ( ent_class in class_list )
	{
		found = GetEntArray( ent_class, "classname" );
		foreach ( ent in found )
			ents[ ents.size ] = ent;
	}

	return ents;
}

function is_war_name( name )
{
	if ( !isdefined( name ) || name.size < 4 )
		return false;

	return ( GetSubStr( name, 0, 4 ) == "war_" );
}

function scan_war_entities()
{
	scan = SpawnStruct();
	scan.war_count = 0;
	scan.war_names = [];
	scan.gameobjectnames = [];

	ents = get_scan_entities();
	scan.total = ents.size;

	foreach ( ent in ents )
	{
		if ( !is_war_name( ent.targetname ) )
			continue;

		scan.war_count++;
		scan.war_names = add_unique( scan.war_names, ent.targetname );

		if ( isdefined( ent.script_gameobjectname ) && ent.script_gameobjectname != "" )
			scan.gameobjectnames = add_unique( scan.gameobjectnames, ent.targetname + "=" + ent.script_gameobjectname );
	}

	return scan;
}

function add_unique( list, value )
{
	foreach ( item in list )
	{
		if ( item == value )
			return list;
	}

	list[ list.size ] = value;
	return list;
}

function join_list( list, max_items )
{
	if ( !list.size )
		return "^1NONE^7";

	text = "";
	for ( i = 0; i < list.size && i < max_items; i++ )
	{
		if ( i > 0 )
			text += ", ";
		text += list[i];
	}

	if ( list.size > max_items )
		text += " (+" + ( list.size - max_items ) + " more)";

	return text;
}

function count_war_structs()
{
	names = [];
	names[ names.size ] = "war_koth_fx";
	names[ names.size ] = "war_escort_path_start";
	for ( i = 1; i <= 3; i++ )
	{
		names[ names.size ] = "war_spawn_attacker_" + i;
		names[ names.size ] = "war_spawn_defender_" + i;
	}

	total = 0;
	foreach ( name in names )
		total += struct::get_array( name, "targetname" ).size;

	return total;
}

function yes_no( value )
{
	if ( value )
		return "^2YES^7";

	return "^1NO^7";
}

function on_time_limit()
{
	// Intentionally empty - each stage has its own timer (see stage_timer)
}

// ---------------------------------------------------------------------
//  Stage flow
// ---------------------------------------------------------------------

function build_stages()
{
	stages = [];
	stages[0] = make_stage( "ZONE",        "CAPTURE THE ZONE",        "DEFEND THE ZONE",      &war_koth::start,   &war_koth::cleanup );
	stages[1] = make_stage( "POWER CELLS", "DELIVER THE POWER CELLS", "STOP THE POWER CELLS", &war_ctf::start,    &war_ctf::cleanup );
	stages[2] = make_stage( "VAN ESCORT",  "ESCORT THE VAN",          "STOP THE VAN",         &war_escort::start, &war_escort::cleanup );
	return stages;
}

function make_stage( short_name, attacker_text, defender_text, start_func, cleanup_func )
{
	stage = SpawnStruct();
	stage.short_name = short_name;
	stage.attacker_text = attacker_text;
	stage.defender_text = defender_text;
	stage.start_func = start_func;
	stage.cleanup_func = cleanup_func;
	return stage;
}

function run_stages()
{
	level endon( "game_ended" );

	while ( level.inPrematchPeriod )
		wait 0.05;

	war_util::hud_create();

	level thread report_map_setup();

	stages = build_stages();
	level.war_total_stages = stages.size;

	for ( i = 0; i < stages.size; i++ )
	{
		level.war_stage_index = i + 1;

		succeeded = run_stage( stages[i] );

		if ( succeeded )
			win_team = game["attackers"];
		else
			win_team = game["defenders"];

		level.war_stages_won[ win_team ]++;
		war_util::hud_set_stages_won( level.war_stages_won[ game["attackers"] ], level.war_stages_won[ game["defenders"] ] );
		globallogic_score::giveTeamScoreForObjective( win_team, 1 );

		announce_stage_result( succeeded );

		if ( !succeeded && !level.war_play_all_stages )
		{
			wait 3;
			end_match( game["defenders"], &"MP_TIME_LIMIT_REACHED" );
			return;
		}

		if ( i < stages.size - 1 )
			wait level.war_transition_time;
	}

	wait 3;

	if ( level.war_stages_won[ game["attackers"] ] > level.war_stages_won[ game["defenders"] ] )
		end_match( game["attackers"], &"MP_SCORE_LIMIT_REACHED" );
	else
		end_match( game["defenders"], &"MP_TIME_LIMIT_REACHED" );
}

function run_stage( stage )
{
	stage_num = level.war_stage_index;

	level.war_mission_active = true;

	open_gates( stage_num );

	level.war_tickets = level.war_stage_tickets[ stage_num ];
	war_util::hud_set_tickets( level.war_tickets );
	war_util::hud_set_progress( undefined, 0 );
	war_util::hud_set_stage_number( stage_num, level.war_total_stages, stage.short_name );
	war_util::hud_set_stage( "STAGE " + stage_num + "/" + level.war_total_stages + ": " + stage.attacker_text,
	                         "STAGE " + stage_num + "/" + level.war_total_stages + ": " + stage.defender_text );

	war_util::announce( "STAGE " + stage_num + ": " + stage.attacker_text, "STAGE " + stage_num + ": " + stage.defender_text );

	stage_seconds = level.war_stage_time[ stage_num ];
	setGameEndTime( int( GetTime() + ( stage_seconds * 1000 ) ) );

	level thread stage_timer( stage_seconds );
	level thread ticket_drain();
	level thread [[ stage.start_func ]]();

	result = level util::waittill_any_return( "war_mission_complete", "war_mission_failed" );

	level notify( "war_stage_over" );
	level.war_mission_active = false;

	[[ stage.cleanup_func ]]();

	return ( result == "war_mission_complete" );
}

function stage_timer( seconds )
{
	level endon( "war_stage_over" );
	level endon( "game_ended" );

	wait seconds;

	level notify( "war_mission_failed" );
}

function announce_stage_result( succeeded )
{
	stage_num = level.war_stage_index;

	if ( succeeded )
		war_util::announce( "^2STAGE " + stage_num + " COMPLETE!", "^1STAGE " + stage_num + " LOST!" );
	else
		war_util::announce( "^1STAGE " + stage_num + " FAILED!", "^2STAGE " + stage_num + " DEFENDED!" );
}

function end_match( winner, reason )
{
	war_util::hud_set_progress( undefined, 0 );
	level thread globallogic::endGame( winner, reason );
}

// ---------------------------------------------------------------------
//  Gates - script_brushmodel / script_model with targetname war_gate_<N>
//  opens (drops) when stage N begins. script_int = drop distance
//  (default 500), script_float = move time (default 1.5).
// ---------------------------------------------------------------------

function open_gates( stage_num )
{
	gates = GetEntArray( "war_gate_" + stage_num, "targetname" );

	foreach ( gate in gates )
	{
		drop = 500;
		if ( isdefined( gate.script_int ) )
			drop = gate.script_int;

		move_time = 1.5;
		if ( isdefined( gate.script_float ) && gate.script_float > 0 )
			move_time = gate.script_float;

		gate MoveTo( gate.origin - ( 0, 0, drop ), move_time );
	}
}

// ---------------------------------------------------------------------
//  Tickets
// ---------------------------------------------------------------------

function lose_tickets( amount )
{
	if ( !level.war_mission_active )
		return;

	level.war_tickets -= amount;
	if ( level.war_tickets < 0 )
		level.war_tickets = 0;

	war_util::hud_set_tickets( level.war_tickets );

	if ( level.war_tickets == 10 )
		war_util::announce_small( "^1Attackers: 10 tickets left!", "^2Attackers: 10 tickets left!" );

	if ( level.war_tickets <= 0 )
		level notify( "war_mission_failed" );
}

function ticket_drain()
{
	level endon( "war_stage_over" );
	level endon( "game_ended" );

	if ( level.war_ticket_drain_time <= 0 || level.war_ticket_drain_amount <= 0 )
		return;

	while ( true )
	{
		wait level.war_ticket_drain_time;
		lose_tickets( level.war_ticket_drain_amount );
	}
}

function on_player_killed( eInflictor, attacker, iDamage, sMeansOfDeath, weapon, vDir, sHitLoc, psOffsetTime, deathAnimDuration )
{
	if ( !level.war_mission_active )
		return;

	if ( !isdefined( self.team ) || self.team != game["attackers"] )
		return;

	if ( level.war_ticket_death_cost > 0 )
		lose_tickets( level.war_ticket_death_cost );
}

// ---------------------------------------------------------------------
//  Spawning - script_structs
//    targetname war_spawn_attacker_<stage>   (angles = facing)
//    targetname war_spawn_defender_<stage>
//  If a stage has none, the previous stage's are used, then TDM spawns.
// ---------------------------------------------------------------------

function cache_war_spawns()
{
	level.war_spawns = [];

	for ( stage = 1; stage <= 3; stage++ )
	{
		level.war_spawns[ "attacker_" + stage ] = struct::get_array( "war_spawn_attacker_" + stage, "targetname" );
		level.war_spawns[ "defender_" + stage ] = struct::get_array( "war_spawn_defender_" + stage, "targetname" );

		if ( !level.war_spawns[ "attacker_" + stage ].size )
			war_util::map_error( "No war_spawn_attacker_" + stage + " structs (using fallback spawns)" );
		if ( !level.war_spawns[ "defender_" + stage ].size )
			war_util::map_error( "No war_spawn_defender_" + stage + " structs (using fallback spawns)" );
	}
}

function get_war_spawnpoint( team )
{
	if ( !isdefined( level.war_spawns ) || !isdefined( game["attackers"] ) )
		return undefined;

	if ( team == game["attackers"] )
		prefix = "attacker_";
	else
		prefix = "defender_";

	for ( stage = level.war_stage_index; stage >= 1; stage-- )
	{
		points = level.war_spawns[ prefix + stage ];

		if ( isdefined( points ) && points.size )
			return pick_spawnpoint( points, team );
	}

	return undefined;
}

function pick_spawnpoint( points, team )
{
	shuffled = array::randomize( points );

	foreach ( point in shuffled )
	{
		if ( spawn_is_safe( point, team ) )
			return point;
	}

	return shuffled[0];
}

function spawn_is_safe( point, team )
{
	foreach ( player in level.players )
	{
		if ( !war_util::is_valid_player( player ) )
			continue;

		dist_sq = DistanceSquared( player.origin, point.origin );

		// someone standing on it
		if ( dist_sq < ( 48 * 48 ) )
			return false;

		// enemy close by
		if ( player.team != team && dist_sq < ( 768 * 768 ) )
			return false;
	}

	return true;
}

function on_spawn_player( predictedSpawn )
{
	self.usingObj = undefined;

	if ( level.useStartSpawns && !level.inGracePeriod )
		level.useStartSpawns = false;

	spawnpoint = get_war_spawnpoint( self.pers["team"] );

	if ( !isdefined( spawnpoint ) )
	{
		spawning::onSpawnPlayer( predictedSpawn );
		return;
	}

	angles = ( 0, 0, 0 );
	if ( isdefined( spawnpoint.angles ) )
		angles = spawnpoint.angles;

	if ( predictedSpawn )
	{
		self predictSpawnPoint( spawnpoint.origin, angles );
		return;
	}

	self spawn( spawnpoint.origin, angles, "tdm" );
}
