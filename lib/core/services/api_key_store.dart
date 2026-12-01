import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Holds the Gemini API key the user typed into the app.
///
/// The key is saved only on this device (browser storage on the web), so a
/// deployed app does not need the key built into its code. A key given at
/// launch with `--dart-define` is used when nothing was saved.
class ApiKeyStore extends ChangeNotifier {
  ApiKeyStore([SharedPreferences? prefs]) : _prefs = prefs;

  static const _prefsKey = 'gemini_api_key';
  static const _launchKey = String.fromEnvironment('GEMINI_API_KEY');

  SharedPreferences? _prefs;
  String _savedKey = '';

  /// Loads the saved key from the device.
  Future<void> load() async {
    final prefs = _prefs ??= await SharedPreferences.getInstance();
    _savedKey = prefs.getString(_prefsKey) ?? '';
    notifyListeners();
  }

  /// The key to use: the saved one, or the one given at launch.
  String get key => _savedKey.isNotEmpty ? _savedKey : _launchKey;

  /// Whether any key is available.
  bool get hasKey => key.isNotEmpty;

  /// Whether a key typed into the app is saved on this device.
  bool get hasSavedKey => _savedKey.isNotEmpty;

  /// Saves [value] as the key. An empty value removes the saved key.
  Future<void> save(String value) async {
    final prefs = _prefs ??= await SharedPreferences.getInstance();
    _savedKey = value.trim();
    if (_savedKey.isEmpty) {
      await prefs.remove(_prefsKey);
    } else {
      await prefs.setString(_prefsKey, _savedKey);
    }
    notifyListeners();
  }

  /// Removes the saved key from this device.
  Future<void> clear() => save('');
}
