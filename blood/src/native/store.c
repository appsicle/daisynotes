// SQLite through the copy macOS ships. Every pointer crossing into Blood is copied out.
#include <sqlite3.h>
#include <stdint.h>
#include <string.h>

uint64_t daisy_db_open(const uint8_t *path, size_t len) {
    char buf[4096];
    if (len == 0 || len >= sizeof buf || memchr(path, 0, len)) return 0;
    memcpy(buf, path, len);
    buf[len] = 0;
    sqlite3 *db = NULL;
    int flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX;
    if (sqlite3_open_v2(buf, &db, flags, NULL) != SQLITE_OK) {
        sqlite3_close_v2(db);
        return 0;
    }
    sqlite3_busy_timeout(db, 3000);
    return (uint64_t)(uintptr_t)db;
}

void daisy_db_close(uint64_t db) { sqlite3_close_v2((sqlite3 *)(uintptr_t)db); }

uint64_t daisy_db_prepare(uint64_t db, const uint8_t *sql, size_t len) {
    sqlite3_stmt *st = NULL;
    if (len > INT32_MAX) return 0;
    if (sqlite3_prepare_v2((sqlite3 *)(uintptr_t)db, (const char *)sql, (int)len, &st, NULL) != SQLITE_OK) return 0;
    return (uint64_t)(uintptr_t)st;
}

#define ST ((sqlite3_stmt *)(uintptr_t)st)

uint32_t daisy_db_bind_text(uint64_t st, uint32_t i, const uint8_t *p, size_t n) {
    return sqlite3_bind_text64(ST, (int)i, n ? (const char *)p : "", n, SQLITE_TRANSIENT, SQLITE_UTF8) == SQLITE_OK;
}
uint32_t daisy_db_bind_blob(uint64_t st, uint32_t i, const uint8_t *p, size_t n) {
    if (n == 0) return sqlite3_bind_zeroblob(ST, (int)i, 0) == SQLITE_OK;
    return sqlite3_bind_blob64(ST, (int)i, p, n, SQLITE_TRANSIENT) == SQLITE_OK;
}
uint32_t daisy_db_bind_int(uint64_t st, uint32_t i, int64_t v) { return sqlite3_bind_int64(ST, (int)i, v) == SQLITE_OK; }

// 1 row, 0 done, 2 error.
uint32_t daisy_db_step(uint64_t st) {
    int rc = sqlite3_step(ST);
    return rc == SQLITE_ROW ? 1u : rc == SQLITE_DONE ? 0u : 2u;
}
int64_t daisy_db_int(uint64_t st, uint32_t col) { return sqlite3_column_int64(ST, (int)col); }

// Copies column `col` when `out` is big enough. Always returns its full length.
uint64_t daisy_db_bytes(uint64_t st, uint32_t col, uint8_t *out, size_t cap) {
    const void *p = sqlite3_column_blob(ST, (int)col);
    uint64_t n = (uint64_t)sqlite3_column_bytes(ST, (int)col);
    if (p && n && n <= cap) memcpy(out, p, n);
    return n;
}
void daisy_db_finish(uint64_t st) { sqlite3_finalize(ST); }
uint64_t daisy_db_changes(uint64_t db) { return (uint64_t)sqlite3_changes((sqlite3 *)(uintptr_t)db); }
