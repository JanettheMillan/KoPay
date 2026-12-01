# Contrato de la API: registro, inicio de sesión y errores

**Tarjeta:** S3-13 · [#61](https://github.com/JanettheMillan/KoPay/issues/61). **Historias:** HU-30 (crear cuenta) y HU-31 (iniciar sesión).
**Base:** [arquitectura.md](arquitectura.md), sección 6, y [navegacion-usuario-contador.md](navegacion-usuario-contador.md), sección 2.

Este documento fija lo que la API Node.js recibe y responde en el registro y el inicio de sesión, y la forma de **todos** los errores de la API. Node (S3-07, S3-08, S3-09, S4-01, S4-02, S4-19) lo implementa y Flutter (S3-10, S3-11, S3-12, S4-07, S4-08, S4-20) lo consume. Si una tarjeta necesita cambiarlo, el cambio se hace primero aquí, en un PR propio, y se avisa a ambos lados.

La forma de los errores (sección 2) ya está implementada en `backend/src/errors.js` y `backend/src/middleware/errors.js`. Todas las rutas de la sección 3 ya existen, salvo la anulación de pagos de §3.16.1, definida en #211 y pendiente de implementar; la tarjeta que creó cada una está en su título y en la sección 4. El recorrido de S4-14 ([revision-contrato-s4-14.md](revision-contrato-s4-14.md)) comprobó que lo que responden coincide con este documento.

## 1. Reglas generales

- Todas las rutas están bajo `/api`. Las de cuenta y sesión, bajo `/api/auth`.
- El cuerpo de petición y de respuesta es JSON (`Content-Type: application/json`), en UTF-8. Un cuerpo de más de 100 kB responde `413`.
- Los nombres de campo van en inglés y `camelCase`. Los mensajes para la persona (`error` y `fields`) van en español.
- Las fechas son texto ISO 8601 en UTC, por ejemplo `2026-11-26T18:30:00.000Z`.
- Los `id` son texto UUID, por ejemplo `"3f8c2a1e-9b4d-4c6a-8e2f-1a2b3c4d5e6f"` (PostgreSQL `gen_random_uuid()`, ver [base-de-datos.md](base-de-datos.md)). Flutter los trata como texto opaco.
- El correo se guarda y se compara **sin espacios al inicio o al final y en minúsculas**. `Ana@Mail.com` y `ana@mail.com` son la misma cuenta.
- La contraseña **nunca** aparece en una respuesta, en un mensaje de error ni en la consola del servidor. Tampoco su hash.
- Las rutas que requieren sesión reciben el token en el encabezado `Authorization: Bearer <accessToken>`.

## 2. Forma de los errores

Cualquier respuesta con estado `4xx` o `5xx` tiene este cuerpo:

```json
{
  "error": "Revisa los datos marcados",
  "code": "VALIDATION_FAILED",
  "fields": {
    "email": "Escribe un correo válido",
    "password": "La contraseña debe tener al menos 8 caracteres"
  }
}
```

| Campo | Siempre | Uso |
| :--- | :---: | :--- |
| `error` | Sí | Mensaje en español que Flutter puede mostrar tal cual. No incluye datos internos ni valores enviados. |
| `code` | Sí | Código estable de la tabla de abajo. **Flutter decide con `code`, nunca comparando el texto de `error`.** |
| `fields` | Solo en `VALIDATION_FAILED` | Un mensaje por campo inválido. Flutter lo muestra debajo de cada campo. |

### Códigos

| Estado | `code` | Cuándo | Qué hace Flutter |
| :---: | :--- | :--- | :--- |
| 400 | `VALIDATION_FAILED` | Falta un campo o no cumple las reglas. | Marca los campos de `fields`. |
| 400 | `INVALID_JSON` | El cuerpo no es JSON válido. | Muestra `error`; es un error de la app, no de la persona. |
| 401 | `INVALID_CREDENTIALS` | Correo o contraseña incorrectos en el login. | Muestra `error` arriba del formulario y limpia la contraseña. |
| 401 | `UNAUTHENTICATED` | Falta el token, no es válido o ya expiró. | Borra la sesión guardada y abre Iniciar sesión. |
| 403 | `FORBIDDEN` | La sesión es válida pero el rol o el permiso no alcanzan (S3-14). | Muestra `error`. En la vista de contador, el aviso de acceso retirado. |
| 404 | `NOT_FOUND` | La ruta o el registro no existe para esa cuenta. | Muestra `error`. |
| 409 | `EMAIL_TAKEN` | Ya hay una cuenta con ese correo. | Marca el campo correo con `error`. |
| 409 | `VERSION_CONFLICT` | El registro cambió en otro dispositivo después de que la app lo leyó (envía una `version` vieja). | Recarga el registro y avisa; no sobrescribe. |
| 413 | `PAYLOAD_TOO_LARGE` | El cuerpo pasa de 100 kB. | Muestra `error`. |
| 429 | `TOO_MANY_ATTEMPTS` | Código de recuperación con 5 intentos fallidos (sección 3.8), o login con 10 intentos fallidos del mismo correo en 15 minutos (sección 3.2, S4-13). | Muestra `error` y desactiva el botón un momento (en el login, 30 segundos; D-12). En recuperación, regresa a pedir un código nuevo. |
| 500 | `INTERNAL` | Error inesperado del servidor. | Muestra `error` y permite reintentar. |
| 503 | `UNAVAILABLE` | La base de datos u otro servicio no responde. | Muestra `error` y permite reintentar. |

Si la petición no llega al servidor (sin red, tiempo agotado o respuesta que no es JSON), Flutter muestra **"No se pudo conectar con KoPay. Revisa tu conexión e inténtalo de nuevo."** y no borra la sesión guardada.

Para crear un error en Node se usa `HttpError`; el manejador arma el cuerpo:

```js
throw new HttpError(400, 'Revisa los datos marcados', {
  fields: { email: 'Escribe un correo válido' },
});
throw new HttpError(401, 'Correo o contraseña incorrectos', {
  code: ERROR_CODES.INVALID_CREDENTIALS,
});
```

## 3. Rutas

### 3.1 `POST /api/auth/register` · Crear cuenta (HU-30, S3-07)

Petición:

```json
{ "name": "Ana López", "email": "ana@mail.com", "password": "kopay2026" }
```

| Campo | Regla | Mensaje en `fields` |
| :--- | :--- | :--- |
| `name` | Obligatorio. Sin espacios al inicio o al final, de 1 a 80 caracteres. | `Escribe tu nombre` / `El nombre puede tener hasta 80 caracteres` |
| `email` | Obligatorio. Formato `texto@dominio.ext`, hasta 254 caracteres. Se guarda en minúsculas. | `Escribe un correo válido` |
| `password` | Obligatorio. De 8 a 72 caracteres, con al menos una letra y un número. No se recorta. | `La contraseña debe tener al menos 8 caracteres` / `La contraseña puede tener hasta 72 caracteres` / `La contraseña debe tener al menos una letra y un número` |

- Un campo que no está en la tabla se ignora. En particular, **`role` se ignora**: toda cuenta creada desde la app es `user`. Las cuentas de contador se crean fuera de la app (S3-14).
- Las validaciones se revisan todas a la vez y `fields` trae todos los campos con problema, no solo el primero.
- Flutter aplica las mismas reglas antes de enviar (S3-10), pero la API es la que decide.

Respuesta `201 Created`:

```json
{
  "user": {
    "id": "3f8c2a1e-9b4d-4c6a-8e2f-1a2b3c4d5e6f",
    "name": "Ana López",
    "email": "ana@mail.com",
    "role": "user",
    "createdAt": "2026-11-26T18:30:00.000Z"
  }
}
```

El registro **no abre sesión**: Flutter regresa a Iniciar sesión con el correo ya escrito, como en el diagrama de la navegación.

Errores: `400 VALIDATION_FAILED`, `409 EMAIL_TAKEN` (`"Ya existe una cuenta con ese correo"`), `500`, `503`.

### 3.2 `POST /api/auth/login` · Iniciar sesión (HU-31, S3-09)

Petición:

```json
{ "email": "ana@mail.com", "password": "kopay2026" }
```

- `email` y `password` son obligatorios. Si falta alguno, `400 VALIDATION_FAILED` con `fields`. Aquí **no** se revisan las reglas de longitud del registro.
- Si el correo no existe o la contraseña no coincide, la respuesta es **la misma**: `401 INVALID_CREDENTIALS` con `"Correo o contraseña incorrectos"`. Así no se puede averiguar qué correos tienen cuenta.
- Aunque el correo no exista, el servidor compara la contraseña contra un hash de relleno para que las dos respuestas tarden lo mismo.

Respuesta `200 OK`:

```json
{
  "accessToken": "<texto opaco>",
  "tokenType": "Bearer",
  "expiresIn": 900,
  "user": {
    "id": "3f8c2a1e-9b4d-4c6a-8e2f-1a2b3c4d5e6f",
    "name": "Ana López",
    "email": "ana@mail.com",
    "role": "user",
    "createdAt": "2026-11-26T18:30:00.000Z"
  }
}
```

- `accessToken` es **opaco** para Flutter: lo guarda y lo envía, pero no lo lee. Desde S4-01 es un JWT HS256 (`sub` = id del usuario, `jti`, `iat`, `exp`) firmado con `JWT_SECRET`, y cada uno tiene su fila en `sessions` (solo el hash). La respuesta no cambió.
- `expiresIn` está en segundos.
- `user.role` es `user` o `accountant`. Flutter abre la vista de usuario o la de contador según este valor (HU-37).
- Desde S4-02 la respuesta agrega `refreshToken` (texto opaco) y `refreshExpiresIn` (2592000 segundos, 30 días). Flutter guarda los dos y debe aceptar la respuesta con o sin ellos.

- **Límite de intentos (S4-13):** después de 10 intentos fallidos con el mismo correo en 15 minutos, responde `429 TOO_MANY_ATTEMPTS` con `"Demasiados intentos. Espera unos minutos e inténtalo de nuevo."`, aunque la contraseña sea correcta, hasta que termine la ventana. Cuenta igual si el correo no existe, así que no revela qué correos tienen cuenta. Un login correcto reinicia el contador. Detalle en `docs/revision-seguridad-s4-13.md`.

Errores: `400 VALIDATION_FAILED`, `401 INVALID_CREDENTIALS`, `429 TOO_MANY_ATTEMPTS`, `500`, `503`.

### 3.3 `GET /api/auth/me` · Sesión actual (HU-31, HU-34, S3-09)

Requiere `Authorization: Bearer <accessToken>`. Responde `200 OK` con `{ "user": { … } }`, igual que el login.

Flutter la usa en el Splash (S3-12) para saber si la sesión guardada sigue vigente: `200` abre la vista del rol y `401 UNAUTHENTICATED` abre Iniciar sesión.

Errores: `401 UNAUTHENTICATED`, `500`, `503`.

### 3.4 `POST /api/auth/logout` · Cerrar sesión (HU-33, S4-02)

Requiere `Authorization: Bearer <accessToken>`. Invalida la sesión en el servidor y responde `204 No Content` sin cuerpo. Con un token ya inválido, ya cerrado o sin encabezado también responde `204`: el resultado para la persona es el mismo.

- Cerrar sesión llena `revoked_at` en esa fila de `sessions`: desde ese momento el `accessToken` y el `refreshToken` de esa sesión responden `401 UNAUTHENTICATED`, aunque la firma del JWT todavía no venza.
- Solo se cierra **esa** sesión. Las de otros dispositivos de la misma cuenta siguen abiertas.
- Flutter borra la sesión guardada aunque la petición falle por red: para la persona, la sesión quedó cerrada.

### 3.5 `POST /api/auth/refresh` · Renovar sesión (HU-31, S4-02)

Petición `{ "refreshToken": "<texto opaco>" }`. No requiere `Authorization`: se usa justo cuando el `accessToken` ya venció.

Respuesta `200 OK`, igual que el login (§3.2): `accessToken`, `tokenType`, `expiresIn`, `refreshToken`, `refreshExpiresIn` y `user`, **todos nuevos**.

- **Rotación:** renovar cierra la sesión anterior y abre otra. El `refreshToken` usado y el `accessToken` anterior dejan de servir. Flutter reemplaza los dos tokens guardados.
- Si llegan dos renovaciones a la vez con el mismo `refreshToken`, solo una responde `200`; la otra, `401`.
- El `refreshToken` vence a los 30 días de abrir la sesión. Después hay que iniciar sesión otra vez.
- En la base solo se guarda el hash del `refreshToken` (columna `refresh_token_hash`, migración `004_session_refresh.sql`).

Errores:

| Estado | `code` | Cuándo | Cuerpo |
| :---: | :--- | :--- | :--- |
| 400 | `VALIDATION_FAILED` | Falta `refreshToken` o no es texto. | `fields.refreshToken`: `Falta el refreshToken` |
| 401 | `UNAUTHENTICATED` | No existe, venció, ya se usó, la sesión se cerró (logout o cambio de contraseña) o la cuenta ya no existe. La respuesta es la misma en todos los casos. | `Inicia sesión para continuar` |

### 3.6 `/api/accountants` · Contadores autorizados (HU-38, HU-41, S4-05)

Requiere `Authorization: Bearer <accessToken>` de una cuenta `user`. Las reglas de quién autoriza y cómo se revoca están en [reglas-roles-contador.md](reglas-roles-contador.md), secciones 2 y 4. La cuenta sobre la que se actúa es siempre la de la sesión: un `userId` en el cuerpo se ignora.

| Método y ruta | Éxito | Errores propios |
| :--- | :--- | :--- |
| `GET /api/accountants` | `200 { "grants": [{ "id", "accountant": { "id", "name", "email" }, "grantedAt" }] }`, solo vigentes, del más antiguo al más nuevo | — |
| `POST /api/accountants` `{ "accountantEmail": "carla@conta.mx" }` | `201 { "grant" }`. Si ya había un permiso vigente con ese contador, `200` con el mismo permiso y no se crea otro. | `400 VALIDATION_FAILED` con `fields.accountantEmail`; `404 NOT_FOUND` "No hay un contador con ese correo" |
| `DELETE /api/accountants/:grantId` | `204` sin cuerpo. Efecto inmediato. | `404 NOT_FOUND` "No encontramos ese permiso" si no existe, no es suyo o ya estaba revocado |

- El correo se recorta y se pasa a minúsculas, igual que en el registro.
- El `404` del `POST` es el mismo si el correo no existe o si es de una cuenta `user`, para no revelar qué correos tienen cuenta.
- Sin sesión, `401 UNAUTHENTICATED`. Con una sesión de `accountant`, `403 FORBIDDEN` "No tienes permiso para esta operación": el contador no puede autorizarse ni revocar.
- Revocar no borra el permiso: llena `revokedAt` y se conserva como historial. Autorizar de nuevo crea un permiso con otro `id`.

### 3.7 `POST /api/auth/recover` · Pedir código de recuperación (HU-32, S4-19)

Mecanismo acordado para la HU-32: un **código de 6 dígitos** enviado por correo, que vence a los **15 minutos**, sirve **una sola vez** y admite **5 intentos**. No requiere sesión.

Petición:

```json
{ "email": "ana@mail.com" }
```

| Campo | Regla | Mensaje en `fields` |
| :--- | :--- | :--- |
| `email` | Obligatorio. Mismo formato y normalización que en el registro. | `Escribe un correo válido` |

Respuesta `200 OK`, **la misma exista o no una cuenta con ese correo**:

```json
{ "message": "Si el correo tiene una cuenta, te enviamos un código. Vence en 15 minutos." }
```

- Si la cuenta existe, el servidor genera el código, guarda solo su hash y lo envía por correo. Si no existe, no hace nada más. La respuesta no espera al envío, para que las dos tarden lo mismo.
- Pedir un código nuevo invalida el anterior de esa cuenta, aunque no haya vencido.
- **Un correo por minuto por cuenta.** Si a esa cuenta ya se le envió un código hace menos de 60 segundos, la respuesta es la misma `200`, pero no se genera código nuevo ni se envía correo, y el anterior sigue valiendo. No se responde `429`, para no revelar que la cuenta existe.
- El código nunca aparece en una respuesta. En `development` y `test` el correo no se envía de verdad: el código sale en la consola del servidor. En `production` nunca sale en la consola.
- Si el correo no se puede enviar, la respuesta sigue siendo `200` con el mismo cuerpo. El servidor registra la falla sin el correo ni el código.
- Las cuentas `accountant` también pueden recuperar su acceso.

Errores: `400 VALIDATION_FAILED`, `500`, `503`.

### 3.8 `POST /api/auth/reset` · Cambiar la contraseña con el código (HU-32, S4-19)

Petición:

```json
{ "email": "ana@mail.com", "code": "048213", "password": "nueva2026" }
```

| Campo | Regla | Mensaje en `fields` |
| :--- | :--- | :--- |
| `email` | Obligatorio. Mismo formato y normalización que en el registro. | `Escribe un correo válido` |
| `code` | Obligatorio. Texto de exactamente 6 dígitos; los ceros a la izquierda cuentan. | `Escribe el código de 6 dígitos` |
| `password` | La contraseña nueva. Mismas reglas que en el registro (sección 3.1). | Los mismos mensajes del registro |

Respuesta `204 No Content`, sin cuerpo. **No abre sesión**: Flutter regresa a Iniciar sesión con el correo ya escrito.

Al cambiar la contraseña:

- Se guarda el hash de la contraseña nueva (S3-08); la anterior deja de servir.
- El código queda usado y no sirve otra vez.
- **Se cierran todas las sesiones de la cuenta**: se llena `revoked_at` en `sessions`, así que un token anterior responde `401 UNAUTHENTICATED` en `GET /api/auth/me`.

Errores:

| Estado | `code` | Cuándo | `error` / `fields` |
| :---: | :--- | :--- | :--- |
| 400 | `VALIDATION_FAILED` | Algún campo no cumple su regla. Se revisan todos a la vez. | `fields` con un mensaje por campo |
| 400 | `VALIDATION_FAILED` | El código no coincide, ya venció, ya se usó, se pidió uno más nuevo o el correo no tiene cuenta. La respuesta es la misma en todos los casos. | `fields.code`: `El código no es válido o ya venció` |
| 429 | `TOO_MANY_ATTEMPTS` | El código ya tuvo 5 intentos fallidos. Queda invalidado aunque después se envíe el correcto. | `Demasiados intentos. Pide un código nuevo.` |

- Cada intento con un código incorrecto cuenta, aunque la contraseña nueva no cumpla las reglas. Si solo fallan las reglas de los campos, el intento no cuenta.
- El quinto intento fallido responde `400`; desde el sexto, `429`, hasta que se pide un código nuevo con `POST /api/auth/recover`.

### 3.9 Correo de recuperación y configuración (S4-19)

- Se envía con `nodemailer`, autorizado solo para S4-19.
- En `development` y `test` se usa `jsonTransport`: no sale ningún correo real y las pruebas no necesitan red.
- En `production` se usan `SMTP_HOST`, `SMTP_PORT`, `SMTP_USER`, `SMTP_PASS` y `MAIL_FROM`, definidas en `backend/.env`. Si falta alguna, el servicio no arranca y dice cuál falta, como con `DATABASE_URL` (S3-02). Los valores reales se comparten solo por privado y nunca se suben al repositorio.
- El correo dice el código, que vence en 15 minutos y que, si la persona no lo pidió, puede ignorarlo. No incluye la contraseña ni enlaces con datos de la cuenta.
- Los códigos se guardan en una tabla propia, con el hash del código, el vencimiento, los intentos y la fecha de uso, en una migración nueva de S4-19.

### 3.10 `/api/clients` · Consultas del contador (HU-39, HU-40, HU-42, S4-06)

Requiere `Authorization: Bearer <accessToken>` de una cuenta `accountant`. Cada petición pasa por los tres pasos de [reglas-roles-contador.md](reglas-roles-contador.md), sección 5: sesión (`401`), rol y solo lectura (`403`) y, en las rutas de una persona, permiso vigente (`403`).

| Método y ruta | Éxito | Errores propios |
| :--- | :--- | :--- |
| `GET /api/clients` | `200 { "clients": [{ "id", "name", "email", "grantedAt" }] }`, solo personas con permiso vigente, del permiso más antiguo al más nuevo | — |
| `GET /api/clients/:userId` | `200 { "client": { "id", "name", "email", "grantedAt" } }` | `403 FORBIDDEN` "No tienes acceso a los datos de esta persona" |
| `GET /api/clients/:userId/summary?month=AAAA-MM` | `200 { "month", "income", "expenses", "payments", "balance" }` | `400 VALIDATION_FAILED` con `fields.month`; `403` |
| `GET /api/clients/:userId/movements?month=AAAA-MM` | `200 { "movements": [ … ], "incomes": [ … ] }`, cada lista del más reciente al más antiguo, con la forma de §3.12 y §3.13 | `400 VALIDATION_FAILED` con `fields.month`; `403` |

- El `403` de `:userId` es el mismo si la persona no autorizó a este contador, si revocó, si no existe o si el id está mal formado (ROL-08).
- El permiso se consulta en cada petición: tras revocar, la siguiente consulta ya responde `403` y la persona sale de la lista.
- Cualquier `POST`, `PUT`, `PATCH` o `DELETE` bajo `/api/clients` responde `403` con el mismo mensaje (HU-42).
- Una cuenta `user` recibe `403` en todas estas rutas.
- **Resumen y movimientos (S5-03):** van detrás del mismo guardia y leen solo los datos de `:userId` en ese mes (UTC). `month` es obligatorio; sin él o con otro formato, `400` con `fields.month` "Escribe el mes como AAAA-MM". El `403` se revisa antes que el mes.
- El resumen sigue la regla de Inicio (HU-09): `income` suma los ingresos y las entradas positivas; `expenses`, los movimientos negativos que no son pagos; `payments`, los pagos (`type: "payment"`) aparte, para no contarlos dos veces; y `balance = income − expenses − payments`. Se suma en centavos.

### 3.11 `GET /api/exchange-rates` · Tipo de cambio (HU-35, S5-06)

Requiere `Authorization: Bearer <accessToken>` de cualquier rol (`user` o `accountant`). No lleva cuerpo ni parámetros.

Devuelve el **tipo de cambio FIX USD/MXN** que publica Banxico (serie SF43718 del SIE). Respuesta `200 OK`:

```json
{ "base": "USD", "quote": "MXN", "rate": 17.2345, "date": "2026-11-25", "source": "Banxico FIX" }
```

| Campo | Tipo | Valor |
| :--- | :--- | :--- |
| `base` | texto | Siempre `"USD"`. |
| `quote` | texto | Siempre `"MXN"`. |
| `rate` | número | Pesos por dólar, tal como lo publica Banxico (hasta 4 decimales). |
| `date` | texto | Día del FIX, `AAAA-MM-DD`. En fin de semana o festivo es el **último publicado**, así que puede ser anterior a hoy. |
| `source` | texto | Siempre `"Banxico FIX"`. Flutter lo muestra como fuente. |

- El servidor guarda la respuesta **una hora** en memoria: el FIX cambia una vez al día y Banxico limita las consultas por token. Dentro de esa hora todas las cuentas reciben el mismo valor sin consultar a Banxico.
- Es **informativo**: no convierte ni guarda montos de la persona.
- Flutter debe mostrar la fecha junto al valor (por ejemplo, "FIX del 25 nov 2026") y, con `503`, un aviso sin bloquear el resto de la pantalla.

Errores:

| Estado | `code` | Cuándo | `error` |
| :---: | :--- | :--- | :--- |
| 401 | `UNAUTHENTICATED` | Sin sesión o con un token inválido o expirado. No se consulta a Banxico. | `Inicia sesión para continuar` |
| 503 | `UNAVAILABLE` | Banxico no respondió en 5 segundos, respondió con error, rechazó el token del servidor, llegó al límite de consultas o mandó una respuesta sin un dato válido. También si el servidor no tiene `BANXICO_TOKEN` (solo posible en `development` y `test`). | `El tipo de cambio no está disponible. Inténtalo más tarde.` |

- El `503` no dice la causa. El servidor anota solo el motivo en la consola (por ejemplo, "Banxico respondió 400" con un token inválido), nunca el token.
- Un fallo no se guarda en caché: la siguiente petición vuelve a intentar.
- `BANXICO_TOKEN` va en `backend/.env` y es obligatorio en `production` (64 caracteres hexadecimales). Cada integrante saca su propio token; no se comparte ni se sube.

### 3.12 `/api/movements` · Movimientos (HU-01, HU-05, HU-06, HU-07, HU-08, S5-01)

Requiere `Authorization: Bearer <accessToken>` de una cuenta `user`. Pasa por la protección de S4-03: sin sesión `401`, con una cuenta `accountant` `403`, y el dueño **siempre** es la cuenta de la sesión. Un `userId` en el cuerpo o en la consulta se ignora.

Un movimiento en las respuestas:

```json
{
  "id": "b1c2…", "amount": -150.5, "description": "Súper", "category": "Comida",
  "date": "2026-11-26T00:00:00.000Z", "note": null, "type": "regular",
  "cardId": null, "debtId": null, "version": 1,
  "createdAt": "2026-11-26T18:30:00.000Z", "updatedAt": "2026-11-26T18:30:00.000Z"
}
```

| Método y ruta | Éxito | Errores propios |
| :--- | :--- | :--- |
| `GET /api/movements` | `200 { "movements": [ … ] }`, del más reciente al más antiguo. `?month=AAAA-MM` filtra por mes (UTC). | `400` con `fields.month` si el mes no es `AAAA-MM` |
| `GET /api/movements/:id` | `200 { "movement" }` | `404 NOT_FOUND` "No encontramos ese registro" si no existe **o es de otra cuenta** (la misma respuesta) |
| `POST /api/movements` | `201 { "movement" }`, con `type: "regular"` y `version: 1` | `400 VALIDATION_FAILED` con `fields` |
| `PUT /api/movements/:id` | `200 { "movement" }` con la `version` aumentada en 1 | `400`, `404`, `409 VERSION_CONFLICT` |
| `DELETE /api/movements/:id` | `204` sin cuerpo | `404`; `400` con `fields.type` si es un pago |

Campos de `POST` y `PUT` (se revisan todos a la vez, igual que en la app):

| Campo | Regla | Mensaje en `fields` |
| :--- | :--- | :--- |
| `amount` | Número distinto de cero, con máximo dos decimales y valor absoluto hasta 999,999,999.99. **Con signo:** negativo = gasto, positivo = entrada (HU-03). | `Escribe un monto` / `Escribe un monto válido, por ejemplo 150.50` / `El monto no puede ser cero` / `El monto es demasiado grande` / `Usa máximo dos decimales` |
| `description` | Obligatoria, de 1 a 60 caracteres sin espacios a los lados. | `Escribe una descripción` / `La descripción puede tener hasta 60 caracteres` |
| `category` | Obligatoria, de 1 a 30 caracteres. | `Elige una categoría` / `La categoría puede tener hasta 30 caracteres` |
| `date` | `AAAA-MM-DD` (se guarda a las 00:00 UTC) o fecha y hora ISO 8601. Una fecha imposible como `2026-02-30` se rechaza (D-03). | `Escribe una fecha válida (AAAA-MM-DD)` |
| `note` | Opcional, hasta 140 caracteres. Vacía se guarda como `null`. | `La nota puede tener hasta 140 caracteres` |
| `version` | Solo en `PUT`, opcional: la versión que la app leyó. Si ya no es la guardada, `409 VERSION_CONFLICT` sin cambiar nada (sincronización, HU-36). | `La versión debe ser un número entero mayor que cero` |

- Los campos `id`, `userId`, `cardId`, `debtId`, `createdAt` y `updatedAt` que mande la app se ignoran.
- **Pagos:** los movimientos `type: "payment"` aparecen en `GET`, pero se registran desde su tarjeta o deuda (§3.16), para que el saldo no quede desfasado (S2-15). Un `POST` con `type: "payment"`, o un `PUT` o `DELETE` sobre un pago, responde `400` con `fields.type`: `Los pagos se registran desde su tarjeta o deuda`. Para anular un pago y devolver el saldo se usa `DELETE /api/cards/:id/payments/:paymentId` o `DELETE /api/debts/:id/payments/:paymentId` (§3.16.1, #211); nunca se borra el pago por `/api/movements`.
- El `409` se responde también si dos `PUT` llegan a la vez: solo uno gana.

### 3.13 `/api/incomes` · Ingresos (HU-02, HU-09, S5-02)

Mismas reglas de sesión, dueño y respuestas que `/api/movements` (§3.12): sin sesión `401`, con una cuenta `accountant` `403`, el dueño siempre es la cuenta de la sesión y un ingreso de otra cuenta responde `404` igual que uno que no existe.

Un ingreso en las respuestas:

```json
{
  "id": "c3d4…", "name": "Nómina", "amount": 12500, "date": "2026-11-15T00:00:00.000Z",
  "note": null, "version": 1,
  "createdAt": "2026-11-26T18:30:00.000Z", "updatedAt": "2026-11-26T18:30:00.000Z"
}
```

| Método y ruta | Éxito | Errores propios |
| :--- | :--- | :--- |
| `GET /api/incomes` | `200 { "incomes": [ … ] }`, del más reciente al más antiguo. `?month=AAAA-MM` filtra por mes (UTC). | `400` con `fields.month` si el mes no es `AAAA-MM` |
| `GET /api/incomes/:id` | `200 { "income" }` | `404 NOT_FOUND` si no existe o es de otra cuenta |
| `POST /api/incomes` | `201 { "income" }` con `version: 1` | `400 VALIDATION_FAILED` con `fields` |
| `PUT /api/incomes/:id` | `200 { "income" }` con la `version` aumentada en 1 | `400`, `404`, `409 VERSION_CONFLICT` |
| `DELETE /api/incomes/:id` | `204` sin cuerpo | `404` |

Campos de `POST` y `PUT` (se revisan todos a la vez, igual que en la app):

| Campo | Regla | Mensaje en `fields` |
| :--- | :--- | :--- |
| `amount` | Número **mayor que cero**, con máximo dos decimales y hasta 999,999,999.99. Un ingreso no lleva signo. | `Escribe un monto` / `Escribe un monto válido, por ejemplo 150.50` / `El monto debe ser mayor que cero` / `El monto es demasiado grande` / `Usa máximo dos decimales` |
| `name` | Obligatorio, de 1 a 60 caracteres sin espacios a los lados. | `Escribe el nombre del ingreso` / `El nombre puede tener hasta 60 caracteres` |
| `date` | Igual que en §3.12. | `Escribe una fecha válida (AAAA-MM-DD)` |
| `note` | Opcional, hasta 140 caracteres. Vacía se guarda como `null`. | `La nota puede tener hasta 140 caracteres` |
| `version` | Solo en `PUT`, opcional. Igual que en §3.12. | `La versión debe ser un número entero mayor que cero` |

- Los campos `id`, `userId`, `category`, `createdAt` y `updatedAt` que mande la app se ignoran. En la app, un ingreso se muestra en Movimientos con la categoría "Ingreso" (`Income.toMovement`), pero esa categoría no se guarda.
- "Ingresos del mes" en Inicio (HU-09) es la suma de `GET /api/incomes?month=AAAA-MM`. Crear, editar la fecha o borrar un ingreso cambia esa consulta en la siguiente lectura.

### 3.14 `/api/cards` · Tarjetas (HU-13, HU-14, HU-15, S5-04)

Mismas reglas de sesión, dueño y respuestas que `/api/movements` (§3.12): sin sesión `401`, con una cuenta `accountant` `403`, el dueño siempre es la cuenta de la sesión y una tarjeta de otra cuenta responde `404` igual que una que no existe.

Una tarjeta en las respuestas:

```json
{
  "id": "d5e6…", "name": "Oro", "bank": "BBVA", "creditLimit": 20000, "usedBalance": 4500.5,
  "available": 15499.5, "cutDay": 5, "paymentDay": 25, "minimumPayment": 900, "version": 1,
  "createdAt": "2026-11-27T18:30:00.000Z", "updatedAt": "2026-11-27T18:30:00.000Z"
}
```

`available` es el crédito disponible: `creditLimit − usedBalance`, con mínimo 0, igual que `CardModel.available`. La API lo calcula en cada respuesta y no se guarda (HU-13, HU-14).

| Método y ruta | Éxito | Errores propios |
| :--- | :--- | :--- |
| `GET /api/cards` | `200 { "cards": [ … ] }`, en el orden en que se registraron (como la app) | — |
| `GET /api/cards/:id` | `200 { "card" }` | `404 NOT_FOUND` si no existe o es de otra cuenta |
| `POST /api/cards` | `201 { "card" }` con `version: 1` | `400 VALIDATION_FAILED` con `fields` |
| `PUT /api/cards/:id` | `200 { "card" }` con la `version` aumentada en 1 y `available` recalculado | `400`, `404`, `409 VERSION_CONFLICT` |
| `DELETE /api/cards/:id` | `204` sin cuerpo. Sus pagos siguen en `/api/movements` con `cardId: null` (S2-15) | `404` |

Campos de `POST` y `PUT`, revisados todos a la vez, con las reglas de `Validators.checkCard` en la app:

| Campo | Regla | Mensaje en `fields` |
| :--- | :--- | :--- |
| `name` | Obligatorio, de 1 a 40 caracteres sin espacios a los lados. | `Escribe el nombre de la tarjeta` / `El nombre puede tener hasta 40 caracteres` |
| `bank` | Obligatorio, de 1 a 40 caracteres. | `Escribe el banco` / `El banco puede tener hasta 40 caracteres` |
| `creditLimit` | Número **mayor que cero**, con máximo dos decimales y hasta 999,999,999.99. | `Escribe un monto` / `Escribe un monto válido, por ejemplo 150.50` / `El monto debe ser mayor que cero` / `El monto es demasiado grande` / `Usa máximo dos decimales` |
| `usedBalance` | Opcional: si no llega, vale 0. Número de 0 en adelante, con las mismas reglas de decimales y máximo. Puede pasar del límite; entonces `available` es 0. | `El monto no puede ser negativo` y los demás de `creditLimit` |
| `minimumPayment` | Opcional (0). Mismas reglas que `usedBalance`. | Igual que `usedBalance` |
| `cutDay`, `paymentDay` | Entero de 1 a 31. | `Elige un día entre 1 y 31` |
| `version` | Solo en `PUT`, opcional. Igual que en §3.12. | `La versión debe ser un número entero mayor que cero` |

- Los campos `id`, `userId`, `available`, `createdAt` y `updatedAt` que mande la app se ignoran.
- Editar la tarjeta puede cambiar `usedBalance` (HU-14). Los pagos que lo bajan se registran desde la tarjeta (§3.16).

### 3.15 `/api/debts` · Deudas (HU-19, HU-21, S5-04)

Mismas reglas de sesión, dueño y respuestas que §3.14.

Una deuda en las respuestas:

```json
{
  "id": "e7f8…", "name": "Préstamo auto", "monthlyPayment": 3500, "remainingBalance": 42000,
  "dueDate": "2026-12-10T00:00:00.000Z", "status": "pending", "version": 1,
  "createdAt": "2026-11-27T18:30:00.000Z", "updatedAt": "2026-11-27T18:30:00.000Z"
}
```

`status` lo pone la API según el saldo, igual que `DebtProvider`: `remainingBalance` en 0 es `"paid"` y cualquier otro saldo es `"pending"` (HU-21). El `status` que mande la app se ignora, y la tabla no permite que queden desfasados.

| Método y ruta | Éxito | Errores propios |
| :--- | :--- | :--- |
| `GET /api/debts` | `200 { "debts": [ … ] }`, de la que vence antes a la que vence después (como la app) | — |
| `GET /api/debts/:id` | `200 { "debt" }` | `404 NOT_FOUND` si no existe o es de otra cuenta |
| `POST /api/debts` | `201 { "debt" }` con `version: 1` | `400 VALIDATION_FAILED` con `fields` |
| `PUT /api/debts/:id` | `200 { "debt" }` con la `version` aumentada en 1 y el `status` recalculado | `400`, `404`, `409 VERSION_CONFLICT` |
| `DELETE /api/debts/:id` | `204` sin cuerpo. Sus pagos siguen en `/api/movements` con `debtId: null` (S2-15) | `404` |

Campos de `POST` y `PUT`, con las reglas de `Validators.checkDebt`:

| Campo | Regla | Mensaje en `fields` |
| :--- | :--- | :--- |
| `name` | Obligatorio, de 1 a 40 caracteres sin espacios a los lados. | `Escribe el nombre de la deuda` / `El nombre puede tener hasta 40 caracteres` |
| `monthlyPayment` | Obligatorio. Número de 0 en adelante, con máximo dos decimales y hasta 999,999,999.99. | `Escribe un monto` / `Escribe un monto válido, por ejemplo 150.50` / `El monto no puede ser negativo` / `El monto es demasiado grande` / `Usa máximo dos decimales` |
| `remainingBalance` | Igual que `monthlyPayment`. 0 deja la deuda pagada. | Igual que `monthlyPayment` |
| `dueDate` | Igual que `date` en §3.12. | `Escribe una fecha válida (AAAA-MM-DD)` |
| `version` | Solo en `PUT`, opcional. Igual que en §3.12. | `La versión debe ser un número entero mayor que cero` |

- Los campos `id`, `userId`, `status`, `createdAt` y `updatedAt` que mande la app se ignoran.
- Los pagos que bajan `remainingBalance` están en §3.16 y los próximos vencimientos (HU-20, HU-23) en §3.17.

### 3.16 `/api/cards/:id/payments` y `/api/debts/:id/payments` · Pagos (HU-16, HU-17, HU-20, HU-21, HU-22, S5-05, D-10, #211)

Mismas reglas de sesión y dueño que §3.14. Una tarjeta o deuda de otra cuenta, o que no existe, responde `404 NOT_FOUND`, aunque los datos del pago también vengan mal.

Un pago es un movimiento `type: "payment"` (§3.12) ligado a su tarjeta o deuda, con el importe **negativo**, `description` "Pago <nombre>" y `category` "Pago", igual que `DatabaseHelper.insertCardPayment` en la app. El pago, el descuento del saldo y el aumento de `version` de la tarjeta o deuda ocurren en **una sola transacción**: si algo falla, no cambia nada. Dos pagos a la vez no pueden pasar del saldo.

| Método y ruta | Éxito | Errores propios |
| :--- | :--- | :--- |
| `POST /api/cards/:id/payments` | `201 { "payment", "card" }`: el pago y la tarjeta con `usedBalance` descontado, `available` recalculado y la `version` aumentada en 1 | `400` con `fields`; `404` |
| `GET /api/cards/:id/payments` | `200 { "payments": [ … ] }`, del más reciente al más antiguo | `404` |
| `POST /api/debts/:id/payments` | `201 { "payment", "debt" }`: la deuda con `remainingBalance` descontado; si llega a 0, `status: "paid"` (HU-21) | `400` con `fields`; `404` |
| `GET /api/debts/:id/payments` | `200 { "payments": [ … ] }` | `404` |
| `DELETE /api/cards/:id/payments/:paymentId` | `200 { "card" }`: el pago se borra y su importe vuelve al `usedBalance`; `available`, `version` y `updatedAt` se recalculan | `404` |
| `DELETE /api/debts/:id/payments/:paymentId` | `200 { "debt" }`: el pago se borra y su importe vuelve al `remainingBalance`; el `status` se recalcula | `404` |

Campos del `POST`, con las reglas de `Validators.checkCardPayment` y `checkDebtPayment`:

| Campo | Regla | Mensaje en `fields` |
| :--- | :--- | :--- |
| `amount` | Número **mayor que cero**, con máximo dos decimales. En una tarjeta, no mayor que `usedBalance` (HU-17); en una deuda, no mayor que `remainingBalance` (HU-22). Se compara en centavos. | `Escribe un monto` / `Escribe un monto válido, por ejemplo 150.50` / `El monto debe ser mayor que cero` / `Usa máximo dos decimales` / `El pago no puede ser mayor que el saldo usado` / `El pago no puede ser mayor que el saldo restante` |
| `date` | Igual que en §3.12. | `Escribe una fecha válida (AAAA-MM-DD)` |
| `note` | Opcional, hasta 140 caracteres. | `La nota puede tener hasta 140 caracteres` |

- El pago sube la `version` de la tarjeta o deuda, así que un `PUT` con la versión anterior responde `409 VERSION_CONFLICT` (HU-36).
- Un pago no se edita ni se borra desde `/api/movements` (§3.12). Para anularlo y devolver el saldo se usa `DELETE /api/cards/:id/payments/:paymentId` o `DELETE /api/debts/:id/payments/:paymentId` (§3.16.1).
- Al borrar la tarjeta o deuda, sus pagos siguen en `/api/movements` con `cardId` o `debtId` en `null` (§3.14).

#### 3.16.1 Anulación de un pago (HU-16, HU-20, HU-21, D-10, #211)

La anulación es la operación inversa de registrar un pago: borra el movimiento `type: "payment"` y devuelve su importe al saldo en **una sola transacción**. La decisión se define en [#211](https://github.com/JanettheMillan/KoPay/issues/211) y se implementa en una tarjeta de seguimiento; la app ya anula pagos locales (D-10) y avisa cuando el pago está guardado en la cuenta.

Reglas:

- Mismas reglas de sesión y dueño que §3.14. Sin sesión `401`; una cuenta `accountant` `403`; una tarjeta, deuda o pago de otra cuenta, o que no existe, responde `404 NOT_FOUND` con la misma respuesta.
- El pago debe existir, ser `type: "payment"` y estar ligado a **esa** tarjeta o deuda. Un `paymentId` que no es un pago, o que pertenece a otra tarjeta o deuda, responde `404`. Un pago cuyo origen se borró (`cardId` o `debtId` en `null`, §3.14 y §3.15) no se anula por esta ruta.
- El importe que se devuelve es el valor absoluto del pago, comparado en centavos como al registrarlo (D-06). La tarjeta recupera `usedBalance`; la deuda recupera `remainingBalance` y, si vuelve a ser mayor que cero, pasa de `"paid"` a `"pending"` (HU-21).
- La operación es atómica: si falla el borrado del movimiento o la devolución del saldo, no cambia nada. Si dos anulaciones del mismo pago llegan a la vez, una responde `200` y la otra `404`.
- La `version` de la tarjeta o deuda sube en 1, igual que al registrar un pago; un `PUT` posterior con la versión anterior responde `409 VERSION_CONFLICT` (§3.14 y §3.15).
- El pago deja de aparecer en `GET /api/cards/:id/payments`, `GET /api/debts/:id/payments`, `GET /api/movements` y `GET /api/upcoming`; el saldo y los próximos vencimientos se recalculan con lo que queda.
- **Sin conexión:** la anulación se hace en línea y no se encola. Sin red, la app muestra un error y no cambia el teléfono; al recuperar la conexión se reintenta o se resincroniza con `GET`. Un pago que todavía no se subió a la API se anula localmente, como en D-10.
- Reintentar un `DELETE` que ya se aplicó responde `404`; la app lo interpreta como "ya está anulado" y resincroniza, sin descontar ni devolver dos veces.
- La app no borra ni edita un pago desde `/api/movements` (§3.12); para anularlo usa solo esta ruta.

### 3.17 `GET /api/upcoming` · Próximos vencimientos (HU-18, HU-23, S5-05)

Mismas reglas de sesión y dueño que §3.14. Devuelve `200 { "upcoming": [ … ] }` con los compromisos de las tarjetas y deudas de la cuenta. Usa la misma regla que `computeUpcoming` en `lib/utils/upcoming_payments.dart`, así la app muestra lo mismo con datos locales o remotos.

```json
{
  "kind": "card", "sourceId": "d5e6…", "name": "Oro", "dueDate": "2026-12-10", "daysLeft": 9,
  "amount": 800, "paidAmount": 500, "isPaid": false, "isUrgent": false, "paymentIds": ["b1c2…"]
}
```

| Campo | Qué es |
| :--- | :--- |
| `kind`, `sourceId`, `name` | `"card"` o `"debt"`, su `id` y su nombre. |
| `dueDate`, `daysLeft` | Vencimiento del periodo vigente (`AAAA-MM-DD`) y días que faltan; 0 si vence hoy. **Tarjeta:** el próximo `paymentDay` a partir de hoy; si el de este mes ya pasó, el del mes siguiente; si el mes no tiene ese día, el último día del mes. **Deuda:** su `dueDate`. |
| `amount` | Lo que corresponde pagar. **Tarjeta:** `minimumPayment`, o `usedBalance` si es menor o si no hay mínimo. **Deuda:** `monthlyPayment`, o `remainingBalance` si es menor. |
| `paidAmount`, `paymentIds` | Suma e ids de los pagos de esa tarjeta o deuda en el periodo vigente: del día siguiente al vencimiento anterior (un mes antes) hasta el vencimiento. |
| `isPaid` | Hay pagos en el periodo y suman al menos `amount`. |
| `isUrgent` | No está cubierto y faltan 5 días o menos (`UpcomingPayment.urgentDays`). |

- No aparecen las tarjetas sin saldo usado, ni las deudas pagadas o ya vencidas.
- Orden: de menos a más días restantes; el mismo día, primero los pendientes y luego por nombre.
- `?today=AAAA-MM-DD` es opcional: es el día de hoy del teléfono, para que la cuenta de días coincida con su zona horaria. Sin él, se usa el día UTC del servidor. Con otro formato responde `400` con `fields.today`.

## 4. Resumen de rutas

| Método y ruta | Sesión | Tarjeta | Éxito | Errores propios |
| :--- | :---: | :--- | :--- | :--- |
| `POST /api/auth/register` | No | S3-07 | `201 { user }` | `VALIDATION_FAILED`, `EMAIL_TAKEN` |
| `POST /api/auth/login` | No | S3-09 | `200 { accessToken, tokenType, expiresIn, user }` | `VALIDATION_FAILED`, `INVALID_CREDENTIALS` |
| `GET /api/auth/me` | Sí | S3-09 | `200 { user }` | `UNAUTHENTICATED` |
| `POST /api/auth/logout` | Sí | S4-02 | `204` | — |
| `POST /api/auth/refresh` | No | S4-02 | `200` igual que login, con tokens nuevos | `VALIDATION_FAILED`, `UNAUTHENTICATED` |
| `GET /api/accountants` | Sí, `user` | S4-05 | `200 { grants }` | `FORBIDDEN` |
| `POST /api/accountants` | Sí, `user` | S4-05 | `201 { grant }` o `200` si ya estaba vigente | `VALIDATION_FAILED`, `NOT_FOUND`, `FORBIDDEN` |
| `DELETE /api/accountants/:grantId` | Sí, `user` | S4-05 | `204` | `NOT_FOUND`, `FORBIDDEN` |
| `POST /api/auth/recover` | No | S4-19 | `200 { message }`, igual exista o no la cuenta | `VALIDATION_FAILED` |
| `POST /api/auth/reset` | No | S4-19 | `204` y cierra todas las sesiones | `VALIDATION_FAILED`, `TOO_MANY_ATTEMPTS` |
| `GET /api/clients` | Sí, `accountant` | S4-06 | `200 { clients }` | `FORBIDDEN` |
| `GET /api/clients/:userId` | Sí, `accountant` con permiso | S4-06 | `200 { client }` | `FORBIDDEN` |
| `GET /api/clients/:userId/summary` y `/movements` `?month=AAAA-MM` | Sí, `accountant` con permiso | S5-03 | `200 { month, income, expenses, payments, balance }` y `200 { movements, incomes }` | `VALIDATION_FAILED`, `FORBIDDEN` |
| `GET`, `POST /api/movements` y `GET`, `PUT`, `DELETE /api/movements/:id` | Sí, `user` | S5-01 | `200`/`201 { movement(s) }`, `204` al borrar | `VALIDATION_FAILED`, `NOT_FOUND`, `VERSION_CONFLICT`, `FORBIDDEN` |
| `GET`, `POST /api/incomes` y `GET`, `PUT`, `DELETE /api/incomes/:id` | Sí, `user` | S5-02 | `200`/`201 { income(s) }`, `204` al borrar | `VALIDATION_FAILED`, `NOT_FOUND`, `VERSION_CONFLICT`, `FORBIDDEN` |
| `GET`, `POST /api/cards` y `GET`, `PUT`, `DELETE /api/cards/:id` | Sí, `user` | S5-04 | `200`/`201 { card(s) }` con `available`, `204` al borrar | `VALIDATION_FAILED`, `NOT_FOUND`, `VERSION_CONFLICT`, `FORBIDDEN` |
| `GET`, `POST /api/debts` y `GET`, `PUT`, `DELETE /api/debts/:id` | Sí, `user` | S5-04 | `200`/`201 { debt(s) }` con `status`, `204` al borrar | `VALIDATION_FAILED`, `NOT_FOUND`, `VERSION_CONFLICT`, `FORBIDDEN` |
| `GET`, `POST /api/cards/:id/payments` y `/api/debts/:id/payments` | Sí, `user` | S5-05 | `200 { payments }`; `201 { payment, card }` o `{ payment, debt }` | `VALIDATION_FAILED`, `NOT_FOUND`, `FORBIDDEN` |
| `DELETE /api/cards/:id/payments/:paymentId` y `/api/debts/:id/payments/:paymentId` | Sí, `user` | #211 (por implementar) | `200 { card }` o `{ debt }` con el saldo devuelto y la `version` aumentada | `NOT_FOUND`, `FORBIDDEN` |
| `GET /api/upcoming` `?today=AAAA-MM-DD` | Sí, `user` | S5-05 | `200 { upcoming }` | `VALIDATION_FAILED`, `FORBIDDEN` |
| `GET /api/exchange-rates` | Sí, cualquier rol | S5-06 | `200 { base, quote, rate, date, source }` | `UNAVAILABLE` |

## 5. Casos de prueba del contrato

Los casos CON-01 a CON-04 ya se ejecutan en `backend/test/contract.test.js`, CON-05 a CON-09 en `backend/test/register.test.js`, CON-10 en `backend/test/credentials.test.js` CON-11 a CON-14 en `backend/test/login.test.js`, CON-16 y CON-29 a CON-34 en `backend/test/session-refresh.test.js` y CON-17 a CON-26 y CON-28 en `backend/test/recovery.test.js`. Los demás los automatiza la tarjeta que crea cada ruta, con el mismo identificador en el nombre de la prueba, y QA los toma en S3-16 y S3-18.

| Caso | Historia | Tarjeta | Qué se envía | Resultado esperado |
| :--- | :--- | :--- | :--- | :--- |
| CON-01 | HU-30 | S3-13 | Ruta inexistente, JSON mal formado, cuerpo de más de 100 kB, error inesperado | `{ error, code }` con `NOT_FOUND`, `INVALID_JSON`, `PAYLOAD_TOO_LARGE` e `INTERNAL`; sin detalles internos |
| CON-02 | HU-30 | S3-13 | `HttpError` con y sin `fields` | `fields` solo aparece cuando se envía |
| CON-03 | HU-30 | S3-13 | `HttpError` sin `code` | Código por defecto según el estado |
| CON-04 | HU-30 | S3-13 | Tabla de códigos de este documento | Coincide con `ERROR_CODES` en Node |
| CON-05 | HU-30 | S3-07 | Registro válido | `201`, `role: "user"`, sin `password` en la respuesta |
| CON-06 | HU-30 | S3-07 | Registro con `role: "accountant"` | `201` con `role: "user"` |
| CON-07 | HU-30 | S3-07 | Nombre vacío, correo inválido y contraseña de 7 caracteres a la vez | `400 VALIDATION_FAILED` con los tres campos en `fields` |
| CON-08 | HU-30 | S3-07 | Contraseña de 8 sin números y otra de 73 | `400` con el mensaje de cada regla |
| CON-09 | HU-30 | S3-07 | Mismo correo con mayúsculas y espacios | `409 EMAIL_TAKEN` |
| CON-10 | HU-30 | S3-08 | Revisar la base después de un registro | La contraseña no está en texto plano |
| CON-11 | HU-31 | S3-09 | Login con credenciales correctas | `200` con `accessToken`, `tokenType`, `expiresIn` y `user` |
| CON-12 | HU-31 | S3-09 | Login con correo inexistente y con contraseña incorrecta | Las dos `401 INVALID_CREDENTIALS` con el mismo cuerpo |
| CON-13 | HU-31 | S3-09 | Login sin `password` | `400 VALIDATION_FAILED` con `fields.password` |
| CON-14 | HU-31 | S3-09 | `GET /api/auth/me` con token válido, sin token y con token alterado | `200`, `401`, `401` |
| CON-15 | HU-31 | S3-10, S3-11 | Respuestas `400`, `401`, `409` y sin red en Flutter | Cada una muestra el mensaje de la tabla y ningún dato privado |
| CON-16 | HU-33 | S4-02 | Logout y luego `GET /api/auth/me` con el mismo token | `204` y después `401` |
| CON-17 | HU-32 | S4-19 | `recover` con un correo que tiene cuenta y con uno que no | Las dos `200` con el mismo cuerpo; solo se envía correo a la cuenta que existe |
| CON-18 | HU-32 | S4-19 | `recover` sin correo o con un correo mal formado | `400 VALIDATION_FAILED` con `fields.email` |
| CON-19 | HU-32 | S4-19 | `reset` con el código correcto y luego login con la contraseña nueva y con la anterior | `204`; login nuevo `200`, login anterior `401 INVALID_CREDENTIALS` |
| CON-20 | HU-32, HU-34 | S4-19 | `GET /api/auth/me` con un token abierto antes del `reset` | `401 UNAUTHENTICATED`: todas las sesiones quedaron cerradas |
| CON-21 | HU-32 | S4-19 | El mismo código dos veces | El segundo `400` con `fields.code` |
| CON-22 | HU-32 | S4-19 | El código correcto 15 minutos después de pedirlo | `400` con `fields.code` |
| CON-23 | HU-32 | S4-19 | 5 códigos incorrectos y después el correcto | Los cinco `400`; el sexto `429 TOO_MANY_ATTEMPTS` y la contraseña no cambia |
| CON-24 | HU-32 | S4-19 | Pedir dos códigos y usar el primero | `400` con `fields.code`; el segundo sí funciona |
| CON-25 | HU-32 | S4-19 | `reset` con correo sin cuenta, y con código `12a4` y contraseña de 7 caracteres | El primero `400` igual que un código incorrecto; el segundo `400` con `fields.code` y `fields.password` |
| CON-26 | HU-32 | S4-19 | Revisar respuestas, base y consola después de `recover` y `reset` | El código y la contraseña no aparecen en respuestas; en la base solo hay hashes; en `production` el código no sale en la consola |
| CON-27 | HU-32 | S4-20 | Respuestas `200`, `204`, `400`, `429` y sin red en las pantallas de recuperación de Flutter | Cada una muestra el mensaje de la tabla y ningún dato privado |
| CON-28 | HU-32 | S4-19 | `recover` dos veces en menos de un minuto para la misma cuenta, y otra vez pasado el minuto | Las tres `200` con el mismo cuerpo; solo se envían dos correos; el primer código sigue valiendo hasta que llega el segundo |
| CON-29 | HU-33 | S4-02 | `logout` sin token, con uno inválido y dos veces con el mismo | Todas `204` |
| CON-30 | HU-33 | S4-02 | Dos sesiones de la misma cuenta y `logout` en una | La otra sigue respondiendo `200` en `/me` |
| CON-31 | HU-31 | S4-02 | `refresh` con un `refreshToken` válido | `200` con la forma del login y tokens nuevos que sirven en `/me` |
| CON-32 | HU-31, HU-34 | S4-02 | El mismo `refreshToken` dos veces | La segunda `401`; el `accessToken` anterior también `401` |
| CON-33 | HU-31 | S4-02 | `refresh` sin campo, con uno que no existe, de una sesión cerrada y vencido (30 días) | `400` con `fields.refreshToken`; los demás `401 UNAUTHENTICATED` |
| CON-34 | HU-34 | S4-02 | Dos `refresh` a la vez con el mismo `refreshToken` | Uno `200` y otro `401` |

## 6. Revisión

El criterio de la tarjeta pide que Flutter y Node revisen el contrato. El PR de S3-13 tiene como revisores a Francisco (Node, S3-07 a S3-09) y Janetthe (Flutter, S3-10 a S3-12). Sus observaciones se atienden en este documento antes de que empiecen esas tarjetas.
