import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../../models/chat_message.dart';
import '../api_service.dart';
import '../meal_plan_service.dart';
import '../nutrition_advanced_api_service.dart';
import 'ingredient_normalizer.dart';
import 'voice_ingredient_parser.dart';

/// Dịch vụ Bù trừ Calo tự động (Dynamic Rebalancing - FR-2.4) thông qua hội thoại Chatbot.
/// Phân tích món ăn người dùng báo cáo (VD: "buổi trưa nay tôi ăn bún bò",
/// "chiều tôi ăn thêm 1 cái bánh quy 213kcal"), tính chênh lệch calo so với mục tiêu
/// và tự động cân đối lại các bữa còn lại trong ngày + 1–2 ngày tiếp theo.
class CalorieRebalanceService {
  /// Bảng tra cứu dinh dưỡng các món ăn phổ biến (Việt Nam & ăn vặt) theo 1 khẩu phần chuẩn.
  /// Key đã bỏ dấu để nhận diện cả khi người dùng gõ thiếu dấu / sai dấu (VD: "bùn bò" -> "bun bo").
  static const List<Map<String, dynamic>> _dishDatabase = [
    // Món nước / bún / phở / mì
    {'keys': ['bun bo hue', 'bun bo'], 'name': 'Bún bò Huế', 'kcal': 620, 'p': 32, 'c': 68, 'f': 22},
    {'keys': ['pho ga'], 'name': 'Phở gà', 'kcal': 430, 'p': 30, 'c': 56, 'f': 9},
    {'keys': ['pho bo', 'pho tai', 'pho chin', 'pho'], 'name': 'Phở bò', 'kcal': 480, 'p': 28, 'c': 62, 'f': 12},
    {'keys': ['bun cha'], 'name': 'Bún chả Hà Nội', 'kcal': 580, 'p': 30, 'c': 64, 'f': 22},
    {'keys': ['bun rieu'], 'name': 'Bún riêu cua', 'kcal': 490, 'p': 24, 'c': 58, 'f': 16},
    {'keys': ['bun dau mam tom', 'bun dau'], 'name': 'Bún đậu mắm tôm', 'kcal': 680, 'p': 28, 'c': 66, 'f': 32},
    {'keys': ['bun thit nuong'], 'name': 'Bún thịt nướng', 'kcal': 540, 'p': 28, 'c': 65, 'f': 18},
    {'keys': ['bun moc'], 'name': 'Bún mọc', 'kcal': 470, 'p': 24, 'c': 58, 'f': 14},
    {'keys': ['bun mam'], 'name': 'Bún mắm', 'kcal': 560, 'p': 28, 'c': 62, 'f': 20},
    {'keys': ['bun hai san'], 'name': 'Bún hải sản', 'kcal': 510, 'p': 29, 'c': 60, 'f': 15},
    {'keys': ['bun ca'], 'name': 'Bún cá', 'kcal': 460, 'p': 26, 'c': 58, 'f': 12},
    {'keys': ['hu tieu nam vang', 'hu tieu'], 'name': 'Hủ tiếu', 'kcal': 450, 'p': 22, 'c': 62, 'f': 11},
    {'keys': ['mi quang'], 'name': 'Mì Quảng', 'kcal': 520, 'p': 26, 'c': 60, 'f': 18},
    {'keys': ['mi tom', 'mi goi', 'mi an lien'], 'name': 'Mì tôm', 'kcal': 380, 'p': 9, 'c': 52, 'f': 15},
    {'keys': ['mi xao'], 'name': 'Mì xào', 'kcal': 560, 'p': 20, 'c': 68, 'f': 22},
    {'keys': ['mi y', 'spaghetti', 'pasta'], 'name': 'Mì Ý sốt bò bằm', 'kcal': 590, 'p': 26, 'c': 74, 'f': 20},
    {'keys': ['banh canh'], 'name': 'Bánh canh', 'kcal': 460, 'p': 22, 'c': 64, 'f': 12},
    {'keys': ['mien ga'], 'name': 'Miến gà', 'kcal': 380, 'p': 24, 'c': 52, 'f': 8},
    {'keys': ['mien tron', 'mien'], 'name': 'Miến trộn', 'kcal': 400, 'p': 20, 'c': 56, 'f': 10},

    // Cơm / Xôi / Bánh mì
    {'keys': ['com tam', 'com suon'], 'name': 'Cơm tấm sườn bì chả', 'kcal': 680, 'p': 34, 'c': 82, 'f': 24},
    {'keys': ['com rang dua bo'], 'name': 'Cơm rang dưa bò', 'kcal': 690, 'p': 28, 'c': 82, 'f': 26},
    {'keys': ['com rang', 'com chien'], 'name': 'Cơm rang / Cơm chiên', 'kcal': 650, 'p': 22, 'c': 84, 'f': 24},
    {'keys': ['com ga xoi mo', 'com ga'], 'name': 'Cơm gà xối mỡ', 'kcal': 720, 'p': 34, 'c': 80, 'f': 28},
    {'keys': ['com bo'], 'name': 'Cơm bò xào', 'kcal': 620, 'p': 32, 'c': 72, 'f': 20},
    {'keys': ['com van phong', 'com binh dan', 'com bui'], 'name': 'Cơm bình dân', 'kcal': 600, 'p': 28, 'c': 76, 'f': 20},
    {'keys': ['xoi ga'], 'name': 'Xôi gà', 'kcal': 510, 'p': 22, 'c': 70, 'f': 15},
    {'keys': ['xoi xeo', 'xoi man', 'xoi gac', 'xoi'], 'name': 'Xôi', 'kcal': 460, 'p': 14, 'c': 72, 'f': 13},
    {'keys': ['banh mi trung', 'banh mi op la'], 'name': 'Bánh mì trứng ốp la', 'kcal': 380, 'p': 16, 'c': 48, 'f': 14},
    {'keys': ['banh mi ga'], 'name': 'Bánh mì gà', 'kcal': 410, 'p': 22, 'c': 50, 'f': 12},
    {'keys': ['banh mi thit', 'banh mi pate', 'banh mi'], 'name': 'Bánh mì thịt', 'kcal': 420, 'p': 18, 'c': 52, 'f': 15},
    {'keys': ['banh cuon'], 'name': 'Bánh cuốn chả lụa', 'kcal': 390, 'p': 16, 'c': 56, 'f': 11},
    {'keys': ['goi cuon'], 'name': 'Gỏi cuốn tôm thịt', 'kcal': 240, 'p': 14, 'c': 34, 'f': 5},
    {'keys': ['banh bao'], 'name': 'Bánh bao nhân thịt', 'kcal': 340, 'p': 13, 'c': 46, 'f': 11},
    {'keys': ['banh chung', 'banh tet'], 'name': 'Bánh chưng / Bánh tét', 'kcal': 480, 'p': 14, 'c': 76, 'f': 13},
    {'keys': ['banh xeo'], 'name': 'Bánh xèo', 'kcal': 450, 'p': 18, 'c': 44, 'f': 22},
    {'keys': ['chao ga'], 'name': 'Cháo gà', 'kcal': 310, 'p': 19, 'c': 42, 'f': 7},
    {'keys': ['chao long', 'chao suon', 'chao'], 'name': 'Cháo', 'kcal': 320, 'p': 16, 'c': 46, 'f': 8},

    // Tiệc / Đồ ăn nhanh / Nhậu
    {'keys': ['lau', 'lau thai', 'lau bo', 'lau nuong'], 'name': 'Lẩu', 'kcal': 850, 'p': 48, 'c': 62, 'f': 42},
    {'keys': ['buffet', 'tiec nuong', 'bbq', 'do nuong', 'thit nuong'], 'name': 'Tiệc nướng / BBQ', 'kcal': 1050, 'p': 60, 'c': 58, 'f': 62},
    {'keys': ['pizza'], 'name': 'Pizza (2 miếng)', 'kcal': 580, 'p': 24, 'c': 66, 'f': 24},
    {'keys': ['ga ran', 'kfc', 'jollibee', 'lotteria'], 'name': 'Gà rán', 'kcal': 480, 'p': 26, 'c': 32, 'f': 28},
    {'keys': ['burger', 'hamburger'], 'name': 'Hamburger', 'kcal': 540, 'p': 25, 'c': 48, 'f': 27},
    {'keys': ['khoai tay chien'], 'name': 'Khoai tây chiên', 'kcal': 360, 'p': 5, 'c': 46, 'f': 18},
    {'keys': ['sushi'], 'name': 'Sushi (1 phần)', 'kcal': 420, 'p': 22, 'c': 64, 'f': 8},
    {'keys': ['tokbokki', 'banh gao cay'], 'name': 'Tokbokki', 'kcal': 480, 'p': 12, 'c': 86, 'f': 10},
    {'keys': ['nem ran', 'cha gio'], 'name': 'Nem rán / Chả giò', 'kcal': 360, 'p': 14, 'c': 34, 'f': 19},

    // Đồ ngọt / Ăn vặt / Đồ uống
    {'keys': ['banh quy', 'cookie', 'cookies', 'oreo', 'biscuit'], 'name': 'Bánh quy', 'kcal': 150, 'p': 2, 'c': 20, 'f': 7},
    {'keys': ['tra sua', 'milk tea'], 'name': 'Trà sữa trân châu', 'kcal': 450, 'p': 4, 'c': 76, 'f': 14},
    {'keys': ['ca phe sua', 'cafe sua', 'bac xiu', 'caphe sua'], 'name': 'Cà phê sữa đá', 'kcal': 180, 'p': 4, 'c': 28, 'f': 6},
    {'keys': ['banh ngot', 'banh kem', 'tiramisu', 'cheesecake', 'bong lan', 'cupcake', 'donut'], 'name': 'Bánh ngọt', 'kcal': 320, 'p': 6, 'c': 44, 'f': 14},
    {'keys': ['banh trang tron', 'banh trang nuong'], 'name': 'Bánh tráng trộn', 'kcal': 380, 'p': 10, 'c': 52, 'f': 15},
    {'keys': ['kem', 'ice cream'], 'name': 'Kem', 'kcal': 220, 'p': 4, 'c': 28, 'f': 11},
    {'keys': ['che', 'che thai', 'che buoi', 'che khuc bach'], 'name': 'Chè', 'kcal': 310, 'p': 5, 'c': 58, 'f': 7},
    {'keys': ['snack', 'bim bim', 'khoai tay snack', 'lays', 'oishi'], 'name': 'Snack / Bim bim', 'kcal': 240, 'p': 3, 'c': 26, 'f': 14},
    {'keys': ['socola', 'chocolate'], 'name': 'Sô-cô-la', 'kcal': 230, 'p': 3, 'c': 26, 'f': 13},
    {'keys': ['nuoc ngot', 'coca', 'pepsi', 'sting', 'bo huc', 'redbull'], 'name': 'Nước ngọt có gas', 'kcal': 150, 'p': 0, 'c': 38, 'f': 0},
    {'keys': ['bia', 'beer'], 'name': 'Bia (1 lon)', 'kcal': 150, 'p': 1, 'c': 13, 'f': 0},
    {'keys': ['sua chua', 'yogurt'], 'name': 'Sữa chua', 'kcal': 110, 'p': 5, 'c': 15, 'f': 3},
    {'keys': ['sinh to'], 'name': 'Sinh tố trái cây', 'kcal': 260, 'p': 4, 'c': 46, 'f': 6},
    {'keys': ['banh flan', 'caramen'], 'name': 'Bánh flan', 'kcal': 170, 'p': 5, 'c': 24, 'f': 6},
    {'keys': ['hat dieu', 'hanh nhan', 'dau phong', 'lac rang'], 'name': 'Các loại hạt (1 nắm)', 'kcal': 180, 'p': 6, 'c': 8, 'f': 15},
  ];

  /// Kiểm tra xem câu nhắn của người dùng có phải yêu cầu ghi nhận bữa ăn / ăn thêm / bù trừ calo không
  static bool isRebalanceIntent(String rawText) {
    final norm = _normalize(rawText);

    // Loại trừ câu hỏi tư vấn / lập thực đơn / hỏi nguyên liệu
    if (norm.contains('an gi') ||
        norm.contains('nen an') ||
        norm.contains('nau mon gi') ||
        norm.contains('goi y mon') ||
        norm.contains('cong thuc') ||
        norm.contains('lap thuc don') ||
        norm.contains('len lich') ||
        norm.contains('meal prep') ||
        norm.contains('bao nhieu protein') ||
        norm.contains('bao nhieu dam') ||
        norm.contains('giau dam') ||
        norm.contains('creatine')) {
      return false;
    }

    // 1. Từ khóa trực tiếp về bù trừ calo
    if (norm.contains('bu tru calo') ||
        norm.contains('can bang calo') ||
        norm.contains('vuot calo') ||
        norm.contains('thua calo') ||
        norm.contains('an thua') ||
        norm.contains('an lo') ||
        norm.contains('lo an') ||
        norm.contains('cheat meal') ||
        norm.contains('an them') ||
        norm.contains('uong them') ||
        norm.contains('vua an') ||
        norm.contains('vua uong') ||
        norm.contains('moi an') ||
        norm.contains('moi uong') ||
        norm.contains('da an') ||
        norm.contains('an ngoai') ||
        norm.contains('an vat')) {
      return true;
    }

    // 2. Mẫu câu tường thuật đã ăn / sẽ ăn vào một buổi cụ thể
    // VD: "buổi trưa nay tôi ăn bún bò", "sáng nay mình ăn phở", "tối nay ăn lẩu 900kcal"
    final hasEatingVerb = RegExp(
      r'\b(toi an|minh an|em an|anh an|da an|nay an|sang an|trua an|chieu an|toi an|dem an|an het|an mat|uong het|toi uong|minh uong)\b',
    ).hasMatch(norm);

    final hasMealTimeAndEat = RegExp(
      r'\b(buoi sang|buoi trua|buoi chieu|buoi toi|sang nay|trua nay|chieu nay|toi nay|hom nay)\b',
    ).hasMatch(norm) &&
        RegExp(r'\b(an|uong)\b').hasMatch(norm);

    // 3. Có chỉ định kcal/calo cụ thể cùng hành động ăn/uống
    final hasExplicitKcal = RegExp(r'\d+\s*(kcal|calo|cal)\b').hasMatch(norm) &&
        (RegExp(r'\b(an|uong|them|thua|du|vuot|thieu|bua)\b').hasMatch(norm));

    return hasEatingVerb || hasMealTimeAndEat || hasExplicitKcal;
  }

  /// Xử lý tin nhắn báo cáo bữa ăn / ăn thêm và tạo đề xuất bù trừ Calo chi tiết
  static Future<ChatMessage> handleRebalanceMessage(String rawText) async {
    final norm = _normalize(rawText);

    // Nếu người dùng chỉ gõ "bù trừ calo" mà chưa nói ăn gì -> hướng dẫn nhanh
    final isBareRebalanceAsk = (norm == 'bu tru calo' ||
        norm == 'can bang calo' ||
        norm == 'bu tru calo tu dong' ||
        norm.length < 18 && norm.contains('bu tru'));
    if (isBareRebalanceAsk) {
      return ChatMessage.botText(
        '⚖️ **Trợ lý Bù Trừ Calo Tự Động (Dynamic Rebalancing)** đã sẵn sàng!\n\n'
        'Hãy nhắn tự nhiên cho tôi biết bạn vừa ăn gì hoặc ăn thêm gì, ví dụ:\n'
        '• *"Buổi trưa nay tôi ăn bún bò"*\n'
        '• *"Chiều tôi ăn thêm 1 cái bánh quy 213kcal"*\n'
        '• *"Tối nay lỡ ăn tiệc nướng 1100 kcal"*\n'
        '• *"Sáng nay tôi chỉ ăn 1 quả trứng luộc"*\n\n'
        'Tôi sẽ tự động ước tính Calo/Macro, tính phần chênh lệch và điều chỉnh lại **các bữa còn lại trong ngày** cùng **1–2 ngày tiếp theo** để bạn luôn bám sát mục tiêu!',
      );
    }

    // 1. Trích xuất thông tin bữa ăn từ câu nhắn
    final parsed = _parseMealReport(rawText, norm);
    final String mealType = parsed['mealType'] as String;
    final String mealLabel = _mealLabel(mealType);
    final bool isExtra = parsed['isExtra'] as bool;
    final String dishName = parsed['dishName'] as String;
    final int eatenKcal = parsed['kcal'] as int;
    final int eatenP = parsed['protein'] as int;
    final int eatenC = parsed['carbs'] as int;
    final int eatenF = parsed['fat'] as int;
    final bool isExplicitKcal = parsed['isExplicitKcal'] as bool;

    // 2. Lấy mục tiêu Calo cá nhân & lịch ăn hiện tại
    final profile = await ApiService.getLocalProfile() ?? await ApiService.getProfile();
    final String userGoal = profile?['fitnessGoal']?.toString() ?? 'Tăng cơ';
    int profileTargetKcal = _resolveTargetKcal(profile, userGoal);

    final allPlans = await MealPlanService.loadPlans();
    final now = DateTime.now();
    final todayDate = DateTime(now.year, now.month, now.day);
    final tomorrowDate = todayDate.add(const Duration(days: 1));
    final dayAfterDate = todayDate.add(const Duration(days: 2));

    bool isSameDay(DateTime a, DateTime b) =>
        a.year == b.year && a.month == b.month && a.day == b.day;

    final todayPlans = allPlans.where((p) => isSameDay(p.prepDate, todayDate)).toList();
    final tomorrowPlans = allPlans.where((p) => isSameDay(p.prepDate, tomorrowDate)).toList();
    final dayAfterPlans = allPlans.where((p) => isSameDay(p.prepDate, dayAfterDate)).toList();

    // Tổng calo kế hoạch hôm nay
    final int plannedTodaySum = todayPlans.fold(0, (s, p) => s + (p.kcal ?? 0));
    final int targetDayKcal = plannedTodaySum >= 900 ? plannedTodaySum : profileTargetKcal;

    // 3. Tìm bữa ăn tương ứng trong lịch hôm nay (nếu là thay thế bữa chính)
    MealPlan? replacedPlan;
    if (!isExtra) {
      for (final p in todayPlans) {
        if (_canonicalMealType(p.mealType) == mealType) {
          replacedPlan = p;
          break;
        }
      }
    }

    // 4. Tính chênh lệch Calo (deltaKcal: >0 là vượt/dư, <0 là thiếu)
    final int baselineSlotKcal = replacedPlan?.kcal ?? _defaultSlotBudget(mealType, targetDayKcal);
    final int deltaKcal = isExtra ? eatenKcal : (eatenKcal - baselineSlotKcal);

    // 5. Xác định các bữa còn lại trong ngày hôm nay (sau bữa vừa ăn & chưa hoàn thành)
    final int reportedOrder = _mealOrder(mealType, isExtra: isExtra);
    final List<MealPlan> remainingTodayPlans = todayPlans.where((p) {
      if (replacedPlan != null && p.id == replacedPlan.id) return false;
      if (p.isCompleted) return false;
      final pOrder = _mealOrder(_canonicalMealType(p.mealType));
      return pOrder > reportedOrder;
    }).toList();

    // Clone allPlans để tạo bản cập nhật (chỉ lưu khi user bấm Áp dụng)
    final List<MealPlan> updatedPlans = List<MealPlan>.from(allPlans);
    final weekdayStr = _weekdayName(now.weekday);
    final dateFormatted = '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}';

    // Cập nhật / thêm bữa vừa báo cáo vào updatedPlans
    final MealPlan reportedPlan = MealPlan(
      id: replacedPlan?.id ?? 'chat_rebal_${now.millisecondsSinceEpoch}',
      name: isExtra ? '$dishName (Ăn thêm)' : dishName,
      servings: 1,
      mealType: isExtra ? 'snack' : mealType,
      prepDate: replacedPlan?.prepDate ?? now,
      storedFrozen: false,
      dayName: replacedPlan?.dayName ?? '$weekdayStr ($dateFormatted)',
      dateStr: replacedPlan?.dateStr ?? dateFormatted,
      kcal: eatenKcal,
      protein: eatenP,
      carbs: eatenC,
      fat: eatenF,
      cookType: isExtra ? 'Ăn thêm ngoài lịch' : 'Đã ăn thực tế',
      notes: '💬 Ghi nhận qua Chatbot AI ($eatenKcal kcal)',
      isCompleted: true,
    );

    if (replacedPlan != null) {
      final idx = updatedPlans.indexWhere((p) => p.id == replacedPlan!.id);
      if (idx != -1) {
        updatedPlans[idx] = reportedPlan;
      } else {
        updatedPlans.add(reportedPlan);
      }
    } else {
      updatedPlans.add(reportedPlan);
    }

    // 6. Chạy thuật toán Bù trừ Động (Dynamic Rebalancing)
    //    Ưu tiên 1: Các bữa còn lại hôm nay (giữ sàn an toàn >= 300 kcal/bữa chính, >= 100 kcal/bữa phụ)
    //    Ưu tiên 2: Phần dư/thiếu còn lại chia đều sang 1–2 ngày tiếp theo
    final List<Map<String, dynamic>> todayAdjustments = [];
    final List<Map<String, dynamic>> nextDaysAdjustments = [];

    int remainingDelta = deltaKcal; // >0 cần cắt giảm, <0 cần bù thêm

    if (deltaKcal.abs() > 40) {
      // --- BƯỚC A: Cân đối các bữa còn lại trong ngày hôm nay ---
      if (remainingTodayPlans.isNotEmpty) {
        remainingDelta = _rebalanceDayMeals(
          dayMeals: remainingTodayPlans,
          deltaToAbsorb: remainingDelta,
          updatedPlans: updatedPlans,
          dishName: dishName,
          outAdjustments: todayAdjustments,
          dateLabel: 'Hôm nay ($dateFormatted)',
        );
      } else if (todayPlans.isEmpty) {
        // Người dùng chưa lưu lịch hôm nay -> tạo đề xuất khung bữa còn lại theo tỷ lệ chuẩn
        remainingDelta = _rebalanceVirtualRemainingToday(
          reportedOrder: reportedOrder,
          targetDayKcal: targetDayKcal,
          deltaToAbsorb: remainingDelta,
          outAdjustments: todayAdjustments,
          dateLabel: 'Hôm nay ($dateFormatted)',
        );
      }

      // --- BƯỚC B: Nếu vẫn còn phần chênh lệch -> chia sang 1–2 ngày tiếp theo ---
      if (remainingDelta.abs() > 40) {
        final int horizonDays = remainingDelta.abs() > 300 ? 2 : 1;
        final int perDayDelta = (remainingDelta / horizonDays).round();
        int leftover = remainingDelta;

        final nextDaysList = [
          {'offset': 1, 'date': tomorrowDate, 'plans': tomorrowPlans},
          if (horizonDays == 2) {'offset': 2, 'date': dayAfterDate, 'plans': dayAfterPlans},
        ];

        for (int i = 0; i < nextDaysList.length; i++) {
          final entry = nextDaysList[i];
          final int dayOffset = entry['offset'] as int;
          final DateTime dDate = entry['date'] as DateTime;
          final List<MealPlan> dPlans = entry['plans'] as List<MealPlan>;
          final dStr = '${dDate.day.toString().padLeft(2, '0')}/${dDate.month.toString().padLeft(2, '0')}';
          final dLabel = dayOffset == 1
              ? 'Ngày mai (${_weekdayName(dDate.weekday)} $dStr)'
              : 'Ngày kia (${_weekdayName(dDate.weekday)} $dStr)';

          final int dayShare = (i == nextDaysList.length - 1) ? leftover : perDayDelta;
          final List<Map<String, dynamic>> dayMealAdjs = [];

          if (dPlans.isNotEmpty) {
            final int oldDayTotal = dPlans.fold(0, (s, p) => s + (p.kcal ?? 0));
            final int unabsorbed = _rebalanceDayMeals(
              dayMeals: dPlans,
              deltaToAbsorb: dayShare,
              updatedPlans: updatedPlans,
              dishName: dishName,
              outAdjustments: dayMealAdjs,
              dateLabel: dLabel,
            );
            final int absorbed = dayShare - unabsorbed;
            leftover -= absorbed;
            nextDaysAdjustments.add({
              'dateLabel': dLabel,
              'dayOffset': dayOffset,
              'hasPlannedMeals': true,
              'oldDayKcal': oldDayTotal,
              'newDayKcal': oldDayTotal - absorbed,
              'diffKcal': -absorbed,
              'meals': dayMealAdjs,
            });
          } else {
            // Chưa có lịch cho ngày tới -> tính mục tiêu ngày mới & gợi ý điều chỉnh
            final int clampedShare = dayShare > 0
                ? dayShare.clamp(0, (targetDayKcal - 1200).clamp(0, 600))
                : dayShare.clamp(-400, 0);
            final int newDayKcal = targetDayKcal - clampedShare;
            leftover -= clampedShare;
            nextDaysAdjustments.add({
              'dateLabel': dLabel,
              'dayOffset': dayOffset,
              'hasPlannedMeals': false,
              'oldDayKcal': targetDayKcal,
              'newDayKcal': newDayKcal,
              'diffKcal': -clampedShare,
              'meals': _buildSuggestedDayMeals(newDayKcal, clampedShare),
            });
          }
        }
      }
    }

    // 7. Tạo câu trả lời tự nhiên từ Chatbot
    final String summaryText = _buildBotSummaryText(
      dishName: dishName,
      mealLabel: mealLabel,
      isExtra: isExtra,
      eatenKcal: eatenKcal,
      eatenP: eatenP,
      eatenC: eatenC,
      eatenF: eatenF,
      isExplicitKcal: isExplicitKcal,
      replacedPlan: replacedPlan,
      baselineSlotKcal: baselineSlotKcal,
      targetDayKcal: targetDayKcal,
      userGoal: userGoal,
      deltaKcal: deltaKcal,
      todayAdjustments: todayAdjustments,
      nextDaysAdjustments: nextDaysAdjustments,
    );

    final rebalanceData = {
      'dishName': dishName,
      'mealType': isExtra ? 'snack' : mealType,
      'mealLabel': isExtra ? 'Ăn thêm ($mealLabel)' : mealLabel,
      'isExtra': isExtra,
      'eatenKcal': eatenKcal,
      'eatenProtein': eatenP,
      'eatenCarbs': eatenC,
      'eatenFat': eatenF,
      'replacedMealName': replacedPlan?.name,
      'replacedMealKcal': replacedPlan?.kcal ?? (isExtra ? 0 : baselineSlotKcal),
      'targetDayKcal': targetDayKcal,
      'userGoal': userGoal,
      'deltaKcal': deltaKcal,
      'todayAdjustments': todayAdjustments,
      'nextDaysAdjustments': nextDaysAdjustments,
      'updatedPlansJson': updatedPlans.map((p) => p.toJson()).toList(),
      'isApplied': false,
    };

    return ChatMessage.botRebalance(
      text: summaryText,
      rebalanceData: rebalanceData,
    );
  }

  /// Áp dụng phương án bù trừ: lưu lịch ăn đã điều chỉnh, ghi Nhật ký dinh dưỡng & đồng bộ backend
  static Future<void> applyRebalanceProposal(Map<String, dynamic> data) async {
    final now = DateTime.now();
    final todayIso = now.toIso8601String().split('T')[0];

    // 1. Lưu toàn bộ lịch ăn đã cập nhật vào MealPlanService
    final rawPlans = data['updatedPlansJson'] as List? ?? [];
    if (rawPlans.isNotEmpty) {
      final plans = rawPlans
          .map((e) => MealPlan.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
      await MealPlanService.overwriteAllPlans(plans);
    }

    // 2. Ghi nhận món đã ăn vào Nhật ký dinh dưỡng (Backend + Local fallback)
    final logPayload = {
      'logDate': todayIso,
      'mealType': data['mealType']?.toString() ?? 'snack',
      'foodName': data['dishName']?.toString() ?? 'Món ăn ngoài lịch',
      'servingSize': 1,
      'servingUnit': 'phần',
      'calories': (data['eatenKcal'] as num?)?.toDouble() ?? 0,
      'protein': (data['eatenProtein'] as num?)?.toDouble() ?? 0,
      'carbs': (data['eatenCarbs'] as num?)?.toDouble() ?? 0,
      'fat': (data['eatenFat'] as num?)?.toDouble() ?? 0,
    };

    try {
      await ApiService.addNutritionLog(logPayload);
    } catch (_) {
      try {
        final prefs = await SharedPreferences.getInstance();
        final key = 'local_diary_$todayIso';
        final raw = prefs.getString(key);
        final List<dynamic> list = raw != null && raw.isNotEmpty ? jsonDecode(raw) : [];
        list.add(logPayload);
        await prefs.setString(key, jsonEncode(list));
      } catch (_) {}
    }

    // 3. Nếu vượt calo và có kết nối Backend, ghi nhận deviation để đồng bộ hệ thống
    final int delta = (data['deltaKcal'] as num?)?.toInt() ?? 0;
    final int targetDay = (data['targetDayKcal'] as num?)?.toInt() ?? 2000;
    if (delta > 0) {
      try {
        await NutritionAdvancedApiService.recordDeviation(
          occurredOn: todayIso,
          targetKcal: targetDay.toDouble(),
          actualKcal: (targetDay + delta).toDouble(),
          note: 'Chatbot bù trừ: ${data['dishName']}',
        );
      } catch (_) {
        // Offline hoặc chưa đăng nhập backend -> vẫn hoàn tất thành công ở local
      }
    }
  }

  // ---------------------------------------------------------------------------
  // Helper: Phân tích câu nói tự nhiên
  // ---------------------------------------------------------------------------

  static Map<String, dynamic> _parseMealReport(String rawText, String norm) {
    // 1. Xác định ăn thêm (extra) hay thay thế bữa chính
    final bool isExtra = norm.contains('an them') ||
        norm.contains('uong them') ||
        norm.contains('an vat') ||
        norm.contains('lo an') ||
        norm.contains('them 1') ||
        norm.contains('them 2') ||
        norm.contains('them mot') ||
        norm.contains('them hai') ||
        norm.contains('bua phu');

    // 2. Xác định buổi ăn
    String mealType;
    if (norm.contains('sang')) {
      mealType = 'breakfast';
    } else if (norm.contains('trua')) {
      mealType = 'lunch';
    } else if (norm.contains('chieu') || norm.contains('xe') || norm.contains('phu')) {
      mealType = 'snack';
    } else if (norm.contains('toi') || norm.contains('dem') || norm.contains('khuya')) {
      mealType = 'dinner';
    } else if (isExtra) {
      mealType = 'snack';
    } else {
      final hour = DateTime.now().hour;
      if (hour < 10) {
        mealType = 'breakfast';
      } else if (hour < 14) {
        mealType = 'lunch';
      } else if (hour < 17) {
        mealType = 'snack';
      } else {
        mealType = 'dinner';
      }
    }

    // 3. Bắt số lượng khẩu phần (VD: "2 cái bánh quy", "2 bát bún bò", "nửa cái")
    double qty = 1.0;
    final qtyMatch = RegExp(
      r'\b(\d+(?:[\.,]\d+)?)\s*(cai|chiec|bat|to|dia|phan|suat|ly|coc|chai|lon|mieng|qua|trai|goi|hop|o|cu)\b',
    ).firstMatch(norm);
    if (qtyMatch != null) {
      qty = double.tryParse(qtyMatch.group(1)!.replaceAll(',', '.')) ?? 1.0;
      if (qty <= 0 || qty > 20) qty = 1.0;
    } else if (norm.contains('nua ')) {
      qty = 0.5;
    }

    // 4. Bắt số Calo người dùng tự nhập (VD: "213kcal", "213 kcal", "500 calo")
    int? explicitKcal;
    final kcalMatch = RegExp(r'(\d+(?:[\.,]\d+)?)\s*(kcal|calo|cal)\b').firstMatch(norm);
    if (kcalMatch != null) {
      explicitKcal = double.tryParse(kcalMatch.group(1)!.replaceAll(',', '.'))?.round();
    }

    // 5. Tra cứu món ăn trong từ điển món Việt / ăn vặt (ưu tiên key dài nhất & đúng ranh giới từ)
    Map<String, dynamic>? matchedDish;
    int bestKeyLen = -1;
    for (final item in _dishDatabase) {
      final keys = item['keys'] as List<String>;
      for (final k in keys) {
        final pattern = RegExp('(?:^|\\s)${RegExp.escape(k)}(?:\\s|\$)');
        if (pattern.hasMatch(norm) && k.length > bestKeyLen) {
          matchedDish = item;
          bestKeyLen = k.length;
        }
      }
    }

    // Nếu không khớp món nấu sẵn, thử kiểm tra nguyên liệu thô qua VoiceIngredientParser
    String dishName = '';
    int kcal = 0;
    int protein = 0;
    int carbs = 0;
    int fat = 0;

    if (matchedDish != null) {
      final baseName = matchedDish['name'] as String;
      dishName = qty != 1.0
          ? '${qty == qty.roundToDouble() ? qty.round() : qty} phần $baseName'
          : baseName;

      if (explicitKcal != null && explicitKcal > 0) {
        kcal = explicitKcal;
        final baseKcal = (matchedDish['kcal'] as int).toDouble();
        final ratio = baseKcal > 0 ? (kcal / baseKcal) : 1.0;
        protein = ((matchedDish['p'] as int) * ratio).round();
        carbs = ((matchedDish['c'] as int) * ratio).round();
        fat = ((matchedDish['f'] as int) * ratio).round();
      } else {
        kcal = ((matchedDish['kcal'] as int) * qty).round();
        protein = ((matchedDish['p'] as int) * qty).round();
        carbs = ((matchedDish['c'] as int) * qty).round();
        fat = ((matchedDish['f'] as int) * qty).round();
      }
    } else {
      final parsedIngs = VoiceIngredientParser.parseSpokenText(rawText);
      if (parsedIngs.isNotEmpty) {
        dishName = parsedIngs.map((e) => '${e.weight}g ${e.name}').join(' + ');
        final calcKcal = parsedIngs.fold(0, (s, e) => s + e.totalCalories);
        final calcP = parsedIngs.fold(0.0, (s, e) => s + e.totalProtein).round();
        final calcC = parsedIngs.fold(0.0, (s, e) => s + e.totalCarbs).round();
        final calcF = parsedIngs.fold(0.0, (s, e) => s + e.totalFat).round();

        if (explicitKcal != null && explicitKcal > 0) {
          final ratio = calcKcal > 0 ? explicitKcal / calcKcal : 1.0;
          kcal = explicitKcal;
          protein = (calcP * ratio).round();
          carbs = (calcC * ratio).round();
          fat = (calcF * ratio).round();
        } else {
          kcal = calcKcal;
          protein = calcP;
          carbs = calcC;
          fat = calcF;
        }
      } else {
        // Fallback: trích tên món từ câu nhắn + dùng explicitKcal (hoặc ước lượng theo loại bữa)
        dishName = _extractFallbackDishName(rawText);
        kcal = explicitKcal ?? (isExtra ? 250 : 520);
        // Ước lượng macro cân đối nếu không rõ món
        protein = ((kcal * (isExtra ? 0.12 : 0.22)) / 4).round();
        carbs = ((kcal * (isExtra ? 0.56 : 0.48)) / 4).round();
        fat = ((kcal * (isExtra ? 0.32 : 0.30)) / 9).round();
      }
    }

    return {
      'mealType': mealType,
      'isExtra': isExtra,
      'dishName': dishName,
      'kcal': kcal,
      'protein': protein,
      'carbs': carbs,
      'fat': fat,
      'isExplicitKcal': explicitKcal != null,
    };
  }

  static String _extractFallbackDishName(String rawText) {
    String cleaned = rawText
        .replaceAll(RegExp(r'\d+(?:[\.,]\d+)?\s*(kcal|calo|cal)\b', caseSensitive: false), '')
        .replaceAll(
          RegExp(
            r'(buổi\s+sáng|buổi\s+trưa|buổi\s+chiều|buổi\s+tối|sáng\s+nay|trưa\s+nay|chiều\s+nay|tối\s+nay|hôm\s+nay|tôi|mình|em|anh|vừa|mới|đã|lỡ|ăn\s+thêm|uống\s+thêm|ăn|uống)',
            caseSensitive: false,
          ),
          ' ',
        )
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (cleaned.isEmpty) return 'Món ăn ngoài kế hoạch';
    return cleaned[0].toUpperCase() + cleaned.substring(1);
  }

  // ---------------------------------------------------------------------------
  // Helper: Thuật toán Bù trừ Calo theo ngày
  // ---------------------------------------------------------------------------

  /// Điều chỉnh danh sách bữa ăn của 1 ngày, trả về phần delta chưa hấp thụ hết
  static int _rebalanceDayMeals({
    required List<MealPlan> dayMeals,
    required int deltaToAbsorb,
    required List<MealPlan> updatedPlans,
    required String dishName,
    required List<Map<String, dynamic>> outAdjustments,
    required String dateLabel,
  }) {
    if (dayMeals.isEmpty || deltaToAbsorb.abs() <= 40) return deltaToAbsorb;

    // Tính dung lượng điều chỉnh an toàn cho từng bữa
    int totalCapacity = 0;
    final Map<String, int> mealCapacities = {};

    for (final m in dayMeals) {
      final origKcal = m.kcal ?? 400;
      final isSnack = _canonicalMealType(m.mealType) == 'snack';
      if (deltaToAbsorb > 0) {
        // Cắt giảm: giữ sàn tối thiểu 300 kcal cho bữa chính, 100 kcal cho bữa phụ
        final minFloor = isSnack ? 100 : 300;
        final cap = (origKcal - minFloor).clamp(0, origKcal);
        mealCapacities[m.id] = cap;
        totalCapacity += cap;
      } else {
        // Bù thêm: tối đa +250 kcal cho bữa chính, +150 kcal cho bữa phụ
        final cap = isSnack ? 150 : 250;
        mealCapacities[m.id] = cap;
        totalCapacity += cap;
      }
    }

    if (totalCapacity <= 0) return deltaToAbsorb;

    final int targetAbsorb = deltaToAbsorb > 0
        ? deltaToAbsorb.clamp(0, totalCapacity)
        : -((-deltaToAbsorb).clamp(0, totalCapacity));

    int actuallyAbsorbed = 0;

    for (int i = 0; i < dayMeals.length; i++) {
      final m = dayMeals[i];
      final cap = mealCapacities[m.id] ?? 0;
      if (cap <= 0) continue;

      final origKcal = m.kcal ?? 400;
      int share;
      if (i == dayMeals.length - 1) {
        share = (targetAbsorb - actuallyAbsorbed).clamp(-cap, cap);
      } else {
        share = ((targetAbsorb * cap) / totalCapacity).round().clamp(-cap, cap);
      }
      if (share == 0) continue;

      final int newKcal = origKcal - share; // share > 0 -> giảm, share < 0 -> tăng
      final double scale = origKcal > 0 ? (newKcal / origKcal) : 1.0;

      final origP = m.protein ?? 25;
      final origC = m.carbs ?? 35;
      final origF = m.fat ?? 10;

      // Khi cắt giảm calo: ưu tiên giữ Protein (giảm Carbs & Fat nhiều hơn để bảo vệ cơ bắp)
      int newP;
      int newC;
      int newF;
      if (share > 0) {
        newP = (origP * (0.5 + 0.5 * scale)).round().clamp(10, origP);
        final remainKcalForCF = (newKcal - newP * 4).clamp(0, newKcal);
        final origCFKcal = (origC * 4 + origF * 9);
        if (origCFKcal > 0) {
          final cfRatio = remainKcalForCF / origCFKcal;
          newC = (origC * cfRatio).round().clamp(0, origC);
          newF = (origF * cfRatio).round().clamp(0, origF);
        } else {
          newC = (origC * scale).round();
          newF = (origF * scale).round();
        }
      } else {
        newP = (origP * scale).round();
        newC = (origC * scale).round();
        newF = (origF * scale).round();
      }

      actuallyAbsorbed += share;

      final String tip = share > 0
          ? 'Giảm bớt tinh bột/dầu mỡ (-$share kcal), giữ nguyên lượng đạm (${newP}g P)'
          : 'Tăng thêm khẩu phần (+${-share} kcal) để đủ năng lượng mục tiêu';

      final MealPlan adjusted = m.copyWith(
        kcal: newKcal,
        protein: newP,
        carbs: newC,
        fat: newF,
        notes: '⚖️ Bù trừ từ "$dishName": ${share > 0 ? "-$share" : "+${-share}"} kcal → $newKcal kcal',
      );

      final idx = updatedPlans.indexWhere((p) => p.id == m.id);
      if (idx != -1) {
        updatedPlans[idx] = adjusted;
      }

      outAdjustments.add({
        'planId': m.id,
        'dateLabel': dateLabel,
        'mealType': _canonicalMealType(m.mealType),
        'mealLabel': _mealLabel(m.mealType),
        'mealName': m.name,
        'oldKcal': origKcal,
        'newKcal': newKcal,
        'diffKcal': -share,
        'oldProtein': origP,
        'newProtein': newP,
        'oldCarbs': origC,
        'newCarbs': newC,
        'oldFat': origF,
        'newFat': newF,
        'tip': tip,
      });
    }

    return deltaToAbsorb - actuallyAbsorbed;
  }

  /// Nếu người dùng chưa lưu lịch hôm nay, vẫn tính toán rõ các bữa còn lại theo tỷ lệ chuẩn
  static int _rebalanceVirtualRemainingToday({
    required int reportedOrder,
    required int targetDayKcal,
    required int deltaToAbsorb,
    required List<Map<String, dynamic>> outAdjustments,
    required String dateLabel,
  }) {
    final slots = [
      {'order': 0, 'type': 'breakfast', 'name': 'Bữa sáng tiêu chuẩn', 'ratio': 0.25, 'min': 300},
      {'order': 1, 'type': 'lunch', 'name': 'Bữa trưa tiêu chuẩn', 'ratio': 0.35, 'min': 300},
      {'order': 2, 'type': 'snack', 'name': 'Bữa phụ chiều', 'ratio': 0.10, 'min': 100},
      {'order': 3, 'type': 'dinner', 'name': 'Bữa tối giàu đạm, ít tinh bột', 'ratio': 0.30, 'min': 300},
    ];

    final remaining = slots.where((s) => (s['order'] as int) > reportedOrder).toList();
    if (remaining.isEmpty) return deltaToAbsorb;

    int totalCap = 0;
    final List<int> caps = [];
    for (final s in remaining) {
      final orig = (targetDayKcal * (s['ratio'] as double)).round();
      final minFloor = s['min'] as int;
      final cap = deltaToAbsorb > 0 ? (orig - minFloor).clamp(0, orig) : (s['type'] == 'snack' ? 150 : 250);
      caps.add(cap);
      totalCap += cap;
    }

    if (totalCap <= 0) return deltaToAbsorb;

    final int targetAbsorb = deltaToAbsorb > 0
        ? deltaToAbsorb.clamp(0, totalCap)
        : -((-deltaToAbsorb).clamp(0, totalCap));

    int absorbed = 0;
    for (int i = 0; i < remaining.length; i++) {
      final s = remaining[i];
      final cap = caps[i];
      if (cap <= 0) continue;

      final orig = (targetDayKcal * (s['ratio'] as double)).round();
      final share = (i == remaining.length - 1)
          ? (targetAbsorb - absorbed).clamp(-cap, cap)
          : ((targetAbsorb * cap) / totalCap).round().clamp(-cap, cap);
      if (share == 0) continue;

      final newKcal = orig - share;
      absorbed += share;

      outAdjustments.add({
        'planId': null,
        'dateLabel': dateLabel,
        'mealType': s['type'],
        'mealLabel': _mealLabel(s['type'] as String),
        'mealName': s['name'],
        'oldKcal': orig,
        'newKcal': newKcal,
        'diffKcal': -share,
        'oldProtein': ((orig * 0.30) / 4).round(),
        'newProtein': ((orig * 0.30) / 4).round(),
        'oldCarbs': ((orig * 0.45) / 4).round(),
        'newCarbs': ((newKcal * 0.35) / 4).round(),
        'oldFat': ((orig * 0.25) / 9).round(),
        'newFat': ((newKcal * 0.20) / 9).round(),
        'tip': share > 0
            ? 'Giảm -$share kcal bằng cách cắt bớt tinh bột, giữ đủ đạm'
            : 'Tăng +${-share} kcal để bù năng lượng thiếu',
      });
    }

    return deltaToAbsorb - absorbed;
  }

  static List<Map<String, dynamic>> _buildSuggestedDayMeals(int newDayKcal, int cutKcal) {
    final b = (newDayKcal * 0.25).round();
    final l = (newDayKcal * 0.35).round();
    final d = (newDayKcal * 0.30).round();
    final s = newDayKcal - b - l - d;
    final actionText = cutKcal > 0 ? 'Giảm nhẹ tinh bột' : 'Bổ sung thêm năng lượng';
    return [
      {'mealLabel': 'Bữa sáng', 'mealName': 'Yến mạch / Trứng & Bánh mì đen', 'newKcal': b, 'tip': actionText},
      {'mealLabel': 'Bữa trưa', 'mealName': 'Ức gà / Thăn bò áp chảo & Cơm gạo lứt', 'newKcal': l, 'tip': actionText},
      {'mealLabel': 'Bữa tối', 'mealName': 'Cá hồi / Salad ức gà thanh đạm', 'newKcal': d, 'tip': actionText},
      {'mealLabel': 'Bữa phụ', 'mealName': 'Sữa chua không đường / Trứng luộc', 'newKcal': s, 'tip': actionText},
    ];
  }

  static String _buildBotSummaryText({
    required String dishName,
    required String mealLabel,
    required bool isExtra,
    required int eatenKcal,
    required int eatenP,
    required int eatenC,
    required int eatenF,
    required bool isExplicitKcal,
    required MealPlan? replacedPlan,
    required int baselineSlotKcal,
    required int targetDayKcal,
    required String userGoal,
    required int deltaKcal,
    required List<Map<String, dynamic>> todayAdjustments,
    required List<Map<String, dynamic>> nextDaysAdjustments,
  }) {
    final kcalSourceNote = isExplicitKcal ? 'theo số bạn nhập' : 'ước tính chuẩn dinh dưỡng';
    final buffer = StringBuffer();

    buffer.writeln('🤖 Đã ghi nhận **$dishName** ($eatenKcal kcal — $kcalSourceNote) vào **$mealLabel**.');
    buffer.writeln('📊 Macro món ăn: **${eatenP}g Protein • ${eatenC}g Carbs • ${eatenF}g Fat**.');
    buffer.writeln();

    if (deltaKcal > 40) {
      if (isExtra) {
        buffer.writeln('⚠️ Vì đây là món ăn thêm ngoài kế hoạch, hôm nay bạn đang **dư +$deltaKcal kcal** so với mục tiêu **$userGoal** ($targetDayKcal kcal/ngày).');
      } else {
        final oldName = replacedPlan?.name ?? 'định mức $mealLabel';
        buffer.writeln('⚠️ So với $oldName ($baselineSlotKcal kcal), bữa này đang **vượt +$deltaKcal kcal** so với mục tiêu **$userGoal** ($targetDayKcal kcal/ngày).');
      }
      buffer.writeln();
      if (todayAdjustments.isNotEmpty && nextDaysAdjustments.isNotEmpty) {
        buffer.write('✨ Tôi đã tính toán phương án **giảm nhẹ các bữa còn lại hôm nay** (vẫn giữ tối thiểu 300 kcal/bữa chính để bảo vệ cơ bắp) và **chia phần dư sang ${nextDaysAdjustments.length} ngày tiếp theo**.');
      } else if (todayAdjustments.isNotEmpty) {
        buffer.write('✨ Tôi đã tự động **cắt giảm tinh bột/chất béo ở các bữa còn lại hôm nay** (giữ nguyên Protein) để tổng calo ngày vẫn khớp **$targetDayKcal kcal**.');
      } else {
        buffer.write('✨ Vì không còn bữa chính nào sau bữa này hôm nay, tôi đã **chia đều phần dư sang ${nextDaysAdjustments.length} ngày tiếp theo** để cân bằng mục tiêu tuần!');
      }
    } else if (deltaKcal < -40) {
      buffer.writeln('📉 Bữa này thấp hơn kế hoạch **${deltaKcal.abs()} kcal** so với mục tiêu **$userGoal** ($targetDayKcal kcal/ngày).');
      buffer.write('✨ Tôi đã tự động **bổ sung thêm năng lượng vào các bữa tiếp theo** để bạn không bị thiếu hụt dinh dưỡng.');
    } else {
      buffer.write('✅ Tuyệt vời! Lượng calo của **$dishName** hoàn toàn khớp với mục tiêu **$userGoal** ($targetDayKcal kcal/ngày). Các bữa còn lại được giữ nguyên!');
    }

    return buffer.toString();
  }

  // ---------------------------------------------------------------------------
  // Utilities
  // ---------------------------------------------------------------------------

  static int _resolveTargetKcal(Map<String, dynamic>? profile, String goal) {
    final target = (profile?['targetMacros']?['calories'] as num?)?.toInt() ?? 0;
    if (target >= 1000) return target;
    final tdee = (profile?['tdeeKcal'] as num?)?.toDouble() ?? 2200;
    final g = goal.toLowerCase();
    if (g.contains('tăng') && g.contains('giảm')) return (tdee - 150).round();
    if (g.contains('giảm') || g.contains('cut') || g.contains('siết')) return (tdee - 400).round();
    if (g.contains('tăng') || g.contains('bulk')) return (tdee + 300).round();
    return tdee.round();
  }

  static int _defaultSlotBudget(String mealType, int dayTarget) {
    switch (mealType) {
      case 'breakfast':
        return (dayTarget * 0.25).round();
      case 'lunch':
        return (dayTarget * 0.35).round();
      case 'dinner':
        return (dayTarget * 0.30).round();
      default:
        return (dayTarget * 0.10).round();
    }
  }

  static String _canonicalMealType(String raw) {
    final v = _normalize(raw);
    if (v.contains('sang') || v == 'breakfast') return 'breakfast';
    if (v.contains('trua') || v == 'lunch') return 'lunch';
    if (v.contains('toi') || v == 'dinner') return 'dinner';
    return 'snack';
  }

  static int _mealOrder(String canonicalType, {bool isExtra = false}) {
    if (isExtra && canonicalType == 'snack') return 2;
    switch (canonicalType) {
      case 'breakfast':
        return 0;
      case 'lunch':
        return 1;
      case 'snack':
        return 2;
      case 'dinner':
        return 3;
      default:
        return 2;
    }
  }

  static String _mealLabel(String value) {
    final v = _normalize(value);
    if (v.contains('sang') || v == 'breakfast') return 'Bữa sáng';
    if (v.contains('trua') || v == 'lunch') return 'Bữa trưa';
    if (v.contains('toi') || v == 'dinner') return 'Bữa tối';
    if (v.contains('phu') || v == 'snack') return 'Bữa phụ';
    return value;
  }

  static String _weekdayName(int weekday) {
    switch (weekday) {
      case 1:
        return 'Thứ 2';
      case 2:
        return 'Thứ 3';
      case 3:
        return 'Thứ 4';
      case 4:
        return 'Thứ 5';
      case 5:
        return 'Thứ 6';
      case 6:
        return 'Thứ 7';
      case 7:
        return 'Chủ nhật';
      default:
        return 'Thứ $weekday';
    }
  }

  static String _normalize(String input) {
    return IngredientNormalizer.removeDiacritics(input.toLowerCase())
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }
}
