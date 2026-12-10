import 'package:flutter/foundation.dart';
import '../models/profile_model.dart';
import '../services/auth_service.dart';

class AuthProvider extends ChangeNotifier {
  final AuthService _authService = AuthService.instance;

  ProfileModel? _currentProfile;
  bool _isLoading = false;
  String? _errorMessage;

  AuthProvider() {
    _currentProfile = _authService.currentProfile;
    _authService.profileNotifier.addListener(_onServiceProfileChanged);
  }

  void _onServiceProfileChanged() {
    final latest = _authService.profileNotifier.value;
    if (_currentProfile?.id != latest?.id ||
        _currentProfile?.role != latest?.role) {
      _currentProfile = latest;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _authService.profileNotifier.removeListener(_onServiceProfileChanged);
    super.dispose();
  }

  ProfileModel? get currentProfile => _currentProfile;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;
  bool get isAuthenticated => _currentProfile != null;

  List<ProfileModel> get demoStaff => _authService.demoStaffList;

  /// Only internal staff roles (Admin, Kasir, Dapur), excluding customers (`user`).
  List<ProfileModel> get internalStaff =>
      _authService.demoStaffList.where((p) => p.isInternalStaff).toList();

  Future<bool> loginWithEmail(String email, String password) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final profile = await _authService.signInWithEmail(email: email, password: password);
      _currentProfile = profile;
      _isLoading = false;
      notifyListeners();
      return profile != null;
    } catch (e) {
      _isLoading = false;
      _errorMessage = e.toString().replaceFirst('Exception: ', '');
      notifyListeners();
      return false;
    }
  }

  Future<bool> registerWithEmail({
    required String email,
    required String password,
    String? fullName,
  }) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final profile = await _authService.signUpWithEmail(
        email: email,
        password: password,
        fullName: fullName,
      );
      _currentProfile = profile;
      _isLoading = false;
      notifyListeners();
      return profile != null;
    } catch (e) {
      _isLoading = false;
      _errorMessage = e.toString().replaceFirst('Exception: ', '');
      notifyListeners();
      return false;
    }
  }

  Future<bool> loginAsGuest() async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final profile = await _authService.signInAsGuest();
      _currentProfile = profile;
      _isLoading = false;
      notifyListeners();
      return true;
    } catch (e) {
      _isLoading = false;
      _errorMessage = e.toString().replaceFirst('Exception: ', '');
      notifyListeners();
      return false;
    }
  }

  Future<bool> loginWithGoogle() async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final profile = await _authService.signInWithGoogle();
      _currentProfile = profile;
      _isLoading = false;
      notifyListeners();
      return profile != null;
    } catch (e) {
      _isLoading = false;
      final raw = e.toString();
      _errorMessage = raw.startsWith('Exception: ')
          ? raw.substring('Exception: '.length)
          : raw;
      notifyListeners();
      return false;
    }
  }

  void addStaff({
    required String fullName,
    required String role,
    required String email,
  }) {
    _authService.addOrUpdateStaff(
      fullName: fullName,
      role: role,
      email: email,
    );
    notifyListeners();
  }
  
  void toggleStaffActive(String staffId, bool isActive) {
    _authService.setStaffActive(staffId, isActive);
    notifyListeners();
  }

  void deleteStaff(String staffId) {
    _authService.deleteStaff(staffId);
    notifyListeners();
  }

  Future<bool> updateProfile({
    required String fullName,
    String? phone,
    String? avatarUrl,
    bool clearAvatar = false,
  }) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();
    try {
      final updated = await _authService.updateCurrentProfile(
        fullName: fullName,
        phone: phone,
        avatarUrl: avatarUrl,
        clearAvatar: clearAvatar,
      );
      _currentProfile = updated;
      _isLoading = false;
      notifyListeners();
      return updated != null;
    } catch (e) {
      _isLoading = false;
      _errorMessage = e.toString().replaceFirst('Exception: ', '');
      notifyListeners();
      return false;
    }
  }

  Future<bool> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();
    try {
      await _authService.changePassword(
        currentPassword: currentPassword,
        newPassword: newPassword,
      );
      _isLoading = false;
      notifyListeners();
      return true;
    } catch (e) {
      _isLoading = false;
      _errorMessage = e.toString().replaceFirst('Invalid argument(s): ', '');
      notifyListeners();
      return false;
    }
  }

  Future<void> logout() async {
    await _authService.signOut();
    _currentProfile = null;
    notifyListeners();
  }
}
