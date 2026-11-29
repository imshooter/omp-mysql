#if defined _ACCOUNTS_ACCOUNT
    #endinput
#endif
#define _ACCOUNTS_ACCOUNT

/**
 * The account a player plays with: its money and score, loaded when they log in and saved when they
 * leave, every `ACCOUNT_SAVE_TIME` milliseconds in one batch, and when the gamemode ends. Each log in
 * is recorded in `account_logins` with the address of the player, together with the time of the last
 * log in, in one transaction.
 *
 * A player gets a new session number each time they connect. A public that answers later checks it,
 * so an answer for a player who left never reaches the one who took their id.
 */

/**
 * # Header
 */

#if !defined ACCOUNT_SAVE_TIME
    #define ACCOUNT_SAVE_TIME (60000)
#endif

static enum _:E_PLAYER_ACCOUNT_DATA {
    DBID:E_PLAYER_ACCOUNT_ID,
    E_PLAYER_ACCOUNT_SESSION,
    bool:E_PLAYER_ACCOUNT_LOGGED_IN
};

static
    gPlayerAccount[MAX_PLAYERS][E_PLAYER_ACCOUNT_DATA],
    gAccountSessions
;

static
    Statement:gAccountLoadStatement = MYSQL_INVALID_STATEMENT,
    Statement:gAccountSaveStatement = MYSQL_INVALID_STATEMENT
;

/**
 * # Functions
 */

/**
 * @brief      Make the tables of the accounts, prepare their statements and start saving them every
 *             `ACCOUNT_SAVE_TIME` milliseconds.
 */
forward PrepareAccounts();

/**
 * @brief      Forget the account of a player who connected, and give them a new session.
 *
 * @param      playerid  The player.
 */
forward ResetAccount(playerid);

/**
 * @brief      Log a player in to an account: load its money and score, record the log in, and spawn
 *             them.
 *
 * @param      playerid   The player.
 * @param      accountid  The account.
 *
 * @return     - `true` the account is being loaded
 *             - `false` when:
 *                 + `OnPlayerLogin` refused
 *                 + the database is unavailable
 */
forward bool:LogPlayerIn(playerid, DBID:accountid);

/**
 * @brief      Log a player who is leaving out of their account: call `OnPlayerLogout`, then save
 *             their money and score. Nothing happens when they are not logged in.
 *
 * @param      playerid  The player.
 * @param      reason    Why they left, as in `OnPlayerDisconnect`.
 */
forward LogPlayerOut(playerid, reason);

/**
 * @brief      Save the money and score of every player who is logged in, in one batch.
 */
forward SaveAccounts();

/**
 * @brief      Whether a player is logged in to an account.
 *
 * @param      playerid  The player.
 *
 * @return     - `true` they are logged in
 *             - `false` they are not
 */
forward bool:IsPlayerLoggedIn(playerid);

/**
 * @brief      The account a player is logged in to.
 *
 * @param      playerid  The player.
 *
 * @return     - the account
 *             - `INVALID_DBID` they are not logged in
 */
forward DBID:GetPlayerAccountID(playerid);

/**
 * @brief      The session of a player, a number that changes each time someone connects.
 *
 * @param      playerid  The player.
 *
 * @return     The session.
 */
forward GetPlayerSession(playerid);

/**
 * # Events
 */

/**
 * @brief      A player is about to log in to an account.
 *
 * @param      playerid   The player.
 * @param      accountid  The account.
 *
 * @return     - `0` they log in, as when no script has this public
 *             - non-zero they do not, and the public tells them why
 */
forward OnPlayerLogin(playerid, DBID:accountid);

/**
 * @brief      A player logged in to an account, with its money and score given.
 *
 * The return value is not used.
 *
 * @param      playerid   The player.
 * @param      accountid  The account.
 */
forward OnPlayerLoggedIn(playerid, DBID:accountid);

/**
 * @brief      A logged-in player is leaving, and is about to be logged out.
 *
 * Called while they are still logged in, before their money and score are saved. The return value
 * is not used.
 *
 * @param      playerid   The player.
 * @param      accountid  Their account.
 * @param      reason     Why they left, as in `OnPlayerDisconnect`.
 */
forward OnPlayerLogout(playerid, DBID:accountid, reason);

/**
 * # Internal
 */

forward @Account_OnLoaded(playerid, session);
forward @Account_OnSaveAll();

/**
 * # External
 */

stock PrepareAccounts() {
    mysql_tquery(gDatabase, "\
        CREATE TABLE IF NOT EXISTS accounts ( \
            id INT AUTO_INCREMENT PRIMARY KEY, \
            name VARCHAR(24) NOT NULL UNIQUE, \
            hash VARCHAR(128) NOT NULL, \
            money INT NOT NULL DEFAULT 0, \
            score INT NOT NULL DEFAULT 0, \
            registered DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP, \
            last_login DATETIME NULL \
        )\
    ");
    mysql_tquery(gDatabase, "\
        CREATE TABLE IF NOT EXISTS account_logins ( \
            id INT AUTO_INCREMENT PRIMARY KEY, \
            account_id INT NOT NULL, \
            ip VARCHAR(16) NOT NULL, \
            logged DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP, \
            FOREIGN KEY (account_id) REFERENCES accounts (id) ON DELETE CASCADE \
        )\
    ");

    gAccountLoadStatement = mysql_stmt_prepare(gDatabase, "SELECT money, score FROM accounts WHERE id = %i");
    gAccountSaveStatement = mysql_stmt_prepare(gDatabase, "UPDATE accounts SET money = %i, score = %i WHERE id = %i");

    SetTimer("@Account_OnSaveAll", ACCOUNT_SAVE_TIME, true);
}

stock ResetAccount(playerid) {
    gPlayerAccount[playerid][E_PLAYER_ACCOUNT_ID] = INVALID_DBID;
    gPlayerAccount[playerid][E_PLAYER_ACCOUNT_SESSION] = ++gAccountSessions;
    gPlayerAccount[playerid][E_PLAYER_ACCOUNT_LOGGED_IN] = false;
}

stock bool:LogPlayerIn(playerid, DBID:accountid) {
    if (CallLocalFunction("OnPlayerLogin", "ii", playerid, accountid)) {
        return false;
    }

    gPlayerAccount[playerid][E_PLAYER_ACCOUNT_ID] = accountid;

    return mysql_stmt_execute(gAccountLoadStatement, "@Account_OnLoaded", "ii", playerid, gPlayerAccount[playerid][E_PLAYER_ACCOUNT_SESSION], accountid);
}

stock LogPlayerOut(playerid, reason) {
    if (!gPlayerAccount[playerid][E_PLAYER_ACCOUNT_LOGGED_IN]) {
        return;
    }

    CallLocalFunction("OnPlayerLogout", "iii", playerid, gPlayerAccount[playerid][E_PLAYER_ACCOUNT_ID], reason);

    mysql_stmt_execute(gAccountSaveStatement, "", "",
        GetPlayerMoney(playerid),
        GetPlayerScore(playerid),
        gPlayerAccount[playerid][E_PLAYER_ACCOUNT_ID]
    );
    gPlayerAccount[playerid][E_PLAYER_ACCOUNT_LOGGED_IN] = false;
}

stock SaveAccounts() {
    new const
        Batch:batch = mysql_batch_create(gAccountSaveStatement)
    ;

    for (new i; i != MAX_PLAYERS; ++i) {
        if (gPlayerAccount[i][E_PLAYER_ACCOUNT_LOGGED_IN]) {
            mysql_batch_add_row(batch,
                GetPlayerMoney(i),
                GetPlayerScore(i),
                gPlayerAccount[i][E_PLAYER_ACCOUNT_ID]
            );
        }
    }

    mysql_batch_execute(batch);
}

stock bool:IsPlayerLoggedIn(playerid) {
    return gPlayerAccount[playerid][E_PLAYER_ACCOUNT_LOGGED_IN];
}

stock DBID:GetPlayerAccountID(playerid) {
    return gPlayerAccount[playerid][E_PLAYER_ACCOUNT_LOGGED_IN] ? gPlayerAccount[playerid][E_PLAYER_ACCOUNT_ID] : INVALID_DBID;
}

stock GetPlayerSession(playerid) {
    return gPlayerAccount[playerid][E_PLAYER_ACCOUNT_SESSION];
}

/**
 * # Calls
 */

public @Account_OnLoaded(playerid, session) {
    if (gPlayerAccount[playerid][E_PLAYER_ACCOUNT_SESSION] != session) {
        return 1;
    }

    if (cache_num_rows() == 0) {
        Kick(playerid);

        return 1;
    }

    new
        money,
        score,
        ip[16]
    ;

    cache_get_row(0, "ii", money, score);
    GetPlayerIp(playerid, ip);

    new const
        DBID:accountid = gPlayerAccount[playerid][E_PLAYER_ACCOUNT_ID],
        Transaction:transaction = mysql_transaction_create(gDatabase)
    ;

    gPlayerAccount[playerid][E_PLAYER_ACCOUNT_LOGGED_IN] = true;
    ResetPlayerMoney(playerid);
    GivePlayerMoney(playerid, money);
    SetPlayerScore(playerid, score);

    mysql_transaction_add(transaction, "UPDATE accounts SET last_login = NOW() WHERE id = %i", accountid);
    mysql_transaction_add(transaction, "INSERT INTO account_logins (account_id, ip) VALUES (%i, %q)", accountid, ip);
    mysql_transaction_execute(transaction);

    CallLocalFunction("OnPlayerLoggedIn", "ii", playerid, accountid);

    SetSpawnInfo(playerid, NO_TEAM, 0, 1958.3783, 1343.1572, 15.3746, 269.1425);
    TogglePlayerSpectating(playerid, false);

    return 1;
}

public @Account_OnSaveAll() {
    SaveAccounts();

    return 1;
}
