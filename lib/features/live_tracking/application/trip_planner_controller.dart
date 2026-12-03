import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

import '../data/bus_stop_repository.dart';
import '../data/destination_search_repository.dart';
import '../data/itinerary_repository.dart';
import '../data/place_interpreter.dart';
import '../data/trip_advisor.dart';
import '../domain/bus_stop.dart';
import '../domain/destination.dart';
import '../domain/itinerary.dart';
import '../domain/place_suggestion.dart';
import '../domain/route_projection.dart';
import '../domain/trip_advice.dart';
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
    PlaceInterpreter placeInterpreter = const NoOpPlaceInterpreter(),
    TripAdvisor tripAdvisor = const NoOpTripAdvisor(),
  }) : _destinationRepository = destinationRepository,
       _stopRepository = stopRepository,
       _itineraryRepository = itineraryRepository,
       _placeInterpreter = placeInterpreter,
       _tripAdvisor = tripAdvisor;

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

  /// Geocoded matches closer than this to an earlier match are the same place.
  static const _duplicateMatchMeters = 100.0;

  final DestinationSearchRepository _destinationRepository;
  final BusStopRepository _stopRepository;
  final ItineraryRepository _itineraryRepository;
  final PlaceInterpreter _placeInterpreter;
  final TripAdvisor _tripAdvisor;
  int _searchToken = 0;
  int _adviceToken = 0;
  TripAdvice? _advice;
  bool _isAdvising = false;
  bool _adviceReordered = false;
  Map<String, int> _activeBuses = const {};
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
  TripAdvice? get advice => _advice;
  bool get isAdvising => _isAdvising;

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
    final token = ++_searchToken;
    _isSearching = true;
    _errorMessage = null;
    notifyListeners();
    try {
      final matches = await _findDestinations(query, token);
      if (token != _searchToken) return;
      _destinationMatches = matches;
      if (_destinationMatches.isEmpty) {
        _destination = null;
        _recommendations = const [];
        _errorMessage = 'Não encontramos esse endereço em Belo Horizonte.';
      } else {
        _selectDestination(_destinationMatches.first, notify: false);
      }
    } catch (_) {
      if (token != _searchToken) return;
      _errorMessage = 'Não foi possível localizar esse endereço agora.';
    } finally {
      if (token == _searchToken) {
        _isSearching = false;
        notifyListeners();
      }
    }
  }

  /// Geocodes the places the interpreter suggests for [query], or [query]
  /// itself when the interpreter fails or none of its places is found.
  Future<List<Destination>> _findDestinations(String query, int token) async {
    List<PlaceSuggestion> suggestions;
    try {
      suggestions = await _placeInterpreter.interpret(query);
    } catch (_) {
      suggestions = const [];
    }
    if (token != _searchToken) return const [];

    final matches = <Destination>[];
    for (final suggestion in suggestions) {
      final List<Destination> hits;
      try {
        hits = await _destinationRepository.search(suggestion.address);
      } catch (_) {
        continue;
      }
      if (token != _searchToken) return const [];
      if (hits.isEmpty) continue;
      final hit = hits.first;
      final isDuplicate = matches.any(
        (match) =>
            _distance.as(LengthUnit.Meter, match.location, hit.location) <
            _duplicateMatchMeters,
      );
      if (isDuplicate) continue;
      matches.add(
        Destination(label: '${suggestion.name}, ${hit.label}', location: hit.location),
      );
    }
    if (matches.isNotEmpty) return matches;
    return _destinationRepository.search(query);
  }

  /// The rider's own choice wins over any search still in progress.
  void selectDestination(Destination destination) {
    _searchToken++;
    _isSearching = false;
    _selectDestination(destination);
  }

  void _selectDestination(Destination destination, {bool notify = true}) {
    _destination = destination;
    _errorMessage = null;
    _advice = null;
    _recalculate();
    _requestAdvice();
    if (notify) notifyListeners();
  }

  /// Whether advice has moved a different line to the front since the last
  /// call. Location updates never set this.
  bool takeAdviceReorder() {
    final reordered = _adviceReordered;
    _adviceReordered = false;
    return reordered;
  }

  /// Bus counts per line, used as context for the next advice request.
  void updateActiveBuses(Map<String, int> activeBuses) {
    _activeBuses = Map.unmodifiable(activeBuses);
  }

  /// Asks the advisor which of the current recommendations is best. Late
  /// answers for a destination the rider has since left are dropped.
  void _requestAdvice() {
    final token = ++_adviceToken;
    final destination = _destination;
    if (destination == null || _recommendations.isEmpty) {
      _isAdvising = false;
      return;
    }
    _isAdvising = true;
    unawaited(() async {
      TripAdvice? advice;
      try {
        advice = await _tripAdvisor.advise(
          destinationName: destination.label,
          candidates: _recommendations,
          activeBuses: _activeBuses,
        );
      } catch (_) {
        advice = null;
      }
      if (token != _adviceToken) return;
      _isAdvising = false;
      _advice = advice == null ? null : _withCandidateAlternatives(advice);
      _adviceReordered = _applyAdvice();
      notifyListeners();
    }());
  }

  /// Keeps only the notes about other lines the planner actually found, so
  /// the rider never sees a line outside the app's data.
  TripAdvice _withCandidateAlternatives(TripAdvice advice) {
    final best = _lineKey(advice.bestLine);
    final candidates = {for (final trip in _recommendations) _lineKey(trip.line)};
    final seen = <String>{};
    return TripAdvice(
      bestLine: advice.bestLine,
      reason: advice.reason,
      alternatives: [
        for (final note in advice.alternatives)
          if (_lineKey(note.line) != best &&
              candidates.contains(_lineKey(note.line)) &&
              seen.add(_lineKey(note.line)))
            note,
      ],
    );
  }

  /// Moves the advised line to the front of the recommendations, or drops
  /// the advice when it names a line the planner did not find. Returns
  /// whether the front line changed.
  bool _applyAdvice() {
    final advice = _advice;
    if (advice == null) return false;
    final advised = _lineKey(advice.bestLine);
    final index = _recommendations.indexWhere(
      (trip) => _lineKey(trip.line) == advised,
    );
    if (index == -1) {
      _advice = null;
      return false;
    }
    if (index == 0) return false;
    _recommendations = [
      _recommendations[index],
      for (final (i, trip) in _recommendations.indexed)
        if (i != index) trip,
    ];
    return true;
  }

  static String _lineKey(String line) => line.trim().toUpperCase();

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
    _applyAdvice();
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
    // Requests still in flight must not notify a disposed controller.
    _searchToken++;
    _adviceToken++;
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
