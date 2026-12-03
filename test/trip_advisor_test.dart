import 'package:eob/features/live_tracking/data/trip_advisor.dart';
import 'package:eob/features/live_tracking/domain/bus_stop.dart';
import 'package:eob/features/live_tracking/domain/destination.dart';
import 'package:eob/features/live_tracking/domain/itinerary.dart';
import 'package:eob/features/live_tracking/domain/trip_recommendation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

import 'support/gemini_fakes.dart';

const _destination = Destination(label: 'BH Shopping', location: LatLng(0, 0));

TripRecommendation _candidate(
  String line, {
  double walkTo = 220,
  double walkFrom = 150,
  double ride = 4300,
}) {
  final stop = BusStop(location: const LatLng(0, 0), lines: {line});
  return TripRecommendation(
    line: line,
    itinerary: Itinerary(
      id: line.hashCode,
      line: line,
      subline: null,
      path: null,
      declaredLengthMeters: null,
      points: const [LatLng(0, 0), LatLng(0.1, 0)],
    ),
    destination: _destination,
    boardingStop: NearbyBusStop(stop: stop, distanceMeters: walkTo),
    alightingStop: NearbyBusStop(stop: stop, distanceMeters: walkFrom),
    walkToBoardingMeters: walkTo,
    walkFromAlightingMeters: walkFrom,
    rideMeters: ride,
  );
}

const _answer = {
  'bestLine': '100',
  'reason': 'Menos caminhada.',
  'alternatives': [
    {'line': '200', 'note': 'Deixa você longe do destino.'},
  ],
};

void main() {
  test("sends each candidate's line, walks, ride and active buses", () async {
    late Map<String, dynamic> body;
    final advisor = GeminiTripAdvisor(
      geminiClientAnswering(_answer, onRequest: (captured) => body = captured),
    );

    await advisor.advise(
      destinationName: 'BH Shopping',
      candidates: [_candidate('100')],
      activeBuses: const {'100': 3},
    );

    final prompt = userPromptOf(body);
    expect(prompt, contains('BH Shopping'));
    expect(prompt, contains('linha 100'));
    expect(prompt, contains('220 m'));
    expect(prompt, contains('150 m'));
    expect(prompt, contains('4.3 km'));
    expect(prompt, contains('3 ônibus rodando agora'));
    expect(systemPromptOf(body), contains('somente'));
  });

  test('reports lines with no bus running as zero', () async {
    late Map<String, dynamic> body;
    final advisor = GeminiTripAdvisor(
      geminiClientAnswering(_answer, onRequest: (captured) => body = captured),
    );

    await advisor.advise(
      destinationName: 'BH Shopping',
      candidates: [_candidate('100')],
      activeBuses: const {},
    );

    expect(userPromptOf(body), contains('0 ônibus rodando agora'));
  });

  test('sends at most five candidates', () async {
    late Map<String, dynamic> body;
    final advisor = GeminiTripAdvisor(
      geminiClientAnswering(_answer, onRequest: (captured) => body = captured),
    );

    await advisor.advise(
      destinationName: 'BH Shopping',
      candidates: [for (var i = 1; i <= 7; i++) _candidate('L$i')],
      activeBuses: const {},
    );

    final prompt = userPromptOf(body);
    expect(prompt, contains('linha L5'));
    expect(prompt, isNot(contains('linha L6')));
    expect(prompt, isNot(contains('linha L7')));
  });

  test('parses best line, reason and alternatives', () async {
    final advisor = GeminiTripAdvisor(geminiClientAnswering(_answer));

    final advice = await advisor.advise(
      destinationName: 'BH Shopping',
      candidates: [_candidate('100'), _candidate('200')],
      activeBuses: const {},
    );

    expect(advice!.bestLine, '100');
    expect(advice.reason, 'Menos caminhada.');
    expect(advice.alternatives.single.line, '200');
    expect(advice.alternatives.single.note, 'Deixa você longe do destino.');
  });

  test('NoOpTripAdvisor returns null', () async {
    final advice = await const NoOpTripAdvisor().advise(
      destinationName: 'x',
      candidates: [_candidate('100')],
      activeBuses: const {},
    );

    expect(advice, isNull);
  });
}
