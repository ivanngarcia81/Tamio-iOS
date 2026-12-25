import GRDB
import SwiftUI

/// **El arranque de la app de Mac.**
///
/// Monta el mismo entorno que `TamioApp` en iOS —la base local antes de
/// dibujar, la sesión, las preferencias— y le añade lo que solo existe aquí:
/// la barra de menús y la ventana de captura rápida.
@main
struct TamioMacApp: App {
    /// Decide qué se muestra: sin ella los repositorios reales no pueden leer
    /// nada, porque RLS exige `auth.uid()`.
    @State private var sesion = SesionSupabase()
    @State private var navegacion = Navegacion()
    @State private var prefs = PreferenciasApp.compartidas
    /// Lo que solo sabe una ventana de Mac: inspector, filtro, densidad.
    @State private var estado = EstadoVentana()
    /// El candado de este Mac. Vive aquí porque tapa la app entera.
    @State private var bloqueo = BloqueoBiometrico.compartido

    /// **La base se abre ANTES de dibujar nada**, por el mismo motivo que en
    /// iOS: el aviso de "la base se cayó a memoria" lee un `static` que no es
    /// observable, así que si la caída se descubre después del primer dibujo
    /// el aviso no sale nunca.
    init() {
        _ = BaseLocal.compartida
    }

    var body: some Scene {
        WindowGroup {
            // **El candado SUSTITUYE a la app, no la tapa.** Con un `.overlay`
            // la barra de herramientas seguía a la vista y se podía pulsar:
            // SwiftUI la sube al marco de la ventana, así que ninguna vista de
            // dentro la cubre. Medido — con la app bloqueada, el ⌘N y el
            // selector de periodo respondían. Quitando la pantalla del árbol no
            // queda nada detrás que pulsar.
            //
            // **Aquí NO hay velo del conmutador.** En iOS hace falta porque el
            // sistema fotografía la pantalla al salir para la tarjeta del
            // multitarea; macOS no guarda esa foto, y Mission Control enseña la
            // ventana en vivo —ya sustituida por el candado—.
            Group {
                if bloqueo.cerrado {
                    CandadoMac(bloqueo: bloqueo)
                        .frame(minWidth: Letra.pt(520), minHeight: Letra.pt(360))
                } else if estado.viendoBienvenida {
                    // **La bienvenida ANTES de las credenciales**, como en
                    // iOS y como en el handoff. Detrás del candado y no
                    // delante: vuelta a abrir desde Ayuda lleva el nombre de
                    // quien entró, y eso no se enseña con el Mac bloqueado.
                    BienvenidaMac(sesion: sesion) {
                        // Solo la primera vez del aparato: vuelta a abrir
                        // desde Ayuda, la bienvenida no vuelve a ofrecer nada.
                        if !PreferenciasApp.bienvenidaVista { estado.ofrecerTraerDatos = true }
                        PreferenciasApp.bienvenidaVista = true
                        withAnimation(.easeOut(duration: 0.2)) {
                            estado.viendoBienvenida = false
                        }
                    }
                    .frame(minWidth: Letra.pt(880), minHeight: Letra.pt(640))
                    .transition(.opacity)
                } else if estado.viendoTraerDatos {
                    // **«Trae tus datos», con la misma forma que la
                    // bienvenida** y en su mismo sitio: sustituye a la ventana
                    // en vez de flotar encima, como en el handoff (M1).
                    TraerDatosMac(
                        importar: {
                            estado.viendoTraerDatos = false
                            estado.pidiendoImportarAportantes = true
                        },
                        descargarPlantilla: { PlantillaImportar.guardar(.personas) },
                        despues: {
                            withAnimation(.easeOut(duration: 0.2)) { estado.viendoTraerDatos = false }
                        })
                    .frame(minWidth: Letra.pt(880), minHeight: Letra.pt(600))
                    .transition(.opacity)
                } else {
                    contenido
                }
            }
                .preferredColorScheme(prefs.tema.esquema)
                .modifier(LetraTamio(tamano: prefs.tamano))
                // Cambiar de idioma reconstruye el árbol: `L.t` son funciones
                // estáticas que cientos de vistas llaman dentro de su `body`,
                // y SwiftUI no tiene forma de saber que su resultado cambió.
                // Con el tamaño de letra, lo mismo: `Font.sistema` lee la
                // preferencia, y así no queda ninguna fuente a medio cambiar.
                .id("\(prefs.idioma.rawValue)·\(prefs.tamano.rawValue)")
                .task {
                    // La clase de protección de los archivos, lo primero: es
                    // barato y no depende de la sesión.
                    ProteccionArchivos.aplicar()
                    bloqueo.alArrancar()
                    await sesion.restaurar()
                }
                // **El candado del Mac se echa al bloquearse la pantalla, NO al
                // cambiar de app.**
                //
                // En iOS se echa al irse al fondo, y allí eso pasa cuando uno
                // guarda el teléfono. Aquí pasa cada vez que se mira el correo:
                // pedir la huella para volver a Tamio veinte veces por mañana
                // convierte el candado en un castigo, que es la misma razón por
                // la que iOS no lo echa en `.inactive`. Las dos señales de que
                // el Mac se queda solo de verdad son que se bloquee la sesión y
                // que se duerma la pantalla.
                .task { await vigilarElBloqueoDePantalla() }
        }
        // Con la letra: con «Muy grande» todo pide un cuarto más de sitio, y a
        // 1280 la tabla de Depósitos ya no cabía al lado del inspector. Solo
        // crece: con «Pequeño», una ventana más chica le quitaba sitio a la
        // tabla de Ingresos, y letra pequeña es para ver más, no menos.
        .defaultSize(width: 1280 * max(Letra.escala, 1), height: 820 * max(Letra.escala, 1))
        .commands { ComandosTamio(estado: estado, sesion: sesion) }

        // **Ventana y no hoja.** Se puede dejar abierta mientras se mira la
        // lista de detrás, que es como se captura un domingo de ofrendas.
        Window(L.t("Captura rápida", "Quick capture"), id: CapturaRapida.idVentana) {
            // Se le pasan el estado y la sesión: el primero para avisar a la
            // ventana de atrás de que relea, la segunda para firmar el rastro
            // de auditoría con quien de verdad está capturando.
            // La captura rápida es otra escena, así que el candado de la
            // ventana principal no la alcanza: el ⌥⌘N del menú la abriría con
            // la app bloqueada. Lleva el suyo.
            Group {
                if bloqueo.cerrado {
                    CandadoMac(bloqueo: bloqueo)
                } else {
                    CapturaRapida(estado: estado, sesion: sesion)
                }
            }
            .preferredColorScheme(prefs.tema.esquema)
            .modifier(LetraTamio(tamano: prefs.tamano))
            .id(prefs.tamano)
        }
        .defaultSize(width: 596 * max(Letra.escala, 1), height: 520 * max(Letra.escala, 1))
        .windowResizability(.contentSize)
    }

    /// Las dos señales de AppKit que sí significan "aquí no queda nadie". Van
    /// por el centro de notificaciones del `NSWorkspace`, que es el que las
    /// publica; el del `NotificationCenter.default` no las ve.
    private func vigilarElBloqueoDePantalla() async {
        let centro = NSWorkspace.shared.notificationCenter
        await withTaskGroup(of: Void.self) { grupo in
            for nombre in [NSWorkspace.screensDidSleepNotification,
                           NSWorkspace.sessionDidResignActiveNotification] {
                grupo.addTask { @MainActor in
                    for await _ in centro.notifications(named: nombre) {
                        bloqueo.alIrseAlFondo()
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var contenido: some View {
        #if DEBUG
        // `-mostrarAcceso YES` enseña la pantalla de acceso sin cerrar la
        // sesión: cerrarla borra la base del Mac y pide la contraseña.
        if UserDefaults.standard.bool(forKey: "mostrarAcceso") {
            puerta
        } else {
            contenidoSegunSesion
        }
        #else
        contenidoSegunSesion
        #endif
    }

    /// El panel verde (380) y el formulario caben a partir de 800.
    private var puerta: some View {
        AccesoMac(sesion: sesion, alConfigurar: {
            estado.ofrecerSuscripcion = ConfiguracionIglesiaViewModel.compartido
                .config.compraEnLaApp() == .ofrecer
            estado.ofrecerTraerDatos = true
            sesion.terminarAlta()
        })
        .frame(minWidth: Letra.pt(800), minHeight: Letra.pt(560))
    }

    /// **Con la cuenta recién creada se sigue en la puerta** hasta configurar la
    /// iglesia. Va fuera del `switch` para que sea LA MISMA vista: en otro caso
    /// se volvería a crear, y el panel se cerraría y se abriría entre un paso y
    /// el siguiente.
    private var enLaPuerta: Bool { sesion.estado == .sinSesion || sesion.configurando }

    @ViewBuilder
    private var contenidoSegunSesion: some View {
        if enLaPuerta { puerta } else { contenidoConSesion }
    }

    @ViewBuilder
    private var contenidoConSesion: some View {
        switch sesion.estado {
        case .comprobando:
            // Mientras se mira si hay sesión guardada del arranque anterior.
            ProgressView()
                .frame(minWidth: Letra.pt(520), minHeight: Letra.pt(360))

        case .sinSesion:
            EmptyView()     // `enLaPuerta`

        case .pideCodigo:
            PantallaSegundoFactor(sesion: sesion)
                .frame(minWidth: Letra.pt(520), minHeight: Letra.pt(460))

        case .autenticada:
            VentanaPrincipal()
                .sheet(isPresented: $estado.ofrecerSuscripcion, onDismiss: {
                    Task { await ofrecerTraerDatosSiToca() }
                }) {
                    HojaSuscripcion(config: ConfiguracionIglesiaViewModel.compartido.config)
                }
                // Se suscribió después, desde la franja: ahora sí puede traer
                // sus datos.
                .onChange(of: ConfiguracionIglesiaViewModel.compartido.config.nuncaSuscrita) { antes, ahora in
                    guard antes, !ahora else { return }
                    Task {
                        try? await Task.sleep(for: .seconds(1.5))
                        await ofrecerTraerDatosSiToca()
                    }
                }
                .environment(sesion)
                .environment(navegacion)
                .environment(estado)
                .task {
                    // **En este orden, y es el mismo que el de iOS.**
                    //
                    // La configuración de la iglesia primero: de ella salen el
                    // membrete, la moneda y los permisos, y hay pantallas que
                    // los leen antes de que nadie pase por Configuración. Las
                    // categorías ANTES de sincronizar, porque alimentan los
                    // selectores; y otra vez después, porque la bajada puede
                    // traer alguna nueva.
                    await ConfiguracionIglesiaViewModel.compartido.cargar()
                    await CategoriasViewModel.compartido.cargar()
                    await MotorSincronizacion.compartido.sincronizar()
                    // La iglesia, releída después de bajar: `cargar()` de
                    // arriba no vuelve a leer, y en un Mac recién estrenado se
                    // quedaba en la ficha de fábrica toda la sesión —y tocar
                    // un campo en Configuración la subía ENTERA, vaciando en el
                    // servidor lo que la iglesia ya tenía—.
                    await ConfiguracionIglesiaViewModel.compartido.recargar()
                    // Los recurrentes, DESPUÉS de bajar y como en iOS: faltaba, y
                    // en una iglesia que solo usa el Mac la renta no se
                    // registraba nunca.
                    await Self.recurrentesAlDia(estado)
                    // La tienda: compras pendientes de avisar y renovaciones (`SuscripcionApple`).
                    SuscripcionApple.compartido.empezar()
                    await CategoriasViewModel.compartido.cargar()
                    // **Y ahora se avisa a las pantallas.** La sincronización
                    // escribe en la base por debajo; sin esto, una tabla que
                    // cargó mientras bajaban los datos se queda enseñando lo
                    // que había antes —en un Mac recién estrenado, nada— hasta
                    // que alguien cambia de sección y vuelve.
                    estado.recargar()
                    await ofrecerTraerDatosSiToca()
                }
                // **Y otra vez cada vez que la app vuelve al frente.**
                //
                // Esto existía en iOS (`onChange(of: fase)` con `.active`) y
                // aquí no. Con una sola vuelta, la del arranque, lo capturado
                // se quedaba en el `outbox` hasta que alguien cerrara y
                // abriera la app —medido: `intentos = 0`, o sea que ni se
                // intentaba—. Una ventana de Mac se queda abierta días, así
                // que eso es un domingo entero de ofrendas sin salir de aquí.
                .task {
                    let vueltas = NotificationCenter.default.notifications(
                        named: NSApplication.didBecomeActiveNotification)
                    for await _ in vueltas {
                        await MotorSincronizacion.compartido.sincronizar()
                        // Lo mismo que hace iOS al volver al frente: un permiso
                        // o un pastor cambiado desde otro aparato se nota aquí.
                        await ConfiguracionIglesiaViewModel.compartido.recargar()
                        // La ventana del Mac pasa días abierta: el mes puede
                        // terminar sin que nadie vuelva a arrancar la app.
                        await Self.recurrentesAlDia(estado)
                        estado.recargar()
                    }
                }
                // **Y cada tres minutos mientras la ventana se vea.**
                //
                // Volver al frente no basta cuando la ventana ya está al
                // frente: el 28-sep el iPad subió una ofrenda de $80 un minuto
                // después de que el Mac entrara, y el Mac no la enseñó hasta
                // que alguien cambió de app y volvió. Un tesorero con el Mac
                // abierto y la secretaria anotando en el iPad es el domingo
                // normal. Tapada o escondida no se sincroniza: nadie la mira,
                // y al volver al frente ya corre la vuelta de arriba.
                .task {
                    while !Task.isCancelled {
                        try? await Task.sleep(for: .seconds(180))
                        guard !Task.isCancelled,
                              NSApp.occlusionState.contains(.visible),
                              !bloqueo.cerrado else { continue }
                        let antes = await huellaDeLaBajada()
                        await MotorSincronizacion.compartido.sincronizar()
                        // Releer solo si bajó algo: `recargar()` vuelve a
                        // cargar las catorce pantallas, y hacerlo cada tres
                        // minutos sin motivo es trabajo tirado.
                        guard await huellaDeLaBajada() != antes else { continue }
                        await ConfiguracionIglesiaViewModel.compartido.recargar()
                        estado.recargar()
                    }
                }
        }
    }

    /// De una en una: al arrancar, la app también «vuelve al frente», y dos
    /// pasadas a la vez pedirían dos folios para la misma renta.
    @MainActor private static var registrandoRecurrentes = false
    @MainActor private static func recurrentesAlDia(_ estado: EstadoVentana) async {
        guard !registrandoRecurrentes else { return }
        registrandoRecurrentes = true
        defer { registrandoRecurrentes = false }
        // Lo cerrado, leído ya: en un mes cerrado no se registra solo.
        CandadoDeMeses.compartido.recordar()
        guard await MaterializadorRecurrentes.alDia().generados > 0 else { return }
        estado.recargar()
        await MotorSincronizacion.compartido.sincronizar()
    }

    /// Los cursores de la bajada, juntos. Solo se mueven cuando baja algo del
    /// servidor, así que si no cambian, no hay nada nuevo que enseñar.
    private func huellaDeLaBajada() async -> String? {
        try? await BaseLocal.compartida.cola.read { db in
            try String.fetchOne(db, sql: """
                select group_concat(entidad || '=' || cursor, ';')
                from (select entidad, cursor from syncEstado order by entidad)
                """)
        }
    }

    /// **La invitación solo con el padrón VACÍO y ya bajado**, y solo a quien
    /// puede dar de alta personas (`administraPadron`: administrador y
    /// secretaria, y el tesorero en el plan solo Tesorería). Se mira después
    /// de la primera sincronización, que es cuando «vacío» significa vacío.
    /// Si la bajada falló —sin conexión en el primer arranque—, no se ofrece:
    /// un padrón vacío por no haber bajado no es un padrón vacío, y mejor no
    /// invitar que invitar a duplicar a toda la iglesia.
    @MainActor
    private func ofrecerTraerDatosSiToca() async {
        // En solo lectura no se importa: la promesa espera a que se suscriba.
        guard estado.ofrecerTraerDatos, !SoloLectura.activo, !estado.ofrecerSuscripcion else { return }
        estado.ofrecerTraerDatos = false
        guard !MotorSincronizacion.compartido.haFallado,
              MotorSincronizacion.compartido.ultimaSincronizacion != nil,
              Permisos.vigentes(sesion).administraPadron,
              let todos = try? await repositorioMiembros().lista(filtro: .todos),
              todos.isEmpty else { return }
        withAnimation(.easeOut(duration: 0.2)) { estado.viendoTraerDatos = true }
    }
}

// MARK: - El tamaño de letra de Tamio en el Mac

/// **«Tamaño del texto» de Configuración, de verdad** (1-nov). En iOS lo hace
/// `dynamicTypeSize`, pero en macOS eso no agranda nada, y además el Mac pone
/// casi todas sus letras en puntos fijos (`.system(size: 13)`), como manda el
/// handoff. Así que el tamaño se aplica multiplicando esos puntos: cada
/// `.sistema(size:)` es el `.system(size:)` de siempre por esta escala.
///
/// **Lo que va al papel NO la usa** (`HojaDeInforme`, `HojaCarta` y las hojas
/// de `Tamio/Support`): un PDF sale igual con cualquier tamaño de pantalla.
extension PreferenciasApp.Tamano {
    var escalaMac: CGFloat {
        switch self {
        case .pequeno:   return 0.85
        case .compacto:  return 0.92
        case .normal:    return 1
        case .grande:    return 1.12
        case .muyGrande: return 1.25
        }
    }
}

/// La escala de ahora y los puntos ya escalados, para lo que no es letra pero
/// tiene que crecer con ella: anchos de columna, altos de fila.
enum Letra {
    static var escala: CGFloat { PreferenciasApp.compartidas.tamano.escalaMac }
    static func pt(_ puntos: CGFloat) -> CGFloat { puntos * escala }
}

extension TableColumn {
    /// `.width(min:ideal:max:)` con la letra: solo crece el MÁXIMO. `Table`
    /// nace con la suma de los ideales y no la encoge, así que escalando el
    /// ideal (o el mínimo), con «Muy grande» y el inspector abierto la tabla se
    /// salía por la derecha —el Monto de Depósitos, el Saldo de Fondos—. Con el
    /// ideal del diseño cabe como en «Normal»; lo que no quepa en una celda sale
    /// con «…», como en cualquier tabla del Mac, y la columna se puede ensanchar.
    func anchoTamio(min: CGFloat? = nil, ideal: CGFloat? = nil, max: CGFloat? = nil) -> TableColumn {
        width(min: min, ideal: ideal, max: max.map(Letra.pt))
    }

    func anchoTamio(_ ancho: CGFloat) -> TableColumn { width(Letra.pt(ancho)) }
}

extension Font {
    /// `.system(size:weight:design:)` con el tamaño de letra de Tamio. Lee la
    /// preferencia al construirse, dentro del `body`: Observation redibuja la
    /// vista cuando cambia (y la raíz, además, se reconstruye con el `.id`).
    static func sistema(size: CGFloat, weight: Font.Weight = .regular, design: Font.Design? = nil) -> Font {
        .system(size: Letra.pt(size), weight: weight, design: design)
    }
}

/// Lo que no lleva fuente propia —un `Text` suelto, un campo, un menú— toma la
/// del sistema, 13 puntos en el Mac: se pone escalada en la raíz. Y con
/// «Grande» y «Muy grande», los controles crecen también, o la letra no cabría
/// en los botones y los selectores.
private struct LetraTamio: ViewModifier {
    let tamano: PreferenciasApp.Tamano

    func body(content: Content) -> some View {
        content
            .font(.sistema(size: 13))
            .controlTamio(.regular)
    }
}

extension View {
    /// **Los controles, un escalón arriba o abajo con la letra.** Los botones y
    /// selectores de macOS no hacen caso a `.font`: su letra la pone el
    /// `controlSize`. Con «Grande» y «Muy grande» suben un escalón, con
    /// «Pequeño» bajan uno, partiendo del tamaño que pidió cada pantalla.
    func controlTamio(_ base: ControlSize) -> some View {
        let escalones: [ControlSize] = [.mini, .small, .regular, .large, .extraLarge]
        let escala = Letra.escala
        let i = escalones.firstIndex(of: base) ?? 2
        let paso = escala > 1 ? 1 : (escala < 0.9 ? -1 : 0)
        return controlSize(escalones[min(max(i + paso, 0), escalones.count - 1)])
    }
}
