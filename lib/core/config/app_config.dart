import 'package:sti_sync/firebase_options.dart';

/// Centralized Application Configuration & API Keys.
class AppConfig {
  AppConfig._();

  /// Fallback Google API Key
  static String get googleFallbackApiKey {
    const envKey = String.fromEnvironment('GOOGLE_FALLBACK_API_KEY');
    if (envKey.trim().isNotEmpty) return envKey.trim();
    return DefaultFirebaseOptions.currentPlatform.apiKey;
  }
}
