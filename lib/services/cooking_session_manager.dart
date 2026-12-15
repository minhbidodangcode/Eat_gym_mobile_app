import 'dart:async';
import 'dart:math';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'notification_service.dart';

class CookingStep {
  final String title;
  final String description;
  final int seconds;
  final bool needsTimer;

  CookingStep({
    required this.title,
    required this.description,
    required this.seconds,
    required this.needsTimer,
  });

  /// Chỉ bật đồng hồ cho các bước thực sự cần canh thời gian (ướp, nấu, nướng, hấp, luộc, chiên, xào, hầm, đun...)
  /// Các bước sơ chế, rửa, thái, bày biện, thưởng thức sẽ không hiện đồng hồ.
  static bool shouldHaveTimer(String title, String description) {
    final text = '$title $description'.toLowerCase();
    // Các bước đóng hộp, dán nhãn, bảo quản hoặc thưởng thức không cần đồng hồ đếm ngược
    const nonTimedPhrases = [
      'đậy kín nắp',
      'dán nhãn',
      'cho vào ngăn đông',
      'ngăn đông',
      'đóng hộp',
      'bảo quản',
      'ngày nấu',
      'thưởng thức',
      'dọn ra đĩa',
      'bày ra đĩa',
    ];
    final hasExplicitTime = RegExp(r'\b\d+\s*(?:phút|giây|p\b|s\b)').hasMatch(text);
    if (!hasExplicitTime && nonTimedPhrases.any((p) => text.contains(p))) {
      return false;
    }

    const timedKeywords = [
      'ướp',
      'tẩm ướp',
      'nấu',
      'nướng',
      'hấp',
      'luộc',
      'chiên',
      'xào',
      'áp chảo',
      'hầm',
      'đun',
      'rang',
      'kho',
      'ủ',
      'ngâm',
      'chần',
      'rim',
      'ninh',
      'om',
      'quay',
      'sấy',
      'nồi chiên',
      'lò vi sóng',
      'để nghỉ',
      'chế biến nhiệt',
    ];
    for (final k in timedKeywords) {
      if (text.contains(k)) return true;
    }
    return false;
  }
}

class StepTimerState {
  final int stepIndex;
  int totalSeconds;
  int remainingSeconds;
  bool isRunning;
  bool isAlarmRinging;
  bool customTimerActive;

  StepTimerState({
    required this.stepIndex,
    required this.totalSeconds,
    required this.remainingSeconds,
    this.isRunning = false,
    this.isAlarmRinging = false,
    this.customTimerActive = false,
  });
}

/// Quản lý phiên nấu ăn toàn app (Singleton):
/// - Giữ nguyên trạng thái nấu & đồng hồ khi người dùng thoát ra xem các trang khác.
/// - Hỗ trợ chạy ĐỒNG THỜI nhiều đồng hồ của các bước khác nhau (VD: Bước 2 ướp 3p + Bước 3 đun nước 2p).
/// - Không bao giờ tự reset đồng hồ đang chạy khi đổi bước hoặc đọc lại bước.
/// - Khi bất kỳ bước nào hết giờ -> kêu chuông báo thức lặp lại & báo rõ tên bước đã xong.
class CookingSessionManager extends ChangeNotifier {
  CookingSessionManager._();
  static final CookingSessionManager instance = CookingSessionManager._();

  static final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

  Map<String, dynamic>? _activeRecipe;
  List<CookingStep> _steps = [];
  int _currentStepIndex = 0;
  final Map<int, StepTimerState> _stepTimers = {};
  bool _isCookingScreenOpen = false;

  Timer? _masterTickTimer;
  Timer? _alarmLoopTimer;
  AudioPlayer? _alarmPlayer;
  bool _alarmAudioStarted = false;

  /// Callback tùy chọn để CookingTimerScreen đọc TTS khi 1 bước vừa hết giờ
  void Function(int stepIndex, String stepTitle)? onStepAlarmTriggered;

  Map<String, dynamic>? get activeRecipe => _activeRecipe;
  List<CookingStep> get steps => _steps;
  int get currentStepIndex => _currentStepIndex;
  bool get hasActiveSession => _activeRecipe != null && _steps.isNotEmpty;
  bool get isCookingScreenOpen => _isCookingScreenOpen;

  String get activeRecipeTitle => (_activeRecipe?['title'] ?? 'Món ăn đang nấu').toString();

  set isCookingScreenOpen(bool value) {
    if (_isCookingScreenOpen != value) {
      _isCookingScreenOpen = value;
      Future.microtask(notifyListeners);
    }
  }

  /// Danh sách index các bước đang đếm ngược (sắp xếp theo thời gian còn lại ít nhất trước)
  List<int> get runningStepIndices {
    final list = _stepTimers.values.where((t) => t.isRunning).map((t) => t.stepIndex).toList();
    list.sort((a, b) => _stepTimers[a]!.remainingSeconds.compareTo(_stepTimers[b]!.remainingSeconds));
    return list;
  }

  /// Danh sách index các bước đang kêu chuông hết giờ
  List<int> get ringingStepIndices {
    final list = _stepTimers.values.where((t) => t.isAlarmRinging).map((t) => t.stepIndex).toList();
    list.sort();
    return list;
  }

  bool get hasRunningTimers => _stepTimers.values.any((t) => t.isRunning);
  bool get hasRingingAlarms => _stepTimers.values.any((t) => t.isAlarmRinging);

  StepTimerState? get primaryRunningTimer {
    final running = runningStepIndices;
    if (running.isEmpty) return null;
    return _stepTimers[running.first];
  }

  StepTimerState timerForStep(int idx) {
    if (_stepTimers.containsKey(idx)) return _stepTimers[idx]!;
    final sec = (idx >= 0 && idx < _steps.length) ? _steps[idx].seconds : 180;
    final state = StepTimerState(stepIndex: idx, totalSeconds: sec, remainingSeconds: sec);
    _stepTimers[idx] = state;
    return state;
  }

  bool shouldShowTimerForStep(int idx) {
    if (idx < 0 || idx >= _steps.length) return false;
    return _steps[idx].needsTimer || timerForStep(idx).customTimerActive || timerForStep(idx).isRunning || timerForStep(idx).isAlarmRinging;
  }

  /// Kiểm tra xem 2 bước có giống nhau về món đang nấu hay không
  bool isSameRecipe(Map<String, dynamic>? recipe) {
    if (_activeRecipe == null || recipe == null) return false;
    final currentId = _activeRecipe!['id']?.toString();
    final newId = recipe['id']?.toString();
    if (currentId != null && newId != null && currentId.isNotEmpty && newId.isNotEmpty) {
      return currentId == newId;
    }
    final currentTitle = (_activeRecipe!['title'] ?? '').toString().trim().toLowerCase();
    final newTitle = (recipe['title'] ?? '').toString().trim().toLowerCase();
    return currentTitle.isNotEmpty && currentTitle == newTitle;
  }

  /// Bắt đầu phiên nấu mới hoặc tiếp tục phiên đang nấu nếu trùng món (KHÔNG reset đồng hồ!)
  void startOrResumeSession({
    required Map<String, dynamic>? recipe,
    required List<CookingStep> Function(Map<String, dynamic> recipe) parseSteps,
    int? jumpToStepIndex,
  }) {
    if (recipe == null && hasActiveSession) {
      if (jumpToStepIndex != null && jumpToStepIndex >= 0 && jumpToStepIndex < _steps.length) {
        _currentStepIndex = jumpToStepIndex;
      }
      notifyListeners();
      return;
    }

    if (recipe != null && isSameRecipe(recipe) && hasActiveSession) {
      // Cùng món đang nấu -> giữ nguyên toàn bộ đồng hồ đang chạy!
      if (jumpToStepIndex != null && jumpToStepIndex >= 0 && jumpToStepIndex < _steps.length) {
        _currentStepIndex = jumpToStepIndex;
      }
      notifyListeners();
      return;
    }

    // Món mới hoàn toàn -> reset session cũ
    _masterTickTimer?.cancel();
    _alarmLoopTimer?.cancel();
    _stepTimers.clear();
    _activeRecipe = recipe != null ? Map<String, dynamic>.from(recipe) : {};
    _steps = parseSteps(_activeRecipe!);
    _currentStepIndex = (jumpToStepIndex != null && jumpToStepIndex >= 0 && jumpToStepIndex < _steps.length)
        ? jumpToStepIndex
        : 0;
    for (int i = 0; i < _steps.length; i++) {
      _stepTimers[i] = StepTimerState(
        stepIndex: i,
        totalSeconds: _steps[i].seconds,
        remainingSeconds: _steps[i].seconds,
      );
    }
    notifyListeners();
  }

  /// Chuyển sang xem bước khác — TUYỆT ĐỐI KHÔNG dừng hay reset bất kỳ đồng hồ nào đang chạy!
  void selectStep(int idx) {
    if (idx < 0 || idx >= _steps.length) return;
    if (_currentStepIndex != idx) {
      _currentStepIndex = idx;
      notifyListeners();
    }
  }

  void startTimerForStep(int idx) {
    if (idx < 0 || idx >= _steps.length) return;
    final st = timerForStep(idx);
    if (st.isAlarmRinging) {
      dismissAlarmForStep(idx);
    }
    if (st.remainingSeconds <= 0) {
      st.totalSeconds = _steps[idx].seconds;
      st.remainingSeconds = st.totalSeconds;
    }
    st.isRunning = true;
    _ensureMasterTimerRunning();
    notifyListeners();
  }

  void pauseTimerForStep(int idx) {
    if (idx < 0 || idx >= _steps.length) return;
    final st = timerForStep(idx);
    st.isRunning = false;
    _stopMasterTimerIfIdle();
    notifyListeners();
  }

  void toggleTimerForStep(int idx) {
    final st = timerForStep(idx);
    if (st.isRunning) {
      pauseTimerForStep(idx);
    } else {
      startTimerForStep(idx);
    }
  }

  void setCustomTimerForStep(int idx, int seconds) {
    if (idx < 0 || idx >= _steps.length) return;
    final safeSec = max(seconds, 5);
    final st = timerForStep(idx);
    st.isAlarmRinging = false;
    st.customTimerActive = true;
    st.totalSeconds = safeSec;
    st.remainingSeconds = safeSec;
    st.isRunning = true;
    _ensureMasterTimerRunning();
    notifyListeners();
  }

  void addSecondsToStep(int idx, int seconds) {
    if (idx < 0 || idx >= _steps.length) return;
    final st = timerForStep(idx);
    st.remainingSeconds += seconds;
    if (st.remainingSeconds > st.totalSeconds) {
      st.totalSeconds = st.remainingSeconds;
    }
    notifyListeners();
  }

  void dismissAlarmForStep(int idx) {
    if (!_stepTimers.containsKey(idx)) return;
    _stepTimers[idx]!.isAlarmRinging = false;
    if (!hasRingingAlarms) {
      _alarmLoopTimer?.cancel();
      _alarmLoopTimer = null;
      _stopAlarmAudio();
    }
    notifyListeners();
  }

  void dismissAllAlarms() {
    for (final st in _stepTimers.values) {
      st.isAlarmRinging = false;
    }
    _alarmLoopTimer?.cancel();
    _alarmLoopTimer = null;
    _stopAlarmAudio();
    notifyListeners();
  }

  void cancelTimerForStep(int stepIdx) {
    final t = _stepTimers[stepIdx];
    if (t == null) return;
    t.isRunning = false;
    t.isAlarmRinging = false;
    t.customTimerActive = false;
    t.remainingSeconds = 0;
    if (!hasRingingAlarms) {
      _stopAlarmAudio();
    }
    _stopMasterTimerIfIdle();
    notifyListeners();
  }

  void clearSession() {
    _masterTickTimer?.cancel();
    _masterTickTimer = null;
    _alarmLoopTimer?.cancel();
    _alarmLoopTimer = null;
    _stopAlarmAudio();
    _stepTimers.clear();
    _steps = [];
    _activeRecipe = null;
    _currentStepIndex = 0;
    notifyListeners();
  }

  void _ensureMasterTimerRunning() {
    if (_masterTickTimer != null && _masterTickTimer!.isActive) return;
    _masterTickTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      bool anyChanged = false;
      final List<int> justFinished = [];

      for (final st in _stepTimers.values) {
        if (!st.isRunning) continue;
        anyChanged = true;
        if (st.remainingSeconds <= 1) {
          st.remainingSeconds = 0;
          st.isRunning = false;
          st.isAlarmRinging = true;
          justFinished.add(st.stepIndex);
        } else {
          st.remainingSeconds--;
        }
      }

      if (justFinished.isNotEmpty) {
        for (final idx in justFinished) {
          _triggerAlarmForStep(idx);
        }
      }

      _stopMasterTimerIfIdle();
      if (anyChanged) {
        notifyListeners();
      }
    });
  }

  void _stopMasterTimerIfIdle() {
    if (!hasRunningTimers) {
      _masterTickTimer?.cancel();
      _masterTickTimer = null;
    }
  }

  Future<void> _startAlarmAudio() async {
    if (_alarmAudioStarted) return;
    _alarmAudioStarted = true;
    try {
      final player = _alarmPlayer ??= AudioPlayer();
      await player.setAudioContext(
        AudioContext(
          android: const AudioContextAndroid(
            isSpeakerphoneOn: true,
            stayAwake: true,
            contentType: AndroidContentType.sonification,
            usageType: AndroidUsageType.alarm,
            audioFocus: AndroidAudioFocus.gainTransientMayDuck,
          ),
        ),
      );
      await player.setReleaseMode(ReleaseMode.loop);
      await player.setVolume(1.0);
      await player.play(AssetSource('audio/alarm.mp3'));
    } catch (_) {
      _alarmAudioStarted = false;
    }
  }

  Future<void> _stopAlarmAudio() async {
    _alarmAudioStarted = false;
    try {
      await _alarmPlayer?.stop();
    } catch (_) {}
  }

  Future<void> _triggerAlarmForStep(int stepIdx) async {
    final stepTitle = (stepIdx >= 0 && stepIdx < _steps.length)
        ? _steps[stepIdx].title
        : 'Bước ${stepIdx + 1}';

    _startAlarmAudio();
    try {
      await HapticFeedback.heavyImpact();
    } catch (_) {}

    try {
      await NotificationService().showLocalNotification(
        id: 7000 + stepIdx,
        title: '⏰ HẾT GIỜ: $stepTitle!',
        body: 'Món $activeRecipeTitle • Bấm vào để mở màn hình nấu hoặc tắt báo thức.',
        payload: 'cooking_alarm:$stepIdx',
      );
    } catch (_) {}

    onStepAlarmTriggered?.call(stepIdx, stepTitle);
    _ensureAlarmLoopRunning();
  }

  void _ensureAlarmLoopRunning() {
    if (_alarmLoopTimer != null && _alarmLoopTimer!.isActive) return;
    _alarmLoopTimer = Timer.periodic(const Duration(seconds: 2), (_) async {
      if (!hasRingingAlarms) {
        _alarmLoopTimer?.cancel();
        _alarmLoopTimer = null;
        await _stopAlarmAudio();
        return;
      }
      if (!_alarmAudioStarted) {
        _startAlarmAudio();
      }
      try {
        await HapticFeedback.heavyImpact();
      } catch (_) {}
    });
  }

  static String formatTime(int totalSeconds) {
    final minutes = totalSeconds ~/ 60;
    final seconds = totalSeconds % 60;
    return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }
}
