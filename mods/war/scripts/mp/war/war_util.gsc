// =====================================================================
//  WAR build: 1.0.17
//  WAR - shared helpers (settings, HUD, messages, scoring)
//  Black Ops 3 port of the BO4 prototype WAR mode.
// =====================================================================

#using scripts\codescripts\struct;

#using scripts\shared\hud_util_shared;
#using scripts\shared\scoreevents_shared;
#using scripts\shared\util_shared;

#insert scripts\shared\shared.gsh;

#precache( "material", "white" );

#namespace war_util;

// ---------------------------------------------------------------------
//  Settings (dvars replace BO4 GetGametypeSetting / script bundles)
// ---------------------------------------------------------------------

function dvar_int( name, default_value )
{
	if ( GetDvarString( name ) == "" )
		return default_value;

	return GetDvarInt( name );
}

function dvar_float( name, default_value )
{
	if ( GetDvarString( name ) == "" )
		return default_value;

	return GetDvarFloat( name );
}

// ---------------------------------------------------------------------
//  Map errors
// ---------------------------------------------------------------------

function map_error( msg )
{
	/# PrintLn( "^1WAR MAP ERROR: " + msg ); #/

	if ( !isdefined( level.war_errors ) )
		level.war_errors = [];

	level.war_errors[ level.war_errors.size ] = msg;
	level thread show_error_to_players( msg );
}

function show_error_to_players( msg )
{
	level endon( "game_ended" );

	wait 2;

	foreach ( player in level.players )
	{
		if ( isdefined( player ) )
			player IPrintLnBold( "^1WAR: " + msg );
	}
}

// ---------------------------------------------------------------------
//  Triggers
//  Returns every trigger with this targetname. For every script_struct
//  with the same targetname, a trigger_radius is spawned at the struct
//  (struct KVPs "radius" and "height" override the defaults). This lets
//  you use plain script_structs instead of Radiant trigger_radius ents.
// ---------------------------------------------------------------------

function get_war_triggers( name, default_radius, default_height )
{
	result = [];

	ents = GetEntArray( name, "targetname" );
	foreach ( ent in ents )
	{
		if ( isdefined( ent.classname ) && IsSubStr( ent.classname, "trigger" ) )
			result[ result.size ] = ent;
	}

	structs = struct::get_array( name, "targetname" );
	foreach ( s in structs )
	{
		if ( !isdefined( s.war_trigger ) )
		{
			radius = default_radius;
			if ( isdefined( s.radius ) )
				radius = Float( s.radius );

			height = default_height;
			if ( isdefined( s.height ) )
				height = Float( s.height );

			trig = Spawn( "trigger_radius", s.origin, 0, radius, height );
			trig.targetname = name;

			// carry the struct's links over so linked models can be found
			if ( isdefined( s.target ) )
				trig.target = s.target;
			if ( isdefined( s.linkto ) )
				trig.war_linkto = s.linkto;
			if ( isdefined( s.script_linkto ) )
				trig.script_linkto = s.script_linkto;

			s.war_trigger = trig;
		}

		result[ result.size ] = s.war_trigger;
	}

	return result;
}

function count_war_objects( name )
{
	return GetEntArray( name, "targetname" ).size + struct::get_array( name, "targetname" ).size;
}

// ---------------------------------------------------------------------
//  Players
// ---------------------------------------------------------------------

function is_valid_player( player, team )
{
	if ( !isdefined( player ) || !IsPlayer( player ) )
		return false;

	if ( !IsAlive( player ) || player.sessionstate != "playing" )
		return false;

	if ( isdefined( team ) && player.team != team )
		return false;

	return true;
}

function get_players_touching( trigger, team )
{
	result = [];

	if ( !isdefined( trigger ) )
		return result;

	foreach ( player in level.players )
	{
		if ( !is_valid_player( player, team ) )
			continue;

		if ( player IsTouching( trigger ) )
			result[ result.size ] = player;
	}

	return result;
}

function get_players_near( origin, radius, team )
{
	result = [];
	radius_sq = radius * radius;

	foreach ( player in level.players )
	{
		if ( !is_valid_player( player, team ) )
			continue;

		if ( DistanceSquared( player.origin, origin ) <= radius_sq )
			result[ result.size ] = player;
	}

	return result;
}

// ---------------------------------------------------------------------
//  Messages
// ---------------------------------------------------------------------

function announce( attacker_msg, defender_msg )
{
	foreach ( player in level.players )
	{
		if ( !isdefined( player ) || !isdefined( player.team ) )
			continue;

		if ( player.team == game["attackers"] && isdefined( attacker_msg ) )
			player IPrintLnBold( attacker_msg );
		else if ( player.team == game["defenders"] && isdefined( defender_msg ) )
			player IPrintLnBold( defender_msg );
	}
}

function announce_small( attacker_msg, defender_msg )
{
	foreach ( player in level.players )
	{
		if ( !isdefined( player ) || !isdefined( player.team ) )
			continue;

		if ( player.team == game["attackers"] && isdefined( attacker_msg ) )
			player IPrintLn( attacker_msg );
		else if ( player.team == game["defenders"] && isdefined( defender_msg ) )
			player IPrintLn( defender_msg );
	}
}

// ---------------------------------------------------------------------
//  Scoring - guarded so a missing score event can never break the mode
// ---------------------------------------------------------------------

// Tries each event name in order and awards the first one that exists
// in the BO3 score table. Unknown names are skipped silently.
function score_event( player, e1, e2, e3, e4 )
{
	if ( !isdefined( player ) || !IsPlayer( player ) )
		return;

	if ( !isdefined( level.scoreInfo ) )
		return;

	events = [];
	if ( isdefined( e1 ) ) events[ events.size ] = e1;
	if ( isdefined( e2 ) ) events[ events.size ] = e2;
	if ( isdefined( e3 ) ) events[ events.size ] = e3;
	if ( isdefined( e4 ) ) events[ events.size ] = e4;

	foreach ( event in events )
	{
		if ( isdefined( level.scoreInfo[ event ] ) )
		{
			scoreevents::processScoreEvent( event, player );
			return;
		}
	}
}

function add_capture_stat( player )
{
	if ( !isdefined( player ) || !isdefined( player.pers ) )
		return;

	if ( isdefined( player.pers["captures"] ) )
	{
		player.pers["captures"]++;
		player.captures = player.pers["captures"];
	}
}

// ---------------------------------------------------------------------
//  HUD (replaces the BO4 LUI "hudItems.war.*" UI models)
//
//  Top centre : current objective + objective progress
//  Top right  : WAR status panel (version, stage, tickets, stages won)
// ---------------------------------------------------------------------

#define WAR_PANEL_W     180
#define WAR_PANEL_H     74
#define WAR_PANEL_X     -8      // offset from the right edge of the screen
#define WAR_PANEL_Y     8       // offset from the top of the screen
#define WAR_PANEL_PAD   8

function hud_create( version )
{
	if ( isdefined( level.war_hud ) )
		return;

	if ( !isdefined( version ) )
		version = "";

	level.war_hud = [];

	foreach ( team in level.teams )
	{
		h = SpawnStruct();

		// ---- top centre: objective ----
		h.stage          = hud_text( team, 1.5, "TOP", 0, 18 );
		h.progress_label = hud_text( team, 1.2, "TOP", -45, 42 );
		h.progress_value = hud_text( team, 1.2, "TOP", 55,  42 );
		h.progress_label.alpha = 0;
		h.progress_value.alpha = 0;

		// ---- top right: status panel ----
		h.panel_bg = hud::createServerIcon( "white", WAR_PANEL_W, WAR_PANEL_H, team );
		h.panel_bg hud::setPoint( "TOPRIGHT", "TOPRIGHT", WAR_PANEL_X, WAR_PANEL_Y );
		h.panel_bg.color = ( 0, 0, 0 );
		h.panel_bg.alpha = 0.45;
		h.panel_bg.sort = -1;
		h.panel_bg.hideWhenInMenu = true;

		h.panel_bar = hud::createServerIcon( "white", WAR_PANEL_W, 2, team );
		h.panel_bar hud::setPoint( "TOPRIGHT", "TOPRIGHT", WAR_PANEL_X, WAR_PANEL_Y );
		h.panel_bar.color = ( 1, 0.55, 0 );
		h.panel_bar.alpha = 0.9;
		h.panel_bar.sort = 0;
		h.panel_bar.hideWhenInMenu = true;

		text_x = WAR_PANEL_X - WAR_PANEL_PAD;
		value_x = text_x;
		label_x = text_x - 34;

		h.panel_title = hud_text( team, 1.3, "TOPRIGHT", text_x, WAR_PANEL_Y + 6 );
		if ( team == game["attackers"] )
			h.panel_title SetText( "WAR  ^3ATTACKING" );
		else
			h.panel_title SetText( "WAR  ^5DEFENDING" );

		h.panel_stage = hud_text( team, 1.1, "TOPRIGHT", text_x, WAR_PANEL_Y + 24 );
		h.panel_stage SetText( "STAGE -/-" );

		h.tickets_label = hud_text( team, 1.1, "TOPRIGHT", label_x, WAR_PANEL_Y + 39 );
		h.tickets_label SetText( "ATTACKER TICKETS" );
		h.tickets_value = hud_text( team, 1.1, "TOPRIGHT", value_x, WAR_PANEL_Y + 39 );
		h.tickets_value SetValue( 0 );

		h.won_label = hud_text( team, 1.1, "TOPRIGHT", label_x, WAR_PANEL_Y + 54 );
		h.won_label SetText( "STAGES WON  ATK / DEF" );
		h.won_value = hud_text( team, 1.1, "TOPRIGHT", value_x, WAR_PANEL_Y + 54 );
		h.won_value SetText( "0 / 0" );

		level.war_hud[ team ] = h;
	}

	level thread hud_destroy_on_game_end();
}

// ---------------------------------------------------------------------
//  Build version label - top right corner, visible to everyone from the
//  moment the map loads (prematch included). Sits just under the status
//  panel. Hide it with: scr_war_show_build 0
// ---------------------------------------------------------------------

function hud_create_build_label( version )
{
	if ( isdefined( level.war_build_label ) )
		return;

	if ( dvar_int( "scr_war_show_build", 1 ) == 0 )
		return;

	label = hud::createServerFontString( "default", 1.0 );
	label hud::setPoint( "TOPRIGHT", "TOPRIGHT", WAR_PANEL_X, WAR_PANEL_Y + WAR_PANEL_H + 4 );
	label SetText( "WAR BUILD " + version );
	label.color = ( 0.85, 0.85, 0.85 );
	label.alpha = 0.75;
	label.hideWhenInMenu = true;
	label.sort = 1;

	level.war_build_label = label;
	level thread build_label_destroy_on_game_end();
}

function build_label_destroy_on_game_end()
{
	level waittill( "game_ended" );

	if ( isdefined( level.war_build_label ) )
		level.war_build_label hud::destroyElem();

	level.war_build_label = undefined;
}

function hud_text( team, scale, point, x, y )
{
	elem = hud::createServerFontString( "objective", scale, team );
	elem hud::setPoint( point, point, x, y );
	elem.hideWhenInMenu = true;
	elem.sort = 1;
	return elem;
}

function hud_set_stage( attacker_text, defender_text )
{
	if ( !isdefined( level.war_hud ) )
		return;

	foreach ( team, h in level.war_hud )
	{
		if ( team == game["attackers"] )
			h.stage SetText( attacker_text );
		else
			h.stage SetText( defender_text );
	}
}

function hud_set_stage_number( stage_num, total, name )
{
	if ( !isdefined( level.war_hud ) )
		return;

	foreach ( h in level.war_hud )
		h.panel_stage SetText( "STAGE " + stage_num + "/" + total + "  " + name );
}

function hud_set_stages_won( attacker_wins, defender_wins )
{
	if ( !isdefined( level.war_hud ) )
		return;

	foreach ( h in level.war_hud )
		h.won_value SetText( attacker_wins + " / " + defender_wins );
}

function hud_set_tickets( value )
{
	if ( !isdefined( level.war_hud ) )
		return;

	foreach ( h in level.war_hud )
	{
		h.tickets_value SetValue( value );

		// red when low
		if ( value <= 10 )
			h.tickets_value.color = ( 1, 0.25, 0.25 );
		else
			h.tickets_value.color = ( 1, 1, 1 );
	}
}

function hud_set_progress( label, value )
{
	if ( !isdefined( level.war_hud ) )
		return;

	foreach ( h in level.war_hud )
	{
		if ( !isdefined( label ) )
		{
			h.progress_label.alpha = 0;
			h.progress_value.alpha = 0;
			continue;
		}

		h.progress_label SetText( label );
		h.progress_label.alpha = 1;
		h.progress_value.alpha = 1;
		h.progress_value SetValue( value );
	}
}

function hud_set_progress_value( value )
{
	if ( !isdefined( level.war_hud ) )
		return;

	foreach ( h in level.war_hud )
		h.progress_value SetValue( value );
}

function hud_destroy_on_game_end()
{
	level waittill( "game_ended" );

	if ( !isdefined( level.war_hud ) )
		return;

	foreach ( h in level.war_hud )
	{
		elems = [];
		elems[ elems.size ] = h.stage;
		elems[ elems.size ] = h.progress_label;
		elems[ elems.size ] = h.progress_value;
		elems[ elems.size ] = h.panel_bg;
		elems[ elems.size ] = h.panel_bar;
		elems[ elems.size ] = h.panel_title;
		elems[ elems.size ] = h.panel_stage;
		elems[ elems.size ] = h.tickets_label;
		elems[ elems.size ] = h.tickets_value;
		elems[ elems.size ] = h.won_label;
		elems[ elems.size ] = h.won_value;

		foreach ( elem in elems )
		{
			if ( isdefined( elem ) )
				elem hud::destroyElem();
		}
	}

	level.war_hud = undefined;
}
