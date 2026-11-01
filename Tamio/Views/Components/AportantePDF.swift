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

// La constancia anual vive en `Support/PiezasPDF.swift`: el Mac la imprime
// también, en tanda (decisión 1.e).
