# Fondos, presupuesto y exportar a QuickBooks · encargo de diseño

Escrito el 31-oct-2026 para pedírselo al diseño. Son tres funciones nuevas de
Tesorería para **los tres aparatos**: Mac, iPad e iPhone. Cada aparato tiene su
propia forma; no son copias uno del otro. En español e inglés, y en claro y oscuro,
como el resto de la app. Con la letra grande de Tamio (`prefs.tamano`) y la de
accesibilidad del sistema.

El plan técnico está en `docs/PLAN-FONDOS-PRESUPUESTO-QUICKBOOKS.md`. Aquí solo va lo
que hace falta para diseñar. **Cada pantalla lleva un código (F1, Q1, P1…)**: que el
handoff los use, para poder comprobar después que no falta ninguna.

**Lo que pedimos de vuelta:** las pantallas de abajo, con sus estados (vacío, con
datos, con aviso y solo lectura) y **las notas al pie que expliquen cada regla**,
porque se copian palabra por palabra.

## Quién usa qué

- **Administrador y tesorero:** usan las tres funciones.
- **Secretaria:** no ve Tesorería, así que no ve ninguna de las tres. Sí ve Reportes
  en solo lectura: ahí ve «Saldos por fondo» y «Presupuesto contra lo real», sin
  botones de editar.
- **Suscripción vencida (solo lectura):** se ve todo y se exporta, pero no se crea ni
  se cambia nada. Ya hay una franja para eso; basta con que los botones de escribir
  se vean apagados.

---

## A. Fondos

### Qué es
Un fondo es dinero apartado con su propio saldo. Siempre existe el **Fondo
general**. La iglesia puede crear otros, como Construcción, Misiones o Benevolencia.
Cada uno es:
- **Libre:** la junta lo apartó y puede cambiar de idea.
- **Restringido:** el donante dijo para qué, y no se puede usar en otra cosa.

La diferencia tiene que verse, porque es lo que pregunta un auditor.

**La suma de todos los fondos es el saldo de la iglesia.** Los fondos reparten el
dinero, no lo multiplican. El diseño debe dejarlo claro: un total que cuadre, no
cinco saldos sueltos.

**Si la iglesia no crea ningún fondo, no ve nada nuevo**, salvo F1 en Ajustes. El
selector de fondo, la tarjeta de Inicio y la columna de los reportes solo aparecen
cuando hay al menos un fondo además del General.

### Los datos que hay
- **Cada fondo:** nombre, libre o restringido, para qué es (una línea), saldo de
  apertura, las categorías que le llevan dinero sin preguntar (p. ej. «Misiones» →
  Fondo de misiones), activo o archivado.
- **Saldo de cada fondo:** apertura + entradas − salidas ± traspasos.
- **Cada traspaso:** fecha, de qué fondo, a qué fondo, monto, motivo y, si se quiere,
  el acta que lo aprobó.

### Pantallas
- **F1 · Ajustes › Fondos.** La lista de fondos con su tipo y su saldo, y el
  General siempre primero. Hace falta el estado vacío, que explique para qué sirven
  los fondos en dos líneas y tenga el botón para crear el primero.
- **F2 · Hoja para crear o editar un fondo.** Nombre, libre o restringido, para qué
  es, saldo de apertura, las categorías que le llevan dinero y archivar. Un fondo con
  movimientos no se borra: se archiva.
- **F3 · El fondo al capturar un ingreso o un gasto.** Un selector en la hoja de
  alta y en la ficha del movimiento, que viene elegido solo según la categoría. Debe
  caber también donde hoy se cambia la categoría:
  - el ⋯ de la tarjeta del iPhone,
  - Por revisar,
  - «Crear gasto» desde el Banco,
  - los movimientos recurrentes.

  Lleva un aviso si un gasto deja un fondo restringido en negativo. No se impide
  guardar.
- **F4 · Fondos en Tesorería.** Cada fondo con su saldo y la marca de restringido,
  más el total que cuadra con el saldo de la iglesia.
- **F5 · Detalle de un fondo.** Saldo, apertura, entradas, salidas y traspasos del
  periodo, los movimientos y la evolución mes a mes.
- **F6 · Hoja de traspaso entre fondos.** De, a, monto, fecha, motivo y el acta
  (opcional). Hay que diseñar también cómo se ve un traspaso en la lista de F5,
  porque no es ni ingreso ni gasto.
- **F7 · Tarjeta «Fondos» en Inicio.** Los fondos principales con su saldo.
- **F8 · Reporte «Saldos por fondo».** En pantalla y en PDF, mensual y anual: por
  fondo, apertura, entradas, salidas, traspasos y saldo final. También una sección
  por fondo dentro del Estado financiero que ya existe.
- **F9 · Constancia anual con desglose por fondo** (PDF), cuando la persona dio a
  más de un fondo. Hoy la constancia solo existe en el iPhone y el iPad; **¿la
  queremos también en el Mac?** Si sí, hay que diseñarla allí.
- **F10 · Aviso nuevo en Por revisar:** «Fondo restringido en negativo».
- **F11 · Importar movimientos (CSV).** La columna «Fondo» en el mapeo y la sección
  «Fondos que Tamio no tiene», que funciona igual que la de categorías y ya está
  diseñada.
- **F12 · Filtro por fondo** en Ingresos y Gastos.

---

## B. Exportar a QuickBooks

### Qué es
Muchas iglesias de EE. UU. tienen un contador que trabaja en **QuickBooks Online**.
Tamio le prepara **un archivo** que él sube a QuickBooks sin volver a escribir nada:
los ingresos y gastos del mes, cada uno en su cuenta, y cada fondo como «Class», que
es como QuickBooks separa los fondos.

**No es una conexión con QuickBooks:** Tamio no entra en la cuenta del contador. Hay
que dejarlo claro, porque es lo primero que va a preguntar.

**QuickBooks no deja deshacer una importación.** Por eso Tamio recuerda qué meses ya
se mandaron y avisa si algo de esos meses cambió después.

### Los datos que hay
- **Periodo:** un mes o un rango de meses. Solo va lo aprobado; lo pendiente se cuenta
  y se avisa.
- **Forma:**
  - **Resumen mensual:** un asiento por mes, con el total por categoría y fondo. Es la
    que viene elegida.
  - **Detalle:** un asiento por movimiento, con folio y concepto.
- **Mapeo**, que se hace una vez y vale para toda la iglesia:
  - cada categoría de Tamio → una cuenta de QuickBooks;
  - cada método de pago → una cuenta de QuickBooks (Efectivo → «Undeposited
    Funds», Cheque → «Checking»…);
  - cada fondo → una Class.

  Viene relleno con sugerencias en inglés.
- **Cada exportación hecha:** periodo, forma, cuántos movimientos, quién y cuándo, y
  cuántos movimientos de ese periodo cambiaron después.

### Pantallas
- **Q1 · Hoja «Exportar para QuickBooks».** Periodo, forma, totales de lo que va
  (ingresos, gastos y número de asientos) y avisos antes de exportar:
  - movimientos pendientes que no van;
  - categorías sin cuenta asignada;
  - meses que ya se exportaron.

  Al final, exportar y compartir (correo al contador, Archivos o guardar en el Mac).
  Se abre desde Reportes y, en el Mac, también desde el menú Archivo.
- **Q2 · Ajustes › QuickBooks: el mapeo.** Tres grupos (categorías, métodos de pago y
  fondos), cada fila con lo de Tamio y la cuenta o Class de QuickBooks. Hay que poder
  ver de un vistazo cuáles faltan. En el Mac, una tabla editable.
- **Q3 · Lo que ya se exportó.** La lista de exportaciones y el aviso «N movimientos
  de este mes cambiaron después de exportarlo», con la lista para el contador.
- **Q4 · «Cómo subirlo a QuickBooks»**, para el contador. Una pantalla corta, o un
  PDF que acompaña al archivo, con los pasos en QuickBooks Online: encender las
  clases, crear las cuentas e importar el asiento.
- **Q5 · El estado antes de configurar.** La primera vez, Q1 tiene que llevar a Q2 sin
  que parezca un error.

---

## C. Presupuesto

### Qué es
Cuánto piensa la iglesia recibir y gastar en el año, por categoría, y cómo va contra
lo real. La junta o la asamblea lo aprueba; Tamio ya tiene el tipo de acta
«Presupuesto», y el presupuesto aprobado se puede ligar a su acta.

### Los datos que hay
- **Un presupuesto por año**, en estado **Borrador** o **Aprobado** (con fecha y
  acta).
- **Cada línea:** ingreso o gasto, categoría, monto del año y, si se quiere, fondo.
  El monto puede ir repartido igual en los 12 meses o a mano mes por mes.
- **Lo real:** lo aprobado de esa categoría (y fondo) en el periodo, igual que en
  Reportes.
- **Tres vistas:** el mes, lo que va del año o el año completo. En cada una, lo
  presupuestado, lo real, la diferencia en dinero y en %, y si se pasó.

### Pantallas
- **P1 · Presupuesto del año.** Selector de año y un resumen arriba: ingresos y
  gastos presupuestados contra los reales, y cuánto del año ha pasado, para que
  «gastamos el 70 %» signifique algo. Debajo, una fila por categoría con su barra.
  Hay que dejar claro qué se pasó y qué va bien, en claro y en oscuro. Agrupado por
  fondo si los hay.
- **P2 · Detalle de una categoría.** Mes a mes, lo presupuestado contra lo real, y
  sus movimientos.
- **P3 · Editor del presupuesto.** Monto anual por categoría, con la opción de
  repartirlo a mano en los 12 meses. Un botón «Copiar del año pasado» (lo
  presupuestado o lo real) con un ajuste de ±% para todo. Totales siempre a la vista.
  - En el Mac, una tabla con edición en las celdas.
  - En el iPhone, una lista que se puede editar con una mano.
- **P4 · Aprobar y reabrir.** Pasar de Borrador a Aprobado y ligarlo a su acta. Un
  presupuesto aprobado se ve como tal; para cambiarlo hay que reabrirlo.
- **P5 · Estado vacío.** «Aún no hay presupuesto para 2027», con crear en blanco o
  copiar el año pasado.
- **P6 · PDF «Presupuesto contra lo real»** para la junta y la asamblea, y el PDF de
  la propuesta para aprobarla.
- **P7 · Tarjeta del presupuesto en Inicio.** Cómo van los gastos del año contra lo
  presupuestado.
- **P8 · Aviso en Por revisar:** «Mantenimiento se pasó del presupuesto de octubre».
  Uno por categoría y mes, no uno por gasto.

---

## Qué NO se diseña

- **Nada de QuickBooks por dentro:** sus pantallas son suyas. Solo Q4 explica los
  pasos, con palabras.
- **La nómina, los 1099 y el balance general:** son del contador.
- **Las pantallas que ya existen:** la hoja de alta, Por revisar, Reportes, Importar e
  Inicio. Solo se diseña lo que se les añade, mostrado sobre la pantalla tal como está
  hoy.

## Preguntas que el diseño puede devolver

Si al diseñar algo no cabe o no tiene sentido, que lo diga en el handoff, en vez de
resolverlo por su cuenta. Las decisiones que aún no tomó Iván están en el plan
(1.a–3.d); el diseño puede suponer la recomendada.
