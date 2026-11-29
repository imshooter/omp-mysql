#if defined _ACCOUNTS_DATABASE
    #endinput
#endif
#define _ACCOUNTS_DATABASE

#include <mysql>

/**
 * The database of the gamemode, connected with the settings of `scriptfiles/mysql.ini`. A failed
 * query calls `OnQueryError` and not its public, so a player who waits for one is kicked by the time
 * limit of `auth.pwn`.
 */

/**
 * # Header
 */

#define INVALID_DBID (DBID:0)

new
    MySQL:gDatabase = MYSQL_INVALID_HANDLE
;

/**
 * # Functions
 */

/**
 * @brief      Connect to the database with the settings of `scriptfiles/mysql.ini`.
 *
 * @return     - `true` it connected
 *             - `false` the file is missing or wrong, or the database did not answer
 */
forward bool:ConnectDatabase();

/**
 * @brief      Close the database after the queries it is running.
 */
forward CloseDatabase();

/**
 * # External
 */

stock bool:ConnectDatabase() {
    new const
        MySQL:handle = mysql_connect_file()
    ;

    if (handle == MYSQL_INVALID_HANDLE) {
        print("[database] mysql.ini is missing or has an error.");

        return false;
    }

    if (mysql_errno(handle) != 0) {
        printf("[database] cannot connect, error %i.", mysql_errno(handle));
        mysql_close(handle);

        return false;
    }

    gDatabase = handle;

    return true;
}

stock CloseDatabase() {
    if (gDatabase == MYSQL_INVALID_HANDLE) {
        return;
    }

    mysql_close(gDatabase);
    gDatabase = MYSQL_INVALID_HANDLE;
}

/**
 * # Calls
 */

public OnQueryError(errorid, const error[], const callback[], const query[], MySQL:handle) {
    printf("[database] error %i in %s: %s", errorid, callback, error);

    return 1;
}
