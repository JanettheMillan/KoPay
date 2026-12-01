'use strict';

const { Pool } = require('pg');

const { ERROR_CODES, HttpError } = require('../errors');

/**
 * Capa de datos sobre PostgreSQL (S3-05). Tiene la misma interfaz que
 * `createMemoryStore`: `ping()`, así que la ruta de salud responde 503 si
 * la base no contesta (caso DB-05); `createUser`, `findUserByEmail` y
 * `findUserById` sobre la tabla `users`; `createSession` y
 * `findSessionByTokenHash` sobre `sessions` (S3-09), y los permisos de
 * contador sobre `accountant_access` (S3-06): `createGrant`,
 * `listActiveGrantsByUser`, `listActiveGrantsByAccountant`,
 * `findActiveGrant`, `revokeGrant` y `listGrantsByUser`, con la misma interfaz que S4-05 usa en memoria.
 *
 * Diferencia con la memoria: aquí se guarda `passwordHash`, nunca la
 * contraseña. El servidor cambia a esta capa cuando S3-08 genere el hash.
 *
 * Valores del pool acordados en docs/base-de-datos.md §2. La conexión
 * se abre al primer uso: el servidor arranca aunque la base no esté.
 */
const POOL_OPTIONS = Object.freeze({
  max: 5,
  idleTimeoutMillis: 10_000,
  connectionTimeoutMillis: 5_000,
});

/** Código de PostgreSQL para una restricción única violada. */
const UNIQUE_VIOLATION = '23505';

/**
 * Código de PostgreSQL para un texto que no es un `uuid` válido. Los ids
 * de permisos llegan de la URL: uno mal formado equivale a uno que no
 * existe, igual que en la capa en memoria.
 */
const INVALID_TEXT = '22P02';

/**
 * Errores de conexión: la base no responde, no se encuentra o cortó la
 * conexión. Clase 08 (conexión) y 57P0x (servidor apagándose) de
 * PostgreSQL, más los errores de red de Node.
 */
const UNAVAILABLE_CODES = new Set([
  'ECONNREFUSED',
  'ECONNRESET',
  'ENOTFOUND',
  'ETIMEDOUT',
  'EAI_AGAIN',
  '57P01',
  '57P02',
  '57P03',
]);

function isUnavailable(err) {
  if (!err) return false;
  if (UNAVAILABLE_CODES.has(err.code)) return true;
  if (typeof err.code === 'string' && err.code.startsWith('08')) return true;
  return /timeout exceeded when trying to connect|Connection terminated/i.test(
    err.message ?? '',
  );
}

/**
 * Si la base no responde, el contrato pide `503 UNAVAILABLE` (sección 2),
 * no un 500. El mensaje nunca muestra la cadena de conexión.
 */
function unavailable() {
  return new HttpError(503, 'El servicio no está disponible. Inténtalo de nuevo.', {
    code: ERROR_CODES.UNAVAILABLE,
  });
}

/** Fila de `users` con los nombres que usan los servicios. */
function toUser(row) {
  return {
    id: row.id,
    name: row.name,
    email: row.email,
    passwordHash: row.password_hash,
    role: row.role,
    createdAt: row.created_at.toISOString(),
  };
}

/** Fila de `sessions` con los nombres que usan los servicios. */
function toSession(row) {
  return {
    id: row.id,
    userId: row.user_id,
    tokenHash: row.token_hash,
    createdAt: row.created_at.toISOString(),
    expiresAt: row.expires_at.toISOString(),
    revokedAt: row.revoked_at ? row.revoked_at.toISOString() : null,
    refreshTokenHash: row.refresh_token_hash ?? null,
    refreshExpiresAt: row.refresh_expires_at ? row.refresh_expires_at.toISOString() : null,
  };
}

const SESSION_COLUMNS =
  'id, user_id, token_hash, created_at, expires_at, revoked_at, refresh_token_hash, refresh_expires_at';

/** Fila de `accountant_access` con los nombres que usan los servicios. */
function toGrant(row) {
  return {
    id: row.id,
    userId: row.user_id,
    accountantId: row.accountant_id,
    grantedAt: row.granted_at.toISOString(),
    revokedAt: row.revoked_at ? row.revoked_at.toISOString() : null,
  };
}

/** Fila de `movements` con los nombres que usan los servicios (S5-01). */
function toMovement(row) {
  return {
    id: row.id,
    userId: row.user_id,
    amount: Number(row.amount),
    description: row.description,
    category: row.category,
    date: row.date.toISOString(),
    note: row.note,
    type: row.type,
    cardId: row.card_id,
    debtId: row.debt_id,
    version: row.version,
    createdAt: row.created_at.toISOString(),
    updatedAt: row.updated_at.toISOString(),
  };
}

const MOVEMENT_COLUMNS =
  'id, user_id, amount, description, category, date, note, type, card_id, debt_id, version, created_at, updated_at';

/** Fila de `incomes` con los nombres que usan los servicios (S5-02). */
function toIncome(row) {
  return {
    id: row.id,
    userId: row.user_id,
    name: row.name,
    amount: Number(row.amount),
    date: row.date.toISOString(),
    note: row.note,
    version: row.version,
    createdAt: row.created_at.toISOString(),
    updatedAt: row.updated_at.toISOString(),
  };
}

const INCOME_COLUMNS = 'id, user_id, name, amount, date, note, version, created_at, updated_at';

/** Fila de `cards` con los nombres que usan los servicios (S5-04). */
function toCard(row) {
  return {
    id: row.id,
    userId: row.user_id,
    name: row.name,
    bank: row.bank,
    creditLimit: Number(row.credit_limit),
    usedBalance: Number(row.used_balance),
    cutDay: row.cut_day,
    paymentDay: row.payment_day,
    minimumPayment: Number(row.minimum_payment),
    version: row.version,
    createdAt: row.created_at.toISOString(),
    updatedAt: row.updated_at.toISOString(),
  };
}

const CARD_COLUMNS =
  'id, user_id, name, bank, credit_limit, used_balance, cut_day, payment_day, minimum_payment, version, created_at, updated_at';

/** Fila de `debts` con los nombres que usan los servicios (S5-04). */
function toDebt(row) {
  return {
    id: row.id,
    userId: row.user_id,
    name: row.name,
    monthlyPayment: Number(row.monthly_payment),
    remainingBalance: Number(row.remaining_balance),
    dueDate: row.due_date.toISOString(),
    status: row.status,
    version: row.version,
    createdAt: row.created_at.toISOString(),
    updatedAt: row.updated_at.toISOString(),
  };
}

const DEBT_COLUMNS =
  'id, user_id, name, monthly_payment, remaining_balance, due_date, status, version, created_at, updated_at';

/** Categoría de los pagos, igual que `DatabaseHelper.paymentCategory` en la app. */
const PAYMENT_CATEGORY = 'Pago';

const GRANT_COLUMNS = 'id, user_id, accountant_id, granted_at, revoked_at';

/** Fila de `password_resets` con los nombres que usan los servicios. */
function toReset(row) {
  return {
    id: row.id,
    userId: row.user_id,
    codeHash: row.code_hash,
    createdAt: row.created_at.toISOString(),
    expiresAt: row.expires_at.toISOString(),
    attempts: row.attempts,
    usedAt: row.used_at ? row.used_at.toISOString() : null,
  };
}

const RESET_COLUMNS = 'id, user_id, code_hash, created_at, expires_at, attempts, used_at';

function createPgStore({ databaseUrl, PoolClass = Pool } = {}) {
  if (!databaseUrl) throw new Error('Falta DATABASE_URL para PostgreSQL.');
  const pool = new PoolClass({ connectionString: databaseUrl, ...POOL_OPTIONS });
  // Un cliente inactivo que pierde la conexión no debe tumbar la API.
  pool.on('error', () => {});

  /** `pool.query` que convierte una caída de la base en 503. */
  async function query(text, params) {
    try {
      return await pool.query(text, params);
    } catch (err) {
      if (isUnavailable(err)) throw unavailable();
      throw err;
    }
  }

  return {
    kind: 'postgres',
    pool,
    /** Indica si la base responde. Nunca muestra la cadena de conexión. */
    async ping() {
      try {
        await pool.query('SELECT 1');
        return true;
      } catch {
        return false;
      }
    },
    /**
     * Guarda una cuenta y la devuelve con `id` y `createdAt`. Devuelve
     * `null` si el correo ya tiene cuenta (índice único `users_email_key`).
     * `email` ya debe venir normalizado.
     */
    async createUser({ name, email, passwordHash, role }) {
      try {
        const { rows } = await query(
          `INSERT INTO users (name, email, password_hash, role)
           VALUES ($1, $2, $3, $4)
           RETURNING id, name, email, password_hash, role, created_at`,
          [name, email, passwordHash, role],
        );
        return toUser(rows[0]);
      } catch (err) {
        if (err.code === UNIQUE_VIOLATION) return null;
        throw err;
      }
    },

    /** Cuenta con ese correo normalizado, o `null` si no existe. */
    async findUserByEmail(email) {
      const { rows } = await query(
        `SELECT id, name, email, password_hash, role, created_at
         FROM users WHERE email = $1`,
        [email],
      );
      return rows.length === 0 ? null : toUser(rows[0]);
    },

    /** Cuenta con ese `id`, o `null` si no existe. */
    async findUserById(id) {
      const { rows } = await query(
        `SELECT id, name, email, password_hash, role, created_at
         FROM users WHERE id = $1`,
        [id],
      );
      return rows.length === 0 ? null : toUser(rows[0]);
    },

    /**
     * Abre una sesión (S3-09). Solo guarda el hash del token; el token en
     * claro lo tiene únicamente la app.
     */
    async createSession({
      userId,
      tokenHash,
      expiresAt,
      refreshTokenHash = null,
      refreshExpiresAt = null,
    }) {
      const { rows } = await query(
        `INSERT INTO sessions
           (user_id, token_hash, expires_at, refresh_token_hash, refresh_expires_at)
         VALUES ($1, $2, $3, $4, $5)
         RETURNING ${SESSION_COLUMNS}`,
        [userId, tokenHash, expiresAt, refreshTokenHash, refreshExpiresAt],
      );
      return toSession(rows[0]);
    },

    /** Sesión con ese hash de token, o `null` si no existe. */
    async findSessionByTokenHash(tokenHash) {
      const { rows } = await query(
        `SELECT ${SESSION_COLUMNS} FROM sessions WHERE token_hash = $1`,
        [tokenHash],
      );
      return rows.length === 0 ? null : toSession(rows[0]);
    },

    /** Sesión con ese hash de refreshToken, o `null` (S4-02). */
    async findSessionByRefreshHash(refreshTokenHash) {
      const { rows } = await query(
        `SELECT ${SESSION_COLUMNS} FROM sessions WHERE refresh_token_hash = $1`,
        [refreshTokenHash],
      );
      return rows.length === 0 ? null : toSession(rows[0]);
    },

    // ── Movimientos (S5-01) ────────────────────────────────────────

    /** Guarda un movimiento normal de `userId` y lo devuelve con `id` y `version` 1. */
    async createMovement({ userId, amount, description, category, date, note }) {
      const { rows } = await query(
        `INSERT INTO movements (user_id, amount, description, category, date, note)
         VALUES ($1, $2, $3, $4, $5, $6)
         RETURNING ${MOVEMENT_COLUMNS}`,
        [userId, amount.toFixed(2), description, category, date.toISOString(), note ?? null],
      );
      return toMovement(rows[0]);
    },

    /** Movimiento con ese `id`, de cualquier cuenta, o `null`. El servicio revisa el dueño. */
    async findMovementById(id) {
      try {
        const { rows } = await query(
          `SELECT ${MOVEMENT_COLUMNS} FROM movements WHERE id = $1`,
          [id],
        );
        return rows.length === 0 ? null : toMovement(rows[0]);
      } catch (err) {
        if (err.code === INVALID_TEXT) return null;
        throw err;
      }
    },

    /** Movimientos de `userId`, del más reciente al más antiguo; `from`/`to` acotan la fecha. */
    async listMovements({ userId, from, to }) {
      const { rows } = await query(
        `SELECT ${MOVEMENT_COLUMNS} FROM movements
         WHERE user_id = $1
           AND ($2::timestamptz IS NULL OR date >= $2)
           AND ($3::timestamptz IS NULL OR date < $3)
         ORDER BY date DESC, created_at DESC`,
        [userId, from ? from.toISOString() : null, to ? to.toISOString() : null],
      );
      return rows.map(toMovement);
    },

    /**
     * Cambia el movimiento solo si es de `userId` y sigue en
     * `expectedVersion`; sube la versión. Devuelve `null` si no se cambió.
     */
    async updateMovement({ id, userId, expectedVersion, amount, description, category, date, note }) {
      const { rows } = await query(
        `UPDATE movements
         SET amount = $4, description = $5, category = $6, date = $7, note = $8,
             version = version + 1, updated_at = now()
         WHERE id = $1 AND user_id = $2 AND version = $3
         RETURNING ${MOVEMENT_COLUMNS}`,
        [id, userId, expectedVersion, amount.toFixed(2), description, category, date.toISOString(), note ?? null],
      );
      return rows.length === 0 ? null : toMovement(rows[0]);
    },

    /** Borra el movimiento si es de `userId`. Devuelve `true` si lo borró. */
    async deleteMovement({ id, userId }) {
      const { rowCount } = await query(
        'DELETE FROM movements WHERE id = $1 AND user_id = $2',
        [id, userId],
      );
      return rowCount === 1;
    },

    // ── Ingresos (S5-02) ───────────────────────────────────────────

    /** Guarda un ingreso de `userId` y lo devuelve con `id` y `version` 1. */
    async createIncome({ userId, name, amount, date, note }) {
      const { rows } = await query(
        `INSERT INTO incomes (user_id, name, amount, date, note)
         VALUES ($1, $2, $3, $4, $5)
         RETURNING ${INCOME_COLUMNS}`,
        [userId, name, amount.toFixed(2), date.toISOString(), note ?? null],
      );
      return toIncome(rows[0]);
    },

    /** Ingreso con ese `id`, de cualquier cuenta, o `null`. El servicio revisa el dueño. */
    async findIncomeById(id) {
      try {
        const { rows } = await query(`SELECT ${INCOME_COLUMNS} FROM incomes WHERE id = $1`, [id]);
        return rows.length === 0 ? null : toIncome(rows[0]);
      } catch (err) {
        if (err.code === INVALID_TEXT) return null;
        throw err;
      }
    },

    /** Ingresos de `userId`, del más reciente al más antiguo; `from`/`to` acotan la fecha. */
    async listIncomes({ userId, from, to }) {
      const { rows } = await query(
        `SELECT ${INCOME_COLUMNS} FROM incomes
         WHERE user_id = $1
           AND ($2::timestamptz IS NULL OR date >= $2)
           AND ($3::timestamptz IS NULL OR date < $3)
         ORDER BY date DESC, created_at DESC`,
        [userId, from ? from.toISOString() : null, to ? to.toISOString() : null],
      );
      return rows.map(toIncome);
    },

    /**
     * Cambia el ingreso solo si es de `userId` y sigue en
     * `expectedVersion`; sube la versión. Devuelve `null` si no se cambió.
     */
    async updateIncome({ id, userId, expectedVersion, name, amount, date, note }) {
      const { rows } = await query(
        `UPDATE incomes
         SET name = $4, amount = $5, date = $6, note = $7,
             version = version + 1, updated_at = now()
         WHERE id = $1 AND user_id = $2 AND version = $3
         RETURNING ${INCOME_COLUMNS}`,
        [id, userId, expectedVersion, name, amount.toFixed(2), date.toISOString(), note ?? null],
      );
      return rows.length === 0 ? null : toIncome(rows[0]);
    },

    /** Borra el ingreso si es de `userId`. Devuelve `true` si lo borró. */
    async deleteIncome({ id, userId }) {
      const { rowCount } = await query('DELETE FROM incomes WHERE id = $1 AND user_id = $2', [id, userId]);
      return rowCount === 1;
    },

    // ── Tarjetas (S5-04) ───────────────────────────────────────────

    /** Guarda una tarjeta de `userId` y la devuelve con `id` y `version` 1. */
    async createCard({ userId, name, bank, creditLimit, usedBalance, cutDay, paymentDay, minimumPayment }) {
      const { rows } = await query(
        `INSERT INTO cards (user_id, name, bank, credit_limit, used_balance, cut_day, payment_day, minimum_payment)
         VALUES ($1, $2, $3, $4, $5, $6, $7, $8)
         RETURNING ${CARD_COLUMNS}`,
        [userId, name, bank, creditLimit.toFixed(2), usedBalance.toFixed(2), cutDay, paymentDay, minimumPayment.toFixed(2)],
      );
      return toCard(rows[0]);
    },

    /** Tarjeta con ese `id`, de cualquier cuenta, o `null`. El servicio revisa el dueño. */
    async findCardById(id) {
      try {
        const { rows } = await query(`SELECT ${CARD_COLUMNS} FROM cards WHERE id = $1`, [id]);
        return rows.length === 0 ? null : toCard(rows[0]);
      } catch (err) {
        if (err.code === INVALID_TEXT) return null;
        throw err;
      }
    },

    /** Tarjetas de `userId`, en el orden en que se registraron. */
    async listCards({ userId }) {
      const { rows } = await query(
        `SELECT ${CARD_COLUMNS} FROM cards WHERE user_id = $1 ORDER BY created_at, id`,
        [userId],
      );
      return rows.map(toCard);
    },

    /**
     * Cambia la tarjeta solo si es de `userId` y sigue en
     * `expectedVersion`; sube la versión. Devuelve `null` si no se cambió.
     */
    async updateCard({ id, userId, expectedVersion, name, bank, creditLimit, usedBalance, cutDay, paymentDay, minimumPayment }) {
      const { rows } = await query(
        `UPDATE cards
         SET name = $4, bank = $5, credit_limit = $6, used_balance = $7,
             cut_day = $8, payment_day = $9, minimum_payment = $10,
             version = version + 1, updated_at = now()
         WHERE id = $1 AND user_id = $2 AND version = $3
         RETURNING ${CARD_COLUMNS}`,
        [
          id, userId, expectedVersion, name, bank, creditLimit.toFixed(2), usedBalance.toFixed(2),
          cutDay, paymentDay, minimumPayment.toFixed(2),
        ],
      );
      return rows.length === 0 ? null : toCard(rows[0]);
    },

    /**
     * Borra la tarjeta si es de `userId`. Sus pagos siguen en `movements`
     * con `card_id` en `NULL` (`ON DELETE SET NULL`, S2-15).
     */
    async deleteCard({ id, userId }) {
      const { rowCount } = await query('DELETE FROM cards WHERE id = $1 AND user_id = $2', [id, userId]);
      return rowCount === 1;
    },

    // ── Deudas (S5-04) ─────────────────────────────────────────────

    /** Guarda una deuda de `userId` y la devuelve con `id` y `version` 1. */
    async createDebt({ userId, name, monthlyPayment, remainingBalance, dueDate, status }) {
      const { rows } = await query(
        `INSERT INTO debts (user_id, name, monthly_payment, remaining_balance, due_date, status)
         VALUES ($1, $2, $3, $4, $5, $6)
         RETURNING ${DEBT_COLUMNS}`,
        [userId, name, monthlyPayment.toFixed(2), remainingBalance.toFixed(2), dueDate.toISOString(), status],
      );
      return toDebt(rows[0]);
    },

    /** Deuda con ese `id`, de cualquier cuenta, o `null`. El servicio revisa el dueño. */
    async findDebtById(id) {
      try {
        const { rows } = await query(`SELECT ${DEBT_COLUMNS} FROM debts WHERE id = $1`, [id]);
        return rows.length === 0 ? null : toDebt(rows[0]);
      } catch (err) {
        if (err.code === INVALID_TEXT) return null;
        throw err;
      }
    },

    /** Deudas de `userId`, de la que vence antes a la que vence después. */
    async listDebts({ userId }) {
      const { rows } = await query(
        `SELECT ${DEBT_COLUMNS} FROM debts WHERE user_id = $1 ORDER BY due_date, created_at, id`,
        [userId],
      );
      return rows.map(toDebt);
    },

    /**
     * Cambia la deuda solo si es de `userId` y sigue en
     * `expectedVersion`; sube la versión. Devuelve `null` si no se cambió.
     */
    async updateDebt({ id, userId, expectedVersion, name, monthlyPayment, remainingBalance, dueDate, status }) {
      const { rows } = await query(
        `UPDATE debts
         SET name = $4, monthly_payment = $5, remaining_balance = $6, due_date = $7, status = $8,
             version = version + 1, updated_at = now()
         WHERE id = $1 AND user_id = $2 AND version = $3
         RETURNING ${DEBT_COLUMNS}`,
        [
          id, userId, expectedVersion, name, monthlyPayment.toFixed(2), remainingBalance.toFixed(2),
          dueDate.toISOString(), status,
        ],
      );
      return rows.length === 0 ? null : toDebt(rows[0]);
    },

    /** Borra la deuda si es de `userId`. Sus pagos siguen en `movements` sin liga (S2-15). */
    async deleteDebt({ id, userId }) {
      const { rowCount } = await query('DELETE FROM debts WHERE id = $1 AND user_id = $2', [id, userId]);
      return rowCount === 1;
    },

    // ── Pagos (S5-05) ──────────────────────────────────────────────

    /**
     * Registra un pago de `amount` (positivo) a la tarjeta o deuda
     * `sourceId` de `userId`, en una sola transacción (HU-16, HU-20):
     * bloquea la fila, revisa que el pago no supere el saldo, lo descuenta,
     * sube la versión y guarda el movimiento `payment` con signo negativo.
     * En una deuda, saldo cero la deja `paid` (HU-21).
     *
     * Devuelve `{ status: 'ok', payment, source }`, o `{ status }` con
     * `'not_found'` (no existe o es ajena) u `'over_balance'`, sin cambiar nada.
     */
    async createPayment({ userId, kind, sourceId, amount, date, note }) {
      const isCard = kind === 'card';
      const table = isCard ? 'cards' : 'debts';
      const balance = isCard ? 'used_balance' : 'remaining_balance';
      const columns = isCard ? CARD_COLUMNS : DEBT_COLUMNS;
      let client;
      try {
        client = await pool.connect();
      } catch (err) {
        if (isUnavailable(err)) throw unavailable();
        throw err;
      }
      try {
        await client.query('BEGIN');
        let locked;
        try {
          locked = await client.query(
            `SELECT name, ${balance} AS balance FROM ${table} WHERE id = $1 AND user_id = $2 FOR UPDATE`,
            [sourceId, userId],
          );
        } catch (err) {
          if (err.code !== INVALID_TEXT) throw err;
          locked = { rows: [] };
        }
        if (locked.rows.length === 0) {
          await client.query('ROLLBACK');
          return { status: 'not_found' };
        }
        const paid = amount.toFixed(2);
        if (Math.round(amount * 100) > Math.round(Number(locked.rows[0].balance) * 100)) {
          await client.query('ROLLBACK');
          return { status: 'over_balance' };
        }
        const status = isCard
          ? ''
          : `, status = CASE WHEN remaining_balance - $3 = 0 THEN 'paid' ELSE 'pending' END`;
        const updated = await client.query(
          `UPDATE ${table}
           SET ${balance} = ${balance} - $3${status}, version = version + 1, updated_at = now()
           WHERE id = $1 AND user_id = $2
           RETURNING ${columns}`,
          [sourceId, userId, paid],
        );
        const inserted = await client.query(
          `INSERT INTO movements (user_id, amount, description, category, date, note, type, ${isCard ? 'card_id' : 'debt_id'})
           VALUES ($1, $2, $3, $4, $5, $6, 'payment', $7)
           RETURNING ${MOVEMENT_COLUMNS}`,
          [userId, (-amount).toFixed(2), `Pago ${locked.rows[0].name}`, PAYMENT_CATEGORY, date.toISOString(), note ?? null, sourceId],
        );
        await client.query('COMMIT');
        return {
          status: 'ok',
          payment: toMovement(inserted.rows[0]),
          source: isCard ? toCard(updated.rows[0]) : toDebt(updated.rows[0]),
        };
      } catch (err) {
        await client.query('ROLLBACK').catch(() => {});
        if (isUnavailable(err)) throw unavailable();
        throw err;
      } finally {
        client.release();
      }
    },

    /** Pagos de `userId`, del más reciente al más antiguo; `cardId` o `debtId` los acotan a una. */
    async listPayments({ userId, cardId, debtId }) {
      const { rows } = await query(
        `SELECT ${MOVEMENT_COLUMNS} FROM movements
         WHERE user_id = $1 AND type = 'payment'
           AND ($2::uuid IS NULL OR card_id = $2)
           AND ($3::uuid IS NULL OR debt_id = $3)
         ORDER BY date DESC, created_at DESC`,
        [userId, cardId ?? null, debtId ?? null],
      );
      return rows.map(toMovement);
    },

    /**
     * Cierra la sesión `sessionId` llenando `revoked_at` (S4-02). Devuelve
     * `true` solo si estaba abierta: dos renovaciones a la vez con el
     * mismo refreshToken no pueden ganar las dos.
     */
    async revokeSession(sessionId) {
      const { rowCount } = await query(
        'UPDATE sessions SET revoked_at = now() WHERE id = $1 AND revoked_at IS NULL',
        [sessionId],
      );
      return rowCount === 1;
    },

    /**
     * Concede a `accountantId` acceso a las finanzas de `userId` (S3-06,
     * S4-05). Si la pareja ya tiene un permiso vigente lo devuelve sin
     * crear otro (índice único parcial `accountant_access_active_key`).
     * Devuelve `{ grant, created }`. Los roles los revisa el servicio.
     */
    async createGrant({ userId, accountantId }) {
      const { rows } = await query(
        `INSERT INTO accountant_access (user_id, accountant_id)
         VALUES ($1, $2)
         ON CONFLICT (user_id, accountant_id) WHERE revoked_at IS NULL
         DO NOTHING
         RETURNING ${GRANT_COLUMNS}`,
        [userId, accountantId],
      );
      if (rows.length > 0) return { grant: toGrant(rows[0]), created: true };
      const existing = await query(
        `SELECT ${GRANT_COLUMNS} FROM accountant_access
         WHERE user_id = $1 AND accountant_id = $2 AND revoked_at IS NULL`,
        [userId, accountantId],
      );
      return { grant: toGrant(existing.rows[0]), created: false };
    },

    /** Permisos vigentes que dio `userId`, del más antiguo al más nuevo. */
    async listActiveGrantsByUser(userId) {
      const { rows } = await query(
        `SELECT ${GRANT_COLUMNS} FROM accountant_access
         WHERE user_id = $1 AND revoked_at IS NULL
         ORDER BY granted_at, id`,
        [userId],
      );
      return rows.map(toGrant);
    },

    /**
     * Permisos vigentes que recibió `accountantId` (S4-06), del más
     * antiguo al más nuevo. Es la lista de clientes del contador y usa el
     * índice parcial `accountant_access_accountant_idx`.
     */
    async listActiveGrantsByAccountant(accountantId) {
      const { rows } = await query(
        `SELECT ${GRANT_COLUMNS} FROM accountant_access
         WHERE accountant_id = $1 AND revoked_at IS NULL
         ORDER BY granted_at, id`,
        [accountantId],
      );
      return rows.map(toGrant);
    },

    /** Permiso vigente entre `userId` y `accountantId`, o `null`. */
    async findActiveGrant({ userId, accountantId }) {
      try {
        const { rows } = await query(
          `SELECT ${GRANT_COLUMNS} FROM accountant_access
           WHERE user_id = $1 AND accountant_id = $2 AND revoked_at IS NULL`,
          [userId, accountantId],
        );
        return rows.length === 0 ? null : toGrant(rows[0]);
      } catch (err) {
        if (err.code === INVALID_TEXT) return null;
        throw err;
      }
    },

    /**
     * Revoca el permiso `grantId` solo si es de `userId` y sigue vigente.
     * Devuelve `true` si lo revocó. No borra nada: llena `revoked_at`.
     */
    async revokeGrant({ grantId, userId }) {
      try {
        const { rowCount } = await query(
          `UPDATE accountant_access SET revoked_at = now()
           WHERE id = $1 AND user_id = $2 AND revoked_at IS NULL`,
          [grantId, userId],
        );
        return rowCount === 1;
      } catch (err) {
        if (err.code === INVALID_TEXT) return false;
        throw err;
      }
    },

    /**
     * Guarda el código de recuperación de `userId` (S4-19) y borra los
     * anteriores en la misma sentencia. Solo recibe el hash del código.
     */
    async createPasswordReset({ userId, codeHash, expiresAt }) {
      const { rows } = await query(
        `WITH previous AS (DELETE FROM password_resets WHERE user_id = $1)
         INSERT INTO password_resets (user_id, code_hash, expires_at)
         VALUES ($1, $2, $3)
         RETURNING ${RESET_COLUMNS}`,
        [userId, codeHash, expiresAt],
      );
      return toReset(rows[0]);
    },

    /** Código de recuperación más reciente de `userId`, o `null`. */
    async findLatestPasswordReset(userId) {
      const { rows } = await query(
        `SELECT ${RESET_COLUMNS} FROM password_resets
         WHERE user_id = $1 ORDER BY created_at DESC LIMIT 1`,
        [userId],
      );
      return rows.length === 0 ? null : toReset(rows[0]);
    },

    /**
     * Suma un intento fallido al código `resetId` si sigue sin usar y
     * tiene menos de 5. Devuelve los intentos, o `null` si no lo sumó.
     */
    async recordPasswordResetFailure(resetId) {
      const { rows } = await query(
        `UPDATE password_resets SET attempts = attempts + 1
         WHERE id = $1 AND used_at IS NULL AND attempts < 5
         RETURNING attempts`,
        [resetId],
      );
      return rows.length === 0 ? null : rows[0].attempts;
    },

    /**
     * Cambia la contraseña con el código `resetId` (S4-19) en una sola
     * transacción: marca el código usado, guarda `passwordHash` y llena
     * `revoked_at` en todas las sesiones abiertas de `userId`. Devuelve
     * `false`, sin cambiar nada, si el código ya se usó.
     */
    async completePasswordReset({ resetId, userId, passwordHash }) {
      let client;
      try {
        client = await pool.connect();
      } catch (err) {
        if (isUnavailable(err)) throw unavailable();
        throw err;
      }
      try {
        await client.query('BEGIN');
        const used = await client.query(
          `UPDATE password_resets SET used_at = now()
           WHERE id = $1 AND user_id = $2 AND used_at IS NULL
           RETURNING id`,
          [resetId, userId],
        );
        if (used.rows.length === 0) {
          await client.query('ROLLBACK');
          return false;
        }
        await client.query(
          'UPDATE users SET password_hash = $1, updated_at = now() WHERE id = $2',
          [passwordHash, userId],
        );
        await client.query(
          'UPDATE sessions SET revoked_at = now() WHERE user_id = $1 AND revoked_at IS NULL',
          [userId],
        );
        await client.query('COMMIT');
        return true;
      } catch (err) {
        await client.query('ROLLBACK').catch(() => {});
        if (isUnavailable(err)) throw unavailable();
        throw err;
      } finally {
        client.release();
      }
    },

    /** Todos los permisos de `userId`, incluidos los revocados (historial). */
    async listGrantsByUser(userId) {
      const { rows } = await query(
        `SELECT ${GRANT_COLUMNS} FROM accountant_access
         WHERE user_id = $1
         ORDER BY granted_at, id`,
        [userId],
      );
      return rows.map(toGrant);
    },

    /** Cierra las conexiones (pruebas y apagado del servidor). */
    close() {
      return pool.end();
    },
  };
}

module.exports = { POOL_OPTIONS, createPgStore, isUnavailable };
