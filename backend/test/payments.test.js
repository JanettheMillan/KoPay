'use strict';

// S5-05 · API de pagos y próximos vencimientos (HU-16, HU-17, HU-18,
// HU-20, HU-21, HU-22, HU-23, HU-34, HU-36). Contrato §3.16 y §3.17.
// Casos nuevos PAY-01 a PAY-10 y UPC-01 a UPC-06. UPC repite con la API los
// casos de `computeUpcoming` de la app (test/upcoming_payments_test.dart).

const { randomUUID } = require('node:crypto');
const request = require('supertest');

const { createApp } = require('../src/app');
const { createMemoryStore } = require('../src/data/store');
const { hashPassword } = require('../src/services/password.service');
const { MESSAGES } = require('../src/validators/payment.validator');

const CLAVE = 'kopay2026';
const oro = { name: 'Oro', bank: 'BBVA', creditLimit: 20000, usedBalance: 4500.5, cutDay: 5, paymentDay: 25 };
const auto = { name: 'Préstamo auto', monthlyPayment: 3500, remainingBalance: 7000, dueDate: '2026-12-10' };

/** Hoy fijo: 1 de diciembre de 2026 a mediodía UTC. */
async function setup({ now = () => new Date('2026-12-01T12:00:00Z') } = {}) {
  const store = createMemoryStore({ now });
  const api = request(createApp({ store, now }));
  const tokens = {};
  for (const [clave, email] of [['ana', 'ana@mail.com'], ['beto', 'beto@mail.com']]) {
    await api.post('/api/auth/register').send({ name: clave, email, password: CLAVE }).expect(201);
  }
  await store.createUser({ name: 'Carla', email: 'carla@conta.mx', passwordHash: await hashPassword(CLAVE), role: 'accountant' });
  for (const [clave, email] of [['ana', 'ana@mail.com'], ['beto', 'beto@mail.com'], ['carla', 'carla@conta.mx']]) {
    const res = await api.post('/api/auth/login').send({ email, password: CLAVE }).expect(200);
    tokens[clave] = `Bearer ${res.body.accessToken}`;
  }
  const as = (who) => {
    const auth = (req) => req.set('Authorization', tokens[who]);
    return {
      card: (body = oro) => auth(api.post('/api/cards')).send(body),
      debt: (body = auto) => auth(api.post('/api/debts')).send(body),
      getCard: (id) => auth(api.get(`/api/cards/${id}`)),
      getDebt: (id) => auth(api.get(`/api/debts/${id}`)),
      putCard: (id, body) => auth(api.put(`/api/cards/${id}`)).send(body),
      payCard: (id, body) => auth(api.post(`/api/cards/${id}/payments`)).send(body),
      payDebt: (id, body) => auth(api.post(`/api/debts/${id}/payments`)).send(body),
      cardPayments: (id) => auth(api.get(`/api/cards/${id}/payments`)),
      debtPayments: (id) => auth(api.get(`/api/debts/${id}/payments`)),
      movements: () => auth(api.get('/api/movements')),
      putMovement: (id, body) => auth(api.put(`/api/movements/${id}`)).send(body),
      deleteMovement: (id) => auth(api.delete(`/api/movements/${id}`)),
      deleteCard: (id) => auth(api.delete(`/api/cards/${id}`)),
      upcoming: (q = '') => auth(api.get(`/api/upcoming${q}`)),
    };
  };
  return { store, as };
}

describe('Pagos de tarjetas y deudas', () => {
  test('PAY-01 · HU-16 · pagar una tarjeta baja el saldo usado, sube el disponible y el pago aparece en Movimientos', async () => {
    const { as } = await setup();
    const { card } = (await as('ana').card()).body;
    const res = await as('ana').payCard(card.id, { amount: 1500.25, date: '2026-12-01', note: ' Quincena ' });
    expect(res.status).toBe(201);
    expect(res.body.card).toMatchObject({ usedBalance: 3000.25, available: 16999.75, version: 2 });
    expect(res.body.payment).toMatchObject({
      amount: -1500.25,
      description: 'Pago Oro',
      category: 'Pago',
      type: 'payment',
      cardId: card.id,
      debtId: null,
      note: 'Quincena',
      date: '2026-12-01T00:00:00.000Z',
    });
    expect((await as('ana').getCard(card.id)).body.card.usedBalance).toBe(3000.25);
    expect((await as('ana').movements()).body.movements).toEqual([res.body.payment]);
  });

  test('PAY-02 · HU-17 · un pago cero, no numérico o mayor que el saldo usado no se guarda', async () => {
    const { as } = await setup();
    const { card } = (await as('ana').card()).body;
    const over = await as('ana').payCard(card.id, { amount: 4500.51, date: '2026-12-01' });
    expect(over.status).toBe(400);
    expect(over.body).toEqual({ error: 'Revisa los datos marcados', code: 'VALIDATION_FAILED', fields: { amount: MESSAGES.overUsed } });
    for (const [amount, message] of [
      [undefined, MESSAGES.amountRequired],
      [0, MESSAGES.amountNotPositive],
      [-5, MESSAGES.amountNotPositive],
      ['100', MESSAGES.amountInvalid],
      [10.123, MESSAGES.amountDecimals],
    ]) {
      expect((await as('ana').payCard(card.id, { amount, date: '2026-12-01' })).body.fields.amount).toBe(message);
    }
    const sinFecha = await as('ana').payCard(card.id, { amount: 10, date: '2026-02-30', note: 'x'.repeat(141) });
    expect(sinFecha.body.fields).toEqual({ date: MESSAGES.dateInvalid, note: MESSAGES.noteTooLong });

    expect((await as('ana').getCard(card.id)).body.card).toMatchObject({ usedBalance: 4500.5, version: 1 });
    expect((await as('ana').movements()).body.movements).toEqual([]);

    // Pagar exactamente lo usado sí se puede y deja la tarjeta en cero.
    const exacto = await as('ana').payCard(card.id, { amount: 4500.5, date: '2026-12-01' });
    expect(exacto.body.card).toMatchObject({ usedBalance: 0, available: 20000 });
  });

  test('PAY-03 · HU-20 · pagar una deuda baja el saldo restante y el pago aparece en Movimientos', async () => {
    const { as } = await setup();
    const { debt } = (await as('ana').debt()).body;
    const res = await as('ana').payDebt(debt.id, { amount: 3500, date: '2026-12-01' });
    expect(res.status).toBe(201);
    expect(res.body.debt).toMatchObject({ remainingBalance: 3500, status: 'pending', version: 2 });
    expect(res.body.payment).toMatchObject({
      amount: -3500,
      description: 'Pago Préstamo auto',
      category: 'Pago',
      type: 'payment',
      cardId: null,
      debtId: debt.id,
    });
    expect((await as('ana').movements()).body.movements.map((m) => m.id)).toEqual([res.body.payment.id]);
  });

  test('PAY-04 · HU-21 · HU-22 · pagar el saldo restante deja la deuda pagada; pagar de más no se guarda', async () => {
    const { as } = await setup();
    const { debt } = (await as('ana').debt()).body;
    const over = await as('ana').payDebt(debt.id, { amount: 7000.01, date: '2026-12-01' });
    expect(over.status).toBe(400);
    expect(over.body.fields).toEqual({ amount: MESSAGES.overBalance });
    expect((await as('ana').getDebt(debt.id)).body.debt).toMatchObject({ remainingBalance: 7000, version: 1 });

    // 0.1 + 0.2 en centavos es 0.30, no 0.3000…04 (D-06).
    const centavos = await as('ana').debt({ ...auto, remainingBalance: 0.3 });
    const liquidada = await as('ana').payDebt(centavos.body.debt.id, { amount: 0.1 + 0.2, date: '2026-12-01' });
    expect(liquidada.body.debt).toMatchObject({ remainingBalance: 0, status: 'paid' });

    const total = await as('ana').payDebt(debt.id, { amount: 7000, date: '2026-12-01' });
    expect(total.body.debt).toMatchObject({ remainingBalance: 0, status: 'paid', version: 2 });
    const otra = await as('ana').payDebt(debt.id, { amount: 1, date: '2026-12-01' });
    expect(otra.body.fields.amount).toBe(MESSAGES.overBalance);
  });

  test('PAY-05 · HU-34 · DB-04 · no se puede pagar ni ver los pagos de una tarjeta o deuda ajena', async () => {
    const { as } = await setup();
    const { card } = (await as('ana').card()).body;
    const { debt } = (await as('ana').debt()).body;
    await as('ana').payCard(card.id, { amount: 100, date: '2026-12-01' }).expect(201);

    for (const res of [
      await as('beto').payCard(card.id, { amount: 100, date: '2026-12-01' }),
      await as('beto').payCard(card.id, {}), // datos inválidos: igual 404, no revela nada
      await as('beto').payDebt(debt.id, { amount: 100, date: '2026-12-01' }),
      await as('beto').cardPayments(card.id),
      await as('beto').debtPayments(debt.id),
      await as('ana').payCard(randomUUID(), { amount: 1, date: '2026-12-01' }),
      await as('ana').payDebt('no-es-uuid', { amount: 1, date: '2026-12-01' }),
    ]) {
      expect(res.status).toBe(404);
      expect(res.body).toEqual({ error: 'No encontramos ese registro', code: 'NOT_FOUND' });
    }
    expect((await as('ana').getCard(card.id)).body.card.usedBalance).toBe(4400.5);
    expect((await as('ana').getDebt(debt.id)).body.debt.remainingBalance).toBe(7000);
    expect((await as('beto').movements()).body.movements).toEqual([]);
  });

  test('PAY-06 · HU-16 · HU-20 · el historial trae solo los pagos de esa tarjeta o deuda, del más reciente al más antiguo', async () => {
    const { as } = await setup();
    const { card } = (await as('ana').card()).body;
    const nu = (await as('ana').card({ ...oro, name: 'Nu' })).body.card;
    const { debt } = (await as('ana').debt()).body;
    await as('ana').payCard(card.id, { amount: 100, date: '2026-11-20' });
    await as('ana').payCard(card.id, { amount: 200, date: '2026-12-01' });
    await as('ana').payCard(nu.id, { amount: 300, date: '2026-12-01' });
    await as('ana').payDebt(debt.id, { amount: 400, date: '2026-12-01' });

    expect((await as('ana').cardPayments(card.id)).body.payments.map((p) => p.amount)).toEqual([-200, -100]);
    expect((await as('ana').cardPayments(nu.id)).body.payments.map((p) => p.amount)).toEqual([-300]);
    expect((await as('ana').debtPayments(debt.id)).body.payments.map((p) => p.amount)).toEqual([-400]);

    // Borrar la tarjeta conserva sus pagos en Movimientos, sin liga (S2-15).
    await as('ana').deleteCard(card.id).expect(204);
    const pagos = (await as('ana').movements()).body.movements.filter((m) => m.type === 'payment');
    expect(pagos).toHaveLength(4);
    expect(pagos.filter((m) => m.cardId === null && m.debtId === null).map((m) => m.amount).sort()).toEqual([-100, -200]);
  });

  test('PAY-07 · HU-36 · un pago sube la versión: una edición con la versión anterior responde 409', async () => {
    const { as } = await setup();
    const { card } = (await as('ana').card()).body;
    await as('ana').payCard(card.id, { amount: 500, date: '2026-12-01' }).expect(201);
    const viejo = await as('ana').putCard(card.id, { ...oro, version: 1 });
    expect(viejo.status).toBe(409);
    expect(viejo.body.code).toBe('VERSION_CONFLICT');
    expect((await as('ana').getCard(card.id)).body.card).toMatchObject({ usedBalance: 4000.5, version: 2 });
  });

  test('PAY-08 · HU-16 · un pago no se edita ni se borra desde Movimientos, para no desfasar el saldo', async () => {
    const { as } = await setup();
    const { card } = (await as('ana').card()).body;
    const { payment } = (await as('ana').payCard(card.id, { amount: 500, date: '2026-12-01' })).body;
    const put = await as('ana').putMovement(payment.id, { amount: -1, description: 'x', category: 'Pago', date: '2026-12-01' });
    expect(put.status).toBe(400);
    expect(put.body.fields).toHaveProperty('type');
    expect((await as('ana').deleteMovement(payment.id)).status).toBe(400);
    expect((await as('ana').getCard(card.id)).body.card.usedBalance).toBe(4000.5);
  });

  test('PAY-09 · HU-17 · dos pagos a la vez que juntos pasan del saldo: solo uno se guarda', async () => {
    const { as } = await setup();
    const { card } = (await as('ana').card({ ...oro, usedBalance: 1000 })).body;
    const results = await Promise.all([
      as('ana').payCard(card.id, { amount: 700, date: '2026-12-01' }),
      as('ana').payCard(card.id, { amount: 700, date: '2026-12-01' }),
    ]);
    expect(results.map((r) => r.status).sort()).toEqual([201, 400]);
    expect((await as('ana').getCard(card.id)).body.card.usedBalance).toBe(300);
    expect((await as('ana').cardPayments(card.id)).body.payments).toHaveLength(1);
  });

  test('PAY-10 · HU-42 · el contador recibe 403 en pagos y próximos vencimientos', async () => {
    const { as } = await setup();
    const { card } = (await as('ana').card()).body;
    expect((await as('carla').payCard(card.id, { amount: 1, date: '2026-12-01' })).status).toBe(403);
    expect((await as('carla').cardPayments(card.id)).status).toBe(403);
    expect((await as('carla').upcoming()).status).toBe(403);
  });
});

describe('/api/upcoming', () => {
  const byName = (list) => Object.fromEntries(list.map((u) => [u.name, u]));

  test('UPC-01 · HU-18 · tarjeta: vence el próximo día de pago, paga el mínimo o lo usado, y sin saldo no aparece', async () => {
    const { as } = await setup();
    await as('ana').card({ ...oro, name: 'Este mes', paymentDay: 10, usedBalance: 5000, minimumPayment: 800 });
    await as('ana').card({ ...oro, name: 'Hoy', paymentDay: 1, usedBalance: 300, minimumPayment: 800 });
    await as('ana').card({ ...oro, name: 'Sin saldo', paymentDay: 20, usedBalance: 0 });
    // Hoy es 1 de diciembre: día 1 vence hoy; día 10 vence el 10.
    const list = (await as('ana').upcoming()).body.upcoming;
    expect(list.map((u) => u.name)).toEqual(['Hoy', 'Este mes']);
    expect(byName(list)['Este mes']).toMatchObject({ kind: 'card', dueDate: '2026-12-10', daysLeft: 9, amount: 800, isPaid: false, isUrgent: false });
    // El mínimo es mayor que lo usado: corresponde pagar lo usado.
    expect(byName(list).Hoy).toMatchObject({ dueDate: '2026-12-01', daysLeft: 0, amount: 300, isUrgent: true });
  });

  test('UPC-02 · HU-18 · si el día de pago ya pasó vence el mes siguiente, y un 31 en febrero es el último día', async () => {
    const { as } = await setup({ now: () => new Date('2027-01-31T12:00:00Z') });
    await as('ana').card({ ...oro, name: 'Treinta y uno', paymentDay: 31, usedBalance: 100 });
    await as('ana').card({ ...oro, name: 'Quince', paymentDay: 15, usedBalance: 100 });
    const list = byName((await as('ana').upcoming('?today=2027-02-01')).body.upcoming);
    expect(list['Treinta y uno']).toMatchObject({ dueDate: '2027-02-28', daysLeft: 27 });
    expect(list.Quince).toMatchObject({ dueDate: '2027-02-15', daysLeft: 14 });
    // Sin ?today se usa el día UTC del servidor (31 de enero).
    expect(byName((await as('ana').upcoming()).body.upcoming)['Treinta y uno']).toMatchObject({ dueDate: '2027-01-31', daysLeft: 0 });
  });

  test('UPC-03 · HU-23 · deuda: vence en su fecha, paga la mensualidad o el saldo; pagadas y vencidas no aparecen', async () => {
    const { as } = await setup();
    await as('ana').debt({ ...auto, name: 'Auto', monthlyPayment: 3500, remainingBalance: 7000, dueDate: '2026-12-10' });
    await as('ana').debt({ ...auto, name: 'Último pago', monthlyPayment: 3500, remainingBalance: 1200, dueDate: '2026-12-20' });
    await as('ana').debt({ ...auto, name: 'Pagada', remainingBalance: 0, dueDate: '2026-12-05' });
    await as('ana').debt({ ...auto, name: 'Vencida', dueDate: '2026-11-30' });
    const list = (await as('ana').upcoming()).body.upcoming;
    expect(list.map((u) => u.name)).toEqual(['Auto', 'Último pago']);
    expect(byName(list).Auto).toMatchObject({ kind: 'debt', dueDate: '2026-12-10', daysLeft: 9, amount: 3500 });
    expect(byName(list)['Último pago']).toMatchObject({ amount: 1200 });
  });

  test('UPC-04 · HU-18 · HU-23 · los pagos del periodo vigente lo cubren; los de antes no cuentan', async () => {
    const { as } = await setup();
    const { card } = (await as('ana').card({ ...oro, paymentDay: 10, usedBalance: 5000, minimumPayment: 800 })).body;
    const { debt } = (await as('ana').debt({ ...auto, dueDate: '2026-12-10' })).body;
    // El periodo de la tarjeta va del 11 de noviembre al 10 de diciembre.
    const fuera = (await as('ana').payCard(card.id, { amount: 900, date: '2026-11-10' })).body.payment;
    const dentro = (await as('ana').payCard(card.id, { amount: 500, date: '2026-11-11' })).body.payment;
    let list = byName((await as('ana').upcoming()).body.upcoming);
    expect(list.Oro).toMatchObject({ paidAmount: 500, isPaid: false, isUrgent: false, paymentIds: [dentro.id] });
    expect(list.Oro.paymentIds).not.toContain(fuera.id);

    const otro = (await as('ana').payCard(card.id, { amount: 300, date: '2026-12-01' })).body.payment;
    await as('ana').payDebt(debt.id, { amount: 3500, date: '2026-12-01' });
    list = byName((await as('ana').upcoming()).body.upcoming);
    expect(list.Oro).toMatchObject({ paidAmount: 800, isPaid: true });
    expect(list.Oro.paymentIds.sort()).toEqual([dentro.id, otro.id].sort());
    expect(list['Préstamo auto']).toMatchObject({ paidAmount: 3500, isPaid: true, isUrgent: false });
  });

  test('UPC-05 · HU-23 · orden por días restantes; el mismo día, primero los pendientes y luego por nombre', async () => {
    const { as } = await setup();
    const pagada = (await as('ana').debt({ ...auto, name: 'A pagada', dueDate: '2026-12-05' })).body.debt;
    await as('ana').payDebt(pagada.id, { amount: 3500, date: '2026-12-01' });
    await as('ana').debt({ ...auto, name: 'Zeta', dueDate: '2026-12-05' });
    await as('ana').card({ ...oro, name: 'Beta', paymentDay: 5, usedBalance: 100 });
    await as('ana').debt({ ...auto, name: 'Antes', dueDate: '2026-12-03' });
    expect((await as('ana').upcoming()).body.upcoming.map((u) => [u.name, u.daysLeft, u.isUrgent])).toEqual([
      ['Antes', 2, true],
      ['Beta', 4, true],
      ['Zeta', 4, true],
      ['A pagada', 4, false],
    ]);
  });

  test('UPC-06 · HU-34 · cada cuenta ve solo sus compromisos y ?today mal escrito responde 400', async () => {
    const { as } = await setup();
    await as('ana').card({ ...oro, usedBalance: 100 });
    await as('ana').debt();
    expect((await as('ana').upcoming()).body.upcoming).toHaveLength(2);
    expect((await as('beto').upcoming()).body.upcoming).toEqual([]);
    for (const today of ['2026-13-01', '01-12-2026', '2026-12-01T00:00:00Z']) {
      const res = await as('ana').upcoming(`?today=${encodeURIComponent(today)}`);
      expect(res.status).toBe(400);
      expect(res.body.fields).toEqual({ today: MESSAGES.dateInvalid });
    }
  });
});
