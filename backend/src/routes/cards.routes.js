'use strict';

/**
 * Rutas de `/api/cards` y `/api/debts` (S5-04, contrato §3.14 y §3.15).
 * Se registran dentro del router protegido de S4-03, así que
 * `req.ownerId` ya es el id de la sesión y el contador no llega aquí.
 * Responden igual que `/api/incomes`: `{ card }` o `{ cards }`, etc.
 */
function crudRoutes({ service, one, many }) {
  return (router) => {
    router.get('/', async (req, res) => {
      res.status(200).json({ [many]: await service.list(req.ownerId) });
    });

    router.get('/:id', async (req, res) => {
      res.status(200).json({ [one]: await service.get(req.ownerId, req.params.id) });
    });

    router.post('/', async (req, res) => {
      res.status(201).json({ [one]: await service.create(req.ownerId, req.body) });
    });

    router.put('/:id', async (req, res) => {
      res.status(200).json({ [one]: await service.update(req.ownerId, req.params.id, req.body) });
    });

    router.delete('/:id', async (req, res) => {
      await service.remove(req.ownerId, req.params.id);
      res.status(204).end();
    });
  };
}

function cardRoutes({ cardService }) {
  return crudRoutes({ service: cardService, one: 'card', many: 'cards' });
}

function debtRoutes({ debtService }) {
  return crudRoutes({ service: debtService, one: 'debt', many: 'debts' });
}

module.exports = { cardRoutes, debtRoutes };
