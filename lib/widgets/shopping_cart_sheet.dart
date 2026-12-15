import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../screens/smart_fridge_screen.dart';
import '../services/ai/ingredient_normalizer.dart';
import '../services/ai/nutrigym_chat_service.dart';
import '../services/api_service.dart';
import '../services/meal_plan_service.dart';
import '../services/settings_service.dart';
import '../theme/app_theme.dart';

class ShoppingCartSheet {
  static const MethodChannel _widgetChannel = MethodChannel('com.example.gymer_app/widget');
  static const String _manualCartKey = 'eatgym_manual_cart_items';

  static Future<void> _syncWidget(List<Map<String, String>> items) async {
    try {
      final lines = items
          .map((m) => '${m['name']}${(m['amount'] ?? '').isNotEmpty ? ' (${m['amount']})' : ''}')
          .toList();
      await _widgetChannel.invokeMethod('updateShoppingWidget', {'items': lines});
    } catch (_) {}
  }

  static String _normalizeCartIngredient(String rawName) {
    final raw = IngredientNormalizer.toRawGroceryIngredient(rawName);
    return IngredientNormalizer.canonicalizeName(raw);
  }

  /// Thêm danh sách nguyên liệu vào Giỏ hàng đi chợ (SharedPreferences) và đồng bộ Widget.
  static Future<int> addItemsToCart(List<Map<String, String>> newItems) async {
    final prefs = await SharedPreferences.getInstance();
    final rawManual = prefs.getString(_manualCartKey);
    final List<Map<String, String>> manualItems = [];
    if (rawManual != null && rawManual.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawManual) as List;
        for (final item in decoded) {
          if (item is Map) {
            final cleanName = _normalizeCartIngredient((item['name'] ?? '').toString());
            final amt = (item['amount'] ?? '').toString().trim();
            if (cleanName.isEmpty ||
                IngredientNormalizer.isFinishedDishName(cleanName) ||
                amt == '1 phần') {
              continue;
            }
            manualItems.add({
              'name': cleanName,
              'amount': amt,
              'source': 'manual',
            });
          }
        }
      } catch (_) {}
    }

    int addedCount = 0;
    for (final item in newItems) {
      final rawName = (item['name'] ?? '').toString().trim();
      final name = _normalizeCartIngredient(rawName);
      final amount = (item['amount'] ?? '').toString().trim();
      if (name.isEmpty ||
          IngredientNormalizer.isFinishedDishName(name) ||
          amount == '1 phần' ||
          amount == '0g' ||
          amount == '0') {
        continue;
      }
      final norm = IngredientNormalizer.removeDiacritics(name.toLowerCase()).trim();
      final existingIdx = manualItems.indexWhere(
        (m) => IngredientNormalizer.removeDiacritics((m['name'] ?? '').toLowerCase()).trim() == norm,
      );
      if (existingIdx != -1) {
        if (amount.isNotEmpty) {
          manualItems[existingIdx]['amount'] = amount;
        }
      } else {
        manualItems.add({'name': name, 'amount': amount, 'source': 'manual'});
        addedCount++;
      }
    }

    await prefs.setString(_manualCartKey, jsonEncode(manualItems));
    await _syncWidget(manualItems);
    return addedCount > 0 ? addedCount : manualItems.length;
  }

  static Future<void> show(BuildContext context) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primaryColor = SettingsService.instance.currentColor;

    // 1. Load manual cart items (lọc sạch món thành phẩm cũ nếu có)
    final prefs = await SharedPreferences.getInstance();
    final rawManual = prefs.getString(_manualCartKey);
    final List<Map<String, String>> manualItems = [];
    bool hadDirtyManual = false;
    if (rawManual != null && rawManual.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawManual) as List;
        for (final item in decoded) {
          if (item is Map) {
            final rawName = (item['name'] ?? '').toString();
            final amt = (item['amount'] ?? '').toString().trim();
            final cleanName = _normalizeCartIngredient(rawName);
            if (cleanName.isEmpty ||
                IngredientNormalizer.isFinishedDishName(cleanName) ||
                amt == '1 phần') {
              hadDirtyManual = true;
              continue;
            }
            if (cleanName != rawName.trim()) hadDirtyManual = true;
            manualItems.add({
              'name': cleanName,
              'amount': amt,
              'source': 'manual',
            });
          }
        }
      } catch (_) {}
    }
    if (hadDirtyManual) {
      await prefs.setString(_manualCartKey, jsonEncode(manualItems));
    }

    // 2. Load planned meals & compare against SmartFridge
    final plans = await MealPlanService.loadPlans();
    final fridgeNames = SmartFridgeScreen.sessionIngredients
        .map((i) => IngredientNormalizer.removeDiacritics((i['name'] ?? '').toString().toLowerCase()).trim())
        .where((s) => s.isNotEmpty)
        .toList();

    List<Map<String, dynamic>> recipesPool = [];
    if (plans.isNotEmpty) {
      try {
        recipesPool = await ApiService.getRecipes(limit: 120);
      } catch (_) {}
      final curated = NutriGymChatService.getSafeCuratedRecipes(
        activeAllergies: const [],
        activeMedical: const [],
      );
      recipesPool = [...recipesPool, ...curated];
    }

    final Map<String, Map<String, String>> neededMap = {};
    final Map<String, double> planAmounts = {};
    final Map<String, String> planUnits = {};
    final Map<String, String> planNames = {};

    for (final plan in plans) {
      if (plan.isCompleted) continue;
      final pNorm = IngredientNormalizer.removeDiacritics(plan.name.toLowerCase()).trim();
      final matchedRecipe = recipesPool.firstWhere(
        (r) {
          final rNorm = IngredientNormalizer.removeDiacritics((r['title'] ?? r['name'] ?? '').toString().toLowerCase()).trim();
          return rNorm.isNotEmpty && (rNorm.contains(pNorm) || pNorm.contains(rNorm));
        },
        orElse: () => <String, dynamic>{},
      );

      if (matchedRecipe.isNotEmpty && matchedRecipe['ingredients'] is List) {
        final baseKcal = (matchedRecipe['kcal'] as num?)?.toDouble() ?? 400.0;
        final double scale = (plan.kcal != null && plan.kcal! > 0 && baseKcal > 0)
            ? (plan.kcal! / baseKcal)
            : 1.0;

        for (final ing in (matchedRecipe['ingredients'] as List)) {
          final rawIngName = ing is Map ? (ing['name'] ?? '').toString().trim() : ing.toString().trim();
          final name = _normalizeCartIngredient(rawIngName);
          if (name.isEmpty || IngredientNormalizer.isFinishedDishName(name)) continue;

          final double baseAmt = ing is Map
              ? ((ing['amount'] is num)
                  ? (ing['amount'] as num).toDouble()
                  : (double.tryParse(ing['amount']?.toString() ?? '') ?? 0.0))
              : 100.0;
          if (baseAmt <= 0) continue;
          final unit = ing is Map ? (ing['unit'] ?? 'g').toString().trim() : 'g';
          final cName = IngredientNormalizer.removeDiacritics(name.toLowerCase()).trim();
          final inFridge = fridgeNames.any((f) => cName.contains(f) || f.contains(cName));
          if (inFridge) continue;

          planNames[cName] = name;
          planUnits[cName] = unit;
          planAmounts[cName] = (planAmounts[cName] ?? 0.0) + (baseAmt * scale);
        }
      }
    }

    for (final entry in planAmounts.entries) {
      final totalAmt = entry.value.ceil();
      if (totalAmt <= 0) continue;
      final unit = planUnits[entry.key] ?? 'g';
      neededMap[entry.key] = {
        'name': planNames[entry.key] ?? entry.key,
        'amount': '$totalAmt$unit',
        'source': 'plan',
      };
    }

    // Ưu tiên số lượng chính xác từ danh sách đi chợ người dùng vừa thêm từ Chatbot
    for (final m in manualItems) {
      final key = IngredientNormalizer.removeDiacritics((m['name'] ?? '').toLowerCase()).trim();
      if (key.isNotEmpty) {
        neededMap[key] = m;
      }
    }

    final List<Map<String, String>> cartItems = neededMap.values.toList();
    final Set<int> checkedIndices = {};
    final TextEditingController addCtrl = TextEditingController();
    _syncWidget(cartItems);

    if (!context.mounted) return;
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: isDark ? const Color(0xFF151B18) : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final bottomInset = MediaQuery.of(ctx).viewInsets.bottom;
            final bottomPad = MediaQuery.of(ctx).padding.bottom;
            return Padding(
              padding: EdgeInsets.only(bottom: bottomInset),
              child: Container(
                constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.8),
                padding: EdgeInsets.fromLTRB(20, 12, 20, 16 + bottomPad),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: isDark ? Colors.white24 : Colors.grey.shade300,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: primaryColor.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(Icons.shopping_cart_rounded, color: primaryColor, size: 22),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Giỏ hàng đi chợ (${cartItems.length})',
                                style: AppTypography.titleSmallBold(
                                  color: isDark ? Colors.white : AppColors.onSurface,
                                ),
                              ),
                              Text(
                                'Tổng hợp từ lịch ăn & mục bạn thêm',
                                style: AppTypography.labelCaption(
                                  color: isDark ? const Color(0xFF94A3B8) : AppColors.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (cartItems.isNotEmpty)
                          TextButton.icon(
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            onPressed: () {
                              setSheetState(() {
                                if (checkedIndices.length == cartItems.length) {
                                  checkedIndices.clear();
                                } else {
                                  checkedIndices
                                    ..clear()
                                    ..addAll(List.generate(cartItems.length, (i) => i));
                                }
                              });
                            },
                            icon: Icon(
                              checkedIndices.length == cartItems.length
                                  ? Icons.check_box_rounded
                                  : Icons.check_box_outline_blank_rounded,
                              size: 18,
                              color: primaryColor,
                            ),
                            label: Text(
                              checkedIndices.length == cartItems.length ? 'Bỏ chọn' : 'Tick tất cả',
                              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: primaryColor),
                            ),
                          ),
                        IconButton(
                          icon: Icon(Icons.sync_rounded, color: primaryColor),
                          tooltip: 'Đồng bộ Widget',
                          onPressed: () async {
                            await _syncWidget(cartItems);
                            if (ctx.mounted) {
                              ScaffoldMessenger.of(ctx).showSnackBar(
                                const SnackBar(
                                  content: Text('Đã đồng bộ giỏ hàng ra Widget màn hình chính!'),
                                  duration: Duration(seconds: 2),
                                ),
                              );
                            }
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    // Ô thêm món vào giỏ
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: addCtrl,
                            style: TextStyle(color: isDark ? Colors.white : AppColors.onSurface, fontSize: 14),
                            decoration: InputDecoration(
                              hintText: 'Thêm nguyên liệu cần mua...',
                              hintStyle: TextStyle(
                                color: isDark ? Colors.white38 : Colors.grey.shade500,
                                fontSize: 13,
                              ),
                              filled: true,
                              fillColor: isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9),
                              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                                borderSide: BorderSide.none,
                              ),
                            ),
                            onSubmitted: (_) async {
                              final text = addCtrl.text.trim();
                              if (text.isEmpty) return;
                              addCtrl.clear();
                              final newItem = {'name': text, 'amount': '', 'source': 'manual'};
                              manualItems.add(newItem);
                              await prefs.setString(_manualCartKey, jsonEncode(manualItems));
                              setSheetState(() {
                                cartItems.insert(0, newItem);
                              });
                              _syncWidget(cartItems);
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: primaryColor,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                          onPressed: () async {
                            final text = addCtrl.text.trim();
                            if (text.isEmpty) return;
                            addCtrl.clear();
                            final newItem = {'name': text, 'amount': '', 'source': 'manual'};
                            manualItems.add(newItem);
                            await prefs.setString(_manualCartKey, jsonEncode(manualItems));
                            setSheetState(() {
                              cartItems.insert(0, newItem);
                            });
                            _syncWidget(cartItems);
                          },
                          child: const Icon(Icons.add_rounded, size: 20),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Flexible(
                      child: cartItems.isEmpty
                          ? Padding(
                              padding: const EdgeInsets.symmetric(vertical: 28),
                              child: Center(
                                child: Text(
                                  'Giỏ hàng đang trống!\nThêm nguyên liệu ở trên hoặc lên lịch bữa ăn.',
                                  textAlign: TextAlign.center,
                                  style: AppTypography.bodyMedium(
                                    color: isDark ? const Color(0xFF94A3B8) : AppColors.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            )
                          : ListView.separated(
                              shrinkWrap: true,
                              itemCount: cartItems.length,
                              separatorBuilder: (_, _) => const SizedBox(height: 6),
                              itemBuilder: (_, idx) {
                                final item = cartItems[idx];
                                final checked = checkedIndices.contains(idx);
                                return InkWell(
                                  borderRadius: BorderRadius.circular(14),
                                  onTap: () {
                                    setSheetState(() {
                                      if (checked) {
                                        checkedIndices.remove(idx);
                                      } else {
                                        checkedIndices.add(idx);
                                      }
                                    });
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                    decoration: BoxDecoration(
                                      color: checked
                                          ? primaryColor.withValues(alpha: 0.1)
                                          : (isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC)),
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(
                                        color: checked
                                            ? primaryColor.withValues(alpha: 0.4)
                                            : (isDark ? Colors.white10 : const Color(0xFFE2E8F0)),
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        Icon(
                                          checked ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                                          color: checked ? primaryColor : (isDark ? Colors.white38 : Colors.grey),
                                          size: 20,
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Text(
                                            item['name'] ?? '',
                                            style: TextStyle(
                                              fontSize: 14,
                                              fontWeight: FontWeight.w500,
                                              color: isDark ? Colors.white : AppColors.onSurface,
                                              decoration: checked ? TextDecoration.lineThrough : null,
                                            ),
                                          ),
                                        ),
                                        if ((item['amount'] ?? '').isNotEmpty)
                                          Text(
                                            item['amount']!,
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: isDark ? const Color(0xFF94A3B8) : AppColors.onSurfaceVariant,
                                            ),
                                          ),
                                        if (item['source'] == 'manual') ...[
                                          const SizedBox(width: 6),
                                          GestureDetector(
                                            onTap: () async {
                                              final removedName = item['name'];
                                              manualItems.removeWhere((m) => m['name'] == removedName);
                                              await prefs.setString(_manualCartKey, jsonEncode(manualItems));
                                              setSheetState(() {
                                                cartItems.removeAt(idx);
                                                checkedIndices.remove(idx);
                                              });
                                              _syncWidget(cartItems);
                                            },
                                            child: Icon(
                                              Icons.close_rounded,
                                              size: 18,
                                              color: isDark ? Colors.white38 : Colors.grey,
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                    ),
                    if (checkedIndices.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: primaryColor,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 13),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                          ),
                          icon: const Icon(Icons.kitchen_rounded, size: 18),
                          label: Text('Đã mua (${checkedIndices.length}) — Cho vào Tủ lạnh'),
                          onPressed: () async {
                            final purchased = checkedIndices.map((i) => cartItems[i]).toList();
                            final added = await SmartFridgeScreen.addPurchasedItemsToFridge(purchased);
                            for (final p in purchased) {
                              manualItems.removeWhere((m) => m['name'] == p['name']);
                            }
                            await prefs.setString(_manualCartKey, jsonEncode(manualItems));
                            if (ctx.mounted) Navigator.pop(ctx);
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text('🧊 Đã cất $added món vừa mua vào Tủ lạnh!'),
                                  backgroundColor: primaryColor,
                                ),
                              );
                            }
                          },
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}
