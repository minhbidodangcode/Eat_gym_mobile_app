import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'notification_service.dart';

class MealPlan {
  final String id;
  final String name;
  final int servings;
  final String mealType;
  final DateTime prepDate;
  final DateTime? thawAt;
  final bool storedFrozen;
  final String? batchId;
  final String? dayName;
  final String? dateStr;
  final int? kcal;
  final int? protein;
  final int? carbs;
  final int? fat;
  final String? cookType;
  final String? notes;
  final String? workoutType;
  final String? workoutFocus;
  final String? carbLevel;
  final String? dishRole;
  final bool isCompleted;

  const MealPlan({
    required this.id,
    required this.name,
    required this.servings,
    required this.mealType,
    required this.prepDate,
    required this.storedFrozen,
    this.thawAt,
    this.batchId,
    this.dayName,
    this.dateStr,
    this.kcal,
    this.protein,
    this.carbs,
    this.fat,
    this.cookType,
    this.notes,
    this.workoutType,
    this.workoutFocus,
    this.carbLevel,
    this.dishRole,
    this.isCompleted = false,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'servings': servings,
    'mealType': mealType,
    'prepDate': prepDate.toIso8601String(),
    'thawAt': thawAt?.toIso8601String(),
    'storedFrozen': storedFrozen,
    'batchId': batchId,
    'dayName': dayName,
    'dateStr': dateStr,
    'kcal': kcal,
    'protein': protein,
    'carbs': carbs,
    'fat': fat,
    'cookType': cookType,
    'notes': notes,
    'workoutType': workoutType,
    'workoutFocus': workoutFocus,
    'carbLevel': carbLevel,
    'dishRole': dishRole,
    'isCompleted': isCompleted,
  };

  factory MealPlan.fromJson(Map<String, dynamic> json) => MealPlan(
    id: json['id'].toString(),
    name: json['name'].toString(),
    servings: (json['servings'] as num?)?.toInt() ?? 1,
    mealType: json['mealType']?.toString() ?? 'lunch',
    prepDate: DateTime.parse(json['prepDate'].toString()),
    thawAt: json['thawAt'] == null ? null : DateTime.tryParse(json['thawAt'].toString()),
    storedFrozen: json['storedFrozen'] == true,
    batchId: json['batchId']?.toString(),
    dayName: json['dayName']?.toString(),
    dateStr: json['dateStr']?.toString(),
    kcal: (json['kcal'] as num?)?.toInt(),
    protein: (json['protein'] as num?)?.toInt(),
    carbs: (json['carbs'] as num?)?.toInt(),
    fat: (json['fat'] as num?)?.toInt(),
    cookType: json['cookType']?.toString(),
    notes: json['notes']?.toString(),
    workoutType: json['workoutType']?.toString(),
    workoutFocus: json['workoutFocus']?.toString(),
    carbLevel: json['carbLevel']?.toString(),
    dishRole: json['dishRole']?.toString(),
    isCompleted: json['isCompleted'] == true,
  );

  MealPlan copyWith({
    String? id,
    String? name,
    int? servings,
    String? mealType,
    DateTime? prepDate,
    DateTime? thawAt,
    bool? storedFrozen,
    String? batchId,
    String? dayName,
    String? dateStr,
    int? kcal,
    int? protein,
    int? carbs,
    int? fat,
    String? cookType,
    String? notes,
    String? workoutType,
    String? workoutFocus,
    String? carbLevel,
    String? dishRole,
    bool? isCompleted,
  }) {
    return MealPlan(
      id: id ?? this.id,
      name: name ?? this.name,
      servings: servings ?? this.servings,
      mealType: mealType ?? this.mealType,
      prepDate: prepDate ?? this.prepDate,
      thawAt: thawAt ?? this.thawAt,
      storedFrozen: storedFrozen ?? this.storedFrozen,
      batchId: batchId ?? this.batchId,
      dayName: dayName ?? this.dayName,
      dateStr: dateStr ?? this.dateStr,
      kcal: kcal ?? this.kcal,
      protein: protein ?? this.protein,
      carbs: carbs ?? this.carbs,
      fat: fat ?? this.fat,
      cookType: cookType ?? this.cookType,
      notes: notes ?? this.notes,
      workoutType: workoutType ?? this.workoutType,
      workoutFocus: workoutFocus ?? this.workoutFocus,
      carbLevel: carbLevel ?? this.carbLevel,
      dishRole: dishRole ?? this.dishRole,
      isCompleted: isCompleted ?? this.isCompleted,
    );
  }
}

class MealPlanService {
  static const _storageKey = 'meal_prep_plans_v1';
  static final ValueNotifier<int> plansVersion = ValueNotifier<int>(0);

  static Future<List<MealPlan>> loadPlans() async {
    final prefs = await SharedPreferences.getInstance();
    final source = prefs.getString(_storageKey);
    if (source == null) return [];
    try {
      final decoded = jsonDecode(source) as List;
      final allPlans = decoded.map((item) => MealPlan.fromJson(Map<String, dynamic>.from(item))).toList();
      final now = DateTime.now();
      final todayStart = DateTime(now.year, now.month, now.day);

      // Lọc bỏ toàn bộ lịch ăn thuộc các ngày cũ (trước 00:00 hôm nay)
      final activePlans = allPlans.where((p) {
        final planDay = DateTime(p.prepDate.year, p.prepDate.month, p.prepDate.day);
        return !planDay.isBefore(todayStart);
      }).toList();

      if (activePlans.length != allPlans.length) {
        await prefs.setString(_storageKey, jsonEncode(activePlans.map((item) => item.toJson()).toList()));
      }

      activePlans.sort((a, b) {
        final dayA = DateTime(a.prepDate.year, a.prepDate.month, a.prepDate.day);
        final dayB = DateTime(b.prepDate.year, b.prepDate.month, b.prepDate.day);
        final dayCmp = dayA.compareTo(dayB);
        if (dayCmp != 0) return dayCmp;
        return (a.thawAt ?? a.prepDate).compareTo(b.thawAt ?? b.prepDate);
      });
      return activePlans;
    } catch (_) {
      return [];
    }
  }

  static Future<void> savePlan(MealPlan plan) async {
    final plans = await loadPlans();
    plans.removeWhere((item) => item.id == plan.id);
    plans.add(plan);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_storageKey, jsonEncode(plans.map((item) => item.toJson()).toList()));
    plansVersion.value++;
    if (plan.storedFrozen && plan.thawAt != null && plan.thawAt!.isAfter(DateTime.now())) {
      try {
        await NotificationService().scheduleThawReminder(
          id: plan.id.hashCode & 0x7fffffff,
          thawAt: plan.thawAt!,
          mealName: plan.name,
        );
      } catch (_) {}
    }
  }

  static Future<void> savePlans(List<MealPlan> newPlans) async {
    final plans = await loadPlans();
    for (final plan in newPlans) {
      plans.removeWhere((item) =>
          item.id == plan.id ||
          (item.prepDate.year == plan.prepDate.year &&
           item.prepDate.month == plan.prepDate.month &&
           item.prepDate.day == plan.prepDate.day &&
           item.mealType.toLowerCase() == plan.mealType.toLowerCase() &&
           item.name.toLowerCase() == plan.name.toLowerCase()));
      plans.add(plan);
    }
    // LƯU VÀO BỘ NHỚ TRƯỚC TIÊN để lỗi thông báo (nếu có) không bao giờ chặn việc lưu lịch!
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_storageKey, jsonEncode(plans.map((item) => item.toJson()).toList()));
    plansVersion.value++;

    // Lên lịch nhắc rã đông an toàn (tối đa 1 thông báo / ngày, bọc try/catch riêng)
    final scheduledDays = <String>{};
    for (final plan in newPlans) {
      if (plan.storedFrozen && plan.thawAt != null && plan.thawAt!.isAfter(DateTime.now())) {
        final dayKey = '${plan.prepDate.year}-${plan.prepDate.month}-${plan.prepDate.day}';
        if (!scheduledDays.add(dayKey)) continue;
        try {
          await NotificationService().scheduleThawReminder(
            id: dayKey.hashCode & 0x7fffffff,
            thawAt: plan.thawAt!,
            mealName: plan.name,
          );
        } catch (_) {}
      }
    }
  }

  static Future<void> overwriteAllPlans(List<MealPlan> allPlans) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_storageKey, jsonEncode(allPlans.map((item) => item.toJson()).toList()));
    plansVersion.value++;
  }

  /// Thêm món mới vào một ngày và TỰ ĐỘNG CÂN ĐỐI lại calo các món chưa ăn trong ngày đó
  /// (cùng các ngày sau nếu phần dư vượt ngưỡng) để tổng calo ngày giữ đúng chuẩn [targetDailyKcal].
  static Map<String, dynamic> insertPlanAndRebalance({
    required List<MealPlan> existingPlans,
    required MealPlan newPlan,
    required int targetDailyKcal,
  }) {
    final int dailyGoal = targetDailyKcal > 0 ? targetDailyKcal : 2000;
    final targetDay = DateTime(newPlan.prepDate.year, newPlan.prepDate.month, newPlan.prepDate.day);

    final List<MealPlan> updated = List<MealPlan>.from(existingPlans);

    bool isSameDay(DateTime a, DateTime b) =>
        a.year == b.year && a.month == b.month && a.day == b.day;

    int eatenKcal = 0;
    final List<int> todayUncompletedIndices = [];
    int oldTodayUncompletedKcal = 0;

    for (int i = 0; i < updated.length; i++) {
      final p = updated[i];
      if (!isSameDay(p.prepDate, targetDay)) continue;
      if (p.isCompleted) {
        eatenKcal += (p.kcal ?? 0);
      } else {
        todayUncompletedIndices.add(i);
        oldTodayUncompletedKcal += (p.kcal ?? 0);
      }
    }

    final int newKcal = newPlan.kcal ?? 0;
    int rebalancedTodayCount = 0;
    int overflowKcal = 0;

    if (todayUncompletedIndices.isNotEmpty && oldTodayUncompletedKcal > 0) {
      final int allowedForRemaining = dailyGoal - eatenKcal - newKcal;
      double scale = allowedForRemaining / oldTodayUncompletedKcal;

      // Nếu thêm món mới quá lớn khiến tổng các món còn lại phải cắt dưới 45% -> cắt về 45% và đẩy phần dư sang các ngày sau
      if (scale < 0.45) {
        scale = 0.45;
      } else if (scale > 1.35) {
        scale = 1.35;
      }

      int newTodayUncompletedSum = 0;
      for (int idxPos = 0; idxPos < todayUncompletedIndices.length; idxPos++) {
        final i = todayUncompletedIndices[idxPos];
        final orig = updated[i];
        final origKcal = orig.kcal ?? 0;
        int scaledKcal = (origKcal * scale).round();

        // Khử sai số làm tròn ở món cuối nếu nằm trong biên hợp lý
        if (idxPos == todayUncompletedIndices.length - 1 &&
            allowedForRemaining >= (oldTodayUncompletedKcal * 0.45).round() &&
            allowedForRemaining <= (oldTodayUncompletedKcal * 1.35).round()) {
          final exactLast = allowedForRemaining - newTodayUncompletedSum;
          if (exactLast > 0) scaledKcal = exactLast;
        }
        scaledKcal = scaledKcal < 30 ? 30 : scaledKcal;
        newTodayUncompletedSum += scaledKcal;

        final ratio = origKcal > 0 ? (scaledKcal / origKcal) : scale;
        final baseNote = (orig.notes ?? '').replaceAll(RegExp(r'\s*•\s*Tự cân đối[^•]*'), '').trim();
        final newNote = baseNote.isEmpty
            ? 'Tự cân đối giữ chuẩn $dailyGoal kcal'
            : '$baseNote • Tự cân đối giữ chuẩn $dailyGoal kcal';

        updated[i] = orig.copyWith(
          kcal: scaledKcal,
          protein: orig.protein != null ? (orig.protein! * ratio).round() : null,
          carbs: orig.carbs != null ? (orig.carbs! * ratio).round() : null,
          fat: orig.fat != null ? (orig.fat! * ratio).round() : null,
          notes: newNote,
        );
        rebalancedTodayCount++;
      }

      final int totalTodayAfter = eatenKcal + newKcal + newTodayUncompletedSum;
      if (totalTodayAfter > dailyGoal + 50) {
        overflowKcal = totalTodayAfter - dailyGoal;
      }
    } else if (eatenKcal + newKcal > dailyGoal + 50) {
      overflowKcal = (eatenKcal + newKcal) - dailyGoal;
    }

    // Nếu hôm nay vượt chuẩn dù đã thu nhỏ món chưa ăn -> bù trừ sang các ngày sau (chưa ăn)
    int rebalancedFutureDaysCount = 0;
    if (overflowKcal > 50) {
      final Map<String, List<int>> futureDayIndices = {};
      for (int i = 0; i < updated.length; i++) {
        final p = updated[i];
        final pDay = DateTime(p.prepDate.year, p.prepDate.month, p.prepDate.day);
        if (pDay.isAfter(targetDay) && !p.isCompleted && (p.kcal ?? 0) > 0) {
          final k = '${pDay.year}-${pDay.month}-${pDay.day}';
          futureDayIndices.putIfAbsent(k, () => []).add(i);
        }
      }

      if (futureDayIndices.isNotEmpty) {
        final futureKeys = futureDayIndices.keys.toList()..sort();
        final int daysToSpread = futureKeys.length > 2 ? 2 : futureKeys.length;
        final int deductPerDay = (overflowKcal / daysToSpread).round();

        for (int d = 0; d < daysToSpread; d++) {
          final indices = futureDayIndices[futureKeys[d]]!;
          final int dayTotal = indices.fold<int>(0, (s, i) => s + (updated[i].kcal ?? 0));
          if (dayTotal <= 0) continue;
          final double futureScale = ((dayTotal - deductPerDay) / dayTotal).clamp(0.65, 1.0);
          if (futureScale >= 0.99) continue;
          rebalancedFutureDaysCount++;

          for (final i in indices) {
            final orig = updated[i];
            final baseNote = (orig.notes ?? '').replaceAll(RegExp(r'\s*•\s*Bù trừ[^•]*'), '').trim();
            updated[i] = orig.copyWith(
              kcal: ((orig.kcal ?? 0) * futureScale).round(),
              protein: orig.protein != null ? (orig.protein! * futureScale).round() : null,
              carbs: orig.carbs != null ? (orig.carbs! * futureScale).round() : null,
              fat: orig.fat != null ? (orig.fat! * futureScale).round() : null,
              notes: baseNote.isEmpty ? 'Bù trừ calo từ ngày trước' : '$baseNote • Bù trừ calo từ ngày trước',
            );
          }
        }
      }
    }

    updated.add(newPlan);

    return {
      'plans': updated,
      'dailyGoal': dailyGoal,
      'rebalancedTodayCount': rebalancedTodayCount,
      'rebalancedFutureDaysCount': rebalancedFutureDaysCount,
      'overflowKcal': overflowKcal,
    };
  }

  static Future<void> deletePlan(MealPlan plan) async {
    final plans = await loadPlans();
    plans.removeWhere((item) => item.id == plan.id);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_storageKey, jsonEncode(plans.map((item) => item.toJson()).toList()));
    await NotificationService().cancelReminder(plan.id.hashCode & 0x7fffffff);
  }

  static Future<void> clearAllPlans() async {
    final plans = await loadPlans();
    for (final plan in plans) {
      await NotificationService().cancelReminder(plan.id.hashCode & 0x7fffffff);
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_storageKey);
  }
}
