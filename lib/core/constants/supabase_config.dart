import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SupabaseConfig {
  SupabaseConfig._();

  // Loaded dynamically at runtime from .env (no hardcoded sensitive credentials)
  static String supabaseUrl = '';
  static String supabaseAnonKey = '';
  static String googleWebClientId = '';
  static String googleIosClientId = '';

  static const String keyUrl = 'cafeku_supabase_url';
  static const String keyAnonKey = 'cafeku_supabase_anon_key';
  static const String keyGoogleWebClientId = 'cafeku_google_web_client_id';
  static const String keyUseMock = 'cafeku_use_mock_data';

  static String _normalizeUrl(String raw) =>
      raw.trim().replaceAll(RegExp(r'/+$'), '');

  static bool isConfigured() {
    return supabaseUrl.trim().isNotEmpty &&
        supabaseAnonKey.trim().isNotEmpty &&
        !supabaseUrl.contains('your-project') &&
        !supabaseAnonKey.contains('your-anon-key');
  }

  static bool isGoogleConfigured() {
    return googleWebClientId.trim().isNotEmpty &&
        !googleWebClientId.contains('your-web-client-id');
  }

  static Future<void> loadSavedConfig() async {
    // 1. Try to load credentials from .env file
    try {
      await dotenv.load(fileName: ".env");
      final envUrl = dotenv.env['SUPABASE_URL'];
      final envKey = dotenv.env['SUPABASE_ANON_KEY'];
      final envGoogleWeb = dotenv.env['GOOGLE_WEB_CLIENT_ID'];
      final envGoogleIos = dotenv.env['GOOGLE_IOS_CLIENT_ID'];
      if (envUrl != null && envUrl.trim().isNotEmpty) {
        supabaseUrl = _normalizeUrl(envUrl);
      }
      if (envKey != null && envKey.trim().isNotEmpty) {
        supabaseAnonKey = envKey.trim();
      }
      if (envGoogleWeb != null && envGoogleWeb.trim().isNotEmpty) {
        googleWebClientId = envGoogleWeb.trim();
      }
      if (envGoogleIos != null && envGoogleIos.trim().isNotEmpty) {
        googleIosClientId = envGoogleIos.trim();
      }
      if (isConfigured()) {
        debugPrint('Loaded Supabase config from .env successfully.');
      } else {
        debugPrint('Notice: Supabase credentials empty in .env. Running in Demo mode.');
      }
    } catch (e) {
      debugPrint('Notice: .env file not loaded ($e). Running in Demo mode.');
    }

    // 2. Load any user override saved in SharedPreferences
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedUrl = prefs.getString(keyUrl);
      final savedKey = prefs.getString(keyAnonKey);
      final savedGoogleWeb = prefs.getString(keyGoogleWebClientId);
      if (savedUrl != null && savedUrl.isNotEmpty) {
        supabaseUrl = _normalizeUrl(savedUrl);
      }
      if (savedKey != null && savedKey.isNotEmpty) {
        supabaseAnonKey = savedKey.trim();
      }
      if (savedGoogleWeb != null && savedGoogleWeb.isNotEmpty) {
        googleWebClientId = savedGoogleWeb;
      }
    } catch (e) {
      debugPrint('Notice: SharedPreferences error: $e');
    }
  }

  static Future<void> saveConfig(String url, String key) async {
    final normalizedUrl = _normalizeUrl(url);
    final trimmedKey = key.trim();
    supabaseUrl = normalizedUrl;
    supabaseAnonKey = trimmedKey;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(keyUrl, normalizedUrl);
    await prefs.setString(keyAnonKey, trimmedKey);
  }
}
