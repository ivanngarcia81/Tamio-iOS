import SwiftUI
import Charts

/// **Registro de servicios, según el handoff 9 (8i): maestro y detalle.**
///
/// A la izquierda los cultos en tarjetas, con las pestañas Todos y Sin equipo.
/// A la derecha el culto elegido: quién dirige y predica, la asistencia en una
/// barra partida, el rol del servicio puesto por puesto y, debajo, el orden,
/// las visitas y el historial.
///
/// Lo que falta se asigna donde se ve: «+ Asignar» abre un cuadrito con el
/// nombre y se guarda en el culto, como la tarjeta de puesto del iPad (4p).
struct PantallaServicios: View {
    let vm: ServiciosViewModel
    @Binding var seleccion: String?

    /// El alta la dispara el ⌥⌘N del menú — ver `EstadoVentana.pidiendoAlta`.
    @Environment(EstadoVentana.self) private var estado
    /// El culto al que se le está tomando la lista. Aparte del alta porque son
    /// dos hojas distintas sobre el mismo culto: una lo crea y la otra lo
    /// rellena con lo que solo se sabe estando allí.
    @State private var tomandoLista: Servicio?
    /// El culto cuya hoja de culto se está mirando antes de compartirla.
    @State private var hojaDeCulto: Servicio?

    @State private var pestana: Pestana = .todos
    @State private var asignando: Hueco?
    @State private var nombre = ""

    enum Pestana: Hashable { case todos, sinEquipo }

    /// Lo que se está asignando: quién dirige, quién predica o un puesto.
    enum Hueco: Hashable {
        case dirige, predica
        case puesto(clave: String, id: String?)
    }

    private var filtrados: [Servicio] {
        pestana == .todos ? vm.lista : vm.lista.filter { $0.estadoRoster != .completo }
    }

    private var elegido: Servicio? {
        vm.lista.first { $0.id == seleccion } ?? filtrados.first
    }

    /// «SEPTIEMBRE 2026» si todos caen en un mes; si no, «CULTOS».
    private var rotulo: String {
        RotuloMesMac.de(vm.lista.map(\.fecha), siVarios: L.t("CULTOS", "SERVICES"))
    }

    static func tono(_ e: EstadoRoster) -> TonoMac { e == .completo ? .ok : .aviso }

    static func etiqueta(_ e: EstadoRoster) -> String {
        e == .sinAsignar ? L.t("Sin equipo", "No team") : e.etiqueta
    }

    var body: some View {
        // **`HStack` y no `HSplitView`, y es por una medida.** El `HSplitView`
        // no comprime por debajo del tamaño IDEAL de sus paneles: esta pantalla
        // imponía más de 2000 pt de ventana. Se pierde arrastrar el divisor.
        HStack(spacing: 0) {
            ColumnaMaestraMac(
                pestanas: [(.todos, L.t("Todos", "All"), vm.lista.count),
                           (.sinEquipo, L.t("Sin equipo", "No team"),
                            vm.lista.filter { $0.estadoRoster != .completo }.count)],
                pestana: $pestana, rotulo: rotulo
            ) {
                ForEach(filtrados) { tarjeta($0) }
            }
            detalle
                .frame(minWidth: Letra.pt(260), maxWidth: .infinity, maxHeight: .infinity)
                // En el detalle y no junto a las otras dos hojas: tres
                // `.sheet` colgados de la misma vista compiten entre sí, y
                // en el iPhone ya se vio que la última no llega a presentarse.
                .sheet(item: $hojaDeCulto) { culto in
                    VistaPreviaHojaCulto(servicio: culto)
                }
        }
        .background(Color.suelo)
        .onChange(of: estado.pedido) {
            switch estado.pedido {
            case .asistenciaServicio:
                tomandoLista = elegido; estado.pedido = nil
            case .equipoServicio:
                // «Asignar equipo» abre el primer puesto que falta.
                if let s = elegido, let h = filasDeRol(s).first(where: { !$0.asignado }) {
                    nombre = ""; asignando = .puesto(clave: h.clave, id: h.id)
                }
                estado.pedido = nil
            default: break
            }
        }
        .sheet(isPresented: Binding(
            get: { estado.pidiendoAlta },
            set: { estado.pidiendoAlta = $0 }
        )) {
            NuevoCulto(proximoId: vm.proximoId) { nuevo in
                Task {
                    await vm.agregarServicioEsperando(nuevo)
                    await MotorSincronizacion.compartido.sincronizar()
                }
            }
        }
        .sheet(item: $tomandoLista) { culto in
            TomarAsistencia(servicio: culto) { actualizado in
                Task {
                    await vm.guardarServicioEsperando(actualizado)
                    await MotorSincronizacion.compartido.sincronizar()
                }
            }
        }
    }

    // MARK: - La columna

    private func tarjeta(_ s: Servicio) -> some View {
        let el = elegido?.id == s.id
        let filas = filasDeRol(s)
        return TarjetaMaestraMac(elegida: el, accion: { seleccion = s.id }) {
            DiaMaestroMac(clave: s.fecha, elegida: el)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(Fechas.diaLegible(s.fecha))
                        .font(.sistema(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    PildoraMac(texto: Self.etiqueta(s.estadoRoster), tono: Self.tono(s.estadoRoster), chica: true)
                }
                Text(s.titulo).font(.sistema(size: 14, weight: .bold)).lineLimit(1)
                Text([s.totalAsistencia == 0 ? "" : L.t("\(s.totalAsistencia) personas", "\(s.totalAsistencia) people"),
                      L.t("\(filas.filter(\.asignado).count) de \(filas.count) roles",
                          "\(filas.filter(\.asignado).count) of \(filas.count) roles")]
                        .filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.sistema(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }

    // MARK: - El detalle

    @ViewBuilder
    private var detalle: some View {
        if let s = elegido {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 10) {
                        Spacer(minLength: 0)
                        // **"Tomar asistencia" cuelga del culto elegido**, no de
                        // la sección: es lo que se le hace a UNO. Por eso no va
                        // en el ⌥⌘N, que crea.
                        Button(L.t("Tomar asistencia…", "Take attendance…")) { tomandoLista = s }
                        Button(L.t("Hoja del servicio (PDF)", "Service sheet (PDF)")) { hojaDeCulto = s }
                    }
                    encabezado(s)
                    asistencia(s)
                    rol(s)
                    tresTarjetas(s)
                }
                .frame(maxWidth: Letra.pt(900))
                .frame(maxWidth: .infinity)
                .padding(.leading, 22).padding(.trailing, 20)
                .padding(.top, 8).padding(.bottom, 20)
            }
        } else {
            ContentUnavailableView {
                Label(L.t("Ningún culto elegido", "No service selected"), systemImage: "book")
            } description: {
                Text(L.t("Elige uno de la lista para ver su ficha.",
                         "Pick one from the list to see its details."))
            }
        }
    }

    private func encabezado(_ s: Servicio) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(Fechas.desdeTexto(s.fecha).map {
                    let f = L.formateador(L.t("EEEE d MMM yyyy", "EEEE, MMM d, yyyy"))
                    f.timeZone = TimeZone(identifier: "UTC")
                    return f.string(from: $0).uppercased()
                 } ?? s.fechaLegible)
                .font(.sistema(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
            Text(s.titulo)
                .font(.sistema(size: 24, weight: .heavy)).kerning(-0.5)
            if !s.tituloMensaje.isEmpty || !s.textoBiblico.isEmpty {
                Text([s.tituloMensaje, s.textoBiblico].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.sistema(size: 13))
                    .foregroundStyle(.secondary)
            }
            // Los nombres no se parten en dos renglones: si no caben los dos
            // en una fila, Predica baja debajo de Dirige.
            let dirige = quien(L.t("Dirige", "Leads"), s.dirige, .dirige, s)
            let predica = quien(L.t("Predica", "Preaches"), s.predica, .predica, s)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 18) { dirige; predica }
                VStack(alignment: .leading, spacing: 6) { dirige; predica }
            }
            .padding(.top, 2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 18).padding(.vertical, 16)
        .tarjetaMac(16)
    }

    private func quien(_ rotulo: String, _ persona: String, _ h: Hueco, _ s: Servicio) -> some View {
        HStack(spacing: 6) {
            Text(rotulo).font(.sistema(size: 13)).foregroundStyle(.secondary)
            if persona.isEmpty {
                botonAsignar(L.t("+ Asignar", "+ Assign"), h, s, naranja: true)
            } else {
                // Puesto una vez, no había forma de corregirlo: el nombre
                // quedaba como texto suelto, sin botón.
                Text(persona).font(.sistema(size: 13, weight: .semibold))
                    .fixedSize(horizontal: true, vertical: false)
                botonAsignar(L.t("Cambiar", "Change"), h, s, naranja: false, actual: persona, chico: true)
            }
        }
    }

    /// La asistencia grande y la barra partida por edades.
    private func asistencia(_ s: Servicio) -> some View {
        let grupos: [(String, Int, Color)] = [
            (L.t("Niños", "Children"), s.ninos, Color(red: 0xF2 / 255, green: 0xA6 / 255, blue: 0x5A / 255)),
            (L.t("Jóvenes", "Youth"), s.jovenes, Color(red: 0x4F / 255, green: 0xA7 / 255, blue: 0x7B / 255)),
            (L.t("Adultos", "Adults"), s.adultos, Paleta.brand),
        ]
        let total = s.totalAsistencia
        return HStack(spacing: 22) {
            VStack(alignment: .leading, spacing: 0) {
                RotuloMac(texto: L.t("ASISTENCIA", "ATTENDANCE"))
                // **Cero no es lo mismo que "no se contó".**
                Text(total == 0 ? "—" : "\(total)")
                    .font(.sistema(size: 40, weight: .heavy)).kerning(-1).monospacedDigit()
                    .foregroundStyle(total == 0 ? Color.secondary : Paleta.brand)
                Text(s.contraPadron.map { L.t("personas · \(Int($0.pct * 100))% del padrón",
                                              "people · \(Int($0.pct * 100))% of the roster") }
                     ?? (total == 0 ? L.t("sin contar", "not counted") : L.t("personas", "people")))
                    .font(.sistema(size: 12)).foregroundStyle(.secondary)
            }
            .fixedSize()
            VStack(alignment: .leading, spacing: 10) {
                GeometryReader { g in
                    HStack(spacing: 2) {
                        ForEach(Array(grupos.enumerated()), id: \.offset) { _, x in
                            if x.1 > 0 {
                                Rectangle().fill(x.2)
                                    .frame(width: max(0, (g.size.width - 4) * CGFloat(x.1) / CGFloat(max(total, 1))))
                            }
                        }
                        if total == 0 { Rectangle().fill(Color.primary.opacity(0.08)) }
                    }
                    .clipShape(Capsule())
                }
                .frame(height: Letra.pt(12))
                HStack(spacing: 8) {
                    ForEach(Array(grupos.enumerated()), id: \.offset) { _, x in
                        VStack(alignment: .leading, spacing: 0) {
                            HStack(spacing: 5) {
                                Circle().fill(x.2).frame(width: Letra.pt(8), height: Letra.pt(8))
                                Text(x.0).font(.sistema(size: 12)).foregroundStyle(.secondary)
                            }
                            Text(total == 0 ? "—" : "\(x.1)")
                                .font(.sistema(size: 18, weight: .bold)).monospacedDigit()
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 16)
        .tarjetaMac(16)
    }

    struct FilaRol: Identifiable {
        let clave: String
        let id: String?
        let nombre: String
        var asignado: Bool { !nombre.trimmingCharacters(in: .whitespaces).isEmpty }
        var etiqueta: String { Puestos.etiqueta(clave) }
    }

    /// Los puestos del culto, o los siete habituales si aún no tiene ninguno.
    func filasDeRol(_ s: Servicio) -> [FilaRol] {
        s.puestos.isEmpty
            ? Puestos.habituales.map { FilaRol(clave: $0, id: nil, nombre: $0 == "predicacion" ? s.predica : "") }
            : s.puestos.map { FilaRol(clave: $0.puesto, id: $0.id, nombre: $0.nombre) }
    }

    private func rol(_ s: Servicio) -> some View {
        let filas = filasDeRol(s)
        let hechos = filas.filter(\.asignado).count
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                RotuloMac(texto: L.t("ROL DEL SERVICIO", "SERVICE ROSTER"))
                Spacer(minLength: 6)
                Text(L.t("\(hechos) de \(filas.count) asignados", "\(hechos) of \(filas.count) assigned"))
                    .font(.sistema(size: 12, weight: .semibold))
                    .foregroundStyle(hechos == filas.count ? Paleta.brand : Paleta.aviso)
            }
            .padding(.bottom, 6)
            ForEach(Array(filas.enumerated()), id: \.offset) { i, f in
                HStack(spacing: 12) {
                    Image(systemName: Self.icono(f.clave))
                        .font(.sistema(size: 13))
                        .foregroundStyle(f.asignado ? Paleta.brand : .secondary)
                        .frame(width: Letra.pt(30), height: Letra.pt(30))
                        .background {
                            if f.asignado {
                                Circle().fill(Paleta.brandFill)
                            } else {
                                Circle().strokeBorder(Color.primary.opacity(0.3),
                                                      style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                            }
                        }
                    Text(f.etiqueta).font(.sistema(size: 14, weight: .semibold))
                    Spacer(minLength: 8)
                    if f.asignado { Text(f.nombre).font(.sistema(size: 13)).foregroundStyle(.secondary) }
                    botonAsignar(f.asignado ? L.t("Cambiar", "Change") : L.t("Asignar", "Assign"),
                                 .puesto(clave: f.clave, id: f.id), s, naranja: false, actual: f.nombre)
                }
                .padding(.vertical, 7)
                .overlay(alignment: .top) { if i > 0 { Divider() } }
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 14)
        .tarjetaMac(16)
    }

    static func icono(_ clave: String) -> String {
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

    /// El botón que abre el cuadrito del nombre, colgado de sí mismo. Al
    /// cambiar, el cuadrito trae el nombre que ya está: casi siempre se
    /// corrige una letra, no se escribe otro.
    private func botonAsignar(_ t: String, _ h: Hueco, _ s: Servicio, naranja: Bool,
                              actual: String = "", chico: Bool = false) -> some View {
        Button { nombre = actual; asignando = h } label: {
            Text(t)
                .font(.sistema(size: 12, weight: .semibold))
                .foregroundStyle(naranja ? Paleta.aviso : Paleta.brand)
                .padding(.horizontal, naranja || chico ? 9 : 12).padding(.vertical, naranja || chico ? 2 : 5)
                .background(naranja ? Paleta.avisoFill : Paleta.brandFill, in: Capsule())
        }
        .buttonStyle(.plain)
        .popover(isPresented: Binding(get: { asignando == h }, set: { if !$0 { asignando = nil } }),
                 arrowEdge: .bottom) {
            editor(h, s).sueltaElFocoAlCerrar()
        }
    }

    private func editor(_ h: Hueco, _ s: Servicio) -> some View {
        let titulo: String = {
            switch h {
            case .dirige:  return L.t("¿Quién dirige?", "Who leads?")
            case .predica: return L.t("¿Quién predica?", "Who preaches?")
            case .puesto(let c, _): return Puestos.etiqueta(c)
            }
        }()
        return VStack(alignment: .leading, spacing: 10) {
            Text(titulo).font(.sistema(size: 13, weight: .semibold))
            TextField(L.t("Nombre", "Name"), text: $nombre)
                .textFieldStyle(.roundedBorder)
                .frame(width: Letra.pt(260))
                .onSubmit { guardar(h, s) }
            HStack {
                Spacer()
                Button(L.t("Cancelar", "Cancel")) { asignando = nil }
                    .keyboardShortcut(.cancelAction)
                Button(L.t("Guardar", "Save")) { guardar(h, s) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(nombre.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(14)
    }

    private func guardar(_ h: Hueco, _ s: Servicio) {
        let n = nombre.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty else { return }
        asignando = nil
        // «Cambiar» trae el nombre puesto: guardarlo tal cual no es un cambio
        // y no tiene que subir nada.
        let antes: String = {
            switch h {
            case .dirige:  return s.dirige
            case .predica: return s.predica
            case .puesto(let clave, let id):
                return filasDeRol(s).first { $0.clave == clave && $0.id == id }?.nombre ?? ""
            }
        }()
        guard n != antes.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
        Task {
            switch h {
            case .dirige:
                var x = s; x.dirige = n
                await vm.guardarServicioEsperando(x)
            case .predica:
                var x = s; x.predica = n
                await vm.guardarServicioEsperando(x)
            case .puesto(let clave, let id):
                // `asignarPuesto` es el del iPad y guarda por detrás; se vuelve
                // a guardar esperando para que la sincronización lo encuentre.
                vm.asignarPuesto(servicioId: s.id, puestoId: id, clave: clave, nombre: n)
                if let x = vm.lista.first(where: { $0.id == s.id }) { await vm.guardarServicioEsperando(x) }
            }
            await MotorSincronizacion.compartido.sincronizar()
        }
    }

    // MARK: - Orden, visitas e historial

    private func tresTarjetas(_ s: Servicio) -> some View {
        let a = orden(s), b = visitas(s), c = historial(s)
        // En fila desde 450 pt: el ancho ideal se fija a mano porque el de
        // los textos sueltos en una línea pasaba siempre a la columna.
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 12) { a; b; c }
                .fixedSize(horizontal: false, vertical: true)
                .frame(minWidth: 0, idealWidth: Letra.pt(450), maxWidth: .infinity)
            VStack(alignment: .leading, spacing: 12) { a; b; c }
        }
    }

    private func orden(_ s: Servicio) -> some View {
        panel(L.t("ORDEN DEL SERVICIO", "ORDER OF SERVICE")) {
            if s.orden.isEmpty {
                nada(L.t("Aún no hay orden registrado.", "No order recorded yet."))
            } else {
                ForEach(s.orden.sorted { $0.posicion < $1.posicion }) { o in
                    HStack(alignment: .top, spacing: 8) {
                        Text(o.hora.isEmpty ? "—" : o.hora)
                            .font(.sistema(size: 12)).monospacedDigit().foregroundStyle(.secondary)
                            .frame(width: Letra.pt(44), alignment: .leading)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(o.titulo).font(.sistema(size: 13, weight: .medium))
                            if !o.encargado.isEmpty {
                                Text(o.encargado).font(.sistema(size: 12)).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
    }

    private func visitas(_ s: Servicio) -> some View {
        panel(L.t("VISITAS", "VISITORS")) {
            if s.visitantes.isEmpty {
                // **"nadie NUEVO"**, que es distinto de "nadie".
                nada(L.t("Nadie nuevo en este servicio.", "Nobody new at this service."))
            } else {
                ForEach(s.visitantes) { v in
                    HStack(spacing: 6) {
                        Text(v.nombre).font(.sistema(size: 13, weight: .medium)).lineLimit(1)
                        if v.primeraVisita { PildoraMac(texto: L.t("Primera visita", "First visit"), tono: .ok, chica: true) }
                    }
                }
            }
            // Las visitas se anotan en la hoja de asistencia, que ya las recoge.
            Button(L.t("+ Registrar visita", "+ Log a visitor")) { tomandoLista = s }
                .buttonStyle(.plain)
                .font(.sistema(size: 13, weight: .semibold))
                .foregroundStyle(Paleta.brand)
        }
    }

    private func historial(_ s: Servicio) -> some View {
        panel(L.t("HISTORIAL DE ASISTENCIA", "ATTENDANCE HISTORY")) {
            if s.historial.count < 2 {
                nada(L.t("Todavía no hay otro servicio con qué comparar.",
                         "No other service to compare with yet."))
            } else {
                Chart(s.historial) { a in
                    BarMark(x: .value("Fecha", a.fecha), y: .value("Presentes", a.presentes))
                        .foregroundStyle(Paleta.brand)
                        .cornerRadius(3)
                }
                .frame(height: Letra.pt(110))
            }
        }
    }

    // MARK: - Piezas

    private func panel<C: View>(_ titulo: String, @ViewBuilder c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            RotuloMac(texto: titulo)
            c()
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .padding(.horizontal, 18).padding(.vertical, 14)
        .frame(maxHeight: .infinity, alignment: .top)
        .tarjetaMac(16)
    }

    private func nada(_ t: String) -> some View {
        Text(t).font(.sistema(size: 13)).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

extension Servicio {
    var totalAsistencia: Int { ninos + jovenes + adultos }

    /// La cuenta de ESTE culto contra el padrón, si se tomó.
    /// Se busca por fecha en el histórico, que es donde vive `presentes/total`.
    var contraPadron: AsistenciaServicio? {
        historial.first { $0.fecha == fecha }
    }
}

// MARK: - La hoja de culto

/// **La vista previa de la hoja de culto, con Compartir.** Las páginas se
/// enseñan sueltas y a tamaño real —612 caben en la hoja—, con aire entre
/// ellas: aquí se mira dónde cae el corte, y dos páginas pegadas lo esconden.
///
/// `DocumentoPDFSheet` es del iPhone (`NavigationStack`, barra de iOS) y el Mac
/// no compila esa carpeta; esta es su versión de Mac, con lo mismo dentro: el
/// PDF que se comparte es exactamente el que se ve, porque sale de la misma
/// `HojaCultoPDF` y de `PDFExport.render`, el mismo que usa el iPhone.
private struct VistaPreviaHojaCulto: View {
    let servicio: Servicio

    @Environment(\.dismiss) private var cerrar
    @Environment(\.openURL) private var abrir
    /// Se arma al aparecer y no en `body`: repartir la hoja mide cada bloque,
    /// y hacerlo a cada repintado sería trabajo tirado.
    @State private var hoja: HojaCultoPDF?
    @State private var url: URL?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(L.t("Hoja de culto", "Service sheet"))
                        .font(.sistema(size: 13, weight: .semibold))
                    Text("\(servicio.titulo) · \(servicio.fechaLegible)")
                        .font(.sistema(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                if let url {
                    // Abrirlo en la app de PDF del sistema es el camino a
                    // imprimir y a guardar con nombre, que el menú de
                    // Compartir no trae.
                    Button(L.t("Abrir PDF", "Open PDF")) { abrir(url) }
                    ShareLink(item: url) {
                        Label(L.t("Compartir", "Share"), systemImage: "square.and.arrow.up")
                    }
                }
                Button(L.t("Cerrar", "Close")) { cerrar() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            Divider()

            ScrollView {
                if let hoja {
                    VStack(spacing: 20) {
                        ForEach(0..<hoja.numeroDePaginas, id: \.self) { i in
                            hoja.pagina(i)
                                .compositingGroup()  // una sombra para el papel, no una por texto
                                .shadow(color: .black.opacity(0.15), radius: 10, y: 3)
                        }
                    }
                    .padding(24)
                    .frame(maxWidth: .infinity)
                }
            }
            .background(Color.suelo)
        }
        .frame(width: PDFExport.anchoCarta + 88, height: Letra.pt(720))
        .onAppear {
            let h = HojaCultoPDF(servicio: servicio)
            hoja = h
            url = PDFExport.render(h, nombre: HojaCultoPDF.nombreArchivo(servicio))
        }
    }
}
