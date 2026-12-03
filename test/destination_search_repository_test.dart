import 'package:eob/features/live_tracking/data/destination_search_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('spaces consecutive geocoder requests by the minimum interval', () async {
    final clock = Stopwatch()..start();
    final requestTimes = <Duration>[];
    final repository = NominatimDestinationSearchRepository(
      client: MockClient((_) async {
        requestTimes.add(clock.elapsed);
        return http.Response('[]', 200);
      }),
      minimumInterval: const Duration(milliseconds: 300),
    );

    await repository.search('primeiro');
    await repository.search('segundo');
    await repository.search('terceiro');

    expect(requestTimes.first, lessThan(const Duration(milliseconds: 150)));
    expect(
      requestTimes[1] - requestTimes[0],
      greaterThanOrEqualTo(const Duration(milliseconds: 280)),
    );
    expect(
      requestTimes[2] - requestTimes[1],
      greaterThanOrEqualTo(const Duration(milliseconds: 280)),
    );
  });

  test('waits one second between requests by default', () {
    expect(
      NominatimDestinationSearchRepository.defaultMinimumInterval,
      const Duration(seconds: 1),
    );
  });
}
