import '../../../core/utils/money.dart';

enum UserType {
  admin,
  seller;

  static UserType fromApi(String value) =>
      value == 'admin' ? UserType.admin : UserType.seller;
}

/// Usuário logado (`CandidateUserResource`).
class AppUser {
  const AppUser({
    required this.uuid,
    required this.name,
    required this.email,
    required this.type,
  });

  factory AppUser.fromJson(Map<String, dynamic> json) => AppUser(
    uuid: json['uuid'] as String,
    name: json['name'] as String,
    email: json['email'] as String,
    type: UserType.fromApi(json['type'] as String),
  );

  final String uuid;
  final String name;
  final String email;
  final UserType type;

  bool get isAdmin => type == UserType.admin;

  Map<String, dynamic> toJson() => {
    'uuid': uuid,
    'name': name,
    'email': email,
    'type': type.name,
  };

  @override
  bool operator ==(Object other) =>
      other is AppUser &&
      other.uuid == uuid &&
      other.name == name &&
      other.email == email &&
      other.type == type;

  @override
  int get hashCode => Object.hash(uuid, name, email, type);
}

/// Sessão guardada no secure storage. O token dura 6 h e não tem refresh.
class Session {
  const Session({
    required this.token,
    required this.expiresAt,
    required this.user,
  });

  /// Lê o mesmo formato de `UserTokenResource` e do secure storage.
  factory Session.fromJson(Map<String, dynamic> json) => Session(
    token: json['access_token'] as String,
    expiresAt: parseApiDate(json['expires_at'] as String),
    user: AppUser.fromJson(json['user'] as Map<String, dynamic>),
  );

  final String token;
  final DateTime expiresAt;
  final AppUser user;

  bool isExpiredAt(DateTime now) => !now.toUtc().isBefore(expiresAt);

  Map<String, dynamic> toJson() => {
    'access_token': token,
    'expires_at': expiresAt.toUtc().toIso8601String(),
    'user': user.toJson(),
  };
}

/// Por que o usuário está fora da sessão; vira mensagem na tela de login.
enum SessionEndReason { expired, loggedOut }

sealed class SessionState {
  const SessionState();

  /// Sessão ainda sendo lida do secure storage.
  const factory SessionState.unknown() = SessionUnknown;
  const factory SessionState.authenticated(AppUser user) = Authenticated;
  const factory SessionState.unauthenticated([SessionEndReason? reason]) =
      Unauthenticated;
}

final class SessionUnknown extends SessionState {
  const SessionUnknown();
}

final class Authenticated extends SessionState {
  const Authenticated(this.user);

  final AppUser user;
}

final class Unauthenticated extends SessionState {
  const Unauthenticated([this.reason]);

  final SessionEndReason? reason;
}
