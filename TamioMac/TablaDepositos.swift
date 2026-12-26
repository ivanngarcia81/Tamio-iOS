import SwiftUI
import AppKit

/// **Depósitos.** Las seis columnas de la maqueta: Fecha, Cuenta, Folios,
/// Movimientos, Estado e Importe.
///
/// Lo que la maqueta llama "deposits" son los CORTES: el acto de juntar los
/// movimientos de un periodo, sacarlos de la caja y llevarlos al banco.
struct TablaDepositos: View {
    let vm: DepositosViewModel
    @Environment(EstadoVentana.self) private var estado
    @Binding var seleccion: Set<Corte.ID>
    /// «Visto en el banco» (M4): la columna Banco, solo con un banco conectado.
    @State private var marcas = MarcasBancoMac.compartido
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?
    @State private var orden = [KeyPathComparator(\Corte.registro.fecha, order: .reverse)]
    /// El corte que se está viendo en papel. `item:` y no un booleano, como en
    /// Actas: la hoja no puede abrirse antes de tener el corte.
    @State private var corteEnPDF: Corte?

    /// En caja y depositados juntos: aquí no hay pestañas, y el estado es una columna.
    private var filas: [Corte] { vm.todos.sorted(using: orden) }

    /// **A media pantalla la tabla suelta una columna y estrecha el resto**
    /// (handoff 9: «a 900 pt cada tabla suelta la columna que ya está en el
    /// inspector»). `Table` nace en el ancho ideal de sus columnas y no las
    /// encoge, así que por debajo de esa suma las últimas quedaban fuera de la
    /// vista. `ViewThatFits` y no medir el ancho, como en `TablaMovimientos`.
    private var anchoCompleto: CGFloat { (48 + 300 + 140 + 108 + 136 + 140 + (conBanco ? 90 + 17 : 0) + 6 * 17 + 32) * Letra.escala }
    private var conBanco: Bool { marcas.hayBanco && Permisos.vigentes(sesion).veBanco }

    var body: some View {
        VStack(spacing: 14) {
            FranjaKPIMac(kpis: kpis)
            ViewThatFits(in: .horizontal) {
                tabla(estrecha: false)
                    .frame(minWidth: 0, idealWidth: anchoCompleto, maxWidth: .infinity, maxHeight: .infinity)
                tabla(estrecha: true)
            }
            .tablaEnTarjetaMac()
            .frame(maxHeight: AltoTablaMac.para(filas: filas.count, alto: max(estado.altoDeFila, Letra.pt(50))))
            Spacer(minLength: 0)
        }
        .margenPantallaMac()
        .sheet(item: $corteEnPDF) { c in
            VistaPreviaCorteMac(corte: c)
        }
    }

    /// Lo que sigue en caja, lo que hay que llevar al banco y lo depositado
    /// este mes (8e).
    private var kpis: [KPIMac] {
        let enCaja = vm.todos.filter { $0.estado == .pendiente }
        let porDepositar = enCaja.reduce(0) { $0 + $1.suma }
        let depositado = Corte.depositadoEsteMes(vm.todos)
        return [
            KPIMac(rotulo: L.t("En caja", "In the cash box"),
                   valor: enCaja.count == 1 ? L.t("1 lote", "1 batch") : L.t("\(enCaja.count) lotes", "\(enCaja.count) batches"),
                   color: enCaja.isEmpty ? .primary : Paleta.aviso),
            KPIMac(rotulo: L.t("Por depositar", "To deposit"), valor: Money.fmt(porDepositar),
                   detalle: !enCaja.isEmpty && porDepositar == 0
                       ? L.t("Los lotes en caja están vacíos", "The batches in the box are empty") : nil),
            KPIMac(rotulo: L.t("Depositado este mes", "Deposited this month"), valor: Money.fmt(depositado)),
        ]
    }

    private func tabla(estrecha: Bool) -> some View {
        Table(filas, selection: $seleccion, sortOrder: $orden) {

            // El día grande y la cuenta con su detalle debajo (8e).
            TableColumn("", value: \.registro.fecha) { c in
                Group {
                    if let d = Fechas.desdeTexto(c.registro.fecha) {
                        DiaMac(fecha: d, enUTC: true)
                    } else {
                        Text("—").foregroundStyle(.secondary)
                    }
                }
                // El alto de fila se fija en la primera columna: `Table` no
                // tiene ajuste propio y la fila mide lo que su celda más alta.
                .frame(height: max(estado.altoDeFila, Letra.pt(50)))
            }
            .anchoTamio(min: 44, ideal: 48, max: 56)

            TableColumn(L.t("Cuenta", "Bank account"), value: \.registro.cuenta) { c in
                CeldaPrincipalMac(
                    glifo: GlifoMac(simbolo: "building.columns",
                                    tinta: c.estado == .pendiente ? Paleta.aviso : Paleta.brand,
                                    relleno: c.estado == .pendiente ? Paleta.avisoFill : Paleta.brandFill),
                    titulo: c.registro.cuenta.isEmpty ? "—" : c.registro.cuenta,
                    detalle: c.titulo)
            }
            .anchoTamio(min: 160, ideal: !estrecha ? 300 : conBanco ? 180 : 220)

            // Los folios ya salen en el inspector: es la que se suelta.
            if !estrecha {
                TableColumn(L.t("Folios", "Folios"), value: \.rangoDeFolios) { c in
                    Text(c.rangoDeFolios)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .anchoTamio(min: 110, ideal: 140, max: 200)
            }

            // También está en el inspector. Con el banco conectado hay una
            // columna más, y a 1280 el Monto se quedaba fuera de la vista.
            if !(estrecha && conBanco) {
                TableColumn(L.t("Partidas", "Items"), value: \.cuantosMovimientos) { c in
                    Text("\(c.cuantosMovimientos)")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .anchoTamio(min: 56, ideal: estrecha ? 64 : 108, max: 150)
            }

            TableColumn(L.t("Estado", "Status"), value: \.ordenDeEstado) { c in
                let (texto, tinta) = c.pastilla
                PildoraMac(texto: texto, tono: tinta == Paleta.aviso ? .aviso : .ok)
            }
            .anchoTamio(min: 104, ideal: estrecha ? 118 : 136, max: 190)

            if conBanco {
                TableColumn(L.t("Banco", "Bank")) { c in
                    let d = c.deposito?.id ?? ""
                    CeldaBancoMac(linea: marcas.vistos[d], sinLlegar: marcas.sinLlegar.contains(d))
                }
                .anchoTamio(min: 70, ideal: 90, max: 130)
            }

            TableColumn(L.t("Monto", "Amount"), value: \.suma) { c in
                Text(Money.fmt(c.suma))
                    .font(.sistema(size: 14, weight: .bold))
                    .monospacedDigit()
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .anchoTamio(min: 100, ideal: estrecha ? 112 : 140, max: 190)
        }
        // **Sin rayas alternas.** `alternatesRowBackgrounds` las pinta en
        // TODO el alto de la tabla, también donde no hay datos: con dos filas
        // en pantalla la ventana se llenaba de renglones rayados vacíos.
        .tableStyle(.inset)
        .alternatingRowBackgrounds(.disabled)
        // **El papel del corte, desde el menú de la fila y con doble clic.**
        // La tabla no tiene un detalle propio donde poner el botón —el
        // inspector es de `VentanaPrincipal`—, y el menú contextual es donde
        // el Mac busca "qué puedo hacer con esto". Solo con UNA fila: un PDF
        // es de un corte, y con seis seleccionados habría que elegir cuál sin
        // decirlo. Solo lee: no hay nada aquí que marque o mueva dinero.
        .contextMenu(forSelectionType: Corte.ID.self) { ids in
            if ids.count == 1, let c = filas.first(where: { ids.contains($0.id) }) {
                Button(L.t("Vista previa PDF", "PDF preview")) { corteEnPDF = c }
            }
        } primaryAction: { ids in
            if ids.count == 1, let c = filas.first(where: { ids.contains($0.id) }) {
                corteEnPDF = c
            }
        }
    }
}

// MARK: - Vista previa del PDF

/// **La hoja del corte a tamaño de papel, con su botón de compartir.**
///
/// La contraparte de `DocumentoPDFSheet` del iPhone, que el Mac no compila.
/// Sigue a `VistaPreviaActaMac` (`PantallaActas.swift`): a escala 1 porque la
/// ventana da los 612 puntos, y el PDF sale de la MISMA `CorteHojaPDF` que se
/// ve — lo que se mira es lo que se comparte.
private struct VistaPreviaCorteMac: View {
    let corte: Corte

    @Environment(\.dismiss) private var dismiss
    @State private var ancla = AnclaCompartir()

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text(L.t("Vista previa PDF · \(corte.titulo)", "PDF preview · \(corte.titulo)"))
                    .font(.sistema(size: 13, weight: .semibold))
                    .lineLimit(1)
                Spacer(minLength: 0)
                Button {
                    compartir()
                } label: {
                    Label(L.t("Compartir", "Share"), systemImage: "square.and.arrow.up")
                }
                .background(VistaAncla(ancla: ancla))
                Button(L.t("Cerrar", "Close")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .overlay(alignment: .bottom) { Divider() }

            ScrollView {
                // **Una hoja por página, con aire entre ellas**, como la hoja
                // de culto: la hoja ya viene repartida en páginas carta, y
                // pegadas una debajo de otra no se veía dónde cortaba.
                let hoja = CorteHojaPDF(corte: corte)
                VStack(spacing: 20) {
                    ForEach(0..<hoja.numeroDePaginas, id: \.self) { i in
                        hoja.pagina(i)
                            .compositingGroup()  // una sombra para el papel, no una por texto
                            .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
                    }
                }
                .padding(28)
                .frame(maxWidth: .infinity)
            }
            .background(Color.suelo)
        }
        // El ancho de la carta más sus márgenes: la hoja nunca se recorta.
        .frame(minWidth: PDFExport.anchoCarta + 56 + 40, idealWidth: Letra.pt(760),
               minHeight: 560, idealHeight: 820)
    }

    /// Se genera al pulsar y no al abrir: si el corte cambia con la hoja
    /// abierta, lo que se comparte es la hoja que se está viendo.
    private func compartir() {
        guard let url = PDFExport.render(CorteHojaPDF(corte: corte),
                                         nombre: CorteHojaPDF.nombreArchivo(corte)),
              let vista = ancla.vista else { return }
        NSSharingServicePicker(items: [url])
            .show(relativeTo: vista.bounds, of: vista, preferredEdge: .minY)
    }
}

extension Corte {
    var cuantosMovimientos: Int { movimientos.count }
    /// **Lo que va al banco, igual que en el iPhone y en el PDF**: efectivo y
    /// cheques. Sumaba todo, así que una transferencia metida en el corte
    /// salía aquí como dinero depositado y la cifra no era la del depósito.
    var suma: Centavos { montoTotal }

    /// La fecha del corte pasa a ser la del depósito al registrarlo.
    static func depositadoEsteMes(_ cortes: [Corte]) -> Centavos {
        let mes = Fechas.claveMes(Date())
        return cortes
            .filter { $0.estado == .depositado && $0.registro.fecha.hasPrefix(mes) }
            .reduce(0) { $0 + $1.suma }
    }

    /// "1042–1051". **Del primero al último de verdad**, no del orden en que
    /// vengan: un corte se cuadra contra el talonario, y para eso hacen falta
    /// los dos extremos. **Y por su número, no como texto**: "100" va antes que
    /// "99" letra a letra, y al pasar de cien salía «100–99».
    var rangoDeFolios: String {
        let folios = movimientos.map(\.folio).filter { !$0.isEmpty }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        guard let primero = folios.first, let ultimo = folios.last else { return "—" }
        return primero == ultimo ? primero : "\(primero)–\(ultimo)"
    }

    /// Primero lo que sigue en la caja: es lo que hay que llevar al banco.
    var ordenDeEstado: Int { estado == .pendiente ? 0 : 1 }

    var pastilla: (String, Color) {
        // **"Por revisar" gana a "Depositado".** Un corte con movimientos
        // señalados no está cerrado aunque el dinero ya esté en el banco, y
        // enseñarlo en verde diría que no queda nada que hacer.
        //
        // Pero solo los SUYOS: `porRevisar` cuenta los ingresos señalados que
        // no están en ningún corte, que es un aviso para lo que falta por
        // llevar. En uno ya depositado pondría la misma cifra en todas las filas.
        let n = estado == .depositado ? movimientos.filter(\.marcadoPendiente).count : porRevisar
        if n > 0 {
            return (L.t("\(n) por revisar", "\(n) to review"), Paleta.aviso)
        }
        return estado == .pendiente
            ? (L.t("En caja", "In the cash box"), Paleta.aviso)
            : (L.t("Depositado", "Deposited"), Paleta.brand)
    }
}
