import 'package:flutter/foundation.dart';

import '../../fridge/model/ingredient.dart';
import '../model/recipe.dart';
import '../service/recipe_service.dart';

/// Where a recipe request currently stands.
enum RecipeStatus { idle, loading, success, failure }

/// AI 레시피 두 묶음의 상태를 보관한다.
///
/// - 오늘의 추천 메뉴: 냉장고 재료 전체로 자동으로 받아 오는 추천.
/// - 고른 재료로 만든 레시피: 사용자가 재료를 골라 직접 요청한 결과.
class RecipeViewModel extends ChangeNotifier {
  RecipeViewModel(this._service);

  final RecipeService _service;

  /// Whether recipes can be requested, which needs an API key.
  bool get canGenerate => _service.hasApiKey;

  /// Current state of the recipes made from picked ingredients.
  RecipeStatus get status => _status;
  RecipeStatus _status = RecipeStatus.idle;

  /// Recipes from the last successful request for picked ingredients.
  List<Recipe> get recipes => List.unmodifiable(_recipes);
  List<Recipe> _recipes = [];

  /// Why the last request for picked ingredients failed, or null.
  String? get errorMessage => _errorMessage;
  String? _errorMessage;

  /// Current state of today's recommended menu.
  RecipeStatus get todayStatus => _todayStatus;
  RecipeStatus _todayStatus = RecipeStatus.idle;

  /// Today's recommended menu from the last successful request.
  List<Recipe> get todayRecipes => List.unmodifiable(_todayRecipes);
  List<Recipe> _todayRecipes = [];

  /// Why the last request for today's menu failed, or null.
  String? get todayErrorMessage => _todayErrorMessage;
  String? _todayErrorMessage;

  /// Asks the AI for recipes that use the picked [ingredients].
  Future<void> generate(List<Ingredient> ingredients) async {
    if (_status == RecipeStatus.loading) {
      return;
    }
    _status = RecipeStatus.loading;
    _errorMessage = null;
    notifyListeners();

    final result = await _fetch(ingredients);
    _status = result.status;
    _recipes = result.recipes;
    _errorMessage = result.error;
    notifyListeners();
  }

  /// Asks the AI for today's recommended menu using every fridge ingredient.
  Future<void> generateToday(List<Ingredient> ingredients) async {
    if (_todayStatus == RecipeStatus.loading) {
      return;
    }
    _todayStatus = RecipeStatus.loading;
    _todayErrorMessage = null;
    notifyListeners();

    final result = await _fetch(ingredients);
    _todayStatus = result.status;
    _todayRecipes = result.recipes;
    _todayErrorMessage = result.error;
    notifyListeners();
  }

  Future<({RecipeStatus status, List<Recipe> recipes, String? error})> _fetch(
    List<Ingredient> ingredients,
  ) async {
    try {
      final recipes = await _service.suggest(ingredients);
      if (recipes.isEmpty) {
        return (
          status: RecipeStatus.failure,
          recipes: const <Recipe>[],
          error: '이 재료로는 레시피를 만들지 못했어요. 재료를 바꿔 다시 시도해 보세요.',
        );
      }
      return (status: RecipeStatus.success, recipes: recipes, error: null);
    } on Exception catch (error) {
      return (
        status: RecipeStatus.failure,
        recipes: const <Recipe>[],
        error: error.toString().replaceFirst('GeminiException: ', ''),
      );
    }
  }
}
