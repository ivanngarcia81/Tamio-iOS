import SwiftUI

/// **Cartas y traslados, rediseñada para el Mac.**
///
/// Esta NO va a tabla, y es la diferencia con el Registro y con Servicios.
/// Una carta no es una fila: es un documento que sale por la puerta con el
/// membrete de la iglesia, y lo que alguien necesita antes de emitirla es
/// VERLA. La maqueta ya tiene ese patrón montado para Reportes —lista a la
/// izquierda, la hoja a la derecha— y es exactamente el que pide esto.
///
/// En el iPad esa hoja no cabe al lado, así que hay que entrar a otra pantalla
/// para verla. Aquí la lista y el papel conviven: se baja por las cartas con
/// las flechas y el documento se redibuja al lado.
struct PantallaCartas: View {
    let vm: CartasViewModel
    @Binding var seleccion: String?

    /// El testigo del alta lo dispara el ⌥⌘N del menú Archivo, que no alcanza
    /// el estado privado de una vista — ver `EstadoVentana.pidiendoAlta`.
    @Environment(EstadoVentana.self) private var estado

    /// **Las tres del handoff.** Emitidas es la que se abre: es lo que se
    /// consulta a diario; las plantillas se miran cuando se va a redactar y los
    /// traslados cuando alguien pregunta por un expediente.
    enum SubCartas: String, CaseIterable, Identifiable {
        case emitidas, plantillas, traslados
        var id: String { rawValue }
        var titulo: String {
            switch self {
            case .emitidas:   return L.t("Emitidas", "Issued")
            case .plantillas: return L.t("Plantillas", "Templates")
            case .traslados:  return L.t("Traslados", "Transfers")
            }
        }
    }
    @State private var sub: SubCartas = .emitidas
    @State private var plantillaElegida: String?

    /// Los traslados que enseña la tercera pestaña. Los pone quien tiene el
    /// padrón —`VentanaPrincipal`—, porque un traslado es un expediente de la
    /// ficha de alguien y no una carta.
    let traslados: [TrasladoEnLista]

    /// Una fila de la tabla de traslados, ya en palabras. El modelo guarda el
    /// estado en clave (`enviado`, `completado`, `cancelado`) y aquí se lee.
    struct TrasladoEnLista: Identifiable {
        let id: String
        let folio: String
        let persona: String
        let destino: String
        let estado: String
        /// `fechaSolicitud` de `traslados_salida`, tal como baja ("2026-09-02").
        /// **Con valor por omisión** para que quien arma la lista pueda
        /// empezar a pasarla sin que se rompa nada mientras tanto: vacía se
        /// pinta "—", que es la verdad —no se sabe—, no una fecha inventada.
        var fecha: String = ""
        /// Hoy todas vienen de `traslados_salida`, así que todas son salidas.
        /// Se lleva como clave y no se da por hecho en la vista: el día que
        /// entren los recibidos, la columna ya sabe decirlo.
        var sentido: MovimientoTraslado.Sentido = .salida
        var enCurso: Bool { estado != "completado" && estado != "cancelado" }
        var estadoLegible: String {
            switch estado {
            case "completado": return L.t("Completado", "Completed")
            case "cancelado":  return L.t("Cancelado", "Cancelled")
            case "enviado":    return L.t("Enviado", "Sent")
            default:           return estado
            }
        }
    }

    private var elegida: CartaEmitida? {
        vm.emitidas.first { $0.id == seleccion } ?? vm.emitidas.first
    }

    /// El borrador que se está a punto de emitir, mientras se pregunta.
    @State private var aEmitir: CartaEmitida?
    /// La carta cuya vista previa se está mirando.
    @State private var enPDF: CartaEmitida?
    /// El borrador cuyos huecos se están llenando («Completar datos…»).
    @State private var completando: CartaEmitida?
    @State private var trasladoElegido: String?

    var body: some View {
        HStack(spacing: 0) {
            ColumnaMaestraMac(
                pestanas: [(.emitidas, SubCartas.emitidas.titulo, vm.emitidas.count),
                           (.plantillas, SubCartas.plantillas.titulo, vm.plantillas.count),
                           (.traslados, SubCartas.traslados.titulo, traslados.isEmpty ? nil : traslados.count)],
                pestana: $sub,
                rotulo: rotuloColumna
            ) {
                switch sub {
                case .emitidas:   ForEach(vm.emitidas) { tarjeta($0) }
                case .plantillas: ForEach(vm.plantillas) { tarjetaPlantilla($0) }
                case .traslados:
                    if traslados.isEmpty {
                        Text(L.t("Los traslados salen de la ficha de cada miembro.",
                                 "Transfers come from each member's profile."))
                            .font(.sistema(size: 12)).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    ForEach(traslados) { tarjetaTraslado($0) }
                }
            }
            Group {
                switch sub {
                case .emitidas:   hoja
                case .plantillas: panelDePlantilla
                case .traslados:  detalleDeTraslado
                }
            }
            .frame(minWidth: Letra.pt(260), maxWidth: .infinity, maxHeight: .infinity)
            // En el detalle y no junto a las otras dos hojas: tres `.sheet`
            // colgados de la misma vista compiten entre sí (Servicios).
            .sheet(item: $completando) { carta in
                CompletarCarta(carta: carta) { valores, firmas in
                    Task {
                        await vm.completar(carta, valores: valores, firmas: firmas)
                        await MotorSincronizacion.compartido.sincronizar()
                        await vm.cargar()
                    }
                }
            }
        }
        .background(Color.suelo)
        // Los botones del inspector (8k).
        .onChange(of: estado.pedido) {
            switch estado.pedido {
            case .emitirCarta: aEmitir = elegida; estado.pedido = nil
            case .pdfCarta:    enPDF = elegida; estado.pedido = nil
            case .completarCarta: completando = elegida; estado.pedido = nil
            default: break
            }
        }
        .sheet(item: $enPDF) { VistaPreviaCartaMac(carta: $0) }
        .sheet(isPresented: Binding(
            get: { estado.pidiendoAlta },
            set: { estado.pidiendoAlta = $0 }
        )) {
            NuevaCarta(vm: vm) { datos in
                Task {
                    // Guardar y LUEGO sincronizar, esperando: lanzarlos a la
                    // vez deja la vuelta saliendo antes de que la operación
                    // esté en la cola. Medido en Membresía.
                    await vm.guardarBorrador(datos)
                    await MotorSincronizacion.compartido.sincronizar()
                    // Releer: la subida le dio su folio bueno y la lista
                    // seguía con el «P-N» del borrador.
                    await vm.cargar()
                }
            }
        }
        .confirmationDialog(tituloDeEmitir,
                            isPresented: Binding(get: { aEmitir != nil },
                                                 set: { if !$0 { aEmitir = nil } }),
                            titleVisibility: .visible) {
            Button(L.t("Emitir", "Issue")) { emitirConfirmada() }
            Button(L.t("Cancelar", "Cancel"), role: .cancel) { aEmitir = nil }
        } message: {
            Text(mensajeDeEmitir)
        }
    }

    private var rotuloColumna: String {
        switch sub {
        case .emitidas:   return RotuloMesMac.de(vm.emitidas.map(\.fechaEmision), siVarios: L.t("CARTAS", "LETTERS"))
        case .plantillas: return L.t("PLANTILLAS", "TEMPLATES")
        case .traslados:  return L.t("EXPEDIENTES DE TRASLADO", "TRANSFER FILES")
        }
    }

    // MARK: - Lo que le falta a una carta

    /// Las `{{variables}}` que se quedaron sin llenar al redactar, en orden y
    /// sin repetir. Son los huecos de verdad: se imprimirían con las llaves.
    static func huecos(_ c: CartaEmitida) -> [String] {
        let texto = [c.asunto, c.saludo, c.cuerpo, c.despedida].joined(separator: "\n")
        guard let re = try? NSRegularExpression(pattern: #"\{\{\s*([A-Za-z_]+)\s*\}\}"#) else { return [] }
        var vistos: [String] = []
        for m in re.matches(in: texto, range: NSRange(texto.startIndex..., in: texto)) {
            if let r = Range(m.range(at: 1), in: texto), !vistos.contains(String(texto[r])) {
                vistos.append(String(texto[r]))
            }
        }
        return vistos
    }

    /// «Fecha de membresía»: el nombre de la variable, sin artículo.
    static func rotuloHueco(_ clave: String) -> String {
        let r = sinArticulo(VariablesCarta.rotulo(clave))
        return r.prefix(1).uppercased() + r.dropFirst()
    }

    // MARK: - Las tarjetas de la columna

    private func tarjeta(_ c: CartaEmitida) -> some View {
        let el = elegida?.id == c.id
        return TarjetaMaestraMac(elegida: el, accion: { seleccion = c.id }) {
            Text(c.iniciales.isEmpty ? "?" : c.iniciales)
                .font(.sistema(size: 12, weight: .bold))
                .foregroundStyle(Paleta.brand)
                .frame(width: Letra.pt(32), height: Letra.pt(32))
                .background(Paleta.brandFill, in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(c.destinatarioNombre.isEmpty ? L.t("Sin destinatario", "No recipient") : c.destinatarioNombre)
                        .font(.sistema(size: 14, weight: .bold)).lineLimit(1)
                    Spacer(minLength: 0)
                    PildoraMac(texto: c.estadoLegible, tono: Self.tono(c.estado), chica: true)
                }
                Text(c.tipo.titulo).font(.sistema(size: 12)).lineLimit(1)
                Text("\(c.folio) · \(Fechas.diaLegible(c.fechaEmision))")
                    .font(.sistema(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }

    static func tono(_ estado: String) -> TonoMac {
        switch estado {
        case "borrador":            return .aviso
        case "emitida", "aprobada": return .ok
        default:                    return .neu
        }
    }

    private func tarjetaPlantilla(_ p: Plantilla) -> some View {
        TarjetaMaestraMac(elegida: elegidaPlantilla?.id == p.id, accion: { plantillaElegida = p.id }) {
            VStack(alignment: .leading, spacing: 2) {
                Text(p.titulo).font(.sistema(size: 14, weight: .bold)).lineLimit(1)
                Text(p.asunto.isEmpty ? L.t("Sin asunto", "No subject") : p.asunto)
                    .font(.sistema(size: 12)).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }

    private func tarjetaTraslado(_ t: TrasladoEnLista) -> some View {
        TarjetaMaestraMac(elegida: (trasladoElegido ?? traslados.first?.id) == t.id,
                          accion: { trasladoElegido = t.id }) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(t.persona).font(.sistema(size: 14, weight: .bold)).lineLimit(1)
                    Spacer(minLength: 0)
                    PildoraMac(texto: t.estadoLegible, tono: t.enCurso ? .aviso : .neu, chica: true)
                }
                Text(t.destino.isEmpty ? "—" : t.destino).font(.sistema(size: 12)).lineLimit(1)
                Text([t.folio, t.fecha.isEmpty ? "" : Fechas.diaLegible(t.fecha)]
                        .filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.sistema(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }

    // MARK: - Emitir un borrador

    /// **El aviso nombra los huecos, y por eso pregunta antes de emitir.**
    ///
    /// La hoja de redactar avisa de las `{{variables}}` que se van a quedar en
    /// blanco —ahí es el único momento en que se sabe cuáles eran, porque la
    /// carta se guarda ya resuelta—. Aquí se mira lo otro: lo que le falta a la
    /// carta como documento, que sí se ve leyendo la fila.
    private var faltaEnLaCarta: [String] {
        guard let c = aEmitir else { return [] }
        var f: [String] = Self.huecos(c).map { Self.rotuloHueco($0).lowercased() }
        if c.destinatarioNombre.trimmingCharacters(in: .whitespaces).isEmpty {
            f.append(L.t("a quién va dirigida", "who it is addressed to"))
        }
        if c.cuerpo.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            f.append(L.t("el cuerpo", "the body"))
        }
        if c.firmas.isEmpty {
            f.append(L.t("quién la firma", "who signs it"))
        }
        return f
    }

    private var tituloDeEmitir: String {
        guard let c = aEmitir else { return "" }
        return L.t("¿Emitir la carta \(c.folio)?", "Issue letter \(c.folio)?")
    }

    /// **Dice lo que falta y deja emitir igual.** Quien firma decide: una carta
    /// sin firmas guardadas se firma a mano encima del papel y sigue valiendo.
    /// Lo que no puede es firmarse sin que nadie lo haya dicho.
    private var mensajeDeEmitir: String {
        // Lo del folio, solo si todavía es «P-N»: con el CAR-2026-… ya puesto
        // el aviso sobraba (y confundía).
        let yaTieneFolio = aEmitir.map { FolioCarta.seqProvisional(de: $0.folio) == nil } ?? false
        let queda = yaTieneFolio
            ? L.t("Queda emitida y se anota en el Registro.",
                  "It becomes issued and is recorded in the Log.")
            : L.t("Queda emitida y se anota en el Registro. El folio definitivo lo asigna el servidor al sincronizar.",
                  "It becomes issued and is recorded in the Log. The definitive folio is assigned by the server when this Mac syncs.")
        let huecos = faltaEnLaCarta
        guard !huecos.isEmpty else { return queda }
        let lista = huecos.count == 1
            ? huecos[0]
            : huecos.dropLast().joined(separator: ", ")
                + L.t(" y ", " and ") + huecos[huecos.count - 1]
        return L.t("Le falta \(lista). \(queda)", "It is missing \(lista). \(queda)")
    }

    private func emitirConfirmada() {
        guard let c = aEmitir else { return }
        aEmitir = nil
        Task {
            await vm.emitir(c)
            await MotorSincronizacion.compartido.sincronizar()
            await vm.cargar()
        }
    }

    // MARK: - Plantillas

    private var elegidaPlantilla: Plantilla? {
        vm.plantillas.first { $0.id == plantillaElegida } ?? vm.plantillas.first
    }

    /// **El texto de la plantilla y, al lado, qué se sustituye.**
    ///
    /// Las dos columnas del handoff: a la izquierda lo escrito con sus
    /// `{{llaves}}` y a la derecha las variables que existen y cómo queda ya
    /// resuelto. Sin el "RESUELTO" no hay forma de saber si una plantilla dice
    /// lo que uno cree antes de mandarla a alguien.
    @ViewBuilder
    private var panelDePlantilla: some View {
        if let p = elegidaPlantilla {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(p.titulo).font(.sistema(size: 16, weight: .semibold))
                        Text(L.t("Asunto · \(p.asunto)", "Subject · \(p.asunto)"))
                            .font(.sistema(size: 12))
                            .foregroundStyle(.secondary)
                    }

                    bloqueDeTexto(L.t("TEXTO", "TEXT")) {
                        Text(p.saludo).font(.sistema(size: 12.5))
                        Text(p.cuerpoLlano).font(.sistema(size: 12.5))
                        Text(p.despedida).font(.sistema(size: 12.5))
                    }

                    bloqueDeTexto(L.t("VARIABLES", "VARIABLES")) {
                        FlowLayout(spacing: 6) {
                            ForEach(VariablesCarta.claves, id: \.self) { v in
                                Text("{{\(v)}}")
                                    .font(.sistema(size: 11, design: .monospaced))
                                    .padding(.horizontal, 8).padding(.vertical, 3)
                                    .background(.quaternary.opacity(0.5), in: Capsule())
                            }
                        }
                    }

                    bloqueDeTexto(L.t("RESUELTO", "RESOLVED")) {
                        Text(resuelto(p.cuerpoLlano))
                            .font(.sistema(size: 12.5))
                            .foregroundStyle(.secondary)
                        Text(L.t("Las variables se sustituyen al emitir la carta, y la carta se guarda ya resuelta — nunca con las llaves dentro.",
                                 "Variables are replaced when the letter is issued, and the letter is stored resolved — never with the braces still inside."))
                            .font(.sistema(size: 11))
                            .foregroundStyle(.tertiary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Button {
                        estado.pidiendoAlta = true
                    } label: {
                        Text(L.t("Escribir una carta con esta plantilla",
                                 "Write a letter from this template")).etiquetaSobreRelleno()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Paleta.brand)
                }
                .padding(24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Color.suelo)
        } else {
            ContentUnavailableView {
                Label(L.t("Sin plantillas", "No templates"), systemImage: "doc.text")
            } description: {
                Text(L.t("Las plantillas se escriben en el web y bajan solas.",
                         "Templates are written in the web app and sync down."))
            }
            .background(Color.suelo)
        }
    }

    /// **Lo que falta, marcado, no en blanco.** En la vista previa de una
    /// plantilla no hay persona elegida, y los datos del miembro salían como
    /// huecos: «certifica que  ha sido miembro desde  …», que se lee como un
    /// fallo (Iván, 3-oct). Aquí cada uno sale con su nombre entre corchetes;
    /// la carta emitida sigue sin llaves ni corchetes.
    private func resuelto(_ t: String) -> String {
        var contexto = CartaEnEdicion()
            .contextoVariables(ConfiguracionIglesiaViewModel.compartido.config)
        for clave in VariablesCarta.claves where (contexto[clave] ?? "").isEmpty {
            contexto[clave] = "[\(Self.sinArticulo(VariablesCarta.rotulo(clave)))]"
        }
        return VariablesCarta.aplicar(t, contexto)
    }

    /// «el nombre del miembro» → «nombre del miembro»; «the city» → «city».
    static func sinArticulo(_ s: String) -> String {
        for a in ["el ", "la ", "the "] where s.hasPrefix(a) { return String(s.dropFirst(a.count)) }
        return s
    }

    private func bloqueDeTexto<C: View>(_ titulo: String,
                                        @ViewBuilder contenido: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(titulo)
                .font(.sistema(size: 11, weight: .bold))
                .kerning(0.5)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 8) { contenido() }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .tarjetaMac(12)
        }
    }

    // MARK: - Traslados

    /// **Salen del padrón, no de las cartas.** Un traslado es un expediente con
    /// folio que vive en `traslados_salida`; la carta es uno de sus papeles. Por
    /// eso la lista la trae Membresía y no este ViewModel.
    ///
    /// **Sin «carta» al lado, a propósito**: en la base no hay nada que una un
    /// traslado con su carta, y emparejarlas por persona sería adivinar.
    @ViewBuilder
    private var detalleDeTraslado: some View {
        if let t = traslados.first(where: { $0.id == trasladoElegido }) ?? traslados.first {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 6) {
                        RotuloMac(texto: L.t("TRASLADO · \(t.sentido.etiqueta.uppercased())",
                                             "TRANSFER · \(t.sentido.etiqueta.uppercased())"))
                        Text(t.persona).font(.sistema(size: 24, weight: .heavy)).kerning(-0.5)
                        PildoraMac(texto: t.estadoLegible, tono: t.enCurso ? .aviso : .neu)
                    }
                    VStack(spacing: 0) {
                        filaDato(L.t("Folio", "Folio"), t.folio)
                        filaDato(L.t("Iglesia destino", "Receiving church"), t.destino.isEmpty ? "—" : t.destino)
                        filaDato(L.t("Fecha", "Date"), t.fecha.isEmpty ? "—" : Fechas.diaLegible(t.fecha), ultimo: true)
                    }
                    .tarjetaMac(14)
                    // La nota del handoff, que explica el estado ámbar.
                    Text(L.t("Un traslado sin carta sigue abierto: la persona pidió irse y todavía no se ha emitido nada.",
                             "A transfer without a letter is still open: the person has asked to move and nothing has been issued yet."))
                        .font(.sistema(size: 12.5)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: Letra.pt(560), alignment: .leading)
                .padding(.leading, 22).padding(.trailing, 20).padding(.top, 16)
            }
        } else {
            ContentUnavailableView {
                Label(L.t("Ningún traslado", "No transfers"), systemImage: "arrow.left.arrow.right")
            } description: {
                Text(L.t("Los traslados salen de la ficha de cada miembro.",
                         "Transfers come from each member's profile."))
            }
        }
    }

    private func filaDato(_ k: String, _ v: String, ultimo: Bool = false) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text(k).font(.sistema(size: 13)).foregroundStyle(.secondary)
                Spacer(minLength: 10)
                Text(v).font(.sistema(size: 13, weight: .semibold))
            }
            .padding(.horizontal, 14).padding(.vertical, 9)
            if !ultimo { Divider().padding(.horizontal, 14) }
        }
    }

    // MARK: - La hoja

    @ViewBuilder
    private var hoja: some View {
        if let c = elegida {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    // Lo que había en la banda de borrador —el folio
                    // provisional y «Emitir»— va en el inspector (8k).
                    herramientas(c).frame(maxWidth: HojaCarta.ancho)
                    HojaCarta(carta: c)
                    // Una carta sin notas no enseña una tarjeta vacía con un
                    // rótulo: enseñaría un hueco que parece un fallo.
                    if !c.observaciones.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        notasInternas(c).frame(maxWidth: HojaCarta.ancho)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.leading, 22).padding(.trailing, 20).padding(.top, 8).padding(.bottom, 20)
            }
            .background(Color.suelo)
        } else {
            ContentUnavailableView {
                Label(L.t("Todavía no hay cartas", "No letters yet"),
                      systemImage: "envelope")
            } description: {
                Text(L.t("Elige una de la lista para verla como saldrá impresa.",
                         "Pick one from the list to see it as it will be printed."))
            }
            .background(Color.suelo)
        }
    }
    private func herramientas(_ c: CartaEmitida) -> some View {
        HStack(spacing: 10) {
            Spacer(minLength: 0)
            Button(L.t("Vista previa PDF", "PDF preview")) { enPDF = c }
            Button { estado.pidiendoAlta = true } label: {
                Label(L.t("Nueva carta", "New letter"), systemImage: "plus").etiquetaSobreRelleno()
            }
            .buttonStyle(.borderedProminent)
            .tint(Paleta.brand)
        }
    }

    /// Las notas internas van FUERA del papel y lo dicen: son de quien redacta,
    /// no de quien recibe.
    private func notasInternas(_ c: CartaEmitida) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L.t("NOTAS INTERNAS", "INTERNAL NOTES"))
                .font(.sistema(size: 11, weight: .bold))
                .kerning(0.5)
                .foregroundStyle(.secondary)
            Text(c.observaciones)
                .font(.sistema(size: 12.5))
                .fixedSize(horizontal: false, vertical: true)
            Text(L.t("No se imprimen en la carta.", "Not printed on the letter."))
                .font(.sistema(size: 11))
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .tarjetaMac(12)
    }
}

// MARK: - El papel

/// La carta como sale impresa.
///
/// **Siempre en blanco con tinta oscura, también en modo oscuro.** No es un
/// descuido: esto no es una vista de la app, es una previsualización del papel,
/// y el papel es blanco. Pintarla de gris en modo oscuro enseñaría algo que no
/// se corresponde con lo que va a salir de la impresora.
struct HojaCarta: View {
    let carta: CartaEmitida
    @State private var iglesia = ConfiguracionIglesiaViewModel.compartido

    /// Carta en puntos: 8,5" × 72. La misma que usa `PDFExport`. **Pública
    /// porque la banda de borrador y las notas internas se alinean con ella**:
    /// tenerla dos veces escrita las desalinearía en cuanto una cambiara.
    static let ancho: CGFloat = 612

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            membrete
            Text(carta.asunto.isEmpty
                 ? carta.tipo.titulo.uppercased()
                 : carta.asunto.uppercased())
                .font(.system(size: 13, weight: .bold))
                .padding(.top, 30)

            // La del salario va "a quien corresponda": el nombre guardado ahí
            // es el del pastor, que ya sale en el asunto y en el texto.
            if !carta.destinatarioNombre.isEmpty && carta.tipo != .salarioPastoral {
                Text(carta.destinatarioNombre)
                    .font(.system(size: 12, weight: .semibold))
                    .padding(.top, 16)
            }
            if !carta.destinatarioDireccion.isEmpty {
                Text(carta.destinatarioDireccion)
                    .font(.system(size: 11))
                    .foregroundStyle(Color(red: 0.41, green: 0.41, blue: 0.43))
                    .padding(.top, 2)
            }

            if !carta.saludo.isEmpty {
                Text(carta.saludo)
                    .font(.system(size: 12))
                    .padding(.top, 20)
            }

            // **El cuerpo puede venir vacío en un borrador**, y una hoja con un
            // hueco en medio parece rota. Se dice que está por escribir.
            Text(carta.cuerpo.isEmpty
                 ? AttributedString(L.t("[El cuerpo de la carta todavía está en blanco]",
                                        "[The body of this letter is still empty]"))
                 : Self.conHuecos(carta.cuerpo))
                .font(.system(size: 12))
                .foregroundStyle(carta.cuerpo.isEmpty
                                 ? Color(red: 0.6, green: 0.6, blue: 0.63)
                                 : Color(red: 0.11, green: 0.11, blue: 0.12))
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 14)

            if !carta.despedida.isEmpty {
                Text(carta.despedida)
                    .font(.system(size: 12))
                    .padding(.top, 20)
            }

            firmas
            if carta.tipo == .salarioPastoral {
                BloqueNotarioPDF(anio: String(carta.fechaEmision.prefix(4)))
                    .padding(.top, 36)
            }
            Spacer(minLength: 40)
        }
        .padding(.horizontal, 40)
        .padding(.vertical, 36)
        // **Hasta** el ancho de la carta, no fijo: junto a la columna maestra
        // (8k) el hueco es más estrecho y el papel encoge. El PDF la sigue
        // midiendo a 612, que es lo que le propone `PDFExport`.
        .frame(maxWidth: Self.ancho, alignment: .leading)
        .foregroundStyle(Color(red: 0.11, green: 0.11, blue: 0.12))
        .background(.white)
        .compositingGroup()  // una sombra para el papel, no una por texto
        .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
    }

    private var membrete: some View {
        HStack(alignment: .top, spacing: 14) {
            Text(iglesia.config.iniciales)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 42, height: 42)
                .background(Paleta.brand,
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(iglesia.config.nombre.isEmpty
                     ? L.t("Tu iglesia", "Your church") : iglesia.config.nombre)
                    .font(.system(size: 16, weight: .bold))
                if !lineaDeDireccion.isEmpty {
                    Text(lineaDeDireccion)
                        .font(.system(size: 11))
                        .foregroundStyle(Color(red: 0.41, green: 0.41, blue: 0.43))
                }
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 2) {
                Text(L.t("Folio \(carta.folio)", "Folio \(carta.folio)"))
                Text(Fechas.diaLegible(carta.fechaEmision))
            }
            .font(.system(size: 11))
            .foregroundStyle(Color(red: 0.41, green: 0.41, blue: 0.43))
        }
        .padding(.bottom, 14)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Paleta.brand).frame(height: 2)
        }
    }

    /// **Las piezas vacías no se imprimen**, que es la misma regla que ya
    /// documenta Configuración para el membrete: el encabezado se cierra sin
    /// renglones en blanco.
    private var lineaDeDireccion: String {
        [iglesia.config.direccion, iglesia.config.ciudad,
         iglesia.config.estado, iglesia.config.idFiscal]
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }

    /// **El cargo debajo del nombre**, para la carta del salario: la firma la
    /// tesorera, y quien la recibe tiene que leer que es la tesorera. Se busca
    /// entre los cargos de Ajustes; en la del salario la primera firma es la
    /// del tesorero aunque su nombre se haya escrito a mano. Las demás cartas
    /// se quedan como estaban, solo con el nombre.
    private func cargo(de nombre: String) -> String? {
        guard carta.tipo == .salarioPastoral else { return nil }
        let cfg = iglesia.config
        if nombre == carta.firmas.first {
            return Catalogos.Cargos.cargo(cfg.tesoreroCargo, o: .tesorero)
        }
        return cfg.personas.first { $0.nombre == nombre }?.cargo
    }

    /// **Lo que no se llenó, en naranja y con su nombre** (8k): «Miembro
    /// desde», no `{{fecha_membresia}}`. La carta guardada no cambia.
    static func conHuecos(_ t: String) -> AttributedString {
        guard let re = try? NSRegularExpression(pattern: #"\{\{\s*([A-Za-z_]+)\s*\}\}"#) else {
            return AttributedString(t)
        }
        var salida = AttributedString()
        var resto = t[...]
        for m in re.matches(in: t, range: NSRange(t.startIndex..., in: t)) {
            guard let todo = Range(m.range, in: t), let clave = Range(m.range(at: 1), in: t) else { continue }
            salida += AttributedString(String(t[resto.startIndex..<todo.lowerBound]))
            var hueco = AttributedString(" \(PantallaCartas.rotuloHueco(String(t[clave]))) ")
            hueco.foregroundColor = Paleta.aviso
            hueco.backgroundColor = Paleta.avisoFill
            hueco.inlinePresentationIntent = .stronglyEmphasized
            salida += hueco
            resto = t[todo.upperBound...]
        }
        salida += AttributedString(String(resto))
        return salida
    }

    @ViewBuilder
    private var firmas: some View {
        if carta.firmas.isEmpty && carta.estado == "borrador" {
            // Un borrador sin firmante lo dice debajo de la raya.
            VStack(alignment: .leading, spacing: 5) {
                Rectangle().fill(Color(red: 0.11, green: 0.11, blue: 0.12).opacity(0.35)).frame(height: 1)
                Text(L.t("Pastor", "Pastor")).font(.system(size: 12, weight: .semibold))
                Text(L.t("Falta firma", "Signature missing"))
                    .font(.system(size: 11, weight: .semibold)).foregroundStyle(Paleta.aviso)
            }
            .frame(width: 200, alignment: .leading)
            .padding(.top, 48)
        }
        if !carta.firmas.isEmpty {
            HStack(alignment: .top, spacing: 40) {
                ForEach(Array(carta.firmas.enumerated()), id: \.offset) { _, f in
                    VStack(alignment: .leading, spacing: 0) {
                        Rectangle()
                            .fill(Color(red: 0.11, green: 0.11, blue: 0.12))
                            .frame(height: 1)
                        Text(f)
                            .font(.system(size: 11))
                            .foregroundStyle(Color(red: 0.41, green: 0.41, blue: 0.43))
                            .padding(.top, 6)
                        if let cargo = cargo(de: f) {
                            Text(cargo)
                                .font(.system(size: 10))
                                .foregroundStyle(Color(red: 0.55, green: 0.55, blue: 0.58))
                                .padding(.top, 1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.top, 56)
        }
    }
}

// MARK: - Vista previa del PDF

/// **La carta como saldrá, con Compartir.** Es la misma `HojaCarta` de la
/// pantalla pasada a PDF por `PDFExport`, así que lo que se ve es lo que sale.
private struct VistaPreviaCartaMac: View {
    let carta: CartaEmitida
    @Environment(\.dismiss) private var cerrar
    @Environment(\.openURL) private var abrir
    @State private var url: URL?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text(L.t("Vista previa PDF · \(carta.folio)", "PDF preview · \(carta.folio)"))
                    .font(.sistema(size: 13, weight: .semibold))
                Spacer(minLength: 0)
                if let url {
                    Button(L.t("Abrir PDF", "Open PDF")) { abrir(url) }
                    ShareLink(item: url) {
                        Label(L.t("Compartir", "Share"), systemImage: "square.and.arrow.up")
                    }
                }
                Button(L.t("Cerrar", "Close")) { cerrar() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 18).padding(.vertical, 12)
            Divider()
            ScrollView {
                HojaCarta(carta: carta).padding(24).frame(maxWidth: .infinity)
            }
            .background(Color.suelo)
        }
        .frame(width: HojaCarta.ancho + 88, height: Letra.pt(760))
        .onAppear {
            url = PDFExport.render(HojaCarta(carta: carta).environment(\.colorScheme, .light),
                                   nombre: "Carta-\(carta.folio)")
        }
    }
}

// MARK: - Completar un borrador

/// **Lo que le falta a un borrador, en una hoja.** Un campo por cada
/// `{{llave}}` que se quedó en el texto y, si nadie la firma, quién la firma.
/// Lo que se puede saber viene puesto: «Miembro desde» sale de la ficha del
/// miembro, como en «Nueva carta», y las fechas de la carta, de la carta.
struct CompletarCarta: View {
    let carta: CartaEmitida
    let alGuardar: (_ valores: [String: String], _ firmas: [String]) -> Void

    @State private var valores: [String: String] = [:]
    @State private var firmantes: [String] = []
    @State private var intentoGuardar = false
    @State private var cargado = false

    private var huecos: [String] { PantallaCartas.huecos(carta) }

    private var faltan: [String] {
        huecos.filter { (valores[$0] ?? "").trimmingCharacters(in: .whitespaces).isEmpty }
              .map(VariablesCarta.rotulo)
    }

    var body: some View {
        HojaMac(titulo: L.t("Completar \(carta.folio) · \(carta.tipo.titulo)",
                            "Complete \(carta.folio) · \(carta.tipo.titulo)"),
                rotuloGuardar: L.t("Guardar", "Save"),
                faltan: faltan,
                intentoGuardar: intentoGuardar,
                alGuardar: guardar) {
            if !huecos.isEmpty {
                SeccionHoja(titulo: L.t("DATOS QUE FALTAN", "MISSING DETAILS"),
                            nota: L.t("Se escriben en el texto de la carta, donde estaba cada hueco.",
                                      "They go into the letter text, where each gap was.")) {
                    ForEach(huecos, id: \.self) { clave in
                        FilaTexto(rotulo: PantallaCartas.rotuloHueco(clave),
                                  valor: Binding(get: { valores[clave] ?? "" },
                                                 set: { valores[clave] = $0 }),
                                  marcador: clave == "fecha_membresia"
                                    ? L.t("No está en su ficha", "Not in their record") : "")
                    }
                }
            }
            if carta.firmas.isEmpty {
                SeccionHoja(titulo: L.t("FIRMA", "SIGNATURE"),
                            nota: L.t("Opcional: sin firma guardada se firma a mano sobre el papel.",
                                      "Optional: without a saved signature it is signed by hand on paper.")) {
                    FilaFichas(rotulo: L.t("Firmas", "Signatures"), valores: $firmantes,
                               marcador: L.t("Añadir quien firma", "Add signer"))
                }
            }
        }
        .task {
            guard !cargado else { return }
            cargado = true
            var v: [String: String] = [:]
            for clave in huecos {
                switch clave {
                case "miembro_nombre": v[clave] = carta.destinatarioNombre
                case "fecha_emision":  v[clave] = NuevaCarta.fechaParaCarta(carta.fechaEmision)
                case "fecha_actual":   v[clave] = Fechas.diaLegibleLargo(Date())
                default: break
                }
            }
            valores = v
            if huecos.contains("fecha_membresia") {
                let padron = await padronParaSelector()
                let fecha = padron.first { $0.nombre == carta.destinatarioNombre }?.fechaIngreso ?? ""
                if !fecha.isEmpty, (valores["fecha_membresia"] ?? "").isEmpty {
                    valores["fecha_membresia"] = NuevaCarta.fechaParaCarta(fecha)
                }
            }
        }
    }

    private func guardar() -> Bool {
        intentoGuardar = true
        guard faltan.isEmpty else { return false }
        let firmas = firmantes.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        alGuardar(valores, firmas)
        return true
    }
}
