import 'package:eob/features/live_tracking/application/trip_planner_controller.dart';
import 'package:eob/features/live_tracking/data/bus_stop_repository.dart';
import 'package:eob/features/live_tracking/data/destination_search_repository.dart';
import 'package:eob/features/live_tracking/data/itinerary_repository.dart';
import 'package:eob/features/live_tracking/domain/bus_stop.dart';
import 'package:eob/features/live_tracking/domain/destination.dart';
import 'package:eob/features/live_tracking/domain/itinerary.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

// A two-way avenue along longitude 0. Buses drive on the right, so the
// northbound curb is east (+longitude) and the southbound curb is west.
const _curbOffset = 0.0001; // about 11 m from the road centerline
const _south = LatLng(0, 0);
const _north = LatLng(0.04, 0);
const _destination = LatLng(0.030, 0);
// The rider stands on the west sidewalk, closer to the southbound stop.
const _origin = LatLng(0.010, -0.0003);

final _northboundBoarding = BusStop(
  location: const LatLng(0.010, _curbOffset),
  lines: const {'100'},
);
final _southboundOpposite = BusStop(
  location: const LatLng(0.010, -_curbOffset),
  lines: const {'100'},
);
final _northboundAlighting = BusStop(
  location: const LatLng(0.030, _curbOffset),
  lines: const {'100'},
);
final _southboundAtDestination = BusStop(
  location: const LatLng(0.030, -_curbOffset),
  lines: const {'100'},
);
final _avenueStops = [
  _northboundBoarding,
  _southboundOpposite,
  _northboundAlighting,
  _southboundAtDestination,
];

void main() {
  test(
    'boards on the curb heading to the destination, not the closer opposite stop',
    () async {
      final controller = await _plan(_avenueStops, [
        _itinerary(1, const [_south, _north]),
        _itinerary(2, const [_north, _south]),
      ]);

      final trip = controller.bestRecommendation;
      expect(trip, isNotNull);
      expect(trip!.boardingStop.stop, same(_northboundBoarding));
      expect(trip.alightingStop.stop, same(_northboundAlighting));
    },
  );

  test(
    'tells the curbs apart on a round-trip itinerary that returns on the same avenue',
    () async {
      final controller = await _plan(_avenueStops, [
        _itinerary(1, const [_south, _north, _south]),
      ]);

      final trip = controller.bestRecommendation;
      expect(trip, isNotNull);
      expect(trip!.boardingStop.stop, same(_northboundBoarding));
      expect(trip.alightingStop.stop, same(_northboundAlighting));
    },
  );

  test(
    'keeps a left-side stop that no direction of the line serves from the right',
    () async {
      // A median station on a one-way corridor: its only stops are on the
      // left of the direction of travel.
      final medianBoarding = BusStop(
        location: const LatLng(0.010, -_curbOffset),
        lines: const {'100'},
      );
      final medianAlighting = BusStop(
        location: const LatLng(0.030, -_curbOffset),
        lines: const {'100'},
      );
      final controller = await _plan(
        [medianBoarding, medianAlighting],
        [_itinerary(1, const [_south, _north])],
      );

      final trip = controller.bestRecommendation;
      expect(trip, isNotNull);
      expect(trip!.boardingStop.stop, same(medianBoarding));
      expect(trip.alightingStop.stop, same(medianAlighting));
    },
  );
}

Future<TripPlannerController> _plan(
  List<BusStop> stops,
  List<Itinerary> itineraries,
) async {
  final controller = TripPlannerController(
    destinationRepository: const _FakeDestinations([
      Destination(label: 'Destino', location: _destination),
    ]),
    stopRepository: _FakeStops(stops),
    itineraryRepository: _FakeItineraries(itineraries),
  );
  addTearDown(controller.dispose);
  await controller.load();
  controller.updateOrigin(_origin);
  await controller.search('Destino');
  return controller;
}

Itinerary _itinerary(int id, List<LatLng> points) => Itinerary(
  id: id,
  line: '100',
  subline: null,
  path: null,
  declaredLengthMeters: null,
  points: points,
);

class _FakeDestinations implements DestinationSearchRepository {
  const _FakeDestinations(this.destinations);
  final List<Destination> destinations;

  @override
  Future<List<Destination>> search(String query) async => destinations;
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
