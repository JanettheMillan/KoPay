'use strict';

/**
 * Próximos vencimientos de tarjetas y deudas (S5-05, HU-18, HU-23).
 * Es la misma regla que `computeUpcoming` en `lib/utils/upcoming_payments.dart`,
 * para que la app muestre lo mismo con datos locales o remotos:
 *
 * - **Tarjeta:** vence el próximo día de pago a partir de hoy; si el de
 *   este mes ya pasó, el del mes siguiente. Si el mes no tiene ese día
 *   (31 en febrero), vence el último día del mes. Corresponde pagar el
 *   mínimo, o el saldo usado si es menor o si no hay mínimo. Una tarjeta
 *   sin saldo usado no aparece.
 * - **Deuda:** vence en su `dueDate`. Corresponde pagar la mensualidad, o
 *   el saldo si es menor. Las pagadas y las ya vencidas no aparecen.
 * - **Periodo vigente:** del día siguiente al vencimiento anterior (un mes
 *   antes) hasta el vencimiento. Solo cuentan los pagos de esa tarjeta o deuda.
 * - **Cubierto:** hay pagos en el periodo y suman al menos el importe.
 *
 * Las fechas son días de calendario en UTC, como se guardan en la API.
 */

const URGENT_DAYS = 5;
const DAY_MS = 24 * 60 * 60 * 1000;

const cents = (value) => Math.round(value * 100);

/** Día de calendario (UTC, en ms) de una fecha ISO. */
function dayOf(iso) {
  const d = new Date(iso);
  return Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate());
}

/** Día [day] del mes [month0] (0 a 11, puede salirse), o el último si el mes es más corto. */
function dueInMonth(year, month0, day) {
  const lastDay = new Date(Date.UTC(year, month0 + 1, 0)).getUTCDate();
  return Date.UTC(year, month0, Math.min(day, lastDay));
}

const isoDay = (ms) => new Date(ms).toISOString().slice(0, 10);

function build({ kind, source, due, previousDue, today, amount, payments }) {
  let paidCents = 0;
  const paymentIds = [];
  for (const payment of payments) {
    const day = dayOf(payment.date);
    if (day <= previousDue || day > due) continue;
    paidCents += Math.abs(cents(payment.amount));
    paymentIds.push(payment.id);
  }
  const isPaid = paidCents > 0 && paidCents >= cents(amount);
  const daysLeft = Math.round((due - today) / DAY_MS);
  return {
    kind,
    sourceId: source.id,
    name: source.name,
    dueDate: isoDay(due),
    daysLeft,
    amount,
    paidAmount: paidCents / 100,
    isPaid,
    isUrgent: !isPaid && daysLeft <= URGENT_DAYS,
    paymentIds,
  };
}

/**
 * Lista de compromisos de [cards] y [debts], marcando como cubiertos los
 * que ya tienen pagos en [payments]. [today] es un día UTC en ms. Va del
 * que vence antes al que vence después; el mismo día, primero los
 * pendientes y luego por nombre.
 */
function computeUpcoming({ cards, debts, payments, today }) {
  const result = [];
  const t = new Date(today);

  for (const card of cards) {
    const used = cents(card.usedBalance);
    if (used <= 0) continue;
    const minimum = cents(card.minimumPayment);
    const amount = minimum > 0 && minimum < used ? card.minimumPayment : card.usedBalance;
    let due = dueInMonth(t.getUTCFullYear(), t.getUTCMonth(), card.paymentDay);
    if (due < today) due = dueInMonth(t.getUTCFullYear(), t.getUTCMonth() + 1, card.paymentDay);
    const d = new Date(due);
    const previousDue = dueInMonth(d.getUTCFullYear(), d.getUTCMonth() - 1, card.paymentDay);
    result.push(build({
      kind: 'card',
      source: card,
      due,
      previousDue,
      today,
      amount,
      payments: payments.filter((p) => p.cardId === card.id),
    }));
  }

  for (const debt of debts) {
    if (debt.status === 'paid') continue;
    const due = dayOf(debt.dueDate);
    if (due < today) continue;
    const d = new Date(due);
    const previousDue = dueInMonth(d.getUTCFullYear(), d.getUTCMonth() - 1, d.getUTCDate());
    const monthly = debt.monthlyPayment;
    const balance = debt.remainingBalance;
    result.push(build({
      kind: 'debt',
      source: debt,
      due,
      previousDue,
      today,
      amount: monthly > 0 && monthly < balance ? monthly : balance,
      payments: payments.filter((p) => p.debtId === debt.id),
    }));
  }

  return result.sort(
    // Nombre por código de carácter, igual que `String.compareTo` en Dart.
    (a, b) =>
      a.daysLeft - b.daysLeft ||
      Number(a.isPaid) - Number(b.isPaid) ||
      (a.name < b.name ? -1 : a.name > b.name ? 1 : 0),
  );
}

module.exports = { URGENT_DAYS, computeUpcoming, dayOf };
