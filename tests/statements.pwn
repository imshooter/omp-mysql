#include <open.mp>
#include <mysql>
#include "test.inc"

static const gTests[][MAX_TEST_NAME] = {
    "RunsOnce",
    "SelectsWithValues",
    "ReadsLongCells",
    "ExecutesLater",
    "SendsBatches",
    "UpdatesInBatches",
    "CopiesValuesAtOnce",
    "SplitsWhatDoesNotFit",
    "SplitBatchIsAllOrNothing",
    "FailedBatchCallsOnQueryError",
    "EmptyBatchCallsBack",
    "WritesJSON",
    "RefusesWrongValues",
    "ReportsBadStatements",
    "ClosesStatements",
    "PreparesAgainAfterReconnect",
    "KeepsBatchesApart"
};

/**
 * Prepared statements and batches, with the open.mp names of `<mysql>`. The tests make the table
 * mysql_statements_test and drop it when they end. A batch larger than max_allowed_packet of the
 * server is split, and the tests pass either way.
 */

static
    MySQL:gDatabase = MYSQL_INVALID_HANDLE,
    Statement:gInsert = MYSQL_INVALID_STATEMENT,
    Statement:gUpsert = MYSQL_INVALID_STATEMENT,
    gErrors
;

forward OnExecuted(context);
forward OnBatchFailed(context);
forward OnEmptyBatch(context);

public OnGameModeInit() {
    gDatabase = Test_Connect();
    MySQL_Query(gDatabase, "DROP TABLE IF EXISTS mysql_statements_test", false);
    MySQL_Query(gDatabase, "CREATE TABLE mysql_statements_test (id INT AUTO_INCREMENT PRIMARY KEY, name VARCHAR(64) NOT NULL, amount INT NOT NULL, ratio FLOAT NULL, flags INT UNSIGNED NULL, doc JSON NULL, big TEXT NULL, UNIQUE KEY name (name)) DEFAULT CHARSET=utf8mb4", false);
    gInsert = MySQL_StmtPrepare(gDatabase, "INSERT INTO mysql_statements_test (name, amount, ratio) VALUES (%q, %i, %f)");
    gUpsert = MySQL_StmtPrepare(gDatabase, "INSERT INTO mysql_statements_test (name, amount) VALUES (%q, %i) ON DUPLICATE KEY UPDATE amount = VALUES(amount)");
    Test_Run(gTests);

    return 1;
}

public OnQueryError(errorid, const error[], const callback[], const query[], MySQL:handle) {
    ++gErrors;

    if (strequal(callback, "OnBatchFailed")) {
        ASSERT_EQ(errorid, 1062);
        Test_Done();
    }

    return 1;
}

stock Count(const where[]) {
    MySQL_QueryFormat(gDatabase, "SELECT COUNT(*) AS total FROM mysql_statements_test WHERE %s", true, where);

    return CellInt(0, "total");
}

test RunsOnce() {
    ASSERT_NE(gInsert, MYSQL_INVALID_STATEMENT);
    ASSERT(MySQL_StmtQuery(gInsert, true, "alpha", 5, 1.5));
    ASSERT_EQ(MySQL_Errno(gDatabase), 0);
    ASSERT_EQ(Cache_AffectedRows(), 1);
    ASSERT_GT(Cache_InsertID(), 0);
}

test SelectsWithValues() {
    new const
        Statement:select = MySQL_StmtPrepare(gDatabase, "SELECT name, amount, ratio, NULL AS nothing, %i + 1 AS next, %u AS big FROM mysql_statements_test WHERE name = %q")
    ;

    new
        text[16]
    ;

    ASSERT(MySQL_StmtQuery(select, true, 41, -1, "alpha"));
    ASSERT_EQ(Cache_NumRows(), 1);
    ASSERT_EQ(Cache_NumFields(), 6);
    ASSERT(Cache_GetValueName(0, "name", text));
    ASSERT_SAME(text, "alpha");
    ASSERT_EQ(CellInt(0, "amount"), 5);
    ASSERT_NEAR(CellFloat(0, "ratio"), 1.5, 0.0001);
    ASSERT(Test_IsNull(0, "nothing"));
    ASSERT_EQ(CellInt(0, "next"), 42);
    Cache_GetValueName(0, "big", text);
    ASSERT_SAME(text, "4294967295");
    ASSERT(MySQL_StmtQuery(select, true, 0, 0, "nobody"));
    ASSERT_EQ(Cache_NumRows(), 0);
    ASSERT(MySQL_StmtClose(select));
}

test ReadsLongCells() {
    new const
        Statement:select = MySQL_StmtPrepare(gDatabase, "SELECT REPEAT(%q, %i) AS long_text")
    ;

    new
        text[400]
    ;

    ASSERT(MySQL_StmtQuery(select, true, "abc", 100));
    ASSERT(Cache_GetValueName(0, "long_text", text));
    ASSERT_EQ(strlen(text), 300);
    ASSERT_EQ(text[299], 'c');
    MySQL_StmtClose(select);
}

test ExecutesLater() {
    Test_Async(3000);
    ASSERT(MySQL_StmtExecute(gInsert, "OnExecuted", "i", 7, "beta", 6, 2.5));
}

public OnExecuted(context) {
    ASSERT_EQ(context, 7);
    ASSERT_EQ(MySQL_Errno(gDatabase), 0);
    ASSERT_EQ(Cache_AffectedRows(), 1);
    Test_Done();

    return 1;
}

test SendsBatches() {
    new const
        Batch:batch = MySQL_BatchCreate(gInsert)
    ;

    new
        name[32]
    ;

    for (new i; i != 2000; ++i) {
        format(name, sizeof (name), "row %i", i);
        ASSERT(MySQL_BatchAddRow(batch, name, i, float(i) / 2.0));
    }

    ASSERT_EQ(MySQL_BatchRows(batch), 2000);
    ASSERT(MySQL_BatchQuery(batch));
    ASSERT_EQ(Cache_AffectedRows(), 2000);
    ASSERT_EQ(MySQL_BatchRows(batch), -1);
    ASSERT_EQ(Count("name LIKE 'row %%'"), 2000);
    MySQL_Query(gDatabase, "SELECT SUM(amount) AS total, MAX(ratio) AS top FROM mysql_statements_test WHERE name LIKE 'row %'");
    ASSERT_EQ(CellInt(0, "total"), 1999000);
    ASSERT_NEAR(CellFloat(0, "top"), 999.5, 0.001);
}

test UpdatesInBatches() {
    new
        Batch:batch = MySQL_BatchCreate(gUpsert),
        name[32]
    ;

    for (new i; i != 100; ++i) {
        format(name, sizeof (name), "row %i", i);
        MySQL_BatchAddRow(batch, name, 1);
    }

    ASSERT(MySQL_BatchQuery(batch));
    MySQL_Query(gDatabase, "SELECT SUM(amount) AS total FROM mysql_statements_test WHERE name LIKE 'row %'");
    ASSERT_EQ(CellInt(0, "total"), 1999000 - 4950 + 100);
}

test CopiesValuesAtOnce() {
    new
        Batch:batch = MySQL_BatchCreate(gUpsert),
        name[32]
    ;

    for (new i; i != 300; ++i) {
        format(name, sizeof (name), "copy %i", i);
        MySQL_BatchAddRow(batch, name, i);
    }

    name = "changed afterwards";
    ASSERT(MySQL_BatchQuery(batch));
    ASSERT_EQ(Count("name LIKE 'copy %%'"), 300);
    MySQL_Query(gDatabase, "SELECT COUNT(DISTINCT amount) AS total FROM mysql_statements_test WHERE name LIKE 'copy %'");
    ASSERT_EQ(CellInt(0, "total"), 300);
}

test SplitsWhatDoesNotFit() {
    new const
        Statement:big = MySQL_StmtPrepare(gDatabase, "INSERT INTO mysql_statements_test (name, amount, big) VALUES (%q, %i, %q)")
    ;

    new
        Batch:batch = MySQL_BatchCreate(big),
        name[32],
        text[601]
    ;

    for (new i; i != 600; ++i) {
        text[i] = 'a' + i % 26;
    }

    for (new i; i != 3000; ++i) {
        format(name, sizeof (name), "big %i", i);
        MySQL_BatchAddRow(batch, name, i, text);
    }

    ASSERT(MySQL_BatchQuery(batch));
    ASSERT_EQ(Cache_AffectedRows(), 3000);
    ASSERT_EQ(Count("name LIKE 'big %%' AND LENGTH(big) = 600"), 3000);
    MySQL_StmtClose(big);
}

test SplitBatchIsAllOrNothing() {
    new const
        Statement:big = MySQL_StmtPrepare(gDatabase, "INSERT INTO mysql_statements_test (name, amount, big) VALUES (%q, %i, %q)")
    ;

    new
        Batch:batch = MySQL_BatchCreate(big),
        name[32],
        text[601]
    ;

    for (new i; i != 600; ++i) {
        text[i] = 'z';
    }

    for (new i; i != 3000; ++i) {
        format(name, sizeof (name), "whole %i", i);
        MySQL_BatchAddRow(batch, name, i, text);
    }

    MySQL_BatchAddRow(batch, "whole 0", 0, text);
    gErrors = 0;
    ASSERT_EQ(MySQL_BatchQuery(batch), MYSQL_INVALID_CACHE);
    ASSERT_EQ(MySQL_Errno(gDatabase), 1062);
    ASSERT_EQ(gErrors, 1);
    ASSERT_EQ(Count("name LIKE 'whole %%'"), 0);
    MySQL_StmtClose(big);
}

test FailedBatchCallsOnQueryError() {
    new
        Batch:batch = MySQL_BatchCreate(gInsert)
    ;

    MySQL_BatchAddRow(batch, "alpha", 1, 1.0);
    Test_Async(3000);
    ASSERT(MySQL_BatchExecute(batch, "OnBatchFailed", "i", 9));
}

public OnBatchFailed(context) {
    Test_Fail(__line, "the public of a failed batch was called");

    return 1;
}

test EmptyBatchCallsBack() {
    Test_Async(3000);
    ASSERT(MySQL_BatchExecute(MySQL_BatchCreate(gInsert), "OnEmptyBatch", "i", 3));
}

public OnEmptyBatch(context) {
    ASSERT_EQ(context, 3);
    ASSERT_EQ(MySQL_Errno(gDatabase), 0);
    ASSERT_EQ(Cache_AffectedRows(), 0);
    Test_Done();

    return 1;
}

test WritesJSON() {
    new
        text[64]
    ;

    new const
        written[] = "\"a\\\"b\\\\c\\n\\t\"",
        said[] = "he said \"hi\" \\ bye"
    ;

    MySQL_Format(gDatabase, text, sizeof (text), "%j", "a\"b\\c\n\t");
    ASSERT_SAME(text, written);

    new const
        Statement:json = MySQL_StmtPrepare(gDatabase, "INSERT INTO mysql_statements_test (name, amount, doc) VALUES (%q, %i, %Q)"),
        Builder:doc = MySQL_BuilderCreate(gDatabase)
    ;

    MySQL_BuilderAppend(doc, "{%j: %j, %j: %i}", "say", said, "n", 3);
    ASSERT(MySQL_StmtQuery(json, true, "json", 1, doc));
    MySQL_BuilderClear(doc);
    ASSERT_EQ(MySQL_BuilderLength(doc), 0);
    MySQL_BuilderDestroy(doc);

    ASSERT(MySQL_Query(gDatabase, "SELECT doc FROM mysql_statements_test WHERE name = 'json'"));
    ASSERT(Cache_GetJSONValue(0, "doc", "say", text));
    ASSERT_SAME(text, said);
    ASSERT_EQ(JSONInt(0, "doc", "n"), 3);
    MySQL_StmtClose(json);
}

test RefusesWrongValues() {
    new
        Batch:batch = MySQL_BatchCreate(gInsert)
    ;

    ASSERT_EQ(MySQL_StmtQuery(gInsert, true, "only a name"), MYSQL_INVALID_CACHE);
    ASSERT_FALSE(MySQL_BatchAddRow(batch, "two", 2));
    ASSERT_EQ(MySQL_BatchRows(batch), 0);
    ASSERT_FALSE(MySQL_StmtExecute(gInsert, "", "", "too", 1, 1.0, 4));
    ASSERT_EQ(MySQL_StmtPrepare(gDatabase, "SELECT %z"), MYSQL_INVALID_STATEMENT);
    ASSERT_EQ(MySQL_StmtPrepare(MYSQL_INVALID_HANDLE, "SELECT 1"), MYSQL_INVALID_STATEMENT);
    ASSERT(MySQL_BatchDestroy(batch));
    ASSERT_FALSE(MySQL_BatchDestroy(batch));
}

test ReportsBadStatements() {
    new const
        Statement:bad = MySQL_StmtPrepare(gDatabase, "SELEC nothing FROM %i")
    ;

    ASSERT_NE(bad, MYSQL_INVALID_STATEMENT);
    gErrors = 0;
    ASSERT_EQ(MySQL_StmtQuery(bad, true, 1), MYSQL_INVALID_CACHE);
    ASSERT_EQ(MySQL_Errno(gDatabase), 1064);
    ASSERT_GE(gErrors, 1);

    new const
        Statement:own = MySQL_StmtPrepare(gDatabase, "SELECT ? + %i AS sum")
    ;

    ASSERT_EQ(MySQL_StmtQuery(own, true, 1), MYSQL_INVALID_CACHE);
    ASSERT_EQ(MySQL_Errno(gDatabase), 2034);
    MySQL_StmtClose(bad);
    MySQL_StmtClose(own);
}

test ClosesStatements() {
    new const
        Statement:select = MySQL_StmtPrepare(gDatabase, "SELECT %i AS one"),
        Batch:batch = MySQL_BatchCreate(select)
    ;

    ASSERT(MySQL_StmtQuery(select, true, 1));
    ASSERT(MySQL_StmtClose(select));
    ASSERT_EQ(MySQL_StmtQuery(select, true, 1), MYSQL_INVALID_CACHE);
    ASSERT_EQ(MySQL_BatchRows(batch), -1);
    ASSERT_FALSE(MySQL_StmtClose(select));
}

test PreparesAgainAfterReconnect() {
    new const
        Statement:select = MySQL_StmtPrepare(gDatabase, "SELECT %i * 2 AS twice")
    ;

    ASSERT(MySQL_StmtQuery(select, true, 4));
    ASSERT_EQ(CellInt(0, "twice"), 8);
    MySQL_Query(gDatabase, "KILL CONNECTION_ID()", false);
    ASSERT(MySQL_StmtQuery(select, true, 5));
    ASSERT_EQ(CellInt(0, "twice"), 10);
    MySQL_StmtClose(select);
}

test KeepsBatchesApart() {
    new
        Batch:first = MySQL_BatchCreate(gUpsert),
        Batch:second = MySQL_BatchCreate(gUpsert)
    ;

    MySQL_BatchAddRow(first, "apart 1", 1);
    MySQL_BatchAddRow(second, "apart 2", 2);
    MySQL_BatchAddRow(first, "apart 3", 3);
    ASSERT_EQ(MySQL_BatchRows(first), 2);
    ASSERT_EQ(MySQL_BatchRows(second), 1);
    ASSERT(MySQL_BatchQuery(second));
    ASSERT_EQ(Count("name LIKE 'apart %%'"), 1);
    ASSERT(MySQL_BatchQuery(first));
    MySQL_Query(gDatabase, "SELECT SUM(amount) AS total FROM mysql_statements_test WHERE name LIKE 'apart %'");
    ASSERT_EQ(CellInt(0, "total"), 6);
}

public OnTestsFinished(tests, checks, fails) {
    MySQL_Query(gDatabase, "DROP TABLE IF EXISTS mysql_statements_test", false);
    MySQL_Close(gDatabase);

    return 1;
}

main() {}
