-- state: 0 new, 1 shown with its text, 2 hidden
CREATE TABLE IF NOT EXISTS reports (
  id INTEGER PRIMARY KEY AUTOINCREMENT, made INTEGER NOT NULL, state INTEGER NOT NULL DEFAULT 0,
  result TEXT NOT NULL, problem TEXT NOT NULL DEFAULT '', platform TEXT NOT NULL, app TEXT NOT NULL DEFAULT '',
  game TEXT NOT NULL, loader TEXT NOT NULL DEFAULT '', renderer TEXT NOT NULL DEFAULT '', device TEXT NOT NULL DEFAULT '',
  extra TEXT NOT NULL DEFAULT '', text TEXT NOT NULL DEFAULT '', has_log INTEGER NOT NULL DEFAULT 0,
  -- fixed: in which version; answer: 1 the player says it works, 2 still not, 3 still not and read; was: what the report said before; again: when
  fixed TEXT NOT NULL DEFAULT '', answer INTEGER NOT NULL DEFAULT 0, was TEXT NOT NULL DEFAULT '', again INTEGER NOT NULL DEFAULT 0);
CREATE INDEX IF NOT EXISTS reports_game ON reports (game, state);
CREATE INDEX IF NOT EXISTS reports_state ON reports (state, id);
-- Logs are only for the developer and are deleted after 90 days
CREATE TABLE IF NOT EXISTS logs (report INTEGER PRIMARY KEY, made INTEGER NOT NULL, data BLOB NOT NULL);
CREATE TABLE IF NOT EXISTS reviews (
  id INTEGER PRIMARY KEY AUTOINCREMENT, made INTEGER NOT NULL, state INTEGER NOT NULL DEFAULT 0,
  stars INTEGER NOT NULL, name TEXT NOT NULL DEFAULT '', platform TEXT NOT NULL, text TEXT NOT NULL DEFAULT '');
CREATE INDEX IF NOT EXISTS reviews_state ON reviews (state, id);
-- One vote for each idea and address; who: the address, signed
CREATE TABLE IF NOT EXISTS votes (idea TEXT NOT NULL, who TEXT NOT NULL, made INTEGER NOT NULL, PRIMARY KEY (idea, who));
-- salt: random word of this server; key: signature of the developer's key; open: the next browser at /admin may become the developer's
CREATE TABLE IF NOT EXISTS setup (name TEXT PRIMARY KEY, value TEXT NOT NULL);
-- How often an address sent something today; the address itself is not kept
CREATE TABLE IF NOT EXISTS hits (who TEXT PRIMARY KEY, day INTEGER NOT NULL, count INTEGER NOT NULL);
