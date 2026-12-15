import 'nutrigym_chat_service.dart';

enum CookingVoiceAction {
  wakeUp,
  stopSpeaking,
  dismissAlarm,
  goToStep,
  goToFirstStep,
  goToLastStep,
  goToBatch,
  countSteps,
  nextStep,
  previousStep,
  repeatStep,
  startTimer,
  pauseTimer,
  cancelTimer,
  setTimer,
  addTime,
  checkTime,
  finishCooking,
  logCompletedMeal,
  dismissCompletionDialog,
  stopListening,
  askChatbot,
  ignored,
}

class CookingVoiceCommand {
  final CookingVoiceAction action;
  final String cleanedText;
  final int? durationSeconds;
  final int? stepNumber;
  final bool usedWakeWord;

  const CookingVoiceCommand({
    required this.action,
    required this.cleanedText,
    this.durationSeconds,
    this.stepNumber,
    this.usedWakeWord = false,
  });
}

class CookingVoiceParser {
  // Hỗ trợ cả "trợ lý" lẫn "trợ lí", có thể xuất hiện ở đầu hoặc giữa câu
  static final RegExp _wakeWordRegex = RegExp(
    r'(?:hey\s+|ê\s+|này\s+|alo\s+|ơi\s+)?(?:trợ\s*l[ýí]|nutrigym|eat\s*gym|bếp)(?:\s*ơi)?[\s,.:!?]*',
    caseSensitive: false,
  );

  static final Map<String, int> _vietnameseNumbers = {
    'một': 1,
    'hai': 2,
    'ba': 3,
    'bốn': 4,
    'tư': 4,
    'năm': 5,
    'sáu': 6,
    'bảy': 7,
    'tám': 8,
    'chín': 9,
    'mười': 10,
    'mười lăm': 15,
    'hai mươi': 20,
    'ba mươi': 30,
  };

  /// Phân tích câu nói tiếng Việt thành lệnh điều khiển nấu ăn hoặc câu hỏi chatbot.
  /// - Nếu [requireWakeWord] = true (mặc định): chỉ tiếp thu khi có từ gọi ("trợ lý" / "trợ lí" / "bếp ơi" / "eatgym"),
  ///   trừ khi [isAwakeForCommand] = true (đã gọi ở nhịp trước và đang chờ yêu cầu).
  /// - Nếu chỉ gọi tên trợ lý mà chưa kèm lệnh -> trả về [CookingVoiceAction.wakeUp].
  /// - Các từ khóa điều khiển khớp được ngay cả khi nằm trong một câu dài.
  static CookingVoiceCommand parse(
    String rawText, {
    bool requireWakeWord = true,
    bool isAwakeForCommand = false,
  }) {
    final trimmed = rawText.trim();
    if (trimmed.isEmpty) {
      return const CookingVoiceCommand(action: CookingVoiceAction.ignored, cleanedText: '');
    }

    String working = trimmed;
    bool usedWakeWord = false;
    final match = _wakeWordRegex.firstMatch(working);
    if (match != null) {
      usedWakeWord = true;
      // Lấy phần nội dung sau từ khóa gọi (hoặc ghép phần trước + sau nếu câu gọi ở giữa)
      final before = working.substring(0, match.start).trim();
      final after = working.substring(match.end).trim();
      working = after.isNotEmpty ? after : before;
    }

    // Lệnh đồng hồ trực tiếp (bỏ đồng hồ / tạo đồng hồ đếm ngược) kể cả khi người dùng quên gọi "Trợ lý"
    if (requireWakeWord && !isAwakeForCommand && !usedWakeWord) {
      final rawLower = trimmed.toLowerCase();
      if (_containsAny(rawLower, [
        'bỏ đồng hồ',
        'hủy đồng hồ',
        'xóa đồng hồ',
        'tắt đồng hồ',
        'bỏ hẹn giờ',
        'hủy hẹn giờ',
        'tắt hẹn giờ',
      ])) {
        return CookingVoiceCommand(
          action: CookingVoiceAction.cancelTimer,
          cleanedText: trimmed,
          usedWakeWord: false,
        );
      }
      final directDur = _extractDurationSeconds(rawLower);
      if (directDur != null &&
          directDur > 0 &&
          _containsAny(rawLower, ['tạo đồng hồ', 'đồng hồ đếm ngược', 'hẹn giờ', 'đặt đồng hồ'])) {
        return CookingVoiceCommand(
          action: CookingVoiceAction.setTimer,
          cleanedText: trimmed,
          durationSeconds: directDur,
          usedWakeWord: false,
        );
      }
    }

    if (requireWakeWord && !isAwakeForCommand && !usedWakeWord) {
      return CookingVoiceCommand(
        action: CookingVoiceAction.ignored,
        cleanedText: trimmed,
        usedWakeWord: false,
      );
    }

    // Chỉ mới gọi "Trợ lý" / "Trợ lí ơi" mà chưa nói yêu cầu -> bật chế độ chờ lệnh
    if (usedWakeWord && working.isEmpty) {
      return const CookingVoiceCommand(
        action: CookingVoiceAction.wakeUp,
        cleanedText: '',
        usedWakeWord: true,
      );
    }

    final lower = working.toLowerCase();

    // 1. Tắt chế độ rảnh tay / tắt mic
    if (_containsAny(lower, ['tắt mic', 'ngừng nghe', 'tắt rảnh tay', 'dừng nghe', 'tắt trợ lý', 'tắt trợ lí'])) {
      return CookingVoiceCommand(
        action: CookingVoiceAction.stopListening,
        cleanedText: working,
        usedWakeWord: usedWakeWord,
      );
    }

    // 1.4. Tắt báo thức khi hết giờ
    if (_containsAny(lower, ['tắt báo thức', 'tắt chuông', 'tắt kêu', 'ngừng kêu', 'dừng báo thức', 'dừng chuông', 'biết rồi'])) {
      return CookingVoiceCommand(
        action: CookingVoiceAction.dismissAlarm,
        cleanedText: working,
        usedWakeWord: usedWakeWord,
      );
    }

    // 1.5. Ngắt giọng đọc TTS
    if (_containsAny(lower, ['dừng đọc', 'ngừng đọc', 'im lặng', 'im đi', 'ngừng nói', 'đủ rồi', 'thôi không cần', 'thôi dừng', 'thôi đi'])) {
      return CookingVoiceCommand(
        action: CookingVoiceAction.stopSpeaking,
        cleanedText: working,
        usedWakeWord: usedWakeWord,
      );
    }

    // 1.9. Thêm vào nhật ký ăn uống hoặc bỏ qua khi đang mở bảng hoàn thành
    if (_containsAny(lower, ['thêm vào nhật ký', 'lưu vào nhật ký', 'ghi nhật ký', 'nhật ký bữa'])) {
      String mealType = 'lunch';
      if (lower.contains('sáng')) {
        mealType = 'breakfast';
      } else if (lower.contains('trưa')) {
        mealType = 'lunch';
      } else if (lower.contains('chiều') || lower.contains('ăn vặt') || lower.contains('phụ')) {
        mealType = 'snack';
      } else if (lower.contains('tối')) {
        mealType = 'dinner';
      }
      return CookingVoiceCommand(
        action: CookingVoiceAction.logCompletedMeal,
        cleanedText: mealType,
        usedWakeWord: usedWakeWord,
      );
    }

    if (_containsAny(lower, ['bỏ qua', 'đóng bảng', 'không thêm nhật ký'])) {
      return CookingVoiceCommand(
        action: CookingVoiceAction.dismissCompletionDialog,
        cleanedText: working,
        usedWakeWord: usedWakeWord,
      );
    }

    // 2. Hoàn thành toàn bộ món ăn (kiểm tra trước "đã xong" / "xong rồi")
    if (_containsAny(lower, [
      'đã nấu xong',
      'đã hoàn thành',
      'nấu xong rồi',
      'xong món',
      'hoàn thành món',
      'xong rồi ghi nhận',
      'hoàn thành nấu',
      'hoàn thành',
    ])) {
      return CookingVoiceCommand(
        action: CookingVoiceAction.finishCooking,
        cleanedText: working,
        usedWakeWord: usedWakeWord,
      );
    }

    // 2.2. Hỏi tổng số bước
    if (_containsAny(lower, ['có bao nhiêu bước', 'bao nhiêu bước', 'tổng cộng mấy bước', 'mấy bước'])) {
      return CookingVoiceCommand(
        action: CookingVoiceAction.countSteps,
        cleanedText: working,
        usedWakeWord: usedWakeWord,
      );
    }

    // 2.3. Đến bước cuối cùng / về bước ban đầu
    if (_containsAny(lower, ['đến bước cuối', 'bước cuối cùng', 'tới bước cuối', 'sang bước cuối', 'bước cuối'])) {
      return CookingVoiceCommand(
        action: CookingVoiceAction.goToLastStep,
        cleanedText: working,
        usedWakeWord: usedWakeWord,
      );
    }

    if (_containsAny(lower, ['về bước ban đầu', 'bước ban đầu', 'quay về đầu', 'về bước đầu', 'từ đầu'])) {
      return CookingVoiceCommand(
        action: CookingVoiceAction.goToFirstStep,
        cleanedText: working,
        usedWakeWord: usedWakeWord,
      );
    }

    // 2.4. Nhảy đến mẻ thứ N (khi nấu Meal Prep theo từng mẻ)
    final targetBatch = _extractBatchNumber(lower);
    if (targetBatch != null) {
      return CookingVoiceCommand(
        action: CookingVoiceAction.goToBatch,
        cleanedText: working,
        stepNumber: targetBatch,
        usedWakeWord: usedWakeWord,
      );
    }

    // 2.9. Bỏ / hủy đồng hồ đếm ngược
    if (_containsAny(lower, [
      'bỏ đồng hồ',
      'hủy đồng hồ',
      'xóa đồng hồ',
      'tắt đồng hồ',
      'bỏ hẹn giờ',
      'hủy hẹn giờ',
      'tắt hẹn giờ',
    ])) {
      return CookingVoiceCommand(
        action: CookingVoiceAction.cancelTimer,
        cleanedText: working,
        usedWakeWord: usedWakeWord,
      );
    }

    // 3. Tạm dừng đồng hồ (khớp cả trong câu dài)
    if (_containsAny(lower, ['tạm dừng', 'dừng lại', 'ngưng đếm', 'pause', 'dừng giờ'])) {
      return CookingVoiceCommand(
        action: CookingVoiceAction.pauseTimer,
        cleanedText: working,
        usedWakeWord: usedWakeWord,
      );
    }

    // 3.5. Nhảy trực tiếp / đọc bước cụ thể (VD: "sang bước 2", "về bước 1", "quay về bước một", "đọc bước 3", "bước 2")
    final targetStep = _extractTargetStepNumber(lower);
    if (targetStep != null) {
      return CookingVoiceCommand(
        action: CookingVoiceAction.goToStep,
        cleanedText: working,
        stepNumber: targetStep,
        usedWakeWord: usedWakeWord,
      );
    }

    // 4. Bước tiếp theo / Đã xong (khớp cả trong câu dài)
    if (_containsAny(lower, [
      'bước tiếp theo',
      'bước tiếp',
      'tiếp theo',
      'đã xong',
      'xong bước',
      'xong rồi',
      'qua bước',
      'sang bước tiếp',
      'chuyển sang bước tiếp',
      'bước sau',
      'chuyển bước',
      'next',
    ])) {
      return CookingVoiceCommand(
        action: CookingVoiceAction.nextStep,
        cleanedText: working,
        usedWakeWord: usedWakeWord,
      );
    }

    // 5. Quay lại / quay về bước trước (khớp cả trong câu dài)
    if (_containsAny(lower, [
      'quay lại',
      'quay về',
      'trở về',
      'lùi về',
      'về bước trước',
      'bước trước',
      'lùi lại',
      'trở lại',
    ])) {
      return CookingVoiceCommand(
        action: CookingVoiceAction.previousStep,
        cleanedText: working,
        usedWakeWord: usedWakeWord,
      );
    }

    // 6. Đọc lại bước hiện tại (khớp cả trong câu dài)
    if (_containsAny(lower, ['đọc lại', 'nhắc lại', 'bước này làm gì', 'hướng dẫn bước này', 'đọc bước'])) {
      return CookingVoiceCommand(
        action: CookingVoiceAction.repeatStep,
        cleanedText: working,
        usedWakeWord: usedWakeWord,
      );
    }

    // 7. Hẹn giờ / thêm thời gian
    final durationSec = _extractDurationSeconds(lower);
    if (durationSec != null && durationSec > 0) {
      if (_containsAny(lower, ['thêm', 'cộng thêm', 'kéo dài'])) {
        return CookingVoiceCommand(
          action: CookingVoiceAction.addTime,
          cleanedText: working,
          durationSeconds: durationSec,
          usedWakeWord: usedWakeWord,
        );
      }
      if (_containsAny(lower, [
        'hẹn giờ',
        'đặt giờ',
        'đặt đồng hồ',
        'tạo đồng hồ',
        'mở đồng hồ',
        'bật đồng hồ',
        'đặt',
        'đếm ngược',
        'đếm',
        'chỉnh',
      ])) {
        return CookingVoiceCommand(
          action: CookingVoiceAction.setTimer,
          cleanedText: working,
          durationSeconds: durationSec,
          usedWakeWord: usedWakeWord,
        );
      }
    }

    // 8. Kiểm tra thời gian còn lại
    if (_containsAny(lower, ['còn bao lâu', 'còn mấy phút', 'còn bao nhiêu phút', 'mấy giây nữa', 'còn bao nhiêu thời gian'])) {
      return CookingVoiceCommand(
        action: CookingVoiceAction.checkTime,
        cleanedText: working,
        usedWakeWord: usedWakeWord,
      );
    }

    // 9. Bắt đầu / tiếp tục đếm giờ (VD: "đếm giờ ướp", "đếm giờ hấp", "bấm giờ", "bắt đầu")
    if (_containsAny(lower, ['bắt đầu', 'chạy giờ', 'đếm giờ', 'tính giờ', 'bấm giờ', 'đếm ngược', 'tiếp tục', 'start'])) {
      return CookingVoiceCommand(
        action: CookingVoiceAction.startTimer,
        cleanedText: working,
        usedWakeWord: usedWakeWord,
      );
    }

    // 10. Mặc định: Gửi sang NutriGym AI Chatbot
    return CookingVoiceCommand(
      action: CookingVoiceAction.askChatbot,
      cleanedText: working,
      usedWakeWord: usedWakeWord,
    );
  }

  /// Phân tích nhanh lệnh ngắt loa khi TTS đang đọc (Voice Barge-in).
  /// Chỉ chấp nhận lệnh ngắt / điều khiển rõ ràng, bỏ qua mọi câu hỏi tự do để tránh vọng loa.
  static CookingVoiceCommand parseBargeIn(String rawText) {
    final trimmed = rawText.trim();
    if (trimmed.isEmpty) {
      return const CookingVoiceCommand(action: CookingVoiceAction.ignored, cleanedText: '');
    }
    final lower = trimmed.toLowerCase();

    if (_containsAny(lower, ['tắt báo thức', 'tắt chuông', 'tắt kêu', 'dừng báo thức', 'dừng chuông'])) {
      return CookingVoiceCommand(action: CookingVoiceAction.dismissAlarm, cleanedText: trimmed);
    }

    if (_containsAny(lower, [
      'dừng đọc',
      'ngừng đọc',
      'im lặng',
      'im đi',
      'ngừng nói',
      'đủ rồi',
      'thôi không cần',
      'thôi dừng',
      'thôi đi',
      'thôi',
      'stop',
    ])) {
      return CookingVoiceCommand(action: CookingVoiceAction.stopSpeaking, cleanedText: trimmed);
    }

    if (_containsAny(lower, ['tắt mic', 'tắt rảnh tay', 'ngừng nghe'])) {
      return CookingVoiceCommand(action: CookingVoiceAction.stopListening, cleanedText: trimmed);
    }

    // Nếu gọi "Trợ lý" lúc đang đọc -> ngắt loa & chờ lệnh mới
    if (_wakeWordRegex.hasMatch(trimmed)) {
      final parsed = parse(trimmed, requireWakeWord: true, isAwakeForCommand: false);
      if (parsed.action != CookingVoiceAction.askChatbot) {
        return parsed;
      }
      return CookingVoiceCommand(action: CookingVoiceAction.stopSpeaking, cleanedText: trimmed, usedWakeWord: true);
    }

    return const CookingVoiceCommand(action: CookingVoiceAction.ignored, cleanedText: '');
  }

  static int? _extractBatchNumber(String lower) {
    final m = RegExp(
      r'mẻ\s*(?:thứ\s*|số\s*)?(\d+|một|nhất|hai|nhì|ba|bốn|tư|năm|lăm|sáu|bảy|tám|chín|mười)',
      caseSensitive: false,
    ).firstMatch(lower);
    if (m == null) return null;
    final token = (m.group(1) ?? '').trim().toLowerCase();
    final n = int.tryParse(token);
    if (n != null && n > 0) return n;
    const wordMap = {
      'một': 1, 'nhất': 1, 'hai': 2, 'nhì': 2, 'ba': 3,
      'bốn': 4, 'tư': 4, 'năm': 5, 'lăm': 5, 'sáu': 6,
      'bảy': 7, 'tám': 8, 'chín': 9, 'mười': 10,
    };
    return wordMap[token];
  }

  static int? _extractTargetStepNumber(String lower) {
    // Khớp "bước 2", "bước số 2", "sang bước 2", "về bước 1", "quay về bước một", "đọc bước hai", "về bước đầu tiên"...
    final digitMatch = RegExp(r'bước\s*(?:số\s*)?(\d+)').firstMatch(lower);
    if (digitMatch != null) {
      final n = int.tryParse(digitMatch.group(1)!);
      if (n != null && n >= 1 && n <= 30) return n;
    }

    final wordMap = <String, int>{
      'đầu tiên': 1,
      'đầu': 1,
      'nhất': 1,
      'một': 1,
      'hai': 2,
      'ba': 3,
      'bốn': 4,
      'tư': 4,
      'năm': 5,
      'sáu': 6,
      'bảy': 7,
      'tám': 8,
      'chín': 9,
      'mười': 10,
    };

    for (final entry in wordMap.entries) {
      final pattern = RegExp('bước\\s*(?:thứ\\s*|số\\s*)?${entry.key}(?:\\s|\$|[,.!?])');
      if (pattern.hasMatch(lower)) {
        return entry.value;
      }
    }
    return null;
  }

  static bool _containsAny(String text, List<String> keywords) {
    for (final k in keywords) {
      if (text.contains(k)) return true;
    }
    return false;
  }

  static int? _extractDurationSeconds(String lower) {
    final minMatch = RegExp(r'(\d+)\s*(?:phút|p\b)').firstMatch(lower);
    final secMatch = RegExp(r'(\d+)\s*(?:giây|s\b)').firstMatch(lower);
    int total = 0;
    if (minMatch != null) {
      total += (int.tryParse(minMatch.group(1)!) ?? 0) * 60;
    }
    if (secMatch != null) {
      total += int.tryParse(secMatch.group(1)!) ?? 0;
    }
    if (total > 0) return total;

    for (final entry in _vietnameseNumbers.entries) {
      if (lower.contains('${entry.key} phút')) {
        return entry.value * 60;
      }
      if (lower.contains('${entry.key} giây')) {
        return entry.value;
      }
    }
    return null;
  }
}

class CookingVoiceAssistantHelper {
  /// Làm sạch văn bản markdown & emoji để TTS đọc tự nhiên bằng tiếng Việt
  static String cleanForSpeech(String text) {
    var cleaned = text
        .replaceAll(RegExp(r'\*\*|\*|__|`|#+'), '')
        .replaceAll(RegExp(r'[•▪▸►\-]{1,2}\s*'), '')
        .replaceAll(
          RegExp(
            r'[\u{1F300}-\u{1FAFF}\u{2600}-\u{27BF}\u{FE00}-\u{FE0F}]',
            unicode: true,
          ),
          '',
        )
        .replaceAll(RegExp(r'\n+'), '. ')
        .replaceAll(RegExp(r'\s{2,}'), ' ')
        .trim();
    if (cleaned.length > 360) {
      final cut = cleaned.indexOf('.', 240);
      cleaned = cut != -1 ? cleaned.substring(0, cut + 1) : '${cleaned.substring(0, 320)}...';
    }
    return cleaned;
  }

  /// Trả lời nhanh các câu hỏi ngữ cảnh bếp hoặc chuyển tiếp sang NutriGymChatService.
  /// Trả về `null` nếu không nhận diện được / chatbot chỉ trả câu hướng dẫn mặc định (để app im lặng).
  static Future<String?> answerCookingQuestion(
    String question, {
    required Map<String, dynamic> recipe,
    required String currentStepTitle,
    required String currentStepDescription,
  }) async {
    final lower = question.toLowerCase();
    final title = (recipe['title'] ?? 'món ăn này').toString();

    if (lower.contains('bao nhiêu calo') || lower.contains('mấy calo') || lower.contains('bao nhiêu đạm') || lower.contains('protein')) {
      final kcal = recipe['kcal'] ?? 0;
      final pro = recipe['protein'] ?? 0;
      final carbs = recipe['carbs'] ?? 0;
      final fat = recipe['fat'] ?? 0;
      if ((kcal is num && kcal > 0) || (pro is num && pro > 0)) {
        return 'Món $title có khoảng $kcal calo, gồm $pro gam đạm, $carbs gam tinh bột và $fat gam chất béo.';
      }
    }

    if (lower.contains('nguyên liệu') || lower.contains('cần những gì') || lower.contains('gồm những gì')) {
      final ings = recipe['ingredients'];
      if (ings is List && ings.isNotEmpty) {
        final names = ings.take(6).map((item) {
          if (item is Map) {
            final n = item['name']?.toString() ?? '';
            final a = item['amount']?.toString() ?? '';
            final u = item['unit']?.toString() ?? '';
            return a.isNotEmpty ? '$n $a$u' : n;
          }
          return item.toString();
        }).where((s) => s.trim().isNotEmpty).join(', ');
        if (names.isNotEmpty) {
          return 'Nguyên liệu chính cho món $title gồm: $names.';
        }
      }
    }

    if (lower.contains('thay bằng') || lower.contains('thiếu ') || lower.contains('không có ')) {
      if (lower.contains('dầu hào')) {
        return 'Nếu thiếu dầu hào, bạn có thể thay bằng 1 thìa xì dầu trộn nửa thìa mật ong hoặc chút tương đen để giữ vị đậm đà.';
      }
      if (lower.contains('dầu ô liu') || lower.contains('dầu oliu')) {
        return 'Bạn có thể thay dầu ô liu bằng dầu bơ, dầu mè hoặc dùng chảo chống dính với một chút nước lọc để áp chảo ít béo.';
      }
      if (lower.contains('mật ong')) {
        return 'Bạn có thể thay mật ong bằng một ít đường ăn kiêng, siro lá phong hoặc bỏ qua để giảm calo.';
      }
      if (lower.contains('sữa chua hy lạp')) {
        return 'Bạn có thể thay sữa chua Hy Lạp bằng sữa chua không đường thường, lọc bớt nước để đặc sánh hơn.';
      }
      if (lower.contains('bơ')) {
        return 'Bạn có thể thay bơ bằng dầu ô liu hoặc một chút sốt sữa chua không đường tùy món.';
      }
      if (lower.contains('gạo lứt')) {
        return 'Bạn có thể thay cơm gạo lứt bằng khoai lang luộc, yến mạch hoặc cơm trắng giảm khẩu phần đi khoảng 20 phần trăm.';
      }
    }

    if (lower.contains('lửa') || lower.contains('nhiệt độ') || lower.contains('chín chưa')) {
      return 'Đang ở $currentStepTitle: $currentStepDescription. Nên giữ lửa vừa để thực phẩm chín đều, không bị khô và giữ trọn dinh dưỡng.';
    }

    try {
      final response = await NutriGymChatService.processMessage(question);
      final cleaned = cleanForSpeech(response.text);
      final lowReply = cleaned.toLowerCase();
      // Nếu chatbot trả về câu fallback chung chung / liệt kê menu -> trả null để im lặng
      const genericFallbackMarkers = [
        'tôi đã lắng nghe bạn',
        'với vai trò là trợ lý ai nutrigym',
        'xin chào gymer',
        'tôi là nutrigym ai assistant',
        'tôi có thể giúp gì cho chế độ dinh dưỡng',
      ];
      for (final marker in genericFallbackMarkers) {
        if (lowReply.contains(marker)) {
          return null;
        }
      }
      return cleaned.isEmpty ? null : cleaned;
    } catch (_) {
      return null;
    }
  }
}
