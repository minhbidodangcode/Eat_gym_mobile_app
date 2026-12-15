import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/api_service.dart';
import '../services/cooking_session_manager.dart';
import '../services/recipe_bookmark_service.dart';
import '../services/settings_service.dart';
import '../theme/app_theme.dart';
import 'cooking_timer_screen.dart';
import 'meal_prep_batch_cook_screen.dart';
import 'smart_fridge_screen.dart';

/// Trang chọn nhanh khi bấm Nấu tươi hoặc Nấu Meal Prep cấp đông.
/// - mode == 'fresh': Món đang nấu, Món đã lưu, Món đã nấu.
/// - mode == 'mealprep': Lịch nấu Meal Prep, Meal Prep đang nấu, Meal Prep đã nấu (combo).
class CookingModeHubScreen extends StatefulWidget {
  final String mode; // 'fresh' hoặc 'mealprep'

  const CookingModeHubScreen({
    super.key,
    required this.mode,
  });

  @override
  State<CookingModeHubScreen> createState() => _CookingModeHubScreenState();
}

class _CookingModeHubScreenState extends State<CookingModeHubScreen> {
  bool _loading = true;

  // Fresh mode data
  List<Map<String, dynamic>> _savedRecipes = [];
  List<Map<String, dynamic>> _cookedRecipes = [];

  // Meal Prep mode data
  Map<String, dynamic>? _pendingBatchTask;
  List<Map<String, dynamic>> _mealPrepCombos = [];

  bool get _isMealPrepMode => widget.mode == 'mealprep';

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() => _loading = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      final suffix = await ApiService.getAccountStorageSuffix();

      if (_isMealPrepMode) {
        final pending = await MealPrepBatchCookScreen.loadPendingBatchTask();
        final combos = await MealPrepBatchCookScreen.loadCookedBatchCombos();
        if (!mounted) return;
        setState(() {
          _pendingBatchTask = pending;
          _mealPrepCombos = combos;
        });
      } else {
        await RecipeBookmarkService.instance.ensureLoaded();
        final List<Map<String, dynamic>> mergedSaved = [];
        final Set<String> seenIds = {};

        for (final f in RecipeBookmarkService.instance.favorites) {
          final id = (f['id'] ?? f['title'] ?? '').toString();
          if (id.isNotEmpty && seenIds.add(id)) {
            mergedSaved.add(Map<String, dynamic>.from(f));
          }
        }

        final cachedSavedJson = prefs.getString('eatgym_saved_recipes_data_$suffix');
        if (cachedSavedJson != null && cachedSavedJson.isNotEmpty) {
          try {
            final decoded = jsonDecode(cachedSavedJson);
            if (decoded is List) {
              for (final item in decoded) {
                if (item is Map) {
                  final m = Map<String, dynamic>.from(item);
                  final id = (m['id'] ?? m['title'] ?? '').toString();
                  if (id.isNotEmpty && seenIds.add(id)) {
                    mergedSaved.add(m);
                  }
                }
              }
            }
          } catch (_) {}
        }

        final cooked = RecipeBookmarkService.instance.recentlyCooked
            .where((r) => !(r['id']?.toString().startsWith('mealprep_batch_') ?? false))
            .map((e) => Map<String, dynamic>.from(e))
            .toList();

        if (!mounted) return;
        setState(() {
          _savedRecipes = mergedSaved;
          _cookedRecipes = cooked;
        });
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openCookingScreen({Map<String, dynamic>? recipe, int? initialStepIndex}) async {
    if (recipe != null) {
      final ok = await SmartFridgeScreen.ensureIngredientsBeforeCooking(context, recipe);
      if (!ok || !mounted) return;
    }
    if (!mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CookingTimerScreen(
          recipe: recipe,
          initialStepIndex: initialStepIndex,
        ),
      ),
    ).then((_) => _loadData());
  }

  void _openBatchCook({
    String? batchName,
    int? servings,
    List<Map<String, dynamic>>? rawIngredients,
  }) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => MealPrepBatchCookScreen(
          initialBatchName: batchName,
          initialServings: servings,
          initialRawIngredients: rawIngredients,
        ),
      ),
    ).then((_) => _loadData());
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primaryColor = SettingsService.instance.currentColor;
    final bgColor = isDark ? AppColorsDark.background : const Color(0xFFF8FAFC);
    final cardColor = isDark ? AppColorsDark.surface : Colors.white;
    final borderColor = isDark ? AppColorsDark.outline : const Color(0xFFE2E8F0);
    final textColor = isDark ? Colors.white : AppColors.onSurface;
    final subColor = isDark ? AppColorsDark.textMuted : AppColors.onSurfaceVariant;

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: bgColor,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_ios_new_rounded, size: 20, color: textColor),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          _isMealPrepMode ? 'Nấu Meal Prep Cấp Đông' : 'Nấu Tươi Theo Bữa',
          style: GoogleFonts.inter(fontSize: 17, fontWeight: FontWeight.w800, color: textColor),
        ),
        actions: [
          if (_isMealPrepMode)
            TextButton.icon(
              onPressed: () => _openBatchCook(),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Tạo mẻ mới', style: TextStyle(fontWeight: FontWeight.w700)),
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : AnimatedBuilder(
              animation: CookingSessionManager.instance,
              builder: (context, _) {
                final session = CookingSessionManager.instance;
                final activeId = session.activeRecipe?['id']?.toString() ?? '';
                final isActiveMealPrep = activeId.startsWith('mealprep_batch_');
                final showActiveHere = session.hasActiveSession &&
                    (_isMealPrepMode ? isActiveMealPrep : !isActiveMealPrep);

                return RefreshIndicator(
                  onRefresh: _loadData,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
                    children: [
                      if (_isMealPrepMode) ...[
                        _buildSectionHeader(
                          icon: Icons.play_circle_fill_rounded,
                          color: const Color(0xFF0F766E),
                          title: 'MEAL PREP ĐANG NẤU',
                        ),
                        const SizedBox(height: 8),
                        if (showActiveHere)
                          _buildActiveSessionCard(session, cardColor, textColor, subColor)
                        else
                          _buildEmptyCard(
                            'Chưa có mẻ Meal Prep nào đang nấu.',
                            cardColor,
                            borderColor,
                            subColor,
                          ),
                        const SizedBox(height: 18),
                        _buildSectionHeader(
                          icon: Icons.calendar_month_rounded,
                          color: const Color(0xFF0284C7),
                          title: 'LỊCH NẤU MEAL PREP TỪ KẾ HOẠCH',
                        ),
                        const SizedBox(height: 8),
                        if (_pendingBatchTask != null)
                          _buildPendingBatchCard(_pendingBatchTask!, cardColor, textColor, subColor)
                        else
                          _buildEmptyCard(
                            'Chưa có lịch nấu mẻ Meal Prep nào. Bạn có thể tạo thực đơn Meal Prep ở Chatbot hoặc bấm "Tạo mẻ mới" ở góc trên.',
                            cardColor,
                            borderColor,
                            subColor,
                            actionLabel: '+ Tự tạo mẻ Meal Prep mới',
                            onAction: () => _openBatchCook(),
                          ),
                        const SizedBox(height: 18),
                        _buildSectionHeader(
                          icon: Icons.inventory_2_rounded,
                          color: primaryColor,
                          title: 'COMBO MEAL PREP ĐÃ NẤU (${_mealPrepCombos.length})',
                        ),
                        const SizedBox(height: 8),
                        if (_mealPrepCombos.isEmpty)
                          _buildEmptyCard(
                            'Các mẻ Meal Prep bạn đã lưu hoặc đã nấu sẽ xuất hiện ở đây để lần sau chỉ cần chọn là nấu lại ngay.',
                            cardColor,
                            borderColor,
                            subColor,
                          )
                        else
                          ..._mealPrepCombos.map(
                            (combo) => _buildComboCard(combo, cardColor, borderColor, textColor, subColor),
                          ),
                      ] else ...[
                        _buildSectionHeader(
                          icon: Icons.local_fire_department_rounded,
                          color: const Color(0xFFEA580C),
                          title: 'MÓN ĐANG NẤU',
                        ),
                        const SizedBox(height: 8),
                        if (showActiveHere)
                          _buildActiveSessionCard(session, cardColor, textColor, subColor)
                        else
                          _buildEmptyCard(
                            'Hiện chưa có món tươi nào đang nấu dở.',
                            cardColor,
                            borderColor,
                            subColor,
                          ),
                        const SizedBox(height: 18),
                        _buildSectionHeader(
                          icon: Icons.bookmark_rounded,
                          color: primaryColor,
                          title: 'MÓN ĐÃ LƯU (${_savedRecipes.length})',
                        ),
                        const SizedBox(height: 8),
                        if (_savedRecipes.isEmpty)
                          _buildEmptyCard(
                            'Chưa có món đã lưu. Bấm biểu tượng lưu 🔖 ở FoodBlog hoặc Tìm kiếm để thêm món vào đây.',
                            cardColor,
                            borderColor,
                            subColor,
                          )
                        else
                          ..._savedRecipes.map(
                            (r) => _buildRecipeCard(r, cardColor, borderColor, textColor, subColor, badge: 'Đã lưu'),
                          ),
                        const SizedBox(height: 18),
                        _buildSectionHeader(
                          icon: Icons.history_rounded,
                          color: const Color(0xFF16A34A),
                          title: 'MÓN ĐÃ NẤU (${_cookedRecipes.length})',
                        ),
                        const SizedBox(height: 8),
                        if (_cookedRecipes.isEmpty)
                          _buildEmptyCard(
                            'Các món bạn đã mở nấu trước đây sẽ được lưu tại đây để nấu lại nhanh.',
                            cardColor,
                            borderColor,
                            subColor,
                          )
                        else
                          ..._cookedRecipes.map(
                            (r) => _buildRecipeCard(r, cardColor, borderColor, textColor, subColor, badge: 'Đã nấu'),
                          ),
                      ],
                    ],
                  ),
                );
              },
            ),
    );
  }

  Widget _buildSectionHeader({
    required IconData icon,
    required Color color,
    required String title,
  }) {
    return Row(
      children: [
        Icon(icon, size: 17, color: color),
        const SizedBox(width: 6),
        Text(
          title,
          style: GoogleFonts.inter(
            fontSize: 11.5,
            fontWeight: FontWeight.w800,
            color: color,
            letterSpacing: 0.5,
          ),
        ),
      ],
    );
  }

  Widget _buildEmptyCard(
    String message,
    Color cardColor,
    Color borderColor,
    Color subColor, {
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(message, style: TextStyle(fontSize: 12.5, color: subColor, height: 1.4)),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 10),
            OutlinedButton(
              onPressed: onAction,
              child: Text(actionLabel, style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildActiveSessionCard(
    CookingSessionManager session,
    Color cardColor,
    Color textColor,
    Color subColor,
  ) {
    final targetIdx = session.hasRingingAlarms
        ? session.ringingStepIndices.first
        : session.currentStepIndex;
    final running = session.primaryRunningTimer;
    final statusText = session.hasRingingAlarms
        ? '⏰ Hết giờ bước ${targetIdx + 1}!'
        : (running != null
            ? '⏱ Đang đếm bước ${running.stepIndex + 1}: ${CookingSessionManager.formatTime(running.remainingSeconds)}'
            : 'Đang ở bước ${targetIdx + 1} / ${session.steps.length}');

    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => _openCookingScreen(initialStepIndex: targetIdx),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: const Color(0xFF0F766E).withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFF0F766E), width: 1.5),
        ),
        child: Row(
          children: [
            const CircleAvatar(
              backgroundColor: Color(0xFF0F766E),
              child: Icon(Icons.play_arrow_rounded, color: Colors.white),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    session.activeRecipeTitle,
                    style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w800, color: textColor),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    statusText,
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF0F766E)),
                  ),
                ],
              ),
            ),
            const Icon(Icons.arrow_forward_ios_rounded, size: 16, color: Color(0xFF0F766E)),
          ],
        ),
      ),
    );
  }

  Widget _buildPendingBatchCard(
    Map<String, dynamic> task,
    Color cardColor,
    Color textColor,
    Color subColor,
  ) {
    final title = task['title']?.toString() ?? 'Nấu mẻ Meal Prep cấp đông';
    final servings = (task['servings'] as num?)?.toInt() ?? 2;
    final frozenMealsCount = (task['frozenMealsCount'] as num?)?.toInt() ?? 0;
    final targetDays = (task['targetDays'] as List?)?.join(', ') ?? '';
    final ingredients = (task['ingredients'] as List? ?? [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();

    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => _openBatchCook(
        batchName: title,
        servings: servings,
        rawIngredients: ingredients,
      ),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: cardColor,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFF0284C7).withValues(alpha: 0.45), width: 1.3),
        ),
        child: Row(
          children: [
            const CircleAvatar(
              backgroundColor: Color(0xFFE0F2FE),
              child: Icon(Icons.ac_unit_rounded, color: Color(0xFF0284C7)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w800, color: textColor),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'Chuẩn bị $frozenMealsCount món cho $targetDays • ${ingredients.length} nguyên liệu chính',
                    style: TextStyle(fontSize: 12, color: subColor),
                  ),
                ],
              ),
            ),
            const Icon(Icons.arrow_forward_ios_rounded, size: 16),
          ],
        ),
      ),
    );
  }

  Widget _buildComboCard(
    Map<String, dynamic> combo,
    Color cardColor,
    Color borderColor,
    Color textColor,
    Color subColor,
  ) {
    final title = combo['name']?.toString() ?? 'Combo Meal Prep';
    final servings = (combo['servings'] as num?)?.toInt() ?? 4;
    final ingredients = (combo['ingredients'] as List? ?? [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        leading: const CircleAvatar(
          backgroundColor: Color(0xFFCCFBF1),
          child: Icon(Icons.kitchen_rounded, color: Color(0xFF0F766E)),
        ),
        title: Text(
          title,
          style: GoogleFonts.inter(fontSize: 13.5, fontWeight: FontWeight.w700, color: textColor),
        ),
        subtitle: Text(
          '$servings hộp • ${ingredients.length} nguyên liệu • Bấm để nấu lại combo này',
          style: TextStyle(fontSize: 12, color: subColor),
        ),
        trailing: const Icon(Icons.replay_rounded, color: Color(0xFF0F766E)),
        onTap: () => _openBatchCook(
          batchName: title,
          servings: servings,
          rawIngredients: ingredients,
        ),
      ),
    );
  }

  Widget _buildRecipeCard(
    Map<String, dynamic> recipe,
    Color cardColor,
    Color borderColor,
    Color textColor,
    Color subColor, {
    required String badge,
  }) {
    final title = (recipe['title'] ?? recipe['name'] ?? 'Món ăn').toString();
    final kcal = (recipe['kcal'] ?? recipe['calories'] ?? 0).toString();
    final protein = (recipe['protein'] ?? 0).toString();

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        leading: const CircleAvatar(
          backgroundColor: Color(0xFFFFEDD5),
          child: Icon(Icons.soup_kitchen_rounded, color: Color(0xFFEA580C)),
        ),
        title: Text(
          title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: GoogleFonts.inter(fontSize: 13.5, fontWeight: FontWeight.w700, color: textColor),
        ),
        subtitle: Text(
          '$badge • $kcal kcal • ${protein}g đạm',
          style: TextStyle(fontSize: 12, color: subColor),
        ),
        trailing: ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF0F766E),
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            elevation: 0,
          ),
          onPressed: () => _openCookingScreen(recipe: recipe),
          child: const Text('Nấu', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
        ),
        onTap: () => _openCookingScreen(recipe: recipe),
      ),
    );
  }
}
