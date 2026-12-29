// Lets players choose the next campaign from chat with !mapvote.
//
// !mapvote shows a menu of every campaign on the server. !mapvote urban picks the one with that name.
// Everyone then votes yes or no. A player who is alone goes straight to the campaign.
// l4d2.sh writes the list of campaigns, one per line: map <tab> 1 for a Workshop map <tab> title

#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>

#define VOTE_SECONDS 20
#define WAIT_SECONDS 60      // after a vote that didn't pass
#define TIP_SECONDS 30.0
#define MAX_CAMPAIGNS 200

native bool L4D2Password_IsWaiting(int client);

enum struct Campaign
{
	char map[64];
	char title[64];
	bool workshop;
}

ConVar g_enabled;
ArrayList g_campaigns;
Campaign g_next;
bool g_changing;
int g_voters;
int g_nextVote;
int g_told[MAXPLAYERS + 1];   // user ID that has seen the tip

public Plugin myinfo =
{
	name = "L4D2 Map Vote",
	author = "l4d2-server",
	description = "Lets players choose the next campaign with !mapvote",
	version = "1.0",
	url = ""
};

public APLRes AskPluginLoad2(Handle self, bool late, char[] error, int size)
{
	MarkNativeAsOptional("L4D2Password_IsWaiting");
	return APLRes_Success;
}

public void OnPluginStart()
{
	g_enabled = CreateConVar("l4d2_mapvote", "1", "Players can choose the next campaign with !mapvote. 0 = off", FCVAR_NOTIFY, true, 0.0, true, 1.0);
	AutoExecConfig(true, "l4d2_mapvote");
	g_campaigns = new ArrayList(sizeof(Campaign));
	RegConsoleCmd("sm_mapvote", Command_MapVote, "Choose the next campaign");
}

public void OnMapStart()
{
	g_changing = false;
	g_nextVote = 0;
}

public void OnClientPutInServer(int client)
{
	if (IsPlayer(client) && g_told[client] != GetClientUserId(client))
		CreateTimer(TIP_SECONDS, Timer_Tip, GetClientUserId(client), TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE);
}

Action Timer_Tip(Handle timer, int userid)
{
	int client = GetClientOfUserId(userid);
	if (!client || !g_enabled.BoolValue)
		return Plugin_Stop;
	if (!CanVote(client))
		return Plugin_Continue;
	g_told[client] = userid;
	PrintToChat(client, "\x04[Maps]\x01 Want another campaign? Type \x05!mapvote\x01 in chat.");
	return Plugin_Stop;
}

bool IsPlayer(int client)
{
#if defined TESTBOTS
	return IsClientInGame(client);
#else
	return IsClientInGame(client) && !IsFakeClient(client);
#endif
}

// Players who haven't given the password yet can't take part.
bool CanVote(int client)
{
	if (!IsPlayer(client))
		return false;
	return GetFeatureStatus(FeatureType_Native, "L4D2Password_IsWaiting") != FeatureStatus_Available
		|| !L4D2Password_IsWaiting(client);
}

void LoadCampaigns()
{
	g_campaigns.Clear();
	char path[PLATFORM_MAX_PATH], line[256];
	BuildPath(Path_SM, path, sizeof(path), "data/l4d2_campaigns.txt");
	File file = OpenFile(path, "r");
	if (!file)
		return;
	while (g_campaigns.Length < MAX_CAMPAIGNS && file.ReadLine(line, sizeof(line)))
	{
		char part[3][64];
		Campaign c;
		TrimString(line);
		if (ExplodeString(line, "\t", part, sizeof(part), sizeof(part[])) != 3 || !IsMapValid(part[0]))
			continue;
		strcopy(c.map, sizeof(c.map), part[0]);
		strcopy(c.title, sizeof(c.title), part[2]);
		c.workshop = StrEqual(part[1], "1");
		g_campaigns.PushArray(c);
	}
	delete file;
}

// Says why a vote can't start now. Returns true if it can.
bool IsReady(int client)
{
	if (!g_enabled.BoolValue)
		ReplyToCommand(client, "\x04[Maps]\x01 Map votes are turned off.");
	else if (!CanVote(client))
		ReplyToCommand(client, "[Maps] Type the password first.");
	else if (g_changing)
		ReplyToCommand(client, "\x04[Maps]\x01 The campaign is already changing.");
	else if (IsVoteInProgress())
		ReplyToCommand(client, "\x04[Maps]\x01 Wait for the current vote to finish.");
	else if (GetTime() < g_nextVote)
		ReplyToCommand(client, "\x04[Maps]\x01 You can start another vote in %d seconds.", g_nextVote - GetTime());
	else
		return true;
	return false;
}

Action Command_MapVote(int client, int args)
{
	if (client < 1)
	{
		LoadCampaigns();
		ReplyToCommand(client, "Map vote is %s, %d campaigns. Players type !mapvote.", g_enabled.BoolValue ? "on" : "off", g_campaigns.Length);
		return Plugin_Handled;
	}
	if (!IsReady(client))
		return Plugin_Handled;
	LoadCampaigns();
	if (!g_campaigns.Length)
	{
		ReplyToCommand(client, "\x04[Maps]\x01 There is no list of campaigns yet. Ask the host to run ./l4d2.sh settings");
		return Plugin_Handled;
	}
	char wanted[64];
	GetCmdArgString(wanted, sizeof(wanted));
	StripQuotes(wanted);
	TrimString(wanted);

	Menu menu = new Menu(Menu_Campaign);
	menu.SetTitle("Which campaign?");
	Campaign c;
	int found, last;
	for (int i = 0; i < g_campaigns.Length; i++)
	{
		g_campaigns.GetArray(i, c);
		if (wanted[0] && StrContains(c.title, wanted, false) == -1)
			continue;
		char text[96];
		FormatEx(text, sizeof(text), "%s%s", c.title, c.workshop ? " (Workshop)" : "");
		menu.AddItem(c.map, text);
		last = i;
		found++;
	}
	if (found > 1)
	{
		menu.Display(client, 30);
		return Plugin_Handled;
	}
	delete menu;
	if (found == 1)
		Propose(client, last);
	else
		ReplyToCommand(client, "\x04[Maps]\x01 No campaign has \"%s\" in its name. Type \x05!mapvote\x01 to see them all.", wanted);
	return Plugin_Handled;
}

int Menu_Campaign(Menu menu, MenuAction action, int client, int item)
{
	if (action == MenuAction_End)
	{
		delete menu;
	}
	else if (action == MenuAction_Select && IsReady(client))
	{
		char map[64];
		menu.GetItem(item, map, sizeof(map));
		int i = g_campaigns.FindString(map, Campaign::map);
		if (i != -1)
			Propose(client, i);
	}
	return 0;
}

void Propose(int client, int index)
{
	g_campaigns.GetArray(index, g_next);
	int voters[MAXPLAYERS];
	g_voters = 0;
	for (int i = 1; i <= MaxClients; i++)
	{
		if (CanVote(i))
			voters[g_voters++] = i;
	}
	if (g_next.workshop)
		PrintToChatAll("\x04[Maps]\x01 %s is a Workshop map. Subscribe to it first, or you'll be disconnected.", g_next.title);
	if (g_voters < 2)
	{
		ChangeSoon();
		return;
	}
	PrintToChatAll("\x04[Maps]\x01 %N wants to play \x05%s\x01. Vote now!", client, g_next.title);
	Menu vote = new Menu(Menu_Vote);
	vote.SetTitle("Leave this map and play %s?", g_next.title);
	vote.AddItem("yes", "Yes");
	vote.AddItem("no", "No");
	vote.ExitButton = false;
	if (!vote.DisplayVote(voters, g_voters, VOTE_SECONDS))
	{
		delete vote;
		PrintToChatAll("\x04[Maps]\x01 The vote couldn't start. Try again.");
	}
}

int Menu_Vote(Menu menu, MenuAction action, int param1, int param2)
{
	if (action == MenuAction_End)
	{
		delete menu;
	}
	else if (action == MenuAction_VoteEnd)
	{
		char winner[8];
		int votes, total;
		menu.GetItem(param1, winner, sizeof(winner));
		GetMenuVoteInfo(param2, votes, total);
		Decide(StrEqual(winner, "yes") ? votes : total - votes, total);
	}
	else if (action == MenuAction_VoteCancel)
	{
		Decide(0, 0);
	}
	return 0;
}

// Passes when at least half of the players voted and most of them said yes.
void Decide(int yes, int total)
{
	if (yes * 2 > total && total * 2 >= g_voters)
	{
		ChangeSoon();
		return;
	}
	g_nextVote = GetTime() + WAIT_SECONDS;
	PrintToChatAll("\x04[Maps]\x01 Staying here. %d of %d voted yes.", yes, g_voters);
}

void ChangeSoon()
{
	g_changing = true;
	PrintToChatAll("\x04[Maps]\x01 Next: \x05%s\x01. Changing in 5 seconds.", g_next.title);
	LogMessage("Changing to %s (%s)", g_next.title, g_next.map);
	CreateTimer(5.0, Timer_Change, _, TIMER_FLAG_NO_MAPCHANGE);
}

Action Timer_Change(Handle timer)
{
	// Only names from the list get here, and IsMapValid has checked them.
	ServerCommand("changelevel %s", g_next.map);
	g_changing = false;
	return Plugin_Stop;
}
