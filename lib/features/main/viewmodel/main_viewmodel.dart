import 'package:flutter/foundation.dart';

/// 하단 탭 선택 상태를 관리한다.
class MainViewModel extends ChangeNotifier {
  int _currentIndex = 0;
  bool _manualAddRequested = false;

  int get currentIndex => _currentIndex;

  /// Whether another screen asked the fridge screen to open the manual add
  /// dialog, for example after a receipt could not be read.
  bool get manualAddRequested => _manualAddRequested;

  void changeTab(int index) {
    if (index == _currentIndex) return;
    _currentIndex = index;
    notifyListeners();
  }

  /// Goes to the fridge tab and asks it to open the manual add dialog.
  void requestManualAdd() {
    _currentIndex = 0;
    _manualAddRequested = true;
    notifyListeners();
  }

  /// Marks the manual add request as handled.
  ///
  /// Returns whether there was a request, so only the first caller acts on it.
  bool consumeManualAdd() {
    if (!_manualAddRequested) return false;
    _manualAddRequested = false;
    notifyListeners();
    return true;
  }
}
