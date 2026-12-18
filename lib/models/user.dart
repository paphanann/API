import '../core/json_util.dart';

class StaffUser {
  const StaffUser({
    this.id = '',
    this.username = '',
    required this.name,
    required this.email,
    required this.role,
    required this.active,
  });

  factory StaffUser.fromApi(Map<String, dynamic> m) {
    final st = pickStr(
      m,
      ['Status', 'status', 'Active', 'active'],
      or: '',
    ).toLowerCase();

    final active =
        pickBool(m, ['Active', 'active', 'Enabled', 'enabled']) ??
        !(st.contains('inactive') ||
          st.contains('disable') ||
          st.contains('off'));

    return StaffUser(
      id: pickStr(
        m,
        ['Id', 'id', 'UserId', 'userId', 'UserID'],
        or: '',
      ),
      username: pickStr(
        m,
        ['Username', 'username', 'UserName'],
        or: '',
      ),
      name: pickStr(
        m,
        ['Name', 'name', 'DisplayName', 'displayName', 'FullName'],
        or: '-',
      ),
      email: pickStr(m, ['Email', 'email'], or: ''),
      role: pickRole(m).isEmpty
          ? pickStr(m, ['Role', 'role'], or: '-')
          : pickRole(m),
      active: active,
    );
  }

  final String id;
  final String username;
  final String name;
  final String email;
  final String role;
  final bool active;

  String get apiKey {
    if (id.isNotEmpty && id != '-') return id;
    if (username.isNotEmpty) return username;
    return email;
  }

  Map<String, dynamic> toJson({String? password}) => {
        if (id.isNotEmpty && id != '-') 'id': id,
        'username': username,
        'name': name,
        'email': email,
        'role': role,
        'active': active,
        if (password != null && password.isNotEmpty)
          'password': password,
      };
}