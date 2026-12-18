import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nextstop_flutter/services/api_service.dart';
import 'package:nextstop_flutter/services/live_trains.dart';

/// A straight test line heading north, and one train on it whose feed
/// speed is stuck at 90 km/h while it really moves much faster.
void main() {
  final shapes = [
    {
      'shapeGroup': 1,
      'name': 'BATU CAVES - PULAU SEBANG',
      'color': '#4C8DFF',
      'gtfsRouteId': 'R1',
      'coordinates': [
        [3.00, 101.5],
        [3.05, 101.5],
        [3.10, 101.5],
      ],
      'stations': [
        {
          'name': 'A',
          'lat': 3.00,
          'lon': 101.5,
          'distTraveled': 0,
          'gtfsStopId': 'a',
        },
        {
          'name': 'B',
          'lat': 3.10,
          'lon': 101.5,
          'distTraveled': 11,
          'gtfsStopId': 'b',
        },
      ],
    },
  ];

  Map<String, dynamic> feed(int ts, double lat) => {
    'timestamp': ts,
    'vehicles': [
      {
        'id': 'v1',
        'vehicle': {
          'trip': {'tripId': 'weekday_2117', 'routeId': 'R1'},
          'position': {'latitude': lat, 'longitude': 101.5, 'speed': 90},
          'timestamp': ts,
          'currentStatus': 2,
        },
      },
    ],
  };

  test('speed comes from movement along the track, not the feed', () async {
    var call = 0;
    final t0 = DateTime.now().millisecondsSinceEpoch ~/ 1000 - 30;
    final client = MockClient((req) async {
      if (req.url.path.endsWith('route-shapes')) {
        return http.Response(jsonEncode(shapes), 200);
      }
      call++;
      // 0.009 degrees north in 30 s is about 1 km, so about 120 km/h.
      final body = call == 1 ? feed(t0, 3.020) : feed(t0 + 30, 3.029);
      return http.Response(jsonEncode(body), 200);
    });
    final live = LiveTrains(api: ApiService(client: client));

    await live.refresh();
    var v = live.viewOf('weekday_2117', DateTime.now())!;
    expect(v.speedKmh, isNull, reason: 'one fix is not enough to say');
    expect(v.line, isNotNull);

    await live.refresh();
    v = live.viewOf('weekday_2117', DateTime.now())!;
    expect(v.speedKmh, closeTo(120, 3));
    expect(v.direction, 1);
    expect(v.bearing, closeTo(0, 1));
    expect(v.stops.next?.name, 'B');
  });

  test('an impossible jump does not show a speed', () async {
    var call = 0;
    final t0 = DateTime.now().millisecondsSinceEpoch ~/ 1000 - 30;
    final client = MockClient((req) async {
      if (req.url.path.endsWith('route-shapes')) {
        return http.Response(jsonEncode(shapes), 200);
      }
      call++;
      // About 5.5 km in 30 s would be 660 km/h.
      final body = call == 1 ? feed(t0, 3.02) : feed(t0 + 30, 3.07);
      return http.Response(jsonEncode(body), 200);
    });
    final live = LiveTrains(api: ApiService(client: client));
    await live.refresh();
    await live.refresh();
    expect(live.viewOf('weekday_2117', DateTime.now())!.speedKmh, isNull);
  });
}
