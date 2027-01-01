import SwiftUI
import Charts

/// Pantalla Reportes: lista de tipos de reporte + vista previa.
///
/// **En el teléfono la pantalla no existía.** El maestro-detalle se resolvía
/// solo por ancho: en iPad pintaba la columna y el reporte, y en iPhone
/// únicamente la lista, cuyas filas usaban `onTapGesture` para mover una
/// selección que allí no se veía. Tocar "Estado financiero" pintaba la fila de
/// verde y nada más: no había forma de llegar al reporte, ni al PDF, ni a
/// compartirlo. Ahora la rama compacta empuja el detalle, como Ingresos y
/// Depósitos, y los controles del reporte suben a la barra.
struct ReportesView: View {
    @State private var vm = ReportesViewModel()
    @State private var fondos = FondosViewModel.compartido
    @State private var presupuesto = PresupuestoViewModel.compartido
    /// «Exportar para QuickBooks…» (Q1): administrador y tesorero (decisión 2.c).
    @State private var exportandoQB = false
    @State private var mostrarPDF = false
    /// El reporte abierto en el teléfono (empujado en la pila).
    @State private var abierto: ReporteTipo?
    /// «Banco y libros» (D): una por cuenta del banco que se compara. Vacío
    /// sin banco conectado, y entonces la tarjeta no sale.
    @State private var bancoYLibros: [BancoRepository.Conciliacion] = []
    @Environment(Navegacion.self) private var nav: Navegacion?
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?
    @Environment(\.horizontalSizeClass) private var sizeClass
    /// «Crear presupuesto», desde la hoja punteada del estante.
    @State private var creandoPresupuesto = false
    /// C16: qué meses están cerrados, y el que se abre desde su hoja.
    @State private var candado = CandadoDeMeses.compartido
    @State private var abriendoCierre: String?
    @State private var pdfDelCierre: CierreFila?
    /// Con letra de Accesibilidad el estante va en una columna.
    @Environment(\.dynamicTypeSize) private var tamanoLetra

    /// Ver `MovimientosView`: la barra es de la pantalla entera, así que subir
    /// los controles solo tiene sentido cuando la pantalla ES el reporte.
    private var compacto: Bool { sizeClass == .compact }

    /// **Teléfono de verdad, no solo ancho compacto.** Las tarjetas son un
    /// rediseño de iPhone; el iPad se queda con su lista y su columna, también
    /// en Slide Over, donde el `sizeClass` es compacto pero la pantalla sigue
    /// siendo la del iPad. Mismo criterio que en `CartasView`.
    private var esTelefono: Bool {
        sizeClass == .compact && UIDevice.current.userInterfaceIdiom == .phone
    }

    var body: some View {
        // **Leído aquí, en el `body`.** La tarjeta se pinta dentro del
        // `GeometryReader` de `columnas`, que construye su contenido más tarde,
        // y SwiftUI no apuntaba que dependía de esto: el cálculo daba dos
        // cuentas (medido) y la pantalla no enseñaba ninguna.
        let _ = bancoYLibros.count
        pantalla
            .encabezadoNav(L.t("Reportes", "Reports"), L.t("Listos para imprimir o compartir", "Ready to print or share"))
            .navigationBarTitleDisplayMode(.large)
            .task { bancoYLibros = BancoRepository.conciliaciones(); await vm.cargar() }
            .task { await presupuesto.cargar() }
            .recargaAlSincronizar { bancoYLibros = BancoRepository.conciliaciones() }
            .onReceive(NotificationCenter.default.publisher(for: BancoRepository.cambio)) { _ in
                bancoYLibros = BancoRepository.conciliaciones()
            }
            .toolbar {
                // En el iPad, en la barra; en el teléfono, una fila bajo las
                // tarjetas (no es un reporte, es una acción).
                if !esTelefono && Permisos.vigentes(sesion).ve(.tesoreria) {
                    ToolbarItem(placement: .primaryAction) {
                        Button { exportandoQB = true } label: {
                            Label(L.t("Exportar para QuickBooks…", "Export for QuickBooks…"), systemImage: "arrow.up.doc")
                                .labelStyle(.titleAndIcon)
                        }
                    }
                }
            }
            .sheet(isPresented: $exportandoQB) { HojaExportarQBIOS() }
    }

    @ViewBuilder
    private var pantalla: some View {
        if esTelefono {
            estante
                .navigationDestination(item: $abierto) { t in
                    detalleCompacto(t)
                }
                // «Crear presupuesto» del estante: el presupuesto de Tesorería,
                // el de verdad (P5 si el año está vacío), no el de solo lectura.
                .navigationDestination(item: $abriendoCierre) { CierreDeUnMes(periodo: $0) }
                .sheet(item: $pdfDelCierre) { CierrePDFSheet(c: $0) }
                .navigationDestination(isPresented: $creandoPresupuesto) {
                    PresupuestoIOS()
                }
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) { pastillaMes }
                }
        } else {
            columnas
        }
    }

    private var columnas: some View {
        GeometryReader { geo in
            if geo.size.width >= Esp.anchoMaestroDetalle {
                // **Sin columna del medio** (handoff 6, 4g): eran dos filas
                // para elegir entre dos reportes, y le quitaban 320 pt al
                // reporte. La elección sube a la fila de filtros.
                preview
            } else {
                // **Quien decide si la fila empuja es el ANCHO, no la clase de
                // tamaño.** Iba por `compacto`, así que en un iPad con la
                // columna estrecha —el mini en vertical con la sidebar, la app
                // a la mitad— la fila movía la selección de un panel que no se
                // dibuja: se pintaba de verde y no llevaba a ninguna parte. Es
                // la misma pregunta que ya responde este `GeometryReader`.
                listaColumna(empuja: true)
                    .navigationDestination(item: $abierto) { t in
                        detalleCompacto(t)
                    }
            }
        }
    }

    // MARK: - El estante de hojas (teléfono)

    /// **«C · Paper shelf, native iOS»** (diseño del 3-nov, artifact «Tamio ·
    /// Reports redesign»). Sustituye a las tarjetas de cristal de color: arriba
    /// la banda del mes (Ingresos · Gastos · Saldo final), que abre el Estado
    /// financiero; debajo, una hoja por reporte. **Tocar la hoja enseña el PDF;
    /// tocar el nombre abre el reporte.** Mantener pulsada la hoja sigue
    /// enseñando su primera página de verdad.
    ///
    /// El orden es el del dibujo: Estado, Anual, Presupuesto, Fondos y
    /// QuickBooks. Si quedan impares, la última ocupa el ancho entero en
    /// horizontal; con letra de Accesibilidad, todas, en una columna.
    ///
    /// El iPad y el Mac no lo llevan (el diseño solo dibuja el iPhone).
    private var estante: some View {
        Group {
            // **El `ScrollView` nace con los datos ya cargados.** Montado desde
            // el primer instante, entraba desde el hub de Tesorería (título
            // pequeño) ya desplazado y con el título encogido, no con el título
            // grande del dibujo (visto en el simulador). El
            // `defaultScrollAnchor` y el `GeometryReader` de antes no lo
            // arreglaban; la pantalla vieja no lo sufría porque cabía entera.
            if vm.cargando {
                Color.clear
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        seccionMes
                        seccionHojas
                            .padding(.top, 8)
                    }
                    .padding(.horizontal, Esp.pantalla)
                    .padding(.top, 6)
                    .padding(.bottom, 24)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemGroupedBackground))
        // **La hoja de PDF necesita su propio `sheet` aquí.** Los que ya
        // existen cuelgan de `estadoFinanciero` y `reporteAnual`, o sea del
        // reporte ya abierto: desde el estante no hay ninguno montado.
        .sheet(isPresented: $mostrarPDF) {
            if vm.seleccionId == "anual", let a = vm.anual {
                ReporteAnualPDFSheet(a: a)
            } else if vm.seleccionId == "fondos", let r = reporteFondos {
                SaldosFondoPDFSheet(r: r)
            } else if vm.seleccionId == "presupuesto", let h = hojaPresupuesto {
                PresupuestoPDFSheet(pedido: .init(hoja: h, nombre: L.t("Presupuesto-\(presupuesto.anio)", "Budget-\(presupuesto.anio)")))
            } else if let e = vm.estado {
                ReportePDFSheet(e: e)
            }
        }
    }

    private var grande: Bool { tamanoLetra.isAccessibilitySize }

    /// La clave del mes que enseña el estante: el elegido, o el de hoy si la
    /// iglesia aún no tiene nada aprobado.
    private var claveMes: String {
        vm.estado?.periodo.clave ?? (vm.periodoSel.isEmpty ? Fechas.claveMes() : vm.periodoSel)
    }

    /// «Octubre» · «October», con mayúscula: va solo, no dentro de una frase.
    private func nombreMes(_ clave: String) -> String {
        guard let d = Fechas.fechaDePeriodo(clave) else { return clave }
        let s = L.formateador("LLLL").string(from: d)
        return s.prefix(1).uppercased() + s.dropFirst()
    }

    /// «oct 2026» · «Oct 2026», la pastilla.
    private func mesCortoConAnio(_ clave: String) -> String {
        guard let d = Fechas.fechaDePeriodo(clave) else { return clave }
        let m = L.mesCorto(d)
        return (L.esEspanol ? m.lowercased() : m) + " " + clave.prefix(4)
    }

    private func mesCortoSuelto(_ clave: String) -> String {
        guard let d = Fechas.fechaDePeriodo(clave) else { return clave }
        let m = L.mesCorto(d)
        return L.esEspanol ? m.lowercased() : m
    }

    // MARK: La pastilla del mes

    /// **Una sola pastilla manda en todo el estante.** El mes cambia la banda,
    /// el Estado financiero y los Saldos por fondo; su AÑO cambia el anual. El
    /// selector de año propio sigue dentro del reporte anual.
    private var pastillaMes: some View {
        Menu {
            ForEach(aniosDelMenu, id: \.self) { anio in
                Section(anio) {
                    ForEach(vm.periodos.filter { $0.clave.hasPrefix(anio) }) { p in
                        Button { Task { await elegirMes(p.clave) } } label: {
                            if p.clave == vm.periodoSel {
                                Label(nombreMes(p.clave), systemImage: "checkmark")
                            } else {
                                Text(nombreMes(p.clave))
                            }
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 5) {
                Text(mesCortoConAnio(claveMes))
                Image(systemName: "chevron.down").font(.footnote.weight(.semibold))
            }
        }
        // Negra, como el botón de volver: en el dibujo la pastilla no es un
        // enlace verde, es un control más de la barra.
        .tint(.primary)
        .disabled(vm.periodos.isEmpty)
        .accessibilityLabel(L.t("Periodo: \(Fechas.periodoLegible(claveMes).lowercased())",
                                "Period: \(Fechas.periodoLegible(claveMes))"))
    }

    private var aniosDelMenu: [String] {
        var vistos: [String] = []
        for p in vm.periodos {
            let a = String(p.clave.prefix(4))
            if !vistos.contains(a) { vistos.append(a) }
        }
        return vistos
    }

    @MainActor
    private func elegirMes(_ clave: String) async {
        await vm.seleccionarPeriodo(clave)
        let anio = String(clave.prefix(4))
        if vm.anios.contains(anio) && vm.anioSel != anio {
            await vm.seleccionarAnio(anio)
        }
    }

    // MARK: La banda del mes

    private var seccionMes: some View {
        VStack(alignment: .leading, spacing: 6) {
            // C16: al lado si caben, debajo si no.
            ViewThatFits(in: .horizontal) {
                HStack {
                    cabecera(Fechas.periodoLegible(claveMes)).fixedSize()
                    Spacer(minLength: 8)
                    LineaDelMes(periodo: claveMes).fixedSize().padding(.trailing, 16)
                }
                VStack(alignment: .leading, spacing: 4) {
                    cabecera(Fechas.periodoLegible(claveMes))
                    LineaDelMes(periodo: claveMes).padding(.horizontal, 16)
                }
            }
            Button { abrirTipo("estado") } label: {
                if grande { bandaGrande } else { bandaCompacta }
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityHint(L.t("Abre el estado financiero de \(nombreMes(claveMes).lowercased())",
                                   "Opens the \(nombreMes(claveMes)) financial statement"))
            if vm.sinDatos {
                Text(L.t("Todavía no hay movimientos aprobados en \(nombreMes(claveMes).lowercased()).",
                         "No approved transactions in \(nombreMes(claveMes)) yet."))
                    .font(.footnote).foregroundStyle(.secondary)
                    .padding(.horizontal, 16)
            }
        }
    }

    private func cabecera(_ texto: String) -> some View {
        Text(texto.uppercased())
            .font(grande ? .body : .footnote)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 16)
            .accessibilityAddTraits(.isHeader)
    }

    private var cifrasMes: (ingresos: Centavos, gastos: Centavos, saldo: Centavos) {
        guard let e = vm.estado else { return (0, 0, 0) }
        return (e.ingresosMes, e.gastosMes, e.saldoFinal)
    }

    /// «$12,480»: en la banda caben sin centavos; con letra grande van enteros.
    private func cifraEntera(_ c: Centavos) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.maximumFractionDigits = 0
        let cuerpo = f.string(from: NSNumber(value: (Double(abs(c)) / 100).rounded())) ?? "0"
        return (c < 0 ? "−" : "") + Money.moneda.simbolo + cuerpo
    }

    private var bandaCompacta: some View {
        let c = cifrasMes
        let vacio = vm.sinDatos
        return HStack(spacing: 6) {
            HStack(spacing: 0) {
                celdaBanda(L.t("Ingresos", "Income"), cifraEntera(c.ingresos),
                           vacio ? .secondary : Paleta.brand)
                Divider().padding(.trailing, 12)
                celdaBanda(L.t("Gastos", "Expenses"), cifraEntera(c.gastos),
                           vacio ? .secondary : Paleta.negativo)
                Divider().padding(.trailing, 12)
                celdaBanda(L.t("Saldo final", "Ending"), cifraEntera(c.saldo),
                           vacio ? .secondary : .primary)
            }
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .padding(.vertical, 12).padding(.leading, 16).padding(.trailing, 12)
        .background(Color(.secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    private func celdaBanda(_ titulo: String, _ cifra: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(titulo).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
            Text(cifra).font(.body.weight(.semibold)).monospacedDigit()
                .foregroundStyle(color)
                .lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Con letra de Accesibilidad las tres cifras no caben en fila: tres
    /// renglones, y con centavos, que ahora sí hay sitio.
    private var bandaGrande: some View {
        let c = cifrasMes
        let vacio = vm.sinDatos
        return VStack(spacing: 0) {
            renglonBanda(L.t("Ingresos", "Income"), Money.saldo(c.ingresos),
                         vacio ? .secondary : Paleta.brand, negrita: false)
            Divider().padding(.leading, 16)
            renglonBanda(L.t("Gastos", "Expenses"), Money.saldo(c.gastos),
                         vacio ? .secondary : Paleta.negativo, negrita: false)
            Divider().padding(.leading, 16)
            HStack(spacing: 10) {
                renglonBanda(L.t("Saldo final", "Ending balance"), Money.saldo(c.saldo),
                             vacio ? .secondary : .primary, negrita: true)
                    .padding(.trailing, -16)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                    .padding(.trailing, 16)
            }
        }
        .background(Color(.secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    private func renglonBanda(_ titulo: String, _ cifra: String, _ color: Color, negrita: Bool) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                Text(titulo).fontWeight(negrita ? .semibold : .regular)
                Spacer(minLength: 8)
                Text(cifra).fontWeight(.semibold).monospacedDigit().foregroundStyle(color)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(titulo).fontWeight(negrita ? .semibold : .regular)
                Text(cifra).fontWeight(.semibold).monospacedDigit().foregroundStyle(color)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 16).padding(.vertical, 6)
        .frame(minHeight: 58)
    }

    // MARK: Las hojas

    private var seccionHojas: some View {
        VStack(alignment: .leading, spacing: 6) {
            cabecera(L.t("Toca una hoja para ver el PDF", "Tap a sheet to preview the PDF"))
            VStack(spacing: 12) {
                ForEach(Array(filasDeHojas.enumerated()), id: \.offset) { _, fila in
                    if fila.count == 2 {
                        HStack(alignment: .top, spacing: 12) {
                            hojaVertical(fila[0])
                            hojaVertical(fila[1])
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    } else if let h = fila.first {
                        hojaAncha(h)
                    }
                }
            }
        }
    }

    /// De dos en dos; la impar, sola. Con letra grande, una por fila.
    private var filasDeHojas: [[HojaEstante]] {
        let l = hojas
        guard !grande else { return l.map { [$0] } }
        return stride(from: 0, to: l.count, by: 2).map { Array(l[$0..<min($0 + 2, l.count)]) }
    }

    private func tipo(_ id: String) -> ReporteTipo? { vm.tipos.first { $0.id == id } }

    private var hojas: [HojaEstante] {
        let vacio = vm.sinDatos
        let nada = L.t("Aún no hay nada que imprimir", "Nothing to print yet")
        var l: [HojaEstante] = []

        l.append(HojaEstante(id: "estado", dibujo: vacio ? .blanco : .estado,
                             titulo: tipo("estado")?.titulo ?? L.t("Estado financiero", "Financial statement"),
                             sub: vacio ? nada : nombreMes(claveMes), tono: .verde))

        l.append(HojaEstante(id: "anual", dibujo: vacio ? .blanco : .anual(barrasAnual),
                             titulo: tipo("anual")?.titulo ?? L.t("Reporte anual", "Annual report"),
                             sub: vacio ? nada : subAnual, tono: .morado))

        let tituloP = tipo("presupuesto")?.titulo ?? L.t("Presupuesto contra lo real", "Budget vs. actual")
        let anioP = String(presupuesto.anio)
        if hojaPresupuesto != nil && !vacio {
            let r = presupuesto.resumen(.anio)
            var sub = anioP
            if r.gastosPresupuestados > 0 {
                let pct = Int((Double(r.gastosReales) / Double(r.gastosPresupuestados) * 100).rounded())
                sub += L.t(" · \(pct)\u{00A0}% gastado", " · \(pct)% spent")
            }
            l.append(HojaEstante(id: "presupuesto", dibujo: .presupuesto(barrasPresupuesto(r)),
                                 titulo: tituloP, sub: sub, tono: .azul))
        } else if puedeCrearPresupuesto {
            let sub = presupuesto.presupuesto != nil
                ? L.t("Borrador de \(anioP) sin aprobar", "\(anioP) draft, not approved")
                : L.t("Sin presupuesto para \(anioP)", "Not set up for \(anioP)")
            l.append(HojaEstante(id: "presupuesto", dibujo: .presupuestoNuevo, titulo: tituloP, sub: sub, tono: .azul))
        } else {
            l.append(HojaEstante(id: "presupuesto", dibujo: .presupuestoNinguno, titulo: tituloP,
                                 sub: L.t("Sin presupuesto aprobado", "No budget approved yet"), tono: .azul))
        }

        if vm.conFondos && !vacio {
            l.append(HojaEstante(id: "fondos", dibujo: .fondos(partesFondos),
                                 titulo: tipo("fondos")?.titulo ?? L.t("Saldos por fondo", "Fund balances"),
                                 sub: tipo("fondos")?.subtitulo ?? L.t("Cada fondo y su saldo", "Each fund and its balance"),
                                 tono: .teal))
        }

        // La secretaria ve la línea del mes, no la hoja del cierre (C16).
        if Permisos.vigentes(sesion).ve(.tesoreria), candado.estado(claveMes) != nil, let linea = candado.linea(claveMes) {
            l.append(HojaEstante(id: "cierre", dibujo: .cierre, titulo: L.t("Cierre de mes", "Month-end close"),
                                 sub: linea.cerrado ? linea.texto : L.t("Falta la segunda firma", "Second signature missing"), tono: .verde))
        }

        if Permisos.vigentes(sesion).ve(.tesoreria) {
            l.append(HojaEstante(id: "quickbooks", dibujo: .quickbooks(lleno: !vacio), titulo: "QuickBooks",
                                 sub: vacio ? L.t("Nada que exportar todavía", "Nothing to export yet")
                                            : L.t("Exportar para el contador", "Export for accountant"),
                                 tono: .gris))
        }
        return l
    }

    /// Crear o seguir el presupuesto: quien escribe en Tesorería (P1).
    private var puedeCrearPresupuesto: Bool {
        let p = Permisos.vigentes(sesion)
        return p.escribe && p.ve(.tesoreria)
    }

    /// «2026 · ene–oct»: del primer al último mes con movimientos del año.
    private var subAnual: String {
        guard let a = vm.anual else { return vm.anioSel }
        guard let primero = a.meses.map(\.clave).min(), let ultimo = a.meses.map(\.clave).max() else { return a.anio }
        let tramo = primero == ultimo ? mesCortoSuelto(primero)
            : mesCortoSuelto(primero) + "–" + mesCortoSuelto(ultimo)
        return a.anio + " · " + tramo
    }

    /// Los doce meses del anual, lo ingresado de cada uno contra el mejor.
    private var barrasAnual: [Double] {
        guard let a = vm.anual else { return [] }
        var porMes = Array(repeating: 0, count: 12)
        for f in a.meses {
            if let m = Int(f.clave.suffix(2)), (1...12).contains(m) { porMes[m - 1] = f.ingresos }
        }
        let tope = max(porMes.max() ?? 0, 1)
        return porMes.map { Double($0) / Double(tope) }
    }

    /// Hasta seis categorías de gasto del presupuesto, las más grandes.
    private func barrasPresupuesto(_ r: ResumenPresupuesto) -> [MiniHojaReporte.Barra] {
        r.gastos.filter { $0.presupuestado > 0 }
            .sorted { $0.presupuestado > $1.presupuestado }
            .prefix(6)
            .map { MiniHojaReporte.Barra(valor: min($0.proporcion, 1), sePaso: $0.estado == .sePaso) }
    }

    /// Los fondos con saldo, de mayor a menor, para la barra repartida.
    private var partesFondos: [Double] {
        guard let r = reporteFondos else { return [] }
        let finales = r.saldos.map(\.final).filter { $0 > 0 }.sorted(by: >)
        let total = Double(finales.reduce(0, +))
        guard total > 0 else { return [] }
        return finales.prefix(4).map { Double($0) / total }
    }

    // MARK: Una hoja

    private func hojaVertical(_ h: HojaEstante) -> some View {
        VStack(spacing: 2) {
            botonDeHoja(h, escala: 1)
                .frame(maxWidth: .infinity)
                .frame(height: 158)
            etiquetaDeHoja(h)
                .frame(minHeight: 48)
                .padding(.horizontal, 6)
        }
        .padding(EdgeInsets(top: 10, leading: 10, bottom: 4, trailing: 10))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(h.tono.fondo, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    private func hojaAncha(_ h: HojaEstante) -> some View {
        HStack(spacing: 2) {
            botonDeHoja(h, escala: grande ? 0.66 : 0.58)
                .frame(width: grande ? 92 : 84, height: grande ? 112 : 96)
            etiquetaDeHoja(h)
                .frame(minHeight: 44)
                .padding(.leading, 10).padding(.trailing, 4)
        }
        .padding(grande ? EdgeInsets(top: 14, leading: 14, bottom: 14, trailing: 14)
                        : EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(h.tono.fondo, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    /// La hoja dibujada, como botón: enseña el PDF (o crea el presupuesto, o
    /// exporta). Mantener pulsado enseña la primera página de verdad.
    @ViewBuilder
    private func botonDeHoja(_ h: HojaEstante, escala: CGFloat) -> some View {
        let dibujo = MiniHojaReporte(dibujo: h.dibujo, rotulo: escala == 1,
                                     textoNuevo: L.t("Crear presupuesto", "Set up budget"),
                                     textoNinguno: L.t("Sin presupuesto", "No budget"))
            .frame(width: 110, height: 142)
            .scaleEffect(escala, anchor: .topLeading)
            .frame(width: 110 * escala, height: 142 * escala, alignment: .topLeading)
        let boton = Button { tocarHoja(h) } label: {
            dibujo.frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(rotuloDeHoja(h))
        if !hojaActiva(h) {
            // **Sin botón, no un botón apagado.** El `.disabled` atenuaba el
            // papel: la hoja en blanco salía gris, y en oscuro casi negra,
            // cuando en el dibujo es papel blanco (visto en el simulador).
            dibujo
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityElement()
                .accessibilityLabel(rotuloDeHoja(h))
        } else if h.dibujo.esPapel, let t = tipo(h.id) {
            boton.contextMenu {
                Button { abrir(t) } label: {
                    Label(L.t("Ver reporte", "View report"), systemImage: "chart.bar.doc.horizontal")
                }
                Button { previa(h.id) } label: {
                    Label(L.t("Vista previa PDF", "PDF preview"), systemImage: "doc.richtext")
                }
            } preview: {
                hojaPrevia(t)
            }
        } else {
            boton
        }
    }

    @ViewBuilder
    private func etiquetaDeHoja(_ h: HojaEstante) -> some View {
        let textos = VStack(alignment: .leading, spacing: 2) {
            Text(h.titulo).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
            Text(h.sub).font(.footnote).foregroundStyle(h.tono.subtexto)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .multilineTextAlignment(.leading)
        if case .presupuestoNinguno = h.dibujo {
            textos
                .accessibilityElement(children: .combine)
        } else {
            Button { tocarNombre(h) } label: {
                HStack(spacing: 6) {
                    textos
                    Image(systemName: "chevron.right")
                        .font(grande ? .body.weight(.semibold) : .footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
        }
    }

    private func rotuloDeHoja(_ h: HojaEstante) -> String {
        switch h.dibujo {
        case .presupuestoNuevo: return L.t("Crear presupuesto", "Set up budget")
        case .presupuestoNinguno: return L.t("Sin presupuesto", "No budget")
        case .quickbooks: return L.t("Exportar para QuickBooks", "Export for QuickBooks")
        default: return L.t("Vista previa PDF, \(h.titulo)", "PDF preview, \(h.titulo)")
        }
    }

    private func hojaActiva(_ h: HojaEstante) -> Bool {
        switch h.dibujo {
        case .presupuestoNinguno: return false
        case .presupuestoNuevo, .quickbooks, .cierre: return true
        case .blanco: return false
        default: return tipo(h.id).map(hayHoja) ?? false
        }
    }

    private func tocarHoja(_ h: HojaEstante) {
        switch h.dibujo {
        case .presupuestoNuevo: creandoPresupuesto = true
        case .quickbooks: exportandoQB = true
        // La hoja abre su PDF, como las demás; el nombre, el mes.
        case .cierre: abrirPDFDelCierre()
        case .presupuestoNinguno, .blanco: break
        default: previa(h.id)
        }
    }

    private func tocarNombre(_ h: HojaEstante) {
        switch h.dibujo {
        case .presupuestoNuevo: creandoPresupuesto = true
        case .quickbooks: exportandoQB = true
        case .cierre: abriendoCierre = claveMes
        case .presupuestoNinguno: break
        default: abrirTipo(h.id)
        }
    }

    /// Si esta pantalla se abre antes que Cierre de mes, los cierres aún no
    /// están: se traen, y si no llegan se entra en el mes, que dice por qué.
    private func abrirPDFDelCierre() {
        let p = claveMes, vm = CierreViewModel.compartido
        Task {
            if vm.vigente(p) == nil { await vm.cargar() }
            if let c = vm.vigente(p), c.resumen != nil { pdfDelCierre = c } else { abriendoCierre = p }
        }
    }

    private func previa(_ id: String) {
        vm.seleccionId = id
        mostrarPDF = true
    }

    private func abrirTipo(_ id: String) {
        if let t = tipo(id) { abrir(t) }
    }

    /// Si hay cifras con las que dibujar la hoja. **La ventana se abre igual
    /// cuando no las hay** —el sistema no deja negarse a enseñarla—, así que en
    /// vez de una ventana en blanco dice por qué está vacía, que es lo mismo
    /// que hace el reporte al abrirse.
    private func hayHoja(_ t: ReporteTipo) -> Bool {
        t.id == "anual" ? vm.anual != nil : t.id == "fondos" ? reporteFondos != nil
            : t.id == "presupuesto" ? hojaPresupuesto != nil : vm.estado != nil
    }

    /// El año completo contra lo real (P6), solo si hay uno aprobado: la
    /// secretaría no ve borradores (P1 nota 8).
    private var hojaPresupuesto: PresupuestoHojaPDF? {
        guard presupuesto.aprobado || presupuesto.reabierto else { return nil }
        return PresupuestoHojaPDF(anio: presupuesto.anio, periodo: presupuesto.nombre(.anio),
                                  resumen: presupuesto.resumen(.anio), estado: presupuesto.estadoLegible,
                                  nombreFondo: fondos.nombre)
    }

    /// El de fondos, del mes o del año elegido (F8).
    private var reporteFondos: ReporteFondos? {
        fondos.reporte(clave: vm.fondosAnual ? vm.anioSel : vm.periodoSel, anual: vm.fondosAnual)
    }

    /// La hoja del PDF encogida al ancho del teléfono, que es exactamente lo
    /// que enseña "Vista previa PDF". No se dibuja un reporte aparte para la
    /// ventana: es la misma pieza (`ReporteHojaPDF` dentro de
    /// `HojaCartaEscalada`) que usa la hoja de verdad. Solo la primera
    /// página: es una ojeada, no el documento entero.
    @ViewBuilder
    private func hojaPrevia(_ t: ReporteTipo) -> some View {
        if t.id == "anual", let a = vm.anual {
            HojaCartaEscalada { ReporteAnualHojaPDF(a: a).pagina(0) }
                .frame(width: 320)
        } else if t.id == "fondos", let r = reporteFondos {
            HojaCartaEscalada { SaldosFondoHojaPDF(r: r, folioActa: fondos.folioActa).pagina(0) }
                .frame(width: 320)
        } else if t.id == "presupuesto", let h = hojaPresupuesto {
            HojaCartaEscalada { h.pagina(0) }
                .frame(width: 320)
        } else if t.id == "estado", let e = vm.estado {
            HojaCartaEscalada { ReporteHojaPDF(e: e).pagina(0) }
                .frame(width: 320)
        } else {
            VStack(spacing: 10) {
                Image(systemName: "chart.bar.doc.horizontal")
                    .font(.system(size: 34)).foregroundStyle(.tertiary)
                Text(vm.cargando
                     ? L.t("Preparando el reporte…", "Preparing the report…")
                     : L.t("Todavía no hay cifras para esta hoja",
                           "No figures for this sheet yet"))
                    .font(.subheadline).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(28)
            .frame(width: 320)
        }
    }

    private func abrir(_ t: ReporteTipo) {
        vm.seleccionId = t.id
        abierto = t
    }

    // MARK: - Lista de reportes

    private func listaColumna(empuja: Bool) -> some View {
        List {
            Section {
                ForEach(vm.tipos) { t in
                    filaReporte(t, empuja: empuja)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            vm.seleccionId = t.id
                            if empuja { abierto = t }
                        }
                }
            } header: {
                // Sin `.foregroundStyle(.secondary)`, por lo mismo que en
                // Ingresos: doblar el secundario deja el rótulo en 1.78:1.
                Text(L.t("Tesorería", "Treasury"))
                    .font(.caption.weight(.semibold))
                    .textCase(nil)
            }
        }
        // Las dos ramas en `.plain`: el margen lo pone `filaDeLista`.
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Paleta.sueloLista(columna: !compacto))
    }

    private func filaReporte(_ t: ReporteTipo, empuja: Bool) -> some View {
        // En iPad la fila marca la selección de la columna; en el teléfono
        // lleva a otra pantalla, y eso se dice con un chevrón. Pintarla de
        // verde allí sería anunciar una selección que no se queda a la vista.
        let sel = !empuja && t.id == vm.seleccionId
        return HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(t.titulo).font(.subheadline.weight(.semibold))
                    .foregroundStyle(sel ? Paleta.brand : .primary)
                Text(t.subtitulo).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if empuja {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 12)
        // La selección persistente es idioma de iPad, donde la lista y el
        // detalle conviven. En el teléfono la fila NAVEGA, y al volver se
        // quedaba pintada como si siguiera abierta —y en la bitácora de cultos
        // encima prometía algo que el menú "Acciones" niega a propósito: sus
        // tres acciones se apagan porque no hay culto delante—. Misma línea que
        // ya llevan Ingresos y Aportantes.
        .filaDeLista(seleccionada: sel, columna: !compacto)
    }

    // MARK: - Detalle en el teléfono

    /// **La barra va sin título.** Con el nombre del reporte puesto ahí, el
    /// sistema no encontraba sitio para la segunda cápsula y se llevaba la
    /// categoría al menú "···" — un filtro escondido detrás de tres puntos no
    /// dice qué se está viendo, que es justo para lo que está arriba. El
    /// nombre pasa a encabezar el contenido, como en el detalle de un
    /// movimiento.
    @ViewBuilder
    private func detalleCompacto(_ t: ReporteTipo) -> some View {
        if t.id == "presupuesto" {
            // P1 en solo lectura, con su propia barra (año, estado y Ver PDF).
            PresupuestoIOS(soloLectura: true)
        } else {
            contenido(t, titulo: t.titulo, empujado: true)
                .navigationTitle("")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { barraCompacta }
        }
    }

    /// **Todo arriba: el filtro y las dos acciones.** Estaban repartidos entre
    /// la barra (el periodo) y una barra inferior propia (PDF y compartir), con
    /// el saldo repetido en una cápsula que ya daba el chip "Saldo final".
    ///
    /// **El mes y la categoría comparten un único menú.** Con las dos cápsulas
    /// más las dos acciones no cabe nada, y son la misma pregunta —qué recorte
    /// del dato estoy viendo—, así que salen del mismo sitio en dos secciones.
    /// La etiqueta dice el mes, y añade la categoría solo cuando hay una
    /// puesta: un chip que dijera siempre "Todas las categorías" gastaría el
    /// ancho en decir que no filtra.
    ///
    /// Compartir y PDF van en un `ToolbarItemGroup`, que **funde las dos
    /// cápsulas en una**: las dos sacan el reporte de la pantalla.
    @ToolbarContentBuilder
    private var barraCompacta: some ToolbarContent {
        // El anual se filtra por AÑO y no admite categoría: enseñar ahí un
        // filtro que no hace nada es peor que no enseñarlo.
        if vm.seleccionId == "fondos" {
            if let r = reporteFondos {
                ToolbarItem(placement: .topBarTrailing) {
                    menuFondos { chipFiltro(r.periodo) }
                }
                ToolbarSpacer(.fixed, placement: .topBarTrailing)
                ToolbarItemGroup(placement: .topBarTrailing) {
                    accionCompartir(resumenFondos(r))
                    accionPDF
                }
            }
        } else if vm.esAnual {
            if vm.anual != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    menuAnio { chipFiltro(vm.anioSel) }
                }
                ToolbarSpacer(.fixed, placement: .topBarTrailing)
                ToolbarItemGroup(placement: .topBarTrailing) {
                    accionCompartir(vm.resumenAnual)
                    accionPDF
                }
            }
        } else if vm.estado != nil {
            ToolbarItem(placement: .topBarTrailing) {
                menuFiltros { chipFiltro(etiquetaFiltro) }
            }
            ToolbarSpacer(.fixed, placement: .topBarTrailing)
            ToolbarItemGroup(placement: .topBarTrailing) {
                accionCompartir(vm.resumenTexto)
                accionPDF
            }
        }
    }

    /// Mes y categoría en un solo menú, en dos secciones.
    private func menuFiltros<E: View>(@ViewBuilder etiqueta: () -> E) -> some View {
        Menu {
            Section(L.t("Periodo", "Period")) {
                ForEach(vm.periodos) { p in
                    Button { Task { await vm.seleccionarPeriodo(p.clave) } } label: {
                        if p.clave == vm.periodoSel { Label(p.etiqueta, systemImage: "checkmark") }
                        else { Text(p.etiqueta) }
                    }
                }
            }
            Section(L.t("Categoría", "Category")) {
                Button { Task { await vm.seleccionarCategoria(nil) } } label: {
                    if vm.categoriaSel == nil { Label(L.t("Todas", "All"), systemImage: "checkmark") }
                    else { Text(L.t("Todas", "All")) }
                }
                ForEach(vm.categorias, id: \.self) { c in
                    Button { Task { await vm.seleccionarCategoria(c) } } label: {
                        if c == vm.categoriaSel { Label(c, systemImage: "checkmark") } else { Text(c) }
                    }
                }
            }
        } label: { etiqueta() }
    }

    private var etiquetaFiltro: String {
        guard let c = vm.categoriaSel else { return vm.periodoEtiqueta }
        return "\(vm.periodoEtiqueta) · \(c)"
    }

    private func accionCompartir(_ texto: String) -> some View {
        ShareLink(item: texto) {
            Label(L.t("Compartir", "Share"), systemImage: "square.and.arrow.up")
        }
        // Sin `.buttonStyle(.glass)`: vive en el `toolbar`, donde la cápsula la
        // pone el sistema. Ver `chipFiltro`.
        .tint(Color.secondary)
    }

    private var accionPDF: some View {
        Button { mostrarPDF = true } label: {
            Label(L.t("Vista previa PDF", "PDF preview"), systemImage: "doc.text")
        }
        // Solo el icono: con la palabra al lado del mes y del compartir se sale
        // por el borde —se leía "F"—. Aquí no hace falta, al contrario que en
        // "Editar": estas dos son acciones hermanas, y el verde ya distingue
        // cuál es la principal.
        .labelStyle(.iconOnly)
        .tint(Paleta.brand)
    }

    /// Año: el filtro del reporte anual.
    private func menuAnio<E: View>(@ViewBuilder etiqueta: () -> E) -> some View {
        Menu {
            ForEach(vm.anios, id: \.self) { a in
                Button { Task { await vm.seleccionarAnio(a) } } label: {
                    if a == vm.anioSel { Label(a, systemImage: "checkmark") } else { Text(a) }
                }
            }
        } label: { etiqueta() }
    }

    // MARK: - Saldos por fondo (F8)

    /// Mes o año, y cuál: el periodo es el del resto de Reportes (F8 nota 1).
    private func menuFondos<E: View>(@ViewBuilder etiqueta: () -> E) -> some View {
        Menu {
            Picker(L.t("Periodo", "Period"), selection: $vm.fondosAnual) {
                Text(L.t("Mes", "Month")).tag(false)
                Text(L.t("Año", "Year")).tag(true)
            }
            if vm.fondosAnual {
                Section(L.t("Año", "Year")) {
                    ForEach(vm.anios, id: \.self) { a in
                        Button { Task { await vm.seleccionarAnio(a) } } label: {
                            if a == vm.anioSel { Label(a, systemImage: "checkmark") } else { Text(a) }
                        }
                    }
                }
            } else {
                Section(L.t("Mes", "Month")) {
                    ForEach(vm.periodos) { p in
                        Button { Task { await vm.seleccionarPeriodo(p.clave) } } label: {
                            if p.clave == vm.periodoSel { Label(p.etiqueta, systemImage: "checkmark") }
                            else { Text(p.etiqueta) }
                        }
                    }
                }
            }
        } label: { etiqueta() }
    }

    private func resumenFondos(_ r: ReporteFondos) -> String {
        ([L.t("Saldos por fondo — \(r.periodo)", "Fund balances — \(r.periodo)")]
         + r.saldos.map { "\($0.fondo?.nombre ?? fondos.general): \(Money.saldo($0.final)) \(Money.codigo)" }
         + [L.t("Saldo de tesorería: \(Money.saldo(r.final)) \(Money.codigo)",
                "Treasury balance: \(Money.saldo(r.final)) \(Money.codigo)")])
            .joined(separator: "\n")
    }

    private func pantallaFondos(_ r: ReporteFondos, titulo: String? = nil, empujado: Bool = false) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    if let titulo { Text(titulo).font(.title2.weight(.bold)) }
                    // El del año junta meses cerrados y abiertos: sin línea.
                    if !r.anual { LineaDelMes(periodo: vm.periodoSel) }
                }
                if !empujado {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 10) {
                            selectorReporte
                            menuFondos { chipFiltro(r.periodo) }.buttonStyle(.glass)
                            Spacer()
                            accionesFondos(r)
                        }
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 10) { selectorReporte; menuFondos { chipFiltro(r.periodo) }.buttonStyle(.glass); Spacer() }
                            HStack(spacing: 10) { Spacer(); accionesFondos(r) }
                        }
                    }
                }
                if r.pendientes > 0 {
                    HStack(spacing: Esp.hueco) {
                        Image(systemName: "exclamationmark.circle.fill").foregroundStyle(Paleta.Estado.pendiente.color)
                        Text(r.pendientes == 1
                             ? L.t("1 movimiento del periodo espera visto bueno y no está en estas cifras.",
                                   "1 transaction in the period is awaiting approval and isn't in these figures.")
                             : L.t("\(r.pendientes) movimientos del periodo esperan visto bueno y no están en estas cifras.",
                                   "\(r.pendientes) transactions in the period are awaiting approval and aren't in these figures."))
                            .font(.footnote)
                        Spacer()
                    }
                    .padding(Esp.chip)
                    .background(Paleta.avisoFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) { chipsFondos(r) }
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) { chipsFondos(r) }
                }
                tablaFondos(r)
                if !r.traspasos.isEmpty { traspasosDelPeriodo(r) }
            }
            .padding(compacto ? Esp.pantalla : Esp.panel)
        }
        .background(Color(.systemGroupedBackground))
        .scrollEdgeEffectStyle(.soft, for: .all)
        .sheet(isPresented: $mostrarPDF) { SaldosFondoPDFSheet(r: r) }
    }

    @ViewBuilder
    private func accionesFondos(_ r: ReporteFondos) -> some View {
        ShareLink(item: resumenFondos(r)) {
            Label(L.t("Compartir", "Share"), systemImage: "square.and.arrow.up")
        }
        .buttonStyle(.glass).tint(Color.secondary)
        Button { mostrarPDF = true } label: {
            Label(L.t("Vista previa PDF", "PDF preview"), systemImage: "doc.text").fontWeight(.semibold)
        }
        .buttonStyle(.glass).tint(Paleta.brand)
    }

    @ViewBuilder
    private func chipsFondos(_ r: ReporteFondos) -> some View {
        chipKPI(r.anual ? L.t("Al 1 de enero", "As of January 1") : L.t("Saldo anterior", "Previous balance"),
                r.anterior, Paleta.pizarra, delta: nil, invert: false, sufijo: "")
        chipKPI(L.t("Entradas", "In"), r.entradas, Paleta.brand, delta: nil, invert: false, sufijo: "")
        chipKPI(L.t("Salidas", "Out"), r.salidas, Paleta.negativo, delta: nil, invert: false, sufijo: "")
        chipKPI(L.t("Saldo de tesorería", "Treasury balance"), r.final, Paleta.placaTeal, delta: nil, invert: false,
                sufijo: "", nota: L.t("Igual al Estado financiero", "Same as the financial statement"))
    }

    /// Una fila por fondo: su saldo anterior, lo que entró y salió debajo, y
    /// el final; al pie, el «Saldo de tesorería». Las filas no se tocan: el
    /// reporte lo lee también la secretaria (F8 nota 5).
    private func tablaFondos(_ r: ReporteFondos) -> some View {
        VStack(spacing: 0) {
            ForEach(r.saldos) { s in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(s.fondo.map { $0.activo ? $0.nombre : L.t("\($0.nombre) (archivado)", "\($0.nombre) (archived)") }
                                 ?? fondos.general).font(.body.weight(.medium))
                            if let f = s.fondo { PastillaFondo(restringido: f.restringido) }
                        }
                        Text(L.t("Antes \(Money.saldo(s.anterior))", "Before \(Money.saldo(s.anterior))")
                             + (entroYSalio(s).isEmpty ? "" : " · " + entroYSalio(s)))
                            .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                    }
                    Spacer(minLength: 8)
                    Text(Money.saldo(s.final)).font(.body.weight(.semibold)).monospacedDigit()
                        .foregroundStyle(s.final < 0 ? Paleta.negativo : .primary)
                }
                .padding(.vertical, 10)
                Divider()
            }
            HStack {
                Text(L.t("Saldo de tesorería", "Treasury balance")).font(.body.weight(.bold))
                Spacer()
                Text(Money.saldo(r.final)).font(.body.weight(.bold)).monospacedDigit()
            }
            .padding(.vertical, 10)
        }
        .padding(.horizontal, Esp.tarjeta)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func traspasosDelPeriodo(_ r: ReporteFondos) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            TituloSeccion(texto: L.t("TRASPASOS DEL PERIODO", "TRANSFERS IN THE PERIOD"))
            VStack(spacing: 0) {
                ForEach(r.traspasos) { t in
                    HStack(spacing: 12) {
                        IconoTraspaso()
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(fondos.nombre(t.de)) → \(fondos.nombre(t.a))")
                            Text([Fechas.corta(t.fecha), t.motivo, fondos.folioActa(t.acta)].compactMap { $0 }
                                    .joined(separator: " · "))
                                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        Text(Money.fmt(t.monto)).font(.body.weight(.semibold)).monospacedDigit()
                    }
                    .padding(.vertical, 10)
                    if t.id != r.traspasos.last?.id { Divider() }
                }
            }
            .padding(.horizontal, Esp.tarjeta)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    // MARK: - Vista previa

    /// La columna derecha del iPad: el reporte que marque la selección.
    @ViewBuilder
    private var preview: some View {
        if vm.seleccionId == "cierre" { cierreEnHoja } else if let t = vm.seleccion { contenido(t) } else { EmptyView() }
    }

    /// C16a: el cierre es una hoja más, detrás del estado financiero. Solo sale
    /// si el mes elegido tiene cierre, y nunca para la secretaria.
    private var tiposConCierre: [ReporteTipo] {
        guard Permisos.vigentes(sesion).ve(.tesoreria), vm.seleccionId == "cierre" || candado.estado(claveMes) != nil else { return vm.tipos }
        let c = ReporteTipo(id: "cierre", titulo: L.t("Cierre de mes", "Month-end close"), subtitulo: candado.linea(claveMes)?.texto ?? "")
        return Array(vm.tipos.prefix(1)) + [c] + vm.tipos.dropFirst()
    }

    private var cierreEnHoja: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                LineaDelMes(periodo: claveMes)
                HStack(spacing: 10) {
                    selectorReporte
                    menuPeriodo { chipFiltro(vm.periodoEtiqueta) }.buttonStyle(.glass)
                    Spacer(minLength: 0)
                }
                CierreEnReportes(periodo: claveMes)
            }
            .padding(compacto ? Esp.pantalla : Esp.panel)
        }
        .background(Color(.systemGroupedBackground))
        .scrollEdgeEffectStyle(.soft, for: .all)
    }

    @ViewBuilder
    private func contenido(_ t: ReporteTipo, titulo: String? = nil,
                           empujado: Bool = false) -> some View {
        if t.id == "presupuesto" {
            // No depende de que haya movimientos: un presupuesto aprobado sin
            // nada gastado todavía se enseña igual.
            VStack(alignment: .leading, spacing: 0) {
                if !empujado { selectorReporte.padding(Esp.panel) }
                PresupuestoIOS(soloLectura: true, embebido: true)
            }
        } else if vm.sinDatos {
            // No es que el reporte esté vacío: es que no hay movimientos
            // aprobados con los que hacerlo.
            ContentUnavailableView(
                L.t("Todavía no hay nada que reportar", "Nothing to report yet"),
                systemImage: "chart.bar.doc.horizontal",
                description: Text(L.t("Los reportes salen de los movimientos aprobados. Captura ingresos y gastos, o dales el visto bueno en Por revisar.",
                                      "Reports are built from approved transactions. Record income and expenses, or approve them in To review.")))
        } else if t.id == "estado", let e = vm.estado {
            estadoFinanciero(e, titulo: titulo, empujado: empujado)
        } else if t.id == "anual", let a = vm.anual {
            reporteAnual(a, titulo: titulo, empujado: empujado)
        } else if t.id == "fondos", let r = reporteFondos {
            pantallaFondos(r, titulo: titulo, empujado: empujado)
        } else if vm.cargando {
            // **Aquí ponía "Próximamente · Este reporte llega en un próximo
            // slice".** Los tipos de reporte son dos, "estado" y "anual", y los
            // dos están hechos: a esta rama solo se llega mientras las cifras
            // se cargan, o cuando el año elegido no tiene ninguna. O sea que la
            // pantalla anunciaba una función que no falta, durante el segundo
            // en que lo único que pasaba era que estaba trabajando.
            ProgressView()
                .controlSize(.large)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            let cuando = t.id == "anual" ? vm.anioSel : vm.periodoEtiqueta
            VStack(alignment: .leading, spacing: 0) {
                // Sin la columna, el selector es la única salida: si el
                // reporte elegido no tiene cifras, hay que poder volver.
                if !empujado { selectorReporte.padding(Esp.panel) }
                ContentUnavailableView(
                    L.t("Sin datos para \(cuando)", "No data for \(cuando)"),
                    systemImage: "chart.bar.doc.horizontal",
                    description: Text(L.t("Elige otro periodo en el selector de arriba.",
                                          "Pick another period in the selector above.")))
            }
        }
    }

    private func estadoFinanciero(_ e: EstadoFinanciero, titulo: String? = nil,
                                  empujado: Bool = false) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    if let titulo {
                        Text(titulo).font(.title2.weight(.bold))
                    }
                    LineaDelMes(periodo: e.periodo.clave)
                }
                // **La tira de filtros solo cuando el reporte NO está
                // empujado.** En la columna de detalle del iPad se queda aquí:
                // la barra es de la pantalla entera y allí compartiría sitio
                // con la sidebar. Cuando el reporte se empuja —el teléfono, y
                // también un iPad con la columna estrecha— la pantalla ES el
                // reporte y sus controles suben a la barra, así que dibujar
                // también la tira los pone dos veces, y la segunda con "PDF
                // preview" partido en tres renglones.
                if !empujado { barraFiltros }
                HStack {
                    TituloSeccion(texto: L.t("RESUMEN EN PANTALLA", "ON-SCREEN SUMMARY"))
                    Spacer()
                    Text(L.t("No se incluye en el PDF", "Not included in the PDF")).font(.caption).foregroundStyle(.tertiary)
                }
                // D: el banco al día de hoy, sea cual sea el mes elegido: es
                // el estado de la cuenta, no una cifra del periodo.
                ForEach(Permisos.vigentes(sesion).veBanco ? bancoYLibros : []) { c in
                    TarjetaBancoYLibros(c: c, abrir: esTelefono ? nil : { lista in
                        nav?.bancoDestino = .init(lista: lista, cuentaId: c.cuenta.id)
                        nav?.seccion = "banco"
                        nav?.pestana = .tesoreria
                    })
                }
                chips(e)
                if e.pendientes > 0 { avisoPendientes(e) }
                tarjetas(e)
                tablaMensual(e)
                notaProvisional(e.periodo.clave)
            }
            .padding(compacto ? Esp.pantalla : Esp.panel)
        }
        .background(Color(.systemGroupedBackground))
        .scrollEdgeEffectStyle(.soft, for: .all)
        .sheet(isPresented: $mostrarPDF) { ReportePDFSheet(e: e) }
    }

    /// El pie de C16b.
    @ViewBuilder
    private func notaProvisional(_ clave: String) -> some View {
        if candado.linea(clave)?.cerrado == false {
            Text(L.t("«Provisional» sale a partir del primer cierre. El PDF lleva la misma línea bajo el título.",
                     "“Provisional” appears after the first close. The PDF carries the same line under the title."))
                .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    /// **Lo que el reporte deja fuera, dicho en el reporte.** Solo cuentan los
    /// movimientos aprobados; sin este aviso, la diferencia contra la pantalla
    /// de Ingresos —que sí enseña los pendientes— parece un error de la app.
    private func avisoPendientes(_ e: EstadoFinanciero) -> some View {
        HStack(spacing: Esp.hueco) {
            Image(systemName: "exclamationmark.circle.fill").foregroundStyle(Paleta.Estado.pendiente.color)
            Text(e.pendientes == 1
                 ? L.t("1 movimiento de este mes espera visto bueno y no está en estas cifras.",
                       "1 transaction this month is awaiting approval and isn't in these figures.")
                 : L.t("\(e.pendientes) movimientos de este mes esperan visto bueno y no están en estas cifras.",
                       "\(e.pendientes) transactions this month are awaiting approval and aren't in these figures."))
                .font(.footnote)
            Spacer()
        }
        .padding(Esp.chip)
        .background(Paleta.avisoFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    /// **Una fila si cabe, dos si no.** En la columna del iPad grande los
    /// cuatro controles caben de sobra; en una columna estrecha —el mini, la
    /// app a la mitad, el 13" en vertical— no, y el sistema no los baja solos:
    /// apretaba las cápsulas hasta partir "PDF preview" en dos renglones y
    /// recortar el mes a "Septembe…". Bajar las acciones a su propia fila deja
    /// las cuatro etiquetas enteras.
    private var barraFiltros: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                selectorReporte
                filtrosDelEstado
                Spacer()
                accionesDelEstado
            }
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) { selectorReporte; filtrosDelEstado; Spacer() }
                HStack(spacing: 10) { Spacer(); accionesDelEstado }
            }
            VStack(alignment: .leading, spacing: 10) {
                selectorReporte
                HStack(spacing: 10) { filtrosDelEstado; Spacer() }
                HStack(spacing: 10) { Spacer(); accionesDelEstado }
            }
        }
    }

    /// **Qué reporte, en la fila de filtros** (handoff 6, 4g). Dos cápsulas y
    /// no un menú: son dos, se ven las dos, y la elegida se distingue sin
    /// abrir nada. Misma receta que Pendientes/Depositados en Depósitos.
    private var selectorReporte: some View {
        GlassEffectContainer(spacing: Esp.hueco) {
            HStack(spacing: Esp.hueco) {
                ForEach(tiposConCierre) { t in chipReporte(t) }
            }
        }
        .fixedSize()
    }

    @ViewBuilder
    private func chipReporte(_ t: ReporteTipo) -> some View {
        if t.id == vm.seleccionId {
            Button { vm.seleccionId = t.id } label: { etiquetaReporte(t, activa: true) }
                .buttonStyle(.glassProminent)
                .tint(Paleta.brand)
                .accessibilityAddTraits(.isSelected)
        } else {
            Button { vm.seleccionId = t.id } label: { etiquetaReporte(t, activa: false) }
                .buttonStyle(.glass)
                .tint(Color.primary)
        }
    }

    private func etiquetaReporte(_ t: ReporteTipo, activa: Bool) -> some View {
        Text(t.titulo)
            .font(.subheadline.weight(activa ? .semibold : .regular))
            .lineLimit(1)
            .padding(.vertical, 5).padding(.horizontal, 4)
    }

    @ViewBuilder
    private var filtrosDelEstado: some View {
        // El cristal se pone aquí, no en el chip: en la barra lo pone el
        // sistema y ponerlo dos veces es lo que se veía como cápsula doble.
        menuPeriodo { chipFiltro(vm.periodoEtiqueta) }.buttonStyle(.glass)
        menuCategoria { chipFiltro(vm.categoriaEtiqueta) }.buttonStyle(.glass)
    }

    @ViewBuilder
    private var accionesDelEstado: some View {
        ShareLink(item: vm.resumenTexto) {
            Label(L.t("Compartir", "Share"), systemImage: "square.and.arrow.up")
        }
        .buttonStyle(.glass)
        .tint(Color.secondary)
        Button { mostrarPDF = true } label: {
            Label(L.t("Vista previa PDF", "PDF preview"), systemImage: "doc.text").fontWeight(.semibold)
        }
        .buttonStyle(.glass).tint(Paleta.brand)
    }

    /// Periodo: elige el mes; recarga las cifras de ese mes.
    private func menuPeriodo<E: View>(@ViewBuilder etiqueta: () -> E) -> some View {
        Menu {
            ForEach(vm.periodos) { p in
                Button { Task { await vm.seleccionarPeriodo(p.clave) } } label: {
                    if p.clave == vm.periodoSel { Label(p.etiqueta, systemImage: "checkmark") }
                    else { Text(p.etiqueta) }
                }
            }
        } label: { etiqueta() }
    }

    /// Categoría: acota la dona y el ingreso a una categoría (o todas).
    private func menuCategoria<E: View>(@ViewBuilder etiqueta: () -> E) -> some View {
        Menu {
            Button { Task { await vm.seleccionarCategoria(nil) } } label: {
                if vm.categoriaSel == nil { Label(L.t("Todas las categorías", "All categories"), systemImage: "checkmark") }
                else { Text(L.t("Todas las categorías", "All categories")) }
            }
            Divider()
            ForEach(vm.categorias, id: \.self) { c in
                Button { Task { await vm.seleccionarCategoria(c) } } label: {
                    if c == vm.categoriaSel { Label(c, systemImage: "checkmark") } else { Text(c) }
                }
            }
        } label: { etiqueta() }
    }

    /// **Solo el contenido: la cápsula la pone quien lo usa.**
    ///
    /// Se pintaba su propia cápsula con `Color(.tertiarySystemFill)`, opaca. En
    /// la BARRA eso era doblemente malo: el sistema ya pone una cápsula de
    /// cristal a un `Menu` de `toolbar`, así que salía un pastilla gris DENTRO
    /// de ella —lo vio Iván en el reporte anual y en el estado financiero— y
    /// además un relleno opaco dentro del cristal es justo lo que la regla
    /// prohíbe, porque no deja nada que refractar.
    ///
    /// En el cuerpo sí hace falta una cápsula, pero de cristal: se la pone el
    /// sitio de uso con `.buttonStyle(.glass)`, como con los demás controles
    /// que viven en los dos lados.
    private func chipFiltro(_ t: String) -> some View {
        HStack(spacing: 4) {
            Text(t).lineLimit(1)
            Image(systemName: "chevron.down").font(.caption2)
        }
        .font(.subheadline)
    }

    // MARK: - Chips KPI

    private func chips(_ e: EstadoFinanciero) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { chipsLista(e) }
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) { chipsLista(e) }
        }
    }

    /// **El cuarto chip es el saldo final, no el balance del mes pasado.** Era
    /// "Mes anterior", que repetía una cifra que la tabla ya da y dejaba fuera
    /// la única que responde "¿cuánto tiene la iglesia?".
    @ViewBuilder
    private func chipsLista(_ e: EstadoFinanciero) -> some View {
        chipKPI(L.t("Ingresos del mes", "Income this month"), e.ingresosMes, Paleta.brand,
                delta: e.deltaIngresos, invert: false, sufijo: L.t("vs mes anterior", "vs last month"))
        chipKPI(L.t("Gastos del mes", "Expenses this month"), e.gastosMes, Paleta.negativo,
                delta: e.deltaGastos, invert: true, sufijo: L.t("vs mes anterior", "vs last month"))
        chipKPI(L.t("Balance neto", "Net balance"), e.balanceNeto, Paleta.brand,
                delta: e.deltaBalance, invert: false, sufijo: L.t("vs mes anterior", "vs last month"))
        // El saldo final no compara con nada: su renglón es una leyenda que se
        // sostiene sola, y por eso va en `nota` y no en `sufijo`.
        chipKPI(L.t("Saldo final", "Ending balance"), e.saldoFinal, Paleta.morado,
                delta: nil, invert: false, sufijo: "",
                nota: L.t("con el saldo anterior", "including previous balance"))
    }

    /// **`sufijo` acompaña a la variación; `nota` se sostiene sola.** Eran el
    /// mismo parámetro, así que cuando no había con qué comparar —el mes
    /// anterior a cero, que es el primer mes de cualquier iglesia— el chip
    /// enseñaba "vs mes anterior" a secas, sin flecha y sin porcentaje: una
    /// preposición colgando debajo de una cifra.
    ///
    /// Sin variación el renglón se queda vacío pero **sigue ocupando su alto**,
    /// como el hueco de la etiqueta en las filas de Ingresos: si desapareciera,
    /// los cuatro chips de la rejilla dejarían de medir lo mismo y el que sí
    /// compara quedaría más alto que sus vecinos.
    private func chipKPI(_ titulo: String, _ monto: Centavos, _ color: Color,
                         delta: Double?, invert: Bool, sufijo: String,
                         nota: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(titulo).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            AmountText(cents: monto, size: 22)
            Group {
                if let delta {
                    DeltaBadge(pct: delta, sufijo: sufijo, invert: invert)
                } else if let nota {
                    Text(nota).foregroundStyle(.secondary)
                } else {
                    Text(" ").hidden()
                }
            }
            .font(.caption).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Esp.tarjeta)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(alignment: .top) { RoundedRectangle(cornerRadius: 2).fill(color).frame(height: 3).padding(.horizontal, Esp.chip) }
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color(.separator), lineWidth: 0.75))
    }

    // MARK: - Tarjetas

    private func tarjetas(_ e: EstadoFinanciero) -> some View {
        // Rejilla adaptable: cada tarjeta mínimo 260pt de ancho → 3 en 12.9",
        // 2 o 1 en 11". Evita que la dona y su leyenda queden aplastadas.
        //
        // **`alignment: .top`, o la fila se descuadra.** Sin él la rejilla
        // centra cada celda en el alto de su fila, y como las tarjetas no
        // miden lo mismo —"Saldo del periodo" 513 pt contra los 497 de la
        // dona— la de al lado empezaba ocho píxeles más abajo. Se ve como un
        // escalón entre dos tarjetas que deberían arrancar a la misma altura.
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 16, alignment: .top)],
                  spacing: 16) {
            tarjetaSaldo(e)
            CategoryDonutChart(categorias: e.composicion, mesCorto: e.composicionMesCorto)
            tarjetaGastos(e)
            if !e.depositos.isEmpty { tarjetaDepositos(e) }
        }
    }

    private func tarjetaSaldo(_ e: EstadoFinanciero) -> some View {
        Tarjeta {
            VStack(alignment: .leading, spacing: 8) {
                TituloSeccion(texto: L.t("SALDO DEL PERIODO", "PERIOD BALANCE"))
                AmountText(cents: e.balanceNeto, size: 26)
                Chart(e.saldoSerie) { m in
                    BarMark(x: .value("Mes", m.mes), y: .value("Saldo", m.monto))
                        // Un mes en negativo va en rojo, como su cifra de arriba.
                        .foregroundStyle(m.monto < 0
                                         ? Paleta.negativo.opacity(m.mes == e.saldoSerie.last?.mes ? 1 : 0.4)
                                         : m.mes == e.saldoSerie.last?.mes ? Paleta.brand : Paleta.brandMuted)
                        .cornerRadius(3)
                }
                .chartYAxis(.hidden).frame(height: 70)
            }
        }
    }

    /// **Gastos por categoría, con el porcentaje medido contra el INGRESO.**
    /// Sustituye a "gasto contra presupuesto", que enseñaba cuatro porcentajes
    /// fijos de un presupuesto que en Tamio no existe. El % contra el ingreso
    /// es el de la app web, y es el que informa: "mantenimiento fue el 12% de
    /// lo que entró" dice algo; "% de lo que gastamos" no dice nada nuevo.
    private func tarjetaGastos(_ e: EstadoFinanciero) -> some View {
        Tarjeta {
            VStack(alignment: .leading, spacing: 10) {
                TituloSeccion(texto: L.t("GASTOS POR CATEGORÍA", "EXPENSES BY CATEGORY"))
                AmountText(cents: e.gastoTotal, size: 26)
                if e.gastosPorCategoria.isEmpty {
                    Text(L.t("Sin gastos en el periodo", "No expenses this period"))
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                ForEach(e.gastosPorCategoria) { g in
                    HStack {
                        Text(g.nombre).font(.subheadline).lineLimit(1)
                        Spacer()
                        Text(Money.fmt(g.monto)).font(.subheadline).monospacedDigit()
                        Text(porcentaje(g.monto, de: e.ingresosMes))
                            .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                            .frame(width: 44, alignment: .trailing)
                    }
                }
            }
        }
    }

    /// Los depósitos del periodo. Van con su aclaración: son traspasos de caja
    /// a banco, no ingresos, así que su total puede superar lo ingresado en el
    /// mes sin que eso sea un descuadre.
    private func tarjetaDepositos(_ e: EstadoFinanciero) -> some View {
        Tarjeta {
            VStack(alignment: .leading, spacing: 10) {
                TituloSeccion(texto: L.t("DEPÓSITOS DEL PERIODO", "PERIOD DEPOSITS"))
                AmountText(cents: e.depositosTotal, size: 26)
                ForEach(e.depositos) { d in
                    HStack {
                        Text(d.cuenta).font(.subheadline).lineLimit(1)
                        Spacer()
                        Text(Money.fmt(d.monto)).font(.subheadline).monospacedDigit()
                    }
                }
                Text(L.t("No suman al saldo: mueven efectivo de la caja al banco.",
                         "Not added to the balance: they move cash from the box to the bank."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func porcentaje(_ parte: Centavos, de total: Centavos) -> String {
        guard total > 0 else { return "—" }
        return "\(Int((Double(parte) / Double(total) * 100).rounded()))%"
    }

    // MARK: - Reporte anual

    private func reporteAnual(_ a: ReporteAnual, titulo: String? = nil,
                              empujado: Bool = false) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let titulo { Text(titulo).font(.title2.weight(.bold)) }
                if !empujado { barraFiltrosAnual(a) }
                HStack {
                    TituloSeccion(texto: L.t("RESUMEN EN PANTALLA", "ON-SCREEN SUMMARY"))
                    Spacer()
                    Text(L.t("No se incluye en el PDF", "Not included in the PDF"))
                        .font(.caption).foregroundStyle(.tertiary)
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) { chipsAnual(a) }
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) { chipsAnual(a) }
                }
                if a.pendientes > 0 { avisoPendientesAnual(a) }
                // Ver `tarjetas`: `.top` para que las dos empiecen igual.
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 16, alignment: .top)],
                          spacing: 16) {
                    tablaCategorias(L.t("INGRESOS POR CATEGORÍA", "INCOME BY CATEGORY"),
                                    a.ingresosPorCategoria, total: a.totalIngresos)
                    // El % del gasto va contra el total de GASTOS y no contra
                    // el ingreso, al revés que en el mensual: aquí la pregunta
                    // es en qué se repartió el gasto del año. Es la regla de la
                    // app web.
                    tablaCategorias(L.t("GASTOS POR CATEGORÍA", "EXPENSES BY CATEGORY"),
                                    a.gastosPorCategoria, total: a.totalGastos)
                }
                tablaAnual(a)
            }
            .padding(compacto ? Esp.pantalla : Esp.panel)
        }
        .background(Color(.systemGroupedBackground))
        .scrollEdgeEffectStyle(.soft, for: .all)
        .sheet(isPresented: $mostrarPDF) { ReporteAnualPDFSheet(a: a) }
    }

    /// Ver `barraFiltros`: una fila si cabe, dos si no.
    private func barraFiltrosAnual(_ a: ReporteAnual) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                selectorReporte
                menuAnio { chipFiltro(vm.anioSel) }.buttonStyle(.glass)
                Spacer()
                accionesDelAnual
            }
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) { selectorReporte; menuAnio { chipFiltro(vm.anioSel) }.buttonStyle(.glass); Spacer() }
                HStack(spacing: 10) { Spacer(); accionesDelAnual }
            }
        }
    }

    @ViewBuilder
    private var accionesDelAnual: some View {
        ShareLink(item: vm.resumenAnual) {
            Label(L.t("Compartir", "Share"), systemImage: "square.and.arrow.up")
        }
        .buttonStyle(.glass).tint(Color.secondary)
        Button { mostrarPDF = true } label: {
            Label(L.t("Vista previa PDF", "PDF preview"), systemImage: "doc.text").fontWeight(.semibold)
        }
        .buttonStyle(.glass).tint(Paleta.brand)
    }

    @ViewBuilder
    private func chipsAnual(_ a: ReporteAnual) -> some View {
        // Los cuatro del anual no comparan con nada: sus renglones son
        // leyendas que se sostienen solas, así que van en `nota`.
        chipKPI(L.t("Ingresos del año", "Income for the year"), a.totalIngresos, Paleta.brand,
                delta: nil, invert: false, sufijo: "",
                nota: L.t("\(a.meses.count) meses con movimientos",
                          "\(a.meses.count) months with activity"))
        chipKPI(L.t("Gastos del año", "Expenses for the year"), a.totalGastos, Paleta.negativo,
                delta: nil, invert: false, sufijo: "",
                nota: L.t("Todo el año", "Whole year"))
        chipKPI(L.t("Balance del año", "Year balance"), a.balance, Paleta.brand,
                delta: nil, invert: false, sufijo: "",
                nota: L.t("Ingresos menos gastos", "Income less expenses"))
        chipKPI(L.t("Depositado", "Deposited"), a.depositosTotal, Paleta.morado,
                delta: nil, invert: false, sufijo: "",
                nota: L.t("No suma al balance", "Not part of the balance"))
    }

    private func avisoPendientesAnual(_ a: ReporteAnual) -> some View {
        HStack(spacing: Esp.hueco) {
            Image(systemName: "exclamationmark.circle.fill").foregroundStyle(Paleta.Estado.pendiente.color)
            Text(a.pendientes == 1
                 ? L.t("1 movimiento del año espera visto bueno y no está en estas cifras.",
                       "1 transaction this year is awaiting approval and isn't in these figures.")
                 : L.t("\(a.pendientes) movimientos del año esperan visto bueno y no están en estas cifras.",
                       "\(a.pendientes) transactions this year are awaiting approval and aren't in these figures."))
                .font(.footnote)
            Spacer()
        }
        .padding(Esp.chip)
        .background(Paleta.avisoFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func tablaCategorias(_ titulo: String, _ filas: [CategoriaMonto], total: Centavos) -> some View {
        // Aquí las filas SON el total —ingresos contra el ingreso del año,
        // gastos contra el gasto del año— así que el porcentaje se reparte y
        // la columna suma 100. No es el caso de `tarjetaGastos`, que mide el
        // gasto del mes contra el ingreso del mes a propósito.
        let repartidos = Money.reparto(filas.map(\.monto), total: total)
        return Tarjeta {
            VStack(alignment: .leading, spacing: 10) {
                TituloSeccion(texto: titulo)
                AmountText(cents: total, size: 26)
                if filas.isEmpty {
                    Text(L.t("Sin movimientos en el año", "No activity this year"))
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                ForEach(Array(filas.enumerated()), id: \.element.id) { i, c in
                    HStack {
                        Text(c.nombre).font(.subheadline).lineLimit(1)
                        Spacer()
                        Text(Money.fmt(c.monto)).font(.subheadline).monospacedDigit()
                        Text(total > 0 ? "\(repartidos[i])%" : "—")
                            .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                            .frame(width: 44, alignment: .trailing)
                    }
                }
            }
        }
    }

    private func tablaAnual(_ a: ReporteAnual) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            TituloSeccion(texto: L.t("RESUMEN POR MES", "SUMMARY BY MONTH"))
            Tarjeta {
                // Misma regla que la tabla del estado financiero: la elige el
                // ancho. Aquí sin variación que ceder, así que lo que cede es
                // el ancho de las cifras. Sin esto, en una columna estrecha el
                // nombre del mes se quedaba sin sitio y salía en vertical, una
                // letra por renglón: "M / O / N / T / H".
                ViewThatFits(in: .horizontal) {
                    filasAnual(a, ancho: 112, pequena: false)
                    filasAnual(a, ancho: 74, pequena: true)
                }
            }
        }
    }

    private func filasAnual(_ a: ReporteAnual, ancho: CGFloat, pequena: Bool) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Text(L.t("MES", "MONTH")).frame(maxWidth: .infinity, alignment: .leading)
                Text(L.t("INGRESOS", "INCOME")).frame(width: ancho, alignment: .trailing)
                Text(L.t("GASTOS", "EXPENSES")).frame(width: ancho, alignment: .trailing)
                Text(L.t("BALANCE", "BALANCE")).frame(width: ancho, alignment: .trailing)
            }
            .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            .padding(.vertical, 8)
            Divider()
            ForEach(a.meses) { f in
                HStack(spacing: 6) {
                    Text(f.mes).lineLimit(1).minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(Money.fmt(f.ingresos)).foregroundStyle(Paleta.brand).celdaDinero(ancho)
                    Text(Money.fmt(f.gastos)).foregroundStyle(Paleta.negativo).celdaDinero(ancho)
                    Text(Money.saldo(f.balance)).fontWeight(.semibold).celdaDinero(ancho)
                }
                .font(pequena ? .caption : .subheadline).monospacedDigit()
                .padding(.vertical, 9)
                Divider()
            }
            // El total del año cierra la tabla: es la fila por la que
            // existe el documento.
            HStack(spacing: 6) {
                Text(L.t("Total \(a.anio)", "Total \(a.anio)")).fontWeight(.semibold)
                    .lineLimit(1).minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(Money.fmt(a.totalIngresos)).foregroundStyle(Paleta.brand).celdaDinero(ancho)
                Text(Money.fmt(a.totalGastos)).foregroundStyle(Paleta.negativo).celdaDinero(ancho)
                Text(Money.saldo(a.balance)).fontWeight(.semibold).celdaDinero(ancho)
            }
            .font(pequena ? .caption.weight(.semibold) : .subheadline.weight(.semibold)).monospacedDigit()
            .padding(.vertical, 9)
            .background(Paleta.brandFill)
        }
    }

    // MARK: - Tabla mensual

    private func tablaMensual(_ e: EstadoFinanciero) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            TituloSeccion(texto: L.t("RESUMEN MENSUAL", "MONTHLY SUMMARY"))
            Tarjeta {
                // **La tabla se elige por lo que CABE, no por la clase de
                // tamaño.** Con `compacto` mandaba, un iPad con la columna
                // estrecha —el mini, la app a la mitad, el 13" en vertical con
                // la sidebar— pedía las cinco columnas anchas: 560 pt mínimos
                // en 453, así que la tabla se salía por la derecha, sin scroll
                // y arrastrando con ella al resto del reporte.
                //
                // Las tres versiones son las mismas columnas cediendo por
                // orden de lo que menos se echa de menos: primero la variación
                // —es lo único que se deduce mirando dos filas—, y después el
                // ancho de las cifras con la letra pequeña.
                ViewThatFits(in: .horizontal) {
                    filasMensual(e, ancho: 112, variacion: true, pequena: false)
                    filasMensual(e, ancho: 112, variacion: false, pequena: false)
                    filasMensual(e, ancho: 74, variacion: false, pequena: true)
                }
            }
        }
    }

    private func filasMensual(_ e: EstadoFinanciero, ancho: CGFloat,
                              variacion: Bool, pequena: Bool) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Text(L.t("MES", "MONTH")).frame(maxWidth: .infinity, alignment: .leading)
                Text(L.t("INGRESOS", "INCOME")).frame(width: ancho, alignment: .trailing)
                Text(L.t("GASTOS", "EXPENSES")).frame(width: ancho, alignment: .trailing)
                Text(L.t("BALANCE", "BALANCE")).frame(width: ancho, alignment: .trailing)
                if variacion { Text("").frame(width: anchoVariacion, alignment: .trailing) }
            }
            .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            .padding(.vertical, 8)
            Divider()
            ForEach(e.mensual) { f in
                // El mes destacado es el que se está viendo, no el
                // último de la tabla: con el filtro puesto en junio, la
                // fila resaltada tiene que ser junio.
                let esActual = f.clave == e.periodo.clave
                HStack(spacing: 6) {
                    Text(f.mes).fontWeight(esActual ? .semibold : .regular)
                        .lineLimit(1).minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(Money.fmt(f.ingresos)).foregroundStyle(Paleta.brand).celdaDinero(ancho)
                    Text(Money.fmt(f.gastos)).foregroundStyle(Paleta.negativo).celdaDinero(ancho)
                    Text(Money.saldo(f.balance)).fontWeight(.semibold).celdaDinero(ancho)
                    if variacion {
                        Group { if let d = f.delta { DeltaBadge(pct: d).fixedSize() } else { Text("") } }
                            .frame(width: anchoVariacion, alignment: .trailing)
                    }
                }
                .font(pequena ? .caption : .subheadline).monospacedDigit()
                .padding(.vertical, 9)
                .background(esActual ? Paleta.brandFill : .clear)
                if f.id != e.mensual.last?.id { Divider() }
            }
        }
    }

    /// **112 pt es una medida, no un gusto.** `$9,999,999.99` —el importe más
    /// largo que la tabla puede tener que escribir— mide 110.2 pt a
    /// `.subheadline` en seminegrita, que es como va la columna de balance.
    /// Con 92 agosto salía partido en dos renglones: `$2,640,685.` sobre `50`.
    /// Los 74 de la versión estrecha van con la letra pequeña, y es lo que
    /// caben las cuatro columnas en el ancho del teléfono.
    ///
    /// Quién usa cuál lo decide el `ViewThatFits` de cada tabla, no la clase de
    /// tamaño: la misma pantalla se dibuja en la columna de un iPad y a
    /// pantalla completa en un teléfono.

    /// La columna de variación. "▲3459.4%" mide 75.2 pt a `.subheadline`, y
    /// con los 52 anteriores se rompía en tres líneas.
    private let anchoVariacion: CGFloat = 80
}

private extension View {
    /// Una celda de dinero de las tablas de resumen: ancho fijo, alineada a la
    /// derecha y **en una sola línea**.
    ///
    /// Solo el nombre del mes llevaba `lineLimit`, así que las cuatro celdas de
    /// dinero se partían en dos renglones en cuanto el importe pasaba del
    /// millón: agosto salía como `$2,640,685.` sobre `50`. El ancho da de sobra
    /// para el importe más largo posible; el `minimumScaleFactor` es el seguro
    /// por si alguien sube el tamaño de letra del sistema.
    func celdaDinero(_ ancho: CGFloat) -> some View {
        lineLimit(1)
            .minimumScaleFactor(0.75)
            .frame(width: ancho, alignment: .trailing)
    }
}

// MARK: - El estante de Reportes del iPhone: las piezas

/// Una hoja del estante (diseño «C · Paper shelf, native iOS»).
struct HojaEstante: Identifiable {
    let id: String
    let dibujo: DibujoHoja
    let titulo: String
    let sub: String
    let tono: TonoHoja
}

/// El fondo de la tarjeta y el gris de su subtítulo, en claro y en oscuro,
/// tal como vienen en el dibujo. Los subtítulos están medidos en el diseño
/// por encima de 4.5:1 sobre su fondo.
enum TonoHoja {
    case verde, morado, azul, teal, gris

    var fondo: Color {
        switch self {
        case .verde:  return Color.dinamico(claro: 0xE7F1EC, oscuro: 0x10291C)
        case .morado: return Color.dinamico(claro: 0xF0EBFD, oscuro: 0x221A3B)
        case .azul:   return Color.dinamico(claro: 0xE8EFFD, oscuro: 0x122340)
        case .teal:   return Color.dinamico(claro: 0xE3F3F1, oscuro: 0x0E2A28)
        case .gris:   return Color(.secondarySystemGroupedBackground)
        }
    }

    var subtexto: Color {
        switch self {
        case .verde:  return Color.dinamico(claro: 0x555B57, oscuro: 0xA3B3A9)
        case .morado: return Color.dinamico(claro: 0x57525F, oscuro: 0xB1A9C6)
        case .azul:   return Color.dinamico(claro: 0x525867, oscuro: 0xA7B2C6)
        case .teal:   return Color.dinamico(claro: 0x4F5C5A, oscuro: 0xA1BDB9)
        case .gris:   return Color(.secondaryLabel)
        }
    }
}

/// Lo que se dibuja en la hoja. Las de papel llevan las cifras reales donde
/// las hay: los doce meses del anual, las categorías del presupuesto y el
/// reparto de los fondos.
enum DibujoHoja {
    case estado
    case anual([Double])
    case presupuesto([MiniHojaReporte.Barra])
    case fondos([Double])
    /// El cierre firmado: unas cifras y sus dos firmas al pie (C16a).
    case cierre
    /// Una hoja sin cifras: la iglesia aún no tiene nada aprobado.
    case blanco
    case presupuestoNuevo
    case presupuestoNinguno
    case quickbooks(lleno: Bool)

    var esPapel: Bool {
        switch self {
        case .estado, .anual, .presupuesto, .fondos, .cierre, .blanco: return true
        default: return false
        }
    }
}

/// **La hoja en pequeño, a 110 × 142 pt**; quien la usa la escala. Es un
/// dibujo, no la página del PDF: a este tamaño la página real es ruido. La
/// página de verdad sale al mantener pulsado.
///
/// El papel es blanco también en oscuro, como en el dibujo: es papel.
struct MiniHojaReporte: View {
    struct Barra { let valor: Double; let sePaso: Bool }

    let dibujo: DibujoHoja
    /// El rótulo dentro de la hoja punteada; en la hoja ancha no cabe.
    var rotulo = true
    var textoNuevo = ""
    var textoNinguno = ""
    @Environment(\.colorScheme) private var esquema

    private var oscuro: Bool { esquema == .dark }
    private let gris = Color(hex: 0xD1D1D6)
    private let tinta = Color(hex: 0x1C1C1E)

    var body: some View {
        Group {
            switch dibujo {
            case .presupuestoNuevo: punteada(nueva: true)
            case .presupuestoNinguno: punteada(nueva: false)
            case .quickbooks(let lleno): pila(lleno: lleno)
            default: papel
            }
        }
        .frame(width: 110, height: 142)
        .accessibilityHidden(true)
    }

    // MARK: Papel

    private var papel: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 4) {
                RoundedRectangle(cornerRadius: 2).fill(acento).frame(width: 9, height: 9)
                raya(36, Color(hex: 0xC7C7CC))
            }
            raya(60, tinta, alto: 4).padding(.bottom, 2)
            contenidoPapel
        }
        .padding(.horizontal, 8).padding(.vertical, 9)
        .frame(width: 110, height: 142, alignment: .topLeading)
        .background(.white, in: RoundedRectangle(cornerRadius: 5))
        .overlay {
            if !oscuro {
                RoundedRectangle(cornerRadius: 5).strokeBorder(.black.opacity(0.10), lineWidth: 0.5)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 5))
        .shadow(color: oscuro ? .black.opacity(0.55) : sombra, radius: oscuro ? 8 : 7, y: oscuro ? 6 : 5)
    }

    private var acento: Color {
        switch dibujo {
        case .anual: return Color(hex: 0x7C3AED)
        case .presupuesto: return Color(hex: 0x2563EB)
        case .fondos: return Color(hex: 0x0F766E)
        default: return Color(hex: 0x136E44)
        }
    }

    private var sombra: Color {
        switch dibujo {
        case .anual: return Color(hex: 0x7C3AED).opacity(0.18)
        case .estado: return Color(hex: 0x136E44).opacity(0.18)
        default: return .black.opacity(0.12)
        }
    }

    @ViewBuilder
    private var contenidoPapel: some View {
        switch dibujo {
        case .estado:
            VStack(alignment: .leading, spacing: 5) {
                Grid(horizontalSpacing: 4, verticalSpacing: 4) {
                    GridRow { bloque(0xE3F1E8); bloque(0xFBE4E4) }
                    GridRow { bloque(0xE3F1E8); bloque(0xEFE7FD) }
                }
                ForEach([50.0, 38, 56, 32, 44], id: \.self) { w in
                    HStack { raya(w, gris); Spacer(minLength: 0); raya(16, gris) }
                }
                Spacer(minLength: 0)
                HStack { raya(36, Color(hex: 0x8E8E93), alto: 1); Spacer(minLength: 0); raya(36, Color(hex: 0x8E8E93), alto: 1) }
            }
        case .anual(let meses):
            let tope = meses.max() ?? 0
            VStack(alignment: .leading, spacing: 4) {
                ForEach(0..<12, id: \.self) { i in
                    let v = i < meses.count ? meses[i] : 0
                    HStack(spacing: 4) {
                        raya(13, gris)
                        pista(v, color: v > 0 && v == tope ? Color(hex: 0x7C3AED) : Color(hex: 0xC4B5FD),
                              fondo: Color(hex: 0xF2F2F7), alto: 4)
                    }
                }
            }
        case .presupuesto(let barras):
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Array(barras.enumerated()), id: \.offset) { i, b in
                    VStack(alignment: .leading, spacing: 2) {
                        raya([34.0, 26, 40, 30, 22, 36][i % 6], gris)
                        pista(b.valor, color: Color(hex: b.sePaso ? 0xE5484D : 0x2563EB),
                              fondo: Color(hex: 0xE8EEFB), alto: 5)
                    }
                    .padding(.bottom, 2)
                }
            }
        case .fondos(let partes):
            let tonos: [UInt32] = [0x0F766E, 0x14B8A6, 0x5EEAD4, 0x99F6E4]
            let p = partes.isEmpty ? [1.0] : partes
            VStack(alignment: .leading, spacing: 0) {
                GeometryReader { g in
                    HStack(spacing: 1) {
                        ForEach(Array(p.enumerated()), id: \.offset) { i, f in
                            Rectangle().fill(Color(hex: tonos[i % 4]))
                                .frame(width: max(2, (g.size.width - CGFloat(p.count - 1)) * f))
                        }
                    }
                }
                .frame(height: 10)
                .clipShape(RoundedRectangle(cornerRadius: 3))
                .padding(.bottom, 4)
                ForEach(0..<max(1, min(p.count, 4)), id: \.self) { i in
                    HStack(spacing: 4) {
                        Circle().fill(Color(hex: tonos[i % 4])).frame(width: 6, height: 6)
                        raya([44.0, 34, 50, 28][i], gris)
                        Spacer(minLength: 0)
                        raya(18, Color(hex: 0x8E8E93))
                    }
                    .padding(.vertical, 2)
                }
                Spacer(minLength: 0)
                Rectangle().fill(Color(hex: 0xE5E5EA)).frame(height: 1).padding(.bottom, 4)
                HStack { raya(24, tinta); Spacer(minLength: 0); raya(22, tinta) }
            }
        case .cierre:
            VStack(alignment: .leading, spacing: 6) {
                ForEach([80.0, 80, 58], id: \.self) { raya($0, gris) }
                Spacer(minLength: 0)
                HStack { raya(38, tinta, alto: 1); Spacer(minLength: 0); raya(38, tinta, alto: 1) }.padding(.bottom, 14)
            }
        default:
            Spacer(minLength: 0)
        }
    }

    private func raya(_ ancho: CGFloat, _ color: Color, alto: CGFloat = 3) -> some View {
        RoundedRectangle(cornerRadius: 1).fill(color).frame(width: ancho, height: alto)
    }

    private func bloque(_ hex: UInt32) -> some View {
        RoundedRectangle(cornerRadius: 2).fill(Color(hex: hex)).frame(height: 14)
    }

    private func pista(_ v: Double, color: Color, fondo: Color, alto: CGFloat) -> some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(fondo)
                Capsule().fill(color).frame(width: g.size.width * max(0, min(v, 1)))
            }
        }
        .frame(height: alto)
    }

    // MARK: Presupuesto sin aprobar

    private func punteada(nueva: Bool) -> some View {
        let linea = nueva ? Color.dinamico(claro: 0x6B93F0, oscuro: 0x4C8DFF)
                          : Color.dinamico(claro: 0xAEAEB2, oscuro: 0x636366)
        return VStack(spacing: nueva ? 8 : 6) {
            if nueva {
                Image(systemName: "plus")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(Color.dinamico(claro: 0xFFFFFF, oscuro: 0x06122B))
                    .frame(width: 38, height: 38)
                    .background(Color.dinamico(claro: 0x2563EB, oscuro: 0x4C8DFF), in: Circle())
            } else {
                Image(systemName: "gauge.with.dots.needle.33percent")
                    .font(.system(size: 24))
                    .foregroundStyle(.secondary)
            }
            if rotulo {
                Text(nueva ? textoNuevo : textoNinguno)
                    .font(.system(size: 13, weight: nueva ? .semibold : .regular))
                    .foregroundStyle(nueva ? Color.dinamico(claro: 0x1D4ED8, oscuro: 0x8AB0FF) : .secondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2).minimumScaleFactor(0.7)
                    .padding(.horizontal, 6)
            }
        }
        .frame(width: 110, height: 142)
        .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(linea, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])))
    }

    // MARK: QuickBooks

    private func pila(lleno: Bool) -> some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 5)
                .fill(Color.dinamico(claro: 0xF2F2F7, oscuro: 0x3A3A3C))
                .overlay { if !oscuro { RoundedRectangle(cornerRadius: 5).strokeBorder(.black.opacity(0.10), lineWidth: 0.5) } }
                .frame(width: 96, height: 126)
                .offset(x: 11, y: 2)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: 3), spacing: 3) {
                ForEach(0..<30, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 1)
                        .fill(celda(i, lleno: lleno))
                        .frame(height: 8)
                }
            }
            .padding(8)
            .frame(width: 96, height: 126, alignment: .top)
            .background(.white, in: RoundedRectangle(cornerRadius: 5))
            .overlay { if !oscuro { RoundedRectangle(cornerRadius: 5).strokeBorder(.black.opacity(0.10), lineWidth: 0.5) } }
            .shadow(color: .black.opacity(oscuro ? 0.55 : 0.12), radius: oscuro ? 8 : 7, y: oscuro ? 6 : 5)
            .offset(x: 4, y: 10)
            if lleno {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.dinamico(claro: 0xFFFFFF, oscuro: 0x04160C))
                    .frame(width: 34, height: 34)
                    .background(Color.dinamico(claro: 0x136E44, oscuro: 0x2FBF71), in: Circle())
                    .shadow(color: .black.opacity(0.25), radius: 4, y: 3)
                    .offset(x: 76, y: 108)
            }
        }
        .frame(width: 110, height: 142, alignment: .topLeading)
    }

    private func celda(_ i: Int, lleno: Bool) -> Color {
        if lleno { return Color(hex: i < 3 ? 0x9CCFB1 : (i % 3 == 2 ? 0xD1D1D6 : 0xE5E5EA)) }
        return i < 3 ? Color(hex: 0xD9EADF) : .clear
    }
}
