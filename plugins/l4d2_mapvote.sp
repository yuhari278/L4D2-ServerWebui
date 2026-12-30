// Lets players choose the next campaign from chat with !mapvote.
//
// !mapvote shows a menu of every campaign on the server. !mapvote urban picks the one with that name.
// Everyone then votes yes or no. A player who is alone goes straight to the campaign.
//
// After a finale, the credits and statistics always play to the end. The game leaves when they are over
// or when everyone has skipped them. Screens are black by then, so nobody would see a menu. This plugin
// starts the next campaign instead of sending everyone to the lobby, and asks there if they want another one.
// If a vote passes during the credits, its campaign is the next one and nobody is asked again.
//
// l4d2.sh writes the list of campaigns, one per line:
// first map <tab> 1 for a Workshop map <tab> title <tab> all its maps, with commas around each

#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <dhooks>

#define VOTE_SECONDS 20
#define WAIT_SECONDS 60      // after a vote that didn't pass
#define TIP_SECONDS 30.0
#define MAX_CAMPAIGNS 200
#define NEXT_SECONDS 30      // the vote in the next campaign
#define NEXT_CHOICES 6
#define CREDITS_WAIT 8       // the longest wait for someone whose credits play slower
#define CALM_SECONDS 3       // everyone has loaded and can look around for this long before the vote
#define ARRIVE_SECONDS 90    // ask anyway after this long

native bool L4D2Password_IsWaiting(int client);

enum struct Campaign
{
	char map[64];
	char title[64];
	bool workshop;
	char chapters[1024];
}

ConVar g_enabled;
ConVar g_afterFinale;
ArrayList g_campaigns;
Campaign g_next;
bool g_changing;
bool g_won;                   // the rescue left: the credits are next or already playing
bool g_leaving;               // the credits are over
bool g_chosen;                // a vote passed during the credits
bool g_ask;                   // ask for another campaign once everyone has arrived
bool g_creditsDone[MAXPLAYERS + 1];
int g_waited;
int g_calm;
int g_voters;
int g_nextVote;
int g_told[MAXPLAYERS + 1];   // user ID that has seen the tip

public Plugin myinfo =
{
	name = "L4D2 Map Vote",
	author = "l4d2-server",
	description = "Lets players choose the next campaign with !mapvote",
	version = "1.2",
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
	g_afterFinale = CreateConVar("l4d2_mapvote_finale", "1", "After the credits, start the next campaign and vote there instead of going to the lobby. 0 = off", FCVAR_NOTIFY, true, 0.0, true, 1.0);
	AutoExecConfig(true, "l4d2_mapvote");
	g_campaigns = new ArrayList(sizeof(Campaign));
	RegConsoleCmd("sm_mapvote", Command_MapVote, "Choose the next campaign");
	AddCommandListener(Command_CreditsDone, "outtro_stats_done");
	HookEvent("finale_vehicle_leaving", Event_Won, EventHookMode_PostNoCopy);
	HookEvent("finale_win", Event_Won, EventHookMode_PostNoCopy);
	HookEvent("round_start", Event_RoundStart, EventHookMode_PostNoCopy);

	// Without this the rest still works, and a finale ends in the lobby as usual.
	GameData data = new GameData("l4d2_mapvote");
	DynamicDetour leave = data ? DynamicDetour.FromConf(data, "CDirector::StartScenarioExit") : null;
	if (!leave || !leave.Enable(Hook_Pre, Detour_Exit))
		LogError("The game has changed, so there is no vote after a finale until this kit is updated");
	delete leave;
	delete data;
}

void Event_Won(Event event, const char[] name, bool dontBroadcast)
{
	if (!g_won)
	{
		for (int i = 1; i <= MaxClients; i++)
			g_creditsDone[i] = false;
	}
	g_won = true;
}

void Event_RoundStart(Event event, const char[] name, bool dontBroadcast)
{
	g_won = g_leaving = g_chosen = false;
}

// The game wants to leave: the credits are over, or everyone skipped them.
MRESReturn Detour_Exit()
{
	if (!g_won || !g_enabled.BoolValue || !g_afterFinale.BoolValue)
		return MRES_Ignored;
	if (!g_leaving)
	{
		LoadCampaigns();
		if (!g_campaigns.Length)
			return MRES_Ignored;
		g_leaving = true;
		g_waited = 0;
		CreateTimer(1.0, Timer_AfterCredits, _, TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE);
	}
	return MRES_Supercede;
}

public void OnMapStart()
{
	g_changing = g_won = g_leaving = g_chosen = false;
	g_nextVote = 0;
	if (g_ask)
	{
		g_ask = false;
		g_waited = g_calm = 0;
		CreateTimer(1.0, Timer_Arriving, _, TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE);
	}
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
	char path[PLATFORM_MAX_PATH], line[1400];
	BuildPath(Path_SM, path, sizeof(path), "data/l4d2_campaigns.txt");
	File file = OpenFile(path, "r");
	if (!file)
		return;
	while (g_campaigns.Length < MAX_CAMPAIGNS && file.ReadLine(line, sizeof(line)))
	{
		char part[4][1024];
		Campaign c;
		TrimString(line);
		if (ExplodeString(line, "\t", part, sizeof(part), sizeof(part[])) != 4 || !IsMapValid(part[0]))
			continue;
		strcopy(c.map, sizeof(c.map), part[0]);
		strcopy(c.title, sizeof(c.title), part[2]);
		c.workshop = StrEqual(part[1], "1");
		strcopy(c.chapters, sizeof(c.chapters), part[3]);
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
	else if (g_changing || g_leaving)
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
	vote.SetTitle(g_won ? "After the credits, play %s?" : "Leave this map and play %s?", g_next.title);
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
	if (g_won && !g_leaving)
	{
		g_chosen = true;
		PrintToChatAll("\x04[Maps]\x01 Next: \x05%s\x01, right after the credits.", g_next.title);
		return;
	}
	g_changing = true;
	PrintToChatAll("\x04[Maps]\x01 Next: \x05%s\x01. Changing in 5 seconds.", g_next.title);
	LogMessage("Changing to %s (%s)", g_next.title, g_next.map);
	CreateTimer(5.0, Timer_Change, _, TIMER_FLAG_NO_MAPCHANGE);
}

Action Timer_Change(Handle timer)
{
	// The rescue left during the countdown: let the credits play first.
	if (g_won && !g_leaving)
	{
		g_changing = false;
		g_chosen = true;
		return Plugin_Stop;
	}
	// Only names from the list get here, and IsMapValid has checked them.
	ServerCommand("changelevel %s", g_next.map);
	g_changing = false;
	return Plugin_Stop;
}

// ----- after the credits -----

// Every player's game says when its credits are over. The first one makes the server want to leave.
Action Command_CreditsDone(int client, const char[] command, int args)
{
	if (client > 0 && client <= MaxClients)
		g_creditsDone[client] = true;
	return Plugin_Continue;
}

Action Timer_AfterCredits(Handle timer)
{
	if (++g_waited < CREDITS_WAIT)
	{
		for (int i = 1; i <= MaxClients; i++)
		{
			if (IsClientInGame(i) && !IsFakeClient(i) && !g_creditsDone[i])
				return Plugin_Continue;
		}
	}
	if (!g_chosen)
	{
		g_campaigns.GetArray(CampaignAfter(CurrentCampaign()), g_next);
		g_ask = true;
	}
	LogMessage("The credits are over. Next: %s (%s)", g_next.title, g_next.map);
	ServerCommand("changelevel %s", g_next.map);
	return Plugin_Stop;
}

// Waits until everyone is in the new campaign and the intro scene is over. It hides menus too.
Action Timer_Arriving(Handle timer)
{
	bool calm = true;
	int voters[MAXPLAYERS], count;
	for (int i = 1; i <= MaxClients; i++)
	{
		if (IsClientConnected(i) && !IsClientInGame(i) && !IsFakeClient(i))
			calm = false;
		if (!IsClientInGame(i) || !CanVote(i))
			continue;
		voters[count++] = i;
		if (GetEntPropEnt(i, Prop_Send, "m_hViewEntity") > 0 || GetEntityFlags(i) & FL_FROZEN)
			calm = false;
	}
	if (!count)
		return Plugin_Continue;   // nobody is in yet
	g_waited++;
	g_calm = calm ? g_calm + 1 : 0;
	if (g_calm < CALM_SECONDS && g_waited < ARRIVE_SECONDS)
		return Plugin_Continue;
	if (g_enabled.BoolValue && !g_changing && !IsVoteInProgress())
		AskHere(voters, count);
	return Plugin_Stop;
}

void AskHere(int[] voters, int count)
{
	LoadCampaigns();
	int now = CurrentCampaign();
	if (now == -1)
		return;
	Campaign c;
	g_campaigns.GetArray(now, c);
	Menu vote = new Menu(Menu_Next);
	vote.VoteResultCallback = Votes_Next;
	vote.SetTitle("Play %s, or another campaign?", c.title);
	vote.AddItem("stay", "Stay here");
	ArrayList others = new ArrayList();
	for (int i = 0; i < g_campaigns.Length; i++)
	{
		if (i != now)
			others.Push(i);
	}
	while (others.Length && vote.ItemCount < NEXT_CHOICES)
	{
		int pick = GetRandomInt(0, others.Length - 1);
		AddCampaign(vote, others.Get(pick));
		others.Erase(pick);
	}
	delete others;
	vote.ExitButton = false;
	if (vote.DisplayVote(voters, count, NEXT_SECONDS))
		PrintToChatAll("\x04[Maps]\x01 Stay here, or play another campaign? Vote with the number keys. \x05!mapvote\x01 shows them all.");
	else
		delete vote;
}

void AddCampaign(Menu menu, int index)
{
	Campaign c;
	g_campaigns.GetArray(index, c);
	char text[96];
	FormatEx(text, sizeof(text), "%s%s", c.title, c.workshop ? " (Workshop)" : "");
	menu.AddItem(c.map, text);
}

// The campaign being played, or -1.
int CurrentCampaign()
{
	char map[66];
	GetCurrentMap(map, 64);
	Format(map, sizeof(map), ",%s,", map);
	Campaign c;
	for (int i = 0; i < g_campaigns.Length; i++)
	{
		g_campaigns.GetArray(i, c);
		if (StrContains(c.chapters, map, false) != -1)
			return i;
	}
	return -1;
}

// The next one in the list that nobody has to download.
int CampaignAfter(int now)
{
	Campaign c;
	for (int step = 1; step <= g_campaigns.Length; step++)
	{
		int i = (now + step) % g_campaigns.Length;
		g_campaigns.GetArray(i, c);
		if (!c.workshop)
			return i;
	}
	return 0;
}

int Menu_Next(Menu menu, MenuAction action, int param1, int param2)
{
	if (action == MenuAction_End)
		delete menu;
	return 0;
}

// The most votes win. Staying wins a tie.
void Votes_Next(Menu menu, int votes, int clients, const int[][] clientInfo, int items, const int[][] itemInfo)
{
	char map[64];
	for (int i = 0; i < items && itemInfo[i][VOTEINFO_ITEM_VOTES] == itemInfo[0][VOTEINFO_ITEM_VOTES]; i++)
	{
		menu.GetItem(itemInfo[i][VOTEINFO_ITEM_INDEX], map, sizeof(map));
		if (StrEqual(map, "stay"))
			break;
	}
	int campaign = g_campaigns.FindString(map, Campaign::map);
	if (campaign == -1)
	{
		PrintToChatAll("\x04[Maps]\x01 Staying here. Have fun!");
		return;
	}
	g_campaigns.GetArray(campaign, g_next);
	ChangeSoon();
}
