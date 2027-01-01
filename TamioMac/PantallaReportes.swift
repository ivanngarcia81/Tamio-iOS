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
    @State private var fondos = FondosViewModel.compartido
    @Environment(EstadoVentana.self) private var estado

    private static let minimoContenido: CGFloat = 560

    /// C16a: el cierre es una hoja más, detrás del estado financiero. Solo sale
    /// si el mes elegido tiene cierre, y nunca para la secretaria.
    private var esCierre: Bool { vm.seleccionId == "cierre" }
    @State private var candado = CandadoDeMeses.compartido
    @State private var hojaCierre: HojaCierrePDF?
    private var tiposConCierre: [ReporteTipo] {
        guard Permisos.vigentes(sesion).ve(.tesoreria), esCierre || candado.estado(vm.periodoSel) != nil else { return vm.tipos }
        return Array(vm.tipos.prefix(1)) + [ReporteTipo(id: "cierre", titulo: L.t("Cierre de mes", "Month-end close"), subtitulo: "")] + vm.tipos.dropFirst()
    }
    /// Qué reportes son de un mes y llevan la línea «Cerrado…» o «Provisional…».
    private var deUnMes: Bool { !esPresupuesto && !vm.esAnual && !(esFondos && vm.fondosAnual) }

    private var esFondos: Bool { vm.seleccionId == "fondos" }
    /// «Presupuesto contra lo real» (P1 nota 8): solo el aprobado, también
    /// para la secretaría, como la hoja del año completo.
    private var esPresupuesto: Bool { vm.seleccionId == "presupuesto" }
    @State private var presupuesto = PresupuestoViewModel.compartido
    private var hojaPresupuesto: PresupuestoHojaPDF? {
        guard presupuesto.aprobado || presupuesto.reabierto else { return nil }
        return PresupuestoHojaPDF(anio: presupuesto.anio, periodo: presupuesto.nombre(.anio), resumen: presupuesto.resumen(.anio),
                                  estado: presupuesto.estadoLegible, nombreFondo: fondos.nombre)
    }
    /// «Saldos por fondo» del mes o del año elegido (F8).
    private var reporteFondos: ReporteFondos? {
        fondos.reporte(clave: vm.fondosAnual ? vm.anioSel : vm.periodoSel, anual: vm.fondosAnual)
    }

    var body: some View {
        // **Las pestañas arriba y no una lista al lado** (handoff 9, 8d):
        // «Estado financiero» e «Informe anual» en un selector, como las
        // pestañas de Banco y Membresía. La lista de tipos ocupaba 248 pt para
        // elegir entre dos.
        contenido
            .frame(minWidth: Self.minimoContenido, idealWidth: Self.minimoContenido,
                   maxWidth: .infinity, maxHeight: .infinity)
        .task {
            await vm.cargar()
            #if DEBUG
            // `-modoRevision.mes 2026-10`, como en Ingresos y Gastos.
            // La ventana también carga al abrir y, si acaba después, devuelve el mes de antes.
            if ModoRevision.sinLogin, let m = UserDefaults.standard.string(forKey: "modoRevision.mes") {
                try? await Task.sleep(for: .seconds(1))
                await vm.seleccionarPeriodo(m)
            }
            #endif
        }
        .task { await presupuesto.cargar(); await fondos.cargarActas() }
        .onChange(of: presupuesto.anio) { Task { await presupuesto.cargar() } }
    }

    // MARK: - Resumen u hoja

    private var contenido: some View {
        VStack(spacing: 0) {
            barra
            if deUnMes { LineaDelMesMac(periodo: vm.periodoSel).frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 24).padding(.bottom, 8).background(Color.suelo) }
            cuerpo
        }
    }

    @ViewBuilder
    private var cuerpo: some View {
        if esCierre {
            CierreEnReportesMac(periodo: vm.periodoSel, hoja: $hojaCierre)
        } else if esPresupuesto {
            if let h = hojaPresupuesto {
                ScrollView {
                    VStack(spacing: 20) {
                        ForEach(0..<h.numeroDePaginas, id: \.self) { i in
                            h.pagina(i).compositingGroup().shadow(color: .black.opacity(0.18), radius: 14, y: 6)
                        }
                    }
                    .padding(28)
                }
                .background(Color.suelo)
            } else {
                ContentUnavailableView {
                    Label(L.t("El presupuesto de \(String(presupuesto.anio)) todavía no se aprueba",
                              "The \(String(presupuesto.anio)) budget isn’t approved yet"),
                          systemImage: "gauge.with.dots.needle.33percent")
                } description: {
                    Text(L.t("Sale aquí cuando el administrador lo apruebe.", "It shows up here once the administrator approves it."))
                }
                .frame(maxHeight: .infinity)
            }
        } else if vm.cargando {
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
                VStack(spacing: 20) {
                    if esFondos, let r = reporteFondos {
                        let h = SaldosFondoHojaPDF(r: r, folioActa: fondos.folioActa)
                        ForEach(0..<h.numeroDePaginas, id: \.self) { i in
                            h.pagina(i).compositingGroup()
                                .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
                        }
                    } else {
                        let h = hoja
                        ForEach(0..<h.numeroDePaginas, id: \.self) { i in
                            h.pagina(i).compositingGroup()
                                .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
                        }
                    }
                }
                .padding(28)
            }
                .background(Color.suelo)
        } else if esFondos {
            ScrollView {
                if let r = reporteFondos {
                    resumenFondos(r).padding(.leading, 22).padding(.trailing, 20).padding(.top, 6).padding(.bottom, 20)
                }
            }
                .background(Color.suelo)
        } else {
            ScrollView {
                resumen.padding(.leading, 22).padding(.trailing, 20).padding(.top, 6).padding(.bottom, 20)
            }
                .background(Color.suelo)
        }
    }

    private var barra: some View {
        HStack(spacing: 10) {
            Picker("", selection: Binding(
                get: { vm.seleccionId },
                set: { vm.seleccionId = $0 }
            )) {
                // «Presupuesto», corto: con su nombre entero la fila obligaba a
                // la ventana a 1436 pt, y ya no cabía en 1360.
                ForEach(tiposConCierre) { t in
                    Text(t.id == "presupuesto" ? L.t("Presupuesto", "Budget") : t.titulo).tag(t.id)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            Spacer(minLength: 8)
            // **Selectores de verdad, no rótulos.** El handoff los dibuja como
            // texto porque una maqueta no navega; aquí los periodos y los años
            // salen de los datos (`repo.periodos()`, `repo.anios()`), así que
            // elegir uno recarga el reporte.
            if esPresupuesto {
                Picker("", selection: $presupuesto.anio) {
                    let hoy = Calendar.current.component(.year, from: Date())
                    ForEach([hoy - 2, hoy - 1, hoy, hoy + 1], id: \.self) { Text(String($0)).tag($0) }
                }
                .labelsHidden().fixedSize()
            } else if esFondos {
                // Mes o año, y cuál; sin el selector de categoría (F8, nota 1
                // del Mac).
                Picker("", selection: Binding(get: { vm.fondosAnual }, set: { vm.fondosAnual = $0 })) {
                    Text(L.t("Mes", "Month")).tag(false)
                    Text(L.t("Año", "Year")).tag(true)
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
                if vm.fondosAnual {
                    Picker("", selection: Binding(get: { vm.anioSel }, set: { a in Task { await vm.seleccionarAnio(a) } })) {
                        ForEach(vm.anios, id: \.self) { Text($0).tag($0) }
                    }
                    .labelsHidden().frame(maxWidth: Letra.pt(220))
                } else {
                    Picker("", selection: Binding(get: { vm.periodoSel }, set: { c in Task { await vm.seleccionarPeriodo(c) } })) {
                        ForEach(vm.periodos) { Text($0.etiqueta).tag($0.clave) }
                    }
                    .labelsHidden().frame(maxWidth: Letra.pt(220))
                }
            } else if vm.esAnual {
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
                .frame(maxWidth: Letra.pt(220))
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
                .frame(maxWidth: Letra.pt(220))

                if !esCierre {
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
                .frame(maxWidth: Letra.pt(220))
                }
            }
            // QuickBooks: no es un reporte sino una acción, y es de Tesorería
            // (decisión 2.c): la secretaria no lo ve.
            if Permisos.vigentes(sesion).ve(.tesoreria) {
                Button { estado.pidiendoExportarQB = true } label: {
                    Label(L.t("Exportar para QuickBooks…", "Export for QuickBooks…"), systemImage: "arrow.up.doc")
                }
                .labelStyle(.iconOnly)
                .help(L.t("Exportar para QuickBooks…", "Export for QuickBooks…"))
                .buttonStyle(.bordered)
                .font(.sistema(size: 12))
            }
            if esCierre {
                Button { hojaCierre.map { PapelCierreMac.imprimir($0, anclaCompartir) } } label: { Label(L.t("Imprimir…", "Print…"), systemImage: "printer") }
                    .labelStyle(.iconOnly).help(L.t("Imprimir…", "Print…")).buttonStyle(.bordered).font(.sistema(size: 12))
                    .disabled(hojaCierre == nil)
            } else if !esPresupuesto {
                Button(verHoja ? L.t("Resumen en pantalla", "On-screen summary")
                               : L.t("Vista previa PDF", "PDF preview")) {
                    verHoja.toggle()
                }
                .buttonStyle(.borderedProminent)
                .tint(Paleta.brand)
                .font(.sistema(size: 12))
            }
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
            .font(.sistema(size: 12))
            // Sin datos no hay hoja que imprimir: un PDF con el membrete y
            // nada debajo parecería un reporte de un mes en ceros.
            .disabled(esCierre ? hojaCierre == nil : esPresupuesto ? hojaPresupuesto == nil
                      : vm.cargando || vm.sinDatos
                      || (esFondos ? reporteFondos == nil : vm.esAnual ? vm.anual == nil : vm.estado == nil))
            .background(VistaAncla(ancla: anclaCompartir))
        }
        .padding(.leading, 22).padding(.trailing, 20)
        .padding(.top, 6).padding(.bottom, 8)
        .background(Color.suelo)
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
        if esCierre { hojaCierre.map { PapelCierreMac.compartir($0, anclaCompartir) }; return }
        // La clave del periodo y no el mes escrito, como en el iPhone: el
        // nombre del archivo ordena bien y no cambia con el idioma.
        let nombre = esFondos
            ? "Saldos-por-fondo-\(vm.fondosAnual ? vm.anioSel : vm.periodoSel)"
            : vm.esAnual
            ? "Reporte-anual-\(vm.anioSel)"
            : "Estado-financiero-\(vm.estado?.periodo.clave ?? vm.periodoSel)"
        let url: URL?
        if esPresupuesto, let h = hojaPresupuesto {
            url = PDFExport.render(h, nombre: L.t("Presupuesto-\(presupuesto.anio)", "Budget-\(presupuesto.anio)"))
        } else if esFondos, let r = reporteFondos {
            url = PDFExport.render(SaldosFondoHojaPDF(r: r, folioActa: fondos.folioActa), nombre: nombre)
        } else {
            url = PDFExport.render(hoja, nombre: nombre)
        }
        guard let url, let vista = anclaCompartir.vista else { return }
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
                .font(.sistema(size: 12.5))
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(Paleta.aviso.opacity(0.12),
                    in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }

    @ViewBuilder
    private var cifras: some View {
        filaDeCifras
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
                      Money.saldo(a.balance), a.balance >= 0 ? Color.primary : Paleta.negativo,
                      L.t("ingresos menos gastos", "income less expenses"), nil)
                // La cuarta cifra del handoff. Va aparte y con su nota porque
                // un depósito no es un ingreso: es efectivo que pasa de la caja
                // al banco, y sumarlo de cabeza al balance lo inflaría.
                cifra(L.t("Depositado", "Deposited"),
                      Money.fmt(a.depositosTotal), Color.primary,
                      L.t("no suma al balance", "not part of the balance"), nil)
            } else if let e = vm.estado {
                cifra(L.t("Ingresos del mes", "Income this month"),
                      Money.fmt(e.ingresosMes), Paleta.brand,
                      nota(e.deltaIngresos, e), tintaDelta(e.deltaIngresos, alRevés: false))
                cifra(L.t("Gastos del mes", "Expenses this month"),
                      Money.fmt(e.gastosMes), Paleta.negativo,
                      nota(e.deltaGastos, e), tintaDelta(e.deltaGastos, alRevés: true))
                cifra(L.t("Balance neto", "Net balance"),
                      Money.saldo(e.balanceNeto), e.balanceNeto >= 0 ? Color.primary : Paleta.negativo,
                      nota(e.deltaBalance, e), tintaDelta(e.deltaBalance, alRevés: false))
                cifra(L.t("Saldo al cierre", "Ending balance"),
                      Money.saldo(e.saldoFinal), e.saldoFinal >= 0 ? Color.primary : Paleta.negativo,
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

    private func cifra(_ k: String, _ v: String, _ barra: Color,
                       _ nota: String?, _ notaTinta: Color?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // Como las tarjetas de totales de las tablas (8d): sin la barra de
            // color, la cifra en su color. **Hasta dos líneas** el rótulo: al
            // ancho mínimo, «Income this month» salía «Income this…».
            Text(k).font(.sistema(size: 12, weight: .semibold)).foregroundStyle(.secondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Text(v)
                .font(.sistema(size: 24, weight: .bold)).kerning(-0.5).monospacedDigit()
                .foregroundStyle(barra)
                .padding(.top, 2).lineLimit(1).minimumScaleFactor(0.6)
            if let nota {
                Text(nota)
                    .font(.sistema(size: 11.5))
                    .foregroundStyle(notaTinta ?? .secondary)
                    // Tres: «including previous balance» no cabe en dos al mínimo.
                    .padding(.top, 4).lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.horizontal, 16).padding(.vertical, 12)
        .tarjetaMac(14)
    }

    // MARK: - Mensual

    @ViewBuilder
    private var cuerpoMensual: some View {
        if let e = vm.estado {
            // El balance de los meses y, con banco, el banco junto a los
            // libros, en la misma fila (8d).
            let bancos = Permisos.vigentes(sesion).veBanco ? conciliaciones : []
            if !e.saldoSerie.isEmpty || !bancos.isEmpty {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 12) {
                        if !e.saldoSerie.isEmpty {
                            saldoDelPeriodo(e).frame(minWidth: Letra.pt(360)).layoutPriority(1.5)
                        }
                        if !bancos.isEmpty {
                            VStack(spacing: 12) { ForEach(bancos) { TarjetaBancoYLibrosMac(c: $0) } }
                                .frame(minWidth: Letra.pt(320))
                        }
                    }
                    VStack(spacing: 12) {
                        if !e.saldoSerie.isEmpty { saldoDelPeriodo(e) }
                        ForEach(bancos) { TarjetaBancoYLibrosMac(c: $0) }
                    }
                }
            }
            HStack(alignment: .top, spacing: 12) {
                panel(L.t("INGRESOS POR CATEGORÍA", "INCOME BY CATEGORY"),
                      cifra: Money.fmt(e.ingresosMes), tinta: Paleta.brand) {
                    barraApilada(e.composicion)
                }
                panel(L.t("GASTOS POR CATEGORÍA", "EXPENSES BY CATEGORY"),
                      cifra: Money.fmt(e.gastoTotal), tinta: Paleta.negativo) {
                    barras(e.gastosPorCategoria, total: e.gastoTotal, tinta: Paleta.negativo)
                }
            }
            if !e.depositos.isEmpty {
                panel(L.t("DEPÓSITOS DEL PERIODO", "PERIOD DEPOSITS")) {
                    VStack(spacing: 0) {
                        ForEach(e.depositos) { d in
                            HStack(spacing: 10) {
                                Text(d.fecha.isEmpty ? "—" : Fechas.diaLegible(d.fecha))
                                    .font(.sistema(size: 12)).foregroundStyle(.secondary)
                                Text(d.cuenta).font(.sistema(size: 12.5, weight: .medium))
                                Spacer(minLength: 8)
                                Text(Money.fmt(d.monto))
                                    .font(.sistema(size: 12.5, weight: .semibold)).monospacedDigit()
                            }
                            .padding(.vertical, 7)
                            .overlay(alignment: .bottom) { Divider() }
                        }
                        HStack {
                            Text(L.t("Total depositado", "Total deposited"))
                                .font(.sistema(size: 12, weight: .semibold))
                            Spacer(minLength: 0)
                            Text(Money.fmt(e.depositosTotal))
                                .font(.sistema(size: 12.5, weight: .bold)).monospacedDigit()
                        }
                        .padding(.top, 9)
                        // Sin esta línea, un total depositado mayor que lo
                        // ingresado en el mes parece un descuadre. No lo es:
                        // el depósito arrastra efectivo de meses anteriores.
                        Text(L.t("No suman al saldo: mueven efectivo de la caja al banco.",
                                 "Not added to the balance: they move cash from the box to the bank."))
                            .font(.sistema(size: 11.5))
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
        panel(L.t("BALANCE DEL PERIODO", "PERIOD BALANCE"),
              cifra: Money.saldo(e.balanceNeto),
              tinta: e.balanceNeto >= 0 ? Color.primary : Paleta.negativo) {
            VStack(alignment: .leading, spacing: 8) {
                Chart(e.saldoSerie) { m in
                    BarMark(x: .value("Mes", m.mes),
                            y: .value("Saldo", Double(m.monto) / 100))
                        // Un mes en negativo va en rojo, como su cifra de arriba.
                        .foregroundStyle(m.monto < 0
                                         ? Paleta.negativo.opacity(m.mes == e.saldoSerie.last?.mes ? 1 : 0.4)
                                         : m.mes == e.saldoSerie.last?.mes ? Paleta.brand : Paleta.brandMuted)
                        .cornerRadius(3)
                }
                .chartYAxis(.hidden)
                .frame(height: Letra.pt(130))
            }
            .padding(.top, 10)
        }
    }

    // MARK: - Anual

    @ViewBuilder
    private var cuerpoAnual: some View {
        if let a = vm.anual {
            HStack(alignment: .top, spacing: 12) {
                panel(L.t("INGRESOS POR CATEGORÍA", "INCOME BY CATEGORY"),
                      cifra: Money.fmt(a.totalIngresos), tinta: Paleta.brand) {
                    barraApilada(a.ingresosPorCategoria)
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
                    Text(L.t("Ingresos", "Income")).frame(width: Letra.pt(110), alignment: .trailing)
                    Text(L.t("Gastos", "Expenses")).frame(width: Letra.pt(110), alignment: .trailing)
                    Text(L.t("Balance", "Balance")).frame(width: Letra.pt(110), alignment: .trailing)
                }
                .font(.sistema(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.vertical, 7)
                .overlay(alignment: .bottom) { Divider() }

                ForEach(filas) { f in
                    HStack {
                        Text(f.mes).frame(maxWidth: .infinity, alignment: .leading)
                        Text(Money.fmt(f.ingresos)).frame(width: Letra.pt(110), alignment: .trailing)
                        Text(Money.fmt(f.gastos)).frame(width: Letra.pt(110), alignment: .trailing)
                        Text(Money.saldo(f.balance))
                            .fontWeight(.semibold)
                            .foregroundStyle(f.balance >= 0 ? Paleta.brand : Paleta.negativo)
                            .frame(width: Letra.pt(110), alignment: .trailing)
                    }
                    .font(.sistema(size: 12))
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
                              periodo: vm.esAnual ? vm.anioSel : vm.periodoEtiqueta,
                              linea: vm.esAnual ? nil : candado.linea(vm.periodoSel)?.texto)
        if vm.esAnual, let a = vm.anual {
            h.cifras([
                (L.t("Ingresos", "Income"), Money.fmt(a.totalIngresos)),
                (L.t("Gastos", "Expenses"), Money.fmt(a.totalGastos)),
                (L.t("Balance", "Balance"), Money.saldo(a.balance)),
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
                (L.t("Saldo anterior", "Opening balance"), Money.saldo(e.saldoAnterior)),
                (L.t("Ingresos", "Income"), Money.fmt(e.ingresosMes)),
                (L.t("Gastos", "Expenses"), Money.fmt(e.gastosMes)),
                (L.t("Saldo al cierre", "Ending balance"), Money.saldo(e.saldoFinal)),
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
            // F8 nota 4: el saldo de tesorería repartido por fondo.
            if fondos.hayFondos, let r = fondos.reporte(clave: e.periodo.clave, anual: false) {
                h.bloque(L.t("Por fondo", "By fund"),
                         r.saldos.map { RenglonInforme($0.fondo?.nombre ?? fondos.general, Money.saldo($0.final)) }
                         + [RenglonInforme(L.t("Traspasos del periodo: \(r.traspasos.count)",
                                               "Transfers in the period: \(r.traspasos.count)"),
                                           Money.fmt(r.traspasado))])
            }
            // **Las firmas al pie**, las mismas del PDF del iPhone
            // (`FirmasPDF`): el texto de Acceso promete «firma del tesorero»
            // y el papel del Mac salía sin raya donde firmar (QA, 3-oct).
            h.firmas()
        }
        return h.hoja()
    }

    // MARK: - Saldos por fondo (F8)

    /// El resumen en pantalla con las piezas de Reportes: el aviso de
    /// pendientes, las cuatro cifras y las tablas (F8, nota 2 del Mac).
    private func resumenFondos(_ r: ReporteFondos) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if r.pendientes > 0 {
                Label(r.pendientes == 1
                      ? L.t("No incluye 1 movimiento del periodo que espera visto bueno.",
                            "Excludes 1 transaction from the period awaiting approval.")
                      : L.t("No incluye \(r.pendientes) movimientos del periodo que esperan visto bueno.",
                            "Excludes \(r.pendientes) transactions from the period awaiting approval."),
                      systemImage: "exclamationmark.circle.fill")
                    .font(.sistema(size: 12.5)).foregroundStyle(Paleta.aviso)
                    .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Paleta.avisoFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            FranjaKPIMac(kpis: [
                KPIMac(rotulo: r.anual ? L.t("Al 1 de enero", "As of January 1") : L.t("Saldo anterior", "Previous balance"),
                       valor: Money.saldo(r.anterior)),
                KPIMac(rotulo: L.t("Entradas", "In"), valor: Money.fmt(r.entradas), color: Paleta.brand),
                KPIMac(rotulo: L.t("Salidas", "Out"), valor: Money.fmt(r.salidas)),
                KPIMac(rotulo: L.t("Saldo de tesorería", "Treasury balance"), valor: Money.saldo(r.final),
                       detalle: L.t("Igual al Estado financiero", "Same as the financial statement")),
            ])
            panel(L.t("Por fondo", "By fund")) {
                VStack(spacing: 0) {
                    HStack {
                        Text(L.t("Fondo", "Fund")).frame(maxWidth: .infinity, alignment: .leading)
                        Text(r.anual ? L.t("Al 1 de enero", "As of Jan 1") : L.t("Saldo anterior", "Previous"))
                            .frame(width: Letra.pt(110), alignment: .trailing)
                        Text(L.t("Entradas", "In")).frame(width: Letra.pt(100), alignment: .trailing)
                        Text(L.t("Salidas", "Out")).frame(width: Letra.pt(100), alignment: .trailing)
                        Text(L.t("Traspasos", "Transfers")).frame(width: Letra.pt(100), alignment: .trailing)
                        Text(L.t("Saldo final", "Ending")).frame(width: Letra.pt(110), alignment: .trailing)
                    }
                    .font(.sistema(size: 11.5, weight: .semibold)).foregroundStyle(.secondary).padding(.vertical, 6)
                    Divider()
                    ForEach(r.saldos) { s in
                        HStack {
                            HStack(spacing: 6) {
                                Text(s.fondo.map { $0.activo ? $0.nombre : L.t("\($0.nombre) (archivado)", "\($0.nombre) (archived)") }
                                     ?? fondos.general).lineLimit(1)
                                if s.fondo?.restringido == true {
                                    Image(systemName: "lock.fill").font(.sistema(size: 10)).foregroundStyle(Paleta.morado)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            Text(Money.saldo(s.anterior)).frame(width: Letra.pt(110), alignment: .trailing)
                            Text(Money.fmt(s.entradas)).frame(width: Letra.pt(100), alignment: .trailing)
                            Text(Money.fmt(s.salidas)).frame(width: Letra.pt(100), alignment: .trailing)
                            Text(s.traspasos == 0 ? "—" : (s.traspasos > 0 ? "+" : "−") + Money.fmt(abs(s.traspasos)))
                                .foregroundStyle(.secondary).frame(width: Letra.pt(100), alignment: .trailing)
                            Text(Money.saldo(s.final)).fontWeight(.semibold)
                                .foregroundStyle(s.final < 0 ? Paleta.negativo : .primary)
                                .frame(width: Letra.pt(110), alignment: .trailing)
                        }
                        .font(.sistema(size: 13)).monospacedDigit().padding(.vertical, 7)
                        Divider()
                    }
                    HStack {
                        Text(L.t("Saldo de tesorería", "Treasury balance")).frame(maxWidth: .infinity, alignment: .leading)
                        Text(Money.saldo(r.anterior)).frame(width: Letra.pt(110), alignment: .trailing)
                        Text(Money.fmt(r.entradas)).frame(width: Letra.pt(100), alignment: .trailing)
                        Text(Money.fmt(r.salidas)).frame(width: Letra.pt(100), alignment: .trailing)
                        Text(Money.fmt(0)).frame(width: Letra.pt(100), alignment: .trailing)
                        Text(Money.saldo(r.final)).frame(width: Letra.pt(110), alignment: .trailing)
                    }
                    .font(.sistema(size: 13, weight: .bold)).monospacedDigit().padding(.vertical, 7)
                }
            }
            if !r.traspasos.isEmpty {
                panel(L.t("Traspasos del periodo", "Transfers in the period")) {
                    VStack(spacing: 0) {
                        ForEach(r.traspasos) { t in
                            HStack(spacing: 10) {
                                IconoTraspaso(lado: 24)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text("\(fondos.nombre(t.de)) → \(fondos.nombre(t.a))").font(.sistema(size: 13))
                                    Text([Fechas.corta(t.fecha), t.motivo, fondos.folioActa(t.acta)].compactMap { $0 }
                                            .joined(separator: " · "))
                                        .font(.sistema(size: 11.5)).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(Money.fmt(t.monto)).font(.sistema(size: 13, weight: .semibold)).monospacedDigit()
                            }
                            .padding(.vertical, 7)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Piezas

    /// **Una barra partida y la lista debajo** (8d): el reparto se lee de
    /// izquierda a derecha y cada renglón dice su parte y su monto.
    private func barraApilada(_ cats: [CategoriaMonto]) -> some View {
        Group {
            if cats.isEmpty {
                Text(L.t("Sin ingresos en el periodo", "No income this period"))
                    .font(.sistema(size: 12)).foregroundStyle(.tertiary)
                    .padding(.vertical, 26)
            } else {
                let total = max(1, cats.reduce(0) { $0 + $1.monto })
                let colores = Paleta.coloresSinRepetir(cats.map(\.nombre))
                VStack(alignment: .leading, spacing: 12) {
                    GeometryReader { g in
                        HStack(spacing: 2) {
                            ForEach(cats) { c in
                                Rectangle().fill(colores[c.nombre] ?? Paleta.pizarra)
                                    .frame(width: max(2, (g.size.width - CGFloat(cats.count - 1) * 2)
                                                     * CGFloat(c.monto) / CGFloat(total)))
                            }
                        }
                    }
                    .frame(height: Letra.pt(12))
                    .clipShape(Capsule())
                    ForEach(cats) { c in
                        HStack(spacing: 8) {
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .fill(colores[c.nombre] ?? Paleta.pizarra)
                                .frame(width: Letra.pt(9), height: Letra.pt(9))
                            Text(c.nombre).font(.sistema(size: 13)).lineLimit(1)
                            Spacer(minLength: 6)
                            Text("\(Int((Double(c.monto) / Double(total) * 100).rounded()))%")
                                .font(.sistema(size: 13)).monospacedDigit()
                                .foregroundStyle(.secondary)
                                .frame(width: Letra.pt(40), alignment: .trailing)
                            Text(Money.fmt(c.monto))
                                .font(.sistema(size: 13, weight: .semibold)).monospacedDigit()
                                .frame(width: Letra.pt(90), alignment: .trailing)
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
                    .font(.sistema(size: 12)).foregroundStyle(.tertiary)
                    .padding(.vertical, 26)
            } else {
                VStack(spacing: 9) {
                    ForEach(cats) { c in
                        VStack(spacing: 4) {
                            HStack {
                                Text(c.nombre).font(.sistema(size: 12)).lineLimit(1)
                                Spacer(minLength: 6)
                                Text(Money.fmt(c.monto))
                                    .font(.sistema(size: 12)).monospacedDigit()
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
                            .frame(height: Letra.pt(7))
                        }
                    }
                }
                .padding(.top, 12)
            }
        }
    }

    private func panel<C: View>(_ titulo: String, cifra: String? = nil, tinta: Color = .primary,
                                @ViewBuilder c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(titulo)
                    .font(.sistema(size: 12, weight: .semibold)).kerning(0.4)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 8)
                if let cifra {
                    Text(cifra).font(.sistema(size: 15, weight: .bold)).monospacedDigit()
                        .foregroundStyle(tinta)
                }
            }
            c()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .tarjetaMac(14)
    }
}
