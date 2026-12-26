import SwiftUI
import UniformTypeIdentifiers

/// El panel de detalle de un movimiento: etiquetas, título y monto, acciones,
/// los campos, el rastro de auditoría y el comprobante. Fiel al handoff.
/// Recoge la altura MÁXIMA entre las tarjetas para igualarlas sin bucles.
private struct AlturaTarjetaKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

struct MovimientoDetalle: View {
    let m: Movimiento
    var onEditar: (() -> Void)? = nil
    /// Altura común de las dos tarjetas del pie (audit / comprobante).
    @State private var alturaTarjetas: CGFloat = 0
    /// Devuelve el nombre del archivo elegido para el comprobante (adjuntar o
    /// reemplazar). La vista padre lo guarda vía el repositorio.
    var onComprobante: ((String) -> Void)? = nil
    @State private var mostrarImportador = false
    /// Abrir el comprobante pide una URL firmada al almacén: puede tardar y
    /// puede fallar (sin red, ruta borrada del bucket). Las dos cosas se dicen.
    @State private var abriendoComprobante = false
    @State private var errorComprobante: String?
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var tamanoLetra
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(Navegacion.self) private var nav: Navegacion?
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?
    /// Lo que la ficha del iPad necesita saber fuera del movimiento (handoff 7,
    /// 4i y 4j): en qué corte va y si hay banco con el que conciliar. Se lee
    /// una vez por movimiento, no en cada pintada.
    @State private var corteInfo: OfflineDepositosRepository.CorteDeMovimiento?
    @State private var hayBanco = false
    @State private var sinLlegar = false
    /// La línea del banco que lo vio: la del propio movimiento o, en un
    /// ingreso en efectivo, la de su depósito (`porDeposito`).
    @State private var lineaBanco: BancoLineaFila?
    @State private var porDeposito = false
    /// Lo que el servidor apuntó de este movimiento (altas, ediciones,
    /// aprobaciones…), ya bajado a la base.
    @State private var eventos: [EventoMovimiento] = []
    @State private var fondos = FondosViewModel.compartido
    /// El comprobante de donativo entregado (Iván, 2-nov), solo en gastos.
    @State private var viendoDonativo = false
    /// C12: en un mes cerrado la ficha se ve y admite el comprobante; no se edita.
    @State private var candado = CandadoDeMeses.compartido
    private var cerrado: Bool { candado.bloqueado(m.fecha) }

    /// «Fondo general» o el nombre del fondo, con «(restringido)» si lo es.
    /// Solo sale si la iglesia separa fondos (F3 nota 9).
    private var nombreFondo: String? {
        guard fondos.hayFondos else { return nil }
        guard let f = fondos.fondo(m.fondo) else { return L.t("Fondo general", "General fund") }
        return f.restringido ? L.t("\(f.nombre) (restringido)", "\(f.nombre) (restricted)") : f.nombre
    }
    /// En iPad el detalle es una COLUMNA, no la pantalla: una barra inferior
    /// propia ahí quedaría bajo la columna de la lista y compartiendo borde con
    /// ella. Las acciones se quedan donde están. Es la misma frontera que en
    /// Ingresos y en Depósitos.
    private var compacto: Bool { sizeClass == .compact }
    private var color: Color { Paleta.categoria(m.claveCategoria, nombre: m.categoria) }

    /// Texto que se comparte con el sistema (ShareLink).
    private var textoCompartir: String {
        "\(m.titular) — \(Money.fmt(m.monto)) (\(m.metodo)) · Folio \(m.folio)"
    }

    var body: some View {
        ScrollView {
            // **El iPad tiene su propia ficha** (handoff 7, 4i y 4j): cabecera
            // con franja, el camino al banco y el historial. El teléfono sigue
            // como estaba.
            if compacto { contenidoTelefono } else { contenidoAncho }
        }
        .colchonInferior()
        .background(Color(.systemGroupedBackground))
        .scrollEdgeEffectStyle(.soft, for: .all)
        .toolbar { barra }
        .task(id: m) { cargarRecorrido() }
        .task { await fondos.cargar() }
        // Una edición se apunta en el servidor y baja en la vuelta siguiente:
        // sin esto, la ficha abierta no la enseñaba hasta volver a entrar.
        .onChange(of: MotorSincronizacion.compartido.ultimaSincronizacion) { cargarRecorrido() }
        .sheet(isPresented: $viendoDonativo) {
            DonativoEntregadoPDFSheet(hoja: DonativoEntregadoHojaPDF(
                m: m, iglesia: ConfiguracionIglesiaViewModel.compartido.config,
                fondo: m.fondo == nil ? nil : fondos.fondo(m.fondo)?.nombre))
        }
        .elegirComprobante(isPresented: $mostrarImportador) { resultado in
            // **Se sube, no solo se apunta el nombre.** Se guardaba
            // `lastPathComponent` sin subir nada al almacén, así que el
            // movimiento decía tener comprobante y «Ver comprobante» no
            // encontraba ningún archivo — y el aviso de Por revisar se apagaba
            // con un papel que no existe (QA del 12-oct). Lo mismo que hace la
            // hoja de alta: si la subida falla, se dice y no se escribe nada.
            if case .success(let url) = resultado {
                Task { await subirComprobante(url) }
            }
        }
    }

    /// Sin `guard !compacto`: una ficha que nace estrecha (Split View) y se
    /// ensancha se quedaba sin corte ni banco.
    private func cargarRecorrido() {
        let corte = OfflineDepositosRepository.corteDelMovimiento(m.id)
        let marcas = BancoRepository.marcasDeLista()
        let delDeposito = corte?.depositoId.flatMap { marcas.vistos[$0] }
        corteInfo = corte
        hayBanco = BancoRepository.estado().hayBanco
        lineaBanco = marcas.vistos[m.id] ?? delDeposito
        porDeposito = marcas.vistos[m.id] == nil && delDeposito != nil
        sinLlegar = marcas.sinLlegar.contains(m.id)
            || (corte?.depositoId.map { marcas.sinLlegar.contains($0) } ?? false)
        eventos = OfflineMovimientosRepository.historial(de: m.id)
    }

    private var contenidoTelefono: some View {
        VStack(alignment: .leading, spacing: 20) {
            etiquetas
            cabecera
            if cerrado { FranjaMesCerrado(periodo: CandadoDeMeses.periodo(m.fecha)) }
            // La tira de acciones entre el titular y los campos desaparece
            // en el teléfono: baja a su propia barra. Arriba se queda lo
            // que dice QUÉ es este movimiento —las etiquetas, el titular y
            // el importe—, que es justo lo que el pulgar tapa si las
            // acciones se quedan a media altura.
            if !compacto { acciones }
            campos
            auditYComprobante
        }
        .padding(Esp.panel)
    }

    private var etiquetas: some View {
        // Con letra de accesibilidad las pastillas bajan de renglón en vez de
        // partirse («Donati-vo», «Sin deposi-tar»).
        let disposicion = tamanoLetra.isAccessibilitySize
            ? AnyLayout(RenglonesQueSeParten(espacio: 8)) : AnyLayout(HStackLayout(spacing: 8))
        return disposicion {
            // Lo guardado es la clave; aquí se lee la etiqueta del idioma de
            // ahora. Una categoría de la iglesia sale con su propio nombre.
            Pill(texto: Catalogos.etiquetaDeCategoria(m.categoria), color: color)
            Pill(texto: "Folio \(m.folio)", color: .gray)
            // Un gasto en efectivo no va a ningún corte.
            if m.esIngreso && m.sinDepositar {
                Pill(texto: L.t("Sin depositar", "Not deposited"), color: Paleta.aviso)
            }
            // Un gasto marcado para revisar sale en "Por revisar". Se capturaba
            // y se guardaba, pero la ficha no lo decía por ningún lado: había
            // que volver a abrir la hoja de edición para saberlo.
            if m.marcadoPendiente {
                Pill(texto: L.t("Pendiente de revisar", "Flagged for review"), color: Paleta.aviso)
            }
        }
    }

    private var cabecera: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(m.titular).font(.title.weight(.bold))
            AmountText(cents: m.monto, size: 30, ingreso: m.esIngreso)
            if let visto = VistoEnBanco.para(m.id) {
                VistoEnBanco(linea: visto, monto: m.monto).padding(.top, 4)
            }
            // Quién lo registró ya lo dice el rastro de auditoría, más abajo.
            //
            // **Y en iPad esta línea sobra.** La tarjeta de abajo repite las
            // dos cosas con más detalle —"Fecha y hora: 6 sep 2026, 21:43" y
            // "Método: Efectivo"— y ahí se ve sin desplazar. En el teléfono no:
            // la tarjeta cae por debajo del pliegue y esta línea es lo único
            // que dice el método y la hora al abrir, así que ahí se queda.
            if compacto {
                Text("\(Catalogos.etiquetaDeMetodo(m.metodo)) · \(m.hora)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// **Las acciones, arriba en la barra.** Estaban en una tira a media
    /// altura y luego en una barra inferior propia; su sitio es la barra, que
    /// es donde el pulgar las busca sin tapar el importe.
    ///
    /// El clip y el compartir van en un `ToolbarItemGroup`, que **funde las dos
    /// cápsulas en una**: son las dos formas de mover el papel de este
    /// movimiento —adjuntarlo y mandarlo— y leerlas como un bloque separa de un
    /// vistazo lo que solo consulta de lo único que cambia el dato. "Editar" va
    /// aparte, tras un `ToolbarSpacer`, y con su palabra: la jerarquía de una
    /// acción la lleva el texto, no el color.
    @ToolbarContentBuilder
    private var barra: some ToolbarContent {
        if compacto {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if puedeComprobante { botonComprobante }
                botonCompartir
            }
            if onEditar != nil {
                ToolbarSpacer(.fixed, placement: .topBarTrailing)
                ToolbarItem(placement: .topBarTrailing) {
                    botonEditar
                }
            }
        }
    }

    /// La tira de la columna del iPad, donde la barra es de la pantalla entera
    /// y estas acciones no pueden subir a ella.
    private var acciones: some View {
        HStack(spacing: 10) {
            // El cristal se pone AQUÍ y no en cada botón: en la barra del
            // teléfono la cápsula la pone el sistema, y esta tira es el único
            // sitio donde el botón tiene que traerla.
            if puedeComprobante { botonComprobante.buttonStyle(.glass) }
            botonCompartir.buttonStyle(.glass)
            if onEditar != nil { botonEditar.buttonStyle(.glass) }
            // El Spacer empuja las cápsulas a la izquierda en la columna del
            // iPad; en la barra del teléfono lo pone ya `BarraInferior`.
            if !compacto { Spacer() }
        }
        .font(.subheadline)
    }

    /// Este botón decía "Ver comprobante" cuando ya había uno y lo que abría
    /// era el selector de archivos: pulsarlo para verlo llevaba a reemplazarlo.
    /// Ahora ver es ver y adjuntar es adjuntar.
    /// Abierta solo para mirar (desde la línea del banco), sin quién guarde:
    /// adjuntar y editar no harían nada, así que no salen. Ver sí.
    private var puedeComprobante: Bool { onComprobante != nil || m.comprobante != nil }

    private var botonComprobante: some View {
        Button {
            if m.comprobante == nil { mostrarImportador = true } else { verComprobante() }
        } label: {
            etiquetaAccion(m.comprobante == nil ? L.t("Adjuntar comprobante", "Attach receipt")
                                                : L.t("Ver comprobante", "View receipt"),
                           icono: m.comprobante == nil ? "paperclip" : "eye")
                .apagadoLegible(abriendoComprobante)
        }
        // Sin `.buttonStyle(.glass)` aquí: este botón va en la BARRA, donde la
        // cápsula la pone el sistema. El cristal se lo pone desde fuera quien
        // lo usa en el cuerpo de una pantalla, que es el único sitio donde
        // hace falta. Ver la nota larga en `botonNuevo`.
        .tint(Color.secondary)
        .disabled(abriendoComprobante)
    }

    private func subirComprobante(_ url: URL) async {
        if SoloLectura.activo { SoloLectura.avisar(); return }
        abriendoComprobante = true
        errorComprobante = nil
        do {
            onComprobante?(try await almacenComprobantes().subir(url))
        } catch {
            errorComprobante = L.t("No se pudo subir el comprobante: \(error.localizedDescription)",
                                   "Couldn't upload the receipt: \(error.localizedDescription)")
        }
        abriendoComprobante = false
    }

    /// En un gasto, compartir abre un menú: el resumen de siempre o el
    /// comprobante de donativo entregado, para cuando la iglesia dio una ayuda
    /// y quien la recibe tiene que firmar que la recibió.
    @ViewBuilder
    private var botonCompartir: some View {
        if m.tipo == .gasto {
            Menu {
                ShareLink(item: textoCompartir) {
                    Label(L.t("Compartir resumen", "Share summary"), systemImage: "text.alignleft")
                }
                Button { viendoDonativo = true } label: {
                    Label(L.t("Comprobante de donativo entregado…", "Receipt for a donation given…"),
                          systemImage: "doc.text")
                }
            } label: {
                etiquetaAccion(L.t("Compartir", "Share"), icono: "square.and.arrow.up")
            }
            .tint(Color.secondary)
        } else {
            ShareLink(item: textoCompartir) {
                etiquetaAccion(L.t("Compartir", "Share"), icono: "square.and.arrow.up")
            }
            .tint(Color.secondary)
        }
    }

    /// Editar va en `.glass` con el verde de marca, no en `.borderedProminent`:
    /// el relleno verde con el texto en blanco da ~2.4:1 en oscuro, que es por
    /// lo que se quitó de toda la app.
    private var botonEditar: some View {
        Button { onEditar?() } label: {
            Label(L.t("Editar", "Edit"), systemImage: "pencil").fontWeight(.semibold)
        }
        // **Con la palabra, y hay que pedírselo.** En la barra el sistema
        // colapsa un `Label` a su icono, y entonces los tres botones pesan
        // igual: un lápiz verde del tamaño del clip. La jerarquía de una acción
        // la lleva el texto.
        .labelStyle(.titleAndIcon)
        .tint(Paleta.brand)
        .disabled(cerrado)
    }

    /// La etiqueta de una acción secundaria: solo el icono en la barra del
    /// teléfono, icono y palabra en la columna del iPad. Se escribe así y no
    /// con `.labelStyle` condicional porque los dos estilos son tipos
    /// distintos y no se pueden elegir con un ternario.
    @ViewBuilder
    private func etiquetaAccion(_ texto: String, icono: String) -> some View {
        if compacto {
            Image(systemName: icono).accessibilityLabel(texto)
        } else {
            Label(texto, systemImage: icono)
        }
    }

    private var campos: some View {
        Tarjeta {
            VStack(spacing: 0) {
                FieldRow(label: L.t("Fecha y hora", "Date & time"), value: fechaLarga)
                // El "Ver ficha" que llevaba esta fila era texto verde sin
                // acción. La ficha del padrón es de Secretaría y su acceso
                // depende de un permiso que la app todavía no mira, así que
                // aquí se enseña el nombre y nada más, hasta que Ajustes lo
                // resuelva.
                if let miembro = m.miembro {
                    Divider()
                    FieldRow(label: L.t("Miembro", "Member"), value: miembro)
                }
                // Un gasto se justifica por su beneficiario. Se capturaba
                // —"Pagado a" es obligatorio para guardar— y se guardaba, pero
                // la ficha no lo mostraba: solo aparecía colado en el titular,
                // y el RFC no aparecía en ninguna parte de la app.
                if let pagadoA = m.pagadoA, !pagadoA.isEmpty {
                    Divider()
                    FieldRow(label: L.t("Pagado a", "Paid to"), value: pagadoA)
                }
                if let rfc = m.rfc, !rfc.isEmpty {
                    Divider()
                    FieldRow(label: L.t("ID fiscal", "Tax ID"), value: rfc)
                }
                Divider()
                FieldRow(label: L.t("Método", "Method"), value: Catalogos.etiquetaDeMetodo(m.metodo))
                Divider()
                // La primera parte es la categoría tal como se guardó («donativo»
                // si vino del banco): se traduce; la subcategoría la escribió
                // la iglesia y se deja como está.
                FieldRow(label: L.t("Categoría", "Category"),
                         value: m.categoriaCompleta.components(separatedBy: " · ").enumerated()
                            .map { $0.offset == 0 ? Catalogos.etiquetaDeCategoria($0.element) : $0.element }
                            .joined(separator: " · "))
                if let nombreFondo {
                    Divider()
                    FieldRow(label: L.t("Fondo", "Fund"), value: nombreFondo)
                }
                if m.repiteMensual {
                    Divider()
                    FieldRow(label: L.t("Periodicidad", "Recurrence"),
                             value: L.t("Se repite cada mes", "Repeats monthly"))
                }
                if let nota = m.nota {
                    Divider()
                    bloqueTexto(L.t("Nota", "Note"), nota)
                }
                // Las notas internas iban al mismo sitio que la nota del
                // movimiento en la hoja de captura y luego no se veían nunca.
                if let notas = m.notasAuditoria, !notas.isEmpty {
                    Divider()
                    bloqueTexto(L.t("Notas internas", "Internal notes"), notas)
                }
            }
        }
    }

    private func bloqueTexto(_ titulo: String, _ cuerpo: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(titulo).font(.subheadline).foregroundStyle(.secondary)
            Text(cuerpo).font(.subheadline)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 10)
    }

    private var auditYComprobante: some View {
        // Tarjetas del MISMO tamaño, de forma SEGURA (sin el Grid +
        // containerRelativeFrame + maxHeight:.infinity que colgaba la app):
        // ancho igual con maxWidth:.infinity, y alto igual midiendo la más alta
        // con un PreferenceKey y aplicándola como minHeight (converge, no cicla).
        // Con letra de accesibilidad, una debajo de otra: lado a lado salía
        // «AUDITO-RÍA» y «COMPRO-BANTE».
        let disposicion = tamanoLetra.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 16)) : AnyLayout(HStackLayout(alignment: .top, spacing: 16))
        return disposicion {
            tarjetaIgualada { auditoria }
            tarjetaIgualada { comprobante }
        }
        .onPreferenceChange(AlturaTarjetaKey.self) { nueva in
            if nueva > alturaTarjetas { alturaTarjetas = nueva }
        }
    }

    /// **El alto se mide y se impone DENTRO de la tarjeta.** Se ponía fuera, y
    /// el fondo blanco lo pinta `Tarjeta` al alto de su contenido: el marco
    /// crecía pero la tarjeta no, y con el historial en dos líneas la del
    /// comprobante se quedaba corta al lado. Se mide el contenido antes del
    /// `minHeight`, así que lo medido es su alto natural y no cicla.
    private func tarjetaIgualada<V: View>(@ViewBuilder _ contenido: () -> V) -> some View {
        Tarjeta {
            contenido()
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .background(GeometryReader { g in
                    Color.clear.preference(key: AlturaTarjetaKey.self, value: g.size.height)
                })
                .frame(minHeight: alturaTarjetas, alignment: .topLeading)
        }
    }

    /// **El historial del iPad, en la tarjeta del teléfono.** Esta tarjeta
    /// leía `m.auditoria`, que no se guarda en ningún sitio, así que salía
    /// «El rastro de este movimiento todavía no se guarda.» en TODOS los
    /// movimientos (foto de Iván, 26-oct). Ahora enseña lo que sí se guarda,
    /// lo mismo que el iPad: quién lo registró y cuándo, el corte, el depósito
    /// y el banco. Siempre trae al menos la primera línea.
    private var auditoria: some View {
        VStack(alignment: .leading, spacing: 14) {
            TituloSeccion(texto: L.t("HISTORIAL", "HISTORY"))
            ForEach(Array(eventosHistorial.enumerated()), id: \.offset) { _, e in
                HStack(alignment: .top, spacing: 10) {
                    Circle().fill(Paleta.brand).frame(width: 7, height: 7).padding(.top, 5)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(e.texto).font(.subheadline.weight(.medium))
                        if let detalle = e.detalle {
                            Text(detalle).font(.caption).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if !e.cuando.isEmpty {
                            Text(e.cuando).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    private var comprobante: some View {
        VStack(alignment: .leading, spacing: 12) {
            TituloSeccion(texto: L.t("COMPROBANTE", "RECEIPT"))
            if let archivo = m.comprobante {
                HStack(spacing: 12) {
                    Image(systemName: "doc.richtext")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                        .frame(width: 44, height: 44)
                        .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 8))
                    VStack(alignment: .leading, spacing: 2) {
                        // La ruta guardada es "<church_id>/<uuid>.pdf": el
                        // primer segmento no le dice nada a nadie.
                        Text((archivo as NSString).lastPathComponent)
                            .font(.subheadline).lineLimit(1).truncationMode(.middle)
                        // Solo "Reemplazar": ver el comprobante es el
                        // botón de arriba, y tenerlo también aquí era la
                        // misma duplicación por el otro lado.
                        Button(L.t("Reemplazar", "Replace")) { mostrarImportador = true }
                            .buttonStyle(.plain).foregroundStyle(Paleta.enlace)
                            .font(.caption)
                    }
                    Spacer()
                }
            } else {
                // Aquí NO va otro "Adjuntar comprobante": esa acción es la
                // del botón de arriba. Convivían las dos, una gris y otra
                // verde, para lo mismo. Esta tarjeta enseña el estado.
                Text(cerrado ? L.t("Falta. Se puede añadir aunque el mes esté cerrado.",
                                   "Missing. You can add it even though the month is closed.")
                             : L.t("Sin comprobante.", "No receipt."))
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            if abriendoComprobante {
                Text(L.t("Abriendo…", "Opening…"))
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let errorComprobante {
                Text(errorComprobante)
                    .font(.caption).foregroundStyle(Paleta.negativo)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// Pide la URL firmada al almacén y la abre. La ruta guardada es interna
    /// del bucket: no se puede abrir directamente.
    private func verComprobante() {
        guard let ruta = m.comprobante else { return }
        abriendoComprobante = true
        errorComprobante = nil
        Task {
            do {
                openURL(try await almacenComprobantes().urlFirmada(ruta))
            } catch {
                errorComprobante = L.t("No se pudo abrir el comprobante: \(error.localizedDescription)",
                                       "Couldn't open the receipt: \(error.localizedDescription)")
            }
            abriendoComprobante = false
        }
    }

    /// Mismo formato que las filas de campo del detalle de aprobación. Antes
    /// esta decía "September 3, 2026, 12:05" y aquella "Aug 30, 2026".
    private var fechaLarga: String {
        Fechas.cortaConHora(m.fecha, hora: m.hora)
    }
}

// MARK: - iPad · handoff 7 (4i y 4j)

/// Un paso del camino al banco. «Actual» es donde está parado el dinero (o lo
/// que falta para seguir): va con el anillo naranja.
private struct PasoRecorrido: Identifiable {
    enum Estado { case hecho, actual, pendiente }
    let id: Int
    let titulo: String
    let detalle: String
    let estado: Estado
}

extension MovimientoDetalle {

    var contenidoAncho: some View {
        VStack(alignment: .leading, spacing: 16) {
            accionesAncha
            tarjetaCabeceraAncha
            if cerrado { FranjaMesCerrado(periodo: CandadoDeMeses.periodo(m.fecha)) }
            tarjetaRecorrido
            filaComprobanteYNota
            tarjetaHistorial
        }
        .padding(Esp.panel)
    }

    private var linea: BancoLineaFila? { lineaBanco }
    private var tono: Color { m.esIngreso ? Paleta.brand : Paleta.negativo }
    /// Desde el Banco la ficha se abre solo para mirar: sin Editar, sin
    /// adjuntar y sin «Buscar en Banco», que es justo de donde se viene.
    private var soloMirar: Bool { onEditar == nil }

    // MARK: Acciones

    private var accionesAncha: some View {
        HStack(spacing: 8) {
            Spacer(minLength: 0)
            ShareLink(item: textoCompartir) {
                Image(systemName: "square.and.arrow.up").font(.body.weight(.medium))
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.glass).buttonBorderShape(.circle).tint(Color.primary)
            .accessibilityLabel(L.t("Compartir", "Share"))
            if onEditar != nil {
                Button { onEditar?() } label: {
                    Label(L.t("Editar", "Edit"), systemImage: "pencil").fontWeight(.semibold)
                        .padding(.horizontal, 4)
                }
                .buttonStyle(.glass).tint(Paleta.brand).disabled(cerrado)
            }
        }
    }

    // MARK: Cabecera

    private var tarjetaCabeceraAncha: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center, spacing: 12) {
                    Text(fechaCabecera).font(.body).foregroundStyle(.secondary).lineLimit(1)
                    Spacer(minLength: 8)
                    HStack(spacing: 8) {
                        Pill(texto: "Folio \(m.folio)", color: .secondary)
                        if m.repiteMensual { Pill(texto: L.t("Cada mes", "Monthly"), color: .secondary) }
                        if m.marcadoPendiente {
                            Pill(texto: L.t("Pendiente de revisar", "Flagged for review"), color: Paleta.aviso)
                        }
                        if let e = estadoCabecera { Pill(texto: e.texto, color: e.color) }
                    }
                }
                RenglonCabecera {
                    HStack(alignment: .center, spacing: 14) {
                        IconoMovimiento(linea: porDeposito ? nil : linea,
                                        simbolo: Paleta.iconoCategoria(m.claveCategoria, nombre: m.categoria),
                                        color: color)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(nombreCabecera).font(.title.weight(.heavy))
                                .lineLimit(2).minimumScaleFactor(0.8)
                            if !subtituloCabecera.isEmpty {
                                Text(subtituloCabecera).font(.body).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                    }
                    AmountText(cents: m.monto, size: 40, ingreso: m.esIngreso)
                }
            }
            .padding(.horizontal, 22).padding(.top, 20).padding(.bottom, 18)
            franjaAncha
        }
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    /// «Mar 13 oct 2026 · 11:20».
    private var fechaCabecera: String {
        let f = L.formateador(L.t("EEE d MMM yyyy", "EEE, MMM d, yyyy")).string(from: m.fecha)
            .replacingOccurrences(of: ".", with: "")
        let dia = f.prefix(1).uppercased() + f.dropFirst()
        return m.hora.isEmpty ? dia : "\(dia) · \(m.hora)"
    }

    /// Quién: el miembro del ingreso o a quién se le pagó el gasto. Sin
    /// persona, la categoría.
    private var nombreCabecera: String {
        let persona = m.esIngreso ? (m.miembro ?? m.persona) : (m.pagadoA ?? m.persona)
        if let persona, !persona.trimmingCharacters(in: .whitespaces).isEmpty { return persona }
        return Catalogos.etiquetaDeCategoria(m.categoria)
    }

    /// «Diezmo · fondo general»: la categoría y la subcategoría.
    private var subtituloCabecera: String {
        let cat = Catalogos.etiquetaDeCategoria(m.categoria)
        let sub = m.subcategoria.flatMap { $0.isEmpty ? nil : $0 }
        if nombreCabecera == cat { return sub ?? "" }
        return [cat, sub].compactMap { $0 }.joined(separator: " · ")
    }

    /// La cápsula de estado: lo que falta o lo que ya cuadró. Un gasto sin
    /// banco conectado no dice «Sin banco»: no hay nada que hacer.
    private var estadoCabecera: (texto: String, color: Color)? {
        if m.esIngreso {
            if linea != nil { return (L.t("En el banco", "In the bank"), Paleta.brand) }
            if corteInfo?.depositado == true { return (L.t("Depositado", "Deposited"), .secondary) }
            return (L.t("Sin depositar", "Not deposited"), Paleta.aviso)
        }
        if linea != nil { return (L.t("Conciliado", "Reconciled"), Paleta.brand) }
        return hayBanco ? (L.t("Sin banco", "Not in bank"), Paleta.aviso) : nil
    }

    private var franjaAncha: some View {
        HStack(alignment: .top, spacing: 16) {
            ForEach(Array(datosFranjaAncha.enumerated()), id: \.offset) { _, d in
                VStack(alignment: .leading, spacing: 2) {
                    Text(d.clave).font(.footnote.weight(.semibold)).foregroundStyle(tono).lineLimit(1)
                    Text(d.valor).font(.body.weight(.semibold))
                        .foregroundStyle(d.aviso ? Paleta.aviso : .primary)
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, 22).padding(.vertical, 12)
        .background(tono.opacity(m.esIngreso ? 0.10 : 0.08))
    }

    private var datosFranjaAncha: [(clave: String, valor: String, aviso: Bool)] {
        let banco: (String, Bool) = {
            if let linea { return (Fechas.diaLegibleCorto(linea.fecha), false) }
            if !hayBanco { return (L.t("Sin conectar", "Not connected"), false) }
            if sinLlegar { return (L.t("Sin llegar", "Not there yet"), true) }
            return (L.t("Aún no", "Not yet"), false)
        }()
        var datos: [(clave: String, valor: String, aviso: Bool)] = [
            (L.t("Método", "Method"), Catalogos.etiquetaDeMetodo(m.metodo), false),
            (L.t("Registró", "Recorded by"), m.registradoPor.isEmpty ? "—" : m.registradoPor, false),
            (L.t("Banco", "Bank"), banco.0, banco.1),
        ]
        // Lo que el diseño no pinta y la columna guarda, entra igual.
        if let rfc = m.rfc, !rfc.isEmpty { datos.append((L.t("ID fiscal", "Tax ID"), rfc, false)) }
        if let nombreFondo { datos.append((L.t("Fondo", "Fund"), nombreFondo, false)) }
        return datos
    }

    // MARK: Recorrido

    private var pasos: [PasoRecorrido] {
        let dia = L.formateador(L.t("d MMM", "MMM d"))
        let registrado = dia.string(from: m.fecha).replacingOccurrences(of: ".", with: "")
        let sinBanco = L.t("Sin banco conectado", "No bank connected")
        if m.esIngreso {
            let c = corteInfo
            let enBanco = linea != nil
            let corteDia: String = {
                guard let c, let d = Fechas.diaDeCalendario(c.fecha) else { return c.map { Fechas.diaLegibleCorto($0.fecha) } ?? "" }
                let s = L.formateador(L.t("EEE d MMM", "EEE, MMM d")).string(from: d).replacingOccurrences(of: ".", with: "")
                return s.prefix(1).uppercased() + s.dropFirst()
            }()
            return [
                PasoRecorrido(id: 1, titulo: L.t("Registrado", "Recorded"), detalle: registrado, estado: .hecho),
                PasoRecorrido(id: 2, titulo: L.t("En un corte", "In a batch"),
                              // Llegó al banco sin pasar por un corte (una
                              // transferencia): el paso se da por hecho.
                              detalle: c == nil ? (enBanco ? L.t("No hizo falta", "Not needed") : L.t("Falta meterlo", "Not in one yet"))
                                                : corteDia,
                              estado: (c?.depositado == true || enBanco) ? .hecho : .actual),
                PasoRecorrido(id: 3, titulo: L.t("Depositado", "Deposited"),
                              detalle: c?.depositado == true
                                ? (c?.fechaDeposito.map(Fechas.diaLegibleCorto) ?? L.t("Hecho", "Done"))
                                : enBanco ? L.t("No hizo falta", "Not needed") : L.t("Falta la ficha", "Slip missing"),
                              estado: (c?.depositado == true || enBanco) ? .hecho : .pendiente),
                PasoRecorrido(id: 4, titulo: L.t("En el banco", "In the bank"),
                              detalle: linea.map { Fechas.diaLegibleCorto($0.fecha) }
                                ?? (!hayBanco ? sinBanco : c?.depositado == true
                                    ? (sinLlegar ? L.t("Sin llegar", "Not there yet") : L.t("Aún no aparece", "Not showing yet"))
                                    : L.t("Pendiente", "Pending")),
                              estado: enBanco ? .hecho : (c?.depositado == true && hayBanco ? .actual : .pendiente)),
            ]
        }
        let tieneComprobante = m.comprobante != nil
        let cuadra = linea.map { l in abs(l.monto) == abs(m.monto) || l.comisionId != nil } ?? false
        let tituloBanco: String = {
            switch m.claveMetodo {
            case .efectivo: return L.t("Retiro en banco", "Bank withdrawal")
            case .tarjeta:  return L.t("Cargo en banco", "Card charge")
            default:        return L.t("Salida en banco", "Bank debit")
            }
        }()
        return [
            PasoRecorrido(id: 1, titulo: L.t("Registrado", "Recorded"), detalle: registrado, estado: .hecho),
            PasoRecorrido(id: 2, titulo: L.t("Comprobante", "Receipt"),
                          detalle: tieneComprobante ? tipoComprobante + L.t(" adjunto", " attached") : L.t("Falta", "Missing"),
                          estado: tieneComprobante ? .hecho : .actual),
            PasoRecorrido(id: 3, titulo: tituloBanco,
                          detalle: linea.map { Fechas.diaLegibleCorto($0.fecha) }
                            ?? (!hayBanco ? sinBanco : sinLlegar ? L.t("Sin llegar", "Not there yet") : L.t("Aún no aparece", "Not showing yet")),
                          estado: linea != nil ? .hecho : (tieneComprobante && hayBanco ? .actual : .pendiente)),
            PasoRecorrido(id: 4, titulo: L.t("Conciliado", "Reconciled"),
                          detalle: linea == nil ? L.t("Pendiente", "Pending")
                            : cuadra ? L.t("Cuadra con el banco", "Matches the bank") : L.t("Hay diferencia", "Amounts differ"),
                          estado: linea == nil ? .pendiente : (cuadra ? .hecho : .actual)),
        ]
    }

    private var tipoComprobante: String {
        guard let archivo = m.comprobante else { return "" }
        let ext = (archivo as NSString).pathExtension.lowercased()
        if ext == "pdf" { return "PDF" }
        if ["jpg", "jpeg", "png", "heic", "heif", "gif", "webp"].contains(ext) { return L.t("Foto", "Photo") }
        return L.t("Archivo", "File")
    }

    private var tarjetaRecorrido: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(m.esIngreso ? L.t("DE LA OFRENDA AL BANCO", "FROM THE OFFERING TO THE BANK")
                             : L.t("DEL PAGO AL BANCO", "FROM THE PAYMENT TO THE BANK"))
                .font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
            lineaDePasos
            pista
        }
        .padding(.horizontal, 22).padding(.vertical, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    /// Los cuatro círculos unidos por una línea: verde hasta donde llegó el
    /// dinero, gris después.
    private var lineaDePasos: some View {
        let lista = pasos
        return HStack(alignment: .top, spacing: 0) {
            ForEach(Array(lista.enumerated()), id: \.element.id) { i, p in
                VStack(spacing: 6) {
                    ZStack {
                        HStack(spacing: 0) {
                            Rectangle().fill(i == 0 ? .clear : colorTramo(lista[i - 1], p)).frame(height: 2)
                            Rectangle().fill(i == lista.count - 1 ? .clear : colorTramo(p, lista[i + 1])).frame(height: 2)
                        }
                        circulo(p.estado)
                    }
                    .frame(height: 28)
                    Text(p.titulo).font(.subheadline.weight(.semibold))
                        .foregroundStyle(p.estado == .pendiente ? .secondary : .primary)
                        .lineLimit(1).minimumScaleFactor(0.8)
                    Text(p.detalle).font(.caption)
                        .foregroundStyle(p.estado == .actual ? Paleta.aviso : .secondary)
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func colorTramo(_ a: PasoRecorrido, _ b: PasoRecorrido) -> Color {
        a.estado == .hecho && b.estado != .pendiente ? Paleta.brand : Color(.systemFill)
    }

    @ViewBuilder
    private func circulo(_ e: PasoRecorrido.Estado) -> some View {
        switch e {
        case .hecho:
            Image(systemName: "checkmark").font(.system(size: 12, weight: .heavy))
                .foregroundStyle(Paleta.sobreRelleno)
                .frame(width: 26, height: 26).background(Paleta.brand, in: Circle())
        case .actual:
            Circle().fill(Paleta.aviso).frame(width: 10, height: 10)
                .frame(width: 26, height: 26)
                .background(Color(.secondarySystemGroupedBackground), in: Circle())
                .overlay(Circle().strokeBorder(Paleta.aviso, lineWidth: 2.5))
        case .pendiente:
            Circle().fill(Color(.secondarySystemGroupedBackground)).frame(width: 26, height: 26)
                .overlay(Circle().strokeBorder(Color(.separator), lineWidth: 2))
        }
    }

    /// La frase de abajo: qué falta y el botón que lleva a hacerlo. Si el
    /// banco ya lo vio, en su lugar va la marca verde de siempre.
    @ViewBuilder
    private var pista: some View {
        if let linea, porDeposito {
            // Vio el DEPÓSITO, no este ingreso: la diferencia de montos no
            // significa nada (el depósito lleva todo el corte).
            Label {
                Text(L.t("Llegó al banco con el depósito del corte · \(Fechas.diaLegibleCorto(linea.fecha))",
                         "Reached the bank with the batch deposit · \(Fechas.diaLegibleCorto(linea.fecha))"))
            } icon: { Image(systemName: "building.columns") }
                .font(.subheadline.weight(.semibold)).foregroundStyle(Paleta.brand)
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Paleta.brand.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        } else if let linea {
            VistoEnBanco(linea: linea, monto: m.monto)
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Paleta.brand.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        } else if let p = textoPista {
            HStack(alignment: .center, spacing: 12) {
                Text(p.texto).font(.body).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let boton = p.boton {
                    Button(boton.titulo, action: boton.accion)
                        .fontWeight(.semibold)
                        .buttonStyle(.glass).tint(Paleta.aviso)
                }
            }
            .padding(14)
            .background(Paleta.aviso.opacity(0.10), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    private var textoPista: (texto: String, boton: (titulo: String, accion: () -> Void)?)? {
        let veBanco = hayBanco && !soloMirar && Permisos.vigentes(sesion).veBanco
        let buscar: (titulo: String, accion: () -> Void)? = veBanco ? (L.t("Buscar en Banco", "Find in Bank"), irAlBanco) : nil
        if m.esIngreso {
            guard let c = corteInfo else {
                return (L.t("Todavía no va en ningún corte. Mételo en uno para llevarlo al banco.",
                            "It isn't in any batch yet. Add it to one to take it to the bank."),
                        soloMirar ? nil : (L.t("Ir a Depósitos", "Go to Deposits"), { irADepositos(nil) }))
            }
            if !c.depositado {
                let otras = max(0, c.entradas - 1)
                let dia: String = Fechas.diaDeCalendario(c.fecha)
                    .map { L.formateador(L.t("EEEE d", "EEEE d")).string(from: $0) } ?? Fechas.diaLegibleCorto(c.fecha)
                let donde = otras == 0
                    ? L.t("Va solo en el corte del \(dia).", "It's alone in the \(dia) batch.")
                    : L.t("Va en el corte del \(dia) con \(otras) entrada\(otras == 1 ? "" : "s") más.",
                          "It's in the \(dia) batch with \(otras) more entr\(otras == 1 ? "y" : "ies").")
                return (donde + L.t(" Se marca depositado cuando registres la ficha.",
                                    " It's marked deposited when you record the slip."),
                        soloMirar ? nil : (L.t("Ver corte", "View batch"), { irADepositos(c.id) }))
            }
            guard hayBanco else { return nil }
            let cuando = c.fechaDeposito.map(Fechas.diaLegibleCorto) ?? Fechas.diaLegibleCorto(c.fecha)
            return (L.t("Se depositó el \(cuando). Se concilia cuando el depósito aparezca en el banco.",
                        "Deposited on \(cuando). It reconciles when the deposit shows up at the bank."), buscar)
        }
        if m.comprobante == nil {
            return (L.t("Falta el comprobante. Adjúntalo para que el gasto quede justificado.",
                        "The receipt is missing. Attach it so the expense is backed up."),
                    onComprobante == nil ? nil : (L.t("Adjuntar", "Attach"), { mostrarImportador = true }))
        }
        guard hayBanco else { return nil }
        let monto = Money.fmt(m.monto)
        let texto: String
        switch m.claveMetodo {
        case .efectivo:
            texto = L.t("Se pagó en efectivo. Se concilia cuando aparezca en el banco el retiro de caja de \(monto).",
                        "Paid in cash. It reconciles when the \(monto) cash withdrawal shows up at the bank.")
        case .tarjeta:
            texto = L.t("Se pagó con tarjeta. Se concilia cuando aparezca en el banco el cargo de \(monto).",
                        "Paid by card. It reconciles when the \(monto) charge shows up at the bank.")
        default:
            texto = L.t("Se concilia cuando aparezca en el banco la salida de \(monto).",
                        "It reconciles when the \(monto) debit shows up at the bank.")
        }
        return (texto, buscar)
    }

    private func irADepositos(_ corteId: String?) {
        nav?.corteDestacado = corteId
        nav?.seccion = "depositos"
        nav?.pestana = .tesoreria
    }

    private func irAlBanco() {
        nav?.seccion = "banco"
        nav?.pestana = .tesoreria
    }

    // MARK: Comprobante y nota

    private var notaCompleta: (nota: String?, internas: String?) {
        let nota = m.nota.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
        let internas = m.notasAuditoria.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
        return (nota, internas)
    }

    @ViewBuilder
    private var filaComprobanteYNota: some View {
        let n = notaCompleta
        if n.nota == nil && n.internas == nil {
            tarjetaComprobanteAncha
        } else {
            // **Lado a lado solo si cada tarjeta tiene ~270 pt.** Más estrecha,
            // el comprobante dejaba el punto de «Sin comprobante.» solo en un
            // renglón. El `idealWidth` es lo que mide `ViewThatFits`: sin él
            // compararía el texto de la nota en un solo renglón.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 14) {
                    tarjetaComprobanteAncha.frame(minWidth: 0, idealWidth: 270, maxWidth: .infinity,
                                                  maxHeight: .infinity, alignment: .top)
                    tarjetaNota(n.nota, n.internas).frame(minWidth: 0, idealWidth: 270, maxWidth: .infinity,
                                                          maxHeight: .infinity, alignment: .top)
                }
                .fixedSize(horizontal: false, vertical: true)
                VStack(spacing: 14) {
                    tarjetaComprobanteAncha
                    tarjetaNota(n.nota, n.internas)
                }
            }
        }
    }

    private var tarjetaComprobanteAncha: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L.t("COMPROBANTE", "RECEIPT")).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
            HStack(alignment: .center, spacing: 14) {
                Image(systemName: m.comprobante == nil ? "doc.badge.plus"
                                  : tipoComprobante == "PDF" ? "doc.text" : "photo")
                    .font(.title3).foregroundStyle(.secondary)
                    .frame(width: 56, height: 62)
                    .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    if let archivo = m.comprobante {
                        // La ruta guardada es "<church_id>/<uuid>.pdf": el
                        // primer segmento no le dice nada a nadie.
                        Text((archivo as NSString).lastPathComponent)
                            .font(.body).lineLimit(1).truncationMode(.middle)
                        Text(tipoComprobante).font(.footnote).foregroundStyle(.secondary)
                        HStack(spacing: 16) {
                            Button(L.t("Ver", "View")) { verComprobante() }
                            if onComprobante != nil {
                                Button(L.t("Reemplazar", "Replace")) { mostrarImportador = true }
                            }
                        }
                        .buttonStyle(.plain).foregroundStyle(Paleta.enlace).font(.subheadline)
                        .disabled(abriendoComprobante)
                    } else {
                        Text(L.t("Sin comprobante.", "No receipt.")).font(.body).foregroundStyle(.secondary)
                        if onComprobante != nil {
                            Button(L.t("Adjuntar", "Attach")) { mostrarImportador = true }
                                .buttonStyle(.plain).foregroundStyle(Paleta.enlace).font(.subheadline)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            if abriendoComprobante {
                Text(L.t("Abriendo…", "Opening…")).font(.caption).foregroundStyle(.secondary)
            }
            if let errorComprobante {
                Text(errorComprobante).font(.caption).foregroundStyle(Paleta.negativo)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private func tarjetaNota(_ nota: String?, _ internas: String?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let nota {
                Text(L.t("NOTA", "NOTE")).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                Text(nota).font(.body).fixedSize(horizontal: false, vertical: true)
            }
            // Las notas internas también son de la columna: el diseño no las
            // pinta, pero se guardan y aquí se ven.
            if let internas {
                Text(L.t("NOTAS INTERNAS", "INTERNAL NOTES")).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                    .padding(.top, nota == nil ? 0 : 4)
                Text(internas).font(.body).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    // MARK: Historial

    /// Lo arma `Movimiento.historial`, el mismo para el teléfono y el Mac.
    private var eventosHistorial: [LineaHistorial] {
        m.historial(corte: corteInfo, linea: linea, eventos: eventos)
    }

    private var tarjetaHistorial: some View {
        let eventos = eventosHistorial
        return VStack(alignment: .leading, spacing: 0) {
            Text(L.t("HISTORIAL", "HISTORY")).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                .padding(.bottom, 6)
            ForEach(Array(eventos.enumerated()), id: \.offset) { i, ev in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ev.texto).font(.body).lineLimit(2)
                        // Lo que cambió en una edición, un campo por renglón.
                        if let detalle = ev.detalle {
                            Text(detalle).font(.subheadline).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: 8)
                    Text(ev.cuando).font(.subheadline).foregroundStyle(.secondary).lineLimit(1).fixedSize()
                }
                .padding(.vertical, 10)
                .overlay(alignment: .top) { if i > 0 { Divider() } }
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

/// **El icono de un movimiento en las fichas del iPad, con el logo de Plaid**
/// cuando lo hay: si una línea del banco con logo ya está emparejada con el
/// movimiento, sale el logo del comercio (Walmart, E-ZPass), entero y con
/// esquinas redondeadas como en el Banco. Si no —sin banco, sin pareja, sin
/// logo o sin red—, el símbolo de su categoría en un círculo de su color.
struct IconoMovimiento: View {
    /// La línea emparejada, ya leída por quien llama: buscarla aquí era una
    /// consulta a la base en cada pintada de cada fila.
    let linea: BancoLineaFila?
    let simbolo: String
    let color: Color
    var lado: CGFloat = 56

    var body: some View {
        if let linea, !linea.pendiente,
           let texto = linea.logoUrl, let url = URL(string: texto) {
            AsyncImage(url: url) { fase in
                if let imagen = fase.image {
                    imagen.resizable().scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: lado * 0.24, style: .continuous))
                } else {
                    circulo
                }
            }
            .frame(width: lado, height: lado)
            .accessibilityHidden(true)
        } else {
            circulo
        }
    }

    private var circulo: some View {
        Image(systemName: simbolo)
            .font(.system(size: lado * 0.42, weight: .medium))
            .foregroundStyle(color)
            .frame(width: lado, height: lado)
            .background(color.opacity(0.15), in: Circle())
            .accessibilityHidden(true)
    }
}
