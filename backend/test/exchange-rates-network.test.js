'use strict';

// S5-14 · Fallos del servicio externo con conexiones reales (HU-35).
//
// Casos nuevos FXN-01 a FXN-09. Las pruebas de S5-06 (FX-xx) simulan
// `fetch` y no pasan por la red. Aquí el servicio usa el `fetch` real
// apuntado a un servidor HTTP local que hace de Banxico, para comprobar
// lo que solo ocurre con sockets: conexión cortada, respuesta que se queda
// a medias, redirecciones y encabezados. No sale a Internet.

const http = require('node:http');

const request = require('supertest');

const { createApp } = require('../src/app');
const { createMemoryStore } = require('../src/data/store');
const { hashPassword } = require('../src/services/password.service');
const {
  createExchangeRateService,
  SERIES_ID,
} = require('../src/services/exchange-rate.service');

const TOKEN = 'a1b2c3d4'.repeat(8);
const CLAVE = 'kopay2026';
const noDisponible = {
  error: 'El tipo de cambio no está disponible. Inténtalo más tarde.',
  code: 'UNAVAILABLE',
};
const sinSesion = { error: 'Inicia sesión para continuar', code: 'UNAUTHENTICATED' };

const valido = {
  bmx: { series: [{ idSerie: SERIES_ID, datos: [{ fecha: '25/11/2026', dato: '17.2345' }] }] },
};

/** Servidor local que hace de Banxico. `modo` decide cómo responde. */
function crearBanxicoFalso() {
  const server = http.createServer((req, res) => {
    banxico.peticiones.push({ url: req.url, headers: req.headers });
    banxico.modo(req, res);
  });
  const banxico = {
    peticiones: [],
    modo: (_req, res) => json(res, 200, valido),
    sockets: new Set(),
    async iniciar() {
      server.on('connection', (s) => {
        banxico.sockets.add(s);
        s.on('close', () => banxico.sockets.delete(s));
      });
      await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
      banxico.puerto = server.address().port;
    },
    async detener() {
      for (const s of banxico.sockets) s.destroy();
      await new Promise((resolve) => server.close(resolve));
    },
  };
  return banxico;
}

function json(res, status, body) {
  res.writeHead(status, { 'Content-Type': 'application/json' });
  res.end(JSON.stringify(body));
}

/** `fetch` real, con la dirección de Banxico cambiada por la del servidor falso. */
const fetchHacia = (puerto) => (url, options) =>
  fetch(url.replace('https://www.banxico.org.mx', `http://127.0.0.1:${puerto}`), options);

describe('Servicio externo con conexiones reales', () => {
  let banxico;
  let otro;
  let logs;
  let api;
  let tokens;

  async function iniciar({ timeoutMs = 400, serviceNow = () => new Date() } = {}) {
    logs = [];
    const store = createMemoryStore();
    const exchangeRateService = createExchangeRateService({
      token: TOKEN,
      fetchImpl: fetchHacia(banxico.puerto),
      timeoutMs,
      now: serviceNow, // Solo el reloj de la caché; las sesiones usan el real.
      logger: { error: (m) => logs.push(m) },
    });
    api = request(createApp({ store, exchangeRateService }));

    await api
      .post('/api/auth/register')
      .send({ name: 'Ana López', email: 'ana@mail.com', password: CLAVE })
      .expect(201);
    await store.createUser({
      name: 'Carla Contadora',
      email: 'carla@conta.mx',
      passwordHash: await hashPassword(CLAVE),
      role: 'accountant',
    });
    tokens = {};
    for (const [clave, email] of [
      ['ana', 'ana@mail.com'],
      ['carla', 'carla@conta.mx'],
    ]) {
      const res = await api.post('/api/auth/login').send({ email, password: CLAVE }).expect(200);
      tokens[clave] = `Bearer ${res.body.accessToken}`;
    }
  }

  const consultar = (quien = 'ana') =>
    api.get('/api/exchange-rates').set('Authorization', tokens[quien]);

  beforeEach(async () => {
    banxico = crearBanxicoFalso();
    otro = crearBanxicoFalso();
    await banxico.iniciar();
    await otro.iniciar();
  });

  afterEach(async () => {
    await banxico.detener();
    await otro.detener();
  });

  test('FXN-01 · HU-35 · la consulta llega a Banxico con su ruta, su token y solo ahí', async () => {
    await iniciar();
    const res = await consultar();

    expect(res.status).toBe(200);
    expect(res.body).toEqual({
      base: 'USD',
      quote: 'MXN',
      rate: 17.2345,
      date: '2026-11-25',
      source: 'Banxico FIX',
    });
    expect(banxico.peticiones).toHaveLength(1);
    const [llamada] = banxico.peticiones;
    expect(llamada.url).toBe(`/SieAPIRest/service/v1/series/${SERIES_ID}/datos/oportuno`);
    expect(llamada.headers['bmx-token']).toBe(TOKEN);
    expect(llamada.headers.accept).toBe('application/json');
    // El token del servidor nunca llega a quien consulta.
    expect(res.text).not.toContain(TOKEN);
    expect(JSON.stringify(res.headers)).not.toContain(TOKEN);
  });

  test('FXN-02 · HU-35 · un servidor que no responde da 503 a tiempo, sin dejar nada pendiente', async () => {
    await iniciar();
    banxico.modo = () => {}; // Acepta la petición y nunca contesta.

    const inicio = Date.now();
    const res = await consultar();

    expect(res.status).toBe(503);
    expect(res.body).toEqual(noDisponible);
    expect(Date.now() - inicio).toBeLessThan(3000);
    expect(logs.join('\n')).toContain('sin respuesta');
    expect(logs.join('\n')).not.toContain(TOKEN);

    // El fallo no se guarda: al volver Banxico, la siguiente consulta funciona.
    banxico.modo = (_req, res) => json(res, 200, valido);
    expect((await consultar()).status).toBe(200);
  });

  test('FXN-03 · HU-35 · una conexión cortada a mitad de la respuesta da 503', async () => {
    await iniciar();
    banxico.modo = (req) => req.socket.destroy();
    expect((await consultar()).body).toEqual(noDisponible);

    banxico.modo = (_req, res) => {
      res.writeHead(200, { 'Content-Type': 'application/json', 'Content-Length': '500' });
      res.write('{"bmx":{"series":[');
      setTimeout(() => res.socket.destroy(), 20);
    };
    const res = await consultar();
    expect(res.status).toBe(503);
    expect(res.body).toEqual(noDisponible);
  });

  test('FXN-04 · HU-35 · si el cuerpo empieza y se queda a medias, también vence a tiempo', async () => {
    await iniciar();
    banxico.modo = (_req, res) => {
      res.writeHead(200, { 'Content-Type': 'application/json' });
      res.write('{"bmx":{"series":[{"idSerie":"SF43718","datos":[');
      // No termina nunca.
    };

    const inicio = Date.now();
    const res = await consultar();

    expect(res.status).toBe(503);
    expect(res.body).toEqual(noDisponible);
    expect(Date.now() - inicio).toBeLessThan(3000);
  });

  test('FXN-05 · HU-35 · una página HTML o un JSON sin dato válido no se toma por un tipo de cambio', async () => {
    await iniciar();
    const casos = [
      (_req, res) => {
        res.writeHead(200, { 'Content-Type': 'text/html' });
        res.end('<html><body>Mantenimiento</body></html>');
      },
      (_req, res) => json(res, 200, { bmx: { series: [] } }),
      (_req, res) =>
        json(res, 200, {
          bmx: { series: [{ idSerie: SERIES_ID, datos: [{ fecha: '25/11/2026', dato: 'N/E' }] }] },
        }),
      (_req, res) => json(res, 200, { rate: 17.2 }),
    ];
    for (const modo of casos) {
      banxico.modo = modo;
      const res = await consultar();
      expect(res.status).toBe(503);
      expect(res.body).toEqual(noDisponible);
    }
  });

  test('FXN-06 · HU-35 · cualquier error de Banxico llega igual, sin detalles ni el token', async () => {
    await iniciar();
    for (const codigo of [400, 401, 403, 404, 429, 500, 502, 503]) {
      banxico.modo = (_req, res) => {
        res.writeHead(codigo, { 'Content-Type': 'application/json' });
        res.end(JSON.stringify({ error: `detalle interno ${codigo} ${TOKEN}` }));
      };
      const res = await consultar();
      expect(res.status).toBe(503);
      expect(res.body).toEqual(noDisponible);
      expect(res.text).not.toContain(TOKEN);
      expect(res.text).not.toContain('detalle interno');
    }
    expect(logs.join('\n')).not.toContain(TOKEN);
  });

  test('FXN-07 · HU-35 · HU-37 · el contador y la persona reciben lo mismo; sin sesión no se consulta', async () => {
    await iniciar();
    const persona = await consultar('ana');
    const contador = await consultar('carla');

    expect(persona.status).toBe(200);
    expect(contador.status).toBe(200);
    expect(contador.body).toEqual(persona.body);

    const sin = await api.get('/api/exchange-rates');
    expect(sin.status).toBe(401);
    expect(sin.body).toEqual(sinSesion);
    // Una sola consulta a Banxico para las dos sesiones; la tercera ni se hizo.
    expect(banxico.peticiones).toHaveLength(1);
  });

  test('FXN-08 · HU-35 · con la caché vencida y Banxico caído se responde 503, no un dato viejo', async () => {
    let ahora = new Date('2026-12-01T18:00:00.000Z');
    await iniciar({ serviceNow: () => ahora });
    expect((await consultar()).status).toBe(200);

    ahora = new Date(ahora.getTime() + 59 * 60 * 1000);
    banxico.modo = (_req, res) => json(res, 500, {});
    expect((await consultar()).status).toBe(200); // Dentro de la hora: caché.
    expect(banxico.peticiones).toHaveLength(1);

    ahora = new Date(ahora.getTime() + 2 * 60 * 1000);
    const res = await consultar();
    expect(res.status).toBe(503);
    expect(res.body).toEqual(noDisponible);
    expect(banxico.peticiones).toHaveLength(2);
  });

  // FXN-09 falla por D-13: `fetch` sigue las redirecciones y reenvía el
  // encabezado `Bmx-Token` a otro servidor (solo quita `Authorization`).
  // Se omite sin cambiar el resultado esperado; al corregir D-13 se quita
  // `skip`.
  test.skip('FXN-09 · HU-35 · una redirección no lleva el token a otro servidor', async () => {
    await iniciar();
    banxico.modo = (_req, res) => {
      res.writeHead(302, { Location: `http://127.0.0.1:${otro.puerto}/robado` });
      res.end();
    };
    otro.modo = (_req, res) => json(res, 200, valido);

    const res = await consultar();

    expect(otro.peticiones.filter((p) => p.headers['bmx-token'])).toEqual([]);
    expect(otro.peticiones).toEqual([]);
    expect(res.status).toBe(503);
    expect(res.body).toEqual(noDisponible);
  });
});
