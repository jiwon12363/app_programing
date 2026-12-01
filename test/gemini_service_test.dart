import 'dart:convert';

import 'package:ai_fridge/features/scan/service/gemini_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

String _okBody() => jsonEncode({
  'candidates': [
    {
      'content': {
        'parts': [
          {
            'text': jsonEncode({
              'items': [
                {
                  'name': '우유',
                  'quantity': 1,
                  'unit': '팩',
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
});

void main() {
  test('바쁜 모델(503)이면 다음 모델로 넘어가 성공한다', () async {
    final models = <String>[];
    final client = MockClient((request) async {
      final model = request.url.pathSegments.last.split(':').first;
      models.add(model);
      if (models.length <= 2) {
        return http.Response('{"error":{"code":503}}', 503);
      }
      return http.Response.bytes(utf8.encode(_okBody()), 200);
    });

    final items = await GeminiService(
      apiKey: 'test-key',
      client: client,
    ).parseReceipt('서울우유 1L 2,800');

    expect(items.single.name, '우유');
    // 첫 모델에서 503을 두 번 받고, 두 번째 모델로 넘어갔다.
    expect(models.toSet().length, greaterThan(1));
  });

  test('403이면 다른 모델을 시도하지 않고 안내 문구를 던진다', () async {
    var calls = 0;
    final client = MockClient((request) async {
      calls++;
      return http.Response('{"error":{"code":403}}', 403);
    });

    await expectLater(
      GeminiService(apiKey: 'test-key', client: client).parseReceipt('x'),
      throwsA(
        isA<GeminiException>().having(
          (e) => e.message,
          'message',
          contains('권한 없음'),
        ),
      ),
    );
    expect(calls, 1);
  });

  test('모든 모델이 바쁘면 시도한 모델 목록을 알려준다', () async {
    final client = MockClient((_) async => http.Response('busy', 503));

    await expectLater(
      GeminiService(apiKey: 'test-key', client: client).parseReceipt('x'),
      throwsA(
        isA<GeminiException>().having(
          (e) => e.message,
          'message',
          contains('시도한 모델'),
        ),
      ),
    );
  });
}
