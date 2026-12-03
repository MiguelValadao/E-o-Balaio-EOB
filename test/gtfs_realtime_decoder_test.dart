import 'dart:convert';
import 'dart:typed_data';

import 'package:eob/features/live_tracking/data/gtfs_realtime_decoder.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('GtfsRealtimeDecoder.publicLineFromRouteId', () {
    test('removes the repeated line and direction from a route identifier', () {
      expect(GtfsRealtimeDecoder.publicLineFromRouteId('10110101'), '101');
    });

    test('preserves a route identifier that is already a public line code', () {
      expect(GtfsRealtimeDecoder.publicLineFromRouteId('8551'), '8551');
    });
  });

  test('uses vehicle id, falling back to entity id when absent', () {
    expect(
      GtfsRealtimeDecoder.decode(
        _feed(vehicleId: 'bus-42', entityId: 'entity-1'),
      ).single.id,
      'vehicle:bus-42',
    );
    expect(
      GtfsRealtimeDecoder.decode(_feed(entityId: 'entity-1')).single.id,
      'entity:entity-1',
    );
    expect(GtfsRealtimeDecoder.decode(_feed()).single.id, isNull);
  });
}

Uint8List _feed({String? vehicleId, String? entityId}) {
  List<int> field(int number, List<int> value) => [
    number << 3 | 2,
    value.length,
    ...value,
  ];
  List<int> text(int number, String value) => field(number, utf8.encode(value));
  final coordinate = ByteData(4)..setFloat32(0, -19.91, Endian.little);
  final longitude = ByteData(4)..setFloat32(0, -43.93, Endian.little);
  final position = [
    13,
    ...coordinate.buffer.asUint8List(),
    21,
    ...longitude.buffer.asUint8List(),
  ];
  final vehicle = [
    ...field(1, text(5, '8551')),
    ...field(2, position),
    if (vehicleId != null) ...field(8, text(1, vehicleId)),
  ];
  return Uint8List.fromList(
    field(2, [
      if (entityId != null) ...text(1, entityId),
      ...field(4, vehicle),
    ]),
  );
}
