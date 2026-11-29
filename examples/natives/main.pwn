#define CUSTOM_TAG_TYPES DBID

#include <open.mp>

/**
 * Accounts kept in MySQL, with the snake_case names of the plugin and only what open.mp brings. A
 * player registers or logs in with a dialog, plays with the money and score of the account, and has
 * them saved when they leave and every minute. The modules give functions, and the callbacks below
 * call them.
 */

#include "./accounts/database.pwn"
#include "./accounts/account.pwn"
#include "./accounts/auth.pwn"

main() {}

public OnGameModeInit() {
    if (ConnectDatabase()) {
        PrepareAccounts();
    }

    return 1;
}

public OnGameModeExit() {
    SaveAccounts();
    CloseDatabase();

    return 1;
}

public OnPlayerConnect(playerid) {
    ResetAccount(playerid);
    ResetAuth(playerid);

    return 1;
}

public OnPlayerDisconnect(playerid, reason) {
    StopAuth(playerid);
    LogPlayerOut(playerid, reason);

    return 1;
}

public OnPlayerRequestClass(playerid, classid) {
    if (IsPlayerLoggedIn(playerid)) {
        return 1;
    }

    TogglePlayerSpectating(playerid, true);
    StartAuth(playerid);

    return 1;
}

public OnPlayerRequestSpawn(playerid) {
    return IsPlayerLoggedIn(playerid);
}

public OnPlayerText(playerid, text[]) {
    return IsPlayerLoggedIn(playerid);
}

public OnDialogResponse(playerid, dialogid, response, listitem, inputtext[]) {
    return AnswerAuthDialog(playerid, dialogid, response, inputtext);
}
