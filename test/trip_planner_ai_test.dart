import 'dart:async';

import 'package:eob/features/live_tracking/application/trip_planner_controller.dart';
import 'package:eob/features/live_tracking/data/bus_stop_repository.dart';
import 'package:eob/features/live_tracking/data/destination_search_repository.dart';
import 'package:eob/features/live_tracking/data/gemini_client.dart';
import 'package:eob/features/live_tracking/data/itinerary_repository.dart';
import 'package:eob/features/live_tracking/data/place_interpreter.dart';
import 'package:eob/features/live_tracking/data/trip_advisor.dart';
import 'package:eob/features/live_tracking/domain/bus_stop.dart';
import 'package:eob/features/live_tracking/domain/destination.dart';
import 'package:eob/features/live_tracking/domain/itinerary.dart';
import 'package:eob/features/live_tracking/domain/place_suggestion.dart';
import 'package:eob/features/live_tracking/domain/trip_advice.dart';
import 'package:eob/features/live_tracking/domain/trip_recommendation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

/// One straight route north along longitude 0, with stops served by [lines].
TripPlannerController _planner({
  required _FakeGeocoder geocoder,
  PlaceInterpreter placeInterpreter = const NoOpPlaceInterpreter(),
  TripAdvisor tripAdvisor = const NoOpTripAdvisor(),
  List<String> lines = const ['100'],
  List<BusStop>? stops,
}) {
  final controller = TripPlannerController(
    destinationRepository: geocoder,
    stopRepository: _FakeStops(
      stops ??
          [
            BusStop(location: const LatLng(0.008, 0), lines: lines.toSet()),
            BusStop(location: const LatLng(0.020, 0), lines: lines.toSet()),
            BusStop(location: const LatLng(0.030, 0), lines: lines.toSet()),
          ],
    ),
    itineraryRepository: _FakeItineraries([
      for (final (index, line) in lines.indexed)
        Itinerary(
          id: index,
          line: line,
          subline: null,
          path: null,
          declaredLengthMeters: null,
          points: const [LatLng(0, 0), LatLng(0.04, 0)],
        ),
    ]),
    placeInterpreter: placeInterpreter,
    tripAdvisor: tripAdvisor,
  );
  addTearDown(controller.dispose);
  return controller;
}

Destination _at(String label, double latitude) =>
    Destination(label: label, location: LatLng(latitude, 0));

/// Lines A and B on the same road. A stops at the destination; B stops 1.1 km
/// short of it, so the local ranking puts A first.
Future<TripPlannerController> _plannedTwoLines(_FakeAdvisor advisor) async {
  final controller = _planner(
    geocoder: _FakeGeocoder({
      'destino': [_at('Destino', 0.030)],
      'longe': [const Destination(label: 'Longe', location: LatLng(1, 1))],
    }),
    tripAdvisor: advisor,
    lines: const ['A', 'B'],
    stops: [
      BusStop(location: const LatLng(0.008, 0), lines: const {'A', 'B'}),
      BusStop(location: const LatLng(0.020, 0), lines: const {'A', 'B'}),
      BusStop(location: const LatLng(0.030, 0), lines: const {'A'}),
    ],
  );
  await controller.load();
  controller.updateOrigin(const LatLng(0.006, 0));
  return controller;
}

TripAdvice _advice(String line) => TripAdvice(
  bestLine: line,
  reason: 'Motivo $line.',
  alternatives: const [LineNote(line: 'A', note: 'Nota A.')],
);

void main() {
  group('search with a place interpreter', () {
    test('geocodes each suggested place and lists them as matches', () async {
      final geocoder = _FakeGeocoder({
        'BR-356, 3049': [_at('Belvedere', 0.030)],
        'Av. do Contorno, 6061': [_at('Savassi', 0.020)],
      });
      final controller = _planner(
        geocoder: geocoder,
        placeInterpreter: _FakeInterpreter((_) async => const [
          PlaceSuggestion(name: 'BH Shopping', address: 'BR-356, 3049'),
          PlaceSuggestion(name: 'Pátio Savassi', address: 'Av. do Contorno, 6061'),
        ]),
      );
      await controller.load();
      controller.updateOrigin(const LatLng(0.006, 0));

      await controller.search('shopping perto da savassi');

      expect(geocoder.queries, ['BR-356, 3049', 'Av. do Contorno, 6061']);
      expect(controller.destinationMatches.map((match) => match.label), [
        'BH Shopping, Belvedere',
        'Pátio Savassi, Savassi',
      ]);
      expect(controller.destination, controller.destinationMatches.first);
      expect(controller.bestRecommendation, isNotNull);
    });

    test('falls back to the raw query when the interpreter throws', () async {
      final geocoder = _FakeGeocoder({
        'Rua da Bahia': [_at('Rua da Bahia, Centro', 0.030)],
      });
      final controller = _planner(
        geocoder: geocoder,
        placeInterpreter: _FakeInterpreter(
          (_) async => throw const GeminiException('offline'),
        ),
      );
      await controller.load();
      controller.updateOrigin(const LatLng(0.006, 0));

      await controller.search('Rua da Bahia');

      expect(geocoder.queries, ['Rua da Bahia']);
      expect(controller.destination!.label, 'Rua da Bahia, Centro');
      expect(controller.errorMessage, isNull);
    });

    test('tries the raw query when no suggestion geocodes', () async {
      final geocoder = _FakeGeocoder({
        'Mercado Central': [_at('Mercado Central, Centro', 0.030)],
      });
      final controller = _planner(
        geocoder: geocoder,
        placeInterpreter: _FakeInterpreter((_) async => const [
          PlaceSuggestion(name: 'Lugar', address: 'Endereço desconhecido'),
        ]),
      );
      await controller.load();
      controller.updateOrigin(const LatLng(0.006, 0));

      await controller.search('Mercado Central');

      expect(geocoder.queries, ['Endereço desconhecido', 'Mercado Central']);
      expect(controller.destination!.label, 'Mercado Central, Centro');
    });

    test('collapses matches within 100 m of each other', () async {
      final geocoder = _FakeGeocoder({
        'a': [_at('Entrada A', 0.030)],
        'b': [_at('Entrada B', 0.0302)],
      });
      final controller = _planner(
        geocoder: geocoder,
        placeInterpreter: _FakeInterpreter((_) async => const [
          PlaceSuggestion(name: 'Shopping', address: 'a'),
          PlaceSuggestion(name: 'Shopping', address: 'b'),
        ]),
      );
      await controller.load();
      controller.updateOrigin(const LatLng(0.006, 0));

      await controller.search('shopping');

      expect(controller.destinationMatches.map((match) => match.label), [
        'Shopping, Entrada A',
      ]);
    });

    test('does not call the interpreter when the origin is unknown', () async {
      var calls = 0;
      final controller = _planner(
        geocoder: _FakeGeocoder(const {}),
        placeInterpreter: _FakeInterpreter((_) async {
          calls++;
          return const [];
        }),
      );
      await controller.load();

      await controller.search('shopping');

      expect(calls, 0);
      expect(controller.errorMessage, 'Use sua localização antes de buscar um destino.');
    });

    test('ignores an older search that finishes after a newer one', () async {
      final slowFirst = Completer<List<PlaceSuggestion>>();
      final geocoder = _FakeGeocoder({
        'antigo': [_at('Antigo', 0.020)],
        'novo': [_at('Novo', 0.030)],
      });
      final controller = _planner(
        geocoder: geocoder,
        placeInterpreter: _FakeInterpreter(
          (query) => query == 'primeira'
              ? slowFirst.future
              : Future.value(const [PlaceSuggestion(name: 'N', address: 'novo')]),
        ),
      );
      await controller.load();
      controller.updateOrigin(const LatLng(0.006, 0));

      final first = controller.search('primeira');
      await controller.search('segunda');
      slowFirst.complete(const [PlaceSuggestion(name: 'A', address: 'antigo')]);
      await first;

      expect(controller.destination!.label, 'N, Novo');
      expect(controller.isSearching, isFalse);
    });
  });

  group('advice', () {
    test('asks for advice after a destination is planned', () async {
      final pending = Completer<TripAdvice?>();
      final advisor = _FakeAdvisor((_) => pending.future);
      final controller = await _plannedTwoLines(advisor);
      controller.updateActiveBuses(const {'A': 2});

      await controller.search('destino');

      expect(controller.isAdvising, isTrue);
      expect(controller.advice, isNull);
      expect(advisor.calls.single.destinationName, 'Destino');
      expect(advisor.calls.single.lines, ['A', 'B']);
      expect(advisor.calls.single.activeBuses, {'A': 2});

      pending.complete(_advice('A'));
      await pumpEventQueue();

      expect(controller.isAdvising, isFalse);
      expect(controller.advice!.reason, 'Motivo A.');
      expect(controller.bestRecommendation!.line, 'A');
    });

    test('moves the advised line to the front', () async {
      final controller = await _plannedTwoLines(
        _FakeAdvisor((_) async => _advice('B')),
      );

      await controller.search('destino');
      await pumpEventQueue();

      expect(controller.recommendations.map((trip) => trip.line), ['B', 'A']);
      expect(controller.bestRecommendation!.line, 'B');
    });

    test('matches the line ignoring case and spacing', () async {
      final controller = await _plannedTwoLines(
        _FakeAdvisor((_) async => _advice(' b ')),
      );

      await controller.search('destino');
      await pumpEventQueue();

      expect(controller.advice, isNotNull);
      expect(controller.bestRecommendation!.line, 'B');
    });

    test('discards advice naming a line that is not a candidate', () async {
      final controller = await _plannedTwoLines(
        _FakeAdvisor((_) async => _advice('Z')),
      );

      await controller.search('destino');
      await pumpEventQueue();

      expect(controller.advice, isNull);
      expect(controller.recommendations.map((trip) => trip.line), ['A', 'B']);
    });

    test('keeps the local ranking when the advisor throws', () async {
      final controller = await _plannedTwoLines(
        _FakeAdvisor((_) async => throw const GeminiException('offline')),
      );

      await controller.search('destino');
      await pumpEventQueue();

      expect(controller.advice, isNull);
      expect(controller.isAdvising, isFalse);
      expect(controller.bestRecommendation!.line, 'A');
    });

    test('ignores advice for a destination the rider already left', () async {
      final firstAdvice = Completer<TripAdvice?>();
      final advisor = _FakeAdvisor(
        (call) => call.destinationName == 'Destino'
            ? firstAdvice.future
            : Future.value(_advice('A')),
      );
      final controller = await _plannedTwoLines(advisor);

      await controller.search('destino');
      controller.selectDestination(_at('Outro', 0.031));
      await pumpEventQueue();
      firstAdvice.complete(_advice('B'));
      await pumpEventQueue();

      expect(controller.advice!.reason, 'Motivo A.');
      expect(controller.bestRecommendation!.line, 'A');
      expect(controller.isAdvising, isFalse);
    });

    test('does not ask for advice when there are no recommendations', () async {
      final advisor = _FakeAdvisor((_) async => _advice('A'));
      final controller = await _plannedTwoLines(advisor);

      await controller.search('longe');
      await pumpEventQueue();

      expect(controller.recommendations, isEmpty);
      expect(advisor.calls, isEmpty);
      expect(controller.isAdvising, isFalse);
    });

    test('does not ask for advice again when only the location moves', () async {
      final advisor = _FakeAdvisor((_) async => _advice('A'));
      final controller = await _plannedTwoLines(advisor);

      await controller.search('destino');
      await pumpEventQueue();
      controller.updateOrigin(const LatLng(0.0065, 0));
      await pumpEventQueue();

      expect(advisor.calls, hasLength(1));
    });

    test('keeps only alternatives that are other candidate lines', () async {
      final controller = await _plannedTwoLines(
        _FakeAdvisor(
          (_) async => const TripAdvice(
            bestLine: 'A',
            reason: 'Motivo.',
            alternatives: [
              LineNote(line: '9250', note: 'Inventada.'),
              LineNote(line: 'a', note: 'A própria melhor.'),
              LineNote(line: ' b ', note: 'Para longe.'),
            ],
          ),
        ),
      );

      await controller.search('destino');
      await pumpEventQueue();

      expect(controller.advice!.alternatives.map((note) => note.note), [
        'Para longe.',
      ]);
    });

    test('reports a reorder caused by advice exactly once', () async {
      final controller = await _plannedTwoLines(
        _FakeAdvisor((_) async => _advice('B')),
      );

      await controller.search('destino');
      expect(controller.takeAdviceReorder(), isFalse);
      await pumpEventQueue();

      expect(controller.takeAdviceReorder(), isTrue);
      expect(controller.takeAdviceReorder(), isFalse);
    });

    test('a location change never reports an advice reorder', () async {
      final controller = await _plannedTwoLines(_FakeAdvisor((_) async => null));

      await controller.search('destino');
      await pumpEventQueue();
      controller.updateOrigin(const LatLng(0.0065, 0));

      expect(controller.takeAdviceReorder(), isFalse);
    });

    test('does not notify after dispose when advice lands late', () async {
      final pending = Completer<TripAdvice?>();
      final controller = TripPlannerController(
        destinationRepository: _FakeGeocoder({
          'destino': [_at('Destino', 0.030)],
        }),
        stopRepository: _FakeStops([
          BusStop(location: const LatLng(0.008, 0), lines: const {'A'}),
          BusStop(location: const LatLng(0.030, 0), lines: const {'A'}),
        ]),
        itineraryRepository: const _FakeItineraries([
          Itinerary(
            id: 1,
            line: 'A',
            subline: null,
            path: null,
            declaredLengthMeters: null,
            points: [LatLng(0, 0), LatLng(0.04, 0)],
          ),
        ]),
        tripAdvisor: _FakeAdvisor((_) => pending.future),
      );
      await controller.load();
      controller.updateOrigin(const LatLng(0.006, 0));
      await controller.search('destino');

      controller.dispose();
      pending.complete(_advice('A'));
      await pumpEventQueue();
    });

    test('picking a destination cancels a search still in progress', () async {
      final slow = Completer<List<PlaceSuggestion>>();
      final controller = _planner(
        geocoder: _FakeGeocoder({
          'novo': [_at('Novo', 0.020)],
        }),
        placeInterpreter: _FakeInterpreter((_) => slow.future),
      );
      await controller.load();
      controller.updateOrigin(const LatLng(0.006, 0));

      final search = controller.search('busca lenta');
      final picked = _at('Escolhido', 0.030);
      controller.selectDestination(picked);
      expect(controller.isSearching, isFalse);
      slow.complete(const [PlaceSuggestion(name: 'N', address: 'novo')]);
      await search;

      expect(controller.destination, same(picked));
      expect(controller.isSearching, isFalse);
    });

    test('keeps the advised line first when the location moves', () async {
      final controller = await _plannedTwoLines(
        _FakeAdvisor((_) async => _advice('B')),
      );

      await controller.search('destino');
      await pumpEventQueue();
      controller.updateOrigin(const LatLng(0.0065, 0));

      expect(controller.advice, isNotNull);
      expect(controller.bestRecommendation!.line, 'B');
    });
  });
}

typedef _AdviceCall = ({
  String destinationName,
  List<String> lines,
  Map<String, int> activeBuses,
});

class _FakeAdvisor implements TripAdvisor {
  _FakeAdvisor(this._advise);

  final Future<TripAdvice?> Function(_AdviceCall call) _advise;
  final calls = <_AdviceCall>[];

  @override
  Future<TripAdvice?> advise({
    required String destinationName,
    required List<TripRecommendation> candidates,
    required Map<String, int> activeBuses,
  }) {
    final call = (
      destinationName: destinationName,
      lines: [for (final trip in candidates) trip.line],
      activeBuses: activeBuses,
    );
    calls.add(call);
    return _advise(call);
  }
}

class _FakeInterpreter implements PlaceInterpreter {
  _FakeInterpreter(this._interpret);

  final Future<List<PlaceSuggestion>> Function(String query) _interpret;

  @override
  Future<List<PlaceSuggestion>> interpret(String query) => _interpret(query);
}

class _FakeGeocoder implements DestinationSearchRepository {
  _FakeGeocoder(this.results);

  final Map<String, List<Destination>> results;
  final queries = <String>[];

  @override
  Future<List<Destination>> search(String query) async {
    queries.add(query);
    return results[query] ?? const [];
  }
}

class _FakeStops implements BusStopRepository {
  const _FakeStops(this.stops);
  final List<BusStop> stops;

  @override
  Future<List<BusStop>> fetchStops() async => stops;
}

class _FakeItineraries implements ItineraryRepository {
  const _FakeItineraries(this.itineraries);
  final List<Itinerary> itineraries;

  @override
  Future<List<Itinerary>> fetchItineraries() async => itineraries;
}
