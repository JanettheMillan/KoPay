import 'dart:async';

import 'package:flutter/foundation.dart';

import '../database/database_helper.dart';
import '../models/card_model.dart';
import '../models/movement_model.dart';
import '../services/auth_api.dart';
import '../services/cards_api.dart';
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
/// - Un pago o su anulación cambia el saldo usado: primero se guarda el
///   saldo nuevo en la API (con su `version`) y después el pago en el
///   teléfono, así un pago sin red no deja los saldos desfasados. Registrar
///   el pago mismo en la API es de S5-11 (§3.16).
///
/// Los errores de la API llegan como [ApiException] o [NetworkException]
/// para que la pantalla muestre su mensaje.
class CardProvider extends ChangeNotifier {
  CardProvider({DatabaseHelper? database, CardsApi? api})
    : _db = database ?? DatabaseHelper.instance,
      _api = api;

  final DatabaseHelper _db;
  final CardsApi? _api;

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
        final RemoteCard created;
        try {
          created = await _authorized((t) => _api!.create(t, local));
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
      final remote = await _authorized(_api!.list);
      // La sesión cambió mientras se leía: no mezclar cuentas.
      if (account != _accountId) return await _sync();
      await _db.mergeRemoteCards(remote);
      _offline = false;
    } on NetworkException {
      _offline = true;
    } on ApiException catch (e) {
      // 401: la sesión ya se cerró y bindSession limpia la copia.
      if (e.status != 401) _offline = true;
    }
    await _reload();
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
    final after = card.copyWith(
      usedBalance: (_cents(card.usedBalance) - _cents(amount)) / 100,
    );
    return _pushThen(after, link, save);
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
    if (!isRemote) {
      await _db.cancelPayment(paymentId);
      await _reload();
      return;
    }
    final payment = await _db.getMovement(paymentId);
    final cardId = payment?.isPayment == true ? payment!.cardId : null;
    final card = cardId == null ? null : await _db.getCard(cardId);
    final link = card == null ? null : await _link(card.id);
    if (link == null) {
      await _db.cancelPayment(paymentId);
      await _reload();
      return;
    }
    final after = card!.copyWith(
      usedBalance:
          (_cents(card.usedBalance) + _cents(payment!.absAmount)) / 100,
    );
    await _pushThen(after, link, () => _db.cancelPayment(paymentId));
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
