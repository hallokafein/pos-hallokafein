import 'dart:async';

import 'package:flutter/material.dart';

abstract final class MotionDuration {
  static const press = Duration(milliseconds: 130);
  static const state = Duration(milliseconds: 190);
  static const enter = Duration(milliseconds: 260);

  static Duration resolve(BuildContext context, Duration duration) =>
      MediaQuery.disableAnimationsOf(context) ? Duration.zero : duration;
}

class MotionPressable extends StatefulWidget {
  const MotionPressable({
    super.key,
    required this.onTap,
    required this.child,
    this.borderRadius,
    this.scale = .985,
  });

  final VoidCallback? onTap;
  final Widget child;
  final BorderRadius? borderRadius;
  final double scale;

  @override
  State<MotionPressable> createState() => _MotionPressableState();
}

class _MotionPressableState extends State<MotionPressable> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final motionEnabled = !MediaQuery.disableAnimationsOf(context);
    return AnimatedScale(
      scale:
          motionEnabled && _pressed && widget.onTap != null ? widget.scale : 1,
      duration: MotionDuration.resolve(context, MotionDuration.press),
      curve: Curves.easeOutCubic,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: widget.onTap,
          onHighlightChanged: (pressed) {
            if (_pressed != pressed) setState(() => _pressed = pressed);
          },
          borderRadius: widget.borderRadius,
          child: widget.child,
        ),
      ),
    );
  }
}

class MotionEntrance extends StatefulWidget {
  const MotionEntrance({
    super.key,
    required this.child,
    this.delay = Duration.zero,
    this.offset = const Offset(0, .035),
  });

  final Widget child;
  final Duration delay;
  final Offset offset;

  @override
  State<MotionEntrance> createState() => _MotionEntranceState();
}

class _MotionEntranceState extends State<MotionEntrance> {
  Timer? _timer;
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    _scheduleEntrance();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _timer?.cancel();
      _timer = null;
      _visible = true;
    }
  }

  @override
  void didUpdateWidget(covariant MotionEntrance oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.delay != widget.delay && !_visible) {
      _timer?.cancel();
      _scheduleEntrance();
    }
  }

  void _scheduleEntrance() {
    if (widget.delay == Duration.zero) {
      _visible = true;
      return;
    }
    _timer = Timer(widget.delay, () {
      if (mounted) setState(() => _visible = true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final motionEnabled = !MediaQuery.disableAnimationsOf(context);
    final visible = _visible || !motionEnabled;
    return AnimatedOpacity(
      opacity: visible ? 1 : 0,
      duration: MotionDuration.resolve(context, MotionDuration.enter),
      curve: Curves.easeOutCubic,
      child: AnimatedSlide(
        offset: visible || !motionEnabled ? Offset.zero : widget.offset,
        duration: MotionDuration.resolve(context, MotionDuration.enter),
        curve: Curves.easeOutCubic,
        child: widget.child,
      ),
    );
  }
}
