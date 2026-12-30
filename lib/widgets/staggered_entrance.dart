import 'dart:async';

import 'package:material_ui/material_ui.dart';

/// Limits [StaggeredEntrance] animations to the descendants built in the first
/// frame of this scope.
///
/// Wrap a list with it so that items created later, by paging or by scrolling,
/// appear immediately. A newly created scope animates again.
class StaggeredEntranceScope extends StatefulWidget {
  const StaggeredEntranceScope({super.key, required this.child});

  /// The subtree containing the entrances.
  final Widget child;

  @override
  State<StaggeredEntranceScope> createState() => _StaggeredEntranceScopeState();
}

class _StaggeredEntranceScopeState extends State<StaggeredEntranceScope> {
  bool _animate = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _animate = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    return _EntrancePolicy(animate: _animate, child: widget.child);
  }
}

class _EntrancePolicy extends InheritedWidget {
  const _EntrancePolicy({required this.animate, required super.child});

  final bool animate;

  // Entrances read the policy only once, when they are created.
  @override
  bool updateShouldNotify(_EntrancePolicy oldWidget) => false;
}

/// Fades and slides its [child] in once, starting after [delay].
///
/// Used to stagger the entrance of list items. When the platform reduce
/// motion setting is enabled ([MediaQuery.disableAnimationsOf]), or the item
/// is built after the first frame of an enclosing [StaggeredEntranceScope],
/// the child is shown immediately without any animation.
class StaggeredEntrance extends StatefulWidget {
  const StaggeredEntrance({
    super.key,
    required this.child,
    this.delay = Duration.zero,
  });

  /// The widget to animate in.
  final Widget child;

  /// How long to wait before starting the entrance animation.
  final Duration delay;

  @override
  State<StaggeredEntrance> createState() => _StaggeredEntranceState();
}

class _StaggeredEntranceState extends State<StaggeredEntrance>
    with SingleTickerProviderStateMixin {
  static const Duration _duration = Duration(milliseconds: 250);

  late final AnimationController _controller;
  late final Animation<double> _fade;
  late final Animation<Offset> _slide;

  Timer? _delayTimer;
  bool _scheduled = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(duration: _duration, vsync: this);
    final CurvedAnimation curved = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOut,
    );
    _fade = Tween<double>(begin: 0, end: 1).animate(curved);
    _slide = Tween<Offset>(
      begin: const Offset(0, 0.03),
      end: Offset.zero,
    ).animate(curved);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_scheduled) return;
    _scheduled = true;
    final bool animate =
        context.getInheritedWidgetOfExactType<_EntrancePolicy>()?.animate ??
        true;
    if (!animate || MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
      return;
    }
    if (widget.delay == Duration.zero) {
      _controller.forward();
    } else {
      _delayTimer = Timer(widget.delay, () {
        if (mounted) _controller.forward();
      });
    }
  }

  @override
  void dispose() {
    _delayTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _fade,
      child: SlideTransition(position: _slide, child: widget.child),
    );
  }
}
