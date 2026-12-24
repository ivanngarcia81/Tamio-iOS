import SwiftUI
import UIKit

/// Raíz de la app. En iPad (regular) es un maestro-detalle con la sidebar de
/// navegación, como el handoff. En iPhone (compacto) se colapsa a una pila con
/// el Dashboard directo — la sidebar del iPad no aplica al teléfono.
struct RootView: View {
    @Environment(\.horizontalSizeClass) private var sizeClass
    /// La selección de la sidebar vive en `Navegacion` para que otras
    /// pantallas puedan moverla (el "Ver todos" del Inicio, por ejemplo).
    @Environment(Navegacion.self) private var nav
    // `.automatic`: en landscape se ven sidebar + detalle; en PORTRAIT la
    // sidebar se colapsa a un botón y el detalle ocupa todo el ancho — así el
    // maestro-detalle interno de Movimientos no queda aplastado. Antes estaba
    // en `.all`, que forzaba las tres columnas a la vez en portrait.
    @State private var columnas: NavigationSplitViewVisibility = .automatic
    /// Ancho de la ventana, para saber si la sidebar fijada le roba a la ficha
    /// el sitio que necesita (ver `cerrarSidebarSiAprieta`).
    @State private var anchoVentana: CGFloat = 0
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?
    @State private var cfg = ConfiguracionIglesiaViewModel.compartido
    private var permisos: Permisos {
        Permisos(rol: sesion?.perfil.rol ?? .administrador, iglesia: cfg.config)
    }

    /// La pantalla, o la explicación de por qué no. **Explicación y no pantalla
    /// en blanco**: quien llega aquí no ha hecho nada mal y tiene que saber a
    /// quién pedirle el acceso.
    @ViewBuilder
    private func conPermiso<C: View>(_ area: Permisos.Area,
                                     @ViewBuilder contenido: () -> C) -> some View {
        if permisos.ve(area) {
            contenido()
        } else {
            ContentUnavailableView(
                L.t("No es tu área", "Not your area"),
                systemImage: "lock",
                description: Text(L.t("Tu rol no entra aquí. Pídele al administrador de la iglesia que te abra el acceso en Ajustes.",
                                      "Your role doesn't have access here. Ask the church administrator to grant it in Settings.")))
        }
    }

    /// **Por debajo de este ancho la sidebar se cierra sola al elegir sección.**
    /// Abierta se queda fijada y empuja lista y ficha: en el iPad de 13" en
    /// vertical (1032 pt) a la ficha le quedaban ~430 pt y partía los nombres
    /// («Prue-bas»), las cifras («$200.0 / 0») y los meses de la gráfica.
    /// 250 de sidebar + 320 de lista + ~520 que pide la ficha ancha. En
    /// horizontal (13" y 11") no corre: ahí caben las tres.
    static let anchoParaSidebarFija: CGFloat = 1100

    private func cerrarSidebarSiAprieta() {
        guard sizeClass == .regular, anchoVentana > 0,
              anchoVentana < Self.anchoParaSidebarFija, columnas != .detailOnly else { return }
        withAnimation { columnas = .detailOnly }
    }

    var body: some View {
        @Bindable var nav = nav
        contenido
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { ancho in
                anchoVentana = ancho
                // Al ensanchar (girar a horizontal, agrandar la ventana) se
                // devuelve a `.automatic`: si no, el `.detailOnly` de vertical
                // la dejaría escondida también donde sí cabe.
                if ancho >= Self.anchoParaSidebarFija, columnas == .detailOnly { columnas = .automatic }
            }
            // Como Mail o Notas en vertical: quien abre la sidebar para cambiar
            // de sección la quiere fuera en cuanto elige.
            .onChange(of: nav.seccion) { cerrarSidebarSiAprieta() }
            // **Las dos formas de la app se pasan el sitio al cruzar.**
            //
            // En iPadOS 26 la ventana se estrecha con el asa de la esquina, y
            // a 375 pt la clase pasa a compacta: la app deja de dibujar la
            // sidebar y dibuja el `TabView` del teléfono. Cada forma tiene su
            // propio estado de navegación —`seccion` la sidebar, `pestana` las
            // pestañas—, así que sin esto cruzar la frontera aterrizaba
            // siempre en Inicio: estabas en Ingresos, movías el tamaño de la
            // ventana y aparecías en la portada.
            //
            // **Va en `onChange` del `sizeClass` y no en un `task`**, para que
            // corra EXACTAMENTE al cruzar y no cada vez que se redibuja: como
            // `task`, en un iPad que nunca fue compacto rebotaba a Inicio al
            // elegir cualquier sección, porque `pestana` seguía en su valor de
            // partida. Un teléfono nunca cambia de clase, así que allí esto no
            // corre nunca.
            .onChange(of: sizeClass) { anterior, nueva in
                if nueva == .compact {
                    nav.pestana = Navegacion.pestana(de: nav.seccion)
                } else if anterior == .compact {
                    // Al ensanchar, la sección sigue a la pestaña **solo si se
                    // cambió de pestaña mientras tanto**: quien solo movió el
                    // tamaño de la ventana vuelve a Depósitos, no a Ingresos.
                    if Navegacion.pestana(de: nav.seccion) != nav.pestana {
                        nav.seccion = Navegacion.seccion(de: nav.pestana)
                    }
                }
            }
    }

    @ViewBuilder
    private var contenido: some View {
        @Bindable var nav = nav
        if sizeClass == .regular {
            NavigationSplitView(columnVisibility: $columnas) {
                Sidebar(seleccion: $nav.seccion)
                    .navigationSplitViewColumnWidth(min: 240, ideal: 250, max: 300)
                    // `inicio` es el valor por omisión y la secretaria no lo
                    // tiene: sin esto abriría la app en una pantalla cerrada.
                    .task {
                        if !permisos.ve(.inicio), nav.seccion == "inicio" {
                            nav.seccion = permisos.seccionInicial
                        }
                    }
            } detail: {
                // **`NavigationStack` alrededor del detalle, y es lo que hace
                // que se pueda abrir una ficha en una ventana estrecha.**
                //
                // Las doce pantallas de maestro-detalle se parten por ancho: a
                // partir de `Esp.anchoMaestroDetalle` dibujan lista y detalle
                // lado a lado, y por debajo empujan el detalle con
                // `navigationDestination`. Una columna de detalle de un
                // `NavigationSplitView` trae barra de navegación pero **no una
                // pila**, así que ese `navigationDestination` no tenía dónde
                // empujar: tocar una fila la pintaba de verde y no pasaba nada
                // más.
                //
                // Se ve en cuanto la columna baja de 740 pt sin que la app
                // salga de la clase regular: el iPad mini en vertical con la
                // sidebar fijada (744 − 300), la app a la mitad en Split View,
                // o cualquier ventana de Stage Manager. Medido en el mini:
                // Ingresos, Reportes y Depósitos se quedaban sin ficha y sin
                // botón de volver.
                //
                // **Y cada pantalla cierra su ficha al cambiar de sección**
                // (`cierraAlCambiarSeccion`, en `Pieces.swift`). La raíz de
                // esta pila la elige la sidebar: al cambiarla con una ficha
                // empujada, la raíz cambiaba por debajo y la ficha anterior se
                // quedaba encima —se elegía Reportes y se seguía viendo el
                // movimiento—. Ni vaciar un `NavigationPath` ni cambiar el
                // `id` de la pila la sacan: lo que empuja es el
                // `navigationDestination(item:)` de cada pantalla, así que
                // quien la cierra tiene que ser ese mismo `item`.
                detalle
            }
        } else {
            IPhoneRootView()
        }
    }

    /// La pantalla que toca según la sección elegida en la sidebar. Cada una
    /// trae su propio layout (el Dashboard es una sola vista; Ingresos/Gastos
    /// son maestro-detalle).
    ///
    /// **Cada sección pregunta por su área.** La sidebar ya no ofrece lo que no
    /// toca, pero `nav.seccion` se recuerda entre arranques y se puede mover
    /// desde otras pantallas: sin esto, quitarle el rol a alguien no le
    /// cerraría la pantalla que dejó abierta.
    private var detalle: some View {
        NavigationStack {
            // El `ZStack` no es decorativo: es el ancla ESTABLE de la que
            // cuelga el vaciador. Colgado del `switch`, cambiaría de identidad
            // con la sección y no se enteraría del cambio, que es justo lo que
            // tiene que ver.
            ZStack { pantallaDeSeccion }
                .background(VaciarPila(seccion: nav.seccion).frame(width: 0, height: 0))
        }
    }

    @ViewBuilder
    private var pantallaDeSeccion: some View {
        switch nav.seccion {
        case "inicio":
            conPermiso(.inicio) { DashboardView() }
        case "ingresos":
            conPermiso(.tesoreria) { MovimientosView(tipo: .ingreso) }
        case "gastos":
            conPermiso(.tesoreria) { MovimientosView(tipo: .gasto) }
        case "fondos":
            conPermiso(.tesoreria) { FondosTesoreriaView() }
        case "presupuesto":
            conPermiso(.tesoreria) { PresupuestoIOS() }
        case "reportes":
            conPermiso(.reportes) { ReportesView() }
        case "depositos":
            conPermiso(.tesoreria) { DepositosView() }
        case "banco":
            // Tesorería y no Reportes: la secretaria no ve el banco (`Permisos.veBanco`).
            conPermiso(.tesoreria) { BancoView() }
        case "cierre":
            conPermiso(.tesoreria) { CierreDeMesView() }
        case "miembros":
            conPermiso(.tesoreria) { MiembrosView() }
        case "membresia":
            conPermiso(.padron) { MembresiaView() }
        case "actas":
            conPermiso(.secretaria) { ActasView() }
        case "servicios":
            conPermiso(.secretaria) { ServiciosView() }
        case "cartas":
            conPermiso(.secretaria) { CartasView() }
        case "informes":
            conPermiso(.secretaria) { InformesMembresiaView() }
        case "agenda":
            conPermiso(.secretaria) { AgendaView() }
        case "config":
            ConfiguracionView()
        case "registro":
            conPermiso(.registro) { RegistroView() }
        case "porRevisar":
            conPermiso(.tesoreria) { RevisarView() }
        default:
            ContentUnavailableView(
                etiquetaSeccion(nav.seccion),
                systemImage: "hammer",
                description: Text(L.t("Esta pantalla llega en un próximo slice.",
                                      "This screen is coming in a later slice."))
            )
        }
    }

    /// Franja de aviso del modo revisión. Un modo que cambia el origen de los
    /// datos y salta la autenticación no puede ser invisible.
    @ViewBuilder
    static var avisoRevision: some View {
        if ModoRevision.sinLogin {
            Text(L.t("MODO REVISIÓN · sin sesión · datos de ejemplo",
                 "REVIEW MODE · no session · sample data"))
            .font(.caption2.weight(.bold))
            // `sobreRelleno`, no negro fijo: ver `franjaAviso`.
            .foregroundStyle(Paleta.sobreRelleno)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 3)
            .background(Paleta.aviso)
        }
    }

    /// **Franja de aviso de que la base de este aparato no se pudo abrir.**
    ///
    /// La app sigue funcionando sobre una base en memoria —se puede capturar,
    /// cerrar un corte, firmar un acta— y **al cerrarla no queda nada**: ni los
    /// registros ni la cola de salida, así que tampoco llegó nada al servidor.
    /// Hasta ahora eso era mudo: el único rastro en toda la app era el error
    /// «La base de datos de este aparato no está disponible» al pulsar
    /// "Respaldar ahora", o sea el aviso llegaba cuando ya no había nada que
    /// salvar.
    ///
    /// Va en rojo y no en naranja como el del modo revisión, y **por delante**
    /// de él: son dos cosas distintas y esta es la que cuesta dinero.
    ///
    /// **El texto dice qué hacer, no qué pasó.** "Base de datos no disponible"
    /// no le dice nada a una tesorera; "no guardes nada aquí" sí. Se descartó
    /// poner el error técnico: va al Registro del sistema (`NSLog` en
    /// `BaseLocal.init`) y a Ajustes · Zona de riesgo, que es donde lo mirará
    /// quien pueda hacer algo con él.
    @ViewBuilder
    static var avisoBaseCaida: some View {
        switch BaseLocal.caida?.que {
        case .enMemoria:
            franjaAviso(L.t("NO SE GUARDA NADA EN ESTE APARATO · cierra la app y vuelve a abrirla",
                            "NOTHING IS BEING SAVED ON THIS DEVICE · close the app and reopen it"),
                        fondo: Paleta.negativo)
        case .seEmpezoDeCero:
            // **Naranja y no rojo, y con otro texto.** Aquí la app SÍ guarda:
            // decir "no se guarda nada" sería mentir en el sentido contrario, y
            // un rojo permanente sobre una app que funciona se aprende a
            // ignorar. Lo que hay que contar es qué falta y de dónde vuelve.
            //
            // No hace falta que se pueda descartar: la caída solo existe
            // mientras dura esta ejecución, así que el aviso se va solo en el
            // siguiente arranque, que es cuando ya no hay nada que contar.
            franjaAviso(L.t("LA BASE DE ESTE APARATO ESTABA DAÑADA · se empezó de cero; lo sincronizado vuelve solo",
                            "THIS DEVICE'S DATABASE WAS DAMAGED · started fresh; synced data comes back on its own"),
                        fondo: Paleta.aviso)
        case nil:
            EmptyView()
        }
    }

    /// La franja de aviso de la app entera. **Sobre el naranja, `sobreRelleno`**:
    /// blanco en claro (6.34:1 sobre #A63E09) y casi negro en oscuro (8.36:1
    /// sobre #FF9F45). Iba en negro fijo, medido a 5.9:1 cuando el naranja era
    /// más claro; el 16-sep se oscureció para leerse como texto sobre blanco
    /// (`b811ca3`) y el negro encima bajó a 3.31:1, visto en el iPhone el
    /// 27-sep. Sobre el rojo, lo mismo: 6.48:1 en claro y 6.14:1 en oscuro,
    /// donde el blanco que llevaba por defecto daba 2.78:1.
    @ViewBuilder
    private static func franjaAviso(_ texto: String, fondo: Color) -> some View {
        Text(texto)
            .font(.caption2.weight(.bold))
            .foregroundStyle(Paleta.sobreRelleno)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
            .background(fondo)
    }

    /// **La suscripción, en la franja** (26-sep-2026). Naranja durante los
    /// días de gracia, rojo en solo lectura. Ver `ConfiguracionIglesia.Vigencia`.
    ///
    /// **Al administrador le ofrece suscribirse** (12-nov). Hasta entonces no
    /// decía dónde se renovaba, a propósito: sin compra integrada, la 3.1.3(f)
    /// no dejaba mandar a pagar fuera. Ahora la compra está dentro
    /// (`SuscripcionApple`): la franja entera es el botón, para quien
    /// administra la iglesia y solo si comprar tiene sentido (no a quien paga
    /// en tamio.church, ver `compraEnLaApp`). Los demás roles ven lo de antes.
    struct FranjaSuscripcion: View {
        private var cfg = ConfiguracionIglesiaViewModel.compartido
        @Environment(SesionSupabase.self) private var sesion: SesionSupabase?
        @State private var comprando = false
        @State private var tienda = SuscripcionApple.compartido
        @Environment(\.horizontalSizeClass) private var ancho

        private var puedeSuscribir: Bool {
            sesion?.perfil.rol == .administrador && cfg.config.compraEnLaApp() == .ofrecer
        }

        var body: some View {
            if cfg.config.nuncaSuscrita && sesion?.perfil.rol == .administrador {
                invitacion
            } else if !ModoRevision.sinLogin {
                switch cfg.config.vigencia() {
                case .normal:
                    EmptyView()
                case .gracia(_, let dias):
                    franja(Self.textoGracia(dias), fondo: Paleta.aviso)
                case .soloLectura:
                    franja(L.t("SOLO LECTURA · el plan de esta iglesia no está activo · puedes ver y exportar todo",
                               "READ-ONLY · this church’s plan isn’t active · you can still view and export everything"),
                           fondo: Paleta.negativo)
                }
            }
        }

        /// **La de la iglesia que nunca se ha suscrito: verde e invitando**, no
        /// roja. No debe nada (23-dic). La franja entera es el botón.
        private var invitacion: some View {
            let enRenglon = ancho == .regular
            let forma = enRenglon ? AnyLayout(HStackLayout(spacing: 6))
                                  : AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            let segunda = L.t("Por ahora Tamio está en solo lectura", "For now, Tamio is read-only")
            return Button { comprando = true } label: {
                HStack(spacing: 10) {
                    Image(systemName: "lock")
                    forma {
                        Text(tienda.tituloDeInvitacion).font(.subheadline.bold())
                        Text(enRenglon ? "· " + segunda : segunda)
                            .font(enRenglon ? .subheadline.weight(.medium) : .caption.weight(.medium))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    HStack(spacing: 3) {
                        Text(L.t("Suscribirse", "Subscribe"))
                        Image(systemName: "chevron.right").imageScale(.small)
                    }
                    .font(.subheadline.bold())
                }
                .foregroundStyle(Paleta.sobreRelleno)
                .padding(.leading, 16).padding(.trailing, 14).padding(.vertical, 6)
                .frame(maxWidth: .infinity, minHeight: enRenglon ? 44 : 52)
                .background(Paleta.brand)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(L.t("Abre la suscripción de la iglesia", "Opens the church subscription"))
            .accessibilityIdentifier("franjaDeInvitacion")
            .task { if tienda.pruebaDisponible == nil { await tienda.mirarPrueba() } }
            .sheet(isPresented: $comprando) { HojaSuscripcion(config: cfg.config) }
        }

        @ViewBuilder
        private func franja(_ texto: String, fondo: Color) -> some View {
            if puedeSuscribir {
                Button { comprando = true } label: {
                    RootView.franjaAviso(texto + L.t(" · SUSCRIBIR ›", " · SUBSCRIBE ›"), fondo: fondo)
                }
                .buttonStyle(.plain)
                .accessibilityHint(L.t("Abre la suscripción de la iglesia", "Opens the church subscription"))
                .sheet(isPresented: $comprando) { HojaSuscripcion(config: cfg.config) }
            } else {
                RootView.franjaAviso(texto, fondo: fondo)
            }
        }

        static func textoGracia(_ dias: Int) -> String {
            switch dias {
            case 0:
                return L.t("EL PLAN DE ESTA IGLESIA VENCIÓ · mañana Tamio pasa a solo lectura",
                           "THIS CHURCH’S PLAN HAS EXPIRED · Tamio becomes read-only tomorrow")
            case 1:
                return L.t("EL PLAN DE ESTA IGLESIA VENCIÓ · en 2 días Tamio pasa a solo lectura",
                           "THIS CHURCH’S PLAN HAS EXPIRED · Tamio becomes read-only in 2 days")
            default:
                return L.t("EL PLAN DE ESTA IGLESIA VENCIÓ · en \(dias + 1) días Tamio pasa a solo lectura",
                           "THIS CHURCH’S PLAN HAS EXPIRED · Tamio becomes read-only in \(dias + 1) days")
            }
        }
    }

    /// Nombre legible de una sección aún no construida, para el placeholder.
    private func etiquetaSeccion(_ id: String) -> String {
        switch id {
        case "miembros": return L.t("Miembros", "Members")
        case "reportes": return L.t("Reportes", "Reports")
        case "depositos": return L.t("Depósitos", "Deposits")
        case "porRevisar": return L.t("Por revisar", "To review")
        case "membresia": return L.t("Membresía", "Membership")
        case "actas": return L.t("Actas", "Minutes")
        case "servicios": return L.t("Registro de servicios", "Service log")
        case "cartas": return L.t("Cartas y traslados", "Letters & transfers")
        case "informes": return L.t("Informes de membresía", "Membership reports")
        case "agenda": return L.t("Agenda", "Calendar")
        case "mensajes": return L.t("Mensajes", "Messages")
        case "config": return L.t("Configuración", "Settings")
        default: return "Tamio"
        }
    }
}

/// **Vacía la pila del detalle cuando la sidebar cambia de sección.**
///
/// La columna de detalle de un `NavigationSplitView` reutiliza UN
/// `UINavigationController`, y lo que se ha empujado en él **sobrevive a que
/// se reconstruya el árbol de SwiftUI**. Medido en el iPad mini, las tres
/// formas de pedirlo desde arriba se quedan cortas: vaciar un
/// `NavigationPath` no saca lo que empujó un `navigationDestination(item:)`,
/// un `id` nuevo en el `NavigationStack` cambia la raíz pero deja la ficha
/// encima, y una pila por sección hace lo mismo. Con las tres, elegir
/// "Reportes" con un movimiento abierto seguía enseñando el movimiento.
///
/// Tampoco vale que cada pantalla ponga su `item` a `nil` al cambiar la
/// sección: para cuando llega ese aviso, la pantalla ya se está desmontando y
/// su `onChange` no corre.
///
/// Así que se saca por donde se metió. Es el mismo trato que `NavHeader` le da
/// al gesto de volver: cuando el comportamiento vive en UIKit, se arregla en
/// UIKit y se deja escrito por qué.
private struct VaciarPila: UIViewControllerRepresentable {
    let seccion: String

    func makeUIViewController(context: Context) -> UIViewController { Vaciador() }

    func updateUIViewController(_ vc: UIViewController, context: Context) {
        (vc as? Vaciador)?.alCambiar(a: seccion)
    }

    final class Vaciador: UIViewController {
        private var ultima: String?

        func alCambiar(a seccion: String) {
            defer { ultima = seccion }
            // La primera pasada solo apunta la sección: no hay nada empujado
            // todavía y un `pop` aquí sería trabajo inútil en cada arranque.
            guard let ultima, ultima != seccion else { return }
            // Sin animación: la raíz ya ha cambiado por debajo, así que
            // deslizar la ficha vieja hacia la derecha enseñaría una
            // transición que no es la que ha pasado.
            navigationController?.popToRootViewController(animated: false)
        }
    }
}

/// TabView de cinco pestañas para iPhone. Usa un RevisarViewModel compartido
/// para mantener el badge de "Por revisar" sincronizado con el conteo real.
private struct IPhoneRootView: View {
    @State private var revisarVM = RevisarViewModel.compartido
    @Environment(Navegacion.self) private var nav
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?
    @State private var cfg = ConfiguracionIglesiaViewModel.compartido

    private var permisos: Permisos {
        Permisos(rol: sesion?.perfil.rol ?? .administrador, iglesia: cfg.config)
    }

    var body: some View {
        @Bindable var nav = nav
        // La pestaña se elige por `selection` para que otras pantallas puedan
        // cambiarla, igual que la sidebar del iPad.
        //
        // **Las pestañas dependen del rol.** No se deshabilitan: se quitan. Una
        // pestaña gris que no lleva a ningún sitio le está diciendo a la
        // secretaria que hay una parte de la app que le falta, y eso no es
        // información suya sino ruido.
        TabView(selection: $nav.pestana) {
            if permisos.ve(.inicio) {
            NavigationStack { DashboardView() }
                .tabItem { Label(L.t("Inicio", "Home"), systemImage: "house") }
                .tag(Navegacion.Pestana.inicio)
            }

            if permisos.ve(.tesoreria) {
            NavigationStack { IPhoneTesoreriaView() }
                .tabItem { Label(L.t("Tesorería", "Treasury"), systemImage: "dollarsign.circle") }
                .tag(Navegacion.Pestana.tesoreria)

            NavigationStack { RevisarView() }
                .tabItem { Label(L.t("Por revisar", "To review"), systemImage: "tray") }
                .badge(revisarVM.porRevisarCount)
                .tag(Navegacion.Pestana.revisar)
            } else if permisos.ve(.reportes) {
            // Reportes vive DENTRO del hub de Tesorería, así que sin esa
            // pestaña la secretaria no tendría por dónde llegar. Se le da
            // su propia entrada en vez de dejarle un hub de Tesorería con
            // una sola fila dentro, que se leería como una tesorería
            // recortada en lugar de como lo que es: acceso al reporte.
            NavigationStack { ReportesView() }
                .tabItem { Label(L.t("Reportes", "Reports"), systemImage: "chart.bar") }
                .tag(Navegacion.Pestana.tesoreria)
            }

            if permisos.ve(.secretaria) {
            NavigationStack { IPhoneSecretariaView() }
                .tabItem { Label(L.t("Secretaría", "Secretary"), systemImage: "person.text.rectangle") }
                .tag(Navegacion.Pestana.secretaria)
            }

            NavigationStack { IPhoneAjustesView() }
            .tabItem { Label(L.t("Ajustes", "Settings"), systemImage: "gearshape") }
            .tag(Navegacion.Pestana.ajustes)
        }
        // La pestaña guardada puede ser una que este rol ya no tenga —o que
        // nunca tuvo, porque `inicio` es el valor por omisión—. Sin esto, la
        // secretaria abriría la app en una pestaña que no existe y vería el
        // TabView en blanco.
        .task { corregirPestana() }
        .onChange(of: permisos.rol) { _, _ in corregirPestana() }
        .tint(Paleta.brand)
        // **Sin fondo forzado en el tab bar, desde el 16-sep-2026.** Llevaba
        // `.toolbarBackground(.bar, …)` + `.visible` desde el PR 2 (`cdd267d`),
        // que es anterior a Liquid Glass: entonces la barra usaba
        // `.ultraThinMaterial` —el material más transparente del sistema— y se
        // leía el contenido por debajo, así que se le puso el fondo opaco del
        // sistema y se forzó a no retirarse.
        //
        // Ya no hace falta, y forzar un fondo opaco es justo lo que esta pasada
        // viene quitando. **Medido** quitándolo en una copia, con Ingresos en el
        // teléfono, en claro y en oscuro, sin desplazar y con la lista
        // desplazada: `pixdiff` da **0.000% en las cuatro**, con `RootView`
        // recompilado. No cambia un píxel.
        //
        // Y se entiende por qué: las listas llevan `colchonInferior()`, que mete
        // un inset, así que **en reposo el contenido nunca queda detrás de la
        // barra** —se ve el hueco bajo la última fila—. Quien cumple hoy el
        // criterio de `docs/VERIFICACION-PR1-9.md` ("ningún texto de contenido
        // se lee a través del tab bar") es el colchón, no este fondo.
        //
        // **Y el instante del arrastre, que quedó pendiente, ya está visto.**
        // Se midió después, en el iPhone físico, con una prueba que imprime la
        // marca ANTES del gesto y arrastra sosteniendo el dedo cinco segundos,
        // de modo que la captura cae con la lista desplazada. En esa postura el
        // contenido SÍ pasa por detrás —se ve la fila "Missions · Folio 1050 ·
        // Not deposited" metiéndose bajo la barra— y la cápsula la corta en
        // seco: no se lee nada a través de ella, ni siquiera la píldora naranja,
        // que sería lo primero en delatarse. Igual con el fondo forzado y sin
        // él. Quitarlo no empeoró el único caso que faltaba.
        //
        // Es una comparación visual de dos instantes parecidos y no una medida
        // al píxel: un arrastre sostenido no cae dos veces en la misma
        // posición, así que un `pixdiff` global aquí no diría nada.
        .task { await revisarVM.cargar() }
        // Lo que llega de otro aparato —un visto bueno dado en el web— mueve
        // el badge sin relanzar la app.
        .recargaAlSincronizar { await revisarVM.cargar() }
    }

    private func corregirPestana() {
        let permitidas: [Navegacion.Pestana] = {
            var v: [Navegacion.Pestana] = [.ajustes]
            if permisos.ve(.inicio) { v.append(.inicio) }
            if permisos.ve(.tesoreria) { v.append(contentsOf: [.tesoreria, .revisar]) }
            else if permisos.ve(.reportes) { v.append(.tesoreria) }
            if permisos.ve(.secretaria) { v.append(.secretaria) }
            return v
        }()
        guard !permitidas.contains(nav.pestana) else { return }
        nav.pestana = permisos.ve(.inicio) ? .inicio
            : (permisos.ve(.secretaria) ? .secretaria : .ajustes)
    }
}
