import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../model/ingredient.dart';
import '../../model/storage.dart';
import '../../service/shelf_life_service.dart';

/// 수정 창에서 사용자가 정한 보관 방식과 남은 유통기한.
class IngredientEdit {
  const IngredientEdit({required this.storage, required this.expiryDays});

  /// New storage method, one of [Storage.all].
  final String storage;

  /// New days left until the ingredient goes bad.
  final int expiryDays;
}

/// Opens a dialog to change the storage method and days left of [item].
///
/// When the storage method changes, the AI estimates the days left again for
/// the new method and fills it in. The user can still type another number.
/// Returns null when the user cancels.
Future<IngredientEdit?> showIngredientEditDialog(
  BuildContext context,
  Ingredient item,
) {
  return showDialog<IngredientEdit>(
    context: context,
    builder: (_) => _IngredientEditDialog(item: item),
  );
}

class _IngredientEditDialog extends StatefulWidget {
  const _IngredientEditDialog({required this.item});

  final Ingredient item;

  @override
  State<_IngredientEditDialog> createState() => _IngredientEditDialogState();
}

class _IngredientEditDialogState extends State<_IngredientEditDialog> {
  late String _storage = Storage.normalize(widget.item.storage);
  late final TextEditingController _days = TextEditingController(
    text: '${widget.item.expiryDays}',
  );
  bool _estimating = false;
  String? _note;

  /// 보관 방식을 연달아 바꿨을 때 늦게 온 옛 답변이 덮어쓰지 않게 구분한다.
  int _requestId = 0;

  @override
  void dispose() {
    _days.dispose();
    super.dispose();
  }

  Future<void> _changeStorage(String storage) async {
    if (storage == _storage) return;
    final requestId = ++_requestId;
    setState(() {
      _storage = storage;
      _note = null;
    });

    // 처음 상태로 돌아오면 AI를 부르지 않고 원래 값을 되살린다.
    if (storage == Storage.normalize(widget.item.storage)) {
      setState(() {
        _days.text = '${widget.item.expiryDays}';
        _estimating = false;
      });
      return;
    }

    final service = context.read<ShelfLifeService>();
    if (!service.canEstimate) {
      setState(() {
        _estimating = false;
        _note = 'AI 키가 없어서 자동 계산을 못 해요. 유통기한을 직접 입력해 주세요.';
      });
      return;
    }

    setState(() => _estimating = true);
    try {
      final days = await service.estimate(
        name: widget.item.name,
        storage: storage,
      );
      if (!mounted || requestId != _requestId) return;
      setState(() {
        _days.text = '$days';
        _estimating = false;
        _note = 'AI가 $storage 보관 기준으로 약 $days일로 추정했어요. 다르면 고쳐 주세요.';
      });
    } on Exception {
      if (!mounted || requestId != _requestId) return;
      setState(() {
        _estimating = false;
        _note = '자동 계산에 실패했어요. 유통기한을 직접 입력해 주세요.';
      });
    }
  }

  void _save() {
    final days = (int.tryParse(_days.text.trim()) ?? widget.item.expiryDays)
        .clamp(0, 3650);
    Navigator.of(context)
        .pop(IngredientEdit(storage: _storage, expiryDays: days));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return AlertDialog(
      title: Text('${widget.item.emoji} ${widget.item.name} 수정'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('보관 방식', style: theme.textTheme.labelMedium),
            const SizedBox(height: 6),
            SegmentedButton<String>(
              showSelectedIcon: false,
              segments: [
                for (final s in Storage.all)
                  ButtonSegment(
                    value: s,
                    label: Text('${Storage.emojiOf(s)} $s'),
                  ),
              ],
              selected: {_storage},
              onSelectionChanged: _estimating
                  ? null
                  : (selection) => _changeStorage(selection.first),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _days,
              enabled: !_estimating,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: '남은 유통기한(일)',
                suffixIcon: _estimating
                    ? const Padding(
                        padding: EdgeInsets.all(12),
                        child: SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    : null,
              ),
            ),
            if (_estimating || _note != null) ...[
              const SizedBox(height: 8),
              Text(
                _estimating ? 'AI가 유통기한을 다시 계산하고 있어요...' : _note!,
                style: theme.textTheme.bodySmall,
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('취소'),
        ),
        FilledButton(
          onPressed: _estimating ? null : _save,
          child: const Text('저장'),
        ),
      ],
    );
  }
}
