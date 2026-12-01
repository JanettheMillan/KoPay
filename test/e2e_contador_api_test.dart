// S5-12 · Panel de contador y consentimientos de punta a punta con la API
// Node (HU-38 a HU-42).
//
// Criterio de la tarjeta: el contador ve el resumen autorizado y la persona
// puede revocar el acceso. Casos nuevos E2E-CON-01 a E2E-CON-04: la persona
// registra sus datos con los proveedores de la app (S5-07, S5-08, S5-10,
// S5-11), autoriza al contador con `HttpAccountantsApi` (S4-11) y el
// contador consulta con `ApiAccountantData` y `HttpClientsApi` (S5-09),
// igual que en las pantallas. SQLite va en archivos temporales. Se omiten
// sin API_URL, ACCOUNTANT_EMAIL y ACCOUNTANT_PASSWORD.
//
// La cuenta de contador no se crea desde la app (el registro solo crea
// cuentas `user`). Con PostgreSQL: registra la cuenta y después
//   UPDATE users SET role = 'accountant' WHERE email = 'carla@conta.mx';
//
//   flutter test test/e2e_contador_api_test.dart \
//     --dart-define=API_URL=http://127.0.0.1:3000 \
//     --dart-define=ACCOUNTANT_EMAIL=carla@conta.mx \
//     --dart-define=ACCOUNTANT_PASSWORD=kopay2026

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kopay/database/database_helper.dart';
import 'package:kopay/models/card_model.dart';
import 'package:kopay/models/income_model.dart';
import 'package:kopay/models/movement_model.dart';
import 'package:kopay/providers/card_provider.dart';
import 'package:kopay/providers/income_provider.dart';
import 'package:kopay/providers/movement_provider.dart';
import 'package:kopay/providers/session_provider.dart';
import 'package:kopay/services/accountant_data.dart';
import 'package:kopay/services/accountants_api.dart';
import 'package:kopay/services/auth_api.dart';
import 'package:kopay/services/cards_api.dart';
import 'package:kopay/services/clients_api.dart';
import 'package:kopay/services/http_auth_api.dart';
import 'package:kopay/services/incomes_api.dart';
import 'package:kopay/services/movements_api.dart';
import 'package:kopay/services/session_store.dart';
import 'package:kopay/utils/month_summary.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _apiUrl = String.fromEnvironment('API_URL');
const _accountantEmail = String.fromEnvironment('ACCOUNTANT_EMAIL');
const _accountantPassword = String.fromEnvironment('ACCOUNTANT_PASSWORD');
const _password = 'kopay2026';

void main() {
  sqfliteFfiInit();
  final skip =
      _apiUrl.isEmpty || _accountantEmail.isEmpty || _accountantPassword.isEmpty
      ? 'Sin API_URL, ACCOUNTANT_EMAIL o ACCOUNTANT_PASSWORD'
      : null;
  final base = Uri.tryParse(_apiUrl);
  final now = DateTime.now();
  final mes = DateTime(now.year, now.month);
  final hoy = DateTime(now.year, now.month, now.day);

  late Directory tempDir;
  late DatabaseHelper db;
  late HttpAuthApi auth;
  late SessionProvider persona;
  late SessionProvider contador;
  late MovementProvider movements;
  late IncomeProvider incomes;
  late CardProvider cards;
  late HttpAccountantsApi accountants;
  late ApiAccountantData panel;
  late String email;

  Future<void> idle() async {
    await Future<void>.delayed(Duration.zero);
    await movements.whenIdle();
    await incomes.whenIdle();
    await cards.whenIdle();
  }

  setUp(() async {
    if (skip != null) return;
    tempDir = Directory.systemTemp.createTempSync('kopay_e2e_contador');
    db = DatabaseHelper.withFactory(
      databaseFactoryFfi,
      '${tempDir.path}/${DatabaseHelper.fileName}',
    );
    auth = HttpAuthApi(baseUrl: base);
    email = 'con${DateTime.now().microsecondsSinceEpoch}@mail.com';
    await auth.register(name: 'Ana Prueba', email: email, password: _password);

    persona = SessionProvider(api: auth, store: MemorySessionStore());
    await persona.login(email: email, password: _password);
    movements = MovementProvider(
      database: db,
      api: HttpMovementsApi(baseUrl: base),
    );
    incomes = IncomeProvider(
      database: db,
      api: HttpIncomesApi(baseUrl: base),
    );
    cards = CardProvider(
      database: db,
      api: HttpCardsApi(baseUrl: base),
    );
    movements.bindSession(persona);
    incomes.bindSession(persona);
    cards.bindSession(persona);
    await idle();
    accountants = HttpAccountantsApi(baseUrl: base);

    contador = SessionProvider(api: auth, store: MemorySessionStore());
    await contador.login(
      email: _accountantEmail,
      password: _accountantPassword,
    );
    panel = ApiAccountantData(
      session: contador,
      api: HttpClientsApi(baseUrl: base),
    );
  });

  tearDown(() async {
    if (skip != null) return;
    movements.dispose();
    incomes.dispose();
    cards.dispose();
    accountants.close();
    auth.close();
    await db.close();
    tempDir.deleteSync(recursive: true);
  });

  /// Datos del mes: un ingreso, dos gastos, una entrada y un pago de tarjeta.
  Future<void> registrarMes() async {
    await incomes.add(Income(name: 'Nómina', amount: 12500, date: hoy));
    await movements.add(
      Movement(
        amount: -350.75,
        description: 'Súper',
        category: 'Comida',
        date: hoy,
      ),
    );
    await movements.add(
      Movement(
        amount: -120,
        description: 'Metro',
        category: 'Transporte',
        date: hoy,
      ),
    );
    await movements.add(
      Movement(amount: 400, description: 'Venta', category: 'Otros', date: hoy),
    );
    final oro = await cards.add(
      const CardModel(
        name: 'Oro',
        bank: 'BBVA',
        creditLimit: 10000,
        usedBalance: 2000,
        cutDay: 5,
        paymentDay: 25,
      ),
    );
    await cards.pay(oro.id!, 500, date: hoy);
    await movements.refreshFromDatabase();
  }

  test('E2E-CON-01 · HU-38 · HU-39 · solo después de autorizar, el contador '
      've a la persona en su lista', () async {
    expect((await panel.clients()).where((c) => c.email == email), isEmpty);
    // Sin permiso, la API rechaza sus datos.
    await expectLater(
      panel.summary(persona.user!.id, mes),
      throwsA(isA<ClientAccessRevoked>()),
    );

    final grant = await persona.authorized(
      (t) => accountants.grant(t, _accountantEmail),
    );
    expect(grant.accountantEmail, _accountantEmail);

    final clientes = await panel.clients();
    final ana = clientes.singleWhere((c) => c.email == email);
    expect(ana.id, persona.user!.id);
    expect(ana.name, 'Ana Prueba');
  }, skip: skip);

  test('E2E-CON-02 · HU-40 · HU-09 · el resumen que ve el contador es el mismo '
      'que Inicio de la persona', () async {
    await registrarMes();
    await persona.authorized((t) => accountants.grant(t, _accountantEmail));

    final inicio = MonthSummary.of(movements.movements, incomes.incomes, mes);
    final resumen = await panel.summary(persona.user!.id, mes);

    expect(inicio.income, 12900);
    expect(inicio.expenses, 470.75);
    expect(inicio.cardPayments, 500);
    expect(resumen.income, inicio.income);
    expect(resumen.expenses, inicio.expenses);
    expect(resumen.cardPayments, inicio.cardPayments);
    expect(resumen.balance, closeTo(inicio.balance, 0.001));
  }, skip: skip);

  test('E2E-CON-03 · HU-40 · el historial del contador trae solo los registros '
      'de esa persona y de ese mes', () async {
    await registrarMes();
    await persona.authorized((t) => accountants.grant(t, _accountantEmail));

    final historial = await panel.movements(persona.user!.id, mes);
    expect(historial.map((m) => m.description).toSet(), {
      'Nómina',
      'Súper',
      'Metro',
      'Venta',
      'Pago Oro',
    });
    expect(historial.where((m) => m.isPayment).single.absAmount, 500);
    for (var i = 1; i < historial.length; i++) {
      expect(historial[i - 1].date.isBefore(historial[i].date), isFalse);
    }

    final otroMes = DateTime(mes.year, mes.month - 1);
    expect(await panel.movements(persona.user!.id, otroMes), isEmpty);
  }, skip: skip);

  test('E2E-CON-04 · HU-41 · al revocar, la persona sale de la lista y la API '
      'rechaza la siguiente consulta', () async {
    await registrarMes();
    final grant = await persona.authorized(
      (t) => accountants.grant(t, _accountantEmail),
    );
    expect(await panel.summary(persona.user!.id, mes), isNotNull);

    await persona.authorized((t) => accountants.revoke(t, grant.id));

    expect(
      await persona.authorized(accountants.list),
      isNot(contains(predicate((g) => (g as AccountantGrant).id == grant.id))),
    );
    expect((await panel.clients()).where((c) => c.email == email), isEmpty);
    await expectLater(
      panel.summary(persona.user!.id, mes),
      throwsA(isA<ClientAccessRevoked>()),
    );
    await expectLater(
      panel.movements(persona.user!.id, mes),
      throwsA(isA<ClientAccessRevoked>()),
    );
    // Revocar otra vez el mismo permiso responde 404 (§3.6).
    await expectLater(
      persona.authorized((t) => accountants.revoke(t, grant.id)),
      throwsA(isA<ApiException>().having((e) => e.status, 'status', 404)),
    );
  }, skip: skip);
}
