import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/schedule_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/ns_widgets.dart';
import 'plan_screen.dart';

/// Starred journeys first, then recent ones from both services.
class SavedScreen extends StatelessWidget {
  const SavedScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.watch<ScheduleProvider>();
    final ns = context.ns;
    final saved = p.savedRoutes;
    final recent = p.recentSearches
        .where((r) => !saved.any((s) => s.id == r.id))
        .toList();

    final children = <Widget>[
      Text('Saved', style: AppTheme.display(context, size: 30)),
      const SizedBox(height: 4),
      Text(
        'Your usual trips, one tap away.',
        style: AppTheme.body(context, color: ns.muted),
      ),
      const SizedBox(height: 24),
      if (saved.isEmpty)
        Panel(
          child: Row(
            children: [
              Icon(Icons.star_outline_rounded, color: ns.signal),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Tap the star on a search result to keep that trip here.',
                  style: AppTheme.body(context, color: ns.muted),
                ),
              ),
            ],
          ),
        )
      else ...[
        Text('STARRED', style: AppTheme.overline(context)),
        const SizedBox(height: 10),
        for (final s in saved)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Dismissible(
              key: ValueKey('saved-${s.id}'),
              direction: DismissDirection.endToStart,
              background: Container(
                alignment: Alignment.centerRight,
                padding: const EdgeInsets.only(right: 24),
                decoration: BoxDecoration(
                  color: ns.danger.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(22),
                ),
                child: Icon(Icons.delete_outline_rounded, color: ns.danger),
              ),
              onDismissed: (_) =>
                  context.read<ScheduleProvider>().removeSaved(s),
              child: JourneyTile(
                item: s,
                icon: Icons.star_rounded,
                onTap: () {
                  context.read<ScheduleProvider>().executeRecentSearch(s);
                  PlanScreen.openResults(context);
                },
              ),
            ),
          ),
      ],
      if (recent.isNotEmpty) ...[
        const SizedBox(height: 20),
        Text('RECENT', style: AppTheme.overline(context)),
        const SizedBox(height: 10),
        for (final r in recent)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: JourneyTile(
              item: r,
              icon: Icons.history_rounded,
              onTap: () {
                context.read<ScheduleProvider>().executeRecentSearch(r);
                PlanScreen.openResults(context);
              },
            ),
          ),
      ],
    ];

    return ColoredBox(
      color: ns.ground,
      child: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 120),
          children: [
            for (var i = 0; i < children.length; i++)
              StaggerIn(index: i, child: children[i]),
          ],
        ),
      ),
    );
  }
}
