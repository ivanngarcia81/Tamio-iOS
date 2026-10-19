import SwiftUI

struct ServiciosView: View {
    @State private var vm = ServiciosViewModel()
    /// El ancho del bloque del día: 42 pt con la letra de fábrica.
    @ScaledMetric(relativeTo: .title3) private var anchoDia: CGFloat = 42
    /// Ancho mínimo de la tarjeta de un puesto en la ficha del iPad: crece con
    /// la letra para que «Asignar» no se quede en «Asig…» con «Muy grande».
    @ScaledMetric(relativeTo: .body) var minimoPuesto: CGFloat = 260
    @State private var abierto: Servicio?
    /// **Una sola hoja y no cuatro apiladas.** Varios `.sheet` sobre la misma
    /// vista no conviven: se abre la que SwiftUI decida, y la que se añadió
    /// aquí no llegaba a presentarse. Es el patrón que Ingresos ya usa.
    @State private var hoja: HojaServicio?
    /// Las cápsulas de la lista del iPad (handoff 9, 4p).
    @State private var filtroIPad: FiltroServicio = .todos
    @State private var cfg = ConfiguracionIglesiaViewModel.compartido
    @Environment(\.horizontalSizeClass) private var sizeClass

    /// Mismo criterio que Membresía, Ingresos, Aportantes y Depósitos: en el
    /// teléfono el título va en la barra —si no, queda detrás del cristal— y
    /// en iPad se queda grande.
    private var compacto: Bool { sizeClass == .compact }

    private enum HojaServicio: Identifiable {
        case nuevo
        case asignar
        case contar
        /// El culto cuya lista se toma. **Puente hasta que Servicios lea la
        /// v16**: hoy esta pantalla corre sobre servicios de maqueta, que no
        /// tienen fila en `servicio`, así que se coge el culto real más
        /// reciente. Cuando Servicios se siente sobre la tabla, el culto será
        /// el de la fila y esto se cae solo.
        case lista(CultoConLista)
        /// La hoja de culto en PDF. Lleva el culto y no tira de la selección:
        /// en el teléfono la ficha abierta es `abierto`, no `vm.seleccion`.
        case pdf(Servicio)
        /// Un puesto del rol, desde su tarjeta en la ficha del iPad.
        case puesto(PuestoVisible)

        var id: String {
            switch self {
            case .nuevo:   return "nuevo"
            case .asignar: return "asignar"
            case .contar:  return "contar"
            case .lista(let c): return "lista-\(c.id)"
            case .pdf(let s): return "pdf-\(s.id)"
            case .puesto(let p): return "puesto-\(p.id)"
            }
        }
    }

    var body: some View {
        GeometryReader { geo in
            if geo.size.width >= Esp.anchoMaestroDetalle {
                HStack(spacing: 0) {
                    // La columna de las listas con fila de vuelo (4a–4n).
                    listaColumna
                        .frame(width: Esp.columnaLista(geo.size.width))
                    Divider()
                    if let s = vm.seleccion {
                        if compacto { detalleServicio(s) } else { fichaIPad(s) }
                    } else {
                        ContentUnavailableView(L.t("Selecciona un servicio", "Select a service"),
                                               systemImage: "book")
                    }
                }
            } else {
                listaColumna
                    .navigationDestination(item: $abierto) { s in
                        // **La ficha se busca por id, no se usa la copia que la abrió.**
                        // `abierto` guarda un VALOR, y un valor no cambia: lo
                        // que se edite o lo que llegue al sincronizar se veía
                        // en la lista y no en la ficha abierta encima. Lo vio
                        // Iván en su iPhone el 10-sep con un donativo cuya
                        // ficha decía "Folio P-9" —sin subir— mientras la lista
                        // y el servidor ya decían "Folio 9". Es el mismo
                        // remedio que ya usaban Depósitos y Membresía.
                        let fresco = vm.lista.first { $0.id == s.id } ?? s
                        Group {
                            // El iPad estrecho también lleva la ficha del
                            // handoff 9: sigue siendo un iPad, no un teléfono.
                            if compacto { detalleServicio(fresco) } else { fichaIPad(fresco) }
                        }
                            // **El nombre y la fecha del culto, a la barra.**
                            // Aquí el detalle ES la pantalla y su barra iba
                            // vacía, con solo el chevron, mientras el título
                            // ocupaba dos renglones de contenido. Es lo que ya
                            // hacen Membresía, Ingresos y Aportantes.
                            .encabezadoNav(s.titulo, s.fechaLegible)
                            .navigationBarTitleDisplayMode(.inline)
                            // **El menú, aquí y no dentro de `detalleServicio`.**
                            // En iPad ese detalle es la columna derecha, que
                            // vive DENTRO de esta pantalla: puesto allí, su
                            // barra se sumaría a la de arriba y saldrían dos
                            // hamburguesas en la misma barra. Esta rama es solo
                            // la del teléfono, donde el detalle sí tiene barra
                            // propia.
                            .toolbar {
                                ToolbarItem(placement: .topBarTrailing) { menuAcciones }
                            }
                    }
            }
        }
        .encabezadoNav(L.t("Registro de servicios", "Service log"),
                       L.t("Roster y asistencia por culto", "Roster & attendance by service"))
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
        // Una sola cápsula para toda la pantalla: ver `menuAcciones`.
        .toolbar { ToolbarItem(placement: .topBarTrailing) { menuAcciones } }
        .task { await vm.cargar(); await cfg.cargar() }
        .sincronizable { await vm.cargar() }
        .onChange(of: vm.lista) { _, lista in
            if filtroIPad != .todos && !lista.contains(where: { filtroIPad.incluye($0) }) {
                filtroIPad = .todos
            }
        }
        .sheet(item: $hoja) { cual in
            switch cual {
            case .puesto(let p):
                if let s = vm.seleccion {
                    HojaElegirPersona(titulo: Puestos.etiqueta(p.clave), actual: p.nombre) { nombre in
                        vm.asignarPuesto(servicioId: s.id, puestoId: p.puestoId, clave: p.clave, nombre: nombre)
                    }
                }
            case .nuevo:
                NuevoServicioSheet(proximoId: vm.proximoId) { vm.agregarServicio($0) }
            case .asignar:
                if let s = vm.seleccion {
                    AsignarRosterSheet(servicio: s) { personas in
                        vm.actualizarRoster(servicioId: s.id, personas: personas)
                    }
                }
            case .contar:
                if let s = vm.seleccion {
                    TomarAsistenciaSheet(servicio: s) { presentes, total, fecha in
                        vm.registrarAsistencia(servicioId: s.id, presentes: presentes,
                                               total: total, fecha: fecha)
                    }
                }
            case .lista(let culto):
                if let s = vm.seleccion {
                    ListaAsistenciaSheet(culto: culto) { presentes, total, fecha in
                        vm.registrarAsistencia(servicioId: s.id, presentes: presentes,
                                               total: total, fecha: fecha)
                    }
                }
            case .pdf(let s):
                // El culto como está AHORA en la lista, no la copia que abrió
                // la ficha: lo que llegó al sincronizar tiene que salir en el
                // papel (ver la nota de `navigationDestination`).
                let actual = vm.lista.first { $0.id == s.id } ?? s
                DocumentoPDFSheet(titulo: L.t("Vista previa PDF", "PDF preview"),
                                  nombreArchivo: HojaCultoPDF.nombreArchivo(actual)) {
                    HojaCultoPDF(servicio: actual)
                }
            }
        }
    }

    // MARK: - Lista

    @ViewBuilder
    private var listaColumna: some View {
        if compacto {
            listaColumnaComun
        } else {
            listaColumnaComun
                .scrollEdgeEffectStyle(.soft, for: .all)
                // Con su sitio desde el principio: ver `ActasView.cabeceraActas`.
                .safeAreaBar(edge: .top, spacing: 0) {
                    chipsIPad
                        .opacity(vm.lista.isEmpty ? 0 : 1)
                        .allowsHitTesting(!vm.lista.isEmpty)
                }
                .colchonInferior()
        }
    }

    private var listaColumnaComun: some View {
        // Las dos ramas en `.plain`: el margen lo pone `filaDeLista`.
        listaColumnaCore
            .listStyle(.plain)
            // El suelo va en la LISTA, no en el sitio donde se usa. En el
            // teléfono era `.regularMaterial` detrás de la columna entera: sin
            // nada que difuminar se resolvía como un gris plano, que es lo
            // mismo que el gris agrupado pero por accidente.
            .scrollContentBackground(.hidden)
            .background(Paleta.sueloLista(columna: sizeClass == .regular))
            // **Un libro vacío tiene que DECIR que está vacío.** Igual que en
            // Actas: la bitácora nace sin cultos, y sin este aviso quedaba el
            // rótulo "Historial completo" solo sobre negro, que se lee como
            // que algo falló. El texto nombra la acción por su etiqueta real
            // del menú "Acciones", no por una inventada.
            .overlay {
                if vm.lista.isEmpty {
                    ContentUnavailableView(
                        L.t("Todavía no hay cultos", "No services yet"),
                        systemImage: "book",
                        description: Text(L.t("Usa «Acciones» › «Nuevo servicio» para abrir el primero.",
                                              "Use “Actions” › “New service” to log the first one."))
                    )
                }
            }
    }

    @ViewBuilder
    private var listaColumnaCore: some View {
        if compacto { listaTelefono } else { listaIPad }
    }

    private var listaTelefono: some View {
        List {
            Section {
                ForEach(vm.lista) { s in
                    filaServicio(s)
                        .contentShape(Rectangle())
                        .onTapGesture { abrir(s) }
                }
            } header: {
                // **No son "Próximos"**: la lista es la bitácora entera y va
                // del culto más reciente al más antiguo, así que bajo ese
                // rótulo aparecían cultos de hace meses. Se rotula como en el
                // web, que enseña esta misma lista sin partirla.
                // Sin `.foregroundStyle(.secondary)`, por lo mismo que en
                // Ingresos: doblar el secundario deja el rótulo en 1.73:1.
                // **Sin cultos no hay rótulo.** Un encabezado sobre una
                // sección vacía no separa nada: queda un letrero solo sobre
                // negro, y se lee como que el contenido se perdió al cargar.
                // El aviso de vacío ya dice lo que hay que decir.
                if !vm.lista.isEmpty {
                    Text(L.t("Historial completo", "Full history"))
                        .font(.caption.weight(.semibold))
                        .textCase(nil)
                }
            }
        }
    }

    private func filaServicio(_ s: Servicio) -> some View {
        let sel = s.id == vm.seleccionId
        return FilaConCola(minimo: 4) {
            HStack(spacing: 12) {
                // Badge día. Crece con la letra, como el de la Agenda: en AX3
                // salía «LU / N» y «2 / 1».
                VStack(spacing: 1) {
                    Text(s.diaSemana)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(sel ? Paleta.brand : .secondary)
                        .lineLimit(1)
                    Text(s.numDia)
                        .font(.title3.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(sel ? Paleta.brand : .primary)
                        .lineLimit(1)
                }
                .frame(width: anchoDia)

                VStack(alignment: .leading, spacing: 3) {
                    Text(s.titulo).font(.subheadline.weight(.medium)).renglones()
                    Text(s.subtitulo).font(.caption).foregroundStyle(.secondary).renglones()
                }
            }
        } cola: {
            Pill(texto: s.estadoRoster.etiqueta, color: s.estadoRoster.color)
                .fixedSize()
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

    private func detalleServicio(_ s: Servicio) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // **El encabezado, solo en iPad.** Allí este detalle es la
                // columna derecha y la barra de navegación es de la pantalla
                // entera —dice "Registro de servicios"—, así que el culto tiene
                // que decir su nombre dentro del panel. En el teléfono el
                // detalle ES la pantalla: su nombre y su fecha suben a la barra
                // con `encabezadoNav`, que es lo que ya hacen Membresía,
                // Ingresos y Aportantes, y así la barra deja de ir vacía con
                // solo el chevron.
                if !compacto {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(s.titulo).font(.title2.weight(.semibold))
                        // La fecha completa, no "23 de agosto" con el mes
                        // escrito a mano: el culto puede ser de cualquier mes.
                        Text(s.fechaLegible)
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }

                // **Las tres tarjetas de siempre, solo si tienen algo.**
                // Salían con el título y el hueco: un culto sin puestos
                // asignados enseñaba tres cajas vacías seguidas, que se leen
                // como una pantalla a medio cargar. Lo que hay que hacer ya lo
                // dicen los botones de arriba —"Asignar", "Tomar lista"—.
                if !s.puestos.isEmpty {
                Tarjeta {
                    VStack(alignment: .leading, spacing: 0) {
                        TituloSeccion(texto: L.t("PADRÓN", "ROSTER"))
                            .padding(.bottom, 12)
                        ForEach(s.puestos) { item in
                            HStack(spacing: 12) {
                                Text(item.etiqueta)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .frame(width: 100, alignment: .leading)
                                if item.asignado {
                                    Text(item.display)
                                        .font(.subheadline.weight(.medium))
                                } else {
                                    Text(item.display)
                                        .font(.subheadline)
                                        .foregroundStyle(Paleta.enlace)
                                }
                                Spacer()
                            }
                            .padding(.vertical, 8)
                            if item.id != s.puestos.last?.id { Divider() }
                        }
                    }
                }
                }

                asistenciaDelMes(s)

                // **Lo que se capturó y no se veía.** El formulario pregunta
                // el mensaje, la escuela bíblica, el conteo, los visitantes y
                // los eventos especiales, se guardan y se sincronizan desde la
                // v16, y la ficha no enseñaba ninguno: quien tomaba nota del
                // culto el domingo no podía leerla el lunes. Cada tarjeta se
                // dibuja solo si tiene algo dentro — una vacía dice menos que
                // ninguna.
                mensaje(s)
                conteo(s)
                escuela(s)
                participaciones(s)
                visitantes(s)
                eventos(s)

                ordenDelCulto(s)
            }
            .padding(Esp.panel)
        }
        .background(Color(.systemGroupedBackground))
    }

    // MARK: - Tarjetas que comparten el teléfono y el iPad

    @ViewBuilder
    private func asistenciaDelMes(_ s: Servicio) -> some View {
        // Asistencia del último mes
        if !s.historial.isEmpty {
        Tarjeta {
            VStack(alignment: .leading, spacing: 12) {
                TituloSeccion(texto: L.t("ASISTENCIA DEL ÚLTIMO MES", "LAST MONTH ATTENDANCE"))
                HStack(alignment: .bottom, spacing: 8) {
                    ForEach(s.historial) { a in
                        VStack(spacing: 4) {
                            VStack(spacing: 0) {
                                Spacer()
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .fill(Paleta.brand)
                                    .frame(height: 48 * a.pct)
                            }
                            .frame(height: 48)
                            // **El carril de detrás, que es el 100 %.**
                            // Sin él la barra no se ve fracción de
                            // nada: la asistencia de una iglesia vive
                            // entre el 75 y el 100 %, así que sobre 48
                            // pt un 78 % y un 94 % se separan ocho
                            // píxeles y las cuatro barras parecen
                            // iguales. Medido: 0.84, 0.94, 0.78 y 0.91
                            // —el cálculo estaba bien, lo que no se
                            // podía era leerlo—. El carril no añade
                            // ningún dato; enseña el que ya había.
                            //
                            // Y de paso arregla el caso del culto sin
                            // roster: con `total` a cero la barra mide
                            // cero y la columna desaparecía entera.
                            .background(RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(Paleta.brand.opacity(0.12)))
                            Text(a.fecha).font(.caption2).foregroundStyle(.secondary)
                        }
                        // Las cifras que el ojo tiene que estimar,
                        // dichas enteras para VoiceOver.
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(L.t("\(a.fecha): \(a.presentes) de \(a.total)",
                                                "\(a.fecha): \(a.presentes) of \(a.total)"))
                        .frame(maxWidth: .infinity)
                    }
                }
            }
        }
        }
    }

    @ViewBuilder
    private func ordenDelCulto(_ s: Servicio) -> some View {
        // Orden del culto
        if !s.orden.isEmpty {
        Tarjeta {
            VStack(alignment: .leading, spacing: 0) {
                TituloSeccion(texto: L.t("ORDEN DEL CULTO", "SERVICE ORDER"))
                    .padding(.bottom, 12)
                ForEach(s.orden) { punto in
                    HStack(alignment: .top, spacing: 14) {
                        Text(punto.hora)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Paleta.brand)
                            .monospacedDigit()
                            .frame(width: 44, alignment: .leading)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(punto.titulo).font(.subheadline)
                            // Quién lo hace, si está puesto: el
                            // servidor lo guarda y no se enseñaba.
                            if !punto.encargado.isEmpty {
                                Text(punto.encargado)
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(.vertical, 7)
                    if punto.id != s.orden.last?.id { Divider() }
                }
            }
        }
        }
    }

    /// **Las acciones del culto, en una sola cápsula de la barra.**
    ///
    /// Iván rodeó las tres en una captura del teléfono: flotaban entre el
    /// título y las tarjetas, sobre el fondo agrupado, así que sus cápsulas de
    /// `.glass` no tenían nada que refractar y se leían como tres rectángulos
    /// blancos. Se probó subirlas enteras a una `safeAreaBar`, como el
    /// segmentado de Agenda: se veían como cristal de verdad, pero con el texto
    /// en AX1 "Take attendance" —la etiqueta más larga de la app— ya no cabía
    /// con las otras dos y la tira se partía en dos renglones. La decisión es
    /// de Iván y es la única que no depende del ancho.
    ///
    /// **Dos cosas distintas.** "Tomar lista" abre el padrón agrupado en
    /// familias y guarda una fila por persona, que es de donde salen la racha y
    /// las ausencias. "Contar" es el conteo de cabezas de siempre, para el
    /// culto donde no se pasa lista. Por eso son dos entradas y no una.
    ///
    /// Cada una lleva su icono: en un menú, tres renglones de texto suelto se
    /// leen igual de rápido que una lista de la compra.
    ///
    /// **Las cuatro, y por eso se va también el `+`.** "Nuevo" era una cápsula
    /// aparte en la misma barra; metida aquí, la pantalla entera gasta UNA
    /// cápsula en vez de dos más tres botones sueltos, que es lo que pidió
    /// Iván: *"ponerlo todo dentro de una hamburguesa… y así se ahorra
    /// espacio"*.
    ///
    /// Las del culto —también la hoja en PDF— se apagan cuando no hay culto delante: en el teléfono
    /// eso es la lista —donde `seleccionId` puede seguir apuntando al último
    /// abierto, y actuar sobre él sería actuar a ciegas— y en iPad es la
    /// columna derecha vacía. "Nuevo" nunca se apaga, que es lo que hay que
    /// poder hacer justo cuando no hay ninguno.
    private var menuAcciones: some View {
        Menu {
            Button {
                if let c = vm.cultoDeLaSeleccion { hoja = .lista(c) }
            } label: {
                Label(L.t("Tomar lista", "Take attendance"), systemImage: "checklist")
            }
            .disabled(servicioActivo == nil || vm.cultoDeLaSeleccion == nil)

            Button { hoja = .contar } label: {
                Label(L.t("Contar", "Count"), systemImage: "number")
            }
            .disabled(servicioActivo == nil)

            Button { hoja = .asignar } label: {
                Label(L.t("Asignar", "Assign"), systemImage: "person.2.badge.plus")
            }
            .disabled(servicioActivo == nil)

            // **El papel del culto**, con las otras acciones de la ficha: aquí
            // no hay fila de botones como en Actas, todo lo del culto vive en
            // este menú.
            Button {
                if let s = servicioActivo { hoja = .pdf(s) }
            } label: {
                Label(L.t("Hoja de culto (PDF)", "Service sheet (PDF)"), systemImage: "doc.text")
            }
            .disabled(servicioActivo == nil)

            Divider()

            Button { hoja = .nuevo } label: {
                Label(L.t("Nuevo servicio", "New service"), systemImage: "plus")
            }
        } label: {
            // **Los tres puntos y no las tres rayas.** Nació como hamburguesa
            // —`line.3.horizontal`—, que es lo que Iván pidió, pero en
            // Membresía el botón de filtros es `line.3.horizontal.decrease`:
            // el mismo dibujo con una raya más corta. Dos cápsulas casi
            // iguales en la misma app, una que filtra y otra que actúa. El
            // `ellipsis` es además el "más acciones" que iOS usa en todas
            // partes, así que no hay que aprenderlo.
            Label(L.t("Acciones", "Actions"), systemImage: "ellipsis")
        }
        // **Sin `.buttonStyle(.glass)`: en una barra la cápsula la pone el
        // sistema.** Es la misma regla que ya obligaba a dejar el segmentado
        // como `Picker` en el `toolbar` —"glass dentro de glass es lo que Apple
        // desaconseja"—, escrita para los segmentados y nunca aplicada a los
        // botones. Lo cazó Iván en una captura, rodeando dos cápsulas donde
        // debía haber una.
        //
        // Comprobado quitándolo en una copia: sin él el símbolo queda dentro de
        // la cápsula del sistema, y con él aparece un segundo anillo dentro del
        // primero. También explica el "bulto gris más grande que el botón" al
        // pulsar, que estaba anotado como rareza de iOS 26: era la cápsula del
        // sistema asomando por detrás de la nuestra.
        //
        // El `.tint` SÍ se queda: es lo que colorea el símbolo.
        .tint(Paleta.brand)
    }

    /// El culto sobre el que actúa el menú: el que se está viendo. En el
    /// teléfono es el que se empujó; en iPad, el de la columna derecha.
    private var servicioActivo: Servicio? { compacto ? abierto : vm.seleccion }

    // MARK: - Lo capturado en la ficha del culto

    /// Una tarjeta con título, o nada si no hay qué enseñar.
    @ViewBuilder
    private func tarjeta(_ titulo: String, si hay: Bool,
                         @ViewBuilder _ contenido: () -> some View) -> some View {
        if hay {
            Tarjeta {
                VStack(alignment: .leading, spacing: 10) {
                    TituloSeccion(texto: titulo)
                    contenido()
                }
            }
        }
    }

    /// Un renglón de "etiqueta: valor" de los de la ficha.
    @ViewBuilder
    private func renglon(_ etiqueta: String, _ valor: String) -> some View {
        if !valor.isEmpty {
            HStack(alignment: .top, spacing: 12) {
                Text(etiqueta)
                    .font(.subheadline).foregroundStyle(.secondary)
                    .frame(width: 100, alignment: .leading)
                Text(valor).font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
        }
    }

    @ViewBuilder
    private func mensaje(_ s: Servicio) -> some View {
        tarjeta(L.t("MENSAJE", "MESSAGE"),
                si: !(s.tituloMensaje + s.textoBiblico + s.resumenMensaje).isEmpty) {
            renglon(L.t("Título", "Title"), s.tituloMensaje)
            renglon(L.t("Texto", "Passage"), s.textoBiblico)
            renglon(L.t("Resumen", "Summary"), s.resumenMensaje)
        }
    }

    @ViewBuilder
    private func escuela(_ s: Servicio) -> some View {
        tarjeta(L.t("ESCUELA BÍBLICA", "BIBLE SCHOOL"),
                si: !(s.temaEscuela + s.maestroEscuela).isEmpty) {
            renglon(L.t("Tema", "Topic"), s.temaEscuela)
            renglon(L.t("Maestro(a)", "Teacher"), s.maestroEscuela)
        }
    }

    @ViewBuilder
    private func eventos(_ s: Servicio) -> some View {
        tarjeta(L.t("EVENTOS ESPECIALES", "SPECIAL EVENTS"), si: !s.eventos.isEmpty) {
            Text(s.eventos).font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private func participaciones(_ s: Servicio) -> some View {
        tarjeta(L.t("CANCIONES Y PARTICIPACIONES", "SONGS & PARTICIPATIONS"),
                si: !s.participaciones.isEmpty) {
            ForEach(s.participaciones, id: \.self) { p in
                HStack(alignment: .top, spacing: 8) {
                    Text("·").foregroundStyle(.secondary)
                    Text(p).font(.subheadline)
                    Spacer(minLength: 0)
                }
            }
        }
    }

    @ViewBuilder
    private func visitantes(_ s: Servicio) -> some View {
        tarjeta(L.t("VISITANTES", "VISITORS"), si: !s.visitantes.isEmpty) {
            ForEach(s.visitantes) { v in
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text(v.nombre).font(.subheadline)
                        // Quien viene por primera vez es a quien hay que
                        // visitar esta semana: es el dato que justifica
                        // apuntar visitantes.
                        if v.primeraVisita {
                            Pill(texto: L.t("Primera visita", "First visit"), color: Paleta.brand)
                        }
                    }
                    let contacto = [v.telefono, v.correo].compactMap { $0 }
                        .filter { !$0.isEmpty }.joined(separator: " · ")
                    if !contacto.isEmpty {
                        Text(contacto).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    /// **El conteo por grupo, que no es la lista.** La lista de miembros da la
    /// asistencia nominal; esto es el conteo de cabezas para el culto donde no
    /// se pasa lista. Se enseñan los dos porque responden a preguntas
    /// distintas, y por eso el formulario avisa de cuál usar.
    @ViewBuilder
    private func conteo(_ s: Servicio) -> some View {
        let total = s.ninos + s.jovenes + s.adultos
        tarjeta(L.t("CONTEO POR GRUPO", "HEADCOUNT BY GROUP"), si: total > 0) {
            HStack(spacing: 0) {
                grupoContado(L.t("Niños", "Children"), s.ninos)
                grupoContado(L.t("Jóvenes", "Youth"), s.jovenes)
                grupoContado(L.t("Adultos", "Adults"), s.adultos)
                grupoContado(L.t("Total", "Total"), total, destacado: true)
            }
        }
    }

    private func grupoContado(_ etiqueta: String, _ n: Int,
                              destacado: Bool = false) -> some View {
        VStack(spacing: 2) {
            Text("\(n)")
                .font(.title3.weight(.semibold)).monospacedDigit()
                .foregroundStyle(destacado ? Paleta.brand : .primary)
            Text(etiqueta).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func abrir(_ s: Servicio) {
        vm.seleccionId = s.id
        abierto = s
    }
}

// MARK: - Sheet: Nuevo servicio

private struct NuevoServicioSheet: View {
    let proximoId: String
    let onGuardar: (Servicio) -> Void
    @Environment(\.dismiss) private var dismiss

    // SERVICE INFORMATION
    /// La CLAVE del tipo de culto, no su etiqueta: es lo que se guarda y lo
    /// que decide qué puestos lleva. Con la etiqueta traducida, en inglés no
    /// acertaba ninguna rama.
    @State private var tipoClave = "dominical"
    @State private var fecha = Date()
    @State private var horaStr = "10:00"
    @State private var lidero = ""
    @State private var predico = ""
    @State private var cancionItems: [(id: UUID, texto: String)] = []
    @State private var nuevaCancion = ""

    // ATTENDANCE
    @State private var presenciaMap: [String: Bool] = [:]
    @State private var busquedaMiembro = ""
    @State private var ninos = 0
    @State private var jovenes = 0
    @State private var adultos = 0

    // VISITORS
    @State private var visitanteItems: [(id: UUID, nombre: String)] = []
    @State private var nuevoVisitante = ""

    // PASSAGE
    @State private var tituloMensaje = ""
    @State private var textoBiblico = ""
    @State private var resumenMensaje = ""

    // BIBLE SCHOOL
    @State private var temaEscuela = ""
    @State private var maestroEscuela = ""

    // SPECIAL EVENTS
    @State private var eventosEspeciales = ""

    /// **El padrón de verdad.** Aquí había doce nombres escritos a mano, y
    /// pasar lista —que es para lo que existe esta pantalla— se hacía sobre
    /// personas inventadas mientras el padrón llevaba tiempo enchufado. Ver
    /// `padronParaSelector`.
    @State private var padron: [PersonaDelPadron] = []

    private let tipos = [
        L.t("Culto dominical",   "Sunday service"),
        L.t("Culto matutino",    "Morning service"),
        L.t("Culto vespertino",  "Evening service"),
        L.t("Reunión de oración","Prayer meeting"),
        L.t("Santa cena",        "Lord's Supper"),
        L.t("Especial",          "Special"),
    ]

    private var miembrosFiltrados: [String] {
        let nombres = padron.map(\.nombre)
        return busquedaMiembro.isEmpty ? nombres
            : nombres.filter { $0.localizedCaseInsensitiveContains(busquedaMiembro) }
    }
    private var presentesCount: Int { presenciaMap.values.filter { $0 }.count }
    private var ausentesCount: Int  { presenciaMap.count - presentesCount }
    private var headcountTotal: Int { ninos + jovenes + adultos }

    var body: some View {
        NavigationStack {
            Form {
                seccionServicio
                seccionAsistencia
                seccionVisitantes
                seccionMensaje
                seccionEscuela
                seccionEventos
            }
            .navigationTitle(L.t("Nuevo servicio", "New service"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L.t("Cancelar", "Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L.t("Guardar servicio", "Save service")) {
                        onGuardar(construir())
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(Paleta.brand)
                }
            }
            // **El padrón antes de armar la lista**, y no en `onAppear`: si se
            // cargara después, el primer dibujo saldría con cero personas y
            // "Marcar todos" no marcaría a nadie.
            .task {
                if padron.isEmpty { padron = await padronParaSelector() }
                if presenciaMap.isEmpty {
                    presenciaMap = Dictionary(uniqueKeysWithValues:
                        padron.map { ($0.nombre, false) })
                }
            }
        }
        .hojaFormulario()
    }

    // MARK: - Sections

    @ViewBuilder
    private var seccionServicio: some View {
        Section(L.t("INFORMACIÓN DEL SERVICIO", "SERVICE INFORMATION")) {
            DatePicker(L.t("Fecha", "Date"), selection: $fecha, displayedComponents: .date)
            Picker(L.t("Tipo de servicio", "Service type"), selection: $tipoClave) {
                ForEach(Cultos.tipos, id: \.self) { Text(Cultos.etiqueta($0)).tag($0) }
            }
            HStack {
                Text(L.t("Hora", "Time"))
                Spacer()
                TextField("10:00", text: $horaStr)
                    .multilineTextAlignment(.trailing)
                    .keyboardType(.numbersAndPunctuation)
                    .frame(width: 70)
            }
            TextField(L.t("Lideró el servicio · opcional", "Lead the service · optional"), text: $lidero)
                    // Rótulo largo: como etiqueta a la izquierda se
                    // recortaba ("Place of issue · opti…"), así que se
                    // queda de marcador y el nombre va para VoiceOver.
                    .accessibilityLabel(L.t("Lideró el servicio · opcional", "Lead the service · optional"))
                .autocorrectionDisabled()
            TextField(L.t("Predicó · opcional", "Preached · optional"), text: $predico)
                    .accessibilityLabel(L.t("Predicó · opcional", "Preached · optional"))
                .autocorrectionDisabled()
            ForEach(cancionItems, id: \.id) { item in
                HStack(spacing: 10) {
                    Image(systemName: "music.note").font(.caption).foregroundStyle(Paleta.brand)
                    Text(item.texto)
                    Spacer()
                }
                .swipeActions { Button(role: .destructive) { cancionItems.removeAll { $0.id == item.id } }
                    label: { Label(L.t("Borrar", "Delete"), systemImage: "trash") }
                    .tint(.red) }   // el tint del TabView tapa el rojo del rol
            }
            HStack {
                TextField(L.t("Canciones y participaciones · agregar", "Add a song or participation"),
                          text: $nuevaCancion)
                    .autocorrectionDisabled()
                if !nuevaCancion.isEmpty {
                    Button(L.t("Agregar", "Add")) { cancionItems.append((UUID(), nuevaCancion)); nuevaCancion = "" }
                        .foregroundStyle(Paleta.brand).buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder
    private var seccionAsistencia: some View {
        Section {
            // Buscador + botones Mark all / Unmark all
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(L.t("Buscar por nombre...", "Search member by name..."), text: $busquedaMiembro)
                    .autocorrectionDisabled()
                if !busquedaMiembro.isEmpty {
                    Button { busquedaMiembro = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }.buttonStyle(.plain)
                }
                Spacer(minLength: 0)
                Button(L.t("Marcar todos", "Mark all")) {
                    for p in padron { presenciaMap[p.nombre] = true }
                }
                .font(.caption.weight(.medium)).foregroundStyle(Paleta.brand).buttonStyle(.plain)
                Text("·").font(.caption).foregroundStyle(.tertiary)
                Button(L.t("Desmarcar", "Unmark all")) {
                    for p in padron { presenciaMap[p.nombre] = false }
                }
                .font(.caption.weight(.medium)).foregroundStyle(.secondary).buttonStyle(.plain)
            }
            // Contadores
            HStack(spacing: 20) {
                Label(L.t("Padrón: \(padron.count)", "Roster: \(padron.count)"),
                      systemImage: "person.2")
                    .font(.caption).foregroundStyle(.secondary)
                Label("\(presentesCount) \(L.t("presentes", "present"))",
                      systemImage: "checkmark.circle.fill")
                    .font(.caption.weight(.medium)).foregroundStyle(Paleta.brand)
                Label("\(ausentesCount) \(L.t("ausentes", "absent"))",
                      systemImage: "minus.circle")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
            }
            // Lista de miembros con Toggle
            ForEach(miembrosFiltrados, id: \.self) { nombre in
                Toggle(isOn: Binding(
                    get: { presenciaMap[nombre] ?? false },
                    set: { presenciaMap[nombre] = $0 }
                )) { Text(nombre) }
                .tint(Paleta.brand)
            }
        } header: {
            Text(L.t("ASISTENCIA", "ATTENDANCE"))
        }

        Section {
            Stepper(value: $ninos, in: 0...999) {
                HStack { Text(L.t("Niños", "Children")); Spacer()
                    Text("\(ninos)").foregroundStyle(ninos > 0 ? Paleta.brand : .secondary).monospacedDigit() }
            }
            Stepper(value: $jovenes, in: 0...999) {
                HStack { Text(L.t("Jóvenes", "Youth")); Spacer()
                    Text("\(jovenes)").foregroundStyle(jovenes > 0 ? Paleta.brand : .secondary).monospacedDigit() }
            }
            Stepper(value: $adultos, in: 0...999) {
                HStack { Text(L.t("Adultos", "Adults")); Spacer()
                    Text("\(adultos)").foregroundStyle(adultos > 0 ? Paleta.brand : .secondary).monospacedDigit() }
            }
        } header: {
            HStack {
                Text(L.t("CONTEO POR GRUPO", "HEADCOUNT BY GROUP"))
                Spacer()
                if headcountTotal > 0 {
                    Text(L.t("Total: \(headcountTotal)", "Total: \(headcountTotal)"))
                        .foregroundStyle(Paleta.brand).monospacedDigit()
                }
            }
        } footer: {
            Text(L.t("Usa este conteo si el total no proviene de la lista de miembros.",
                     "Use this count if the total doesn't come from the member list above."))
        }
    }

    @ViewBuilder
    private var seccionVisitantes: some View {
        Section(L.t("VISITANTES", "VISITORS")) {
            ForEach(visitanteItems, id: \.id) { item in
                Text(item.nombre)
                    .swipeActions { Button(role: .destructive) { visitanteItems.removeAll { $0.id == item.id } }
                        label: { Label(L.t("Borrar", "Delete"), systemImage: "trash") }
                        .tint(.red) }
            }
            HStack {
                TextField(L.t("+ Agregar visitante", "+ Add visitor"), text: $nuevoVisitante)
                    .autocorrectionDisabled()
                if !nuevoVisitante.isEmpty {
                    Button(L.t("Agregar", "Add")) { visitanteItems.append((UUID(), nuevoVisitante)); nuevoVisitante = "" }
                        .foregroundStyle(Paleta.brand).buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder
    private var seccionMensaje: some View {
        Section(L.t("MENSAJE", "MESSAGE")) {
            TextField(L.t("Título del mensaje · opcional", "Message title · optional"), text: $tituloMensaje)
                    // Rótulo largo: como etiqueta a la izquierda se
                    // recortaba ("Place of issue · opti…"), así que se
                    // queda de marcador y el nombre va para VoiceOver.
                    .accessibilityLabel(L.t("Título del mensaje · opcional", "Message title · optional"))
                .autocorrectionDisabled()
            TextField(L.t("Texto bíblico principal · p. ej. Salmos 121:1-8",
                          "Main Bible text · e.g. Psalm 121:1-8"),
                      text: $textoBiblico)
                .autocorrectionDisabled()
            TextField(L.t("Resumen breve del mensaje · opcional",
                          "Brief summary of this message · optional"),
                      text: $resumenMensaje, axis: .vertical)
                .lineLimit(2...5)
                .autocorrectionDisabled()
                // Rótulo para VoiceOver: el marcador se va en cuanto hay texto.
                .accessibilityLabel(L.t("Resumen breve del mensaje · opcional", "Brief summary of this message · optional"))
                // Rótulo para VoiceOver: el marcador se va en cuanto hay texto.
                .accessibilityLabel(L.t("Texto bíblico principal · p. ej. Salmos 121:1-8", "Main Bible text · e.g. Psalm 121:1-8"))
        }
    }

    @ViewBuilder
    private var seccionEscuela: some View {
        Section(L.t("ESCUELA BÍBLICA", "BIBLE SCHOOL")) {
            TextField(L.t("Tema enseñado · opcional", "Topic taught · optional"), text: $temaEscuela)
                    // Rótulo largo: como etiqueta a la izquierda se
                    // recortaba ("Place of issue · opti…"), así que se
                    // queda de marcador y el nombre va para VoiceOver.
                    .accessibilityLabel(L.t("Tema enseñado · opcional", "Topic taught · optional"))
                .autocorrectionDisabled()
            TextField(L.t("Maestro(a) · opcional", "Class teacher · optional"), text: $maestroEscuela)
                    // Rótulo largo: como etiqueta a la izquierda se
                    // recortaba ("Place of issue · opti…"), así que se
                    // queda de marcador y el nombre va para VoiceOver.
                    .accessibilityLabel(L.t("Maestro(a) · opcional", "Class teacher · optional"))
                .autocorrectionDisabled()
        }
    }

    @ViewBuilder
    private var seccionEventos: some View {
        Section(L.t("EVENTOS ESPECIALES", "SPECIAL EVENTS")) {
            TextField(
                L.t("Comuniones, bautismos, dedicaciones u otros eventos especiales...",
                    "Communions, baptisms, child dedications, or other special events..."),
                text: $eventosEspeciales, axis: .vertical)
                .lineLimit(2...5)
                .autocorrectionDisabled()
        }
    }

    // MARK: - Build Servicio

    private func construir() -> Servicio {
        var srv = Servicio(id: proximoId)
        srv.fecha = Fechas.claveDia(fecha)
        srv.tipo = tipoClave
        srv.dirige = lidero
        srv.predica = predico
        srv.participaciones = cancionItems.map(\.texto)
        srv.tituloMensaje = tituloMensaje
        srv.textoBiblico = textoBiblico
        srv.resumenMensaje = resumenMensaje
        srv.temaEscuela = temaEscuela
        srv.maestroEscuela = maestroEscuela
        srv.eventos = eventosEspeciales
        srv.visitantes = visitanteItems.map { VisitanteServicio(nombre: $0.nombre) }
        srv.ninos = ninos
        srv.jovenes = jovenes
        srv.adultos = adultos
        srv.puestos = puestosDefault()
        srv.orden = ordenDefault()
        if headcountTotal > 0 {
            srv.historial = [AsistenciaServicio(id: srv.id, fecha: Fechas.diaLegible(srv.fecha),
                                                presentes: headcountTotal, total: headcountTotal)]
        }
        return srv
    }

    /// Los puestos que suele llevar cada tipo de culto. **Claves, no
    /// etiquetas**: antes se comparaba `tipo` contra el nombre traducido del
    /// culto, así que en inglés no acertaba ninguna rama y todos los cultos
    /// salían con el roster de "por defecto".
    private func puestosDefault() -> [PuestoServicio] {
        let claves: [String]
        switch tipoClave {
        case "dominical", "evangelistico", "especial":
            claves = ["predicacion", "alabanza", "ujieres", "ofrenda", "sonido"]
        case "oracion":
            claves = ["oracion"]
        case "estudio":
            claves = ["predicacion"]
        default:
            claves = ["predicacion", "alabanza"]
        }
        return claves.map { PuestoServicio(id: UUID().uuidString, puesto: $0, nombre: "", miembroId: nil) }
    }

    private func ordenDefault() -> [PuntoOrden] {
        [PuntoOrden(id: UUID().uuidString, posicion: 0, hora: horaStr,
                    titulo: L.t("Bienvenida y oración", "Welcome and prayer"), encargado: "")]
    }
}

// MARK: - Sheet: Asignar roster

private struct AsignarRosterSheet: View {
    let servicio: Servicio
    let onGuardar: ([String: String]) -> Void

    @State private var personas: [String: String] = [:]
    @Environment(\.dismiss) private var dismiss

    init(servicio: Servicio, onGuardar: @escaping ([String: String]) -> Void) {
        self.servicio = servicio
        self.onGuardar = onGuardar
        _personas = State(initialValue: Dictionary(
            servicio.puestos.map { ($0.id, $0.nombre) }, uniquingKeysWith: { a, _ in a }))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 10) {
                        Image(systemName: "calendar").foregroundStyle(Paleta.brand)
                        Text("\(servicio.fechaLegible) · \(servicio.titulo)")
                            .font(.subheadline)
                    }
                }
                Section(L.t("PADRÓN", "ROSTER")) {
                    ForEach(servicio.puestos) { item in
                        HStack(spacing: 12) {
                            Text(item.etiqueta)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .frame(minWidth: 100, alignment: .leading)
                            TextField(L.t("Nombre o equipo", "Name or team"),
                                      text: Binding(
                                        get: { personas[item.id] ?? "" },
                                        set: { personas[item.id] = $0 }
                                      ))
                            .font(.subheadline)
                            .autocorrectionDisabled()
                        }
                    }
                }
                Section {
                    Text(L.t("Deja el campo vacío para dejar el rol sin asignar.",
                             "Leave empty to keep the role unassigned."))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .navigationTitle(L.t("Asignar roster", "Assign roster"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L.t("Cancelar", "Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L.t("Guardar", "Save")) {
                        onGuardar(personas)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .buttonStyle(.glassProminent)
                    .tint(Paleta.brand)
                }
            }
        }
        .hojaFormulario()
    }
}

// MARK: - Sheet: Tomar asistencia

private struct TomarAsistenciaSheet: View {
    let servicio: Servicio
    let onGuardar: (Int, Int, String) -> Void

    @State private var presentes: Int
    @State private var total: Int
    @Environment(\.dismiss) private var dismiss

    private static let fmtFecha: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = L.t("d MMM", "MMM d"); f.locale = L.locale; return f
    }()

    init(servicio: Servicio, onGuardar: @escaping (Int, Int, String) -> Void) {
        self.servicio = servicio
        self.onGuardar = onGuardar
        let ultimo = servicio.historial.last
        _presentes = State(initialValue: ultimo?.presentes ?? 0)
        _total     = State(initialValue: ultimo?.total ?? 140)
    }

    private var pct: Double { total > 0 ? Double(presentes) / Double(total) : 0 }
    private var pctColor: Color { pct >= 0.85 ? Paleta.brand : (pct >= 0.65 ? Paleta.aviso : Paleta.negativo) }

    /// Se enciende al intentar guardar, no al abrir.
    @State private var mostrarFaltan = false
    /// **Cero no es un dato válido aquí, y es una decisión, no un descuido.**
    /// Se planteó lo contrario —que un culto suspendido o sin nadie también es
    /// información que la iglesia querría guardar— y Iván lo zanjó: "en un servicio
    /// actual siempre hay miembros". Así que el bloqueo se queda; lo que faltaba era
    /// DECIR por qué, en vez de dejar un botón gris sin explicación.
    private var faltan: [String] {
        presentes == 0 ? [L.t("contar a los presentes", "counting who is present")] : []
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 28) {

                    // Encabezado del servicio
                    VStack(spacing: 4) {
                        Text(servicio.titulo).font(.headline)
                        Text(servicio.fechaLegible)
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    .padding(.top, 8)

                    // Contador grande de presentes
                    VStack(spacing: 8) {
                        Text(L.t("PRESENTES", "PRESENT"))
                            .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        Text("\(presentes)")
                            .font(.system(size: 88, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(pctColor)
                            .contentTransition(.numericText())
                            .animation(.spring(duration: 0.25), value: presentes)

                        // Barra de porcentaje
                        GeometryReader { g in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color(.tertiarySystemFill)).frame(height: 8)
                                Capsule().fill(pctColor)
                                    .frame(width: g.size.width * CGFloat(pct), height: 8)
                                    .animation(.spring(duration: 0.3), value: pct)
                            }
                        }
                        .frame(height: 8)
                        .padding(.horizontal, Esp.tarjeta)

                        Text("\(Int(pct * 100))% \(L.t("de", "of")) \(total) \(L.t("en roster", "in roster"))")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }

                    // Botones +/−
                    HStack(spacing: 32) {
                        botonConteo(icono: "minus", accion: { if presentes > 0 { presentes -= 1 } })
                        botonConteo(icono: "plus",  accion: { presentes += 1 })
                    }

                    Divider()

                    // Total en roster
                    Tarjeta {
                        HStack {
                            Text(L.t("Total en roster", "Total in roster"))
                                .font(.subheadline).foregroundStyle(.secondary)
                            Spacer()
                            HStack(spacing: 12) {
                                Button { if total > 1 { total -= 1 } } label: {
                                    Image(systemName: "minus.circle").font(.title3).foregroundStyle(Paleta.brand)
                                }
                                Text("\(total)")
                                    .font(.subheadline.weight(.semibold)).monospacedDigit()
                                    .frame(minWidth: 36)
                                Button { total += 1 } label: {
                                    Image(systemName: "plus.circle").font(.title3).foregroundStyle(Paleta.brand)
                                }
                            }
                        }
                    }

                    // Historial reciente
                    if !servicio.historial.isEmpty {
                        Tarjeta {
                            VStack(alignment: .leading, spacing: 0) {
                                TituloSeccion(texto: L.t("ÚLTIMAS ENTRADAS", "RECENT ENTRIES"))
                                    .padding(.bottom, 10)
                                ForEach(servicio.historial.suffix(4).reversed()) { a in
                                    HStack {
                                        Text(a.fecha).font(.subheadline).foregroundStyle(.secondary)
                                        Spacer()
                                        Text("\(a.presentes)")
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(Paleta.brand)
                                            .monospacedDigit()
                                        Text("/ \(a.total)").font(.caption).foregroundStyle(.secondary)
                                    }
                                    .padding(.vertical, 7)
                                    if a.id != servicio.historial.first?.id { Divider() }
                                }
                            }
                        }
                    }
                }
                .padding(Esp.panel)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle(L.t("Tomar asistencia", "Take attendance"))
            .navigationBarTitleDisplayMode(.inline)
            .avisoDeFaltantes(faltan, visible: mostrarFaltan)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L.t("Cancelar", "Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L.t("Registrar", "Record")) {
                        guard faltan.isEmpty else {
                            withAnimation(.snappy) { mostrarFaltan = true }; return
                        }
                        let fecha = Self.fmtFecha.string(from: Date())
                        onGuardar(presentes, total, fecha)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(Paleta.brand)
                }
            }
        }
        .hojaFormulario()
    }

    /// **Cristal, no un círculo verde con halo.** Era un botón `.plain` con el
    /// círculo pintado a mano: relleno `Paleta.brand`, símbolo en blanco y una
    /// sombra del propio verde haciendo de resplandor. El halo de color es
    /// idioma de botón flotante de web, y el relleno de marca con contenido
    /// blanco es justo lo que se quitó del resto de la app por contraste.
    ///
    /// `.glassProminent` con `.buttonBorderShape(.circle)` da el círculo y el
    /// relleno teñido sin dibujar nada, y encima refracta la hoja que hay
    /// debajo. Se conservan los 64 pt: es un botón que se aporrea para contar
    /// gente, y el tamaño del blanco de toque es la razón de que sea grande.
    ///
    /// **Medido en el iPad FÍSICO el 16-sep-2026**, que es lo que pedía el
    /// encargo —"que el contraste del símbolo no quede peor que hoy"—:
    /// **2.35:1 antes** (círculo verde sólido) y **2.30:1 ahora**. Los rellenos
    /// salen (95,188,120) y (96,190,121): indistinguibles. El cristal no aclara
    /// el verde, que era el riesgo.
    ///
    /// **Pero los dos están por debajo del 3:1** que pide un símbolo de este
    /// tamaño, así que el botón ya estaba mal ANTES y este cambio ni lo causa
    /// ni lo arregla. Es la misma familia que las píldoras de estado a 2.96:1:
    /// sale del verde de marca con contenido blanco, o sea de la paleta.
    /// Decisión pendiente de Iván; no se decide en mitad de una pasada.
    private func botonConteo(icono: String, accion: @escaping () -> Void) -> some View {
        Button(action: accion) {
            Image(systemName: icono)
                .font(.title.weight(.semibold))
                // **`Paleta.sobreRelleno`, no el blanco que elige el sistema.**
                // Medido: el blanco sobre el verde claro del modo oscuro daba
                // 2.30:1 y el mínimo de un símbolo así es 3:1. Ver la nota de
                // `Paleta.sobreRelleno`.
                .foregroundStyle(Paleta.sobreRelleno)
                .frame(width: 64, height: 64)
        }
        .buttonStyle(.glassProminent)
        .buttonBorderShape(.circle)
        .tint(Paleta.brand)
    }
}

// MARK: - Sheet: Tomar lista

/// **La lista del culto, con las familias plegadas.**
///
/// Una fila por familia —"Hernández Ríos · 3"— con su casilla: la familia
/// llega junta y se marca de un toque. Desplegando, cada uno con la suya, para
/// el domingo en que el mayor se quedó en casa. Quien no tiene parentescos
/// sale como familia de uno y se ve igual que los demás: la lista no tiene que
/// distinguir dos casos.
///
/// Lo que se guarda es una fila por PERSONA, aunque se marque por familia. La
/// racha, la última visita y el aviso de ausencias son de cada uno.
struct ListaAsistenciaSheet: View {
    @State private var vm: ListaAsistenciaViewModel
    let onGuardado: (Int, Int, String) -> Void

    @Environment(\.dismiss) private var dismiss

    init(culto: CultoConLista, onGuardado: @escaping (Int, Int, String) -> Void) {
        _vm = State(initialValue: ListaAsistenciaViewModel(culto: culto))
        self.onGuardado = onGuardado
    }

    private var pctColor: Color {
        vm.pct >= 0.85 ? Paleta.brand : (vm.pct >= 0.65 ? Paleta.aviso : Paleta.negativo)
    }

    var body: some View {
        NavigationStack {
            Group {
                if vm.cargando {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if vm.familias.isEmpty {
                    ContentUnavailableView(L.t("El padrón está vacío", "The roster is empty"),
                                           systemImage: "person.2.slash",
                                           description: Text(L.t("Da de alta a alguien en Membresía para poder tomar lista.",
                                                                 "Add someone in Membership to take attendance.")))
                } else {
                    lista
                }
            }
            .safeAreaBar(edge: .top, spacing: 0) { contador }
            .navigationTitle(Cultos.etiqueta(vm.culto.tipo))
            .navigationSubtitle(Fechas.diaLegible(vm.culto.fecha))
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $vm.busqueda,
                        prompt: Text(L.t("Buscar por nombre", "Search by name")))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L.t("Cancelar", "Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L.t("Guardar", "Save")) {
                        let (p, t) = (vm.presentes, vm.total)
                        Task { await vm.guardar() }
                        onGuardado(p, t, Fechas.diaLegible(vm.culto.fecha))
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .buttonStyle(.glassProminent)
                    .tint(Paleta.brand)
                }
            }
            .task { await vm.cargar() }
        }
    }

    /// Cuántos van, sin tener que contar filas. La lista corre por debajo y
    /// esto va en su propia cápsula de cristal: ver la nota de abajo.
    private var contador: some View {
        VStack(spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(vm.presentes)")
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(pctColor)
                    .contentTransition(.numericText())
                Text(L.t("de \(vm.total) en el padrón", "of \(vm.total) on the roster"))
                    .font(.subheadline).foregroundStyle(.secondary)
                Spacer()
                Text("\(Int(vm.pct * 100))%")
                    .font(.title3.weight(.semibold)).monospacedDigit()
                    .foregroundStyle(pctColor)
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color(.tertiarySystemFill)).frame(height: 6)
                    Capsule().fill(pctColor)
                        .frame(width: g.size.width * CGFloat(vm.pct), height: 6)
                }
            }
            .frame(height: 6)
            .animation(.spring(duration: 0.3), value: vm.pct)
        }
        .padding(.horizontal, Esp.pantalla).padding(.vertical, Esp.chip)
        // **Cristal propio, por la regla del 16-sep.** `safeAreaBar` no pinta
        // nada: reserva sitio y marca el borde bajo el que desvanecer, pero la
        // superficie la trae el contenido. Esto es texto pelado —sin cápsulas
        // que traigan su cristal—, así que se pintaba directamente sobre las
        // filas que se desvanecen y los dos textos se peleaban.
        //
        // El §0.-4 dio esto por bueno —"comprobado que aguanta"— pero con los
        // datos de muestra de entonces NO HABÍA NADA QUE DESPLAZAR. Con la
        // lista desbordando, no aguanta: es el mismo fallo que se vio en los
        // pies de Membresía y Aportantes.
        .glassEffect(.regular, in: .rect(cornerRadius: Esp.radioFila))
        .padding(.horizontal, Esp.chip).padding(.vertical, 6)
    }

    private var lista: some View {
        List {
            ForEach(vm.familiasVisibles) { f in
                Section {
                    filaFamilia(f)
                    // Una familia de uno no despliega nada: su fila ES la
                    // persona, y su casilla la marca.
                    if vm.desplegadas.contains(f.id) {
                        ForEach(f.integrantes) { m in filaPersona(m) }
                    }
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        // Sus filas son tarjetas en los dos aparatos: la hoja de asistencia se
        // marca igual en el teléfono que en el iPad.
        .background(Paleta.sueloLista(columna: false))
        .scrollEdgeEffectStyle(.soft, for: .all)
    }

    @ViewBuilder
    private func filaFamilia(_ f: Familia) -> some View {
        let marcados = vm.presentesDe(f)
        let todos = marcados == f.integrantes.count
        HStack(spacing: 12) {
            Button { withAnimation(.snappy(duration: 0.2)) { vm.alternarFamilia(f) } } label: {
                Image(systemName: todos ? "checkmark.circle.fill"
                                        : (marcados > 0 ? "circle.badge.minus" : "circle"))
                    .font(.title2)
                    .foregroundStyle(todos ? Paleta.brand : (marcados > 0 ? Paleta.aviso : .secondary))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(f.titulo)

            VStack(alignment: .leading, spacing: 2) {
                Text(f.titulo).font(.subheadline.weight(.medium)).lineLimit(1)
                if !f.esIndividual {
                    Text(marcados == 0
                         ? L.t("Nadie marcado", "None marked")
                         : L.t("\(marcados) de \(f.integrantes.count)", "\(marcados) of \(f.integrantes.count)"))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 6)

            if !f.esIndividual {
                Button {
                    withAnimation(.snappy(duration: 0.2)) {
                        if vm.desplegadas.contains(f.id) { vm.desplegadas.remove(f.id) }
                        else { vm.desplegadas.insert(f.id) }
                    }
                } label: {
                    Image(systemName: vm.desplegadas.contains(f.id) ? "chevron.up" : "chevron.down")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L.t("Ver a cada uno", "Show each person"))
            }
        }
        .padding(.vertical, 8)
        .filaDeLista(seleccionada: false, columna: false)
    }

    private func filaPersona(_ m: Miembro) -> some View {
        let presente = vm.estaPresente(m.id)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Button { withAnimation(.snappy(duration: 0.2)) { vm.alternar(m.id) } } label: {
                    Image(systemName: presente ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(presente ? Paleta.brand : .secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(m.nombre)
                Text(m.nombre).font(.subheadline).lineLimit(1)
                Spacer(minLength: 6)
            }
            // La razón solo tiene sentido para quien no vino, y por eso no se
            // dibuja para quien sí.
            if !presente {
                HStack(spacing: 8) {
                    Menu {
                        Button { vm.ponerRazon(m.id, "") } label: {
                            Text(L.t("Sin razón", "No reason"))
                        }
                        Divider()
                        ForEach(AsistenciaFila.razones, id: \.self) { r in
                            Button { vm.ponerRazon(m.id, r) } label: {
                                Text(AsistenciaFila.etiquetaRazon(r))
                            }
                        }
                    } label: {
                        let r = vm.marcas[m.id]?.razon ?? ""
                        HStack(spacing: 4) {
                            Text(r.isEmpty ? L.t("¿Por qué faltó?", "Why absent?")
                                           : AsistenciaFila.etiquetaRazon(r))
                            Image(systemName: "chevron.down").font(.caption2)
                        }
                        .font(.caption.weight(.medium))
                    }
                    .buttonStyle(.glass)
                    .tint((vm.marcas[m.id]?.razon.isEmpty ?? true) ? nil : Paleta.brand)

                    Button { vm.alternarSeguimiento(m.id) } label: {
                        Label(L.t("Seguimiento", "Follow-up"), systemImage: "flag")
                            .font(.caption.weight(.medium))
                    }
                    .buttonStyle(.glass)
                    .tint(vm.marcas[m.id]?.seguimiento == true ? Paleta.aviso : nil)
                    Spacer(minLength: 0)
                }
                .padding(.leading, 34)
            }
        }
        .padding(.vertical, 6)
        .filaDeLista(seleccionada: false, columna: false)
    }
}

// MARK: - iPad · handoff 9 (4p)

/// Las cápsulas de la lista del iPad; solo las que tienen algo.
private enum FiltroServicio: Hashable, CaseIterable {
    case todos, sinRol, parcial

    var etiqueta: String {
        switch self {
        case .todos:   return L.t("Todos", "All")
        case .sinRol:  return L.t("Sin rol", "No roster")
        case .parcial: return L.t("Rol parcial", "Partial roster")
        }
    }

    func incluye(_ s: Servicio) -> Bool {
        switch self {
        case .todos:   return true
        case .sinRol:  return s.estadoRoster == .sinAsignar
        case .parcial: return s.estadoRoster == .parcial
        }
    }
}

/// Un puesto como se enseña en la ficha. Un culto sin rol enseña los siete
/// habituales sin que existan todavía: `puestoId` nil.
struct PuestoVisible: Identifiable, Hashable {
    let puestoId: String?
    let clave: String
    let nombre: String
    var id: String { puestoId ?? "habitual-\(clave)" }
    var asignado: Bool { !nombre.trimmingCharacters(in: .whitespaces).isEmpty }
}

extension ServiciosView {

    // MARK: Lista

    fileprivate var chipsIPad: some View {
        let opciones = FiltroServicio.allCases.compactMap { f -> (id: FiltroServicio, etiqueta: String, n: Int)? in
            let n = vm.lista.filter(f.incluye).count
            return f == .todos || n > 0 ? (f, f.etiqueta, n) : nil
        }
        return FilaCapsulasFiltro(opciones: opciones, elegida: $filtroIPad)
    }

    fileprivate var listaIPad: some View {
        let grupos = SecretariaIPad.porMes(vm.lista.filter(filtroIPad.incluye)) { $0.fecha }
        let selId = vm.seleccionId
        return List {
            ForEach(grupos, id: \.titulo) { g in
                Section {
                    // El mes como un renglón más y no como cabecera de
                    // sección: la cabecera fija de una lista `.plain` dejaba
                    // el título grande escondido tras las cápsulas al entrar
                    // (visto en el iPad en horizontal, 15-oct).
                    SecretariaIPad.rotuloMes(g.titulo)
                    ForEach(Array(g.items.enumerated()), id: \.element.id) { i, s in
                        let sel = s.id == selId
                        let anteriorSel = i > 0 && g.items[i - 1].id == selId
                        filaVuelo(s)
                            .contentShape(Rectangle())
                            .onTapGesture { abrir(s) }
                            .filaDePanel(primera: i == 0, ultima: i == g.items.count - 1,
                                         raya: i > 0 && !sel && !anteriorSel, seleccionada: sel)
                    }
                }
            }
        }
    }

    private func filaVuelo(_ s: Servicio) -> some View {
        let puestos = puestosVisibles(s)
        let asignados = puestos.filter(\.asignado).count
        let total = s.ninos + s.jovenes + s.adultos
        return FilaVuelo(
            grande: s.numDia,
            rotuloGrande: s.diaSemana,
            simboloArriba: "calendar",
            arriba: s.fechaLegible,
            estados: [estadoRol(s)],
            titulo: s.titulo,
            dato1: DatoFila(simbolo: "person.2",
                            texto: total > 0 ? L.plural(total, es: "persona", en: "person", enPlural: "people")
                                             : L.t("Sin conteo", "No headcount"),
                            colorTexto: total > 0 ? .etiquetaSecundariaFuerte : .secondary),
            dato2: DatoFila(simbolo: "list.bullet",
                            texto: L.t("\(asignados) de \(puestos.count) roles", "\(asignados) of \(puestos.count) roles"),
                            colorTexto: asignados == puestos.count ? Paleta.brand : Paleta.aviso)
        )
    }

    /// En naranja lo que hay que hacer: un culto sin rol lo necesita antes del
    /// domingo, no es un estado terminado.
    private func estadoRol(_ s: Servicio) -> EstadoFila {
        switch s.estadoRoster {
        case .completo:   return EstadoFila(texto: L.t("Rol completo", "Full roster"), color: Paleta.brand)
        case .parcial:    return EstadoFila(texto: L.t("Rol parcial", "Partial roster"), color: Paleta.aviso)
        case .sinAsignar: return EstadoFila(texto: L.t("Sin rol", "No roster"), color: Paleta.aviso)
        }
    }

    fileprivate func puestosVisibles(_ s: Servicio) -> [PuestoVisible] {
        s.puestos.isEmpty
            ? Puestos.habituales.map { PuestoVisible(puestoId: nil, clave: $0, nombre: $0 == "predicacion" ? s.predica : "") }
            : s.puestos.map { PuestoVisible(puestoId: $0.id, clave: $0.puesto, nombre: $0.nombre) }
    }

    // MARK: Ficha

    fileprivate func fichaIPad(_ s: Servicio) -> some View {
        let puestos = puestosVisibles(s)
        let asignados = puestos.filter(\.asignado).count
        return ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Spacer(minLength: 0)
                    ShareLink(item: textoDelRol(s)) {
                        Label(L.t("Compartir rol", "Share roster"), systemImage: "square.and.arrow.up")
                            .lineLimit(1)
                    }
                    .buttonStyle(.glass).tint(Color.primary).fixedSize()
                }
                CabeceraFichaIPad(
                    antetitulo: SecretariaIPad.fechaLarga(s.fecha).uppercased(),
                    titulo: s.titulo,
                    subtitulo: [cfg.config.nombre, cfg.config.ubicacionLegible]
                        .filter { !$0.isEmpty }.joined(separator: " · "))
                tarjetaAsistencia(s)

                HStack(alignment: .firstTextBaseline) {
                    Text(L.t("ROL DEL SERVICIO", "SERVICE ROSTER")).rotuloFicha()
                    Spacer()
                    Text(L.t("\(asignados) de \(puestos.count) asignados", "\(asignados) of \(puestos.count) assigned"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(asignados == puestos.count ? Paleta.brand : Paleta.aviso)
                }
                .padding(.horizontal, 6).padding(.top, 4)

                LazyVGrid(columns: [GridItem(.adaptive(minimum: minimoPuesto), spacing: 10)], spacing: 10) {
                    ForEach(puestos) { tarjetaPuesto($0) }
                }

                // Lo demás que se capturó del culto, como en el teléfono.
                mensaje(s)
                escuela(s)
                participaciones(s)
                visitantes(s)
                eventos(s)
                asistenciaDelMes(s)
                ordenDelCulto(s)
            }
            .padding(Esp.panel)
        }
        .background(Color(.systemGroupedBackground))
    }

    /// El total grande y una barra con niños, jóvenes y adultos.
    private func tarjetaAsistencia(_ s: Servicio) -> some View {
        let grupos: [(String, Int, Color)] = [
            (L.t("Niños", "Children"), s.ninos, Paleta.naranja),
            (L.t("Jóvenes", "Youth"), s.jovenes, Paleta.placaEsmeralda.opacity(0.7)),
            (L.t("Adultos", "Adults"), s.adultos, Paleta.brand),
        ]
        let total = s.ninos + s.jovenes + s.adultos
        return HStack(alignment: .center, spacing: 28) {
            VStack(alignment: .leading, spacing: 0) {
                Text(L.t("ASISTENCIA", "ATTENDANCE")).rotuloFicha()
                Text(total > 0 ? "\(total)" : "—")
                    .font(.system(size: 48, weight: .heavy)).monospacedDigit()
                    .foregroundStyle(total > 0 ? Paleta.brand : .secondary)
                Text(total == 1 ? L.t("persona", "person") : L.t("personas", "people"))
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            .fixedSize()
            VStack(alignment: .leading, spacing: 12) {
                if total > 0 {
                    GeometryReader { geo in
                        let visibles = grupos.filter { $0.1 > 0 }
                        let huecos = CGFloat(max(visibles.count - 1, 0)) * 2
                        HStack(spacing: 2) {
                            ForEach(visibles, id: \.0) { g in
                                Rectangle().fill(g.2)
                                    .frame(width: max(0, (geo.size.width - huecos) * CGFloat(g.1) / CGFloat(total)))
                            }
                        }
                    }
                    .frame(height: 14)
                    .clipShape(Capsule())
                } else {
                    Text(L.t("Este culto no tiene conteo por grupo.", "This service has no headcount by group."))
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                HStack(alignment: .top, spacing: 8) {
                    ForEach(grupos, id: \.0) { g in
                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 6) {
                                Circle().fill(g.2).frame(width: 8, height: 8)
                                Text(g.0).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Text("\(g.1)").font(.title3.weight(.bold)).monospacedDigit()
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
        .tarjetaFicha(horizontal: 24, vertical: 20)
        .accessibilityElement(children: .combine)
    }

    private func tarjetaPuesto(_ p: PuestoVisible) -> some View {
        Button { hoja = .puesto(p) } label: {
            HStack(spacing: 12) {
                Image(systemName: simbolo(de: p.clave))
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(p.asignado ? Paleta.brand : .secondary)
                    .frame(width: 40, height: 40)
                    .background {
                        if p.asignado {
                            Circle().fill(Paleta.brandFill)
                        } else {
                            Circle().strokeBorder(Color(.separator), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                        }
                    }
                VStack(alignment: .leading, spacing: 1) {
                    // En un renglón: «Predica-ción» se partía con guion en
                    // la tarjeta de media columna del iPad en vertical.
                    Text(Puestos.etiqueta(p.clave)).font(.body.weight(.semibold)).foregroundStyle(.primary)
                        .lineLimit(1).minimumScaleFactor(0.75)
                    Text(p.asignado ? p.nombre : L.t("Sin asignar", "Unassigned"))
                        .font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 6)
                Text(p.asignado ? L.t("Cambiar", "Change") : L.t("Asignar", "Assign"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Paleta.brand)
                    .lineLimit(1).fixedSize()
                    .padding(.horizontal, 14).frame(minHeight: 34)
                    .background(Paleta.brandFill, in: Capsule())
            }
            .padding(.vertical, 12).padding(.leading, 14).padding(.trailing, 12)
            .background(Color(.secondarySystemGroupedBackground),
                        in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func simbolo(de clave: String) -> String {
        switch clave {
        case "predicacion": return "book"
        case "alabanza":    return "music.note"
        case "ujieres":     return "person"
        case "ofrenda":     return "dollarsign.circle"
        case "sonido":      return "speaker.wave.2"
        case "ninos":       return "figure.and.child.holdinghands"
        case "oracion":     return "heart"
        default:            return "person.crop.circle"
        }
    }

    /// **El rol en texto, para mandarlo por WhatsApp** (Iván, 15-oct): el
    /// culto y su fecha, la iglesia, y cada puesto con quién lo lleva.
    private func textoDelRol(_ s: Servicio) -> String {
        var renglones = ["\(s.titulo) · \(SecretariaIPad.fechaLarga(s.fecha))"]
        if !cfg.config.nombre.isEmpty { renglones.append(cfg.config.nombre) }
        renglones.append("")
        for p in puestosVisibles(s) {
            renglones.append("\(Puestos.etiqueta(p.clave)): \(p.asignado ? p.nombre : L.t("sin asignar", "unassigned"))")
        }
        return renglones.joined(separator: "\n")
    }
}
