import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../../models/chat_message.dart';
import '../../models/voice_ingredient_result.dart';
import '../api_service.dart';
import '../carb_cycling_service.dart';
import '../meal_plan_service.dart';
import 'calorie_rebalance_service.dart';
import 'dietary_safety_service.dart';
import 'ingredient_normalizer.dart';
import 'voice_ingredient_parser.dart';

class NutriGymChatService {
  /// Xử lý tin nhắn người dùng và trả về phản hồi thông minh từ AI Assistant
  static Future<ChatMessage> processMessage(
    String userText, {
    List<Map<String, dynamic>>? availableIngredients,
    Map<String, dynamic>? customMealPlanOptions,
  }) async {
    final text = userText.trim();
    if (text.isEmpty && customMealPlanOptions == null) {
      return ChatMessage.botText('Xin chào! Tôi có thể giúp gì cho chế độ dinh dưỡng và kho thực phẩm của bạn hôm nay?');
    }

    // Nếu có tùy chọn Meal Prep từ Modal Sheet, ưu tiên trực tiếp tạo kế hoạch
    if (customMealPlanOptions != null) {
      return await generateMealPlan(
        prompt: text.isNotEmpty ? text : 'Lập kế hoạch mealprep',
        forceFromFridge: customMealPlanOptions['forceFromFridge'] == true,
        customOptions: customMealPlanOptions,
      );
    }

    final lower = text.toLowerCase();

    // 1. INTENT: Lời chào hoặc câu hỏi giới thiệu (Greeting)
    if (_isGreeting(lower)) {
      return ChatMessage.botText(
        'Xin chào Gymer! 💪 Tôi là **NutriGym AI Assistant** — Trợ lý ảo dinh dưỡng thể hình của bạn.\n\n'
        'Tôi có thể giúp bạn:\n'
        '• 🎙️ **Thêm nguyên liệu vào tab Nguyên liệu** qua giọng nói hoặc văn bản (VD: *"Hôm nay có 300g ức gà và 3 quả trứng"*)\n'
        '• 🍲 **Gợi ý món ăn dinh dưỡng** từ các nguyên liệu bạn chọn (VD: *"Nấu món gì với ức gà và trứng?"*)\n'
        '• 🥩 **Tư vấn dinh dưỡng tăng cơ/giảm mỡ** (VD: *"Cần nạp bao nhiêu protein để tăng cơ?"*)'
      );
    }

    // 2. INTENT: Kiểm tra danh sách nguyên liệu đã chọn
    if (_isIngredientsListIntent(lower)) {
      return _handleIngredientsListCheck(availableIngredients);
    }

    // 2.5 INTENT: Bù trừ Calo tự động (FR-2.4) qua hội thoại tự nhiên
    // VD: "buổi trưa nay tôi ăn bún bò", "chiều tôi ăn thêm 1 cái bánh quy 213kcal"
    if (CalorieRebalanceService.isRebalanceIntent(text)) {
      return await CalorieRebalanceService.handleRebalanceMessage(text);
    }

    // 3. INTENT: Tư vấn dinh dưỡng thể hình (Gym Nutrition Q&A)
    // Ưu tiên cao cho các thắc mắc khoa học thể hình (Protein, Pre/Post-workout, Creatine, Bulking, Cutting)
    final nutritionAdvice = _matchNutritionAdvice(lower);
    if (nutritionAdvice != null) {
      return ChatMessage.botText(nutritionAdvice);
    }

    // 4. INTENT: Thêm nguyên liệu bằng giọng nói/văn bản (Ingredient Extraction & Management)
    final parsedIngredients = VoiceIngredientParser.parseSpokenText(
      text,
      availableIngredients: availableIngredients,
    );
    if (parsedIngredients.isNotEmpty && _isIngredientAddIntent(lower, parsedIngredients)) {
      return _handleIngredientAdd(parsedIngredients);
    }

    // INTENT: Lập kế hoạch thực đơn tuần Carb Cycling theo chu kỳ tập luyện
    if (_isCarbCyclingIntent(lower)) {
      return await generateCarbCyclingMealPlan(prompt: text);
    }

    // INTENT: Lập thực đơn thông minh & Kế hoạch Meal Prep (Smart Meal Planning)
    if (_isMealPlanIntent(lower)) {
      return await generateMealPlan(
        prompt: text,
        forceFromFridge: lower.contains('tủ lạnh') || lower.contains('có sẵn') || lower.contains('trong tủ'),
      );
    }

    // 5. INTENT: Gợi ý công thức món ăn (Recipe Suggestions)
    if (_isRecipeIntent(lower)) {
      return await _handleRecipeSuggestion(text, lower, availableIngredients);
    }

    // Fallback: Trả lời tự nhiên và gợi ý hành động
    return ChatMessage.botText(
      'Tôi đã lắng nghe bạn! Với vai trò là Trợ lý AI NutriGym, bạn có thể:\n\n'
      '1. Nói hoặc gõ danh sách nguyên liệu để thêm trực tiếp vào tab Nguyên liệu.\n'
      '2. Hỏi tôi gợi ý món ăn dinh dưỡng từ các nguyên liệu sẵn có.\n'
      '3. Đặt câu hỏi về cách tính Macro, Protein, bữa ăn trước/sau buổi tập gym.\n\n'
      'Bạn muốn thực hiện điều gì tiếp theo?'
    );
  }

  // ---------------------------------------------------------------------------
  // Xử lý các Intent
  // ---------------------------------------------------------------------------

  static bool _isGreeting(String text) {
    return text == 'hi' ||
        text == 'hello' ||
        text.startsWith('chào') ||
        text.startsWith('xin chào') ||
        text.contains('bạn là ai') ||
        text.contains('giúp gì');
  }

  static bool _isIngredientsListIntent(String text) {
    return text.contains('nguyên liệu đã chọn') ||
        text.contains('danh sách nguyên liệu') ||
        text.contains('đã chọn gì') ||
        text.contains('nguyên liệu hiện có') ||
        text.contains('xem nguyên liệu');
  }

  static ChatMessage _handleIngredientsListCheck(List<Map<String, dynamic>>? ingredients) {
    final items = ingredients ?? [];
    if (items.isEmpty) {
      return ChatMessage.botText(
        'Danh sách nguyên liệu của bạn hiện đang trống! 🥗\n\n'
        'Bạn có thể nói hoặc gõ nguyên liệu bạn muốn thêm (ví dụ: *"Thêm 300g ức gà, 4 quả trứng và 2 củ khoai tây"*), tôi sẽ thêm ngay vào tab Nguyên liệu cho bạn.'
      );
    }

    int totalCalories = 0;
    double totalProtein = 0;
    for (final item in items) {
      final kcal = (item['kcalPer100g'] ?? 100) as num;
      final w = (item['weight'] ?? 100) as num;
      totalCalories += (kcal * w / 100).round();
      totalProtein += (((item['protein'] as num?) ?? 10) * w / 100);
    }

    final summary = 'Tab Nguyên liệu của bạn hiện có **${items.length} món**:\n'
        '🔥 Tổng năng lượng: **$totalCalories kcal**\n'
        '💪 Tổng Protein: **${totalProtein.round()}g đạm**\n\n'
        'Dưới đây là các thực phẩm sẵn sàng để bạn chế biến hoặc gợi ý món ăn:';

    return ChatMessage.botIngredients(
      text: summary,
      ingredients: items.map((i) => VoiceIngredientResult(
        name: i['name']?.toString() ?? '',
        rawSpokenText: '',
        icon: i['icon']?.toString() ?? '🥗',
        weight: (i['weight'] as num?)?.toInt() ?? 100,
        kcalPer100g: (i['kcalPer100g'] as num?)?.toInt() ?? 100,
        protein: ((i['protein'] as num?) ?? 10).toDouble(),
        carbs: ((i['carbs'] as num?) ?? 5).toDouble(),
        fat: ((i['fat'] as num?) ?? 3).toDouble(),
      )).toList(),
    );
  }

  static bool _isCarbCyclingIntent(String text) {
    final keywords = [
      'carb cycling',
      'thực đơn tuần',
      'kế hoạch thực đơn tuần',
      'lên kế hoạch thực đơn tuần',
      'lên kế hoạch thực đơn',
      'kế hoạch tuần',
      'lịch ăn tuần',
      'lập lịch ăn',
      'chu kỳ tập',
      'chu kỳ tập luyện',
      'tập nặng chân lưng',
      'tăng tinh bột',
      'hạ thấp carb',
      'xoay vòng carb',
      'chân/lưng',
      'tập nặng',
      'tinh bột',
    ];
    return keywords.any((k) => text.contains(k));
  }

  static bool _isMealPlanIntent(String text) {
    final keywords = [
      'lập thực đơn',
      'lên thực đơn',
      'tạo thực đơn',
      'kế hoạch ăn',
      'lập kế hoạch ăn',
      'lên lịch ăn',
      'tạo lịch',
      'thực đơn tăng cơ',
      'thực đơn giảm mỡ',
      'thực đơn từ tủ lạnh',
      'thực đơn có sẵn',
      'meal prep',
      'meal plan',
      'lập lịch',
      'thực đơn',
    ];
    return keywords.any((k) => text.contains(k));
  }

  static Future<ChatMessage> generateCarbCyclingMealPlan({
    required String prompt,
  }) async {
    double baselineKcal = 2200;
    try {
      final profile = await ApiService.getProfile();
      if (profile != null && profile['tdeeKcal'] != null) {
        baselineKcal = (profile['tdeeKcal'] as num).toDouble();
      }
    } catch (_) {}

    final weeklyPlan = CarbCyclingService.generateWeeklyPlan(
      baselineKcal: baselineKcal,
      presetId: 'standard_4day',
    );

    final List<Map<String, dynamic>> days = [];
    int totalKcalSum = 0;
    int totalProSum = 0;
    int totalCarbsSum = 0;
    int totalFatSum = 0;

    for (final day in weeklyPlan) {
      int dayKcal = 0;
      int dayPro = 0;
      int dayCarbs = 0;
      int dayFat = 0;

      final mealsList = day.meals.map((m) {
        final kcal = (m['kcal'] as num?)?.toInt() ?? 0;
        final pro = (m['protein'] as num?)?.toInt() ?? 0;
        final carbs = (m['carbs'] as num?)?.toInt() ?? 0;
        final fat = (m['fat'] as num?)?.toInt() ?? 0;

        dayKcal += kcal;
        dayPro += pro;
        dayCarbs += carbs;
        dayFat += fat;

        final ings = (m['ingredients'] as List? ?? []).map((i) {
          final s = i.toString();
          return {'name': s, 'amount': 100, 'unit': 'g'};
        }).toList();

        return {
          'type': m['mealType'] ?? 'Bữa ăn',
          'name': m['name'] ?? '',
          'kcal': kcal,
          'protein': pro,
          'carbs': carbs,
          'fat': fat,
          'carbBadge': m['carbBadge'],
          'ingredients': ings,
        };
      }).toList();

      totalKcalSum += dayKcal;
      totalProSum += dayPro;
      totalCarbsSum += dayCarbs;
      totalFatSum += dayFat;

      days.add({
        'dayName': day.dayName,
        'date': '${day.date.day.toString().padLeft(2, '0')}/${day.date.month.toString().padLeft(2, '0')}',
        'workoutType': day.dayType.name,
        'workoutTypeName': day.dayType.label,
        'workoutFocus': day.focus,
        'carbLevel': day.dayType.carbLevel,
        'carbBadge': day.dayType.carbBadge,
        'targetKcal': day.targetKcal,
        'targetCarbs': day.targetCarbs,
        'targetProtein': day.targetProtein,
        'targetFat': day.targetFat,
        'cookType': day.dayType.carbLevel,
        'notes': '${day.dayType.carbBadge} • ${day.focus}',
        'meals': mealsList,
      });
    }

    // 9.5. Tổng hợp lịch nấu mẻ Meal Prep cấp đông ngay trong Ngày 1 (nếu có ngày Meal Prep)
    final batchPrepTask = _buildBatchPrepTask(days);
    if (batchPrepTask != null && days.isNotEmpty) {
      days[0]['batchPrepTask'] = batchPrepTask;
    }

    final avgDailyKcal = (totalKcalSum / days.length).round();
    final avgDailyPro = (totalProSum / days.length).round();
    final avgDailyCarbs = (totalCarbsSum / days.length).round();
    final avgDailyFat = (totalFatSum / days.length).round();

    final mealPlanData = {
      'planType': 'carb_cycling',
      'planTypeName': 'Kế Hoạch Thực Đơn Tuần (Carb Cycling)',
      'targetGoal': 'Carb Cycling theo Chu kỳ Tập luyện',
      'isCarbCycling': true,
      'targetCalories': baselineKcal.round(),
      'targetProtein': ((baselineKcal * 0.28) / 4).round(),
      'avgDailyKcal': avgDailyKcal,
      'avgDailyPro': avgDailyPro,
      'avgDailyCarbs': avgDailyCarbs,
      'avgDailyFat': avgDailyFat,
      'days': days,
      'isConfirmedAndSaved': false,
    };

    final introText =
        '🤖 **NutriGym AI đã lập xong Kế hoạch Thực Đơn Tuần Carb Cycling cho bạn!**\n\n'
        'Thực đơn 7 ngày bám sát chu kỳ tập luyện với cơ chế khoa học thể hình:\n'
        '• 🔥 **Ngày tập nặng (Chân/Lưng)**: Tự động TĂNG tinh bột (High Carb) để nạp đầy glycogen cơ bắp, hỗ trợ đẩy tạ nặng & phục hồi tối đa.\n'
        '• ⚡ **Ngày tập nhẹ (Ngực/Tay/Vai)**: Giữ mức tinh bột VỪA PHẢI (Moderate Carb) cân bằng năng lượng.\n'
        '• 🌿 **Ngày nghỉ ngơi**: HẠ THẤP tinh bột (Low Carb), tăng chất béo tốt để kích hoạt đốt mỡ tự nhiên và tăng độ nhạy insulin.\n\n'
        'Bạn có thể nhấn **XÁC NHẬN & LƯU VÀO LỊCH** bên dưới để đồng bộ vào Lịch Ăn!';

    return ChatMessage.botMealPlan(
      text: introText,
      mealPlanData: mealPlanData,
    );
  }

  static bool _isSeasoningOrCondiment(String name, String unit, double amount) {
    final norm = IngredientNormalizer.removeDiacritics(name.toLowerCase().trim());
    if (unit.toLowerCase() == 'ml' && amount <= 60) return true;
    const keywords = [
      'dau o liu',
      'dau olive',
      'dau an',
      'dau me',
      'nuoc mam',
      'nuoc tuong',
      'xi dau',
      'hat nem',
      'tieu',
      'muoi',
      'duong',
      'mat ong',
      'giam',
      'chanh',
      'toi',
      'gung',
      'hanh la',
      'hanh tim',
      'ot ',
      'bo lat',
      'sot ',
    ];
    return keywords.any((k) => norm.contains(k)) || norm == 'ot';
  }

  /// Gom nguyên liệu sống cho mẻ Meal Prep cấp đông (gộp trùng & đếm số phần từng món, tách gia vị).
  static Map<String, dynamic>? _buildBatchPrepTask(List<Map<String, dynamic>> days) {
    final List<String> prepDayLabels = [];
    int frozenMealsCount = 0;
    final Map<String, Map<String, dynamic>> batchIngMap = {};
    final Set<String> seasoningNames = {};

    for (int i = 0; i < days.length; i++) {
      final d = days[i];
      if (d['isMealPrep'] != true) continue;
      final dMeals = (d['meals'] as List? ?? []);
      bool hasFreezableInDay = false;
      for (final m in dMeals) {
        if (m is! Map) continue;
        if (m['alreadyEaten'] == true || m['isFreezable'] == false || m['fromExistingBox'] == true) continue;
        hasFreezableInDay = true;
        frozenMealsCount++;
        final Set<String> seenInMeal = {};
        for (final ing in (m['ingredients'] as List? ?? [])) {
          if (ing is! Map) continue;
          final rawName = (ing['name'] ?? '').toString().trim();
          final rawIng = IngredientNormalizer.toRawGroceryIngredient(rawName);
          final cName = IngredientNormalizer.canonicalizeName(rawIng);
          if (cName.isEmpty || IngredientNormalizer.isFinishedDishName(cName)) continue;
          final amt = (ing['amount'] as num?)?.toDouble() ?? 0.0;
          if (amt <= 0) continue;
          final unit = (ing['unit'] ?? 'g').toString().trim();

          if (_isSeasoningOrCondiment(cName, unit, amt)) {
            seasoningNames.add(cName);
            continue;
          }

          final key = '${IngredientNormalizer.removeDiacritics(cName.toLowerCase())}__${unit.toLowerCase()}';
          final isNewInMeal = seenInMeal.add(key);
          if (batchIngMap.containsKey(key)) {
            batchIngMap[key]!['amount'] = (batchIngMap[key]!['amount'] as double) + amt;
            if (isNewInMeal) {
              batchIngMap[key]!['portions'] = (batchIngMap[key]!['portions'] as int) + 1;
            }
          } else {
            batchIngMap[key] = {
              'name': cName,
              'amount': amt,
              'unit': unit,
              'portions': 1,
            };
          }
        }
      }
      if (hasFreezableInDay) {
        prepDayLabels.add('Ngày ${i + 1}');
      }
    }

    if (prepDayLabels.isEmpty || batchIngMap.isEmpty || days.isEmpty) return null;

    final batchIngList = batchIngMap.values
        .map((e) => {
              'name': e['name'],
              'amount': (e['amount'] as double).round(),
              'unit': e['unit'],
              'portions': e['portions'],
            })
        .toList();

    return {
      'title': 'Nấu mẻ Meal Prep cấp đông (${prepDayLabels.join(", ")})',
      'servings': prepDayLabels.length,
      'targetDays': prepDayLabels,
      'frozenMealsCount': frozenMealsCount,
      'ingredients': batchIngList,
      if (seasoningNames.isNotEmpty) 'seasonings': seasoningNames.toList(),
    };
  }

  static Future<ChatMessage> generateMealPlan({
    required String prompt,
    bool forceFromFridge = false,
    Map<String, dynamic>? customOptions,
  }) async {
    final profile = await ApiService.getLocalProfile();
    final prefs = await SharedPreferences.getInstance();
    final userId = await ApiService.getUserId() ?? 'guest';
    final fridgeJson = prefs.getString('smart_fridge_items_$userId');
    List<Map<String, dynamic>> fridgeItems = [];
    if (fridgeJson != null && fridgeJson.isNotEmpty) {
      try {
        final List<dynamic> decoded = jsonDecode(fridgeJson);
        fridgeItems = decoded.map((e) => Map<String, dynamic>.from(e)).toList();
      } catch (_) {}
    }

    final lower = prompt.toLowerCase();
    final String sourceMode = customOptions?['sourceMode']?.toString() ??
        (forceFromFridge || customOptions?['forceFromFridge'] == true
            ? (lower.contains('bù đắp') || lower.contains('kết hợp') ? 'hybrid' : 'fridge_only')
            : (lower.contains('tủ lạnh') || lower.contains('có sẵn') ? 'hybrid' : 'market_only'));

    // 1. Mục tiêu thể hình
    String goal = customOptions?['goal']?.toString() ??
        (lower.contains('giảm mỡ') || lower.contains('cutting') || lower.contains('siết')
            ? 'Giảm mỡ'
            : (lower.contains('tăng cơ') || lower.contains('bulking') || lower.contains('tăng cân')
                ? 'Tăng cơ'
                : (lower.contains('duy trì')
                    ? 'Duy trì vóc dáng'
                    : (profile?['fitnessGoal']?.toString() ?? prefs.getString('user_custom_goal') ?? 'Tăng cơ'))));

    // 2. Số ngày lên lịch (3, 5, hoặc 7 ngày)
    final int daysCount = (customOptions?['daysCount'] as num?)?.toInt() ??
        (lower.contains('7 ngày') || lower.contains('cả tuần') || lower.contains('1 tuần')
            ? 7
            : (lower.contains('5 ngày') ? 5 : 3));

    // 3. Chế độ chuẩn bị (prepMode)
    final String prepMode = customOptions?['prepMode']?.toString() ??
        (lower.contains('toàn bộ') || lower.contains('100%')
            ? 'full_prep'
            : (lower.contains('nấu tươi')
                ? 'fresh'
                : (lower.contains('carb cycling') ? 'carb_cycling' : 'hybrid')));

    // 3.5. Số món mỗi bữa chính (1, 2, hoặc 3 món — mặc định 2 món thực tế)
    final int dishesPerMeal = ((customOptions?['dishesPerMeal'] as num?)?.toInt() ??
            (lower.contains('1 món') || lower.contains('một món') || lower.contains('gọn nhẹ')
                ? 1
                : (lower.contains('3 món') || lower.contains('ba món') || lower.contains('mâm cơm') || lower.contains('đầy đủ')
                    ? 3
                    : 2)))
        .clamp(1, 3);

    // 4. Dị ứng & Bệnh lý
    final List<String> rawAllergies = customOptions?['allergies'] != null
        ? List<String>.from(customOptions!['allergies'])
        : (prefs.getStringList('food_allergies') ??
            prefs.getStringList('user_allergies') ??
            (profile?['allergies'] != null ? List<String>.from(profile!['allergies']) : <String>[]));

    final List<String> rawMedical = customOptions?['medicalHistory'] != null
        ? List<String>.from(customOptions!['medicalHistory'])
        : (prefs.getStringList('medical_history') ??
            (profile?['medicalHistory'] != null ? List<String>.from(profile!['medicalHistory']) : <String>[]));

    final List<String> activeAllergies = rawAllergies.where((a) => !a.toLowerCase().contains('không có')).toList();
    final List<String> activeMedical = rawMedical.where((m) => !m.toLowerCase().contains('không có')).toList();

    // 5. TDEE & Target Calories
    final double tdee = (profile?['tdeeKcal'] as num?)?.toDouble() ?? 2200;
    int targetCalories = 2200;
    int targetProtein = 140;

    final bool hasKidneyIssue = activeMedical.any((m) => m.toLowerCase().contains('thận'));

    if (goal == 'Tăng cơ') {
      targetCalories = (tdee + 300).round();
      targetProtein = hasKidneyIssue ? 95 : 150;
    } else if (goal == 'Giảm mỡ') {
      targetCalories = (tdee - 400).round();
      targetProtein = hasKidneyIssue ? 90 : 160;
    } else {
      targetCalories = tdee.round();
      targetProtein = hasKidneyIssue ? 85 : 130;
    }

    // 6. Xây dựng danh sách cảnh báo & biện pháp an toàn (Safeguards)
    final List<String> safeguards = [];
    for (final med in activeMedical) {
      final ml = med.toLowerCase();
      if (ml.contains('gout') || ml.contains('purin')) {
        safeguards.add('🩺 Kiêng Gout: Đã loại trừ thịt bò, thịt đỏ đậm, nội tạng và hải sản giàu purin.');
      } else if (ml.contains('tiểu đường')) {
        safeguards.add('🩺 Kiêng Tiểu đường: Loại bỏ đường tinh luyện & carbs nhanh; ưu tiên yến mạch, gạo lứt, khoai lang.');
      } else if (ml.contains('dạ dày') || ml.contains('trào ngược')) {
        safeguards.add('🩺 Kiêng Đau dạ dày: Chế biến hấp luộc thanh đạm, loại bỏ gia vị cay nồng và đồ chiên ngập dầu.');
      } else if (ml.contains('mỡ máu') || ml.contains('huyết áp')) {
        safeguards.add('🩺 Kiêng Mỡ máu & Tim mạch: Hạn chế mỡ động vật & muối natri, bổ sung cá béo Omega-3.');
      } else if (ml.contains('thận')) {
        safeguards.add('🩺 Kiêng Bệnh thận: Kiểm soát lượng đạm tối ưu (dưới 95g/ngày) để giảm tải cho thận.');
      } else {
        safeguards.add('🩺 Chế độ ăn kiêng cho tình trạng: $med.');
      }
    }
    if (activeAllergies.isNotEmpty) {
      safeguards.add('🛡️ Dị ứng thực phẩm: Đã loại bỏ hoàn toàn ${activeAllergies.join(', ')}.');
    }

    // 7. Đồng bộ công thức từ Database Backend & Bộ công thức Gymer chuẩn an toàn theo Tag Mục tiêu
    final bool isTangCo = goal.toLowerCase().contains('tăng') || goal.toLowerCase().contains('bulk');
    final bool isGiamMo = goal.toLowerCase().contains('giảm') || goal.toLowerCase().contains('siết') || goal.toLowerCase().contains('cut');
    final String? goalTag = isTangCo ? 'tang-co' : (isGiamMo ? 'giam-mo' : null);

    List<Map<String, dynamic>> dbRecipes = [];
    try {
      if (goalTag != null) {
        dbRecipes = await ApiService.getRecipes(tag: goalTag);
      }
      if (dbRecipes.length < 20) {
        final allDb = await ApiService.getRecipes();
        final existingTitles = dbRecipes.map((r) => (r['title'] ?? r['name'] ?? '').toString().toLowerCase()).toSet();
        for (final r in allDb) {
          final t = (r['title'] ?? r['name'] ?? '').toString().toLowerCase();
          if (!existingTitles.contains(t)) {
            dbRecipes.add(r);
          }
        }
      }
    } catch (_) {}

    // Lọc công thức database theo dị ứng và bệnh lý
    final List<Map<String, dynamic>> safeDbRecipes = dbRecipes.where((r) {
      return _isRecipeSafeForUser(
        recipe: r,
        activeAllergies: activeAllergies,
        activeMedical: activeMedical,
      );
    }).toList();

    // Lấy pool công thức dự phòng chuẩn Gymer (đã lọc sạch theo dị ứng và bệnh lý)
    final List<Map<String, dynamic>> safeCurated = getSafeCuratedRecipes(
      activeAllergies: activeAllergies,
      activeMedical: activeMedical,
    );

    // Tính điểm phù hợp theo mục tiêu thể hình (Goal Score)
    int getGoalScore(Map<String, dynamic> r) {
      int score = 0;
      final tags = (r['tags'] is List ? (r['tags'] as List).join(' ') : (r['tags']?.toString() ?? '')).toLowerCase();
      final title = (r['title'] ?? r['name'] ?? '').toLowerCase();
      final kcal = (r['kcal'] is num) ? (r['kcal'] as num).toInt() : ((r['calories'] is num) ? (r['calories'] as num).toInt() : 400);
      final pro = (r['protein'] is num) ? (r['protein'] as num).toDouble() : 20.0;
      final fat = (r['fat'] is num) ? (r['fat'] as num).toDouble() : 10.0;

      // Ưu tiên đạm chuẩn cho dân tập gym (Gymer)
      if (pro >= 35) {
        score += 35;
      } else if (pro >= 25) {
        score += 25;
      } else if (pro >= 18) {
        score += 15;
      }

      if (title.contains('ức gà') || title.contains('thăn bò') || title.contains('bò') || title.contains('cá hồi') || title.contains('tôm')) {
        score += 30;
      }

      if (isTangCo) {
        if (tags.contains('tang-co') || tags.contains('high-protein') || tags.contains('tăng cơ')) score += 40;
        if (kcal >= 450) score += 15;
      } else if (isGiamMo) {
        if (tags.contains('giam-mo') || tags.contains('it-calo') || tags.contains('eat-clean') || tags.contains('low-carb')) score += 40;
        if (fat <= 15) score += 15;
      } else {
        if (tags.contains('eat-clean') || tags.contains('high-protein')) score += 30;
        if (pro >= 25 && kcal >= 400 && kcal <= 600) score += 20;
      }
      return score;
    }

    String getProteinSource(Map<String, dynamic> r) {
      final text = "${r['title'] ?? r['name'] ?? ''} ${r['ingredients'] ?? ''}".toLowerCase();
      if (text.contains('bò') || text.contains('beef') || text.contains('thịt thăn')) return 'beef';
      if (text.contains('cá hồi') || text.contains('salmon') || text.contains('cá ngừ') || text.contains('tôm') || text.contains('shrimp') || text.contains('hải sản') || text.contains('cá basa')) return 'seafood';
      if (text.contains('gà') || text.contains('chicken') || text.contains('ức gà')) return 'chicken';
      if (text.contains('trứng') || text.contains('egg')) return 'egg';
      if (text.contains('đậu') || text.contains('tofu') || text.contains('nấm')) return 'tofu';
      return 'other';
    }

    // Ghép curated chuẩn thể hình lên trước kết hợp cùng database recipes
    List<Map<String, dynamic>> allCandidateRecipes = [
      ...safeCurated,
      ...safeDbRecipes,
    ];

    // Sắp xếp ưu tiên theo điểm mục tiêu thể hình
    allCandidateRecipes.sort((a, b) => getGoalScore(b).compareTo(getGoalScore(a)));

    // Xử lý nguồn nguyên liệu (sourceMode):
    if (sourceMode == 'fridge_only') {
      if (fridgeItems.isNotEmpty) {
        final fridgeNames = fridgeItems.map((f) => f['name']?.toString().toLowerCase() ?? '').toList();
        final matched = allCandidateRecipes.where((r) {
          final rawIngs = r['ingredients'];
          if (rawIngs is List) {
            return rawIngs.any((ing) {
              final ingName = (ing is Map ? ing['name'] : ing?.toString())?.toString().toLowerCase() ?? '';
              return fridgeNames.any((fn) => fn.isNotEmpty && (fn.contains(ingName) || ingName.contains(fn)));
            });
          }
          return false;
        }).toList();
        if (matched.isNotEmpty) {
          allCandidateRecipes = matched;
        }
      }
    }

    // Kiểm tra món phụ / ăn vặt nhẹ (không được để làm bữa trưa hoặc bữa tối chính)
    bool isSideDishOrSnack(Map<String, dynamic> r) {
      final n = (r['title'] ?? r['name'] ?? '').toLowerCase();
      final hasMeat = n.contains('ức gà') || n.contains('thịt') || n.contains('bò') || n.contains('cá') || n.contains('tôm') || n.contains('gà');
      if (n.contains('bắp ngọt') ||
          n.contains('ngô ngọt') ||
          n.contains('hạt chia') ||
          n.contains('sinh tố') ||
          n.contains('sữa chua') ||
          n.contains('khoai lang luộc') ||
          (n.contains('hạt diêm mạch') && !hasMeat) ||
          (n.contains('salad') && !hasMeat)) {
        return true;
      }
      return false;
    }

    // Phân loại món theo khung giờ khoa học
    final List<Map<String, dynamic>> breakfastPool = allCandidateRecipes.where((r) {
      final t = (r['mealType'] ?? r['type'] ?? r['tags']?.toString() ?? '').toLowerCase();
      final n = (r['title'] ?? r['name'] ?? '').toLowerCase();
      return t.contains('breakfast') || t.contains('sáng') || n.contains('yến mạch') || n.contains('bánh mì') || n.contains('sinh tố') || n.contains('trứng') || n.contains('cháo');
    }).toList();
    if (breakfastPool.isEmpty) breakfastPool.addAll(safeCurated.where((r) => r['type'] == 'Bữa Sáng'));

    // Bữa Trưa: BẮT BUỘC là món chính giàu đạm, không được là bắp ngọt hay salad thuần
    final List<Map<String, dynamic>> lunchPool = allCandidateRecipes.where((r) {
      if (isSideDishOrSnack(r)) return false;
      final t = (r['mealType'] ?? r['type'] ?? r['tags']?.toString() ?? '').toLowerCase();
      final n = (r['title'] ?? r['name'] ?? '').toLowerCase();
      final pro = (r['protein'] is num) ? (r['protein'] as num).toDouble() : 0.0;
      final isMainMeal = pro >= 20 || n.contains('cơm') || n.contains('ức gà') || n.contains('bò') || n.contains('cá') || n.contains('tôm') || n.contains('áp chảo') || n.contains('xào') || n.contains('khoai');
      return isMainMeal && (t.contains('lunch') || t.contains('trưa') || t.isEmpty || t.contains('chính'));
    }).toList();
    if (lunchPool.isEmpty) lunchPool.addAll(safeCurated.where((r) => r['type'] == 'Bữa Trưa'));

    // Bữa Tối: Món chính giàu đạm, thanh đạm dễ tiêu
    final List<Map<String, dynamic>> dinnerPool = allCandidateRecipes.where((r) {
      if (isSideDishOrSnack(r)) return false;
      final t = (r['mealType'] ?? r['type'] ?? r['tags']?.toString() ?? '').toLowerCase();
      final n = (r['title'] ?? r['name'] ?? '').toLowerCase();
      final pro = (r['protein'] is num) ? (r['protein'] as num).toDouble() : 0.0;
      final isMainMeal = pro >= 18 || n.contains('cá') || n.contains('ức gà') || n.contains('bò') || n.contains('tôm') || n.contains('canh') || n.contains('cuộn') || n.contains('hấp');
      return isMainMeal && (t.contains('dinner') || t.contains('tối') || t.isEmpty || t.contains('chính'));
    }).toList();
    if (dinnerPool.isEmpty) dinnerPool.addAll(safeCurated.where((r) => r['type'] == 'Bữa Tối'));

    // Bữa Phụ: Đồ ăn nhẹ, khoai, trứng, bắp, sữa chua, hạt
    final List<Map<String, dynamic>> snackPool = allCandidateRecipes.where((r) {
      final t = (r['mealType'] ?? r['type'] ?? r['tags']?.toString() ?? '').toLowerCase();
      return isSideDishOrSnack(r) || t.contains('snack') || t.contains('phụ');
    }).toList();
    if (snackPool.isEmpty) snackPool.addAll(safeCurated.where((r) => r['type'] == 'Bữa Phụ'));

    // Phân nhóm nguồn đạm cho bữa trưa và bữa tối để luân phiên đa dạng
    final beefLunch = lunchPool.where((r) => getProteinSource(r) == 'beef').toList();
    final seafoodLunch = lunchPool.where((r) => getProteinSource(r) == 'seafood').toList();
    final chickenLunch = lunchPool.where((r) => getProteinSource(r) == 'chicken').toList();
    final otherLunch = lunchPool.where((r) => getProteinSource(r) != 'beef' && getProteinSource(r) != 'seafood' && getProteinSource(r) != 'chicken').toList();

    final beefDinner = dinnerPool.where((r) => getProteinSource(r) == 'beef').toList();
    final seafoodDinner = dinnerPool.where((r) => getProteinSource(r) == 'seafood').toList();
    final chickenDinner = dinnerPool.where((r) => getProteinSource(r) == 'chicken').toList();
    final otherDinner = dinnerPool.where((r) => getProteinSource(r) != 'beef' && getProteinSource(r) != 'seafood' && getProteinSource(r) != 'chicken').toList();

    // Kho món rau/canh và món ăn kèm an toàn để ghép bữa 2-3 món
    final veggieSidePool = _getSafeVeggieSideRecipes(
      activeAllergies: activeAllergies,
      activeMedical: activeMedical,
    );
    final accompanimentPool = _getSafeAccompanimentRecipes(
      activeAllergies: activeAllergies,
      activeMedical: activeMedical,
    );

    // 8. Tạo danh sách các ngày theo daysCount và prepMode
    // Kiểm tra các bữa đã ăn hôm nay (isCompleted == true) để cộng gộp vào tổng Calo Ngày 0 (tránh bị tính dư)
    final nowToday = DateTime.now();
    final todayOnly = DateTime(nowToday.year, nowToday.month, nowToday.day);
    List<MealPlan> todayCompletedPlans = [];
    try {
      final existingPlans = await MealPlanService.loadPlans();
      todayCompletedPlans = existingPlans.where((p) {
        final d = DateTime(p.prepDate.year, p.prepDate.month, p.prepDate.day);
        return d == todayOnly && p.isCompleted;
      }).toList();
    } catch (_) {
      todayCompletedPlans = [];
    }

    String normalizeMealSlot(String raw) {
      final lower = IngredientNormalizer.removeDiacritics(raw).toLowerCase();
      if (lower.contains('breakfast') || lower.contains('sang')) return 'breakfast';
      if (lower.contains('lunch') || lower.contains('trua')) return 'lunch';
      if (lower.contains('dinner') || lower.contains('toi')) return 'dinner';
      if (lower.contains('snack') || lower.contains('phu')) return 'snack';
      return 'snack';
    }

    String slotLabelForType(String slotKey) {
      switch (slotKey) {
        case 'breakfast':
          return 'Bữa Sáng';
        case 'lunch':
          return 'Bữa Trưa';
        case 'dinner':
          return 'Bữa Tối';
        default:
          return 'Bữa Phụ';
      }
    }

    final int alreadyEatenKcalTotal = todayCompletedPlans.fold<int>(
      0,
      (sum, p) => sum + (p.kcal ?? 0),
    );
    if (todayCompletedPlans.isNotEmpty) {
      safeguards.add(
        '🍽️ Đã ghi nhận $alreadyEatenKcalTotal kcal từ ${todayCompletedPlans.length} món đã ăn hôm nay và tự động cân đối lại các bữa còn lại để khớp mục tiêu ngày.',
      );
    }

    final dayNames = ['Thứ 2', 'Thứ 3', 'Thứ 4', 'Thứ 5', 'Thứ 6', 'Thứ 7', 'Chủ Nhật'];
    final List<Map<String, dynamic>> days = [];

    for (int dayIdx = 0; dayIdx < daysCount; dayIdx++) {
      final dayName = dayNames[dayIdx % 7];
      final dateStr = dayIdx == 0 ? 'Hôm nay' : (dayIdx == 1 ? 'Ngày mai' : 'Ngày ${dayIdx + 1}');

      bool isMealPrepDay = false;
      String cookType = 'Nấu tươi theo bữa';
      String notes = 'Nấu tươi nhanh gọn 15-20 phút';
      String? defrostAlert;

      if (prepMode == 'full_prep') {
        isMealPrepDay = true;
        cookType = 'Meal Prep cấp đông (Hâm nóng 3p)';
        notes = 'Hộp Meal Prep dinh dưỡng đã nấu sẵn. Tối hôm trước rã đông, hôm sau chỉ cần hâm nóng!';
        defrostAlert = '💡 Tự động nhắc rã đông lúc 20:00 tối trước ngày ăn';
      } else if (prepMode == 'fresh') {
        isMealPrepDay = false;
        cookType = 'Nấu tươi theo bữa';
        notes = 'Nấu tươi từng bữa bảo đảm độ tươi ngon và nhiệt độ lý tưởng.';
      } else if (prepMode == 'carb_cycling') {
        if (dayIdx == 0 || dayIdx == 3) {
          cookType = 'Ngày tập nặng (Chân/Lưng) - Tăng Carb';
          notes = 'Tăng cường 50% Carbs phức để tối đa hóa glycogen và phục hồi sợi cơ lớn.';
        } else if (dayIdx == 2 || dayIdx == 6) {
          cookType = 'Ngày nghỉ (Rest) - Hạ thấp Carb';
          notes = 'Hạ Carb xuống 20%, tăng Protein & Fat tốt để kích hoạt chuyển hóa mỡ.';
        } else {
          cookType = 'Ngày tập vừa (Ngực/Vai/Tay) - Carb vừa phải';
          notes = 'Cân bằng 35% Carbs, 30% Protein và 35% Fat ổn định năng lượng.';
        }
      } else {
        // Hybrid mode (kết hợp)
        if (dayIdx == 0) {
          cookType = 'Nấu tươi + Nấu mẻ Meal Prep cấp đông';
          notes = '🍳 Hôm nay nấu tươi theo bữa & có lịch nấu mẻ Meal Prep cấp đông cho các ngày tiếp theo.';
        } else if (dayIdx == 1) {
          isMealPrepDay = true;
          cookType = 'Hâm nóng Meal Prep đã nấu';
          notes = '💡 Hâm nóng hộp Meal Prep đã nấu từ Ngày 1 (3 phút). Tự động hẹn rã đông lúc 20:00.';
          defrostAlert = '💡 Tối nay rã đông hộp Meal Prep lúc 20:00';
        } else if (dayIdx == 2) {
          isMealPrepDay = true;
          cookType = 'Hâm nóng Meal Prep đã nấu';
          notes = '✅ Ngày bận rộn: Hâm nóng hộp Meal Prep chỉ 3 phút là có bữa ăn chuẩn Macros.';
        } else if (dayIdx == 3) {
          cookType = 'Nấu tươi theo bữa';
          notes = 'Nấu tươi bữa tối đổi vị thanh mát.';
        } else if (dayIdx == 4) {
          isMealPrepDay = true;
          cookType = 'Hâm nóng Meal Prep đã nấu';
          notes = 'Hâm nóng hộp đã nấu sẵn cho ngày làm việc cuối tuần.';
          defrostAlert = '💡 Tối nay rã đông hộp Meal Prep lúc 20:00';
        } else if (dayIdx == 5) {
          isMealPrepDay = true;
          cookType = 'Hâm nóng Meal Prep đã nấu';
          notes = 'Thưởng thức hộp Meal Prep tiện lợi ngày Thứ 6.';
        } else {
          cookType = 'Nấu tươi & Chuẩn bị tuần mới';
          notes = 'Nấu tươi thư thả cuối tuần và sơ chế nguyên liệu tuần kế tiếp.';
        }
      }

      List<Map<String, dynamic>> preferFreezable(List<Map<String, dynamic>> pool) {
        if (!isMealPrepDay) return pool;
        final freezable = pool
            .where((r) => isFreezableDishName(
                  (r['title'] ?? r['name'] ?? '').toString(),
                  ingredients: r['ingredients'] as List?,
                ))
            .toList();
        return freezable.isNotEmpty ? freezable : pool;
      }

      final dayBeefLunch = preferFreezable(beefLunch);
      final daySeafoodLunch = preferFreezable(seafoodLunch);
      final dayChickenLunch = preferFreezable(chickenLunch);
      final dayLunchPool = preferFreezable(lunchPool);

      final dayBeefDinner = preferFreezable(beefDinner);
      final daySeafoodDinner = preferFreezable(seafoodDinner);
      final dayChickenDinner = preferFreezable(chickenDinner);
      final dayDinnerPool = preferFreezable(dinnerPool);

      final dayVeggieSidePool = preferFreezable(veggieSidePool);

      // Luân phiên nguồn đạm và đa dạng hóa món ăn từng ngày
      final bRecipe = breakfastPool[dayIdx % breakfastPool.length];

      // Bữa trưa luân phiên: Bò -> Hải sản -> Gà -> Món giàu đạm khác
      Map<String, dynamic> lRecipe;
      final lunchCycle = dayIdx % 3;
      if (lunchCycle == 0 && dayBeefLunch.isNotEmpty) {
        lRecipe = dayBeefLunch[(dayIdx ~/ 3) % dayBeefLunch.length];
      } else if (lunchCycle == 1 && daySeafoodLunch.isNotEmpty) {
        lRecipe = daySeafoodLunch[(dayIdx ~/ 3) % daySeafoodLunch.length];
      } else if (dayChickenLunch.isNotEmpty) {
        lRecipe = dayChickenLunch[(dayIdx ~/ 3) % dayChickenLunch.length];
      } else {
        lRecipe = dayLunchPool[dayIdx % dayLunchPool.length];
      }

      // Bữa tối chọn nguồn đạm khác bữa trưa để bữa ăn phong phú
      Map<String, dynamic> dRecipe;
      final lunchProtein = getProteinSource(lRecipe);
      if (lunchProtein == 'beef' && dayChickenDinner.isNotEmpty) {
        dRecipe = dayChickenDinner[dayIdx % dayChickenDinner.length];
      } else if (lunchProtein == 'seafood' && dayChickenDinner.isNotEmpty) {
        dRecipe = dayChickenDinner[(dayIdx + 1) % dayChickenDinner.length];
      } else if (lunchProtein == 'chicken' && daySeafoodDinner.isNotEmpty) {
        dRecipe = daySeafoodDinner[dayIdx % daySeafoodDinner.length];
      } else if (dayBeefDinner.isNotEmpty) {
        dRecipe = dayBeefDinner[dayIdx % dayBeefDinner.length];
      } else {
        dRecipe = dayDinnerPool[(dayIdx + 1) % dayDinnerPool.length];
      }

      // Bữa phụ luân phiên các món nhẹ lành mạnh (Trứng luộc, Bắp ngọt, Khoai lang, Sữa chua, Hạt...)
      final sRecipe = snackPool[dayIdx % snackPool.length];

      int dayTargetKcal = targetCalories;
      if (prepMode == 'carb_cycling') {
        if (dayIdx == 0 || dayIdx == 3) {
          dayTargetKcal = (targetCalories * 1.08).round();
        } else if (dayIdx == 2 || dayIdx == 6) {
          dayTargetKcal = (targetCalories * 0.92).round();
        }
      }

      int? bTargetKcal;
      int? lTargetKcal;
      int? dTargetKcal;
      int? sTargetKcal;

      final bool hasAlreadyEatenToday = dayIdx == 0 && todayCompletedPlans.isNotEmpty;
      final Set<String> completedSlotsToday = hasAlreadyEatenToday
          ? todayCompletedPlans.map((p) => normalizeMealSlot(p.mealType)).toSet()
          : <String>{};
      final int remainingKcalForDay = hasAlreadyEatenToday
          ? (dayTargetKcal - alreadyEatenKcalTotal).clamp(0, dayTargetKcal)
          : dayTargetKcal;
      final bool needBreakfast = !completedSlotsToday.contains('breakfast');
      final bool needLunch = !completedSlotsToday.contains('lunch');
      final bool needDinner = !completedSlotsToday.contains('dinner');
      final bool needSnack = !completedSlotsToday.contains('snack');
      final bool canAddUncompletedToday = !hasAlreadyEatenToday || remainingKcalForDay > 0;

      if (sourceMode == 'hybrid' || sourceMode == 'market_only') {
        if (!hasAlreadyEatenToday) {
          // Phân bổ Calo theo tỷ lệ chuẩn Gymer:
          // Sáng 25% | Trưa 35% | Tối 30% | Phụ 10%
          bTargetKcal = (dayTargetKcal * 0.25).round();
          lTargetKcal = (dayTargetKcal * 0.35).round();
          dTargetKcal = (dayTargetKcal * 0.30).round();
          sTargetKcal = dayTargetKcal - bTargetKcal - lTargetKcal - dTargetKcal; // Khớp đúng 100% Calo mục tiêu
        } else if (remainingKcalForDay > 0) {
          final Map<String, double> slotWeights = {
            if (needBreakfast) 'breakfast': 0.25,
            if (needLunch) 'lunch': 0.35,
            if (needDinner) 'dinner': 0.30,
            if (needSnack) 'snack': 0.10,
          };
          final double totalWeight = slotWeights.values.fold(0.0, (a, b) => a + b);
          if (totalWeight > 0) {
            final entries = slotWeights.entries.toList();
            int allocated = 0;
            for (int i = 0; i < entries.length; i++) {
              final slot = entries[i].key;
              final int val = (i == entries.length - 1)
                  ? (remainingKcalForDay - allocated)
                  : (remainingKcalForDay * (entries[i].value / totalWeight)).round();
              allocated += val;
              if (slot == 'breakfast') bTargetKcal = val;
              if (slot == 'lunch') lTargetKcal = val;
              if (slot == 'dinner') dTargetKcal = val;
              if (slot == 'snack') sTargetKcal = val;
            }
          }
        }
      }

      final String lunchType = isMealPrepDay ? 'Bữa Trưa (Meal Prep)' : 'Bữa Trưa';
      final String dinnerType = isMealPrepDay ? 'Bữa Tối (Meal Prep)' : 'Bữa Tối';

      final List<Map<String, dynamic>> dayMealsList = [];

      void addCompletedForSlot(String slotKey) {
        if (!hasAlreadyEatenToday) return;
        for (final p in todayCompletedPlans) {
          if (normalizeMealSlot(p.mealType) == slotKey) {
            dayMealsList.add({
              'type': slotLabelForType(slotKey),
              'name': p.name,
              'kcal': p.kcal ?? 0,
              'protein': p.protein ?? 0,
              'carbs': p.carbs ?? 0,
              'fat': p.fat ?? 0,
              'ingredients': <Map<String, dynamic>>[],
              'dishRole': '✅ Đã ăn',
              'alreadyEaten': true,
              'isCompleted': true,
            });
          }
        }
      }

      // --- BỮA SÁNG ---
      addCompletedForSlot('breakfast');
      if (canAddUncompletedToday && needBreakfast) {
        if (dishesPerMeal == 3 && accompanimentPool.isNotEmpty) {
          final bMainKcal = bTargetKcal != null ? (bTargetKcal * 0.72).round() : null;
          final bSideKcal = bTargetKcal != null ? (bTargetKcal - bMainKcal!) : null;
          final bSide = _pickNonOverlappingSide(accompanimentPool, bRecipe, dayIdx);
          dayMealsList.add(_formatRecipeForMeal(bRecipe, 'Bữa Sáng', targetKcal: bMainKcal, dishRole: 'Món chính'));
          dayMealsList.add(_formatRecipeForMeal(bSide, 'Bữa Sáng', targetKcal: bSideKcal, dishRole: 'Món ăn kèm'));
        } else {
          dayMealsList.add(_formatRecipeForMeal(bRecipe, 'Bữa Sáng', targetKcal: bTargetKcal, dishRole: dishesPerMeal > 1 ? 'Món chính' : null));
        }
      }

      // --- BỮA TRƯA (1, 2 hoặc 3 món) ---
      addCompletedForSlot('lunch');
      if (canAddUncompletedToday && needLunch) {
        if (dishesPerMeal == 1 || dayVeggieSidePool.isEmpty) {
          dayMealsList.add(_formatRecipeForMeal(lRecipe, lunchType, targetKcal: lTargetKcal));
        } else if (dishesPerMeal == 2) {
          final mainKcal = lTargetKcal != null ? (lTargetKcal * 0.74).round() : null;
          final vegKcal = lTargetKcal != null ? (lTargetKcal - mainKcal!) : null;
          final lVeg = _pickNonOverlappingSide(dayVeggieSidePool, lRecipe, dayIdx * 2);
          dayMealsList.add(_formatRecipeForMeal(lRecipe, lunchType, targetKcal: mainKcal, dishRole: 'Món chính'));
          dayMealsList.add(_formatRecipeForMeal(lVeg, lunchType, targetKcal: vegKcal, dishRole: 'Món rau/canh'));
        } else {
          final mainKcal = lTargetKcal != null ? (lTargetKcal * 0.56).round() : null;
          final sideKcal = lTargetKcal != null ? (lTargetKcal * 0.26).round() : null;
          final vegKcal = lTargetKcal != null ? (lTargetKcal - mainKcal! - sideKcal!) : null;
          final lSide = _pickNonOverlappingSide(accompanimentPool, lRecipe, dayIdx * 2);
          final lVeg = _pickNonOverlappingSide(dayVeggieSidePool, lRecipe, dayIdx * 2);
          dayMealsList.add(_formatRecipeForMeal(lRecipe, lunchType, targetKcal: mainKcal, dishRole: 'Món chính'));
          dayMealsList.add(_formatRecipeForMeal(lSide, lunchType, targetKcal: sideKcal, dishRole: 'Món ăn kèm'));
          dayMealsList.add(_formatRecipeForMeal(lVeg, lunchType, targetKcal: vegKcal, dishRole: 'Món rau/canh'));
        }
      }

      // --- BỮA TỐI (1, 2 hoặc 3 món) ---
      addCompletedForSlot('dinner');
      if (canAddUncompletedToday && needDinner) {
        if (dishesPerMeal == 1 || dayVeggieSidePool.isEmpty) {
          dayMealsList.add(_formatRecipeForMeal(dRecipe, dinnerType, targetKcal: dTargetKcal));
        } else if (dishesPerMeal == 2) {
          final mainKcal = dTargetKcal != null ? (dTargetKcal * 0.74).round() : null;
          final vegKcal = dTargetKcal != null ? (dTargetKcal - mainKcal!) : null;
          final dVeg = _pickNonOverlappingSide(dayVeggieSidePool, dRecipe, dayIdx * 2 + 1);
          dayMealsList.add(_formatRecipeForMeal(dRecipe, dinnerType, targetKcal: mainKcal, dishRole: 'Món chính'));
          dayMealsList.add(_formatRecipeForMeal(dVeg, dinnerType, targetKcal: vegKcal, dishRole: 'Món rau/canh'));
        } else {
          final mainKcal = dTargetKcal != null ? (dTargetKcal * 0.56).round() : null;
          final sideKcal = dTargetKcal != null ? (dTargetKcal * 0.26).round() : null;
          final vegKcal = dTargetKcal != null ? (dTargetKcal - mainKcal! - sideKcal!) : null;
          final dSide = _pickNonOverlappingSide(accompanimentPool, dRecipe, dayIdx * 2 + 1);
          final dVeg = _pickNonOverlappingSide(dayVeggieSidePool, dRecipe, dayIdx * 2 + 1);
          dayMealsList.add(_formatRecipeForMeal(dRecipe, dinnerType, targetKcal: mainKcal, dishRole: 'Món chính'));
          dayMealsList.add(_formatRecipeForMeal(dSide, dinnerType, targetKcal: sideKcal, dishRole: 'Món ăn kèm'));
          dayMealsList.add(_formatRecipeForMeal(dVeg, dinnerType, targetKcal: vegKcal, dishRole: 'Món rau/canh'));
        }
      }

      // --- BỮA PHỤ ---
      addCompletedForSlot('snack');
      if (canAddUncompletedToday && needSnack) {
        dayMealsList.add(_formatRecipeForMeal(sRecipe, 'Bữa Phụ', targetKcal: sTargetKcal, dishRole: dishesPerMeal > 1 ? 'Bữa phụ' : null));
      }

      days.add({
        'dayName': dayName,
        'date': dateStr,
        'isMealPrep': isMealPrepDay,
        'cookType': cookType,
        'notes': notes,
        if (defrostAlert != null) 'defrostAlert': defrostAlert,
        'meals': dayMealsList,
      });
    }

    // 9. Tính tổng và trung bình Macros
    // 9.2. Tận dụng ngay các hộp Meal Prep cấp đông sẵn có trong Ngăn đông (từ Ngày 1) khi dùng Tủ lạnh
    if (sourceMode != 'market_only' && fridgeItems.isNotEmpty) {
      final availableBoxes = fridgeItems
          .where((f) =>
              (f['isMealPrepBox'] == true || (f['name']?.toString() ?? '').startsWith('Hộp ')) &&
              ((f['quantity'] as num?)?.toInt() ?? 1) > 0)
          .map((f) => {
                'name': (f['name'] ?? 'Hộp Meal Prep').toString(),
                'remaining': (f['quantity'] as num?)?.toInt() ?? 1,
                'kcal': (f['kcalPer100g'] as num?)?.toInt() ?? 220,
                'protein': (f['protein'] as num?)?.toInt() ?? 24,
                'carbs': (f['carbs'] as num?)?.toInt() ?? 18,
                'fat': (f['fat'] as num?)?.toInt() ?? 6,
                'grams': (f['gramsPerPortion'] as num?)?.toInt() ?? 180,
              })
          .toList();

      if (availableBoxes.isNotEmpty) {
        int boxCursor = 0;
        for (int dIdx = 0; dIdx < days.length; dIdx++) {
          final dMeals = days[dIdx]['meals'] as List? ?? [];
          for (int mIdx = 0; mIdx < dMeals.length; mIdx++) {
            while (boxCursor < availableBoxes.length && (availableBoxes[boxCursor]['remaining'] as int) <= 0) {
              boxCursor++;
            }
            if (boxCursor >= availableBoxes.length) break;

            final meal = dMeals[mIdx];
            if (meal is! Map || meal['alreadyEaten'] == true) continue;
            final mealType = (meal['mealType'] ?? '').toString();
            if (mealType != 'Bữa trưa' && mealType != 'Bữa tối') continue;

            final box = availableBoxes[boxCursor];
            box['remaining'] = (box['remaining'] as int) - 1;
            final boxName = box['name'].toString();
            final grams = box['grams'] as int;

            dMeals[mIdx] = {
              ...meal,
              'title': '$boxName (${grams}g • Hâm nóng từ Ngăn đông)',
              'kcal': box['kcal'],
              'protein': box['protein'],
              'carbs': box['carbs'],
              'fat': box['fat'],
              'isMealPrep': true,
              'isFreezable': true,
              'fromExistingBox': true,
              'dishRole': '🍱 Hộp Meal Prep sẵn có',
              'ingredients': [
                {'name': boxName, 'amount': grams, 'unit': 'g'},
              ],
            };
          }
          if (boxCursor >= availableBoxes.length) break;
        }
      }
    }

    int totalKcalSum = 0;
    int totalProSum = 0;
    int totalCarbsSum = 0;
    int totalFatSum = 0;

    final Map<String, Map<String, dynamic>> ingredientNeeds = {};
    for (final day in days) {
      for (final meal in day['meals'] as List) {
        totalKcalSum += (meal['kcal'] as num).toInt();
        totalProSum += (meal['protein'] as num).toInt();
        totalCarbsSum += (meal['carbs'] as num).toInt();
        totalFatSum += (meal['fat'] as num).toInt();

        if (meal['alreadyEaten'] == true || meal['fromExistingBox'] == true) continue;
        final ings = meal['ingredients'] as List? ?? [];
        for (final ing in ings) {
          final rawName = ing['name'].toString().trim();
          final rawIngredient = IngredientNormalizer.toRawGroceryIngredient(rawName);
          final name = IngredientNormalizer.canonicalizeName(rawIngredient);
          if (name.isEmpty || IngredientNormalizer.isFinishedDishName(name)) continue;
          final unit = (ing['unit'] ?? 'g').toString().trim();
          final amount = (ing['amount'] as num).toDouble();
          if (amount <= 0) continue;
          final key = '${name.toLowerCase()}__${unit.toLowerCase()}';
          if (ingredientNeeds.containsKey(key)) {
            ingredientNeeds[key]!['amount'] = (ingredientNeeds[key]!['amount'] as double) + amount;
          } else {
            ingredientNeeds[key] = {'name': name, 'unit': unit, 'amount': amount};
          }
        }
      }
    }

    // 9.5. Tổng hợp lịch nấu mẻ Meal Prep cấp đông ngay trong Ngày 1 (nếu có ngày Meal Prep)
    final batchPrepTask = _buildBatchPrepTask(days);
    if (batchPrepTask != null && days.isNotEmpty) {
      days[0]['batchPrepTask'] = batchPrepTask;
    }

    final avgDailyKcal = (totalKcalSum / days.length).round();
    final avgDailyPro = (totalProSum / days.length).round();
    final avgDailyCarbs = (totalCarbsSum / days.length).round();
    final avgDailyFat = (totalFatSum / days.length).round();

    // 10. Kiểm tra ngưỡng Calo
    final diffKcal = avgDailyKcal - targetCalories;
    final bool hasThresholdWarning = (sourceMode == 'fridge_only') && (diffKcal.abs() > 250);
    String thresholdWarningText = '';
    if (hasThresholdWarning) {
      if (diffKcal > 0) {
        thresholdWarningText = '⚠️ CẢNH BÁO NGƯỠNG: Thực phẩm tủ lạnh ($avgDailyKcal kcal/ngày) cao hơn $diffKcal kcal so với mục tiêu ($targetCalories kcal).';
      } else {
        thresholdWarningText = '⚠️ CẢNH BÁO NGƯỠNG: Thực phẩm có sẵn trong tủ lạnh chỉ đáp ứng $avgDailyKcal kcal/ngày (thiếu ${diffKcal.abs()} kcal so với mục tiêu $targetCalories kcal). Hãy chọn "Tối ưu tủ lạnh và mua nguyên liệu" để được lên danh sách đi chợ bù đắp đủ calo!';
      }
    }

    // 11. Tính toán danh sách mua sắm
    final List<Map<String, dynamic>> shoppingList = [];
    if (sourceMode != 'fridge_only') {
      ingredientNeeds.forEach((_, entry) {
        final name = entry['name'].toString();
        final unit = entry['unit'].toString();
        final neededVal = (entry['amount'] as double).ceil();
        if (neededVal <= 0 || IngredientNormalizer.isFinishedDishName(name)) return;
        int inFridgeVal = 0;
        final isGramUnit = unit.toLowerCase() == 'g' || unit.toLowerCase() == 'gram';
        if (sourceMode == 'hybrid' && isGramUnit) {
          for (final f in fridgeItems) {
            final fName = f['name']?.toString().toLowerCase() ?? '';
            if (fName.contains(name.toLowerCase()) || name.toLowerCase().contains(fName)) {
              inFridgeVal += ((f['weight'] as num?)?.toInt() ?? 0);
            }
          }
        }

        final int toBuyVal = sourceMode == 'market_only' ? neededVal : (neededVal > inFridgeVal ? (neededVal - inFridgeVal) : 0);
        final details = IngredientNormalizer.getIngredientDetails(name);

        shoppingList.add({
          'name': name,
          'needed': neededVal,
          'inFridge': inFridgeVal,
          'toBuy': toBuyVal,
          'unit': unit,
          'icon': details['icon'] ?? '🥗',
          'isShortfall': toBuyVal > 0,
        });
      });

      shoppingList.sort((a, b) {
        if (a['isShortfall'] == true && b['isShortfall'] != true) return -1;
        if (a['isShortfall'] != true && b['isShortfall'] == true) return 1;
        return (b['toBuy'] as num).compareTo(a['toBuy'] as num);
      });
    }

    String planModeTitle = 'Kết hợp Meal Prep & Nấu tươi';
    if (prepMode == 'full_prep') {
      planModeTitle = 'Meal Prep toàn bộ (Cấp đông)';
    } else if (prepMode == 'fresh') {
      planModeTitle = 'Nấu tươi mỗi ngày';
    } else if (prepMode == 'carb_cycling') {
      planModeTitle = 'Carb Cycling chu kỳ tập luyện';
    }

    final String dishModeLabel = dishesPerMeal == 1
        ? '1 món/bữa (Gọn nhẹ)'
        : (dishesPerMeal == 2 ? '2 món/bữa chính (Chính + Rau/Canh)' : '3 món/bữa chính (Đầy đủ mâm cơm)');

    String planTypeName = 'Kế hoạch Thực Đơn';
    String introText = '';
    if (sourceMode == 'hybrid') {
      planTypeName = 'Tối ưu Tủ Lạnh & Mua Bù Đắp';
      introText = '🤖 **NutriGym AI đã lập Kế Hoạch Kết Hợp Tủ Lạnh & Đi Chợ ($daysCount ngày)!**\n\n'
          'Mục tiêu: **$goal** • Chế độ: **$planModeTitle** • **$dishModeLabel**\n'
          'Macros TB: **${avgDailyKcal} kcal / ${avgDailyPro}g Protein / ${avgDailyCarbs}g Carbs / ${avgDailyFat}g Fat** (Đã đạt đủ 100% Calo mục tiêu).\n\n'
          'Thực đơn ưu tiên dùng đồ có sẵn trong tủ lạnh và bổ sung nguyên liệu mua bù đắp từ chợ để đảm bảo chuẩn năng lượng thể hình.\n'
          '${safeguards.isNotEmpty ? '\n' + safeguards.join('\n') + '\n\n' : ''}'
          'Bạn có thể bấm **Chỉnh sửa thực đơn** để đổi hoặc thêm món vào từng bữa bất kỳ lúc nào.';
    } else if (sourceMode == 'market_only') {
      planTypeName = 'Đi Chợ Mua Mới Toàn Bộ';
      introText = '🤖 **NutriGym AI đã lập Kế Hoạch Thực Đơn Đi Chợ Toàn Bộ ($daysCount ngày)!**\n\n'
          'Mục tiêu: **$goal** • Chế độ: **$planModeTitle** • **$dishModeLabel**\n'
          'Macros TB: **${avgDailyKcal} kcal / ${avgDailyPro}g Protein / ${avgDailyCarbs}g Carbs / ${avgDailyFat}g Fat** (Đã đạt đủ 100% Calo mục tiêu).\n\n'
          'Thực đơn sử dụng kho công thức phong phú chuẩn Gymer, toàn bộ nguyên liệu được lên danh sách đi chợ mới.\n'
          '${safeguards.isNotEmpty ? '\n' + safeguards.join('\n') + '\n\n' : ''}'
          'Bạn có thể bấm **Chỉnh sửa thực đơn** để đổi hoặc thêm món vào từng bữa bất kỳ lúc nào.';
    } else {
      planTypeName = 'Tối ưu từ Tủ Lạnh có sẵn';
      introText = '🤖 **NutriGym AI đã lập xong Thực Đơn Tối Ưu từ Tủ Lạnh ($daysCount ngày)!**\n\n'
          'Thực đơn tận dụng thực phẩm sẵn có trong tủ lạnh cho mục tiêu **$goal** (${targetCalories} kcal, ${targetProtein}g đạm/ngày) với chế độ **$planModeTitle** • **$dishModeLabel**.\n'
          '${safeguards.isNotEmpty ? '\n' + safeguards.join('\n') + '\n\n' : ''}'
          'Bạn có thể bấm **Chỉnh sửa thực đơn** để đổi hoặc thêm món vào từng bữa!';
    }

    final mealPlanData = {
      'sourceMode': sourceMode,
      'planType': sourceMode,
      'planTypeName': planTypeName,
      'targetGoal': goal,
      'targetCalories': targetCalories,
      'targetProtein': targetProtein,
      'daysCount': daysCount,
      'prepMode': prepMode,
      'dishesPerMeal': dishesPerMeal,
      'avgDailyKcal': avgDailyKcal,
      'avgDailyPro': avgDailyPro,
      'avgDailyCarbs': avgDailyCarbs,
      'avgDailyFat': avgDailyFat,
      'hasThresholdWarning': hasThresholdWarning,
      'thresholdWarning': thresholdWarningText,
      'medicalHistory': activeMedical,
      'allergies': activeAllergies,
      'safeguards': safeguards,
      'allergiesNote': activeAllergies.isNotEmpty ? activeAllergies.join(', ') : 'Không có',
      'medicalNote': activeMedical.isNotEmpty ? activeMedical.join(', ') : 'Bình thường',
      'days': days,
      'shoppingList': shoppingList,
      'batchPrepTask': ?batchPrepTask,
      'isConfirmedAndSaved': false,
      'isCarbCycling': prepMode == 'carb_cycling',
    };

    return ChatMessage.botMealPlan(
      text: introText,
      mealPlanData: mealPlanData,
    );
  }

  // ---------------------------------------------------------------------------
  // Bộ kiểm tra an toàn dinh dưỡng & Danh mục công thức lành mạnh
  // ---------------------------------------------------------------------------

  static bool _isRecipeSafeForUser({
    required Map<String, dynamic> recipe,
    required List<String> activeAllergies,
    required List<String> activeMedical,
  }) {
    return DietarySafetyService.checkTextSafety(
      title: (recipe['title'] ?? recipe['name'] ?? '').toString(),
      ingredients: recipe['ingredients'] is List ? (recipe['ingredients'] as List) : null,
      description: recipe['description']?.toString(),
      activeAllergies: activeAllergies,
      activeMedical: activeMedical,
    ).isSafe;
  }

  static List<Map<String, dynamic>> getSafeCuratedRecipes({
    required List<String> activeAllergies,
    required List<String> activeMedical,
  }) {
    final allCurated = [
      {
        'title': 'Yến mạch ngâm sữa chua Hy Lạp & Chuối tiêu',
        'type': 'Bữa Sáng',
        'kcal': 380,
        'protein': 22,
        'carbs': 55,
        'fat': 6,
        'ingredients': [
          {'name': 'Yến mạch cán dẹt', 'amount': 60, 'unit': 'g'},
          {'name': 'Sữa chua không đường', 'amount': 100, 'unit': 'g'},
          {'name': 'Chuối tiêu chín', 'amount': 100, 'unit': 'g'},
        ],
      },
      {
        'title': 'Bánh mì đen nguyên cám nướng trứng ốp & Bơ',
        'type': 'Bữa Sáng',
        'kcal': 410,
        'protein': 20,
        'carbs': 42,
        'fat': 16,
        'ingredients': [
          {'name': 'Bánh mì đen nguyên cám', 'amount': 60, 'unit': 'g'},
          {'name': 'Trứng gà tươi', 'amount': 100, 'unit': 'g'},
        ],
      },
      {
        'title': 'Cháo yến mạch thịt ức gà băm rau củ',
        'type': 'Bữa Sáng',
        'kcal': 390,
        'protein': 34,
        'carbs': 46,
        'fat': 7,
        'ingredients': [
          {'name': 'Yến mạch cán dẹt', 'amount': 50, 'unit': 'g'},
          {'name': 'Ức gà phi lê tươi', 'amount': 150, 'unit': 'g'},
          {'name': 'Cà rốt tươi', 'amount': 50, 'unit': 'g'},
        ],
      },
      {
        'title': 'Sinh tố chuối yến mạch đạm đậu nành hạt chia',
        'type': 'Bữa Sáng',
        'kcal': 360,
        'protein': 26,
        'carbs': 52,
        'fat': 5,
        'ingredients': [
          {'name': 'Yến mạch cán dẹt', 'amount': 50, 'unit': 'g'},
          {'name': 'Chuối tiêu chín', 'amount': 100, 'unit': 'g'},
          {'name': 'Hạt chia hữu cơ', 'amount': 15, 'unit': 'g'},
        ],
      },
      {
        'title': 'Bánh mì đen kẹp trứng ốp la & Dưa leo cà chua',
        'type': 'Bữa Sáng',
        'kcal': 400,
        'protein': 22,
        'carbs': 44,
        'fat': 14,
        'ingredients': [
          {'name': 'Bánh mì đen nguyên cám', 'amount': 60, 'unit': 'g'},
          {'name': 'Trứng gà tươi', 'amount': 100, 'unit': 'g'},
          {'name': 'Dưa leo tươi', 'amount': 60, 'unit': 'g'},
        ],
      },
      {
        'title': 'Trứng cuộn ức gà xé & Bánh mì đen',
        'type': 'Bữa Sáng',
        'kcal': 410,
        'protein': 34,
        'carbs': 38,
        'fat': 12,
        'ingredients': [
          {'name': 'Trứng gà tươi', 'amount': 100, 'unit': 'g'},
          {'name': 'Ức gà phi lê tươi', 'amount': 100, 'unit': 'g'},
          {'name': 'Bánh mì đen nguyên cám', 'amount': 50, 'unit': 'g'},
        ],
      },
      {
        'title': 'Ức gà áp chảo sốt mè rang & Cơm gạo lứt',
        'type': 'Bữa Trưa',
        'kcal': 560,
        'protein': 48,
        'carbs': 52,
        'fat': 9,
        'ingredients': [
          {'name': 'Ức gà phi lê tươi', 'amount': 250, 'unit': 'g'},
          {'name': 'Cơm gạo lứt', 'amount': 150, 'unit': 'g'},
          {'name': 'Bông cải xanh', 'amount': 100, 'unit': 'g'},
        ],
      },
      {
        'title': 'Thịt thăn bò áp chảo măng tây & Khoai lang luộc',
        'type': 'Bữa Trưa',
        'kcal': 520,
        'protein': 44,
        'carbs': 48,
        'fat': 11,
        'ingredients': [
          {'name': 'Thịt thăn bò nạc', 'amount': 200, 'unit': 'g'},
          {'name': 'Măng tây tươi', 'amount': 100, 'unit': 'g'},
          {'name': 'Khoai lang luộc', 'amount': 150, 'unit': 'g'},
        ],
      },
      {
        'title': 'Phi lê cá hồi áp chảo sốt chanh bơ & Bông cải',
        'type': 'Bữa Trưa',
        'kcal': 540,
        'protein': 40,
        'carbs': 20,
        'fat': 24,
        'ingredients': [
          {'name': 'Phi lê cá hồi tươi', 'amount': 200, 'unit': 'g'},
          {'name': 'Bông cải xanh', 'amount': 150, 'unit': 'g'},
        ],
      },
      {
        'title': 'Tôm sú tươi xào nấm đùi gà & Cơm gạo lứt',
        'type': 'Bữa Trưa',
        'kcal': 490,
        'protein': 42,
        'carbs': 50,
        'fat': 7,
        'ingredients': [
          {'name': 'Tôm sú tươi bóc vỏ', 'amount': 200, 'unit': 'g'},
          {'name': 'Nấm đùi gà', 'amount': 100, 'unit': 'g'},
          {'name': 'Cơm gạo lứt', 'amount': 150, 'unit': 'g'},
        ],
      },
      {
        'title': 'Thịt thăn bò xào ớt chuông nấm đông cô & Cơm gạo lứt',
        'type': 'Bữa Trưa',
        'kcal': 540,
        'protein': 45,
        'carbs': 50,
        'fat': 12,
        'ingredients': [
          {'name': 'Thịt thăn bò nạc', 'amount': 200, 'unit': 'g'},
          {'name': 'Ớt chuông tươi', 'amount': 100, 'unit': 'g'},
          {'name': 'Cơm gạo lứt', 'amount': 150, 'unit': 'g'},
        ],
      },
      {
        'title': 'Ức gà nướng thảo mộc mật ong & Cơm gạo lứt',
        'type': 'Bữa Trưa',
        'kcal': 530,
        'protein': 46,
        'carbs': 52,
        'fat': 8,
        'ingredients': [
          {'name': 'Ức gà phi lê tươi', 'amount': 220, 'unit': 'g'},
          {'name': 'Cơm gạo lứt', 'amount': 150, 'unit': 'g'},
          {'name': 'Bông cải xanh', 'amount': 100, 'unit': 'g'},
        ],
      },
      {
        'title': 'Thịt bò hầm tiêu đen & Khoai lang nướng',
        'type': 'Bữa Trưa',
        'kcal': 550,
        'protein': 44,
        'carbs': 50,
        'fat': 14,
        'ingredients': [
          {'name': 'Thịt thăn bò nạc', 'amount': 210, 'unit': 'g'},
          {'name': 'Khoai lang tươi', 'amount': 160, 'unit': 'g'},
          {'name': 'Cà rốt tươi', 'amount': 70, 'unit': 'g'},
        ],
      },
      {
        'title': 'Ức gà viên nướng sốt cà chua & Mì Ý nguyên cám',
        'type': 'Bữa Trưa',
        'kcal': 540,
        'protein': 45,
        'carbs': 54,
        'fat': 10,
        'ingredients': [
          {'name': 'Ức gà phi lê tươi', 'amount': 220, 'unit': 'g'},
          {'name': 'Mì Ý nguyên cám Spaghetti', 'amount': 130, 'unit': 'g'},
          {'name': 'Cà chua tươi', 'amount': 90, 'unit': 'g'},
        ],
      },
      {
        'title': 'Cá hồi nướng sốt cam mật ong & Cơm gạo lứt',
        'type': 'Bữa Tối',
        'kcal': 535,
        'protein': 39,
        'carbs': 42,
        'fat': 20,
        'ingredients': [
          {'name': 'Phi lê cá hồi tươi', 'amount': 190, 'unit': 'g'},
          {'name': 'Cơm gạo lứt', 'amount': 130, 'unit': 'g'},
          {'name': 'Bông cải xanh', 'amount': 100, 'unit': 'g'},
        ],
      },
      {
        'title': 'Thịt thăn heo kho tiêu & Cơm gạo lứt',
        'type': 'Bữa Tối',
        'kcal': 515,
        'protein': 41,
        'carbs': 48,
        'fat': 12,
        'ingredients': [
          {'name': 'Thịt thăn heo nạc', 'amount': 200, 'unit': 'g'},
          {'name': 'Cơm gạo lứt', 'amount': 140, 'unit': 'g'},
          {'name': 'Đậu cô ve', 'amount': 90, 'unit': 'g'},
        ],
      },
      {
        'title': 'Đậu hũ non áp chảo nấm đông cô & Cơm gạo lứt',
        'type': 'Bữa Trưa',
        'kcal': 460,
        'protein': 32,
        'carbs': 54,
        'fat': 12,
        'ingredients': [
          {'name': 'Đậu hũ trắng tươi', 'amount': 200, 'unit': 'g'},
          {'name': 'Nấm hương tươi', 'amount': 100, 'unit': 'g'},
          {'name': 'Cơm gạo lứt', 'amount': 150, 'unit': 'g'},
        ],
      },
      {
        'title': 'Ức gà cuộn măng tây hấp & Khoai lang luộc',
        'type': 'Bữa Tối',
        'kcal': 510,
        'protein': 46,
        'carbs': 45,
        'fat': 8,
        'ingredients': [
          {'name': 'Ức gà phi lê tươi', 'amount': 250, 'unit': 'g'},
          {'name': 'Măng tây tươi', 'amount': 100, 'unit': 'g'},
          {'name': 'Khoai lang luộc', 'amount': 150, 'unit': 'g'},
        ],
      },
      {
        'title': 'Salad ức gà xé sốt mè rang & Cà chua bi dưa leo',
        'type': 'Bữa Tối',
        'kcal': 420,
        'protein': 42,
        'carbs': 20,
        'fat': 10,
        'ingredients': [
          {'name': 'Ức gà phi lê tươi', 'amount': 200, 'unit': 'g'},
          {'name': 'Dưa leo tươi', 'amount': 100, 'unit': 'g'},
          {'name': 'Cà chua bi', 'amount': 100, 'unit': 'g'},
        ],
      },
      {
        'title': 'Thịt thăn bò áp chảo sốt tiêu đen & Bông cải xanh',
        'type': 'Bữa Tối',
        'kcal': 490,
        'protein': 44,
        'carbs': 22,
        'fat': 14,
        'ingredients': [
          {'name': 'Thịt thăn bò nạc', 'amount': 200, 'unit': 'g'},
          {'name': 'Bông cải xanh', 'amount': 150, 'unit': 'g'},
        ],
      },
      {
        'title': 'Phi lê cá hồi áp chảo sốt bơ chanh & Măng tây',
        'type': 'Bữa Tối',
        'kcal': 510,
        'protein': 40,
        'carbs': 18,
        'fat': 22,
        'ingredients': [
          {'name': 'Phi lê cá hồi tươi', 'amount': 200, 'unit': 'g'},
          {'name': 'Măng tây tươi', 'amount': 120, 'unit': 'g'},
        ],
      },
      {
        'title': 'Canh ức gà hầm củ quả nấm hương thanh đạm',
        'type': 'Bữa Tối',
        'kcal': 450,
        'protein': 38,
        'carbs': 35,
        'fat': 8,
        'ingredients': [
          {'name': 'Ức gà phi lê tươi', 'amount': 200, 'unit': 'g'},
          {'name': 'Cà rốt tươi', 'amount': 80, 'unit': 'g'},
          {'name': 'Bắp ngọt tươi', 'amount': 80, 'unit': 'g'},
        ],
      },
      {
        'title': '2 quả trứng gà luộc lòng đào',
        'type': 'Bữa Phụ',
        'kcal': 150,
        'protein': 14,
        'carbs': 2,
        'fat': 10,
        'ingredients': [
          {'name': 'Trứng gà tươi', 'amount': 100, 'unit': 'g'},
        ],
      },
      {
        'title': 'Khoai lang luộc & 1 quả trứng gà',
        'type': 'Bữa Phụ',
        'kcal': 230,
        'protein': 12,
        'carbs': 36,
        'fat': 6,
        'ingredients': [
          {'name': 'Khoai lang luộc', 'amount': 120, 'unit': 'g'},
          {'name': 'Trứng gà tươi', 'amount': 55, 'unit': 'g'},
        ],
      },
      {
        'title': 'Bắp ngọt tách hạt hấp & Sữa chua Hy Lạp',
        'type': 'Bữa Phụ',
        'kcal': 220,
        'protein': 13,
        'carbs': 34,
        'fat': 4,
        'ingredients': [
          {'name': 'Bắp ngọt tươi', 'amount': 100, 'unit': 'g'},
          {'name': 'Sữa chua không đường', 'amount': 100, 'unit': 'g'},
        ],
      },
      {
        'title': 'Hạt hạnh nhân rang mộc & Sữa chua không đường',
        'type': 'Bữa Phụ',
        'kcal': 220,
        'protein': 12,
        'carbs': 14,
        'fat': 12,
        'ingredients': [
          {'name': 'Hạt hạnh nhân rang', 'amount': 30, 'unit': 'g'},
          {'name': 'Sữa chua không đường', 'amount': 100, 'unit': 'g'},
        ],
      },
      {
        'title': 'Sữa chua Hy Lạp & Chuối tiêu chín',
        'type': 'Bữa Phụ',
        'kcal': 180,
        'protein': 15,
        'carbs': 25,
        'fat': 2,
        'ingredients': [
          {'name': 'Sữa chua không đường', 'amount': 100, 'unit': 'g'},
          {'name': 'Chuối tiêu chín', 'amount': 100, 'unit': 'g'},
        ],
      },
      {
        'title': 'Sinh tố chuối bơ yến mạch hạt chia',
        'type': 'Bữa Phụ',
        'kcal': 240,
        'protein': 10,
        'carbs': 32,
        'fat': 8,
        'ingredients': [
          {'name': 'Chuối tiêu chín', 'amount': 100, 'unit': 'g'},
          {'name': 'Hạt chia hữu cơ', 'amount': 15, 'unit': 'g'},
        ],
      },
    ];

    final filtered = allCurated.where((r) {
      return _isRecipeSafeForUser(
        recipe: r,
        activeAllergies: activeAllergies,
        activeMedical: activeMedical,
      );
    }).toList();

    return filtered.isNotEmpty ? filtered : allCurated;
  }

  static bool _isRecipeIntent(String text) {
    final keywords = [
      'nấu món gì',
      'gợi ý món',
      'công thức',
      'món ngon',
      'ăn gì',
      'chế biến',
      'cách làm',
      'món ăn',
      'nấu gì',
      'làm món gì'
    ];
    return keywords.any((k) => text.contains(k));
  }

  static Future<ChatMessage> _handleRecipeSuggestion(
    String rawText,
    String lower,
    List<Map<String, dynamic>>? availableIngredients,
  ) async {
    List<String> queryIngredients = [];

    // Kiểm tra xem người dùng có nhắc đến nguyên liệu cụ thể trong câu không
    final parsed = VoiceIngredientParser.parseSpokenText(
      rawText,
      availableIngredients: availableIngredients,
    );
    if (parsed.isNotEmpty) {
      queryIngredients = parsed.map((p) => p.name).toList();
    }

    // Nếu không chỉ định nguyên liệu cụ thể, lấy từ danh sách nguyên liệu đã chọn
    if (queryIngredients.isEmpty && availableIngredients != null && availableIngredients.isNotEmpty) {
      queryIngredients = availableIngredients.map((i) => i['name']?.toString() ?? '').where((n) => n.isNotEmpty).toList();
    }

    try {
      var recipes = await ApiService.suggestRecipes(queryIngredients);

      if (recipes.isEmpty) {
        // Fallback: Đồng bộ trực tiếp từ kho Database Recipes
        try {
          final allDb = await ApiService.getRecipes();
          if (allDb.isNotEmpty) {
            if (queryIngredients.isNotEmpty) {
              final queryLower = queryIngredients.map((q) => q.toLowerCase()).toList();
              final matched = allDb.where((r) {
                final t = (r['title'] ?? '').toString().toLowerCase();
                final d = (r['description'] ?? '').toString().toLowerCase();
                final ingList = (r['ingredients'] as List?)?.map((i) => i.toString().toLowerCase()).join(' ') ?? '';
                return queryLower.any((q) => t.contains(q) || d.contains(q) || ingList.contains(q));
              }).toList();
              if (matched.isNotEmpty) {
                recipes = matched;
              }
            }
            if (recipes.isEmpty) {
              recipes = allDb;
            }
          }
        } catch (_) {}
      }

      if (recipes.isEmpty) {
        return ChatMessage.botText(
          'Tôi chưa tìm thấy món ăn phù hợp với danh sách nguyên liệu hiện có. '
          'Bạn thử thêm các nguyên liệu phổ biến như **ức gà, trứng, thịt bò, súp lơ xanh** vào tab Nguyên liệu nhé!'
        );
      }

      final intro = queryIngredients.isNotEmpty
          ? 'Dựa trên nguyên liệu (${queryIngredients.take(4).join(', ')}...), đây là các món ăn giàu dinh dưỡng nhất từ Database gợi ý cho bạn:'
          : 'Dưới đây là các công thức món ăn thể hình chuẩn Macros từ Database gợi ý cho bạn:';

      return ChatMessage.botRecipes(
        text: intro,
        recipes: recipes.take(4).toList(),
      );
    } catch (e) {
      return ChatMessage.botText('Có lỗi khi tìm kiếm công thức gợi ý: $e');
    }
  }

  static bool _isIngredientAddIntent(String text, List<VoiceIngredientResult> ingredients) {
    if (ingredients.isEmpty) return false;

    // Các cụm từ chỉ hành động thêm/khai báo nguyên liệu
    final actionKeywords = [
      'thêm',
      'mua',
      'vừa mua',
      'mới mua',
      'tôi có',
      'mình có',
      'có sẵn',
      'chọn',
      'lấy',
      'nhập',
      'bổ sung',
      'cho vào',
      'cho tôi',
    ];

    if (actionKeywords.any((k) => text.contains(k))) return true;

    // Hoặc câu chứa số lượng đơn vị đo lường/đếm cụ thể (VD: "200g ức gà và 3 quả trứng")
    final hasUnitQuantity = RegExp(
      r'\b\d+(?:[\.,]\d+)?\s*(g|gam|gram|kg|kí|ký|lạng|cân|quả|trái|củ|bắp|hộp|bịch)\b',
      caseSensitive: false,
    ).hasMatch(text);

    final hasWordQuantity = RegExp(
      r'(?:nửa|một|hai|ba|bốn|năm|sáu|bảy|tám|chín|mười|chục|trăm)\s+(?:gam|gram|kg|kí|ký|lạng|cân|quả|trái|củ|bắp|hộp|bịch)',
      caseSensitive: false,
    ).hasMatch(text);

    return hasUnitQuantity || hasWordQuantity;
  }

  static ChatMessage _handleIngredientAdd(List<VoiceIngredientResult> ingredients) {
    int totalKcal = ingredients.fold(0, (sum, i) => sum + i.totalCalories);
    double totalP = ingredients.fold(0.0, (sum, i) => sum + i.totalProtein);

    final summary = 'Tôi đã nhận diện được **${ingredients.length} nguyên liệu** từ yêu cầu của bạn:\n'
        '• Năng lượng: **$totalKcal kcal**\n'
        '• Protein: **${totalP.round()}g đạm**\n\n'
        'Nhấn nút bên dưới để thêm trực tiếp vào tab Nguyên liệu:';

    return ChatMessage.botIngredients(
      text: summary,
      ingredients: ingredients,
    );
  }

  // ---------------------------------------------------------------------------
  // Cơ sở tri thức dinh dưỡng thể hình (Gym Nutrition Knowledge Base)
  // ---------------------------------------------------------------------------

  static String? _matchNutritionAdvice(String text) {
    // 1. Nhu cầu Protein
    if (text.contains('bao nhiêu protein') ||
        text.contains('bao nhiêu đạm') ||
        text.contains('lượng protein') ||
        text.contains('nạp đạm')) {
      return '💪 **Khuyến nghị Protein cho Gymer:**\n\n'
          '• **Tăng cơ (Bulking / Lean Body):** 1.8 – 2.2g protein / kg trọng lượng cơ thể mỗi ngày.\n'
          '  *(Ví dụ: Bạn nặng 70kg thì cần khoảng 130g – 150g protein/ngày)*\n'
          '• **Giảm mỡ giữ cơ (Cutting):** 2.0 – 2.4g protein / kg để chống dị hóa cơ bắp.\n'
          '• **Người tập duy trì sức khỏe:** 1.2 – 1.6g protein / kg.\n\n'
          '💡 *Mẹo:* Hãy chia đều lượng protein thành 4-5 bữa trong ngày (mỗi bữa 25-40g) để cơ thể hấp thu tối đa quá trình tổng hợp protein cơ bắp (MPS).';
    }

    // 2. Bữa ăn trước tập (Pre-workout)
    if (text.contains('trước tập') || text.contains('pre-workout') || text.contains('ăn trước khi tập')) {
      return '⚡ **Bữa ăn lý tưởng trước buổi tập gym:**\n\n'
          '• **Thời điểm:** Ăn trước khi tập từ 1 đến 2 tiếng.\n'
          '• **Nguyên tắc:** Tập trung vào **Carbs phức hợp** (giải phóng năng lượng bền bỉ) + **Protein nạc dễ tiêu** + ít chất béo.\n\n'
          '🥗 **Gợi ý thực đơn nhanh:**\n'
          '1. 1 bát yến mạch nấu sữa chua + 1 quả chuối chín.\n'
          '2. 2 lát bánh mì nguyên cám + 2 quả trứng luộc (hoặc 100g ức gà áp chảo).\n'
          '3. 1 củ khoai lang luộc + 1 muỗng Whey Isolate.\n\n'
          '💧 *Uống đủ 300-500ml nước trước buổi tập 30 phút!*';
    }

    // 3. Bữa ăn sau tập (Post-workout)
    if (text.contains('sau tập') || text.contains('post-workout') || text.contains('ăn sau khi tập')) {
      return '🏆 **Bữa ăn phục hồi sau buổi tập gym:**\n\n'
          '• **Thời điểm vàng:** Trong vòng 30 - 60 phút sau khi kết thúc buổi tập.\n'
          '• **Mục tiêu:** Bù đắp Glycogen cạn kiệt và cung cấp Amino Acids để sửa chữa sợi cơ tổn thương.\n\n'
          '🍗 **Thực đơn vàng:**\n'
          '• **Protein hấp thu nhanh:** 1 muỗng Whey Protein hoặc 150-200g Ức gà / Phi lê cá hồi / Thăn bò.\n'
          '• **Tinh bột hấp thu nhanh:** Cơm trắng, chuối chín, khoai tây nghiền.\n'
          '• **Khoáng chất:** Bổ sung điện giải và nước lọc để chống chuột rút.';
    }

    // 4. Creatine
    if (text.contains('creatine')) {
      return '🧪 **Hướng dẫn sử dụng Creatine Monohydrate chuẩn khoa học:**\n\n'
          '• **Liều lượng:** 3g – 5g mỗi ngày (1 muỗng gạt).\n'
          '• **Thời điểm uống:** Tốt nhất là ngay **sau buổi tập** cùng với bữa ăn có carbs và protein để tăng hấp thu vào cơ bắp.\n'
          '• **Có cần giai đoạn nạp (Loading Phase) không?** Không bắt buộc. Bạn chỉ cần duy trì đều đặn 5g/ngày trong 3-4 tuần là lượng creatine trong cơ sẽ bão hòa.\n'
          '⚠️ *Lưu ý quan trọng:* Creatine hút nước vào tế bào cơ, hãy uống tối thiểu 2.5 - 3 lít nước mỗi ngày!';
    }

    // 5. Tăng cơ (Bulking)
    if (text.contains('tăng cơ') || text.contains('bulk') || text.contains('tăng cân')) {
      return '📈 **Chiến lược Bulking (Tăng cơ nạc) hiệu quả:**\n\n'
          '1. **Thặng dư Calo nhẹ:** Nạp nhiều hơn mức tiêu thụ TDEE khoảng **300 - 500 kcal/ngày** (Clean Bulk) để hạn chế tích mỡ thừa.\n'
          '2. **Tỷ lệ Macro chuẩn:**\n'
          '   • Protein: 2.0g / kg thể trọng.\n'
          '   • Carbs: 4 - 6g / kg thể trọng (Nguồn năng lượng chính để nâng tạ nặng).\n'
          '   • Chất béo tốt: 0.8 - 1g / kg thể trọng (Từ bơ sáp, dầu ô liu, các loại hạt).\n'
          '3. **Ngủ đủ 7-8 tiếng:** Cơ bắp thực sự phát triển trong giấc ngủ sâu!';
    }

    // 6. Giảm mỡ (Cutting)
    if (text.contains('giảm mỡ') || text.contains('cut') || text.contains('giảm cân') || text.contains('siết cơ')) {
      return '🔥 **Chiến lược Cutting (Giảm mỡ giữ cơ) khoa học:**\n\n'
          '1. **Thâm hụt Calo hợp lý:** Giảm **300 - 500 kcal/ngày** so với mức TDEE. Giảm cân bền vững từ 0.5 - 0.7kg/tuần.\n'
          '2. **Tăng cường Protein:** Giữ protein ở mức cao **2.0 - 2.4g / kg** để chống mất cơ khi thâm hụt năng lượng.\n'
          '3. **Chọn thực phẩm thể tích lớn (High Volume):** Tăng cường rau xanh (súp lơ, dưa leo, bắp cải) và trái cây mọng nước để no lâu mà ít calo.\n'
          '4. **Duy trì mức tạ:** Tiếp tục tập tạ nặng để ra tín hiệu cho não bộ giữ lại cơ bắp.';
    }

    // 7. Thực phẩm giàu đạm
    if (text.contains('giàu đạm') ||
        text.contains('nhiều đạm') ||
        text.contains('đạm nhất') ||
        text.contains('thực phẩm giàu đạm') ||
        text.contains('thực phẩm nào giàu đạm') ||
        text.contains('nhiều protein') ||
        text.contains('protein nhất') ||
        text.contains('thức ăn tăng cơ')) {
      return '🥩 **Bảng thực phẩm giàu Protein hàng đầu cho Gymer:**\n\n'
          '• **Ức gà không da:** 31g protein / 100g (165 kcal) — Siêu nạc, tiết kiệm nhất.\n'
          '• **Thăn bò nạc:** 26g protein / 100g (142 kcal) — Giàu sắt, kẽm, creatine tự nhiên.\n'
          '• **Phi lê cá hồi:** 22g protein / 100g (208 kcal) — Giàu Omega-3 kháng viêm.\n'
          '• **Trứng gà:** 6-7g protein / quả (70 kcal) — Giá trị sinh học cao nhất.\n'
          '• **Tôm sú:** 21g protein / 100g (92 kcal) — Cực kỳ ít calo và chất béo.\n'
          '• **Đậu hũ / Đậu nành:** 12-16g protein / 100g — Nguồn đạm thực vật tuyệt vời.\n\n'
          '💡 *Mẹo:* Bạn có thể kết hợp các thực phẩm trên vào thực đơn hàng ngày để đạt mục tiêu nạp 1.8 - 2.2g đạm / kg thể trọng!';
    }

    return null;
  }

  static Map<String, dynamic> _pickNonOverlappingSide(
    List<Map<String, dynamic>> pool,
    Map<String, dynamic> mainDish,
    int seedIdx,
  ) {
    if (pool.isEmpty) return mainDish;
    final mainTitle = (mainDish['title'] ?? mainDish['name'] ?? '').toString().toLowerCase();
    for (int offset = 0; offset < pool.length; offset++) {
      final candidate = pool[(seedIdx + offset) % pool.length];
      final cTitle = (candidate['title'] ?? candidate['name'] ?? '').toString().toLowerCase();
      final overlap = (mainTitle.contains('gạo lứt') && cTitle.contains('gạo lứt')) ||
          (mainTitle.contains('khoai lang') && cTitle.contains('khoai lang')) ||
          (mainTitle.contains('bông cải') && cTitle.contains('bông cải')) ||
          (mainTitle.contains('salad') && cTitle.contains('salad')) ||
          (mainTitle.contains('trứng') && cTitle.contains('trứng'));
      if (!overlap) return candidate;
    }
    return pool[seedIdx % pool.length];
  }

  static List<Map<String, dynamic>> _getSafeVeggieSideRecipes({
    required List<String> activeAllergies,
    required List<String> activeMedical,
  }) {
    final allSides = [
      {
        'title': 'Canh cải bó xôi nấu đậu hũ non thanh mát',
        'kcal': 95,
        'protein': 7,
        'carbs': 7,
        'fat': 4,
        'ingredients': [
          {'name': 'Cải bó xôi', 'amount': 120, 'unit': 'g'},
          {'name': 'Đậu hũ non', 'amount': 80, 'unit': 'g'},
        ],
      },
      {
        'title': 'Bông cải xanh & Cà rốt hấp dầu ô liu',
        'kcal': 105,
        'protein': 5,
        'carbs': 14,
        'fat': 3,
        'ingredients': [
          {'name': 'Bông cải xanh', 'amount': 150, 'unit': 'g'},
          {'name': 'Cà rốt', 'amount': 60, 'unit': 'g'},
          {'name': 'Dầu ô liu', 'amount': 5, 'unit': 'ml'},
        ],
      },
      {
        'title': 'Đậu cô ve & Bắp ngọt hấp dầu ô liu',
        'kcal': 110,
        'protein': 5,
        'carbs': 16,
        'fat': 3,
        'ingredients': [
          {'name': 'Đậu cô ve', 'amount': 140, 'unit': 'g'},
          {'name': 'Bắp ngọt tách hạt', 'amount': 60, 'unit': 'g'},
          {'name': 'Dầu ô liu', 'amount': 4, 'unit': 'ml'},
        ],
      },
      {
        'title': 'Canh bí đao nấu gừng tươi thanh nhiệt',
        'kcal': 75,
        'protein': 3,
        'carbs': 13,
        'fat': 1,
        'ingredients': [
          {'name': 'Bí đao', 'amount': 180, 'unit': 'g'},
          {'name': 'Gừng tươi', 'amount': 10, 'unit': 'g'},
        ],
      },
      {
        'title': 'Salad dưa leo cà chua bi trộn dầu ô liu',
        'kcal': 110,
        'protein': 3,
        'carbs': 11,
        'fat': 6,
        'ingredients': [
          {'name': 'Dưa leo', 'amount': 120, 'unit': 'g'},
          {'name': 'Cà chua bi', 'amount': 100, 'unit': 'g'},
          {'name': 'Dầu ô liu', 'amount': 6, 'unit': 'ml'},
        ],
      },
      {
        'title': 'Măng tây & Nấm đùi gà áp chảo tỏi',
        'kcal': 115,
        'protein': 5,
        'carbs': 12,
        'fat': 5,
        'ingredients': [
          {'name': 'Măng tây', 'amount': 120, 'unit': 'g'},
          {'name': 'Nấm đùi gà', 'amount': 80, 'unit': 'g'},
          {'name': 'Dầu ô liu', 'amount': 5, 'unit': 'ml'},
        ],
      },
      {
        'title': 'Canh rau cải ngọt gừng thanh đạm',
        'kcal': 80,
        'protein': 4,
        'carbs': 10,
        'fat': 2,
        'ingredients': [
          {'name': 'Rau cải ngọt', 'amount': 160, 'unit': 'g'},
          {'name': 'Gừng tươi', 'amount': 8, 'unit': 'g'},
        ],
      },
    ];

    final filtered = allSides.where((r) {
      return _isRecipeSafeForUser(
        recipe: r,
        activeAllergies: activeAllergies,
        activeMedical: activeMedical,
      );
    }).toList();
    return filtered.isNotEmpty ? filtered : allSides;
  }

  static List<Map<String, dynamic>> _getSafeAccompanimentRecipes({
    required List<String> activeAllergies,
    required List<String> activeMedical,
  }) {
    final allAccomp = [
      {
        'title': 'Cơm gạo lứt dẻo rắc mè',
        'kcal': 175,
        'protein': 4,
        'carbs': 36,
        'fat': 2,
        'ingredients': [
          {'name': 'Gạo lứt', 'amount': 60, 'unit': 'g'},
        ],
      },
      {
        'title': 'Khoai lang mật luộc chín mềm',
        'kcal': 160,
        'protein': 3,
        'carbs': 37,
        'fat': 1,
        'ingredients': [
          {'name': 'Khoai lang', 'amount': 160, 'unit': 'g'},
        ],
      },
      {
        'title': 'Trứng gà luộc lòng đào (2 quả)',
        'kcal': 145,
        'protein': 12,
        'carbs': 1,
        'fat': 10,
        'ingredients': [
          {'name': 'Trứng gà', 'amount': 2, 'unit': 'quả'},
        ],
      },
      {
        'title': 'Đậu hũ non hấp xì dầu gừng',
        'kcal': 135,
        'protein': 12,
        'carbs': 5,
        'fat': 7,
        'ingredients': [
          {'name': 'Đậu hũ non', 'amount': 150, 'unit': 'g'},
        ],
      },
      {
        'title': 'Bắp ngọt luộc nguyên hạt',
        'kcal': 150,
        'protein': 5,
        'carbs': 31,
        'fat': 2,
        'ingredients': [
          {'name': 'Bắp ngọt', 'amount': 150, 'unit': 'g'},
        ],
      },
    ];

    final filtered = allAccomp.where((r) {
      return _isRecipeSafeForUser(
        recipe: r,
        activeAllergies: activeAllergies,
        activeMedical: activeMedical,
      );
    }).toList();
    return filtered.isNotEmpty ? filtered : allAccomp;
  }

  /// Kiểm tra món ăn có phù hợp để nấu Meal Prep cấp đông nhiều ngày hay không.
  /// Loại trừ salad, rau sống, dưa leo, cà chua sống, canh nhiều nước, cháo, nấm, măng tây, tôm xào.
  static bool isFreezableDishName(String rawTitle, {List<dynamic>? ingredients}) {
    final buf = StringBuffer(rawTitle);
    if (ingredients != null) {
      for (final ing in ingredients) {
        if (ing is Map) {
          buf.write(' ${ing['name'] ?? ''}');
        } else {
          buf.write(' $ing');
        }
      }
    }
    final norm = IngredientNormalizer.removeDiacritics(buf.toString().toLowerCase())
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    const nonFreezableKeywords = [
      'salad',
      'xa lach',
      'dua leo',
      'ca chua bi',
      'canh ',
      'bi dao',
      'chao ',
      'sua chua',
      'sinh to',
      'nam ',
      'nam dui ga',
      'nam dong co',
      'nam huong',
      'mang tay',
      'tom ',
      'cai bo xoi',
      'cai ngot',
      'dau hu non',
      'trung op',
      'trung ga luoc',
      'banh mi',
      'banh wrap',
    ];
    for (final kw in nonFreezableKeywords) {
      if (norm.contains(kw)) return false;
    }
    return true;
  }

  static Map<String, dynamic> _formatRecipeForMeal(
    Map<String, dynamic> r,
    String type, {
    double scaleFactor = 1.0,
    int? targetKcal,
    String? dishRole,
  }) {
    final title = (r['title'] ?? r['name'] ?? 'Món ăn').toString();
    final baseKcal = (r['kcal'] is num) ? (r['kcal'] as num).round() : ((r['calories'] is num) ? (r['calories'] as num).round() : 400);
    final basePro = (r['protein'] is num) ? (r['protein'] as num).round() : 30;
    final baseCarb = (r['carbs'] is num) ? (r['carbs'] as num).round() : 30;
    final baseFat = (r['fat'] is num) ? (r['fat'] as num).round() : 10;

    double actualScale = scaleFactor;
    if (targetKcal != null && baseKcal > 0) {
      actualScale = targetKcal / baseKcal;
    }

    final kcal = targetKcal ?? (baseKcal * actualScale).round();
    final pro = (basePro * actualScale).round();
    final carb = (baseCarb * actualScale).round();
    final fat = (baseFat * actualScale).round();

    final rawIngs = r['ingredients'];
    List<Map<String, dynamic>> parsedIngs = [];
    if (rawIngs is List) {
      for (final item in rawIngs) {
        if (item is Map) {
          final n = (item['name'] ?? '').toString();
          final double a = (item['amount'] is num)
              ? (item['amount'] as num).toDouble()
              : (double.tryParse(item['amount']?.toString() ?? '') ?? 100.0);
          final u = (item['unit'] ?? 'g').toString();
          if (n.isNotEmpty) {
            final double rawScaled = a * actualScale;
            final num scaledAmount = (u.toLowerCase() == 'g' || u.toLowerCase() == 'ml')
                ? rawScaled.round()
                : double.parse(rawScaled.toStringAsFixed(1));
            parsedIngs.add({'name': n, 'amount': scaledAmount, 'unit': u});
          }
        } else if (item is String) {
          final scaledAmount = (100 * actualScale).round();
          parsedIngs.add({'name': item, 'amount': scaledAmount, 'unit': 'g'});
        }
      }
    }
    if (parsedIngs.isEmpty) {
      final scaledAmount = (150 * actualScale).round();
      parsedIngs.add({'name': title, 'amount': scaledAmount, 'unit': 'g'});
    }

    return {
      'type': type,
      'name': title,
      'kcal': kcal,
      'protein': pro,
      'carbs': carb,
      'fat': fat,
      'ingredients': parsedIngs,
      'isFreezable': isFreezableDishName(title, ingredients: parsedIngs),
      'dishRole': ?dishRole,
    };
  }
}
