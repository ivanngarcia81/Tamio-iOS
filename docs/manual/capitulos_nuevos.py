"""Los capítulos 18–21 del manual (Fondos, Presupuesto, QuickBooks y Cierre de mes)
y el donativo del capítulo 5 · 3-nov-2026, y 1-ene-2027 el 21.

**Estas sí son fuentes.** Las del manual original se perdieron (LEEME.md); los
capítulos nuevos se escriben aquí en HTML, Chrome sin interfaz los imprime con la
misma maqueta que el resto (medida sobre el PDF publicado: Helvetica Neue, los
mismos tamaños, colores, márgenes y marcos de las capturas) y se pegan al PDF
publicado antes de «Preguntas frecuentes», que pasa a ser el capítulo 22. Así
no se mueve ninguna página de las que ya existen. Además:

  · página 2 (índice): las filas 18–21 nuevas y la 22;
  · páginas 3 y 31 y la última: lo que dejó de ser verdad al llegar «Crear cuenta» (1.3.0)
    y la suscripción dentro de la app (1.2.0), en `CORRECCIONES`;
  · página 12 (capítulo 5): «Lo que la iglesia dona», al pie, donde había sitio;
  · la última página: «CAPÍTULO 18» → 22 y su número de página.

Uso (PyMuPDF en un entorno aparte, Chrome instalado):
    python capitulos_nuevos.py <fuentes HN> <capturas> <entrada.pdf> <salida.pdf> es|en
<fuentes HN> tiene HN.ttf y HN-Bold.ttf (de /System/Library/Fonts/HelveticaNeue.ttc);
<capturas> los JPEG de `capturar.sh telefono testManualCapitulosNuevos es|en` (m-…) y de
`testManualCierre` (c-…). Las que no cambian se sacan del PDF ya publicado:
    python capitulos_nuevos.py --sacar <publicado.pdf> <capturas> es|en
"""
import html
import os
import pathlib
import re
import subprocess
import sys
import tempfile

import pymupdf

CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
TEAL = (0x0F / 255, 0x5F / 255, 0x63 / 255)
TEAL_VIVO = (0x17 / 255, 0x8A / 255, 0x8F / 255)
TINTA = (0x1D / 255, 0x23 / 255, 0x26 / 255)
GRIS = (0x5B / 255, 0x64 / 255, 0x68 / 255)
PIE = (0x8A / 255, 0x93 / 255, 0x96 / 255)
RAYA = None  # se mide en el índice

CSS = """
@page { size: 612pt 792pt; margin: 51pt 54pt 40pt 54pt; }
* { box-sizing: border-box; }
html, body { margin: 0; padding: 0; }
body { font-family: "Helvetica Neue"; color: #1d2326; font-size: 10.5pt; line-height: 16.5pt;
       -webkit-print-color-adjust: exact; print-color-adjust: exact; }
.pagina { height: 700pt; overflow: hidden; page-break-after: always; position: relative; }
.pagina:last-child { page-break-after: auto; }
.cap { font-weight: bold; font-size: 10pt; line-height: 12pt; color: #178a8f; letter-spacing: 1.6pt;
       margin: 0; }
h1 { font-size: 22pt; line-height: 26pt; margin: 4pt 0 10pt 0; font-weight: bold; }
.lead { font-size: 11.5pt; line-height: 17pt; color: #5b6468; margin: 0 0 18pt 0; }
h2 { font-size: 13pt; line-height: 16pt; color: #0f5f63; font-weight: bold; margin: 0 0 6pt 0; }
p { margin: 0 0 8pt 0; }
b { font-weight: bold; }
.ui { font-weight: bold; color: #0f5f63; }
kbd { font-family: "Helvetica Neue"; font-size: 9pt; background: #f6f8f8; border: 0.75pt solid #d9e0e2;
      border-radius: 3pt; padding: 0 3pt; }
.seccion { margin-top: 18pt; }
.figuras { display: flex; justify-content: center; gap: 79pt; margin: 4pt 0 22pt 0; }
.figuras.tres { gap: 40pt; }
figure { margin: 0; text-align: center; }
figure img { display: block; width: 100pt; height: 217.4pt; border: 0.75pt solid #cfd6d8;
             border-radius: 12pt; margin: 0 auto; }
figcaption { font-size: 8.5pt; line-height: 11pt; color: #5b6468; margin-top: 6pt; max-width: 150pt; }
.lado { float: right; width: 133pt; margin: 0 0 10pt 18pt; }
.lado img { width: 133pt; height: 289pt; border-radius: 15pt; }
ul { list-style: none; margin: 0 0 8pt 0; padding: 0; }
ul li { position: relative; padding-left: 16pt; margin-bottom: 4pt; }
ul li::before { content: ""; position: absolute; left: 4pt; top: 6.5pt; width: 4pt; height: 4pt;
                border-radius: 2pt; background: #1d2326; }
ol { list-style: none; margin: 0 0 8pt 0; padding: 0; counter-reset: paso; }
ol li { position: relative; padding-left: 24pt; margin-bottom: 5pt; counter-increment: paso; }
ol li::before { content: counter(paso); position: absolute; left: 0; top: 0.5pt; width: 16pt; height: 16pt;
                border-radius: 8pt; background: #178a8f; color: #fff; font-weight: bold; font-size: 8.5pt;
                line-height: 16pt; text-align: center; }
.nota { background: #e6f4f4; border-left: 2pt solid #178a8f; border-radius: 0 4pt 4pt 0;
        padding: 9pt 14pt 9pt 12pt; font-size: 10pt; line-height: 15pt; margin: 12pt 0 8pt 0; }
.nota.calida { background: #f3f0ea; border-left-color: #b8894a; }
/* Junto a una captura flotante, el recuadro se queda a su lado y no por debajo. */
.nota { overflow: hidden; }
.lado figcaption { max-width: 133pt; }
.nota b.t { display: block; margin-bottom: 2pt; }
.nota p { margin: 0; }
"""


def ui(t):
    return f'<span class="ui">{t}</span>'


def fig(img, pie):
    return f'<figure><img src="{img}"><figcaption>{pie}</figcaption></figure>'


def lado(img, pie):
    return f'<figure class="lado"><img src="{img}"><figcaption>{pie}</figcaption></figure>'


# ---------------------------------------------------------------------------
# El texto. Los rótulos se copian de los `L.t` del código (LEEME, «Reglas»).
# ---------------------------------------------------------------------------

def paginas_es(c):
    return [
        # 18 · Fondos (1)
        f"""
<p class="cap">CAPÍTULO 18</p>
<h1>Fondos</h1>
<p class="lead">Un fondo guarda dinero para algo: el templo nuevo, las misiones, ayudar a una familia.
El saldo de la iglesia no cambia: solo se reparte, y cada quien sabe cuánto queda para cada cosa.</p>
<div class="figuras">{fig(c('m-fondos-lista'), 'Tesorería › Fondos')}{fig(c('m-fondo-detalle'), 'El detalle de un fondo')}</div>
<p><b>Dónde está:</b> iPhone, {ui('Tesorería › Fondos')}; se crean en {ui('Ajustes › Fondos')}.
iPad y Mac, {ui('Fondos')} en la barra lateral; se crean en {ui('Configuración › Fondos')}.
Mientras no crees ninguno, todo está en el {b('General')} y Tamio no te pregunta nada.</p>
<div class="seccion"><h2>Crear un fondo</h2>
<ol>
<li>Ve a {ui('Ajustes › Fondos')} y toca {ui('Crear el primer fondo')} (después, {ui('+')}).</li>
<li>Escribe el {b('nombre')} y, si quieres, para qué es.</li>
<li>Elige {b('Libre')} o {b('Restringido')}. Libre: apartado por decisión de la junta. Restringido:
el donante indicó para qué se usa.</li>
<li>Pon el {b('saldo de apertura')}: lo que ya estaba juntado para ese fondo.</li>
<li>En {ui('Elegir categorías')} marca las que le llevan dinero (por ejemplo, Misiones) y toca {ui('Guardar')}.</li>
</ol></div>
<div class="nota"><b class="t">El General</b><p>Es lo que no está en ningún otro fondo. Su apertura es la
de la iglesia menos la de los demás fondos, así que la suma de los fondos siempre es el saldo de tesorería.</p></div>
""",
        # 18 · Fondos (2)
        f"""
<div class="figuras">{fig(c('m-gasto-fondo'), 'El gasto toma el fondo de su categoría')}{fig(c('m-traspaso'), 'Un traspaso entre fondos')}</div>
<h2>El fondo de cada ingreso y gasto</h2>
<p>Al capturar, el campo {b('Fondo')} se llena solo con el de la categoría ({b('Por la categoría')}); si la
categoría no está en ningún fondo, va al General. Puedes cambiarlo a mano. Si un gasto deja un fondo
restringido en negativo, Tamio te lo avisa al guardar y en {ui('Por revisar')}, pero no te lo impide.</p>
<div class="seccion"><h2>Traspasos entre fondos</h2>
<p>Para cubrir lo que falta en un fondo o mover lo que se apartó, toca {ui('Hacer traspaso')} en
{ui('Tesorería › Fondos')} (en la Mac, {ui('Traspaso…')} o <kbd>⌘N</kbd> en Fondos). Eliges de qué fondo a
cuál y cuánto, y Tamio te enseña cómo quedan los dos. Un traspaso no es ingreso ni gasto: el saldo de
tesorería no cambia. Queda en el detalle de los dos fondos, y si lo eliminas, se apunta en el {b('Registro')}.</p></div>
<div class="seccion"><h2>Los fondos en el resto de Tamio</h2>
<ul>
<li>{b('Saldos por fondo')} ({ui('Reportes')}): con qué empezó cada fondo, lo que entró, lo que salió, los
traspasos y con qué terminó, en pantalla y en PDF.</li>
<li>{b('Inicio')} enseña la tarjeta de Fondos, y {ui('Periodo y filtros')} de Movimientos deja ver uno solo.</li>
<li>La {b('constancia anual')} puede llevar el desglose por fondo; el total aportado es el mismo.</li>
<li>Al {b('importar desde Excel')}, una columna Fondo pone cada movimiento en el suyo (capítulo 4).</li>
</ul></div>
""",
        # 19 · Presupuesto (1)
        f"""
<p class="cap">CAPÍTULO 19</p>
<h1>Presupuesto</h1>
<p class="lead">El plan del año, categoría por categoría, y cómo va lo real contra él: en el mes, en lo
que va del año y en el año completo.</p>
<div class="figuras">{fig(c('m-pres-anio'), 'El año aprobado')}{fig(c('m-pres-va'), 'En lo que va del año')}</div>
<p><b>Dónde está:</b> iPhone, {ui('Tesorería › Presupuesto')}. iPad y Mac, {ui('Presupuesto')} en la barra
lateral. El PDF, en {ui('Reportes › Presupuesto contra lo real')}.</p>
<div class="seccion"><h2>Armarlo</h2>
<ol>
<li>Abre el año. Si está vacío, elige {ui('Copiar del año pasado')} (con {ui('Redondear a $10')}, si quieres)
o {ui('Empezar en blanco')}.</li>
<li>En Ingresos y en Gastos, toca {ui('Agregar categoría')} y escribe el monto del año. En {b('Reparto')}
puedes cambiar lo de cada mes.</li>
<li>Abajo ves si {b('Sobra')} o {b('Falta')}: lo presupuestado de ingresos contra lo de gastos.</li>
<li>Cuando esté listo, toca {ui('Más › Aprobar')}. Antes de aprobar, el PDF sale como
{b('Propuesta de presupuesto')}, para presentarla.</li>
</ol></div>
<div class="nota"><b class="t">Quién hace qué</b><p>El tesorero arma y copia el presupuesto; solo el
administrador lo aprueba o lo reabre. Lo aprobado ya no se edita, tampoco desde otro aparato: para
cambiarlo, {ui('Reabrir')}. La secretaría lo ve en Reportes.</p></div>
""",
        # 19 · Presupuesto (2)
        f"""
{lado(c('m-pres-editor'), 'El editor del presupuesto')}
<h2>Cómo va el año</h2>
<p>Arriba eliges {ui('Mes')}, {ui('En lo que va')} o {ui('Año completo')}. Cada categoría enseña lo gastado de lo
presupuestado y su barra; lo que se pasó sale en rojo («Se pasó $…»). Toca una categoría para ver sus
doce meses. Si usas fondos, las líneas se agrupan por fondo.</p>
<p>En {b('Inicio')}, la tarjeta {b('Gastos del año')} te dice cómo vas, y {ui('Por revisar')} avisa cuando
alguna categoría se pasa del presupuesto.</p>
<div class="seccion"><h2>El PDF para la asamblea</h2>
<p>{ui('Más › Ver PDF')} o {ui('Reportes › Presupuesto contra lo real')} arma la hoja con lo presupuestado,
lo real y la diferencia de cada categoría, con el logo y las firmas, lista para {ui('Compartir')}.</p></div>
<div class="nota calida"><b class="t">Si una categoría no tiene presupuesto</b><p>No se compara contra
$0.00: su detalle dice «Sin presupuesto» y lo gastado se ve igual. Agrégala en el editor cuando
quieras planearla.</p></div>
""",
        # 20 · QuickBooks (1)
        f"""
<p class="cap">CAPÍTULO 20</p>
<h1>Exportar a QuickBooks</h1>
<p class="lead">Si la contabilidad de la iglesia se lleva en QuickBooks Online, Tamio prepara el archivo de
asientos para importarlo. Tamio no entra en la cuenta del contador ni cambia nada en ella.</p>
<div class="figuras">{fig(c('m-qb-mapeo'), 'El mapeo: a qué cuenta va cada cosa')}{fig(c('m-qb-exportar'), 'Lo que va en el archivo')}</div>
<p><b>Dónde está:</b> iPhone, {ui('Tesorería › Reportes › Exportar para QuickBooks…')}; el mapeo, en
{ui('Ajustes › QuickBooks')}. iPad, el botón de la barra de Reportes. Mac, {ui('Reportes')} o
{ui('Archivo › Exportar para QuickBooks…')}. Solo para el administrador y el tesorero.</p>
<div class="seccion"><h2>La primera vez: el mapeo</h2>
<p>Cada categoría, método de pago y fondo necesita su cuenta de QuickBooks. {ui('Preparar el mapeo')} pone
sugerencias (Tithes, Offerings, Checking…): cámbialas para que se escriban {b('igual')} que en el plan de
cuentas. Con {ui('Separar fondos con Class')}, cada fondo va a su clase; sin Class, QuickBooks no separa
los fondos.</p></div>
""",
        # 20 · QuickBooks (2)
        f"""
<h2>Exportar un periodo</h2>
<ol>
<li>Abre {ui('Exportar para QuickBooks…')} y elige el periodo.</li>
<li>Elige {b('Resumen mensual')} (un asiento por mes, con el total de cada categoría y fondo) o {b('Detalle')}
(un asiento por movimiento, con su folio y su concepto).</li>
<li>Revisa {b('Va en el archivo')} y los avisos: lo que espera visto bueno está en Por revisar y no va.</li>
<li>Toca {ui('Exportar y compartir')}: sale el archivo CSV y un PDF con los pasos para subirlo, listos
para mandarlos al contador.</li>
</ol>
<div class="seccion"><h2>En QuickBooks</h2>
<p>El importador de QuickBooks {b('no crea cuentas ni clases')}. Antes de la primera vez, crea las
cuentas con los mismos nombres del mapeo, enciende {b('Track classes')} y crea una clase por fondo.
Después, en QuickBooks, importa el CSV como asientos de diario (journal entries): las columnas se
emparejan solas. Los traspasos entre fondos van contra la cuenta {b('Transfers Between Funds')}
(patrimonio), para que el balance de cada fondo cuadre.</p></div>
<div class="nota calida"><b class="t">Un periodo, una vez</b><p>QuickBooks no deshace una importación.
Tamio apunta cada exportación en {ui('Ajustes › QuickBooks')} y te avisa si un mes ya se exportó o si
algo cambió después.</p></div>
""",
        # 21 · Cierre de mes (1)
        f"""
<p class="cap">CAPÍTULO 21</p>
<h1>Cierre de mes</h1>
<p class="lead">Al terminar el mes, compara Tamio con el estado de cuenta del banco, déjalo firmado por dos
personas y bloquea las cifras. Es lo que pide una junta o un auditor.</p>
<div class="figuras">{fig(c('c-lista'), 'Tesorería › Cierre de mes')}{fig(c('c-preparar'), 'Lo que falta para cerrar')}</div>
<p><b>Dónde está:</b> iPhone, {ui('Tesorería › Cierre de mes')}. iPad y Mac, {ui('Cierre de mes')} en la barra
lateral. Lo ven el administrador y el tesorero. No es obligatorio: si no cierras ningún mes, Tamio
funciona igual que siempre.</p>
<div class="seccion"><h2>Preparar el mes</h2>
<ol>
<li>La primera vez, Tamio propone empezar por el último mes que terminó. Después los meses van en orden,
y cada uno se puede cerrar desde el día 1 del siguiente.</li>
<li>Abre el mes y repasa la lista: en naranja está lo que falta; en verde, lo que ya quedó.</li>
<li>Resuelve lo que espera visto bueno en {ui('Por revisar')}, compara cada cuenta y tarjeta con su estado
de cuenta, y cuenta el {b('Efectivo en caja')}.</li>
</ol>
<p>Lo que avanzas se guarda solo: otra persona puede seguir desde su aparato.</p></div>
<div class="nota"><b class="t">Solo avisa</b><p>Un gasto sin comprobante o un cheque de hace más de 90 días
no impiden cerrar. Salen escritos en el PDF.</p></div>
""",
        # 21 · Cierre de mes (2)
        f"""
<div class="figuras">{fig(c('c-no-cuadra'), 'Una cuenta que no cuadra')}{fig(c('c-diferencia'), 'Tamio busca la diferencia')}</div>
<h2>Comparar una cuenta con el banco</h2>
<ol>
<li>Con el estado de cuenta en la mano, abre la cuenta y escribe el {b('Saldo final')} y la {b('Fecha de corte')}.</li>
<li>Tamio parte del saldo inicial, suma lo que entró y lo que salió del banco, y te dice si coincide.</li>
<li>En {b('Falta por resolver')} están las líneas del banco que no están en Tamio. Toca una para apuntarla o
emparejarla (capítulo 9).</li>
<li>Si no cuadra, toca {ui('Encontrar la diferencia')}: Tamio busca un movimiento por ese monto, uno con el
signo al revés o unas líneas que lo sumen, y te dice qué es lo más probable.</li>
</ol>
<p>No hay un botón para «ajustar» la diferencia: con una cuenta que no cuadra, el mes no se cierra.</p>
<div class="seccion"><h2>El efectivo y la iglesia entera</h2>
<p>En {b('Efectivo en caja')} escribes lo que contaste hoy. Al final, {b('La iglesia entera')} compara lo que
hay en todas las cuentas con los libros. Si queda algo {b('Sin explicar')}, puedes cerrar si escribes el
motivo, que sale en el PDF.</p></div>
<div class="nota"><b class="t">Sin banco conectado</b><p>También se puede cerrar. El saldo de cada cuenta se
escribe a mano, con el estado de cuenta delante, y el PDF lo dice: «Sin conciliar con el banco».</p></div>
""",
        # 21 · Cierre de mes (3)
        f"""
<div class="figuras tres">{fig(c('c-firmar'), 'Antes de cerrar')}{fig(c('c-segunda-firma'), 'La segunda firma')}{fig(c('c-cerrado'), 'El mes cerrado')}</div>
<h2>Cerrar y firmar</h2>
<p>Con todo listo, toca {ui('Revisar y cerrar')} y después {ui('Cerrar y firmar')}. A la otra persona con acceso
a Tesorería le sale en {ui('Por revisar')}: mira las cifras y toca {ui('Firmar')}, o {ui('Devolver')} con una
nota. Quien cierra no puede dar la segunda firma. Si nadie más tiene acceso a Tesorería, basta con una.</p>
<div class="seccion"><h2>Qué queda bloqueado</h2>
<p>Las cifras de ese mes y de todos los anteriores, en todos los aparatos. Un comprobante o una nota sí se
pueden agregar. El {b('PDF del cierre')}, con las cuentas, las firmas y los avisos, se comparte desde el mes o
en {ui('Reportes › Cierre de mes')}; mientras falta la segunda firma, sale como provisional.</p></div>
<div class="seccion"><h2>Reabrir un mes</h2>
<p>Solo el administrador puede, empezando por el último mes cerrado, y tiene que escribir el motivo, que
queda en el {b('Registro')}. Las firmas se anulan y hay que cerrar y firmar de nuevo; la versión anterior
se guarda.</p></div>
<div class="nota calida"><b class="t">Sin internet</b><p>Cerrar, firmar y reabrir necesitan conexión. Si alguien
anotó algo sin señal en un mes que ya estaba cerrado, no entra en las cifras: sale en {ui('Por revisar')}
como «No entró: mes cerrado», para que decidas qué hacer con él.</p></div>
""",
    ]


def paginas_en(c):
    return [
        f"""
<p class="cap">CHAPTER 18</p>
<h1>Funds</h1>
<p class="lead">A fund holds money for something: the new building, missions, helping a family. The
church’s balance doesn’t change; it’s only split, so everyone knows how much is left for each purpose.</p>
<div class="figuras">{fig(c('m-fondos-lista'), 'Treasury › Funds')}{fig(c('m-fondo-detalle'), 'A fund’s detail')}</div>
<p><b>Where it is:</b> iPhone, {ui('Treasury › Funds')}; you create them in {ui('Settings › Funds')}.
iPad and Mac, {ui('Funds')} in the sidebar; you create them in {ui('Settings › Funds')}.
Until you create one, everything is in the {b('General')} fund and Tamio asks nothing.</p>
<div class="seccion"><h2>Create a fund</h2>
<ol>
<li>Go to {ui('Settings › Funds')} and tap {ui('Create the first fund')} (later, {ui('+')}).</li>
<li>Type the {b('name')} and, if you like, what it’s for.</li>
<li>Choose {b('Unrestricted')} or {b('Restricted')}. Unrestricted: set aside by the board.
Restricted: the donor said what it’s for.</li>
<li>Enter the {b('opening balance')}: what was already set aside for that fund.</li>
<li>In {ui('Choose categories…')} check the ones that bring it money (for example, Missions) and tap {ui('Save')}.</li>
</ol></div>
<div class="nota"><b class="t">The General fund</b><p>It’s whatever isn’t in any other fund. Its opening
balance is the church’s minus the other funds’, so the sum of funds is always the treasury balance.</p></div>
""",
        f"""
<div class="figuras">{fig(c('m-gasto-fondo'), 'The expense takes its category’s fund')}{fig(c('m-traspaso'), 'A transfer between funds')}</div>
<h2>The fund of each income and expense</h2>
<p>When you record one, the {b('Fund')} field fills in from its category ({b('From the category')}); if the
category isn’t in any fund, it goes to General. You can change it by hand. If an expense leaves a
restricted fund below zero, Tamio warns you when saving and in {ui('To review')}, but doesn’t stop you.</p>
<div class="seccion"><h2>Transfers between funds</h2>
<p>To cover a shortfall or move money that was set aside, tap {ui('Make a transfer')} in
{ui('Treasury › Funds')} (on the Mac, {ui('Transfer…')} or <kbd>⌘N</kbd> in Funds). Choose from which fund to
which and how much, and Tamio shows how both end up. A transfer isn’t income or an expense: the
treasury balance doesn’t change. It shows in both funds’ detail, and if you delete it, it’s noted in the
{b('Log')}.</p></div>
<div class="seccion"><h2>Funds in the rest of Tamio</h2>
<ul>
<li>{b('Fund balances')} ({ui('Reports')}): what each fund started with, what came in, what went out, the
transfers and what it ended with, on screen and as a PDF.</li>
<li>{b('Home')} shows the Funds card, and {ui('Period & filters')} in Transactions lets you see just one.</li>
<li>The {b('annual statement')} can include the breakdown by fund; the total given is the same.</li>
<li>When {b('importing from Excel')}, a Fund column puts each transaction in its own (chapter 4).</li>
</ul></div>
""",
        f"""
<p class="cap">CHAPTER 19</p>
<h1>Budget</h1>
<p class="lead">The year’s plan, category by category, and how the actual numbers compare: for the month,
year to date and the full year.</p>
<div class="figuras">{fig(c('m-pres-anio'), 'The approved year')}{fig(c('m-pres-va'), 'Year to date')}</div>
<p><b>Where it is:</b> iPhone, {ui('Treasury › Budget')}. iPad and Mac, {ui('Budget')} in the sidebar.
The PDF, in {ui('Reports › Budget vs. actual')}.</p>
<div class="seccion"><h2>Build it</h2>
<ol>
<li>Open the year. If it’s empty, choose {ui('Copy last year')} (with {ui('Round to $10')}, if you like) or
{ui('Start blank')}.</li>
<li>Under Income and Expenses, tap {ui('Add category')} and type the year’s amount. In {b('Spread')} you
can change each month.</li>
<li>At the bottom you see whether there’s money {b('Left over')} or {b('Short')}: budgeted income against
budgeted expenses.</li>
<li>When it’s ready, tap {ui('More › Approve')}. Before it’s approved, the PDF comes out as a
{b('Budget proposal')}, ready to present.</li>
</ol></div>
<div class="nota"><b class="t">Who does what</b><p>The treasurer builds and copies the budget; only the
administrator approves or reopens it. An approved budget can’t be edited, not even from another
device: to change it, {ui('Reopen')}. The secretary sees it in Reports.</p></div>
""",
        f"""
{lado(c('m-pres-editor'), 'The budget editor')}
<h2>How the year is going</h2>
<p>At the top choose {ui('Month')}, {ui('Year to date')} or {ui('Full year')}. Each category shows what was
spent out of what was budgeted, with its bar; anything over shows in red (“Over by $…”). Tap a category
to see its twelve months. If you use funds, lines are grouped by fund.</p>
<p>On {b('Home')}, the {b('Expenses this year')} card tells you how you’re doing, and {ui('To review')}
warns you when a category goes over budget.</p>
<div class="seccion"><h2>The PDF for the meeting</h2>
<p>{ui('More › View PDF')} or {ui('Reports › Budget vs. actual')} builds the page with what was budgeted,
the actual and the difference for each category, with the logo and signatures, ready to {ui('Share')}.</p></div>
<div class="nota calida"><b class="t">If a category has no budget</b><p>It isn’t compared against $0.00:
its detail says “No budget” and what was spent still shows. Add it in the editor whenever you want to
plan it.</p></div>
""",
        f"""
<p class="cap">CHAPTER 20</p>
<h1>Export to QuickBooks</h1>
<p class="lead">If the church’s books are kept in QuickBooks Online, Tamio prepares the journal-entry file
to import. Tamio doesn’t sign in to the accountant’s account or change anything in it.</p>
<div class="figuras">{fig(c('m-qb-mapeo'), 'The mapping: which account each thing goes to')}{fig(c('m-qb-exportar'), 'What goes in the file')}</div>
<p><b>Where it is:</b> iPhone, {ui('Treasury › Reports › Export for QuickBooks…')}; the mapping, in
{ui('Settings › QuickBooks')}. iPad, the button in the Reports bar. Mac, {ui('Reports')} or
{ui('File › Export for QuickBooks…')}. Only for the administrator and the treasurer.</p>
<div class="seccion"><h2>The first time: the mapping</h2>
<p>Each category, payment method and fund needs its QuickBooks account. {ui('Prepare the mapping')} fills in
suggestions (Tithes, Offerings, Checking…): change them so they’re spelled {b('exactly')} as in the chart
of accounts. With {ui('Separate funds with Class')}, each fund goes to its class; without Class,
QuickBooks doesn’t separate the funds.</p></div>
""",
        f"""
<h2>Export a period</h2>
<ol>
<li>Open {ui('Export for QuickBooks…')} and choose the period.</li>
<li>Choose {b('Monthly summary')} (one entry per month, with the total for each category and fund) or
{b('Detail')} (one entry per transaction, with its folio and description).</li>
<li>Check {b('Goes in the file')} and the warnings: anything waiting for approval is in To review and
isn’t included.</li>
<li>Tap {ui('Export and share')}: you get the CSV file and a PDF with the steps to upload it, ready to send
to the accountant.</li>
</ol>
<div class="seccion"><h2>In QuickBooks</h2>
<p>The QuickBooks importer {b('doesn’t create accounts or classes')}. Before the first time, create the
accounts with the same names as the mapping, turn on {b('Track classes')} and create one class per fund.
Then, in QuickBooks, import the CSV as journal entries: the columns match on their own. Transfers
between funds go against the {b('Transfers Between Funds')} account (equity), so each fund’s balance
adds up.</p></div>
<div class="nota calida"><b class="t">One period, once</b><p>QuickBooks doesn’t undo an import. Tamio
records each export in {ui('Settings › QuickBooks')} and warns you if a month was already exported or if
something changed afterward.</p></div>
""",
        f"""
<p class="cap">CHAPTER 21</p>
<h1>Month-end close</h1>
<p class="lead">When the month ends, compare Tamio with the bank statement, have two people sign it and lock
the figures. It’s what a board or an auditor asks for.</p>
<div class="figuras">{fig(c('c-lista'), 'Treasury › Month-end close')}{fig(c('c-preparar'), 'What’s left before closing')}</div>
<p><b>Where it is:</b> iPhone, {ui('Treasury › Month-end close')}. iPad and Mac, {ui('Month-end close')} in the
sidebar. The administrator and the treasurer see it. It’s optional: if you never close a month, Tamio works
just as before.</p>
<div class="seccion"><h2>Prepare the month</h2>
<ol>
<li>The first time, Tamio suggests starting with the last month that ended. After that, months go in order,
and each one can be closed from the 1st of the next.</li>
<li>Open the month and go through the list: what’s missing is in orange; what’s done is in green.</li>
<li>Resolve what’s awaiting approval in {ui('To review')}, compare each account and card with its statement,
and count the {b('Cash on hand')}.</li>
</ol>
<p>Your progress saves on its own: someone else can continue from their device.</p></div>
<div class="nota"><b class="t">Just a heads-up</b><p>An expense without a receipt or a check over 90 days old
doesn’t block closing. It’s written in the PDF.</p></div>
""",
        f"""
<div class="figuras">{fig(c('c-no-cuadra'), 'An account that’s off')}{fig(c('c-diferencia'), 'Tamio looks for the difference')}</div>
<h2>Compare an account with the bank</h2>
<ol>
<li>With the statement in hand, open the account and enter the {b('Ending balance')} and the
{b('Statement date')}.</li>
<li>Tamio takes the starting balance, adds what came in and out of the bank, and tells you whether it matches.</li>
<li>{b('Left to resolve')} lists the bank lines that aren’t in Tamio. Tap one to record it or match it
(chapter 9).</li>
<li>If it’s off, tap {ui('Find the difference')}: Tamio looks for a transaction for that amount, one with the
wrong sign or lines that add up to it, and tells you what’s most likely.</li>
</ol>
<p>There’s no button to “adjust” the difference: if an account is off, the month can’t be closed.</p>
<div class="seccion"><h2>Cash and the whole church</h2>
<p>In {b('Cash on hand')} you enter what you counted today. At the end, {b('The whole church')} compares what’s
in all the accounts with the books. If something is left {b('Unexplained')}, you can close if you write the
reason, which goes in the PDF.</p></div>
<div class="nota"><b class="t">Without a connected bank</b><p>You can close too. Each account’s balance is typed
in by hand, with the statement in front of you, and the PDF says so: “Not reconciled with the bank.”</p></div>
""",
        f"""
<div class="figuras tres">{fig(c('c-firmar'), 'Before closing')}{fig(c('c-segunda-firma'), 'The second signature')}{fig(c('c-cerrado'), 'The closed month')}</div>
<h2>Close and sign</h2>
<p>When everything’s ready, tap {ui('Review and close')} and then {ui('Close and sign')}. The other person with
access to Treasury sees it in {ui('To review')}: they check the figures and tap {ui('Sign')}, or
{ui('Send back')} with a note. Whoever closes can’t give the second signature. If no one else has access to
Treasury, one is enough.</p>
<div class="seccion"><h2>What gets locked</h2>
<p>The figures for that month and every month before it, on every device. You can still add a receipt or a
note. The {b('close PDF')}, with the accounts, the signatures and the notices, can be shared from the month or
in {ui('Reports › Month-end close')}; while the second signature is missing, it comes out as provisional.</p></div>
<div class="seccion"><h2>Reopen a month</h2>
<p>Only the administrator can, starting with the last closed month, and they have to write the reason, which
stays in the {b('Log')}. The signatures are voided and the month has to be closed and signed again; the
previous version is kept.</p></div>
<div class="nota calida"><b class="t">Without internet</b><p>Closing, signing and reopening need a connection.
If someone recorded something offline in a month that was already closed, it doesn’t go into the figures: it
shows in {ui('To review')} as “Didn’t go in: month closed,” so you can decide what to do with it.</p></div>
""",
    ]


def b(t):
    return f"<b>{t}</b>"


TEXTOS = {
    "es": {
        "paginas": paginas_es,
        "pie": "Tamio Church · Manual de uso",
        "capitulo": "CAPÍTULO",
        "indice": [("Fondos", "Apartar dinero, traspasos y saldos por fondo"),
                   ("Presupuesto", "El plan del año y lo real contra él"),
                   ("Exportar a QuickBooks", "El mapeo y el archivo de asientos"),
                   ("Cierre de mes", "Comparar con el banco, dos firmas y bloquear")],
        "faq": "Preguntas frecuentes y ayuda",
        "dona_ancla": "Si importas el mismo archivo dos veces, no se duplica nadie.",
        "dona_titulo": "Lo que la iglesia dona",
        "dona": [
            ("Cuando la iglesia entrega un donativo (a un misionero, a otra iglesia, a una familia), abre el gasto y toca ", 0),
            ("Compartir › Comprobante de donativo entregado…", 1),
            (" (en la Mac, el botón del inspector): sale una hoja con el folio, a quién se entregó y el importe, "
             "lista para firmar y dar. En las iglesias en dólares, la constancia anual ya dice que la iglesia no "
             "entregó bienes ni servicios a cambio, como pide el IRS.", 0),
        ],
    },
    "en": {
        "paginas": paginas_en,
        "pie": "Tamio Church · User guide",
        "capitulo": "CHAPTER",
        "indice": [("Funds", "Setting money aside, transfers and fund balances"),
                   ("Budget", "The year’s plan and the actual against it"),
                   ("Export to QuickBooks", "The mapping and the journal-entry file"),
                   ("Month-end close", "Compare with the bank, two signatures and lock")],
        "faq": "FAQ and help",
        "dona_ancla": None,
        "dona_titulo": "What the church gives",
        "dona": [
            ("When the church gives a donation (to a missionary, another church, a family), open the expense and tap ", 0),
            ("Share › Receipt for a donation given…", 1),
            (" (on the Mac, the button in the inspector): you get a page with the folio, who it was given to and "
             "the amount, ready to sign and hand over. For churches in dollars, the annual statement now says no "
             "goods or services were provided in exchange, as the IRS requires.", 0),
        ],
    },
}


# Lo que dejó de ser verdad en las páginas viejas: (página, cómo empieza cada renglón que
# se quita, lo que va en su sitio). El primer renglón da la x, la línea base y el tamaño; el
# texto nuevo no puede ocupar más renglones que el que quita, así que nada se mueve.
# Página -1: la última. Estilos: 0 normal, 1 rótulo de la app, 2 negrita.
CORRECCIONES = {
    "es": [
        (3, ["La app no tiene botón"], [("Hay dos formas de entrar por primera vez:", 0)]),
        (3, ["Tamio se contrata por iglesia", "correo de invitación. Al abrirlo", "iglesia nueva."],
         [("Si tu iglesia es nueva en Tamio,", 2), (" toca ", 0), ("Crear cuenta", 1),
          (" en la pantalla de acceso. Escribes tu nombre, tu iglesia, tu correo y una contraseña, y "
           "confirmas con el código que te llega. Se crea tu iglesia y tú quedas como su ", 0),
          ("Administrador", 2), (".", 0)]),
        (31, ["suscripción. Aquí el plan solo se consulta"],
         [("suscripción. Ahí mismo, el administrador puede ", 0), ("Suscribirse…", 1), (" o ", 0),
          ("Gestionar suscripción", 1), (".", 0)]),
        (-1, ["¿Tamio mueve dinero o se cobra algo"], [("¿Tamio mueve el dinero de la iglesia?", 2)]),
    ],
    "en": [
        (3, ["The app has no “Create account”"], [("There are two ways in the first time:", 0)]),
        (3, ["Tamio is licensed per church", "account gets an invitation", "Administrator of a new church."],
         [("If your church is new to Tamio,", 2), (" tap ", 0), ("Create an account", 1),
          (" on the sign-in screen. Enter your name, your church, your email and a password, and confirm "
           "with the code you receive. Your church is created and you become its ", 0),
          ("Administrator", 2), (".", 0)]),
        (31, ["subscription status. The plan is read-only"],
         [("subscription status. Right there, the administrator can ", 0), ("Subscribe…", 1), (" or ", 0),
          ("Manage subscription", 1), (".", 0)]),
        (-1, ["Does Tamio move money or charge"], [("Does Tamio move the church’s money?", 2)]),
    ],
}


# ---------------------------------------------------------------------------
# Lo de escribir sobre el PDF (igual que parche_importar_movimientos.py).
# ---------------------------------------------------------------------------

def lineas(pagina):
    for bl in pagina.get_text("dict")["blocks"]:
        for l in bl.get("lines", []):
            yield l


def texto(l):
    return "".join(s["text"] for s in l["spans"])


def borrar(pagina, rect):
    pagina.add_redact_annot(rect, fill=False)
    pagina.apply_redactions(images=pymupdf.PDF_REDACT_IMAGE_NONE,
                            graphics=pymupdf.PDF_REDACT_LINE_ART_NONE)


def escribir(pagina, trozos, x, y, normal, negrita, tam, colores):
    if not pagina.is_wrapped:
        pagina.wrap_contents()
    for t, estilo in trozos:
        f = negrita if estilo else normal
        tw = pymupdf.TextWriter(pagina.rect)
        tw.append((x, y), t, font=f, fontsize=tam)
        tw.write_text(pagina, color=colores[estilo])
        x += f.text_length(t, fontsize=tam)


def partir(trozos, ancho, normal, negrita, tam):
    palabras = []
    for t, estilo in trozos:
        for i, p in enumerate(t.split(" ")):
            if i > 0:
                palabras.append((" ", estilo))
            if p:
                palabras.append((p, estilo))
    renglones, actual, usado = [], [], 0.0
    for p, estilo in palabras:
        f = negrita if estilo else normal
        w = f.text_length(p, fontsize=tam)
        if p != " " and usado + w > ancho and actual:
            while actual and actual[-1][0] == " ":
                actual.pop()
            renglones.append(actual)
            actual, usado = [], 0.0
        if p == " " and not actual:
            continue
        actual.append((p, estilo))
        usado += w
    if actual:
        renglones.append(actual)
    return renglones


def pie_de_pagina(pagina, rotulo, numero):
    """El pie que imprimía Chrome en el original: Helvetica 8, gris, línea base 768."""
    tam = 7.995
    pagina.insert_text((54, 768), rotulo, fontname="helv", fontsize=tam, color=PIE)
    w = pymupdf.get_text_length(str(numero), fontname="helv", fontsize=tam)
    pagina.insert_text((558 - w, 768), str(numero), fontname="helv", fontsize=tam, color=PIE)


def corregir(doc, idioma, normal, negrita):
    for num, empiezan, nuevo in CORRECCIONES[idioma]:
        p = doc[num - 1 if num > 0 else num]
        viejas = []
        for e in empiezan:
            hay = [l for l in lineas(p) if texto(l).startswith(e)]
            assert len(hay) == 1, f"página {num}: «{e}» sale {len(hay)} veces"
            viejas.append(hay[0])
        s0 = viejas[0]["spans"][0]
        x, tam = s0["origin"][0], s0["size"]
        bases = [l["spans"][0]["origin"][1] for l in viejas]
        renglones = partir(nuevo, 558 - x, normal, negrita, tam)
        assert len(renglones) <= len(viejas), f"página {num}: {len(renglones)} renglones donde había {len(viejas)}"
        # Solo el cuerpo de la letra: la caja entera roza el renglón de al lado.
        for l, y in zip(viejas, bases):
            borrar(p, pymupdf.Rect(l["bbox"][0] - 0.5, y - tam * 0.6, l["bbox"][2] + 0.5, y + tam * 0.15))
        for r, y in zip(renglones, bases):
            escribir(p, r, x, y, normal, negrita, tam, {0: TINTA, 1: TEAL, 2: TINTA})


def sacar(publicado, capturas, idioma):
    """Las capturas de los capítulos ya publicados, tal cual van en el PDF."""
    doc = pymupdf.open(publicado)
    capturas = pathlib.Path(capturas)
    for i, pagina in enumerate(TEXTOS[idioma]["paginas"](lambda nombre: f"@{nombre}@")):
        nombres = re.findall(r'src="@(.+?)@"', pagina)
        if 34 + i >= doc.page_count - 1:
            break
        fotos = sorted(doc[34 + i].get_image_info(xrefs=True), key=lambda f: f["bbox"][0])
        assert len(fotos) == len(nombres), (35 + i, nombres, len(fotos))
        for nombre, foto in zip(nombres, fotos):
            im = doc.extract_image(foto["xref"])
            assert im["ext"] in ("jpeg", "jpg"), im["ext"]
            (capturas / f"{nombre}.jpg").write_bytes(im["image"])
            print(nombre)


def imprimir(html_txt, salida):
    with tempfile.TemporaryDirectory() as d:
        f = pathlib.Path(d) / "capitulos.html"
        f.write_text(html_txt)
        subprocess.run([CHROME, "--headless", "--disable-gpu", "--no-pdf-header-footer",
                        "--allow-file-access-from-files", f"--print-to-pdf={salida}", f.as_uri()],
                       check=True, capture_output=True)


def main():
    if sys.argv[1] == "--sacar":
        return sacar(*sys.argv[2:5])
    fuentes, capturas, entrada, salida, idioma = sys.argv[1:6]
    t = TEXTOS[idioma]
    normal = pymupdf.Font(fontfile=f"{fuentes}/HN.ttf")
    negrita = pymupdf.Font(fontfile=f"{fuentes}/HN-Bold.ttf")
    capturas = pathlib.Path(capturas).resolve()

    def c(nombre):
        f = capturas / f"{nombre}.jpg"
        assert f.exists(), f"falta la captura {f}"
        return f.as_uri()

    paginas = t["paginas"](c)
    cuerpo = "".join(f'<div class="pagina">{p}</div>' for p in paginas)
    doc_html = f'<!doctype html><html><head><meta charset="utf-8"><style>{CSS}</style></head><body>{cuerpo}</body></html>'
    nuevo_pdf = pathlib.Path(salida).with_suffix(".capitulos.pdf")
    imprimir(doc_html, str(nuevo_pdf))
    nuevos = pymupdf.open(str(nuevo_pdf))
    assert nuevos.page_count == len(paginas), f"{nuevos.page_count} páginas impresas, esperaba {len(paginas)}: algo no cupo"

    doc = pymupdf.open(entrada)
    num_faq = str(18 + len(t["indice"]))
    faq = doc.page_count - 1          # índice 0 de la última página (Preguntas frecuentes)
    primera_nueva = faq + 1           # número de página de la primera nueva (1-based)
    # Las páginas de inicio de cada capítulo nuevo (1-based), para el índice.
    inicios, n = [], primera_nueva
    for i, p in enumerate(paginas):
        if 'class="cap"' in p:
            inicios.append(n + i)
    pag_faq = primera_nueva + len(paginas)

    # 1. Los capítulos nuevos, antes de la última, con su pie.
    doc.insert_pdf(nuevos, start_at=faq)
    for i in range(len(paginas)):
        pie_de_pagina(doc[faq + i], t["pie"], primera_nueva + i)

    # 2. La última: «CAPÍTULO 18» → 22 y su número de página.
    p = doc[doc.page_count - 1]
    chars = []
    for bl in p.get_text("rawdict")["blocks"]:
        for l in bl.get("lines", []):
            for s in l["spans"]:
                cs = s["chars"]
                txt = "".join(ch["c"] for ch in cs)
                if txt.startswith(t["capitulo"]):
                    chars = [(ch, s) for ch in cs]
    assert chars, "no encontré el rótulo del capítulo en la última página"
    dig = [(ch, s) for ch, s in chars if ch["c"].isdigit()]
    assert "".join(ch["c"] for ch, _ in dig) == "18", "".join(ch["c"] for ch, _ in dig)
    s0 = dig[0][1]
    paso = dig[1][0]["origin"][0] - dig[0][0]["origin"][0]
    x0, y0 = dig[0][0]["origin"]
    borrar(p, pymupdf.Rect(dig[0][0]["bbox"]) | pymupdf.Rect(dig[1][0]["bbox"]))
    for k, d in enumerate(num_faq):
        escribir(p, [(d, 1)], x0 + k * paso, y0, normal, negrita, s0["size"], {1: TEAL_VIVO})
    pie = next(l for l in lineas(p) if texto(l).strip() == str(doc.page_count - len(paginas)))
    borrar(p, pymupdf.Rect(pie["bbox"]))
    w = pymupdf.get_text_length(str(pag_faq), fontname="helv", fontsize=7.995)
    p.insert_text((558 - w, 768), str(pag_faq), fontname="helv", fontsize=7.995, color=PIE)

    # 3. El índice, rehecho entero: 22 filas no caben al paso de 18 (32,25 pt;
    # las últimas caían sobre el pie), así que todas van a 29 con la misma letra,
    # los mismos colores y las mismas rayas.
    p = doc[1]
    todas = list(lineas(p))
    nums = [l for l in todas if l["spans"][0]["origin"][0] < 70 and texto(l).strip().isdigit()]
    bases = [l["spans"][0]["origin"][1] for l in nums]
    filas_viejas = []
    for l, base in zip(nums, bases):
        partes = sorted((m for m in todas if abs(m["spans"][0]["origin"][1] - base) < 3),
                        key=lambda m: m["spans"][0]["origin"][0])
        assert len(partes) == 4, [texto(m) for m in partes]
        filas_viejas.append(partes)
    # La descripción del 4 la pone el parche de importar en otra línea del PDF:
    # se busca por su altura, no por el orden.
    estilos = dict(zip(("num", "tit", "desc", "pag"), (m["spans"][0] for m in filas_viejas[0])))
    rayas = [dr for dr in p.get_drawings() if dr["rect"].height < 2 and dr["rect"].width > 400]
    raya = min((dr for dr in rayas if dr["rect"].y0 > bases[0]), key=lambda dr: dr["rect"].y0)
    bajo_raya = raya["rect"].y0 - bases[0]
    p.add_redact_annot(pymupdf.Rect(40, bases[0] - 16, 572, bases[-1] + 16), fill=False)
    p.apply_redactions(images=pymupdf.PDF_REDACT_IMAGE_NONE,
                       graphics=pymupdf.PDF_REDACT_LINE_ART_REMOVE_IF_COVERED)
    filas = [[texto(m) for m in f] for f in filas_viejas]
    faq_desc = filas[-1][2]
    filas = filas[:-1] + [[str(18 + k), tit, desc, str(inicios[k])] for k, (tit, desc) in enumerate(t["indice"])]
    filas.append([num_faq, t["faq"], faq_desc, str(pag_faq)])
    paso_fila = 29
    color = lambda s: tuple(((s["color"] >> sh) & 255) / 255 for sh in (16, 8, 0))
    fuente = lambda s: negrita if "Bold" in s["font"] else normal
    relleno = raya["fill"] or raya["color"]
    for k, (num, tit, desc, pag) in enumerate(filas):
        y = bases[0] + k * paso_fila
        for clave, txt, alinear in (("num", num, "izq"), ("tit", tit, "izq"), ("desc", desc, "der"), ("pag", pag, "der")):
            st = estilos[clave]
            f = fuente(st)
            x = st["origin"][0] if alinear == "izq" else st["bbox"][2] - f.text_length(txt, fontsize=st["size"])
            escribir(p, [(txt, 0)], x, y, f, f, st["size"], {0: color(st)})
        r = pymupdf.Rect(raya["rect"]) + (0, y - bases[0], 0, y - bases[0])
        p.draw_rect(r, color=None, fill=relleno, width=0)
    assert bases[0] + (len(filas) - 1) * paso_fila + bajo_raya < 745, "el índice no cabe"

    # 4. Página 12: «Lo que la iglesia dona», al pie.
    p = doc[11]
    todas = list(lineas(p))
    ancla = t["dona_ancla"]
    if ancla:
        ult = next(l for l in todas if texto(l) == ancla)
    else:
        ult = max((l for l in todas if l["bbox"][3] < 740 and l["bbox"][0] < 100), key=lambda l: l["bbox"][3])
    tit_ref = next(l for l in todas if l["spans"][0]["size"] > 12.5)
    y = ult["spans"][0]["origin"][1] + 31
    escribir(p, [(t["dona_titulo"], 1)], 54, y, normal, negrita, tit_ref["spans"][0]["size"], {1: TEAL})
    y += 21
    renglones = partir(t["dona"], 558 - 54, normal, negrita, 10.5)
    for r in renglones:
        escribir(p, r, 54, y, normal, negrita, 10.5, {0: TINTA, 1: TEAL})
        y += 16.5
    assert y - 16.5 < 750, f"el donativo no cabe en la página 12: termina en {y - 16.5}"

    # 5. Lo que ya no era verdad.
    corregir(doc, idioma, normal, negrita)

    doc.subset_fonts()
    doc.save(salida, garbage=4, deflate=True)
    os.remove(nuevo_pdf)
    print(f"{salida}: {doc.page_count} páginas; capítulos nuevos en {inicios}, preguntas en {pag_faq}; "
          f"donativo de {len(renglones)} renglones hasta y={y - 16.5:.0f}")


if __name__ == "__main__":
    main()
