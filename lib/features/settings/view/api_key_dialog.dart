import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/services/api_key_store.dart';

/// Shows a dialog where the user pastes the Gemini API key.
Future<void> showApiKeyDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (_) => const _ApiKeyDialog(),
  );
}

class _ApiKeyDialog extends StatefulWidget {
  const _ApiKeyDialog();

  @override
  State<_ApiKeyDialog> createState() => _ApiKeyDialogState();
}

class _ApiKeyDialogState extends State<_ApiKeyDialog> {
  final _controller = TextEditingController();
  bool _hidden = true;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final store = context.read<ApiKeyStore>();
    final navigator = Navigator.of(context);
    await store.save(_controller.text);
    navigator.pop();
  }

  Future<void> _clear() async {
    final store = context.read<ApiKeyStore>();
    final navigator = Navigator.of(context);
    await store.clear();
    navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<ApiKeyStore>();
    final theme = Theme.of(context);

    return AlertDialog(
      title: const Text('AI 키 설정'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Gemini API 키를 붙여 넣어 주세요.\n'
              '키는 이 기기의 브라우저에만 저장되고 서버로 보내지 않아요.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _controller,
              obscureText: _hidden,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(
                labelText: 'API 키',
                suffixIcon: IconButton(
                  tooltip: _hidden ? '보기' : '숨기기',
                  icon: Icon(_hidden ? Icons.visibility : Icons.visibility_off),
                  onPressed: () => setState(() => _hidden = !_hidden),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              store.hasSavedKey
                  ? '✅ 이 기기에 저장된 키가 있어요.'
                  : store.hasKey
                  ? '앱 실행 때 받은 키를 쓰는 중이에요.'
                  : '아직 키가 없어요.',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
      actions: [
        if (store.hasSavedKey)
          TextButton(onPressed: _clear, child: const Text('키 삭제')),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('닫기'),
        ),
        FilledButton(onPressed: _save, child: const Text('저장')),
      ],
    );
  }
}
