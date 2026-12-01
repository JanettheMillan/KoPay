#!/bin/bash
# S4-14 · Recorrido de todas las rutas del contrato (§4) contra la API real.
# Cada línea: caso, estado esperado y `code` esperado; observado; y OK o FALLA.
# Uso, con la API corriendo sobre una base vacía (npm run migrate && npm start):
#   API_URL=http://localhost:3000 PSQL="psql postgres://.../kopay" bash docs/evidencias/s4-14/recorrido-contrato.sh
# PSQL se usa una sola vez, para pasar la cuenta de Carla a `accountant`
# (el registro solo crea cuentas `user`, §3.1).
F=$(mktemp)
B=${API_URL:-http://localhost:3000}/api
H='Content-Type: application/json'
ok=0; bad=0
j(){ curl -s -o "$F" -w "%{http_code}" "$@"; }
v(){ python3 -c 'import json,sys
d=json.load(open(sys.argv[1]))
for k in sys.argv[2].split("."): d=d[int(k)] if k.isdigit() else d[k]
print(d)' "$F" "$1" 2>/dev/null; }
# chk "caso" ESTADO_ESPERADO CODE_ESPERADO(o -) estado_observado
chk(){ local code; code=$(v code); [ -z "$code" ] && code=-
  if [ "$2" = "$4" ] && [ "$3" = "$code" ]; then r=OK; ok=$((ok+1)); else r=FALLA; bad=$((bad+1)); fi
  printf "%-5s %-62s esperado %s %-17s observado %s %s\n" "$r" "$1" "$2" "$3" "$4" "$code"; }
AU(){ echo "Authorization: Bearer $1"; }

echo "## §2 Forma de los errores"
s=$(j $B/no-existe); chk "ruta inexistente" 404 NOT_FOUND $s
s=$(j -X POST $B/auth/login -H "$H" -d '{"email":'); chk "JSON roto" 400 INVALID_JSON $s
python3 -c 'print("{\"name\":\""+"x"*110000+"\"}")' > "$F.big"
s=$(j -X POST $B/auth/register -H "$H" --data-binary @"$F.big"); chk "cuerpo de más de 100 kB" 413 PAYLOAD_TOO_LARGE $s

echo "## §3.1–3.5 Cuenta y sesión"
s=$(j -X POST $B/auth/register -H "$H" -d '{"name":"Ana López","email":"ana.s414@mail.com","password":"kopay2026","role":"accountant"}'); chk "register válido, rol pedido se ignora" 201 - $s
[ "$(v user.role)" = "user" ] && echo "      user.role = user" || { echo "FALLA user.role = $(v user.role)"; bad=$((bad+1)); }
grep -q password "$F" && { echo "FALLA la respuesta trae password"; bad=$((bad+1)); } || echo "      sin password en la respuesta"
s=$(j -X POST $B/auth/register -H "$H" -d '{"name":"Ana","email":" ANA.s414@mail.com ","password":"kopay2026"}'); chk "register correo repetido (mayúsculas y espacios)" 409 EMAIL_TAKEN $s
s=$(j -X POST $B/auth/register -H "$H" -d '{"name":"","email":"x","password":"1"}'); chk "register inválido" 400 VALIDATION_FAILED $s
echo "      fields: $(v fields)"
s=$(j -X POST $B/auth/register -H "$H" -d '{"name":"Carla Conta","email":"carla.s414@conta.mx","password":"kopay2026"}'); chk "register de Carla" 201 - $s
s=$(j -X POST $B/auth/register -H "$H" -d '{"name":"Beto","email":"beto.s414@mail.com","password":"kopay2026"}'); chk "register de Beto (otra cuenta user)" 201 - $s
$PSQL -qc "UPDATE users SET role='accountant' WHERE email='carla.s414@conta.mx'" >/dev/null
s=$(j -X POST $B/auth/login -H "$H" -d '{"email":"ana.s414@mail.com"}'); chk "login sin password" 400 VALIDATION_FAILED $s
s=$(j -X POST $B/auth/login -H "$H" -d '{"email":"ana.s414@mail.com","password":"incorrecta1"}'); chk "login contraseña incorrecta" 401 INVALID_CREDENTIALS $s; A1=$(cat "$F")
s=$(j -X POST $B/auth/login -H "$H" -d '{"email":"nadie.s414@mail.com","password":"incorrecta1"}'); chk "login correo inexistente" 401 INVALID_CREDENTIALS $s
[ "$A1" = "$(cat "$F")" ] && echo "      mismo cuerpo en los dos 401" || { echo "FALLA cuerpos distintos"; bad=$((bad+1)); }
s=$(j -X POST $B/auth/login -H "$H" -d '{"email":"ANA.s414@mail.com","password":"kopay2026"}'); chk "login correcto" 200 - $s
AT=$(v accessToken); RT=$(v refreshToken); echo "      tokenType=$(v tokenType) expiresIn=$(v expiresIn)"
s=$(j -X POST $B/auth/login -H "$H" -d '{"email":"carla.s414@conta.mx","password":"kopay2026"}'); CT=$(v accessToken); chk "login de Carla (accountant)" 200 - $s
s=$(j -X POST $B/auth/login -H "$H" -d '{"email":"beto.s414@mail.com","password":"kopay2026"}'); BT=$(v accessToken); chk "login de Beto" 200 - $s
s=$(j $B/auth/me -H "$(AU $AT)"); chk "me con token" 200 - $s
s=$(j $B/auth/me); chk "me sin token" 401 UNAUTHENTICATED $s
s=$(j $B/auth/me -H "$(AU ${AT}x)"); chk "me con token alterado" 401 UNAUTHENTICATED $s
s=$(j -X POST $B/auth/refresh -H "$H" -d '{}'); chk "refresh sin refreshToken" 400 VALIDATION_FAILED $s
s=$(j -X POST $B/auth/refresh -H "$H" -d '{"refreshToken":"no-existe"}'); chk "refresh inexistente" 401 UNAUTHENTICATED $s
s=$(j -X POST $B/auth/refresh -H "$H" -d "{\"refreshToken\":\"$RT\"}"); chk "refresh válido" 200 - $s; AT2=$(v accessToken)
s=$(j -X POST $B/auth/refresh -H "$H" -d "{\"refreshToken\":\"$RT\"}"); chk "refresh reusado" 401 UNAUTHENTICATED $s
s=$(j $B/auth/me -H "$(AU $AT)"); chk "accessToken anterior al refresh" 401 UNAUTHENTICATED $s
AT=$AT2

echo "## §3.7–3.8 Recuperación"
s=$(j -X POST $B/auth/recover -H "$H" -d '{"email":"ana.s414@mail.com"}'); chk "recover con cuenta" 200 - $s; R1=$(cat "$F")
s=$(j -X POST $B/auth/recover -H "$H" -d '{"email":"nadie.s414@mail.com"}'); chk "recover sin cuenta" 200 - $s
[ "$R1" = "$(cat "$F")" ] && echo "      mismo cuerpo" || { echo "FALLA cuerpos distintos"; bad=$((bad+1)); }
s=$(j -X POST $B/auth/recover -H "$H" -d '{"email":"x"}'); chk "recover correo mal formado" 400 VALIDATION_FAILED $s
s=$(j -X POST $B/auth/reset -H "$H" -d '{"email":"ana.s414@mail.com","code":"12a4","password":"1234567"}'); chk "reset con código y contraseña inválidos" 400 VALIDATION_FAILED $s
echo "      fields: $(v fields)"
for i in 1 2 3 4 5; do j -X POST $B/auth/reset -H "$H" -d '{"email":"ana.s414@mail.com","code":"000000","password":"nueva2026x"}' >/dev/null; done
s=$(j -X POST $B/auth/reset -H "$H" -d '{"email":"ana.s414@mail.com","code":"000000","password":"nueva2026x"}'); chk "reset tras 5 códigos incorrectos" 429 TOO_MANY_ATTEMPTS $s

echo "## §3.6 Contadores autorizados"
s=$(j $B/accountants -H "$(AU $AT)"); chk "listar permisos (vacío)" 200 - $s
s=$(j -X POST $B/accountants -H "$(AU $AT)" -H "$H" -d '{"accountantEmail":"x"}'); chk "autorizar correo mal formado" 400 VALIDATION_FAILED $s
s=$(j -X POST $B/accountants -H "$(AU $AT)" -H "$H" -d '{"accountantEmail":"beto.s414@mail.com"}'); chk "autorizar a una cuenta user" 404 NOT_FOUND $s; N1=$(cat "$F")
s=$(j -X POST $B/accountants -H "$(AU $AT)" -H "$H" -d '{"accountantEmail":"nadie.s414@conta.mx"}'); chk "autorizar correo inexistente" 404 NOT_FOUND $s
[ "$N1" = "$(cat "$F")" ] && echo "      mismo cuerpo" || { echo "FALLA cuerpos distintos"; bad=$((bad+1)); }
s=$(j -X POST $B/accountants -H "$(AU $AT)" -H "$H" -d '{"accountantEmail":" CARLA.s414@conta.mx "}'); chk "autorizar a Carla" 201 - $s; G=$(v grant.id)
s=$(j -X POST $B/accountants -H "$(AU $AT)" -H "$H" -d '{"accountantEmail":"carla.s414@conta.mx"}'); chk "autorizar a Carla otra vez (mismo permiso)" 200 - $s
[ "$(v grant.id)" = "$G" ] && echo "      mismo grant.id" || { echo "FALLA otro grant.id"; bad=$((bad+1)); }
s=$(j $B/accountants -H "$(AU $CT)"); chk "contador lista permisos" 403 FORBIDDEN $s
s=$(j $B/accountants); chk "permisos sin sesión" 401 UNAUTHENTICATED $s

echo "## §3.12–3.13 Movimientos e ingresos"
s=$(j -X POST $B/movements -H "$(AU $AT)" -H "$H" -d '{"amount":-150.5,"description":"Café","category":"Comida","date":"2026-12-01"}'); chk "crear movimiento" 201 - $s; M=$(v movement.id); MV=$(v movement.version)
s=$(j -X POST $B/movements -H "$(AU $AT)" -H "$H" -d '{"amount":"x","description":"","date":"2026-13-40"}'); chk "crear movimiento inválido" 400 VALIDATION_FAILED $s
echo "      fields: $(v fields)"
s=$(j $B/movements -H "$(AU $AT)"); chk "listar movimientos" 200 - $s
s=$(j $B/movements/$M -H "$(AU $BT)"); chk "movimiento de otra cuenta" 404 NOT_FOUND $s
s=$(j -X PUT $B/movements/$M -H "$(AU $AT)" -H "$H" -d "{\"amount\":-160,\"description\":\"Café\",\"category\":\"Comida\",\"date\":\"2026-12-01\",\"version\":$MV}"); chk "editar movimiento con versión vigente" 200 - $s
s=$(j -X PUT $B/movements/$M -H "$(AU $AT)" -H "$H" -d "{\"amount\":-170,\"description\":\"Café\",\"category\":\"Comida\",\"date\":\"2026-12-01\",\"version\":$MV}"); chk "editar movimiento con versión vieja" 409 VERSION_CONFLICT $s
s=$(j $B/movements -H "$(AU $CT)"); chk "contador en /movements" 403 FORBIDDEN $s
s=$(j -X POST $B/incomes -H "$(AU $AT)" -H "$H" -d '{"name":"Nómina","amount":12500,"date":"2026-12-01"}'); chk "crear ingreso" 201 - $s; I=$(v income.id)
s=$(j -X POST $B/incomes -H "$(AU $AT)" -H "$H" -d '{"name":"","amount":-1,"date":"x"}'); chk "crear ingreso inválido" 400 VALIDATION_FAILED $s
s=$(j -X DELETE $B/incomes/$I -H "$(AU $BT)"); chk "borrar ingreso de otra cuenta" 404 NOT_FOUND $s
s=$(j -X POST $B/incomes -H "$(AU $AT)" -H "$H" -d '{"name":"Extra","amount":500,"date":"2026-12-01"}'); I2=$(v income.id)
s=$(j -X DELETE $B/incomes/$I2 -H "$(AU $AT)"); chk "borrar ingreso propio" 204 - $s

echo "## §3.14–3.17 Tarjetas, deudas, pagos y vencimientos"
s=$(j -X POST $B/cards -H "$(AU $AT)" -H "$H" -d '{"name":"Oro","bank":"BBVA","creditLimit":20000,"usedBalance":4500.5,"cutDay":5,"paymentDay":25,"minimumPayment":900}'); chk "crear tarjeta" 201 - $s; C=$(v card.id)
echo "      available=$(v card.available) (20000 − 4500.5)"
s=$(j -X POST $B/cards -H "$(AU $AT)" -H "$H" -d '{"name":"","bank":"","creditLimit":0,"cutDay":0,"paymentDay":32}'); chk "crear tarjeta inválida" 400 VALIDATION_FAILED $s
s=$(j $B/cards/$C -H "$(AU $BT)"); chk "tarjeta de otra cuenta" 404 NOT_FOUND $s
s=$(j -X POST $B/cards/$C/payments -H "$(AU $AT)" -H "$H" -d '{"amount":500,"date":"2026-12-01"}'); chk "pagar tarjeta" 201 - $s
echo "      usedBalance=$(v card.usedBalance) version=$(v card.version)"
s=$(j -X POST $B/cards/$C/payments -H "$(AU $AT)" -H "$H" -d '{"amount":999999,"date":"2026-12-01"}'); chk "pago mayor que el saldo usado" 400 VALIDATION_FAILED $s
echo "      fields: $(v fields)"
s=$(j -X PUT $B/cards/$C -H "$(AU $AT)" -H "$H" -d '{"name":"Oro","bank":"BBVA","creditLimit":20000,"usedBalance":1,"cutDay":5,"paymentDay":25,"version":1}'); chk "editar tarjeta con versión anterior al pago" 409 VERSION_CONFLICT $s
s=$(j -X POST $B/cards/$C/payments -H "$(AU $BT)" -H "$H" -d '{"amount":"x"}'); chk "pagar tarjeta de otra cuenta (datos mal)" 404 NOT_FOUND $s
s=$(j $B/cards/$C/payments -H "$(AU $AT)"); chk "historial de pagos de la tarjeta" 200 - $s
s=$(j -X POST $B/debts -H "$(AU $AT)" -H "$H" -d '{"name":"Préstamo","monthlyPayment":1000,"remainingBalance":1000,"dueDate":"2026-12-10"}'); chk "crear deuda" 201 - $s; D=$(v debt.id)
s=$(j -X POST $B/debts -H "$(AU $AT)" -H "$H" -d '{"name":"","monthlyPayment":-1,"remainingBalance":"x","dueDate":"x"}'); chk "crear deuda inválida" 400 VALIDATION_FAILED $s
s=$(j -X POST $B/debts/$D/payments -H "$(AU $AT)" -H "$H" -d '{"amount":1000,"date":"2026-12-01"}'); chk "liquidar deuda" 201 - $s
echo "      status=$(v debt.status) remainingBalance=$(v debt.remainingBalance)"
s=$(j $B/upcoming?today=2026-12-01 -H "$(AU $AT)"); chk "próximos vencimientos" 200 - $s
echo "      upcoming=$(v upcoming | head -c 160)"
s=$(j "$B/upcoming?today=01-12-2026" -H "$(AU $AT)"); chk "vencimientos con fecha mal formada" 400 VALIDATION_FAILED $s
s=$(j $B/cards -H "$(AU $CT)"); chk "contador en /cards" 403 FORBIDDEN $s
s=$(j $B/upcoming -H "$(AU $CT)"); chk "contador en /upcoming" 403 FORBIDDEN $s

echo "## §3.10 Consultas del contador"
ANA=$(curl -s $B/auth/me -H "$(AU $AT)" | python3 -c 'import json,sys;print(json.load(sys.stdin)["user"]["id"])')
s=$(j $B/clients -H "$(AU $CT)"); chk "contador lista clientes" 200 - $s
echo "      clients=$(v clients | head -c 120)"
s=$(j $B/clients/$ANA -H "$(AU $CT)"); chk "contador ve a Ana" 200 - $s
s=$(j "$B/clients/$ANA/summary?month=2026-12" -H "$(AU $CT)"); chk "resumen de Ana en dic 2026" 200 - $s
echo "      income=$(v income) expenses=$(v expenses) payments=$(v payments) balance=$(v balance)"
s=$(j "$B/clients/$ANA/movements?month=2026-12" -H "$(AU $CT)"); chk "historial de Ana en dic 2026" 200 - $s
s=$(j "$B/clients/$ANA/summary" -H "$(AU $CT)"); chk "resumen sin mes" 400 VALIDATION_FAILED $s
s=$(j -X POST $B/clients/$ANA -H "$(AU $CT)"); chk "contador intenta escribir" 403 FORBIDDEN $s
s=$(j $B/clients -H "$(AU $AT)"); chk "cuenta user en /clients" 403 FORBIDDEN $s
s=$(j -X DELETE $B/accountants/$G -H "$(AU $AT)"); chk "Ana revoca a Carla" 204 - $s
s=$(j -X DELETE $B/accountants/$G -H "$(AU $AT)"); chk "revocar otra vez" 404 NOT_FOUND $s
s=$(j $B/clients/$ANA -H "$(AU $CT)"); chk "contador tras revocar" 403 FORBIDDEN $s
s=$(j $B/clients/no-es-uuid -H "$(AU $CT)"); chk "contador con id mal formado" 403 FORBIDDEN $s

echo "## §3.11 Tipo de cambio"
s=$(j $B/exchange-rates); chk "tipo de cambio sin sesión" 401 UNAUTHENTICATED $s
s=$(j $B/exchange-rates -H "$(AU $CT)")
if [ -n "$BANXICO_TOKEN_SET" ]; then chk "tipo de cambio (contador)" 200 - $s; else chk "tipo de cambio sin BANXICO_TOKEN en el servidor" 503 UNAVAILABLE $s; fi

echo "## §3.4 Cierre de sesión"
s=$(j -X POST $B/auth/logout -H "$(AU $AT)"); chk "logout" 204 - $s
s=$(j $B/auth/me -H "$(AU $AT)"); chk "me tras logout" 401 UNAUTHENTICATED $s
s=$(j -X POST $B/auth/logout); chk "logout sin token" 204 - $s

echo
echo "Resultado: $ok OK, $bad FALLA"
rm -f "$F" "$F.big"
