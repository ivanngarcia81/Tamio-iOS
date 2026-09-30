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
                        Text(L.t("La pareja guarda la diferencia y sale en Reportes.",
                                 "The match keeps the difference and it shows in Reports."))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    HStack {
                        Button(L.t("Dejar para después", "Leave for later")) { elegido = nil }
                            .buttonStyle(.glass)
                        Spacer()
                        Button {
                            Task { await emparejar(c) }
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

    private func emparejar(_ c: BancoRepository.Candidato) async {
        await hacer { try await BancoRepository.emparejar(linea, con: c.apunte) }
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
    let abrir: () -> Void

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
                        Button(apunte.tipo == .deposito ? L.t("Abrir en Depósitos", "Open in Deposits")
                                                        : L.t("Abrir en Tamio", "Open in Tamio"), action: abrir)
                            .buttonStyle(.glass)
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
