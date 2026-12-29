// Makes dead infected disappear. Runs on the server only; players install nothing.
//
// Bodies are ragdolls simulated on each player's PC, so there are two ways to clear them:
//  1. fade:   a map-sized func_ragdoll_fader tells every player's game to fade ragdolls out
//             (idea: https://gist.github.com/hjhee/6ea240e7fc480f9f9cc0af1da422a878)
//  2. vanish: also delete common infected as they die, so no ragdoll is ever created
//             (idea: https://github.com/SirPlease/L4D2-Competitive-Rework)
// Dead survivors use a different entity, so defibrillators should keep working.

#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <sdktools>

#define MODE_OFF    0
#define MODE_VANISH 2

#define SOLID_BBOX     2
#define FSOLID_NOT_SOLID 4

// Source maps never extend past 16384 units from the centre.
#define MAP_EXTENT 32768.0

ConVar g_mode;
int g_fader = INVALID_ENT_REFERENCE;

public Plugin myinfo =
{
	name = "L4D2 Clear Bodies",
	author = "l4d2-server",
	description = "Dead infected fade out or vanish for everyone",
	version = "1.0",
	url = ""
};

public void OnPluginStart()
{
	g_mode = CreateConVar("l4d2_clear_bodies", "1", "0 = leave bodies, 1 = fade all infected bodies, 2 = common infected vanish instantly, others fade", FCVAR_NOTIFY, true, 0.0, true, 2.0);
	g_mode.AddChangeHook(OnModeChanged);
	AutoExecConfig(true, "l4d2_clear_bodies");

	HookEvent("round_start", Event_RoundStart, EventHookMode_PostNoCopy);
	HookEvent("player_death", Event_PlayerDeath, EventHookMode_Pre);
}

public void OnPluginEnd()
{
	RemoveFader();
}

void OnModeChanged(ConVar convar, const char[] oldValue, const char[] newValue)
{
	UpdateFader();
}

// The game deletes extra entities whenever a round restarts, so create it again each time.
void Event_RoundStart(Event event, const char[] name, bool dontBroadcast)
{
	CreateTimer(1.0, Timer_UpdateFader, _, TIMER_FLAG_NO_MAPCHANGE);
}

Action Timer_UpdateFader(Handle timer)
{
	UpdateFader();
	return Plugin_Stop;
}

void RemoveFader()
{
	int fader = EntRefToEntIndex(g_fader);
	if (fader != INVALID_ENT_REFERENCE)
		RemoveEntity(fader);
	g_fader = INVALID_ENT_REFERENCE;
}

void UpdateFader()
{
	RemoveFader();
	if (g_mode.IntValue == MODE_OFF)
		return;

	int fader = CreateEntityByName("func_ragdoll_fader");
	if (fader == -1)
	{
		LogError("Could not create func_ragdoll_fader; bodies will not fade");
		return;
	}
	DispatchSpawn(fader);
	ActivateEntity(fader);

	float mins[3] = { -MAP_EXTENT, ... };
	float maxs[3] = { MAP_EXTENT, ... };
	SetEntPropVector(fader, Prop_Send, "m_vecMins", mins);
	SetEntPropVector(fader, Prop_Send, "m_vecMaxs", maxs);
	SetEntProp(fader, Prop_Send, "m_nSolidType", SOLID_BBOX);
	// It covers the whole map, so make sure nobody can collide with it.
	SetEntProp(fader, Prop_Send, "m_usSolidFlags", GetEntProp(fader, Prop_Send, "m_usSolidFlags") | FSOLID_NOT_SOLID);
	g_fader = EntIndexToEntRef(fader);
}

Action Event_PlayerDeath(Event event, const char[] name, bool dontBroadcast)
{
	// Common infected are not players, so they have no userid.
	if (g_mode.IntValue != MODE_VANISH || event.GetInt("userid") != 0)
		return Plugin_Continue;

	int entity = event.GetInt("entityid");
	if (entity > MaxClients && IsValidEntity(entity))
	{
		char classname[16];
		GetEntityClassname(entity, classname, sizeof(classname));
		if (StrEqual(classname, "infected"))
			RemoveEntity(entity);
	}
	return Plugin_Continue;
}
