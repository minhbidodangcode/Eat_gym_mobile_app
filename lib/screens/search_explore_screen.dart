import 'dart:async';
import 'dart:math';
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../services/ai/dietary_safety_service.dart';
import '../services/api_service.dart';
import '../services/settings_service.dart';
import '../theme/app_theme.dart';
import '../widgets/app_motion.dart';
import 'cooking_timer_screen.dart';
import 'profile_screen.dart';
import '../services/recipe_bookmark_service.dart';
import '../widgets/add_to_meal_plan_sheet.dart';
import 'recipe_search_screen.dart';
import 'scan_screen.dart';
import 'smart_fridge_screen.dart';

enum SearchSortMode {
  relevance, // Mặc định: Phù hợp nhất theo phân cụm K-Means
  latest,    // Thời gian đăng mới nhất
  hot,       // Độ hot (Lượt thích & tương tác nhiều nhất)
}

enum IntentCategory {
  all,
  dish,
  ingredient,
  foodblog,
}

/// Thuật toán K-Means Clustering (K=3) phân loại ý định người dùng
class KMeansIntentClassifier {
  static const List<String> dishKeywords = [
    'món', 'nấu', 'xào', 'kho', 'luộc', 'canh', 'hấp', 'nướng', 'chiên', 'rán',
    'bánh', 'salad', 'pancake', 'súp', 'cháo', 'cơm', 'phở', 'bún', 'miến',
    'bữa', 'ăn sáng', 'ăn trưa', 'ăn tối', 'công thức', 'thực đơn', 'recipe', 'cook'
  ];

  static const List<String> ingredientKeywords = [
    'ức gà', 'thịt gà', 'thịt bò', 'thịt heo', 'cá hồi', 'cá thu', 'tôm', 'trứng',
    'yến mạch', 'gạo lứt', 'khoai lang', 'bơ', 'dầu ô liu', 'hạt chia', 'hạnh nhân',
    'sữa chua', 'whey', 'protein bột', 'rau bina', 'bông cải', 'măng tây', 'chuối',
    'táo', 'nguyên liệu', 'thực phẩm', 'gram', 'kg', 'calo'
  ];

  static const List<String> blogKeywords = [
    'kinh nghiệm', 'chia sẻ', 'review', 'tip', 'mẹo', 'tập luyện', 'giảm cân',
    'tăng cơ', 'giảm mỡ', 'siết cơ', 'cutting', 'bulking', 'eatclean', 'healthy',
    'bài viết', 'foodblog', 'gymer', 'hlv', 'thói quen', 'hướng dẫn', 'kỷ luật'
  ];

  static const List<String> macroKeywords = [
    'protein', 'đạm', 'carb', 'fat', 'chất béo', 'tinh bột', 'calo', 'kcal', 'macro'
  ];

  // Trọng tâm cụm (Cluster Centroids) chuẩn hóa trong không gian 4 chiều [dish, ingredient, blog, macro]
  // K = 3 cụm: 0: Món ăn, 1: Nguyên liệu, 2: FoodBlog
  static const List<List<double>> centroids = [
    [0.82, 0.25, 0.15, 0.55], // Cụm 0: Món ăn
    [0.18, 0.88, 0.10, 0.40], // Cụm 1: Nguyên liệu
    [0.20, 0.15, 0.88, 0.45], // Cụm 2: FoodBlog
  ];

  /// Trích xuất vector đặc trưng 4 chiều từ truy vấn tìm kiếm
  static List<double> extractFeatureVector(String query) {
    final lower = query.toLowerCase().trim();
    if (lower.isEmpty) return [0.0, 0.0, 0.0, 0.0];

    double dishScore = _calcMatchDensity(lower, dishKeywords);
    double ingrScore = _calcMatchDensity(lower, ingredientKeywords);
    double blogScore = _calcMatchDensity(lower, blogKeywords);
    double macroScore = _calcMatchDensity(lower, macroKeywords);

    // Chuẩn hóa vector
    double maxVal = [dishScore, ingrScore, blogScore, macroScore].reduce(max);
    if (maxVal > 0) {
      dishScore /= maxVal;
      ingrScore /= maxVal;
      blogScore /= maxVal;
      macroScore /= maxVal;
    }

    return [dishScore, ingrScore, blogScore, macroScore];
  }

  static double _calcMatchDensity(String text, List<String> keywords) {
    double score = 0.0;
    for (final kw in keywords) {
      if (text.contains(kw)) {
        score += 1.0;
      }
    }
    return score;
  }

  /// Tính khoảng cách Euclid giữa 2 vector
  static double _euclideanDistance(List<double> v1, List<double> v2) {
    double sum = 0.0;
    for (int i = 0; i < v1.length; i++) {
      final diff = v1[i] - v2[i];
      sum += diff * diff;
    }
    return sqrt(sum);
  }

  /// Phân loại ý định bằng K-Means (gán điểm vào tâm cụm gần nhất)
  static Map<String, dynamic> classifyIntent(String query) {
    if (query.trim().isEmpty) {
      return {
        'category': IntentCategory.all,
        'label': 'Tổng hợp',
        'confidence': 1.0,
        'clusterIndex': -1,
      };
    }

    final vector = extractFeatureVector(query);
    double minDistance = double.infinity;
    double secondMinDistance = double.infinity;
    int bestCluster = 0;

    for (int k = 0; k < centroids.length; k++) {
      final dist = _euclideanDistance(vector, centroids[k]);
      if (dist < minDistance) {
        secondMinDistance = minDistance;
        minDistance = dist;
        bestCluster = k;
      } else if (dist < secondMinDistance) {
        secondMinDistance = dist;
      }
    }

    // Nếu khoảng cách chênh lệch không nhiều hoặc vector quá thấp
    final totalVectorEnergy = vector.reduce((a, b) => a + b);
    if (totalVectorEnergy == 0) {
      return {
        'category': IntentCategory.all,
        'label': 'Tổng hợp',
        'confidence': 0.70,
        'clusterIndex': -1,
      };
    }

    final confidence = (1.0 - (minDistance / (minDistance + secondMinDistance + 0.001))).clamp(0.65, 0.98);

    switch (bestCluster) {
      case 0:
        return {
          'category': IntentCategory.dish,
          'label': 'Món ăn & Công thức',
          'confidence': confidence,
          'clusterIndex': 0,
        };
      case 1:
        return {
          'category': IntentCategory.ingredient,
          'label': 'Nguyên liệu thể hình',
          'confidence': confidence,
          'clusterIndex': 1,
        };
      case 2:
      default:
        return {
          'category': IntentCategory.foodblog,
          'label': 'FoodBlog & Kinh nghiệm Gymer',
          'confidence': confidence,
          'clusterIndex': 2,
        };
    }
  }
}

class SearchExploreScreen extends StatefulWidget {
  const SearchExploreScreen({super.key});

  @override
  State<SearchExploreScreen> createState() => _SearchExploreScreenState();
}

class _SearchExploreScreenState extends State<SearchExploreScreen> {
  final TextEditingController _searchController = TextEditingController();
  Timer? _searchDebounce;
  String _cachedFilterKey = '';
  List<Map<String, dynamic>> _cachedFilteredList = [];
  SearchSortMode _sortMode = SearchSortMode.relevance;
  String _selectedMacroFilter = 'Tất cả';
  String _selectedSuggestion = '';
  int _searchTabIndex = 0; // 0: Tìm kiếm công thức (mặc định), 1: Tìm kiếm Blog / Tài khoản
  bool _isSuggesting = false; // Hiển thị danh sách đề xuất nhanh ngay dưới thanh tìm kiếm khi chạm vào
  bool _isLoadingRecipes = false;
  List<Map<String, dynamic>> _results = [];
  List<Map<String, dynamic>> _blogAccounts = [];
  List<Map<String, dynamic>> _recentBlogs = [];
  List<Map<String, dynamic>> _recentRecipes = [];
  List<String> _activeAllergies = [];
  List<String> _activeMedical = [];

  final List<String> _macroFilters = [
    'Tất cả',
    'High Protein (>30g)',
    'Low Carb (<20g)',
    'Calo < 500 kcal',
    'Dưới 20 phút',
  ];

  final List<String> _gymSuggestions = [
    'Ức gà',
    'Bò xào',
    'Yến mạch',
    'Salad',
    'Sinh tố whey',
    'Cá hồi',
  ];

  // Danh sách mẫu chuẩn EatGym với timestamp & lượt thích để hỗ trợ sắp xếp K-Means / Thời gian / Độ hot
  final List<Map<String, dynamic>> _mockResults = [
    {
      'id': 'mock_1',
      'title': 'Bò xào măng tây tiêu đen',
      'category': 'Món ăn',
      'calories': 420,
      'protein': 45.0,
      'carbs': 12.0,
      'fat': 10.0,
      'time': '15 phút',
      'badge': 'HIGH PROTEIN',
      'badgeColor': AppColors.success,
      'image': 'https://images.unsplash.com/photo-1544025162-d76694265947?w=800',
      'author': 'HLV Tuấn Anh',
      'description': 'Món ăn giàu đạm hỗ trợ phục hồi và phát triển cơ bắp tối đa sau buổi tập chân nặng.',
      'createdAt': DateTime.now().subtract(const Duration(hours: 3)),
      'likes': 158,
    },
    {
      'id': 'mock_salmon_1',
      'title': 'Phi lê cá hồi áp chảo sốt chanh leo măng tây',
      'category': 'Món ăn',
      'calories': 450,
      'protein': 40.0,
      'carbs': 12.0,
      'fat': 22.0,
      'time': '15 phút',
      'badge': 'HIGH PROTEIN',
      'badgeColor': AppColors.success,
      'image': 'https://images.unsplash.com/photo-1467003909585-2f8a72700288?w=800',
      'author': 'Chef Gymer Huy',
      'description': 'Cá hồi giàu Omega-3 và đạm tinh khiết, áp chảo sốt chanh leo chua ngọt thơm mềm.',
      'createdAt': DateTime.now().subtract(const Duration(hours: 1)),
      'likes': 380,
    },
    {
      'id': 'mock_salmon_2',
      'title': 'Cá hồi nướng bơ tỏi ăn kèm cơm gạo lứt',
      'category': 'FoodBlogs',
      'calories': 480,
      'protein': 42.0,
      'carbs': 38.0,
      'fat': 18.0,
      'time': '20 phút',
      'badge': 'TĂNG CƠ',
      'badgeColor': const Color(0xFFF97316),
      'image': 'https://images.unsplash.com/photo-1467003909585-2f8a72700288?w=800',
      'author': 'Mai Linh EatClean',
      'description': 'Món cá hồi nướng giấy bạc mọng nước béo ngậy, bổ sung năng lượng sạch cho cơ bắp.',
      'createdAt': DateTime.now().subtract(const Duration(hours: 6)),
      'likes': 295,
    },
    {
      'id': 'mock_smoothie_1',
      'title': 'Sinh tố whey protein chuối yến mạch phục hồi',
      'category': 'Món ăn',
      'calories': 320,
      'protein': 34.0,
      'carbs': 35.0,
      'fat': 4.0,
      'time': '5 phút',
      'badge': 'HIGH PROTEIN',
      'badgeColor': AppColors.success,
      'image': 'https://images.unsplash.com/photo-1553530666-ba11a7da3888?w=800',
      'author': 'HLV Tuấn Anh',
      'description': 'Smoothie phục hồi sau buổi tập, kết hợp 1 muỗng whey isolate, chuối chín và yến mạch xay mịn.',
      'createdAt': DateTime.now().subtract(const Duration(hours: 2)),
      'likes': 410,
    },
    {
      'id': 'mock_smoothie_2',
      'title': 'Sinh tố việt quất dâu tây whey protein isolate',
      'category': 'FoodBlogs',
      'calories': 280,
      'protein': 30.0,
      'carbs': 28.0,
      'fat': 3.5,
      'time': '5 phút',
      'badge': 'GIẢM MỠ',
      'badgeColor': const Color(0xFF8B5CF6),
      'image': 'https://images.unsplash.com/photo-1553530666-ba11a7da3888?w=800',
      'author': 'Minh Bi FoodBlog',
      'description': 'Sinh tố mát lạnh giàu chất chống oxy hóa, hỗ trợ siết cơ giảm mỡ cực đỉnh.',
      'createdAt': DateTime.now().subtract(const Duration(hours: 8)),
      'likes': 365,
    },
    {
      'id': 'mock_salad_1',
      'title': 'Salad cá ngừ trứng luộc sốt giấm táo ô liu',
      'category': 'Món ăn',
      'calories': 310,
      'protein': 38.0,
      'carbs': 10.0,
      'fat': 8.0,
      'time': '10 phút',
      'badge': 'GIẢM MỠ',
      'badgeColor': const Color(0xFF8B5CF6),
      'image': 'https://images.unsplash.com/photo-1512621776951-a57141f2eefd?w=800',
      'author': 'Chef Minh',
      'description': 'Salad thanh mát với cá ngừ ngâm dầu ô liu và trứng gà luộc lòng đào thơm bùi.',
      'createdAt': DateTime.now().subtract(const Duration(hours: 10)),
      'likes': 280,
    },
    {
      'id': 'mock_salad_2',
      'title': 'Salad thăn bò áp chảo rau mầm ngũ sắc',
      'category': 'FoodBlogs',
      'calories': 340,
      'protein': 36.0,
      'carbs': 14.0,
      'fat': 10.0,
      'time': '12 phút',
      'badge': 'HIGH PROTEIN',
      'badgeColor': AppColors.success,
      'image': 'https://images.unsplash.com/photo-1540420773420-3366772f4999?w=800',
      'author': 'Coach Nam',
      'description': 'Thịt bò thăn thái lát áp chảo vừa chín tới mềm ngọt cùng rau mầm và sốt dầu giấm.',
      'createdAt': DateTime.now().subtract(const Duration(days: 1)),
      'likes': 320,
    },
    {
      'id': 'mock_2',
      'title': 'Yến mạch ngâm qua đêm chuối quế',
      'category': 'FoodBlogs',
      'calories': 380,
      'protein': 22.0,
      'carbs': 55.0,
      'fat': 6.0,
      'time': '5 phút',
      'badge': 'CLEAN CARB',
      'badgeColor': AppColors.macroCarbs,
      'image': 'https://images.unsplash.com/photo-1517673132405-a56a62b18caf?w=800',
      'author': 'Mai Linh EatClean',
      'description': 'Bữa sáng nhanh gọn nạp carb phức hợp hấp thu chậm, giữ năng lượng ổn định cả ngày.',
      'createdAt': DateTime.now().subtract(const Duration(hours: 12)),
      'likes': 284,
    },
    {
      'id': 'mock_3',
      'title': 'Pancake chuối yến mạch protein',
      'category': 'Món ăn',
      'calories': 410,
      'protein': 32.0,
      'carbs': 48.0,
      'fat': 8.0,
      'time': '20 phút',
      'badge': 'TĂNG CƠ',
      'badgeColor': const Color(0xFFF97316),
      'image': 'https://images.unsplash.com/photo-1565299585323-38d6b0865b47?w=800',
      'author': 'Gymmer Pro',
      'description': 'Bánh pancake thơm xốp không đường bột tinh luyện, bổ sung 1 scoop whey protein isolate.',
      'createdAt': DateTime.now().subtract(const Duration(days: 1)),
      'likes': 92,
    },
    {
      'id': 'mock_4',
      'title': 'Salad ức gà áp chảo sốt mè rang',
      'category': 'Món ăn',
      'calories': 350,
      'protein': 40.0,
      'carbs': 15.0,
      'fat': 9.0,
      'time': '15 phút',
      'badge': 'GIẢM MỠ',
      'badgeColor': const Color(0xFF8B5CF6),
      'image': 'https://images.unsplash.com/photo-1540420773420-3366772f4999?w=800',
      'author': 'Chef Minh',
      'description': 'Salad thanh đạm xé nhỏ ức gà áp chảo vừa chín tới mềm mọng, giữ nguyên hàm lượng protein.',
      'createdAt': DateTime.now().subtract(const Duration(days: 2)),
      'likes': 340,
    },
    {
      'id': 'mock_5',
      'title': 'Cơm gạo lứt thịt bò áp chảo măng tây',
      'category': 'Món ăn',
      'calories': 450,
      'protein': 42.0,
      'carbs': 36.0,
      'fat': 8.5,
      'time': '20 phút',
      'badge': 'TĂNG CƠ',
      'badgeColor': const Color(0xFFF97316),
      'image': 'https://images.unsplash.com/photo-1546069901-ba9599a7e63c?w=800',
      'author': 'Chef Gymer Huy',
      'description': 'Cơm gạo lứt thơm dẻo kết hợp bò áp chảo và măng tây giàu chất xơ và đạm chất lượng cao.',
      'createdAt': DateTime.now().subtract(const Duration(hours: 4)),
      'likes': 415,
    },
    {
      'id': 'mock_6',
      'title': 'Ức gà cuộn măng tây sốt tiêu đen',
      'category': 'FoodBlogs',
      'calories': 360,
      'protein': 48.0,
      'carbs': 8.0,
      'fat': 6.0,
      'time': '18 phút',
      'badge': 'FOODBLOG',
      'badgeColor': AppColors.success,
      'image': 'https://images.unsplash.com/photo-1604908176997-125f25cc6f3d?w=800',
      'author': 'Minh Bi FoodBlog',
      'description': 'Món ức gà cuộn giòn ngọt mọng nước, chuẩn thực đơn siết cơ giảm mỡ ít carb.',
      'createdAt': DateTime.now().subtract(const Duration(hours: 5)),
      'likes': 520,
    },
  ];

  @override
  void initState() {
    super.initState();
    _results = List.from(_mockResults);
    _loadApiRecipes();
  }

  Future<void> _loadApiRecipes() async {
    if (mounted) setState(() => _isLoadingRecipes = true);
    try {
      final safety = await DietarySafetyService.loadUserSafetyProfile();
      _activeAllergies = safety['allergies'] ?? [];
      _activeMedical = safety['medical'] ?? [];

      final recipes = await ApiService.getRecipes(limit: 3000);
      final dbCommunityPosts = await ApiService.getCommunityPosts();
      final dbUsers = await ApiService.searchUsers('');

      final List<Map<String, dynamic>> extraSharedPosts = [];
      for (final p in dbCommunityPosts) {
        final ingRaw = (p['ingredients'] as List? ?? []);
        final ingText = ingRaw.map((e) => e is Map ? (e['name'] ?? '').toString() : e.toString()).join(' ');
        extraSharedPosts.add({
          'id': p['id']?.toString() ?? 'blog_${DateTime.now().millisecondsSinceEpoch}',
          'title': p['title'] ?? '',
          'category': 'FoodBlogs',
          'calories': (p['kcal'] is num) ? (p['kcal'] as num).round() : 350,
          'protein': (p['protein'] is num) ? (p['protein'] as num).toDouble() : 35.0,
          'carbs': (p['carbs'] is num) ? (p['carbs'] as num).toDouble() : 20.0,
          'fat': (p['fat'] is num) ? (p['fat'] as num).toDouble() : 8.0,
          'time': '${p['time'] ?? 15} phút',
          'badge': 'FOODBLOG',
          'badgeColor': AppColors.success,
          'image': RecipeImageDatabase.resolveImage(p['title'] ?? '', existingImage: p['image']),
          'author': p['authorName'] ?? 'Gymer FoodBlog',
          'authorAvatar': p['authorAvatar'],
          'description': p['description'] ?? p['tips'] ?? 'Công thức nấu ăn chia sẻ từ cộng đồng Gymer.',
          'ingredientsText': ingText,
          'createdAt': DateTime.tryParse(p['created_at']?.toString() ?? '') ?? DateTime.now(),
          'likes': (p['likes_count'] is num) ? (p['likes_count'] as num).toInt() : 120,
        });
      }

      try {
        final prefs = await SharedPreferences.getInstance();
        final allKeys = prefs.getKeys();
        for (final key in allKeys) {
          if (key.startsWith('eatgym_user_created_recipes_') || key == 'eatgym_user_recipes') {
            final str = prefs.getString(key);
            if (str != null && str.isNotEmpty) {
              final list = jsonDecode(str);
              if (list is List) {
                for (final p in list) {
                  if (p is Map) {
                    final postId = p['id']?.toString() ?? '';
                    if (postId.isNotEmpty && extraSharedPosts.any((e) => e['id'] == postId)) continue;
                    final ingRaw = (p['ingredients'] as List? ?? []);
                    final ingText = ingRaw.map((e) => e is Map ? (e['name'] ?? '').toString() : e.toString()).join(' ');
                    extraSharedPosts.add({
                      'id': postId.isNotEmpty ? postId : 'blog_${DateTime.now().millisecondsSinceEpoch}',
                      'title': p['title'] ?? p['name'] ?? '',
                      'category': 'FoodBlogs',
                      'calories': (p['kcal'] is num) ? (p['kcal'] as num).round() : 350,
                      'protein': (p['protein'] is num) ? (p['protein'] as num).toDouble() : 35.0,
                      'carbs': (p['carbs'] is num) ? (p['carbs'] as num).toDouble() : 20.0,
                      'fat': (p['fat'] is num) ? (p['fat'] as num).toDouble() : 8.0,
                      'time': '${p['time'] ?? 15} phút',
                      'badge': 'FOODBLOG',
                      'badgeColor': AppColors.success,
                      'image': RecipeImageDatabase.resolveImage(p['title'] ?? '', existingImage: p['image']),
                      'author': p['authorName'] ?? p['authorUsername'] ?? 'Gymer FoodBlog',
                      'authorAvatar': p['authorAvatar'],
                      'description': p['description'] ?? p['tips'] ?? 'Công thức nấu ăn chia sẻ từ cộng đồng Gymer.',
                      'ingredientsText': ingText,
                      'createdAt': DateTime.now(),
                      'likes': (p['likes_count'] is num) ? (p['likes_count'] as num).toInt() : 120,
                    });
                  }
                }
              }
            }
          }
        }
      } catch (_) {}

      if (recipes.isNotEmpty && mounted) {
        setState(() {
          final apiItems = recipes.map((r) {
            final title = (r['title'] ?? r['name'] ?? 'Món ăn Gymer').toString();
            final calories = (r['kcal'] is num)
                ? (r['kcal'] as num).round()
                : ((r['calories'] is num) ? (r['calories'] as num).round() : 350);
            final protein = (r['protein'] is num)
                ? (r['protein'] as num).toDouble()
                : ((r['protein_g'] is num) ? (r['protein_g'] as num).toDouble() : 30.0);
            final carbs = (r['carbs'] is num)
                ? (r['carbs'] as num).toDouble()
                : ((r['carbs_g'] is num) ? (r['carbs_g'] as num).toDouble() : 25.0);
            final fat = (r['fat'] is num)
                ? (r['fat'] as num).toDouble()
                : ((r['fat_g'] is num) ? (r['fat_g'] as num).toDouble() : 8.0);
            
            final cookTime = r['time'] ?? r['cooking_time_min'] ?? r['cooking_time'] ?? 20;

            DateTime created = DateTime.now().subtract(Duration(hours: (r['id'] is num ? (r['id'] as num).toInt() : 2) % 48 + 1));
            if (r['created_at'] != null) {
              final parsed = DateTime.tryParse(r['created_at'].toString());
              if (parsed != null) created = parsed;
            }
            final likesCount = (r['likes_count'] is num)
                ? (r['likes_count'] as num).toInt()
                : ((r['id'] is num ? (r['id'] as num).toInt() * 17 : 45) % 250 + 20);

            // Xác định badge phù hợp theo tỷ lệ dinh dưỡng
            String badge = 'BALANCED';
            Color badgeColor = AppColors.macroCarbs;
            if (protein >= 35) {
              badge = 'HIGH PROTEIN';
              badgeColor = AppColors.success;
            } else if (carbs >= 40) {
              badge = 'CLEAN CARB';
              badgeColor = const Color(0xFF6366F1);
            } else if (carbs <= 15) {
              badge = 'LOW CARB';
              badgeColor = AppColors.macroFat;
            }

            final rawIngs = (r['ingredients'] as List? ?? []);
            final ingText = rawIngs.map((e) => e is Map ? (e['name'] ?? '').toString() : e.toString()).join(' ');

            return {
              'id': r['id']?.toString() ?? '',
              'title': title,
              'category': r['meal_type'] != null && r['meal_type'].toString().isNotEmpty
                  ? (r['meal_type'] == 'breakfast' ? 'Bữa sáng' : (r['meal_type'] == 'snack' ? 'Bữa phụ' : 'Món ăn'))
                  : 'Món ăn',
              'calories': calories,
              'protein': protein,
              'carbs': carbs,
              'fat': fat,
              'time': '$cookTime phút',
              'badge': badge,
              'badgeColor': badgeColor,
              'image': RecipeImageDatabase.resolveImage(title, existingImage: r['image_url'] ?? r['image']),
              'author': r['author'] ?? 'Cộng đồng EatGym',
              'description': r['description'] ?? 'Công thức chuẩn macro dinh dưỡng cho người tập thể hình.',
              'ingredientsText': ingText,
              'createdAt': created,
              'likes': likesCount,
            };
          }).toList();

          final List<Map<String, dynamic>> combined = [];
          if (apiItems.isNotEmpty) {
            combined.addAll(apiItems);
          }
          for (final mock in _mockResults) {
            if (!combined.any((e) => e['title'] == mock['title'])) {
              combined.add(mock);
            }
          }
          final recipeState = RecipeSearchScreen.recipeScreenKey.currentState;
          if (recipeState != null && recipeState.feedPosts.isNotEmpty) {
            for (final p in recipeState.feedPosts) {
              if (!combined.any((e) => e['title'] == p['title'])) {
                combined.add({
                  'id': p['id'] ?? 'post_${DateTime.now().millisecondsSinceEpoch}',
                  'title': p['title'] ?? '',
                  'category': 'FoodBlogs',
                  'calories': p['kcal'] ?? 350,
                  'protein': (p['protein'] ?? 30).toDouble(),
                  'carbs': (p['carbs'] ?? 20).toDouble(),
                  'fat': (p['fat'] ?? 8).toDouble(),
                  'time': '${p['time'] ?? 15} phút',
                  'badge': 'FOODBLOG',
                  'badgeColor': AppColors.success,
                  'image': RecipeImageDatabase.resolveImage(p['title'] ?? '', existingImage: p['image']),
                  'author': p['authorName'] ?? 'Gymer Chef',
                  'authorAvatar': p['authorAvatar'],
                  'description': p['description'] ?? p['tips'] ?? '',
                  'createdAt': DateTime.now(),
                  'likes': 150,
                });
              }
            }
          }

          // Bổ sung các bài foodblog lấy từ SharedPreferences
          for (final ep in extraSharedPosts) {
            if (!combined.any((e) => e['title'] == ep['title'])) {
              combined.add(ep);
            }
          }

          // Lọc triệt để: Chỉ hiển thị công thức database + foodblog nấu ăn, loại bỏ mọi bài kinh nghiệm tập luyện không phải đồ ăn
          final foodOnly = combined.where((item) {
            final title = (item['title'] ?? '').toString().toLowerCase();
            final badge = (item['badge'] ?? '').toString().toUpperCase();
            final img = (item['image'] ?? '').toString().toLowerCase();
            final id = (item['id'] ?? '').toString();

            // Loại bỏ các công thức có ảnh không phải đồ ăn (ảnh 7: đĩa trắng, ảnh 8: sách vở/ví da, v.v.)
            if (img.contains('dia-khum') ||
                img.contains('longphuong') ||
                img.contains('vi-nam') ||
                img.contains('mediaelly') ||
                img.contains('tapchixaydung') ||
                id == '50082006-752f-4bda-bc77-0804e8d43b15' ||
                id == '30a4c578-51e4-4b50-ae7f-b44fc13d015c' ||
                id == 'd73bbde8-a6d3-4178-acdb-2083b298f7d4') {
              return false;
            }

            if (badge == 'KINH NGHIỆM' || title.contains('kinh nghiệm') || title.contains('lịch tập') || title.contains('siết cơ 8 tuần')) {
              return false;
            }
            final cal = (item['calories'] as num?)?.toDouble() ?? 0;
            return cal > 50; // Chỉ giữ món ăn thực sự có calo
          }).toList();

          final finalResults = foodOnly.isNotEmpty ? foodOnly : List<Map<String, dynamic>>.from(_mockResults);
          for (final item in finalResults) {
            final t = (item['title'] ?? '').toString().toLowerCase();
            final a = (item['author'] ?? '').toString().toLowerCase();
            final ing = (item['ingredientsText'] ?? '').toString().toLowerCase();
            final d = (item['description'] ?? '').toString().toLowerCase();
            item['_tL'] = t;
            item['_tN'] = _removeDiacritics(t);
            item['_aL'] = a;
            item['_aN'] = _removeDiacritics(a);
            item['_iL'] = ing;
            item['_iN'] = _removeDiacritics(ing);
            item['_dL'] = d;
            item['_dN'] = _removeDiacritics(d);
          }
          _cachedFilterKey = '';
          _results = finalResults;

          // Tổng hợp danh sách tài khoản / Blog tác giả (từ DB users + community posts + chef nổi bật)
          final Map<String, Map<String, dynamic>> accMap = {};
          for (final u in dbUsers) {
            final name = (u['fullName'] ?? '').toString().trim();
            final uname = (u['username'] ?? '').toString().trim();
            if (name.isEmpty && uname.isEmpty) continue;
            final key = uname.isNotEmpty ? uname.toLowerCase() : name.toLowerCase();
            accMap[key] = {
              'id': u['id']?.toString() ?? key,
              'fullName': name,
              'username': uname,
              'bio': u['bio'] ?? 'Thành viên cộng đồng EatGym',
              'avatar': u['avatar'],
              'postsCount': (u['postsCount'] as num?)?.toInt() ?? 0,
            };
          }
          for (final p in finalResults) {
            final cat = (p['category'] ?? '').toString();
            final author = (p['author'] ?? '').toString().trim();
            if (author.isEmpty || author == 'Cộng đồng EatGym') continue;
            if (cat == 'FoodBlogs' || author.isNotEmpty) {
              final key = _removeDiacritics(author.toLowerCase()).replaceAll(RegExp(r'\s+'), '_');
              if (!accMap.containsKey(key)) {
                accMap[key] = {
                  'id': key,
                  'fullName': author,
                  'username': key,
                  'bio': 'Blog công thức Gymer • ${p['title'] ?? ''}',
                  'avatar': p['authorAvatar'],
                  'postsCount': 1,
                };
              } else {
                accMap[key]!['postsCount'] = ((accMap[key]!['postsCount'] as int?) ?? 0) + 1;
              }
            }
          }
          _blogAccounts = accMap.values.toList()
            ..sort((a, b) => ((b['postsCount'] as int?) ?? 0).compareTo((a['postsCount'] as int?) ?? 0));
        });
        await _loadRecentSearches();
      }
    } catch (_) {
      if (mounted && _results.isEmpty) {
        setState(() {
          _results = List.from(_mockResults);
        });
      }
    } finally {
      if (mounted) {
        setState(() => _isLoadingRecipes = false);
      }
    }
  }

  double _computeRelevanceScore(Map<String, dynamic> item, String query, IntentCategory intentCat) {
    double score = 0.0;
    final title = (item['title'] ?? '').toString().toLowerCase();
    final desc = (item['description'] ?? '').toString().toLowerCase();
    final author = (item['author'] ?? '').toString().toLowerCase();
    final itemCat = (item['category'] ?? '').toString();

    // 1. Phân cụm K-Means Intent Boost (+100 điểm nếu đúng tâm cụm ý định)
    if (intentCat == IntentCategory.dish && itemCat == 'Món ăn') {
      score += 100.0;
    } else if (intentCat == IntentCategory.ingredient && itemCat == 'Nguyên liệu') {
      score += 100.0;
    } else if (intentCat == IntentCategory.foodblog && itemCat == 'FoodBlogs') {
      score += 100.0;
    }

    // 2. Trùng từ khóa tiêu đề hoặc tác giả foodblog (+50 điểm)
    if (query.isNotEmpty) {
      if (title.contains(query)) {
        score += 50.0;
        if (title.startsWith(query)) score += 20.0;
      }
      if (author.contains(query)) {
        score += 60.0;
      }
    }

    // 3. Trùng trong mô tả (+15 điểm)
    if (query.isNotEmpty && desc.contains(query)) {
      score += 15.0;
    }

    // 4. Trọng số tương tác thực tế
    final likes = (item['likes'] as num?)?.toDouble() ?? 0.0;
    score += (likes / 100.0);

    return score;
  }

  String _removeDiacritics(String str) {
    const withDia = 'áàảãạăắằẳẵặâấầẩẫậéèẻẽẹêếềểễệíìỉĩịóòỏõọôốồổỗộơớờởỡợúùủũụưứừửữựýỳỷỹỵđ';
    const withoutDia = 'aaaaaaaaaaaaaaaaaeeeeeeeeeeeiiiiiooooooooooooooooouuuuuuuuuuuyyyyyd';
    String res = str.toLowerCase();
    for (int i = 0; i < withDia.length; i++) {
      res = res.replaceAll(withDia[i], withoutDia[i]);
    }
    return res;
  }

  bool get _isFiltering {
    return _searchController.text.trim().isNotEmpty ||
        _selectedSuggestion.isNotEmpty ||
        _selectedMacroFilter != 'Tất cả';
  }

  List<Map<String, dynamic>> get _displayedResults {
    if (_isFiltering) {
      // Khi người dùng tìm kiếm hoặc lọc: Hiển thị đầy đủ tất cả kết quả khớp (Yêu cầu 5)
      return _filteredResults;
    }
    // Mặc định ban đầu chỉ hiển thị 30 công thức cho mượt (Yêu cầu 5)
    return _filteredResults.take(30).toList();
  }

  bool _hasAllergyWarning(Map<String, dynamic> item) {
    if (_activeAllergies.isEmpty) return false;
    final res = DietarySafetyService.checkTextSafety(
      title: (item['title'] ?? '').toString(),
      ingredients: item['ingredientsText'] != null
          ? [item['ingredientsText']]
          : (item['ingredients'] is List ? (item['ingredients'] as List) : null),
      description: item['description']?.toString(),
      activeAllergies: _activeAllergies,
      activeMedical: _activeMedical,
    );
    return res.allergyWarnings.isNotEmpty;
  }

  List<Map<String, dynamic>> get _filteredResults {
    final query = _searchController.text.trim().toLowerCase();
    final filterKey = '$query|$_selectedSuggestion|$_selectedMacroFilter|${_sortMode.index}|${_results.length}|${_activeAllergies.join(",")}';
    if (filterKey == _cachedFilterKey && _cachedFilteredList.isNotEmpty) {
      return _cachedFilteredList;
    }

    final queryNormalized = _removeDiacritics(query);
    final activeQuery = query.isNotEmpty ? query : _selectedSuggestion.toLowerCase();
    final intentInfo = KMeansIntentClassifier.classifyIntent(activeQuery);
    final detectedCategory = intentInfo['category'] as IntentCategory;

    final filtered = _results.where((item) {
      if (_hasAllergyWarning(item)) return false;
      final title = (item['_tL'] ?? (item['title'] ?? '').toString().toLowerCase()) as String;
      final titleNormalized = (item['_tN'] ?? _removeDiacritics(title)) as String;
      final author = (item['_aL'] ?? (item['author'] ?? '').toString().toLowerCase()) as String;
      final authorNormalized = (item['_aN'] ?? _removeDiacritics(author)) as String;
      final img = (item['image'] ?? '').toString().toLowerCase();
      final id = (item['id'] ?? '').toString();

      // Loại bỏ ảnh không phải món ăn (Ảnh 7: đĩa trắng, Ảnh 8: sách vở bút / ví da) - Yêu cầu 4
      if (img.contains('dia-khum') ||
          img.contains('longphuong') ||
          img.contains('vi-nam') ||
          img.contains('mediaelly') ||
          img.contains('tapchixaydung') ||
          id == '50082006-752f-4bda-bc77-0804e8d43b15' ||
          id == '30a4c578-51e4-4b50-ae7f-b44fc13d015c' ||
          id == 'd73bbde8-a6d3-4178-acdb-2083b298f7d4') {
        return false;
      }

      // 1. Lọc theo search input: Tìm theo Tên công thức, Tác giả FoodBlog, Nguyên liệu và Mô tả
      final ingText = (item['_iL'] ?? (item['ingredientsText'] ?? '').toString().toLowerCase()) as String;
      final ingNormalized = (item['_iN'] ?? _removeDiacritics(ingText)) as String;
      final descText = (item['_dL'] ?? (item['description'] ?? '').toString().toLowerCase()) as String;
      final descNormalized = (item['_dN'] ?? _removeDiacritics(descText)) as String;

      if (query.isNotEmpty) {
        final matchTitle = title.contains(query) || titleNormalized.contains(queryNormalized);
        final matchAuthor = author.contains(query) || authorNormalized.contains(queryNormalized);
        final matchIng = ingText.contains(query) || ingNormalized.contains(queryNormalized);
        final matchDesc = descText.contains(query) || descNormalized.contains(queryNormalized);
        if (!matchTitle && !matchAuthor && !matchIng && !matchDesc) {
          return false;
        }
      }

      // 2. Lọc theo suggestion chip: Tìm trong Tên công thức hoặc Nguyên liệu
      if (_selectedSuggestion.isNotEmpty) {
        final sug = _selectedSuggestion.toLowerCase();
        final sugNormalized = _removeDiacritics(sug);
        final searchable = '$title $ingText';
        final searchableNorm = '$titleNormalized $ingNormalized';
        bool matches = false;

        if (sug == 'bò xào') {
          matches = title.contains('bò xào') || titleNormalized.contains('bo xao');
        } else if (sug == 'ức gà') {
          matches = searchable.contains('ức gà') || searchableNorm.contains('uc ga');
        } else if (sug == 'cá hồi') {
          matches = searchable.contains('cá hồi') || searchableNorm.contains('ca hoi') || searchableNorm.contains('salmon');
        } else if (sug == 'sinh tố whey') {
          matches = searchable.contains('sinh tố') || searchable.contains('whey') || searchableNorm.contains('sinh to') || searchableNorm.contains('whey') || searchableNorm.contains('smoothie');
        } else if (sug == 'salad') {
          matches = searchable.contains('salad') || searchableNorm.contains('salad');
        } else if (sug == 'yến mạch') {
          matches = searchable.contains('yến mạch') || searchableNorm.contains('yen mach') || searchableNorm.contains('oat');
        } else {
          matches = searchable.contains(sug) || searchableNorm.contains(sugNormalized);
        }
        if (!matches) return false;
      }

      // 3. Lọc theo Macro
      if (_selectedMacroFilter == 'High Protein (>30g)') {
        final protein = (item['protein'] as num?)?.toDouble() ?? 0.0;
        if (protein < 30.0) return false;
      } else if (_selectedMacroFilter == 'Low Carb (<20g)') {
        final carbs = (item['carbs'] as num?)?.toDouble() ?? 0.0;
        if (carbs >= 20.0) return false;
      } else if (_selectedMacroFilter == 'Calo < 500 kcal') {
        final calo = (item['calories'] as num?)?.toDouble() ?? 999.0;
        if (calo >= 500.0) return false;
      } else if (_selectedMacroFilter == 'Dưới 20 phút') {
        final timeStr = item['time']?.toString() ?? '';
        final minutes = int.tryParse(RegExp(r'\d+').firstMatch(timeStr)?.group(0) ?? '99') ?? 99;
        if (minutes > 20) return false;
      }

      return true;
    }).toList();

    // Sắp xếp linh hoạt theo tùy chọn: Liên quan nhất (K-Means), Mới nhất, Độ hot
    switch (_sortMode) {
      case SearchSortMode.latest:
        filtered.sort((a, b) {
          final da = a['createdAt'] as DateTime? ?? DateTime.fromMillisecondsSinceEpoch(0);
          final db = b['createdAt'] as DateTime? ?? DateTime.fromMillisecondsSinceEpoch(0);
          return db.compareTo(da);
        });
        break;

      case SearchSortMode.hot:
        filtered.sort((a, b) {
          final la = (a['likes'] as num?)?.toInt() ?? 0;
          final lb = (b['likes'] as num?)?.toInt() ?? 0;
          return lb.compareTo(la);
        });
        break;

      case SearchSortMode.relevance:
        filtered.sort((a, b) {
          final scoreA = _computeRelevanceScore(a, activeQuery, detectedCategory);
          final scoreB = _computeRelevanceScore(b, activeQuery, detectedCategory);
          return scoreB.compareTo(scoreA);
        });
        break;
    }

    _cachedFilterKey = filterKey;
    _cachedFilteredList = filtered;
    return filtered;
  }

  List<Map<String, dynamic>> get _matchingBlogAccounts {
    final q = _searchController.text.trim().toLowerCase();
    final qNorm = _removeDiacritics(q);
    if (q.isEmpty) return _blogAccounts;

    final matches = _blogAccounts.where((acc) {
      final name = (acc['fullName'] ?? '').toString().toLowerCase();
      final uname = (acc['username'] ?? '').toString().toLowerCase();
      final nameNorm = _removeDiacritics(name);
      final unameNorm = _removeDiacritics(uname);
      return name.contains(q) || uname.contains(q) || nameNorm.contains(qNorm) || unameNorm.contains(qNorm);
    }).toList();

    matches.sort((a, b) {
      final aName = _removeDiacritics((a['fullName'] ?? '').toString().toLowerCase());
      final bName = _removeDiacritics((b['fullName'] ?? '').toString().toLowerCase());
      final aStarts = aName.startsWith(qNorm) ? 1 : 0;
      final bStarts = bName.startsWith(qNorm) ? 1 : 0;
      if (aStarts != bStarts) return bStarts.compareTo(aStarts);
      return ((b['postsCount'] as int?) ?? 0).compareTo((a['postsCount'] as int?) ?? 0);
    });
    return matches;
  }

  Future<void> _loadRecentSearches() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final suffix = await ApiService.getAccountStorageSuffix();
      final blogsJson = prefs.getString('eatgym_recent_blogs_$suffix');
      final recipesJson = prefs.getString('eatgym_recent_recipes_$suffix');

      List<Map<String, dynamic>> loadedBlogs = [];
      if (blogsJson != null && blogsJson.isNotEmpty) {
        final List<dynamic> dec = jsonDecode(blogsJson);
        loadedBlogs = dec.map((e) => Map<String, dynamic>.from(e)).toList();
      }
      if (loadedBlogs.isEmpty && _blogAccounts.isNotEmpty) {
        loadedBlogs = _blogAccounts.take(3).toList();
      }

      List<Map<String, dynamic>> loadedRecipes = [];
      if (recipesJson != null && recipesJson.isNotEmpty) {
        final List<dynamic> dec = jsonDecode(recipesJson);
        loadedRecipes = dec.map((e) => Map<String, dynamic>.from(e)).toList();
      }
      if (loadedRecipes.isEmpty && _results.isNotEmpty) {
        loadedRecipes = _results.take(5).toList();
      }

      if (mounted) {
        setState(() {
          _recentBlogs = loadedBlogs.take(3).toList();
          _recentRecipes = loadedRecipes.take(6).toList();
        });
      }
    } catch (_) {}
  }

  Future<void> _saveRecentBlog(Map<String, dynamic> acc) async {
    try {
      final uname = (acc['username'] ?? '').toString().toLowerCase();
      _recentBlogs.removeWhere((b) => (b['username'] ?? '').toString().toLowerCase() == uname);
      _recentBlogs.insert(0, acc);
      if (_recentBlogs.length > 3) {
        _recentBlogs = _recentBlogs.take(3).toList();
      }
      final prefs = await SharedPreferences.getInstance();
      final suffix = await ApiService.getAccountStorageSuffix();
      await prefs.setString('eatgym_recent_blogs_$suffix', jsonEncode(_recentBlogs));
    } catch (_) {}
  }

  Future<void> _saveRecentRecipe(Map<String, dynamic> item) async {
    try {
      final title = (item['title'] ?? '').toString().toLowerCase();
      _recentRecipes.removeWhere((r) => (r['title'] ?? '').toString().toLowerCase() == title);
      _recentRecipes.insert(0, {
        'id': item['id'],
        'title': item['title'],
        'author': item['author'],
        'calories': item['calories'],
        'protein': item['protein'],
        'carbs': item['carbs'],
        'fat': item['fat'],
        'image': item['image'],
      });
      if (_recentRecipes.length > 6) {
        _recentRecipes = _recentRecipes.take(6).toList();
      }
      final prefs = await SharedPreferences.getInstance();
      final suffix = await ApiService.getAccountStorageSuffix();
      await prefs.setString('eatgym_recent_recipes_$suffix', jsonEncode(_recentRecipes));
    } catch (_) {}
  }

  Widget _buildRecipeSuggestionTile(Map<String, dynamic> item, bool isDark) {
    final title = (item['title'] ?? '').toString();
    final author = (item['author'] ?? 'EatGym Kitchen').toString();
    final calories = item['calories'] ?? 350;
    final protein = (item['protein'] as num?)?.round() ?? 30;
    final image = item['image']?.toString();

    return InkWell(
      onTap: () async {
        _saveRecentRecipe(item);
        FocusManager.instance.primaryFocus?.unfocus();
        final recipeMap = {
          'id': item['id'],
          'title': title,
          'calories': calories,
          'protein': item['protein'] ?? 30.0,
          'carbs': item['carbs'] ?? 20.0,
          'fat': item['fat'] ?? 8.0,
          'time': 20,
          'cooking_time_min': 20,
          if (item['ingredients'] != null) 'ingredients': item['ingredients'],
          if (item['ingredientsText'] != null) 'ingredientsText': item['ingredientsText'],
        };
        final ok = await SmartFridgeScreen.ensureIngredientsBeforeCooking(context, recipeMap);
        if (!ok || !mounted) return;
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => CookingTimerScreen(recipe: recipeMap),
          ),
        );
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isDark ? AppColorsDark.surface : AppColors.surfaceMuted,
                border: Border.all(
                  color: isDark ? Colors.white24 : AppColorsDark.onSurfaceVariant,
                  width: 1,
                ),
              ),
              child: Icon(
                Icons.search_rounded,
                size: 20,
                color: isDark ? Colors.white : AppColorsDark.background,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: isDark ? Colors.white : AppColorsDark.background,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '$author • $calories kcal • ${protein}g đạm',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      color: isDark ? AppColorsDark.textMuted : AppColors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            ClipOval(
              child: (image != null && image.startsWith('http'))
                  ? Image.network(
                      image,
                      width: 42,
                      height: 42,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => Container(
                        width: 42,
                        height: 42,
                        color: isDark ? AppColorsDark.outline : AppColors.outline,
                        child: const Icon(Icons.restaurant, size: 18, color: Colors.grey),
                      ),
                    )
                  : Container(
                      width: 42,
                      height: 42,
                      color: isDark ? AppColorsDark.outline : AppColors.outline,
                      child: const Icon(Icons.restaurant, size: 18, color: Colors.grey),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBlogAccountTile(Map<String, dynamic> acc, bool isDark) {
    final fullName = (acc['fullName'] ?? 'Gymer EatGym').toString();
    final username = (acc['username'] ?? 'gymer').toString();
    final bio = (acc['bio'] ?? '').toString();
    final avatar = acc['avatar']?.toString();
    final postsCount = (acc['postsCount'] as int?) ?? 0;

    return InkWell(
      onTap: () {
        _saveRecentBlog(acc);
        FocusManager.instance.primaryFocus?.unfocus();
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => ProfileScreen(
              authorData: {
                'authorName': fullName,
                'username': username,
                'authorAvatar': avatar ?? 'https://images.unsplash.com/photo-1534528741775-53994a69daeb?w=150',
                'bio': bio,
              },
            ),
          ),
        );
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            CircleAvatar(
              radius: 22,
              backgroundColor: isDark ? AppColorsDark.outline : AppColors.outline,
              backgroundImage: (avatar != null && avatar.startsWith('http')) ? NetworkImage(avatar) : null,
              child: (avatar == null || !avatar.startsWith('http'))
                  ? Icon(
                      Icons.person_rounded,
                      size: 24,
                      color: isDark ? Colors.white70 : AppColors.textMuted,
                    )
                  : null,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          username,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            color: isDark ? Colors.white : AppColorsDark.background,
                          ),
                        ),
                      ),
                      if (postsCount > 0) ...[
                        const SizedBox(width: 4),
                        const Icon(Icons.verified_rounded, color: Color(0xFF3B82F6), size: 15),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    postsCount > 0 ? '$fullName • $postsCount công thức' : fullName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      fontSize: 12.5,
                      color: isDark ? AppColorsDark.textMuted : AppColors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primaryAccent = SettingsService.instance.currentColor;

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () {
        FocusManager.instance.primaryFocus?.unfocus();
      },
      child: Scaffold(
        body: SafeArea(
          child: RefreshIndicator(
            onRefresh: _loadApiRecipes,
            color: Theme.of(context).colorScheme.primary,
            child: CustomScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              physics: const BouncingScrollPhysics(),
            slivers: [
              if (_isLoadingRecipes)
                SliverToBoxAdapter(
                  child: LinearProgressIndicator(
                    minHeight: 2,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
              // 0. THANH CHUYỂN 2 TAB: CÔNG THỨC | BLOG (Đưa lên trên thanh tìm kiếm)
              SliverToBoxAdapter(
                child: Container(
                  margin: const EdgeInsets.only(top: 4, bottom: 4),
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        color: isDark ? Colors.white12 : AppColors.outline,
                        width: 1,
                      ),
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: InkWell(
                          onTap: () => setState(() => _searchTabIndex = 0),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            decoration: BoxDecoration(
                              border: Border(
                                bottom: BorderSide(
                                  color: _searchTabIndex == 0
                                      ? ((isDark && SettingsService.instance.currentColor.computeLuminance() < 0.08)
                                          ? Colors.white
                                          : SettingsService.instance.currentColor)
                                      : Colors.transparent,
                                  width: 2.5,
                                ),
                              ),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  Icons.notes_rounded,
                                  size: 20,
                                  color: _searchTabIndex == 0
                                      ? ((isDark && SettingsService.instance.currentColor.computeLuminance() < 0.08)
                                          ? Colors.white
                                          : SettingsService.instance.currentColor)
                                      : (isDark ? AppColors.textMuted : AppColorsDark.textMuted),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  'Công thức',
                                  style: GoogleFonts.inter(
                                    fontSize: 13,
                                    fontWeight: _searchTabIndex == 0 ? FontWeight.w700 : FontWeight.w500,
                                    color: _searchTabIndex == 0
                                        ? ((isDark && SettingsService.instance.currentColor.computeLuminance() < 0.08)
                                            ? Colors.white
                                            : SettingsService.instance.currentColor)
                                        : (isDark ? AppColors.textMuted : AppColorsDark.textMuted),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      Expanded(
                        child: InkWell(
                          onTap: () => setState(() => _searchTabIndex = 1),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            decoration: BoxDecoration(
                              border: Border(
                                bottom: BorderSide(
                                  color: _searchTabIndex == 1
                                      ? ((isDark && SettingsService.instance.currentColor.computeLuminance() < 0.08)
                                          ? Colors.white
                                          : SettingsService.instance.currentColor)
                                      : Colors.transparent,
                                  width: 2.5,
                                ),
                              ),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  Icons.person_outline_rounded,
                                  size: 20,
                                  color: _searchTabIndex == 1
                                      ? ((isDark && SettingsService.instance.currentColor.computeLuminance() < 0.08)
                                          ? Colors.white
                                          : SettingsService.instance.currentColor)
                                      : (isDark ? AppColors.textMuted : AppColorsDark.textMuted),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  'Blog',
                                  style: GoogleFonts.inter(
                                    fontSize: 13,
                                    fontWeight: _searchTabIndex == 1 ? FontWeight.w700 : FontWeight.w500,
                                    color: _searchTabIndex == 1
                                        ? ((isDark && SettingsService.instance.currentColor.computeLuminance() < 0.08)
                                            ? Colors.white
                                            : SettingsService.instance.currentColor)
                                        : (isDark ? AppColors.textMuted : AppColorsDark.textMuted),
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
              ),

              // 1. THANH TÌM KIẾM TƯƠNG TÁC + NÚT BỘ LỌC BÊN PHẢI
              SliverToBoxAdapter(
                child: AppEntrance(
                  child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.md,
                    AppSpacing.sm,
                    AppSpacing.md,
                    AppSpacing.xs,
                  ),
                  child: Row(
                    children: [
                      if (_isSuggesting) ...[
                        IconButton(
                          tooltip: 'Quay lại',
                          onPressed: () {
                            FocusManager.instance.primaryFocus?.unfocus();
                            _searchController.clear();
                            setState(() => _isSuggesting = false);
                          },
                          icon: Icon(
                            Icons.arrow_back_rounded,
                            color: Theme.of(context).colorScheme.onSurface,
                          ),
                        ),
                      ],
                      Expanded(
                        child: Container(
                          height: 46,
                          decoration: BoxDecoration(
                            color: isDark ? AppColorsDark.surface : AppColors.surfaceVariant,
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(
                              color: isDark ? AppColorsDark.outline : AppColors.outline,
                              width: 1,
                            ),
                          ),
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          child: Row(
                            children: [
                              Icon(
                                Icons.search_rounded,
                                color: isDark ? AppColorsDark.textMuted : AppColors.onSurfaceVariant,
                                size: 20,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: TextField(
                                  controller: _searchController,
                                  style: GoogleFonts.inter(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w500,
                                    color: isDark ? Colors.white : const Color(0xFF000000),
                                  ),
                                  decoration: InputDecoration(
                                    hintText: 'Tìm kiếm công thức, món ăn, gymer...',
                                    hintStyle: GoogleFonts.inter(
                                      fontSize: 14,
                                      color: isDark ? AppColors.textMuted : AppColors.onSurfaceVariant,
                                    ),
                                    filled: false,
                                    border: InputBorder.none,
                                    enabledBorder: InputBorder.none,
                                    focusedBorder: InputBorder.none,
                                    contentPadding: EdgeInsets.zero,
                                    isDense: true,
                                  ),
                                  onTap: () {
                                    if (!_isSuggesting) {
                                      setState(() => _isSuggesting = true);
                                    }
                                  },
                                  onChanged: (val) {
                                    _searchDebounce?.cancel();
                                    if (mounted) {
                                      setState(() {
                                        _isSuggesting = true;
                                      });
                                    }
                                  },
                                  onSubmitted: (_) {
                                    FocusManager.instance.primaryFocus?.unfocus();
                                    setState(() => _isSuggesting = false);
                                  },
                                ),
                              ),
                              if (_searchController.text.isNotEmpty)
                                GestureDetector(
                                  onTap: () {
                                    _searchController.clear();
                                    setState(() => _isSuggesting = true);
                                  },
                                  child: Icon(
                                    Icons.close_rounded,
                                    size: 18,
                                    color: isDark ? AppColorsDark.textMuted : AppColors.onSurfaceVariant,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Builder(
                        builder: (_) {
                          final activeCount = (_sortMode != SearchSortMode.relevance ? 1 : 0) +
                              (_selectedMacroFilter != 'Tất cả' ? 1 : 0);
                          return Stack(
                            clipBehavior: Clip.none,
                            children: [
                              InkWell(
                                borderRadius: BorderRadius.circular(14),
                                onTap: () {
                                  FocusManager.instance.primaryFocus?.unfocus();
                                  _showSearchFilterSheet(isDark);
                                },
                                child: Container(
                                  width: 46,
                                  height: 46,
                                  decoration: BoxDecoration(
                                    color: activeCount > 0
                                        ? SettingsService.instance.currentColor
                                        : (isDark ? AppColorsDark.surface : AppColors.surfaceVariant),
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                      color: activeCount > 0
                                          ? Colors.transparent
                                          : (isDark ? AppColorsDark.outline : AppColors.outline),
                                      width: 1,
                                    ),
                                  ),
                                  child: Icon(
                                    Icons.tune_rounded,
                                    size: 20,
                                    color: activeCount > 0
                                        ? SettingsService.instance.currentOnColor
                                        : (isDark ? Colors.white : AppColors.onSurface),
                                  ),
                                ),
                              ),
                              if (activeCount > 0)
                                Positioned(
                                  top: -4,
                                  right: -4,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                    decoration: BoxDecoration(
                                      color: Colors.deepOrange,
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Text(
                                      '$activeCount',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          );
                        },
                      ),
                    ],
                  ),
                ),
                ),
              ),

              // CÁC BỘ LỌC ĐANG DÙNG (Chỉ hiện sau khi người dùng tick chọn)
              if (_sortMode != SearchSortMode.relevance || _selectedMacroFilter != 'Tất cả')
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          if (_sortMode != SearchSortMode.relevance)
                            Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: _buildActiveFilterChip(
                                label: _sortMode == SearchSortMode.latest ? '🕒 Mới nhất' : '🔥 Độ hot',
                                onRemove: () => setState(() => _sortMode = SearchSortMode.relevance),
                                isDark: isDark,
                              ),
                            ),
                          if (_selectedMacroFilter != 'Tất cả')
                            _buildActiveFilterChip(
                              label: _selectedMacroFilter,
                              onRemove: () => setState(() => _selectedMacroFilter = 'Tất cả'),
                              isDark: isDark,
                            ),
                        ],
                      ),
                    ),
                  ),
                ),

              // DANH SÁCH ĐỀ XUẤT NHANH KHI CHỌN VÀO THANH TÌM KIẾM (Chuẩn Instagram / TikTok như Ảnh mẫu)
              if (_isSuggesting) ...[
                if (_searchController.text.trim().isEmpty) ...[
                  // KHI CHƯA NHẬP GÌ: Hiển thị 3 Blog tìm kiếm gần đây ở trên + Tên các công thức tìm kiếm gần đây ở dưới
                  if ((_recentBlogs.isNotEmpty ? _recentBlogs : _blogAccounts).isNotEmpty)
                    SliverList(
                      delegate: SliverChildBuilderDelegate(
                        (context, index) {
                          final blogs = _recentBlogs.isNotEmpty ? _recentBlogs : _blogAccounts;
                          return _buildBlogAccountTile(blogs[index], isDark);
                        },
                        childCount: (_recentBlogs.isNotEmpty ? _recentBlogs : _blogAccounts).length > 3
                            ? 3
                            : (_recentBlogs.isNotEmpty ? _recentBlogs : _blogAccounts).length,
                      ),
                    ),
                  if ((_recentRecipes.isNotEmpty ? _recentRecipes : _results)
                      .where((item) => !_hasAllergyWarning(item))
                      .isNotEmpty)
                    (() {
                      final safeRecs = (_recentRecipes.isNotEmpty ? _recentRecipes : _results)
                          .where((item) => !_hasAllergyWarning(item))
                          .toList();
                      return SliverList(
                        delegate: SliverChildBuilderDelegate(
                          (context, index) => _buildRecipeSuggestionTile(safeRecs[index], isDark),
                          childCount: safeRecs.length > 6 ? 6 : safeRecs.length,
                        ),
                      );
                    })(),
                ] else ...[
                  // KHI ĐANG GÕ TỪ KHÓA: Đề xuất công thức trùng tên ở trên + tài khoản Blog trùng tên ở dưới
                  if (_filteredResults.isNotEmpty)
                    SliverList(
                      delegate: SliverChildBuilderDelegate(
                        (context, index) => _buildRecipeSuggestionTile(_filteredResults[index], isDark),
                        childCount: _filteredResults.length > 4 ? 4 : _filteredResults.length,
                      ),
                    ),
                  if (_matchingBlogAccounts.isNotEmpty)
                    SliverList(
                      delegate: SliverChildBuilderDelegate(
                        (context, index) => _buildBlogAccountTile(_matchingBlogAccounts[index], isDark),
                        childCount: _matchingBlogAccounts.length > 6 ? 6 : _matchingBlogAccounts.length,
                      ),
                    ),
                  SliverToBoxAdapter(
                    child: InkWell(
                      onTap: () {
                        FocusManager.instance.primaryFocus?.unfocus();
                        setState(() => _isSuggesting = false);
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                        child: Row(
                          children: [
                            Icon(Icons.manage_search_rounded, size: 20, color: primaryAccent),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'Xem tất cả kết quả cho "${_searchController.text.trim()}"',
                                style: GoogleFonts.inter(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: primaryAccent,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ] else ...[
              // 4. GỢI Ý GYMER THỊNH HÀNH (Trending / Gym Suggestions)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.trending_up_rounded,
                            size: 16,
                            color: isDark ? AppColorsDark.textMuted : AppColors.onSurfaceVariant,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'GỢI Ý GYMER THỊNH HÀNH',
                            style: GoogleFonts.inter(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.8,
                              color: isDark ? AppColorsDark.textMuted : AppColors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        height: 34,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: _gymSuggestions.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 8),
                          itemBuilder: (context, idx) {
                            final sug = _gymSuggestions[idx];
                            final isSelected = _selectedSuggestion == sug;
                            return GestureDetector(
                              onTap: () {
                                FocusManager.instance.primaryFocus?.unfocus();
                                setState(() {
                                  _selectedSuggestion = isSelected ? '' : sug;
                                });
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: isSelected
                                      ? SettingsService.instance.currentColor
                                      : (isDark ? AppColorsDark.surface : AppColors.surfaceVariant),
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                    color: isSelected
                                        ? Colors.transparent
                                        : (isDark ? AppColorsDark.outline : AppColors.outline),
                                    width: 1,
                                  ),
                                ),
                                child: Text(
                                  sug,
                                  style: GoogleFonts.inter(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: isSelected
                                        ? SettingsService.instance.currentOnColor
                                        : (isDark ? AppColorsDark.onSurfaceVariant : AppColorsDark.background),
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

              // 5. BANNER DISCOVERY HELPER (Quick Action Drawer: Bắt đầu tính Macro & Scan AI)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: isDark ? AppColorsDark.surface : AppColors.surfaceVariant,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: isDark ? AppColorsDark.outline : AppColors.outline,
                        width: 1,
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            color: SettingsService.instance.currentColor,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            Icons.qr_code_scanner_rounded,
                            color: SettingsService.instance.currentOnColor,
                            size: 22,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'Quét nguyên liệu AI',
                            style: GoogleFonts.inter(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: isDark ? Colors.white : AppColorsDark.background,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton(
                          onPressed: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(builder: (_) => const ScanScreen()),
                            );
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: SettingsService.instance.currentColor,
                            foregroundColor: SettingsService.instance.currentOnColor,
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                            elevation: 0,
                          ),
                          child: Text(
                            'Quét',
                            style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              // 7. NỘI DUNG THEO TAB ĐANG CHỌN (0: Công thức + Top 3 Blog trùng tên, 1: Tìm kiếm Blog)
              if (_searchTabIndex == 1) ...[
                if (_matchingBlogAccounts.isEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 40),
                      child: Center(
                        child: Text(
                          'Không tìm thấy Blog / tác giả phù hợp',
                          style: GoogleFonts.inter(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: isDark ? AppColorsDark.textMuted : AppColors.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                  )
                else ...[
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                      child: Text(
                        'Tài khoản & Blog (${_matchingBlogAccounts.length})',
                        style: GoogleFonts.inter(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: isDark ? Colors.white : AppColorsDark.background,
                        ),
                      ),
                    ),
                  ),
                  SliverList(
                    delegate: SliverChildBuilderDelegate(
                      (context, index) => _buildBlogAccountTile(_matchingBlogAccounts[index], isDark),
                      childCount: _matchingBlogAccounts.length,
                    ),
                  ),
                ],
              ] else ...[
                // Tab Trái (Công thức): Nếu đang gõ từ khóa và có Blog trùng tên -> hiện Top 3 Blog lên đầu như Ảnh 2
                if (_searchController.text.trim().isNotEmpty && _matchingBlogAccounts.isNotEmpty) ...[
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Tài khoản Blog',
                            style: GoogleFonts.inter(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              color: isDark ? Colors.white : AppColorsDark.background,
                            ),
                          ),
                          if (_matchingBlogAccounts.length > 3)
                            GestureDetector(
                              onTap: () => setState(() => _searchTabIndex = 1),
                              child: Text(
                                'Xem tất cả (${_matchingBlogAccounts.length})',
                                style: GoogleFonts.inter(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: primaryAccent,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  SliverList(
                    delegate: SliverChildBuilderDelegate(
                      (context, index) => _buildBlogAccountTile(_matchingBlogAccounts[index], isDark),
                      childCount: _matchingBlogAccounts.length > 3 ? 3 : _matchingBlogAccounts.length,
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                      child: Text(
                        'Công thức',
                        style: GoogleFonts.inter(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: isDark ? Colors.white : AppColorsDark.background,
                        ),
                      ),
                    ),
                  ),
                ],

                if (_filteredResults.isEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 40),
                      child: Center(
                        child: Column(
                          children: [
                            Icon(
                              Icons.search_off_rounded,
                              size: 48,
                              color: isDark ? const Color(0xFF475569) : AppColorsDark.onSurfaceVariant,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              'Không tìm thấy công thức phù hợp',
                              style: GoogleFonts.inter(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: isDark ? AppColorsDark.textMuted : AppColors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  )
                else
                  SliverList(
                    delegate: SliverChildBuilderDelegate(
                      (context, index) {
                        final item = _displayedResults[index];
                        return _buildRecipeCard(item, isDark);
                      },
                      childCount: _displayedResults.length,
                    ),
                  ),
              ],
              ],

              const SliverToBoxAdapter(child: SizedBox(height: 32)),
            ],
          ),
        ),
      ),
    ),
    );
  }

  Widget _buildActiveFilterChip({
    required String label,
    required VoidCallback onRemove,
    required bool isDark,
  }) {
    final primaryColor = SettingsService.instance.currentColor;
    final onPrimary = SettingsService.instance.currentOnColor;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: primaryColor,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: GoogleFonts.inter(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: onPrimary,
            ),
          ),
          const SizedBox(width: 5),
          GestureDetector(
            onTap: onRemove,
            child: Icon(Icons.close_rounded, size: 14, color: onPrimary),
          ),
        ],
      ),
    );
  }

  void _showSearchFilterSheet(bool isDark) {
    var tempSort = _sortMode;
    var tempMacro = _selectedMacroFilter;
    final primaryColor = SettingsService.instance.currentColor;
    final onPrimary = SettingsService.instance.currentOnColor;

    final sortItems = <Map<String, dynamic>>[
      {'mode': SearchSortMode.relevance, 'label': '✨ Liên quan nhất'},
      {'mode': SearchSortMode.latest, 'label': '🕒 Mới nhất'},
      {'mode': SearchSortMode.hot, 'label': '🔥 Độ hot'},
    ];

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: isDark ? AppColorsDark.surface : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) => StatefulBuilder(
        builder: (sheetCtx, setSheetState) {
          final bottomPad = MediaQuery.of(sheetCtx).padding.bottom;
          return SafeArea(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(20, 14, 20, 20 + bottomPad),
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
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const Icon(Icons.tune_rounded, size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Bộ lọc & Sắp xếp',
                          style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w800),
                        ),
                      ),
                      TextButton(
                        onPressed: () {
                          setSheetState(() {
                            tempSort = SearchSortMode.relevance;
                            tempMacro = 'Tất cả';
                          });
                        },
                        child: const Text('Đặt lại'),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => Navigator.pop(sheetCtx),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'SẮP XẾP THEO',
                    style: GoogleFonts.inter(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.6,
                      color: isDark ? AppColorsDark.textMuted : AppColors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 6),
                  ...sortItems.map((item) {
                    final mode = item['mode'] as SearchSortMode;
                    final label = item['label'] as String;
                    final checked = tempSort == mode;
                    return InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => setSheetState(() => tempSort = mode),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 9),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                label,
                                style: GoogleFonts.inter(
                                  fontSize: 13.5,
                                  fontWeight: checked ? FontWeight.w700 : FontWeight.w500,
                                ),
                              ),
                            ),
                            Icon(
                              checked ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                              size: 20,
                              color: checked ? primaryColor : (isDark ? Colors.white38 : Colors.grey),
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
                  const SizedBox(height: 12),
                  Text(
                    'CHẾ ĐỘ DINH DƯỠNG & THỜI GIAN',
                    style: GoogleFonts.inter(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.6,
                      color: isDark ? AppColorsDark.textMuted : AppColors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 6),
                  ..._macroFilters.map((filter) {
                    final checked = tempMacro == filter;
                    return InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => setSheetState(() => tempMacro = filter),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 9),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                filter,
                                style: GoogleFonts.inter(
                                  fontSize: 13.5,
                                  fontWeight: checked ? FontWeight.w700 : FontWeight.w500,
                                ),
                              ),
                            ),
                            Icon(
                              checked ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded,
                              size: 20,
                              color: checked ? primaryColor : (isDark ? Colors.white38 : Colors.grey),
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    height: 46,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: primaryColor,
                        foregroundColor: onPrimary,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        elevation: 0,
                      ),
                      icon: const Icon(Icons.check_rounded, size: 18),
                      label: Text(
                        'Áp dụng bộ lọc',
                        style: GoogleFonts.inter(fontSize: 13.5, fontWeight: FontWeight.w800),
                      ),
                      onPressed: () {
                        setState(() {
                          _sortMode = tempSort;
                          _selectedMacroFilter = tempMacro;
                        });
                        Navigator.pop(sheetCtx);
                      },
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

  Widget _buildRecipeCard(Map<String, dynamic> item, bool isDark) {
    final title = item['title'] ?? '';
    final category = (item['category'] ?? 'Món ăn').toString();
    final calories = item['calories'] ?? 350;
    final protein = item['protein'] ?? 30.0;
    final carbs = item['carbs'] ?? 20.0;
    final fat = item['fat'] ?? 8.0;
    final time = item['time'] ?? '15 phút';
    final badge = item['badge'] ?? 'FITNESS';
    final badgeColor = item['badgeColor'] as Color? ?? AppColors.success;
    final image = item['image'] as String?;
    final likes = (item['likes'] as num?)?.toInt() ?? 0;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: GestureDetector(
        onTap: () async {
          final recipeMap = {
            'id': item['id'],
            'title': title,
            'calories': calories,
            'protein': protein,
            'carbs': carbs,
            'fat': fat,
            'time': 20,
            'cooking_time_min': 20,
            if (item['ingredients'] != null) 'ingredients': item['ingredients'],
            if (item['ingredientsText'] != null) 'ingredientsText': item['ingredientsText'],
          };
          final ok = await SmartFridgeScreen.ensureIngredientsBeforeCooking(context, recipeMap);
          if (!ok || !mounted) return;
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => CookingTimerScreen(recipe: recipeMap),
            ),
          );
        },
        child: Container(
          decoration: BoxDecoration(
            color: isDark ? AppColorsDark.surface : const Color(0xFFFFFFFF),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isDark ? AppColorsDark.outline : AppColors.outline,
              width: 1,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Ảnh món ăn
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: image != null && image.isNotEmpty
                    ? Image.network(
                        image,
                        width: 90,
                        height: 90,
                        cacheWidth: 270,
                        fit: BoxFit.cover,
                        errorBuilder: (context, error, stackTrace) => Container(
                          width: 90,
                          height: 90,
                          color: isDark ? AppColorsDark.outline : AppColors.outline,
                          child: const Icon(Icons.restaurant, color: Colors.grey),
                        ),
                      )
                    : Container(
                        width: 90,
                        height: 90,
                        color: isDark ? AppColorsDark.outline : AppColors.outline,
                        child: const Icon(Icons.restaurant, color: Colors.grey),
                      ),
              ),
              const SizedBox(width: 12),
              // Thông tin chi tiết
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Badge nhãn & Danh mục & Thời gian đăng
                    if (!DietarySafetyService.checkTextSafety(
                      title: (item['title'] ?? '').toString(),
                      ingredients: item['ingredientsText'] != null ? [item['ingredientsText']] : null,
                      description: item['description']?.toString(),
                      activeAllergies: _activeAllergies,
                      activeMedical: _activeMedical,
                    ).isSafe) ...[
                      Container(
                        margin: const EdgeInsets.only(bottom: 4),
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF2F2),
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: const Color(0xFFFCA5A5)),
                        ),
                        child: Text(
                          '⚠️ ${DietarySafetyService.checkTextSafety(title: (item['title'] ?? '').toString(), ingredients: item['ingredientsText'] != null ? [item['ingredientsText']] : null, description: item['description']?.toString(), activeAllergies: _activeAllergies, activeMedical: _activeMedical).allWarnings.first}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold, color: Color(0xFFB91C1C)),
                        ),
                      ),
                    ],
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                          decoration: BoxDecoration(
                            color: badgeColor.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            badge,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              fontSize: 8.5,
                              fontWeight: FontWeight.w800,
                              color: badgeColor,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                            decoration: BoxDecoration(
                              color: isDark ? Colors.white10 : AppColors.surfaceMuted,
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              category,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.inter(
                                fontSize: 8.5,
                                fontWeight: FontWeight.w600,
                                color: isDark ? AppColorsDark.textMuted : AppColors.textMuted,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        // Lượt tim & Thời gian
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.favorite_rounded, size: 10, color: Color(0xFFEF4444)),
                            const SizedBox(width: 2),
                            Text(
                              '$likes',
                              style: GoogleFonts.inter(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w600,
                                color: isDark ? AppColorsDark.textMuted : AppColors.textMuted,
                              ),
                            ),
                            if (time.isNotEmpty) ...[
                              const SizedBox(width: 3),
                              Text(
                                '• $time',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.inter(
                                  fontSize: 8.5,
                                  fontWeight: FontWeight.w500,
                                  color: isDark ? AppColors.textMuted : AppColorsDark.textMuted,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    // Tên món ăn
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: isDark ? Colors.white : AppColorsDark.background,
                        height: 1.25,
                      ),
                    ),
                    if (item['author'] != null && (item['author'] as String).isNotEmpty) ...[
                      const SizedBox(height: 3),
                      GestureDetector(
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => ProfileScreen(
                                authorData: {
                                  'authorName': item['author'],
                                  'authorAvatar': item['authorAvatar'] ?? item['image'] ?? 'https://images.unsplash.com/photo-1534528741775-53994a69daeb?w=150',
                                  'authorBadge': 'Gymer Chef',
                                  'location': 'EatGym Kitchen',
                                },
                              ),
                            ),
                          );
                        },
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.person_pin_rounded, size: 13, color: Color(0xFF3B82F6)),
                            const SizedBox(width: 3),
                            Text(
                              '${item['author']}',
                              style: GoogleFonts.inter(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: AppColors.macroCarbs,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 5),
                    // Macro tags: Calo | Protein | Carb
                    Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      children: [
                        _buildMacroPill('$calories kcal', isDark ? Colors.white70 : AppColorsDark.background, isDark),
                        _buildMacroPill('${protein}g đạm', AppColors.success, isDark),
                        _buildMacroPill('${carbs}g carb', AppColors.macroCarbs, isDark),
                      ],
                    ),
                    const SizedBox(height: 8),
                    // Hành động nhanh từ Blog: + Vào bữa | Nấu ngay | Lưu yêu thích
                    AnimatedBuilder(
                      animation: RecipeBookmarkService.instance,
                      builder: (context, _) {
                        final recipePayload = {
                          'id': item['id'],
                          'title': title,
                          'kcal': calories,
                          'calories': calories,
                          'protein': protein,
                          'carbs': carbs,
                          'fat': fat,
                          'time': 20,
                          'cooking_time_min': 20,
                          if (item['ingredients'] != null) 'ingredients': item['ingredients'],
                          if (item['ingredientsText'] != null) 'ingredientsText': item['ingredientsText'],
                          if (image != null) 'image': image,
                        };
                        final isFav = RecipeBookmarkService.instance.isFavorite(recipePayload);
                        return Row(
                          children: [
                            Expanded(
                              child: InkWell(
                                onTap: () => AddToMealPlanSheet.show(context, recipe: recipePayload),
                                borderRadius: BorderRadius.circular(8),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 6),
                                  decoration: BoxDecoration(
                                    color: AppColors.primary.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(color: AppColors.primary.withValues(alpha: 0.35)),
                                  ),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: const [
                                      Icon(Icons.calendar_month_rounded, size: 13, color: AppColors.primary),
                                      SizedBox(width: 4),
                                      Flexible(
                                        child: Text(
                                          '+ Vào bữa',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.primary),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            InkWell(
                              onTap: () async {
                                final ok = await SmartFridgeScreen.ensureIngredientsBeforeCooking(context, recipePayload);
                                if (!ok || !mounted) return;
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => CookingTimerScreen(recipe: recipePayload),
                                  ),
                                );
                              },
                              borderRadius: BorderRadius.circular(8),
                              child: Container(
                                padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF0F766E),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: const Text(
                                  'Nấu ngay',
                                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white),
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            InkWell(
                              onTap: () async {
                                final added = await RecipeBookmarkService.instance.toggleFavorite(recipePayload);
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(added ? '❤️ Đã lưu "$title" vào Yêu thích!' : 'Đã bỏ lưu "$title".'),
                                      behavior: SnackBarBehavior.floating,
                                      duration: const Duration(seconds: 1),
                                    ),
                                  );
                                }
                              },
                              borderRadius: BorderRadius.circular(8),
                              child: Padding(
                                padding: const EdgeInsets.all(5),
                                child: Icon(
                                  isFav ? Icons.bookmark_rounded : Icons.bookmark_border_rounded,
                                  size: 18,
                                  color: isFav ? AppColors.primary : (isDark ? Colors.white70 : Colors.grey[600]),
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMacroPill(String label, Color color, bool isDark) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
      decoration: BoxDecoration(
        color: isDark ? AppColorsDark.background : AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        style: GoogleFonts.inter(
          fontSize: 10,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}
