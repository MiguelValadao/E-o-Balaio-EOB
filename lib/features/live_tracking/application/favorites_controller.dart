import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/favorites_repository.dart';

class FavoritesController extends ChangeNotifier {
  FavoritesController({required FavoritesRepository repository})
    : _repository = repository;

  final FavoritesRepository _repository;
  final Set<String> _lines = <String>{};
  Future<void> _pending = Future.value();
  bool _isLoading = true;
  bool _isReady = false;
  bool _disposed = false;
  String? _errorMessage;

  Set<String> get lines => Set.unmodifiable(_lines);
  bool get isLoading => _isLoading;
  bool get isReady => _isReady;
  String? get errorMessage => _errorMessage;
  bool contains(String line) => _lines.contains(line);

  Future<void> load() => _enqueue(() async {
    _isLoading = true;
    _errorMessage = null;
    _notify();
    try {
      final stored = await _repository.load();
      _lines
        ..clear()
        ..addAll(stored);
      _isReady = true;
    } catch (_) {
      _errorMessage = 'Não foi possível carregar os favoritos.';
    } finally {
      _isLoading = false;
      _notify();
    }
  });

  Future<void> toggle(String line) => _enqueue(() async {
    if (!_isReady) return;
    final favorite = !_lines.contains(line);
    try {
      await _repository.setFavorite(line, favorite: favorite);
      if (favorite) {
        _lines.add(line);
      } else {
        _lines.remove(line);
      }
      _errorMessage = null;
    } catch (_) {
      _errorMessage = 'Não foi possível salvar o favorito. Tente novamente.';
    }
    _notify();
  });

  Future<void> _enqueue(Future<void> Function() action) {
    final next = _pending.then((_) => action());
    _pending = next;
    return next;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_pending.then((_) => _repository.close()));
    super.dispose();
  }
}
