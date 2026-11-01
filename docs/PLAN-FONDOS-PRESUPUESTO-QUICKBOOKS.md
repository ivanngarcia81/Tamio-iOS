# Fondos, presupuesto y exportar a QuickBooks · plan del 31-oct-2026

**Por qué:** Iván preguntó qué hace QuickBooks que Tamio no hace (31-oct). De esa
lista, estas tres son las que una iglesia de EE. UU. va a pedir y le tocan a
Tamio. La nómina, los 1099 y la partida doble no le tocan: son del contador, y para
eso está la tercera.

El encargo de diseño, con la lista de pantallas para Claude Design, está en
`docs/ENCARGO-FONDOS-PRESUPUESTO-QUICKBOOKS.md`. **Nada se programa antes de que
llegue su handoff** (ver la memoria «el handoff manda en el diseño»): el plan de
datos y de servidor sí se puede adelantar.

> **31-oct, tarde: llegó el diseño** — el lienzo «Tamio · Fondos, presupuesto y
> QuickBooks» (https://claude.ai/artifact/Ee8Q9mCXJeYqLYZ4QNh4xU): las 25 pantallas,
> las reglas al pie de cada tablero y los textos en español e inglés. Supuso las
> decisiones recomendadas (1.a–3.d). Lo que trajo de nuevo ya está metido abajo,
> marcado **(diseño)**. Lo que se le devuelve —tres errores y las pantallas que
> faltan en el Mac y el iPad— está en `docs/DEVOLUCION-DISENO-FONDOS.md`.

## Lo que hay hoy (31-oct, comprobado en el código)

- **Fondos: no existen.** «Fondo de construcción» solo puede ser una categoría
  propia (`categorias_custom`) o una subcategoría de texto libre. No hay saldo por
  fondo, ni dinero restringido, ni tabla, ni columna.
- **Presupuesto: no existe.** `Tamio/Models/Reporte.swift:68` lo dice. «Presupuesto»
  solo es un tipo de acta (`TipoActa.presupuesto`).
- **QuickBooks: nada.** Lo único que se exporta es el CSV de movimientos
  (`ExportadorMovimientos`, `Respaldo.swift:474`), el de aportantes y el respaldo,
  y todo vive en **Ajustes › Zona de riesgo**, que solo ve el administrador.
- **Un aporte es una fila de `transactions`** (`tipo='ingreso'` con `member_uid` o
  `aportante_nombre`). No hay tabla de aportes aparte: lo que se le añada a un
  movimiento le llega también a las constancias.
- **`transactions` no tiene cuenta de banco.** La cuenta solo está en los cortes
  (`cortes.cuenta_banco`, texto) y en las cuentas de Plaid (`banco_cuentas`).
- **Reportes:** Estado financiero mensual (usa `iglesias.saldo_inicial`) y Reporte
  anual. Solo cuentan lo aprobado.
- **EE. UU. se decide por `moneda == "USD"`**; lo único que hoy depende de eso es el
  banco (`Permisos.veBanco`).
- **`transactions` la crea el web** (Tamio-app). Una columna nueva la ignoran el web
  y las versiones publicadas: su upsert no la toca (PostgREST solo escribe lo que
  viene en el cuerpo), como pasó con `importacion` el 27-oct.

## El orden que recomiendo

1. **Fondos.** Es lo más estructural: toca cada movimiento. El presupuesto puede
   ir por fondo y QuickBooks recibe el fondo como «Class»; si se hace al final,
   hay que volver a abrir las otras dos.
   - **Después, las constancias anuales en el Mac** (decisión 1.e): en tanda para
     todo el año desde Aportantes y Archivo, con el desglose por fondo de F9. Hoy el
     Mac no hace constancias.
2. **Exportar a QuickBooks.** Es lo que deja a una iglesia con contador quedarse
   en Tamio, o sea, ventas. Y es lo más acotado: no cambia cómo se captura nada.
3. **Presupuesto.** Va solo, encima de categorías y fondos ya hechos.

---

## 1. Fondos

**Qué es:** un fondo es dinero apartado con su propio saldo. Siempre existe el
**Fondo general** (libre). La iglesia puede crear otros: Construcción, Misiones,
Benevolencia. Cada uno es **libre** (la junta decidió apartarlo y puede cambiar
de idea) o **restringido** (el donante dijo para qué, y no se puede usar en otra
cosa). Saldo de un fondo = su apertura + lo que entró − lo que salió ± traspasos.
**La suma de los fondos es el saldo de la iglesia de siempre**: los fondos
reparten el dinero, no lo duplican.

**Una iglesia que no crea fondos no ve nada nuevo.** Todo está en el General y
Reportes sale igual que hoy.

### Datos (servidor: migración que pega Iván)
- Tabla `fondos`: `uid, church_id, nombre, restringido bool, proposito text,
  saldo_inicial bigint (centavos), orden, activo, deleted, updated_at`. RLS como
  `categorias_custom`: la ve toda la iglesia, la escriben administrador y tesorero.
  Los tres disparadores de siempre (`updated_at`, solo lectura, borrado).
- Tabla `fondo_categorias`: `uid, church_id, categoria` (codificada como
  `transactions.categoria`), `fondo, deleted, updated_at`, con **índice único
  `(church_id, categoria)` entre las vivas**: **una categoría lleva dinero a un
  solo fondo (diseño)**; elegirla en otro fondo la cambia de fondo. Va en tabla
  aparte y no como lista dentro de `fondos`, porque una lista no impide que la
  misma categoría quede en dos.
- Columna `transactions.fondo text`: el `uid` del fondo; **null = Fondo general**.
  Lo de antes, lo del web y lo de las versiones viejas cae en el General sin hacer
  nada.
- Columna `movimientos_recurrentes.fondo text`, para que los recurrentes la hereden.
- Tabla `traspasos_fondo`: `uid, church_id, fecha, de_fondo, a_fondo` (null =
  General), `monto, motivo, acta_uid` (opcional), `registrado_por, created_at,
  deleted, updated_at`. Un traspaso no es un movimiento: no cambia el saldo total
  ni sale en ingresos y gastos, ni en el Estado financiero ni en el presupuesto.
  **Quién y cuándo salen de esta fila**, no de `transaction_historial`, que solo
  apunta movimientos (el diseño lo pedía de allí: corregido).
- **La apertura del General** = `iglesias.saldo_inicial` − la suma de las aperturas
  de los demás. Así `saldo_inicial` sigue siendo el total, Reportes no cambia y
  «deshacer una importación» (que ajusta `saldo_inicial`) sigue cuadrando.
- Local: tablas `fondo` y `traspasoFondo` (GRDB `v35_…`), columna
  `movimiento.fondo`; suben y bajan como las categorías; ambas en
  `BorradoMasivo.entidades`.

### Reglas
- **El saldo de un fondo cuenta solo lo aprobado**, como Reportes: así la suma de
  los fondos es siempre el «Saldo de tesorería» del Estado financiero (diseño:
  arriba el total, al pie «Suma de los fondos» con su check).
- **Dónde:** Ajustes › Fondos y Ajustes › QuickBooks en `SeccionAjustes`, en el
  grupo GENERAL después de Categorías (el diseño decía IGLESIA, pero Categorías está
  en GENERAL). Tesorería › Fondos y Presupuesto en la barra lateral del iPad y del
  Mac y como mosaicos en el iPhone; Fondos solo si hay un fondo además del General.
- **Al registrar un ingreso**, el fondo sale de su categoría (`fondo_categorias`)
  y, si ninguna lo dice, del General. Se puede cambiar; una vez cambiado a mano, ya
  no se mueve al cambiar la categoría (diseño).
- **Al registrar un gasto**, el fondo de su categoría si está ligada a uno
  (`fondo_categorias`) y, si no, el General (decisión 1.g). Se puede cambiar, igual
  que en los ingresos.
- **Un restringido no debería quedar en negativo**: se avisa al guardar y en Por
  revisar («Fondo restringido en negativo»). Avisar, no impedir (decisión 1.b).
- **Importar movimientos (CSV):** columna opcional «Fondo»; los fondos que Tamio no
  tiene se listan para emparejarlos o crearlos, igual que las categorías.
- **Banco › «Crear gasto»** y las líneas de Plaid: el General por omisión.
- **Constancia anual** (solo iPhone/iPad hoy): desglose por fondo si el aportante
  dio a más de uno (decisión 1.c).
- **Reportes:** reporte nuevo «Saldos por fondo» (apertura, entradas, salidas,
  traspasos y saldo final por fondo, mensual y anual) y en el Estado financiero
  una sección por fondo. PDF de los dos.
- **Borrar o archivar (diseño):** sin movimientos, se borra. Con movimientos, solo
  se archiva, y solo con el saldo en $0.00. Un archivado no sale al capturar, pero
  sigue en los reportes de los periodos en que tuvo movimientos, con «(archivado)».
  El Fondo general no se borra, ni se archiva, ni se renombra.
- **El aviso de Por revisar es uno por fondo**, no por gasto, y se va solo cuando
  el fondo vuelve a $0.00 o más (diseño, F10).
- **Importar:** la columna se propone sola si la cabecera dice Fund, Fondo o Class;
  los fondos nuevos se crean como libres salvo que se elija restringido (diseño, F11).

### Decisiones para Iván
- **1.a ¿Quién crea y borra fondos?** Recomiendo: administrador y tesorero, como
  las categorías.
- **1.b ¿Un restringido en negativo se impide o se avisa?** Recomiendo **avisar**:
  a veces se adelanta dinero del General y luego se repone, y un tesorero bloqueado
  apunta mal para poder guardar.
- **1.c ¿La constancia anual va por fondo?** Recomiendo **sí, solo cuando hay más
  de un fondo**: es lo que entregan las iglesias de EE. UU.
- **1.d ¿Los traspasos se pueden ligar a un acta?** Recomiendo que sea opcional:
  ya existe Secretaría, y el auditor pide «¿quién lo autorizó?».
- **1.e ¿Constancias anuales en el Mac? (nueva, la trae el diseño en F9).** Hoy el
  Mac no hace constancias; el diseño las dibujó en tanda para todo el año desde
  Aportantes y Archivo, y recomienda que sí («en enero las constancias salen en
  tanda y eso se hace en el Mac»). Es una función entera nueva, aparte de los
  fondos. **DECIDIDO por Iván el 31-oct: sí, como trabajo propio después de los
  fondos** (va en «El orden», abajo de 1). El dibujo de F9 en el Mac es la forma.
- **1.f ¿Deshacer una importación borra los fondos que creó? (nueva, F11).** El
  diseño dice que sí, si se quedaron sin movimientos. Con las categorías decidimos lo
  contrario el 31-oct (se quedan). **DECIDIDO por Iván el 31-oct: se quedan, como
  las categorías**, por coherencia y porque alguien pudo usarlos después. La nota 5
  de F10–F12 del lienzo ya lo dice así.
- **1.g ¿De qué fondo sale un gasto si no se elige? (nueva, la trae el diseño).**
  Arriba dice «el General por omisión», pero el diseño (F2 y F3) toma el fondo de la
  categoría también en los gastos: «Ayuda social» → Benevolencia es lo que dispara el
  aviso de F3. Recomiendo: **el General, salvo que la categoría del gasto esté ligada
  a un fondo** en `fondo_categorias`. Así los restringidos gastan de lo suyo sin
  elegirlo cada vez. **DECIDIDO por Iván el 31-oct: lo recomendado** (primero dijo
  «siempre del General» y lo corrigió el mismo día). El lienzo ya lo dibuja así: el
  texto de F2 («Un ingreso o gasto de estas categorías…») y el ejemplo de F3 («Ayuda
  social» → Benevolencia) se quedan como están.

### Cómo se verifica
Unitarias del saldo por fondo (apertura derivada del General, traspasos que no
cambian el total, la suma de fondos = saldo de Reportes). Contra Supabase, en la
Iglesia de prueba: que el web y una versión vieja que editan un movimiento con fondo
no se lo borren. En pantalla, en los tres aparatos, con la maqueta.

---

## 2. Exportar a QuickBooks

**Qué es:** un archivo que el contador sube a QuickBooks Online sin volver a
escribir nada. **No es una conexión directa** (eso es la fase B, abajo).

### Lo que acepta QuickBooks Online (comprobado el 31-oct)
- **Asientos de diario en CSV** (Settings › Import data › Journal entries): columnas
  Journal No., Journal Date, Account Name, Debits, Credits, Description, Name,
  Class. **Class** es como QuickBooks lleva los fondos de una iglesia, y hay que
  encender el seguimiento de clases. Menos de 1,000 renglones por archivo; las
  cuentas tienen que existir antes en su catálogo; **no se puede deshacer una
  importación**.
- **Movimientos del banco en CSV** (3 columnas: Date, Description, Amount, o 4
  con Credit/Debit). Es más simple, pero llega sin categoría: el contador tendría
  que clasificar todo otra vez. **No lo recomiendo como formato principal.**
- QuickBooks Desktop usa archivos IIF. Intuit casi ya no lo vende a clientes
  nuevos: se deja fuera salvo que alguien lo pida.

### Qué genera Tamio
- **Asientos** con lo **aprobado** del periodo (lo pendiente se avisa y no va):
  - ingreso: cargo a la cuenta del banco o de caja (según el método) y abono a la
    cuenta de ingresos de su categoría, con su fondo como Class;
  - gasto: cargo a la cuenta de gastos de su categoría y abono al banco o a la
    tarjeta (según el método), con su fondo como Class;
  - traspaso entre fondos: el mismo monto en la misma cuenta, de una Class a otra.
- **Dos formas** (decisión 2.a): **resumen mensual** (un asiento por mes: total por
  categoría y fondo) o **detalle** (un asiento por movimiento, con folio y concepto).
- **Número de asiento:** `TAMIO-2026-10` en el resumen. En el detalle, **con el
  tipo**: `TAMIO-I-1043` / `TAMIO-G-521`. Ingresos y gastos llevan contadores de folio
  separados, y QuickBooks junta en un asiento los renglones con el mismo número: el
  `TAMIO-<folio>` del diseño juntaba el ingreso 521 con el gasto 521.
- **Sin cuenta asignada**, el renglón va a «Uncategorized Income» o «Uncategorized
  Expense», que existen en todo QuickBooks Online, y el archivo sube igual (diseño).
  Ningún aviso impide exportar.
- Nombre del archivo: `tamio-quickbooks-2026-10.csv` (o `…-2026-07-a-2026-10.csv`).
  Va acompañado del PDF «Cómo subirlo a QuickBooks» (Q4), en inglés por omisión.
- Si pasa de 1,000 renglones, se parte en varios archivos por mes.
- **Sin nombres de aportantes** (decisión 2.b): las constancias siguen en Tamio.

### El mapeo (se hace una vez y lo comparte la iglesia)
- Categoría de Tamio → cuenta de QuickBooks («Diezmo» → «Tithes & Offerings»).
- Método de pago → cuenta de QuickBooks (Efectivo → «Undeposited Funds», Transferencia
  y Cheque → «Checking», Tarjeta → la tarjeta). Hace falta porque `transactions` no
  guarda la cuenta (ver arriba).
- Fondo → Class.
- Viene relleno con sugerencias en inglés: el contador solo corrige lo que no le cuadra.
- Servidor: tabla `quickbooks_mapeo` (`uid, church_id, tipo ('categoria'|'metodo'|'fondo'),
  origen, cuenta_qb, sugerida bool, deleted, updated_at`), para que lo que configura uno
  lo vea el Mac y el iPhone. `sugerida` da el estado «Sugerida / Cambiada» del diseño, y
  «Restaurar las sugerencias» solo toca las que siguen sugeridas.
- **«Separar fondos con Class» (diseño):** un interruptor por iglesia, encendido por
  omisión, porque las clases solo existen en QuickBooks Online Plus y Advanced.
  Columna `iglesias.qb_separar_fondos boolean default true`. Apagado, el archivo va
  sin Class y Q1 avisa que QuickBooks no separará los fondos.
- La cuenta de QuickBooks se escribe a mano (el plan de cuentas es del contador); las
  subcuentas, con dos puntos (`Cuenta:Subcuenta`), como pide QuickBooks.

### Lo que se exportó
- Tabla `exportaciones_contables` (`uid, church_id, desde, hasta, forma, movimientos,
  asientos, creada_por, created_at, cambios_vistos_en timestamptz`). La lista dice qué
  meses ya se mandaron. `cambios_vistos_en` es el «Ya se corrigió en QuickBooks» del
  diseño: los cambios anteriores a esa hora dejan de avisar, y uno nuevo vuelve a
  encender la pastilla.
- **Aviso si algo cambió después de exportar**: con `transaction_historial` se sabe qué
  movimientos de un mes ya exportado se editaron o borraron después, y se lista para el
  contador. Como QuickBooks no deshace importaciones, esto es lo que evita que los
  libros se separen sin que nadie lo sepa.

### Dónde y quién
- Administrador y tesorero (decisión 2.c), en **Reportes › Exportar para QuickBooks…**
  y en el Mac también en **Archivo › Exportar para QuickBooks…**. El mapeo en
  **Ajustes › QuickBooks**. Sale en todas las iglesias, no solo en las de EE. UU.:
  hay QuickBooks en México.
- Se comparte con la hoja del sistema (correo al contador, Archivos) y el Mac lo guarda
  con `NSSavePanel`.

### Fase B, solo si las iglesias la piden: conexión directa
OAuth con Intuit desde una función de Supabase, que mandaría los asientos sin
archivo. Pide registrar la app con Intuit y pasar su revisión de seguridad. No se
hace ahora.

### Decisiones para Iván
- **2.a ¿Resumen mensual o detalle por omisión?** Recomiendo **resumen mensual**: es
  lo que el contador de una iglesia suele querer, no choca con el límite de 1,000
  renglones y no expone datos de nadie. El detalle queda como opción. **DECIDIDO por Iván
  el 31-oct: lo recomendado.**
- **2.b ¿Nombres de aportantes en el archivo?** Recomiendo **no**. **DECIDIDO el 31-oct: no.**
- **2.c ¿También la secretaria?** Recomiendo **no**: es Tesorería. **DECIDIDO el 31-oct: no**
  (tampoco lee el mapeo ni las exportaciones: la migración `20261101_exportar_a_quickbooks.sql`
  se lo cierra en el servidor).

### Cómo se verifica
Con una **compañía sandbox de QuickBooks Online** (cuenta gratis de Intuit Developer):
importar el CSV de la Iglesia de prueba, con clases encendidas, y comparar el Profit &
Loss por Class de QuickBooks con «Saldos por fondo» de Tamio, al centavo. Unitarias:
que cada asiento cuadre (cargos = abonos) y que el corte en 1,000 renglones no parta un
asiento.

---

## 3. Presupuesto

**Qué es:** cuánto piensa la iglesia recibir y gastar en el año, por categoría, y cómo
va contra lo real. Lo aprueba la junta o la asamblea, y Tamio ya tiene el tipo de acta
«Presupuesto».

### Datos
- Tabla `presupuestos`: `uid, church_id, anio, estado ('borrador'|'aprobado'),
  aprobado_en, acta_uid, notas, aprobado_lineas jsonb, deleted, updated_at`. Uno por
  año. **`aprobado_lineas` es la copia de las líneas al aprobarse (diseño):** mientras
  un presupuesto reabierto se edita, P1, los avisos y el PDF comparan contra esa copia,
  no contra el borrador a medias. Sin ella, reabrir y editar borraba lo aprobado.
- Tabla `presupuesto_lineas`: `uid, presupuesto_uid, tipo, categoria` (codificada como
  `transactions.categoria`: clave del catálogo o nombre propio), `fondo` (null = sin
  fondo), `monto_anual` (centavos), `meses bigint[12]` (null = repartido igual),
  `deleted, updated_at`.
- **Lo real** se calcula como en Reportes: solo lo aprobado, por categoría y, si la
  línea tiene fondo, también por fondo.

### Reglas
- **Crear:** en blanco o **copiando el año pasado** (lo presupuestado o lo real), con
  un ajuste de ±% para todo.
- **Por mes:** repartido igual o a mano (la renta es igual cada mes; la conferencia,
  en junio). Repartido igual, los centavos que sobran van a diciembre; a mano, si los
  meses no suman el año, se avisa y se ofrece dejar el año en la suma o repartir la
  diferencia (diseño).
- **«Lo real» al copiar el año pasado** es lo aprobado de ese año; si el año no ha
  cerrado, proyectado al año entero (lo que va ÷ la parte del año que ha pasado).
- **Colores (diseño):** verde va bien; naranja cuando pasó del 90 % y va por delante
  del año; rojo y «Se pasó $X» cuando lo real supera lo presupuestado. En ingresos,
  pasar es bueno: verde y «Por encima». Lo gastado en una categoría sin línea sale con
  «Sin presupuesto» y suma al total. Una línea sin fondo cuenta en el General.
- **Ver:** mes, acumulado del año o año completo. Diferencia en dinero y en %, y
  marca lo que se pasó.
- **Aprobar** cambia el estado a «Aprobado» y lo puede ligar a su acta. Después de
  aprobado, cambiarlo pide reabrirlo (decisión 3.b).
- **PDF «Presupuesto contra lo real»** para la junta y la asamblea, y PDF de la
  propuesta para aprobarla.
- Una categoría que gastó más de lo presupuestado sale en Por revisar (decisión 3.c).

### Decisiones para Iván
- **3.a ¿Año calendario o año fiscal propio?** Recomiendo **calendario** para empezar.
  Algunas iglesias de EE. UU. van de julio a junio: se puede añadir después con una
  columna `mes_inicio`. **DECIDIDO por Iván el 31-oct: calendario.**
- **3.b ¿Quién edita y quién aprueba?** Recomiendo: tesorero y administrador editan el
  borrador; solo el administrador lo marca aprobado y lo reabre. **DECIDIDO el 31-oct: lo
  recomendado** (el servidor lo hace cumplir: `presupuesto_estado_solo_admin`).
- **3.c ¿Avisar en Por revisar cuando una categoría se pasa?** Recomiendo **sí, pero
  una vez por categoría y mes**, no en cada gasto. **DECIDIDO el 31-oct: lo recomendado.**
- **3.d ¿Presupuesto por fondo?** Recomiendo que la línea pueda llevar fondo, pero que
  no sea obligatorio. **DECIDIDO el 31-oct: opcional.**

### Cómo se verifica
Unitarias de lo real contra lo presupuestado (meses repartidos, acumulado, categorías
propias, lo pendiente fuera). En pantalla en los tres aparatos con la maqueta; contra
Supabase, crear, aprobar y reabrir en la Iglesia de prueba.

---

## Lo que toca cada aparato

Los tres a la vez, como importar movimientos: el código compartido
(`Tamio/Models`, `Data`, `ViewModels`, `Support`) una vez, y las vistas del iPhone, el
iPad y el Mac con su propia forma. Las migraciones las pega Iván en el editor SQL.
**Las constancias hoy no existen en el Mac**: su desglose por fondo es solo
iPhone/iPad, salvo que el encargo pida también la constancia en el Mac.

## Fuentes (QuickBooks, consultadas el 31-oct)
- [Import journal entries in QuickBooks Online (Intuit, EE. UU.)](https://quickbooks.intuit.com/learn-support/en-us/help-article/import-export-data-files/import-journal-entries-quickbooks-online/L4tQBwbs7_US_en_US)
- [Format CSV files to get bank transactions into QuickBooks (Intuit)](https://quickbooks.intuit.com/learn-support/en-us/banking/import-bank-transactions-using-excel-csv-files/00/261910)
- [Class or location for tracking restricted funds (comunidad de Intuit)](https://quickbooks.intuit.com/community/reports-and-accounting-5/class-or-location-for-tracking-restricted-funds-56787)
- [Church fund accounting (comunidad de Intuit)](https://quickbooks.intuit.com/community/other-questions-9/church-fund-accounting-82986)
