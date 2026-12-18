import 'dart:math' as math;

/// Small geometry helpers for train lines. Distances are in kilometres.
class GeoPoint {
  final double lat;
  final double lon;
  const GeoPoint(this.lat, this.lon);
}

const double _earthRadiusKm = 6371.0088;

double _rad(double d) => d * math.pi / 180;
double _deg(double r) => r * 180 / math.pi;

double haversineKm(double lat1, double lon1, double lat2, double lon2) {
  final dLat = _rad(lat2 - lat1);
  final dLon = _rad(lon2 - lon1);
  final a =
      math.pow(math.sin(dLat / 2), 2) +
      math.cos(_rad(lat1)) *
          math.cos(_rad(lat2)) *
          math.pow(math.sin(dLon / 2), 2);
  return 2 * _earthRadiusKm * math.asin(math.min(1, math.sqrt(a)));
}

/// Initial compass bearing from one point to another, 0 to 360 degrees.
double bearingDeg(double lat1, double lon1, double lat2, double lon2) {
  final y = math.sin(_rad(lon2 - lon1)) * math.cos(_rad(lat2));
  final x =
      math.cos(_rad(lat1)) * math.sin(_rad(lat2)) -
      math.sin(_rad(lat1)) * math.cos(_rad(lat2)) * math.cos(_rad(lon2 - lon1));
  return (_deg(math.atan2(y, x)) + 360) % 360;
}

class Projection {
  /// How far along the line the projected point is.
  final double alongKm;

  /// How far the original point is from the line.
  final double offsetKm;

  const Projection(this.alongKm, this.offsetKm);
}

/// A polyline with cumulative distances, so a train can be placed on it by
/// "kilometres travelled" and moved smoothly along the real track shape.
class TrackLine {
  final List<GeoPoint> points;
  final List<double> cumulativeKm;

  TrackLine._(this.points, this.cumulativeKm);

  factory TrackLine(List<GeoPoint> raw) {
    final pts = <GeoPoint>[];
    for (final p in raw) {
      if (p.lat == 0 && p.lon == 0) continue;
      if (pts.isNotEmpty &&
          (pts.last.lat - p.lat).abs() < 1e-7 &&
          (pts.last.lon - p.lon).abs() < 1e-7) {
        continue;
      }
      pts.add(p);
    }
    final cum = <double>[];
    var total = 0.0;
    for (var i = 0; i < pts.length; i++) {
      if (i > 0) {
        total += haversineKm(
          pts[i - 1].lat,
          pts[i - 1].lon,
          pts[i].lat,
          pts[i].lon,
        );
      }
      cum.add(total);
    }
    return TrackLine._(pts, cum);
  }

  double get lengthKm => cumulativeKm.isEmpty ? 0 : cumulativeKm.last;
  bool get isUsable => points.length >= 2 && lengthKm > 0;

  /// Projects a point onto the line using a local flat approximation, which
  /// is accurate to metres at Malaysian latitudes over a few kilometres.
  Projection project(double lat, double lon) {
    if (!isUsable) return const Projection(0, double.infinity);
    final kx = 111.320 * math.cos(_rad(lat));
    const ky = 110.574;
    var bestOffset = double.infinity;
    var bestAlong = 0.0;
    for (var i = 0; i < points.length - 1; i++) {
      final a = points[i];
      final b = points[i + 1];
      final ax = (a.lon - lon) * kx;
      final ay = (a.lat - lat) * ky;
      final bx = (b.lon - lon) * kx;
      final by = (b.lat - lat) * ky;
      final dx = bx - ax;
      final dy = by - ay;
      final len2 = dx * dx + dy * dy;
      var t = len2 == 0 ? 0.0 : -(ax * dx + ay * dy) / len2;
      t = t.clamp(0.0, 1.0);
      final px = ax + t * dx;
      final py = ay + t * dy;
      final off = math.sqrt(px * px + py * py);
      if (off < bestOffset) {
        bestOffset = off;
        final segLen = cumulativeKm[i + 1] - cumulativeKm[i];
        bestAlong = cumulativeKm[i] + t * segLen;
      }
    }
    return Projection(bestAlong, bestOffset);
  }

  int _segmentAt(double km) {
    var lo = 0;
    var hi = cumulativeKm.length - 1;
    while (lo < hi - 1) {
      final mid = (lo + hi) >> 1;
      if (cumulativeKm[mid] <= km) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  GeoPoint pointAt(double km) {
    if (!isUsable) return points.isEmpty ? const GeoPoint(0, 0) : points.first;
    final d = km.clamp(0.0, lengthKm);
    final i = _segmentAt(d);
    final a = points[i];
    final b = points[math.min(i + 1, points.length - 1)];
    final segLen =
        cumulativeKm[math.min(i + 1, points.length - 1)] - cumulativeKm[i];
    final t = segLen <= 0 ? 0.0 : (d - cumulativeKm[i]) / segLen;
    return GeoPoint(a.lat + (b.lat - a.lat) * t, a.lon + (b.lon - a.lon) * t);
  }

  /// Direction of travel at [km]; [forward] is towards the end of the line.
  double bearingAt(double km, {bool forward = true}) {
    if (!isUsable) return 0;
    final d = km.clamp(0.0, lengthKm);
    final i = _segmentAt(d);
    final j = math.min(i + 1, points.length - 1);
    final a = points[i == j ? i - 1 : i];
    final b = points[j];
    final br = bearingDeg(a.lat, a.lon, b.lat, b.lon);
    return forward ? br : (br + 180) % 360;
  }
}
