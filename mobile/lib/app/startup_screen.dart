import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';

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

  static const background = Color(0xFF8C492D);
  static const foreground = Color(0xFFFFF5E2);
  static const logoImage = ResizeImage(
    AssetImage('assets/branding/app-logo-v1.png'),
    width: 864,
  );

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
  late final Animation<double> _scale = TweenSequence<double>([
    TweenSequenceItem(tween: ConstantTween(1), weight: 8),
    TweenSequenceItem(
      tween: Tween(
        begin: 1.0,
        end: 1.18,
      ).chain(CurveTween(curve: Curves.easeInOutCubic)),
      weight: 42,
    ),
    TweenSequenceItem(
      tween: Tween(
        begin: 1.18,
        end: .9,
      ).chain(CurveTween(curve: Curves.easeInOutCubic)),
      weight: 42,
    ),
    TweenSequenceItem(tween: ConstantTween(.9), weight: 8),
  ]).animate(_controller);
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
    // Completion must not update the parent during its build.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      if (_reducedMotion) {
        _controller.value = 1;
      } else {
        await precacheImage(StartupScreen.logoImage, context);
        if (!mounted) return;
        // Decode and paint before starting: debug devices can take longer to
        // decode the asset than the entire grow/shrink animation.
        await WidgetsBinding.instance.endOfFrame;
        if (!mounted) return;
        if (_reducedMotion) {
          _controller.value = 1;
          return;
        }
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
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: const SystemUiOverlayStyle(
      statusBarColor: Color(0x00000000),
      systemStatusBarContrastEnforced: false,
      statusBarIconBrightness: Brightness.light,
      statusBarBrightness: Brightness.dark,
      systemNavigationBarColor: Color(0x00000000),
      systemNavigationBarDividerColor: Color(0x00000000),
      systemNavigationBarContrastEnforced: false,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
    child: CupertinoPageScaffold(
      backgroundColor: StartupScreen.background,
      child: LayoutBuilder(
        builder: (context, viewport) {
          final side = (viewport.biggest.shortestSide * .56).clamp(
            120.0,
            240.0,
          );
          return Stack(
            fit: StackFit.expand,
            children: [
              // Center in the entire viewport, independent of safe-area insets.
              Center(
                child: Semantics(
                  label: widget.loading
                      ? 'IterPrep, đang mở ứng dụng'
                      : 'IterPrep',
                  image: true,
                  child: ScaleTransition(
                    key: const ValueKey('startup-logo-scale'),
                    scale: _reducedMotion
                        ? const AlwaysStoppedAnimation(1)
                        : _scale,
                    child: RepaintBoundary(
                      // Render the approved mark as a cream mask. The brown
                      // texture in the launcher asset stays transparent here,
                      // so no square edge appears against the full-screen fill.
                      child: ColorFiltered(
                        colorFilter: const ColorFilter.matrix([
                          0,
                          0,
                          0,
                          0,
                          255,
                          0,
                          0,
                          0,
                          0,
                          245,
                          0,
                          0,
                          0,
                          0,
                          226,
                          3.4,
                          0,
                          0,
                          0,
                          -544,
                        ]),
                        child: Image(
                          image: StartupScreen.logoImage,
                          width: side,
                          height: side,
                          filterQuality: FilterQuality.medium,
                          excludeFromSemantics: true,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (widget.onRetry != null)
                Align(
                  alignment: Alignment.bottomCenter,
                  child: SafeArea(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: 420,
                        maxHeight: viewport.maxHeight * .45,
                      ),
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(24),
                        child: ColoredBox(
                          color: StartupScreen.background,
                          child: Semantics(
                            liveRegion: true,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Text(
                                  'Chưa mở được ứng dụng. Bạn thử lại nhé.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 15,
                                    color: StartupScreen.foreground,
                                  ),
                                ),
                                CupertinoButton(
                                  onPressed: widget.onRetry,
                                  child: const Text(
                                    'Thử lại',
                                    style: TextStyle(
                                      color: StartupScreen.foreground,
                                    ),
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
            ],
          );
        },
      ),
    ),
  );
}
