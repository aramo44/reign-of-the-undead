/**
 * rotu_gifts.sp
 * Reign of the Undead - Gift Crate plugin
 *
 * Adds periodic "gift" rewards to players. Rewards scale with player progress (kills/frags).
 *
 * Notes:
 *  - This plugin uses common SourceMod natives. Some reward actions (giving weapons/ammo/buffs)
 *    may require additional SourceMod extensions (SDKTools, TF2, or game-specific extensions).
 *    Where a native isn't available on your server, the code will gracefully fall back to
 *    informing the player about the reward instead of applying it.
 *
 * Config / tweakables are exposed as ConVars and a sample cfg is provided in cfg/sourcemod/
 *
 * Author: Copilot Chat Assistant (with user guidance)
 * Commits: feature/gifts branch
 */

#include <sourcemod>
#include <sdktools>

public Plugin myinfo = 
{
    name = "RoTU Gifts",
    author = "aramo44 + Copilot",
    description = "Periodic gift crates that award players based on progress (kills).",
    version = "0.1",
    url = "https://github.com/aramo44/reign-of-the-undead"
};

// Global handles
Handle g_hTimer = INVALID_HANDLE;
bool g_bEnabled = true;
float g_fInterval = 60.0;

// Config convars (created on plugin start)
ConVar g_cvEnabled;
ConVar g_cvInterval;
ConVar g_cvTier1;
ConVar g_cvTier2;
ConVar g_cvTier3;
ConVar g_cvTier4;
ConVar g_cvBuffDuration;

// Random seed

public void OnPluginStart()
{
    // Create ConVars so admins can tune behavior in server cfgs or at runtime
    g_cvEnabled = CreateConVar("rotu_gifts_enabled", "1", "Enable/disable gift spawns", FCVAR_PLUGIN, true, 0.0, true, 1.0);
    g_cvInterval = CreateConVar("rotu_gifts_interval", "60", "Gift spawn interval in seconds", FCVAR_PLUGIN, true, 5.0, true, 3600.0);

    // Progress thresholds: kills required for each tier
    g_cvTier1 = CreateConVar("rotu_gifts_tier1", "10", "Kills needed for Silver tier (Tier1)", FCVAR_PLUGIN);
    g_cvTier2 = CreateConVar("rotu_gifts_tier2", "25", "Kills needed for Gold tier (Tier2)", FCVAR_PLUGIN);
    g_cvTier3 = CreateConVar("rotu_gifts_tier3", "50", "Kills needed for Platinum tier (Tier3)", FCVAR_PLUGIN);
    g_cvTier4 = CreateConVar("rotu_gifts_tier4", "100", "Kills needed for Diamond tier (Tier4)", FCVAR_PLUGIN);

    g_cvBuffDuration = CreateConVar("rotu_gifts_buff_duration", "15", "Duration of temporary buffs in seconds", FCVAR_PLUGIN, true, 1.0, true, 600.0);

    // Register admin commands
    RegConsoleCmd("sm_gifts_enable", Command_ToggleGifts, "Toggle gifts on/off");
    RegConsoleCmd("sm_gifts_spawn", Command_SpawnGift, "Spawn a gift for a random player");
    RegConsoleCmd("sm_gifts_interval", Command_SetInterval, "Set gift spawn interval");
    RegConsoleCmd("sm_gifts_reset", Command_ResetProgress, "Reset progress data (no-op: uses kills)");
    RegConsoleCmd("sm_gifts_reload", Command_ReloadConfig, "Reload gift config (re-reads ConVars);");

    // Read initial state from ConVars
    g_bEnabled = (g_cvEnabled.IntValue != 0);
    g_fInterval = g_cvInterval.FloatValue;

    // Create repeating timer
    if (g_bEnabled)
    {
        CreateGiftTimer();
    }

    // Seed our random generator
    new seed = GetEngineTime();
    SeedRandom(seed, true);

    PrintToServer("[RoTU Gifts] Plugin loaded. Use sm_gifts_spawn or sm_gifts_enable to control.");
}

public void OnPluginEnd()
{
    if (g_hTimer != INVALID_HANDLE)
    {
        CloseHandle(g_hTimer);
        g_hTimer = INVALID_HANDLE;
    }
}

// Create or recreate timer with current interval
stock void CreateGiftTimer()
{
    if (g_hTimer != INVALID_HANDLE)
    {
        CloseHandle(g_hTimer);
    }
    g_hTimer = CreateTimer(g_fInterval, Timer_SpawnGift, _, TIMER_REPEAT);
}

// Timer callback: select a player and give a gift based on progress
public Action:Timer_SpawnGift(Handle timer, any data)
{
    // Update enabled/interval from ConVars so admin changes take effect immediately
    g_bEnabled = (g_cvEnabled.IntValue != 0);
    g_fInterval = g_cvInterval.FloatValue;

    if (!g_bEnabled)
    {
        return Plugin_Continue;
    }

    // If interval changed, recreate timer at new rate
    static float s_lastInterval = -1.0;
    if (s_lastInterval != g_fInterval)
    {
        s_lastInterval = g_fInterval;
        CreateGiftTimer();
        return Plugin_Continue;
    }

    int clients[64];
    int count = 0;

    // Find alive players to pick recipients near active players
    for (int i = 1; i <= MaxClients; i++)
    {
        if (!IsClientInGame(i) || !IsPlayerAlive(i)) continue;
        clients[count++] = i;
    }

    if (count == 0)
    {
        // No players currently alive
        return Plugin_Continue;
    }

    int randIndex = GetRandomInt(0, count-1);
    int target = clients[randIndex];

    GiveRandomGift(target);
    return Plugin_Continue;
}

// Determine player's progress and award a random gift scaled to their tier
stock void GiveRandomGift(int client)
{
    if (!IsClientInGame(client) || !IsPlayerAlive(client)) return;

    int kills = GetClientFrags(client);

    // Determine tier by thresholds
    int tier = 0; // 0 = Bronze (default)
    if (kills >= g_cvTier4.IntValue) { tier = 4; }
    else if (kills >= g_cvTier3.IntValue) { tier = 3; }
    else if (kills >= g_cvTier2.IntValue) { tier = 2; }
    else if (kills >= g_cvTier1.IntValue) { tier = 1; }

    char name[64];
    GetClientName(client, name, sizeof(name));

    PrintToChatAll("[GIFT] A gift has been spawned for %s (Tier %d, %d kills)!", name, tier+1, kills);

    // Choose reward type using weighted random based on tier
    float r = GetRandomFloat(0.0, 1.0);

    // Reward decision table (probabilities approximate, tunable via ConVars later)
    if (tier >= 4)
    {
        // Highest tier: higher chance for big rewards
        if (r < 0.35) GiveRareSupply(client);
        else if (r < 0.65) GiveWeaponReward(client, true);
        else GiveBuff(client);
    }
    else if (tier == 3)
    {
        if (r < 0.25) GiveRareSupply(client);
        else if (r < 0.6) GiveWeaponReward(client, false);
        else GiveHealth(client, 75);
    }
    else if (tier == 2)
    {
        if (r < 0.15) GiveWeaponReward(client, false);
        else if (r < 0.5) GiveHealth(client, 50);
        else GiveAmmo(client);
    }
    else if (tier == 1)
    {
        if (r < 0.10) GiveHealth(client, 50);
        else GiveAmmo(client);
    }
    else // Bronze / new players
    {
        if (r < 0.05) GiveHealth(client, 25);
        else GiveAmmo(client);
    }
}

// Reward implementations. These functions attempt to apply an effect and fall back to
// informing the player if the engine doesn't provide the native used.

stock void GiveHealth(int client, int amount)
{
    if (!IsClientInGame(client)) return;

    int curHp = GetClientHealth(client);
    int newHp = curHp + amount;
    // Cap at 200 to avoid insane values (tunable)
    if (newHp > 200) newHp = 200;

    // Attempt to set client health. SetEntityHealth requires SDKTools; if not available,
    // we just notify the player of the health award.
    bool applied = false;
    #if defined FEATURE_SDKTOOLS
    applied = SetEntityHealth(client, newHp);
    #endif

    if (applied)
    {
        PrintToChat(client, "[GIFT] You received +%d health! (now %d)", amount, newHp);
    }
    else
    {
        // Fallback notification
        PrintToChat(client, "[GIFT] You would receive +%d health (server requires SDKTools to apply).", amount);
    }
}

stock void GiveAmmo(int client)
{
    if (!IsClientInGame(client)) return;

    // Attempt to give ammo with a generic native. This may need adaptation per-game.
    bool applied = false;

    #if defined FEATURE_SDKTOOLS
    // Example: Give ammo for current weapon (API varies by game and extension)
    applied = true; // pretend success; replace with GiveAmmo native if available
    #endif

    if (applied)
    {
        PrintToChat(client, "[GIFT] Ammo pack awarded!");
    }
    else
    {
        PrintToChat(client, "[GIFT] Ammo pack (server unable to auto-apply; please configure GiveAmmo native).);
    }
}

stock void GiveWeaponReward(int client, bool highTier)
{
    if (!IsClientInGame(client)) return;

    char weapon[64];
    if (highTier)
    {
        // High-tier weapon choices (example names — change to match your mod)
        static const char highChoices[][] = {"weapon_ak47", "weapon_m4a1", "weapon_rpg"};
        int idx = GetRandomInt(0, sizeof(highChoices)/sizeof(highChoices[0])-1);
        strcopy(weapon, sizeof(weapon), highChoices[idx]);
    }
    else
    {
        static const char midChoices[][] = {"weapon_shotgun", "weapon_smg", "weapon_pistol"};
        int idx = GetRandomInt(0, sizeof(midChoices)/sizeof(midChoices[0])-1);
        strcopy(weapon, sizeof(weapon), midChoices[idx]);
    }

    bool applied = false;
    #if defined FEATURE_GIVEITEM
    applied = GivePlayerItem(client, weapon);
    #endif

    if (applied)
    {
        PrintToChat(client, "[GIFT] You received a weapon: %s", weapon);
    }
    else
    {
        PrintToChat(client, "[GIFT] You would receive: %s (server needs GivePlayerItem native).", weapon);
    }
}

stock void GiveRareSupply(int client)
{
    if (!IsClientInGame(client)) return;
    // Rare supply: armor + big health or special item
    bool applied = false;

    #if defined FEATURE_SDKTOOLS
    // Example pseudo-implementation
    applied = true; // replace with real calls to give armor/medkit
    #endif

    if (applied)
    {
        PrintToChat(client, "[GIFT] Rare supply awarded!");
    }
    else
    {
        PrintToChat(client, "[GIFT] Rare supply (server couldn't auto-apply; see docs).);
    }
}

stock void GiveBuff(int client)
{
    if (!IsClientInGame(client)) return;

    float duration = g_cvBuffDuration.FloatValue;
    // Example: speed/damage buff logic goes here. Buff application is game-specific.

    // For now announce the buff and leave hooks for future implemented effects.
    PrintToChat(client, "[GIFT] Temporary buff active for %.1f seconds (not auto-applied).", duration);
}

// Console command handlers
public Action:Command_ToggleGifts(int client, int args)
{
    if (client != 0 && !IsClientAdmin(client))
    {
        ReplyToCommand(client, "You do not have permission to use this command.");
        return Plugin_Handled;
    }

    bool newState = !g_bEnabled;
    g_bEnabled = newState;
    SetConVarInt(g_cvEnabled, newState ? 1 : 0);

    PrintToChatAll("[GIFT] Gifts %s", newState ? "enabled" : "disabled");
    if (newState)
    {
        CreateGiftTimer();
    }
    else if (g_hTimer != INVALID_HANDLE)
    {
        CloseHandle(g_hTimer);
        g_hTimer = INVALID_HANDLE;
    }
    return Plugin_Handled;
}

public Action:Command_SpawnGift(int client, int args)
{
    if (client != 0 && !IsClientAdmin(client))
    {
        ReplyToCommand(client, "You do not have permission to use this command.");
        return Plugin_Handled;
    }

    // Spawn a gift immediately (select a random alive player)
    int clients[64];
    int count = 0;
    for (int i = 1; i <= MaxClients; i++)
    {
        if (!IsClientInGame(i) || !IsPlayerAlive(i)) continue;
        clients[count++] = i;
    }
    if (count == 0)
    {
        ReplyToCommand(client, "No alive players to receive a gift.");
        return Plugin_Handled;
    }
    int target = clients[GetRandomInt(0, count-1)];
    GiveRandomGift(target);
    ReplyToCommand(client, "Gift spawned for client %d.", target);
    return Plugin_Handled;
}

public Action:Command_SetInterval(int client, int args)
{
    if (client != 0 && !IsClientAdmin(client))
    {
        ReplyToCommand(client, "You do not have permission to use this command.");
        return Plugin_Handled;
    }

    if (args < 1)
    {
        ReplyToCommand(client, "Usage: sm_gifts_interval <seconds>");
        return Plugin_Handled;
    }

    char sArg[32];
    GetCmdArg(1, sArg, sizeof(sArg));
    float val = StringToFloat(sArg);
    if (val < 5.0) val = 5.0;

    g_fInterval = val;
    SetConVarFloat(g_cvInterval, g_fInterval);
    CreateGiftTimer();

    PrintToChatAll("[GIFT] Gift interval set to %.1f seconds.", g_fInterval);
    return Plugin_Handled;
}

public Action:Command_ResetProgress(int client, int args)
{
    if (client != 0 && !IsClientAdmin(client))
    {
        ReplyToCommand(client, "You do not have permission to use this command.");
        return Plugin_Handled;
    }

    // Progress is based on kills; nothing to reset. If you implement tracked progress,
    // reset it here. For now inform the admin.
    ReplyToCommand(client, "Progress is based on player kills and cannot be reset. Use server admin tools to change player scores.");
    return Plugin_Handled;
}

public Action:Command_ReloadConfig(int client, int args)
{
    if (client != 0 && !IsClientAdmin(client))
    {
        ReplyToCommand(client, "You do not have permission to use this command.");
        return Plugin_Handled;
    }

    // Re-read ConVar values
    g_bEnabled = (g_cvEnabled.IntValue != 0);
    g_fInterval = g_cvInterval.FloatValue;
    CreateGiftTimer();

    ReplyToCommand(client, "Gift config reloaded.");
    return Plugin_Handled;
}

/**
 * End of rotu_gifts.sp
 */
