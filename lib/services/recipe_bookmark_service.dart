import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Quản lý danh sách công thức Blog yêu thích (Bookmark ❤️) và lịch sử Đã nấu gần đây (🕒).
class RecipeBookmarkService extends ChangeNotifier {
  RecipeBookmarkService._();
  static final RecipeBookmarkService instance = RecipeBookmarkService._();

  static const _favKey = 'eatgym_favorite_blog_recipes_v1';
  static const _recentCookedKey = 'eatgym_recently_cooked_recipes_v1';

  List<Map<String, dynamic>> _favorites = [];
  List<Map<String, dynamic>> _recentlyCooked = [];
  bool _loaded = false;

  List<Map<String, dynamic>> get favorites => List.unmodifiable(_favorites);
  List<Map<String, dynamic>> get recentlyCooked => List.unmodifiable(_recentlyCooked);

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final favRaw = prefs.getString(_favKey);
      if (favRaw != null && favRaw.isNotEmpty) {
        final decoded = jsonDecode(favRaw) as List;
        _favorites = decoded.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      }
      final recentRaw = prefs.getString(_recentCookedKey);
      if (recentRaw != null && recentRaw.isNotEmpty) {
        final decoded = jsonDecode(recentRaw) as List;
        _recentlyCooked = decoded.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      }
    } catch (_) {}
    notifyListeners();
  }

  String _recipeKey(Map<String, dynamic> recipe) {
    final id = recipe['id']?.toString().trim();
    if (id != null && id.isNotEmpty) return 'id:$id';
    final title = (recipe['title'] ?? recipe['name'] ?? '').toString().trim().toLowerCase();
    return 'title:$title';
  }

  bool isFavorite(Map<String, dynamic> recipe) {
    final key = _recipeKey(recipe);
    return _favorites.any((r) => _recipeKey(r) == key);
  }

  Map<String, dynamic> _normalizeRecipe(Map<String, dynamic> recipe) {
    final title = (recipe['title'] ?? recipe['name'] ?? 'Món ăn').toString();
    final kcal = (recipe['kcal'] ?? recipe['calories'] ?? 350);
    return {
      'id': recipe['id']?.toString() ?? '',
      'title': title,
      'kcal': kcal is num ? kcal.round() : (int.tryParse('$kcal') ?? 350),
      'protein': (recipe['protein'] is num) ? (recipe['protein'] as num).round() : 25,
      'carbs': (recipe['carbs'] is num) ? (recipe['carbs'] as num).round() : 25,
      'fat': (recipe['fat'] is num) ? (recipe['fat'] as num).round() : 10,
      'time': recipe['time'] ?? recipe['cooking_time_min'] ?? 20,
      if (recipe['instructions'] != null) 'instructions': recipe['instructions'],
      if (recipe['steps'] != null) 'steps': recipe['steps'],
      if (recipe['ingredients'] != null) 'ingredients': recipe['ingredients'],
      if (recipe['image'] != null) 'image': recipe['image'],
      'savedAt': DateTime.now().toIso8601String(),
    };
  }

  Future<bool> toggleFavorite(Map<String, dynamic> recipe) async {
    await ensureLoaded();
    final key = _recipeKey(recipe);
    final idx = _favorites.indexWhere((r) => _recipeKey(r) == key);
    bool added;
    if (idx != -1) {
      _favorites.removeAt(idx);
      added = false;
    } else {
      _favorites.insert(0, _normalizeRecipe(recipe));
      if (_favorites.length > 30) {
        _favorites = _favorites.take(30).toList();
      }
      added = true;
    }
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_favKey, jsonEncode(_favorites));
    } catch (_) {}
    return added;
  }

  Future<void> recordCooked(Map<String, dynamic> recipe) async {
    final title = (recipe['title'] ?? recipe['name'] ?? '').toString().trim();
    if (title.isEmpty) return;
    await ensureLoaded();
    final key = _recipeKey(recipe);
    _recentlyCooked.removeWhere((r) => _recipeKey(r) == key);
    _recentlyCooked.insert(0, _normalizeRecipe(recipe));
    if (_recentlyCooked.length > 15) {
      _recentlyCooked = _recentlyCooked.take(15).toList();
    }
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_recentCookedKey, jsonEncode(_recentlyCooked));
    } catch (_) {}
  }
}
