import 'package:flutter/foundation.dart';

import '../model/ingredient.dart';
import '../repository/fridge_repository.dart';

/// 냉장고 식재료 목록을 관리한다.
///
/// 화면에 보이는 목록은 이 클래스가 들고 있고, 저장과 삭제는
/// [FridgeRepository]에 맡긴다.
class FridgeViewModel extends ChangeNotifier {
  FridgeViewModel(this._repository) {
    load();
  }

  final FridgeRepository _repository;
  final List<Ingredient> _items = [];

  /// Whether the first load from the repository is still running.
  bool get isLoading => _isLoading;
  bool _isLoading = true;

  /// Why the fridge could not be loaded, or null when loading worked.
  String? get loadError => _loadError;
  String? _loadError;

  String? _saveError;

  /// Returns the message of the last failed save once, then forgets it.
  String? takeSaveError() {
    final error = _saveError;
    _saveError = null;
    return error;
  }

  /// Ingredients ordered by the fewest days left until expiry.
  List<Ingredient> get items => List.unmodifiable(_items);

  /// Loads the stored ingredients from the repository.
  Future<void> load() async {
    _isLoading = true;
    _loadError = null;
    notifyListeners();
    try {
      // 먼저 받아 온 뒤에 비우고 채운다. 불러오기가 겹쳐 실행돼도 재료가
      // 중복되지 않는다.
      final fetched = await _repository.fetchAll();
      _items
        ..clear()
        ..addAll(fetched);
      _sortByExpiry();
    } on Exception catch (error) {
      debugPrint('냉장고 불러오기 실패: $error');
      _loadError = '냉장고를 불러오지 못했어요. 인터넷 연결을 확인하고 다시 시도해 주세요.';
    }
    _isLoading = false;
    notifyListeners();
  }

  /// Keeps [_items] ordered so that indexes stay valid for the screen.
  void _sortByExpiry() {
    _items.sort((a, b) {
      final byExpiry = a.expiryDays.compareTo(b.expiryDays);
      return byExpiry != 0 ? byExpiry : a.name.compareTo(b.name);
    });
  }

  /// Saves [write] in the background so the screen updates without waiting.
  void _save(Future<void> write) {
    write.catchError((Object error) {
      debugPrint('저장 실패: $error');
      _saveError =
          '서버에 저장하지 못했어요. 인터넷 연결을 확인해 주세요. '
          '(화면에는 보이지만 앱을 껐다 켜면 사라질 수 있어요)';
      notifyListeners();
    });
  }

  void add(Ingredient item) {
    _items.add(item);
    _sortByExpiry();
    notifyListeners();
    _save(_repository.add(item));
  }

  void addAll(Iterable<Ingredient> items) {
    final added = items.toList();
    _items.addAll(added);
    _sortByExpiry();
    notifyListeners();
    _save(_repository.addAll(added));
  }

  /// Changes the storage method and days left of a stored [item].
  ///
  /// The list is sorted again, since the days left decide the order.
  void update(
    Ingredient item, {
    required String storage,
    required int expiryDays,
  }) {
    item
      ..storage = storage
      ..expiryDays = expiryDays;
    _sortByExpiry();
    notifyListeners();
    _save(_repository.update(item));
  }

  Ingredient removeAt(int index) {
    final removed = _items.removeAt(index);
    _selected.remove(removed);
    notifyListeners();
    _save(_repository.remove(removed));
    return removed;
  }

  void insert(int index, Ingredient item) {
    _items.insert(index.clamp(0, _items.length), item);
    _sortByExpiry();
    notifyListeners();
    _save(_repository.add(item));
  }

  final Set<Ingredient> _selected = {};
  bool _isSelecting = false;

  /// Whether the fridge screen is currently in ingredient-picking mode.
  bool get isSelecting => _isSelecting;

  /// Ingredients picked for a recipe, in the same order as [items].
  List<Ingredient> get selectedItems =>
      _items.where(_selected.contains).toList();

  /// Returns whether [item] is picked for a recipe.
  bool isSelected(Ingredient item) => _selected.contains(item);

  /// Starts picking mode, keeping any ingredients that are already picked.
  void startSelecting() {
    _isSelecting = true;
    notifyListeners();
  }

  /// Picks [item], or unpicks it when it is already picked.
  void toggleSelected(Ingredient item) {
    if (!_selected.remove(item)) {
      _selected.add(item);
    }
    notifyListeners();
  }

  /// Leaves picking mode but keeps the picked ingredients for the recipe tab.
  void finishSelecting() {
    _isSelecting = false;
    notifyListeners();
  }

  /// Unpicks everything and leaves picking mode.
  void clearSelection() {
    _selected.clear();
    _isSelecting = false;
    notifyListeners();
  }
}
