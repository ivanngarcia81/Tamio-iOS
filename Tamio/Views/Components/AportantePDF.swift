import SwiftUI

/// Tramo de tiempo de un reporte de aportes.
enum PeriodoReporte: String, CaseIterable, Identifiable {
    case semana, mes, anio, rango
    var id: String { rawValue }

    var etiqueta: String {
        switch self {
        case .semana: return L.t("Semana", "Week")
        case .mes:    return L.t("Mes", "Month")
        case .anio:   return L.t("Año", "Year")
        case .rango:  return L.t("Rango", "Range")
        }
    }

    /// Intervalo que cubre, contando hacia atrás desde hoy.
    func intervalo(desde: Date, hasta: Date) -> ClosedRange<Date> {
        let cal = Calendar.current
        let hoy = Date()
        switch self {
        case .semana:
            let inicio = cal.date(byAdding: .day, value: -7, to: hoy) ?? hoy
            return inicio...hoy
        case .mes:
            let inicio = cal.date(byAdding: .month, value: -1, to: hoy) ?? hoy
            return inicio...hoy
        case .anio:
            // El 1 de enero en la zona de la iglesia, la misma con la que se
            // reparte cada aporte en su año (`Fechas.anio(de:)`).
            return Fechas.inicioDeAnio(Fechas.anio(de: hoy))...hoy
        case .rango:
            return desde <= hasta ? desde...hasta : hasta...desde
        }
    }
}

// MARK: - Reporte de aportes (informativo)

/// Lo que dio una persona en un tramo de tiempo. Es informativo —"esto diste,
/// gracias"— así que **no lleva firmas**: no es un comprobante fiscal y no
/// debería parecerlo.
struct ReporteAportesHojaPDF: HojaPaginadaPDF {
    let aportante: Aportante
    let aportes: [Aporte]
    let periodoLegible: String
    let iglesia: ConfiguracionIglesia
    /// Repartir obliga a medir: se hace una vez al crear la hoja. Un año de
    /// aportes semanales son cincuenta filas, y antes la segunda y la tercera
    /// página empezaban pegadas al borde y sin decir qué columna era cada
    /// cifra (QA, 12-oct).
    private(set) var repartida = HojaRepartida.vacia

    init(aportante: Aportante, aportes: [Aporte], periodoLegible: String,
         iglesia: ConfiguracionIglesia) {
        self.aportante = aportante
        self.aportes = aportes
        self.periodoLegible = periodoLegible
        self.iglesia = iglesia
        repartida = armar().repartir()
    }

    var body: some View { juntas }

    private var total: Centavos { aportes.reduce(0) { $0 + $1.monto } }


    private func armar() -> ArmadoHoja {
        var h = ArmadoHoja()
        // El logo a la izquierda del membrete y no encima: estos tres
        // documentos encabezan alineados a la izquierda, y un logo
        // centrado sobre un bloque de texto que no lo está se lee como
        // dos encabezados distintos.
        h.poner(HStack(alignment: .top, spacing: 14) {
            LogoMembrete()
            VStack(alignment: .leading, spacing: 4) {
                Text(L.t("Reporte de aportes", "Giving report"))
                    .font(.system(.title, design: .serif).weight(.bold))
                Text(periodoLegible).font(.headline).foregroundStyle(.secondary)
                if !iglesia.membrete.isEmpty {
                    Text(iglesia.membrete).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            // Sin esto el bloque se centra en la página: el HStack ocupa
            // todo el ancho y su contenido se reparte el sobrante.
            Spacer(minLength: 0)
        }, margen: 0)

        h.poner(Divider())

        h.poner(VStack(alignment: .leading, spacing: 3) {
            Text(aportante.nombre).font(.headline)
            if !aportante.idFiscal.isEmpty {
                Text(L.t("ID fiscal: \(aportante.idFiscal)", "Tax ID: \(aportante.idFiscal)"))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }, arrastra: true)

        if aportes.isEmpty {
            h.poner(Text(L.t("Sin aportes registrados en este periodo.",
                             "No gifts recorded in this period."))
                .font(.subheadline).foregroundStyle(.secondary))
        } else {
            h.cabecera(VStack(spacing: 0) {
                HStack {
                    Text(L.t("FECHA", "DATE")).frame(width: 120, alignment: .leading)
                    Text(L.t("CONCEPTO", "CONCEPT")).frame(maxWidth: .infinity, alignment: .leading)
                    Text(L.t("IMPORTE", "AMOUNT")).frame(width: 130, alignment: .trailing)
                }
                .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                .padding(.vertical, 8)
                Divider()
            }, de: "aportes")
            for ap in aportes {
                h.poner(VStack(spacing: 0) {
                    HStack {
                        Text(Fechas.cortaIglesia(ap.fecha)).frame(width: 120, alignment: .leading)
                        Text(ap.concepto).frame(maxWidth: .infinity, alignment: .leading)
                        Text(Money.fmt(ap.monto)).cifraDeColumna().frame(width: 130, alignment: .trailing)
                    }
                    .font(.subheadline).monospacedDigit()
                    .padding(.vertical, 7)
                    if ap.id != aportes.last?.id { Divider() }
                }, margen: 0, tabla: "aportes")
            }
        }

        h.poner(HStack {
            Text(L.t("Total del periodo", "Period total")).font(.body.weight(.semibold))
            Spacer()
            Text(Money.fmt(total))
                .font(.title3.weight(.semibold)).monospacedDigit()
                .foregroundStyle(Paleta.brand)
        }
        .padding(Esp.tarjeta)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(.secondary.opacity(0.3))))

        h.poner(PieInstitucionalPDF(iglesia: iglesia))
        return h
    }
}

// MARK: - Constancia anual (fiscal)

/// Comprobante de lo aportado en un año. A diferencia del reporte, este sí
/// lleva identificación fiscal de la iglesia y firmas: es el documento que el
/// aportante puede presentar para deducir.
struct ConstanciaHojaPDF: View {
    let aportante: Aportante
    let aportes: [Aporte]
    let anio: Int
    let iglesia: ConfiguracionIglesia

    private var total: Centavos { aportes.reduce(0) { $0 + $1.monto } }

    /// Lo dado a cada fondo, el General primero. Un fondo que este aparato no
    /// conoce cuenta en el General, como en los saldos.
    private var porFondo: [(fondo: Fondo?, monto: Centavos)] {
        let fondos = FondosViewModel.compartido.fondos
        let grupos = Dictionary(grouping: aportes) { a in a.fondo.flatMap { id in fondos.first { $0.id == id }?.id } ?? "" }
        return grupos.map { (k, v) in (fondos.first { $0.id == k }, v.reduce(0) { $0 + $1.monto }) }
            .sorted { ($0.fondo == nil ? 0 : 1, $1.monto) < ($1.fondo == nil ? 0 : 1, $0.monto) }
    }

    private var seccionPorFondo: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L.t("Por fondo", "By fund")).font(.headline)
            VStack(spacing: 0) {
                HStack {
                    Text(L.t("FONDO", "FUND")).frame(maxWidth: .infinity, alignment: .leading)
                    Text(L.t("TIPO", "TYPE")).frame(width: 120, alignment: .leading)
                    Text(L.t("IMPORTE", "AMOUNT")).frame(width: 140, alignment: .trailing)
                }
                .font(.caption2.weight(.semibold)).foregroundStyle(.secondary).padding(.bottom, 6)
                Divider()
                ForEach(Array(porFondo.enumerated()), id: \.offset) { _, f in
                    HStack {
                        Text(f.fondo?.nombre ?? L.t("Fondo general", "General fund"))
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(f.fondo.map { $0.restringido ? L.t("Restringido", "Restricted") : L.t("Libre", "Unrestricted") } ?? "—")
                            .foregroundStyle(.secondary).frame(width: 120, alignment: .leading)
                        Text(Money.fmt(f.monto)).cifraDeColumna().frame(width: 140, alignment: .trailing)
                    }
                    .font(.subheadline).monospacedDigit().padding(.vertical, 6)
                    Divider()
                }
                HStack {
                    Text(L.t("Total", "Total")).fontWeight(.semibold).frame(maxWidth: .infinity, alignment: .leading)
                    Text(Money.fmt(total)).fontWeight(.semibold).cifraDeColumna().frame(width: 140, alignment: .trailing)
                }
                .font(.subheadline).monospacedDigit().padding(.vertical, 6)
            }
            Text(L.t("El desglose por fondo es informativo: el total aportado es el mismo.",
                     "The breakdown by fund is for information: the total given is the same."))
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    /// Suma por concepto: es el desglose que suele pedirse, más útil que
    /// cincuenta renglones sueltos.
    private var porConcepto: [(concepto: String, monto: Centavos)] {
        Dictionary(grouping: aportes, by: \.concepto)
            .map { ($0.key, $0.value.reduce(0) { $0 + $1.monto }) }
            .sorted { $0.monto > $1.monto }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            // **La constancia también.** Este encabezado se escribe con
            // `iglesia.nombre` y no con `membrete`, así que no aparecía al
            // buscar los membretes — y es el documento que la gente lleva a
            // hacer su declaración: el que más falta le hace el logo.
            HStack(alignment: .top, spacing: 14) {
                LogoMembrete()
                VStack(alignment: .leading, spacing: 4) {
                    if !iglesia.nombre.isEmpty {
                        Text(iglesia.nombre)
                            .font(.system(.title2, design: .serif).weight(.bold))
                    }
                    if !iglesia.ubicacionLegible.isEmpty {
                        Text(iglesia.ubicacionLegible).font(.subheadline).foregroundStyle(.secondary)
                    }
                    if !iglesia.idFiscal.isEmpty {
                        Text(L.t("ID fiscal: \(iglesia.idFiscal)", "Tax ID: \(iglesia.idFiscal)"))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
            }

            Divider()

            Text(L.t("Constancia de aportaciones \(String(anio))",
                     "\(String(anio)) giving statement"))
                .font(.system(.title3, design: .serif).weight(.bold))

            VStack(alignment: .leading, spacing: 3) {
                Text(aportante.nombre).font(.headline)
                if !aportante.idFiscal.isEmpty {
                    Text(L.t("ID fiscal: \(aportante.idFiscal)", "Tax ID: \(aportante.idFiscal)"))
                        .font(.caption).foregroundStyle(.secondary)
                }
                if !aportante.direccion.isEmpty {
                    Text(aportante.direccion).font(.caption).foregroundStyle(.secondary)
                }
            }

            Text(L.t("Se hace constar que la persona arriba señalada realizó durante el año \(String(anio)) las aportaciones voluntarias que se detallan a continuación.",
                     "This certifies that the person named above made the following voluntary contributions during \(String(anio))."))
                .font(.subheadline)

            VStack(spacing: 0) {
                ForEach(Array(porConcepto.enumerated()), id: \.offset) { i, fila in
                    HStack {
                        Text(fila.concepto).frame(maxWidth: .infinity, alignment: .leading)
                        Text(Money.fmt(fila.monto)).cifraDeColumna().frame(width: 140, alignment: .trailing)
                    }
                    .font(.subheadline).monospacedDigit()
                    .padding(.vertical, 8)
                    if i < porConcepto.count - 1 { Divider() }
                }
            }

            HStack {
                Text(L.t("Total aportado en \(String(anio))", "Total given in \(String(anio))"))
                    .font(.body.weight(.semibold))
                Spacer()
                Text(Money.fmt(total))
                    .font(.title3.weight(.semibold)).monospacedDigit()
                    .foregroundStyle(Paleta.brand)
            }
            .padding(Esp.tarjeta)
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(.secondary.opacity(0.3)))

            // **F9: por fondo, solo si dio a más de uno.** Con uno solo la
            // constancia queda como siempre; los conceptos y el total no cambian.
            if porFondo.count > 1 { seccionPorFondo }

            FirmasPDF(iglesia: iglesia)
            PieInstitucionalPDF(iglesia: iglesia)
        }
        .padding(Esp.hoja)
        .frame(width: PDFExport.anchoCarta, alignment: .leading)
        .background(.white)
        .environment(\.colorScheme, .light)
    }
}
