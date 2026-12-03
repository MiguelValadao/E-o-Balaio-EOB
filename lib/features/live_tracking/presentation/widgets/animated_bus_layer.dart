import 'package:flutter/widgets.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../domain/bus_position.dart';
import 'live_map_widgets.dart';

/// Animates map markers only; tracking and arrival calculations keep using
/// the latest coordinates from the feed.
class AnimatedBusLayer extends StatefulWidget {
  const AnimatedBusLayer({super.key, required this.vehicles});

  final List<BusPosition> vehicles;

  @override
  State<AnimatedBusLayer> createState() => _AnimatedBusLayerState();
}

class _AnimatedBusLayerState extends State<AnimatedBusLayer>
    with SingleTickerProviderStateMixin {
  static const _duration = Duration(seconds: 2);
  // Large feed jumps should not be presented as a bus driving across the map.
  static const _maxAnimatedDistanceMeters = 2000.0;
  late final AnimationController _animation;
  late List<_BusTransition> _transitions;
  bool _animationsDisabled = false;

  @override
  void initState() {
    super.initState();
    _animation = AnimationController(
      vsync: this,
      duration: _duration,
      value: 1,
    );
    _transitions = widget.vehicles.map(_BusTransition.stationary).toList();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _animationsDisabled = MediaQuery.disableAnimationsOf(context);
    if (_animationsDisabled) _animation.value = 1;
  }

  @override
  void didUpdateWidget(covariant AnimatedBusLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_samePositions(oldWidget.vehicles, widget.vehicles)) {
      // Keep metadata current without restarting an in-flight animation.
      for (var i = 0; i < _transitions.length; i++) {
        _transitions[i] = _transitions[i].withTarget(widget.vehicles[i]);
      }
      return;
    }

    final oldCounts = _identityCounts(_transitions.map((item) => item.target));
    final newCounts = _identityCounts(widget.vehicles);
    final previous = <String, _BusTransition>{};
    for (final transition in _transitions) {
      final id = transition.target.id;
      if (id != null && oldCounts[id] == 1) previous[id] = transition;
    }
    final progress = _animation.value;
    _transitions = widget.vehicles.map((vehicle) {
      final id = vehicle.id;
      final old = id != null && newCounts[id] == 1 ? previous[id] : null;
      if (old == null || old.target.line != vehicle.line) {
        return _BusTransition.stationary(vehicle);
      }
      final from = old.positionAt(progress);
      if (const Distance().as(LengthUnit.Meter, from, vehicle.location) >
          _maxAnimatedDistanceMeters) {
        return _BusTransition.stationary(vehicle);
      }
      return _BusTransition(from: from, target: vehicle);
    }).toList();

    if (_animationsDisabled) {
      _animation.value = 1;
    } else {
      _animation.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _animation,
    builder: (context, _) => MarkerLayer(
      markers: [
        for (final transition in _transitions)
          Marker(
            point: transition.positionAt(_animation.value),
            width: 48,
            height: 48,
            child: BusMarker(vehicle: transition.target),
          ),
      ],
    ),
  );
}

class _BusTransition {
  const _BusTransition({required this.from, required this.target});

  _BusTransition.stationary(BusPosition vehicle)
    : this(from: vehicle.location, target: vehicle);

  final LatLng from;
  final BusPosition target;

  _BusTransition withTarget(BusPosition vehicle) =>
      _BusTransition(from: from, target: vehicle);

  LatLng positionAt(double progress) => LatLng(
    from.latitude + (target.location.latitude - from.latitude) * progress,
    from.longitude + (target.location.longitude - from.longitude) * progress,
  );
}

Map<String, int> _identityCounts(Iterable<BusPosition> vehicles) {
  final counts = <String, int>{};
  for (final vehicle in vehicles) {
    final id = vehicle.id;
    if (id != null && id.isNotEmpty) counts[id] = (counts[id] ?? 0) + 1;
  }
  return counts;
}

bool _samePositions(List<BusPosition> first, List<BusPosition> second) {
  if (first.length != second.length) return false;
  for (var i = 0; i < first.length; i++) {
    if (first[i].id != second[i].id ||
        first[i].line != second[i].line ||
        first[i].location != second[i].location) {
      return false;
    }
  }
  return true;
}
