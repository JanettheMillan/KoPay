import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';

import '../models/card_model.dart';
import '../models/debt_model.dart';
import '../models/income_model.dart';
import '../models/movement_model.dart';

/// Acceso único a la base SQLite local de KoPay.
///
/// Crea las tablas `movements`, `incomes`, `cards`, `debts` y `settings`
/// la primera vez que se abre y ofrece alta, lectura, edición y borrado
/// de movimientos, ingresos, tarjetas y deudas. Las listas se devuelven de la fecha más reciente a la
/// más antigua.
class DatabaseHelper {
  static const String fileName = 'kopay.db';

  /// 1: movimientos, ingresos y ajustes (S1-08).
  /// 2: tarjetas (S2-07).
  /// 3: deudas (S2-08).
  /// 4: pagos asociados a tarjetas y deudas en `movements` (S2-09).
  /// 5: relación con los movimientos de la API (S5-07).
  /// 6: relación con los ingresos de la API (S5-08).
  /// 7: registros que la API rechazó al subirlos (S5-19).
  /// 8: relación con las tarjetas y deudas de la API (S5-10).
  static const int version = 8;

  static const String movementsTable = 'movements';
  static const String incomesTable = 'incomes';
  static const String settingsTable = 'settings';
  static const String cardsTable = 'cards';
  static const String debtsTable = 'debts';

  /// Qué movimiento local corresponde a cuál de la API (S5-07).
  static const String movementRemoteTable = 'movement_remote';

  /// Qué ingreso local corresponde a cuál de la API (S5-08).
  static const String incomeRemoteTable = 'income_remote';

  /// Qué tarjeta local corresponde a cuál de la API (S5-10).
  static const String cardRemoteTable = 'card_remote';

  /// Qué deuda local corresponde a cuál de la API (S5-10).
  static const String debtRemoteTable = 'debt_remote';

  /// Registros locales que la API rechazó al subirlos (S5-19, S5-10).
  static const String uploadRejectedTable = 'upload_rejected';

  /// Categoría con la que se guardan los pagos de tarjeta y de deuda.
  static const String paymentCategory = 'Pago';

  /// Ajustes con los que arranca una instalación nueva.
  static const Map<String, String> defaultSettings = {
    'currency': 'MXN',
    'language': 'es',
  };

  /// Categorías de gasto iniciales; se guardan en `settings` como JSON.
  static const List<String> defaultCategories = [
    'Comida',
    'Transporte',
    'Servicios',
    'Vivienda',
    'Entretenimiento',
    'Salud',
    'Otros',
  ];

  /// Instancia compartida que usa la app.
  static final DatabaseHelper instance = DatabaseHelper._();

  DatabaseHelper._({DatabaseFactory? factory, String? path})
    : _factory = factory,
      _path = path;

  /// Instancia con otra fábrica y otra ruta, para pruebas.
  @visibleForTesting
  DatabaseHelper.withFactory(DatabaseFactory factory, String path)
    : _factory = factory,
      _path = path;

  final DatabaseFactory? _factory;
  final String? _path;
  Future<Database>? _db;

  /// Abre la base (y la crea si no existe). Las llamadas siguientes
  /// devuelven la misma conexión.
  Future<Database> get database => _db ??= _open();

  Future<Database> _open() async {
    final factory = _factory ?? databaseFactory;
    final path = _path ?? '${await factory.getDatabasesPath()}/$fileName';
    return factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: version,
        onCreate: _onCreate,
        onUpgrade: _onUpgrade,
      ),
    );
  }

  Future<void> _onCreate(Database db, int version) async {
    final batch = db.batch();

    // Monto con signo: negativo = gasto, positivo = entrada.
    // La fecha va en texto ISO 8601 para poder ordenarla.
    batch.execute('''
      CREATE TABLE $movementsTable (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        amount REAL NOT NULL,
        description TEXT NOT NULL,
        category TEXT NOT NULL,
        date TEXT NOT NULL,
        note TEXT
      )
    ''');
    batch.execute('CREATE INDEX idx_movements_date ON $movementsTable (date)');
    _addPaymentColumns(batch);

    batch.execute('''
      CREATE TABLE $incomesTable (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        amount REAL NOT NULL CHECK (amount >= 0),
        date TEXT NOT NULL,
        note TEXT
      )
    ''');
    batch.execute('CREATE INDEX idx_incomes_date ON $incomesTable (date)');

    batch.execute('''
      CREATE TABLE $settingsTable (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      )
    ''');
    for (final entry in defaultSettings.entries) {
      batch.insert(settingsTable, {'key': entry.key, 'value': entry.value});
    }
    batch.insert(settingsTable, {
      'key': 'categories',
      'value': jsonEncode(defaultCategories),
    });

    _createCardsTable(batch);
    _createDebtsTable(batch);
    _createMovementRemoteTable(batch);
    _createIncomeRemoteTable(batch);
    _createUploadRejectedTable(batch);
    _createCardDebtRemoteTables(batch);

    await batch.commit(noResult: true);
  }

  /// Migra una base creada con una versión anterior sin borrar datos.
  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    final batch = db.batch();
    if (oldVersion < 2) _createCardsTable(batch);
    if (oldVersion < 3) _createDebtsTable(batch);
    if (oldVersion < 4) _addPaymentColumns(batch);
    if (oldVersion < 5) _createMovementRemoteTable(batch);
    if (oldVersion < 6) _createIncomeRemoteTable(batch);
    if (oldVersion < 7) {
      _createUploadRejectedTable(batch);
    } else if (oldVersion < 8) {
      _widenUploadRejected(batch);
    }
    if (oldVersion < 8) _createCardDebtRemoteTables(batch);
    await batch.commit(noResult: true);
  }

  /// Relación entre un movimiento local y el de la API (S5-07): su `id`
  /// en el servidor (UUID) y la `version` que se leyó. Un movimiento sin
  /// fila aquí solo existe en el teléfono. Es una tabla aparte para no
  /// cambiar `Movement` ni el respaldo XLSX.
  static void _createMovementRemoteTable(Batch batch) {
    batch.execute('''
      CREATE TABLE $movementRemoteTable (
        movement_id INTEGER PRIMARY KEY,
        remote_id TEXT NOT NULL UNIQUE,
        version INTEGER NOT NULL CHECK (version > 0)
      )
    ''');
  }

  /// Relación entre un ingreso local y el de la API (S5-08), igual que
  /// [movementRemoteTable]: sin fila aquí, el ingreso solo existe en el
  /// teléfono. Tabla aparte para no cambiar `Income` ni el respaldo XLSX.
  static void _createIncomeRemoteTable(Batch batch) {
    batch.execute('''
      CREATE TABLE $incomeRemoteTable (
        income_id INTEGER PRIMARY KEY,
        remote_id TEXT NOT NULL UNIQUE,
        version INTEGER NOT NULL CHECK (version > 0)
      )
    ''');
  }

  /// Registros locales que la API rechazó con `400` al subirlos (S5-19):
  /// `kind` es `movement`, `income`, `card` o `debt` (los dos últimos
  /// desde S5-10). Al cerrar sesión se borran solo estos y la copia de la
  /// API; lo que no se subió por falta de red o por un error del servidor
  /// se queda en el teléfono.
  static void _createUploadRejectedTable(Batch batch, {String? name}) {
    batch.execute('''
      CREATE TABLE ${name ?? uploadRejectedTable} (
        kind TEXT NOT NULL
          CHECK (kind IN ('movement', 'income', 'card', 'debt')),
        local_id INTEGER NOT NULL,
        PRIMARY KEY (kind, local_id)
      )
    ''');
  }

  /// Versión 7 → 8: SQLite no deja cambiar un `CHECK`, así que la tabla
  /// se vuelve a crear con `card` y `debt`, conservando sus filas.
  static void _widenUploadRejected(Batch batch) {
    const tmp = '${uploadRejectedTable}_v8';
    _createUploadRejectedTable(batch, name: tmp);
    batch.execute(
      'INSERT INTO $tmp (kind, local_id) '
      'SELECT kind, local_id FROM $uploadRejectedTable',
    );
    batch.execute('DROP TABLE $uploadRejectedTable');
    batch.execute('ALTER TABLE $tmp RENAME TO $uploadRejectedTable');
  }

  /// Relación entre una tarjeta o deuda local y la de la API (S5-10),
  /// igual que [movementRemoteTable]. Sin fila aquí, solo existe en el
  /// teléfono. El `id` local no cambia al sincronizar, así que sus pagos
  /// (`movements.card_id` y `debt_id`) siguen ligados.
  static void _createCardDebtRemoteTables(Batch batch) {
    for (final (table, column) in [
      (cardRemoteTable, 'card_id'),
      (debtRemoteTable, 'debt_id'),
    ]) {
      batch.execute('''
        CREATE TABLE $table (
          $column INTEGER PRIMARY KEY,
          remote_id TEXT NOT NULL UNIQUE,
          version INTEGER NOT NULL CHECK (version > 0)
        )
      ''');
    }
  }

  /// Tabla de tarjetas (S2-07). Los importes no pueden ser negativos y
  /// los días de corte y pago van del 1 al 31.
  static void _createCardsTable(Batch batch) {
    batch.execute('''
      CREATE TABLE $cardsTable (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        bank TEXT NOT NULL,
        credit_limit REAL NOT NULL CHECK (credit_limit >= 0),
        used_balance REAL NOT NULL CHECK (used_balance >= 0),
        cut_day INTEGER NOT NULL CHECK (cut_day BETWEEN 1 AND 31),
        payment_day INTEGER NOT NULL CHECK (payment_day BETWEEN 1 AND 31),
        minimum_payment REAL NOT NULL DEFAULT 0 CHECK (minimum_payment >= 0)
      )
    ''');
  }

  /// Tabla de deudas (S2-08). Los importes no pueden ser negativos, la
  /// fecha va en texto ISO 8601 y el estado es `pending` o `paid`.
  static void _createDebtsTable(Batch batch) {
    batch.execute('''
      CREATE TABLE $debtsTable (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        monthly_payment REAL NOT NULL CHECK (monthly_payment >= 0),
        remaining_balance REAL NOT NULL CHECK (remaining_balance >= 0),
        due_date TEXT NOT NULL,
        status TEXT NOT NULL DEFAULT 'pending'
          CHECK (status IN ('pending', 'paid'))
      )
    ''');
    batch.execute('CREATE INDEX idx_debts_due_date ON $debtsTable (due_date)');
  }

  /// Columnas de `movements` que asocian un pago con su tarjeta o deuda
  /// (S2-09). Los movimientos que ya existían quedan como `regular`.
  static void _addPaymentColumns(Batch batch) {
    batch.execute(
      "ALTER TABLE $movementsTable ADD COLUMN type TEXT NOT NULL "
      "DEFAULT 'regular' CHECK (type IN ('regular', 'payment'))",
    );
    batch.execute('ALTER TABLE $movementsTable ADD COLUMN card_id INTEGER');
    batch.execute('ALTER TABLE $movementsTable ADD COLUMN debt_id INTEGER');
    batch.execute(
      'CREATE INDEX idx_movements_card ON $movementsTable (card_id)',
    );
    batch.execute(
      'CREATE INDEX idx_movements_debt ON $movementsTable (debt_id)',
    );
  }

  // ── Movimientos ──────────────────────────────────────────────

  /// Guarda un movimiento nuevo y lo devuelve con su `id`.
  Future<Movement> insertMovement(Movement movement) async {
    final db = await database;
    final map = movement.toMap()..remove('id');
    final id = await db.insert(movementsTable, map);
    return movement.copyWith(id: id);
  }

  /// Movimientos del más reciente al más antiguo. Con [month] devuelve
  /// solo los de ese mes y año.
  Future<List<Movement>> getMovements({DateTime? month}) async {
    final db = await database;
    final range = month == null ? null : _monthRange(month);
    final rows = await db.query(
      movementsTable,
      where: range == null ? null : 'date >= ? AND date < ?',
      whereArgs: range,
      orderBy: 'date DESC, id DESC',
    );
    return rows.map(Movement.fromMap).toList();
  }

  /// Movimiento con ese [id], o `null` si no existe.
  Future<Movement?> getMovement(int id) async {
    final db = await database;
    final rows = await db.query(
      movementsTable,
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : Movement.fromMap(rows.first);
  }

  /// Reemplaza los campos del movimiento guardado. Devuelve cuántas
  /// filas cambiaron (0 si el `id` no existe).
  Future<int> updateMovement(Movement movement) async {
    final id = _requireId(movement.id);
    final db = await database;
    return db.update(
      movementsTable,
      movement.toMap()..remove('id'),
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// Borra el movimiento y su relación con la API, si tiene. Devuelve
  /// cuántos movimientos se borraron.
  Future<int> deleteMovement(int id) async {
    final db = await database;
    return db.transaction((txn) async {
      await txn.delete(
        movementRemoteTable,
        where: 'movement_id = ?',
        whereArgs: [id],
      );
      await _unmarkRejected(txn, _movementKind, id);
      return txn.delete(movementsTable, where: 'id = ?', whereArgs: [id]);
    });
  }

  // ── Movimientos de la API (S5-07) ────────────────────────────

  /// `id` en el servidor y versión del movimiento local [movementId], o
  /// `null` si solo existe en el teléfono.
  Future<({String remoteId, int version})?> getMovementRemote(
    int movementId,
  ) async {
    final db = await database;
    final rows = await db.query(
      movementRemoteTable,
      where: 'movement_id = ?',
      whereArgs: [movementId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return (
      remoteId: rows.first['remote_id'] as String,
      version: rows.first['version'] as int,
    );
  }

  /// Guarda o actualiza la relación de [movementId] con el servidor.
  Future<void> setMovementRemote(
    int movementId, {
    required String remoteId,
    required int version,
  }) async {
    final db = await database;
    await db.insert(movementRemoteTable, {
      'movement_id': movementId,
      'remote_id': remoteId,
      'version': version,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  /// Movimientos normales que solo existen en el teléfono (sin relación
  /// con la API), del más antiguo al más reciente. Los pagos no cuentan:
  /// se manejan desde su tarjeta o deuda (S5-05).
  Future<List<Movement>> getLocalOnlyMovements() async {
    final db = await database;
    final rows = await db.rawQuery('''
      SELECT m.* FROM $movementsTable m
      WHERE m.type = 'regular'
        AND m.id NOT IN (SELECT movement_id FROM $movementRemoteTable)
      ORDER BY m.date ASC, m.id ASC
    ''');
    return rows.map(Movement.fromMap).toList();
  }

  /// Reemplaza la copia local de los movimientos de la API por [remote],
  /// en una sola transacción. Solo toca los que tienen relación con la
  /// API: los que existen solo en el teléfono y los pagos se conservan.
  Future<void> replaceRemoteMovements(
    List<({String remoteId, int version, Movement movement})> remote,
  ) async {
    final db = await database;
    await db.transaction((txn) async {
      await _deleteRemoteMovements(txn);
      for (final r in remote) {
        final map = r.movement.toMap()..remove('id');
        final id = await txn.insert(movementsTable, map);
        await txn.insert(movementRemoteTable, {
          'movement_id': id,
          'remote_id': r.remoteId,
          'version': r.version,
        });
      }
    });
  }

  /// Borra los movimientos de la cuenta que cierra sesión o cambia (HU-34),
  /// para que otra cuenta en el mismo teléfono no los vea: la copia de la
  /// API y los que la API rechazó con `400` al subirlos (S5-19, #105). Lo
  /// que no se subió por falta de red o por un error del servidor se queda
  /// para subirlo después. Los pagos se quedan: se borran con su tarjeta o
  /// deuda (S5-11, `clearAccountCards` y `clearAccountDebts`).
  Future<void> clearAccountMovements() async {
    final db = await database;
    await db.transaction((txn) async {
      await _deleteRemoteMovements(txn);
      await _deleteRejected(txn, _movementKind, movementsTable);
      // Pagos de la API cuya tarjeta o deuda se borró (S5-11): ya no los
      // borra su dueño, y son de esta cuenta.
      await txn.rawDelete('''
        DELETE FROM $movementsTable
        WHERE type = 'payment' AND card_id IS NULL AND debt_id IS NULL
          AND id IN (SELECT movement_id FROM $movementRemoteTable)
      ''');
      await txn.rawDelete('''
        DELETE FROM $movementRemoteTable
        WHERE movement_id NOT IN (SELECT id FROM $movementsTable)
      ''');
    });
  }

  /// Marca el movimiento local [id] como rechazado por la API (`400`).
  Future<void> markMovementRejected(int id) => _markRejected(_movementKind, id);

  /// Borra la copia de los movimientos normales de la API. Los pagos de
  /// la API también tienen relación en [movementRemoteTable], pero son de
  /// su tarjeta o deuda (S5-11) y se quedan.
  static Future<void> _deleteRemoteMovements(Transaction txn) async {
    await txn.rawDelete('''
      DELETE FROM $movementsTable
      WHERE type = 'regular'
        AND id IN (SELECT movement_id FROM $movementRemoteTable)
    ''');
    await txn.rawDelete('''
      DELETE FROM $movementRemoteTable
      WHERE movement_id NOT IN (SELECT id FROM $movementsTable)
    ''');
  }

  // ── Ingresos ─────────────────────────────────────────────────

  /// Guarda un ingreso nuevo y lo devuelve con su `id`.
  Future<Income> insertIncome(Income income) async {
    final db = await database;
    final map = income.toMap()..remove('id');
    final id = await db.insert(incomesTable, map);
    return income.copyWith(id: id);
  }

  /// Ingresos del más reciente al más antiguo. Con [month] devuelve
  /// solo los de ese mes y año.
  Future<List<Income>> getIncomes({DateTime? month}) async {
    final db = await database;
    final range = month == null ? null : _monthRange(month);
    final rows = await db.query(
      incomesTable,
      where: range == null ? null : 'date >= ? AND date < ?',
      whereArgs: range,
      orderBy: 'date DESC, id DESC',
    );
    return rows.map(Income.fromMap).toList();
  }

  /// Ingreso con ese [id], o `null` si no existe.
  Future<Income?> getIncome(int id) async {
    final db = await database;
    final rows = await db.query(
      incomesTable,
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : Income.fromMap(rows.first);
  }

  /// Reemplaza los campos del ingreso guardado. Devuelve cuántas filas
  /// cambiaron (0 si el `id` no existe).
  Future<int> updateIncome(Income income) async {
    final id = _requireId(income.id);
    final db = await database;
    return db.update(
      incomesTable,
      income.toMap()..remove('id'),
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// Borra el ingreso y su relación con la API, si tiene. Devuelve
  /// cuántos ingresos se borraron.
  Future<int> deleteIncome(int id) async {
    final db = await database;
    return db.transaction((txn) async {
      await txn.delete(
        incomeRemoteTable,
        where: 'income_id = ?',
        whereArgs: [id],
      );
      await _unmarkRejected(txn, _incomeKind, id);
      return txn.delete(incomesTable, where: 'id = ?', whereArgs: [id]);
    });
  }

  // ── Ingresos de la API (S5-08) ───────────────────────────────

  /// `id` en el servidor y versión del ingreso local [incomeId], o `null`
  /// si solo existe en el teléfono.
  Future<({String remoteId, int version})?> getIncomeRemote(
    int incomeId,
  ) async {
    final db = await database;
    final rows = await db.query(
      incomeRemoteTable,
      where: 'income_id = ?',
      whereArgs: [incomeId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return (
      remoteId: rows.first['remote_id'] as String,
      version: rows.first['version'] as int,
    );
  }

  /// Guarda o actualiza la relación de [incomeId] con el servidor.
  Future<void> setIncomeRemote(
    int incomeId, {
    required String remoteId,
    required int version,
  }) async {
    final db = await database;
    await db.insert(incomeRemoteTable, {
      'income_id': incomeId,
      'remote_id': remoteId,
      'version': version,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  /// Ingresos que solo existen en el teléfono (sin relación con la API),
  /// del más antiguo al más reciente.
  Future<List<Income>> getLocalOnlyIncomes() async {
    final db = await database;
    final rows = await db.rawQuery('''
      SELECT i.* FROM $incomesTable i
      WHERE i.id NOT IN (SELECT income_id FROM $incomeRemoteTable)
      ORDER BY i.date ASC, i.id ASC
    ''');
    return rows.map(Income.fromMap).toList();
  }

  /// Reemplaza la copia local de los ingresos de la API por [remote], en
  /// una sola transacción, para que Inicio no los cuente dos veces. Los
  /// que existen solo en el teléfono se conservan.
  Future<void> replaceRemoteIncomes(
    List<({String remoteId, int version, Income income})> remote,
  ) async {
    final db = await database;
    await db.transaction((txn) async {
      await _deleteRemoteIncomes(txn);
      for (final r in remote) {
        final id = await txn.insert(
          incomesTable,
          r.income.toMap()..remove('id'),
        );
        await txn.insert(incomeRemoteTable, {
          'income_id': id,
          'remote_id': r.remoteId,
          'version': r.version,
        });
      }
    });
  }

  /// Borra los ingresos de la cuenta que cierra sesión o cambia (HU-34):
  /// la copia de la API y los que la API rechazó con `400` al subirlos
  /// (S5-19, #105). Lo que no se subió por falta de red o por un error del
  /// servidor se queda para subirlo después.
  Future<void> clearAccountIncomes() async {
    final db = await database;
    await db.transaction((txn) async {
      await _deleteRemoteIncomes(txn);
      await _deleteRejected(txn, _incomeKind, incomesTable);
    });
  }

  /// Marca el ingreso local [id] como rechazado por la API (`400`).
  Future<void> markIncomeRejected(int id) => _markRejected(_incomeKind, id);

  // ── Registros rechazados por la API (S5-19) ──────────────────

  static const String _movementKind = 'movement';
  static const String _incomeKind = 'income';
  static const String _cardKind = 'card';
  static const String _debtKind = 'debt';

  Future<void> _markRejected(String kind, int id) async {
    final db = await database;
    await db.insert(uploadRejectedTable, {
      'kind': kind,
      'local_id': id,
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
  }

  static Future<int> _unmarkRejected(Transaction txn, String kind, int id) =>
      txn.delete(
        uploadRejectedTable,
        where: 'kind = ? AND local_id = ?',
        whereArgs: [kind, id],
      );

  /// Borra de [table] los registros marcados como rechazados de [kind] y
  /// sus marcas.
  static Future<void> _deleteRejected(
    Transaction txn,
    String kind,
    String table,
  ) async {
    await txn.rawDelete(
      'DELETE FROM $table WHERE id IN '
      '(SELECT local_id FROM $uploadRejectedTable WHERE kind = ?)',
      [kind],
    );
    await txn.delete(uploadRejectedTable, where: 'kind = ?', whereArgs: [kind]);
  }

  static Future<void> _deleteRemoteIncomes(Transaction txn) async {
    await txn.rawDelete('''
      DELETE FROM $incomesTable
      WHERE id IN (SELECT income_id FROM $incomeRemoteTable)
    ''');
    await txn.delete(incomeRemoteTable);
  }

  // ── Tarjetas ─────────────────────────────────────────────────

  /// Guarda una tarjeta nueva y la devuelve con su `id`.
  Future<CardModel> insertCard(CardModel card) async {
    final db = await database;
    final id = await db.insert(cardsTable, card.toMap()..remove('id'));
    return card.copyWith(id: id);
  }

  /// Tarjetas en el orden en que se registraron.
  Future<List<CardModel>> getCards() async {
    final db = await database;
    final rows = await db.query(cardsTable, orderBy: 'id ASC');
    return rows.map(CardModel.fromMap).toList();
  }

  /// Tarjeta con ese [id], o `null` si no existe.
  Future<CardModel?> getCard(int id) async {
    final db = await database;
    final rows = await db.query(
      cardsTable,
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : CardModel.fromMap(rows.first);
  }

  /// Reemplaza los campos de la tarjeta guardada. Devuelve cuántas filas
  /// cambiaron (0 si el `id` no existe).
  Future<int> updateCard(CardModel card) async {
    final id = _requireId(card.id);
    final db = await database;
    return db.update(
      cardsTable,
      card.toMap()..remove('id'),
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// Borra la tarjeta. Devuelve cuántas filas se borraron.
  ///
  /// Sus pagos se conservan en Movimientos como historial (ese dinero sí
  /// salió) y solo se desligan: `card_id` queda en `NULL` (S2-15).
  Future<int> deleteCard(int id) =>
      _deleteWithPayments(cardsTable, 'card_id', id);

  // ── Deudas ───────────────────────────────────────────────────

  /// Guarda una deuda nueva y la devuelve con su `id`.
  Future<DebtModel> insertDebt(DebtModel debt) async {
    final db = await database;
    final id = await db.insert(debtsTable, debt.toMap()..remove('id'));
    return debt.copyWith(id: id);
  }

  /// Deudas de la que vence antes a la que vence después.
  Future<List<DebtModel>> getDebts() async {
    final db = await database;
    final rows = await db.query(debtsTable, orderBy: 'due_date ASC, id ASC');
    return rows.map(DebtModel.fromMap).toList();
  }

  /// Deuda con ese [id], o `null` si no existe.
  Future<DebtModel?> getDebt(int id) async {
    final db = await database;
    final rows = await db.query(
      debtsTable,
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : DebtModel.fromMap(rows.first);
  }

  /// Reemplaza los campos de la deuda guardada. Devuelve cuántas filas
  /// cambiaron (0 si el `id` no existe).
  Future<int> updateDebt(DebtModel debt) async {
    final id = _requireId(debt.id);
    final db = await database;
    return db.update(
      debtsTable,
      debt.toMap()..remove('id'),
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// Borra la deuda. Devuelve cuántas filas se borraron.
  ///
  /// Sus pagos se conservan en Movimientos como historial y solo se
  /// desligan: `debt_id` queda en `NULL` (S2-15).
  Future<int> deleteDebt(int id) =>
      _deleteWithPayments(debtsTable, 'debt_id', id);

  /// Borra la fila [id] de [table] y desliga sus pagos en una sola
  /// transacción.
  Future<int> _deleteWithPayments(String table, String column, int id) async {
    final db = await database;
    return db.transaction((txn) => _deleteOwner(txn, table, column, id));
  }

  /// Desliga los pagos de la tarjeta o deuda [id], borra su relación con
  /// la API y su marca de rechazada, y la borra.
  static Future<int> _deleteOwner(
    Transaction txn,
    String table,
    String column,
    int id,
  ) async {
    final (remoteTable, kind) = table == cardsTable
        ? (cardRemoteTable, _cardKind)
        : (debtRemoteTable, _debtKind);
    await txn.update(
      movementsTable,
      {column: null},
      where: '$column = ?',
      whereArgs: [id],
    );
    await txn.delete(remoteTable, where: '$column = ?', whereArgs: [id]);
    await _unmarkRejected(txn, kind, id);
    return txn.delete(table, where: 'id = ?', whereArgs: [id]);
  }

  // ── Tarjetas y deudas de la API (S5-10) ──────────────────────

  /// `id` en el servidor y versión de la tarjeta local [cardId], o `null`
  /// si solo existe en el teléfono.
  Future<({String remoteId, int version})?> getCardRemote(int cardId) =>
      _getOwnerRemote(cardRemoteTable, 'card_id', cardId);

  /// Guarda o actualiza la relación de [cardId] con el servidor.
  Future<void> setCardRemote(
    int cardId, {
    required String remoteId,
    required int version,
  }) => _setOwnerRemote(cardRemoteTable, 'card_id', cardId, remoteId, version);

  /// Tarjetas que solo existen en el teléfono, en el orden en que se
  /// registraron.
  Future<List<CardModel>> getLocalOnlyCards() async {
    final rows = await _localOnly(cardsTable, cardRemoteTable, 'card_id');
    return rows.map(CardModel.fromMap).toList();
  }

  /// Pone en el teléfono las tarjetas de la API, en una sola transacción.
  /// La que ya tenía copia se actualiza **en el mismo `id` local**, para
  /// que sus pagos sigan ligados; la nueva se agrega; la que ya no está
  /// en la API se borra y sus pagos se desligan (S2-15). Las que solo
  /// existen en el teléfono no se tocan.
  Future<void> mergeRemoteCards(
    List<({String remoteId, int version, CardModel card})> remote,
  ) => _mergeRemote(cardsTable, cardRemoteTable, 'card_id', [
    for (final r in remote) (r.remoteId, r.version, r.card.toMap()),
  ]);

  /// Borra las tarjetas de la cuenta que cierra sesión o cambia (HU-34):
  /// la copia de la API y las que la API rechazó al subirlas. Sus pagos
  /// se desligan. Lo que no se subió por falta de red se queda.
  Future<void> clearAccountCards() =>
      _clearAccount(cardsTable, cardRemoteTable, 'card_id', _cardKind);

  /// Marca la tarjeta local [id] como rechazada por la API (`400`).
  Future<void> markCardRejected(int id) => _markRejected(_cardKind, id);

  /// `id` en el servidor y versión de la deuda local [debtId], o `null`
  /// si solo existe en el teléfono.
  Future<({String remoteId, int version})?> getDebtRemote(int debtId) =>
      _getOwnerRemote(debtRemoteTable, 'debt_id', debtId);

  /// Guarda o actualiza la relación de [debtId] con el servidor.
  Future<void> setDebtRemote(
    int debtId, {
    required String remoteId,
    required int version,
  }) => _setOwnerRemote(debtRemoteTable, 'debt_id', debtId, remoteId, version);

  /// Deudas que solo existen en el teléfono, en el orden en que se
  /// registraron.
  Future<List<DebtModel>> getLocalOnlyDebts() async {
    final rows = await _localOnly(debtsTable, debtRemoteTable, 'debt_id');
    return rows.map(DebtModel.fromMap).toList();
  }

  /// Igual que [mergeRemoteCards], con las deudas.
  Future<void> mergeRemoteDebts(
    List<({String remoteId, int version, DebtModel debt})> remote,
  ) => _mergeRemote(debtsTable, debtRemoteTable, 'debt_id', [
    for (final r in remote) (r.remoteId, r.version, r.debt.toMap()),
  ]);

  /// Igual que [clearAccountCards], con las deudas.
  Future<void> clearAccountDebts() =>
      _clearAccount(debtsTable, debtRemoteTable, 'debt_id', _debtKind);

  /// Marca la deuda local [id] como rechazada por la API (`400`).
  Future<void> markDebtRejected(int id) => _markRejected(_debtKind, id);

  Future<({String remoteId, int version})?> _getOwnerRemote(
    String table,
    String column,
    int id,
  ) async {
    final db = await database;
    final rows = await db.query(
      table,
      where: '$column = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return (
      remoteId: rows.first['remote_id'] as String,
      version: rows.first['version'] as int,
    );
  }

  Future<void> _setOwnerRemote(
    String table,
    String column,
    int id,
    String remoteId,
    int version,
  ) async {
    final db = await database;
    await db.insert(table, {
      column: id,
      'remote_id': remoteId,
      'version': version,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<List<Map<String, Object?>>> _localOnly(
    String table,
    String remoteTable,
    String column,
  ) async {
    final db = await database;
    return db.rawQuery('''
      SELECT * FROM $table
      WHERE id NOT IN (SELECT $column FROM $remoteTable)
      ORDER BY id ASC
    ''');
  }

  Future<void> _mergeRemote(
    String table,
    String remoteTable,
    String column,
    List<(String, int, Map<String, dynamic>)> remote,
  ) async {
    final db = await database;
    await db.transaction((txn) async {
      final links = {
        for (final row in await txn.query(remoteTable))
          row['remote_id'] as String: row[column] as int,
      };
      final seen = <String>{};
      for (final (remoteId, version, map) in remote) {
        seen.add(remoteId);
        final values = Map.of(map)..remove('id');
        final localId = links[remoteId];
        if (localId != null) {
          await txn.update(
            table,
            values,
            where: 'id = ?',
            whereArgs: [localId],
          );
          await txn.update(
            remoteTable,
            {'version': version},
            where: '$column = ?',
            whereArgs: [localId],
          );
        } else {
          final id = await txn.insert(table, values);
          await txn.insert(remoteTable, {
            column: id,
            'remote_id': remoteId,
            'version': version,
          });
        }
      }
      for (final entry in links.entries) {
        if (!seen.contains(entry.key)) {
          await _deleteOwner(txn, table, column, entry.value);
        }
      }
    });
  }

  Future<void> _clearAccount(
    String table,
    String remoteTable,
    String column,
    String kind,
  ) async {
    final db = await database;
    await db.transaction((txn) async {
      final ids = [
        for (final row in await txn.query(remoteTable)) row[column] as int,
        for (final row in await txn.query(
          uploadRejectedTable,
          where: 'kind = ?',
          whereArgs: [kind],
        ))
          row['local_id'] as int,
      ];
      for (final id in ids) {
        // Sus pagos son de la misma cuenta (S5-11): se van con ella.
        await _deletePaymentsOf(txn, column, id);
        await _deleteOwner(txn, table, column, id);
      }
    });
  }

  /// Borra los pagos de la tarjeta o deuda [id] y su relación con la API.
  static Future<void> _deletePaymentsOf(
    Transaction txn,
    String column,
    int id,
  ) async {
    await txn.rawDelete(
      'DELETE FROM $movementRemoteTable WHERE movement_id IN '
      "(SELECT id FROM $movementsTable WHERE type = 'payment' "
      'AND $column = ?)',
      [id],
    );
    await txn.delete(
      movementsTable,
      where: "type = 'payment' AND $column = ?",
      whereArgs: [id],
    );
  }

  // ── Pagos de la API (S5-11) ──────────────────────────────────

  /// Pagos de la tarjeta [cardId] que solo existen en el teléfono, del más
  /// antiguo al más reciente.
  Future<List<Movement>> getLocalOnlyCardPayments(int cardId) =>
      _localOnlyPayments('card_id', cardId);

  /// Pagos de la deuda [debtId] que solo existen en el teléfono, del más
  /// antiguo al más reciente.
  Future<List<Movement>> getLocalOnlyDebtPayments(int debtId) =>
      _localOnlyPayments('debt_id', debtId);

  Future<List<Movement>> _localOnlyPayments(String column, int id) async {
    final db = await database;
    final rows = await db.rawQuery(
      'SELECT * FROM $movementsTable '
      "WHERE type = 'payment' AND $column = ? "
      'AND id NOT IN (SELECT movement_id FROM $movementRemoteTable) '
      'ORDER BY date ASC, id ASC',
      [id],
    );
    return rows.map(Movement.fromMap).toList();
  }

  /// `true` si el pago [movementId] ya está en la API.
  Future<bool> isRemotePayment(int movementId) async =>
      await getMovementRemote(movementId) != null;

  /// Guarda en el teléfono un pago que la API registró para la tarjeta
  /// [cardId], con el saldo y la versión que respondió la API, en una sola
  /// transacción (§3.16). Si [localId] es de un pago que ya estaba en el
  /// teléfono, solo lo liga.
  Future<Movement> saveRemoteCardPayment(
    int cardId, {
    required ({String remoteId, int version, Movement movement}) payment,
    required ({String remoteId, int version, CardModel card}) card,
    int? localId,
  }) => _saveRemotePayment(
    cardsTable,
    cardRemoteTable,
    'card_id',
    cardId,
    payment,
    card.card.toMap(),
    card.version,
    localId,
  );

  /// Igual que [saveRemoteCardPayment], con una deuda.
  Future<Movement> saveRemoteDebtPayment(
    int debtId, {
    required ({String remoteId, int version, Movement movement}) payment,
    required ({String remoteId, int version, DebtModel debt}) debt,
    int? localId,
  }) => _saveRemotePayment(
    debtsTable,
    debtRemoteTable,
    'debt_id',
    debtId,
    payment,
    debt.debt.toMap(),
    debt.version,
    localId,
  );

  Future<Movement> _saveRemotePayment(
    String table,
    String remoteTable,
    String column,
    int ownerId,
    ({String remoteId, int version, Movement movement}) payment,
    Map<String, dynamic> owner,
    int ownerVersion,
    int? localId,
  ) async {
    final db = await database;
    return db.transaction((txn) async {
      final values = _paymentValues(payment.movement, column, ownerId);
      final int id;
      if (localId != null) {
        id = localId;
        await txn.update(
          movementsTable,
          values,
          where: 'id = ?',
          whereArgs: [id],
        );
      } else {
        id = await txn.insert(movementsTable, values);
      }
      await txn.insert(movementRemoteTable, {
        'movement_id': id,
        'remote_id': payment.remoteId,
        'version': payment.version,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      await txn.update(
        table,
        Map.of(owner)..remove('id'),
        where: 'id = ?',
        whereArgs: [ownerId],
      );
      await txn.update(
        remoteTable,
        {'version': ownerVersion},
        where: '$column = ?',
        whereArgs: [ownerId],
      );
      return Movement.fromMap({...values, 'id': id});
    });
  }

  /// Pone en el teléfono los pagos de la API de la tarjeta [cardId], en
  /// una sola transacción: el que ya tenía copia se actualiza en su mismo
  /// `id`, el nuevo se agrega y el que ya no está en la API se borra. Los
  /// pagos que solo existen en el teléfono no se tocan.
  Future<void> mergeRemoteCardPayments(
    int cardId,
    List<({String remoteId, int version, Movement movement})> remote,
  ) => _mergeRemotePayments('card_id', cardId, remote);

  /// Igual que [mergeRemoteCardPayments], con una deuda.
  Future<void> mergeRemoteDebtPayments(
    int debtId,
    List<({String remoteId, int version, Movement movement})> remote,
  ) => _mergeRemotePayments('debt_id', debtId, remote);

  Future<void> _mergeRemotePayments(
    String column,
    int ownerId,
    List<({String remoteId, int version, Movement movement})> remote,
  ) async {
    final db = await database;
    await db.transaction((txn) async {
      final rows = await txn.rawQuery(
        'SELECT r.movement_id, r.remote_id FROM $movementRemoteTable r '
        'JOIN $movementsTable m ON m.id = r.movement_id '
        "WHERE m.type = 'payment' AND m.$column = ?",
        [ownerId],
      );
      final links = {
        for (final row in rows)
          row['remote_id'] as String: row['movement_id'] as int,
      };
      final seen = <String>{};
      for (final r in remote) {
        seen.add(r.remoteId);
        final values = _paymentValues(r.movement, column, ownerId);
        final localId = links[r.remoteId];
        if (localId != null) {
          await txn.update(
            movementsTable,
            values,
            where: 'id = ?',
            whereArgs: [localId],
          );
          await txn.update(
            movementRemoteTable,
            {'version': r.version},
            where: 'movement_id = ?',
            whereArgs: [localId],
          );
        } else {
          final id = await txn.insert(movementsTable, values);
          await txn.insert(movementRemoteTable, {
            'movement_id': id,
            'remote_id': r.remoteId,
            'version': r.version,
          }, conflictAlgorithm: ConflictAlgorithm.replace);
        }
      }
      for (final entry in links.entries) {
        if (!seen.contains(entry.key)) {
          await txn.delete(
            movementRemoteTable,
            where: 'movement_id = ?',
            whereArgs: [entry.value],
          );
          await txn.delete(
            movementsTable,
            where: 'id = ?',
            whereArgs: [entry.value],
          );
        }
      }
    });
  }

  /// Pago ligado a la tarjeta o deuda local [ownerId], sin `id`.
  static Map<String, dynamic> _paymentValues(
    Movement payment,
    String column,
    int ownerId,
  ) =>
      payment
          .copyWith(
            type: MovementType.payment,
            cardId: column == 'card_id' ? ownerId : null,
            debtId: column == 'debt_id' ? ownerId : null,
          )
          .toMap()
        ..remove('id');

  // ── Pagos (S2-09) ────────────────────────────────────────────

  /// Registra un pago de [amount] a la tarjeta [cardId] (HU-16): guarda
  /// un movimiento de tipo `payment` asociado a la tarjeta y descuenta el
  /// importe de su saldo usado, todo en una sola transacción.
  ///
  /// Lanza [ArgumentError] si el importe no es positivo, si la tarjeta no
  /// existe o si el pago supera el saldo usado. En ese caso no cambia
  /// nada.
  Future<Movement> insertCardPayment({
    required int cardId,
    required double amount,
    required DateTime date,
    String? note,
  }) async {
    _requirePositive(amount);
    final db = await database;
    return db.transaction((txn) async {
      final rows = await txn.query(
        cardsTable,
        where: 'id = ?',
        whereArgs: [cardId],
        limit: 1,
      );
      if (rows.isEmpty) {
        throw ArgumentError.value(cardId, 'cardId', 'La tarjeta no existe');
      }
      final card = CardModel.fromMap(rows.first);
      // En centavos enteros: con double, 0.30 - 0.10 da 0.1999… (D-06).
      final paid = _cents(amount);
      final used = _cents(card.usedBalance);
      if (paid > used) {
        throw ArgumentError.value(
          amount,
          'amount',
          'El pago supera el saldo usado de la tarjeta',
        );
      }

      final payment = Movement(
        amount: -paid / 100,
        description: 'Pago ${card.name}',
        category: paymentCategory,
        date: date,
        note: note,
        type: MovementType.payment,
        cardId: cardId,
      );
      final id = await txn.insert(
        movementsTable,
        payment.toMap()..remove('id'),
      );
      await txn.update(
        cardsTable,
        {'used_balance': (used - paid) / 100},
        where: 'id = ?',
        whereArgs: [cardId],
      );
      return payment.copyWith(id: id);
    });
  }

  /// Registra un pago de [amount] a la deuda [debtId] (HU-20): guarda un
  /// movimiento de tipo `payment` asociado a la deuda y descuenta el
  /// importe del saldo restante, todo en una sola transacción. Si el
  /// saldo llega a cero, la deuda pasa a pagada (HU-21).
  ///
  /// Lanza [ArgumentError] si el importe no es positivo, si la deuda no
  /// existe o si el pago supera el saldo restante. En ese caso no cambia
  /// nada.
  Future<Movement> insertDebtPayment({
    required int debtId,
    required double amount,
    required DateTime date,
    String? note,
  }) async {
    _requirePositive(amount);
    final db = await database;
    return db.transaction((txn) async {
      final rows = await txn.query(
        debtsTable,
        where: 'id = ?',
        whereArgs: [debtId],
        limit: 1,
      );
      if (rows.isEmpty) {
        throw ArgumentError.value(debtId, 'debtId', 'La deuda no existe');
      }
      final debt = DebtModel.fromMap(rows.first);
      final paid = _cents(amount);
      final balance = _cents(debt.remainingBalance);
      if (paid > balance) {
        throw ArgumentError.value(
          amount,
          'amount',
          'El pago supera el saldo restante de la deuda',
        );
      }

      final payment = Movement(
        amount: -paid / 100,
        description: 'Pago ${debt.name}',
        category: paymentCategory,
        date: date,
        note: note,
        type: MovementType.payment,
        debtId: debtId,
      );
      final id = await txn.insert(
        movementsTable,
        payment.toMap()..remove('id'),
      );
      final remaining = balance - paid;
      await txn.update(
        debtsTable,
        {
          'remaining_balance': remaining / 100,
          if (remaining == 0) 'status': DebtStatus.paid.name,
        },
        where: 'id = ?',
        whereArgs: [debtId],
      );
      return payment.copyWith(id: id);
    });
  }

  /// Anula el pago [movementId] (D-10, HU-16, HU-06): borra el movimiento
  /// de tipo `payment` y devuelve su importe al saldo de su tarjeta o de
  /// su deuda, todo en una sola transacción. Si algo falla a la mitad,
  /// SQLite revierte y el pago y el saldo quedan como estaban.
  ///
  /// En una tarjeta suma el importe al saldo usado; en una deuda lo suma
  /// al saldo restante y, si vuelve a ser mayor que cero, la deuda pasa a
  /// pendiente (HU-21). Es la operación inversa de [insertCardPayment] e
  /// [insertDebtPayment].
  ///
  /// Lanza [ArgumentError] si el movimiento no existe, no es un pago o ya
  /// no está ligado a su tarjeta o deuda (por ejemplo, porque se borró).
  /// En esos casos no cambia nada.
  Future<void> cancelPayment(int movementId) async {
    final db = await database;
    await db.transaction((txn) async {
      final rows = await txn.query(
        movementsTable,
        where: 'id = ?',
        whereArgs: [movementId],
        limit: 1,
      );
      if (rows.isEmpty) {
        throw ArgumentError.value(
          movementId,
          'movementId',
          'El pago no existe',
        );
      }
      final payment = Movement.fromMap(rows.first);
      if (!payment.isPayment) {
        throw ArgumentError.value(
          movementId,
          'movementId',
          'El movimiento no es un pago',
        );
      }
      // En centavos enteros, igual que al registrar el pago (D-06).
      final amount = _cents(payment.absAmount);

      if (payment.cardId != null) {
        final cards = await txn.query(
          cardsTable,
          where: 'id = ?',
          whereArgs: [payment.cardId],
          limit: 1,
        );
        if (cards.isEmpty) {
          throw ArgumentError.value(
            movementId,
            'movementId',
            'La tarjeta del pago no existe',
          );
        }
        final card = CardModel.fromMap(cards.first);
        final used = _cents(card.usedBalance) + amount;
        await txn.update(
          cardsTable,
          {'used_balance': used / 100},
          where: 'id = ?',
          whereArgs: [payment.cardId],
        );
      } else if (payment.debtId != null) {
        final debts = await txn.query(
          debtsTable,
          where: 'id = ?',
          whereArgs: [payment.debtId],
          limit: 1,
        );
        if (debts.isEmpty) {
          throw ArgumentError.value(
            movementId,
            'movementId',
            'La deuda del pago no existe',
          );
        }
        final debt = DebtModel.fromMap(debts.first);
        final remaining = _cents(debt.remainingBalance) + amount;
        await txn.update(
          debtsTable,
          {
            'remaining_balance': remaining / 100,
            'status': remaining == 0
                ? DebtStatus.paid.name
                : DebtStatus.pending.name,
          },
          where: 'id = ?',
          whereArgs: [payment.debtId],
        );
      } else {
        throw ArgumentError.value(
          movementId,
          'movementId',
          'El pago no está ligado a una tarjeta o deuda',
        );
      }

      await txn.delete(
        movementRemoteTable,
        where: 'movement_id = ?',
        whereArgs: [movementId],
      );
      await txn.delete(
        movementsTable,
        where: 'id = ?',
        whereArgs: [movementId],
      );
    });
  }

  /// Pagos asociados a la tarjeta [cardId], del más reciente al más
  /// antiguo.
  Future<List<Movement>> getCardPayments(int cardId) =>
      _payments('card_id', cardId);

  /// Pagos asociados a la deuda [debtId], del más reciente al más
  /// antiguo.
  Future<List<Movement>> getDebtPayments(int debtId) =>
      _payments('debt_id', debtId);

  Future<List<Movement>> _payments(String column, int id) async {
    final db = await database;
    final rows = await db.query(
      movementsTable,
      where: "type = 'payment' AND $column = ?",
      whereArgs: [id],
      orderBy: 'date DESC, id DESC',
    );
    return rows.map(Movement.fromMap).toList();
  }

  // ── Ajustes ──────────────────────────────────────────────────

  /// Valor guardado en `settings` para [key], o `null` si no existe.
  Future<String?> getSetting(String key) async {
    final db = await database;
    final rows = await db.query(
      settingsTable,
      columns: ['value'],
      where: 'key = ?',
      whereArgs: [key],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first['value'] as String;
  }

  /// Guarda [value] en `settings`; reemplaza el valor anterior de [key].
  Future<void> setSetting(String key, String value) async {
    final db = await database;
    await db.insert(settingsTable, {
      'key': key,
      'value': value,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  // ── Respaldo ─────────────────────────────────────────────────

  /// Reemplaza todos los movimientos e ingresos por [movements] e
  /// [incomes] en una sola transacción (HU-27). Si algo falla, SQLite
  /// revierte y quedan los datos anteriores. Los `id` de los registros
  /// nuevos los asigna la base.
  Future<void> replaceFinancialData(
    List<Movement> movements,
    List<Income> incomes,
  ) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete(movementsTable);
      await txn.delete(incomesTable);
      for (final m in movements) {
        await txn.insert(movementsTable, m.toMap()..remove('id'));
      }
      for (final i in incomes) {
        await txn.insert(incomesTable, i.toMap()..remove('id'));
      }
    });
  }

  // ── Borrado de datos (HU-28) ─────────────────────────────────

  /// Tablas con datos financieros del usuario. Todas se borran juntas.
  static const List<String> financialTables = [
    movementsTable,
    incomesTable,
    cardsTable,
    debtsTable,
    movementRemoteTable,
    incomeRemoteTable,
    cardRemoteTable,
    debtRemoteTable,
    uploadRejectedTable,
  ];

  /// Borra todos los registros de [financialTables] en una sola
  /// transacción: si una tabla falla, no se borra ninguna. Conserva
  /// `settings` (categorías, moneda e idioma).
  Future<void> deleteFinancialData() async {
    final db = await database;
    await db.transaction((txn) async {
      for (final table in financialTables) {
        await txn.delete(table);
      }
    });
  }

  // ── Utilidades ───────────────────────────────────────────────

  /// Límites `[inicio, fin)` del mes en el mismo formato ISO que la
  /// columna `date`, para comparar texto con texto.
  static List<String> _monthRange(DateTime month) {
    final start = DateTime(month.year, month.month);
    final end = DateTime(month.year, month.month + 1);
    return [start.toIso8601String(), end.toIso8601String()];
  }

  /// Importe en centavos enteros, para sumar y comparar sin el error de
  /// redondeo de `double` (D-06).
  static int _cents(double amount) => (amount * 100).round();

  /// Rechaza importes que no llegan a un centavo.
  static void _requirePositive(double amount) {
    if (!amount.isFinite || _cents(amount) <= 0) {
      throw ArgumentError.value(amount, 'amount', 'Debe ser mayor que cero');
    }
  }

  static int _requireId(int? id) {
    if (id == null) {
      throw ArgumentError('No se puede editar un registro sin id.');
    }
    return id;
  }

  /// Cierra la conexión. La siguiente lectura de [database] la reabre.
  Future<void> close() async {
    final db = _db;
    _db = null;
    if (db != null) await (await db).close();
  }
}
