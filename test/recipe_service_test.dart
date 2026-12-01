import 'dart:convert';

import 'package:ai_fridge/features/fridge/model/ingredient.dart';
import 'package:ai_fridge/features/recipe/service/recipe_service.dart';
import 'package:ai_fridge/features/recipe/viewmodel/recipe_viewmodel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response _geminiAnswer(Object json) => http.Response.bytes(
  utf8.encode(
    jsonEncode({
      'candidates': [
        {
          'content': {
            'parts': [
              {'text': jsonEncode(json)},
            ],
          },
        },
      ],
    }),
  ),
  200,
);

final _milk = Ingredient(name: '우유', quantity: 1, unit: '팩', expiryDays: 2);

void main() {
  test('AI 답변을 Recipe 목록으로 바꾸고 재료를 프롬프트에 담는다', () async {
    String? sentText;
    final client = MockClient((request) async {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      sentText = body['contents'][0]['parts'][0]['text'] as String;
      return _geminiAnswer({
        'recipes': [
          {
            'title': '감자 크림수프',
            'emoji': '🥣',
            'minutes': 20,
            'difficulty': '쉬움',
            'ingredients': ['우유', '감자'],
            'steps': ['감자를 삶는다.', '우유를 넣고 끓인다.'],
          },
          // 조리 순서가 없는 항목은 걸러진다.
          {'title': '빈 레시피', 'steps': []},
        ],
      });
    });

    final recipes = await RecipeService(
      apiKey: 'test-key',
      client: client,
    ).suggest([_milk]);

    expect(recipes, hasLength(1));
    expect(recipes.single.title, '감자 크림수프');
    expect(recipes.single.steps, hasLength(2));
    expect(sentText, contains('우유 1팩'));
    expect(sentText, contains('유통기한 2일'));
  });

  test('RecipeViewModel은 로딩 후 성공 상태가 된다', () async {
    final client = MockClient(
      (_) async => _geminiAnswer({
        'recipes': [
          {
            'title': '우유죽',
            'emoji': '🥛',
            'minutes': 10,
            'difficulty': '쉬움',
            'ingredients': ['우유'],
            'steps': ['끓인다.'],
          },
        ],
      }),
    );
    final vm = RecipeViewModel(RecipeService(apiKey: 'k', client: client));
    expect(vm.status, RecipeStatus.idle);

    final done = vm.generate([_milk]);
    expect(vm.status, RecipeStatus.loading);
    await done;

    expect(vm.status, RecipeStatus.success);
    expect(vm.recipes.single.title, '우유죽');
  });

  test('오늘의 추천 메뉴와 고른 재료 레시피는 서로 덮어쓰지 않는다', () async {
    final client = MockClient(
      (_) async => _geminiAnswer({
        'recipes': [
          {
            'title': '우유죽',
            'emoji': '🥛',
            'minutes': 10,
            'difficulty': '쉬움',
            'ingredients': ['우유'],
            'steps': ['끓인다.'],
          },
        ],
      }),
    );
    final vm = RecipeViewModel(RecipeService(apiKey: 'k', client: client));

    await vm.generateToday([_milk]);

    expect(vm.todayStatus, RecipeStatus.success);
    expect(vm.todayRecipes.single.title, '우유죽');
    // 고른 재료로는 아직 요청하지 않았다.
    expect(vm.status, RecipeStatus.idle);
    expect(vm.recipes, isEmpty);
  });

  test('RecipeViewModel은 실패하면 안내 문구를 보관한다', () async {
    final client = MockClient((_) async => http.Response('{}', 403));
    final vm = RecipeViewModel(RecipeService(apiKey: 'k', client: client));

    await vm.generate([_milk]);

    expect(vm.status, RecipeStatus.failure);
    expect(vm.errorMessage, contains('권한 없음'));
  });
}
