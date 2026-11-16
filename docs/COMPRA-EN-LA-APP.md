# Pagar sin salir de la app · plan (12-nov-2026)

La suscripción de Tamio se podrá comprar dentro de la app (iPhone, iPad y Mac) con la compra
integrada de Apple (StoreKit 2), **además** de en tamio.church (Lemon Squeezy), que no se cierra.

## Decidido por Iván (12-nov)

| | |
|---|---|
| Precio en la tienda | **Más caro que el web**: $29.99/mes y $299.99/año (el web: $23.99 y $239.99). Apple se queda el 15 % (Small Business Program). Se pensó en $27.99/$279.99, pero App Store Connect no ofrece $27.99 para esta suscripción (12-nov). |
| Quién compra | **Solo el administrador.** Tesorero, secretaria y solo lectura ven el plan, no el botón. |
| Alcance | **Solo iglesias que ya existen.** Crear iglesia desde la app queda para después. |
| Prueba | **14 días gratis** (oferta de introducción de Apple: una vez por Apple ID y grupo). |

**Pendiente de decidir:** el precio de la tienda desde el 1-ene-2027, cuando el web suba a
$39.99/$399.99 (propuesta: $45.99/$459.99, «conservar el precio» a los suscritos, como promete el web).

## Cómo funciona

1. **El producto.** Un grupo de suscripción «Tamio» con dos productos, el mismo plan «completo»:
   `church.tamio.native.completo.mensual` y `church.tamio.native.completo.anual`, los dos con la prueba
   de 14 días. Como iPhone, iPad y Mac son una sola ficha (`church.tamio.native`), una compra vale en
   los tres (Compra Universal).
2. **La compra es de la iglesia, no de la persona.** Se compra con `appAccountToken` = id de la iglesia
   (`iglesias.id`, un UUID). El servidor solo acepta la compra si ese token es una iglesia donde quien
   llama es administrador.
3. **La app avisa al servidor** al terminar la compra (y con cada `Transaction.updates`): manda la
   transacción firmada (JWS) a una función nueva, **`apple-suscripcion`**, con la sesión de Supabase.
4. **Apple avisa al servidor** de lo demás —renovaciones, cobro fallido, cancelación, reembolso,
   vencimiento— con las App Store Server Notifications V2, a la misma función.
5. **La función no se fía de lo que llega**: de la app y del aviso solo saca el número de la
   transacción y le pregunta el estado a Apple (App Store Server API, `Get All Subscription Statuses`,
   con la clave de compras integradas de Iván; primero producción y, si Apple no la conoce, sandbox).
   Un aviso inventado solo provoca una consulta más. Luego escribe lo de siempre en `iglesias`: `plan = completo`, `sub_estado` (`prueba` | `activa` |
   `vencida`) y `sub_vence` (fin del periodo). La app no cambia su regla de vigencia: gracia de 10 días
   y luego solo lectura. Nada de eso lo escribe la app: el disparador de `20260908_el_plan_lo_mueve_el_servidor.sql` ya lo congela.

## Lo que hay que construir

### Servidor (migración + función; los aplica/despliega Iván, como siempre)
- Migración `20261112_suscripcion_de_apple.sql`: columna `iglesias.sub_origen` (`web` | `apple` |
  `cortesia`) y tabla `suscripciones_apple` (`original_transaction_id` único, `church_id`, producto,
  `expira`, `entorno`, estado, `updated_at`), solo `service_role`. El disparador que congela el plan
  también congela `sub_origen`.
- Función `apple-suscripcion` (Deno): las dos entradas de arriba. Sandbox y producción.
- **Que los dos cobros no se pisen.** `pago-webhook` (Lemon Squeezy) no baja a «vencida» una iglesia con
  `sub_origen = apple` vigente, ni Apple una con `web` vigente. Y la app **no ofrece comprar** si la
  iglesia ya paga en el web: así nadie paga dos veces.
- Las cortesías no cambian: una iglesia con cortesía ve el plan pero no necesita comprar (si compra,
  pasa a `apple`).

### App (tres aparatos, cada uno con su pantalla)
- En `Tamio/Support` (compartido; en un archivo que ya exista, o uno nuevo añadido al `.pbxproj` a mano, sin `xcodegen`): productos, escucha de `Transaction.updates`, envío
  al servidor y refresco del plan.
- La pantalla de compra: **`SubscriptionStoreView`** de StoreKit (iOS 17+/macOS 14+). Trae el
  precio, la prueba, «Restaurar compras» y los enlaces de Términos y Privacidad que exige la 3.1.2,
  en el idioma del aparato. Va con el verde de Tamio y el texto del plan.
- Dónde: la fila **Plan** de Ajustes (iPhone, iPad, Mac) y las **franjas de gracia y solo lectura**,
  que hasta hoy no decían dónde renovar (3.1.3(f)) y ahora llevan «Suscribirse» para el
  administrador. «Gestionar suscripción» (`manageSubscriptionsSheet` en iOS; el enlace de la App Store
  en el Mac) cuando el origen es Apple.
- `Tamio.storekit`: el archivo de configuración para probar en el simulador y el Mac sin la tienda.

### Papeles
- `docs/APP-STORE.md` «El modelo de venta»: deja de apoyarse en 3.1.3(c)/(f); ahora hay compra
  integrada. Fuera de EE. UU. la app no puede decir que en el web es más barato.
- Privacidad de la ficha: añadir **Compras · Historial de compras** (vinculado, no rastreo).
- Nota al revisor: cómo llegar a la compra con la cuenta de revisión (New Life Church tiene cortesía:
  la pantalla de compra tiene que verse igual).
- Manual (capítulo de la cuenta) y tamio.church.

## Lo hecho el 12-nov (sin commitear, sin desplegar)

| Pieza | Dónde | Estado |
|---|---|---|
| Migración `sub_origen` + `suscripciones_apple` + disparador | Tamio-iOS `supabase/migrations/20261112_la_suscripcion_de_apple.sql` | escrita; **la aplica Iván**. El relleno, comprobado contra los datos de hoy: cortesías → `cortesia`, `+cliente1` (vencida del web) → `web` |
| Función `apple-suscripcion` | Tamio-app `main` (copia en `~/Desktop/Tamio-app-main`) | escrita; JWT ES256 y la regla `decidir` probadas con Node (15/15); **sin probar contra Apple** |
| `pago-webhook` | Tamio-app `main` | apunta `sub_origen = web` y no deja vencida a una iglesia con Apple vigente |
| App: `subOrigen` (v38), `SuscripcionApple.swift`, la hoja, Ajustes y franjas | Tamio-iOS `mac-target` | **compila iOS y Mac**; nada visto en pantalla todavía |
| `Tamio.storekit` | raíz del repo | para probar desde Xcode (Product › Scheme › Edit Scheme › Run › Options › StoreKit Configuration) |

**Falta:** ver la hoja y las filas en pantalla (con los productos ya creados en App Store Connect, en
sandbox); desplegar y probar la función con una compra de sandbox; la nota al revisor, la privacidad
de la ficha, `APP-STORE.md` y el manual.

## Lo que hace Iván en App Store Connect
0. ~~Acuerdo de apps de pago y Small Business Program~~: **hechos y aprobados (12-nov).**
3. **La app › Subscriptions:** grupo «Tamio» y los dos productos de arriba con sus precios, la oferta
   de introducción «Free · 2 weeks», y nombre y descripción en es-MX y en-US.
4. **App Information › App Store Server Notifications:** la URL de `apple-suscripcion` en
   Production y Sandbox, **Version 2**.
5. **Users and Access › Sandbox:** un probador de sandbox para comprar sin pagar.
6. **Users and Access › Integrations › In-App Purchase:** generar una clave. Se baja UNA vez el
   `.p8`; con su Key ID y el Issuer ID van a los secretos `APPLE_IAP_*` de la función (ver su cabecera).

## 15-nov: puesto en marcha y en revisión

Todo lo de arriba **hecho**: productos y avisos en App Store Connect, secretos, migración
aplicada, `apple-suscripcion` y `pago-webhook` desplegadas, compra de sandbox de punta a punta en
el iPhone (compra, avisos y cancelación) y la **1.2.0 (2026111501) de iOS y Mac en revisión**
con el grupo y las dos suscripciones. Detalle en `CONTEXTO.md` §0.-69.

**Queda:** ver una compra con los 14 días gratis (`prueba`, con un probador nuevo); al aprobarse,
devolver New Life Church a cortesía para siempre; el manual y tamio.church; el precio de la
tienda desde el 1-ene-2027.
