# Lo que falta del rediseño 2.0 · encargo de diseño

Escrito el 1-ene-2027 para pedírselo al diseño. Completa el artifact **«Tamio Church 2.0 · Rediseño»**. La 2.0
sale en **los tres aparatos a la vez**: iPhone, iPad y Mac.

Se revisaron por dentro las pantallas de las páginas 1 a 8 y sus plantillas. Aquí solo va lo que **ni está dibujado
ni cae en una plantilla**. Lo demás se construye con lo que ya hay.

**Cada pantalla lleva un código (D1, D2…)**: que el handoff los use, para comprobar después que no falta ninguna.

**Lo que pedimos de vuelta:** cada pantalla en los tres aparatos, en claro y oscuro, con sus estados y con **las
notas al pie que expliquen cada regla**, porque se copian palabra por palabra. Con las piezas, los tamaños y los
colores de la página 2. Los textos tienen que caber en español y en inglés, y con la letra de accesibilidad.

---

## A. Lo que hay que dibujar

### D1. Entrar y crear cuenta
Lo primero que ve una iglesia nueva, y no hay nada dibujado con el aspecto de la 2.0.
- **Bienvenida**, la primera vez que se abre la app.
- **Entrar:** correo y contraseña. Estados: escribiendo, entrando, contraseña equivocada, sin internet.
- **Crear cuenta:** datos, código de 6 dígitos del correo y configurar la iglesia.
- **Recuperar la contraseña.**

La app ya tiene este recorrido (encargo de crear cuenta, R0 a R4). **Los pasos no cambian, solo el aspecto.**

### D2. Suscripción
- **Ajustes › Cuenta:** en prueba, al día, por vencer y vencida. Con «Suscribirse» o «Gestionar suscripción».
- **Franja de «quedan N días»**, arriba de la app.
- **Franja de solo lectura**, con la suscripción vencida: se ve todo y no se guarda nada. Cómo se ven entonces
  «Nuevo», «Editar» y «Guardar».

La hoja de compra es la de Apple y no se dibuja.

### D3. App bloqueada
La pantalla que tapa la app hasta pasar Face ID, Touch ID o el código. Estados: esperando y no reconocido.

### D4. Traer tus datos e importar
Es un recorrido de varios pasos y ninguna plantilla lo cubre. Sirve para personas, aportes y movimientos.
1. **Elegir** qué se importa y el archivo CSV.
2. **Columnas:** cuál del archivo es cuál en Tamio.
3. **Vista previa:** lo que entra, lo que tiene un problema y lo que está repetido.
4. **Resultado**, y la lista de importaciones hechas con **«Deshacer»**.

### D5. Presupuesto
En iPad y Mac hay plantilla («Cuentas del año»). **En el iPhone no**, y el editor no está en ninguno.
- **Resumen en el iPhone:** totales y categorías con su barra. Estados: vacío, borrador, aprobado y pasado de lo
  presupuestado.
- **Editor, en los tres:** una fila por categoría con lo presupuestado el año pasado, lo real y lo de este año.
- **Hojas:** copiar del año pasado, repartir por meses y aprobar.

### D6. Exportar a QuickBooks
En Reportes solo sale el nombre. Falta lo de detrás: elegir el periodo, asignar cuentas, lo que falta por asignar
y el archivo listo.

### D7. Tomar asistencia y repartir puestos
Se usan de pie, durante el culto. No son un formulario.
- **Asistencia:** lista de personas para marcar rápido, con el conteo a la vista y una búsqueda.
- **Puestos del culto:** quién va en cada uno, y los que siguen sin asignar.

---

## B. Preguntas cortas (basta un sí o un no)

1. **Fondos, Presupuesto y QuickBooks** se dibujaron en octubre (F1–F12, P1–P8, Q1–Q5) con el aspecto de antes.
   ¿Se conserva su estructura y solo cambian piezas, tamaños y colores? Con un sí, D5 y D6 se quedan en una
   pantalla de muestra por aparato.
2. **Hojas de captura en iPad y Mac.** Están dibujadas «Nuevo movimiento» en el iPad y «Captura rápida» en el Mac.
   ¿Son el molde de todas las demás: miembro, acta, carta, servicio, actividad y traspaso?
3. **Detalle de un fondo.** Desde el 1-ene deja elegir años anteriores, con el selector de años de la lista del
   cierre (C1), debajo de mes o año. ¿Vale así?

---

## C. Lo que NO hace falta dibujar

Cae en una plantilla de la página 2 o de la 6, y se construye con ella:

| Pantalla | Plantilla |
|---|---|
| Aportantes y su ficha | Lista y ficha |
| Registro | Lista y ficha |
| Cartas, Servicios e Informes | Documento; en el iPhone, lista y ficha |
| Actas en iPhone e iPad | Como el Mac, que sí está dibujado |
| Fondos | Cuentas del año; en el iPhone, ficha |
| Las demás secciones de Ajustes | Ajustes |
| Cierre de mes | Dibujado entero, C1 a C23 |

Si alguna pide algo distinto de su plantilla, que lo diga el handoff. Si no dice nada, manda la plantilla.
