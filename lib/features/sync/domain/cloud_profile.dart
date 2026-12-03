import 'dart:convert';

import 'package:crypto/crypto.dart';

const nutstoreEndpoint = 'https://dav.jianguoyun.com/dav/';
final _spacePattern = RegExp(r'^[a-z0-9][a-z0-9_-]{0,39}$');

final class CloudProfile {
  CloudProfile({
    required String address,
    required this.user,
    required this.appPassword,
    required this.space,
    required this.encrypted,
    required this.recovery,
    required this.wifiOnly,
    required this.autoBackup,
    required this.autoSync,
    required this.attachments,
  }) : endpoint = _endpoint(address) {
    if (!validSpace(space) ||
        !validUser(user) ||
        !validPassword(appPassword) ||
        (encrypted && !validRecovery(recovery)) ||
        (!encrypted && recovery != null)) {
      throw const FormatException('Invalid cloud settings');
    }
  }

  final Uri endpoint;
  final String user;
  final String appPassword;
  final String space;
  final bool encrypted;
  final String? recovery;
  final bool wifiOnly;
  final bool autoBackup;
  final bool autoSync;
  final bool attachments;

  static bool validSpace(String space) => _spacePattern.hasMatch(space);
  static bool validUser(String user) =>
      user.isNotEmpty && !user.contains(':') && user.length <= 512;
  static bool validPassword(String password) =>
      password.isNotEmpty && password.length <= 2048;
  static bool validRecovery(String? recovery) =>
      recovery != null && recovery.length >= 12 && recovery.length <= 512;
  static bool validAddress(String address) {
    try {
      _endpoint(address);
      return true;
    } on FormatException {
      return false;
    }
  }

  bool sameConnection(CloudProfile other) =>
      scope == other.scope && appPassword == other.appPassword;

  CloudProfile withPreferences({
    bool? wifiOnly,
    bool? autoBackup,
    bool? autoSync,
    bool? attachments,
  }) => CloudProfile(
    address: endpoint.toString(),
    user: user,
    appPassword: appPassword,
    space: space,
    encrypted: encrypted,
    recovery: recovery,
    wifiOnly: wifiOnly ?? this.wifiOnly,
    autoBackup: autoBackup ?? this.autoBackup,
    autoSync: autoSync ?? this.autoSync,
    attachments: attachments ?? this.attachments,
  );

  String get scope => sha256
      .convert(
        utf8.encode(jsonEncode([endpoint.toString(), user, space, encrypted])),
      )
      .toString();

  // Separate protection modes avoid downgrading an existing remote vault.
  String get remote => 'accounting-v1/$space/${encrypted ? 'sealed' : 'plain'}';

  factory CloudProfile.decode(String value) {
    final data = jsonDecode(value) as Map<String, Object?>;
    return CloudProfile(
      address: data['endpoint'] as String,
      user: data['user'] as String,
      appPassword: data['password'] as String,
      space: data['space'] as String,
      encrypted: data['encrypted'] as bool,
      recovery: data['recovery'] as String?,
      wifiOnly: data['wifiOnly'] as bool,
      autoBackup: data['autoBackup'] as bool,
      autoSync: data['autoSync'] as bool,
      attachments: data['attachments'] as bool,
    );
  }

  String encode() => jsonEncode({
    'endpoint': endpoint.toString(),
    'user': user,
    'password': appPassword,
    'space': space,
    'encrypted': encrypted,
    'recovery': recovery,
    'wifiOnly': wifiOnly,
    'autoBackup': autoBackup,
    'autoSync': autoSync,
    'attachments': attachments,
  });

  static Uri _endpoint(String value) {
    final uri = Uri.tryParse(value.trim());
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        uri.pathSegments.any(
          (part) =>
              part == '.' ||
              part == '..' ||
              part.contains('/') ||
              part.contains('\\'),
        )) {
      throw const FormatException('HTTPS WebDAV address required');
    }
    return uri.path.endsWith('/') ? uri : uri.replace(path: '${uri.path}/');
  }
}
