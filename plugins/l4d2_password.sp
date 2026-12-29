// Join password that works in L4D2, also for players who already have the game open.
//
// The game's own sv_password leaves players stuck on the menu background, because the client's
// password window is broken (github.com/ValveSoftware/Source-1-Games/issues/3416). The server keeps
// sv_password empty, and this plugin lets a player in when one of these is true:
//   - the server remembers their Steam account from an earlier visit
//   - they set the password in their game before joining (sv_password or setinfo pw)
//   - they type the password in chat after joining. Nobody else sees it.
// Until then they can't move, talk or vote. Anyone who gives the right password is remembered.
// l4d2.sh forgets everyone when the password changes.

#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <sdktools>

#define TICK_SECONDS 2.0
#define ASKS 2               // times to ask the player's game before asking the player
#define CHAT_TICKS 45        // 90 seconds to type the password
#define SILENT_TICKS 90      // 3 minutes for a game that never answers, such as a very slow PC
#define MAX_WRONG 5
#define LOCKOUT_SECONDS 600

ConVar g_password;
StringMap g_friends;                   // Steam IDs that gave the right password before
StringMap g_locked;                    // Steam ID -> time when it may try again
char g_file[PLATFORM_MAX_PATH];
int g_allowed[MAXPLAYERS + 1];         // user ID that may play
bool g_waiting[MAXPLAYERS + 1];
int g_ticks[MAXPLAYERS + 1];
int g_chatTicks[MAXPLAYERS + 1];
int g_answers[MAXPLAYERS + 1];
int g_wrong[MAXPLAYERS + 1];

public Plugin myinfo =
{
	name = "L4D2 Join Password",
	author = "l4d2-server",
	description = "Asks new players for a password once and remembers them",
	version = "2.1",
	url = ""
};

// For the kit's other plugins: has this player still to give the password?
public APLRes AskPluginLoad2(Handle self, bool late, char[] error, int size)
{
	CreateNative("L4D2Password_IsWaiting", Native_IsWaiting);
	RegPluginLibrary("l4d2_password");
	return APLRes_Success;
}

any Native_IsWaiting(Handle plugin, int params)
{
	int client = GetNativeCell(1);
	return client > 0 && client <= MaxClients && g_waiting[client];
}

public void OnPluginStart()
{
	// Protected: players can't read the value from the server.
	g_password = CreateConVar("l4d2_join_password", "", "Password new players must give once. Empty = anyone can join", FCVAR_PROTECTED);
	AutoExecConfig(true, "l4d2_password");
	g_locked = new StringMap();
	g_friends = new StringMap();
	BuildPath(Path_SM, g_file, sizeof(g_file), "data/l4d2_password_friends.txt");
	File file = OpenFile(g_file, "r");
	if (file)
	{
		char line[192], id[64];
		while (file.ReadLine(line, sizeof(line)))
		{
			TrimString(line);
			BreakString(line, id, sizeof(id));
			if (id[0])
			{
				g_friends.SetValue(id, 1);
			}
		}
		delete file;
	}
	char blocked[][] = { "callvote", "vote", "jointeam", "chooseteam", "go_away_from_keyboard", "kill", "explode" };
	for (int i = 0; i < sizeof(blocked); i++)
	{
		AddCommandListener(Command_Block, blocked[i]);
	}
}

public void OnClientDisconnect(int client)
{
	g_waiting[client] = false;
}

public void OnClientPutInServer(int client)
{
	g_waiting[client] = false;
#if !defined TESTBOTS
	if (IsFakeClient(client))
	{
		return;
	}
#endif
	int userid = GetClientUserId(client);
	char wanted[128];
	g_password.GetString(wanted, sizeof(wanted));
	if (!wanted[0] || g_allowed[client] == userid || IsFriend(client))
	{
		g_allowed[client] = userid;
		return;
	}
	g_allowed[client] = 0;
	g_ticks[client] = g_chatTicks[client] = g_answers[client] = g_wrong[client] = 0;
	g_waiting[client] = true;
	SetClientListeningFlags(client, VOICE_MUTED);
	CreateTimer(TICK_SECONDS, Timer_Check, userid, TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE);
}

Action Timer_Check(Handle timer, int userid)
{
	int client = GetClientOfUserId(userid);
	if (!client || !IsClientInGame(client) || !g_waiting[client])
	{
		return Plugin_Stop;
	}
	char sent[128], id[64];
	int until;
	if (GetId(client, id, sizeof(id), false) && g_locked.GetValue(id, until) && GetTime() < until)
	{
		g_waiting[client] = false;
		KickClient(client, "Too many wrong passwords. Try again in 10 minutes");
		return Plugin_Stop;
	}
	if (IsFriend(client))
	{
		Allow(client, "remembered");
		return Plugin_Stop;
	}
	if (GetClientInfo(client, "pw", sent, sizeof(sent)) && IsRight(sent))
	{
		Allow(client, "setinfo");
		return Plugin_Stop;
	}
	g_ticks[client]++;
	if (g_answers[client] < ASKS * 2)
	{
		Ask(client, "pw");
		Ask(client, "sv_password");
		if (!g_waiting[client])
		{
			return Plugin_Stop;
		}
		if (g_ticks[client] < SILENT_TICKS)
		{
			return Plugin_Continue;
		}
	}
	if (g_chatTicks[client]++ >= CHAT_TICKS || g_ticks[client] >= SILENT_TICKS + CHAT_TICKS)
	{
		LogMessage("Kicked %L: no password", client);
		KickClient(client, "This server needs a password. Join again and type it in chat");
		return Plugin_Stop;
	}
	PrintHintText(client, "PRIVATE SERVER\nPress Y and type the password, then press Enter");
	if (g_chatTicks[client] % 5 == 1)
	{
		PrintToChat(client, "\x04[Private server]\x01 Press \x05Y\x01, type the password and press Enter. Nobody else sees it, and you only need to do this once.");
	}
	return Plugin_Continue;
}

public Action OnClientSayCommand(int client, const char[] command, const char[] args)
{
	if (client < 1 || !g_waiting[client])
	{
		return Plugin_Continue;
	}
	char text[128];
	strcopy(text, sizeof(text), args);
	StripQuotes(text);
	TrimString(text);
	if (IsRight(text))
	{
		Allow(client, "chat");
		PrintToChat(client, "\x04[Private server]\x01 You're in! Next time you won't need the password.");
	}
	else if (text[0] && ++g_wrong[client] >= MAX_WRONG)
	{
		char id[64];
		if (GetId(client, id, sizeof(id), false))
		{
			g_locked.SetValue(id, GetTime() + LOCKOUT_SECONDS);
		}
		LogMessage("Kicked %L: too many wrong passwords", client);
		g_waiting[client] = false;
		KickClient(client, "Too many wrong passwords. Try again in 10 minutes");
	}
	else if (text[0])
	{
		PrintToChat(client, "\x04[Private server]\x01 That's not the password. Check capital letters and try again.");
	}
	return Plugin_Stop;    // never show what a waiting player types
}

public Action OnPlayerRunCmd(int client, int &buttons, int &impulse, float vel[3], float angles[3], int &weapon)
{
	if (!g_waiting[client])
	{
		return Plugin_Continue;
	}
	buttons = impulse = weapon = 0;
	vel[0] = vel[1] = vel[2] = 0.0;
	return Plugin_Changed;
}

Action Command_Block(int client, const char[] command, int argc)
{
	return client > 0 && g_waiting[client] ? Plugin_Stop : Plugin_Continue;
}

void Allow(int client, const char[] how)
{
	g_waiting[client] = false;
	g_allowed[client] = GetClientUserId(client);
	SetClientListeningFlags(client, VOICE_NORMAL);
	PrintHintText(client, " ");
	LogMessage("Let in %L: %s", client, how);

	char id[64];
	int known;
	if (GetId(client, id, sizeof(id), true) && !g_friends.GetValue(id, known))
	{
		g_friends.SetValue(id, 1);
		File file = OpenFile(g_file, "a");
		if (file)
		{
			file.WriteLine("%s %N", id, client);
			delete file;
		}
		else
		{
			LogError("Could not write %s", g_file);
		}
	}
}

bool IsRight(const char[] value)
{
	char wanted[128];
	g_password.GetString(wanted, sizeof(wanted));
	return wanted[0] && StrEqual(value, wanted);
}

// Only counts a Steam ID that Steam has confirmed.
bool IsFriend(int client)
{
	char id[64];
	int known;
	return GetId(client, id, sizeof(id), true) && g_friends.GetValue(id, known);
}

bool GetId(int client, char[] id, int size, bool confirmed)
{
#if defined TESTBOTS
	return GetClientInfo(client, confirmed ? "id" : "rawid", id, size) && id[0];
#else
	return GetClientAuthId(client, AuthId_SteamID64, id, size, confirmed);
#endif
}

void Ask(int client, const char[] name)
{
#if defined TESTBOTS
	// Bots can't be asked, so tests put the answers in made-up info keys.
	char key[32], value[128];
	FormatEx(key, sizeof(key), "ask_%s", name);
	GetClientInfo(client, key, value, sizeof(value));
	if (!StrEqual(value, "silent"))
	{
		Answer(QUERYCOOKIE_FAILED, client, value[0] ? ConVarQuery_Okay : ConVarQuery_NotFound, name, value, GetClientUserId(client));
	}
#else
	QueryClientConVar(client, name, Answer, GetClientUserId(client));
#endif
}

void Answer(QueryCookie cookie, int client, ConVarQueryResult result, const char[] name, const char[] value, any userid)
{
#pragma unused cookie
	if (client < 1 || GetClientOfUserId(userid) != client || !g_waiting[client])
	{
		return;
	}
	g_answers[client]++;
	if (result == ConVarQuery_Okay && IsRight(value))
	{
		Allow(client, name);
	}
}
