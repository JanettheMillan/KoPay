// S4-12 · Estructura de la vista de contador (HU-37, HU-39).
//
// Criterio de la tarjeta: el rol contador navega a una vista propia sin
// acceso a edición financiera. Sigue la matriz de
// docs/navegacion-usuario-contador.md §4 y §5. El plan de pruebas no
// tiene un caso para esta estructura; estos son casos nuevos, VCO-01 a
// VCO-06. Se entra por SessionGate, como en la app, con una API en
// memoria.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kopay/data/accountant_sample_data.dart';
import 'package:kopay/models/movement_model.dart';
import 'package:kopay/providers/session_provider.dart';
import 'package:kopay/screens/accountant_clients_screen.dart';
import 'package:kopay/screens/session_gate.dart';
import 'package:kopay/screens/settings_screen.dart';
import 'package:kopay/services/auth_api.dart';
import 'package:kopay/services/clients_api.dart';
import 'package:kopay/services/session_store.dart';
import 'package:provider/provider.dart';

AuthUser cuenta(String role) => AuthUser(
  id: role == 'user' ? 'u-1' : 'c-1',
  name: role == 'user' ? 'Ana López' : 'Carla Contadora',
  email: role == 'user' ? 'ana@mail.com' : 'carla@conta.mx',
  role: role,
  createdAt: DateTime.utc(2026, 11, 26),
);

StoredSession guardada(String role) => StoredSession(
  accessToken: 'acceso-guardado',
  accessExpiresAt: DateTime.now().add(const Duration(minutes: 10)),
  refreshToken: 'renovar',
  refreshExpiresAt: DateTime.now().add(const Duration(days: 30)),
  user: cuenta(role),
);

class _AuthApi implements AuthApi {
  _AuthApi(this.role);

  final String role;
  int logouts = 0;

  @override
  Future<AuthUser> me(String accessToken) async => cuenta(role);

  @override
  Future<void> logout(String accessToken) async => logouts++;

  @override
  Future<AuthSession> refresh(String refreshToken) =>
      throw UnimplementedError();

  @override
  Future<AuthSession> login({
    required String email,
    required String password,
  }) => throw UnimplementedError();

  @override
  Future<AuthUser> register({
    required String name,
    required String email,
    required String password,
  }) => throw UnimplementedError();
}

/// Un cliente autorizado, sin movimientos.
class _ClientsApi implements ClientsApi {
  @override
  Future<List<ClientInfo>> list(String accessToken) async => [
    ClientInfo(
      id: 'u-1',
      name: 'Ana López',
      email: 'ana@mail.com',
      grantedAt: DateTime(2026, 11, 20),
    ),
  ];

  @override
  Future<PeriodSummary> summary(
    String accessToken,
    String clientId,
    DateTime month,
  ) async => const PeriodSummary(income: 0, expenses: 0, cardPayments: 0);

  @override
  Future<List<Movement>> movements(
    String accessToken,
    String clientId,
    DateTime month,
  ) async => const [];
}

void main() {
  late _AuthApi api;
  late MemorySessionStore store;

  Future<SessionProvider> open(WidgetTester tester, String role) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    api = _AuthApi(role);
    store = MemorySessionStore(guardada(role));
    final session = SessionProvider(api: api, store: store);
    await session.restore();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<AuthApi>.value(value: api),
          Provider<ClientsApi>.value(value: _ClientsApi()),
          ChangeNotifierProvider<SessionProvider>.value(value: session),
        ],
        child: const MaterialApp(
          home: SessionGate(home: Scaffold(body: SettingsScreen())),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return session;
  }

  Future<void> tap(WidgetTester tester, String key) async {
    await tester.tap(find.byKey(Key(key)));
    await tester.pumpAndSettle();
  }

  testWidgets('VCO-01 · HU-37 · una sesión de contador abre Clientes, sin '
      'navegación inferior, Ajustes ni botones para crear', (tester) async {
    await open(tester, 'accountant');
    expect(find.byType(AccountantClientsScreen), findsOneWidget);
    expect(find.text('Ana López'), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.byType(FloatingActionButton), findsNothing);
    expect(find.byKey(const Key('settings-title')), findsNothing);
    expect(find.byKey(const Key('clients-account')), findsOneWidget);
  });

  testWidgets('VCO-02 · HU-37 · el botón de cuenta abre el perfil del '
      'contador con su rol', (tester) async {
    await open(tester, 'accountant');
    await tap(tester, 'clients-account');
    expect(find.byKey(const Key('account-screen')), findsOneWidget);
    expect(find.text('Carla Contadora'), findsOneWidget);
    expect(find.text('carla@conta.mx'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('account-role')),
        matching: find.text('Contador'),
      ),
      findsOneWidget,
    );
    expect(find.byKey(const Key('account-logout')), findsOneWidget);
  });

  testWidgets('VCO-03 · HU-37 · HU-33 · el contador cierra sesión y vuelve a '
      'Iniciar sesión', (tester) async {
    final session = await open(tester, 'accountant');
    await tap(tester, 'clients-account');
    await tap(tester, 'account-logout');
    await tap(tester, 'logout-confirm');
    expect(session.isSignedIn, isFalse);
    expect(store.current, isNull);
    expect(api.logouts, 1);
    expect(find.byKey(const Key('login-title')), findsOneWidget);
    expect(find.byKey(const Key('account-screen')), findsNothing);
    expect(find.byType(AccountantClientsScreen), findsNothing);
  });

  testWidgets('VCO-04 · HU-37 · un usuario no ve la vista de contador en '
      'Ajustes', (tester) async {
    await open(tester, 'user');
    expect(find.byKey(const Key('settings-title')), findsOneWidget);
    expect(find.byType(AccountantClientsScreen), findsNothing);
    expect(find.byKey(const Key('settings-accountant-preview')), findsNothing);
    // Sin la API de contadores tampoco aparece la sección Contador.
    expect(find.text('CONTADOR'), findsNothing);
  });

  testWidgets('VCO-05 · HU-39 · la maqueta con datos de ejemplo no muestra el '
      'botón de cuenta', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(home: AccountantClientsScreen(data: SampleAccountantData())),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('sample-data-banner')), findsOneWidget);
    expect(find.byKey(const Key('clients-account')), findsNothing);
  });

  testWidgets('VCO-06 · HU-37 · HU-42 · el resumen y el historial del '
      'cliente no tienen botones para crear, editar o borrar', (tester) async {
    await open(tester, 'accountant');
    await tap(tester, 'client-u-1');
    expect(find.byKey(const Key('summary-balance')), findsOneWidget);
    expect(find.byType(FloatingActionButton), findsNothing);
    await tap(tester, 'summary-view-movements');
    expect(find.byKey(const Key('history-read-only')), findsOneWidget);
    expect(find.byType(FloatingActionButton), findsNothing);
    expect(find.byType(Dismissible), findsNothing);
    expect(find.byType(NavigationBar), findsNothing);
  });
}
