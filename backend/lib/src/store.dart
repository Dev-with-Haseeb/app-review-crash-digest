import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:sqlite3/open.dart';
import 'package:sqlite3/sqlite3.dart';

import 'models.dart';

bool _loaderConfigured = false;

/// Some Linux images ship only libsqlite3.so.0 (no unversioned .so symlink).
/// Point the loader at it when the default name is missing.
void _configureSqliteLoader() {
  if (_loaderConfigured) return;
  _loaderConfigured = true;
  if (!Platform.isLinux) return;
  try {
    DynamicLibrary.open('libsqlite3.so');
  } catch (_) {
    open.overrideFor(
      OperatingSystem.linux,
      () => DynamicLibrary.open('libsqlite3.so.0'),
    );
  }
}

/// SQLite-backed storage. Deliberately boring: three tables, no ORM.
///
/// Demo and real mode use separate database files by default
/// (digest.db vs digest-real.db, see bin/server.dart) so fictional and
/// real rows never mix; the server additionally filters by review
/// `source` when building a digest, as belt-and-braces.
class DigestStore {
  DigestStore(String path) : _db = _open(() => sqlite3.open(path)) {
    _migrate();
  }

  DigestStore.memory() : _db = _open(() => sqlite3.openInMemory()) {
    _migrate();
  }

  static Database _open(Database Function() openDb) {
    _configureSqliteLoader();
    return openDb();
  }

  final Database _db;

  void _migrate() {
    _db.execute('''
      CREATE TABLE IF NOT EXISTS reviews (
        id TEXT PRIMARY KEY, rating INTEGER, title TEXT, body TEXT,
        author TEXT, platform TEXT, app_version TEXT, date TEXT, source TEXT,
        fetched_at TEXT
      );
      CREATE TABLE IF NOT EXISTS crashes (
        id TEXT PRIMARY KEY, title TEXT, event_count INTEGER, platform TEXT,
        app_version TEXT, date TEXT, stack_trace TEXT, source TEXT
      );
      CREATE TABLE IF NOT EXISTS digests (
        id TEXT PRIMARY KEY, generated_at TEXT, payload TEXT
      );
    ''');
    // v1.1: databases created before fetched_at existed get the column.
    final columns = _db
        .select('PRAGMA table_info(reviews)')
        .map((r) => r['name'] as String)
        .toSet();
    if (!columns.contains('fetched_at')) {
      _db.execute('ALTER TABLE reviews ADD COLUMN fetched_at TEXT');
    }
  }

  /// Upserts a batch (primary-key replace, so re-ingesting the same
  /// reviews is idempotent); returns how many rows were written.
  /// [fetchedAt] stamps when real-source reviews were pulled from the
  /// store; null for demo/payload ingests.
  ({int reviews, int crashes}) ingest(
      List<Review> reviews, List<CrashReport> crashes,
      {DateTime? fetchedAt}) {
    _db.execute('BEGIN');
    try {
      final r = _db.prepare('INSERT OR REPLACE INTO reviews '
          '(id, rating, title, body, author, platform, app_version, date, '
          'source, fetched_at) VALUES (?,?,?,?,?,?,?,?,?,?)');
      for (final v in reviews) {
        r.execute([
          v.id,
          v.rating,
          v.title,
          v.body,
          v.author,
          v.platform,
          v.appVersion,
          v.date.toIso8601String().substring(0, 10),
          v.source,
          fetchedAt?.toUtc().toIso8601String(),
        ]);
      }
      r.dispose();
      final c = _db
          .prepare('INSERT OR REPLACE INTO crashes VALUES (?,?,?,?,?,?,?,?)');
      for (final v in crashes) {
        c.execute([
          v.id,
          v.title,
          v.eventCount,
          v.platform,
          v.appVersion,
          v.date.toIso8601String().substring(0, 10),
          v.stackTrace,
          v.source,
        ]);
      }
      c.dispose();
      _db.execute('COMMIT');
    } catch (_) {
      _db.execute('ROLLBACK');
      rethrow;
    }
    return (reviews: reviews.length, crashes: crashes.length);
  }

  List<Review> allReviews() {
    final rows = _db.select('SELECT * FROM reviews ORDER BY date DESC');
    return rows
        .map((r) => Review(
              id: r['id'] as String,
              rating: r['rating'] as int,
              title: r['title'] as String,
              body: r['body'] as String,
              author: r['author'] as String,
              platform: r['platform'] as String,
              appVersion: r['app_version'] as String,
              date: DateTime.parse(r['date'] as String),
              source: r['source'] as String,
            ))
        .toList();
  }

  /// When a stored review was fetched from its real source, if recorded.
  DateTime? fetchedAtFor(String reviewId) {
    final rows =
        _db.select('SELECT fetched_at FROM reviews WHERE id = ?', [reviewId]);
    if (rows.isEmpty) return null;
    final value = rows.first['fetched_at'] as String?;
    return value == null ? null : DateTime.parse(value);
  }

  List<CrashReport> allCrashes() {
    final rows = _db.select('SELECT * FROM crashes ORDER BY event_count DESC');
    return rows
        .map((r) => CrashReport(
              id: r['id'] as String,
              title: r['title'] as String,
              eventCount: r['event_count'] as int,
              platform: r['platform'] as String,
              appVersion: r['app_version'] as String,
              date: DateTime.parse(r['date'] as String),
              stackTrace: r['stack_trace'] as String,
              source: r['source'] as String,
            ))
        .toList();
  }

  void saveDigest(Digest digest) {
    _db.execute('INSERT OR REPLACE INTO digests VALUES (?,?,?)', [
      digest.id,
      digest.generatedAt.toIso8601String(),
      jsonEncode(digest.toJson()),
    ]);
  }

  Map<String, dynamic>? latestDigestJson() {
    final rows = _db.select('SELECT payload FROM digests '
        'ORDER BY generated_at DESC, rowid DESC LIMIT 1');
    if (rows.isEmpty) return null;
    return jsonDecode(rows.first['payload'] as String) as Map<String, dynamic>;
  }

  /// Stored digests, newest first (digest ids are unique per generation,
  /// so history accumulates instead of overwriting).
  List<Map<String, dynamic>> digestHistory({int limit = 20}) {
    final rows = _db.select(
        'SELECT payload FROM digests '
        'ORDER BY generated_at DESC, rowid DESC LIMIT ?',
        [limit]);
    return rows
        .map((r) => jsonDecode(r['payload'] as String) as Map<String, dynamic>)
        .toList();
  }

  ({int reviews, int crashes}) counts() {
    final r = _db.select('SELECT COUNT(*) c FROM reviews').first['c'] as int;
    final c = _db.select('SELECT COUNT(*) c FROM crashes').first['c'] as int;
    return (reviews: r, crashes: c);
  }

  void close() => _db.dispose();
}
