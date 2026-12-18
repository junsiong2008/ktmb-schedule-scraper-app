import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/models.dart';
import '../providers/schedule_provider.dart';
import '../providers/theme_provider.dart';
import '../theme/app_theme.dart';
import '../utils/format.dart';
import '../widgets/ns_widgets.dart';
import '../widgets/station_sheet.dart';
import 'results_screen.dart';

class PlanScreen extends StatelessWidget {
  const PlanScreen({super.key});

  static Future<void> openResults(BuildContext context) {
    return Navigator.of(context).push(
      PageRouteBuilder(
        transitionDuration: Motion.of(context, Motion.slow),
        reverseTransitionDuration: Motion.of(context, Motion.normal),
        pageBuilder: (_, _, _) => const ResultsScreen(),
        transitionsBuilder: (context, anim, _, child) {
          final curved = CurvedAnimation(parent: anim, curve: Motion.curve);
          return FadeTransition(
            opacity: curved,
            child: SlideTransition(
              position: Tween(
                begin: const Offset(0, 0.04),
                end: Offset.zero,
              ).animate(curved),
              child: child,
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.watch<ScheduleProvider>();
    final ns = context.ns;
    final recents = p.filteredRecentSearches;

    final sections = <Widget>[
      const _Header(),
      const SizedBox(height: 20),
      _ServiceToggle(
        value: p.serviceType,
        onChanged: (v) => context.read<ScheduleProvider>().setServiceType(v),
      ),
      if (p.availableRoutes.length > 1) ...[
        const SizedBox(height: 16),
        _LineChips(provider: p),
      ],
      const SizedBox(height: 16),
      const _JourneyCard(),
      const SizedBox(height: 16),
      const _WhenRow(),
      const SizedBox(height: 20),
      SignalButton(
        label: 'Find trains',
        icon: Icons.arrow_forward_rounded,
        busy: p.loading,
        onPressed:
            p.originId.isEmpty ||
                p.destinationId.isEmpty ||
                p.originId == p.destinationId
            ? null
            : () {
                context.read<ScheduleProvider>().search();
                openResults(context);
              },
      ),
      if (recents.isNotEmpty) ...[
        const SizedBox(height: 28),
        Text('RECENT TRIPS', style: AppTheme.overline(context)),
        const SizedBox(height: 10),
        for (var i = 0; i < recents.length; i++)
          StaggerIn(
            index: i,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: JourneyTile(
                item: recents[i],
                icon: Icons.history_rounded,
                onTap: () {
                  context.read<ScheduleProvider>().executeRecentSearch(
                    recents[i],
                  );
                  openResults(context);
                },
              ),
            ),
          ),
      ],
    ];

    return ColoredBox(
      color: ns.ground,
      child: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 120),
          children: [
            for (var i = 0; i < sections.length; i++)
              StaggerIn(index: i, child: sections[i]),
          ],
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header();

  String _greeting() {
    final h = ScheduleProvider.nowMy().hour;
    if (h < 12) return 'Good morning';
    if (h < 18) return 'Good afternoon';
    return 'Good evening';
  }

  @override
  Widget build(BuildContext context) {
    final ns = context.ns;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_greeting(), style: AppTheme.body(context, color: ns.muted)),
              const SizedBox(height: 4),
              Text(
                'Where to today?',
                style: AppTheme.display(context, size: 30),
              ),
            ],
          ),
        ),
        const _MenuButton(),
      ],
    );
  }
}

class _MenuButton extends StatelessWidget {
  const _MenuButton();

  @override
  Widget build(BuildContext context) {
    final ns = context.ns;
    final theme = context.watch<ThemeProvider>();
    return PopupMenuButton<String>(
      tooltip: 'More',
      color: ns.surface2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      icon: Container(
        width: 42,
        height: 42,
        decoration: BoxDecoration(
          color: ns.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: ns.border),
        ),
        child: Icon(Icons.more_horiz_rounded, color: ns.text),
      ),
      onSelected: (v) async {
        if (v == 'theme') context.read<ThemeProvider>().toggle();
        if (v == 'privacy') {
          await launchUrl(
            Uri.parse('https://next-stop-f4cd4.web.app'),
            mode: LaunchMode.externalApplication,
          );
        }
      },
      itemBuilder: (context) => [
        PopupMenuItem(
          value: 'theme',
          child: Row(
            children: [
              Icon(
                theme.isDark
                    ? Icons.light_mode_rounded
                    : Icons.dark_mode_rounded,
                size: 20,
                color: ns.text,
              ),
              const SizedBox(width: 12),
              Text(theme.isDark ? 'Light mode' : 'Dark mode'),
            ],
          ),
        ),
        PopupMenuItem(
          value: 'privacy',
          child: Row(
            children: [
              Icon(Icons.privacy_tip_outlined, size: 20, color: ns.text),
              const SizedBox(width: 12),
              const Text('Privacy policy'),
            ],
          ),
        ),
      ],
    );
  }
}

/// Komuter / ETS switch with a sliding pill.
class _ServiceToggle extends StatelessWidget {
  final String value;
  final ValueChanged<String> onChanged;
  const _ServiceToggle({required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final ns = context.ns;
    const options = ['Komuter', 'ETS'];
    final index = options.indexOf(value).clamp(0, 1);
    return Container(
      height: 48,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: ns.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: ns.border),
      ),
      child: LayoutBuilder(
        builder: (context, box) {
          final w = box.maxWidth / options.length;
          return Stack(
            children: [
              AnimatedPositioned(
                duration: Motion.of(context, Motion.normal),
                curve: Motion.curve,
                left: w * index,
                top: 0,
                bottom: 0,
                width: w,
                child: Container(
                  decoration: BoxDecoration(
                    color: ns.surface2,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: ns.borderStrong),
                  ),
                ),
              ),
              Row(
                children: [
                  for (final o in options)
                    Expanded(
                      child: Pressable(
                        onTap: () => onChanged(o),
                        semanticLabel: o,
                        child: Center(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                o == 'ETS'
                                    ? Icons.speed_rounded
                                    : Icons.train_rounded,
                                size: 17,
                                color: o == value ? ns.text : ns.label,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                o,
                                style: AppTheme.body(
                                  context,
                                  weight: FontWeight.w700,
                                  color: o == value ? ns.text : ns.label,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

class _LineChips extends StatelessWidget {
  final ScheduleProvider provider;
  const _LineChips({required this.provider});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 40,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: provider.availableRoutes.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final r = provider.availableRoutes[i];
          return NsChip(
            label: routeLabel(r.routeLongName),
            dot: LineColors.forName(r.routeLongName),
            selected: r.routeId == provider.selectedRouteId,
            onTap: () =>
                context.read<ScheduleProvider>().setSelectedRoute(r.routeId),
          );
        },
      ),
    );
  }
}

/// From and To, with the swap button between them.
class _JourneyCard extends StatefulWidget {
  const _JourneyCard();

  @override
  State<_JourneyCard> createState() => _JourneyCardState();
}

class _JourneyCardState extends State<_JourneyCard> {
  double _turns = 0;

  Future<void> _pick(bool origin) async {
    final p = context.read<ScheduleProvider>();
    final id = await showStationSheet(
      context,
      title: origin ? 'Leaving from' : 'Going to',
      stations: p.stations,
      selectedId: origin ? p.originId : p.destinationId,
      disabledId: origin ? p.destinationId : p.originId,
      loading: p.stationLoading,
    );
    if (id == null || !mounted) return;
    origin ? p.setOrigin(id) : p.setDestination(id);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.watch<ScheduleProvider>();
    final ns = context.ns;
    String name(String id) {
      if (id.isEmpty) return '';
      final n = p.stationName(id);
      return titleCase(n.isEmpty ? id : n);
    }

    return Panel(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Stack(
        alignment: Alignment.centerRight,
        children: [
          Column(
            children: [
              _StationRow(
                label: 'FROM',
                value: name(p.originId),
                placeholder: p.stationLoading
                    ? 'Loading stations…'
                    : 'Choose a station',
                marker: _Marker.hollow,
                onTap: () => _pick(true),
              ),
              Padding(
                padding: const EdgeInsets.only(left: 44, right: 72),
                child: Divider(color: ns.border),
              ),
              _StationRow(
                label: 'TO',
                value: name(p.destinationId),
                placeholder: 'Choose a station',
                marker: _Marker.filled,
                onTap: () => _pick(false),
              ),
            ],
          ),
          Positioned(
            right: 16,
            child: Pressable(
              semanticLabel: 'Swap stations',
              onTap: () {
                setState(() => _turns += 0.5);
                context.read<ScheduleProvider>().swapStations();
              },
              child: AnimatedRotation(
                turns: _turns,
                duration: Motion.of(context, Motion.slow),
                curve: Curves.easeInOutBack,
                child: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: ns.surface2,
                    shape: BoxShape.circle,
                    border: Border.all(color: ns.borderStrong),
                  ),
                  child: Icon(Icons.swap_vert_rounded, color: ns.signal),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

enum _Marker { hollow, filled }

class _StationRow extends StatelessWidget {
  final String label;
  final String value;
  final String placeholder;
  final _Marker marker;
  final VoidCallback onTap;

  const _StationRow({
    required this.label,
    required this.value,
    required this.placeholder,
    required this.marker,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final ns = context.ns;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 76, 12),
        child: Row(
          children: [
            Container(
              width: 14,
              height: 14,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: marker == _Marker.filled
                    ? ns.signal
                    : Colors.transparent,
                border: Border.all(color: ns.signal, width: 2.5),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: AppTheme.overline(context)),
                  const SizedBox(height: 3),
                  AnimatedSwitcher(
                    duration: Motion.of(context, Motion.normal),
                    transitionBuilder: (c, a) => FadeTransition(
                      opacity: a,
                      child: SlideTransition(
                        position: Tween(
                          begin: const Offset(0, 0.3),
                          end: Offset.zero,
                        ).animate(a),
                        child: c,
                      ),
                    ),
                    layoutBuilder: (cur, prev) => Stack(
                      alignment: Alignment.centerLeft,
                      children: [...prev, ?cur],
                    ),
                    child: Text(
                      value.isEmpty ? placeholder : value,
                      key: ValueKey(value),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.display(
                        context,
                        size: 19,
                        weight: value.isEmpty
                            ? FontWeight.w500
                            : FontWeight.w700,
                        color: value.isEmpty ? ns.label : ns.text,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WhenRow extends StatelessWidget {
  const _WhenRow();

  Future<void> _pickDate(BuildContext context) async {
    final p = context.read<ScheduleProvider>();
    final today = parseYmd(p.todayStr) ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: parseYmd(p.date) ?? today,
      firstDate: today,
      lastDate: today.add(const Duration(days: 365)),
    );
    if (picked != null) p.setDate(ymd(picked));
  }

  Future<void> _pickTime(BuildContext context) async {
    final p = context.read<ScheduleProvider>();
    final now = ScheduleProvider.nowMy();
    TimeOfDay initial = TimeOfDay(hour: now.hour, minute: now.minute);
    final parts = p.time.split(':');
    if (parts.length >= 2) {
      initial = TimeOfDay(
        hour: int.tryParse(parts[0]) ?? now.hour,
        minute: int.tryParse(parts[1]) ?? now.minute,
      );
    }
    final picked = await showTimePicker(context: context, initialTime: initial);
    if (picked != null) {
      p.setTime(
        '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.watch<ScheduleProvider>();
    final today = parseYmd(p.todayStr) ?? DateTime.now();
    final tomorrow = ymd(today.add(const Duration(days: 1)));
    final isToday = p.date == p.todayStr;
    final isTomorrow = p.date == tomorrow;
    final other = !isToday && !isTomorrow;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('WHEN', style: AppTheme.overline(context)),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            NsChip(
              label: 'Today',
              selected: isToday,
              onTap: () => context.read<ScheduleProvider>().setDate(p.todayStr),
            ),
            NsChip(
              label: 'Tomorrow',
              selected: isTomorrow,
              onTap: () => context.read<ScheduleProvider>().setDate(tomorrow),
            ),
            NsChip(
              label: other ? dayLabel(p.date, p.todayStr) : 'Pick a date',
              icon: Icons.calendar_today_rounded,
              selected: other,
              onTap: () => _pickDate(context),
            ),
            NsChip(
              label: p.time.isEmpty ? 'Any time' : 'After ${p.time}',
              icon: Icons.schedule_rounded,
              selected: p.time.isNotEmpty,
              onTap: () => _pickTime(context),
            ),
            if (p.time.isNotEmpty)
              NsChip(
                label: 'Show all day',
                selected: false,
                onTap: () => context.read<ScheduleProvider>().setTime(''),
              ),
          ],
        ),
      ],
    );
  }
}

/// A saved or recent journey row.
class JourneyTile extends StatelessWidget {
  final RecentSearch item;
  final IconData icon;
  final VoidCallback onTap;
  final Widget? trailing;

  const JourneyTile({
    super.key,
    required this.item,
    required this.icon,
    required this.onTap,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final ns = context.ns;
    return Pressable(
      onTap: onTap,
      semanticLabel:
          '${item.originName} to ${item.destinationName}, ${item.serviceType}',
      child: Panel(
        padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: ns.surface2,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, size: 18, color: ns.muted),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${titleCase(item.originName)} → ${titleCase(item.destinationName)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.body(
                      context,
                      size: 15,
                      weight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    item.serviceType,
                    style: AppTheme.body(context, size: 12, color: ns.label),
                  ),
                ],
              ),
            ),
            trailing ?? Icon(Icons.chevron_right_rounded, color: ns.label),
          ],
        ),
      ),
    );
  }
}
