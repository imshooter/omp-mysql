#include <open.mp>
#include <mysql>
#include "test.inc"

static const gTests[][MAX_TEST_NAME] = {
    "RefusesLongQueries",
    "RefusesPastPending",
    "RefusesPastRate",
    "ReadTimeoutGivesUp",
    "ReadsTheEnvironment",
    "RequiredTLSNeverFallsBack"
};

/**
 * Limits, timeouts, environment variables and required TLS, against a server without TLS.
 * ReadsTheEnvironment needs the environment variable MYSQL_TEST_DATABASE set to the name of the
 * test database.
 */

static
    MySQL:gLimited = MYSQL_INVALID_HANDLE
;

forward @Settings_Pending();
forward @Settings_Rate();

MySQL:Open(E_MYSQL_OPTION:option, value) {
    new const
        MySQLOpt:options = mysql_init_options()
    ;

    mysql_set_option(options, option, value);

    return Test_Connect(options);
}

test RefusesLongQueries() {
    new const
        MySQL:handle = Open(MAX_QUERY_LENGTH, 40)
    ;

    ASSERT(mysql_query(handle, "SELECT 1"));
    ASSERT_EQ(mysql_query_format(handle, "SELECT '%s'", true, "a string that makes the query too long for the limit"), MYSQL_INVALID_CACHE);
    ASSERT_FALSE(mysql_send(handle, "SELECT '%s'", "a string that makes the query too long for the limit"));
    ASSERT_FALSE(mysql_tquery_format(handle, "SELECT '%s'", "", "", "a string that makes the query too long for the limit"));

    new const
        Builder:builder = mysql_builder_create(handle, "SELECT '%s'", "a string that makes the query too long")
    ;

    ASSERT_FALSE(mysql_builder_tquery(builder));
    ASSERT_EQ(mysql_builder_length(builder), -1);
    ASSERT(mysql_close(handle));
}

test RefusesPastPending() {
    gLimited = Open(MAX_PENDING, 2);
    ASSERT(mysql_send(gLimited, "SELECT SLEEP(0.3)"));
    ASSERT(mysql_send(gLimited, "SELECT SLEEP(0.3)"));
    ASSERT_FALSE(mysql_send(gLimited, "SELECT 1"));
    ASSERT_EQ(mysql_unprocessed_queries(gLimited), 2);
    Test_Async(3000);
    SetTimer("@Settings_Pending", 900, false);
}

public @Settings_Pending() {
    ASSERT_EQ(mysql_unprocessed_queries(gLimited), 0);
    ASSERT(mysql_send(gLimited, "SELECT 1"));
    mysql_close(gLimited);
    Test_Done();

    return 1;
}

test RefusesPastRate() {
    gLimited = Open(MAX_QUERIES_PER_SECOND, 5);

    for (new i; i != 5; ++i) {
        ASSERT(mysql_send(gLimited, "SELECT %i", i));
    }

    ASSERT_FALSE(mysql_send(gLimited, "SELECT 5"));
    ASSERT_EQ(mysql_query(gLimited, "SELECT 6"), MYSQL_INVALID_CACHE);
    Test_Async(3000);
    SetTimer("@Settings_Rate", 1100, false);
}

public @Settings_Rate() {
    ASSERT(mysql_query(gLimited, "SELECT 7"));
    mysql_close(gLimited);
    Test_Done();

    return 1;
}

test ReadTimeoutGivesUp() {
    new const
        MySQL:handle = Open(READ_TIMEOUT, 1),
        start = GetTickCount()
    ;

    ASSERT_EQ(mysql_query(handle, "SELECT SLEEP(4)"), MYSQL_INVALID_CACHE);

    new const
        error = mysql_errno(handle),
        waited = GetTickCount() - start
    ;

    Test_Log(error);
    ASSERT_GE(error, 2000);
    ASSERT_LT(waited, 3000);
    ASSERT(mysql_query(handle, "SELECT 1 AS one"));
    ASSERT_EQ(CellInt(0, "one"), 1);
    mysql_close(handle);
}

test ReadsTheEnvironment() {
    new
        File:file = fopen("envtest.ini", io_write),
        text[160],
        name[32]
    ;

    format(text, sizeof (text), "hostname = %s\nusername = %s\npassword = %s\ndatabase = ${MYSQL_TEST_DATABASE}\nserver_port = %i\n", TEST_HOST, TEST_USER, TEST_PASSWORD, TEST_PORT);
    fwrite(file, text);
    fclose(file);
    file = fopen("envmissing.ini", io_write);
    fwrite(file, "hostname = 127.0.0.1\npassword = ${MYSQL_TEST_NOT_SET}\n");
    fclose(file);

    new const
        MySQL:handle = mysql_connect_file("envtest.ini")
    ;

    ASSERT_NE(handle, MYSQL_INVALID_HANDLE);
    ASSERT(mysql_is_connected(handle));
    ASSERT(mysql_query(handle, "SELECT DATABASE() AS name"));
    cache_get_value_name(0, "name", name);
    ASSERT_SAME(name, TEST_DATABASE);
    mysql_close(handle);
    ASSERT_EQ(mysql_connect_file("scriptfiles/envmissing.ini"), MYSQL_INVALID_HANDLE);
    fremove("envtest.ini");
    fremove("envmissing.ini");
}

test RequiredTLSNeverFallsBack() {
    new
        tls[64]
    ;

    new const
        MySQL:handle = Open(SSL_ENABLE, 1)
    ;

    ASSERT_NE(handle, MYSQL_INVALID_HANDLE);
    ASSERT_FALSE(mysql_is_connected(handle));
    ASSERT_EQ(mysql_errno(handle), 2026);
    ASSERT_FALSE(mysql_get_tls(tls, sizeof (tls), handle));
    ASSERT_EQ(mysql_query(handle, "SELECT 1"), MYSQL_INVALID_CACHE);
    mysql_close(handle);

    new const
        MySQL:plain = Test_Connect()
    ;

    ASSERT(mysql_is_connected(plain));
    ASSERT_FALSE(mysql_get_tls(tls, sizeof (tls), plain));
    ASSERT_SAME(tls, "");
    mysql_close(plain);
}

public OnGameModeInit() {
    mysql_global_options(DUPLICATE_CONNECTIONS, true);
    Test_Run(gTests);

    return 1;
}

main() {}
