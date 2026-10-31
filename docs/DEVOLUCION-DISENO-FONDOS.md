# Fondos, presupuesto y QuickBooks · devolución al diseño

Escrito el 31-oct-2026 sobre el lienzo «Tamio · Fondos, presupuesto y QuickBooks»
(16 tableros). **Encaja con el plan:** están las 25 pantallas, y las decisiones que
supuso son las recomendadas. Lo de abajo son tres errores que hay que corregir, las
respuestas a sus preguntas y las pantallas que faltan en algún aparato.

El plan técnico ya está en GitHub, rama `mac-target`:
`docs/PLAN-FONDOS-PRESUPUESTO-QUICKBOOKS.md`. El 31-oct no se encontraba porque no
estaba empujado.

## Tres errores que hay que corregir

1. **El número de asiento en «Detalle» se repite** (Q1, nota 8). `TAMIO-<folio>` no
   sirve: ingresos y gastos llevan contadores de folio separados, y existen a la vez el
   ingreso 521 y el gasto 521. QuickBooks junta en un solo asiento los renglones con el
   mismo número, así que mezclaría los dos. Va **con el tipo**: `TAMIO-I-521` para un
   ingreso y `TAMIO-G-521` para un gasto. El resumen se queda como está
   (`TAMIO-2026-10`).
2. **Quién hizo un traspaso no sale de `transaction_historial`** (F5 · F6, nota 8). Ese
   historial solo apunta movimientos, y un traspaso no es un movimiento. Quién y cuándo
   van en la propia fila del traspaso. En pantalla no cambia nada; solo hay que corregir
   la nota.
3. **Dos ubicaciones.** Fondos y QuickBooks van en Ajustes, grupo **GENERAL**, después
   de Categorías: Categorías está en GENERAL, no en IGLESIA (índice y nota 1 de F1 · F2
   iPad y Mac). Y el saldo de apertura de la iglesia está en **Ajustes › Iglesia**,
   sección «Fiscal y contable» (en el Mac, Configuración › Iglesia), no en «Ajustes ›
   Fiscal» (índice, pregunta 3).

## Respuestas a sus preguntas

1. **F9 en el Mac:** Iván aún no decide. Las constancias en el Mac son una función
   entera nueva, aparte de los fondos. Dejen el dibujo como está.
2. **El plan:** ya está en el repo (arriba).
3. **Apertura del General:** correcto. No se escribe: es la apertura de la iglesia menos
   las de los otros fondos.
4. **Un traspaso no es ingreso ni gasto:** correcto.
5. **Ingresos por encima, en verde y sin aviso; P8 solo para gastos:** correcto.
6. **Class solo en QuickBooks Online Plus y Advanced, con el interruptor en Q2:**
   correcto. Va encendido por omisión.
7. **Una línea de presupuesto sin fondo cuenta en el General:** correcto.

## Una nota que queda pendiente de Iván

- **F10 · F11 · F12, nota 5 («Deshacer la importación también quita los fondos que
  creó»).** Hoy, deshacer una importación deja las categorías que creó, porque alguien
  pudo usarlas después. La recomendación es que los fondos hagan lo mismo. Si Iván está
  de acuerdo, la nota cambia a: «Deshacer la importación deja los fondos que creó, como
  las categorías.»

## Lo que falta dibujar

Antes de programar, que cada código diga qué forma tiene en los tres aparatos. Donde
la forma es la de otro aparato, basta con escribirlo en el índice, como ya hicieron con
«iPad = iPhone» e «iPad = Mac». **Hay que dibujar** lo que en el Mac no es la forma
del iPhone:

**En el Mac:**
- **F8 · «Saldos por fondo» en Reportes del Mac.** Ahí Reportes tiene su propia forma:
  pestañas, el conmutador resumen/hoja y el inspector.
- **F10 · El aviso «Fondo restringido en negativo» en Por revisar del Mac**, con su
  inspector y sus dos acciones.
- **Q5 · La primera vez que se exporta**, antes de configurar, en la hoja del Mac.
- **P5 · El presupuesto vacío en el Mac.**
- **P7 · La tarjeta del presupuesto en el Inicio del Mac.**
- **P8 · El aviso «se pasó del presupuesto» en Por revisar del Mac.**

**En el iPhone:**
- **F8 · «Saldos por fondo» en Reportes del iPhone.**
- **F11 · Importar movimientos en el iPhone.** La hoja del iPhone y el iPad
  (`HojaImportarIOS`) no es la del Mac.

**En el iPad: solo decir cuál de las dos formas usa** en F6, F7, F10, F11, F12, Q1, Q2,
Q3, Q5, P3, P4, P5, P7 y P8. Si alguna no es ni la del iPhone ni la del Mac (por
ejemplo, el editor del presupuesto P3 en el iPad apaisado), esa sí se dibuja.
