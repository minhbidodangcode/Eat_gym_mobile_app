import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:google_fonts/google_fonts.dart';

import 'package:image_picker/image_picker.dart';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../theme/app_theme.dart';
import '../widgets/app_motion.dart';
import '../services/api_service.dart';
import '../services/settings_service.dart';

import '../services/ai/ai_service_factory.dart';
import '../services/ai/dietary_safety_service.dart';
import '../services/ai/ingredient_normalizer.dart';
import '../services/ai/providers/local_docker_food_recognition_service.dart';

import '../widgets/shopping_cart_sheet.dart';
import '../widgets/voice_ingredient_sheet.dart';

import '../models/voice_ingredient_result.dart';

import 'cooking_timer_screen.dart';

import '../main.dart';

/// Helper tự động phân loại nguyên liệu vào Ngăn Đông hoặc Ngăn Mát

class FridgeClassifier {

  static const String freezer = 'freezer'; // Ngăn đông (-18°C)

  static const String cooler = 'cooler';   // Ngăn mát (4°C)

  static String classify(String name, {String? category}) {

    final lower = name.toLowerCase().trim();

    final catLower = (category ?? '').toLowerCase().trim();

    // Thịt, cá, hải sản, đồ đông lạnh -> Ngăn đông

    final freezerKeywords = [

      'thịt', 'bò', 'heo', 'gà', 'lợn', 'cá', 'tôm', 'mực', 'cua',

      'hải sản', 'sườn', 'băm', 'phi lê', 'nghêu', 'sò', 'ốc', 'vịt',

      'lạp xưởng', 'chả lụa', 'xúc xích', 'kem', 'đông lạnh', 'beef',

      'pork', 'chicken', 'fish', 'shrimp', 'crab', 'seafood', 'steak',

      'meat', 'salmon', 'tuna', 'chops', 'ribs', 'duck', 'lamb'

    ];

    for (final kw in freezerKeywords) {

      if (lower.contains(kw)) {

        return freezer;

      }

    }

    if (catLower == 'protein' && (lower.contains('thịt') || lower.contains('cá') || lower.contains('tôm'))) {

      return freezer;

    }

    // Mặc định rau củ, quả, trứng, sữa, nước sốt, gia vị, đậu hũ -> Ngăn mát

    return cooler;

  }

}

/// Màn hình Tủ Lạnh Thông Minh EatGym (Thay thế trang quét)

class SmartFridgeScreen extends StatefulWidget {

  // Đồng bộ với session của app

  static List<Map<String, dynamic>> sessionIngredients = [];

  const SmartFridgeScreen({super.key});

  static DateTime defaultExpiryFor(String name, String compartment) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    if (compartment == FridgeClassifier.freezer) {
      return today.add(const Duration(days: 30));
    }
    final n = IngredientNormalizer.removeDiacritics(name.toLowerCase());
    if (RegExp(r'(thit|bo|heo|lon|ga|vit|ca|tom|muc|cua|hai san|trung|sua)').hasMatch(n)) {
      return today.add(const Duration(days: 3));
    }
    if (RegExp(r'(rau|cai|xa lach|dua|ca chua|nam|mang tay|hoa qua|trai cay)').hasMatch(n)) {
      return today.add(const Duration(days: 5));
    }
    return today.add(const Duration(days: 7));
  }

  static int? daysUntilExpiry(Map<String, dynamic> item) {
    final raw = item['expiryDate']?.toString();
    if (raw == null || raw.isEmpty) return null;
    final parsed = DateTime.tryParse(raw);
    if (parsed == null) return null;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final expDay = DateTime(parsed.year, parsed.month, parsed.day);
    return expDay.difference(today).inDays;
  }

  static String formatFridgeBadge(Map<String, dynamic> item) {
    final name = (item['name'] ?? '').toString();
    final norm = IngredientNormalizer.removeDiacritics(name.toLowerCase()).trim();
    final int qty = (item['quantity'] as num?)?.toInt() ?? 1;
    final int perPortion = (item['gramsPerPortion'] as num?)?.toInt() ?? 150;
    final int weight = (item['weight'] as num?)?.toInt() ?? (qty * perPortion);

    if (item['isMealPrepBox'] == true) {
      return '${qty}hộp • ${perPortion}g';
    }

    final isCountable = RegExp(
      r'\b(trung|banh mi|banh thoi|banh wrap|banh quy|chuoi|tao|cam|le|oi|hop|lon|chai|goi|bun nua|sua chua|sua tuoi|whey|thanh protein|mieng)\b',
    ).hasMatch(norm);
    if (isCountable) {
      return 'x$qty';
    }
    if (weight >= 1000) {
      final kg = weight / 1000;
      final kgStr = (weight % 1000 == 0) ? kg.toStringAsFixed(0) : kg.toStringAsFixed(1);
      return '${kgStr}kg';
    }
    return '${weight}g';
  }

  /// Cất các hộp nhựa Meal Prep đã nấu xong vào Ngăn đông Tủ lạnh (gắn tag Hộp Meal Prep).
  static Future<int> storeMealPrepBoxesToFreezer(List<Map<String, dynamic>> boxes) async {
    if (boxes.isEmpty) return 0;
    final prefs = await SharedPreferences.getInstance();
    final storageKey = await _resolveUserFridgeKey();
    final savedJson = prefs.getString(storageKey);

    List<Map<String, dynamic>> items = [];
    if (savedJson != null && savedJson.isNotEmpty) {
      try {
        final decoded = jsonDecode(savedJson);
        if (decoded is List) {
          items = decoded.map((e) => Map<String, dynamic>.from(e)).toList();
        }
      } catch (_) {}
    }

    int addedCount = 0;
    for (final box in boxes) {
      final rawName = (box['name'] ?? 'Món Meal Prep').toString().trim();
      final boxCount = (box['boxCount'] as num?)?.toInt() ?? 1;
      final cookedPerBoxG = (box['cookedPerBoxG'] as num?)?.toInt() ?? 150;
      if (rawName.isEmpty || boxCount <= 0) continue;

      final boxTitle = 'Hộp $rawName';
      final normTitle = IngredientNormalizer.removeDiacritics(boxTitle.toLowerCase()).trim();

      final existingIdx = items.indexWhere(
        (i) =>
            i['isMealPrepBox'] == true &&
            IngredientNormalizer.removeDiacritics((i['name'] ?? '').toString().toLowerCase()).trim() == normTitle,
      );

      if (existingIdx != -1) {
        final existing = items[existingIdx];
        final oldQty = (existing['quantity'] as num?)?.toInt() ?? 1;
        final newQty = oldQty + boxCount;
        existing['quantity'] = newQty;
        existing['gramsPerPortion'] = cookedPerBoxG;
        existing['weight'] = newQty * cookedPerBoxG;
        existing['compartment'] = FridgeClassifier.freezer;
      } else {
        items.insert(0, {
          'id': 'mealprep_box_${DateTime.now().millisecondsSinceEpoch}_$addedCount',
          'name': boxTitle,
          'icon': '🍱',
          'isMealPrepBox': true,
          'tag': 'Hộp Meal Prep',
          'cookingMethod': (box['cookingMethod'] ?? 'Meal Prep cấp đông').toString(),
          'compartment': FridgeClassifier.freezer,
          'quantity': boxCount,
          'gramsPerPortion': cookedPerBoxG,
          'weight': boxCount * cookedPerBoxG,
          'unit': 'g',
          'kcalPer100g': (box['kcalPerBox'] as num?)?.toInt() ?? 140,
          'protein': (box['proteinPerBox'] as num?)?.toInt() ?? 15,
          'carbs': (box['carbsPerBox'] as num?)?.toInt() ?? 10,
          'fat': (box['fatPerBox'] as num?)?.toInt() ?? 4,
          'addedAt': DateTime.now().toIso8601String(),
        });
      }
      addedCount++;
    }

    if (addedCount > 0) {
      await prefs.setString(storageKey, jsonEncode(items));
      sessionIngredients = List<Map<String, dynamic>>.from(items);
      final batchApi = boxes.map((box) {
        final rawName = (box['name'] ?? 'Món Meal Prep').toString().trim();
        final boxCount = (box['boxCount'] as num?)?.toInt() ?? 1;
        final cookedPerBoxG = (box['cookedPerBoxG'] as num?)?.toInt() ?? 150;
        return {
          'name': 'Hộp $rawName',
          'quantity': boxCount * cookedPerBoxG,
          'unit': 'g',
          'calories': (box['kcalPerBox'] as num?)?.toInt() ?? 140,
          'protein': (box['proteinPerBox'] as num?)?.toInt() ?? 15,
          'carbs': (box['carbsPerBox'] as num?)?.toInt() ?? 10,
          'fat': (box['fatPerBox'] as num?)?.toInt() ?? 4,
          'category': 'freezer',
          'icon': '🍱',
        };
      }).toList();
      ApiService.addInventoryBatch(batchApi).catchError((_) => <String, dynamic>{});
      fridgeRevisionNotifier.value++;
    }
    return addedCount;
  }

  static final ValueNotifier<int> fridgeRevisionNotifier = ValueNotifier<int>(0);

  /// Kiểm tra danh sách nguyên liệu còn thiếu trong Tủ lạnh trước khi nấu.
  static Future<List<Map<String, String>>> checkMissingIngredientsForRecipe(
    List<dynamic> recipeIngredients,
  ) async {
    if (recipeIngredients.isEmpty) return [];
    final prefs = await SharedPreferences.getInstance();
    final storageKey = await _resolveUserFridgeKey();
    final savedJson = prefs.getString(storageKey);

    List<Map<String, dynamic>> fridgeItems = [];
    if (savedJson != null && savedJson.isNotEmpty) {
      try {
        final decoded = jsonDecode(savedJson);
        if (decoded is List) {
          fridgeItems = decoded.map((e) => Map<String, dynamic>.from(e)).toList();
        }
      } catch (_) {}
    } else if (sessionIngredients.isNotEmpty) {
      fridgeItems = List<Map<String, dynamic>>.from(sessionIngredients);
    }

    final fridgeNorms = fridgeItems
        .map((f) => IngredientNormalizer.removeDiacritics((f['name'] ?? '').toString().toLowerCase()))
        .where((s) => s.isNotEmpty)
        .toList();

    const skipSeasonings = [
      'nuoc loc', 'nuoc soi', 'muoi', 'tieu', 'duong', 'dau an', 'dau o liu',
      'nuoc mam', 'nuoc tuong', 'xi dau', 'hat nem', 'toi', 'gung', 'hanh la', 'ot',
    ];

    final List<Map<String, String>> missing = [];
    final Set<String> seen = {};

    for (final ing in recipeIngredients) {
      String rawName = '';
      String amtStr = '150g';
      if (ing is Map) {
        rawName = (ing['name'] ?? ing['ingredient_name'] ?? '').toString().trim();
        final amt = ing['amount']?.toString().trim() ?? '';
        final unit = ing['unit']?.toString().trim() ?? 'g';
        if (amt.isNotEmpty) {
          amtStr = unit.startsWith('g sống') ? '${amt}g' : '$amt$unit';
        }
      } else if (ing != null) {
        rawName = ing.toString().trim();
      }
      if (rawName.isEmpty) continue;

      final cleanName = IngredientNormalizer.canonicalizeName(
        IngredientNormalizer.toRawGroceryIngredient(
          rawName.replaceAll(RegExp(r'\s*\([^)]*\)\s*'), ' ').trim(),
        ),
      );
      final norm = IngredientNormalizer.removeDiacritics(cleanName.toLowerCase()).trim();
      if (norm.length < 2 || skipSeasonings.any((k) => norm == k || norm.contains(k))) {
        continue;
      }

      final hasInFridge = fridgeNorms.any(
        (fn) => fn.contains(norm) || norm.contains(fn),
      );
      if (!hasInFridge && seen.add(norm)) {
        missing.add({'name': cleanName, 'amount': amtStr});
      }
    }
    return missing;
  }

  /// Chỉ cho nấu khi đã có đủ nguyên liệu trong tủ lạnh; thiếu thì cho vào giỏ hoặc mua online.
  static Future<bool> ensureIngredientsBeforeCooking(
    BuildContext context,
    Map<String, dynamic> recipe,
  ) async {
    List<dynamic> ings = [];
    if (recipe['ingredients'] is List && (recipe['ingredients'] as List).isNotEmpty) {
      ings = recipe['ingredients'] as List;
    } else if (recipe['ingredientsText'] is String && (recipe['ingredientsText'] as String).trim().isNotEmpty) {
      ings = (recipe['ingredientsText'] as String)
          .split(RegExp(r'[,;\n]+'))
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
    } else {
      final title = (recipe['title'] ?? recipe['name'] ?? '').toString().trim();
      if (title.isNotEmpty) {
        final parts = title.split(RegExp(r'[,&+]|\bkèm\b|\bvới\b|\bnấu\b|\bsốt\b|\bxào\b|\bhấp\b|\báp chảo\b|\bcuộn\b', caseSensitive: false));
        for (final p in parts) {
          final raw = IngredientNormalizer.toRawGroceryIngredient(p.trim());
          final canon = IngredientNormalizer.canonicalizeName(raw);
          if (canon.length >= 3 && !IngredientNormalizer.isFinishedDishName(canon)) {
            ings.add(canon);
          }
        }
      }
    }
    if (ings.isEmpty) return true;

    final missing = await checkMissingIngredientsForRecipe(ings);
    if (missing.isEmpty) return true;
    if (!context.mounted) return false;

    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Row(
          children: [
            Icon(Icons.kitchen_rounded, color: Colors.orange),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Tủ lạnh chưa đủ nguyên liệu',
                style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: double.maxFinite,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Để bắt đầu nấu món này, bạn cần bổ sung ${missing.length} nguyên liệu còn thiếu vào tủ lạnh:',
                style: const TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 10),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 200),
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: missing.length,
                  itemBuilder: (_, i) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      children: [
                        const Icon(Icons.circle, size: 6, color: Colors.orange),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            missing[i]['name'] ?? '',
                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                          ),
                        ),
                        Text(
                          missing[i]['amount'] ?? '',
                          style: const TextStyle(fontSize: 12, color: Colors.grey),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0F766E),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              icon: const Icon(Icons.add_shopping_cart_rounded, size: 18),
              label: const Text('Thêm vào Giỏ hàng đi chợ', style: TextStyle(fontWeight: FontWeight.w700)),
              onPressed: () async {
                final added = await ShoppingCartSheet.addItemsToCart(missing);
                if (ctx.mounted) Navigator.pop(ctx);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('🛒 Đã thêm $added nguyên liệu thiếu vào Giỏ hàng đi chợ!'),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                  ShoppingCartSheet.show(context);
                }
              },
            ),
          ),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              icon: const Icon(Icons.local_mall_outlined, size: 18),
              label: const Text('Mua online (Bách Hóa Xanh)', style: TextStyle(fontWeight: FontWeight.w700)),
              onPressed: () async {
                final q = Uri.encodeComponent(missing.map((e) => e['name']).take(3).join(' '));
                final url = Uri.parse('https://www.bachhoaxanh.com/tim-kiem?key=$q');
                Navigator.pop(ctx);
                await launchUrl(url, mode: LaunchMode.externalApplication);
              },
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Đóng'),
          ),
        ],
      ),
    );
    return false;
  }

  static Future<String> _resolveUserFridgeKey() async {
    final userId = await ApiService.getUserId() ?? 'guest';
    return 'smart_fridge_items_$userId';
  }

  /// Trừ 1 phần nguyên liệu đã dùng khỏi tủ lạnh sau khi nấu xong
  static Future<int> deductRecipeIngredients(List<dynamic> recipeIngredients) async {
    if (recipeIngredients.isEmpty) return 0;
    try {
      final prefs = await SharedPreferences.getInstance();
      final userKey = await _resolveUserFridgeKey();
      final jsonStr = prefs.getString(userKey);
      if (jsonStr == null || jsonStr.isEmpty) return 0;
      final List<dynamic> decoded = jsonDecode(jsonStr);
      final items = decoded.map((e) => Map<String, dynamic>.from(e)).toList();

      String clean(String s) => IngredientNormalizer.removeDiacritics(s.toLowerCase())
          .replaceAll(RegExp(r'(tuoi|nac|phi le|dong hop|hop|xay|kho)'), '')
          .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();

      int deductedCount = 0;
      for (final ing in recipeIngredients) {
        final rawName = ing is Map ? (ing['name'] ?? '').toString() : ing.toString();
        final cIng = clean(rawName);
        if (cIng.isEmpty) continue;

        final idx = items.indexWhere((f) {
          final cf = clean((f['name'] ?? '').toString());
          if (cf.isEmpty) return false;
          return cIng.contains(cf) || cf.contains(cIng);
        });

        if (idx != -1) {
          deductedCount++;
          final curQty = (items[idx]['quantity'] as num?)?.toInt() ?? 1;
          if (curQty <= 1) {
            final removed = items.removeAt(idx);
            if (removed['id'] != null) {
              ApiService.deleteInventoryItem(removed['id'].toString()).catchError((_) => <String, dynamic>{});
            }
          } else {
            final newQty = curQty - 1;
            final perPortion = (items[idx]['gramsPerPortion'] as num?)?.toInt() ?? 150;
            items[idx]['quantity'] = newQty;
            items[idx]['weight'] = newQty * perPortion;
          }
        }
      }

      if (deductedCount > 0) {
        await prefs.setString(userKey, jsonEncode(items));
        sessionIngredients = List<Map<String, dynamic>>.from(items);
      }
      return deductedCount;
    } catch (_) {
      return 0;
    }
  }

  /// Cất các nguyên liệu vừa mua từ Danh sách đi chợ vào Tủ lạnh (tự động gộp trùng)
  static Future<int> addPurchasedItemsToFridge(List<Map<String, String>> purchased) async {
    if (purchased.isEmpty) return 0;
    try {
      final prefs = await SharedPreferences.getInstance();
      final userKey = await _resolveUserFridgeKey();
      final jsonStr = prefs.getString(userKey);
      final List<Map<String, dynamic>> items = (jsonStr != null && jsonStr.isNotEmpty)
          ? (jsonDecode(jsonStr) as List).map((e) => Map<String, dynamic>.from(e)).toList()
          : <Map<String, dynamic>>[];

      String norm(String s) => IngredientNormalizer.removeDiacritics(s.toLowerCase()).trim();

      int added = 0;
      for (final p in purchased) {
        final rawName = (p['name'] ?? '').trim();
        if (rawName.isEmpty) continue;
        final details = IngredientNormalizer.getIngredientDetails(rawName);
        final displayName = details['vi']?.toString() ?? rawName;
        final key = norm(displayName);
        final comp = FridgeClassifier.classify(displayName);

        final existingIdx = items.indexWhere((i) => norm((i['name'] ?? '').toString()) == key);
        if (existingIdx != -1) {
          final oldQty = (items[existingIdx]['quantity'] as num?)?.toInt() ?? 1;
          final perPortion = (items[existingIdx]['gramsPerPortion'] as num?)?.toInt() ?? 150;
          final newQty = oldQty + 1;
          items[existingIdx]['quantity'] = newQty;
          items[existingIdx]['weight'] = newQty * perPortion;
        } else {
          items.insert(0, {
            'id': 'fridge_${DateTime.now().microsecondsSinceEpoch}_$added',
            'name': displayName,
            'icon': details['icon']?.toString() ?? IngredientNormalizer.detectIcon(displayName),
            'quantity': 1,
            'gramsPerPortion': 150,
            'weight': 150,
            'unit': 'g',
            'compartment': comp,
            'expiryDate': defaultExpiryFor(displayName, comp).toIso8601String(),
            'kcalPer100g': (details['kcal'] as num?)?.toInt() ?? 100,
            'protein': (details['protein'] as num?)?.toInt() ?? 15,
            'carbs': (details['carbs'] as num?)?.toInt() ?? 5,
            'fat': (details['fat'] as num?)?.toInt() ?? 3,
          });
        }
        added++;
      }

      if (added > 0) {
        await prefs.setString(userKey, jsonEncode(items));
        sessionIngredients = List<Map<String, dynamic>>.from(items);
      }
      return added;
    } catch (_) {
      return 0;
    }
  }

  /// Cất danh sách nguyên liệu từ màn hình ngoài (VD: ScanScreen) có kèm khối lượng thực tế
  static Future<int> addExternalIngredients(List<Map<String, dynamic>> newItems) async {
    if (newItems.isEmpty) return 0;
    try {
      final prefs = await SharedPreferences.getInstance();
      final userKey = await _resolveUserFridgeKey();
      final jsonStr = prefs.getString(userKey);
      final List<Map<String, dynamic>> items = (jsonStr != null && jsonStr.isNotEmpty)
          ? (jsonDecode(jsonStr) as List).map((e) => Map<String, dynamic>.from(e)).toList()
          : <Map<String, dynamic>>[];

      String norm(String s) => IngredientNormalizer.removeDiacritics(s.toLowerCase()).trim();
      int added = 0;
      final batchApi = <Map<String, dynamic>>[];

      for (int i = 0; i < newItems.length; i++) {
        final it = newItems[i];
        final rawName = (it['name'] ?? '').toString().trim();
        if (rawName.isEmpty) continue;
        final details = IngredientNormalizer.getIngredientDetails(rawName);
        final displayName = details['vi']?.toString() ?? rawName;
        final key = norm(displayName);
        final int qty = (it['quantity'] as num?)?.toInt() ?? 1;
        final int gpp = (it['gramsPerPortion'] as num?)?.toInt() ?? 150;
        final int itemWeight = (it['weight'] as num?)?.toInt() ?? (qty * gpp);
        final comp = FridgeClassifier.classify(displayName);

        final existingIdx = items.indexWhere((f) => norm((f['name'] ?? '').toString()) == key);
        if (existingIdx != -1) {
          final oldQty = (items[existingIdx]['quantity'] as num?)?.toInt() ?? 1;
          final oldWeight = (items[existingIdx]['weight'] as num?)?.toInt() ?? (oldQty * 150);
          final newQty = oldQty + qty;
          final newWeight = oldWeight + itemWeight;
          items[existingIdx]['quantity'] = newQty;
          items[existingIdx]['weight'] = newWeight;
          items[existingIdx]['gramsPerPortion'] = (newWeight / newQty).round();
        } else {
          final itemMap = {
            'id': 'fridge_${DateTime.now().microsecondsSinceEpoch}_ext_$i',
            'name': displayName,
            'icon': details['icon']?.toString() ?? IngredientNormalizer.detectIcon(displayName),
            'quantity': qty,
            'gramsPerPortion': gpp,
            'weight': itemWeight,
            'unit': (it['unit'] ?? 'g').toString(),
            'compartment': comp,
            'expiryDate': defaultExpiryFor(displayName, comp).toIso8601String(),
            'kcalPer100g': (details['kcal'] as num?)?.toInt() ?? 100,
            'protein': (details['protein'] as num?)?.toInt() ?? 15,
            'carbs': (details['carbs'] as num?)?.toInt() ?? 5,
            'fat': (details['fat'] as num?)?.toInt() ?? 3,
          };
          items.insert(0, itemMap);
          batchApi.add({
            'name': itemMap['name'],
            'quantity': itemMap['weight'],
            'unit': itemMap['unit'],
            'calories': itemMap['kcalPer100g'],
            'protein': itemMap['protein'],
            'carbs': itemMap['carbs'],
            'fat': itemMap['fat'],
            'category': comp == FridgeClassifier.freezer ? 'freezer' : 'cooler',
            'icon': itemMap['icon'],
          });
        }
        added++;
      }

      if (added > 0) {
        await prefs.setString(userKey, jsonEncode(items));
        sessionIngredients = List<Map<String, dynamic>>.from(items);
        if (batchApi.isNotEmpty) {
          ApiService.addInventoryBatch(batchApi).catchError((_) => <String, dynamic>{});
        }
      }
      return added;
    } catch (_) {
      return 0;
    }
  }

  @override

  State<SmartFridgeScreen> createState() => _SmartFridgeScreenState();

}

class _SmartFridgeScreenState extends State<SmartFridgeScreen> {
  static List<Map<String, dynamic>>? _cachedAllRecipes;
  static List<Map<String, dynamic>>? _cachedDbIngredients;

  static const String _prefsKey = 'eatgym_smart_fridge_items_v4';

  List<Map<String, dynamic>> _fridgeItems = [];

  final Set<String> _selectedItemIds = {};

  bool _isLoading = true;
  bool _isDraggingIngredient = false;

  @override
  void initState() {
    super.initState();
    SmartFridgeScreen.fridgeRevisionNotifier.addListener(_onFridgeRevision);
    _loadFridgeItems();
    _preloadDbIngredients();
  }

  void _onFridgeRevision() {
    if (mounted) {
      _loadFridgeItems();
    }
  }

  @override
  void dispose() {
    SmartFridgeScreen.fridgeRevisionNotifier.removeListener(_onFridgeRevision);
    super.dispose();
  }

  Future<void> _preloadDbIngredients() async {
    try {
      final items = await ApiService.getIngredients();
      if (items.isNotEmpty) {
        _cachedDbIngredients = items;
      }
    } catch (_) {}
  }

  Future<String> _getUserFridgeKey() async {
    final userId = await ApiService.getUserId() ?? 'guest';
    return 'smart_fridge_items_$userId';
  }

  /// Tải danh sách nguyên liệu từ backend API hoặc bộ nhớ riêng của tài khoản
  Future<void> _loadFridgeItems() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      // Xóa khóa mock dùng chung cũ 'eatgym_smart_fridge_items_v4' nếu còn lưu trên máy
      if (prefs.containsKey(_prefsKey)) {
        await prefs.remove(_prefsKey);
      }

      final userKey = await _getUserFridgeKey();
      bool loadedFromApi = false;

      // Đọc trước các hộp Meal Prep đã lưu cục bộ để không bị API ghi đè mất
      final List<Map<String, dynamic>> localMealPrepBoxes = [];
      final preLocalJson = prefs.getString(userKey);
      if (preLocalJson != null && preLocalJson.isNotEmpty) {
        try {
          final decoded = jsonDecode(preLocalJson);
          if (decoded is List) {
            for (final item in decoded) {
              if (item is Map && item['isMealPrepBox'] == true) {
                localMealPrepBoxes.add(Map<String, dynamic>.from(item));
              }
            }
          }
        } catch (_) {}
      }

      // 1. Đồng bộ từ cơ sở dữ liệu thật của tài khoản (GET /api/inventory)
      try {
        final res = await ApiService.getInventory();
        if (res['items'] != null) {
          final List<dynamic> itemsList = res['items'];
          _fridgeItems = itemsList.map((e) {
            final name = e['name']?.toString() ?? '';
            final isBox = name.startsWith('Hộp ');
            final cat = e['category']?.toString();
            final comp = (cat == 'freezer' || isBox)
                ? FridgeClassifier.freezer
                : (cat == 'cooler' ? FridgeClassifier.cooler : FridgeClassifier.classify(name));
            var icon = e['icon']?.toString();
            if (isBox) {
              icon = '🍱';
            } else if (icon == null || icon.isEmpty || icon == '🥗') {
              final detected = IngredientNormalizer.detectIcon(name);
              if (detected != '🥗') {
                icon = detected;
              } else {
                icon = icon ?? '🥗';
              }
            }
            final qtyVal = (e['quantity'] as num?)?.toInt() ?? 1;
            return <String, dynamic>{
              'id': e['id']?.toString() ?? 'inv_${DateTime.now().microsecondsSinceEpoch}',
              'name': name,
              'icon': icon,
              if (isBox) 'isMealPrepBox': true,
              if (isBox) 'tag': 'Hộp Meal Prep',
              'weight': qtyVal,
              if (isBox) 'quantity': 1,
              if (isBox) 'gramsPerPortion': qtyVal,
              'unit': e['unit']?.toString() ?? 'g',
              'compartment': comp,
              'kcalPer100g': (e['calories'] as num?)?.toInt() ?? 0,
              'protein': (e['protein'] as num?)?.toInt() ?? 0,
              'carbs': (e['carbs'] as num?)?.toInt() ?? 0,
              'fat': (e['fat'] as num?)?.toInt() ?? 0,
            };
          }).toList();

          // Giữ lại các hộp Meal Prep cục bộ (kèm số hộp chuẩn) nếu API chưa kịp có hoặc mất trường
          for (final box in localMealPrepBoxes) {
            final bNorm = IngredientNormalizer.removeDiacritics((box['name'] ?? '').toString().toLowerCase()).trim();
            final existingApiIdx = _fridgeItems.indexWhere(
              (f) => IngredientNormalizer.removeDiacritics((f['name'] ?? '').toString().toLowerCase()).trim() == bNorm,
            );
            if (existingApiIdx != -1) {
              _fridgeItems[existingApiIdx] = box;
            } else {
              _fridgeItems.insert(0, box);
            }
          }

          await prefs.setString(userKey, jsonEncode(_fridgeItems));
          loadedFromApi = true;
        }
      } catch (_) {
        // Mất mạng hoặc chạy offline
      }

      // 2. Nếu không lấy được từ API, fallback về bộ nhớ cục bộ CỦA TÀI KHOẢN ĐÓ
      if (!loadedFromApi) {
        final jsonStr = prefs.getString(userKey);
        if (jsonStr != null && jsonStr.isNotEmpty) {
          final List<dynamic> decoded = jsonDecode(jsonStr);
          _fridgeItems = decoded.map((e) => Map<String, dynamic>.from(e)).toList();
        } else {
          // Tài khoản mới chưa thêm món -> Tủ lạnh trống hoàn toàn
          _fridgeItems = [];
        }
      }
    } catch (_) {
      _fridgeItems = [];
    }

    _syncToGlobalSession();
    if (mounted) {
      setState(() => _isLoading = false);
    }
  }
  Future<void> _saveFridgeItems() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final userKey = await _getUserFridgeKey();
      await prefs.setString(userKey, jsonEncode(_fridgeItems));
    } catch (_) {}
    _syncToGlobalSession();
  }

  /// Khi bấm nút "Dọn tủ": nếu có món được tick thì hiện 2 lựa chọn, chưa tick thì xác nhận dọn sạch tủ
  Future<void> _onTapCleanFridge() async {
    if (_selectedItemIds.isEmpty) {
      await _clearAllFridgeItems();
      return;
    }

    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Theme.of(context).brightness == Brightness.dark
          ? AppColorsDark.surface
          : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: isDark ? Colors.white24 : Colors.grey.shade300,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'Tùy chọn dọn tủ',
                  style: AppTypography.titleMedium(
                    color: isDark ? Colors.white : AppColors.onSurface,
                  ),
                ),
                const SizedBox(height: 14),
                ListTile(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  tileColor: isDark ? AppColorsDark.surface : const Color(0xFFFFF7ED),
                  leading: const Icon(Icons.remove_circle_outline, color: Color(0xFFEA580C)),
                  title: Text(
                    'Bỏ các nguyên liệu đã chọn (${_selectedItemIds.length})',
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                  ),
                  subtitle: const Text(
                    'Chỉ xóa những món bạn đang tick chọn',
                    style: TextStyle(fontSize: 12),
                  ),
                  onTap: () => Navigator.pop(ctx, 'selected'),
                ),
                const SizedBox(height: 10),
                ListTile(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  tileColor: isDark ? AppColorsDark.surface : const Color(0xFFFEF2F2),
                  leading: const Icon(Icons.delete_sweep_outlined, color: AppColors.fire),
                  title: const Text(
                    'Dọn sạch tủ',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: AppColors.fire),
                  ),
                  subtitle: const Text(
                    'Xóa toàn bộ nguyên liệu hiện có trong tủ lạnh',
                    style: TextStyle(fontSize: 12),
                  ),
                  onTap: () => Navigator.pop(ctx, 'all'),
                ),
              ],
            ),
          ),
        );
      },
    );

    if (!mounted || choice == null) return;
    if (choice == 'selected') {
      await _removeSelectedFridgeItems();
    } else if (choice == 'all') {
      await _clearAllFridgeItems();
    }
  }

  /// Xóa các nguyên liệu đã tick chọn (có hộp thoại xác nhận)
  Future<void> _removeSelectedFridgeItems() async {
    final count = _selectedItemIds.length;
    if (count == 0) return;

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            const Icon(Icons.delete_outline, color: AppColors.fire, size: 24),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Bỏ nguyên liệu đã chọn',
                style: AppTypography.titleMedium(color: AppColors.onSurface),
              ),
            ),
          ],
        ),
        content: Text(
          'Bạn có chắc chắn muốn bỏ $count nguyên liệu đã chọn ra khỏi tủ lạnh không?',
          style: const TextStyle(fontSize: 14),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Hủy'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.fire,
              foregroundColor: Colors.white,
            ),
            child: const Text('Xác nhận bỏ'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      final removedIds = Set<String>.from(_selectedItemIds);
      setState(() {
        _fridgeItems.removeWhere((item) => removedIds.contains(item['id']));
        _selectedItemIds.clear();
      });
      await _saveFridgeItems();
      for (final id in removedIds) {
        try {
          await ApiService.deleteInventoryItem(id);
        } catch (_) {}
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Đã bỏ $count nguyên liệu khỏi tủ lạnh!'),
            backgroundColor: SettingsService.instance.currentColor,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  /// Xác nhận xóa 1 nguyên liệu khi kéo thả vào nút "Bỏ khỏi tủ"
  Future<void> _confirmDeleteDraggedItem(Map<String, dynamic> item) async {
    final name = (item['name'] ?? 'nguyên liệu này').toString();
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            const Icon(Icons.delete_outline, color: AppColors.fire, size: 24),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Bỏ khỏi tủ',
                style: AppTypography.titleMedium(color: AppColors.onSurface),
              ),
            ),
          ],
        ),
        content: Text(
          'Bạn có muốn xóa "$name" không?',
          style: const TextStyle(fontSize: 14),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Hủy'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.fire,
              foregroundColor: Colors.white,
            ),
            child: const Text('Xóa'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      final id = item['id']?.toString() ?? '';
      setState(() {
        _fridgeItems.removeWhere((e) => e['id'] == item['id']);
        _selectedItemIds.remove(id);
      });
      await _saveFridgeItems();
      if (id.isNotEmpty) {
        try {
          await ApiService.deleteInventoryItem(id);
        } catch (_) {}
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Đã xóa "$name" khỏi tủ lạnh!'),
            backgroundColor: SettingsService.instance.currentColor,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  /// Dọn sạch tủ lạnh (Xóa toàn bộ nguyên liệu của tài khoản)
  Future<void> _clearAllFridgeItems() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            const Icon(Icons.delete_sweep, color: AppColors.fire, size: 26),
            const SizedBox(width: 8),
            Text('Dọn sạch tủ lạnh', style: AppTypography.titleMedium(color: AppColors.onSurface)),
          ],
        ),
        content: const Text(
          'Bạn có chắc chắn muốn bỏ toàn bộ nguyên liệu ra khỏi tủ lạnh không? Hành động này sẽ làm trống tủ lạnh tài khoản của bạn.',
          style: TextStyle(fontSize: 14),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Hủy'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.fire,
              foregroundColor: Colors.white,
            ),
            child: const Text('Dọn sạch ngay'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      setState(() {
        _fridgeItems.clear();
        _selectedItemIds.clear();
      });
      await _saveFridgeItems();
      await ApiService.clearInventory();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('✨ Đã dọn sạch toàn bộ nguyên liệu trong tủ lạnh!'),
            backgroundColor: AppColors.primary,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  void _syncToGlobalSession() {

    SmartFridgeScreen.sessionIngredients = List<Map<String, dynamic>>.from(_fridgeItems);

    CameraScanContent.sessionIngredients = List<Map<String, dynamic>>.from(_fridgeItems);

  }

  void _toggleItemSelection(String id) {

    setState(() {

      if (_selectedItemIds.contains(id)) {

        _selectedItemIds.remove(id);

      } else {

        _selectedItemIds.add(id);

      }

    });

  }

  void _showFridgeSnackBar(String text, {Color? backgroundColor}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(text),
        backgroundColor: backgroundColor ?? AppColors.primary,
        behavior: SnackBarBehavior.floating,
        dismissDirection: DismissDirection.down,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<bool> _addItemToFridge({

    required String name,

    required String icon,

    required int weight,

    String unit = 'g',

    String? explicitCompartment,

    int? kcal,

    int? protein,

    int? carbs,

    int? fat,

    bool showNotification = true,

  }) async {

    final details = IngredientNormalizer.getIngredientDetails(name);
    final displayName = details['vi']?.toString() ?? name;

    // Kiểm tra dị ứng thực phẩm trước khi thêm vào tủ lạnh -> cảnh báo & chặn tuyệt đối
    final safetyProfile = await DietarySafetyService.loadUserSafetyProfile();
    final safetyRes = DietarySafetyService.checkTextSafety(
      title: displayName,
      ingredients: [name, displayName],
      activeAllergies: safetyProfile['allergies'] ?? const [],
      activeMedical: safetyProfile['medical'] ?? const [],
    );
    if (safetyRes.allergyWarnings.isNotEmpty) {
      if (mounted) {
        _showFridgeSnackBar(
          '⛔ Cảnh báo dị ứng: Không thể thêm "$displayName" vào tủ lạnh (${safetyRes.allergyWarnings.first})',
          backgroundColor: AppColors.fire,
        );
      }
      return false;
    }
    if (!mounted) return false;

    final comp = explicitCompartment ?? FridgeClassifier.classify(displayName);
    final normKey = IngredientNormalizer.removeDiacritics(displayName.toLowerCase()).trim();

    final existingIdx = _fridgeItems.indexWhere(
      (i) => IngredientNormalizer.removeDiacritics((i['name'] ?? '').toString().toLowerCase()).trim() == normKey,
    );

    if (existingIdx != -1) {
      final existing = _fridgeItems[existingIdx];
      final oldQty = (existing['quantity'] as num?)?.toInt() ?? 1;
      final perPortion = (existing['gramsPerPortion'] as num?)?.toInt() ?? (weight > 0 ? weight : 150);
      final newQty = oldQty + 1;
      setState(() {
        existing['quantity'] = newQty;
        existing['gramsPerPortion'] = perPortion;
        existing['weight'] = newQty * perPortion;
        if (existing['id'] != null) {
          _selectedItemIds.add(existing['id'].toString());
        }
      });
      _saveFridgeItems();
      if (showNotification) {
        _showFridgeSnackBar(
          '✅ Đã thêm $displayName (${SmartFridgeScreen.formatFridgeBadge(existing)}) vào tủ lạnh!',
          backgroundColor: AppColors.primary,
        );
      }
      return true;
    }

    final newItem = {
      'id': 'fridge_${DateTime.now().millisecondsSinceEpoch}_${_fridgeItems.length}',
      'name': displayName,
      'icon': details['icon']?.toString() ?? icon,
      'quantity': 1,
      'gramsPerPortion': weight > 0 ? weight : 150,
      'weight': weight,
      'unit': unit,
      'compartment': comp,
      'expiryDate': SmartFridgeScreen.defaultExpiryFor(displayName, comp).toIso8601String(),
      'kcalPer100g': kcal ?? (details['kcal'] as num?)?.toInt() ?? 100,
      'protein': protein ?? (details['protein'] as num?)?.toInt() ?? 15,
      'carbs': carbs ?? (details['carbs'] as num?)?.toInt() ?? 5,
      'fat': fat ?? (details['fat'] as num?)?.toInt() ?? 3,
    };

    setState(() {
      _fridgeItems.insert(0, newItem);
      _selectedItemIds.add(newItem['id'] as String); // Tự động chọn món vừa thêm
    });

    _saveFridgeItems();

    // Đồng bộ tức thời lên cơ sở dữ liệu kho nguyên liệu (user_inventory)
    ApiService.addInventoryBatch([
      {
        'name': newItem['name'],
        'quantity': newItem['weight'],
        'unit': newItem['unit'],
        'calories': newItem['kcalPer100g'],
        'protein': newItem['protein'],
        'carbs': newItem['carbs'],
        'fat': newItem['fat'],
        'category': comp == FridgeClassifier.freezer ? 'freezer' : 'cooler',
        'icon': newItem['icon'],
      }
    ]).catchError((_) => <String, dynamic>{});

    if (showNotification) {
      _showFridgeSnackBar(
        'Đã cất ${newItem['icon']?.toString().startsWith('assets/') == true ? '' : '${newItem['icon']} '}${newItem['name']} vào ${comp == FridgeClassifier.freezer ? "❄️ NGĂN ĐÔNG" : "🍃 NGĂN MÁT"}!',
        backgroundColor: comp == FridgeClassifier.freezer ? Colors.lightBlue : AppColors.primary,
      );
    }

    return true;
  }

  /// Lấy icon chuẩn xác cho nguyên liệu, tự động sửa icon lỗi hoặc mặc định salad
  String _getItemIcon(Map<String, dynamic> item) {
    final currentIcon = item['icon']?.toString();
    if (currentIcon != null && (currentIcon.startsWith('assets/') || currentIcon.endsWith('.png'))) {
      return currentIcon;
    }
    final name = (item['name'] ?? '').toString();
    final detected = IngredientNormalizer.detectIcon(name);
    if (detected != '🥗') {
      return detected;
    }
    if (currentIcon != null && currentIcon.isNotEmpty) {
      return currentIcon;
    }
    return '🥗';
  }

  Widget _buildItemIconWidget(Map<String, dynamic> item, {double size = 22}) {
    final name = (item['name'] ?? '').toString().toLowerCase();
    final icon = _getItemIcon(item);
    String? assetPath;

    if (icon.startsWith('assets/') || icon.endsWith('.png')) {
      assetPath = icon;
    } else if (name.contains('thanh long')) {
      assetPath = 'assets/icons/thanh_long.png';
    } else if (name.contains('dầu ô liu') || name.contains('olive')) {
      assetPath = 'assets/icons/dau_o_liu.png';
    } else if (name.contains('dầu mè') || name.contains('dầu ăn') || name.contains('dầu thực vật') || (name.contains('dầu') && !name.contains('hào'))) {
      assetPath = 'assets/icons/dau_an.png';
    } else if (name.contains('hạnh nhân') || name.contains('almond')) {
      assetPath = 'assets/icons/hat_hanh_nhan.png';
    } else if (name.contains('óc chó') || name.contains('walnut')) {
      assetPath = 'assets/icons/hat_oc_cho.png';
    } else if (name.contains('hạt điều') || name.contains('cashew')) {
      assetPath = 'assets/icons/hat_dieu.png';
    } else if (name.contains('hạt chia') || name.contains('chia')) {
      assetPath = 'assets/icons/hat_chia.png';
    } else if ((name.contains('mè') || name.contains('vừng') || name.contains('sesame')) && !name.contains('cá') && !name.contains('dầu')) {
      assetPath = 'assets/icons/me.png';
    } else if (name.contains('xì dầu') || name.contains('nước tương') || name.contains('soy sauce')) {
      assetPath = 'assets/icons/xi_dau.png';
    } else if (name.contains('ớt')) {
      assetPath = 'assets/icons/ot_tuoi.png';
    } else if (name.contains('tương cà') || name.contains('ketchup')) {
      assetPath = 'assets/icons/tuong_ca.png';
    } else if (name.contains('tương ớt') || name.contains('chili sauce') || name.contains('sriracha')) {
      assetPath = 'assets/icons/tuong_ot.png';
    } else if (name.contains('tương đen') || name.contains('hoisin')) {
      assetPath = 'assets/icons/tuong_den.png';
    } else if (name.contains('sốt mayonnaise') || name.contains('sốt mè rang') || name.contains('mayo')) {
      assetPath = 'assets/icons/sot_mayo.png';
    } else if (name.contains('sả')) {
      assetPath = 'assets/icons/sa.png';
    } else if (name.contains('rượu')) {
      assetPath = 'assets/icons/ruou_trang.png';
    } else if (name.contains('dầu hào')) {
      assetPath = 'assets/icons/dau_hao.png';
    } else if (name.contains('ngó sen')) {
      assetPath = 'assets/icons/ngo_sen.png';
    } else if (name.contains('măng tây')) {
      assetPath = 'assets/icons/mang_tay.png';
    } else if (name.contains('bắp cải trắng') || (name.contains('bắp cải') && !name.contains('tím'))) {
      assetPath = 'assets/icons/bap_cai_trang.png';
    } else if (name.contains('nấm hương') || name.contains('nấm đông cô') || name.contains('shiitake')) {
      assetPath = 'assets/icons/nam_huong.png';
    } else if (name.contains('nước mắm') || name.contains('fish sauce')) {
      assetPath = 'assets/icons/nuoc_mam.png';
    } else if (name.contains('giấm táo') || name.contains('apple cider')) {
      assetPath = 'assets/icons/giam_tao.png';
    } else if (name.contains('cari') || name.contains('cà ri') || name.contains('curry')) {
      assetPath = 'assets/icons/cari_bot.png';
    } else if (name.contains('nấm kim châm')) {
      assetPath = 'assets/icons/nam_kim_cham.png';
    } else if (name.contains('nấm rơm')) {
      assetPath = 'assets/icons/nam_rom.png';
    } else if (name.contains('nấm đùi gà')) {
      assetPath = 'assets/icons/nam_dui_ga.png';
    } else if (name.contains('giá đỗ')) {
      assetPath = 'assets/icons/gia_do.png';
    } else if (name.contains('bắp cải tím')) {
      assetPath = 'assets/icons/bap_cai_tim.png';
    } else if (name.contains('vải hộp') || name.contains('vải đóng hộp')) {
      assetPath = 'assets/icons/vai_hop.png';
    } else if (name.contains('khoai tây chiên')) {
      assetPath = 'assets/icons/khoai_tay_chien.png';
    } else if (name.contains('khoai tây') || name.contains('potato')) {
      assetPath = 'assets/icons/khoai_tay.png';
    } else if (name.contains('khoai môn') || name.contains('taro')) {
      assetPath = 'assets/icons/khoai_mon.png';
    } else if (name.contains('dứa đóng hộp') || name.contains('dứa hộp')) {
      assetPath = 'assets/icons/dua_hop.png';
    } else if (name.contains('củ sắn') || name.contains('khoai mì')) {
      assetPath = 'assets/icons/cu_san.png';
    } else if (name.contains('mứt đu đủ')) {
      assetPath = 'assets/icons/mut_du_du.png';
    } else if (name.contains('củ từ')) {
      assetPath = 'assets/icons/cu_tu.png';
    } else if (name.contains('wrap')) {
      assetPath = 'assets/icons/banh_wrap.png';
    } else if (name.contains('đậu hũ chiên')) {
      assetPath = 'assets/icons/dau_hu_chien.png';
    } else if (name.contains('đậu hũ') || name.contains('đậu phụ') || name.contains('tofu')) {
      assetPath = 'assets/icons/dau_phu.png';
    } else if (name.contains('mắm tôm') || name.contains('shrimp paste')) {
      assetPath = 'assets/icons/mam_tom.png';
    } else if (name.contains('bột sắn dây') || name.contains('bột sắn')) {
      assetPath = 'assets/icons/bot_san_day.png';
    } else if (name.contains('bánh đúc')) {
      assetPath = 'assets/icons/banh_duc.png';
    } else if (name.contains('bún gạo lứt')) {
      assetPath = 'assets/icons/bun_gao_lut.png';
    } else if (name.contains('miến')) {
      assetPath = 'assets/icons/mien_dong.png';
    } else if (name.contains('bún')) {
      assetPath = 'assets/icons/bun.png';
    } else if (name.contains('hoa chuối')) {
      assetPath = 'assets/icons/hoa_chuoi.png';
    } else if (name.contains('whey') || name.contains('isolate')) {
      assetPath = 'assets/icons/whey_protein.png';
    } else if (name.contains('thịt lợn hộp') || name.contains('thịt heo hộp') || name.contains('spam')) {
      assetPath = 'assets/icons/thit_lon_hop.png';
    } else if (name.contains('thịt bò hộp') || name.contains('bò hộp') || name.contains('corned beef')) {
      assetPath = 'assets/icons/thit_bo_hop.png';
    } else if (name.contains('pate') || name.contains('pa-tê')) {
      assetPath = 'assets/icons/pate.png';
    } else if (name.contains('nem chua')) {
      assetPath = 'assets/icons/nem_chua.png';
    } else if (name.contains('lạp xưởng') || name.contains('lạp sườn')) {
      assetPath = 'assets/icons/lap_xuong.png';
    } else if (name.contains('lươn')) {
      assetPath = 'assets/icons/luon.png';
    } else if (name.contains('lòng lợn') || name.contains('lòng heo') || name.contains('phèo')) {
      assetPath = 'assets/icons/long_lon.png';
    } else if (name.contains('cá trích hộp') || name.contains('cá thu hộp') || name.contains('cá ngừ hộp') || (name.contains('cá') && name.contains('hộp'))) {
      assetPath = 'assets/icons/ca_hop.png';
    } else if (name.contains('phồng tôm')) {
      assetPath = 'assets/icons/banh_phong_tom.png';
    } else if (name.contains('chả lụa') || name.contains('giò lụa')) {
      assetPath = 'assets/icons/cha_lua.png';
    } else if (name.contains('chả quế')) {
      assetPath = 'assets/icons/cha_que.png';
    } else if (name.contains('chà bông') || name.contains('ruốc thịt') || name.contains('ruốc')) {
      assetPath = 'assets/icons/cha_bong.png';
    } else if (name.contains('gan gà')) {
      assetPath = 'assets/icons/con_ga.png';
    } else if (name.contains('gan vịt')) {
                  assetPath = 'assets/icons/con_vit.png';
    } else if (name.contains('thịt gà hộp') || (name.contains('gà') && name.contains('hộp'))) {
      assetPath = 'assets/icons/thit_lon_hop.png';
    } else if (name.contains('bánh phở') || name.contains('phở')) {
      assetPath = 'assets/icons/banh_pho.png';
    } else if (name.contains('giá đỗ')) {
      assetPath = 'assets/icons/gia_do.png';
    } else if (name.contains('nem chua')) {
      assetPath = 'assets/icons/nem_chua.png';
    } else if (name.contains('chả bò')) {
      assetPath = 'assets/icons/cha_bo.png';
    } else if (name.contains('thịt vịt') || name.contains('vịt')) {
      assetPath = 'assets/icons/con_vit.png';
    } else if (name.contains('coca') || name.contains('pepsi')) {
      assetPath = 'assets/icons/cocacola.png';
    } else if (name.contains('xoài') || name.contains('mango')) {
      assetPath = 'assets/icons/xoai.png';
    } else if (name.contains('ba khía')) {
      assetPath = 'assets/icons/ba_khia.png';
    } else if (name.contains('trứng vịt')) {
      assetPath = 'assets/icons/trung_vit.png';
    } else if (name.contains('trứng') || name.contains('egg')) {
      assetPath = 'assets/icons/trung_ga.png';
    } else if (name.contains('xúc xích')) {
      assetPath = 'assets/icons/xuc_xich.png';
    } else if (name.contains('cải bó xôi') || name.contains('chân vịt') || name.contains('spinach')) {
      assetPath = 'assets/icons/cai_bo_xoi.png';
    } else if (name.contains('ớt chuông')) {
      assetPath = 'assets/icons/ot_chuong.png';
    } else if (name.contains('bánh tráng')) {
      assetPath = 'assets/icons/banh_trang.png';
    } else if (!name.contains('hộp') && !name.contains('sữa') && (name.contains('thịt bò') || name.contains('bắp bò') || name.contains('gầu bò') || name.contains('thăn bò') || name.contains('bò'))) {
      assetPath = 'assets/icons/con_bo.png';
    } else if (name.contains('gan bò') || name.contains('cật bò') || name.contains('bao tử bò') || name.contains('óc bò') || name.contains('đuôi bò')) {
      assetPath = 'assets/icons/con_bo.png';
    } else if (name.contains('gan lợn') || name.contains('gan heo') || name.contains('cật lợn') || name.contains('cật heo') || name.contains('bao tử lợn') || name.contains('bao tử heo') || name.contains('óc lợn') || name.contains('óc heo')) {
      assetPath = 'assets/icons/thit_lon.png';
    } else if (!name.contains('hộp') && (name.contains('thịt lợn') || name.contains('thịt heo') || name.contains('đầu lợn') || name.contains('đầu heo') || name.contains('đuôi lợn') || name.contains('đuôi heo') || name.contains('tai lợn') || name.contains('tai heo') || name.contains('sườn lợn') || name.contains('sườn non lợn') || name.contains('sườn heo') || name.contains('ba chỉ') || name.contains('ba rọi') || name.contains('giò lợn') || name.contains('giò heo') || name.contains('giò thủ') || name.contains('da lợn') || name.contains('da heo') || name.contains('dăm bông lợn') || name.contains('dăm bông heo') || name.contains('nạc heo') || name.contains('nạc lợn'))) {
      assetPath = 'assets/icons/thit_lon.png';
    }

    if (assetPath != null) {
      return Image.asset(
        assetPath,
        width: size,
        height: size,
        fit: BoxFit.contain,
        errorBuilder: (_, __, ___) => Text('🥗', style: TextStyle(fontSize: size)),
      );
    }
    return Text(icon, style: TextStyle(fontSize: size));
  }

  void _showEditItemDialog(Map<String, dynamic> item) {
    final int initQty = (item['quantity'] as num?)?.toInt() ?? 1;
    final int totalW = (item['weight'] as num?)?.toInt() ?? 150;
    final int initPortion = (item['gramsPerPortion'] as num?)?.toInt() ??
        (initQty > 0 ? (totalW / initQty).round().clamp(1, 5000) : 150);

    final qtyCtrl = TextEditingController(text: '$initQty');
    final portionCtrl = TextEditingController(text: '$initPortion');
    final String unitLabel = (item['unit'] ?? 'g').toString();

    String currentComp = item['compartment'] ?? FridgeClassifier.cooler;
    DateTime currentExpiry = DateTime.tryParse(item['expiryDate']?.toString() ?? '') ??
        SmartFridgeScreen.defaultExpiryFor((item['name'] ?? '').toString(), currentComp);

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) {
          final int curQty = (int.tryParse(qtyCtrl.text) ?? 1).clamp(1, 999);
          final int curPortion = (int.tryParse(portionCtrl.text) ?? 150).clamp(1, 10000);
          final int previewTotal = curQty * curPortion;

          Widget buildCompartmentOption({
            required String value,
            required String icon,
            required String label,
            required Color activeColor,
          }) {
            final isSelected = currentComp == value;
            return Expanded(
              child: InkWell(
                onTap: () => setDlgState(() => currentComp = value),
                borderRadius: BorderRadius.circular(14),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? activeColor.withValues(alpha: 0.14)
                        : AppColors.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: isSelected ? activeColor : AppColors.outlineVariant.withValues(alpha: 0.6),
                      width: isSelected ? 1.6 : 1.0,
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(icon, style: const TextStyle(fontSize: 15)),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                            color: isSelected ? activeColor : AppColors.onSurface,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }

          return Dialog(
            backgroundColor: AppColors.surface,
            surfaceTintColor: AppColors.surface,
            insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Header
                    Row(
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: AppColors.primary.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(13),
                          ),
                          alignment: Alignment.center,
                          child: _buildItemIconWidget(item, size: 28),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item['name'] ?? '',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.inter(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.onSurface,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Chỉnh sửa định lượng & ngăn tủ',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: AppColors.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.pop(ctx),
                          icon: const Icon(Icons.close, size: 20),
                          color: AppColors.onSurfaceVariant,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),

                    // Số lượng (phần)
                    Text(
                      'Số lượng (phần)',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 12.5,
                        color: AppColors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: AppColors.outlineVariant.withValues(alpha: 0.5)),
                      ),
                      child: Row(
                        children: [
                          InkWell(
                            onTap: () {
                              final q = (int.tryParse(qtyCtrl.text) ?? 1) - 1;
                              if (q >= 1) {
                                setDlgState(() => qtyCtrl.text = '$q');
                              }
                            },
                            borderRadius: BorderRadius.circular(12),
                            child: Container(
                              width: AppSpacing.minTouchTarget,
                              height: AppSpacing.minTouchTarget,
                              decoration: BoxDecoration(
                                color: Theme.of(context).colorScheme.surface,
                                borderRadius: AppRadius.mdAll,
                                border: Border.all(
                                  color: Theme.of(context).colorScheme.outline,
                                ),
                              ),
                              child: Icon(
                                Icons.remove,
                                size: 20,
                                color: Theme.of(context).colorScheme.onSurface,
                              ),
                            ),
                          ),
                          Expanded(
                            child: TextField(
                              controller: qtyCtrl,
                              keyboardType: TextInputType.number,
                              textAlign: TextAlign.center,
                              style: GoogleFonts.inter(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                color: AppColors.onSurface,
                              ),
                              onChanged: (_) => setDlgState(() {}),
                              decoration: InputDecoration(
                                filled: false,
                                border: InputBorder.none,
                                enabledBorder: InputBorder.none,
                                focusedBorder: InputBorder.none,
                                isDense: true,
                                contentPadding: const EdgeInsets.symmetric(vertical: 6),
                                suffixText: 'phần',
                                suffixStyle: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ),
                          InkWell(
                            onTap: () {
                              final q = (int.tryParse(qtyCtrl.text) ?? 1) + 1;
                              setDlgState(() => qtyCtrl.text = '$q');
                            },
                            borderRadius: BorderRadius.circular(12),
                            child: Container(
                              width: AppSpacing.minTouchTarget,
                              height: AppSpacing.minTouchTarget,
                              decoration: BoxDecoration(
                                color: Theme.of(context)
                                    .colorScheme
                                    .primary
                                    .withValues(alpha: 0.14),
                                borderRadius: AppRadius.mdAll,
                              ),
                              child: Icon(
                                Icons.add,
                                size: 20,
                                color: Theme.of(context).colorScheme.primary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),

                    // Lượng gam mỗi phần
                    Text(
                      'Lượng gam mỗi phần ($unitLabel)',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 12.5,
                        color: AppColors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: portionCtrl,
                      keyboardType: TextInputType.number,
                      style: GoogleFonts.inter(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppColors.onSurface,
                      ),
                      onChanged: (_) => setDlgState(() {}),
                      decoration: InputDecoration(
                        suffixText: unitLabel,
                        suffixStyle: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: AppColors.onSurfaceVariant,
                        ),
                        filled: true,
                        fillColor: AppColors.surfaceContainerLow,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(color: AppColors.outlineVariant.withValues(alpha: 0.5)),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),

                    // Tổng khối lượng pill
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                      decoration: BoxDecoration(
                        color: AppColors.primary.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.scale_outlined, size: 15, color: AppColors.primary),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              'Tổng: $previewTotal $unitLabel  •  $curQty × $curPortion$unitLabel',
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: AppColors.primary,
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Ngăn tủ lưu trữ
                    Text(
                      'Ngăn tủ lưu trữ',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 12.5,
                        color: AppColors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        buildCompartmentOption(
                          value: FridgeClassifier.freezer,
                          icon: '❄️',
                          label: 'Ngăn đông',
                          activeColor: const Color(0xFF0284C7),
                        ),
                        const SizedBox(width: 10),
                        buildCompartmentOption(
                          value: FridgeClassifier.cooler,
                          icon: '🍃',
                          label: 'Ngăn mát',
                          activeColor: AppColors.primary,
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),

                    // Hạn sử dụng
                    Builder(
                      builder: (_) {
                        final now = DateTime.now();
                        final today = DateTime(now.year, now.month, now.day);
                        final expDay = DateTime(currentExpiry.year, currentExpiry.month, currentExpiry.day);
                        final daysLeft = expDay.difference(today).inDays;
                        final expStatus = daysLeft < 0
                            ? 'Đã quá hạn ${-daysLeft} ngày'
                            : (daysLeft == 0 ? 'Hết hạn hôm nay!' : 'Còn $daysLeft ngày');
                        final expColor = daysLeft <= 2 ? const Color(0xFFEA580C) : AppColors.primary;
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  'Hạn sử dụng dự kiến',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 12.5,
                                    color: AppColors.onSurfaceVariant,
                                  ),
                                ),
                                Text(
                                  expStatus,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 12,
                                    color: expColor,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [3, 5, 7, 30].map((d) {
                                final isPicked = daysLeft == d;
                                return Expanded(
                                  child: Padding(
                                    padding: EdgeInsets.only(right: d == 30 ? 0 : 6),
                                    child: InkWell(
                                      onTap: () => setDlgState(() {
                                        currentExpiry = today.add(Duration(days: d));
                                      }),
                                      borderRadius: BorderRadius.circular(10),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(vertical: 7),
                                        decoration: BoxDecoration(
                                          color: isPicked
                                              ? AppColors.primary.withValues(alpha: 0.14)
                                              : AppColors.surfaceContainerLow,
                                          borderRadius: BorderRadius.circular(10),
                                          border: Border.all(
                                            color: isPicked
                                                ? AppColors.primary
                                                : AppColors.outlineVariant.withValues(alpha: 0.5),
                                          ),
                                        ),
                                        alignment: Alignment.center,
                                        child: Text(
                                          '${d}n',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                            color: isPicked ? AppColors.primary : AppColors.onSurface,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 20),

                    // Action buttons
                    Row(
                      children: [
                        TextButton.icon(
                          onPressed: () {
                            final itemId = item['id'];
                            setState(() {
                              _fridgeItems.removeWhere((i) => i['id'] == itemId);
                              _selectedItemIds.remove(itemId);
                            });
                            _saveFridgeItems();
                            if (itemId != null) {
                              ApiService.deleteInventoryItem(itemId.toString());
                            }
                            Navigator.pop(ctx);
                          },
                          style: TextButton.styleFrom(
                            foregroundColor: AppColors.fire,
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                          ),
                          icon: const Icon(Icons.delete_outline, size: 18),
                          label: const Text('Bỏ khỏi tủ', style: TextStyle(fontWeight: FontWeight.w600)),
                        ),
                        const Spacer(),
                        TextButton(
                          onPressed: () => Navigator.pop(ctx),
                          style: TextButton.styleFrom(
                            foregroundColor: AppColors.onSurfaceVariant,
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          ),
                          child: const Text('Hủy', style: TextStyle(fontWeight: FontWeight.w600)),
                        ),
                        const SizedBox(width: 6),
                        ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: SettingsService.instance.currentColor,
                            foregroundColor: SettingsService.instance.currentOnColor,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                          onPressed: () {
                            final newQty = (int.tryParse(qtyCtrl.text) ?? 1).clamp(1, 999);
                            final newPortion = (int.tryParse(portionCtrl.text) ?? 150).clamp(1, 10000);
                            setState(() {
                              item['quantity'] = newQty;
                              item['gramsPerPortion'] = newPortion;
                              item['weight'] = newQty * newPortion;
                              item['compartment'] = currentComp;
                              item['expiryDate'] = currentExpiry.toIso8601String();
                            });
                            _saveFridgeItems();
                            Navigator.pop(ctx);
                          },
                          child: const Text('Lưu', style: TextStyle(fontWeight: FontWeight.w700)),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  /// Menu bấm nút "Thêm nguyên liệu" với 4 phương thức

  void _showAddMethodSelectionSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) {
        final bottomPad = MediaQuery.of(sheetCtx).padding.bottom;
        return SafeArea(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + bottomPad),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [

                Container(

                  width: 40,

                  height: 4,

                  decoration: BoxDecoration(

                    color: AppColors.outlineVariant,

                    borderRadius: BorderRadius.circular(2),

                  ),

                ),

                const SizedBox(height: 16),

                Text(

                  'THÊM NGUYÊN LIỆU VÀO TỦ LẠNH',

                  style: GoogleFonts.inter(

                    fontWeight: FontWeight.bold,

                    fontSize: 15,

                    color: AppColors.onSurface,

                    letterSpacing: 0.5,

                  ),

                ),

                const SizedBox(height: 6),

                Text(

                  'Hệ thống sẽ tự động phân loại vào Ngăn đông hoặc Ngăn mát',

                  style: AppTypography.bodySmall(color: AppColors.onSurfaceVariant),

                  textAlign: TextAlign.center,

                ),

                const SizedBox(height: 20),

                // 1. Nhập tay

                _buildAddOptionTile(

                  icon: Icons.edit_note,

                  color: Colors.orange,

                  title: 'Nhập tay thủ công',

                  subtitle: 'Tìm trong 340+ nguyên liệu hoặc gõ tên món',

                  onTap: () {

                    Navigator.pop(sheetCtx);

                    _showManualAddDialog();

                  },

                ),

                const SizedBox(height: 10),

                // 2. Thêm bằng giọng nói

                _buildAddOptionTile(

                  icon: Icons.mic,

                  color: Colors.redAccent,

                  title: 'Thêm bằng giọng nói',

                  subtitle: 'Nói: "300g ức gà, 2 quả trứng, nửa ký thịt bò..."',

                  onTap: () {

                    Navigator.pop(sheetCtx);

                    _openVoiceInput();

                  },

                ),

                const SizedBox(height: 10),

                // 3. Thêm bằng chụp ảnh

                _buildAddOptionTile(

                  icon: Icons.camera_alt,

                  color: AppColors.primary,

                  title: 'Thêm bằng chụp ảnh (Camera)',

                  subtitle: 'Chụp ảnh nguyên liệu (YOLO26m) hoặc hóa đơn siêu thị',

                  onTap: () {

                    Navigator.pop(sheetCtx);

                    _pickAndProcessImage(ImageSource.camera);

                  },

                ),

                const SizedBox(height: 10),

                // 4. Thêm từ ảnh trong gallery

                _buildAddOptionTile(

                  icon: Icons.photo_library,

                  color: Colors.blueAccent,

                  title: 'Thêm từ ảnh trong Thư viện (Gallery)',

                  subtitle: 'Chọn ảnh nguyên liệu (YOLO26m) hoặc hóa đơn siêu thị',

                  onTap: () {

                    Navigator.pop(sheetCtx);

                    _pickAndProcessImage(ImageSource.gallery);

                  },

                ),

                const SizedBox(height: 12),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildAddOptionTile({

    required IconData icon,

    required Color color,

    required String title,

    required String subtitle,

    required VoidCallback onTap,

  }) {

    return InkWell(

      onTap: onTap,

      borderRadius: BorderRadius.circular(16),

      child: Container(

        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),

        decoration: BoxDecoration(

          color: AppColors.surfaceContainerLow,

          borderRadius: BorderRadius.circular(16),

          border: Border.all(color: AppColors.outlineVariant.withValues(alpha: 0.6)),

        ),

        child: Row(

          children: [

            Container(

              width: 44,

              height: 44,

              decoration: BoxDecoration(

                color: color.withValues(alpha: 0.15),

                borderRadius: BorderRadius.circular(12),

              ),

              child: Icon(icon, color: color, size: 24),

            ),

            const SizedBox(width: 14),

            Expanded(

              child: Column(

                crossAxisAlignment: CrossAxisAlignment.start,

                children: [

                  Text(

                    title,

                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),

                  ),

                  const SizedBox(height: 2),

                  Text(

                    subtitle,

                    style: TextStyle(fontSize: 12, color: AppColors.onSurfaceVariant),

                  ),

                ],

              ),

            ),

            const Icon(Icons.arrow_forward_ios, size: 14, color: Colors.grey),

          ],

        ),

      ),

    );

  }

  /// 1. Nhập tay

  void _showManualAddDialog() async {
    List<Map<String, dynamic>> dbIngredients = [];
    if (_cachedDbIngredients != null && _cachedDbIngredients!.isNotEmpty) {
      dbIngredients = List.from(_cachedDbIngredients!);
    } else {
      try {
        dbIngredients = await ApiService.getIngredients();
        if (dbIngredients.isNotEmpty) {
          _cachedDbIngredients = dbIngredients;
        }
      } catch (_) {}
    }

    // Nếu API offline hoặc chưa có dữ liệu, bổ sung kho nguyên liệu tiêu chuẩn phong phú cho Gymer
    if (dbIngredients.isEmpty) {
      final fallbackStandard = [
        {'name': 'Ức gà phi lê', 'category': 'Thịt & Hải sản', 'kcalPer100g': 165, 'protein': 31, 'carbs': 0, 'fat': 3.6, 'icon': '🍗'},
        {'name': 'Thịt thăn bò', 'category': 'Thịt & Hải sản', 'kcalPer100g': 250, 'protein': 26, 'carbs': 0, 'fat': 15, 'icon': '🥩'},
        {'name': 'Trứng gà ta', 'category': 'Trứng & Sữa', 'kcalPer100g': 155, 'protein': 13, 'carbs': 1.1, 'fat': 11, 'icon': '🥚'},
        {'name': 'Cá hồi Na Uy', 'category': 'Thịt & Hải sản', 'kcalPer100g': 208, 'protein': 20, 'carbs': 0, 'fat': 13, 'icon': '🐟'},
        {'name': 'Tôm sú tươi', 'category': 'Thịt & Hải sản', 'kcalPer100g': 99, 'protein': 24, 'carbs': 0.2, 'fat': 0.3, 'icon': '🦐'},
        {'name': 'Bông cải xanh', 'category': 'Rau củ', 'kcalPer100g': 34, 'protein': 2.8, 'carbs': 7, 'fat': 0.4, 'icon': '🥦'},
        {'name': 'Cơm gạo lứt', 'category': 'Ngũ cốc', 'kcalPer100g': 111, 'protein': 2.6, 'carbs': 23, 'fat': 0.9, 'icon': '🍚'},
        {'name': 'Khoai lang mật', 'category': 'Củ quả', 'kcalPer100g': 86, 'protein': 1.6, 'carbs': 20, 'fat': 0.1, 'icon': '🍠'},
        {'name': 'Yến mạch cán dẹt', 'category': 'Ngũ cốc', 'kcalPer100g': 389, 'protein': 16.9, 'carbs': 66, 'fat': 6.9, 'icon': '🥣'},
        {'name': 'Quả bơ sáp', 'category': 'Trái cây', 'kcalPer100g': 160, 'protein': 2, 'carbs': 8.5, 'fat': 14.7, 'icon': '🥑'},
        {'name': 'Đậu hũ non', 'category': 'Đậu & Hạt', 'kcalPer100g': 76, 'protein': 8, 'carbs': 1.9, 'fat': 4.8, 'icon': '🧈'},
        {'name': 'Măng tây tươi', 'category': 'Rau củ', 'kcalPer100g': 20, 'protein': 2.2, 'carbs': 3.9, 'fat': 0.2, 'icon': '🌱'},
        {'name': 'Cà chua bi', 'category': 'Rau củ', 'kcalPer100g': 18, 'protein': 0.9, 'carbs': 3.9, 'fat': 0.2, 'icon': '🍅'},
        {'name': 'Sữa tươi không đường', 'category': 'Trứng & Sữa', 'kcalPer100g': 42, 'protein': 3.2, 'carbs': 5, 'fat': 1, 'icon': '🥛'},
      ];
      dbIngredients = fallbackStandard;
    }

    if (!mounted) return;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => _ManualAddIngredientSheet(
        dbIngredients: dbIngredients,
        onAddItem: (item) {
          _addItemToFridge(
            name: item['name'] ?? '',
            icon: item['icon'] ?? '🥗',
            weight: 150,
            kcal: (item['kcalPer100g'] as num?)?.toInt(),
            protein: (item['protein'] as num?)?.toInt(),
            carbs: (item['carbs'] as num?)?.toInt(),
            fat: (item['fat'] as num?)?.toInt(),
          );
        },
        buildItemIcon: _buildItemIconWidget,
      ),
    );
  }

  void _openVoiceInput() {

    VoiceIngredientSheet.show(

      context: context,

      onConfirm: (List<VoiceIngredientResult> results) {
        if (results.isEmpty) return;

        for (final r in results) {
          _addItemToFridge(
            name: r.name,
            icon: r.icon,
            weight: r.weight,
            unit: r.unit,
            explicitCompartment: FridgeClassifier.classify(r.name),
            kcal: r.kcalPer100g,
            protein: r.protein.toInt(),
            carbs: r.carbs.toInt(),
            fat: r.fat.toInt(),
            showNotification: false,
          );
        }
        _showFridgeSnackBar(
          results.length == 1
              ? '🎙️ Đã thêm ${results.first.name} vào tủ lạnh!'
              : '🎙️ Đã thêm ${results.length} nguyên liệu vào tủ lạnh!',
          backgroundColor: AppColors.primary,
        );
      },

    );

  }

  /// 3 & 4. Chụp ảnh hoặc chọn từ Thư viện qua Gemini AI

  Future<void> _pickAndProcessImage(ImageSource source) async {

    final picker = ImagePicker();

    final XFile? file = await picker.pickImage(source: source);

    if (file == null) return;

    if (!mounted) return;

    // Loading Dialog

    showDialog(

      context: context,

      barrierDismissible: false,

      builder: (_) => Center(

        child: Card(

          color: AppColors.surface,

          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),

          child: Padding(

            padding: const EdgeInsets.all(24.0),

            child: Column(

              mainAxisSize: MainAxisSize.min,

              children: [

                const CircularProgressIndicator(color: AppColors.primary),

                const SizedBox(height: 16),

                Text(

                  'YOLO26m & EasyOCR đang quét ảnh...',

                  style: GoogleFonts.inter(fontWeight: FontWeight.bold, fontSize: 15),

                ),

                const SizedBox(height: 6),

                const Text(

                  'Tự động phân loại Ngăn Đông ❄️ và Ngăn Mát 🍃',

                  style: TextStyle(fontSize: 12, color: Colors.grey),

                ),

              ],

            ),

          ),

        ),

      ),

    );

    try {
      final imageFile = File(file.path);
      final dockerService = LocalDockerFoodRecognitionService();

      // 1. Ưu tiên nhận diện nguyên liệu trực tiếp bằng YOLO26m
      var detections = await dockerService.recognizeIngredients(imageFile, confidence: 0.25);
      String engineLabel = 'YOLO26m';

      // 2. Nếu không thấy nguyên liệu trực tiếp -> thử quét hóa đơn / danh sách siêu thị bằng EasyOCR
      if (detections.isEmpty) {
        final receiptItems = await dockerService.recognizeReceiptOrShoppingList(imageFile);
        if (receiptItems.isNotEmpty) {
          if (mounted) Navigator.pop(context); // Close loading
          await _showReceiptConfirmSheet(receiptItems);
          return;
        }
      }

      // 3. Dự phòng sang Gemini Vision nếu server YOLO26m offline
      if (detections.isEmpty) {
        final fallbackService = AIServiceFactory.createFoodRecognitionService();
        detections = await fallbackService.recognizeIngredients(imageFile, confidence: 0.25);
        engineLabel = 'AI Vision';
      }

      if (mounted) Navigator.pop(context); // Close loading

      if (detections.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Không nhận diện được nguyên liệu hay hóa đơn trong ảnh. Hãy thử ảnh rõ nét hơn!'),
              backgroundColor: AppColors.warning,
            ),
          );
        }
        return;
      }

      int addedCount = 0;

      for (final d in detections) {
        if (d.confidence >= 0.25) {
          final ok = await _addItemToFridge(
            name: d.foodName,
            icon: '🥗',
            weight: 150,
            showNotification: false,
          );
          if (ok) addedCount++;
        }
      }

      if (mounted && addedCount > 0) {
        _showFridgeSnackBar(
          '✨ $engineLabel đã nhận diện và cất $addedCount nguyên liệu vào tủ lạnh thành công!',
          backgroundColor: AppColors.primary,
        );
      }

    } catch (e) {

      if (mounted) Navigator.pop(context);

      if (mounted) {

        ScaffoldMessenger.of(context).showSnackBar(

          SnackBar(content: Text('Lỗi quét AI: $e'), backgroundColor: AppColors.fire),

        );

      }

    }

  }

  Future<void> _showReceiptConfirmSheet(List<Map<String, dynamic>> items) async {
    if (!mounted) return;
    final selected = Set<int>.from(List.generate(items.length, (i) => i));

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (dlgCtx) => StatefulBuilder(
        builder: (dlgCtx, setDlgState) => SafeArea(
          child: Container(
            constraints: BoxConstraints(maxHeight: MediaQuery.of(dlgCtx).size.height * 0.78),
            padding: EdgeInsets.fromLTRB(20, 16, 20, 16 + MediaQuery.of(dlgCtx).padding.bottom),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    const Icon(Icons.receipt_long_rounded, color: Colors.teal),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Tìm thấy ${items.length} nguyên liệu từ hóa đơn',
                        style: GoogleFonts.inter(fontSize: 15.5, fontWeight: FontWeight.w800),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(dlgCtx),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: items.length,
                    itemBuilder: (_, idx) {
                      final it = items[idx];
                      final name = it['name'].toString();
                      final qty = (it['quantity'] as num?)?.toInt() ?? 1;
                      final gpp = (it['gramsPerPortion'] as num?)?.toInt() ?? 150;
                      final unit = (it['unit'] ?? 'g').toString();
                      final isChecked = selected.contains(idx);
                      final amountLabel = unit == 'ml' ? '${qty * gpp}ml' : '${qty * gpp}g';
                      return CheckboxListTile(
                        value: isChecked,
                        dense: true,
                        onChanged: (v) => setDlgState(() {
                          if (v == true) {
                            selected.add(idx);
                          } else {
                            selected.remove(idx);
                          }
                        }),
                        title: Text(name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
                        subtitle: Text('Định lượng: $amountLabel', style: const TextStyle(fontSize: 12)),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0F766E),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    icon: const Icon(Icons.kitchen_rounded, size: 18),
                    label: Text(
                      'Cất ${selected.length} nguyên liệu vào tủ lạnh',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    onPressed: selected.isEmpty
                        ? null
                        : () async {
                            int added = 0;
                            for (final idx in selected) {
                              final it = items[idx];
                              final name = it['name'].toString();
                              final qty = (it['quantity'] as num?)?.toInt() ?? 1;
                              final gpp = (it['gramsPerPortion'] as num?)?.toInt() ?? 150;
                              final ok = await _addItemToFridge(
                                name: name,
                                icon: '🧾',
                                weight: qty * gpp,
                                showNotification: false,
                              );
                              if (ok) added++;
                            }
                            if (dlgCtx.mounted) Navigator.pop(dlgCtx);
                            if (added > 0) {
                              _showFridgeSnackBar(
                                '🧾 EasyOCR đã đọc hóa đơn và cất $added nguyên liệu vào tủ lạnh!',
                                backgroundColor: AppColors.primary,
                              );
                            }
                          },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Nút 2: "Tạo công thức" từ các món đã chọn trong tủ

  Future<void> _createRecipesFromSelected() async {

    List<Map<String, dynamic>> itemsToUse = [];

    if (_selectedItemIds.isNotEmpty) {

      itemsToUse = _fridgeItems.where((i) => _selectedItemIds.contains(i['id'])).toList();

    } else {

      // Nếu chưa chọn món nào, hỏi người dùng có muốn lấy tất cả món trong tủ

      itemsToUse = List.from(_fridgeItems);

    }

    if (itemsToUse.isEmpty) {

      ScaffoldMessenger.of(context).showSnackBar(

        const SnackBar(

          content: Text('Tủ lạnh chưa có nguyên liệu nào. Hãy bấm "Thêm nguyên liệu" trước nhé!'),

          backgroundColor: AppColors.warning,

        ),

      );

      return;

    }

    final ingNames = itemsToUse.map((i) => i['name'].toString()).toList();
    final safetyProfile = await DietarySafetyService.loadUserSafetyProfile();
    final selectedSafety = DietarySafetyService.checkTextSafety(
      title: '',
      ingredients: ingNames,
      activeAllergies: safetyProfile['allergies'] ?? [],
      activeMedical: safetyProfile['medical'] ?? [],
    );

    if (!mounted) return;

    showDialog(

      context: context,

      builder: (dialogCtx) => AlertDialog(

        backgroundColor: AppColors.surface,

        surfaceTintColor: AppColors.surface,

        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),

        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),

        title: Column(

          children: [

            Row(

              mainAxisAlignment: MainAxisAlignment.center,

              children: [

                const Icon(Icons.restaurant_menu, color: AppColors.primary),

                const SizedBox(width: 8),

                Text(

                  'CÔNG THỨC TỪ TỦ LẠNH',

                  style: GoogleFonts.inter(

                    fontWeight: FontWeight.bold,

                    letterSpacing: 1.2,

                    fontSize: 16,

                    color: AppColors.onSurface,

                  ),

                ),

              ],

            ),

            const SizedBox(height: 6),

            Text(

              'Từ ${itemsToUse.length} nguyên liệu bạn đã chọn trong tủ 🧊',

              style: AppTypography.labelCaption(color: AppColors.onSurfaceVariant),

            ),

            if (!selectedSafety.isSafe) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF2F2),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFFCA5A5)),
                ),
                child: Text(
                  '⚠️ Lưu ý: ${selectedSafety.allWarnings.join(' • ')}',
                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFFB91C1C)),
                  textAlign: TextAlign.center,
                ),
              ),
            ],

          ],

        ),

        contentPadding: const EdgeInsets.all(16),

        content: SizedBox(

          width: double.maxFinite,

          height: 420,

          child: FutureBuilder<List<Map<String, dynamic>>>(

            future: _fetchOrFallbackRecipes(ingNames),

            builder: (context, snapshot) {

              if (snapshot.connectionState == ConnectionState.waiting) {

                return const Center(

                  child: Column(

                    mainAxisSize: MainAxisSize.min,

                    children: [

                      CircularProgressIndicator(color: AppColors.primary),

                      SizedBox(height: 12),

                      Text('Đang tạo công thức tối ưu dinh dưỡng...'),

                    ],

                  ),

                );

              }

              final recipes = snapshot.data ?? [];

              if (recipes.isEmpty) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.soup_kitchen_outlined, size: 54, color: Colors.grey),
                        const SizedBox(height: 12),
                        Text(
                          'Chưa có công thức phù hợp với ${itemsToUse.length} nguyên liệu đã chọn.',
                          textAlign: TextAlign.center,
                          style: GoogleFonts.inter(fontWeight: FontWeight.bold, fontSize: 15),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Hãy chọn thêm nguyên liệu nấu ăn khác từ tủ (thịt, cá, trứng, rau củ...) để gợi ý món ăn chuẩn gymer nhé!',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 13, color: Colors.grey[600]),
                        ),
                      ],
                    ),
                  ),
                );
              }

              return ListView.separated(

                itemCount: recipes.length,

                separatorBuilder: (context, index) => const SizedBox(height: 10),

                itemBuilder: (ctx, idx) {
                  final r = recipes[idx];
                  final title = r['title'] ?? 'Món ăn dinh dưỡng';
                  final kcal = r['kcal'] ?? 350;
                  final time = r['time'] ?? 15;
                  final protein = r['protein'] ?? 30;
                  final matchCount = r['matchingCount'] ?? itemsToUse.length;
                  final missingList = (r['missingIngredients'] as List?) ?? const [];
                  final missingCount = missingList.length;
                  final isSavedInKitchen = r['isSavedInKitchen'] == true;

                  return InkWell(
                    onTap: () {
                      _showFridgeRecipeDetailSheet(r, dialogCtx);
                    },
                    borderRadius: BorderRadius.circular(14),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        // Nổi bật đặc biệt nếu là công thức đã lưu bên Nấu Ăn (Yêu cầu 6)
                        color: isSavedInKitchen
                            ? const Color(0xFFFEF3C7).withValues(alpha: 0.6)
                            : AppColors.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: isSavedInKitchen
                              ? AppColors.macroFat
                              : AppColors.outlineVariant.withValues(alpha: 0.5),
                          width: isSavedInKitchen ? 2.0 : 1.0,
                        ),
                        boxShadow: isSavedInKitchen
                            ? [
                                BoxShadow(
                                  color: AppColors.macroFat.withValues(alpha: 0.25),
                                  blurRadius: 8,
                                  offset: const Offset(0, 2),
                                ),
                              ]
                            : null,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (isSavedInKitchen) ...[
                            Container(
                              margin: const EdgeInsets.only(bottom: 6),
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
                              decoration: BoxDecoration(
                                color: AppColors.macroFat,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.bookmark, size: 11, color: Colors.white),
                                  SizedBox(width: 4),
                                  Text(
                                    '⭐ ĐÃ LƯU TRONG BỘ SƯU TẬP NẤU ĂN',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.bold,
                                      letterSpacing: 0.4,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          Row(
                            children: [
                              Container(
                                width: 48,
                                height: 48,
                                decoration: BoxDecoration(
                                  color: isSavedInKitchen
                                      ? const Color(0xFFFDE68A)
                                      : AppColors.primary.withValues(alpha: 0.15),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                alignment: Alignment.center,
                                child: Text(isSavedInKitchen ? '⭐' : '🍳', style: const TextStyle(fontSize: 24)),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      title,
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 14,
                                        color: isSavedInKitchen ? const Color(0xFF92400E) : AppColors.onSurface,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Row(
                                      children: [
                                        Text('🔥 $kcal kcal', style: const TextStyle(fontSize: 11, color: Colors.grey)),
                                        const SizedBox(width: 8),
                                        Text('🍗 ${protein}g Pro', style: const TextStyle(fontSize: 11, color: Colors.grey)),
                                        const SizedBox(width: 8),
                                        Text('⏱️ $time p', style: const TextStyle(fontSize: 11, color: Colors.grey)),
                                      ],
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      missingCount == 0
                                          ? 'Khớp $matchCount nguyên liệu • Đủ nguyên liệu!'
                                          : 'Khớp $matchCount nguyên liệu • Thiếu $missingCount món',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold,
                                        color: isSavedInKitchen ? const Color(0xFFD97706) : AppColors.primary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Icon(
                                Icons.arrow_forward_ios,
                                size: 14,
                                color: isSavedInKitchen ? const Color(0xFFD97706) : Colors.grey,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: const Text('Đóng', style: TextStyle(color: Colors.grey)),
          ),
        ],
      ),
    );
  }

  /// Lấy danh sách công thức gợi ý theo Cách 3:
  /// - Phân loại nguyên liệu cốt lõi (thịt, cá, trứng, rau, đậu, tinh bột...) vs gia vị / đồ phụ
  /// - Món ăn bắt buộc phải khớp ít nhất 1 nguyên liệu cốt lõi (không gợi ý món chỉ vì có mắm/muối/tiêu/dầu)
  /// - Ưu tiên món đã lưu trong bộ sưu tập lên đầu tiên
  /// - Giới hạn lấy Top 30 món ăn xuất sắc nhất (nhẹ RAM, 0% giật lag, tốc độ phản hồi tức thì)
  Future<List<Map<String, dynamic>>> _fetchOrFallbackRecipes(List<String> ingNames) async {
    final prefs = await SharedPreferences.getInstance();
    final accountSuffix = await ApiService.getAccountStorageSuffix();
    // Danh sách ID các công thức người dùng THỰC SỰ ĐÃ LƯU bên Nấu Ăn (theo tài khoản)
    final savedIds = (prefs.getStringList('eatgym_saved_recipes_ids_$accountSuffix') ?? []).toSet();

    // Tải các công thức do tài khoản hiện tại tự đăng bên trang Nấu ăn (nếu có)
    List<Map<String, dynamic>> userRecipes = [];
    try {
      final userJson = prefs.getString('eatgym_user_created_recipes_$accountSuffix');
      if (userJson != null && userJson.isNotEmpty) {
        final List<dynamic> decoded = jsonDecode(userJson);
        userRecipes = decoded.map((e) => Map<String, dynamic>.from(e)).toList();
      }
    } catch (_) {}

    // Lấy toàn bộ kho công thức chuẩn từ Database Backend (2,673+ món)
    List<Map<String, dynamic>> allRecipes = [];
    if (_cachedAllRecipes != null && _cachedAllRecipes!.isNotEmpty) {
      allRecipes = _cachedAllRecipes!;
    } else {
      try {
        final fetched = await ApiService.getRecipes(limit: 3000);
        if (fetched.isNotEmpty) {
          _cachedAllRecipes = fetched;
          allRecipes = fetched;
        }
      } catch (_) {}
    }

    // Nếu chưa có từ API hoặc API trả về rỗng, luôn nạp kho công thức chuẩn Gymer Eat Clean
    if (allRecipes.isEmpty) {
      allRecipes = [
        {
          'id': 'sf_recipe_1',
          'title': 'Ức gà áp chảo sốt bơ tỏi hương thảo',
          'kcal': 380,
          'protein': 42,
          'carbs': 8,
          'fat': 12,
          'time': 15,
          'image': 'https://images.unsplash.com/photo-1604908176997-125f25cc6f3d?w=800',
          'ingredients': [
            {'name': 'Ức gà tươi', 'amount': '250g'},
            {'name': 'Bơ lạt Anchor', 'amount': '15g'},
            {'name': 'Tỏi & tiêu', 'amount': '3 tép'},
          ],
          'instructions': '1. Ướp ức gà với chút muối tiêu.\n2. Áp chảo mỗi mặt 4-5 phút cho vàng giòn.\n3. Thêm bơ tỏi rưới đều lên bề mặt và tắt bếp.',
        },
        {
          'id': 'sf_recipe_2',
          'title': 'Salad thăn bò áp chảo rau mầm cà chua bi',
          'kcal': 340,
          'protein': 36,
          'carbs': 14,
          'fat': 10,
          'time': 12,
          'image': 'https://images.unsplash.com/photo-1540420773420-3366772f4999?w=800',
          'ingredients': [
            {'name': 'Thịt thăn bò', 'amount': '200g'},
            {'name': 'Cà chua bi', 'amount': '80g'},
            {'name': 'Dưa leo tươi', 'amount': '100g'},
            {'name': 'Xà lách', 'amount': '100g'},
          ],
          'instructions': '1. Bò thái lát mỏng ướp tỏi tiêu.\n2. Áp chảo nhanh lửa lớn trong 2 phút.\n3. Trộn cùng xà lách, dưa leo, cà chua bi và sốt dấm táo.',
        },
        {
          'id': 'sf_recipe_3',
          'title': 'Phi lê cá hồi áp chảo măng tây sốt chanh leo',
          'kcal': 450,
          'protein': 40,
          'carbs': 12,
          'fat': 22,
          'time': 15,
          'image': 'https://images.unsplash.com/photo-1467003909585-2f8a72700288?w=800',
          'ingredients': [
            {'name': 'Phi lê cá hồi tươi', 'amount': '220g'},
            {'name': 'Măng tây tươi', 'amount': '100g'},
            {'name': 'Chanh leo & bơ', 'amount': '1 quả'},
          ],
          'instructions': '1. Ướp cá hồi muối tiêu 3 phút.\n2. Áp chảo da giòn 4 phút, lật mặt 3 phút.\n3. Xào măng tây bơ tỏi ăn kèm sốt chanh leo.',
        },
        {
          'id': 'sf_recipe_4',
          'title': 'Trứng cuộn bông cải xanh sốt phô mai',
          'kcal': 290,
          'protein': 24,
          'carbs': 6,
          'fat': 18,
          'time': 10,
          'image': 'https://images.unsplash.com/photo-1525351484163-7529414344d8?w=800',
          'ingredients': [
            {'name': 'Trứng gà tươi', 'amount': '3 quả'},
            {'name': 'Bông cải xanh', 'amount': '100g'},
            {'name': 'Cà chua bi', 'amount': '50g'},
          ],
          'instructions': '1. Đánh tan trứng cùng chút muối.\n2. Bông cải xanh chần sơ thái nhỏ.\n3. Đổ trứng vào chảo chống dính, rắc bông cải và cuộn tròn.',
        },
        {
          'id': 'sf_recipe_5',
          'title': 'Cơm gạo lứt thịt băm xào bắp cải thanh đạm',
          'kcal': 410,
          'protein': 34,
          'carbs': 48,
          'fat': 8,
          'time': 15,
          'image': 'https://images.unsplash.com/photo-1512058564366-18510be2db19?w=800',
          'ingredients': [
            {'name': 'Thịt nạc vai băm', 'amount': '150g'},
            {'name': 'Cơm gạo lứt huyết rồng', 'amount': '150g'},
            {'name': 'Bắp cải trắng', 'amount': '120g'},
          ],
          'instructions': '1. Xào thịt băm chín tới với tỏi băm.\n2. Thêm bắp cải thái sợi vào xào chín giòn.\n3. Ăn kèm cơm gạo lứt nóng hổi.',
        },
      ];
      _cachedAllRecipes = allRecipes;
    }

    final pool = <Map<String, dynamic>>[...userRecipes, ...allRecipes];

    bool isCondiment(String name) {
      final n = IngredientNormalizer.removeDiacritics(name.toLowerCase()).trim();
      const condiments = [
        'nuoc mam', 'xi dau', 'nuoc tuong', 'dau an', 'dau me', 'dau o liu',
        'dau thuc vat', 'dau hao', 'giam', 'tuong ca', 'tuong ot', 'tuong den',
        'mayonnaise', 'sot ', 'sot', 'muoi', 'tieu', 'duong', 'bot ngot', 'hat nem',
        'cocacola', 'pepsi', 'nuoc ngot', 'da vien', 'ruou'
      ];
      return condiments.any((c) => n.contains(c));
    }

    String cleanItemName(String name) {
      final stripped = name.replaceAll(RegExp(r'(tươi|nạc|phi lê|đóng hộp|hộp|xay|khô)'), '').trim();
      return IngredientNormalizer.removeDiacritics((stripped.isNotEmpty ? stripped : name).toLowerCase());
    }

    // 1. Phân loại nguyên liệu trong tủ thành Nguyên liệu chính và Gia vị / Đồ phụ
    final List<MapEntry<String, String>> coresClean = [];
    final List<MapEntry<String, String>> condsClean = [];

    for (final rawName in ingNames) {
      final cName = cleanItemName(rawName);
      if (isCondiment(rawName)) {
        condsClean.add(MapEntry(rawName, cName));
      } else {
        coresClean.add(MapEntry(rawName, cName));
      }
    }

    final safetyProfile = await DietarySafetyService.loadUserSafetyProfile();
    final activeAllergies = safetyProfile['allergies'] ?? [];
    final activeMedical = safetyProfile['medical'] ?? [];

    final List<Map<String, dynamic>> matchedList = [];

    // 2. So khớp nhanh với kho công thức (đồng thời loại bỏ món vi phạm dị ứng & bệnh lý)
    for (final r in pool) {
      final title = (r['title'] ?? '').toString();
      final ings = (r['ingredients'] as List? ?? []);

      final safetyRes = DietarySafetyService.checkTextSafety(
        title: title,
        ingredients: ings,
        description: r['description']?.toString(),
        activeAllergies: activeAllergies,
        activeMedical: activeMedical,
      );
      if (!safetyRes.isSafe) {
        continue;
      }
      
      // Chuẩn hóa trước toàn bộ văn bản của món ăn 1 lần
      final ingNamesJoined = ings.map((ing) {
        if (ing is Map) return (ing['name'] ?? '').toString();
        return ing.toString();
      }).join(' ');
      final rTextRaw = IngredientNormalizer.removeDiacritics('$title $ingNamesJoined'.toLowerCase());
      final rTextNormalized = rTextRaw.replaceAll(RegExp(r'[^a-z0-9\s]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();

      bool hasWholePhrase(String haystack, String needle) {
        final cleanNeedle = needle.replaceAll(RegExp(r'[^a-z0-9\s]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
        if (cleanNeedle.isEmpty) return false;
        return RegExp('(^|\\s)${RegExp.escape(cleanNeedle)}(\\s|\$)').hasMatch(haystack);
      }

      int coreMatches = 0;
      int condMatches = 0;

      for (final entry in coresClean) {
        if (hasWholePhrase(rTextNormalized, entry.value)) {
          coreMatches++;
        }
      }

      // ĐIỀU KIỆN CỐT LÕI CỦA CÁCH 3:
      // Món ăn BẮT BUỘC phải khớp ít nhất 1 nguyên liệu chính!
      // (Không bao giờ gợi ý món ăn chỉ vì có mắm, muối, tiêu, dầu ăn hay đá viên)
      if (coreMatches == 0) {
        continue;
      }

      for (final entry in condsClean) {
        if (hasWholePhrase(rTextNormalized, entry.value)) {
          condMatches++;
        }
      }

      final totalMatches = coreMatches + condMatches;
      final mapped = Map<String, dynamic>.from(r);
      final rId = (mapped['id'] ?? '').toString();
      final isSaved = savedIds.contains(rId);

      // Phân tách nguyên liệu đã có trong tủ lạnh vs nguyên liệu còn thiếu
      final fridgeCleanedList = _fridgeItems
          .map((item) => cleanItemName((item['name'] ?? '').toString()))
          .where((s) => s.isNotEmpty)
          .toList();
      final List<Map<String, String>> availableIngs = [];
      final List<Map<String, String>> missingIngs = [];
      for (final ing in ings) {
        final String ingName = ing is Map ? (ing['name'] ?? '').toString() : ing.toString();
        final String ingAmount = ing is Map ? (ing['amount'] ?? '').toString() : '';
        if (ingName.trim().isEmpty) continue;
        final ingClean = cleanItemName(ingName);
        final hasInFridge = fridgeCleanedList.any(
          (f) => hasWholePhrase(ingClean, f) || hasWholePhrase(f, ingClean),
        );
        final entry = {'name': ingName.trim(), 'amount': ingAmount.trim()};
        if (hasInFridge) {
          availableIngs.add(entry);
        } else {
          missingIngs.add(entry);
        }
      }

      // Điểm số xếp hạng:
      // - Đã lưu trong bộ sưu tập: +1000 điểm (luôn đứng đầu danh sách)
      // - Mỗi nguyên liệu chính khớp: +10 điểm
      // - Mỗi gia vị khớp: +1 điểm (điểm thưởng)
      final score = (isSaved ? 1000 : 0) + (coreMatches * 10) + condMatches;

      mapped['matchingCount'] = totalMatches;
      mapped['coreMatches'] = coreMatches;
      mapped['score'] = score;
      mapped['isSavedInKitchen'] = isSaved;
      mapped['availableIngredients'] = availableIngs;
      mapped['missingIngredients'] = missingIngs;
      mapped['kcal'] = mapped['kcal'] ?? 350;
      mapped['time'] = mapped['time'] ?? mapped['cooking_time_min'] ?? 15;
      mapped['protein'] = mapped['protein'] ?? mapped['protein_g'] ?? 25;
      matchedList.add(mapped);
    }

    // NẾU CHƯA CÓ MÓN NÀO KHỚP TRỰC TIẾP: TỰ ĐỘNG SÁNG TẠO CÔNG THỨC GYMER TỪ CHÍNH NGUYÊN LIỆU ĐÃ CHỌN
    if (matchedList.isEmpty && ingNames.isNotEmpty) {
      final firstName = ingNames.first;
      final otherNames = ingNames.skip(1).take(2).join(' & ');
      final title = otherNames.isNotEmpty
          ? 'Món xào Eat Clean Gymer: $firstName cùng $otherNames'
          : 'Món ngon dinh dưỡng Gymer: $firstName áp chảo sốt tiêu';

      double totalKcal = 0;
      double totalPro = 0;
      double totalCarbs = 0;
      double totalFat = 0;

      for (final name in ingNames) {
        final details = IngredientNormalizer.getIngredientDetails(name);
        final k100 = (details['kcal'] as num?)?.toDouble() ?? 100.0;
        final p100 = (details['protein'] as num?)?.toDouble() ?? 15.0;
        final c100 = (details['carbs'] as num?)?.toDouble() ?? 5.0;
        final f100 = (details['fat'] as num?)?.toDouble() ?? 3.0;

        totalKcal += (k100 * 1.5);
        totalPro += (p100 * 1.5);
        totalCarbs += (c100 * 1.5);
        totalFat += (f100 * 1.5);
      }

      final calcKcal = totalKcal > 0 ? totalKcal.round() : (totalPro * 4 + totalCarbs * 4 + totalFat * 9).round();

      matchedList.add({
        'id': 'sf_auto_generated_${DateTime.now().millisecondsSinceEpoch}',
        'title': title,
        'kcal': calcKcal,
        'protein': totalPro.round(),
        'carbs': totalCarbs.round(),
        'fat': totalFat.round(),
        'time': 15,
        'matchingCount': ingNames.length,
        'coreMatches': ingNames.length,
        'score': 999,
        'isSavedInKitchen': false,
        'image': 'https://images.unsplash.com/photo-1546069901-ba9599a7e63c?w=600',
        'description': 'Công thức tối ưu từ tủ lạnh: ${ingNames.join(", ")} được tính toán chính xác Macros (${totalPro.round()}g đạm, ${totalCarbs.round()}g carb, ${totalFat.round()}g béo, $calcKcal kcal) giúp phục hồi cơ bắp.',
        'ingredients': ingNames.map((n) => {'name': n, 'amount': '150g'}).toList(),
        'instructions': '1. Sơ chế sạch ${ingNames.join(", ")}, thái lát vừa ăn.\n'
            '2. Ướp nhẹ cùng một nhúm muối tiêu, tỏi băm trong 3-5 phút.\n'
            '3. Cho vào chảo nóng với 1 thìa dầu ô liu, áp chảo/xào chín đều trong 6-8 phút.\n'
            '4. Bày ra đĩa và thưởng thức ngay bữa ăn Eat Clean lành mạnh!',
      });
    }

    // 3. Sắp xếp danh sách theo điểm số từ cao xuống thấp, ưu tiên ít món thiếu hơn
    matchedList.sort((a, b) {
      final aScore = (a['score'] as int?) ?? 0;
      final bScore = (b['score'] as int?) ?? 0;
      if (aScore != bScore) {
        return bScore.compareTo(aScore);
      }
      final aMissing = ((a['missingIngredients'] as List?)?.length) ?? 0;
      final bMissing = ((b['missingIngredients'] as List?)?.length) ?? 0;
      if (aMissing != bMissing) {
        return aMissing.compareTo(bMissing);
      }
      final aTime = (a['time'] as int?) ?? 20;
      final bTime = (b['time'] as int?) ?? 20;
      return aTime.compareTo(bTime);
    });

    // 4. GIỚI HẠN TOP 30 MÓN ĂN XUẤT SẮC NHẤT (CÁCH 3)
    // Giữ RAM nhẹ tênh, render siêu mượt 60 FPS, không còn tình trạng quay đơ lag
    return matchedList.take(30).toList();
  }

  List<String> _extractRecipeSteps(Map<String, dynamic> recipe) {
    final rawSteps = recipe['steps'];
    if (rawSteps is List && rawSteps.isNotEmpty) {
      final list = <String>[];
      for (final s in rawSteps) {
        if (s is Map) {
          final text = (s['step'] ?? s['title'] ?? s['description'] ?? '').toString().trim();
          if (text.isNotEmpty) list.add(text);
        } else {
          final text = s.toString().trim();
          if (text.isNotEmpty) list.add(text);
        }
      }
      if (list.isNotEmpty) return list;
    }

    final instructions = (recipe['instructions'] ?? '').toString().trim();
    if (instructions.isNotEmpty) {
      final lines = instructions
          .split(RegExp(r'\r?\n+'))
          .map((l) => l.replaceFirst(RegExp(r'^\s*(?:Bước\s*)?\d+[.:)\-]\s*', caseSensitive: false), '').trim())
          .where((l) => l.isNotEmpty)
          .toList();
      if (lines.isNotEmpty) return lines;
    }

    return [
      'Sơ chế và rửa sạch toàn bộ nguyên liệu.',
      'Chế biến theo định lượng và gia vị phù hợp.',
      'Trình bày ra đĩa và thưởng thức nóng.',
    ];
  }

  Future<void> _launchGrabMartForMissing(List<Map<String, String>> missingItems) async {
    if (missingItems.isEmpty) return;
    final listString = missingItems.map((m) {
      final amt = (m['amount'] ?? '').isNotEmpty ? ' (${m['amount']})' : '';
      return '• ${m['name']}$amt';
    }).join('\n');
    final clipboardText = '🛒 NGUYÊN LIỆU CÒN THIẾU EATGYM:\n$listString';
    await Clipboard.setData(ClipboardData(text: clipboardText));

    final firstItem = missingItems.first['name'] ?? 'thuc pham';
    final encodedQuery = Uri.encodeComponent(firstItem);
    final grabSchemeUri = Uri.parse('grab://open?screenType=GRABMART&query=$encodedQuery');
    final grabWebUri = Uri.parse('https://food.grab.com/vn/vi/mart/');

    bool launched = false;
    try {
      if (await canLaunchUrl(grabSchemeUri)) {
        launched = await launchUrl(grabSchemeUri, mode: LaunchMode.externalApplication);
      }
    } catch (_) {}

    if (!launched) {
      try {
        await launchUrl(grabWebUri, mode: LaunchMode.externalApplication);
      } catch (_) {}
    }

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('🛵 Đã mở GrabMart! Đã copy ${missingItems.length} nguyên liệu còn thiếu vào bộ nhớ tạm.'),
          backgroundColor: const Color(0xFF00B14F),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  void _showFridgeRecipeDetailSheet(Map<String, dynamic> recipe, BuildContext listDialogCtx) {
    final title = (recipe['title'] ?? 'Món ăn dinh dưỡng').toString();
    final description = (recipe['description'] ?? '').toString().trim();
    final imageUrl = (recipe['image'] ?? '').toString().trim();
    final kcal = recipe['kcal'] ?? 350;
    final protein = recipe['protein'] ?? recipe['protein_g'] ?? 25;
    final carbs = recipe['carbs'] ?? recipe['carbs_g'] ?? 20;
    final fat = recipe['fat'] ?? recipe['fat_g'] ?? 10;
    final time = recipe['time'] ?? recipe['cooking_time_min'] ?? 15;

    final rawAvailable = (recipe['availableIngredients'] as List?) ?? const [];
    final rawMissing = (recipe['missingIngredients'] as List?) ?? const [];
    final availableIngs = rawAvailable
        .map((e) => Map<String, String>.from((e as Map).map((k, v) => MapEntry(k.toString(), v.toString()))))
        .toList();
    final missingIngs = rawMissing
        .map((e) => Map<String, String>.from((e as Map).map((k, v) => MapEntry(k.toString(), v.toString()))))
        .toList();
    final steps = _extractRecipeSteps(recipe);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) {
        return DraggableScrollableSheet(
          initialChildSize: 0.88,
          minChildSize: 0.55,
          maxChildSize: 0.95,
          expand: false,
          builder: (_, scrollCtrl) {
            return SafeArea(
              top: false,
              child: Column(
                children: [
                  const SizedBox(height: 10),
                  Container(
                    width: 42,
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppColors.outlineVariant,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      controller: scrollCtrl,
                      padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
                      children: [
                        if (imageUrl.isNotEmpty) ...[
                          ClipRRect(
                            borderRadius: BorderRadius.circular(18),
                            child: Image.network(
                              imageUrl,
                              height: 180,
                              width: double.infinity,
                              fit: BoxFit.cover,
                              errorBuilder: (ctx, err, stack) => Container(
                                height: 120,
                                decoration: BoxDecoration(
                                  color: AppColors.primary.withValues(alpha: 0.1),
                                  borderRadius: BorderRadius.circular(18),
                                ),
                                alignment: Alignment.center,
                                child: const Icon(Icons.restaurant_menu, size: 44, color: AppColors.primary),
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),
                        ],
                        Text(
                          title,
                          style: GoogleFonts.inter(
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                            color: AppColors.onSurface,
                          ),
                        ),
                        if (description.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text(
                            description,
                            style: TextStyle(fontSize: 13, color: AppColors.onSurfaceVariant, height: 1.4),
                          ),
                        ],
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            _buildDetailMacroPill('🔥 $kcal kcal', const Color(0xFFEA580C)),
                            _buildDetailMacroPill('🍗 ${protein}g Đạm', AppColors.primary),
                            _buildDetailMacroPill('🍚 ${carbs}g Carb', const Color(0xFF0284C7)),
                            _buildDetailMacroPill('🥑 ${fat}g Béo', const Color(0xFFD97706)),
                            _buildDetailMacroPill('⏱️ $time phút', AppColors.onSurfaceVariant),
                          ],
                        ),
                        const SizedBox(height: 18),

                        // Nguyên liệu còn thiếu + GrabMart
                        if (missingIngs.isNotEmpty) ...[
                          Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFFF7ED),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: const Color(0xFFFDBA74)),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    const Icon(Icons.shopping_bag_outlined, size: 18, color: Color(0xFFEA580C)),
                                    const SizedBox(width: 6),
                                    Text(
                                      'Nguyên liệu còn thiếu (${missingIngs.length})',
                                      style: const TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w800,
                                        color: Color(0xFF9A3412),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                ...missingIngs.map((m) => Padding(
                                      padding: const EdgeInsets.only(bottom: 4),
                                      child: Row(
                                        children: [
                                          const Icon(Icons.circle, size: 6, color: Color(0xFFEA580C)),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: Text(
                                              m['name'] ?? '',
                                              style: const TextStyle(
                                                fontSize: 13,
                                                fontWeight: FontWeight.w600,
                                                color: Color(0xFF7C2D12),
                                              ),
                                            ),
                                          ),
                                          if ((m['amount'] ?? '').isNotEmpty)
                                            Text(
                                              m['amount']!,
                                              style: const TextStyle(
                                                fontSize: 12.5,
                                                fontWeight: FontWeight.w700,
                                                color: Color(0xFFEA580C),
                                              ),
                                            ),
                                        ],
                                      ),
                                    )),
                                const SizedBox(height: 10),
                                SizedBox(
                                  width: double.infinity,
                                  child: ElevatedButton.icon(
                                    onPressed: () => _launchGrabMartForMissing(missingIngs),
                                    icon: const Icon(Icons.delivery_dining_rounded, size: 19),
                                    label: const Text(
                                      'Mua nguyên liệu còn thiếu trên GrabMart',
                                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                                    ),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: const Color(0xFF00B14F),
                                      foregroundColor: Colors.white,
                                      elevation: 0,
                                      padding: const EdgeInsets.symmetric(vertical: 11),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),
                        ] else ...[
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                            decoration: BoxDecoration(
                              color: AppColors.primary.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: AppColors.primary.withValues(alpha: 0.3)),
                            ),
                            child: const Row(
                              children: [
                                Icon(Icons.check_circle_rounded, color: AppColors.primary, size: 19),
                                SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Bạn đã có đủ toàn bộ nguyên liệu trong tủ lạnh!',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.primary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),
                        ],

                        if (availableIngs.isNotEmpty) ...[
                          Text(
                            'Nguyên liệu đã có trong tủ (${availableIngs.length})',
                            style: GoogleFonts.inter(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              color: AppColors.onSurface,
                            ),
                          ),
                          const SizedBox(height: 8),
                          ...availableIngs.map((a) => Padding(
                                padding: const EdgeInsets.only(bottom: 5),
                                child: Row(
                                  children: [
                                    const Icon(Icons.check_circle_outline, size: 16, color: AppColors.primary),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        a['name'] ?? '',
                                        style: TextStyle(fontSize: 13, color: AppColors.onSurface),
                                      ),
                                    ),
                                    if ((a['amount'] ?? '').isNotEmpty)
                                      Text(
                                        a['amount']!,
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w600,
                                          color: AppColors.onSurfaceVariant,
                                        ),
                                      ),
                                  ],
                                ),
                              )),
                          const SizedBox(height: 16),
                        ],

                        // Các bước thực hiện
                        Text(
                          'Các bước thực hiện (${steps.length} bước)',
                          style: GoogleFonts.inter(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w800,
                            color: AppColors.onSurface,
                          ),
                        ),
                        const SizedBox(height: 10),
                        ...List.generate(steps.length, (i) {
                          return Container(
                            margin: const EdgeInsets.only(bottom: 10),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceContainerLow,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: AppColors.outlineVariant.withValues(alpha: 0.45)),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  width: 24,
                                  height: 24,
                                  decoration: BoxDecoration(
                                    color: AppColors.primary,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  alignment: Alignment.center,
                                  child: Text(
                                    '${i + 1}',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    steps[i],
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      height: 1.45,
                                      color: AppColors.onSurface,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        }),
                      ],
                    ),
                  ),

                  // Nút Nấu ở cuối
                  Container(
                    padding: const EdgeInsets.fromLTRB(20, 10, 20, 14),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      border: Border(
                        top: BorderSide(color: AppColors.outlineVariant.withValues(alpha: 0.5)),
                      ),
                    ),
                    child: SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: ElevatedButton.icon(
                        onPressed: () {
                          Navigator.pop(sheetCtx);
                          Navigator.pop(listDialogCtx);
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => CookingTimerScreen(recipe: recipe),
                            ),
                          );
                        },
                        icon: const Icon(Icons.soup_kitchen_rounded, size: 22),
                        label: const Text(
                          'Nấu ngay (Rảnh tay)',
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: SettingsService.instance.currentColor,
                          foregroundColor: SettingsService.instance.currentOnColor,
                          elevation: 0,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildDetailMacroPill(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: color),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator(color: AppColors.primary));
    }

    final freezerItems = _fridgeItems.where((i) => i['compartment'] == FridgeClassifier.freezer).toList();
    final coolerItems = _fridgeItems.where((i) => i['compartment'] != FridgeClassifier.freezer).toList();

    // Chia các món thành từng ngăn/kệ, mỗi kệ 4 món
    final freezerShelves = _chunkItems(freezerItems, 4);
    final coolerShelves = _chunkItems(coolerItems, 4);

    final selectedCount = _selectedItemIds.length;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: isDark ? AppColorsDark.background : AppColors.background, // Nền động theo Figma
      body: SafeArea(
        child: Column(
          children: [
            AppEntrance(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 6, 14, 4),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        'TỦ LẠNH GYMER (${_fridgeItems.length} MÓN)',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.6,
                          color: isDark ? AppColorsDark.textMuted : AppColors.textMuted,
                        ),
                      ),
                    ),
                  if (_fridgeItems.isNotEmpty)
                    InkWell(
                      onTap: _onTapCleanFridge,
                      borderRadius: BorderRadius.circular(8),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.delete_outline, size: 14, color: AppColors.fire),
                            const SizedBox(width: 4),
                            Text(
                              'Dọn tủ',
                              style: GoogleFonts.inter(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: AppColors.fire,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
              ),
            ),

            // KHUNG MINH HỌA TỦ LẠNH MỞ CÁNH TRÁI (Không còn thanh filter chip thừa)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // HAI CÁNH TỦ MỞ BÊN TRÁI (Cánh ngăn đông trên + Cánh ngăn mát dưới)
                    _buildLeftSwungDoors(freezerShelves.length, coolerShelves.length),
                    const SizedBox(width: 4),

                    // TOÀN BỘ KHOANG CHÍNH TRONG TỦ LẠNH VỚI NHIỀU NGĂN KỆ RỘNG RÃI
                    Expanded(
                      child: _buildFridgeCabinet(
                        freezerShelves: freezerShelves,
                        coolerShelves: coolerShelves,
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // THANH ĐIỀU KHIỂN DƯỚI ĐÁY: NÚT TẠO CÔNG THỨC & NÚT THÊM NGUYÊN LIỆU MÀU CAM
            _buildBottomActionBar(selectedCount),
          ],
        ),
      ),
    );
  }

  /// Hàm chia danh sách nguyên liệu thành các hàng kệ (mỗi kệ 4 món)
  List<List<Map<String, dynamic>>> _chunkItems(List<Map<String, dynamic>> list, int size) {
    final List<List<Map<String, dynamic>>> chunks = [];
    for (int i = 0; i < list.length; i += size) {
      chunks.add(list.sublist(i, i + size > list.length ? list.length : i + size));
    }
    return chunks;
  }

  /// Hai cánh tủ lạnh đang mở rộng bên trái (phong cách thép xám hiện đại + bông tuyết)
  Widget _buildLeftSwungDoors(int freezerShelfCount, int coolerShelfCount) {
    return SizedBox(
      width: 48,
      child: Column(
        children: [
          // Cánh trên (Cửa ngăn đông)
          Expanded(
            flex: 38,
            child: Container(
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xFF475569), Color(0xFF334155)],
                ),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColorsDark.surface, width: 2),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.08),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Container(
                margin: const EdgeInsets.all(5),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0xFFD4F3FF), Color(0xFFA8E0FC)],
                  ),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    Icon(Icons.ac_unit_rounded, size: 14, color: Colors.white.withValues(alpha: 0.9)),
                    Container(
                      height: 11,
                      margin: const EdgeInsets.symmetric(horizontal: 5),
                      decoration: BoxDecoration(
                        color: const Color(0xFF93D5FA).withValues(alpha: 0.85),
                        borderRadius: BorderRadius.circular(5),
                        border: Border.all(color: const Color(0xFF60A5FA).withValues(alpha: 0.7), width: 1),
                      ),
                    ),
                    Container(
                      height: 11,
                      margin: const EdgeInsets.symmetric(horizontal: 5),
                      decoration: BoxDecoration(
                        color: const Color(0xFF93D5FA).withValues(alpha: 0.85),
                        borderRadius: BorderRadius.circular(5),
                        border: Border.all(color: const Color(0xFF60A5FA).withValues(alpha: 0.7), width: 1),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // Khoảng hở giữa 2 cánh cửa
          const SizedBox(height: 10),

          // Cánh dưới (Cửa ngăn mát)
          Expanded(
            flex: 62,
            child: Container(
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xFF475569), Color(0xFF334155)],
                ),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColorsDark.surface, width: 2),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.08),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Container(
                margin: const EdgeInsets.all(5),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0xFFFFFCF5), Color(0xFFF5F0E4)],
                  ),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: List.generate(3, (_) {
                    return Container(
                      height: 11,
                      margin: const EdgeInsets.symmetric(horizontal: 5),
                      decoration: BoxDecoration(
                        color: AppColors.outline.withValues(alpha: 0.9),
                        borderRadius: BorderRadius.circular(5),
                        border: Border.all(color: AppColorsDark.textMuted.withValues(alpha: 0.65), width: 1),
                      ),
                    );
                  }),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Toàn bộ vỏ và khoang trong của chiếc tủ lạnh
  Widget _buildFridgeCabinet({
    required List<List<Map<String, dynamic>>> freezerShelves,
    required List<List<Map<String, dynamic>>> coolerShelves,
  }) {
    return Column(
      children: [
        Expanded(
          child: Container(
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xFF475569), Color(0xFF1E293B)],
              ),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: AppColorsDark.surface, width: 2.2),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.14),
                  blurRadius: 14,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Column(
              children: [
                // 1. KHOANG NGĂN ĐÔNG (Màu xanh băng giá + bông tuyết + nhũ băng)
                Expanded(
                  flex: 38,
                  child: DragTarget<Map<String, dynamic>>(
                    onWillAcceptWithDetails: (details) => details.data['id'] != null,
                    onAcceptWithDetails: (details) {
                      _moveItemToCompartment(details.data, FridgeClassifier.freezer);
                    },
                    builder: (context, candidateData, rejectedData) {
                      final isHovering = candidateData.isNotEmpty;
                      return Container(
                        margin: const EdgeInsets.fromLTRB(7, 7, 7, 0),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Color(0xFFD6F4FF),
                              Color(0xFFBBE7FD),
                              Color(0xFFA5DEFC),
                            ],
                          ),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: isHovering ? const Color(0xFF0284C7) : Colors.transparent,
                            width: isHovering ? 2.4 : 0,
                          ),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(16),
                          child: Stack(
                            children: [
                              // Họa tiết bông tuyết tinh tế khắp ngăn đông
                              Positioned.fill(
                                child: CustomPaint(
                                  painter: SnowflakesBackgroundPainter(),
                                ),
                              ),

                              // Nhũ băng rủ xuống từ nóc ngăn đông (Icicles)
                              Positioned(
                                top: 0,
                                left: 0,
                                right: 0,
                                height: 14,
                                child: CustomPaint(
                                  painter: IciclesPainter(),
                                ),
                              ),

                        // Các hàng kệ thức ăn ngăn đông (scroll mượt nếu có nhiều món)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(4, 12, 4, 4),
                          child: freezerShelves.isEmpty
                              ? Center(
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                                    child: Column(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      children: [
                                        Icon(Icons.ac_unit, color: const Color(0xFF38BDF8).withValues(alpha: 0.65), size: 26),
                                        const SizedBox(height: 6),
                                        Text(
                                          'Ngăn đông trống',
                                          style: GoogleFonts.inter(
                                            fontSize: 12,
                                            fontWeight: FontWeight.bold,
                                            color: const Color(0xFF0369A1),
                                          ),
                                        ),
                                        const SizedBox(height: 3),
                                        Text(
                                          'Thịt, cá, tôm cấp đông sẽ xuất hiện ở đây',
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            fontSize: 10,
                                            color: const Color(0xFF0284C7).withValues(alpha: 0.8),
                                          ),
                                        ),
                                        const SizedBox(height: 10),
                                        _buildWhiteShelfBar(),
                                      ],
                                    ),
                                  ),
                                )
                              : SingleChildScrollView(
                                  physics: const BouncingScrollPhysics(),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                                    children: freezerShelves.map((shelf) {
                                      return Column(
                                        children: [
                                          _buildShelfRow(shelf),
                                          _buildWhiteShelfBar(),
                                          const SizedBox(height: 6),
                                        ],
                                      );
                                    }).toList(),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),

                // 2. THANH NGĂN CÁCH THÉP XÁM GIỮA HAI NGĂN
                Container(
                  height: 10,
                  margin: const EdgeInsets.symmetric(horizontal: 2),
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0xFF64748B), Color(0xFF334155)],
                    ),
                  ),
                ),

                // 3. KHOANG NGĂN MÁT (Màu kem sáng ấm áp + dải đèn LED trần tủ)
                Expanded(
                  flex: 62,
                  child: DragTarget<Map<String, dynamic>>(
                    onWillAcceptWithDetails: (details) => details.data['id'] != null,
                    onAcceptWithDetails: (details) {
                      _moveItemToCompartment(details.data, FridgeClassifier.cooler);
                    },
                    builder: (context, candidateData, rejectedData) {
                      final isHovering = candidateData.isNotEmpty;
                      return Container(
                        margin: const EdgeInsets.fromLTRB(7, 0, 7, 7),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Color(0xFFFFFDF7), Color(0xFFF5F1E8)],
                          ),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: isHovering ? AppColors.macroFat : Colors.transparent,
                            width: isHovering ? 2.4 : 0,
                          ),
                        ),
                        child: Stack(
                          children: [
                            // Dải đèn LED trần ngăn mát
                            Positioned(
                              top: 4,
                              left: 0,
                              right: 0,
                              child: Center(
                                child: Container(
                                  width: 110,
                                  height: 5,
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(4),
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.white.withValues(alpha: 0.9),
                                        blurRadius: 10,
                                        spreadRadius: 2,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(4, 12, 4, 4),
                      child: coolerShelves.isEmpty
                          ? Center(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(Icons.kitchen_outlined, color: const Color(0xFFD97706).withValues(alpha: 0.6), size: 36),
                                    const SizedBox(height: 8),
                                    Text(
                                      'Ngăn mát trống',
                                      style: GoogleFonts.inter(
                                        fontSize: 14,
                                        fontWeight: FontWeight.bold,
                                        color: const Color(0xFF78350F),
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      'Bấm nút + để thêm nguyên liệu vào tủ',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: const Color(0xFF92400E).withValues(alpha: 0.85),
                                        height: 1.45,
                                      ),
                                    ),
                                    const SizedBox(height: 16),
                                    _buildWhiteShelfBar(isWarm: true),
                                    const SizedBox(height: 28),
                                    _buildWhiteShelfBar(isWarm: true),
                                  ],
                                ),
                              ),
                            )
                          : SingleChildScrollView(
                              physics: const BouncingScrollPhysics(),
                              child: Column(
                                children: coolerShelves.map((shelf) {
                                  return Column(
                                    children: [
                                      _buildShelfRow(shelf),
                                      _buildWhiteShelfBar(isWarm: true),
                                      const SizedBox(height: 8),
                                    ],
                                  );
                                }).toList(),
                              ),
                            ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),

        // HAI CHÂN ĐẾ TỦ LẠNH DƯỚI ĐÁY
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Container(
              margin: const EdgeInsets.only(left: 20),
              width: 24,
              height: 5,
              decoration: const BoxDecoration(
                color: Color(0xFF1E293B),
                borderRadius: BorderRadius.vertical(bottom: Radius.circular(3)),
              ),
            ),
            Container(
              margin: const EdgeInsets.only(right: 20),
              width: 24,
              height: 5,
              decoration: const BoxDecoration(
                color: Color(0xFF1E293B),
                borderRadius: BorderRadius.vertical(bottom: Radius.circular(3)),
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// Hàng nguyên liệu trên kệ (4 món mỗi hàng)
  Widget _buildShelfRow(List<Map<String, dynamic>> items) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceAround,
      children: List.generate(4, (index) {
        if (index < items.length) {
          return Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: _buildShelfItem(items[index]),
            ),
          );
        } else {
          return const Expanded(child: SizedBox());
        }
      }),
    );
  }

  /// Thanh kệ đỡ màu trắng
  Widget _buildWhiteShelfBar({bool isWarm = false}) {
    return Container(
      height: 4.5,
      margin: const EdgeInsets.symmetric(horizontal: 4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(3),
        boxShadow: [
          BoxShadow(
            color: isWarm
                ? const Color(0xFFD4A373).withValues(alpha: 0.3)
                : const Color(0xFF7DD3FC).withValues(alpha: 0.45),
            blurRadius: 2.5,
            offset: const Offset(0, 1.5),
          ),
        ],
        border: Border.all(
          color: isWarm ? const Color(0xFFFFE0B2) : const Color(0xFFBAE6FD),
          width: 0.9,
        ),
      ),
    );
  }

  void _moveItemToCompartment(Map<String, dynamic> draggedItem, String targetComp) {
    final draggedId = draggedItem['id'];
    final idx = _fridgeItems.indexWhere((i) => i['id'] == draggedId);
    if (idx == -1) return;
    if (_fridgeItems[idx]['compartment'] == targetComp) return;
    setState(() {
      _fridgeItems[idx]['compartment'] = targetComp;
    });
    _saveFridgeItems();
  }

  void _reorderItemOntoTarget(Map<String, dynamic> draggedItem, Map<String, dynamic> targetItem) {
    final draggedId = draggedItem['id'];
    final targetId = targetItem['id'];
    if (draggedId == targetId) return;

    final fromIdx = _fridgeItems.indexWhere((i) => i['id'] == draggedId);
    final toIdx = _fridgeItems.indexWhere((i) => i['id'] == targetId);
    if (fromIdx == -1 || toIdx == -1) return;

    setState(() {
      final item = _fridgeItems.removeAt(fromIdx);
      item['compartment'] = targetItem['compartment'];
      final newTargetIdx = _fridgeItems.indexWhere((i) => i['id'] == targetId);
      if (newTargetIdx != -1) {
        _fridgeItems.insert(fromIdx < toIdx ? newTargetIdx + 1 : newTargetIdx, item);
      } else {
        _fridgeItems.add(item);
      }
    });
    _saveFridgeItems();
  }

  Widget _buildShelfItemVisual(Map<String, dynamic> item, {bool isSelected = false, bool isDraggingFeedback = false}) {
    final daysLeft = SmartFridgeScreen.daysUntilExpiry(item);
    final isExpiringSoon = daysLeft != null && daysLeft <= 2;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Stack(
          clipBehavior: Clip.none,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: isDraggingFeedback
                    ? Colors.white.withValues(alpha: 0.92)
                    : (isSelected ? const Color(0xFFDCFCE7) : Colors.transparent),
                shape: BoxShape.circle,
                border: Border.all(
                  color: isDraggingFeedback
                      ? const Color(0xFF0284C7)
                      : (isSelected ? const Color(0xFF16A34A) : Colors.transparent),
                  width: 1.8,
                ),
                boxShadow: isSelected || isDraggingFeedback
                    ? [
                        BoxShadow(
                          color: (isDraggingFeedback ? const Color(0xFF0284C7) : const Color(0xFF16A34A)).withValues(alpha: 0.35),
                          blurRadius: 6,
                          spreadRadius: 1,
                        ),
                      ]
                    : null,
              ),
              child: Center(
                child: _buildItemIconWidget(item, size: 24),
              ),
            ),

            // Huy hiệu số lượng (x1, x2, x3...) ở góc dưới phải
            Positioned(
              right: -2,
              bottom: -2,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 0.5),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: AppColorsDark.textMuted, width: 0.8),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.08),
                      blurRadius: 2,
                    ),
                  ],
                ),
                child: Text(
                  SmartFridgeScreen.formatFridgeBadge(item),
                  style: const TextStyle(
                    fontSize: 7.5,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF334155),
                  ),
                ),
              ),
            ),

            // Tag Meal Prep nổi bật ở góc trên trái nếu là hộp nhựa Meal Prep
            if (item['isMealPrepBox'] == true)
              Positioned(
                left: -4,
                top: -4,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0284C7),
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: const Text(
                    '❄️ Hộp',
                    style: TextStyle(fontSize: 7, fontWeight: FontWeight.w800, color: Colors.white),
                  ),
                ),
              ),

            // Dấu tích xanh khi chọn
            if (isSelected && !isDraggingFeedback)
              Positioned(
                top: -2,
                right: -2,
                child: Container(
                  padding: const EdgeInsets.all(1.5),
                  decoration: const BoxDecoration(
                    color: Color(0xFF16A34A),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.check, size: 9, color: Colors.white),
                ),
              ),

            // Cảnh báo sắp hết hạn ở góc trên trái
            if (isExpiringSoon && !isDraggingFeedback)
              Positioned(
                top: -2,
                left: -2,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 3.5, vertical: 0.5),
                  decoration: BoxDecoration(
                    color: daysLeft <= 0 ? AppColors.error : AppColors.macroFat,
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Text(
                    daysLeft <= 0 ? '!' : '${daysLeft}n',
                    style: const TextStyle(
                      fontSize: 7.5,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          item['name']?.toString() ?? '',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 9.5,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.w600,
            color: isSelected ? const Color(0xFF15803D) : AppColorsDark.surface,
          ),
        ),
      ],
    );
  }

  /// Widget từng món ăn trên kệ (Chạm: chọn, Giữ: chỉnh sửa số lượng/gam, Giữ & kéo: sắp xếp / đổi ngăn)
  Widget _buildShelfItem(Map<String, dynamic> item) {
    final isSelected = _selectedItemIds.contains(item['id']);

    return DragTarget<Map<String, dynamic>>(
      onWillAcceptWithDetails: (details) => details.data['id'] != item['id'],
      onAcceptWithDetails: (details) {
        _reorderItemOntoTarget(details.data, item);
      },
      builder: (context, candidateData, rejectedData) {
        final isDropHover = candidateData.isNotEmpty;
        return LongPressDraggable<Map<String, dynamic>>(
          data: item,
          delay: const Duration(milliseconds: 280),
          onDragStarted: () {
            if (!_isDraggingIngredient) {
              setState(() => _isDraggingIngredient = true);
            }
          },
          onDragEnd: (_) {
            if (_isDraggingIngredient && mounted) {
              setState(() => _isDraggingIngredient = false);
            }
          },
          onDraggableCanceled: (_, _) {
            if (_isDraggingIngredient && mounted) {
              setState(() => _isDraggingIngredient = false);
            }
          },
          feedback: Material(
            color: Colors.transparent,
            child: Transform.scale(
              scale: 1.15,
              child: SizedBox(
                width: 68,
                child: _buildShelfItemVisual(item, isDraggingFeedback: true),
              ),
            ),
          ),
          childWhenDragging: Opacity(
            opacity: 0.28,
            child: _buildShelfItemVisual(item, isSelected: isSelected),
          ),
          child: GestureDetector(
            onTap: () => _toggleItemSelection(item['id']),
            onDoubleTap: () => _showEditItemDialog(item),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              decoration: isDropHover
                  ? BoxDecoration(
                      color: const Color(0xFF38BDF8).withValues(alpha: 0.22),
                      borderRadius: BorderRadius.circular(10),
                    )
                  : null,
              child: _buildShelfItemVisual(item, isSelected: isSelected),
            ),
          ),
        );
      },
    );
  }

  /// Thanh điều khiển dưới đáy (Nút Tạo công thức & Nút tròn cam thêm nguyên liệu, hoặc vùng thả "Bỏ khỏi tủ" khi đang kéo)
  Widget _buildBottomActionBar(int selectedCount) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkCard : AppColors.surface,
        border: Border(
          top: BorderSide(
            color: isDark ? AppColors.darkBorder : AppColors.outline,
          ),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.05),
            blurRadius: 8,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      child: _isDraggingIngredient
          ? DragTarget<Map<String, dynamic>>(
              onWillAcceptWithDetails: (_) => true,
              onAcceptWithDetails: (details) {
                setState(() => _isDraggingIngredient = false);
                _confirmDeleteDraggedItem(details.data);
              },
              builder: (context, candidateData, rejectedData) {
                final isHover = candidateData.isNotEmpty;
                return AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  width: double.infinity,
                  height: 50,
                  decoration: BoxDecoration(
                    color: isHover ? AppColors.error : AppColors.macroProtein,
                    borderRadius: BorderRadius.circular(16),
                    border: isHover
                        ? Border.all(color: Colors.white, width: 2)
                        : null,
                    boxShadow: [
                      BoxShadow(
                        color: AppColors.macroProtein.withValues(alpha: isHover ? 0.45 : 0.25),
                        blurRadius: isHover ? 12 : 6,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        isHover ? Icons.delete_forever_rounded : Icons.delete_outline_rounded,
                        color: Colors.white,
                        size: isHover ? 24 : 21,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        isHover ? 'Thả để xóa khỏi tủ' : 'Bỏ khỏi tủ',
                        style: GoogleFonts.inter(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                        ),
                      ),
                    ],
                  ),
                );
              },
            )
          : Row(
              children: [
                // Nút Tạo công thức
                Expanded(
                  child: SizedBox(
                    height: 48,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: SettingsService.instance.currentColor,
                        foregroundColor: SettingsService.instance.currentOnColor,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                      onPressed: _createRecipesFromSelected,
                      icon: const Icon(Icons.restaurant_menu, size: 20),
                      label: Text(
                        selectedCount > 0
                            ? 'Tạo công thức ($selectedCount món)'
                            : 'Tạo công thức (Tất cả)',
                        style: GoogleFonts.inter(
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                          color: SettingsService.instance.currentOnColor,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),

                // Nút Thêm nguyên liệu tròn màu cam nổi bật như trong ảnh
                Material(
                  color: const Color(0xFFF97316),
                  shape: const CircleBorder(),
                  elevation: 3,
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: _showAddMethodSelectionSheet,
                    child: Container(
                      width: 50,
                      height: 50,
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.add,
                        color: Colors.white,
                        size: 28,
                      ),
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}

/// CustomPainter vẽ các nhũ băng rủ xuống từ nóc ngăn đông (Icicles)
class IciclesPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: 0.95)
      ..style = PaintingStyle.fill;

    final borderPaint = Paint()
      ..color = const Color(0xFF7DD3FC).withValues(alpha: 0.6)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    final path = Path();
    path.moveTo(0, 0);
    path.lineTo(size.width, 0);

    const segments = 10;
    final segWidth = size.width / segments;
    for (int i = segments; i >= 0; i--) {
      final x = i * segWidth;
      final dripHeight = (i % 3 == 0) ? 14.0 : (i % 2 == 0 ? 8.0 : 11.0);
      path.lineTo(x + segWidth * 0.5, dripHeight);
      path.lineTo(x, 0);
    }
    path.close();

    canvas.drawPath(path, paint);
    canvas.drawPath(path, borderPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// CustomPainter vẽ các bông tuyết trang trí nền ngăn đông
class SnowflakesBackgroundPainter extends CustomPainter {
  void _drawFlake(Canvas canvas, Offset center, double r, Paint paint) {
    for (int i = 0; i < 6; i++) {
      final ang = (i * 60 - 90) * math.pi / 180.0;
      final end = Offset(
        center.dx + r * math.cos(ang),
        center.dy + r * math.sin(ang),
      );
      canvas.drawLine(center, end, paint);

      for (final branch in [
        [0.48, 0.28],
        [0.74, 0.22],
      ]) {
        final frac = branch[0];
        final blen = r * branch[1];
        final bOrigin = Offset(
          center.dx + r * frac * math.cos(ang),
          center.dy + r * frac * math.sin(ang),
        );
        for (final side in [-1.0, 1.0]) {
          final ba = ang + side * 42 * math.pi / 180.0;
          canvas.drawLine(
            bOrigin,
            Offset(bOrigin.dx + blen * math.cos(ba), bOrigin.dy + blen * math.sin(ba)),
            paint,
          );
        }
      }
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final specs = [
      [0.14, 0.24, 14.0, 0.65],
      [0.86, 0.22, 16.0, 0.70],
      [0.32, 0.34, 9.0, 0.45],
      [0.70, 0.36, 10.0, 0.48],
      [0.52, 0.46, 20.0, 0.35],
      [0.18, 0.74, 12.0, 0.58],
      [0.83, 0.78, 15.0, 0.65],
      [0.48, 0.84, 10.0, 0.45],
    ];
    for (final s in specs) {
      final paint = Paint()
        ..color = Colors.white.withValues(alpha: s[3])
        ..strokeWidth = s[2] > 13 ? 1.5 : 1.1
        ..strokeCap = StrokeCap.round;
      _drawFlake(
        canvas,
        Offset(size.width * s[0], size.height * s[1]),
        s[2],
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}


class _ManualAddIngredientSheet extends StatefulWidget {
  final List<Map<String, dynamic>> dbIngredients;
  final Function(Map<String, dynamic>) onAddItem;
  final Widget Function(Map<String, dynamic>, {double size}) buildItemIcon;

  const _ManualAddIngredientSheet({
    required this.dbIngredients,
    required this.onAddItem,
    required this.buildItemIcon,
  });

  @override
  State<_ManualAddIngredientSheet> createState() => _ManualAddIngredientSheetState();
}

class _ManualAddIngredientSheetState extends State<_ManualAddIngredientSheet> {
  late final TextEditingController _searchCtrl;
  late final TextEditingController _customNameCtrl;
  String _query = '';
  final Set<Map<String, dynamic>> _selectedItems = {};

  @override
  void initState() {
    super.initState();
    _searchCtrl = TextEditingController();
    _customNameCtrl = TextEditingController();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _customNameCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final filtered = widget.dbIngredients.where((i) {
      final n = (i['name'] ?? '').toString();
      return IngredientNormalizer.matchesSearch(n, _query);
    }).toList();

    return Container(
      height: MediaQuery.of(context).size.height * 0.85,
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom + 12,
        left: 16,
        right: 16,
        top: 14,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.outlineVariant,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Nhập tay nguyên liệu',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
              ),
              if (_selectedItems.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFFDCFCE7),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFF16A34A)),
                  ),
                  child: Text(
                    'Đã chọn ${_selectedItems.length} món',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                      color: Color(0xFF15803D),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _searchCtrl,
            onChanged: (val) {
              setState(() {
                _query = val;
              });
            },
            decoration: InputDecoration(
              hintText: 'Tìm kiếm nguyên liệu (thịt, rau, trứng, cá...)...',
              prefixIcon: const Icon(Icons.search, size: 20),
              suffixIcon: _query.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear, size: 18),
                      onPressed: () {
                        _searchCtrl.clear();
                        setState(() {
                          _query = '';
                        });
                      },
                    )
                  : null,
              isDense: true,
              filled: true,
              fillColor: AppColors.surfaceContainerLow,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 10),
          Expanded(
            child: filtered.isEmpty
                ? Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Text('Không thấy trong từ điển? Thêm trực tiếp:'),
                        const SizedBox(height: 8),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 20),
                          child: TextField(
                            controller: _customNameCtrl,
                            decoration: const InputDecoration(
                              hintText: 'Nhập tên món (ví dụ: Nạc dăm lợn)',
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        ElevatedButton.icon(
                          onPressed: () {
                            if (_customNameCtrl.text.trim().isNotEmpty) {
                              final name = _customNameCtrl.text.trim();
                              final customDetails = IngredientNormalizer.getIngredientDetails(name);
                              widget.onAddItem({
                                'name': name,
                                'icon': customDetails['icon']?.toString() ?? '🥗',
                                'weight': 150,
                              });
                              Navigator.pop(context);
                            }
                          },
                          icon: const Icon(Icons.add),
                          label: const Text('Thêm món này vào tủ lạnh'),
                        ),
                      ],
                    ),
                  )
                : ListView.separated(
                    itemCount: filtered.length,
                    separatorBuilder: (context, index) => const SizedBox(height: 6),
                    itemBuilder: (_, idx) {
                      final item = filtered[idx];
                      final isSelected = _selectedItems.contains(item);
                      final comp = FridgeClassifier.classify(item['name'] ?? '');
                      final isFreezer = comp == FridgeClassifier.freezer;
                      return InkWell(
                        onTap: () {
                          setState(() {
                            if (isSelected) {
                              _selectedItems.remove(item);
                            } else {
                              _selectedItems.add(item);
                            }
                          });
                        },
                        borderRadius: BorderRadius.circular(12),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? const Color(0xFFDCFCE7)
                                : AppColors.surfaceContainerLow.withValues(alpha: 0.5),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: isSelected
                                  ? const Color(0xFF16A34A)
                                  : Colors.grey.withValues(alpha: 0.2),
                              width: isSelected ? 1.8 : 1.0,
                            ),
                          ),
                          child: Row(
                            children: [
                              widget.buildItemIcon(item, size: 28),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      item['name']?.toString() ?? '',
                                      style: TextStyle(
                                        fontWeight: isSelected ? FontWeight.bold : FontWeight.w600,
                                        fontSize: 14,
                                        color: isSelected ? const Color(0xFF14532D) : AppColors.onSurface,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Row(
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                                          decoration: BoxDecoration(
                                            color: isFreezer
                                                ? Colors.lightBlue.withValues(alpha: 0.2)
                                                : Colors.green.withValues(alpha: 0.2),
                                            borderRadius: BorderRadius.circular(4),
                                          ),
                                          child: Text(
                                            isFreezer ? '❄️ Ngăn đông' : '🍃 Ngăn mát',
                                            style: TextStyle(
                                              fontSize: 10,
                                              fontWeight: FontWeight.bold,
                                              color: isFreezer ? Colors.blue[800] : Colors.green[800],
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Text(
                                          '${item['kcalPer100g']} kcal/100g',
                                          style: const TextStyle(fontSize: 11, color: Colors.grey),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              Container(
                                width: 28,
                                height: 28,
                                decoration: BoxDecoration(
                                  color: isSelected ? const Color(0xFF16A34A) : Colors.transparent,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: isSelected ? const Color(0xFF16A34A) : Colors.grey.withValues(alpha: 0.5),
                                    width: 1.6,
                                  ),
                                ),
                                child: isSelected
                                    ? const Icon(Icons.check, size: 18, color: Colors.white)
                                    : null,
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            height: 50,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: _selectedItems.isNotEmpty ? SettingsService.instance.currentColor : Colors.grey[400],
                foregroundColor: _selectedItems.isNotEmpty ? SettingsService.instance.currentOnColor : Colors.white,
                elevation: _selectedItems.isNotEmpty ? 2 : 0,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              onPressed: _selectedItems.isNotEmpty
                  ? () {
                      for (final item in _selectedItems) {
                        widget.onAddItem(item);
                      }
                      Navigator.pop(context);
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('Đã thêm ${_selectedItems.length} món vào tủ lạnh!'),
                          backgroundColor: AppColors.success,
                          duration: const Duration(seconds: 2),
                        ),
                      );
                    }
                  : null,
              icon: const Icon(Icons.check_circle_outline),
              label: Text(
                _selectedItems.isNotEmpty
                    ? 'Thêm ${_selectedItems.length} nguyên liệu đã chọn'
                    : 'Chọn các món để thêm vào tủ',
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
