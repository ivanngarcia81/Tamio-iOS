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
            if geo.size.width >= Esp.anchoMaestroDetalle {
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
            ToolbarItem(placement: .topBarTrailing) {
                Button { mostrarNuevo = true } label: {
                    Label(L.t("Nuevo", "New"), systemImage: "plus")
                }
                // Sin `.buttonStyle(.glass)`: en una barra la cápsula la pone
                // el sistema, y forzarla pinta un segundo anillo dentro del
                // primero. Ver la nota larga en `MovimientosView.botonNuevo`.
                .tint(Paleta.brand)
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
                        ForEach(evs) { ev in
                            Button { abrir(ev) } label: { tarjetaEventoCompacta(ev) }
                                .modifier(globoSerie(ev))
                                .buttonStyle(.plain)
                        }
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
                                Button { vm.diaSeleccionado = grupo.dia; abrir(ev) } label: {
                                    eventoFilaLista(ev)
                                }
                                .buttonStyle(.plain)
                                .modifier(globoSerie(ev))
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
            if ev.completado {
                Image(systemName: "checkmark.circle.fill")
                    .font(.caption).foregroundStyle(Paleta.brand)
            }
        }
        .padding(.horizontal, Esp.fila).padding(.vertical, 10)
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
                    ForEach(evs) { ev in
                        Button { abrir(ev) } label: { tarjetaEvento(ev) }
                            .modifier(globoSerie(ev))
                            .buttonStyle(.plain)
                    }
                }
            }
            .padding(Esp.panel)
        }
        .background(Color(.systemGroupedBackground))
    }

    // MARK: - Tarjetas de evento

    private func tarjetaEvento(_ ev: EventoAgenda) -> some View {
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
                    if ev.completado {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(Paleta.brand)
                    }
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
        .padding(Esp.tarjeta)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color(.separator), lineWidth: 0.75)
        )
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func tarjetaEventoCompacta(_ ev: EventoAgenda) -> some View {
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

            if ev.completado {
                Image(systemName: "checkmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(Paleta.brand)
            }
        }
        .padding(.horizontal, Esp.chip).padding(.vertical, 7)
        .background(Color(.secondarySystemBackground),
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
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
        if !todoDia, Self.fmtHora.string(from: horaFin) < Self.fmtHora.string(from: horaInicio) {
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
                    if !todoDia {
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

    private func guardar() {
        let horaStr: String? = todoDia ? nil : Self.fmtHora.string(from: horaInicio)
        let horaFinStr: String? = todoDia ? nil : Self.fmtHora.string(from: horaFin)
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
