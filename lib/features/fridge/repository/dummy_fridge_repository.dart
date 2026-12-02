import '../model/food_category.dart';
import '../model/storage.dart';
import '../model/ingredient.dart';
import 'fridge_repository.dart';

/// Keeps ingredients in memory, starting with a few samples.
///
/// Data is lost when the app closes. Replaced by a Firestore repository later.
class DummyFridgeRepository implements FridgeRepository {
  final List<Ingredient> _items = [
    Ingredient(
      name: '당근',
      quantity: 3,
      unit: '개',
      expiryDays: 14,
      category: FoodCategory.vegetable,
    ),
    Ingredient(
      name: '햇감자',
      quantity: 4,
      unit: '개',
      expiryDays: 30,
      storage: Storage.pantry,
      category: FoodCategory.vegetable,
    ),
    Ingredient(
      name: '우유',
      quantity: 1,
      unit: 'L',
      expiryDays: 2,
      category: FoodCategory.dairy,
    ),
    Ingredient(
      name: '닭고기',
      quantity: 600,
      unit: 'g',
      expiryDays: 5,
      storage: Storage.frozen,
      category: FoodCategory.meat,
    ),
    Ingredient(
      name: '돼지고기',
      quantity: 1,
      unit: '팩',
      expiryDays: 3,
      category: FoodCategory.meat,
    ),
    Ingredient(
      name: '아보카도',
      quantity: 2,
      unit: '개',
      expiryDays: 21,
      storage: Storage.pantry,
      category: FoodCategory.fruit,
    ),
  ];

  @override
  Future<List<Ingredient>> fetchAll() async => List.of(_items);

  @override
  Future<void> add(Ingredient item) async {
    _items.add(item);
  }

  @override
  Future<void> addAll(Iterable<Ingredient> items) async {
    _items.addAll(items);
  }

  @override
  Future<void> update(Ingredient item) async {
    // 같은 객체를 그대로 들고 있어서 따로 할 일이 없다.
  }

  @override
  Future<void> remove(Ingredient item) async {
    _items.remove(item);
  }
}
