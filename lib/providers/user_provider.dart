import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum UserRole { farmer, logistics, bulkBuyer }

/// The role chosen on the "How will you use the app?" screen.
///
/// It also remembers, on this phone, the role and the username of the last
/// successful login, so a returning user doesn't have to pick and type them
/// again. The password is never saved.
class UserProvider with ChangeNotifier {
  static const String _lastRoleKey = 'last_login_role';
  static const String _lastUsernamePrefix = 'last_login_username_';

  UserProvider() {
    _loadRemembered();
  }

  UserRole? _selectedRole;
  final Map<UserRole, String> _lastUsernames = {};

  UserRole? get selectedRole => _selectedRole;

  /// The username last used to log in as [role] on this phone, or ''.
  String lastUsernameFor(UserRole? role) => role == null ? '' : (_lastUsernames[role] ?? '');

  void setRole(UserRole role) {
    _selectedRole = role;
    notifyListeners();
  }

  /// Saves the role and username of a successful login on this phone.
  Future<void> rememberLogin(UserRole role, String username) async {
    final clean = username.trim();
    _lastUsernames[role] = clean;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_lastRoleKey, role.name);
      await prefs.setString('$_lastUsernamePrefix${role.name}', clean);
    } catch (e) {
      // Remembering is only a convenience; the login itself already worked.
      debugPrint('UserProvider: could not save the last login: ${e.runtimeType}');
    }
  }

  /// Reads the remembered role and usernames when the app starts. A role the
  /// user has already picked in the meantime is kept.
  Future<void> _loadRemembered() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final role in UserRole.values) {
        final saved = prefs.getString('$_lastUsernamePrefix${role.name}');
        if (saved != null && saved.isNotEmpty) _lastUsernames.putIfAbsent(role, () => saved);
      }
      final savedRole = prefs.getString(_lastRoleKey);
      if (_selectedRole == null && savedRole != null) {
        for (final role in UserRole.values) {
          if (role.name == savedRole) _selectedRole = role;
        }
      }
      notifyListeners();
    } catch (e) {
      debugPrint('UserProvider: nothing remembered: ${e.runtimeType}');
    }
  }
}
