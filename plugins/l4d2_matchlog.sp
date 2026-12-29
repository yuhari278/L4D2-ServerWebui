// Writes down how every chapter went, so the control page can show a monthly recap.
//
// One file for each month in addons/sourcemod/data/l4d2_matches, with tabs between the values:
//   chapter  time  map  result  difficulty  seconds
//   player   Steam ID  name  ff damage  ff downs  ff kills  zombies  specials  revives  heals  downs  deaths
//   hit      attacker's Steam ID  victim's Steam ID, or "bot"  damage
//   stat     Steam ID  what  amount        such as headshots or pills. Only if there is something to count
//   weapon   Steam ID  weapon  kills
// ff is friendly fire. All the other lines belong to the chapter line above them.
// Results: done (reached the safe room), won (finished the campaign), lost (everyone died), left.

#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <sdkhooks>

#define TEAM_SURVIVOR 2
#define TEAM_INFECTED 3
#define TANK 8
#define WEAPON_PILLS 15
#define WEAPON_ADRENALINE 23
#define PLAY_CHECK 5         // seconds between two looks at who is playing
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
StringMap g_stats;           // "Steam ID, tab, what" -> amount
StringMap g_weapons;         // "Steam ID, tab, weapon" -> kills
char g_weaponName[64][32];   // learned from the shots, because a zombie's death only gives a number
int g_hitTick[MAXPLAYERS + 1];
int g_burnTick[MAXPLAYERS + 1];
float g_savedAt[MAXPLAYERS + 1];
bool g_wasDown[MAXPLAYERS + 1];
int g_started;               // 0 = nothing to write
char g_map[64];
int g_healthBefore[MAXPLAYERS + 1];
ConVar g_decay;

public Plugin myinfo =
{
	name = "L4D2 Match Log",
	author = "l4d2-server",
	description = "Remembers every chapter for the monthly recap",
	version = "1.1",
	url = ""
};

public void OnPluginStart()
{
	g_enabled = CreateConVar("l4d2_matchlog", "1", "Write down every chapter for the monthly recap. 0 = off", FCVAR_NOTIFY, true, 0.0, true, 1.0);
	AutoExecConfig(true, "l4d2_matchlog");
	g_difficulty = FindConVar("z_difficulty");
	g_people = new ArrayList(sizeof(Person));
	g_hits = new StringMap();
	g_stats = new StringMap();
	g_weapons = new StringMap();

	HookEvent("round_start", Event_RoundStart, EventHookMode_PostNoCopy);
	HookEvent("map_transition", Event_Done, EventHookMode_PostNoCopy);
	HookEvent("finale_win", Event_Won, EventHookMode_PostNoCopy);
	HookEvent("mission_lost", Event_Lost, EventHookMode_PostNoCopy);
	HookEvent("player_incapacitated", Event_Down);
	HookEvent("player_death", Event_Death);
	HookEvent("infected_death", Event_Zombie);
	HookEvent("revive_success", Event_Revive);
	HookEvent("heal_success", Event_Heal);
	HookEvent("weapon_fire", Event_Fire);
	HookEvent("infected_hurt", Event_ZombieHurt);
	HookEvent("witch_killed", Event_WitchKilled);
	HookEvent("witch_harasser_set", Event_WitchAngry);
	HookEvent("player_now_it", Event_Bile);
	HookEvent("player_ledge_grab", Event_Ledge);
	HookEvent("tongue_grab", Event_Caught);
	HookEvent("lunge_pounce", Event_Caught);
	HookEvent("jockey_ride", Event_Caught);
	HookEvent("charger_pummel_start", Event_Caught);
	HookEvent("tongue_pull_stopped", Event_Saved);
	HookEvent("choke_stopped", Event_Saved);
	HookEvent("pounce_stopped", Event_Saved);
	HookEvent("jockey_ride_end", Event_SavedBy);
	HookEvent("charger_pummel_end", Event_SavedBy);
	HookEvent("survivor_rescued", Event_Closet);
	HookEvent("defibrillator_used", Event_Defib);
	HookEvent("pills_used", Event_Pills);
	HookEvent("adrenaline_used", Event_Adrenaline);
	HookEvent("weapon_given", Event_Given);
	HookEvent("player_shoved", Event_Shove);
	HookEvent("entity_shoved", Event_Shove);
	HookEvent("player_jump", Event_Jump);
	CreateTimer(float(PLAY_CHECK), Timer_Playing, _, TIMER_REPEAT);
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
	g_stats.Clear();
	g_weapons.Clear();
	g_started = GetTime();
}

void Event_Done(Event event, const char[] name, bool dontBroadcast)
{
	Survived();
	Write("done");
}

void Event_Won(Event event, const char[] name, bool dontBroadcast)
{
	Survived();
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

// Adds to one of the lists that only hold what really happened.
void Count(StringMap list, int client, const char[] what, int amount = 1)
{
	int i = g_started && amount > 0 && IsSurvivor(client) ? Find(client) : -1;
	if (i == -1)
		return;
	Person p;
	char key[64];
	int before;
	g_people.GetArray(i, p);
	FormatEx(key, sizeof(key), "%s\t%s", p.id, what);
	list.GetValue(key, before);
	list.SetValue(key, before + amount);
}

void Stat(int client, const char[] what, int amount = 1)
{
	Count(g_stats, client, what, amount);
}

void Kill(int client, const char[] weapon, bool headshot)
{
	if (StrEqual(weapon, "dual_pistols"))
		Count(g_weapons, client, "pistol");
	else if (StrEqual(weapon, "entityflame"))
		Count(g_weapons, client, "inferno");
	else
		Count(g_weapons, client, weapon[0] && !StrEqual(weapon, "player") ? weapon : "other");
	if (headshot)
		Stat(client, "headshots");
}

int User(Event event, const char[] field)
{
	return GetClientOfUserId(event.GetInt(field));
}

bool IsSurvivor(int client)
{
	return client > 0 && client <= MaxClients && IsClientInGame(client) && GetClientTeam(client) == TEAM_SURVIVOR;
}

bool IsInfected(int client)
{
	return client > 0 && client <= MaxClients && IsClientInGame(client) && GetClientTeam(client) == TEAM_INFECTED;
}

bool IsDown(int client)
{
	return GetEntProp(client, Prop_Send, "m_isIncapacitated") != 0;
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
	g_wasDown[victim] = IsDown(victim);
	return Plugin_Continue;
}

void Hook_DamagePost(int victim, int attacker, int inflictor, float damage, int type)
{
	if (!g_started)
		return;
	int now = Health(victim), lost = g_healthBefore[victim] - now;
	if (lost < 0)
		lost = g_healthBefore[victim];   // just went down, and got new health for lying on the ground
	if (IsInfected(victim))
	{
		if (IsSurvivor(attacker) && !g_wasDown[victim])   // a dying Tank counts as down
		{
			Stat(attacker, GetEntProp(victim, Prop_Send, "m_zombieClass") == TANK ? "tank_damage" : "special_damage", lost);
			BulletHit(attacker, type);
		}
		return;
	}
	if (!IsFriendlyFire(attacker, victim))
	{
		if (IsSurvivor(victim) && !IsSurvivor(attacker) && !g_wasDown[victim])
			Stat(victim, "taken", lost);
		return;
	}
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
		static const char kinds[][] = { "", "smokers", "boomers", "hunters", "spitters", "jockeys", "chargers", "", "tanks" };
		char weapon[32];
		int kind = GetEntProp(victim, Prop_Send, "m_zombieClass");
		Add(attacker, Person::specials);
		if (kind > 0 && kind < sizeof(kinds) && kinds[kind][0])
			Stat(attacker, kinds[kind]);
		event.GetString("weapon", weapon, sizeof(weapon));
		Kill(attacker, weapon, event.GetBool("headshot"));
	}
}

void Event_Zombie(Event event, const char[] name, bool dontBroadcast)
{
	int attacker = User(event, "attacker"), weapon = event.GetInt("weapon_id");
	Add(attacker, Person::zombies);
	if (event.GetBool("blast"))
		Kill(attacker, "explosion", false);
	else if (attacker > 0 && g_burnTick[attacker] == GetGameTickCount())
		Kill(attacker, "inferno", false);
	else
		Kill(attacker, weapon > 0 && weapon < sizeof(g_weaponName) ? g_weaponName[weapon] : "", event.GetBool("headshot"));
}

// One shot counts as one hit, also when it goes through several zombies or is made of many pellets.
void BulletHit(int client, int type)
{
	if (!(type & DMG_BULLET) || g_hitTick[client] == GetGameTickCount())
		return;
	g_hitTick[client] = GetGameTickCount();
	Stat(client, "hits");
}

void Event_Fire(Event event, const char[] name, bool dontBroadcast)
{
	char weapon[32];
	int client = User(event, "userid"), id = event.GetInt("weaponid");
	event.GetString("weapon", weapon, sizeof(weapon));
	if (id > 0 && id < sizeof(g_weaponName))
		strcopy(g_weaponName[id], sizeof(g_weaponName[]), weapon);
	if (StrEqual(weapon, "molotov"))
		Stat(client, "molotovs");
	else if (StrEqual(weapon, "pipe_bomb"))
		Stat(client, "pipe_bombs");
	else if (StrEqual(weapon, "vomitjar"))
		Stat(client, "bile_jars");
	else if (StrContains(weapon, "rifle") != -1 || StrContains(weapon, "smg") != -1 || StrContains(weapon, "shotgun") != -1
		|| StrContains(weapon, "sniper") != -1 || StrContains(weapon, "pistol") != -1)
		Stat(client, "shots");
}

void Event_ZombieHurt(Event event, const char[] name, bool dontBroadcast)
{
	int attacker = User(event, "attacker"), zombie = event.GetInt("entityid");
	if (!IsSurvivor(attacker))
		return;
	BulletHit(attacker, event.GetInt("type"));
	if (event.GetInt("type") & DMG_BURN)
		g_burnTick[attacker] = GetGameTickCount();
	char class[16];
	if (IsValidEntity(zombie) && GetEntityClassname(zombie, class, sizeof(class)) && StrEqual(class, "witch"))
		Stat(attacker, "witch_damage", event.GetInt("amount"));
}

void Event_WitchKilled(Event event, const char[] name, bool dontBroadcast)
{
	Stat(User(event, "userid"), "witches");
}

void Event_WitchAngry(Event event, const char[] name, bool dontBroadcast)
{
	if (event.GetBool("first"))
		Stat(User(event, "userid"), "witches_startled");
}

void Event_Bile(Event event, const char[] name, bool dontBroadcast)
{
	int victim = User(event, "userid");
	if (IsSurvivor(victim))
		Stat(victim, "biled");
}

void Event_Ledge(Event event, const char[] name, bool dontBroadcast)
{
	Stat(User(event, "userid"), "ledges");
}

void Event_Caught(Event event, const char[] name, bool dontBroadcast)
{
	Stat(User(event, "victim"), "caught");
}

void Event_Saved(Event event, const char[] name, bool dontBroadcast)
{
	Saved(User(event, "userid"), User(event, "victim"));
}

void Event_SavedBy(Event event, const char[] name, bool dontBroadcast)
{
	Saved(User(event, "rescuer"), User(event, "victim"));
}

// The game can report one rescue twice, once for the pull and once for the choke.
void Saved(int rescuer, int victim)
{
	if (!IsSurvivor(rescuer) || !IsSurvivor(victim) || rescuer == victim || FloatAbs(GetGameTime() - g_savedAt[victim]) < 1.0)
		return;
	g_savedAt[victim] = GetGameTime();
	Stat(rescuer, "saves");
}

void Event_Closet(Event event, const char[] name, bool dontBroadcast)
{
	Stat(User(event, "rescuer"), "closets");
}

void Event_Defib(Event event, const char[] name, bool dontBroadcast)
{
	Stat(User(event, "userid"), "defibs");
}

void Event_Pills(Event event, const char[] name, bool dontBroadcast)
{
	Stat(User(event, "userid"), "pills");
}

void Event_Adrenaline(Event event, const char[] name, bool dontBroadcast)
{
	Stat(User(event, "userid"), "adrenaline");
}

void Event_Given(Event event, const char[] name, bool dontBroadcast)
{
	int weapon = event.GetInt("weapon");
	if (weapon == WEAPON_PILLS || weapon == WEAPON_ADRENALINE)
		Stat(User(event, "giver"), "gifts");
}

void Event_Shove(Event event, const char[] name, bool dontBroadcast)
{
	Stat(User(event, "attacker"), "shoves");
}

void Event_Jump(Event event, const char[] name, bool dontBroadcast)
{
	Stat(User(event, "userid"), "jumps");
}

Action Timer_Playing(Handle timer)
{
	for (int i = 1; i <= MaxClients; i++)
	{
		if (IsSurvivor(i))
			Stat(i, "seconds", PLAY_CHECK);
	}
	return Plugin_Continue;
}

// Everyone still standing at the end of a chapter.
void Survived()
{
	for (int i = 1; i <= MaxClients; i++)
	{
		if (IsSurvivor(i) && IsPlayerAlive(i))
			Stat(i, "survived");
	}
}

void Event_Revive(Event event, const char[] name, bool dontBroadcast)
{
	Add(GetClientOfUserId(event.GetInt("userid")), Person::revives);
}

void Event_Heal(Event event, const char[] name, bool dontBroadcast)
{
	Stat(User(event, "userid"), "medkits");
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
	WriteList(file, "hit", g_hits);
	WriteList(file, "stat", g_stats);
	WriteList(file, "weapon", g_weapons);
	delete file;
}

void WriteList(File file, const char[] kind, StringMap list)
{
	StringMapSnapshot keys = list.Snapshot();
	for (int i = 0; i < keys.Length; i++)
	{
		char key[64];
		int amount;
		keys.GetKey(i, key, sizeof(key));
		list.GetValue(key, amount);
		file.WriteLine("%s\t%s\t%d", kind, key, amount);
	}
	delete keys;
}
