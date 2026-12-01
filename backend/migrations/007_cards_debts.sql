-- S5-04 · Tarjetas y deudas de cada cuenta en la API (HU-13 a HU-15, HU-19, HU-21).
-- Reglas en docs/base-de-datos.md §3 y docs/contrato-api-acceso.md §3.14 y §3.15.
-- Una migración aplicada no se edita.

-- Mismas columnas que `cards` de SQLite (arquitectura.md §5), más el dueño,
-- la versión y las fechas de cambio para la sincronización (HU-36), igual
-- que `movements` (005) e `incomes` (006). El crédito disponible
-- (límite − usado, mínimo 0) se calcula; no se guarda.
CREATE TABLE cards (
  id               uuid          PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id          uuid          NOT NULL REFERENCES users (id) ON DELETE CASCADE,
  name             text          NOT NULL,
  bank             text          NOT NULL,
  credit_limit     numeric(14,2) NOT NULL,
  used_balance     numeric(14,2) NOT NULL DEFAULT 0,
  cut_day          smallint      NOT NULL,
  payment_day      smallint      NOT NULL,
  minimum_payment  numeric(14,2) NOT NULL DEFAULT 0,
  version          integer       NOT NULL DEFAULT 1,
  created_at       timestamptz   NOT NULL DEFAULT now(),
  updated_at       timestamptz   NOT NULL DEFAULT now(),

  CONSTRAINT cards_name_check
    CHECK (name = btrim(name) AND char_length(name) BETWEEN 1 AND 40),
  CONSTRAINT cards_bank_check
    CHECK (bank = btrim(bank) AND char_length(bank) BETWEEN 1 AND 40),
  -- Igual que la app (`Validators.checkCard`): el límite es mayor que cero.
  CONSTRAINT cards_credit_limit_check
    CHECK (credit_limit > 0 AND credit_limit <= 999999999.99),
  CONSTRAINT cards_used_balance_check
    CHECK (used_balance >= 0 AND used_balance <= 999999999.99),
  CONSTRAINT cards_minimum_payment_check
    CHECK (minimum_payment >= 0 AND minimum_payment <= 999999999.99),
  CONSTRAINT cards_days_check
    CHECK (cut_day BETWEEN 1 AND 31 AND payment_day BETWEEN 1 AND 31),
  CONSTRAINT cards_version_check CHECK (version >= 1)
);

-- "Las tarjetas de esta cuenta, en el orden en que se registraron" (HU-13).
CREATE INDEX cards_user_created_idx ON cards (user_id, created_at);

-- Mismas columnas que `debts` de SQLite. El estado lo decide la API, como
-- `DebtProvider` en la app: saldo cero es `paid` y cualquier otro saldo
-- es `pending` (HU-21). La restricción impide que queden desfasados.
CREATE TABLE debts (
  id                 uuid          PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id            uuid          NOT NULL REFERENCES users (id) ON DELETE CASCADE,
  name               text          NOT NULL,
  monthly_payment    numeric(14,2) NOT NULL,
  remaining_balance  numeric(14,2) NOT NULL,
  due_date           timestamptz   NOT NULL,
  status             text          NOT NULL DEFAULT 'pending',
  version            integer       NOT NULL DEFAULT 1,
  created_at         timestamptz   NOT NULL DEFAULT now(),
  updated_at         timestamptz   NOT NULL DEFAULT now(),

  CONSTRAINT debts_name_check
    CHECK (name = btrim(name) AND char_length(name) BETWEEN 1 AND 40),
  CONSTRAINT debts_monthly_payment_check
    CHECK (monthly_payment >= 0 AND monthly_payment <= 999999999.99),
  CONSTRAINT debts_remaining_balance_check
    CHECK (remaining_balance >= 0 AND remaining_balance <= 999999999.99),
  CONSTRAINT debts_status_check
    CHECK (status IN ('pending', 'paid')
           AND (status = 'paid') = (remaining_balance = 0)),
  CONSTRAINT debts_version_check CHECK (version >= 1)
);

-- "Las deudas de esta cuenta por fecha de vencimiento" (HU-19, HU-23).
CREATE INDEX debts_user_due_idx ON debts (user_id, due_date);

-- Llaves foráneas que dejó pendientes 005. Borrar una tarjeta o deuda
-- conserva sus pagos en movimientos y solo los desliga (S2-15).
ALTER TABLE movements
  ADD CONSTRAINT movements_card_id_fkey
    FOREIGN KEY (card_id) REFERENCES cards (id) ON DELETE SET NULL,
  ADD CONSTRAINT movements_debt_id_fkey
    FOREIGN KEY (debt_id) REFERENCES debts (id) ON DELETE SET NULL;
