#if defined _ACCOUNTS_DATABASE
    #endinput
#endif
#define _ACCOUNTS_DATABASE

#include <mysql>
#include <SSI\hooks>

/**
 * The database of the gamemode. It connects when the gamemode starts, with the settings of
 * `scriptfiles/mysql.ini`, and closes when it ends. The file needs `error_callback = true`, so an
 * inline also hears back when its query failed. A module makes its tables in a hook of
 * `OnDatabaseConnected`, and saves what it holds in a hook of `OnDatabaseClose`.
 */

/**
 * # Header
 */

#define INVALID_DBID (DBID:0)

new
    MySQL:gDatabase = MYSQL_INVALID_HANDLE
;

/**
 * # Events
 */

/**
 * @brief      The gamemode connected to its database. A module makes its tables here.
 *
 * The return value is not used.
 */
event OnDatabaseConnected();

/**
 * @brief      The gamemode is about to close its database, while queries still reach it.
 *
 * The return value is not used.
 */
event OnDatabaseClose();

/**
 * # Calls
 */

hook OnGameModeInit() {
    new const
        MySQL:handle = MySQL_ConnectFile()
    ;

    if (handle == MYSQL_INVALID_HANDLE) {
        print("[database] mysql.ini is missing or has an error.");

        return 1;
    }

    if (MySQL_GetErrorNumber(handle) != 0) {
        printf("[database] cannot connect, error %i.", MySQL_GetErrorNumber(handle));
        MySQL_Close(handle);

        return 1;
    }

    gDatabase = handle;

    call OnDatabaseConnected();

    return 1;
}

hook OnGameModeExit() {
    if (gDatabase == MYSQL_INVALID_HANDLE) {
        return 1;
    }

    call OnDatabaseClose();

    MySQL_Close(gDatabase);
    gDatabase = MYSQL_INVALID_HANDLE;

    return 1;
}

public OnQueryError(errorid, const error[], const callback[], const query[], MySQL:handle) {
    printf("[database] error %i: %s", errorid, error);

    return 1;
}
