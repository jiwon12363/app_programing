import 'dart:convert';

import 'package:ai_fridge/features/fridge/model/ingredient.dart';
import 'package:ai_fridge/features/fridge/model/storage.dart';
import 'package:ai_fridge/features/fridge/service/shelf_life_service.dart';
import 'package:ai_fridge/features/scan/service/gemini_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  shelfLifeTests();

  group('Storage.normalize', () {
    test('냉장, 냉동, 상온은 그대로 두고 예전 이름 실온은 상온으로 바꾼다', () {
      expect(Storage.normalize('냉장'), Storage.refrigerated);
      expect(Storage.normalize('냉동'), Storage.frozen);
      expect(Storage.normalize('상온'), Storage.pantry);
      expect(Storage.normalize('실온'), Storage.pantry);
    });

    test('비었거나 모르는 값은 냉장으로 본다', () {
      expect(Storage.normalize(null), Storage.refrigerated);
      expect(Storage.normalize(''), Storage.refrigerated);
      expect(Storage.normalize('창고'), Storage.refrigerated);
    });
  });

  group('Ingredient 보관 방식', () {
    test('JSON에서 보관 방식을 읽고, 없으면 냉장이다', () {
      final pantry = Ingredient.fromJson({
        'name': '신라면',
        'quantity': 5,
        'unit': '개',
        'storage': '상온',
        'expiry_days': 180,
      });
      final noStorage = Ingredient.fromJson({'name': '우유'});

      expect(pantry.storage, Storage.pantry);
      expect(noStorage.storage, Storage.refrigerated);
      expect(pantry.toJson()['storage'], '상온');
    });
  });

  test('Gemini 답변의 보관 방식과 유통기한이 재료에 담긴다', () async {
    final client = MockClient(
      (_) async => http.Response.bytes(
        utf8.encode(
          jsonEncode({
            'candidates': [
              {
                'content': {
                  'parts': [
                    {
                      'text': jsonEncode({
                        'items': [
                          {
                            'name': '신라면',
                            'quantity': 5,
                            'unit': '개',
                            'storage': '상온',
                            'expiry_days': 180,
                            'category': '가공식품',
                          },
                          {
                            'name': '냉동만두',
                            'quantity': 1,
                            'unit': '봉',
                            'storage': '냉동',
                            'expiry_days': 90,
                            'category': '가공식품',
                          },
                          {
                            'name': '우유',
                            'quantity': 1,
                            'unit': '팩',
                            'storage': '냉장',
                            'expiry_days': 7,
                            'category': '유제품',
                          },
                        ],
                      }),
                    },
                  ],
                },
              },
            ],
          }),
        ),
        200,
      ),
    );

    final items = await GeminiService(
      apiKey: 'k',
      client: client,
    ).parseReceipt('신라면 냉동만두 우유');

    expect(items.map((e) => e.storage), [
      Storage.pantry,
      Storage.frozen,
      Storage.refrigerated,
    ]);
    expect(items.first.expiryDays, 180);
  });

  test('영수증 지시문이 보관 방식을 요구한다', () {
    expect(GeminiService.systemPrompt, contains('"storage"'));
    expect(GeminiService.systemPrompt, contains('냉장, 냉동, 상온'));
  });
}

void shelfLifeTests() {
  http.Response answer(String text) => http.Response.bytes(
    utf8.encode(
      jsonEncode({
        'candidates': [
          {
            'content': {
              'parts': [
                {'text': text},
              ],
            },
          },
        ],
      }),
    ),
    200,
  );

  group('ShelfLifeService', () {
    test('describe: 단위, 분류, 유통기한을 한 번에 돌려받는다', () async {
      String? sentText;
      final client = MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        sentText = body['contents'][0]['parts'][0]['text'] as String;
        return answer('{"unit":"팩","category":"육류","expiry_days":3}');
      });

      final guess = await ShelfLifeService(
        apiKey: 'k',
        client: client,
      ).describe(name: '삼겹살', storage: Storage.refrigerated);

      expect(guess.unit, '팩');
      expect(guess.category, '육류');
      expect(guess.expiryDays, 3);
      expect(sentText, contains('삼겹살'));
      expect(sentText, contains('냉장'));
    });

    test('describe: 엉뚱한 분류는 기타로, 빈 단위는 개로 정리한다', () async {
      final client = MockClient(
        (_) async =>
            answer('{"unit":" ","category":"외계식품","expiry_days":9999}'),
      );

      final guess = await ShelfLifeService(
        apiKey: 'k',
        client: client,
      ).describe(name: '이상한것', storage: Storage.pantry);

      expect(guess.unit, '개');
      expect(guess.category, '기타');
      expect(guess.expiryDays, 3650);
    });

    test('describe: 지시문이 분류 목록을 담고 있다', () {
      expect(ShelfLifeService.detailsPrompt, contains('채소, 과일, 육류'));
      expect(ShelfLifeService.detailsPrompt, contains('식재료 정보 도우미'));
    });

    test('이름과 보관 방식을 보내고 일수를 돌려받는다', () async {
      String? sentText;
      final client = MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        sentText = body['contents'][0]['parts'][0]['text'] as String;
        return answer('{"expiry_days": 90}');
      });

      final days = await ShelfLifeService(
        apiKey: 'k',
        client: client,
      ).estimate(name: '삼겹살', storage: Storage.frozen);

      expect(days, 90);
      expect(sentText, contains('삼겹살'));
      expect(sentText, contains('냉동'));
    });

    test('터무니없는 값은 범위 안으로 맞춘다', () async {
      final client = MockClient((_) async => answer('{"expiry_days": -5}'));
      final service = ShelfLifeService(apiKey: 'k', client: client);

      expect(await service.estimate(name: '우유', storage: '냉장'), 0);
    });

    test('숫자가 아닌 답변이면 알아듣기 쉬운 문구를 던진다', () async {
      final client = MockClient((_) async => answer('{"expiry_days": "몰라"}'));

      await expectLater(
        ShelfLifeService(
          apiKey: 'k',
          client: client,
        ).estimate(name: '우유', storage: '냉장'),
        throwsA(isA<GeminiException>()),
      );
    });
  });
}
