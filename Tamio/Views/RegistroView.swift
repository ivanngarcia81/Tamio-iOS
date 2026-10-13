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
                HStack(spacing: 0) {
                    listaColumna
                        .frame(width: Esp.columnaMaestra)
                    Divider()
                    if let a = vm.seleccion { apunteDetalle(a) } else { estadoVacio }
                }
            } else {
                listaColumna
                    .navigationDestination(item: $abierto) { a in
                        // **La ficha se busca por id, no se usa la copia que la abrió.**
                        // `abierto` guarda un VALOR, y un valor no cambia: lo
                        // que se edite o lo que llegue al sincronizar se veía
                        // en la lista y no en la ficha abierta encima. Lo vio
                        // Iván en su iPhone el 10-sep con un donativo cuya
                        // ficha decía "Folio P-9" —sin subir— mientras la lista
                        // y el servidor ya decían "Folio 9". Es el mismo
                        // remedio que ya usaban Depósitos y Membresía.
                        apunteDetalle(vm.todos.first { $0.id == a.id } ?? a)
                            .navigationTitle(L.t("Apunte", "Entry"))
                            .navigationBarTitleDisplayMode(.inline)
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
    private var listaColumna: some View {
        scrollApuntes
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
            .safeAreaBar(edge: .top, spacing: 0) { cabeceraRegistro }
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

    /// **Qué va en la barra: lo que estás viendo.**
    ///
    /// Los filtros ya no pueden volver aquí —viven en el menú de la barra de
    /// navegación desde `2f3d53f`, y devolverlos sería deshacer esa decisión—,
    /// pero la pantalla necesita una barra de verdad o el desvanecido no
    /// existe. Así que se reparte: **el botón dice lo que puedes CAMBIAR, y
    /// esta cápsula dice lo que estás VIENDO**.
    ///
    /// Va siempre, también con "Todo": una barra que aparece y desaparece deja
    /// el desvanecido funcionando a ratos, que es peor que no tenerlo porque el
    /// fallo solo sale en algunas posturas.
    private var cabeceraRegistro: some View {
        HStack(spacing: 8) {
            Text("\(vm.filtro.etiqueta) · \(vm.count(vm.filtro))")
                .font(.caption.weight(.medium))
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Esp.pantalla)
        .padding(.vertical, 8)
        // Cristal propio, por lo mismo que los pies de Membresía y Aportantes:
        // `safeAreaBar` no pinta, y el texto desnudo se peleaba con lo que
        // pasaba por debajo. Con la cápsula, el borde suave vuelve a bastar.
        .glassEffect(.regular, in: .capsule)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Esp.chip)
        .padding(.vertical, 6)
    }

    private var scrollApuntes: some View {
        ScrollViewReader { lector in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                    ForEach(vm.grupos, id: \.titulo) { grupo in
                        Section {
                            ForEach(grupo.apuntes) { fila($0).id($0.id) }
                        } header: {
                            encabezadoDia(grupo.titulo, grupo.apuntes.count)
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
            if vm.grupos.isEmpty {
                if vm.filtro != .todo {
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

    private func fila(_ a: Apunte) -> some View {
        let sel = a.id == vm.seleccionId
        return Button {
            vm.seleccionId = a.id
            abierto = a
        } label: {
            HStack(alignment: .top, spacing: 10) {
                Circle().fill(color(a)).frame(width: 7, height: 7).padding(.top, 6)
                VStack(alignment: .leading, spacing: 5) {
                    Text(a.texto).font(.subheadline).foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 6) {
                        if a.esNota {
                            // Con `L.t` como el resto: era el único `Text` de
                            // texto visible escrito a pelo en toda la carpeta
                            // de vistas, y con la app en inglés la píldora
                            // decía "NOTA" al lado de "Notes 2".
                            Text(L.t("NOTA", "NOTE")).font(.caption2.weight(.bold)).foregroundStyle(Paleta.aviso)
                                .padding(.horizontal, Esp.hueco).padding(.vertical, 1)
                                .background(Paleta.avisoFill, in: RoundedRectangle(cornerRadius: 4))
                        }
                        Text(meta(a)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 6)
            }
            // El mismo trato que `filaDeLista` da a las otras diez listas:
            // tarjeta redondeada sobre el suelo gris en los dos aparatos, con
            // los márgenes de la columna un escalón más estrechos.
            .padding(.horizontal, compacto ? Esp.fila : Esp.chip)
            .padding(.vertical, compacto ? 11 : 11 + Esp.aireColumna)
            .background(fondoFila(a, sel: sel),
                        in: RoundedRectangle(cornerRadius: Esp.radioFila, style: .continuous))
            .overlay(alignment: .leading) {
                if sel { Rectangle().fill(Paleta.brand).frame(width: 3) }
            }
            .clipShape(RoundedRectangle(cornerRadius: Esp.radioFila, style: .continuous))
            .padding(.horizontal, compacto ? Esp.pantalla : Esp.hueco)
            .padding(.bottom, Esp.hueco)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func meta(_ a: Apunte) -> String {
        a.esNota ? "\(a.autor) · \(a.area.etiqueta) · \(a.hora)" : "\(a.autor) · \(a.hora)"
    }

    private func color(_ a: Apunte) -> Color {
        if a.esNota { return Paleta.aviso }
        if a.esAlerta { return Paleta.negativo }
        return a.area == .tesoreria ? Paleta.brand : morado
    }

    private func fondoFila(_ a: Apunte, sel: Bool) -> Color {
        if sel { return Paleta.brandFill }
        if a.esNota { return Paleta.avisoFill }
        if a.esAlerta { return Paleta.negativoFill }
        // Sin tinte propio, la tarjeta blanca: en los dos aparatos, como en
        // las demás listas desde el 11-sep.
        return Paleta.superficieFila
    }

    // MARK: - Detalle de un apunte

    private func apunteDetalle(_ a: Apunte) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 8) {
                    if a.esNota { Pill(texto: L.t("Nota", "Note"), color: Paleta.aviso) }
                    else if let alerta = a.tipo.etiquetaAlerta { Pill(texto: alerta, color: Paleta.negativo) }
                    else { Pill(texto: a.area.etiqueta, color: color(a)) }
                    Spacer()
                    Text("\(a.fecha) · \(a.hora)").font(.caption).foregroundStyle(.secondary)
                }
                Text(a.texto).font(.title3.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)

                Tarjeta {
                    VStack(alignment: .leading, spacing: 0) {
                        TituloSeccion(texto: L.t("QUÉ QUEDÓ GUARDADO", "WHAT WAS SAVED"))
                            .padding(.bottom, 8)
                        FieldRow(label: L.t("Área", "Area"), value: a.area.etiqueta)
                        Divider()
                        FieldRow(label: L.t("Registrado por", "Logged by"), value: a.autor)
                        Divider()
                        FieldRow(label: L.t("Cuándo", "When"), value: "\(a.fecha) · \(a.hora)")
                        if let folio = a.folio {
                            Divider()
                            FieldRow(label: L.t("Folio (copia)", "Folio (copy)"), value: folio)
                        }
                    }
                }

                tarjetaCopias
            }
            .padding(Esp.panel)
        }
        .background(Color(.systemGroupedBackground))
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
