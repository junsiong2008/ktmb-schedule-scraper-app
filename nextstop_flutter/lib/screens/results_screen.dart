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
    if (live == null) return;
    Navigator.pushNamed(
      context,
      '/trip_tracker',
      arguments: {'tripId': live, 'gtfsRouteId': trip.gtfsRouteId},
    );
  }

  void _map(ScheduleProvider p, TripSearchResult trip) {
    final live = p.getLiveTripId(trip.tripId);
    if (live == null) return;
    Navigator.pushNamed(context, '/live', arguments: live);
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
            onMap: () => _map(p, next),
          )
        else
          const EmptyState(
            icon: Icons.nightlight_round,
            title: 'No more trains today',
            body: 'The trains that already left are below.',
          ),
        if (later.isNotEmpty) ...[
          const SizedBox(height: 26),
          Text('LATER', style: AppTheme.overline(context)),
          const SizedBox(height: 10),
          for (final t in later)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _TripRow(
                trip: t,
                live: p.getLiveTripId(t.tripId) != null,
                onTap: () => _track(p, t),
              ),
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
                ? Column(
                    children: [
                      for (final t in earlier.reversed)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Opacity(
                            opacity: 0.55,
                            child: _TripRow(
                              trip: t,
                              live: p.getLiveTripId(t.tripId) != null,
                              onTap: () => _track(p, t),
                            ),
                          ),
                        ),
                    ],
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
          const SizedBox(width: 4),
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
  final VoidCallback onMap;

  const _NextTrainCard({
    required this.trip,
    required this.now,
    required this.isToday,
    required this.dayText,
    required this.live,
    required this.onTrack,
    required this.onMap,
  });

  /// "in 12 min" style countdown for today's train.
  String _countdown() {
    final dep = minutesOf(trip.departureTime);
    if (dep == null) return '';
    final secsLeft =
        dep * 60 - (now.hour * 3600 + now.minute * 60 + now.second);
    if (secsLeft <= 0) return 'Now';
    final m = (secsLeft / 60).ceil();
    if (m < 60) return '$m min';
    return '${m ~/ 60}h ${(m % 60).toString().padLeft(2, '0')}m';
  }

  @override
  Widget build(BuildContext context) {
    final ns = context.ns;
    final color = LineColors.forName(trip.routeLongName);
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.alphaBlend(color.withValues(alpha: 0.16), ns.surface),
            ns.surface,
          ],
        ),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('NEXT TRAIN', style: AppTheme.overline(context)),
              const Spacer(),
              if (live) const LiveBadge(),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                hhmm(trip.departureTime),
                style: AppTheme.display(context, size: 52),
              ),
              const SizedBox(width: 12),
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: isToday
                    ? FlipText(
                        _countdown(),
                        style: AppTheme.display(
                          context,
                          size: 20,
                          color: ns.signal,
                        ),
                      )
                    : Text(
                        dayText,
                        style: AppTheme.display(
                          context,
                          size: 18,
                          color: ns.signal,
                        ),
                      ),
              ),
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
                  style: AppTheme.body(context, weight: FontWeight.w600),
                ),
              ),
              Hero(
                tag: 'train-${trip.tripId}',
                child: _TrainNumber(number: trip.tripId),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              _Fact(label: 'ARRIVES', value: hhmm(trip.arrivalTime)),
              const SizedBox(width: 24),
              _Fact(
                label: 'TAKES',
                value: durationLabel(trip.departureTime, trip.arrivalTime),
              ),
            ],
          ),
          if (live) ...[
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: SignalButton(
                    label: 'Track live',
                    icon: Icons.near_me_rounded,
                    onPressed: onTrack,
                  ),
                ),
                const SizedBox(width: 10),
                Pressable(
                  onTap: onMap,
                  semanticLabel: 'Show on map',
                  child: Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(
                      color: ns.surface2,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: ns.borderStrong),
                    ),
                    child: Icon(Icons.map_rounded, color: ns.text),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _Fact extends StatelessWidget {
  final String label;
  final String value;
  const _Fact({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: AppTheme.overline(context)),
        const SizedBox(height: 2),
        Text(value, style: AppTheme.display(context, size: 18)),
      ],
    );
  }
}

class _TrainNumber extends StatelessWidget {
  final String number;
  const _TrainNumber({required this.number});

  @override
  Widget build(BuildContext context) {
    final ns = context.ns;
    return Material(
      type: MaterialType.transparency,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: ns.surface2,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          number,
          style: AppTheme.display(context, size: 13, color: ns.muted),
        ),
      ),
    );
  }
}

class _TripRow extends StatelessWidget {
  final TripSearchResult trip;
  final bool live;
  final VoidCallback onTap;

  const _TripRow({required this.trip, required this.live, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final ns = context.ns;
    final color = LineColors.forName(trip.routeLongName);
    return Pressable(
      onTap: live ? onTap : null,
      semanticLabel:
          'Train ${trip.tripId}, leaves ${hhmm(trip.departureTime)}, arrives ${hhmm(trip.arrivalTime)}',
      child: Panel(
        padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
        child: Row(
          children: [
            Container(
              width: 4,
              height: 40,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        hhmm(trip.departureTime),
                        style: AppTheme.display(context, size: 20),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Icon(
                          Icons.arrow_forward_rounded,
                          size: 14,
                          color: ns.label,
                        ),
                      ),
                      Text(
                        hhmm(trip.arrivalTime),
                        style: AppTheme.display(
                          context,
                          size: 20,
                          weight: FontWeight.w500,
                          color: ns.muted,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${durationLabel(trip.departureTime, trip.arrivalTime)} · '
                    'Train ${trip.tripId} · to ${titleCase(trip.tripHeadsign)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.body(context, size: 12, color: ns.label),
                  ),
                ],
              ),
            ),
            if (live) ...[
              const LiveBadge(),
              const SizedBox(width: 2),
              Icon(Icons.chevron_right_rounded, color: ns.label),
            ],
          ],
        ),
      ),
    );
  }
}
