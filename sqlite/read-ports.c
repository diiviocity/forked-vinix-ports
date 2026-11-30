#include <sqlite3.h>
#include <string.h>

int main(void) {
    sqlite3 *db;
    sqlite3_stmt *statement;
    const char *query = "SELECT name FROM names WHERE names MATCH 'Vinix'";
    if (sqlite3_open_v2("ports.db", &db, SQLITE_OPEN_READONLY, NULL) != SQLITE_OK)
        return 1;
    if (sqlite3_prepare_v2(db, query, -1, &statement, NULL) != SQLITE_OK)
        return 2;
    if (sqlite3_step(statement) != SQLITE_ROW)
        return 3;
    const unsigned char *name = sqlite3_column_text(statement, 0);
    if (!name || strcmp((const char *)name, "Vinix ports") || sqlite3_step(statement) != SQLITE_DONE)
        return 4;
    sqlite3_finalize(statement);
    return sqlite3_close(db) != SQLITE_OK;
}
