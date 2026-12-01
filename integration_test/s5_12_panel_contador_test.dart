// S5-12 · Panel de contador y consentimientos en la app real (HU-38 a
// HU-42). Versión con capturas de test/contador_flujo_completo_test.dart.
//
// Criterio de la tarjeta: el contador ve el resumen autorizado y la persona
// puede revocar el acceso. Recorre las pantallas reales detrás de
// SessionGate con los dos roles en el mismo teléfono: Ana autoriza en
// Ajustes → Contadores autorizados (S4-11), cierra sesión (S4-10), Carla
// entra como contador (S4-12) y consulta con los datos de la API (S5-09).
// FakeAccountantsApi y FakeClientsApi comparten los permisos, como la API.
// El plan de pruebas no tiene casos de este recorrido; FLC-01 a FLC-05 son
// pruebas nuevas. La misma secuencia contra la API real está en
// test/e2e_contador_api_test.dart.
//
//   flutter test integration_test/s5_12_panel_contador_test.dart -d macos

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:kopay/main.dart';
import 'package:kopay/models/accountant_client.dart';
import 'package:kopay/models/movement_model.dart';
import 'package:kopay/providers/session_provider.dart';
import 'package:kopay/screens/session_gate.dart';
import 'package:kopay/screens/settings_screen.dart';
import 'package:kopay/services/accountants_api.dart';
import 'package:kopay/services/auth_api.dart';
import 'package:kopay/services/clients_api.dart';
import 'package:kopay/services/fake_accountants_api.dart';
import 'package:kopay/services/fake_clients_api.dart';
import 'package:kopay/services/session_store.dart';
import 'package:provider/provider.dart';

const _clave = 'kopay2026';

final _ana = AuthUser(
  id: 'u-ana',
  name: 'Ana López',
  email: 'ana@mail.com',
  role: 'user',
  createdAt: DateTime.utc(2026, 11, 1),
);

final _carla = AuthUser(
  id: 'c-carla',
  name: 'Carla Contadora',
  email: 'carla@conta.mx',
  role: 'accountant',
  createdAt: DateTime.utc(2026, 11, 1),
);

/// Cuentas de Ana (usuario) y Carla (contador).
class _Cuentas implements AuthApi {
  final _porCorreo = {_ana.email: _ana, _carla.email: _carla};

  @override
  Future<AuthSession> login({
    required String email,
    required String password,
  }) async {
    final user = _porCorreo[email.trim().toLowerCase()];
    if (user == null || password != _clave) {
      throw const ApiException(
        401,
        ApiErrorCode.invalidCredentials,
        'Correo o contraseña incorrectos',
      );
    }
    return AuthSession(
      accessToken: 'token-${user.id}',
      tokenType: 'Bearer',
      expiresIn: 900,
      refreshToken: 'renovar-${user.id}',
      refreshExpiresIn: 2592000,
      user: user,
    );
  }

  @override
  Future<AuthUser> me(String accessToken) async =>
      accessToken.endsWith(_ana.id) ? _ana : _carla;

  @override
  Future<void> logout(String accessToken) async {}

  @override
  Future<AuthSession> refresh(String refreshToken) =>
      throw UnimplementedError();

  @override
  Future<AuthUser> register({
    required String name,
    required String email,
    required String password,
  }) => throw UnimplementedError();
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.testTextInput.register();

  final boundary = GlobalKey();
  final outDir = Directory('${Directory.systemTemp.path}/kopay_s5_12')
    ..createSync(recursive: true);
  final overflows = <String>[];

  final now = DateTime.now();
  final mes = DateTime(now.year, now.month);
  final registros = [
    Movement(
      amount: 12500,
      description: 'Nómina',
      category: 'Ingreso',
      date: DateTime(mes.year, mes.month, 1),
    ),
    Movement(
      amount: -350.75,
      description: 'Súper',
      category: 'Comida',
      date: DateTime(mes.year, mes.month, 2),
    ),
    Movement(
      amount: -500,
      description: 'Pago Oro',
      category: 'Pago',
      date: DateTime(mes.year, mes.month, 3),
      type: MovementType.payment,
    ),
  ];

  Future<void> shot(WidgetTester tester, String name) async {
    await tester.pumpAndSettle();
    final render =
        boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await render.toImage(pixelRatio: 3);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File(
      '${outDir.path}/$name.png',
    ).writeAsBytesSync(bytes!.buffer.asUint8List());
  }

  Future<void> tap(WidgetTester tester, String key) async {
    await tester.ensureVisible(find.byKey(Key(key)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(Key(key)));
    await tester.pumpAndSettle();
  }

  Future<void> entrar(WidgetTester tester, String email) async {
    await tester.enterText(find.byKey(const Key('login-email')), email);
    await tester.enterText(find.byKey(const Key('login-password')), _clave);
    await tap(tester, 'login-submit');
  }

  Future<void> salir(WidgetTester tester) async {
    await tap(tester, 'account-logout');
    await tap(tester, 'logout-confirm');
  }

  testWidgets('S5-12 · Autorizar, consultar como contador y revocar', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final previous = FlutterError.onError;
    FlutterError.onError = (details) {
      final text = details.exceptionAsString();
      if (text.contains('overflowed')) {
        overflows.add(text.split('\n').first);
      } else {
        previous?.call(details);
      }
    };
    addTearDown(() => FlutterError.onError = previous);

    final permisos = FakeAccountantsApi(
      accountants: {_carla.email: _carla.name},
    );
    final clientes = FakeClientsApi(
      grants: permisos,
      accountantEmail: _carla.email,
      client: ClientInfo(
        id: _ana.id,
        name: _ana.name,
        email: _ana.email,
        grantedAt: DateTime(2026, 11, 1),
      ),
      records: registros,
    );
    final api = _Cuentas();
    final session = SessionProvider(api: api, store: MemorySessionStore());
    await session.restore();
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: MultiProvider(
          providers: [
            Provider<AuthApi>.value(value: api),
            Provider<AccountantsApi>.value(value: permisos),
            Provider<ClientsApi>.value(value: clientes),
            ChangeNotifierProvider<SessionProvider>.value(value: session),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildKopayTheme(),
            home: const SessionGate(home: Scaffold(body: SettingsScreen())),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Ana autoriza a Carla.
    await entrar(tester, _ana.email);
    await tap(tester, 'settings-accountants');
    await tap(tester, 'accountants-authorize');
    await tester.enterText(
      find.byKey(const Key('authorize-email')),
      _carla.email,
    );
    await tap(tester, 'authorize-continue');
    await shot(tester, '1-consentimiento');
    await tap(tester, 'authorize-confirm');
    await shot(tester, '2-contador-autorizado');
    await tester.pageBack();
    await tester.pumpAndSettle();
    await salir(tester);

    // Carla consulta.
    await entrar(tester, _carla.email);
    expect(find.text(_ana.name), findsOneWidget);
    await shot(tester, '3-clientes');
    await tap(tester, 'client-${_ana.id}');
    await shot(tester, '4-resumen');
    await tap(tester, 'summary-view-movements');
    expect(find.text('Pago Oro'), findsOneWidget);
    await shot(tester, '5-historial');
    await tester.pageBack();
    await tester.pumpAndSettle();

    // Ana revoca desde su teléfono y Carla cambia de mes.
    await permisos.revoke('token-${_ana.id}', permisos.grants.single.id);
    await tap(tester, 'summary-prev-month');
    expect(find.byKey(const Key('access-revoked-dialog')), findsOneWidget);
    await shot(tester, '6-acceso-retirado');
    await tap(tester, 'access-revoked-ok');
    expect(find.byKey(const Key('clients-empty')), findsOneWidget);
    await shot(tester, '7-sin-clientes');

    // ignore: avoid_print
    print('OVERFLOWS=${overflows.isEmpty ? 'ninguno' : overflows.join(' | ')}');
    // ignore: avoid_print
    print('CAPTURAS=${outDir.path}');
    expect(overflows, isEmpty);
  });
}
