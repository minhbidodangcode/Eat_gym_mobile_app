import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/api_service.dart';
import '../services/ai/ingredient_normalizer.dart';
import '../services/meal_plan_service.dart';
import '../services/recipe_bookmark_service.dart';
import '../theme/app_theme.dart';
import '../widgets/app_motion.dart';
import '../widgets/app_skeleton.dart';
import '../widgets/app_state_view.dart';
import 'cooking_timer_screen.dart';
import 'meal_prep_batch_cook_screen.dart';
import 'nutrigym_chatbot_screen.dart';
import 'smart_fridge_screen.dart';

class MealPrepScreen extends StatefulWidget {
  const MealPrepScreen({super.key});

  @override
  State<MealPrepScreen> createState() => _MealPrepScreenState();
}

class _MealPrepScreenState extends State<MealPrepScreen> with WidgetsBindingObserver {
  List<MealPlan> _plans = [];
  bool _loading = true;
  String? _errorMessage;
  double? _tdee;
  String? _selectedDayKey; // null => tự chọn ngày đầu tiên; '__ALL__' => xem tất cả các ngày
  Map<String, dynamic>? _pendingBatchTask;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    MealPlanService.plansVersion.addListener(_onPlansVersionChanged);
    _load();
  }

  void _onPlansVersionChanged() {
    if (mounted) _load();
  }

  @override
  void dispose() {
    MealPlanService.plansVersion.removeListener(_onPlansVersionChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _load(showSkeleton: false);
    }
  }

  Future<void> _load({bool showSkeleton = false}) async {
    final shouldShowSkeleton = showSkeleton || (_plans.isEmpty && _loading);
    setState(() {
      if (shouldShowSkeleton) _loading = true;
      _errorMessage = null;
    });
    try {
      final values = await Future.wait<dynamic>([
        MealPlanService.loadPlans(),
        ApiService.getProfile(),
        RecipeBookmarkService.instance.ensureLoaded(),
        MealPrepBatchCookScreen.loadPendingBatchTask(),
      ]);
      if (!mounted) return;
      setState(() {
        _plans = List<MealPlan>.from(values[0]);
        _tdee = (values[1]?['tdeeKcal'] as num?)?.toDouble() ?? 2200;
        _pendingBatchTask = values[3] is Map
            ? Map<String, dynamic>.from(values[3] as Map)
            : null;
      });
    } catch (_) {
      try {
        final plans = await MealPlanService.loadPlans();
        if (mounted) {
          setState(() {
            _plans = plans;
          });
        }
      } catch (_) {
        if (mounted) {
          setState(() {
            _errorMessage =
                'Không thể tải lịch ăn. Vui lòng kiểm tra kết nối và thử lại.';
          });
        }
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openChatbot() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const NutriGymChatbotScreen()),
    );
    if (mounted) {
      _load();
    }
  }

  Future<void> _deleteMeal(MealPlan plan) async {
    await MealPlanService.deletePlan(plan);
    if (mounted) {
      setState(() => _plans.removeWhere((p) => p.id == plan.id));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Đã xóa món "${plan.name}" khỏi lịch.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _confirmClearAll() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Xóa toàn bộ thực đơn?'),
        content: const Text('Bạn có chắc chắn muốn xóa toàn bộ lịch ăn và hủy tất cả thông báo nhắc rã đông không?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('HỦY'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.fire),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('XÓA HẾT', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await MealPlanService.clearAllPlans();
      await MealPrepBatchCookScreen.clearPendingBatchTask();
      if (mounted) {
        setState(() {
          _plans.clear();
          _pendingBatchTask = null;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Đã làm trống lịch ăn thành công.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  static String _getWeekdayName(int weekday) {
    switch (weekday) {
      case 1: return 'Thứ 2';
      case 2: return 'Thứ 3';
      case 3: return 'Thứ 4';
      case 4: return 'Thứ 5';
      case 5: return 'Thứ 6';
      case 6: return 'Thứ 7';
      case 7: return 'Chủ nhật';
      default: return 'Thứ $weekday';
    }
  }

  static String _getShortWeekday(int weekday) {
    switch (weekday) {
      case 1: return 'T2';
      case 2: return 'T3';
      case 3: return 'T4';
      case 4: return 'T5';
      case 5: return 'T6';
      case 6: return 'T7';
      case 7: return 'CN';
      default: return 'T$weekday';
    }
  }

  Map<String, List<MealPlan>> _groupPlansByDay() {
    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    final Map<String, List<MealPlan>> groups = {};
    for (final plan in _plans) {
      final planDay = DateTime(plan.prepDate.year, plan.prepDate.month, plan.prepDate.day);
      if (planDay.isBefore(todayStart)) continue;
      final weekdayStr = _getWeekdayName(plan.prepDate.weekday);
      final dateFormatted = '${plan.prepDate.day.toString().padLeft(2, '0')}/${plan.prepDate.month.toString().padLeft(2, '0')}';
      final isToday = planDay == todayStart;
      final key = isToday ? '$weekdayStr ($dateFormatted) • Hôm nay' : '$weekdayStr ($dateFormatted)';
      groups.putIfAbsent(key, () => []).add(plan);
    }

    final order = {'breakfast': 0, 'sáng': 0, 'lunch': 1, 'trưa': 1, 'dinner': 2, 'tối': 2, 'snack': 3, 'phụ': 3};
    for (final dayMeals in groups.values) {
      dayMeals.sort((a, b) {
        int orderA = 99;
        int orderB = 99;
        order.forEach((k, v) {
          if (a.mealType.toLowerCase().contains(k)) orderA = v;
          if (b.mealType.toLowerCase().contains(k)) orderB = v;
        });
        return orderA.compareTo(orderB);
      });
    }

    return groups;
  }

  String _formatDateTime(DateTime time) =>
      '${time.day.toString().padLeft(2, '0')}/${time.month.toString().padLeft(2, '0')} lúc ${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';

  String _normalizeMealTypeKey(String value) {
    final v = value.toLowerCase();
    if (v.contains('sáng') || v == 'breakfast') return 'breakfast';
    if (v.contains('trưa') || v == 'lunch') return 'lunch';
    if (v.contains('tối') || v == 'dinner') return 'dinner';
    if (v.contains('phụ') || v == 'snack') return 'snack';
    return value;
  }

  String _mealLabel(String value) {
    final v = value.toLowerCase();
    if (v.contains('sáng') || v == 'breakfast') return 'Bữa sáng';
    if (v.contains('trưa') || v == 'lunch') return 'Bữa trưa';
    if (v.contains('tối') || v == 'dinner') return 'Bữa tối';
    if (v.contains('phụ') || v == 'snack') return 'Bữa phụ';
    return value;
  }

  Color _mealColor(String value) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final v = value.toLowerCase();
    if (v.contains('sáng') || v == 'breakfast') {
      return isDark ? AppColorsDark.mealBreakfast : AppColors.mealBreakfast;
    }
    if (v.contains('trưa') || v == 'lunch') {
      return isDark ? AppColorsDark.mealLunch : AppColors.mealLunch;
    }
    if (v.contains('tối') || v == 'dinner') {
      return isDark ? AppColorsDark.mealDinner : AppColors.mealDinner;
    }
    if (v.contains('phụ') || v == 'snack') {
      return isDark ? AppColorsDark.mealSnack : AppColors.mealSnack;
    }
    return isDark ? AppColorsDark.success : AppColors.success;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final primaryColor = scheme.primary;
    final onPrimaryColor = scheme.onPrimary;
    final cardColor = scheme.surface;
    final borderColor = scheme.outline;
    final textColor = scheme.onSurface;
    final subTextColor = scheme.onSurfaceVariant;

    final groupedPlans = _groupPlansByDay();

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () {
        FocusManager.instance.primaryFocus?.unfocus();
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Lịch Ăn & Meal Prep AI'),
          backgroundColor: theme.scaffoldBackgroundColor,
          leading: Navigator.canPop(context)
              ? IconButton(
                  tooltip: 'Quay lại',
                  icon: Icon(
                    Icons.arrow_back_ios_new_rounded,
                    size: 18,
                    color: textColor,
                  ),
                  onPressed: () => Navigator.pop(context),
                )
              : null,
          actions: [
            IconButton(
              icon: Icon(Icons.refresh_rounded, color: textColor),
              tooltip: 'Tải lại lịch',
              onPressed: () => _load(showSkeleton: false),
            ),
            if (_plans.isNotEmpty)
              IconButton(
                icon: Icon(Icons.delete_sweep_outlined, color: scheme.error),
                tooltip: 'Xóa toàn bộ lịch',
                onPressed: _confirmClearAll,
              ),
          ],
        ),
        body: _loading
            ? const AppCardSkeletonList(itemCount: 3, showHeaderBanner: true)
            : _errorMessage != null
                ? AppErrorStateView(
                    title: 'Không tải được lịch ăn',
                    message: _errorMessage!,
                    onRetry: () => _load(showSkeleton: true),
                  )
                : RefreshIndicator(
                    onRefresh: () => _load(showSkeleton: false),
                    notificationPredicate: (notification) =>
                        notification.depth == 0 && notification.metrics.axis == Axis.vertical,
                    color: primaryColor,
                    child: AppEntrance(
                      child: SingleChildScrollView(
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                physics: const AlwaysScrollableScrollPhysics(parent: ClampingScrollPhysics()),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Tiêu đề & Tổng kết lịch
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'KẾ HOẠCH BỮA ĂN CHI TIẾT',
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.8,
                            color: primaryColor,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: primaryColor.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            '${_plans.length} món ăn',
                            style: TextStyle(color: primaryColor, fontSize: 11.5, fontWeight: FontWeight.bold),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),

                    // Trạng thái nếu rỗng
                    if (_plans.isEmpty)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 20),
                        decoration: BoxDecoration(
                          color: cardColor,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: borderColor),
                        ),
                        child: Column(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: primaryColor.withValues(alpha: 0.1),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(Icons.calendar_today_rounded, size: 40, color: primaryColor),
                            ),
                            const SizedBox(height: 14),
                            Text(
                              'Chưa có thực đơn nào trong lịch',
                              style: GoogleFonts.inter(color: textColor, fontWeight: FontWeight.bold, fontSize: 15),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Hãy mở Chatbot AI để tạo thực đơn theo những nguyên liệu có sẵn trong tủ lạnh hoặc theo mục tiêu tăng cơ giảm mỡ!',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: subTextColor, fontSize: 12.5, height: 1.4),
                            ),
                            const SizedBox(height: 18),
                            ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: primaryColor,
                                foregroundColor: onPrimaryColor,
                                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                              ),
                              onPressed: _openChatbot,
                              icon: Icon(Icons.auto_awesome, size: 18, color: onPrimaryColor),
                              label: Text(
                                'Tạo Thực Đơn Cùng AI Ngay',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                  color: onPrimaryColor,
                                ),
                              ),
                            ),
                          ],
                        ),
                      )
                    else ...[
                      // Thanh chọn ngày trong tuần theo hàng ngang (không cần vuốt dài xuống dưới)
                      Builder(
                        builder: (context) {
                          final dayKeys = groupedPlans.keys.toList();
                          final activeKey = (_selectedDayKey == '__ALL__' ||
                                  (_selectedDayKey != null && groupedPlans.containsKey(_selectedDayKey)))
                              ? _selectedDayKey!
                              : dayKeys.first;

                          return Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: SizedBox(
                              height: 68,
                              child: ListView.separated(
                                scrollDirection: Axis.horizontal,
                                itemCount: dayKeys.length + 1,
                                separatorBuilder: (_, __) => const SizedBox(width: 8),
                                itemBuilder: (ctx, idx) {
                                  // Chip cuối: Xem tất cả các ngày
                                  if (idx == dayKeys.length) {
                                    final isSelected = activeKey == '__ALL__';
                                    return GestureDetector(
                                      onTap: () => setState(() => _selectedDayKey = '__ALL__'),
                                      child: AnimatedContainer(
                                        duration: const Duration(milliseconds: 180),
                                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                                        decoration: BoxDecoration(
                                          color: isSelected ? primaryColor : cardColor,
                                          borderRadius: BorderRadius.circular(14),
                                          border: Border.all(
                                            color: isSelected ? primaryColor : borderColor,
                                            width: isSelected ? 1.5 : 1,
                                          ),
                                        ),
                                        child: Column(
                                          mainAxisAlignment: MainAxisAlignment.center,
                                          children: [
                                            Text(
                                              'Tất cả',
                                              style: GoogleFonts.inter(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w700,
                                                color: isSelected ? onPrimaryColor : textColor,
                                              ),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              '${dayKeys.length} ngày',
                                              style: TextStyle(
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w600,
                                                color: isSelected
                                                    ? onPrimaryColor.withValues(alpha: 0.85)
                                                    : subTextColor,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    );
                                  }

                                  final key = dayKeys[idx];
                                  final meals = groupedPlans[key]!;
                                  final firstDate = meals.first.prepDate;
                                  final shortDay = _getShortWeekday(firstDate.weekday);
                                  final dateStr =
                                      '${firstDate.day.toString().padLeft(2, '0')}/${firstDate.month.toString().padLeft(2, '0')}';
                                  final isToday = key.contains('Hôm nay');
                                  final isSelected = activeKey == key;

                                  return GestureDetector(
                                    onTap: () => setState(() => _selectedDayKey = key),
                                    child: AnimatedContainer(
                                      duration: const Duration(milliseconds: 180),
                                      width: 70,
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                                      decoration: BoxDecoration(
                                        color: isSelected ? primaryColor : cardColor,
                                        borderRadius: BorderRadius.circular(14),
                                        border: Border.all(
                                          color: isSelected
                                              ? primaryColor
                                              : (isToday ? primaryColor.withValues(alpha: 0.5) : borderColor),
                                          width: isSelected ? 1.5 : 1,
                                        ),
                                        boxShadow: isSelected
                                            ? [
                                                BoxShadow(
                                                  color: primaryColor.withValues(alpha: 0.22),
                                                  blurRadius: 8,
                                                  offset: const Offset(0, 3),
                                                ),
                                              ]
                                            : null,
                                      ),
                                      child: Column(
                                        mainAxisAlignment: MainAxisAlignment.center,
                                        children: [
                                          Row(
                                            mainAxisAlignment: MainAxisAlignment.center,
                                            children: [
                                              Text(
                                                shortDay,
                                                style: GoogleFonts.inter(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w700,
                                                  color: isSelected
                                                      ? onPrimaryColor.withValues(alpha: 0.9)
                                                      : subTextColor,
                                                ),
                                              ),
                                              if (isToday) ...[
                                                const SizedBox(width: 3),
                                                Container(
                                                  width: 5,
                                                  height: 5,
                                                  decoration: BoxDecoration(
                                                    color: isSelected ? onPrimaryColor : AppColors.success,
                                                    shape: BoxShape.circle,
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            dateStr,
                                            style: GoogleFonts.inter(
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w800,
                                              color: isSelected ? onPrimaryColor : textColor,
                                            ),
                                          ),
                                          Text(
                                            '${meals.length} món',
                                            style: TextStyle(
                                              fontSize: 9.5,
                                              fontWeight: FontWeight.w600,
                                              color: isSelected
                                                  ? onPrimaryColor.withValues(alpha: 0.8)
                                                  : subTextColor,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                          );
                        },
                      ),

                      // Danh sách các ngày đã lên lịch (lọc theo ngày đang chọn)
                      ...(() {
                        final dayKeys = groupedPlans.keys.toList();
                        final activeKey = (_selectedDayKey == '__ALL__' ||
                                (_selectedDayKey != null && groupedPlans.containsKey(_selectedDayKey)))
                            ? _selectedDayKey!
                            : dayKeys.first;
                        return activeKey == '__ALL__'
                            ? groupedPlans.entries
                            : groupedPlans.entries.where((e) => e.key == activeKey);
                      })().map((entry) {
                        final dayTitle = entry.key;
                        final dayMeals = entry.value;

                        // Tính tổng Macros của ngày & Thông tin Carb Cycling
                        int dayKcal = 0;
                        int eatenDayKcal = 0;
                        int dayProtein = 0;
                        int dayCarbs = 0;
                        String? dayWorkoutFocus;
                        String? dayWorkoutType;
                        String? dayCarbLevel;

                        for (final m in dayMeals) {
                          dayKcal += m.kcal ?? 0;
                          if (m.isCompleted) {
                            eatenDayKcal += m.kcal ?? 0;
                          }
                          dayProtein += m.protein ?? 0;
                          dayCarbs += m.carbs ?? 0;
                          if (m.workoutFocus != null && m.workoutFocus!.isNotEmpty) {
                            dayWorkoutFocus = m.workoutFocus;
                          }
                          if (m.workoutType != null && m.workoutType!.isNotEmpty) {
                            dayWorkoutType = m.workoutType;
                          }
                          if (m.carbLevel != null && m.carbLevel!.isNotEmpty) {
                            dayCarbLevel = m.carbLevel;
                          }
                        }

                        return Container(
                          margin: const EdgeInsets.only(bottom: 16),
                          decoration: BoxDecoration(
                            color: cardColor,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: borderColor),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.02),
                                blurRadius: 6,
                                offset: const Offset(0, 2),
                              ),
                            ],
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // Header Ngày
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                decoration: BoxDecoration(
                                  color: primaryColor.withValues(alpha: 0.08),
                                  borderRadius: const BorderRadius.vertical(top: Radius.circular(15)),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Icon(Icons.event_note_rounded, size: 18, color: primaryColor),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            dayTitle,
                                            style: GoogleFonts.inter(
                                              fontWeight: FontWeight.bold,
                                              fontSize: 14,
                                              color: textColor,
                                            ),
                                          ),
                                        ),
                                        if (dayKcal > 0)
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                            decoration: BoxDecoration(
                                              color: isDark ? const Color(0xFF1E2420) : Colors.white,
                                              borderRadius: BorderRadius.circular(12),
                                              border: Border.all(color: borderColor),
                                            ),
                                            child: Text(
                                              '🔥 $dayKcal kcal • 🌾 ${dayCarbs}g C • 💪 ${dayProtein}g P',
                                              style: GoogleFonts.inter(
                                                fontSize: 11,
                                                fontWeight: FontWeight.bold,
                                                color: primaryColor,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                    // Thanh tiến độ Calo đã ăn thực tế trong ngày
                                    if (dayKcal > 0 || eatenDayKcal > 0) ...[
                                      const SizedBox(height: 8),
                                      Builder(
                                        builder: (_) {
                                          final targetTdee = (_tdee ?? 2200).round();
                                          final progressTarget = dayKcal > 0 ? dayKcal : (targetTdee > 0 ? targetTdee : 2200);
                                          final pct = (eatenDayKcal / progressTarget).clamp(0.0, 1.0);
                                          final isOver = eatenDayKcal > progressTarget + 150;
                                          final diff = eatenDayKcal - progressTarget;
                                          return Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              ClipRRect(
                                                borderRadius: BorderRadius.circular(6),
                                                child: LinearProgressIndicator(
                                                  value: pct,
                                                  minHeight: 6,
                                                  backgroundColor: borderColor.withValues(alpha: 0.45),
                                                  valueColor: AlwaysStoppedAnimation<Color>(
                                                    isOver ? Colors.deepOrange : primaryColor,
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(height: 4),
                                              Row(
                                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                                children: [
                                                  Text(
                                                    isOver
                                                        ? '⚠️ Vượt mục tiêu +$diff kcal ($eatenDayKcal / $progressTarget)'
                                                        : '🎯 Tiến độ đã ăn: $eatenDayKcal / $progressTarget kcal (${(eatenDayKcal * 100 / progressTarget).round()}%)',
                                                    style: GoogleFonts.inter(
                                                      fontSize: 10.5,
                                                      fontWeight: FontWeight.w700,
                                                      color: isOver ? Colors.deepOrange : subTextColor,
                                                    ),
                                                  ),
                                                  if (isOver)
                                                    GestureDetector(
                                                      onTap: () {
                                                        Navigator.push(
                                                          context,
                                                          MaterialPageRoute(
                                                            builder: (_) => const NutriGymChatbotScreen(startWithRebalancePrompt: true),
                                                          ),
                                                        ).then((_) {
                                                          if (mounted) _load();
                                                        });
                                                      },
                                                      child: Text(
                                                        'Bù trừ AI →',
                                                        style: GoogleFonts.inter(
                                                          fontSize: 10.5,
                                                          fontWeight: FontWeight.w800,
                                                          color: Colors.deepOrange,
                                                        ),
                                                      ),
                                                    ),
                                                ],
                                              ),
                                            ],
                                          );
                                        },
                                      ),
                                    ],
                                    if (dayTitle == groupedPlans.keys.first && _pendingBatchTask != null) ...[
                                      const SizedBox(height: 10),
                                      Builder(
                                        builder: (_) {
                                          final task = _pendingBatchTask!;
                                          final title = task['title']?.toString() ?? 'Nấu mẻ Meal Prep cấp đông';
                                          final targetDays = (task['targetDays'] as List?)?.join(', ') ?? 'các ngày tới';
                                          final servings = (task['servings'] as num?)?.toInt() ?? 1;
                                          final frozenMealsCount = (task['frozenMealsCount'] as num?)?.toInt() ?? 0;
                                          final rawIngredients = (task['ingredients'] as List? ?? [])
                                              .whereType<Map>()
                                              .map((e) => Map<String, dynamic>.from(e))
                                              .toList();
                                          return Container(
                                            padding: const EdgeInsets.all(12),
                                            decoration: BoxDecoration(
                                              gradient: LinearGradient(
                                                colors: [
                                                  const Color(0xFF00E5FF).withValues(alpha: 0.14),
                                                  const Color(0xFF0097A7).withValues(alpha: 0.06),
                                                ],
                                              ),
                                              borderRadius: BorderRadius.circular(14),
                                              border: Border.all(
                                                color: const Color(0xFF0097A7).withValues(alpha: 0.4),
                                              ),
                                            ),
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Row(
                                                  children: [
                                                    Container(
                                                      padding: const EdgeInsets.all(7),
                                                      decoration: BoxDecoration(
                                                        color: const Color(0xFF0097A7).withValues(alpha: 0.15),
                                                        borderRadius: BorderRadius.circular(10),
                                                      ),
                                                      child: const Icon(
                                                        Icons.ac_unit_rounded,
                                                        size: 18,
                                                        color: Color(0xFF00838F),
                                                      ),
                                                    ),
                                                    const SizedBox(width: 10),
                                                    Expanded(
                                                      child: Column(
                                                        crossAxisAlignment: CrossAxisAlignment.start,
                                                        children: [
                                                          Text(
                                                            '❄️ $title',
                                                            style: const TextStyle(
                                                              fontSize: 13,
                                                              fontWeight: FontWeight.w800,
                                                              color: Color(0xFF006064),
                                                            ),
                                                          ),
                                                          const SizedBox(height: 2),
                                                          Text(
                                                            'Nấu trước $frozenMealsCount món cho $targetDays ($servings phần • ${rawIngredients.length} nguyên liệu)',
                                                            style: const TextStyle(
                                                              fontSize: 11.5,
                                                              color: AppColors.onSurfaceVariant,
                                                              fontWeight: FontWeight.w500,
                                                            ),
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                                const SizedBox(height: 10),
                                                SizedBox(
                                                  width: double.infinity,
                                                  child: ElevatedButton.icon(
                                                    style: ElevatedButton.styleFrom(
                                                      backgroundColor: const Color(0xFF00838F),
                                                      foregroundColor: Colors.white,
                                                      elevation: 0,
                                                      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
                                                      shape: RoundedRectangleBorder(
                                                        borderRadius: BorderRadius.circular(10),
                                                      ),
                                                    ),
                                                    icon: const Icon(Icons.scale_rounded, size: 17),
                                                    label: const Text(
                                                      'Nấu mẻ & Quy đổi Sống ↔ Chín',
                                                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                                                    ),
                                                    onPressed: () {
                                                      Navigator.push(
                                                        context,
                                                        MaterialPageRoute(
                                                          builder: (_) => MealPrepBatchCookScreen(
                                                            initialBatchName: title,
                                                            initialServings: servings,
                                                            initialRawIngredients: rawIngredients,
                                                          ),
                                                        ),
                                                      );
                                                    },
                                                  ),
                                                ),
                                              ],
                                            ),
                                          );
                                        },
                                      ),
                                    ],
                                    if (dayWorkoutFocus != null || dayCarbLevel != null) ...[
                                      const SizedBox(height: 6),
                                      Row(
                                        children: [
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: (dayWorkoutType == 'heavy'
                                                      ? AppColors.error
                                                      : (dayWorkoutType == 'rest'
                                                          ? AppColors.success
                                                          : AppColors.macroFat))
                                                  .withValues(alpha: 0.16),
                                              borderRadius: BorderRadius.circular(4),
                                            ),
                                            child: Text(
                                              dayWorkoutType == 'heavy'
                                                  ? '🔥 High Carb (Tập nặng)'
                                                  : (dayWorkoutType == 'rest'
                                                      ? '🌿 Low Carb (Nghỉ ngơi)'
                                                      : '⚡ Moderate Carb (Tập nhẹ)'),
                                              style: GoogleFonts.inter(
                                                fontSize: 10,
                                                fontWeight: FontWeight.bold,
                                                color: dayWorkoutType == 'heavy'
                                                    ? AppColors.error
                                                    : (dayWorkoutType == 'rest'
                                                        ? AppColors.success
                                                        : AppColors.macroFat),
                                              ),
                                            ),
                                          ),
                                          if (dayWorkoutFocus != null) ...[
                                            const SizedBox(width: 8),
                                            Expanded(
                                              child: Text(
                                                dayWorkoutFocus,
                                                style: GoogleFonts.inter(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w600,
                                                  color: subTextColor,
                                                ),
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ],
                                  ],
                                ),
                              ),

                              // Danh sách các bữa trong ngày (gom nhóm 1-3 món / bữa)
                              Padding(
                                padding: const EdgeInsets.all(12),
                                child: Column(
                                  children: (() {
                                    final Map<String, List<MealPlan>> mealGroups = {};
                                    for (final p in dayMeals) {
                                      final normType = _normalizeMealTypeKey(p.mealType);
                                      mealGroups.putIfAbsent(normType, () => []).add(p);
                                    }
                                    return mealGroups.entries.map((mealEntry) {
                                      final slotType = mealEntry.key;
                                      final slotPlans = mealEntry.value;
                                      final mealColor = _mealColor(slotType);
                                      final slotKcal = slotPlans.fold<int>(0, (s, p) => s + (p.kcal ?? 0));
                                      final slotPro = slotPlans.fold<int>(0, (s, p) => s + (p.protein ?? 0));
                                      final templatePlan = slotPlans.first;

                                      return Container(
                                        margin: const EdgeInsets.only(bottom: 12),
                                        padding: const EdgeInsets.all(10),
                                        decoration: BoxDecoration(
                                          color: isDark ? const Color(0xFF171E1B) : const Color(0xFFF8FAFC),
                                          borderRadius: BorderRadius.circular(14),
                                          border: Border.all(color: borderColor),
                                        ),
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            // Header từng bữa + nút + Thêm món
                                            Row(
                                              children: [
                                                Container(
                                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                                  decoration: BoxDecoration(
                                                    color: mealColor.withValues(alpha: 0.16),
                                                    borderRadius: BorderRadius.circular(6),
                                                  ),
                                                  child: Text(
                                                    '${_mealLabel(slotType)} • ${slotPlans.length} món',
                                                    style: GoogleFonts.inter(
                                                      fontSize: 11,
                                                      fontWeight: FontWeight.w800,
                                                      color: mealColor,
                                                    ),
                                                  ),
                                                ),
                                                const SizedBox(width: 8),
                                                if (slotKcal > 0)
                                                  Expanded(
                                                    child: Text(
                                                      '🔥 $slotKcal kcal • 💪 ${slotPro}g P',
                                                      style: GoogleFonts.inter(
                                                        fontSize: 11,
                                                        fontWeight: FontWeight.w600,
                                                        color: subTextColor,
                                                      ),
                                                      overflow: TextOverflow.ellipsis,
                                                    ),
                                                  )
                                                else
                                                  const Spacer(),
                                                InkWell(
                                                  onTap: () => _showAddDishToMealSheet(templatePlan),
                                                  borderRadius: BorderRadius.circular(8),
                                                  child: Container(
                                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                                    decoration: BoxDecoration(
                                                      color: primaryColor.withValues(alpha: 0.12),
                                                      borderRadius: BorderRadius.circular(8),
                                                    ),
                                                    child: Row(
                                                      mainAxisSize: MainAxisSize.min,
                                                      children: [
                                                        Icon(Icons.add_rounded, size: 14, color: primaryColor),
                                                        const SizedBox(width: 2),
                                                        Text(
                                                          'Thêm món',
                                                          style: GoogleFonts.inter(
                                                            fontSize: 10.5,
                                                            fontWeight: FontWeight.w700,
                                                            color: primaryColor,
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 8),
                                            // Danh sách từng món trong bữa
                                            ...slotPlans.map((plan) {
                                              final isFrozen = plan.storedFrozen;
                                              return InkWell(
                                                onTap: () => _showMealInteractionSheet(plan),
                                                borderRadius: BorderRadius.circular(10),
                                                child: Container(
                                                  margin: const EdgeInsets.only(bottom: 6),
                                                  padding: const EdgeInsets.all(10),
                                                  decoration: BoxDecoration(
                                                    color: plan.isCompleted
                                                        ? AppColors.primary.withValues(alpha: isDark ? 0.14 : 0.08)
                                                        : cardColor,
                                                    borderRadius: BorderRadius.circular(10),
                                                    border: Border.all(
                                                      color: plan.isCompleted
                                                          ? AppColors.primary.withValues(alpha: 0.45)
                                                          : borderColor.withValues(alpha: 0.7),
                                                    ),
                                                  ),
                                                  child: Row(
                                                    crossAxisAlignment: CrossAxisAlignment.start,
                                                    children: [
                                                      Container(
                                                        width: 34,
                                                        height: 34,
                                                        decoration: BoxDecoration(
                                                          color: (isFrozen ? const Color(0xFF00E5FF) : mealColor).withValues(alpha: 0.14),
                                                          shape: BoxShape.circle,
                                                        ),
                                                        child: Icon(
                                                          isFrozen ? Icons.ac_unit_rounded : Icons.restaurant_rounded,
                                                          color: isFrozen ? const Color(0xFF0097A7) : mealColor,
                                                          size: 18,
                                                        ),
                                                      ),
                                                      const SizedBox(width: 10),
                                                      Expanded(
                                                        child: Column(
                                                          crossAxisAlignment: CrossAxisAlignment.start,
                                                          children: [
                                                            Wrap(
                                                              spacing: 5,
                                                              runSpacing: 4,
                                                              children: [
                                                                if (plan.dishRole != null && plan.dishRole!.isNotEmpty)
                                                                  Container(
                                                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                                    decoration: BoxDecoration(
                                                                      color: primaryColor.withValues(alpha: 0.12),
                                                                      borderRadius: BorderRadius.circular(4),
                                                                    ),
                                                                    child: Text(
                                                                      plan.dishRole!,
                                                                      style: GoogleFonts.inter(
                                                                        fontSize: 9.5,
                                                                        fontWeight: FontWeight.bold,
                                                                        color: primaryColor,
                                                                      ),
                                                                    ),
                                                                  ),
                                                                Container(
                                                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                                  decoration: BoxDecoration(
                                                                    color: isFrozen
                                                                        ? const Color(0xFF00E5FF).withValues(alpha: 0.15)
                                                                        : AppColors.green.withValues(alpha: 0.12),
                                                                    borderRadius: BorderRadius.circular(4),
                                                                  ),
                                                                  child: Text(
                                                                    isFrozen ? '❄️ Meal Prep' : '🍳 Nấu tươi',
                                                                    style: GoogleFonts.inter(
                                                                      fontSize: 9.5,
                                                                      fontWeight: FontWeight.bold,
                                                                      color: isFrozen ? const Color(0xFF0097A7) : AppColors.green,
                                                                    ),
                                                                  ),
                                                                ),
                                                                if (plan.isCompleted)
                                                                  Container(
                                                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                                    decoration: BoxDecoration(
                                                                      color: AppColors.primary.withValues(alpha: 0.16),
                                                                      borderRadius: BorderRadius.circular(4),
                                                                    ),
                                                                    child: Text(
                                                                      '✅ Đã ăn',
                                                                      style: GoogleFonts.inter(
                                                                        fontSize: 9.5,
                                                                        fontWeight: FontWeight.bold,
                                                                        color: AppColors.primary,
                                                                      ),
                                                                    ),
                                                                  ),
                                                              ],
                                                            ),
                                                            const SizedBox(height: 4),
                                                            Text(
                                                              plan.name,
                                                              style: GoogleFonts.inter(fontWeight: FontWeight.bold, fontSize: 13, color: textColor),
                                                            ),
                                                            const SizedBox(height: 3),
                                                            Wrap(
                                                              spacing: 8,
                                                              runSpacing: 4,
                                                              children: [
                                                                if (plan.kcal != null)
                                                                  Text(
                                                                    '🔥 ${plan.kcal} kcal',
                                                                    style: const TextStyle(fontSize: 11, color: AppColors.fire, fontWeight: FontWeight.bold),
                                                                  ),
                                                                if (plan.protein != null)
                                                                  Text(
                                                                    '💪 ${plan.protein}g P',
                                                                    style: TextStyle(fontSize: 11, color: primaryColor, fontWeight: FontWeight.bold),
                                                                  ),
                                                                if (plan.carbs != null)
                                                                  Text(
                                                                    '🌾 ${plan.carbs}g C',
                                                                    style: TextStyle(fontSize: 10.5, color: subTextColor),
                                                                  ),
                                                                if (plan.fat != null)
                                                                  Text(
                                                                    '🥑 ${plan.fat}g F',
                                                                    style: TextStyle(fontSize: 10.5, color: subTextColor),
                                                                  ),
                                                              ],
                                                            ),
                                                            if (isFrozen && plan.thawAt != null) ...[
                                                              const SizedBox(height: 4),
                                                              Row(
                                                                children: [
                                                                  const Icon(Icons.alarm_on_rounded, size: 13, color: Color(0xFF0097A7)),
                                                                  const SizedBox(width: 4),
                                                                  Text(
                                                                    'Nhắc rã đông: ${_formatDateTime(plan.thawAt!)}',
                                                                    style: GoogleFonts.inter(
                                                                      color: const Color(0xFF0097A7),
                                                                      fontSize: 10.5,
                                                                      fontWeight: FontWeight.w600,
                                                                    ),
                                                                  ),
                                                                ],
                                                              ),
                                                            ],
                                                          ],
                                                        ),
                                                      ),
                                                      IconButton(
                                                        icon: const Icon(Icons.close_rounded, size: 17, color: Colors.grey),
                                                        padding: EdgeInsets.zero,
                                                        constraints: const BoxConstraints(),
                                                        tooltip: 'Xóa món này',
                                                        onPressed: () => _deleteMeal(plan),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              );
                                            }),
                                          ],
                                        ),
                                      );
                                    }).toList();
                                  })(),
                                ),
                              ),
                            ],
                          ),
                        );
                      }),
                    ],

                    const SizedBox(height: 24),
                  ],
                ),
              ),
              ),
            ),
      ),
    );
  }

  Future<void> _markMealCompletedAndLog(MealPlan plan) async {
    final updated = plan.copyWith(isCompleted: true);
    await MealPlanService.savePlan(updated);

    final now = DateTime.now();
    final date = '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    try {
      await ApiService.addNutritionLog({
        'logDate': date,
        'mealType': plan.mealType,
        'foodName': plan.name,
        'servingSize': 1,
        'servingUnit': 'phần',
        'calories': (plan.kcal ?? 350).toDouble(),
        'protein': (plan.protein ?? 25).toDouble(),
        'carbs': (plan.carbs ?? 30).toDouble(),
        'fat': (plan.fat ?? 10).toDouble(),
      });
    } catch (_) {
      // Fallback lưu local diary nếu offline
      try {
        final prefs = await SharedPreferences.getInstance();
        final key = 'local_diary_$date';
        final raw = prefs.getString(key);
        final List<dynamic> list = raw != null && raw.isNotEmpty ? jsonDecode(raw) : [];
        list.add({
          'mealType': plan.mealType,
          'foodName': plan.name,
          'calories': plan.kcal ?? 350,
          'protein': plan.protein ?? 25,
          'carbs': plan.carbs ?? 30,
          'fat': plan.fat ?? 10,
        });
        await prefs.setString(key, jsonEncode(list));
      } catch (_) {}
    }

    if (mounted) {
      setState(() {
        final idx = _plans.indexWhere((p) => p.id == plan.id);
        if (idx != -1) _plans[idx] = updated;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('✅ Đã đánh dấu "${plan.name}" đã ăn & ghi vào Nhật ký!'),
          backgroundColor: AppColors.primary,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _showSwapMealSheet(MealPlan plan) async {
    List<Map<String, dynamic>> alternatives = [];
    try {
      final fetched = await ApiService.getRecipes(limit: 40);
      alternatives = fetched.where((r) => (r['title'] ?? '').toString() != plan.name).take(15).toList();
    } catch (_) {}

    if (alternatives.isEmpty) {
      alternatives = [
        {'title': 'Ức gà áp chảo măng tây', 'kcal': 380, 'protein': 42, 'carbs': 12, 'fat': 10},
        {'title': 'Cơm gạo lứt thịt bò xào bông cải', 'kcal': 460, 'protein': 38, 'carbs': 46, 'fat': 12},
        {'title': 'Cá hồi áp chảo salad bơ', 'kcal': 430, 'protein': 36, 'carbs': 10, 'fat': 24},
        {'title': 'Trứng ốp la bánh mì đen & bơ', 'kcal': 350, 'protein': 22, 'carbs': 28, 'fat': 15},
        {'title': 'Yến mạch qua đêm sữa chua Hy Lạp', 'kcal': 340, 'protein': 24, 'carbs': 44, 'fat': 7},
      ];
    }

    if (!mounted) return;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) => SafeArea(
        child: SizedBox(
          height: MediaQuery.of(ctx).size.height * 0.65,
          child: Column(
            children: [
              const SizedBox(height: 12),
              Text(
                'Chọn món thay thế cho ${_mealLabel(plan.mealType)}',
                style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 4),
              Text(
                'Đổi nhanh từ: ${plan.name}',
                style: const TextStyle(fontSize: 12, color: Colors.grey),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 10),
              Expanded(
                child: ListView.separated(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  itemCount: alternatives.length,
                  separatorBuilder: (c, i) => const SizedBox(height: 8),
                  itemBuilder: (_, idx) {
                    final r = alternatives[idx];
                    final title = (r['title'] ?? 'Món ăn').toString();
                    final kcal = (r['kcal'] as num?)?.toInt() ?? 380;
                    final pro = (r['protein'] ?? r['protein_g'] as num?)?.toInt() ?? 30;
                    final carbs = (r['carbs'] ?? r['carbs_g'] as num?)?.toInt() ?? 25;
                    final fat = (r['fat'] ?? r['fat_g'] as num?)?.toInt() ?? 10;

                    return ListTile(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(color: AppColors.outlineVariant.withValues(alpha: 0.5)),
                      ),
                      tileColor: AppColors.surfaceContainerLow,
                      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
                      subtitle: Text('🔥 $kcal kcal • 💪 ${pro}g đạm • 🌾 ${carbs}g C'),
                      trailing: const Icon(Icons.swap_horiz_rounded, color: AppColors.primary),
                      onTap: () async {
                        final swapped = plan.copyWith(
                          name: title,
                          kcal: kcal,
                          protein: pro,
                          carbs: carbs,
                          fat: fat,
                          isCompleted: false,
                        );
                        await MealPlanService.savePlan(swapped);
                        if (mounted) {
                          setState(() {
                            final i = _plans.indexWhere((p) => p.id == plan.id);
                            if (i != -1) _plans[i] = swapped;
                          });
                        }
                        if (ctx.mounted) Navigator.pop(ctx);
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('🔄 Đã đổi sang "$title"'),
                              backgroundColor: AppColors.primary,
                              behavior: SnackBarBehavior.floating,
                            ),
                          );
                        }
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showMealInteractionSheet(MealPlan plan) {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: _mealColor(plan.mealType).withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      _mealLabel(plan.mealType),
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: _mealColor(plan.mealType)),
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    onPressed: () => Navigator.pop(ctx),
                    icon: const Icon(Icons.close, size: 20),
                  ),
                ],
              ),
              Text(
                plan.name,
                style: GoogleFonts.inter(fontSize: 17, fontWeight: FontWeight.w800),
              ),
              if (plan.notes != null && plan.notes!.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(plan.notes!, style: const TextStyle(fontSize: 12.5, color: Colors.grey)),
              ],
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  if (plan.kcal != null) Chip(label: Text('🔥 ${plan.kcal} kcal')),
                  if (plan.protein != null) Chip(label: Text('💪 ${plan.protein}g đạm')),
                  if (plan.carbs != null) Chip(label: Text('🌾 ${plan.carbs}g C')),
                  if (plan.fat != null) Chip(label: Text('🥑 ${plan.fat}g F')),
                ],
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                height: 46,
                child: ElevatedButton.icon(
                  onPressed: () async {
                    Navigator.pop(ctx);
                    await _openCookingTimerForPlan(plan);
                  },
                  icon: const Icon(Icons.mic_rounded),
                  label: const Text(
                    'Nấu ngay (Có trợ lý giọng nói rảnh tay)',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0F766E),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                height: 46,
                child: ElevatedButton.icon(
                  onPressed: plan.isCompleted
                      ? null
                      : () async {
                          Navigator.pop(ctx);
                          await _markMealCompletedAndLog(plan);
                        },
                  icon: Icon(plan.isCompleted ? Icons.check_circle : Icons.check_circle_outline),
                  label: Text(
                    plan.isCompleted ? 'Đã ăn & Ghi nhận vào Nhật ký' : 'Đánh dấu đã ăn & Ghi nhật ký',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: AppColors.onPrimary,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                height: 46,
                child: OutlinedButton.icon(
                  onPressed: () {
                    Navigator.pop(ctx);
                    _showSwapMealSheet(plan);
                  },
                  icon: const Icon(Icons.swap_horiz_rounded),
                  label: const Text('Đổi món khác ngay', style: TextStyle(fontWeight: FontWeight.w700)),
                  style: OutlinedButton.styleFrom(
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openCookingTimerForPlan(MealPlan plan) async {
    Map<String, dynamic> recipeMap = {
      'title': plan.name,
      'kcal': plan.kcal ?? 380,
      'protein': plan.protein ?? 28,
      'carbs': plan.carbs ?? 32,
      'fat': plan.fat ?? 10,
      'time': 20,
    };

    try {
      final fetched = await ApiService.getRecipes(limit: 100);
      final targetNorm = IngredientNormalizer.removeDiacritics(plan.name.toLowerCase()).trim();
      final matched = fetched.firstWhere(
        (r) {
          final rNorm = IngredientNormalizer.removeDiacritics((r['title'] ?? '').toString().toLowerCase()).trim();
          return rNorm.isNotEmpty && (rNorm.contains(targetNorm) || targetNorm.contains(rNorm));
        },
        orElse: () => <String, dynamic>{},
      );
      if (matched.isNotEmpty) {
        recipeMap = Map<String, dynamic>.from(matched);
      }
    } catch (_) {}

    if (!mounted) return;
    final ok = await SmartFridgeScreen.ensureIngredientsBeforeCooking(context, recipeMap);
    if (!ok || !mounted) return;

    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => CookingTimerScreen(recipe: recipeMap)),
    );
    if (mounted) _load();
  }

  Future<void> _showAddDishToMealSheet(MealPlan templatePlan) async {
    await RecipeBookmarkService.instance.ensureLoaded();
    final List<Map<String, dynamic>> suggestions = [];

    // 1. Ưu tiên hiện Món Yêu thích & Đã nấu gần đây từ Blog công thức
    for (final fav in RecipeBookmarkService.instance.favorites) {
      suggestions.add({
        'title': (fav['title'] ?? 'Món ăn').toString(),
        'kcal': (fav['kcal'] as num?)?.toInt() ?? 350,
        'protein': (fav['protein'] as num?)?.toInt() ?? 25,
        'carbs': (fav['carbs'] as num?)?.toInt() ?? 25,
        'fat': (fav['fat'] as num?)?.toInt() ?? 10,
        'dishRole': '❤️ Đã lưu từ Blog',
      });
    }
    for (final recent in RecipeBookmarkService.instance.recentlyCooked) {
      final t = (recent['title'] ?? '').toString();
      if (t.isNotEmpty && !suggestions.any((s) => s['title'].toString().toLowerCase() == t.toLowerCase())) {
        suggestions.add({
          'title': t,
          'kcal': (recent['kcal'] as num?)?.toInt() ?? 350,
          'protein': (recent['protein'] as num?)?.toInt() ?? 25,
          'carbs': (recent['carbs'] as num?)?.toInt() ?? 25,
          'fat': (recent['fat'] as num?)?.toInt() ?? 10,
          'dishRole': '🕒 Đã nấu gần đây',
        });
      }
    }

    // 2. Gợi ý món rau/canh & món ăn kèm nhanh
    suggestions.addAll([
      {'title': 'Canh cải bó xôi đậu hũ non', 'kcal': 95, 'protein': 7, 'carbs': 7, 'fat': 4, 'dishRole': 'Món rau/canh'},
      {'title': 'Bông cải xanh & Cà rốt hấp dầu ô liu', 'kcal': 105, 'protein': 5, 'carbs': 14, 'fat': 3, 'dishRole': 'Món rau/canh'},
      {'title': 'Canh bí đao nấu gừng tươi', 'kcal': 75, 'protein': 3, 'carbs': 13, 'fat': 1, 'dishRole': 'Món rau/canh'},
      {'title': 'Salad dưa leo cà chua bi', 'kcal': 110, 'protein': 3, 'carbs': 11, 'fat': 6, 'dishRole': 'Món rau/canh'},
      {'title': 'Cơm gạo lứt dẻo rắc mè', 'kcal': 175, 'protein': 4, 'carbs': 36, 'fat': 2, 'dishRole': 'Món ăn kèm'},
      {'title': 'Khoai lang mật luộc', 'kcal': 160, 'protein': 3, 'carbs': 37, 'fat': 1, 'dishRole': 'Món ăn kèm'},
      {'title': 'Trứng gà luộc lòng đào (2 quả)', 'kcal': 145, 'protein': 12, 'carbs': 1, 'fat': 10, 'dishRole': 'Món ăn kèm'},
      {'title': 'Đậu hũ non hấp xì dầu gừng', 'kcal': 135, 'protein': 12, 'carbs': 5, 'fat': 7, 'dishRole': 'Món ăn kèm'},
    ]);

    try {
      final fetched = await ApiService.getRecipes(limit: 30);
      for (final r in fetched.take(12)) {
        suggestions.add({
          'title': (r['title'] ?? 'Món ăn').toString(),
          'kcal': (r['kcal'] as num?)?.toInt() ?? 280,
          'protein': (r['protein'] as num?)?.toInt() ?? 20,
          'carbs': (r['carbs'] as num?)?.toInt() ?? 24,
          'fat': (r['fat'] as num?)?.toInt() ?? 8,
          'dishRole': 'Món thêm',
        });
      }
    } catch (_) {}

    if (!mounted) return;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: isDark ? AppColorsDark.surface : Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) => SafeArea(
        child: SizedBox(
          height: MediaQuery.of(ctx).size.height * 0.65,
          child: Column(
            children: [
              const SizedBox(height: 12),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(color: Colors.grey.withValues(alpha: 0.35), borderRadius: BorderRadius.circular(2)),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 8),
                child: Row(
                  children: [
                    const Icon(Icons.add_circle_outline_rounded, color: AppColors.primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Thêm món vào ${_mealLabel(templatePlan.mealType)}',
                        style: GoogleFonts.inter(fontSize: 15.5, fontWeight: FontWeight.w800),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded, size: 20),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: ListView.separated(
                  padding: const EdgeInsets.all(14),
                  itemCount: suggestions.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (_, idx) {
                    final item = suggestions[idx];
                    final role = item['dishRole']?.toString() ?? 'Món thêm';
                    return ListTile(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(color: Theme.of(context).colorScheme.outline.withValues(alpha: 0.5)),
                      ),
                      title: Text(
                        item['title'].toString(),
                        style: GoogleFonts.inter(fontWeight: FontWeight.w700, fontSize: 13.5),
                      ),
                      subtitle: Text(
                        '$role • 🔥 ${item['kcal']} kcal • 💪 ${item['protein']}g P • 🌾 ${item['carbs']}g C',
                        style: const TextStyle(fontSize: 11.5),
                      ),
                      trailing: const Icon(Icons.add_rounded, color: AppColors.primary),
                      onTap: () async {
                        Navigator.pop(ctx);
                        final newDish = MealPlan(
                          id: 'plan_${DateTime.now().millisecondsSinceEpoch}_${idx}_extra',
                          name: item['title'].toString(),
                          servings: 1,
                          mealType: templatePlan.mealType,
                          prepDate: templatePlan.prepDate,
                          storedFrozen: templatePlan.storedFrozen,
                          thawAt: templatePlan.thawAt,
                          dayName: templatePlan.dayName,
                          dateStr: templatePlan.dateStr,
                          kcal: (item['kcal'] as num?)?.toInt(),
                          protein: (item['protein'] as num?)?.toInt(),
                          carbs: (item['carbs'] as num?)?.toInt(),
                          fat: (item['fat'] as num?)?.toInt(),
                          cookType: templatePlan.cookType,
                          notes: templatePlan.notes,
                          workoutType: templatePlan.workoutType,
                          workoutFocus: templatePlan.workoutFocus,
                          carbLevel: templatePlan.carbLevel,
                          dishRole: role,
                        );
                        await MealPlanService.savePlan(newDish);
                        if (mounted) {
                          await _load();
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text('🍽️ Đã thêm "${newDish.name}" vào ${_mealLabel(templatePlan.mealType)}!'),
                                backgroundColor: AppColors.primary,
                                behavior: SnackBarBehavior.floating,
                              ),
                            );
                          }
                        }
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static const _widgetChannel = MethodChannel('com.example.gymer_app/widget');

  Future<void> _syncShoppingWidget(List<Map<String, String>> items) async {
    try {
      final lines = items.map((m) {
        final amt = (m['amount'] ?? '').trim();
        return amt.isNotEmpty ? '${m['name']} ($amt)' : (m['name'] ?? '');
      }).where((s) => s.isNotEmpty).toList();
      await _widgetChannel.invokeMethod('updateShoppingWidget', {'items': lines});
    } catch (_) {}
  }

  Future<void> _showSmartShoppingListSheet() async {
    // Tổng hợp nguyên liệu cần mua từ lịch ăn, đối chiếu với Tủ lạnh hiện có
    final fridgeNames = SmartFridgeScreen.sessionIngredients
        .map((i) => IngredientNormalizer.removeDiacritics((i['name'] ?? '').toString().toLowerCase()).trim())
        .where((s) => s.isNotEmpty)
        .toList();

    List<Map<String, dynamic>> recipesPool = [];
    try {
      recipesPool = await ApiService.getRecipes(limit: 120);
    } catch (_) {}

    final Map<String, Map<String, String>> neededMap = {};
    for (final plan in _plans) {
      final pNorm = IngredientNormalizer.removeDiacritics(plan.name.toLowerCase()).trim();
      final matchedRecipe = recipesPool.firstWhere(
        (r) => IngredientNormalizer.removeDiacritics((r['title'] ?? '').toString().toLowerCase()).contains(pNorm) ||
            pNorm.contains(IngredientNormalizer.removeDiacritics((r['title'] ?? '').toString().toLowerCase())),
        orElse: () => <String, dynamic>{},
      );

      if (matchedRecipe.isNotEmpty && matchedRecipe['ingredients'] is List) {
        for (final ing in (matchedRecipe['ingredients'] as List)) {
          final name = ing is Map ? (ing['name'] ?? '').toString().trim() : ing.toString().trim();
          final amt = ing is Map ? (ing['amount'] ?? '').toString().trim() : '';
          if (name.isEmpty) continue;
          final cName = IngredientNormalizer.removeDiacritics(name.toLowerCase()).trim();
          final inFridge = fridgeNames.any((f) => cName.contains(f) || f.contains(cName));
          if (!inFridge) {
            neededMap.putIfAbsent(cName, () => {'name': name, 'amount': amt});
          }
        }
      } else {
        // Fallback: dùng tên món làm mục cần chuẩn bị nếu chưa có trong tủ lạnh
        final inFridge = fridgeNames.any((f) => pNorm.contains(f));
        if (!inFridge) {
          neededMap.putIfAbsent(pNorm, () => {'name': plan.name, 'amount': '1 phần'});
        }
      }
    }

    final shoppingItems = neededMap.values.toList();
    final Set<int> checkedIndices = {};
    _syncShoppingWidget(shoppingItems);

    if (!mounted) return;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          return SafeArea(
            child: SizedBox(
              height: MediaQuery.of(ctx).size.height * 0.72,
              child: Column(
                children: [
                  const SizedBox(height: 12),
                  Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(color: AppColors.outlineVariant, borderRadius: BorderRadius.circular(2)),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
                    child: Row(
                      children: [
                        const Icon(Icons.shopping_cart_checkout_rounded, color: AppColors.primary),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Danh sách đi chợ thông minh (${shoppingItems.length})',
                                style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w800),
                              ),
                              const Text(
                                'Đã tự động trừ nguyên liệu đang có trong Tủ lạnh',
                                style: TextStyle(fontSize: 11.5, color: Colors.grey),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Cập nhật Widget màn hình chính',
                          icon: const Icon(Icons.widgets_outlined, color: AppColors.primary),
                          onPressed: () async {
                            await _syncShoppingWidget(shoppingItems);
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('📌 Đã đồng bộ! Nhấn giữ màn hình chính → Tiện ích (Widgets) → "EatGym Đi Chợ" để ghim.'),
                                  backgroundColor: AppColors.primary,
                                  behavior: SnackBarBehavior.floating,
                                  duration: Duration(seconds: 4),
                                ),
                              );
                            }
                          },
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: shoppingItems.isEmpty
                        ? const Center(
                            child: Text(
                              '✅ Tủ lạnh của bạn đã đủ nguyên liệu cho lịch ăn!',
                              style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.primary),
                            ),
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            itemCount: shoppingItems.length,
                            itemBuilder: (_, idx) {
                              final item = shoppingItems[idx];
                              final isChecked = checkedIndices.contains(idx);
                              return CheckboxListTile(
                                value: isChecked,
                                activeColor: AppColors.primary,
                                onChanged: (val) {
                                  setSheetState(() {
                                    if (val == true) {
                                      checkedIndices.add(idx);
                                    } else {
                                      checkedIndices.remove(idx);
                                    }
                                  });
                                },
                                title: Text(
                                  item['name'] ?? '',
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    decoration: isChecked ? TextDecoration.lineThrough : null,
                                  ),
                                ),
                                subtitle: (item['amount'] ?? '').isNotEmpty ? Text(item['amount']!) : null,
                              );
                            },
                          ),
                  ),
                  if (shoppingItems.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
                      child: Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: checkedIndices.isEmpty
                                  ? null
                                  : () async {
                                      final purchased = checkedIndices.map((i) => shoppingItems[i]).toList();
                                      final added = await SmartFridgeScreen.addPurchasedItemsToFridge(purchased);
                                      if (ctx.mounted) Navigator.pop(ctx);
                                      if (mounted) {
                                        ScaffoldMessenger.of(context).showSnackBar(
                                          SnackBar(
                                            content: Text('🧊 Đã cất $added món vừa mua vào Tủ lạnh!'),
                                            backgroundColor: AppColors.primary,
                                            behavior: SnackBarBehavior.floating,
                                          ),
                                        );
                                      }
                                    },
                              icon: const Icon(Icons.kitchen_outlined, size: 18),
                              label: Text('Cất tủ (${checkedIndices.length})', style: const TextStyle(fontWeight: FontWeight.w700)),
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(vertical: 12),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: ElevatedButton.icon(
                              onPressed: () async {
                                final text = shoppingItems.map((m) => '• ${m['name']}').join('\n');
                                await Clipboard.setData(ClipboardData(text: '🛒 DANH SÁCH ĐI CHỢ EATGYM:\n$text'));
                                final first = Uri.encodeComponent(shoppingItems.first['name'] ?? 'thuc pham');
                                final grabUri = Uri.parse('grab://open?screenType=GRABMART&query=$first');
                                final webUri = Uri.parse('https://food.grab.com/vn/vi/mart/');
                                bool launched = false;
                                try {
                                  if (await canLaunchUrl(grabUri)) {
                                    launched = await launchUrl(grabUri, mode: LaunchMode.externalApplication);
                                  }
                                } catch (_) {}
                                if (!launched) {
                                  try {
                                    await launchUrl(webUri, mode: LaunchMode.externalApplication);
                                  } catch (_) {}
                                }
                                if (mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text('🛵 Đã mở GrabMart & copy ${shoppingItems.length} món!'),
                                      backgroundColor: const Color(0xFF00B14F),
                                      behavior: SnackBarBehavior.floating,
                                    ),
                                  );
                                }
                              },
                              icon: const Icon(Icons.delivery_dining_rounded, size: 18),
                              label: const Text('GrabMart', style: TextStyle(fontWeight: FontWeight.w700)),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF00B14F),
                                foregroundColor: Colors.white,
                                elevation: 0,
                                padding: const EdgeInsets.symmetric(vertical: 12),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
