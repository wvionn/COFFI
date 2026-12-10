import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../core/constants/supabase_config.dart';
import '../models/profile_model.dart';
import 'supabase_service.dart';

class AuthService {
  static final AuthService instance = AuthService._internal();
  AuthService._internal();

  ProfileModel? _currentProfile;
  bool _signedInWithGoogle = false;
  bool _authListenerInitialized = false;
  ProfileModel? get currentProfile => _currentProfile;
  final ValueNotifier<ProfileModel?> profileNotifier =
      ValueNotifier<ProfileModel?>(null);

  void _setCurrentProfile(ProfileModel? profile) {
    _currentProfile = profile;
    profileNotifier.value = profile;
  }

  /// Restores any active Supabase Auth session (e.g. after Web OAuth redirect)
  /// and subscribes to auth state changes once.
  Future<ProfileModel?> initAuthListenerAndRestore() async {
    final sb = SupabaseService.instance;
    if (!sb.isConnected) return null;

    if (!_authListenerInitialized) {
      _authListenerInitialized = true;
      sb.client.auth.onAuthStateChange.listen((data) async {
        if (data.event == AuthChangeEvent.signedIn &&
            data.session?.user != null &&
            _currentProfile?.id != data.session!.user.id) {
          try {
            await _resolveSupabaseProfile(data.session!.user);
          } catch (e) {
            debugPrint('Error resolving profile on auth state change: $e');
          }
        } else if (data.event == AuthChangeEvent.signedOut) {
          _signedInWithGoogle = false;
          _setCurrentProfile(null);
        }
      });
    }

    final currentUser = sb.client.auth.currentUser;
    if (currentUser != null && _currentProfile == null) {
      try {
        return await _resolveSupabaseProfile(currentUser);
      } catch (e) {
        debugPrint('Error restoring Supabase session: $e');
      }
    }
    return _currentProfile;
  }

  // Demo accounts for fast testing & presentation
  final List<ProfileModel> _demoStaffList = [
    ProfileModel(
      id: 'admin_1',
      fullName: 'Ronald (Owner)',
      role: 'admin',
      email: 'admin@coffi.com',
      phone: '081234567890',
      isActive: true,
    ),
    ProfileModel(
      id: 'kasir_1',
      fullName: 'Siti Rahma',
      role: 'kasir',
      email: 'kasir@coffi.com',
      phone: '081234567891',
      isActive: true,
    ),
    ProfileModel(
      id: 'dapur_1',
      fullName: 'Budi Santoso (Barista)',
      role: 'dapur',
      email: 'dapur@coffi.com',
      phone: '081234567892',
      isActive: true,
    ),
    ProfileModel(
      id: 'user_1',
      fullName: 'Aviona (Pelanggan)',
      role: 'user',
      email: 'user@coffi.com',
      phone: '081298765432',
      isActive: true,
    ),
  ];

  List<ProfileModel> get demoStaffList => List.unmodifiable(_demoStaffList);

  void addOrUpdateStaff({
    required String fullName,
    required String role,
    required String email,
  }) {
    final lower = email.toLowerCase();
    final existingIndex = _demoStaffList.indexWhere(
      (s) => s.email?.toLowerCase() == lower,
    );
    if (existingIndex != -1) {
      _demoStaffList[existingIndex] = _demoStaffList[existingIndex].copyWith(
        fullName: fullName,
        role: role,
        email: email,
      );
    } else {
      _demoStaffList.add(
        ProfileModel(
          id: 'staff_${DateTime.now().millisecondsSinceEpoch}',
          fullName: fullName,
          role: role,
          email: email,
          isActive: true,
        ),
      );
    }
  }

  void setStaffActive(String staffId, bool isActive) {
    final idx = _demoStaffList.indexWhere((s) => s.id == staffId);
    if (idx != -1) {
      _demoStaffList[idx] = _demoStaffList[idx].copyWith(isActive: isActive);
    }
    final sb = SupabaseService.instance;
    if (sb.isConnected) {
      sb.client
          .from('profiles')
          .update({'is_active': isActive})
          .eq('id', staffId)
          .catchError((e) {
            debugPrint('Error setStaffActive: $e');
          });
    }
  }

  void deleteStaff(String staffId) {
    _demoStaffList.removeWhere((s) => s.id == staffId);
    final sb = SupabaseService.instance;
    if (sb.isConnected) {
      sb.client.from('profiles').delete().eq('id', staffId).catchError((e) {
        debugPrint('Error deleteStaff: $e');
      });
    }
  }

  String? _inferStaffRoleFromEmail(String email) {
    final lower = email.trim().toLowerCase();
    if (lower.contains('admin') || lower.contains('owner')) return 'admin';
    if (lower.contains('dapur') ||
        lower.contains('barista') ||
        lower.contains('kitchen')) {
      return 'dapur';
    }
    if (lower.contains('kasir') || lower.contains('cashier')) return 'kasir';
    return null;
  }

  /// Register new customer account via Supabase or demo mode
  Future<ProfileModel?> signUpWithEmail({
    required String email,
    required String password,
    String? fullName,
  }) async {
    final sb = SupabaseService.instance;
    final name = fullName?.trim().isNotEmpty == true
        ? fullName!.trim()
        : email.split('@').first;

    if (sb.isConnected) {
      try {
        final res = await sb.client.auth.signUp(
          email: email,
          password: password,
          data: {'full_name': name, 'role': 'user'},
        );
        if (res.user != null) {
          final newProfile = ProfileModel(
            id: res.user!.id,
            fullName: name,
            role: 'user',
            email: email,
            isActive: true,
          );
          await sb.upsertProfileResilient(newProfile.toMap());
          _setCurrentProfile(newProfile);
          await sb.refreshRealtimeSubscriptions();
          return _currentProfile;
        }
      } catch (e) {
        debugPrint('Auth signUpWithEmail error: $e');
        rethrow;
      }
    }

    // Demo/offline register fallback
    final newDemoUser = ProfileModel(
      id: 'user_${DateTime.now().millisecondsSinceEpoch}',
      fullName: name,
      role: 'user',
      email: email,
      isActive: true,
    );
    _demoStaffList.add(newDemoUser);
    _setCurrentProfile(newDemoUser);
    return _currentProfile;
  }

  /// Guest Login Mode
  Future<ProfileModel> signInAsGuest() async {
    final guestProfile = ProfileModel(
      id: 'guest_${DateTime.now().millisecondsSinceEpoch}',
      fullName: 'Tamu (Guest)',
      role: 'user',
      email: 'guest@coffi.com',
      isActive: true,
    );
    _setCurrentProfile(guestProfile);
    return guestProfile;
  }

  Future<void> _syncAuthenticatedStaffMetadataAndProfile(
    SupabaseService sb,
    ProfileModel profile,
  ) async {
    try {
      await sb.upsertProfileResilient(profile.toMap());
    } catch (err) {
      debugPrint('Notice: could not upsert profile: $err');
    }
    try {
      await sb.client.auth.updateUser(
        UserAttributes(
          data: {'role': profile.role, 'full_name': profile.fullName},
        ),
      );
    } catch (_) {}
  }

  /// Login via Supabase Auth (Email & Password)
  Future<ProfileModel?> signInWithEmail({
    required String email,
    required String password,
  }) async {
    final cleanEmail = email.trim().toLowerCase();
    final isDemoAccount = _demoStaffList.any(
      (u) => u.isActive && u.email?.toLowerCase() == cleanEmail,
    );
    final sb = SupabaseService.instance;
    if (sb.isConnected) {
      try {
        final res = await sb.client.auth.signInWithPassword(
          email: cleanEmail,
          password: password,
        );
        if (res.user != null) {
          return await _resolveSupabaseProfile(
            res.user!,
            fallbackEmail: cleanEmail,
          );
        }
      } catch (e) {
        debugPrint('Auth signInWithEmail error: $e');
        // If it's a demo account and not yet registered in Supabase Auth, fall back gracefully
        if (isDemoAccount) {
          try {
            await sb.client.auth.signOut().timeout(const Duration(seconds: 3));
          } catch (_) {}
          debugPrint('Falling back to local demo profile for $cleanEmail');
          final matched = _demoStaffList
              .where((u) => u.isActive && u.email?.toLowerCase() == cleanEmail)
              .toList();
          if (matched.isNotEmpty) {
            _setCurrentProfile(matched.first);
            await sb.refreshRealtimeSubscriptions();
            return _currentProfile;
          }
        }
        rethrow;
      }
    }

    // Demo email login fallback: match registered demo staff by email
    final lower = email.toLowerCase();
    final matchedAny = _demoStaffList
        .where((u) => u.email?.toLowerCase() == lower)
        .toList();
    if (matchedAny.isNotEmpty) {
      if (!matchedAny.first.isActive) return null;
      _setCurrentProfile(matchedAny.first);
      return _currentProfile;
    }

    // Otherwise pick role by keyword in the email
    if (lower.contains('admin')) {
      _setCurrentProfile(_demoStaffList[0]);
    } else if (lower.contains('dapur') || lower.contains('barista')) {
      _setCurrentProfile(_demoStaffList[2]);
    } else if (lower.contains('user') ||
        lower.contains('pelanggan') ||
        lower.contains('customer')) {
      _setCurrentProfile(_demoStaffList[3]);
    } else {
      _setCurrentProfile(_demoStaffList[1]);
    }
    return _currentProfile;
  }

  /// Login / Register via Google.
  /// - On Web (`kIsWeb`), redirects via Supabase OAuth (`signInWithOAuth`).
  /// - On Android/iOS, uses native `GoogleSignIn` + `signInWithIdToken`.
  /// Returns `null` without throwing when cancelled or redirecting.
  Future<ProfileModel?> signInWithGoogle() async {
    final sb = SupabaseService.instance;
    if (!sb.isConnected) {
      throw Exception(
        'Supabase belum terkonfigurasi. Pastikan SUPABASE_URL dan SUPABASE_ANON_KEY di .env sudah diisi.',
      );
    }

    if (kIsWeb) {
      try {
        final launched = await sb.client.auth.signInWithOAuth(
          OAuthProvider.google,
          redirectTo: Uri.base.origin,
        );
        if (!launched) {
          throw Exception('Gagal membuka halaman login Google.');
        }
        return null;
      } catch (e) {
        debugPrint('Auth web signInWithOAuth error: $e');
        rethrow;
      }
    }

    final isMobile = defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;
    if (!isMobile) {
      throw Exception(
        'Login Google didukung di Android, iOS, dan Browser (Web).',
      );
    }

    if (!SupabaseConfig.isGoogleConfigured()) {
      throw Exception('GOOGLE_WEB_CLIENT_ID belum diisi di file .env.');
    }

    try {
      final iosClientId = SupabaseConfig.googleIosClientId.trim();
      final googleSignIn = GoogleSignIn(
        serverClientId: SupabaseConfig.googleWebClientId.trim(),
        clientId: defaultTargetPlatform == TargetPlatform.iOS &&
                iosClientId.isNotEmpty
            ? iosClientId
            : null,
        scopes: const ['email', 'profile'],
      );

      final googleUser = await googleSignIn.signIn();
      if (googleUser == null) {
        return null;
      }

      final googleAuth = await googleUser.authentication;
      final idToken = googleAuth.idToken;
      if (idToken == null || idToken.isEmpty) {
        throw Exception(
          'Gagal mendapatkan Google ID Token. Pastikan GOOGLE_WEB_CLIENT_ID di .env adalah Client ID tipe Web Application.',
        );
      }

      final res = await sb.client.auth.signInWithIdToken(
        provider: OAuthProvider.google,
        idToken: idToken,
        accessToken: googleAuth.accessToken,
      );

      if (res.user == null) {
        throw Exception('Autentikasi Google ke Supabase gagal.');
      }

      final profile = await _resolveSupabaseProfile(
        res.user!,
        fallbackName: googleUser.displayName,
        fallbackEmail: googleUser.email,
      );
      _signedInWithGoogle = true;
      return profile;
    } on PlatformException catch (e) {
      debugPrint('Google Sign-In PlatformException: ${e.code} - ${e.message}');
      if (e.code == GoogleSignIn.kSignInCanceledError) {
        return null;
      }
      final details = '${e.code} ${e.message ?? ''}'.toLowerCase();
      if (details.contains('10:') || details.contains('developer_error')) {
        throw Exception(
          'Konfigurasi Google Sign-In Android belum cocok (Error 10). Periksa SHA-1 dan package name com.cafeku.cafeku di Google Cloud Console.',
        );
      }
      if (details.contains('network')) {
        throw Exception('Koneksi internet bermasalah saat login Google.');
      }
      throw Exception('Login Google gagal: ${e.message ?? e.code}');
    } catch (e) {
      debugPrint('Auth signInWithGoogle error: $e');
      rethrow;
    }
  }

  Future<ProfileModel?> _resolveSupabaseProfile(
    User user, {
    String? fallbackName,
    String? fallbackEmail,
  }) async {
    final sb = SupabaseService.instance;
    final cleanEmail = (user.email ?? fallbackEmail ?? '').trim().toLowerCase();

    final profileData = await sb.client
        .from('profiles')
        .select()
        .eq('id', user.id)
        .maybeSingle();

    final inferredRole =
        cleanEmail.isNotEmpty ? _inferStaffRoleFromEmail(cleanEmail) : null;

    if (profileData != null) {
      final profile = ProfileModel.fromMap(profileData);
      if (!profile.isActive) {
        await sb.client.auth.signOut();
        throw Exception('Akun Anda sedang dinonaktifkan. Hubungi admin.');
      }
      final effectiveProfile =
          (inferredRole != null &&
              profile.role.toLowerCase().trim() != inferredRole)
          ? profile.copyWith(role: inferredRole, email: cleanEmail)
          : ((profile.email == null || profile.email!.isEmpty) &&
                    cleanEmail.isNotEmpty
                ? profile.copyWith(email: cleanEmail)
                : profile);
      _setCurrentProfile(effectiveProfile);
      if (effectiveProfile.role != profile.role ||
          profile.email != effectiveProfile.email) {
        await _syncAuthenticatedStaffMetadataAndProfile(sb, effectiveProfile);
      }
      await sb.refreshRealtimeSubscriptions();
      return _currentProfile;
    }

    String resolvedRole = 'user';
    final metaName =
        user.userMetadata?['full_name'] ?? user.userMetadata?['name'];
    String resolvedName = (metaName != null && metaName.toString().trim().isNotEmpty)
        ? metaName.toString().trim()
        : (fallbackName?.trim().isNotEmpty == true
              ? fallbackName!.trim()
              : (cleanEmail.isNotEmpty ? cleanEmail.split('@').first : 'Pelanggan'));

    if (user.userMetadata?['role'] != null) {
      resolvedRole = user.userMetadata!['role'].toString().toLowerCase();
    }
    if (inferredRole != null && resolvedRole != inferredRole) {
      resolvedRole = inferredRole;
    }
    if (cleanEmail.isNotEmpty) {
      final matchedDemo = _demoStaffList
          .where((s) => s.email?.toLowerCase() == cleanEmail)
          .toList();
      if (matchedDemo.isNotEmpty) {
        if (inferredRole == null && user.userMetadata?['role'] == null) {
          resolvedRole = matchedDemo.first.role;
        }
        resolvedName = matchedDemo.first.fullName;
      }
    }

    final newProfile = ProfileModel(
      id: user.id,
      fullName: resolvedName,
      role: resolvedRole,
      email: cleanEmail.isNotEmpty ? cleanEmail : null,
      isActive: true,
    );
    _setCurrentProfile(newProfile);
    await _syncAuthenticatedStaffMetadataAndProfile(sb, newProfile);
    await sb.refreshRealtimeSubscriptions();
    return _currentProfile;
  }

  /// Admin: Fetch all staff profiles
  Future<List<ProfileModel>> fetchStaffList() async {
    final sb = SupabaseService.instance;
    if (sb.isConnected) {
      try {
        final data = await sb.client
            .from('profiles')
            .select()
            .order('full_name');
        return (data as List).map((e) => ProfileModel.fromMap(e)).toList();
      } catch (e) {
        debugPrint('Error fetchStaffList: $e');
      }
    }
    return List.from(_demoStaffList);
  }

  /// Admin: Add or update staff
  Future<bool> saveStaff(ProfileModel staff) async {
    final sb = SupabaseService.instance;
    if (sb.isConnected) {
      try {
        await sb.client.from('profiles').upsert(staff.toMap());
        return true;
      } catch (e) {
        debugPrint('Error saveStaff: $e');
      }
    }

    final index = _demoStaffList.indexWhere((s) => s.id == staff.id);
    if (index != -1) {
      _demoStaffList[index] = staff;
    } else {
      _demoStaffList.add(staff);
    }
    return true;
  }

  Future<ProfileModel?> updateCurrentProfile({
    required String fullName,
    String? phone,
  }) async {
    final cleanName = fullName.trim();
    if (cleanName.isEmpty) return _currentProfile;

    final cleanPhone = phone?.trim();
    final existing = _currentProfile;
    if (existing == null) return null;

    final updated = existing.copyWith(
      fullName: cleanName,
      phone: cleanPhone != null && cleanPhone.isNotEmpty ? cleanPhone : null,
    );
    _setCurrentProfile(updated);

    final idx = _demoStaffList.indexWhere((s) => s.id == existing.id);
    if (idx != -1) {
      _demoStaffList[idx] = updated;
    }

    final sb = SupabaseService.instance;
    if (sb.isConnected) {
      final isUuid = RegExp(
        r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
      ).hasMatch(existing.id);
      if (isUuid) {
        try {
          await sb.client
              .from('profiles')
              .update({
                'full_name': updated.fullName,
                'phone': updated.phone,
                'updated_at': DateTime.now().toUtc().toIso8601String(),
              })
              .eq('id', existing.id);
        } catch (e) {
          debugPrint('Notice: update profile in Supabase failed: $e');
        }
      }
    }
    return _currentProfile;
  }

  Future<bool> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    if (newPassword.trim().length < 6) {
      throw ArgumentError('Kata sandi baru minimal 6 karakter.');
    }
    final sb = SupabaseService.instance;
    if (sb.isConnected && sb.client.auth.currentUser != null) {
      await sb.client.auth.updateUser(
        UserAttributes(password: newPassword.trim()),
      );
      return true;
    }
    // Demo / Guest / offline mode fallback
    return true;
  }

  Future<void> signOut() async {
    final sb = SupabaseService.instance;
    if (sb.isConnected) {
      try {
        await sb.client.auth.signOut();
      } catch (_) {}
    }
    if (_signedInWithGoogle &&
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS)) {
      try {
        await GoogleSignIn().signOut();
      } catch (_) {}
    }
    _signedInWithGoogle = false;
    _setCurrentProfile(null);
    if (sb.isConnected) {
      await sb.refreshRealtimeSubscriptions();
    }
  }
}
