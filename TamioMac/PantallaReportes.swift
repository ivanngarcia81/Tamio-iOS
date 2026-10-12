import SwiftUI
import AppKit
import Charts

/// **Reportes, según el handoff.**
///
/// A la izquierda los dos reportes de tesorería —estado financiero y anual—,
/// y a la derecha el resumen en pantalla: cuatro cifras con su barra de color,
/// el aviso de lo que espera aprobación, las tarjetas del periodo y la tabla
/// por meses. Un conmutador cambia el resumen por la vista de la hoja impresa.
///
/// **El conmutador es la pieza que da sentido a la pantalla.** Un reporte
/// existe para salir en PDF, pero decidir sobre él mirando una hoja es
/// incómodo: el resumen sirve para leer, la hoja para comprobar cómo va a
/// imprimirse. Tenerlos separados y a un clic es mejor que un compromiso.
struct PantallaReportes: View {
    let vm: ReportesViewModel
    @Binding var verHoja: Bool
    /// La vista de AppKit bajo el botón "Compartir". `NSSharingServicePicker`
    /// necesita una `NSView` de la que colgar su menú, y SwiftUI no da la del
    /// botón: se la damos nosotros con un ancla invisible en su fondo.
    @State private var anclaCompartir = AnclaCompartir()
    @State private var conciliaciones: [BancoRepository.Conciliacion] = []
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?

    /// **La lista de tipos se pliega cuando no cabe al lado** (handoff 8).
    ///
    /// Por debajo de lo que piden la lista y el contenido juntos (248 + 1 +
    /// 560 = 809, unos 1030 de ventana con la barra de la app), la lista se
    /// esconde y la abre un botón de la barra, flotando encima, como los
    /// buzones de Mail. El diseño dibuja solo dos estados, pantalla completa y
    /// 900; el corte es donde deja de caber, que es un dato y no una decisión
    /// (`LO-QUE-EL-HANDOFF-NO-TRAE.md` §6).
    @State private var tiposAbiertos = false
    private static let anchoLista: CGFloat = 248
    private static let minimoContenido: CGFloat = 560

    var body: some View {
        // **`ViewThatFits` y no medir el ancho**, y es por una caída.
        //
        // La primera versión medía con `onGeometryChange` y guardaba el ancho
        // en un `@State`. Al cambiar de sección el inspector se pliega animado,
        // el ancho cruzaba el corte a media animación y el estado cambiaba la
        // vista DENTRO del layout de AppKit: la app se caía en
        // `_postWindowNeedsUpdateConstraints` a la novena ida y vuelta entre
        // Inicio y Reportes (24-sep). La versión anterior aguantó 25. Con
        // `ViewThatFits` la elección es parte del layout y no cambia nada a
        // mitad de él.
        //
        // Y de paso da el mínimo de ventana bueno: con propuesta cero no cabe
        // ninguno y se queda con el último, el plegado.
        //
        // **`HStack` y no `HSplitView`**, por una medida: el `HSplitView` de
        // macOS no comprime por debajo del tamaño IDEAL de sus paneles, y esta
        // pantalla imponía más de 2000 puntos de ventana. Lo que se pierde es
        // arrastrar el divisor.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) {
                listaDeTipos
                    .frame(width: Self.anchoLista)
                Divider()
                // **560 y no 260** (23-sep). Con 260 el contenido no cabía:
                // truncaba los selectores («Septem…», «All cate…») y los
                // rótulos de las tarjetas. Caber rompiendo es peor que no
                // caber (`a3bb7b3`). El `idealWidth` es lo que mira
                // `ViewThatFits` para decidir si la lista cabe al lado.
                contenido(plegada: false)
                    .frame(minWidth: Self.minimoContenido, idealWidth: Self.minimoContenido,
                           maxWidth: .infinity, maxHeight: .infinity)
            }
            contenido(plegada: true)
                .frame(minWidth: Self.minimoContenido, idealWidth: Self.minimoContenido,
                       maxWidth: .infinity, maxHeight: .infinity)
                .onDisappear { tiposAbiertos = false }
        }
        // Elegir un reporte cierra la lista flotante, como elegir un buzón.
        .onChange(of: vm.seleccionId) { _, _ in tiposAbiertos = false }
        .task { await vm.cargar() }
    }

    /// La lista de tipos, flotando sobre el contenido cuando no cabe al lado.
    /// Va DEBAJO de la barra de selectores, para que el botón que la abre siga
    /// a la vista y la cierre, como en Mail. Un clic fuera o Escape también.
    private var tiposFlotando: some View {
        ZStack(alignment: .topLeading) {
            Color.black.opacity(0.001)
                .contentShape(Rectangle())
                .onTapGesture { tiposAbiertos = false }
            listaDeTipos
                .frame(width: Self.anchoLista)
                .frame(maxHeight: .infinity)
                // El fondo, hecho de vista y no de un color suelto: un color subía
                // por detrás de la barra de herramientas y tapaba sus botones.
                .background {
                    Rectangle()
                        .fill(Color(nsColor: .windowBackgroundColor))
                        .shadow(color: .black.opacity(0.22), radius: 18, x: 6)
                }
                // **El borde, una línea vertical y no `Divider()`.** Fuera de un
                // `HStack` un `Divider` es horizontal y se centraba a media altura:
                // una raya gris de lado a lado de la capa (24-sep).
                .overlay(alignment: .trailing) {
                    Rectangle().fill(Color(nsColor: .separatorColor)).frame(width: 1)
                }
                .onKeyPress(.escape) { tiposAbiertos = false; return .handled }
        }
    }

    // MARK: - Los reportes

    private var listaDeTipos: some View {
        // Cambiar de reporte NO recarga: `cargar()` trae el estado mensual y
        // el anual a la vez, así que esto solo elige cuál se enseña.
        List(selection: Binding(
            get: { vm.seleccionId },
            set: { vm.seleccionId = $0 ?? vm.seleccionId }
        )) {
            Section(L.t("TESORERÍA", "TREASURY")) {
                ForEach(vm.tipos) { t in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(t.titulo).font(.system(size: 12.5, weight: .semibold))
                        Text(t.subtitulo)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    .padding(.vertical, 2)
                    .tag(t.id)
                }
            }
        }
    }

    // MARK: - Resumen u hoja

    private func contenido(plegada: Bool) -> some View {
        VStack(spacing: 0) {
            barra(plegada: plegada)
            cuerpo
                .overlay(alignment: .topLeading) {
                    if plegada && tiposAbiertos { tiposFlotando }
                }
        }
    }

    @ViewBuilder
    private var cuerpo: some View {
        if vm.cargando {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if vm.sinDatos {
            ContentUnavailableView {
                Label(L.t("Sin datos en el periodo", "No data for this period"),
                      systemImage: "chart.bar")
            } description: {
                Text(L.t("Cuando se capturen movimientos aparecerán aquí.",
                         "Once transactions are captured they'll show up here."))
            }
            .frame(maxHeight: .infinity)
        } else if verHoja {
            // Una hoja por página, con aire entre ellas: así se ve dónde corta
            // el papel. La sombra, aquí y no en la hoja (que es la que se
            // imprime); `compositingGroup` para que sombree el papel entero y
            // no cada texto por separado.
            ScrollView {
                let h = hoja
                VStack(spacing: 20) {
                    ForEach(0..<h.numeroDePaginas, id: \.self) { i in
                        h.pagina(i).compositingGroup()
                            .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
                    }
                }
                .padding(28)
            }
                .background(Color.suelo)
        } else {
            ScrollView { resumen.padding(22) }
                .background(Color.suelo)
        }
    }

    private func barra(plegada: Bool) -> some View {
        HStack(spacing: 10) {
            if plegada {
                Button { tiposAbiertos.toggle() } label: {
                    Image(systemName: "sidebar.left")
                }
                .buttonStyle(.bordered)
                .font(.system(size: 12))
                .help(L.t("Tipos de reporte", "Report types"))
                .accessibilityLabel(L.t("Tipos de reporte", "Report types"))
            }
            // **Selectores de verdad, no rótulos.** El handoff los dibuja como
            // texto porque una maqueta no navega; aquí los periodos y los años
            // salen de los datos (`repo.periodos()`, `repo.anios()`), así que
            // elegir uno recarga el reporte.
            if vm.esAnual {
                Picker("", selection: Binding(
                    get: { vm.anioSel },
                    set: { a in Task { await vm.seleccionarAnio(a) } }
                )) {
                    ForEach(vm.anios, id: \.self) { Text($0).tag($0) }
                }
                .labelsHidden()
                // **Acotado, no `fixedSize`.**
                //
                // Con `fixedSize` el selector pide el ancho de su opción más
                // larga, y estas opciones son DATOS: los nombres de categoría
                // que escribe la iglesia. Una categoría larga empujaba el ancho
                // mínimo de la ventana hasta **2081 puntos** —más que la
                // pantalla— y entonces la ventana ya no se podía achicar ni
                // cambiar de tamaño. Medido con `set size` en las quince
                // secciones: Reportes era la única que no cabía.
                .frame(maxWidth: 220)
            } else {
                Picker("", selection: Binding(
                    get: { vm.periodoSel },
                    set: { c in Task { await vm.seleccionarPeriodo(c) } }
                )) {
                    ForEach(vm.periodos) { Text($0.etiqueta).tag($0.clave) }
                }
                .labelsHidden()
                // **Acotado, no `fixedSize`.**
                //
                // Con `fixedSize` el selector pide el ancho de su opción más
                // larga, y estas opciones son DATOS: los nombres de categoría
                // que escribe la iglesia. Una categoría larga empujaba el ancho
                // mínimo de la ventana hasta **2081 puntos** —más que la
                // pantalla— y entonces la ventana ya no se podía achicar ni
                // cambiar de tamaño. Medido con `set size` en las quince
                // secciones: Reportes era la única que no cabía.
                .frame(maxWidth: 220)

                Picker("", selection: Binding(
                    get: { vm.categoriaSel ?? "" },
                    set: { c in Task { await vm.seleccionarCategoria(c.isEmpty ? nil : c) } }
                )) {
                    Text(L.t("Todas las categorías", "All categories")).tag("")
                    ForEach(vm.categorias, id: \.self) { Text($0).tag($0) }
                }
                .labelsHidden()
                // **Acotado, no `fixedSize`.**
                //
                // Con `fixedSize` el selector pide el ancho de su opción más
                // larga, y estas opciones son DATOS: los nombres de categoría
                // que escribe la iglesia. Una categoría larga empujaba el ancho
                // mínimo de la ventana hasta **2081 puntos** —más que la
                // pantalla— y entonces la ventana ya no se podía achicar ni
                // cambiar de tamaño. Medido con `set size` en las quince
                // secciones: Reportes era la única que no cabía.
                .frame(maxWidth: 220)
            }
            Spacer(minLength: 0)
            Button(verHoja ? L.t("Resumen en pantalla", "On-screen summary")
                           : L.t("Vista previa PDF", "PDF preview")) {
                verHoja.toggle()
            }
            .buttonStyle(.bordered)
            .font(.system(size: 12))
            Button {
                compartirPDF()
            } label: {
                Label(L.t("Compartir", "Share"), systemImage: "square.and.arrow.up")
            }
            // **Solo el icono**, como la acción de PDF del iPhone. Con la
            // palabra, la cabecera pasó de 729 a 761 pt de mínimo y por debajo
            // de ~900 el contenido se montaba sobre la lista y truncaba los
            // selectores («Septe…», «PDF prev…»). El nombre sigue en `help` y
            // en VoiceOver.
            .labelStyle(.iconOnly)
            .help(L.t("Compartir PDF", "Share PDF"))
            .buttonStyle(.bordered)
            .font(.system(size: 12))
            // Sin datos no hay hoja que imprimir: un PDF con el membrete y
            // nada debajo parecería un reporte de un mes en ceros.
            .disabled(vm.cargando || vm.sinDatos || (vm.esAnual ? vm.anual == nil : vm.estado == nil))
            .background(VistaAncla(ancla: anclaCompartir))
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) { Divider() }
    }

    // MARK: - Compartir

    /// **El PDF que se comparte es la misma hoja de "Vista previa PDF".**
    ///
    /// No hay un segundo generador: `hoja` es la vista que se enseña al
    /// pulsar la vista previa, y `PDFExport.render` —el mismo que usa el
    /// iPhone— la pasa a páginas carta. Así lo que se ve antes de compartir es
    /// exactamente lo que sale, que es la promesa de la vista previa.
    ///
    /// Se genera al pulsar y no antes: el periodo o el año pueden cambiar
    /// entre que se abre la pantalla y se comparte, y un PDF hecho de
    /// antemano se quedaría con las cifras viejas.
    private func compartirPDF() {
        // La clave del periodo y no el mes escrito, como en el iPhone: el
        // nombre del archivo ordena bien y no cambia con el idioma.
        let nombre = vm.esAnual
            ? "Reporte-anual-\(vm.anioSel)"
            : "Estado-financiero-\(vm.estado?.periodo.clave ?? vm.periodoSel)"
        guard let url = PDFExport.render(hoja, nombre: nombre),
              let vista = anclaCompartir.vista else { return }
        NSSharingServicePicker(items: [url])
            .show(relativeTo: vista.bounds, of: vista, preferredEdge: .minY)
    }

    // MARK: - El resumen

    @ViewBuilder
    private var resumen: some View {
        VStack(alignment: .leading, spacing: 12) {
            cifras
            if pendientes > 0 { avisoPendientes }
            if vm.esAnual { cuerpoAnual } else { cuerpoMensual }
            // D: el saldo del banco junto al de los libros, en el Estado
            // financiero del mes. Solo con un banco conectado.
            if !vm.esAnual, Permisos.vigentes(sesion).veBanco {
                ForEach(conciliaciones) { TarjetaBancoYLibrosMac(c: $0) }
            }
        }
        .task { conciliaciones = BancoRepository.conciliaciones() }
        .onReceive(NotificationCenter.default.publisher(for: BancoRepository.cambio)) { _ in
            conciliaciones = BancoRepository.conciliaciones()
        }
    }

    private var pendientes: Int {
        vm.esAnual ? (vm.anual?.pendientes ?? 0) : (vm.estado?.pendientes ?? 0)
    }

    /// **El aviso va ENCIMA de las tarjetas, no al pie.**
    ///
    /// Lo que dice es que las cifras de arriba están incompletas. Puesto
    /// debajo, alguien ya leyó los números y se formó una idea antes de
    /// enterarse de que faltaba algo.
    private var avisoPendientes: some View {
        HStack(spacing: 9) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(Paleta.aviso)
            Text(pendientes == 1
                 ? L.t("1 movimiento espera visto bueno y no está en estas cifras.",
                       "1 transaction is awaiting approval and isn't in these figures.")
                 : L.t("\(pendientes) movimientos esperan visto bueno y no están en estas cifras.",
                       "\(pendientes) transactions are awaiting approval and aren't in these figures."))
                .font(.system(size: 12.5))
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(Paleta.aviso.opacity(0.12),
                    in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }

    @ViewBuilder
    private var cifras: some View {
        VStack(alignment: .leading, spacing: 9) {
            bandaDePantalla
            filaDeCifras
        }
    }

    @ViewBuilder
    private var filaDeCifras: some View {
        // **Las cuatro a la misma altura.** «including previous balance» hace
        // más alta la última; centradas, las otras tres quedaban desalineadas.
        // El `fixedSize` da a la fila la altura de la más alta y el `maxHeight`
        // de cada tarjeta la llena.
        HStack(alignment: .top, spacing: 12) {
            if vm.esAnual, let a = vm.anual {
                cifra(L.t("Ingresos del año", "Income for the year"),
                      Money.fmt(a.totalIngresos), Paleta.brand, nil, nil)
                cifra(L.t("Gastos del año", "Expenses for the year"),
                      Money.fmt(a.totalGastos), Paleta.negativo, nil, nil)
                cifra(L.t("Balance del año", "Year balance"),
                      Money.fmt(a.balance), Paleta.brand,
                      L.t("ingresos menos gastos", "income less expenses"), nil)
                // La cuarta cifra del handoff. Va aparte y con su nota porque
                // un depósito no es un ingreso: es efectivo que pasa de la caja
                // al banco, y sumarlo de cabeza al balance lo inflaría.
                cifra(L.t("Depositado", "Deposited"),
                      Money.fmt(a.depositosTotal), Paleta.placaMorado,
                      L.t("no suma al balance", "not part of the balance"), nil)
            } else if let e = vm.estado {
                cifra(L.t("Ingresos del mes", "Income this month"),
                      Money.fmt(e.ingresosMes), Paleta.brand,
                      nota(e.deltaIngresos, e), tintaDelta(e.deltaIngresos, alRevés: false))
                cifra(L.t("Gastos del mes", "Expenses this month"),
                      Money.fmt(e.gastosMes), Paleta.negativo,
                      nota(e.deltaGastos, e), tintaDelta(e.deltaGastos, alRevés: true))
                cifra(L.t("Balance neto", "Net balance"),
                      Money.fmt(e.balanceNeto), Paleta.brand,
                      nota(e.deltaBalance, e), tintaDelta(e.deltaBalance, alRevés: false))
                cifra(L.t("Saldo al cierre", "Ending balance"),
                      Money.fmt(e.saldoFinal), Paleta.placaMorado,
                      L.t("incluye el saldo anterior", "including previous balance"), nil)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// "▲ 12,8 % vs agosto". Sin mes anterior no hay nota: el handoff la
    /// escribe siempre porque su maqueta siempre tiene con qué comparar.
    private func nota(_ delta: Double?, _ e: EstadoFinanciero) -> String? {
        guard let delta, let mes = e.mesAnteriorNombre else { return nil }
        let flecha = delta >= 0 ? "▲" : "▼"
        let pct = String(format: "%.1f", abs(delta * 100))
        return "\(flecha) \(pct)% \(L.t("vs", "vs")) \(mes)"
    }

    private func tintaDelta(_ delta: Double?, alRevés: Bool) -> Color? {
        guard let delta else { return nil }
        let bueno = alRevés ? delta < 0 : delta > 0
        return bueno ? Paleta.brand : Paleta.negativo
    }

    /// **Lo de pantalla no es lo del papel, y hay que decirlo.**
    ///
    /// El handoff pone esta banda sobre las cuatro cifras. Sin ella, quien mira
    /// el resumen da por hecho que el PDF que va a firmar dice lo mismo, y el
    /// PDF lleva otra cosa: el estado de cuenta, no las comparativas contra el
    /// mes pasado.
    private var bandaDePantalla: some View {
        HStack(spacing: 8) {
            Text(L.t("RESUMEN EN PANTALLA", "ON-SCREEN SUMMARY"))
                .font(.system(size: 11, weight: .bold))
                .kerning(0.5)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
            Text(L.t("No se incluye en el PDF", "Not included in the PDF"))
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
        }
    }

    private func cifra(_ k: String, _ v: String, _ barra: Color,
                       _ nota: String?, _ notaTinta: Color?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // La barra de color de la maqueta, que es lo que deja distinguir
            // las cuatro tarjetas de un vistazo sin leer el rótulo.
            Capsule().fill(barra).frame(width: 34, height: 3)
            // **Hasta dos líneas, no una** (23-sep): al ancho mínimo, «Income
            // this month» salía «Income this…». Un rótulo partido en dos
            // renglones se lee; uno truncado obliga a adivinar.
            Text(k).font(.system(size: 12)).foregroundStyle(.secondary)
                .padding(.top, 10).lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Text(v)
                .font(.system(size: 21, weight: .bold)).monospacedDigit()
                .padding(.top, 4).lineLimit(1).minimumScaleFactor(0.6)
            if let nota {
                Text(nota)
                    .font(.system(size: 11.5))
                    .foregroundStyle(notaTinta ?? .secondary)
                    // Tres: «including previous balance» no cabe en dos al mínimo.
                    .padding(.top, 4).lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(14)
        .tarjetaMac(14)
    }

    // MARK: - Mensual

    @ViewBuilder
    private var cuerpoMensual: some View {
        if let e = vm.estado {
            if !e.saldoSerie.isEmpty { saldoDelPeriodo(e) }
            HStack(alignment: .top, spacing: 12) {
                panel(L.t("INGRESOS POR CATEGORÍA", "INCOME BY CATEGORY")) {
                    dona(e.composicion)
                }
                panel(L.t("GASTOS POR CATEGORÍA", "EXPENSES BY CATEGORY")) {
                    barras(e.gastosPorCategoria, total: e.gastoTotal, tinta: Paleta.negativo)
                }
            }
            if !e.depositos.isEmpty {
                panel(L.t("DEPÓSITOS DEL PERIODO", "PERIOD DEPOSITS")) {
                    VStack(spacing: 0) {
                        ForEach(e.depositos) { d in
                            HStack(spacing: 10) {
                                Text(d.fecha.isEmpty ? "—" : Fechas.diaLegible(d.fecha))
                                    .font(.system(size: 12)).foregroundStyle(.secondary)
                                Text(d.cuenta).font(.system(size: 12.5, weight: .medium))
                                Spacer(minLength: 8)
                                Text(Money.fmt(d.monto))
                                    .font(.system(size: 12.5, weight: .semibold)).monospacedDigit()
                            }
                            .padding(.vertical, 7)
                            .overlay(alignment: .bottom) { Divider() }
                        }
                        HStack {
                            Text(L.t("Total depositado", "Total deposited"))
                                .font(.system(size: 12, weight: .semibold))
                            Spacer(minLength: 0)
                            Text(Money.fmt(e.depositosTotal))
                                .font(.system(size: 12.5, weight: .bold)).monospacedDigit()
                        }
                        .padding(.top, 9)
                        // Sin esta línea, un total depositado mayor que lo
                        // ingresado en el mes parece un descuadre. No lo es:
                        // el depósito arrastra efectivo de meses anteriores.
                        Text(L.t("No suman al saldo: mueven efectivo de la caja al banco.",
                                 "Not added to the balance: they move cash from the box to the bank."))
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 8)
                    }
                    .padding(.top, 10)
                }
            }
            if !e.mensual.isEmpty { tablaDeMeses(e.mensual) }
        }
    }

    /// **El balance de los últimos meses, en barras.**
    ///
    /// Va en su propia fila y no al lado de las dos de categorías: tres
    /// tarjetas en una fila, en media pantalla, dejaban la dona tan estrecha
    /// que no se leía su centro. La barra del mes elegido va en el color de la
    /// marca y las anteriores apagadas, como en el iPhone, para que se vea de
    /// un vistazo cuál es "este" mes.
    private func saldoDelPeriodo(_ e: EstadoFinanciero) -> some View {
        panel(L.t("SALDO DEL PERIODO", "PERIOD BALANCE")) {
            VStack(alignment: .leading, spacing: 8) {
                Text(Money.fmt(e.balanceNeto))
                    .font(.system(size: 21, weight: .bold)).monospacedDigit()
                    .foregroundStyle(e.balanceNeto >= 0 ? Color.primary : Paleta.negativo)
                    .lineLimit(1).minimumScaleFactor(0.6)
                Chart(e.saldoSerie) { m in
                    BarMark(x: .value("Mes", m.mes),
                            y: .value("Saldo", Double(m.monto) / 100))
                        .foregroundStyle(m.mes == e.saldoSerie.last?.mes
                                         ? Paleta.brand : Paleta.brandMuted)
                        .cornerRadius(3)
                }
                .chartYAxis(.hidden)
                .frame(height: 70)
            }
            .padding(.top, 10)
        }
    }

    // MARK: - Anual

    @ViewBuilder
    private var cuerpoAnual: some View {
        if let a = vm.anual {
            HStack(alignment: .top, spacing: 12) {
                panel(L.t("INGRESOS POR CATEGORÍA", "INCOME BY CATEGORY")) {
                    dona(a.ingresosPorCategoria)
                }
                panel(L.t("GASTOS POR CATEGORÍA", "EXPENSES BY CATEGORY")) {
                    barras(a.gastosPorCategoria, total: a.totalGastos, tinta: Paleta.negativo)
                }
            }
            if !a.meses.isEmpty { tablaDeMeses(a.meses) }
        }
    }

    /// El resumen por meses: ingresos, gastos y balance. La columna de balance
    /// va en verde o en rojo según el signo — un mes en números rojos tiene que
    /// verse sin leer la cifra.
    private func tablaDeMeses(_ filas: [FilaMensual]) -> some View {
        panel(L.t("RESUMEN POR MESES", "SUMMARY BY MONTH")) {
            VStack(spacing: 0) {
                HStack {
                    Text(L.t("Mes", "Month")).frame(maxWidth: .infinity, alignment: .leading)
                    Text(L.t("Ingresos", "Income")).frame(width: 110, alignment: .trailing)
                    Text(L.t("Gastos", "Expenses")).frame(width: 110, alignment: .trailing)
                    Text(L.t("Balance", "Balance")).frame(width: 110, alignment: .trailing)
                }
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.vertical, 7)
                .overlay(alignment: .bottom) { Divider() }

                ForEach(filas) { f in
                    HStack {
                        Text(f.mes).frame(maxWidth: .infinity, alignment: .leading)
                        Text(Money.fmt(f.ingresos)).frame(width: 110, alignment: .trailing)
                        Text(Money.fmt(f.gastos)).frame(width: 110, alignment: .trailing)
                        Text(Money.fmt(f.balance))
                            .fontWeight(.semibold)
                            .foregroundStyle(f.balance >= 0 ? Paleta.brand : Paleta.negativo)
                            .frame(width: 110, alignment: .trailing)
                    }
                    .font(.system(size: 12))
                    .monospacedDigit()
                    .padding(.vertical, 6)
                    .overlay(alignment: .bottom) { Divider() }
                }
            }
            .padding(.top, 8)
        }
    }

    // MARK: - La hoja

    /// La hoja ya repartida en páginas carta. Se arma al pedirla: el periodo o
    /// el año pueden cambiar con la pantalla abierta.
    private var hoja: HojaInforme {
        var h = ArmadoInforme(titulo: vm.esAnual
                              ? L.t("Reporte anual de tesorería", "Annual treasury report")
                              : L.t("Estado financiero mensual", "Monthly treasury statement"),
                              periodo: vm.esAnual ? vm.anioSel : vm.periodoEtiqueta)
        if vm.esAnual, let a = vm.anual {
            h.cifras([
                (L.t("Ingresos", "Income"), Money.fmt(a.totalIngresos)),
                (L.t("Gastos", "Expenses"), Money.fmt(a.totalGastos)),
                (L.t("Balance", "Balance"), Money.fmt(a.balance)),
            ])
            if a.pendientes > 0 {
                h.aviso(a.pendientes == 1
                    ? L.t("No incluye 1 movimiento del año que espera visto bueno.",
                          "Excludes 1 transaction from this year awaiting approval.")
                    : L.t("No incluye \(a.pendientes) movimientos del año que esperan visto bueno.",
                          "Excludes \(a.pendientes) transactions from this year awaiting approval."))
            }
            h.bloque(L.t("Ingresos por categoría", "Income by category"),
                     a.ingresosPorCategoria.map {
                         RenglonInforme($0.nombre, Money.fmt($0.monto),
                                        total: Int(a.totalIngresos), parte: Int($0.monto))
                     })
            // Los gastos, que la pantalla enseña y el papel callaba (QA,
            // 3-oct): un reporte para la asamblea sin en qué se gastó.
            if !a.gastosPorCategoria.isEmpty {
                h.bloque(L.t("Gastos por categoría", "Expenses by category"),
                         a.gastosPorCategoria.map {
                             RenglonInforme($0.nombre, Money.fmt($0.monto),
                                            total: Int(a.totalGastos), parte: Int($0.monto),
                                            tinta: Paleta.negativo)
                         })
            }
            h.firmas()
        } else if let e = vm.estado {
            // **El saldo al cierre, cuarta cifra de arriba** y no un bloque al
            // final: la hoja se lee como la cuenta (anterior + ingresos −
            // gastos = cierre), igual que el resumen en pantalla. Abajo, el
            // bloque más las firmas no cabían y bajaban juntos: un mes de
            // pocas categorías salía en dos hojas, la segunda casi en blanco
            // (QA, 12-oct).
            h.cifras([
                (L.t("Saldo anterior", "Opening balance"), Money.fmt(e.saldoAnterior)),
                (L.t("Ingresos", "Income"), Money.fmt(e.ingresosMes)),
                (L.t("Gastos", "Expenses"), Money.fmt(e.gastosMes)),
                (L.t("Saldo al cierre", "Ending balance"), Money.fmt(e.saldoFinal)),
            ])
            if e.pendientes > 0 {
                h.aviso(e.pendientes == 1
                    ? L.t("No incluye 1 movimiento del periodo que espera visto bueno.",
                          "Excludes 1 transaction from this period awaiting approval.")
                    : L.t("No incluye \(e.pendientes) movimientos del periodo que esperan visto bueno.",
                          "Excludes \(e.pendientes) transactions from this period awaiting approval."))
            }
            h.bloque(L.t("Ingresos por categoría", "Income by category"),
                     e.composicion.map {
                         RenglonInforme($0.nombre, Money.fmt($0.monto),
                                        total: Int(e.ingresosMes), parte: Int($0.monto))
                     })
            if !e.gastosPorCategoria.isEmpty {
                h.bloque(L.t("Gastos por categoría", "Expenses by category"),
                         e.gastosPorCategoria.map {
                             RenglonInforme($0.nombre, Money.fmt($0.monto),
                                            total: Int(e.gastosMes), parte: Int($0.monto),
                                            tinta: Paleta.negativo)
                         })
            }
            // **Las firmas al pie**, las mismas del PDF del iPhone
            // (`FirmasPDF`): el texto de Acceso promete «firma del tesorero»
            // y el papel del Mac salía sin raya donde firmar (QA, 3-oct).
            h.firmas()
        }
        return h.hoja()
    }

    // MARK: - Piezas

    private func dona(_ cats: [CategoriaMonto]) -> some View {
        Group {
            if cats.isEmpty {
                Text(L.t("Sin ingresos en el periodo", "No income this period"))
                    .font(.system(size: 12)).foregroundStyle(.tertiary)
                    .padding(.vertical, 26)
            } else {
                let total = cats.reduce(0) { $0 + $1.monto }
                // Un color por categoría, sin repetir dentro de la dona.
                let colores = Paleta.coloresSinRepetir(cats.map(\.nombre))
                Chart(cats) { c in
                    SectorMark(angle: .value("Importe", Double(c.monto) / 100),
                               innerRadius: .ratio(0.62), angularInset: 1.5)
                        .foregroundStyle(colores[c.nombre] ?? Paleta.pizarra)
                        .cornerRadius(3)
                }
                .chartBackground { _ in
                    Text(Money.compact(total))
                        .font(.system(size: 14, weight: .bold)).monospacedDigit()
                }
                .frame(height: 150)
                .padding(.top, 12)
                // **La leyenda**, como en el Inicio: sin ella la dona dice que
                // hay un reparto y no de qué (QA, 3-oct).
                VStack(spacing: 7) {
                    ForEach(cats) { c in
                        HStack(spacing: 8) {
                            RoundedRectangle(cornerRadius: 2, style: .continuous)
                                .fill(colores[c.nombre] ?? Paleta.pizarra)
                                .frame(width: 9, height: 9)
                            Text(c.nombre).font(.system(size: 12)).lineLimit(1)
                            Spacer(minLength: 6)
                            Text(Money.fmt(c.monto)).font(.system(size: 12)).monospacedDigit()
                            Text(total > 0 ? "\(Int((Double(c.monto) / Double(total) * 100).rounded()))%" : "—")
                                .font(.system(size: 12)).monospacedDigit()
                                .foregroundStyle(.secondary)
                                .frame(width: 38, alignment: .trailing)
                        }
                    }
                }
                .padding(.top, 12)
            }
        }
    }

    private func barras(_ cats: [CategoriaMonto], total: Centavos, tinta: Color) -> some View {
        Group {
            if cats.isEmpty {
                Text(L.t("Sin gastos en el periodo", "No expenses this period"))
                    .font(.system(size: 12)).foregroundStyle(.tertiary)
                    .padding(.vertical, 26)
            } else {
                VStack(spacing: 9) {
                    ForEach(cats) { c in
                        VStack(spacing: 4) {
                            HStack {
                                Text(c.nombre).font(.system(size: 12)).lineLimit(1)
                                Spacer(minLength: 6)
                                Text(Money.fmt(c.monto))
                                    .font(.system(size: 12)).monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                            GeometryReader { g in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(.quaternary)
                                    Capsule().fill(tinta)
                                        .frame(width: g.size.width
                                               * CGFloat(c.monto) / CGFloat(max(1, total)))
                                }
                            }
                            .frame(height: 7)
                        }
                    }
                }
                .padding(.top, 12)
            }
        }
    }

    private func panel<C: View>(_ titulo: String, @ViewBuilder c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(titulo)
                .font(.system(size: 11, weight: .bold)).kerning(0.5)
                .foregroundStyle(.secondary)
            c()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .tarjetaMac(14)
    }
}
