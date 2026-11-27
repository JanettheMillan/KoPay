'use strict';

// S5-04 · API de tarjetas y deudas (HU-13, HU-14, HU-15, HU-19, HU-21,
// HU-34, HU-36). Contrato §3.14 y §3.15. Casos nuevos CRD-01 a CRD-09 y
// DEB-01 a DEB-09; CRD-05 y DEB-05 son DB-04 (aislamiento) con la ruta
// real. Sigue el patrón de S5-02 (test/incomes.test.js).

const { randomUUID } = require('node:crypto');
const request = require('supertest');

const { createApp } = require('../src/app');
const { createMemoryStore } = require('../src/data/store');
const { hashPassword } = require('../src/services/password.service');
const { MESSAGES, debtStatus } = require('../src/validators/card.validator');

const CLAVE = 'kopay2026';
const oro = { name: 'Oro', bank: 'BBVA', creditLimit: 20000, usedBalance: 4500.5, cutDay: 5, paymentDay: 25 };
const auto = { name: 'Préstamo auto', monthlyPayment: 3500, remainingBalance: 42000, dueDate: '2026-12-10' };

async function setup() {
  const store = createMemoryStore();
  const api = request(createApp({ store }));
  const tokens = {};
  for (const [clave, email] of [['ana', 'ana@mail.com'], ['beto', 'beto@mail.com']]) {
    await api.post('/api/auth/register').send({ name: clave, email, password: CLAVE }).expect(201);
  }
  await store.createUser({
    name: 'Carla',
    email: 'carla@conta.mx',
    passwordHash: await hashPassword(CLAVE),
    role: 'accountant',
  });
  for (const [clave, email] of [['ana', 'ana@mail.com'], ['beto', 'beto@mail.com'], ['carla', 'carla@conta.mx']]) {
    const res = await api.post('/api/auth/login').send({ email, password: CLAVE }).expect(200);
    tokens[clave] = `Bearer ${res.body.accessToken}`;
  }
  const resource = (path) => (who) => ({
    list: () => api.get(`/api/${path}`).set('Authorization', tokens[who]),
    get: (id) => api.get(`/api/${path}/${id}`).set('Authorization', tokens[who]),
    create: (body) => api.post(`/api/${path}`).set('Authorization', tokens[who]).send(body),
    update: (id, body) => api.put(`/api/${path}/${id}`).set('Authorization', tokens[who]).send(body),
    remove: (id) => api.delete(`/api/${path}/${id}`).set('Authorization', tokens[who]),
  });
  return { store, cards: resource('cards'), debts: resource('debts') };
}

describe('/api/cards', () => {
  test('CRD-01 · HU-13 · registrar una tarjeta válida: 201, versión 1, disponible calculado y dueño de la sesión', async () => {
    const { cards, store } = await setup();
    const res = await cards('ana').create({ ...oro, name: '  Oro  ', bank: ' BBVA ', minimumPayment: 900 });
    expect(res.status).toBe(201);
    expect(res.body.card).toMatchObject({
      name: 'Oro',
      bank: 'BBVA',
      creditLimit: 20000,
      usedBalance: 4500.5,
      available: 15499.5,
      cutDay: 5,
      paymentDay: 25,
      minimumPayment: 900,
      version: 1,
    });
    const saved = await store.findCardById(res.body.card.id);
    expect(saved.userId).toBe((await store.findUserByEmail('ana@mail.com')).id);
    expect(saved).not.toHaveProperty('available');

    // Saldo usado y pago mínimo vacíos se guardan como 0, igual que la app.
    const nueva = await cards('ana').create({ name: 'Nu', bank: 'Nu', creditLimit: 5000, cutDay: 1, paymentDay: 20 });
    expect(nueva.body.card).toMatchObject({ usedBalance: 0, minimumPayment: 0, available: 5000 });
  });

  test('CRD-02 · HU-13 · datos incompletos o inválidos: 400 con todos los campos a la vez', async () => {
    const { cards } = await setup();
    const res = await cards('ana').create({
      name: ' ',
      bank: '',
      creditLimit: 0,
      usedBalance: -1,
      minimumPayment: '900',
      cutDay: 0,
      paymentDay: 32,
    });
    expect(res.status).toBe(400);
    expect(res.body).toEqual({
      error: 'Revisa los datos marcados',
      code: 'VALIDATION_FAILED',
      fields: {
        name: MESSAGES.cardNameRequired,
        bank: MESSAGES.bankRequired,
        creditLimit: MESSAGES.amountNotPositive,
        usedBalance: MESSAGES.amountNegative,
        minimumPayment: MESSAGES.amountInvalid,
        cutDay: MESSAGES.dayInvalid,
        paymentDay: MESSAGES.dayInvalid,
      },
    });
    for (const [creditLimit, message] of [
      [undefined, MESSAGES.amountRequired],
      [-100, MESSAGES.amountNotPositive],
      [10.123, MESSAGES.amountDecimals],
      [1e10, MESSAGES.amountTooLarge],
    ]) {
      expect((await cards('ana').create({ ...oro, creditLimit })).body.fields.creditLimit).toBe(message);
    }
    for (const cutDay of [undefined, 1.5, '15', 31.0001]) {
      expect((await cards('ana').create({ ...oro, cutDay })).body.fields.cutDay).toBe(MESSAGES.dayInvalid);
    }
    expect((await cards('ana').create({ ...oro, name: 'x'.repeat(41) })).body.fields.name).toBe(MESSAGES.nameTooLong);
    expect((await cards('ana').create({ ...oro, bank: 'x'.repeat(41) })).body.fields.bank).toBe(MESSAGES.bankTooLong);
    expect((await cards('ana').list()).body.cards).toEqual([]);
  });

  test('CRD-03 · HU-13 · el disponible nunca es negativo y los centavos se guardan exactos', async () => {
    const { cards } = await setup();
    const sobregirada = await cards('ana').create({ ...oro, creditLimit: 1000, usedBalance: 1200 });
    expect(sobregirada.status).toBe(201);
    expect(sobregirada.body.card.available).toBe(0);
    // 0.1 + 0.2 es ruido del punto flotante, no un tercer decimal (D-06).
    const centavos = await cards('ana').create({ ...oro, creditLimit: 0.1 + 0.2, usedBalance: 0.1 });
    expect(centavos.body.card).toMatchObject({ creditLimit: 0.3, usedBalance: 0.1, available: 0.2 });
    expect((await cards('ana').create({ ...oro, creditLimit: 999999999.99, cutDay: 31, paymentDay: 1 })).status).toBe(201);
  });

  test('CRD-04 · HU-13 · lista las tarjetas en el orden en que se registraron', async () => {
    const { cards } = await setup();
    for (const name of ['Oro', 'Nu', 'Azul']) await cards('ana').create({ ...oro, name });
    expect((await cards('ana').list()).body.cards.map((c) => c.name)).toEqual(['Oro', 'Nu', 'Azul']);
  });

  test('CRD-05 · HU-34 · DB-04 · otra cuenta no ve, no cambia ni borra una tarjeta ajena', async () => {
    const { cards } = await setup();
    const { card } = (await cards('ana').create(oro)).body;

    expect((await cards('beto').list()).body.cards).toEqual([]);
    const ajena = await cards('beto').get(card.id);
    const inexistente = await cards('beto').get(randomUUID());
    expect(ajena.status).toBe(404);
    expect(ajena.body).toEqual(inexistente.body);
    expect((await cards('beto').update(card.id, { ...oro, usedBalance: 0 })).status).toBe(404);
    expect((await cards('beto').remove(card.id)).status).toBe(404);

    expect((await cards('ana').get(card.id)).body.card).toMatchObject({ usedBalance: 4500.5, version: 1 });
  });

  test('CRD-06 · HU-14 · editar límite, saldo y días persiste, sube la versión y recalcula el disponible', async () => {
    const { cards } = await setup();
    const { card } = (await cards('ana').create(oro)).body;
    const res = await cards('ana').update(card.id, {
      ...oro,
      creditLimit: 25000,
      usedBalance: 10000,
      cutDay: 10,
      paymentDay: 30,
      version: 1,
    });
    expect(res.status).toBe(200);
    expect(res.body.card).toMatchObject({ creditLimit: 25000, usedBalance: 10000, available: 15000, cutDay: 10, paymentDay: 30, version: 2 });
    expect((await cards('ana').get(card.id)).body.card).toEqual(res.body.card);
  });

  test('CRD-07 · HU-36 · una versión vieja responde 409 VERSION_CONFLICT y no cambia nada', async () => {
    const { cards } = await setup();
    const { card } = (await cards('ana').create(oro)).body;
    await cards('ana').update(card.id, { ...oro, usedBalance: 5000, version: 1 }).expect(200);

    const viejo = await cards('ana').update(card.id, { ...oro, usedBalance: 0, version: 1 });
    expect(viejo.status).toBe(409);
    expect(viejo.body.code).toBe('VERSION_CONFLICT');
    expect((await cards('ana').get(card.id)).body.card).toMatchObject({ usedBalance: 5000, version: 2 });
    expect((await cards('ana').update(card.id, { ...oro, version: 0 })).body.fields.version).toBe(MESSAGES.versionInvalid);
  });

  test('CRD-08 · HU-15 · eliminar responde 204 y la tarjeta sale de la lista', async () => {
    const { cards } = await setup();
    const { card } = (await cards('ana').create(oro)).body;
    const otra = (await cards('ana').create({ ...oro, name: 'Nu' })).body.card;
    expect((await cards('ana').remove(card.id)).status).toBe(204);
    expect((await cards('ana').get(card.id)).status).toBe(404);
    expect((await cards('ana').list()).body.cards.map((c) => c.id)).toEqual([otra.id]);
    expect((await cards('ana').remove(card.id)).status).toBe(404);
  });

  test('CRD-09 · HU-34 · HU-42 · userId y disponible del cuerpo se ignoran, y el contador recibe 403', async () => {
    const { cards, store } = await setup();
    const beto = await store.findUserByEmail('beto@mail.com');
    const { card } = (await cards('ana').create({ ...oro, userId: beto.id, user_id: beto.id, available: 1, id: 'x' })).body;
    expect(card.id).not.toBe('x');
    expect(card.available).toBe(15499.5);
    expect((await store.findCardById(card.id)).userId).not.toBe(beto.id);
    expect((await cards('beto').list()).body.cards).toEqual([]);

    expect((await cards('carla').list()).status).toBe(403);
    expect((await cards('carla').create(oro)).status).toBe(403);
  });
});

describe('/api/debts', () => {
  test('DEB-01 · HU-19 · registrar una deuda válida: 201 con nombre, mensualidad, saldo, vencimiento y estado pendiente', async () => {
    const { debts, store } = await setup();
    const res = await debts('ana').create({ ...auto, name: '  Préstamo auto ' });
    expect(res.status).toBe(201);
    expect(res.body.debt).toMatchObject({
      name: 'Préstamo auto',
      monthlyPayment: 3500,
      remainingBalance: 42000,
      dueDate: '2026-12-10T00:00:00.000Z',
      status: 'pending',
      version: 1,
    });
    const saved = await store.findDebtById(res.body.debt.id);
    expect(saved.userId).toBe((await store.findUserByEmail('ana@mail.com')).id);
  });

  test('DEB-02 · HU-19 · datos incompletos o inválidos: 400 con todos los campos a la vez', async () => {
    const { debts } = await setup();
    const res = await debts('ana').create({ name: '', monthlyPayment: -1, remainingBalance: '42000', dueDate: '2026-02-30' });
    expect(res.status).toBe(400);
    expect(res.body).toEqual({
      error: 'Revisa los datos marcados',
      code: 'VALIDATION_FAILED',
      fields: {
        name: MESSAGES.debtNameRequired,
        monthlyPayment: MESSAGES.amountNegative,
        remainingBalance: MESSAGES.amountInvalid,
        dueDate: MESSAGES.dateInvalid,
      },
    });
    for (const [remainingBalance, message] of [
      [undefined, MESSAGES.amountRequired],
      [10.555, MESSAGES.amountDecimals],
      [1e10, MESSAGES.amountTooLarge],
    ]) {
      expect((await debts('ana').create({ ...auto, remainingBalance })).body.fields.remainingBalance).toBe(message);
    }
    expect((await debts('ana').create({ ...auto, dueDate: undefined })).body.fields.dueDate).toBe(MESSAGES.dateInvalid);
    expect((await debts('ana').create({ ...auto, name: 'x'.repeat(41) })).body.fields.name).toBe(MESSAGES.nameTooLong);
    expect((await debts('ana').list()).body.debts).toEqual([]);
  });

  test('DEB-03 · HU-21 · saldo cero queda pagada; el estado que manda la app se ignora', async () => {
    const { debts } = await setup();
    const pagada = await debts('ana').create({ ...auto, remainingBalance: 0, monthlyPayment: 0 });
    expect(pagada.status).toBe(201);
    expect(pagada.body.debt.status).toBe('paid');

    const conEstado = await debts('ana').create({ ...auto, status: 'paid' });
    expect(conEstado.body.debt.status).toBe('pending');
    expect((await debts('ana').create({ ...auto, remainingBalance: 0, status: 'pending' })).body.debt.status).toBe('paid');

    // Mismo redondeo a centavos que DebtProvider.
    expect(debtStatus(0.004)).toBe('paid');
    expect(debtStatus(0.01)).toBe('pending');
  });

  test('DEB-04 · HU-19 · HU-23 · lista de la que vence antes a la que vence después', async () => {
    const { debts } = await setup();
    await debts('ana').create({ ...auto, name: 'Enero', dueDate: '2027-01-05' });
    await debts('ana').create({ ...auto, name: 'Diciembre', dueDate: '2026-12-01' });
    await debts('ana').create({ ...auto, name: 'Diciembre tarde', dueDate: '2026-12-20T15:00:00Z' });
    expect((await debts('ana').list()).body.debts.map((d) => d.name)).toEqual(['Diciembre', 'Diciembre tarde', 'Enero']);
  });

  test('DEB-05 · HU-34 · DB-04 · otra cuenta no ve, no cambia ni borra una deuda ajena', async () => {
    const { debts } = await setup();
    const { debt } = (await debts('ana').create(auto)).body;

    expect((await debts('beto').list()).body.debts).toEqual([]);
    const ajena = await debts('beto').get(debt.id);
    expect(ajena.status).toBe(404);
    expect(ajena.body).toEqual((await debts('beto').get(randomUUID())).body);
    expect((await debts('beto').update(debt.id, { ...auto, remainingBalance: 0 })).status).toBe(404);
    expect((await debts('beto').remove(debt.id)).status).toBe(404);

    expect((await debts('ana').get(debt.id)).body.debt).toMatchObject({ remainingBalance: 42000, status: 'pending', version: 1 });
  });

  test('DEB-06 · HU-21 · editar el saldo a cero la deja pagada; volver a subirlo la deja pendiente', async () => {
    const { debts } = await setup();
    const { debt } = (await debts('ana').create(auto)).body;
    const liquidada = await debts('ana').update(debt.id, { ...auto, remainingBalance: 0, version: 1 });
    expect(liquidada.status).toBe(200);
    expect(liquidada.body.debt).toMatchObject({ remainingBalance: 0, status: 'paid', version: 2 });

    const reabierta = await debts('ana').update(debt.id, { ...auto, remainingBalance: 100, dueDate: '2027-01-10', version: 2 });
    expect(reabierta.body.debt).toMatchObject({
      remainingBalance: 100,
      status: 'pending',
      dueDate: '2027-01-10T00:00:00.000Z',
      version: 3,
    });
  });

  test('DEB-07 · HU-36 · una versión vieja responde 409 VERSION_CONFLICT y no cambia nada', async () => {
    const { debts } = await setup();
    const { debt } = (await debts('ana').create(auto)).body;
    await debts('ana').update(debt.id, { ...auto, remainingBalance: 38500, version: 1 }).expect(200);

    const viejo = await debts('ana').update(debt.id, { ...auto, remainingBalance: 0, version: 1 });
    expect(viejo.status).toBe(409);
    expect(viejo.body.code).toBe('VERSION_CONFLICT');
    expect((await debts('ana').get(debt.id)).body.debt).toMatchObject({ remainingBalance: 38500, status: 'pending', version: 2 });
  });

  test('DEB-08 · HU-19 · eliminar responde 204 y la deuda sale de la lista', async () => {
    const { debts } = await setup();
    const { debt } = (await debts('ana').create(auto)).body;
    expect((await debts('ana').remove(debt.id)).status).toBe(204);
    expect((await debts('ana').get(debt.id)).status).toBe(404);
    expect((await debts('ana').list()).body.debts).toEqual([]);
    expect((await debts('ana').remove(debt.id)).status).toBe(404);
  });

  test('DEB-09 · HU-34 · HU-42 · userId del cuerpo se ignora y el contador recibe 403', async () => {
    const { debts, store } = await setup();
    const beto = await store.findUserByEmail('beto@mail.com');
    const { debt } = (await debts('ana').create({ ...auto, userId: beto.id, ownerId: beto.id })).body;
    expect((await store.findDebtById(debt.id)).userId).not.toBe(beto.id);
    expect((await debts('beto').list()).body.debts).toEqual([]);

    expect((await debts('carla').list()).status).toBe(403);
    expect((await debts('carla').create(auto)).status).toBe(403);
  });
});
