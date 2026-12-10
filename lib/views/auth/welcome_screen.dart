import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import '../../core/constants/app_colors.dart';
import '../../providers/auth_provider.dart';
import '../../providers/order_provider.dart';
import '../../services/auth_service.dart';
import '../customer/customer_main_screen.dart';
import 'auth_flow_helper.dart';
import 'login_screen.dart';

class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({super.key});

  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen> {
  bool _hasRedirectedSession = false;

  @override
  void initState() {
    super.initState();
    AuthService.instance.profileNotifier.addListener(_handleRestoredSession);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _handleRestoredSession();
    });
  }

  @override
  void dispose() {
    AuthService.instance.profileNotifier.removeListener(_handleRestoredSession);
    super.dispose();
  }

  void _handleRestoredSession() {
    if (!mounted || _hasRedirectedSession) return;
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return;
    final profile = AuthService.instance.currentProfile;
    if (profile == null) return;

    _hasRedirectedSession = true;
    context.read<OrderProvider>().syncAfterLogin(profile).catchError((_) {});
    navigateForAuthProfile(context, profile);
  }

  Future<void> _continueAsGuest(BuildContext context) async {
    _hasRedirectedSession = true;
    final auth = context.read<AuthProvider>();
    final success = await auth.loginAsGuest();
    if (!context.mounted) return;

    if (success) {
      try {
        await context.read<OrderProvider>().syncAfterLogin(
          auth.currentProfile,
        );
      } catch (_) {}
      if (!context.mounted) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => const CustomerMainScreen()),
      );
    } else {
      _hasRedirectedSession = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      backgroundColor: AppColors.figmaCreamBg,
      body: AnnotatedRegion(
        value: const SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: Brightness.light,
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final viewportHeight = constraints.maxHeight;

            final double contentMaxWidth;
            final double horizontalPadding;
            final double heroHeight;
            if (width < 600) {
              contentMaxWidth = double.infinity;
              horizontalPadding = width < 360 ? 20.0 : 28.0;
              heroHeight = (viewportHeight * 0.46).clamp(200.0, 420.0);
            } else if (width <= 1024) {
              contentMaxWidth = 460.0;
              horizontalPadding = 32.0;
              heroHeight = (viewportHeight * 0.44).clamp(220.0, 430.0);
            } else {
              contentMaxWidth = 480.0;
              horizontalPadding = 40.0;
              heroHeight = (viewportHeight * 0.42).clamp(240.0, 440.0);
            }

            return SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: viewportHeight),
                child: IntrinsicHeight(
                  child: Column(
                    children: [
                      // Top Hero Image with Smooth Gradient Blend & Floating Badge
                      ExcludeSemantics(
                        child: SizedBox(
                          height: heroHeight,
                          width: double.infinity,
                          child: Stack(
                            clipBehavior: Clip.none,
                            alignment: Alignment.topCenter,
                            children: [
                              // Coffee Shop Interior Image with Gradient Mask
                              Positioned.fill(
                                child: ShaderMask(
                                  shaderCallback: (rect) {
                                    return const LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      colors: [
                                        Colors.black,
                                        Colors.black,
                                        Colors.black87,
                                        Colors.transparent,
                                      ],
                                      stops: [0.0, 0.45, 0.75, 1.0],
                                    ).createShader(rect);
                                  },
                                  blendMode: BlendMode.dstIn,
                                  child: Image.asset(
                                    'assets/images/cafe_hero.png',
                                    fit: BoxFit.cover,
                                    alignment: Alignment.topCenter,
                                    errorBuilder: (_, __, ___) => Image.asset(
                                      'public/icons/cafe_hero.png',
                                      fit: BoxFit.cover,
                                      alignment: Alignment.topCenter,
                                    ),
                                  ),
                                ),
                              ),

                              // Floating Steaming Coffee Badge (Overlapping Bottom)
                              Positioned(
                                bottom: 0,
                                child: Container(
                                  width: 80,
                                  height: 80,
                                  decoration: BoxDecoration(
                                    color: AppColors.figmaCoffee,
                                    borderRadius: BorderRadius.circular(24),
                                    boxShadow: const [
                                      BoxShadow(
                                        color: Color(0x47563A2E),
                                        blurRadius: 20,
                                        offset: Offset(0, 10),
                                      ),
                                    ],
                                  ),
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(24),
                                    child: Image.asset(
                                      'public/icons/coffi_badge_logo.png',
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, __, ___) => Image.asset(
                                        'public/icons/icon.png',
                                        fit: BoxFit.cover,
                                        errorBuilder: (_, __, ___) =>
                                            const Center(
                                              child: Icon(
                                                Icons.coffee_rounded,
                                                color: Colors.white,
                                                size: 38,
                                              ),
                                            ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),

                      const SizedBox(height: 22),

                      // Typography: Brand & Tagline
                      Center(
                        child: ConstrainedBox(
                          constraints: BoxConstraints(maxWidth: contentMaxWidth),
                          child: Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: horizontalPadding,
                            ),
                            child: Column(
                              children: [
                                Text(
                                  'COFFI',
                                  textAlign: TextAlign.center,
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 32,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.6,
                                    color: AppColors.figmaCoffee,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  'Coffee & Specialty – Freshly Brewed\nfor Your Day',
                                  textAlign: TextAlign.center,
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w500,
                                    height: 1.35,
                                    color: AppColors.figmaHazelnut,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),

                      const Expanded(child: SizedBox(height: 24)),

                      // Action Buttons
                      Center(
                        child: ConstrainedBox(
                          constraints: BoxConstraints(maxWidth: contentMaxWidth),
                          child: Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: horizontalPadding,
                            ),
                            child: Column(
                              children: [
                                // MASUK / DAFTAR Button
                                SizedBox(
                                  width: double.infinity,
                                  child: ElevatedButton(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: AppColors.figmaCoffee,
                                      foregroundColor: Colors.white,
                                      elevation: 0,
                                      minimumSize: const Size(
                                        double.infinity,
                                        54,
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 20,
                                        vertical: 14,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(16),
                                      ),
                                    ),
                                    onPressed: () {
                                      Navigator.push(
                                        context,
                                        MaterialPageRoute(
                                          builder: (_) => const LoginScreen(),
                                        ),
                                      );
                                    },
                                    child: Text(
                                      'MASUK / DAFTAR',
                                      textAlign: TextAlign.center,
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: 0.5,
                                      ),
                                    ),
                                  ),
                                ),

                                const SizedBox(height: 14),

                                // Guest Mode Text Button
                                Consumer<AuthProvider>(
                                  builder: (context, auth, _) {
                                    return SizedBox(
                                      width: double.infinity,
                                      child: TextButton(
                                        onPressed: auth.isLoading
                                            ? null
                                            : () => _continueAsGuest(context),
                                        style: TextButton.styleFrom(
                                          minimumSize: const Size(
                                            double.infinity,
                                            48,
                                          ),
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 12,
                                            horizontal: 16,
                                          ),
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(
                                              14,
                                            ),
                                          ),
                                        ),
                                        child: auth.isLoading
                                            ? const SizedBox(
                                                width: 20,
                                                height: 20,
                                                child:
                                                    CircularProgressIndicator(
                                                      strokeWidth: 2,
                                                      color: AppColors
                                                          .figmaHazelnut,
                                                      semanticsLabel:
                                                          'Memuat mode tamu',
                                                    ),
                                              )
                                            : Text(
                                                'Lanjutkan sebagai Tamu (Guest Mode)',
                                                textAlign: TextAlign.center,
                                                style:
                                                    GoogleFonts.plusJakartaSans(
                                                      fontSize: 14,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color: AppColors
                                                          .figmaHazelnut,
                                                    ),
                                              ),
                                      ),
                                    );
                                  },
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),

                      SizedBox(height: 24 + bottomInset),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
