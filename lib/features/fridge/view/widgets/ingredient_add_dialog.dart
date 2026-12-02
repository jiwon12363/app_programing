import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../model/food_category.dart';
import '../../model/ingredient.dart';
import '../../model/storage.dart';
import '../../service/shelf_life_service.dart';

/// 추가 창에서 만든 식재료와, 유통기한을 AI가 계산했는지 여부.
class IngredientAddResult {
  const IngredientAddResult({
    required this.ingredient,
    required this.estimated,
  });

  /// The new ingredient to put in the fridge.
  final Ingredient ingredient;

  /// Whether the AI decided the unit, category and days left. False means the
  /// defaults were used because the AI was not available or failed.
  final bool estimated;
}

/// Opens a dialog to add an ingredient by hand.
///
/// The unit, category and days left are not typed in. When the user taps add,
/// the AI decides them from the name and the storage method. Returns null
/// when cancelled.
Future<IngredientAddResult?> showIngredientAddDialog(BuildContext context) {
  return showDialog<IngredientAddResult>(
    context: context,
    builder: (_) => const _IngredientAddDialog(),
  );
}

class _IngredientAddDialog extends StatefulWidget {
  const _IngredientAddDialog();

  @override
  State<_IngredientAddDialog> createState() => _IngredientAddDialogState();
}

class _IngredientAddDialogState extends State<_IngredientAddDialog> {
  /// AI가 정하지 못했을 때 쓰는 기본값.
  static const _fallbackDays = 7;
  static const _fallbackUnit = '개';

  final _name = TextEditingController();
  final _quantity = TextEditingController(text: '1');
  String _storage = Storage.refrigerated;
  bool _busy = false;
  String? _nameError;

  @override
  void dispose() {
    _name.dispose();
    _quantity.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _nameError = '식재료 이름을 입력해 주세요');
      return;
    }

    final service = context.read<ShelfLifeService>();
    final navigator = Navigator.of(context);
    var days = _fallbackDays;
    var unit = _fallbackUnit;
    var category = FoodCategory.etc;
    var estimated = false;

    if (service.canEstimate) {
      setState(() {
        _busy = true;
        _nameError = null;
      });
      try {
        final guess = await service.describe(name: name, storage: _storage);
        days = guess.expiryDays;
        unit = guess.unit;
        category = guess.category;
        estimated = true;
      } on Exception {
        // 계산하지 못하면 기본값으로 넣고, 화면에서 알려 준다.
      }
      if (!mounted) return;
    }

    navigator.pop(
      IngredientAddResult(
        estimated: estimated,
        ingredient: Ingredient(
          name: name,
          // 0개나 음수, 터무니없이 큰 값이 들어가지 않게 범위를 맞춘다.
          quantity: (int.tryParse(_quantity.text) ?? 1).clamp(1, 9999),
          unit: unit,
          expiryDays: days,
          storage: _storage,
          category: category,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return AlertDialog(
      title: const Text('식재료 수동 추가'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _name,
              enabled: !_busy,
              decoration: InputDecoration(
                labelText: '이름',
                errorText: _nameError,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _quantity,
              enabled: !_busy,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: '수량'),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              initialValue: _storage,
              decoration: const InputDecoration(labelText: '보관 방식'),
              items: [
                for (final s in Storage.all)
                  DropdownMenuItem(
                    value: s,
                    child: Text('${Storage.emojiOf(s)} $s'),
                  ),
              ],
              onChanged: _busy
                  ? null
                  : (v) => setState(() => _storage = v ?? _storage),
            ),
            const SizedBox(height: 12),
            Text(
              _busy
                  ? 'AI가 단위, 분류, 유통기한을 정하고 있어요...'
                  : '단위, 분류, 유통기한은 추가하면 AI가 이름과 보관 방식을 보고 자동으로 정해요.',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('취소'),
        ),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: _busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('추가'),
        ),
      ],
    );
  }
}
