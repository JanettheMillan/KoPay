import 'dart:async';

import 'package:flutter/foundation.dart';

import '../database/database_helper.dart';
import '../models/card_model.dart';
import '../models/movement_model.dart';
import '../services/auth_api.dart';
import '../services/cards_api.dart';
import '../services/movements_api.dart';
import '../utils/validators.dart';
import 'session_provider.dart';

/// Estado de las tarjetas de crédito para las pantallas (HU-13 a HU-17).
///
/// **Sin sesión** cada alta, edición o borrado se guarda en SQLite mediante
/// [DatabaseHelper], como en el Sprint 2. El crédito disponible se calcula
/// a partir de las tarjetas guardadas.
///
/// **Con sesión de usuario** (S5-10) las tarjetas se leen y guardan en la
/// API (`/api/cards`, contrato §3.14), igual que los ingresos en
/// `IncomeProvider` (S5-08), y SQLite queda como copia para verlas sin red:
/// - Al iniciar sesión sube las tarjetas que solo existían en el teléfono
///   y después pone las de la cuenta. Cada tarjeta conserva su `id` local,
///   así que sus pagos siguen ligados.
/// - Al cerrar sesión o cambiar de cuenta borra las tarjetas de la anterior
///   (HU-34).
/// - Sin red la lista sigue mostrando la copia ([offline]) y guardar lanza
///   [NetworkException].
/// - Los pagos (S5-11, HU-16) se registran con
///   `POST /api/cards/:id/payments` (§3.16): el pago y el descuento del
///   saldo quedan en una sola transacción de la API, y el teléfono guarda
///   lo que respondió. Al sincronizar se leen los pagos de cada tarjeta,
///   así otro teléfono ve el mismo historial y el mismo saldo.
/// - Una tarjeta que solo estaba en el teléfono se sube con el saldo que
///   tenía antes de sus pagos, y después se registran esos pagos: la API
///   queda con el historial y el mismo saldo.
/// - Anular un pago de una tarjeta de la cuenta todavía no se puede: la
///   API no tiene cómo hacerlo (#211). Lanza [ValidationException] con
///   [cancelUnavailable].
///
/// Los errores de la API llegan como [ApiException] o [NetworkException]
/// para que la pantalla muestre su mensaje.
class CardProvider extends ChangeNotifier {
  CardProvider({
    DatabaseHelper? database,
    CardsApi? api,
    this.onPaymentsChanged,
  }) : _db = database ?? DatabaseHelper.instance,
       _api = api;

  final DatabaseHelper _db;
  final CardsApi? _api;

  /// Se llama cuando la sincronización cambió los pagos guardados, para
  /// que Movimientos e Inicio los vuelvan a leer (S5-11).
  final VoidCallback? onPaymentsChanged;

  /// Mensaje al anular un pago que ya está en la API (#211).
  static const String cancelUnavailable =
      'Todavía no se puede anular un pago guardado en tu cuenta.';

  List<CardModel> _cards = const [];
  bool _isLoading = false;
  bool _loaded = false;
  bool _offline = false;

  SessionProvider? _session;

  /// Cuenta cuya copia está en el teléfono, o `null` sin sesión.
  String? _accountId;
  Future<void>? _syncing;
  Future<void> _binding = Future.value();

  /// Tarjetas en el orden en que se registraron.
  List<CardModel> get cards => List.unmodifiable(_cards);

  /// `true` mientras se lee la base.
  bool get isLoading => _isLoading;

  /// `true` después de la primera carga.
  bool get isLoaded => _loaded;

  /// `true` si con sesión la última lectura de la API falló por red o
  /// porque no respondía: la lista es la copia guardada.
  bool get offline => _offline;

  /// `true` si las tarjetas se guardan en la API.
  bool get isRemote => _api != null && _accountId != null && _session != null;

  /// Conecta la sesión (lo hace `main.dart` con un `ProxyProvider`). Al
  /// iniciar sesión con una cuenta de usuario trae sus tarjetas; al
  /// cerrarla o cambiar de cuenta borra la copia de la anterior.
  void bindSession(SessionProvider? session) {
    _session = session;
    final user = session?.isSignedIn == true ? session!.user : null;
    final accountId = user != null && !user.isAccountant ? user.id : null;
    if (accountId == _accountId) return;
    final previous = _accountId;
    _accountId = accountId;
    // Fuera del build del ProxyProvider: avisar aquí lanzaría un error.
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

  /// Espera a que terminen la limpieza y la sincronización pendientes. Lo
  /// usan las pruebas para no depender de una espera fija.
  @visibleForTesting
  Future<void> whenIdle() async {
    await _binding;
    await _syncing;
  }

  /// Lee las tarjetas guardadas y avisa a la interfaz. Con sesión, además
  /// las trae de la API.
  Future<void> load() async {
    _isLoading = true;
    notifyListeners();
    try {
      _cards = await _db.getCards();
      _loaded = true;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
    if (isRemote) await sync();
  }

  /// Con sesión: sube las tarjetas que solo están en el teléfono y pone
  /// las de la cuenta. Sin red conserva la copia y prende [offline].
  Future<void> sync() =>
      _syncing ??= _sync().whenComplete(() => _syncing = null);

  Future<void> _sync() async {
    if (!isRemote) return;
    final account = _accountId;
    try {
      for (final local in await _db.getLocalOnlyCards()) {
        // Se cambió de cuenta a media subida: sincronizar la nueva.
        if (account != _accountId) return await _sync();
        // Con el saldo de antes de sus pagos; los pagos se registran abajo
        // y lo dejan igual que en el teléfono (S5-11).
        final paid = (await _db.getLocalOnlyCardPayments(
          local.id!,
        )).fold(0, (sum, p) => sum + _cents(p.absAmount));
        final before = local.copyWith(
          usedBalance: (_cents(local.usedBalance) + paid) / 100,
        );
        final RemoteCard created;
        try {
          created = await _authorized((t) => _api!.create(t, before));
        } on ApiException catch (e) {
          // 400: una tarjeta vieja que no cumple las reglas de la API se
          // queda en el teléfono y se borra al cerrar sesión (S5-19).
          if (e.status == 400) {
            await _db.markCardRejected(local.id!);
            continue;
          }
          rethrow;
        }
        await _db.setCardRemote(
          local.id!,
          remoteId: created.remoteId,
          version: created.version,
        );
      }
      await _uploadLocalPayments(account);
      final remote = await _authorized(_api!.list);
      // La sesión cambió mientras se leía: no mezclar cuentas.
      if (account != _accountId) return await _sync();
      await _db.mergeRemoteCards(remote);
      // Pagos de cada tarjeta de la cuenta (S5-11).
      for (final card in await _db.getCards()) {
        final link = await _db.getCardRemote(card.id!);
        if (link == null) continue;
        final payments = await _authorized(
          (t) => _api.payments(t, link.remoteId),
        );
        if (account != _accountId) return await _sync();
        await _db.mergeRemoteCardPayments(card.id!, payments);
      }
      onPaymentsChanged?.call();
      _offline = false;
    } on NetworkException {
      _offline = true;
    } on ApiException catch (e) {
      // 401: la sesión ya se cerró y bindSession limpia la copia.
      if (e.status != 401) _offline = true;
    }
    await _reload();
  }

  /// Registra en la API los pagos que solo están en el teléfono de las
  /// tarjetas de la cuenta, del más antiguo al más reciente. Uno que la API
  /// rechaza (`400`) se queda en el teléfono.
  Future<void> _uploadLocalPayments(String? account) async {
    for (final card in await _db.getCards()) {
      final link = await _db.getCardRemote(card.id!);
      if (link == null) continue;
      for (final p in await _db.getLocalOnlyCardPayments(card.id!)) {
        if (account != _accountId) return;
        final ({RemoteMovement payment, RemoteCard card}) saved;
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
        await _db.saveRemoteCardPayment(
          card.id!,
          payment: saved.payment,
          card: saved.card,
          localId: p.id,
        );
      }
    }
  }

  /// Guarda una tarjeta nueva y la devuelve con su `id`.
  /// Lanza [ValidationException] si la tarjeta no es válida; con sesión
  /// también [ApiException] o [NetworkException].
  Future<CardModel> add(CardModel card) async {
    _validate(card);
    if (!isRemote) {
      final saved = await _db.insertCard(card);
      await _reload();
      return saved;
    }
    final created = await _authorized((t) => _api!.create(t, card));
    final saved = await _db.insertCard(created.card);
    await _db.setCardRemote(
      saved.id!,
      remoteId: created.remoteId,
      version: created.version,
    );
    await _reload();
    return saved;
  }

  /// Guarda los cambios de una tarjeta existente.
  /// Lanza [ValidationException] si la tarjeta no es válida; con sesión
  /// también [ApiException] (`409 VERSION_CONFLICT` si cambió en otro
  /// dispositivo; entonces recarga la lista) o [NetworkException].
  Future<void> update(CardModel card) async {
    _validate(card);
    final link = await _link(card.id);
    if (link == null) {
      await _db.updateCard(card);
      await _reload();
      return;
    }
    await _pushThen(card, link, () => _db.updateCard(card));
  }

  /// Borra la tarjeta con ese [id]. Con sesión la borra en la API; si ya
  /// no existía allá, también se quita del teléfono.
  Future<void> delete(int id) async {
    final link = await _link(id);
    if (link != null) {
      try {
        await _authorized((t) => _api!.delete(t, link.remoteId));
      } on ApiException catch (e) {
        if (e.status != 404) rethrow;
      }
    }
    await _db.deleteCard(id);
    await _reload();
  }

  /// Registra un pago de [amount] a la tarjeta [cardId] (HU-16).
  ///
  /// Guarda un movimiento de tipo `payment` y descuenta el importe del
  /// saldo usado en una sola transacción, así que sube el crédito
  /// disponible. Devuelve el movimiento guardado.
  ///
  /// El pago también es un movimiento: quien lo registra debe recargar
  /// `MovementProvider` para que aparezca en Movimientos.
  ///
  /// Lanza [ValidationException] si el importe no es mayor que cero o
  /// supera el saldo usado (HU-17), y [ArgumentError] si la tarjeta no
  /// existe. En esos casos no cambia nada.
  Future<Movement> pay(
    int cardId,
    double amount, {
    DateTime? date,
    String? note,
  }) async {
    final card = byId(cardId);
    if (card == null) {
      throw ArgumentError.value(cardId, 'cardId', 'La tarjeta no existe');
    }
    final error = Validators.checkCardPayment(amount, card.usedBalance);
    if (error != null) throw ValidationException(error);

    Future<Movement> save() => _db.insertCardPayment(
      cardId: cardId,
      amount: amount,
      date: date ?? DateTime.now(),
      note: note,
    );
    final link = await _link(cardId);
    if (link == null) {
      final payment = await save();
      await _reload();
      return payment;
    }
    // Con sesión: la API registra el pago y descuenta el saldo (§3.16).
    final ({RemoteMovement payment, RemoteCard card}) saved;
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
      // La tarjeta se borró o cambió en otro dispositivo.
      if (e.status == 404 || e.status == 400) await sync();
      rethrow;
    }
    final payment = await _db.saveRemoteCardPayment(
      cardId,
      payment: saved.payment,
      card: saved.card,
    );
    await _reload();
    return payment;
  }

  /// Anula el pago [paymentId] de la tarjeta (D-10).
  ///
  /// Borra el movimiento de tipo `payment` y devuelve su importe al saldo
  /// usado en una sola transacción, así que baja el crédito disponible.
  /// Después recarga las tarjetas. El pago también es un movimiento: quien
  /// lo anula debe recargar `MovementProvider`.
  ///
  /// Lanza [ArgumentError] si el pago no existe o ya no está ligado a su
  /// tarjeta. En ese caso no cambia nada.
  Future<void> cancelPayment(int paymentId) async {
    if (isRemote) {
      final payment = await _db.getMovement(paymentId);
      final cardId = payment?.cardId;
      // La API todavía no puede anular un pago (#211): anularlo solo aquí
      // dejaría el teléfono y la cuenta con saldos distintos.
      if (await _db.isRemotePayment(paymentId) ||
          (cardId != null && await _link(cardId) != null)) {
        throw const ValidationException(cancelUnavailable);
      }
    }
    await _db.cancelPayment(paymentId);
    await _reload();
  }

  /// Pagos registrados a la tarjeta [cardId], del más reciente al más
  /// antiguo.
  Future<List<Movement>> paymentsOf(int cardId) => _db.getCardPayments(cardId);

  /// Tarjeta con ese [id], o `null` si no está en la lista.
  CardModel? byId(int id) {
    for (final card in _cards) {
      if (card.id == id) return card;
    }
    return null;
  }

  /// Suma de los límites de crédito.
  double get totalLimit => _cards.fold(0.0, (sum, c) => sum + c.creditLimit);

  /// Suma de los saldos usados.
  double get totalUsed => _cards.fold(0.0, (sum, c) => sum + c.usedBalance);

  /// Suma del crédito disponible de cada tarjeta. Una tarjeta excedida
  /// aporta cero, no resta del disponible de las demás.
  double get totalAvailable => _cards.fold(0.0, (sum, c) => sum + c.available);

  void _validate(CardModel card) {
    final error = Validators.checkCard(card);
    if (error != null) throw ValidationException(error);
  }

  /// Relación de la tarjeta [id] con la API, o `null` sin sesión o si
  /// solo existe en el teléfono.
  Future<({String remoteId, int version})?> _link(int? id) async =>
      isRemote && id != null ? _db.getCardRemote(id) : null;

  /// Guarda [card] en la API con la versión leída y, si la API la acepta,
  /// hace [local] en el teléfono y guarda la versión nueva. Con `409` o
  /// `404` recarga la lista antes de lanzar el error.
  Future<T> _pushThen<T>(
    CardModel card,
    ({String remoteId, int version}) link,
    Future<T> Function() local,
  ) async {
    final RemoteCard updated;
    try {
      updated = await _authorized(
        (t) => _api!.update(t, link.remoteId, card, version: link.version),
      );
    } on ApiException catch (e) {
      // Cambió o se borró en otro dispositivo: mostrar lo que hay ahora.
      if (e.status == 409 || e.status == 404) await sync();
      rethrow;
    }
    final result = await local();
    await _db.setCardRemote(
      card.id!,
      remoteId: updated.remoteId,
      version: updated.version,
    );
    await _reload();
    return result;
  }

  Future<T> _authorized<T>(Future<T> Function(String token) call) =>
      _session!.authorized(call);

  Future<void> _clearRemoteCopy() async {
    await _db.clearAccountCards();
    _offline = false;
    await _reload();
  }

  /// Importe en centavos enteros, como en `DatabaseHelper` (D-06).
  static int _cents(double amount) => (amount * 100).round();

  Future<void> _reload() async {
    _cards = await _db.getCards();
    _loaded = true;
    notifyListeners();
  }
}
