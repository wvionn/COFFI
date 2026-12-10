import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/constants/app_colors.dart';
import '../../models/profile_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/order_provider.dart';
import '../admin/admin_main_screen.dart';
import '../customer/customer_main_screen.dart';
import '../dapur/dapur_kds_screen.dart';
import '../kasir/kasir_main_screen.dart';

/// Returns the home screen widget matching [profile.role].
Widget screenForProfile(ProfileModel profile) {
  if (profile.isAdmin) {
    return const AdminMainScreen();
  } else if (profile.isDapur) {
    return const DapurKdsScreen();
  } else if (profile.isUser) {
    return const CustomerMainScreen();
  }
  return const KasirMainScreen();
}

/// Navigates to the home screen matching [profile] and clears the auth stack.
void navigateForAuthProfile(BuildContext context, ProfileModel profile) {
  Navigator.pushAndRemoveUntil(
    context,
    MaterialPageRoute(builder: (_) => screenForProfile(profile)),
    (route) => false,
  );
}

/// Triggers Google Sign-In via [AuthProvider], syncs orders in background, and navigates on success.
Future<void> signInWithGoogleAndNavigate(BuildContext context) async {
  final authProvider = context.read<AuthProvider>();
  final orderProvider = context.read<OrderProvider>();
  final success = await authProvider.loginWithGoogle();
  if (!context.mounted) return;

  final profile = authProvider.currentProfile;
  if (success && profile != null) {
    orderProvider.syncAfterLogin(profile).catchError((_) {});
    navigateForAuthProfile(context, profile);
    return;
  }

  final error = authProvider.errorMessage;
  if (error != null && error.isNotEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(error),
        backgroundColor: AppColors.berryRed,
      ),
    );
  }
}
