import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/services/api_key_store.dart';
import '../../../core/widgets/food_background.dart';
import '../../main/viewmodel/main_viewmodel.dart';
import '../../recipe/model/recipe.dart';
import '../../settings/view/api_key_dialog.dart';
import '../../recipe/viewmodel/recipe_viewmodel.dart';
import '../model/food_category.dart';
import '../model/storage.dart';
import 'widgets/ingredient_add_dialog.dart';
import 'widgets/ingredient_edit_dialog.dart';
import '../model/ingredient.dart';
import '../viewmodel/fridge_viewmodel.dart';

class FridgeScreen extends StatefulWidget {
  const FridgeScreen({super.key});

  @override
  State<FridgeScreen> createState() => _FridgeScreenState();
}

class _FridgeScreenState extends State<FridgeScreen> {
  static const _all = '전체';
  String _filter = _all;

  /// Whether the home recipes were already requested once on this screen.
  bool _requestedHomeRecipes = false;

  Future<void> _showAddDialog() async {
    final result = await showIngredientAddDialog(context);
    if (result == null || !mounted) return;
    context.read<FridgeViewModel>().add(result.ingredient);
    if (!result.estimated) {
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(
            content: Text(
              'AI로 단위, 분류, 유통기한을 정하지 못해 기본값'
              '(${result.ingredient.unit}, ${result.ingredient.category}, '
              '${result.ingredient.expiryDays}일)으로 넣었어요. '
              '카드를 눌러 유통기한을 고칠 수 있어요.',
            ),
          ),
        );
    }
  }

  /// 카드를 눌러 보관 방식과 유통기한을 고친다.
  Future<void> _editItem(Ingredient item) async {
    final edit = await showIngredientEditDialog(context, item);
    if (edit == null || !mounted) return;
    context.read<FridgeViewModel>().update(
      item,
      storage: edit.storage,
      expiryDays: edit.expiryDays,
    );
  }

  void _delete(int index) {
    final fridge = context.read<FridgeViewModel>();
    final removed = fridge.removeAt(index);
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          // 최신 Flutter는 action이 있는 스낵바를 자동으로 닫지 않으므로 persist: false 필요
          persist: false,
          duration: const Duration(seconds: 3),
          content: Text('${removed.name}을(를) 삭제했어요'),
          action: SnackBarAction(
            label: '실행 취소',
            onPressed: () => fridge.insert(index, removed),
          ),
        ),
      );
  }

  /// 보관 방식 하나에 해당하는 재료 묶음. 해당하는 재료가 없으면 아무것도 그리지 않는다.
  Widget _storageSection({
    required String storage,
    required List<Ingredient> visible,
    required List<Ingredient> items,
    required FridgeViewModel fridge,
  }) {
    final list = [
      for (final e in visible)
        if (Storage.normalize(e.storage) == storage) e,
    ];
    if (list.isEmpty) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final isPantry = storage == Storage.pantry;
    final label = isPantry ? '상온 보관' : storage;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(height: isPantry ? 24 : 8),
        Text(
          '${Storage.emojiOf(storage)} $label ${list.length}',
          style:
              (isPantry
                      ? theme.textTheme.titleMedium
                      : theme.textTheme.titleSmall)
                  ?.copyWith(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        _grid(list, items, fridge),
      ],
    );
  }

  Widget _grid(
    List<Ingredient> list,
    List<Ingredient> items,
    FridgeViewModel fridge,
  ) {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: list.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        mainAxisExtent: 76,
      ),
      itemBuilder: (_, i) {
        final item = list[i];
        // 분류 필터나 보관 방식 구역 안에서도 전체 목록 기준 위치로 삭제한다.
        void onDelete() => _delete(items.indexOf(item));
        // 카드를 옆으로 밀어서도 소진(삭제) 처리할 수 있다.
        // 선택 모드에서는 실수로 지워지지 않도록 스와이프를 끈다.
        return Dismissible(
          key: ObjectKey(item),
          direction: fridge.isSelecting
              ? DismissDirection.none
              : DismissDirection.horizontal,
          onDismissed: (_) => onDelete(),
          background: const _SwipeBackground(Alignment.centerLeft),
          secondaryBackground: const _SwipeBackground(Alignment.centerRight),
          child: GestureDetector(
            onTap: fridge.isSelecting
                ? () => fridge.toggleSelected(item)
                : () => _editItem(item),
            child: _IngredientCard(
              item: item,
              selecting: fridge.isSelecting,
              selected: fridge.isSelected(item),
              onDelete: onDelete,
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.read<MainViewModel>();
    final fridge = context.watch<FridgeViewModel>();
    final recipeVm = context.watch<RecipeViewModel>();
    // 키를 새로 입력하거나 지우면 홈 추천도 다시 판단하도록 구독한다.
    context.watch<ApiKeyStore>();
    final items = fridge.items;
    // 다른 화면(영수증 분석 실패 등)이 직접 입력을 요청하면 추가 창을 연다.
    final main = context.watch<MainViewModel>();
    if (main.manualAddRequested) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        // 다시 그려지며 예약이 겹쳐도 창이 두 번 열리지 않게 한다.
        if (context.read<MainViewModel>().consumeManualAdd()) {
          _showAddDialog();
        }
      });
    }
    // 서버 저장에 실패했다면 한 번 알려 준다.
    final saveError = fridge.takeSaveError();
    if (saveError != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ScaffoldMessenger.of(context)
          ..clearSnackBars()
          ..showSnackBar(SnackBar(content: Text(saveError)));
      });
    }
    // 처음 냉장고가 불러와지면 현재 재료로 AI 추천을 한 번 받아 온다.
    if (!_requestedHomeRecipes &&
        !fridge.isLoading &&
        items.isNotEmpty &&
        recipeVm.canGenerate &&
        recipeVm.todayStatus == RecipeStatus.idle) {
      _requestedHomeRecipes = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          recipeVm.generateToday(items);
        }
      });
    }
    // 선택한 분류에 항목이 하나도 없어지면(삭제 등) 전체로 되돌린다.
    final filter = items.any((e) => e.category == _filter) ? _filter : _all;
    final visible = filter == _all
        ? items
        : items.where((e) => e.category == filter).toList();
    final theme = Theme.of(context);

    return Scaffold(
      body: FoodBackground(
        child: SafeArea(
          child: Column(
            children: [
              // 재료 선택 모드일 때만 위에 고정되는 안내 바
              if (fridge.isSelecting)
                _SelectionBar(
                  count: fridge.selectedItems.length,
                  onCancel: fridge.clearSelection,
                  onConfirm: () {
                    fridge.finishSelecting();
                    vm.changeTab(2);
                  },
                ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                  children: [
                    // 상단 타이틀 + 알림
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'AI 냉장고 파먹기',
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'AI 키 설정',
                          icon: const Icon(Icons.vpn_key_outlined),
                          onPressed: () => showApiKeyDialog(context),
                        ),
                        IconButton(
                          icon: const Icon(Icons.notifications_none),
                          onPressed: () {},
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    _ScanBanner(onScan: () => vm.changeTab(1)),
                    const SizedBox(height: 24),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '내 냉장고 현황',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        if (!fridge.isSelecting)
                          FilledButton.tonalIcon(
                            onPressed: items.isEmpty
                                ? null
                                : fridge.startSelecting,
                            icon: const Icon(Icons.checklist, size: 18),
                            label: const Text('재료 선택'),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final c in [_all, ...FoodCategory.all])
                            if (c == _all || items.any((e) => e.category == c))
                              Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: ChoiceChip(
                                  label: Text(
                                    c == _all
                                        ? '전체 ${items.length}'
                                        : '${FoodCategory.emojiOf(c)} $c '
                                              '${items.where((e) => e.category == c).length}',
                                  ),
                                  selected: _filter == c,
                                  onSelected: (_) =>
                                      setState(() => _filter = c),
                                ),
                              ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (items.isNotEmpty && !fridge.isSelecting)
                      Text(
                        '카드를 누르면 보관 방식과 유통기한을 고칠 수 있어요',
                        style: theme.textTheme.bodySmall,
                      ),
                    const SizedBox(height: 12),
                    if (fridge.isLoading)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 24),
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else if (fridge.loadError != null)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        child: Column(
                          children: [
                            Text(
                              fridge.loadError!,
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodyMedium,
                            ),
                            const SizedBox(height: 8),
                            OutlinedButton(
                              onPressed: fridge.load,
                              child: const Text('다시 불러오기'),
                            ),
                          ],
                        ),
                      )
                    else if (visible.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 24),
                        child: Center(
                          child: Text(
                            items.isEmpty
                                ? '냉장고가 비었어요.\n영수증을 스캔하거나 직접 추가해 보세요.'
                                : '이 분류에 식재료가 없어요',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ),
                    // 냉장과 냉동은 "내 냉장고 현황" 안에, 상온은 그 아래 따로 보여 준다.
                    if (!fridge.isLoading && fridge.loadError == null) ...[
                      for (final storage in Storage.all)
                        _storageSection(
                          storage: storage,
                          visible: visible,
                          items: items,
                          fridge: fridge,
                        ),
                    ],
                    const SizedBox(height: 12),
                    Align(
                      alignment: Alignment.centerRight,
                      child: FilledButton.tonalIcon(
                        onPressed: _showAddDialog,
                        icon: const Icon(Icons.add),
                        label: const Text('식재료 수동 추가'),
                      ),
                    ),
                    const SizedBox(height: 24),
                    Row(
                      children: [
                        Expanded(
                          child: InkWell(
                            onTap: () => vm.changeTab(2),
                            child: Row(
                              children: [
                                Text(
                                  '남은 재료로 AI 추천 레시피',
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const Icon(Icons.chevron_right),
                              ],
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
                    const SizedBox(height: 12),
                    _HomeRecipes(
                      viewModel: recipeVm,
                      items: items,
                      onOpen: () => vm.changeTab(2),
                      onRetry: () => recipeVm.generateToday(items),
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
}

/// 재료 선택 모드에서 위에 보이는 "N개 선택됨" 바.
class _SelectionBar extends StatelessWidget {
  const _SelectionBar({
    required this.count,
    required this.onCancel,
    required this.onConfirm,
  });

  final int count;
  final VoidCallback onCancel;
  final VoidCallback onConfirm;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
      decoration: BoxDecoration(
        color: scheme.primaryContainer,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '$count개 선택됨',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.bold,
                color: scheme.onPrimaryContainer,
              ),
            ),
          ),
          TextButton(onPressed: onCancel, child: const Text('취소')),
          FilledButton(
            onPressed: count == 0 ? null : onConfirm,
            child: const Text('AI 레시피 만들기'),
          ),
        ],
      ),
    );
  }
}

class _ScanBanner extends StatelessWidget {
  const _ScanBanner({required this.onScan});

  final VoidCallback onScan;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: LinearGradient(
          colors: [scheme.primaryContainer, scheme.tertiaryContainer],
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '영수증 한 장으로 끝내는\n냉장고 관리!',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: scheme.onPrimaryContainer,
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: onScan,
                  icon: const Icon(Icons.photo_camera_outlined),
                  label: const Text('영수증 스캔'),
                ),
              ],
            ),
          ),
          Icon(
            Icons.receipt_long,
            size: 64,
            color: scheme.onPrimaryContainer.withValues(alpha: 0.7),
          ),
        ],
      ),
    );
  }
}

/// 카드를 밀 때 뒤에 보이는 삭제 배경.
class _SwipeBackground extends StatelessWidget {
  const _SwipeBackground(this.alignment);

  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      alignment: alignment,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Icon(Icons.delete_outline, color: scheme.onErrorContainer),
    );
  }
}

class _IngredientCard extends StatelessWidget {
  const _IngredientCard({
    required this.item,
    required this.selecting,
    required this.selected,
    required this.onDelete,
  });

  final Ingredient item;

  /// Whether the fridge is in picking mode, which swaps the delete button
  /// for a check mark.
  final bool selecting;

  /// Whether [item] is picked for a recipe.
  final bool selected;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    // 임박도에 따라 색을 구분한다: 3일 이하 빨강, 7일 이하 주황, 그 외 초록
    final Color color = item.expiryDays <= 3
        ? Colors.red
        : item.expiryDays <= 7
        ? Colors.orange
        : Colors.green;
    final theme = Theme.of(context);

    return Container(
      padding: const EdgeInsets.only(left: 12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
        border: selected
            ? Border.all(color: theme.colorScheme.primary, width: 2.5)
            : Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Row(
        children: [
          Text(item.emoji, style: const TextStyle(fontSize: 26)),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${item.name} (${item.quantity}${item.unit})',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text.rich(
                  TextSpan(
                    text: '${item.storage} - ',
                    children: [
                      TextSpan(
                        text: 'D-${item.expiryDays}',
                        style: TextStyle(
                          color: color,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
          if (selecting)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Icon(
                selected ? Icons.check_circle : Icons.radio_button_unchecked,
                color: theme.colorScheme.primary,
              ),
            )
          else ...[
            if (item.expiryDays <= 3) Icon(Icons.error, size: 18, color: color),
            IconButton(
              tooltip: '삭제',
              visualDensity: VisualDensity.compact,
              iconSize: 18,
              icon: const Icon(Icons.close),
              onPressed: onDelete,
            ),
          ],
        ],
      ),
    );
  }
}

/// 홈 화면의 "남은 재료로 AI 추천 레시피" 영역.
/// 지금 냉장고 재료로 AI가 만든 레시피 중 앞의 2개를 보여 준다.
class _HomeRecipes extends StatelessWidget {
  const _HomeRecipes({
    required this.viewModel,
    required this.items,
    required this.onOpen,
    required this.onRetry,
  });

  final RecipeViewModel viewModel;
  final List<Ingredient> items;
  final VoidCallback onOpen;
  final VoidCallback onRetry;

  /// Picks three emojis for the card from the fridge items the recipe uses.
  List<String> _decoOf(Recipe recipe) {
    final emojis = <String>[
      for (final item in items)
        if (recipe.ingredients.any(
          (n) => n.contains(item.name) || item.name.contains(n),
        ))
          item.emoji,
    ];
    const fillers = ['✨', '🍴', '🌿'];
    return [...emojis, ...fillers].take(3).toList();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    if (items.isEmpty) {
      return Text(
        '냉장고에 재료를 넣으면 AI가 레시피를 추천해 줘요.',
        style: theme.textTheme.bodySmall,
      );
    }
    if (!viewModel.canGenerate) {
      return Text(
        'AI 키가 없어요. 위쪽 키 버튼(🔑)에서 입력해 주세요.',
        style: theme.textTheme.bodySmall,
      );
    }

    switch (viewModel.todayStatus) {
      case RecipeStatus.idle:
      case RecipeStatus.loading:
        return const Padding(
          padding: EdgeInsets.symmetric(vertical: 24),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              SizedBox(width: 10),
              Text('내 냉장고 재료로 레시피를 찾고 있어요...'),
            ],
          ),
        );
      case RecipeStatus.failure:
        return Column(
          children: [
            Text(
              viewModel.todayErrorMessage ?? '레시피를 불러오지 못했어요.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall,
            ),
            TextButton(onPressed: onRetry, child: const Text('다시 시도')),
          ],
        );
      case RecipeStatus.success:
        final recipes = viewModel.todayRecipes.take(2).toList();
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < 2; i++) ...[
              if (i > 0) const SizedBox(width: 10),
              Expanded(
                child: i < recipes.length
                    ? GestureDetector(
                        onTap: onOpen,
                        child: _RecipePreviewCard(
                          title: recipes[i].title,
                          emoji: recipes[i].emoji,
                          deco: _decoOf(recipes[i]),
                          ingredients: recipes[i].ingredients.take(3).toList(),
                          time: '${recipes[i].minutes}분',
                          level: recipes[i].difficulty,
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
            ],
          ],
        );
    }
  }
}

class _RecipePreviewCard extends StatelessWidget {
  const _RecipePreviewCard({
    required this.title,
    required this.emoji,
    required this.deco,
    required this.ingredients,
    required this.time,
    required this.level,
  });

  final String title;
  final String emoji;
  final List<String> deco; // 배경에 흩뿌릴 재료 이모지 3개
  final List<String> ingredients;
  final String time;
  final String level;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final theme = Theme.of(context);

    Widget badge(IconData icon, String text) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: scheme.primary),
        const SizedBox(width: 3),
        Text(text, style: theme.textTheme.bodySmall),
      ],
    );

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            height: 100,
            width: double.infinity,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [scheme.primaryContainer, scheme.tertiaryContainer],
              ),
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Positioned(
                  left: 12,
                  top: 8,
                  child: Transform.rotate(
                    angle: -0.3,
                    child: Opacity(
                      opacity: 0.5,
                      child: Text(
                        deco[0],
                        style: const TextStyle(fontSize: 22),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  right: 14,
                  top: 12,
                  child: Transform.rotate(
                    angle: 0.35,
                    child: Opacity(
                      opacity: 0.5,
                      child: Text(
                        deco[1],
                        style: const TextStyle(fontSize: 20),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  right: 24,
                  bottom: 6,
                  child: Transform.rotate(
                    angle: -0.2,
                    child: Opacity(
                      opacity: 0.5,
                      child: Text(
                        deco[2],
                        style: const TextStyle(fontSize: 18),
                      ),
                    ),
                  ),
                ),
                Text(emoji, style: const TextStyle(fontSize: 52)),
                Positioned(
                  left: 8,
                  bottom: 8,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.surface.withValues(alpha: 0.85),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      '✨ AI 추천',
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: [
                    for (final i in ingredients)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: scheme.primaryContainer.withValues(alpha: 0.6),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(i, style: theme.textTheme.labelSmall),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    badge(Icons.schedule, time),
                    const SizedBox(width: 10),
                    badge(Icons.local_fire_department_outlined, level),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
