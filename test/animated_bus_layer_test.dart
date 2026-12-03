import 'package:eob/features/live_tracking/domain/bus_position.dart';
import 'package:eob/features/live_tracking/presentation/widgets/animated_bus_layer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

void main() {
  const start = LatLng(-19.91, -43.93);
  const end = LatLng(-19.92, -43.94);

  Widget map(List<BusPosition> buses, {bool reduceMotion = false}) =>
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: reduceMotion),
          child: FlutterMap(
            options: const MapOptions(initialCenter: start),
            children: [AnimatedBusLayer(vehicles: buses)],
          ),
        ),
      );

  BusPosition bus(LatLng location, {String? id = 'bus-1'}) =>
      BusPosition(id: id, line: '8551', location: location);

  LatLng markerPosition(WidgetTester tester) =>
      tester.widget<MarkerLayer>(find.byType(MarkerLayer)).markers.single.point;

  testWidgets('moves between updates and continues from its visible position', (
    tester,
  ) async {
    await tester.pumpWidget(map([bus(start)]));
    await tester.pumpWidget(map([bus(end)]));
    await tester.pump(const Duration(seconds: 1));
    expect(markerPosition(tester).latitude, closeTo(-19.915, 0.00001));

    const next = LatLng(-19.925, -43.945);
    await tester.pumpWidget(map([bus(next)]));
    expect(markerPosition(tester).latitude, closeTo(-19.915, 0.00001));
    await tester.pump(const Duration(seconds: 2));
    expect(markerPosition(tester), next);
  });

  testWidgets('does not guess identity or animate with reduced motion', (
    tester,
  ) async {
    await tester.pumpWidget(map([bus(start, id: null)]));
    await tester.pumpWidget(map([bus(end, id: null)]));
    expect(markerPosition(tester), end);

    await tester.pumpWidget(map([bus(start)], reduceMotion: true));
    await tester.pumpWidget(map([bus(end)], reduceMotion: true));
    expect(markerPosition(tester), end);
  });

  testWidgets('does not match duplicate bus identifiers', (tester) async {
    await tester.pumpWidget(map([bus(start), bus(start)]));
    await tester.pumpWidget(map([bus(end), bus(end)]));
    final markers = tester
        .widget<MarkerLayer>(find.byType(MarkerLayer))
        .markers;
    expect(markers.map((marker) => marker.point), [end, end]);
  });

  testWidgets('unrelated rebuilds do not restart a moving bus', (tester) async {
    await tester.pumpWidget(map([bus(start)]));
    await tester.pumpWidget(map([bus(end)]));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpWidget(map([bus(end)]));
    await tester.pump(const Duration(seconds: 1));
    expect(markerPosition(tester), end);
  });

  testWidgets('large position jumps update immediately', (tester) async {
    const far = LatLng(-20.0, -44.0);
    await tester.pumpWidget(map([bus(start)]));
    await tester.pumpWidget(map([bus(far)]));
    expect(markerPosition(tester), far);
  });
}
