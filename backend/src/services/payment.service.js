'use strict';

const { HttpError } = require('../errors');
const { ensureOwned } = require('../middleware/owner');
const { MESSAGES, validatePayment } = require('../validators/payment.validator');
const { parseDate } = require('../validators/movement.validator');
const { withAvailable } = require('./card.service');
const { computeUpcoming, dayOf } = require('./upcoming');

function invalid(fields) {
  return new HttpError(400, 'Revisa los datos marcados', { fields });
}

/**
 * Pagos de tarjetas y deudas, y próximos vencimientos (S5-05, HU-16,
 * HU-17, HU-18, HU-20, HU-21, HU-22, HU-23). Cada método recibe primero
 * `ownerId`, que viene de la sesión (S4-03).
 *
 * Un pago es un movimiento `type: payment` ligado a su tarjeta o deuda
 * (S2-15). Se registra y se descuenta del saldo en una sola transacción,
 * así el saldo y los pagos siempre coinciden. Anular un pago queda para
 * #211.
 */
function createPaymentService({ store, now = () => new Date() }) {
  const KINDS = {
    card: {
      find: (id) => store.findCardById(id),
      filter: (id) => ({ cardId: id }),
      present: withAvailable,
      overMessage: MESSAGES.overUsed,
    },
    debt: {
      find: (id) => store.findDebtById(id),
      filter: (id) => ({ debtId: id }),
      present: (debt) => debt,
      overMessage: MESSAGES.overBalance,
    },
  };

  async function pay(kind, ownerId, sourceId, body) {
    const { value, fields } = validatePayment(body);
    // Primero el dueño: a una tarjeta ajena no se le revisan los datos.
    ensureOwned(await KINDS[kind].find(sourceId), ownerId);
    if (Object.keys(fields).length > 0) throw invalid(fields);
    const result = await store.createPayment({ userId: ownerId, kind, sourceId, ...value });
    if (result.status === 'not_found') ensureOwned(null, ownerId);
    if (result.status === 'over_balance') throw invalid({ amount: KINDS[kind].overMessage });
    return { payment: result.payment, [kind]: KINDS[kind].present(result.source) };
  }

  async function history(kind, ownerId, sourceId) {
    ensureOwned(await KINDS[kind].find(sourceId), ownerId);
    return store.listPayments({ userId: ownerId, ...KINDS[kind].filter(sourceId) });
  }

  return {
    /** `{ payment, card }`: el pago y la tarjeta con el saldo usado ya descontado (HU-16). */
    payCard: (ownerId, cardId, body) => pay('card', ownerId, cardId, body),
    /** `{ payment, debt }`: el pago y la deuda con el saldo descontado; en cero queda pagada (HU-20, HU-21). */
    payDebt: (ownerId, debtId, body) => pay('debt', ownerId, debtId, body),
    /** Pagos de una tarjeta propia, del más reciente al más antiguo. */
    cardPayments: (ownerId, cardId) => history('card', ownerId, cardId),
    /** Pagos de una deuda propia, del más reciente al más antiguo. */
    debtPayments: (ownerId, debtId) => history('debt', ownerId, debtId),

    /**
     * Próximos vencimientos de la cuenta (HU-18, HU-23). `?today=AAAA-MM-DD`
     * fija el día de hoy del teléfono; sin él, se usa el día UTC del servidor.
     */
    async upcoming(ownerId, query = {}) {
      let today;
      if (query.today !== undefined) {
        const parsed = typeof query.today === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(query.today)
          ? parseDate(query.today)
          : null;
        if (!parsed) throw invalid({ today: MESSAGES.dateInvalid });
        today = parsed.getTime();
      } else {
        today = dayOf(now().toISOString());
      }
      const [cards, debts, payments] = await Promise.all([
        store.listCards({ userId: ownerId }),
        store.listDebts({ userId: ownerId }),
        store.listPayments({ userId: ownerId }),
      ]);
      return computeUpcoming({ cards, debts, payments, today });
    },
  };
}

module.exports = { createPaymentService };
