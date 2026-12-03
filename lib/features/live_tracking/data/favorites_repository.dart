import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';

abstract interface class FavoritesRepository {
  Future<Set<String>> load();
  Future<void> setFavorite(String line, {required bool favorite});
  Future<void> close();
}

/// Stores only line identifiers in an app-private SQLite database.
class SqliteFavoritesRepository implements FavoritesRepository {
  SqliteFavoritesRepository({DatabaseFactory? factory, this.databasePath})
    : _factory = factory;

  final DatabaseFactory? _factory;
  final String? databasePath;
  Future<Database>? _database;

  Future<Database> _open() {
    final existing = _database;
    if (existing != null) return existing;
    final opening = _openDatabase();
    _database = opening;
    opening.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {
        if (identical(_database, opening)) _database = null;
      },
    );
    return opening;
  }

  Future<Database> _openDatabase() async {
    if (_factory == null &&
        (kIsWeb ||
            !{
              TargetPlatform.android,
              TargetPlatform.iOS,
              TargetPlatform.macOS,
            }.contains(defaultTargetPlatform))) {
      throw UnsupportedError('SQLite is not configured for this platform.');
    }
    final factory = _factory ?? databaseFactory;
    final file =
        databasePath ??
        path.join(await factory.getDatabasesPath(), 'eob_favorites.db');
    return factory.openDatabase(
      file,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, version) => db.execute(
          'CREATE TABLE favorites (line TEXT PRIMARY KEY NOT NULL)',
        ),
      ),
    );
  }

  @override
  Future<Set<String>> load() async {
    final db = await _open();
    final rows = await db.query('favorites', columns: ['line']);
    return rows.map((row) => row['line']! as String).toSet();
  }

  @override
  Future<void> setFavorite(String line, {required bool favorite}) async {
    final db = await _open();
    if (favorite) {
      await db.insert('favorites', {
        'line': line,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    } else {
      await db.delete('favorites', where: 'line = ?', whereArgs: [line]);
    }
  }

  @override
  Future<void> close() async {
    final opening = _database;
    if (opening == null) return;
    try {
      final db = await opening;
      await db.close();
    } catch (_) {
      // A failed open has no database to close.
    }
  }
}
