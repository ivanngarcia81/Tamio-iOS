# Plaid · comprobar los libros contra el banco

> ## Para seguir en un chat nuevo (28-sep-2026, noche)
>
> Entrar con: «revisa el repo de Tamio-iOS, rama `plaid` (worktree `~/Desktop/Tamio-plaid`), lee
> `docs/PLAID.md` y sigamos con la fase 4».
>
> - **Dónde está todo:** Tamio-iOS rama `plaid` en `~/Desktop/Tamio-plaid` (plan, migraciones,
>   pruebas, encargo de diseño). Tamio-app rama `plaid` en `~/Desktop/Tamio-app-plaid` (la función
>   `banco`). Ninguna de las dos está empujada. `mac-target` no se tocó.
> - **Hecho:** fases 0–3. Migraciones `20260928b` y `20260929` aplicadas; función `banco` v4
>   desplegada y probada en sandbox, con los avisos de Plaid verificados.
> - **Pendiente de desplegar:** el cambio 502→401 para un `kid` falso (ya en el código).
> - **Decidido por Iván:** solo el administrador conecta; cuentas de cheques, ahorro y tarjeta;
>   sin «corte / pago mínimo / vence» en la tarjeta.
> - **Siguiente, fase 4 (emparejamiento):** antes, que Iván decida **qué es el saldo de los libros
>   de cada cuenta de banco** (lo pide Reportes). Además: tercer tipo de pareja (línea ↔ línea, el
>   pago de la tarjeta), normalizar `metodo_pago`, tarjeta asignada a un método de pago.
> - **Para probar:** sesión de `ig07644+prueba@gmail.com` (administrador de la Iglesia de prueba).
>   Su contraseña la puso Iván por SQL el 28-sep y NO está en el repo. Conexión de sandbox
>   `24c0a272-f1aa-4606-9bf6-3c8ac6514ac9` activa a propósito para la fase 4.
> - **Desplegar:** Iván no puede pegar en el SQL Editor desde Safari; `apply_migration` y
>   `deploy_edge_function` del MCP pasaron cuando él lo pidió. Al desplegar la función, `verify_jwt`
>   va en `false`.
> - **Diseño:** el zip bueno es `~/Downloads/ipad plaid-handoff.zip`. iPad completo; al Mac y al
>   iPhone les faltan pantallas (lista en «El handoff de diseño»).

Escrito el **28 de septiembre de 2026**, en la rama `plaid` (sacada de `main` en `c987864`,
worktree en `~/Desktop/Tamio-plaid`). Es el plan para revisarlo **antes** de escribir código.

## Qué es, en una frase

Tamio ya apunta cada ingreso, cada gasto y cada depósito. Plaid trae lo que **de verdad** entró y
salió de la cuenta de la iglesia, y Tamio empareja las dos listas. Lo que no empareja es lo que le
interesa al tesorero y al auditor:

- **En el banco y no en Tamio:** una comisión, un cargo automático o un gasto que nadie apuntó.
- **En Tamio y no en el banco:** un corte que no se depositó, o un cheque que no se cobró.

**No es un presupuesto.** Tamio no tiene presupuesto (`Reporte.swift:68`) y esto no lo necesita. El
presupuesto es otra función y va aparte.

## Lo que hay que saber antes

- **Solo Estados Unidos.** Plaid cubre EE. UU., Canadá y parte de Europa, no México. La función
  queda detrás de un interruptor apagado. **`iglesias.pais` no sirve para decidir** quién la ve:
  el 28-sep estaba vacío en 3 de 5 iglesias. Probablemente se decida por `moneda = 'USD'`, o
  preguntando al conectar. México, si llega, es otro proveedor (Belvo) con su propio plan.
- **El efectivo no llega al banco sobre por sobre.** Llega un depósito con la suma de un corte. Por
  eso el emparejamiento tiene dos formas (ver «Cómo se empareja»).
- **El dinero de Tamio va en céntimos** (`ACUERDO-CON-EL-WEB.md` §1: `$1,200.00` → `120000`).
  **Plaid manda dólares en decimal y con el signo al revés:** positivo = sale dinero. Hay que
  convertir en un solo sitio, en el servidor, y probarlo.
- **La llave del banco (`access_token`) nunca sale del servidor.** Ningún aparato la ve, ni el
  administrador. Vive en una tabla que la API no expone, y solo las funciones con `service_role`
  la leen.
- **Nada de esto va a Apple** hasta que esté completo y probado con un banco real.

## Qué hace Iván (el primer día)

1. Abrir cuenta en `dashboard.plaid.com` y sacar las llaves de **sandbox** (`client_id` y `secret`).
2. **Pedir el acceso a producción ese mismo día.** Es lo que tarda: piden datos del negocio, para
   qué se usa y un cuestionario de seguridad. Producto: **Transactions** (y Balance, si sale
   aparte).
3. Guardar las llaves como secretos de las funciones en Supabase (`PLAID_CLIENT_ID`,
   `PLAID_SECRET`, `PLAID_ENV=sandbox`). **Nunca en el repo.**
4. Pegar el SQL de las migraciones y desplegar las funciones, como con `invitar-usuario`: a Claude
   el clasificador le bloquea `apply_migration` y `deploy_edge_function`.
5. Pedir precio: Plaid cobra por cuenta conectada al mes. Hay que ver si cabe en la suscripción de
   tamio.church antes de ofrecerlo a todas las iglesias.

## La base de datos

**Hecho (fase 1, sin aplicar):** `supabase/migrations/20260928b_el_banco_de_la_iglesia.sql` y su
prueba `supabase/pruebas/banco.sql`. Ensayadas juntas contra la base el 28-sep dentro de una
transacción que acaba en error a propósito: **37 de 37 casos ok**, y después se comprobó que no
quedó ni la tabla ni una fila. Cuatro tablas:

### `banco_conexiones` · un banco conectado

Una fila por banco (Plaid lo llama *Item*): `plaid_item_id`, `institucion` («Chase»), `estado`
(`activa`, `pide_login` si el banco pidió volver a entrar, `desconectada`), `error`,
`conectada_por`, `sincronizada_en`. La iglesia la lee y solo la escribe el servidor.

### `banco_llaves` · la llave (privada)

`conexion_uid`, `church_id`, `access_token` y `cursor` (por dónde va `/transactions/sync`).
**Sin política y sin permiso para `anon` y `authenticated`:** ni leer. **Cambio respecto al primer
plan:** la llave iba dentro de `banco_conexiones`, escondida con una función. Separada, no hay
`select` que la traiga por error.

### `banco_cuentas` · las cuentas de ese banco

`uid`, `church_id`, `conexion_uid`, `plaid_account_id`, `nombre` («Checking ••1234»), `mascara`,
`tipo`, `saldo_actual` y `saldo_disponible` (**céntimos**), `saldo_en`, `updated_at`, `deleted`.
Además, **`cuenta_banco_tamio`**: a cuál de las cuentas que ya usa Tamio (`cortes.cuenta_banco`,
`depositos_bancarios.cuenta_banco`) corresponde. La asigna el tesorero una vez.

### `banco_movimientos` · lo que dice el banco

`uid`, `church_id`, `cuenta_uid`, `plaid_transaction_id` (único), `fecha`, `monto` (**céntimos,
con el signo de Tamio: positivo = entra**), `nombre`, `comercio`, `pendiente` (bool),
`updated_at`, `deleted`. **Y el emparejamiento, en la misma fila:**

| columna | |
|---|---|
| `emparejado_tipo` | `deposito`, `movimiento` o vacío |
| `emparejado_uid` | el `uid` de `depositos_bancarios` o de `transactions` |
| `emparejado_por` | `auto` o el nombre de quien lo hizo a mano |
| `ignorado` | bool · «no es de los libros» (un traspaso entre cuentas propias) |

**Quién escribe:** las filas las crea y actualiza **solo el servidor** (`service_role`, desde el
webhook). La app solo puede cambiar las cuatro columnas del emparejamiento, y solo administrador y
tesorero, con permiso **por columna**: tocar otra contesta 42501, no se descarta en silencio. La secretaria lee, como en
el resto de Tesorería.

**La pareja se comprueba en el servidor** (`a2_banco_pareja_valida`): el apunte existe, está vivo,
es de la misma iglesia, va en el mismo sentido del dinero y no está `rechazado`. La línea no puede
estar pendiente. Y un índice único impide emparejar el mismo apunte con dos líneas del banco. El
monto **no** se exige igual, para que el tesorero pueda emparejar un depósito al que el banco le
quitó una comisión: la diferencia la enseña la pantalla.

### Lo que hay que tocar de lo que ya existe

- **Los tres guardas de todas las tablas** (`a0_marcar_updated_at`,
  `a0_solo_lectura_por_suscripcion` y `a1_solo_se_borra_lo_enterrado`) se enchufan a las tablas
  nuevas en la misma migración. Sus migraciones originales se plantaban si contaban otro número
  de tablas, pero ya están aplicadas y no se vuelven a correr; la cobertura de sus pruebas busca,
  no cuenta, y tiene que seguir en 0. Con la suscripción vencida se sigue viendo el banco, pero
  no se empareja (medido: 42501). El webhook sí sigue escribiendo, porque es `service_role`. **A
  decidir:** si se deja de sincronizar a una iglesia vencida para no pagarle a Plaid por ella.
- **`borrar-cuenta`** tiene que llamar a `/item/remove` de Plaid por cada conexión antes de borrar
  la iglesia. Si no, Plaid sigue cobrando por un banco huérfano.
- **El web** (`Tamio-app`) no toca estas tablas y no tiene que cambiar nada. Se le avisa en
  `ACUERDO-CON-EL-WEB.md`.

## La función (Supabase Edge Function)

**Una sola función, `banco`**, en `Tamio-app/supabase/functions/banco/index.ts` (rama `plaid` de
ese repo, worktree en `~/Desktop/Tamio-app-plaid`). **Cambio respecto al primer plan**, que tenía
cinco: se despliega pegándola en el panel y ahí cada función es un archivo suelto que no comparte
código. Hablar con Plaid, guardar cuentas y sincronizar es lo mismo para todas las acciones, así
que van juntas y se elige con `accion`:

| accion | quién | qué hace |
|---|---|---|
| `enlace` | administrador | Pide a Plaid el `link_token` para abrir la ventana. Con `conexion_uid`, el modo «volver a entrar» |
| `conectar` | administrador | Cambia el `public_token` por la llave, guarda banco y cuentas y sincroniza por primera vez |
| `conectar-prueba` | administrador, **solo sandbox** | Lo mismo con un banco falso y sin la ventana: prueba todo el servidor sin app |
| `sincronizar` | administrador, tesorero | `/transactions/sync` desde el `cursor`: altas, cambios y bajas. Una conexión o todas |
| `desconectar` | administrador | `/item/remove`, borra la llave y marca `desconectada`. **Las líneas se quedan** |
| *(webhook)* | Plaid | **Fase 3.** Hoy contesta 200 y no toca nada hasta verificar la firma |

**`verify_jwt` apagado**, como `pago-webhook`, porque Plaid llama sin sesión. Las acciones de la
app validan la sesión con `auth.getUser()` y el rol en `perfiles`. **Conectar pide plan vigente e
iglesia en USD**; sincronizar no, porque es leer. Si la llave no se pudo guardar, la conexión se
quita en Plaid en el acto, para no pagar por un banco huérfano. El cursor avanza solo cuando todo
se guardó. Compilada con `deno check` (sin errores); **sin desplegar ni probar contra Plaid.**

## Cómo se empareja

Lo corre el servidor después de cada sincronización y **solo sugiere lo seguro**. Lo dudoso va a la
bandeja para que el tesorero decida.

**1 · Depósitos (el efectivo).** Una entrada del banco empareja con un `depositos_bancarios` si:
- el monto es **exacto** (en céntimos),
- la fecha del banco cae entre el día del depósito y **5 días después** (el banco tarda en
  asentarlo),
- la cuenta coincide con `cuenta_banco_tamio`,
- y hay **un solo** candidato. Con dos iguales no se adivina: va a la bandeja.

**2 · Movimientos sueltos (transferencia, tarjeta, cheque).** Una fila de `transactions` con
`metodo_pago` que no sea efectivo empareja si:
- el monto es exacto y el sentido es el mismo (ingreso ↔ entra, gasto ↔ sale),
- la fecha está a **±7 días** (los cheques tardan más: **±30**),
- y, si hay más de un candidato, gana el que se parezca en nombre (`beneficiario` o
  `aportante_nombre` contra `nombre`/`comercio`). Si el nombre no desempata, a la bandeja.

**Ojo con `metodo_pago`:** en la base está escrito de muchas maneras (`Cash`, `efectivo`,
`Efectivo`, `Check`, `cheque`, `Cheque`, `Card`, `tarjeta`, `Transfer`, `transferencia`… y
vacío). El emparejamiento lo normaliza antes de decidir; vacío cuenta como «no se sabe» y se
intenta como movimiento suelto.

**3 · Lo que no cuenta.** Los movimientos `pendiente` del banco no se emparejan hasta asentarse.
Los ingresos en efectivo nunca se emparejan uno por uno: los cubre su corte a través del depósito.
`rechazado` no se empareja.

## Las pantallas

Todo en Tesorería, con el diseño de cada aparato. **El Mac, el iPad y el iPhone son apps
distintas**, no copias.

1. **Ajustes → Banco.** Conectar, ver el estado («Chase · actualizado hace 2 h»), asignar cada
   cuenta de Plaid a una cuenta de Tamio, volver a entrar si el banco lo pide, desconectar.
2. **Banco (la bandeja).** Tres listas:
   - **Sin apuntar en Tamio:** lo del banco que no emparejó. Acciones: emparejar con uno
     existente, **crear el movimiento** con los datos del banco ya puestos (pasa por «Por
     revisar»), o «no es de los libros».
   - **Sin llegar al banco:** depósitos y movimientos no efectivo de hace más de 7 días sin
     pareja.
   - **Emparejados:** para revisar y deshacer.
3. **En el detalle de un depósito o movimiento:** una marca «Visto en el banco · 3 oct». Es lo que
   más valor le da a la doble firma de un corte: la segunda persona ya no solo confía en lo
   apuntado.
4. **Reportes:** el saldo del banco junto al saldo de los libros, y la diferencia explicada por lo
   que está en la bandeja.

**Conectar en cada aparato:** en iPhone y iPad, con el SDK oficial de Plaid (`LinkKit`, por Swift
Package Manager). **En el Mac, a comprobar:** el SDK es para iOS. La vía probable es *Hosted Link*,
la ventana de Plaid en el navegador, que avisa al terminar por el webhook. Se prueba en la fase 2
antes de diseñar la pantalla del Mac.

## Las fases

| # | qué | quién | cómo se sabe que está |
|---|---|---|---|
| 0 | Cuenta de Plaid, llaves de sandbox, **solicitud de producción** | Iván | llaves en los secretos de Supabase |
| 1 | Migración de las cuatro tablas + prueba SQL (roles, solo lectura, que `access_token` no se lea) | Claude escribe, Iván pega | **Escrita y ensayada: 37/37.** Falta que Iván la aplique |
| 2 | Función `banco`: enlace, conectar, sincronizar, desconectar | **Desplegada y probada (28-sep)** | ver «Fase 2, probada» abajo |
| 3 | El webhook dentro de `banco`, con verificación de firma; migración `20260929` (`historial`, `saldo_limite`) | **Desplegada y probada (28-sep)** | ver «Fase 3, probada» abajo |
| 4 | Emparejamiento automático | Claude | un usuario de sandbox **a medida** con depósitos que coinciden con los cortes de la iglesia de prueba: tienen que emparejarse solos y los dudosos ir a la bandeja |
| 5 | Pantallas en iPhone, iPad y Mac | Claude | capturas en los tres, como siempre |
| 6 | `borrar-cuenta` y `desconectar` limpian en Plaid | Claude escribe, Iván despliega | la conexión desaparece del panel de Plaid |
| 7 | **Con la aprobación de producción:** llaves de producción y un banco real | Iván y Claude | una iglesia real (o la cuenta de Iván) empareja un mes completo |

Las fases 1 a 6 se hacen enteras en sandbox, **sin esperar a nadie**. Solo la 7 depende de Plaid.

## Fase 2, probada (28-sep, sandbox)

Llamando a la función desplegada con la sesión de `ig07644+prueba@gmail.com` (administrador de la
Iglesia de prueba):

- `enlace` → `link_token` de sandbox: **Plaid acepta las llaves.**
- `conectar-prueba` → First Platypus Bank, 14 cuentas, saldos en céntimos (Checking $110 → `11000`).
  La primera sincronización trajo **0 líneas**: es normal, Plaid tarda en tener el historial. En la
  app hará falta un «trayendo movimientos…», y el webhook de la fase 3 lo resuelve solo.
- `sincronizar` → **194 líneas** de un año (29-sep-2025 a 26-sep-2026), con el signo de Tamio
  (United Airlines `-50000`). Otra vez → 0 nuevas: no duplica.
- La app lee líneas y conexiones; **leer la llave da 42501**, y cambiar un monto también.
- `desconectar` → estado `desconectada`, la llave borrada, cuentas y líneas se quedan. Una
  `conexion_uid` ajena da 404. Sincronizar después no la toca.

**Quedó en la Iglesia de prueba:** una conexión desconectada, 14 cuentas y 194 líneas de sandbox.

**Hallazgo: Plaid trae TODAS las cuentas del banco**, también préstamos, hipotecas, 401k e IRA.
**Decidido por Iván el 28-sep: cheques, ahorro y tarjeta de crédito.** La función lo filtra dos
veces: en la ventana de Plaid (`account_filters`) y al guardar (`CUENTAS_PERMITIDAS`), y salta las
líneas de las cuentas que no se guardan.

## Fase 3, probada (28-sep, sandbox)

Migración `20260929` aplicada (esta vez por Claude con `apply_migration`, a pedido de Iván: en
Safari no se podía pegar en el SQL Editor) y función `banco` v4 desplegada por Claude con
`deploy_edge_function` (`verify_jwt: false`).

- **Avisos falsos:** sin firma → 401; `alg` distinto de ES256 → 401; ES256 con un `kid` que Plaid
  no conoce → 502 (rechazado igual). Corregido en el código a 401; **va en el próximo despliegue.**
- **El camino real:** `conectar-prueba` → **4 cuentas** (el filtro deja cheques, ahorro y las dos
  tarjetas de las 14) y 0 líneas. **Sin llamar a nada más**, en menos de 10 s Plaid avisó, la firma
  se verificó y llegaron **170 líneas**; `historial` = `completo`. Ninguna de cuentas descartadas.
- **Límite de tarjeta:** Credit Card `saldo_limite` 200000 ($2,000), Business 1000000.
- `probar-aviso` → el aviso llegó y sincronizó en 1 s. Registros de la función sin errores.

**La conexión de prueba se dejó activa** (`24c0a272…`) para probar el emparejamiento de la fase 4.

## El handoff de diseño (28-sep)

`~/Downloads/ipad plaid-handoff.zip` (20:17) es el bueno: mandan los archivos `Banco iPhone`,
`Banco iPad`, `Banco Mac` y `Banco`. Los `Tesoreria Plaid …` de los zips anteriores se descartaron.
**El iPad está completo** (A–H). **El Mac y el iPhone, no**: al Mac le faltan «todo cuadra», «sin
banco», deshacer, sin conexión, trayendo movimientos, la tarjeta, lo que ven tesorero y secretaria,
y qué abre ⌘N; al iPhone, la tarjeta y trayendo movimientos.

**Lo que el diseño pide al servidor**, decidido o por decidir:

- **Tarjeta: «Corte», «Pago mínimo» y «vence» NO se implementan** (decidido por Iván el 28-sep).
  Vienen del producto Liabilities de Plaid, que no se contrató. Se quitan del diseño al construirlo;
  no hace falta pedírselo al diseñador.
- **Tarjeta: «Crédito libre»** sí, con Transactions: `balances.limit − balances.current`. Hace
  falta guardar el límite (`banco_cuentas.saldo_limite`, céntimos): **una columna nueva**.
- **Tarjeta: se asigna a un MÉTODO DE PAGO** («Tarjeta de la iglesia»), no a una cuenta de
  depósitos. `cuenta_banco_tamio` guarda uno u otro según `tipo`. Depende de normalizar
  `metodo_pago` (fase 4).
- **Pago de la tarjeta:** dos líneas del banco que se anulan (sale de Checking, entra en la Visa) y
  se emparejan ENTRE SÍ como «no es de los libros». Hoy `emparejado_tipo` solo admite `deposito` y
  `movimiento`: **hace falta un tercer tipo** que apunte a otra línea del banco.
- **Reportes pide el saldo de los LIBROS por cuenta de banco** («Según Tamio» para Cuenta general).
  Tamio lleva un saldo de toda la iglesia, efectivo incluido. **Por decidir en la fase 4:** qué
  cuenta en los libros de cada cuenta (depósitos asignados a ella, menos lo pagado desde ella…).

## Lo que queda por decidir

- **Precio:** si es parte del plan completo o un extra. Depende de lo que cobre Plaid.
- **Iglesias vencidas:** si se deja de sincronizarlas (ver «Lo que hay que tocar»).
- **Cuántos meses hacia atrás** se traen al conectar. Plaid trae hasta 24; para emparejar bastan
  los que tenga Tamio.
- ~~Quién conecta~~ **Decidido (28-sep): solo el administrador.** El tesorero empareja y actualiza,
  pero no conecta ni desconecta.
- ~~Qué cuentas~~ **Decidido (28-sep): cheques, ahorro y tarjeta de crédito.**
- **Privacidad:** la etiqueta de App Store y `privacidad.html` tienen que declarar los datos
  financieros del banco **antes** de la versión que lo lleve.
