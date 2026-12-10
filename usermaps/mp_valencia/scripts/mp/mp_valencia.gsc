#using scripts\codescripts\struct;
#using scripts\shared\util_shared;
#using scripts\mp\_load;
#using scripts\mp\_util;
#using scripts\mp\mp_valencia_fx;
#using scripts\mp\mp_valencia_sound;
#using scripts\shared\compass;


#insert scripts\shared\shared.gsh;

function main()
{
	precache();

	mp_valencia_fx::main();
	mp_valencia_sound::main();

	load::main();

	SetDvar( "compassmaxrange", "2100" );	// Set up the default range of the compass

	//setup for fracture game mode, change array to safe points (x, y, z,)
	level.cleanDepositPoints = Array ((3152,-432,280),(1632,864,336),(1432,-232,392),(-512,128,480));

	level thread rotate_fans();
}

function precache()
{
	// DO ALL PRECACHING HERE
}

//Rotating Fans
function rotate_fans()
{
	rotate_obj = getentarray("rotate_model","targetname");

	if(isdefined(rotate_obj))
		{
	 		for(i=0;i<rotate_obj.size;i++)
  				rotate_obj[i] thread rotate();
		}
}

function rotate()
{
	if (!isdefined(self.speed))
 		self.speed = 0.5;

	while(true)
		{
			if (self.script_noteworthy == "z")
  				self rotateYaw(360,self.speed);

 			else if (self.script_noteworthy == "x")
  				self rotateRoll(360,self.speed);

 			else if (self.script_noteworthy == "y")
  				self rotatePitch(360,self.speed);

			wait ((self.speed)-0.1);
		}
}
