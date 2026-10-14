import SwiftUI

/// Pantalla Aportantes (Tesorería): lista de aportantes (Activos/Bajas/Todos)
/// con el total aportado por cada uno y el total general, + ficha con datos y
/// aportes. Layout adaptativo y seguro (sin el combo que colgaba la app).
struct MiembrosView: View {
    @State private var vm = MiembrosViewModel()
    @State private var abierto: Aportante?
    /// La única hoja de la pantalla. Ver `HojaAportante`.
    @State private var hoja: HojaAportante?
    /// Importar lo hace el importador de la raíz (`ImportarDatosIOS`): aquí
    /// solo se pide, como desde Ajustes › Datos o Membresía vacía.
    @Environment(Navegacion.self) private var navegacion
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?

    /// Dar de alta es de Secretaría. El tesorero llega aquí para registrar
    /// aportes, y a quien no tiene ficha le pone el nombre en el movimiento.
    private var puedeDarDeAlta: Bool { Permisos.vigentes(sesion).administraPadron }

    /// **Todas las hojas de esta pantalla, en un solo sitio.**
    ///
    /// Eran cinco `.sheet` y dos `.fileImporter` encadenados sobre la misma
    /// vista, y **varias presentaciones apiladas no conviven**: se abre la que
    /// SwiftUI decida y las demás no llegan a presentarse. Medido: tocar
    /// "Importar aportantes…" o "Importar aportes…" no abría NADA, ni en iPad
    /// ni en el teléfono —el menú se cerraba y ahí se quedaba la cosa—, así que
    /// no había forma de importar un CSV. Las dos primeras del montón —el alta
    /// y el compartir— sí funcionaban, que es lo que lo disimulaba.
    ///
    /// Es el mismo arreglo que ya tiene escrito `ServiciosView`: un `enum` y
    /// un `.sheet(item:)`.
    private enum HojaAportante: Identifiable {
        case nueva
        case editar(Aportante)
        case compartir(URL)
        /// La constancia anual pedida desde el ⋯ de la tarjeta del teléfono.
        case constancia(Aportante)

        var id: String {
            switch self {
            case .nueva:                    return "n"
            case .editar(let a):            return "e\(a.id)"
            case .compartir(let u):         return "c\(u.absoluteString)"
            case .constancia(let a):        return "k\(a.id)"
            }
        }
    }

    /// **La rama del teléfono.** Mismo criterio que en Ingresos/Gastos: no es
    /// "¿caben lista y detalle?" —eso lo decide el ancho— sino "¿los controles
    /// suben a la barra?", que solo tiene sentido en el teléfono. En iPad la
    /// barra es de la pantalla entera y el buscador acabaría lejos de la lista
    /// que filtra.
    private var compacto: Bool { sizeClass == .compact }

    var body: some View {
        pantalla
            .toolbar { barra }
            .sheet(item: $hoja) { item in
                switch item {
                case .nueva:
                    NuevoAportanteView(existente: nil) { a in Task { await vm.crear(a) } }
                case .editar(let a):
                    NuevoAportanteView(existente: a) { a in Task { await vm.actualizar(a) } }
                case .compartir(let url):
                    CompartirArchivo(url: url)
                case .constancia(let a):
                    DocumentoAportanteView(aportante: a, tipo: .constancia)
                }
            }
            .task { await vm.cargar() }
            .sincronizable { await vm.cargar() }
    }

    /// Teléfono: el título arriba, con el conteo de subtítulo; el filtro en el
    /// botón ≡ de la derecha y el buscador en el cajón que sale al bajar.
    /// iPad: título como las demás y los controles abajo, junto a la lista.
    ///
    /// **Era la única pantalla sin nombre en la barra.** El filtro «Activos
    /// (14)» ocupaba el sitio del título y la lupa del sistema gastaba una
    /// cápsula. Iván propuso (1-oct) lo mismo que ya resolvió Movimientos: la
    /// lupa al cajón y el filtro a un botón donde estaba ella.
    @ViewBuilder
    private var pantalla: some View {
        if compacto {
            columnas
                // **La lupa, en el cajón**: el campo aparece al tirar de la
                // lista hacia abajo y no gasta cápsula. Es la salida que
                // encontró Movimientos; lo que no funciona está medido allí
                // (`MovimientosView.pantalla`).
                .searchable(text: $vm.busqueda,
                            placement: .navigationBarDrawer(displayMode: .automatic),
                            prompt: Text(L.t("Buscar por nombre, email o ID fiscal",
                                             "Search by name, email or tax ID")))
                .navigationTitle(L.t("Aportantes", "Contributors"))
                // El conteo era la etiqueta del filtro; ahora que el filtro es
                // un icono, lo dice el subtítulo: ese número es lo que revela
                // que la lista está filtrada o buscada.
                .navigationSubtitle(subtituloConteo)
                .navigationBarTitleDisplayMode(.inline)
        } else {
            columnas
                .encabezadoNav(L.t("Aportantes", "Contributors"),
                               L.t("\(vm.activosCount) activos · \(vm.bajasCount) bajas",
                                   "\(vm.activosCount) active · \(vm.bajasCount) removed"))
                .navigationBarTitleDisplayMode(.large)
        }
    }

    private var columnas: some View {
        GeometryReader { geo in
            if geo.size.width >= Esp.anchoMaestroDetalle {
                HStack(spacing: 0) {
                    listaColumna
                        .frame(width: Esp.columnaLista(geo.size.width))
                    Divider()
                    if let a = vm.seleccion {
                        AportanteDetalle(a: a, onEditar: { hoja = .editar(a) })
                    } else {
                        ContentUnavailableView(L.t("Selecciona un aportante", "Select a contributor"),
                                               systemImage: "person.crop.circle")
                    }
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
                        let vigente = vm.items.first { $0.id == a.id } ?? a
                        AportanteDetalle(a: vigente, onEditar: { hoja = .editar(vigente) })
                            .navigationTitle(a.nombre)
                            .navigationBarTitleDisplayMode(.inline)
                    }
            }
        }
    }

    // MARK: - Barra

    @ToolbarContentBuilder
    private var barra: some ToolbarContent {
        // **El título vuelve al centro.** Lo ocupaba el filtro como menú
        // («Activos (14)»), y con la lupa del sistema a la derecha no quedaba
        // sitio para el nombre de la pantalla.
        //
        // Archivo a la izquierda, junto al botón de volver: se usa una vez
        // cada mucho. A la derecha, el filtro y el `+` en UNA cápsula, como
        // en Movimientos: separados, el sistema tira la última sin avisar.
        if compacto {
            ToolbarItem(placement: .topBarLeading) { menuArchivo }
            ToolbarItemGroup(placement: .topBarTrailing) {
                menuFiltro
                if puedeDarDeAlta { botonNuevo }
            }
        } else {
            ToolbarItem(placement: .topBarTrailing) { menuArchivo }
            if puedeDarDeAlta {
                ToolbarSpacer(.fixed, placement: .topBarTrailing)
                ToolbarItem(placement: .topBarTrailing) { botonNuevo }
            }
        }
    }

    /// «14 activos», «3 bajas», «17 en total»: lo que se está viendo.
    private var subtituloConteo: String {
        let n = vm.itemsFiltrados.count
        switch vm.filtro {
        case .activos: return L.t("\(n) activos", "\(n) active")
        case .bajas:   return L.t("\(n) bajas", "\(n) removed")
        case .todos:   return L.t("\(n) en total", "\(n) total")
        }
    }

    private var botonNuevo: some View {
        Button { hoja = .nueva } label: {
            Label(L.t("Nuevo", "New"), systemImage: "plus")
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

    /// **En el teléfono, menú; en iPad, segmentado.** Medido en pantalla: con
    /// el botón de volver, Archivo, el `+` y la lupa, un segmentado de tres
    /// opciones se parte en "Act… Re… All", que no dice ninguna de las tres.
    ///
    /// **Desde el 1-oct, un icono ≡ en la barra**, el mismo de los filtros de
    /// Movimientos, y no una etiqueta en el sitio del título. Con Activos —lo
    /// de siempre— va sin marca; con Bajas o Todos se tiñe de verde y lleva el
    /// 1, para que una lista distinta de la de siempre se explique sola.
    private var menuFiltro: some View {
        Menu {
            // **El año y el total encabezan el menú.** Eran el pie, y el pie se
            // fue del teléfono. Aquí no estorban y siguen juntos: el total es
            // del año que está escrito a su lado, y leerlos separados sería
            // peor que no leerlos.
            Section(L.t("\(String(vm.anio)) · \(Money.fmt(vm.total)) \(Money.codigo)",
                        "\(String(vm.anio)) · \(Money.fmt(vm.total)) \(Money.codigo)")) {
                ForEach(Self.filtros, id: \.0) { valor, nombre in
                    Button { vm.filtro = valor } label: {
                        if vm.filtro == valor { Label(nombre, systemImage: "checkmark") }
                        else { Text(nombre) }
                    }
                }
            }
        } label: {
            // Sin cristal propio: en `.topBarTrailing` la cápsula la pone el
            // sistema, y una nuestra encima da la doble (ver `botonNuevo`).
            HStack(spacing: 5) {
                Image(systemName: "line.3.horizontal.decrease")
                if filtrado {
                    Text("1")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(Paleta.sobreRelleno)
                        .frame(minWidth: 16, minHeight: 16)
                        .background(Paleta.brand, in: Circle())
                }
            }
            .font(.subheadline.weight(.medium))
        }
        .tint(filtrado ? Paleta.brand : nil)
        .accessibilityLabel(L.t("Filtro: \(Self.nombreFiltro(vm.filtro))",
                                "Filter: \(Self.nombreFiltro(vm.filtro))"))
    }

    /// Activos es lo que la pantalla enseña por omisión; lo demás es filtro.
    private var filtrado: Bool { vm.filtro != .activos }

    /// Un solo sitio con los tres nombres: el menú del teléfono y el segmentado
    /// del iPad los leían por separado y podían separarse sin que nadie lo
    /// decidiera.
    private static var filtros: [(FiltroMiembro, String)] {
        [(.activos, L.t("Activos", "Active")),
         (.bajas, L.t("Bajas", "Removed")),
         (.todos, L.t("Todos", "All"))]
    }

    private static func nombreFiltro(_ f: FiltroMiembro) -> String {
        filtros.first { $0.0 == f }?.1 ?? ""
    }

    /// **Un `Picker(.segmented)` no es de cristal.** Dibuja el fondo opaco de
    /// UIKit, y dentro de una `safeAreaBar` —que no pone cápsula ninguna— eso
    /// es un rectángulo gris flotando sobre el material. Se sustituye por
    /// cápsulas en un `GlassEffectContainer`, que además se funden entre sí al
    /// estar cerca. Misma vuelta que ya dieron Agenda, Servicios y Membresía.
    ///
    /// Solo se veía en iPad: en el teléfono este control no se dibuja.
    private var pickerFiltro: some View {
        GlassEffectContainer(spacing: Esp.hueco) {
            HStack(spacing: Esp.hueco) {
                ForEach(Self.filtros, id: \.0) { valor, nombre in
                    chipFiltroVista(valor, nombre)
                }
            }
        }
    }

    /// El elegido va `.glassProminent` con la marca: en un "elige uno", el
    /// relleno es lo único que dice cuál está activo. **Los NO elegidos se
    /// destiñen a `.primary`**: `.glass` hereda el tinte del TabView y salían
    /// todos en verde, que es la trampa que dejó escrita `chipVista` de
    /// Agenda. Con `.tint` y no con `.foregroundStyle`, que el estilo de botón
    /// pinta encima.
    @ViewBuilder
    private func chipFiltroVista(_ valor: FiltroMiembro, _ nombre: String) -> some View {
        let activa = vm.filtro == valor
        // Dos ramas y no un `buttonStyle` condicional: los estilos de botón no
        // son un valor que se pueda elegir en línea.
        if activa {
            Button { vm.filtro = valor } label: { etiquetaFiltro(nombre, activa: true) }
                .buttonStyle(.glassProminent)
                .tint(Paleta.brand)
                .accessibilityAddTraits(.isSelected)
        } else {
            Button { vm.filtro = valor } label: { etiquetaFiltro(nombre, activa: false) }
                .buttonStyle(.glass)
                .tint(Color.primary)
        }
    }

    private func etiquetaFiltro(_ nombre: String, activa: Bool) -> some View {
        Text(nombre)
            // No se parte: en la columna de 320 pt del iPad "Activos" y
            // "Bajas" caben, pero con texto grande no, y el control crecía a
            // dos renglones.
            .font(.subheadline.weight(activa ? .semibold : .regular))
            .lineLimit(1).minimumScaleFactor(0.75)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 5)
    }

    /// Exporta lo que se está viendo, con los filtros y la búsqueda ya
    /// aplicados: es lo que se espera de un botón de exportar, y para sacarlo
    /// todo basta con quitar el filtro.
    private var menuArchivo: some View {
        Menu {
            Button {
                navegacion.pidiendoImportar = .personas
            } label: {
                Label(L.t("Importar personas…", "Import people…"),
                      systemImage: "square.and.arrow.down")
            }
            Button {
                navegacion.pidiendoImportar = .aportes
            } label: {
                Label(L.t("Importar aportes…", "Import gifts…"),
                      systemImage: "square.and.arrow.down.on.square")
            }
            Button {
                if let url = PlantillaImportar.personas.archivoTemporal { hoja = .compartir(url) }
            } label: {
                Label(L.t("Descargar plantilla", "Download template"),
                      systemImage: "doc.badge.plus")
            }
            Divider()
            Button {
                if let url = ExportadorAportantes.aportantes(vm.itemsFiltrados) { hoja = .compartir(url) }
            } label: {
                Label(L.t("Aportantes (CSV)", "Contributors (CSV)"), systemImage: "person.2")
            }
            Button {
                if let url = ExportadorAportantes.aportes(vm.itemsFiltrados) { hoja = .compartir(url) }
            } label: {
                Label(L.t("Aportes (CSV)", "Gifts (CSV)"), systemImage: "list.bullet.rectangle")
            }
        } label: {
            Label(L.t("Archivo", "File"), systemImage: "square.and.arrow.up")
        }
        .labelStyle(.iconOnly)
    }

    /// **Capas, no hermanos.** Mismo arreglo que en Ingresos/Gastos: la
    /// cabecera y el pie eran hermanos de la lista dentro de un `VStack`, así
    /// que una fila que subía se recortaba contra el borde y desaparecía de
    /// golpe en la línea del `Divider`, y el pie cortaba la última a media
    /// altura —el nombre partido y el subtítulo tapado. Con `safeAreaInset` el
    /// contenido corre por debajo de las dos barras, que es lo único que
    /// necesita material para difuminar algo.
    private var listaColumna: some View {
        listaMiembros
            // El desvanecido, en su variante suave, como en Informes: quien
            // lo hace aparecer es `safeAreaBar` —un `safeAreaInset` cualquiera
            // no es una barra y no hay borde bajo el que desvanecer— y esto
            // solo elige que sea un degradado y no un corte.
            .scrollEdgeEffectStyle(.soft, for: .all)
            .safeAreaBar(edge: .top, spacing: 0) { cabeceraLista }
            // **El pie, solo en iPad.** En el teléfono apilaba una segunda
            // barra sobre la de pestañas y cortaba la última fila; lo que
            // decía se reparte ahora entre el menú de filtro —que lleva el
            // conteo en la etiqueta y el año y el total en su cabecera— y la
            // lista misma. En iPad no hay barra de pestañas contra la que
            // apilarse, y este pie es el único sitio de la columna donde se
            // leen el año y el total: allí se queda.
            .safeAreaBar(edge: .bottom, spacing: 0) { pieLista }
            .colchonInferior()
    }

    /// En el teléfono aquí solo queda el aviso: el buscador y el segmentado se
    /// fueron a la barra. En iPad se quedan los tres, que es donde filtran algo
    /// que tienen al lado.
    @ViewBuilder
    private var cabeceraLista: some View {
        if !compacto || vm.atrasadosCount > 0 {
            VStack(spacing: 10) {
                if !compacto {
                    buscadorColumna
                    pickerFiltro
                }
                avisoAtrasados
            }
            .padding(.horizontal, Esp.pantalla)
            .padding(.vertical, compacto ? Esp.hueco : Esp.chip)
        }
    }

    /// El buscador de la columna del iPad. No usa `.searchable` a propósito:
    /// ese lo coloca el sistema en la barra de la pantalla, que en iPad está
    /// encima de las dos columnas. Filtra esta lista, así que vive pegado a
    /// ella. Lo que sí se va es el `RoundedRectangle` con `tertiarySystemFill`.
    private var buscadorColumna: some View {
        HStack(spacing: Esp.hueco) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(L.t("Buscar por nombre, email o ID fiscal…", "Search by name, email or tax ID…"),
                      text: $vm.busqueda)
                .textFieldStyle(.plain)
            if !vm.busqueda.isEmpty {
                Button { vm.busqueda = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .font(.subheadline)
        .padding(.horizontal, Esp.chip).padding(.vertical, 7)
        .glassEffect(.regular, in: .capsule)
    }

    /// El equivalente en Tesorería de "SIN ASISTIR ÚLTIMAMENTE" de Membresía:
    /// mismo gesto, un lado para la secretaria y otro para el tesorero. Solo
    /// aparece si hay a quien mirar.
    ///
    /// **No sube a la barra ni al overflow**, a propósito: es un aviso sobre la
    /// lista que hay debajo y ahí es donde tiene sentido leerlo. Que además
    /// filtre al tocarlo no lo convierte en un control de barra: escondido
    /// dejaría de avisar, que es su primer trabajo. Se queda flotando sobre la
    /// lista, en la única franja que le queda al teléfono.
    @ViewBuilder
    private var avisoAtrasados: some View {
        if vm.atrasadosCount > 0 {
            Button { vm.soloAtrasados.toggle() } label: {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.circle.fill")
                    Text(L.t("\(vm.atrasadosCount) sin aportar últimamente",
                             "\(vm.atrasadosCount) lapsed contributors"))
                    Spacer()
                    if vm.soloAtrasados {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(vm.soloAtrasados ? .white : Paleta.aviso)
                .padding(.horizontal, Esp.chip).padding(.vertical, 7)
                .frame(maxWidth: .infinity)
                .background(vm.soloAtrasados ? Paleta.aviso : Paleta.avisoFill,
                            in: RoundedRectangle(cornerRadius: 9))
            }
            .buttonStyle(.plain)
        }
    }

    /// El pie, en las dos plataformas: anclado y del ancho de la columna. En el
    /// teléfono era una barra flotante con el `+` y el resumen, y flotar aquí
    /// significa tapar la última fila.
    @ViewBuilder
    private var pieLista: some View {
        if !compacto {
            HStack {
                Text(L.t("\(vm.itemsFiltrados.count) aportantes · \(String(vm.anio))",
                         "\(vm.itemsFiltrados.count) contributors · \(String(vm.anio))"))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(Money.fmt(vm.total)) \(Money.codigo)").monospacedDigit().fontWeight(.semibold)
            }
            // **Sin material, y colgado de una `safeAreaBar`.** La banda de
            // `.regularMaterial` iba ENTRE el pie y el contenido que tendría
            // que difuminar: un gris plano que corta la columna con una línea
            // dura. Quitarlo a secas no basta —el contenido pasaría NÍTIDO por
            // debajo, "3 aportantes · 2026" cruzando por detrás del texto del
            // pie—, y `.scrollEdgeEffectStyle(.soft, …)` no hace nada mientras
            // esto sea un `safeAreaInset`: un inset cualquiera NO es una barra
            // y no hay borde bajo el que desvanecer. Con `safeAreaBar` sí lo
            // es, y entonces aparece el degradado. Es la misma vuelta del 5 de
            // septiembre, que se aplicó a las cabeceras y dejó fuera los pies.
            //
            // El pie SE QUEDA: en iPad no hay barra de pestañas contra la que
            // apilarse, y es el único sitio de la columna que dice cuántos hay.
            .font(.caption)
            .padding(.horizontal, Esp.pantalla).padding(.vertical, 10)
            // **La barra no pinta: pinta su contenido.** `safeAreaBar` solo
            // reserva sitio y marca que ahí hay un borde bajo el que
            // desvanecer; la superficie la trae lo que va dentro. Las
            // cabeceras de esta misma pantalla funcionan porque van llenas de
            // cápsulas y cada una trae su cristal; este pie es TEXTO DESNUDO,
            // así que se pintaba directamente encima de la fila que se
            // desvanece y los dos textos se peleaban —"9 contributors · 2026"
            // cayendo sobre el nombre y el avatar—. Visto en el iPad el
            // 16-sep con nueve aportantes, que es cuando la lista desborda.
            //
            // El borde duro NO lo arregla: probado `.hard` abajo, píxeles
            // idénticos. Lo que hacía falta es darle cristal al pie, como al
            // aviso de deshacer de `RevisarView`.
            .glassEffect(.regular, in: .capsule)
            .padding(.horizontal, Esp.chip).padding(.bottom, 6)
        }
    }

    @ViewBuilder
    private var listaMiembros: some View {
        // Las dos ramas en `.plain`: el margen lo pone `filaDeLista`.
        listaMiembrosCuerpo
            .listStyle(.plain)
            // El suelo va en la LISTA, no en la columna: el material se fue a
            // la cabecera y al pie, que es lo único que difumina algo.
            .scrollContentBackground(.hidden)
            .background(Paleta.sueloLista(columna: !compacto))
            // El desvanecido de borde: la fila deja de aparecer y desaparecer
            // de golpe al cruzar por detrás del aviso o del pie.
            .scrollEdgeEffectStyle(.soft, for: .all)
    }

    @ViewBuilder
    private var listaMiembrosCuerpo: some View {
        List {
            let items = vm.itemsFiltrados
            ForEach(Array(items.enumerated()), id: \.element.id) { i, a in
                if compacto {
                    tarjeta(a)
                        .contentShape(Rectangle())
                        .onTapGesture { abrir(a) }
                        .tarjetaDeLista()
                } else {
                    let sel = a.id == vm.seleccionId
                    let anteriorSel = i > 0 && items[i - 1].id == vm.seleccionId
                    filaVuelo(a)
                        .contentShape(Rectangle())
                        .onTapGesture { abrir(a) }
                        .filaDePanel(primera: i == 0, ultima: i == items.count - 1, raya: i > 0 && !sel && !anteriorSel, seleccionada: sel)
                }
            }
        }
        // **Una lista sin filas tiene que decir por qué.** Sin esto la columna
        // quedaba en negro entero, y no se distingue "no hay aportantes" de
        // "tu búsqueda no encontró a nadie" —ni de que la app se rompió—. Son
        // dos mensajes y no uno: mandar a dar de alta a alguien cuando lo que
        // pasa es que el buscador tiene texto lleva al usuario al sitio
        // equivocado. Mismo idioma que Depósitos, Actas y Registro.
        .overlay {
            if vm.itemsFiltrados.isEmpty {
                if !vm.busqueda.isEmpty {
                    ContentUnavailableView.search(text: vm.busqueda)
                } else {
                    ContentUnavailableView(
                        L.t("Todavía no hay aportantes", "No contributors yet"),
                        systemImage: "person.crop.circle",
                        description: Text(L.t("Toca «Nuevo» para dar de alta al primero.",
                                              "Tap “New” to add the first one."))
                    )
                }
            }
        }
    }

    // MARK: - Tarjeta del teléfono

    private func tarjeta(_ a: Aportante) -> some View {
        let anio = vm.anio
        let delAnio = a.aportes(anio: anio)
        let total = a.total(anio: anio)
        let atrasado = !a.estado.esBaja && a.atrasadoEnAportes
        return TarjetaLista(
            cabecera: cabeceraAportante(a),
            capsulas: capsulasAportante(a, atrasado: atrasado),
            icono: AvatarTarjeta(iniciales: a.iniciales, color: a.estado.color),
            titulo: a.nombre,
            detalle: a.subtitulo.isEmpty ? nil : a.subtitulo,
            cifra: Money.fmt(total),
            colorCifra: total == 0 ? .secondary : .primary,
            pieCifra: String(anio),
            // **Promedio por aporte**, no por mes: el total del año entre los
            // aportes del año. Con cero aportes no hay nada que dividir.
            franja: [.init(rotulo: L.t("Aportes", "Gifts"), valor: "\(delAnio.count)"),
                     .init(rotulo: L.t("Frecuencia", "Frequency"), valor: a.frecuencia.etiqueta),
                     .init(rotulo: L.t("Promedio por aporte", "Avg per gift"),
                           valor: delAnio.isEmpty ? "—" : Money.fmt(total / delAnio.count))],
            tono: atrasado ? .aviso : .gris
        ) {
            Button { hoja = .editar(a) } label: {
                Label(L.t("Editar", "Edit"), systemImage: "pencil")
            }
            Button { hoja = .constancia(a) } label: {
                Label(L.t("Constancia anual…", "Annual statement…"), systemImage: "doc.badge.gearshape")
            }
        }
    }

    // MARK: - Fila del iPad

    /// A la izquierda el día del último aporte; arriba la frecuencia y el
    /// atraso; abajo el total del año y cuántos aportes lo hacen.
    private func filaVuelo(_ a: Aportante) -> some View {
        let anio = vm.anio
        let n = a.aportes(anio: anio).count
        let total = a.total(anio: anio)
        let (dia, rotulo) = diaDelUltimoAporte(a)
        var estados: [EstadoFila] = []
        if let baja = a.estado.baja {
            estados = [EstadoFila(texto: baja.etiqueta, color: .secondary)]
        } else if a.atrasadoEnAportes, let p = a.periodosSinAportar {
            estados = [EstadoFila(prefijo: L.t("Atraso", "Behind"), texto: a.frecuencia.periodos(p), color: Paleta.aviso)]
        }
        return FilaVuelo(
            grande: dia,
            colorGrande: a.ultimoAporte == nil ? .secondary : .primary,
            rotuloGrande: rotulo,
            simboloArriba: "repeat",
            arriba: a.frecuencia.etiqueta,
            estados: estados,
            titulo: a.nombre,
            dato1: DatoFila(simbolo: "dollarsign", texto: Money.fmt(total),
                            colorTexto: total == 0 ? .secondary : .primary),
            dato2: DatoFila(simbolo: "square.stack",
                            texto: n == 1 ? L.t("1 aporte", "1 gift") : L.t("\(n) aportes", "\(n) gifts"))
        )
    }

    /// «11» sobre «OCT»; si fue otro año, «DIC 25». Las fechas de aporte son de
    /// día y se leen en UTC (ver `Fechas.diaLegible`).
    private func diaDelUltimoAporte(_ a: Aportante) -> (String, String) {
        guard let ultimo = a.ultimoAporte else { return ("—", L.t("SIN APORTES", "NO GIFTS")) }
        let cal = Fechas.calendarioUTC
        let f = L.formateador(Fechas.anio(de: ultimo) == cal.component(.year, from: Date()) ? "MMM" : "MMM yy")
        f.timeZone = TimeZone(identifier: "UTC")
        return (String(cal.component(.day, from: ultimo)),
                f.string(from: ultimo).replacingOccurrences(of: ".", with: "").uppercased())
    }

    /// «Último aporte · dom, 11 oct», con el año si fue otro. Quien nunca ha
    /// aportado no está atrasado: es otra cosa, y lo dice.
    private func cabeceraAportante(_ a: Aportante) -> String {
        guard let ultimo = a.ultimoAporte else { return L.t("Sin aportes todavía", "No gifts yet") }
        let esteAnio = Fechas.anio(de: ultimo) == Calendar.current.component(.year, from: Date())
        let f = L.formateador(esteAnio ? L.t("EEE, d MMM", "EEE, MMM d") : L.t("d MMM yyyy", "MMM d, yyyy"))
        // Las fechas de aporte se guardan como día y se leen en UTC (ver
        // `Fechas.diaLegible`): en la zona del aparato saldrían un día antes.
        f.timeZone = TimeZone(identifier: "UTC")
        return L.t("Último aporte · ", "Last gift · ") + f.string(from: ultimo).replacingOccurrences(of: ".", with: "")
    }

    /// La baja por traslado va en GRIS: ya terminó y no pide nada a nadie
    /// (decidido con Iván el 13-oct; antes era naranja). El atraso, en naranja.
    private func capsulasAportante(_ a: Aportante, atrasado: Bool) -> [CapsulaTarjeta] {
        if let baja = a.estado.baja {
            return [.init(texto: baja.etiqueta, color: CapsulaTarjeta.grisTerminal)]
        }
        if atrasado, let n = a.periodosSinAportar {
            return [.init(texto: L.t("\(a.frecuencia.periodos(n)) de atraso", "\(a.frecuencia.periodos(n)) behind"),
                          color: Paleta.aviso)]
        }
        return []
    }

    private func abrir(_ a: Aportante) {
        vm.seleccionId = a.id
        abierto = a
    }
}
