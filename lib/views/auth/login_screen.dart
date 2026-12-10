import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import '../../core/constants/app_colors.dart';
import '../../models/profile_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/order_provider.dart';
import '../admin/admin_main_screen.dart';
import '../customer/customer_main_screen.dart';
import '../dapur/dapur_kds_screen.dart';
import '../kasir/kasir_main_screen.dart';
import 'register_screen.dart';
import 'welcome_screen.dart';
import 'widgets/auth_text_field.dart';
import 'widgets/social_auth_button.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _isPasswordVisible = false;
  bool _showDemoAccounts = false;
  bool _isSubmitting = false;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submitLogin() async {
    final email = _emailController.text.trim();
    final password = _passwordController.text;
    if (email.isEmpty || password.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Email dan password wajib diisi.'),
          backgroundColor: AppColors.berryRed,
        ),
      );
      return;
    }

    if (_isSubmitting) return;
    _isSubmitting = true;
    final authProvider = context.read<AuthProvider>();
    final orderProvider = context.read<OrderProvider>();
    final bool success;
    try {
      success = await authProvider.loginWithEmail(email, password);
    } finally {
      _isSubmitting = false;
    }
    if (!mounted) return;

    if (success) {
      final profile = authProvider.currentProfile!;
      // Navigate immediately; sync data in the background so login isn't blocked.
      orderProvider.syncAfterLogin(profile).catchError((_) {});
      _navigateForRole(profile);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            authProvider.errorMessage ??
                'Login gagal! Periksa email dan password.',
          ),
          backgroundColor: AppColors.berryRed,
        ),
      );
    }
  }

  void _navigateForRole(ProfileModel profile) {
    Widget destination;
    if (profile.isAdmin) {
      destination = const AdminMainScreen();
    } else if (profile.isDapur) {
      destination = const DapurKdsScreen();
    } else if (profile.isUser) {
      destination = const CustomerMainScreen();
    } else {
      destination = const KasirMainScreen();
    }

    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (_) => destination),
    );
  }

  void _handleBack() {
    if (Navigator.canPop(context)) {
      Navigator.pop(context);
    } else {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => const WelcomeScreen()),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;

    return Scaffold(
      backgroundColor: AppColors.figmaCreamBg,
      body: AnnotatedRegion(
        value: const SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: Brightness.dark,
        ),
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              final double contentMaxWidth;
              final double horizontalPadding;
              final double verticalPadding;
              if (width < 600) {
                contentMaxWidth = double.infinity;
                horizontalPadding = width < 360 ? 18.0 : 24.0;
                verticalPadding = 16.0;
              } else if (width <= 1024) {
                contentMaxWidth = 460.0;
                horizontalPadding = 32.0;
                verticalPadding = 24.0;
              } else {
                contentMaxWidth = 480.0;
                horizontalPadding = 40.0;
                verticalPadding = 32.0;
              }

              return SingleChildScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: EdgeInsets.fromLTRB(
                  horizontalPadding,
                  verticalPadding,
                  horizontalPadding,
                  verticalPadding + (keyboardInset > 0 ? 24.0 : 0.0),
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: contentMaxWidth),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Top Navigation: Back Button & Quick Demo Toggle
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Semantics(
                              button: true,
                              label: 'Kembali',
                              child: Tooltip(
                                message: 'Kembali',
                                child: Material(
                                  color: AppColors.figmaSoftCream,
                                  borderRadius: BorderRadius.circular(14),
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(14),
                                    onTap: _handleBack,
                                    child: ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        minWidth: 44,
                                        minHeight: 44,
                                      ),
                                      child: const SizedBox(
                                        width: 44,
                                        height: 44,
                                        child: Center(
                                          child: Icon(
                                            Icons.chevron_left_rounded,
                                            color: AppColors.figmaCoffee,
                                            size: 26,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Flexible(
                              child: TextButton.icon(
                                onPressed: () {
                                  setState(() {
                                    _showDemoAccounts = !_showDemoAccounts;
                                  });
                                },
                                style: TextButton.styleFrom(
                                  minimumSize: const Size(44, 44),
                                  tapTargetSize: MaterialTapTargetSize.padded,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 10,
                                  ),
                                  backgroundColor: AppColors.figmaSoftCream,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                    side: const BorderSide(
                                      color: Color(0xFF9A8577),
                                    ),
                                  ),
                                ),
                                icon: Icon(
                                  _showDemoAccounts
                                      ? Icons.expand_less_rounded
                                      : Icons.touch_app_rounded,
                                  size: 16,
                                  color: AppColors.figmaCoffee,
                                ),
                                label: Text(
                                  'Demo Akun',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.figmaCoffee,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),

                        // Collapsible Demo Account Bar
                        if (_showDemoAccounts) ...[
                          const SizedBox(height: 12),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: AppColors.borderSubtle,
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'PILIH AKUN ROLE DEMO (OTOMATIS LOGIN):',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.5,
                                    color: AppColors.figmaHazelnut,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Wrap(
                                  spacing: 10,
                                  runSpacing: 10,
                                  children: [
                                    _buildQuickRoleChip(
                                      '👑 Admin',
                                      'admin@coffi.com',
                                    ),
                                    _buildQuickRoleChip(
                                      '💼 Kasir',
                                      'kasir@coffi.com',
                                    ),
                                    _buildQuickRoleChip(
                                      '🍳 Dapur',
                                      'dapur@coffi.com',
                                    ),
                                    _buildQuickRoleChip(
                                      '👤 Pelanggan',
                                      'user@coffi.com',
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],

                        const SizedBox(height: 24),

                        // Heading
                        Text(
                          'Selamat Datang!',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 26,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.3,
                            color: AppColors.figmaCoffee,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Silakan masuk untuk melanjutkan pesanan Anda.',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 14,
                            fontWeight: FontWeight.w400,
                            color: AppColors.textMuted,
                          ),
                        ),

                        const SizedBox(height: 32),

                        // Form Fields
                        AuthTextField(
                          label: 'Email / No. Handphone',
                          hintText: 'example@mail.com',
                          controller: _emailController,
                          keyboardType: TextInputType.emailAddress,
                          textInputAction: TextInputAction.next,
                        ),

                        const SizedBox(height: 18),

                        AuthTextField(
                          label: 'Password',
                          hintText: '••••••••',
                          controller: _passwordController,
                          isPassword: true,
                          isPasswordVisible: _isPasswordVisible,
                          onTogglePassword: () {
                            setState(() {
                              _isPasswordVisible = !_isPasswordVisible;
                            });
                          },
                          textInputAction: TextInputAction.done,
                          onSubmitted: (_) =>
                              auth.isLoading ? null : _submitLogin(),
                        ),

                        const SizedBox(height: 26),

                        // MASUK Button
                        SizedBox(
                          width: double.infinity,
                          child: ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.figmaCoffee,
                              foregroundColor: Colors.white,
                              elevation: 0,
                              minimumSize: const Size(double.infinity, 52),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 20,
                                vertical: 14,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                              ),
                            ),
                            onPressed: auth.isLoading ? null : _submitLogin,
                            child: auth.isLoading
                                ? const SizedBox(
                                    width: 22,
                                    height: 22,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.2,
                                      color: Colors.white,
                                      semanticsLabel: 'Memuat proses masuk',
                                    ),
                                  )
                                : Text(
                                    'MASUK',
                                    textAlign: TextAlign.center,
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 0.5,
                                    ),
                                  ),
                          ),
                        ),

                        const SizedBox(height: 22),

                        // Divider: Atau masuk dengan
                        Row(
                          children: [
                            const Expanded(
                              child: Divider(
                                color: AppColors.borderSubtle,
                                thickness: 1,
                              ),
                            ),
                            Flexible(
                              flex: 0,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                ),
                                child: Text(
                                  'Atau masuk dengan',
                                  textAlign: TextAlign.center,
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                    color: AppColors.textMuted,
                                  ),
                                ),
                              ),
                            ),
                            const Expanded(
                              child: Divider(
                                color: AppColors.borderSubtle,
                                thickness: 1,
                              ),
                            ),
                          ],
                        ),

                        const SizedBox(height: 18),

                        // Social Auth Button: Google (Centered, OTP Removed)
                        SocialAuthRow(
                          onGoogleTap: () {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Login via Google belum diaktifkan.',
                                ),
                                backgroundColor: AppColors.roastedCoffee,
                              ),
                            );
                          },
                        ),

                        const SizedBox(height: 26),

                        // Bottom Register Redirect Link
                        Center(
                          child: Semantics(
                            button: true,
                            child: Material(
                              color: Colors.transparent,
                              child: InkWell(
                                borderRadius: BorderRadius.circular(12),
                                onTap: () {
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => const RegisterScreen(),
                                    ),
                                  );
                                },
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    minWidth: 44,
                                    minHeight: 44,
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 10,
                                    ),
                                    child: Center(
                                      widthFactor: 1.0,
                                      heightFactor: 1.0,
                                      child: Text.rich(
                                        textAlign: TextAlign.center,
                                        TextSpan(
                                          text: 'Belum punya akun? ',
                                          style: GoogleFonts.plusJakartaSans(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w500,
                                            color: AppColors.textMuted,
                                          ),
                                          children: [
                                            TextSpan(
                                              text: 'Daftar Sekarang',
                                              style:
                                                  GoogleFonts.plusJakartaSans(
                                                    fontSize: 13,
                                                    fontWeight: FontWeight.w700,
                                                    color:
                                                        AppColors.figmaCoffee,
                                                  ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),

                        const SizedBox(height: 16),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildQuickRoleChip(String label, String email) {
    return Semantics(
      button: true,
      label: 'Masuk demo $label',
      child: Material(
        color: AppColors.figmaSoftCream,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () {
            _emailController.text = email;
            _passwordController.text = '123456';
            _submitLogin();
          },
          child: Container(
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFF9A8577)),
            ),
            child: Center(
              widthFactor: 1.0,
              heightFactor: 1.0,
              child: Text(
                label,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppColors.figmaCoffee,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
