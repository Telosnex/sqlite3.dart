// A one-pass, read-only text virtual table on a disposable SQLite connection.
// SQLite owns these structures. No Dart callbacks run on close or finalization.
#include "sqlite3mc_amalgamation.h"
#include <string.h>

// op = -2: filter, -1: advance, >=0: return the indicated column.
// Return 1 for a row, 0 for EOF or successful xColumn, -1 for failure.
typedef int StreamCall(sqlite3 *, int, int, const char *, int,
                       sqlite3_value **, sqlite3_context *);
#ifdef __wasm__
__attribute__((import_module("dart"), import_name("stream_call")))
extern StreamCall dart_stream_call;
#endif

typedef struct {
  sqlite3 *db;
  StreamCall *call;
  int orderMask;
  int started;
} Stream;

typedef struct {
  sqlite3_vtab base;
  Stream *stream;
} Table;

typedef struct {
  sqlite3_vtab_cursor base;
  sqlite3_int64 row;
  int eof;
} Cursor;

static int connectStream(sqlite3 *db, void *data, int argc, const char *const *argv,
                         sqlite3_vtab **out, char **error) {
  (void)error;
  if (argc < 4 || argc > 19) return SQLITE_ERROR;
  sqlite3_str *sql = sqlite3_str_new(db);
  sqlite3_str_appendall(sql, "CREATE TABLE x(");
  for (int i = 3; i < argc; i++) {
    sqlite3_str_appendf(sql, "%s\"%w\" TEXT", i == 3 ? "" : ",", argv[i]);
  }
  sqlite3_str_appendall(sql, ")");
  char *schema = sqlite3_str_finish(sql);
  if (!schema) return SQLITE_NOMEM;
  int rc = sqlite3_declare_vtab(db, schema);
  sqlite3_free(schema);
  if (rc != SQLITE_OK) return rc;
  Table *table = sqlite3_malloc(sizeof(Table));
  if (!table) return SQLITE_NOMEM;
  memset(table, 0, sizeof(*table));
  table->stream = data;
  *out = &table->base;
  return SQLITE_OK;
}

static int bestIndex(sqlite3_vtab *vtab, sqlite3_index_info *info) {
  // Pass literal binary TEXT comparisons as hints. SQLite rechecks every
  // predicate. Skip IN, non-literals and non-binary collations.
  char plan[33];
  int n = 0;
  for (int i = 0; i < info->nConstraint && n < 16; i++) {
    const struct sqlite3_index_constraint *c = &info->aConstraint[i];
    if (!c->usable || c->iColumn < 0 || c->iColumn >= 16) continue;
    char op;
    switch (c->op) {
      case SQLITE_INDEX_CONSTRAINT_EQ: op = '='; break;
      case SQLITE_INDEX_CONSTRAINT_LT: op = '<'; break;
      case SQLITE_INDEX_CONSTRAINT_LE: op = 'l'; break;
      case SQLITE_INDEX_CONSTRAINT_GT: op = '>'; break;
      case SQLITE_INDEX_CONSTRAINT_GE: op = 'g'; break;
      default: continue;
    }
    const char *collation = sqlite3_vtab_collation(info, i);
    sqlite3_value *rhs = NULL;
    if (!collation || sqlite3_stricmp(collation, "BINARY") ||
        sqlite3_vtab_rhs_value(info, i, &rhs) != SQLITE_OK || !rhs ||
        sqlite3_value_type(rhs) != SQLITE_TEXT) continue;
    plan[2 * n] = (char)('a' + c->iColumn);
    plan[2 * n + 1] = op;
    info->aConstraintUsage[i].argvIndex = ++n;
  }
  plan[2 * n] = 0;
  info->idxStr = sqlite3_mprintf("%s", plan);
  if (!info->idxStr) return SQLITE_NOMEM;
  info->needToFreeIdxStr = 1;
  info->idxNum = (int)(info->colUsed & 0xffff);
  // Low 16 bits are projected columns, then a one-based order column and
  // one direction bit. Consume only a single, explicitly supported order.
  int mask = ((Table *)vtab)->stream->orderMask;
  if (info->nOrderBy == 1) {
    int col = info->aOrderBy[0].iColumn;
    if (col >= 0 && col < 16 && (mask & (1 << col))) {
      info->orderByConsumed = 1;
      info->idxNum |= (col + 1) << 16;
      if (info->aOrderBy[0].desc) info->idxNum |= 1 << 21;
    }
  }
  // Never advertise a cheap rescan. A second scan fails closed.
  info->estimatedCost = 1000000;
  return SQLITE_OK;
}

static int disconnectStream(sqlite3_vtab *vtab) {
  sqlite3_free(vtab);
  return SQLITE_OK;
}
static int openStream(sqlite3_vtab *vtab, sqlite3_vtab_cursor **out) {
  (void)vtab;
  Cursor *cursor = sqlite3_malloc(sizeof(Cursor));
  if (!cursor) return SQLITE_NOMEM;
  memset(cursor, 0, sizeof(*cursor));
  *out = &cursor->base;
  return SQLITE_OK;
}
static int closeStream(sqlite3_vtab_cursor *cursor) {
  sqlite3_free(cursor);
  return SQLITE_OK;
}
static Stream *streamOf(sqlite3_vtab_cursor *cursor) {
  return ((Table *)cursor->pVtab)->stream;
}
static int nextStream(sqlite3_vtab_cursor *cursor) {
  Stream *s = streamOf(cursor);
  Cursor *c = (Cursor *)cursor;
  int row = s->call(s->db, -1, 0, NULL, 0, NULL, NULL);
  c->eof = row == 0;
  c->row++;
  return row < 0 ? SQLITE_ERROR : SQLITE_OK;
}
static int filterStream(sqlite3_vtab_cursor *cursor, int flags, const char *plan,
                        int argc, sqlite3_value **argv) {
  Stream *s = streamOf(cursor);
  if (s->started) return SQLITE_ERROR;
  s->started = 1;
  if (s->call(s->db, -2, flags, plan, argc, argv, NULL) != 0) return SQLITE_ERROR;
  return nextStream(cursor);
}
static int eofStream(sqlite3_vtab_cursor *cursor) { return ((Cursor *)cursor)->eof; }
static int columnStream(sqlite3_vtab_cursor *cursor, sqlite3_context *ctx, int i) {
  Stream *s = streamOf(cursor);
  return s->call(s->db, i, 0, NULL, 0, NULL, ctx) == 0 ? SQLITE_OK : SQLITE_ERROR;
}
static int rowidStream(sqlite3_vtab_cursor *cursor, sqlite3_int64 *id) {
  *id = ((Cursor *)cursor)->row;
  return SQLITE_OK;
}
static const sqlite3_module module = {
  1, connectStream, connectStream, bestIndex, disconnectStream, disconnectStream,
  openStream, closeStream, filterStream, nextStream, eofStream, columnStream, rowidStream
};

SQLITE_API int dart_sqlite3_stream(sqlite3 *db, int orderMask
#ifndef __wasm__
                                    , StreamCall *call
#endif
) {
  Stream *s = sqlite3_malloc(sizeof(Stream));
  if (!s) return SQLITE_NOMEM;
  s->db = db;
  s->orderMask = orderMask;
  s->started = 0;
#ifdef __wasm__
  s->call = dart_stream_call;
#else
  s->call = call;
#endif
  // Remove local modules. Built-ins may still resolve; authorize reads separately.
  sqlite3_drop_modules(db, NULL);
  return sqlite3_create_module_v2(db, "dart_stream", &module, s, sqlite3_free);
}
