import SwiftUI

/// Pantalla "Por revisar": bandeja de asuntos que necesitan atención (esperan
/// visto bueno, sin comprobante, duplicados, etc.). Chips de filtro por tipo,
/// lista maestro-detalle, acciones por tipo (Aprobar/Editar/Devolver/…), toast
/// con Deshacer y "Aprobar todo". Fiel al handoff.
struct RevisarView: View {
    @Environment(Navegacion.self) private var nav: Navegacion?
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?
    /// **La misma bandeja que cuenta los badges.** Con un ViewModel propio,
    /// aprobar aquí no movía el número de la pestaña ni el de la barra lateral
    /// hasta relanzar la app (QA del 12-oct). Es lo que ya hace el Mac.
    @State private var vm = RevisarViewModel.compartido
    /// El asunto al que se le está buscando el comprobante.
    @State private var adjuntando: Revision?
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var tamanoLetra
    @State private var abierto: Revision?
    @State private var editando: Revision?
    /// F10: el traspaso que pide el aviso de fondo, y el gasto que se abre
    /// para cambiarle el fondo.
    @State private var traspaso: PedidoTraspaso?
    /// «Ver el presupuesto» de un aviso P8, en el teléfono: el detalle de la
    /// categoría que se pasó, empujado en la pila de Por revisar.
    @State private var filaPresupuesto: FilaPresupuesto?
    @State private var cambiandoFondo: Movimiento?
    /// La bandeja del iPad ancho (handoff 7, 4m): Pendientes o Archivados.
    /// Archivado es lo que ya no pide nada —`Revision.archivado`—, que hoy son
    /// los miembros dados de baja.
    @State private var verArchivados = false
    @State private var soloCierre = false
    /// El movimiento de cada asunto, para la cabecera y «Antes de aprobar».
    @State private var movimientos: [String: Movimiento] = [:]
    @State private var fondos = FondosViewModel.compartido
    /// La línea del banco de cada asunto: la del movimiento o, en un ingreso
    /// en efectivo, la del depósito de su corte.
    @State private var lineas: [String: BancoLineaFila] = [:]
    @State private var hayBanco = false
    /// El filtro del teléfono (handoff 8, 7c). El de tipo (`vm.filtro`) es del iPad.
    @State private var filtroTelefono: FiltroTelefono
    /// C17: abierta desde la preparación de un mes, empieza por lo que lo
    /// impide cerrar.
    private let mes: String?
    /// C12: lo de un mes cerrado se ve, y sus arreglos salen apagados.
    @State private var candado = CandadoDeMeses.compartido
    /// C14: descartar pregunta antes.
    @State private var descartando: Revision?
    @State private var cierreAbierto: Revision?

    init(mes: String? = nil) {
        self.mes = mes
        _filtroTelefono = State(initialValue: mes == nil ? .todos : .mes)
    }

    var body: some View {
        GeometryReader { geo in
            if geo.size.width >= Esp.anchoMaestroDetalle {
                HStack(spacing: 0) {
                    // Ancha a propósito: las filas llevan sus botones dentro.
                    // Sin material detrás de la columna — ahí no tenía nada que
                    // difuminar y se resolvía como un gris plano; el material
                    // vive donde la lista pasa por debajo. Mismo cambio que ya
                    // se hizo en Ingresos/Gastos, Aportantes y Depósitos.
                    // **El iPad ancho con el handoff 7 (4m)**: filas de vuelo,
                    // Pendientes/Archivados y la ficha que dice qué falta
                    // antes de aprobar. El teléfono y el iPad estrecho siguen
                    // como estaban.
                    listaAncha
                        .frame(width: Esp.columnaLista(geo.size.width))
                    Divider()
                    if let a = vm.seleccion {
                        if a.tipo.esDelCierre { DetalleAvisoCierre(asunto: a, enDetalle: true).id(a.id) } else { fichaAncha(a) }
                    } else { vacio }
                }
            } else {
                // **El iPad estrecho también con el handoff 7** (como en el
                // Registro): desde que lista y ficha van juntas a partir de
                // 740 pt, una ventana a la mitad del 13" en horizontal llega
                // aquí siendo regular, y caía en la lista del teléfono, sin
                // Pendientes/Archivados.
                Group {
                    if sizeClass == .compact { listaPhone } else { listaAncha }
                }
                    .background(Color(.systemGroupedBackground))
                    .navigationDestination(item: $filaPresupuesto) { f in DetallePresupuestoIOS(fila: f, vista: .anio) }
                    .navigationDestination(item: $abierto) { a in
                        // **El asunto se busca por id, no se usa la copia que
                        // se empujó.** `abierto` guarda el valor que había al
                        // tocar la fila, así que tras corregir el importe la
                        // ficha seguía enseñando la cifra vieja hasta salir y
                        // volver a entrar —medido el 9-sep: la lista decía
                        // −$1.00 y la ficha abierta encima, −$600.00—. La
                        // columna del iPad ya lo hacía bien porque lee
                        // `vm.seleccion`, que es una búsqueda por id.
                        // Barra vacía: el H1 del detalle ya dice el asunto.
                        let vigente = vm.todos.first { $0.id == a.id } ?? a
                        if vigente.tipo.esDelCierre {
                            DetalleAvisoCierre(asunto: vigente)
                        } else if sizeClass == .compact {
                            detalle(vigente)
                                .navigationTitle("").navigationBarTitleDisplayMode(.inline)
                        } else {
                            fichaAncha(vigente)
                                .navigationTitle("").navigationBarTitleDisplayMode(.inline)
                        }
                    }
            }
        }
        .encabezadoNav(L.t("Por revisar", "To review"), subtituloBarra)
        // Grande solo en iPad, igual que en Depósitos: en el teléfono la raíz
        // no scrollea y el título grande dejaba una franja vacía. **En la
        // barra (`.inlineLarge`), no debajo**: con `.large` y la barra lateral
        // abierta la barra nacía recogida y el título no se veía (12-oct, el
        // mismo fallo y el mismo arreglo que `BancoView`).
        .toolbarTitleDisplayMode(sizeClass == .compact ? .inline : .inlineLarge)
        .toolbar {
            // **Sin cápsula cuando no es un botón.** Con cero aprobables esto
            // es un texto —lo dice `aprobarTodo`—, pero el sistema le pone su
            // cristal igual y "0 of 16 ready" se lee como un control que no
            // responde, que es justo lo que esta pantalla dejó de hacer.
            //
            // **Y sin la del sistema cuando SÍ es un botón.** El botón ya trae
            // su cápsula (`.buttonStyle(.glass)`, con el verde de marca), y
            // con `.automatic` la barra le ponía la suya detrás: salían dos
            // cápsulas de cristal, una dentro de otra. Visto por Iván en su
            // iPhone el 23-sep con "Approve 1 of 10".
            ToolbarItem(placement: .topBarTrailing) { aprobarTodo }
                .sharedBackgroundVisibility(.hidden)
        }
        .overlay(alignment: .bottom) { toastView }
        .animation(.snappy, value: vm.toast?.id)
        .navigationDestination(item: $cierreAbierto) { DetalleAvisoCierre(asunto: $0) }
        .confirmationDialog(L.t("¿Descartar «\(descartando?.concepto ?? "")»?", "Discard «\(descartando?.concepto ?? "")»?"),
                            isPresented: Binding(get: { descartando != nil }, set: { if !$0 { descartando = nil } }),
                            titleVisibility: .visible, presenting: descartando) { a in
            Button(L.t("Descartar", "Discard"), role: .destructive) { Task { await vm.resolver(a, kind: .descartar); await subir() } }
        } message: { _ in
            Text(L.t("Queda apuntado en el Registro.", "It stays noted in the Log."))
        }
        .sheet(item: $editando) { a in
            EditarAsuntoView(r: a) { concepto, importe, categoria, metodo, aportante, uid, fecha in
                Task {
                    await vm.editar(id: a.id, concepto: concepto, importe: importe,
                                    categoria: categoria, metodo: metodo,
                                    aportante: aportante, aportanteUid: uid, fecha: fecha)
                    await subir()
                }
            }
        }
        .sheet(item: $traspaso, onDismiss: { Task { await vm.cargar() } }) { p in HojaTraspasoIOS(pedido: p) }
        .sheet(item: $cambiandoFondo) { m in
            NuevoMovimientoView(tipo: m.tipo, folio: m.folio, existente: m) { nuevo in
                Task {
                    try? await repositorioMovimientos().actualizar(nuevo)
                    await fondos.cargarSaldos()
                    await vm.cargar()
                    await subir()
                }
            }
        }
        .elegirComprobante(item: $adjuntando) { a, resultado in
            if case .success(let url) = resultado {
                Task { await adjuntar(url, a) }
            }
        }
        .task { await vm.cargar() }
        .task { await fondos.cargar() }
        // Por CONTENIDO y no por id: editar el importe o adjuntar el
        // comprobante no cambia el id del asunto, y la ficha se quedaba vieja.
        .task(id: vm.todos) { await cargarMovimientos() }
        .sincronizable {
            // El banco y las firmas se mueven sin que cambie qué meses hay.
            if candado.ultimo != nil { await CierreViewModel.compartido.cargar() }
            await vm.cargar()
        }
    }

    private func cargarMovimientos() async {
        let repo = repositorioMovimientos()
        var m: [String: Movimiento] = [:]
        for r in vm.todos {
            if let id = RevisarCalculado.idDelRegistro(r.id, prefijo: "tx"),
               let mov = try? await repo.porId(id) { m[r.id] = mov }
        }
        let marcas = BancoRepository.marcasDeLista()
        var l: [String: BancoLineaFila] = [:]
        for (asunto, mov) in m {
            if let v = marcas.vistos[mov.id] {
                l[asunto] = v
            } else if mov.esIngreso, let dep = OfflineDepositosRepository.corteDelMovimiento(mov.id)?.depositoId,
                      let v = marcas.vistos[dep] {
                l[asunto] = v
            }
        }
        movimientos = m
        lineas = l
        hayBanco = BancoRepository.estado().hayBanco
    }

    /// El subtítulo dice lo que hay, no solo cuántos: "movimientos esperan tu
    /// visto bueno" era falso desde que la bandeja lista siete cosas distintas
    /// y solo una es un visto bueno pendiente.
    private var subtituloBarra: String {
        if let mes, filtroTelefono == .mes {
            let n = vm.todos.filter { cae($0, en: .mes) }.count
            return L.t("\(n) de \(FechasCierre.mes(mes))", "\(n) from \(FechasCierre.mes(mes))")
        }
        let n = vm.porRevisarCount
        return L.t("\(n) asunto\(n == 1 ? "" : "s") por revisar",
                   "\(n) item\(n == 1 ? "" : "s") to review")
    }

    // MARK: - Toast

    /// **El aviso de deshacer, legible en los dos temas.**
    ///
    /// El fondo era `Color(.label)` con el texto en `.white`: en claro eso es
    /// negro sobre blanco y se lee, pero `.label` en OSCURO es blanco — y el
    /// texto seguía siendo blanco. El mensaje desaparecía entero y solo quedaba
    /// "Deshacer" flotando en una barra en blanco. Un aviso que dice qué acabas
    /// de hacer, ilegible justo donde se puede deshacer.
    ///
    /// Ahora es material, como el resto de las superficies flotantes de la app,
    /// con el texto en `.primary`: los dos se invierten juntos y no hay tema en
    /// el que coincidan.
    /// **Con cero aprobables no hay botón, hay una frase.**
    ///
    /// Iba siempre en cápsula de glass y se apagaba con `.disabled`. Medido en
    /// pantalla, ese estado da **1.70:1** de contraste —el mínimo para texto
    /// normal es 4.5:1—: la etiqueta se borraba y quedaba una cápsula vacía. No
    /// era el verde de marca: sin `tint` daba exactamente lo mismo. Es
    /// `.disabled` sobre `.glass`, que atenúa la etiqueta contra un material
    /// que ya es casi blanco.
    ///
    /// Y el problema no era solo de contraste. Con cero aprobables ese control
    /// no puede hacer nada: los asuntos de la lista piden vincular aportante o
    /// adjuntar comprobante, uno por uno. Una cápsula que parece botón y no
    /// responde promete algo que no cumple, que es justo lo que esta pantalla
    /// dejó de hacer cuando sus botones dejaron de apagar el aviso sin arreglar
    /// nada.
    ///
    /// Así que con cero se lee como lo que es, información: cuántos de los
    /// pendientes están listos para aprobarse en bloque —ninguno— dicho en
    /// texto legible. En cuanto hay uno, vuelve la cápsula verde y vuelve a ser
    /// una acción. El color va con `.primary` rebajado y no con `.secondary`,
    /// que se queda en 3.29:1: rebajado da 6.3:1 en claro y sube en oscuro,
    /// porque `.primary` ya cambia de lado con la apariencia.
    @ViewBuilder
    private var aprobarTodo: some View {
        if vm.porRevisarCount == 0 || filtroTelefono == .mes {
            // Con el filtro de un mes tampoco: aprobaría también lo de otros.
            // **Con cero pendientes no va nada.** El texto de abajo cuenta
            // cuántos de los pendientes están listos, y con ninguno pendiente
            // decía "0 de 0 listos" — que no informa de nada y además se
            // truncaba a "0 of 0 re…" en el teléfono. Lo que pasa cuando la
            // bandeja está vacía ya lo dice la propia bandeja.
            EmptyView()
        } else if vm.aprobablesCount == 0 {
            // Sin el «de N»: el total ya lo dice el subtítulo («2 por revisar»),
            // y con él se cortaba a «0 of 2 re…» en el iPhone (Iván, 11-oct).
            Text(L.t("0 listos", "0 ready"))
                .font(.subheadline)
                .foregroundStyle(.primary.opacity(0.7))
                .lineLimit(1).fixedSize()
        } else {
            // El conteo dice cuántos de los pendientes va a tocar: antes decía
            // "Aprobar todo" y aprobaba también el duplicado y el gasto sin
            // comprobante que había en la lista.
            Button { Task { await vm.aprobarTodo(); await subir() } } label: {
                Text(vm.aprobablesCount == vm.porRevisarCount
                     ? L.t("Aprobar todo", "Approve all")
                     : L.t("Aprobar \(vm.aprobablesCount) de \(vm.porRevisarCount)",
                           "Approve \(vm.aprobablesCount) of \(vm.porRevisarCount)"))
            }
            .buttonStyle(.glass)
            .tint(Paleta.brand)
        }
    }

    @ViewBuilder
    private var toastView: some View {
        if let t = vm.toast {
            HStack(spacing: 14) {
                Text(t.mensaje).font(.subheadline).lineLimit(2)
                Spacer(minLength: 8)
                if t.deshacible {
                    Button(L.t("Deshacer", "Undo")) { Task { await vm.deshacer(); await subir() } }
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Paleta.brand)
                }
            }
            .padding(.horizontal, Esp.tarjeta).padding(.vertical, 12)
            // **Cristal, no material opaco con filete y sombra.** Era
            // `.thickMaterial` + un borde de 0.5 y una sombra, que es la
            // receta de un aviso flotante de iOS 18: tres capas dibujadas para
            // fingir que algo está encima. El cristal ya trae el borde y la
            // profundidad, y además refracta lo que pasa por debajo —que en
            // esta pantalla es la lista que acaba de cambiar—, cosa que el
            // material opaco tapaba.
            //
            // El texto se queda en `.primary`. Medido el 16-sep-2026 sobre la
            // captura, con el aviso encima de la lista: **20.65:1 en claro y
            // 13.57:1 en oscuro**, y el "Deshacer" en verde de marca a 5.20:1
            // y 4.60:1. Los cuatro por encima del 4.5:1 que pide el texto
            // normal.
            .glassEffect(.regular, in: .capsule)
            // Separado del borde: pegado a 16 pt quedaba contra la barra de
            // pestañas, y las dos cápsulas se leían como una sola pieza rota.
            .padding(.horizontal, Esp.pantalla).padding(.bottom, Esp.panel)
            .frame(maxWidth: 520)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .task(id: t.id) {
                // **Cancelado no es vencido.** Al resolver desde la ficha, el
                // aviso nace tapado por ella y la vuelta atrás corta esta
                // espera: con `try?` se borraba antes de verse.
                do { try await Task.sleep(nanoseconds: 4_500_000_000) } catch { return }
                if vm.toast?.id == t.id { vm.toast = nil }
            }
        }
    }

    // MARK: - Lista

    /// **La bandeja vacía dice por qué está vacía.** Con cero asuntos las dos
    /// listas dibujaban un `ForEach` sin elementos y la pantalla se quedaba en
    /// blanco: ni un icono ni una línea, indistinguible de una pantalla rota o
    /// de una que no terminó de cargar. Lo vio Iván en su iPhone.
    ///
    /// Son tres casos distintos y se dicen distintos: todavía cargando, no hay
    /// nada —que es una buena noticia y se escribe como tal—, y hay asuntos
    /// pero el filtro los esconde, que se arregla quitando el filtro y por eso
    /// lleva el botón para quitarlo.
    @ViewBuilder
    private var bandejaVacia: some View {
        if vm.cargando && vm.todos.isEmpty {
            ProgressView().controlSize(.large)
        } else if vm.todos.isEmpty {
            ContentUnavailableView(
                L.t("Todo al día", "All caught up"),
                systemImage: "checkmark.circle",
                description: Text(L.t("No hay nada que revisar. Lo que necesite visto bueno, comprobante o una corrección aparecerá aquí.",
                                      "Nothing to review. Anything needing approval, a receipt or a fix will show up here.")))
        } else if vm.visibles.isEmpty {
            ContentUnavailableView {
                Label(L.t("Nada con este filtro", "Nothing with this filter"),
                      systemImage: "line.3.horizontal.decrease")
            } description: {
                Text(L.t("Hay \(vm.totalCount) asuntos, pero ninguno del tipo elegido.",
                         "There are \(vm.totalCount) items, but none of the chosen type."))
            } actions: {
                Button(L.t("Ver todos", "Show all")) { vm.filtro = nil }
                    .buttonStyle(.glass).tint(Paleta.brand)
            }
        }
    }

    // MARK: - Lista iPhone (tarjetas) · handoff 8, 7c

    /// Los filtros del teléfono. El diseño pedía Gastos, Depósitos y
    /// Ediciones; las ediciones no son asuntos, y lo archivado, que en el iPad
    /// va en su segmento, aquí es un filtro más.
    fileprivate enum FiltroTelefono: CaseIterable {
        case mes, todos, cierre, gastos, ingresos, cortes, archivados
        var etiqueta: String {
            switch self {
            case .mes:        return ""   // el nombre del mes, en `chipsTelefono`
            case .cierre:     return L.t("Cierre de mes", "Month-end close")
            case .todos:      return L.t("Todos", "All")
            case .gastos:     return L.t("Gastos", "Expenses")
            case .ingresos:   return L.t("Ingresos", "Income")
            case .cortes:     return L.t("Depósitos", "Deposits")
            case .archivados: return L.t("Archivados", "Archived")
            }
        }
    }

    private func cae(_ a: Revision, en f: FiltroTelefono) -> Bool {
        switch f {
        // Los que cuenta `cierre_ver`: sin aprobar y hasta el fin de ese mes.
        case .mes:
            guard let mes, a.tipo == .vistoBueno, let d = movimientos[a.id]?.fecha ?? a.editFecha else { return false }
            return CandadoDeMeses.periodo(d) <= mes
        case .cierre:     return a.tipo.esDelCierre
        case .todos:      return !a.archivado
        case .archivados: return a.archivado
        case .cortes:     return !a.archivado && a.tipo == .faltaFirma
        case .gastos:     return !a.archivado && movimientos[a.id].map { !$0.esIngreso } ?? (a.tipo != .faltaFirma && !a.tipo.esDelCierre && a.esGasto)
        case .ingresos:   return !a.archivado && movimientos[a.id].map(\.esIngreso) ?? false
        }
    }

    private var visiblesTelefono: [Revision] { vm.todos.filter { cae($0, en: filtroTelefono) } }

    private var chipsTelefono: some View {
        let opciones = FiltroTelefono.allCases.compactMap { f -> (id: FiltroTelefono, etiqueta: String, n: Int)? in
            let n = vm.todos.filter { cae($0, en: f) }.count
            // «Todos» siempre, y la elegida; las demás, solo si tienen algo.
            if f == .mes { return mes.map { (f, FechasCierre.Mes($0), n) } }
            return (f == .todos || f == filtroTelefono || n > 0) ? (f, f.etiqueta, n) : nil
        }
        return FilaCapsulasFiltro(opciones: opciones, elegida: $filtroTelefono)
    }

    private var listaPhone: some View {
        let delCierre = Dictionary(grouping: visiblesTelefono.filter(\.tipo.esDelCierre)) { $0.cierrePeriodo ?? "" }
        let resto = visiblesTelefono.filter { !$0.tipo.esDelCierre }
        return List {
            // C17: lo del cierre, junto y arriba.
            ForEach(delCierre.keys.sorted(by: >), id: \.self) { p in
                TarjetaAvisosCierre(periodo: p, asuntos: delCierre[p] ?? []) { a in vm.seleccionId = a.id; abierto = a }
                    .tarjetaDeLista()
            }
            if let mes, filtroTelefono == .mes, !resto.isEmpty {
                HStack {
                    Text(L.t("Impiden cerrar \(FechasCierre.mes(mes))", "Keeping \(FechasCierre.mes(mes)) from closing")).fontWeight(.semibold)
                    Spacer()
                    Text("\(resto.count)").foregroundStyle(.secondary).monospacedDigit()
                }
                .font(.subheadline).padding(.horizontal, 16)
                .tarjetaDeLista()
            }
            Section {
                ForEach(resto) { a in
                    tarjetaAsunto(a)
                        .contentShape(Rectangle())
                        .onTapGesture { vm.seleccionId = a.id; abierto = a }
                        // **Las acciones, al deslizar** (handoff 8): ya no van
                        // dentro de la tarjeta. Cada asunto enseña sus dos
                        // principales —Aprobar y Editar en un visto bueno,
                        // Adjuntar en un gasto sin recibo, Ir al corte…—; el
                        // resto, en el ⋯. Sin deslizar hasta el fondo: aprobar
                        // pone el dinero en los totales y no puede ser un
                        // accidente.
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            ForEach(Array(accionesDe(a).prefix(2).enumerated()), id: \.offset) { i, ac in
                                Button { activar(ac, a) } label: {
                                    Label(ac.label, systemImage: simboloAccion(ac.kind))
                                }
                                .disabled(apagada(ac, a))
                                .tint(i == 0 ? Paleta.brand : Color(.systemGray))
                            }
                        }
                        .tarjetaDeLista()
                }
            }
            if !resto.isEmpty && filtroTelefono != .archivados {
                Section {
                    Text(filtroTelefono == .mes && mes != nil
                         ? L.t("Al aprobarlos cambian los totales de \(FechasCierre.mes(mes!)). Por eso van antes de cerrar.",
                               "Approving them changes \(FechasCierre.mes(mes!))’s totals. That’s why they come before closing.")
                         : L.t("Desliza una tarjeta a la izquierda para ver sus acciones. Lo que apruebas entra en los totales del mes.",
                             "Swipe a card left to see its actions. What you approve counts in the monthly totals."))
                        .font(.subheadline).foregroundStyle(.secondary)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Paleta.sueloLista(columna: false))
        .safeAreaBar(edge: .top, spacing: 0) { chipsTelefono }
        .scrollEdgeEffectStyle(.soft, for: .all)
        .colchonInferior()
        .overlay {
            if visiblesTelefono.isEmpty && !vm.todos.isEmpty && !vm.cargando {
                ContentUnavailableView {
                    Label(L.t("Nada con este filtro", "Nothing with this filter"),
                          systemImage: "line.3.horizontal.decrease")
                } actions: {
                    Button(L.t("Ver todos", "Show all")) { filtroTelefono = .todos }
                        .buttonStyle(.glass).tint(Paleta.brand)
                }
            } else {
                bandejaVacia
            }
        }
    }

    /// **El asunto en la tarjeta de Ingresos y Gastos**: la fecha y qué espera
    /// arriba, a quién o qué en grande con la cifra al lado, y en la franja la
    /// categoría, el tipo y el recibo (el diseño ponía «Firmas 0 de 2», pero un
    /// gasto se aprueba con una sola: Iván eligió el recibo, 15-oct).
    private func tarjetaAsunto(_ a: Revision) -> some View {
        let m = movimientos[a.id]
        let colorCapsula = a.archivado ? CapsulaTarjeta.grisTerminal : a.tipo.color
        let franja: [DatoFranja] = {
            guard let m else {
                return a.campos.prefix(3).map { DatoFranja(rotulo: $0.label, valor: $0.valor) }
            }
            let cat = Catalogos.etiquetaDeCategoria(m.categoria)
            let tercero: DatoFranja = m.esIngreso
                ? .init(rotulo: L.t("Banco", "Bank"), valor: lineas[a.id].map { Fechas.diaLegibleCorto($0.fecha) } ?? L.t("Aún no", "Not yet"))
                : .init(rotulo: L.t("Recibo", "Receipt"), valor: m.comprobante == nil ? L.t("Falta", "Missing") : L.t("Adjunto", "Attached"))
            var datos: [DatoFranja] = [.init(rotulo: L.t("Categoría", "Category"), valor: cat.isEmpty ? "—" : cat),
                    .init(rotulo: L.t("Tipo", "Type"), valor: m.esIngreso ? L.t("Ingreso", "Income") : L.t("Gasto", "Expense")),
                    tercero]
            // F3 nota 3: con fondos, la franja pasa a cuatro datos. Se cambia
            // desde el ⋯ de la tarjeta, y cambiarlo no aprueba el movimiento.
            if fondos.hayFondos {
                datos.insert(.init(rotulo: L.t("Fondo", "Fund"),
                                   valor: fondos.fondo(m.fondo)?.nombre ?? L.t("General", "General")), at: 1)
            }
            return datos
        }()
        let detalle: String? = {
            guard let m else { return a.detalleLista.isEmpty ? nil : a.detalleLista }
            let partes = [Catalogos.etiquetaDeCategoria(m.categoria), m.registradoPor].filter { !$0.isEmpty }
            return partes.isEmpty ? nil : partes.joined(separator: " · ")
        }()
        return TarjetaLista(
            cabecera: m.map { fecha($0.fecha, anio: true) } ?? a.tipo.etiqueta,
            capsulas: [CapsulaTarjeta(texto: capsula(a), color: colorCapsula)],
            icono: iconoAsunto(a, m, lado: 44),
            titulo: nombre(a, m),
            detalle: detalle,
            cifra: m.map { Money.firmado($0.monto, ingreso: $0.esIngreso) },
            colorCifra: m.map { Money.color(ingreso: $0.esIngreso) } ?? .primary,
            franja: franja,
            tono: a.archivado ? .gris : .aviso
        ) {
            Button { vm.seleccionId = a.id; abierto = a } label: {
                Label(L.t("Ver el asunto", "View item"), systemImage: "doc.text.magnifyingglass")
            }
            ForEach(accionesDe(a)) { ac in
                Button { activar(ac, a) } label: { Label(ac.label, systemImage: simboloAccion(ac.kind)) }
                    .disabled(apagada(ac, a))
            }
        }
    }

    /// **"Restaurar" reactiva a una persona del padrón**, y eso es de
    /// Secretaría: el asunto del aportante archivado que sigue aportando se
    /// queda en la bandeja del tesorero para que se entere, pero sin el
    /// botón. El resto de acciones son de Tesorería y no cambian.
    private func accionesDe(_ a: Revision) -> [AccionRevision] {
        Permisos.vigentes(sesion).administraPadron
            ? a.acciones
            : a.acciones.filter { $0.kind != .restaurar }
    }

    /// **C12: en un mes cerrado, apagado lo que el servidor no dejaría pasar.**
    /// Sí se puede adjuntar el comprobante y ligar el ingreso a su aportante.
    private func apagada(_ ac: AccionRevision, _ a: Revision) -> Bool {
        guard let d = movimientos[a.id]?.fecha ?? a.editFecha, candado.bloqueado(d) else { return false }
        return [.aprobar, .devolver, .cambiarFondo].contains(ac.kind) || (ac.kind == .editar && a.tipo != .sinVincular)
    }

    // MARK: - Lista iPad

    private var listaColumna: some View {
        ScrollView {
            // Las filas son tarjetas separadas, como en las otras diez listas
            // desde el 11-sep: pegadas y blancas sobre un suelo blanco, la
            // columna se leía como una hoja en blanco con rayas.
            LazyVStack(spacing: Esp.hueco) {
                ForEach(vm.visibles) { filaCompacta($0) }
                HStack {
                    // Sin los archivados, que van contados al lado: decía «14
                    // por revisar» bajo un título de «13 asuntos por revisar».
                    Text(L.t("\(vm.porRevisarCount) por revisar", "\(vm.porRevisarCount) to review"))
                    Spacer()
                    Text(L.t("\(vm.archivadosCount) archivados", "\(vm.archivadosCount) archived"))
                }
                .font(.caption2).foregroundStyle(.tertiary).padding(Esp.tarjeta)
            }
        }
        .background(Paleta.sueloColumna)
        // El desvanecido de borde: la fila deja de aparecer y desaparecer de
        // golpe al cruzar por detrás de la barra.
        .scrollEdgeEffectStyle(.soft, for: .all)
        .colchonInferior()
        .overlay { bandejaVacia }
    }

    private func filaCompacta(_ a: Revision) -> some View {
        let esSel = a.id == vm.seleccionId
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                vm.seleccionId = a.id
                abierto = a
            } label: {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(a.concepto)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Spacer(minLength: 8)
                        if let imp = a.editImporte {
                            // `editImporte` viene ya sin símbolo
                            // (`CalculadoraRevisiones` se lo quita), así que
                            // aquí se vuelve a poner: el de la iglesia, no "$".
                            Text((a.esGasto ? "−" : "+") + Money.moneda.simbolo + imp)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(a.esGasto ? Paleta.negativo : Paleta.brand)
                                .monospacedDigit()
                                .layoutPriority(1)
                        }
                    }
                    Text(a.detalleLista)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    // **El color lo dice el tipo, no la pantalla.** Estuvo en
                    // cian informativo con el argumento de que lo que reclama
                    // algo ya lo dicen los badges naranjas de al lado — pero en
                    // esta fila no hay más badges: este es el único, y el mismo
                    // asunto salía azul aquí y naranja al abrirlo. `RevisionTipo`
                    // ya trae su color (naranja lo que espera algo de ti, gris
                    // lo archivado), así que lo usan la lista y el detalle.
                    Pill(texto: a.tipo.etiquetaCorta, color: a.tipo.color)
                }
                .padding(.horizontal, Esp.chip).padding(.top, 14).padding(.bottom, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            // **Cápsulas del sistema, no dibujadas a mano.** Eran botones
            // `.plain` con la cápsula puesta a pulso: relleno `Paleta.brand`
            // con texto blanco la principal —los ~2.4:1 en oscuro que ya se
            // quitaron del resto de la app— y un filete de 1.5 pt la otra. Un
            // borde dibujado y un relleno plano no refractan nada: dentro del
            // cristal se leen como pegatinas de otra app.
            //
            // La receta de los botones de la app: `.glass` con el verde de
            // marca para la principal —y el
            // peso de la tipografía, no el relleno, es lo que dice que lo es— y
            // `.glass` destintado a `.secondary` para la otra.
            HStack(spacing: 10) {
                ForEach(accionesDe(a).prefix(2)) { ac in
                    Button { activar(ac, a) } label: {
                        Text(ac.label)
                            .font(.caption.weight(ac.prominente ? .semibold : .regular))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glass)
                    .tint(ac.prominente ? Paleta.brand : Color.secondary)
                }
            }
            .padding(.horizontal, Esp.chip).padding(.bottom, 14)
        }
        .background(esSel ? Paleta.brandFill : Paleta.superficieFila,
                    in: RoundedRectangle(cornerRadius: Esp.radioFila, style: .continuous))
        .overlay(alignment: .leading) {
            if esSel { Rectangle().fill(Paleta.brand).frame(width: 3) }
        }
        .clipShape(RoundedRectangle(cornerRadius: Esp.radioFila, style: .continuous))
        .padding(.horizontal, Esp.hueco)
    }

    // MARK: - Detalle

    private func detalle(_ a: Revision) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // Un solo chip, y con la categoría concreta del pendiente
                // ("Espera visto bueno", "Duplicado probable"), que es la que
                // era el título hasta ahora. Naranja y en formato normal, como
                // los chips de las listas: el rojo queda para lo que resta
                // dinero o borra.
                Pill(texto: a.tipo.etiqueta, color: a.tipo.color)

                Text(a.concepto).font(.title.weight(.bold))
                Text(a.descripcion).font(.subheadline).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if let d = movimientos[a.id]?.fecha, candado.bloqueado(d) { FranjaMesCerrado(periodo: CandadoDeMeses.periodo(d)) }
                acciones(a)

                tarjetaCampos(a.seccionTitulo, a.campos)
                if let sec = a.seccionSecundaria {
                    tarjetaCampos(sec, a.camposSecundarios)
                }
                if let nota = a.notaPie {
                    Text(nota).font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(Esp.panel)
        }
        .colchonInferior()
        .background(Color(.systemGroupedBackground))
    }

    private func acciones(_ a: Revision) -> some View {
        HStack(spacing: 10) {
            ForEach(accionesDe(a)) { ac in
                Group {
                if ac.navegacion {
                    // Solo lleva a otro lado: chevron y tint neutro. El verde
                    // queda para lo que resuelve el pendiente.
                    Button { activar(ac, a) } label: {
                        HStack(spacing: 4) {
                            Text(ac.label)
                            Image(systemName: "chevron.right").font(.caption2)
                        }
                    }
                    .buttonStyle(.glass)
                    .tint(Color.secondary)
                } else if ac.prominente {
                    // `.glass` con el verde de marca, no relleno: el texto
                    // blanco sobre `Paleta.brand` da ~2.4:1 en oscuro, que es
                    // por lo que se quitó del resto de la app. Sigue siendo la
                    // acción principal por el peso de la tipografía.
                    Button { activar(ac, a) } label: { Text(ac.label).fontWeight(.semibold) }
                        .buttonStyle(.glass).tint(Paleta.brand)
                } else {
                    Button { activar(ac, a) } label: { Text(ac.label) }
                        .buttonStyle(.glass)
                        .tint(Color.secondary)
                }
                }
                .disabled(apagada(ac, a))
            }
            Spacer()
        }
    }

    private func activar(_ ac: AccionRevision, _ a: Revision) {
        switch ac.kind {
        case .editar: editando = a
        case .irAlCorte: irAlCorte(a)
        case .adjuntar:
            if SoloLectura.activo { SoloLectura.avisar(); return }
            adjuntando = a
        case .aprobar, .devolver, .restaurar, .usarDiaAbierto:
            Task { await vm.resolver(a, kind: ac.kind); await subir() }
        case .descartar:
            if SoloLectura.activo { SoloLectura.avisar(); return }
            descartando = a
        case .verCierre: cierreAbierto = a
        case .traspaso:
            if SoloLectura.activo { SoloLectura.avisar(); return }
            traspaso = PedidoTraspaso(a: a.fondoId, monto: a.faltante)
        case .cambiarFondo:
            if SoloLectura.activo { SoloLectura.avisar(); return }
            guard let id = a.movimientoId else { return }
            Task { cambiandoFondo = try? await repositorioMovimientos().porId(id) }
        case .enterado:
            if SoloLectura.activo { SoloLectura.avisar(); return }
            Task { await vm.resolver(a, kind: .enterado); await subir() }
        case .verPresupuesto:
            // En el iPad, a la sección (la barra lateral la marca); en el
            // teléfono, el detalle de la categoría dentro de Por revisar.
            if sizeClass == .compact {
                let p = PresupuestoViewModel.compartido
                filaPresupuesto = p.resumen(.anio).filas.first { $0.tipo == .gasto && $0.categoria == a.presupuestoCategoria }
            } else {
                nav?.seccion = "presupuesto"
            }
        }
    }

    /// **Lo decidido sube en el momento**, como en el Mac. Sin esto el visto
    /// bueno se quedaba en este aparato hasta que la app volviera del fondo,
    /// y en un iPad que se queda abierto en la mesa eso son horas en que el web
    /// y los demás siguen viendo el asunto sin resolver.
    private func subir() async {
        await MotorSincronizacion.compartido.sincronizar()
    }

    /// Sube el archivo al almacén y deja la ruta en el movimiento. Si la
    /// subida falla se dice y no se escribe nada: un movimiento que dice tener
    /// comprobante y apunta a un archivo que no existe es peor que el aviso.
    private func adjuntar(_ url: URL, _ a: Revision) async {
        do {
            let ruta = try await almacenComprobantes().subir(url)
            await vm.adjuntar(a, ruta: ruta)
            await subir()
        } catch {
            vm.avisar(L.t("No se pudo subir el comprobante: \(error.localizedDescription)",
                          "Couldn't upload the receipt: \(error.localizedDescription)"))
        }
    }

    /// **Lleva al corte concreto**, no a la lista. El id del asunto es
    /// "co-<id del corte>-firma": de ahí sale a cuál abrir. **Con el id
    /// entero**: se partía por guiones y se quedaba con el primer trozo, que
    /// con los ids de verdad (UUID, cuatro guiones) no es ningún corte. El
    /// mismo fallo que ya se arregló en `RevisarCalculado.idDelRegistro`.
    private func irAlCorte(_ a: Revision) {
        guard let id = RevisarCalculado.idDelRegistro(a.id, prefijo: "co") else { return }
        nav?.corteDestacado = id
        nav?.seccion = "depositos"
        nav?.pestana = .tesoreria
    }

    private func tarjetaCampos(_ titulo: String, _ campos: [CampoRevision]) -> some View {
        Tarjeta {
            VStack(alignment: .leading, spacing: 0) {
                TituloSeccion(texto: titulo).padding(.bottom, 8)
                ForEach(Array(campos.enumerated()), id: \.element.id) { i, c in
                    filaCampo(c)
                    if i < campos.count - 1 { Divider() }
                }
            }
        }
    }

    private func filaCampo(_ c: CampoRevision) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(c.label).font(.subheadline).foregroundStyle(.secondary)
            Spacer()
            Text(c.valor).font(.subheadline.weight(c.resalte == .ninguno ? .regular : .semibold))
                .foregroundStyle(colorResalte(c.resalte)).monospacedDigit()
                .multilineTextAlignment(.trailing)
        }
        .padding(.vertical, 10)
    }

    private func colorResalte(_ r: ResalteCampo) -> Color {
        switch r {
        case .ninguno: return .primary
        case .verde: return Paleta.brand
        case .rojo: return Paleta.negativo
        }
    }

    // MARK: - Estado vacío

    private var vacio: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(L.t("Elige un asunto", "Pick an item")).font(.title2.weight(.bold))
                    Text(L.t("Toca un asunto de la lista para ver aquí su explicación y resolverlo o devolverlo.",
                             "Tap an item in the list to see its explanation here and resolve or return it."))
                        .font(.subheadline).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    tarjetaConteo(L.t("Asuntos", "Items"), vm.totalCount, Paleta.brand, .primary)
                    tarjetaConteo(L.t("Esperan visto bueno", "Awaiting approval"), vm.esperanVistoBueno, Paleta.aviso, Paleta.aviso)
                    tarjetaConteo(L.t("Piden un arreglo", "Need a fix"), vm.pidenArreglo, Paleta.brand, .primary)
                    tarjetaConteo(L.t("Solo enterarse", "Just be aware"), vm.soloEnterarse, .secondary, .secondary)
                }
                Text(L.t("Un movimiento puede salir dos veces: son dos cosas distintas que revisar.",
                         "One entry can show up twice: they're two different things to review."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding(Esp.panel)
        }
        .background(Color(.systemGroupedBackground))
    }

    private func tarjetaConteo(_ label: String, _ n: Int, _ acento: Color, _ colorNum: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            Text("\(n)").font(.system(size: 28, weight: .bold, design: .rounded))
                .foregroundStyle(colorNum).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Esp.tarjeta)
        .background(Color(.secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(alignment: .top) { RoundedRectangle(cornerRadius: 2).fill(acento).frame(height: 3).padding(.horizontal, Esp.chip) }
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(.separator.opacity(0.6), lineWidth: 0.5))
    }
}

// MARK: - iPad ancho · handoff 7 (4m)

/// Una comprobación de «Antes de aprobar»: hecha, falta algo, o espera.
private struct Comprobacion: Identifiable {
    enum Estado { case bien, falta, espera }
    let id: String
    let estado: Estado
    let titulo: String
    let detalle: String
    var accion: AccionRevision? = nil
}

extension RevisarView {

    /// Lo del cierre primero (C17), que es como se pintan.
    private var visiblesAncha: [Revision] {
        let l = vm.visibles.filter { $0.archivado == verArchivados }
        let c = l.filter(\.tipo.esDelCierre).sorted { ($0.cierrePeriodo ?? "") > ($1.cierrePeriodo ?? "") }
        return soloCierre && !verArchivados && !c.isEmpty ? c : c + l.filter { !$0.tipo.esDelCierre }
    }

    var listaAncha: some View {
        ScrollView {
            LazyVStack(spacing: Esp.hueco) {
                let delCierre = Dictionary(grouping: visiblesAncha.filter(\.tipo.esDelCierre)) { $0.cierrePeriodo ?? "" }
                ForEach(delCierre.keys.sorted(by: >), id: \.self) { p in
                    TarjetaAvisosCierre(periodo: p, asuntos: delCierre[p] ?? [], elegido: vm.seleccionId) { a in
                        vm.seleccionId = a.id; abierto = a
                    }
                    .padding(.bottom, 6)
                }
                ForEach(visiblesAncha.filter { !$0.tipo.esDelCierre }) { filaAncha($0) }
            }
            .padding(.horizontal, Esp.hueco)
            .padding(.vertical, 8)
        }
        .background(Paleta.sueloColumna)
        .safeAreaBar(edge: .top, spacing: 0) {
            VStack(spacing: 0) {
                segmentoBandeja
                // Solo cuando el cierre espera algo: con todo al día, una
                // cápsula «Todos» sola no elige nada.
                let n = vm.todos.filter(\.tipo.esDelCierre).count
                if n > 0 && !verArchivados {
                    FilaCapsulasFiltro(opciones: [(id: false, etiqueta: L.t("Todos", "All"), n: vm.porRevisarCount),
                                                  (id: true, etiqueta: L.t("Cierre de mes", "Month-end close"), n: n)],
                                       elegida: $soloCierre)
                }
            }
        }
        .onChange(of: soloCierre) { _, _ in
            if !visiblesAncha.contains(where: { $0.id == vm.seleccionId }) { vm.seleccionId = visiblesAncha.first?.id }
        }
        // Aprobar el último pendiente dejaba elegido al siguiente de la lista
        // entera, que era un archivado: la lista decía «Nada pendiente» y la
        // ficha enseñaba a un miembro dado de baja.
        .onChange(of: vm.todos) { _, _ in corregirSeleccion() }
        .onChange(of: vm.seleccionId) { _, _ in corregirSeleccion() }
        .onAppear { corregirSeleccion() }
        .scrollEdgeEffectStyle(.soft, for: .all)
        .colchonInferior()
        .overlay {
            if !vm.todos.isEmpty && visiblesAncha.isEmpty && vm.visibles.count > 0 {
                ContentUnavailableView(
                    verArchivados ? L.t("Nada archivado", "Nothing archived") : L.t("Nada pendiente", "Nothing pending"),
                    systemImage: verArchivados ? "archivebox" : "checkmark.circle",
                    description: Text(verArchivados
                        ? L.t("Aquí sale lo que ya no pide nada, como un miembro dado de baja que sigue aportando.",
                              "What no longer needs anything shows here, like a removed member who still gives.")
                        : L.t("No hay nada esperando tu visto bueno ni un arreglo.",
                              "Nothing is waiting for your approval or a fix.")))
            } else {
                bandejaVacia
            }
        }
    }

    private func corregirSeleccion() {
        if let sel = vm.seleccion, sel.archivado == verArchivados { return }
        let primero = visiblesAncha.first?.id
        if vm.seleccionId != primero { vm.seleccionId = primero }
    }

    /// Pendientes | Archivados, en una cápsula como la del handoff.
    private var segmentoBandeja: some View {
        HStack(spacing: 0) {
            ForEach([false, true], id: \.self) { archivados in
                let activa = verArchivados == archivados
                let n = archivados ? vm.archivadosCount : vm.porRevisarCount
                Button {
                    verArchivados = archivados
                    if !(vm.seleccion.map { $0.archivado == archivados } ?? false) {
                        vm.seleccionId = visiblesAncha.first?.id
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(archivados ? L.t("Archivados", "Archived") : L.t("Pendientes", "Pending"))
                            .fontWeight(activa ? .semibold : .regular)
                        Text("\(n)").foregroundStyle(.secondary).monospacedDigit()
                    }
                    .font(.subheadline).lineLimit(1)
                    .padding(.vertical, 7)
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
        .padding(.horizontal, Esp.hueco)
        .padding(.vertical, 6)
    }

    // MARK: Piezas comunes

    /// «Por aprobar» en el iPad ancho, como en el handoff; los demás tipos con
    /// su etiqueta corta de siempre.
    private func capsula(_ a: Revision) -> String {
        a.tipo == .vistoBueno ? L.t("Por aprobar", "To approve") : a.tipo.etiquetaCorta
    }

    private func icono(_ a: Revision, _ m: Movimiento?) -> String {
        if let m { return Paleta.iconoCategoria(m.claveCategoria, nombre: m.categoria) }
        switch a.tipo {
        case .faltaFirma: return "signature"
        case .archivado:  return "person.crop.circle.badge.xmark"
        case .firmaCierre, .noEntro, .bancoCambio: return a.tipo.simboloDelCierre
        default:          return "exclamationmark.circle"
        }
    }

    /// Con el logo de Plaid si el banco ya emparejó el movimiento.
    @ViewBuilder
    private func iconoAsunto(_ a: Revision, _ m: Movimiento?, lado: CGFloat) -> some View {
        if let m {
            IconoMovimiento(linea: lineas[a.id], simbolo: icono(a, m), color: tono(m), lado: lado)
        } else {
            Image(systemName: icono(a, m)).font(.system(size: lado * 0.4, weight: .semibold))
                .foregroundStyle(tono(m))
                .frame(width: lado, height: lado).background(tono(m).opacity(0.14), in: Circle())
        }
    }

    private func tono(_ m: Movimiento?) -> Color {
        guard let m else { return Paleta.aviso }
        return m.esIngreso ? Paleta.brand : Paleta.negativo
    }

    private func nombre(_ a: Revision, _ m: Movimiento?) -> String {
        guard let m else { return a.concepto }
        let persona = m.esIngreso ? (m.miembro ?? m.persona) : (m.pagadoA ?? m.persona)
        if let persona, !persona.trimmingCharacters(in: .whitespaces).isEmpty { return persona }
        return Catalogos.etiquetaDeCategoria(m.categoria)
    }

    /// «Insumos · Gasto».
    private func subtitulo(_ a: Revision, _ m: Movimiento?) -> String {
        guard let m else { return a.detalleLista }
        let cat = Catalogos.etiquetaDeCategoria(m.categoria)
        let tipo = m.esIngreso ? L.t("Ingreso", "Income") : L.t("Gasto", "Expense")
        return cat.isEmpty ? tipo : "\(cat) · \(tipo)"
    }

    private func fecha(_ d: Date, anio: Bool) -> String {
        let f = L.formateador(anio ? L.t("EEE d MMM yyyy", "EEE, MMM d, yyyy") : L.t("EEE d MMM", "EEE, MMM d"))
            .string(from: d).replacingOccurrences(of: ".", with: "")
        return f.prefix(1).uppercased() + f.dropFirst()
    }

    /// Folio / Registró / Recibo de un movimiento; de lo demás, sus tres
    /// primeros campos.
    private func franja(_ a: Revision, _ m: Movimiento?) -> [(String, String, Bool)] {
        guard let m else { return a.campos.prefix(3).map { ($0.label, $0.valor, $0.resalte == .rojo) } }
        var d: [(String, String, Bool)] = [
            (L.t("Método", "Method"), Catalogos.etiquetaDeMetodo(m.metodo), false),
            (L.t("Registró", "Recorded by"), m.registradoPor.isEmpty ? "—" : m.registradoPor, false),
        ]
        if !m.esIngreso {
            d.append((L.t("Recibo", "Receipt"), m.comprobante == nil ? L.t("Falta", "Missing") : L.t("Adjunto", "Attached"),
                      m.comprobante == nil))
        } else {
            d.append(("Folio", m.folio, false))
        }
        return d
    }

    // MARK: Fila

    private func filaAncha(_ a: Revision) -> some View {
        let m = movimientos[a.id]
        let sel = a.id == vm.seleccionId
        let t = tono(m)
        return Button {
            vm.seleccionId = a.id
            abierto = a
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Text(m.map { fecha($0.fecha, anio: true) } ?? a.tipo.etiqueta)
                            .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                        Spacer(minLength: 6)
                        Pill(texto: capsula(a), color: a.tipo.color)
                    }
                    HStack(alignment: .center, spacing: 12) {
                        iconoAsunto(a, m, lado: 38)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(nombre(a, m)).font(.title3.weight(.bold)).lineLimit(2)
                            Text(subtitulo(a, m)).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 6)
                        if let m {
                            Text(Money.firmado(m.monto, ingreso: m.esIngreso))
                                .font(.title3.weight(.bold)).monospacedDigit()
                                .foregroundStyle(Money.color(ingreso: m.esIngreso))
                                .lineLimit(1).fixedSize()
                        }
                    }
                }
                .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 10)
                HStack(alignment: .top, spacing: 12) {
                    let datos = m.map { m in [("Folio", m.folio, false),
                                              (L.t("Registró", "Recorded by"), m.registradoPor.isEmpty ? "—" : m.registradoPor, false)]
                                             + (m.esIngreso ? [] : [(L.t("Recibo", "Receipt"),
                                                                     m.comprobante == nil ? L.t("Falta", "Missing") : L.t("Sí", "Yes"),
                                                                     m.comprobante == nil)]) }
                        ?? Array(a.campos.prefix(3).map { ($0.label, $0.valor, false) })
                    ForEach(Array(datos.enumerated()), id: \.offset) { i, d in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(d.0).font(.caption.weight(.semibold)).foregroundStyle(t)
                            Text(d.1).font(.subheadline.weight(.semibold))
                                .foregroundStyle(d.2 ? Paleta.negativo : .primary).lineLimit(1)
                        }
                        .frame(maxWidth: i == 1 ? .infinity : nil, alignment: .leading)
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 8)
                .background(t.opacity(0.08))
            }
            .background(Paleta.superficieFila)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay {
                if sel { RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Paleta.brand, lineWidth: 2) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(sel ? .isSelected : [])
    }

    // MARK: Ficha

    func fichaAncha(_ a: Revision) -> some View {
        let m = movimientos[a.id]
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // Cabecera con franja.
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 8) {
                            Text(m.map { fecha($0.fecha, anio: true) } ?? a.tipo.etiqueta)
                                .font(.body).foregroundStyle(.secondary).lineLimit(1)
                            Spacer(minLength: 8)
                            if let m { Pill(texto: "Folio \(m.folio)", color: .secondary) }
                            Pill(texto: capsula(a), color: a.tipo.color)
                        }
                        RenglonCabecera {
                            HStack(alignment: .center, spacing: 14) {
                                iconoAsunto(a, m, lado: 56)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(nombre(a, m)).font(.title.weight(.heavy)).lineLimit(2).minimumScaleFactor(0.8)
                                    Text(subtitulo(a, m)).font(.body).foregroundStyle(.secondary).lineLimit(1)
                                }
                            }
                            // Un asunto sin movimiento (una baja) no tiene cifra.
                            if let m {
                                AmountText(cents: m.monto, size: 36, ingreso: m.esIngreso)
                            } else {
                                Color.clear.frame(width: 0, height: 0)
                            }
                        }
                    }
                    .padding(.horizontal, 22).padding(.top, 20).padding(.bottom, 18)
                    HStack(alignment: .top, spacing: 16) {
                        ForEach(Array(franja(a, m).enumerated()), id: \.offset) { _, d in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(d.0).font(.footnote.weight(.semibold)).foregroundStyle(Paleta.aviso).lineLimit(1)
                                Text(d.1).font(.body.weight(.semibold))
                                    .foregroundStyle(d.2 ? Paleta.negativo : .primary)
                                    .lineLimit(1).minimumScaleFactor(0.8)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(.horizontal, 22).padding(.vertical, 12)
                    .background(Paleta.aviso.opacity(0.10))
                }
                .background(Color(.secondarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))

                tarjetaQueFalta(a)

                if let m {
                    tarjetaComprobaciones(a, m)
                } else {
                    tarjetaCampos(a.seccionTitulo, a.campos)
                }
                if let sec = a.seccionSecundaria {
                    tarjetaCampos(sec, a.camposSecundarios)
                }
                if let nota = a.notaPie {
                    Text(nota).font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let m { tarjetaHistorialRevision(m) }
            }
            .padding(Esp.panel)
        }
        .colchonInferior()
        .background(Color(.systemGroupedBackground))
    }

    /// «Aún no cuenta» y los botones: qué pide este asunto y cómo se resuelve.
    private func tarjetaQueFalta(_ a: Revision) -> some View {
        let titulo: String
        let texto: String
        let simbolo: String
        switch a.tipo {
        case .vistoBueno:
            titulo = L.t("Aún no cuenta", "Doesn't count yet")
            texto = L.t("Hasta que lo apruebes no entra en los totales del mes ni en el estado financiero.",
                        "Until you approve it, it isn't in the monthly totals or the financial statement.")
            simbolo = "clock"
        case .archivado:
            titulo = a.tipo.etiqueta; texto = a.descripcion; simbolo = "archivebox"
        default:
            titulo = a.tipo.etiqueta; texto = a.descripcion; simbolo = "exclamationmark"
        }
        let acciones = accionesDe(a)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: simbolo).font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(a.tipo.color)
                    .frame(width: 30, height: 30).background(a.tipo.color.opacity(0.14), in: Circle())
                VStack(alignment: .leading, spacing: 3) {
                    Text(titulo).font(.title3.weight(.semibold))
                    Text(texto).font(.body).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if !acciones.isEmpty {
                // Con letra de accesibilidad no caben tres en fila: se apilan.
                // Y sin ella, en una ficha estrecha (el iPad en vertical con
                // la sidebar, una ventana a la mitad), tampoco: `FilaOColumna`
                // mide los botones enteros. No con `ViewThatFits`, que daba por
                // bueno el renglón cortando «Devolver al…».
                Group {
                    if tamanoLetra.isAccessibilitySize {
                        VStack(spacing: 8) { botonesQueFalta(a, acciones) }
                    } else {
                        FilaOColumna(espacio: 10) { botonesQueFalta(a, acciones) }
                    }
                }
                .controlSize(.large)
            }
        }
        .padding(.horizontal, 22).padding(.vertical, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    @ViewBuilder
    private func botonesQueFalta(_ a: Revision, _ acciones: [AccionRevision]) -> some View {
        ForEach(acciones) { ac in
            Group {
            if ac.prominente || ac.kind == .aprobar {
                Button { activar(ac, a) } label: {
                    Label(ac.label, systemImage: simboloAccion(ac.kind))
                        .fontWeight(.semibold).frame(maxWidth: .infinity)
                }
                // `.glass` con el verde y no relleno: el blanco
                // sobre el verde da ~2.4:1 en oscuro, que es por
                // lo que se quitó del resto de la app. La acción
                // principal la marca el peso de la letra.
                .buttonStyle(.glass).tint(Paleta.brand)
            } else {
                Button { activar(ac, a) } label: {
                    HStack(spacing: 4) {
                        Text(ac.label).lineLimit(1)
                        if ac.navegacion { Image(systemName: "chevron.right").font(.caption2) }
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass).tint(Color.primary)
            }
            }
            .disabled(apagada(ac, a))
        }
    }

    private func simboloAccion(_ k: AccionKind) -> String {
        switch k {
        case .aprobar:   return "checkmark"
        case .adjuntar:  return "paperclip"
        case .editar:    return "pencil"
        case .devolver:  return "arrow.uturn.left"
        case .restaurar: return "arrow.uturn.backward"
        case .irAlCorte: return "chevron.right"
        case .traspaso:  return "arrow.left.arrow.right"
        case .cambiarFondo: return "chart.pie"
        case .verPresupuesto: return "chevron.right"
        case .enterado: return "checkmark"
        case .verCierre: return "lock"
        case .usarDiaAbierto: return "calendar"
        case .descartar: return "trash"
        }
    }

    /// **Antes de aprobar: lo que se puede comprobar con lo que hay.** El
    /// monto con su fecha y categoría, el recibo y si el banco ya lo vio.
    private func comprobaciones(_ a: Revision, _ m: Movimiento) -> [Comprobacion] {
        let dia = L.formateador(L.t("d MMM", "MMM d")).string(from: m.fecha).replacingOccurrences(of: ".", with: "")
        let cat = Catalogos.etiquetaDeCategoria(m.categoria)
        var c: [Comprobacion] = []
        if cat.trimmingCharacters(in: .whitespaces).isEmpty {
            c.append(Comprobacion(id: "cat", estado: .falta, titulo: L.t("Falta la categoría", "Category missing"),
                                  detalle: L.t("Sin ella no suma en ningún renglón del reporte.", "Without it, it doesn't add to any report line."),
                                  accion: AccionRevision(label: L.t("Asignar categoría", "Assign category"), kind: .editar)))
        } else {
            c.append(Comprobacion(id: "monto", estado: .bien, titulo: L.t("Monto, fecha y categoría", "Amount, date and category"),
                                  detalle: "\(Money.firmado(m.monto, ingreso: m.esIngreso)) · \(dia) · \(cat)"))
        }
        if m.esIngreso {
            if (m.memberUid ?? "").isEmpty {
                c.append(Comprobacion(id: "aportante", estado: .falta, titulo: L.t("Sin aportante del padrón", "No giver from the directory"),
                                      detalle: L.t("No saldrá en ninguna constancia anual.", "It won't appear on any annual statement."),
                                      accion: AccionRevision(label: L.t("Vincular aportante", "Link giver"), kind: .editar)))
            }
        } else if m.comprobante == nil {
            // El diseño decía «quedará marcado en el reporte», y el reporte no
            // marca nada: se dice la regla que sí existe, la del umbral.
            let necesita = m.monto >= CalculadoraRevisiones.umbralComprobante
            // Bajo el umbral no pide nada: va como espera, no como aviso.
            c.append(Comprobacion(id: "recibo", estado: necesita ? .falta : .espera, titulo: L.t("Falta el recibo", "Receipt missing"),
                                  detalle: necesita
                                    ? L.t("Los gastos de \(Money.fmt(CalculadoraRevisiones.umbralComprobante)) o más lo necesitan para justificarse.",
                                          "Expenses of \(Money.fmt(CalculadoraRevisiones.umbralComprobante)) or more need one to be backed up.")
                                    : L.t("Puedes aprobar sin él.", "You can approve without it."),
                                  accion: AccionRevision(label: L.t("Adjuntar comprobante", "Attach receipt"), kind: .adjuntar)))
        } else {
            c.append(Comprobacion(id: "recibo", estado: .bien, titulo: L.t("Recibo adjunto", "Receipt attached"),
                                  detalle: (m.comprobante.map { ($0 as NSString).lastPathComponent }) ?? ""))
        }
        if let linea = lineas[a.id] {
            c.append(Comprobacion(id: "banco", estado: .bien,
                                  titulo: L.t("Visto en el banco · \(Fechas.diaLegibleCorto(linea.fecha))",
                                              "Seen at the bank · \(Fechas.diaLegibleCorto(linea.fecha))"),
                                  detalle: L.t("Cuadra con una línea del banco.", "It matches a bank line.")))
        } else if hayBanco {
            let quien = nombre(a, m)
            c.append(Comprobacion(id: "banco", estado: .espera, titulo: L.t("Aún no aparece en el banco", "Not at the bank yet"),
                                  detalle: m.esIngreso
                                    ? L.t("Se concilia cuando llegue el depósito.", "It reconciles when the deposit arrives.")
                                    : L.t("Se concilia solo cuando llegue el cargo de \(quien).",
                                          "It reconciles only when the \(quien) charge arrives.")))
        }
        return c
    }

    private func tarjetaComprobaciones(_ a: Revision, _ m: Movimiento) -> some View {
        let lista = comprobaciones(a, m)
        return VStack(alignment: .leading, spacing: 0) {
            Text(a.tipo == .vistoBueno ? L.t("ANTES DE APROBAR", "BEFORE APPROVING") : L.t("LO QUE SE COMPROBÓ", "WHAT WAS CHECKED"))
                .font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                .padding(.bottom, 6)
            ForEach(Array(lista.enumerated()), id: \.element.id) { i, c in
                HStack(alignment: .center, spacing: 12) {
                    Group {
                        switch c.estado {
                        case .bien:   Image(systemName: "checkmark.circle.fill").foregroundStyle(Paleta.brand)
                        case .falta:  Image(systemName: "exclamationmark.circle.fill").foregroundStyle(Paleta.aviso)
                        case .espera: Image(systemName: "clock").foregroundStyle(.secondary)
                        }
                    }
                    .font(.title3)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(c.titulo).font(.body)
                        Text(c.detalle).font(.footnote).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    // Si la acción ya está en los botones de arriba, aquí no
                    // se repite.
                    if let ac = c.accion, !accionesDe(a).contains(where: { $0.kind == ac.kind && $0.label == ac.label }) {
                        Button(ac.label) { activar(ac, a) }
                            .fontWeight(.semibold)
                            .buttonStyle(.glass).tint(Paleta.aviso)
                    }
                }
                .padding(.vertical, 10)
                .overlay(alignment: .top) { if i > 0 { Divider() } }
            }
        }
        .padding(.horizontal, 22).padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private func tarjetaHistorialRevision(_ m: Movimiento) -> some View {
        let dia = L.formateador(L.t("d MMM", "MMM d")).string(from: m.fecha).replacingOccurrences(of: ".", with: "")
        return VStack(alignment: .leading, spacing: 6) {
            Text(L.t("HISTORIAL", "HISTORY")).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline) {
                Text(m.registradoPor.isEmpty ? L.t("Registrado", "Recorded")
                                             : L.t("Registrado por \(m.registradoPor)", "Recorded by \(m.registradoPor)"))
                    .font(.body).lineLimit(2)
                Spacer(minLength: 8)
                Text(dia).font(.subheadline).foregroundStyle(.secondary)
            }
            .padding(.vertical, 6)
        }
        .padding(.horizontal, 22).padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}
