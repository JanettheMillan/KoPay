import 'dart:async';

import 'package:flutter/foundation.dart';

import '../database/database_helper.dart';
import '../models/debt_model.dart';
import '../models/movement_model.dart';
import '../services/auth_api.dart';
import '../services/debts_api.dart';
import '../services/movements_api.dart';
import '../utils/validators.dart';
import 'session_provider.dart';

/// Estado de las deudas para las pantallas (HU-19 a HU-21).
///
/// Cada alta, edición, borrado o pago se guarda en SQLite mediante
/// [DatabaseHelper], después recarga la lista desde la base y avisa a
/// los widgets que escuchan.
///
/// El estado sigue al saldo: una deuda con saldo cero queda pagada y una
/// con saldo mayor que cero queda pendiente. Un pago descuenta su importe
/// del saldo y, si lo deja en cero, liquida la deuda (HU-21).
///
/// **Con sesión de usuario** (S5-10) las deudas se leen y guardan en la
/// API (`/api/debts`, contrato §3.15) con las mismas reglas que
/// `CardProvider`: SQLite queda como copia, cada deuda conserva su `id`
/// local para que sus pagos sigan ligados, al cerrar sesión se borra la
/// copia (HU-34) y sin red se ve la copia ([offline]).
///
/// Los pagos (S5-11, HU-20, HU-21) se registran con
/// `POST /api/debts/:id/payments` (§3.16), igual que en `CardProvider`: el
/// pago, el saldo y el estado quedan en una sola transacción de la API, y
/// al sincronizar se leen los pagos de cada deuda. Anular un pago de una
/// deuda de la cuenta todavía no se puede (#211).
class DebtProvider extends ChangeNotifier {
  DebtProvider({
    DatabaseHelper? database,
    DebtsApi? api,
    this.onPaymentsChanged,
  }) : _db = database ?? DatabaseHelper.instance,
       _api = api;

  final DatabaseHelper _db;
  final DebtsApi? _api;

  /// Se llama cuando la sincronización cambió los pagos guardados (S5-11).
  final VoidCallback? onPaymentsChanged;

  /// Mensaje al anular un pago que ya está en la API (#211).
  static const String cancelUnavailable =
      'Todavía no se puede anular un pago guardado en tu cuenta.';

  List<DebtModel> _debts = const [];
  bool _isLoading = false;
  bool _loaded = false;
  bool _offline = false;

  SessionProvider? _session;
  String? _accountId;
  Future<void>? _syncing;
  Future<void> _binding = Future.value();

  /// Deudas de la que vence antes a la que vence después.
  List<DebtModel> get debts => List.unmodifiable(_debts);

  /// Deudas con saldo por pagar.
  List<DebtModel> get pendingDebts =>
      List.unmodifiable(_debts.where((d) => !d.isPaid));

  /// Deudas liquidadas.
  List<DebtModel> get paidDebts =>
      List.unmodifiable(_debts.where((d) => d.isPaid));

  /// `true` mientras se lee la base.
  bool get isLoading => _isLoading;

  /// `true` después de la primera carga.
  bool get isLoaded => _loaded;

  /// `true` si con sesión la última lectura de la API falló por red o
  /// porque no respondía: la lista es la copia guardada.
  bool get offline => _offline;

  /// `true` si las deudas se guardan en la API.
  bool get isRemote => _api != null && _accountId != null && _session != null;

  /// Conecta la sesión, igual que `CardProvider.bindSession`.
  void bindSession(SessionProvider? session) {
    _session = session;
    final user = session?.isSignedIn == true ? session!.user : null;
    final accountId = user != null && !user.isAccountant ? user.id : null;
    if (accountId == _accountId) return;
    final previous = _accountId;
    _accountId = accountId;
    final done = Completer<void>();
    _binding = _binding.then((_) => done.future);
    scheduleMicrotask(() async {
      try {
        if (previous != null) await _clearRemoteCopy();
        if (accountId != null && _api != null) await sync();
      } finally {
        done.complete();
      }
    });
  }

  /// Espera a que terminen la limpieza y la sincronización pendientes.
  @visibleForTesting
  Future<void> whenIdle() async {
    await _binding;
    await _syncing;
  }

  /// Lee las deudas guardadas y avisa a la interfaz. Con sesión, además
  /// las trae de la API.
  Future<void> load() async {
    _isLoading = true;
    notifyListeners();
    try {
      _debts = await _db.getDebts();
      _loaded = true;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
    if (isRemote) await sync();
  }

  /// Con sesión: sube las deudas que solo están en el teléfono y pone las
  /// de la cuenta. Sin red conserva la copia y prende [offline].
  Future<void> sync() =>
      _syncing ??= _sync().whenComplete(() => _syncing = null);

  Future<void> _sync() async {
    if (!isRemote) return;
    final account = _accountId;
    try {
      for (final local in await _db.getLocalOnlyDebts()) {
        if (account != _accountId) return await _sync();
        // Con el saldo de antes de sus pagos; los pagos se registran abajo.
        final paid = (await _db.getLocalOnlyDebtPayments(
          local.id!,
        )).fold(0, (sum, p) => sum + _cents(p.absAmount));
        final before = local.copyWith(
          remainingBalance: (_cents(local.remainingBalance) + paid) / 100,
        );
        final RemoteDebt created;
        try {
          created = await _authorized((t) => _api!.create(t, before));
        } on ApiException catch (e) {
          if (e.status == 400) {
            await _db.markDebtRejected(local.id!);
            continue;
          }
          rethrow;
        }
        await _db.setDebtRemote(
          local.id!,
          remoteId: created.remoteId,
          version: created.version,
        );
      }
      await _uploadLocalPayments(account);
      final remote = await _authorized(_api!.list);
      if (account != _accountId) return await _sync();
      await _db.mergeRemoteDebts(remote);
      // Pagos de cada deuda de la cuenta (S5-11).
      for (final debt in await _db.getDebts()) {
        final link = await _db.getDebtRemote(debt.id!);
        if (link == null) continue;
        final payments = await _authorized(
          (t) => _api.payments(t, link.remoteId),
        );
        if (account != _accountId) return await _sync();
        await _db.mergeRemoteDebtPayments(debt.id!, payments);
      }
      onPaymentsChanged?.call();
      _offline = false;
    } on NetworkException {
      _offline = true;
    } on ApiException catch (e) {
      if (e.status != 401) _offline = true;
    }
    await _reload();
  }

  /// Guarda una deuda nueva y la devuelve con su `id` (HU-19).
  /// Lanza [ValidationException] si la deuda no es válida; con sesión
  /// también [ApiException] o [NetworkException].
  Future<DebtModel> add(DebtModel debt) async {
    _validate(debt);
    if (!isRemote) {
      final saved = await _db.insertDebt(_withStatus(debt));
      await _reload();
      return saved;
    }
    final created = await _authorized((t) => _api!.create(t, debt));
    final saved = await _db.insertDebt(_withStatus(created.debt));
    await _db.setDebtRemote(
      saved.id!,
      remoteId: created.remoteId,
      version: created.version,
    );
    await _reload();
    return saved;
  }

  /// Guarda los cambios de una deuda existente.
  /// Lanza [ValidationException] si la deuda no es válida; con sesión
  /// también [ApiException] (`409 VERSION_CONFLICT`: recarga la lista) o
  /// [NetworkException].
  Future<void> update(DebtModel debt) async {
    _validate(debt);
    final link = await _link(debt.id);
    if (link == null) {
      await _db.updateDebt(_withStatus(debt));
      await _reload();
      return;
    }
    await _pushThen(debt, link, () => _db.updateDebt(_withStatus(debt)));
  }

  /// Borra la deuda con ese [id]. Con sesión la borra en la API; si ya no
  /// existía allá, también se quita del teléfono.
  Future<void> delete(int id) async {
    final link = await _link(id);
    if (link != null) {
      try {
        await _authorized((t) => _api!.delete(t, link.remoteId));
      } on ApiException catch (e) {
        if (e.status != 404) rethrow;
      }
    }
    await _db.deleteDebt(id);
    await _reload();
  }

  /// Registra un pago de [amount] a la deuda [debtId] (HU-20).
  ///
  /// Guarda un movimiento de tipo `payment` y descuenta el importe del
  /// saldo restante en una sola transacción. Si el saldo llega a cero, la
  /// deuda pasa a pagada (HU-21). Devuelve el movimiento guardado.
  ///
  /// El pago también es un movimiento: quien lo registra debe recargar
  /// `MovementProvider` para que aparezca en Movimientos.
  ///
  /// Lanza [ValidationException] si el importe no es mayor que cero o
  /// supera el saldo restante, y [ArgumentError] si la deuda no existe.
  /// En esos casos no cambia nada.
  Future<Movement> pay(
    int debtId,
    double amount, {
    DateTime? date,
    String? note,
  }) async {
    final debt = byId(debtId) ?? await _db.getDebt(debtId);
    if (debt == null) {
      throw ArgumentError.value(debtId, 'debtId', 'La deuda no existe');
    }
    final error = Validators.checkDebtPayment(amount, debt.remainingBalance);
    if (error != null) throw ValidationException(error);

    Future<Movement> save() => _db.insertDebtPayment(
      debtId: debtId,
      amount: amount,
      date: date ?? DateTime.now(),
      note: note,
    );
    final link = await _link(debtId);
    if (link == null) {
      final payment = await save();
      await _reload();
      return payment;
    }
    // Con sesión: la API registra el pago, descuenta el saldo y, si llega a
    // cero, deja la deuda pagada (§3.16).
    final ({RemoteMovement payment, RemoteDebt debt}) saved;
    try {
      saved = await _authorized(
        (t) => _api!.pay(
          t,
          link.remoteId,
          amount: amount,
          date: date ?? DateTime.now(),
          note: note,
        ),
      );
    } on ApiException catch (e) {
      if (e.status == 404 || e.status == 400) await sync();
      rethrow;
    }
    final payment = await _db.saveRemoteDebtPayment(
      debtId,
      payment: saved.payment,
      debt: (
        remoteId: saved.debt.remoteId,
        version: saved.debt.version,
        debt: _withStatus(saved.debt.debt),
      ),
    );
    await _reload();
    return payment;
  }

  /// Registra en la API los pagos que solo están en el teléfono de las
  /// deudas de la cuenta, del más antiguo al más reciente. Uno que la API
  /// rechaza (`400`) se queda en el teléfono.
  Future<void> _uploadLocalPayments(String? account) async {
    for (final debt in await _db.getDebts()) {
      final link = await _db.getDebtRemote(debt.id!);
      if (link == null) continue;
      for (final p in await _db.getLocalOnlyDebtPayments(debt.id!)) {
        if (account != _accountId) return;
        final ({RemoteMovement payment, RemoteDebt debt}) saved;
        try {
          saved = await _authorized(
            (t) => _api!.pay(
              t,
              link.remoteId,
              amount: p.absAmount,
              date: p.date,
              note: p.note,
            ),
          );
        } on ApiException catch (e) {
          if (e.status == 400) continue;
          rethrow;
        }
        await _db.saveRemoteDebtPayment(
          debt.id!,
          payment: saved.payment,
          debt: saved.debt,
          localId: p.id,
        );
      }
    }
  }

  /// Anula el pago [paymentId] de la deuda (D-10).
  ///
  /// Borra el movimiento de tipo `payment` y devuelve su importe al saldo
  /// restante en una sola transacción. Si el saldo vuelve a ser mayor que
  /// cero, la deuda pasa a pendiente (HU-21). Después recarga las deudas.
  /// El pago también es un movimiento: quien lo anula debe recargar
  /// `MovementProvider`.
  ///
  /// Lanza [ArgumentError] si el pago no existe o ya no está ligado a su
  /// deuda. En ese caso no cambia nada.
  Future<void> cancelPayment(int paymentId) async {
    if (isRemote) {
      final payment = await _db.getMovement(paymentId);
      final debtId = payment?.debtId;
      // La API todavía no puede anular un pago (#211).
      if (await _db.isRemotePayment(paymentId) ||
          (debtId != null && await _link(debtId) != null)) {
        throw const ValidationException(cancelUnavailable);
      }
    }
    await _db.cancelPayment(paymentId);
    await _reload();
  }

  /// Pagos registrados a la deuda [debtId], del más reciente al más
  /// antiguo.
  Future<List<Movement>> paymentsOf(int debtId) => _db.getDebtPayments(debtId);

  /// Deuda con ese [id], o `null` si no está en la lista.
  DebtModel? byId(int id) {
    for (final debt in _debts) {
      if (debt.id == id) return debt;
    }
    return null;
  }

  /// Suma de los saldos que faltan por pagar.
  double get totalRemaining =>
      _debts.fold(0.0, (sum, d) => sum + d.remainingBalance);

  /// Suma de las mensualidades de las deudas pendientes.
  double get totalMonthlyPayment => _debts
      .where((d) => !d.isPaid)
      .fold(0.0, (sum, d) => sum + d.monthlyPayment);

  void _validate(DebtModel debt) {
    final error = Validators.checkDebt(debt);
    if (error != null) throw ValidationException(error);
  }

  /// Ajusta el estado al saldo: cero es pagada, más de cero es pendiente.
  static DebtModel _withStatus(DebtModel debt) => debt.copyWith(
    status: (debt.remainingBalance * 100).round() == 0
        ? DebtStatus.paid
        : DebtStatus.pending,
  );

  /// Relación de la deuda [id] con la API, o `null` sin sesión o si solo
  /// existe en el teléfono.
  Future<({String remoteId, int version})?> _link(int? id) async =>
      isRemote && id != null ? _db.getDebtRemote(id) : null;

  /// Guarda [debt] en la API con la versión leída y, si la acepta, hace
  /// [local] en el teléfono y guarda la versión nueva. Con `409` o `404`
  /// recarga la lista antes de lanzar el error.
  Future<T> _pushThen<T>(
    DebtModel debt,
    ({String remoteId, int version}) link,
    Future<T> Function() local,
  ) async {
    final RemoteDebt updated;
    try {
      updated = await _authorized(
        (t) => _api!.update(t, link.remoteId, debt, version: link.version),
      );
    } on ApiException catch (e) {
      if (e.status == 409 || e.status == 404) await sync();
      rethrow;
    }
    final result = await local();
    await _db.setDebtRemote(
      debt.id!,
      remoteId: updated.remoteId,
      version: updated.version,
    );
    await _reload();
    return result;
  }

  Future<T> _authorized<T>(Future<T> Function(String token) call) =>
      _session!.authorized(call);

  Future<void> _clearRemoteCopy() async {
    await _db.clearAccountDebts();
    _offline = false;
    await _reload();
  }

  static int _cents(double amount) => (amount * 100).round();

  Future<void> _reload() async {
    _debts = await _db.getDebts();
    _loaded = true;
    notifyListeners();
  }
}
