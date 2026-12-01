#include <open.mp>
#include <mysql>
#include "test.inc"

static const gTests[][MAX_TEST_NAME] = {
    "HashesWithArgon2",
    "VerifiesArgon2",
    "HashesWithBcrypt",
    "VerifiesBcrypt",
    "ReadsKnownHashes",
    "RefusesBadInput",
    "UsesTheCostsGiven"
};

/**
 * Password hashing: hashes made by the component, verified right and wrong, known Argon2 and bcrypt
 * hashes, and the costs it refuses. Needs no database.
 */

static
    gArgon2[MYSQL_HASH_LENGTH],
    gBcrypt[MYSQL_HASH_LENGTH],
    gAnswers
;

forward OnArgon2Hashed(context, const hash[]);
forward OnBcryptHashed(context, const hash[]);
forward OnChecked(context, bool:match);
forward OnNever(context, const hash[]);
forward OnCheapHashed(context, const hash[]);

test HashesWithArgon2() {
    Test_Async(5000);
    ASSERT(MySQL_HashArgon2("secret123", "OnArgon2Hashed", "i", 0));
}

public OnArgon2Hashed(context, const hash[]) {
    new const
        prefix[] = "$argon2id$v=19$m=19456,t=2,p=1$"
    ;

    ASSERT_EQ(strfind(hash, prefix), 0);
    strcopy(gArgon2, hash);
    Test_Done();

    return 1;
}

test VerifiesArgon2() {
    gAnswers = 0;
    Test_Async(5000);
    ASSERT(MySQL_VerifyPassword("secret123", gArgon2, "OnChecked", "i", 1));
    ASSERT(MySQL_VerifyPassword("secret124", gArgon2, "OnChecked", "i", 0));
}

public OnChecked(context, bool:match) {
    ASSERT_EQ(match, bool:context);

    if (++gAnswers == 2) {
        Test_Done();
    }

    return 1;
}

test HashesWithBcrypt() {
    Test_Async(5000);
    ASSERT(MySQL_HashBcrypt("secret123", "OnBcryptHashed", "i", 0));
}

public OnBcryptHashed(context, const hash[]) {
    new const
        prefix[] = "$2b$12$"
    ;

    ASSERT_EQ(strfind(hash, prefix), 0);
    ASSERT_EQ(strlen(hash), 60);
    strcopy(gBcrypt, hash);
    Test_Done();

    return 1;
}

test VerifiesBcrypt() {
    gAnswers = 0;
    Test_Async(5000);
    ASSERT(MySQL_VerifyPassword("secret123", gBcrypt, "OnChecked", "i", 1));
    ASSERT(MySQL_VerifyPassword("secret124", gBcrypt, "OnChecked", "i", 0));
}

test ReadsKnownHashes() {
    new const
        bcrypt[] = "$2a$05$CCCCCCCCCCCCCCCCCCCCC.E5YPO9kmyuRGyh0XouQYb4YMJKvyOeW",
        argon2i[] = "$argon2i$v=19$m=65536,t=2,p=4$c29tZXNhbHQ$RdescudvJCsgt3ub+b+dWRWJTmaaJObG"
    ;

    gAnswers = 0;
    Test_Async(5000);
    ASSERT(MySQL_VerifyPassword("U*U", bcrypt, "OnChecked", "i", 1));
    ASSERT(MySQL_VerifyPassword("password", argon2i, "OnChecked", "i", 1));
}

test RefusesBadInput() {
    gAnswers = 1;
    ASSERT_FALSE(MySQL_HashArgon2("x", "OnMissing"));
    ASSERT_FALSE(MySQL_HashArgon2("x", ""));
    ASSERT_FALSE(MySQL_HashArgon2("x", "OnNever", "ii", 0));
    ASSERT_FALSE(MySQL_SetArgon2Costs(100));
    ASSERT_FALSE(MySQL_SetArgon2Costs(MYSQL_ARGON2_MEMORY, 0));
    ASSERT_FALSE(MySQL_SetArgon2Costs(MYSQL_ARGON2_MEMORY, MYSQL_ARGON2_ITERATIONS, 9));
    ASSERT_FALSE(MySQL_SetBcryptCost(3));
    ASSERT_FALSE(MySQL_SetBcryptCost(21));
    Test_Async(5000);
    ASSERT(MySQL_VerifyPassword("x", "not a hash", "OnChecked", "i", 0));
}

test UsesTheCostsGiven() {
    ASSERT(MySQL_SetArgon2Costs(8192, 1, 1));
    ASSERT(MySQL_SetBcryptCost(4));
    gAnswers = 0;
    Test_Async(5000);
    ASSERT(MySQL_HashArgon2("cheap", "OnCheapHashed", "i", 1));
    ASSERT(MySQL_HashBcrypt("cheap", "OnCheapHashed", "i", 2));
}

public OnCheapHashed(context, const hash[]) {
    if (context == 1) {
        ASSERT_EQ(strfind(hash, "$argon2id$v=19$m=8192,t=1,p=1$"), 0);
    } else {
        ASSERT_EQ(strfind(hash, "$2b$04$"), 0);
    }

    if (++gAnswers == 2) {
        MySQL_SetArgon2Costs();
        MySQL_SetBcryptCost();
        Test_Done();
    }

    return 1;
}

public OnNever(context, const hash[]) {
    return 1;
}

public OnGameModeInit() {
    Test_Run(gTests);

    return 1;
}

main() {}
