import 'dart:io';

import 'package:eob/features/live_tracking/application/favorites_controller.dart';
import 'package:eob/features/live_tracking/data/favorites_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  test('favorites survive reopening SQLite and can be removed', () async {
    final directory = await Directory.systemTemp.createTemp(
      'eob_favorites_test_',
    );
    final file = path.join(directory.path, 'favorites.db');
    try {
      final first = SqliteFavoritesRepository(
        factory: databaseFactoryFfi,
        databasePath: file,
      );
      await first.setFavorite('8551', favorite: true);
      await first.setFavorite('9503', favorite: true);
      await first.close();

      final second = SqliteFavoritesRepository(
        factory: databaseFactoryFfi,
        databasePath: file,
      );
      expect(await second.load(), {'8551', '9503'});
      await second.setFavorite('8551', favorite: false);
      await second.close();

      final third = SqliteFavoritesRepository(
        factory: databaseFactoryFfi,
        databasePath: file,
      );
      expect(await third.load(), {'9503'});
      await third.close();
    } finally {
      await directory.delete(recursive: true);
    }
  });

  test('failed writes do not change the displayed favorite', () async {
    final repository = _FailingRepository();
    final controller = FavoritesController(repository: repository);
    await controller.load();
    await controller.toggle('8551');
    expect(controller.contains('8551'), isFalse);
    expect(controller.errorMessage, isNotNull);
    controller.dispose();
  });

  test('rapid toggles are saved in order', () async {
    final repository = _MemoryRepository();
    final controller = FavoritesController(repository: repository);
    await controller.load();
    await Future.wait([controller.toggle('8551'), controller.toggle('8551')]);
    expect(controller.lines, isEmpty);
    expect(repository.lines, isEmpty);
    controller.dispose();
  });
}

class _MemoryRepository implements FavoritesRepository {
  final lines = <String>{};

  @override
  Future<Set<String>> load() async => {...lines};

  @override
  Future<void> setFavorite(String line, {required bool favorite}) async {
    if (favorite) {
      lines.add(line);
    } else {
      lines.remove(line);
    }
  }

  @override
  Future<void> close() async {}
}

class _FailingRepository extends _MemoryRepository {
  @override
  Future<void> setFavorite(String line, {required bool favorite}) async {
    throw StateError('write failed');
  }
}
