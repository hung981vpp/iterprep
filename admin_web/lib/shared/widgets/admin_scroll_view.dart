import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Smooth discrete mouse-wheel input without changing touch/trackpad physics.
class AdminScrollView extends StatefulWidget {
  const AdminScrollView({super.key, required this.child, this.padding});

  final Widget child;
  final EdgeInsetsGeometry? padding;

  @override
  State<AdminScrollView> createState() => _AdminScrollViewState();
}

class _AdminScrollViewState extends State<AdminScrollView> {
  final _controller = ScrollController();
  double? _target;
  double _lastDelta = 0;
  int _animation = 0;

  void _stopWheel() {
    _animation++;
    _target = null;
    if (_controller.hasClients &&
        _controller.position.isScrollingNotifier.value) {
      _controller.jumpTo(_controller.offset);
    }
  }

  void _wheel(PointerSignalEvent event) {
    if (event is! PointerScrollEvent ||
        event.kind != PointerDeviceKind.mouse ||
        event.scrollDelta.dx != 0 ||
        event.scrollDelta.dy == 0 ||
        MediaQuery.disableAnimationsOf(context) ||
        HardwareKeyboard.instance.logicalKeysPressed.isNotEmpty ||
        !_controller.hasClients) {
      return;
    }
    final position = _controller.position;
    if (!position.hasContentDimensions ||
        !position.physics.shouldAcceptUserOffset(position)) {
      return;
    }
    final delta = event.scrollDelta.dy;
    final base = delta.sign == _lastDelta.sign
        ? _target ?? position.pixels
        : position.pixels;
    final target = (base + delta).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if (target == position.pixels && _target == null) return;

    // This listener sits inside the viewport: deeper tables/text fields get
    // first refusal through Flutter's resolver instead of being scrolled twice.
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      _target = target;
      _lastDelta = delta;
      final animation = ++_animation;
      final movement = _controller.animateTo(
        target,
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOutCubic,
      );
      // Driven scrolling normally ignores viewport children. Keep receiving
      // subsequent wheel events; a pointer-down above cancels this movement.
      position.context.setIgnorePointer(false);
      movement.whenComplete(() {
        if (mounted && animation == _animation) _target = null;
      });
    });
  }

  @override
  void dispose() {
    _animation++;
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (_) => _stopWheel(),
    child: SingleChildScrollView(
      controller: _controller,
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerSignal: _wheel,
        child: Padding(
          padding: widget.padding ?? EdgeInsets.zero,
          child: widget.child,
        ),
      ),
    ),
  );
}
