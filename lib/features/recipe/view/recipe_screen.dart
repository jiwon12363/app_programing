import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/widgets/food_background.dart';
import '../../fridge/model/ingredient.dart';
import '../../fridge/viewmodel/fridge_viewmodel.dart';
import '../../main/viewmodel/main_viewmodel.dart';
import '../model/recipe.dart';
import '../viewmodel/recipe_viewmodel.dart';

class RecipeScreen extends StatelessWidget {
  const RecipeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final fridge = context.watch<FridgeViewModel>();
    final recipeVm = context.watch<RecipeViewModel>();
    final items = fridge.items;
    final picked = fridge.selectedItems;
    final have = items.map((e) => e.name).toList();
    bool owns(String need) =>
        have.any((h) => h.contains(need) || need.contains(h));
    final urgent = items.where((e) => e.expiryDays <= 3).toList();

    return Scaffold(
      body: FoodBackground(
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: [
              Text(
                'AI 추천 레시피',
                textAlign: TextAlign.center,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 16),
              // 임박 재료 안내 배너
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(24),
                  gradient: LinearGradient(
                    colors: [scheme.primaryContainer, scheme.tertiaryContainer],
                  ),
                ),
                child: Row(
                  children: [
                    const Text('👩‍🍳', style: TextStyle(fontSize: 44)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            urgent.isEmpty
                                ? '오늘은 뭘 만들어 볼까요?'
                                : '곧 상할 재료부터 먹어요!',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                              color: scheme.onPrimaryContainer,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            urgent.isEmpty
                                ? '냉장고 속 재료로 만들 수 있는 요리예요'
                                : urgent
                                      .map((e) => '${e.emoji}${e.name}')
                                      .join('  '),
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: scheme.onPrimaryContainer,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              // 냉장고 전체 재료로 자동으로 받아 오는 추천
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '🍽️ 오늘의 추천 메뉴',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: '내 냉장고로 다시 추천받기',
                    icon: const Icon(Icons.refresh),
                    onPressed:
                        items.isEmpty ||
                            !recipeVm.canGenerate ||
                            recipeVm.todayStatus == RecipeStatus.loading
                        ? null
                        : () => recipeVm.generateToday(items),
                  ),
                ],
              ),
              _AiRecipes(
                status: items.isEmpty
                    ? RecipeStatus.idle
                    : recipeVm.todayStatus,
                recipes: recipeVm.todayRecipes,
                errorMessage: recipeVm.todayErrorMessage,
                loadingText: '내 냉장고 재료로 메뉴를 고르고 있어요...',
                idleText: !recipeVm.canGenerate
                    ? 'AI 키가 없어요. 내 냉장고 화면 위쪽 키 버튼(🔑)에서 입력해 주세요.'
                    : '냉장고에 재료를 넣으면 오늘의 추천 메뉴가 나와요.',
                owns: owns,
                onRetry: () => recipeVm.generateToday(items),
              ),
              const SizedBox(height: 24),
              Text(
                '🥕 재료를 골라서 만들기',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 12),
              _PickedIngredients(
                picked: picked,
                onRemove: fridge.toggleSelected,
                onPick: () => context.read<MainViewModel>().changeTab(0),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                ),
                onPressed:
                    items.isEmpty || recipeVm.status == RecipeStatus.loading
                    ? null
                    : () =>
                          recipeVm.generate(picked.isNotEmpty ? picked : items),
                icon: const Icon(Icons.auto_awesome),
                label: Text(
                  picked.isEmpty
                      ? 'AI 레시피 만들기 (냉장고 전체)'
                      : 'AI 레시피 만들기 (${picked.length}개 재료)',
                ),
              ),
              const SizedBox(height: 16),
              _AiRecipes(
                status: recipeVm.status,
                recipes: recipeVm.recipes,
                errorMessage: recipeVm.errorMessage,
                title: '✨ 고른 재료로 만든 레시피',
                loadingText: 'AI가 레시피를 만들고 있어요...',
                owns: owns,
                onRetry: () =>
                    recipeVm.generate(picked.isNotEmpty ? picked : items),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// AI가 만든 레시피 영역. 상태에 따라 로딩, 오류, 결과를 보여 준다.
class _AiRecipes extends StatelessWidget {
  const _AiRecipes({
    required this.status,
    required this.recipes,
    required this.errorMessage,
    required this.loadingText,
    required this.owns,
    required this.onRetry,
    this.title,
    this.idleText,
  });

  final RecipeStatus status;
  final List<Recipe> recipes;
  final String? errorMessage;

  /// Heading above the result cards, or null for no heading.
  final String? title;
  final String loadingText;

  /// Text shown before any request, or null to show nothing.
  final String? idleText;
  final bool Function(String) owns;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    switch (status) {
      case RecipeStatus.idle:
        final text = idleText;
        return text == null
            ? const SizedBox.shrink()
            : Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(text, style: theme.textTheme.bodySmall),
              );
      case RecipeStatus.loading:
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 10),
                  Text(loadingText),
                ],
              ),
            ),
            for (var i = 0; i < 3; i++) ...[
              const _SkeletonCard(),
              const SizedBox(height: 12),
            ],
          ],
        );
      case RecipeStatus.failure:
        return Card(
          margin: EdgeInsets.zero,
          color: scheme.errorContainer,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                Text(
                  errorMessage ?? '레시피를 만들지 못했어요.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: scheme.onErrorContainer),
                ),
                const SizedBox(height: 12),
                OutlinedButton(onPressed: onRetry, child: const Text('다시 시도')),
              ],
            ),
          ),
        );
      case RecipeStatus.success:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (title != null) ...[
              Text(
                title!,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 12),
            ],
            for (final r in recipes) ...[
              _AiRecipeCard(recipe: r, owns: owns),
              const SizedBox(height: 12),
            ],
          ],
        );
    }
  }
}

/// 로딩 중에 보이는 회색 자리표시 카드.
class _SkeletonCard extends StatelessWidget {
  const _SkeletonCard();

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.surfaceContainerHighest;
    Widget bar(double width) => Container(
      width: width,
      height: 12,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(6),
      ),
    );
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            const SizedBox(width: 14),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [bar(140), const SizedBox(height: 10), bar(90)],
            ),
          ],
        ),
      ),
    );
  }
}

/// AI가 만든 레시피 한 개. 누르면 조리 순서가 펼쳐진다.
class _AiRecipeCard extends StatelessWidget {
  const _AiRecipeCard({required this.recipe, required this.owns});

  final Recipe recipe;
  final bool Function(String) owns;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        shape: const Border(),
        collapsedShape: const Border(),
        tilePadding: const EdgeInsets.all(14),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        leading: Container(
          width: 56,
          height: 56,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            gradient: LinearGradient(
              colors: [scheme.primaryContainer, scheme.tertiaryContainer],
            ),
          ),
          child: Text(recipe.emoji, style: const TextStyle(fontSize: 30)),
        ),
        title: Text(
          recipe.title,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [
              Text(
                '⏱ ${recipe.minutes}분 · ${recipe.difficulty}',
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
        ),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [
              for (final n in recipe.ingredients)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: owns(n)
                        ? scheme.primaryContainer
                        : scheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(n, style: theme.textTheme.labelSmall),
                ),
            ],
          ),
          const SizedBox(height: 12),
          for (var i = 0; i < recipe.steps.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CircleAvatar(
                    radius: 11,
                    backgroundColor: scheme.primary,
                    child: Text(
                      '${i + 1}',
                      style: TextStyle(fontSize: 12, color: scheme.onPrimary),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(child: Text(recipe.steps[i])),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// 냉장고 탭에서 고른 재료를 칩으로 보여 주는 영역.
class _PickedIngredients extends StatelessWidget {
  const _PickedIngredients({
    required this.picked,
    required this.onRemove,
    required this.onPick,
  });

  final List<Ingredient> picked;
  final ValueChanged<Ingredient> onRemove;
  final VoidCallback onPick;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '오늘 쓸 재료',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed: onPick,
                  icon: const Icon(Icons.kitchen_outlined, size: 18),
                  label: Text(picked.isEmpty ? '냉장고에서 고르기' : '다시 고르기'),
                ),
              ],
            ),
            if (picked.isEmpty)
              Text(
                '냉장고 탭의 "재료 선택" 버튼으로 오늘 쓸 재료를 골라 보세요.',
                style: theme.textTheme.bodySmall,
              )
            else
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final item in picked)
                    InputChip(
                      label: Text('${item.emoji} ${item.name}'),
                      backgroundColor: scheme.primaryContainer,
                      onDeleted: () => onRemove(item),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
