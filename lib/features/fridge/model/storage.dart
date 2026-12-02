/// 식재료를 어디에 보관하는지. 값은 화면과 DB에 그대로 저장되는 한글 이름이다.
abstract final class Storage {
  /// 냉장실에 보관.
  static const refrigerated = '냉장';

  /// 냉동실에 보관.
  static const frozen = '냉동';

  /// 실온(상온)에 보관. 라면, 햇반, 통조림 같은 것.
  static const pantry = '상온';

  /// 선택지로 보여 주는 순서.
  static const all = [refrigerated, frozen, pantry];

  /// 이전에 저장된 '실온'이나 알 수 없는 값을 [all] 중 하나로 맞춘다.
  /// 비어 있거나 모르는 값은 냉장으로 본다.
  static String normalize(String? value) {
    final text = (value ?? '').trim();
    if (text == '실온') return pantry;
    return all.contains(text) ? text : refrigerated;
  }

  /// 보관 방식을 나타내는 이모지.
  static String emojiOf(String storage) => switch (storage) {
    frozen => '❄️',
    pantry => '🏠',
    _ => '🧊',
  };
}
