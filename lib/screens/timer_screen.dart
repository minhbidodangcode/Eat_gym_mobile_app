import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/notification_service.dart';
import '../theme/app_theme.dart';
import '../widgets/app_motion.dart';

class TimerScreen extends StatefulWidget {
  const TimerScreen({super.key});

  @override
  State<TimerScreen> createState() => _TimerScreenState();
}

class _TimerScreenState extends State<TimerScreen> {
  static const List<int> _presetMinutes = [5, 10, 15, 20, 30];

  int _totalSeconds = 0;
  int _secondsRemaining = 0;
  bool _isRunning = false;
  String? _inputError;
  Timer? _timer;

  final TextEditingController _minutesController = TextEditingController();

  void _startTimerWithMinutes(int minutes) {
    HapticFeedback.mediumImpact();
    setState(() {
      _inputError = null;
      _totalSeconds = minutes * 60;
      _secondsRemaining = _totalSeconds;
      _isRunning = true;
    });

    // Bật thông báo Local Notification khi hết giờ
    NotificationService().scheduleTimerNotification(_secondsRemaining);

    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_secondsRemaining > 0) {
        setState(() {
          _secondsRemaining--;
        });
      } else {
        _stopTimer();
      }
    });
  }

  void _startTimer() {
    final raw = _minutesController.text.trim();
    if (raw.isEmpty) {
      setState(() => _inputError = 'Vui lòng nhập số phút cần đếm ngược.');
      return;
    }
    final int minutes = int.tryParse(raw) ?? 0;
    if (minutes <= 0) {
      setState(() => _inputError = 'Số phút phải lớn hơn 0.');
      return;
    }
    _startTimerWithMinutes(minutes);
  }

  void _stopTimer() {
    HapticFeedback.selectionClick();
    _timer?.cancel();
    setState(() {
      _isRunning = false;
      _secondsRemaining = 0;
      _totalSeconds = 0;
    });
  }

  String get _formattedTime {
    final int m = _secondsRemaining ~/ 60;
    final int s = _secondsRemaining % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  double get _progress =>
      _totalSeconds > 0 ? (_secondsRemaining / _totalSeconds).clamp(0.0, 1.0) : 0.0;

  @override
  void dispose() {
    _timer?.cancel();
    _minutesController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: theme.scaffoldBackgroundColor,
        title: const Text('Hẹn Giờ Bếp'),
      ),
      body: SafeArea(
        child: AppEntrance(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.xl,
              AppSpacing.md,
              AppSpacing.xl,
              AppSpacing.xl,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!_isRunning) ...[
                  Text(
                    'ĐẾM NGƯỢC & NHẮC NHỞ',
                    style: theme.textTheme.labelSmall?.copyWith(
                      letterSpacing: 1.0,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    'Chọn nhanh hoặc nhập số phút',
                    style: theme.textTheme.headlineMedium,
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    'Ứng dụng sẽ gửi thông báo ngay khi hết giờ ngay cả khi tắt màn hình.',
                    style: theme.textTheme.bodyMedium,
                  ),
                  const SizedBox(height: AppSpacing.xl),

                  // Quick preset chips
                  Wrap(
                    spacing: AppSpacing.xs,
                    runSpacing: AppSpacing.xs,
                    children: _presetMinutes.map((mins) {
                      return AppTapFeedback(
                        borderRadius: AppRadius.fullAll,
                        onTap: () {
                          _minutesController.text = '$mins';
                          _startTimerWithMinutes(mins);
                        },
                        child: Container(
                          constraints: const BoxConstraints(
                            minHeight: AppSpacing.minTouchTarget,
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.md,
                            vertical: AppSpacing.sm,
                          ),
                          decoration: BoxDecoration(
                            color: scheme.surface,
                            borderRadius: AppRadius.fullAll,
                            border: Border.all(color: scheme.outline),
                          ),
                          child: Text(
                            '$mins phút',
                            style: theme.textTheme.labelLarge?.copyWith(
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),

                  const SizedBox(height: AppSpacing.xl),

                  TextField(
                    controller: _minutesController,
                    keyboardType: TextInputType.number,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _startTimer(),
                    onChanged: (_) {
                      if (_inputError != null) {
                        setState(() => _inputError = null);
                      }
                    },
                    decoration: InputDecoration(
                      labelText: 'Thời gian tùy chỉnh (phút)',
                      hintText: 'VD: 12',
                      prefixIcon: const Icon(Icons.schedule_rounded),
                      errorText: _inputError,
                    ),
                  ),
                  const Spacer(),
                  ElevatedButton.icon(
                    onPressed: _startTimer,
                    icon: const Icon(Icons.play_arrow_rounded),
                    label: const Text('Bắt đầu đếm ngược'),
                  ),
                ] else ...[
                  const Spacer(),
                  Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'THỜI GIAN CÒN LẠI',
                          style: theme.textTheme.labelSmall?.copyWith(
                            letterSpacing: 1.2,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Text(
                          _formattedTime,
                          style: theme.textTheme.displayLarge?.copyWith(
                            fontSize: 64,
                            height: 1.0,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        const SizedBox(height: AppSpacing.lg),
                        SizedBox(
                          width: 220,
                          child: ClipRRect(
                            borderRadius: AppRadius.fullAll,
                            child: LinearProgressIndicator(
                              value: _progress,
                              minHeight: 6,
                              backgroundColor: scheme.surfaceContainerHigh,
                              color: scheme.primary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Spacer(),
                  OutlinedButton.icon(
                    onPressed: _stopTimer,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: scheme.error,
                      side: BorderSide(
                        color: scheme.error.withValues(alpha: 0.45),
                      ),
                    ),
                    icon: const Icon(Icons.stop_rounded),
                    label: const Text('Hủy hẹn giờ'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
