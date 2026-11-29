#define CUSTOM_TAG_TYPES DBID

#include <open.mp>

/**
 * Accounts kept in MySQL, with the open.mp names of the plugin and the inlines of SSI. A player
 * registers or logs in with a dialog, plays with the money and score of the account, and has them
 * saved when they leave and every minute.
 */

#include "./accounts/database.pwn"
#include "./accounts/account.pwn"
#include "./accounts/auth.pwn"

main() {}
