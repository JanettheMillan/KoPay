// S4-18 · La app completa con sesión (HU-31, HU-34, HU-37).
//
// Abre KopayApp como la arma main, con SQLite real en memoria y una API de
// acceso simulada que puede hacer vencer la sesión. Las pruebas por pieza
// (guardas, entrada y perfil) ya existían; aquí se comprueban las pantallas
// reales. FUT-25 es un caso de docs/plan-de-pruebas.md; APP-01 y APP-02
// son casos nuevos, descritos en docs/pruebas-s4-18.md.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kopay/database/database_helper.dart';
import 'package:kopay/main.dart';
import 'package:kopay/models/accountant_client.dart';
import 'package:kopay/models/card_model.dart';
import 'package:kopay/models/debt_model.dart';
import 'package:kopay/providers/card_provider.dart';
import 'package:kopay/providers/category_provider.dart';
import 'package:kopay/providers/debt_provider.dart';
import 'package:kopay/providers/income_provider.dart';
import 'package:kopay/providers/movement_provider.dart';
import 'package:kopay/providers/session_provider.dart';
import 'package:kopay/providers/settings_provider.dart';
import 'package:kopay/services/accountants_api.dart';
import 'package:kopay/services/auth_api.dart';
import 'package:kopay/services/clients_api.dart';
import 'package:kopay/services/session_store.dart';
import 'package:kopay/utils/app_strings.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _ana = 'ana@mail.com';
const _carla = 'carla@conta.mx';

AuthUser _user(String email) => AuthUser(
  id: email == _ana ? 'u-1' : 'c-1',
  name: email == _ana ? 'Ana López' : 'Carla Contadora',
  email: email,
  role: email == _ana ? 'user' : 'accountant',
  createdAt: DateTime.utc(2026, 11, 26),
);

/// Acceso con dos cuentas. Con [expired] la API deja de reconocer la
/// sesión y rechaza renovarla, como cuando se revoca o vence.
class _FakeAuth implements AuthApi {
  bool expired = false;
  String _email = _ana;

  static const _unauthenticated = ApiException(
    401,
    ApiErrorCode.unauthenticated,
    'Inicia sesión para continuar',
  );

  @override
  Future<AuthSession> login({
    required String email,
    required String password,
  }) async {
    _email = email;
    return AuthSession(
      accessToken: 'acceso-$email',
      tokenType: 'Bearer',
      expiresIn: 900,
      refreshToken: 'renovar-$email',
      refreshExpiresIn: 2592000,
      user: _user(email),
    );
  }

  @override
  Future<AuthUser> me(String accessToken) async {
    if (expired) throw _unauthenticated;
    return _user(_email);
  }

  @override
  Future<AuthSession> refresh(String refreshToken) async {
    throw _unauthenticated;
  }

  @override
  Future<void> logout(String accessToken) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NoGrants implements AccountantsApi {
  @override
  Future<List<AccountantGrant>> list(String accessToken) async => [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NoClients implements ClientsApi {
  @override
  Future<List<ClientInfo>> list(String accessToken) async => [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SpanishSettings extends SettingsProvider {
  _SpanishSettings({super.database});

  @override
  String get language => 'es';
}

void main() {
  sqfliteFfiInit();

  late DatabaseHelper db;
  late _FakeAuth auth;
  late SessionProvider session;

  setUp(() async {
    db = DatabaseHelper.withFactory(
      databaseFactoryFfiNoIsolate,
      inMemoryDatabasePath,
    );
    // Datos privados de la persona usuaria, visibles en Inicio.
    await db.insertCard(
      const CardModel(
        name: 'Oro',
        bank: 'BBVA',
        creditLimit: 1000,
        usedBalance: 200,
        cutDay: 5,
        paymentDay: 25,
      ),
    );
    await db.insertDebt(
      DebtModel(
        name: 'Auto',
        monthlyPayment: 100,
        remainingBalance: 300,
        dueDate: DateTime(2027, 1, 20),
      ),
    );
    auth = _FakeAuth();
  });

  tearDown(() async => db.close());

  /// SQLite usa el reloj real y las pantallas el simulado: se alternan.
  /// No se usa pumpAndSettle porque el Splash tiene un giro sin fin.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 25; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 4)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> startApp(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1170, 2532); // 390 × 844 pt
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<DatabaseHelper>.value(value: db),
          Provider<AuthApi>.value(value: auth),
          Provider<AccountantsApi>.value(value: _NoGrants()),
          Provider<ClientsApi>.value(value: _NoClients()),
          ChangeNotifierProvider(
            create: (_) => session = SessionProvider(
              api: auth,
              store: MemorySessionStore(),
            )..restore(),
          ),
          ChangeNotifierProvider(
            create: (_) => MovementProvider(database: db)..load(),
          ),
          ChangeNotifierProvider(
            create: (_) => IncomeProvider(database: db)..load(),
          ),
          ChangeNotifierProvider(
            create: (_) => CardProvider(database: db)..load(),
          ),
          ChangeNotifierProvider(
            create: (_) => DebtProvider(database: db)..load(),
          ),
          ChangeNotifierProvider(
            create: (_) => CategoryProvider(database: db)..load(),
          ),
          ChangeNotifierProvider<SettingsProvider>(
            create: (_) => _SpanishSettings(database: db),
          ),
        ],
        child: const KopayApp(),
      ),
    );
    await settle(tester);
  }

  Future<void> tapOn(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await settle(tester);
    await tester.tap(finder);
    await settle(tester);
  }

  Future<void> tapKey(WidgetTester tester, String key) =>
      tapOn(tester, find.byKey(Key(key)));

  Future<void> signIn(WidgetTester tester, String email) async {
    await tester.enterText(find.byKey(const Key('login-email')), email);
    await tester.enterText(
      find.byKey(const Key('login-password')),
      'kopay2026',
    );
    await tapKey(tester, 'login-submit');
  }

  testWidgets('FUT-25 · HU-37 · al iniciar sesión cada rol ve su propia '
      'navegación', (tester) async {
    await startApp(tester);
    expect(find.byKey(const Key('login-title')), findsOneWidget);

    await signIn(tester, _ana);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byKey(const Key('add-button')), findsOneWidget);
    expect(find.byKey(const Key('clients-account')), findsNothing);

    await tester.runAsync(session.logout);
    await settle(tester);
    await signIn(tester, _carla);

    expect(find.byKey(const Key('clients-account')), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.byKey(const Key('add-button')), findsNothing);
  });

  testWidgets('APP-01 · HU-34 · HU-37 · al entrar con una cuenta de contador '
      'no quedan a la vista datos de la cuenta de usuario', (tester) async {
    await startApp(tester);
    await signIn(tester, _ana);
    await tester.ensureVisible(find.text('Oro'));
    expect(find.text('Oro'), findsOneWidget);

    await tester.runAsync(session.logout);
    await settle(tester);
    await signIn(tester, _carla);

    expect(find.byKey(const Key('clients-account')), findsOneWidget);
    expect(find.text('Oro', skipOffstage: false), findsNothing);
    expect(find.text('Auto', skipOffstage: false), findsNothing);
  });

  /// Pantallas y formularios privados: cómo se abren desde Inicio y algo
  /// que solo se ve mientras están abiertos.
  final screens = <(String, Future<void> Function(WidgetTester), String)>[
    ('Inicio', (_) async {}, 'home-cards'),
    (
      'el detalle de una tarjeta',
      (t) async => tapOn(t, find.text('Oro')),
      'card-available',
    ),
    (
      'el pago de una tarjeta',
      (t) async {
        await tapOn(t, find.text('Oro'));
        await tapKey(t, 'card-pay');
      },
      'pay-amount',
    ),
    (
      'el detalle de una deuda',
      (t) async => tapOn(t, find.text('Auto')),
      'debt-remaining-value',
    ),
    (
      'el formulario de un gasto',
      (t) async {
        await tapKey(t, 'add-button');
        await tapKey(t, 'add-movement');
      },
      'movement-amount',
    ),
    (
      'el formulario de una tarjeta',
      (t) async => tapKey(t, 'cards-add'),
      'card-limit',
    ),
    (
      'el formulario de una deuda',
      (t) async => tapKey(t, 'debts-add'),
      'debt-remaining',
    ),
    (
      'Contadores autorizados',
      (t) async {
        await tapOn(t, find.text(AppStrings.es.navSettings));
        await tapKey(t, 'settings-accountants');
      },
      'accountants-title',
    ),
  ];

  for (final (name, goTo, marker) in screens) {
    testWidgets('APP-02 · HU-31 · HU-34 · si la sesión vence en $name, vuelve '
        'a Iniciar sesión y no queda nada privado', (tester) async {
      await startApp(tester);
      await signIn(tester, _ana);
      await goTo(tester);
      expect(find.byKey(Key(marker)), findsOneWidget);

      // La siguiente petición recibe 401 y tampoco se puede renovar.
      auth.expired = true;
      await tester.runAsync(() async {
        try {
          await session.authorized(auth.me);
        } on ApiException {
          // Es lo esperado: la sesión se cierra.
        }
      });
      await settle(tester);

      void nothingPrivate() {
        expect(find.byKey(const Key('login-title')), findsOneWidget);
        expect(find.byKey(Key(marker), skipOffstage: false), findsNothing);
        expect(find.byType(NavigationBar, skipOffstage: false), findsNothing);
      }

      nothingPrivate();
      expect(find.byKey(const Key('login-expired')), findsOneWidget);

      // El botón "atrás" del sistema no regresa a la pantalla privada.
      await tester.binding.handlePopRoute();
      await settle(tester);
      nothingPrivate();
    });
  }
}
