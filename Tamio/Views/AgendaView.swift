import SwiftUI

struct AgendaView: View {
    @State private var vm = AgendaViewModel()
    @State private var mostrarNuevo = false
    /// La actividad que se abrió tocando su tarjeta.
    @State private var editando: EventoAgenda?
    /// La fecha de una serie que se acaba de tocar, mientras se pregunta si
    /// se edita esa fecha sola o la serie entera.
    @State private var preguntarSerie: EventoAgenda?
    @State private var diaAbierto = false
    /// Página del carrusel de semanas, contada desde `anclaSemana`.
    @State private var paginaSemana = 0
    /// Domingo de la semana en la que se abrió la pantalla. Es el cero del
    /// carrusel y no se mueve: si el ancla cambiara, las páginas ya visitadas
    /// pasarían a significar otra semana.
    @State private var anclaSemana = AgendaView.domingoDe(Date())
    /// Si se está enseñando el calendario grande del iPad (4t).
    @State private var calendarioGrande = false
    @Environment(\.horizontalSizeClass) private var sizeClass

    /// Mismo criterio que Membresía, Ingresos, Aportantes y Depósitos: en el
    /// teléfono el título va en la barra —si no, queda detrás del cristal— y
    /// en iPad se queda grande.
    private var compacto: Bool { sizeClass == .compact }

    /// `L.diaSemana` existía justo para esto y había quedado sin usar en el
    /// único sitio que la necesitaba: con la app en inglés el calendario ponía
    /// "DOM LUN MAR" debajo de "August 2026" y "Today".
    private let diasSemana = ["DOM", "LUN", "MAR", "MIÉ", "JUE", "VIE", "SÁB"].map(L.diaSemana)

    var body: some View {
        GeometryReader { geo in
            if geo.size.width >= Esp.anchoMaestroDetalle && !compacto {
                // El calendario grande del handoff v2 (4t): ver `panelIPad`.
                HStack(spacing: 0) {
                    columnaIPad
                        .frame(width: Esp.columnaLista(geo.size.width))
                    Divider()
                    panelIPad
                }
            } else if geo.size.width >= Esp.anchoMaestroDetalle {
                HStack(spacing: 0) {
                    // `Esp.columnaMaestra` como las otras doce pantallas de
                    // maestro-detalle. Este ancho se quedó fuera de la
                    // unificación —era el único con un rango en vez de un
                    // valor— y hacía que el detalle diera un salto lateral al
                    // llegar aquí desde cualquier otra sección.
                    calendarioColumna
                        .frame(width: Esp.columnaMaestra)
                    Divider()
                    detalleDiaColumna
                }
            } else {
                calendarioColumna
                    .navigationDestination(isPresented: $diaAbierto) {
                        detalleDiaColumna
                            .navigationBarTitleDisplayMode(.inline)
                    }
            }
        }
        .onGeometryChange(for: Bool.self) { $0.size.width >= Esp.anchoMaestroDetalle } action: {
            calendarioGrande = $0 && !compacto
        }
        .encabezadoNav(
            L.t("Agenda", "Calendar"),
            "\(vm.etiquetaMes) · " + L.plural(vm.pendientesMes,
                                              es: "pendiente", en: "pending", enPlural: "pending")
        )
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
        // En iPad, título grande DENTRO de la barra (`.inlineLarge`): con
        // `.large` y la barra lateral abierta la barra nacía recogida y el
        // título no se veía (12-oct, mismo arreglo que Banco y Depósitos).
        .toolbarTitleDisplayMode(compacto ? .inline : .inlineLarge)
        .toolbar {
            // Con el calendario grande el botón vive en el panel, como
            // «Nueva actividad» del diseño; dos «+» harían lo mismo.
            ToolbarItem(placement: .topBarTrailing) {
                if !calendarioGrande {
                    Button { mostrarNuevo = true } label: {
                        Label(L.t("Nuevo", "New"), systemImage: "plus")
                    }
                    // Sin `.buttonStyle(.glass)`: en una barra la cápsula la pone
                    // el sistema, y forzarla pinta un segundo anillo dentro del
                    // primero. Ver la nota larga en `MovimientosView.botonNuevo`.
                    .tint(Paleta.brand)
                }
            }
        }
        .task { await vm.cargar() }
        .sincronizable { await vm.cargar() }
        .sheet(isPresented: $mostrarNuevo) {
            NuevoEventoSheet(
                mesActual: vm.mesActual,
                diaInicial: vm.diaSeleccionado,
                proximoId: vm.proximoId
            ) { ev in
                Task { await vm.añadir(ev); await subir() }
            }
        }
        .sheet(item: $editando) { ev in
            NuevoEventoSheet(mesActual: vm.mesActual, diaInicial: ev.dia, proximoId: ev.id,
                             existente: ev,
                             onGuardar: { e in Task { await vm.añadir(e); await subir() } },
                             onEliminar: { e, alcance in
                                 Task { await vm.eliminar(e, alcance: alcance); await subir() }
                             })
        }
    }

    /// **Lo apuntado sube en el momento.** Sin esto la actividad se quedaba
    /// en este aparato hasta que la app volviera del fondo: en un iPad que se
    /// queda abierto en la oficina, el pastor no la veía en el suyo en horas.
    /// **El diálogo cuelga de la tarjeta tocada, no de la pantalla.** En el
    /// iPad es un globo y, puesto en la pantalla entera, apuntaba a la barra
    /// lateral; en el teléfono el día abierto es una pantalla empujada, y un
    /// diálogo colgado de la de debajo no llegaba a salir. Solo se enciende el
    /// de la actividad que se tocó.
    private func globoSerie(_ ev: EventoAgenda) -> DialogoSerie {
        DialogoSerie(activo: preguntarSerie?.id == ev.id,
                     pregunta: $preguntarSerie, editando: $editando, vm: vm)
    }

    private func abrir(_ ev: EventoAgenda) {
        if ev.esDeSerie { preguntarSerie = ev } else { editando = ev }
    }

    private func subir() async {
        await MotorSincronizacion.compartido.sincronizar()
    }

    // MARK: - Columna calendario (izquierda)

    /// **Capas, no hermanos** — la misma lección de Actas y Registro, pero
    /// aquí no era el mismo cambio mecánico: lo que se desplaza no es una
    /// lista sino una de tres vistas, y una de ellas es una rejilla.
    ///
    /// El selector, la navegación de mes y el `Divider` iban apilados con el
    /// contenido en un `VStack`, así que el calendario no corría por debajo de
    /// nada y al desplazar chocaba contra el divisor y se cortaba. Ahora esos
    /// controles son la barra y las tres vistas pasan por debajo.
    @ViewBuilder
    private var calendarioColumna: some View {
        contenidoCalendario
            .scrollEdgeEffectStyle(.soft, for: .all)
            .safeAreaBar(edge: .top, spacing: 0) { cabeceraCalendario }
            .colchonInferior()
    }

    @ViewBuilder
    private var contenidoCalendario: some View {
        switch vm.vistaActual {
        case 1:  vistaSemana
        case 2:  vistaLista
        default: vistaMes
        }
    }

    private var cabeceraCalendario: some View {
        VStack(spacing: 0) {
            selectorVista
                .padding(.horizontal, Esp.pantalla).padding(.vertical, 10)

            navMes

            // **Los nombres de las columnas suben con la barra, y solo en
            // Mes.** Son la cabecera de la rejilla, no contenido suyo: si
            // viajan con el scroll, un mes desplazado deja de decir qué
            // columna es cuál. Semana no los necesita —cada celda lleva el
            // suyo, ver `celdaSemana`— y Lista no tiene columnas.
            // Con el tope de la rejilla: si no, «DOMLUNMAR» se pegaban.
            if vm.vistaActual == 0 { filaDiasSemana.dynamicTypeSize(...Self.topeRejilla) }
        }
    }

    /// **El selector de vista, en cristal.** Era un `Picker(.segmented)`, y un
    /// segmentado dibuja su propio fondo opaco de UIKit: dentro de una barra de
    /// cristal se leía como un parche gris pegado encima en vez de como parte
    /// de la barra. Lo señaló Iván rodeándolo en una captura.
    ///
    /// **El `Picker` no se envuelve en `.glassEffect`**: su fondo es opaco y
    /// taparía el cristal, que es la misma razón por la que las bandas de
    /// `.regularMaterial` había que quitarlas y no esconderlas. Van tres
    /// cápsulas en un `GlassEffectContainer`, como los demás controles de
    /// cristal de la app, y se funden entre sí al estar cerca.
    ///
    /// Y NO es el caso de la barra de Ingresos, donde el segmentado se queda
    /// `Picker` a propósito: allí vive en el `toolbar`, y el sistema ya le pone
    /// su cápsula —glass dentro de glass—. Aquí vive en una `safeAreaBar`, que
    /// no pone ninguna.
    private var selectorVista: some View {
        GlassEffectContainer(spacing: Esp.hueco) {
            HStack(spacing: Esp.hueco) {
                ForEach(Self.vistas, id: \.0) { valor, nombre in
                    chipVista(valor, nombre)
                }
            }
        }
    }

    /// Un solo sitio con los tres nombres, como en Membresía: el selector y
    /// cualquier otra cosa que los necesite los leen de aquí.
    private static var vistas: [(Int, String)] {
        [(0, L.t("Mes", "Month")),
         (1, L.t("Semana", "Week")),
         (2, L.t("Lista", "List"))]
    }

    /// La elegida va `.glassProminent` con la marca: en un control de "elige
    /// uno", el relleno es lo único que dice cuál está activa, y sin él tres
    /// cápsulas iguales se leen como tres acciones. `isSelected` lo dice
    /// también para quien no ve el relleno.
    @ViewBuilder
    private func chipVista(_ valor: Int, _ nombre: String) -> some View {
        let activa = vm.vistaActual == valor
        if activa {
            Button { vm.vistaActual = valor } label: {
                etiquetaVista(nombre, activa: true)
            }
            .buttonStyle(.glassProminent)
            .tint(Paleta.brand)
            .accessibilityAddTraits(.isSelected)
        } else {
            Button { vm.vistaActual = valor } label: {
                etiquetaVista(nombre, activa: false)
            }
            // **El tinte a `.primary` en las NO elegidas.** `.glass` hereda el
            // tinte del TabView, así que las tres salían en verde y las tres se
            // leían como activas: la misma lección que ya dejó escrita
            // `filaFiltro` de Informes. Teñida va solo la elegida.
            //
            // Se hace con `.tint` y NO con `.foregroundStyle` en la etiqueta:
            // probado, el estilo de botón pinta por encima y el verde seguía
            // ahí. Es la palanca que ya usa Servicios.
            .buttonStyle(.glass)
            .tint(Color.primary)
        }
    }

    private func etiquetaVista(_ nombre: String, activa: Bool) -> some View {
        Text(nombre)
            .font(.subheadline.weight(activa ? .semibold : .regular))
            // El nombre de una vista no se parte: en AX1, y en la columna de
            // 320 del iPad, "Month" salía "Mont / h" dentro de la cápsula y el
            // control crecía a dos renglones. Es la regla que ya llevan las
            // pastillas de estado de Ingresos y del padrón.
            .lineLimit(1).minimumScaleFactor(0.75)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 5)
    }

    private var filaDiasSemana: some View {
        HStack(spacing: 0) {
            ForEach(diasSemana, id: \.self) { d in
                Text(d)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    // Por lo mismo: siete columnas a partes iguales dan poco
                    // más de 40 pt en la columna del iPad, y en AX1 "MON" y
                    // "WED" salían partidos sobre la rejilla del mes.
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, Esp.hueco).padding(.vertical, 4)
    }

    // MARK: - Barra de navegación de mes

    private var navMes: some View {
        HStack(spacing: 0) {
            Button { Task { await vm.irAlMesAnterior() } } label: {
                Image(systemName: "chevron.left").padding(Esp.hueco)
            }
            .foregroundStyle(.secondary)

            Spacer()

            Text(vm.etiquetaMes)
                .font(.subheadline.weight(.semibold))

            Spacer()

            Button { Task { await vm.irAHoy() } } label: {
                Text(L.t("Hoy", "Today"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Paleta.brand)
            }

            Button { Task { await vm.irAlMesSiguiente() } } label: {
                Image(systemName: "chevron.right").padding(Esp.hueco)
            }
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, Esp.hueco).padding(.bottom, 4)
    }

    // MARK: - Vista Mes

    /// Sin la fila de nombres de día: esa es cabecera de la rejilla y vive en
    /// `cabeceraCalendario`, para que no se vaya al desplazar.
    private var vistaMes: some View {
        ScrollView {
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7),
                spacing: 0
            ) {
                ForEach(vm.celdasDelMes) { celda in
                    if let dia = celda.dia {
                        celdaDia(dia)
                    } else {
                        Color.clear.frame(height: 54)
                    }
                }
            }
            .padding(.horizontal, Esp.hueco)
            .dynamicTypeSize(...Self.topeRejilla)
        }
    }

    /// **La rejilla del mes no pasa del tamaño mayor que no es de accesibilidad**, como el Calendario del
    /// sistema: siete columnas en 400 pt no dan para más. En AX3 el «17» de
    /// hoy se salía de su círculo de 28 pt. Lo de cada día se lee entero al
    /// tocarlo, en la hoja del día, que sí crece.
    private static let topeRejilla = DynamicTypeSize.xxxLarge

    private func celdaDia(_ dia: Int) -> some View {
        let sel = dia == vm.diaSeleccionado
        let hoy = vm.diaHoy == dia
        let evs = vm.eventos(dia: dia)

        return Button { vm.diaSeleccionado = dia; diaAbierto = true } label: {
            VStack(spacing: 3) {
                ZStack {
                    if sel {
                        Circle().fill(Paleta.brand).frame(width: 28, height: 28)
                    } else if hoy {
                        Circle().stroke(Paleta.brand, lineWidth: 1.5).frame(width: 28, height: 28)
                    }
                    Text("\(dia)")
                        .font(.subheadline.weight(sel || hoy ? .semibold : .regular))
                        .foregroundStyle(sel ? .white : (hoy ? Paleta.brand : .primary))
                }
                HStack(spacing: 3) {
                    ForEach(evs.prefix(3)) { ev in
                        Circle().fill(ev.tipo.color).frame(width: 5, height: 5)
                    }
                }
                .frame(height: 8)
            }
            .frame(height: 54).frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Vista Semana

    @ViewBuilder
    private var vistaSemana: some View {
        ScrollView {
            VStack(spacing: 0) {
                carruselSemanas

                Divider()

                let evs = vm.eventosDia
                if evs.isEmpty {
                    ContentUnavailableView(L.t("Sin eventos", "No events"),
                                           systemImage: "calendar.badge.checkmark")
                        .padding(.top, 40)
                } else {
                    VStack(spacing: 6) {
                        ForEach(evs) { ev in tarjetaEventoCompacta(ev) }
                    }
                    .padding(.horizontal, Esp.pantalla).padding(.vertical, Esp.chip)
                }
            }
        }
    }

    // MARK: - Carrusel de semanas

    /// El domingo de la semana de una fecha. Se calcula a mano y no con
    /// `weekOfYear` a propósito: la tira rotula DOM…SÁB en ese orden fijo
    /// —igual que la cuadrícula del mes, que usa `primerDiaOffset`—, y
    /// `Calendar` empezaría la semana en lunes en media Europa, con lo que los
    /// rótulos dejarían de corresponder con los números debajo.
    static func domingoDe(_ fecha: Date) -> Date {
        let cal = Calendar.current
        let dia = cal.startOfDay(for: fecha)
        let offset = cal.component(.weekday, from: dia) - 1   // 0 = domingo
        return cal.date(byAdding: .day, value: -offset, to: dia) ?? dia
    }

    private func inicioDeSemana(pagina: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: pagina * 7, to: anclaSemana) ?? anclaSemana
    }

    /// En qué página del carrusel cae una fecha.
    private func pagina(de fecha: Date) -> Int {
        let cal = Calendar.current
        let dias = cal.dateComponents([.day], from: anclaSemana, to: AgendaView.domingoDe(fecha)).day ?? 0
        // Division entera hacia abajo: hacia atrás, -7/7 tiene que dar -1.
        return Int(floor(Double(dias) / 7.0))
    }

    /// **Un carrusel de verdad: la tira sigue al dedo.** Antes era un `HStack`
    /// clavado a la semana del día elegido, y la semana solo se podía cambiar
    /// tocando un día o saltando de mes entero con las flechas ‹ ›.
    ///
    /// El rango es de dos años a cada lado del día en que se abrió la
    /// pantalla. No es infinito porque no hace falta —una agenda de iglesia no
    /// se planea a diez años— y un rango cerrado deja que `TabView` haga el
    /// paginado sin tener que recolocar el ancla sobre la marcha, que es lo
    /// que hace saltar la animación justo cuando el dedo está encima.
    private var carruselSemanas: some View {
        TabView(selection: $paginaSemana) {
            ForEach(-104...104, id: \.self) { p in
                tiraSemana(inicio: inicioDeSemana(pagina: p))
                    .tag(p)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        // Alto fijo, y no automático: el `TabView` paginado no mide su
        // contenido, y sin esto se come la pantalla entera.
        .frame(height: 78)
        // Deslizar cambia de semana; el día elegido se queda en el MISMO día
        // de la semana. Saltar del martes al domingo con cada barrido haría
        // que la lista de abajo cambiara por dos motivos a la vez.
        .onChange(of: paginaSemana) { _, nueva in
            let cal = Calendar.current
            let indice = cal.component(.weekday, from: vm.fechaSeleccionada) - 1
            guard let destino = cal.date(byAdding: .day, value: indice,
                                         to: inicioDeSemana(pagina: nueva)) else { return }
            Task { await vm.seleccionar(fecha: destino) }
        }
        // Y al revés: "Hoy" y las flechas de mes mueven el día sin tocar el
        // carrusel, y la tira se quedaba enseñando la semana de antes.
        .onChange(of: vm.fechaSeleccionada) { _, _ in sincronizarPagina() }
        .onAppear { sincronizarPagina() }
    }

    private func sincronizarPagina() {
        let p = pagina(de: vm.fechaSeleccionada)
        if p != paginaSemana, (-104...104).contains(p) { paginaSemana = p }
    }

    private func tiraSemana(inicio: Date) -> some View {
        let cal = Calendar.current
        return HStack(spacing: 0) {
            ForEach(0..<7, id: \.self) { i in
                if let fecha = cal.date(byAdding: .day, value: i, to: inicio) {
                    celdaSemana(fecha, weekdayIndex: i)
                }
            }
        }
        .padding(.vertical, 8)
    }

    /// Una celda de la tira, **por fecha y no por número de día**. Con el
    /// carrusel, una misma página puede tener días de dos meses —la semana del
    /// 27 de septiembre de 2026 acaba en octubre—, y con un `Int` no había
    /// forma de distinguir "el 1" de septiembre del "1" de octubre: los días
    /// del otro mes se pintaban como huecos vacíos.
    private func celdaSemana(_ fecha: Date, weekdayIndex: Int) -> some View {
        let cal = Calendar.current
        let dia = cal.component(.day, from: fecha)
        let sel = cal.isDate(fecha, inSameDayAs: vm.fechaSeleccionada)
        let hoy = cal.isDateInToday(fecha)
        // **Los puntos solo se prometen del mes cargado.** `vm.eventos` es la
        // lista del mes en curso y va por día del mes, así que preguntarle por
        // el "3" estando en septiembre contestaría con los eventos del 3 de
        // septiembre aunque la celda sea el 3 de octubre. Sin puntos es
        // honesto; con puntos prestados, no.
        let delMes = cal.isDate(fecha, equalTo: vm.mesActual, toGranularity: .month)
        let evs = delMes ? vm.eventos(dia: dia) : []

        return Button {
            Task { await vm.seleccionar(fecha: fecha) }
            diaAbierto = true
        } label: {
            VStack(spacing: 5) {
                Text(diasSemana[weekdayIndex])
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)

                // **Los siete días miden lo mismo, haya círculo o no.** Sin el
                // `frame`, el `ZStack` medía 30 pt en el día elegido y solo el
                // alto del número en los demás, así que "TUE" quedaba diez
                // píxeles más arriba que "SUN", "MON" y "WED": la tira de la
                // semana salía descuadrada justo en el día que estás mirando.
                ZStack {
                    if sel {
                        Circle().fill(Paleta.brand).frame(width: 30, height: 30)
                    } else if hoy {
                        Circle().stroke(Paleta.brand, lineWidth: 1.5).frame(width: 30, height: 30)
                    }
                    Text("\(dia)")
                        .font(.subheadline.weight(sel || hoy ? .semibold : .regular))
                        // Los días del mes de al lado se atenúan, como en la
                        // cuadrícula de cualquier calendario: siguen siendo
                        // días que se pueden tocar, pero no son de este mes.
                        .foregroundStyle(sel ? .white
                                         : (hoy ? Paleta.brand
                                            : (delMes ? .primary : Color(.tertiaryLabel))))
                }
                .frame(width: 30, height: 30)

                HStack(spacing: 2) {
                    ForEach(evs.prefix(2)) { ev in
                        Circle().fill(ev.tipo.color).frame(width: 4, height: 4)
                    }
                }
                .frame(height: 6)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Vista Lista

    private var vistaLista: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
                ForEach(vm.eventosOrdenados, id: \.dia) { grupo in
                    Section {
                        VStack(spacing: 0) {
                            ForEach(Array(grupo.lista.enumerated()), id: \.element.id) { i, ev in
                                HStack(spacing: 0) {
                                    Button { vm.diaSeleccionado = grupo.dia; abrir(ev) } label: {
                                        eventoFilaLista(ev)
                                    }
                                    .buttonStyle(.plain)
                                    .modifier(globoSerie(ev))
                                    circuloHecha(ev).padding(.trailing, Esp.chip)
                                }
                                if i < grupo.lista.count - 1 { Divider().padding(.leading, 12) }
                            }
                        }
                        .background(Color(.secondarySystemGroupedBackground),
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(Color(.separator), lineWidth: 0.75))
                        .padding(.horizontal, Esp.pantalla).padding(.bottom, 8)
                    } header: {
                        // Sin `.foregroundStyle(.secondary)`, por lo mismo que
                        // en Ingresos: doblar el secundario deja el rótulo en
                        // terciario.
                        Text(etiquetaDiaLista(grupo.dia))
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, Esp.pantalla).padding(.vertical, 6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color(.systemGroupedBackground).opacity(0.95))
                    }
                }
            }
            .padding(.top, 4)
        }
    }

    private func eventoFilaLista(_ ev: EventoAgenda) -> some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 2)
                .fill(ev.completado ? Color(.tertiaryLabel) : ev.tipo.color)
                .frame(width: 3, height: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(ev.titulo)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(ev.completado ? .secondary : .primary)
                    .strikethrough(ev.completado)
                    .lineLimit(1)
                if let hora = ev.hora {
                    Text(hora).font(.caption2).foregroundStyle(ev.tipo.color)
                }
            }
            Spacer()
        }
        .padding(.leading, Esp.fila).padding(.vertical, 10)
        .contentShape(Rectangle())
    }

    // MARK: - Columna detalle del día (derecha)

    private var detalleDiaColumna: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                let evs = vm.eventosDia
                let pendientes = evs.filter { !$0.completado }.count
                let completos  = evs.filter { $0.completado }.count

                VStack(alignment: .leading, spacing: 4) {
                    Text(tituloDia)
                        .font(.title3.weight(.semibold))
                    // **El día vacío lo dice una vez.** Bajo "Lunes 7" ponía
                    // "Sin compromisos" y justo debajo el estado vacío grande
                    // repetía "Sin eventos". Se queda el estado vacío, que es
                    // el que se lee; el subtítulo, la fecha sola.
                    if let sub = subtituloDia(pendientes: pendientes, completos: completos) {
                        Text(sub)
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }

                if evs.isEmpty {
                    ContentUnavailableView(L.t("Sin eventos", "No events"),
                                           systemImage: "calendar.badge.checkmark")
                } else {
                    ForEach(evs) { ev in tarjetaEvento(ev) }
                }
            }
            .padding(Esp.panel)
        }
        .background(Color(.systemGroupedBackground))
    }

    // MARK: - Tarjetas de evento

    private func tarjetaEvento(_ ev: EventoAgenda) -> some View {
        HStack(alignment: .top, spacing: 0) {
            Button { abrir(ev) } label: { contenidoTarjeta(ev) }
                .buttonStyle(.plain)
                .modifier(globoSerie(ev))
            circuloHecha(ev).padding(.top, 4).padding(.trailing, 6)
        }
        .background(Color(.secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color(.separator), lineWidth: 0.75)
        )
    }

    private func contenidoTarjeta(_ ev: EventoAgenda) -> some View {
        HStack(alignment: .top, spacing: 14) {
            RoundedRectangle(cornerRadius: 2)
                .fill(ev.completado ? Color(.tertiaryLabel) : ev.tipo.color)
                .frame(width: 4)
                .padding(.vertical, 2)

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Text(ev.titulo)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(ev.completado ? .secondary : .primary)
                        .strikethrough(ev.completado)
                        .lineLimit(1)
                    if ev.esDeSerie {
                        Image(systemName: "repeat")
                            .font(.caption2).foregroundStyle(.secondary)
                            .accessibilityLabel(L.t("Se repite", "Repeats"))
                    }
                    Spacer()
                }
                if let hora = ev.hora {
                    Text(ev.horaFin.map { "\(hora) – \($0)" } ?? hora)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ev.tipo.color)
                }
                // Dónde y quién: se pedían en la hoja y no salían en ningún
                // sitio de la agenda.
                let dondeQuien = [ev.lugar, ev.responsable].filter { !$0.isEmpty }
                if !dondeQuien.isEmpty {
                    Text(dondeQuien.joined(separator: " · "))
                        .font(.caption).foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if !ev.descripcion.isEmpty {
                    Text(ev.descripcion)
                        .font(.caption).foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
        }
        .padding([.leading, .vertical], Esp.tarjeta)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    private func tarjetaEventoCompacta(_ ev: EventoAgenda) -> some View {
        HStack(spacing: 0) {
            Button { abrir(ev) } label: { contenidoCompacto(ev) }
                .buttonStyle(.plain)
                .modifier(globoSerie(ev))
            circuloHecha(ev)
        }
        .background(Color(.secondarySystemBackground),
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func contenidoCompacto(_ ev: EventoAgenda) -> some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 2)
                .fill(ev.completado ? Color(.tertiaryLabel) : ev.tipo.color)
                .frame(width: 3, height: 34)

            VStack(alignment: .leading, spacing: 2) {
                Text(ev.titulo)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(ev.completado ? .secondary : .primary)
                    .strikethrough(ev.completado)
                    .lineLimit(1)
                if let hora = ev.hora {
                    Text(hora).font(.caption2).foregroundStyle(ev.tipo.color)
                }
            }

            Spacer()
        }
        .padding(.leading, Esp.chip).padding(.vertical, 7)
        .contentShape(Rectangle())
    }

    /// **Hecha y Desmarcar de un toque, en el teléfono** (Iván eligió el
    /// círculo, 22-oct). El iPad y el Mac tenían botón; aquí solo se podía
    /// abriendo la ficha y buscando el Estado. Va al lado de la fila y no
    /// dentro: un botón dentro de otro no recibe el toque. Lo que no es el
    /// círculo sigue abriendo la ficha.
    ///
    /// Una cancelada también cuenta como `completado`, pero no se desmarca
    /// (como en el iPad): lleva su aspa y no es un botón.
    @ViewBuilder
    private func circuloHecha(_ ev: EventoAgenda) -> some View {
        if ev.estadoEvento == "cancelada" {
            Image(systemName: "xmark.circle")
                .font(.title3).foregroundStyle(.secondary)
                .frame(width: 44, height: 44)
                .accessibilityLabel(L.t("Cancelada", "Cancelled"))
        } else {
            Button {
                Task {
                    if ev.completado { await vm.desmarcarHecha(ev) } else { await vm.marcarHecha(ev) }
                    await subir()
                }
            } label: {
                Image(systemName: ev.completado ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(ev.completado ? Paleta.brand : .secondary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(ev.completado ? L.t("Desmarcar", "Undo")
                                              : L.t("Marcar como hecha", "Mark as done"))
            .sensoryFeedback(.success, trigger: ev.completado) { !$0 && $1 }
        }
    }

    // MARK: - Helpers

    private var tituloDia: String {
        let offset = (vm.primerDiaOffset + vm.diaSeleccionado - 1) % 7
        let nombres = [
            L.t("Domingo", "Sunday"), L.t("Lunes", "Monday"), L.t("Martes", "Tuesday"),
            L.t("Miércoles", "Wednesday"), L.t("Jueves", "Thursday"),
            L.t("Viernes", "Friday"), L.t("Sábado", "Saturday"),
        ]
        return "\(nombres[offset]) \(vm.diaSeleccionado)"
    }

    /// `nil` cuando el día no tiene nada: lo dice el estado vacío de abajo.
    private func subtituloDia(pendientes: Int, completos: Int) -> String? {
        guard pendientes + completos > 0 else { return nil }
        var partes: [String] = []
        if pendientes > 0 {
            partes.append(L.plural(pendientes, es: "pendiente", en: "pending", enPlural: "pending"))
        }
        if completos > 0 {
            partes.append(L.plural(completos, es: "completo", en: "completed", enPlural: "completed"))
        }
        return partes.joined(separator: " · ")
    }

    /// **El mismo array otra vez.** `diasSemana` se creó para que el
    /// calendario no dijera "DOM LUN MAR" con la app en inglés, y aquí había
    /// quedado una segunda copia escrita a mano que no pasaba por
    /// `L.diaSemana`: la vista Lista seguía en español. Se lee del único sitio
    /// que tiene los nombres.
    private func etiquetaDiaLista(_ dia: Int) -> String {
        let offset = (vm.primerDiaOffset + dia - 1) % 7
        return "\(diasSemana[offset])  \(dia)"
    }
}

// MARK: - Sheet: Nueva actividad (y editar)

/// **Alta y edición, la misma hoja.** Hasta el 12-oct la agenda del iPhone y
/// del iPad solo sabía dar de alta: las tarjetas no se podían tocar, así que
/// una actividad mal apuntada no se podía corregir, ni marcar como hecha, ni
/// borrar (`AgendaViewModel.eliminar` existía y no lo llamaba nadie).
///
/// **Al editar se parte de la actividad entera**, no de un evento nuevo: lo que
/// esta hoja no enseña —invitado, contacto, lo que trajo el web— viaja intacto.
private struct NuevoEventoSheet: View {
    let mesActual: Date
    let diaInicial: Int
    let proximoId: String
    var existente: EventoAgenda? = nil
    let onGuardar: (EventoAgenda) -> Void
    var onEliminar: ((EventoAgenda, AlcanceSerie) -> Void)? = nil

    @State private var titulo = ""
    /// Se enciende al intentar guardar, no al abrir.
    @State private var mostrarFaltan = false
    private var faltan: [String] {
        var f: [String] = []
        // **"de la actividad", que es como la llama la pantalla.** La hoja
        // se titula "Nueva actividad" y el botón dice "Guardar actividad".
        if titulo.trimmingCharacters(in: .whitespaces).isEmpty {
            f.append(L.t("el título de la actividad", "the activity title"))
        }
        // Una actividad que acaba antes de empezar se guardaba sin más.
        if !todoDia, conHora, Self.fmtHora.string(from: horaFin) < Self.fmtHora.string(from: horaInicio) {
            f.append(L.t("una hora de fin después del inicio", "an end time after the start"))
        }
        if responsable == Self.externo, responsableTexto.trimmingCharacters(in: .whitespaces).isEmpty {
            f.append(L.t("el nombre de la persona responsable", "the name of the person in charge"))
        }
        return f
    }

    @State private var tipo: TipoEvento = .culto
    @State private var tipoPersonalizado = ""
    @State private var fechaEvento: Date
    @State private var todoDia = false
    /// **Una actividad puede no tener hora** sin ser de todo el día: las
    /// tareas del web («Revisar bandeja») vienen así. La hoja le ponía la
    /// hora de ese momento —«13:53»— y guardar, aunque solo se cambiara el
    /// título, se la dejaba escrita (22-oct). Sin hora se queda sin hora hasta
    /// que alguien pulse «Añadir hora». Las nuevas nacen con hora, como antes.
    @State private var conHora = true
    @State private var horaInicio = Date()
    @State private var horaFin = Date()
    @State private var lugar = ""
    @State private var descripcion = ""
    @State private var responsable = ""
    /// El nombre de quien responde cuando no está en el padrón. Elegir «Otra
    /// persona (externa)» guardaba el texto literal «Otra persona», porque no
    /// había dónde escribir el nombre.
    @State private var responsableTexto = ""
    @State private var ministerio = ""
    @State private var estadoEvento = "programada"
    @State private var esFechaImportante = false
    @State private var recordatorios: Set<String> = []
    @State private var confirmarBorrado = false

    @Environment(\.dismiss) private var dismiss

    private static let externo = "__ext__"

    private static let fmtHora: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm"
        return f
    }()

    /// **El padrón de verdad.** Aquí había ocho nombres a mano que ni siquiera
    /// coincidían con los doce de Servicios ni con los cuatro de Cartas.
    @State private var padron: [PersonaDelPadron] = []

    /// **Las claves del web, no los rótulos.** Se guardaba el rótulo traducido
    /// —«Programado», «Completado»— en la columna `estado`, que el web lee
    /// como `programada`/`completada`: una actividad marcada «Completado» aquí
    /// no salía hecha en ninguna parte, ni en esta misma app, porque
    /// `completado` se escribía siempre en falso. Las mismas cinco que el Mac.
    private static var estados: [(String, String)] {
        [("borrador",   L.t("Borrador", "Draft")),
         ("programada", L.t("Programada", "Scheduled")),
         ("confirmada", L.t("Confirmada", "Confirmed")),
         ("completada", L.t("Completada", "Done")),
         ("cancelada",  L.t("Cancelada", "Cancelled"))]
    }

    private var opcionesEstado: [(String, String)] {
        // Uno que haya venido del web y no esté en la lista se conserva.
        Self.estados.contains { $0.0 == estadoEvento } || estadoEvento.isEmpty
            ? Self.estados : Self.estados + [(estadoEvento, estadoEvento)]
    }

    private var opcionesRecordatorio: [String] {
        let base = [L.t("Mismo día", "Same day"),
                    L.t("Un día antes", "One day before"),
                    L.t("Dos días antes", "Two days before"),
                    L.t("Una semana antes", "One week before")]
        // Los que ya tenía y no están entre estos (de otro idioma, del web) se
        // enseñan para no perderlos al guardar.
        return base + recordatorios.filter { !base.contains($0) }.sorted()
    }

    init(mesActual: Date, diaInicial: Int, proximoId: String, existente: EventoAgenda? = nil,
         onGuardar: @escaping (EventoAgenda) -> Void,
         onEliminar: ((EventoAgenda, AlcanceSerie) -> Void)? = nil) {
        self.mesActual = mesActual
        self.diaInicial = diaInicial
        self.proximoId = proximoId
        self.existente = existente
        self.onGuardar = onGuardar
        self.onEliminar = onEliminar

        var comps = Calendar.current.dateComponents([.year, .month], from: mesActual)
        comps.day = diaInicial
        _fechaEvento = State(initialValue: Calendar.current.date(from: comps) ?? Date())
        // Una hora después del inicio: las dos nacían en «ahora», y una
        // actividad sin fin guardada antes llegaba con el fin antes del inicio.
        _horaFin = State(initialValue: Date().addingTimeInterval(3600))

        guard let e = existente else { return }
        _titulo = State(initialValue: e.titulo)
        _tipo = State(initialValue: e.tipo)
        _tipoPersonalizado = State(initialValue: e.tipoPersonalizado)
        // "YYYY-MM-DD" como día LOCAL: es lo que dice la columna, y leerlo
        // como medianoche UTC lo corre un día al oeste de Greenwich.
        let partes = e.fecha.split(separator: "-").compactMap { Int($0) }
        if partes.count == 3,
           let f = Calendar.current.date(from: DateComponents(year: partes[0], month: partes[1], day: partes[2])) {
            _fechaEvento = State(initialValue: f)
        }
        _todoDia = State(initialValue: e.todoDia)
        _conHora = State(initialValue: e.hora != nil)
        if let h = e.hora.flatMap(Self.hoyALas) {
            _horaInicio = State(initialValue: h)
            _horaFin = State(initialValue: e.horaFin.flatMap(Self.hoyALas) ?? h.addingTimeInterval(3600))
        }
        _lugar = State(initialValue: e.lugar)
        _descripcion = State(initialValue: e.descripcion)
        if let id = e.responsableId {
            _responsable = State(initialValue: id)
        } else if !e.responsable.isEmpty {
            _responsable = State(initialValue: Self.externo)
            _responsableTexto = State(initialValue: e.responsable)
        }
        _ministerio = State(initialValue: e.ministerio)
        _estadoEvento = State(initialValue: e.estadoEvento.isEmpty
                              ? (e.completado ? "completada" : "programada") : e.estadoEvento)
        _esFechaImportante = State(initialValue: e.esFechaImportante)
        _recordatorios = State(initialValue: Set(e.recordatorios))
    }

    /// "19:00" → hoy a las 19:00, para el `DatePicker` de hora.
    private static func hoyALas(_ hora: String) -> Date? {
        guard let h = fmtHora.date(from: hora) else { return nil }
        let c = Calendar.current.dateComponents([.hour, .minute], from: h)
        return Calendar.current.date(bySettingHour: c.hour ?? 0, minute: c.minute ?? 0, second: 0, of: Date())
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(L.t("ACTIVIDAD", "ACTIVITY")) {
                    TextField(L.t("Título", "Title"), text: $titulo)
                    .accessibilityLabel(L.t("Título", "Title"))
                    Picker(L.t("Tipo", "Type"), selection: $tipo) {
                        ForEach(TipoEvento.allCases, id: \.self) { t in
                            Text(t.titulo).tag(t)
                        }
                    }
                    // Solo con «Otra», como en el Mac: es lo que el web guarda
                    // aparte del tipo, y con otro tipo no se leería en ningún sitio.
                    if tipo == .otro {
                        TextField(L.t("Nombre del tipo", "Type name"), text: $tipoPersonalizado)
                    }
                }

                Section(L.t("FECHA Y HORA", "DATE & TIME")) {
                    DatePicker(L.t("Fecha", "Date"), selection: $fechaEvento,
                               displayedComponents: .date)
                        .tint(Paleta.brand)
                    Toggle(L.t("Todo el día", "All-day activity"), isOn: $todoDia)
                        .tint(Paleta.brand)
                    if !todoDia && !conHora {
                        HStack {
                            Text(L.t("Hora", "Time"))
                            Spacer()
                            Text(L.t("Sin hora", "No time")).foregroundStyle(.secondary)
                            Button(L.t("Añadir hora", "Add time")) { añadirHora() }
                                .foregroundStyle(Paleta.brand)
                                .padding(.leading, 8)
                        }
                    }
                    if !todoDia && conHora {
                        DatePicker(L.t("Hora inicio", "Start time"), selection: $horaInicio,
                                   displayedComponents: .hourAndMinute)
                            .tint(Paleta.brand)
                            // Mover el inicio más allá del fin arrastra el fin.
                            .onChange(of: horaInicio) { _, nueva in
                                if horaFin < nueva { horaFin = nueva.addingTimeInterval(3600) }
                            }
                        DatePicker(L.t("Hora fin", "End time"), selection: $horaFin,
                                   displayedComponents: .hourAndMinute)
                            .tint(Paleta.brand)
                    }
                    TextField(L.t("Lugar (opcional)", "Location (optional)"), text: $lugar)
                    .accessibilityLabel(L.t("Lugar (opcional)", "Location (optional)"))
                }

                Section(L.t("DESCRIPCIÓN", "DESCRIPTION")) {
                    TextField(L.t("Descripción o notas (opcional)", "Description / notes (optional)"),
                              text: $descripcion, axis: .vertical)
                        .lineLimit(3...8)
                        // Rótulo para VoiceOver: el marcador se va en cuanto hay texto.
                        .accessibilityLabel(L.t("Descripción o notas (opcional)", "Description / notes (optional)"))
                }

                Section(L.t("RESPONSABILIDAD", "RESPONSIBILITY")) {
                    // **La etiqueta se ve, pero lo que se elige es el id.**
                    // Antes el `tag` era el nombre y eso era lo único que se
                    // guardaba: el web no podía enlazar la actividad con nadie,
                    // y el nombre se quedaba viejo en cuanto la persona
                    // cambiara de apellido.
                    Picker(L.t("Responsable", "Person in charge"), selection: $responsable) {
                        Text(L.t("— Sin asignar —", "— Unassigned —")).tag("")
                        ForEach(padron) { p in Text(p.nombre).tag(p.id) }
                        // Quien ya responde y no sale en el padrón (dado de
                        // baja): sin esto el selector no podría marcarlo.
                        if let e = existente, let id = e.responsableId, !padron.contains(where: { $0.id == id }) {
                            Text(e.responsable.isEmpty ? id : e.responsable).tag(id)
                        }
                        Text(L.t("— Otra persona (externa) —", "— Other person (external) —")).tag(Self.externo)
                    }
                    if responsable == Self.externo {
                        TextField(L.t("Nombre de la persona", "Person's name"), text: $responsableTexto)
                    }
                    TextField(L.t("Ministerio / departamento (opcional)", "Ministry / department (optional)"),
                              text: $ministerio)
                        // Rótulo para VoiceOver: el marcador se va en cuanto hay texto.
                        .accessibilityLabel(L.t("Ministerio / departamento (opcional)", "Ministry / department (optional)"))
                    // **Aquí había "Presupuesto o ponente" y "Nota al pie", y
                    // se quitaron el 21-sep porque NO SE GUARDABAN**: `agenda`
                    // no tiene columna para ninguno de los dos. Vuelven el día
                    // que el web les dé columna, y entonces también al Mac.
                }

                // **Sin «Repetición».** Se ofrecía —semanal, mensual…— y no se
                // guardaba en ninguna parte: el JSON de `recurrencia` es del web
                // y aquí no se conocen sus claves (ver `aFila`). Quien elegía
                // «Semanal» creía tener el culto de todos los domingos y tenía
                // uno. Es la misma regla por la que se quitó la nota al pie, y
                // la que ya sigue la hoja del Mac.
                Section {
                    Picker(L.t("Estado", "Status"), selection: $estadoEvento) {
                        ForEach(opcionesEstado, id: \.0) { Text($0.1).tag($0.0) }
                    }
                    Toggle(L.t("Marcar como fecha importante", "Mark as important date"),
                           isOn: $esFechaImportante).tint(Paleta.brand)
                } header: {
                    Text(L.t("ADICIONAL", "ADDITIONAL"))
                }

                Section(L.t("RECORDATORIOS", "REMINDERS")) {
                    FlowLayout(spacing: 8) {
                        ForEach(opcionesRecordatorio, id: \.self) { op in
                            let sel = recordatorios.contains(op)
                            Button {
                                if sel { recordatorios.remove(op) } else { recordatorios.insert(op) }
                            } label: {
                                Text(op)
                                    .font(.subheadline)
                                    .padding(.horizontal, Esp.chip).padding(.vertical, 7)
                                    .background(sel ? Paleta.brand : Color(.tertiarySystemFill),
                                                in: Capsule())
                                    .foregroundStyle(sel ? .white : .primary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                }

                if let e = existente, onEliminar != nil {
                    Section {
                        Button(e.esMaestraDeSerie ? L.t("Eliminar toda la serie", "Delete whole series")
                                                  : L.t("Eliminar actividad", "Delete activity"),
                               role: .destructive) {
                            confirmarBorrado = true
                        }
                        .confirmationDialog(L.t("¿Eliminar «\(e.titulo)»?", "Delete “\(e.titulo)”?"),
                                            isPresented: $confirmarBorrado, titleVisibility: .visible) {
                            // Una fecha de una serie se puede quitar sola, con
                            // las que siguen o con la serie entera: las tres
                            // del web. Lo suelto se borra sin más.
                            if e.esDeSerie {
                                Button(L.t("Solo esta fecha", "This date only"), role: .destructive) {
                                    onEliminar?(e, .soloEsta); dismiss()
                                }
                                Button(L.t("Esta y las siguientes", "This and following"), role: .destructive) {
                                    onEliminar?(e, .estaYSiguientes); dismiss()
                                }
                                Button(L.t("Toda la serie", "The whole series"), role: .destructive) {
                                    onEliminar?(e, .todaLaSerie); dismiss()
                                }
                            } else {
                                Button(L.t("Eliminar", "Delete"), role: .destructive) {
                                    onEliminar?(e, .todaLaSerie); dismiss()
                                }
                            }
                            Button(L.t("Cancelar", "Cancel"), role: .cancel) { }
                        }
                    }
                }
            }
            .navigationTitle(existente == nil ? L.t("Nueva actividad", "New activity")
                             : existente?.esMaestraDeSerie == true ? L.t("Editar serie", "Edit series")
                             : L.t("Editar actividad", "Edit activity"))
            .navigationBarTitleDisplayMode(.inline)
            .avisoDeFaltantes(faltan, visible: mostrarFaltan)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L.t("Cancelar", "Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    // Responde siempre: si falta algo, lo dice. «Guardar» y no
                    // «Guardar actividad»: en el iPhone el botón largo cortaba
                    // el título a «Editar acti…». Como la hoja del Mac.
                    Button(L.t("Guardar", "Save")) {
                        if faltan.isEmpty { guardar() }
                        else { withAnimation(.snappy) { mostrarFaltan = true } }
                    }
                    .fontWeight(.semibold)
                    .tint(Paleta.brand)
                }
            }
        }
        // El padrón, al abrir la hoja: el selector de personas lo lee.
        .task { if padron.isEmpty { padron = await padronParaSelector() } }
        .hojaFormulario()
    }

    /// La siguiente hora en punto y una hora de duración: «ahora mismo» con
    /// sus minutos sueltos no es una hora que alguien elija.
    private func añadirHora() {
        let cal = Calendar.current
        let enPunto = cal.nextDate(after: Date(), matching: DateComponents(minute: 0),
                                   matchingPolicy: .nextTime) ?? Date()
        horaInicio = enPunto
        horaFin = enPunto.addingTimeInterval(3600)
        conHora = true
    }

    private func guardar() {
        let sinHora = todoDia || !conHora
        let horaStr: String? = sinHora ? nil : Self.fmtHora.string(from: horaInicio)
        let horaFinStr: String? = sinHora ? nil : Self.fmtHora.string(from: horaFin)
        // Lo que lleva el selector es un id del padrón, "" o el centinela de
        // externo. Los dos campos son excluyentes, como en el web: quien está
        // en el padrón viaja como id y quien no, como texto.
        let delPadron = padron.first { $0.id == responsable }
        let externo = responsable == Self.externo
        // Un responsable que ya tenía y no está en el padrón se conserva.
        let idConservado = existente?.responsableId == responsable ? responsable : nil
        let resp = externo ? responsableTexto.trimmingCharacters(in: .whitespaces)
                           : (delPadron?.nombre ?? (idConservado != nil ? existente?.responsable ?? "" : ""))

        var ev = EventoAgenda(
            id: existente?.id ?? proximoId,
            // La fecha entera, no el día del mes. El selector la tenía desde
            // siempre y aquí se tiraba el mes y el año.
            fecha: Fechas.claveDia(fechaEvento),
            hora: horaStr,
            titulo: titulo.trimmingCharacters(in: .whitespaces),
            descripcion: descripcion.trimmingCharacters(in: .whitespaces),
            tipo: tipo,
            // Lo dice el estado, como en el Mac y en el repositorio.
            completado: estadoEvento == "completada" || estadoEvento == "cancelada",
            todoDia: todoDia,
            horaFin: horaFinStr,
            lugar: lugar.trimmingCharacters(in: .whitespaces),
            responsable: resp,
            responsableId: delPadron?.id ?? idConservado,
            ministerio: ministerio.trimmingCharacters(in: .whitespaces),
            presupuesto: existente?.presupuesto ?? "",
            notaPie: existente?.notaPie ?? "",
            repeticion: existente?.repeticion ?? "",
            estadoEvento: estadoEvento,
            esFechaImportante: esFechaImportante,
            recordatorios: opcionesRecordatorio.filter(recordatorios.contains)
        )
        ev.tipoPersonalizado = tipo == .otro ? tipoPersonalizado.trimmingCharacters(in: .whitespaces) : ""
        ev.invitado = existente?.invitado ?? ""
        ev.contacto = existente?.contacto ?? ""
        // Una fecha de una serie se guarda como excepción de su maestra; sin
        // esto el repositorio la daría de alta como actividad suelta.
        ev.serieId = existente?.serieId
        ev.fechaOriginal = existente?.fechaOriginal
        ev.esMaestraDeSerie = existente?.esMaestraDeSerie ?? false
        onGuardar(ev)
        dismiss()
    }
}

/// **Una fecha de una serie no es la serie.** Como en el web: tocar el culto de
/// este domingo pregunta si el cambio es para ese día o para todos. «Toda la
/// serie» abre la maestra, con su fecha de inicio. Es un modificador para
/// poder colgarlo de cada tarjeta (ver `globoSerie`).
private struct DialogoSerie: ViewModifier {
    let activo: Bool
    @Binding var pregunta: EventoAgenda?
    @Binding var editando: EventoAgenda?
    let vm: AgendaViewModel

    func body(content: Content) -> some View {
        content.confirmationDialog(
            L.t("Esta actividad se repite", "This activity repeats"),
            isPresented: Binding(get: { activo && pregunta != nil },
                                 set: { if !$0 { pregunta = nil } }),
            titleVisibility: .visible, presenting: pregunta) { ev in
            Button(L.t("Solo esta fecha", "This date only")) { editando = ev }
            Button(L.t("Toda la serie", "The whole series")) {
                Task { editando = await vm.maestra(de: ev) }
            }
            Button(L.t("Cancelar", "Cancel"), role: .cancel) { }
        }
    }
}

// MARK: - Calendario del iPad (handoff «Secretaria iPad v2», 4t)

/// **4t: la lista prioriza lo pendiente; el detalle es el calendario grande.**
/// A la izquierda el selector de vista y «Próximos» —lo que queda por hacer de
/// hoy al final del mes siguiente—; a la derecha el mes con los eventos
/// escritos en cada día, la semana con su horario o la agenda por semanas.
/// Solo en el iPad ancho: el teléfono y la ventana estrecha siguen con la
/// rejilla pequeña y el día empujado de siempre.
extension AgendaView {

    // MARK: Columna izquierda

    var columnaIPad: some View {
        let pendientes = vm.proximos.filter { !$0.completado }
        let sel = Fechas.claveDia(vm.fechaSeleccionada)
        return List {
            SecretariaIPad.rotuloMes(L.t("PRÓXIMOS", "COMING UP"))
            if pendientes.isEmpty {
                Text(L.t("Nada pendiente hasta el final de \(Self.nombreMes(1)).",
                         "Nothing pending until the end of \(Self.nombreMes(1))."))
                    .font(.subheadline).foregroundStyle(.secondary)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 4, leading: Esp.pantalla + 4, bottom: 4, trailing: Esp.pantalla))
            } else {
                ForEach(Array(pendientes.enumerated()), id: \.element.id) { i, ev in
                    let esSel = ev.fecha == sel
                    let anteriorSel = i > 0 && pendientes[i - 1].fecha == sel
                    filaProximo(ev)
                        .contentShape(Rectangle())
                        .onTapGesture { Task { await irA(ev.fecha) }; abrir(ev) }
                        .modifier(globoSerie(ev))
                        .filaDePanel(primera: i == 0, ultima: i == pendientes.count - 1,
                                     raya: i > 0 && !esSel && !anteriorSel, seleccionada: esSel)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Paleta.sueloLista(columna: true))
        .scrollEdgeEffectStyle(.soft, for: .all)
        .safeAreaBar(edge: .top, spacing: 0) {
            selectorVista.padding(.horizontal, Esp.pantalla).padding(.vertical, 10)
        }
        .colchonInferior()
    }

    /// La fila de «Próximos»: en naranja lo que le falta (hora, responsable),
    /// como en las fichas de Actas y Servicios.
    private func filaProximo(_ ev: EventoAgenda) -> some View {
        FilaVuelo(
            grande: Fechas.numeroDeDia(ev.fecha),
            rotuloGrande: Fechas.diaSemanaCorto(ev.fecha),
            simboloArriba: "calendar",
            arriba: Self.cuando(ev),
            estados: [Self.estado(ev)],
            titulo: ev.titulo,
            dato1: DatoFila(simbolo: "clock", texto: Self.textoHora(ev) ?? L.t("Sin hora", "No time"),
                            colorTexto: ev.hora == nil ? Paleta.aviso : .etiquetaSecundariaFuerte),
            dato2: DatoFila(simbolo: "person",
                            texto: ev.responsable.isEmpty ? L.t("Sin responsable", "No one assigned") : ev.responsable,
                            colorTexto: ev.responsable.isEmpty ? Paleta.aviso : .etiquetaSecundariaFuerte)
        )
    }

    // MARK: Panel derecho

    var panelIPad: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Spacer(minLength: 0)
                Button { mostrarNuevo = true } label: {
                    Label(L.t("Nueva actividad", "New event"), systemImage: "plus").lineLimit(1)
                }
                .buttonStyle(.glassProminent).tint(Paleta.brand).fixedSize()
            }
            CabeceraFichaIPad(antetitulo: cabecera.antetitulo, titulo: cabecera.titulo,
                              subtitulo: cabecera.subtitulo)
            switch vm.vistaActual {
            case 1:  semanaGrande
            case 2:  listaGrande
            default: mesGrande
            }
        }
        .padding(.horizontal, 28).padding(.top, 8).padding(.bottom, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color(.systemGroupedBackground))
    }

    private var cabecera: (antetitulo: String, titulo: String, subtitulo: String) {
        switch vm.vistaActual {
        case 1:
            let dias = vm.diasDeSemanaSeleccionada
            let pend = dias.flatMap(vm.eventos(en:)).filter { !$0.completado }.count
            let esta = dias.contains { Calendar.current.isDateInToday($0) }
            let num = Calendar.current.component(.weekOfYear, from: vm.fechaSeleccionada)
            let anio = Calendar.current.component(.yearForWeekOfYear, from: vm.fechaSeleccionada)
            return ((esta ? L.t("ESTA SEMANA", "THIS WEEK") : L.t("SEMANA", "WEEK")) + " · "
                        + Self.pendientes(pend).uppercased(),
                    Self.rangoSemana(dias),
                    L.t("Semana \(num) · \(anio)", "Week \(num) · \(anio)"))
        case 2:
            let pend = vm.proximos.filter { !$0.completado }.count
            return (L.t("PRÓXIMAS", "UPCOMING") + " · " + Self.pendientes(pend).uppercased(),
                    L.t("Agenda", "Agenda"),
                    L.t("De hoy al final de \(Self.nombreMes(1))", "From today to the end of \(Self.nombreMes(1))"))
        default:
            let pend = vm.eventos.filter { !$0.completado }.count
            let hechas = vm.eventos.count - pend
            return (Self.pendientes(pend).uppercased() + " · "
                        + L.plural(hechas, es: "hecha", en: "done", enPlural: "done").uppercased(),
                    vm.etiquetaMes,
                    L.t("Toca un día para ver o agregar actividades", "Tap a day to see or add events"))
        }
    }

    // MARK: Mes

    private var mesGrande: some View {
        let filas = Int((Double(vm.primerDiaOffset + vm.diasEnMes) / 7).rounded(.up))
        return VStack(spacing: 0) {
            barraCalendario(anterior: { await vm.irAlMesAnterior() },
                            siguiente: { await vm.irAlMesSiguiente() }, leyenda: true)
            HStack(spacing: 0) {
                ForEach(diasSemana, id: \.self) { d in
                    Text(d).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .padding(.horizontal, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.bottom, 8)
            Divider()
            GeometryReader { g in
                let alto = g.size.height / CGFloat(max(filas, 1))
                VStack(spacing: 0) {
                    ForEach(0..<filas, id: \.self) { f in
                        HStack(spacing: 0) {
                            ForEach(0..<7, id: \.self) { c in
                                let dia = f * 7 + c - vm.primerDiaOffset + 1
                                celdaGrande(dia: (1...vm.diasEnMes).contains(dia) ? dia : nil, alto: alto)
                                    .overlay(alignment: .trailing) { if c < 6 { Self.raya(vertical: true) } }
                                    .overlay(alignment: .bottom) { if f < filas - 1 { Self.raya(vertical: false) } }
                            }
                        }
                    }
                }
            }
        }
        .dynamicTypeSize(...Self.topeRejilla)
        .tarjetaCalendario()
    }

    @ViewBuilder
    private func celdaGrande(dia: Int?, alto: CGFloat) -> some View {
        if let dia {
            let sel = dia == vm.diaSeleccionado
            let hoy = vm.diaHoy == dia
            let evs = vm.eventos(dia: dia)
            // Los que caben a 26 pt cada uno bajo el número; si no caben todos,
            // el último hueco dice cuántos faltan.
            let caben = max(0, Int((alto - 44) / 26))
            let mostrados = evs.count > caben ? max(caben - 1, 0) : evs.count
            VStack(alignment: .leading, spacing: 4) {
                Text("\(dia)")
                    .font(.subheadline.weight(sel || hoy ? .bold : .medium)).monospacedDigit()
                    .foregroundStyle(hoy ? Color.white : Color.primary)
                    .frame(minWidth: 28, minHeight: 28)
                    .background { if hoy { Circle().fill(Paleta.brand) } }
                ForEach(evs.prefix(mostrados)) { chipEvento($0) }
                if evs.count > mostrados {
                    Text(L.t("+\(evs.count - mostrados) más", "+\(evs.count - mostrados) more"))
                        .font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                        .padding(.leading, 4)
                }
            }
            .padding(6)
            .frame(maxWidth: .infinity, minHeight: alto, maxHeight: alto, alignment: .topLeading)
            .background(sel ? Paleta.brandFill.opacity(0.5) : Color.clear)
            .overlay { if sel { Rectangle().strokeBorder(Paleta.brand, lineWidth: 2) } }
            .contentShape(Rectangle())
            .onTapGesture {
                vm.diaSeleccionado = dia
                // «Toca un día para ver o agregar»: lo que tiene se ve en la
                // celda; si no tiene nada, tocarlo es para apuntar algo.
                if evs.isEmpty { mostrarNuevo = true }
            }
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(sel ? .isSelected : [])
        } else {
            Color(.systemGroupedBackground).opacity(0.5)
                .frame(maxWidth: .infinity, minHeight: alto, maxHeight: alto)
        }
    }

    /// El evento como cápsula: naranja si queda por hacer, verde si está hecho.
    private func chipEvento(_ ev: EventoAgenda) -> some View {
        Button { abrir(ev) } label: {
            Text(ev.titulo)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .foregroundStyle(ev.completado ? Paleta.brand : Paleta.aviso)
                .strikethrough(ev.completado)
                .padding(.horizontal, 7).padding(.vertical, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(ev.completado ? Paleta.brandFill : Paleta.avisoFill,
                            in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .modifier(globoSerie(ev))
    }

    /// ‹ › Hoy, y la leyenda de los dos colores.
    private func barraCalendario(anterior: @escaping () async -> Void,
                                 siguiente: @escaping () async -> Void,
                                 leyenda: Bool) -> some View {
        HStack(spacing: 8) {
            Button { Task { await anterior() } } label: { Self.circuloFlecha("chevron.left") }
                .buttonStyle(.plain)
                .accessibilityLabel(L.t("Anterior", "Previous"))
            Button { Task { await siguiente() } } label: { Self.circuloFlecha("chevron.right") }
                .buttonStyle(.plain)
                .accessibilityLabel(L.t("Siguiente", "Next"))
            Button { Task { await vm.irAHoy() } } label: {
                Text(L.t("Hoy", "Today")).font(.subheadline.weight(.semibold)).foregroundStyle(Paleta.brand)
                    .padding(.horizontal, 8)
            }
            .buttonStyle(.plain)
            Spacer(minLength: 8)
            if leyenda {
                Self.muestra(L.t("Pendiente", "Pending"), Paleta.avisoFill, Paleta.avisoStroke)
                Self.muestra(L.t("Hecha", "Done"), Paleta.brandFill, Paleta.brandStroke)
                    .padding(.leading, 10)
            }
        }
        .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 10)
    }

    // MARK: Semana

    private var semanaGrande: some View {
        let dias = vm.diasDeSemanaSeleccionada
        return VStack(spacing: 0) {
            barraCalendario(anterior: { await moverSemana(-1) },
                            siguiente: { await moverSemana(1) }, leyenda: true)
            HStack(spacing: 0) {
                // Con alto cero: un `Color` sin alto se estira y dejaba la
                // fila de los días flotando en medio de la tarjeta.
                Color.clear.frame(width: Self.canal, height: 0)
                ForEach(dias, id: \.self) { cabeceraDia($0) }
            }
            Divider()
            HStack(alignment: .top, spacing: 0) {
                Text(L.t("todo el día", "all-day"))
                    .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    .lineLimit(2).multilineTextAlignment(.trailing)
                    .frame(width: Self.canal - 10, alignment: .trailing)
                    .padding(.trailing, 10).padding(.top, 12)
                ForEach(dias, id: \.self) { d in
                    VStack(spacing: 4) {
                        ForEach(vm.eventos(en: d).filter { $0.hora == nil }) { chipEvento($0) }
                    }
                    .padding(5)
                    .frame(maxWidth: .infinity, alignment: .top)
                }
            }
            .frame(minHeight: 44)
            Divider()
            ScrollView { horario(dias) }
        }
        .dynamicTypeSize(...Self.topeRejilla)
        .tarjetaCalendario()
    }

    private func cabeceraDia(_ d: Date) -> some View {
        let cal = Calendar.current
        let sel = cal.isDate(d, inSameDayAs: vm.fechaSeleccionada)
        let hoy = cal.isDateInToday(d)
        let i = cal.component(.weekday, from: d) - 1
        return Button { Task { await vm.seleccionar(fecha: d) } } label: {
            VStack(spacing: 4) {
                Text(diasSemana[i]).font(.caption.weight(.semibold))
                    .foregroundStyle(sel ? Paleta.brand : .secondary)
                    .lineLimit(1).minimumScaleFactor(0.7)
                Text("\(cal.component(.day, from: d))")
                    .font(.title3.weight(sel || hoy ? .bold : .medium)).monospacedDigit()
                    .foregroundStyle(sel ? Color.white : (hoy ? Paleta.brand : Color.primary))
                    .frame(width: 36, height: 36)
                    .background {
                        if sel { Circle().fill(Paleta.brand) }
                        else if hoy { Circle().strokeBorder(Paleta.brand, lineWidth: 2) }
                    }
            }
            .padding(.bottom, 10)
            .frame(maxWidth: .infinity)
            .background(sel ? Paleta.brandFill.opacity(0.5) : Color.clear,
                        in: UnevenRoundedRectangle(topLeadingRadius: 14, topTrailingRadius: 14))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(sel ? .isSelected : [])
    }

    /// De 8 AM a 7 PM, y más si alguna actividad de la semana empieza antes o
    /// acaba después.
    private func horario(_ dias: [Date]) -> some View {
        let conHora = dias.map { d in vm.eventos(en: d).filter { $0.hora != nil } }
        let inicios = conHora.flatMap { $0 }.compactMap { Self.minutos($0.hora) }
        // Sin hora de fin cuenta una hora, como el bloque que se dibuja.
        let finales = conHora.flatMap { $0 }.compactMap { e in
            Self.minutos(e.horaFin) ?? Self.minutos(e.hora).map { $0 + 60 }
        }
        let primera = min(8, (inicios.min() ?? 8 * 60) / 60)
        let ultima = max(19, ((finales.max() ?? 19 * 60) + 59) / 60 - 1)
        let horas = Array(primera...ultima)
        let fila: CGFloat = 52
        let sel = dias.firstIndex { Calendar.current.isDate($0, inSameDayAs: vm.fechaSeleccionada) }
        let hoy = dias.firstIndex { Calendar.current.isDateInToday($0) }
        return GeometryReader { g in
            let ancho = (g.size.width - Self.canal) / 7
            ZStack(alignment: .topLeading) {
                ForEach(0..<7, id: \.self) { i in
                    Rectangle()
                        .fill(i == sel ? Paleta.brandFill.opacity(0.5)
                              : (i == hoy ? Paleta.brandFill.opacity(0.25) : Color.clear))
                        .overlay(alignment: .leading) { Self.raya(vertical: true).opacity(0.6) }
                        .frame(width: ancho, height: fila * CGFloat(horas.count))
                        .offset(x: Self.canal + CGFloat(i) * ancho)
                }
                ForEach(Array(horas.enumerated()), id: \.offset) { n, h in
                    HStack(spacing: 0) {
                        Text(Self.etiquetaHora(h))
                            .font(.caption.weight(.medium)).monospacedDigit().foregroundStyle(.secondary)
                            .lineLimit(1).minimumScaleFactor(0.7)
                            .frame(width: Self.canal - 10, alignment: .trailing)
                            .padding(.trailing, 10)
                            .offset(y: -7)
                        Self.raya(vertical: false)
                    }
                    .frame(height: fila, alignment: .top)
                    .offset(y: CGFloat(n) * fila)
                }
                ForEach(Array(conHora.enumerated()), id: \.offset) { i, evs in
                    ForEach(evs) { ev in
                        let ini = Self.minutos(ev.hora) ?? primera * 60
                        let fin = max(Self.minutos(ev.horaFin) ?? ini + 60, ini + 30)
                        bloqueHorario(ev)
                            .frame(width: ancho - 6, height: CGFloat(fin - ini) / 60 * fila - 2)
                            .offset(x: Self.canal + CGFloat(i) * ancho + 3,
                                    y: CGFloat(ini - primera * 60) / 60 * fila + 1)
                    }
                }
            }
        }
        .frame(height: fila * CGFloat(horas.count) + 8)
        .padding(.top, 8)
    }

    private func bloqueHorario(_ ev: EventoAgenda) -> some View {
        Button { abrir(ev) } label: {
            HStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(ev.completado ? Paleta.brand : Paleta.aviso).frame(width: 3)
                VStack(alignment: .leading, spacing: 1) {
                    Text(ev.titulo).font(.caption.weight(.semibold)).lineLimit(2)
                    if let h = Self.textoHora(ev) {
                        Text(h).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                .foregroundStyle(ev.completado ? Paleta.brand : Paleta.aviso)
                Spacer(minLength: 0)
            }
            .padding(5)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(ev.completado ? Paleta.brandFill : Paleta.avisoFill,
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .modifier(globoSerie(ev))
    }

    private func moverSemana(_ n: Int) async {
        guard let f = Calendar.current.date(byAdding: .day, value: 7 * n, to: vm.fechaSeleccionada) else { return }
        await vm.seleccionar(fecha: f)
    }

    // MARK: Lista

    private var listaGrande: some View {
        let sel = Fechas.claveDia(vm.fechaSeleccionada)
        let hechas = vm.proximos.filter(\.completado).count
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ForEach(Self.gruposLista(vm.proximos), id: \.titulo) { g in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(g.titulo).rotuloFicha()
                            Spacer()
                            Text(g.rango).font(.footnote).foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 6)
                        if g.items.isEmpty {
                            vacioGrupo(g.desde)
                        } else {
                            ForEach(g.items) { filaListaGrande($0, seleccionada: $0.fecha == sel) }
                        }
                    }
                }
                Label(L.t("Hechas de aquí a fin de \(Self.nombreMes(1)): \(hechas)",
                          "Done through the end of \(Self.nombreMes(1)): \(hechas)"),
                      systemImage: "checkmark")
                    .font(.subheadline).foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
            }
            .padding(.bottom, 16)
        }
        .scrollIndicators(.hidden)
    }

    private func filaListaGrande(_ ev: EventoAgenda, seleccionada: Bool) -> some View {
        let faltan = Self.faltan(ev)
        let partes = [ev.todoDia ? L.t("Todo el día", "All day") : Self.textoHora(ev),
                      Self.relativo(ev.fecha)].compactMap { $0 } + (faltan.isEmpty
                      ? [ev.lugar, ev.responsable].filter { !$0.isEmpty } : [])
        return HStack(spacing: 16) {
            VStack(spacing: 0) {
                Text(Fechas.diaSemanaCorto(ev.fecha)).font(.caption.weight(.bold))
                    .foregroundStyle(seleccionada ? Paleta.brand : .secondary)
                Text(Fechas.numeroDeDia(ev.fecha)).font(.title.weight(.bold)).monospacedDigit()
            }
            .frame(width: 48)
            RoundedRectangle(cornerRadius: 2)
                .fill(ev.completado ? Paleta.brand : Paleta.aviso)
                .frame(width: 4)
            VStack(alignment: .leading, spacing: 3) {
                Text(ev.titulo).font(.headline).strikethrough(ev.completado)
                (Text(partes.joined(separator: " · "))
                 + Text(faltan.isEmpty ? "" : " · " + faltan)
                    .foregroundStyle(Paleta.aviso).fontWeight(.semibold))
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Pill(texto: Self.estado(ev).texto, color: Self.estado(ev).color)
            if !ev.completado {
                Button {
                    Task { await vm.marcarHecha(ev); await subir() }
                } label: {
                    Label(L.t("Hecha", "Done"), systemImage: "checkmark")
                        .font(.subheadline.weight(.semibold)).lineLimit(1)
                        .foregroundStyle(Paleta.brand)
                        .padding(.horizontal, 14).frame(minHeight: 38)
                        .background(Paleta.brandFill, in: Capsule())
                }
                .buttonStyle(.plain)
                .fixedSize()
            } else if ev.estadoEvento != "cancelada" {
                // Un toque de más en «Hecha» solo se deshacía abriendo la
                // ficha y buscando el Estado. Vuelve a `programada`, como el Mac.
                Button {
                    Task { await vm.desmarcarHecha(ev); await subir() }
                } label: {
                    Label(L.t("Desmarcar", "Undo"), systemImage: "arrow.uturn.backward")
                        .font(.subheadline.weight(.semibold)).lineLimit(1)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 14).frame(minHeight: 38)
                        .background(Color(.tertiarySystemFill), in: Capsule())
                }
                .buttonStyle(.plain)
                .fixedSize()
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 16)
        .background(Color(.secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay {
            if seleccionada {
                RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Paleta.brand, lineWidth: 2)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .onTapGesture { abrir(ev) }
        .modifier(globoSerie(ev))
    }

    private func vacioGrupo(_ desde: Date) -> some View {
        HStack {
            Text(L.t("Nada programado", "Nothing scheduled")).foregroundStyle(.secondary)
            Spacer()
            Button {
                Task { await vm.seleccionar(fecha: desde); mostrarNuevo = true }
            } label: {
                Text(L.t("+ Agregar", "+ Add")).fontWeight(.semibold).foregroundStyle(Paleta.brand)
            }
            .buttonStyle(.plain)
        }
        .font(.subheadline)
        .padding(.horizontal, 18).padding(.vertical, 14)
        .background(Color(.secondarySystemGroupedBackground).opacity(0.6),
                    in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
            .strokeBorder(Color(.separator), style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
    }

    // MARK: Ayudantes

    private func irA(_ clave: String) async {
        if let f = Self.fechaLocal(clave) { await vm.seleccionar(fecha: f) }
    }

    /// Ancho del canal de las horas en la semana.
    static let canal: CGFloat = 60

    static func raya(vertical: Bool) -> some View {
        Rectangle().fill(Color(.separator).opacity(0.5))
            .frame(width: vertical ? 0.5 : nil, height: vertical ? nil : 0.5)
    }

    static func circuloFlecha(_ simbolo: String) -> some View {
        Image(systemName: simbolo).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
            .frame(width: 34, height: 34)
            .background(Color(.tertiarySystemFill), in: Circle())
    }

    static func muestra(_ texto: String, _ relleno: Color, _ borde: Color) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 3).fill(relleno)
                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(borde, lineWidth: 1))
                .frame(width: 10, height: 10)
            Text(texto).font(.footnote).foregroundStyle(.secondary)
        }
    }

    static func estado(_ ev: EventoAgenda) -> EstadoFila {
        ev.completado ? EstadoFila(texto: L.t("Hecha", "Done"), color: Paleta.brand)
                      : EstadoFila(texto: L.t("Pendiente", "Pending"), color: Paleta.aviso)
    }

    static func pendientes(_ n: Int) -> String {
        L.plural(n, es: "pendiente", en: "pending", enPlural: "pending")
    }

    /// Lo que le falta, en el orden en que se dice: «sin hora, sin responsable».
    static func faltan(_ ev: EventoAgenda) -> String {
        guard !ev.completado else { return "" }
        var f: [String] = []
        if ev.hora == nil { f.append(L.t("sin hora", "no time")) }
        if ev.responsable.isEmpty { f.append(L.t("sin responsable", "no one assigned")) }
        return f.joined(separator: ", ")
    }

    static func textoHora(_ ev: EventoAgenda) -> String? {
        ev.hora.map { h in ev.horaFin.map { "\(h) – \($0)" } ?? h }
    }

    /// «Mañana · todo el día», como la fila del diseño.
    static func cuando(_ ev: EventoAgenda) -> String {
        [relativo(ev.fecha), ev.todoDia ? L.t("todo el día", "all day") : nil]
            .compactMap { $0 }.joined(separator: " · ")
    }

    /// «Hoy», «Mañana» o «sábado 24 oct». La fecha guardada es local
    /// ("YYYY-MM-DD") y se compara como texto con la de hoy del aparato.
    static func relativo(_ clave: String) -> String {
        let cal = Calendar.current
        if clave == Fechas.claveDia(Date()) { return L.t("Hoy", "Today") }
        if let m = cal.date(byAdding: .day, value: 1, to: Date()), clave == Fechas.claveDia(m) {
            return L.t("Mañana", "Tomorrow")
        }
        guard let d = fechaLocal(clave) else { return clave }
        let texto = L.formateador(L.t("EEEE d MMM", "EEEE, MMM d")).string(from: d)
        return texto.prefix(1).uppercased() + texto.dropFirst()
    }

    static func fechaLocal(_ clave: String) -> Date? {
        let p = clave.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        return Calendar.current.date(from: DateComponents(year: p[0], month: p[1], day: p[2]))
    }

    /// "19:30" → minutos desde medianoche.
    static func minutos(_ hora: String?) -> Int? {
        guard let p = hora?.split(separator: ":").compactMap({ Int($0) }), p.count >= 2 else { return nil }
        return p[0] * 60 + p[1]
    }

    static func etiquetaHora(_ h: Int) -> String {
        guard let d = Calendar.current.date(bySettingHour: h, minute: 0, second: 0, of: Date()) else { return "\(h)" }
        return L.formateador(L.t("H:mm", "h a")).string(from: d)
    }

    /// El nombre del mes de aquí a `n` meses: «noviembre».
    static func nombreMes(_ n: Int) -> String {
        let d = Calendar.current.date(byAdding: .month, value: n, to: Date()) ?? Date()
        return L.formateador("LLLL").string(from: d)
    }

    /// «11–17 de octubre» · «October 11–17»; si cruza de mes, los dos.
    static func rangoSemana(_ dias: [Date]) -> String {
        guard let a = dias.first, let b = dias.last else { return "" }
        let cal = Calendar.current
        let da = cal.component(.day, from: a), db = cal.component(.day, from: b)
        if cal.isDate(a, equalTo: b, toGranularity: .month) {
            let mes = L.formateador(L.t("MMMM", "MMMM")).string(from: a)
            return L.t("\(da)–\(db) de \(mes)", "\(mes) \(da)–\(db)")
        }
        let f = L.formateador(L.t("d MMM", "MMM d"))
        return "\(f.string(from: a)) – \(f.string(from: b))"
    }

    struct GrupoLista {
        let titulo: String
        let rango: String
        let desde: Date
        let items: [EventoAgenda]
    }

    /// Esta semana, la que viene, el resto del mes y el mes siguiente. Un
    /// tramo que no tiene días (la semana que viene ya llega a fin de mes) no
    /// sale.
    static func gruposLista(_ eventos: [EventoAgenda]) -> [GrupoLista] {
        let cal = Calendar.current
        let hoy = cal.startOfDay(for: Date())
        func dia(_ n: Int, _ desde: Date) -> Date { cal.date(byAdding: .day, value: n, to: desde) ?? desde }
        let sabado = dia(7 - cal.component(.weekday, from: hoy), hoy)
        let finProxima = dia(7, sabado)
        guard let inicioMes = cal.date(from: cal.dateComponents([.year, .month], from: hoy)),
              let inicioSiguiente = cal.date(byAdding: .month, value: 1, to: inicioMes),
              let inicioOtro = cal.date(byAdding: .month, value: 2, to: inicioMes) else { return [] }
        let finMes = dia(-1, inicioSiguiente), finSiguiente = dia(-1, inicioOtro)
        let corto = L.formateador(L.t("d MMM", "MMM d"))
        func rango(_ a: Date, _ b: Date) -> String {
            cal.isDate(a, inSameDayAs: b) ? corto.string(from: a) : "\(corto.string(from: a)) – \(corto.string(from: b))"
        }
        func entre(_ a: Date, _ b: Date) -> [EventoAgenda] {
            let ka = Fechas.claveDia(a), kb = Fechas.claveDia(b)
            return eventos.filter { $0.fecha >= ka && $0.fecha <= kb }
        }
        var g: [GrupoLista] = [
            GrupoLista(titulo: L.t("ESTA SEMANA", "THIS WEEK"), rango: rango(hoy, sabado), desde: hoy,
                       items: entre(hoy, sabado)),
        ]
        let iniProxima = dia(1, sabado)
        let finP = min(finProxima, finSiguiente)
        g.append(GrupoLista(titulo: L.t("LA SEMANA QUE VIENE", "NEXT WEEK"), rango: rango(iniProxima, finP),
                            desde: iniProxima, items: entre(iniProxima, finP)))
        let iniResto = dia(1, finProxima)
        if iniResto <= finMes {
            let mes = L.formateador("LLLL").string(from: hoy).uppercased()
            g.append(GrupoLista(titulo: L.t("RESTO DE \(mes)", "REST OF \(mes)"), rango: rango(iniResto, finMes),
                                desde: iniResto, items: entre(iniResto, finMes)))
        }
        let iniSig = max(inicioSiguiente, dia(1, finProxima))
        if iniSig <= finSiguiente {
            let mes = L.formateador("LLLL").string(from: inicioSiguiente).uppercased()
            g.append(GrupoLista(titulo: mes, rango: iniSig == inicioSiguiente ? "" : rango(iniSig, finSiguiente),
                                desde: iniSig, items: entre(iniSig, finSiguiente)))
        }
        return g
    }
}

private extension View {
    /// La tarjeta blanca que llena lo que queda del panel.
    func tarjetaCalendario() -> some View {
        self
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(Color(.secondarySystemGroupedBackground),
                        in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}
