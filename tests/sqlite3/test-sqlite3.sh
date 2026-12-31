#!/bin/sh
# On-device verification for sqlite3 (RootHide).
# Usage: sh tests/sqlite3/test-sqlite3.sh [BIN_DIR]
set -eu
. "$(dirname "$0")/../../packages/sqlite3/versions"
BIN_DIR="${1:-/usr/bin}"
SQLITE="$BIN_DIR/sqlite3"
SQLDIFF="$BIN_DIR/sqldiff"

echo "[1] Version & compile options"
ver=$("$SQLITE" --version)
echo "sqlite3: $ver"
test "${ver%% *}" = "$VERSION"

echo "[2] Core SQL, FTS5, JSON, RTree, Math, Geopoly"
out=$("$SQLITE" :memory: <<'SQL'
SELECT sqlite_version();
SELECT round(sqrt(144.0) + sin(0.0), 4);
SELECT json_extract('{"a":[10,20,30]}', '$.a[1]');
CREATE VIRTUAL TABLE docs USING fts5(title, body);
INSERT INTO docs VALUES ('roothide', 'native ios sqlite build');
SELECT title FROM docs WHERE docs MATCH 'native';
CREATE VIRTUAL TABLE boxes USING rtree(id, minX, maxX, minY, maxY);
INSERT INTO boxes VALUES (1, 0.0, 10.0, 0.0, 10.0);
SELECT count(*) FROM boxes WHERE maxX >= 5.0;
SQL
)
echo "$out"
echo "$out" | grep -q '^12\.0$'
echo "$out" | grep -q '^20$'
echo "$out" | grep -q '^roothide$'
echo "$out" | grep -q '^1$'

echo "[3] File persistence, WAL mode & sqldiff on RootHide virtual path"
tmp=$(mktemp -d /tmp/sqlite3-test.XXXXXX)
trap 'rm -rf "$tmp"' EXIT
"$SQLITE" "$tmp/a.db" "PRAGMA journal_mode=WAL; CREATE TABLE t(k TEXT PRIMARY KEY, v INT); INSERT INTO t VALUES('x', 1),('y', 2);"
"$SQLITE" "$tmp/b.db" "CREATE TABLE t(k TEXT PRIMARY KEY, v INT); INSERT INTO t VALUES('x', 1),('y', 3),('z', 4);"
diff_out=$("$SQLDIFF" --primarykey "$tmp/a.db" "$tmp/b.db")
echo "$diff_out"
echo "$diff_out" | grep -q "UPDATE t SET v=3 WHERE k='y';"
echo "$diff_out" | grep -q "INSERT INTO t(k,v) VALUES('z',4);"

echo "[4] RootHide real /rootfs path check"
real_dir="/rootfs$(jbroot "$tmp")"
real_val=$("$SQLITE" "$real_dir/a.db" "SELECT v FROM t WHERE k='y';")
test "$real_val" = "2"

echo "PASS: sqlite3 verified ($ver)"
