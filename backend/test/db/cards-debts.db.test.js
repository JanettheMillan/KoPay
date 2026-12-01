'use strict';

// S5-04 · Tarjetas y deudas contra PostgreSQL (HU-13 a HU-15, HU-19,
// HU-21, HU-34). DB-11 revisa las restricciones de las tablas y que
// borrar una tarjeta o deuda conserve sus pagos sin liga (S2-15). E2E-08
// recorre la API con la base real, incluido DB-04 (aislamiento).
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

async function errorCode(sql, params) {
  try {
    await client.query(sql, params);
    return null;
  } catch (err) {
    return err.code;
  }
}

test('DB-11 · HU-13 · HU-19 · HU-21 · cards y debts rechazan datos inválidos y borrar conserva los pagos sin liga', async () => {
  const { rows } = await client.query(
    `INSERT INTO users (name, email, password_hash) VALUES ('Ana', 'ana@cd.com', $1) RETURNING id`,
    ['$2b$12$abcdefghijklmnopqrstuuJr0mK8m3pU3nH6bZyX9q2a1b3c4d5e6'],
  );
  const user = rows[0].id;
  const card = (c) =>
    errorCode(
      `INSERT INTO cards (user_id, name, bank, credit_limit, used_balance, cut_day, payment_day, minimum_payment)
       VALUES ($1, $2, $3, $4, $5, $6, $7, $8)`,
      [user, c.name ?? 'Oro', c.bank ?? 'BBVA', c.limit ?? 1000, c.used ?? 0, c.cut ?? 5, c.pay ?? 25, c.min ?? 0],
    );
  expect(await card({})).toBeNull();
  expect(await card({ limit: 0 })).toBe('23514');
  expect(await card({ limit: 1000000000 })).toBe('23514');
  expect(await card({ used: -1 })).toBe('23514');
  expect(await card({ used: 2000 })).toBeNull(); // sobregirada: el disponible queda en 0
  expect(await card({ min: -1 })).toBe('23514');
  expect(await card({ cut: 0 })).toBe('23514');
  expect(await card({ pay: 32 })).toBe('23514');
  expect(await card({ name: ' Oro' })).toBe('23514');
  expect(await card({ bank: 'x'.repeat(41) })).toBe('23514');

  const debt = (d) =>
    errorCode(
      `INSERT INTO debts (user_id, name, monthly_payment, remaining_balance, due_date, status)
       VALUES ($1, $2, $3, $4, now(), $5)`,
      [user, d.name ?? 'Auto', d.monthly ?? 100, d.remaining ?? 500, d.status ?? 'pending'],
    );
  expect(await debt({})).toBeNull();
  expect(await debt({ remaining: 0, status: 'paid' })).toBeNull();
  expect(await debt({ remaining: 0, status: 'pending' })).toBe('23514');
  expect(await debt({ remaining: 500, status: 'paid' })).toBe('23514');
  expect(await debt({ status: 'late' })).toBe('23514');
  expect(await debt({ monthly: -1 })).toBe('23514');
  expect(await debt({ name: '' })).toBe('23514');

  // Un pago a tarjeta y otro a deuda: al borrarlas, los pagos siguen sin liga.
  const c = (await client.query(`SELECT id FROM cards WHERE user_id = $1 LIMIT 1`, [user])).rows[0].id;
  const d = (await client.query(`SELECT id FROM debts WHERE user_id = $1 LIMIT 1`, [user])).rows[0].id;
  const pay = (col, id) =>
    client.query(
      `INSERT INTO movements (user_id, amount, description, category, date, type, ${col})
       VALUES ($1, -100, 'Pago', 'Pagos', now(), 'payment', $2) RETURNING id`,
      [user, id],
    );
  const cardPayment = (await pay('card_id', c)).rows[0].id;
  const debtPayment = (await pay('debt_id', d)).rows[0].id;
  expect(await errorCode(
    `INSERT INTO movements (user_id, amount, description, category, date, type, card_id)
     VALUES ($1, -1, 'Pago', 'Pagos', now(), 'payment', gen_random_uuid())`,
    [user],
  )).toBe('23503'); // la tarjeta debe existir

  await client.query('DELETE FROM cards WHERE id = $1', [c]);
  await client.query('DELETE FROM debts WHERE id = $1', [d]);
  const left = await client.query(
    'SELECT id, card_id, debt_id FROM movements WHERE id = ANY($1) ORDER BY card_id IS NULL',
    [[cardPayment, debtPayment]],
  );
  expect(left.rows).toHaveLength(2);
  expect(left.rows.every((r) => r.card_id === null && r.debt_id === null)).toBe(true);

  // Borrar la cuenta borra sus tarjetas y deudas.
  await client.query('DELETE FROM users WHERE id = $1', [user]);
  const count = await client.query(
    `SELECT (SELECT count(*) FROM cards WHERE user_id = $1)::int + (SELECT count(*) FROM debts WHERE user_id = $1)::int AS n`,
    [user],
  );
  expect(count.rows[0].n).toBe(0);
});

test('E2E-08 · HU-13 · HU-14 · HU-15 · HU-19 · HU-21 · HU-34 · CRUD de tarjetas y deudas con PostgreSQL', async () => {
  const api = request(createApp({ config, store }));
  const tokens = {};
  for (const [who, email] of [['ana', 'ana@crd.com'], ['beto', 'beto@crd.com']]) {
    await api.post('/api/auth/register').send({ name: who, email, password: 'kopay2026' }).expect(201);
    tokens[who] = `Bearer ${(await api.post('/api/auth/login').send({ email, password: 'kopay2026' })).body.accessToken}`;
  }
  const as = (who, path) => ({
    create: (b) => api.post(`/api/${path}`).set('Authorization', tokens[who]).send(b),
    list: () => api.get(`/api/${path}`).set('Authorization', tokens[who]),
    get: (id) => api.get(`/api/${path}/${id}`).set('Authorization', tokens[who]),
    update: (id, b) => api.put(`/api/${path}/${id}`).set('Authorization', tokens[who]).send(b),
    remove: (id) => api.delete(`/api/${path}/${id}`).set('Authorization', tokens[who]),
  });

  // Tarjetas
  const oro = { name: 'Oro', bank: 'BBVA', creditLimit: 20000.5, usedBalance: 4500.25, cutDay: 5, paymentDay: 25 };
  const created = await as('ana', 'cards').create(oro);
  expect(created.status).toBe(201);
  const cardId = created.body.card.id;
  expect(created.body.card).toMatchObject({ available: 15500.25, minimumPayment: 0, version: 1 });
  await as('ana', 'cards').create({ ...oro, name: 'Nu' });
  expect((await as('ana', 'cards').list()).body.cards.map((c) => c.name)).toEqual(['Oro', 'Nu']);

  expect((await as('beto', 'cards').list()).body.cards).toEqual([]);
  expect((await as('beto', 'cards').get(cardId)).status).toBe(404);
  expect((await as('beto', 'cards').get('no-es-uuid')).status).toBe(404);
  expect((await as('beto', 'cards').remove(cardId)).status).toBe(404);

  const edited = await as('ana', 'cards').update(cardId, { ...oro, usedBalance: 20000.5, cutDay: 31, version: 1 });
  expect(edited.body.card).toMatchObject({ usedBalance: 20000.5, available: 0, cutDay: 31, version: 2 });
  expect((await as('ana', 'cards').update(cardId, { ...oro, version: 1 })).status).toBe(409);
  expect((await as('ana', 'cards').remove(cardId)).status).toBe(204);
  expect((await client.query('SELECT count(*)::int AS n FROM cards WHERE id = $1', [cardId])).rows[0].n).toBe(0);

  // Deudas
  const auto = { name: 'Auto', monthlyPayment: 3500, remainingBalance: 42000.75, dueDate: '2026-12-10' };
  const debt = (await as('ana', 'debts').create(auto)).body.debt;
  expect(debt).toMatchObject({ status: 'pending', dueDate: '2026-12-10T00:00:00.000Z', version: 1 });
  await as('ana', 'debts').create({ ...auto, name: 'Tele', dueDate: '2026-12-01' });
  expect((await as('ana', 'debts').list()).body.debts.map((d) => d.name)).toEqual(['Tele', 'Auto']);
  expect((await as('beto', 'debts').get(debt.id)).status).toBe(404);

  const paid = await as('ana', 'debts').update(debt.id, { ...auto, remainingBalance: 0, version: 1 });
  expect(paid.body.debt).toMatchObject({ remainingBalance: 0, status: 'paid', version: 2 });
  const row = await client.query('SELECT status FROM debts WHERE id = $1', [debt.id]);
  expect(row.rows[0].status).toBe('paid');
  expect((await as('ana', 'debts').remove(debt.id)).status).toBe(204);
  expect((await as('ana', 'debts').list()).body.debts.map((d) => d.name)).toEqual(['Tele']);
});
