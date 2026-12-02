import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

import '../data/bus_stop_repository.dart';
import '../data/destination_search_repository.dart';
import '../data/itinerary_repository.dart';
import '../domain/bus_stop.dart';
import '../domain/destination.dart';
import '../domain/itinerary.dart';
import '../domain/route_projection.dart';
import '../domain/trip_recommendation.dart';

/// Finds direct trips from the user's position to an entered destination.
///
/// Avenues usually have one stop on each curb, facing each other. Each stop is
/// assigned to the pass of an itinerary that has it on its right-hand curb, so
/// the suggested boarding stop is the one served in the direction of the
/// destination, not merely the closest one. A trip is valid only when the
/// alighting stop comes after the boarding stop along that itinerary.
class TripPlannerController extends ChangeNotifier {
  TripPlannerController({
    required DestinationSearchRepository destinationRepository,
    required BusStopRepository stopRepository,
    required ItineraryRepository itineraryRepository,
  }) : _destinationRepository = destinationRepository,
       _stopRepository = stopRepository,
       _itineraryRepository = itineraryRepository;

  static const _maximumDestinationRouteOffsetMeters = 900.0;
  static const _maximumStopRouteOffsetMeters = 250.0;
  static const _maximumWalkToBoardingMeters = 1800.0;
  static const _maximumWalkFromAlightingMeters = 1200.0;

  /// How far a curbside stop may sit from the route's centerline and still be
  /// matched to the pass that has it on its right.
  static const _curbMatchMeters = 40.0;

  /// How far the rider may stand past a boarding stop, in its direction of
  /// travel, before that stop counts as walking backwards.
  static const _maximumBacktrackMeters = 350.0;

  final DestinationSearchRepository _destinationRepository;
  final BusStopRepository _stopRepository;
  final ItineraryRepository _itineraryRepository;
  final Distance _distance = const Distance();

  List<BusStop> _stops = const [];
  Map<String, List<BusStop>> _stopsByLine = const {};
  List<Itinerary> _itineraries = const [];
  Map<String, List<Itinerary>> _itinerariesByLine = const {};
  final Map<Itinerary, Map<BusStop, RouteProjection?>> _curbProjections =
      Map.identity();
  LatLng? _origin;
  Destination? _destination;
  List<Destination> _destinationMatches = const [];
  List<TripRecommendation> _recommendations = const [];
  bool _isSearching = false;
  String? _errorMessage;

  List<Destination> get destinationMatches => List.unmodifiable(_destinationMatches);
  List<TripRecommendation> get recommendations => List.unmodifiable(_recommendations);
  Destination? get destination => _destination;
  TripRecommendation? get bestRecommendation =>
      _recommendations.isEmpty ? null : _recommendations.first;
  String? get errorMessage => _errorMessage;
  bool get isSearching => _isSearching;

  Future<void> load() async {
    try {
      final data = await Future.wait([
        _stopRepository.fetchStops(),
        _itineraryRepository.fetchItineraries(),
      ]);
      _stops = data[0] as List<BusStop>;
      _itineraries = data[1] as List<Itinerary>;
      _indexStopsByLine();
      _indexItinerariesByLine();
      _curbProjections.clear();
      _errorMessage = null;
      _recalculate();
    } catch (_) {
      _errorMessage = 'Não foi possível carregar os dados para planejar a viagem.';
    } finally {
      notifyListeners();
    }
  }

  void updateOrigin(LatLng? origin) {
    if (_origin == origin) return;
    _origin = origin;
    _recalculate();
    notifyListeners();
  }

  Future<void> search(String query) async {
    if (_origin == null) {
      _errorMessage = 'Use sua localização antes de buscar um destino.';
      notifyListeners();
      return;
    }
    _isSearching = true;
    _errorMessage = null;
    notifyListeners();
    try {
      _destinationMatches = await _destinationRepository.search(query);
      if (_destinationMatches.isEmpty) {
        _destination = null;
        _recommendations = const [];
        _errorMessage = 'Não encontramos esse endereço em Belo Horizonte.';
      } else {
        _selectDestination(_destinationMatches.first, notify: false);
      }
    } on DestinationSearchException {
      _errorMessage = 'Não foi possível localizar esse endereço agora.';
    } catch (_) {
      _errorMessage = 'Não foi possível localizar esse endereço agora.';
    } finally {
      _isSearching = false;
      notifyListeners();
    }
  }

  void selectDestination(Destination destination) => _selectDestination(destination);

  void _selectDestination(Destination destination, {bool notify = true}) {
    _destination = destination;
    _errorMessage = null;
    _recalculate();
    if (notify) notifyListeners();
  }

  void _recalculate() {
    final origin = _origin;
    final destination = _destination;
    if (origin == null || destination == null || _stops.isEmpty || _itineraries.isEmpty) {
      _recommendations = const [];
      return;
    }
    final candidatesByLine = <String, TripRecommendation>{};
    for (final itinerary in _itineraries) {
      final destinationProjection = RouteProjector.project(
        destination.location,
        itinerary.points,
      );
      if (destinationProjection == null ||
          destinationProjection.distanceFromRouteMeters > _maximumDestinationRouteOffsetMeters) {
        continue;
      }
      final stopsForDirection =
          (_stopsByLine[itinerary.line] ?? const <BusStop>[])
          .map((stop) => _stopOnItinerary(stop, itinerary))
          .whereType<_ProjectedStop>()
          .where((stop) => stop.routeOffsetMeters <= _maximumStopRouteOffsetMeters)
          .toList(growable: false);
      final recommendation = _bestTripOn(
        itinerary,
        stopsForDirection,
        origin,
        destination,
      );
      if (recommendation == null) continue;
      final existing = candidatesByLine[itinerary.line];
      if (existing == null || _score(recommendation) < _score(existing)) {
        candidatesByLine[itinerary.line] = recommendation;
      }
    }
    _recommendations = candidatesByLine.values.toList()
      ..sort((first, second) => _score(first).compareTo(_score(second)));
    if (_recommendations.isEmpty) {
      _errorMessage =
          'Nenhuma linha direta atende esse destino a partir da sua localização.';
    } else {
      _errorMessage = null;
    }
  }

  double _score(TripRecommendation item) =>
      item.walkToBoardingMeters + item.walkFromAlightingMeters + item.rideMeters * .08;

  void _indexStopsByLine() {
    final index = <String, List<BusStop>>{};
    for (final stop in _stops) {
      for (final line in stop.lines) {
        (index[line] ??= []).add(stop);
      }
    }
    _stopsByLine = Map.unmodifiable({
      for (final entry in index.entries) entry.key: List<BusStop>.unmodifiable(entry.value),
    });
  }

  void _indexItinerariesByLine() {
    final index = <String, List<Itinerary>>{};
    for (final itinerary in _itineraries) {
      (index[itinerary.line] ??= []).add(itinerary);
    }
    _itinerariesByLine = Map.unmodifiable({
      for (final entry in index.entries)
        entry.key: List<Itinerary>.unmodifiable(entry.value),
    });
  }

  /// Places [stop] on [itinerary] in the direction it serves.
  ///
  /// A stop on the right of one of the itinerary's passes belongs to that
  /// pass. A stop that another itinerary of the same line has on its right
  /// belongs to that other direction and is left out. Stops no direction has
  /// on its right, such as median stations, fall back to the closest pass.
  _ProjectedStop? _stopOnItinerary(BusStop stop, Itinerary itinerary) {
    final curb = _curbProjection(stop, itinerary);
    if (curb != null) return _ProjectedStop.from(stop, curb);

    final servedByAnotherDirection = (_itinerariesByLine[itinerary.line] ?? const [])
        .any((other) => !identical(other, itinerary) && _curbProjection(stop, other) != null);
    if (servedByAnotherDirection) return null;

    final projection = RouteProjector.project(stop.location, itinerary.points);
    return projection == null ? null : _ProjectedStop.from(stop, projection);
  }

  RouteProjection? _curbProjection(BusStop stop, Itinerary itinerary) {
    final byStop = _curbProjections.putIfAbsent(itinerary, () => Map.identity());
    return byStop.putIfAbsent(
      stop,
      () => RouteProjector.projectOnRightSide(
        stop.location,
        itinerary.points,
        maxOffsetMeters: _curbMatchMeters,
      ),
    );
  }

  /// Signed distance from [stop] to [point] along the route's heading at the
  /// stop: positive when [point] is further along the direction of travel.
  double _metersAheadOfStop(LatLng point, _ProjectedStop stop) {
    const metersPerLatitudeDegree = 111320.0;
    final from = stop.stop.location;
    final metersPerLongitudeDegree =
        metersPerLatitudeDegree * math.cos(from.latitude * math.pi / 180);
    final east = (point.longitude - from.longitude) * metersPerLongitudeDegree;
    final north = (point.latitude - from.latitude) * metersPerLatitudeDegree;
    final heading = stop.bearingDegrees * math.pi / 180;
    return east * math.sin(heading) + north * math.cos(heading);
  }

  /// Picks the boarding and alighting pair with the lowest [_score] among
  /// stops within walking distance, with boarding before alighting.
  TripRecommendation? _bestTripOn(
    Itinerary itinerary,
    List<_ProjectedStop> stops,
    LatLng origin,
    Destination destination,
  ) {
    final boardingOptions = [
      for (final stop in stops)
        (stop: stop, walk: _distance.as(LengthUnit.Meter, origin, stop.stop.location)),
    ]
        .where((option) =>
            option.walk <= _maximumWalkToBoardingMeters &&
            _metersAheadOfStop(origin, option.stop) <= _maximumBacktrackMeters)
        .toList();
    final alightingOptions = [
      for (final stop in stops)
        (
          stop: stop,
          walk: _distance.as(LengthUnit.Meter, destination.location, stop.stop.location),
        ),
    ].where((option) => option.walk <= _maximumWalkFromAlightingMeters).toList();

    TripRecommendation? best;
    for (final boarding in boardingOptions) {
      for (final alighting in alightingOptions) {
        final rideMeters = alighting.stop.distanceAlongRouteMeters -
            boarding.stop.distanceAlongRouteMeters;
        if (rideMeters <= 0) continue;
        final candidate = TripRecommendation(
          line: itinerary.line,
          itinerary: itinerary,
          destination: destination,
          boardingStop: NearbyBusStop(stop: boarding.stop.stop, distanceMeters: boarding.walk),
          alightingStop: NearbyBusStop(stop: alighting.stop.stop, distanceMeters: alighting.walk),
          walkToBoardingMeters: boarding.walk,
          walkFromAlightingMeters: alighting.walk,
          rideMeters: rideMeters,
        );
        if (best == null || _score(candidate) < _score(best)) best = candidate;
      }
    }
    return best;
  }

  @override
  void dispose() {
    if (_destinationRepository is NominatimDestinationSearchRepository) {
      // ignore: unnecessary_cast
      (_destinationRepository as NominatimDestinationSearchRepository).dispose();
    }
    super.dispose();
  }
}
class _ProjectedStop {
  _ProjectedStop.from(this.stop, RouteProjection projection)
    : distanceAlongRouteMeters = projection.distanceAlongRouteMeters,
      routeOffsetMeters = projection.distanceFromRouteMeters,
      bearingDegrees = projection.bearingDegrees;

  final BusStop stop;
  final double distanceAlongRouteMeters;
  final double routeOffsetMeters;
  final double bearingDegrees;
}
