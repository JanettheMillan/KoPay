'use strict';

/**
 * Reglas de un pago de tarjeta o deuda en la API (S5-05, HU-16, HU-17,
 * HU-20, HU-22). Son las mismas que aplica la app en
 * `Validators.checkCardPayment`, `Validators.checkDebtPayment` y
 * `pay_sheet.dart`; la API es la que decide.
 */

const { MAX_AMOUNT, MESSAGES: MOVEMENT_MESSAGES, parseDate } = require('./movement.validator');

const MESSAGES = Object.freeze({
  amountRequired: MOVEMENT_MESSAGES.amountRequired,
  amountInvalid: MOVEMENT_MESSAGES.amountInvalid,
  amountNotPositive: 'El monto debe ser mayor que cero',
  amountTooLarge: MOVEMENT_MESSAGES.amountTooLarge,
  amountDecimals: MOVEMENT_MESSAGES.amountDecimals,
  overUsed: 'El pago no puede ser mayor que el saldo usado',
  overBalance: 'El pago no puede ser mayor que el saldo restante',
  dateInvalid: MOVEMENT_MESSAGES.dateInvalid,
  noteTooLong: MOVEMENT_MESSAGES.noteTooLong,
});

const NOTE_MAX = 140;

function checkAmount(value) {
  if (value === undefined || value === null || value === '') return MESSAGES.amountRequired;
  if (typeof value !== 'number' || !Number.isFinite(value)) return MESSAGES.amountInvalid;
  if (value <= 0) return MESSAGES.amountNotPositive;
  if (value > MAX_AMOUNT) return MESSAGES.amountTooLarge;
  // Dos decimales como máximo, comparando en centavos (D-06).
  if (Math.abs(Math.round(value * 100) - value * 100) > 1e-6) return MESSAGES.amountDecimals;
  return null;
}

/**
 * Revisa el cuerpo de un pago: `amount` mayor que cero, `date` y `note`
 * opcional. Devuelve `{ value, fields }`. El tope del saldo se revisa en
 * la base, dentro de la misma transacción que lo descuenta.
 */
function validatePayment(body) {
  const input = body !== null && typeof body === 'object' && !Array.isArray(body) ? body : {};
  const fields = {};

  const amountError = checkAmount(input.amount);
  if (amountError) fields.amount = amountError;

  const date = parseDate(input.date);
  if (!date) fields.date = MESSAGES.dateInvalid;

  let note = null;
  if (input.note !== undefined && input.note !== null) {
    note = typeof input.note === 'string' ? input.note.trim() : '';
    if ([...note].length > NOTE_MAX) fields.note = MESSAGES.noteTooLong;
    if (note === '') note = null;
  }

  return { value: { amount: input.amount, date, note }, fields };
}

module.exports = { MESSAGES, validatePayment };
