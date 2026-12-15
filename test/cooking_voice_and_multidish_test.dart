import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:gymer_app/screens/meal_prep_batch_cook_screen.dart';
import 'package:gymer_app/screens/smart_fridge_screen.dart';
import 'package:gymer_app/services/ai/calorie_rebalance_service.dart';
import 'package:gymer_app/services/ai/cooking_voice_assistant_service.dart';
import 'package:gymer_app/services/ai/ingredient_normalizer.dart';
import 'package:gymer_app/services/ai/nutrigym_chat_service.dart';
import 'package:gymer_app/services/cooking_session_manager.dart';
import 'package:gymer_app/services/meal_plan_service.dart';

void main() {
  group('CookingVoiceParser', () {
    test('ignores commands without wake word by default', () {
      expect(CookingVoiceParser.parse('bước tiếp theo').action, CookingVoiceAction.ignored);
      expect(CookingVoiceParser.parse('bắt đầu').action, CookingVoiceAction.ignored);
    });

    test('supports 2-step wake word (trợ lí / trợ lý -> command)', () {
      final wake1 = CookingVoiceParser.parse('trợ lí');
      expect(wake1.action, CookingVoiceAction.wakeUp);
      expect(wake1.usedWakeWord, isTrue);

      final wake2 = CookingVoiceParser.parse('Trợ lý ơi');
      expect(wake2.action, CookingVoiceAction.wakeUp);

      // Nhịp 2: đã đánh thức -> nhận lệnh cả trong câu dài
      expect(
        CookingVoiceParser.parse('mình làm phần này đã xong rồi nhé', isAwakeForCommand: true).action,
        CookingVoiceAction.nextStep,
      );
      expect(
        CookingVoiceParser.parse('bạn ơi tạm dừng đồng hồ giúp mình chút', isAwakeForCommand: true).action,
        CookingVoiceAction.pauseTimer,
      );
      expect(
        CookingVoiceParser.parse('cho tôi quay lại bước trước đi', isAwakeForCommand: true).action,
        CookingVoiceAction.previousStep,
      );
      expect(
        CookingVoiceParser.parse('hãy đọc lại hướng dẫn bước này giúp tôi', isAwakeForCommand: true).action,
        CookingVoiceAction.repeatStep,
      );
      expect(
        CookingVoiceParser.parse('bước tiếp', isAwakeForCommand: true).action,
        CookingVoiceAction.nextStep,
      );
      expect(
        CookingVoiceParser.parse('bắt đầu đi', isAwakeForCommand: true).action,
        CookingVoiceAction.startTimer,
      );
    });

    test('parses single-sentence wake word + long command', () {
      expect(
        CookingVoiceParser.parse('trợ lí ơi tôi làm bước này đã xong rồi chuyển tiếp đi').action,
        CookingVoiceAction.nextStep,
      );
      expect(
        CookingVoiceParser.parse('Trợ lý tạm dừng giúp tôi').action,
        CookingVoiceAction.pauseTimer,
      );
      final chatbot = CookingVoiceParser.parse('Bếp ơi thiếu dầu hào thay bằng gì');
      expect(chatbot.action, CookingVoiceAction.askChatbot);
      expect(chatbot.cleanedText.toLowerCase(), contains('dầu hào'));
    });

    test('parses timer durations in digits and Vietnamese words', () {
      final cmd1 = CookingVoiceParser.parse('trợ lý hẹn giờ 5 phút');
      expect(cmd1.action, CookingVoiceAction.setTimer);
      expect(cmd1.durationSeconds, 300);

      final cmd2 = CookingVoiceParser.parse('thêm 2 phút', isAwakeForCommand: true);
      expect(cmd2.action, CookingVoiceAction.addTime);
      expect(cmd2.durationSeconds, 120);

      final cmd3 = CookingVoiceParser.parse('đặt ba phút', isAwakeForCommand: true);
      expect(cmd3.action, CookingVoiceAction.setTimer);
      expect(cmd3.durationSeconds, 180);
    });

    test('parseBargeIn interrupts on stop phrases and ignores random echo', () {
      expect(CookingVoiceParser.parseBargeIn('dừng đọc').action, CookingVoiceAction.stopSpeaking);
      expect(CookingVoiceParser.parseBargeIn('tắt báo thức').action, CookingVoiceAction.dismissAlarm);
      expect(CookingVoiceParser.parse('trợ lý đếm giờ ướp').action, CookingVoiceAction.startTimer);
      expect(CookingVoiceParser.parse('trợ lý tắt báo thức').action, CookingVoiceAction.dismissAlarm);
      expect(CookingVoiceParser.parseBargeIn('thôi').action, CookingVoiceAction.stopSpeaking);
      expect(CookingVoiceParser.parseBargeIn('im lặng').action, CookingVoiceAction.stopSpeaking);
      expect(CookingVoiceParser.parseBargeIn('trợ lý bước tiếp theo').action, CookingVoiceAction.nextStep);
      expect(CookingVoiceParser.parseBargeIn('rửa sạch bắp ngọt tách hạt').action, CookingVoiceAction.ignored);
    });
  });

  group('CookingVoiceAssistantHelper', () {
    test('cleanForSpeech strips markdown and emojis', () {
      final cleaned = CookingVoiceAssistantHelper.cleanForSpeech('🤖 **Ức gà** có *380 kcal*\n• Đạm: 40g');
      expect(cleaned, isNot(contains('**')));
      expect(cleaned, isNot(contains('*')));
      expect(cleaned, contains('Ức gà'));
      expect(cleaned, contains('380 kcal'));
    });

    test('answers recipe calorie and substitution questions directly', () async {
      final kcalReply = await CookingVoiceAssistantHelper.answerCookingQuestion(
        'Món này bao nhiêu calo?',
        recipe: {'title': 'Ức gà áp chảo', 'kcal': 380, 'protein': 42, 'carbs': 12, 'fat': 10},
        currentStepTitle: 'Bước 1',
        currentStepDescription: 'Sơ chế',
      );
      expect(kcalReply, isNotNull);
      expect(kcalReply!, contains('380'));
      expect(kcalReply, contains('42'));

      final subReply = await CookingVoiceAssistantHelper.answerCookingQuestion(
        'Thiếu dầu hào thay bằng gì?',
        recipe: {'title': 'Ức gà áp chảo'},
        currentStepTitle: 'Bước 2',
        currentStepDescription: 'Ướp thịt',
      );
      expect(subReply, isNotNull);
      expect(subReply!.toLowerCase(), contains('xì dầu'));

      final silentReply = await CookingVoiceAssistantHelper.answerCookingQuestion(
        'xyz abc không liên quan gì cả',
        recipe: {'title': 'Ức gà áp chảo'},
        currentStepTitle: 'Bước 1',
        currentStepDescription: 'Sơ chế',
      );
      expect(silentReply, isNull);
    });
  });

  group('MealPlan dishRole serialization', () {
    test('preserves dishRole through toJson and fromJson', () {
      final plan = MealPlan(
        id: 'p1',
        name: 'Canh cải bó xôi đậu hũ non',
        servings: 1,
        mealType: 'lunch',
        prepDate: DateTime(2026, 12, 14),
        storedFrozen: false,
        kcal: 95,
        protein: 7,
        carbs: 7,
        fat: 4,
        dishRole: 'Món rau/canh',
      );
      final restored = MealPlan.fromJson(plan.toJson());
      expect(restored.dishRole, 'Món rau/canh');
      expect(restored.name, 'Canh cải bó xôi đậu hũ non');
    });
  });

  group('CookingStep.shouldHaveTimer', () {
    test('returns false for prep and plating steps, true for timed cooking steps', () {
      expect(
        CookingStep.shouldHaveTimer(
          'Bước 1: Sơ chế và làm sạch (4 phút)',
          'Rửa sạch Bắp ngọt, Ức gà, Rau xà lách dưới vòi nước chảy. Khía nhẹ vài đường.',
        ),
        isFalse,
      );
      expect(
        CookingStep.shouldHaveTimer(
          'Bước 5: Bày biện & Thưởng thức',
          'Bày món ra đĩa, rắc tiêu xay và thưởng thức.',
        ),
        isFalse,
      );
      expect(
        CookingStep.shouldHaveTimer(
          'Bước 2: Ướp gừng sả thơm mát (3 phút)',
          'Ướp nhẹ cùng chút muối hồng và tiêu xay trong 3 phút.',
        ),
        isTrue,
      );
      expect(
        CookingStep.shouldHaveTimer(
          'Bước 3: Đun sôi xửng hấp (2 phút)',
          'Hấp chín nguyên liệu ở lửa vừa.',
        ),
        isTrue,
      );
      expect(
        CookingStep.shouldHaveTimer(
          'Bước 4: Nướng ức gà',
          'Cho vào nồi chiên không dầu nướng 180 độ 12 phút.',
        ),
        isTrue,
      );
    });
  });

  group('CookingSessionManager parallel timers', () {
    test('keeps timers running across step switches and supports multiple timers simultaneously', () {
      final manager = CookingSessionManager.instance;
      manager.clearSession();

      manager.startOrResumeSession(
        recipe: {'id': 'r1', 'title': 'Ức gà hấp gừng sả'},
        parseSteps: (_) => [
          CookingStep(title: 'Bước 1: Sơ chế', description: 'Rửa sạch', seconds: 120, needsTimer: false),
          CookingStep(title: 'Bước 2: Ướp gừng sả', description: 'Ướp 3 phút', seconds: 180, needsTimer: true),
          CookingStep(title: 'Bước 3: Đun sôi xửng hấp', description: 'Đun 2 phút', seconds: 120, needsTimer: true),
        ],
      );

      // Start Step 2 timer and simulate 10s elapsed
      manager.selectStep(1);
      manager.startTimerForStep(1);
      manager.timerForStep(1).remainingSeconds = 170;

      // Re-selecting Step 2 (e.g. "đọc lại bước 2") MUST NOT reset remainingSeconds!
      manager.selectStep(1);
      expect(manager.timerForStep(1).isRunning, isTrue);
      expect(manager.timerForStep(1).remainingSeconds, 170);

      // Switch to Step 3 and start Step 3 timer simultaneously
      manager.selectStep(2);
      manager.startTimerForStep(2);

      expect(manager.runningStepIndices, containsAll([1, 2]));
      expect(manager.primaryRunningTimer?.stepIndex, 2); // 120s < 170s

      // Re-opening same recipe MUST preserve both running timers
      manager.startOrResumeSession(
        recipe: {'id': 'r1', 'title': 'Ức gà hấp gừng sả'},
        parseSteps: (_) => [],
      );
      expect(manager.timerForStep(1).remainingSeconds, 170);
      expect(manager.timerForStep(2).isRunning, isTrue);

      manager.clearSession();
    });
  });

  group('CalorieRebalanceService dish recognition', () {
    test('matches pho ga accurately instead of defaulting to pho bo', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({});
      final msg = await CalorieRebalanceService.handleRebalanceMessage('sáng nay tôi ăn phở gà');
      expect(msg.rebalanceData?['dishName'], 'Phở gà');
      expect(msg.rebalanceData?['mealType'], 'breakfast');
    });

    test('matches custom dish outside dictionary cleanly', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({});
      final msg = await CalorieRebalanceService.handleRebalanceMessage('trưa nay tôi ăn bún đậu mắm tôm');
      expect(msg.rebalanceData?['dishName'], 'Bún đậu mắm tôm');
      expect(msg.rebalanceData?['mealType'], 'lunch');
    });
  });

  group('NutriGymChatService already-eaten Day 0 accounting', () {
    test('includes already-completed breakfast and balances remaining Day 0 kcal', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({});

      await MealPlanService.overwriteAllPlans([
        MealPlan(
          id: 'eaten_breakfast_1',
          name: 'Bánh cuốn chả lụa',
          servings: 1,
          mealType: 'breakfast',
          prepDate: DateTime.now(),
          storedFrozen: false,
          kcal: 390,
          protein: 16,
          carbs: 56,
          fat: 11,
          isCompleted: true,
        ),
      ]);

      final msg = await NutriGymChatService.generateMealPlan(
        prompt: 'Lên lịch Meal Prep theo mục tiêu',
        customOptions: {
          'sourceMode': 'market_only',
          'daysCount': 3,
          'dishesPerMeal': 2,
        },
      );

      final data = msg.mealPlanData!;
      final int targetCalories = (data['targetCalories'] as num).toInt();
      final List days = data['days'] as List;
      expect(days.length, 3);

      final List<Map<String, dynamic>> day0Meals =
          (days[0]['meals'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
      final breakfastsDay0 = day0Meals.where((m) => m['type'].toString().contains('Sáng')).toList();
      expect(breakfastsDay0.length, 1);
      expect(breakfastsDay0.first['name'], 'Bánh cuốn chả lụa');
      expect(breakfastsDay0.first['alreadyEaten'], isTrue);
      expect(breakfastsDay0.first['dishRole'], '✅ Đã ăn');

      final int day0TotalKcal = day0Meals.fold<int>(0, (s, m) => s + (m['kcal'] as num).toInt());
      expect(day0TotalKcal, targetCalories);

      final List<Map<String, dynamic>> day1Meals =
          (days[1]['meals'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
      final breakfastsDay1 = day1Meals.where((m) => m['type'].toString().contains('Sáng')).toList();
      expect(breakfastsDay1.isNotEmpty, isTrue);
      expect(breakfastsDay1.first['alreadyEaten'], isNot(isTrue));

      expect(msg.text, contains('390 kcal'));
    });
  });

  group('IngredientNormalizer raw grocery filtering', () {
    test('identifies finished cooked dishes and preserves raw grocery items', () {
      expect(IngredientNormalizer.isFinishedDishName('Canh bí đao nấu gừng tươi thanh nhiệt'), isTrue);
      expect(IngredientNormalizer.isFinishedDishName('Thịt thăn bò áp chảo măng tây & Khoai lang luộc'), isTrue);
      expect(IngredientNormalizer.isFinishedDishName('Cháo yến mạch ức gà nấm hương'), isTrue);
      expect(IngredientNormalizer.isFinishedDishName('Wrap ức gà ngũ cốc sốt sữa chua Hy Lạp'), isTrue);

      expect(IngredientNormalizer.isFinishedDishName('Ức gà phi lê tươi'), isFalse);
      expect(IngredientNormalizer.isFinishedDishName('Bánh wrap nguyên cám'), isFalse);
      expect(IngredientNormalizer.isFinishedDishName('Sốt mè rang Kewpie'), isFalse);
      expect(IngredientNormalizer.isFinishedDishName('Bông cải xanh'), isFalse);
    });

    test('converts prepared recipe ingredients into raw supermarket names', () {
      expect(IngredientNormalizer.toRawGroceryIngredient('Cơm gạo lứt'), 'Gạo lứt');
      expect(IngredientNormalizer.toRawGroceryIngredient('Khoai lang luộc'), 'Khoai lang tươi');
      expect(IngredientNormalizer.toRawGroceryIngredient('Gừng tươi băm'), 'Gừng tươi');
      expect(IngredientNormalizer.toRawGroceryIngredient('Ức gà không da'), 'Ức gà phi lê tươi');
    });
  });

  group('SmartFridgeScreen formatFridgeBadge', () {
    test('shows grams or kg for meats and vegetables, and xN for countable items', () {
      expect(
        SmartFridgeScreen.formatFridgeBadge({'name': 'Huyết bò', 'quantity': 1, 'weight': 300}),
        '300g',
      );
      expect(
        SmartFridgeScreen.formatFridgeBadge({'name': 'Bông cải xanh', 'quantity': 2, 'weight': 1200}),
        '1.2kg',
      );
      expect(
        SmartFridgeScreen.formatFridgeBadge({'name': 'Bánh mì đen', 'quantity': 2, 'weight': 120}),
        'x2',
      );
      expect(
        SmartFridgeScreen.formatFridgeBadge({'name': 'Trứng gà tươi', 'quantity': 6, 'weight': 360}),
        'x6',
      );
    });
  });

  group('Meal Prep freezable filtering and raw-cooked converter', () {
    test('rejects salads, soups, porridge, asparagus, mushrooms from Meal Prep freezing', () {
      expect(NutriGymChatService.isFreezableDishName('Salad ức gà xé sốt mè rang & Cà chua bi dưa leo'), isFalse);
      expect(NutriGymChatService.isFreezableDishName('Canh bí đao nấu gừng tươi thanh nhiệt'), isFalse);
      expect(NutriGymChatService.isFreezableDishName('Cháo yến mạch ức gà nấm hương'), isFalse);
      expect(NutriGymChatService.isFreezableDishName('Măng tây & Nấm đùi gà áp chảo tỏi'), isFalse);
      expect(NutriGymChatService.isFreezableDishName('Tôm sú tươi xào nấm đùi gà & Cơm gạo lứt'), isFalse);

      expect(NutriGymChatService.isFreezableDishName('Thịt bò hầm tiêu đen & Khoai lang nướng'), isTrue);
      expect(NutriGymChatService.isFreezableDishName('Ức gà viên nướng sốt cà chua & Mì Ý nguyên cám'), isTrue);
      expect(NutriGymChatService.isFreezableDishName('Bông cải xanh & Cà rốt hấp dầu ô liu'), isTrue);
    });

    test('MealPrepBatchCookScreen.convertWeight converts raw <-> cooked accurately', () {
      final rawToCooked = MealPrepBatchCookScreen.convertWeight(
        inputWeightG: 800,
        inputState: 'raw',
        rawToCookedFactor: 0.75,
        servings: 4,
      );
      expect(rawToCooked['rawWeightG'], 800);
      expect(rawToCooked['cookedWeightG'], 600);
      expect(rawToCooked['cookedWeightPerServingG'], 150);

      final cookedToRaw = MealPrepBatchCookScreen.convertWeight(
        inputWeightG: 460,
        inputState: 'cooked',
        rawToCookedFactor: 2.30,
        servings: 2,
      );
      expect(cookedToRaw['rawWeightG'], 200);
      expect(cookedToRaw['rawWeightPerServingG'], 100);
      expect(cookedToRaw['cookedWeightPerServingG'], 230);
    });

    test('hybrid 3-day Meal Prep generates Day-1 batchPrepTask for upcoming frozen days', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({});

      final result = await NutriGymChatService.generateMealPlan(
        prompt: 'Lên lịch meal prep 3 ngày',
        customOptions: {
          'sourceMode': 'market_only',
          'daysCount': 3,
          'prepMode': 'hybrid',
          'dishesPerMeal': 2,
          'goal': 'Tăng cơ',
        },
      );
      final data = result.mealPlanData;
      expect(data, isNotNull);
      final days = data!['days'] as List;
      expect(days.length, 3);

      final day0 = days[0] as Map<String, dynamic>;
      final batchTask = (day0['batchPrepTask'] ?? data['batchPrepTask']) as Map<String, dynamic>?;
      expect(batchTask, isNotNull);
      expect(batchTask!['servings'], 2);
      expect(batchTask['targetDays'], containsAll(['Ngày 2', 'Ngày 3']));
      final ingredients = (batchTask['ingredients'] as List)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      expect(ingredients, isNotEmpty);

      final entries = MealPrepBatchCookScreen.buildEntriesFromRawIngredients(ingredients);
      expect(entries, isNotEmpty);
      expect(entries.first.rawWeightG, greaterThan(0));
    });

    test('buildEntriesFromRawIngredients deduplicates proteins, keeps veggie names, and drops oils/seasonings', () {
      final entries = MealPrepBatchCookScreen.buildEntriesFromRawIngredients([
        {'name': 'Ức gà phi lê tươi', 'amount': 400, 'unit': 'g', 'portions': 2},
        {'name': 'Ức gà không da', 'amount': 500, 'unit': 'g', 'portions': 2},
        {'name': 'Cà rốt', 'amount': 200, 'unit': 'g', 'portions': 2},
        {'name': 'Bắp ngọt', 'amount': 150, 'unit': 'g', 'portions': 1},
        {'name': 'Dầu ô liu Extra Virgin', 'amount': 32, 'unit': 'g', 'portions': 4},
        {'name': 'Tỏi băm', 'amount': 15, 'unit': 'g', 'portions': 2},
      ]);

      expect(entries.length, 3);
      expect(entries[0].rawWeightG, 900);
      expect(entries[0].portions, 4);
      expect(entries[1].displayTitle, contains('Cà rốt'));
      expect(entries[2].displayTitle, contains('Bắp ngọt'));
    });

    test('CookingStep.shouldHaveTimer skips packing/freezing steps even with ngay nau text', () {
      expect(
        CookingStep.shouldHaveTimer(
          'Bước 4',
          'Đậy kín nắp, dán nhãn ngày nấu và cho vào ngăn đông (-18°C).',
        ),
        isFalse,
      );
      expect(
        CookingStep.shouldHaveTimer(
          'Bước 2',
          'Ướp gia vị trong 15 phút để thấm đều.',
        ),
        isTrue,
      );
    });

    test('CookingVoiceParser supports cancelTimer and direct timer creation commands', () {
      final cancelCmd = CookingVoiceParser.parse('bỏ đồng hồ');
      expect(cancelCmd.action, CookingVoiceAction.cancelTimer);

      final cancelWithWake = CookingVoiceParser.parse('trợ lý hủy đồng hồ');
      expect(cancelWithWake.action, CookingVoiceAction.cancelTimer);

      final createCmd = CookingVoiceParser.parse('Tạo đồng hồ đếm ngược 3 giây');
      expect(createCmd.action, CookingVoiceAction.setTimer);
      expect(createCmd.durationSeconds, 3);
    });

    test('MealPlanService.insertPlanAndRebalance keeps daily kcal within target and shifts overflow to future days', () {
      final today = DateTime(2026, 12, 15);
      final tomorrow = DateTime(2026, 12, 16);
      final existing = [
        MealPlan(
          id: 'b1',
          name: 'Phở gà',
          servings: 1,
          mealType: 'breakfast',
          prepDate: today,
          storedFrozen: false,
          kcal: 500,
          protein: 35,
          carbs: 60,
          fat: 10,
          isCompleted: true,
        ),
        MealPlan(
          id: 'l1',
          name: 'Cơm ức gà',
          servings: 1,
          mealType: 'lunch',
          prepDate: today,
          storedFrozen: false,
          kcal: 800,
          protein: 60,
          carbs: 80,
          fat: 20,
          isCompleted: false,
        ),
        MealPlan(
          id: 'd1',
          name: 'Cá hồi áp chảo',
          servings: 1,
          mealType: 'dinner',
          prepDate: today,
          storedFrozen: false,
          kcal: 700,
          protein: 50,
          carbs: 50,
          fat: 25,
          isCompleted: false,
        ),
        MealPlan(
          id: 't1',
          name: 'Bò hầm khoai lang',
          servings: 1,
          mealType: 'lunch',
          prepDate: tomorrow,
          storedFrozen: true,
          kcal: 800,
          protein: 55,
          carbs: 75,
          fat: 22,
          isCompleted: false,
        ),
      ];

      final added = MealPlan(
        id: 'extra',
        name: 'Bánh mì thịt nướng',
        servings: 1,
        mealType: 'snack',
        prepDate: today,
        storedFrozen: false,
        kcal: 400,
        protein: 25,
        carbs: 45,
        fat: 12,
      );

      final res = MealPlanService.insertPlanAndRebalance(
        existingPlans: existing,
        newPlan: added,
        targetDailyKcal: 2000,
      );

      final updated = res['plans'] as List<MealPlan>;
      final todaySum = updated
          .where((p) => p.prepDate.day == today.day)
          .fold<int>(0, (s, p) => s + (p.kcal ?? 0));

      expect(todaySum, 2000);
      expect(res['rebalancedTodayCount'], 2);
      // Món đã ăn sáng phải giữ nguyên 500 kcal
      expect(updated.firstWhere((p) => p.id == 'b1').kcal, 500);
    });

    test('CookingVoiceParser supports step count, first/last step, batch jump, finish, log meal, and dismiss', () {
      expect(CookingVoiceParser.parse('trợ lý có bao nhiêu bước').action, CookingVoiceAction.countSteps);
      expect(CookingVoiceParser.parse('trợ lý đến bước cuối cùng').action, CookingVoiceAction.goToLastStep);
      expect(CookingVoiceParser.parse('trợ lý về bước ban đầu').action, CookingVoiceAction.goToFirstStep);

      final batchCmd = CookingVoiceParser.parse('trợ lý đến mẻ thứ 3');
      expect(batchCmd.action, CookingVoiceAction.goToBatch);
      expect(batchCmd.stepNumber, 3);

      expect(CookingVoiceParser.parse('trợ lý đã nấu xong').action, CookingVoiceAction.finishCooking);
      expect(CookingVoiceParser.parse('trợ lý đã hoàn thành').action, CookingVoiceAction.finishCooking);

      final logBreakfast = CookingVoiceParser.parse('trợ lý thêm vào nhật ký bữa sáng');
      expect(logBreakfast.action, CookingVoiceAction.logCompletedMeal);
      expect(logBreakfast.cleanedText, 'breakfast');

      final logSnack = CookingVoiceParser.parse('trợ lý thêm vào nhật ký ăn vặt');
      expect(logSnack.action, CookingVoiceAction.logCompletedMeal);
      expect(logSnack.cleanedText, 'snack');

      expect(CookingVoiceParser.parse('trợ lý bỏ qua').action, CookingVoiceAction.dismissCompletionDialog);
    });
  });
}
