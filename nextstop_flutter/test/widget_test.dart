import 'package:flutter_test/flutter_test.dart';
import 'package:nextstop_flutter/main.dart';
import 'package:nextstop_flutter/utils/format.dart';
import 'package:nextstop_flutter/utils/geo.dart';

void main() {
  testWidgets('App opens on the Plan tab', (WidgetTester tester) async {
    await tester.pumpWidget(const NextStopApp());
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Where to today?'), findsOneWidget);
    expect(find.text('Find trains'), findsOneWidget);
    expect(find.text('Saved'), findsOneWidget);
  });

  test('Track line places and projects points by distance', () {
    // About 11 km due north along a straight line.
    final line = TrackLine(const [
      GeoPoint(3.0, 101.5),
      GeoPoint(3.05, 101.5),
      GeoPoint(3.1, 101.5),
    ]);
    expect(line.lengthKm, closeTo(11.12, 0.02));
    final p = line.project(3.05, 101.501);
    expect(p.alongKm, closeTo(5.56, 0.02));
    expect(p.offsetKm, closeTo(0.111, 0.01));
    final mid = line.pointAt(line.lengthKm / 4);
    expect(mid.lat, closeTo(3.025, 0.001));
    expect(line.bearingAt(3, forward: true), closeTo(0, 0.5));
    expect(line.bearingAt(3, forward: false), closeTo(180, 0.5));
  });

  test('Formatting helpers', () {
    expect(titleCase('KL SENTRAL'), 'KL Sentral');
    expect(hhmm('24:10:00'), '00:10');
    expect(durationLabel('23:50:00', '00:40:00'), '50m');
    expect(dayLabel('2026-12-19', '2026-12-18'), 'Tomorrow');
  });
}
