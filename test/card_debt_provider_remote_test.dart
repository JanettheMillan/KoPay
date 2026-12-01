// S5-10 · Tarjetas y deudas de Flutter conectadas con la API (HU-13 a
// HU-23, HU-34, HU-36).
//
// SQLite real (sqflite_common_ffi) y APIs de tarjetas y deudas en memoria
// que separan los datos por cuenta, como /api/cards y /api/debts. La
// sesión es SessionProvider con FakeAuthApi. El plan de pruebas no tiene
// casos de esto; RCD-01 a RCD-14 son pruebas nuevas, anotadas en el PR.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kopay/database/database_helper.dart';
import 'package:kopay/models/card_model.dart';
import 'package:kopay/models/debt_model.dart';
import 'package:kopay/providers/card_provider.dart';
import 'package:kopay/providers/debt_provider.dart';
import 'package:kopay/providers/session_provider.dart';
import 'package:kopay/services/auth_api.dart';
import 'package:kopay/services/cards_api.dart';
import 'package:kopay/services/debts_api.dart';
import 'package:kopay/services/fake_auth_api.dart';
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
    await cards.sync();
    expect(cards.byId(saved.id!)!.usedBalance, 1499.9);
    expect((await cards.paymentsOf(saved.id!)).single.id, pago.id);
  });

  test(
    'RCD-07 · HU-16 · HU-06 · anular el pago devuelve el saldo en la API',
    () async {
      await entrar('ana@mail.com');
      final saved = await cards.add(tarjeta('Oro'));
      final pago = await cards.pay(saved.id!, 500);

      await cards.cancelPayment(pago.id!);

      final remote = cardsApi.store.of('ana@mail.com').values.single;
      expect(remote.item.usedBalance, 2000);
      expect(cards.byId(saved.id!)!.usedBalance, 2000);
      expect(await cards.paymentsOf(saved.id!), isEmpty);
    },
  );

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
