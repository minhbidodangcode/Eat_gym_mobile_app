import 'dart:convert';

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:google_fonts/google_fonts.dart';

import 'package:image_picker/image_picker.dart';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../theme/app_theme.dart';

import '../services/api_service.dart';

import '../services/ai/ai_service_factory.dart';
import '../services/ai/dietary_safety_service.dart';
import '../services/ai/ingredient_normalizer.dart';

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

  @override
  void initState() {
    super.initState();
    _loadFridgeItems();
    _preloadDbIngredients();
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

      // 1. Đồng bộ từ cơ sở dữ liệu thật của tài khoản (GET /api/inventory)
      try {
        final res = await ApiService.getInventory();
        if (res['items'] != null) {
          final List<dynamic> itemsList = res['items'];
          _fridgeItems = itemsList.map((e) {
            final name = e['name']?.toString() ?? '';
            final cat = e['category']?.toString();
            final comp = cat == 'freezer'
                ? FridgeClassifier.freezer
                : (cat == 'cooler' ? FridgeClassifier.cooler : FridgeClassifier.classify(name));
            var icon = e['icon']?.toString();
            if (icon == null || icon.isEmpty || icon == '🥗') {
              final detected = IngredientNormalizer.detectIcon(name);
              if (detected != '🥗') {
                icon = detected;
              } else {
                icon = icon ?? '🥗';
              }
            }
            return <String, dynamic>{
              'id': e['id']?.toString() ?? 'inv_${DateTime.now().microsecondsSinceEpoch}',
              'name': name,
              'icon': icon,
              'weight': (e['quantity'] as num?)?.toInt() ?? 1,
              'unit': e['unit']?.toString() ?? 'g',
              'compartment': comp,
              'kcalPer100g': (e['calories'] as num?)?.toInt() ?? 0,
              'protein': (e['protein'] as num?)?.toInt() ?? 0,
              'carbs': (e['carbs'] as num?)?.toInt() ?? 0,
              'fat': (e['fat'] as num?)?.toInt() ?? 0,
            };
          }).toList();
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

  void _addItemToFridge({

    required String name,

    required String icon,

    required int weight,

    String unit = 'g',

    String? explicitCompartment,

    int? kcal,

    int? protein,

    int? carbs,

    int? fat,

  }) {

    final details = IngredientNormalizer.getIngredientDetails(name);

    final comp = explicitCompartment ?? FridgeClassifier.classify(name);

    final newItem = {

      'id': 'fridge_${DateTime.now().millisecondsSinceEpoch}_${_fridgeItems.length}',

      'name': details['vi']?.toString() ?? name,

      'icon': details['icon']?.toString() ?? icon,

      'weight': weight,

      'unit': unit,

      'compartment': comp,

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

    ScaffoldMessenger.of(context).showSnackBar(

      SnackBar(

        content: Text(

          'Đã cất ${newItem['icon']?.toString().startsWith('assets/') == true ? '' : '${newItem['icon']} '}${newItem['name']} vào ${comp == FridgeClassifier.freezer ? "❄️ NGĂN ĐÔNG" : "🍃 NGĂN MÁT"}!',

        ),

        backgroundColor: comp == FridgeClassifier.freezer ? Colors.lightBlue : AppColors.primary,

        behavior: SnackBarBehavior.floating,

        duration: const Duration(seconds: 2),

      ),

    );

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
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                color: AppColors.surface,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: AppColors.outlineVariant.withValues(alpha: 0.6)),
                              ),
                              child: const Icon(Icons.remove, size: 20, color: AppColors.onSurface),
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
                                border: InputBorder.none,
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
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                color: AppColors.primary.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: const Icon(Icons.add, size: 20, color: AppColors.primary),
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
                            backgroundColor: AppColors.primary,
                            foregroundColor: AppColors.onPrimary,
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

      backgroundColor: AppColors.surface,

      shape: const RoundedRectangleBorder(

        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),

      ),

      builder: (sheetCtx) {

        return SafeArea(

          child: Padding(

            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),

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

                  subtitle: 'Chụp ảnh món ăn / nguyên liệu, Gemini 3.8 Flash phân tích',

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

                  subtitle: 'Chọn hình ảnh có sẵn trong máy để nhận diện',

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

          );

        }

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

                  'Gemini 3.8 Flash đang quét nguyên liệu...',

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

      final aiService = AIServiceFactory.createFoodRecognitionService();

      final detections = await aiService.recognizeIngredients(File(file.path), confidence: 0.25);

      if (mounted) Navigator.pop(context); // Close loading

      if (detections.isEmpty) {

        if (mounted) {

          ScaffoldMessenger.of(context).showSnackBar(

            const SnackBar(

              content: Text('Không nhận diện được nguyên liệu thực phẩm trong ảnh. Hãy thử chụp góc sáng hơn!'),

              backgroundColor: AppColors.warning,

            ),

          );

        }

        return;

      }

      int addedCount = 0;

      for (final d in detections) {

        if (d.confidence >= 0.25) {

          _addItemToFridge(

            name: d.foodName,

            icon: '🥗',

            weight: 150,

          );

          addedCount++;

        }

      }

      if (mounted && addedCount > 0) {

        ScaffoldMessenger.of(context).showSnackBar(

          SnackBar(

            content: Text('✨ Gemini AI đã nhận diện và cất $addedCount nguyên liệu vào tủ lạnh thành công!'),

            backgroundColor: AppColors.primary,

          ),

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
                              ? const Color(0xFFF59E0B)
                              : AppColors.outlineVariant.withValues(alpha: 0.5),
                          width: isSavedInKitchen ? 2.0 : 1.0,
                        ),
                        boxShadow: isSavedInKitchen
                            ? [
                                BoxShadow(
                                  color: const Color(0xFFF59E0B).withValues(alpha: 0.25),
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
                                color: const Color(0xFFF59E0B),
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
                          backgroundColor: AppColors.primary,
                          foregroundColor: AppColors.onPrimary,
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
      backgroundColor: isDark ? const Color(0xFF0B0E0D) : AppColors.background, // Nền động theo Figma
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'TỦ LẠNH GYMER (${_fridgeItems.length} MÓN)',
                    style: GoogleFonts.inter(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.6,
                      color: isDark ? const Color(0xFF94A3B8) : AppColors.textMuted,
                    ),
                  ),
                  if (_fridgeItems.isNotEmpty)
                    InkWell(
                      onTap: _clearAllFridgeItems,
                      borderRadius: BorderRadius.circular(8),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.delete_outline, size: 14, color: AppColors.fire),
                            const SizedBox(width: 4),
                            Text(
                              'Dọn sạch tủ',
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

  /// Hai cánh tủ lạnh đang mở rộng bên trái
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
                color: const Color(0xFF4A82AB),
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(20),
                  bottomLeft: Radius.circular(8),
                ),
                border: Border.all(color: const Color(0xFF1D3E56), width: 2.4),
              ),
              child: Stack(
                children: [
                  Positioned(
                    left: 9,
                    right: 4,
                    top: 10,
                    bottom: 10,
                    child: Container(
                      decoration: BoxDecoration(
                        color: const Color(0xFFE0F2FE),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: const Color(0xFF90CDF4), width: 1.4),
                      ),
                      child: Center(
                        child: Container(
                          height: 12,
                          margin: const EdgeInsets.symmetric(horizontal: 2),
                          decoration: BoxDecoration(
                            color: const Color(0xFFBAE6FD),
                            borderRadius: BorderRadius.circular(3),
                            border: Border.all(color: const Color(0xFF38BDF8), width: 1),
                          ),
                        ),
                      ),
                    ),
                  ),
                  // Tay nắm dọc cánh cửa
                  Positioned(
                    left: 2,
                    top: 24,
                    bottom: 24,
                    width: 5,
                    child: Container(
                      decoration: BoxDecoration(
                        color: const Color(0xFFCBD5E1),
                        borderRadius: BorderRadius.circular(3),
                        border: Border.all(color: const Color(0xFF1D3E56), width: 1),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Khoảng hở giữa 2 cánh cửa (khớp với thanh ngăn cách của tủ)
          const SizedBox(height: 10),

          // Cánh dưới (Cửa ngăn mát có nhiều khay cửa)
          Expanded(
            flex: 62,
            child: Container(
              decoration: BoxDecoration(
                color: const Color(0xFF4A82AB),
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(8),
                  bottomLeft: Radius.circular(16),
                ),
                border: Border.all(color: const Color(0xFF1D3E56), width: 2.4),
              ),
              child: Stack(
                children: [
                  Positioned(
                    left: 9,
                    right: 4,
                    top: 12,
                    bottom: 12,
                    child: Container(
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFF9EE),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: const Color(0xFFFFE0B2), width: 1.4),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          Container(
                            height: 11,
                            margin: const EdgeInsets.symmetric(horizontal: 2),
                            decoration: BoxDecoration(
                              color: const Color(0xFFBAE6FD),
                              borderRadius: BorderRadius.circular(3),
                              border: Border.all(color: const Color(0xFF38BDF8), width: 1),
                            ),
                          ),
                          Container(
                            height: 11,
                            margin: const EdgeInsets.symmetric(horizontal: 2),
                            decoration: BoxDecoration(
                              color: const Color(0xFFBAE6FD),
                              borderRadius: BorderRadius.circular(3),
                              border: Border.all(color: const Color(0xFF38BDF8), width: 1),
                            ),
                          ),
                          Container(
                            height: 11,
                            margin: const EdgeInsets.symmetric(horizontal: 2),
                            decoration: BoxDecoration(
                              color: const Color(0xFFBAE6FD),
                              borderRadius: BorderRadius.circular(3),
                              border: Border.all(color: const Color(0xFF38BDF8), width: 1),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  // Tay nắm dọc cánh cửa
                  Positioned(
                    left: 2,
                    top: 36,
                    bottom: 36,
                    width: 5,
                    child: Container(
                      decoration: BoxDecoration(
                        color: const Color(0xFFCBD5E1),
                        borderRadius: BorderRadius.circular(3),
                        border: Border.all(color: const Color(0xFF1D3E56), width: 1),
                      ),
                    ),
                  ),
                ],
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
              color: const Color(0xFF4A82AB), // Màu xanh retro của vỏ ngoài tủ
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(24),
                topRight: Radius.circular(24),
                bottomLeft: Radius.circular(16),
                bottomRight: Radius.circular(16),
              ),
              border: Border.all(color: const Color(0xFF1D3E56), width: 2.6),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.12),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Column(
              children: [
                // 1. KHOANG NGĂN ĐÔNG (Màu xanh đá tuyết, hỗ trợ kéo thả vào ngăn đông)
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
                        margin: const EdgeInsets.fromLTRB(5, 5, 5, 0),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Color(0xFFE0F2FE),
                              Color(0xFFCFE8FC),
                              Color(0xFFBAE6FD),
                            ],
                          ),
                          borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
                          border: Border.all(
                            color: isHovering ? const Color(0xFF0284C7) : const Color(0xFF1D3E56),
                            width: isHovering ? 2.6 : 1.8,
                          ),
                        ),
                        child: Stack(
                      children: [
                        // Hoa tuyết trang trí ở các góc
                        const Positioned(
                          left: 4,
                          top: 14,
                          child: Text('❄️', style: TextStyle(fontSize: 10, color: Color(0xFF7DD3FC))),
                        ),
                        const Positioned(
                          right: 4,
                          top: 14,
                          child: Text('❄️', style: TextStyle(fontSize: 10, color: Color(0xFF7DD3FC))),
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
                  );
                    },
                  ),
                ),

                // 2. THANH NGĂN CÁCH GIỮA HAI NGĂN
                Container(
                  height: 10,
                  color: const Color(0xFF3B729E),
                  foregroundDecoration: BoxDecoration(
                    border: Border.symmetric(
                      horizontal: BorderSide(color: const Color(0xFF1D3E56), width: 1.4),
                    ),
                  ),
                ),

                // 3. KHOANG NGĂN MÁT (Màu kem ấm áp, hỗ trợ kéo thả vào ngăn mát)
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
                        margin: const EdgeInsets.fromLTRB(5, 0, 5, 5),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFF9EE), // Màu kem sữa thơm ngon
                          borderRadius: const BorderRadius.vertical(bottom: Radius.circular(12)),
                          border: Border.all(
                            color: isHovering ? const Color(0xFFF59E0B) : const Color(0xFF1D3E56),
                            width: isHovering ? 2.6 : 1.8,
                          ),
                        ),
                        child: Padding(
                      padding: const EdgeInsets.fromLTRB(4, 6, 4, 4),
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
                                      'Tủ lạnh đang trống',
                                      style: GoogleFonts.inter(
                                        fontSize: 14,
                                        fontWeight: FontWeight.bold,
                                        color: const Color(0xFF78350F),
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      'Tài khoản mới bắt đầu với tủ lạnh trống.\nBấm nút + màu cam hoặc dùng 🎤 giọng nói\nđể cất nguyên liệu vào tủ!',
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
                color: Color(0xFF1D3E56),
                borderRadius: BorderRadius.vertical(bottom: Radius.circular(3)),
              ),
            ),
            Container(
              margin: const EdgeInsets.only(right: 20),
              width: 24,
              height: 5,
              decoration: const BoxDecoration(
                color: Color(0xFF1D3E56),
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
    final qty = (item['quantity'] as num?)?.toInt() ?? 1;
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
                  border: Border.all(color: const Color(0xFF94A3B8), width: 0.8),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.08),
                      blurRadius: 2,
                    ),
                  ],
                ),
                child: Text(
                  'x$qty',
                  style: const TextStyle(
                    fontSize: 8,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF334155),
                  ),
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
            color: isSelected ? const Color(0xFF15803D) : const Color(0xFF1E293B),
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

  /// Thanh điều khiển dưới đáy (Nút Tạo công thức & Nút tròn cam thêm nguyên liệu như ảnh)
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
      child: Row(
        children: [
          // Nút Tạo công thức
          Expanded(
            child: SizedBox(
              height: 48,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: AppColors.onPrimary,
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
                    color: AppColors.onPrimary,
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
                backgroundColor: _selectedItems.isNotEmpty ? AppColors.primary : Colors.grey[400],
                foregroundColor: Colors.white,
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
