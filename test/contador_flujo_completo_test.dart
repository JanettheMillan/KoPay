// S5-12 · Panel de contador y consentimientos en la app completa (HU-38 a
// HU-42).
//
// Criterio de la tarjeta: el contador ve el resumen autorizado y la persona
// puede revocar el acceso. Recorre las pantallas reales detrás de
// SessionGate con los dos roles en el mismo teléfono: Ana autoriza en
// Ajustes → Contadores autorizados (S4-11), cierra sesión (S4-10), Carla
// entra como contador (S4-12) y consulta con los datos de la API (S5-09).
// FakeAccountantsApi y FakeClientsApi comparten los permisos, como la API.
// El plan de pruebas no tiene casos de este recorrido; FLC-01 a FLC-06 son
// pruebas nuevas. La misma secuencia contra la API real está en
// test/e2e_contador_api_test.dart.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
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
import 'package:kopay/utils/app_strings.dart';
import 'package:kopay/utils/format_utils.dart';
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

  late FakeAccountantsApi permisos;
  late FakeClientsApi clientes;
  late SessionProvider session;

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    permisos = FakeAccountantsApi(accountants: {_carla.email: _carla.name});
    clientes = FakeClientsApi(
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
    session = SessionProvider(api: api, store: MemorySessionStore());
    await session.restore();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<AuthApi>.value(value: api),
          Provider<AccountantsApi>.value(value: permisos),
          Provider<ClientsApi>.value(value: clientes),
          ChangeNotifierProvider<SessionProvider>.value(value: session),
        ],
        child: const MaterialApp(
          home: SessionGate(home: Scaffold(body: SettingsScreen())),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String key) async {
    await tester.ensureVisible(find.byKey(Key(key)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(Key(key)));
    await tester.pumpAndSettle();
  }

  Future<void> entrar(WidgetTester tester, String email) async {
    expect(find.byKey(const Key('login-title')), findsOneWidget);
    await tester.enterText(find.byKey(const Key('login-email')), email);
    await tester.enterText(find.byKey(const Key('login-password')), _clave);
    await tap(tester, 'login-submit');
  }

  Future<void> salir(WidgetTester tester) async {
    await tap(tester, 'account-logout');
    await tap(tester, 'logout-confirm');
  }

  /// Ana autoriza a Carla desde Ajustes y vuelve a Ajustes.
  Future<void> autorizar(WidgetTester tester) async {
    await tap(tester, 'settings-accountants');
    await tap(tester, 'accountants-authorize');
    await tester.enterText(
      find.byKey(const Key('authorize-email')),
      _carla.email,
    );
    await tap(tester, 'authorize-continue');
    expect(find.byKey(const Key('authorize-confirm-dialog')), findsOneWidget);
    await tap(tester, 'authorize-confirm');
    await tester.pageBack();
    await tester.pumpAndSettle();
  }

  String texto(WidgetTester tester, String key) =>
      tester.widget<Text>(find.byKey(Key(key))).data!;

  testWidgets('FLC-01 · HU-38 · HU-39 · HU-40 · Ana autoriza a Carla y Carla '
      've su resumen y su historial del mes', (tester) async {
    await open(tester);
    await entrar(tester, _ana.email);
    await autorizar(tester);
    expect(permisos.grants.single.accountantEmail, _carla.email);
    await salir(tester);

    await entrar(tester, _carla.email);
    expect(find.text(AppStrings.es.clientsTitle), findsOneWidget);
    expect(find.text(_ana.name), findsOneWidget);

    await tap(tester, 'client-${_ana.id}');
    final esperado = PeriodSummary.of(registros, mes);
    expect(texto(tester, 'summary-income'), FormatUtils.money(12500));
    expect(texto(tester, 'summary-payments'), FormatUtils.money(500));
    expect(find.text(FormatUtils.money(esperado.balance)), findsWidgets);

    await tap(tester, 'summary-view-movements');
    expect(find.byKey(const Key('history-read-only')), findsOneWidget);
    expect(find.text('Súper'), findsOneWidget);
    expect(find.text('Pago Oro'), findsOneWidget);
    expect(find.byType(FloatingActionButton), findsNothing);
  });

  testWidgets('FLC-02 · HU-38 · si Ana cancela el consentimiento, Carla no '
      'la ve', (tester) async {
    await open(tester);
    await entrar(tester, _ana.email);
    await tap(tester, 'settings-accountants');
    await tap(tester, 'accountants-authorize');
    await tester.enterText(
      find.byKey(const Key('authorize-email')),
      _carla.email,
    );
    await tap(tester, 'authorize-continue');
    await tap(tester, 'authorize-cancel');
    expect(permisos.grants, isEmpty);
    // La hoja sigue abierta para corregir el correo o cerrarla.
    expect(find.byKey(const Key('authorize-email')), findsOneWidget);
    Navigator.of(
      tester.element(find.byKey(const Key('authorize-email'))),
    ).pop();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('accountants-empty')), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await salir(tester);

    await entrar(tester, _carla.email);
    expect(find.byKey(const Key('clients-empty')), findsOneWidget);
  });

  testWidgets('FLC-03 · HU-41 · Ana revoca desde Ajustes y Carla ya no la '
      've', (tester) async {
    await open(tester);
    await entrar(tester, _ana.email);
    await autorizar(tester);
    await tap(tester, 'settings-accountants');
    final id = permisos.grants.single.id;
    await tap(tester, 'accountant-revoke-$id');
    await tap(tester, 'accountant-revoke-confirm');
    expect(permisos.grants, isEmpty);
    expect(find.byKey(const Key('accountants-empty')), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await salir(tester);

    await entrar(tester, _carla.email);
    expect(find.byKey(const Key('clients-empty')), findsOneWidget);
    expect(find.text(_ana.name), findsNothing);
  });

  testWidgets('FLC-04 · HU-41 · si Ana revoca mientras Carla ve su resumen, '
      'la siguiente consulta avisa y regresa a la lista vacía', (tester) async {
    await open(tester);
    await entrar(tester, _ana.email);
    await autorizar(tester);
    await salir(tester);
    await entrar(tester, _carla.email);
    await tap(tester, 'client-${_ana.id}');
    expect(find.byKey(const Key('summary-balance')), findsOneWidget);

    // Ana revoca desde su teléfono.
    await permisos.revoke('token-${_ana.id}', permisos.grants.single.id);

    await tap(tester, 'summary-prev-month');
    expect(find.byKey(const Key('access-revoked-dialog')), findsOneWidget);
    await tap(tester, 'access-revoked-ok');
    expect(find.byKey(const Key('clients-empty')), findsOneWidget);
  });

  testWidgets('FLC-05 · HU-42 · HU-37 · Carla no tiene Ajustes, botón + ni '
      'forma de autorizarse; Ana no ve la vista de contador', (tester) async {
    await open(tester);
    await entrar(tester, _ana.email);
    expect(find.byKey(const Key('settings-accountants')), findsOneWidget);
    expect(find.byKey(const Key('clients-account')), findsNothing);
    await salir(tester);

    await entrar(tester, _carla.email);
    expect(find.byKey(const Key('settings-title')), findsNothing);
    expect(find.byKey(const Key('settings-accountants')), findsNothing);
    expect(find.byType(FloatingActionButton), findsNothing);
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.byKey(const Key('clients-account')), findsOneWidget);
  });

  testWidgets('FLC-06 · HU-34 · los avisos de Ana no se ven en la sesión de '
      'Carla', (tester) async {
    await open(tester);
    await entrar(tester, _ana.email);
    await autorizar(tester);
    expect(find.text(AppStrings.es.accountantAuthorized), findsOneWidget);
    await salir(tester);
    expect(find.text(AppStrings.es.accountantAuthorized), findsNothing);

    await entrar(tester, _carla.email);
    expect(find.text(AppStrings.es.accountantAuthorized), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
  });
}
