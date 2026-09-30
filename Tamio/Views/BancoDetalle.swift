import SwiftUI

/// **Una línea del banco y lo que se hace con ella** — la columna de detalle
/// del iPad (A del handoff), que es la hoja del iPhone (3a, 3b y 3d) abierta a
/// lo ancho: candidatos a la izquierda, la resta a la derecha en cuanto se
/// elige uno.
///
/// - **Sin apuntar**: sugeridos, buscar otro, «No es de los libros» y, con un
///   candidato elegido, «Emparejar» o «Emparejar con diferencia».
/// - **Pendiente**: solo información; no se empareja hasta asentarse.
/// - **Emparejada o «no es de los libros»**: con quién, quién y cuándo, y
///   «Deshacer pareja».
/// - **Secretaria o plan vencido** (6a): lo mismo sin acciones; los candidatos
///   se ven como información («Podría ser»).
struct BancoDetalleLinea: View {
    let linea: BancoLineaFila
    let puedeEmparejar: Bool
    let sinRed: Bool
    let esSecretaria: Bool
    let alTerminar: () -> Void
    let alSinRed: () -> Void

    @State private var candidatos: [BancoRepository.Candidato] = []
    @State private var elegido: BancoRepository.Candidato?
    @State private var buscando = false
    @State private var texto = ""
    @State private var trabajando = false
    @State private var error: String?
    /// G: la hoja «Nuevo gasto / Nuevo ingreso» con los datos de la línea.
    @State private var hojaCrear: NuevoMovimientoView.DesdeBanco?
    @State private var folioSugerido = ""
    /// 3b: qué es la diferencia. Por omisión, anotada: crear un gasto es una
    /// decisión, no algo que pase por no mirar.
    @State private var esComision = false

    private var cuenta: BancoCuentaFila? { BancoRepository.cuenta(linea.cuentaId) }
    private var acciones: Bool { puedeEmparejar && !sinRed }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                cabecera
                if linea.emparejada || linea.ignorado {
                    tarjetaEmparejada
                } else if linea.pendiente {
                    Tarjeta {
                        Text(L.t("Pendiente en el banco: aún no se asienta. Se empareja cuando el banco la dé por buena.",
                                 "Pending at the bank: not posted yet. It gets matched once the bank settles it."))
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                } else {
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .top, spacing: 16) {
                            columnaCandidatos
                            if elegido != nil { columnaResta.frame(width: 300) }
                        }
                        VStack(alignment: .leading, spacing: 16) {
                            columnaCandidatos
                            if elegido != nil { columnaResta }
                        }
                    }
                }
                if let error {
                    Text(error).font(.footnote).foregroundStyle(Paleta.negativo)
                }
            }
            .padding(Esp.panel)
        }
        .background(Color(.systemGroupedBackground))
        .sheet(item: Binding(get: { hojaCrear.map(HojaCrear.init) }, set: { if $0 == nil { hojaCrear = nil } })) { h in
            NuevoMovimientoView(tipo: linea.monto < 0 ? .gasto : .ingreso, folio: folioSugerido,
                                existente: nil, desdeBanco: h.datos) { m in
                Task { await crearYEmparejar(m) }
            }
        }
        .task {
            candidatos = BancoRepository.candidatos(para: linea)
            // Con un solo candidato del mismo monto, ya está elegido.
            if candidatos.count == 1 { elegido = candidatos.first }
        }
    }

    // MARK: - Cabecera

    private var cabecera: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text([Fechas.diaLegibleCorto(linea.fecha), cuenta.map(BancoTextos.nombre)]
                    .compactMap { $0 }.joined(separator: " · "))
                .font(.subheadline).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline) {
                Text(linea.nombre).font(.title3.monospaced().weight(.semibold)).lineLimit(2)
                Spacer(minLength: 12)
                Text(BancoTextos.monto(linea.monto))
                    .font(.title2.weight(.bold)).monospacedDigit()
                    .foregroundStyle(linea.monto > 0 ? Paleta.brand : Color.primary)
            }
            // El comercio y lo que Plaid dice que es: «Home Depot · Mantenimiento».
            let categoria = BancoCategoria.info(linea.categoria)?.nombre
            if let texto = [linea.comercio.isEmpty ? nil : linea.comercio, categoria]
                .compactMap({ $0 }).joined(separator: " · ").nilSiVacio {
                HStack(spacing: 8) {
                    BancoIcono(linea: linea, tamano: 22)
                    Text(texto).font(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: - Candidatos (3a)

    private var columnaCandidatos: some View {
        VStack(alignment: .leading, spacing: 16) {
            Tarjeta {
                VStack(alignment: .leading, spacing: 0) {
                    TituloSeccion(texto: titulo).padding(.bottom, 8)
                    if candidatos.isEmpty {
                        Text(L.t("Nada parecido en Tamio.", "Nothing similar in Tamio."))
                            .font(.subheadline).foregroundStyle(.secondary).padding(.vertical, 8)
                    }
                    ForEach(Array(candidatos.enumerated()), id: \.element.id) { i, c in
                        if i > 0 { Divider() }
                        filaCandidato(c)
                    }
                    if acciones {
                        Divider()
                        buscador
                    }
                }
            }
            if acciones {
                Tarjeta {
                    VStack(alignment: .leading, spacing: 0) {
                        TituloSeccion(texto: L.t("SI NO ESTÁ EN TAMIO", "IF IT’S NOT IN TAMIO")).padding(.bottom, 8)
                        Button { Task { await abrirCrear() } } label: {
                            HStack {
                                Text(L.t("Crear movimiento con estos datos", "Create an entry with this data"))
                                    .font(.subheadline)
                                Spacer()
                                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                            }
                            .padding(.vertical, 8)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(trabajando)
                        Divider()
                        Button { Task { await noEsDeLosLibros() } } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L.t("No es de los libros", "Not in the books")).font(.subheadline)
                                Text(L.t("Un traspaso entre cuentas de la iglesia, por ejemplo",
                                         "A transfer between the church’s accounts, for example"))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 8)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(trabajando)
                    }
                }
            } else {
                notaSinAcciones
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// «SUGERIDOS»; en una tarjeta, «SUGERIDOS · GASTOS PAGADOS CON …» (F);
    /// sin acciones, «PODRÍA SER» (6a).
    private var titulo: String {
        if !acciones { return L.t("PODRÍA SER", "COULD BE") }
        if let c = cuenta, c.esTarjeta {
            let metodo = (c.cuentaTamio?.isEmpty == false ? c.cuentaTamio! : L.t("tarjeta", "card")).uppercased()
            return L.t("SUGERIDOS · GASTOS PAGADOS CON \(metodo)", "SUGGESTED · EXPENSES PAID WITH \(metodo)")
        }
        return L.t("SUGERIDOS", "SUGGESTED")
    }

    private func filaCandidato(_ c: BancoRepository.Candidato) -> some View {
        let marcado = elegido?.id == c.id
        let contenido = HStack(spacing: 12) {
            if acciones {
                Image(systemName: marcado ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(marcado ? Paleta.brand : Color.secondary)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(c.apunte.titulo).font(.subheadline).lineLimit(1)
                Text(c.apunte.detalle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(Money.fmt(abs(c.apunte.monto))).font(.subheadline.weight(.semibold)).monospacedDigit()
                Text(c.diferencia == 0 ? L.t("Mismo monto", "Same amount")
                                       : L.t("Difiere \(Money.fmt(abs(c.diferencia)))", "Off by \(Money.fmt(abs(c.diferencia)))"))
                    .font(.caption).foregroundStyle(c.diferencia == 0 ? Paleta.brand : Paleta.aviso)
            }
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        return Group {
            if acciones {
                Button { elegido = marcado ? nil : c } label: { contenido }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(marcado ? .isSelected : [])
            } else {
                contenido
            }
        }
    }

    @ViewBuilder
    private var buscador: some View {
        if buscando {
            VStack(alignment: .leading, spacing: 6) {
                TextField(L.t("Buscar en Tamio: nombre, folio o monto", "Search Tamio: name, number or amount"),
                          text: $texto)
                    .textFieldStyle(.roundedBorder)
                    .padding(.top, 8)
                ForEach(BancoRepository.buscar(texto, para: linea)) { c in
                    Divider()
                    filaCandidato(c)
                }
            }
        } else {
            Button { buscando = true } label: {
                Label(L.t("Buscar otro en Tamio", "Find another in Tamio"), systemImage: "magnifyingglass")
                    .font(.subheadline).padding(.vertical, 10)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Paleta.enlace)
        }
    }

    // MARK: - La resta (3b)

    @ViewBuilder
    private var columnaResta: some View {
        if let c = elegido {
            Tarjeta {
                VStack(alignment: .leading, spacing: 12) {
                    filaCifra(L.t("EN EL BANCO", "IN THE BANK"), abs(linea.monto))
                    filaCifra(L.t("EN TAMIO", "IN TAMIO"), abs(c.apunte.monto))
                    if c.diferencia == 0 {
                        Text(L.t("Mismo monto", "Same amount"))
                            .font(.subheadline.weight(.semibold)).foregroundStyle(Paleta.brand)
                    } else {
                        HStack {
                            Text(L.t("Diferencia", "Difference")).font(.subheadline.weight(.semibold))
                            Spacer()
                            Text(BancoTextos.monto(-c.diferencia)).font(.subheadline.weight(.semibold)).monospacedDigit()
                        }
                        .padding(10)
                        .background(Paleta.avisoFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .foregroundStyle(Paleta.aviso)
                        queEsLaDiferencia(c)
                    }
                    HStack {
                        Button(L.t("Dejar para después", "Leave for later")) { elegido = nil }
                            .buttonStyle(.glass)
                        Spacer()
                        Button {
                            Task { await emparejar(c, comision: esComision && esCargo(c)) }
                        } label: {
                            Text(c.diferencia == 0 ? L.t("Emparejar", "Match")
                                                   : L.t("Emparejar con diferencia", "Match with difference"))
                                .fontWeight(.semibold)
                        }
                        .buttonStyle(.glassProminent).tint(Paleta.brand)
                        .disabled(trabajando)
                    }
                    .padding(.top, 4)
                }
            }
        }
    }

    private func filaCifra(_ titulo: String, _ monto: Centavos) -> some View {
        HStack {
            Text(titulo).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            Spacer()
            Text(Money.fmt(monto)).font(.title3.weight(.semibold)).monospacedDigit()
        }
    }

    // MARK: - Emparejada (3d)

    private var tarjetaEmparejada: some View {
        let pareja = BancoRepository.pareja(de: linea)
        let otra = BancoRepository.otraLinea(de: linea)
        return Tarjeta {
            VStack(alignment: .leading, spacing: 12) {
                TituloSeccion(texto: linea.ignorado ? L.t("NO ES DE LOS LIBROS", "NOT IN THE BOOKS")
                                                    : L.t("EMPAREJADA CON", "MATCHED WITH"))
                if let pareja {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(pareja.titulo).font(.subheadline.weight(.semibold))
                            Text(pareja.detalle).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(Money.fmt(abs(pareja.monto))).font(.subheadline.weight(.semibold)).monospacedDigit()
                    }
                    if abs(pareja.monto) != abs(linea.monto) {
                        let dif = Money.fmt(abs(abs(pareja.monto) - abs(linea.monto)))
                        // 4a: «Los $3.00 de diferencia son una comisión (G-0231)».
                        if let id = linea.comisionId {
                            let folio = BancoRepository.apunte(id).map(\.folio).flatMap { $0.isEmpty ? nil : " (\($0))" } ?? ""
                            Text(L.t("Los \(dif) de diferencia son una comisión\(folio).",
                                     "The \(dif) difference is a bank fee\(folio)."))
                                .font(.caption).foregroundStyle(.secondary)
                        } else {
                            Text(L.t("Diferencia de \(dif)", "Difference of \(dif)"))
                                .font(.caption).foregroundStyle(Paleta.aviso)
                        }
                    }
                } else if let otra, let c = BancoRepository.cuenta(otra.cuentaId) {
                    Text(L.t("Pareja: \(BancoTextos.nombre(c)) · \(BancoTextos.monto(otra.monto)) · \(Fechas.diaLegibleCorto(otra.fecha)). Tamio lo marca «No es de los libros».",
                             "Pair: \(BancoTextos.nombre(c)) · \(BancoTextos.monto(otra.monto)) · \(Fechas.diaLegibleCorto(otra.fecha)). Tamio marks it “Not in the books”."))
                        .font(.subheadline).foregroundStyle(.secondary)
                } else if !linea.ignorado {
                    Text(L.t("El apunte de Tamio ya no está en este aparato.", "The Tamio record isn’t on this device anymore."))
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                Text((linea.emparejadoPor == "auto" ? "" : L.t("A mano · ", "By hand · ")) + BancoTextos.quien(linea))
                    .font(.caption).foregroundStyle(.secondary)
                if acciones {
                    Button(role: .destructive) { Task { await deshacer() } } label: {
                        Text(L.t("Deshacer pareja", "Undo match")).fontWeight(.semibold)
                    }
                    .buttonStyle(.glass)
                    .disabled(trabajando)
                    Text(L.t("La línea vuelve a Sin apuntar y el apunte pierde «Visto en el banco». Nada se borra.",
                             "The line goes back to Not in Tamio and the record loses “Seen at the bank”. Nothing is deleted."))
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    notaSinAcciones
                }
            }
        }
    }

    // MARK: - Sin acciones (6a)

    @ViewBuilder
    private var notaSinAcciones: some View {
        if sinRed {
            Text(L.t("Sin internet. Emparejar vuelve cuando haya conexión.",
                     "No internet. Matching comes back when you’re online."))
                .font(.footnote).foregroundStyle(.secondary)
        } else if esSecretaria {
            Text(L.t("Secretaría puede ver el banco. Emparejar lo hace el tesorero o el administrador.",
                     "The secretary can see the bank. Matching is done by the treasurer or the administrator."))
                .font(.footnote).foregroundStyle(.secondary)
        } else {
            Text(L.t("El plan venció: Tamio sigue leyendo el banco, pero no se puede emparejar hasta renovar.",
                     "The plan expired: Tamio keeps reading the bank, but matching needs a renewal."))
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    // MARK: - Acciones

    private func hacer(_ trabajo: () async throws -> Void) async {
        trabajando = true
        error = nil
        do {
            try await trabajo()
            alTerminar()
        } catch BancoRepository.Fallo.sinConexion {
            alSinRed()
        } catch {
            self.error = error.localizedDescription
        }
        trabajando = false
    }

    private func emparejar(_ c: BancoRepository.Candidato, comision: Bool = false) async {
        await hacer {
            if comision {
                try await BancoRepository.emparejarConComision(linea, con: c.apunte)
            } else {
                try await BancoRepository.emparejar(linea, con: c.apunte)
            }
        }
    }

    /// G: el folio que se enseña en la hoja, y la hoja con lo que dice la línea.
    private func abrirCrear() async {
        let tipo: TipoMovimiento = linea.monto < 0 ? .gasto : .ingreso
        folioSugerido = await repositorioMovimientos().siguienteFolio(tipo: tipo)
        let p = BancoRepository.propuesta(para: linea)
        let mascara = cuenta.map { $0.mascara.isEmpty ? $0.nombre : "••\($0.mascara)" } ?? ""
        hojaCrear = .init(
            referencia: [Fechas.diaLegibleCorto(linea.fecha), mascara].filter { !$0.isEmpty }.joined(separator: " · "),
            nombre: linea.nombre, monto: linea.monto,
            fecha: (Fechas.diaDeCalendario(linea.fecha) ?? Date()).addingTimeInterval(12 * 3600),
            descripcion: p.descripcion, categoria: p.categoria, metodo: p.metodo)
    }

    private func crearYEmparejar(_ m: Movimiento) async {
        await hacer { try await BancoRepository.crearYEmparejar(m, con: linea) }
    }

    /// La diferencia es un cargo del banco (la comisión) cuando el banco dejó
    /// a la iglesia con menos: entró menos de lo apuntado, o salió más.
    private func esCargo(_ c: BancoRepository.Candidato) -> Bool {
        c.apunte.monto - linea.monto > 0
    }

    /// 3b · «¿Qué son los $3.00?»: la comisión del banco (crea el gasto y lo
    /// liga a la pareja) o dejarla anotada. Si el banco dio de más no hay
    /// comisión posible: solo se anota.
    @ViewBuilder
    private func queEsLaDiferencia(_ c: BancoRepository.Candidato) -> some View {
        let dif = Money.fmt(abs(c.diferencia))
        if esCargo(c) {
            let categoria = Catalogos.etiquetaDeCategoria((BancoCategoria.info("BANK_FEES")?.tamio ?? .varios).rawValue)
            VStack(alignment: .leading, spacing: 0) {
                TituloSeccion(texto: L.t("¿QUÉ SON LOS \(dif)?", "WHAT IS THE \(dif)?")).padding(.bottom, 4)
                opcion(L.t("Comisión del banco", "Bank fee"),
                       L.t("Crea un gasto de \(dif) · \(categoria)", "Creates a \(dif) expense · \(categoria)"),
                       marcada: esComision) { esComision = true }
                Divider()
                opcion(L.t("Dejarla anotada", "Just note it"),
                       L.t("La pareja guarda la diferencia y sale en Reportes", "The match keeps the difference and it shows in Reports"),
                       marcada: !esComision) { esComision = false }
            }
        } else {
            Text(L.t("La pareja guarda la diferencia y sale en Reportes.",
                     "The match keeps the difference and it shows in Reports."))
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func opcion(_ titulo: String, _ detalle: String, marcada: Bool,
                        _ accion: @escaping () -> Void) -> some View {
        Button(action: accion) {
            HStack(spacing: 10) {
                Image(systemName: marcada ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(marcada ? Paleta.brand : Color.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(titulo).font(.subheadline)
                    Text(detalle).font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(marcada ? .isSelected : [])
    }

    private func noEsDeLosLibros() async {
        await hacer { try await BancoRepository.noEsDeLosLibros(linea) }
    }

    private func deshacer() async {
        await hacer { try await BancoRepository.deshacer(linea) }
    }
}

/// **Un apunte que no llega al banco** (2b): aquí no se empareja. Cuando el
/// banco lo muestre, se empareja solo o baja a Sin apuntar.
struct BancoDetalleApunte: View {
    let apunte: BancoRepository.Apunte
    /// En el iPhone es una hoja y no hay columna a la que llevar: sin botón.
    var abrir: (() -> Void)? = nil

    var body: some View {
        let dias = Calendar.current.dateComponents([.day], from: apunte.dia, to: Date()).day ?? 0
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(apunte.detalle).font(.subheadline).foregroundStyle(.secondary)
                    HStack(alignment: .firstTextBaseline) {
                        Text(apunte.titulo).font(.title3.weight(.semibold))
                        Spacer()
                        Text(BancoTextos.monto(apunte.monto)).font(.title2.weight(.bold)).monospacedDigit()
                    }
                }
                Tarjeta {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(L.t("Apuntado hace \(dias) días y el banco todavía no lo muestra.",
                                 "Recorded \(dias) days ago and the bank doesn’t show it yet."))
                            .font(.subheadline)
                        Text(L.t("Aquí no se empareja. Cuando el banco lo muestre, se empareja solo o baja a Sin apuntar.",
                                 "Nothing to match here. When the bank shows it, it gets matched or moves to Not in Tamio."))
                            .font(.caption).foregroundStyle(.secondary)
                        if let abrir {
                            Button(apunte.tipo == .deposito ? L.t("Abrir en Depósitos", "Open in Deposits")
                                                            : L.t("Abrir en Tamio", "Open in Tamio"), action: abrir)
                                .buttonStyle(.glass)
                        }
                    }
                }
            }
            .padding(Esp.panel)
        }
        .background(Color(.systemGroupedBackground))
    }
}

private extension String {
    var nilSiVacio: String? { isEmpty ? nil : self }
}

/// Envoltorio para presentar la hoja con `.sheet(item:)`: lo que sale de la
/// línea no es `Identifiable` y la hoja tiene que nacer con los datos (ver
/// `CorteDetalle`: con un booleano puede salir en blanco).
private struct HojaCrear: Identifiable {
    let datos: NuevoMovimientoView.DesdeBanco
    var id: String { datos.referencia + datos.nombre }
    init(_ d: NuevoMovimientoView.DesdeBanco) { datos = d }
}

// MARK: - 4 · «Visto en el banco»

/// **La marca de lo que ya cuadró** (handoff del iPhone, 4a y 4b; el iPad usa
/// sus textos). Grande en el detalle de un corte o de un movimiento, pegada a
/// la cifra y antes de las firmas: quien firma segundo la ve antes de firmar.
/// Si hubo diferencia, se dice en una línea.
///
/// Sale solo si una línea del banco apunta a este apunte. Desconectar el
/// banco no la quita: la pareja es historia de los libros (1e).
struct VistoEnBanco: View {
    let linea: BancoLineaFila
    /// El monto de los libros, para decir la diferencia (500 frente a 497).
    let monto: Centavos

    /// Para el que llama: `nil` si el banco no lo ha visto.
    static func para(_ id: String?) -> BancoLineaFila? {
        id.flatMap(BancoRepository.vistoEnBanco)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label {
                Text(L.t("Visto en el banco · \(Fechas.diaLegibleCorto(linea.fecha))",
                         "Seen at the bank · \(Fechas.diaLegibleCorto(linea.fecha))"))
            } icon: {
                Image(systemName: "building.columns")
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Paleta.brand)
            .padding(.horizontal, 12).frame(minHeight: 30)
            .background(Paleta.brandFill, in: Capsule())
            Text(frase).font(.footnote).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    /// «Llegaron **$497.00** a Checking ••1234. Los $3.00 de diferencia son
    /// una comisión (G-0231).»
    private var frase: AttributedString {
        let cuenta = BancoRepository.cuenta(linea.cuentaId).map(BancoTextos.nombre) ?? L.t("la cuenta", "the account")
        let cifra = "**\(Money.fmt(abs(linea.monto)))**"
        var texto = linea.monto >= 0
            ? L.t("Llegaron \(cifra) a \(cuenta).", "\(cifra) arrived in \(cuenta).")
            : L.t("Salieron \(cifra) de \(cuenta).", "\(cifra) left \(cuenta).")
        let dif = abs(abs(monto) - abs(linea.monto))
        if dif != 0 {
            let d = Money.fmt(dif)
            if let id = linea.comisionId {
                let folio = BancoRepository.apunte(id).map(\.folio).flatMap { $0.isEmpty ? nil : " (\($0))" } ?? ""
                texto += L.t(" Los \(d) de diferencia son una comisión\(folio).",
                             " The \(d) difference is a bank fee\(folio).")
            } else {
                texto += L.t(" Difiere \(d) de lo apuntado.", " Off by \(d) from the books.")
            }
        }
        return (try? AttributedString(markdown: texto)) ?? AttributedString(texto)
    }
}

/// **4b · en las listas**: el glifo del banco y el día en que se vio, en el
/// sitio de la fecha. Si no llegó, lo dice en naranja. VoiceOver lee la frase
/// entera («Visto en el banco el 23 de septiembre»).
struct MarcaBanco: View {
    let linea: BancoLineaFila?
    var sinLlegar = false

    var body: some View {
        if let linea {
            Label(Fechas.diaLegibleCorto(linea.fecha), systemImage: "building.columns")
                .labelStyle(.titleAndIcon)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Paleta.brand)
                .accessibilityLabel(L.t("Visto en el banco el \(Fechas.diaLegible(linea.fecha))",
                                        "Seen at the bank on \(Fechas.diaLegible(linea.fecha))"))
        } else if sinLlegar {
            Text(L.t("Sin llegar al banco", "Not at the bank yet"))
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Paleta.aviso)
        }
    }
}

// MARK: - D · Banco y libros (Reportes)

/// **El saldo del banco junto al de los libros, y la diferencia explicada**
/// (handoff del iPad, D; los textos, del iPhone 5a). A la izquierda las dos
/// cifras y la resta; a la derecha, la explicación con signo, para que la suma
/// se compruebe a ojo: libros + estos renglones = banco. Cada renglón abre la
/// bandeja ya filtrada en su lista. Con la diferencia en cero, la fila naranja
/// pasa a la franja verde «Cuadra con el banco».
struct TarjetaBancoYLibros: View {
    let c: BancoRepository.Conciliacion
    /// Abre la bandeja en una lista (`sinApuntar`, `sinLlegar`, `emparejados`).
    var abrir: ((String) -> Void)? = nil

    private struct Renglon: Identifiable {
        let id: String
        let monto: Centavos
        let titulo: String
        let nombres: String
        let lista: String
    }

    var body: some View {
        Tarjeta {
            VStack(alignment: .leading, spacing: 14) {
                TituloSeccion(texto: L.t("BANCO Y LIBROS · AL \(dia.uppercased())",
                                         "BANK AND BOOKS · AS OF \(dia.uppercased())"))
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 28) {
                        cifras.frame(minWidth: 240, maxWidth: .infinity, alignment: .leading)
                        if !renglones.isEmpty { explicacion.frame(minWidth: 300, maxWidth: .infinity, alignment: .leading) }
                    }
                    VStack(alignment: .leading, spacing: 18) {
                        cifras
                        if !renglones.isEmpty { explicacion }
                    }
                }
                if let nota = notaPendientes {
                    Text(nota).font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var dia: String {
        BancoTextos.dia(c.conexion?.sincronizadaEn ?? c.cuenta.saldoEn, corto: true)
    }

    // MARK: Las dos cifras

    private var cifras: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                TituloSeccion(texto: L.t("EN EL BANCO", "AT THE BANK"))
                AmountText(cents: c.saldoBanco, size: 26)
                Text("\(BancoTextos.nombre(c.cuenta)) · \(BancoTextos.hace(c.conexion?.sincronizadaEn))")
                    .font(.caption).foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 2) {
                TituloSeccion(texto: L.t("EN LOS LIBROS", "IN THE BOOKS"))
                AmountText(cents: c.segunTamio, size: 26)
                Text(L.t("Según Tamio", "Per Tamio")).font(.caption).foregroundStyle(.secondary)
            }
            if c.diferencia == 0 {
                Label(L.t("Cuadra con el banco", "Matches the bank"), systemImage: "checkmark.circle.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Paleta.brand)
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Paleta.brandFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            } else {
                HStack {
                    Text(L.t("Diferencia", "Difference")).font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(Money.fmt(abs(c.diferencia))).font(.subheadline.weight(.semibold)).monospacedDigit()
                }
                .foregroundStyle(Paleta.aviso)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(Paleta.avisoFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
    }

    // MARK: La explicación

    private var explicacion: some View {
        VStack(alignment: .leading, spacing: 0) {
            TituloSeccion(texto: L.t("SE EXPLICA POR LA BANDEJA", "EXPLAINED BY THE INBOX"))
                .padding(.bottom, 6)
            ForEach(Array(renglones.enumerated()), id: \.element.id) { i, r in
                if i > 0 { Divider() }
                Button { abrir?(r.lista) } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(BancoTextos.monto(r.monto))
                            .font(.subheadline.weight(.semibold)).monospacedDigit()
                            .frame(minWidth: 92, alignment: .trailing)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(r.titulo).font(.subheadline)
                            if !r.nombres.isEmpty {
                                Text(r.nombres).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                            }
                        }
                        Spacer(minLength: 4)
                        if abrir != nil {
                            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                        }
                    }
                    .padding(.vertical, 9)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(abrir == nil)
            }
            Divider()
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(BancoTextos.monto(c.diferencia))
                    .font(.subheadline.weight(.bold)).monospacedDigit()
                    .frame(minWidth: 92, alignment: .trailing)
                Text(L.t("Libros + \(renglones.count == 1 ? "este" : "estos \(numero(renglones.count))") = banco",
                         "Books + \(renglones.count == 1 ? "this" : "these \(numero(renglones.count))") = bank"))
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding(.top, 9)
        }
    }

    /// Libros + renglones = banco, así que cada renglón lleva el signo con el
    /// que mueve los libros hacia el banco: un cargo sin apuntar resta, un
    /// cheque sin cobrar suma (el banco aún tiene ese dinero), un depósito
    /// sin llegar resta.
    private var renglones: [Renglon] {
        var r: [Renglon] = []
        func nombres(_ n: [String]) -> String {
            let vistos = n.filter { !$0.isEmpty }
            let tres = vistos.prefix(3).joined(separator: ", ")
            return vistos.count > 3 ? tres + L.t(" y \(vistos.count - 3) más", " and \(vistos.count - 3) more") : tres
        }
        if !c.cargosSinApuntar.isEmpty {
            let n = c.cargosSinApuntar.count
            r.append(Renglon(id: "cargos", monto: c.cargosSinApuntar.reduce(0) { $0 + $1.monto },
                             titulo: L.t("\(n) cargo\(n == 1 ? "" : "s") sin apuntar", "\(n) charge\(n == 1 ? "" : "s") not recorded"),
                             nombres: nombres(c.cargosSinApuntar.map(BancoTextos.titulo)), lista: "sinApuntar"))
        }
        if !c.entradasSinApuntar.isEmpty {
            let n = c.entradasSinApuntar.count
            r.append(Renglon(id: "entradas", monto: c.entradasSinApuntar.reduce(0) { $0 + $1.monto },
                             titulo: L.t("\(n) entrada\(n == 1 ? "" : "s") sin apuntar", "\(n) deposit\(n == 1 ? "" : "s") not recorded"),
                             nombres: nombres(c.entradasSinApuntar.map(BancoTextos.titulo)), lista: "sinApuntar"))
        }
        if !c.gastosSinLlegar.isEmpty {
            let n = c.gastosSinLlegar.count
            let cheques = c.gastosSinLlegar.allSatisfy { Catalogos.clave(deMetodo: $0.metodo) == .cheque }
            r.append(Renglon(id: "gastos", monto: -c.gastosSinLlegar.reduce(0) { $0 + $1.monto },
                             titulo: cheques
                                ? L.t("\(n) cheque\(n == 1 ? "" : "s") sin cobrar", "\(n) uncashed check\(n == 1 ? "" : "s")")
                                : L.t("\(n) gasto\(n == 1 ? "" : "s") sin llegar al banco", "\(n) expense\(n == 1 ? "" : "s") not at the bank yet"),
                             nombres: nombres(c.gastosSinLlegar.map { a in
                                 Catalogos.clave(deMetodo: a.metodo) == .cheque
                                     ? [a.metodo, a.quien].filter { !$0.isEmpty }.joined(separator: " · ")
                                     : (a.quien.isEmpty ? a.titulo : a.quien)
                             }), lista: "sinLlegar"))
        }
        if !c.depositosSinLlegar.isEmpty {
            let n = c.depositosSinLlegar.count
            r.append(Renglon(id: "depositos", monto: -c.depositosSinLlegar.reduce(0) { $0 + $1.monto },
                             titulo: L.t("\(n) depósito\(n == 1 ? "" : "s") sin llegar", "\(n) deposit\(n == 1 ? "" : "s") not at the bank yet"),
                             // «Depósito · Corte 14 sep» → «Corte 14 sep».
                             nombres: nombres(c.depositosSinLlegar.map { $0.titulo.components(separatedBy: " · ").last ?? $0.titulo }),
                             lista: "sinLlegar"))
        }
        if !c.ingresosSinLlegar.isEmpty {
            let n = c.ingresosSinLlegar.count
            r.append(Renglon(id: "ingresos", monto: -c.ingresosSinLlegar.reduce(0) { $0 + $1.monto },
                             titulo: L.t("\(n) ingreso\(n == 1 ? "" : "s") sin llegar", "\(n) income entr\(n == 1 ? "y" : "ies") not at the bank yet"),
                             nombres: nombres(c.ingresosSinLlegar.map { $0.quien.isEmpty ? $0.titulo : $0.quien }),
                             lista: "sinLlegar"))
        }
        if c.diferenciaParejas != 0 {
            r.append(Renglon(id: "parejas", monto: -c.diferenciaParejas,
                             titulo: L.t("Diferencias en lo emparejado", "Differences in matches"),
                             nombres: "", lista: "emparejados"))
        }
        return r
    }

    private func numero(_ n: Int) -> String {
        let f = NumberFormatter()
        f.numberStyle = .spellOut
        f.locale = L.locale
        return f.string(from: NSNumber(value: n)) ?? "\(n)"
    }

    /// «Lo pendiente en el banco (Amazon, −$42.18) no cuenta hasta que se asiente.»
    private var notaPendientes: String? {
        guard !c.pendientes.isEmpty else { return nil }
        let lista = c.pendientes.prefix(3).map { "\(BancoTextos.titulo($0)), \(BancoTextos.monto($0.monto))" }
            .joined(separator: "; ")
        return L.t("Lo pendiente en el banco (\(lista)) no cuenta hasta que se asiente.",
                   "What’s pending at the bank (\(lista)) doesn’t count until it posts.")
    }
}

// MARK: - iPhone · la hoja de una línea (3a, 3b, 3d, 6a)

/// **Tocar una línea en el iPhone abre esta hoja** (handoff `Banco iPhone`, 3a):
/// la línea arriba, los candidatos, el buscador y las dos salidas que no son
/// emparejar. Tocar un candidato empuja «Emparejar» (3b) dentro de la misma
/// hoja; ya emparejada, dice con qué y deja deshacer (3d). Sin permiso o sin
/// plan, lo mismo pero solo para mirar (6a). En el iPad todo esto es la
/// columna de detalle (`BancoDetalleLinea`).
struct HojaLineaBanco: View {
    let linea: BancoLineaFila
    let puedeEmparejar: Bool
    let sinRed: Bool
    let esSecretaria: Bool
    /// Hecho: la hoja se cierra y la bandeja se recarga.
    let alTerminar: () -> Void
    let alSinRed: () -> Void

    @SwiftUI.Environment(\.dismiss) private var dismiss
    @State private var candidatos: [BancoRepository.Candidato] = []
    @State private var texto = ""
    @State private var trabajando = false
    @State private var error: String?
    @State private var hojaCrear: NuevoMovimientoView.DesdeBanco?
    @State private var folioSugerido = ""

    private var cuenta: BancoCuentaFila? { BancoRepository.cuenta(linea.cuentaId) }
    private var acciones: Bool { puedeEmparejar && !sinRed }

    var body: some View {
        NavigationStack {
            List {
                Section { cabecera }
                if linea.emparejada || linea.ignorado {
                    emparejada
                } else if linea.pendiente {
                    Section {
                        Text(L.t("Pendiente en el banco: aún no se asienta. Se empareja cuando el banco la dé por buena.",
                                 "Pending at the bank: not posted yet. It gets matched once the bank settles it."))
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                } else {
                    sugeridos
                    if acciones {
                        buscador
                        siNoEsta
                    } else {
                        Section { notaSinAcciones }
                    }
                }
                if let error {
                    Section { Text(error).font(.footnote).foregroundStyle(Paleta.negativo) }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle(L.t("Línea del banco", "Bank line"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                        .accessibilityLabel(L.t("Cerrar", "Close"))
                }
            }
            .navigationDestination(for: BancoRepository.Candidato.self) { c in
                PantallaEmparejarBanco(linea: linea, candidato: c, trabajando: trabajando) { comision in
                    Task { await emparejar(c, comision: comision) }
                }
            }
            .sheet(item: Binding(get: { hojaCrear.map(HojaCrear.init) }, set: { if $0 == nil { hojaCrear = nil } })) { h in
                NuevoMovimientoView(tipo: linea.monto < 0 ? .gasto : .ingreso, folio: folioSugerido,
                                    existente: nil, desdeBanco: h.datos) { m in
                    Task { await hacer { try await BancoRepository.crearYEmparejar(m, con: linea) } }
                }
            }
        }
        .task { candidatos = BancoRepository.candidatos(para: linea) }
    }

    // MARK: La línea

    private var cabecera: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 4) {
                Text([Fechas.diaLegibleCorto(linea.fecha), cuenta.map(BancoTextos.nombre)]
                        .compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
                if !linea.comercio.isEmpty {
                    Text(linea.comercio).font(.body.weight(.medium))
                }
                Text(linea.nombre).font(.system(.subheadline, design: .monospaced))
            }
            Spacer(minLength: 8)
            Text(BancoTextos.monto(linea.monto))
                .font(.title2.weight(.bold)).monospacedDigit()
                .foregroundStyle(linea.monto > 0 ? Paleta.brand : Paleta.negativo)
        }
        .padding(.vertical, 4)
    }

    // MARK: 3a · candidatos, buscador y lo que no es emparejar

    private var sugeridos: some View {
        Section {
            if candidatos.isEmpty {
                Text(L.t("Nada parecido en Tamio.", "Nothing similar in Tamio."))
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(candidatos) { c in filaCandidato(c) }
        } header: {
            Text(acciones ? L.t("SUGERIDOS", "SUGGESTED") : L.t("PODRÍA SER", "COULD BE"))
        }
    }

    @ViewBuilder
    private func filaCandidato(_ c: BancoRepository.Candidato) -> some View {
        let contenido = HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(c.apunte.titulo).font(.subheadline).lineLimit(2)
                Text(c.apunte.detalle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(Money.fmt(abs(c.apunte.monto))).font(.subheadline.weight(.semibold)).monospacedDigit()
                Text(c.diferencia == 0 ? L.t("Mismo monto", "Same amount")
                                       : L.t("Difiere \(Money.fmt(abs(c.diferencia)))", "Off by \(Money.fmt(abs(c.diferencia)))"))
                    .font(.caption).foregroundStyle(c.diferencia == 0 ? Color.secondary : Paleta.aviso)
            }
        }
        if acciones {
            // Tocar empuja «Emparejar» (3b): ahí se ve la resta y se decide.
            NavigationLink(value: c) { contenido }
        } else {
            contenido
        }
    }

    private var buscador: some View {
        Section {
            TextField(L.t("Buscar otro en Tamio", "Find another in Tamio"), text: $texto)
                .autocorrectionDisabled()
            ForEach(BancoRepository.buscar(texto, para: linea)) { c in filaCandidato(c) }
        }
    }

    private var siNoEsta: some View {
        Section {
            Button { Task { await abrirCrear() } } label: {
                HStack {
                    Text(L.t("Crear movimiento con estos datos", "Create an entry with this data"))
                        .foregroundStyle(Paleta.brand)
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(trabajando)
            Button { Task { await hacer { try await BancoRepository.noEsDeLosLibros(linea) } } } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L.t("No es de los libros", "Not in the books")).foregroundStyle(Color.primary)
                    Text(L.t("Un traspaso entre cuentas de la iglesia, por ejemplo",
                             "A transfer between the church’s accounts, for example"))
                        .font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(trabajando)
        } header: {
            Text(L.t("SI NO ESTÁ EN TAMIO", "IF IT’S NOT IN TAMIO"))
        }
    }

    /// 6a: sin radios, sin buscador, sin «Crear» ni «No es de los libros».
    private var notaSinAcciones: some View {
        Label {
            Text(sinRed
                 ? L.t("Sin internet. Emparejar vuelve cuando haya conexión.", "No internet. Matching comes back when you’re online.")
                 : esSecretaria
                    ? L.t("Secretaría puede ver el banco. Emparejar lo hace el tesorero o el administrador.",
                          "The secretary can see the bank. Matching is done by the treasurer or the administrator.")
                    : L.t("El plan venció: Tamio sigue leyendo el banco, pero no se puede emparejar hasta renovar.",
                          "The plan expired: Tamio keeps reading the bank, but matching needs a renewal."))
        } icon: {
            Image(systemName: "eye")
        }
        .font(.footnote).foregroundStyle(.secondary)
    }

    // MARK: 3d · ya emparejada

    @ViewBuilder
    private var emparejada: some View {
        let pareja = BancoRepository.pareja(de: linea)
        let otra = BancoRepository.otraLinea(de: linea)
        Section {
            if let pareja {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(pareja.titulo).font(.subheadline)
                        Text(pareja.detalle).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(Money.fmt(abs(pareja.monto))).font(.subheadline.weight(.semibold)).monospacedDigit()
                }
                if abs(pareja.monto) != abs(linea.monto) {
                    let dif = Money.fmt(abs(abs(pareja.monto) - abs(linea.monto)))
                    if let id = linea.comisionId {
                        let folio = BancoRepository.apunte(id).map(\.folio).flatMap { $0.isEmpty ? nil : " (\($0))" } ?? ""
                        Text(L.t("Los \(dif) de diferencia son una comisión\(folio).", "The \(dif) difference is a bank fee\(folio)."))
                            .font(.caption).foregroundStyle(.secondary)
                    } else {
                        Text(L.t("Diferencia de \(dif)", "Difference of \(dif)"))
                            .font(.caption).foregroundStyle(Paleta.aviso)
                    }
                }
            } else if let otra, let c = BancoRepository.cuenta(otra.cuentaId) {
                Text(L.t("Pareja: \(BancoTextos.nombre(c)) · \(BancoTextos.monto(otra.monto)) · \(Fechas.diaLegibleCorto(otra.fecha)). Tamio lo marca «No es de los libros».",
                         "Pair: \(BancoTextos.nombre(c)) · \(BancoTextos.monto(otra.monto)) · \(Fechas.diaLegibleCorto(otra.fecha)). Tamio marks it “Not in the books”."))
                    .font(.subheadline).foregroundStyle(.secondary)
            } else if linea.ignorado {
                Text(L.t("No es de los libros", "Not in the books")).font(.subheadline)
            }
            Label((linea.emparejadoPor == "auto" ? "" : L.t("A mano · ", "By hand · ")) + BancoTextos.quien(linea),
                  systemImage: linea.emparejadoPor == "auto" ? "circle.fill" : "circle")
                .font(.caption).foregroundStyle(.secondary)
                .labelStyle(PuntoPequeno())
        } header: {
            Text(linea.ignorado ? L.t("NO ES DE LOS LIBROS", "NOT IN THE BOOKS") : L.t("EMPAREJADA CON", "MATCHED WITH"))
        }
        if acciones {
            Section {
                Button(L.t("Deshacer pareja", "Undo match"), role: .destructive) {
                    Task { await hacer { try await BancoRepository.deshacer(linea) } }
                }
                .disabled(trabajando)
            } footer: {
                Text(L.t("La línea vuelve a Sin apuntar y el apunte pierde «Visto en el banco». Nada se borra.",
                         "The line goes back to Not in Tamio and the record loses “Seen at the bank”. Nothing is deleted."))
            }
        } else {
            Section { notaSinAcciones }
        }
    }

    // MARK: Acciones

    private func hacer(_ trabajo: () async throws -> Void) async {
        trabajando = true
        error = nil
        do {
            try await trabajo()
            alTerminar()
        } catch BancoRepository.Fallo.sinConexion {
            alSinRed()
        } catch {
            self.error = error.localizedDescription
        }
        trabajando = false
    }

    private func emparejar(_ c: BancoRepository.Candidato, comision: Bool) async {
        await hacer {
            if comision {
                try await BancoRepository.emparejarConComision(linea, con: c.apunte)
            } else {
                try await BancoRepository.emparejar(linea, con: c.apunte)
            }
        }
    }

    private func abrirCrear() async {
        let tipo: TipoMovimiento = linea.monto < 0 ? .gasto : .ingreso
        folioSugerido = await repositorioMovimientos().siguienteFolio(tipo: tipo)
        let p = BancoRepository.propuesta(para: linea)
        let mascara = cuenta.map { $0.mascara.isEmpty ? $0.nombre : "••\($0.mascara)" } ?? ""
        hojaCrear = .init(
            referencia: [Fechas.diaLegibleCorto(linea.fecha), mascara].filter { !$0.isEmpty }.joined(separator: " · "),
            nombre: linea.nombre, monto: linea.monto,
            fecha: (Fechas.diaDeCalendario(linea.fecha) ?? Date()).addingTimeInterval(12 * 3600),
            descripcion: p.descripcion, categoria: p.categoria, metodo: p.metodo)
    }
}

/// El punto lleno (Tamio) o el aro (una persona), pequeño, delante del texto.
private struct PuntoPequeno: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.icon.font(.system(size: 7))
            configuration.title
        }
    }
}

/// **3b · Emparejar**: las dos cifras en columna para restarlas con el ojo, la
/// resta en su fila naranja y, si el banco dejó a la iglesia con menos, qué es
/// la diferencia. El botón nombra lo que pasa.
struct PantallaEmparejarBanco: View {
    let linea: BancoLineaFila
    let candidato: BancoRepository.Candidato
    let trabajando: Bool
    let emparejar: (_ comision: Bool) -> Void

    @State private var esComision = false

    private var diferencia: Centavos { candidato.diferencia }
    private var esCargo: Bool { candidato.apunte.monto - linea.monto > 0 }

    var body: some View {
        List {
            Section {
                cifra(L.t("EN EL BANCO", "AT THE BANK"),
                      "\(linea.nombre) · \(Fechas.diaLegibleCorto(linea.fecha))", abs(linea.monto))
                cifra(L.t("EN TAMIO", "IN TAMIO"), candidato.apunte.titulo, abs(candidato.apunte.monto))
                if diferencia == 0 {
                    Text(L.t("Mismo monto", "Same amount")).font(.subheadline.weight(.semibold)).foregroundStyle(Paleta.brand)
                } else {
                    HStack {
                        Text(L.t("Diferencia", "Difference")).font(.subheadline.weight(.semibold))
                        Spacer()
                        Text(BancoTextos.monto(-diferencia)).font(.title3.weight(.bold)).monospacedDigit()
                    }
                    .foregroundStyle(Paleta.aviso)
                    .listRowBackground(Paleta.avisoFill)
                }
            }
            if diferencia != 0 {
                if esCargo {
                    let dif = Money.fmt(abs(diferencia))
                    let categoria = Catalogos.etiquetaDeCategoria((BancoCategoria.info("BANK_FEES")?.tamio ?? .varios).rawValue)
                    Section {
                        opcion(L.t("Comisión del banco", "Bank fee"),
                               L.t("Crea un gasto de \(dif) · \(categoria)", "Creates a \(dif) expense · \(categoria)"),
                               marcada: esComision) { esComision = true }
                        opcion(L.t("Dejarla anotada", "Just note it"),
                               L.t("La pareja guarda la diferencia y sale en Reportes", "The match keeps the difference and it shows in Reports"),
                               marcada: !esComision) { esComision = false }
                    } header: {
                        Text(L.t("¿QUÉ SON LOS \(dif)?", "WHAT IS THE \(dif)?"))
                    }
                } else {
                    Section {
                        Text(L.t("La pareja guarda la diferencia y sale en Reportes.",
                                 "The match keeps the difference and it shows in Reports."))
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(L.t("Emparejar", "Match"))
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            Button { emparejar(esComision && esCargo) } label: {
                HStack {
                    if trabajando { ProgressView().tint(Paleta.sobreRelleno) }
                    Text(diferencia == 0 ? L.t("Emparejar", "Match") : L.t("Emparejar con diferencia", "Match with difference"))
                        .fontWeight(.semibold)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .buttonStyle(.glassProminent).tint(Paleta.brand)
            .disabled(trabajando)
            .padding(.horizontal, 16).padding(.bottom, 8)
        }
    }

    private func cifra(_ titulo: String, _ detalle: String, _ monto: Centavos) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(titulo).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Text(detalle).font(.subheadline).lineLimit(1)
            }
            Spacer(minLength: 8)
            Text(Money.fmt(monto)).font(.title3.weight(.bold)).monospacedDigit()
        }
    }

    private func opcion(_ titulo: String, _ detalle: String, marcada: Bool,
                        _ accion: @escaping () -> Void) -> some View {
        Button(action: accion) {
            HStack(spacing: 12) {
                Image(systemName: marcada ? "largecircle.fill.circle" : "circle")
                    .font(.title3)
                    .foregroundStyle(marcada ? Paleta.brand : Color.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(titulo).font(.subheadline).foregroundStyle(Color.primary)
                    Text(detalle).font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(marcada ? .isSelected : [])
    }
}
