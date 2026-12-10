#using scripts\codescripts\struct;
#using scripts\shared\util_shared;
#using scripts\mp\_load;
#using scripts\mp\_util;
#using scripts\mp\mp_valencia_fx;
#using scripts\mp\mp_valencia_sound;

#insert scripts\shared\shared.gsh;

function main()
{
	mp_valencia_fx::main();
	mp_valencia_sound::main();

	load::main();

	util::waitforclient( 0 );	// This needs to be called after all systems have been registered.

    //Winners circle
	level.endGameXCamName = "ui_cam_endgame_mp_sector";
}
