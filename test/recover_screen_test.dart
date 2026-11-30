// S4-20 · Pantalla de recuperación de acceso (HU-32).
//
// Casos nuevos REC-01 a REC-10, sobre el contrato §3.7 y §3.8 (S4-19).
// Criterio de la tarjeta: la persona solicita y completa la recuperación
// con estados visibles de éxito, error y expiración.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kopay/providers/session_provider.dart';
import 'package:kopay/screens/login_screen.dart';
import 'package:kopay/services/auth_api.dart';
import 'package:kopay/services/fake_auth_api.dart';
import 'package:kopay/services/fake_recovery_api.dart';
import 'package:kopay/services/recovery_api.dart';
import 'package:kopay/services/session_store.dart';
import 'package:kopay/utils/app_strings.dart';
import 'package:kopay/utils/auth_validators.dart';
import 'package:provider/provider.dart';

const es = AppStrings.es;

void main() {
  Future<FakeRecoveryApi> open(
    WidgetTester tester, {
    FakeRecoveryApi? api,
    bool withRecovery = true,
  }) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final recovery = api ?? FakeRecoveryApi(accounts: {'ana@mail.com'});
    final session = SessionProvider(
      api: FakeAuthApi(),
      store: MemorySessionStore(),
    );
    await tester.pumpWidget(
      MultiProvider(
        key: UniqueKey(),
        providers: [
          ChangeNotifierProvider<SessionProvider>.value(value: session),
          if (withRecovery) Provider<RecoveryApi>.value(value: recovery),
        ],
        child: const MaterialApp(home: LoginScreen()),
      ),
    );
    await tester.pumpAndSettle();
    return recovery;
  }

  Future<void> tap(WidgetTester tester, String key) async {
    await tester.ensureVisible(find.byKey(Key(key)));
    await tester.tap(find.byKey(Key(key)));
    await tester.pumpAndSettle();
  }

  Future<void> type(WidgetTester tester, String key, String text) =>
      tester.enterText(find.byKey(Key(key)), text);

  /// Abre Recuperar acceso y pide el código para [email].
  Future<void> pedirCodigo(WidgetTester tester, String email) async {
    await tap(tester, 'login-forgot');
    await type(tester, 'recover-email', email);
    await tap(tester, 'recover-send');
  }

  Future<void> cambiar(WidgetTester tester, String code, String pass) async {
    await type(tester, 'recover-code', code);
    await type(tester, 'recover-password', pass);
    await tap(tester, 'recover-submit');
  }

  testWidgets('REC-01 · HU-32 · Iniciar sesión ofrece recuperar acceso y lleva '
      'el correo escrito', (tester) async {
    await open(tester, withRecovery: false);
    expect(find.byKey(const Key('login-forgot')), findsNothing);

    await open(tester);
    await type(tester, 'login-email', 'ana@mail.com');
    await tap(tester, 'login-forgot');
    expect(find.byKey(const Key('recover-title')), findsOneWidget);
    expect(find.text('ana@mail.com'), findsOneWidget);
  });

  testWidgets('REC-02 · HU-32 · un correo inválido no se envía; uno válido '
      'muestra el aviso y pide el código', (tester) async {
    final api = await open(tester);
    await pedirCodigo(tester, 'ana');
    expect(find.text(AuthValidators.emailInvalid), findsOneWidget);
    expect(api.calls, isEmpty);

    await type(tester, 'recover-email', ' Ana@Mail.com ');
    await tap(tester, 'recover-send');
    expect(api.calls, ['recover ana@mail.com']);
    expect(find.text(es.codeSentNotice), findsOneWidget);
    expect(find.byKey(const Key('recover-code')), findsOneWidget);
    expect(find.byKey(const Key('recover-email-sent')), findsOneWidget);
  });

  testWidgets('REC-03 · HU-32 · un correo sin cuenta recibe el mismo aviso: '
      'no se revela si existe', (tester) async {
    final api = await open(tester);
    await pedirCodigo(tester, 'nadie@mail.com');
    expect(find.text(es.codeSentNotice), findsOneWidget);
    expect(api.codes, isEmpty);
  });

  testWidgets('REC-04 · HU-32 · código y contraseña correctos regresan a '
      'Iniciar sesión con el correo y el aviso de éxito', (tester) async {
    final api = await open(tester);
    await pedirCodigo(tester, 'ana@mail.com');
    await cambiar(tester, api.codes['ana@mail.com']!, 'nueva2026');

    expect(api.passwords['ana@mail.com'], 'nueva2026');
    expect(find.byKey(const Key('recover-title')), findsNothing);
    expect(find.byKey(const Key('login-title')), findsOneWidget);
    expect(find.text(es.passwordChangedNotice), findsOneWidget);
    expect(find.text('ana@mail.com'), findsOneWidget);
  });

  testWidgets('REC-05 · HU-32 · código incorrecto o vencido muestra el error; '
      'otro código lo resuelve', (tester) async {
    final api = await open(tester);
    await pedirCodigo(tester, 'ana@mail.com');
    await cambiar(tester, '000000', 'nueva2026');
    expect(find.text(FakeRecoveryApi.invalidCode), findsOneWidget);

    // El código vence (15 minutos): el mismo mensaje del contrato.
    final viejo = api.codes['ana@mail.com']!;
    api.expire('ana@mail.com');
    await cambiar(tester, viejo, 'nueva2026');
    expect(find.text(FakeRecoveryApi.invalidCode), findsOneWidget);
    expect(api.passwords, isEmpty);

    await tap(tester, 'recover-resend');
    expect(find.text(es.codeSentNotice), findsOneWidget);
    expect(find.text(FakeRecoveryApi.invalidCode), findsNothing);
    await cambiar(tester, api.codes['ana@mail.com']!, 'nueva2026');
    expect(find.text(es.passwordChangedNotice), findsOneWidget);
  });

  testWidgets('REC-06 · HU-32 · después de 5 intentos fallidos avisa y limpia '
      'el código', (tester) async {
    final api = await open(tester);
    await pedirCodigo(tester, 'ana@mail.com');
    for (var i = 0; i < 5; i++) {
      await cambiar(tester, '00000$i', 'nueva2026');
    }
    await cambiar(tester, api.codes['ana@mail.com']!, 'nueva2026');
    expect(find.text(FakeRecoveryApi.tooManyAttempts), findsOneWidget);
    final code = tester.widget<TextFormField>(
      find.byKey(const Key('recover-code')),
    );
    expect(code.controller!.text, isEmpty);
    expect(api.passwords, isEmpty);
  });

  testWidgets('REC-07 · HU-32 · código que no es de 6 dígitos o contraseña '
      'débil no se envían', (tester) async {
    final api = await open(tester);
    await pedirCodigo(tester, 'ana@mail.com');
    await cambiar(tester, '12ab', 'corta');
    expect(find.text('Escribe el código de 6 dígitos'), findsOneWidget);
    expect(find.text(AuthValidators.passwordTooShort), findsOneWidget);
    expect(api.calls.where((c) => c.startsWith('reset')), isEmpty);
  });

  testWidgets(
    'REC-08 · HU-32 · sin red muestra el aviso y se puede reintentar',
    (tester) async {
      final api = await open(tester);
      api.failNextWith(const NetworkException());
      await pedirCodigo(tester, 'ana@mail.com');
      expect(find.text(NetworkException.message), findsOneWidget);
      expect(find.byKey(const Key('recover-code')), findsNothing);

      await tap(tester, 'recover-send');
      expect(find.text(NetworkException.message), findsNothing);
      expect(find.byKey(const Key('recover-code')), findsOneWidget);
    },
  );

  testWidgets('REC-09 · HU-32 · "Usar otro correo" vuelve al primer paso', (
    tester,
  ) async {
    await open(tester);
    await pedirCodigo(tester, 'ana@mail.com');
    await tap(tester, 'recover-change-email');
    expect(find.byKey(const Key('recover-email')), findsOneWidget);
    expect(find.byKey(const Key('recover-code')), findsNothing);
    expect(find.text(es.codeSentNotice), findsNothing);
  });

  test('REC-10 · HU-32 · HttpRecoveryApi usa las rutas del contrato §3.7 y '
      '§3.8 y convierte los errores', () async {
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      final json = {'content-type': 'application/json; charset=utf-8'};
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      if (request.url.path == '/api/auth/recover') {
        return http.Response(
          jsonEncode({'message': 'Si el correo tiene una cuenta…'}),
          200,
          headers: json,
        );
      }
      if (body['code'] == '048213') return http.Response('', 204);
      if (body['code'] == '999999') {
        return http.Response(
          jsonEncode({
            'error': 'Demasiados intentos. Pide un código nuevo.',
            'code': 'TOO_MANY_ATTEMPTS',
          }),
          429,
          headers: json,
        );
      }
      return http.Response(
        jsonEncode({
          'error': 'Revisa los datos marcados',
          'code': 'VALIDATION_FAILED',
          'fields': {'code': 'El código no es válido o ya venció'},
        }),
        400,
        headers: json,
      );
    });
    final api = HttpRecoveryApi(
      client: client,
      baseUrl: Uri.parse('http://kopay.test'),
    );

    await api.recover('ana@mail.com');
    expect(requests.last.method, 'POST');
    expect(jsonDecode(requests.last.body), {'email': 'ana@mail.com'});
    expect(requests.last.headers.containsKey('Authorization'), isFalse);

    await api.reset(email: 'ana@mail.com', code: '048213', password: 'n2026x');
    expect(requests.last.url.path, '/api/auth/reset');
    expect(jsonDecode(requests.last.body), {
      'email': 'ana@mail.com',
      'code': '048213',
      'password': 'n2026x',
    });

    expect(
      () => api.reset(email: 'ana@mail.com', code: '111111', password: 'x'),
      throwsA(
        isA<ApiException>().having(
          (e) => e.fields['code'],
          'fields.code',
          'El código no es válido o ya venció',
        ),
      ),
    );
    expect(
      () => api.reset(email: 'ana@mail.com', code: '999999', password: 'x'),
      throwsA(
        isA<ApiException>().having(
          (e) => e.code,
          'code',
          ApiErrorCode.tooManyAttempts,
        ),
      ),
    );
  });
}
