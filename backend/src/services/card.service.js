'use strict';

const { ERROR_CODES, HttpError } = require('../errors');
const { ensureOwned } = require('../middleware/owner');
const { debtStatus, validateCard, validateDebt } = require('../validators/card.validator');

const CARD_CONFLICT_MESSAGE = 'La tarjeta cambió en otro dispositivo. Vuelve a cargarla.';
const DEBT_CONFLICT_MESSAGE = 'La deuda cambió en otro dispositivo. Vuelve a cargarla.';

function invalid(fields) {
  return new HttpError(400, 'Revisa los datos marcados', { fields });
}

function conflict(message) {
  return new HttpError(409, message, { code: ERROR_CODES.VERSION_CONFLICT });
}

/** Crédito disponible: límite menos usado, con mínimo cero (HU-13), igual que `CardModel.available`. */
function withAvailable(card) {
  const available = Math.max(0, Math.round((card.creditLimit - card.usedBalance) * 100) / 100);
  return { ...card, available };
}

/**
 * CRUD de un recurso financiero propio (S5-04). Sigue el patrón de S5-01
 * y S5-02: cada método recibe primero `ownerId`, que viene de la sesión
 * (S4-03), y nunca se usa un dueño que mande la app.
 *
 * - Un registro ajeno responde `404` igual que uno inexistente.
 * - Si llega `version` y ya no es la guardada, `409 VERSION_CONFLICT` sin
 *   cambiar nada (HU-36). También si dos `PUT` llegan a la vez.
 */
function createOwnedService({ find, list, create, update, remove, validate, prepare, present, conflictMessage }) {
  async function owned(ownerId, id) {
    return ensureOwned(await find(id), ownerId);
  }

  function check(body) {
    const { value, fields } = validate(body);
    if (Object.keys(fields).length > 0) throw invalid(fields);
    return prepare(value);
  }

  return {
    async list(ownerId) {
      return (await list({ userId: ownerId })).map(present);
    },

    async get(ownerId, id) {
      return present(await owned(ownerId, id));
    },

    async create(ownerId, body) {
      const { version, ...value } = check(body);
      return present(await create({ userId: ownerId, ...value }));
    },

    async update(ownerId, id, body) {
      const current = await owned(ownerId, id);
      const { version, ...value } = check(body);
      if (version !== undefined && version !== current.version) throw conflict(conflictMessage);
      const updated = await update({ id, userId: ownerId, expectedVersion: current.version, ...value });
      // Otra petición lo cambió entre la lectura y la escritura.
      if (!updated) throw conflict(conflictMessage);
      return present(updated);
    },

    /** Borra el registro. Sus pagos se conservan en movimientos, sin liga (S2-15). */
    async remove(ownerId, id) {
      await owned(ownerId, id);
      await remove({ id, userId: ownerId });
    },
  };
}

/**
 * Tarjetas de la cuenta (S5-04, HU-13, HU-14, HU-15). Cada respuesta
 * trae `available`, que se calcula y no se guarda. Los pagos que bajan el
 * saldo usado van por S5-05; editar la tarjeta sí puede cambiarlo (HU-14).
 */
function createCardService({ store }) {
  return createOwnedService({
    find: (id) => store.findCardById(id),
    list: (q) => store.listCards(q),
    create: (v) => store.createCard(v),
    update: (v) => store.updateCard(v),
    remove: (v) => store.deleteCard(v),
    validate: validateCard,
    prepare: (value) => value,
    present: withAvailable,
    conflictMessage: CARD_CONFLICT_MESSAGE,
  });
}

/**
 * Deudas de la cuenta (S5-04, HU-19, HU-21), ordenadas por vencimiento.
 * El estado lo pone la API según el saldo restante: cero es `paid`
 * (HU-21), igual que `DebtProvider`. El `status` que mande la app se ignora.
 */
function createDebtService({ store }) {
  return createOwnedService({
    find: (id) => store.findDebtById(id),
    list: (q) => store.listDebts(q),
    create: (v) => store.createDebt(v),
    update: (v) => store.updateDebt(v),
    remove: (v) => store.deleteDebt(v),
    validate: validateDebt,
    prepare: (value) => ({ ...value, status: debtStatus(value.remainingBalance) }),
    present: (debt) => debt,
    conflictMessage: DEBT_CONFLICT_MESSAGE,
  });
}

module.exports = {
  CARD_CONFLICT_MESSAGE,
  DEBT_CONFLICT_MESSAGE,
  createCardService,
  createDebtService,
  withAvailable,
};
