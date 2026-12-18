import 'package:flutter/material.dart';

import '../models/models.dart';
import '../theme/app_theme.dart';
import 'ns_widgets.dart';

/// Bottom sheet for choosing a station, with search and an A to Z list.
/// Returns the chosen station id, or null when dismissed.
Future<String?> showStationSheet(
  BuildContext context, {
  required String title,
  required List<Station> stations,
  String? selectedId,
  String? disabledId,
  bool loading = false,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (context) => _StationSheet(
      title: title,
      stations: stations,
      selectedId: selectedId,
      disabledId: disabledId,
      loading: loading,
    ),
  );
}

class _StationSheet extends StatefulWidget {
  final String title;
  final List<Station> stations;
  final String? selectedId;
  final String? disabledId;
  final bool loading;

  const _StationSheet({
    required this.title,
    required this.stations,
    required this.selectedId,
    required this.disabledId,
    required this.loading,
  });

  @override
  State<_StationSheet> createState() => _StationSheetState();
}

class _StationSheetState extends State<_StationSheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final ns = context.ns;
    final q = _query.trim().toLowerCase();
    final list =
        widget.stations
            .where((s) => q.isEmpty || s.stationName.toLowerCase().contains(q))
            .toList()
          ..sort((a, b) => a.stationName.compareTo(b.stationName));

    // Build rows with a letter header before each new initial.
    final rows = <Widget>[];
    String? letter;
    var i = 0;
    for (final s in list) {
      final first = s.stationName.isEmpty
          ? '#'
          : s.stationName[0].toUpperCase();
      if (q.isEmpty && first != letter) {
        letter = first;
        rows.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 6),
            child: Text(first, style: AppTheme.overline(context)),
          ),
        );
      }
      rows.add(
        StaggerIn(
          index: i++,
          child: _StationRow(
            station: s,
            selected: s.stationId == widget.selectedId,
            disabled: s.stationId == widget.disabledId,
          ),
        ),
      );
    }

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      builder: (context, controller) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    widget.title,
                    style: AppTheme.display(context, size: 22),
                  ),
                ),
                Text(
                  '${widget.stations.length} stations',
                  style: AppTheme.body(context, size: 12, color: ns.label),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: TextField(
              autofocus: false,
              onChanged: (v) => setState(() => _query = v),
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: 'Search stations',
                prefixIcon: Icon(Icons.search_rounded, color: ns.label),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: widget.loading && widget.stations.isEmpty
                ? ListView(
                    controller: controller,
                    padding: const EdgeInsets.all(20),
                    children: [
                      for (var k = 0; k < 8; k++)
                        const Padding(
                          padding: EdgeInsets.only(bottom: 10),
                          child: Shimmer(height: 52),
                        ),
                    ],
                  )
                : list.isEmpty
                ? ListView(
                    controller: controller,
                    children: const [
                      EmptyState(
                        icon: Icons.search_off_rounded,
                        title: 'No station by that name',
                        body: 'Try a shorter part of the name.',
                      ),
                    ],
                  )
                : ListView(
                    controller: controller,
                    padding: const EdgeInsets.only(bottom: 32),
                    children: rows,
                  ),
          ),
        ],
      ),
    );
  }
}

class _StationRow extends StatelessWidget {
  final Station station;
  final bool selected;
  final bool disabled;

  const _StationRow({
    required this.station,
    required this.selected,
    required this.disabled,
  });

  @override
  Widget build(BuildContext context) {
    final ns = context.ns;
    return Opacity(
      opacity: disabled ? 0.4 : 1,
      child: InkWell(
        onTap: disabled
            ? null
            : () => Navigator.pop(context, station.stationId),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          child: Row(
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: selected ? ns.signal : Colors.transparent,
                  border: Border.all(
                    color: selected ? ns.signal : ns.borderStrong,
                    width: 2,
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Text(
                  station.stationName,
                  style: AppTheme.body(
                    context,
                    size: 15,
                    weight: selected ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ),
              if (selected)
                Icon(Icons.check_rounded, color: ns.signal, size: 20),
              if (disabled)
                Text(
                  'Other end',
                  style: AppTheme.body(context, size: 12, color: ns.label),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
