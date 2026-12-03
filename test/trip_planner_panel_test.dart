import 'package:eob/features/live_tracking/domain/bus_stop.dart';
import 'package:eob/features/live_tracking/domain/destination.dart';
import 'package:eob/features/live_tracking/domain/itinerary.dart';
import 'package:eob/features/live_tracking/domain/trip_advice.dart';
import 'package:eob/features/live_tracking/domain/trip_recommendation.dart';
import 'package:eob/features/live_tracking/presentation/widgets/live_map_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

void main() {
  testWidgets('allows choosing every geocoded destination from a full-size picker',
      (tester) async {
    const first = Destination(
      label: 'BH Shopping, Belvedere, Belo Horizonte',
      location: LatLng(-19.9768, -43.9456),
    );
    const second = Destination(
      label: 'BH-Shopping (nr. 9250), Belvedere, Belo Horizonte',
      location: LatLng(-19.9765, -43.9453),
    );
    Destination? selected;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TripPlannerPanel(
            isSearching: false,
            destination: first,
            destinationMatches: const [first, second],
            recommendation: null,
            errorMessage: null,
            onSearch: (_) {},
            onDestinationSelected: (destination) => selected = destination,
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('destination-picker')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('BH-Shopping (nr. 9250)'));
    await tester.pumpAndSettle();

    expect(selected, same(second));
  });

  group('Gemini advice', () {
    const advice = TripAdvice(
      bestLine: 'A',
      reason: 'Menos caminhada e 3 ônibus rodando agora.',
      alternatives: [LineNote(line: 'B', note: 'Deixa você a 900 m do destino.')],
    );

    Future<void> pumpPanel(
      WidgetTester tester, {
      TripAdvice? advice,
      bool isAdvising = false,
    }) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TripPlannerPanel(
            isSearching: false,
            destination: _destination,
            destinationMatches: const [_destination],
            recommendation: _recommendation('A'),
            errorMessage: null,
            advice: advice,
            isAdvising: isAdvising,
            onSearch: (_) {},
            onDestinationSelected: (_) {},
          ),
        ),
      ),
    );

    testWidgets("shows Gemini's reason under the best option", (tester) async {
      await pumpPanel(tester, advice: advice);

      expect(find.text('Menos caminhada e 3 ônibus rodando agora.'), findsOneWidget);
      expect(find.text('O ponto marcado está no sentido do destino.'), findsNothing);
    });

    testWidgets('lists alternative lines when expanded', (tester) async {
      await pumpPanel(tester, advice: advice);

      expect(find.textContaining('Deixa você a 900 m'), findsNothing);
      await tester.tap(find.text('Outras linhas'));
      await tester.pumpAndSettle();

      expect(find.text('Linha B — Deixa você a 900 m do destino.'), findsOneWidget);
    });

    testWidgets('shows the analysing message while advising', (tester) async {
      await pumpPanel(tester, isAdvising: true);

      expect(find.text('Analisando as linhas…'), findsOneWidget);
    });

    testWidgets('looks like today without advice', (tester) async {
      await pumpPanel(tester);

      expect(find.text('O ponto marcado está no sentido do destino.'), findsOneWidget);
      expect(find.text('Outras linhas'), findsNothing);
      expect(find.text('Analisando as linhas…'), findsNothing);
    });
  });
}

const _destination = Destination(label: 'BH Shopping', location: LatLng(0, 0));

TripRecommendation _recommendation(String line) {
  final stop = BusStop(location: const LatLng(0, 0), lines: {line});
  return TripRecommendation(
    line: line,
    itinerary: Itinerary(
      id: 1,
      line: line,
      subline: null,
      path: null,
      declaredLengthMeters: null,
      points: const [LatLng(0, 0), LatLng(0.01, 0)],
    ),
    destination: _destination,
    boardingStop: NearbyBusStop(stop: stop, distanceMeters: 220),
    alightingStop: NearbyBusStop(stop: stop, distanceMeters: 150),
    walkToBoardingMeters: 220,
    walkFromAlightingMeters: 150,
    rideMeters: 4300,
  );
}
