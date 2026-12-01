import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'core/services/api_key_store.dart';
import 'core/theme/app_theme.dart';
import 'features/fridge/repository/firestore_fridge_repository.dart';
import 'features/fridge/repository/fridge_repository.dart';
import 'features/fridge/service/shelf_life_service.dart';
import 'features/fridge/viewmodel/fridge_viewmodel.dart';
import 'features/main/view/main_screen.dart';
import 'features/main/viewmodel/main_viewmodel.dart';
import 'features/recipe/service/recipe_service.dart';
import 'features/recipe/viewmodel/recipe_viewmodel.dart';
import 'features/scan/service/gemini_service.dart';

/// 앱 루트 위젯. 전역 Provider 등록과 MaterialApp 설정을 담당한다.
///
/// [fridgeRepository], [recipeService], [geminiService]를 넘기면 그것을 쓴다.
/// 테스트에서 가짜 저장소와 가짜 AI로 앱 전체 흐름을 돌려 볼 때 사용한다.
class FridgeApp extends StatelessWidget {
  const FridgeApp({
    super.key,
    required this.apiKeyStore,
    this.fridgeRepository,
    this.recipeService,
    this.geminiService,
    this.shelfLifeService,
  });

  /// The Gemini API key typed into the app, shared by every AI feature.
  final ApiKeyStore apiKeyStore;

  /// Where ingredients are stored. Defaults to Cloud Firestore.
  final FridgeRepository? fridgeRepository;

  /// Makes recipes with the AI. Defaults to the real Gemini service.
  final RecipeService? recipeService;

  /// Reads receipts with the AI. Defaults to the real Gemini service.
  final GeminiService? geminiService;

  /// Estimates days left for a storage method. Defaults to the real service.
  final ShelfLifeService? shelfLifeService;

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: apiKeyStore),
        Provider<GeminiService>(
          create: (_) =>
              geminiService ??
              GeminiService(keyProvider: () => apiKeyStore.key),
        ),
        Provider<ShelfLifeService>(
          create: (_) =>
              shelfLifeService ??
              ShelfLifeService(keyProvider: () => apiKeyStore.key),
        ),
        ChangeNotifierProvider(create: (_) => MainViewModel()),
        ChangeNotifierProvider(
          create: (_) =>
              FridgeViewModel(fridgeRepository ?? FirestoreFridgeRepository()),
        ),
        ChangeNotifierProvider(
          create: (_) => RecipeViewModel(
            recipeService ?? RecipeService(keyProvider: () => apiKeyStore.key),
          ),
        ),
        // TODO: ScanViewModel 등록
      ],
      child: MaterialApp(
        title: 'AI 냉장고 파먹기',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light,
        darkTheme: AppTheme.dark,
        themeMode: ThemeMode.system,
        home: const MainScreen(),
      ),
    );
  }
}
