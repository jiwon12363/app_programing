import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../../core/services/gemini_client.dart';
import '../model/food_category.dart';

/// Asks Gemini how long an ingredient keeps in a given storage method.
class ShelfLifeService {
  ShelfLifeService({
    String? apiKey,
    String Function()? keyProvider,
    http.Client? client,
  }) : _gemini = GeminiClient(
         apiKey: apiKey,
         keyProvider: keyProvider,
         client: client,
       );

  final GeminiClient _gemini;

  /// Whether an API key is available, so [estimate] can work.
  bool get canEstimate => _gemini.hasApiKey;

  static const systemPrompt = '''
너는 식재료 보관 전문가다. 식재료 이름과 보관 방식(냉장, 냉동, 상온)이 주어지면, 구매 직후부터 그 방식으로 보관했을 때 일반적으로 먹을 수 있는 기간을 일 단위 정수로 추정한다.

[출력 형식]
반드시 아래 JSON 객체 하나만 출력한다. 설명, 마크다운, 코드블록은 절대 포함하지 않는다.
{"expiry_days":정수}

[규칙]
1. 같은 식재료라도 보관 방식에 따라 기간이 크게 다르다. 냉동은 냉장보다 훨씬 길게, 상온은 식재료 특성에 맞게 추정한다.
2. 상온에 두면 금방 상하는 식재료(생고기, 생선 등)를 상온으로 보관한다면 아주 짧게(0~1일) 답한다.
3. 안전 쪽으로 보수적으로 추정한다.
''';

  static String get detailsPrompt =>
      '''
너는 식재료 정보 도우미다. 식재료 이름과 보관 방식(냉장, 냉동, 상온)이 주어지면, 그 식재료의 단위, 분류, 남은 유통기한을 정한다.

[출력 형식]
반드시 아래 JSON 객체 하나만 출력한다. 설명, 마크다운, 코드블록은 절대 포함하지 않는다.
{"unit":"단위","category":"분류","expiry_days":정수}

[규칙]
1. unit은 그 식재료를 살 때 가장 흔한 단위 한 개를 쓴다. (예: 개, 봉, 팩, 단, 병, 캔, 마리, 모, 판, 송이)
2. category는 반드시 다음 중 하나만 쓴다: ${FoodCategory.all.join(", ")}. 애매하면 ${FoodCategory.etc}.
3. expiry_days는 구매 직후부터 주어진 보관 방식으로 보관했을 때 일반적으로 먹을 수 있는 기간을 일 단위 정수로 추정한다. 냉동은 냉장보다 훨씬 길게, 상온에 두면 금방 상하는 식재료(생고기, 생선 등)는 아주 짧게(0~1일) 답한다. 안전 쪽으로 보수적으로 추정한다.
''';

  /// Asks the AI for the unit, category and days left of [name] stored as
  /// [storage].
  ///
  /// Throws [GeminiException] when the AI cannot answer.
  Future<IngredientGuess> describe({
    required String name,
    required String storage,
  }) async {
    final content = await _gemini.generateJson(
      systemPrompt: detailsPrompt,
      userParts: [
        {'text': '식재료: $name\n보관 방식: $storage'},
      ],
    );
    try {
      final parsed = jsonDecode(content) as Map<String, dynamic>;
      final raw = parsed['expiry_days'];
      final days = raw is num ? raw.round() : int.parse('$raw');
      final unit = (parsed['unit'] ?? '').toString().trim();
      return IngredientGuess(
        unit: unit.isEmpty ? '개' : unit,
        category: FoodCategory.normalize(parsed['category']?.toString()),
        expiryDays: days.clamp(0, 3650),
      );
    } catch (_) {
      throw GeminiException('AI 답변을 읽지 못했어요. 다시 시도해 주세요.');
    }
  }

  /// Returns the estimated days [name] keeps when stored as [storage].
  ///
  /// Throws [GeminiException] when the AI cannot answer.
  Future<int> estimate({required String name, required String storage}) async {
    final content = await _gemini.generateJson(
      systemPrompt: systemPrompt,
      userParts: [
        {'text': '식재료: $name\n보관 방식: $storage'},
      ],
    );
    try {
      final parsed = jsonDecode(content);
      final raw = parsed is Map ? parsed['expiry_days'] : parsed;
      final days = raw is num ? raw.round() : int.parse('$raw');
      return days.clamp(0, 3650);
    } catch (_) {
      throw GeminiException('AI 답변을 읽지 못했어요. 다시 시도해 주세요.');
    }
  }
}

/// AI가 식재료 이름과 보관 방식을 보고 정한 단위, 분류, 남은 유통기한.
class IngredientGuess {
  const IngredientGuess({
    required this.unit,
    required this.category,
    required this.expiryDays,
  });

  /// Unit people usually buy it in, such as 개, 봉 or 팩.
  final String unit;

  /// One of the food categories.
  final String category;

  /// Days it keeps for the given storage method.
  final int expiryDays;
}
