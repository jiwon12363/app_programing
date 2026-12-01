import 'dart:convert';

import 'package:ai_fridge/app.dart';
import 'package:ai_fridge/core/services/api_key_store.dart';
import 'package:ai_fridge/features/fridge/model/food_category.dart';
import 'package:ai_fridge/features/fridge/model/ingredient.dart';
import 'package:ai_fridge/features/fridge/model/storage.dart';
import 'package:ai_fridge/features/fridge/repository/fridge_repository.dart';
import 'package:ai_fridge/features/fridge/service/shelf_life_service.dart';
import 'package:ai_fridge/features/fridge/viewmodel/fridge_viewmodel.dart';
import 'package:ai_fridge/features/recipe/service/recipe_service.dart';
import 'package:ai_fridge/features/recipe/viewmodel/recipe_viewmodel.dart';
import 'package:ai_fridge/features/scan/service/gemini_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// 메모리에만 저장하는 가짜 저장소. 저장된 내용을 테스트에서 확인할 수 있다.
class _MemoryRepository implements FridgeRepository {
  _MemoryRepository(Iterable<Ingredient> initial) : stored = [...initial];

  final List<Ingredient> stored;

  /// update()로 저장 요청이 온 재료들.
  final updated = <Ingredient>[];

  @override
  Future<List<Ingredient>> fetchAll() async => List.of(stored);

  @override
  Future<void> add(Ingredient item) async => stored.add(item);

  @override
  Future<void> addAll(Iterable<Ingredient> items) async => stored.addAll(items);

  @override
  Future<void> update(Ingredient item) async => updated.add(item);

  @override
  Future<void> remove(Ingredient item) async => stored.remove(item);
}

List<Ingredient> _sampleFridge() => [
  Ingredient(
    name: '당근',
    quantity: 3,
    unit: '개',
    expiryDays: 14,
    category: FoodCategory.vegetable,
  ),
  Ingredient(
    name: '우유',
    quantity: 1,
    unit: '팩',
    expiryDays: 2,
    category: FoodCategory.dairy,
  ),
  Ingredient(
    name: '닭고기',
    quantity: 600,
    unit: 'g',
    expiryDays: 5,
    category: FoodCategory.meat,
  ),
  Ingredient(
    name: '돼지고기',
    quantity: 1,
    unit: '팩',
    expiryDays: 3,
    category: FoodCategory.meat,
  ),
];

/// 가짜 Gemini 서버. 영수증 요청과 레시피 요청을 구분해서 답한다.
class _FakeGemini {
  _FakeGemini({this.receiptItems = const []});

  /// 보관 방식을 바꿨을 때 돌려줄 유통기한(일).
  final int shelfLifeDays = 90;

  /// 유통기한 재계산 요청에 실려 온 사용자 메시지들.
  final shelfLifeRequests = <String>[];

  /// 영수증 분석 결과로 돌려줄 재료들.
  final List<Map<String, Object>> receiptItems;

  /// 레시피 요청에 실제로 실려 온 사용자 메시지들.
  final recipeRequests = <String>[];

  late final MockClient client = MockClient((request) async {
    final body = jsonDecode(request.body) as Map<String, dynamic>;
    final system = body['systemInstruction']['parts'][0]['text'] as String;
    final userText = (body['contents'][0]['parts'] as List)
        .whereType<Map<String, dynamic>>()
        .map((p) => p['text'])
        .whereType<String>()
        .join('\n');

    final Object answer;
    if (system.contains('식재료 정보 도우미')) {
      shelfLifeRequests.add(userText);
      answer = {'unit': '봉', 'category': '가공식품', 'expiry_days': shelfLifeDays};
    } else if (system.contains('보관 전문가')) {
      shelfLifeRequests.add(userText);
      answer = {'expiry_days': shelfLifeDays};
    } else if (system.contains('요리 도우미')) {
      recipeRequests.add(userText);
      answer = {
        'recipes': [
          {
            'title': '테스트 수프 ${recipeRequests.length}',
            'emoji': '🍲',
            'minutes': 15,
            'difficulty': '쉬움',
            'ingredients': ['우유'],
            'steps': ['끓인다.', '먹는다.'],
          },
        ],
      };
    } else {
      answer = {'items': receiptItems};
    }
    return http.Response.bytes(
      utf8.encode(
        jsonEncode({
          'candidates': [
            {
              'content': {
                'parts': [
                  {'text': jsonEncode(answer)},
                ],
              },
            },
          ],
        }),
      ),
      200,
    );
  });
}

void main() {
  group('뷰모델 흐름: 스캔 → 등록 → 정렬 → 선택 → 레시피', () {
    test('영수증 재료가 정렬되어 저장되고, 고른 재료만 레시피 요청에 실린다', () async {
      final gemini = _FakeGemini(
        receiptItems: [
          {
            'name': '대파',
            'quantity': 1,
            'unit': '단',
            'expiry_days': 7,
            'category': '채소',
          },
          {
            'name': '두부',
            'quantity': 1,
            'unit': '모',
            'expiry_days': 10,
            'category': '달걀·두부',
          },
        ],
      );
      final repository = _MemoryRepository(_sampleFridge());
      final fridge = FridgeViewModel(repository);
      await fridge.load();

      // 1) 처음 불러온 냉장고는 유통기한이 적게 남은 순이다.
      expect(fridge.items.map((e) => e.name), ['우유', '돼지고기', '닭고기', '당근']);

      // 2) 영수증을 분석해 등록하면 제 위치에 끼어들고 저장소에도 들어간다.
      final scanned = await GeminiService(
        apiKey: 'k',
        client: gemini.client,
      ).parseReceipt('대파 1단\n두부 1모');
      fridge.addAll(scanned);
      await Future<void>.delayed(Duration.zero);

      expect(fridge.items.map((e) => e.name), [
        '우유',
        '돼지고기',
        '닭고기',
        '대파',
        '두부',
        '당근',
      ]);
      expect(repository.stored.map((e) => e.name), containsAll(['대파', '두부']));

      // 3) 재료를 고른다.
      fridge.startSelecting();
      fridge.toggleSelected(fridge.items.first); // 우유
      fridge.toggleSelected(fridge.items[3]); // 대파
      expect(fridge.selectedItems.map((e) => e.name), ['우유', '대파']);

      // 4) 고른 재료로만 레시피를 요청한다.
      final recipeVm = RecipeViewModel(
        RecipeService(apiKey: 'k', client: gemini.client),
      );
      await recipeVm.generate(fridge.selectedItems);

      expect(recipeVm.status, RecipeStatus.success);
      expect(gemini.recipeRequests, hasLength(1));
      expect(gemini.recipeRequests.single, contains('우유'));
      expect(gemini.recipeRequests.single, contains('대파'));
      expect(gemini.recipeRequests.single, isNot(contains('닭고기')));

      // 5) 소진 처리하면 선택과 저장소에서도 사라진다.
      fridge.removeAt(0);
      await Future<void>.delayed(Duration.zero);
      expect(fridge.selectedItems.map((e) => e.name), ['대파']);
      expect(repository.stored.map((e) => e.name), isNot(contains('우유')));
    });
  });

  group('화면 흐름', () {
    Future<_FakeGemini> pumpApp(
      WidgetTester tester, {
      List<Map<String, Object>> receiptItems = const [],
      List<Ingredient>? fridge,
      _MemoryRepository? repository,
      ShelfLifeService? shelfLife,
    }) async {
      tester.view.physicalSize = const Size(900, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final gemini = _FakeGemini(receiptItems: receiptItems);
      await tester.pumpWidget(
        FridgeApp(
          apiKeyStore: ApiKeyStore(),
          fridgeRepository:
              repository ?? _MemoryRepository(fridge ?? _sampleFridge()),
          shelfLifeService:
              shelfLife ?? ShelfLifeService(apiKey: 'k', client: gemini.client),
          recipeService: RecipeService(apiKey: 'k', client: gemini.client),
          geminiService: GeminiService(apiKey: 'k', client: gemini.client),
        ),
      );
      await tester.pumpAndSettle();
      return gemini;
    }

    /// 화면에서 위쪽, 왼쪽에 있을수록 앞서도록 위치를 숫자로 바꾼다.
    double order(WidgetTester tester, String text) {
      final offset = tester.getTopLeft(find.text(text));
      return offset.dy * 10000 + offset.dx;
    }

    testWidgets('상온 재료는 냉장고 현황 아래 "상온 보관" 칸에 따로 보인다', (tester) async {
      await pumpApp(
        tester,
        fridge: [
          Ingredient(name: '우유', quantity: 1, unit: '팩', expiryDays: 2),
          Ingredient(
            name: '냉동만두',
            quantity: 1,
            unit: '봉',
            expiryDays: 60,
            storage: Storage.frozen,
          ),
          Ingredient(
            name: '신라면',
            quantity: 5,
            unit: '개',
            expiryDays: 180,
            storage: Storage.pantry,
          ),
        ],
      );

      expect(find.text('🧊 냉장 1'), findsOneWidget);
      expect(find.text('❄️ 냉동 1'), findsOneWidget);
      expect(find.text('🏠 상온 보관 1'), findsOneWidget);

      // 위에서 아래로 냉장 → 냉동 → 상온 순이다. (유통기한이 가장 길어도 상온이 맨 아래)
      expect(order(tester, '우유 (1팩)'), lessThan(order(tester, '냉동만두 (1봉)')));
      expect(order(tester, '냉동만두 (1봉)'), lessThan(order(tester, '🏠 상온 보관 1')));
      expect(order(tester, '🏠 상온 보관 1'), lessThan(order(tester, '신라면 (5개)')));
    });

    testWidgets('냉장고 카드를 눌러 보관 방식을 바꾸면 유통기한을 AI가 다시 계산한다', (tester) async {
      final repository = _MemoryRepository([
        Ingredient(name: '삼겹살', quantity: 1, unit: '팩', expiryDays: 4),
        Ingredient(name: '우유', quantity: 1, unit: '팩', expiryDays: 7),
      ]);
      final gemini = await pumpApp(tester, repository: repository);

      expect(find.text('❄️ 냉동 1'), findsNothing);

      await tester.tap(find.text('삼겹살 (1팩)'));
      await tester.pumpAndSettle();
      expect(find.textContaining('삼겹살 수정'), findsOneWidget);

      await tester.tap(find.text('❄️ 냉동'));
      await tester.pumpAndSettle();

      // AI가 냉동 기준으로 다시 계산한 값이 유통기한 칸에 채워진다.
      expect(gemini.shelfLifeRequests, hasLength(1));
      expect(gemini.shelfLifeRequests.single, contains('삼겹살'));
      expect(gemini.shelfLifeRequests.single, contains('냉동'));
      final days = tester.widget<TextField>(
        find.widgetWithText(TextField, '남은 유통기한(일)'),
      );
      expect(days.controller!.text, '90');

      await tester.tap(find.text('저장'));
      await tester.pumpAndSettle();

      // 냉동 칸으로 옮겨지고 저장소에도 반영된다.
      expect(find.text('❄️ 냉동 1'), findsOneWidget);
      expect(find.text('🧊 냉장 1'), findsOneWidget);
      expect(repository.updated.single.name, '삼겹살');
      expect(repository.updated.single.storage, Storage.frozen);
      expect(repository.updated.single.expiryDays, 90);
    });

    testWidgets('보관 방식을 바꿨다가 되돌리면 원래 유통기한으로 돌아간다', (tester) async {
      final gemini = await pumpApp(tester);

      await tester.tap(find.text('우유 (1팩)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('❄️ 냉동'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('🧊 냉장'));
      await tester.pumpAndSettle();

      final days = tester.widget<TextField>(
        find.widgetWithText(TextField, '남은 유통기한(일)'),
      );
      expect(days.controller!.text, '2'); // 우유의 원래 값
      // 되돌릴 때는 AI를 다시 부르지 않는다.
      expect(gemini.shelfLifeRequests, hasLength(1));
    });

    testWidgets('등록 대기 화면에서도 보관 방식과 유통기한을 고칠 수 있다', (tester) async {
      await pumpApp(
        tester,
        receiptItems: [
          {
            'name': '삼겹살',
            'quantity': 1,
            'unit': '팩',
            'storage': '냉장',
            'expiry_days': 4,
            'category': '육류',
          },
        ],
      );

      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      await tester.tap(find.text('사진 없이 글자로 입력하기'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '삼겹살 600g');
      await tester.pump();
      await tester.tap(find.text('글자로 분석하기'));
      await tester.pumpAndSettle();

      expect(find.textContaining('냉장 · 유통기한 4일 남음'), findsOneWidget);

      await tester.tap(find.byTooltip('보관 방식·유통기한 수정'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('❄️ 냉동'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('저장'));
      await tester.pumpAndSettle();

      expect(find.textContaining('냉동 · 유통기한 90일 남음'), findsOneWidget);
    });

    testWidgets('직접 추가할 때 보관 방식을 고르면 유통기한을 AI가 계산해 넣는다', (tester) async {
      final repository = _MemoryRepository(_sampleFridge());
      final gemini = await pumpApp(tester, repository: repository);

      // 추가 창에는 유통기한을 직접 적는 칸이 없다.
      await tester.tap(find.text('식재료 수동 추가').last);
      await tester.pumpAndSettle();
      expect(find.text('남은 유통기한(일)'), findsNothing);
      expect(find.text('단위'), findsNothing);
      expect(find.text('분류'), findsNothing);
      await tester.tap(find.text('취소'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('식재료 수동 추가').last);
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, '이름'), '햇반');
      await tester.tap(
        find.widgetWithText(DropdownButtonFormField<String>, '보관 방식'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('🏠 상온').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('추가'));
      await tester.pumpAndSettle();

      expect(find.text('🏠 상온 보관 1'), findsOneWidget);
      expect(find.text('햇반 (1봉)'), findsOneWidget);
      // 이름과 보관 방식을 AI에게 보내 유통기한을 받아 저장했다.
      expect(gemini.shelfLifeRequests.single, contains('햇반'));
      expect(gemini.shelfLifeRequests.single, contains('상온'));
      expect(repository.stored.last.expiryDays, 90);
      expect(repository.stored.last.unit, '봉');
      expect(repository.stored.last.category, '가공식품');
    });

    testWidgets('이름을 비우고 추가하면 창이 닫히지 않고 안내가 뜬다', (tester) async {
      final gemini = await pumpApp(tester);

      await tester.tap(find.text('식재료 수동 추가').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('추가'));
      await tester.pumpAndSettle();

      expect(find.text('식재료 이름을 입력해 주세요'), findsOneWidget);
      expect(gemini.shelfLifeRequests, isEmpty);
    });

    testWidgets('AI가 계산하지 못하면 기본 7일로 넣고 알려 준다', (tester) async {
      final repository = _MemoryRepository(_sampleFridge());
      await pumpApp(
        tester,
        repository: repository,
        shelfLife: ShelfLifeService(
          apiKey: 'k',
          client: MockClient((_) async => http.Response('{}', 403)),
        ),
      );

      await tester.tap(find.text('식재료 수동 추가').last);
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, '이름'), '두부');
      await tester.tap(find.text('추가'));
      await tester.pumpAndSettle();

      expect(find.text('두부 (1개)'), findsOneWidget);
      expect(find.textContaining('(개, 기타, 7일)'), findsOneWidget);
      expect(repository.stored.last.expiryDays, 7);
    });

    testWidgets('AI 키가 없으면 기다리지 않고 기본 7일로 넣는다', (tester) async {
      final repository = _MemoryRepository(_sampleFridge());
      await pumpApp(
        tester,
        repository: repository,
        shelfLife: ShelfLifeService(apiKey: ''),
      );

      await tester.tap(find.text('식재료 수동 추가').last);
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, '이름'), '두부');
      await tester.tap(find.text('추가'));
      await tester.pumpAndSettle();

      expect(find.text('두부 (1개)'), findsOneWidget);
      expect(repository.stored.last.expiryDays, 7);
    });

    testWidgets('냉장고 목록이 유통기한순이고 오늘의 추천 메뉴가 뜬다', (tester) async {
      await pumpApp(tester);

      expect(order(tester, '우유 (1팩)'), lessThan(order(tester, '돼지고기 (1팩)')));
      expect(order(tester, '돼지고기 (1팩)'), lessThan(order(tester, '닭고기 (600g)')));
      expect(order(tester, '닭고기 (600g)'), lessThan(order(tester, '당근 (3개)')));
      // 홈에서 자동으로 받아 온 AI 추천이 보인다.
      expect(find.text('테스트 수프 1'), findsOneWidget);
    });

    testWidgets('영수증을 분석해 등록하면 냉장고에 나타난다', (tester) async {
      await pumpApp(
        tester,
        receiptItems: [
          {
            'name': '대파',
            'quantity': 1,
            'unit': '단',
            'expiry_days': 7,
            'category': '채소',
          },
        ],
      );

      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      await tester.tap(find.text('사진 없이 글자로 입력하기'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '대파 1단 1,990');
      await tester.pump();
      await tester.tap(find.text('글자로 분석하기'));
      await tester.pumpAndSettle();

      // 등록 대기 화면에 AI가 읽은 재료가 보인다.
      expect(find.text('등록 대기'), findsOneWidget);
      expect(find.text('대파'), findsOneWidget);

      await tester.tap(find.text('✅ 이대로 내 냉장고에 넣기'));
      await tester.pumpAndSettle();

      expect(find.text('대파 (1단)'), findsOneWidget);
    });

    testWidgets('재료를 골라 레시피를 만들 수 있다', (tester) async {
      final gemini = await pumpApp(tester);

      await tester.tap(find.text('재료 선택'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('우유 (1팩)'));
      await tester.tap(find.text('당근 (3개)'));
      await tester.pumpAndSettle();
      expect(find.text('2개 선택됨'), findsOneWidget);

      await tester.tap(find.text('AI 레시피 만들기'));
      await tester.pumpAndSettle();
      expect(find.text('오늘 쓸 재료'), findsOneWidget);

      await tester.tap(find.text('AI 레시피 만들기 (2개 재료)'));
      await tester.pumpAndSettle();

      expect(find.text('✨ 고른 재료로 만든 레시피'), findsOneWidget);
      // 홈 추천 1번 + 고른 재료 요청 1번. 마지막 요청에는 고른 재료만 실린다.
      expect(gemini.recipeRequests, hasLength(2));
      expect(gemini.recipeRequests.last, contains('우유'));
      expect(gemini.recipeRequests.last, contains('당근'));
      expect(gemini.recipeRequests.last, isNot(contains('닭고기')));
    });

    testWidgets('글자 입력 칸은 비어 있고, 글자가 있어야 분석 버튼이 눌린다', (tester) async {
      await pumpApp(tester);

      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      await tester.tap(find.text('사진 없이 글자로 입력하기'));
      await tester.pumpAndSettle();

      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.controller!.text, isEmpty);
      OutlinedButton button() => tester.widget<OutlinedButton>(
        find.widgetWithText(OutlinedButton, '글자로 분석하기'),
      );
      expect(button().onPressed, isNull);

      await tester.enterText(find.byType(TextField), '우유 1L');
      await tester.pump();
      expect(button().onPressed, isNotNull);
    });

    testWidgets('영수증을 읽지 못하면 직접 입력으로 안내한다', (tester) async {
      await pumpApp(tester); // 영수증 결과가 비어 있다.

      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      await tester.tap(find.text('사진 없이 글자로 입력하기'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '대파 1단 1,990');
      await tester.pump();
      await tester.tap(find.text('글자로 분석하기'));
      await tester.pumpAndSettle();

      expect(find.textContaining('식재료를 찾지 못했어요'), findsOneWidget);

      await tester.tap(find.text('직접 입력하기'));
      await tester.pumpAndSettle();

      // 냉장고 탭으로 돌아가 식재료 추가 창이 열린다.
      expect(find.text('식재료 수동 추가'), findsWidgets);
      expect(find.text('보관 방식'), findsOneWidget);
    });
  });
}
