import 'dart:async';

import 'package:flutter/material.dart';

import '../application/bus_stop_controller.dart';
import '../application/favorites_controller.dart';
import '../application/live_tracking_controller.dart';
import '../application/user_location_controller.dart';
import '../data/bus_stop_repository.dart';
import '../data/eob_repository.dart';
import '../data/favorites_repository.dart';
import 'lines_page.dart';
import 'live_map_page.dart';

class AppHomePage extends StatefulWidget {
  const AppHomePage({super.key});

  @override
  State<AppHomePage> createState() => _AppHomePageState();
}

class _AppHomePageState extends State<AppHomePage> {
  final _mapKey = GlobalKey<LiveMapPageState>();
  late final LiveTrackingController _tracking;
  late final UserLocationController _userLocation;
  late final BusStopController _stops;
  final _favorites = FavoritesController(
    repository: SqliteFavoritesRepository(),
  );
  var _selectedIndex = 0;

  @override
  void initState() {
    super.initState();
    _tracking = LiveTrackingController(repository: EOBRepository());
    _userLocation = UserLocationController();
    _stops = BusStopController(repository: const AssetBusStopRepository());
    _tracking.addListener(_syncSelectedLine);
    _userLocation.addListener(_syncUserLocation);
    _tracking.start();
    unawaited(_stops.load());
    unawaited(_favorites.load());
  }

  @override
  void dispose() {
    _tracking
      ..removeListener(_syncSelectedLine)
      ..dispose();
    _userLocation.removeListener(_syncUserLocation);
    _stops.dispose();
    _favorites.dispose();
    super.dispose();
  }

  void _syncSelectedLine() => _stops.updateSelectedLine(_tracking.selectedLine);

  void _syncUserLocation() => _stops.updateUserLocation(_userLocation.location);

  void _openLineOnMap(String line) {
    _tracking.selectLine(line, allowUnavailable: true);
    setState(() => _selectedIndex = 0);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _mapKey.currentState?.focusSelectedLine(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      LiveMapPage(
        key: _mapKey,
        tracking: _tracking,
        userLocation: _userLocation,
        stops: _stops,
      ),
      LinesPage(
        tracking: _tracking,
        userLocation: _userLocation,
        favorites: _favorites,
        onLineSelected: _openLineOnMap,
      ),
      _FavoritesPage(
        tracking: _tracking,
        favorites: _favorites,
        onLineSelected: _openLineOnMap,
      ),
      const _MorePage(),
    ];
    return Scaffold(
      body: IndexedStack(index: _selectedIndex, children: pages),
      bottomNavigationBar: _BottomNavigation(
        selectedIndex: _selectedIndex,
        onChanged: (index) => setState(() => _selectedIndex = index),
      ),
    );
  }
}

class _BottomNavigation extends StatelessWidget {
  const _BottomNavigation({
    required this.selectedIndex,
    required this.onChanged,
  });

  final int selectedIndex;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final animationsDisabled = MediaQuery.of(context).disableAnimations;
    return SafeArea(
      top: false,
      child: Container(
        height: 76,
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        decoration: const BoxDecoration(
          color: Colors.white,
          boxShadow: [
            BoxShadow(
              color: Color(0x18061F17),
              blurRadius: 16,
              offset: Offset(0, -4),
            ),
          ],
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final destinationWidth = constraints.maxWidth / 4;
            return Stack(
              children: [
                // One indicator, instead of four independently animated
                // backgrounds, makes the selected square travel between tabs.
                AnimatedPositioned(
                  duration: animationsDisabled
                      ? Duration.zero
                      : const Duration(milliseconds: 280),
                  curve: Curves.easeOutCubic,
                  left: (destinationWidth * selectedIndex) + 3,
                  top: 0,
                  width: destinationWidth - 6,
                  height: constraints.maxHeight,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: const Color(0xFF00795E),
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                ),
                Row(
                  children: [
                    _NavigationDestination(
                      label: 'Mapa',
                      icon: Icons.map_outlined,
                      selectedIcon: Icons.map_rounded,
                      selected: selectedIndex == 0,
                      onTap: () => onChanged(0),
                    ),
                    _NavigationDestination(
                      label: 'Linhas',
                      icon: Icons.directions_bus_outlined,
                      selectedIcon: Icons.directions_bus_rounded,
                      selected: selectedIndex == 1,
                      onTap: () => onChanged(1),
                    ),
                    _NavigationDestination(
                      label: 'Favoritos',
                      icon: Icons.star_outline_rounded,
                      selectedIcon: Icons.star_rounded,
                      selected: selectedIndex == 2,
                      onTap: () => onChanged(2),
                    ),
                    _NavigationDestination(
                      label: 'Mais',
                      icon: Icons.more_horiz_rounded,
                      selectedIcon: Icons.more_horiz_rounded,
                      selected: selectedIndex == 3,
                      onTap: () => onChanged(3),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _NavigationDestination extends StatelessWidget {
  const _NavigationDestination({
    required this.label,
    required this.icon,
    required this.selectedIcon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Semantics(
        selected: selected,
        button: true,
        label: label,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 5),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  selected ? selectedIcon : icon,
                  color: selected ? Colors.white : const Color(0xFF355A50),
                  size: 22,
                ),
                const SizedBox(height: 2),
                Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: selected ? Colors.white : const Color(0xFF355A50),
                    fontSize: 11,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FavoritesPage extends StatelessWidget {
  const _FavoritesPage({
    required this.tracking,
    required this.favorites,
    required this.onLineSelected,
  });

  final LiveTrackingController tracking;
  final FavoritesController favorites;
  final ValueChanged<String> onLineSelected;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([tracking, favorites]),
    builder: (context, _) {
      final lines = favorites.lines.toList()..sort();
      return Scaffold(
        backgroundColor: const Color(0xFFF5F8F6),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Favoritos',
                  style: TextStyle(
                    color: Color(0xFF083F34),
                    fontSize: 31,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.8,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Suas linhas salvas neste dispositivo.',
                  style: TextStyle(color: Color(0xFF4E6861)),
                ),
                if (favorites.isReady && favorites.errorMessage != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      favorites.errorMessage!,
                      style: const TextStyle(color: Color(0xFFAF3A35)),
                    ),
                  ),
                const SizedBox(height: 24),
                Expanded(
                  child: favorites.isLoading
                      ? const Center(child: CircularProgressIndicator())
                      : !favorites.isReady
                      ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                favorites.errorMessage ??
                                    'Favoritos indisponíveis.',
                              ),
                              TextButton(
                                onPressed: favorites.load,
                                child: const Text('Tentar novamente'),
                              ),
                            ],
                          ),
                        )
                      : lines.isEmpty
                      ? const Center(
                          child: Text(
                            'Marque uma linha com a estrela para vê-la aqui.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Color(0xFF526A63)),
                          ),
                        )
                      : ListView.separated(
                          itemCount: lines.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 10),
                          itemBuilder: (context, index) => ListTile(
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                              side: const BorderSide(color: Color(0xFFDDE7E2)),
                            ),
                            tileColor: Colors.white,
                            leading: const Icon(
                              Icons.directions_bus_rounded,
                              color: Color(0xFF00795E),
                            ),
                            title: Text(
                              'Linha ${lines[index]}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            subtitle: Text(
                              tracking.lines.contains(lines[index])
                                  ? '${tracking.vehicles.where((vehicle) => vehicle.line == lines[index]).length} ônibus em operação'
                                  : 'Sem veículos disponíveis no momento',
                            ),
                            trailing: IconButton(
                              tooltip: 'Remover dos favoritos',
                              icon: const Icon(
                                Icons.star_rounded,
                                color: Color(0xFFE5A826),
                              ),
                              onPressed: () => favorites.toggle(lines[index]),
                            ),
                            onTap: () => onLineSelected(lines[index]),
                          ),
                        ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class _MorePage extends StatelessWidget {
  const _MorePage();

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFFF5F8F6),
    body: const SafeArea(
      child: Padding(
        padding: EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Mais',
              style: TextStyle(
                color: Color(0xFF083F34),
                fontSize: 31,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.8,
              ),
            ),
            SizedBox(height: 8),
            Text('Mais recursos do E o Balaio? aparecerão aqui.'),
          ],
        ),
      ),
    ),
  );
}
