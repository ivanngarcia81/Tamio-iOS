import SwiftUI

/// Detalle de un corte de caja (depósito): cabecera con estado, tres chips KPI,
/// checklist "Antes de depositar", movimientos en caja, y la tarjeta "Se
/// registrará así" con la ficha del banco. Los botones se cablean por
/// callbacks; la vista padre los enruta al ViewModel/repositorio.
struct CorteDetalle: View {
    let corte: Corte
    var cuentas: [String] = []
    var onNuevoCorte: (() -> Void)? = nil
    var libres: [Movimiento] = []
    var onAgregarAlCorte: (([String]) -> Void)? = nil
    var onQuitarDelCorte: ((String) -> Void)? = nil
    var onAsignarCuenta: ((String) -> Void)? = nil
    var onAgregarCuenta: ((String) -> Void)? = nil
    var onCambiarPeriodo: ((String) -> Void)? = nil
    var onCambiarFecha: ((Date) -> Void)? = nil
    var onRegistrarDeposito: ((DepositoBancario) -> Void)? = nil
    var onIrAPorRevisar: (() -> Void)? = nil
    var candidatosFirma: [(nombre: String, cargo: String)] = []
    var onFirmar: ((_ nombre: String, _ rol: String?,
                    _ modo: ModoSegundaFirma, _ conteo: Centavos?) -> Void)? = nil
    var onDescuadre: ((Centavos) -> Void)? = nil
    var onQuitarFirma: (() -> Void)? = nil
    var onPedirSegundaFirma: ((Bool) -> Void)? = nil

    @State private var mostrarRegistro = false
    @State private var mostrarNuevoMovimiento = false
    @State private var mostrarNuevaCuenta = false
    @State private var mostrarFecha = false
    @State private var mostrarFirma = false
    @State private var nombreCuenta = ""
    @State private var fechaEditada = Date()
    /// El corte que se está viendo en papel. `item:` y no `isPresented:`: con
    /// un booleano la hoja puede presentarse antes de tener el dato y salir en
    /// blanco (se vio con el CSV de Informes; ver `ActasView`).
    @State private var corteEnPDF: Corte?
    /// C12c: depositado en un mes cerrado. Uno abierto no, aunque lleve su
    /// fecha: se deposita en el mes que sigue.
    @State private var candado = CandadoDeMeses.compartido
    private var mesDelDeposito: String { String(FechasCierre.dia(corte.registro.fecha).prefix(7)) }
    private var cerrado: Bool { !corte.sinDepositar && candado.bloqueado(periodo: mesDelDeposito) }
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        ScrollView {
            if sizeClass != .compact {
                ancho.padding(Esp.panel)
            } else {
                VStack(alignment: .leading, spacing: 20) {
                    cabecera
                    if cerrado { FranjaMesCerrado(periodo: mesDelDeposito, caso: .corte) }
                    // 4a: antes de las firmas, para que quien firma segundo vea
                    // que el banco ya lo recibió (o con cuánto de diferencia).
                    if let deposito = corte.deposito, let visto = VistoEnBanco.para(deposito.id) {
                        VistoEnBanco(linea: visto, monto: deposito.monto)
                    }
                    chips
                    // En iPhone el botón vive fijo abajo (`barraDepositar`), y la
                    // ficha del banco sube ANTES de "Se registrará así": antes
                    // quedaba debajo del botón, así que se podía confirmar el
                    // depósito sin haber visto que existía la opción de adjuntar.
                    columnaIzquierda
                    tarjetaSegundaFirma
                    tarjetaFicha
                    tarjetaRegistro
                }
                .padding(Esp.panel)
            }
        }
        .colchonInferior()
        .safeAreaInset(edge: .bottom) { barraDepositar }
        .background(Color(.systemGroupedBackground))
        .scrollEdgeEffectStyle(.soft, for: .all)
        .sheet(isPresented: $mostrarNuevoMovimiento) {
            ElegirMovimientosView(libres: libres) { ids in
                onAgregarAlCorte?(ids)
            }
        }
        .alert(L.t("Cuenta nueva", "New account"), isPresented: $mostrarNuevaCuenta) {
            TextField(L.t("Banco y últimos dígitos", "Bank and last digits"), text: $nombreCuenta)
            Button(L.t("Agregar", "Add")) {
                onAgregarCuenta?(nombreCuenta)
                nombreCuenta = ""
            }
            Button(L.t("Cancelar", "Cancel"), role: .cancel) { nombreCuenta = "" }
        } message: {
            Text(L.t("Por ejemplo «Chase ··7730». Se asigna a este corte.",
                     "For example “Chase ··7730”. It will be assigned to this batch."))
        }
        .sheet(isPresented: $mostrarRegistro) {
            RegistrarDepositoView(corte: corte) { deposito in
                onRegistrarDeposito?(deposito)
            }
        }
        .sheet(isPresented: $mostrarFecha) { hojaFecha }
        // La hoja de siempre de los documentos: previa escalada y Compartir,
        // que genera el PDF con la MISMA vista que se ve. Solo lee el corte.
        .sheet(item: $corteEnPDF) { c in
            DocumentoPDFSheet(titulo: L.t("Vista previa PDF", "PDF preview"),
                              nombreArchivo: CorteHojaPDF.nombreArchivo(c)) {
                CorteHojaPDF(corte: c)
            }
        }
        // A pantalla entera, no en hoja: en el iPad la hoja dejaba ver detrás
        // el total del corte (arriba a la derecha y en la tarjeta de la
        // lista), que es justo lo que quien cuenta no debe ver (23-oct).
        .fullScreenCover(isPresented: $mostrarFirma) {
            SegundaFirmaView(corte: corte, candidatos: candidatosFirma) { nombre, rol, modo, conteo in
                onFirmar?(nombre, rol, modo, conteo)
            } onDescuadre: { conteo in
                onDescuadre?(conteo)
            }
        }
    }

    // MARK: - iPad (handoff 6, 4f)

    /// **El corte en el iPad, de arriba abajo en una columna** (handoff 6,
    /// 4f). Lo que pedía el checklist «Antes de depositar» se reparte donde se
    /// resuelve: el dinero que falta, como sugerencia dentro de «Este
    /// depósito»; el periodo, con su nota en «Se registrará como». Solo los
    /// avisos que piden algo —sin cuenta, movimientos por revisar— conservan
    /// su tarjeta.
    private var ancho: some View {
        VStack(alignment: .leading, spacing: 16) {
            cabeceraAncha
            if cerrado { FranjaMesCerrado(periodo: mesDelDeposito, caso: .corte) }
            if let deposito = corte.deposito, let visto = VistoEnBanco.para(deposito.id) {
                VistoEnBanco(linea: visto, monto: deposito.monto)
            }
            tarjetaEsteDeposito
            let avisos = corte.chequeos.filter { $0.tipo == .aviso }
            if !avisos.isEmpty {
                Tarjeta {
                    VStack(alignment: .leading, spacing: 16) {
                        TituloSeccion(texto: L.t("ANTES DE DEPOSITAR", "BEFORE DEPOSITING"))
                        ForEach(avisos) { filaChequeo($0) }
                    }
                }
            }
            if !corte.movimientos.isEmpty { tarjetaMovimientos }
            tarjetaRegistroAncha
            tarjetaFirmaYFicha
        }
    }

    /// Las pastillas arriba y el monto en grande al lado del nombre. «Nuevo
    /// corte» ya está en la barra (el `+`), y el PDF sube a «Este depósito».
    private var cabeceraAncha: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                if corte.sinDepositar {
                    pastilla(L.t("Sin depositar", "Not deposited"), Paleta.aviso)
                } else {
                    pastilla(L.t("Depositado", "Deposited"), Paleta.brand)
                }
                pastilla(corte.sinCuenta ? L.t("Sin cuenta asignada", "No account assigned") : corte.registro.cuenta,
                         .secondary)
                pastilla(L.t("\(corte.cuantos) entrada\(corte.cuantos == 1 ? "" : "s")",
                             "\(corte.cuantos) entr\(corte.cuantos == 1 ? "y" : "ies")"), .secondary)
            }
            HStack(alignment: .lastTextBaseline, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(corte.titulo).font(.largeTitle.weight(.heavy))
                        .fixedSize(horizontal: false, vertical: true)
                    if !corte.descripcion.isEmpty {
                        Text(corte.descripcion).font(.body).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 8)
                AmountText(cents: corte.montoTotal, size: 40,
                           color: corte.montoTotal == 0 ? .secondary : .primary)
                    .layoutPriority(1)
            }
        }
    }

    private func pastilla(_ texto: String, _ color: Color) -> some View {
        Text(texto)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(color == .secondary ? Color.secondary : color)
            .lineLimit(1)
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background((color == .secondary ? Color(.tertiarySystemFill) : color.opacity(0.15)), in: Capsule())
    }

    private var tarjetaEsteDeposito: some View {
        Tarjeta {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    TituloSeccion(texto: L.t("ESTE DEPÓSITO", "THIS DEPOSIT"))
                    Spacer()
                    Button { corteEnPDF = corte } label: {
                        Label(L.t("Vista PDF", "PDF preview"), systemImage: "doc.text")
                            .font(.subheadline.weight(.medium))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Paleta.enlace)
                }
                VStack(alignment: .leading, spacing: 0) {
                    // **En un corte ya depositado no hay nada «en mano» ni
                    // «listo»:** el efectivo suelto de la iglesia no es de este
                    // corte, y decía «de $930.00 sin depositar en mano» y «Listo
                    // para depositar» junto a «Visto en el banco».
                    filaChip(L.t("Efectivo", "Cash"),
                             monto: corte.efectivoSeleccionado,
                             sub: corte.sinDepositar
                                ? L.t("de \(Money.fmt(corte.efectivoEnCaja)) sin depositar en mano",
                                      "of \(Money.fmt(corte.efectivoEnCaja)) undeposited on hand")
                                : nil)
                    Divider()
                    filaChip(L.t("Cheques (\(corte.chequesCount))", "Checks (\(corte.chequesCount))"),
                             monto: corte.chequesMonto,
                             sub: corte.chequesCount == 0 ? nil
                                : L.t("Se depositan con la misma ficha", "Deposited on the same slip"))
                    Divider()
                    filaChip(corte.sinDepositar ? L.t("Listo para depositar", "Ready to deposit")
                                                : L.t("Depositado", "Deposited"),
                             monto: corte.listoParaDepositar, sub: nil, destacada: true)
                }
                if corte.sinDepositar, !sugeridos.isEmpty { sugerencia }
            }
        }
    }

    /// El dinero en mano que no está en ningún corte: efectivo y cheques, que
    /// son los que se llevan al banco en una ficha. Una transferencia ya está
    /// en el banco y no se «mete» en nada.
    private var sugeridos: [Movimiento] {
        libres.filter { $0.esEfectivo || $0.esCheque }
    }

    /// **La sugerencia de «Este depósito»**, con la forma del «Crear gasto»
    /// del Banco (handoff 4): qué hay, por qué se propone, y el botón que lo
    /// hace de un toque. «Elegir cuáles» abre la misma hoja de siempre.
    private var sugerencia: some View {
        let lista = sugeridos
        let total = lista.reduce(0) { $0 + $1.monto }
        let n = lista.count
        let todoEfectivo = lista.allSatisfy(\.esEfectivo)
        let titulo = todoEfectivo ? L.t("Meter el efectivo sin depositar", "Add the undeposited cash")
                                  : L.t("Meter el dinero sin depositar", "Add the undeposited money")
        let entradas = L.t("\(n) entrada\(n == 1 ? "" : "s") en mano", "\(n) entr\(n == 1 ? "y" : "ies") on hand")
        let porque = corte.movimientos.isEmpty
            ? L.t("El corte está vacío y hay \(entradas) que no \(n == 1 ? "está" : "están") en ningún corte.",
                  "The batch is empty and there \(n == 1 ? "is" : "are") \(entradas) that \(n == 1 ? "isn't" : "aren't") in any batch.")
            : L.t("Hay \(entradas) que no \(n == 1 ? "está" : "están") en ningún corte.",
                  "There \(n == 1 ? "is" : "are") \(entradas) that \(n == 1 ? "isn't" : "aren't") in any batch.")
        let dia = L.formateador("d MMM")
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "plus").font(.system(size: 15, weight: .bold)).foregroundStyle(Paleta.sobreRelleno)
                    .frame(width: 34, height: 34).background(Paleta.brand, in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) { Text(titulo).font(.title3.weight(.semibold)); etiquetaSugerido }
                        VStack(alignment: .leading, spacing: 4) { Text(titulo).font(.title3.weight(.semibold)); etiquetaSugerido }
                    }
                    Text(porque).font(.subheadline).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Grid(alignment: .topLeading, horizontalSpacing: 16, verticalSpacing: 12) {
                GridRow {
                    ForEach(lista.prefix(4)) { m in
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(Catalogos.etiquetaDeCategoria(m.categoria)) · \(dia.string(from: m.fecha))")
                                .font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                            // Un renglón: en una ficha estrecha la cifra se partía
                            // en «$200.0 / 0».
                            Text(Money.fmt(m.monto)).font(.body.weight(.semibold)).monospacedDigit()
                                .lineLimit(1).minimumScaleFactor(0.7)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                if n > 4 {
                    GridRow {
                        Text(L.t("y \(n - 4) más", "and \(n - 4) more"))
                            .font(.footnote).foregroundStyle(.secondary)
                            .gridCellColumns(min(n, 4))
                    }
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            // Lado a lado si caben; si no, uno bajo el otro, antes que partir
            // «Agregar $930.00» en dos renglones.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { botonAgregar(lista, total); botonElegir }
                VStack(alignment: .leading, spacing: 10) { botonAgregar(lista, total); botonElegir }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Paleta.brand.opacity(0.07), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
            .strokeBorder(Paleta.brand.opacity(0.35), lineWidth: 1.5))
    }

    private func botonAgregar(_ lista: [Movimiento], _ total: Centavos) -> some View {
        Button { onAgregarAlCorte?(lista.map(\.id)) } label: {
            Text(L.t("Agregar \(Money.fmt(total))", "Add \(Money.fmt(total))"))
                .fontWeight(.semibold).lineLimit(1).padding(.horizontal, 8).padding(.vertical, 4)
        }
        .buttonStyle(.glassProminent).tint(Paleta.brand)
    }

    private var botonElegir: some View {
        Button { mostrarNuevoMovimiento = true } label: {
            Label(L.t("Elegir cuáles", "Choose which"), systemImage: "line.3.horizontal")
                .lineLimit(1).padding(.horizontal, 4).padding(.vertical, 4)
        }
        .buttonStyle(.glass)
    }

    private var etiquetaSugerido: some View {
        Text(L.t("Sugerido", "Suggested")).font(.footnote.weight(.semibold)).foregroundStyle(Paleta.brand)
            .padding(.horizontal, 8).padding(.vertical, 2)
            .background(Paleta.brand.opacity(0.14), in: Capsule())
    }

    private var tarjetaMovimientos: some View {
        Tarjeta {
            VStack(alignment: .leading, spacing: 12) {
                TituloSeccion(texto: L.t("ENTRADAS DEL CORTE", "ENTRIES IN THIS DEPOSIT"))
                ForEach(Array(corte.movimientos.enumerated()), id: \.element.id) { i, m in
                    filaMovimiento(m)
                    if i < corte.movimientos.count - 1 { Divider() }
                }
            }
        }
    }

    /// Cuenta, fecha, periodo y monto en dos columnas, y el botón con la razón
    /// al lado cuando está apagado: un botón gris sin explicación parece roto.
    private var tarjetaRegistroAncha: some View {
        Tarjeta {
            VStack(alignment: .leading, spacing: 14) {
                TituloSeccion(texto: L.t("SE REGISTRARÁ COMO", "WILL BE RECORDED AS"))
                Grid(alignment: .topLeading, horizontalSpacing: 20, verticalSpacing: 12) {
                    GridRow {
                        campo(L.t("Cuenta", "Account")) {
                            if cuentas.isEmpty || !corte.sinDepositar {
                                valorCampo(corte.registro.cuenta, editable: false)
                            } else {
                                menuCuentas { valorCampo(corte.registro.cuenta, editable: true) }
                            }
                        }
                        campo(L.t("Fecha", "Date")) {
                            if corte.sinDepositar {
                                Button { mostrarFecha = true } label: {
                                    valorCampo(Fechas.diaLegible(corte.registro.fecha), editable: true)
                                }
                                .buttonStyle(.plain)
                            } else {
                                valorCampo(Fechas.diaLegible(corte.registro.fecha), editable: false)
                            }
                        }
                    }
                    GridRow {
                        campo(L.t("Periodo contable", "Accounting period"),
                              nota: corte.sinDepositar
                                ? L.t("Suma al periodo que elijas, no a la fecha del banco.",
                                      "Adds to the period you pick, not the bank date.") : nil) {
                            if corte.sinDepositar {
                                menuPeriodos { valorCampo(periodoTexto, editable: true) }
                            } else {
                                valorCampo(periodoTexto, editable: false)
                            }
                        }
                        campo(L.t("Monto", "Amount")) {
                            valorCampo(Money.fmt(corte.montoTotal), editable: false)
                        }
                    }
                }
                if corte.sinDepositar {
                    HStack(spacing: 14) {
                        botonDepositar(ancho: false)
                        if let razon = razonApagado {
                            Text(razon).font(.subheadline).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
        }
    }

    /// Un corte sin periodo guardado salía con el campo en blanco —también
    /// en el teléfono—, y un hueco no se lee como algo que tocar.
    private var periodoTexto: String {
        let p = Fechas.periodoLegible(corte.registro.periodo)
        return p.isEmpty ? L.t("Elegir periodo", "Pick a period") : p
    }

    private var razonApagado: String? {
        if corte.sinCuenta {
            return L.t("Se activa cuando elijas la cuenta.", "Turns on once you pick the account.")
        }
        if corte.montoTotal == 0 {
            return L.t("Se activa cuando el corte tenga dinero.", "Turns on once the batch has money.")
        }
        return nil
    }

    private func campo<V: View>(_ rotulo: String, nota: String? = nil,
                                @ViewBuilder _ valor: () -> V) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(rotulo).font(.footnote).foregroundStyle(.secondary)
            valor()
            if let nota {
                Text(nota).font(.footnote).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Verde lo que se puede cambiar, como en «Registrar depósito».
    private func valorCampo(_ texto: String, editable: Bool) -> some View {
        Text(texto).font(.body.weight(.semibold)).monospacedDigit()
            .foregroundStyle(editable ? Paleta.brand : .primary)
            .lineLimit(1)
    }

    /// **La segunda firma y el recibo, en una tarjeta.** Los dos son lo que
    /// pasa alrededor del depósito —quién más cuenta, qué papel trae el
    /// banco—, y juntos dejan el corte entero a la vista.
    private var tarjetaFirmaYFicha: some View {
        Tarjeta {
            VStack(alignment: .leading, spacing: 0) {
                if corte.dobleFirmaPedida || corte.sinDepositar {
                    HStack(spacing: 12) {
                        iconoFila("person.2")
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L.t("Segunda firma", "Second signature")).font(.body.weight(.semibold))
                            Text(L.t("Otra persona cuenta sin ver el total; Tamio compara.",
                                     "Someone else counts without seeing the total; Tamio compares."))
                                .font(.subheadline).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 8)
                        if corte.sinDepositar, let onPedirSegundaFirma {
                            Toggle("", isOn: Binding(get: { corte.dobleFirmaPedida },
                                                     set: { onPedirSegundaFirma($0) }))
                                .labelsHidden().tint(Paleta.brand)
                        }
                    }
                    .padding(.vertical, 12)
                    if corte.dobleFirmaPedida {
                        VStack(alignment: .leading, spacing: 10) { estadoFirma }
                            .padding(.bottom, 12).padding(.leading, 46)
                    }
                    Divider()
                }
                HStack(alignment: .top, spacing: 12) {
                    iconoFila("camera")
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L.t("Ficha del banco", "Bank slip")).font(.body.weight(.semibold))
                        Text(textoFicha).font(.subheadline)
                            .foregroundStyle(corte.deposito?.reciboSinSubir == true ? Paleta.aviso : .secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 12)
            }
        }
    }

    private var textoFicha: String {
        guard let dep = corte.deposito else {
            return L.t("Se pide al marcar depositado: la foto se toma en el banco.",
                       "Asked for when marking it deposited: the photo is taken at the bank.")
        }
        var t = !dep.tieneRecibo
            ? L.t("Este depósito se registró sin recibo.", "This deposit was recorded without a receipt.")
            : dep.reciboSinSubir
                ? L.t("Guardada en el teléfono · sube cuando haya señal", "Saved on the phone · uploads when there's signal")
                : L.t("Guardada", "Saved")
        if !dep.referencia.isEmpty { t += " · " + L.t("Referencia \(dep.referencia)", "Reference \(dep.referencia)") }
        return t
    }

    private func iconoFila(_ simbolo: String) -> some View {
        Image(systemName: simbolo).font(.system(size: 15, weight: .semibold))
            .foregroundStyle(.secondary)
            .frame(width: 34, height: 34)
            .background(Color(.tertiarySystemFill), in: Circle())
            .accessibilityHidden(true)
    }

    // MARK: - Cabecera

    private var cabecera: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(corte.titulo).font(.title.weight(.bold))
                Spacer()
                // `.glass` como los demás botones de barra de la app: era el
                // único `.bordered` con tinte gris, y encima queda justo sobre
                // "Marcar depositado", que sí puede estar apagado — los dos se
                // leían igual de muertos. Pesa menos que la acción principal
                // por la tipografía y por no ocupar el ancho, no por el gris.
                Button { onNuevoCorte?() } label: {
                    Label(L.t("Nuevo corte", "New batch"), systemImage: "plus").font(.subheadline)
                }
                .buttonStyle(.glass)
                .tint(Color.secondary)
            }
            // **El papel del corte**, debajo del título y no al lado de "Nuevo
            // corte": dos botones en esa fila le quitan al H1 el ancho que ya
            // le falta en un iPhone (el chip se bajó por lo mismo). Sirve en
            // cualquier estado —sin depositar lleva la ficha
            // en blanco para el banco; depositado, el comprobante con los
            // datos del depósito—, así que no se esconde nunca.
            Button { corteEnPDF = corte } label: {
                Label(L.t("Vista previa PDF", "PDF preview"), systemImage: "doc.richtext")
                    .font(.subheadline)
            }
            .buttonStyle(.glass)
            .tint(Color.secondary)
            // El chip en línea con el H1 partía el título en dos renglones.
            if corte.sinDepositar {
                Pill(texto: L.t("Sin depositar", "Not deposited"), color: Paleta.aviso)
            }
            Text(corte.descripcion).font(.subheadline).foregroundStyle(.secondary)
        }
    }

    // MARK: - Chips KPI

    private var chips: some View {
        Tarjeta {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    TituloSeccion(texto: L.t("EL CORTE", "THIS DEPOSIT"))
                    Spacer()
                    Text(L.t("\(corte.cuantos) movimiento\(corte.cuantos == 1 ? "" : "s")",
                             "\(corte.cuantos) entr\(corte.cuantos == 1 ? "y" : "ies")"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Paleta.brand)
                }
                .padding(.bottom, 10)

                filaChip(L.t("Efectivo seleccionado", "Cash selected"),
                         monto: corte.efectivoSeleccionado,
                         // El efectivo en caja ya no se teclea: son los ingresos
                         // en efectivo que ningún corte depositado reclama.
                         // Ya depositado, como en el iPad: nada «en caja».
                         sub: corte.sinDepositar
                            ? L.t("De \(Money.fmt(corte.efectivoEnCaja)) sin depositar en caja",
                                  "Of \(Money.fmt(corte.efectivoEnCaja)) undeposited on hand")
                            : nil)
                Divider()
                filaChip(L.t("Cheques (\(corte.chequesCount))", "Checks (\(corte.chequesCount))"),
                         monto: corte.chequesMonto,
                         sub: corte.chequesCount == 0
                            ? nil
                            : L.t("Se depositan con la misma ficha", "Deposited on the same slip"))
                Divider()
                filaChip(corte.sinDepositar ? L.t("Listo para depositar", "Ready to deposit")
                                            : L.t("Depositado", "Deposited"),
                         monto: corte.listoParaDepositar,
                         sub: nil, destacada: true)
            }
        }
    }

    private func filaChip(_ titulo: String, monto: Centavos,
                          sub: String?, destacada: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(titulo)
                    .font(destacada ? .subheadline.weight(.semibold) : .subheadline)
                    .foregroundStyle(destacada ? .primary : .secondary)
                if let sub {
                    Text(sub).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            Spacer(minLength: 10)
            AmountText(cents: monto, size: destacada ? 22 : 18,
                       color: destacada ? Paleta.brand : .primary)
        }
        .padding(.vertical, 9)
    }

    // MARK: - Columna izquierda (checklist + movimientos)

    private var columnaIzquierda: some View {
        VStack(alignment: .leading, spacing: 16) {
            Tarjeta {
                VStack(alignment: .leading, spacing: 16) {
                    TituloSeccion(texto: L.t("ANTES DE DEPOSITAR", "BEFORE DEPOSITING"))
                    ForEach(corte.chequeos) { filaChequeo($0) }
                }
            }
            Tarjeta {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        TituloSeccion(texto: L.t("MOVIMIENTOS DEL CORTE", "ENTRIES IN THIS DEPOSIT"))
                        Spacer()
                    }
                    if corte.movimientos.isEmpty {
                        Text(L.t("Este corte todavía no agrupa nada.",
                                 "This batch doesn't group anything yet."))
                            .font(.subheadline).foregroundStyle(.secondary)
                            .padding(.vertical, 4)
                    } else {
                        ForEach(Array(corte.movimientos.enumerated()), id: \.element.id) { i, m in
                            filaMovimiento(m)
                            if i < corte.movimientos.count - 1 { Divider() }
                        }
                    }
                    if corte.sinDepositar {
                        Divider()
                        Button { mostrarNuevoMovimiento = true } label: {
                            Label(L.t("Agregar dinero sin depositar", "Add undeposited money"),
                                  systemImage: "plus.circle.fill")
                                .font(.subheadline.weight(.medium))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Paleta.brand)
                        .padding(.top, 2)
                    }
                }
            }
        }
    }

    private func filaChequeo(_ c: Chequeo) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: iconoChequeo(c.tipo))
                .foregroundStyle(colorChequeo(c.tipo))
                .font(.title3)
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(c.titulo).font(.subheadline.weight(.semibold))
                    Spacer()
                    enlaceChequeo(c)
                }
                Text(c.detalle).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    /// Sin casilla de marcar: **estar en la lista ES estar en el corte**. La
    /// casilla venía de cuando el corte guardaba un `seleccionado` propio que
    /// podía contradecir a la lista; ahora sacarlo del corte es borrar la fila
    /// puente, y el movimiento vuelve a quedar libre para otro corte.
    private func filaMovimiento(_ m: Movimiento) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(m.titular).font(.subheadline.weight(.medium)).lineLimit(1)
                Text(referencia(m))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            Text(Money.fmt(m.monto)).font(.subheadline.weight(.semibold)).monospacedDigit()
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .contextMenu {
            if corte.sinDepositar {
                Button(role: .destructive) { onQuitarDelCorte?(m.id) } label: {
                    Label(L.t("Sacar del corte", "Remove from batch"), systemImage: "minus.circle")
                }
            }
        }
    }

    /// El número del cheque manda sobre todo lo demás: es lo que el banco pide
    /// en la ficha. Antes iba escondido dentro del texto de la hora.
    private func referencia(_ m: Movimiento) -> String {
        // El método leído del catálogo: el web guarda «Cash» y salía así en
        // español. Sin folio (0 o vacío) no se escribe «Folio 0».
        let forma = m.numeroCheque.map { L.t("Cheque \($0)", "Check \($0)") }
            ?? Catalogos.etiquetaDeMetodo(m.metodo)
        let folio = m.folio.isEmpty || m.folio == "0" ? nil : "Folio \(m.folio)"
        return [folio, forma.isEmpty ? nil : forma].compactMap { $0 }.joined(separator: " · ")
    }

    /// El enlace del checklist. Antes era `Text` con `Paleta.enlace` para todos
    /// menos "Asignar cuenta": "Ir a Por revisar" tenía color de enlace y no
    /// llevaba a ningún sitio, el mismo falso enlace que ya se quitó de
    /// `FieldRow` y del pie de la tarjeta "Por revisar" del Inicio.
    @ViewBuilder
    private func enlaceChequeo(_ c: Chequeo) -> some View {
        switch c.accion {
        case .asignarCuenta:
            menuCuentas { Text(c.enlace ?? "").font(.caption.weight(.semibold)) }
        case .irAPorRevisar:
            Button { onIrAPorRevisar?() } label: {
                Text(c.enlace ?? "").font(.caption.weight(.semibold))
            }
            .buttonStyle(.plain).foregroundStyle(Paleta.enlace)
        case .cambiarPeriodo:
            menuPeriodos { Text(c.enlace ?? "").font(.caption.weight(.semibold)) }
        case nil:
            EmptyView()
        }
    }

    /// El menú de cuentas, con alta incluida. Se usa en el checklist y en "Se
    /// registrará así": eran dos copias del mismo `ForEach`.
    @ViewBuilder
    private func menuCuentas<E: View>(@ViewBuilder etiqueta: () -> E) -> some View {
        Menu {
            ForEach(cuentas, id: \.self) { cta in
                Button {
                    onAsignarCuenta?(cta)
                } label: {
                    if cta == corte.registro.cuenta {
                        Label(cta, systemImage: "checkmark")
                    } else {
                        Text(cta)
                    }
                }
            }
            Divider()
            Button {
                mostrarNuevaCuenta = true
            } label: {
                Label(L.t("Otra cuenta…", "Another account…"), systemImage: "plus")
            }
        } label: {
            // **Verde de marca, no el azul de enlace.** `Paleta.enlace` es para
            // lo que lleva a otro sitio —"Abrir bandeja →", "Ver ficha"—, y
            // esto no lleva a ninguna parte: cambia un valor del corte, igual
            // que los `Picker` de "Registrar depósito". Medido sobre las dos
            // capturas, los MISMOS tres campos —cuenta, fecha y periodo— salían
            // (37,99,235) aquí y (21,122,75) allá.
            etiqueta().foregroundStyle(Paleta.brand)
        }
    }

    @ViewBuilder
    private func menuPeriodos<E: View>(@ViewBuilder etiqueta: () -> E) -> some View {
        Menu {
            ForEach(DepositosViewModel.periodosCercanos, id: \.self) { p in
                Button {
                    onCambiarPeriodo?(p)
                } label: {
                    if p == corte.registro.periodo {
                        Label(Fechas.periodoLegible(p), systemImage: "checkmark")
                    } else {
                        Text(Fechas.periodoLegible(p))
                    }
                }
            }
        } label: {
            etiqueta().foregroundStyle(Paleta.brand)   // ver `menuCuentas`
        }
    }

    private func iconoChequeo(_ t: TipoChequeo) -> String {
        switch t {
        case .aviso: return "exclamationmark.circle.fill"
        case .ok: return "checkmark.circle.fill"
        case .duda: return "questionmark.circle.fill"
        }
    }
    private func colorChequeo(_ t: TipoChequeo) -> Color {
        switch t {
        case .aviso: return Paleta.aviso
        case .ok: return Paleta.brand
        case .duda: return .secondary
        }
    }

    // MARK: - Se registrará así (iPhone)

    private var tarjetaRegistro: some View {
        Tarjeta {
            VStack(alignment: .leading, spacing: 0) {
                TituloSeccion(texto: L.t("SE REGISTRARÁ ASÍ", "WILL BE RECORDED AS"))
                    .padding(.bottom, 8)
                filaCuenta
                Divider()
                filaFecha
                Divider()
                filaPeriodo
                Divider()
                filaRegistro(L.t("Importe", "Amount"), Money.fmt(corte.montoTotal), fuerte: true)
            }
        }
    }

    /// **La segunda firma.** Solo aparece si este corte la pidió: un corte que
    /// nació sin la marca no está incompleto —esa iglesia no usa doble firma, o
    /// ese domingo no hacía falta— y anunciarlo como pendiente sería convertir
    /// una opción en un reproche.
    /// **La tarjeta se ve SIEMPRE mientras el corte no esté depositado**, con el
    /// interruptor dentro.
    ///
    /// Antes solo aparecía si `dobleFirmaPedida` ya estaba encendido, y **no
    /// había en toda la app un sitio que lo encendiera**: el único `true` vivía
    /// en los datos de ejemplo. O sea que la segunda firma funcionaba entera
    /// —el conteo a ciegas, el veredicto, quitar la firma— y no había forma de
    /// llegar a ella con datos de verdad; de paso, el aviso "Falta la segunda
    /// firma" de Por revisar no podía dispararse nunca.
    ///
    /// Enseñarla apagada es lo que la hace existir: un control interno que hay
    /// que saber que está no es un control, es un secreto.
    @ViewBuilder
    private var tarjetaSegundaFirma: some View {
        if corte.dobleFirmaPedida || corte.sinDepositar {
            Tarjeta {
                VStack(alignment: .leading, spacing: 10) {
                    TituloSeccion(texto: L.t("SEGUNDA FIRMA", "SECOND SIGNATURE"))
                    if corte.sinDepositar, let onPedirSegundaFirma {
                        Toggle(isOn: Binding(get: { corte.dobleFirmaPedida },
                                             set: { onPedirSegundaFirma($0) })) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L.t("Que otra persona cuente este dinero",
                                         "Have someone else count this money"))
                                    .font(.subheadline)
                                Text(L.t("Se le pide su cifra sin enseñarle el total, y la app compara.",
                                         "They're asked for their figure without being shown the total, and the app compares."))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .tint(Paleta.brand)
                    }
                    if corte.dobleFirmaPedida { estadoFirma }
                }
            }
        }
    }

    /// Lo que dice la firma cuando se pidió: dada, contada sin cuadrar o por
    /// dar. La usan la tarjeta del teléfono y la del iPad.
    @ViewBuilder
    private var estadoFirma: some View {
        if corte.tieneSegundaFirma {
            firmaDada
        } else if let contado = corte.segundaConteo {
            // Contó y NO cuadró: la cifra queda escrita aunque no
            // haya firma. Tirar ese número sería tirar justo el
            // dato por el que se cuenta dos veces.
            avisoFirma(.aviso,
                       L.t("No cuadra", "It does not add up"),
                       L.t("Se contó \(Money.fmt(contado)) y el corte dice \(Money.fmt(corte.montoTotal)). Quedó sin firmar.",
                           "\(Money.fmt(contado)) was counted and the batch says \(Money.fmt(corte.montoTotal)). It was left unsigned."))
            botonFirmar
        } else {
            avisoFirma(.aviso,
                       L.t("Falta la segunda firma", "Second signature missing"),
                       L.t("Este corte pidió que otra persona contara el dinero, y todavía nadie lo ha hecho.",
                           "This batch asked for someone else to count the money, and nobody has yet."))
            botonFirmar
        }
    }

    private var firmaDada: some View {
        VStack(alignment: .leading, spacing: 8) {
            avisoFirma(.ok, corte.segundaFirma ?? "", textoFirma)
            if corte.sinDepositar {
                Button(L.t("Quitar la firma", "Remove the signature")) { onQuitarFirma?() }
                    .font(.caption).buttonStyle(.borderless)
            }
        }
    }

    /// El modo se dice con sus palabras: contar el dinero y revisar el registro
    /// no son lo mismo, y confundirlos vacía el control.
    private var textoFirma: String {
        let cuando = corte.segundaFirmaEn.map { String($0.prefix(10)) } ?? ""
        if corte.modoSegundaFirma == .conteo, let c = corte.segundaConteo {
            return L.t("Contó \(Money.fmt(c)) · \(cuando)", "Counted \(Money.fmt(c)) · \(cuando)")
        }
        return L.t("Revisó el registro · \(cuando)", "Checked the record · \(cuando)")
    }

    /// `.glass` por lo mismo que "Nuevo corte": eran los dos `.bordered` con
    /// tinte gris que quedaban en la app, y este está justo debajo de un aviso
    /// naranja que dice que falta la firma — un botón que hay que pulsar no
    /// puede leerse apagado.
    private var botonFirmar: some View {
        Button { mostrarFirma = true } label: {
            Label(L.t("Segunda firma", "Second signature"),
                  systemImage: "signature").font(.subheadline)
        }
        .buttonStyle(.glass)
        .tint(Color.secondary)
    }

    private func avisoFirma(_ tipo: TipoChequeo, _ titulo: String,
                            _ detalle: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: iconoChequeo(tipo))
                .foregroundStyle(colorChequeo(tipo)).font(.title3)
            VStack(alignment: .leading, spacing: 3) {
                Text(titulo).font(.subheadline.weight(.semibold))
                Text(detalle).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    /// **El recibo del banco**, que ahora vive en el depósito y no en un texto.
    /// Antes esta tarjeta ofrecía "Adjuntar ficha" en un corte todavía sin
    /// depositar, guardaba el NOMBRE del archivo y tiraba el archivo. El recibo
    /// se pide donde se consigue: al registrar el depósito.
    @ViewBuilder
    private var tarjetaFicha: some View {
        Tarjeta {
            VStack(alignment: .leading, spacing: 10) {
                TituloSeccion(texto: L.t("RECIBO DEL BANCO", "BANK RECEIPT"))
                if let dep = corte.deposito {
                    if dep.tieneRecibo {
                        HStack(spacing: 8) {
                            Image(systemName: "doc.text.fill").foregroundStyle(Paleta.brand)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L.t("Guardado", "Saved")).font(.subheadline)
                                if dep.reciboSinSubir {
                                    Text(L.t("En el teléfono · sube cuando haya señal",
                                             "On the phone · uploads when there's signal"))
                                        .font(.caption).foregroundStyle(Paleta.aviso)
                                }
                            }
                            Spacer()
                        }
                    } else {
                        Text(L.t("Este depósito se registró sin recibo.",
                                 "This deposit was recorded without a receipt."))
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    if !dep.referencia.isEmpty {
                        Divider()
                        filaRegistro(L.t("Referencia", "Reference"), dep.referencia)
                    }
                } else {
                    Text(L.t("Se pide al registrar el depósito: la foto del recibo se hace en el banco.",
                             "Asked for when recording the deposit: the receipt photo is taken at the bank."))
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
    }

    /// Sin cuenta o sin un peso seleccionado el botón va apagado: antes se
    /// podía confirmar un corte de $0.00 "Sin asignar", y salía de Pendientes
    /// sin que nadie hubiera ido al banco.
    ///
    /// **Un solo estilo, sin parámetro.** Tenía uno —`glass:`— para elegir
    /// entre glass en la barra del teléfono y relleno sólido en la tarjeta del
    /// iPad, pero las dos ramas rellenaban de verde con el texto en blanco:
    /// `.glassProminent` y `.borderedProminent` acaban en lo mismo. Ahora las
    /// dos usan `.glass`, así que el parámetro no distinguía nada.
    private func botonDepositar(ancho: Bool = true) -> some View {
        let apagado = corte.sinCuenta || corte.montoTotal == 0
        // `.glass` y no `.glassProminent`: el prominente rellena de verde con
        // el texto en blanco, que es lo que se quitó de la app. Sigue siendo la
        // acción principal por el peso de la tipografía y por ocupar el ancho.
        return Button { mostrarRegistro = true } label: {
            Text(L.t("Marcar depositado", "Mark deposited"))
                .fontWeight(.semibold)
                .frame(maxWidth: ancho ? .infinity : nil)
                .padding(.horizontal, ancho ? 0 : 12)
                .apagadoLegible(apagado)
        }
            .buttonStyle(.glass)
            .tint(Paleta.brand)
            .disabled(apagado)
    }

    /// La acción principal, fijada sobre el tab bar en compacto. Dentro del
    /// scroll caía a media página y con la ficha del banco por debajo.
    @ViewBuilder
    private var barraDepositar: some View {
        if sizeClass == .compact, corte.sinDepositar {
            // Flota sobre el contenido, como el pie de Ingresos/Gastos y de
            // Aportantes: el `Divider` + `.bar` era el patrón anterior a
            // Liquid Glass y dibujaba un filete duro de lado a lado. El
            // contenido se difumina por debajo con `scrollEdgeEffectStyle`.
            botonDepositar()
                .padding(.horizontal, Esp.pantalla)
                .padding(.bottom, Esp.hueco)
        }
    }

    /// Fila "Cuenta" con menú para asignar/cambiar la cuenta bancaria.
    private var filaCuenta: some View {
        HStack {
            Text(L.t("Cuenta", "Account")).font(.subheadline).foregroundStyle(.secondary)
            Spacer()
            if cuentas.isEmpty || !corte.sinDepositar {
                Text(corte.registro.cuenta).font(.subheadline)
            } else {
                menuCuentas {
                    HStack(spacing: 4) {
                        Text(corte.registro.cuenta).font(.subheadline)
                        Image(systemName: "chevron.up.chevron.down").font(.caption2)
                    }
                }
            }
        }
        .padding(.vertical, 9)
    }

    /// Fila "Fecha", editable. Un corte podía quedarse en "Por definir" y no
    /// había dónde definirla.
    private var filaFecha: some View {
        HStack {
            Text(L.t("Fecha", "Date")).font(.subheadline).foregroundStyle(.secondary)
            Spacer()
            if corte.sinDepositar {
                Button { mostrarFecha = true } label: {
                    HStack(spacing: 4) {
                        Text(Fechas.diaLegible(corte.registro.fecha)).font(.subheadline)
                        Image(systemName: "calendar").font(.caption2)
                    }
                    .foregroundStyle(Paleta.brand)   // ver `menuCuentas`
                }
                .buttonStyle(.plain)
            } else {
                Text(Fechas.diaLegible(corte.registro.fecha)).font(.subheadline)
            }
        }
        .padding(.vertical, 9)
    }

    /// Fila "Periodo", editable. El checklist pedía cambiar el periodo desde el
    /// primer día y no existía el control para hacerlo.
    private var filaPeriodo: some View {
        HStack {
            Text(L.t("Periodo", "Period")).font(.subheadline).foregroundStyle(.secondary)
            Spacer()
            if corte.sinDepositar {
                menuPeriodos {
                    HStack(spacing: 4) {
                        Text(Fechas.periodoLegible(corte.registro.periodo)).font(.subheadline)
                        Image(systemName: "chevron.up.chevron.down").font(.caption2)
                    }
                }
            } else {
                Text(Fechas.periodoLegible(corte.registro.periodo)).font(.subheadline)
            }
        }
        .padding(.vertical, 9)
    }

    private var hojaFecha: some View {
        NavigationStack {
            DatePicker(L.t("Fecha del depósito", "Deposit date"),
                       selection: $fechaEditada, displayedComponents: .date)
                .datePickerStyle(.graphical)
                .padding(Esp.pantalla)
                .navigationTitle(L.t("Fecha del depósito", "Deposit date"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(L.t("Cancelar", "Cancel")) { mostrarFecha = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(L.t("Listo", "Done")) {
                            onCambiarFecha?(fechaEditada)
                            mostrarFecha = false
                        }
                        .fontWeight(.semibold).tint(Paleta.brand)
                    }
                }
        }
        .hojaEleccion()
    }

    private func filaRegistro(_ label: String, _ valor: String, fuerte: Bool = false) -> some View {
        HStack {
            Text(label).font(.subheadline).foregroundStyle(.secondary)
            Spacer()
            Text(valor).font(.subheadline.weight(fuerte ? .bold : .regular)).monospacedDigit()
        }
        .padding(.vertical, 9)
    }
}
