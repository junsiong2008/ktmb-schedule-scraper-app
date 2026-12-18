import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/animation.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

import '../models/models.dart';
import '../theme/app_theme.dart';
import '../utils/geo.dart';
import 'api_service.dart';

/// One train line from the API, prepared for placing trains on it.
class LineGeometry {
  final RouteShape shape;
  final TrackLine track;

  /// Kilometres along [track] for each of `shape.stations`, in API order.
  final List<double> stationKm;

  LineGeometry._(this.shape, this.track, this.stationKm);

  factory LineGeometry(RouteShape shape) {
    final track = TrackLine([
      for (final c in shape.coordinates)
        if (c.length >= 2) GeoPoint(c[0], c[1]),
    ]);
    final stationKm = [
      for (final s in shape.stations) track.project(s.lat, s.lon).alongKm,
    ];
    return LineGeometry._(shape, track, stationKm);
  }

  String get name => shape.name;
  String get gtfsRouteId => shape.gtfsRouteId;
  int get color =>
      LineColors.forName(shape.name, apiColor: shape.color).toARGB32();
}

/// Where a train is drawn right now, after smoothing.
class TrainView {
  final String tripId;
  final VehiclePosition vehicle;
  final double lat;
  final double lon;

  /// Compass bearing of travel, or null when the direction is not known.
  final double? bearing;

  /// Speed worked out from the train's movement along the track, or null
  /// when there is not enough clean data to say. The feed's own speed is
  /// never used, because it can stay stuck at one value.
  final double? speedKmh;

  final LineGeometry? line;
  final double? alongKm;

  /// +1 towards the end of the line, -1 towards its start, 0 unknown.
  final int direction;

  const TrainView({
    required this.tripId,
    required this.vehicle,
    required this.lat,
    required this.lon,
    required this.bearing,
    required this.speedKmh,
    required this.line,
    required this.alongKm,
    required this.direction,
  });

  String get trainNumber => vehicle.trainNumber;

  /// The next station in the direction of travel, and whether the train is
  /// standing at a station now.
  ({RouteStation? next, RouteStation? at, RouteStation? previous}) get stops {
    final l = line;
    final d = alongKm;
    if (l == null || d == null || l.stationKm.isEmpty) {
      return (next: null, at: null, previous: null);
    }
    RouteStation? at;
    for (var i = 0; i < l.stationKm.length; i++) {
      if ((l.stationKm[i] - d).abs() < 0.25) at = l.shape.stations[i];
    }
    final order = [for (var i = 0; i < l.stationKm.length; i++) i]
      ..sort((a, b) => l.stationKm[a].compareTo(l.stationKm[b]));
    final dir = direction == 0 ? 1 : direction;
    RouteStation? next;
    RouteStation? previous;
    if (dir > 0) {
      for (final i in order) {
        if (l.stationKm[i] > d + 0.05) {
          next = l.shape.stations[i];
          break;
        }
        previous = l.shape.stations[i];
      }
    } else {
      for (final i in order.reversed) {
        if (l.stationKm[i] < d - 0.05) {
          next = l.shape.stations[i];
          break;
        }
        previous = l.shape.stations[i];
      }
    }
    return (next: next, at: at, previous: previous);
  }

  /// The last station in the direction of travel, or null when the line or
  /// the direction isn't known.
  RouteStation? get towards {
    final l = line;
    if (l == null || l.stationKm.isEmpty || direction == 0) return null;
    var best = 0;
    for (var i = 1; i < l.stationKm.length; i++) {
      final better = direction > 0
          ? l.stationKm[i] > l.stationKm[best]
          : l.stationKm[i] < l.stationKm[best];
      if (better) best = i;
    }
    return l.shape.stations[best];
  }

  /// Whole minutes to the next station at the current speed, or null when
  /// the train is standing or its speed isn't known yet.
  int? get minutesToNext {
    final l = line;
    final d = alongKm;
    final v = speedKmh;
    final next = stops.next;
    if (l == null || d == null || v == null || v < 5 || next == null) {
      return null;
    }
    final i = l.shape.stations.indexOf(next);
    if (i < 0) return null;
    final km = (l.stationKm[i] - d).abs();
    return math.max(1, (km / v * 60).round());
  }
}

class _Fix {
  final int ts; // seconds, from the feed
  final LineGeometry? line;
  final double? km;
  const _Fix(this.ts, this.line, this.km);
}

/// Keeps the history of one train and works out its speed and smoothed
/// position.
class _TrainTrack {
  final String tripId;
  VehiclePosition vehicle;
  final List<_Fix> fixes = [];
  LineGeometry? line;
  double? speedKmh;
  int direction = 0;

  // Glide state: the drawn position eases from where it was to where the
  // train is now believed to be.
  double? _glideFromKm;
  DateTime _glideStart = DateTime.fromMillisecondsSinceEpoch(0);
  int missedPolls = 0;

  _TrainTrack(this.tripId, this.vehicle);

  static const glide = Duration(milliseconds: 1600);
  static const maxExtrapolation = Duration(seconds: 45);
  static const maxPlausibleKmh = 180.0;

  void addFix(VehiclePosition v, List<LineGeometry> lines, DateTime now) {
    final drawnBefore = line != null ? _currentKm(now) : null;
    vehicle = v;
    missedPolls = 0;
    if (v.latitude == 0 && v.longitude == 0) return;
    if (fixes.isNotEmpty && fixes.last.ts == v.timestamp) return;

    final matched = _match(v, lines);
    final previousLine = line;
    line = matched?.$1;
    final km = matched?.$2;
    fixes.add(_Fix(v.timestamp, line, km));
    if (fixes.length > 8) fixes.removeAt(0);

    _estimate();

    if (line != null && previousLine == line && drawnBefore != null) {
      _glideFromKm = drawnBefore;
      _glideStart = now;
    } else {
      _glideFromKm = null;
    }
  }

  (LineGeometry, double)? _match(VehiclePosition v, List<LineGeometry> lines) {
    var candidates = lines
        .where((l) => v.routeId.isNotEmpty && l.gtfsRouteId == v.routeId)
        .toList();
    if (candidates.isEmpty) candidates = lines;
    LineGeometry? best;
    Projection? bestP;
    Projection? currentP;
    for (final l in candidates) {
      if (!l.track.isUsable) continue;
      final p = l.track.project(v.latitude, v.longitude);
      if (l == line) currentP = p;
      if (bestP == null || p.offsetKm < bestP.offsetKm) {
        best = l;
        bestP = p;
      }
    }
    if (best == null || bestP == null || bestP.offsetKm > 1.0) return null;
    // Stay on the line already in use unless another is clearly closer, so
    // overlapping shapes don't make the train hop between them.
    if (currentP != null && currentP.offsetKm < bestP.offsetKm + 0.15) {
      return (line!, currentP.alongKm);
    }
    return (best, bestP.alongKm);
  }

  void _estimate() {
    final last = fixes.last;
    if (last.line == null || last.km == null) {
      speedKmh = null;
      return;
    }
    if (vehicle.currentStatus == 1) {
      speedKmh = 0; // stopped at a station
      return;
    }
    // Compare with the newest earlier fix on the same line that is at least
    // 20 seconds older, and at most 5 minutes.
    _Fix? base;
    for (var i = fixes.length - 2; i >= 0; i--) {
      final f = fixes[i];
      final dt = last.ts - f.ts;
      if (f.line != last.line || f.km == null) break;
      if (dt > 300) break;
      if (dt >= 20) {
        base = f;
        break;
      }
    }
    if (base == null) {
      speedKmh = null;
      return;
    }
    final dKm = last.km! - base.km!;
    final dt = (last.ts - base.ts).toDouble();
    final v = dKm.abs() / dt * 3600;
    if (dKm.abs() > 0.05) direction = dKm > 0 ? 1 : -1;
    speedKmh = v <= maxPlausibleKmh ? v : null;
  }

  double? _extrapolatedKm(DateTime now) {
    if (fixes.isEmpty) return null;
    final last = fixes.last;
    if (last.km == null || line == null) return null;
    var km = last.km!;
    final v = speedKmh;
    if (v != null && v > 3 && direction != 0 && vehicle.currentStatus != 1) {
      final fixTime = DateTime.fromMillisecondsSinceEpoch(last.ts * 1000);
      var age = now.difference(fixTime);
      if (age.isNegative) age = Duration.zero;
      if (age > maxExtrapolation) age = maxExtrapolation;
      var target = km + direction * v * age.inMilliseconds / 3600000;
      // Trains stop at stations, so never slide past the next one.
      final l = line!;
      for (final s in l.stationKm) {
        if (direction > 0 && s > km + 0.05 && s < target) target = s;
        if (direction < 0 && s < km - 0.05 && s > target) target = s;
      }
      km = target.clamp(0.0, l.track.lengthKm);
    }
    return km;
  }

  double? _currentKm(DateTime now) {
    final target = _extrapolatedKm(now);
    if (target == null) return null;
    final from = _glideFromKm;
    if (from == null) return target;
    final t = now.difference(_glideStart).inMilliseconds / glide.inMilliseconds;
    if (t >= 1) {
      _glideFromKm = null;
      return target;
    }
    final e = Curves.easeInOutCubic.transform(t.clamp(0.0, 1.0));
    return from + (target - from) * e;
  }

  TrainView view(DateTime now) {
    final km = _currentKm(now);
    final l = line;
    if (km == null || l == null) {
      return TrainView(
        tripId: tripId,
        vehicle: vehicle,
        lat: vehicle.latitude,
        lon: vehicle.longitude,
        bearing: null,
        speedKmh: null,
        line: null,
        alongKm: null,
        direction: 0,
      );
    }
    final p = l.track.pointAt(km);
    return TrainView(
      tripId: tripId,
      vehicle: vehicle,
      lat: p.lat,
      lon: p.lon,
      bearing: direction == 0
          ? null
          : l.track.bearingAt(km, forward: direction > 0),
      speedKmh: speedKmh,
      line: l,
      alongKm: km,
      direction: direction,
    );
  }
}

/// Shared live feed for the map and the trip tracker. Screens call
/// [acquire] when they appear and [release] when they go, so the app only
/// polls while someone is looking.
class LiveTrains extends ChangeNotifier {
  final ApiService _api;
  LiveTrains({ApiService? api}) : _api = api ?? ApiService();

  static const pollEvery = Duration(seconds: 15);

  List<LineGeometry> _lines = [];
  List<LineGeometry> get lines => _lines;

  final Map<String, _TrainTrack> _tracks = {};
  DateTime? lastFeedTime;
  DateTime? lastPollOk;
  String? error;
  bool loading = false;
  bool get hasData => _tracks.isNotEmpty;

  int _users = 0;
  Timer? _timer;

  void acquire() {
    _users++;
    if (_users == 1) {
      refresh();
      _timer = Timer.periodic(pollEvery, (_) => refresh());
    }
  }

  void release() {
    _users = math.max(0, _users - 1);
    if (_users == 0) {
      _timer?.cancel();
      _timer = null;
    }
  }

  Future<void> refresh() async {
    if (loading) return;
    loading = true;
    notifyListeners();
    try {
      if (_lines.isEmpty) {
        final shapes = await _api.getRouteShapes();
        _lines = [
          for (final s in shapes) LineGeometry(s),
        ].where((l) => l.track.isUsable).toList();
      }
      final data = await _api.getVehiclePositions();
      final now = DateTime.now();
      final seen = <String>{};
      for (final v in data.vehicles) {
        if (v.tripId.isEmpty) continue;
        seen.add(v.tripId);
        final t = _tracks.putIfAbsent(v.tripId, () => _TrainTrack(v.tripId, v));
        t.addFix(v, _lines, now);
      }
      // Keep a train that dropped out of one poll, so it doesn't blink.
      _tracks.removeWhere((id, t) {
        if (seen.contains(id)) return false;
        t.missedPolls++;
        return t.missedPolls >= 3;
      });
      if (data.timestamp > 0) {
        lastFeedTime = DateTime.fromMillisecondsSinceEpoch(
          data.timestamp * 1000,
        );
      }
      lastPollOk = now;
      error = null;
    } catch (e) {
      debugPrint('Live feed failed: $e');
      error = 'Live data is not reaching the app right now.';
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  /// Smoothed positions of every train for this moment. Call it every frame
  /// or on a short timer to make trains glide.
  List<TrainView> viewsAt(DateTime now) => [
    for (final t in _tracks.values) t.view(now),
  ];

  TrainView? viewOf(String tripId, DateTime now) => _tracks[tripId]?.view(now);

  bool isMissing(String tripId) => (_tracks[tripId]?.missedPolls ?? 1) > 0;

  bool knows(String tripId) => _tracks.containsKey(tripId);
}

/// A ticker that reports the current time at a fixed rate.
class FrameTicker {
  final void Function(DateTime now) onTick;
  final Duration every;
  Ticker? _ticker;
  Duration _last = Duration.zero;

  FrameTicker(
    TickerProvider vsync,
    this.onTick, {
    this.every = const Duration(milliseconds: 100),
  }) {
    _ticker = vsync.createTicker((elapsed) {
      if (elapsed - _last >= every) {
        _last = elapsed;
        onTick(DateTime.now());
      }
    })..start();
  }

  void dispose() => _ticker?.dispose();
}
