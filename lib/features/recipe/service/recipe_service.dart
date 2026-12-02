import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../../core/services/gemini_client.dart';
import '../../fridge/model/ingredient.dart';
import '../model/recipe.dart';

/// Suggests recipes for the ingredients in the fridge with Gemini.
class RecipeService {
  RecipeService({
    String? apiKey,
    String Function()? keyProvider,
    http.Client? client,
  }) : _gemini = GeminiClient(
         apiKey: apiKey,
         keyProvider: keyProvider,
         client: client,
       );

  final GeminiClient _gemini;

  /// Whether an API key was provided at launch.
  bool get hasApiKey => _gemini.hasApiKey;

  static const systemPrompt = '''
너는 1인 가구를 위한 요리 도우미다. 사용자가 가진 식재료로 만들 수 있는 레시피를 추천한다.

[출력 형식]
반드시 아래 JSON 객체 하나만 출력한다. 설명, 마크다운, 코드블록은 절대 포함하지 않는다.
{"recipes":[{"title":"요리명","emoji":"이모지 1개","minutes":정수,"difficulty":"쉬움","ingredients":["재료"],"steps":["조리 단계"]}]}

[규칙]
1. 정확히 3개를 추천한다. 서로 다른 종류의 요리로 한다.
2. 유통기한(expiry_days)이 적게 남은 재료를 우선 사용한다.
3. 기본 양념(소금, 설탕, 후추, 간장, 고추장, 된장, 식용유, 참기름, 다진 마늘, 물)은 집에 있다고 가정한다. ingredients에는 사용자 재료와 필요한 양념만 쓴다.
4. 사용자가 가진 재료 외의 주재료는 쓰지 않는다.
5. steps는 3~8단계이고, 각 단계는 한 문장이다.
6. minutes는 1인분 기준 조리 시간(분)이다.
7. difficulty는 쉬움, 보통, 어려움 중 하나다.
8. 한국어로 쓴다.
''';

  /// Asks Gemini for recipes that use [ingredients].
  ///
  /// Throws [GeminiException] when the AI cannot answer.
  Future<List<Recipe>> suggest(List<Ingredient> ingredients) async {
    final list = [
      for (final i in ingredients)
        '- ${i.name} ${i.quantity}${i.unit} (유통기한 ${i.expiryDays}일 남음)',
    ].join('\n');

    final content = await _gemini.generateJson(
      systemPrompt: systemPrompt,
      userParts: [
        {'text': '내가 가진 식재료:\n$list'},
      ],
      temperature: 0.7,
    );

    try {
      final parsed = jsonDecode(content);
      final recipes = (parsed is Map ? parsed['recipes'] : parsed) as List;
      return recipes
          .map((e) => Recipe.fromJson(e as Map<String, dynamic>))
          .where((r) => r.title.isNotEmpty && r.steps.isNotEmpty)
          .toList();
    } catch (_) {
      throw GeminiException('AI 답변을 읽지 못했어요. 다시 시도해 주세요.');
    }
  }
}
