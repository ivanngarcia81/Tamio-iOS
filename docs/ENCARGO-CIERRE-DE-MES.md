# Cierre de mes · encargo de diseño

Escrito el 23-dic-2026 para pedírselo al diseño. Es una función nueva de Tesorería
para **los tres aparatos**: iPhone, iPad y Mac. Cada aparato tiene su propia forma; no
son copias uno del otro. En español e inglés, en claro y oscuro, con la letra grande de
Tamio y la de accesibilidad del sistema.

**Cada pantalla lleva un código (C1, C2…)**: que el handoff los use, para comprobar
después que no falta ninguna.

**Lo que pedimos de vuelta:** las pantallas de abajo con sus estados, en los tres
aparatos, y **las notas al pie que expliquen cada regla**, porque se copian palabra por
palabra.

## Qué es

Hoy Tamio empareja el banco con lo apuntado y enseña si cuadra **hoy**. Falta lo que
pide una junta o un auditor: **«octubre está revisado, cuadra con el estado de cuenta,
lo firmaron dos personas y ya no se puede cambiar»**.

Cerrar un mes hace tres cosas:

1. **Comprueba** cada cuenta contra su estado de cuenta (el PDF o papel del banco).
2. **Deja constancia**: saldos, partidas pendientes, quién lo cerró, quién lo firmó y un
   PDF.
3. **Bloquea** el mes: nadie cambia sus cifras sin reabrirlo, y reabrirlo queda escrito.

## Quién hace qué

| | Preparar y conciliar | Cerrar (1.ª firma) | Segunda firma | Reabrir |
|---|---|---|---|---|
| **Administrador** | sí | sí | sí, si no lo cerró | sí |
| **Tesorero** | sí | sí | sí, si no lo cerró | no: el botón sale apagado y dice por qué |
| **Secretaria** | no | no | no | no |

- La secretaria no ve el cierre ni el banco. En Reportes solo ve si el mes está cerrado.
- **Suscripción vencida (solo lectura):** se ve todo y se exporta el PDF; los botones de
  escribir salen apagados.
- **Sin conexión:** se ve lo último que se calculó y se puede seguir escribiendo saldos y
  notas; los totales se ponen al día al volver la conexión. **Cerrar, firmar y reabrir
  piden conexión**, porque la cuenta y el bloqueo los hace el servidor.

## Los estados de un mes

**Abierto → En preparación → Falta la segunda firma → Cerrado**, y **Reabierto** si se
vuelve atrás. Hacen falta cinco marcas que se distingan sin depender solo del color.

- Con «Falta la segunda firma» el mes **ya está bloqueado**.
- Los meses se cierran **en orden**: no se cierra octubre con septiembre abierto.
- Solo se reabre **el último cerrado**. Para llegar a agosto hay que reabrir antes
  octubre y septiembre.
- El mes en curso no se puede cerrar hasta que termina.
- **El primer cierre bloquea también todo lo anterior**: cambiar un gasto de agosto
  movería el saldo con el que empezó octubre.
- El mes va por la **hora de la iglesia (Eastern)**, como los aportes: una ofrenda del 31
  a las 9 de la noche es de ese mes.

## Los datos que hay

**De cada cuenta** (cheques, ahorro o tarjeta):
- **Saldo inicial del estado de cuenta.** Sale solo del cierre anterior; se escribe a
  mano la primera vez.
- **Entradas y salidas del banco** en el periodo: las trae Plaid.
- **Saldo final del estado de cuenta** y su **fecha de corte**: los escribe la persona.
  La fecha viene puesta en el último día del mes y se puede cambiar, porque las tarjetas
  suelen cortar otro día.
- **Lo que falta por resolver**: líneas del banco sin apuntar y diferencias sin explicar.
- **Partidas pendientes a esa fecha**: depósitos en tránsito y cheques o pagos sin
  cobrar, con fecha, folio, persona, monto y cuántos días llevan.

**De la iglesia entera:** saldo de los libros al empezar, ingresos, gastos y saldo al
terminar; **efectivo y cheques por depositar**; y los saldos por fondo, si hay fondos.

**Del cierre:** quién y cuándo cerró, quién y cuándo firmó, una nota, el número de
versión y, si se reabrió, quién, cuándo y por qué.

### Las cuentas que hay que enseñar

Cada cuenta tiene que pasar dos pruebas:

    1. saldo inicial + entradas − salidas = saldo final del estado de cuenta
    2. ninguna línea del banco de ese periodo sin apuntar o sin explicar

Y con eso sale su saldo en los libros:

    saldo del banco + depósitos en tránsito − cheques y pagos sin cobrar = saldo en libros

Al final, la iglesia entera:

    cuentas − lo que se debe en tarjetas + efectivo y cheques por depositar = saldo de los libros

### Un ejemplo que cuadra (usar estas cifras)

Octubre de 2026, iglesia con una cuenta de cheques y una tarjeta.

| Cuenta de cheques ••4821 | |
|---|---:|
| Saldo inicial del estado de cuenta | $12,450.00 |
| Entradas | $8,320.00 |
| Salidas | −$6,915.40 |
| **Saldo final del estado de cuenta (31 oct)** | **$13,854.60** |
| Depósito en tránsito: corte del 31 oct | $1,240.00 |
| Cheque 1042 sin cobrar | −$350.00 |
| Cheque 1047 sin cobrar | −$125.00 |
| **Saldo en libros** | **$14,619.60** |

| La iglesia entera | |
|---|---:|
| Cuenta de cheques ••4821 | $14,619.60 |
| Tarjeta Visa ••0044, lo que se debe | −$620.35 |
| Efectivo y cheques por depositar | $180.00 |
| **Total** | **$14,179.25** |

| Los libros | |
|---|---:|
| Saldo al empezar octubre | $12,765.90 |
| Ingresos | $8,215.00 |
| Gastos | −$6,801.65 |
| **Saldo al 31 de octubre** | **$14,179.25** |

Para el caso **que no cuadra**: la persona escribe $13,809.60 como saldo final. Faltan
**$45.00**, y es un cargo del banco que no llegó a Tamio.

---

## Las pantallas

### A. El camino normal

- **C1 · Tesorería › Cierre de mes.** Los meses de un año con su estado, y el que toca
  cerrar destacado arriba con su botón. Un mes cerrado enseña su saldo, quién lo cerró y
  quién lo firmó. Selector de año. Es una entrada nueva: mosaico en el Tesorería del
  iPhone, y fila en la barra lateral del iPad y del Mac, con insignia si hay un mes por
  cerrar o por firmar.
- **C2 · Preparar el mes.** La lista de lo que hay que resolver, con lo hecho marcado y
  cada renglón llevando a su sitio:
  1. **Por revisar:** movimientos de ese mes que esperan visto bueno.
  2. **Cortes:** los de ese mes sin depositar o sin su segunda firma.
  3. **Cada cuenta del banco:** conciliada o no (abre C3).
  4. **Efectivo y cheques por depositar:** lo que dice Tamio y lo que se contó (abre C6).
  5. **La iglesia entera cuadra** (abre C7).

  Hay que distinguir **lo que impide cerrar** de **lo que solo avisa**, como un gasto sin
  comprobante. Se puede dejar a medias y seguir otro día, u otra persona.
- **C3 · Conciliar una cuenta.** Arriba, saldo final y fecha de corte, que se escriben con
  el estado de cuenta en la mano. Debajo, la cuenta de la prueba 1 y la **diferencia**,
  que se recalcula al escribir y es lo más visible de la pantalla. Luego, lo que falta por
  resolver y las partidas pendientes. Estados: sin escribir el saldo, no cuadra, cuadra
  pero quedan líneas sin apuntar, y **conciliada**. En la tarjeta el saldo es lo que se
  debe.
- **C4 · Partidas pendientes.** Los depósitos en tránsito y los cheques sin cobrar de la
  cuenta. Los que vienen de un mes anterior se distinguen, y **los de más de 90 días**
  llevan aviso. Cada una abre su movimiento.
- **C5 · «No cuadra: faltan $45.00».** La ayuda para encontrarlo: un movimiento de ese
  mismo monto, uno de la mitad (puesto con el signo al revés), líneas sin apuntar que
  suman eso, y revisar el saldo inicial. Con salidas: ir a la línea, apuntar lo que falta,
  o actualizar el banco. **No hay botón de «ajustar para que cuadre»**, y una nota dice
  por qué.
- **C6 · Contar el efectivo.** Hoja pequeña: lo que Tamio dice que hay por depositar, lo
  que se contó y la diferencia, con una nota obligatoria si la hay. **Cuenta el efectivo y
  también los cheques recibidos** que aún no fueron al banco. En el primer cierre Tamio no
  tiene con qué comparar: solo se escribe lo contado.
- **C7 · La iglesia entera.** Las cuentas, la tarjeta y la caja a un lado; los libros al
  otro; y **«Sin explicar»**, que debe ser $0.00. Lleva un renglón «Cuentas que no están
  conectadas», que se escribe a mano. Si no da cero, se puede cerrar **escribiendo el
  motivo**, y ese motivo sale en el PDF. Si ya venía de un mes anterior, se enseña aparte
  («$100.00 vienen de septiembre») y no se vuelve a preguntar. Con fondos, los saldos por fondo y su total.
- **C8 · Revisar y cerrar.** El resumen de todo, una nota opcional y qué va a pasar: el
  mes queda bloqueado. La primera firma es de quien cierra.
- **C9 · La segunda firma.** Lo que ve quien firma: el mismo resumen, y dos botones,
  **Firmar** y **Devolver con una nota**. Quien cerró no puede firmar también la segunda.
  Si en la iglesia solo hay una persona con acceso a Tesorería, se cierra con una firma y
  el PDF lo dice.
- **C10 · Un mes cerrado.** Todo lo anterior, solo para mirar: saldos, cuentas, partidas,
  firmas, versión e historial (cerrado, reabierto, vuelto a cerrar). Acciones: ver el PDF,
  compartir, imprimir y reabrir.
- **C11 · Reabrir.** Confirmación con **motivo obligatorio**. Dice que las firmas se
  anulan y que el cierre anterior **se guarda**: el nuevo será la versión 2.

### B. El bloqueo en el resto de la app

Mostrado sobre las pantallas tal como están hoy; solo se diseña lo que se añade.

- **C12 · El candado en lo que ya existe.** Una marca pequeña de «Mes cerrado» y las
  acciones apagadas, con una frase que explique qué hacer, en:
  - la ficha de un ingreso o un gasto, y su ⋯ en la lista;
  - un corte y un depósito;
  - una línea del banco ya emparejada;
  - un traspaso entre fondos;
  - el saldo de apertura de la iglesia (Ajustes › Iglesia) y el de un fondo: cambiarlos
    movería todos los meses cerrados.

  **En un mes cerrado sí se puede** añadir o ver un comprobante, escribir una nota, ligar un
  aporte a su persona, dar la segunda firma de un corte, depositar en un mes abierto lo que
  quedó por depositar y emparejar un cheque que se cobra después.
- **C13 · Una fecha de un mes cerrado al capturar.** En la hoja de alta, al crear un gasto
  desde el banco, en los recurrentes y al importar un CSV: el aviso y sus dos salidas,
  **usar una fecha del mes abierto** o, si es administrador, **reabrir el mes**. En el CSV
  dice cuántas filas son y deja importar las demás.
- **C14 · Algo no entró porque el mes ya estaba cerrado.** Pasa si alguien anotó un gasto
  sin conexión y mientras tanto se cerró el mes. **No se pierde**: aparece en Por revisar,
  con las mismas dos salidas.
- **C15 · El banco cambió algo de un mes cerrado.** El banco puede corregir o quitar una
  línea después. El mes sigue cerrado, pero lleva el aviso «El banco cambió 1 línea», con
  el antes y el después.

### C. Lo que se ve alrededor

- **C16 · Reportes.** En el Estado financiero del mes, en pantalla y en PDF: **«Cerrado
  el 5 nov»** o **«Provisional: el mes no está cerrado»**. Una entrada para el PDF del
  cierre (en el iPhone, una hoja más del estante). Y en «Exportar para QuickBooks», un
  aviso si el mes no está cerrado.
- **C17 · Avisos.** Tarjeta en Inicio, «Octubre está listo para cerrar», y dos avisos en
  Por revisar: «Falta la segunda firma de octubre» y los de C14 y C15.
- **C18 · El PDF «Cierre de mes».** Es lo que se lleva a la junta:
  1. membrete, mes, versión y estado;
  2. una hoja por cuenta con la conciliación (la tabla del ejemplo) y sus partidas
     pendientes, una por una;
  3. la iglesia entera, el efectivo y los fondos;
  4. notas y motivos, si los hay;
  5. las dos firmas, con nombre, cargo, fecha y la línea para firmar a mano.

  Con marca de agua «Provisional» si falta la segunda firma. El PDF «Conciliación
  bancaria» que ya existe, con las parejas una por una, se queda como anexo.
- **C19 · El Registro.** Cómo se leen: mes cerrado, firmado, devuelto, reabierto (con el
  motivo) y vuelto a cerrar.

### D. La primera vez y los casos raros

- **C20 · La primera vez.** Explica en dos líneas para qué sirve y pregunta **desde qué
  mes** se empieza. Los anteriores quedan como «Antes del primer cierre», sin conciliar
  uno por uno. Después pide el saldo inicial de cada cuenta y los cheques y depósitos que
  ya venían pendientes.
- **C21 · Sin banco conectado.** Se puede cerrar igual: sin C3 a C5, con el saldo de cada
  cuenta escrito a mano en C7. La pantalla y el PDF dicen claro **«Sin conciliar con el
  banco»**. Es el caso de las iglesias que no trabajan en dólares y de las que no quieren
  conectar el suyo.
- **C22 · El banco no está listo.** Todavía trae el historial, pide volver a entrar, o el
  historial empieza a mitad del mes. Qué se ve en C3 y qué se puede hacer. La salida es
  **«Cerrar esta cuenta sin conciliar»**: se escribe su saldo a mano y el PDF lo dice.
- **C23 · Dos personas a la vez.** Dos avisos: «Alguien ya cerró este mes» y «Las cifras
  cambiaron mientras lo revisabas», que vuelve al resumen con lo nuevo.

---

## La forma en cada aparato

| | iPhone | iPad | Mac |
|---|---|---|---|
| C1 | lista empujada desde el mosaico | lista y detalle | lista y detalle, con el año en la barra |
| C2 | pasos en vertical | en el detalle | en el detalle |
| C3–C5 | una pantalla; la diferencia siempre visible con el teclado abierto | dos columnas: el estado de cuenta y lo pendiente | dos columnas, y todo con el teclado |
| C6, C8, C9, C11 | hoja | hoja | hoja |
| C7 | apilado | dos lados | dos lados |
| C10 | pantalla | detalle | detalle |
| C18 | vista previa que ya existe | igual | igual |

## Qué NO se diseña

- **La bandeja del Banco ni la hoja de emparejar:** ya existen; C3 lleva a ellas.
- **Leer el PDF del estado de cuenta:** en esta versión el saldo se escribe a mano.
- **Marcar movimientos uno por uno contra un papel**, para quien no conecta el banco.
- **El cierre del año.** Son doce meses cerrados; si hace falta, irá después.

## Lo que ya decidió Iván (23-dic)

1. **Dos firmas**, con el mes ya bloqueado desde la primera; una sola si no hay nadie más
   con acceso a Tesorería.
2. **Reabre solo el administrador**, con motivo escrito.
3. **Se puede cerrar sin banco**, y el PDF lo dice.
4. **No se cierra con una cuenta que no cuadra.** La diferencia de la iglesia entera (C7)
   sí, con motivo escrito.
5. **Cerrar no es obligatorio.** Quien no lo use no ve nada distinto, salvo la entrada en
   Tesorería: ni avisos ni «Provisional» hasta el primer cierre.

## Preguntas que el diseño puede devolver

Si algo no cabe o no tiene sentido, que lo diga en el handoff en vez de resolverlo por su
cuenta.
