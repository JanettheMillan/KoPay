'use strict';

/**
 * Rutas de `/api/cards` y `/api/debts` (S5-04, contrato §3.14 y §3.15),
 * sus pagos y `/api/upcoming` (S5-05, §3.16 y §3.17).
 * Se registran dentro del router protegido de S4-03, así que
 * `req.ownerId` ya es el id de la sesión y el contador no llega aquí.
 * Responden igual que `/api/incomes`: `{ card }` o `{ cards }`, etc.
 */
function crudRoutes({ service, one, many, payments }) {
  return (router) => {
    // Pagos de la tarjeta o deuda (S5-05, contrato §3.16). Van antes que
    // `/:id` solo por claridad: las rutas no se cruzan.
    if (payments) {
      router.get('/:id/payments', async (req, res) => {
        res.status(200).json({ payments: await payments.list(req.ownerId, req.params.id) });
      });

      router.post('/:id/payments', async (req, res) => {
        res.status(201).json(await payments.pay(req.ownerId, req.params.id, req.body));
      });
    }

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

function cardRoutes({ cardService, paymentService }) {
  const payments = paymentService && {
    list: paymentService.cardPayments,
    pay: paymentService.payCard,
  };
  return crudRoutes({ service: cardService, one: 'card', many: 'cards', payments });
}

function debtRoutes({ debtService, paymentService }) {
  const payments = paymentService && {
    list: paymentService.debtPayments,
    pay: paymentService.payDebt,
  };
  return crudRoutes({ service: debtService, one: 'debt', many: 'debts', payments });
}

/** `GET /api/upcoming`: próximos vencimientos de tarjetas y deudas (S5-05, contrato §3.17). */
function upcomingRoutes({ paymentService }) {
  return (router) => {
    router.get('/', async (req, res) => {
      res.status(200).json({ upcoming: await paymentService.upcoming(req.ownerId, req.query) });
    });
  };
}

module.exports = { cardRoutes, debtRoutes, upcomingRoutes };
