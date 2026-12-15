import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/api_service.dart';
import '../theme/app_theme.dart';
import '../widgets/app_motion.dart';
import '../widgets/app_skeleton.dart';
import '../widgets/app_state_view.dart';
import 'meal_prep_screen.dart';
import 'nutrigym_chatbot_screen.dart';

class NutritionDiaryScreen extends StatefulWidget {
  const NutritionDiaryScreen({super.key});

  @override
  State<NutritionDiaryScreen> createState() => _NutritionDiaryScreenState();
}

class _NutritionDiaryScreenState extends State<NutritionDiaryScreen> {
  DateTime _selectedDate = DateTime.now();
  bool _isLoading = false;
  String? _errorMessage;
  bool _isOfflineFallback = false;
  Map<String, dynamic>? _diaryData;
  List<Map<String, dynamic>> _quickDatabaseFoods = [];

  @override
  void initState() {
    super.initState();
    _fetchDiary();
    _loadDatabaseFoods();
  }

  Future<void> _loadDatabaseFoods() async {
    try {
      final ingredients = await ApiService.getIngredients();
      if (ingredients.isNotEmpty && mounted) {
        setState(() {
          _quickDatabaseFoods = ingredients
              .map(
                (i) => {
                  'name': i['name'] ?? '',
                  'icon': i['icon'] ?? '🥗',
                  'kcal': (i['kcalPer100g'] as num?)?.round() ?? 100,
                  'p': (i['protein'] as num?)?.round() ?? 10,
                  'c': (i['carbs'] as num?)?.round() ?? 0,
                  'f': (i['fat'] as num?)?.round() ?? 0,
                },
              )
              .toList();
        });
      }
    } catch (_) {}
  }

  Future<void> _fetchDiary() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _isOfflineFallback = false;
    });
    final dateStr = _selectedDate.toIso8601String().split('T')[0];
    Map<String, dynamic> diary = {
      'summary': {
        'totalCalories': 0,
        'totalProtein': 0,
        'totalCarbs': 0,
        'totalFat': 0,
      },
      'meals': {
        'breakfast': {'items': <dynamic>[], 'totalCalories': 0},
        'lunch': {'items': <dynamic>[], 'totalCalories': 0},
        'dinner': {'items': <dynamic>[], 'totalCalories': 0},
        'snack': {'items': <dynamic>[], 'totalCalories': 0},
      },
    };

    bool remoteFailed = false;
    try {
      final data = await ApiService.getNutritionLogs(dateStr);
      diary = Map<String, dynamic>.from(data);
    } catch (_) {
      remoteFailed = true;
    }

    // Hợp nhất các món đã ghi nhận offline (local_diary_YYYY-MM-DD)
    bool hasLocalLogs = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      final localJson = prefs.getString('local_diary_$dateStr');
      if (localJson != null && localJson.isNotEmpty) {
        final List<dynamic> localLogs = jsonDecode(localJson);
        if (localLogs.isNotEmpty) hasLocalLogs = true;
        final summary = Map<String, dynamic>.from(diary['summary'] ?? {});
        final meals = Map<String, dynamic>.from(diary['meals'] ?? {});

        for (final raw in localLogs) {
          if (raw is! Map) continue;
          final log = Map<String, dynamic>.from(raw);
          final mType = (log['mealType'] ?? 'snack').toString().toLowerCase();
          final mealKey = meals.containsKey(mType) ? mType : 'snack';
          final mealBucket = Map<String, dynamic>.from(
            meals[mealKey] ?? {'items': [], 'totalCalories': 0},
          );
          final items = List<dynamic>.from(mealBucket['items'] ?? []);

          final foodName = (log['foodName'] ?? '').toString();
          final kcal = (log['calories'] as num?)?.toDouble() ?? 0.0;
          final alreadyExists = items.any(
            (it) =>
                it is Map &&
                it['foodName']?.toString() == foodName &&
                ((it['calories'] as num?)?.toDouble() ?? 0.0) == kcal,
          );
          if (!alreadyExists) {
            items.add(log);
            mealBucket['items'] = items;
            mealBucket['totalCalories'] =
                ((mealBucket['totalCalories'] as num?)?.toDouble() ?? 0.0) +
                    kcal;
            meals[mealKey] = mealBucket;

            summary['totalCalories'] =
                ((summary['totalCalories'] as num?)?.toDouble() ?? 0.0) + kcal;
            summary['totalProtein'] =
                ((summary['totalProtein'] as num?)?.toDouble() ?? 0.0) +
                    ((log['protein'] as num?)?.toDouble() ?? 0.0);
            summary['totalCarbs'] =
                ((summary['totalCarbs'] as num?)?.toDouble() ?? 0.0) +
                    ((log['carbs'] as num?)?.toDouble() ?? 0.0);
            summary['totalFat'] =
                ((summary['totalFat'] as num?)?.toDouble() ?? 0.0) +
                    ((log['fat'] as num?)?.toDouble() ?? 0.0);
          }
        }
        diary['summary'] = summary;
        diary['meals'] = meals;
      }
    } catch (_) {}

    if (mounted) {
      setState(() {
        if (remoteFailed && !hasLocalLogs) {
          _diaryData = null;
          _errorMessage =
              'Không thể kết nối máy chủ để tải nhật ký dinh dưỡng. Vui lòng kiểm tra mạng và thử lại.';
        } else {
          _diaryData = diary;
          _isOfflineFallback = remoteFailed && hasLocalLogs;
        }
        _isLoading = false;
      });
    }
  }

  void _changeDate(int days) {
    HapticFeedback.selectionClick();
    setState(() {
      _selectedDate = _selectedDate.add(Duration(days: days));
    });
    _fetchDiary();
  }

  bool get _isToday {
    final now = DateTime.now();
    return _selectedDate.year == now.year &&
        _selectedDate.month == now.month &&
        _selectedDate.day == now.day;
  }

  String _mealTitle(String mealType) {
    switch (mealType) {
      case 'breakfast':
        return 'Bữa sáng';
      case 'lunch':
        return 'Bữa trưa';
      case 'dinner':
        return 'Bữa tối';
      case 'snack':
      default:
        return 'Ăn vặt';
    }
  }

  Future<void> _showAddFoodDialog(String mealType) async {
    HapticFeedback.selectionClick();
    final foodCtrl = TextEditingController();
    final servingCtrl = TextEditingController(text: '1 phần');
    final calCtrl = TextEditingController();
    final proCtrl = TextEditingController();
    final carbCtrl = TextEditingController();
    final fatCtrl = TextEditingController();
    String? nameError;

    void updateCaloriesFromMacros() {
      final p = double.tryParse(proCtrl.text) ?? 0.0;
      final c = double.tryParse(carbCtrl.text) ?? 0.0;
      final f = double.tryParse(fatCtrl.text) ?? 0.0;
      if (p > 0 || c > 0 || f > 0) {
        final total = p * 4 + c * 4 + f * 9;
        calCtrl.text = total.toStringAsFixed(0);
      }
    }

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        final scheme = theme.colorScheme;
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              title: Text(
                'Thêm món · ${_mealTitle(mealType)}',
                style: theme.textTheme.titleLarge,
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_quickDatabaseFoods.isNotEmpty) ...[
                      Text(
                        'Chọn nhanh từ CSDL nguyên liệu',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: _quickDatabaseFoods.map((item) {
                            return Padding(
                              padding: const EdgeInsets.only(
                                right: AppSpacing.xs,
                              ),
                              child: ActionChip(
                                label: Text(
                                  '${item['icon']} ${item['name']}',
                                  style: theme.textTheme.labelMedium,
                                ),
                                backgroundColor: scheme.surfaceContainerLow,
                                side: BorderSide(color: scheme.outline),
                                onPressed: () {
                                  foodCtrl.text = item['name'].toString();
                                  proCtrl.text = item['p'].toString();
                                  carbCtrl.text = item['c'].toString();
                                  fatCtrl.text = item['f'].toString();
                                  calCtrl.text = item['kcal'].toString();
                                  servingCtrl.text = '100g';
                                  if (nameError != null) {
                                    setDialogState(() => nameError = null);
                                  }
                                },
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                    ],
                    TextField(
                      controller: foodCtrl,
                      onChanged: (_) {
                        if (nameError != null) {
                          setDialogState(() => nameError = null);
                        }
                      },
                      decoration: InputDecoration(
                        labelText: 'Tên món ăn (VD: Ức gà áp chảo)',
                        errorText: nameError,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    TextField(
                      controller: servingCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Khẩu phần (vd: 1 bát, 200g)',
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: proCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Đạm (g)',
                            ),
                            onChanged: (_) => updateCaloriesFromMacros(),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        Expanded(
                          child: TextField(
                            controller: carbCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Tinh bột (g)',
                            ),
                            onChanged: (_) => updateCaloriesFromMacros(),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        Expanded(
                          child: TextField(
                            controller: fatCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Béo (g)',
                            ),
                            onChanged: (_) => updateCaloriesFromMacros(),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    TextField(
                      controller: calCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Tổng Calories (kcal)',
                        helperText: 'Tự tính theo P, C, F hoặc nhập thủ công',
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Hủy'),
                ),
                ElevatedButton(
                  onPressed: () async {
                    final name = foodCtrl.text.trim();
                    if (name.isEmpty) {
                      setDialogState(() {
                        nameError = 'Vui lòng nhập tên món ăn.';
                      });
                      return;
                    }

                    final pro = double.tryParse(proCtrl.text) ?? 0.0;
                    final carb = double.tryParse(carbCtrl.text) ?? 0.0;
                    final fat = double.tryParse(fatCtrl.text) ?? 0.0;
                    var cal = double.tryParse(calCtrl.text) ?? 0.0;
                    if (cal <= 0 && (pro > 0 || carb > 0 || fat > 0)) {
                      cal = pro * 4 + carb * 4 + fat * 9;
                    }

                    Navigator.pop(ctx);
                    setState(() => _isLoading = true);
                    try {
                      await ApiService.addNutritionLog({
                        'logDate': _selectedDate.toIso8601String().split('T')[0],
                        'mealType': mealType,
                        'foodName': name,
                        'servingSize': 1,
                        'servingUnit': servingCtrl.text.isNotEmpty
                            ? servingCtrl.text.trim()
                            : 'phần',
                        'calories': cal,
                        'protein': pro,
                        'carbs': carb,
                        'fat': fat,
                      });
                      await _fetchDiary();
                    } catch (e) {
                      if (!mounted) return;
                      setState(() => _isLoading = false);
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            ApiService.friendlyError(
                              e,
                              fallback: 'Không thể lưu món ăn. Vui lòng thử lại.',
                            ),
                          ),
                          backgroundColor: Theme.of(context).colorScheme.error,
                        ),
                      );
                    }
                  },
                  child: const Text('Lưu'),
                ),
              ],
            );
          },
        );
      },
    );

    foodCtrl.dispose();
    servingCtrl.dispose();
    calCtrl.dispose();
    proCtrl.dispose();
    carbCtrl.dispose();
    fatCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final warningColor = isDark ? AppColorsDark.warning : AppColors.warning;

    return Scaffold(
      appBar: null, // Đã chuyển lên AppHeader chính thống nhất
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            _buildDateBar(theme, scheme),
            if (_isOfflineFallback)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: AppSpacing.xs,
                ),
                color: warningColor.withValues(alpha: 0.14),
                child: Row(
                  children: [
                    Icon(
                      Icons.wifi_off_rounded,
                      size: 16,
                      color: warningColor,
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(
                      child: Text(
                        'Đang xem dữ liệu ngoại tuyến trên máy.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurface,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: _fetchDiary,
                      child: const Text('Thử lại'),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: _isLoading
                  ? const AppCardSkeletonList(
                      itemCount: 3,
                      showHeaderBanner: true,
                    )
                  : _errorMessage != null
                      ? AppErrorStateView(
                          title: 'Không tải được nhật ký',
                          message: _errorMessage!,
                          onRetry: _fetchDiary,
                        )
                      : _diaryData == null
                          ? AppEmptyStateView(
                              icon: Icons.restaurant_menu_rounded,
                              title: 'Chưa có dữ liệu dinh dưỡng',
                              description:
                                  'Ghi nhận bữa ăn đầu tiên trong ngày để bắt đầu theo dõi calo và macro.',
                              actionLabel: 'Thêm bữa sáng',
                              onAction: () => _showAddFoodDialog('breakfast'),
                            )
                          : RefreshIndicator(
                              onRefresh: _fetchDiary,
                              color: scheme.primary,
                              child: AppEntrance(
                                child: ListView(
                                  physics:
                                      const AlwaysScrollableScrollPhysics(),
                                  padding: const EdgeInsets.fromLTRB(
                                    AppSpacing.md,
                                    AppSpacing.sm,
                                    AppSpacing.md,
                                    AppSpacing.xxl,
                                  ),
                                  children: [
                                    // 1. ĐIỂM NHẤN CHÍNH: Hero Calorie & Macro Proportion
                                    _buildHeroDashboard(theme, scheme, isDark),

                                    const SizedBox(height: AppSpacing.md),

                                    // 2. CÔNG CỤ PHỤ: Meal Prep & Bù Trừ Calo (nhẹ, không tranh điểm nhấn)
                                    _buildSecondaryToolsRow(theme, scheme),

                                    const SizedBox(height: AppSpacing.xl),

                                    // 3. TIMELINE BỮA ĂN (Phân cấp thoáng, khoảng trắng chủ động)
                                    Text(
                                      'Nhật ký bữa ăn',
                                      style: theme.textTheme.titleLarge,
                                    ),
                                    const SizedBox(height: AppSpacing.sm),

                                    Container(
                                      decoration: BoxDecoration(
                                        color: scheme.surface,
                                        borderRadius: AppRadius.xlAll,
                                        border:
                                            Border.all(color: scheme.outline),
                                      ),
                                      child: Column(
                                        children: [
                                          _buildEditorialMealGroup(
                                            theme,
                                            scheme,
                                            'Bữa sáng',
                                            'breakfast',
                                            isDark
                                                ? AppColorsDark.mealBreakfast
                                                : AppColors.mealBreakfast,
                                            isFirst: true,
                                          ),
                                          const Divider(indent: AppSpacing.md, endIndent: AppSpacing.md),
                                          _buildEditorialMealGroup(
                                            theme,
                                            scheme,
                                            'Bữa trưa',
                                            'lunch',
                                            isDark
                                                ? AppColorsDark.mealLunch
                                                : AppColors.mealLunch,
                                          ),
                                          const Divider(indent: AppSpacing.md, endIndent: AppSpacing.md),
                                          _buildEditorialMealGroup(
                                            theme,
                                            scheme,
                                            'Bữa tối',
                                            'dinner',
                                            isDark
                                                ? AppColorsDark.mealDinner
                                                : AppColors.mealDinner,
                                          ),
                                          const Divider(indent: AppSpacing.md, endIndent: AppSpacing.md),
                                          _buildEditorialMealGroup(
                                            theme,
                                            scheme,
                                            'Ăn vặt',
                                            'snack',
                                            isDark
                                                ? AppColorsDark.mealSnack
                                                : AppColors.mealSnack,
                                            isLast: true,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDateBar(ThemeData theme, ColorScheme scheme) {
    final dateStr =
        '${_selectedDate.day.toString().padLeft(2, '0')}/${_selectedDate.month.toString().padLeft(2, '0')}/${_selectedDate.year}';
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.sm,
        AppSpacing.xs,
        AppSpacing.sm,
        AppSpacing.xxs,
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Ngày trước',
            icon: Icon(Icons.chevron_left_rounded, color: scheme.onSurface),
            onPressed: () => _changeDate(-1),
          ),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _isToday ? 'Hôm nay' : 'Nhật ký ngày',
                  style: theme.textTheme.labelSmall,
                ),
                Text(
                  dateStr,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Ngày tiếp theo',
            icon: Icon(Icons.chevron_right_rounded, color: scheme.onSurface),
            onPressed: () => _changeDate(1),
          ),
        ],
      ),
    );
  }

  Widget _buildHeroDashboard(
    ThemeData theme,
    ColorScheme scheme,
    bool isDark,
  ) {
    final summary = _diaryData!['summary'] as Map<String, dynamic>;
    final totalCal = (summary['totalCalories'] as num?)?.toDouble() ?? 0;
    final p = (summary['totalProtein'] as num?)?.toDouble() ?? 0;
    final c = (summary['totalCarbs'] as num?)?.toDouble() ?? 0;
    final f = (summary['totalFat'] as num?)?.toDouble() ?? 0;
    final macroSum = (p * 4 + c * 4 + f * 9);

    final pColor = isDark ? AppColorsDark.macroProtein : AppColors.macroProtein;
    final cColor = isDark ? AppColorsDark.macroCarbs : AppColors.macroCarbs;
    final fColor = isDark ? AppColorsDark.macroFat : AppColors.macroFat;

    return Container(
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: AppRadius.xlAll,
        border: Border.all(color: scheme.outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'NĂNG LƯỢNG ĐÃ NẠP',
            style: theme.textTheme.labelSmall?.copyWith(letterSpacing: 1.0),
          ),
          const SizedBox(height: AppSpacing.xs),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                totalCal.toStringAsFixed(0),
                style: theme.textTheme.displayLarge?.copyWith(height: 1.0),
              ),
              const SizedBox(width: AppSpacing.xs),
              Text('kcal', style: theme.textTheme.bodyMedium),
            ],
          ),
          const SizedBox(height: AppSpacing.md),

          // Thanh tỷ lệ Macro trực quan (Protein / Carbs / Fat)
          ClipRRect(
            borderRadius: AppRadius.fullAll,
            child: SizedBox(
              height: 6,
              child: macroSum <= 0
                  ? Container(color: scheme.surfaceContainerHigh)
                  : Row(
                      children: [
                        if (p > 0)
                          Expanded(
                            flex: (p * 4).round().clamp(1, 10000),
                            child: Container(color: pColor),
                          ),
                        if (c > 0)
                          Expanded(
                            flex: (c * 4).round().clamp(1, 10000),
                            child: Container(color: cColor),
                          ),
                        if (f > 0)
                          Expanded(
                            flex: (f * 9).round().clamp(1, 10000),
                            child: Container(color: fColor),
                          ),
                      ],
                    ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),

          Row(
            children: [
              Expanded(
                child: _MacroMetricCell(
                  label: 'Đạm',
                  value: '${p.toStringAsFixed(0)}g',
                  dotColor: pColor,
                ),
              ),
              Expanded(
                child: _MacroMetricCell(
                  label: 'Tinh bột',
                  value: '${c.toStringAsFixed(0)}g',
                  dotColor: cColor,
                ),
              ),
              Expanded(
                child: _MacroMetricCell(
                  label: 'Chất béo',
                  value: '${f.toStringAsFixed(0)}g',
                  dotColor: fColor,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSecondaryToolsRow(ThemeData theme, ColorScheme scheme) {
    return Row(
      children: [
        Expanded(
          child: AppTapFeedback(
            borderRadius: AppRadius.mdAll,
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const MealPrepScreen()),
            ),
            child: Container(
              constraints: const BoxConstraints(
                minHeight: AppSpacing.minTouchTarget,
              ),
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm,
                vertical: AppSpacing.sm,
              ),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerLow,
                borderRadius: AppRadius.mdAll,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.calculate_outlined,
                    size: 18,
                    color: scheme.primary,
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Flexible(
                    child: Text(
                      'Meal Prep',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: AppSpacing.xs),
        Expanded(
          child: AppTapFeedback(
            borderRadius: AppRadius.mdAll,
            onTap: () async {
              await Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const NutriGymChatbotScreen(
                    startWithRebalancePrompt: true,
                  ),
                ),
              );
              if (mounted) _fetchDiary();
            },
            child: Container(
              constraints: const BoxConstraints(
                minHeight: AppSpacing.minTouchTarget,
              ),
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm,
                vertical: AppSpacing.sm,
              ),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerLow,
                borderRadius: AppRadius.mdAll,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.auto_fix_high_outlined,
                    size: 18,
                    color: scheme.primary,
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Flexible(
                    child: Text(
                      'Bù Trừ Calo',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildEditorialMealGroup(
    ThemeData theme,
    ColorScheme scheme,
    String title,
    String mealType,
    Color mealAccent, {
    bool isFirst = false,
    bool isLast = false,
  }) {
    final meals = _diaryData!['meals'][mealType];
    final items = (meals['items'] as List?) ?? [];
    final totalCal = (meals['totalCalories'] as num?)?.round() ?? 0;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.md,
        isFirst ? AppSpacing.md : AppSpacing.sm,
        AppSpacing.xs,
        isLast ? AppSpacing.md : AppSpacing.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: mealAccent,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Text(
                '$totalCal kcal',
                style: theme.textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: totalCal > 0
                      ? scheme.onSurface
                      : scheme.onSurfaceVariant,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              IconButton(
                tooltip: 'Thêm món vào $title',
                icon: Icon(
                  Icons.add_circle_outline_rounded,
                  size: 20,
                  color: scheme.primary,
                ),
                onPressed: () => _showAddFoodDialog(mealType),
              ),
            ],
          ),
          if (items.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(
                left: AppSpacing.md,
                right: AppSpacing.sm,
                bottom: AppSpacing.xs,
              ),
              child: Column(
                children: items.map((item) {
                  return Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.xs),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item['foodName']?.toString() ?? '',
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: scheme.onSurface,
                                  fontWeight: FontWeight.w500,
                                ),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text(
                                '${item['servingSize']} ${item['servingUnit']}',
                                style: theme.textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Text(
                          '${item['calories']} kcal',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  );
                }).toList(),
              ),
            ),
        ],
      ),
    );
  }
}

class _MacroMetricCell extends StatelessWidget {
  final String label;
  final String value;
  final Color dotColor;

  const _MacroMetricCell({
    required this.label,
    required this.value,
    required this.dotColor,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                color: dotColor,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: AppSpacing.xxs + 2),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall,
              ),
            ),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}
