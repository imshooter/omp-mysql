#if defined _ACCOUNTS_ACCOUNT
    #endinput
#endif
#define _ACCOUNTS_ACCOUNT

#include <SSI_Extra\inline-mysql>
#include <SSI\iterator>
#include <SSI\hooks>

/**
 * The account a player plays with: its money and score, loaded when they log in and saved when they
 * leave, every `ACCOUNT_SAVE_TIME` milliseconds in one batch, and when the gamemode ends. Each log in
 * is recorded in `account_logins` with the address of the player, together with the time of the last
 * log in, in one transaction.
 */

/**
 * # Header
 */

#if !defined ACCOUNT_SAVE_TIME
    #define ACCOUNT_SAVE_TIME (60000)
#endif

static enum _:E_PLAYER_ACCOUNT_DATA {
    DBID:E_PLAYER_ACCOUNT_ID,
    bool:E_PLAYER_ACCOUNT_LOGGED_IN
};

static
    gPlayerAccount[MAX_PLAYERS][E_PLAYER_ACCOUNT_DATA]
;

static
    Statement:gAccountLoadStatement = MYSQL_INVALID_STATEMENT,
    Statement:gAccountSaveStatement = MYSQL_INVALID_STATEMENT
;

/**
 * # Functions
 */

/**
 * @brief      Log a player in to an account: load its money and score, record the log in, and spawn
 *             them.
 *
 * @param      playerid   The player.
 * @param      accountid  The account.
 *
 * @return     - `true` the account is being loaded
 *             - `false` when:
 *                 + a hook of `OnPlayerLogin` refused
 *                 + the database is unavailable
 */
forward bool:LogPlayerIn(playerid, DBID:accountid);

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
 * # Events
 */

/**
 * @brief      A player is about to log in to an account.
 *
 * @param      playerid   The player.
 * @param      accountid  The account.
 *
 * @return     - `0` they log in
 *             - non-zero they do not, and the hook that refused tells them why
 */
event OnPlayerLogin(playerid, DBID:accountid);

/**
 * @brief      A player logged in to an account, with its money and score given.
 *
 * The return value is not used.
 *
 * @param      playerid   The player.
 * @param      accountid  The account.
 */
event OnPlayerLoggedIn(playerid, DBID:accountid);

/**
 * @brief      A logged-in player is leaving, and is about to be logged out.
 *
 * Called on disconnect while they are still logged in, before their money and score are saved. The
 * return value is not used.
 *
 * @param      playerid   The player.
 * @param      accountid  Their account.
 * @param      reason     Why they left, as in `OnPlayerDisconnect`.
 */
event OnPlayerLogout(playerid, DBID:accountid, reason);

/**
 * # Internal
 */

forward @Account_OnSaveAll();

static stock SaveInternal(playerid) {
    MySQL_ExecuteStatement(gAccountSaveStatement, "", "",
        GetPlayerMoney(playerid),
        GetPlayerScore(playerid),
        gPlayerAccount[playerid][E_PLAYER_ACCOUNT_ID]
    );
}

static stock SaveAllInternal() {
    new const
        Batch:batch = MySQL_CreateBatch(gAccountSaveStatement)
    ;

    foreach (new playerid : Player) {
        if (gPlayerAccount[playerid][E_PLAYER_ACCOUNT_LOGGED_IN]) {
            MySQL_AddBatchRow(batch,
                GetPlayerMoney(playerid),
                GetPlayerScore(playerid),
                gPlayerAccount[playerid][E_PLAYER_ACCOUNT_ID]
            );
        }
    }

    MySQL_ExecuteBatch(batch);
}

static stock RecordLogInInternal(playerid) {
    new
        ip[16]
    ;

    GetPlayerIp(playerid, ip);

    new const
        DBID:accountid = gPlayerAccount[playerid][E_PLAYER_ACCOUNT_ID],
        Transaction:transaction = MySQL_CreateTransaction(gDatabase)
    ;

    MySQL_AddTransactionQuery(transaction, "UPDATE accounts SET last_login = NOW() WHERE id = %i", accountid);
    MySQL_AddTransactionQuery(transaction, "INSERT INTO account_logins (account_id, ip) VALUES (%i, %q)", accountid, ip);
    MySQL_ExecuteTransaction(transaction);
}

/**
 * # External
 */

stock bool:LogPlayerIn(playerid, DBID:accountid) {
    inline OnLoaded(error) {
        if (error != 0) {
            Kick(playerid);

            @return;
        }

        if (Cache_CountRows() == 0) {
            Kick(playerid);

            @return;
        }

        new
            money,
            score
        ;

        Cache_GetRow(0, "ii", money, score);

        gPlayerAccount[playerid][E_PLAYER_ACCOUNT_LOGGED_IN] = true;
        ResetPlayerMoney(playerid);
        GivePlayerMoney(playerid, money);
        SetPlayerScore(playerid, score);
        RecordLogInInternal(playerid);

        call OnPlayerLoggedIn(playerid, accountid);

        SetSpawnInfo(playerid, NO_TEAM, 0, 1958.3783, 1343.1572, 15.3746, 269.1425);
        TogglePlayerSpectating(playerid, false);
    }

    if (call OnPlayerLogin(playerid, accountid)) {
        return false;
    }

    gPlayerAccount[playerid][E_PLAYER_ACCOUNT_ID] = accountid;

    return MySQL_ExecuteStatementInline(gAccountLoadStatement, EBC(playerid, using inline OnLoaded), accountid);
}

stock bool:IsPlayerLoggedIn(playerid) {
    return gPlayerAccount[playerid][E_PLAYER_ACCOUNT_LOGGED_IN];
}

stock DBID:GetPlayerAccountID(playerid) {
    return gPlayerAccount[playerid][E_PLAYER_ACCOUNT_LOGGED_IN] ? gPlayerAccount[playerid][E_PLAYER_ACCOUNT_ID] : INVALID_DBID;
}

/**
 * # Calls
 */

hook OnDatabaseConnected() {
    MySQL_ThreadedQuery(gDatabase, "\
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
    MySQL_ThreadedQuery(gDatabase, "\
        CREATE TABLE IF NOT EXISTS account_logins ( \
            id INT AUTO_INCREMENT PRIMARY KEY, \
            account_id INT NOT NULL, \
            ip VARCHAR(16) NOT NULL, \
            logged DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP, \
            FOREIGN KEY (account_id) REFERENCES accounts (id) ON DELETE CASCADE \
        )\
    ");

    gAccountLoadStatement = MySQL_PrepareStatement(gDatabase, "SELECT money, score FROM accounts WHERE id = %i");
    gAccountSaveStatement = MySQL_PrepareStatement(gDatabase, "UPDATE accounts SET money = %i, score = %i WHERE id = %i");

    SetTimer("@Account_OnSaveAll", ACCOUNT_SAVE_TIME, true);

    return 1;
}

hook OnDatabaseClose() {
    SaveAllInternal();

    return 1;
}

hook OnPlayerConnect(playerid) {
    gPlayerAccount[playerid][E_PLAYER_ACCOUNT_ID] = INVALID_DBID;
    gPlayerAccount[playerid][E_PLAYER_ACCOUNT_LOGGED_IN] = false;

    return 1;
}

hook OnPlayerDisconnect(playerid, reason) {
    if (!gPlayerAccount[playerid][E_PLAYER_ACCOUNT_LOGGED_IN]) {
        return 1;
    }

    call OnPlayerLogout(playerid, gPlayerAccount[playerid][E_PLAYER_ACCOUNT_ID], reason);

    SaveInternal(playerid);
    gPlayerAccount[playerid][E_PLAYER_ACCOUNT_LOGGED_IN] = false;

    return 1;
}

public @Account_OnSaveAll() {
    SaveAllInternal();

    return 1;
}
