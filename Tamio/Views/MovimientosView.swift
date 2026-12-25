import SwiftUI

/// Pantalla Ingresos/Gastos: lista maestra (pestañas, buscador y filtros
/// funcionales, agrupada por fecha, deslizar para editar/eliminar) + detalle.
/// Todas las acciones pasan por el ViewModel → el repositorio, así el motor
/// (GRDB) solo cambia la implementación sin tocar esta vista.
struct MovimientosView: View {
    @State private var vm: MovimientosViewModel
    @State private var fondos = FondosViewModel.compartido
    /// El aviso de restringido en negativo tras cambiar el fondo desde el ⋯,
    /// con el movimiento como estaba para «Deshacer» (F3 nota 6).
    @State private var avisoFondo: (texto: String, antes: Movimiento)?
    @State private var abierto: Movimiento?
    @State private var hoja: HojaMov?
    @State private var mostrarFiltros = false
    @State private var serieAEditar: MovimientoRecurrente?
    /// Movimiento cuya eliminación espera confirmación. Borrar un registro
    /// financiero es más grave que marcar un corte, que ya la pide.
    @State private var movimientoAEliminar: Movimiento?
    /// 4b: qué movimientos vio el banco y cuáles no llegaron. Vacío sin banco.
    @State private var marcas: (vistos: [String: BancoLineaFila], sinLlegar: Set<String>) = ([:], [])
    /// Cuándo se depositó cada ingreso, para la franja de la tarjeta del
    /// teléfono. Se lee junto a las marcas del banco, por el mismo motivo.
    @State private var cortes: [String: (fecha: String, depositado: Bool)] = [:]
    /// El movimiento al que el ⋯ de su tarjeta le está adjuntando comprobante.
    @State private var comprobantePara: Movimiento?
    @State private var errorComprobante: String?
    @Environment(\.horizontalSizeClass) private var sizeClass
    /// Para marcar en su fila lo que todavía no ha salido del teléfono.
    /// Es un singleton `@Observable`: leerlo dentro del `body` basta para
    /// que la pastilla se actualice sola cuando la cola cambia.
    private let motor = MotorSincronizacion.compartido
    /// La elección Ingresos/Gastos es la MISMA que marca la sidebar, así que
    /// vive aquí y no solo en el ViewModel. El picker de esta pantalla estaba
    /// atado a `vm.tipo` y no tocaba `nav.seccion`: cambiar a Gastos desde
    /// dentro dejaba la sidebar marcando Ingresos.
    @Environment(Navegacion.self) private var nav

    init(tipo: TipoMovimiento) {
        _vm = State(initialValue: MovimientosViewModel(tipo: tipo))
    }

    /// La hoja de crear (con folio sugerido) o editar (movimiento existente).
    private enum HojaMov: Identifiable {
        case nueva(folio: String)
        case editar(Movimiento)
        var id: String {
            switch self {
            case .nueva(let f): return "n\(f)"
            case .editar(let m): return "e\(m.id)"
            }
        }
    }

    /// **La rama del teléfono.** No es la misma pregunta que "¿caben la lista y
    /// el detalle a la vez?", que la decide el ancho contra
    /// `Esp.anchoMaestroDetalle`. Aquí se decide si los controles suben a la
    /// barra de navegación, y eso solo tiene sentido en el teléfono: en iPad la
    /// barra es de la pantalla entera, así que el buscador y el segmentado
    /// acabarían lejos de la lista que filtran y compartiendo sitio con las
    /// acciones del detalle.
    private var compacto: Bool { sizeClass == .compact }

    /// Si esta persona puede borrar movimientos. El permiso existía en
    /// Supabase —con un disparador que deshace la baja de un tesorero sin
    /// él— y la app enseñaba el botón igual: se borraba, la fila desaparecía,
    /// y a la siguiente sincronización volvía sin que nadie supiera por qué.
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?
    /// C12b: los de un mes cerrado enseñan sus acciones apagadas.
    @State private var candado = CandadoDeMeses.compartido
    private var puedeEliminar: Bool {
        Permisos(rol: sesion?.perfil.rol ?? .administrador,
                 iglesia: ConfiguracionIglesiaViewModel.compartido.config)
            .puedeEliminarMovimientos
    }

    var body: some View {
        pantalla
            .toolbar { barra }
            .confirmationDialog(
                L.t("¿Eliminar este movimiento?", "Delete this entry?"),
                isPresented: Binding(get: { movimientoAEliminar != nil },
                                     set: { if !$0 { movimientoAEliminar = nil } }),
                titleVisibility: .visible,
                presenting: movimientoAEliminar
            ) { m in
                Button(L.t("Eliminar", "Delete"), role: .destructive) {
                    Task { await vm.eliminar(m) }
                }
                Button(L.t("Cancelar", "Cancel"), role: .cancel) {}
            } message: { m in
                Text(L.t("Se eliminará «\(m.titular)» por \(Money.fmt(m.monto)). No se puede deshacer.",
                         "«\(m.titular)» for \(Money.fmt(m.monto)) will be deleted. This can't be undone."))
            }
            .sheet(item: $hoja) { item in
                switch item {
                case .nueva(let folio):
                    NuevoMovimientoView(tipo: vm.tipo, folio: folio, existente: nil,
                                        onGuardar: { m in Task { await vm.crear(m) } },
                                        onNuevoFolio: { await vm.nuevoFolio() })
                case .editar(let m):
                    NuevoMovimientoView(tipo: m.tipo, folio: m.folio, existente: m) { nm in
                        Task { await vm.actualizar(nm) }
                    }
                }
            }
            .sheet(isPresented: $mostrarFiltros) { filtrosSheet }
            .sheet(item: $serieAEditar) { r in
                EditarRecurrenteView(recurrente: r,
                                     onGuardar: { editada in Task { await vm.guardarSerie(editada) } },
                                     onParar: { Task { await vm.pararSerie(r) } })
            }
            .onChange(of: nav.seccion) { _, seccion in sincronizarConSidebar(seccion) }
            // Las marcas antes que la lista, para que la primera pintada ya
            // las lleve.
            .task { leerMarcas(); await vm.cargar() }
            .sincronizable { leerMarcas(); await vm.cargar() }
            .onReceive(NotificationCenter.default.publisher(for: BancoRepository.cambio)) { _ in
                leerMarcas()
            }
            .overlay(alignment: .top) { avisoError }
            // El comprobante que se pide desde el ⋯ de la tarjeta. Se sube igual
            // que desde la ficha: si la subida falla se dice y no se escribe
            // nada, que un movimiento con comprobante que no existe apaga el
            // aviso de Por revisar con un papel que nadie puede abrir.
            .elegirComprobante(item: $comprobantePara) { m, resultado in
                if case .success(let url) = resultado {
                    Task { await subirComprobante(url, a: m) }
                }
            }
            .alert(L.t("No se pudo subir el comprobante", "Couldn't upload the receipt"),
                   isPresented: Binding(get: { errorComprobante != nil },
                                        set: { if !$0 { errorComprobante = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorComprobante ?? "")
            }
            .alert(L.t("Fondo restringido en negativo", "Restricted fund below zero"),
                   isPresented: Binding(get: { avisoFondo != nil }, set: { if !$0 { avisoFondo = nil } })) {
                Button(L.t("Deshacer", "Undo")) {
                    if let antes = avisoFondo?.antes {
                        Task { await vm.actualizar(antes); await fondos.cargarSaldos() }
                    }
                }
                Button("OK", role: .cancel) {}
            } message: {
                Text(avisoFondo?.texto ?? "")
            }
    }

    /// **Las dos ramas, separadas del todo**, que es lo que distingue esta
    /// pantalla en teléfono y en iPad.
    ///
    /// Teléfono: el buscador nativo (`.minimize` lo deja como cápsula de lupa
    /// en la barra y lo despliega en campo al tocarlo; trae además el foco, el
    /// botón de cancelar y el borrado, que el `TextField` a mano no tenía) y el
    /// título borrado, porque el segmentado que ocupa su sitio dice lo mismo.
    ///
    /// iPad: título y franja de encabezado como las otras quince pantallas, y
    /// los controles se quedan abajo, en la cabecera de la columna.
    @ViewBuilder
    private var pantalla: some View {
        if compacto {
            columnas
                // **La lupa vive en el cajón, no en la barra.** Con
                // `.navigationBarDrawer` el campo se esconde y aparece al
                // tirar hacia abajo, como en Mail: no gasta cápsula, y esa
                // cápsula libre es la que deja entrar el botón de volver sin
                // que el sistema tire el `+`.
                //
                // Lo propuso Iván —*"y si se pone la lupa cuando uno hace
                // scroll down que salga"*— y resolvió lo que llevaba dos días
                // atascado: Movimientos era la única pantalla de la app sin
                // salida visible, porque sus cuatro cápsulas no dejaban sitio
                // al chevron y la que se caía era el `+`.
                //
                // **Lo que NO funciona, medido antes:** sin `.minimize` el
                // campo se queda desplegado en una franja permanente; con
                // `.minimize` el sistema pone SU botón arriba y gasta la
                // cápsula; `.toolbar(removing: .search)` no lo quita; y
                // `DefaultToolbarItem(kind: .search, placement: .bottomBar)`
                // sí lo baja, pero dentro del `TabView` de iPhone la barra
                // inferior queda por DEBAJO de la barra de pestañas flotante y
                // no se ve. El cajón es la salida, y es la de Apple.
                .searchable(text: $vm.busqueda,
                            placement: .navigationBarDrawer(displayMode: .automatic),
                            prompt: Text(L.t("Buscar folio, miembro o nota",
                                             "Search folio, member or note")))

                .navigationTitle(tituloBarra)
                .navigationBarTitleDisplayMode(.inline)
        } else {
            columnas
                .encabezadoNav(tituloBarra, fondoFiltrado)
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
                    if let m = vm.seleccion {
                        MovimientoDetalle(m: m, onEditar: { hoja = .editar(m) },
                                          onComprobante: { nombre in adjuntarComprobante(m, nombre) })
                    } else {
                        ContentUnavailableView(
                            L.t("Selecciona un movimiento", "Select an entry"),
                            systemImage: "list.bullet.rectangle"
                        )
                    }
                }
                // **La ficha sigue a la lista.** Al cambiar de mes (o de filtro,
                // o al buscar) la ficha se quedaba con un movimiento que ya no
                // estaba en la lista: se elegía septiembre y se seguía viendo
                // el donativo de octubre. Solo aquí, en la columna ancha; en la
                // estrecha la ficha la empuja un toque, no la selección.
                .onChange(of: vm.itemsFiltrados.map(\.id)) { _, ids in
                    if vm.seleccionId.map({ !ids.contains($0) }) ?? true { vm.seleccionId = ids.first }
                }
            } else {
                listaColumna
                    .navigationDestination(item: $abierto) { m in
                        // **La ficha se busca por id, no se usa la copia que la abrió.**
                        // `abierto` guarda un VALOR, y un valor no cambia: lo
                        // que se edite o lo que llegue al sincronizar se veía
                        // en la lista y no en la ficha abierta encima. Lo vio
                        // Iván en su iPhone el 10-sep con un donativo cuya
                        // ficha decía "Folio P-9" —sin subir— mientras la lista
                        // y el servidor ya decían "Folio 9". Es el mismo
                        // remedio que ya usaban Depósitos y Membresía.
                        let vigente = vm.items.first { $0.id == m.id } ?? m
                        MovimientoDetalle(m: vigente, onEditar: { hoja = .editar(vigente) },
                                          onComprobante: { nombre in adjuntarComprobante(vigente, nombre) })
                            // El H1 de la ficha ya dice el titular; repetirlo en la
                            // barra lo dejaba tres veces en pantalla, con el chip
                            // de categoría. La barra va vacía.
                            .navigationTitle("")
                            .navigationBarTitleDisplayMode(.inline)
                    }
            }
        }
    }

    // MARK: - Barra

    @ToolbarContentBuilder
    private var barra: some ToolbarContent {
        // El segmentado ocupa el lugar del título. Se queda `Picker` y NO se
        // envuelve en glass: el sistema ya le pone su cápsula, y glass dentro
        // de glass es lo que Apple desaconseja. Tampoco se parte en dos
        // botones: un segmentado dice "elige uno de los dos".
        if compacto {
            ToolbarItem(placement: .title) {
                pickerTipo.frame(maxWidth: 190)
            }
            // **Cuatro cápsulas: el segmentado, los filtros, el `+` y la lupa
            // del sistema.** Cinco no caben —el sistema tira la última sin
            // avisar ni fallar, y la que se cayó fue el `+`: Ingresos se quedó
            // sin forma de crear un movimiento—. La quinta era el botón de
            // volver, y se ha ido: la pestaña de Tesorería lleva al mismo hub
            // y está visible siempre (ver `sinBotonVolver`). Con esa plaza
            // libre los filtros vuelven arriba, que es donde se buscan.
            //
            // No es cosa del ancho del segmentado: a 160 pt fijos truncaba
            // igual. Se probó dos veces.
            ToolbarItemGroup(placement: .topBarTrailing) {
                botonFiltros
                botonNuevo
            }
        }
        if !compacto {
            ToolbarItem(placement: .topBarTrailing) { botonNuevo }
        }
    }

    /// El resumen de la lista: cuántos movimientos y cuánto suman.
    ///
    /// El conteo pierde la palabra pero NO el número: al borrarse el título se
    /// va también su subtítulo, así que este es el único sitio de la pantalla
    /// que dice cuántos hay, que es lo que revela si la lista está filtrada.
    ///
    /// El total pesa más que el conteo a propósito: es el dato de cuadre, el
    /// que el tesorero compara contra el estado financiero y contra el
    /// depósito. Iba en el mismo gris tenue que su etiqueta.
    private var resumenPie: some View {
        HStack(spacing: 6) {
            Text("\(vm.itemsFiltrados.count)")
                .foregroundStyle(.secondary)
            Text("·").foregroundStyle(.tertiary)
            Text(Money.firmado(vm.total, ingreso: vm.tipo == .ingreso))
                .fontWeight(.semibold)
                .foregroundStyle(Money.color(ingreso: vm.tipo == .ingreso))
                .lineLimit(1).minimumScaleFactor(0.5)
        }
        .font(.footnote)
        .monospacedDigit()
    }

    /// Con el texto en las dos plataformas: en iPad cabe en la barra, y en el
    /// teléfono vive en la barra inferior, donde también sobra sitio. Un `+`
    /// suelto obliga a adivinar qué crea.
    private var botonNuevo: some View {
        Button {
            Task { hoja = .nueva(folio: await vm.nuevoFolio()) }
        } label: {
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

    private var pickerTipo: some View {
        Picker(L.t("Tipo", "Type"), selection: tipoSeleccionado) {
            Text(L.t("Ingresos", "Income")).tag(TipoMovimiento.ingreso)
            Text(L.t("Gastos", "Expenses")).tag(TipoMovimiento.gasto)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }

    /// **Dos cápsulas de cristal, y SOLO para la columna del iPad.**
    ///
    /// `pickerTipo` sigue existiendo y sigue siendo un `Picker`: en el teléfono
    /// vive en `ToolbarItem(placement: .title)`, donde el sistema ya le pone su
    /// cápsula —glass dentro de glass es lo que Apple desaconseja—. Ese no se
    /// toca. Aquí es al revés: esto se dibuja dentro de `cabeceraLista`, que va
    /// en una `safeAreaBar`, y una `safeAreaBar` NO pone cápsula. El fondo
    /// opaco de UIKit del segmentado se leía como un parche gris pegado sobre
    /// el cristal, igual que el de Agenda en su día.
    ///
    /// No se envuelve el `Picker` en `.glassEffect`: su fondo es opaco y taparía
    /// el cristal, que es la misma razón por la que las bandas de
    /// `.regularMaterial` hay que QUITARLAS y no esconderlas.
    ///
    /// `c0804af` dio por cerrado este caso con Membresía y Aportantes; quedaban
    /// estos dos, que se dibujan en la columna del iPad y por eso no salían en
    /// ninguna captura del teléfono.
    private var selectorTipoColumna: some View {
        GlassEffectContainer(spacing: Esp.hueco) {
            HStack(spacing: Esp.hueco) {
                chipTipo(.ingreso, L.t("Ingresos", "Income"))
                chipTipo(.gasto,   L.t("Gastos", "Expenses"))
            }
        }
    }

    /// **Lo del tinte heredado ya no se reproduce en iOS 27.** La regla de la
    /// casa —`.glass` hereda el tinte del `TabView`, así que las no elegidas
    /// hay que bajarlas a `.tint(Color.primary)` o salen todas verdes— se midió
    /// sobre iOS 26. Vuelto a medir el 16-sep-2026 con `pixdiff` y
    /// `contraste.py`, quitando y poniendo el destinte y comprobando que el
    /// binario se recompilaba: **píxeles idénticos** en el iPad (58,58,60) y en
    /// el iPhone bajo `TabView` (31,31,31), en claro y en oscuro. Hoy quien
    /// distingue a la elegida es `.glassProminent`, no el destinte de las
    /// otras.
    ///
    /// Se conserva igualmente: cuesta cero, mantiene la receta uniforme y
    /// vuelve a hacer falta sola si Apple lo revierte o si estas cápsulas
    /// acaban bajo otro contenedor con tinte propio.
    /// La elegida va `.glassProminent` y teñida: en un "elige uno" el relleno es
    /// lo único que dice cuál está activa, y sin él dos cápsulas iguales se leen
    /// como dos acciones. `isSelected` lo dice para quien no ve el relleno, y es
    /// lo que lee la prueba.
    ///
    /// Dos ramas y no un `buttonStyle` calculado: los estilos de botón no se
    /// pueden borrar de tipo en SwiftUI. Misma forma que `chipTipo` de Ajustes y
    /// `chipVista` de Agenda.
    @ViewBuilder
    private func chipTipo(_ valor: TipoMovimiento, _ nombre: String) -> some View {
        let activa = vm.tipo == valor
        if activa {
            Button { tipoSeleccionado.wrappedValue = valor } label: {
                etiquetaTipo(nombre, activa: true)
            }
            .buttonStyle(.glassProminent)
            .tint(Paleta.brand)
            .accessibilityAddTraits(.isSelected)
            .accessibilityIdentifier(Self.idChip(valor))
        } else {
            Button { tipoSeleccionado.wrappedValue = valor } label: {
                etiquetaTipo(nombre, activa: false)
            }
            // **El tinte a `.primary` en la NO elegida.** `.glass` hereda el del
            // TabView, así que las dos salían en verde y las dos se leían
            // activas. Con `.tint` y NO con `.foregroundStyle` en la etiqueta:
            // probado en Agenda, el estilo de botón pinta por encima.
            .buttonStyle(.glass)
            .tint(Color.primary)
            .accessibilityIdentifier(Self.idChip(valor))
        }
    }

    /// **Identidad propia, porque el rótulo no distingue.** La fila de la barra
    /// lateral del iPad se llama "Ingresos" igual que esta cápsula, así que una
    /// prueba que busque por rótulo encuentra dos y no sabe cuál mirar —falló
    /// así, con "Multiple matching elements found"—. El identificador no se
    /// traduce ni se lee en voz alta: solo sirve para señalar este botón.
    private static func idChip(_ v: TipoMovimiento) -> String {
        v == .ingreso ? "capsulaTipoIngreso" : "capsulaTipoGasto"
    }

    private func etiquetaTipo(_ nombre: String, activa: Bool) -> some View {
        Text(nombre)
            // No se parte: en AX1 "Expenses" salía a dos renglones dentro de la
            // cápsula y el control crecía. Misma regla que Agenda y Ajustes.
            .font(.subheadline.weight(activa ? .semibold : .regular))
            .lineLimit(1).minimumScaleFactor(0.75)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 5)
    }

    /// El repositorio real puede fallar por red o porque RLS niegue el acceso.
    /// Sin este aviso la lista se vería simplemente vacía, indistinguible de
    /// "no hay movimientos".
    @ViewBuilder private var avisoError: some View {
        if let error = vm.error {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                Text(error).font(.footnote).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button {
                    vm.descartarError()
                } label: {
                    Image(systemName: "xmark").font(.footnote.weight(.semibold))
                }
                .buttonStyle(.plain)
            }
            .foregroundStyle(Paleta.sobreRelleno)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(Paleta.negativo, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .padding(.horizontal, 12)
            .padding(.top, 8)
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }

    private func abrir(_ m: Movimiento) {
        vm.seleccionId = m.id
        abierto = m
    }

    /// Guarda el comprobante elegido en el movimiento, vía el repositorio.
    private func adjuntarComprobante(_ m: Movimiento, _ nombre: String) {
        var actualizado = m
        actualizado.comprobante = nombre
        Task { await vm.actualizar(actualizado) }
    }

    private func leerMarcas() {
        marcas = BancoRepository.marcasDeLista()
        cortes = OfflineDepositosRepository.cortesDeIngresos()
    }

    private func subirComprobante(_ url: URL, a m: Movimiento) async {
        if SoloLectura.activo { SoloLectura.avisar(); return }
        do {
            adjuntarComprobante(m, try await almacenComprobantes().subir(url))
        } catch {
            errorComprobante = error.localizedDescription
        }
    }

    /// Marcar o desmarcar un gasto para revisar, desde el ⋯ de su tarjeta.
    /// Cambia el fondo al momento. Si deja un restringido en negativo, lo dice
    /// con «Deshacer» en vez de impedirlo (F3 nota 6).
    private func cambiarFondo(_ m: Movimiento, a nuevo: String?) {
        guard nuevo != m.fondo else { return }
        var actualizado = m
        actualizado.fondo = nuevo
        Task {
            await fondos.cargarSaldos()
            let aviso = fondos.avisoRestringido(fondo: nuevo, tipo: m.tipo, monto: m.monto, original: m)
            await vm.actualizar(actualizado)
            await fondos.cargarSaldos()
            if let aviso { avisoFondo = (aviso, m) }
        }
    }

    private func alternarPendiente(_ m: Movimiento) {
        var actualizado = m
        actualizado.marcadoPendiente.toggle()
        Task { await vm.actualizar(actualizado) }
    }

    private static let todosLosMeses = L.t("Todos los meses", "All months")

    private var etiquetaMes: String {
        vm.mes.map(Fechas.mes) ?? Self.todosLosMeses
    }

    /// "Sep" · "Todos", para la barra del teléfono, donde el espacio decide.
    private var etiquetaMesCorta: String {
        vm.mes.map(L.mesCorto) ?? L.t("Todos", "All")
    }

    private var tituloBarra: String {
        vm.tipo == .ingreso ? L.t("Ingresos", "Income") : L.t("Gastos", "Expenses")
    }

    /// El fondo filtrado, para decirlo en la barra (F12 nota 6).
    private var fondoFiltrado: String? {
        vm.filtroFondo.map { $0.isEmpty ? fondos.general : fondos.nombre($0) }
    }

    // MARK: - Columna maestra

    /// **Capas, no hermanos.** La cabecera y el pie eran hermanos de la lista
    /// dentro de un `VStack`, así que una fila que subía al hacer scroll se
    /// recortaba contra el borde del `VStack` y desaparecía de golpe en la
    /// línea del `Divider`: no había nada que difuminar porque nada llegaba a
    /// pasar por detrás. Y en el otro extremo el pie cortaba la última fila a
    /// media altura.
    ///
    /// Con `safeAreaInset` la lista ocupa todo y el contenido corre por debajo
    /// de las dos barras, que es lo único que necesita material para difuminar
    /// algo. Los `Divider` sobran: con material y desvanecido de borde una
    /// línea vuelve a leerse como pared.
    private var listaColumna: some View {
        lista
            // El desvanecido, en su variante suave, como en Informes: quien
            // lo hace aparecer es `safeAreaBar` —un `safeAreaInset` cualquiera
            // no es una barra y no hay borde bajo el que desvanecer— y esto
            // solo elige que sea un degradado y no un corte.
            .scrollEdgeEffectStyle(.soft, for: .all)
            .safeAreaBar(edge: .top, spacing: 0) { cabeceraLista }
            // **Sin pie.** Llevaba el conteo, el mes y el total, y los tres
            // tienen mejor sitio: el mes se elige en la hoja de filtros, el
            // total encabeza esa misma hoja y el conteo lo dice la lista. Lo
            // que dejaba a cambio era una segunda barra apilada sobre la de
            // pestañas, que cortaba la última fila. La lista llega ahora hasta
            // abajo, y no queda un `safeAreaInset` vacío en su lugar.
            .colchonInferior()
    }

    @ViewBuilder
    private var lista: some View {
        // Las dos ramas en `.plain`: el margen lo pone `filaDeLista`.
        listaCuerpo
            .listStyle(.plain)
            // El suelo va en la LISTA, no en la columna. Antes el
            // `.regularMaterial` estaba detrás de la columna entera, donde no
            // tenía nada que difuminar y se resolvía como un gris plano; el
            // material se fue a la cabecera y al pie, así que aquí queda el
            // fondo liso sobre el que corre el contenido.
            .scrollContentBackground(.hidden)
            .background(Paleta.sueloLista(columna: !compacto))
            // El desvanecido de borde: la fila deja de aparecer y desaparecer
            // de golpe al cruzar por detrás de la cabecera o del pie. Sustituye
            // al margen de scroll que se puso antes como parche, cuando la
            // cabecera y el pie todavía eran hermanos y no había nada por
            // detrás de lo que desvanecerse.
            .scrollEdgeEffectStyle(.soft, for: .all)
    }

    @ViewBuilder
    private var listaCuerpo: some View {
        // **Leídas aquí y pasadas a cada fila**, no leídas dentro de la fila:
        // `List` construye las filas tarde, fuera de este `body`, y SwiftUI no
        // apuntaba que dependían de `marcas`. Cargaban (medido: 7 vistas y 5
        // sin llegar) y la lista seguía sin ninguna.
        let marcas = marcas
        if compacto {
            listaTarjetas(marcas: marcas, cortes: cortes)
        } else {
            listaFilas(marcas: marcas, cortes: cortes)
        }
    }

    /// **El teléfono, con tarjetas grandes y sin cabeceras de día**: la fecha
    /// va dentro de cada tarjeta y encima la decía dos veces. Con un solo mes
    /// elegido —lo normal— no hay separador; con «Todos los meses», uno por
    /// mes, porque con tarjetas de este tamaño un separador por día dejaba casi
    /// una cabecera por tarjeta.
    private func listaTarjetas(marcas: (vistos: [String: BancoLineaFila], sinLlegar: Set<String>),
                               cortes: [String: (fecha: String, depositado: Bool)]) -> some View {
        List {
            filaMesCerrado
            seccionRecurrentes
            ForEach(gruposPorMes, id: \.encabezado) { grupo in
                // Sin cabecera cuando hay un solo mes: no hay nada que separar,
                // y una cabecera vacía dejaba su hueco encima de las tarjetas.
                if vm.mes == nil {
                    Section {
                        tarjetas(grupo.items, marcas: marcas, cortes: cortes)
                    } header: {
                        Text(grupo.encabezado)
                            .font(.caption.weight(.semibold))
                            .textCase(nil)
                    }
                } else {
                    Section {
                        tarjetas(grupo.items, marcas: marcas, cortes: cortes)
                    }
                }
            }
        }
    }

    private func tarjetas(_ items: [Movimiento],
                          marcas: (vistos: [String: BancoLineaFila], sinLlegar: Set<String>),
                          cortes: [String: (fecha: String, depositado: Bool)]) -> some View {
        ForEach(items) { m in
            tarjeta(m, marcas: marcas, cortes: cortes)
                .contentShape(Rectangle())
                .onTapGesture { abrir(m) }
                .swipeActions(edge: .trailing, allowsFullSwipe: puedeEliminar && !candado.bloqueado(m.fecha)) {
                    accionesDeslizar(m)
                }
                .tarjetaDeLista()
        }
    }

    /// Los mismos movimientos y en el mismo orden que los grupos por día, pero
    /// juntados por mes: «OCTUBRE 2026».
    private var gruposPorMes: [(encabezado: String, items: [Movimiento])] {
        var grupos: [(encabezado: String, items: [Movimiento])] = []
        for m in vm.grupos.flatMap(\.items) {
            let mes = Fechas.mes(Fechas.inicioDeMes(m.fecha)).uppercased()
            if grupos.last?.encabezado == mes { grupos[grupos.count - 1].items.append(m) }
            else { grupos.append((mes, [m])) }
        }
        return grupos
    }

    @ViewBuilder
    private func accionesDeslizar(_ m: Movimiento) -> some View {
        accionesDeslizarAbierto(m).disabled(candado.bloqueado(m.fecha))
    }

    /// El total del mes y que está cerrado, encima de la lista.
    @ViewBuilder
    private var filaMesCerrado: some View {
        if let mes = vm.mes, candado.bloqueado(periodo: Fechas.clavePeriodo(mes)) {
            // Con letra grande, uno debajo del otro: el total no se recorta.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) { totalDelMes.fixedSize(); Spacer(minLength: 8); marcaMesCerrado.fixedSize() }
                VStack(alignment: .leading, spacing: 4) { totalDelMes.minimumScaleFactor(0.6); marcaMesCerrado }
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, Esp.pantalla).padding(.top, 6)
            .filaSuelta()
        }
    }

    private var totalDelMes: some View {
        Text(Money.firmado(vm.total, ingreso: vm.tipo == .ingreso))
            .font(.title2.bold()).monospacedDigit().foregroundStyle(Money.color(ingreso: vm.tipo == .ingreso)).lineLimit(1)
    }

    private var marcaMesCerrado: some View {
        // A mano y no con `Label`: dentro de la lista, y sin ancho fijo, `Label`
        // se quedaba solo con el candado y dejaba un hueco debajo del total.
        HStack(spacing: 4) { Image(systemName: "lock").accessibilityHidden(true); Text(L.t("Mes cerrado", "Month closed")) }
            .font(.footnote.weight(.semibold)).foregroundStyle(Paleta.brand)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("mesCerrado")
    }

    @ViewBuilder
    private func accionesDeslizarAbierto(_ m: Movimiento) -> some View {
        if puedeEliminar {
            Button(role: .destructive) {
                movimientoAEliminar = m
            } label: {
                Label(L.t("Eliminar", "Delete"), systemImage: "trash")
            }
            // El tint del TabView tapa el rojo del rol.
            .tint(.red)
        }
        Button {
            hoja = .editar(m)
        } label: {
            Label(L.t("Editar", "Edit"), systemImage: "pencil")
        }
        .tint(Paleta.brand)
    }

    /// **El iPad: las filas al estilo de la lista de vuelos**, en un solo panel
    /// y sin cabeceras de día —el día va grande en cada fila—. Con «Todos los
    /// meses», un separador por mes, como en el teléfono.
    private func listaFilas(marcas: (vistos: [String: BancoLineaFila], sinLlegar: Set<String>),
                            cortes: [String: (fecha: String, depositado: Bool)]) -> some View {
        List {
            filaMesCerrado
            seccionRecurrentes
            ForEach(gruposPorMes, id: \.encabezado) { grupo in
                if vm.mes == nil {
                    Section {
                        filasVuelo(grupo.items, marcas: marcas, cortes: cortes)
                    } header: {
                        Text(grupo.encabezado)
                            .font(.caption.weight(.semibold))
                            .textCase(nil)
                    }
                } else {
                    Section {
                        filasVuelo(grupo.items, marcas: marcas, cortes: cortes)
                    }
                }
            }
        }
    }

    private func filasVuelo(_ items: [Movimiento],
                            marcas: (vistos: [String: BancoLineaFila], sinLlegar: Set<String>),
                            cortes: [String: (fecha: String, depositado: Bool)]) -> some View {
        ForEach(Array(items.enumerated()), id: \.element.id) { i, m in
            let sel = m.id == vm.seleccionId
            let anteriorSel = i > 0 && items[i - 1].id == vm.seleccionId
            filaVuelo(m, marcas: marcas, cortes: cortes)
                .contentShape(Rectangle())
                .onTapGesture { abrir(m) }
                .swipeActions(edge: .trailing, allowsFullSwipe: puedeEliminar && !candado.bloqueado(m.fecha)) {
                    accionesDeslizar(m)
                }
                .filaDePanel(primera: i == 0, ultima: i == items.count - 1, raya: i > 0 && !sel && !anteriorSel, seleccionada: sel)
        }
    }

    /// **Lo que se va a registrar solo, encima de lo que ya se registró.**
    ///
    /// Solo aparece si hay series activas de este tipo, como en la app web. Va
    /// ARRIBA porque es una advertencia y no un historial: estos importes
    /// todavía no cuentan en el total del mes, y un tesorero que no sepa que le
    /// vienen 850 al cierre está mirando un saldo que no es el suyo.
    @ViewBuilder
    private var seccionRecurrentes: some View {
        if !vm.recurrentes.isEmpty {
            Section {
                ForEach(vm.recurrentes) { r in
                    FilaRecurrente(recurrente: r)
                        .contentShape(Rectangle())
                        .onTapGesture { serieAEditar = r }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            // **Parar, no eliminar**, y por eso el rol no es
                            // destructivo ni el icono una papelera: lo ya
                            // registrado se conserva y una papelera prometería
                            // lo contrario.
                            Button {
                                Task { await vm.pararSerie(r) }
                            } label: {
                                Label(L.t("Dejar de repetir", "Stop repeating"),
                                      systemImage: "pause.circle")
                            }
                            .tint(.orange)
                            Button { serieAEditar = r } label: {
                                Label(L.t("Editar", "Edit"), systemImage: "pencil")
                            }
                            .tint(Paleta.brand)
                        }
                        .filaDeLista(seleccionada: false, columna: !compacto)
                }
            } header: {
                // En mayúsculas como los encabezados de día ("HOY · VIERNES
                // 4"): en minúscula esta sección se leía como una fila más y
                // no como el rótulo de un grupo.
                Text(vm.tipo == .ingreso
                     ? L.t("INGRESOS FIJOS RECURRENTES", "RECURRING FIXED INCOME")
                     : L.t("GASTOS FIJOS RECURRENTES", "RECURRING FIXED EXPENSES"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .textCase(nil)
            } footer: {
                Text(L.t("Aún no cuentan en el total de este mes. Se registran solos cuando el mes termina.",
                         "Not counted in this month’s total yet. They’re recorded on their own when the month ends."))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    // El pie de un `Section` en `.plain` se pinta con fondo
                    // opaco de borde a borde: una banda blanca a sangre en una
                    // pantalla donde todo lo demás es tarjeta con margen. El
                    // fondo se quita y el margen lo pone la app, como en el
                    // resto de las listas.
                    .padding(.horizontal, Esp.pantalla)
                    .padding(.top, Esp.hueco)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }
        }
    }

    /// La tira de controles. **En el teléfono no existe**: sus cuatro
    /// controles viven en la barra, y esta franja entre el título y la lista
    /// desaparece entera. En iPad se queda donde está —la barra es de la
    /// pantalla completa y estos controles filtran solo la columna— pero con
    /// los controles en glass en vez de dibujados a mano.
    @ViewBuilder
    private var cabeceraLista: some View {
        if !compacto {
            VStack(spacing: 10) {
                selectorTipoColumna
                buscadorColumna
                // Se agrupan para que las dos cápsulas se fundan entre sí al
                // acercarse, que es lo que hace un contenedor de glass.
                GlassEffectContainer(spacing: Esp.hueco) {
                    HStack(spacing: Esp.hueco) {
                        selectorMes
                        Spacer()
                        botonFiltros.buttonStyle(.glass)
                    }
                }
            }
            .padding(.horizontal, Esp.pantalla).padding(.vertical, Esp.chip)

        } else if let nombre = fondoFiltrado {
            // **El fondo filtrado, a la vista y con su ×** (F12 nota 6): en el
            // teléfono la barra no tiene sitio para decirlo, y una lista
            // recortada por fondo sin que se vea por qué se lee como datos que
            // faltan.
            HStack {
                Button { vm.filtroFondo = nil } label: {
                    HStack(spacing: 6) {
                        if vm.filtroFondo.flatMap(fondos.fondo)?.restringido == true {
                            Image(systemName: "lock.fill").font(.caption2)
                        }
                        Text(nombre).lineLimit(1)
                        Image(systemName: "xmark").font(.caption2.weight(.bold))
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Paleta.sobreRelleno)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(Paleta.brand, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L.t("Fondo: \(nombre). Quitar el filtro", "Fund: \(nombre). Remove filter"))
                Spacer()
            }
            .padding(.horizontal, Esp.pantalla).padding(.vertical, Esp.chip)
        }
    }

    /// El buscador de la columna del iPad. No usa `.searchable` a propósito:
    /// ese lo coloca el sistema en la barra de la pantalla, que en iPad está
    /// encima de las dos columnas y del detalle. Filtra esta lista, así que
    /// vive pegado a ella. Lo que sí se va es el `RoundedRectangle` con
    /// `tertiarySystemFill` que hacía de fondo.
    private var buscadorColumna: some View {
        HStack(spacing: Esp.hueco) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(L.t("Buscar folio, miembro o nota", "Search folio, member or note"),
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

    /// Escribe en los dos lados a la vez. La sección es la fuente de verdad
    /// para la sidebar; el ViewModel necesita el tipo para recargar.
    private var tipoSeleccionado: Binding<TipoMovimiento> {
        Binding(get: { vm.tipo },
                set: { nuevo in
                    vm.tipo = nuevo
                    nav.seccion = Self.seccion(de: nuevo)
                })
    }

    private static func seccion(de tipo: TipoMovimiento) -> String {
        tipo == .ingreso ? "ingresos" : "gastos"
    }

    /// El camino inverso. Las dos ramas del `switch` de `RootView` construyen
    /// el mismo tipo de vista en la misma posición, así que SwiftUI reutiliza
    /// esta instancia al cambiar de sección desde la sidebar y el `@State` del
    /// ViewModel se quedaría con el tipo anterior.
    private func sincronizarConSidebar(_ seccion: String) {
        if seccion == "ingresos" { vm.tipo = .ingreso }
        if seccion == "gastos" { vm.tipo = .gasto }
    }

    // MARK: - Filtros

    /// **El mes cuenta solo cuando NO es el de hoy.** No contaba nunca, con el
    /// argumento de que siempre hay uno puesto y el globito marcaría "1" para
    /// siempre. Cierto para el mes en curso, falso para agosto: mirar un mes
    /// que no es el actual SÍ es un filtro, y en el teléfono no había forma de
    /// saberlo —el selector de mes solo se dibuja en el iPad, así que una lista
    /// de tres filas en septiembre y una lista de tres filas de agosto se ven
    /// exactamente igual—. Una lista corta no se explica sola.
    private var filtrosActivos: Int {
        (mesDistintoDelActual ? 1 : 0)
        + (vm.filtroCategoria != nil ? 1 : 0)
        + (vm.filtroFondo != nil ? 1 : 0)
        + ((vm.tipo == .ingreso ? vm.soloSinDepositar : vm.soloPendientes) ? 1 : 0)
    }

    /// "Todos los meses" también cuenta: tampoco es lo que la pantalla enseña
    /// por omisión.
    private var mesDistintoDelActual: Bool {
        guard let mes = vm.mes else { return true }
        return mes != Fechas.inicioDeMes(Date())
    }

    /// Botón de filtros. La cápsula, el borde y la sombra las pone `.glass`;
    /// el verde tiñe el material cuando hay algo aplicado, y el contador dice
    /// cuánto. Esa señal no se puede perder: un filtro puesto explica una lista
    /// vacía, y sin ella el usuario no tiene forma de saber por qué.
    ///
    /// **En el teléfono, solo el icono.** La palabra "Filtros" gasta el ancho
    /// que necesitan el segmentado y el `+`, y el icono con su contador ya
    /// dice lo que hay que saber. En iPad se escribe entera: la cabecera de la
    /// columna tiene sitio para el selector de mes y para este.
    ///
    /// El mes NO se escribe aquí: vive dentro de la hoja, en la sección de
    /// periodo, que es también donde se cambia.
    private var botonFiltros: some View {
        Button { mostrarFiltros = true } label: {
            HStack(spacing: 5) {
                Image(systemName: "line.3.horizontal.decrease")
                if !compacto { Text(L.t("Filtros", "Filters")) }
                // **Aquí NO va el mes.** Se probó a escribirlo al lado del
                // icono cuando no es el de hoy, y el sistema se comió el texto
                // sin avisar: el grupo comparte cápsula con el `+` y no hay
                // ancho. El mes va en el encabezado de cada día de la lista,
                // que es donde el ojo ya está mirando; aquí queda el contador,
                // que ahora sí lo cuenta.
                if filtrosActivos > 0 { contador(filtrosActivos) }
            }
            .font(.subheadline.weight(.medium))
        }
        // Sin `.buttonStyle(.glass)` aquí: este botón va en la BARRA, donde la
        // cápsula la pone el sistema. El cristal se lo pone desde fuera quien
        // lo usa en el cuerpo de una pantalla, que es el único sitio donde
        // hace falta. Ver la nota larga en `botonNuevo`.
        .tint(filtrosActivos > 0 ? Paleta.brand : nil)
        .accessibilityLabel(compacto
                            ? L.t("Periodo y filtros: \(etiquetaMes)",
                                  "Period and filters: \(etiquetaMes)")
                            : L.t("Filtros", "Filters"))
    }

    /// Una opción de la hoja de filtros. `.buttonStyle(.plain)` por lo mismo
    /// que las de categoría: sin él el `Button` dentro del `List` pinta el
    /// label con el tint heredado del `TabView` y las opciones salen todas en
    /// verde.
    private func filaFiltro(_ texto: String, marcada: Bool,
                            _ accion: @escaping () -> Void) -> some View {
        Button(action: accion) {
            HStack {
                Text(texto).foregroundStyle(.primary)
                Spacer()
                if marcada {
                    Image(systemName: "checkmark")
                        .foregroundStyle(Paleta.brand)
                        .fontWeight(.semibold)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func contador(_ n: Int) -> some View {
        Text("\(n)")
            .font(.caption2.weight(.bold))
            .foregroundStyle(Paleta.sobreRelleno)
            .frame(minWidth: 16, minHeight: 16)
            .background(Paleta.brand, in: Circle())
    }

    private var filtrosSheet: some View {
        NavigationStack {
            List {
                // **El total encabeza la hoja.** Era el lado derecho del pie, y
                // el pie se fue. Aquí se explica mejor de lo que se explicaba
                // allí: lo que suma es exactamente lo que dejan pasar los
                // filtros de abajo, así que cambiar un filtro y ver moverse la
                // cifra es un solo gesto. Consultarlo es ocasional, y abrir la
                // hoja para verlo es un precio justo.
                Section {
                    LabeledContent {
                        Text(Money.firmado(vm.total, ingreso: vm.tipo == .ingreso))
                            .monospacedDigit().fontWeight(.semibold)
                            .foregroundStyle(Money.color(ingreso: vm.tipo == .ingreso))
                            .lineLimit(1).minimumScaleFactor(0.5)
                    } label: {
                        Text(L.plural(vm.itemsFiltrados.count,
                                      es: "movimiento", en: "entry", enPlural: "entries"))
                            .foregroundStyle(.secondary)
                    }
                }
                // El periodo va PRIMERO: es el recorte más grande, el que
                // decide de qué mes se está hablando antes que de qué
                // categoría. En iPad esta sección no aparece porque allí el
                // mes tiene su propio selector en la cabecera de la columna.
                if compacto {
                    Section(L.t("PERIODO", "PERIOD")) {
                        ForEach(vm.mesesDisponibles, id: \.self) { m in
                            filaFiltro(Fechas.mes(m), marcada: vm.mes == m) { vm.mes = m }
                        }
                        filaFiltro(Self.todosLosMeses, marcada: vm.mes == nil) { vm.mes = nil }
                    }
                }
                // **El fondo, antes de la categoría** (F12), una sola elección.
                // Sin fondos en la iglesia, la sección no sale.
                if fondos.hayFondos {
                    Section(L.t("FONDO", "FUND")) {
                        filaFiltro(L.t("Todos los fondos", "All funds"), marcada: vm.filtroFondo == nil) {
                            vm.filtroFondo = nil
                        }
                        filaFiltro(fondos.general, marcada: vm.filtroFondo == "") { vm.filtroFondo = "" }
                        ForEach(fondos.fondos) { f in
                            filaFiltro(f.activo ? f.nombre : L.t("\(f.nombre) (archivado)", "\(f.nombre) (archived)"),
                                       marcada: vm.filtroFondo == f.id) { vm.filtroFondo = f.id }
                        }
                    }
                }
                Section(L.t("CATEGORÍA", "CATEGORY")) {
                    ForEach(vm.categoriasChip, id: \.self) { c in
                        // `.buttonStyle(.plain)`: sin él el estilo automático del
                        // Button dentro del List pinta el label con el tint
                        // heredado del TabView, por encima del `.primary` que ya
                        // llevaba escrito, y las opciones salían todas en verde.
                        Button {
                            vm.filtroCategoria = (vm.filtroCategoria == c) ? nil : c
                        } label: {
                            HStack {
                                Text(c).foregroundStyle(.primary)
                                Spacer()
                                if vm.filtroCategoria == c {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(Paleta.brand)
                                        .fontWeight(.semibold)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                // Cada tipo tiene su estado. "Sin depositar" es de los
                // ingresos —un gasto no entra en un corte—, así que en Gastos
                // el filtro devolvía siempre cero resultados. Ahí lo que se
                // busca es lo que quedó marcado para revisar.
                Section(L.t("ESTADO", "STATUS")) {
                    if vm.tipo == .ingreso {
                        Toggle(L.t("Sin depositar", "Not deposited"), isOn: $vm.soloSinDepositar)
                            .tint(Paleta.brand)
                    } else {
                        Toggle(L.t("Marcados como pendientes", "Flagged for review"),
                               isOn: $vm.soloPendientes)
                            .tint(Paleta.brand)
                    }
                }
            }
            // **`.inset` y no `.insetGrouped`.** La hoja YA es una superficie:
            // con el estilo agrupado, cada sección traía además su propia
            // tarjeta con fondo y esquinas DENTRO de ella, y sobre el material
            // translúcido eso se leía como papel encima de papel. `.inset`
            // conserva los márgenes y los separadores, y deja que la superficie
            // la ponga la hoja, que es de quien es.
            .listStyle(.inset)
            .navigationTitle(compacto ? L.t("Periodo y filtros", "Period & filters")
                                      : L.t("Filtros", "Filters"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // **Los dos botones no pueden pesar igual.** Eran texto plano
                // con el mismo verde: uno destruye y el otro confirma, y a
                // igual peso la mano va al que está más cerca. "Listo" es la
                // acción principal y va en glass prominente; "Limpiar",
                // secundaria, en glass y sin el verde de marca.
                ToolbarItem(placement: .topBarLeading) {
                    Button(L.t("Limpiar", "Clear")) {
                        vm.filtroCategoria = nil
                        vm.filtroFondo = nil
                        vm.soloSinDepositar = false
                        vm.soloPendientes = false
                    }
                    // Sin `buttonStyle`: el sistema ya le pone su cápsula, y
                    // forzarle `.glass` la ensancha hasta salirse del borde —se
                    // leía "le" en vez de "Clear"—. Lo que sí pierde es el
                    // verde de marca: el verde es de la acción que confirma.
                    .disabled(filtrosActivos == 0)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(L.t("Listo", "Done")) { mostrarFiltros = false }
                        .fontWeight(.semibold)
                        .buttonStyle(.glassProminent)
                        .tint(Paleta.brand)
                }
            }
        }
        // Elección corta: dos detents y arrastre. Abre grande cuando el
        // contenido no cabe en media pantalla.
        .hojaEleccion(grande: filasFiltros > Self.filasEnMedium)
    }

    /// Cuántas filas caben en `.medium` antes de que la lista se corte, medido
    /// en pantalla. Por encima de eso la hoja abre grande: que una hoja nazca
    /// con contenido cortado es lo mismo que no tenerlo.
    private static let filasEnMedium = 7

    /// Las filas que va a dibujar la hoja: el total, los meses (+ "todos"),
    /// las categorías y el interruptor de estado.
    private var filasFiltros: Int {
        1 + (compacto ? vm.mesesDisponibles.count + 1 : 0) + vm.categoriasChip.count + 1
            + (fondos.hayFondos ? fondos.fondos.count + 2 : 0)
    }

    /// El selector de mes, **con el mes escrito y su chevron**. El chevron es
    /// lo que dice que despliega algo; sin él el botón se lee como una
    /// etiqueta. Y el mes va escrito y no detrás de tres puntos porque en una
    /// tesorería el periodo no es un ajuste cualquiera: es la diferencia entre
    /// estar mirando septiembre o agosto. Es además donde se recupera el
    /// subtítulo que se va con el título.
    ///
    /// Ofrece solo los meses con movimientos —un calendario libre dejaría caer
    /// en meses vacíos— más "Todos los meses".
    private var selectorMes: some View {
        Menu {
            ForEach(vm.mesesDisponibles, id: \.self) { m in
                opcionMes(Fechas.mes(m), marcada: vm.mes == m) { vm.mes = m }
            }
            Divider()
            opcionMes(Self.todosLosMeses, marcada: vm.mes == nil) { vm.mes = nil }
        } label: {
            HStack(spacing: 4) {
                // Abreviado en el teléfono, donde el ancho de la barra decide;
                // entero en iPad, donde la cabecera de la columna tiene sitio.
                Text(compacto ? etiquetaMesCorta : etiquetaMes).lineLimit(1)
                Image(systemName: "chevron.down").font(.caption.weight(.semibold))
            }
            .font(.subheadline.weight(.medium))
        }
        .buttonStyle(.glass)
        .tint(vm.mes != nil ? Paleta.brand : nil)
    }

    /// `Label` con palomita en vez de `Toggle`: dentro de un `Menu` la palomita
    /// es la convención del sistema para "esta es la opción vigente".
    @ViewBuilder
    private func opcionMes(_ texto: String, marcada: Bool,
                           _ accion: @escaping () -> Void) -> some View {
        Button(action: accion) {
            if marcada { Label(texto, systemImage: "checkmark") } else { Text(texto) }
        }
    }

    // MARK: - Tarjeta del teléfono

    private func tarjeta(_ m: Movimiento,
                         marcas: (vistos: [String: BancoLineaFila], sinLlegar: Set<String>),
                         cortes: [String: (fecha: String, depositado: Bool)]) -> some View {
        let linea = marcas.vistos[m.id]
        let estado = estadoTarjeta(m, linea: linea, sinLlegar: marcas.sinLlegar.contains(m.id))
        let categoria = Catalogos.etiquetaDeCategoria(m.categoria)
        let persona = m.persona.flatMap { $0.isEmpty ? nil : $0 }
        let color = Paleta.categoria(m.claveCategoria, nombre: m.categoria)
        // Gasto: lo grande es a quién se pagó («John») y debajo la categoría.
        // Ingreso: lo grande es la categoría («Diezmo») y debajo quién la dio.
        let titulo = m.esIngreso ? categoria : (persona ?? categoria)
        let detalle = m.esIngreso ? (persona ?? L.t("Sin aportante", "No contributor"))
                                  : (persona == nil ? nil : categoria)
        let tercero: DatoFranja = m.esIngreso
            ? .init(rotulo: L.t("Depósito", "Deposit"),
                    valor: m.sinDepositar ? L.t("Pendiente", "Pending")
                                          : cortes[m.id].map { Fechas.diaLegibleCorto($0.fecha) } ?? L.t("Hecho", "Done"))
            : .init(rotulo: L.t("Banco", "Bank"),
                    valor: linea.map { Fechas.diaLegibleCorto($0.fecha) } ?? "—")
        return TarjetaLista(
            cabecera: fechaTarjeta(m.fecha),
            capsulas: estado.capsula.map { [$0] } ?? [],
            icono: IconoTarjetaMovimiento(simbolo: Paleta.iconoCategoria(m.claveCategoria, nombre: m.categoria),
                                          color: color, linea: linea),
            titulo: titulo,
            detalle: detalle,
            cifra: Money.firmado(m.monto, ingreso: m.esIngreso),
            colorCifra: Money.color(ingreso: m.esIngreso),
            franja: [.init(rotulo: "Folio", valor: m.folio),
                     .init(rotulo: L.t("Método", "Method"), valor: Catalogos.etiquetaDeMetodo(m.metodo)),
                     tercero],
            tono: estado.tono
        ) {
            AnyView(accionesMenu(m))
        }
    }

    // MARK: - Fila del iPad

    private func filaVuelo(_ m: Movimiento,
                           marcas: (vistos: [String: BancoLineaFila], sinLlegar: Set<String>),
                           cortes: [String: (fecha: String, depositado: Bool)]) -> some View {
        let cal = Calendar.current
        let hoy = cal.isDateInToday(m.fecha)
        let dia = L.formateador("EEE").string(from: m.fecha).replacingOccurrences(of: ".", with: "")
        return FilaVuelo(
            grande: String(cal.component(.day, from: m.fecha)),
            rotuloGrande: hoy ? L.t("HOY", "TODAY") : dia.uppercased(),
            simboloArriba: Paleta.iconoCategoria(m.claveCategoria, nombre: m.categoria),
            colorSimboloArriba: Paleta.categoria(m.claveCategoria, nombre: m.categoria),
            arriba: "Folio \(m.folio)",
            estados: [estadoFila(m, linea: marcas.vistos[m.id],
                                 sinLlegar: marcas.sinLlegar.contains(m.id), corte: cortes[m.id])],
            titulo: m.titular,
            dato1: DatoFila(simbolo: m.esIngreso ? "arrow.down.left" : "arrow.up.right",
                            texto: Money.firmado(m.monto, ingreso: m.esIngreso),
                            colorTexto: Money.color(ingreso: m.esIngreso),
                            fondo: Money.color(ingreso: m.esIngreso),
                            tintaIcono: Paleta.sobreRelleno),
            dato2: DatoFila(simbolo: SimboloMetodo.de(m.metodo),
                            texto: Catalogos.etiquetaDeMetodo(m.metodo)),
            // El logo de Plaid junto al nombre, como en el Banco, solo cuando
            // la línea emparejada lo trae: las demás filas quedan como antes.
            icono: marcas.vistos[m.id].flatMap { l in
                l.logoUrl == nil || l.pendiente ? nil : AnyView(BancoIcono(linea: l, tamano: 28))
            }
        )
    }

    /// El estado de la esquina, en el mismo orden que la cápsula del teléfono:
    /// primero si subió, luego lo que pide algo, y por último el banco.
    private func estadoFila(_ m: Movimiento, linea: BancoLineaFila?, sinLlegar: Bool,
                            corte: (fecha: String, depositado: Bool)?) -> EstadoFila {
        switch motor.subida("movimiento", m.id) {
        case .noSubio: return EstadoFila(texto: L.t("No subió", "Upload failed"), color: Paleta.negativo)
        case .enCola:  return EstadoFila(texto: L.t("Sin subir", "Not uploaded"), color: Paleta.aviso)
        case .alDia:   break
        }
        let banco = L.t("Banco", "Bank")
        let deposito = L.t("Depósito", "Deposit")
        if m.esIngreso {
            if let linea { return EstadoFila(prefijo: banco, texto: Fechas.diaLegibleCorto(linea.fecha), color: Paleta.brand) }
            if m.sinDepositar {
                // En un corte que aún no se lleva al banco: ya está apartado,
                // no es lo mismo que suelto.
                if let corte, !corte.depositado {
                    return EstadoFila(prefijo: deposito, texto: L.t("Corte ", "Batch ") + Fechas.diaLegibleCorto(corte.fecha), color: .primary)
                }
                return EstadoFila(prefijo: deposito, texto: L.t("Pendiente", "Pending"), color: Paleta.aviso)
            }
            return EstadoFila(prefijo: deposito, texto: corte.map { Fechas.diaLegibleCorto($0.fecha) } ?? L.t("Hecho", "Done"), color: .primary)
        }
        if m.marcadoPendiente { return EstadoFila(texto: L.t("Pendiente de revisar", "Flagged for review"), color: Paleta.aviso) }
        if let linea { return EstadoFila(prefijo: banco, texto: Fechas.diaLegibleCorto(linea.fecha), color: Paleta.brand) }
        if sinLlegar { return EstadoFila(prefijo: banco, texto: L.t("Sin llegar", "Not there yet"), color: Paleta.aviso) }
        return EstadoFila(prefijo: banco, texto: "—", color: .secondary)
    }

    /// **Una sola cápsula, la que manda**, y de ella sale el color de la franja.
    /// El orden es el de `etiquetaEstado`: primero si subió, luego lo que pide
    /// algo (sin depositar, pendiente) y por último el banco.
    private func estadoTarjeta(_ m: Movimiento, linea: BancoLineaFila?, sinLlegar: Bool)
        -> (capsula: CapsulaTarjeta?, tono: TonoFranja) {
        if let e = etiquetaEstado(m) {
            let rojo = e.tinta == Paleta.negativo
            return (.init(texto: e.texto, color: rojo ? Paleta.negativo : Paleta.aviso), rojo ? .rojo : .aviso)
        }
        if linea != nil {
            return (.init(texto: L.t("En banco", "In bank"), color: Paleta.brand), .verde)
        }
        if sinLlegar {
            return (.init(texto: L.t("Sin llegar al banco", "Not at the bank yet"), color: Paleta.aviso), .aviso)
        }
        return (nil, .gris)
    }

    /// «Mié, 7 oct» · «Wed, Oct 7»; con el año si no es el de ahora.
    private func fechaTarjeta(_ d: Date) -> String {
        let cal = Calendar.current
        let esteAnio = cal.component(.year, from: d) == cal.component(.year, from: Date())
        let formato = esteAnio ? L.t("EEE, d MMM", "EEE, MMM d") : L.t("EEE, d MMM yyyy", "EEE, MMM d, yyyy")
        let s = L.formateador(formato).string(from: d).replacingOccurrences(of: ".", with: "")
        return s.prefix(1).uppercased() + s.dropFirst()
    }

    /// El ⋯ repite lo que se hace al deslizar y añade lo que ya existe en la
    /// ficha. Lo destructivo, al final y aparte.
    @ViewBuilder
    private func accionesMenu(_ m: Movimiento) -> some View {
        if candado.bloqueado(m.fecha) { accionesMenuCerrado(m) } else { accionesMenuAbierto(m) }
    }

    /// **C12b: apagadas, no escondidas**, y delante el porqué. El comprobante sí:
    /// añadirlo no cambia ninguna cifra firmada.
    @ViewBuilder
    private func accionesMenuCerrado(_ m: Movimiento) -> some View {
        let p = CandadoDeMeses.periodo(m.fecha), mes = candado.nombre(p)
        Section(candado.previo(p)
                ? L.t("\(mes) está bloqueado. Va antes del primer cierre.", "\(mes) is locked. It’s before the first close.")
                : L.t("\(mes) está cerrado. Para cambiarlo, hay que reabrirlo.", "\(mes) is closed. To change it, it has to be reopened.")) {
            if m.comprobante == nil {
                Button { comprobantePara = m } label: {
                    Label(L.t("Adjuntar comprobante", "Attach receipt"), systemImage: "paperclip")
                }
            }
            ShareLink(item: "\(m.titular) — \(Money.fmt(m.monto)) (\(m.metodo)) · Folio \(m.folio)") {
                Label(L.t("Compartir", "Share"), systemImage: "square.and.arrow.up")
            }
        }
        Section {
            Button {} label: { Label(L.t("Editar", "Edit"), systemImage: "pencil") }
            if fondos.hayFondos {
                Button {} label: { Label(L.t("Cambiar de fondo", "Change fund"), systemImage: "banknote") }
            }
            if !m.esIngreso {
                Button {} label: { Label(L.t("Marcar como pendiente", "Flag for review"), systemImage: "flag") }
            }
            if puedeEliminar {
                Button {} label: { Label(L.t("Eliminar", "Delete"), systemImage: "trash") }
            }
        }
        .disabled(true)
    }

    @ViewBuilder
    private func accionesMenuAbierto(_ m: Movimiento) -> some View {
        Button { hoja = .editar(m) } label: {
            Label(L.t("Editar", "Edit"), systemImage: "pencil")
        }
        if m.comprobante == nil {
            Button { comprobantePara = m } label: {
                Label(L.t("Adjuntar comprobante", "Attach receipt"), systemImage: "paperclip")
            }
        }
        // F3 nota 6: el fondo, con el actual marcado y candado en los
        // restringidos. Solo si la iglesia separa fondos.
        if fondos.hayFondos {
            Menu {
                Picker(L.t("Fondo", "Fund"), selection: Binding(get: { m.fondo ?? "" },
                                                                 set: { cambiarFondo(m, a: $0.isEmpty ? nil : $0) })) {
                    Text(L.t("Fondo general", "General fund")).tag("")
                    ForEach(fondos.activos + fondos.fondos.filter { !$0.activo && $0.id == m.fondo }) { f in
                        if f.restringido {
                            Label(f.nombre, systemImage: "lock.fill").tag(f.id)
                        } else {
                            Text(f.nombre).tag(f.id)
                        }
                    }
                }
            } label: {
                Label(L.t("Fondo", "Fund"), systemImage: "banknote")
            }
        }
        if !m.esIngreso {
            Button { alternarPendiente(m) } label: {
                if m.marcadoPendiente {
                    Label(L.t("Quitar la marca de pendiente", "Remove flag"), systemImage: "flag.slash")
                } else {
                    Label(L.t("Marcar como pendiente", "Flag for review"), systemImage: "flag")
                }
            }
        }
        if puedeEliminar {
            Divider()
            Button(role: .destructive) { movimientoAEliminar = m } label: {
                Label(L.t("Eliminar", "Delete"), systemImage: "trash")
            }
        }
    }

    /// La señal de estado de una fila, si la hay. **Cada tipo tiene la suya**:
    /// "Sin depositar" es de ingresos —un gasto no entra en un corte— y
    /// "Pendiente" es de gastos.
    ///
    /// La fila solo sabía de la primera, así que un gasto marcado para revisar
    /// no llevaba ninguna marca en la lista, aunque el filtro "Marcados como
    /// pendientes" sí lo encontrara y la ficha sí lo dijera: se filtraba a
    /// ciegas y, al volver de la ficha, la lista no recordaba cuál era.
    /// La pastilla de la derecha de una fila: qué dice y de qué color.
    ///
    /// **El estado de subida manda sobre los demás.** Si un movimiento no ha
    /// salido del teléfono, que esté "sin depositar" es un detalle de después:
    /// lo primero que hay que saber es que el servidor todavía no lo tiene.
    /// Antes esta pastilla no lo decía en ninguna parte, y por eso un día
    /// entero con la contabilidad parada se vio como una pantalla normal.
    private func etiquetaEstado(_ m: Movimiento) -> (texto: String, tinta: Color, fondo: Color)? {
        switch motor.subida("movimiento", m.id) {
        case .noSubio:
            return (L.t("No subió", "Upload failed"), Paleta.negativo, Paleta.negativoFill)
        case .enCola:
            return (L.t("Sin subir", "Not uploaded"), Paleta.aviso, Paleta.avisoFill)
        case .alDia:
            break
        }
        if m.esIngreso {
            return m.sinDepositar
                ? (L.t("Sin depositar", "Not deposited"), Paleta.aviso, Paleta.avisoFill)
                : nil
        }
        return m.marcadoPendiente
            ? (L.t("Pendiente", "Flagged"), Paleta.aviso, Paleta.avisoFill)
            : nil
    }

}

/// **El icono de la tarjeta del teléfono, con el logo de Plaid** si la línea
/// del banco emparejada lo trae (Walmart, E-ZPass); si no —o si el logo no
/// baja—, el de la categoría de siempre.
private struct IconoTarjetaMovimiento: View {
    let simbolo: String
    let color: Color
    let linea: BancoLineaFila?
    @ScaledMetric(relativeTo: .title2) private var lado: CGFloat = 44

    var body: some View {
        if let linea, !linea.pendiente, let texto = linea.logoUrl, let url = URL(string: texto) {
            AsyncImage(url: url) { fase in
                if let imagen = fase.image {
                    imagen.resizable().scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: lado * 0.24, style: .continuous))
                } else {
                    IconoTarjeta(simbolo: simbolo, color: color)
                }
            }
            .frame(width: lado, height: lado)
            .accessibilityHidden(true)
        } else {
            IconoTarjeta(simbolo: simbolo, color: color)
        }
    }
}
