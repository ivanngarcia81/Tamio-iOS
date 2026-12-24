import SwiftUI

/// **Una línea del banco y lo que se hace con ella** — la columna de detalle
/// del iPad (handoff 4e, 14-oct): arriba qué es la línea; en medio **«¿Qué es
/// este movimiento?»**, con UNA propuesta y los datos con que se haría; abajo
/// lo que dice el banco y lo que se hizo antes con el mismo comercio.
///
/// - **Con un parecido en Tamio**: lo sugerido es emparejar con el mejor; los
///   demás y el buscador, en «Elegir otro». Si no cuadra al centavo, qué es la
///   diferencia (3b).
/// - **Sin parecido**: lo sugerido es crearlo, con la categoría que la iglesia
///   usó las veces anteriores con ese comercio. «Crear gasto» lo crea y lo
///   empareja de un toque; «Cambiar datos antes» abre la hoja de siempre.
/// - **Pendiente**: solo información; no se empareja hasta asentarse.
/// - **Emparejada o «no es de los libros»**: con quién, quién y cuándo, y
///   «Deshacer pareja».
/// - **Secretaria, plan vencido o sin red** (6a): lo mismo sin acciones; los
///   parecidos se ven como información («Podría ser»).
struct BancoDetalleLinea: View {
    let linea: BancoLineaFila
    let puedeEmparejar: Bool
    let sinRed: Bool
    let esSecretaria: Bool
    let alTerminar: () -> Void
    let alSinRed: () -> Void

    @State private var candidatos: [BancoRepository.Candidato] = []
    /// Lo sugerido: el apunte con el que se propone emparejar. Nil = crear.
    @State private var elegido: BancoRepository.Candidato?
    /// «Elegir otro» / «Buscar»: los demás parecidos y el buscador, abiertos.
    @State private var eligiendo = false
    @State private var texto = ""
    @State private var antes: [BancoRepository.Antecedente] = []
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
    private var esGasto: Bool { linea.monto < 0 }
    private var categoriaBanco: BancoCategoria.Info? { BancoCategoria.info(linea.categoria) }
    private var resuelta: Bool { linea.emparejada || linea.ignorado }
    /// C12d: el mes cerrado que ya contó esta línea.
    @State private var cerradaEn: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                chips
                cabecera
                if let cerradaEn, resuelta { FranjaMesCerrado(periodo: cerradaEn, caso: .pareja) }
                if resuelta {
                    tarjetaEmparejada
                } else if linea.pendiente {
                    Tarjeta {
                        Text(L.t("Pendiente en el banco: aún no se asienta. Se empareja cuando el banco la dé por buena.",
                                 "Pending at the bank: not posted yet. It gets matched once the bank settles it."))
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                } else if acciones {
                    queEs
                } else {
                    podriaSer
                }
                if let error {
                    Text(error).font(.footnote).foregroundStyle(Paleta.negativo)
                }
                if !resuelta {
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .top, spacing: 18) { loQueDiceElBanco; antesCon }
                        VStack(spacing: 18) { loQueDiceElBanco; antesCon }
                    }
                }
            }
            .padding(Esp.panel)
        }
        .background(Color(.systemGroupedBackground))
        .sheet(item: Binding(get: { hojaCrear.map(HojaCrear.init) }, set: { if $0 == nil { hojaCrear = nil } })) { h in
            NuevoMovimientoView(tipo: esGasto ? .gasto : .ingreso, folio: folioSugerido,
                                existente: nil, desdeBanco: h.datos) { m in
                Task { await crearYEmparejar(m) }
            }
        }
        .task { cerradaEn = await CandadoDeMeses.compartido.cierre(deLaLinea: linea.id, fecha: linea.fecha) }
        .task {
            candidatos = BancoRepository.candidatos(para: linea)
            elegido = candidatos.first
            antes = BancoRepository.antecedentes(de: linea)
            if acciones && !resuelta && !linea.pendiente {
                folioSugerido = await repositorioMovimientos().siguienteFolio(tipo: esGasto ? .gasto : .ingreso)
            }
        }
    }

    // MARK: - Cabecera

    private var chips: some View {
        // Las que no caben bajan de renglón: «Smart Checking ••3610» es largo.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { chipsContenido }
            VStack(alignment: .leading, spacing: 8) { chipsContenido }
        }
    }

    @ViewBuilder
    private var chipsContenido: some View {
        if linea.ignorado {
            chip(L.t("No es de los libros", "Not in the books"), Paleta.traspaso, Paleta.traspaso.opacity(0.14))
        } else if linea.emparejada {
            chip(L.t("Emparejada", "Matched"), Paleta.brand, Paleta.brandFill)
        } else if linea.pendiente {
            chip(L.t("Pendiente en el banco", "Pending at the bank"), .secondary, Color(.tertiarySystemFill))
        } else if candidatos.isEmpty {
            chip(L.t("No está en Tamio", "Not in Tamio"), Paleta.aviso, Paleta.avisoFill)
        } else {
            chip(L.t("Parecido en Tamio", "Similar in Tamio"), Paleta.brand, Paleta.brandFill)
        }
        if let cuenta { chip(BancoTextos.nombre(cuenta), .secondary, Color(.tertiarySystemFill)) }
        if let categoriaBanco { chip(categoriaBanco.nombre, .secondary, Color(.tertiarySystemFill)) }
    }

    private func chip(_ t: String, _ fg: Color, _ bg: Color) -> some View {
        Text(t).font(.subheadline.weight(.semibold)).foregroundStyle(fg).lineLimit(1)
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(bg, in: Capsule())
    }

    /// El logo y el comercio en grande; el texto del banco, tal cual, va
    /// abajo en «Lo que dice el banco».
    private var cabecera: some View {
        HStack(alignment: .center, spacing: 16) {
            BancoIcono(linea: linea, esPagoTarjeta: linea.emparejadoTipo == "linea", tamano: 60)
            VStack(alignment: .leading, spacing: 2) {
                Text(BancoTextos.titulo(linea)).font(.largeTitle.weight(.heavy)).lineLimit(2)
                    .minimumScaleFactor(0.7)
                Text([fechaLarga, medio].joined(separator: " · "))
                    .font(.body).foregroundStyle(.secondary)
            }
            Spacer(minLength: 12)
            Text(BancoTextos.monto(linea.monto))
                .font(.system(.largeTitle, weight: .heavy)).monospacedDigit()
                .foregroundStyle(BancoTextos.color(de: linea))
                .lineLimit(1).fixedSize()
        }
    }

    /// «Jue 8 oct 2026».
    private var fechaLarga: String {
        guard let d = Fechas.diaDeCalendario(linea.fecha) else { return linea.fecha }
        let s = L.formateador(L.t("EEE d MMM yyyy", "EEE, MMM d, yyyy")).string(from: d)
            .replacingOccurrences(of: ".", with: "")
        return s.prefix(1).uppercased() + s.dropFirst()
    }

    /// Por dónde pasó, deducido como en la hoja de crear: en cheques, una
    /// compra en un comercio es la tarjeta de débito. Plaid no lo dice.
    private var medio: String {
        if cuenta?.esTarjeta == true { return L.t("Tarjeta de crédito", "Credit card") }
        if !linea.comercio.isEmpty && esGasto { return L.t("Tarjeta de débito", "Debit card") }
        return esGasto ? L.t("Sale de la cuenta", "Money out") : L.t("Entra a la cuenta", "Money in")
    }

    // MARK: - ¿Qué es este movimiento?

    private var queEs: some View {
        panel {
            TituloSeccion(texto: L.t("¿QUÉ ES ESTE MOVIMIENTO?", "WHAT IS THIS?"))
            if let c = elegido { sugeridoEmparejar(c) } else { sugeridoCrear }
            VStack(spacing: 0) {
                if eligiendo { eleccion }
                if elegido != nil {
                    opcion("plus", esGasto ? L.t("No es ninguno: crear gasto", "None of these: create expense")
                                           : L.t("No es ninguno: crear ingreso", "None of these: create income"),
                           L.t("Con los datos del banco y lo que hiciste antes.", "With the bank’s data and what you did before."),
                           enlace: nil, raya: eligiendo) { elegido = nil; eligiendo = false }
                } else if !eligiendo {
                    opcion("magnifyingglass", L.t("Ya está en Tamio", "It’s already in Tamio"),
                           candidatos.isEmpty
                               ? L.t("Nada parecido: mismo sentido, hasta un 10 % de diferencia y 30 días.",
                                     "Nothing similar: same direction, up to 10% off and 30 days.")
                               : L.t("Hay \(candidatos.count) parecido\(candidatos.count == 1 ? "" : "s").",
                                     "\(candidatos.count) similar record\(candidatos.count == 1 ? "" : "s")."),
                           enlace: L.t("Buscar", "Search"), raya: false) { eligiendo = true }
                }
                opcion("arrow.left.arrow.right", L.t("No va en los libros", "Not in the books"),
                       L.t("Un traspaso entre cuentas de la iglesia, por ejemplo.",
                           "A transfer between the church’s accounts, for example."),
                       enlace: nil, raya: true) { Task { await noEsDeLosLibros() } }
            }
        }
    }

    /// El recuadro verde de lo sugerido: icono, qué es, por qué, los datos y
    /// los dos botones.
    private func recuadro<C: View>(_ simbolo: String, _ titulo: String, _ porque: String,
                                   @ViewBuilder _ contenido: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: simbolo).font(.system(size: 15, weight: .bold)).foregroundStyle(Paleta.sobreRelleno)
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
            contenido()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Paleta.brand.opacity(0.07), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
            .strokeBorder(Paleta.brand.opacity(0.35), lineWidth: 1.5))
    }

    private var etiquetaSugerido: some View {
        Text(L.t("Sugerido", "Suggested")).font(.footnote.weight(.semibold)).foregroundStyle(Paleta.brand)
            .padding(.horizontal, 8).padding(.vertical, 2)
            .background(Paleta.brand.opacity(0.14), in: Capsule())
    }

    /// Los seis datos, en tres columnas; en dos si la ficha es estrecha.
    private func rejilla(_ pares: [(String, String)]) -> some View {
        ViewThatFits(in: .horizontal) {
            rejilla(pares, columnas: 3).frame(minWidth: 480)
            rejilla(pares, columnas: 2)
        }
    }

    private func rejilla(_ pares: [(String, String)], columnas: Int) -> some View {
        Grid(alignment: .topLeading, horizontalSpacing: 16, verticalSpacing: 12) {
            ForEach(Array(stride(from: 0, to: pares.count, by: columnas)), id: \.self) { i in
                GridRow {
                    ForEach(pares[i..<min(i + columnas, pares.count)], id: \.0) { k, v in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(k).font(.footnote).foregroundStyle(.secondary)
                            Text(v).font(.body.weight(.semibold)).monospacedDigit().lineLimit(2)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    // Sin parecido (o «No es ninguno»): crearlo.

    /// La categoría que se propone: la que la iglesia usó antes con este
    /// comercio; si no hay antes, la que corresponde a la de Plaid.
    private var categoriaPropuesta: String {
        let tipo: TipoMovimiento = esGasto ? .gasto : .ingreso
        if let c = BancoRepository.categoriaDeAntes(antes).map(Catalogos.categoriaGuardable),
           Catalogos.clavesDeCategoria(tipo).contains(c) {
            return c
        }
        return BancoRepository.propuesta(para: linea).categoria
    }

    private var sugeridoCrear: some View {
        let p = BancoRepository.propuesta(para: linea)
        let nombre = BancoTextos.titulo(linea)
        let categoria = categoriaPropuesta
        let porque: String
        if BancoRepository.categoriaDeAntes(antes) != nil && antes.count > 1 {
            porque = L.t("Los \(antes.count) cargos anteriores de \(nombre) los registraste así.",
                         "You recorded the last \(antes.count) charges from \(nombre) like this.")
        } else if BancoRepository.categoriaDeAntes(antes) != nil {
            porque = L.t("El cargo anterior de \(nombre) lo registraste así.",
                         "You recorded the last charge from \(nombre) like this.")
        } else if categoria.isEmpty {
            porque = L.t("Elige la categoría antes de crearlo.", "Pick the category before creating it.")
        } else {
            porque = L.t("La categoría sale de lo que dice el banco. Revísala.",
                         "The category comes from what the bank says. Check it.")
        }
        return recuadro("plus", esGasto ? L.t("Un gasto que falta registrar", "An expense not recorded yet")
                                        : L.t("Un ingreso que falta registrar", "Income not recorded yet"), porque) {
            rejilla([
                (L.t("Fecha", "Date"), Fechas.diaLegibleCorto(linea.fecha)),
                (L.t("Monto", "Amount"), Money.fmt(abs(linea.monto))),
                (esGasto ? L.t("Pagado a", "Paid to") : L.t("Concepto", "Description"), p.descripcion),
                (L.t("Categoría", "Category"), categoria.isEmpty ? "—" : Catalogos.etiquetaDeCategoria(categoria)),
                (L.t("Método", "Method"), Catalogos.etiquetaDeMetodo(p.metodo)),
                ("Folio", folioSugerido.isEmpty ? "—" : folioSugerido),
            ] + filaFondo(categoria))
            botones {
                // Sin categoría no se crea de un toque: la hoja la pide.
                if categoria.isEmpty {
                    Task { await abrirCrear() }
                } else {
                    Task { await crearDirecto(categoria) }
                }
            } principal: {
                Text(esGasto ? L.t("Crear gasto", "Create expense") : L.t("Crear ingreso", "Create income"))
            } segundo: {
                Task { await abrirCrear() }
            } etiquetaSegundo: {
                Label(L.t("Cambiar datos antes", "Edit first"), systemImage: "pencil")
            }
        }
    }

    // Con parecido: emparejar.

    private func sugeridoEmparejar(_ c: BancoRepository.Candidato) -> some View {
        let a = c.apunte
        let dia = Fechas.diaDeCalendario(linea.fecha) ?? a.dia
        let dias = abs(Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: a.dia),
                                                       to: Calendar.current.startOfDay(for: dia)).day ?? 0)
        let cuando = dias == 0 ? L.t("el mismo día", "the same day")
            : dias == 1 ? L.t("un día de diferencia", "one day apart")
            : L.t("\(dias) días de diferencia", "\(dias) days apart")
        let porque = c.diferencia == 0
            ? L.t("Mismo monto, \(cuando).", "Same amount, \(cuando).")
            : L.t("Difiere \(Money.fmt(abs(c.diferencia))), \(cuando).", "Off by \(Money.fmt(abs(c.diferencia))), \(cuando).")
        let numero = String(a.folio.drop { $0 != "-" }.dropFirst())
        let titulo: String
        if a.tipo == .deposito {
            let registrado = Fechas.diaLegibleCorto(Fechas.claveDia(a.dia))
            titulo = L.t("Es el depósito del \(registrado)", "It’s the deposit from \(registrado)")
        } else if numero.isEmpty {
            titulo = a.titulo
        } else {
            titulo = a.esGasto ? L.t("Es el gasto folio \(numero)", "It’s expense #\(numero)")
                               : L.t("Es el ingreso folio \(numero)", "It’s income #\(numero)")
        }
        return recuadroEmparejar(c, titulo, porque)
    }

    private func recuadroEmparejar(_ c: BancoRepository.Candidato, _ titulo: String, _ porque: String) -> some View {
        let a = c.apunte
        var pares: [(String, String)] = [
            (L.t("Fecha en Tamio", "Date in Tamio"), Fechas.diaLegibleCorto(Fechas.claveDia(a.dia))),
            (L.t("Monto en Tamio", "Amount in Tamio"), Money.fmt(abs(a.monto))),
        ]
        if a.tipo == .deposito {
            pares.append((L.t("Detalle", "Details"), a.detalle))
        } else {
            pares += [
                (a.esGasto ? L.t("Pagado a", "Paid to") : L.t("De", "From"), a.quien.isEmpty ? "—" : a.quien),
                (L.t("Categoría", "Category"), a.categoria.isEmpty ? "—" : Catalogos.etiquetaDeCategoria(a.categoria)),
                (L.t("Método", "Method"), a.metodo.isEmpty ? "—" : Catalogos.etiquetaDeMetodo(a.metodo)),
            ]
        }
        pares.append((L.t("Diferencia", "Difference"), c.diferencia == 0 ? L.t("Ninguna", "None") : Money.fmt(abs(c.diferencia))))
        return recuadro("link", titulo, porque) {
            rejilla(pares)
            if c.diferencia != 0 { queEsLaDiferencia(c) }
            botones {
                Task { await emparejar(c, comision: esComision && esCargo(c)) }
            } principal: {
                Text(c.diferencia == 0 ? L.t("Emparejar", "Match") : L.t("Emparejar con diferencia", "Match with difference"))
            } segundo: {
                eligiendo.toggle()
            } etiquetaSegundo: {
                Label(L.t("Elegir otro", "Pick another"), systemImage: "list.bullet")
            }
        }
    }

    private func botones<P: View, S: View>(_ accion: @escaping () -> Void, @ViewBuilder principal: () -> P,
                                          segundo: @escaping () -> Void, @ViewBuilder etiquetaSegundo: () -> S) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) { botonPrincipal(accion, principal()); botonSegundo(segundo, etiquetaSegundo()) }
            VStack(alignment: .leading, spacing: 10) { botonPrincipal(accion, principal()); botonSegundo(segundo, etiquetaSegundo()) }
        }
    }

    private func botonPrincipal<P: View>(_ accion: @escaping () -> Void, _ etiqueta: P) -> some View {
        Button(action: accion) { etiqueta.fontWeight(.semibold).padding(.horizontal, 8).padding(.vertical, 4) }
            .buttonStyle(.glassProminent).tint(Paleta.brand)
            .disabled(trabajando)
    }

    private func botonSegundo<S: View>(_ accion: @escaping () -> Void, _ etiqueta: S) -> some View {
        Button(action: accion) { etiqueta.padding(.horizontal, 4).padding(.vertical, 4) }
            .buttonStyle(.glass)
            .disabled(trabajando)
    }

    /// «Elegir otro» y «Buscar»: los parecidos (marcado el sugerido) y el
    /// buscador. Tocar uno lo hace el sugerido.
    private var eleccion: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(candidatos) { c in
                filaCandidato(c)
                Divider()
            }
            TextField(L.t("Buscar en Tamio: nombre, folio o monto", "Search Tamio: name, number or amount"), text: $texto)
                .textFieldStyle(.roundedBorder)
                .padding(.vertical, 10)
            let hallados = BancoRepository.buscar(texto, para: linea)
            ForEach(hallados) { c in
                filaCandidato(c)
                Divider()
            }
            if hallados.isEmpty && !texto.trimmingCharacters(in: .whitespaces).isEmpty {
                Text(BancoTextos.sinResultados(texto)).font(.footnote).foregroundStyle(.secondary)
                    .padding(.bottom, 8)
            }
        }
    }

    private func filaCandidato(_ c: BancoRepository.Candidato) -> some View {
        let marcado = elegido?.id == c.id
        return Button {
            elegido = c
            esComision = false
            eligiendo = false
        } label: {
            HStack(spacing: 12) {
                Image(systemName: marcado ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(marcado ? Paleta.brand : Color.secondary)
                contenidoCandidato(c)
            }
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(marcado ? .isSelected : [])
    }

    private func contenidoCandidato(_ c: BancoRepository.Candidato) -> some View {
        HStack(spacing: 12) {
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
    }

    private func opcion(_ simbolo: String, _ titulo: String, _ detalle: String, enlace: String?, raya: Bool,
                        _ accion: @escaping () -> Void) -> some View {
        Button(action: accion) {
            HStack(spacing: 12) {
                Image(systemName: simbolo).font(.system(size: 15, weight: .semibold)).foregroundStyle(.secondary)
                    .frame(width: 34, height: 34).background(Color(.tertiarySystemFill), in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(titulo).font(.body.weight(.semibold))
                    Text(detalle).font(.subheadline).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                if let enlace { Text(enlace).font(.body.weight(.medium)).foregroundStyle(Paleta.enlace) }
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(trabajando)
        .overlay(alignment: .top) { if raya { Divider() } }
    }

    /// Sin acciones (6a): los parecidos como información y por qué no se puede.
    private var podriaSer: some View {
        panel {
            TituloSeccion(texto: L.t("PODRÍA SER", "COULD BE"))
            if candidatos.isEmpty {
                Text(L.t("Nada parecido en Tamio.", "Nothing similar in Tamio."))
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(Array(candidatos.enumerated()), id: \.element.id) { i, c in
                if i > 0 { Divider() }
                contenidoCandidato(c)
            }
            notaSinAcciones
        }
    }

    // MARK: - Abajo: el banco y lo de antes

    private var loQueDiceElBanco: some View {
        panel {
            TituloSeccion(texto: L.t("LO QUE DICE EL BANCO", "WHAT THE BANK SAYS"))
            par(L.t("Descripción", "Description"), Text(linea.nombre).font(.subheadline.monospaced()))
            par(L.t("Fecha", "Date"), Text(fechaLarga))
            if let cuenta { par(L.t("Cuenta", "Account"), Text(BancoTextos.nombre(cuenta))) }
            if let categoriaBanco { par(L.t("Categoría del banco", "Bank category"), Text(categoriaBanco.nombre)) }
        }
    }

    private func par(_ k: String, _ v: Text) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(k).font(.footnote).foregroundStyle(.secondary)
            v.font(.body)
        }
    }

    private var antesCon: some View {
        panel {
            TituloSeccion(texto: L.t("ANTES CON \(BancoTextos.titulo(linea).uppercased())",
                                     "BEFORE WITH \(BancoTextos.titulo(linea).uppercased())"))
            if antes.isEmpty {
                Text(linea.comercio.isEmpty
                     ? L.t("El banco no dice qué comercio es: no hay con qué comparar.",
                           "The bank doesn’t name the merchant: nothing to compare with.")
                     : L.t("Es la primera vez que sale en el banco.", "First time it shows up at the bank."))
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(antes) { v in
                let numero = String(v.apunte.folio.drop { $0 != "-" }.dropFirst())
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(BancoTextos.monto(v.linea.monto) + (numero.isEmpty ? "" : " · Folio \(numero)"))
                            .font(.body.weight(.semibold)).monospacedDigit()
                        Text([Fechas.diaLegibleCorto(v.linea.fecha),
                              v.apunte.categoria.isEmpty ? "" : Catalogos.etiquetaDeCategoria(v.apunte.categoria)]
                                .filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(L.t("Emparejado", "Matched")).font(.subheadline.weight(.semibold)).foregroundStyle(Paleta.brand)
                }
            }
        }
    }

    private func panel<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 14) { c() }
            .padding(.horizontal, 20).padding(.vertical, 18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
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
                    .disabled(trabajando || cerradaEn != nil)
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

    /// G: la hoja con lo que dice la línea y la categoría de antes.
    private func abrirCrear() async {
        if folioSugerido.isEmpty {
            folioSugerido = await repositorioMovimientos().siguienteFolio(tipo: esGasto ? .gasto : .ingreso)
        }
        let p = BancoRepository.propuesta(para: linea)
        let mascara = cuenta.map { $0.mascara.isEmpty ? $0.nombre : "••\($0.mascara)" } ?? ""
        hojaCrear = .init(
            referencia: [Fechas.diaLegibleCorto(linea.fecha), mascara].filter { !$0.isEmpty }.joined(separator: " · "),
            nombre: linea.nombre, monto: linea.monto,
            fecha: (Fechas.diaDeCalendario(linea.fecha) ?? Date()).addingTimeInterval(12 * 3600),
            descripcion: p.descripcion, categoria: categoriaPropuesta, metodo: p.metodo)
    }

    private func crearYEmparejar(_ m: Movimiento) async {
        await hacer { try await BancoRepository.crearYEmparejar(m, con: linea) }
    }

    /// F3 nota 4: el fondo que tomará, el de la categoría sugerida. Para
    /// cambiarlo, «Cambiar datos antes». Solo si la iglesia separa fondos.
    private func filaFondo(_ categoria: String) -> [(String, String)] {
        let fondos = FondosViewModel.compartido
        guard fondos.hayFondos else { return [] }
        let id = fondos.fondoPorOmision(categoria: categoria)
        return [(L.t("Fondo", "Fund"), fondos.fondo(id)?.nombre ?? L.t("Fondo general", "General fund"))]
    }

    private func crearDirecto(_ categoria: String) async {
        await hacer { try await BancoRepository.crearYEmparejar(linea, categoria: categoria, folio: folioSugerido) }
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
                eleccionDiferencia(L.t("Comisión del banco", "Bank fee"),
                                   L.t("Crea un gasto de \(dif) · \(categoria)", "Creates a \(dif) expense · \(categoria)"),
                                   marcada: esComision) { esComision = true }
                Divider()
                eleccionDiferencia(L.t("Dejarla anotada", "Just note it"),
                                   L.t("La pareja guarda la diferencia y sale en Reportes", "The match keeps the difference and it shows in Reports"),
                                   marcada: !esComision) { esComision = false }
            }
        } else {
            Text(L.t("La pareja guarda la diferencia y sale en Reportes.",
                     "The match keeps the difference and it shows in Reports."))
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func eleccionDiferencia(_ titulo: String, _ detalle: String, marcada: Bool,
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

    private var renglones: [BancoRepository.Conciliacion.Renglon] { c.renglones }

    private func numero(_ n: Int) -> String {
        let f = NumberFormatter()
        f.numberStyle = .spellOut
        f.locale = L.locale
        return f.string(from: NSNumber(value: n)) ?? "\(n)"
    }

    private var notaPendientes: String? { c.notaPendientes }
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
    /// C12d: el mes cerrado que ya contó esta línea.
    @State private var cerradaEn: String?

    var body: some View {
        NavigationStack {
            List {
                if let cerradaEn, linea.emparejada || linea.ignorado {
                    Section { FranjaMesCerrado(periodo: cerradaEn, caso: .pareja).filaSuelta() }
                }
                // Con un apunte de Tamio, banco y Tamio lado a lado (handoff 5);
                // un traspaso o «No es de los libros» siguen como estaban.
                if let a = parejaConTamio {
                    conTamio(a)
                } else {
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
            .navigationDestination(for: Paso.self) { p in
                switch p {
                case .movimiento(let id):
                    if let m = BancoRepository.movimiento(id) { MovimientoDetalle(m: m) }
                case .otro:
                    List { sugeridos; buscador }
                        .listStyle(.insetGrouped)
                        .navigationTitle(L.t("Emparejar con otro", "Match another"))
                        .navigationBarTitleDisplayMode(.inline)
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
        .task { cerradaEn = await CandadoDeMeses.compartido.cierre(deLaLinea: linea.id, fecha: linea.fecha) }
    }

    // MARK: La línea

    private var cabecera: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 4) {
                Text([Fechas.diaLegibleCorto(linea.fecha), cuenta.map(BancoTextos.nombre)]
                        .compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
                // El icono de la lista también aquí (2-oct: en la hoja salía
                // «United Airlines» sin su logo).
                HStack(spacing: 8) {
                    BancoIcono(linea: linea, esPagoTarjeta: linea.emparejadoTipo == "linea", tamano: 24)
                    if linea.comercio.isEmpty {
                        Text(linea.nombre).font(.system(.subheadline, design: .monospaced))
                    } else {
                        Text(linea.comercio).font(.body.weight(.medium))
                    }
                }
                if !linea.comercio.isEmpty {
                    Text(linea.nombre).font(.system(.subheadline, design: .monospaced))
                }
            }
            Spacer(minLength: 8)
            Text(BancoTextos.monto(linea.monto))
                .font(.title2.weight(.bold)).monospacedDigit()
                .foregroundStyle(BancoTextos.color(de: linea))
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
            let hallados = BancoRepository.buscar(texto, para: linea)
            ForEach(hallados) { c in filaCandidato(c) }
            if hallados.isEmpty && !texto.trimmingCharacters(in: .whitespaces).isEmpty {
                Text(BancoTextos.sinResultados(texto))
                    .font(.footnote).foregroundStyle(.secondary)
            }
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

    // MARK: 3d · emparejada con un apunte (handoff 5): banco y Tamio, renglón por renglón

    /// Antes la hoja solo decía «Diferencia de $0.91» y había que adivinar qué
    /// más no cuadraba. Ahora monto, fecha y a quién se comparan uno por uno.
    private var parejaConTamio: BancoRepository.Apunte? {
        linea.emparejada && !linea.ignorado ? BancoRepository.pareja(de: linea) : nil
    }

    private enum Paso: Hashable { case movimiento(String), otro }

    /// Un renglón de la comparación. `neutro`: se enseña sin veredicto (un
    /// Zelle no trae comercio con qué comparar; la tarjeta asienta días después).
    private struct Renglon: Identifiable {
        enum Veredicto { case coincide, neutro, difiere }
        let id: String
        let banco: String
        let tamio: String
        let veredicto: Veredicto
        var nota: String? = nil
    }

    private func renglones(_ a: BancoRepository.Apunte) -> [Renglon] {
        var r: [Renglon] = []
        let dif = abs(a.monto) - abs(linea.monto)
        let montos = (BancoTextos.monto(linea.monto), BancoTextos.monto(a.monto))
        if dif == 0 {
            r.append(.init(id: L.t("Monto", "Amount"), banco: montos.0, tamio: montos.1, veredicto: .coincide))
        } else if let id = linea.comisionId {
            // La diferencia ya se explicó con un gasto de comisión: cuadra.
            let folio = BancoRepository.apunte(id).map(\.folio).flatMap { $0.isEmpty ? nil : " (\($0))" } ?? ""
            r.append(.init(id: L.t("Monto", "Amount"), banco: montos.0, tamio: montos.1, veredicto: .neutro,
                           nota: L.t("Comisión \(Money.fmt(abs(dif)))\(folio)", "Bank fee \(Money.fmt(abs(dif)))\(folio)")))
        } else {
            let cuanto = Money.fmt(abs(dif))
            r.append(.init(id: L.t("Monto", "Amount"), banco: montos.0, tamio: montos.1, veredicto: .difiere,
                           nota: dif > 0 ? L.t("\(cuanto) más", "\(cuanto) more") : L.t("\(cuanto) menos", "\(cuanto) less")))
        }

        let cal = Calendar.current
        let diaBanco = Fechas.diaDeCalendario(linea.fecha).map { cal.startOfDay(for: $0) }
        let dias = diaBanco.flatMap { cal.dateComponents([.day], from: $0, to: cal.startOfDay(for: a.dia)).day } ?? 0
        let fechas = (Fechas.diaLegibleCorto(linea.fecha), Fechas.diaLegibleCorto(Fechas.claveDia(a.dia)))
        let cuantos = abs(dias) == 1 ? L.t("1 día", "1 day") : L.t("\(abs(dias)) días", "\(abs(dias)) days")
        let nota = dias < 0 ? L.t("\(cuantos) antes", "\(cuantos) earlier") : L.t("\(cuantos) después", "\(cuantos) later")
        // Hasta 3 días es lo que tarda en asentar una tarjeta: no es diferencia.
        r.append(.init(id: L.t("Fecha", "Date"), banco: fechas.0, tamio: fechas.1,
                       veredicto: dias == 0 ? .coincide : abs(dias) <= 3 ? .neutro : .difiere,
                       nota: dias == 0 ? nil : nota))

        let enBanco = linea.comercio.isEmpty ? BancoTextos.titulo(linea) : linea.comercio
        let veredicto: Renglon.Veredicto
        if linea.comercio.isEmpty || a.quien.isEmpty {
            veredicto = .neutro
        } else {
            let b = Self.normal(linea.comercio), t = Self.normal(a.quien)
            veredicto = b.contains(t) || t.contains(b) ? .coincide : .difiere
        }
        r.append(.init(id: a.esGasto ? L.t("Pagado a", "Payee") : L.t("De", "From"),
                       banco: enBanco, tamio: a.quien.isEmpty ? "—" : a.quien, veredicto: veredicto))
        return r
    }

    /// «McDonald's» y «MCDONALDS» son el mismo: sin mayúsculas, acentos ni signos.
    private static func normal(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .filter { $0.isLetter || $0.isNumber }
    }

    private func nombreDe(_ a: BancoRepository.Apunte) -> String {
        a.folio.isEmpty ? a.titulo : a.folio
    }

    /// «Automática · 8 oct, 06:12» o «A mano · Ivan Garcia, 13 oct, 22:46».
    private var quienYCuando: String {
        let cuando = linea.emparejadoEn.flatMap { Fechas.desdeISO($0) ?? Fechas.desdeTexto($0) }
            .map { L.formateador(L.t("d MMM, HH:mm", "MMM d, HH:mm")).string(from: $0) }
        let por = linea.emparejadoPor ?? ""
        if por.isEmpty || por == "auto" {
            let base = por == "auto" ? L.t("Automática", "Automatic") : L.t("A mano", "By hand")
            return base + (cuando.map { " · \($0)" } ?? "")
        }
        return L.t("A mano · ", "By hand · ") + por + (cuando.map { ", \($0)" } ?? "")
    }

    @ViewBuilder
    private func conTamio(_ a: BancoRepository.Apunte) -> some View {
        let filas = renglones(a)
        let diferencias = filas.filter { $0.veredicto == .difiere }.count
        Section { cabeceraEmparejada(diferencias: diferencias) }
        Section {
            registro(a)
            comparacion(filas)
            if diferencias > 0, acciones,
               let mejor = BancoRepository.parecidosClaros([linea])[linea.id]?.apunte, mejor.id != a.id {
                aviso(diferencias: diferencias, total: filas.count, mejor: mejor)
            }
            Label(quienYCuando, systemImage: "circle.fill")
                .font(.subheadline).foregroundStyle(.secondary)
                .labelStyle(PuntoPequeno())
        } header: {
            Text(L.t("EMPAREJADA CON", "MATCHED WITH"))
        }
        if acciones {
            Section {
                NavigationLink(value: Paso.otro) {
                    Label(L.t("Emparejar con otro registro", "Match a different record"), systemImage: "magnifyingglass")
                        .foregroundStyle(Color.primary)
                }
                .disabled(cerradaEn != nil)
                // Los colores van puestos a mano: con `role: .destructive` la
                // explicación también salía en rojo y el icono, en el verde de marca.
                Button(role: .destructive) {
                    Task { await hacer { try await BancoRepository.deshacer(linea) } }
                } label: {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L.t("Deshacer pareja", "Undo match")).foregroundStyle(cerradaEn == nil ? Paleta.negativo : .secondary)
                            Text(L.t("Vuelve a Sin apuntar y \(nombreDe(a)) pierde «Visto en el banco». Nada se borra.",
                                     "Goes back to Not in Tamio and \(nombreDe(a)) loses “Seen at the bank”. Nothing is deleted."))
                                .font(.footnote).foregroundStyle(Color.secondary)
                        }
                    } icon: {
                        Image(systemName: "arrow.uturn.backward").foregroundStyle(cerradaEn == nil ? Paleta.negativo : .secondary)
                    }
                }
                .disabled(trabajando || cerradaEn != nil)
            }
        } else {
            Section { notaSinAcciones }
        }
    }

    private func cabeceraEmparejada(diferencias: Int) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text([fechaConDia, cuenta.map(BancoTextos.nombre)].compactMap { $0 }.joined(separator: " · "))
                .font(.subheadline).foregroundStyle(.secondary)
            HStack(spacing: 12) {
                BancoIcono(linea: linea, esPagoTarjeta: false, tamano: 44)
                Text(BancoTextos.titulo(linea))
                    .font(.title2.weight(.bold))
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(BancoTextos.monto(linea.monto))
                    .font(.title2.weight(.heavy)).monospacedDigit()
                    .foregroundStyle(BancoTextos.color(de: linea))
                    .fixedSize()
            }
            HStack(spacing: 6) {
                pastilla(L.t("Emparejada", "Matched"), Paleta.brand)
                if diferencias > 0 {
                    pastilla(diferencias == 1 ? L.t("1 diferencia", "1 difference")
                                              : L.t("\(diferencias) diferencias", "\(diferencias) differences"),
                             Paleta.aviso)
                }
            }
            Text(linea.nombre)
                .font(.system(.subheadline, design: .monospaced)).foregroundStyle(.secondary)
        }
        .padding(.vertical, 6)
    }

    /// «Mar 7 oct».
    private var fechaConDia: String {
        guard let d = Fechas.diaDeCalendario(linea.fecha) else { return linea.fecha }
        let s = L.formateador(L.t("EEE d MMM", "EEE, MMM d")).string(from: d)
            .replacingOccurrences(of: ".", with: "")
        return s.prefix(1).uppercased() + s.dropFirst()
    }

    private func pastilla(_ texto: String, _ color: Color) -> some View {
        Text(texto)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 9).padding(.vertical, 4)
            .background(color.opacity(0.15), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    @ViewBuilder
    private func registro(_ a: BancoRepository.Apunte) -> some View {
        let tipo = a.tipo == .deposito ? L.t("Depósito", "Deposit")
            : a.esGasto ? L.t("Gasto \(a.folio)", "Expense \(a.folio)") : L.t("Ingreso \(a.folio)", "Income \(a.folio)")
        let contenido = HStack(spacing: 12) {
            Image(systemName: a.tipo == .deposito ? "building.columns" : "receipt")
                .font(.body.weight(.medium))
                .frame(width: 40, height: 40)
                .background(Color(.tertiarySystemFill), in: Circle())
            VStack(alignment: .leading, spacing: 1) {
                Text(a.titulo).font(.body.weight(.semibold)).foregroundStyle(Color.primary)
                Text(tipo.trimmingCharacters(in: .whitespaces)).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        if a.tipo == .movimiento, BancoRepository.movimiento(a.id) != nil {
            NavigationLink(value: Paso.movimiento(a.id)) { contenido }
        } else {
            contenido
        }
    }

    private func comparacion(_ filas: [Renglon]) -> some View {
        Grid(alignment: .topLeading, horizontalSpacing: 12, verticalSpacing: 10) {
            GridRow {
                Color.clear.frame(width: 1, height: 1)
                Text(L.t("BANCO", "BANK"))
                Text("TAMIO")
            }
            .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            ForEach(filas) { f in
                GridRow {
                    Text(f.id).font(.subheadline).foregroundStyle(.secondary)
                    Text(f.banco).font(.body.weight(.semibold)).monospacedDigit()
                        .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 5) {
                            Text(f.tamio).font(.body.weight(.semibold)).monospacedDigit()
                                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                                .foregroundStyle(f.veredicto == .difiere ? Paleta.aviso : Color.primary)
                            if f.veredicto == .coincide {
                                Image(systemName: "checkmark").font(.footnote.weight(.bold)).foregroundStyle(Paleta.brand)
                            }
                        }
                        if let nota = f.nota {
                            Text(nota).font(.footnote.weight(.semibold))
                                .foregroundStyle(f.veredicto == .difiere ? Paleta.aviso : Color.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func aviso(diferencias: Int, total: Int, mejor: BancoRepository.Apunte) -> some View {
        let que = diferencias == total ? L.t("Nada cuadra.", "Nothing matches.")
            : diferencias == 1 ? L.t("Algo no cuadra.", "Something doesn’t match.")
            : L.t("\(diferencias) cosas no cuadran.", "\(diferencias) things don’t match.")
        let como = [mejor.quien.isEmpty ? mejor.titulo : mejor.quien,
                    Fechas.diaLegibleCorto(Fechas.claveDia(mejor.dia)),
                    BancoTextos.monto(mejor.monto)].joined(separator: " · ")
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: "exclamationmark.triangle").foregroundStyle(Paleta.aviso)
                (Text(que + " ").fontWeight(.semibold)
                 + Text(L.t("\(nombreDe(mejor)) se parece más: \(como).", "\(nombreDe(mejor)) looks closer: \(como).")))
                    .font(.subheadline)
            }
            Button(L.t("Cambiar a \(nombreDe(mejor))", "Switch to \(nombreDe(mejor))")) {
                Task { await hacer { try await BancoRepository.emparejar(linea, con: mejor) } }
            }
            .buttonStyle(.borderedProminent).tint(Paleta.brand)
            .disabled(trabajando)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Paleta.aviso.opacity(0.12), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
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
                .disabled(trabajando || cerradaEn != nil)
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
