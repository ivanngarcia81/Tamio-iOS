import SwiftUI

struct ActasView: View {
    @State private var vm = ActasViewModel()
    @State private var abierto: Acta?
    @State private var mostrarNueva = false
    @State private var actaFirmando: Acta?
    @State private var mostrarCerrarAlert = false
    /// El acta que se está viendo como documento. Se guarda el acta y no un
    /// `Bool` porque en iPad la hoja se abre sobre la seleccionada y en el
    /// teléfono sobre la que está en pantalla.
    @State private var actaEnPDF: Acta?
    /// El filtro de las cápsulas del iPad (handoff 9, 4o). El del año se queda
    /// para el teléfono.
    @State private var filtroIPad: FiltroActa = .todas
    /// Lo que se está completando del borrador desde la ficha del iPad.
    @State private var edicion: EdicionActa?
    @Environment(\.horizontalSizeClass) private var sizeClass

    /// Mismo criterio que Membresía, Ingresos, Aportantes y Depósitos: en el
    /// teléfono el título va en la barra —si no, queda detrás del cristal— y
    /// en iPad se queda grande.
    private var compacto: Bool { sizeClass == .compact }
    /// El membrete sale de Ajustes, no de esta vista. El nombre iba escrito a
    /// mano aquí y en otros nueve sitios, con DOS valores distintos —"Iglesia
    /// Getsemaní" y "Iglesia Nueva Vida"—, así que los documentos y la sidebar
    /// nombraban iglesias diferentes.
    /// Año elegido en el chip, o `nil` para «Todos». Es filtro de PANTALLA y
    /// no del repositorio: el libro entero ya está cargado, así que filtrar
    /// aquí evita un viaje y deja que el chip liste los años que de verdad
    /// existen.
    @State private var anioFiltro: String? = nil

    /// Los años que aparecen en el libro, del más nuevo al más viejo.
    /// `Acta.fecha` es `"YYYY-MM-DD"` —ver `Secretaria.swift`, donde se dejó
    /// de guardar "21 de agosto" justo para poder ordenar y filtrar—, así que
    /// el año son sus cuatro primeros caracteres.
    private var aniosDisponibles: [String] {
        Set(vm.lista.map { String($0.fecha.prefix(4)) }).sorted(by: >)
    }

    private var actasFiltradas: [Acta] {
        if !compacto { return vm.lista.filter { filtroIPad.incluye($0.estado) } }
        guard let anioFiltro else { return vm.lista }
        return vm.lista.filter { $0.fecha.hasPrefix(anioFiltro) }
    }

    @State private var cfg = ConfiguracionIglesiaViewModel.compartido
    private var iglesia: ConfiguracionIglesia { cfg.config }

    var body: some View {
        GeometryReader { geo in
            if geo.size.width >= Esp.anchoMaestroDetalle {
                HStack(spacing: 0) {
                    // La columna de las listas con fila de vuelo (4a–4n).
                    listaColumna
                        .frame(width: Esp.columnaLista(geo.size.width))
                    Divider()
                    if let acta = vm.seleccion {
                        fichaIPad(acta)
                    } else {
                        ContentUnavailableView(L.t("Selecciona un acta", "Select minutes"),
                                               systemImage: "doc.text")
                    }
                }
            } else {
                listaColumna
                    .navigationDestination(item: $abierto) { acta in
                        // **La ficha se busca por id, no se usa la copia que la abrió.**
                        // `abierto` guarda un VALOR, y un valor no cambia: lo
                        // que se edite o lo que llegue al sincronizar se veía
                        // en la lista y no en la ficha abierta encima. Lo vio
                        // Iván en su iPhone el 10-sep con un donativo cuya
                        // ficha decía "Folio P-9" —sin subir— mientras la lista
                        // y el servidor ya decían "Folio 9". Es el mismo
                        // remedio que ya usaban Depósitos y Membresía.
                        let fresca = vm.lista.first { $0.id == acta.id } ?? acta
                        Group {
                            // El iPad estrecho también lleva la ficha del
                            // handoff 9: sigue siendo un iPad, no un teléfono.
                            if compacto { detalle(fresca) } else { fichaIPad(fresca) }
                        }
                        .navigationBarTitleDisplayMode(.inline)
                    }
            }
        }
        .encabezadoNav(L.t("Actas", "Minutes"), vm.subtitulo)
        // **El título grande no cabe con una barra de cristal.** Con
        // `safeAreaBar` el contenido corre por debajo de la barra, y el título
        // grande vive justo en esa franja: quedaba detrás del desvanecido,
        // gris sobre negro y sin poder leerse. Lo vio Iván en una captura,
        // rodeado con el dedo: *"el título se esconde detrás del frosted
        // glass"*.
        //
        // El arreglo NO es acortar el cristal —mide lo que mide su contenido,
        // y encogerlo apretaría los controles—: es subir el título a la barra
        // de navegación, que es lo que ya hacían Membresía, Ingresos,
        // Aportantes y Depósitos en el teléfono, y por eso a ellas no les
        // pasaba. El subtítulo se conserva: `navigationSubtitle` sigue
        // saliendo bajo el título en modo `.inline`.
        //
        // En iPad se queda `.large`: allí la barra es de la pantalla entera y
        // el título no compite con ninguna cápsula.
        // En el iPad, en la barra (`.inlineLarge`) como Depósitos: con `.large`
        // y la barra lateral abierta el título quedaba escondido tras las
        // cápsulas de la lista (visto el 15-oct en horizontal).
        .toolbarTitleDisplayMode(compacto ? .inline : .inlineLarge)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { mostrarNueva = true } label: {
                    Label(L.t("Nuevo", "New"), systemImage: "plus")
                }
                // Sin `.buttonStyle(.glass)`: en una barra la cápsula la pone
                // el sistema, y forzarla pinta un segundo anillo dentro del
                // primero. Ver la nota larga en `MovimientosView.botonNuevo`.
                .tint(Paleta.brand)
            }
        }
        .task { await vm.cargar(); await cfg.cargar() }
        .sincronizable { await vm.cargar() }
        .sheet(isPresented: $mostrarNueva) {
            NuevaActaSheet(proximoId: vm.proximoId,
                           proximoNumeroProvisional: vm.lista.count + 1) { acta in
                Task { await vm.agregarActa(acta) }
            }
        }
        .sheet(item: $actaEnPDF) { acta in
            DocumentoPDFSheet(titulo: L.t("Vista previa PDF", "PDF preview"),
                              // El folio, que es como se cita un acta y como se
                              // ordenan en una carpeta.
                              nombreArchivo: "Acta-\(acta.folio)") {
                ActaHojaPDF(acta: acta, iglesia: iglesia)
            }
        }
        // **`item:` con el acta, no `isPresented:` + `if let`.** Dos motivos,
        // y el primero se midió en Informes de membresía: con `isPresented:` la
        // hoja se puede presentar antes de que el opcional esté puesto, y
        // entonces sale EN BLANCO —así salía el CSV—. El segundo es de aquí: el
        // botón vive dentro de un acta concreta y la hoja leía `vm.seleccion`,
        // que es otra cosa; si alguna vez no coincidieran, se firmaría un acta
        // distinta de la que se está mirando. Ahora se le pasa la que se abrió.
        .sheet(item: $actaFirmando) { acta in
            FirmasSheet(acta: acta) { firmas in
                Task { await vm.firmarActa(id: acta.id, firmas: firmas) }
            }
        }
        .sheet(item: $edicion) { e in
            switch e {
            case .persona(let rol):
                HojaElegirPersona(titulo: e.titulo, actual: vm.seleccion.map { nombre(de: rol, en: $0) } ?? "") {
                    aplicar(e, $0)
                }
            case .acuerdo:
                HojaEscribirTexto(titulo: e.titulo,
                                  marcador: L.t("Se acuerda…", "It is agreed…")) { aplicar(e, $0) }
            }
        }
        // Si el filtro elegido se queda sin actas (se cerró la última en
        // borrador), su cápsula desaparece: se vuelve a «Todas».
        .onChange(of: vm.lista) { _, lista in
            if filtroIPad != .todas && !lista.contains(where: { filtroIPad.incluye($0.estado) }) {
                filtroIPad = .todas
            }
        }
        .alert(L.t("Cerrar acta", "Close minutes"), isPresented: $mostrarCerrarAlert) {
            Button(L.t("Cancelar", "Cancel"), role: .cancel) { }
            Button(L.t("Cerrar", "Close"), role: .destructive) {
                if let id = vm.seleccionId { Task { await vm.cerrarActa(id: id) } }
            }
        } message: {
            Text(L.t("El acta quedará cerrada y no se podrá editar.",
                      "The minutes will be closed and cannot be edited."))
        }
    }

    // MARK: - Lista

    /// **Capas, no hermanos.** El chip del año, un `Divider` y la lista iban
    /// apilados en un `VStack`, así que la lista no corría por debajo de nada:
    /// al hacer scroll el contenido chocaba contra el divisor y se CORTABA a
    /// media fila, con la banda del título vacía encima. Lo dijo Iván mirando
    /// Actas: *"cuando se hace scroll se corta"*.
    ///
    /// Con `safeAreaBar` la lista ocupa todo y pasa por debajo del chip, que es
    /// lo que le da al glass algo que refractar y al desvanecido algo que
    /// borrar. El `Divider` sobra: con el degradado, una línea vuelve a leerse
    /// como pared. Y el título grande ya colapsa como debe, porque ahora la
    /// lista ES el scroll de la pantalla y no un scroll dentro de otra cosa.
    private var listaColumna: some View {
        listaActas
            .scrollEdgeEffectStyle(.soft, for: .all)
            .safeAreaBar(edge: .top, spacing: 0) { cabeceraActas }
            .colchonInferior()
    }

    // **Sin actas no hay filtro.** Un chip de año sobre una lista vacía no
    // filtra nada, y dejaba una cápsula suelta sobre negro por encima del
    // aviso de vacío. Va `@ViewBuilder` y sin nada dentro a propósito: así la
    // `safeAreaBar` se queda en cero en vez de reservar una franja con un
    // hueco. En cuanto haya un acta, la cabecera vuelve sola.
    @ViewBuilder
    private var cabeceraActas: some View {
        if !compacto {
            // **Con su sitio desde el principio**, aunque no haya actas: si la
            // barra nace vacía y crece al cargar, la lista se queda corrida
            // esa altura y el título grande arranca escondido (visto en el
            // iPad el 15-oct: «Actas» salía solo al tirar de la lista).
            chipsIPad
                .opacity(vm.lista.isEmpty ? 0 : 1)
                .allowsHitTesting(!vm.lista.isEmpty)
        } else if !vm.lista.isEmpty {
            HStack(spacing: 8) {
                // **El chip filtra de verdad.** Era `chipFiltro("2026")`: un
                // año escrito a mano, con flecha de desplegable y sin menú
                // detrás —prometía algo que no existía, y en 2027 además
                // habría mentido—. Los años salen del propio libro; «Todos»
                // va primero porque es a donde se vuelve.
                Menu {
                    Picker(L.t("Año", "Year"), selection: $anioFiltro) {
                        Text(L.t("Todos", "All")).tag(String?.none)
                        ForEach(aniosDisponibles, id: \.self) { a in
                            Text(a).tag(String?.some(a))
                        }
                    }
                } label: {
                    chipFiltro(anioFiltro ?? L.t("Todos", "All"), desplegable: true)
                }
                .buttonStyle(.plain)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Esp.pantalla)
            .padding(.vertical, 10)
        }
    }

    @ViewBuilder
    private var listaActas: some View {
        // Las dos ramas en `.plain`: el margen lo pone `filaDeLista`.
        listaActasCuerpo
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Paleta.sueloLista(columna: sizeClass == .regular))
            // **Un libro vacío tiene que DECIR que está vacío.** Los libros de
            // Secretaría nacen sin nada a propósito, y sin este aviso la
            // pantalla quedaba en negro entero: no se distingue "no hay actas"
            // de "no cargó" o "la app se rompió". Mismo idioma que Depósitos,
            // Cartas y Reportes, que ya lo hacían.
            .overlay {
                if actasFiltradas.isEmpty {
                    if let anio = anioFiltro {
                        // El libro tiene actas, las de ESE año no. Se dice cuál
                        // y se ofrece la salida, que es quitar el filtro.
                        ContentUnavailableView(
                            L.t("Sin actas de \(anio)", "No minutes from \(anio)"),
                            systemImage: "doc.text.magnifyingglass",
                            description: Text(L.t("Elige «Todos» en el chip del año para ver el libro entero.",
                                                  "Pick “All” in the year chip to see the whole book."))
                        )
                    } else {
                        ContentUnavailableView(
                            L.t("Todavía no hay actas", "No minutes yet"),
                            systemImage: "doc.text",
                            description: Text(L.t("Toca «Nuevo» para levantar el acta de una reunión.",
                                                  "Tap “New” to start minutes for a meeting."))
                        )
                    }
                }
            }
    }

    @ViewBuilder
    private var listaActasCuerpo: some View {
        if compacto { listaTelefono } else { listaIPad }
    }

    private var listaTelefono: some View {
        List {
            ForEach(actasFiltradas) { acta in
                filaActa(acta)
                    .contentShape(Rectangle())
                    .onTapGesture { abrir(acta) }
            }
        }
    }

    private func filaActa(_ acta: Acta) -> some View {
        let sel = acta.id == vm.seleccionId
        return FilaConCola(minimo: 6) {
            HStack(spacing: 12) {
                Image(systemName: "doc.text")
                    .font(.system(size: 18))
                    .foregroundStyle(sel ? Paleta.brand : Color(.secondaryLabel))
                    .frame(width: 36, height: 36)
                    .background(
                        (sel ? Paleta.brandFill : Color(.tertiarySystemFill)),
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                    )
                VStack(alignment: .leading, spacing: 3) {
                    Text(acta.titulo).font(.subheadline.weight(.medium)).renglones()
                    Text(acta.subtitulo).font(.caption).foregroundStyle(.secondary).renglones()
                }
            }
        } cola: {
            Pill(texto: acta.estado.etiqueta, color: acta.estado.color)
        }
        .padding(.vertical, 11)
        // La selección persistente es idioma de iPad, donde la lista y el
        // detalle conviven. En el teléfono la fila NAVEGA, y al volver se
        // quedaba pintada como si siguiera abierta —y en la bitácora de cultos
        // encima prometía algo que el menú "Acciones" niega a propósito: sus
        // tres acciones se apagan porque no hay culto delante—. Misma línea que
        // ya llevan Ingresos y Aportantes.
        .filaDeLista(seleccionada: sel && !compacto, columna: !compacto)
    }

    // MARK: - Detalle

    @ViewBuilder
    private func estadoActa(_ acta: Acta) -> some View {
        Pill(texto: acta.estado.etiqueta, color: acta.estado.color)
        // La hora a la que se guardó de verdad, no "hace 2 minutos" para
        // todas. Si el acta no se ha guardado nunca no se dice nada: un hueco
        // es más honesto que una hora inventada.
        if acta.estado == .borrador, let guardado = acta.guardadoLegible {
            Text(guardado)
                .font(.caption).foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    @ViewBuilder
    private func accionesActa(_ acta: Acta) -> some View {
        // **Fuera del `if`, a propósito.** El resto de acciones son de un acta
        // que aún se trabaja; el documento es justo al revés — el acta que más
        // falta hace entregar es la aprobada—, y hasta hoy no había forma
        // ninguna de sacar un acta del teléfono.
        Button { actaEnPDF = acta } label: {
            Label(L.t("PDF", "PDF"), systemImage: "doc.text")
                .font(.subheadline.weight(.medium)).lineLimit(1)
        }
        .buttonStyle(.glass).tint(Color.secondary).fixedSize()

        // La misma regla que el iPad (18-oct): sin quién presidió y el
        // secretario no se piden firmas ni se cierra, y firmada sigue
        // pudiéndose cerrar.
        let incompleta = !faltan(acta).isEmpty
        if editable(acta) {
            // Pintados a mano: el primario iba con `Paleta.brand` de fondo y el
            // texto en blanco, los mismos ~2.4:1 en oscuro que se quitaron del
            // resto de la app. Ahora son botones de verdad, con el estilo que
            // ya llevan los demás: glass con el verde de marca el que actúa,
            // glass en gris el otro.
            Button { actaFirmando = acta } label: {
                Text(L.t("Recopilar firmas", "Collect signatures"))
                    .font(.subheadline.weight(.medium)).lineLimit(1)
            }
            .buttonStyle(.glass).tint(Color.secondary).fixedSize()
            .disabled(incompleta)
        }
        if editable(acta) || firmada(acta) {
            Button { mostrarCerrarAlert = true } label: {
                Text(L.t("Cerrar acta", "Close minutes"))
                    .font(.subheadline.weight(.semibold)).lineLimit(1)
            }
            .buttonStyle(.glass).tint(Paleta.brand).fixedSize()
            .disabled(incompleta)
        }
    }

    private func detalle(_ acta: Acta) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // **Barra de estado: una fila si cabe, dos si no.**
                // Era un `HStack` con la etiqueta, el "guardado hace…" y dos
                // botones de ancho fijo. En el teléfono los botones no ceden y
                // el texto se quedaba sin ancho: se dibujaba EN VERTICAL, una
                // letra por línea, ocupando media pantalla. Se veía ya antes,
                // y empeoró al pasar los botones a glass, que son más anchos
                // que las cápsulas pintadas a mano.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) { estadoActa(acta); Spacer(); accionesActa(acta) }
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 10) { estadoActa(acta); Spacer() }
                        HStack(spacing: 10) { accionesActa(acta); Spacer() }
                    }
                }
                // Por qué están apagados los botones: lo que falta, y dónde
                // se pone —las chapas del texto, aquí abajo—.
                if admiteNombres(acta) && !faltan(acta).isEmpty {
                    Text(lineaFaltan(faltan(acta)))
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                }

                // Documento
                Tarjeta {
                    VStack(alignment: .leading, spacing: 20) {
                        // Encabezado
                        VStack(alignment: .center, spacing: 4) {
                            LogoMembrete(alto: 52)
                            // **El encabezado dice de qué acta es.** Estaba
                            // escrito "ACTA DE REUNIÓN DEL CONSEJO" para
                            // todas, así que un acta administrativa o una
                            // asamblea se encabezaban como consejo.
                            Text(L.t("ACTA · \(acta.tipo.etiqueta.uppercased())",
                                     "MINUTES · \(acta.tipo.etiqueta.uppercased())"))
                                .font(.subheadline.weight(.bold))
                                .multilineTextAlignment(.center)
                            Text(L.t("\(iglesia.nombre) · Acta \(acta.folio)",
                                     "\(iglesia.nombre) · Minutes \(acta.folio)"))
                                .font(.caption).foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)

                        Divider()

                        // Cuerpo, con «+ Asignar» donde falta un nombre: el
                        // teléfono no tenía dónde ponerlo.
                        Text(cuerpoConHuecos(acta, editable: admiteNombres(acta)))
                            .font(.subheadline)
                            .lineSpacing(5)
                            .tint(Paleta.aviso)

                        // Acuerdos
                        if !acta.items.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                Text(L.t("ACUERDOS", "AGREEMENTS"))
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(.secondary)
                                ForEach(Array(acta.items.enumerated()), id: \.element.id) { idx, item in
                                    HStack(alignment: .top, spacing: 10) {
                                        Text("\(idx + 1).")
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(Paleta.brand)
                                            .frame(width: 20, alignment: .trailing)
                                        Text(item.texto)
                                            .font(.subheadline)
                                            .lineSpacing(4)
                                    }
                                }
                            }
                        }

                        Divider()

                        // Firmas
                        HStack(alignment: .top, spacing: 0) {
                            ForEach(RolFirmaActa.allCases) { firmaSlot($0, acta) }
                        }
                    }
                }
            }
            .padding(Esp.panel)
        }
        .background(Color(.systemGroupedBackground))
        .environment(\.openURL, OpenURLAction { url in
            guard url.scheme == "tamio-acta", let rol = RolFirmaActa(rawValue: url.host() ?? "") else {
                return .systemAction
            }
            edicion = .persona(rol)
            return .handled
        })
    }

    /// **El renglón dice quién firma, y debajo su papel.** Decía «Pastor»,
    /// «Secretaria» y «Testigo» aunque el acta ya tuviera los nombres, y quien
    /// preside no siempre es el pastor: los rótulos son los de `RolFirmaActa`,
    /// como en el iPad y el Mac.
    private func firmaSlot(_ rol: RolFirmaActa, _ acta: Acta) -> some View {
        let nombre: String = {
            switch rol {
            case .preside:    return acta.preside
            case .secretario: return acta.secretario
            case .testigo:    return acta.testigo
            }
        }().trimmingCharacters(in: .whitespaces)
        return VStack(spacing: 4) {
            Rectangle()
                .fill(Color(.separator))
                .frame(height: 0.5)
                .padding(.horizontal, Esp.pantalla)
                .padding(.bottom, 4)
            if !nombre.isEmpty {
                Text(nombre)
                    .font(.caption.weight(.semibold))
            }
            Text(rol.etiqueta)
                .font(nombre.isEmpty ? .caption : .caption2).foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 2)
        .frame(maxWidth: .infinity)
    }

    // MARK: - Helpers

    private func chipFiltro(_ texto: String, desplegable: Bool = false) -> some View {
        HStack(spacing: 4) {
            Text(texto)
            if desplegable { Image(systemName: "chevron.down").font(.caption2) }
        }
        .font(.caption.weight(.medium)).foregroundStyle(.secondary)
        .padding(.horizontal, Esp.chip).padding(.vertical, 5)
        .background(Capsule().fill(Color(.tertiarySystemFill)))
    }

    private func abrir(_ acta: Acta) {
        vm.seleccionId = acta.id
        abierto = acta
    }
}

// MARK: - Sheet: Nueva acta

private struct NuevaActaSheet: View {
    let proximoId: String
    /// Cuántas actas hay ya, para que dos borradores sin subir no lleven el
    /// mismo provisional. No es el folio: el folio lo da el servidor.
    let proximoNumeroProvisional: Int
    let onGuardar: (Acta) -> Void
    @Environment(\.dismiss) private var dismiss

    // BASIC INFORMATION
    @State private var tipo = TipoActa.lideres
    @State private var tituloCustom = ""
    @State private var fecha = Date()
    @State private var lugar = ""
    @State private var tieneHoraInicio = false
    @State private var horaInicio = Date()
    @State private var tieneHoraCierre = false
    @State private var horaCierre = Date()
    @State private var presidido = ""
    @State private var secretariaActas = ""
    @State private var quorumCumplido = false
    @State private var esConfidencial = false

    // ATTENDANCE — (id, nombre) tuples to support duplicates safely
    @State private var presentes: [(id: UUID, nombre: String)] = []
    @State private var nuevoPresenteNombre = ""
    @State private var ausentes: [(id: UUID, nombre: String)] = []
    @State private var nuevoAusenteNombre = ""
    @State private var invitados: [(id: UUID, nombre: String)] = []
    @State private var nuevoInvitadoNombre = ""

    // MINUTES CONTENT
    @State private var puntosAgenda = ""
    @State private var resumenAsuntos = ""

    // MOTIONS AND PROPOSALS
    @State private var mociones: [(id: UUID, texto: String)] = []
    @State private var nuevaMocion = ""

    // AGREEMENTS AND DECISIONS
    @State private var acuerdoItems: [(id: UUID, texto: String)] = []
    @State private var nuevoAcuerdo = ""

    // APPROVAL
    @State private var estadoForm = EstadoActa.borrador

    // **El catálogo del web, no cinco opciones propias.** Eran Consejo,
    // Directiva, Disciplina, Misiones y Especial, escritas aquí y guardadas
    // como texto traducido: tres de las cinco no existen en `TIPOS_ACTIVIDAD`
    // del web, y las otras dos cambiaban de valor al cambiar de idioma.
    private let tipos = TipoActa.allCases

    private var guardadoHabilitado: Bool { !tituloCustom.isEmpty }

    /// Se enciende al intentar guardar, no al abrir.
    @State private var mostrarFaltan = false
    private var faltan: [String] {
        tituloCustom.isEmpty ? [L.t("el título del acta", "the minutes title")] : []
    }

    var body: some View {
        NavigationStack {
            Form {
                seccionInfoBasica
                seccionAsistencia
                seccionContenido
                seccionMociones
                seccionAcuerdos
                seccionAprobacion
            }
            .navigationTitle(L.t("Nueva acta", "New minutes"))
            .navigationBarTitleDisplayMode(.inline)
            .avisoDeFaltantes(faltan, visible: mostrarFaltan)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L.t("Cancelar", "Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L.t("Guardar acta", "Save minutes")) {
                        guard faltan.isEmpty else {
                            withAnimation(.snappy) { mostrarFaltan = true }; return
                        }
                        onGuardar(construir())
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .tint(Paleta.brand)
                }
            }
        }
        .hojaFormulario()
    }

    // MARK: - Sections

    @ViewBuilder
    private var seccionInfoBasica: some View {
        Section(L.t("INFORMACIÓN BÁSICA", "BASIC INFORMATION")) {
            Picker(L.t("Tipo de reunión", "Meeting type"), selection: $tipo) {
                ForEach(tipos, id: \.self) { Text($0.etiqueta).tag($0) }
            }
            FilaCampo(L.t("Título", "Title"), $tituloCustom)
                .autocorrectionDisabled()
            DatePicker(L.t("Fecha", "Date"), selection: $fecha, displayedComponents: .date)
            FilaCampo(L.t("Ubicación · opcional", "Location · optional"), $lugar)
                .autocorrectionDisabled()
            Toggle(L.t("Hora de inicio", "Start time"), isOn: $tieneHoraInicio)
            if tieneHoraInicio {
                DatePicker(L.t("Inicio", "Start"), selection: $horaInicio,
                           displayedComponents: .hourAndMinute)
            }
            Toggle(L.t("Hora de cierre", "Closing time"), isOn: $tieneHoraCierre)
            if tieneHoraCierre {
                DatePicker(L.t("Cierre", "Close"), selection: $horaCierre,
                           displayedComponents: .hourAndMinute)
            }
            FilaCampo(L.t("Presidido por", "Presided by"), $presidido)
                .autocorrectionDisabled()
            FilaCampo(L.t("Secretaria de actas", "Recording secretary"), $secretariaActas)
                .autocorrectionDisabled()
            Toggle(L.t("Quórum cumplido", "Required quorum was met"), isOn: $quorumCumplido)
            Toggle(L.t("Acta confidencial", "Confidential · restricted access"), isOn: $esConfidencial)
        }
    }

    @ViewBuilder
    private var seccionAsistencia: some View {
        Section(L.t("ASISTENCIA", "ATTENDANCE")) {
            grupoAsistentes(
                etiqueta: L.t("Miembros presentes", "Members present"),
                lista: $presentes, campo: $nuevoPresenteNombre
            )
            grupoAsistentes(
                etiqueta: L.t("Ausentes", "Absent"),
                lista: $ausentes, campo: $nuevoAusenteNombre
            )
            grupoAsistentes(
                etiqueta: L.t("Invitados", "Guests"),
                lista: $invitados, campo: $nuevoInvitadoNombre
            )
        }
    }

    @ViewBuilder
    private var seccionContenido: some View {
        Section(L.t("CONTENIDO DEL ACTA", "MINUTES CONTENT")) {
            TextField(L.t("Puntos de agenda · uno por línea", "Agenda items · one item per line"),
                      text: $puntosAgenda, axis: .vertical)
                .lineLimit(3...6)
                .autocorrectionDisabled()
            TextField(L.t("Resumen de asuntos tratados",
                          "Summary of matters discussed"),
                      text: $resumenAsuntos, axis: .vertical)
                .lineLimit(3...6)
                .autocorrectionDisabled()
                // Rótulo para VoiceOver: el marcador se va en cuanto hay texto.
                .accessibilityLabel(L.t("Resumen de asuntos tratados", "Summary of matters discussed"))
                // Rótulo para VoiceOver: el marcador se va en cuanto hay texto.
                .accessibilityLabel(L.t("Puntos de agenda · uno por línea", "Agenda items · one item per line"))
        }
    }

    @ViewBuilder
    private var seccionMociones: some View {
        Section(L.t("MOCIONES Y PROPUESTAS", "MOTIONS AND PROPOSALS")) {
            ForEach(mociones, id: \.id) { mocion in
                HStack(spacing: 10) {
                    Text("·").font(.caption).foregroundStyle(.secondary)
                    Text(mocion.texto).font(.subheadline)
                    Spacer()
                }
                .swipeActions(edge: .trailing) {
                    Button(role: .destructive) {
                        mociones.removeAll { $0.id == mocion.id }
                    } label: { Label(L.t("Borrar", "Delete"), systemImage: "trash") }
                    .tint(.red)   // el tint del TabView tapa el rojo del rol
                }
            }
            HStack {
                TextField(L.t("+ Agregar moción", "+ Add motion"), text: $nuevaMocion)
                    .autocorrectionDisabled()
                if !nuevaMocion.isEmpty {
                    Button(L.t("Agregar", "Add")) {
                        mociones.append((UUID(), nuevaMocion))
                        nuevaMocion = ""
                    }
                    .foregroundStyle(Paleta.brand)
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder
    private var seccionAcuerdos: some View {
        Section(L.t("ACUERDOS Y DECISIONES", "AGREEMENTS AND DECISIONS")) {
            ForEach(Array(acuerdoItems.enumerated()), id: \.element.id) { idx, item in
                HStack(alignment: .top, spacing: 10) {
                    Text("\(idx + 1).")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Paleta.brand)
                        .frame(width: 20, alignment: .trailing)
                    Text(item.texto).font(.subheadline)
                    Spacer()
                }
                .swipeActions(edge: .trailing) {
                    Button(role: .destructive) {
                        acuerdoItems.removeAll { $0.id == item.id }
                    } label: { Label(L.t("Borrar", "Delete"), systemImage: "trash") }
                    .tint(.red)
                }
            }
            HStack {
                TextField(L.t("+ Agregar acuerdo", "+ Add agreement"), text: $nuevoAcuerdo)
                    .autocorrectionDisabled()
                if !nuevoAcuerdo.isEmpty {
                    Button(L.t("Agregar", "Add")) {
                        acuerdoItems.append((UUID(), nuevoAcuerdo))
                        nuevoAcuerdo = ""
                    }
                    .foregroundStyle(Paleta.brand)
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder
    private var seccionAprobacion: some View {
        Section {
            Picker(L.t("Estado", "Status"), selection: $estadoForm) {
                Text(L.t("Borrador", "Draft")).tag(EstadoActa.borrador)
                Text(L.t("Pendiente de aprobación", "Pending approval")).tag(EstadoActa.pendienteAprobacion)
                Text(L.t("Aprobada", "Approved")).tag(EstadoActa.aprobada)
                Text(L.t("Enmendada", "Amended")).tag(EstadoActa.enmendada)
                Text(L.t("Archivada", "Archived")).tag(EstadoActa.archivada)
            }
        } header: {
            Text(L.t("APROBACIÓN", "APPROVAL"))
        } footer: {
            Text(L.t(
                "El PDF incluye espacio de firma para la secretaria y el directivo (pastor, presidente o moderador).",
                "The PDF includes signature space for the secretary and the director (pastor, president, or moderator)."
            ))
        }
    }

    // MARK: - Helper Views

    @ViewBuilder
    private func grupoAsistentes(
        etiqueta: String,
        lista: Binding<[(id: UUID, nombre: String)]>,
        campo: Binding<String>
    ) -> some View {
        ForEach(lista.wrappedValue, id: \.id) { persona in
            HStack {
                Text(persona.nombre).font(.subheadline)
                Spacer()
            }
            .swipeActions(edge: .trailing) {
                Button(role: .destructive) {
                    lista.wrappedValue.removeAll { $0.id == persona.id }
                } label: { Label(L.t("Borrar", "Delete"), systemImage: "trash") }
                .tint(.red)
            }
        }
        HStack {
            TextField(etiqueta + L.t(" · agregar", " · add a name"), text: campo)
                .autocorrectionDisabled()
            if !campo.wrappedValue.isEmpty {
                Button(L.t("Agregar", "Add")) {
                    lista.wrappedValue.append((UUID(), campo.wrappedValue))
                    campo.wrappedValue = ""
                }
                .foregroundStyle(Paleta.brand)
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Build Acta

    private func fmtHora(_ date: Date) -> String {
        // POSIX: una hora en 24 h no es una preferencia regional, y con un
        // calendario no gregoriano el dispositivo devolvería otros dígitos.
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm"
        return f.string(from: date)
    }

    /// **Devuelve los campos, ya no la prosa.** Aquí se armaba a mano el texto
    /// del acta —quince campos fundidos en un `cuerpo`— y se devolvía eso,
    /// así que lo recogido en el formulario existía en pantalla y en ninguna
    /// parte más. La redacción vive ahora en `Acta.cuerpo`, que la calcula de
    /// los campos: corregir el lugar cambia el texto, que antes no pasaba.
    private func construir() -> Acta {
        // **El folio es PROVISIONAL.** Era "2026-08" —año y mes—, que no es una
        // serie: dos actas del mismo mes nacían con el mismo folio por diseño,
        // y encima en otra serie que la del web (`ACTA-2026-001`). El bueno lo
        // entrega el contador del servidor al subir; hasta entonces se enseña
        // marcado con "P-", como el de un movimiento sin subir, y por eso no se
        // imprime.
        let folio = FolioCarta.provisional(seq: proximoNumeroProvisional)

        let items = acuerdoItems.enumerated()
            .map { AcuerdoActa(id: $0.offset + 1, texto: $0.element.texto) }

        return Acta(
            id: proximoId,
            folio: folio,
            tipo: tipo,
            fecha: Fechas.claveDia(fecha),
            estado: estadoForm,
            items: items,
            tituloPersonalizado: tituloCustom.isEmpty ? nil : tituloCustom,
            lugar: lugar.trimmingCharacters(in: .whitespaces),
            horaInicio: tieneHoraInicio ? fmtHora(horaInicio) : nil,
            horaCierre: tieneHoraCierre ? fmtHora(horaCierre) : nil,
            preside: presidido.trimmingCharacters(in: .whitespaces),
            secretario: secretariaActas.trimmingCharacters(in: .whitespaces),
            presentes: presentes.map(\.nombre),
            ausentes: ausentes.map(\.nombre),
            invitados: invitados.map(\.nombre),
            quorum: quorumCumplido,
            agenda: puntosAgenda.trimmingCharacters(in: .whitespaces),
            resumen: resumenAsuntos.trimmingCharacters(in: .whitespaces),
            mociones: mociones.map(\.texto),
            confidencial: esConfidencial
        )
    }
}

// MARK: - Sheet: Recopilar firmas

private struct FirmasSheet: View {
    let acta: Acta
    /// **Devuelve QUIÉN firmó, no solo que se firmó.** Antes era `() -> Void`:
    /// la hoja juntaba los nombres en un `Set` que moría con ella y el acta
    /// pasaba a "Firmada" sin que constara nadie.
    let onFirmado: ([FirmaActa]) -> Void

    @State private var firmados: Set<RolFirmaActa> = []
    @Environment(\.dismiss) private var dismiss

    /// Los tres renglones que se imprimen, en su orden. Se llamaban "Pastor",
    /// "Secretaria" y "Testigo"; los dos primeros son en realidad quien
    /// preside y quien levanta el acta, que es como los nombra el acta misma
    /// —y el web— y no siempre es el pastor.
    private let firmantes = RolFirmaActa.allCases

    private var todasFirmadas: Bool { firmantes.allSatisfy { firmados.contains($0) } }

    /// Quién ocupa cada renglón, si el acta lo dice. Un renglón con nombre se
    /// firma con más criterio que uno que dice "Preside".
    private func nombreDe(_ rol: RolFirmaActa) -> String? {
        switch rol {
        case .preside:    return acta.preside.isEmpty ? nil : acta.preside
        case .secretario: return acta.secretario.isEmpty ? nil : acta.secretario
        case .testigo:    return acta.testigo.isEmpty ? nil : acta.testigo
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {

                    // Encabezado del acta
                    Tarjeta {
                        VStack(alignment: .center, spacing: 4) {
                            Text(acta.titulo)
                                .font(.subheadline.weight(.semibold))
                                .multilineTextAlignment(.center)
                            Text(acta.fechaLegible)
                                .font(.caption).foregroundStyle(.secondary)
                            Pill(texto: "\(firmados.count) \(L.t("de", "of")) \(firmantes.count) \(L.t("firmas", "signatures"))",
                                 color: todasFirmadas ? Paleta.brand : Paleta.aviso)
                                .padding(.top, 4)
                        }
                        .frame(maxWidth: .infinity)
                    }

                    // Slots de firma
                    Tarjeta {
                        VStack(alignment: .leading, spacing: 0) {
                            TituloSeccion(texto: L.t("FIRMAS REQUERIDAS", "REQUIRED SIGNATURES"))
                                .padding(.bottom, 10)
                            ForEach(firmantes) { firmante in
                                firmaFila(firmante)
                                if firmante != firmantes.last { Divider() }
                            }
                        }
                    }

                    // Botón de confirmar
                    if todasFirmadas {
                        Button {
                            // El día en que se firma se guarda por firma, como
                            // en el web: un acta puede recoger la tercera firma
                            // semanas después de las dos primeras.
                            let hoy = Fechas.claveDia()
                            onFirmado(firmantes.map { rol in
                                let yaEstaba = acta.firmas.first { $0.rol == rol }
                                return FirmaActa(rol: rol, firmado: true,
                                                 fecha: yaEstaba?.fecha ?? hoy)
                            })
                            dismiss()
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "checkmark.seal.fill")
                                Text(L.t("Confirmar firmas · cambiar a Firmada",
                                          "Confirm signatures · mark as Signed"))
                            }
                            .font(.subheadline.weight(.semibold)).foregroundStyle(Paleta.sobreRelleno)
                            .frame(maxWidth: .infinity).padding(.vertical, 14)
                            .background(Paleta.brand, in: RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                    }

                    Text(L.t("Toca cada nombre al recibir la firma física. Al confirmar, el acta cambiará a 'Firmada'.",
                              "Tap each name as you receive the physical signature. On confirm, the minutes will change to 'Signed'."))
                        .font(.caption).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                }
                .padding(Esp.panel)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle(L.t("Recopilar firmas", "Collect signatures"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L.t("Cerrar", "Close")) { dismiss() }
                }
            }
        }
        // **Lo ya firmado viene marcado.** Sin esto, recoger la tercera firma
        // obligaba a volver a marcar las dos que ya estaban.
        .task { firmados = Set(acta.firmas.filter(\.firmado).map(\.rol)) }
        .hojaFormulario()
    }

    private func firmaFila(_ rol: RolFirmaActa) -> some View {
        let firmado = firmados.contains(rol)
        let nombre = nombreDe(rol) ?? rol.etiqueta
        return Button {
            if firmado { firmados.remove(rol) } else { firmados.insert(rol) }
        } label: {
            HStack(spacing: 14) {
                Image(systemName: firmado ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(firmado ? Paleta.brand : Color(.tertiaryLabel))
                VStack(alignment: .leading, spacing: 2) {
                    Text(nombre).font(.subheadline.weight(.medium)).foregroundStyle(.primary)
                    Text(firmado
                         ? L.t("Firmado · hoy", "Signed · today")
                         : L.t("Pendiente de firma", "Pending signature"))
                        .font(.caption)
                        .foregroundStyle(firmado ? Paleta.brand : .secondary)
                }
                Spacer()
                if firmado {
                    Image(systemName: "checkmark")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Paleta.brand)
                }
            }
            .padding(.vertical, 12)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - iPad · handoff 9 (4o)

/// Las cápsulas de la lista del iPad. Solo salen las que tienen algo, como los
/// filtros del Registro: una cápsula «Cerradas 0» no filtra nada.
private enum FiltroActa: Hashable, CaseIterable {
    case todas, borrador, aprobadas, cerradas

    var etiqueta: String {
        switch self {
        case .todas:     return L.t("Todas", "All")
        case .borrador:  return L.t("Borrador", "Draft")
        case .aprobadas: return L.t("Aprobadas", "Approved")
        case .cerradas:  return L.t("Cerradas", "Closed")
        }
    }

    /// Siete estados en cuatro cápsulas: lo pendiente con el borrador, lo
    /// firmado o corregido con lo aprobado, y archivada con cerrada (para el
    /// web son el mismo paso).
    func incluye(_ e: EstadoActa) -> Bool {
        switch self {
        case .todas:     return true
        case .borrador:  return e == .borrador || e == .pendienteAprobacion
        case .aprobadas: return e == .aprobada || e == .firmada || e == .enmendada
        case .cerradas:  return e == .cerrada || e == .archivada
        }
    }
}

/// Lo que se completa del borrador desde la ficha.
private enum EdicionActa: Identifiable {
    case persona(RolFirmaActa)
    case acuerdo

    var id: String {
        switch self {
        case .persona(let r): return "persona-\(r.rawValue)"
        case .acuerdo:        return "acuerdo"
        }
    }

    var titulo: String {
        switch self {
        case .persona(.preside):    return L.t("Quién presidió", "Who presided")
        case .persona(.secretario): return L.t("Secretario de actas", "Recording secretary")
        case .persona(.testigo):    return L.t("Testigo", "Witness")
        case .acuerdo:              return L.t("Nuevo acuerdo", "New agreement")
        }
    }
}

extension ActasView {

    // MARK: Lista

    fileprivate var chipsIPad: some View {
        let opciones = FiltroActa.allCases.compactMap { f -> (id: FiltroActa, etiqueta: String, n: Int)? in
            let n = vm.lista.filter { f.incluye($0.estado) }.count
            return f == .todas || n > 0 ? (f, f.etiqueta, n) : nil
        }
        return FilaCapsulasFiltro(opciones: opciones, elegida: $filtroIPad)
    }

    fileprivate var listaIPad: some View {
        let grupos = SecretariaIPad.porMes(actasFiltradas) { $0.fecha }
        let selId = vm.seleccionId
        return List {
            ForEach(grupos, id: \.titulo) { g in
                Section {
                    // El mes como un renglón más y no como cabecera de
                    // sección: la cabecera fija de una lista `.plain` dejaba
                    // el título grande escondido tras las cápsulas al entrar
                    // (visto en el iPad en horizontal, 15-oct).
                    SecretariaIPad.rotuloMes(g.titulo)
                    ForEach(Array(g.items.enumerated()), id: \.element.id) { i, a in
                        let sel = a.id == selId
                        let anteriorSel = i > 0 && g.items[i - 1].id == selId
                        filaVuelo(a)
                            .contentShape(Rectangle())
                            .onTapGesture { abrir(a) }
                            .filaDePanel(primera: i == 0, ultima: i == g.items.count - 1,
                                         raya: i > 0 && !sel && !anteriorSel, seleccionada: sel)
                    }
                }
            }
        }
    }

    /// El día grande, el folio y el estado arriba, el nombre entero en negrita,
    /// y abajo los acuerdos y las firmas.
    private func filaVuelo(_ a: Acta) -> some View {
        let firmadas = firmadas(a)
        return FilaVuelo(
            grande: Fechas.numeroDeDia(a.fecha),
            rotuloGrande: Fechas.diaSemanaCorto(a.fecha),
            simboloArriba: "doc.text",
            arriba: "\(a.folio) · \(a.tipo.etiqueta)",
            estados: [EstadoFila(texto: a.estado.etiqueta, color: a.estado.color)],
            titulo: a.titulo,
            dato1: DatoFila(simbolo: "list.bullet",
                            texto: a.acuerdos == 0 ? L.t("Sin acuerdos", "No agreements")
                                : L.plural(a.acuerdos, es: "acuerdo", en: "agreement")),
            dato2: DatoFila(simbolo: "signature",
                            texto: L.t("\(firmadas) de 3", "\(firmadas) of 3"),
                            colorTexto: firmadas == 3 ? Paleta.brand : .etiquetaSecundariaFuerte)
        )
    }

    // MARK: Reglas

    private func firmadas(_ a: Acta) -> Int { a.firmas.filter(\.firmado).count }

    /// Se completa mientras es borrador o espera aprobación; firmada o
    /// cerrada ya no se toca.
    private func editable(_ a: Acta) -> Bool {
        a.estado == .borrador || a.estado == .pendienteAprobacion
    }

    /// **Los nombres que faltan, hasta que se cierra** (Iván, 18-oct). Un acta
    /// firmada sin secretario —antes se podía, y la del web puede venir así—
    /// no se dejaba completar y tampoco cerrar: se quedaba atascada.
    private func admiteNombres(_ a: Acta) -> Bool {
        editable(a) || firmada(a)
    }

    /// Firmada vuelve de la base como `aprobada`: el web no tiene «firmada» y
    /// las firmas viven en su columna (`EstadoActa.clave`).
    private func firmada(_ a: Acta) -> Bool {
        a.estado == .firmada || a.estado == .aprobada
    }

    /// **Lo que impide cerrar** (Iván, 15-oct: editar y bloquear): quién
    /// presidió y quién levanta el acta, los dos que la firman por su cargo.
    private func faltan(_ a: Acta) -> [String] {
        var f: [String] = []
        if a.preside.trimmingCharacters(in: .whitespaces).isEmpty {
            f.append(L.t("quién presidió", "who presided"))
        }
        if a.secretario.trimmingCharacters(in: .whitespaces).isEmpty {
            f.append(L.t("el secretario", "the secretary"))
        }
        return f
    }

    fileprivate func nombre(de rol: RolFirmaActa, en a: Acta) -> String {
        switch rol {
        case .preside:    return a.preside
        case .secretario: return a.secretario
        case .testigo:    return a.testigo
        }
    }

    fileprivate func aplicar(_ e: EdicionActa, _ valor: String) {
        guard var a = vm.seleccion else { return }
        switch e {
        case .persona(.preside):    a.preside = valor
        case .persona(.secretario): a.secretario = valor
        case .persona(.testigo):    a.testigo = valor
        case .acuerdo:
            a.items.append(AcuerdoActa(id: (a.items.map(\.id).max() ?? 0) + 1, texto: valor))
        }
        Task { await vm.guardarCambios(a) }
    }

    // MARK: Ficha

    fileprivate func fichaIPad(_ acta: Acta) -> some View {
        let faltan = faltan(acta)
        let editable = editable(acta)
        let nombres = admiteNombres(acta)
        return ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 8) {
                    Spacer(minLength: 0)
                    accionesIPad(acta, faltan: faltan)
                }
                CabeceraFichaIPad(
                    estado: (acta.estado.etiqueta, acta.estado.color),
                    antetitulo: acta.folio,
                    titulo: acta.titulo,
                    subtitulo: "\(acta.tipo.etiqueta) · \(SecretariaIPad.fechaLarga(acta.fecha))")
                // Firmada y completa, el avance sigue diciendo «Hecho» sin más.
                avance(acta, faltan: faltan, editable: editable || (nombres && !faltan.isEmpty))
                documento(acta, editable: editable, nombres: nombres)
            }
            .padding(Esp.panel)
        }
        .background(Color(.systemGroupedBackground))
        // Las chapas «+ Asignar» del texto son enlaces: se abren aquí.
        .environment(\.openURL, OpenURLAction { url in
            guard url.scheme == "tamio-acta", let rol = RolFirmaActa(rawValue: url.host() ?? "") else {
                return .systemAction
            }
            edicion = .persona(rol)
            return .handled
        })
    }

    @ViewBuilder
    private func accionesIPad(_ acta: Acta, faltan: [String]) -> some View {
        Button { actaEnPDF = acta } label: {
            Label("PDF", systemImage: "doc.text").lineLimit(1)
        }
        .buttonStyle(.glass).tint(Color.primary).fixedSize()

        if editable(acta) {
            Button { actaFirmando = acta } label: {
                Label(L.t("Pedir firmas", "Request signatures"), systemImage: "signature").lineLimit(1)
            }
            .buttonStyle(.glass).tint(Color.primary).fixedSize()
            // Firman quien presidió y el secretario: sin sus nombres no hay a
            // quién pedirle la firma, y el acta firmada ya no se completaba.
            .disabled(!faltan.isEmpty)
        }
        // **También firmada**: el tercer paso del avance es cerrarla, y antes
        // el botón desaparecía justo al firmar.
        if editable(acta) || firmada(acta) {
            Button { mostrarCerrarAlert = true } label: {
                Label(L.t("Cerrar acta", "Close minutes"), systemImage: "lock")
                    .fontWeight(.semibold).lineLimit(1)
            }
            .buttonStyle(.glassProminent).tint(Paleta.brand).fixedSize()
            // No se cierra un acta incompleta: lo que falta lo dice el avance.
            .disabled(!faltan.isEmpty)
        }
    }

    /// Borrador → Firmas → Cerrada, y debajo lo que falta para cerrar.
    private func avance(_ acta: Acta, faltan: [String], editable: Bool) -> some View {
        let firmadas = firmadas(acta)
        let cerrada = acta.estado == .cerrada || acta.estado == .archivada
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 8) {
                // Un acta que ya pasó del borrador lo tiene hecho, aunque la
                // del web no traiga quién presidió: ya no hay nada que
                // completar aquí.
                paso(L.t("Borrador", "Draft"),
                     !editable ? L.t("Hecho", "Done")
                     : faltan.isEmpty ? L.t("Datos completos", "Details complete")
                     : faltan.count == 1 ? L.t("Falta 1 dato", "1 detail missing")
                     : L.t("Faltan \(faltan.count) datos", "\(faltan.count) details missing"),
                     color: faltan.isEmpty || !editable ? Paleta.brand : Paleta.aviso, activo: true)
                paso(L.t("Firmas", "Signatures"), L.t("\(firmadas) de 3", "\(firmadas) of 3"),
                     color: Paleta.brand, activo: firmadas == 3)
                paso(L.t("Cerrada", "Closed"),
                     cerrada ? L.t("Solo lectura", "Read-only") : L.t("Se vuelve solo lectura", "Becomes read-only"),
                     color: Paleta.brand, activo: cerrada)
            }
            if editable {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Circle().fill(faltan.isEmpty ? Paleta.brand : Paleta.aviso)
                        .frame(width: 8, height: 8)
                    Text(lineaFaltan(faltan))
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 10)
                .overlay(alignment: .top) { Divider() }
            }
        }
        .tarjetaFicha()
    }

    private func paso(_ titulo: String, _ sub: String, color: Color, activo: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Capsule().fill(activo ? color : Color(.systemFill)).frame(height: 5)
            Text(titulo).font(.subheadline.weight(.semibold))
                .foregroundStyle(activo && color == Paleta.aviso ? Paleta.aviso : Color.primary)
            Text(sub).font(.footnote).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func lineaFaltan(_ faltan: [String]) -> AttributedString {
        guard !faltan.isEmpty else {
            return AttributedString(L.t("Lista para cerrar: se puede pedir firmas y cerrar.",
                                        "Ready to close: you can request signatures and close it."))
        }
        var s = AttributedString(L.t("Para cerrar faltan ", "Still needed to close: "))
        for (i, f) in faltan.enumerated() {
            if i > 0 { s += AttributedString(i == faltan.count - 1 ? L.t(" y ", " and ") : ", ") }
            var parte = AttributedString(f)
            parte.foregroundColor = Paleta.aviso
            parte.font = .subheadline.weight(.semibold)
            s += parte
        }
        s += AttributedString(".")
        return s
    }

    /// El acta como documento, con lo que falta en naranja dentro del texto.
    private func documento(_ acta: Acta, editable: Bool, nombres: Bool) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(spacing: 3) {
                LogoMembrete(alto: 44)
                Text(L.t("ACTA · \(acta.tipo.etiqueta.uppercased())",
                         "MINUTES · \(acta.tipo.etiqueta.uppercased())"))
                    .font(.subheadline.weight(.bold)).tracking(1)
                    .multilineTextAlignment(.center)
                Text("\(iglesia.nombre) · \(acta.folio)")
                    .font(.footnote).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.bottom, 16)
            .overlay(alignment: .bottom) { Divider() }

            Text(cuerpoConHuecos(acta, editable: nombres))
                .font(.body)
                .lineSpacing(7)
                // Los enlaces del texto son las chapas «+ Asignar».
                .tint(Paleta.aviso)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 10) {
                Text(L.t("ACUERDOS", "AGREEMENTS")).rotuloFicha()
                ForEach(Array(acta.items.enumerated()), id: \.element.id) { idx, item in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text("\(idx + 1).")
                            .font(.body.weight(.semibold)).foregroundStyle(Paleta.brand)
                            .frame(minWidth: 22, alignment: .trailing)
                        Text(item.texto).font(.body)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if acta.items.isEmpty && !editable {
                    Text(L.t("Sin acuerdos.", "No agreements.")).font(.body).foregroundStyle(.secondary)
                }
                if editable {
                    BotonRayado(texto: L.t("Agregar acuerdo", "Add agreement")) { edicion = .acuerdo }
                }
            }

            HStack(alignment: .top, spacing: 20) {
                ForEach(RolFirmaActa.allCases) { rol in
                    firmante(rol, acta, editable: editable, completar: nombres)
                }
            }
            .padding(.top, 24)
        }
        .tarjetaFicha(horizontal: 28, vertical: 28)
    }

    /// El cuerpo del acta con «+ Asignar» donde falta quién presidió o el
    /// secretario. El texto lo sigue armando `Acta.cuerpo`: aquí solo se le
    /// pone una marca en el hueco y se cambia por la chapa.
    private func cuerpoConHuecos(_ acta: Acta, editable: Bool) -> AttributedString {
        guard editable else { return AttributedString(acta.cuerpo) }
        var copia = acta
        let marcas: [(String, RolFirmaActa)] = [("\u{2063}preside\u{2063}", .preside),
                                                ("\u{2063}secretario\u{2063}", .secretario)]
        if copia.preside.trimmingCharacters(in: .whitespaces).isEmpty { copia.preside = marcas[0].0 }
        if copia.secretario.trimmingCharacters(in: .whitespaces).isEmpty { copia.secretario = marcas[1].0 }
        var s = AttributedString(copia.cuerpo)
        for (marca, rol) in marcas {
            while let r = s.range(of: marca) {
                // Espacios que no cortan: con los normales la línea se partía
                // dentro de la chapa y dejaba su fondo naranja vacío al final.
                var chapa = AttributedString(L.t("\u{00A0}+\u{00A0}Asignar\u{00A0}", "\u{00A0}+\u{00A0}Assign\u{00A0}"))
                chapa.link = URL(string: "tamio-acta://\(rol.rawValue)")
                chapa.backgroundColor = Paleta.avisoFill
                chapa.font = .subheadline.weight(.semibold)
                s.replaceSubrange(r, with: chapa)
            }
        }
        return s
    }

    /// Un renglón de firma: el nombre si lo hay, el cargo, y si firmó. Mientras
    /// es borrador se toca para poner o cambiar a la persona.
    @ViewBuilder
    private func firmante(_ rol: RolFirmaActa, _ acta: Acta, editable: Bool, completar: Bool) -> some View {
        let quien = nombre(de: rol, en: acta)
        // Firmada, ya no se cambia a nadie: solo se pone el nombre que falta.
        let editable = editable || (completar && quien.isEmpty)
        let firmo = acta.firmas.contains { $0.rol == rol && $0.firmado }
        let cuerpo = VStack(spacing: 5) {
            Rectangle().fill(Color(.separator)).frame(height: 1)
            Text(quien.isEmpty ? (editable ? L.t("+ Asignar", "+ Assign") : "—") : quien)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(quien.isEmpty && editable ? Paleta.aviso : Color.primary)
                .multilineTextAlignment(.center)
            Text(rol.etiqueta).font(.caption).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Text(firmo ? L.t("Firmado", "Signed") : L.t("Sin firmar", "Not signed"))
                .font(.caption2.weight(.semibold))
                .foregroundStyle(firmo ? Paleta.brand : Color.secondary)
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        if editable {
            Button { edicion = .persona(rol) } label: { cuerpo }
                .buttonStyle(.plain)
                .accessibilityHint(L.t("Cambia a la persona", "Changes the person"))
        } else {
            cuerpo
        }
    }
}
