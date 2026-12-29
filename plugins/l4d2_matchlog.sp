// Writes down how every chapter went, so the control page can show a monthly recap.
//
// One file for each month in addons/sourcemod/data/l4d2_matches, with tabs between the values:
//   chapter  time  map  result  difficulty  seconds
//   player   Steam ID  name  ff damage  ff downs  ff kills  zombies  specials  revives  heals  downs  deaths
//   hit      attacker's Steam ID  victim's Steam ID, or "bot"  damage
// ff is friendly fire. The player and hit lines belong to the chapter line above them.
// Results: done (reached the safe room), won (finished the campaign), lost (everyone died), left.

#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <sdkhooks>

#define TEAM_SURVIVOR 2
#define TEAM_INFECTED 3
#define SHORTEST 20          // seconds. Shorter ones are only written if someone won or lost

enum struct Person
{
	char id[24];
	char name[64];
	int ffDamage;
	int ffDowns;
	int ffKills;
	int zombies;
	int specials;
	int revives;
	int heals;
	int downs;
	int deaths;
}

ConVar g_enabled;
ConVar g_difficulty;
ArrayList g_people;
StringMap g_hits;            // "attacker victim" -> damage
int g_started;               // 0 = nothing to write
char g_map[64];
int g_healthBefore[MAXPLAYERS + 1];
ConVar g_decay;

public Plugin myinfo =
{
	name = "L4D2 Match Log",
	author = "l4d2-server",
	description = "Remembers every chapter for the monthly recap",
	version = "1.0",
	url = ""
};

public void OnPluginStart()
{
	g_enabled = CreateConVar("l4d2_matchlog", "1", "Write down every chapter for the monthly recap. 0 = off", FCVAR_NOTIFY, true, 0.0, true, 1.0);
	AutoExecConfig(true, "l4d2_matchlog");
	g_difficulty = FindConVar("z_difficulty");
	g_people = new ArrayList(sizeof(Person));
	g_hits = new StringMap();

	HookEvent("round_start", Event_RoundStart, EventHookMode_PostNoCopy);
	HookEvent("map_transition", Event_Done, EventHookMode_PostNoCopy);
	HookEvent("finale_win", Event_Won, EventHookMode_PostNoCopy);
	HookEvent("mission_lost", Event_Lost, EventHookMode_PostNoCopy);
	HookEvent("player_incapacitated", Event_Down);
	HookEvent("player_death", Event_Death);
	HookEvent("infected_death", Event_Zombie);
	HookEvent("revive_success", Event_Revive);
	HookEvent("heal_success", Event_Heal);
	g_decay = FindConVar("pain_pills_decay_rate");
	for (int i = 1; i <= MaxClients; i++)
	{
		if (IsClientInGame(i))
			OnClientPutInServer(i);
	}
}

public void OnClientPutInServer(int client)
{
	SDKHook(client, SDKHook_OnTakeDamage, Hook_Damage);
	SDKHook(client, SDKHook_OnTakeDamagePost, Hook_DamagePost);
}

public void OnMapStart()
{
	GetCurrentMap(g_map, sizeof(g_map));
	Start();
}

public void OnMapEnd()
{
	Write("left");
}

void Event_RoundStart(Event event, const char[] name, bool dontBroadcast)
{
	Write("left");
	Start();
}

void Start()
{
	g_people.Clear();
	g_hits.Clear();
	g_started = GetTime();
}

void Event_Done(Event event, const char[] name, bool dontBroadcast)
{
	Write("done");
}

void Event_Won(Event event, const char[] name, bool dontBroadcast)
{
	Write("won");
}

void Event_Lost(Event event, const char[] name, bool dontBroadcast)
{
	Write("lost");
}

// ----- people -----

// The player's place in g_people, or -1 for bots. People who leave early keep their place.
int Find(int client)
{
	if (client < 1 || client > MaxClients || !IsClientInGame(client) || IsFakeClient(client))
		return -1;
	Person p;
	if (!GetClientAuthId(client, AuthId_SteamID64, p.id, sizeof(p.id), false))
		return -1;
	int i = g_people.FindString(p.id, Person::id);
	if (i != -1)
		return i;
	GetClientName(client, p.name, sizeof(p.name));
	for (int c = 0; p.name[c]; c++)
	{
		if (p.name[c] > 0 && p.name[c] < ' ')
			p.name[c] = ' ';     // tabs and line breaks would break the file
	}
	return g_people.PushArray(p);
}

void Add(int client, int what, int amount = 1)
{
	int i = g_started ? Find(client) : -1;
	if (i != -1)
		g_people.Set(i, g_people.Get(i, what) + amount, what);
}

bool IsSurvivor(int client)
{
	return client > 0 && client <= MaxClients && IsClientInGame(client) && GetClientTeam(client) == TEAM_SURVIVOR;
}

bool IsFriendlyFire(int attacker, int victim)
{
	return attacker != victim && IsSurvivor(attacker) && IsSurvivor(victim) && !IsFakeClient(attacker);
}

// ----- what happened -----

// Counts the health a friend really lost. The game's own event leaves out the shot that puts someone on
// the ground, and gives the full power of a shot even if there was little health left.
Action Hook_Damage(int victim, int &attacker, int &inflictor, float &damage, int &type)
{
	g_healthBefore[victim] = Health(victim);
	return Plugin_Continue;
}

void Hook_DamagePost(int victim, int attacker, int inflictor, float damage, int type)
{
	if (!g_started || !IsFriendlyFire(attacker, victim))
		return;
	int now = Health(victim), lost = g_healthBefore[victim] - now;
	if (lost < 0)
		lost = g_healthBefore[victim];   // just went down, and got new health for lying on the ground
	int from = Find(attacker), to = Find(victim);
	if (lost < 1 || from == -1)
		return;
	Add(attacker, Person::ffDamage, lost);
	Person a, b;
	char key[56];
	int before;
	g_people.GetArray(from, a);
	if (to != -1)
		g_people.GetArray(to, b);
	else
		b.id = "bot";
	FormatEx(key, sizeof(key), "%s\t%s", a.id, b.id);
	g_hits.GetValue(key, before);
	g_hits.SetValue(key, before + lost);
}

// Health including the temporary part from pills and adrenaline.
int Health(int client)
{
	if (!IsPlayerAlive(client))
		return 0;
	float extra = GetEntPropFloat(client, Prop_Send, "m_healthBuffer")
		- (GetGameTime() - GetEntPropFloat(client, Prop_Send, "m_healthBufferTime")) * g_decay.FloatValue;
	int health = GetClientHealth(client);
	return (health > 0 ? health : 0) + (extra > 0.0 ? RoundToFloor(extra) : 0);
}

void Event_Down(Event event, const char[] name, bool dontBroadcast)
{
	int attacker = GetClientOfUserId(event.GetInt("attacker")), victim = GetClientOfUserId(event.GetInt("userid"));
	if (!IsSurvivor(victim))
		return;
	Add(victim, Person::downs);
	if (IsFriendlyFire(attacker, victim))
		Add(attacker, Person::ffDowns);
}

void Event_Death(Event event, const char[] name, bool dontBroadcast)
{
	int attacker = GetClientOfUserId(event.GetInt("attacker")), victim = GetClientOfUserId(event.GetInt("userid"));
	if (IsSurvivor(victim))
	{
		Add(victim, Person::deaths);
		if (IsFriendlyFire(attacker, victim))
			Add(attacker, Person::ffKills);
	}
	else if (victim > 0 && IsClientInGame(victim) && GetClientTeam(victim) == TEAM_INFECTED && IsSurvivor(attacker))
	{
		Add(attacker, Person::specials);
	}
}

void Event_Zombie(Event event, const char[] name, bool dontBroadcast)
{
	Add(GetClientOfUserId(event.GetInt("attacker")), Person::zombies);
}

void Event_Revive(Event event, const char[] name, bool dontBroadcast)
{
	Add(GetClientOfUserId(event.GetInt("userid")), Person::revives);
}

void Event_Heal(Event event, const char[] name, bool dontBroadcast)
{
	if (event.GetInt("userid") != event.GetInt("subject"))
		Add(GetClientOfUserId(event.GetInt("userid")), Person::heals);
}

// ----- the file -----

void Write(const char[] result)
{
	if (!g_started)
		return;
	int seconds = GetTime() - g_started;
	for (int i = 1; i <= MaxClients; i++)
	{
		if (IsSurvivor(i))
			Find(i);             // also list players who did nothing worth counting
	}
	g_started = 0;
	if (!g_enabled.BoolValue || !g_people.Length || (seconds < SHORTEST && StrEqual(result, "left")))
		return;

	char path[PLATFORM_MAX_PATH], month[16], difficulty[16];
	BuildPath(Path_SM, path, sizeof(path), "data/l4d2_matches");
	if (!DirExists(path))
		CreateDirectory(path, 0o750);
	FormatTime(month, sizeof(month), "%Y-%m");
	Format(path, sizeof(path), "%s/%s.txt", path, month);
	File file = OpenFile(path, "a");
	if (!file)
	{
		LogError("Could not write %s", path);
		return;
	}
	g_difficulty.GetString(difficulty, sizeof(difficulty));
	file.WriteLine("chapter\t%d\t%s\t%s\t%s\t%d", GetTime(), g_map, result, difficulty, seconds);
	Person p;
	for (int i = 0; i < g_people.Length; i++)
	{
		g_people.GetArray(i, p);
		file.WriteLine("player\t%s\t%s\t%d\t%d\t%d\t%d\t%d\t%d\t%d\t%d\t%d", p.id, p.name, p.ffDamage, p.ffDowns, p.ffKills,
			p.zombies, p.specials, p.revives, p.heals, p.downs, p.deaths);
	}
	StringMapSnapshot keys = g_hits.Snapshot();
	for (int i = 0; i < keys.Length; i++)
	{
		char key[56];
		int damage;
		keys.GetKey(i, key, sizeof(key));
		g_hits.GetValue(key, damage);
		file.WriteLine("hit\t%s\t%d", key, damage);
	}
	delete keys;
	delete file;
}
