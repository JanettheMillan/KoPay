import 'package:http/http.dart' as http;

import 'api_http.dart';

/// Contador que la persona usuaria autorizó (contrato §3.6, S4-05).
class AccountantGrant {
  /// Id del permiso; se usa para revocarlo.
  final String id;
  final String accountantId;
  final String accountantName;
  final String accountantEmail;
  final DateTime grantedAt;

  const AccountantGrant({
    required this.id,
    required this.accountantId,
    required this.accountantName,
    required this.accountantEmail,
    required this.grantedAt,
  });

  factory AccountantGrant.fromMap(Map<String, dynamic> map) {
    final accountant = map['accountant'] as Map<String, dynamic>;
    return AccountantGrant(
      id: map['id'] as String,
      accountantId: accountant['id'] as String,
      accountantName: accountant['name'] as String,
      accountantEmail: accountant['email'] as String,
      grantedAt: DateTime.parse(map['grantedAt'] as String),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is AccountantGrant &&
      other.id == id &&
      other.accountantId == accountantId &&
      other.accountantName == accountantName &&
      other.accountantEmail == accountantEmail &&
      other.grantedAt.isAtSameMomentAs(grantedAt);

  @override
  int get hashCode => Object.hash(id, accountantId, accountantEmail);
}

/// Rutas de `/api/accountants` (contrato §3.6, HU-38, HU-41). Cada método
/// recibe el token de acceso; la pantalla las llama con
/// `SessionProvider.authorized`, que renueva la sesión si venció.
abstract class AccountantsApi {
  /// `GET /api/accountants`: permisos vigentes, del más antiguo al más nuevo.
  Future<List<AccountantGrant>> list(String accessToken);

  /// `POST /api/accountants`. Lanza [ApiException] `NOT_FOUND` si no hay un
  /// contador con ese correo y `VALIDATION_FAILED` con
  /// `fields.accountantEmail` si el correo no es válido. Si ya estaba
  /// autorizado, devuelve el mismo permiso.
  Future<AccountantGrant> grant(String accessToken, String accountantEmail);

  /// `DELETE /api/accountants/:grantId`. Lanza [ApiException] `NOT_FOUND` si
  /// ya estaba revocado o no es de esta cuenta.
  Future<void> revoke(String accessToken, String grantId);
}

/// [AccountantsApi] por HTTP, con el envío común de [ApiHttp].
class HttpAccountantsApi implements AccountantsApi {
  HttpAccountantsApi({
    http.Client? client,
    Uri? baseUrl,
    Duration timeout = const Duration(seconds: 10),
  }) : _http = ApiHttp(client: client, baseUrl: baseUrl, timeout: timeout);

  final ApiHttp _http;

  @override
  Future<List<AccountantGrant>> list(String accessToken) async {
    final body = await _http.send(
      'GET',
      '/api/accountants',
      token: accessToken,
    );
    return ApiHttp.parse(
      () => (body['grants'] as List)
          .map((g) => AccountantGrant.fromMap(g as Map<String, dynamic>))
          .toList(),
    );
  }

  @override
  Future<AccountantGrant> grant(
    String accessToken,
    String accountantEmail,
  ) async {
    final body = await _http.send(
      'POST',
      '/api/accountants',
      token: accessToken,
      body: {'accountantEmail': accountantEmail},
    );
    return ApiHttp.parse(
      () => AccountantGrant.fromMap(body['grant'] as Map<String, dynamic>),
    );
  }

  @override
  Future<void> revoke(String accessToken, String grantId) async {
    await _http.send(
      'DELETE',
      '/api/accountants/${Uri.encodeComponent(grantId)}',
      token: accessToken,
    );
  }

  /// Cierra las conexiones si el cliente lo creó esta clase.
  void close() => _http.close();
}
