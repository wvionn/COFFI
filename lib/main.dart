import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'core/constants/supabase_config.dart';
import 'core/theme/app_theme.dart';
import 'providers/admin_dashboard_provider.dart';
import 'providers/auth_provider.dart';
import 'providers/cart_provider.dart';
import 'providers/menu_provider.dart';
import 'providers/order_provider.dart';
import 'providers/table_provider.dart';
import 'services/store_settings_service.dart';
import 'services/supabase_service.dart';
import 'views/auth/welcome_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Initialize Indonesian locale formatting
  await initializeDateFormatting('id_ID', null);

  // Load saved credentials from local storage
  await SupabaseConfig.loadSavedConfig();

  // Initialize Supabase & Realtime connection
  // Jangan biarkan jaringan lambat/tidak terjangkau memblokir frame pertama.
  try {
    await SupabaseService.instance
        .initialize()
        .timeout(const Duration(seconds: 8));
  } catch (e) {
    debugPrint('Init timeout/error: $e. Lanjut dalam mode fallback.');
  }
  try {
    await StoreSettingsService.instance
        .load()
        .timeout(const Duration(seconds: 5));
  } catch (e) {
    debugPrint('Settings load timeout/error: $e');
  }

  runApp(const CoffiApp());
}

class CoffiApp extends StatelessWidget {
  const CoffiApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: StoreSettingsService.instance),
        ChangeNotifierProvider(create: (_) => AuthProvider()),
        ChangeNotifierProvider(create: (_) => TableProvider()),
        ChangeNotifierProvider(create: (_) => MenuProvider()),
        ChangeNotifierProvider(create: (_) => CartProvider()),
        ChangeNotifierProvider(create: (_) => OrderProvider()),
        ChangeNotifierProvider(create: (_) => AdminDashboardProvider()),
      ],
      child: MaterialApp(
        title: 'COFFI - Modern Cafe POS & Kitchen',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme,
        home: const WelcomeScreen(),
      ),
    );
  }
}

