# Fondos, presupuesto y QuickBooks · respuesta del diseño a la devolución

Escrito el 31-oct-2026, sobre `docs/DEVOLUCION-DISENO-FONDOS.md` (e9ea431). El lienzo
es el mismo («Tamio · Fondos, presupuesto y QuickBooks»,
https://claude.ai/artifact/Ee8Q9mCXJeYqLYZ4QNh4xU) y su copia está en
`docs/diseno-fondos/`: un `.dc.html` por tablero, `tamio.css` con la paleta y los
iconos, y `canvas.json` con el orden y las páginas. **Es la fuente de diseño, no
código de la app:** no entra en el `.pbxproj`.

## Los tres errores, corregidos

1. **Número de asiento del detalle** (Q1 · Q5, nota 8): `TAMIO-I-1043` para un
   ingreso y `TAMIO-G-521` para un gasto; el resumen sigue en `TAMIO-2026-10`. La nota
   añade que pasado de 1,000 renglones se parte en un archivo por mes, como el plan.
2. **Quién hizo un traspaso** (F5 · F6, nota 8): va en la propia fila del traspaso. Un
   traspaso no es un movimiento y no pasa por `transaction_historial`.
3. **Ubicaciones**: Fondos y QuickBooks en el grupo **GENERAL**, después de Categorías,
   también en los dibujos (lista de Configuración del iPad y del Mac en F1 · F2 y en
   Q2). La apertura de la iglesia, en Ajustes › Iglesia › «Fiscal y contable».

## Lo que se alineó con el plan

- **Métodos de pago**: Cheque → «Checking» (Q2 lo tenía en «Undeposited Funds»; Q4
  también).
- **«Lo real» del año pasado, proyectado**: lo aprobado de enero a octubre ÷ la parte
  del año que pasó. Cambian las cifras de 2026 real en P3 (Mac) y en el PDF de la
  propuesta (P6).
- **Aprobar y reabrir el presupuesto: solo el administrador** (3.b). Al tesorero el
  botón le sale apagado (notas de P3 · P4 y de P1 · P2).
- **Deshacer una importación** (F10–F12, nota 5): ya dice lo recomendado, que los
  fondos creados se quedan como las categorías, marcado como pendiente de 1.f.

## Lo que faltaba dibujar (página «Lo que faltaba»)

- **`Faltaba-Mac-F8-F10`**: «Saldos por fondo» en Reportes del Mac (segmento de tipos,
  Mes/Año, periodo, «Vista previa PDF» que conmuta con el resumen, cuatro cifras y las
  tablas) y el aviso F10 en Por revisar del Mac, con la tarjeta y la ficha del
  inspector con sus dos acciones.
- **`Faltaba-Mac-Q5-P5-P7-P8`**: la primera exportación antes de configurar (Q5), el
  presupuesto vacío (P5), Inicio con una fila nueva —Presupuesto a lo ancho y Fondos a
  300 pt— (P7 y F7), y el aviso P8 en Por revisar con su ficha.
- **`Faltaba-iPhone-iPad`**: Reportes del iPhone con cuatro tarjetas y la fila
  «Exportar para QuickBooks…», el detalle de «Saldos por fondo», los dos pasos de
  `HojaImportarIOS` con la fila Fondo y «Fondos que Tamio no tiene», y el editor del
  presupuesto en el iPad apaisado (tabla para el dedo con el reparto en popover).

## La forma de cada código en cada aparato

Está en el índice del lienzo (`Main.dc.html`), con columnas iPhone, iPad y Mac. Para
el iPad, lo que se pidió:

| Código | iPad |
|---|---|
| F6 | = iPhone (hoja de formulario) |
| F7 | = Mac (la fila nueva de Inicio) |
| F10 | = Mac (lista ancha con ficha) |
| F11 | = iPhone (`HojaImportarIOS`) |
| F12 | = iPhone (hoja de filtros) |
| Q1 | = iPhone (hoja de formulario) |
| Q2, Q3 | = iPhone, en el panel de Configuración |
| Q5 | = iPhone |
| P3 | Apaisado: dibujado. Vertical o estrecho: = iPhone |
| P4 | = iPhone (hoja de formulario) |
| P5 | = iPhone, en el panel |
| P7 | = Mac (la fila nueva de Inicio) |
| P8 | = Mac (lista ancha con ficha) |

En el Mac, F6 y P4 son los campos del iPhone dentro de `HojaMac`.

## Para Iván

- **1.e y 1.f** siguen pendientes (constancias en el Mac; deshacer y los fondos).
- **Nueva · el fondo de un gasto.** El plan dice «al registrar un gasto, el General
  por omisión»; el diseño (F2 y F3) toma el fondo de la categoría también en gastos
  —«Ayuda social» → Benevolencia es lo que dispara el aviso de F3—. Recomendación: el
  General, **salvo que la categoría de gasto esté ligada a un fondo en F2**. Cabe en el
  plan (sin ligar, el General) y los restringidos gastan de lo suyo sin elegirlo cada
  vez.
- **Nueva · Reportes del Mac sin inspector.** La devolución habla del inspector de
  Reportes, pero `SeccionMac.alimentaInspector` es falso para Reportes; F8 en el Mac se
  dibujó sin él. Si se quiere, se pide aparte.
- **Reportes del iPhone con cuatro tarjetas**: más bajas y sin «Vista previa PDF»
  dentro (queda en la pulsación larga y en el detalle). `ReportesView` deja el
  carrusel de Cartas para cinco o más.
