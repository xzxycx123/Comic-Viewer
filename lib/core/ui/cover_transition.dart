import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/cupertino.dart'
    show CupertinoPageTransition, CupertinoRouteTransitionMixin;
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../theme/app_colors.dart';
import '../theme/app_typography.dart';
import 'glass/app_glass.dart';

const _coverDuration = Duration(milliseconds: 480);
const _cascadeMs = 800;
const _firstStepMs = 180;

/// A tag belongs to one mounted card, even when several rails show the same work.
class CoverLink extends StatefulWidget {
  const CoverLink({
    super.key,
    required this.location,
    required this.image,
    required this.title,
    required this.author,
    required this.builder,
    this.radius = const BorderRadius.all(Radius.circular(AppColors.radiusCard)),
  });

  final String location;
  final Widget image;
  final String title;
  final String author;
  final BorderRadius radius;
  final Widget Function(Widget image, VoidCallback open) builder;

  @override
  State<CoverLink> createState() => _CoverLinkState();
}

class _CoverLinkState extends State<CoverLink> {
  final _tag = Object();
  bool _opening = false;

  @override
  Widget build(BuildContext context) {
    final preview = _Preview(
      tag: (_tag, widget.location),
      image: widget.image,
      radius: widget.radius,
      title: widget.title,
      author: widget.author,
    );
    final reduced = AppGlassTheme.of(context).reduceMotion;
    final image = ClipRRect(borderRadius: widget.radius, child: widget.image);
    return widget.builder(
      reduced ? image : preview.hero(image),
      () async {
        if (!mounted || _opening || widget.location != preview.location) return;
        _opening = true;
        FocusManager.instance.primaryFocus?.unfocus();
        try {
          await context.push<void>(
            widget.location,
            extra: reduced ? null : preview,
          );
        } finally {
          _opening = false;
        }
      },
    );
  }
}

/// Start the stagger once the response arrives. A late response skips the
/// initial wait for the cover, and lazily built rows see the finished clock.
class DetailCascade extends StatefulWidget {
  const DetailCascade({super.key, required this.child});
  final Widget child;

  @override
  State<DetailCascade> createState() => _DetailCascadeState();
}

class _DetailCascadeState extends State<DetailCascade>
    with SingleTickerProviderStateMixin {
  late final _clock = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: _cascadeMs),
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (_Preview.of(context) == null ||
        AppGlassTheme.of(context).reduceMotion) {
      _clock.value = 1;
    } else {
      final elapsed = ModalRoute.of(context)!.animation!.value *
          _coverDuration.inMilliseconds;
      _clock.forward(from: math.min(elapsed, _firstStepMs) / _cascadeMs);
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _Timeline(clock: _clock, child: widget.child);
}

class _Timeline extends InheritedWidget {
  const _Timeline({required this.clock, required super.child});
  final Animation<double> clock;

  @override
  bool updateShouldNotify(_Timeline oldWidget) => clock != oldWidget.clock;
}

class DetailStep extends StatelessWidget {
  const DetailStep({super.key, required this.index, required this.child});
  final int index;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final clock =
        context.dependOnInheritedWidgetOfExactType<_Timeline>()?.clock;
    if (clock == null) return child;
    final start = _firstStepMs + math.min(index, 6) * 60;
    final progress = clock.drive(
      CurveTween(
        curve: Interval(
          start / _cascadeMs,
          (start + 260) / _cascadeMs,
          curve: Curves.easeOutCubic,
        ),
      ),
    );
    return AnimatedBuilder(
      animation: progress,
      child: child,
      builder: (context, child) => IgnorePointer(
        ignoring: progress.value == 0,
        child: Opacity(
          opacity: progress.value,
          child: Transform.translate(
            offset: Offset(0, 22 * (1 - progress.value)),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Draw a transient highlight along the stats panel as the counts settle.
class DetailTrace extends StatelessWidget {
  const DetailTrace({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final clock =
        context.dependOnInheritedWidgetOfExactType<_Timeline>()?.clock;
    if (clock == null) return child;
    return CustomPaint(
      foregroundPainter:
          _TracePainter(clock, Theme.of(context).colorScheme.primary),
      child: child,
    );
  }
}

class _TracePainter extends CustomPainter {
  _TracePainter(this.clock, this.color) : super(repaint: clock);
  final Animation<double> clock;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final t = const Interval(.38, .96).transform(clock.value);
    if (t <= 0 || t >= 1 || size.isEmpty) return;
    final radius = math.min(AppColors.radiusCard, size.shortestSide / 2);
    final rect = (Offset.zero & size).deflate(.75);
    final edge = RRect.fromRectAndRadius(rect, Radius.circular(radius));
    final x = size.width * Curves.easeInOutCubic.transform(t);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..shader = LinearGradient(
        colors: [
          color.withValues(alpha: 0),
          color.withValues(alpha: .7 * math.sin(math.pi * t)),
        ],
      ).createShader(
        Rect.fromLTWH(x - size.width * .65, 0, size.width * .65, size.height),
      );
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, 0, x, size.height));
    canvas.drawRRect(edge, paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_TracePainter oldDelegate) =>
      oldDelegate.clock != clock || oldDelegate.color != color;
}

class DetailCount extends StatelessWidget {
  const DetailCount(this.value, {super.key, required this.style});
  final String value;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final clock =
        context.dependOnInheritedWidgetOfExactType<_Timeline>()?.clock;
    final suffix = value.endsWith('万') ? '万' : '';
    final number =
        double.tryParse(value.substring(0, value.length - suffix.length));
    if (number == null || clock == null || clock.isCompleted) {
      return Text(value, style: style);
    }
    return Semantics(
      label: value,
      excludeSemantics: true,
      child: AnimatedBuilder(
        animation: clock,
        builder: (context, _) {
          final t = const Interval(.32, .92, curve: Curves.easeOutCubic)
              .transform(clock.value);
          if (t == 1) return Text(value, style: style);
          final count =
              (number * t).toStringAsFixed(value.contains('.') ? 1 : 0);
          return Text('$count$suffix', style: style);
        },
      ),
    );
  }
}

class _Preview {
  const _Preview({
    required this.tag,
    required this.image,
    required this.radius,
    required this.title,
    required this.author,
  });

  final (Object, String) tag;
  String get location => tag.$2;
  final Widget image;
  final BorderRadius radius;
  final String title;
  final String author;

  static _Preview? of(BuildContext context) {
    final args = ModalRoute.settingsOf(context)?.arguments;
    return args is _Preview ? args : null;
  }

  static const destinationRadius = BorderRadius.all(Radius.circular(12));

  Widget hero(Widget child, {Key? key}) => Hero(
        key: key,
        tag: tag,
        transitionOnUserGestures: true,
        curve: const Interval(.04, .94, curve: Cubic(.22, .78, .22, 1)),
        createRectTween: (begin, end) => RectTween(begin: begin, end: end),
        flightShuttleBuilder: (_, animation, direction, from, to) =>
            AnimatedBuilder(
          key: const ValueKey('cover-flight'),
          animation: animation,
          child: image,
          builder: (context, child) {
            final t = animation.value;
            final lift = math.sin(math.pi * t);
            final corners = BorderRadius.lerp(radius, destinationRadius, t)!;
            return DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: corners,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: .22 * lift),
                    blurRadius: 22 * lift,
                    offset: Offset(0, 8 * lift),
                  ),
                ],
              ),
              child: ClipRRect(borderRadius: corners, child: child),
            );
          },
        ),
        child: child,
      );
}

/// Only card pushes have an origin. Keep normal navigation for links and IDs.
Page<void> coverDetailPage(GoRouterState state, Widget child) {
  final preview = state.extra;
  if (preview is! _Preview) {
    return MaterialPage<void>(key: state.pageKey, child: child);
  }
  return CustomTransitionPage<void>(
    key: state.pageKey,
    arguments: preview,
    transitionDuration: _coverDuration,
    reverseTransitionDuration: const Duration(milliseconds: 340),
    transitionsBuilder: (context, animation, secondary, child) {
      // Retain the native interactive edge gesture without its horizontal slide.
      if (context.isLiquidGlass) {
        final transition = CupertinoRouteTransitionMixin.buildPageTransitions(
          ModalRoute.of(context)! as PageRoute,
          context,
          animation,
          secondary,
          child,
        );
        if (transition is CupertinoPageTransition) child = transition.child;
      }
      return AnimatedBuilder(
        animation: animation,
        child: child,
        builder: (context, child) {
          final t = animation.value;
          return Stack(
            fit: StackFit.expand,
            children: [
              ColoredBox(
                color: Theme.of(context).colorScheme.surface.withValues(
                      alpha: const Interval(0, .52, curve: Curves.easeOut)
                          .transform(t),
                    ),
              ),
              Opacity(
                opacity: const Interval(.14, .85, curve: Curves.easeOutCubic)
                    .transform(t),
                child: child,
              ),
            ],
          );
        },
      );
    },
    child: child,
  );
}

/// The loading and loaded slivers share geometry and the same Hero state.
class DetailCoverHeader extends StatelessWidget {
  const DetailCoverHeader({
    super.key,
    required this.background,
    required this.cover,
    required this.title,
    required this.author,
    this.blur = 24,
  });

  final Widget background;
  final Widget cover;
  final String title;
  final Widget author;
  final double blur;

  static Widget? previewImageOf(BuildContext context) =>
      _Preview.of(context)?.image;

  static Widget loading(
    BuildContext context, {
    required double expandedHeight,
    required Widget leading,
    required Widget title,
    required Widget body,
    required Widget fallback,
  }) {
    final preview = _Preview.of(context);
    if (preview == null) return fallback;
    return AppGlassPage(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            pinned: true,
            expandedHeight: expandedHeight,
            leading: leading,
            title: title,
            titleSpacing: 4,
            flexibleSpace: FlexibleSpaceBar(
              background: DetailCoverHeader(
                background: preview.image,
                cover: preview.image,
                title: preview.title,
                author: Text(
                  '作者：${preview.author}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.caption.copyWith(color: Colors.white70),
                ),
              ),
            ),
          ),
          SliverFillRemaining(hasScrollBody: false, child: body),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final preview = _Preview.of(context);
    final space =
        context.dependOnInheritedWidgetOfExactType<FlexibleSpaceBarSettings>();
    final thumbnail = ClipRRect(
      borderRadius: _Preview.destinationRadius,
      child: cover,
    );
    final animation = ModalRoute.of(context)?.animation;
    Widget metadata = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: AppTypography.title.copyWith(color: Colors.white),
        ),
        const SizedBox(height: 6),
        author,
      ],
    );
    if (preview != null && animation != null) {
      final progress = animation.drive(
        CurveTween(curve: const Interval(.32, .95, curve: Curves.easeOutCubic)),
      );
      metadata = FadeTransition(
        opacity: progress,
        child: SlideTransition(
          position: Tween(begin: const Offset(0, .25), end: Offset.zero)
              .animate(progress),
          child: metadata,
        ),
      );
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        ImageFiltered(
          imageFilter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
          child: background,
        ),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0x66000000), Color(0xEE000000)],
            ),
          ),
        ),
        Positioned(
          left: 16,
          right: 16,
          bottom: 16,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              SizedBox(
                width: 96,
                height: 128,
                child: preview == null
                    ? thumbnail
                    : HeroMode(
                        enabled: space == null ||
                            space.currentExtent > space.minExtent + 56,
                        child: preview.hero(
                          thumbnail,
                          key: GlobalObjectKey(preview),
                        ),
                      ),
              ),
              const SizedBox(width: 14),
              Expanded(child: metadata),
            ],
          ),
        ),
      ],
    );
  }
}
