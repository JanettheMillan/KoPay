// S5-10 · Tarjetas y deudas de punta a punta con la API Node (HU-13 a
// HU-16, HU-19 a HU-21, HU-34, HU-36).
//
// Casos nuevos E2E-CD-01 a E2E-CD-03 (S5-10) y E2E-CD-04 (S5-11, pagos y
// próximos vencimientos): CardProvider y DebtProvider con sus
// clientes HTTP reales hablan con la API en ejecución (`npm start`, o la
// API con su almacén en memoria). SQLite va en un archivo temporal. Se
// omiten si no se pasa API_URL.
//
//   flutter test test/e2e_cards_debts_api_test.dart \
//     --dart-define=API_URL=http://127.0.0.1:3000

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:kopay/database/database_helper.dart';
import 'package:kopay/models/card_model.dart';
import 'package:kopay/models/debt_model.dart';
import 'package:kopay/providers/card_provider.dart';
import 'package:kopay/providers/debt_provider.dart';
import 'package:kopay/providers/session_provider.dart';
import 'package:kopay/services/auth_api.dart';
import 'package:kopay/services/cards_api.dart';
import 'package:kopay/services/debts_api.dart';
import 'package:kopay/services/http_auth_api.dart';
import 'package:kopay/services/session_store.dart';
import 'package:kopay/utils/upcoming_payments.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _apiUrl = String.fromEnvironment('API_URL');
const _password = 'kopay2026';

void main() {
  sqfliteFfiInit();
  final skip = _apiUrl.isEmpty ? 'Sin API_URL' : null;
  final base = Uri.tryParse(_apiUrl);

  late Directory tempDir;
  late DatabaseHelper db;
  late HttpAuthApi auth;
  late SessionProvider session;
  late CardProvider cards;
  late DebtProvider debts;
  late String email;

  Future<void> settle() async {
    await Future<void>.delayed(Duration.zero);
    await cards.whenIdle();
    await debts.whenIdle();
  }

  Future<void> bind() async {
    cards.bindSession(session);
    debts.bindSession(session);
    await settle();
  }

  setUp(() async {
    if (skip != null) return;
    tempDir = Directory.systemTemp.createTempSync('kopay_e2e_cards');
    db = DatabaseHelper.withFactory(
      databaseFactoryFfi,
      '${tempDir.path}/${DatabaseHelper.fileName}',
    );
    auth = HttpAuthApi(baseUrl: base);
    email = 'cd${DateTime.now().microsecondsSinceEpoch}@mail.com';
    await auth.register(name: 'Ana', email: email, password: _password);
    session = SessionProvider(api: auth, store: MemorySessionStore());
    cards = CardProvider(
      database: db,
      api: HttpCardsApi(baseUrl: base),
    );
    debts = DebtProvider(
      database: db,
      api: HttpDebtsApi(baseUrl: base),
    );
    await session.login(email: email, password: _password);
    await bind();
  });

  tearDown(() async {
    if (skip != null) return;
    cards.dispose();
    debts.dispose();
    auth.close();
    await db.close();
    tempDir.deleteSync(recursive: true);
  });

  test('E2E-CD-01 · HU-13 · HU-14 · HU-16 · tarjeta: alta, edición, pago y '
      'lectura con la API real', () async {
    final oro = await cards.add(
      const CardModel(
        name: 'Oro',
        bank: 'BBVA',
        creditLimit: 20000,
        usedBalance: 4500.5,
        cutDay: 5,
        paymentDay: 25,
        minimumPayment: 900,
      ),
    );
    await cards.update(oro.copyWith(creditLimit: 25000));
    await cards.pay(oro.id!, 500.5, date: DateTime(2026, 12, 1));

    final remote = await session.authorized(HttpCardsApi(baseUrl: base).list);
    expect(remote.single.card.creditLimit, 25000);
    expect(remote.single.card.usedBalance, 4000);
    expect(remote.single.card.available, 21000);
    // Alta (1), edición (2) y saldo del pago (3).
    expect(remote.single.version, 3);
    expect(cards.byId(oro.id!)!.usedBalance, 4000);
    expect((await cards.paymentsOf(oro.id!)).single.amount, -500.5);
  }, skip: skip);

  test('E2E-CD-02 · HU-19 · HU-20 · HU-21 · deuda: la fecha llega igual y '
      'pagarla toda la deja pagada en la API', () async {
    final auto = await debts.add(
      DebtModel(
        name: 'Préstamo auto',
        monthlyPayment: 3500,
        remainingBalance: 3500,
        dueDate: DateTime(2026, 12, 10),
      ),
    );
    await debts.pay(auto.id!, 3500);

    final remote = await session.authorized(HttpDebtsApi(baseUrl: base).list);
    expect(remote.single.debt.dueDate, DateTime(2026, 12, 10));
    expect(remote.single.debt.remainingBalance, 0);
    expect(remote.single.debt.status, DebtStatus.paid);
    expect(debts.byId(auto.id!)!.isPaid, isTrue);
  }, skip: skip);

  test('E2E-CD-03 · HU-34 · HU-36 · otro teléfono ve lo mismo, una versión '
      'vieja da 409 y cerrar sesión borra la copia', () async {
    final oro = await cards.add(
      const CardModel(
        name: 'Oro',
        bank: 'BBVA',
        creditLimit: 1000,
        usedBalance: 0,
        cutDay: 5,
        paymentDay: 25,
      ),
    );

    // Segundo teléfono con la misma cuenta.
    final dir2 = Directory.systemTemp.createTempSync('kopay_e2e_cards2');
    final db2 = DatabaseHelper.withFactory(
      databaseFactoryFfi,
      '${dir2.path}/${DatabaseHelper.fileName}',
    );
    final session2 = SessionProvider(api: auth, store: MemorySessionStore());
    await session2.login(email: email, password: _password);
    final cards2 = CardProvider(
      database: db2,
      api: HttpCardsApi(baseUrl: base),
    );
    cards2.bindSession(session2);
    await Future<void>.delayed(Duration.zero);
    await cards2.whenIdle();
    expect(cards2.cards.single.name, 'Oro');

    // El segundo la cambia; el primero todavía tiene la versión vieja.
    await cards2.update(cards2.cards.single.copyWith(name: 'Oro 2'));
    await expectLater(
      cards.update(oro.copyWith(creditLimit: 5000)),
      throwsA(isA<ApiException>().having((e) => e.status, 'status', 409)),
    );
    expect(cards.byId(oro.id!)!.name, 'Oro 2');

    await session.logout();
    await bind();
    expect(cards.cards, isEmpty);

    cards2.dispose();
    await db2.close();
    dir2.deleteSync(recursive: true);
  }, skip: skip);

  test('E2E-CD-04 · HU-16 · HU-20 · HU-23 · otro teléfono ve los pagos y los '
      'próximos vencimientos de la app coinciden con /api/upcoming', () async {
    final oro = await cards.add(
      const CardModel(
        name: 'Oro',
        bank: 'BBVA',
        creditLimit: 20000,
        usedBalance: 3000,
        cutDay: 5,
        paymentDay: 28,
        minimumPayment: 800,
      ),
    );
    final today = DateTime.now();
    final hoy = DateTime(today.year, today.month, today.day);
    await cards.pay(oro.id!, 500, date: hoy);
    final auto = await debts.add(
      DebtModel(
        name: 'Préstamo auto',
        monthlyPayment: 1500,
        remainingBalance: 9000,
        dueDate: hoy.add(const Duration(days: 12)),
      ),
    );
    await debts.pay(auto.id!, 1500, date: hoy);

    // Segundo teléfono con la misma cuenta.
    final dir2 = Directory.systemTemp.createTempSync('kopay_e2e_pagos2');
    final db2 = DatabaseHelper.withFactory(
      databaseFactoryFfi,
      '${dir2.path}/${DatabaseHelper.fileName}',
    );
    final session2 = SessionProvider(api: auth, store: MemorySessionStore());
    await session2.login(email: email, password: _password);
    final cards2 = CardProvider(
      database: db2,
      api: HttpCardsApi(baseUrl: base),
    );
    final debts2 = DebtProvider(
      database: db2,
      api: HttpDebtsApi(baseUrl: base),
    );
    cards2.bindSession(session2);
    debts2.bindSession(session2);
    await Future<void>.delayed(Duration.zero);
    await cards2.whenIdle();
    await debts2.whenIdle();

    expect(cards2.cards.single.usedBalance, 2500);
    expect(
      (await cards2.paymentsOf(cards2.cards.single.id!)).single.amount,
      -500,
    );
    expect(debts2.debts.single.remainingBalance, 7500);
    expect(
      (await debts2.paymentsOf(debts2.debts.single.id!)).single.amount,
      -1500,
    );

    // Lo que calcula la app con la copia del segundo teléfono…
    final local = computeUpcoming(
      cards: await db2.getCards(),
      debts: await db2.getDebts(),
      movements: await db2.getMovements(),
      now: hoy,
    );
    // …contra lo que responde la API para el mismo día.
    final day =
        '${hoy.year.toString().padLeft(4, '0')}-'
        '${hoy.month.toString().padLeft(2, '0')}-'
        '${hoy.day.toString().padLeft(2, '0')}';
    final api = await session2.authorized((token) async {
      final res = await http.get(
        base!.replace(path: '/api/upcoming', queryParameters: {'today': day}),
        headers: {'Authorization': 'Bearer $token'},
      );
      expect(res.statusCode, 200);
      return (jsonDecode(res.body)['upcoming'] as List)
          .cast<Map<String, dynamic>>();
    });

    String fecha(DateTime d) =>
        '${d.year.toString().padLeft(4, '0')}-'
        '${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')}';
    expect(
      [
        for (final u in local)
          [
            u.name,
            fecha(u.dueDate),
            u.daysLeft,
            u.amount,
            u.paidAmount,
            u.isPaid,
          ],
      ],
      [
        for (final u in api)
          [
            u['name'],
            u['dueDate'],
            u['daysLeft'],
            (u['amount'] as num).toDouble(),
            (u['paidAmount'] as num).toDouble(),
            u['isPaid'],
          ],
      ],
    );
    expect(local, hasLength(2));

    cards2.dispose();
    debts2.dispose();
    await db2.close();
    dir2.deleteSync(recursive: true);
  }, skip: skip);
}
