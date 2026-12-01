'use strict';

const { randomUUID } = require('node:crypto');

/**
 * Capa de datos. Por ahora guarda en memoria; cuando se autorice la
 * base PostgreSQL (`pg`, S3-05), solo cambia este módulo y los servicios
 * siguen usando la misma interfaz.
 */
function createMemoryStore({ now = () => new Date() } = {}) {
  const startedAt = new Date();
  /** Cuentas por correo normalizado, como el índice único de `users`. */
  const usersByEmail = new Map();
  /** Sesiones por hash del token, como el índice único de `sessions`. */
  const sessionsByTokenHash = new Map();
  /**
   * Permisos de contador por `id`, como la tabla `accountant_access`
   * (docs/reglas-roles-contador.md, sección 6). Uno revocado se conserva
   * con su `revokedAt`, como historial.
   */
  const grantsById = new Map();
  /** Movimientos por `id`, como la tabla `movements` (S5-01). */
  const movementsById = new Map();
  /** Ingresos por `id`, como la tabla `incomes` (S5-02). */
  const incomesById = new Map();
  /** Tarjetas y deudas por `id`, como las tablas `cards` y `debts` (S5-04). */
  const cardsById = new Map();
  const debtsById = new Map();
  /**
   * Código de recuperación vigente por cuenta (S4-19), como la tabla
   * `password_resets`: pedir otro reemplaza al anterior.
   */
  const resetsByUser = new Map();

  /** Importe redondeado a centavos, como `numeric(14,2)`. */
  const cents = (value) => Math.round(value * 100) / 100;

  /** Permiso vigente (`revokedAt` nulo) de esa pareja, o `undefined`. */
  const activeGrant = (userId, accountantId) =>
    [...grantsById.values()].find(
      (g) => g.userId === userId && g.accountantId === accountantId && g.revokedAt === null,
    );

  return {
    kind: 'memory',
    /** Indica si la capa de datos responde. */
    async ping() {
      return true;
    },
    startedAt,

    /**
     * Guarda una cuenta nueva y la devuelve con `id` (UUID) y
     * `createdAt`. Devuelve `null` si ya hay una cuenta con ese correo,
     * igual que la restricción única de la tabla `users`.
     * `email` ya debe venir normalizado (sin espacios y en minúsculas).
     * Solo guarda `passwordHash` (columna `password_hash`), nunca la
     * contraseña (S3-08).
     */
    async createUser({ name, email, passwordHash, role }) {
      if (usersByEmail.has(email)) return null;
      const user = {
        id: randomUUID(),
        name,
        email,
        passwordHash,
        role,
        createdAt: now().toISOString(),
      };
      usersByEmail.set(email, user);
      return { ...user };
    },

    /** Cuenta con ese correo normalizado, o `null` si no existe. */
    async findUserByEmail(email) {
      const user = usersByEmail.get(email);
      return user ? { ...user } : null;
    },

    /** Cuenta con ese `id`, o `null` si no existe. */
    async findUserById(id) {
      for (const user of usersByEmail.values()) {
        if (user.id === id) return { ...user };
      }
      return null;
    },

    /**
     * Abre una sesión (tabla `sessions`). Solo guarda el hash del token;
     * el token en claro lo tiene únicamente la app.
     */
    async createSession({
      userId,
      tokenHash,
      expiresAt,
      refreshTokenHash = null,
      refreshExpiresAt = null,
    }) {
      const session = {
        id: randomUUID(),
        userId,
        tokenHash,
        createdAt: now().toISOString(),
        expiresAt,
        revokedAt: null,
        refreshTokenHash,
        refreshExpiresAt,
      };
      sessionsByTokenHash.set(tokenHash, session);
      return { ...session };
    },

    /** Sesión con ese hash de token, o `null` si no existe. */
    async findSessionByTokenHash(tokenHash) {
      const session = sessionsByTokenHash.get(tokenHash);
      return session ? { ...session } : null;
    },

    /** Sesión con ese hash de refreshToken, o `null` (S4-02). */
    async findSessionByRefreshHash(refreshTokenHash) {
      for (const session of sessionsByTokenHash.values()) {
        if (session.refreshTokenHash === refreshTokenHash) return { ...session };
      }
      return null;
    },

    // ── Movimientos (S5-01) ────────────────────────────────────────

    /** Guarda un movimiento normal de `userId` y lo devuelve con `id` y `version` 1. */
    async createMovement({ userId, amount, description, category, date, note }) {
      const stamp = now().toISOString();
      const movement = {
        id: randomUUID(),
        userId,
        amount: Math.round(amount * 100) / 100,
        description,
        category,
        date: date.toISOString(),
        note: note ?? null,
        type: 'regular',
        cardId: null,
        debtId: null,
        version: 1,
        createdAt: stamp,
        updatedAt: stamp,
      };
      movementsById.set(movement.id, movement);
      return { ...movement };
    },

    /** Movimiento con ese `id`, de cualquier cuenta, o `null`. El servicio revisa el dueño. */
    async findMovementById(id) {
      const movement = movementsById.get(id);
      return movement ? { ...movement } : null;
    },

    /** Movimientos de `userId`, del más reciente al más antiguo; `from`/`to` acotan la fecha. */
    async listMovements({ userId, from, to }) {
      return [...movementsById.values()]
        .filter((m) => m.userId === userId)
        .filter((m) => !from || new Date(m.date) >= from)
        .filter((m) => !to || new Date(m.date) < to)
        .sort((a, b) => b.date.localeCompare(a.date) || b.createdAt.localeCompare(a.createdAt))
        .map((m) => ({ ...m }));
    },

    /**
     * Cambia el movimiento solo si es de `userId` y sigue en
     * `expectedVersion`; sube la versión. Devuelve `null` si no se cambió.
     */
    async updateMovement({ id, userId, expectedVersion, amount, description, category, date, note }) {
      const movement = movementsById.get(id);
      if (!movement || movement.userId !== userId || movement.version !== expectedVersion) return null;
      Object.assign(movement, {
        amount: Math.round(amount * 100) / 100,
        description,
        category,
        date: date.toISOString(),
        note: note ?? null,
        version: movement.version + 1,
        updatedAt: now().toISOString(),
      });
      return { ...movement };
    },

    /** Borra el movimiento si es de `userId`. Devuelve `true` si lo borró. */
    async deleteMovement({ id, userId }) {
      const movement = movementsById.get(id);
      if (!movement || movement.userId !== userId) return false;
      return movementsById.delete(id);
    },

    // ── Ingresos (S5-02) ───────────────────────────────────────────

    /** Guarda un ingreso de `userId` y lo devuelve con `id` y `version` 1. */
    async createIncome({ userId, name, amount, date, note }) {
      const stamp = now().toISOString();
      const income = {
        id: randomUUID(),
        userId,
        name,
        amount: Math.round(amount * 100) / 100,
        date: date.toISOString(),
        note: note ?? null,
        version: 1,
        createdAt: stamp,
        updatedAt: stamp,
      };
      incomesById.set(income.id, income);
      return { ...income };
    },

    /** Ingreso con ese `id`, de cualquier cuenta, o `null`. El servicio revisa el dueño. */
    async findIncomeById(id) {
      const income = incomesById.get(id);
      return income ? { ...income } : null;
    },

    /** Ingresos de `userId`, del más reciente al más antiguo; `from`/`to` acotan la fecha. */
    async listIncomes({ userId, from, to }) {
      return [...incomesById.values()]
        .filter((i) => i.userId === userId)
        .filter((i) => !from || new Date(i.date) >= from)
        .filter((i) => !to || new Date(i.date) < to)
        .sort((a, b) => b.date.localeCompare(a.date) || b.createdAt.localeCompare(a.createdAt))
        .map((i) => ({ ...i }));
    },

    /**
     * Cambia el ingreso solo si es de `userId` y sigue en
     * `expectedVersion`; sube la versión. Devuelve `null` si no se cambió.
     */
    async updateIncome({ id, userId, expectedVersion, name, amount, date, note }) {
      const income = incomesById.get(id);
      if (!income || income.userId !== userId || income.version !== expectedVersion) return null;
      Object.assign(income, {
        name,
        amount: Math.round(amount * 100) / 100,
        date: date.toISOString(),
        note: note ?? null,
        version: income.version + 1,
        updatedAt: now().toISOString(),
      });
      return { ...income };
    },

    /** Borra el ingreso si es de `userId`. Devuelve `true` si lo borró. */
    async deleteIncome({ id, userId }) {
      const income = incomesById.get(id);
      if (!income || income.userId !== userId) return false;
      return incomesById.delete(id);
    },

    // ── Tarjetas (S5-04) ───────────────────────────────────────────

    /** Guarda una tarjeta de `userId` y la devuelve con `id` y `version` 1. */
    async createCard({ userId, name, bank, creditLimit, usedBalance, cutDay, paymentDay, minimumPayment }) {
      const stamp = now().toISOString();
      const card = {
        id: randomUUID(),
        userId,
        name,
        bank,
        creditLimit: cents(creditLimit),
        usedBalance: cents(usedBalance),
        cutDay,
        paymentDay,
        minimumPayment: cents(minimumPayment),
        version: 1,
        createdAt: stamp,
        updatedAt: stamp,
      };
      cardsById.set(card.id, card);
      return { ...card };
    },

    /** Tarjeta con ese `id`, de cualquier cuenta, o `null`. El servicio revisa el dueño. */
    async findCardById(id) {
      const card = cardsById.get(id);
      return card ? { ...card } : null;
    },

    /** Tarjetas de `userId`, en el orden en que se registraron. */
    async listCards({ userId }) {
      return [...cardsById.values()]
        .filter((c) => c.userId === userId)
        .map((c) => ({ ...c }));
    },

    /**
     * Cambia la tarjeta solo si es de `userId` y sigue en
     * `expectedVersion`; sube la versión. Devuelve `null` si no se cambió.
     */
    async updateCard({ id, userId, expectedVersion, name, bank, creditLimit, usedBalance, cutDay, paymentDay, minimumPayment }) {
      const card = cardsById.get(id);
      if (!card || card.userId !== userId || card.version !== expectedVersion) return null;
      Object.assign(card, {
        name,
        bank,
        creditLimit: cents(creditLimit),
        usedBalance: cents(usedBalance),
        cutDay,
        paymentDay,
        minimumPayment: cents(minimumPayment),
        version: card.version + 1,
        updatedAt: now().toISOString(),
      });
      return { ...card };
    },

    /**
     * Borra la tarjeta si es de `userId` y desliga sus pagos, que siguen en
     * movimientos (`ON DELETE SET NULL`, S2-15). Devuelve `true` si la borró.
     */
    async deleteCard({ id, userId }) {
      const card = cardsById.get(id);
      if (!card || card.userId !== userId) return false;
      for (const movement of movementsById.values()) {
        if (movement.cardId === id) movement.cardId = null;
      }
      return cardsById.delete(id);
    },

    // ── Deudas (S5-04) ─────────────────────────────────────────────

    /** Guarda una deuda de `userId` y la devuelve con `id` y `version` 1. */
    async createDebt({ userId, name, monthlyPayment, remainingBalance, dueDate, status }) {
      const stamp = now().toISOString();
      const debt = {
        id: randomUUID(),
        userId,
        name,
        monthlyPayment: cents(monthlyPayment),
        remainingBalance: cents(remainingBalance),
        dueDate: dueDate.toISOString(),
        status,
        version: 1,
        createdAt: stamp,
        updatedAt: stamp,
      };
      debtsById.set(debt.id, debt);
      return { ...debt };
    },

    /** Deuda con ese `id`, de cualquier cuenta, o `null`. El servicio revisa el dueño. */
    async findDebtById(id) {
      const debt = debtsById.get(id);
      return debt ? { ...debt } : null;
    },

    /** Deudas de `userId`, de la que vence antes a la que vence después. */
    async listDebts({ userId }) {
      return [...debtsById.values()]
        .filter((d) => d.userId === userId)
        .sort((a, b) => a.dueDate.localeCompare(b.dueDate) || a.createdAt.localeCompare(b.createdAt))
        .map((d) => ({ ...d }));
    },

    /**
     * Cambia la deuda solo si es de `userId` y sigue en
     * `expectedVersion`; sube la versión. Devuelve `null` si no se cambió.
     */
    async updateDebt({ id, userId, expectedVersion, name, monthlyPayment, remainingBalance, dueDate, status }) {
      const debt = debtsById.get(id);
      if (!debt || debt.userId !== userId || debt.version !== expectedVersion) return null;
      Object.assign(debt, {
        name,
        monthlyPayment: cents(monthlyPayment),
        remainingBalance: cents(remainingBalance),
        dueDate: dueDate.toISOString(),
        status,
        version: debt.version + 1,
        updatedAt: now().toISOString(),
      });
      return { ...debt };
    },

    /** Borra la deuda si es de `userId` y desliga sus pagos (S2-15). Devuelve `true` si la borró. */
    async deleteDebt({ id, userId }) {
      const debt = debtsById.get(id);
      if (!debt || debt.userId !== userId) return false;
      for (const movement of movementsById.values()) {
        if (movement.debtId === id) movement.debtId = null;
      }
      return debtsById.delete(id);
    },

    // ── Pagos (S5-05) ──────────────────────────────────────────────

    /**
     * Registra un pago de `amount` a la tarjeta o deuda `sourceId` de
     * `userId` (HU-16, HU-20), como la transacción de PostgreSQL: revisa el
     * saldo, lo descuenta, sube la versión y guarda el movimiento `payment`.
     * Devuelve `{ status: 'ok', payment, source }`, o `{ status }` con
     * `'not_found'` u `'over_balance'` sin cambiar nada.
     */
    async createPayment({ userId, kind, sourceId, amount, date, note }) {
      const isCard = kind === 'card';
      const source = (isCard ? cardsById : debtsById).get(sourceId);
      if (!source || source.userId !== userId) return { status: 'not_found' };
      const field = isCard ? 'usedBalance' : 'remainingBalance';
      const paid = Math.round(amount * 100);
      const before = Math.round(source[field] * 100);
      if (paid > before) return { status: 'over_balance' };

      const stamp = now().toISOString();
      source[field] = (before - paid) / 100;
      if (!isCard) source.status = before - paid === 0 ? 'paid' : 'pending';
      source.version += 1;
      source.updatedAt = stamp;
      const payment = {
        id: randomUUID(),
        userId,
        amount: -paid / 100,
        description: `Pago ${source.name}`,
        category: 'Pago',
        date: date.toISOString(),
        note: note ?? null,
        type: 'payment',
        cardId: isCard ? sourceId : null,
        debtId: isCard ? null : sourceId,
        version: 1,
        createdAt: stamp,
        updatedAt: stamp,
      };
      movementsById.set(payment.id, payment);
      return { status: 'ok', payment: { ...payment }, source: { ...source } };
    },

    /** Pagos de `userId`, del más reciente al más antiguo; `cardId` o `debtId` los acotan a una. */
    async listPayments({ userId, cardId, debtId }) {
      return [...movementsById.values()]
        .filter((m) => m.userId === userId && m.type === 'payment')
        .filter((m) => !cardId || m.cardId === cardId)
        .filter((m) => !debtId || m.debtId === debtId)
        .sort((a, b) => b.date.localeCompare(a.date) || b.createdAt.localeCompare(a.createdAt))
        .map((m) => ({ ...m }));
    },

    /**
     * Cierra la sesión `sessionId` llenando `revokedAt` (S4-02). Devuelve
     * `true` solo si estaba abierta: dos cierres a la vez no cuentan doble.
     */
    async revokeSession(sessionId) {
      for (const session of sessionsByTokenHash.values()) {
        if (session.id === sessionId && session.revokedAt === null) {
          session.revokedAt = now().toISOString();
          return true;
        }
      }
      return false;
    },

    /**
     * Concede a `accountantId` acceso a las finanzas de `userId` (S4-05).
     * Si la pareja ya tiene un permiso vigente lo devuelve sin crear otro,
     * igual que el índice único parcial de la sección 6. Devuelve
     * `{ grant, created }`. Los roles los revisa el servicio.
     */
    async createGrant({ userId, accountantId }) {
      const existing = activeGrant(userId, accountantId);
      if (existing) return { grant: { ...existing }, created: false };
      const grant = {
        id: randomUUID(),
        userId,
        accountantId,
        grantedAt: now().toISOString(),
        revokedAt: null,
      };
      grantsById.set(grant.id, grant);
      return { grant: { ...grant }, created: true };
    },

    /** Permisos vigentes que dio `userId`, del más antiguo al más nuevo. */
    async listActiveGrantsByUser(userId) {
      return [...grantsById.values()]
        .filter((g) => g.userId === userId && g.revokedAt === null)
        .sort((a, b) => a.grantedAt.localeCompare(b.grantedAt))
        .map((g) => ({ ...g }));
    },

    /**
     * Permisos vigentes que recibió `accountantId` (S4-06), del más
     * antiguo al más nuevo. Es la lista de clientes del contador.
     */
    async listActiveGrantsByAccountant(accountantId) {
      return [...grantsById.values()]
        .filter((g) => g.accountantId === accountantId && g.revokedAt === null)
        .sort((a, b) => a.grantedAt.localeCompare(b.grantedAt))
        .map((g) => ({ ...g }));
    },

    /** Permiso vigente entre `userId` y `accountantId`, o `null`. */
    async findActiveGrant({ userId, accountantId }) {
      const grant = activeGrant(userId, accountantId);
      return grant ? { ...grant } : null;
    },

    /**
     * Revoca el permiso `grantId` solo si es de `userId` y sigue vigente.
     * Devuelve `true` si lo revocó. No borra nada: llena `revokedAt`.
     */
    async revokeGrant({ grantId, userId }) {
      const grant = grantsById.get(grantId);
      if (!grant || grant.userId !== userId || grant.revokedAt !== null) return false;
      grant.revokedAt = now().toISOString();
      return true;
    },

    /**
     * Guarda el código de recuperación de `userId` (S4-19) y borra los
     * anteriores. Solo recibe el hash del código.
     */
    async createPasswordReset({ userId, codeHash, expiresAt }) {
      const reset = {
        id: randomUUID(),
        userId,
        codeHash,
        createdAt: now().toISOString(),
        expiresAt,
        attempts: 0,
        usedAt: null,
      };
      resetsByUser.set(userId, reset);
      return { ...reset };
    },

    /** Código de recuperación más reciente de `userId`, o `null`. */
    async findLatestPasswordReset(userId) {
      const reset = resetsByUser.get(userId);
      return reset ? { ...reset } : null;
    },

    /**
     * Suma un intento fallido al código `resetId` si sigue sin usar y
     * tiene menos de 5. Devuelve los intentos, o `null` si no lo sumó.
     */
    async recordPasswordResetFailure(resetId) {
      for (const reset of resetsByUser.values()) {
        if (reset.id === resetId && reset.usedAt === null && reset.attempts < 5) {
          reset.attempts += 1;
          return reset.attempts;
        }
      }
      return null;
    },

    /**
     * Cambia la contraseña con el código `resetId` (S4-19), todo junto:
     * marca el código usado, guarda `passwordHash` y cierra todas las
     * sesiones de `userId`. Devuelve `false`, sin cambiar nada, si el
     * código ya se usó o ya no es el vigente.
     */
    async completePasswordReset({ resetId, userId, passwordHash }) {
      const reset = resetsByUser.get(userId);
      if (!reset || reset.id !== resetId || reset.usedAt !== null) return false;
      const user = [...usersByEmail.values()].find((u) => u.id === userId);
      if (!user) return false;
      const at = now().toISOString();
      reset.usedAt = at;
      user.passwordHash = passwordHash;
      for (const session of sessionsByTokenHash.values()) {
        if (session.userId === userId && session.revokedAt === null) session.revokedAt = at;
      }
      return true;
    },

    /** Todos los permisos de `userId`, incluidos los revocados (historial). */
    async listGrantsByUser(userId) {
      return [...grantsById.values()]
        .filter((g) => g.userId === userId)
        .map((g) => ({ ...g }));
    },
  };
}

module.exports = { createMemoryStore };
