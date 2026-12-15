import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:proximity_sensor/proximity_sensor.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:wakelock_plus/wakelock_plus.dart';
import '../services/api_service.dart';
import '../services/ai/cooking_voice_assistant_service.dart';
import '../services/cooking_session_manager.dart';
import '../services/recipe_bookmark_service.dart';
import '../models/badges_and_report_model.dart';
import '../theme/app_theme.dart';
import '../widgets/app_motion.dart';
import 'smart_fridge_screen.dart';

export '../services/cooking_session_manager.dart' show CookingStep;

class CookingTimerScreen extends StatefulWidget {
  final Map<String, dynamic>? recipe;
  final int? initialStepIndex;

  const CookingTimerScreen({
    super.key,
    this.recipe,
    this.initialStepIndex,
  });

  @override
  State<CookingTimerScreen> createState() => _CookingTimerScreenState();
}

class _CookingTimerScreenState extends State<CookingTimerScreen> {
  final CookingSessionManager _session = CookingSessionManager.instance;

  Map<String, dynamic> get _recipe => _session.activeRecipe ?? widget.recipe ?? const {};
  List<CookingStep> get _steps => _session.steps;
  int get _currentStepIndex => _session.currentStepIndex;
  StepTimerState get _currentTimer => _session.timerForStep(_currentStepIndex);
  int get _totalStepSeconds => _currentTimer.totalSeconds;
  int get _remainingSeconds => _currentTimer.remainingSeconds;
  bool get _isRunning => _currentTimer.isRunning;
  bool get _isAlarmRinging => _session.hasRingingAlarms;
  bool get _showTimerForCurrentStep => _session.shouldShowTimerForStep(_currentStepIndex);

  // Trợ lý giọng nói rảnh tay (Hands-free Cooking Assistant)
  final stt.SpeechToText _speech = stt.SpeechToText();
  final FlutterTts _tts = FlutterTts();
  bool _handsFreeEnabled = false;
  bool _speechAvailable = false;
  bool _isListening = false;
  bool _isBargeInListening = false;
  bool _isSpeaking = false;
  bool _isHandlingVoice = false;
  bool _isCompletionDialogOpen = false;
  BuildContext? _completionDialogContext;
  bool _ttsEnabled = true;
  bool _requireWakeWord = true;
  bool _voiceBargeInEnabled = true;
  bool _isAwakeForCommand = false;
  String _lastHeardText = '';
  String _lastReplyText = '';
  String _sessionTranscript = '';
  bool _sessionHandled = false;
  Timer? _listenRestartTimer;
  Timer? _partialCommitTimer;
  Timer? _awakeTimeoutTimer;
  Timer? _bargeInDelayTimer;
  Timer? _listeningWatchdogTimer;
  Timer? _ttsSafetyTimer;
  bool _isStartingListen = false;
  StreamSubscription<int>? _proximitySub;
  DateTime? _lastWaveAt;

  @override
  void initState() {
    super.initState();
    _session.startOrResumeSession(
      recipe: widget.recipe,
      parseSteps: _parseStepsFromRecipe,
      jumpToStepIndex: widget.initialStepIndex,
    );
    _session.isCookingScreenOpen = true;
    _session.addListener(_onSessionChanged);
    _session.onStepAlarmTriggered = _onStepAlarmTriggered;
    RecipeBookmarkService.instance.recordCooked(_recipe);
    _initTts();
  }

  void _onSessionChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  void _onStepAlarmTriggered(int stepIdx, String stepTitle) {
    if (!mounted) return;
    if (_ttsEnabled && !_isSpeaking) {
      _speak('Hết giờ rồi! $stepTitle đã xong. Vẫy tay qua đầu máy hoặc bấm nút để tắt báo thức.');
    }
  }

  Future<void> _initTts() async {
    try {
      await _tts.setLanguage('vi-VN');
      await _tts.setSpeechRate(0.52);
      await _tts.setPitch(1.0);
      _tts.setCompletionHandler(() async {
        _bargeInDelayTimer?.cancel();
        _ttsSafetyTimer?.cancel();
        if (!mounted) return;
        // Dừng phiên nghe barge-in (nếu đang mở) để mở lại phiên nghe lệnh bình thường
        if (_isBargeInListening || _isListening) {
          try {
            await _speech.stop();
          } catch (_) {}
        }
        if (!mounted) return;
        setState(() {
          _isSpeaking = false;
          _isBargeInListening = false;
          _isListening = false;
        });
        if (_handsFreeEnabled) {
          _scheduleRestartListening(delayMs: 350);
        }
      });
      _tts.setErrorHandler((_) async {
        _bargeInDelayTimer?.cancel();
        _ttsSafetyTimer?.cancel();
        if (!mounted) return;
        if (_isBargeInListening || _isListening) {
          try {
            await _speech.stop();
          } catch (_) {}
        }
        if (!mounted) return;
        setState(() {
          _isSpeaking = false;
          _isBargeInListening = false;
          _isListening = false;
        });
        if (_handsFreeEnabled) {
          _scheduleRestartListening(delayMs: 450);
        }
      });
    } catch (_) {}
  }

  Future<void> _toggleHandsFreeMode() async {
    if (_handsFreeEnabled) {
      await _disableHandsFreeMode();
      return;
    }

    try {
      final available = await _speech.initialize(
        onStatus: (status) {
          if (!mounted) return;
          if (status == 'listening') {
            setState(() => _isListening = true);
          } else if (status == 'done' || status == 'notListening') {
            setState(() => _isListening = false);
            _partialCommitTimer?.cancel();
            // Android thường kết thúc phiên (done/notListening) mà không gửi finalResult=true
            if (!_sessionHandled && _sessionTranscript.trim().isNotEmpty) {
              _sessionHandled = true;
              final pending = _sessionTranscript;
              _sessionTranscript = '';
              _handleVoiceTranscript(pending);
            } else if (_handsFreeEnabled && !_isSpeaking && !_isHandlingVoice) {
              _scheduleRestartListening(delayMs: 550);
            }
          }
        },
        onError: (_) {
          if (!mounted) return;
          setState(() => _isListening = false);
          _partialCommitTimer?.cancel();
          if (!_sessionHandled && _sessionTranscript.trim().isNotEmpty) {
            _sessionHandled = true;
            final pending = _sessionTranscript;
            _sessionTranscript = '';
            _handleVoiceTranscript(pending);
          } else if (_handsFreeEnabled && !_isSpeaking && !_isHandlingVoice) {
            _scheduleRestartListening(delayMs: 900);
          }
        },
      );

      if (!mounted) return;
      _speechAvailable = available;
      if (!available) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Thiết bị chưa cấp quyền Micro hoặc không hỗ trợ nhận diện giọng nói.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
        return;
      }

      setState(() {
        _handsFreeEnabled = true;
        _isAwakeForCommand = false;
        _lastHeardText = '';
        _lastReplyText = 'Đã bật chế độ rảnh tay! Hãy gọi "Trợ lý" rồi nói yêu cầu (VD: "Trợ lý" → "Bắt đầu", "Tạm dừng", "Đã xong", "Quay lại", "Đọc lại").';
      });

      try {
        await WakelockPlus.enable();
      } catch (_) {}

      _startProximityListener();
      _startListeningWatchdog();

      final welcome = _requireWakeWord
          ? 'Đã bật chế độ rảnh tay. Khi nào cần, bạn cứ gọi Trợ lý rồi nói yêu cầu nhé.'
          : 'Đã bật chế độ rảnh tay. Bạn cứ ra lệnh bằng giọng nói nhé.';
      await _speak(welcome);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Không thể bật trợ lý giọng nói: $e'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  Future<void> _disableHandsFreeMode({bool announce = false}) async {
    _listenRestartTimer?.cancel();
    _partialCommitTimer?.cancel();
    _awakeTimeoutTimer?.cancel();
    _bargeInDelayTimer?.cancel();
    _listeningWatchdogTimer?.cancel();
    _ttsSafetyTimer?.cancel();
    _stopProximityListener();
    if (mounted) {
      setState(() {
        _handsFreeEnabled = false;
        _isListening = false;
        _isAwakeForCommand = false;
      });
    }
    try {
      await _speech.stop();
    } catch (_) {}
    try {
      await WakelockPlus.disable();
    } catch (_) {}
    if (announce && _ttsEnabled) {
      try {
        await _tts.speak('Đã tắt chế độ nấu rảnh tay.');
      } catch (_) {}
    } else {
      try {
        await _tts.stop();
      } catch (_) {}
    }
  }

  void _startListeningWatchdog() {
    _listeningWatchdogTimer?.cancel();
    _listeningWatchdogTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (!mounted || !_handsFreeEnabled || _isSpeaking || _isHandlingVoice || _isStartingListen) {
        return;
      }
      if (!_speech.isListening) {
        if (_isListening) {
          setState(() => _isListening = false);
        }
        _startListeningSession();
      }
    });
  }

  void _scheduleRestartListening({int delayMs = 600}) {
    _listenRestartTimer?.cancel();
    _listenRestartTimer = Timer(Duration(milliseconds: delayMs), () {
      if (!mounted || !_handsFreeEnabled || _isSpeaking || _isHandlingVoice || _isStartingListen) return;
      if (!_isListening || !_speech.isListening) {
        _isListening = false;
        _isBargeInListening = false;
        _startListeningSession();
      }
    });
  }

  static const MethodChannel _audioChannel = MethodChannel('com.example.gymer_app/audio');

  Future<void> _setSpeechBeepMuted(bool mute) async {
    try {
      await _audioChannel.invokeMethod('setSpeechBeepMuted', {'mute': mute});
    } catch (_) {}
  }

  Future<void> _startListeningSession() async {
    if (!_handsFreeEnabled || !_speechAvailable || _isSpeaking || _isStartingListen) return;
    if (_speech.isListening) {
      if (!_isListening && mounted) setState(() => _isListening = true);
      return;
    }
    _isStartingListen = true;
    _isListening = false;
    _isBargeInListening = false;
    _sessionTranscript = '';
    _sessionHandled = false;
    _partialCommitTimer?.cancel();
    try {
      try {
        await _speech.cancel();
      } catch (_) {}
      await Future.delayed(const Duration(milliseconds: 120));
      if (!mounted || !_handsFreeEnabled || _isSpeaking) return;

      await _setSpeechBeepMuted(true);
      await _speech.listen(
        listenOptions: stt.SpeechListenOptions(
          localeId: 'vi_VN',
          listenFor: const Duration(seconds: 55),
          pauseFor: const Duration(seconds: 10),
          listenMode: stt.ListenMode.dictation,
          partialResults: true,
          cancelOnError: false,
        ),
        onResult: (result) {
          if (!mounted) return;
          final words = result.recognizedWords.trim();
          if (words.isEmpty) return;

          _sessionTranscript = words;
          setState(() => _lastHeardText = words);

          if (result.finalResult && !_sessionHandled) {
            _sessionHandled = true;
            _partialCommitTimer?.cancel();
            _sessionTranscript = '';
            _isListening = false;
            _handleVoiceTranscript(words);
            return;
          }

          // Fallback cho thiết bị Android không bắn finalResult=true:
          // nếu sau 1.1s không có từ mới thì tự chốt câu nói hiện tại
          _partialCommitTimer?.cancel();
          _partialCommitTimer = Timer(const Duration(milliseconds: 1100), () async {
            if (!mounted || _sessionHandled || _sessionTranscript.trim().isEmpty) return;
            _sessionHandled = true;
            final committed = _sessionTranscript;
            _sessionTranscript = '';
            try {
              await _speech.stop();
            } catch (_) {}
            if (mounted) {
              setState(() => _isListening = false);
              _handleVoiceTranscript(committed);
            }
          });
        },
      );
      if (mounted) setState(() => _isListening = _speech.isListening || true);
    } catch (_) {
      if (mounted) setState(() => _isListening = false);
      if (_handsFreeEnabled) _scheduleRestartListening(delayMs: 1000);
    } finally {
      _isStartingListen = false;
    }
  }

  void _startProximityListener() {
    _proximitySub?.cancel();
    try {
      _proximitySub = ProximitySensor.events.listen((int event) {
        if (!mounted || !_handsFreeEnabled) return;
        // event > 0 nghĩa là tay vừa lướt gần cảm biến tiệm cận phía trên màn hình
        if (event > 0) {
          final now = DateTime.now();
          if (_lastWaveAt != null && now.difference(_lastWaveAt!).inMilliseconds < 800) {
            return;
          }
          _lastWaveAt = now;
          _onHandWaveDetected();
        }
      });
    } catch (_) {}
  }

  void _stopProximityListener() {
    _proximitySub?.cancel();
    _proximitySub = null;
  }

  Future<void> _onHandWaveDetected() async {
    await HapticFeedback.mediumImpact();
    if (_isAlarmRinging) {
      await _stopAlarm(announce: false);
      if (mounted) {
        setState(() {
          _lastReplyText = '🔕 Đã vẫy tay tắt báo thức! Nói "Đã xong" để sang bước tiếp theo.';
        });
      }
      if (_requireWakeWord) _activateAwakeWindow();
      if (!_isListening) _scheduleRestartListening(delayMs: 250);
      return;
    }
    if (_isSpeaking) {
      await _interruptSpeaking(
        reason: '👋 Đã vẫy tay ngắt giọng đọc! Mời bạn nói yêu cầu mới.',
        wakeForCommand: true,
      );
    } else if (_requireWakeWord && !_isAwakeForCommand) {
      _activateAwakeWindow();
      if (mounted) {
        setState(() {
          _lastReplyText = '👋 Đã nhận vẫy tay! Mời bạn nói yêu cầu ngay.';
        });
      }
      if (!_isListening) {
        _scheduleRestartListening(delayMs: 200);
      }
    }
  }

  Future<void> _interruptSpeaking({
    String reason = 'Đã dừng đọc. Mời bạn nói yêu cầu mới.',
    bool wakeForCommand = true,
  }) async {
    _bargeInDelayTimer?.cancel();
    _partialCommitTimer?.cancel();
    try {
      await _tts.stop();
    } catch (_) {}
    try {
      await _speech.stop();
    } catch (_) {}
    if (mounted) {
      setState(() {
        _isSpeaking = false;
        _isBargeInListening = false;
        _isListening = false;
        _lastReplyText = reason;
      });
    }
    if (wakeForCommand && _requireWakeWord) {
      _activateAwakeWindow();
    }
    if (_handsFreeEnabled) {
      _scheduleRestartListening(delayMs: 350);
    }
  }

  Future<void> _startBargeInListening() async {
    if (!_handsFreeEnabled || !_voiceBargeInEnabled || !_speechAvailable || !_isSpeaking || _isListening) {
      return;
    }
    _isBargeInListening = true;
    try {
      await _setSpeechBeepMuted(true);
      await _speech.listen(
        listenOptions: stt.SpeechListenOptions(
          localeId: 'vi_VN',
          listenFor: const Duration(seconds: 20),
          pauseFor: const Duration(seconds: 3),
          listenMode: stt.ListenMode.dictation,
          partialResults: true,
          cancelOnError: false,
        ),
        onResult: (result) {
          if (!mounted) return;
          final words = result.recognizedWords.trim();
          if (words.isEmpty) return;

          // Nếu TTS vừa đọc xong trong lúc câu nói tới -> xử lý như lệnh bình thường, không bỏ sót!
          if (!_isSpeaking) {
            _isBargeInListening = false;
            _sessionTranscript = words;
            setState(() => _lastHeardText = words);
            if (result.finalResult && !_sessionHandled) {
              _sessionHandled = true;
              _partialCommitTimer?.cancel();
              _sessionTranscript = '';
              _handleVoiceTranscript(words);
            } else {
              _partialCommitTimer?.cancel();
              _partialCommitTimer = Timer(const Duration(milliseconds: 1100), () {
                if (!mounted || _sessionHandled || _sessionTranscript.trim().isEmpty) return;
                _sessionHandled = true;
                final committed = _sessionTranscript;
                _sessionTranscript = '';
                _speech.stop();
                _handleVoiceTranscript(committed);
              });
            }
            return;
          }

          final bargeCmd = CookingVoiceParser.parseBargeIn(words);
          if (bargeCmd.action == CookingVoiceAction.ignored) return;

          setState(() => _lastHeardText = words);
          if (bargeCmd.action == CookingVoiceAction.dismissAlarm) {
            _stopAlarm(announce: false);
            _interruptSpeaking(
              reason: '🔕 Đã tắt báo thức theo lệnh giọng nói.',
              wakeForCommand: true,
            );
          } else if (bargeCmd.action == CookingVoiceAction.stopSpeaking || bargeCmd.action == CookingVoiceAction.wakeUp) {
            _interruptSpeaking(
              reason: '🎙️ Đã ngắt giọng đọc theo lệnh "$words". Mời bạn nói yêu cầu mới.',
              wakeForCommand: true,
            );
          } else if (bargeCmd.action == CookingVoiceAction.stopListening) {
            _disableHandsFreeMode();
          } else {
            // Lệnh điều khiển trực tiếp khi đang đọc (VD: "Trợ lý, bước tiếp theo")
            _interruptSpeaking(wakeForCommand: false).then((_) {
              if (mounted) _handleVoiceTranscript(words);
            });
          }
        },
      );
      if (mounted) setState(() => _isListening = true);
    } catch (_) {
      _isBargeInListening = false;
      if (mounted) setState(() => _isListening = false);
    }
  }

  Future<void> _speak(String text) async {
    final clean = CookingVoiceAssistantHelper.cleanForSpeech(text);
    if (clean.isEmpty) return;
    if (mounted) {
      setState(() => _lastReplyText = clean);
    }
    if (!_ttsEnabled) {
      if (_handsFreeEnabled) _scheduleRestartListening(delayMs: 500);
      return;
    }
    try {
      _listenRestartTimer?.cancel();
      _bargeInDelayTimer?.cancel();
      await _speech.stop();
      if (mounted) {
        setState(() {
          _isListening = false;
          _isSpeaking = true;
        });
      }
      await _tts.stop();
      await _tts.speak(clean);
      _ttsSafetyTimer?.cancel();
      _ttsSafetyTimer = Timer(const Duration(seconds: 12), () {
        if (!mounted || !_isSpeaking) return;
        setState(() {
          _isSpeaking = false;
          _isBargeInListening = false;
          _isListening = false;
        });
        if (_handsFreeEnabled) {
          _scheduleRestartListening(delayMs: 300);
        }
      });

      // Thử bật Voice Barge-in sau 450ms để người dùng có thể nói "Dừng đọc" / "Thôi" ngắt loa
      if (_handsFreeEnabled && _voiceBargeInEnabled && _speechAvailable) {
        _bargeInDelayTimer = Timer(const Duration(milliseconds: 450), () {
          if (mounted && _isSpeaking && _handsFreeEnabled && _voiceBargeInEnabled) {
            _startBargeInListening();
          }
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isSpeaking = false);
      if (_handsFreeEnabled) _scheduleRestartListening(delayMs: 650);
    }
  }

  void _activateAwakeWindow() {
    _awakeTimeoutTimer?.cancel();
    if (mounted) {
      setState(() => _isAwakeForCommand = true);
    }
    _awakeTimeoutTimer = Timer(const Duration(seconds: 15), () {
      if (mounted && _isAwakeForCommand) {
        setState(() {
          _isAwakeForCommand = false;
          _lastReplyText = 'Đã hết thời gian chờ yêu cầu. Khi nào cần bạn gọi lại "Trợ lý" nhé.';
        });
      }
    });
  }

  Future<void> _handleVoiceTranscript(String transcript) async {
    if (_isHandlingVoice) return;
    final cmd = CookingVoiceParser.parse(
      transcript,
      requireWakeWord: _requireWakeWord,
      isAwakeForCommand: _isAwakeForCommand,
    );
    if (cmd.action == CookingVoiceAction.ignored) {
      try {
        await _speech.stop();
      } catch (_) {}
      if (mounted) {
        setState(() {
          _isListening = false;
          _isBargeInListening = false;
        });
        if (_handsFreeEnabled && !_isSpeaking) {
          _scheduleRestartListening(delayMs: 350);
        }
      }
      return;
    }

    _isHandlingVoice = true;
    try {
      // Nếu vừa gọi "Trợ lý" ở nhịp 1 -> bật cửa sổ chờ yêu cầu nhịp 2
      if (cmd.action == CookingVoiceAction.wakeUp) {
        _activateAwakeWindow();
        await HapticFeedback.selectionClick();
        await _speak('Dạ, tôi nghe đây! Bạn cần tôi làm gì?');
        return;
      }

      // Đã nhận được yêu cầu hợp lệ -> tắt trạng thái chờ nhịp 2 sau khi thực thi
      if (_isAwakeForCommand) {
        _awakeTimeoutTimer?.cancel();
        if (mounted) setState(() => _isAwakeForCommand = false);
      }

      switch (cmd.action) {
        case CookingVoiceAction.wakeUp:
          break;

        case CookingVoiceAction.stopSpeaking:
          await _interruptSpeaking(reason: 'Đã dừng đọc.', wakeForCommand: false);
          break;

        case CookingVoiceAction.dismissAlarm:
          await _stopAlarm(announce: false);
          await _speak('Đã tắt báo thức. Nói đã xong khi bạn sẵn sàng chuyển bước nhé.');
          break;

        case CookingVoiceAction.stopListening:
          await _disableHandsFreeMode(announce: true);
          break;

        case CookingVoiceAction.goToStep:
          final targetNum = cmd.stepNumber ?? 1;
          if (targetNum < 1 || targetNum > _steps.length) {
            await _speak('Món này chỉ có ${_steps.length} bước thôi.');
          } else {
            final isReadingSameStep = (targetNum - 1) == _currentStepIndex;
            _goToStep(targetNum);
            final s = _steps[_currentStepIndex];
            final st = _session.timerForStep(_currentStepIndex);
            final timerNote = (!isReadingSameStep && s.needsTimer && !st.isRunning)
                ? ' Đồng hồ đã sẵn sàng ${_formatTimeSpoken(st.remainingSeconds)}, khi nào cần bấm giờ hãy gọi tôi nhé.'
                : '';
            await _speak('${s.title}: ${s.description}.$timerNote');
          }
          break;

        case CookingVoiceAction.countSteps:
          await _speak('Món này có tổng cộng ${_steps.length} bước. Bạn đang ở bước ${_currentStepIndex + 1}.');
          break;

        case CookingVoiceAction.goToFirstStep:
          if (_steps.isNotEmpty) {
            _goToStep(1);
            final step = _steps[0];
            await _speak('Đã quay về bước ban đầu, ${step.title}: ${step.description}');
          }
          break;

        case CookingVoiceAction.goToLastStep:
          if (_steps.isNotEmpty) {
            _goToStep(_steps.length);
            final step = _steps[_steps.length - 1];
            await _speak('Đã chuyển đến bước cuối cùng, ${step.title}: ${step.description}');
          }
          break;

        case CookingVoiceAction.goToBatch:
          final batchNum = cmd.stepNumber ?? 1;
          final batchPrefix = 'mẻ $batchNum/';
          final idx = _steps.indexWhere((s) => s.title.toLowerCase().contains(batchPrefix));
          if (idx >= 0) {
            _goToStep(idx + 1);
            final step = _steps[idx];
            await _speak('Đã chuyển đến ${step.title}: ${step.description}');
          } else {
            await _speak('Không tìm thấy mẻ thứ $batchNum trong danh sách nấu.');
          }
          break;

        case CookingVoiceAction.nextStep:
          if (_currentStepIndex < _steps.length - 1) {
            _nextStep();
            final s = _steps[_currentStepIndex];
            final st = _session.timerForStep(_currentStepIndex);
            final timerNote = (s.needsTimer && !st.isRunning)
                ? ' Đồng hồ đã sẵn sàng ${_formatTimeSpoken(st.remainingSeconds)}, khi nào cần bấm giờ hãy gọi tôi nhé.'
                : '';
            await _speak('Chuyển sang ${s.title}: ${s.description}.$timerNote');
          } else {
            await _speak('Bạn đang ở bước cuối cùng rồi. Nói nấu xong rồi để hoàn thành nhé.');
          }
          break;

        case CookingVoiceAction.previousStep:
          if (_currentStepIndex > 0) {
            _previousStep();
            final s = _steps[_currentStepIndex];
            await _speak('Quay lại ${s.title}: ${s.description}');
          } else {
            await _speak('Bạn đang ở bước đầu tiên rồi.');
          }
          break;

        case CookingVoiceAction.repeatStep:
          if (_steps.isNotEmpty) {
            final s = _steps[_currentStepIndex];
            await _speak('${s.title}: ${s.description}');
          }
          break;

        case CookingVoiceAction.startTimer:
          if (!_showTimerForCurrentStep) {
            await _speak('Bước này là bước chuẩn bị nên không có đồng hồ sẵn. Nếu muốn, bạn hãy nói hẹn giờ mấy phút nhé.');
            break;
          }
          _startTimer();
          await _speak('Bắt đầu đếm ngược ${_formatTimeSpoken(_remainingSeconds)} cho ${_steps[_currentStepIndex].title}. Hết giờ tôi sẽ báo thức ngay.');
          break;

        case CookingVoiceAction.pauseTimer:
          _pauseTimer();
          await _speak('Đã tạm dừng đồng hồ. Còn lại ${_formatTimeSpoken(_remainingSeconds)}.');
          break;

        case CookingVoiceAction.cancelTimer:
          _session.cancelTimerForStep(_currentStepIndex);
          await _speak('Đã bỏ đồng hồ đếm ngược.');
          break;

        case CookingVoiceAction.setTimer:
          final sec = cmd.durationSeconds ?? 60;
          _setCustomTimer(sec);
          await _speak('Đã đặt hẹn giờ ${_formatTimeSpoken(sec)} và bắt đầu đếm ngược.');
          break;

        case CookingVoiceAction.addTime:
          final sec = cmd.durationSeconds ?? 60;
          _addTimerSeconds(sec);
          await _speak('Đã cộng thêm ${_formatTimeSpoken(sec)}. Tổng thời gian còn lại là ${_formatTimeSpoken(_remainingSeconds)}.');
          break;

        case CookingVoiceAction.checkTime:
          await _speak('Bước hiện tại còn ${_formatTimeSpoken(_remainingSeconds)}.');
          break;

        case CookingVoiceAction.finishCooking:
          await _speak('Chúc mừng bạn đã hoàn thành món ăn! Bạn có thể nói thêm vào nhật ký bữa nào hoặc bỏ qua nhé.');
          if (mounted && !_isCompletionDialogOpen) _showCompletionDialog();
          break;

        case CookingVoiceAction.logCompletedMeal:
          if (_isCompletionDialogOpen) {
            final mealType = cmd.cleanedText.isNotEmpty ? cmd.cleanedText : 'lunch';
            await _logMeal(mealType);
            if (_completionDialogContext != null && _completionDialogContext!.mounted) {
              Navigator.pop(_completionDialogContext!);
            }
            _isCompletionDialogOpen = false;
            _completionDialogContext = null;
            if (mounted) Navigator.pop(context);
          } else {
            await _speak('Hãy mở bảng hoàn thành trước khi thêm vào nhật ký nhé.');
          }
          break;

        case CookingVoiceAction.dismissCompletionDialog:
          if (_isCompletionDialogOpen) {
            _session.clearSession();
            if (_completionDialogContext != null && _completionDialogContext!.mounted) {
              Navigator.pop(_completionDialogContext!);
            }
            _isCompletionDialogOpen = false;
            _completionDialogContext = null;
            if (mounted) Navigator.pop(context);
          }
          break;

        case CookingVoiceAction.askChatbot:
          final step = _steps.isNotEmpty ? _steps[_currentStepIndex] : null;
          final reply = await CookingVoiceAssistantHelper.answerCookingQuestion(
            cmd.cleanedText,
            recipe: _recipe,
            currentStepTitle: step?.title ?? 'Bước hiện tại',
            currentStepDescription: step?.description ?? '',
          );
          // Nếu không nhận diện được (reply == null) -> im lặng hoàn toàn, không đọc dài dòng
          if (reply != null && reply.trim().isNotEmpty) {
            await _speak(reply);
          }
          break;

        case CookingVoiceAction.ignored:
          break;
      }
    } finally {
      _isHandlingVoice = false;
      if (mounted && _handsFreeEnabled && !_isSpeaking && !_isListening) {
        _scheduleRestartListening(delayMs: 550);
      }
    }
  }

  String _formatTimeSpoken(int totalSeconds) {
    final m = totalSeconds ~/ 60;
    final s = totalSeconds % 60;
    if (m > 0 && s > 0) return '$m phút $s giây';
    if (m > 0) return '$m phút';
    return '$s giây';
  }

  void _goToStep(int stepNumber) {
    final targetIdx = (stepNumber - 1).clamp(0, _steps.length - 1);
    // KHÔNG dừng hay reset bất kỳ đồng hồ nào đang chạy!
    _session.selectStep(targetIdx);
  }

  void _previousStep() {
    if (_currentStepIndex <= 0) return;
    _session.selectStep(_currentStepIndex - 1);
  }

  void _setCustomTimer(int seconds) {
    _session.setCustomTimerForStep(_currentStepIndex, seconds);
  }

  void _addTimerSeconds(int seconds) {
    _session.addSecondsToStep(_currentStepIndex, seconds);
  }

  List<CookingStep> _parseStepsFromRecipe(Map<String, dynamic> recipe) {
    final totalMinutes = (recipe['time'] ?? recipe['cooking_time_min'] ?? 20) as int;
    final instructions = (recipe['instructions'] ?? '') as String;
    final rawSteps = recipe['steps'];

    final parsedSteps = <CookingStep>[];

    // 1. Ưu tiên đọc danh sách các bước có cấu trúc từ công thức người dùng tạo
    if (rawSteps is List && rawSteps.isNotEmpty) {
      for (int i = 0; i < rawSteps.length; i++) {
        final s = rawSteps[i];
        if (s is Map) {
          final customTitle = (s['title'] ?? '').toString().trim();
          final stepTitle = customTitle.isNotEmpty ? customTitle : 'Bước ${i + 1}';
          final text = (s['step'] ?? s['description'] ?? s['title'] ?? '').toString();
          final hasExplicitTimer = s['needsTimer'] is bool;
          final bool needsTimer = hasExplicitTimer
              ? (s['needsTimer'] as bool)
              : CookingStep.shouldHaveTimer(stepTitle, text);
          int stepSec = 0;
          if (needsTimer) {
            final mins = (s['timeMinutes'] is num)
                ? (s['timeMinutes'] as num).toInt()
                : ((s['time'] is num) ? (s['time'] as num).toInt() : 0);
            if (mins > 0) {
              stepSec = mins * 60;
            } else {
              final minMatch = RegExp(r'(\d+)\s*(?:phút|p\b)', caseSensitive: false).firstMatch(text);
              final secMatch = RegExp(r'(\d+)\s*(?:giây|s\b)', caseSensitive: false).firstMatch(text);
              if (minMatch != null) {
                stepSec = (int.tryParse(minMatch.group(1)!) ?? 5) * 60;
              } else if (secMatch != null) {
                stepSec = int.tryParse(secMatch.group(1)!) ?? 60;
              } else {
                stepSec = 300;
              }
            }
          }
          parsedSteps.add(CookingStep(
            title: stepTitle,
            description: text,
            seconds: needsTimer ? max(stepSec, 10) : 0,
            needsTimer: needsTimer,
          ));
        } else if (s is String) {
          final bool needsTimer = CookingStep.shouldHaveTimer('Bước ${i + 1}', s);
          int stepSec = 0;
          if (needsTimer) {
            final minMatch = RegExp(r'(\d+)\s*(?:phút|p\b)', caseSensitive: false).firstMatch(s);
            final secMatch = RegExp(r'(\d+)\s*(?:giây|s\b)', caseSensitive: false).firstMatch(s);
            if (minMatch != null) {
              stepSec = (int.tryParse(minMatch.group(1)!) ?? 5) * 60;
            } else if (secMatch != null) {
              stepSec = int.tryParse(secMatch.group(1)!) ?? 60;
            } else {
              stepSec = 300;
            }
          }
          parsedSteps.add(CookingStep(
            title: 'Bước ${i + 1}',
            description: s,
            seconds: needsTimer ? max(stepSec, 10) : 0,
            needsTimer: needsTimer,
          ));
        }
      }
    } else if (instructions.isNotEmpty) {
      // Split by newlines or by step prefixes (e.g. Bước X: or 1.)
      List<String> rawParts = [];
      if (instructions.contains('\n')) {
        rawParts = instructions.split(RegExp(r'\r?\n')).map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
      } else {
        final stepRegex = RegExp(r'(?:^|\.\s+|\s+)(?=(?:Bước\s*\d+[:\s]|\d+[\.\)]\s+))', caseSensitive: false);
        rawParts = instructions.split(stepRegex).map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
      }

      for (int i = 0; i < rawParts.length; i++) {
        final line = rawParts[i];
        if (line.isEmpty) continue;

        int stepSec = 0;
        final minMatch = RegExp(r'(\d+)\s*(?:phút|p\b)', caseSensitive: false).firstMatch(line);
        final secMatch = RegExp(r'(\d+)\s*(?:giây|s\b)', caseSensitive: false).firstMatch(line);
        if (minMatch != null) {
          stepSec = (int.tryParse(minMatch.group(1)!) ?? 0) * 60;
        } else if (secMatch != null) {
          stepSec = int.tryParse(secMatch.group(1)!) ?? 0;
        }

        String title = 'Bước ${i + 1}';
        String description = line;

        // Split "Bước 1: Sơ chế nguyên liệu tươi (5 phút) - Đậu hũ rửa sạch..."
        final dashIdx = line.indexOf(' - ');
        if (dashIdx != -1) {
          title = line.substring(0, dashIdx).trim();
          description = line.substring(dashIdx + 3).trim();
        } else {
          final colonIdx = line.indexOf(': ');
          if (colonIdx != -1 && colonIdx < 40) {
            title = line.substring(0, colonIdx).trim();
            description = line.substring(colonIdx + 2).trim();
          }
        }

        parsedSteps.add(CookingStep(
          title: title,
          description: description,
          seconds: stepSec,
          needsTimer: CookingStep.shouldHaveTimer(title, description),
        ));
      }
    }

    // Chỉ dùng fallback 5 bước mẫu khi công thức hoàn toàn KHÔNG CÓ bước nào
    if (parsedSteps.isEmpty) {
      final dishName = (recipe['title'] ?? 'Món ăn').toString().replaceAll(RegExp(r'^[\u{1F300}-\u{1F9FF}\u{2600}-\u{26FF}\u{2700}-\u{27BF}\s]+', unicode: true), '').trim();
      parsedSteps.clear();
      parsedSteps.addAll([
        CookingStep(
          title: 'Bước 1: Sơ chế nguyên liệu tươi',
          description: 'Rửa sạch toàn bộ các nguyên liệu cho món $dishName. Thái lát hoặc cắt khúc vừa ăn, để ráo nước.',
          seconds: max((totalMinutes * 0.2).round() * 60, 180),
          needsTimer: false,
        ),
        CookingStep(
          title: 'Bước 2: Tẩm ướp gia vị thanh đạm',
          description: 'Ướp nguyên liệu với muối hồng, tiêu đen xay, hành tỏi băm nhỏ trong khoảng 5 phút cho ngấm gia vị.',
          seconds: max((totalMinutes * 0.25).round() * 60, 180),
          needsTimer: true,
        ),
        CookingStep(
          title: 'Bước 3: Chế biến nhiệt chính',
          description: 'Tiến hành nấu/xào/áp chảo/hấp chín ở nhiệt độ vừa phải để giữ trọn độ mọng nước và dưỡng chất.',
          seconds: max((totalMinutes * 0.35).round() * 60, 300),
          needsTimer: true,
        ),
        CookingStep(
          title: 'Bước 4: Nêm nếm & Hoàn thiện hương vị',
          description: 'Nêm nếm lại gia vị thanh đạm, đảo đều tay cho ngấm sâu và hòa quyện các thành phần.',
          seconds: max((totalMinutes * 0.15).round() * 60, 120),
          needsTimer: false,
        ),
        CookingStep(
          title: 'Bước 5: Bày biện & Thưởng thức',
          description: 'Bày món $dishName ra đĩa, rắc hành ngò hoặc tiêu xay thơm lừng và thưởng thức ngay khi còn nóng ấm.',
          seconds: 120,
          needsTimer: false,
        ),
      ]);
    }

    // Allocate default duration if any step has 0 seconds
    final totalSec = max(totalMinutes * 60, parsedSteps.length * 60);
    final zeroCount = parsedSteps.where((s) => s.seconds <= 0).length;
    final allocatedSec = parsedSteps.fold<int>(0, (sum, s) => sum + s.seconds);
    final remainingForZeros = max(totalSec - allocatedSec, zeroCount * 120);
    final perZeroStepSec = zeroCount > 0 ? (remainingForZeros ~/ zeroCount) : 180;

    return parsedSteps.map((s) {
      final sec = s.seconds > 0 ? s.seconds : perZeroStepSec;
      return CookingStep(
        title: s.title,
        description: s.description,
        seconds: max(sec, 60), // at least 1 minute
        needsTimer: s.needsTimer,
      );
    }).toList();
  }

  @override
  void dispose() {
    _session.removeListener(_onSessionChanged);
    if (_session.onStepAlarmTriggered == _onStepAlarmTriggered) {
      _session.onStepAlarmTriggered = null;
    }
    // KHÔNG hủy đồng hồ trong _session -> để đồng hồ chạy nền + hiện bong bóng nổi!
    _session.isCookingScreenOpen = false;
    _listenRestartTimer?.cancel();
    _partialCommitTimer?.cancel();
    _awakeTimeoutTimer?.cancel();
    _bargeInDelayTimer?.cancel();
    _listeningWatchdogTimer?.cancel();
    _ttsSafetyTimer?.cancel();
    _stopProximityListener();
    _speech.stop();
    _tts.stop();
    _setSpeechBeepMuted(false);
    try {
      WakelockPlus.disable();
    } catch (_) {}
    super.dispose();
  }

  void _startTimer() {
    _session.startTimerForStep(_currentStepIndex);
  }

  Future<void> _stopAlarm({bool announce = false}) async {
    _session.dismissAllAlarms();
    _ttsSafetyTimer?.cancel();
    try {
      await _tts.stop();
    } catch (_) {}
    if (mounted && _isSpeaking) {
      setState(() => _isSpeaking = false);
    }
    if (announce) {
      await _speak('Đã tắt báo thức.');
    } else if (_handsFreeEnabled && !_isSpeaking) {
      _scheduleRestartListening(delayMs: 350);
    }
  }

  double _value(dynamic value) => value is num ? value.toDouble() : double.tryParse('$value') ?? 0;
  double get _portionScale {
    final scale = _value(_recipe['portionScale']);
    return scale <= 0 ? 1 : scale.clamp(.1, 5).toDouble();
  }

  void _pauseTimer() {
    _session.pauseTimerForStep(_currentStepIndex);
  }

  void _toggleTimer() {
    _session.toggleTimerForStep(_currentStepIndex);
  }

  void _nextStep() {
    // KHÔNG dừng hay reset đồng hồ của bước cũ -> cho phép chạy song song nhiều bước!
    if (_currentStepIndex < _steps.length - 1) {
      _session.selectStep(_currentStepIndex + 1);
    } else {
      _showCompletionDialog();
    }
  }

  void _showCompletionDialog() {
    _session.dismissAllAlarms();
    final recipe = _recipe;
    final title = recipe['title'] ?? 'Món ăn';
    final kcal = (_value(recipe['kcal']) * _portionScale).round();
    final pro = (_value(recipe['protein']) * _portionScale).round();

    final achievementFuture = _recordCookingAchievement(title);
    final rawIngredients = (recipe['ingredients'] as List?) ?? const [];
    final mealPrepBoxes = (recipe['mealPrepBoxes'] as List?)
            ?.whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList() ??
        const <Map<String, dynamic>>[];
    bool storedMealPrepBoxes = false;

    // Tự động trừ nguyên liệu đã dùng khỏi tủ lạnh trong nền (không cần nút bấm thủ công)
    if (rawIngredients.isNotEmpty) {
      SmartFridgeScreen.deductRecipeIngredients(rawIngredients);
    }

    _isCompletionDialogOpen = true;
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        _completionDialogContext = ctx;
        return StatefulBuilder(
          builder: (ctx, setDlgState) => AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('🎉 Chúc mừng!', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 22)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Bạn đã hoàn thành món', style: AppTypography.bodyMedium(color: AppColors.onSurfaceVariant)),
            const SizedBox(height: 4),
            Text(title, textAlign: TextAlign.center, style: AppTypography.headline(color: AppColors.primary).copyWith(fontSize: 18)),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  Text('🔥 $kcal kcal', style: const TextStyle(fontWeight: FontWeight.bold)),
                  Text('💪 ${pro}g Protein', style: const TextStyle(fontWeight: FontWeight.bold)),
                ],
              ),
            ),
            const SizedBox(height: 16),
            FutureBuilder<Map<String, dynamic>?>(
              future: achievementFuture,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return Container(
                    padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 14),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.primary)),
                        SizedBox(width: 10),
                        Text('Đang cập nhật chuỗi streak...', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
                      ],
                    ),
                  );
                }
                final res = snapshot.data;
                if (res != null && res.containsKey('streak')) {
                  final streak = res['streak']['consecutiveDays'];
                  final badges = res['newlyAwardedBadges'] as List? ?? [];
                  return Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.primary.withValues(alpha: 0.3)),
                    ),
                    child: Column(
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Text('🔥 ', style: TextStyle(fontSize: 18)),
                            Text('Chuỗi nấu liên tục: $streak ngày!', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: AppColors.primary)),
                          ],
                        ),
                        if (badges.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text('🏆 Mở khóa: ${badges.map((b) => b['name']).join(', ')}!', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13, color: Colors.amber)),
                        ],
                      ],
                    ),
                  );
                }
                return Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Center(
                    child: Text('✅ Đã ghi nhận nấu xong vào hồ sơ!', style: TextStyle(fontWeight: FontWeight.bold, color: AppColors.primary)),
                  ),
                );
              },
            ),
          ],
        ),
        actions: [
          if (mealPrepBoxes.isNotEmpty)
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: storedMealPrepBoxes ? Colors.grey.shade600 : const Color(0xFF0284C7),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: storedMealPrepBoxes
                    ? null
                    : () async {
                        final count = await SmartFridgeScreen.storeMealPrepBoxesToFreezer(mealPrepBoxes);
                        setDlgState(() => storedMealPrepBoxes = true);
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('🍱 Đã cất $count loại hộp Meal Prep vào Ngăn đông Tủ lạnh!'),
                              backgroundColor: const Color(0xFF0284C7),
                              behavior: SnackBarBehavior.floating,
                            ),
                          );
                        }
                      },
                icon: Icon(storedMealPrepBoxes ? Icons.check_circle : Icons.ac_unit_rounded),
                label: Text(
                  storedMealPrepBoxes
                      ? 'ĐÃ CẤT HỘP VÀO NGĂN ĐÔNG'
                      : 'CẤT HỘP NHỰA VÀO NGĂN ĐÔNG TỦ LẠNH',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ),
          if (mealPrepBoxes.isEmpty)
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => _chooseMealAndLog(ctx),
                icon: const Icon(Icons.bookmark_add_outlined),
                label: const Text('ĐÃ ĂN MÓN NÀY - THÊM VÀO NHẬT KÝ'),
              ),
            ),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: AppColors.onPrimary,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: () {
                _session.clearSession();
                _isCompletionDialogOpen = false;
                _completionDialogContext = null;
                Navigator.pop(ctx);
                Navigator.pop(context);
              },
              child: const Text('HOÀN TẤT', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ),
        ],
      ),
      );
      },
    ).then((_) {
      _isCompletionDialogOpen = false;
      _completionDialogContext = null;
    });
  }

  Future<Map<String, dynamic>?> _recordCookingAchievement(String title) async {
    try {
      final now = DateTime.now();
      final todayStr = "${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}";
      final res = await ApiService.recordCookingDay(
        cookedOn: todayStr,
        note: 'Nấu món: $title hoàn thành',
      );
      // Immediately refresh global achievements model
      BadgesAndReportModel.instance.fetchAchievementsData();
      return res;
    } catch (e) {
      debugPrint('Error recording cooking achievement: $e');
      BadgesAndReportModel.instance.fetchAchievementsData();
      return null;
    }
  }

  Future<void> _logMeal(String mealType) async {
    final recipe = _recipe;
    _session.clearSession();
    final now = DateTime.now();
    final date = '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    try {
      await ApiService.addNutritionLog({
        'logDate': date, 'mealType': mealType, 'foodName': recipe['title'] ?? 'Món EatGym',
        'servingSize': 1, 'servingUnit': 'phần',
        'calories': _value(recipe['kcal']) * _portionScale,
        'protein': _value(recipe['protein']) * _portionScale,
        'carbs': _value(recipe['carbs']) * _portionScale,
        'fat': _value(recipe['fat']) * _portionScale,
      });
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Đã thêm món vào Nhật ký dinh dưỡng.')));
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Chưa thể ghi nhật ký: $error')));
    }
  }

  void _chooseMealAndLog(BuildContext dialogContext) {
    const meals = {'breakfast': 'Bữa sáng', 'lunch': 'Bữa trưa', 'dinner': 'Bữa tối', 'snack': 'Ăn vặt'};
    showModalBottomSheet(
      context: dialogContext,
      builder: (sheetContext) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
        const ListTile(title: Text('Thêm vào bữa nào?', style: TextStyle(fontWeight: FontWeight.bold))),
        for (final item in meals.entries)
          ListTile(title: Text(item.value), onTap: () { Navigator.pop(sheetContext); Navigator.pop(dialogContext); _logMeal(item.key); }),
      ])),
    );
  }

  String _formatTime(int totalSeconds) {
    final minutes = totalSeconds ~/ 60;
    final seconds = totalSeconds % 60;
    return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final recipe = _recipe;
    final title = recipe['title'] ?? 'Món ăn dinh dưỡng';
    final currentStep = _steps.isNotEmpty ? _steps[_currentStepIndex] : null;
    final nextStep =
        (_currentStepIndex < _steps.length - 1) ? _steps[_currentStepIndex + 1] : null;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: theme.scaffoldBackgroundColor,
        leading: IconButton(
          tooltip: 'Quay lại',
          icon: Icon(Icons.arrow_back_ios_new_rounded, size: 18, color: scheme.onSurface),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: Text(
          'Bước ${_currentStepIndex + 1} / ${_steps.length}',
          style: theme.textTheme.labelMedium?.copyWith(color: scheme.onSurfaceVariant),
        ),
        centerTitle: true,
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: InkWell(
              onTap: _toggleHandsFreeMode,
              borderRadius: BorderRadius.circular(20),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: _handsFreeEnabled
                      ? const Color(0xFF0F766E)
                      : scheme.surfaceContainerHighest.withValues(alpha: 0.7),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: _handsFreeEnabled ? const Color(0xFF0F766E) : scheme.outline,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      _handsFreeEnabled
                          ? (_isListening ? Icons.mic_rounded : Icons.hearing_rounded)
                          : Icons.mic_none_rounded,
                      size: 16,
                      color: _handsFreeEnabled ? Colors.white : scheme.onSurface,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      _handsFreeEnabled ? 'Rảnh tay' : 'Giọng nói',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: _handsFreeEnabled ? Colors.white : scheme.onSurface,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: AppSpacing.screenHorizontal,
          child: AppEntrance(
            child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: AppSpacing.xxs),

              // Title
              Text(
                title.toString(),
                style: theme.textTheme.headlineMedium,
              ),
              const SizedBox(height: AppSpacing.sm),

              // Nutrition Chips
              _buildNutritionRow(),
              const SizedBox(height: AppSpacing.sm),

              // Thanh chuyển nhanh các bước + đồng hồ chạy song song
              _buildStepSelectorStrip(),
              const SizedBox(height: AppSpacing.md),

              // Trợ lý Giọng nói Rảnh tay Banner
              _buildHandsFreeVoiceBar(),
              const SizedBox(height: AppSpacing.md),

              // Banner Báo thức khi bất kỳ bước nào hết giờ
              if (_isAlarmRinging) ...[
                _buildAlarmRingingBanner(),
                const SizedBox(height: AppSpacing.md),
              ],

              // Circular Countdown Timer (chỉ hiển thị với bước cần ướp/nấu/nướng/hấp... hoặc khi user tự hẹn giờ)
              if (_showTimerForCurrentStep) ...[
                Center(child: _buildCircularTimer()),
                const SizedBox(height: AppSpacing.xl),
              ] else ...[
                _buildPrepStepNotice(),
                const SizedBox(height: AppSpacing.md),
              ],

              // Current Step Card
              if (currentStep != null) _buildCurrentStepCard(currentStep),
              const SizedBox(height: AppSpacing.sm),

              // Next Step Card
              _buildNextStepCard(nextStep),
              const SizedBox(height: AppSpacing.xl),

              // Bottom Buttons
              _buildBottomButtons(),
              const SizedBox(height: AppSpacing.xl),
            ],
          ),
          ),
        ),
      ),
    );
  }

  Widget _buildHandsFreeVoiceBar() {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    if (!_handsFreeEnabled) {
      return InkWell(
        onTap: _toggleHandsFreeMode,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: BoxDecoration(
            color: const Color(0xFF0F766E).withValues(alpha: isDark ? 0.18 : 0.08),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFF0F766E).withValues(alpha: 0.35)),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: const BoxDecoration(
                  color: Color(0xFF0F766E),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.mic_rounded, color: Colors.white, size: 18),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Bật Trợ lý Giọng nói Rảnh tay',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: const Color(0xFF0F766E),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Ra lệnh "Bước tiếp theo", "Hẹn giờ 3 phút" hoặc hỏi Chatbot không cần chạm tay',
                      style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: Color(0xFF0F766E)),
            ],
          ),
        ),
      );
    }

    final statusLabel = _isSpeaking
        ? '🔊 Đang đọc phản hồi...'
        : (_isAwakeForCommand
            ? '🟢 Đã nghe gọi! Mời bạn nói yêu cầu...'
            : (_requireWakeWord
                ? (_isListening ? '🎙️ Đang chờ gọi "Trợ lý"...' : '⏳ Sẵn sàng chờ gọi "Trợ lý"...')
                : (_isListening ? '🎙️ Đang nghe lệnh giọng nói...' : '⏳ Sẵn sàng lắng nghe...')));

    final borderColor = _isAwakeForCommand ? const Color(0xFF16A34A) : const Color(0xFF0F766E);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: borderColor.withValues(alpha: isDark ? 0.22 : 0.09),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor, width: _isAwakeForCommand ? 1.8 : 1.3),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                _isSpeaking ? Icons.volume_up_rounded : Icons.mic_rounded,
                color: borderColor,
                size: 18,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  statusLabel,
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: borderColor,
                  ),
                ),
              ),
              IconButton(
                icon: Icon(
                  _ttsEnabled ? Icons.volume_up_outlined : Icons.volume_off_outlined,
                  size: 19,
                  color: borderColor,
                ),
                tooltip: _ttsEnabled ? 'Tắt đọc loa' : 'Bật đọc loa',
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                onPressed: () {
                  setState(() => _ttsEnabled = !_ttsEnabled);
                  if (!_ttsEnabled) _tts.stop();
                },
              ),
              const SizedBox(width: 10),
              IconButton(
                icon: const Icon(Icons.power_settings_new_rounded, size: 19, color: Colors.redAccent),
                tooltip: 'Tắt chế độ rảnh tay',
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                onPressed: () => _disableHandsFreeMode(),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: Text(
                  _isSpeaking
                      ? '👋 Vẫy tay qua đầu máy hoặc nói "Dừng đọc" / "Thôi" để ngắt loa'
                      : (_requireWakeWord
                          ? (_isAwakeForCommand
                              ? 'Nói yêu cầu ngay (VD: "Tạm dừng", "Đã xong", "Quay lại", "Đọc lại")'
                              : 'Gọi "Trợ lý" (hoặc vẫy tay qua đầu máy) rồi nói yêu cầu')
                          : 'Nghe trực tiếp mọi lệnh nấu ăn & hỏi Chatbot'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontSize: 11,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              GestureDetector(
                onTap: () => setState(() => _voiceBargeInEnabled = !_voiceBargeInEnabled),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(
                    color: _voiceBargeInEnabled
                        ? const Color(0xFF0F766E).withValues(alpha: 0.14)
                        : scheme.surface,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFF0F766E).withValues(alpha: 0.4)),
                  ),
                  child: Text(
                    _voiceBargeInEnabled ? 'Ngắt giọng: Bật' : 'Ngắt giọng: Tắt',
                    style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF0F766E),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              GestureDetector(
                onTap: () {
                  setState(() {
                    _requireWakeWord = !_requireWakeWord;
                    if (!_requireWakeWord) _isAwakeForCommand = false;
                  });
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: _requireWakeWord
                        ? const Color(0xFF0F766E)
                        : scheme.surface,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFF0F766E).withValues(alpha: 0.4)),
                  ),
                  child: Text(
                    _requireWakeWord ? 'Gọi "Trợ lý"' : 'Nghe thẳng',
                    style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w700,
                      color: _requireWakeWord ? Colors.white : const Color(0xFF0F766E),
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (_lastHeardText.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              'Bạn: "$_lastHeardText"',
              style: theme.textTheme.bodySmall?.copyWith(
                fontStyle: FontStyle.italic,
                color: scheme.onSurface,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],
          if (_lastReplyText.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              '🤖 $_lastReplyText',
              style: theme.textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w600,
                color: scheme.onSurface,
              ),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
          ],
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                'Trợ lý, đếm giờ ướp',
                'Trợ lý, tạm dừng',
                'Trợ lý, đã xong',
                'Trợ lý, quay lại',
                'Trợ lý, đọc lại',
              ].map((sample) {
                return Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ActionChip(
                    label: Text(sample, style: const TextStyle(fontSize: 11)),
                    visualDensity: VisualDensity.compact,
                    backgroundColor: scheme.surface,
                    onPressed: () {
                      setState(() => _lastHeardText = sample);
                      _handleVoiceTranscript(sample);
                    },
                  ),
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStepSelectorStrip() {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    if (_steps.isEmpty) return const SizedBox.shrink();

    return SizedBox(
      height: 38,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: _steps.length,
        separatorBuilder: (_, _) => const SizedBox(width: 6),
        itemBuilder: (_, idx) {
          final isCurrent = idx == _currentStepIndex;
          final st = _session.timerForStep(idx);
          final isRunning = st.isRunning;
          final isRinging = st.isAlarmRinging;

          Color bg = scheme.surface;
          Color border = scheme.outlineVariant;
          Color fg = scheme.onSurface;

          if (isRinging) {
            bg = Colors.redAccent;
            border = Colors.redAccent;
            fg = Colors.white;
          } else if (isCurrent) {
            bg = scheme.primary;
            border = scheme.primary;
            fg = scheme.onPrimary;
          } else if (isRunning) {
            bg = const Color(0xFF0F766E).withValues(alpha: 0.14);
            border = const Color(0xFF0F766E);
            fg = const Color(0xFF0F766E);
          }

          return InkWell(
            onTap: () => _session.selectStep(idx),
            borderRadius: BorderRadius.circular(18),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: border, width: isCurrent || isRunning || isRinging ? 1.4 : 1),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'B${idx + 1}',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: fg),
                  ),
                  if (isRinging) ...[
                    const SizedBox(width: 4),
                    Icon(Icons.notifications_active_rounded, size: 13, color: fg),
                  ] else if (isRunning) ...[
                    const SizedBox(width: 5),
                    Text(
                      _formatTime(st.remainingSeconds),
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: fg,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildAlarmRingingBanner() {
    final theme = Theme.of(context);
    final ringing = _session.ringingStepIndices;
    if (ringing.isEmpty) return const SizedBox.shrink();

    return Column(
      children: ringing.map((stepIdx) {
        final stepTitle = (stepIdx < _steps.length) ? _steps[stepIdx].title : 'Bước ${stepIdx + 1}';
        return Container(
          width: double.infinity,
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.redAccent.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.redAccent, width: 1.8),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.notifications_active_rounded, color: Colors.redAccent, size: 22),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '⏰ HẾT GIỜ: $stepTitle',
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: Colors.redAccent,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'Vẫy tay qua đầu máy, nói "Trợ lý, tắt báo thức" hoặc bấm nút bên dưới:',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: () => _session.dismissAlarmForStep(stepIdx),
                      icon: const Icon(Icons.notifications_off_rounded, size: 18),
                      label: const Text('TẮT BÁO THỨC', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.redAccent,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                  ),
                  if (stepIdx != _currentStepIndex) ...[
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () {
                          _session.dismissAlarmForStep(stepIdx);
                          _session.selectStep(stepIdx);
                        },
                        icon: const Icon(Icons.visibility_rounded, size: 18),
                        label: Text('XEM BƯỚC ${stepIdx + 1}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.redAccent,
                          side: const BorderSide(color: Colors.redAccent),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                      ),
                    ),
                  ] else if (_currentStepIndex < _steps.length - 1) ...[
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () {
                          _session.dismissAlarmForStep(stepIdx);
                          _nextStep();
                        },
                        icon: const Icon(Icons.skip_next_rounded, size: 18),
                        label: const Text('SANG BƯỚC TIẾP', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.redAccent,
                          side: const BorderSide(color: Colors.redAccent),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        );
      }).toList(),
    );
  }

  Widget _buildPrepStepNotice() {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Row(
        children: [
          Icon(Icons.restaurant_menu_rounded, color: scheme.primary, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Bước chuẩn bị • Không cần đồng hồ. Làm xong bấm "Bước tiếp" hoặc nói "Trợ lý, đã xong".',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNutritionRow() {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final recipe = _recipe;
    final kcal = (_value(recipe['kcal']) * _portionScale).round();
    final pro = (_value(recipe['protein']) * _portionScale).round();
    final carbs = (_value(recipe['carbs']) * _portionScale).round();
    final fat = (_value(recipe['fat']) * _portionScale).round();

    final chips = [
      '$kcal kcal',
      'P ${pro}g',
      'C ${carbs}g',
      'F ${fat}g',
    ];

    return Wrap(
      spacing: AppSpacing.xs,
      runSpacing: AppSpacing.xs,
      children: chips.map((label) {
        return Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm,
            vertical: AppSpacing.xxs + 2,
          ),
          decoration: BoxDecoration(
            color: scheme.surface,
            borderRadius: AppRadius.fullAll,
            border: Border.all(color: scheme.outline),
          ),
          child: Text(
            label,
            style: theme.textTheme.labelMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildCircularTimer() {
    final theme = Theme.of(context);
    final progress =
        _totalStepSeconds > 0 ? (_remainingSeconds / _totalStepSeconds) : 0.0;

    return SizedBox(
      width: 220,
      height: 220,
      child: CustomPaint(
        painter: _TimerRingPainter(progress: progress),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _formatTime(_remainingSeconds),
                style: theme.textTheme.displayLarge?.copyWith(
                  fontSize: 48,
                  letterSpacing: 2,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(height: AppSpacing.xxs),
              Text(
                'Bước ${_currentStepIndex + 1} / ${_steps.length}',
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCurrentStepCard(CookingStep step) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Card(
      child: Padding(
        padding: AppSpacing.cardAll,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                    vertical: AppSpacing.xxs,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.primary,
                    borderRadius: AppRadius.fullAll,
                  ),
                  child: Text(
                    'ĐANG LÀM',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: scheme.onPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: Text(
                    step.title,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              step.description,
              style: theme.textTheme.bodyLarge,
            ),
            const SizedBox(height: AppSpacing.sm),
            _buildCookingTip(step),
          ],
        ),
      ),
    );
  }

  Widget _buildCookingTip(CookingStep step) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final warningColor = isDark ? AppColorsDark.warning : AppColors.warning;
    final text = step.description.toLowerCase();
    final tip = text.contains('gà') || text.contains('áp chảo')
        ? 'Mẹo gymer: áp chảo lửa vừa, chỉ lật 1 lần và để thịt nghỉ 3 phút để ức gà mọng nước.'
        : text.contains('luộc') || text.contains('trứng')
            ? 'Mẹo gymer: cho trứng vào nước sôi 7–8 phút để lòng đào, tránh luộc quá lâu.'
            : 'Mẹo gymer: dùng lửa vừa và nấu vừa chín tới để giữ độ ngọt tự nhiên, hạn chế dầu và sốt nhiều đường.';
    return Container(
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: warningColor.withValues(alpha: isDark ? 0.14 : 0.10),
        borderRadius: AppRadius.mdAll,
        border: Border.all(
          color: warningColor.withValues(alpha: isDark ? 0.35 : 0.30),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.lightbulb_outline_rounded, size: 18, color: warningColor),
          const SizedBox(width: AppSpacing.xs),
          Expanded(
            child: Text(
              tip,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNextStepCard(CookingStep? nextStep) {
    final theme = Theme.of(context);
    final hasNext = nextStep != null;
    return Card(
      child: Padding(
        padding: AppSpacing.cardAll,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              hasNext
                  ? (nextStep.needsTimer
                      ? 'TIẾP THEO • ${nextStep.title} (${_formatTime(nextStep.seconds)})'
                      : 'TIẾP THEO • ${nextStep.title}')
                  : 'BƯỚC CUỐI CÙNG',
              style: theme.textTheme.labelSmall,
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              hasNext
                  ? nextStep.description
                  : 'Chuẩn bị hoàn thành và thưởng thức món ăn!',
              style: theme.textTheme.bodyMedium,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomButtons() {
    final isLastStep = _currentStepIndex >= _steps.length - 1;

    if (!_showTimerForCurrentStep) {
      return SizedBox(
        width: double.infinity,
        child: ElevatedButton.icon(
          onPressed: _nextStep,
          icon: Icon(isLastStep ? Icons.check_circle_outline_rounded : Icons.arrow_forward_rounded, size: 20),
          label: Text(isLastStep ? 'Hoàn thành món ăn' : 'Đã xong • Bước tiếp'),
        ),
      );
    }

    return Row(
      children: [
        // Play / Pause timer
        Expanded(
          child: OutlinedButton.icon(
            onPressed: _toggleTimer,
            icon: Icon(
              _isRunning ? Icons.pause_rounded : Icons.play_arrow_rounded,
              size: 20,
            ),
            label: Text(_isRunning ? 'Tạm dừng' : 'Đếm giờ'),
          ),
        ),
        const SizedBox(width: AppSpacing.sm),

        // Next Step / Finish
        Expanded(
          child: ElevatedButton(
            onPressed: _nextStep,
            child: Text(isLastStep ? 'Hoàn thành' : 'Bước tiếp'),
          ),
        ),
      ],
    );
  }
}

// ════════════════════════════════════════════════
// Custom painter for the circular countdown ring
// - Bắt đầu từ đỉnh 12h (-pi / 2)
// - Giảm dần theo chiều ngược kim đồng hồ (-2 * pi * progress)
// ════════════════════════════════════════════════

class _TimerRingPainter extends CustomPainter {
  _TimerRingPainter({required this.progress});

  /// Value between 0.0 (done) and 1.0 (full).
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (size.shortestSide / 2) - 4;
    const strokeWidth = 4.0;

    // Background ring (light gray)
    final bgPaint = Paint()
      ..color = AppColors.surfaceContainerHigh
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;

    canvas.drawCircle(center, radius, bgPaint);

    if (progress <= 0.0) return;

    // Foreground arc (dark)
    final fgPaint = Paint()
      ..color = AppColors.primary
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    // Start from top (12 o'clock = -pi / 2), and sweep counter-clockwise (-2 * pi * progress)
    final sweepAngle = -2 * pi * progress.clamp(0.0, 1.0);

    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -pi / 2, // 12 o'clock top
      sweepAngle, // counter-clockwise decrease
      false,
      fgPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _TimerRingPainter oldDelegate) {
    return oldDelegate.progress != progress;
  }
}

