#if defined _ACCOUNTS_AUTH
    #endinput
#endif
#define _ACCOUNTS_AUTH

/**
 * Logging in and registering. When a player reaches class selection, their name is looked up in
 * `accounts`. A name with an account asks for its password, and a new name asks for one to register
 * with, then logs in. The passwords are hashed with Argon2id on the threads of the plugin. Every
 * public that answers later carries the session of the player, so it never runs once they left.
 *
 * A player has `AUTH_TIME` milliseconds and `AUTH_ATTEMPTS` wrong passwords before being kicked.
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

#if !defined AUTH_DIALOG_LOGIN
    #define AUTH_DIALOG_LOGIN (1000)
#endif

#if !defined AUTH_DIALOG_REGISTER
    #define AUTH_DIALOG_REGISTER (1001)
#endif

#define AUTH_KICK_DELAY (200)

static enum _:E_PLAYER_AUTH_DATA {
    DBID:E_PLAYER_AUTH_ACCOUNT,
    E_PLAYER_AUTH_HASH[MYSQL_HASH_LENGTH],
    E_PLAYER_AUTH_ATTEMPTS,
    E_PLAYER_AUTH_TIMER,
    bool:E_PLAYER_AUTH_STARTED
};

static
    gPlayerAuth[MAX_PLAYERS][E_PLAYER_AUTH_DATA]
;

/**
 * # Functions
 */

/**
 * @brief      Forget the log in of a player who connected.
 *
 * @param      playerid  The player.
 */
forward ResetAuth(playerid);

/**
 * @brief      Look the name of a player up, then ask for the password of the account or for one to
 *             register with. A second call does nothing.
 *
 * @param      playerid  The player.
 */
forward StartAuth(playerid);

/**
 * @brief      Stop the time limit of a player who left.
 *
 * @param      playerid  The player.
 */
forward StopAuth(playerid);

/**
 * @brief      Answer a dialog of the log in.
 *
 * @param      playerid   The player.
 * @param      dialogid   The dialog.
 * @param      response   Whether the first button was pressed.
 * @param      inputtext  What the player wrote.
 *
 * @return     - `1` it was a dialog of the log in
 *             - `0` it was another dialog
 */
forward AnswerAuthDialog(playerid, dialogid, response, const inputtext[]);

/**
 * # Internal
 */

forward @Auth_OnFound(playerid, session);
forward @Auth_OnChecked(playerid, session, bool:match);
forward @Auth_OnHashed(playerid, session, const hash[]);
forward @Auth_OnSaved(playerid, session);
forward @Auth_OnTimeout(playerid, session);
forward @Auth_OnKick(playerid, session);

static stock StopTimerInternal(playerid) {
    if (gPlayerAuth[playerid][E_PLAYER_AUTH_TIMER] == -1) {
        return;
    }

    KillTimer(gPlayerAuth[playerid][E_PLAYER_AUTH_TIMER]);
    gPlayerAuth[playerid][E_PLAYER_AUTH_TIMER] = -1;
}

static stock KickInternal(playerid, const reason[] = "") {
    StopTimerInternal(playerid);

    if (reason[0] != EOS) {
        SendClientMessage(playerid, 0xFF6347FF, "You were kicked: %s.", reason);
    }

    SetTimerEx("@Auth_OnKick", AUTH_KICK_DELAY, false, "ii", playerid, GetPlayerSession(playerid));
}

static stock FinishInternal(playerid) {
    StopTimerInternal(playerid);
    gPlayerAuth[playerid][E_PLAYER_AUTH_HASH][0] = EOS;

    if (!LogPlayerIn(playerid, gPlayerAuth[playerid][E_PLAYER_AUTH_ACCOUNT])) {
        KickInternal(playerid);
    }
}

static stock AskPasswordInternal(playerid, const warning[]) {
    new
        name[MAX_PLAYER_NAME + 1]
    ;

    GetPlayerName(playerid, name);

    ShowPlayerDialog(playerid, AUTH_DIALOG_LOGIN, DIALOG_STYLE_PASSWORD, "Log In",
        "{FFFFFF}Hello {98FB98}%s{FFFFFF},\nEnter the password of your account:%s",
        "Log In", "Leave", name, warning
    );
}

static stock AskNewPasswordInternal(playerid, const warning[]) {
    new
        name[MAX_PLAYER_NAME + 1]
    ;

    GetPlayerName(playerid, name);

    ShowPlayerDialog(playerid, AUTH_DIALOG_REGISTER, DIALOG_STYLE_PASSWORD, "Register",
        "{FFFFFF}Welcome {98FB98}%s{FFFFFF},\nEnter a password to register your account:%s",
        "Register", "Leave", name, warning
    );
}

/**
 * # External
 */

stock ResetAuth(playerid) {
    gPlayerAuth[playerid][E_PLAYER_AUTH_ACCOUNT] = INVALID_DBID;
    gPlayerAuth[playerid][E_PLAYER_AUTH_HASH][0] = EOS;
    gPlayerAuth[playerid][E_PLAYER_AUTH_ATTEMPTS] = 0;
    gPlayerAuth[playerid][E_PLAYER_AUTH_TIMER] = -1;
    gPlayerAuth[playerid][E_PLAYER_AUTH_STARTED] = false;
}

stock StartAuth(playerid) {
    if (gPlayerAuth[playerid][E_PLAYER_AUTH_STARTED]) {
        return;
    }

    new
        name[MAX_PLAYER_NAME + 1]
    ;

    GetPlayerName(playerid, name);

    new const
        session = GetPlayerSession(playerid)
    ;

    gPlayerAuth[playerid][E_PLAYER_AUTH_STARTED] = true;
    gPlayerAuth[playerid][E_PLAYER_AUTH_TIMER] = SetTimerEx("@Auth_OnTimeout", AUTH_TIME, false, "ii", playerid, session);

    if (!mysql_tquery_format(gDatabase, "SELECT id, hash FROM accounts WHERE name = %q LIMIT 1", "@Auth_OnFound", "ii", playerid, session, name)) {
        KickInternal(playerid, "the database is unavailable");
    }
}

stock StopAuth(playerid) {
    StopTimerInternal(playerid);
}

stock AnswerAuthDialog(playerid, dialogid, response, const inputtext[]) {
    if (dialogid != AUTH_DIALOG_LOGIN && dialogid != AUTH_DIALOG_REGISTER) {
        return 0;
    }

    if (!response) {
        KickInternal(playerid, "decided to leave");

        return 1;
    }

    if (dialogid == AUTH_DIALOG_LOGIN) {
        if (!mysql_verify_password(inputtext, gPlayerAuth[playerid][E_PLAYER_AUTH_HASH], "@Auth_OnChecked", "ii", playerid, GetPlayerSession(playerid))) {
            KickInternal(playerid, "the password could not be checked");
        }

        return 1;
    }

    if (!(AUTH_PASSWORD_MIN <= strlen(inputtext) <= AUTH_PASSWORD_MAX)) {
        new
            retry[96]
        ;

        format(retry, sizeof (retry), "\n\n{FF0000}Enter a password of %i to %i characters.", AUTH_PASSWORD_MIN, AUTH_PASSWORD_MAX);
        AskNewPasswordInternal(playerid, retry);

        return 1;
    }

    if (!mysql_hash_argon2(inputtext, "@Auth_OnHashed", "ii", playerid, GetPlayerSession(playerid))) {
        KickInternal(playerid, "the password could not be secured");
    }

    return 1;
}

/**
 * # Calls
 */

public @Auth_OnFound(playerid, session) {
    if (GetPlayerSession(playerid) != session) {
        return 1;
    }

    if (cache_num_rows() == 0) {
        AskNewPasswordInternal(playerid, "");

        return 1;
    }

    cache_get_value_name_int(0, "id", _:gPlayerAuth[playerid][E_PLAYER_AUTH_ACCOUNT]);
    cache_get_value_name(0, "hash", gPlayerAuth[playerid][E_PLAYER_AUTH_HASH], MYSQL_HASH_LENGTH);

    AskPasswordInternal(playerid, "");

    return 1;
}

public @Auth_OnChecked(playerid, session, bool:match) {
    if (GetPlayerSession(playerid) != session) {
        return 1;
    }

    if (match) {
        FinishInternal(playerid);

        return 1;
    }

    if (++gPlayerAuth[playerid][E_PLAYER_AUTH_ATTEMPTS] == AUTH_ATTEMPTS) {
        KickInternal(playerid, "too many wrong passwords");

        return 1;
    }

    new
        warning[80]
    ;

    format(warning, sizeof (warning), "\n\n{FF0000}Wrong password. %i attempts left.", AUTH_ATTEMPTS - gPlayerAuth[playerid][E_PLAYER_AUTH_ATTEMPTS]);
    AskPasswordInternal(playerid, warning);

    return 1;
}

public @Auth_OnHashed(playerid, session, const hash[]) {
    if (GetPlayerSession(playerid) != session) {
        return 1;
    }

    if (hash[0] == EOS) {
        KickInternal(playerid, "the password could not be secured");

        return 1;
    }

    new
        name[MAX_PLAYER_NAME + 1]
    ;

    GetPlayerName(playerid, name);

    if (!mysql_tquery_format(gDatabase, "INSERT INTO accounts (name, hash) VALUES (%q, %q)", "@Auth_OnSaved", "ii", playerid, session, name, hash)) {
        KickInternal(playerid, "the account could not be created");
    }

    return 1;
}

public @Auth_OnSaved(playerid, session) {
    if (GetPlayerSession(playerid) != session) {
        return 1;
    }

    gPlayerAuth[playerid][E_PLAYER_AUTH_ACCOUNT] = DBID:cache_insert_id();

    FinishInternal(playerid);

    return 1;
}

public @Auth_OnTimeout(playerid, session) {
    if (GetPlayerSession(playerid) != session) {
        return 1;
    }

    gPlayerAuth[playerid][E_PLAYER_AUTH_TIMER] = -1;
    KickInternal(playerid, "took too long to log in");

    return 1;
}

public @Auth_OnKick(playerid, session) {
    if (GetPlayerSession(playerid) == session) {
        Kick(playerid);
    }

    return 1;
}
