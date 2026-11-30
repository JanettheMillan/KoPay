import 'package:http/http.dart' as http;

import 'api_http.dart';

/// Recuperación de acceso sin sesión (contrato §3.7 y §3.8, S4-19, HU-32).
abstract class RecoveryApi {
  /// `POST /api/auth/recover`. Responde igual exista o no la cuenta, así
  /// que no dice si el correo tiene cuenta. Lanza `ApiException`
  /// (`VALIDATION_FAILED` con `fields.email`, `INTERNAL`, `UNAVAILABLE`) o
  /// `NetworkException`.
  Future<void> recover(String email);

  /// `POST /api/auth/reset`. No abre sesión y cierra las que hubiera.
  /// Lanza `ApiException`: `VALIDATION_FAILED` con `fields.code` si el
  /// código no es válido o ya venció, o con los campos que no cumplen;
  /// `TOO_MANY_ATTEMPTS` después de 5 intentos fallidos.
  Future<void> reset({
    required String email,
    required String code,
    required String password,
  });
}

/// [RecoveryApi] por HTTP, con el envío común de [ApiHttp].
class HttpRecoveryApi implements RecoveryApi {
  HttpRecoveryApi({
    http.Client? client,
    Uri? baseUrl,
    Duration timeout = const Duration(seconds: 10),
  }) : _http = ApiHttp(client: client, baseUrl: baseUrl, timeout: timeout);

  final ApiHttp _http;

  @override
  Future<void> recover(String email) async {
    await _http.send('POST', '/api/auth/recover', body: {'email': email});
  }

  @override
  Future<void> reset({
    required String email,
    required String code,
    required String password,
  }) async {
    await _http.send(
      'POST',
      '/api/auth/reset',
      body: {'email': email, 'code': code, 'password': password},
    );
  }

  /// Cierra las conexiones si el cliente lo creó esta clase.
  void close() => _http.close();
}
