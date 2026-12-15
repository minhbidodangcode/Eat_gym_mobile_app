import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import '../theme/app_theme.dart';

/// Hiệu ứng vào màn hình nhẹ (fade + slideY, < 300ms) bằng flutter_animate.
/// Tự động tắt nếu hệ thống bật Reduce Motion để đảm bảo Accessibility.
class AppEntrance extends StatelessWidget {
  final Widget child;
  final Duration duration;
  final Duration delay;
  final double slideBeginY;

  const AppEntrance({
    super.key,
    required this.child,
    this.duration = const Duration(milliseconds: 240),
    this.delay = Duration.zero,
    this.slideBeginY = 0.04,
  });

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return child;
    }

    return child
        .animate(delay: delay)
        .fadeIn(duration: duration, curve: Curves.easeOutCubic)
        .slideY(
          begin: slideBeginY,
          end: 0,
          duration: duration,
          curve: Curves.easeOutCubic,
        );
  }
}

/// Phản hồi chạm mượt mà: ripple (InkWell) + scale nhẹ (0.97) + haptic tùy chọn.
class AppTapFeedback extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final BorderRadius borderRadius;
  final bool enableHaptic;
  final bool strongHaptic;
  final double pressedScale;

  const AppTapFeedback({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.borderRadius = AppRadius.mdAll,
    this.enableHaptic = true,
    this.strongHaptic = false,
    this.pressedScale = 0.97,
  });

  @override
  State<AppTapFeedback> createState() => _AppTapFeedbackState();
}

class _AppTapFeedbackState extends State<AppTapFeedback> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed == value) return;
    setState(() => _pressed = value);
  }

  void _triggerHaptic() {
    if (!widget.enableHaptic) return;
    if (widget.strongHaptic) {
      HapticFeedback.mediumImpact();
    } else {
      HapticFeedback.selectionClick();
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool enabled = widget.onTap != null || widget.onLongPress != null;
    final bool reduceMotion = MediaQuery.disableAnimationsOf(context);

    return AnimatedScale(
      scale: (_pressed && enabled && !reduceMotion) ? widget.pressedScale : 1.0,
      duration: const Duration(milliseconds: 90),
      curve: Curves.easeOut,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: widget.borderRadius,
          onHighlightChanged: enabled ? _setPressed : null,
          onTap: widget.onTap == null
              ? null
              : () {
                  _triggerHaptic();
                  widget.onTap!();
                },
          onLongPress: widget.onLongPress == null
              ? null
              : () {
                  HapticFeedback.mediumImpact();
                  widget.onLongPress!();
                },
          child: widget.child,
        ),
      ),
    );
  }
}

/// Hiệu ứng chuyển trang mượt toàn ứng dụng (fade + slide nhẹ 240ms) cho MaterialPageRoute.
class AppSmoothPageTransitionsBuilder extends PageTransitionsBuilder {
  const AppSmoothPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return child;
    }

    final curved = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );

    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0.03, 0),
          end: Offset.zero,
        ).animate(curved),
        child: child,
      ),
    );
  }
}

/// Hero wrapper an toàn cho ảnh món ăn / công thức / đại diện.
class AppHeroImage extends StatelessWidget {
  final String tag;
  final Widget child;
  final BorderRadius? borderRadius;

  const AppHeroImage({
    super.key,
    required this.tag,
    required this.child,
    this.borderRadius,
  });

  @override
  Widget build(BuildContext context) {
    final content = borderRadius != null
        ? ClipRRect(borderRadius: borderRadius!, child: child)
        : child;
    return Hero(
      tag: tag,
      flightShuttleBuilder: (
        _,
        animation,
        _,
        _,
        toHeroContext,
      ) {
        return Material(
          color: Colors.transparent,
          child: toHeroContext.widget,
        );
      },
      child: content,
    );
  }
}
