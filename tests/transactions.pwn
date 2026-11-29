#include <open.mp>
#include <mysql>
#include "test.inc"

static const gTests[][MAX_TEST_NAME] = {
    "CommitsEverything",
    "RollsBackOnFailure",
    "RunsAndWaits",
    "WaitingRollsBack",
    "RefusesWhatCannotRun",
    "MixesStatements"
};

/**
 * Transactions: queries and statements that apply all together or not at all. The tests make the
 * table mysql_transactions_test and drop it when they end.
 */

static
    MySQL:gDatabase = MYSQL_INVALID_HANDLE,
    MySQL:gOther = MYSQL_INVALID_HANDLE,
    Statement:gInsert = MYSQL_INVALID_STATEMENT,
    gErrors,
    gFailedQuery[128],
    bool:gCalled
;

forward OnCommitted(step);
forward OnRolledBack(step);
forward @Transactions_RollbackChecked();

public OnGameModeInit() {
    mysql_global_options(DUPLICATE_CONNECTIONS, true);
    gDatabase = Test_Connect();
    gOther = Test_Connect();
    mysql_query(gDatabase, "DROP TABLE IF EXISTS mysql_transactions_test", false);
    mysql_query(gDatabase, "CREATE TABLE mysql_transactions_test (id INT PRIMARY KEY, name VARCHAR(32) NOT NULL) ENGINE=InnoDB", false);
    gInsert = mysql_stmt_prepare(gDatabase, "INSERT INTO mysql_transactions_test (id, name) VALUES (%i, %q)");
    Test_Run(gTests);

    return 1;
}

public OnQueryError(errorid, const error[], const callback[], const query[], MySQL:handle) {
    ++gErrors;
    strcopy(gFailedQuery, query);

    return 1;
}

stock Count(from, to) {
    mysql_query_format(gDatabase, "SELECT COUNT(*) AS total FROM mysql_transactions_test WHERE id BETWEEN %i AND %i", true, from, to);

    return CellInt(0, "total");
}

test CommitsEverything() {
    new const
        Transaction:transaction = mysql_transaction_create(gDatabase)
    ;

    ASSERT_NE(transaction, MYSQL_INVALID_TRANSACTION);
    ASSERT(mysql_transaction_add(transaction, "INSERT INTO mysql_transactions_test VALUES (%i, %q)", 1, "one"));
    ASSERT(mysql_transaction_add(transaction, "INSERT INTO mysql_transactions_test VALUES (%i, %q)", 2, "two"));
    ASSERT(mysql_transaction_add_stmt(transaction, gInsert, 3, "three"));
    ASSERT(mysql_transaction_add(transaction, "SELECT COUNT(*) AS total FROM mysql_transactions_test"));
    ASSERT_EQ(mysql_transaction_steps(transaction), 4);
    Test_Async(3000);
    ASSERT(mysql_transaction_execute(transaction, "OnCommitted", "i", 1));
    ASSERT_EQ(mysql_transaction_steps(transaction), -1);
}

public OnCommitted(step) {
    ASSERT_EQ(step, 1);
    ASSERT_EQ(cache_num_results(), 4);
    ASSERT(cache_set_result(3));
    ASSERT_EQ(CellInt(0, "total"), 3);
    ASSERT_EQ(Count(1, 3), 3);
    Test_Done();

    return 1;
}

test RollsBackOnFailure() {
    new const
        Transaction:transaction = mysql_transaction_create(gDatabase)
    ;

    mysql_transaction_add(transaction, "INSERT INTO mysql_transactions_test VALUES (%i, %q)", 10, "ten");
    mysql_transaction_add_stmt(transaction, gInsert, 11, "eleven");
    mysql_transaction_add(transaction, "INSERT INTO mysql_transactions_test VALUES (%i, %q)", 1, "duplicate");
    mysql_transaction_add(transaction, "INSERT INTO mysql_transactions_test VALUES (%i, %q)", 12, "twelve");
    gErrors = 0;
    gCalled = false;
    Test_Async(3000);
    ASSERT(mysql_transaction_execute(transaction, "OnRolledBack", "i", 2));
    SetTimer("@Transactions_RollbackChecked", 500, false);
}

public OnRolledBack(step) {
    gCalled = true;

    return 1;
}

public @Transactions_RollbackChecked() {
    ASSERT_FALSE(gCalled);
    ASSERT_EQ(gErrors, 1);
    ASSERT_SAME(gFailedQuery, "INSERT INTO mysql_transactions_test VALUES (1, 'duplicate')");
    ASSERT_EQ(mysql_errno(gDatabase), 1062);
    ASSERT_EQ(Count(10, 12), 0);
    Test_Done();

    return 1;
}

test RunsAndWaits() {
    new const
        Transaction:transaction = mysql_transaction_create(gDatabase)
    ;

    for (new i = 100; i != 200; ++i) {
        mysql_transaction_add_stmt(transaction, gInsert, i, "bulk");
    }

    ASSERT(mysql_transaction_query(transaction));
    ASSERT_EQ(cache_num_results(), 100);
    ASSERT_EQ(Count(100, 199), 100);
}

test WaitingRollsBack() {
    new const
        Transaction:transaction = mysql_transaction_create(gDatabase)
    ;

    mysql_transaction_add(transaction, "DELETE FROM mysql_transactions_test WHERE id BETWEEN 100 AND 199");
    mysql_transaction_add(transaction, "INSERT INTO no_such_table VALUES (1)");
    gErrors = 0;
    ASSERT_EQ(mysql_transaction_query(transaction), MYSQL_INVALID_CACHE);
    ASSERT_EQ(mysql_errno(gDatabase), 1146);
    ASSERT_EQ(gErrors, 1);
    ASSERT_EQ(Count(100, 199), 100);
}

test RefusesWhatCannotRun() {
    new const
        Transaction:empty = mysql_transaction_create(gDatabase),
        Transaction:other = mysql_transaction_create(gOther),
        Transaction:destroyed = mysql_transaction_create(gDatabase)
    ;

    ASSERT_FALSE(mysql_transaction_execute(empty));
    ASSERT_EQ(mysql_transaction_steps(empty), -1);
    ASSERT_FALSE(mysql_transaction_add_stmt(other, gInsert, 1, "x"));
    ASSERT_FALSE(mysql_transaction_add(other, "SELECT %z", 1));
    ASSERT_FALSE(mysql_transaction_add_stmt(other, MYSQL_INVALID_STATEMENT, 1));
    ASSERT(mysql_transaction_destroy(other));
    ASSERT(mysql_transaction_add(destroyed, "SELECT 1"));
    ASSERT(mysql_transaction_destroy(destroyed));
    ASSERT_FALSE(mysql_transaction_destroy(destroyed));
    ASSERT_FALSE(mysql_transaction_execute(destroyed));
    ASSERT_EQ(mysql_transaction_create(MySQL:99), MYSQL_INVALID_TRANSACTION);
    ASSERT_FALSE(mysql_transaction_add_stmt(mysql_transaction_create(gDatabase), gInsert, 1));
}

test MixesStatements() {
    new const
        Transaction:transaction = mysql_transaction_create(gDatabase)
    ;

    mysql_transaction_add(transaction, "DELETE FROM mysql_transactions_test");
    mysql_transaction_add_stmt(transaction, gInsert, 1, "it's");
    mysql_transaction_add(transaction, "UPDATE mysql_transactions_test SET name = CONCAT(name, %q) WHERE id = %i", "!", 1);
    ASSERT(mysql_transaction_query(transaction, false) == MYSQL_INVALID_CACHE);
    ASSERT_EQ(mysql_errno(gDatabase), 0);
    ASSERT(mysql_query(gDatabase, "SELECT name FROM mysql_transactions_test"));
    ASSERT_EQ(cache_num_rows(), 1);

    new
        name[16]
    ;

    cache_get_value_name(0, "name", name);
    ASSERT_SAME(name, "it's!");
}

public OnTestsFinished(tests, checks, fails) {
    mysql_stmt_close(gInsert);
    mysql_query(gDatabase, "DROP TABLE IF EXISTS mysql_transactions_test", false);
    mysql_close(gDatabase);
    mysql_close(gOther);

    return 1;
}

main() {}
