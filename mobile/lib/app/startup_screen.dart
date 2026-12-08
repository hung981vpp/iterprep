import 'package:cupertino_ui/cupertino_ui.dart';

/// The animated Flutter introduction, after the static native launch screen.
class StartupScreen extends StatefulWidget {
  const StartupScreen({
    super.key,
    required this.onIntroFinished,
    required this.loading,
    this.onRetry,
  });

  final VoidCallback onIntroFinished;
  final bool loading;
  final VoidCallback? onRetry;

  static const background = Color(0xFFF5F0E7);
  static const terracotta = Color(0xFF8C492D);
  static const ink = Color(0xFF302D28);
  static const muted = Color(0xFF70685D);

  @override
  State<StartupScreen> createState() => _StartupScreenState();
}

class _StartupScreenState extends State<StartupScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller =
      AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 1100),
      )..addStatusListener((status) {
        if (status == AnimationStatus.completed) widget.onIntroFinished();
      });
  bool _started = false;
  bool _reducedMotion = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reducedMotion = MediaQuery.disableAnimationsOf(context);
    if (_started) {
      if (_reducedMotion && _controller.isAnimating) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _controller.value = 1;
        });
      }
      return;
    }
    _started = true;
    // Wait for the first frame so completion never updates the parent in build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_reducedMotion) {
        _controller.value = 1;
      } else {
        _controller.forward();
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CupertinoPageScaffold(
    backgroundColor: StartupScreen.background,
    child: SafeArea(
      child: LayoutBuilder(
        builder: (context, viewport) => SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: viewport.maxHeight),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 28,
                    vertical: 32,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AnimatedBuilder(
                        animation: _controller,
                        builder: (context, child) {
                          final progress = _controller.value;
                          final entrance = const Interval(
                            0,
                            .65,
                            curve: Curves.easeOutBack,
                          ).transform(progress);
                          final opacity = const Interval(
                            0,
                            .28,
                            curve: Curves.easeOut,
                          ).transform(progress);
                          return SizedBox(
                            width: 196,
                            height: 196,
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                if (!_reducedMotion)
                                  Transform.scale(
                                    scale: .7 + progress * .35,
                                    child: Opacity(
                                      opacity: (1 - progress) * .14,
                                      child: Container(
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          border: Border.all(
                                            color: StartupScreen.terracotta,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                Opacity(
                                  opacity: opacity,
                                  child: Transform.scale(
                                    scale: .82 + entrance * .18,
                                    child: child,
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                        child: ExcludeSemantics(
                          child: ClipRSuperellipse(
                            borderRadius: BorderRadius.circular(28),
                            child: Image.asset(
                              'assets/branding/app-logo-v1.png',
                              width: 116,
                              height: 116,
                              cacheWidth: 348,
                              filterQuality: FilterQuality.medium,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      AnimatedBuilder(
                        animation: _controller,
                        builder: (context, child) {
                          final progress = const Interval(
                            .28,
                            .85,
                            curve: Curves.easeOutCubic,
                          ).transform(_controller.value);
                          return Opacity(
                            opacity: progress,
                            child: Transform.translate(
                              offset: Offset(0, (1 - progress) * 12),
                              child: child,
                            ),
                          );
                        },
                        child: const Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Trắc Nghiệm 247',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontFamily: 'BeVietnamPro',
                                fontSize: 30,
                                height: 1.3,
                                fontWeight: FontWeight.w700,
                                color: StartupScreen.ink,
                              ),
                            ),
                            SizedBox(height: 12),
                            Text(
                              'Luyện phỏng vấn IT',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 15,
                                color: StartupScreen.muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 40),
                      ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 64),
                        child: Semantics(
                          liveRegion: true,
                          child: widget.onRetry != null
                              ? Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Text(
                                      'Chưa mở được ứng dụng. Bạn thử lại nhé.',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: StartupScreen.muted,
                                      ),
                                    ),
                                    CupertinoButton(
                                      onPressed: widget.onRetry,
                                      child: const Text('Thử lại'),
                                    ),
                                  ],
                                )
                              : widget.loading
                              ? const Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    CupertinoActivityIndicator(
                                      color: StartupScreen.terracotta,
                                    ),
                                    SizedBox(height: 12),
                                    Text(
                                      'Đang chuẩn bị…',
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: StartupScreen.muted,
                                      ),
                                    ),
                                  ],
                                )
                              : const SizedBox.shrink(),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
