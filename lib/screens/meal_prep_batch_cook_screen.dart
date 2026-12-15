import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/ai/ingredient_normalizer.dart';
import '../services/api_service.dart';
import '../services/nutrition_advanced_api_service.dart';
import '../services/settings_service.dart';
import '../theme/app_theme.dart';
import 'cooking_timer_screen.dart';
import 'smart_fridge_screen.dart';

class YieldFactorPreset {
  final String id;
  final String ingredientName;
  final String cookingMethod;
  final double rawToCookedFactor;
  final double kcalPer100gRaw;
  final double proteinPer100gRaw;
  final double carbsPer100gRaw;
  final double fatPer100gRaw;

  const YieldFactorPreset({
    required this.id,
    required this.ingredientName,
    required this.cookingMethod,
    required this.rawToCookedFactor,
    required this.kcalPer100gRaw,
    required this.proteinPer100gRaw,
    required this.carbsPer100gRaw,
    required this.fatPer100gRaw,
  });

  String get displayLabel => '$ingredientName ($cookingMethod)';
}

class BatchIngredientEntry {
  final YieldFactorPreset preset;
  final double rawWeightG;
  final double cookedWeightG;
  final String? displayTitle;
  final int? portions;

  const BatchIngredientEntry({
    required this.preset,
    required this.rawWeightG,
    required this.cookedWeightG,
    this.displayTitle,
    this.portions,
  });
}

class MealPrepBatchCookScreen extends StatefulWidget {
  final String? initialBatchName;
  final int? initialServings;
  final List<Map<String, dynamic>>? initialRawIngredients;

  const MealPrepBatchCookScreen({
    super.key,
    this.initialBatchName,
    this.initialServings,
    this.initialRawIngredients,
  });

  static const String _pendingBatchKey = 'eatgym_pending_batch_prep_task';

  static Future<void> savePendingBatchTask(Map<String, dynamic>? task) async {
    final prefs = await SharedPreferences.getInstance();
    if (task == null) {
      await prefs.remove(_pendingBatchKey);
      return;
    }
    await prefs.setString(_pendingBatchKey, jsonEncode(task));
  }

  static Future<Map<String, dynamic>?> loadPendingBatchTask() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_pendingBatchKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map ? Map<String, dynamic>.from(decoded) : null;
    } catch (_) {
      return null;
    }
  }

  static Future<void> clearPendingBatchTask() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_pendingBatchKey);
  }

  static Future<void> saveCookedBatchCombo({
    required String name,
    required int servings,
    required List<BatchIngredientEntry> entries,
  }) async {
    if (entries.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    final suffix = await ApiService.getAccountStorageSuffix();
    final key = 'eatgym_mealprep_combos_history_$suffix';
    final List<Map<String, dynamic>> current = await loadCookedBatchCombos();

    final newCombo = {
      'id': 'combo_${DateTime.now().millisecondsSinceEpoch}',
      'name': name.trim().isEmpty ? 'Combo Meal Prep $servings hộp' : name.trim(),
      'servings': servings,
      'updatedAt': DateTime.now().toIso8601String(),
      'ingredients': entries
          .map((e) => {
                'name': e.preset.ingredientName,
                'amount': e.rawWeightG.round(),
                'unit': 'g',
                if (e.portions != null) 'portions': e.portions,
              })
          .toList(),
    };

    current.removeWhere(
      (c) => (c['name'] ?? '').toString().toLowerCase() == (newCombo['name'] as String).toLowerCase(),
    );
    current.insert(0, newCombo);
    if (current.length > 20) current.removeRange(20, current.length);
    await prefs.setString(key, jsonEncode(current));
  }

  static Future<List<Map<String, dynamic>>> loadCookedBatchCombos() async {
    final prefs = await SharedPreferences.getInstance();
    final suffix = await ApiService.getAccountStorageSuffix();
    final key = 'eatgym_mealprep_combos_history_$suffix';
    final raw = prefs.getString(key);
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
      }
    } catch (_) {}
    return [];
  }

  static bool _isSeasoningItem(String norm, String unit, double amount) {
    if (unit == 'ml' && amount <= 60) return true;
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

  static List<BatchIngredientEntry> buildEntriesFromRawIngredients(
    List<Map<String, dynamic>> rawIngredients,
  ) {
    final Map<String, Map<String, dynamic>> grouped = {};
    for (final ing in rawIngredients) {
      final name = (ing['name'] ?? '').toString().trim();
      final double amount = (ing['amount'] as num?)?.toDouble() ?? 0.0;
      if (name.isEmpty || amount <= 0) continue;
      final unit = (ing['unit'] ?? 'g').toString().toLowerCase().trim();
      final norm = IngredientNormalizer.removeDiacritics(name.toLowerCase());
      if (_isSeasoningItem(norm, unit, amount)) continue;

      YieldFactorPreset matched;
      if (norm.contains('uc ga')) {
        matched = defaultPresets.firstWhere((p) => p.id == 'chicken_breast_sear');
      } else if (norm.contains('thit bo') || norm.contains('than bo')) {
        matched = defaultPresets.firstWhere((p) => p.id == 'beef_lean');
      } else if (norm.contains('thit heo') || norm.contains('than heo')) {
        matched = defaultPresets.firstWhere((p) => p.id == 'pork_lean');
      } else if (norm.contains('ca hoi')) {
        matched = defaultPresets.firstWhere((p) => p.id == 'salmon_fillet');
      } else if (norm.contains('gao lut')) {
        matched = defaultPresets.firstWhere((p) => p.id == 'brown_rice');
      } else if (norm.contains('gao te') || norm.contains('gao trang')) {
        matched = defaultPresets.firstWhere((p) => p.id == 'white_rice');
      } else if (norm.contains('khoai lang')) {
        matched = defaultPresets.firstWhere((p) => p.id == 'sweet_potato');
      } else if (norm.contains('mi y') || norm.contains('spaghetti')) {
        matched = defaultPresets.firstWhere((p) => p.id == 'pasta_whole_wheat');
      } else if (norm.contains('bong cai')) {
        matched = defaultPresets.firstWhere((p) => p.id == 'broccoli');
      } else if (norm.contains('dau co ve') || norm.contains('ca rot') || norm.contains('bap ngot')) {
        matched = defaultPresets.firstWhere((p) => p.id == 'green_beans_carrot');
      } else {
        matched = YieldFactorPreset(
          id: 'custom_${norm.replaceAll(' ', '_')}',
          ingredientName: name,
          cookingMethod: 'Chế biến Meal Prep',
          rawToCookedFactor: unit == 'ml' ? 1.0 : 0.85,
          kcalPer100gRaw: 120,
          proteinPer100gRaw: 10,
          carbsPer100gRaw: 12,
          fatPer100gRaw: 3,
        );
      }

      final int portions = (ing['portions'] as num?)?.toInt() ?? 1;
      final bool mergeByPreset = !matched.id.startsWith('custom_') && matched.id != 'green_beans_carrot';
      final groupKey = mergeByPreset ? matched.id : '${norm}__${matched.id}';
      if (grouped.containsKey(groupKey)) {
        grouped[groupKey]!['rawWeightG'] = (grouped[groupKey]!['rawWeightG'] as double) + amount;
        grouped[groupKey]!['portions'] = (grouped[groupKey]!['portions'] as int) + portions;
      } else {
        grouped[groupKey] = {
          'preset': matched,
          'displayTitle': mergeByPreset ? matched.displayLabel : '$name (${matched.cookingMethod})',
          'rawWeightG': amount,
          'portions': portions,
        };
      }
    }

    return grouped.values.map((item) {
      final preset = item['preset'] as YieldFactorPreset;
      final rawG = item['rawWeightG'] as double;
      final cookedG = ((rawG * preset.rawToCookedFactor) * 100).round() / 100.0;
      return BatchIngredientEntry(
        preset: preset,
        rawWeightG: rawG,
        cookedWeightG: cookedG,
        displayTitle: item['displayTitle'] as String,
        portions: item['portions'] as int,
      );
    }).toList();
  }

  /// Quy đổi khối lượng sống <-> chín chuẩn xác, dùng cả offline & đồng bộ công thức backend.
  static Map<String, double> convertWeight({
    required double inputWeightG,
    required String inputState, // 'raw' hoặc 'cooked'
    required double rawToCookedFactor,
    required int servings,
  }) {
    final safeFactor = rawToCookedFactor <= 0 ? 1.0 : rawToCookedFactor;
    final safeServings = servings < 1 ? 1 : servings;
    final rawWeightG = inputState == 'raw' ? inputWeightG : (inputWeightG / safeFactor);
    final cookedWeightG = inputState == 'cooked' ? inputWeightG : (inputWeightG * safeFactor);

    double round2(double v) => (v * 100).round() / 100.0;
    return {
      'rawWeightG': round2(rawWeightG),
      'cookedWeightG': round2(cookedWeightG),
      'rawWeightPerServingG': round2(rawWeightG / safeServings),
      'cookedWeightPerServingG': round2(cookedWeightG / safeServings),
    };
  }

  static const List<YieldFactorPreset> defaultPresets = [
    YieldFactorPreset(
      id: 'chicken_breast_sear',
      ingredientName: 'Ức gà phi lê không da',
      cookingMethod: 'Áp chảo / Nướng sốt',
      rawToCookedFactor: 0.75,
      kcalPer100gRaw: 120,
      proteinPer100gRaw: 23,
      carbsPer100gRaw: 0,
      fatPer100gRaw: 2.6,
    ),
    YieldFactorPreset(
      id: 'chicken_breast_boil',
      ingredientName: 'Ức gà phi lê không da',
      cookingMethod: 'Luộc / Hấp',
      rawToCookedFactor: 0.78,
      kcalPer100gRaw: 120,
      proteinPer100gRaw: 23,
      carbsPer100gRaw: 0,
      fatPer100gRaw: 2.6,
    ),
    YieldFactorPreset(
      id: 'beef_lean',
      ingredientName: 'Thịt thăn bò nạc',
      cookingMethod: 'Hầm / Áp chảo sốt tiêu',
      rawToCookedFactor: 0.72,
      kcalPer100gRaw: 145,
      proteinPer100gRaw: 22,
      carbsPer100gRaw: 0,
      fatPer100gRaw: 6.0,
    ),
    YieldFactorPreset(
      id: 'pork_lean',
      ingredientName: 'Thịt thăn heo / Nạc vai',
      cookingMethod: 'Kho / Nướng xá xíu',
      rawToCookedFactor: 0.74,
      kcalPer100gRaw: 143,
      proteinPer100gRaw: 21,
      carbsPer100gRaw: 0,
      fatPer100gRaw: 6.0,
    ),
    YieldFactorPreset(
      id: 'salmon_fillet',
      ingredientName: 'Phi lê cá hồi',
      cookingMethod: 'Áp chảo / Nướng sốt cam',
      rawToCookedFactor: 0.82,
      kcalPer100gRaw: 208,
      proteinPer100gRaw: 20,
      carbsPer100gRaw: 0,
      fatPer100gRaw: 13.0,
    ),
    YieldFactorPreset(
      id: 'brown_rice',
      ingredientName: 'Gạo lứt (hạt khô)',
      cookingMethod: 'Nấu cơm',
      rawToCookedFactor: 2.30,
      kcalPer100gRaw: 362,
      proteinPer100gRaw: 7.5,
      carbsPer100gRaw: 76.0,
      fatPer100gRaw: 2.7,
    ),
    YieldFactorPreset(
      id: 'white_rice',
      ingredientName: 'Gạo tẻ trắng (hạt khô)',
      cookingMethod: 'Nấu cơm',
      rawToCookedFactor: 2.40,
      kcalPer100gRaw: 350,
      proteinPer100gRaw: 7.0,
      carbsPer100gRaw: 78.0,
      fatPer100gRaw: 0.8,
    ),
    YieldFactorPreset(
      id: 'sweet_potato',
      ingredientName: 'Khoai lang tươi',
      cookingMethod: 'Hấp / Nướng',
      rawToCookedFactor: 0.95,
      kcalPer100gRaw: 86,
      proteinPer100gRaw: 1.6,
      carbsPer100gRaw: 20.0,
      fatPer100gRaw: 0.1,
    ),
    YieldFactorPreset(
      id: 'pasta_whole_wheat',
      ingredientName: 'Mì Ý nguyên cám (khô)',
      cookingMethod: 'Luộc',
      rawToCookedFactor: 2.20,
      kcalPer100gRaw: 348,
      proteinPer100gRaw: 13.0,
      carbsPer100gRaw: 69.0,
      fatPer100gRaw: 2.5,
    ),
    YieldFactorPreset(
      id: 'broccoli',
      ingredientName: 'Bông cải xanh',
      cookingMethod: 'Chần sơ cấp đông',
      rawToCookedFactor: 0.90,
      kcalPer100gRaw: 34,
      proteinPer100gRaw: 2.8,
      carbsPer100gRaw: 7.0,
      fatPer100gRaw: 0.4,
    ),
    YieldFactorPreset(
      id: 'green_beans_carrot',
      ingredientName: 'Đậu cô ve / Cà rốt',
      cookingMethod: 'Chần sơ cấp đông',
      rawToCookedFactor: 0.92,
      kcalPer100gRaw: 35,
      proteinPer100gRaw: 1.8,
      carbsPer100gRaw: 7.5,
      fatPer100gRaw: 0.2,
    ),
  ];

  @override
  State<MealPrepBatchCookScreen> createState() => _MealPrepBatchCookScreenState();
}

class _MealPrepBatchCookScreenState extends State<MealPrepBatchCookScreen> {
  final TextEditingController _batchNameCtrl = TextEditingController(text: 'Mẻ Meal Prep cấp đông');
  final TextEditingController _weightCtrl = TextEditingController(text: '800');

  late List<YieldFactorPreset> _presets;
  late YieldFactorPreset _selectedPreset;
  String _inputState = 'raw'; // 'raw' (Tổng sống) hoặc 'cooked' (Chín / 1 hộp hoặc tổng)
  bool _cookedPerBoxMode = false; // Khi chọn 'cooked', cho phép nhập lượng chín cho 1 hộp
  int _daysCount = 2; // Phần 1: Số ngày Meal Prep (cập nhật tên mẻ)
  int _itemServings = 4; // Phần 2: Số hộp chia cho món đang chọn/thêm
  int? _editingIndex;
  bool _isSaving = false;

  final List<BatchIngredientEntry> _batchEntries = [];

  @override
  void initState() {
    super.initState();
    _presets = List<YieldFactorPreset>.from(MealPrepBatchCookScreen.defaultPresets);
    _selectedPreset = _presets.first;
    if (widget.initialServings != null && widget.initialServings! > 0) {
      _daysCount = widget.initialServings!.clamp(1, 14);
      _itemServings = _daysCount;
    }
    if (widget.initialBatchName != null && widget.initialBatchName!.trim().isNotEmpty) {
      _batchNameCtrl.text = _formatBatchNameWithDays(widget.initialBatchName!.trim(), _daysCount);
    } else {
      _batchNameCtrl.text = 'Mẻ Meal Prep cấp đông ($_daysCount ngày)';
    }
    if (widget.initialRawIngredients != null && widget.initialRawIngredients!.isNotEmpty) {
      _batchEntries.addAll(
        MealPrepBatchCookScreen.buildEntriesFromRawIngredients(widget.initialRawIngredients!),
      );
      if (_batchEntries.isNotEmpty && _batchEntries.first.portions != null && _batchEntries.first.portions! > 0) {
        _itemServings = _batchEntries.first.portions!;
      }
    }
    _loadRemoteYieldFactors();
  }

  String _formatBatchNameWithDays(String rawName, int days) {
    final cleaned = rawName
        .replaceAll(RegExp(r'\s*\([^)]*(?:ngày|Ngày)[^)]*\)\s*$'), '')
        .trim();
    final base = cleaned.isEmpty ? 'Mẻ Meal Prep cấp đông' : cleaned;
    return '$base ($days ngày)';
  }

  void _updateDaysCount(int newDays) {
    final clamped = newDays.clamp(1, 14);
    setState(() {
      _daysCount = clamped;
      _batchNameCtrl.text = _formatBatchNameWithDays(_batchNameCtrl.text, clamped);
    });
  }

  @override
  void dispose() {
    _batchNameCtrl.dispose();
    _weightCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadRemoteYieldFactors() async {
    try {
      final res = await NutritionAdvancedApiService.getYieldFactors();
      final rawList = res['yieldFactors'];
      if (rawList is! List || rawList.isEmpty) return;

      final List<YieldFactorPreset> merged = List.from(MealPrepBatchCookScreen.defaultPresets);
      for (final item in rawList) {
        if (item is! Map) continue;
        final name = (item['ingredientName'] ?? item['ingredient_name'] ?? '').toString().trim();
        final method = (item['cookingMethod'] ?? item['cooking_method'] ?? '').toString().trim();
        final factor = (item['rawToCookedFactor'] as num?)?.toDouble() ??
            (item['raw_to_cooked_factor'] as num?)?.toDouble();
        if (name.isEmpty || factor == null || factor <= 0) continue;

        final exists = merged.any(
          (p) => p.ingredientName.toLowerCase() == name.toLowerCase() && p.cookingMethod.toLowerCase() == method.toLowerCase(),
        );
        if (!exists) {
          merged.add(
            YieldFactorPreset(
              id: (item['id'] ?? '${name}_$method').toString(),
              ingredientName: name,
              cookingMethod: method.isEmpty ? 'Chế biến' : method,
              rawToCookedFactor: factor,
              kcalPer100gRaw: 130,
              proteinPer100gRaw: 20,
              carbsPer100gRaw: 5,
              fatPer100gRaw: 4,
            ),
          );
        }
      }
      if (mounted) {
        setState(() {
          _presets = merged;
        });
      }
    } catch (_) {
      // Offline hoặc chưa đăng nhập backend -> dùng bộ hệ số chuẩn cục bộ
    }
  }

  Map<String, double> _calculateCurrentPreview() {
    final parsed = double.tryParse(_weightCtrl.text.trim().replaceAll(',', '.')) ?? 0;
    final effectiveInput = (_inputState == 'cooked' && _cookedPerBoxMode)
        ? (parsed * _itemServings)
        : parsed;

    if (effectiveInput <= 0) {
      return {
        'rawWeightG': 0,
        'cookedWeightG': 0,
        'rawWeightPerServingG': 0,
        'cookedWeightPerServingG': 0,
      };
    }

    return MealPrepBatchCookScreen.convertWeight(
      inputWeightG: effectiveInput,
      inputState: _inputState,
      rawToCookedFactor: _selectedPreset.rawToCookedFactor,
      servings: _itemServings,
    );
  }

  void _selectEntryForEditing(int idx) {
    final entry = _batchEntries[idx];
    setState(() {
      _editingIndex = idx;
      final existingIdx = _presets.indexWhere((p) => p.id == entry.preset.id);
      if (existingIdx >= 0) {
        _selectedPreset = _presets[existingIdx];
      } else {
        _presets.add(entry.preset);
        _selectedPreset = entry.preset;
      }
      _inputState = 'raw';
      _cookedPerBoxMode = false;
      _itemServings = (entry.portions != null && entry.portions! > 0) ? entry.portions! : _itemServings;
      _weightCtrl.text = entry.rawWeightG.round().toString();
    });
  }

  void _addCurrentIngredientToBatch() {
    final preview = _calculateCurrentPreview();
    final rawG = preview['rawWeightG'] ?? 0;
    final cookedG = preview['cookedWeightG'] ?? 0;
    if (rawG <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Vui lòng nhập khối lượng lớn hơn 0g!'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    setState(() {
      if (_editingIndex != null && _editingIndex! < _batchEntries.length) {
        final prev = _batchEntries[_editingIndex!];
        final samePreset = prev.preset.id == _selectedPreset.id;
        _batchEntries[_editingIndex!] = BatchIngredientEntry(
          preset: _selectedPreset,
          rawWeightG: rawG,
          cookedWeightG: cookedG,
          displayTitle: samePreset ? prev.displayTitle : _selectedPreset.displayLabel,
          portions: _itemServings,
        );
        _editingIndex = null;
      } else {
        _batchEntries.add(
          BatchIngredientEntry(
            preset: _selectedPreset,
            rawWeightG: rawG,
            cookedWeightG: cookedG,
            portions: _itemServings,
          ),
        );
      }
    });
  }

  Future<void> _saveBatch() async {
    if (_batchEntries.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Hãy thêm ít nhất 1 nguyên liệu vào mẻ Meal Prep!'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    setState(() => _isSaving = true);
    final batchName = _batchNameCtrl.text.trim().isEmpty
        ? 'Mẻ Meal Prep ($_daysCount ngày)'
        : _batchNameCtrl.text.trim();

    bool syncedServer = false;
    try {
      await NutritionAdvancedApiService.createMealPrepBatch(
        name: batchName,
        servings: _daysCount,
        items: _batchEntries.map((e) {
          return {
            'yieldFactorId': e.preset.id,
            'inputWeightG': e.rawWeightG,
            'inputState': 'raw',
          };
        }).toList(),
      );
      syncedServer = true;
    } catch (_) {
      // Offline vẫn thông báo thành công local để người dùng tiếp tục nấu
    }

    if (mounted) {
      await MealPrepBatchCookScreen.saveCookedBatchCombo(
        name: batchName,
        servings: _daysCount,
        entries: _batchEntries,
      );
    }

    if (!mounted) return;
    setState(() => _isSaving = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          syncedServer
              ? '❄️ Đã lưu mẻ "$batchName" ($_daysCount ngày) lên hệ thống!'
              : '❄️ Đã tính xong mẻ "$batchName" ($_daysCount ngày) — sẵn sàng nấu & chia hộp!',
        ),
        backgroundColor: const Color(0xFF0F766E),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  int _estimateCookMinutes(YieldFactorPreset preset) {
    final m = preset.cookingMethod.toLowerCase();
    if (m.contains('chần')) return 2;
    if (m.contains('nấu cơm')) return 25;
    if (m.contains('hầm') || m.contains('kho')) return 25;
    if (m.contains('hấp') || m.contains('luộc')) return 12;
    if (m.contains('áp chảo') || m.contains('nướng')) return 10;
    return 10;
  }

  Future<void> _startBatchCookingGuide() async {
    if (_batchEntries.isEmpty) {
      _addCurrentIngredientToBatch();
      if (_batchEntries.isEmpty) return;
    }

    MealPrepBatchCookScreen.saveCookedBatchCombo(
      name: _batchNameCtrl.text.trim(),
      servings: _daysCount,
      entries: _batchEntries,
    );

    final ingredientsList = _batchEntries
        .map((e) {
          final itemServings = (e.portions != null && e.portions! > 0) ? e.portions! : _itemServings;
          return {
            'name': e.displayTitle ?? '${e.preset.ingredientName} (${e.preset.cookingMethod})',
            'amount': e.rawWeightG.round(),
            'unit': 'g sống → ~${e.cookedWeightG.round()}g chín (${(e.cookedWeightG / itemServings).round()}g/hộp)',
          };
        })
        .toList();

    final totalKcal = _batchEntries.fold<double>(
      0,
      (s, e) => s + (e.rawWeightG / 100.0) * e.preset.kcalPer100gRaw,
    );
    final totalP = _batchEntries.fold<double>(
      0,
      (s, e) => s + (e.rawWeightG / 100.0) * e.preset.proteinPer100gRaw,
    );
    final totalC = _batchEntries.fold<double>(
      0,
      (s, e) => s + (e.rawWeightG / 100.0) * e.preset.carbsPer100gRaw,
    );
    final totalF = _batchEntries.fold<double>(
      0,
      (s, e) => s + (e.rawWeightG / 100.0) * e.preset.fatPer100gRaw,
    );

    // Tạo hướng dẫn nấu RIÊNG TỪNG MẺ (từng món một) + danh sách hộp nhựa cấp đông
    final List<Map<String, dynamic>> perBatchSteps = [];
    final List<Map<String, dynamic>> mealPrepBoxes = [];

    for (int i = 0; i < _batchEntries.length; i++) {
      final e = _batchEntries[i];
      final itemServings = (e.portions != null && e.portions! > 0) ? e.portions! : _itemServings;
      final cookedPerBoxG = (e.cookedWeightG / itemServings).round();
      final itemName = (e.displayTitle ?? e.preset.displayLabel).replaceAll(RegExp(r'\s*\([^)]*\)\s*$'), '').trim();
      final cookMins = _estimateCookMinutes(e.preset);
      final method = e.preset.cookingMethod;
      final isProtein = e.preset.proteinPer100gRaw >= 15;

      perBatchSteps.add({
        'title': 'Mẻ ${i + 1}/${_batchEntries.length} • Sơ chế $itemName',
        'step': 'Cân chuẩn ${e.rawWeightG.round()}g sống $itemName, rửa sạch và sơ chế'
            '${isProtein ? " (có thể ướp gia vị nhẹ cho thấm đều trước khi $method)" : ""}.',
        'timeMinutes': 0,
        'needsTimer': false,
      });

      perBatchSteps.add({
        'title': 'Mẻ ${i + 1}/${_batchEntries.length} • $method $itemName ($cookMins phút)',
        'step': 'Thực hiện $method toàn bộ ${e.rawWeightG.round()}g $itemName trong khoảng $cookMins phút cho đến khi đạt độ chín chuẩn.'
            '${method.toLowerCase().contains("chần") ? " Vớt ra ngâm nước đá lạnh ngay để giữ màu xanh giòn." : ""}',
        'timeMinutes': cookMins,
        'needsTimer': true,
      });

      perBatchSteps.add({
        'title': 'Mẻ ${i + 1}/${_batchEntries.length} • Chia $itemServings hộp $itemName',
        'step': 'Để ráo/nguội bớt rồi đặt hộp nhựa lên cân tiểu ly, chia đều ~${e.cookedWeightG.round()}g chín vào $itemServings hộp nhựa (${cookedPerBoxG}g chín/hộp) và dán nhãn tên "$itemName".',
        'timeMinutes': 0,
        'needsTimer': false,
      });

      final itemKcalPerBox = (((e.rawWeightG / 100.0) * e.preset.kcalPer100gRaw) / itemServings).round();
      final itemProPerBox = (((e.rawWeightG / 100.0) * e.preset.proteinPer100gRaw) / itemServings).round();
      final itemCarbPerBox = (((e.rawWeightG / 100.0) * e.preset.carbsPer100gRaw) / itemServings).round();
      final itemFatPerBox = (((e.rawWeightG / 100.0) * e.preset.fatPer100gRaw) / itemServings).round();

      mealPrepBoxes.add({
        'name': itemName,
        'cookingMethod': method,
        'boxCount': itemServings,
        'cookedPerBoxG': cookedPerBoxG,
        'kcalPerBox': itemKcalPerBox,
        'proteinPerBox': itemProPerBox,
        'carbsPerBox': itemCarbPerBox,
        'fatPerBox': itemFatPerBox,
      });
    }

    perBatchSteps.add({
      'title': 'Hoàn tất • Cất toàn bộ hộp nhựa vào Ngăn đông',
      'step': 'Đậy kín nắp ${mealPrepBoxes.fold<int>(0, (s, b) => s + (b['boxCount'] as int))} hộp nhựa, xếp gọn vào Ngăn đông (-18°C). Khi hoàn thành, bấm "Cất hộp vào Ngăn đông Tủ lạnh" để lưu theo dõi!',
      'timeMinutes': 0,
      'needsTimer': false,
    });

    final batchRecipe = {
      'id': 'mealprep_batch_${DateTime.now().millisecondsSinceEpoch}',
      'title': _batchNameCtrl.text.trim(),
      'kcal': (totalKcal / _daysCount).round(),
      'protein': (totalP / _daysCount).round(),
      'carbs': (totalC / _daysCount).round(),
      'fat': (totalF / _daysCount).round(),
      'ingredients': ingredientsList,
      'mealPrepBoxes': mealPrepBoxes,
      'steps': perBatchSteps,
    };

    final ok = await SmartFridgeScreen.ensureIngredientsBeforeCooking(context, batchRecipe);
    if (!ok || !mounted) return;

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CookingTimerScreen(recipe: batchRecipe),
      ),
    );
  }

  Future<void> _openPresetSearchSheet() async {
    String query = '';
    final selected = await showModalBottomSheet<YieldFactorPreset>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final normQuery = IngredientNormalizer.removeDiacritics(query.toLowerCase().trim());
            final filtered = _presets.where((p) {
              if (normQuery.isEmpty) return true;
              final labelNorm = IngredientNormalizer.removeDiacritics(p.displayLabel.toLowerCase());
              return labelNorm.contains(normQuery);
            }).toList();

            return DraggableScrollableSheet(
              initialChildSize: 0.72,
              minChildSize: 0.45,
              maxChildSize: 0.9,
              expand: false,
              builder: (_, scrollController) {
                return Padding(
                  padding: EdgeInsets.fromLTRB(
                    16,
                    12,
                    16,
                    MediaQuery.of(ctx).viewInsets.bottom + 12,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Center(
                        child: Container(
                          width: 40,
                          height: 4,
                          decoration: BoxDecoration(
                            color: Colors.grey.shade300,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Chọn nguyên liệu & cách nấu',
                        style: GoogleFonts.inter(fontSize: 15.5, fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        autofocus: true,
                        onChanged: (val) => setSheetState(() => query = val),
                        decoration: InputDecoration(
                          hintText: 'Tìm nhanh (vd: uc ga, ca hoi, gao lut...)',
                          prefixIcon: const Icon(Icons.search_rounded, size: 20),
                          isDense: true,
                          filled: true,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Expanded(
                        child: filtered.isEmpty
                            ? const Center(
                                child: Text(
                                  'Không tìm thấy nguyên liệu phù hợp.',
                                  style: TextStyle(color: Colors.grey),
                                ),
                              )
                            : ListView.separated(
                                controller: scrollController,
                                itemCount: filtered.length,
                                separatorBuilder: (_, _) => const Divider(height: 1),
                                itemBuilder: (_, i) {
                                  final p = filtered[i];
                                  final isSelected = p.id == _selectedPreset.id;
                                  return ListTile(
                                    dense: true,
                                    title: Text(
                                      p.displayLabel,
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                                        color: isSelected ? const Color(0xFF0F766E) : null,
                                      ),
                                    ),
                                    subtitle: Text(
                                      'Hệ số x${p.rawToCookedFactor.toStringAsFixed(2)} • ${p.kcalPer100gRaw.round()} kcal/100g sống',
                                      style: const TextStyle(fontSize: 11.5),
                                    ),
                                    trailing: isSelected
                                        ? const Icon(Icons.check_circle_rounded, color: Color(0xFF0F766E), size: 20)
                                        : null,
                                    onTap: () => Navigator.pop(sheetCtx, p),
                                  );
                                },
                              ),
                      ),
                    ],
                  ),
                );
              },
            );
          },
        );
      },
    );

    if (selected != null && mounted) {
      setState(() => _selectedPreset = selected);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primaryColor = SettingsService.instance.currentColor;
    final onPrimary = SettingsService.instance.currentOnColor;
    final bgColor = isDark ? AppColorsDark.background : const Color(0xFFF8FAFC);
    final cardColor = isDark ? AppColorsDark.surface : Colors.white;
    final borderColor = isDark ? AppColorsDark.outline : const Color(0xFFE2E8F0);
    final textColor = isDark ? Colors.white : AppColors.onSurface;
    final subColor = isDark ? AppColorsDark.textMuted : AppColors.onSurfaceVariant;

    final preview = _calculateCurrentPreview();
    final previewRaw = preview['rawWeightG'] ?? 0;
    final previewCooked = preview['cookedWeightG'] ?? 0;
    final previewRawPerBox = preview['rawWeightPerServingG'] ?? 0;
    final previewCookedPerBox = preview['cookedWeightPerServingG'] ?? 0;

    final double totalBatchRaw = _batchEntries.fold(0, (s, e) => s + e.rawWeightG);
    final double totalBatchCooked = _batchEntries.fold(0, (s, e) => s + e.cookedWeightG);
    final double totalKcal = _batchEntries.fold(
      0,
      (s, e) => s + (e.rawWeightG / 100.0) * e.preset.kcalPer100gRaw,
    );
    final double totalP = _batchEntries.fold(
      0,
      (s, e) => s + (e.rawWeightG / 100.0) * e.preset.proteinPer100gRaw,
    );
    final double totalC = _batchEntries.fold(
      0,
      (s, e) => s + (e.rawWeightG / 100.0) * e.preset.carbsPer100gRaw,
    );
    final double totalF = _batchEntries.fold(
      0,
      (s, e) => s + (e.rawWeightG / 100.0) * e.preset.fatPer100gRaw,
    );

    final factorDiffPct = ((_selectedPreset.rawToCookedFactor - 1.0) * 100).round();
    final factorHint = factorDiffPct < 0
        ? 'Hệ số x${_selectedPreset.rawToCookedFactor.toStringAsFixed(2)} (hao hụt ~${factorDiffPct.abs()}% khi nấu)'
        : 'Hệ số x${_selectedPreset.rawToCookedFactor.toStringAsFixed(2)} (nở nước +$factorDiffPct% khi nấu)';

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: cardColor,
        elevation: 0,
        title: Text(
          'Nấu Meal Prep Cấp Đông',
          style: GoogleFonts.inter(fontSize: 17, fontWeight: FontWeight.w800, color: textColor),
        ),
        iconTheme: IconThemeData(color: textColor),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 1. Tên mẻ nấu & Số hộp chia nhiều ngày
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: cardColor,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: borderColor),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '1. THIẾT LẬP MẺ CẤP ĐÔNG',
                      style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w800, color: const Color(0xFF0F766E), letterSpacing: 0.6),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _batchNameCtrl,
                      decoration: InputDecoration(
                        labelText: 'Tên mẻ Meal Prep',
                        isDense: true,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Số ngày Meal Prep',
                                style: GoogleFonts.inter(fontSize: 13.5, fontWeight: FontWeight.w700, color: textColor),
                              ),
                              Text(
                                'Cập nhật tự động vào tên mẻ ($_daysCount ngày)',
                                style: TextStyle(fontSize: 11.5, color: subColor),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          decoration: BoxDecoration(
                            color: isDark ? Colors.white10 : const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            children: [
                              IconButton(
                                icon: const Icon(Icons.remove_rounded, size: 18),
                                onPressed: _daysCount > 1 ? () => _updateDaysCount(_daysCount - 1) : null,
                              ),
                              Text(
                                '$_daysCount ngày',
                                style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w800, color: textColor),
                              ),
                              IconButton(
                                icon: const Icon(Icons.add_rounded, size: 18),
                                onPressed: _daysCount < 14 ? () => _updateDaysCount(_daysCount + 1) : null,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // 2. Bảng Quy Đổi Sống <-> Chín 2 Chiều
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: cardColor,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: borderColor),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.scale_rounded, size: 18, color: Color(0xFF0F766E)),
                        const SizedBox(width: 6),
                        Text(
                          '2. QUY ĐỔI TỈ LỆ SỐNG ↔ CHÍN',
                          style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w800, color: const Color(0xFF0F766E), letterSpacing: 0.6),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: _openPresetSearchSheet,
                      child: InputDecorator(
                        decoration: InputDecoration(
                          labelText: 'Chọn nguyên liệu & cách nấu',
                          isDense: true,
                          prefixIcon: const Icon(Icons.search_rounded, size: 19, color: Color(0xFF0F766E)),
                          suffixIcon: const Icon(Icons.keyboard_arrow_down_rounded),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        child: Text(
                          _selectedPreset.displayLabel,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      factorHint,
                      style: GoogleFonts.inter(fontSize: 11.5, fontWeight: FontWeight.w600, color: const Color(0xFF0F766E)),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: ChoiceChip(
                            label: const Center(child: Text('Nhập tổng SỐNG')),
                            selected: _inputState == 'raw',
                            onSelected: (_) => setState(() {
                              _inputState = 'raw';
                              _cookedPerBoxMode = false;
                            }),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: ChoiceChip(
                            label: const Center(child: Text('Nhập lượng CHÍN')),
                            selected: _inputState == 'cooked',
                            onSelected: (_) => setState(() {
                              _inputState = 'cooked';
                              _cookedPerBoxMode = true;
                            }),
                          ),
                        ),
                      ],
                    ),
                    if (_inputState == 'cooked') ...[
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Checkbox(
                            value: _cookedPerBoxMode,
                            onChanged: (v) => setState(() => _cookedPerBoxMode = v ?? true),
                          ),
                          Expanded(
                            child: Text(
                              'Tính theo lượng chín mỗi hộp (nhân $_itemServings hộp)',
                              style: TextStyle(fontSize: 12, color: textColor),
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Số hộp chia cho món này',
                            style: GoogleFonts.inter(fontSize: 12.5, fontWeight: FontWeight.w700, color: textColor),
                          ),
                        ),
                        Container(
                          decoration: BoxDecoration(
                            color: isDark ? Colors.white10 : const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                icon: const Icon(Icons.remove_rounded, size: 17),
                                onPressed: _itemServings > 1 ? () => setState(() => _itemServings--) : null,
                              ),
                              Text(
                                '$_itemServings hộp',
                                style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w800, color: textColor),
                              ),
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                icon: const Icon(Icons.add_rounded, size: 17),
                                onPressed: _itemServings < 20 ? () => setState(() => _itemServings++) : null,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _weightCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[\d.,]'))],
                            onChanged: (_) => setState(() {}),
                            decoration: InputDecoration(
                              labelText: _inputState == 'raw'
                                  ? 'Tổng khối lượng sống (g)'
                                  : (_cookedPerBoxMode ? 'Lượng chín / 1 hộp (g)' : 'Tổng khối lượng chín (g)'),
                              suffixText: 'g',
                              isDense: true,
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: _editingIndex != null ? const Color(0xFF0284C7) : const Color(0xFF0F766E),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          onPressed: _addCurrentIngredientToBatch,
                          icon: Icon(_editingIndex != null ? Icons.check_rounded : Icons.add_rounded, size: 18),
                          label: Text(
                            _editingIndex != null ? 'Cập nhật' : 'Thêm',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        if (_editingIndex != null) ...[
                          const SizedBox(width: 6),
                          IconButton(
                            tooltip: 'Hủy chỉnh sửa',
                            onPressed: () => setState(() => _editingIndex = null),
                            icon: const Icon(Icons.close_rounded, size: 20),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 12),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0F766E).withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFF0F766E).withValues(alpha: 0.25)),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Tổng SỐNG cần cân', style: TextStyle(fontSize: 11, color: subColor)),
                                Text(
                                  '${previewRaw.round()}g (${previewRawPerBox.round()}g/hộp)',
                                  style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w800, color: textColor),
                                ),
                              ],
                            ),
                          ),
                          const Icon(Icons.arrow_forward_rounded, size: 18, color: Color(0xFF0F766E)),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text('Lượng CHÍN ước tính', style: TextStyle(fontSize: 11, color: subColor)),
                                Text(
                                  '${previewCooked.round()}g (${previewCookedPerBox.round()}g/hộp)',
                                  style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w800, color: const Color(0xFF0F766E)),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // 3. Danh sách mẻ nấu & Tổng định lượng chia hộp
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: cardColor,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: borderColor),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '3. THÀNH PHẦN MẺ MEAL PREP (${_batchEntries.length} MÓN)',
                      style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w800, color: primaryColor, letterSpacing: 0.6),
                    ),
                    const SizedBox(height: 10),
                    if (_batchEntries.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Text(
                          'Chưa có nguyên liệu nào. Chọn nguyên liệu, số hộp & bấm "+ Thêm" ở trên để ước tính đủ lượng chín.',
                          style: TextStyle(fontSize: 12.5, color: subColor),
                        ),
                      )
                    else ...[
                      ..._batchEntries.asMap().entries.map((entry) {
                        final idx = entry.key;
                        final e = entry.value;
                        final bool isEditing = _editingIndex == idx;
                        final int itemServings = (e.portions != null && e.portions! > 0) ? e.portions! : _itemServings;
                        final perBoxCooked = (e.cookedWeightG / itemServings).round();
                        final portionLabel = (e.portions != null && e.portions! > 0)
                            ? 'Chia $itemServings phần: ${perBoxCooked}g chín/phần'
                            : 'Mỗi hộp: ${perBoxCooked}g chín';
                        return InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => _selectEntryForEditing(idx),
                          child: Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                            decoration: BoxDecoration(
                              color: isEditing
                                  ? const Color(0xFF0F766E).withValues(alpha: 0.1)
                                  : (isDark ? Colors.white10 : const Color(0xFFF8FAFC)),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: isEditing ? const Color(0xFF0F766E) : borderColor,
                                width: isEditing ? 1.5 : 1,
                              ),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              e.displayTitle ?? e.preset.displayLabel,
                                              style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w700, color: textColor),
                                            ),
                                          ),
                                          if (isEditing)
                                            Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                              decoration: BoxDecoration(
                                                color: const Color(0xFF0F766E),
                                                borderRadius: BorderRadius.circular(6),
                                              ),
                                              child: const Text(
                                                'Đang sửa',
                                                style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: Colors.white),
                                              ),
                                            ),
                                        ],
                                      ),
                                      Text(
                                        '${e.rawWeightG.round()}g sống → ${e.cookedWeightG.round()}g chín  •  $portionLabel',
                                        style: TextStyle(fontSize: 11.5, color: subColor),
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.delete_outline, size: 18, color: Colors.redAccent),
                                  onPressed: () => setState(() {
                                    if (_editingIndex == idx) {
                                      _editingIndex = null;
                                    } else if (_editingIndex != null && _editingIndex! > idx) {
                                      _editingIndex = _editingIndex! - 1;
                                    }
                                    _batchEntries.removeAt(idx);
                                  }),
                                ),
                              ],
                            ),
                          ),
                        );
                      }),
                      const Divider(height: 18),
                      if (_batchEntries.any((e) => e.portions != null && e.portions! > 0)) ...[
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Tổng mẻ (${_batchEntries.length} nguyên liệu):',
                                style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w800, color: textColor),
                              ),
                            ),
                            Text(
                              '${totalBatchRaw.round()}g sống → ${totalBatchCooked.round()}g chín',
                              style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w800, color: const Color(0xFF0F766E)),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Định lượng chín từng phần đã chia riêng theo từng món ở trên (đã ẩn dầu ăn/gia vị nhỏ).',
                          style: TextStyle(fontSize: 11.5, color: subColor),
                        ),
                      ] else ...[
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Mỗi hộp ($_itemServings hộp):',
                                style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w800, color: textColor),
                              ),
                            ),
                            Text(
                              '~${(totalBatchCooked / _itemServings).round()}g chín / hộp',
                              style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w800, color: const Color(0xFF0F766E)),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Tổng cân sống: ${totalBatchRaw.round()}g  •  Ước tính mỗi hộp: ${(totalKcal / _itemServings).round()} kcal (${(totalP / _itemServings).round()}P / ${(totalC / _itemServings).round()}C / ${(totalF / _itemServings).round()}F)',
                          style: TextStyle(fontSize: 11.5, color: subColor),
                        ),
                      ],
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // 4. Nút Bắt đầu nấu mẻ & Lưu mẻ
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      onPressed: _isSaving ? null : _saveBatch,
                      icon: const Icon(Icons.save_outlined, size: 18),
                      label: Text(_isSaving ? 'Đang lưu...' : 'Lưu mẻ', style: const TextStyle(fontWeight: FontWeight.w700)),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: primaryColor,
                        foregroundColor: onPrimary,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        elevation: 0,
                      ),
                      onPressed: _startBatchCookingGuide,
                      icon: const Icon(Icons.ac_unit_rounded, size: 18),
                      label: const Text('Bắt đầu nấu & Chia hộp', style: TextStyle(fontWeight: FontWeight.w800)),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
