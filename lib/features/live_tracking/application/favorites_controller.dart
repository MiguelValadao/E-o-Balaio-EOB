import 'package:flutter/foundation.dart';

/// Keeps line favorites local to the running app.
///
/// There is no favorites endpoint in the current API, so this intentionally
/// does not persist or fabricate remote data.
class FavoritesController extends ChangeNotifier {
  final Set<String> _lines = <String>{};

  Set<String> get lines => Set.unmodifiable(_lines);

  bool contains(String line) => _lines.contains(line);

  void toggle(String line) {
    if (!_lines.add(line)) _lines.remove(line);
    notifyListeners();
  }
}
