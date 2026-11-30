import '../utils/auth_validators.dart';
import 'auth_api.dart';
import 'recovery_api.dart';

/// [RecoveryApi] en memoria que responde como el contrato §3.7 y §3.8,
/// para las pruebas y el recorrido sin servidor. **No envía correos ni se
/// conecta a nada.**
///
/// [accounts] son los correos con cuenta. El código de cada uno queda en
/// [codes] para que la prueba lo "lea del correo". [expire] simula que el
/// código venció.
class FakeRecoveryApi implements RecoveryApi {
  FakeRecoveryApi({Set<String> accounts = const {}, this.delay = Duration.zero})
    : _accounts = accounts.map(AuthValidators.normalizeEmail).toSet();

  static const String invalidCode = 'El código no es válido o ya venció';
  static const String codeFormat = 'Escribe el código de 6 dígitos';
  static const String tooManyAttempts =
      'Demasiados intentos. Pide un código nuevo.';

  final Set<String> _accounts;
  final Duration delay;
  int _next = 48213;
  Object? _nextError;

  /// Código vigente por correo.
  final Map<String, String> codes = {};
  final Map<String, int> _failures = {};

  /// Contraseña nueva guardada por correo.
  final Map<String, String> passwords = {};

  /// Llamadas recibidas, por ejemplo `recover ana@mail.com`.
  final List<String> calls = [];

  /// La siguiente llamada lanza [error] en vez de responder.
  void failNextWith(Object error) => _nextError = error;

  /// El código de [email] vence.
  void expire(String email) => codes.remove(email);

  Future<void> _start(String call) async {
    calls.add(call);
    if (delay > Duration.zero) await Future<void>.delayed(delay);
    final error = _nextError;
    if (error != null) {
      _nextError = null;
      throw error;
    }
  }

  @override
  Future<void> recover(String email) async {
    final normalized = AuthValidators.normalizeEmail(email);
    await _start('recover $normalized');
    final invalid = AuthValidators.email(normalized);
    if (invalid != null) {
      throw ApiException(
        400,
        ApiErrorCode.validationFailed,
        'Revisa los datos marcados',
        fields: {'email': invalid},
      );
    }
    if (_accounts.contains(normalized)) {
      codes[normalized] = (_next++).toString().padLeft(6, '0');
      _failures[normalized] = 0;
    }
  }

  @override
  Future<void> reset({
    required String email,
    required String code,
    required String password,
  }) async {
    final normalized = AuthValidators.normalizeEmail(email);
    await _start('reset $normalized');
    final fields = <String, String>{};
    if (AuthValidators.email(normalized) != null) {
      fields['email'] = AuthValidators.emailInvalid;
    }
    if (!RegExp(r'^\d{6}$').hasMatch(code)) fields['code'] = codeFormat;
    final passwordError = AuthValidators.newPassword(password);
    if (passwordError != null) fields['password'] = passwordError;

    final current = codes[normalized];
    if ((_failures[normalized] ?? 0) >= 5) {
      throw const ApiException(
        429,
        ApiErrorCode.tooManyAttempts,
        tooManyAttempts,
      );
    }
    if (!fields.containsKey('code') && current != code) {
      if (current != null) {
        _failures[normalized] = (_failures[normalized] ?? 0) + 1;
      }
      fields['code'] = invalidCode;
    }
    if (fields.isNotEmpty) {
      throw ApiException(
        400,
        ApiErrorCode.validationFailed,
        'Revisa los datos marcados',
        fields: fields,
      );
    }
    codes.remove(normalized);
    passwords[normalized] = password;
  }
}
