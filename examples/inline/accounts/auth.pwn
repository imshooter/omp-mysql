#if defined _ACCOUNTS_AUTH
    #endinput
#endif
#define _ACCOUNTS_AUTH

#include <SSI_Extra\inline-dialog>
#include <SSI_Extra\inline-mysql>
#include <SSI_Extra\inline-timers>
#include <SSI\va>
#include <SSI\hooks>

/**
 * Logging in and registering. When a player reaches class selection, their name is looked up in
 * `accounts`. A name with an account asks for its password, and a new name asks for one to register
 * with, then logs in. The passwords are hashed with Argon2id on the threads of the plugin. Every
 * answer that comes back later belongs to the player through `EBC`, so it never runs once they left.
 *
 * Until they log in, players spectate, and their chat and spawn requests are refused. A player has
 * `AUTH_TIME` milliseconds and `AUTH_ATTEMPTS` wrong passwords before being kicked.
 */

/**
 * # Header
 */

#if !defined AUTH_ATTEMPTS
    #define AUTH_ATTEMPTS (3)
#endif

#if !defined AUTH_TIME
    #define AUTH_TIME (60000)
#endif

#if !defined AUTH_PASSWORD_MIN
    #define AUTH_PASSWORD_MIN (6)
#endif

#if !defined AUTH_PASSWORD_MAX
    #define AUTH_PASSWORD_MAX (64)
#endif

#define AUTH_KICK_DELAY (200)

static enum _:E_PLAYER_AUTH_DATA {
    DBID:E_PLAYER_AUTH_ACCOUNT,
    E_PLAYER_AUTH_HASH[MYSQL_HASH_LENGTH],
    E_PLAYER_AUTH_ATTEMPTS,
    Timer:E_PLAYER_AUTH_TIMER,
    bool:E_PLAYER_AUTH_STARTED
};

static
    gPlayerAuth[MAX_PLAYERS][E_PLAYER_AUTH_DATA]
;

/**
 * # Events
 */

/**
 * @brief      A player registered an account, just before logging in to it.
 *
 * The return value is not used.
 *
 * @param      playerid   The player.
 * @param      accountid  The new account.
 */
event OnPlayerRegistered(playerid, DBID:accountid);

/**
 * # Internal
 */

static stock StopTimerInternal(playerid) {
    Timer_Stop(gPlayerAuth[playerid][E_PLAYER_AUTH_TIMER]);
    gPlayerAuth[playerid][E_PLAYER_AUTH_TIMER] = INVALID_TIMER_ID;
}

static stock KickInternal(playerid, const reason[] = "") {
    inline OnKick() {
        Kick(playerid);
    }

    StopTimerInternal(playerid);

    if (reason[0] != EOS) {
        SendClientMessage(playerid, 0xFF6347FF, "You were kicked: %s.", reason);
    }

    Timer_StartInline(EBC(playerid, using inline OnKick), AUTH_KICK_DELAY, 1);
}

static stock FinishInternal(playerid) {
    StopTimerInternal(playerid);
    gPlayerAuth[playerid][E_PLAYER_AUTH_HASH][0] = EOS;

    if (!LogPlayerIn(playerid, gPlayerAuth[playerid][E_PLAYER_AUTH_ACCOUNT])) {
        KickInternal(playerid);
    }
}

static stock AskPasswordInternal(playerid, const format[] = "", OPEN_MP_TAGS:...) {
    inline OnAnswer(response, listitem, inputtext[SSI_DIALOG_INPUT_LENGTH]) {
        #pragma unused listitem

        if (!response) {
            KickInternal(playerid, "decided to leave");

            @return;
        }

        CheckPasswordInternal(playerid, inputtext);
    }

    new
        name[MAX_PLAYER_NAME + 1],
        text[128] = "{FFFFFF}Hello {98FB98}%s{FFFFFF},\nEnter the password of your account:"
    ;

    GetPlayerName(playerid, name);
    strcat(text, format);

    Dialog_ShowPasswordInline(playerid, using inline OnAnswer, "Log In", text, "Log In", "Leave", name, ___(2));
}

static stock CheckPasswordInternal(playerid, const password[]) {
    inline OnChecked(bool:match) {
        if (match) {
            FinishInternal(playerid);

            @return;
        }

        if (++gPlayerAuth[playerid][E_PLAYER_AUTH_ATTEMPTS] == AUTH_ATTEMPTS) {
            KickInternal(playerid, "too many wrong passwords");

            @return;
        }

        AskPasswordInternal(playerid, "\n\n{FF0000}Wrong password. %i attempts left.", AUTH_ATTEMPTS - gPlayerAuth[playerid][E_PLAYER_AUTH_ATTEMPTS]);
    }

    if (!MySQL_VerifyPasswordInline(EBC(playerid, using inline OnChecked), password, gPlayerAuth[playerid][E_PLAYER_AUTH_HASH])) {
        KickInternal(playerid, "the password could not be checked");
    }
}

static stock AskNewPasswordInternal(playerid, const format[] = "", OPEN_MP_TAGS:...) {
    inline OnAnswer(response, listitem, inputtext[SSI_DIALOG_INPUT_LENGTH]) {
        #pragma unused listitem

        if (!response) {
            KickInternal(playerid, "decided to leave");

            @return;
        }

        if (!(AUTH_PASSWORD_MIN <= strlen(inputtext) <= AUTH_PASSWORD_MAX)) {
            AskNewPasswordInternal(playerid, "\n\n{FF0000}Enter a password of %i to %i characters.", AUTH_PASSWORD_MIN, AUTH_PASSWORD_MAX);

            @return;
        }

        RegisterInternal(playerid, inputtext);
    }

    new
        name[MAX_PLAYER_NAME + 1],
        text[144] = "{FFFFFF}Welcome {98FB98}%s{FFFFFF},\nEnter a password to register your account:"
    ;

    GetPlayerName(playerid, name);
    strcat(text, format);

    Dialog_ShowPasswordInline(playerid, using inline OnAnswer, "Register", text, "Register", "Leave", name, ___(2));
}

static stock RegisterInternal(playerid, const password[]) {
    inline OnHashed(hash[MYSQL_HASH_LENGTH]) {
        if (hash[0] == EOS) {
            KickInternal(playerid, "the password could not be secured");

            @return;
        }

        SaveAccountInternal(playerid, hash);
    }

    if (!MySQL_HashArgon2Inline(EBC(playerid, using inline OnHashed), password)) {
        KickInternal(playerid, "the password could not be secured");
    }
}

static stock SaveAccountInternal(playerid, const hash[]) {
    inline OnSaved(error) {
        if (error != 0) {
            KickInternal(playerid, "the account could not be created");

            @return;
        }

        gPlayerAuth[playerid][E_PLAYER_AUTH_ACCOUNT] = DBID:Cache_GetInsertID();

        call OnPlayerRegistered(playerid, gPlayerAuth[playerid][E_PLAYER_AUTH_ACCOUNT]);

        FinishInternal(playerid);
    }

    new
        name[MAX_PLAYER_NAME + 1]
    ;

    GetPlayerName(playerid, name);

    if (!MySQL_ThreadedQueryInline(gDatabase, EBC(playerid, using inline OnSaved), "INSERT INTO accounts (name, hash) VALUES (%q, %q)", name, hash)) {
        KickInternal(playerid, "the account could not be created");
    }
}

static stock StartInternal(playerid) {
    inline OnFound(error) {
        if (error != 0) {
            KickInternal(playerid, "the account could not be read");

            @return;
        }

        if (Cache_CountRows() == 0) {
            AskNewPasswordInternal(playerid);

            @return;
        }

        Cache_GetValueNameInt(0, "id", _:gPlayerAuth[playerid][E_PLAYER_AUTH_ACCOUNT]);
        Cache_GetValueName(0, "hash", gPlayerAuth[playerid][E_PLAYER_AUTH_HASH], MYSQL_HASH_LENGTH);

        AskPasswordInternal(playerid);
    }

    inline OnTimeout() {
        gPlayerAuth[playerid][E_PLAYER_AUTH_TIMER] = INVALID_TIMER_ID;
        KickInternal(playerid, "took too long to log in");
    }

    new
        name[MAX_PLAYER_NAME + 1]
    ;

    GetPlayerName(playerid, name);

    gPlayerAuth[playerid][E_PLAYER_AUTH_TIMER] = Timer_StartInline(EBC(playerid, using inline OnTimeout), AUTH_TIME, 1);

    if (!MySQL_ThreadedQueryInline(gDatabase, EBC(playerid, using inline OnFound), "SELECT id, hash FROM accounts WHERE name = %q LIMIT 1", name)) {
        KickInternal(playerid, "the database is unavailable");
    }
}

/**
 * # Calls
 */

hook OnPlayerConnect(playerid) {
    gPlayerAuth[playerid][E_PLAYER_AUTH_ACCOUNT] = INVALID_DBID;
    gPlayerAuth[playerid][E_PLAYER_AUTH_HASH][0] = EOS;
    gPlayerAuth[playerid][E_PLAYER_AUTH_ATTEMPTS] = 0;
    gPlayerAuth[playerid][E_PLAYER_AUTH_TIMER] = INVALID_TIMER_ID;
    gPlayerAuth[playerid][E_PLAYER_AUTH_STARTED] = false;

    return 1;
}

hook OnPlayerDisconnect(playerid, reason) {
    StopTimerInternal(playerid);

    return 1;
}

hook OnPlayerRequestClass(playerid, classid) {
    if (IsPlayerLoggedIn(playerid)) {
        return 1;
    }

    TogglePlayerSpectating(playerid, true);

    if (gPlayerAuth[playerid][E_PLAYER_AUTH_STARTED]) {
        return 1;
    }

    gPlayerAuth[playerid][E_PLAYER_AUTH_STARTED] = true;
    StartInternal(playerid);

    return 1;
}

hook OnPlayerRequestSpawn(playerid) {
    return IsPlayerLoggedIn(playerid) ? 1 : ~0;
}

hook OnPlayerText(playerid, text[]) {
    return IsPlayerLoggedIn(playerid) ? 1 : ~0;
}
