// Sets how many zombies there are and how tough Tanks are, in one of two ways.
//
// Manual: l4d2_challenge_manual is the amount in percent, whatever the number of players.
// Automatic (l4d2_challenge_manual 0): it grows when more than 4 survivors play.
// Every survivor above 4 adds a percentage to the game's own values. At 25% a group of 8 faces
// twice as much: 60 zombies at once instead of 30, and 8000 Tank health instead of 4000 (Normal).
//
// Special infected work the same way, with their own setting. The normal game allows 1 to 3 of them at
// once, depending on the difficulty and the chapter, for any number of players.
//
// The game still applies its usual difficulty changes on top. Maps can set their own zombie limits
// in their scripts, and those win over this plugin.

#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>

#define TEAM_SURVIVOR 2
#define TEAM_INFECTED 3
#define STANDARD_GROUP 4

// Keeps very large groups from overloading the server and players' PCs.
#define MAX_COMMON 80
#define MAX_SPECIALS 12

#define SPECIALS_PER_PLAYER 25.0   // automatic: extra special infected for each survivor above 4, in percent
#define FREE_SLOTS 3               // specials use player slots: keep some for people joining and a Tank

char g_names[][] =
{
	"z_common_limit",           // zombies alive at once
	"z_mob_spawn_min_size",     // size of hordes
	"z_mob_spawn_max_size",
	"z_mob_spawn_finale_size",
	"z_mega_mob_size",          // hordes from alarms and events
	"z_tank_health"
};

ConVar g_percent;
ConVar g_manual;
ConVar g_specials;
ConVar g_cvars[sizeof(g_names)];
int g_base[sizeof(g_names)];    // the value for 4 players
int g_group = STANDARD_GROUP;
bool g_applying;

public Plugin myinfo =
{
	name = "L4D2 Group Challenge",
	author = "l4d2-server",
	description = "Scales zombies and Tanks to the number of survivors, or by a fixed amount",
	version = "1.2",
	url = ""
};

public void OnPluginStart()
{
	g_percent = CreateConVar("l4d2_challenge_percent", "25", "Extra zombies and Tank health for each survivor above 4, in percent. 0 = off", FCVAR_NOTIFY, true, 0.0, true, 100.0);
	g_manual = CreateConVar("l4d2_challenge_manual", "0", "Fixed amount of zombies and Tank health in percent, for any number of survivors. 100 = normal, 0 = automatic", FCVAR_NOTIFY, true, 0.0, true, 250.0);
	g_specials = CreateConVar("l4d2_challenge_specials", "0", "Special infected at once in percent. 100 = normal, 0 = automatic, grows with the number of survivors", FCVAR_NOTIFY, true, 0.0, true, 400.0);
	AutoExecConfig(true, "l4d2_challenge");

	for (int i = 0; i < sizeof(g_names); i++)
	{
		g_cvars[i] = FindConVar(g_names[i]);
		if (g_cvars[i] == null)
		{
			LogError("The game has no setting called %s, skipping it", g_names[i]);
			continue;
		}
		g_base[i] = g_cvars[i].IntValue;
		g_cvars[i].AddChangeHook(OnGameValueChanged);
	}
	g_percent.AddChangeHook(OnAmountChanged);
	g_manual.AddChangeHook(OnAmountChanged);

	RegAdminCmd("sm_challenge", Command_Challenge, ADMFLAG_GENERIC, "Shows the current challenge values");
	CreateTimer(3.0, Timer_Count, _, TIMER_REPEAT);
}

public void OnPluginEnd()
{
	g_applying = true;
	for (int i = 0; i < sizeof(g_names); i++)
	{
		if (g_cvars[i] != null)
			g_cvars[i].SetInt(g_base[i]);
	}
}

// Someone else, such as custom.cfg, set a new value: scale from that one instead.
void OnGameValueChanged(ConVar convar, const char[] oldValue, const char[] newValue)
{
	if (g_applying)
		return;
	for (int i = 0; i < sizeof(g_names); i++)
	{
		if (g_cvars[i] == convar)
			g_base[i] = convar.IntValue;
	}
	Apply(g_group);
}

void OnAmountChanged(ConVar convar, const char[] oldValue, const char[] newValue)
{
	Apply(g_group);
}

Action Timer_Count(Handle timer)
{
	int group = CountSurvivors();
	if (group != g_group)
		Apply(group);
	return Plugin_Continue;
}

// Bots count too: with fewer than 4 people they fill the group up to 4.
int CountSurvivors()
{
	int count = 0;
	for (int client = 1; client <= MaxClients; client++)
	{
		if (IsClientInGame(client) && GetClientTeam(client) == TEAM_SURVIVOR)
			count++;
	}
	return count > STANDARD_GROUP ? count : STANDARD_GROUP;
}

int Scale(int base, int group)
{
	if (g_manual.IntValue > 0)
		return RoundToNearest(base * g_manual.FloatValue / 100.0);
	return RoundToNearest(base * (1.0 + g_percent.FloatValue / 100.0 * (group - STANDARD_GROUP)));
}

void Apply(int group)
{
	g_group = group;
	g_applying = true;
	for (int i = 0; i < sizeof(g_names); i++)
	{
		if (g_cvars[i] == null)
			continue;
		int value = Scale(g_base[i], group);
		// Index 0 is z_common_limit. Never lower a limit someone chose on purpose.
		if (i == 0 && value > MAX_COMMON)
			value = g_base[i] > MAX_COMMON ? g_base[i] : MAX_COMMON;
		if (g_cvars[i].IntValue != value)
			g_cvars[i].SetInt(value);
	}
	g_applying = false;
}

float SpecialsFactor()
{
	if (g_specials.IntValue > 0)
		return g_specials.FloatValue / 100.0;
	return 1.0 + SPECIALS_PER_PLAYER / 100.0 * (g_group - STANDARD_GROUP);
}

// Special infected join as players, so they can't outnumber the free slots.
int MaxSpecials()
{
	int used = 0;
	for (int client = 1; client <= MaxClients; client++)
	{
		if (IsClientConnected(client) && !(IsClientInGame(client) && IsFakeClient(client) && GetClientTeam(client) == TEAM_INFECTED))
			used++;
	}
	int free = MaxClients - used - FREE_SLOTS;
	return free < MAX_SPECIALS ? free : MAX_SPECIALS;
}

// Left 4 DHooks calls this each time the game looks up a limit, with the value the game would use.
// 0 means "none here", such as in a quiet part of a map, and stays 0.
public Action L4D_OnGetScriptValueInt(const char[] key, int &retVal)
{
	if (retVal < 1 || !IsSpecialsLimit(key))
		return Plugin_Continue;
	int value = RoundToNearest(retVal * SpecialsFactor());
	if (value > retVal)
	{
		int most = MaxSpecials();
		value = value < most ? value : most;
		if (value < retVal)
			value = retVal;
	}
	else if (value < 1)
	{
		value = 1;
	}
	if (value == retVal)
		return Plugin_Continue;
	retVal = value;
	return Plugin_Handled;
}

bool IsSpecialsLimit(const char[] key)
{
	return StrEqual(key, "MaxSpecials") || StrEqual(key, "cm_MaxSpecials")   // all types together
		|| StrEqual(key, "DominatorLimit")                                   // types that pin a player
		|| StrEqual(key, "SmokerLimit") || StrEqual(key, "BoomerLimit") || StrEqual(key, "HunterLimit")
		|| StrEqual(key, "SpitterLimit") || StrEqual(key, "JockeyLimit") || StrEqual(key, "ChargerLimit");
}

Action Command_Challenge(int client, int args)
{
	if (g_manual.IntValue > 0)
		ReplyToCommand(client, "Challenge is manual, %d%% of normal:", g_manual.IntValue);
	else
		ReplyToCommand(client, "Challenge is automatic for a group of %d, %.1f%% per extra survivor:", g_group, g_percent.FloatValue);
	for (int i = 0; i < sizeof(g_names); i++)
	{
		if (g_cvars[i] != null)
			ReplyToCommand(client, "  %s: %d (normally %d)", g_names[i], g_cvars[i].IntValue, g_base[i]);
	}
	ReplyToCommand(client, "Special infected: %.2f times normal, up to %d at once", SpecialsFactor(), MaxSpecials());
	return Plugin_Handled;
}
