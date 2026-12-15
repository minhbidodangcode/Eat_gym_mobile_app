import 'package:shared_preferences/shared_preferences.dart';
import '../api_service.dart';

class SafetyCheckResult {
  final bool isSafe;
  final List<String> allergyWarnings;
  final List<String> medicalWarnings;

  const SafetyCheckResult({
    required this.isSafe,
    required this.allergyWarnings,
    required this.medicalWarnings,
  });

  List<String> get allWarnings => [...allergyWarnings, ...medicalWarnings];
}

class DietarySafetyService {
  /// Tải danh sách dị ứng & bệnh lý đang kích hoạt của người dùng hiện tại
  static Future<Map<String, List<String>>> loadUserSafetyProfile() async {
    final prefs = await SharedPreferences.getInstance();
    final profile = await ApiService.getLocalProfile();

    final rawAllergies = prefs.getStringList('food_allergies') ??
        prefs.getStringList('user_allergies') ??
        (profile?['allergies'] != null ? List<String>.from(profile!['allergies']) : <String>[]);

    final rawMedical = prefs.getStringList('medical_history') ??
        (profile?['medicalHistory'] != null ? List<String>.from(profile!['medicalHistory']) : <String>[]);

    final activeAllergies = rawAllergies
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty && !e.toLowerCase().contains('không có'))
        .toList();

    final activeMedical = rawMedical
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty && !e.toLowerCase().contains('không có'))
        .toList();

    return {
      'allergies': activeAllergies,
      'medical': activeMedical,
    };
  }

  /// Kiểm tra một món ăn / danh sách nguyên liệu có an toàn với dị ứng & bệnh lý hay không
  static SafetyCheckResult checkTextSafety({
    required String title,
    List<dynamic>? ingredients,
    String? description,
    required List<String> activeAllergies,
    required List<String> activeMedical,
  }) {
    final List<String> ingNames = [];
    if (ingredients != null) {
      for (final item in ingredients) {
        if (item is Map) {
          final n = (item['name'] ?? item['ingredient_name'] ?? '').toString().trim();
          if (n.isNotEmpty) ingNames.add(n.toLowerCase());
        } else if (item != null) {
          final n = item.toString().trim();
          if (n.isNotEmpty) ingNames.add(n.toLowerCase());
        }
      }
    }

    final allText = '${title.toLowerCase()} ${ingNames.join(' ')} ${(description ?? '').toLowerCase()}';
    final List<String> allergyWarnings = [];
    final List<String> medicalWarnings = [];

    // 1. KIỂM TRA DỊ ỨNG (6 nhóm chuẩn + bất kỳ nguyên liệu tự thêm nào)
    for (final alg in activeAllergies) {
      final a = alg.toLowerCase().trim();
      if (a.isEmpty || a.contains('không có')) continue;

      bool matched = false;
      if (a.contains('hải sản') || a.contains('tôm') || a.contains('cua') || a.contains('mực')) {
        matched = _containsAny(allText, [
          'hải sản', 'tôm', 'cua', 'mực', 'cá hồi', 'cá ngừ', 'cá thu',
          'bạch tuộc', 'sò', 'nghêu', 'hàu', 'ghẹ', 'cá biển',
        ]);
      } else if (a.contains('đậu phộng') || a.contains('lạc')) {
        matched = _containsAny(allText, ['đậu phộng', 'bơ đậu phộng', 'đậu lạc', 'hạt lạc']) ||
            RegExp(r'(^|\s)lạc(\s|$|,|\.)').hasMatch(allText);
      } else if (a.contains('sữa') || a.contains('lactose')) {
        matched = _containsAny(allText, [
          'sữa bò', 'sữa tươi', 'phô mai', 'bơ lạt', 'whey', 'kem tươi',
        ]) || (allText.contains('sữa chua') && !allText.contains('không đường'));
      } else if (a.contains('trứng')) {
        matched = _containsAny(allText, ['trứng gà', 'trứng vịt', 'trứng cút', 'lòng đỏ', 'lòng trắng', 'trứng']);
      } else if (a.contains('gluten') || a.contains('bột mì')) {
        matched = _containsAny(allText, ['bánh mì', 'bột mì', 'mì ý', 'nui', 'gluten', 'mì sợi', 'bột chiên']);
      } else if (a.contains('đậu nành')) {
        matched = _containsAny(allText, ['đậu nành', 'đậu phụ', 'đậu hũ', 'nước tương', 'xì dầu', 'sữa đậu']);
      } else {
        // Fallback cho mọi nguyên liệu dị ứng tự nhập thêm (VD: "Mè", "Hạt điều", "Nấm", "Thịt bò"...)
        final cleanCustom = a.replaceAll(RegExp(r'\(.*?\)'), '').trim();
        final parts = cleanCustom.split(RegExp(r'[,/]')).map((e) => e.trim()).where((e) => e.length >= 2);
        matched = parts.any((p) => allText.contains(p));
      }

      if (matched) {
        allergyWarnings.add('Chứa thành phần dị ứng: $alg');
      }
    }

    // 2. KIỂM TRA BỆNH LÝ
    for (final med in activeMedical) {
      final m = med.toLowerCase().trim();
      if (m.isEmpty || m.contains('không có')) continue;

      if (m.contains('gout') || m.contains('purin')) {
        if (_containsAny(allText, [
          'thịt bò', 'thịt thăn bò', 'bò nạc', 'thịt vịt', 'nội tạng', 'gan',
          'tôm', 'cua', 'mực', 'cá hồi', 'cá ngừ', 'hải sản', 'sò', 'nghêu',
        ])) {
          medicalWarnings.add('Không phù hợp với bệnh Gout (giàu purin)');
        }
      } else if (m.contains('tiểu đường') || m.contains('đường')) {
        if (_containsAny(allText, ['bánh mì trắng', 'đường cát', 'nước ngọt', 'siro', 'mật ong', 'bánh ngọt', 'trà sữa'])) {
          medicalWarnings.add('Cần hạn chế với Tiểu đường (chỉ số đường huyết cao)');
        }
      } else if (m.contains('dạ dày') || m.contains('trào ngược')) {
        if (_containsAny(allText, ['tiêu đen', 'sốt tiêu', 'ớt', 'chua cay', 'sa tế', 'chanh', 'giấm', 'chiên ngập dầu'])) {
          medicalWarnings.add('Dễ kích ứng Đau dạ dày / Trào ngược');
        }
      } else if (m.contains('huyết áp')) {
        if (_containsAny(allText, [
          'nước mắm', 'xì dầu', 'nước tương', 'dưa muối', 'cá khô', 'xúc xích',
          'lạp xưởng', 'thịt nguội', 'đồ hộp', 'muối', 'mắm ruốc', 'mắm tôm',
        ])) {
          medicalWarnings.add('Cần hạn chế natri / đồ mặn với Huyết áp cao');
        }
      } else if (m.contains('mỡ máu') || m.contains('tim mạch')) {
        if (_containsAny(allText, ['thịt mỡ', 'bơ lạt', 'da gà', 'thịt ba chỉ', 'xúc xích', 'lạp xưởng', 'nội tạng', 'chiên ngập dầu'])) {
          medicalWarnings.add('Hạn chế với Mỡ máu / Tim mạch');
        }
      } else if (m.contains('thận')) {
        if (_containsAny(allText, ['nước mắm', 'xì dầu', 'nước tương', 'dưa muối', 'xúc xích', 'lạp xưởng', 'cá khô', 'nội tạng'])) {
          medicalWarnings.add('Cần kiểm soát muối & đạm cho Bệnh lý thận');
        }
      }
    }

    return SafetyCheckResult(
      isSafe: allergyWarnings.isEmpty && medicalWarnings.isEmpty,
      allergyWarnings: allergyWarnings,
      medicalWarnings: medicalWarnings,
    );
  }

  static bool _containsAny(String text, List<String> keywords) {
    for (final kw in keywords) {
      if (text.contains(kw)) return true;
    }
    return false;
  }
}
