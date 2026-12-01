import 'package:ai_fridge/core/services/api_key_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('저장한 키는 앱을 다시 켜도 불러온다', () async {
    final first = ApiKeyStore();
    await first.load();
    expect(first.hasKey, isFalse);

    await first.save('  my-key  ');
    expect(first.key, 'my-key');
    expect(first.hasSavedKey, isTrue);

    // 앱을 다시 켠 것처럼 새 객체로 불러온다.
    final second = ApiKeyStore();
    await second.load();
    expect(second.key, 'my-key');
  });

  test('키를 지우면 저장된 키가 없어진다', () async {
    final store = ApiKeyStore();
    await store.save('my-key');
    await store.clear();

    expect(store.hasSavedKey, isFalse);
    expect(store.hasKey, isFalse);

    final reloaded = ApiKeyStore();
    await reloaded.load();
    expect(reloaded.hasKey, isFalse);
  });
}
