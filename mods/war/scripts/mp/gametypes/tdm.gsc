// =====================================================================
//  WAR build: 1.0.17
//  WAR mod - Team Deathmatch override
//
//  BO3 can't add a brand new gametype to the menus, so this mod replaces
//  Team Deathmatch with WAR. Load the "war" mod, then start any map that
//  has the WAR entities (mp_valencia) in Team Deathmatch.
//
//  All gameplay lives in scripts\mp\war\war.gsc
// =====================================================================

#using scripts\mp\war\war;

#insert scripts\shared\shared.gsh;

function main()
{
	/# PrintLn( "WAR v1.0.17: tdm.gsc override from the war mod is running" ); #/

	war::main();
}
