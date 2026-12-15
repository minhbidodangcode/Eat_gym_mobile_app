import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../screens/meal_prep_screen.dart';
import '../services/api_service.dart';
import '../services/meal_plan_service.dart';
import '../theme/app_theme.dart';

/// Bottom sheet chọn nhanh Ngày + Bữa (Sáng/Trưa/Tối/Phụ) + Khẩu phần
/// để thêm bất kỳ công thức nào từ Blog/Khám phá vào Thực đơn ngày kèm tính toán TDEE trực tiếp.
class AddToMealPlanSheet extends StatefulWidget {
  final Map<String, dynamic> recipe;

  const AddToMealPlanSheet({super.key, required this.recipe});

  static Future<bool?> show(BuildContext context, {required Map<String, dynamic> recipe}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: isDark ? AppColorsDark.surface : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => AddToMealPlanSheet(recipe: recipe),
    );
  }

  @override
  State<AddToMealPlanSheet> createState() => _AddToMealPlanSheetState();
}

class _AddToMealPlanSheetState extends State<AddToMealPlanSheet> {
  int _dayOffset = 0; // 0: Hôm nay, 1: Ngày mai, 2: Ngày kia
  String _mealType = 'lunch';
  String _dishRole = 'Món chính';
  double _portionScale = 1.0;

  double _tdee = 2200;
  List<MealPlan> _allPlans = [];
  bool _saving = false;

  int get _baseKcal {
    final raw = widget.recipe['kcal'] ?? widget.recipe['calories'] ?? 380;
    return raw is num ? raw.round() : (int.tryParse('$raw') ?? 380);
  }

  int get _baseProtein {
    final raw = widget.recipe['protein'] ?? 28;
    return raw is num ? raw.round() : (int.tryParse('$raw') ?? 28);
  }

  int get _baseCarbs {
    final raw = widget.recipe['carbs'] ?? 30;
    return raw is num ? raw.round() : (int.tryParse('$raw') ?? 30);
  }

  int get _baseFat {
    final raw = widget.recipe['fat'] ?? 10;
    return raw is num ? raw.round() : (int.tryParse('$raw') ?? 10);
  }

  int get _scaledKcal => (_baseKcal * _portionScale).round();
  int get _scaledProtein => (_baseProtein * _portionScale).round();
  int get _scaledCarbs => (_baseCarbs * _portionScale).round();
  int get _scaledFat => (_baseFat * _portionScale).round();

  DateTime get _selectedDate {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day).add(Duration(days: _dayOffset));
  }

  int get _existingDayKcal {
    final target = _selectedDate;
    return _allPlans
        .where((p) =>
            p.prepDate.year == target.year &&
            p.prepDate.month == target.month &&
            p.prepDate.day == target.day)
        .fold<int>(0, (sum, p) => sum + (p.kcal ?? 0));
  }

  @override
  void initState() {
    super.initState();
    _mealType = _guessDefaultMealType();
    _loadContext();
  }

  String _guessDefaultMealType() {
    final hour = DateTime.now().hour;
    if (hour < 10) return 'breakfast';
    if (hour < 15) return 'lunch';
    if (hour < 21) return 'dinner';
    return 'snack';
  }

  Future<void> _loadContext() async {
    try {
      final results = await Future.wait<dynamic>([
        MealPlanService.loadPlans(),
        ApiService.getLocalProfile(),
      ]);
      if (!mounted) return;
      final plans = List<MealPlan>.from(results[0] as List);
      final profile = results[1] as Map<String, dynamic>?;
      setState(() {
        _allPlans = plans;
        if (profile != null && profile['tdeeKcal'] is num) {
          _tdee = (profile['tdeeKcal'] as num).toDouble();
        }
      });
    } catch (_) {}
  }

  static String _weekdayName(int weekday) {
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

  String _mealLabel(String type) {
    switch (type) {
      case 'breakfast': return 'Bữa sáng';
      case 'lunch': return 'Bữa trưa';
      case 'dinner': return 'Bữa tối';
      case 'snack': return 'Bữa phụ';
      default: return 'Bữa ăn';
    }
  }

  Future<void> _saveToPlan() async {
    if (_saving) return;
    setState(() => _saving = true);

    final title = (widget.recipe['title'] ?? widget.recipe['name'] ?? 'Món ăn').toString();
    final targetDate = _selectedDate;
    final dateFormatted = '${targetDate.day.toString().padLeft(2, '0')}/${targetDate.month.toString().padLeft(2, '0')}';
    final dayName = '${_weekdayName(targetDate.weekday)} ($dateFormatted)';

    final plan = MealPlan(
      id: 'blog_${DateTime.now().millisecondsSinceEpoch}',
      name: _portionScale == 1.0 ? title : '$title (${_portionScale}x)',
      servings: 1,
      mealType: _mealType,
      prepDate: targetDate,
      storedFrozen: false,
      dayName: dayName,
      dateStr: dateFormatted,
      kcal: _scaledKcal,
      protein: _scaledProtein,
      carbs: _scaledCarbs,
      fat: _scaledFat,
      cookType: 'Chọn từ Blog công thức',
      notes: 'Thêm từ Blog công thức • Khẩu phần ${_portionScale}x',
      dishRole: _dishRole,
    );

    final int targetKcal = _tdee.round() > 0 ? _tdee.round() : 2200;
    final latestPlans = await MealPlanService.loadPlans();
    final result = MealPlanService.insertPlanAndRebalance(
      existingPlans: latestPlans,
      newPlan: plan,
      targetDailyKcal: targetKcal,
    );
    final updatedPlans = result['plans'] as List<MealPlan>;
    final int rebalancedToday = (result['rebalancedTodayCount'] as num?)?.toInt() ?? 0;
    final int rebalancedFuture = (result['rebalancedFutureDaysCount'] as num?)?.toInt() ?? 0;

    await MealPlanService.overwriteAllPlans(updatedPlans);

    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    nav.pop(true);

    String msg = '📅 Đã thêm "$title" vào ${_mealLabel(_mealType)} ($dayName)!';
    if (rebalancedToday > 0 && rebalancedFuture > 0) {
      msg = '⚖️ Đã thêm "$title" & tự cân đối $rebalancedToday món hôm nay + $rebalancedFuture ngày sau theo chuẩn $targetKcal kcal!';
    } else if (rebalancedToday > 0) {
      msg = '⚖️ Đã thêm "$title" & tự cân đối $rebalancedToday món chưa ăn để tổng ngày giữ chuẩn $targetKcal kcal!';
    } else if (rebalancedFuture > 0) {
      msg = '⚖️ Đã thêm "$title" & bù trừ phần vượt sang $rebalancedFuture ngày tiếp theo!';
    }

    messenger.showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: AppColors.primary,
        behavior: SnackBarBehavior.floating,
        action: SnackBarAction(
          label: 'XEM LỊCH',
          textColor: Colors.white,
          onPressed: () {
            nav.push(MaterialPageRoute(builder: (_) => const MealPrepScreen()));
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final title = (widget.recipe['title'] ?? widget.recipe['name'] ?? 'Món ăn').toString();

    final projectedKcal = _existingDayKcal + _scaledKcal;
    final tdeeInt = _tdee.round();
    final progress = (tdeeInt > 0 ? projectedKcal / tdeeInt : 0.0).clamp(0.0, 1.3);
    final isOverTdee = projectedKcal > tdeeInt + 150;
    final overAmount = projectedKcal - tdeeInt;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(18, 12, 18, MediaQuery.of(context).viewInsets.bottom + 18),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: scheme.outlineVariant,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.calendar_month_rounded, color: AppColors.primary, size: 20),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Thêm vào Thực đơn ngày',
                          style: GoogleFonts.inter(fontWeight: FontWeight.w800, fontSize: 16),
                        ),
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, size: 20),
                    onPressed: () => Navigator.pop(context, false),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // Thanh xem trước Calo ngày (Live TDEE Preview)
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: isOverTdee
                      ? Colors.orange.withValues(alpha: isDark ? 0.18 : 0.10)
                      : AppColors.primary.withValues(alpha: isDark ? 0.14 : 0.08),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isOverTdee
                        ? Colors.orange.withValues(alpha: 0.5)
                        : AppColors.primary.withValues(alpha: 0.3),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Dự kiến Calo cả ngày:',
                          style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w700),
                        ),
                        Text(
                          '$projectedKcal / $tdeeInt kcal',
                          style: GoogleFonts.inter(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: isOverTdee ? Colors.deepOrange : AppColors.primary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: progress.clamp(0.0, 1.0),
                        minHeight: 7,
                        backgroundColor: scheme.outlineVariant.withValues(alpha: 0.4),
                        valueColor: AlwaysStoppedAnimation<Color>(
                          isOverTdee ? Colors.deepOrange : AppColors.primary,
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      isOverTdee
                          ? '⚠️ Vượt mục tiêu +$overAmount kcal — bạn có thể hạ khẩu phần xuống 0.75x hoặc cân đối ở bữa sau.'
                          : '🔥 Món này: +$_scaledKcal kcal • 💪 ${_scaledProtein}g P • 🌾 ${_scaledCarbs}g C • 🥑 ${_scaledFat}g F',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: isOverTdee ? Colors.deepOrange : scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // 1. Chọn ngày
              Text('1. Chọn ngày:', style: GoogleFonts.inter(fontSize: 12.5, fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                children: [
                  {'offset': 0, 'label': 'Hôm nay'},
                  {'offset': 1, 'label': 'Ngày mai'},
                  {'offset': 2, 'label': 'Ngày kia'},
                ].map((d) {
                  final off = d['offset'] as int;
                  final sel = _dayOffset == off;
                  return ChoiceChip(
                    label: Text(d['label'] as String, style: TextStyle(fontSize: 12, fontWeight: sel ? FontWeight.bold : FontWeight.w500)),
                    selected: sel,
                    selectedColor: AppColors.primary.withValues(alpha: 0.2),
                    onSelected: (_) => setState(() => _dayOffset = off),
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),

              // 2. Chọn bữa
              Text('2. Chọn bữa ăn:', style: GoogleFonts.inter(fontSize: 12.5, fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  {'key': 'breakfast', 'label': '🌅 Bữa sáng'},
                  {'key': 'lunch', 'label': '☀️ Bữa trưa'},
                  {'key': 'dinner', 'label': '🌙 Bữa tối'},
                  {'key': 'snack', 'label': '🍎 Bữa phụ'},
                ].map((m) {
                  final k = m['key'] as String;
                  final sel = _mealType == k;
                  return ChoiceChip(
                    label: Text(m['label'] as String, style: TextStyle(fontSize: 12, fontWeight: sel ? FontWeight.bold : FontWeight.w500)),
                    selected: sel,
                    selectedColor: AppColors.primary.withValues(alpha: 0.2),
                    onSelected: (_) => setState(() => _mealType = k),
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),

              // 3. Vai trò món & Khẩu phần
              Text('3. Vai trò món trong bữa:', style: GoogleFonts.inter(fontSize: 12.5, fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: ['Món chính', 'Món rau/canh', 'Món ăn kèm', 'Bữa phụ'].map((role) {
                  final sel = _dishRole == role;
                  return ChoiceChip(
                    label: Text(role, style: TextStyle(fontSize: 11.5, fontWeight: sel ? FontWeight.bold : FontWeight.w500)),
                    selected: sel,
                    selectedColor: AppColors.primary.withValues(alpha: 0.2),
                    onSelected: (_) => setState(() => _dishRole = role),
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),

              Text('4. Khẩu phần:', style: GoogleFonts.inter(fontSize: 12.5, fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                children: [0.5, 0.75, 1.0, 1.25, 1.5, 2.0].map((scale) {
                  final sel = _portionScale == scale;
                  return ChoiceChip(
                    label: Text('${scale}x', style: TextStyle(fontSize: 12, fontWeight: sel ? FontWeight.bold : FontWeight.w500)),
                    selected: sel,
                    selectedColor: AppColors.primary.withValues(alpha: 0.2),
                    onSelected: (_) => setState(() => _portionScale = scale),
                  );
                }).toList(),
              ),
              const SizedBox(height: 18),

              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton.icon(
                  onPressed: _saving ? null : _saveToPlan,
                  icon: const Icon(Icons.check_circle_outline_rounded, size: 20),
                  label: Text(
                    'LƯU VÀO ${_mealLabel(_mealType).toUpperCase()}',
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: AppColors.onPrimary,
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
}
