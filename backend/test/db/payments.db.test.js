'use strict';

// S5-05 · Pagos y próximos vencimientos contra PostgreSQL (HU-16, HU-17,
// HU-20, HU-21, HU-23, HU-34). E2E-09 recorre la API con la base real:
// el pago y el saldo cambian en una sola transacción, dos pagos a la vez
// no pasan del saldo (FOR UPDATE) y otra cuenta no toca nada (DB-04).
//
//   DATABASE_URL=postgres://USUARIO:CLAVE@localhost:5432/kopay_test npm run test:db

const { Client } = require('pg');
const request = require('supertest');

const { createApp } = require('../../src/app');
const { loadConfig } = require('../../src/config');
const { runMigrations } = require('../../src/data/migrate');
const { createPgStore } = require('../../src/data/pg-store');

const config = loadConfig({ ...process.env, NODE_ENV: 'test' });
let client;
let store;

beforeAll(async () => {
  client = new Client({ connectionString: config.databaseUrl });
  await client.connect();
  const { rows } = await client.query('SELECT current_database() AS db');
  if (!/test/.test(rows[0].db)) throw new Error(`"${rows[0].db}" no parece de pruebas.`);
  await client.query('DROP SCHEMA public CASCADE');
  await client.query('CREATE SCHEMA public');
  await runMigrations(client);
  store = createPgStore({ databaseUrl: config.databaseUrl });
});

afterAll(async () => {
  await store?.close();
  await client?.end();
});

test('E2E-09 · HU-16 · HU-17 · HU-20 · HU-21 · HU-23 · HU-34 · pagos y próximos vencimientos con PostgreSQL', async () => {
  // Reloj real: la base pone created_at de las sesiones con su propio now().
  const api = request(createApp({ config, store }));
  const tokens = {};
  for (const [who, email] of [['ana', 'ana@pay.com'], ['beto', 'beto@pay.com']]) {
    await api.post('/api/auth/register').send({ name: who, email, password: 'kopay2026' }).expect(201);
    tokens[who] = `Bearer ${(await api.post('/api/auth/login').send({ email, password: 'kopay2026' })).body.accessToken}`;
  }
  const as = (who) => {
    const auth = (req) => req.set('Authorization', tokens[who]);
    return {
      post: (path, body) => auth(api.post(`/api${path}`)).send(body),
      get: (path) => auth(api.get(`/api${path}`)),
    };
  };

  // Tarjeta: el pago baja el saldo y queda como movimiento ligado.
  const card = (await as('ana').post('/cards', {
    name: 'Oro', bank: 'BBVA', creditLimit: 20000, usedBalance: 1000.5, cutDay: 1, paymentDay: 10, minimumPayment: 600,
  })).body.card;
  const paid = await as('ana').post(`/cards/${card.id}/payments`, { amount: 400.25, date: '2026-12-01' });
  expect(paid.status).toBe(201);
  expect(paid.body.card).toMatchObject({ usedBalance: 600.25, available: 19399.75, version: 2 });
  expect(paid.body.payment).toMatchObject({ amount: -400.25, type: 'payment', cardId: card.id, category: 'Pago' });
  const row = await client.query('SELECT amount, type, card_id, description FROM movements WHERE id = $1', [paid.body.payment.id]);
  expect(row.rows[0]).toEqual({ amount: '-400.25', type: 'payment', card_id: card.id, description: 'Pago Oro' });

  // Pagar de más no cambia nada.
  const over = await as('ana').post(`/cards/${card.id}/payments`, { amount: 600.26, date: '2026-12-01' });
  expect(over.status).toBe(400);
  expect((await client.query('SELECT used_balance FROM cards WHERE id = $1', [card.id])).rows[0].used_balance).toBe('600.25');

  // Dos pagos a la vez que juntos pasan del saldo: solo uno entra.
  const both = await Promise.all([
    as('ana').post(`/cards/${card.id}/payments`, { amount: 400, date: '2026-12-01' }),
    as('ana').post(`/cards/${card.id}/payments`, { amount: 400, date: '2026-12-01' }),
  ]);
  expect(both.map((r) => r.status).sort()).toEqual([201, 400]);
  expect((await client.query('SELECT used_balance FROM cards WHERE id = $1', [card.id])).rows[0].used_balance).toBe('200.25');
  expect((await as('ana').get(`/cards/${card.id}/payments`)).body.payments).toHaveLength(2);

  // Deuda: pagar todo la deja pagada en la base.
  const debt = (await as('ana').post('/debts', {
    name: 'Auto', monthlyPayment: 3500, remainingBalance: 3500, dueDate: '2026-12-10',
  })).body.debt;
  const liquidada = await as('ana').post(`/debts/${debt.id}/payments`, { amount: 3500, date: '2026-12-01' });
  expect(liquidada.body.debt).toMatchObject({ remainingBalance: 0, status: 'paid', version: 2 });
  expect((await client.query('SELECT status FROM debts WHERE id = $1', [debt.id])).rows[0].status).toBe('paid');

  // Próximos vencimientos: la tarjeta cubierta con 800 de pagos en el periodo; la deuda pagada no aparece.
  const upcoming = (await as('ana').get('/upcoming?today=2026-12-01')).body.upcoming;
  expect(upcoming).toEqual([
    expect.objectContaining({ kind: 'card', name: 'Oro', dueDate: '2026-12-10', daysLeft: 9, amount: 200.25, paidAmount: 800.25, isPaid: true }),
  ]);

  // DB-04: la otra cuenta no paga ni ve nada; un id mal formado es 404.
  expect((await as('beto').post(`/cards/${card.id}/payments`, { amount: 1, date: '2026-12-01' })).status).toBe(404);
  expect((await as('beto').get(`/debts/${debt.id}/payments`)).status).toBe(404);
  expect((await as('beto').post('/cards/no-es-uuid/payments', { amount: 1, date: '2026-12-01' })).status).toBe(404);
  expect((await as('beto').get('/upcoming?today=2026-12-01')).body.upcoming).toEqual([]);
});
