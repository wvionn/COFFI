import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/profile_model.dart';
import 'supabase_service.dart';

class AuthService {
  static final AuthService instance = AuthService._internal();
  AuthService._internal();

  static const String _avatarPrefsPrefix = 'cafeku_profile_avatar_v1_';
  static const Duration _authTimeout = Duration(seconds: 15);
  static const Duration _profileSyncTimeout = Duration(seconds: 6);

  bool get _isFlutterTest =>
      !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');

  String _avatarKeyForId(String id) => '$_avatarPrefsPrefix${id.trim()}';
  String _avatarKeyForEmail(String email) =>
      '${_avatarPrefsPrefix}email_${email.trim().toLowerCase()}';

  Future<String?> _loadLocalAvatar({String? id, String? email}) async {
    if (_isFlutterTest) return null;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (id != null && id.trim().isNotEmpty) {
        final byId = prefs.getString(_avatarKeyForId(id));
        if (byId != null && byId.trim().isNotEmpty) return byId.trim();
      }
      if (email != null &&
          email.trim().isNotEmpty &&
          email.trim().toLowerCase() != 'guest@coffi.com') {
        final byEmail = prefs.getString(_avatarKeyForEmail(email));
        if (byEmail != null && byEmail.trim().isNotEmpty) return byEmail.trim();
      }
    } catch (_) {}
    return null;
  }

  Future<void> _saveLocalAvatar(ProfileModel profile, String? avatarUrl) async {
    if (_isFlutterTest) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final cleanAvatar = avatarUrl?.trim() ?? '';
      final hasEmail =
          profile.email != null &&
          profile.email!.trim().isNotEmpty &&
          profile.email!.trim().toLowerCase() != 'guest@coffi.com';

      if (cleanAvatar.isEmpty) {
        await prefs.remove(_avatarKeyForId(profile.id));
        if (hasEmail) {
          await prefs.remove(_avatarKeyForEmail(profile.email!));
        }
      } else {
        await prefs.setString(_avatarKeyForId(profile.id), cleanAvatar);
        if (hasEmail) {
          await prefs.setString(
            _avatarKeyForEmail(profile.email!),
            cleanAvatar,
          );
        }
      }
    } catch (_) {}
  }

  Future<ProfileModel> _hydrateAvatar(
    ProfileModel profile, {
    String? metadataAvatarUrl,
  }) async {
    final existing = profile.avatarUrl?.trim();
    if (existing != null && existing.isNotEmpty) {
      await _saveLocalAvatar(profile, existing);
      return profile;
    }
    final meta = metadataAvatarUrl?.trim();
    if (meta != null && meta.isNotEmpty) {
      final hydrated = profile.copyWith(avatarUrl: meta);
      await _saveLocalAvatar(hydrated, meta);
      return hydrated;
    }
    final local = await _loadLocalAvatar(id: profile.id, email: profile.email);
    if (local != null && local.isNotEmpty) {
      return profile.copyWith(avatarUrl: local);
    }
    return profile;
  }

  ProfileModel? _currentProfile;
  ProfileModel? get currentProfile => _currentProfile;
  final ValueNotifier<ProfileModel?> profileNotifier =
      ValueNotifier<ProfileModel?>(null);

  void _setCurrentProfile(ProfileModel? profile) {
    _currentProfile = profile;
    profileNotifier.value = profile;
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
        final cleanEmail = email.trim().toLowerCase();
        final res = await sb.client.auth
            .signUp(
              email: cleanEmail,
              password: password,
              data: {'full_name': name, 'role': 'user'},
            )
            .timeout(_authTimeout);
        if (res.user != null) {
          final newProfile = ProfileModel(
            id: res.user!.id,
            fullName: name,
            role: 'user',
            email: cleanEmail,
            isActive: true,
          );
          try {
            await sb.upsertProfileResilient(
              newProfile.toMap(),
              timeout: _profileSyncTimeout,
            );
          } catch (profileErr) {
            debugPrint(
              'Notice: profile upsert skipped after signup: $profileErr',
            );
          }
          _setCurrentProfile(newProfile);
          unawaited(sb.refreshRealtimeSubscriptions());
          return _currentProfile;
        }
      } on TimeoutException {
        debugPrint('Auth signUpWithEmail timed out.');
        throw Exception(
          'Koneksi ke server terlalu lama (timeout). Periksa internet Anda lalu coba lagi.',
        );
      } on AuthException catch (e) {
        debugPrint('Auth signUpWithEmail AuthException: ${e.message}');
        final lower = e.message.toLowerCase();
        if (lower.contains('already registered') ||
            lower.contains('already exists')) {
          throw Exception(
            'Email ini sudah terdaftar. Silakan masuk (Login) menggunakan akun tersebut.',
          );
        }
        if (lower.contains('at least 6')) {
          throw Exception('Password minimal 6 karakter.');
        }
        if (lower.contains('invalid') && lower.contains('email')) {
          throw Exception('Format alamat email tidak valid.');
        }
        throw Exception(e.message);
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
      await sb.upsertProfileResilient(
        profile.toMap(),
        timeout: _profileSyncTimeout,
      );
    } catch (err) {
      debugPrint('Notice: could not upsert profile: $err');
    }
    try {
      await sb.client.auth
          .updateUser(
            UserAttributes(
              data: {'role': profile.role, 'full_name': profile.fullName},
            ),
          )
          .timeout(_profileSyncTimeout);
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
        final res = await sb.client.auth
            .signInWithPassword(
              email: cleanEmail,
              password: password,
            )
            .timeout(_authTimeout);
        if (res.user != null) {
          final metaAvatar = res.user!.userMetadata?['avatar_url']?.toString();
          // Self-heal legacy accounts where a base64 avatar was written into
          // auth.user_metadata (which bloats the JWT Authorization header).
          if (metaAvatar != null &&
              (metaAvatar.startsWith('data:image/') || metaAvatar.length > 512)) {
            await _saveLocalAvatar(
              ProfileModel(
                id: res.user!.id,
                fullName:
                    res.user!.userMetadata?['full_name']?.toString() ??
                    cleanEmail.split('@').first,
                role: 'user',
                email: cleanEmail,
              ),
              metaAvatar,
            );
            try {
              await sb.client.auth
                  .updateUser(UserAttributes(data: {'avatar_url': null}))
                  .timeout(_profileSyncTimeout);
              await sb.client.auth.refreshSession().timeout(
                _profileSyncTimeout,
              );
            } catch (healErr) {
              debugPrint('Notice: auto-heal bloated JWT skipped: $healErr');
            }
          }

          Map<String, dynamic>? profileData;
          try {
            profileData = await sb.client
                .from('profiles')
                .select()
                .eq('id', res.user!.id)
                .maybeSingle()
                .timeout(_profileSyncTimeout);
          } catch (profileFetchErr) {
            debugPrint(
              'Notice: fetch profile during login failed (using auth user fallback): $profileFetchErr',
            );
          }

          final inferredRole = _inferStaffRoleFromEmail(cleanEmail);
          if (profileData != null) {
            final profile = ProfileModel.fromMap(profileData);
            var effectiveProfile =
                (inferredRole != null &&
                    profile.role.toLowerCase().trim() != inferredRole)
                ? profile.copyWith(role: inferredRole, email: cleanEmail)
                : ((profile.email == null || profile.email!.isEmpty)
                      ? profile.copyWith(email: cleanEmail)
                      : profile);
            effectiveProfile = await _hydrateAvatar(
              effectiveProfile,
              metadataAvatarUrl: metaAvatar,
            );
            _setCurrentProfile(effectiveProfile);
            if (effectiveProfile.role != profile.role ||
                profile.email != effectiveProfile.email) {
              unawaited(
                _syncAuthenticatedStaffMetadataAndProfile(sb, effectiveProfile),
              );
            }
            unawaited(sb.refreshRealtimeSubscriptions());
            return _currentProfile;
          } else {
            // Determine role dynamically from metadata, demo list, or email keywords
            String resolvedRole = 'user';
            String resolvedName =
                res.user!.userMetadata?['full_name']?.toString() ??
                email.split('@').first;

            if (res.user!.userMetadata?['role'] != null) {
              resolvedRole = res.user!.userMetadata!['role']
                  .toString()
                  .toLowerCase();
            }
            if (inferredRole != null && resolvedRole != inferredRole) {
              resolvedRole = inferredRole;
            }
            final matchedDemo = _demoStaffList
                .where((s) => s.email?.toLowerCase() == cleanEmail)
                .toList();
            if (matchedDemo.isNotEmpty) {
              if (inferredRole == null &&
                  res.user!.userMetadata?['role'] == null) {
                resolvedRole = matchedDemo.first.role;
              }
              resolvedName = matchedDemo.first.fullName;
            }

            final newProfile = await _hydrateAvatar(
              ProfileModel(
                id: res.user!.id,
                fullName: resolvedName,
                role: resolvedRole,
                email: cleanEmail,
                isActive: true,
              ),
              metadataAvatarUrl: metaAvatar,
            );
            _setCurrentProfile(newProfile);
            unawaited(
              _syncAuthenticatedStaffMetadataAndProfile(sb, newProfile),
            );
            unawaited(sb.refreshRealtimeSubscriptions());
            return _currentProfile;
          }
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
            final hydrated = await _hydrateAvatar(matched.first);
            _setCurrentProfile(hydrated);
            unawaited(sb.refreshRealtimeSubscriptions());
            return _currentProfile;
          }
        }
        if (e is TimeoutException) {
          throw Exception(
            'Koneksi ke server terlalu lama (timeout). Periksa internet Anda lalu coba lagi.',
          );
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
      _setCurrentProfile(await _hydrateAvatar(matchedAny.first));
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
    String? avatarUrl,
    bool clearAvatar = false,
  }) async {
    final cleanName = fullName.trim();
    if (cleanName.isEmpty) return _currentProfile;

    final cleanPhone = phone?.trim();
    final existing = _currentProfile;
    if (existing == null) return null;

    final String? nextAvatar = clearAvatar
        ? null
        : (avatarUrl != null ? avatarUrl.trim() : existing.avatarUrl);
    final updated = existing.copyWith(
      fullName: cleanName,
      phone: cleanPhone != null && cleanPhone.isNotEmpty ? cleanPhone : null,
      avatarUrl: nextAvatar,
      clearAvatarUrl: clearAvatar || (nextAvatar != null && nextAvatar.isEmpty),
    );
    _setCurrentProfile(updated);
    await _saveLocalAvatar(updated, updated.avatarUrl);

    final idx = _demoStaffList.indexWhere((s) => s.id == existing.id);
    if (idx != -1) {
      _demoStaffList[idx] = updated;
    }

    final sb = SupabaseService.instance;
    if (sb.isConnected) {
      // Only store lightweight fields in auth.user_metadata; NEVER put base64
      // image strings into JWT metadata (bloats Authorization header and causes
      // HTTP/CORS 'Failed to fetch' on Supabase REST calls).
      if (sb.client.auth.currentUser != null) {
        final safeMetaAvatar =
            (updated.avatarUrl != null &&
                !updated.avatarUrl!.startsWith('data:image/') &&
                updated.avatarUrl!.length <= 512)
            ? updated.avatarUrl
            : null;
        try {
          await sb.client.auth
              .updateUser(
                UserAttributes(
                  data: {
                    'full_name': updated.fullName,
                    'phone': updated.phone,
                    'avatar_url': safeMetaAvatar,
                  },
                ),
              )
              .timeout(_profileSyncTimeout);
        } catch (e) {
          debugPrint('Notice: update auth metadata failed: $e');
        }
      }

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
              .eq('id', existing.id)
              .timeout(_profileSyncTimeout);
        } catch (e) {
          debugPrint('Notice: update profile in Supabase failed: $e');
        }
        // Best-effort update of avatar_url column if present in public.profiles
        if (avatarUrl != null || clearAvatar) {
          try {
            await sb.client
                .from('profiles')
                .update({'avatar_url': updated.avatarUrl})
                .eq('id', existing.id)
                .timeout(_profileSyncTimeout);
          } catch (_) {}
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
      try {
        await sb.client.auth
            .updateUser(UserAttributes(password: newPassword.trim()))
            .timeout(_authTimeout);
      } on TimeoutException {
        throw Exception(
          'Koneksi ke server terlalu lama (timeout). Periksa internet Anda lalu coba lagi.',
        );
      }
      return true;
    }
    // Demo / Guest / offline mode fallback
    return true;
  }

  Future<void> signOut() async {
    final sb = SupabaseService.instance;
    if (sb.isConnected) {
      try {
        await sb.client.auth.signOut().timeout(const Duration(seconds: 5));
      } catch (_) {}
    }
    _setCurrentProfile(null);
    if (sb.isConnected) {
      unawaited(sb.refreshRealtimeSubscriptions());
    }
  }
}
