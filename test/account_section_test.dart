// S4-10 · Perfil y estados de sesión (HU-31, HU-33).
//
// Criterio de la tarjeta: la persona ve su rol, la carga y los errores de
// sesión. El plan de pruebas no tiene un caso para esta pantalla; estos
// son casos nuevos, PRF-01 a PRF-09. Se abre Ajustes detrás de
// SessionGate, como en la app, con una API y un almacén en memoria.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kopay/providers/session_provider.dart';
import 'package:kopay/screens/session_gate.dart';
import 'package:kopay/screens/settings_screen.dart';
import 'package:kopay/services/auth_api.dart';
import 'package:kopay/services/session_store.dart';
import 'package:kopay/widgets/account_section.dart';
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

/// API que responde lo que cada prueba necesita.
class _StubApi implements AuthApi {
  _StubApi({this.role = 'user'});

  final String role;

  /// Error de `me`; `null` responde la cuenta.
  Object? meError;

  /// Error de `refresh`; `null` renueva.
  Object? refreshError;

  /// `me` espera a que se complete, para ver la carga.
  Completer<void>? meGate;
  int logouts = 0;

  @override
  Future<AuthUser> me(String accessToken) async {
    await meGate?.future;
    if (meError != null) throw meError!;
    return cuenta(role);
  }

  @override
  Future<AuthSession> refresh(String refreshToken) async {
    if (refreshError != null) throw refreshError!;
    return AuthSession(
      accessToken: 'acceso-nuevo',
      tokenType: 'Bearer',
      expiresIn: 900,
      refreshToken: 'renovar-2',
      refreshExpiresIn: 2592000,
      user: cuenta(role),
    );
  }

  @override
  Future<void> logout(String accessToken) async => logouts++;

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

/// Almacén que puede fallar al borrar, como un llavero bloqueado.
class _Store extends MemorySessionStore {
  _Store(super.session);

  bool failClear = false;

  @override
  Future<void> clear() async {
    if (failClear) throw Exception('llavero bloqueado');
    await super.clear();
  }
}

const _unauthenticated = ApiException(
  401,
  ApiErrorCode.unauthenticated,
  'Inicia sesión para continuar',
);

void main() {
  late _StubApi api;
  late _Store store;

  Future<SessionProvider> open(
    WidgetTester tester, {
    String role = 'user',
    bool withSession = true,
    Object? meError,
  }) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    api = _StubApi(role: role)..meError = meError;
    store = _Store(withSession ? guardada(role) : null);
    final session = SessionProvider(api: api, store: store);
    await session.restore();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<AuthApi>.value(value: api),
          ChangeNotifierProvider<SessionProvider>.value(value: session),
        ],
        child: MaterialApp(
          home: SessionGate(
            home: const Scaffold(body: SettingsScreen()),
            accountantHome: () => const Scaffold(body: AccountSection()),
          ),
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

  testWidgets('PRF-01 · HU-31 · Ajustes muestra nombre, correo y rol de '
      'usuario de la sesión', (tester) async {
    await open(tester);
    expect(find.byKey(const Key('account-section')), findsOneWidget);
    expect(find.text('CUENTA'), findsOneWidget);
    expect(find.text('Ana López'), findsOneWidget);
    expect(find.text('ana@mail.com'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('account-role')),
        matching: find.text('Usuario'),
      ),
      findsOneWidget,
    );
    expect(find.text('AL'), findsOneWidget);
    expect(find.byKey(const Key('account-offline')), findsNothing);
  });

  testWidgets('PRF-02 · HU-31 · una cuenta de contador ve su rol "Contador"', (
    tester,
  ) async {
    await open(tester, role: 'accountant');
    expect(find.text('Carla Contadora'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('account-role')),
        matching: find.text('Contador'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('PRF-03 · HU-31 · sin SessionProvider Ajustes no muestra la '
      'sección Cuenta', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: SettingsScreen())),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('settings-title')), findsOneWidget);
    expect(find.byKey(const Key('account-section')), findsNothing);
    expect(find.text('CUENTA'), findsNothing);
  });

  testWidgets('PRF-04 · HU-31 · sin red avisa que usa la sesión guardada; '
      'Reintentar muestra la carga y quita el aviso al volver la red', (
    tester,
  ) async {
    final session = await open(tester, meError: const NetworkException());
    expect(session.offline, isTrue);
    expect(find.byKey(const Key('account-offline')), findsOneWidget);
    expect(
      find.text('Sin conexión. Usas la sesión guardada en este teléfono.'),
      findsOneWidget,
    );

    api
      ..meError = null
      ..meGate = Completer<void>();
    await tester.tap(find.byKey(const Key('account-retry')));
    await tester.pump();
    expect(find.byKey(const Key('account-retrying')), findsOneWidget);
    expect(find.byKey(const Key('account-retry')), findsNothing);

    api.meGate!.complete();
    await tester.pumpAndSettle();
    expect(session.offline, isFalse);
    expect(find.byKey(const Key('account-offline')), findsNothing);
    expect(find.text('Ana López'), findsOneWidget);
  });

  testWidgets('PRF-05 · HU-31 · si al reintentar sigue sin red lo dice y '
      'conserva la sesión', (tester) async {
    final session = await open(tester, meError: const NetworkException());
    await tap(tester, 'account-retry');
    expect(find.text('Sigue sin conexión. Intenta más tarde.'), findsOneWidget);
    expect(session.isSignedIn, isTrue);
    expect(store.current, isNotNull);
  });

  testWidgets('PRF-06 · HU-31 · HU-33 · si al reintentar la sesión ya no se '
      'puede renovar, vuelve a Iniciar sesión con el aviso', (tester) async {
    await open(tester, meError: const NetworkException());
    api
      ..meError = _unauthenticated
      ..refreshError = _unauthenticated;
    await tap(tester, 'account-retry');
    expect(find.byKey(const Key('login-title')), findsOneWidget);
    expect(
      find.text('Tu sesión terminó. Inicia sesión otra vez.'),
      findsOneWidget,
    );
    expect(store.current, isNull);
  });

  testWidgets('PRF-07 · HU-33 · Cancelar en la confirmación conserva la '
      'sesión', (tester) async {
    final session = await open(tester);
    await tap(tester, 'account-logout');
    expect(find.text('¿Cerrar sesión?'), findsOneWidget);
    await tap(tester, 'logout-cancel');
    expect(session.isSignedIn, isTrue);
    expect(store.current, isNotNull);
    expect(api.logouts, 0);
    expect(find.byKey(const Key('account-section')), findsOneWidget);
  });

  testWidgets('PRF-08 · HU-33 · confirmar Cerrar sesión borra la sesión, '
      'avisa a la API y vuelve a Iniciar sesión', (tester) async {
    final session = await open(tester);
    await tap(tester, 'account-logout');
    await tap(tester, 'logout-confirm');
    expect(session.isSignedIn, isFalse);
    expect(store.current, isNull);
    expect(api.logouts, 1);
    expect(find.byKey(const Key('login-title')), findsOneWidget);
    expect(find.byKey(const Key('account-section')), findsNothing);
    // Cerrar sesión por decisión propia no muestra "Tu sesión terminó".
    expect(
      find.text('Tu sesión terminó. Inicia sesión otra vez.'),
      findsNothing,
    );
  });

  testWidgets('PRF-09 · HU-33 · si no se puede borrar la sesión del '
      'teléfono muestra el error y la sesión sigue abierta', (tester) async {
    final session = await open(tester);
    store.failClear = true;
    await tap(tester, 'account-logout');
    await tap(tester, 'logout-confirm');
    expect(
      find.text('No se pudo cerrar la sesión. Intenta otra vez.'),
      findsOneWidget,
    );
    expect(session.isSignedIn, isTrue);
    expect(find.byKey(const Key('account-leaving')), findsNothing);
    expect(find.byKey(const Key('account-section')), findsOneWidget);
  });
}
