import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/models.dart';
import '../providers/schedule_provider.dart';
import '../theme/app_theme.dart';
import '../utils/format.dart';
import '../widgets/ns_widgets.dart';

class ResultsScreen extends StatefulWidget {
  const ResultsScreen({super.key});

  @override
  State<ResultsScreen> createState() => _ResultsScreenState();
}

class _ResultsScreenState extends State<ResultsScreen> {
  Timer? _tick;
  DateTime _now = ScheduleProvider.nowMy();
  bool _showEarlier = false;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _now = ScheduleProvider.nowMy());
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  void _track(ScheduleProvider p, TripSearchResult trip) {
    final live = p.getLiveTripId(trip.tripId);
    if (live == null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              'Train ${trip.tripId} isn’t on the live feed yet. '
              'It shows up once it starts its run.',
            ),
          ),
        );
      return;
    }
    Navigator.pushNamed(
      context,
      '/trip_tracker',
      arguments: {'tripId': live, 'gtfsRouteId': trip.gtfsRouteId},
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.watch<ScheduleProvider>();
    final ns = context.ns;
    final from = titleCase(p.stationName(p.originId));
    final to = titleCase(p.stationName(p.destinationId));
    final isToday = p.date == p.todayStr;

    // Split trips into ones that already left and ones still to come.
    final nowMin = _now.hour * 60 + _now.minute;
    final upcoming = <TripSearchResult>[];
    final earlier = <TripSearchResult>[];
    for (final t in p.trips) {
      final m = minutesOf(t.departureTime) ?? 0;
      if (isToday && m < nowMin) {
        earlier.add(t);
      } else {
        upcoming.add(t);
      }
    }

    Widget body;
    if (p.loading) {
      body = ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
        children: const [
          Shimmer(height: 210, radius: 26),
          SizedBox(height: 24),
          Shimmer(height: 14, width: 80, radius: 6),
          SizedBox(height: 12),
          Shimmer(height: 76),
          SizedBox(height: 10),
          Shimmer(height: 76),
          SizedBox(height: 10),
          Shimmer(height: 76),
        ],
      );
    } else if (p.errorMessage != null) {
      body = Center(
        child: EmptyState(
          icon: Icons.wifi_off_rounded,
          title: 'Couldn’t load trains',
          body: p.errorMessage,
          action: TextButton(
            onPressed: () => context.read<ScheduleProvider>().search(),
            child: const Text('Try again'),
          ),
        ),
      );
    } else if (p.trips.isEmpty) {
      body = const Center(
        child: EmptyState(
          icon: Icons.event_busy_rounded,
          title: 'No trains for this trip',
          body: 'Try another day or time, or check the stations.',
        ),
      );
    } else {
      final next = upcoming.isNotEmpty ? upcoming.first : null;
      final later = upcoming.skip(1).toList();
      final items = <Widget>[
        if (next != null)
          _NextTrainCard(
            trip: next,
            now: _now,
            isToday: isToday,
            dayText: dayLabel(p.date, p.todayStr),
            live: p.getLiveTripId(next.tripId) != null,
            onTrack: () => _track(p, next),
          )
        else
          const EmptyState(
            icon: Icons.nightlight_round,
            title: 'No more trains today',
            body: 'The trains that already left are below.',
          ),
        if (later.isNotEmpty) ...[
          const SizedBox(height: 26),
          Row(
            children: [
              Expanded(
                child: Text(
                  !isToday
                      ? 'Later'
                      : _now.hour >= 18
                      ? 'Later tonight'
                      : 'Later today',
                  style: AppTheme.display(context, size: 17),
                ),
              ),
              Text(
                later.length == 1
                    ? '1 more train'
                    : '${later.length} more trains',
                style: AppTheme.body(context, size: 13, color: ns.muted),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _TripGroup(
            trips: later,
            now: _now,
            isToday: isToday,
            markLast: true,
            isLive: (t) => p.getLiveTripId(t.tripId) != null,
            onTap: (t) => _track(p, t),
          ),
        ],
        if (earlier.isNotEmpty) ...[
          const SizedBox(height: 16),
          Center(
            child: TextButton.icon(
              onPressed: () => setState(() => _showEarlier = !_showEarlier),
              icon: Icon(
                _showEarlier
                    ? Icons.expand_less_rounded
                    : Icons.expand_more_rounded,
                color: ns.muted,
              ),
              label: Text(
                _showEarlier
                    ? 'Hide trains that left'
                    : 'Show ${earlier.length} trains that already left',
                style: AppTheme.body(context, color: ns.muted),
              ),
            ),
          ),
          AnimatedSize(
            duration: Motion.of(context, Motion.normal),
            curve: Motion.curve,
            alignment: Alignment.topCenter,
            child: _showEarlier
                ? Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Opacity(
                      opacity: 0.55,
                      child: _TripGroup(
                        trips: earlier.reversed.toList(),
                        now: _now,
                        isToday: false,
                        markLast: false,
                        isLive: (t) => p.getLiveTripId(t.tripId) != null,
                        onTap: (t) => _track(p, t),
                      ),
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ];
      body = ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
        children: [
          for (var i = 0; i < items.length; i++)
            StaggerIn(index: i, child: items[i]),
        ],
      );
    }

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => Navigator.pop(context),
        ),
        titleSpacing: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '$from → $to',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTheme.display(context, size: 18),
            ),
            Text(
              '${dayLabel(p.date, p.todayStr)}'
              '${p.time.isNotEmpty ? ' · after ${p.time}' : ''}'
              ' · ${p.serviceType}',
              style: AppTheme.body(context, size: 12, color: ns.label),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: p.isCurrentSaved ? 'Remove from saved' : 'Save this trip',
            onPressed: () =>
                context.read<ScheduleProvider>().toggleSavedCurrent(),
            icon: AnimatedSwitcher(
              duration: Motion.of(context, Motion.normal),
              transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
              child: Icon(
                p.isCurrentSaved
                    ? Icons.star_rounded
                    : Icons.star_outline_rounded,
                key: ValueKey(p.isCurrentSaved),
                color: p.isCurrentSaved ? ns.signal : ns.text,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: OutlinedButton(
              onPressed: () => Navigator.pop(context),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 40),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                foregroundColor: ns.muted,
                side: BorderSide(color: ns.borderStrong),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              child: Text(
                'Edit',
                style: AppTheme.body(
                  context,
                  size: 13,
                  weight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
      body: AnimatedSwitcher(
        duration: Motion.of(context, Motion.normal),
        child: KeyedSubtree(
          key: ValueKey('${p.loading}${p.errorMessage}${p.trips.length}'),
          child: body,
        ),
      ),
    );
  }
}

class _NextTrainCard extends StatelessWidget {
  final TripSearchResult trip;
  final DateTime now;
  final bool isToday;
  final String dayText;
  final bool live;
  final VoidCallback onTrack;

  const _NextTrainCard({
    required this.trip,
    required this.now,
    required this.isToday,
    required this.dayText,
    required this.live,
    required this.onTrack,
  });

  /// Whole minutes until the train leaves, rounded up; null if unknown.
  int? _minutesLeft() {
    final dep = minutesOf(trip.departureTime);
    if (dep == null) return null;
    final secsLeft =
        dep * 60 - (now.hour * 3600 + now.minute * 60 + now.second);
    return (secsLeft / 60).ceil();
  }

  @override
  Widget build(BuildContext context) {
    final ns = context.ns;
    final color = LineColors.forName(trip.routeLongName);
    final mins = isToday ? _minutesLeft() : null;
    final big = AppTheme.display(context, size: 20);

    Widget countdown;
    if (!isToday || mins == null) {
      countdown = Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              'Leaves',
              style: AppTheme.body(context, size: 15, color: ns.muted),
            ),
          ),
          const SizedBox(width: 10),
          Flexible(
            child: Text(
              isToday ? hhmm(trip.departureTime) : dayText,
              style: AppTheme.display(context, size: 40, color: ns.signal),
            ),
          ),
        ],
      );
    } else if (mins <= 0) {
      countdown = Text(
        'Leaving now',
        style: AppTheme.display(context, size: 40, color: ns.signal),
      );
    } else {
      final parts = <Widget>[];
      if (mins >= 100) {
        parts
          ..add(_DigitTiles(value: '${mins ~/ 60}'))
          ..add(_Unit('h'))
          ..add(const SizedBox(width: 6))
          ..add(_DigitTiles(value: (mins % 60).toString().padLeft(2, '0')))
          ..add(_Unit('min'));
      } else {
        parts
          ..add(_DigitTiles(value: mins.toString().padLeft(2, '0')))
          ..add(_Unit('min'));
      }
      countdown = Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              'Leaves in',
              style: AppTheme.body(context, size: 15, color: ns.muted),
            ),
          ),
          const SizedBox(width: 10),
          ...parts,
        ],
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: ns.surface,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: ns.borderStrong),
      ),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('NEXT TRAIN · ', style: AppTheme.overline(context)),
              Hero(
                tag: 'train-${trip.tripId}',
                child: Material(
                  type: MaterialType.transparency,
                  child: Text(trip.tripId, style: AppTheme.overline(context)),
                ),
              ),
              const Spacer(),
              if (live) const LiveBadge(),
            ],
          ),
          const SizedBox(height: 16),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: countdown,
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Text(hhmm(trip.departureTime), style: big),
              const SizedBox(width: 12),
              Expanded(child: _Dashes(color: color)),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Text(
                  durationLabel(trip.departureTime, trip.arrivalTime),
                  style: AppTheme.body(context, size: 13, color: ns.muted),
                ),
              ),
              Expanded(child: _Dashes(color: color)),
              const SizedBox(width: 12),
              Text(hhmm(trip.arrivalTime), style: big),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              LineDot(color: color),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'To ${titleCase(trip.tripHeadsign)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTheme.body(context, size: 13, color: ns.muted),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          SignalButton(
            label: 'Track this train',
            icon: Icons.arrow_forward_rounded,
            onPressed: onTrack,
          ),
        ],
      ),
    );
  }
}

/// Big amber flip tiles, one per digit.
class _DigitTiles extends StatelessWidget {
  final String value;
  const _DigitTiles({required this.value});

  @override
  Widget build(BuildContext context) {
    final ns = context.ns;
    return Semantics(
      label: value,
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < value.length; i++)
            Container(
              width: 50,
              height: 66,
              margin: EdgeInsets.only(left: i == 0 ? 0 : 4),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: ns.ground,
                borderRadius: BorderRadius.circular(12),
              ),
              child: FlipText(
                value[i],
                style: AppTheme.display(
                  context,
                  size: 46,
                  color: ns.signal,
                  weight: FontWeight.w700,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Unit extends StatelessWidget {
  final String text;
  const _Unit(this.text);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 6, bottom: 10),
    child: Text(text, style: AppTheme.display(context, size: 22)),
  );
}

/// A dashed line in the train's line colour, between the two times.
class _Dashes extends StatelessWidget {
  final Color color;
  const _Dashes({required this.color});

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: const Size(double.infinity, 2),
    painter: _DashPainter(color),
  );
}

class _DashPainter extends CustomPainter {
  final Color color;
  _DashPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2;
    final y = size.height / 2;
    for (double x = 0; x < size.width; x += 10) {
      canvas.drawLine(
        Offset(x, y),
        Offset((x + 6).clamp(0, size.width), y),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_DashPainter old) => old.color != color;
}

/// Later trains as one grouped card, a row each.
class _TripGroup extends StatelessWidget {
  final List<TripSearchResult> trips;
  final DateTime now;
  final bool isToday;
  final bool markLast;
  final bool Function(TripSearchResult) isLive;
  final void Function(TripSearchResult) onTap;

  const _TripGroup({
    required this.trips,
    required this.now,
    required this.isToday,
    required this.markLast,
    required this.isLive,
    required this.onTap,
  });

  String? _leavesIn(TripSearchResult t) {
    if (!isToday) return null;
    final dep = minutesOf(t.departureTime);
    if (dep == null) return null;
    final m = dep - (now.hour * 60 + now.minute);
    if (m <= 0) return 'now';
    if (m < 60) return 'in $m min';
    return 'in ${m ~/ 60} h ${m % 60} min';
  }

  @override
  Widget build(BuildContext context) {
    final ns = context.ns;
    return Container(
      decoration: BoxDecoration(
        color: ns.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: ns.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (var i = 0; i < trips.length; i++) ...[
            if (i > 0) Divider(height: 1, thickness: 1, color: ns.surface2),
            _row(context, trips[i], last: markLast && i == trips.length - 1),
          ],
        ],
      ),
    );
  }

  Widget _row(BuildContext context, TripSearchResult t, {required bool last}) {
    final ns = context.ns;
    final live = isLive(t);
    final trailing = last ? 'last train' : _leavesIn(t);
    return Pressable(
      onTap: () => onTap(t),
      semanticLabel:
          'Train ${t.tripId}, leaves ${hhmm(t.departureTime)}, arrives ${hhmm(t.arrivalTime)}',
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            SizedBox(
              width: 76,
              child: Text(
                hhmm(t.departureTime),
                style: AppTheme.display(context, size: 20),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Arrives ${hhmm(t.arrivalTime)}',
                    style: AppTheme.body(
                      context,
                      size: 15,
                      weight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${durationLabel(t.departureTime, t.arrivalTime)} · Train ${t.tripId}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.body(context, size: 13, color: ns.muted),
                  ),
                ],
              ),
            ),
            if (live) ...[const LiveBadge(), const SizedBox(width: 8)],
            if (trailing != null)
              Text(
                trailing,
                style: AppTheme.body(context, size: 13, color: ns.label),
              ),
          ],
        ),
      ),
    );
  }
}
