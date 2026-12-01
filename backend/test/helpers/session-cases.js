// S4-16 · Casos de JWT, renovación y cierre de sesión. Se definen una vez
// y se ejecutan con el almacén en memoria (session-lifecycle.test.js) y
// con PostgreSQL (db/session-lifecycle.db.test.js).
//
// Recorren la app completa: registro, login y tokens reales. FUT-03 es un
// caso de docs/plan-de-pruebas.md; SES-01 a SES-08 son pruebas nuevas de
// esta tarjeta, descritas en docs/pruebas-s4-16.md.

const { createHmac } = require('node:crypto');
const request = require('supertest');

const { createApp } = require('../../src/app');
const { HEADER, signToken } = require('../../src/services/jwt');
const {
  ACCESS_TOKEN_TTL_SECONDS,
  REFRESH_TOKEN_TTL_SECONDS,
} = require('../../src/services/session.service');
const { hashPassword } = require('../../src/services/password.service');

const CLAVE = 'kopay2026';
const SIN_SESION = { error: 'Inicia sesión para continuar', code: 'UNAUTHENTICATED' };
const OTRO_SECRETO = 'otro-secreto-que-el-servidor-no-conoce!!';

const b64 = (value) => Buffer.from(JSON.stringify(value)).toString('base64url');

/**
 * Todas las rutas que exigen sesión. `:ana`, `:mov`, `:card` y `:debt`
 * se cambian por registros reales, para que una ruta mal protegida tenga
 * algo que leer o cambiar.
 */
const RUTAS_PROTEGIDAS = [
  ['get', '/api/auth/me'],
  ['get', '/api/accountants'],
  ['post', '/api/accountants'],
  ['delete', '/api/accountants/:grant'],
  ['get', '/api/clients'],
  ['get', '/api/clients/:ana'],
  ['get', '/api/clients/:ana/summary?month=2026-11'],
  ['get', '/api/clients/:ana/movements?month=2026-11'],
  ...['movements', 'incomes', 'cards', 'debts'].flatMap((recurso) => {
    const id = { movements: ':mov', incomes: ':income', cards: ':card', debts: ':debt' }[recurso];
    return [
      ['get', `/api/${recurso}`],
      ['post', `/api/${recurso}`],
      ['get', `/api/${recurso}/${id}`],
      ['put', `/api/${recurso}/${id}`],
      ['delete', `/api/${recurso}/${id}`],
    ];
  }),
  ['get', '/api/cards/:card/payments'],
  ['post', '/api/cards/:card/payments'],
  ['get', '/api/debts/:debt/payments'],
  ['post', '/api/debts/:debt/payments'],
  ['get', '/api/upcoming'],
  ['get', '/api/exchange-rates'],
];

/** Tipo de cambio fijo: las pruebas no salen a la red. */
const tipoDeCambioFalso = { getUsdMxn: async () => ({ rate: 18 }) };

/**
 * [crearContexto] devuelve `{ config, crearStore }`: `crearStore(now)`
 * entrega un almacén con la base vacía.
 */
async function prepararSesiones(crearContexto) {
  // Parte de la hora real: PostgreSQL llena `created_at` con la suya.
  let ahora = new Date();
  const now = () => ahora;
  const { config, crearStore } = await crearContexto();
  const store = await crearStore(now);
  const codigos = [];
  const mailer = { sendRecoveryCode: async (mensaje) => void codigos.push(mensaje.code) };
  const api = request(
    createApp({ config, store, now, mailer, exchangeRateService: tipoDeCambioFalso }),
  );

  await api
    .post('/api/auth/register')
    .send({ name: 'Ana López', email: 'ana@mail.com', password: CLAVE })
    .expect(201);
  const ana = await store.findUserByEmail('ana@mail.com');
  await store.createUser({
    name: 'Carla Contadora',
    email: 'carla@conta.mx',
    passwordHash: await hashPassword(CLAVE),
    role: 'accountant',
  });

  const login = async (email = 'ana@mail.com', password = CLAVE) =>
    (await api.post('/api/auth/login').send({ email, password }).expect(200)).body;

  return {
    api,
    ana,
    config,
    codigos,
    now,
    login,
    me: (token) => api.get('/api/auth/me').set('Authorization', `Bearer ${token}`),
    refresh: (refreshToken) => api.post('/api/auth/refresh').send({ refreshToken }),
    logout: (token) => api.post('/api/auth/logout').set('Authorization', `Bearer ${token}`),
    adelantar: (segundos) => {
      ahora = new Date(ahora.getTime() + segundos * 1000);
    },
  };
}

/** Datos reales de Ana, con un permiso vigente para Carla. */
async function sembrarDatos(ctx) {
  const { accessToken } = await ctx.login();
  const con = (peticion) => peticion.set('Authorization', `Bearer ${accessToken}`);
  const crear = async (ruta, body) => (await con(ctx.api.post(ruta)).send(body).expect(201)).body;

  const { grant } = await crear('/api/accountants', { accountantEmail: 'carla@conta.mx' });
  const { movement } = await crear('/api/movements', {
    amount: -50,
    description: 'Café',
    category: 'Comida',
    date: '2026-11-20',
  });
  const { income } = await crear('/api/incomes', {
    name: 'Nómina',
    amount: 500,
    date: '2026-11-20',
  });
  const { card } = await crear('/api/cards', {
    name: 'Oro',
    bank: 'BBVA',
    creditLimit: 1000,
    usedBalance: 200,
    cutDay: 5,
    paymentDay: 25,
    minimumPayment: 0,
  });
  const { debt } = await crear('/api/debts', {
    name: 'Auto',
    monthlyPayment: 100,
    remainingBalance: 300,
    dueDate: '2026-12-20',
  });
  const ids = {
    ':ana': ctx.ana.id,
    ':grant': grant.id,
    ':mov': movement.id,
    ':income': income.id,
    ':card': card.id,
    ':debt': debt.id,
  };

  /** Lo que Ana ve de sus datos, para comprobar que nada cambió. */
  const foto = async () => {
    const sesion = await ctx.login();
    const datos = {};
    for (const ruta of ['accountants', 'movements', 'incomes', 'cards', 'debts']) {
      datos[ruta] = (
        await ctx.api
          .get(`/api/${ruta}`)
          .set('Authorization', `Bearer ${sesion.accessToken}`)
          .expect(200)
      ).body;
    }
    return datos;
  };

  const resolver = (ruta) => ruta.replace(/:[a-z]+/g, (marca) => ids[marca]);
  return { resolver, foto };
}

/** Cada forma de llegar sin una sesión válida: `[nombre, encabezado(ctx, sesion)]`. */
const SIN_SESION_VALIDA = [
  ['ausente: sin encabezado', () => undefined],
  ['ausente: solo "Bearer"', () => 'Bearer'],
  ['inválido: otro esquema (Basic)', (_c, s) => `Basic ${s.accessToken}`],
  ['inválido: texto cualquiera', () => 'Bearer no-es-un-token'],
  [
    'inválido: contenido alterado',
    (c, s) => {
      const [h, , firma] = s.accessToken.split('.');
      return `Bearer ${h}.${b64({ sub: c.ana.id, jti: 'x', iat: 0, exp: 9999999999 })}.${firma}`;
    },
  ],
  [
    'inválido: firmado con otro secreto',
    (c) =>
      `Bearer ${signToken({ subject: c.ana.id, expiresIn: 900, secret: OTRO_SECRETO, now: c.now })}`,
  ],
  [
    'inválido: alg none',
    (_c, s) => `Bearer ${b64({ ...HEADER, alg: 'none' })}.${s.accessToken.split('.')[1]}.x`,
  ],
  [
    'inválido: bien firmado pero sin sesión',
    (c) =>
      `Bearer ${signToken({ subject: c.ana.id, expiresIn: 900, secret: c.config.jwtSecret, now: c.now })}`,
  ],
  [
    'inválido: firma HMAC con otro algoritmo',
    (c, s) => {
      const datos = `${b64({ alg: 'HS512', typ: 'JWT' })}.${s.accessToken.split('.')[1]}`;
      return `Bearer ${datos}.${createHmac('sha512', c.config.jwtSecret).update(datos).digest('base64url')}`;
    },
  ],
  ['inválido: el refreshToken como token de acceso', (_c, s) => `Bearer ${s.refreshToken}`],
  [
    'vencido: pasaron los 900 segundos',
    (c, s) => {
      c.adelantar(ACCESS_TOKEN_TTL_SECONDS);
      return `Bearer ${s.accessToken}`;
    },
  ],
  [
    'cerrado: después de logout',
    async (c, s) => {
      await c.logout(s.accessToken).expect(204);
      return `Bearer ${s.accessToken}`;
    },
  ],
  [
    'renovado: el accessToken anterior a refresh',
    async (c, s) => {
      await c.refresh(s.refreshToken).expect(200);
      return `Bearer ${s.accessToken}`;
    },
  ],
];

function definirCasosDeSesion(crearContexto) {
  let ctx;
  beforeEach(async () => {
    ctx = await prepararSesiones(crearContexto);
  });

  const enviar = (metodo, ruta, encabezado) => {
    const peticion = ctx.api[metodo](ruta);
    return encabezado === undefined ? peticion : peticion.set('Authorization', encabezado);
  };

  test.each(SIN_SESION_VALIDA)(
    'SES-01 · HU-31 · HU-33 · token %s → 401 en todas las rutas protegidas',
    async (_nombre, encabezadoDe) => {
      const datos = await sembrarDatos(ctx);
      const antes = await datos.foto();
      const encabezado = await encabezadoDe(ctx, await ctx.login());

      const fallos = [];
      for (const [metodo, ruta] of RUTAS_PROTEGIDAS) {
        const res = await enviar(metodo, datos.resolver(ruta), encabezado).send(
          metodo === 'get' ? undefined : { name: 'Intruso', amount: 1 },
        );
        if (res.status !== 401 || JSON.stringify(res.body) !== JSON.stringify(SIN_SESION)) {
          fallos.push(`${metodo.toUpperCase()} ${ruta} → ${res.status}`);
        }
      }

      expect(fallos).toEqual([]);
      // Ninguna petición rechazada cambió datos.
      expect(await datos.foto()).toEqual(antes);
    },
  );

  test('SES-02 · HU-31 · control: con un token vigente las lecturas dan 200 y ninguna ruta 401', async () => {
    const datos = await sembrarDatos(ctx);

    const con401 = [];
    // Las lecturas primero: los DELETE borran registros que otras usan.
    const lecturas = RUTAS_PROTEGIDAS.filter(([metodo]) => metodo === 'get');
    for (const [metodo, ruta] of lecturas) {
      const quien = ruta.startsWith('/api/clients') ? 'carla@conta.mx' : 'ana@mail.com';
      const { accessToken } = await ctx.login(quien);
      const res = await enviar(metodo, datos.resolver(ruta), `Bearer ${accessToken}`);
      // 200 prueba además que la ruta de la lista existe.
      if (res.status !== 200) con401.push(`${metodo.toUpperCase()} ${ruta} → ${res.status}`);
    }
    const { accessToken } = await ctx.login();
    for (const [metodo, ruta] of RUTAS_PROTEGIDAS.filter(([m]) => m !== 'get')) {
      const res = await enviar(metodo, datos.resolver(ruta), `Bearer ${accessToken}`).send({});
      if (res.status === 401) con401.push(`${metodo.toUpperCase()} ${ruta} → 401`);
    }

    expect(con401).toEqual([]);
  });

  test('FUT-03 · HU-31 · solo las credenciales correctas abren la sesión', async () => {
    const { accessToken } = await ctx.login();
    await ctx.me(accessToken).expect(200);

    const res = await ctx.api
      .post('/api/auth/login')
      .send({ email: 'ana@mail.com', password: 'incorrecta1' })
      .expect(401);
    expect(res.body.code).toBe('INVALID_CREDENTIALS');
    expect(res.body).not.toHaveProperty('accessToken');
    expect(res.body).not.toHaveProperty('refreshToken');
    expect(res.text).not.toContain('incorrecta1');
  });

  test('SES-03 · HU-31 · al vencer el accessToken, renovar devuelve el acceso', async () => {
    const primera = await ctx.login();
    ctx.adelantar(ACCESS_TOKEN_TTL_SECONDS - 1);
    await ctx.me(primera.accessToken).expect(200);
    ctx.adelantar(1);
    await ctx.me(primera.accessToken).expect(401, SIN_SESION);

    const nueva = (await ctx.refresh(primera.refreshToken).expect(200)).body;

    await ctx.me(nueva.accessToken).expect(200);
    await ctx.me(primera.accessToken).expect(401, SIN_SESION);
  });

  test('SES-04 · HU-33 · cerrar sesión con el accessToken vencido también invalida el refreshToken', async () => {
    const sesion = await ctx.login();
    ctx.adelantar(ACCESS_TOKEN_TTL_SECONDS + 1);

    await ctx.logout(sesion.accessToken).expect(204);

    await ctx.refresh(sesion.refreshToken).expect(401, SIN_SESION);
  });

  test('SES-05 · HU-31 · el accessToken no sirve para renovar y el intento no cierra la sesión', async () => {
    const sesion = await ctx.login();

    await ctx.refresh(sesion.accessToken).expect(401, SIN_SESION);

    await ctx.me(sesion.accessToken).expect(200);
    await ctx.refresh(sesion.refreshToken).expect(200);
  });

  test('SES-06 · HU-33 · cerrar una sesión no impide renovar las demás', async () => {
    const telefono = await ctx.login();
    const tableta = await ctx.login();

    await ctx.logout(telefono.accessToken).expect(204);

    await ctx.refresh(telefono.refreshToken).expect(401, SIN_SESION);
    await ctx.refresh(tableta.refreshToken).expect(200);
  });

  test('SES-07 · HU-33 · HU-32 · cambiar la contraseña invalida también los refreshToken', async () => {
    const telefono = await ctx.login();
    const tableta = await ctx.login();
    await ctx.api.post('/api/auth/recover').send({ email: 'ana@mail.com' }).expect(200);
    await new Promise((resolve) => setImmediate(resolve));

    await ctx.api
      .post('/api/auth/reset')
      .send({ email: 'ana@mail.com', code: ctx.codigos.at(-1), password: 'nueva2026' })
      .expect(204);

    for (const sesion of [telefono, tableta]) {
      await ctx.refresh(sesion.refreshToken).expect(401, SIN_SESION);
    }
    await ctx.login('ana@mail.com', 'nueva2026');
  });

  test('SES-08 · HU-31 · de varias renovaciones simultáneas solo una gana, y el refresh vence a los 30 días', async () => {
    const sesion = await ctx.login();

    const intentos = await Promise.all(
      Array.from({ length: 5 }, () => ctx.refresh(sesion.refreshToken)),
    );

    expect(intentos.map((r) => r.status).sort()).toEqual([200, 401, 401, 401, 401]);
    const ganadora = intentos.find((r) => r.status === 200).body;
    ctx.adelantar(REFRESH_TOKEN_TTL_SECONDS);
    await ctx.refresh(ganadora.refreshToken).expect(401, SIN_SESION);
  });
}

module.exports = { RUTAS_PROTEGIDAS, SIN_SESION_VALIDA, definirCasosDeSesion };
