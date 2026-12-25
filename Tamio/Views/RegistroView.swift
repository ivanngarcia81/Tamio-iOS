import SwiftUI

/// Pantalla Registro: bitácora de "apuntes" — lo que ha pasado en la iglesia.
/// Lista agrupada por día con filtros (Todo/Tesorería/Secretaría/Notas) y un
/// panel de detalle. El registro guarda copias, no referencias. Fiel al handoff.
struct RegistroView: View {
    @State private var vm = RegistroViewModel()
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?
    @State private var cfg = ConfiguracionIglesiaViewModel.compartido
    @State private var abierto: Apunte?
    @State private var escribiendo = false
    /// La nota recién guardada, para bajar a ella: la lista se quedaba donde
    /// estaba y la nota, arriba y fuera de la vista (QA, 12-oct).
    @State private var recienEscrita: String?
    /// El filtro por acción del teléfono (handoff 8, 6a). El de área
    /// (`vm.filtro`) sigue en el menú de la barra: este va encima.
    @State private var accion: AccionRegistro = .todo
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(Navegacion.self) private var nav: Navegacion?

    /// Mismo criterio que Membresía, Ingresos, Aportantes y Depósitos: en el
    /// teléfono el título va en la barra —si no, queda detrás del cristal— y
    /// en iPad se queda grande.
    private var compacto: Bool { sizeClass == .compact }

    private let morado = Paleta.morado   // Secretaría

    var body: some View {
        GeometryReader { geo in
            if geo.size.width >= Esp.anchoMaestroDetalle {
                // **El iPad ancho con el handoff 7 (4n)**: columna de filas de
                // vuelo con los filtros a la vista y la ficha «Lo que se
                // guardó». El teléfono y el iPad estrecho siguen como estaban.
                HStack(spacing: 0) {
                    listaColumna(ancha: true)
                        .frame(width: Esp.columnaLista(geo.size.width))
                    Divider()
                    if let a = vm.seleccion { fichaAncha(a) } else { estadoVacio }
                }
            } else {
                // **El iPad estrecho también con el handoff 7.** Desde que lista
                // y ficha van juntas a partir de 740 pt (antes 640), a esta rama
                // llega una ventana a la mitad del 13" en horizontal, que es
                // regular: ahí las filas de vuelo y «Lo que se guardó» caben a
                // todo lo ancho. El teléfono sigue con lo suyo.
                listaColumna(ancha: !compacto)
                    .navigationDestination(item: $abierto) { a in
                        // **La ficha se busca por id, no se usa la copia que la abrió.**
                        // `abierto` guarda un VALOR, y un valor no cambia: lo
                        // que se edite o lo que llegue al sincronizar se veía
                        // en la lista y no en la ficha abierta encima. Lo vio
                        // Iván en su iPhone el 10-sep con un donativo cuya
                        // ficha decía "Folio P-9" —sin subir— mientras la lista
                        // y el servidor ya decían "Folio 9". Es el mismo
                        // remedio que ya usaban Depósitos y Membresía.
                        let vigente = vm.todos.first { $0.id == a.id } ?? a
                        if compacto {
                            entradaTelefono(vigente)
                        } else {
                            fichaAncha(vigente)
                        }
                    }
            }
        }
        .encabezadoNav(L.t("Registro", "Log"),
                       L.t("\(vm.totalCount) apuntes · lo que ha pasado en la iglesia",
                           "\(vm.totalCount) entries · what has happened at church"))
        // **Grande SOLO en iPad**, que es donde esta pantalla se usa: con
        // `.inline` el título salía centrado sobre el panel de detalle en vez
        // de alineado a la izquierda como en todas las demás. En compacto el
        // título grande queda detrás del cristal de la barra de pastillas y no
        // se lee — el mismo caso que Actas y Agenda.
        //
        // **`.inlineLarge` y no `.large`**: con la barra lateral abierta la
        // barra nacía recogida y el iPad no enseñaba «Registro» en ninguna
        // parte (QA, 12-oct; el mismo arreglo que Agenda, Banco y Depósitos).
        .toolbarTitleDisplayMode(compacto ? .inline : .inlineLarge)
        .toolbar {
            // El filtro primero: es lo que decide QUÉ se está viendo, y la
            // nota es lo que se añade. Ver `menuFiltros`.
            ToolbarItem(placement: .topBarTrailing) { menuFiltros }
            ToolbarItem(placement: .topBarTrailing) {
                Button { escribiendo = true } label: {
                    Label(L.t("Escribir una nota", "Write a note"), systemImage: "square.and.pencil")
                        .font(.subheadline.weight(.medium))
                }
            }
        }
        .sheet(isPresented: $escribiendo) {
            NuevaNotaView(areas: vm.areasDeNota) { texto, area in
                Task {
                    await vm.escribirNota(texto: texto, area: area,
                                          autor: sesion?.perfil.firma ?? "")
                    // Con un filtro que la deja fuera, la nota «no salía»:
                    // se vuelve a Todo para que se vea dónde quedó.
                    if !vm.visibles.contains(where: { $0.id == vm.seleccionId }) {
                        vm.filtro = .todo
                    }
                    recienEscrita = vm.seleccionId
                }
            }
        }
        // Las áreas ANTES de cargar: si se ponen después, el primer dibujo
        // enseña la lista entera y luego se recorta a la vista.
        .task {
            await cfg.cargar()
            vm.areas = Permisos(rol: sesion?.perfil.rol ?? .administrador,
                                iglesia: cfg.config).areasDelRegistro
            await vm.cargar()
        }
        .sincronizable { await vm.cargar() }
    }

    // MARK: - Lista

    /// **Capas, no hermanos** — el mismo arreglo que Actas, porque era la misma
    /// estructura: las pastillas de filtro, un `Divider` y el scroll apilados
    /// en un `VStack`. El scroll no corría por debajo de nada, así que al
    /// desplazar, el contenido chocaba contra el divisor y se CORTABA a media
    /// fila. Se quitó el `Divider` —con un desvanecido, una línea vuelve a
    /// leerse como pared— y el scroll pasó a ocupar la pantalla entera.
    ///
    /// **Este comentario describía una `safeAreaBar` que ya no existe.** La
    /// llevaba, con las pastillas dentro, hasta que `2f3d53f` recogió los
    /// cuatro filtros en un botón de la barra de navegación: al irse las
    /// pastillas se fue la barra, y quedó el scroll a secas. Lo que sigue
    /// siendo verdad es lo de abajo.
    ///
    /// **Las cabeceras de día siguen fijándose**, que era el riesgo de mover
    /// esto: `pinnedViews` es del `LazyVStack` y no del contenedor de fuera,
    /// así que se pegan arriba del scroll y no bajo el `Divider` que ya no
    /// está.
    private func listaColumna(ancha: Bool) -> some View {
        scrollApuntes(ancha: ancha)
            // **La regla del suelo, que aquí faltaba.** De las once listas de
            // la app, esta era la única con el color escrito a mano, y era el
            // de la COLUMNA del iPad: en el teléfono dejaba blanco sobre
            // blanco y las filas no se veían como tarjetas. Lo dijo Iván
            // mirándolo en su iPhone.
            .background(Paleta.sueloLista(columna: !compacto))
            // **La barra vuelve, y con ella el desvanecido.** `2f3d53f` recogió
            // los cuatro filtros en un botón de la barra de navegación y, sin
            // querer, se llevó la `safeAreaBar` entera: desde entonces este
            // `.scrollEdgeEffectStyle(.soft)` **no hacía nada** —un inset
            // cualquiera no es una barra y no hay borde bajo el que
            // desvanecer—, y el contenido pasaba NÍTIDO bajo la barra de
            // navegación. Se veía en la captura del 16-sep en claro: "Ana Lucía
            // Torres went from visitor…" legible a través de la barra.
            .safeAreaBar(edge: .top, spacing: 0) {
                if ancha { chipsFiltro } else { chipsAccion }
            }
            // **Las dos cosas, porque son dos problemas.** Medido el 16-sep en
            // el iPhone, píxeles legibles en la franja bajo la barra de
            // navegación: 9.88% con el material y sin barra · 4.70% con barra
            // y borde suave · 2.65% con borde duro · **5.48% con la cápsula de
            // cristal pero borde suave**. La cápsula arregla el choque de
            // texto sobre texto DENTRO de la barra; el borde duro arregla el
            // fantasma en la franja ENTRE la barra de navegación y la barra.
            // Ninguna sustituye a la otra.
            .scrollEdgeEffectStyle(.hard, for: .top)
            .scrollEdgeEffectStyle(.soft, for: .bottom)
            // **Arriba el borde DURO, y no el suave como en las demás.**
            // Medido el 16-sep con la captura delante: con `.soft` el canto
            // superior sí se disuelve —ese era el fallo que dejó `2f3d53f`—
            // pero dentro de la franja de la barra el contenido seguía
            // leyéndose ("to active", "Tamio · 07:21" junto a la etiqueta).
            //
            // La diferencia con Membresía o Actas es el CONTENIDO de la barra:
            // allí va llena de cápsulas que tapan su franja, y aquí va una
            // etiqueta corta con el resto vacío. Con la barra medio vacía, el
            // degradado no llega: hace falta el corte.
            .colchonInferior()
    }

    private func scrollApuntes(ancha: Bool) -> some View {
        ScrollViewReader { lector in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                    if ancha {
                        // En la columna ancha, por MES (handoff 7, 4n): cada
                        // fila ya dice su día.
                        ForEach(gruposPorMes, id: \.titulo) { grupo in
                            Section {
                                ForEach(grupo.apuntes) { filaAncha($0).id($0.id) }
                            } header: {
                                encabezadoDia(grupo.titulo, grupo.apuntes.count)
                            }
                        }
                    } else {
                        // **El teléfono, en tarjetas y por mes** (handoff 8,
                        // 6a): la tarjeta ya dice su día, como en Ingresos.
                        ForEach(gruposTelefono, id: \.titulo) { grupo in
                            Section {
                                ForEach(grupo.apuntes) { a in
                                    tarjetaApunte(a)
                                        .contentShape(Rectangle())
                                        .onTapGesture { vm.seleccionId = a.id; abierto = a }
                                        .padding(.horizontal, Esp.pantalla)
                                        .padding(.bottom, 14)
                                        .id(a.id)
                                }
                            } header: {
                                encabezadoDia(grupo.titulo, grupo.apuntes.count)
                            }
                        }
                    }
                }
            }
            .onChange(of: recienEscrita) { _, id in
                guard let id else { return }
                withAnimation(.snappy) { lector.scrollTo(id, anchor: .center) }
                recienEscrita = nil
            }
        }
        // **Un registro sin apuntes tiene que decirlo.** Era la única lista de
        // Secretaría sin un solo `ContentUnavailableView`: se quedaba en negro
        // entero y no se distinguía de un fallo al cargar. Se separa el caso
        // del filtro, porque "no hay nada" y "el filtro no deja ver nada" se
        // arreglan de formas distintas: uno se espera, el otro se quita.
        .overlay {
            if compacto ? gruposTelefono.isEmpty : vm.grupos.isEmpty {
                if vm.filtro != .todo || (compacto && accion != .todo) {
                    ContentUnavailableView(
                        L.t("Nada con este filtro", "Nothing with this filter"),
                        systemImage: "line.3.horizontal.decrease.circle",
                        description: Text(L.t("Cambia el filtro de la barra para ver el resto del registro.",
                                              "Change the filter in the bar to see the rest of the log."))
                    )
                } else {
                    ContentUnavailableView(
                        L.t("Todavía no hay apuntes", "No entries yet"),
                        systemImage: "text.book.closed",
                        description: Text(L.t("Aquí se va anotando solo lo que se hace en la app.",
                                              "What gets done in the app is logged here on its own."))
                    )
                }
            }
        }
    }

    /// **Los cuatro filtros, en un menú de la barra.**
    ///
    /// Eran cuatro cápsulas en una tira bajo el título. En la columna del iPad
    /// —320 pt fijos— no cabían y `Text` las partía con guion dentro de la
    /// cápsula: "Trea-sury", "Sec-re-tary", "Note s". Se arregló bajando de
    /// línea la que sobraba, y aun así la tira gastaba uno o dos renglones de
    /// pantalla en cada aparato. Iván pidió lo mismo que en Servicios:
    /// recogerlo todo en un solo control de la barra.
    ///
    /// **Icono de filtro y no los tres puntos.** En Servicios los tres puntos
    /// son ACCIONES —tomar lista, contar, asignar—; esto elige qué se ve, que
    /// es otra cosa. `line.3.horizontal.decrease` es lo que ya significa
    /// "filtros" en esta app, en el botón de Membresía, así que aquí no hay
    /// nada nuevo que aprender.
    ///
    /// **Lo elegido tiene que verse desde fuera.** Un filtro escondido en un
    /// menú es la forma más fácil de que alguien crea que faltan apuntes: el
    /// icono se tiñe de marca y se pone al lado la etiqueta con su conteo en
    /// cuanto el filtro deja de ser "Todo". Con "Todo" puesto —que es no
    /// filtrar— va solo el icono y no gasta ancho.
    ///
    /// El "Ves todo: administrador", que vivía suelto bajo la tira, se va de
    /// cabecera del menú: es lo mismo que decía, en el sitio donde se decide.
    private var menuFiltros: some View {
        Menu {
            // Lo que le toca a este rol; decía «administrador» a cualquiera.
            // **Botones con marca y no un `Picker` en línea**: el `Picker` se
            // come el título de la sección y la cabecera no salía nunca (QA,
            // 12-oct).
            Section(vm.rotuloAlcance) {
                ForEach(vm.filtrosVisibles()) { f in
                    Button { vm.filtro = f } label: {
                        if vm.filtro == f {
                            Label("\(f.etiqueta)  \(vm.count(f))", systemImage: "checkmark")
                        } else {
                            Text("\(f.etiqueta)  \(vm.count(f))")
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "line.3.horizontal.decrease")
                if vm.filtro != .todo {
                    Text("\(vm.filtro.etiqueta) \(vm.count(vm.filtro))")
                        .font(.subheadline.weight(.medium))
                        .lineLimit(1)
                }
            }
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
        .tint(vm.filtro == .todo ? Color.primary : Paleta.brand)
    }

    private func encabezadoDia(_ titulo: String, _ n: Int) -> some View {
        HStack {
            Text(titulo).font(.caption.weight(.bold)).foregroundStyle(.primary)
            Spacer()
            Text(L.plural(n, es: "apunte", en: "entry", enPlural: "entries"))
                .font(.caption2).foregroundStyle(.secondary)
        }
        .padding(.horizontal, Esp.pantalla).padding(.vertical, 6)
        // **El suelo de la lista, opaco** (QA, 12-oct): la cabecera fijada
        // arriba quedaba ENCIMA del texto de la fila que pasaba por debajo
        // —«YESTERDAY» sobre «The «Wednesday Aug 19» batch did NOT»—, en el
        // iPhone y en la columna del iPad. Es el mismo color que hay detrás de
        // las tarjetas, así que en reposo no se ve ninguna banda.
        .background(Paleta.sueloLista(columna: !compacto))
        // **Sin material.** Era lo único que tapaba algo mientras el
        // desvanecido estuvo muerto, y tapaba mal: una banda gris opaca contra
        // el cristal, y encima traslúcida —en la captura del 16-sep se leía
        // "Tamio · 06:56" POR DEBAJO de la cabecera "YESTERDAY"—. Con la barra
        // devuelta, el degradado hace el trabajo y esto sobra. Mismo caso que
        // las cabeceras de Servicios y la franja de Depósitos: texto pelado que
        // se apoya en el desvanecido, no en un fondo propio.
    }

    // MARK: - Estado vacío

    private var estadoVacio: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(L.t("Elige un apunte", "Pick an entry")).font(.title2.weight(.bold))
                    Text(L.t("Toca una línea de la lista para ver aquí lo que quedó guardado de ella: qué pasó, quién lo hizo y con qué datos.",
                             "Tap a line in the list to see what was saved: what happened, who did it, and with what data."))
                        .font(.subheadline).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                tarjetaCopias
                tarjetas
            }
            .padding(Esp.panel)
        }
        .background(Color(.systemGroupedBackground))
    }

    private var tarjetaCopias: some View {
        Tarjeta {
            VStack(alignment: .leading, spacing: 8) {
                Text(L.t("El registro guarda copias, no referencias", "The log keeps copies, not references"))
                    .font(.subheadline.weight(.semibold))
                Text(L.t("Cada apunte se queda con el nombre y el folio tal como eran en ese momento, así que sigue diciendo la verdad aunque la fila de la que habla ya no exista. Nada de lo que hay aquí se edita ni se borra: es lo que hace que sirva de registro.",
                         "Each entry keeps the name and folio exactly as they were at that moment, so it still tells the truth even if the row it refers to no longer exists. Nothing here is edited or deleted: that's what makes it a log."))
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                // **«Por revisar» lleva a Por revisar.** Iba pintado de
                // enlace y no se podía tocar (QA, 12-oct). Solo es enlace para
                // quien ve Tesorería: a la secretaria la pestaña no le existe.
                if veRevisar {
                    Button {
                        nav?.seccion = "porRevisar"
                        nav?.pestana = .revisar
                    } label: {
                        // Interpolación en vez de `Text + Text`, deprecado en iOS 26.
                        Text("\(Text(L.t("Lo que falta por hacer no vive aquí, sino en ", "What's left to do doesn't live here, but in ")).foregroundStyle(.secondary))\(Text(L.t("Por revisar", "To review")).fontWeight(.semibold).foregroundStyle(Paleta.enlace))")
                            .font(.caption)
                            .multilineTextAlignment(.leading)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var veRevisar: Bool {
        Permisos(rol: sesion?.perfil.rol ?? .administrador, iglesia: cfg.config).ve(.tesoreria)
    }

    private var tarjetas: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            tarjetaConteo(L.t("Apuntes", "Entries"), vm.totalCount, Paleta.brand, .primary)
            // Solo las áreas que este rol ve: a la secretaria le enseñaba
            // «Tesorería 0», un área que su registro ni siquiera lee.
            if vm.areas.contains(.tesoreria) {
                tarjetaConteo(L.t("Tesorería", "Treasury"), vm.tesoreriaCount, Paleta.brand, Paleta.brand)
            }
            if vm.areas.contains(.secretaria) {
                tarjetaConteo(L.t("Secretaría", "Secretary"), vm.secretariaCount, morado, .primary)
            }
            tarjetaConteo(L.t("Notas a mano", "Manual notes"), vm.notasCount, Paleta.aviso, Paleta.aviso)
        }
    }

    private func tarjetaConteo(_ label: String, _ n: Int, _ acento: Color, _ colorNum: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text("\(n)").font(.system(size: 28, weight: .bold, design: .rounded))
                .foregroundStyle(colorNum).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Esp.tarjeta)
        .background(Color(.secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(alignment: .top) {
            RoundedRectangle(cornerRadius: 2).fill(acento).frame(height: 3).padding(.horizontal, Esp.chip)
        }
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(.separator.opacity(0.6), lineWidth: 0.5))
    }
}

// MARK: - iPad ancho · handoff 7 (4n)

/// Cómo se enseña un apunte en la fila de vuelo y en su ficha: la cápsula de
/// lo que pasó, de qué habla, de qué tipo es y, si la tiene, la cifra. Sale de
/// `tipo` + `datos`, como la frase: el apunte guarda claves, no textos.
private struct ResumenApunte {
    let capsula: String
    let colorCapsula: Color
    let icono: String
    let titulo: String
    let subtitulo: String
    let tipo: String
    let monto: String?
    let tachado: Bool
    let folio: String?
    /// Las filas de «Lo que se guardó», en orden. Solo las que el apunte trae.
    let guardado: [(String, String)]
    /// El corte del que habla, si lo guardó: «Abrir el corte».
    let corteId: String?
}

extension RegistroView {

    /// Los apuntes visibles por mes: «OCTUBRE 2026».
    var gruposPorMes: [(titulo: String, apuntes: [Apunte])] {
        let f = L.formateador("LLLL yyyy")
        var orden: [String] = []
        var mapa: [String: [Apunte]] = [:]
        for a in vm.visibles {
            let mes = f.string(from: a.creadoEn).uppercased()
            if mapa[mes] == nil { orden.append(mes) }
            mapa[mes, default: []].append(a)
        }
        return orden.map { ($0, mapa[$0] ?? []) }
    }

    /// **Los filtros a la vista**, como en el handoff. En la columna de 320 pt
    /// no cabían y se recogieron en un menú (`2f3d53f`); la columna ancha sí
    /// los aguanta, y el menú de la barra se queda igual.
    var chipsFiltro: some View {
        // Con letra grande no cabe: se desliza en vez de cortarse.
        ViewThatFits(in: .horizontal) {
            segmentadoFiltro
            ScrollView(.horizontal) { segmentadoFiltro }.scrollIndicators(.hidden)
        }
        .padding(.horizontal, Esp.hueco)
        .padding(.vertical, 6)
        // Un filtro que deja fuera al apunte abierto lo cambia por el primero
        // que sí se ve: la ficha enseñaba uno que ya no estaba en la lista.
        .onChange(of: vm.filtro) { _, _ in
            if !vm.visibles.contains(where: { $0.id == vm.seleccionId }) {
                vm.seleccionId = vm.visibles.first?.id
            }
        }
    }

    private var segmentadoFiltro: some View {
        // Un segmentado en una sola cápsula, como el del handoff: cuatro
        // cápsulas de cristal sueltas no cabían y cortaban «Tesor…».
        HStack(spacing: 0) {
            ForEach(vm.filtrosVisibles()) { f in
                let activa = vm.filtro == f
                Button { vm.filtro = f } label: {
                    HStack(spacing: 4) {
                        Text(f.etiqueta).fontWeight(activa ? .semibold : .regular)
                        Text("\(vm.count(f))").foregroundStyle(.secondary).monospacedDigit()
                    }
                    .font(.subheadline).lineLimit(1).fixedSize()
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .frame(maxWidth: .infinity)
                    .background {
                        if activa {
                            Capsule().fill(Color(.secondarySystemGroupedBackground))
                                .shadow(color: .black.opacity(0.08), radius: 2, y: 1)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(activa ? .isSelected : [])
            }
        }
        .padding(3)
        .glassEffect(.regular, in: .capsule)
    }

    private func resumen(_ a: Apunte) -> ResumenApunte {
        let d = a.datos
        func v(_ k: String...) -> String? {
            for c in k { if let x = d[c], !x.isEmpty { return x } }
            return nil
        }
        // «$930.00 USD» → «$930.00»: la moneda de la iglesia no hace falta
        // repetirla; otra distinta sí se queda.
        func cifra(_ s: String?) -> String? {
            guard let s else { return nil }
            let sufijo = " \(Money.codigo)"
            return s.hasSuffix(sufijo) ? String(s.dropLast(sufijo.count)) : s
        }
        let dispositivo = a.dispositivo.map { [(L.t("Dispositivo", "Device"), $0)] } ?? []
        let deposito = L.t("Depósito", "Deposit")
        let corteDeDeposito = L.t("Corte de depósito", "Deposit batch")
        func filasCorte(_ extra: [(String, String)] = []) -> [(String, String)] {
            var f: [(String, String)] = [(L.t("Corte", "Batch"), v("corte") ?? "—")]
            if let n = v("movimientos") {
                f.append((L.t("Entradas", "Entries"), [n, cifra(v("monto"))].compactMap { $0 }.joined(separator: " · ")))
            }
            if let p = v("primeraFirma") { f.append((L.t("Primera firma", "First signature"), p)) }
            return f + extra + dispositivo
        }
        switch a.tipo {
        case .movEliminado:
            let tipoGuardado: String? = {
                switch v("tipoMovimiento") {
                case "ingreso": return L.t("Ingreso", "Income")
                case "gasto":   return L.t("Gasto", "Expense")
                default:        return nil
                }
            }()
            // Los apuntes de antes del 15-oct no guardaron si era ingreso o
            // gasto: dicen «Movimiento» y la fila de «Era un» no sale.
            let tipoMov = tipoGuardado ?? L.t("Movimiento", "Transaction")
            return ResumenApunte(
                capsula: L.t("Eliminado", "Deleted"), colorCapsula: Paleta.negativo, icono: "trash.fill",
                titulo: v("concepto") ?? "—", subtitulo: tipoMov, tipo: L.t("Movimiento", "Transaction"),
                monto: cifra(v("monto")), tachado: true, folio: v("folio"),
                guardado: [(L.t("Concepto", "Description"), v("concepto") ?? "—"),
                           (L.t("Monto", "Amount"), v("monto") ?? "—"),
                           ("Folio", v("folio") ?? "—")]
                    + (tipoGuardado.map { [(L.t("Era un", "It was"), $0)] } ?? []) + dispositivo,
                corteId: nil)
        case .mesCerrado, .mesFirmado, .mesDevuelto, .mesReabierto, .mesVueltoACerrar, .mesUnaFirma:
            let e = a.estiloDelCierre
            return ResumenApunte(
                capsula: e.capsula, colorCapsula: e.pide ? Paleta.aviso : Paleta.brand, icono: e.simbolo,
                titulo: a.texto, subtitulo: "", tipo: L.t("Cierre de mes", "Month-end close"),
                monto: nil, tachado: false, folio: nil, guardado: a.guardadoLegible.map { ($0.etiqueta, $0.valor) }, corteId: nil)
        case .noEntroDescartado:
            return ResumenApunte(
                capsula: L.t("No entró", "Didn’t go in"), colorCapsula: .secondary, icono: "lock",
                titulo: a.texto, subtitulo: "", tipo: L.t("Mes cerrado", "Closed month"),
                monto: nil, tachado: false, folio: nil, guardado: a.guardadoLegible.map { ($0.etiqueta, $0.valor) }, corteId: nil)
        case .recurrenteSaltado:
            return ResumenApunte(
                capsula: L.t("Mes sin registrar", "Month skipped"), colorCapsula: .secondary,
                icono: "arrow.trianglehead.2.clockwise.rotate.90",
                titulo: a.texto, subtitulo: "", tipo: L.t("Recurrente", "Recurring"),
                monto: nil, tachado: false, folio: nil, guardado: a.guardadoLegible.map { ($0.etiqueta, $0.valor) }, corteId: nil)
        case .presupuestoReabierto:
            return ResumenApunte(
                capsula: L.t("Presupuesto reabierto", "Budget reopened"), colorCapsula: Paleta.brand,
                icono: "gauge.with.dots.needle.33percent",
                titulo: L.t("Presupuesto \(v("anio") ?? "—")", "\(v("anio") ?? "—") budget"),
                subtitulo: L.t("Vuelve a borrador", "Back to draft"),
                tipo: L.t("Presupuesto", "Budget"), monto: nil, tachado: false, folio: nil,
                guardado: [(L.t("Año", "Year"), v("anio") ?? "—"),
                           (L.t("Aprobado el", "Approved on"), v("aprobadoEn").map(Fechas.diaLegible) ?? "—")] + dispositivo,
                corteId: nil)
        case .traspasoEliminado:
            let de = v("de") ?? "—", aFondo = v("a") ?? "—"
            return ResumenApunte(
                capsula: L.t("Traspaso eliminado", "Transfer deleted"), colorCapsula: Paleta.brand,
                icono: "arrow.left.arrow.right",
                titulo: "\(de) → \(aFondo)", subtitulo: L.t("Traspaso entre fondos", "Transfer between funds"),
                tipo: L.t("Traspaso", "Transfer"), monto: cifra(v("monto")), tachado: true, folio: nil,
                guardado: [(L.t("De", "From"), de), (L.t("A", "To"), aFondo),
                           (L.t("Monto", "Amount"), v("monto") ?? "—"),
                           (L.t("Fecha", "Date"), v("fecha").map(Fechas.diaLegible) ?? "—")]
                    + (v("motivo").map { [(L.t("Motivo", "Reason"), $0)] } ?? []) + dispositivo,
                corteId: nil)
        case .corteEntregado:
            return ResumenApunte(
                capsula: L.t("Salió de la caja", "Left the cash box"), colorCapsula: Paleta.brand, icono: "tray.and.arrow.up.fill",
                titulo: v("corte") ?? "—", subtitulo: corteDeDeposito, tipo: deposito,
                monto: cifra(v("monto")), tachado: false, folio: nil, guardado: filasCorte(), corteId: v("corteId"))
        case .corteDepositado:
            return ResumenApunte(
                capsula: L.t("En el banco", "At the bank"), colorCapsula: Paleta.brand, icono: "building.columns.fill",
                titulo: v("corte") ?? "—", subtitulo: corteDeDeposito, tipo: deposito,
                monto: cifra(v("monto")), tachado: false, folio: nil, guardado: filasCorte(), corteId: v("corteId"))
        case .segundaFirma:
            let modo: String? = {
                switch v("modo") {
                case "conteo":   return L.t("contó el dinero", "counted the money")
                case "revision": return L.t("revisó el registro", "reviewed the record")
                default:         return nil
                }
            }()
            let cuando = L.formateador(L.t("d MMM, h:mm a", "MMM d, h:mm a")).string(from: a.creadoEn)
                .replacingOccurrences(of: ".", with: "")
            return ResumenApunte(
                capsula: L.t("Segunda firma", "Second signature"), colorCapsula: Paleta.brand, icono: "checkmark.circle.fill",
                titulo: v("corte") ?? "—", subtitulo: [corteDeDeposito, modo].compactMap { $0 }.joined(separator: " · "),
                tipo: deposito, monto: cifra(v("monto")), tachado: false, folio: nil,
                guardado: filasCorte([(L.t("Segunda firma", "Second signature"),
                                       "\(v("firmante", "quien") ?? "—") · \(cuando)")]),
                corteId: v("corteId"))
        case .descuadre:
            return ResumenApunte(
                capsula: L.t("No cuadró", "Didn't match"), colorCapsula: Paleta.negativo, icono: "exclamationmark.triangle.fill",
                titulo: v("corte") ?? "—", subtitulo: corteDeDeposito, tipo: deposito,
                monto: cifra(v("monto")), tachado: false, folio: nil,
                guardado: filasCorte([(L.t("Se contaron", "Counted"), v("contado") ?? "—")]),
                corteId: v("corteId"))
        case .estadoMiembro:
            let de = Apunte.estadoLeido(v("de") ?? "—"), aEstado = Apunte.estadoLeido(v("a") ?? "—")
            return ResumenApunte(
                capsula: L.t("Cambio de estado", "Status change"), colorCapsula: Paleta.morado, icono: "person.fill",
                titulo: v("nombre") ?? "—", subtitulo: "\(de) → \(aEstado)", tipo: L.t("Miembro", "Member"),
                monto: nil, tachado: false, folio: nil,
                guardado: [(L.t("Nombre", "Name"), v("nombre") ?? "—"), (L.t("Antes", "Before"), de),
                           (L.t("Después", "After"), aEstado)] + dispositivo,
                corteId: nil)
        case .bajaMiembro:
            let motivo = Apunte.motivoLeido(v("motivo") ?? "")
            return ResumenApunte(
                capsula: L.t("Baja", "Removed"), colorCapsula: Paleta.morado, icono: "person.fill.xmark",
                titulo: v("nombre") ?? "—", subtitulo: motivo, tipo: L.t("Miembro", "Member"),
                monto: nil, tachado: false, folio: nil,
                guardado: [(L.t("Nombre", "Name"), v("nombre") ?? "—"), (L.t("Motivo", "Reason"), motivo)] + dispositivo,
                corteId: nil)
        case .cartaEmitida:
            return ResumenApunte(
                capsula: L.t("Carta", "Letter"), colorCapsula: Paleta.morado, icono: "envelope.fill",
                titulo: v("destinatario", "nombre") ?? "—", subtitulo: L.t("Carta emitida", "Letter issued"),
                tipo: L.t("Carta", "Letter"), monto: nil, tachado: false, folio: v("folio"),
                guardado: [(L.t("Para", "To"), v("destinatario", "nombre") ?? "—"), ("Folio", v("folio") ?? "—")] + dispositivo,
                corteId: nil)
        case .actaCerrada:
            return ResumenApunte(
                capsula: L.t("Acta cerrada", "Minutes closed"), colorCapsula: Paleta.morado, icono: "doc.text.fill",
                titulo: v("titulo") ?? (v("folio").map { L.t("Acta \($0)", "Minutes \($0)") } ?? "—"),
                subtitulo: L.t("Acta", "Minutes"), tipo: L.t("Acta", "Minutes"),
                monto: nil, tachado: false, folio: v("folio"),
                guardado: [(L.t("Título", "Title"), v("titulo") ?? "—"), ("Folio", v("folio") ?? "—")] + dispositivo,
                corteId: nil)
        case .nota:
            return ResumenApunte(
                capsula: L.t("Nota", "Note"), colorCapsula: Paleta.aviso, icono: "square.and.pencil",
                titulo: a.cuerpo, subtitulo: a.area.etiqueta, tipo: L.t("Nota", "Note"),
                monto: nil, tachado: false, folio: nil,
                guardado: [(L.t("La verán", "Seen by"), a.area == .general ? L.t("Todos", "Everyone") : a.area.etiqueta)],
                corteId: nil)
        }
    }

    /// «Lun 12 oct · 7:31 PM» (con el año en la ficha).
    private func fechaApunte(_ a: Apunte, conAnio: Bool) -> String {
        let f = L.formateador(conAnio ? L.t("EEE d MMM yyyy", "EEE, MMM d, yyyy") : L.t("EEE d MMM", "EEE, MMM d"))
            .string(from: a.creadoEn).replacingOccurrences(of: ".", with: "")
        return f.prefix(1).uppercased() + f.dropFirst() + " · " + a.hora
    }

    private func tonoFila(_ a: Apunte) -> Color {
        if a.esNota { return Paleta.aviso }
        if a.esAlerta { return Paleta.negativo }
        return a.area == .secretaria ? Paleta.morado : Paleta.brand
    }

    // MARK: Fila

    func filaAncha(_ a: Apunte) -> some View {
        let r = resumen(a)
        let sel = a.id == vm.seleccionId
        let tono = tonoFila(a)
        return Button {
            vm.seleccionId = a.id
            abierto = a
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Text(fechaApunte(a, conAnio: false)).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                        Spacer(minLength: 6)
                        Pill(texto: r.capsula, color: r.colorCapsula)
                    }
                    HStack(alignment: .center, spacing: 12) {
                        Image(systemName: r.icono).font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(tono)
                            .frame(width: 38, height: 38).background(tono.opacity(0.14), in: Circle())
                        VStack(alignment: .leading, spacing: 1) {
                            Text(r.titulo).font(.title3.weight(.bold)).lineLimit(2)
                            Text(r.subtitulo).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 6)
                        if let m = r.monto {
                            Text(m).font(.title3.weight(.bold)).monospacedDigit()
                                .strikethrough(r.tachado)
                                .foregroundStyle(r.tachado ? .secondary : .primary)
                                .lineLimit(1).fixedSize()
                        }
                    }
                }
                .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 10)
                HStack(alignment: .top, spacing: 12) {
                    datoFranja("Folio", r.folio ?? "—", tono)
                    datoFranja(L.t("Hizo", "By"), a.autor, tono).frame(maxWidth: .infinity, alignment: .leading)
                    datoFranja(L.t("Tipo", "Type"), r.tipo, tono)
                }
                .padding(.horizontal, 16).padding(.vertical, 8)
                .background(tono.opacity(0.08))
            }
            .background(Paleta.superficieFila)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay {
                if sel {
                    RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Paleta.brand, lineWidth: 2)
                }
            }
            .padding(.horizontal, Esp.hueco)
            .padding(.bottom, Esp.hueco)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(sel ? .isSelected : [])
    }

    private func datoFranja(_ clave: String, _ valor: String, _ tono: Color) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(clave).font(.caption.weight(.semibold)).foregroundStyle(tono)
            Text(valor).font(.subheadline.weight(.semibold)).lineLimit(1)
        }
    }

    // MARK: Ficha

    func fichaAncha(_ a: Apunte) -> some View {
        let r = resumen(a)
        let tono = tonoFila(a)
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // Cabecera con franja, como las fichas del handoff 7.
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 8) {
                            Text(fechaApunte(a, conAnio: true)).font(.body).foregroundStyle(.secondary).lineLimit(1)
                            Spacer(minLength: 8)
                            Pill(texto: a.area == .general ? L.t("Todos", "Everyone") : a.area.etiqueta, color: .secondary)
                            Pill(texto: r.capsula, color: r.colorCapsula)
                        }
                        RenglonCabecera {
                            HStack(alignment: .center, spacing: 14) {
                                Image(systemName: r.icono).font(.system(size: 22, weight: .semibold))
                                    .foregroundStyle(tono)
                                    .frame(width: 56, height: 56).background(tono.opacity(0.14), in: Circle())
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(r.titulo).font(.title.weight(.heavy)).lineLimit(a.esNota ? 6 : 2)
                                        .minimumScaleFactor(0.8).fixedSize(horizontal: false, vertical: true)
                                    Text(r.subtitulo).font(.body).foregroundStyle(.secondary).lineLimit(2)
                                }
                            }
                            // Sin monto (una nota) la cifra es un hueco de ancho
                            // cero: el nombre se queda con todo el renglón.
                            if let m = r.monto {
                                Text(m).font(.system(size: 36, weight: .bold, design: .rounded)).monospacedDigit()
                                    .strikethrough(r.tachado)
                                    .foregroundStyle(r.tachado ? .secondary : .primary)
                                    .lineLimit(1)
                            } else {
                                Color.clear.frame(width: 0, height: 0)
                            }
                        }
                    }
                    .padding(.horizontal, 22).padding(.top, 20).padding(.bottom, 18)
                    HStack(alignment: .top, spacing: 16) {
                        datoCabecera("Folio", r.folio ?? "—", tono)
                        datoCabecera(L.t("Hizo", "By"), a.autor, tono)
                        datoCabecera(L.t("Tipo", "Type"), r.tipo, tono)
                    }
                    .padding(.horizontal, 22).padding(.vertical, 12)
                    .background(tono.opacity(0.10))
                }
                .background(Color(.secondarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))

                // Lo que se guardó: las claves del apunte, una por fila.
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Text(L.t("LO QUE SE GUARDÓ", "WHAT WAS SAVED"))
                            .font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                        Spacer()
                        Text(L.t("Copia del ", "Copy from ")
                             + L.formateador(L.t("d MMM, h:mm a", "MMM d, h:mm a")).string(from: a.creadoEn)
                                .replacingOccurrences(of: ".", with: ""))
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    .padding(.bottom, 6)
                    ForEach(Array(r.guardado.enumerated()), id: \.offset) { i, f in
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text(f.0).font(.body).foregroundStyle(.secondary)
                                .frame(width: 150, alignment: .leading)
                            Text(f.1).font(.body).fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.vertical, 10)
                        .overlay(alignment: .top) { if i > 0 { Divider() } }
                    }
                }
                .padding(.horizontal, 22).padding(.vertical, 16)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 24, style: .continuous))

                // Copia, no enlace: el porqué y, si guardó su corte, ir a él.
                HStack(alignment: .center, spacing: 14) {
                    Image(systemName: "doc.on.doc").foregroundStyle(.secondary)
                    Text(L.t("Es una copia de cómo estaba en ese momento, no un enlace: sigue siendo cierta aunque \(r.corteId != nil ? "el corte" : "lo que nombra") cambie o se elimine. Nada aquí se edita ni se borra.",
                             "It's a copy of how things were at that moment, not a link: it stays true even if \(r.corteId != nil ? "the batch" : "what it names") changes or is deleted. Nothing here is edited or deleted."))
                        .font(.subheadline).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let id = r.corteId, OfflineDepositosRepository.existeCorte(id) {
                        Button(L.t("Abrir el corte", "Open the batch")) {
                            nav?.corteDestacado = id
                            nav?.seccion = "depositos"
                            nav?.pestana = .tesoreria
                        }
                        .fontWeight(.semibold)
                        .buttonStyle(.glass).tint(Paleta.brand)
                    }
                }
                .padding(16)
                .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 20, style: .continuous))

            }
            .padding(Esp.panel)
        }
        .background(Color(.systemGroupedBackground))
    }

    private func datoCabecera(_ clave: String, _ valor: String, _ tono: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(clave).font(.footnote.weight(.semibold)).foregroundStyle(tono).lineLimit(1)
            Text(valor).font(.body.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Teléfono · handoff 8 (6a y 7a)

/// **Los filtros del teléfono, por lo que pasó.** El diseño pedía Eliminados,
/// Editados, Depósitos y Creados, pero el registro no anota ediciones ni altas:
/// van los que sí existen (Iván, 15-oct). Cada apunte cae en uno solo.
private enum AccionRegistro: CaseIterable, Identifiable {
    case todo, eliminados, depositos, membresia, cartasYActas, notas, cierres
    var id: Self { self }

    var etiqueta: String {
        switch self {
        case .todo:         return L.t("Todo", "All")
        case .eliminados:   return L.t("Eliminados", "Deleted")
        case .depositos:    return L.t("Depósitos", "Deposits")
        case .membresia:    return L.t("Membresía", "Membership")
        case .cartasYActas: return L.t("Cartas y actas", "Letters & minutes")
        case .notas:        return L.t("Notas", "Notes")
        case .cierres:      return L.t("Cierres de mes", "Month-end closes")
        }
    }

    func incluye(_ t: TipoSuceso) -> Bool {
        switch self {
        case .todo:         return true
        case .eliminados:   return t == .movEliminado
        case .depositos:    return [.corteEntregado, .corteDepositado, .segundaFirma, .descuadre].contains(t)
        case .membresia:    return t == .estadoMiembro || t == .bajaMiembro
        case .cartasYActas: return t == .cartaEmitida || t == .actaCerrada
        case .notas:        return t == .nota
        case .cierres:      return t.esDelCierre
        }
    }
}

extension RegistroView {

    /// Los del filtro de área y el de acción, por mes.
    fileprivate var gruposTelefono: [(titulo: String, apuntes: [Apunte])] {
        let f = L.formateador("LLLL yyyy")
        var orden: [String] = []
        var mapa: [String: [Apunte]] = [:]
        for a in vm.visibles where accion.incluye(a.tipo) {
            let mes = f.string(from: a.creadoEn).uppercased()
            if mapa[mes] == nil { orden.append(mes) }
            mapa[mes, default: []].append(a)
        }
        return orden.map { ($0, mapa[$0] ?? []) }
    }

    /// **Una fila de cápsulas, con su número.** Solo las que tienen algo
    /// —a la secretaria no le salen Eliminados ni Depósitos—, salvo «Todo» y
    /// la elegida, que no puede desaparecer bajo el dedo.
    fileprivate var chipsAccion: some View {
        let cuentas = Dictionary(grouping: vm.visibles) { a in
            AccionRegistro.allCases.dropFirst().first { $0.incluye(a.tipo) } ?? .todo
        }.mapValues(\.count)
        let opciones = AccionRegistro.allCases
            .filter { $0 == .todo || $0 == accion || (cuentas[$0] ?? 0) > 0 }
            .map { (id: $0, etiqueta: $0.etiqueta, n: $0 == .todo ? vm.visibles.count : (cuentas[$0] ?? 0)) }
        return FilaCapsulasFiltro(opciones: opciones, elegida: $accion)
    }

    /// El tono de la franja: rojo si se quitó dinero o no cuadró, verde si
    /// salió de la caja, llegó al banco o se firmó, el de aviso en una nota y
    /// gris en lo de Secretaría.
    private func tonoFranja(_ a: Apunte) -> TonoFranja {
        switch a.tipo {
        case .movEliminado, .descuadre: return .rojo
        case .corteEntregado, .corteDepositado, .segundaFirma, .mesCerrado, .mesFirmado, .mesVueltoACerrar, .mesUnaFirma: return .verde
        case .mesDevuelto, .mesReabierto: return .aviso
        case .nota: return .aviso
        default: return .gris
        }
    }

    /// La tarjeta de Ingresos y Gastos para un apunte: fecha y lo que pasó
    /// arriba, el nombre de lo que habla en grande y la cifra al lado, y en la
    /// franja folio, quién y de qué tipo.
    fileprivate func tarjetaApunte(_ a: Apunte, enLaFicha: Bool = false) -> some View {
        let r = resumen(a)
        // Lo eliminado ya no cuenta: icono y cifra en gris, como el diseño.
        let gris = a.tipo == .movEliminado
        return TarjetaLista(
            cabecera: fechaApunte(a, conAnio: enLaFicha),
            capsulas: [CapsulaTarjeta(texto: r.capsula, color: r.colorCapsula)],
            icono: IconoTarjeta(simbolo: r.icono, color: gris ? CapsulaTarjeta.grisTerminal : r.colorCapsula),
            titulo: r.titulo,
            detalle: r.subtitulo.isEmpty ? nil : r.subtitulo,
            cifra: r.monto,
            colorCifra: r.tachado ? .secondary : .primary,
            franja: [.init(rotulo: "Folio", valor: r.folio ?? "—"),
                     .init(rotulo: L.t("Hizo", "By"), valor: a.autor),
                     .init(rotulo: L.t("Tipo", "Type"), valor: r.tipo)],
            tono: tonoFranja(a),
            // Una nota larga no se come la pantalla en la lista; entera, en su
            // ficha.
            renglonesTitulo: a.esNota && !enLaFicha ? 3 : nil
        ) {
            AnyView(accionesApunte(a, r, enLaFicha: enLaFicha))
        }
    }

    @ViewBuilder
    private func accionesApunte(_ a: Apunte, _ r: ResumenApunte, enLaFicha: Bool) -> some View {
        if !enLaFicha {
            Button { vm.seleccionId = a.id; abierto = a } label: {
                Label(L.t("Ver el apunte", "View entry"), systemImage: "doc.text.magnifyingglass")
            }
        }
        if let id = r.corteId, OfflineDepositosRepository.existeCorte(id) {
            Button { abrirCorte(id) } label: {
                Label(L.t("Abrir el corte", "Open the batch"), systemImage: "banknote")
            }
        }
        Button { UIPasteboard.general.string = a.texto } label: {
            Label(L.t("Copiar el texto", "Copy text"), systemImage: "doc.on.doc")
        }
    }

    private func abrirCorte(_ id: String) {
        nav?.corteDestacado = id
        nav?.seccion = "depositos"
        nav?.pestana = .tesoreria
    }

    // MARK: Entrada (7a)

    /// **La entrada abre con la misma tarjeta de la lista**, y lo que explica
    /// el registro baja a una nota corta: era un párrafo en una tarjeta.
    fileprivate func entradaTelefono(_ a: Apunte) -> some View {
        let r = resumen(a)
        // La hora como la de la tarjeta de arriba (`a.hora`), no en otro formato.
        let cuando = L.formateador(L.t("d MMM yyyy", "MMM d, yyyy")).string(from: a.creadoEn)
            .replacingOccurrences(of: ".", with: "") + " · " + a.hora
        let filas = [(L.t("Área", "Area"), a.area == .general ? L.t("Todos", "Everyone") : a.area.etiqueta)]
            + r.guardado + [(L.t("Cuándo", "When"), cuando)]
        let pendientes = RevisarViewModel.compartido.porRevisarCount
        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                tarjetaApunte(a, enLaFicha: true)

                Text(L.t("LO QUE SE GUARDÓ", "WHAT WAS SAVED"))
                    .font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                    .padding(.horizontal, 6).padding(.top, 4)
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(filas.enumerated()), id: \.offset) { i, f in
                        HStack(alignment: .firstTextBaseline, spacing: 16) {
                            Text(f.0).foregroundStyle(.secondary)
                            Spacer(minLength: 0)
                            Text(f.1).fontWeight(.semibold).multilineTextAlignment(.trailing)
                        }
                        .padding(.vertical, 13)
                        .overlay(alignment: .top) { if i > 0 { Divider() } }
                    }
                    // La frase con la que se anotó, tal cual: es lo que leía la
                    // lista de antes y lo que guarda el web.
                    VStack(alignment: .leading, spacing: 4) {
                        Text(L.t("Texto original", "Original text"))
                            .font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                        Text(a.texto).font(.callout).fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 13).padding(.bottom, 16)
                    .overlay(alignment: .top) { Divider() }
                }
                .padding(.horizontal, 20).padding(.top, 2)
                .background(Paleta.superficieFila, in: RoundedRectangle(cornerRadius: 26, style: .continuous))

                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "lock.fill").foregroundStyle(.secondary).accessibilityHidden(true)
                    Text(L.t("Una copia congelada: guarda el nombre y el folio como eran, aunque lo que nombra ya no exista. No se puede editar ni borrar.",
                             "A frozen copy: it keeps the name and folio as they were, even if what it names no longer exists. It can't be edited or deleted."))
                        .font(.subheadline).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 6)

                // Solo quien ve Tesorería: a la secretaria la pestaña no le existe.
                if veRevisar {
                    Button {
                        nav?.seccion = "porRevisar"
                        nav?.pestana = .revisar
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "tray.fill").foregroundStyle(Paleta.brand)
                                .frame(width: 36, height: 36).background(Paleta.brandFill, in: Circle())
                            Text(L.t("Lo pendiente está en Por revisar", "Pending work is in To review"))
                                .fontWeight(.semibold).foregroundStyle(.primary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            if pendientes > 0 {
                                Text("\(pendientes)").font(.footnote.bold()).foregroundStyle(.white)
                                    .frame(minWidth: 22, minHeight: 22).padding(.horizontal, 3)
                                    .background(Color.red, in: Capsule())
                            }
                            Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 16).padding(.vertical, 12)
                        .background(Paleta.superficieFila, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(Esp.pantalla)
        }
        .background(Paleta.sueloLista(columna: false))
        .encabezadoNav(L.t("Entrada", "Entry"), L.t("Registro · solo lectura", "Log · read only"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ShareLink(item: a.texto) { Image(systemName: "square.and.arrow.up") }
                    .tint(Paleta.brand)
            }
        }
    }
}
