import 'package:flutter/material.dart';
import '../screens/cooking_timer_screen.dart';
import '../services/cooking_session_manager.dart';

/// Bong bóng nổi kiểu Messenger hiển thị đồng hồ đếm ngược khi người dùng
/// thoát ra các trang khác trong app trong lúc đang nấu ăn.
class CookingFloatingBubble extends StatefulWidget {
  const CookingFloatingBubble({super.key});

  @override
  State<CookingFloatingBubble> createState() => _CookingFloatingBubbleState();
}

class _CookingFloatingBubbleState extends State<CookingFloatingBubble> {
  double? _left;
  double? _top;

  void _openCookingScreen({int? stepIndex}) {
    final nav = CookingSessionManager.navigatorKey.currentState;
    if (nav == null) return;
    nav.push(
      MaterialPageRoute(
        builder: (_) => CookingTimerScreen(initialStepIndex: stepIndex),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final session = CookingSessionManager.instance;
    return AnimatedBuilder(
      animation: session,
      builder: (context, _) {
        final shouldShow = session.hasActiveSession &&
            !session.isCookingScreenOpen &&
            (session.hasRunningTimers || session.hasRingingAlarms);

        if (!shouldShow) {
          return const SizedBox.shrink();
        }

        final media = MediaQuery.of(context);
        final screenW = media.size.width;
        final screenH = media.size.height;
        const bubbleW = 74.0;
        const bubbleH = 74.0;

        final defaultLeft = screenW - bubbleW - 14;
        final defaultTop = screenH * 0.62;

        final left = (_left ?? defaultLeft).clamp(8.0, screenW - bubbleW - 8.0);
        final top = (_top ?? defaultTop).clamp(media.padding.top + 12.0, screenH - media.padding.bottom - bubbleH - 16.0);

        final isRinging = session.hasRingingAlarms;
        final ringingList = session.ringingStepIndices;
        final runningList = session.runningStepIndices;
        final primary = session.primaryRunningTimer;

        final int targetStepIdx = isRinging
            ? ringingList.first
            : (primary?.stepIndex ?? session.currentStepIndex);

        final String badgeText = isRinging
            ? 'B${ringingList.first + 1} XONG!'
            : (runningList.length > 1
                ? 'B${targetStepIdx + 1} +${runningList.length - 1}'
                : 'B${targetStepIdx + 1}');

        final String timeText = isRinging
            ? '00:00'
            : CookingSessionManager.formatTime(primary?.remainingSeconds ?? 0);

        final Color bgColor = isRinging ? Colors.redAccent : const Color(0xFF0F766E);

        return Stack(
          children: [
            Positioned(
              left: left,
              top: top,
              child: GestureDetector(
            onPanUpdate: (details) {
              setState(() {
                _left = left + details.delta.dx;
                _top = top + details.delta.dy;
              });
            },
            onTap: () => _openCookingScreen(stepIndex: targetStepIdx),
            child: Material(
              color: Colors.transparent,
              elevation: 8,
              shape: const CircleBorder(),
              child: Container(
                width: bubbleW,
                height: bubbleH,
                decoration: BoxDecoration(
                  color: bgColor,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 2.2),
                  boxShadow: [
                    BoxShadow(
                      color: bgColor.withValues(alpha: 0.45),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      isRinging ? Icons.notifications_active_rounded : Icons.soup_kitchen_rounded,
                      color: Colors.white,
                      size: 18,
                    ),
                    const SizedBox(height: 1),
                    Text(
                      timeText,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w900,
                        fontFeatures: [FontFeature.tabularFigures()],
                        height: 1.1,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      badgeText,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 9.5,
                        fontWeight: FontWeight.w800,
                        height: 1.0,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
          ],
        );
      },
    );
  }
}
