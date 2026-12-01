// S5-20 · Recuperación de acceso y sincronización de punta a punta con la
// API Node y PostgreSQL (HU-32 y HU-36).
//
// Casos nuevos E2E-FIN-01 a E2E-FIN-07. El código de recuperación llega
// por correo; en `development` la API lo escribe en su consola
// (contrato §3.7), así que la prueba lo lee del archivo donde se guardó la
// salida de la API. Las "dos instalaciones" son dos carpetas con su propia
// SQLite y su propia sesión. Se omiten si falta alguno de los datos de la
// API. Están descritos en docs/pruebas-s5-20.md.
//
//   flutter test test/e2e_recovery_sync_api_test.dart \
//     --dart-define=API_URL=http://127.0.0.1:3000 \
//     --dart-define=API_LOG=ruta/de/la/salida-de-la-api.log \
//     --dart-define=E2E_DB=postgres://usuario:clave@localhost:5432/kopay_e2e

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:kopay/database/database_helper.dart';
import 'package:kopay/models/card_model.dart';
import 'package:kopay/models/debt_model.dart';
import 'package:kopay/models/income_model.dart';
import 'package:kopay/models/movement_model.dart';
import 'package:kopay/providers/card_provider.dart';
import 'package:kopay/providers/debt_provider.dart';
import 'package:kopay/providers/income_provider.dart';
import 'package:kopay/providers/movement_provider.dart';
import 'package:kopay/providers/session_provider.dart';
import 'package:kopay/providers/settings_provider.dart';
import 'package:kopay/screens/login_screen.dart';
import 'package:kopay/services/auth_api.dart';
import 'package:kopay/services/cards_api.dart';
import 'package:kopay/services/debts_api.dart';
import 'package:kopay/services/http_auth_api.dart';
import 'package:kopay/services/incomes_api.dart';
import 'package:kopay/services/movements_api.dart';
import 'package:kopay/services/recovery_api.dart';
import 'package:kopay/services/session_store.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _apiUrl = String.fromEnvironment('API_URL');
const _apiLog = String.fromEnvironment('API_LOG');
const _database = String.fromEnvironment('E2E_DB');
const _psql = String.fromEnvironment('PSQL', defaultValue: 'psql');

const _password = 'kopay2026';
const _newPassword = 'nueva2026';
const _invalidCode = 'El código no es válido o ya venció';
const _tooMany = 'Demasiados intentos. Pide un código nuevo.';

class _SpanishSettings extends SettingsProvider {
  @override
  String get language => 'es';
}

/// Consulta PostgreSQL y devuelve una línea por fila.
Future<List<String>> sql(String query) async {
  final result = await Process.run(
    _psql,
    ['-X', '-w', '-v', 'ON_ERROR_STOP=1', '-d', _database, '-tAc', query],
    environment: {'PGCLIENTENCODING': 'UTF8'},
    stdoutEncoding: utf8,
    stderrEncoding: const SystemEncoding(),
  );
  expect(result.exitCode, 0, reason: '${result.stderr}');
  return (result.stdout as String)
      .split('\n')
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty)
      .toList();
}

/// Códigos que la API escribió en su consola para [email], en orden.
List<String> codesLogged(String email) {
  final line = RegExp('${RegExp.escape(email)}: (\\d{6})\$', multiLine: true);
  return line
      .allMatches(File(_apiLog).readAsStringSync())
      .map((m) => m.group(1)!)
      .toList();
}

/// Espera el código número [count] de [email] en la consola de la API.
Future<String> waitForCode(String email, {required int count}) async {
  for (var i = 0; i < 100; i++) {
    final codes = codesLogged(email);
    if (codes.length >= count) return codes[count - 1];
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
  fail('La API no escribió el código $count de $email en su consola');
}

/// Un código que no es [real].
String wrongCode(String real) => real == '111111' ? '222222' : '111111';

/// Una instalación de la app: su SQLite, su sesión y los cuatro proveedores.
class _Phone {
  _Phone._(this.dir, this.db, this.auth, this.store, this.session, this.base)
    : movements = MovementProvider(
        database: db,
        api: HttpMovementsApi(baseUrl: base),
      ),
      incomes = IncomeProvider(
        database: db,
        api: HttpIncomesApi(baseUrl: base),
      ),
      cards = CardProvider(
        database: db,
        api: HttpCardsApi(baseUrl: base),
      ),
      debts = DebtProvider(
        database: db,
        api: HttpDebtsApi(baseUrl: base),
      );

  final Directory dir;
  final DatabaseHelper db;
  final HttpAuthApi auth;
  final SessionStore store;
  final SessionProvider session;
  final Uri base;
  final MovementProvider movements;
  final IncomeProvider incomes;
  final CardProvider cards;
  final DebtProvider debts;

  static _Phone empty(Uri base) {
    final dir = Directory.systemTemp.createTempSync('kopay_e2e_fin');
    final db = DatabaseHelper.withFactory(
      databaseFactoryFfi,
      '${dir.path}/${DatabaseHelper.fileName}',
    );
    final auth = HttpAuthApi(baseUrl: base);
    final store = MemorySessionStore();
    return _Phone._(
      dir,
      db,
      auth,
      store,
      SessionProvider(api: auth, store: store),
      base,
    );
  }

  /// Inicia sesión y espera a que todo sincronice.
  Future<void> signIn(String email, [String password = _password]) async {
    await session.login(email: email, password: password);
    await bind();
  }

  Future<void> bind() async {
    movements.bindSession(session);
    incomes.bindSession(session);
    cards.bindSession(session);
    debts.bindSession(session);
    await Future<void>.delayed(Duration.zero);
    await movements.whenIdle();
    await incomes.whenIdle();
    await cards.whenIdle();
    await debts.whenIdle();
  }

  Future<void> signOut() async {
    await session.logout();
    await bind();
  }

  /// Pide los cambios de la API, como al volver a abrir la app.
  Future<void> refresh() async {
    await movements.sync();
    await incomes.sync();
    await cards.sync();
    await debts.sync();
  }

  Future<void> close() async {
    movements.dispose();
    incomes.dispose();
    cards.dispose();
    debts.dispose();
    auth.close();
    await db.close();
    dir.deleteSync(recursive: true);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  final skip = _apiUrl.isEmpty || _apiLog.isEmpty || _database.isEmpty
      ? 'Sin API_URL, API_LOG o E2E_DB (docs/pruebas-s5-20.md)'
      : null;
  final base = Uri.tryParse(_apiUrl);

  final run = DateTime.now().microsecondsSinceEpoch;
  var account = 0;
  late HttpAuthApi admin;
  late HttpRecoveryApi recovery;
  final phones = <_Phone>[];

  /// Cuenta nueva por prueba: el correo no se repite entre ejecuciones.
  Future<String> newAccount() async {
    final mail = 'fin$run.${account++}@mail.com';
    await admin.register(name: 'Ana', email: mail, password: _password);
    return mail;
  }

  _Phone newPhone() {
    final p = _Phone.empty(base!);
    phones.add(p);
    return p;
  }

  /// Hace que el último código de [email] ya pueda reemplazarse: la API
  /// espera un minuto entre correos (contrato §3.7).
  Future<void> allowNewCode(String email) => sql(
    "UPDATE password_resets SET created_at = created_at - interval '5 minutes', "
    "expires_at = expires_at - interval '5 minutes' "
    "WHERE user_id = (SELECT id FROM users WHERE email = '$email')",
  );

  Future<void> expectInvalidCode(Future<void> attempt) => expectLater(
    attempt,
    throwsA(
      isA<ApiException>()
          .having((e) => e.status, 'status', 400)
          .having((e) => e.fields['code'], 'fields.code', _invalidCode),
    ),
  );

  setUp(() {
    if (skip != null) return;
    // flutter_test bloquea la red; aquí se necesita la real.
    HttpOverrides.global = null;
    admin = HttpAuthApi(baseUrl: base);
    recovery = HttpRecoveryApi(baseUrl: base);
  });

  tearDown(() async {
    if (skip != null) return;
    for (final p in phones) {
      await p.close();
    }
    phones.clear();
    admin.close();
    recovery.close();
  });

  group('Recuperación de acceso', () {
    /// Pasos de la pantalla con tiempo real: la red responde con el reloj
    /// real y la pantalla avanza con el simulado.
    Future<void> waitFor(WidgetTester tester, Finder target) async {
      for (var i = 0; i < 300 && target.evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(target, findsWidgets);
      for (var i = 0; i < 20; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    Future<void> tapKey(WidgetTester tester, String key) async {
      await tester.ensureVisible(find.byKey(Key(key)));
      await tester.pump();
      await tester.tap(find.byKey(Key(key)));
      await tester.pump();
    }

    testWidgets('E2E-FIN-01 · HU-32 · desde las pantallas: pedir el código, '
        'cambiar la contraseña y entrar con la nueva', (tester) async {
      HttpOverrides.global = null;
      final email = (await tester.runAsync(newAccount))!;
      final auth = HttpAuthApi(baseUrl: base);
      final session = SessionProvider(api: auth, store: MemorySessionStore());
      tester.view.physicalSize = const Size(1170, 2532); // 390 × 844 pt
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            Provider<AuthApi>.value(value: auth),
            Provider<RecoveryApi>.value(value: HttpRecoveryApi(baseUrl: base)),
            ChangeNotifierProvider<SessionProvider>.value(value: session),
            ChangeNotifierProvider<SettingsProvider>.value(
              value: _SpanishSettings(),
            ),
          ],
          child: const MaterialApp(home: LoginScreen()),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('login-email')), email);
      await tapKey(tester, 'login-forgot');
      await tester.pumpAndSettle();
      await tapKey(tester, 'recover-send');
      await waitFor(tester, find.byKey(const Key('recover-code')));

      final code = (await tester.runAsync(() => waitForCode(email, count: 1)))!;
      await tester.enterText(find.byKey(const Key('recover-code')), code);
      await tester.enterText(
        find.byKey(const Key('recover-password')),
        _newPassword,
      );
      await tapKey(tester, 'recover-submit');
      await waitFor(tester, find.byKey(const Key('login-submit')));

      // De regreso en Iniciar sesión con el correo escrito y sin sesión.
      expect(find.text(email), findsOneWidget);
      expect(session.isSignedIn, isFalse);

      // La contraseña anterior ya no sirve; la nueva sí.
      await tester.enterText(
        find.byKey(const Key('login-password')),
        _password,
      );
      await tapKey(tester, 'login-submit');
      await waitFor(tester, find.text('Correo o contraseña incorrectos'));
      expect(session.isSignedIn, isFalse);
      await tester.enterText(
        find.byKey(const Key('login-password')),
        _newPassword,
      );
      await tapKey(tester, 'login-submit');
      for (var i = 0; i < 300 && !session.isSignedIn; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(session.isSignedIn, isTrue);
      expect(session.user!.email, email);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(minutes: 1));
      auth.close();
    }, skip: skip != null);

    test('E2E-FIN-02 · HU-32 · un código incorrecto, vencido, usado o '
        'reemplazado, o un correo sin cuenta, dan el mismo error', () async {
      final email = await newAccount();
      await recovery.recover(email);
      final code = await waitForCode(email, count: 1);

      // Incorrecto y correo sin cuenta: el mismo mensaje.
      await expectInvalidCode(
        recovery.reset(
          email: email,
          code: wrongCode(code),
          password: _newPassword,
        ),
      );
      await expectInvalidCode(
        recovery.reset(
          email: 'nadie$run@mail.com',
          code: code,
          password: _newPassword,
        ),
      );

      // Vencido: el mismo código, pero ya pasaron más de 15 minutos.
      await sql(
        "UPDATE password_resets SET created_at = now() - interval '30 minutes', "
        "expires_at = now() - interval '15 minutes' "
        "WHERE user_id = (SELECT id FROM users WHERE email = '$email')",
      );
      await expectInvalidCode(
        recovery.reset(email: email, code: code, password: _newPassword),
      );

      // Usado: con un código nuevo sirve una vez y la segunda no.
      await recovery.recover(email);
      final fresh = await waitForCode(email, count: 2);
      await recovery.reset(email: email, code: fresh, password: _newPassword);
      await expectInvalidCode(
        recovery.reset(email: email, code: fresh, password: 'otra2026x'),
      );

      // Reemplazado: pedir otro código invalida el anterior.
      final other = await newAccount();
      await recovery.recover(other);
      final first = await waitForCode(other, count: 1);
      await allowNewCode(other);
      await recovery.recover(other);
      final second = await waitForCode(other, count: 2);
      if (first != second) {
        await expectInvalidCode(
          recovery.reset(email: other, code: first, password: _newPassword),
        );
      }
      await recovery.reset(email: other, code: second, password: _newPassword);

      // Las dos cuentas entran con la contraseña nueva y no con la anterior.
      for (final mail in [email, other]) {
        await expectLater(
          admin.login(email: mail, password: _password),
          throwsA(isA<ApiException>().having((e) => e.status, 's', 401)),
        );
        expect(
          (await admin.login(email: mail, password: _newPassword)).user.email,
          mail,
        );
      }
    }, skip: skip);

    test('E2E-FIN-03 · HU-32 · después de 5 intentos fallidos el código '
        'queda invalidado, aun con el correcto, hasta pedir otro', () async {
      final email = await newAccount();
      await recovery.recover(email);
      final code = await waitForCode(email, count: 1);

      for (var i = 0; i < 5; i++) {
        await expectInvalidCode(
          recovery.reset(
            email: email,
            code: wrongCode(code),
            password: _newPassword,
          ),
        );
      }
      for (final attempt in [wrongCode(code), code]) {
        await expectLater(
          recovery.reset(email: email, code: attempt, password: _newPassword),
          throwsA(
            isA<ApiException>()
                .having((e) => e.status, 'status', 429)
                .having((e) => e.code, 'code', ApiErrorCode.tooManyAttempts)
                .having((e) => e.message, 'message', _tooMany),
          ),
        );
      }
      await expectLater(
        admin.login(email: email, password: _newPassword),
        throwsA(isA<ApiException>().having((e) => e.status, 's', 401)),
      );

      // Un código nuevo vuelve a funcionar.
      await allowNewCode(email);
      await recovery.recover(email);
      final fresh = await waitForCode(email, count: 2);
      await recovery.reset(email: email, code: fresh, password: _newPassword);
      expect(
        (await admin.login(email: email, password: _newPassword)).user.email,
        email,
      );
    }, skip: skip);

    test('E2E-FIN-04 · HU-32 · HU-34 · HU-36 · cambiar la contraseña cierra '
        'las sesiones de los dos teléfonos y los datos siguen al volver a '
        'entrar', () async {
      final email = await newAccount();
      final a = newPhone();
      final b = newPhone();
      await a.signIn(email);
      await b.signIn(email);
      await a.movements.add(
        Movement(
          amount: -45,
          description: 'Café',
          category: 'Comida',
          date: DateTime(2026, 12, 1),
        ),
      );
      await b.movements.sync();
      expect(b.movements.movements.single.description, 'Café');

      await recovery.recover(email);
      final code = await waitForCode(email, count: 1);
      await recovery.reset(email: email, code: code, password: _newPassword);

      // Los dos teléfonos pierden la sesión, también al renovar.
      for (final phone in [a, b]) {
        await expectLater(
          phone.session.authorized(phone.auth.me),
          throwsA(isA<ApiException>().having((e) => e.status, 's', 401)),
        );
        expect(phone.session.status, SessionStatus.signedOut);
        expect(phone.session.sessionExpired, isTrue);
      }
      await a.bind();

      // Con la contraseña nueva, el teléfono vuelve a ver lo guardado.
      await a.signIn(email, _newPassword);
      expect(a.movements.movements.single.description, 'Café');
      expect(a.session.sessionExpired, isFalse);
      expect(
        await sql(
          "SELECT count(*) FROM movements WHERE user_id = "
          "(SELECT id FROM users WHERE email = '$email')",
        ),
        ['1'],
      );
    }, skip: skip);

    test('E2E-FIN-05 · HU-32 · el código y la contraseña no salen en la '
        'respuesta ni se guardan en claro', () async {
      final email = await newAccount();
      final raw = await http.post(
        base!.replace(path: '/api/auth/recover'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'email': email}),
      );
      final code = await waitForCode(email, count: 1);
      expect(raw.statusCode, 200);
      expect((jsonDecode(raw.body) as Map).keys, ['message']);
      expect(raw.body, isNot(contains(code)));

      await recovery.reset(email: email, code: code, password: _newPassword);

      final hashes = await sql(
        'SELECT code_hash FROM password_resets WHERE user_id = '
        "(SELECT id FROM users WHERE email = '$email')",
      );
      expect(hashes, hasLength(1));
      expect(hashes.single, matches(RegExp(r'^[0-9a-f]{64}$')));
      expect(hashes.single, isNot(contains(code)));
      expect(
        await sql(
          "SELECT (password_hash LIKE 'scrypt\$%') || '|' || "
          "(position('$_newPassword' IN password_hash) = 0) "
          "FROM users WHERE email = '$email'",
        ),
        ['true|true'],
      );
      // La consola de la API muestra el código de prueba, nunca la contraseña.
      expect(File(_apiLog).readAsStringSync(), isNot(contains(_newPassword)));
    }, skip: skip);
  });

  group('Sincronización entre instalaciones', () {
    test('E2E-FIN-06 · HU-36 · lo guardado antes de iniciar sesión sube una '
        'sola vez, y entrar y salir varias veces no duplica nada', () async {
      final email = await newAccount();
      final a = newPhone();
      // Antes de iniciar sesión todo queda solo en el teléfono.
      await a.movements.add(
        Movement(
          amount: -150.55,
          description: 'Súper',
          category: 'Comida',
          date: DateTime(2026, 12, 1),
        ),
      );
      await a.incomes.add(
        Income(name: 'Nómina', amount: 12500.75, date: DateTime(2026, 12, 1)),
      );
      await a.cards.add(
        const CardModel(
          name: 'Oro',
          bank: 'BBVA',
          creditLimit: 20000,
          usedBalance: 4500,
          cutDay: 5,
          paymentDay: 25,
        ),
      );
      await a.debts.add(
        DebtModel(
          name: 'Préstamo auto',
          monthlyPayment: 3500,
          remainingBalance: 7000,
          dueDate: DateTime(2026, 12, 20),
        ),
      );

      Future<void> expectOnce(_Phone p, {required String donde}) async {
        expect(
          [
            p.movements.movements.length,
            p.incomes.incomes.length,
            p.cards.cards.length,
            p.debts.debts.length,
          ],
          [1, 1, 1, 1],
          reason: donde,
        );
        expect(p.movements.movements.single.description, 'Súper');
        expect(p.incomes.incomes.single.name, 'Nómina');
        expect(p.cards.cards.single.name, 'Oro');
        expect(p.debts.debts.single.name, 'Préstamo auto');
      }

      Future<void> expectApiOnce() async {
        for (final tabla in ['movements', 'incomes', 'cards', 'debts']) {
          expect(
            await sql(
              'SELECT count(*) FROM $tabla WHERE user_id = '
              "(SELECT id FROM users WHERE email = '$email')",
            ),
            ['1'],
            reason: tabla,
          );
        }
      }

      await a.signIn(email);
      await expectOnce(a, donde: 'primer teléfono, al iniciar sesión');
      await expectApiOnce();

      final b = newPhone();
      await b.signIn(email);
      await expectOnce(b, donde: 'segundo teléfono');

      // Entrar y salir varias veces, en los dos.
      for (var i = 0; i < 2; i++) {
        await a.signOut();
        await b.signOut();
        expect(a.movements.movements, isEmpty);
        expect(b.cards.cards, isEmpty);
        await a.signIn(email);
        await b.signIn(email);
        await expectOnce(a, donde: 'primer teléfono, vuelta ${i + 1}');
        await expectOnce(b, donde: 'segundo teléfono, vuelta ${i + 1}');
      }
      await expectApiOnce();

      // Otra cuenta en el mismo teléfono no ve nada de la primera.
      final other = await newAccount();
      await a.signOut();
      await a.signIn(other);
      expect(a.movements.movements, isEmpty);
      expect(a.incomes.incomes, isEmpty);
      expect(a.cards.cards, isEmpty);
      expect(a.debts.debts, isEmpty);
    }, skip: skip);

    test('E2E-FIN-07 · HU-36 · altas, pagos, ediciones y borrados de un '
        'teléfono aparecen en el otro, de los cuatro tipos de datos', () async {
      final email = await newAccount();
      final a = newPhone();
      final b = newPhone();
      await a.signIn(email);
      await b.signIn(email);

      // A crea y paga.
      await a.movements.add(
        Movement(
          amount: -45,
          description: 'Café',
          category: 'Comida',
          date: DateTime(2026, 12, 1),
        ),
      );
      final nomina = await a.incomes.add(
        Income(name: 'Nómina', amount: 1000, date: DateTime(2026, 12, 1)),
      );
      final oro = await a.cards.add(
        const CardModel(
          name: 'Oro',
          bank: 'BBVA',
          creditLimit: 20000,
          usedBalance: 3000,
          cutDay: 5,
          paymentDay: 25,
        ),
      );
      final auto = await a.debts.add(
        DebtModel(
          name: 'Préstamo auto',
          monthlyPayment: 1500,
          remainingBalance: 9000,
          dueDate: DateTime(2026, 12, 20),
        ),
      );
      await a.cards.pay(oro.id!, 500, date: DateTime(2026, 12, 1));
      await a.debts.pay(auto.id!, 1500, date: DateTime(2026, 12, 1));

      // B los ve, con los saldos y los pagos.
      await b.refresh();
      expect(
        b.movements.movements
            .where((m) => !m.isPayment)
            .map((m) => m.description),
        ['Café'],
      );
      expect(b.incomes.incomes.single.name, 'Nómina');
      expect(b.cards.cards.single.usedBalance, 2500);
      expect(b.debts.debts.single.remainingBalance, 7500);
      expect(
        (await b.cards.paymentsOf(b.cards.cards.single.id!)).single.amount,
        -500,
      );
      expect(
        (await b.debts.paymentsOf(b.debts.debts.single.id!)).single.amount,
        -1500,
      );

      // B edita, paga y borra.
      await b.cards.update(b.cards.cards.single.copyWith(name: 'Oro Plus'));
      await b.debts.pay(
        b.debts.debts.single.id!,
        500,
        date: DateTime(2026, 12, 2),
      );
      await b.incomes.delete(b.incomes.incomes.single.id!);

      // A lo ve igual.
      await a.refresh();
      expect(a.cards.byId(oro.id!)!.name, 'Oro Plus');
      expect(a.debts.byId(auto.id!)!.remainingBalance, 7000);
      expect(a.incomes.byId(nomina.id!), isNull);
      expect(a.incomes.incomes, isEmpty);

      // La API guarda un solo registro de cada uno. Los pagos también son
      // movimientos: el café y los tres pagos (uno de tarjeta y dos de deuda).
      for (final (consulta, esperado) in [
        ("SELECT count(*) FROM movements WHERE type = 'regular' AND", '1'),
        ("SELECT count(*) FROM movements WHERE type = 'payment' AND", '3'),
        ('SELECT count(*) FROM incomes WHERE', '0'),
        ('SELECT count(*) FROM cards WHERE', '1'),
        ('SELECT count(*) FROM debts WHERE', '1'),
      ]) {
        expect(
          await sql(
            "$consulta user_id = (SELECT id FROM users WHERE email = '$email')",
          ),
          [esperado],
          reason: consulta,
        );
      }
      // Otra cuenta no ve nada.
      final c = newPhone();
      await c.signIn(await newAccount());
      expect(c.movements.movements, isEmpty);
      expect(c.cards.cards, isEmpty);
      expect(c.debts.debts, isEmpty);
    }, skip: skip);
  });
}
