// S4-16 · JWT, renovación y cierre sobre el almacén en memoria (HU-31,
// HU-33). Los casos están en helpers/session-cases.js.

const { loadConfig } = require('../src/config');
const { createMemoryStore } = require('../src/data/store');
const { definirCasosDeSesion } = require('./helpers/session-cases');

describe('Sesiones · memoria', () => {
  definirCasosDeSesion(async () => ({
    config: loadConfig({ NODE_ENV: 'test' }),
    crearStore: (now) => createMemoryStore({ now }),
  }));
});
