// S5-10 · Tarjetas y deudas de Flutter conectadas con la API (HU-13 a
// HU-23, HU-34, HU-36).
//
// SQLite real (sqflite_common_ffi) y APIs de tarjetas y deudas en memoria
// que separan los datos por cuenta, como /api/cards y /api/debts. La
// sesión es SessionProvider con FakeAuthApi. El plan de pruebas no tiene
// casos de esto; RCD-01 a RCD-14 son pruebas nuevas, anotadas en el PR de
// S5-10. Desde S5-11 las APIs en memoria también registran pagos como
// /api/cards/:id/payments (el pago y el saldo juntos), y RCD-06 a RCD-08
// siguen esa regla.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kopay/database/database_helper.dart';
import 'package:kopay/models/card_model.dart';
import 'package:kopay/models/debt_model.dart';
import 'package:kopay/models/movement_model.dart';
import 'package:kopay/providers/card_provider.dart';
import 'package:kopay/providers/debt_provider.dart';
import 'package:kopay/providers/session_provider.dart';
import 'package:kopay/services/auth_api.dart';
import 'package:kopay/services/cards_api.dart';
import 'package:kopay/services/debts_api.dart';
import 'package:kopay/services/fake_auth_api.dart';
import 'package:kopay/services/movements_api.dart';
import 'package:kopay/services/session_store.dart';
import 'package:kopay/utils/validators.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _notFound = ApiException(404, 'NOT_FOUND', 'No encontramos ese registro');

/// Registros de un tipo por cuenta, con versión, como la API (HU-34).
class _Store<T> {
  _Store(this.auth, this.prefix, this.clean);
  final FakeAuthApi auth;
  final String prefix;

  /// Quita el `id` local y aplica lo que calcula la API.
  final T Function(T) clean;

  final Map<String, Map<String, ({String remoteId, int version, T item})>>
  byAccount = {};
  int _next = 0;
  Object? failWith;

  Map<String, ({String remoteId, int version, T item})> of(String email) =>
      byAccount[email] ?? {};

  Future<Map<String, ({String remoteId, int version, T item})>> account(
    String token,
  ) async {
    final error = failWith;
    if (error != null) throw error;
    final email = (await auth.me(token)).email;
    return byAccount.putIfAbsent(email, () => {});
  }

  Future<({String remoteId, int version, T item})> create(
    String token,
    T item,
  ) async {
    final store = await account(token);
    final id = '$prefix${++_next}';
    return store[id] = (remoteId: id, version: 1, item: clean(item));
  }

  Future<({String remoteId, int version, T item})> update(
    String token,
    String id,
    T item,
    int? version,
  ) async {
    final store = await account(token);
    final current = store[id];
    if (current == null) throw _notFound;
    if (version != null && version != current.version) {
      throw const ApiException(
        409,
        'VERSION_CONFLICT',
        'Cambió en otro dispositivo. Vuelve a cargarlo.',
      );
    }
    return store[id] = (
      remoteId: id,
      version: current.version + 1,
      item: clean(item),
    );
  }

  Future<void> delete(String token, String id) async {
    if ((await account(token)).remove(id) == null) throw _notFound;
    payments.remove(id);
  }

  /// Pagos por `id` del dueño, del más reciente al más antiguo (§3.16).
  final Map<String, List<RemoteMovement>> payments = {};
  int _nextPayment = 0;

  /// Registra un pago como la API: descuenta [balance] del dueño, sube su
  /// versión y guarda el pago, todo junto. Con un pago mayor que el saldo
  /// responde 400 sin cambiar nada.
  Future<(RemoteMovement, ({String remoteId, int version, T item}))> pay(
    String token,
    String id, {
    required double amount,
    required DateTime date,
    required String? note,
    required double Function(T) balance,
    required T Function(T, double) withBalance,
    required String name,
    required String tooMuch,
  }) async {
    final store = await account(token);
    final current = store[id];
    if (current == null) throw _notFound;
    final left = (balance(current.item) * 100).round() - (amount * 100).round();
    if (left < 0) {
      throw ApiException(
        400,
        ApiErrorCode.validationFailed,
        'Revisa los datos marcados',
        fields: {'amount': tooMuch},
      );
    }
    final updated = store[id] = (
      remoteId: id,
      version: current.version + 1,
      item: clean(withBalance(current.item, left / 100)),
    );
    final payment = (
      // Ids únicos entre tarjetas y deudas, como los UUID de la API.
      remoteId: '${prefix}p${++_nextPayment}',
      version: 1,
      movement: Movement(
        amount: -amount,
        description: 'Pago $name',
        category: 'Pago',
        date: date,
        note: note,
        type: MovementType.payment,
      ),
    );
    payments.putIfAbsent(id, () => []).insert(0, payment);
    return (payment, updated);
  }
}

class _FakeCardsApi implements CardsApi {
  _FakeCardsApi(FakeAuthApi auth)
    : store = _Store(
        auth,
        'c',
        (c) => CardModel(
          name: c.name,
          bank: c.bank,
          creditLimit: c.creditLimit,
          usedBalance: c.usedBalance,
          cutDay: c.cutDay,
          paymentDay: c.paymentDay,
          minimumPayment: c.minimumPayment,
        ),
      );
  final _Store<CardModel> store;

  static RemoteCard _r(({String remoteId, int version, CardModel item}) r) =>
      (remoteId: r.remoteId, version: r.version, card: r.item);

  @override
  Future<List<RemoteCard>> list(String t) async =>
      (await store.account(t)).values.map(_r).toList();

  @override
  Future<RemoteCard> create(String t, CardModel c) async {
    if (c.name.length > 40) {
      throw const ApiException(
        400,
        ApiErrorCode.validationFailed,
        'Revisa los datos marcados',
        fields: {'name': 'El nombre puede tener hasta 40 caracteres'},
      );
    }
    return _r(await store.create(t, c));
  }

  @override
  Future<RemoteCard> update(
    String t,
    String id,
    CardModel c, {
    int? version,
  }) async => _r(await store.update(t, id, c, version));

  @override
  Future<void> delete(String t, String id) => store.delete(t, id);

  @override
  Future<List<RemoteMovement>> payments(String t, String id) async {
    if (!(await store.account(t)).containsKey(id)) throw _notFound;
    return store.payments[id] ?? [];
  }

  @override
  Future<({RemoteMovement payment, RemoteCard card})> pay(
    String t,
    String id, {
    required double amount,
    required DateTime date,
    String? note,
  }) async {
    final name = (await store.account(t))[id]?.item.name ?? '';
    final (payment, card) = await store.pay(
      t,
      id,
      amount: amount,
      date: date,
      note: note,
      balance: (c) => c.usedBalance,
      withBalance: (c, b) => c.copyWith(usedBalance: b),
      name: name,
      tooMuch: 'El pago no puede ser mayor que el saldo usado',
    );
    return (payment: payment, card: _r(card));
  }
}

class _FakeDebtsApi implements DebtsApi {
  _FakeDebtsApi(FakeAuthApi auth)
    : store = _Store(
        auth,
        'd',
        (d) => DebtModel(
          name: d.name,
          monthlyPayment: d.monthlyPayment,
          remainingBalance: d.remainingBalance,
          dueDate: d.dueDate,
          // La API pone el estado según el saldo (HU-21).
          status: d.remainingBalance == 0
              ? DebtStatus.paid
              : DebtStatus.pending,
        ),
      );
  final _Store<DebtModel> store;

  static RemoteDebt _r(({String remoteId, int version, DebtModel item}) r) =>
      (remoteId: r.remoteId, version: r.version, debt: r.item);

  @override
  Future<List<RemoteDebt>> list(String t) async =>
      (await store.account(t)).values.map(_r).toList();

  @override
  Future<RemoteDebt> create(String t, DebtModel d) async =>
      _r(await store.create(t, d));

  @override
  Future<RemoteDebt> update(
    String t,
    String id,
    DebtModel d, {
    int? version,
  }) async => _r(await store.update(t, id, d, version));

  @override
  Future<void> delete(String t, String id) => store.delete(t, id);

  @override
  Future<List<RemoteMovement>> payments(String t, String id) async {
    if (!(await store.account(t)).containsKey(id)) throw _notFound;
    return store.payments[id] ?? [];
  }

  @override
  Future<({RemoteMovement payment, RemoteDebt debt})> pay(
    String t,
    String id, {
    required double amount,
    required DateTime date,
    String? note,
  }) async {
    final name = (await store.account(t))[id]?.item.name ?? '';
    final (payment, debt) = await store.pay(
      t,
      id,
      amount: amount,
      date: date,
      note: note,
      balance: (d) => d.remainingBalance,
      withBalance: (d, b) => d.copyWith(remainingBalance: b),
      name: name,
      tooMuch: 'El pago no puede ser mayor que el saldo restante',
    );
    return (payment: payment, debt: _r(debt));
  }
}

void main() {
  sqfliteFfiInit();

  late Directory tempDir;
  late DatabaseHelper db;
  late FakeAuthApi auth;
  late _FakeCardsApi cardsApi;
  late _FakeDebtsApi debtsApi;
  late SessionProvider session;
  late CardProvider cards;
  late DebtProvider debts;

  CardModel tarjeta(String name, {double used = 2000}) => CardModel(
    name: name,
    bank: 'BBVA',
    creditLimit: 10000,
    usedBalance: used,
    cutDay: 5,
    paymentDay: 25,
    minimumPayment: 500,
  );

  DebtModel deuda(String name, {double remaining = 3000}) => DebtModel(
    name: name,
    monthlyPayment: 1000,
    remainingBalance: remaining,
    dueDate: DateTime(2026, 12, 10),
  );

  Future<void> settle() async {
    await Future<void>.delayed(Duration.zero);
    await cards.whenIdle();
    await debts.whenIdle();
  }

  Future<void> entrar(String email) async {
    await session.login(email: email, password: 'kopay2026');
    cards.bindSession(session);
    debts.bindSession(session);
    await settle();
  }

  Future<void> salir() async {
    await session.logout();
    cards.bindSession(session);
    debts.bindSession(session);
    await settle();
  }

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('kopay_cards_remote');
    db = DatabaseHelper.withFactory(
      databaseFactoryFfi,
      '${tempDir.path}/${DatabaseHelper.fileName}',
    );
    auth = FakeAuthApi();
    for (final email in ['ana@mail.com', 'beto@mail.com']) {
      await auth.register(name: 'Cuenta', email: email, password: 'kopay2026');
    }
    cardsApi = _FakeCardsApi(auth);
    debtsApi = _FakeDebtsApi(auth);
    session = SessionProvider(api: auth, store: MemorySessionStore());
    cards = CardProvider(database: db, api: cardsApi);
    debts = DebtProvider(database: db, api: debtsApi);
    await session.restore();
    cards.bindSession(session);
    debts.bindSession(session);
    await cards.load();
    await debts.load();
  });

  tearDown(() async {
    cards.dispose();
    debts.dispose();
    await db.close();
    tempDir.deleteSync(recursive: true);
  });

  test('RCD-01 · HU-13 · HU-19 · sin sesión todo queda en SQLite y no llama '
      'a la API', () async {
    await cards.add(tarjeta('Oro'));
    await debts.add(deuda('Auto'));
    expect(cards.isRemote, isFalse);
    expect(cards.cards.single.name, 'Oro');
    expect(debts.debts.single.name, 'Auto');
    expect(cardsApi.store.byAccount, isEmpty);
    expect(debtsApi.store.byAccount, isEmpty);
  });

  test('RCD-02 · HU-13 · HU-19 · al iniciar sesión sube lo que solo estaba '
      'en el teléfono y trae lo de la cuenta sin duplicar', () async {
    await cards.add(tarjeta('Oro'));
    await debts.add(deuda('Auto'));
    // En la cuenta ya había una tarjeta de otro teléfono.
    final token = (await auth.login(
      email: 'ana@mail.com',
      password: 'kopay2026',
    )).accessToken;
    await cardsApi.create(token, tarjeta('Platino'));

    await entrar('ana@mail.com');

    expect(cards.isRemote, isTrue);
    expect(cards.cards.map((c) => c.name), ['Oro', 'Platino']);
    expect(cardsApi.store.of('ana@mail.com'), hasLength(2));
    expect(debts.debts.single.name, 'Auto');
    expect(debtsApi.store.of('ana@mail.com'), hasLength(1));
  });

  test('RCD-03 · HU-13 · HU-19 · con sesión, lo nuevo se crea en la API y '
      'en la copia', () async {
    await entrar('ana@mail.com');
    final saved = await cards.add(tarjeta('Oro'));
    await debts.add(deuda('Auto'));

    expect(saved.id, isNotNull);
    final remote = cardsApi.store.of('ana@mail.com').values.single;
    expect(remote.item.name, 'Oro');
    expect(remote.version, 1);
    expect((await db.getCardRemote(saved.id!))!.remoteId, remote.remoteId);
    expect(debtsApi.store.of('ana@mail.com').values.single.item.name, 'Auto');
  });

  test(
    'RCD-04 · HU-14 · editar manda la versión leída y guarda la nueva',
    () async {
      await entrar('ana@mail.com');
      final saved = await cards.add(tarjeta('Oro'));
      await cards.update(saved.copyWith(usedBalance: 3500));

      final remote = cardsApi.store.of('ana@mail.com').values.single;
      expect(remote.item.usedBalance, 3500);
      expect(remote.version, 2);
      expect((await db.getCardRemote(saved.id!))!.version, 2);
      expect(cards.byId(saved.id!)!.usedBalance, 3500);
    },
  );

  test('RCD-05 · HU-36 · si cambió en otro dispositivo (409) avisa, no guarda '
      'y muestra lo de la API', () async {
    await entrar('ana@mail.com');
    final saved = await cards.add(tarjeta('Oro'));
    // Otro dispositivo cambia la tarjeta.
    final token = (await auth.login(
      email: 'ana@mail.com',
      password: 'kopay2026',
    )).accessToken;
    final remoteId = cardsApi.store.of('ana@mail.com').keys.single;
    await cardsApi.update(token, remoteId, tarjeta('Oro nueva'), version: 1);

    await expectLater(
      cards.update(saved.copyWith(usedBalance: 100)),
      throwsA(isA<ApiException>().having((e) => e.status, 'status', 409)),
    );
    // La copia ya trae el cambio del otro dispositivo, en el mismo id.
    expect(cards.byId(saved.id!)!.name, 'Oro nueva');
    expect(cards.byId(saved.id!)!.usedBalance, 2000);
  });

  test('RCD-06 · HU-16 · un pago con sesión baja el saldo en la API y el '
      'pago sigue ligado después de sincronizar', () async {
    await entrar('ana@mail.com');
    final saved = await cards.add(tarjeta('Oro'));

    final pago = await cards.pay(saved.id!, 500.10, date: DateTime(2026, 12));

    final remote = cardsApi.store.of('ana@mail.com').values.single;
    expect(remote.item.usedBalance, 1499.9);
    expect(remote.version, 2);
    // S5-11: el pago quedó en la API, no solo en el teléfono.
    expect(
      cardsApi.store.payments[remote.remoteId]!.single.movement.amount,
      -500.10,
    );
    await cards.sync();
    expect(cards.byId(saved.id!)!.usedBalance, 1499.9);
    expect((await cards.paymentsOf(saved.id!)).single.id, pago.id);
  });

  // S5-11: la API todavía no puede anular un pago (#211). Antes (S5-10) se
  // devolvía el saldo con PUT y el pago se borraba solo en el teléfono.
  test('RCD-07 · HU-16 · HU-06 · anular un pago guardado en la cuenta '
      'avisa que todavía no se puede y no cambia nada', () async {
    await entrar('ana@mail.com');
    final saved = await cards.add(tarjeta('Oro'));
    final pago = await cards.pay(saved.id!, 500);

    await expectLater(
      cards.cancelPayment(pago.id!),
      throwsA(
        isA<ValidationException>().having(
          (e) => e.message,
          'message',
          CardProvider.cancelUnavailable,
        ),
      ),
    );

    final remote = cardsApi.store.of('ana@mail.com').values.single;
    expect(remote.item.usedBalance, 1500);
    expect(cardsApi.store.payments[remote.remoteId], hasLength(1));
    expect(cards.byId(saved.id!)!.usedBalance, 1500);
    expect(await cards.paymentsOf(saved.id!), hasLength(1));
  });

  test('RCD-08 · HU-20 · HU-21 · pagar toda la deuda la deja pagada en la '
      'API y en el teléfono', () async {
    await entrar('ana@mail.com');
    final saved = await debts.add(deuda('Auto', remaining: 1000));

    await debts.pay(saved.id!, 1000);

    final remote = debtsApi.store.of('ana@mail.com').values.single;
    expect(remote.item.remainingBalance, 0);
    expect(remote.item.status, DebtStatus.paid);
    expect(debts.byId(saved.id!)!.isPaid, isTrue);
    expect((await debts.paymentsOf(saved.id!)), hasLength(1));
  });

  test('RCD-09 · HU-15 · lo que se borró en otro dispositivo sale de la '
      'copia y sus pagos se conservan sin tarjeta', () async {
    await entrar('ana@mail.com');
    final saved = await cards.add(tarjeta('Oro'));
    final pago = await cards.pay(saved.id!, 500);
    final token = (await auth.login(
      email: 'ana@mail.com',
      password: 'kopay2026',
    )).accessToken;
    await cardsApi.delete(token, cardsApi.store.of('ana@mail.com').keys.single);

    await cards.sync();

    expect(cards.cards, isEmpty);
    final kept = await db.getMovement(pago.id!);
    expect(kept, isNotNull);
    expect(kept!.cardId, isNull);
  });

  test('RCD-10 · HU-13 · sin red se ve la copia, se avisa y pagar o guardar '
      'no cambia nada', () async {
    await entrar('ana@mail.com');
    final saved = await cards.add(tarjeta('Oro'));
    cardsApi.store.failWith = const NetworkException();

    await cards.sync();
    expect(cards.offline, isTrue);
    expect(cards.cards.single.name, 'Oro');

    await expectLater(
      cards.pay(saved.id!, 500),
      throwsA(isA<NetworkException>()),
    );
    await expectLater(
      cards.update(saved.copyWith(name: 'Otra')),
      throwsA(isA<NetworkException>()),
    );
    expect(cards.byId(saved.id!)!.usedBalance, 2000);
    expect(cards.byId(saved.id!)!.name, 'Oro');
    expect(await cards.paymentsOf(saved.id!), isEmpty);

    cardsApi.store.failWith = null;
    await cards.sync();
    expect(cards.offline, isFalse);
  });

  test('RCD-11 · HU-34 · al cerrar sesión se borra la copia, y otra cuenta '
      'no la ve', () async {
    await entrar('ana@mail.com');
    await cards.add(tarjeta('Oro'));
    await debts.add(deuda('Auto'));

    await salir();
    expect(cards.cards, isEmpty);
    expect(debts.debts, isEmpty);

    await entrar('beto@mail.com');
    expect(cards.cards, isEmpty);
    expect(debts.debts, isEmpty);
    expect(cardsApi.store.of('ana@mail.com'), hasLength(1));
  });

  test('RCD-12 · HU-13 · HU-34 · una tarjeta vieja que la API rechaza (400) '
      'se queda mientras hay sesión y se borra al cerrarla', () async {
    // Nombre de más de 40 caracteres, de antes de las reglas de la API.
    await db.insertCard(tarjeta('T' * 45));
    await cards.load();

    await entrar('ana@mail.com');
    expect(cards.cards.single.name, 'T' * 45);
    expect(cardsApi.store.of('ana@mail.com'), isEmpty);

    await salir();
    expect(cards.cards, isEmpty);
  });

  test('RCD-13 · HU-37 · una cuenta de contador no usa las tarjetas ni las '
      'deudas de la API', () async {
    final contador = _ContadorApi();
    final s2 = SessionProvider(api: contador, store: MemorySessionStore());
    await s2.login(email: 'carla@conta.mx', password: 'kopay2026');
    cards.bindSession(s2);
    debts.bindSession(s2);
    await settle();

    expect(cards.isRemote, isFalse);
    expect(debts.isRemote, isFalse);
    await expectLater(
      cards.add(tarjeta('')),
      throwsA(isA<ValidationException>()),
    );
    expect(cardsApi.store.byAccount, isEmpty);
  });

  test('RCD-14 · HU-13 · una base versión 7 se migra a la 8 sin perder '
      'tarjetas ni marcas de rechazados', () async {
    await db.close();
    final path = '${tempDir.path}/v7.db';
    final v7 = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 7,
        onCreate: (d, _) async {
          await d.execute(
            'CREATE TABLE movements (id INTEGER PRIMARY KEY AUTOINCREMENT, '
            'amount REAL NOT NULL, description TEXT NOT NULL, '
            'category TEXT NOT NULL, date TEXT NOT NULL, note TEXT, '
            "type TEXT NOT NULL DEFAULT 'regular', card_id INTEGER, "
            'debt_id INTEGER)',
          );
          await d.execute(
            'CREATE TABLE cards (id INTEGER PRIMARY KEY AUTOINCREMENT, '
            'name TEXT NOT NULL, bank TEXT NOT NULL, '
            'credit_limit REAL NOT NULL, used_balance REAL NOT NULL, '
            'cut_day INTEGER NOT NULL, payment_day INTEGER NOT NULL, '
            'minimum_payment REAL NOT NULL DEFAULT 0)',
          );
          await d.execute(
            'CREATE TABLE upload_rejected (kind TEXT NOT NULL '
            "CHECK (kind IN ('movement', 'income')), "
            'local_id INTEGER NOT NULL, PRIMARY KEY (kind, local_id))',
          );
          await d.insert('cards', tarjeta('Oro').toMap());
          await d.insert('upload_rejected', {
            'kind': 'movement',
            'local_id': 9,
          });
        },
      ),
    );
    await v7.close();

    db = DatabaseHelper.withFactory(databaseFactoryFfi, path);
    final base = await db.database;

    expect(await base.getVersion(), DatabaseHelper.version);
    expect((await db.getLocalOnlyCards()).single.name, 'Oro');
    expect(await base.query('upload_rejected'), [
      {'kind': 'movement', 'local_id': 9},
    ]);
    // La tabla nueva acepta tarjetas y deudas rechazadas.
    await db.markCardRejected(1);
    expect(await base.query('upload_rejected'), hasLength(2));
  });

  // ── S5-11 · Pagos con la API ──────────────────────────────────

  /// Segundo teléfono con la misma cuenta y su propia base.
  Future<(CardProvider, DebtProvider, DatabaseHelper)> otroTelefono(
    String email,
  ) async {
    final db2 = DatabaseHelper.withFactory(
      databaseFactoryFfi,
      '${tempDir.path}/otro.db',
    );
    final s2 = SessionProvider(api: auth, store: MemorySessionStore());
    await s2.login(email: email, password: 'kopay2026');
    final c2 = CardProvider(database: db2, api: cardsApi);
    final d2 = DebtProvider(database: db2, api: debtsApi);
    c2.bindSession(s2);
    d2.bindSession(s2);
    await Future<void>.delayed(Duration.zero);
    await c2.whenIdle();
    await d2.whenIdle();
    addTearDown(() async {
      c2.dispose();
      d2.dispose();
      await db2.close();
    });
    return (c2, d2, db2);
  }

  test('PAG-01 · HU-16 · otro teléfono con la misma cuenta ve el pago y el '
      'mismo saldo', () async {
    await entrar('ana@mail.com');
    final oro = await cards.add(tarjeta('Oro'));
    await cards.pay(oro.id!, 750.25, date: DateTime(2026, 12, 1), note: 'nov');

    final (c2, _, db2) = await otroTelefono('ana@mail.com');

    final copia = c2.cards.single;
    expect(copia.usedBalance, 1249.75);
    final pagos = await c2.paymentsOf(copia.id!);
    expect(pagos.single.amount, -750.25);
    expect(pagos.single.note, 'nov');
    expect(pagos.single.isPayment, isTrue);
    expect(pagos.single.date, DateTime(2026, 12, 1));
    // El pago también está en Movimientos del otro teléfono.
    expect((await db2.getMovements()).single.cardId, copia.id);
  });

  test('PAG-02 · HU-16 · HU-20 · lo que se pagó sin sesión se sube con su '
      'historial y la API queda con el mismo saldo', () async {
    final oro = await cards.add(tarjeta('Oro'));
    await cards.pay(oro.id!, 300, date: DateTime(2026, 11, 20));
    await cards.pay(oro.id!, 200, date: DateTime(2026, 11, 25));
    final auto = await debts.add(deuda('Auto', remaining: 3000));
    await debts.pay(auto.id!, 1000, date: DateTime(2026, 11, 28));

    await entrar('ana@mail.com');

    final card = cardsApi.store.of('ana@mail.com').values.single;
    expect(card.item.usedBalance, 1500);
    expect(
      cardsApi.store.payments[card.remoteId]!.map((p) => p.movement.amount),
      [-200, -300],
    );
    final debt = debtsApi.store.of('ana@mail.com').values.single;
    expect(debt.item.remainingBalance, 2000);
    expect(debtsApi.store.payments[debt.remoteId], hasLength(1));
    // En el teléfono no se duplican: son los mismos pagos, ya ligados.
    expect(cards.byId(oro.id!)!.usedBalance, 1500);
    expect(await cards.paymentsOf(oro.id!), hasLength(2));
    expect(await db.getLocalOnlyCardPayments(oro.id!), isEmpty);
    expect(await debts.paymentsOf(auto.id!), hasLength(1));
  });

  test('PAG-03 · HU-17 · si otro teléfono ya pagó, un pago mayor que el '
      'saldo de la API muestra su mensaje y trae el saldo nuevo', () async {
    await entrar('ana@mail.com');
    final oro = await cards.add(tarjeta('Oro'));
    final (c2, _, _) = await otroTelefono('ana@mail.com');
    await c2.pay(c2.cards.single.id!, 1500);

    // Este teléfono todavía cree que el saldo es 2000.
    await expectLater(
      cards.pay(oro.id!, 1000),
      throwsA(
        isA<ApiException>().having(
          (e) => e.displayMessage,
          'mensaje',
          'El pago no puede ser mayor que el saldo usado',
        ),
      ),
    );
    expect(cards.byId(oro.id!)!.usedBalance, 500);
    expect(await cards.paymentsOf(oro.id!), hasLength(1));
  });

  test('PAG-04 · HU-20 · HU-21 · la deuda que se liquidó en un teléfono '
      'aparece pagada y con su pago en el otro', () async {
    await entrar('ana@mail.com');
    final auto = await debts.add(deuda('Auto', remaining: 1000));
    await debts.pay(auto.id!, 1000);

    final (_, d2, _) = await otroTelefono('ana@mail.com');

    final copia = d2.debts.single;
    expect(copia.isPaid, isTrue);
    expect(copia.remainingBalance, 0);
    expect((await d2.paymentsOf(copia.id!)).single.amount, -1000);
  });

  test('PAG-05 · HU-34 · al cerrar sesión se borran también los pagos de la '
      'cuenta, y otra cuenta no los ve', () async {
    await entrar('ana@mail.com');
    final oro = await cards.add(tarjeta('Oro'));
    await cards.pay(oro.id!, 500);
    final auto = await debts.add(deuda('Auto'));
    await debts.pay(auto.id!, 500);

    await salir();
    expect((await db.getMovements()).where((m) => m.isPayment), isEmpty);

    await entrar('beto@mail.com');
    expect(await db.getMovements(), isEmpty);
  });

  test('PAG-06 · HU-16 · al sincronizar avisa que cambiaron los pagos, para '
      'que Movimientos los vuelva a leer', () async {
    var avisos = 0;
    final c3 = CardProvider(
      database: db,
      api: cardsApi,
      onPaymentsChanged: () => avisos++,
    );
    addTearDown(c3.dispose);
    await entrar('ana@mail.com');
    c3.bindSession(session);
    await Future<void>.delayed(Duration.zero);
    await c3.whenIdle();
    expect(avisos, 1);
  });

  test(
    'PAG-07 · HU-16 · un pago sin red no se guarda en ningún lado',
    () async {
      await entrar('ana@mail.com');
      final oro = await cards.add(tarjeta('Oro'));
      cardsApi.store.failWith = const NetworkException();

      await expectLater(
        cards.pay(oro.id!, 500),
        throwsA(isA<NetworkException>()),
      );
      expect(cards.byId(oro.id!)!.usedBalance, 2000);
      expect(await cards.paymentsOf(oro.id!), isEmpty);
      cardsApi.store.failWith = null;
      expect(cardsApi.store.payments, isEmpty);
    },
  );
}

class _ContadorApi extends FakeAuthApi {
  @override
  Future<AuthSession> login({
    required String email,
    required String password,
  }) async => AuthSession(
    accessToken: 'acc',
    tokenType: 'Bearer',
    expiresIn: 900,
    user: AuthUser(
      id: 'c1',
      name: 'Carla',
      email: email,
      role: 'accountant',
      createdAt: DateTime.utc(2026, 11, 26),
    ),
  );
}
