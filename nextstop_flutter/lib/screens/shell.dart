import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../widgets/ns_widgets.dart';
import 'live_map_screen.dart';
import 'plan_screen.dart';
import 'saved_screen.dart';

/// The three tabs: Plan, Live and Saved.
class Shell extends StatefulWidget {
  const Shell({super.key});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int _index = 0;
  // The map is heavy, so it is only built the first time Live is opened.
  final Set<int> _built = {0};

  void _go(int i) => setState(() {
    _index = i;
    _built.add(i);
  });

  @override
  Widget build(BuildContext context) {
    final pages = <Widget>[
      const PlanScreen(),
      _built.contains(1)
          ? LiveMapScreen(active: _index == 1)
          : const SizedBox.shrink(),
      _built.contains(2) ? const SavedScreen() : const SizedBox.shrink(),
    ];
    return Scaffold(
      extendBody: true,
      body: IndexedStack(index: _index, children: pages),
      bottomNavigationBar: _BottomBar(index: _index, onTap: _go),
    );
  }
}

class _BottomBar extends StatelessWidget {
  final int index;
  final ValueChanged<int> onTap;
  const _BottomBar({required this.index, required this.onTap});

  static const _items = [
    (Icons.alt_route_rounded, 'Plan'),
    (Icons.near_me_rounded, 'Live'),
    (Icons.star_rounded, 'Saved'),
  ];

  @override
  Widget build(BuildContext context) {
    final ns = context.ns;
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, bottom + 12),
      child: Container(
        height: 64,
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: ns.surface.withValues(alpha: 0.96),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: ns.border),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(
                alpha: context.isDark ? 0.4 : 0.08,
              ),
              blurRadius: 24,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: LayoutBuilder(
          builder: (context, box) {
            final w = box.maxWidth / _items.length;
            return Stack(
              children: [
                AnimatedPositioned(
                  duration: Motion.of(context, Motion.normal),
                  curve: Curves.easeOutBack,
                  left: w * index,
                  width: w,
                  top: 0,
                  bottom: 0,
                  child: Container(
                    decoration: BoxDecoration(
                      color: ns.signal.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(18),
                    ),
                  ),
                ),
                Row(
                  children: [
                    for (var i = 0; i < _items.length; i++)
                      Expanded(
                        child: Pressable(
                          onTap: () => onTap(i),
                          semanticLabel: _items[i].$2,
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  AnimatedScale(
                                    scale: i == index ? 1.1 : 1,
                                    duration: Motion.of(context, Motion.normal),
                                    child: Icon(
                                      _items[i].$1,
                                      size: 22,
                                      color: i == index ? ns.signal : ns.label,
                                    ),
                                  ),
                                  if (i == 1)
                                    const Positioned(
                                      right: -10,
                                      top: -8,
                                      child: LivePulse(size: 5),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 3),
                              Text(
                                _items[i].$2,
                                style: AppTheme.body(
                                  context,
                                  size: 11,
                                  weight: FontWeight.w700,
                                  color: i == index ? ns.signal : ns.label,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
