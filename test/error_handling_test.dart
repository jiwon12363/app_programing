import 'dart:convert';

import 'package:ai_fridge/features/fridge/model/ingredient.dart';
import 'package:ai_fridge/features/fridge/repository/fridge_repository.dart';
import 'package:ai_fridge/features/fridge/viewmodel/fridge_viewmodel.dart';
import 'package:ai_fridge/features/main/viewmodel/main_viewmodel.dart';
import 'package:ai_fridge/features/scan/service/gemini_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// 저장소가 항상 실패하는 상황을 흉내 낸다.
class _FailingRepository implements FridgeRepository {
  @override
  Future<List<Ingredient>> fetchAll() async => throw Exception('offline');

  @override
  Future<void> add(Ingredient item) async => throw Exception('offline');

  @override
  Future<void> addAll(Iterable<Ingredient> items) async =>
      throw Exception('offline');

  @override
  Future<void> update(Ingredient item) async => throw Exception('offline');

  @override
  Future<void> remove(Ingredient item) async => throw Exception('offline');
}

http.Response _geminiText(String text) => http.Response.bytes(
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

void main() {
  group('Gemini 답변 처리', () {
    test('코드블록으로 감싼 JSON도 읽는다', () async {
      final client = MockClient(
        (_) async => _geminiText(
          '```json\n{"items":[{"name":"우유","quantity":1,"unit":"팩",'
          '"expiry_days":7,"category":"유제품"}]}\n```',
        ),
      );

      final items = await GeminiService(
        apiKey: 'k',
        client: client,
      ).parseReceipt('우유');

      expect(items.single.name, '우유');
    });

    test('JSON이 아닌 답변이면 알아듣기 쉬운 문구를 던진다', () async {
      final client = MockClient((_) async => _geminiText('죄송합니다, 못 읽겠어요'));

      await expectLater(
        GeminiService(apiKey: 'k', client: client).parseReceipt('x'),
        throwsA(
          isA<GeminiException>().having(
            (e) => e.message,
            'message',
            contains('읽지 못했어요'),
          ),
        ),
      );
    });

    test('후보 답변이 없으면(안전 필터 등) 크래시 없이 문구를 던진다', () async {
      final client = MockClient((_) async => http.Response('{}', 200));

      await expectLater(
        GeminiService(apiKey: 'k', client: client).parseReceipt('x'),
        throwsA(isA<GeminiException>()),
      );
    });

    test('식재료가 하나도 없으면 빈 목록을 돌려준다', () async {
      final client = MockClient((_) async => _geminiText('{"items":[]}'));

      final items = await GeminiService(
        apiKey: 'k',
        client: client,
      ).parseReceipt('합계 1,000');

      expect(items, isEmpty);
    });
  });

  group('냉장고 저장 실패', () {
    test('불러오기에 실패하면 안내 문구를 보관하고 다시 불러올 수 있다', () async {
      final vm = FridgeViewModel(_FailingRepository());
      await vm.load();

      expect(vm.isLoading, isFalse);
      expect(vm.loadError, contains('불러오지 못했어요'));
      expect(vm.items, isEmpty);
    });

    test('저장에 실패해도 화면 목록에는 남고, 실패 문구는 한 번만 전달된다', () async {
      final vm = FridgeViewModel(_FailingRepository());
      await vm.load();

      vm.add(Ingredient(name: '우유', quantity: 1, unit: '팩', expiryDays: 3));
      // 저장 Future의 오류가 처리될 때까지 기다린다.
      await Future<void>.delayed(Duration.zero);

      expect(vm.items.single.name, '우유');
      expect(vm.takeSaveError(), contains('저장하지 못했어요'));
      expect(vm.takeSaveError(), isNull);
    });
  });

  test('직접 입력 요청은 한 번만 처리된다', () {
    final main = MainViewModel()..changeTab(2);

    main.requestManualAdd();
    expect(main.currentIndex, 0);
    expect(main.manualAddRequested, isTrue);

    expect(main.consumeManualAdd(), isTrue);
    expect(main.consumeManualAdd(), isFalse);
    expect(main.manualAddRequested, isFalse);
  });
}
