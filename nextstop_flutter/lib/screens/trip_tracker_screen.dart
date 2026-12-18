import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/models.dart';
import '../services/live_trains.dart';
import '../theme/app_theme.dart';
import '../utils/format.dart';
import '../widgets/ns_widgets.dart';

class TripTrackerScreen extends StatefulWidget {
  final String tripId;
  final String? gtfsRouteId;

  const TripTrackerScreen({super.key, required this.tripId, this.gtfsRouteId});

  @override
  State<TripTrackerScreen> createState() => _TripTrackerScreenState();
}

class _TripTrackerScreenState extends State<TripTrackerScreen>
    with SingleTickerProviderStateMixin {
  late final LiveTrains _live = context.read<LiveTrains>();
  late final FrameTicker _ticker;
  final ScrollController _scroll = ScrollController();
  DateTime _now = DateTime.now();
  bool _scrolled = false;

  static const double _rowH = 60;

  @override
  void initState() {
    super.initState();
    _live.acquire();
    _ticker = FrameTicker(this, (now) {
      if (mounted) setState(() => _now = now);
    });
  }

  @override
  void dispose() {
    _ticker.dispose();
    _live.release();
    _scroll.dispose();
    super.dispose();
  }

  String _agoText(DateTime? t) {
    if (t == null) return '';
    final s = _now.difference(t).inSeconds;
    if (s < 10) return 'just now';
    if (s < 60) return '$s s ago';
    return '${s ~/ 60} min ago';
  }

  @override
  Widget build(BuildContext context) {
    context.watch<LiveTrains>();
    final ns = context.ns;
    final view = _live.viewOf(widget.tripId, _now);
    final number = widget.tripId.split('_').last;

    Widget body;
    if (view == null) {
      if (_live.loading || _live.lastPollOk == null) {
        body = ListView(
          padding: const EdgeInsets.all(20),
          children: const [
            Shimmer(height: 180, radius: 26),
            SizedBox(height: 20),
            Shimmer(height: 360, radius: 22),
          ],
        );
      } else {
        body = Center(
          child: EmptyState(
            icon: Icons.location_off_rounded,
            title: _live.error ?? 'This train isn’t sending its position',
            body: _live.error == null
                ? 'It may have finished its journey, or not left yet.'
                : null,
            action: TextButton(
              onPressed: _live.refresh,
              child: const Text('Try again'),
            ),
          ),
        );
      }
    } else {
      body = _content(context, view, number);
    }

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text('Trip tracker'),
        actions: [
          IconButton(
            tooltip: 'Show on map',
            icon: const Icon(Icons.map_rounded),
            onPressed: () =>
                Navigator.pushNamed(context, '/live', arguments: widget.tripId),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: AnimatedSwitcher(
        duration: Motion.of(context, Motion.normal),
        child: KeyedSubtree(key: ValueKey(view == null), child: body),
      ),
      backgroundColor: ns.ground,
    );
  }

  Widget _content(BuildContext context, TrainView v, String number) {
    final ns = context.ns;
    final line = v.line;
    final color = line != null
        ? Color(line.color)
        : LineColors.forName(v.vehicle.routeId);
    final stops = v.stops;
    final stale = _live.isMissing(widget.tripId);

    // Stations in the order the train meets them.
    final ordered = <(RouteStation, double)>[];
    if (line != null) {
      for (var i = 0; i < line.shape.stations.length; i++) {
        ordered.add((line.shape.stations[i], line.stationKm[i]));
      }
      ordered.sort((a, b) => a.$2.compareTo(b.$2));
      if (v.direction < 0) {
        final r = ordered.reversed.toList();
        ordered
          ..clear()
          ..addAll(r);
      }
    }

    // Where the train sits in that list, as a fractional row index.
    double? trainRow;
    final d = v.alongKm;
    if (d != null && ordered.length >= 2) {
      final sign = v.direction < 0 ? -1.0 : 1.0;
      for (var i = 0; i < ordered.length - 1; i++) {
        final a = ordered[i].$2 * sign;
        final b = ordered[i + 1].$2 * sign;
        final x = d * sign;
        if (x >= a && x <= b) {
          trainRow = i + (b - a <= 0 ? 0 : (x - a) / (b - a));
          break;
        }
      }
      trainRow ??= (d * sign) < ordered.first.$2 * sign
          ? 0
          : (ordered.length - 1).toDouble();
    }

    if (!_scrolled && trainRow != null) {
      _scrolled = true;
      final target = trainRow * _rowH - 120;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_scroll.hasClients) return;
        final max = _scroll.position.maxScrollExtent;
        final to = target.clamp(0.0, max);
        if (Motion.reduced(context)) {
          _scroll.jumpTo(to);
        } else {
          _scroll.animateTo(to, duration: Motion.slow, curve: Motion.curve);
        }
      });
    }

    final status = stops.at != null
        ? 'At ${titleCase(stops.at!.name)}'
        : stops.next != null
        ? 'Next stop'
        : 'On the way';
    final headline = stops.at != null && stops.next != null
        ? titleCase(stops.next!.name)
        : stops.next != null
        ? titleCase(stops.next!.name)
        : titleCase(stops.at?.name ?? '');

    final speed = v.speedKmh;

    return ListView(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 40),
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(26),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color.alphaBlend(color.withValues(alpha: 0.18), ns.surface),
                ns.surface,
              ],
            ),
            border: Border.all(color: color.withValues(alpha: 0.35)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Hero(
                    tag: 'train-$number',
                    child: Material(
                      type: MaterialType.transparency,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: ns.surface2,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          number,
                          style: AppTheme.display(
                            context,
                            size: 13,
                            color: ns.muted,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      line != null
                          ? routeLabel(line.name)
                          : 'Locating the line…',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.body(context, size: 13, color: ns.muted),
                    ),
                  ),
                  stale
                      ? Text(
                          'Signal lost',
                          style: AppTheme.body(
                            context,
                            size: 12,
                            color: ns.signal,
                          ),
                        )
                      : const LiveBadge(),
                ],
              ),
              const SizedBox(height: 18),
              Text(status.toUpperCase(), style: AppTheme.overline(context)),
              const SizedBox(height: 4),
              AnimatedSwitcher(
                duration: Motion.of(context, Motion.normal),
                transitionBuilder: (c, a) => FadeTransition(
                  opacity: a,
                  child: SlideTransition(
                    position: Tween(
                      begin: const Offset(0, 0.25),
                      end: Offset.zero,
                    ).animate(a),
                    child: c,
                  ),
                ),
                child: Text(
                  headline.isEmpty ? '—' : headline,
                  key: ValueKey(headline),
                  style: AppTheme.display(context, size: 30),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  _Stat(
                    icon: Icons.speed_rounded,
                    text: speed == null
                        ? 'Working out speed'
                        : speed < 3
                        ? 'Standing'
                        : '${speed.round()} km/h',
                  ),
                  const SizedBox(width: 16),
                  _Stat(
                    icon: Icons.update_rounded,
                    text: 'Updated ${_agoText(_live.lastFeedTime)}',
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        if (ordered.isEmpty)
          const EmptyState(
            icon: Icons.gps_fixed_rounded,
            title: 'Position only',
            body: 'This train isn’t on a mapped line, so stops can’t be shown.',
          )
        else ...[
          Text('STOPS', style: AppTheme.overline(context)),
          const SizedBox(height: 8),
          _StopList(
            stops: [for (final o in ordered) titleCase(o.$1.name)],
            trainRow: trainRow,
            color: color,
            rowHeight: _rowH,
          ),
        ],
      ],
    );
  }
}

class _Stat extends StatelessWidget {
  final IconData icon;
  final String text;
  const _Stat({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    final ns = context.ns;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16, color: ns.label),
        const SizedBox(width: 6),
        Text(text, style: AppTheme.body(context, size: 13, color: ns.muted)),
      ],
    );
  }
}

/// Vertical list of stops with the train gliding down the line.
class _StopList extends StatelessWidget {
  final List<String> stops;
  final double? trainRow;
  final Color color;
  final double rowHeight;

  const _StopList({
    required this.stops,
    required this.trainRow,
    required this.color,
    required this.rowHeight,
  });

  @override
  Widget build(BuildContext context) {
    final ns = context.ns;
    final t = trainRow;
    const lineX = 22.0;
    final trainY = t == null ? null : t * rowHeight + rowHeight / 2;
    final height = stops.length * rowHeight;

    return Panel(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: SizedBox(
        height: height,
        child: Stack(
          children: [
            // Track: done part in the line colour, rest muted.
            Positioned(
              left: lineX - 2,
              top: rowHeight / 2,
              height: height - rowHeight,
              width: 4,
              child: Container(
                decoration: BoxDecoration(
                  color: ns.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            if (trainY != null)
              Positioned(
                left: lineX - 2,
                top: rowHeight / 2,
                height: (trainY - rowHeight / 2).clamp(0.0, height),
                width: 4,
                child: Container(
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            for (var i = 0; i < stops.length; i++)
              Positioned(
                top: i * rowHeight,
                left: 0,
                right: 0,
                height: rowHeight,
                child: _StopRow(
                  name: stops[i],
                  passed: t != null && i < t - 0.02,
                  next: t != null && i == t.ceil() && i > t - 0.02,
                  color: color,
                  lineX: lineX,
                ),
              ),
            if (trainY != null)
              Positioned(
                left: lineX - 15,
                top: trainY - 15,
                child: _TrainMarker(color: color),
              ),
          ],
        ),
      ),
    );
  }
}

class _StopRow extends StatelessWidget {
  final String name;
  final bool passed;
  final bool next;
  final Color color;
  final double lineX;

  const _StopRow({
    required this.name,
    required this.passed,
    required this.next,
    required this.color,
    required this.lineX,
  });

  @override
  Widget build(BuildContext context) {
    final ns = context.ns;
    return Row(
      children: [
        SizedBox(
          width: lineX * 2,
          child: Center(
            child: Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: passed ? color : ns.surface,
                border: Border.all(
                  color: passed ? color : ns.borderStrong,
                  width: 2.5,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            name,
            style: AppTheme.body(
              context,
              size: next ? 16 : 14,
              weight: next ? FontWeight.w700 : FontWeight.w500,
              color: passed ? ns.label : ns.text,
            ),
          ),
        ),
        if (next)
          Padding(
            padding: const EdgeInsets.only(right: 14),
            child: Text(
              'NEXT',
              style: AppTheme.overline(context, color: ns.signal),
            ),
          ),
      ],
    );
  }
}

class _TrainMarker extends StatelessWidget {
  final Color color;
  const _TrainMarker({required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 30,
      height: 30,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 2.5),
        boxShadow: [
          BoxShadow(color: color.withValues(alpha: 0.6), blurRadius: 14),
        ],
      ),
      child: const Icon(Icons.train_rounded, size: 16, color: Colors.white),
    );
  }
}
