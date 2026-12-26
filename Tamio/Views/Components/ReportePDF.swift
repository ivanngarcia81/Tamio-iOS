import SwiftUI

/// La columna de porcentaje de una tabla de categorías, ya en texto y en el
/// orden de las filas. La comparten las dos hojas —la del reporte mensual y la
/// del anual—, que es por lo que vive fuera de las dos.
///
/// Con `base` puesta la columna **no** es un reparto: son los gastos del
/// periodo medidos contra el ingreso del periodo, y no suman 100 a propósito.
/// Sin `base`, las filas son el total y el porcentaje se reparte para que
/// cierre en el 100 % que escribe la fila de total (ver `Money.reparto`). Esa
/// es la razón de que el reparto no pueda vivir dentro del cálculo de un
/// porcentaje suelto, que sirve a los dos casos.
private func columnaPct(_ filas: [CategoriaMonto],
                        total: Centavos, base: Centavos?) -> [String] {
    if let base {
        guard base > 0 else { return filas.map { _ in "—" } }
        return filas.map { "\(Int((Double($0.monto) / Double(base) * 100).rounded()))%" }
    }
    guard total > 0 else { return filas.map { _ in "—" } }
    return Money.reparto(filas.map(\.monto), total: total).map { "\($0)%" }
}

/// **Una cifra en columna de ancho fijo no puede partirse en dos renglones.**
///
/// Las columnas de estas tablas miden 110 o 120 puntos, y `Money.fmt` de una
/// cantidad de siete cifras —`$2,421,585.50`— no cabe. SwiftUI no avisa: parte
/// el número y deja `$2,421,585.5` encima de un `0` suelto, que en un estado
/// financiero es peor que un número mal alineado.
///
/// Se destapó el 10-sep-2026 al generar el PDF con los datos de la iglesia de
/// verdad; con los de maqueta ninguna cifra pasaba de cinco dígitos. Y la que
/// se partía era **solo la de BALANCE** teniendo las tres el mismo número de
/// caracteres: es la única en `semibold`, y la negrita ensancha lo justo para
/// desbordar. Por eso esto se aplica a TODAS las cifras en columna fija y no
/// solo a la que se vio romperse.
///
/// **No es `private` a propósito**: el mismo patrón —cifra dentro de un ancho
/// fijo— está también en `AportantePDF.swift`, y una regla que solo se aplica
/// en el archivo donde se descubrió es la mitad del arreglo.
extension View {
    /// **Una cifra en columna de ancho fijo no puede partirse en dos
    /// renglones.** `Money.fmt` de siete cifras —`$2,421,585.50`— no cabía en
    /// los 110 puntos de la columna de BALANCE, y SwiftUI la partía sin avisar:
    /// `$2,421,585.5` encima de un `0` suelto. En un estado financiero eso es
    /// peor que un número mal alineado.
    ///
    /// Se vio el 10-sep-2026 generando el PDF con los datos de una iglesia de
    /// verdad; con los de maqueta ninguna cifra pasaba de cinco dígitos. Y se
    /// partía **solo la de BALANCE** teniendo las tres los mismos caracteres:
    /// es la única en `semibold`, y la negrita ensancha lo justo.
    ///
    /// **Aquí NO se puede usar `minimumScaleFactor`, y costó dos vueltas
    /// descubrirlo.** Dentro de `ImageRenderer` —que es como se hace el PDF—
    /// no mide: aplica el factor MÍNIMO siempre, quepa o no. El resultado eran
    /// todas las cantidades al 60 % al lado de su rótulo a tamaño normal. Se
    /// arregla dando ancho suficiente, no encogiendo.
    ///
    /// Se aplica a TODAS las cifras en columna fija —también en
    /// `AportantePDF.swift`— y no solo a la que se vio romperse.
    func cifraDeColumna() -> some View {
        self.lineLimit(1)
    }
}

// MARK: - Vista previa por páginas

// `ArmadoHoja`, `PaginaHoja` y compañía viven en `Support/PiezasPDF.swift`:
// reparten también el acta y el corte, que el Mac imprime.

/// **La vista previa enseña hojas, no una tira.** Cada página va suelta, con
/// su sombra y aire entre una y otra, como en cualquier visor de PDF: así se
/// ve dónde acaba la primera y qué pasa a la segunda.
struct PaginasPrevia<Hoja: DocumentoPaginado>: View {
    let hoja: Hoja
    /// El aire alrededor. Cero cuando la pantalla ya pone el suyo.
    var margen: CGFloat = Esp.panel
    var body: some View {
        VStack(spacing: Esp.panel) {
            ForEach(0..<hoja.numeroDePaginas, id: \.self) { i in
                HojaCartaEscalada { hoja.pagina(i) }
                    .shadow(color: .black.opacity(0.15), radius: 12, y: 4)
            }
        }
        .padding(margen)
    }
}

// MARK: - Estado financiero

/// Página imprimible del "Estado financiero". Blanco y negro con verde de marca
/// solo en las cifras, según la ley de color. Es lo que se renderiza al PDF y lo
/// que se ve en la vista previa.
struct ReporteHojaPDF: HojaPaginadaPDF {
    let e: EstadoFinanciero
    /// El membrete sale de Ajustes. Antes el nombre de la iglesia estaba
    /// escrito dentro de esta vista, así que el documento no tenía forma de
    /// coincidir con lo que el tesorero había configurado.
    let iglesia: ConfiguracionIglesia
    /// Repartir obliga a medir, y medir es dibujar fuera de pantalla: se hace
    /// una vez al crear la hoja y no en cada `body`.
    let repartida: HojaRepartida

    init(e: EstadoFinanciero,
         iglesia: ConfiguracionIglesia = ConfiguracionIglesiaViewModel.compartido.config) {
        self.e = e
        self.iglesia = iglesia
        self.repartida = Self.armar(e, iglesia).repartir()
    }

    var body: some View { juntas }

    private static func armar(_ e: EstadoFinanciero, _ iglesia: ConfiguracionIglesia) -> ArmadoHoja {
        var h = ArmadoHoja()
        // El periodo sale del propio reporte. Venía por parámetro y era la
        // clave cruda del filtro, así que la hoja podía encabezar un mes
        // distinto del que traían las cifras.
        h.poner(membrete(L.t("Estado financiero", "Financial statement"),
                         e.periodo.etiqueta, iglesia, linea: CandadoDeMeses.compartido.linea(e.periodo.clave)?.texto), margen: 0)
        h.poner(Divider())

        // Resumen del mes
        h.poner(tarjeta {
            filaResumen(L.t("Ingresos del mes", "Income this month"), e.ingresosMes, Paleta.brand)
            Divider()
            filaResumen(L.t("Gastos del mes", "Expenses this month"), e.gastosMes, Paleta.negativo)
            Divider()
            filaResumen(L.t("Balance neto", "Net balance"), e.balanceNeto, .primary, negrita: true)
        })

        // **Lo que el documento deja fuera, dicho en el documento.** Solo
        // entra lo aprobado; un reporte que se firma no puede callar que
        // hay movimientos del mes esperando visto bueno.
        if e.pendientes > 0 {
            h.poner(Text(e.pendientes == 1
                 ? L.t("No incluye 1 movimiento del periodo que espera visto bueno.",
                       "Excludes 1 transaction from this period awaiting approval.")
                 : L.t("No incluye \(e.pendientes) movimientos del periodo que esperan visto bueno.",
                       "Excludes \(e.pendientes) transactions from this period awaiting approval."))
                .font(.caption).foregroundStyle(.secondary))
        }

        // Ingresos y egresos por categoría. El % se mide contra el INGRESO
        // del periodo en las dos tablas: "los servicios fueron el 13% de lo
        // que entró" informa; "% de lo que gastamos" no dice nada nuevo. Es
        // la regla de la app web, escrita en su propio export.
        tablaCategorias(&h, L.t("Ingresos del periodo", "Period income"),
                        e.composicion, total: e.ingresosMes, color: Paleta.brand, base: nil,
                        vacia: L.t("Sin ingresos registrados", "No income recorded"))
        tablaCategorias(&h, L.t("Gastos del periodo", "Period expenses"),
                        e.gastosPorCategoria, total: e.gastosMes, color: Paleta.negativo,
                        base: e.ingresosMes,
                        vacia: L.t("Sin gastos registrados", "No expenses recorded"))

        // **La ecuación contable**: saldo anterior + ingresos − egresos =
        // saldo final. Sin ella el documento daba el resultado suelto de un
        // mes y lo llamaba estado financiero, y el saldo de apertura que se
        // teclea en Ajustes no aparecía en ningún papel.
        h.poner(titulo(L.t("Saldo de tesorería", "Treasury balance")), arrastra: true)
        h.poner(tarjeta {
            filaSaldo(L.t("Saldo anterior", "Previous balance"), e.saldoAnterior)
            Divider()
            filaSaldo(L.t("Total de ingresos", "Total income"), e.ingresosMes)
            Divider()
            // **El rótulo ya dice "Menos": la cifra no repite el signo.**
            // Salía "Menos egresos  $-850.00", que se lee como un doble
            // negativo justo en el papel que va a la junta. El resto de la
            // tabla enseña la cantidad, no el operando, y esta fila estaba
            // sola en pasar el importe en negativo.
            filaSaldo(L.t("Menos egresos", "Less expenses"), e.gastosMes)
            Divider()
            filaSaldo(L.t("Saldo final", "Ending balance"), e.saldoFinal, negrita: true,
                      color: e.saldoFinal < 0 ? Paleta.negativo : Paleta.brand)
        })

        // F8 nota 4: el saldo de tesorería repartido por fondo.
        if FondosViewModel.compartido.hayFondos,
           let r = FondosViewModel.compartido.reporte(clave: e.periodo.clave, anual: false) {
            h.poner(SeccionPorFondoPDF(r: r))
        }

        // Depósitos bancarios del periodo.
        if !e.depositos.isEmpty {
            h.poner(titulo(L.t("Depósitos bancarios", "Bank deposits")), arrastra: true)
            h.cabecera(VStack(spacing: 0) {
                HStack {
                    Text(L.t("FECHA", "DATE")).frame(width: 120, alignment: .leading)
                    Text(L.t("BANCO", "BANK")).frame(maxWidth: .infinity, alignment: .leading)
                    Text(L.t("IMPORTE", "AMOUNT")).frame(width: 130, alignment: .trailing)
                }
                .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                .padding(.vertical, 8)
                Divider()
            }, de: "depositos")
            for d in e.depositos {
                h.poner(VStack(spacing: 0) {
                    HStack {
                        Text(Fechas.diaLegible(d.fecha))
                            .frame(width: 120, alignment: .leading)
                        Text(d.referencia.isEmpty ? d.cuenta : "\(d.cuenta) · \(d.referencia)")
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(Money.fmt(d.monto)).cifraDeColumna().frame(width: 130, alignment: .trailing)
                    }
                    .font(.subheadline).monospacedDigit()
                    .padding(.vertical, 7)
                    Divider()
                }, margen: 0, tabla: "depositos")
            }
            h.poner(HStack {
                Text(L.t("Total depositado", "Total deposited")).fontWeight(.semibold)
                Spacer()
                Text(Money.fmt(e.depositosTotal)).fontWeight(.semibold).monospacedDigit()
            }
            .font(.subheadline).padding(.vertical, 7), margen: 0, tabla: "depositos")
            // Sin esta línea, un total de depósitos mayor que el ingreso del
            // mes se lee como un descuadre. No lo es: un depósito puede
            // llevar al banco efectivo que se recibió en meses anteriores.
            h.poner(Text(L.t("Los depósitos mueven efectivo de la caja al banco: no son ingresos y no entran en el saldo. Pueden incluir dinero recibido en periodos anteriores.",
                             "Deposits move cash from the box to the bank: they are not income and are not part of the balance. They may include money received in earlier periods."))
                .font(.caption).foregroundStyle(.secondary))
        }

        // Tabla mensual
        h.poner(titulo(L.t("Resumen mensual", "Monthly summary")), arrastra: true)
        cabeceraMeses(&h, de: "mensual")
        for f in e.mensual {
            h.poner(VStack(spacing: 0) {
                HStack {
                    Text(f.mes).frame(maxWidth: .infinity, alignment: .leading)
                    Text(Money.fmt(f.ingresos)).foregroundStyle(Paleta.brand).cifraDeColumna().frame(width: anchoMovimiento, alignment: .trailing)
                    Text(Money.fmt(f.gastos)).foregroundStyle(Paleta.negativo).cifraDeColumna().frame(width: anchoMovimiento, alignment: .trailing)
                    Text(Money.saldo(f.balance)).fontWeight(.semibold).cifraDeColumna().frame(width: 130, alignment: .trailing)
                }
                .font(.subheadline).monospacedDigit()
                .padding(.vertical, 7)
                if f.id != e.mensual.last?.id { Divider() }
            }, margen: 0, tabla: "mensual")
        }

        h.poner(FirmasPDF(iglesia: iglesia))
        h.poner(PieInstitucionalPDF(iglesia: iglesia))
        return h
    }

    /// Una tabla de categorías con su porcentaje. `base` es contra qué se mide
    /// el %: el propio total con `nil`, y el ingreso del periodo en la tabla
    /// de gastos.
    private static func tablaCategorias(_ h: inout ArmadoHoja, _ texto: String,
                                        _ filas: [CategoriaMonto], total: Centavos, color: Color,
                                        base: Centavos?, vacia: String) {
        let porcentajes = columnaPct(filas, total: total, base: base)
        h.poner(titulo(texto), arrastra: true)
        // La primera fila lleva el aire que separa la tabla de su título.
        var margen = ArmadoHoja.aire
        if filas.isEmpty {
            h.poner(HStack {
                Text(vacia).font(.subheadline).foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.vertical, 7), margen: margen)
            margen = 0
        }
        for (i, c) in filas.enumerated() {
            h.poner(VStack(spacing: 0) {
                HStack {
                    Text(c.nombre).frame(maxWidth: .infinity, alignment: .leading)
                    Text(Money.fmt(c.monto)).foregroundStyle(color).cifraDeColumna().frame(width: 130, alignment: .trailing)
                    Text(porcentajes[i]).foregroundStyle(.secondary)
                        .frame(width: 60, alignment: .trailing)
                }
                .font(.subheadline).monospacedDigit()
                .padding(.vertical, 7)
                Divider()
            }, margen: margen)
            margen = 0
        }
        h.poner(HStack {
            // "Total", no el título de la tabla otra vez: la fila de cierre
            // dice cuánto suma, no de qué tabla es.
            Text(L.t("Total", "Total")).fontWeight(.semibold)
            Spacer()
            Text(Money.fmt(total))
                .fontWeight(.semibold).cifraDeColumna()
                .frame(width: 130, alignment: .trailing)
            Text("").frame(width: 60)
        }
        .font(.subheadline).padding(.vertical, 7), margen: margen)
    }

    private static func filaSaldo(_ label: String, _ monto: Centavos,
                                  negrita: Bool = false, color: Color = .primary) -> some View {
        HStack {
            Text(label).font(negrita ? .body.weight(.semibold) : .body)
            Spacer()
            Text(Money.saldo(monto))
                .font((negrita ? Font.title3 : Font.body).weight(negrita ? .semibold : .regular))
                .monospacedDigit().foregroundStyle(color)
        }
        .padding(.vertical, 8)
    }

    private static func filaResumen(_ label: String, _ monto: Centavos, _ color: Color,
                                    negrita: Bool = false) -> some View {
        HStack {
            Text(label).font(negrita ? .body.weight(.semibold) : .body)
            Spacer()
            Text(Money.saldo(monto))
                .font((negrita ? Font.title3 : Font.body).weight(.semibold))
                .monospacedDigit().foregroundStyle(color)
        }
        .padding(.vertical, 8)
    }
}

// MARK: - Piezas de las dos hojas

/// El membrete. El logo a la izquierda y no encima: estos documentos
/// encabezan alineados a la izquierda, y un logo centrado sobre un bloque de
/// texto que no lo está se lee como dos encabezados distintos.
private func membrete(_ titulo: String, _ periodo: String,
                      _ iglesia: ConfiguracionIglesia, linea: String? = nil) -> some View {
    HStack(alignment: .top, spacing: 14) {
        LogoMembrete()
        VStack(alignment: .leading, spacing: 4) {
            Text(titulo)
                .font(.system(.title, design: .serif).weight(.bold))
            Text(periodo).font(.headline).foregroundStyle(.secondary)
            // C16: la misma línea que en la pantalla.
            if let linea { Text(linea).font(.subheadline.weight(.semibold)) }
            if !iglesia.membrete.isEmpty {
                Text(iglesia.membrete).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        // Sin esto el bloque se centra en la página: el HStack ocupa
        // todo el ancho y su contenido se reparte el sobrante.
        Spacer(minLength: 0)
    }
}

private func titulo(_ texto: String) -> some View {
    Text(texto).font(.headline)
}

private func tarjeta(@ViewBuilder _ filas: () -> some View) -> some View {
    VStack(spacing: 0, content: filas)
        .padding(Esp.tarjeta)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(.secondary.opacity(0.3)))
}

/// **El ancho de INGRESOS y GASTOS en las tablas por mes: 120, no 130.** Con
/// las tres cifras a 130, al mes le quedaban 118 puntos y «Septiembre 2026»
/// mide 120: se partía en dos renglones (Iván, 12-oct). Medido en el
/// simulador: la cifra más ancha que cae aquí —siete dígitos en negrita, el
/// total del anual— mide 111, y el mes más largo, 120. BALANCE se queda en
/// 130 porque puede ser negativo: «$-2,421,585.50» en negrita mide 118.
private let anchoMovimiento: CGFloat = 120

/// La cabecera MES · INGRESOS · GASTOS · BALANCE, que llevan las dos hojas.
@MainActor
private func cabeceraMeses(_ h: inout ArmadoHoja, de tabla: String) {
    h.cabecera(VStack(spacing: 0) {
        HStack {
            Text(L.t("MES", "MONTH")).frame(maxWidth: .infinity, alignment: .leading)
            Text(L.t("INGRESOS", "INCOME")).frame(width: anchoMovimiento, alignment: .trailing)
            Text(L.t("GASTOS", "EXPENSES")).frame(width: anchoMovimiento, alignment: .trailing)
            Text(L.t("BALANCE", "BALANCE")).frame(width: 130, alignment: .trailing)
        }
        .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
        .padding(.vertical, 8)
        Divider()
    }, de: tabla)
}

/// Hoja modal de "Vista previa PDF": muestra la página imprimible y permite
/// compartir/exportar el PDF real generado con ImageRenderer.
struct ReportePDFSheet: View {
    let e: EstadoFinanciero
    @Environment(\.dismiss) private var dismiss
    @State private var hoja: ReporteHojaPDF?
    @State private var pdfURL: URL?

    var body: some View {
        NavigationStack {
            // Vertical y nada más: el scroll horizontal existía para poder
            // llegar a la mitad derecha de una hoja que no cabía. Escalada,
            // cabe entera.
            ScrollView {
                if let hoja { PaginasPrevia(hoja: hoja) }
            }
            .background(Color(.systemGroupedBackground))
            .scrollEdgeEffectStyle(.soft, for: .all)
            .navigationTitle(L.t("Vista previa PDF", "PDF preview"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    // "Cerrar" se queda sin estilo: el sistema ya le pone su
                    // cápsula de glass, y forzarle `.buttonStyle(.glass)` la
                    // ensancha lo justo para que se salga por el borde — se
                    // leía "os" en vez de "Close".
                    Button(L.t("Cerrar", "Close")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if let pdfURL {
                        ShareLink(item: pdfURL) {
                            Label(L.t("Compartir", "Share"), systemImage: "square.and.arrow.up")
                        }
                        // **Sin `buttonStyle`: el sistema elige, y elige bien.**
                        // Llevaba `.buttonStyle(.glass)` puesto a propósito para
                        // BAJAR del prominente que el sistema pone en una acción
                        // de confirmación, y el motivo escrito era el contraste:
                        // "un símbolo blanco sobre Paleta.brand da ~2.4:1 en
                        // oscuro".
                        //
                        // **Ese motivo era falso.** Medido el 16-sep en el botón
                        // "Listo" de la hoja de filtros, que sí es prominente:
                        // en claro sale blanco sobre el verde oscuro (6.28:1) y
                        // en OSCURO sale NEGRO sobre el verde claro (9.01:1). El
                        // sistema ya escoge el color legible de encima; nadie lo
                        // comprobó y se le puso un parche que además dejaba la
                        // acción principal sin su énfasis.
                        .tint(Paleta.brand)
                    }
                }
            }
        }
        .onAppear {
            // La misma hoja para la previa y para el PDF: se reparte una vez y
            // lo que se ve es exactamente lo que sale.
            let h = ReporteHojaPDF(e: e)
            hoja = h
            pdfURL = PDFExport.render(h,
                                      // La clave del periodo y no el mes escrito:
                                      // el nombre del archivo ordena bien y no
                                      // cambia según el idioma del aparato.
                                      nombre: "Estado-financiero-\(e.periodo.clave)")
        }
        .hojaDocumento()
    }
}


// `FirmasPDF` y `PieInstitucionalPDF` viven en `Support/PiezasPDF.swift`:
// las usan todos los documentos, y el Mac —que no compila esta carpeta—
// también tiene que poder imprimirlas.

// MARK: - Reporte anual

/// Página imprimible del "Reporte anual": los doce meses, repartidos en
/// páginas carta como el estado financiero.
struct ReporteAnualHojaPDF: HojaPaginadaPDF {
    let a: ReporteAnual
    let iglesia: ConfiguracionIglesia
    let repartida: HojaRepartida

    init(a: ReporteAnual,
         iglesia: ConfiguracionIglesia = ConfiguracionIglesiaViewModel.compartido.config) {
        self.a = a
        self.iglesia = iglesia
        self.repartida = Self.armar(a, iglesia).repartir()
    }

    var body: some View { juntas }

    private static func armar(_ a: ReporteAnual, _ iglesia: ConfiguracionIglesia) -> ArmadoHoja {
        var h = ArmadoHoja()
        h.poner(membrete(L.t("Reporte anual", "Annual report"), a.anio, iglesia), margen: 0)
        h.poner(Divider())

        // Resumen por mes, con el total del año cerrando la tabla.
        h.poner(titulo(L.t("Resumen por mes", "Summary by month")), arrastra: true)
        cabeceraMeses(&h, de: "meses")
        if a.meses.isEmpty {
            h.poner(HStack {
                Text(L.t("Sin movimientos en \(a.anio)", "No activity in \(a.anio)"))
                    .font(.subheadline).foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.vertical, 7), margen: 0, tabla: "meses")
        }
        for f in a.meses {
            h.poner(VStack(spacing: 0) {
                HStack {
                    Text(f.mes).frame(maxWidth: .infinity, alignment: .leading)
                    Text(Money.fmt(f.ingresos)).foregroundStyle(Paleta.brand).cifraDeColumna().frame(width: anchoMovimiento, alignment: .trailing)
                    Text(Money.fmt(f.gastos)).foregroundStyle(Paleta.negativo).cifraDeColumna().frame(width: anchoMovimiento, alignment: .trailing)
                    Text(Money.saldo(f.balance)).cifraDeColumna().frame(width: 130, alignment: .trailing)
                }
                .font(.subheadline).monospacedDigit()
                .padding(.vertical, 7)
                Divider()
            }, margen: 0, tabla: "meses")
        }
        h.poner(HStack {
            Text(L.t("Total \(a.anio)", "Total \(a.anio)")).fontWeight(.semibold)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(Money.fmt(a.totalIngresos)).foregroundStyle(Paleta.brand).fontWeight(.semibold).cifraDeColumna().frame(width: anchoMovimiento, alignment: .trailing)
            Text(Money.fmt(a.totalGastos)).foregroundStyle(Paleta.negativo).fontWeight(.semibold).cifraDeColumna().frame(width: anchoMovimiento, alignment: .trailing)
            Text(Money.saldo(a.balance)).fontWeight(.semibold).cifraDeColumna().frame(width: 130, alignment: .trailing)
        }
        .font(.subheadline.weight(.semibold)).monospacedDigit()
        .padding(.vertical, 8), margen: 0, tabla: "meses")

        if a.pendientes > 0 {
            h.poner(Text(a.pendientes == 1
                 ? L.t("No incluye 1 movimiento del año que espera visto bueno.",
                       "Excludes 1 transaction from this year awaiting approval.")
                 : L.t("No incluye \(a.pendientes) movimientos del año que esperan visto bueno.",
                       "Excludes \(a.pendientes) transactions from this year awaiting approval."))
                .font(.caption).foregroundStyle(.secondary))
        }

        // El % de ingreso va contra el ingreso del año y el de gasto contra
        // el gasto del año: en el anual la pregunta es cómo se repartió
        // cada lado, no qué proporción del ingreso se gastó. Es la regla de
        // la app web, y difiere a propósito del reporte mensual.
        tabla(&h, L.t("Ingresos por categoría", "Income by category"),
              a.ingresosPorCategoria, total: a.totalIngresos, color: Paleta.brand)
        tabla(&h, L.t("Gastos por categoría", "Expenses by category"),
              a.gastosPorCategoria, total: a.totalGastos, color: Paleta.negativo)

        h.poner(HStack {
            Text(L.t("Depositado en el banco durante el año", "Deposited to the bank during the year"))
            Spacer()
            Text(Money.fmt(a.depositosTotal)).fontWeight(.semibold).monospacedDigit()
        }
        .font(.subheadline)
        .padding(Esp.tarjeta)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(.secondary.opacity(0.3))))

        h.poner(FirmasPDF(iglesia: iglesia))
        h.poner(PieInstitucionalPDF(iglesia: iglesia))
        return h
    }

    private static func tabla(_ h: inout ArmadoHoja, _ texto: String, _ filas: [CategoriaMonto],
                              total: Centavos, color: Color) {
        // El anual mide cada lado contra sí mismo, así que la columna es un
        // reparto y cierra en el 100 % que ya escribe la fila de total.
        let porcentajes = columnaPct(filas, total: total, base: nil)
        h.poner(titulo(texto), arrastra: true)
        var margen = ArmadoHoja.aire
        if filas.isEmpty {
            h.poner(HStack {
                Text(L.t("Sin movimientos en el año", "No activity this year"))
                    .font(.subheadline).foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.vertical, 7), margen: margen)
            margen = 0
        }
        for (i, c) in filas.enumerated() {
            h.poner(VStack(spacing: 0) {
                HStack {
                    Text(c.nombre).frame(maxWidth: .infinity, alignment: .leading)
                    Text(Money.fmt(c.monto)).foregroundStyle(color).cifraDeColumna().frame(width: 130, alignment: .trailing)
                    Text(porcentajes[i])
                        .foregroundStyle(.secondary).frame(width: 60, alignment: .trailing)
                }
                .font(.subheadline).monospacedDigit()
                .padding(.vertical, 7)
                Divider()
            }, margen: margen)
            margen = 0
        }
        h.poner(HStack {
            Text(L.t("Total", "Total")).fontWeight(.semibold)
            Spacer()
            Text(Money.fmt(total))
                .fontWeight(.semibold).cifraDeColumna()
                .frame(width: 130, alignment: .trailing)
            Text(total > 0 ? "100%" : "").foregroundStyle(.secondary).frame(width: 60, alignment: .trailing)
        }
        .font(.subheadline).padding(.vertical, 7), margen: margen)
    }
}

/// Hoja modal de vista previa del reporte anual.
struct ReporteAnualPDFSheet: View {
    let a: ReporteAnual
    @Environment(\.dismiss) private var dismiss
    @State private var hoja: ReporteAnualHojaPDF?
    @State private var pdfURL: URL?

    var body: some View {
        NavigationStack {
            ScrollView {
                if let hoja { PaginasPrevia(hoja: hoja) }
            }
            .background(Color(.systemGroupedBackground))
            .scrollEdgeEffectStyle(.soft, for: .all)
            .navigationTitle(L.t("Vista previa PDF", "PDF preview"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    // "Cerrar" se queda sin estilo: el sistema ya le pone su
                    // cápsula de glass, y forzarle `.buttonStyle(.glass)` la
                    // ensancha lo justo para que se salga por el borde — se
                    // leía "os" en vez de "Close".
                    Button(L.t("Cerrar", "Close")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if let pdfURL {
                        ShareLink(item: pdfURL) {
                            Label(L.t("Compartir", "Share"), systemImage: "square.and.arrow.up")
                        }
                        // Igual que arriba: el sistema elige el color de encima.
                        .tint(Paleta.brand)
                    }
                }
            }
        }
        .onAppear {
            let h = ReporteAnualHojaPDF(a: a)
            hoja = h
            pdfURL = PDFExport.render(h, nombre: "Reporte-anual-\(a.anio)")
        }
        .hojaDocumento()
    }
}

/// Hoja modal de vista previa de «Saldos por fondo» (F8).
struct SaldosFondoPDFSheet: View {
    let r: ReporteFondos
    @Environment(\.dismiss) private var dismiss
    @State private var hoja: SaldosFondoHojaPDF?
    @State private var pdfURL: URL?

    var body: some View {
        NavigationStack {
            ScrollView {
                if let hoja { PaginasPrevia(hoja: hoja) }
            }
            .background(Color(.systemGroupedBackground))
            .scrollEdgeEffectStyle(.soft, for: .all)
            .navigationTitle(L.t("Vista previa PDF", "PDF preview"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L.t("Cerrar", "Close")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if let pdfURL {
                        ShareLink(item: pdfURL) {
                            Label(L.t("Compartir", "Share"), systemImage: "square.and.arrow.up")
                        }
                        .tint(Paleta.brand)
                    }
                }
            }
        }
        .onAppear {
            let h = SaldosFondoHojaPDF(r: r, folioActa: FondosViewModel.compartido.folioActa)
            hoja = h
            pdfURL = PDFExport.render(h, nombre: L.t("Saldos-por-fondo-", "Fund-balances-")
                                      + r.periodo.replacingOccurrences(of: " ", with: "-"))
        }
        .hojaDocumento()
    }
}

/// **La vista previa del comprobante de donativo entregado** (Iván, 2-nov):
/// una hoja, con «Compartir» para imprimirla o mandarla.
struct DonativoEntregadoPDFSheet: View {
    let hoja: DonativoEntregadoHojaPDF
    @Environment(\.dismiss) private var dismiss
    @State private var pdfURL: URL?

    var body: some View {
        NavigationStack {
            ScrollView {
                HojaCartaEscalada { hoja }
                    .shadow(color: .black.opacity(0.15), radius: 12, y: 4)
                    .padding(Esp.panel)
            }
            .background(Color(.systemGroupedBackground))
            .scrollEdgeEffectStyle(.soft, for: .all)
            .navigationTitle(L.t("Donativo entregado", "Donation given"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L.t("Cerrar", "Close")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if let pdfURL {
                        ShareLink(item: pdfURL) {
                            Label(L.t("Compartir", "Share"), systemImage: "square.and.arrow.up")
                        }
                        .tint(Paleta.brand)
                    }
                }
            }
        }
        .onAppear { pdfURL = PDFExport.render(hoja, nombre: DonativoEntregadoHojaPDF.nombreArchivo(hoja.m)) }
        .hojaDocumento()
    }
}

/// **La vista previa del PDF del presupuesto** (P6), contra lo real o en
/// propuesta: la hoja ya armada entra hecha, porque las dos vienen de sitios
/// distintos (P1, Reportes y P4).
struct PresupuestoPDFSheet: View {
    /// La hoja y el nombre del archivo, con identidad para `.sheet(item:)`.
    struct Pedido: Identifiable {
        let id = UUID()
        let hoja: PresupuestoHojaPDF
        let nombre: String
    }
    let pedido: Pedido
    private var hoja: PresupuestoHojaPDF { pedido.hoja }
    private var nombre: String { pedido.nombre }
    @Environment(\.dismiss) private var dismiss
    @State private var pdfURL: URL?

    var body: some View {
        NavigationStack {
            ScrollView { PaginasPrevia(hoja: hoja) }
                .background(Color(.systemGroupedBackground))
                .scrollEdgeEffectStyle(.soft, for: .all)
                .navigationTitle(L.t("Vista previa PDF", "PDF preview"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(L.t("Cerrar", "Close")) { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        if let pdfURL {
                            ShareLink(item: pdfURL) {
                                Label(L.t("Compartir", "Share"), systemImage: "square.and.arrow.up")
                            }
                            .tint(Paleta.brand)
                        }
                    }
                }
        }
        .onAppear { pdfURL = PDFExport.render(hoja, nombre: nombre) }
        .hojaDocumento()
    }
}
