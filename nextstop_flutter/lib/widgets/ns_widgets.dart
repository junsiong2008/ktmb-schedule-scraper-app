import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';

/// Shrinks slightly while pressed, then springs back.
class Pressable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final double pressedScale;
  final BorderRadius? borderRadius;
  final String? semanticLabel;

  const Pressable({
    super.key,
    required this.child,
    this.onTap,
    this.pressedScale = 0.97,
    this.borderRadius,
    this.semanticLabel,
  });

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;

  void _set(bool v) {
    if (widget.onTap == null) return;
    setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: widget.onTap != null,
      label: widget.semanticLabel,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _set(true),
        onTapCancel: () => _set(false),
        onTapUp: (_) => _set(false),
        onTap: widget.onTap == null
            ? null
            : () {
                HapticFeedback.selectionClick();
                widget.onTap!();
              },
        child: AnimatedScale(
          scale: _down ? widget.pressedScale : 1,
          duration: Motion.of(context, Motion.fast),
          curve: Motion.curve,
          child: widget.child,
        ),
      ),
    );
  }
}

/// A mint dot that breathes every two seconds: "this is live".
class LivePulse extends StatefulWidget {
  final double size;
  final Color? color;
  const LivePulse({super.key, this.size = 8, this.color});

  @override
  State<LivePulse> createState() => _LivePulseState();
}

class _LivePulseState extends State<LivePulse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 2),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (Motion.reduced(context)) {
      _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.color ?? context.ns.live;
    final s = widget.size;
    return SizedBox(
      width: s * 2.4,
      height: s * 2.4,
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final t = Curves.easeOut.transform(_c.value);
          return Stack(
            alignment: Alignment.center,
            children: [
              Container(
                width: s + s * 1.4 * t,
                height: s + s * 1.4 * t,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: color.withValues(alpha: 0.45 * (1 - t)),
                ),
              ),
              Container(
                width: s,
                height: s,
                decoration: BoxDecoration(shape: BoxShape.circle, color: color),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// A small "LIVE" pill.
class LiveBadge extends StatelessWidget {
  final String label;
  const LiveBadge({super.key, this.label = 'LIVE'});

  @override
  Widget build(BuildContext context) {
    final ns = context.ns;
    return Container(
      padding: const EdgeInsets.fromLTRB(2, 2, 10, 2),
      decoration: BoxDecoration(
        color: ns.live.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: ns.live.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const LivePulse(size: 6),
          Text(
            label,
            style: AppTheme.overline(
              context,
              color: ns.live,
            ).copyWith(fontSize: 10, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}

/// Fades and slides a child in, delayed by its place in a list.
class StaggerIn extends StatelessWidget {
  final int index;
  final Widget child;
  const StaggerIn({super.key, required this.index, required this.child});

  @override
  Widget build(BuildContext context) {
    if (Motion.reduced(context)) return child;
    final delay = Motion.stagger.inMilliseconds * index.clamp(0, 10);
    final total = delay + Motion.normal.inMilliseconds;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: total),
      builder: (context, v, child) {
        final local = ((v * total - delay) / Motion.normal.inMilliseconds)
            .clamp(0.0, 1.0);
        final e = Motion.curve.transform(local);
        return Opacity(
          opacity: e,
          child: Transform.translate(
            offset: Offset(0, 14 * (1 - e)),
            child: child,
          ),
        );
      },
      child: child,
    );
  }
}

/// Grey placeholder with a light sweeping across it while data loads.
class Shimmer extends StatefulWidget {
  final double height;
  final double? width;
  final double radius;
  const Shimmer({
    super.key,
    required this.height,
    this.width,
    this.radius = 16,
  });

  @override
  State<Shimmer> createState() => _ShimmerState();
}

class _ShimmerState extends State<Shimmer> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1300),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ns = context.ns;
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final x = Motion.reduced(context) ? 0.5 : _c.value;
        return Container(
          height: widget.height,
          width: widget.width,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(widget.radius),
            gradient: LinearGradient(
              begin: Alignment(-1.5 + 3 * x - 0.6, 0),
              end: Alignment(-1.5 + 3 * x + 0.6, 0),
              colors: [ns.surface, ns.surface2, ns.surface],
            ),
          ),
        );
      },
    );
  }
}

/// The amber call to action used once per screen.
class SignalButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool busy;

  const SignalButton({
    super.key,
    required this.label,
    this.icon,
    this.onPressed,
    this.busy = false,
  });

  @override
  Widget build(BuildContext context) {
    final ns = context.ns;
    final enabled = onPressed != null && !busy;
    return Pressable(
      onTap: enabled ? onPressed : null,
      semanticLabel: label,
      child: AnimatedContainer(
        duration: Motion.of(context, Motion.normal),
        height: 56,
        decoration: BoxDecoration(
          color: enabled ? ns.signal : ns.surface2,
          borderRadius: BorderRadius.circular(18),
          boxShadow: enabled
              ? [
                  BoxShadow(
                    color: ns.signal.withValues(alpha: 0.28),
                    blurRadius: 24,
                    offset: const Offset(0, 8),
                  ),
                ]
              : null,
        ),
        alignment: Alignment.center,
        child: busy
            ? SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  strokeWidth: 2.4,
                  color: ns.onSignal,
                ),
              )
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) ...[
                    Icon(
                      icon,
                      size: 20,
                      color: enabled ? ns.onSignal : ns.label,
                    ),
                    const SizedBox(width: 8),
                  ],
                  Text(
                    label,
                    style: AppTheme.body(
                      context,
                      size: 16,
                      weight: FontWeight.w700,
                      color: enabled ? ns.onSignal : ns.label,
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

/// Selectable rounded chip.
class NsChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final Color? dot;
  final IconData? icon;

  const NsChip({
    super.key,
    required this.label,
    required this.selected,
    this.onTap,
    this.dot,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final ns = context.ns;
    return Pressable(
      onTap: onTap,
      semanticLabel: label,
      child: AnimatedContainer(
        duration: Motion.of(context, Motion.fast),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: selected ? ns.text : ns.surface,
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: selected ? ns.text : ns.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (dot != null) ...[
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
              ),
              const SizedBox(width: 8),
            ],
            if (icon != null) ...[
              Icon(icon, size: 15, color: selected ? ns.ground : ns.muted),
              const SizedBox(width: 6),
            ],
            Text(
              label,
              style: AppTheme.body(
                context,
                size: 13,
                weight: FontWeight.w600,
                color: selected ? ns.ground : ns.text,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Text whose characters flip in from above when they change, like a
/// station departure board.
class FlipText extends StatelessWidget {
  final String text;
  final TextStyle style;
  const FlipText(this.text, {super.key, required this.style});

  @override
  Widget build(BuildContext context) {
    final d = Motion.of(context, const Duration(milliseconds: 320));
    return Semantics(
      label: text,
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < text.length; i++)
            ClipRect(
              child: AnimatedSwitcher(
                duration: d,
                switchInCurve: Curves.easeOutBack,
                switchOutCurve: Curves.easeIn,
                transitionBuilder: (child, anim) {
                  final incoming = child.key == ValueKey('$i${text[i]}');
                  final offset = Tween<Offset>(
                    begin: Offset(0, incoming ? -0.7 : 0.7),
                    end: Offset.zero,
                  ).animate(anim);
                  return SlideTransition(
                    position: offset,
                    child: FadeTransition(opacity: anim, child: child),
                  );
                },
                child: Text(
                  text[i],
                  key: ValueKey('$i${text[i]}'),
                  style: style,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Coloured dot standing for a train line.
class LineDot extends StatelessWidget {
  final Color color;
  final double size;
  const LineDot({super.key, required this.color, this.size = 10});

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: color,
      shape: BoxShape.circle,
      boxShadow: [
        BoxShadow(color: color.withValues(alpha: 0.5), blurRadius: 6),
      ],
    ),
  );
}

/// Rounded panel used for most cards.
class Panel extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? color;
  const Panel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final ns = context.ns;
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: color ?? ns.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: ns.border),
      ),
      child: child,
    );
  }
}

/// Friendly empty or error state.
class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? body;
  final Widget? action;
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.body,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    final ns = context.ns;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 40),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: ns.surface2,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Icon(icon, color: ns.muted, size: 30),
          ),
          const SizedBox(height: 16),
          Text(
            title,
            textAlign: TextAlign.center,
            style: AppTheme.display(context, size: 18),
          ),
          if (body != null) ...[
            const SizedBox(height: 6),
            Text(
              body!,
              textAlign: TextAlign.center,
              style: AppTheme.body(
                context,
                color: ns.muted,
                weight: FontWeight.w400,
              ),
            ),
          ],
          if (action != null) ...[const SizedBox(height: 16), action!],
        ],
      ),
    );
  }
}
