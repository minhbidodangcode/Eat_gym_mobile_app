class Recipe {
  final String name;
  final List<String> ingredients;
  final List<String> steps;
  final int? durationMinutes;
  final int? kcal;
  final int? protein;
  final int? carbs;
  final int? fat;

  Recipe({
    required this.name,
    required this.ingredients,
    required this.steps,
    this.durationMinutes,
    this.kcal,
    this.protein,
    this.carbs,
    this.fat,
  });

  Map<String, dynamic> toJson() {
    return {
      'name': name,
      'ingredients': ingredients,
      'steps': steps,
      'durationMinutes': durationMinutes,
      if (kcal != null) 'kcal': kcal,
      if (protein != null) 'protein': protein,
      if (carbs != null) 'carbs': carbs,
      if (fat != null) 'fat': fat,
    };
  }

  factory Recipe.fromJson(Map<String, dynamic> json) {
    return Recipe(
      name: json['name'] as String,
      ingredients: List<String>.from(json['ingredients'] as List),
      steps: List<String>.from(json['steps'] as List),
      durationMinutes: json['durationMinutes'] as int?,
      kcal: (json['kcal'] as num?)?.round(),
      protein: (json['protein'] as num?)?.round(),
      carbs: (json['carbs'] as num?)?.round(),
      fat: (json['fat'] as num?)?.round(),
    );
  }

  @override
  String toString() {
    return 'Recipe(name: $name, duration: ${durationMinutes ?? "N/A"}m, ingredients: ${ingredients.length} items)';
  }
}
