import 'dart:async';

import 'package:eob/features/live_tracking/application/trip_planner_controller.dart';
import 'package:eob/features/live_tracking/data/bus_stop_repository.dart';
import 'package:eob/features/live_tracking/data/destination_search_repository.dart';
import 'package:eob/features/live_tracking/data/gemini_client.dart';
import 'package:eob/features/live_tracking/data/itinerary_repository.dart';
import 'package:eob/features/live_tracking/data/place_interpreter.dart';
import 'package:eob/features/live_tracking/domain/bus_stop.dart';
import 'package:eob/features/live_tracking/domain/destination.dart';
import 'package:eob/features/live_tracking/domain/itinerary.dart';
import 'package:eob/features/live_tracking/domain/place_suggestion.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

/// One straight route north along longitude 0, with stops served by [lines].
TripPlannerController _planner({
  required _FakeGeocoder geocoder,
  PlaceInterpreter placeInterpreter = const NoOpPlaceInterpreter(),
  List<String> lines = const ['100'],
}) {
  final controller = TripPlannerController(
    destinationRepository: geocoder,
    stopRepository: _FakeStops([
      BusStop(location: const LatLng(0.008, 0), lines: lines.toSet()),
      BusStop(location: const LatLng(0.020, 0), lines: lines.toSet()),
      BusStop(location: const LatLng(0.030, 0), lines: lines.toSet()),
    ]),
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
  );
  addTearDown(controller.dispose);
  return controller;
}

Destination _at(String label, double latitude) =>
    Destination(label: label, location: LatLng(latitude, 0));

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
