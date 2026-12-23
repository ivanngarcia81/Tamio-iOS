# Crear cuenta desde la app · encargo de diseño

Escrito el 22-dic-2026 para pedírselo al diseño. Es la pantalla que le falta a Tamio en la
App Store: hoy la app **solo deja entrar con una cuenta que ya exista**, y una iglesia
nueva que baja la app no tiene por dónde empezar. No se la puede mandar a tamio.church a
registrarse, porque fuera de EE. UU. Apple no deja llevar a la web donde se paga (3.1.1).

Va para **los tres aparatos**: iPhone, iPad y Mac. **Cada uno tiene su propia forma**, no
son copias el uno del otro. En español e inglés, en claro y oscuro, con la letra grande de
Tamio (`prefs.tamano`) y la de accesibilidad del sistema.

**Cada pantalla lleva un código (R1, R2…)**: que el handoff los use, para comprobar después
que no falta ninguna.

**Lo que pedimos de vuelta:** las pantallas de abajo con sus estados (vacío, escribiendo,
error, enviando) y **notas al pie que expliquen cada regla**, porque se copian palabra por
palabra.

> **Pendiente de Iván (22-dic).** Este encargo supone lo recomendado en el chat:
> (1) el correo se confirma con un **código de 6 dígitos dentro de la app**, no con un
> enlace; (2) la hoja de suscripción de Apple sale **al terminar de configurar la iglesia**,
> y sin suscripción la iglesia queda en **solo lectura**. Si Iván decide otra cosa, cambian
> R2 y R4.

---

## El recorrido completo

```
Puerta de acceso ──«Crear cuenta»──▶ R1 Datos ──▶ R2 Código del correo ──▶ R3 Configura tu iglesia
                                                                                   │
                         Dentro de Tamio ◀── (suscrito, con 14 días gratis) ◀── R4 Suscripción
                                │
                                └─▶ Ajustes › Usuarios: invitar a la tesorera o al secretario (ya existe)
```

Quien crea la cuenta queda como **administrador** de su iglesia nueva. Las personas que
invite después **no pasan por aquí**: bajan la app y entran con su correo desde la puerta,
como hoy.

## Lo que ya existe y no se rediseña

- **La puerta de acceso** (`AccesoView` en iPhone/iPad, `AccesoMac` en el Mac), con la
  bienvenida animada del iPhone y el iPad. Solo se le añade la entrada a «Crear cuenta»
  (ver R0).
- **R3 «Bienvenido a Tamio · Configura tu iglesia en un minuto»** (`ConfiguracionInicialView`)
  en iPhone e iPad: nombre, ciudad y moneda. **El Mac no la tiene**: hay que dibujarla.
- **R4, la hoja de suscripción de Apple** (`SuscripcionApple.swift`, `SubscriptionStoreView`):
  la pinta StoreKit, con precio, prueba de 14 días, «Restaurar compras», Términos y
  Privacidad. El diseño solo pone la cabecera (verde de Tamio y el texto del plan) y decide
  qué pasa con «Ahora no».
- **La recuperación de contraseña** (`RecuperarClaveView`, `RecuperarContrasenaMac`): es el
  modelo de R2, porque ya pide un código de 6 dígitos del correo. Conviene que R2 se le
  parezca, para que la persona reconozca el gesto.

---

## R0 · La entrada a «Crear cuenta» en la puerta

Debajo de «Entrar», una sola línea para quien todavía no tiene cuenta. Algo como
«¿Tu iglesia es nueva en Tamio? **Crear cuenta**» / «New to Tamio? **Create an account**».

- Tiene que leerse como secundaria: quien ya tiene cuenta no debe dudar de qué tocar.
- **Nota para el pie:** los invitados por su iglesia **no** crean cuenta. Entran con su
  correo y su contraseña. Si alguien invitado toca «Crear cuenta» con su correo, R1 le dice
  que ya tiene cuenta (ver los errores).

## R1 · Tus datos

### Los datos (los guarda el servidor, no la app)
| Campo | Regla | A dónde va |
|---|---|---|
| Tu nombre | obligatorio | `perfiles.nombre` |
| Nombre de la iglesia | obligatorio | `iglesias.nombre` (nace con él) |
| Correo | obligatorio, formato de correo | la cuenta |
| Contraseña | **al menos 8 caracteres, con una minúscula, una mayúscula, un número y un símbolo** (la regla del proyecto, la misma de la recuperación) | la cuenta |

- Con **el ojo** para ver la contraseña, como en la puerta. Es el motivo más común de «no
  puedo entrar».
- La regla de la contraseña **se ve antes de equivocarse**, no solo como error. Lo ideal es
  que cada parte se vaya marcando al cumplirse.
- Un botón principal, «Continuar» / «Continue», apagado hasta que todo está bien.
- **Una línea legal** bajo el botón: al continuar aceptas los Términos y la Política de
  privacidad (enlaces a tamio.church/terminos y /privacidad, que no son la página de pago).
- **«Ya tengo cuenta · Entrar»** para volver a la puerta.

### Estados
- Vacío; escribiendo (la regla de la contraseña viva); enviando (el botón con su rueda,
  todo bloqueado).
- **Error · el correo ya tiene cuenta:** «Ese correo ya tiene una cuenta en Tamio.
  [Entrar] · [Olvidé mi contraseña]». Sirve también para los invitados.
- **Error · sin conexión** y **error del servidor**: un aviso dentro de la pantalla, sin
  perder lo escrito.

## R2 · El código del correo

«Te mandamos un código a **correo@iglesia.org**». Seis cajas o un campo de 6 dígitos, con
el autorrelleno del código desde Mail (iOS lo ofrece encima del teclado).

- **«Reenviar el código»**, apagado unos segundos después de cada envío, con la cuenta atrás
  a la vista.
- **«Cambiar el correo»**, que vuelve a R1 con todo lo escrito.
- Una línea de ayuda: «Si no llega, mira en Correo no deseado».
- Al acertar el código **ya se está dentro**: va directo a R3, sin pedir la contraseña otra
  vez.

### Estados
- Esperando; comprobando; **código incorrecto** (las cajas se vacían y se dice en palabras,
  no solo en rojo); **código caducado** («Ese código ya no vale. Te mandamos otro»);
  reenviado («Te mandamos un código nuevo»).

## R3 · Configura tu iglesia

La pantalla que ya existe en iPhone e iPad, con un cambio: **el nombre de la iglesia ya
viene escrito** (de R1), y la persona solo revisa y añade ciudad y moneda (USD por
defecto). Sale **una vez**, justo después del registro.

- **Mac:** dibujarla. Puede ser un paso del mismo panel de registro, no hace falta que sea
  una ventana aparte.
- Lo que se cambie aquí se puede cambiar después en Ajustes › Iglesia; que la pantalla lo
  diga, como ya dice la de iPhone.

## R4 · La suscripción

La hoja de Apple, tal como es. Solo dos cosas de diseño:

1. **La cabecera** sobre la hoja: el verde de Tamio, «Empieza tus 14 días gratis» / «Start
   your 14-day free trial» y una línea de lo que incluye el plan. **Sin mencionar
   tamio.church ni otro precio** (fuera de EE. UU. no se puede decir que en el web es más
   barato).
2. **«Ahora no»**: la persona entra a Tamio igual, pero en **solo lectura**. La franja de
   arriba que ya existe para la suscripción vencida cambia de texto para una iglesia que
   nunca se suscribió: no «Vencida», sino «Empieza tus 14 días gratis · [Suscribirse]».
   Hay que dibujar ese texto en los tres aparatos.

---

## Cómo es cada aparato

- **iPhone.** «Crear cuenta» es **una pantalla, no una hoja**: entra desde la puerta con
  «‹ Entrar» para volver, título grande y lista agrupada inset con encabezado y pie, como
  la pantalla «Crear cuenta» del web en el iPhone (`Login.tsx`, `login-ios--claro`). R1 →
  R2 → R3 se empujan una tras otra. Que quepa en un iPhone SE con el teclado abierto: la
  pantalla se desplaza, no recorta.
- **iPad.** La puerta del iPad es una tarjeta centrada sobre el verde. «Crear cuenta» vive
  **dentro de esa misma tarjeta** (cambia su contenido, con «‹ Entrar»), en vertical y en
  horizontal, y también en Split View estrecho.
- **Mac.** La puerta es `AccesoMac`. «Crear cuenta» abre **un panel en la misma ventana**,
  como `RecuperarContrasenaMac`, con sus pasos R1 → R2 → R3 y los botones de macOS abajo a la
  derecha («Cancelar» / «Continuar», con Intro como predeterminado y Esc para cancelar). Con
  el tabulador recorriendo los campos en orden.

## Accesibilidad (las tres)

- Letra grande: todo se apila y se desplaza; ninguna etiqueta se corta.
- VoiceOver: cada caja del código se anuncia «dígito 1 de 6»; los errores se anuncian al
  aparecer.
- El error nunca es solo color.

## Lo que la app manda al servidor (para no diseñar campos de más)

Solo `signUp(correo, contraseña, datos: nombre, iglesia, origen = "app")` y después el
código. **No se piden** teléfono, dirección, rol ni método de pago: el rol es siempre
administrador, y el pago lo hace Apple en R4.
