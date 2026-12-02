import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../../core/services/gemini_client.dart';
import '../../fridge/model/ingredient.dart';
import '../model/receipt_image.dart';

export '../../../core/services/gemini_client.dart' show GeminiException;

/// Turns a receipt (text or photo) into fridge ingredients with Gemini.
class GeminiService {
  GeminiService({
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
너는 한국 마트 영수증(텍스트 또는 사진)에서 "식재료"만 추출하는 파서다.

[출력 형식]
반드시 아래 JSON 객체 하나만 출력한다. 설명, 마크다운, 코드블록은 절대 포함하지 않는다.
{"items":[{"name":"식재료명","quantity":정수,"unit":"단위","storage":"보관방식","expiry_days":정수,"category":"분류"}]}

[규칙]
1. 식재료(채소, 과일, 육류, 수산물, 유제품, 계란, 두부, 가공식품 등)만 포함한다. 봉투, 할인, 포인트, 세금, 합계, 비식품(세제, 휴지 등)은 제외한다.
2. name은 브랜드·용량·행사 표기를 제거한 일반적인 식재료명으로 정규화한다. (예: "CJ 햇반 210g*3" -> "햇반")
3. [중요] 수량이 명확하지 않은 식재료는 1봉, 1단, 1팩 등으로 유연하게 단위를 지정할 것. (예: 대파 -> 1단, 시금치 -> 1봉, 삼겹살 -> 1팩). 수량이 명확하면 그 값을 쓰고 개, 병, 캔, 마리, 모 등 적절한 단위를 쓴다.
4. quantity는 1 이상의 정수다.
5. storage는 반드시 다음 중 하나만 쓴다: 냉장, 냉동, 상온.
   - 냉장: 우유, 두부, 채소, 육류, 계란처럼 냉장고에 두는 것.
   - 냉동: 냉동식품(냉동만두, 냉동 닭가슴살, 아이스크림 등)처럼 냉동실에 두는 것.
   - 상온: 라면, 즉석밥(햇반), 통조림, 과자, 음료, 양념, 감자·양파·고구마처럼 실온에 두는 것.
   - 영수증이나 상품명에 '냉동'이 있으면 냉동으로 본다. 애매하면 냉장.
6. expiry_days는 구매일 기준으로 위에서 정한 storage에 맞는 일반적인 남은 유통기한을 일 단위 정수로 추정한다. 상온 가공식품(라면, 즉석밥, 통조림 등)은 몇 달 단위로 길게, 냉동은 몇 주~몇 달로 추정한다. (예: 냉장 우유 7, 냉장 두부 10, 냉장 상추 5, 냉장 계란 21)
7. 같은 식재료가 중복되면 수량을 합친다.
8. category는 반드시 다음 중 하나만 쓴다: 채소, 과일, 육류, 수산물, 유제품, 달걀·두부, 가공식품, 기타. 애매하면 기타.
9. 식재료가 없으면 {"items":[]}을 출력한다.
''';

  /// 영수증 원본 텍스트 -> Ingredient 리스트
  Future<List<Ingredient>> parseReceipt(String receiptText) => _parse([
    {'text': receiptText},
  ]);

  /// 영수증 사진 -> Ingredient 리스트.
  /// 별도의 OCR 없이 Gemini가 사진을 직접 읽고 식재료로 정리한다.
  Future<List<Ingredient>> parseReceiptImage(ReceiptImage image) => _parse([
    {
      'inlineData': {
        'mimeType': image.mimeType,
        'data': base64Encode(image.bytes),
      },
    },
    {'text': '이 영수증 사진에서 식재료를 추출해줘.'},
  ]);

  Future<List<Ingredient>> _parse(List<Map<String, Object>> userParts) async {
    final content = await _gemini.generateJson(
      systemPrompt: systemPrompt,
      userParts: userParts,
    );
    try {
      final parsed = jsonDecode(content);
      final list = (parsed is Map ? parsed['items'] : parsed) as List;
      return list
          .map((e) => Ingredient.fromJson(e as Map<String, dynamic>))
          .where((i) => i.name.isNotEmpty)
          .toList();
    } catch (_) {
      throw GeminiException('AI 답변을 읽지 못했어요. 다시 시도해 주세요.');
    }
  }
}
