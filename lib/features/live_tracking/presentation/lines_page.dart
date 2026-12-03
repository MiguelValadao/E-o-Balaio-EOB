import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import '../application/favorites_controller.dart';
import '../application/live_tracking_controller.dart';
import '../application/user_location_controller.dart';
import '../domain/bus_position.dart';

enum LineFilter { all, nearby, favorites }

class LinesPage extends StatefulWidget {
  const LinesPage({
    super.key,
    required this.tracking,
    required this.userLocation,
    required this.favorites,
    required this.onLineSelected,
  });

  final LiveTrackingController tracking;
  final UserLocationController userLocation;
  final FavoritesController favorites;
  final ValueChanged<String> onLineSelected;

  @override
  State<LinesPage> createState() => _LinesPageState();
}

class _LinesPageState extends State<LinesPage> {
  LineFilter _filter = LineFilter.all;

  @override
  void initState() {
    super.initState();
    widget.tracking.addListener(_rebuild);
    widget.userLocation.addListener(_rebuild);
    widget.favorites.addListener(_rebuild);
  }

  @override
  void dispose() {
    widget.tracking.removeListener(_rebuild);
    widget.userLocation.removeListener(_rebuild);
    widget.favorites.removeListener(_rebuild);
    super.dispose();
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  Future<void> _useLocation() async {
    await widget.userLocation.locate();
  }

  @override
  Widget build(BuildContext context) {
    final lines = _filteredLines();
    final hasLocation = widget.userLocation.location != null;
    return Scaffold(
      backgroundColor: const Color(0xFFF5F8F6),
      body: Stack(
        children: [
          const _LinesTopAccent(),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Linhas',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 31,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.8,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Pesquise uma linha e veja seus veículos e pontos.',
                    style: TextStyle(color: Color(0xFFD7EFE5), fontSize: 14),
                  ),
                  const SizedBox(height: 20),
                  _LineSearchField(
                    query: widget.tracking.lineQuery,
                    onChanged: widget.tracking.updateLineQuery,
                  ),
                  const SizedBox(height: 12),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _FilterChip(
                          label: 'Todas',
                          selected: _filter == LineFilter.all,
                          onSelected: () =>
                              setState(() => _filter = LineFilter.all),
                        ),
                        const SizedBox(width: 8),
                        _FilterChip(
                          label: 'Mais próximas',
                          icon: Icons.near_me_outlined,
                          selected: _filter == LineFilter.nearby,
                          onSelected: () {
                            setState(() => _filter = LineFilter.nearby);
                            if (!hasLocation) _useLocation();
                          },
                        ),
                        const SizedBox(width: 8),
                        _FilterChip(
                          label: 'Favoritas',
                          icon: Icons.star_outline_rounded,
                          selected: _filter == LineFilter.favorites,
                          onSelected: () =>
                              setState(() => _filter = LineFilter.favorites),
                        ),
                      ],
                    ),
                  ),
                  if (_filter == LineFilter.nearby && !hasLocation) ...[
                    const SizedBox(height: 12),
                    _LocationPrompt(
                      locating: widget.userLocation.isLocating,
                      onPressed: _useLocation,
                    ),
                  ],
                  if (widget.favorites.errorMessage != null) ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            widget.favorites.errorMessage!,
                            style: const TextStyle(color: Color(0xFFAF3A35)),
                          ),
                        ),
                        if (!widget.favorites.isReady)
                          TextButton(
                            onPressed: widget.favorites.load,
                            child: const Text('Tentar novamente'),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 16),
                  Expanded(
                    child: lines.isEmpty
                        ? _EmptyLines(filter: _filter)
                        : ListView.separated(
                            padding: const EdgeInsets.only(bottom: 12),
                            itemCount: lines.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: 10),
                            itemBuilder: (_, index) {
                              final line = lines[index];
                              final vehicles = widget.tracking.vehicles
                                  .where((vehicle) => vehicle.line == line)
                                  .toList(growable: false);
                              return _LineCard(
                                line: line,
                                vehicles: vehicles,
                                isSelected:
                                    line == widget.tracking.selectedLine,
                                isFavorite: widget.favorites.contains(line),
                                favoritesReady: widget.favorites.isReady,
                                distance: _nearestDistance(vehicles),
                                onFavorite: () => widget.favorites.toggle(line),
                                onTap: () => widget.onLineSelected(line),
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<String> _filteredLines() {
    var lines = widget.tracking.filteredLines;
    if (_filter == LineFilter.favorites) {
      final query = widget.tracking.lineQuery.trim().toUpperCase();
      lines =
          widget.favorites.lines
              .where((line) => line.toUpperCase().contains(query))
              .toList()
            ..sort();
    }
    if (_filter == LineFilter.nearby && widget.userLocation.location != null) {
      lines = lines.toList()
        ..sort(
          (first, second) =>
              _lineDistance(first).compareTo(_lineDistance(second)),
        );
    }
    return lines;
  }

  double _lineDistance(String line) =>
      _nearestDistance(
        widget.tracking.vehicles.where((vehicle) => vehicle.line == line),
      ) ??
      double.infinity;

  double? _nearestDistance(Iterable<BusPosition> vehicles) {
    final location = widget.userLocation.location;
    if (location == null || vehicles.isEmpty) return null;
    final distance = const Distance();
    return vehicles
        .map(
          (vehicle) =>
              distance.as(LengthUnit.Meter, location, vehicle.location),
        )
        .reduce((first, next) => first < next ? first : next);
  }
}

class _LinesTopAccent extends StatelessWidget {
  const _LinesTopAccent();

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: SizedBox(
      height: 190,
      width: double.infinity,
      child: ClipRRect(
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(32)),
        child: Stack(
          fit: StackFit.expand,
          children: [
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFF075B49), Color(0xFF008D6B)],
                ),
              ),
            ),
            Positioned(
              top: -112,
              right: -54,
              child: _AccentOrb(size: 226, color: Color(0x1FFFFFFF)),
            ),
            Positioned(
              bottom: -68,
              left: -34,
              child: _AccentOrb(size: 144, color: Color(0x14000000)),
            ),
          ],
        ),
      ),
    ),
  );
}

class _AccentOrb extends StatelessWidget {
  const _AccentOrb({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}

class _LineSearchField extends StatefulWidget {
  const _LineSearchField({required this.query, required this.onChanged});

  final String query;
  final ValueChanged<String> onChanged;

  @override
  State<_LineSearchField> createState() => _LineSearchFieldState();
}

class _LineSearchFieldState extends State<_LineSearchField> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.query);
  }

  @override
  void didUpdateWidget(covariant _LineSearchField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_controller.text != widget.query) _controller.text = widget.query;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: _controller,
    onChanged: widget.onChanged,
    textInputAction: TextInputAction.search,
    decoration: InputDecoration(
      hintText: 'Digite a linha, ex.: 8551',
      prefixIcon: const Icon(Icons.search_rounded),
      suffixIcon: _controller.text.isEmpty
          ? null
          : IconButton(
              tooltip: 'Limpar busca',
              onPressed: () {
                _controller.clear();
                widget.onChanged('');
              },
              icon: const Icon(Icons.close_rounded),
            ),
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(vertical: 17),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: Color(0xFFD8E4DE)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: Color(0xFFD8E4DE)),
      ),
    ),
  );
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onSelected,
    this.icon,
  });

  final String label;
  final IconData? icon;
  final bool selected;
  final VoidCallback onSelected;

  @override
  Widget build(BuildContext context) => ChoiceChip(
    label: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[Icon(icon, size: 16), const SizedBox(width: 6)],
        Text(label),
      ],
    ),
    selected: selected,
    onSelected: (_) => onSelected(),
    selectedColor: const Color(0xFFBDF2D8),
    backgroundColor: Colors.white,
    side: BorderSide(
      color: selected ? Colors.transparent : const Color(0xFFD8E4DE),
    ),
    labelStyle: TextStyle(
      color: selected ? const Color(0xFF004E3D) : const Color(0xFF435B54),
      fontWeight: FontWeight.w700,
    ),
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
  );
}

class _LineCard extends StatelessWidget {
  const _LineCard({
    required this.line,
    required this.vehicles,
    required this.isSelected,
    required this.isFavorite,
    required this.favoritesReady,
    required this.distance,
    required this.onFavorite,
    required this.onTap,
  });

  final String line;
  final List<BusPosition> vehicles;
  final bool isSelected;
  final bool isFavorite;
  final bool favoritesReady;
  final double? distance;
  final VoidCallback onFavorite;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final destination = vehicles
        .map((vehicle) => vehicle.destination)
        .firstWhere(
          (value) => value != null && value.isNotEmpty,
          orElse: () => null,
        );
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: isSelected
                  ? const Color(0xFF86DDB8)
                  : const Color(0xFFDDE7E2),
              width: isSelected ? 1.5 : 1,
            ),
          ),
          child: Row(
            children: [
              Container(
                constraints: const BoxConstraints(minWidth: 48),
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 9),
                decoration: BoxDecoration(
                  color: const Color(0xFFD7F3E5),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  line,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Color(0xFF075440),
                    fontWeight: FontWeight.w900,
                    fontSize: 16,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Linha $line',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      vehicles.isEmpty
                          ? 'Sem veículos disponíveis no momento'
                          : '${vehicles.length} ônibus em operação${distance == null ? '' : ' • a ${_distanceLabel(distance!)}'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xFF526A63),
                        fontSize: 12,
                      ),
                    ),
                    if (destination != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        destination,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xFF526A63),
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              IconButton(
                tooltip: isFavorite
                    ? 'Remover dos favoritos'
                    : 'Adicionar aos favoritos',
                onPressed: favoritesReady ? onFavorite : null,
                icon: Icon(
                  isFavorite ? Icons.star_rounded : Icons.star_outline_rounded,
                  color: isFavorite
                      ? const Color(0xFFE5A826)
                      : const Color(0xFF58736A),
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: Color(0xFF315D51)),
            ],
          ),
        ),
      ),
    );
  }
}

class _LocationPrompt extends StatelessWidget {
  const _LocationPrompt({required this.locating, required this.onPressed});

  final bool locating;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: const Color(0xFFE5F5EC),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Row(
      children: [
        const Icon(Icons.location_searching_rounded, color: Color(0xFF00795E)),
        const SizedBox(width: 10),
        const Expanded(
          child: Text('Use sua localização para ordenar as linhas próximas.'),
        ),
        TextButton(
          onPressed: locating ? null : onPressed,
          child: locating
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Usar'),
        ),
      ],
    ),
  );
}

class _EmptyLines extends StatelessWidget {
  const _EmptyLines({required this.filter});

  final LineFilter filter;

  @override
  Widget build(BuildContext context) {
    final message = switch (filter) {
      LineFilter.favorites => 'Você ainda não marcou linhas favoritas.',
      LineFilter.nearby => 'Nenhuma linha disponível para ordenar no momento.',
      LineFilter.all => 'Nenhuma linha encontrada.',
    };
    return Center(
      child: Text(
        message,
        textAlign: TextAlign.center,
        style: const TextStyle(color: Color(0xFF526A63)),
      ),
    );
  }
}

String _distanceLabel(double meters) => meters < 1000
    ? '${meters.round()} m'
    : '${(meters / 1000).toStringAsFixed(1)} km';
