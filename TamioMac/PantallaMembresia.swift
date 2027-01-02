import SwiftUI
import Charts

/// **Membresía, según el handoff 9 (8g).**
///
/// Vuelve a ser una TABLA, ahora en su tarjeta: Nombre, Expediente, Estado,
/// Cargo y Asistencia. Fue tarjetas mientras el diseño las pedía; el 8g las
/// cambió por filas con cápsulas, que sí caben legibles.
///
/// Tres subpestañas —Miembros, Asistencia y Seguimiento— y encima de la tabla
/// seis totales que FILTRAN al pulsarlos, en lugar de la fila de chips.
struct PantallaMembresia: View {
    let vm: MembresiaViewModel
    @Binding var seleccion: String?
    @Binding var sub: SubMembresia

    /// **El testigo del alta no es `@State` de esta vista.** Lo dispara el ⌘N
    /// del menú Archivo, que es una escena hermana de la ventana y no alcanza el
    /// estado privado de una vista — ver `EstadoVentana.pidiendoAlta`.
    @Environment(EstadoVentana.self) private var estado
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?

    /// **Quién puede dar de alta y de baja en el padrón.** El mismo permiso que
    /// esconde el `+` en iOS: un tesorero solo entra si la iglesia le abre el
    /// padrón. Esconde botones; la barrera está en Supabase.
    private var administraPadron: Bool {
        Permisos.vigentes(sesion).administraPadron
    }

    /// La ficha que se está editando. `nil` mientras no se edite ninguna, y es
    /// aparte del alta porque la hoja es la misma pero el caso no: el alta nace
    /// vacía y la edición nace de una ficha que ya existe.
    @State private var aEditar: Miembro?

    /// La persona a la que se le va a registrar una acción de seguimiento.
    /// Aparte de `aEditar` porque son dos hojas distintas sobre la misma
    /// persona: una toca su ficha y la otra su historial pastoral.
    @State private var aSeguir: Miembro?

    /// El alta de un parentesco. Es un `Bool` y no una ficha porque la hoja se
    /// abre también sin nadie elegido: su título lo dice, como en el handoff.
    @State private var emparentando = false

    /// El total elegido de la franja, que recorta la tabla (8g).
    @State private var recorte: Recorte = .todos
    @State private var orden = [KeyPathComparator(\Miembro.nombre, order: .forward)]

    enum Recorte { case todos, activos, nuevos, inactivosBajas, ausencias, incompletos }

    enum SubMembresia: String, CaseIterable, Identifiable {
        case miembros, asistencia, seguimiento
        var id: String { rawValue }
        var titulo: String {
            switch self {
            case .miembros:    return L.t("Miembros", "Members")
            case .asistencia:  return L.t("Asistencia", "Attendance")
            case .seguimiento: return L.t("Seguimiento", "Follow-up")
            }
        }
    }

    var body: some View {
        Group {
            if sub == .miembros {
                VStack(alignment: .leading, spacing: 14) {
                    cabecera
                    listaDeMiembros
                }
                .margenPantallaMac()
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        cabecera
                        if sub == .asistencia { panelAsistencia } else { panelSeguimiento }
                    }
                    .padding(.leading, 22).padding(.trailing, 20)
                    .padding(.top, 6).padding(.bottom, 28)
                }
                .background(Color.suelo)
            }
        }
        .sheet(isPresented: Binding(
            get: { estado.pidiendoAlta },
            set: { estado.pidiendoAlta = $0 }
        )) {
            NuevoMiembro(proximoId: vm.proximoId,
                         puedeDarDeBaja: administraPadron) { nuevo in
                Task {
                    // **Guardar y LUEGO sincronizar, en ese orden.** Que salga
                    // hacia el servidor ya es por lo mismo que la captura
                    // rápida, el borrado y el alta de la agenda: en el Mac la
                    // app no se va al fondo, así que la vuelta de "volver al
                    // frente" no llega y la ficha se quedaría en la cola hasta
                    // el próximo arranque.
                    //
                    // Y se ESPERA al guardado porque lanzarlos a la vez es lo
                    // que se hizo primero y se midió roto: la vuelta salía antes
                    // de que la operación estuviera en la cola —`outbox` con
                    // `miembro | crear | intentos = 0`— y la ficha no subía.
                    await vm.agregarMiembroEsperando(nuevo)
                    await MotorSincronizacion.compartido.sincronizar()
                }
            }
        }
        .sheet(isPresented: $emparentando) {
            NuevoPariente(anfitrion: vm.items.first { $0.id == seleccion }) { id, pariente in
                Task {
                    await vm.agregarParienteEsperando(miembroId: id, pariente: pariente)
                    await MotorSincronizacion.compartido.sincronizar()
                }
            }
        }
        .sheet(item: $aSeguir) { persona in
            SeguimientoMac(miembro: persona) { id, nota in
                Task {
                    await vm.agregarSeguimientoEsperando(miembroId: id, nota: nota)
                    await MotorSincronizacion.compartido.sincronizar()
                }
            }
        }
        .sheet(item: $aEditar) { ficha in
            NuevoMiembro(proximoId: ficha.id, miembroExistente: ficha,
                         puedeDarDeBaja: administraPadron) { editada in
                Task {
                    await vm.editarMiembroEsperando(editada)
                    await MotorSincronizacion.compartido.sincronizar()
                }
            }
        }
    }

    // MARK: - Cabecera

    /// **Si no cabe en una línea, en dos, y nada se encoge** (handoff 9). A
    /// 900 pt el botón se leía «New me…»: el `HStack` apretaba los botones en
    /// vez de bajarlos. Ahora los botones y la cuenta van a su tamaño natural,
    /// y `ViewThatFits` elige entre la línea y las dos líneas.
    private var cabecera: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                selectorSub
                Spacer(minLength: 0)
                botonesAlta
            }
            VStack(alignment: .leading, spacing: 8) {
                selectorSub
                HStack(spacing: 10) {
                    Spacer(minLength: 0)
                    botonesAlta
                }
            }
        }
    }

    private var selectorSub: some View {
        Picker("", selection: $sub) {
            ForEach(SubMembresia.allCases) { Text($0.titulo).tag($0) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
    }

    // **El botón se queda aunque la orden viva en el menú.** El ⌘N del menú
    // funciona con el foco donde sea, que es para lo que está; pero una
    // pantalla de la que se puede dar de alta tiene que decirlo a la vista,
    // sin que haya que abrir un menú para descubrirlo.
    @ViewBuilder
    private var botonesAlta: some View {
        if administraPadron {
            // **"Añadir pariente" va antes que "Nuevo miembro"**, como en
            // el handoff: es la acción secundaria y queda a su izquierda.
            Button(L.t("Agregar familiar", "Add relative")) { emparentando = true }
                .fixedSize()
            Button { estado.pidiendoAlta = true } label: {
                Label(L.t("Nuevo miembro", "New member"), systemImage: "plus").etiquetaSobreRelleno()
            }
            .buttonStyle(.borderedProminent)
            .tint(Paleta.brand)
            .fixedSize()
        }
    }

    // MARK: - Los seis totales

    /// **Salen de `MembresiaResumen`, que se calcula del padrón**, y al
    /// pulsarlos recortan la tabla, como los chips de antes (8g). Inactivos y
    /// bajas van juntos: los dos son quien ya no está en el día a día.
    private var kpis: [KPIMac] {
        let r = vm.resumen
        func k(_ rotulo: String, _ n: Int, _ color: Color, _ c: Recorte) -> KPIMac {
            KPIMac(rotulo: rotulo, valor: "\(n)", color: color, elegido: recorte == c,
                   accion: { recorte = c })
        }
        return [
            k(L.t("Todos", "All"), vm.items.count, .primary, .todos),
            k(L.t("Activos", "Active"), r?.activos ?? 0, Paleta.brand, .activos),
            k(L.t("Nuevos este año", "New this year"), r?.nuevos ?? 0, .primary, .nuevos),
            k(L.t("Inactivos · bajas", "Inactive · removed"), (r?.inactivos ?? 0) + (r?.bajas ?? 0),
              .primary, .inactivosBajas),
            k(L.t("Con faltas", "With absences"), r?.ausencias ?? 0, .primary, .ausencias),
            k(L.t("Expediente incompleto", "Incomplete file"), r?.incompletos ?? 0,
              (r?.incompletos ?? 0) > 0 ? Paleta.aviso : .primary, .incompletos),
        ]
    }

    /// **Seis en fila si caben enteros; si no, 3 × 2**, sin cortar rótulos.
    private var franja: some View {
        ViewThatFits(in: .horizontal) {
            FranjaKPIMac(kpis: kpis, enteros: true)
            VStack(spacing: 10) {
                FranjaKPIMac(kpis: Array(kpis.prefix(3)))
                FranjaKPIMac(kpis: Array(kpis.suffix(3)))
            }
        }
    }

    // MARK: - Miembros

    private var filas: [Miembro] {
        let año = Calendar.current.component(.year, from: Date())
        return vm.itemsFiltrados.filter { m in
            switch recorte {
            case .todos:          return true
            case .activos:        return !m.estado.esBaja && m.estado.registro == .activo
            case .nuevos:         return m.añoIngreso == año
            case .inactivosBajas: return m.estado.esBaja || m.estado.registro == .inactivo
            case .ausencias:      return !m.estado.esBaja && m.tieneAusencias
            case .incompletos:    return !m.expedienteCompleto
            }
        }
        .sorted(using: orden)
    }

    @ViewBuilder
    private var listaDeMiembros: some View {
        if vm.cargado && vm.items.isEmpty {
            ScrollView { padronVacio }
        } else {
            franja
            tabla
                .overlay {
                    // Un recorte vacío lo dice, no deja la tarjeta en blanco.
                    if filas.isEmpty {
                        Text(L.t("Nadie en este recorte.", "No one here."))
                            .font(.sistema(size: 13)).foregroundStyle(.secondary)
                            .padding(.top, 30)
                    }
                }
                .tablaEnTarjetaMac()
                .frame(maxHeight: AltoTablaMac.para(filas: filas.count, alto: max(estado.altoDeFila, Letra.pt(44))))
            Spacer(minLength: 0)
        }
    }

    /// **El padrón vacío ofrece traer la lista** (handoff «Trae tus datos»,
    /// M6). Es donde busca quien se saltó la invitación: la casa fija es
    /// Configuración › Datos, pero aquí es donde se nota que falta la gente.
    /// Los dos botones piden `administraPadron`, como el alta y la importación.
    private var padronVacio: some View {
        VStack(spacing: 10) {
            Image(systemName: "person.2")
                .font(.sistema(size: 19))
                .foregroundStyle(Paleta.brand)
                .frame(width: Letra.pt(44), height: Letra.pt(44))
                .background(Paleta.brandFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            Text(L.t("Aún no hay nadie en el padrón", "No one on the roll yet"))
                .font(.sistema(size: 17, weight: .bold))
            Text(L.t("Trae tu lista de un Excel o agrega a las personas una por una.",
                     "Bring in your list from Excel or add people one by one."))
                .font(.sistema(size: 13))
                .foregroundStyle(.secondary)
                .frame(maxWidth: Letra.pt(360))
            if administraPadron {
                HStack(spacing: 10) {
                    Button {
                        estado.pidiendoImportarAportantes = true
                    } label: {
                        Text(L.t("Importar una lista…", "Import a list…")).etiquetaSobreRelleno()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Paleta.brand)
                    Button(L.t("Agregar persona", "Add person")) {
                        estado.pidiendoAlta = true
                    }
                }
                .padding(.top, 6)
                Button(L.t("Descargar la plantilla", "Download the template")) {
                    PlantillaImportar.guardar(.personas)
                }
                .buttonStyle(.plain)
                .font(.sistema(size: 12))
                .foregroundStyle(Paleta.enlace)
                .padding(.top, 2)
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 60)
    }

    /// Las cinco columnas del 8g. «Ministerio» en el diseño enseña el cargo
    /// («Misionero») y lleva el ministerio en el detalle del nombre; aquí la
    /// columna se llama por lo que es, Cargo.
    private var tabla: some View {
        Table(filas, selection: $seleccion, sortOrder: $orden) {
            TableColumn(L.t("Nombre", "Name"), value: \.nombre) { m in
                CeldaPrincipalMac(iniciales: m.iniciales, titulo: m.nombre, detalle: subtituloDe(m))
                    .frame(height: max(estado.altoDeFila, Letra.pt(44)))
            }
            .anchoTamio(min: 180, ideal: 300)

            TableColumn(L.t("Expediente", "File")) { m in
                PildoraMac(texto: m.expedienteCompleto ? L.t("Completo", "Complete")
                                                       : L.t("Incompleto", "Incomplete"),
                           tono: m.expedienteCompleto ? .ok : .aviso)
            }
            .anchoTamio(min: 90, ideal: 110, max: 140)

            TableColumn(L.t("Estado", "Status")) { m in
                PildoraMac(texto: m.estado.etiqueta, tono: TonoMac(m.estado.estadoVisual))
            }
            .anchoTamio(min: 70, ideal: 90, max: 130)

            TableColumn(L.t("Cargo", "Role")) { m in
                Text(m.cargoLegible)
                    .foregroundStyle(m.cargos.isEmpty ? .secondary : .primary)
                    .lineLimit(1)
            }
            .anchoTamio(min: 70, ideal: 110, max: 180)

            TableColumn(L.t("Asistencia", "Attendance")) { m in
                // Sin listas tomadas no es 0 %: es que nadie apuntó.
                Text(m.asistenciaResumen == nil ? "—" : "\(m.asistenciaPct)%")
                    .font(.sistema(size: 13, weight: m.asistenciaResumen == nil ? .regular : .semibold))
                    .monospacedDigit()
                    .modifier(TintaEnFila(tinta: m.asistenciaResumen == nil ? Color.secondary : m.tintaDeAsistencia))
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .anchoTamio(min: 70, ideal: 90, max: 110)
        }
        .tableStyle(.inset)
        .alternatingRowBackgrounds(.disabled)
        // **Doble clic abre la ficha, y el menú contextual lo dice.** En un Mac
        // el doble clic sobre una fila es "ábrela"; un clic sigue
        // seleccionando, que es lo que llena el inspector.
        .contextMenu(forSelectionType: Miembro.ID.self) { ids in
            if let id = ids.first, let m = vm.items.first(where: { $0.id == id }) {
                Button(L.t("Editar ficha…", "Edit profile…")) { aEditar = m }
                    .disabled(!administraPadron)
                // **El seguimiento no pide `administraPadron`.** Registrar una
                // llamada o una visita no toca el padrón: lo hace quien acompaña a
                // la persona, que no siempre es quien da de alta y de baja.
                Button(L.t("Registrar seguimiento…", "Log follow-up…")) { aSeguir = m }
            }
        } primaryAction: { ids in
            guard administraPadron, let id = ids.first,
                  let m = vm.items.first(where: { $0.id == id }) else { return }
            aEditar = m
        }
    }

    /// «Desde 17 sep 2026 · música»: cuándo entró y dónde sirve (8g).
    private func subtituloDe(_ m: Miembro) -> String {
        let desde = m.fechaIngreso.isEmpty ? "" : Fechas.diaLegible(m.fechaIngreso)
        let ministerio = m.ministerios.isEmpty ? "" : Padron.etiquetas(m.ministerios).lowercased()
        let entro = desde.isEmpty ? "" : L.t("Desde \(desde)", "Since \(desde)")
        return [entro, ministerio].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    // MARK: - Asistencia

    @ViewBuilder
    private var panelAsistencia: some View {
        if let a = vm.asistencia {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    kpi(L.t("Asistencia media", "Average attendance"), "\(a.promedioPct)%", Paleta.brand)
                    kpi(L.t("Servicios del periodo", "Services this period"), "\(a.serviciosPeriodo)", .primary)
                    kpi(L.t("Presentes de media", "Average present"), "\(a.presentesPromedio)", .primary)
                    kpi(L.t("Mejor servicio", "Best service"),
                        a.mejorServicio.isEmpty ? "—" : a.mejorServicio, Paleta.placaMorado)
                }
                HStack(alignment: .top, spacing: 12) {
                    panel(L.t("PRESENTES CONTRA PADRÓN", "PRESENT VS ROSTER")) {
                        if a.meses.isEmpty {
                            sinDatos
                        } else {
                            Chart(a.meses) { m in
                                BarMark(x: .value("Mes", m.mes),
                                        y: .value("Presentes", m.presentes))
                                    .foregroundStyle(Paleta.brand)
                                    .cornerRadius(4)
                            }
                            .frame(height: Letra.pt(150))
                            .padding(.top, 14)
                        }
                    }
                    panel(L.t("MEDIA POR TIPO DE CULTO", "AVERAGE BY SERVICE TYPE")) {
                        if a.porTipo.isEmpty {
                            sinDatos
                        } else {
                            let tope = max(1, a.porTipo.map(\.promedio).max() ?? 1)
                            VStack(spacing: 12) {
                                ForEach(a.porTipo) { t in
                                    VStack(spacing: 5) {
                                        HStack {
                                            Text(t.tipo).font(.sistema(size: 12))
                                            Spacer(minLength: 6)
                                            Text("\(t.promedio)")
                                                .font(.sistema(size: 12))
                                                .monospacedDigit()
                                                .foregroundStyle(.secondary)
                                        }
                                        GeometryReader { g in
                                            ZStack(alignment: .leading) {
                                                Capsule().fill(.quaternary)
                                                Capsule().fill(Paleta.brand)
                                                    .frame(width: g.size.width
                                                           * CGFloat(t.promedio) / CGFloat(tope))
                                            }
                                        }
                                        .frame(height: Letra.pt(8))
                                    }
                                }
                            }
                            .padding(.top, 14)
                        }
                    }
                    .frame(width: Letra.pt(300))
                }
            }
            .padding(.top, 18)
        } else {
            sinDatos.padding(.top, 30)
        }
    }

    // MARK: - Seguimiento

    @ViewBuilder
    private var panelSeguimiento: some View {
        let gente = vm.itemsSeguimiento
        if gente.isEmpty {
            Text(L.t("Nadie necesita seguimiento ahora mismo.",
                     "Nobody needs follow-up right now."))
                .font(.sistema(size: 12.5))
                .foregroundStyle(.secondary)
                .padding(.top, 30)
        } else {
            VStack(spacing: 10) {
                ForEach(gente) { m in
                    let porAusencias = m.tieneAusencias
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 10) {
                            Text(porAusencias ? L.t("AUSENCIAS", "ABSENCES")
                                              : L.t("EXPEDIENTE", "FILE"))
                                .font(.sistema(size: 11, weight: .bold))
                                .kerning(0.5)
                                .foregroundStyle(porAusencias ? Paleta.aviso : Paleta.cian)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 2)
                                .background((porAusencias ? Paleta.aviso : Paleta.cian).opacity(0.14),
                                            in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                            Text(m.nombre).font(.sistema(size: 13.5, weight: .semibold))
                            Spacer(minLength: 0)
                            Text(m.cargoLegible)
                                .font(.sistema(size: 11.5))
                                .foregroundStyle(.tertiary)
                        }
                        HStack(alignment: .bottom, spacing: 10) {
                            Text(porAusencias
                                 ? L.t("Lleva servicios seguidos sin asistir.",
                                       "Several services in a row without attending.")
                                 : L.t("Faltan datos en su expediente.",
                                       "Their file is missing data."))
                                .font(.sistema(size: 12.5))
                                .foregroundStyle(.secondary)
                            Spacer(minLength: 0)
                            // **La lista decía a quién hay que buscar y no dejaba
                            // apuntar que se le buscó.** Era de solo lectura como
                            // el resto del Mac, así que la acción se registraba en
                            // el teléfono o no se registraba.
                            //
                            // Y dice cuántas van: quien abre esta pestaña quiere
                            // saber si alguien ya llamó antes de llamar otra vez.
                            Button {
                                aSeguir = m
                            } label: {
                                if m.seguimientoNotas.isEmpty {
                                    Text(L.t("Registrar acción…", "Log action…"))
                                } else {
                                    Text(L.t("Registrar acción… · \(m.seguimientoNotas.count)",
                                             "Log action… · \(m.seguimientoNotas.count)"))
                                }
                            }
                        }
                        .padding(.top, 6)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .tarjetaMac(13)
                    // Doble clic sobre la tarjeta, por lo mismo que en la lista
                    // de Miembros: en un Mac es "ábrela".
                    .contentShape(Rectangle())
                    .simultaneousGesture(TapGesture(count: 2).onEnded { aSeguir = m })
                }
            }
            .frame(maxWidth: Letra.pt(900), alignment: .leading)
            .padding(.top, 18)
        }
    }

    // MARK: - Piezas

    private func kpi(_ k: String, _ v: String, _ tinta: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(k).font(.sistema(size: 12)).foregroundStyle(.secondary).lineLimit(1)
            Text(v)
                .font(.sistema(size: 22, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(tinta)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .tarjetaMac(14)
    }

    private func panel<C: View>(_ titulo: String, @ViewBuilder c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(titulo)
                .font(.sistema(size: 11, weight: .bold))
                .kerning(0.5)
                .foregroundStyle(.secondary)
            c()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .tarjetaMac(14)
    }

    private var sinDatos: some View {
        Text(L.t("Todavía no se ha tomado lista en ningún servicio.",
                 "Attendance hasn't been taken at any service yet."))
            .font(.sistema(size: 12))
            .foregroundStyle(.tertiary)
            .padding(.vertical, 26)
    }
}

/// Chips que saltan de renglón cuando no caben. `LazyVGrid` no vale: aquí cada
/// chip mide lo que mide su texto, y en dos idiomas distintos.
///
/// **Saltan de verdad** (24-sep). La versión anterior probaba una fila y, si no
/// cabía, ponía… la misma fila: los chips se apretaban y partían su texto
/// («With / absences»). Ahora cada chip va a su tamaño y el que no cabe baja.
struct FlowChips<C: View>: View {
    @ViewBuilder let contenido: C
    var body: some View {
        Flujo(espacio: 6) { contenido }
    }
}

/// Un layout que coloca a sus hijos en fila, a su tamaño natural, y baja al
/// siguiente renglón el que no cabe. Es layout puro: no mide nada en un
/// estado, así que no puede cambiar la vista a mitad del layout de AppKit.
struct Flujo: Layout {
    var espacio: CGFloat = 6

    private func filas(_ ancho: CGFloat, _ subviews: Subviews) -> [[(Int, CGSize)]] {
        var filas: [[(Int, CGSize)]] = [[]]
        var x: CGFloat = 0
        for (i, v) in subviews.enumerated() {
            let t = v.sizeThatFits(.unspecified)
            if x > 0 && x + t.width > ancho {
                filas.append([]); x = 0
            }
            filas[filas.count - 1].append((i, t))
            x += t.width + espacio
        }
        return filas
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let ancho = proposal.width ?? .infinity
        let fs = filas(ancho, subviews)
        let anchos = fs.map { f in f.reduce(0) { $0 + $1.1.width } + espacio * CGFloat(max(0, f.count - 1)) }
        let alto = fs.reduce(0) { $0 + ($1.map(\.1.height).max() ?? 0) } + espacio * CGFloat(max(0, fs.count - 1))
        return CGSize(width: anchos.max() ?? 0, height: alto)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for f in filas(bounds.width, subviews) {
            var x = bounds.minX
            let alto = f.map(\.1.height).max() ?? 0
            for (i, t) in f {
                subviews[i].place(at: CGPoint(x: x, y: y + (alto - t.height) / 2),
                                  proposal: ProposedViewSize(t))
                x += t.width + espacio
            }
            y += alto + espacio
        }
    }
}

// MARK: - Lo que la ficha y la tarjeta necesitan del modelo

extension Miembro {
    /// Los cargos en palabras: lo que el handoff llama "Role".
    ///
    /// **Cargo NO es ministerio.** El cargo es qué eres —diácono, ujier—; el
    /// ministerio es dónde sirves —música, niños—. La primera versión de esta
    /// pantalla leía `ministerios` en la columna que el diseño rotula "Role",
    /// y el propio modelo ya los tenía separados y rotulados "Cargos / Roles".
    var cargoLegible: String {
        cargos.isEmpty ? "—" : Padron.etiquetas(cargos)
    }

    var ministerioLegible: String {
        ministerios.isEmpty ? "—" : Padron.etiquetas(ministerios)
    }

    /// Los tres tramos del handoff: verde desde 85, ámbar desde 65, rojo debajo.
    var tintaDeAsistencia: Color {
        if asistenciaPct >= 85 { return Paleta.brand }
        if asistenciaPct >= 65 { return Paleta.aviso }
        return Paleta.negativo
    }
}
