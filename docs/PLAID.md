# Plaid · comprobar los libros contra el banco

> ## Para seguir en un chat nuevo (8-oct-2026) · FASE 7 EN MARCHA
>
> **25-oct: EL BANCO ESTÁ ENCENDIDO** (migración `20261025_el_banco_se_enciende`, aplicada): todas
> las iglesias en dólares menos New Life Church (la del revisor de Apple, también apagada en
> `docs/demo-revision.sql`), y `banco_habilitado` nace encendido. Hoy eso es una iglesia de verdad
> más: la Pentecostal Del Dios Fiel y Verdadero (cortesía). Plaid cobra por banco conectado al mes.
> **Y las iglesias nacen en dólares** (`20261025b`): la moneda por defecto era `MXN`, y la primera
> iglesia que compró Tamio (Porque de Dios es el Poder, EE. UU.) nació en pesos, sin banco a la
> vista. Pasada a mano a USD con el banco encendido.
>
> Entrar con: «revisa Tamio-iOS, rama `mac-target`, lee el recuadro de `docs/PLAID.md` y sigamos».
>
> **Plaid aprobó producción el 6-oct y el 7-oct se pasó a producción.** La función `banco` está en
> **v17** con `PLAID_ENV=production` y el secreto de Production (los puso Iván; ojo: el 7-oct
> pegó el secreto también en `PLAID_ENV` y la función contestaba «no disponible» — en Supabase ›
> Secrets se ve por la huella: `PLAID_ENV` correcto empieza por `ab8e18ef`). `PLAID_REDIRECT_URI` =
> `https://tamio.church/plaid-oauth`, dada de alta en Plaid.
>
> **El primer banco real: KeyBank, la cuenta personal de Iván, en la «Iglesia de prueba».**
> Checking ••3610 y Savings ••8564, asignadas con «Otro nombre…». Trajo 39 líneas desde el 1-oct.
> Cuatro parejas a mano (una, T-Mobile ↔ un gasto de prueba de Office Depot, con $4 de diferencia:
> deshacerla). **Plaid cobra por cada banco conectado al mes**: decidir tras unas dos semanas.
> Las conexiones de sandbox (Iglesia de prueba y «Mi Iglesia») se marcaron desconectadas y sus 548
> líneas y 69 cuentas, borradas (lógico), al pasar a producción.
>
> **Lo que se hizo del 6 al 8-oct** (todo empujado, `mac-target` = `main` = `liquid-glass` = `plaid`):
> - Cuestionario, política de seguridad 1.2 (`docs/SECURITY-POLICY.md`, PDF en el Escritorio),
>   privacidad con el banco en tamio.church, nueve atestaciones (ver «Las atestaciones»).
> - **Segundo factor (TOTP)** en iPhone, iPad y Mac, **obligatorio para que un administrador
>   conecte un banco** (la app abre la hoja del alta antes; `banco` v17 contesta
>   `segundo-factor-falta` / `segundo-factor`). Iván lo tiene activado (7-oct, 1Password).
> - **OAuth en el iPhone**: enlace universal `/plaid-oauth` (Tamio-app `pages`) + `applinks` en
>   la app; probado en el simulador con Platypus OAuth Bank.
> - **Migración `20261007_el_banco_suelta_lo_rechazado` (aplicada):** al rechazar o borrar un
>   movimiento, o borrar un depósito, sus líneas vuelven a Sin apuntar.
> - Banco en la app: «Otro nombre…» y sin el «Unassigned» repetido al asignar; iconos y
>   diferencia de importe en Emparejados del iPhone; en la Mac, el + solo se enciende si puede
>   crear, arranca con una línea elegida, sin el botón del inspector, y la captura rápida solo en
>   Inicio y Tesorería y guardando la clave de la categoría (iba «Donation»).
> - Pruebas: `pruebas/SegundoFactorYPlaidUITests.swift` con cuentas desechables
>   (`TEST_RUNNER_SOLO_OAUTH=1`, `SOLO_BANCO=1`), borradas con `borrar-cuenta` al final.
>   `pruebas/aparato.sh` ya no se corta con un simulador sin la app.
> - Tamio Pruebas (Mac, `church.tamio.native.plaidprueba`) en `~/Applications`.
>
> **Sigue:**
> 1. Iván: dos semanas con KeyBank; apuntar depósitos reales a «Key Smart Checking ••3610» para ver
>    el emparejamiento automático (hoy 0). ~~Deshacer T-Mobile ↔ Office Depot~~ (hecho, 8-oct).
> 2. ~~Link Customization~~: comprobado el 8-oct, la personalización `default` lleva las dos frases
>    y está publicada (lo de «invest your money…» salió con Platypus OAuth Bank de sandbox: mirarlo
>    otra vez la primera vez que alguien conecte un banco OAuth real). ~~OAuth~~: el 8-oct, en
>    **Activity › Institutions › OAuth institutions**, Chase, Bank of America, Capital One, Citi,
>    Navy Federal, Amex, Schwab, Merrill, PNC y U.S. Bank salen **Enabled**; Fidelity «upon
>    request» (inversiones, no hace falta pedirla). Wells Fargo no sale en la lista, que solo
>    enseña los que piden pasos extra: confirmarlo con la primera iglesia que lo conecte. Compliance Center (**Settings › Compliance Center**): «Up to date».
>    Passkeys y 2FA de todas las cuentas de administración: hecho el 8-oct (ver «Las atestaciones»).
> 3. Juntos: **iPhone 1.0.4 y Mac 1.0.5** (Iván creó la versión del iPhone como 1.0.4 en App Store
>    Connect y no se puede borrar: se usa ese número, la 1.0.3 del iPhone no existe). **El IPA 1.0.4
>    (2026100801) de `c92092e` está en `~/Desktop/Tamio-ipa/Tamio.ipa` y ENVIADO A REVISIÓN el 8-oct**
>    (SHA-256 `b364b7ad…`;
>    firmado «Apple Distribution», `applinks` + `webcredentials`, LinkKit dentro). Para exportarlo
>    hizo falta iniciar la cuenta de Apple en Xcode 27 (no tenía ninguna) para rehacer el perfil de
>    la tienda, que no llevaba Associated Domains. (la Mac 1.0.4 de la tienda no conecta: no sabe del
>    segundo factor). Después, encender el banco para las iglesias en USD (SQL en el recuadro de
>    abajo).
> 4. ~~Claude: `BancoIPadUITests` tiene que activar el segundo factor antes de conectar.~~ Hecho
>    (8-oct), pero **las pruebas del banco ya no corren contra producción**: buscan «First Platypus
>    Bank», «Plaid Checking» y la iglesia «Mi Iglesia» de sandbox, que se borraron. Ahora se
>    saltan con su motivo salvo con `TEST_RUNNER_BANCO_SANDBOX=1`, que solo sirve con `banco`
>    apuntando a sandbox. Volver a tenerlas pide un camino de sandbox en la función (p. ej.
>    secretos `PLAID_SANDBOX_*` para las cuentas de prueba): por decidir con Iván.
> 5. ~~El web no pide el código al entrar: avisarle.~~ Avisado en `docs/ACUERDO-CON-EL-WEB.md` §5.
>
> El recuadro de abajo (4-oct) es historia.

> ## Para seguir en un chat nuevo (4-oct-2026)
>
> Entrar con: «revisa Tamio-iOS, rama `mac-target` (`~/Desktop/Tamio-iOS`) y `plaid`
> (`~/Desktop/Tamio-plaid`), lee el recuadro de `docs/PLAID.md` y sigamos con Plaid».
>
> **Dónde está todo.** Tamio-iOS `plaid` en `~/Desktop/Tamio-plaid`; Tamio-app `plaid` en
> `~/Desktop/Tamio-app-plaid` (funciones `banco` y `borrar-cuenta`). `mac-target` lleva todo
> Plaid. **Desde el 3-oct `plaid` lleva también todo `mac-target`** (iba atrasada y el QA de la
> Mac se hizo sobre ella sin saberlo): al cerrar el 4-oct las dos ramas son iguales y están
> empujadas; Tamio-app `plaid` sigue en **`f61b796`**. El resumen del chat del 1 al 4-oct está en
> `CONTEXTO.md` §0.-34.
>
> **La tienda (4-oct):** **iPhone 1.0.2 PUBLICADA** (2-oct), con Plaid dentro y apagado. **Mac 1.0.3
> PUBLICADA** (4-oct). **Mac 1.0.4 (2026100302)**, de `df961bd`, con el QA de la Mac: el `.pkg` en
> `~/Desktop/Tamio-mac/Tamio.pkg`, lo sube Iván con Transporter; el **DMG notarizado ya está
> publicado** en la release `v1.0.0` de Tamio-app (`Tamio_universal.dmg`, lo que baja
> tamio.church). **Siguiente build: mayor que 2026100302.** Se archiva desde un worktree limpio
> con `MARKETING_VERSION` en la línea de comandos (el repo sigue diciendo 1.0.2 para los dos
> targets) y `-clonedSourcePackagesDirPath` al `SourcePackages` de
> `DerivedData/Tamio-ckzxhhdnzwnrhgdipcwebopsunqm` (ahí está LinkKit). Cuenta del revisor: «New Life
> Church», con el banco apagado.
>
> **El interruptor del banco** (migración `20261001`, aplicada): `iglesias.banco_habilitado`,
> encendido solo en la Iglesia de prueba (`84c92ad0…`) y «Mi Iglesia» (`97bb045b…`). Apagado, la
> app no enseña el banco a nadie y `banco` (**v14**) contesta `banco-apagado`; lo mueve solo el
> servidor. **El día que Plaid apruebe**, con las llaves de producción puestas en la función:
> `update public.iglesias set banco_habilitado = true where moneda = 'USD';` y
> `alter table public.iglesias alter column banco_habilitado set default true;`. Antes,
> publicar la privacidad (borrador listo en «Privacidad para producción»; la etiqueta de App
> Store no cambia).
>
> **Hecho y probado** (fases 0–5 en iPhone, iPad y Mac; ver las secciones de abajo), y el 30-sep
> y 1-oct:
> - **La secretaria no ve el banco**, ni en la app (`Permisos.veBanco`) ni en el servidor
>   (migración `20260930e`, aplicada; `pruebas/banco.sql` 36 de 36).
> - **1e del iPhone** con la hoja de acciones colgada del botón; **6c** (oscuro e inglés) y
>   **M11** (secretaría y plan vencido en la Mac) vistos. «Crear movimiento…» apagado para la
>   secretaria en la Mac (`SeccionMac.altaPermitida`, que nadie llamaba).
> - **Engranaje** en la bandeja del iPhone → Ajustes › Banco.
> - **Montos en rojo (sale) y verde (entra)** en las listas del iPhone/iPad, como la Mac.
> - **La franja del plan de la Mac sin «Renovar en tamio.church»** (3.1.3(f); también en el DMG).
>   «Renovar plan» del handoff tampoco se pone.
> - **`borrar-cuenta` v6**: si se va la última persona, suelta cada banco en Plaid antes de
>   borrar la iglesia; si Plaid no contesta, no borra nada. Sin probar con una cuenta real.
> - **Incidente:** `borrar-cuenta` se pegó en `banco` (v12) desde el panel; restaurada a los 5
>   min (v13 = v10), sin llamadas ni cuentas borradas. **Al dar código para pegar, nombrar la
>   función en grande.** Iván añadió la regla `mcp__claude_ai_Supabase__deploy_edge_function`
>   a sus permisos: ya despliego yo.
> - `-rolForzado tesorero|secretaria` (solo DEBUG), como `-vigenciaForzada`.
>
> **Decidido por Iván** (no volver a preguntar): solo el administrador conecta, asigna y
> desconecta; cheques, ahorro y tarjeta; «Según Tamio» = conciliación clásica; la tarjeta se
> asigna a un método de pago; el banco trae desde el día 1 del mes; mosaico Banco con billete y
> azul; la secretaria no ve el banco; la app va a la tienda con el banco apagado por el
> interruptor; el enlace de pago de la Mac se quitó también del DMG; **la 1.0.3 sale cuando Plaid
> apruebe producción** (2-oct), con todo lo de abajo.
>
> **Sigue:**
> 1. ~~Subir la Mac 1.0.4~~ **Publicada** (Iván, 5-oct).
> 2. **PLAID APROBÓ PRODUCCIÓN el 6-oct** («approved to test with real data»), contra **nueve
>    atestaciones** (ver «El cuestionario de seguridad» y «Las atestaciones», abajo). Hechos el
>    6-oct: MFA, cuestionario y frases de uso («Track and manage your finances», «Do business
>    accounting and tax preparation»). **Falta el registro OAuth** (Compliance Center: App profile,
>    Company profile, Data security), sin el cual no conectan Chase, Wells Fargo ni Bank of
>    America; algunos bancos tardan 2–4 semanas.
> 3. Con Plaid aprobado: llaves de producción, publicar la privacidad, encender el interruptor,
>    probar con un banco real (fase 7), y **sacar la 1.0.3 del iPhone** desde mac-target (la Mac
>    ya va por la 1.0.4).
> 4. **Hecho (1-oct, noche): la Mac reparte por rol como el iPad.**
>    `SeccionMac.visible` filtra la barra con `Permisos.ve` (la secretaria: Reportes y
>    Secretaría, y abre en Membresía; el tesorero: sin Secretaría salvo el padrón), y si lo
>    elegido no le toca (⌘1, «Nueva acta…») vuelve a `seccionInicial`. Configuración esconde la
>    Zona de riesgo a quien no es administrador, y los interruptores de «Acceso y áreas» solo los
>    mueve él. «Nueva acta…» y «Nueva carta…» apagadas sin Secretaría. Visto en la Mac de prueba
>    con `-rolForzado` secretaria, tesorero y sin él.
> 5. **Hecho (1-oct, noche):** las pruebas de la bandeja eligen «Todos los meses»
>    con `bandejaEnTodosLosMeses()` (o el mes de antes con `bandejaEnElMes`). En el simulador con
>    «Mi Iglesia»: pasan `testColoresBandejaIPhone`, `testEstadosIPhone` y
>    `testOscuroEnInglesIPhone`, y **`testBandejaIPhone`** con los gastos resembrados (abajo).
>    `testPagoTarjetaIPhone` pide un pago de tarjeta emparejado, que «Mi Iglesia» (Chase desde
>    el 30-sep) no tiene. Las del iPad, sin correr (piden la Iglesia de prueba y su contraseña).
>
>    **Los gastos `e2e-f5i-*` de «Mi Iglesia» se quedan puestos** (1-oct, para poder repetir
>    `testBandejaIPhone`, que empareja y deshace): `e2e-f5i-500` ($5.00, 11-sep, «Difiere» del
>    Uber de $5.40) y `e2e-f5i-633` ($6.33, 24-sep, «Mismo monto»), los dos «Varios · Uber»,
>    registrados por «Claude (prueba)». Se sembraron con `insert into public.transactions`
>    (monto en céntimos, positivo, `tipo = 'gasto'`, `folio = ''`). Quitarlos:
>    `update public.transactions set deleted = true where uid like 'e2e-f5i-%';`
> 6. **Hecho (2-oct): los iconos de las líneas también en la Mac.** `BancoIcono`
>    (logo del comercio, o el símbolo de su categoría, o la flecha) se mudó de `BancoView.swift` a
>    `BancoRepository.swift`, junto a `BancoTextos`, porque la Mac no compila `Tamio/Views`. En la
>    Mac va delante del comercio en Sin apuntar y en Emparejados, y en la cabecera del detalle.
>    Visto en la Mac de prueba con «Mi Iglesia» (septiembre); el iPhone, igual
>    (`testColoresBandejaIPhone` pasa).
> 7. **Hecho (2-oct, para la 1.0.3): el icono también en la hoja de la línea del iPhone**
>    (`HojaLineaBanco`, que arma su propia cabecera y no lo llevaba: «United Airlines» salía sin
>    logo), y en el detalle de la Mac aunque la línea no traiga comercio. Visto en el simulador
>    con `testBandejaIPhone` (la hoja del Uber de $5.40, con su logo). No va en la Mac 2026100201.
> 8. **Hecho (3-oct): el QA de la Mac** y sus arreglos (en la Mac 1.0.4): en el banco el comercio
>    va antes que el texto del banco; el PDF del estado financiero con gastos y firmas; colores de
>    categoría sin repetir y leyenda en Reportes; plurales; la maqueta (Inicio y plantillas) con
>    las reglas de verdad; «batch» en vez de «cut» en inglés. Detalle en `CONTEXTO.md` §0.-34.
>
> **Cómo se prueba (lo que no está escrito en otro sitio):**
> - Iglesia de prueba (`ig07644+prueba@gmail.com`, contraseña: pedírsela a Iván): **tres**
>   conexiones a First Platypus activas que usan las pruebas; no desconectarlas. «Mi Iglesia»
>   (+cliente1): Chase de prueba; ahí se prueba conectar desde cero y el interruptor.
> - **Conectar sin la ventana:** sesión con la API de Auth y `banco` con
>   `{"accion":"conectar-prueba"}`; `{"accion":"desconectar","conexion_uid":…}` para soltarlo.
> - **Mac de prueba aislada:** `PRODUCT_BUNDLE_IDENTIFIER=church.tamio.native.plaidprueba`,
>   apuntar a su proceso por pid (la instalada también se llama «Tamio»); `-banco.navegador
>   com.apple.Safari` (solo DEBUG). En Plaid, **First Platypus Bank**, `user_good`/`pass_good`.
> - **iPhone físico** `00008150-0005793E3EC0401C`; simulador iPhone 17 Pro `97E5B4F3…` con «Mi
>   Iglesia»; `pruebas/aparato.sh` y `correr.sh` del scratchpad (corta el `xcodebuild` que se
>   cuelga; **no lanzar dos seguidas**: la limpieza de la primera mata a la segunda).
> - **Desplegar `banco`:** versión compacta (sin comentarios), `verify_jwt: false`.
>   `borrar-cuenta`: `verify_jwt: true`. Hay un `deno` en el scratchpad del chat del 30-sep
>   para `deno check`.
>
> **Diseño:** `~/Downloads/mac plaid-handoff.zip` (los tres aparatos; la Mac, M1–M12).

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
| 4 | Emparejamiento automático | **Hecha (29-sep):** 45/45 en SQL y de punta a punta con un banco a medida | un usuario de sandbox **a medida** con depósitos que coinciden con los cortes de la iglesia de prueba: tienen que emparejarse solos y los dudosos ir a la bandeja |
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

## Fase 4 · el emparejamiento (29-sep)

`supabase/migrations/20260930_el_banco_se_empareja_solo.sql` y su prueba
`supabase/pruebas/emparejamiento.sql`. **Ensayadas juntas: 45 de 45**, dentro de una transacción
que acaba en error a propósito; después se comprobó que no quedó ni la función ni una fila.

**Lo que se encontró en la base** y cambió el plan:

- **`transactions` no dice de qué cuenta sale el dinero**: solo `metodo_pago`. Los depósitos sí
  (`cuenta_banco`, texto libre como «Chase ··4821»).
- **`metodo_pago` está más limpio de lo que decía el plan.** Hoy solo hay `Cash`, `Transfer`,
  `Check`, `Card` y vacío. La app ya lo normaliza (`Catalogos.clave(deMetodo:)`), y
  `banco_metodo_clave` copia sus raíces y su orden. **No se reescribe ningún dato.**
- **Los datos de sandbox no sirven para probar lo automático**: sus pagos de tarjeta no cuadran
  en monto (Saving −$25 frente a Credit Card −$2,078.50). Para eso está el usuario a medida.

**Las tres pasadas de `banco_emparejar`**, en este orden (primero lo que está en los libros):

1. **Depósitos**: monto exacto, de 0 a 5 días después, en la cuenta cuyo `cuenta_banco_tamio` es
   la `cuenta_banco` del depósito (sin mayúsculas ni acentos). **Si nadie asignó cuentas y la
   iglesia tiene una sola de cheques o ahorro, vale esa.**
2. **Movimientos que no son efectivo**: monto exacto y mismo sentido, ±7 días (cheque ±30). La
   tarjeta solo con líneas de la tarjeta; lo demás, con cheques o ahorro; sin método, con
   cualquiera. Entre varios, desempata el nombre (una palabra de 4 letras o más de
   `beneficiario`/`aportante_nombre` dentro de lo que dice el banco). Un «por revisar» sí se
   empareja; un rechazado no.
3. **El pago de la tarjeta** (tercer tipo de pareja, `linea`): sale de cheques o ahorro y entra en
   la tarjeta, mismo monto, ±3 días. Las dos líneas se apuntan una a la otra. **Un traspaso entre
   cheques y ahorro NO se empareja solo**: un depósito y un gasto sin apuntar del mismo monto se
   esconderían como «no es de los libros». Ese va a la bandeja y se empareja a mano.

En las tres, **solo lo que no tiene duda en los dos sentidos**: la línea tiene un solo candidato
y ese candidato no tiene otra línea igual de buena. Lo que hizo el tesorero a mano no se toca.
Corre en la base (`security definer`, solo `service_role`), no en la función, para que la regla
viva en un sitio y la prueba SQL la mida. Si falla, la sincronización no falla.

**El «Según Tamio» (`banco_conciliacion()`)**, para Reportes. La lee cualquiera de los tres roles
con su sesión (`security invoker`: solo ve su iglesia):

    según Tamio = saldo del banco
                + depósitos, ingresos y gastos apuntados que no llegaron
                − líneas del banco sin apuntar (ni ignoradas ni pendientes)
                + lo que difieren las parejas (un depósito de $500 que llegó como $499.65)

- Un depósito cuenta en su cuenta asignada (misma regla que al emparejar).
- Un ingreso o gasto que no es efectivo cuenta en la cuenta **principal**: la tarjeta si se pagó
  con tarjeta y, si no, la de cheques (antes que ahorro; entre varias, la que más parejas tiene).
- Solo desde la primera línea del banco en esa cuenta: lo anterior ya está en su saldo.
- En la tarjeta, el saldo va en negativo: es lo que se debe.

**La tarjeta asignada a un método de pago** queda para la pantalla: el catálogo solo tiene
«Tarjeta»/«Card», así que el emparejamiento usa la clave `tarjeta` y no necesita la asignación.
Con dos tarjetas, un gasto que pueda ser de las dos va a la bandeja.

### Fase 4 · de punta a punta (29-sep)

Con la sesión de `ig07644+prueba@gmail.com` y la función desplegada, sin tocar la base a mano más
que para apuntar lo de Tamio (prefijo `e2e-f4-`, notas «Prueba fase 4 (Plaid)»):

- `conectar-prueba` con `config_prueba` (usuario `user_custom` de Plaid): conexión
  `daef66fd-0a3b-462a-bbf5-983ba9937297`, «Iglesia Checking» e «Iglesia Visa» (límite $5,000).
- **Plaid avisó solo** y, sin llamar a nada, se emparejaron: la luz (transferencia), Comcast (el
  nombre desempató frente a Home Depot, mismo monto y día), Amazon con la línea de la **Visa**, y
  el pago de la tarjeta (las dos líneas, apuntándose una a la otra).
- El depósito de $1,234.57 **no** se emparejó hasta asignar la cuenta: la iglesia tiene más de una
  de cheques. Asignada con la sesión (PATCH a `cuenta_banco_tamio`, como lo hará la app) y
  «Actualizar» → se emparejó. La segunda corrida no hizo nada.
- **A la bandeja:** el depósito de $777.13 (dos depósitos iguales en Tamio), la comisión de $35.07,
  Home Depot y el cheque 1042.
- Nada de lo que la iglesia ya tenía se emparejó con las 170 líneas de la conexión `24c0a272`.
- La sesión del administrador llamando a `banco_emparejar` → **403**.
- **El «Según Tamio» de Iglesia Checking:** 8,000.00 − 313.29 (Home Depot) − 742.06 (sin apuntar:
  777.13 − 35.07) = **6,944.65**.

**Un límite que se vio:** los dos depósitos de $777.13 (16-sep) y el cheque (10-sep) no cuentan
como «sin llegar» porque son anteriores a la primera línea de esa cuenta (17-sep), y la regla
dice que lo anterior ya está en el saldo. Con los 365 días que se traen al conectar no pasa en la
práctica; con un banco a medida de 10 días, sí. Si molesta, el ancla debería ser el día que se
pidió la historia, no la primera línea.

**Quedó en la Iglesia de prueba**, a propósito, para las pantallas de la fase 5: la conexión
`daef66fd…` con sus 8 líneas y lo apuntado `e2e-f4-*`. Las cuentas de `24c0a272` (sandbox normal)
dan un «Según Tamio» sin sentido, porque en sandbox el saldo no cuadra con las líneas.

**Falta:**

1. ~~Aplicar la migración~~ **Aplicada el 29-sep**; la prueba dio 45/45 contra ella. ~~Desplegar
   `banco` v5~~ **Desplegada por Iván desde el panel el 29-sep** (el clasificador bloqueó
   `deploy_edge_function`); el aviso con `kid` falso ya da 401.
2. ~~La prueba de punta a punta~~ **Hecha el 29-sep**, arriba.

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
  **Decidido por Iván el 29-sep: la conciliación clásica.** Ver «Fase 4».

## Lo que pide la Mac (29-sep) · migración `20260930b`

El handoff de la Mac (`~/Downloads/mac plaid-handoff.zip`, M1–M12) está completo. Cruzado con el
servidor, pidió cuatro cosas, que van en `20260930b_lo_que_pide_la_mac.sql`:

1. **`emparejado_en`** (M7, «Iván · 12 sep 18:40»): lo pone el disparador al emparejar, al marcar
   «no es de los libros» y al deshacer (null). La app no tiene permiso sobre la columna.
2. **`comision_uid`** (M1, «Comisión del banco · crea gasto $3.00»): el gasto de la comisión
   queda ligado a la pareja del depósito. No sale en «Sin llegar», no se empareja con otra línea
   y el «Según Tamio» lo resta de la diferencia (500 − 497 − 3 = 0). Deshacer la pareja la suelta.
3. **La tarjeta por método asignado** (M10 y M12, **decidido por Iván el 29-sep**): una tarjeta
   de crédito se asigna a un método de pago en `cuenta_banco_tamio` («Tarjeta de la iglesia»).
   Un gasto con ese método solo empareja con esa tarjeta; otra «tarjeta» (débito) con cualquier
   cuenta; transferencia, cheque y domiciliado con cheques o ahorro. **En la app** (fase 5): el
   método asignado tiene que salir en el selector de métodos de pago.
4. **`historia_desde`** (M9, **decidido por Iván el 29-sep**): el banco trae desde el día 1 del
   mes en que se conecta. La función lo guarda al conectar y descarta lo anterior; el «Sin
   llegar» se mide desde ahí (arregla el límite de la prueba de punta a punta).

Y lo que no se construye: «Corte», «Pago mínimo» y «vence» de M10 (decidido el 28-sep).

**Ensayo:** migración + `pruebas/emparejamiento.sql` en una transacción que acaba en error:
**54 de 55**. El que falló era de verdad: una comisión en una línea sin pareja entraba, porque con
`emparejado_tipo` null el `check` da null y Postgres lo deja pasar. Corregido con `coalesce` y
comprobado aparte (sin pareja → 23514; con pareja de depósito → entra).

**Orden para desplegar:** primero la migración y después `banco` (v6), porque la función lee
`historia_desde`. Al revés, `banco` falla entera.

**Hecho el 29-sep:** migración aplicada (Claude, con permiso de Iván), prueba **55/55** contra la
base, y `banco` v6 desplegada por Iván desde el panel. **De punta a punta**, con otro banco a
medida (conexión `5ad24e88-98e5-42ff-bbdb-3b272f9b6cea`, «Cuenta 4b» y «Visa 4b»; lo apuntado con
prefijo `e2e-f4b-`):

- `historia_desde` = 2026-09-01 y la línea del 25 de agosto **no se guardó**.
- La compra con «Tarjeta de débito» (Walgreens) se emparejó sola con la línea de cheques.
- Office Depot con «Tarjeta de la iglesia»: había la misma línea en cheques y en la Visa. Sin
  método asignado, las dos a la bandeja; asignada la Visa (PATCH con la sesión) y «Actualizar»,
  se emparejó con la **Visa** y la de cheques se quedó en la bandeja.
- El depósito de $910 que llegó como $906.93, emparejado a mano con la sesión junto con su
  comisión de $3.07: `emparejado_en` puesto, la diferencia de la pareja da 0 y la comisión no
  sale como gasto sin llegar.

## La categoría de Plaid y el logo del comercio (29-sep) · migración `20260930c`

Pedido por Iván: Plaid manda en cada línea su categoría (`personal_finance_category`: la general,
`FOOD_AND_DRINK`, y la detallada) y el logo del comercio (`logo_url`, PNG de 100×100, puede venir
vacío). Se tiraban; ahora se guardan en `banco_movimientos.categoria`, `categoria_detalle` y
`logo_url` (solo el servidor las escribe; la app las lee).

- **El icono de la categoría de Plaid NO se usa**: la app pinta uno propio a partir del código
  (`BancoCategoria` en `BancoRepository.swift`), que sigue a la app, se ve en oscuro y funciona
  sin red. El logo del comercio sí se enseña, con caché del sistema; sin él, el icono de Tamio.
- Cada categoría de Plaid lleva la categoría de Tamio que se propondrá al crear un movimiento
  desde la línea (paso 5): `FOOD_AND_DRINK` → Alimentos, `RENT_AND_UTILITIES` → Servicios (la
  renta, por el detalle, → Renta)…
- Probado: función `banco` **v7** desplegada por Claude (permiso `deploy_edge_function` añadido
  por Iván a sus ajustes el 29-sep). **El primer intento, con el archivo entero y sus
  comentarios largos, dio error interno de Supabase; la versión compacta entró.** Con el cursor
  reiniciado, Plaid volvió a mandar todo: 182 líneas con categoría, 91 con logo, sin duplicados,
  las parejas intactas y la línea de agosto de la conexión 4b fuera.

## Fase 5 · el iPad (29-sep)

Commits `b0f251e` y `e718f6d` de Tamio-iOS. Probado en el simulador del iPad con la Iglesia de
prueba (`pruebas/BancoIPadUITests.swift`: `testBandeja`, `testEmparejarYDeshacer`,
`testAjustesBanco`).

**Datos (compartidos con el Mac):**
- Las tres tablas bajan a la base local (`bancoConexion`, `bancoCuenta`, `bancoLinea`; migraciones
  locales `v28_banco` y `v29_bancoCategoria`). **Solo de bajada.** El cursor del banco es la
  pareja (`updated_at`, `uid`): el servidor escribe líneas en lotes con el mismo `updated_at`
  (medido: 194 iguales) y con la fecha sola una página que cortara un lote perdía el resto.
- `BancoRepository` (`Tamio/Data/`): las listas, los candidatos, el contador, «Visto en el
  banco» (`vistoEnBanco`), `BancoCategoria` (categoría de Plaid → icono y categoría de Tamio) y
  las acciones **directas al servidor**: emparejar, deshacer (las dos líneas de un par),
  «no es de los libros», asignar, y `enlace` / `conectar` / `actualizar` / `desconectar` con la
  función `banco`. Sin red se apagan (`Fallo.sinConexion`). Avisa con `BancoRepository.cambio`.
- Solo cuentan las conexiones activas: las líneas de una desconectada se quedan en la base pero
  no son trabajo pendiente.

**Pantallas:**
- `BancoView` + `BancoDetalle` (la bandeja, A/B/E/F/H) y la fila Banco de `Sidebar` (contador,
  «!» naranja; solo con banco conectado; la secretaria también la ve, sin acciones).
- `AjustesBancoView` (`SeccionBanco`, C/F/1a/1e/M11): nueva sección `.banco` en
  `SeccionAjustes`, solo iglesias en USD. En el iPhone abre, provisionalmente, la misma vista; en
  el Mac no se lista.
- **LinkKit 7.2.0** (`plaid-link-ios-spm`) solo en el target `Tamio`: `.pbxproj` a mano,
  `project.yml` (en el bloque `dependencies:` que ya tenía el target; uno nuevo lo pisaba la clave
  repetida) y `pruebas/aparato_yaml.py`. LinkKit trae su propio `Environment`: la vista usa
  `SwiftUI.Environment`. Se abre con `Plaid.createPlaidLinkSession` y `PlaidLinkSheet`.

**Detalles que costaron una vuelta:**
- Un `safeAreaInset` vacío sobre la pantalla quitaba el título grande: las franjas solo se ponen
  cuando hay una (`ConFranjas`).
- `List(selection:)` pintaba la fila entera de verde: filas como botones con `filaDeLista`.
- La cuenta de prueba no tiene nombre en su perfil: las parejas a mano salen firmadas con el
  correo (regla de la casa, `Perfil.firma`).

## Fase 5 · conectar de verdad y «Visto en el banco» (29-sep, noche)

**Conectar, visto de punta a punta** (`testConectarConPlaid`, en «Mi Iglesia»): 1a → «Conectar
banco» → la ventana de Plaid dentro de la app, en español («Tamio Church utiliza Plaid…») →
teléfono (se salta con «Continuar sin número de teléfono») → buscar First Platypus Bank →
`user_good`/`pass_good` → «Sus cuentas» → vuelve sola a Ajustes › Banco con cheques, ahorro y las
dos tarjetas (saldos, «Debe», «Crédito libre») y la fila Banco de la barra con 14. En la base:
`historia_desde` 2026-09-01, 14 líneas desde el 6-sep. Desconectar (1e) dice «Las 14 líneas ya
traídas…», deja la conexión `desconectada`, borra la llave y vuelve a 1a.

- **Dos fallos que se vieron y se arreglaron:** «Actualizado **dentro de** 0 s» (el reloj del
  servidor va unos segundos por delante: lo del último minuto es «ahora mismo») y «Conectado …
  el **30** sept» un 29 a las 8 PM (un `timestamptz` pasaba por `Fechas.diaLegible`, que lee en
  UTC a propósito porque es para días). Ahora `BancoTextos.dia` lo pone en la zona del aparato,
  también en «datos del…» y «Desde el… no llegan líneas».
- **Lo que se atraviesa en un simulador nuevo** (la prueba ya lo resuelve): «Configura tu
  iglesia», porque «Mi Iglesia» es el nombre de fábrica (`-prefs.iglesiaConfigurada YES`); el
  aviso de guardar la contraseña (lo quita XCUITest solo); y la presentación del teclado
  bilingüe. En Plaid, teclear dos veces escribe «user_gooduser_good», y el teclado tapa «Enviar»:
  se teclea una vez y se envía con Intro.

**«Visto en el banco» (4a y 4b)**, `VistoEnBanco` y `MarcaBanco` en `BancoDetalle.swift`:
- Corte (debajo del título, antes de las firmas) y movimiento (debajo de la cifra): la cápsula
  verde «Visto en el banco · 22 sept» y «Llegaron **$906.93** a Cuenta 4b ••0129. Los $3.07 de
  diferencia son una comisión.» (con el folio de la comisión si lo tiene). Un gasto dice
  «Salieron … de …». Sin comisión y con diferencia: «Difiere $X de lo apuntado.»
- Lista de Depósitos: el glifo y el día bajo el importe; «Sin llegar al banco» en naranja si
  está en esa lista. Se lee de una vez (`BancoRepository.marcasDeLista`).
- **Y en Ingresos y Gastos** (pedido por Iván el 29-sep; el diseño solo la pintaba en
  Depósitos): en el hueco de la pastilla de estado, que manda si la hay. El efectivo nunca la
  lleva, ni la comisión de una pareja. Visto: Office Depot «26 sept», Home Depot «Sin llegar al
  banco».
- **Costó una vuelta:** las marcas cargaban (medido con un `NSLog`: 7 vistas y 5 sin llegar) y la
  lista de Gastos no pintaba ninguna. `List` construye las filas fuera del `body`, y SwiftUI no
  apuntaba que la fila leía `marcas`: al cambiar, no se repintaba. Se leen en el constructor de
  la lista y se pasan a cada fila (Depósitos igual: funcionaba de rebote).
- Probado con `testVistoEnBanco` en la Iglesia de prueba. Compilados el iPad y `TamioMac`.

## Fase 5 · Banco y libros en Reportes (29-sep, noche)

`TarjetaBancoYLibros` (en `BancoDetalle.swift`), en el Estado financiero, bajo «Resumen en
pantalla» (no va al PDF). Una por cuenta que se compara: las asignadas a una cuenta o a un método
de Tamio, y la única de cheques o ahorro aunque no esté asignada. Es el estado de hoy, sea cual
sea el mes elegido. A la izquierda «En el banco», «En los libros · Según Tamio» y la diferencia
en naranja (o «Cuadra con el banco» en verde); a la derecha «Se explica por la bandeja», con
signo, para que libros + renglones = banco se compruebe a ojo. Cada renglón abre la bandeja en su
lista, de esa cuenta y de todos los meses (`Navegacion.bancoDestino`). En el teléfono los
renglones no se tocan todavía (el iPhone no tiene la bandeja en su sitio).

- **Se calcula en el aparato** (`BancoRepository.conciliaciones`), con la misma regla que
  `banco_conciliacion()`: así sale sin internet, como el resto de Tamio, y trae los nombres del
  diseño, que la función del servidor no da. El precio es tener la regla en dos sitios: **si una
  cambia, la otra también.** Comprobado el 29-sep contra la función (con la sesión del
  administrador simulada en una transacción): Iglesia Checking 684465 y Visa 4b −30000 en los
  dos, al céntimo.
- A diferencia de la lista «Sin llegar» de la bandeja, aquí no se esperan 7 días: para cuadrar,
  cuenta todo lo apuntado que el banco aún no enseña.
- **Costó una vuelta, la misma que en Gastos:** el cálculo daba dos cuentas y no se pintaba
  ninguna. El reporte se construye dentro de un `GeometryReader`, que lo evalúa tarde, y SwiftUI
  no apuntaba la dependencia; se lee en el `body` de `ReportesView`.
- Visto con `testBancoYLibros`: $6,844.65 − $35.07 + $777.13 + $413.29 = $8,000.00, la Visa en
  verde, y el renglón «1 cargo sin apuntar» abre la bandeja en Iglesia Checking con esas dos
  líneas. En la Iglesia de prueba, «Cuenta 4b» NO está asignada: por eso no sale su tarjeta.

## Fase 5 · crear desde el banco y la comisión (29-sep, noche)

**G · «Crear movimiento con estos datos»**, en «Si no está en Tamio» de la bandeja. Abre la hoja
de siempre (`NuevoMovimientoView`, con `desdeBanco`) con tres cambios del diseño: arriba la línea
del banco fija («Desde el banco · 23 sept · ••9799 · SERVICE FEE −$35.07»), la etiqueta BANCO en
el importe, la fecha y «Pagado a», y «Guardar» también empareja. El tipo lo decide el signo (sin
segmentado); pasa por Por revisar; no va al corte. `BancoRepository.propuesta`: la categoría de
Plaid → la de Tamio (si es del tipo que toca; si no, vacía y en naranja), el método según la
cuenta (tarjeta → su método asignado; cheques con comercio → «Tarjeta»; lo demás →
«Transferencia»; el catálogo no tiene «Tarjeta de débito»).

**3b · «¿Qué son los $3.07?»** al emparejar con diferencia, solo si el banco dejó a la iglesia
con menos (entró menos o salió más): «Comisión del banco · crea un gasto de $3.07 · Varios» o
«Dejarla anotada» (la opción por omisión). La comisión: gasto aprobado, Domiciliado, a nombre del
banco, con la fecha de la línea; se liga con `comision_uid`. **Varios y no «Comisiones»**: el
catálogo no la tiene, y es la misma a la que ya lleva `BANK_FEES`.

- **El servidor solo empareja con lo que ya tiene** (`a2_banco_pareja_valida`), así que las dos
  crean en el aparato, esperan a que el movimiento salga de la cola de subida (se mira la tabla
  `OperacionPendiente`, no el estado en memoria del motor) y después emparejan. Si no sube en
  ~8 s: «Se guardó en Tamio, pero no llegó al servidor…» (`Fallo.noSubio`).
- Visto con `testCrearDesdeElBanco` y `testComisionDelBanco` en la Iglesia de prueba: el gasto
  de $35.07 (folio 76, pendiente, Transferencia) emparejado; y la comisión de $3.07 (folio 77,
  Domiciliado, First Platypus Bank) ligada al depósito de $910, «Los $3.07 de diferencia son una
  comisión (G-77)».
- Dos detalles que se vieron y se arreglaron: la pareja decía «varios · Service Fee» (la clave
  de la categoría en vez de su nombre, en `apuntes`) y la hoja abría con el teclado encima.
- **Estas dos pruebas escriben, y lo que dejan se recoge a mano** con SQL: soltar la línea
  `aa5416a2…` (Service Fee) y enterrar su gasto; y cada corrida de la comisión deja la anterior
  suelta como gasto normal (se enterró `e2e-f4b-comis`; ahora vale la G-77).

## Fase 5 · los estados de la bandeja (30-sep, madrugada)

- **E · sin internet y error del banco**: el simulador usa la red del Mac y no se puede dejar sin
  internet, así que hay un interruptor **solo de DEBUG**: `-banco.simular sinInternet` o `fallo`
  hace que la llamada a la función falle como de verdad (`BancoRepository.llamar`). Vistos con
  `testSinInternetYError`: franja gris «Sin internet. Ves la bandeja de hace 9 h…» y la línea en
  modo solo mirar; y a la tercera, «First Platypus Bank tiene problemas; lo intentamos solos cada
  hora» con «Reintentar».
- **H · «Trayendo movimientos…»**: con sandbox no se llega a ver (la conexión se sincronizó un
  segundo después de crearse, ya `completo`). Visto poniendo a mano `historial = 'trayendo'` en
  la conexión de «Mi Iglesia» y devolviéndolo: el aviso, la fecha desde la que trae y las líneas
  por cuenta. Los filtros se apagan mientras trae (lo pide el diseño y no se hacía).
- **B / 1c · volver a entrar, de punta a punta**: `probar-aviso` con `PENDING_DISCONNECT` (el
  `ERROR` de sandbox exige el producto Assets) → Plaid manda el aviso firmado → la función lo
  verifica y pone `pide_login` → franja naranja en la bandeja y en Ajustes, «!» en la barra →
  «Volver a entrar» abre Plaid en modo actualizar → `activa` y «Actualizado ahora mismo».
  **Fallo encontrado y arreglado**: la función mandaba `account_filters` también en el modo
  actualizar y Plaid lo rechaza («account_filters should not be used if account selection is not
  enabled for update mode»): «Volver a entrar» no abría la ventana. **`banco` v8** (Tamio-app,
  rama `plaid`), desplegada por Claude en su versión compacta.
- **B · un mes sin nada**: decía «Todo cuadra · Las 0 líneas del mes están en los libros» en
  agosto, en una iglesia cuyo banco trae desde el 1 de septiembre. Ahora «Nada del banco · El
  banco trae desde el 1 sept 2026: lo de antes ya está en su saldo».
- Pruebas: `testSinInternetYError` (Iglesia de prueba, solo mira), y en «Mi Iglesia»
  `testConectarYTraer` (deja el banco conectado), `testMirarBandeja` y `testVolverAEntrar` (al
  final desconecta). Para el aviso hace falta la sesión de +cliente1 y llamar a la función a mano.
- **En el simulador `ADB9E3BB…` `xcodebuild` se queda colgado al acabar** aunque las pruebas
  pasen: hay que pararlo (y quitar el cerrojo) cuando el log dice «Selected tests passed».

## Fase 5 · el iPhone (30-sep)

- **Tesorería**: el Registro pasa a mosaico, a la izquierda, y a su derecha **Banco** (billete y
  azul, elegidos por Iván con una maqueta). Sin banco lleva a 1a; con banco, a la bandeja; lleva
  el número de lo que pide a alguien o el «!» naranja. Solo iglesias en USD; si no, el Registro
  sigue a lo ancho. De paso, el degradado de todos los mosaicos dejó de tener la mitad lisa (se
  veía una raya en el centro): curva `t^2.6`, contraste medido igual o mejor.
- **La bandeja propia** (`BancoView.telefono`, 2a–2d, 6b): lista agrupada con el aviso arriba,
  los filtros en cápsulas, el segmentado con los números y las líneas en tarjetas. Tirar hacia
  abajo pide al banco. En Emparejados, la leyenda «● Tamio · N  ○ A mano · N» y deshacer
  deslizando la fila.
- **La hoja de una línea** (`HojaLineaBanco`, 3a/3d/6a): la línea, SUGERIDOS, «Buscar otro en
  Tamio», «Si no está en Tamio» (crear y «no es de los libros»). Tocar un candidato empuja
  **Emparejar** (`PantallaEmparejarBanco`, 3b): las dos cifras, la resta en naranja, «¿Qué son
  los $X?» y el botón abajo. Ya emparejada dice con qué y deja deshacer. Sin permiso, sin plan o
  sin red, «PODRÍA SER» y solo para mirar. «Sin llegar» abre una hoja media solo para mirar.
- Probado en el simulador del iPhone 17 Pro con «Mi Iglesia» (banco de sandbox conectado con
  `conectar-prueba` y los gastos `e2e-f5i-*`, recogidos al final): `testHubTesoreria`,
  `testBandejaIPhone` (mira 3b con diferencia, empareja el Uber de $6.33, lo deshace deslizando) y
  `testEstadosIPhone` (6b sin internet y error, 6a).
- **Ajustes › Banco del iPhone** (`SeccionBanco.conexionTelefono`, 1b/1c/1d): la tarjeta del
  banco con «Actualizar», las cuentas en una lista (cheques y ahorro primero) con «En Tamio: …»,
  que abre la hoja **Asignar cuentas** (1c; sale sola al volver de Plaid), la nota de solo
  lectura y «Desconectar banco». Si el banco pide volver a entrar (1d), el aviso naranja con
  «Volver a entrar» y las cuentas apagadas con «Saldos del …». **Faltaba la fila Banco en los
  Ajustes del iPhone** (la ruta existía, la fila no): añadida, solo en USD. Visto con
  `testAjustesBancoIPhone`.
- **6c y 1e, vistos (30-sep, tarde)** con `testOscuroEnInglesIPhone` (nuevo, solo mira) y
  `testAjustesBancoIPhone` en el simulador con «Mi Iglesia»: hub, bandeja, línea, Matched y
  Settings › Bank en oscuro e inglés, sin un texto en español. **1e ya es la hoja de acciones**
  (`confirmationDialog`), colgada del botón «Desconectar banco»: en iOS 26 sale como globo desde
  quien la lleva, y puesta en la pantalla apuntaba al centro, a una cuenta. No trae «Cancelar»
  (se cierra tocando fuera); el iPad sigue con la alerta. La prueba la abre y la cierra sin
  desconectar.
- **6a sin «Renovar plan»** aunque lo dibuje el handoff: en iOS la app no puede decir dónde se
  paga (3.1.3(f), `APP-STORE.md`). Se queda la nota.

## Fase 5 · la Mac (30-sep)

- **Conectar sin LinkKit** (M2/M6): la Mac no tiene el SDK, así que usa **Hosted Link**. La
  función `banco` (v9) acepta `navegador: "1"` en `enlace` —pide `hosted_link` y devuelve la
  `url`— y tiene la acción nueva `conectar-navegador`, que mira `/link/token/get` y, si ya hay
  `public_token`, conecta igual que el iPad (o sincroniza, en «volver a entrar»). La Mac abre la
  URL en el navegador y pregunta cada 3 s (`HojaNavegadorBanco`). **Probado de punta a punta en
  Safari (30-sep)** con «Mi Iglesia» y First Platypus Bank (sin OAuth): al terminar en Plaid, la
  Mac lo notó sola, trajo las 4 cuentas y las 14 líneas, y salió la fila Banco; luego se
  desconectó desde la propia Mac. Para probar sin tocar la sesión de la Mac instalada, se compila
  con otro identificador (`PRODUCT_BUNDLE_IDENTIFIER=church.tamio.native.plaidprueba`, otro
  contenedor) y `-banco.navegador com.apple.Safari` (solo DEBUG) fuerza Safari. En la pantalla
  de cuentas de Plaid, «Continuar» queda debajo: hay que deslizar.
- **Configuración › Banco** (`SeccionBancoMac`, M3/M6/M10/M11): sin banco, la tarjeta de
  conectar; con banco, la cabecera con un solo «Actualizar», el aviso naranja de volver a entrar,
  la tabla de cuentas con «En Tamio» y «Desconectar banco…» abajo.
- **La bandeja** (`PantallaBanco`, M1/M5/M7–M9/M12): fila **Banco** en la barra lateral solo con
  banco (número o «!»); tabla con selección múltiple y columnas propias de cada lista, e
  inspector propio de 300 pt. ⏎ empareja con el sugerido, **⌥⌘N** crea el movimiento (el
  «nuevo» de la Mac; el handoff decía ⌘N), ⌘⌫ «No es de los libros», ⌫ deshace en Emparejados,
  que además filtra «Quién» (Tamio / a mano) y tiene menú contextual. Con varias elegidas, el pie
  ofrece «No es de los libros» y **Crear N gastos** (una fila por línea, categoría por fila o
  para todas; nunca un movimiento que sume varias). Franjas de sin internet, error y volver a
  entrar; esqueleto mientras trae; «Todo cuadra».
- **Visto en el banco** (M4): columna **Banco** en Ingresos, Gastos y Depósitos (solo con banco),
  y la tarjeta en el inspector con «Ver en Banco». **Banco y libros** en el Estado financiero
  mensual de Reportes; cada renglón abre la bandeja en su lista. La explicación de la diferencia
  (`Conciliacion.renglones`) pasó a `BancoRepository` para que el iPad y la Mac digan lo mismo.
- Visto en la Mac con la Iglesia de prueba: emparejar con ⏎, crear desde el banco (G-79, luego
  enterrado), deshacer con ⌫, ⌘⌫ y volver, el lote de 3 (cancelado), sin internet y error con
  `-banco.simular`, la columna y el inspector en Gastos, y Banco y libros en Reportes.
- **M11, visto (30-sep, tarde)** en la Mac de prueba aislada con «Mi Iglesia». Para ver un rol
  sin otra cuenta, **`-rolForzado tesorero|secretaria`** (solo DEBUG, `SesionSupabase.adoptar`;
  como `-vigenciaForzada`, solo cambia lo que se enseña). Secretaría: la bandeja sin acciones y
  con su nota, «Sin acciones en lote», y Configuración › Banco sin «Actualizar», sin menús de
  asignar y sin «Desconectar». **Después, decidido por Iván: la secretaria no ve el banco.**
  `Permisos.veBanco` (dólares y no secretaria) manda en `veAjuste(.banco)`, la barra del iPad
  y de la Mac, la ruta `banco` del iPad (ahora pide Tesorería), la columna y el inspector de la
  Mac y «Banco y libros» en Reportes. Visto en la Mac (sin fila, sin columna, sin Configuración ›
  Banco; el administrador sigue con todo) y en el iPhone con `testSecretariaNoVeBancoIPhone`. Las
  notas de secretaría de la bandeja se quedan, pero ya no se alcanzan. El servidor sigue
  dejándole **leer** las tablas del banco. Plan vencido (`-vigenciaForzada soloLectura`): lo mismo con la
  nota del plan, y «Actualizar» sigue (sincronizar es leer). **Fallo arreglado:** «Crear
  movimiento…» (⌥⌘N y el «+») seguía encendido para la secretaría. `SeccionMac.altaPermitida`
  existía desde el 21-sep pero nadie la llamaba: ahora la miran el menú y el «+», con Banco
  cerrado a la secretaría. De paso, Membresía ya respeta `administraPadron` en ⌥⌘N, como el «+»
  del iPhone. Sin «Renovar plan» en el inspector, por 3.1.3(f).
- **Visto de paso, no es del banco:** en la Mac la secretaría ve Tesorería en la barra lateral, y
  en Configuración «Acceso y áreas» y «Zona de riesgo» (el grupo General sí se filtra con
  `veAjuste`). En el iPhone no: ahí no tiene Tesorería ni Zona. El modo claro se vio
  con «Mi Iglesia».

## El logo y el color del banco (30-sep) · migración `20260930d`, función `banco` v10

Pedido por Iván. Plaid da el logo del banco (PNG de 152×152 en base64) y su color con
`/institutions/get_by_id` + `include_optional_metadata`. Se guardan en `banco_conexiones.logo` y
`color` al conectar; las conexiones de antes (logo nulo) los piden una vez, en «Actualizar».
`logo = ''` quiere decir «Plaid no tiene logo»: no se vuelve a preguntar.

- `LogoBanco` (en `Plataforma.swift`, compartido): el logo sobre blanco; sin logo, la inicial en
  blanco sobre el color del banco; sin color, la inicial en gris. Sustituye a la inicial de
  Ajustes › Banco en el iPhone, el iPad y la Mac. Local: `v30_bancoLogo` (reinicia el cursor
  de las conexiones para que bajen los dos campos).
- **En sandbox Plaid no manda logos** (ni el de Chase), pero sí el color: Chase sale «C» en
  `#095aa6`. El camino del logo se probó poniendo a mano un PNG en la conexión de «Mi Iglesia»
  (se pintó) y dejándola luego en `''`.

## Privacidad para producción (borrador, 1-oct)

Lo que hay que publicar **antes** de la versión que lleve el banco a producción. No se ha
tocado `tamio.church/privacidad.html` (rama `pages` de Tamio-app, la del 17-sep).

**Etiqueta de App Store: no cambia.** Las líneas, saldos y cuentas del banco son «Otra
información financiera», que ya se declara (vinculada, sin seguimiento, para funcionalidad).
LinkKit trae su propio manifiesto y solo declara el ID de usuario, que también se declara ya.
El teléfono que Plaid pide (y se puede saltar) lo recoge Plaid, no Tamio. Sí hay que poner al
día el comentario de `OtherFinancialInfo` en `Tamio/PrivacyInfo.xcprivacy` («y el banco»).

**Política: tres añadidos** en la parte «Tamio Church · la app con cuenta».

1. Una fila más en la tabla «Qué se envía, y a dónde»:

   > **El banco (opcional, solo EE. UU.)** · Si el administrador conecta la cuenta de la
   > iglesia: el nombre y el logo del banco; el nombre, los cuatro últimos dígitos, el tipo y
   > los saldos de cada cuenta; y sus movimientos (fecha, monto, cómo los escribe el banco,
   > comercio y si están pendientes). Ver «El banco».

   > **The bank (optional, US only)** · If the administrator connects the church's account:
   > the bank's name and logo; each account's name, last four digits, type and balances; and
   > its transactions (date, amount, the bank's description, merchant and whether pending).
   > See "The bank".

2. Un apartado nuevo, «El banco», después de «Cada iglesia ve solo lo suyo»:

   > Tamio puede comparar los libros de la iglesia con su cuenta del banco. Es opcional, solo
   > para iglesias en Estados Unidos, y lo activa el administrador. La conexión la hace
   > **Plaid Inc.**: el usuario y la contraseña del banco se escriben en la ventana de Plaid y
   > **Tamio nunca los ve ni los guarda**. Plaid nos da a cambio un permiso **de solo
   > lectura**, que se guarda únicamente en nuestro servidor; ningún aparato lo recibe.
   > **Tamio no mueve dinero**: no paga, no transfiere y no cobra desde esa cuenta.
   > Los movimientos del banco solo se usan para emparejarlos con lo que la iglesia apuntó. Los
   > ven el administrador y el tesorero; la secretaria no. Plaid trata esos datos según su
   > propia política: <https://plaid.com/legal/#end-user-privacy-policy>.
   > El administrador puede desconectar el banco cuando quiera, en Ajustes › Banco: Tamio deja
   > de leer la cuenta y se lo comunica a Plaid. Lo que ya se trajo se queda en los libros de
   > la iglesia, como el resto de su historia.

   > Tamio can compare the church's books with its bank account. It is optional, only for
   > churches in the United States, and the administrator turns it on. The connection is made
   > by **Plaid Inc.**: the bank username and password are typed into Plaid's window and
   > **Tamio never sees or stores them**. In exchange Plaid gives us **read-only** access,
   > which is kept only on our server; no device receives it. **Tamio does not move money**:
   > it doesn't pay, transfer or charge anything from that account.
   > Bank transactions are used only to match them with what the church recorded. The
   > administrator and the treasurer can see them; the secretary cannot. Plaid handles that
   > data under its own policy: <https://plaid.com/legal/#end-user-privacy-policy>.
   > The administrator can disconnect the bank at any time in Settings › Bank: Tamio stops
   > reading the account and tells Plaid. What was already brought in stays in the church's
   > books, like the rest of its history.

3. En «Terceros», después de Supabase:

   > **Plaid** — conecta la cuenta del banco de la iglesia, solo si el administrador lo
   > activa, y solo en modo lectura.

   > **Plaid** — connects the church's bank account, only if the administrator turns it on,
   > and read-only.

   Y en «Conservación y eliminación», a la lista de lo que se borra con la última cuenta:
   «…actas, cartas, comprobantes **y la conexión con el banco, que también se quita en
   Plaid**». Eso solo es cierto con `borrar-cuenta` nuevo desplegado (Tamio-app `335f681`).

**Lo que el texto da por hecho:** que la secretaria no ve el banco en el servidor
(`20260930e`, aplicada el 1-oct) y que borrar la cuenta lo suelta en Plaid (`borrar-cuenta`
v6, desplegada el 1-oct). Ya se puede publicar cuando Plaid apruebe.

## El cuestionario de seguridad (enviado el 5-oct-2026)

Lo llenó Iván en `dashboard.plaid.com` con Claude, sección por sección, **eligiendo siempre la
respuesta cierta aunque fuera la más floja**. Si Plaid pregunta algo, contestar con esto.

**La política:** `docs/SECURITY-POLICY.md` (en inglés, 11 secciones), escrita ese día para poder
decir que hay una. El PDF (`~/Desktop/Tamio-Information-Security-Policy.pdf`, dos páginas, de
Chrome sin cabecera) se subió en los **tres** campos que piden documento: la política de seguridad,
la de control de acceso (§4) y la de retención y borrado (§10). **La política compromete a:**
revisar dependencias y los avisos de Supabase cada mes y antes de cada versión, quién tiene acceso
cada trimestre, y la política y los proveedores cada año. Si se cambia, regenerar el PDF.

| Sección | Respuesta |
|---|---|
| Responsable | Ivan Garcia, Founder & Lead Developer, `ig07644@gmail.com` (no hay correo de grupo) |
| Política documentada | **Yes, documented… continuously matured** (con la política ya escrita) |
| Controles de acceso | Política documentada, **RBAC**, revisiones periódicas. **No:** desaprovisionamiento automático, zero trust, IAM centralizado, OAuth/TLS no humano |
| MFA para usuarios antes de Plaid Link | **No.** Se explicó: app de personal de la iglesia, Face ID opcional, solo el administrador abre Link (exigido en el servidor), solo lectura; **«planeamos TOTP opcional para administradores»** |
| MFA en sistemas críticos | **Yes, non-phishing-resistant** (TOTP en 1Password). Capturas subidas: Supabase (dos factores TOTP, **activados el 5-oct a las 22:52**) y GitHub (Enabled) |
| TLS 1.2+ | **Yes** |
| Cifrado en reposo de lo de Plaid | **Yes, ALL** (Supabase AES-256; iOS con protección de archivos; Mac con FileVault, confirmado por Iván) |
| Vulnerabilidades | Solo **EOL vigilado**. **No:** escaneos ni SLA de parches definido |
| Política de privacidad | **Yes, will be published when we go live**, `https://tamio.church/privacidad.html`. La app **no** la enlaza dentro (por eso no «displayed within the application»); la parte del banco está en «Privacidad para producción», sin publicar |
| Consentimiento | **Yes** (conectar es decisión explícita del administrador y Plaid Link pide el suyo) |
| Retención y borrado | **Yes** (§10 de la política; `desconectar` y `borrar-cuenta` sueltan el Item en Plaid) |

**Los huecos que Plaid puede pedir corregir**, por probabilidad: **(1) MFA para los usuarios**,
como mínimo TOTP para administradores (Supabase Auth lo trae; está prometido en la respuesta);
**(2)** que la app enlace los Términos y la Privacidad al crear cuenta o entrar; **(3)** un SLA de
parches escrito en la política (p. ej. críticas 7 días, altas 30) y algún escaneo (Dependabot,
el Security Advisor de Supabase).

## Las atestaciones (6-oct-2026)

Al aprobar, Plaid listó en Compliance Center › Data security nueve «Required attestations», una
por hueco del cuestionario, y quedaron todas **Attested**: Iván se comprometió a tenerlas. Plazo:
sin ver aún (abrir la flecha de una). Estado:

| Atestación | Estado |
|---|---|
| Tokens y certificados seguros | Ya se cumplía |
| Política de privacidad publicada | **Hecho 6-oct:** `tamio.church/privacidad.html` habla del banco y de Plaid en los dos idiomas (Tamio-app `pages`, `41e1d7b`) |
| Parches con SLA | **Hecho 6-oct** en la política 1.1: críticas 7 días, altas 30, el resto 90 |
| Escaneo de vulnerabilidades | **Hecho 6-oct:** Dependabot (alertas y actualizaciones de seguridad) en Tamio-iOS y Tamio-app, sin alertas abiertas; escaneo de secretos solo en Tamio-app (en un repo privado del plan gratis no existe); Advisors de Supabase cada mes por la rutina `trig_012BSJw1nqrdHAr2N76gDC7L` |
| Desaprovisionamiento automático | Escrito en la política 1.1 (procedimiento del mismo día); Iván es el único |
| Zero trust | Escrito en la política 1.1 |
| Identidad centralizada | Escrito en la política 1.1. La cuenta principal es la de Google (passkey y YubiKey). **Falta, en 1–2 semanas y antes de la 1.0.3:** conectar GitHub, Plaid y Vercel a ella («Sign in with Google») y entrar a Supabase con GitHub. Más adelante, si crece: `ivan@tamio.church` con Google Workspace |
| MFA robusto interno | Escrito en la política 1.1. **Hecho (8-oct, según Iván):** Google con passkey y YubiKey; GitHub, Supabase y Apple con 2FA y passkey; Plaid y Vercel con 2FA (código de app); todas las claves en 1Password, que se abre con YubiKey. **Completo** |
| **MFA en la app de los usuarios** | **Hecho 6-oct.** La app: verificación en dos pasos (TOTP) en Ajustes › Cuenta › Seguridad, y al entrar pide el código (`6f0ca79`, probado en el simulador). El servidor: `banco` v16 no abre la ventana de Plaid (`enlace`, también el navegador de la Mac, y `conectar-prueba`) a una cuenta con el factor si la sesión no es `aal2`: 403 «segundo-factor» (Tamio-app `plaid`, `b368544`; probado contra la v16 con una cuenta desechable). **Obligatorio para conectar el banco desde el 7-oct** (Iván): `banco` v17 contesta `segundo-factor-falta` a un administrador sin el factor (el rol se mira antes: un tesorero recibe `sin-permiso`), y la app lo mira antes de pedir el enlace y abre la hoja del alta con el motivo, y al terminar sigue sola hasta Plaid (probado en el simulador con una cuenta desechable, borrada). **Las iglesias de prueba también:** su administrador necesita el factor para conectar; las pruebas que conectan (`BancoIPadUITests`) tendrán que activarlo. La Mac de la tienda (1.0.4) no sabe del factor: hasta la próxima versión no conecta bancos, y hoy ninguna iglesia real tiene el banco encendido. El web no pide el código (repo del otro chat) |

La política 1.1 (`docs/SECURITY-POLICY.md`) y su PDF en el Escritorio, regenerado el 6-oct.

## El simulador del iPhone: segundo factor, Plaid y OAuth (6-oct-2026)

`pruebas/SegundoFactorYPlaidUITests.swift`, en el simulador «Tamio acceso limpio»
(`139E0B92…`), con una cuenta DESECHABLE (`ig07644+plaid-prueba@gmail.com`, iglesia puesta en
USD y con el banco encendido por SQL), borrada al final con `borrar-cuenta` y comprobado en la base
que no quedó usuario, iglesia, conexiones, llaves ni factores. La contraseña, solo por
`TEST_RUNNER_CLAVE_PRUEBA`; la prueba calcula el TOTP con el secreto que enseña la hoja.

**Visto con capturas:** activar, quitar y volver a activar el segundo factor; al entrar pide el
código, el malo se rechaza con su aviso (y el teclado sigue abierto: arreglado ese día), el bueno
entra; si la app se cierra a medias, al abrir vuelve a pedirlo. First Platypus se conecta desde
el iPhone (4 cuentas, se abre «Asignar cuentas») y se desconecta.

**OAuth en el iPhone: ARREGLADO el mismo 6-oct (ver abajo).** Lo que se vio antes: Con «Platypus OAuth Bank» la página del banco se abre
en la hoja de Safari y la propia Plaid avisa: «There are potential problems with your Link OAuth
integration: **redirect_uri is missing**». Así conectarán Chase, Wells Fargo y Bank of America en
producción. La Mac (Hosted Link en el navegador) no lo necesita. Hace falta, antes de la 1.0.3:
un enlace universal en tamio.church (`apple-app-site-association` y una página de vuelta), el
*Associated Domains* `applinks:tamio.church` en la app, la URL dada de alta en el panel de Plaid
(Developers › API › Allowed redirect URIs) y el secreto `PLAID_REDIRECT_URI` en la función
`banco`, que ya lo lee.

**Y otra cosa que salió ahí:** la pantalla de OAuth decía «…to help you **invest your money and
pay down debt**», no las frases elegidas el 6-oct («Track and manage your finances», «Do business
accounting…»). Mirar en Link › Link Customization que estén publicadas en la personalización que
usa la app.

El guion `pruebas/aparato.sh` se cortaba en seco (exit 149, sin una línea) con un simulador sin la
app instalada: arreglado con `|| true`, como el `cp` de debajo.

### OAuth en el iPhone, arreglado y probado (6-oct, noche)

- tamio.church sirve `https://tamio.church/plaid-oauth/` (página de vuelta, solo se ve sin la app)
  y `.well-known/apple-app-site-association` lleva `applinks` para `/plaid-oauth` (Tamio-app
  `pages`, `dc99966`). La app lleva `applinks:tamio.church` en `Config/Tamio.entitlements`.
  LinkKit 7 completa la vuelta solo: no hizo falta código Swift.
- Iván dio de alta `https://tamio.church/plaid-oauth` en Plaid (Developers › API › Allowed
  redirect URIs) y el secreto `PLAID_REDIRECT_URI` en Supabase (en ese orden: al revés, Plaid
  rechaza crear la ventana).
- **Probado en el simulador** con otra cuenta desechable (`ig07644+oauth-prueba`, borrada después;
  base limpia): ya no sale «redirect_uri is missing»; el sandbox de «Platypus OAuth Bank» pide
  entrar, código, elegir cuentas y aceptar términos, **vuelve a la ventana de Plaid dentro de
  Tamio** y queda conectado (Plaid Checking ••0000, $110.00). `TEST_RUNNER_SOLO_OAUTH=1` corre
  solo esta parte.
- Falta verlo en un iPhone de verdad y con un banco real en producción (fase 7).

## Lo que queda por decidir

- **Precio:** si es parte del plan completo o un extra. Depende de lo que cobre Plaid.
- **Iglesias vencidas:** si se deja de sincronizarlas (ver «Lo que hay que tocar»).
- ~~Cuántos meses hacia atrás~~ **Decidido (29-sep): desde el día 1 del mes en que se conecta.**
- ~~Quién conecta~~ **Decidido (28-sep): solo el administrador.** El tesorero empareja y actualiza,
  pero no conecta ni desconecta.
- ~~Qué cuentas~~ **Decidido (28-sep): cheques, ahorro y tarjeta de crédito.**
- **Privacidad:** la etiqueta de App Store y `privacidad.html` tienen que declarar los datos
  financieros del banco **antes** de la versión que lo lleve.
