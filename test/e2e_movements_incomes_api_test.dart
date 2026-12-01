// S5-13 · Movimientos e ingresos de punta a punta con la API Node
// (HU-01 a HU-09, HU-29, HU-34 y HU-36).
//
// Casos nuevos E2E-MI-01 a E2E-MI-05: MovementProvider e IncomeProvider
// con sus clientes HTTP reales hablan con la API en ejecución, que guarda
// en PostgreSQL (`npm start`). SQLite va en un archivo temporal. Se
// omiten si no se pasa API_URL. Están descritos en
// docs/regresion-s5-13.md.
//
//   flutter test test/e2e_movements_incomes_api_test.dart \
//     --dart-define=API_URL=http://127.0.0.1:3000

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kopay/database/database_helper.dart';
import 'package:kopay/models/income_model.dart';
import 'package:kopay/models/movement_model.dart';
import 'package:kopay/providers/income_provider.dart';
import 'package:kopay/providers/movement_provider.dart';
import 'package:kopay/providers/session_provider.dart';
import 'package:kopay/services/auth_api.dart';
import 'package:kopay/services/http_auth_api.dart';
import 'package:kopay/services/incomes_api.dart';
import 'package:kopay/services/movements_api.dart';
import 'package:kopay/services/session_store.dart';
import 'package:kopay/utils/month_summary.dart';
import 'package:kopay/utils/validators.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _apiUrl = String.fromEnvironment('API_URL');
const _password = 'kopay2026';

/// Dirección donde no hay nada escuchando: simula no tener red.
final _noNetwork = Uri.parse('http://127.0.0.1:9');

final _november = DateTime(2026, 11);

/// Un teléfono con la app: su SQLite, su sesión y los dos proveedores.
class _Phone {
  _Phone._(
    this.dir,
    this.db,
    this.auth,
    this.store,
    this.session,
    this.movements,
    this.incomes,
  );

  final Directory dir;
  DatabaseHelper db;
  final HttpAuthApi auth;
  final SessionStore store;
  final SessionProvider session;
  final MovementProvider movements;
  final IncomeProvider incomes;

  /// Abre un teléfono nuevo e inicia sesión con [email].
  static Future<_Phone> open(Uri base, String email) async {
    final dir = Directory.systemTemp.createTempSync('kopay_e2e_mi');
    final db = DatabaseHelper.withFactory(
      databaseFactoryFfi,
      '${dir.path}/${DatabaseHelper.fileName}',
    );
    final auth = HttpAuthApi(baseUrl: base);
    final store = MemorySessionStore();
    final session = SessionProvider(api: auth, store: store);
    await session.login(email: email, password: _password);
    final phone = _Phone._(
      dir,
      db,
      auth,
      store,
      session,
      MovementProvider(
        database: db,
        api: HttpMovementsApi(baseUrl: base),
      ),
      IncomeProvider(
        database: db,
        api: HttpIncomesApi(baseUrl: base),
      ),
    );
    await phone.bind();
    return phone;
  }

  /// Vuelve a abrir la app en el mismo teléfono: la misma carpeta y la
  /// misma sesión guardada, con la dirección de la API en [base].
  static Future<_Phone> reopen(_Phone before, Uri base) async {
    final db = DatabaseHelper.withFactory(
      databaseFactoryFfi,
      '${before.dir.path}/${DatabaseHelper.fileName}',
    );
    final auth = HttpAuthApi(baseUrl: base);
    final session = SessionProvider(api: auth, store: before.store);
    await session.restore();
    final phone = _Phone._(
      before.dir,
      db,
      auth,
      before.store,
      session,
      MovementProvider(
        database: db,
        api: HttpMovementsApi(baseUrl: base),
      ),
      IncomeProvider(
        database: db,
        api: HttpIncomesApi(baseUrl: base),
      ),
    );
    await phone.movements.load();
    await phone.incomes.load();
    await phone.bind();
    return phone;
  }

  /// Conecta los proveedores a la sesión y espera a que sincronicen.
  Future<void> bind() async {
    movements.bindSession(session);
    incomes.bindSession(session);
    await Future<void>.delayed(Duration.zero);
    await movements.whenIdle();
    await incomes.whenIdle();
  }

  Future<void> close({bool deleteFiles = true}) async {
    movements.dispose();
    incomes.dispose();
    auth.close();
    await db.close();
    if (deleteFiles) dir.deleteSync(recursive: true);
  }
}

void main() {
  sqfliteFfiInit();
  final skip = _apiUrl.isEmpty ? 'Sin API_URL' : null;
  final base = Uri.tryParse(_apiUrl);

  final run = DateTime.now().microsecondsSinceEpoch;
  var account = 0;
  late String email;
  late HttpAuthApi admin;
  final phones = <_Phone>[];

  /// Cuenta nueva por prueba: el correo no se repite entre ejecuciones.
  Future<String> newAccount() async {
    final mail = 'mi$run.${account++}@mail.com';
    await admin.register(name: 'Ana', email: mail, password: _password);
    return mail;
  }

  Future<_Phone> phone([String? mail]) async {
    final p = await _Phone.open(base!, mail ?? email);
    phones.add(p);
    return p;
  }

  setUp(() async {
    if (skip != null) return;
    admin = HttpAuthApi(baseUrl: base);
    email = await newAccount();
  });

  tearDown(() async {
    if (skip != null) return;
    for (final p in phones) {
      await p.close();
    }
    phones.clear();
    admin.close();
  });

  /// Lo que guarda la API para la cuenta de [p].
  Future<List<RemoteMovement>> remoteMovements(_Phone p) =>
      p.session.authorized(HttpMovementsApi(baseUrl: base).list);
  Future<List<RemoteIncome>> remoteIncomes(_Phone p) =>
      p.session.authorized(HttpIncomesApi(baseUrl: base).list);

  final gasto = Movement(
    amount: -150.55,
    description: 'Súper',
    category: 'Comida',
    date: DateTime(2026, 11, 26),
  );

  test('E2E-MI-01 · HU-01 · HU-02 · HU-03 · HU-07 · HU-08 · HU-09 · alta, '
      'orden, mes y balance con la API real', () async {
    final p = await phone();

    await p.movements.add(gasto);
    await p.movements.add(
      Movement(
        amount: 500,
        description: 'Venta',
        category: 'Otros',
        date: DateTime(2026, 11, 3),
      ),
    );
    await p.movements.add(
      Movement(
        amount: -40,
        description: 'Taxi',
        category: 'Transporte',
        date: DateTime(2026, 10, 30),
      ),
    );
    await p.incomes.add(
      Income(name: 'Nómina', amount: 12500.75, date: DateTime(2026, 11, 15)),
    );

    final remote = await remoteMovements(p);
    expect(remote, hasLength(3));
    expect(remote.every((r) => r.version == 1), isTrue);
    expect((await remoteIncomes(p)).single.income.amount, 12500.75);

    // HU-07: del más reciente al más antiguo.
    expect(p.movements.movements.map((m) => m.description), [
      'Súper',
      'Venta',
      'Taxi',
    ]);
    // HU-08: solo los de noviembre.
    expect(p.movements.forMonth(_november).map((m) => m.description), [
      'Súper',
      'Venta',
    ]);
    // HU-03 y HU-09: la entrada suma como ingreso y el saldo cuadra.
    final summary = MonthSummary.of(
      p.movements.movements,
      p.incomes.incomes,
      _november,
    );
    expect(summary.income, closeTo(13000.75, 0.001));
    expect(summary.expenses, closeTo(150.55, 0.001));
    expect(summary.balance, closeTo(12850.20, 0.001));
  }, skip: skip);

  test('E2E-MI-02 · HU-05 · HU-06 · editar sube la versión y borrar quita '
      'el registro de la API y del teléfono', () async {
    final p = await phone();
    final saved = await p.movements.add(gasto);
    final income = await p.incomes.add(
      Income(name: 'Nómina', amount: 1000, date: DateTime(2026, 11, 15)),
    );

    await p.movements.update(
      Movement(
        id: saved.id,
        amount: -160,
        description: 'Súper del mes',
        category: 'Comida',
        date: saved.date,
      ),
    );
    await p.incomes.update(
      Income(
        id: income.id,
        name: 'Nómina quincena',
        amount: 1200,
        date: income.date,
      ),
    );

    final movement = (await remoteMovements(p)).single;
    expect(movement.version, 2);
    expect(movement.movement.description, 'Súper del mes');
    expect(movement.movement.amount, -160);
    final remoteIncome = (await remoteIncomes(p)).single;
    expect(remoteIncome.version, 2);
    expect(remoteIncome.income.amount, 1200);

    await p.movements.delete(saved.id!);
    await p.incomes.delete(income.id!);

    expect(await remoteMovements(p), isEmpty);
    expect(await remoteIncomes(p), isEmpty);
    expect(await p.db.getMovements(), isEmpty);
    expect(await p.db.getIncomes(), isEmpty);
  }, skip: skip);

  test('E2E-MI-03 · HU-04 · un registro incompleto no se guarda ni en el '
      'teléfono ni en la API', () async {
    final p = await phone();

    for (final invalid in [
      Movement(
        amount: 0,
        description: 'Cero',
        category: 'Comida',
        date: DateTime(2026, 11, 26),
      ),
      Movement(
        amount: -10,
        description: '   ',
        category: 'Comida',
        date: DateTime(2026, 11, 26),
      ),
      Movement(
        amount: -10,
        description: 'Sin categoría',
        category: '',
        date: DateTime(2026, 11, 26),
      ),
    ]) {
      await expectLater(
        p.movements.add(invalid),
        throwsA(isA<ValidationException>()),
        reason: invalid.description,
      );
    }
    await expectLater(
      p.incomes.add(Income(name: '', amount: 10, date: DateTime(2026, 11, 1))),
      throwsA(isA<ValidationException>()),
    );

    expect(await remoteMovements(p), isEmpty);
    expect(await remoteIncomes(p), isEmpty);
    expect(await p.db.getMovements(), isEmpty);
    expect(await p.db.getIncomes(), isEmpty);
  }, skip: skip);

  test('E2E-MI-04 · HU-29 · al reabrir la app sin red, con la sesión '
      'iniciada, los registros siguen y se marcan sin conexión', () async {
    final p = await phone();
    await p.movements.add(gasto);
    await p.incomes.add(
      Income(name: 'Nómina', amount: 12500.75, date: DateTime(2026, 11, 15)),
    );
    await p.close(deleteFiles: false);
    phones.remove(p);

    final reopened = await _Phone.reopen(p, _noNetwork);
    phones.add(reopened);

    expect(reopened.session.isSignedIn, isTrue);
    expect(reopened.movements.movements.single.description, 'Súper');
    expect(reopened.incomes.incomes.single.name, 'Nómina');
    expect(reopened.movements.offline, isTrue);
    expect(reopened.incomes.offline, isTrue);
  }, skip: skip);

  test('E2E-MI-05 · HU-34 · HU-36 · otro teléfono ve lo mismo, una versión '
      'vieja da 409, otra cuenta no ve nada y cerrar sesión borra la '
      'copia', () async {
    final first = await phone();
    final saved = await first.movements.add(gasto);
    final income = await first.incomes.add(
      Income(name: 'Nómina', amount: 1000, date: DateTime(2026, 11, 15)),
    );

    // Segundo teléfono con la misma cuenta.
    final second = await phone();
    expect(second.movements.movements.single.description, 'Súper');
    expect(second.incomes.incomes.single.name, 'Nómina');

    await second.movements.update(
      second.movements.movements.single.copyWith(description: 'Súper 2'),
    );
    await second.incomes.update(
      Income(
        id: second.incomes.incomes.single.id,
        name: 'Nómina 2',
        amount: 1000,
        date: DateTime(2026, 11, 15),
      ),
    );

    // El primero todavía tiene la versión vieja de las dos.
    await expectLater(
      first.movements.update(saved.copyWith(amount: -999)),
      throwsA(isA<ApiException>().having((e) => e.status, 'status', 409)),
    );
    await expectLater(
      first.incomes.update(
        Income(
          id: income.id,
          name: 'Cambio viejo',
          amount: 5,
          date: income.date,
        ),
      ),
      throwsA(isA<ApiException>().having((e) => e.status, 'status', 409)),
    );
    expect(first.movements.movements.single.description, 'Súper 2');
    expect(first.incomes.incomes.single.name, 'Nómina 2');

    // Otra cuenta no ve nada de la primera.
    final other = await phone(await newAccount());
    expect(other.movements.movements, isEmpty);
    expect(other.incomes.incomes, isEmpty);
    expect(await remoteMovements(other), isEmpty);

    // Cerrar sesión borra la copia del teléfono.
    await first.session.logout();
    await first.bind();
    expect(first.movements.movements, isEmpty);
    expect(first.incomes.incomes, isEmpty);
    expect(await first.db.getMovements(), isEmpty);
    expect(await first.db.getIncomes(), isEmpty);
  }, skip: skip);
}
