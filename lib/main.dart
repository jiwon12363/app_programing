import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import 'app.dart';
import 'core/services/api_key_store.dart';
import 'firebase_options.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  final apiKeyStore = ApiKeyStore();
  await apiKeyStore.load();
  runApp(FridgeApp(apiKeyStore: apiKeyStore));
}
