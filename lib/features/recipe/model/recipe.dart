/// A recipe suggested by the AI.
class Recipe {
  const Recipe({
    required this.title,
    required this.emoji,
    required this.minutes,
    required this.difficulty,
    required this.ingredients,
    required this.steps,
  });

  /// Reads a recipe from the JSON the AI answers with.
  factory Recipe.fromJson(Map<String, dynamic> json) {
    List<String> toStrings(Object? value) =>
        value is List ? [for (final e in value) '$e'.trim()] : const [];

    final minutes = json['minutes'];
    return Recipe(
      title: (json['title'] ?? '').toString().trim(),
      emoji: (json['emoji'] ?? '🍽️').toString().trim(),
      minutes: minutes is num
          ? minutes.round()
          : int.tryParse('$minutes') ?? 20,
      difficulty: (json['difficulty'] ?? '보통').toString().trim(),
      ingredients: toStrings(json['ingredients']),
      steps: toStrings(json['steps']),
    );
  }

  /// Name of the dish.
  final String title;

  /// One emoji that represents the dish.
  final String emoji;

  /// Cooking time in minutes for one serving.
  final int minutes;

  /// 쉬움, 보통 or 어려움.
  final String difficulty;

  /// Ingredients and seasonings the dish needs.
  final List<String> ingredients;

  /// Cooking steps in order.
  final List<String> steps;
}
