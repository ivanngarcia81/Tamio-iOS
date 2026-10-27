# Importar movimientos (ingresos y gastos) desde CSV · plan del 27-oct-2026

> **HECHO el 27-oct** en el iPhone, el iPad y el Mac (`05aa336` … `725811c`), probado contra la
> Iglesia de prueba. Lo que se hizo y cómo se verificó: CONTEXTO §0.-58.

**Por qué:** una iglesia que llevaba la tesorería en Excel solo podía traer
personas y aportes. Los gastos y los ingresos generales (ofrenda del culto,
ventas) había que capturarlos a mano. La pantalla de acceso prometía «Importa
meses anteriores desde CSV» y no era verdad: ya se corrigió (27-oct).

## Lo que decidió Iván (27-oct)

1. **Los ingresos importados entran ya depositados.** Van a un corte
   «Movimientos importados · <archivo>» con estado `depositado`, como los
   aportes importados (decisión del 23-sep). No inflan el saldo en caja ni el
   contador «sin depositar».
2. **Por revisar no pide recibo a lo importado.** Cada movimiento importado
   lleva la marca de su importación (columna nueva en `transactions`). La regla
   «gasto sin comprobante ≥ $1,000» se la salta; «categoría vacía» y
   «duplicado probable» siguen.
3. **Saldo de apertura: avisar y ofrecer.** Si se importan meses anteriores a
   la fecha de apertura (Ajustes › Iglesia), el importador lo dice y ofrece
   mover la apertura al día anterior al primer movimiento importado, con el
   saldo que el tesorero indique. Sin esto el mismo dinero cuenta dos veces.
4. **Una importación se puede deshacer entera.** «Deshacer esta importación»
   en Ajustes › Datos da de baja (borrado lógico) lo que entró de ese archivo y
   su corte.

## Cómo funciona (igual que personas y aportes)

- **Dónde:** «Importar movimientos (CSV)…» en Ajustes › Datos, con su
  plantilla. iPhone, iPad y Mac. Solo administrador y tesorero (la RLS de
  `transactions` solo deja escribir a esos dos).
- **Pasos:** elegir archivo → mapear columnas (`CSVLector`,
  `MapearColumnasView`) → ver qué va a pasar → importar.
- **Columnas:** obligatorias fecha e importe; opcionales tipo, categoría,
  subcategoría, concepto, método, pagado a / aportante, notas.
- **Ingreso o gasto**, las tres formas de un Excel: columna «Tipo»; importe
  negativo = gasto; dos columnas «Entradas» / «Salidas» (la libreta de
  tesorería de toda la vida).
- **Categorías:** `Catalogos.categoriaGuardable` reconoce las del catálogo en
  los dos idiomas. Las demás se listan para emparejarlas con una del catálogo
  o crearlas como categoría propia (`categorias_custom`). Vacía → se queda
  vacía y Por revisar la pide.
- **Aportante:** si el nombre casa con una persona, se liga (`memberUid`) y el
  ingreso cuenta en su ficha y su constancia, como un aporte importado.
- **Sin duplicar:** huella `tipo|día|importe|categoría(clave)|concepto`; lo que
  ya está se salta, también dentro del mismo archivo.
- **Fechas ambiguas** (03/04/2025): se decide mirando todo el archivo (si
  alguna fila tiene un día > 12, el orden queda claro); si no se puede, se
  pregunta.
- **Folios:** se importa en orden de fecha, para que los folios sigan la
  cronología del archivo. Serán posteriores a los ya emitidos: el servidor los
  da al subir (`siguiente_folio`), por iglesia y por tipo.
- **Estado:** `aprobado`.
- **Subida:** por la cola de siempre (`OperacionPendiente`), una a una:
  funciona sin señal. 500 filas = ~1000 peticiones, unos minutos. Si resulta
  lento, una función en el servidor que inserte en lote (después).

## Lo que hay que construir

1. **Servidor** (migración que aplica Iván en el editor SQL): columna
   `transactions.importacion uuid null` y tabla `importaciones` (id, iglesia,
   archivo, quién, cuándo, cuántos, deshecha). RLS como `transactions`.
   Probada con un `.sql` que acaba en rollback, como las otras.
2. **Aparato:** migración GRDB (`importacion` en `movimiento` + tabla local),
   subir y bajar en `MotorSincronizacion`.
3. **`ImportadorMovimientos`** (lógica compartida iOS/Mac, en un archivo de
   `Tamio/Data` que ya existe): campos y alias, tipo por las tres formas,
   fechas, huella, análisis. Pruebas unitarias con archivos reales (Excel en
   español y en inglés, «1.234,56» y «$1,234.56»).
4. **`MovimientosViewModel.importar`:** crear en orden de fecha, el corte
   depositado con los ingresos, la fila de `importaciones`, deshacer.
5. **`CalculadoraRevisiones`:** saltar «sin comprobante» si lleva importación.
6. **Pantallas:** iPhone/iPad (`ImportarAportantesView.swift`, tercera
   plantilla) y Mac (`TablaAportantes.swift` / Ajustes), plantilla
   descargable, aviso del saldo de apertura, «Deshacer esta importación».
7. **Textos:** la presentación de acceso puede volver a prometer «meses
   anteriores»; manual (capítulo de Datos); What's New.

**Tamaño:** 3 a 4 días con las pruebas en los tres aparatos.
