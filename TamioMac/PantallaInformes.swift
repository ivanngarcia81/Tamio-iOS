import SwiftUI
import Charts

/// **Informes de membresía, según el handoff definitivo.**
///
/// La primera versión de esta pantalla se hizo SIN diseño —el handoff anterior
/// no la dibujaba—, así que se le aplicó el patrón de Reportes: una hoja de
/// papel a la derecha. El handoff nuevo la especifica y es otra cosa: cuatro
/// pestañas, selector de periodo, barras y tarjetas que filtran.
///
/// Encaja con `InformesMembresiaViewModel` sin forzar nada, porque el
/// ViewModel estaba escrito para exactamente esto: `TarjetaPadron` son las
/// ocho tarjetas, `resumen` trae los repartos y los traslados, y `alertas` ya
/// viene con su tipo.
struct PantallaInformes: View {
    let vm: InformesMembresiaViewModel
    @Environment(EstadoVentana.self) private var estado

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                cabecera
                // Bajo el selector, solo con "Rango": con otro periodo las
                // dos fechas no significan nada y ocuparían sitio para nada.
                if vm.periodoTipo == .rango { bandaDeRango }
                switch vm.informeSeleccionado {
                case 1:  pestanaMiembros
                case 2:  pestanaAsistencia
                case 3:  pestanaSeguimiento
                default: pestanaGeneral
                }
            }
            .padding(.horizontal, 22)
            .padding(.top, 16)
            .padding(.bottom, 30)
        }
        .background(Color.suelo)
        // Con cada cambio de periodo: la asistencia se cuenta del periodo.
        .task(id: vm.periodo) { await vm.cargarPadron() }
    }

    // MARK: - Pestañas y periodo

    /// **En una fila si cabe, en dos si no.** Las pestañas, el periodo y el
    /// botón en una sola fila pedían 1090 pt de ventana con el inspector
    /// CERRADO —media pantalla de una MacBook de 14" son 900—, y antes de
    /// llegar ahí el botón ya se encogía a "…": cabía rompiéndose. Medido el
    /// 23-sep. En dos filas, el periodo y el CSV bajan debajo de las pestañas
    /// y la pantalla cabe entera.
    private var cabecera: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                pestanas
                Spacer(minLength: 0)
                selectorDePeriodo
                botonCSV
            }
            VStack(alignment: .leading, spacing: 10) {
                pestanas
                HStack(spacing: 12) {
                    selectorDePeriodo
                    Spacer(minLength: 0)
                    botonCSV
                }
            }
        }
    }

    /// **Los meses con su inicial cuando no caben enteros.** A media pantalla
    /// el panel de altas deja unos 20 pt por mes y Charts cortaba cada nombre
    /// en "F…", "S…": doce puntos suspensivos no dicen ningún mes. La inicial
    /// sí, porque el orden de enero a diciembre ya se sabe; es lo que hace el
    /// calendario de macOS. 30 pt por mes es lo que pide "May" o "Sep" a 11 pt.
    @AxisContentBuilder
    private func ejeDeMeses(ancho: CGFloat, cuantos: Int) -> some AxisContent {
        let apretado = cuantos > 0 && ancho / CGFloat(cuantos) < 30
        AxisMarks { v in
            AxisGridLine()
            AxisValueLabel {
                if let mes = v.as(String.self) {
                    Text(apretado ? String(mes.prefix(1)) : mes)
                }
            }
        }
    }

    private var pestanas: some View {
        Picker("", selection: Binding(
            get: { vm.informeSeleccionado },
            set: { vm.informeSeleccionado = $0 }
        )) {
            Text(L.t("General", "General")).tag(0)
            Text(L.t("Miembros", "Members")).tag(1)
            Text(L.t("Asistencia", "Attendance")).tag(2)
            Text(L.t("Seguimiento", "Follow-up")).tag(3)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
    }

    // El periodo: los cinco de `PeriodoInforme`, en un menú que dice el que
    // está puesto («Año 2026 ▾», 8j).
    private var selectorDePeriodo: some View {
        Menu {
            Picker("", selection: Binding(
                get: { vm.periodoTipo },
                set: { vm.periodoTipo = $0 }
            )) {
                ForEach(PeriodoInforme.allCases, id: \.self) { p in
                    Text(p.etiqueta).tag(p)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            Text(vm.etiquetaPeriodo)
        }
        .fixedSize()
    }

    // **El mismo CSV que el iPhone**, `csvExportString` del ViewModel: dos
    // exportadores del mismo informe acabarían diciendo cosas distintas en
    // cuanto uno ganara una sección. Cambia el gesto, no el archivo: aquí se
    // guarda donde uno diga, como en Configuración.
    //
    // `fixedSize` para que nunca se encoja a "…": sin él, `ViewThatFits` daba
    // por buena la fila única con el botón ya roto.
    private var botonCSV: some View {
        Button(L.t("Exportar CSV…", "Export CSV…")) { exportarCSV() }
            .fixedSize()
    }

    // MARK: - El rango

    /// **La banda Desde/Hasta del periodo "Rango".** Antes el selector ofrecía
    /// "Rango" y nadie en el Mac escribía `rangoDesde` ni `rangoHasta`, así que
    /// elegirlo dejaba el informe clavado en «del mes pasado a hoy» sin forma de
    /// cambiarlo: una opción que no se podía usar.
    ///
    /// Cada fecha limita a la otra —el `in:` de los dos selectores, igual que
    /// en el iPhone—, y por eso el rango no puede quedar al revés: no hay que
    /// avisar de un error que no se puede cometer.
    private var bandaDeRango: some View {
        HStack(spacing: 10) {
            Text(L.t("RANGO", "RANGE"))
                .font(.sistema(size: 11, weight: .bold)).kerning(0.5)
                .foregroundStyle(.secondary)
            Text(L.t("Desde", "From")).font(.sistema(size: 12))
            DatePicker("", selection: Binding(
                get: { vm.rangoDesde },
                set: { vm.rangoDesde = $0 }
            ), in: ...vm.rangoHasta, displayedComponents: .date)
                .labelsHidden()
                .datePickerStyle(.field)
                .environment(\.locale, L.locale)  // si no, el formato del sistema
                .fixedSize()
            Text(L.t("Hasta", "To")).font(.sistema(size: 12))
            DatePicker("", selection: Binding(
                get: { vm.rangoHasta },
                set: { vm.rangoHasta = $0 }
            ), in: vm.rangoDesde..., displayedComponents: .date)
                .labelsHidden()
                .datePickerStyle(.field)
                .environment(\.locale, L.locale)  // si no, el formato del sistema
                .fixedSize()
            Spacer(minLength: 8)
            Text(L.t("Cada fecha limita a la otra, así que el rango nunca puede quedar al revés.",
                     "Each date clamps the other, so the range can never run backwards."))
                .font(.sistema(size: 11.5))
                .foregroundStyle(.tertiary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 12)
    }

    // MARK: - Exportar

    /// Se escribe a un temporal y se copia encima del destino elegido, que es
    /// lo que ya hace Configuración con sus CSV. El nombre lleva el periodo
    /// para que dos exportaciones no se pisen en Descargas.
    private func exportarCSV() {
        let periodo = vm.etiquetaPeriodo
            .replacingOccurrences(of: " ", with: "-")
            .replacingOccurrences(of: "/", with: "-")
        let nombre = L.t("Membresia", "Membership") + "-\(periodo).csv"
        let origen = FileManager.default.temporaryDirectory.appendingPathComponent(nombre)
        guard (try? vm.csvExportString.write(to: origen, atomically: true, encoding: .utf8)) != nil
        else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = nombre
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let destino = panel.url else { return }
        try? FileManager.default.removeItem(at: destino)
        try? FileManager.default.copyItem(at: origen, to: destino)
    }

    // MARK: - General

    @ViewBuilder
    private var pestanaGeneral: some View {
        let r = vm.resumen
        let nuevos = vm.cuenta(.nuevos)
        let incompletos = r.expedienteIncompleto
        let vivos = r.expedienteCompleto + incompletos
        VStack(alignment: .leading, spacing: 12) {
            // Los cuatro totales del 8j.
            FranjaKPIMac(kpis: [
                KPIMac(rotulo: L.t("En el registro", "On the roll"), valor: "\(r.totalMiembros)",
                       detalle: L.t("personas", "people")),
                KPIMac(rotulo: L.t("Activos", "Active"), valor: "\(vm.cuenta(.activos))", color: Paleta.brand),
                KPIMac(rotulo: vm.periodoTipo == .anio
                           ? L.t("Nuevos en \(String(vm.añoSeleccionado))", "New in \(String(vm.añoSeleccionado))")
                           : L.t("Nuevos · \(r.periodo)", "New · \(r.periodo)"),
                       valor: "\(nuevos)",
                       detalle: mesUnico(r.altasPorMes).map { L.t("Todos en \($0)", "All in \($0)") }),
                KPIMac(rotulo: L.t("Expedientes incompletos", "Incomplete files"), valor: "\(incompletos)",
                       color: incompletos > 0 ? Paleta.aviso : .primary),
            ])

            filaDePaneles {
                panel(L.t("POR ESTADO", "BY STATUS"), estira: true) {
                    if r.porEstado.isEmpty { vacio } else {
                        barras(r.porEstado, total: r.totalMiembros, tinta: nil)
                    }
                }
                panel(L.t("POR MINISTERIO", "BY MINISTRY"), estira: true,
                      cola: L.t("\(conMinisterio) de \(vivos) tienen ministerio",
                                "\(conMinisterio) of \(vivos) have a ministry")) {
                    if r.porMinisterio.isEmpty { vacio } else {
                        barras(r.porMinisterio,
                               total: r.porMinisterio.map(\.1).max() ?? 1,
                               tinta: Color(red: 0x4F / 255, green: 0xA7 / 255, blue: 0x7B / 255))
                    }
                }
            }

            HStack(alignment: .top, spacing: 12) {
                panel(L.t("NUEVOS POR MES", "NEW PER MONTH"), estira: true,
                      cola: L.t("\(nuevos) en \(String(vm.añoSeleccionado))",
                                "\(nuevos) in \(String(vm.añoSeleccionado))")) {
                    nuevosPorMes(r.altasPorMes)
                }
                .layoutPriority(1.8)
                panel(L.t("EXPEDIENTES", "FILES"), estira: true) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text("\(incompletos)")
                                .font(.sistema(size: 36, weight: .heavy)).kerning(-1).monospacedDigit()
                                .foregroundStyle(incompletos > 0 ? Paleta.aviso : Paleta.brand)
                            Text(L.t("incompletos de \(vivos)", "incomplete of \(vivos)"))
                                .font(.sistema(size: 14)).foregroundStyle(.secondary)
                        }
                        GeometryReader { g in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Paleta.aviso.opacity(0.35))
                                Capsule().fill(Paleta.brand)
                                    .frame(width: g.size.width * CGFloat(r.expedienteCompleto) / CGFloat(max(1, vivos)))
                            }
                        }
                        .frame(height: Letra.pt(8))
                        Text(fraseDeExpedientes(completos: r.expedienteCompleto, vivos: vivos))
                            .font(.sistema(size: 13)).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        if incompletos > 0 {
                            Button {
                                estado.seccion = .membresia
                            } label: {
                                Text(L.t("Ver los \(incompletos) en Membresía", "See the \(incompletos) in Membership"))
                                    .etiquetaSobreRelleno()
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(Paleta.brand)
                        }
                    }
                    .padding(.top, 10)
                }
                .frame(minWidth: Letra.pt(240))
                .layoutPriority(1)
            }
            .fixedSize(horizontal: false, vertical: true)

            if !r.traslados.isEmpty {
                // **Con cabecera y con estado, como el handoff.** Antes se
                // llamaba "Traslados" y pintaba el folio sin decir que era un
                // folio: en un documento que se enseña a la junta, una columna
                // de códigos sin nombre obliga a preguntar qué son.
                panel(L.t("MOVIMIENTOS DE TRASLADO", "TRANSFER MOVEMENTS")) {
                    VStack(spacing: 0) {
                        HStack(spacing: 10) {
                            Text(L.t("FOLIO", "FOLIO")).frame(width: Letra.pt(90), alignment: .leading)
                            Text(L.t("TIPO", "TYPE")).frame(width: Letra.pt(70), alignment: .leading)
                            Text(L.t("PERSONA", "PERSON"))
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Text(L.t("IGLESIA", "CHURCH"))
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Text(L.t("FECHA", "DATE")).frame(width: Letra.pt(100), alignment: .leading)
                            Text(L.t("ESTADO", "STATUS")).frame(width: Letra.pt(96), alignment: .leading)
                        }
                        .font(.sistema(size: 10.5, weight: .semibold)).kerning(0.4)
                        .foregroundStyle(.tertiary)
                        .padding(.bottom, 6)
                        .overlay(alignment: .bottom) { Divider() }

                        ForEach(r.traslados) { t in
                            HStack(spacing: 10) {
                                Text(t.folioLegible)
                                    .font(.sistema(size: 11.5)).monospacedDigit()
                                    .foregroundStyle(.secondary)
                                    .frame(width: Letra.pt(90), alignment: .leading)
                                // Entrada en verde, salida en ámbar: quien entra
                                // suma y quien sale hay que despedirlo bien.
                                Text(t.tipoTraslado)
                                    .font(.sistema(size: 11, weight: .semibold))
                                    .foregroundStyle(t.sentido == .entrada ? Paleta.brand : Paleta.aviso)
                                    .frame(width: Letra.pt(70), alignment: .leading)
                                Text(t.persona).font(.sistema(size: 12.5, weight: .medium))
                                    .lineLimit(1)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Text(t.iglesia.isEmpty ? "—" : t.iglesia)
                                    .font(.sistema(size: 11.5)).foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Text(t.fecha.isEmpty ? "—" : Fechas.diaLegible(t.fecha))
                                    .font(.sistema(size: 11.5)).foregroundStyle(.tertiary)
                                    .frame(width: Letra.pt(100), alignment: .leading)
                                Text(t.estado)
                                    .font(.sistema(size: 11, weight: .semibold))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 8).padding(.vertical, 2)
                                    .background(Color.secondary.opacity(0.14),
                                                in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                                    .frame(width: Letra.pt(96), alignment: .leading)
                            }
                            .padding(.vertical, 7)
                            .overlay(alignment: .bottom) { Divider() }
                        }
                    }
                    .padding(.top, 10)
                }
            }
        }
        .padding(.top, 16)
    }

    // MARK: - Miembros: las ocho tarjetas que filtran

    @ViewBuilder
    private var pestanaMiembros: some View {
        VStack(alignment: .leading, spacing: 12) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 9), count: 4),
                      spacing: 9) {
                ForEach(TarjetaPadron.allCases) { t in
                    let activa = vm.tarjeta == t
                    Button {
                        // Volver a pulsar la activa quita el filtro: es lo que
                        // hace el diseño y evita quedarse encerrado en un
                        // recorte sin saber cómo salir.
                        vm.tarjeta = activa ? .todos : t
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("\(vm.cuenta(t))")
                                .font(.sistema(size: 21, weight: .bold))
                                .monospacedDigit()
                                .foregroundStyle(activa ? Paleta.brand : .primary)
                            Text(t.etiqueta)
                                .font(.sistema(size: 11.5))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(activa ? Paleta.brandFill : Color(nsColor: .controlBackgroundColor),
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                            // Las dos ramas tienen que ser el MISMO tipo: `.quaternary`
                            // es un `ShapeStyle`, no un `Color`, así que junto a
                            // `Paleta.brandStroke` el ternario no compila.
                            .stroke(activa ? Paleta.brandStroke : Color.secondary.opacity(0.25),
                                    lineWidth: activa ? 1 : 0.5))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }

            // **La frase del handoff, que además es una regla.** Cada tarjeta
            // cuenta con la MISMA regla con la que filtra la lista —
            // `TarjetaPadron.incluye(_:en:)`—, nunca leyendo un resumen
            // aparte. Es lo que evita que el número de arriba y la lista de
            // abajo se contradigan.
            Text(vm.tarjeta == .todos
                 ? L.t("Cada tarjeta filtra la lista de abajo, y su número se cuenta con la misma regla — nunca se lee de un resumen.",
                       "Every card filters the list below, and its number is counted with the same rule — never read from a summary.")
                 : L.t("Filtrando por «\(vm.tarjeta.etiqueta)».",
                       "Filtering by “\(vm.tarjeta.etiqueta)”."))
                .font(.sistema(size: 11.5))
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)

            let lista = vm.miembros.filter { vm.tarjeta.incluye($0, en: vm.periodo) }
            if lista.isEmpty {
                Text(L.t("No hay nadie en este recorte.", "Nobody in this slice."))
                    .font(.sistema(size: 12.5))
                    .foregroundStyle(.secondary)
                    .padding(.top, 10)
            } else {
                VStack(spacing: 6) {
                    ForEach(lista) { m in
                        HStack(spacing: 12) {
                            Text(m.iniciales)
                                .font(.sistema(size: 12, weight: .semibold))
                                .foregroundStyle(Paleta.brand)
                                .frame(width: Letra.pt(32), height: Letra.pt(32))
                                .background(Paleta.brandFill, in: Circle())
                            VStack(alignment: .leading, spacing: 1) {
                                Text(m.nombre).font(.sistema(size: 13, weight: .semibold))
                                Text(m.cargoLegible)
                                    .font(.sistema(size: 11.5)).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                            Text(m.estado.etiqueta)
                                .font(.sistema(size: 11, weight: .semibold))
                                .foregroundStyle(m.estado.color)
                                .padding(.horizontal, 9).padding(.vertical, 2)
                                .background(m.estado.color.opacity(0.14),
                                            in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        }
                        .padding(.horizontal, 13).padding(.vertical, 9)
                        .tarjetaMac(10)
                    }
                }
            }
        }
        .padding(.top, 16)
    }

    // MARK: - Asistencia

    @ViewBuilder
    private var pestanaAsistencia: some View {
        if let a = vm.asistencia {
            VStack(alignment: .leading, spacing: 12) {
                // **Las cifras de las fichas, como el iPhone**, y no las del
                // resumen del repositorio: el ViewModel ya las cuenta de UNA
                // fuente para que no se contradigan. Y sin listas tomadas son
                // "—", no cero: salía "0 %" en verde y "Mejor servicio: 0",
                // un culto sin nadie coronado como el mejor, justo encima del
                // aviso que dice que falta el dato.
                let sinDato = vm.sinListasTomadas
                HStack(spacing: 12) {
                    kpi(L.t("Asistencia media", "Average attendance"),
                        vm.porcentajeGeneral.map { "\($0)%" } ?? "—",
                        vm.porcentajeGeneral == nil ? .secondary : Paleta.brand)
                    kpi(L.t("Servicios", "Services"), "\(vm.serviciosDelPeriodo)", .primary)
                    kpi(L.t("Presentes de media", "Average present"),
                        sinDato ? "—" : "\(vm.promedioPorServicio)", sinDato ? .secondary : .primary)
                    kpi(L.t("Mejor servicio", "Best service"),
                        sinDato || a.mejorServicio.isEmpty ? "—" : a.mejorServicio,
                        sinDato ? .secondary : Paleta.placaMorado)
                }

                // El aviso que evita que el informe parezca roto.
                if vm.sinListasTomadas {
                    Label(L.t("Hubo servicios en el periodo, pero no se tomó lista en ninguno.",
                              "There were services this period, but attendance was never taken."),
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.sistema(size: 12))
                        .foregroundStyle(Paleta.aviso)
                }

                // Sin listas, el gráfico era un marco en blanco debajo del
                // aviso que ya explica por qué: no añadía nada.
                if !a.meses.isEmpty && !sinDato {
                    panel(L.t("PRESENTES CONTRA PADRÓN", "PRESENT VS ROSTER")) {
                        GeometryReader { g in
                            Chart(a.meses) { m in
                                BarMark(x: .value("Mes", m.mes), y: .value("Presentes", m.presentes))
                                    .foregroundStyle(Paleta.brand)
                                    .cornerRadius(4)
                            }
                            .chartXAxis { ejeDeMeses(ancho: g.size.width, cuantos: a.meses.count) }
                        }
                        .frame(height: Letra.pt(150))
                        .padding(.top, 14)
                    }
                }
            }
            .padding(.top, 16)
        } else {
            vacio.padding(.top, 30)
        }
    }

    // MARK: - Seguimiento: alertas AGRUPADAS POR TIPO

    @ViewBuilder
    private var pestanaSeguimiento: some View {
        let porTipo = Dictionary(grouping: vm.alertas, by: \.tipo)
        if porTipo.isEmpty {
            Text(L.t("Nadie necesita seguimiento ahora mismo.",
                     "Nobody needs follow-up right now."))
                .font(.sistema(size: 12.5))
                .foregroundStyle(.secondary)
                .padding(.top, 30)
        } else {
            VStack(alignment: .leading, spacing: 12) {
                // **Agrupadas por tipo, como el handoff.** Cinco personas que
                // llevan tres servicios sin venir son UN problema, no cinco
                // avisos sueltos: agrupadas se ve el patrón.
                ForEach(InformesMembresiaViewModel.TipoAlerta.allCases, id: \.self) { tipo in
                    if let gente = porTipo[tipo], !gente.isEmpty {
                        panel(tipo.etiqueta.uppercased()) {
                            VStack(spacing: 0) {
                                ForEach(gente) { a in
                                    HStack(spacing: 10) {
                                        Text(a.miembro.nombre)
                                            .font(.sistema(size: 12.5, weight: .medium))
                                        Spacer(minLength: 8)
                                        Text(a.detalle)
                                            .font(.sistema(size: 11.5))
                                            .foregroundStyle(.secondary)
                                    }
                                    .padding(.vertical, 7)
                                    .overlay(alignment: .bottom) { Divider() }
                                }
                            }
                            .padding(.top, 10)
                        }
                    }
                }
            }
            .frame(maxWidth: Letra.pt(900), alignment: .leading)
            .padding(.top, 16)
        }
    }

    // MARK: - Piezas

    /// Cuántos de los que siguen en el padrón sirven en algún ministerio.
    private var conMinisterio: Int {
        vm.miembros.filter { !$0.estado.esBaja && !$0.ministerios.isEmpty }.count
    }

    /// «septiembre» si todas las altas del año caen en un mes.
    private func mesUnico(_ altas: [MesAlta]) -> String? {
        let con = altas.filter { $0.altas > 0 }
        guard con.count == 1, let m = con.first else { return nil }
        let nombres = L.formateador("LLLL").standaloneMonthSymbols ?? []
        return nombres.indices.contains(m.id - 1) ? nombres[m.id - 1].lowercased() : nil
    }

    /// Las doce barras del año, con la cifra encima de las que tienen altas.
    private func nuevosPorMes(_ altas: [MesAlta]) -> some View {
        let meses = altas.isEmpty
            ? (1...12).map { MesAlta(id: $0, mes: InformesMembresiaViewModel.nombreMes($0), altas: 0) }
            : altas
        let tope = max(1, meses.map(\.altas).max() ?? 1)
        return HStack(alignment: .bottom, spacing: 8) {
            ForEach(meses) { m in
                VStack(spacing: 4) {
                    Text(m.altas > 0 ? "\(m.altas)" : " ")
                        .font(.sistema(size: 11, weight: .bold)).foregroundStyle(Paleta.brand)
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(m.altas > 0 ? Paleta.brand : Color.primary.opacity(0.12))
                        .frame(height: m.altas > 0 ? max(8, 130 * CGFloat(m.altas) / CGFloat(tope)) : 3)
                    Text(String(m.mes.prefix(3)))
                        .font(.sistema(size: 11)).foregroundStyle(.secondary)
                        .lineLimit(1).minimumScaleFactor(0.7)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .frame(height: Letra.pt(170), alignment: .bottom)
        .padding(.top, 10)
    }

    /// «Ningún expediente está completo. Lo que más falta: fecha de ingreso,
    /// bautismo y ministerio.» Se cuenta campo por campo de las fichas.
    private func fraseDeExpedientes(completos: Int, vivos: Int) -> String {
        var faltan: [String: Int] = [:]
        for m in vivos == 0 ? [] : vm.miembros where !m.estado.esBaja {
            for i in m.expediente where !i.completo { faltan[i.campo, default: 0] += 1 }
        }
        let top = faltan.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
            .prefix(3).map { $0.key.lowercased() }
        let cabeza = completos == 0 && vivos > 0
            ? L.t("Ningún expediente está completo.", "No file is complete.")
            : (completos == vivos ? L.t("Todos los expedientes están completos.", "Every file is complete.")
                                  : L.t("\(completos) de \(vivos) completos.", "\(completos) of \(vivos) complete."))
        guard !top.isEmpty else { return cabeza }
        let lista = top.count > 1
            ? top.dropLast().joined(separator: ", ") + L.t(" y ", " and ") + top.last!
            : top[0]
        return cabeza + " " + L.t("Lo que más falta: \(lista).", "Most often missing: \(lista).")
    }

    private func barras(_ datos: [(String, Int)], total: Int, tinta: Color?) -> some View {
        VStack(spacing: 9) {
            ForEach(Array(datos.enumerated()), id: \.offset) { _, d in
                VStack(spacing: 4) {
                    HStack {
                        Text(d.0).font(.sistema(size: 12)).lineLimit(1)
                        Spacer(minLength: 6)
                        Text("\(d.1)")
                            .font(.sistema(size: 12, weight: .semibold)).monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(.quaternary)
                            Capsule().fill(tinta ?? Paleta.brand)
                                .frame(width: g.size.width * CGFloat(d.1) / CGFloat(max(1, total)))
                        }
                    }
                    .frame(height: Letra.pt(7))
                }
            }
        }
        .padding(.top, 14)
    }

    private func kpi(_ k: String, _ v: String, _ tinta: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(k).font(.sistema(size: 12)).foregroundStyle(.secondary).lineLimit(1)
            Text(v)
                .font(.sistema(size: 22, weight: .bold)).monospacedDigit()
                .foregroundStyle(tinta).lineLimit(1).minimumScaleFactor(0.6)
                // Alto fijo: cuando el texto se reduce para caber, la tarjeta
                // encogía con él y quedaba más baja que sus vecinas.
                .frame(height: Letra.pt(28), alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .tarjetaMac(14)
    }

    /// **`estira` iguala la altura de las tarjetas que van en la misma fila.**
    ///
    /// Sin él cada tarjeta mide lo que mide su contenido, y en una fila de dos
    /// eso se ve torcido en cuanto una tiene más que la otra: "Por estado" con
    /// una barra al lado de "Por ministerio" con tres, o el gráfico de altas al
    /// lado de dos cifras. Iván lo vio en su pantalla.
    ///
    /// **El estiramiento va ANTES de `tarjetaMac`, y ese es el detalle.** Puesto
    /// después, el `frame` envuelve a la tarjeta ya pintada: el fondo conserva
    /// su tamaño y lo único que pasa es que queda CENTRADO en el hueco, que es
    /// peor que el problema. Antes del fondo, el que crece es el contenido y el
    /// fondo lo sigue.
    ///
    /// Y `alignment: .topLeading` para que lo de dentro siga arriba en vez de
    /// irse al centro de la tarjeta ya crecida.
    private func panel<C: View>(_ titulo: String, estira: Bool = false, cola: String? = nil,
                                @ViewBuilder c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(titulo)
                    .font(.sistema(size: 12, weight: .semibold)).kerning(0.4)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 6)
                if let cola {
                    Text(cola).font(.sistema(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            c()
        }
        .frame(maxWidth: .infinity,
               maxHeight: estira ? .infinity : nil,
               alignment: .topLeading)
        .padding(16)
        .tarjetaMac(14)
    }

    /// Una fila de tarjetas de la misma altura.
    ///
    /// El `fixedSize` vertical es la otra mitad de `estira`: sus tarjetas piden
    /// alto infinito, y sin esto la fila se lo tomaría —dentro de un `ScrollView`
    /// hay todo el alto del mundo—. Con él la fila mide su alto IDEAL, que es el
    /// de la tarjeta más alta, y las demás se estiran hasta ahí.
    private func filaDePaneles<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        HStack(alignment: .top, spacing: 12) { c() }
            .fixedSize(horizontal: false, vertical: true)
    }

    private var vacio: some View {
        Text(L.t("Todavía no hay datos para este periodo.",
                 "No data for this period yet."))
            .font(.sistema(size: 12))
            .foregroundStyle(.tertiary)
            .padding(.vertical, 26)
    }
}
