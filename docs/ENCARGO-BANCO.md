# «Banco» · encargo de diseño

Escrito el 28-sep-2026 para pedírselo al diseño. Es para **los tres aparatos**:
Mac, iPad e iPhone. Cada uno tiene su propia forma; no son copias el uno del
otro. En español e inglés, y en claro y oscuro, como el resto de la app.

El plan técnico está en `docs/PLAID.md`. Aquí solo va lo que hace falta para
diseñar.

## Qué es

Tamio ya apunta cada ingreso, cada gasto y cada depósito de la iglesia. Con
«Banco», la iglesia **conecta su cuenta del banco** (a través de Plaid, un
servicio que usan muchas apps de finanzas en Estados Unidos) y Tamio compara lo
apuntado con lo que de verdad entró y salió de la cuenta.

Lo que le interesa al tesorero y al auditor es **lo que no cuadra**:

- **En el banco y no en Tamio:** una comisión, un cargo automático o un gasto
  que nadie apuntó.
- **En Tamio y no en el banco:** un corte que no se depositó, o un cheque que
  no se cobró.

**Es solo lectura.** Tamio ve la cuenta, pero no mueve dinero ni paga nada. El
diseño tiene que dejarlo claro, porque es lo primero que va a preguntar un
pastor antes de conectar el banco de la iglesia.

## Para quién

- **Solo iglesias de Estados Unidos.** Plaid no funciona en México. Donde no
  aplica, la función no aparece; no hace falta diseñar un «no disponible».
- **Administrador y tesorero:** lo ven y lo usan.
- **Secretaria:** lo ve, pero no puede emparejar ni conectar nada, igual que en
  el resto de Tesorería.
- **Quién conecta y desconecta el banco: solo el administrador** (decidido el
  28-sep). El tesorero empareja y pulsa «Actualizar», pero no ve «Conectar» ni
  «Desconectar».

## Qué cuentas se conectan

**Cheques, ahorro y tarjeta de crédito** (decidido el 28-sep). La ventana de
Plaid solo ofrece esas; préstamos, hipotecas o cuentas de retiro ni aparecen.
La tarjeta de crédito cambia el diseño en una cosa: su saldo es **lo que se
debe**, no lo que hay, y sus líneas son casi todas gastos. Conviene que se vea
distinta de una cuenta de cheques.

## Qué NO se diseña

**La ventana de Plaid**, donde se escoge el banco y se escribe el usuario y la
contraseña. Es de Plaid y no se puede cambiar: sale encima de la app en iPhone
y iPad, y en el navegador en el Mac. Se diseña **lo que pasa antes** (por qué
conectar, qué se comparte) **y lo que pasa después** (las cuentas ya
conectadas).

## Los datos que hay

**Cada cuenta del banco:** nombre («Checking»), los últimos 4 dígitos, tipo
(cheques, ahorro), saldo actual, saldo disponible y cuándo se actualizó.

**Cada línea del banco:** fecha, monto (entra o sale), nombre como lo escribe
el banco (a veces críptico: «ACH DEP 0923 CHASE»), comercio si lo reconoce
(«Home Depot») y si está **pendiente** (el banco aún no la asienta).

**Del lado de Tamio**, lo que ya existe: depósitos, cortes y movimientos, con
su folio, categoría, persona y método de pago.

## Las pantallas

### 1. Ajustes → Banco

Donde se conecta y se administra. Estados:

- **Sin banco.** Una explicación corta de para qué sirve, el aviso de que es
  **solo lectura**, y el botón **Conectar banco**.
- **Conectado.** El nombre del banco, sus cuentas (nombre, ••1234, saldo) y
  «Actualizado hace 2 h». Un botón **Actualizar**.
- **Asignar cada cuenta.** La primera vez, cada cuenta del banco se relaciona
  con una de las cuentas que la iglesia ya usa en Tamio para sus depósitos
  (por ejemplo, «Cuenta general» ↔ Checking ••1234). Se hace una sola vez y se
  puede cambiar. Una cuenta del banco puede quedar sin asignar, por ejemplo una
  de ahorro que no se usa.
- **El banco pide volver a entrar.** Pasa cuando cambia la contraseña o el banco
  lo exige cada cierto tiempo. Un aviso visible con un botón para volver a
  entrar. Tiene que verse también fuera de Ajustes, porque mientras tanto no
  llegan movimientos nuevos.
- **Desconectar**, con confirmación. Lo ya traído **se queda**: es historia de
  los libros.
- **Solo en el Mac:** mientras la persona está en el navegador conectando,
  «Termina de conectar en el navegador» con la opción de cancelar.

### 2. Banco · la bandeja

Una entrada nueva dentro de Tesorería, con un **contador de pendientes**. Tres
listas:

- **Sin apuntar en Tamio.** Líneas del banco que no se emparejaron con nada.
- **Sin llegar al banco.** Depósitos y pagos apuntados en Tamio hace más de 7
  días que el banco todavía no muestra.
- **Emparejados.** Para revisar y deshacer. Los que hizo Tamio solo y los que
  hizo alguien a mano se distinguen.

Además:
- **Estado vacío «Todo cuadra»**, que es el que más se va a ver si todo va bien.
- Filtro por **cuenta** y por **mes**.
- Las líneas **pendientes** del banco se ven, pero apagadas: todavía no se
  pueden emparejar.

### 3. Una línea del banco y lo que se hace con ella

- **Emparejar con algo que ya está en Tamio.** Una hoja con los **candidatos
  sugeridos arriba** (mismo monto, fechas cercanas) y un buscador para lo demás.
- **Crear el movimiento** con los datos del banco ya puestos (fecha, monto,
  nombre). Después pasa por «Por revisar», como cualquier movimiento importado.
- **«No es de los libros»**, para lo que no se apunta: un traspaso entre dos
  cuentas de la propia iglesia, por ejemplo.
- **Deshacer** una pareja o un «no es de los libros».
- **Cuando los montos no son iguales.** Se puede emparejar un depósito de $500
  con una entrada de $497 si el banco cobró una comisión. La pantalla tiene que
  **enseñar la diferencia**, no esconderla.

### 4. «Visto en el banco»

Una marca en lo que ya cuadró: **«Visto en el banco · 3 oct»**.
- En el detalle de un **depósito**, de un **corte** y de un **movimiento**.
- Una versión pequeña para las **listas**.

Es lo que más le importa a la segunda firma de un corte: con la marca, quien
firma ya no solo confía en lo apuntado, ve que el dinero llegó.

### 5. Reportes

El **saldo del banco junto al saldo de los libros**, y la diferencia explicada
por lo que está en la bandeja («$120 en 2 líneas sin apuntar · $300 en 1
depósito sin llegar»).

### 6. Estados de siempre

- **Secretaria:** ve todo; las acciones no están.
- **Plan vencido (solo lectura):** como en el resto de la app. Se ve, no se
  empareja.
- **Actualizando** y **sin conexión** o **error** al hablar con el banco.

## Lo que ya está decidido, para que no sorprenda

- El banco se consulta solo desde el servidor. La contraseña del banco **nunca**
  pasa por Tamio: se escribe en la ventana de Plaid.
- Tamio empareja solo **lo seguro** (mismo monto exacto, fechas cercanas, un
  solo candidato). Lo dudoso siempre va a la bandeja para que decida una
  persona.
- El efectivo no se empareja sobre por sobre: llega al banco como **un
  depósito** con la suma de un corte, y es ese depósito el que se empareja.
