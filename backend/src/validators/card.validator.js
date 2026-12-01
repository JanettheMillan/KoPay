'use strict';

/**
 * Reglas de tarjetas y deudas en la API (S5-04, HU-13, HU-14, HU-19).
 * Son las mismas que aplica la app en `lib/utils/validators.dart`
 * (`checkCard`, `checkDebt`), `add_card_sheet.dart` y `add_debt_sheet.dart`;
 * la API es la que decide. La fecha se lee igual que en los movimientos
 * (S5-01).
 */

const { MAX_AMOUNT, MESSAGES: MOVEMENT_MESSAGES, parseDate } = require('./movement.validator');

const MESSAGES = Object.freeze({
  amountRequired: MOVEMENT_MESSAGES.amountRequired,
  amountInvalid: MOVEMENT_MESSAGES.amountInvalid,
  amountNotPositive: 'El monto debe ser mayor que cero',
  amountNegative: 'El monto no puede ser negativo',
  amountTooLarge: MOVEMENT_MESSAGES.amountTooLarge,
  amountDecimals: MOVEMENT_MESSAGES.amountDecimals,
  cardNameRequired: 'Escribe el nombre de la tarjeta',
  bankRequired: 'Escribe el banco',
  debtNameRequired: 'Escribe el nombre de la deuda',
  nameTooLong: 'El nombre puede tener hasta 40 caracteres',
  bankTooLong: 'El banco puede tener hasta 40 caracteres',
  dayInvalid: 'Elige un día entre 1 y 31',
  dateInvalid: MOVEMENT_MESSAGES.dateInvalid,
  versionInvalid: MOVEMENT_MESSAGES.versionInvalid,
});

/** Mismo largo que el `maxLength` de los formularios de la app. */
const TEXT_MAX = 40;

const length = (text) => [...text].length;
const isMissing = (value) => value === undefined || value === null || value === '';

function asObject(body) {
  return body !== null && typeof body === 'object' && !Array.isArray(body) ? body : {};
}

/**
 * Error de un importe, o `null`. [positive] exige mayor que cero (límite
 * de crédito); si no, acepta cero. [optional] deja pasar un valor vacío,
 * que se guarda como 0, igual que la app con un campo vacío.
 */
function checkMoney(value, { positive = false, optional = false } = {}) {
  if (isMissing(value)) return optional ? null : MESSAGES.amountRequired;
  if (typeof value !== 'number' || !Number.isFinite(value)) return MESSAGES.amountInvalid;
  if (positive && value <= 0) return MESSAGES.amountNotPositive;
  if (value < 0) return MESSAGES.amountNegative;
  if (value > MAX_AMOUNT) return MESSAGES.amountTooLarge;
  // Dos decimales como máximo, comparando en centavos (D-06).
  if (Math.abs(Math.round(value * 100) - value * 100) > 1e-6) return MESSAGES.amountDecimals;
  return null;
}

/** Texto obligatorio de hasta 40 caracteres, sin espacios a los lados. */
function checkText(value, requiredMessage, tooLongMessage) {
  const text = typeof value === 'string' ? value.trim() : '';
  if (text === '') return { text, error: requiredMessage };
  if (length(text) > TEXT_MAX) return { text, error: tooLongMessage };
  return { text, error: null };
}

const validDay = (value) => Number.isInteger(value) && value >= 1 && value <= 31;

function checkVersion(input, fields) {
  if (input.version === undefined) return undefined;
  if (!Number.isInteger(input.version) || input.version < 1) {
    fields.version = MESSAGES.versionInvalid;
    return undefined;
  }
  return input.version;
}

/**
 * Revisa todos los campos de una tarjeta a la vez. Devuelve
 * `{ value, fields }`. Los campos que no son de la tarjeta (`id`,
 * `userId`, `available`…) no se copian: el dueño sale de la sesión
 * (S4-03) y el disponible se calcula.
 */
function validateCard(body) {
  const input = asObject(body);
  const fields = {};

  const name = checkText(input.name, MESSAGES.cardNameRequired, MESSAGES.nameTooLong);
  if (name.error) fields.name = name.error;
  const bank = checkText(input.bank, MESSAGES.bankRequired, MESSAGES.bankTooLong);
  if (bank.error) fields.bank = bank.error;

  const limitError = checkMoney(input.creditLimit, { positive: true });
  if (limitError) fields.creditLimit = limitError;
  const usedError = checkMoney(input.usedBalance, { optional: true });
  if (usedError) fields.usedBalance = usedError;
  const minimumError = checkMoney(input.minimumPayment, { optional: true });
  if (minimumError) fields.minimumPayment = minimumError;

  if (!validDay(input.cutDay)) fields.cutDay = MESSAGES.dayInvalid;
  if (!validDay(input.paymentDay)) fields.paymentDay = MESSAGES.dayInvalid;

  const version = checkVersion(input, fields);

  return {
    value: {
      name: name.text,
      bank: bank.text,
      creditLimit: input.creditLimit,
      usedBalance: isMissing(input.usedBalance) ? 0 : input.usedBalance,
      minimumPayment: isMissing(input.minimumPayment) ? 0 : input.minimumPayment,
      cutDay: input.cutDay,
      paymentDay: input.paymentDay,
      version,
    },
    fields,
  };
}

/**
 * Revisa todos los campos de una deuda a la vez. Devuelve
 * `{ value, fields }`. El `status` que mande la app se ignora: la API lo
 * calcula a partir del saldo restante (HU-21).
 */
function validateDebt(body) {
  const input = asObject(body);
  const fields = {};

  const name = checkText(input.name, MESSAGES.debtNameRequired, MESSAGES.nameTooLong);
  if (name.error) fields.name = name.error;

  const monthlyError = checkMoney(input.monthlyPayment);
  if (monthlyError) fields.monthlyPayment = monthlyError;
  const remainingError = checkMoney(input.remainingBalance);
  if (remainingError) fields.remainingBalance = remainingError;

  const dueDate = parseDate(input.dueDate);
  if (!dueDate) fields.dueDate = MESSAGES.dateInvalid;

  const version = checkVersion(input, fields);

  return {
    value: {
      name: name.text,
      monthlyPayment: input.monthlyPayment,
      remainingBalance: input.remainingBalance,
      dueDate,
      version,
    },
    fields,
  };
}

/** Estado de una deuda según su saldo, igual que `DebtProvider`: cero es pagada. */
function debtStatus(remainingBalance) {
  return Math.round(remainingBalance * 100) === 0 ? 'paid' : 'pending';
}

module.exports = { MESSAGES, TEXT_MAX, debtStatus, validateCard, validateDebt };
