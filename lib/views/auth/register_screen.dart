import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import '../../core/constants/app_colors.dart';
import '../../providers/auth_provider.dart';
import '../../providers/order_provider.dart';
import '../customer/customer_main_screen.dart';
import 'login_screen.dart';
import 'widgets/auth_text_field.dart';
import 'widgets/social_auth_button.dart';

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  bool _isPasswordVisible = false;
  bool _isConfirmPasswordVisible = false;
  bool _isSubmitting = false;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  Future<void> _submitRegister() async {
    final email = _emailController.text.trim();
    final password = _passwordController.text;
    final confirmPassword = _confirmPasswordController.text;

    if (email.isEmpty || password.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Email dan password wajib diisi.'),
          backgroundColor: AppColors.berryRed,
        ),
      );
      return;
    }

    if (password != confirmPassword) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Verifikasi password tidak cocok.'),
          backgroundColor: AppColors.berryRed,
        ),
      );
      return;
    }

    if (_isSubmitting) return;
    _isSubmitting = true;
    final auth = context.read<AuthProvider>();
    final orderProvider = context.read<OrderProvider>();
    final bool success;
    try {
      success = await auth.registerWithEmail(
        email: email,
        password: password,
      );
    } finally {
      _isSubmitting = false;
    }

    if (!mounted) return;

    if (success) {
      orderProvider.syncAfterLogin(auth.currentProfile).catchError((_) {});
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => const CustomerMainScreen()),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            auth.errorMessage ?? 'Pendaftaran gagal! Silakan coba lagi.',
          ),
          backgroundColor: AppColors.berryRed,
        ),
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
                        // Top Back Button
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
                                onTap: () => Navigator.maybePop(context),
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
                          'Belum memiliki akun? Silakan daftar untuk melanjutkan pesanan Anda.',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 14,
                            fontWeight: FontWeight.w400,
                            height: 1.35,
                            color: AppColors.textMuted,
                          ),
                        ),

                        const SizedBox(height: 28),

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
                          textInputAction: TextInputAction.next,
                        ),

                        const SizedBox(height: 18),

                        AuthTextField(
                          label: 'Verifikasi Password',
                          hintText: '••••••••',
                          controller: _confirmPasswordController,
                          isPassword: true,
                          isPasswordVisible: _isConfirmPasswordVisible,
                          onTogglePassword: () {
                            setState(() {
                              _isConfirmPasswordVisible =
                                  !_isConfirmPasswordVisible;
                            });
                          },
                          textInputAction: TextInputAction.done,
                          onSubmitted: (_) =>
                              auth.isLoading ? null : _submitRegister(),
                        ),

                        const SizedBox(height: 24),

                        // DAFTAR Button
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
                            onPressed: auth.isLoading ? null : _submitRegister,
                            child: auth.isLoading
                                ? const SizedBox(
                                    width: 22,
                                    height: 22,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.2,
                                      color: Colors.white,
                                      semanticsLabel:
                                          'Memuat proses pendaftaran',
                                    ),
                                  )
                                : Text(
                                    'DAFTAR',
                                    textAlign: TextAlign.center,
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 0.5,
                                    ),
                                  ),
                          ),
                        ),

                        const SizedBox(height: 20),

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
                                  'Pendaftaran via Google belum diaktifkan.',
                                ),
                                backgroundColor: AppColors.roastedCoffee,
                              ),
                            );
                          },
                        ),

                        const SizedBox(height: 22),

                        // Bottom Login Redirect Link
                        Center(
                          child: Semantics(
                            button: true,
                            child: Material(
                              color: Colors.transparent,
                              child: InkWell(
                                borderRadius: BorderRadius.circular(12),
                                onTap: () {
                                  Navigator.pushReplacement(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => const LoginScreen(),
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
                                          text: 'Sudah memiliki akun? ',
                                          style: GoogleFonts.plusJakartaSans(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w500,
                                            color: AppColors.textMuted,
                                          ),
                                          children: [
                                            TextSpan(
                                              text: 'Masuk/Login Sekarang',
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
}

