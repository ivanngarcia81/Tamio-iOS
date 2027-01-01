import SwiftUI

// MARK: - La piel de la puerta

/// **El verde de la puerta de Tamio, fijo y escrito a mano.**
///
/// Los tres tonos del degradado no salen del catálogo, y no es un descuido:
/// `Paleta.brand` cambia con el modo del sistema —#157A4B en claro y #2FBF71
/// en oscuro— y estas pantallas van SIEMPRE sobre el mismo verde oscuro, con
/// letra blanca encima. Sacarlos del catálogo dejaría la bienvenida en verde
/// chillón para media base de usuarios y el blanco sin contraste sobre él.
///
/// El del medio SÍ es el `TamioBrand` claro, letra por letra: es el verde de
/// la marca, y el degradado solo lo aclara arriba y lo apaga abajo.
enum Marca {
    static let verdeAlto = Color(red: 0x1E / 255, green: 0x95 / 255, blue: 0x60 / 255)
    static let verde     = Color(red: 0x15 / 255, green: 0x7A / 255, blue: 0x4B / 255)
    static let verdeHondo = Color(red: 0x0E / 255, green: 0x5B / 255, blue: 0x3A / 255)
}

extension Font {

    /// **El tamaño del diseño, pero escalando con Dynamic Type.**
    ///
    /// `Font.system(size:)` es un tamaño FIJO: no se mueve por mucho que el
    /// usuario suba la letra en Ajustes. La bienvenida y el acceso estaban
    /// escritas así entera —doce tamaños a mano, ni un `relativeTo` ni un
    /// `ScaledMetric`—, y medido con la app corriendo en AX1 los rótulos daban
    /// exactamente el mismo alto que en tamaño normal: el título 81.3 pt, el
    /// botón 56.0, "Tamio" 52.7. O sea que **la puerta de la app era la única
    /// pantalla que ignoraba el ajuste**, y justo la primera que ve alguien que
    /// lo tiene puesto porque le hace falta.
    ///
    /// `UIFontMetrics` devuelve ese mismo tamaño escalado por la categoría
    /// vigente, así que a tamaño normal el diseño no se mueve ni un píxel y a
    /// partir de ahí crece. El `relativeTo` dice CON QUÉ escala: los estilos
    /// grandes crecen menos que los pequeños, y usar `.body` para todo haría
    /// que un titular de 44 pt se disparara.
    static func escalada(_ tamano: CGFloat,
                         weight peso: Font.Weight = .regular,
                         relativeTo estilo: UIFont.TextStyle) -> Font {
        .system(size: UIFontMetrics(forTextStyle: estilo).scaledValue(for: tamano),
                weight: peso)
    }
}

/// **El fondo de la bienvenida y del acceso: un degradado y tres halos.**
///
/// Va aparte porque lo comparten las dos pantallas, y tienen que compartirlo:
/// quien pasa el recorrido cae en el acceso, y quien ya lo pasó abre la app
/// directo en el acceso. Si el fondo no fuera EL MISMO, la segunda vez que se
/// abre Tamio la puerta sería otra pantalla distinta.
///
/// Los halos son `RadialGradient` que se apagan a transparente, no círculos
/// difuminados: un `.blur` sobre un círculo sólido cuesta una pasada de
/// desenfoque en cada cuadro, y dos de ellos se mueven.
struct FondoMarca: View {
    /// El paso de la bienvenida: cada halo se corre en horizontal con él
    /// (−18, +12 y −26 pt por paso) y el verde «acompaña» el deslizamiento.
    /// El acceso no lo pasa y se queda en 0, que es donde la bienvenida los
    /// devuelve al salir.
    var paso: Int = 0
    /// Los halos florecen al abrir (escala 0,6 → 1 y opacidad): solo la
    /// bienvenida, con su intro de marca.
    var florece = false

    /// Los dos halos que respiran. Se apaga en las capturas y en las pruebas
    /// de interfaz, donde una animación infinita deja a XCUITest esperando
    /// para siempre a que la pantalla se quede quieta.
    @Environment(\.accessibilityReduceMotion) private var menosMovimiento
    @State private var flotando = false
    @State private var abierto = false

    private var desplegado: Bool { abierto || !florece || menosMovimiento }
    private var corrimiento: CGFloat { menosMovimiento ? 0 : CGFloat(paso) }

    var body: some View {
        LinearGradient(stops: [.init(color: Marca.verdeAlto, location: 0),
                               .init(color: Marca.verde, location: 0.48),
                               .init(color: Marca.verdeHondo, location: 1)],
                       startPoint: UnitPoint(x: 0.42, y: 0),
                       endPoint: UnitPoint(x: 0.58, y: 1))
            // **`overlay` y no un `ZStack`, y `clipped()` detrás.** Los halos
            // miden 520 y salen del borde a propósito; en un `ZStack` eso hace
            // crecer al ZStack hasta caber los tres, y el fondo arrastraba
            // consigo el ancho de la pantalla entera — el título de la
            // bienvenida salía cortado por los dos lados. Un `overlay` mide lo
            // que mide el degradado y `clipped()` recorta lo que asoma.
            .overlay {
                halo(Color(red: 0.47, green: 1, blue: 0.75), opacidad: 0.38, lado: 460)
                    .modifier(Florecer(desplegado: desplegado))
                    .offset(x: -190 - 18 * corrimiento, y: -230)
                    .animation(.timingCurve(0.22, 0.8, 0.24, 1, duration: 1.1), value: paso)
                    .offset(y: flotando ? -10 : 0)
                    .animation(vaivén(11), value: flotando)

                halo(Color(red: 0.08, green: 0.35, blue: 0.24), opacidad: 0.55, lado: 520)
                    .modifier(Florecer(desplegado: desplegado))
                    .offset(x: 200 + 12 * corrimiento, y: 330)
                    .animation(.timingCurve(0.22, 0.8, 0.24, 1, duration: 1.1), value: paso)

                halo(.white, opacidad: 0.16, lado: 300)
                    .modifier(Florecer(desplegado: desplegado))
                    .offset(x: 190 - 26 * corrimiento, y: 60)
                    .animation(.timingCurve(0.22, 0.8, 0.24, 1, duration: 1.1), value: paso)
                    .offset(y: flotando ? -10 : 0)
                    .animation(vaivén(14), value: flotando)
            }
            .clipped()
            .ignoresSafeArea()
            .onAppear {
                guard !menosMovimiento else { return }
                guard florece else { flotando = true; return }
                withAnimation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 1.8)) { abierto = true }
                // El vaivén, DESPUÉS de florecer: su `.animation` envuelve
                // también la escala, y si arrancaran en el mismo cuadro el
                // florecer se repetiría para siempre con el vaivén.
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { flotando = true }
            }
    }

    private struct Florecer: ViewModifier {
        let desplegado: Bool
        func body(content: Content) -> some View {
            content
                .scaleEffect(desplegado ? 1 : 0.6)
                .opacity(desplegado ? 1 : 0)
        }
    }

    private func halo(_ color: Color, opacidad: Double, lado: CGFloat) -> some View {
        RadialGradient(colors: [color.opacity(opacidad), color.opacity(0)],
                       center: .center, startRadius: 0, endRadius: lado * 0.34)
            .frame(width: lado, height: lado)
    }

    private func vaivén(_ segundos: Double) -> Animation {
        .easeInOut(duration: segundos).repeatForever(autoreverses: true)
    }
}

/// **El vidrio de la puerta: blanco translúcido con un filo de luz arriba.**
///
/// **No es `glassEffect`, y la excepción está medida.** El cristal de iOS 26
/// se adapta a lo que tiene detrás, y sobre este verde no se adapta igual en
/// los dos aparatos: la misma baldosa, con el mismo código, sale blanca
/// esmerilada en el iPhone 17 Pro y verde oscura en el iPad Pro 13". Para la
/// barra de una pantalla de la app eso da igual y hasta es lo que se quiere;
/// para la PUERTA no, porque es lo primero que se ve de Tamio y no puede
/// cambiar de identidad según el aparato desde el que se mire.
///
/// Así que el vidrio se pinta: un degradado de blanco al 34 % → 14 %, y
/// encima el filo —blanco al 55 % arriba, al 12 % abajo— que es lo que hace
/// que se lea como una pieza con grosor y no como una mancha clara.
struct VidrioMarca: ViewModifier {
    var radio: CGFloat = 28
    var opacidadAlta: Double = 0.34
    var opacidadBaja: Double = 0.14
    var sombra: Bool = true

    func body(content: Content) -> some View {
        content
            .background {
                RoundedRectangle(cornerRadius: radio, style: .continuous)
                    .fill(LinearGradient(colors: [.white.opacity(opacidadAlta),
                                                  .white.opacity(opacidadBaja)],
                                         startPoint: .topLeading,
                                         endPoint: .bottomTrailing))
                    .overlay {
                        RoundedRectangle(cornerRadius: radio, style: .continuous)
                            .strokeBorder(LinearGradient(colors: [.white.opacity(0.55),
                                                                  .white.opacity(0.12)],
                                                         startPoint: .top,
                                                         endPoint: .bottom),
                                          lineWidth: 1.5)
                    }
                    .shadow(color: .black.opacity(sombra ? 0.35 : 0), radius: 15, x: 0, y: 14)
            }
    }
}

extension View {
    func vidrioMarca(radio: CGFloat = 28,
                     alta: Double = 0.34, baja: Double = 0.14,
                     sombra: Bool = true) -> some View {
        modifier(VidrioMarca(radio: radio, opacidadAlta: alta,
                             opacidadBaja: baja, sombra: sombra))
    }
}

/// La baldosa que lleva el icono de cada diapositiva, y el logo en la puerta.
struct BaldosaCristal<Contenido: View>: View {
    var lado: CGFloat = 92
    var radio: CGFloat = 28
    var alta: Double = 0.34
    var baja: Double = 0.14
    @ViewBuilder var contenido: Contenido

    var body: some View {
        contenido
            .frame(width: lado, height: lado)
            .vidrioMarca(radio: radio, alta: alta, baja: baja)
    }
}

/// El botón blanco de la marca: relleno blanco y letra verde honda.
///
/// **Se invierte sobre el verde**, que es lo que el web tuvo que resolver
/// también: un botón verde sobre fondo verde no se ve.
struct BotonMarca: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.escalada(18, weight: .semibold, relativeTo: .headline))
            .foregroundStyle(Marca.verdeHondo)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(.white, in: .rect(cornerRadius: 28))
            // Sin sombra: Iván la quitó el 23-sep. Sobre el verde, el blanco
            // ya se separa solo, y la mancha oscura debajo ensuciaba la puerta.
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

/// El botón secundario: cristal sobre el verde, letra blanca.
struct BotonMarcaCristal: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.escalada(18, weight: .medium, relativeTo: .headline))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 56)
            .vidrioMarca(radio: 28, alta: 0.26, baja: 0.14, sombra: false)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

/// **Los dos botones del pie de la bienvenida, en cristal de verdad.**
///
/// Iban pintados (`BotonMarca` y `BotonMarcaCristal`, que siguen en la puerta
/// de acceso). Iván los pidió de Liquid Glass el 23-sep, después de ver el
/// carril de idiomas: sobre este verde el cristal sale verde menta y SE VE IGUAL
/// en el iPhone y en el iPad —medido en los dos simuladores—, así que la letra
/// va en verde hondo, que en blanco sobre menta no se lee. El principal lleva el
/// cristal teñido de blanco para seguir siendo el que se pulsa.
struct BotonBienvenidaCristal: ButtonStyle {
    var principal = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.escalada(18, weight: principal ? .semibold : .medium, relativeTo: .headline))
            .foregroundStyle(Marca.verdeHondo)
            .frame(maxWidth: .infinity, minHeight: 56)
            .contentShape(.capsule)
            .glassEffect(principal ? .regular.tint(.white.opacity(0.85)).interactive()
                                   : .regular.interactive(),
                         in: .capsule)
    }
}

// MARK: - Bienvenida

/// **Lo primero que ve alguien que abre Tamio, antes de las credenciales.**
///
/// Cuatro diapositivas que dicen para qué sirve la app, y después el acceso.
/// Los textos son los del `Welcome.tsx` del app web —los mismos títulos y los
/// mismos párrafos, ya escritos en los dos idiomas— para que las dos apps se
/// presenten igual.
///
/// **Dos de los cuatro se separan del web a propósito**, y conviene saber por
/// qué antes de "arreglarlo" devolviéndolos:
///
/// - La tercera dice *Membresía y secretaría* y no *Miembros y constancias*.
///   En iOS la secretaría entera existe —fichas, asistencia, cartas, actas con
///   folio, agenda—; prometer solo el directorio y la constancia anual vende
///   menos de lo que hay.
/// - La cuarta empieza por *Funciona sin señal y sincroniza al volver*. Eso es
///   de esta app y el web no lo tiene: el web ES el servidor. Es también lo
///   que más se pregunta de una app de iglesia, donde el salón suele estar en
///   un sótano sin cobertura.
///
/// Si un día el web adopta estos dos textos, se borra este párrafo y vuelven a
/// ser el mismo cuatro a cuatro.
///
/// **Solo el recorrido, no el formulario.** El `Welcome` del web termina
/// pidiendo nombre de iglesia, ciudad y moneda; aquí eso no cabe todavía,
/// porque en iOS no se sabe NADA de la iglesia antes de entrar: las políticas
/// RLS exigen `auth.uid()`. Esa mitad es `ConfiguracionInicialView`, y va
/// después del acceso.
///
/// **El selector de idioma va en la primera diapositiva**, como en el web, y
/// por un motivo que no es de adorno: quien abre la app en un idioma que no
/// lee necesita poder salir de él antes de que se le pida nada. Es la única
/// pantalla de la app donde el idioma se puede cambiar sin haber entrado.
struct BienvenidaView: View {
    /// Se llama al terminar o al omitir. Quien manda la bandera es la raíz.
    let alTerminar: () -> Void

    @State private var paso = 0
    @State private var prefs = PreferenciasApp.compartidas
    @Environment(\.horizontalSizeClass) private var claseAncho
    /// **Con «Reducir movimiento» no hay nada de lo animado** (16-nov, el
    /// diseño «Bienvenida animada»): ni intro, ni bucles, ni paralaje. Todo
    /// sale en su sitio final desde el primer cuadro.
    @Environment(\.accessibilityReduceMotion) private var menosMovimiento

    /// iPad, o iPhone en apaisado: hay altura de sobra y el bloque se centra.
    private var anchoRegular: Bool { claseAncho == .regular }

    // MARK: El movimiento (diseño «Tamio iOS · Bienvenida animada», 16-nov)
    //
    // **Los tiempos son los del prototipo, copiados de su CSS**: retrasos,
    // duraciones y las mismas curvas de Bézier (`CurvaBezier`). Por eso las
    // piezas no van con `.animation` de SwiftUI sino con un reloj: cada
    // diapositiva guarda cuándo se activó y `TimelineView` pinta cada pieza
    // en el punto de su curva. Así el escalonado se reinicia exacto en cada
    // paso, que es lo que pide el diseño, y el reloj se PARA en cuanto todo
    // llegó a su sitio (`quietas`): sin cuadros de más ni una pantalla que
    // XCUITest no ve nunca quieta.

    private enum Fase { case intro, sale, lista }
    /// La intro de marca sale una vez: la bienvenida entera solo se ve
    /// mientras `bienvenidaVista` es falso.
    @State private var fase: Fase = .intro
    @State private var introDesde = Date()
    /// Cuándo se activó cada diapositiva. Sin fecha, la diapositiva espera
    /// escondida su entrada.
    @State private var inicios: [Int: Date] = [:]
    /// Las que ya acabaron su entrada y sus bucles: su reloj está parado.
    @State private var quietas: Set<Int> = []
    @State private var saliendo = false

    private var enLista: Bool { menosMovimiento || fase == .lista }

    private struct Diapositiva {
        let titulo: String
        let texto: String
    }

    /// Los iconos ya no son SF Symbols: son los dibujos animados del diseño
    /// (`IconoBienvenida`), uno por diapositiva y en el mismo orden.
    private var diapositivas: [Diapositiva] {
        [.init(titulo: L.t("Las finanzas de tu iglesia, claras",
                           "Your church finances, made clear"),
               texto: L.t("Registra ingresos y gastos en segundos, con categorías, métodos de pago y comprobantes adjuntos. El inicio te muestra el balance del mes de un vistazo.",
                          "Record income and expenses in seconds, with categories, payment methods and attached receipts. The home screen shows the month's balance at a glance.")),
         .init(titulo: L.t("Reportes profesionales en PDF",
                           "Professional PDF reports"),
               texto: L.t("Estado financiero mensual, reporte anual y registros imprimibles — con folio de auditoría, firma del tesorero y el logo de tu iglesia. Listos para la asamblea.",
                          "Monthly financial statement, annual report and printable registers — with audit folio, treasurer's signature and your church logo. Assembly-ready.")),
         .init(titulo: L.t("Membresía y secretaría, al día",
                           "Membership and secretariat, up to date"),
               texto: L.t("Fichas de miembros, asistencia, cartas y actas con folio propio, agenda de servicios y actividades. Cada dato con el permiso de su rol.",
                          "Member records, attendance, letters and minutes with their own folio, service and activity calendar. Every piece of data behind its role's permission.")),
         .init(titulo: L.t("Tus datos, seguros y portables",
                           "Your data, safe and portable"),
               texto: L.t("Funciona sin señal y sincroniza al volver. Importa desde CSV a tu gente y los meses anteriores, exporta todo cuando quieras y guarda respaldos cifrados.",
                          "Works with no signal and syncs when it comes back. Import your people and past months from CSV, export everything whenever you want and keep encrypted backups."))]
    }

    private var esUltima: Bool { paso == diapositivas.count - 1 }

    var body: some View {
        ZStack {
            // El verde acompaña el deslizamiento (paralaje) y, al salir hacia
            // el acceso, los halos vuelven a su sitio: el acceso los tiene ahí.
            FondoMarca(paso: saliendo ? 0 : paso, florece: true)

            VStack(spacing: 0) {
                // El recorrido, en un `TabView` de página: el gesto de deslizar
                // sale gratis y es el que la gente ya intenta. Los puntos
                // propios van abajo con los botones, así que se apagan los del
                // sistema — quedarían dos filas de puntos.
                TabView(selection: $paso) {
                    ForEach(Array(diapositivas.enumerated()), id: \.offset) { i, d in
                        diapositiva(d, indice: i).tag(i)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))

                pie
            }
            // Durante la intro, el recorrido espera escondido; al salir hacia
            // el acceso sube 14 pt y se apaga (diseño, punto 4).
            .opacity(enLista && !saliendo ? 1 : 0)
            .offset(y: saliendo ? -14 : 0)
            .allowsHitTesting(enLista && !saliendo)

            if !enLista { intro }
        }
        // Blanco sobre el verde de marca: es una pantalla de presentación, no
        // una lista de Ajustes, y aquí el color es el fondo y no un acento.
        .foregroundStyle(.white)
        // Esta pantalla ES la marca; que herede el modo oscuro del sistema
        // dejaría el verde con texto gris encima.
        .preferredColorScheme(.dark)
        .task { await correrIntro() }
        .onChange(of: paso) { activar(paso) }
    }

    // MARK: La intro de marca

    /// Logo con resorte y una onda detrás, «Tamio» letra por letra y el lema.
    /// Unos 2,5 s; un toque la salta.
    private var intro: some View {
        TimelineView(.animation(paused: fase != .intro)) { ctx in
            let r = Reloj(t: ctx.date.timeIntervalSince(introDesde))
            let onda = r.p(0.25, 1.6, .onda)
            let logo = r.p(0, 1, .logo)
            VStack(spacing: 0) {
                ZStack {
                    RoundedRectangle(cornerRadius: 34, style: .continuous)
                        .strokeBorder(.white.opacity(0.7), lineWidth: 2)
                        .scaleEffect(0.7 + 1.9 * onda)
                        .opacity(0.55 * (1 - onda))
                    Image("LogoTamio")
                        .resizable()
                        .scaledToFill()
                        .frame(width: 112, height: 112)
                        .clipShape(.rect(cornerRadius: 30, style: .continuous))
                        .shadow(color: .black.opacity(0.32), radius: 18, x: 0, y: 16)
                        .blur(radius: 8 * max(0, 1 - logo))
                        .scaleEffect(0.55 + 0.45 * logo)
                        .offset(y: 10 * (1 - logo))
                        .opacity(min(max(logo, 0), 1))
                }
                .frame(width: 112, height: 112)
                .padding(.bottom, 26)

                HStack(spacing: 0) {
                    ForEach(Array("Tamio".enumerated()), id: \.offset) { i, letra in
                        Text(String(letra))
                            .subiendo(r.p(0.55 + 0.06 * Double(i), 0.55, .sube))
                    }
                }
                .font(.escalada(44, weight: .bold, relativeTo: .largeTitle))
                .tracking(-1.6)

                Text(L.t("Tesorería · Secretaría", "Treasury · Secretariat"))
                    .font(.escalada(15, weight: .medium, relativeTo: .subheadline))
                    .tracking(0.2)
                    .foregroundStyle(.white.opacity(0.82))
                    .padding(.top, 12)
                    .subiendo(r.p(0.95, 0.6, .sube))
            }
        }
        .scaleEffect(fase == .intro ? 1 : 1.06)
        .opacity(fase == .intro ? 1 : 0)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(.rect)
        .onTapGesture { salirDeIntro() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Tamio")
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(L.t("Toca para continuar.", "Tap to continue."))
    }

    private func correrIntro() async {
        guard !menosMovimiento, fase == .intro else { activar(paso); return }
        introDesde = Date()
        try? await Task.sleep(for: .seconds(2.1))
        salirDeIntro()
    }

    private func salirDeIntro() {
        guard fase == .intro else { return }
        withAnimation(.easeInOut(duration: 0.45)) { fase = .sale }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(0.45))
            withAnimation(.easeOut(duration: 0.45)) { fase = .lista }
            activar(paso)
        }
    }

    /// Cuánto dura todo lo de cada diapositiva, bucles incluidos (tres vueltas;
    /// ver `IconoBienvenida`). Pasado eso el reloj se para.
    private func duracion(_ i: Int) -> Double { [8.6, 2.4, 11.5, 15.4][min(i, 3)] }

    private func activar(_ i: Int) {
        guard !menosMovimiento else { return }
        let ahora = Date()
        inicios[i] = ahora
        quietas.remove(i)
        let otras = inicios.keys.filter { $0 != i }
        Task { @MainActor in
            // Las otras se esconden otra vez para su próxima entrada, pero
            // cuando ya salieron de la pantalla: si no, se apagarían a media
            // pasada de página.
            try? await Task.sleep(for: .seconds(0.6))
            for o in otras where o != paso { inicios[o] = nil; quietas.remove(o) }
            try? await Task.sleep(for: .seconds(duracion(i) - 0.6))
            if inicios[i] == ahora { quietas.insert(i) }
        }
    }

    private func terminar() {
        guard !saliendo else { return }
        guard !menosMovimiento else { alTerminar(); return }
        withAnimation(.easeInOut(duration: 0.45)) { saliendo = true }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(0.45))
            alTerminar()
        }
    }

    // MARK: Cada diapositiva

    /// **Alineada a la izquierda y no centrada.** Un párrafo de cuatro líneas
    /// centrado obliga al ojo a buscar dónde empieza cada renglón; el título
    /// grande de iOS 26 nace pegado al margen y el texto tiene que seguirlo.
    private func diapositiva(_ d: Diapositiva, indice i: Int) -> some View {
        let inicio = inicios[i]
        let quieta = menosMovimiento || quietas.contains(i)
        // **Se puede desplazar, pero solo si hace falta.**
        // `.scrollBounceBehavior(.basedOnSize)` deja la diapositiva quieta
        // mientras el contenido cabe —que es siempre a tamaño normal, y ahí no
        // cambia ni un píxel—, y la vuelve desplazable en cuanto no cabe. Sin
        // esto, al hacer que la tipografía escalara, en AX1 el pie del selector
        // de idioma —"«Automatic» usa el idioma del sistema"— se quedaba fuera
        // de la página y no había forma de llegar a él.
        // **El alto de la página, para poder centrar dentro del `ScrollView`.**
        // Centrar con `Spacer` no funciona aquí: un `ScrollView` propone a su
        // contenido el alto IDEAL, y el ideal de un `Spacer(minLength: 0)` es
        // cero. Los dos espaciadores que había colapsaban, y con ellos el
        // `padding(.top, 0)` del iPad dejaba la baldosa pegada al techo —
        // justo lo contrario de lo que dice el comentario de abajo. Es el
        // mismo remedio que ya usa `AccesoView`: se mide la página y se pide
        // ese alto como mínimo, así el `alignment` sí tiene hueco que repartir
        // y el desplazamiento sigue apareciendo en cuanto el texto no cabe.
        return GeometryReader { g in
        ScrollView {
        TimelineView(.animation(paused: quieta || inicio == nil)) { ctx in
            // Quieta = todo en su sitio final. Sin fecha = antes de su entrada.
            let r = Reloj(t: quieta ? 1000 : inicio.map { ctx.date.timeIntervalSince($0) } ?? 0)
            let baldosa = r.p(0, 0.75, .baldosa)
            VStack(alignment: .leading, spacing: 0) {
                BaldosaCristal {
                    IconoBienvenida(cual: i, reloj: r, quieto: menosMovimiento)
                }
                // El destello de luz que cruza el vidrio a los 0,45 s.
                .overlay { destello(r.p(0.45, 1, .salida)) }
                .scaleEffect(0.8 + 0.2 * baldosa)
                .offset(y: 12 * (1 - baldosa))
                .opacity(min(max(baldosa, 0), 1))
                .padding(.bottom, 34)

                Text(d.titulo)
                    .font(.escalada(34, weight: .bold, relativeTo: .largeTitle))
                    .tracking(-1)
                    .lineSpacing(-2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 14)
                    .subiendo(r.p(0.12, 0.6, .sube))

                Text(d.texto)
                    .font(.escalada(17, relativeTo: .body))
                    .lineSpacing(3)
                    .foregroundStyle(.white.opacity(0.86))
                    .fixedSize(horizontal: false, vertical: true)
                    .subiendo(r.p(0.22, 0.6, .sube))

                if i == 0 {
                    selectorIdioma
                        .padding(.top, 26)
                        .subiendo(r.p(0.34, 0.6, .sube))
                }
            }
            // **En el teléfono el bloque arranca a un tercio de la altura, como en
            // la maqueta; en el iPad se centra.** No es un capricho: la maqueta
            // está dibujada sobre 852 puntos de alto y ahí 132 deja el título
            // donde cae la mirada, pero sobre los 1366 de un iPad Pro los mismos
            // 132 dejan el texto pegado al borde de arriba y mil puntos de verde
            // vacío debajo. Se comprobó en el simulador de los dos.
            //
            // No se centra en el teléfono porque la primera diapositiva —la del
            // selector de idioma— es más alta que las otras tres, y centrando se
            // veía saltar el título al pasar de la primera a la segunda. En el
            // iPad ese salto también existe, pero sobre tanto hueco no se nota.
            .padding(.top, anchoRegular ? 0 : 132)
            .padding(.horizontal, 28)
            .frame(maxWidth: 560, alignment: .leading)
            .frame(maxWidth: .infinity)
            .frame(minHeight: g.size.height, alignment: anchoRegular ? .center : .top)
        }
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.hidden)
        }
    }

    /// Una franja de luz diagonal que cruza la baldosa de izquierda a derecha.
    private func destello(_ avance: Double) -> some View {
        GeometryReader { g in
            LinearGradient(colors: [.white.opacity(0), .white.opacity(0.55), .white.opacity(0)],
                           startPoint: .leading, endPoint: .trailing)
                .frame(width: g.size.width * 0.4, height: g.size.height * 1.4)
                .rotationEffect(.degrees(18))
                .offset(x: g.size.width * (-0.6 + 1.9 * avance), y: -g.size.height * 0.2)
                .opacity(avance > 0 && avance < 1 ? 1 : 0)
        }
        .clipShape(.rect(cornerRadius: 28, style: .continuous))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// El mismo sitio que en el web: la primera diapositiva.
    ///
    /// **Cápsulas propias y no un `Picker(.segmented)`**, por la razón que ya
    /// está escrita en el §0 del traspaso: un segmentado no es de cristal ni
    /// es transparente, dibuja el fondo opaco de UIKit. Sobre el verde de
    /// marca eso dejaba "Español" y "English" en gris oscuro sobre verde
    /// oscuro, ilegibles — se vio en la primera corrida, no leyendo el código.
    ///
    /// El carril SÍ es de cristal, y las tres cápsulas van dentro: elegida en
    /// blanco con letra verde, las otras dos transparentes con letra blanca.
    private var selectorIdioma: some View {
        // Centrado bajo el texto, pedido por Iván el 23-sep: compacto y a la
        // izquierda parecía una etiqueta suelta del párrafo.
        VStack(alignment: .center, spacing: 10) {
            // **Compacto, a lo ancho de su texto.** Iba de lado a lado con
            // cápsulas de 40 pt y pesaba tanto como "Siguiente": se leía como
            // el paso que había que dar, cuando es una salida para quien no
            // entiende el idioma. Iván pidió los botones más pequeños el
            // 23-sep; se quedan en 32 pt de alto, que se siguen pulsando.
            HStack(spacing: 2) {
                ForEach(PreferenciasApp.Idioma.allCases, id: \.self) { idioma in
                    let elegido = prefs.idioma == idioma
                    Button(idioma.etiqueta) { prefs.idioma = idioma }
                        .font(.escalada(13, weight: .semibold, relativeTo: .footnote))
                        // Con la letra grande no se recorta: recortar el
                        // nombre de un idioma es peor que encogerlo.
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 32)
                        .background(elegido ? AnyShapeStyle(.white)
                                            : AnyShapeStyle(.clear),
                                    in: .capsule)
                        .foregroundStyle(elegido ? AnyShapeStyle(Marca.verdeHondo)
                                                 : AnyShapeStyle(Marca.verdeHondo))
                        .contentShape(.capsule)
                }
            }
            .buttonStyle(.plain)
            .padding(3)
            // **Cristal de verdad, y la única pieza de la puerta que lo lleva.**
            // El resto usa `vidrioMarca` porque el cristal de iOS 26 salía
            // distinto en el iPhone y en el iPad; este carril, más pequeño, se
            // midió el 23-sep en los dos simuladores (iPhone 18 Pro, iPad Pro
            // 13") y sale igual: verde menta claro. Por eso las no elegidas
            // van en verde hondo y no en blanco: blanco sobre menta daba
            // 1.95:1 y no se leía; en verde da 4.0:1 en los dos, lo mismo que
            // tenía el carril pintado.
            .glassEffect(.regular.interactive(), in: .capsule)
            .fixedSize()

            Text(L.t("«Automático» usa el idioma del sistema.",
                     "\"Automatic\" uses the system language."))
                .font(.escalada(13, relativeTo: .footnote))
                .foregroundStyle(.white.opacity(0.62))
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
    }


    /// Puntos y botones. **No se mueven entre paso y paso**: "Siguiente" es el
    /// objeto que se pulsa cuatro veces seguidas, no un botón nuevo cada vez.
    /// Es la misma razón que está escrita en el web.
    private var pie: some View {
        VStack(spacing: 22) {
            // El punto activo se estira a una píldora de 22 pt. Cada punto se
            // toca con 12 pt de margen arriba y abajo: 8 pt solos no se pulsan.
            HStack(spacing: 0) {
                ForEach(0..<diapositivas.count, id: \.self) { i in
                    Button { withAnimation(.easeInOut(duration: 0.35)) { paso = i } } label: {
                        Capsule()
                            .fill(.white.opacity(i == paso ? 1 : 0.35))
                            .frame(width: i == paso ? 22 : 8, height: 8)
                            .padding(.vertical, 12)
                            .padding(.horizontal, 4)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L.t("Paso \(i + 1)", "Step \(i + 1)"))
                }
            }
            .padding(.vertical, -12)
            .animation(menosMovimiento ? nil : .timingCurve(0.22, 0.8, 0.24, 1, duration: 0.35),
                       value: paso)

            // **El ancho a mano y no con `layoutPriority`.** La maqueta da al
            // primario 1.35 veces el secundario, y una prioridad de disposición
            // no reparte proporciones: reparte QUIÉN SE SIRVE PRIMERO. Con los
            // dos botones pidiendo `.infinity`, el de más prioridad se quedaba
            // el ancho entero y "Omitir" desaparecía por la izquierda — se vio
            // en la primera corrida en el simulador.
            GeometryReader { g in
                let hueco: CGFloat = 12
                HStack(spacing: esUltima ? 0 : hueco) {
                    // Sin salida en la última: ahí "Omitir" y "Comenzar" hacen
                    // lo mismo, y dos botones que hacen lo mismo se leen como
                    // si uno fuera a hacer otra cosa. Ahora se ENCOGE hasta
                    // cero en vez de desaparecer de golpe (diseño, punto 3).
                    Button(L.t("Omitir", "Skip")) { terminar() }
                        .buttonStyle(BotonBienvenidaCristal())
                        .lineLimit(1)
                        .frame(width: esUltima ? 0 : (g.size.width - hueco) / 2.35)
                        .opacity(esUltima ? 0 : 1)
                        .allowsHitTesting(!esUltima)
                        .accessibilityHidden(esUltima)

                    // «Siguiente» se vuelve «Comenzar»: uno sale hacia arriba y
                    // el otro entra desde abajo.
                    Button {
                        if esUltima { terminar() }
                        else { withAnimation(.easeInOut(duration: 0.35)) { paso += 1 } }
                    } label: {
                        ZStack {
                            Text(esUltima ? L.t("Comenzar", "Get started")
                                          : L.t("Siguiente", "Next"))
                                .id(esUltima)
                                .transition(.asymmetric(
                                    insertion: .offset(y: 10).combined(with: .opacity),
                                    removal: .offset(y: -10).combined(with: .opacity)))
                        }
                    }
                    .buttonStyle(BotonBienvenidaCristal(principal: true))
                }
            }
            .frame(height: 56)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 16)
        .animation(menosMovimiento ? nil : .timingCurve(0.22, 0.8, 0.24, 1, duration: 0.4),
                   value: esUltima)
    }
}

// MARK: - El reloj y los dibujos de la bienvenida

/// **Una curva `cubic-bezier` como la de CSS**, para copiar los tiempos del
/// prototipo tal cual. Las que pasan de 1 en `y` dan el rebote.
struct CurvaBezier {
    let x1, y1, x2, y2: Double
    init(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double) {
        self.x1 = x1; self.y1 = y1; self.x2 = x2; self.y2 = y2
    }

    func callAsFunction(_ x: Double) -> Double {
        if x <= 0 { return 0 }
        if x >= 1 { return 1 }
        // Newton sobre x(t) para hallar el t de esta x; ocho vueltas sobran.
        var t = x
        for _ in 0..<8 {
            let error = Self.punto(t, x1, x2) - x
            if abs(error) < 1e-5 { break }
            let pendiente = Self.pendiente(t, x1, x2)
            if abs(pendiente) < 1e-6 { break }
            t = min(max(t - error / pendiente, 0), 1)
        }
        return Self.punto(t, y1, y2)
    }

    private static func punto(_ t: Double, _ a: Double, _ b: Double) -> Double {
        let u = 1 - t
        return 3 * u * u * t * a + 3 * u * t * t * b + t * t * t
    }
    private static func pendiente(_ t: Double, _ a: Double, _ b: Double) -> Double {
        let u = 1 - t
        return 3 * u * u * a + 6 * u * t * (b - a) + 3 * t * t * (1 - b)
    }

    static let sube    = CurvaBezier(0.2, 0.8, 0.25, 1)
    static let baldosa = CurvaBezier(0.2, 0.9, 0.25, 1.15)
    static let crece   = CurvaBezier(0.2, 0.8, 0.25, 1.1)
    static let traza   = CurvaBezier(0.4, 0, 0.2, 1)
    static let rebote  = CurvaBezier(0.2, 0.9, 0.3, 1.6)
    static let llega   = CurvaBezier(0.2, 0.9, 0.3, 1.4)
    static let sello   = CurvaBezier(0.2, 0.9, 0.3, 1.5)
    static let logo    = CurvaBezier(0.2, 0.9, 0.25, 1.2)
    static let onda    = CurvaBezier(0.2, 0.7, 0.3, 1)
    static let salida  = CurvaBezier(0, 0, 0.58, 1)      // ease-out
    static let vaiven  = CurvaBezier(0.42, 0, 0.58, 1)   // ease-in-out
}

/// Segundos desde que arrancó una pieza, y en qué punto de su curva va cada
/// parte. Con `t` muy grande, todo está en su sitio final.
struct Reloj {
    let t: Double

    /// Avance (0…1, o algo más con rebote) de una parte que empieza a los
    /// `retraso` segundos y dura `duracion`.
    func p(_ retraso: Double, _ duracion: Double, _ curva: CurvaBezier) -> Double {
        curva(min(max((t - retraso) / duracion, 0), 1))
    }

    /// En qué punto (0…1) de su vuelta va un bucle. `nil` antes de empezar y
    /// después de sus `veces` vueltas: **los bucles no son infinitos** a
    /// propósito, para que el reloj se pare y la pantalla quede quieta (las
    /// pruebas de interfaz esperan a eso, como ya pasa con `FondoMarca`).
    func vuelta(desde: Double, periodo: Double, veces: Int = 3) -> Double? {
        let x = t - desde
        guard x >= 0, x < periodo * Double(veces) else { return nil }
        return x.truncatingRemainder(dividingBy: periodo) / periodo
    }

    /// Los `@keyframes` de CSS: valores en puntos de la vuelta, con ease-in-out
    /// entre uno y otro.
    static func tramos(_ u: Double, _ puntos: [(Double, Double)]) -> Double {
        guard let primero = puntos.first, let ultimo = puntos.last else { return 0 }
        if u <= primero.0 { return primero.1 }
        for (a, b) in zip(puntos, puntos.dropFirst()) where u <= b.0 {
            let f = (u - a.0) / max(b.0 - a.0, 1e-6)
            return a.1 + (b.1 - a.1) * CurvaBezier.vaiven(f)
        }
        return ultimo.1
    }
}

private extension View {
    /// La entrada escalonada del acceso tras la bienvenida: sube 14 pt y
    /// aparece, cada pieza con su retraso.
    func entrando(_ enSuSitio: Bool, retraso: Double) -> some View {
        offset(y: enSuSitio ? 0 : 14)
            .opacity(enSuSitio ? 1 : 0)
            .animation(.timingCurve(0.2, 0.8, 0.25, 1, duration: 0.6).delay(retraso),
                       value: enSuSitio)
    }

    /// Sube 14 pt mientras aparece: la entrada de los textos del diseño.
    func subiendo(_ avance: Double, desde: CGFloat = 14) -> some View {
        offset(y: desde * (1 - avance))
            .opacity(min(max(avance, 0), 1))
    }
}

/// **Una pieza de los iconos, dibujada sobre la cuadrícula de 48 del diseño**
/// y escalada al marco. Los trazos son los del SVG del prototipo, pasados a
/// mano: las curvas tal cual, y los arcos de la nube y de las flechas con su
/// centro calculado.
private struct Pieza: Shape {
    enum Cual {
        case rect(Double, Double, Double, Double)
        case circulo(Double, Double, Double)
        case linea([CGPoint])
        case hoja, firma, nube, flechas, hombrosAtras, hombrosDelante
    }
    let cual: Cual
    init(_ cual: Cual) { self.cual = cual }

    func path(in marco: CGRect) -> Path {
        var p = Path()
        func pt(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }
        switch cual {
        case let .rect(x, y, w, h):
            p.addRoundedRect(in: CGRect(x: x, y: y, width: w, height: h),
                             cornerSize: CGSize(width: 2, height: 2))
        case let .circulo(x, y, r):
            p.addEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
        case let .linea(puntos):
            p.addLines(puntos)
        case .hoja:
            p.move(to: pt(14, 5))
            p.addLine(to: pt(27, 5))
            p.addLine(to: pt(36, 14))
            p.addArc(tangent1End: pt(36, 43.5), tangent2End: pt(11.5, 43.5), radius: 2.5)
            p.addArc(tangent1End: pt(11.5, 43.5), tangent2End: pt(11.5, 5), radius: 2.5)
            p.addArc(tangent1End: pt(11.5, 5), tangent2End: pt(36, 5), radius: 2.5)
            p.closeSubpath()
            p.move(to: pt(27, 5))
            p.addLine(to: pt(27, 14))
            p.addLine(to: pt(36, 14))
        case .firma:
            p.move(to: pt(16, 38))
            p.addCurve(to: pt(19.4, 37.4), control1: pt(17.6, 35), control2: pt(18.8, 34.6))
            p.addCurve(to: pt(22.2, 37), control1: pt(19.9, 39.8), control2: pt(21.2, 39.6))
            p.addCurve(to: pt(24.8, 37), control1: pt(23.1, 34.7), control2: pt(24.2, 34.7))
            p.addCurve(to: pt(27.4, 37.2), control1: pt(25.3, 38.8), control2: pt(26.4, 38.6))
        case .nube:
            p.move(to: pt(14.5, 37))
            p.addLine(to: pt(34.5, 37))
            p.addArc(center: pt(34.49, 29), radius: 8,
                     startAngle: .degrees(90), endAngle: .degrees(-81.3), clockwise: true)
            p.addArc(center: pt(24.98, 23.57), radius: 11,
                     startAngle: .degrees(-13), endAngle: .degrees(-157.7), clockwise: true)
            p.addArc(center: pt(15.97, 28.22), radius: 8.9,
                     startAngle: .degrees(-97.6), endAngle: .degrees(99.5), clockwise: true)
            p.closeSubpath()
        case .flechas:
            p.move(to: pt(19.6, 28.2))
            p.addArc(center: pt(24.4, 28.19), radius: 4.8,
                     startAngle: .degrees(180), endAngle: .degrees(315), clockwise: false)
            p.move(to: pt(28.4, 22.6)); p.addLine(to: pt(28.4, 25.2)); p.addLine(to: pt(25.8, 25.2))
            p.move(to: pt(28.8, 29.8))
            p.addArc(center: pt(24, 29.81), radius: 4.8,
                     startAngle: .degrees(0), endAngle: .degrees(135), clockwise: false)
            p.move(to: pt(20, 35.4)); p.addLine(to: pt(20, 32.8)); p.addLine(to: pt(22.6, 32.8))
        case .hombrosAtras:
            p.move(to: pt(25, 25.2))
            p.addCurve(to: pt(31.5, 23.2), control1: pt(26.9, 23.9), control2: pt(29.1, 23.2))
            p.addCurve(to: pt(40.5, 33), control1: pt(37.1, 23.2), control2: pt(40.5, 27.1))
        case .hombrosDelante:
            p.move(to: pt(7.5, 37))
            p.addCurve(to: pt(18, 26.4), control1: pt(7.5, 30.6), control2: pt(11.9, 26.4))
            p.addCurve(to: pt(28.5, 37), control1: pt(24.1, 26.4), control2: pt(28.5, 30.6))
        }
        let e = marco.width / 48
        return p.applying(CGAffineTransform(scaleX: e, y: e)
            .concatenating(CGAffineTransform(translationX: marco.minX, y: marco.minY)))
    }
}

/// **Los cuatro iconos animados de la bienvenida**, en lugar del SF Symbol
/// fijo de cada diapositiva: las finanzas que suben, el reporte que se
/// escribe, firma y sella, las dos personas «al día», y la nube sin señal que
/// sincroniza.
///
/// Los bucles (el pulso del punto, el meneo de la insignia y la nube) dan
/// tres vueltas y se paran en su mejor cuadro; con «Reducir movimiento» se
/// pinta el dibujo quieto.
private struct IconoBienvenida: View {
    let cual: Int
    let reloj: Reloj
    let quieto: Bool

    /// De la cuadrícula de 48 a los 50 pt del icono.
    private let e: CGFloat = 50.0 / 48.0
    private func ancla(_ x: Double, _ y: Double) -> UnitPoint { UnitPoint(x: x / 48, y: y / 48) }
    private func trazo(_ ancho: Double = 2.6) -> StrokeStyle {
        StrokeStyle(lineWidth: ancho * e, lineCap: .round, lineJoin: .round)
    }
    /// `scaleEffect(0)` deja una transformación sin inversa; casi cero basta.
    private func escala(_ s: Double) -> CGFloat { CGFloat(max(s, 0.001)) }
    private func opacidad(_ q: Double) -> Double { min(max(q, 0), 1) }

    var body: some View {
        ZStack {
            switch cual {
            case 0: finanzas
            case 1: reportes
            case 2: membresia
            default: datos
            }
        }
        .frame(width: 50, height: 50)
        .accessibilityHidden(true)
    }

    /// Tres barras que crecen, la tendencia que se dibuja y el punto que late.
    @ViewBuilder private var finanzas: some View {
        let barras: [(x: Double, y: Double, alto: Double, retraso: Double)] =
            [(8, 30, 12, 0.3), (20.5, 24, 18, 0.4), (33, 18, 24, 0.5)]
        ForEach(0..<3, id: \.self) { i in
            let b = barras[i]
            Pieza(.rect(b.x, b.y, 7, b.alto))
                .fill(.white.opacity(0.4))
                .scaleEffect(x: 1, y: escala(reloj.p(b.retraso, 0.6, .crece)),
                             anchor: ancla(b.x + 3.5, 42))
        }
        Pieza(.linea([CGPoint(x: 5, y: 33), CGPoint(x: 15, y: 24),
                      CGPoint(x: 24, y: 28), CGPoint(x: 39, y: 11)]))
            .trim(from: 0, to: reloj.p(0.55, 0.9, .traza))
            .stroke(.white, style: trazo())
        let pulso = reloj.vuelta(desde: 1.7, periodo: 2.2).map { CurvaBezier.salida(min($0 / 0.7, 1)) }
        Pieza(.circulo(39, 11, 3.2))
            .stroke(.white, lineWidth: 1.4 * e)
            .scaleEffect(1 + 1.6 * (pulso ?? 0), anchor: ancla(39, 11))
            .opacity(pulso.map { 0.7 * (1 - $0) } ?? 0)
        let punto = reloj.p(1.35, 0.45, .rebote)
        Pieza(.circulo(39, 11, 3.4))
            .fill(.white)
            .scaleEffect(escala(punto), anchor: ancla(39, 11))
            .opacity(opacidad(punto))
    }

    /// La hoja sube, se escriben tres renglones, se firma y cae el sello.
    @ViewBuilder private var reportes: some View {
        let hoja = reloj.p(0.25, 0.6, .sube)
        Pieza(.hoja)
            .stroke(.white, style: trazo())
            .offset(y: 14 * e * (1 - hoja))
            .opacity(opacidad(hoja))
        let renglones: [(y: Double, fin: Double, retraso: Double)] =
            [(19.5, 28.5, 0.6), (25, 30.5, 0.72), (30.5, 25.5, 0.84)]
        ForEach(0..<3, id: \.self) { i in
            let r = renglones[i]
            Pieza(.linea([CGPoint(x: 16.5, y: r.y), CGPoint(x: r.fin, y: r.y)]))
                .stroke(.white, style: trazo())
                .scaleEffect(x: escala(reloj.p(r.retraso, 0.45, .traza)), y: 1,
                             anchor: ancla(16.5, r.y))
        }
        Pieza(.firma)
            .trim(from: 0, to: reloj.p(1.05, 0.8, .traza))
            .stroke(.white, style: trazo(2))
        let sello = reloj.p(1.7, 0.5, .sello)
        ZStack {
            Pieza(.circulo(35.5, 36.5, 6.5)).fill(.white)
            Pieza(.linea([CGPoint(x: 32.7, y: 36.6), CGPoint(x: 34.7, y: 38.6),
                          CGPoint(x: 38.3, y: 34.7)]))
                .stroke(Marca.verde, style: trazo(2.4))
        }
        .scaleEffect(1.8 - 0.8 * sello, anchor: ancla(35.5, 36.5))
        .rotationEffect(.degrees(-20 * (1 - sello)), anchor: ancla(35.5, 36.5))
        .opacity(opacidad(sello))
    }

    /// Llegan las dos personas, la de atrás primero, y la insignia de «al día».
    @ViewBuilder private var membresia: some View {
        let atras = reloj.p(0.35, 0.5, .llega)
        ZStack {
            Pieza(.circulo(31.5, 14.5, 4.6)).stroke(.white, style: trazo())
            Pieza(.hombrosAtras).stroke(.white, style: trazo())
        }
        .scaleEffect(escala(atras), anchor: ancla(32.75, 33))
        .opacity(0.7 * opacidad(atras))
        let delante = reloj.p(0.5, 0.5, .llega)
        ZStack {
            Pieza(.circulo(18, 17, 5.4)).stroke(.white, style: trazo())
            Pieza(.hombrosDelante).stroke(.white, style: trazo())
        }
        .scaleEffect(escala(delante), anchor: ancla(18, 37))
        .opacity(opacidad(delante))
        let insignia = reloj.p(1.0, 0.45, .rebote)
        let meneo = reloj.vuelta(desde: 1.6, periodo: 3.2).map {
            Reloj.tramos($0, [(0, 0), (0.8, 0), (0.86, -12), (0.92, 9), (1, 0)])
        } ?? 0
        ZStack {
            Pieza(.circulo(37, 36, 6.5)).fill(.white)
            Pieza(.linea([CGPoint(x: 34.2, y: 36.1), CGPoint(x: 36.2, y: 38.1),
                          CGPoint(x: 39.8, y: 34.2)]))
                .stroke(Marca.verde, style: trazo(2.4))
        }
        .scaleEffect(escala(insignia), anchor: ancla(37, 36))
        .rotationEffect(.degrees(meneo), anchor: ancla(37, 36))
        .opacity(opacidad(insignia))
    }

    /// Nube sin señal → flechas de sincronizar → palomita. Al acabar sus tres
    /// vueltas se queda en la palomita, que es la promesa; con «Reducir
    /// movimiento», en las flechas, como el prototipo.
    @ViewBuilder private var datos: some View {
        let nube = reloj.p(0.25, 0.6, .sube)
        Pieza(.nube)
            .stroke(.white, style: trazo())
            .offset(y: 14 * e * (1 - nube))
            .opacity(opacidad(nube))
        let u = reloj.vuelta(desde: 0.7, periodo: 4.8)
        let acabo = u == nil && reloj.t >= 0.7
        let tacha = u.map { Reloj.tramos($0, [(0, 1), (0.28, 1), (0.36, 0), (1, 0)]) } ?? 0
        let trazoTacha = u.map { Reloj.tramos($0, [(0, 0), (0.14, 1), (1, 1)]) } ?? 0
        let flechas = u.map { Reloj.tramos($0, [(0, 0), (0.3, 0), (0.38, 1), (0.7, 1), (0.76, 0), (1, 0)]) }
            ?? (quieto ? 1 : 0)
        let giro = u.map { Reloj.tramos($0, [(0, -90), (0.3, -90), (0.7, 360), (1, 360)]) } ?? 0
        let listo = u.map { Reloj.tramos($0, [(0, 0), (0.72, 0), (0.8, 1), (0.94, 1), (1, 0)]) }
            ?? (acabo && !quieto ? 1 : 0)
        let crece = u.map { Reloj.tramos($0, [(0, 0.5), (0.72, 0.5), (0.8, 1.12), (0.85, 1), (1, 1)]) } ?? 1
        Pieza(.flechas)
            .stroke(.white, style: trazo(2.2))
            .rotationEffect(.degrees(giro), anchor: ancla(24.2, 29))
            .opacity(flechas)
        Pieza(.linea([CGPoint(x: 19, y: 29.5), CGPoint(x: 22.5, y: 33), CGPoint(x: 29.3, y: 26)]))
            .stroke(.white, style: trazo(2.8))
            .scaleEffect(crece, anchor: ancla(24.15, 29.5))
            .opacity(listo)
        Pieza(.linea([CGPoint(x: 9, y: 9), CGPoint(x: 40, y: 41)]))
            .trim(from: 0, to: trazoTacha)
            .stroke(.white, style: trazo())
            .opacity(tacha)
    }
}

// MARK: - Acceso

/// **La puerta de sesión, y la quinta pantalla de la maqueta de bienvenida.**
///
/// Sin ella los repositorios reales no devuelven nada, porque las políticas
/// RLS exigen `auth.uid()`.
///
/// **Comparte el fondo con la bienvenida a propósito.** El recorrido termina
/// aquí, y quien ya lo pasó abre la app directamente aquí: si esta pantalla
/// fuera el formulario gris de una lista de Ajustes, la segunda vez que se
/// abre Tamio la puerta sería otra app.
///
/// Los campos SÍ son blancos y opacos, y son lo único de la pantalla que no es
/// de cristal: se escribe dentro de ellos, y texto negro sobre un cristal que
/// deja pasar el verde no se lee. El cristal es la tarjeta que los envuelve.
struct AccesoView: View {
    let sesion: SesionSupabase
    /// **Viene de terminar la bienvenida**: el contenido entra escalonado
    /// —logo, «Tamio», texto, campos, «Entrar»— sobre el mismo verde, como
    /// pide el diseño de la bienvenida animada (punto 4). Quien abre la app
    /// ya con la bienvenida vista ve la puerta quieta, como siempre.
    var escalonada = false
    @State private var asomada = false
    @Environment(\.accessibilityReduceMotion) private var menosMovimiento

    /// Todo en su sitio: sin escalonar, con «Reducir movimiento» o ya entrado.
    private var enSuSitio: Bool { !escalonada || menosMovimiento || asomada }

    @State private var correo = ""
    @State private var contrasena = ""
    @State private var verContrasena = false
    @State private var recuperando = false
    @FocusState private var foco: Campo?

    private enum Campo { case correo, contrasena }

    /// El registro a medias. Se conserva al volver a la puerta: quien toca
    /// «‹ Entrar» sin querer no pierde lo escrito.
    @State private var registro: RegistroTamio
    @State private var enRegistro = false
    /// En el iPad la puerta se cambia por una tarjeta sobre el mismo verde; en
    /// el iPhone el registro son pantallas que se empujan.
    private let enTarjeta = UIDevice.current.userInterfaceIdiom == .pad

    init(sesion: SesionSupabase, escalonada: Bool = false) {
        self.sesion = sesion
        self.escalonada = escalonada
        _registro = State(initialValue: RegistroTamio(sesion: sesion))
    }

    private var incompleto: Bool { correo.isEmpty || contrasena.isEmpty }
    /// El aviso de "faltan datos", que es NUESTRO: `SesionSupabase.error` es
    /// `private(set)` y guarda lo que contestó el servidor.
    @State private var aviso: String?

    var body: some View {
        Group {
            if enTarjeta {
                ZStack {
                    FondoMarca()
                    if enRegistro {
                        TarjetaDeRegistro(registro: registro, volver: volverALaPuerta, recuperar: recuperar)
                            .transition(.opacity)
                    } else {
                        puerta.transition(.opacity)
                    }
                }
                .animation(.easeInOut(duration: 0.25), value: enRegistro)
            } else {
                NavigationStack(path: camino) {
                    ZStack {
                        FondoMarca()
                        puerta
                    }
                    .toolbarVisibility(.hidden, for: .navigationBar)
                    .navigationDestination(for: RegistroTamio.Paso.self) { paso in
                        PantallaDeRegistro(registro: registro, paso: paso,
                                           volver: volverALaPuerta, recuperar: recuperar)
                    }
                }
            }
        }
        // La puerta va siempre sobre el verde, en oscuro. El registro lleva
        // fondos de sistema y sigue el tema elegido.
        .preferredColorScheme(enRegistro ? PreferenciasApp.compartidas.tema.esquema : .dark)
        .sheet(isPresented: $recuperando) {
            RecuperarClaveView(sesion: sesion, correo: correo)
        }
        .onAppear { if escalonada { asomada = true } }
    }

    /// Las pantallas empujadas, leídas del registro. Volver con el gesto o con
    /// el botón pasa por aquí igual.
    private var camino: Binding<[RegistroTamio.Paso]> {
        Binding {
            guard enRegistro else { return [] }
            return registro.paso == .datos ? [.datos] : [.datos, .codigo]
        } set: { nuevo in
            if nuevo.isEmpty { volverALaPuerta() } else { registro.paso = nuevo.last ?? .datos }
        }
    }

    private func crearCuenta() {
        // El correo escrito en la puerta pasa al registro.
        if !correo.isEmpty { registro.correo = correo }
        registro.paso = .datos
        sesion.limpiarError()
        aviso = nil
        enRegistro = true
    }

    /// Y al volver, el del registro se queda en la puerta.
    private func volverALaPuerta() {
        if !registro.correoLimpio.isEmpty { correo = registro.correoLimpio }
        enRegistro = false
    }

    private func recuperar() {
        volverALaPuerta()
        recuperando = true
    }

    private var puerta: some View {
            // **Centrado a lo alto, y dentro de un `ScrollView` de todas
            // formas.** La maqueta centra el bloque; el `minHeight` del
            // tamaño del contenedor lo centra mientras quepa, y en cuanto no
            // quepa —letra grande, o el teclado abierto en un iPhone SE— deja
            // de centrar y se puede desplazar. Un `VStack` con `Spacer` a los
            // lados centraría igual, pero recortaría en vez de desplazarse.
            GeometryReader { g in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    // **El logo va solo, sin la baldosa de vidrio.** Lo llevaba
                    // dentro de `BaldosaCristal` como los iconos de las
                    // diapositivas, pero el caso no es el mismo: allí el
                    // contenido es un SF Symbol blanco, que sin una placa
                    // detrás flota suelto sobre el verde. Aquí el contenido ya
                    // ES una baldosa —el icono de la app, con su propio fondo y
                    // sus propias esquinas—, así que la placa le ponía un
                    // segundo marco alrededor del que ya trae: relleno claro,
                    // filo de 1.5 pt y todo.
                    //
                    // Queda la sombra, que no es el vidrio: es lo que separa el
                    // icono del degradado. Sin ella el verde del logo y el del
                    // fondo se tocan sin nada en medio.
                    Image("LogoTamio")
                        .resizable()
                        .scaledToFill()
                        .frame(width: 92, height: 92)
                        .clipShape(.rect(cornerRadius: 25, style: .continuous))
                        .shadow(color: .black.opacity(0.28), radius: 14, x: 0, y: 10)
                        .blur(radius: enSuSitio ? 0 : 8)
                        .scaleEffect(enSuSitio ? 1 : 0.55)
                        .offset(y: enSuSitio ? 0 : 10)
                        .opacity(enSuSitio ? 1 : 0)
                        .animation(.timingCurve(0.2, 0.9, 0.25, 1.2, duration: 0.8), value: enSuSitio)
                        .padding(.bottom, 22)

                    Text("Tamio")
                        .font(.escalada(44, weight: .bold, relativeTo: .largeTitle))
                        .tracking(-1.6)
                        .entrando(enSuSitio, retraso: 0.15)
                        .padding(.bottom, 10)

                    Text(L.t("Entra con tu cuenta para ver los datos de tu iglesia.",
                             "Sign in to see your church's data."))
                        .font(.escalada(17, relativeTo: .body))
                        .foregroundStyle(.white.opacity(0.82))
                        .fixedSize(horizontal: false, vertical: true)
                        .entrando(enSuSitio, retraso: 0.25)
                        .padding(.bottom, 30)

                    tarjetaCampos
                        .entrando(enSuSitio, retraso: 0.33)

                    // **Un aviso que se ve** (25-sep). Era una línea de letra
                    // pequeña blanca sobre el verde, y quien fallaba la
                    // contraseña no la veía: pulsaba «Entrar» otra vez y
                    // pensaba que la app no respondía. Ahora es una tarjeta
                    // blanca con el icono en rojo —el rojo sobre el verde no
                    // se lee; sobre blanco sí— y VoiceOver la anuncia.
                    if let texto = aviso ?? sesion.error {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: "exclamationmark.circle.fill")
                                .font(.system(size: 18))
                                .foregroundStyle(Color(red: 0.78, green: 0.16, blue: 0.16))
                            Text(texto)
                                .font(.escalada(15, relativeTo: .subheadline))
                                .foregroundStyle(.black.opacity(0.85))
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 14).padding(.vertical, 12)
                        .background(.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .padding(.top, 12)
                        .accessibilityElement(children: .combine)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                        .onAppear {
                            UIAccessibility.post(notification: .announcement, argument: texto)
                        }
                    }

                    Button(action: entrar) {
                        if sesion.ocupada {
                            ProgressView().tint(Marca.verdeHondo)
                                .frame(maxWidth: .infinity)
                        } else {
                            Text(L.t("Entrar", "Sign in")).frame(maxWidth: .infinity)
                        }
                    }
                    .buttonStyle(BotonMarca())
                    // **Solo se apaga mientras entra, no por estar los campos
                    // vacíos.** Apagado por omisión medía 2.99:1, y es el
                    // primer botón de la app. Mismo remedio que en la
                    // configuración inicial: no se maquilla el botón apagado,
                    // se quita el motivo de apagarlo. `entrar()` dice qué falta
                    // y lleva el foco al campo.
                    .disabled(sesion.ocupada)
                    .entrando(enSuSitio, retraso: 0.41)
                    .padding(.top, 16)

                    Button(L.t("¿Olvidaste tu contraseña?", "Forgot your password?")) {
                        recuperando = true
                    }
                    .font(.escalada(15, weight: .medium, relativeTo: .subheadline))
                    .foregroundStyle(.white.opacity(0.78))
                    .buttonStyle(.plain)
                    .frame(maxWidth: .infinity)
                    .entrando(enSuSitio, retraso: 0.49)
                    .padding(.top, 18)

                    Rectangle()
                        .fill(.white.opacity(0.24))
                        .frame(height: 1)
                        .padding(.top, 22)
                        .entrando(enSuSitio, retraso: 0.55)

                    // Un solo botón para las dos frases: el toque es la línea
                    // entera, no dos palabras.
                    Button(action: crearCuenta) {
                        (Text(L.t("¿Tu iglesia es nueva en Tamio? ", "New to Tamio? "))
                            .foregroundStyle(.white.opacity(0.88))
                         + Text(L.t("Crear cuenta", "Create an account"))
                            .fontWeight(.semibold).underline())
                            .font(.escalada(15, relativeTo: .subheadline))
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(sesion.ocupada)
                    .accessibilityIdentifier("crearCuenta")
                    .entrando(enSuSitio, retraso: 0.55)
                    .padding(.top, 6)
                }
                .frame(maxWidth: 420, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 28)
                .padding(.vertical, 40)
                .frame(minHeight: g.size.height, alignment: .center)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
            }
            .foregroundStyle(.white)
            .environment(\.colorScheme, .dark)
    }

    /// **Una sola tarjeta blanca con los dos campos pegados, no dos pastillas
    /// sueltas dentro de un marco de vidrio.**
    ///
    /// La primera versión de esta pantalla puso el vidrio alrededor y dejó los
    /// campos flotando dentro con hueco entre ellos: sobre el verde se leía
    /// como un recuadro verde claro con dos pastillas, no como el campo de
    /// texto de una app de iOS. La maqueta del traspaso lo tiene resuelto de la
    /// otra manera, que es la de siempre en iOS —Ajustes, el acceso de Apple—:
    /// una tarjeta blanca de esquina 22, los dos campos de 56 pegados uno al
    /// otro, y entre ellos un filo negro al 10 % que los separa sin partir la
    /// tarjeta. La sombra es la que la despega del verde.
    private var tarjetaCampos: some View {
        VStack(spacing: 0) {
            TextField("", text: $correo, prompt: prompt(L.t("Correo", "Email")))
                // `.username` y no `.emailAddress`: es lo que el llavero busca
                // para ofrecer la pareja correo-contraseña guardada.
                .textContentType(.username)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($foco, equals: .correo)
                .submitLabel(.next)
                .onChange(of: correo) { if !incompleto { aviso = nil } }
                .onSubmit { foco = .contrasena }

            // El filo entre los dos, del ancho entero de la tarjeta.
            Rectangle()
                .fill(.black.opacity(0.1))
                .frame(height: 1)

            // **Con ojo para ver lo escrito** (25-sep). Sin él, una letra
            // cambiada por el teclado no se nota y el «correo o contraseña
            // incorrectos» parece un fallo de la cuenta. Es lo que le pasó a
            // Iván tres veces seguidas probando la cuenta de un cliente.
            HStack(spacing: 0) {
                Group {
                    if verContrasena {
                        TextField("", text: $contrasena, prompt: prompt(L.t("Contraseña", "Password")))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    } else {
                        SecureField("", text: $contrasena, prompt: prompt(L.t("Contraseña", "Password")))
                    }
                }
                .textContentType(.password)
                .focused($foco, equals: .contrasena)
                .submitLabel(.go)
                // Sin el `if`: con un campo vacío no hacía nada y no decía
                // por qué. Ahora entra en `entrar`, que es quien avisa.
                .onSubmit { entrar() }

                BotonOjo(visible: $verContrasena, color: .black.opacity(0.45))
                    .padding(.trailing, 8)
            }
            // El campo se cambia por otro al mostrar u ocultar, y el foco se
            // iba con él: el teclado se cerraba a media contraseña. Se pide en
            // la vuelta siguiente, cuando el campo nuevo ya existe; pedirlo en
            // el mismo `onChange` no hacía nada, medido.
            .onChange(of: verContrasena) {
                Task { @MainActor in foco = .contrasena }
            }
        }
        .textFieldStyle(CampoBlanco())
        .background(.white)
        .clipShape(.rect(cornerRadius: 22, style: .continuous))
        // Con el aviso de credenciales, la tarjeta se marca en rojo: el fallo
        // está AQUÍ, en lo escrito, no en el botón.
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Color(red: 0.86, green: 0.2, blue: 0.2),
                              lineWidth: sesion.error == nil ? 0 : 2)
        }
        .onChange(of: contrasena) { sesion.limpiarError() }
        .onChange(of: correo) { sesion.limpiarError() }
        // Al llegar el error se baja el teclado: si no, tapaba medio aviso y
        // lo que se leía era «Revisa que estén bien…» cortado.
        .onChange(of: sesion.error) { if sesion.error != nil { foco = nil } }
        // Sin sombra, igual que "Entrar" (23-sep).
    }

    /// El marcador de posición se escribe a mano porque el campo va sobre
    /// blanco dentro de una pantalla en modo oscuro forzado: el gris que pone
    /// el sistema se calcula para el fondo del sistema, no para este.
    private func prompt(_ texto: String) -> Text {
        Text(texto).foregroundStyle(.black.opacity(0.45))
    }

    private func entrar() {
        // Sin correo o sin contraseña no hay a quién preguntar, pero eso se
        // DICE y se lleva el foco al campo que falta, en vez de dejar un botón
        // gris que no responde y no explica por qué.
        guard !incompleto else {
            aviso = L.t("Escribe tu correo y tu contraseña.",
                        "Enter your email and password.")
            foco = correo.isEmpty ? .correo : .contrasena
            return
        }
        aviso = nil
        Task {
            await sesion.iniciarSesion(correo: correo, contrasena: contrasena)
            // Creó la cuenta y cerró Tamio sin poner el código: se le manda
            // otro y se le lleva a escribirlo, en vez de decirle que no entra.
            guard let pendiente = sesion.sinConfirmar else { return }
            registro.correo = pendiente
            registro.contrasena = contrasena
            enRegistro = true
            await registro.retomarDesdeLaPuerta()
        }
    }
}

// MARK: - Crear la cuenta

/// Una fila del registro: el rótulo a la izquierda y lo escrito a la derecha.
/// Con letra de accesibilidad se apila, para que ninguna de las dos se corte.
struct FilaAlta<Contenido: View>: View {
    let rotulo: String
    /// 30 dentro de un `Form`, que ya pone 11 por arriba y por abajo.
    var alto: CGFloat = 52
    @ViewBuilder var contenido: Contenido
    @Environment(\.dynamicTypeSize) private var letra

    var body: some View {
        let apilada = letra.isAccessibilitySize
        let forma = apilada ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                            : AnyLayout(HStackLayout(spacing: 12))
        forma {
            Text(rotulo)
                .font(.subheadline)
                .foregroundStyle(ColorDeAlta.rotulo)
                .fixedSize(horizontal: !apilada, vertical: true)
                .accessibilityHidden(true)
            contenido
                .font(.callout)
                .multilineTextAlignment(apilada ? .leading : .trailing)
                .frame(maxWidth: .infinity, alignment: apilada ? .leading : .trailing)
        }
        .padding(.vertical, apilada && alto > 50 ? 12 : 0)
        .frame(minHeight: alto)
    }
}

/// El botón lleno del registro. **Con su propio apagado**: el del sistema baja
/// a 1,4:1 y aquí el botón está apagado casi todo el rato, mientras se escribe.
private struct BotonAlta: ButtonStyle {
    var ocupado = false
    @Environment(\.isEnabled) private var activo

    func makeBody(configuration: Configuration) -> some View {
        let lleno = activo || ocupado
        configuration.label
            .font(.headline)
            .foregroundStyle(lleno ? Paleta.sobreRelleno : ColorDeAlta.rotulo)
            .padding(.horizontal, 18).padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(lleno ? Paleta.brand : ColorDeAlta.botonApagado, in: .capsule)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
    }
}

/// «‹ Entrar» y «‹ Tus datos»: el chevron solo no dice a dónde se vuelve.
private struct EtiquetaVolver: View {
    let texto: String
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "chevron.left").font(.body.weight(.semibold))
            Text(texto).font(.body.weight(.medium))
        }
        .foregroundStyle(Paleta.brand)
    }
}

private extension RegistroTamio.Paso {
    var titulo: String {
        self == .datos ? L.t("Crear cuenta", "Create account") : L.t("Revisa tu correo", "Check your email")
    }
    var volver: String {
        self == .datos ? L.t("Entrar", "Sign in") : L.t("Tus datos", "Your details")
    }
}

/// **R1 y R2 en el iPhone**: pantalla empujada, con «Continuar» y la línea
/// legal en una barra que sube con el teclado.
private struct PantallaDeRegistro: View {
    @Bindable var registro: RegistroTamio
    let paso: RegistroTamio.Paso
    let volver: () -> Void
    let recuperar: () -> Void
    @Environment(\.dynamicTypeSize) private var letra

    var body: some View {
        ScrollViewReader { lector in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(paso.titulo)
                            .font(.largeTitle.bold())
                            .accessibilityAddTraits(.isHeader)
                        if paso == .datos { FraseDeAlta() }
                    }
                    if paso == .datos {
                        CamposDeAlta(registro: registro, volver: volver, recuperar: recuperar) {
                            // La regla entera, a la vista por encima del botón.
                            withAnimation { lector.scrollTo("regla", anchor: .bottom) }
                        }
                        YaTengoCuenta(registro: registro, volver: volver)
                        // Con letra grande, en la barra taparía el formulario.
                        if letra.isAccessibilitySize { lineaLegal }
                    } else {
                        CodigoDeAlta(registro: registro)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 4)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(paso == .datos ? .interactively : .never)
        }
        .background(Color(.systemGroupedBackground))
        .navigationBarTitleDisplayMode(.inline)
        .sinBotonVolver()
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    if paso == .datos { volver() } else { registro.paso = .datos }
                } label: { EtiquetaVolver(texto: paso.volver) }
                .disabled(registro.enviando || registro.comprobando)
            }
        }
        .safeAreaBar(edge: .bottom) {
            if paso == .datos {
                VStack(spacing: 10) {
                    BotonContinuar(registro: registro)
                    if !letra.isAccessibilitySize { lineaLegal }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
        }
    }

    private var lineaLegal: some View {
        LineaLegal(letra: .caption)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .disabled(registro.enviando)
    }
}

/// **R1 y R2 en el iPad**: una tarjeta de 520 sobre el verde de la puerta, que
/// se cambia por la columna de campos. Si no cabe se desplaza entera.
private struct TarjetaDeRegistro: View {
    @Bindable var registro: RegistroTamio
    let volver: () -> Void
    let recuperar: () -> Void

    var body: some View {
        GeometryReader { g in
            ScrollViewReader { lector in
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        Button {
                            if registro.paso == .datos { volver() } else { registro.paso = .datos }
                        } label: {
                            EtiquetaVolver(texto: registro.paso.volver)
                                .padding(.leading, 11).padding(.trailing, 16)
                                .frame(minHeight: 44)
                                .background {
                                    Capsule().fill(Color(.secondarySystemGroupedBackground))
                                        .shadow(color: .black.opacity(0.10), radius: 3, y: 1)
                                }
                                .contentShape(.capsule)
                        }
                        .buttonStyle(.plain)
                        .disabled(registro.enviando || registro.comprobando)
                        .padding(.leading, -6)

                        VStack(alignment: .leading, spacing: 4) {
                            Text(registro.paso.titulo)
                                .font(.title.bold())
                                .accessibilityAddTraits(.isHeader)
                            if registro.paso == .datos { FraseDeAlta() }
                        }
                        .padding(.top, -4)

                        if registro.paso == .datos {
                            CamposDeAlta(registro: registro, volver: volver, recuperar: recuperar) {
                                withAnimation { lector.scrollTo("regla", anchor: .bottom) }
                            }
                            VStack(spacing: 10) {
                                BotonContinuar(registro: registro)
                                LineaLegal(letra: .caption)
                                    .multilineTextAlignment(.center)
                                    .frame(maxWidth: .infinity)
                                    .disabled(registro.enviando)
                            }
                            YaTengoCuenta(registro: registro, volver: volver)
                        } else {
                            CodigoDeAlta(registro: registro)
                        }
                    }
                    .padding(.init(top: 20, leading: g.size.width < 500 ? 16 : 28,
                                   bottom: 22, trailing: g.size.width < 500 ? 16 : 28))
                    // La sombra es de la tarjeta y no del conjunto: puesta
                    // fuera, cada caja de dentro echaba también la suya.
                    .background {
                        RoundedRectangle(cornerRadius: 32, style: .continuous)
                            .fill(Color(.systemGroupedBackground))
                            .shadow(color: .black.opacity(0.22), radius: 20, y: 14)
                    }
                    .frame(maxWidth: 520)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 24)
                    .frame(maxWidth: .infinity, minHeight: g.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
    }
}

private struct FraseDeAlta: View {
    var body: some View {
        Text(L.t("Se crea tu iglesia en Tamio y tú quedas como su administrador.",
                 "This creates your church in Tamio and makes you its administrator."))
            .font(.subheadline)
            .foregroundStyle(ColorDeAlta.rotulo)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Los cuatro datos y la regla de la contraseña.
private struct CamposDeAlta: View {
    @Bindable var registro: RegistroTamio
    let volver: () -> Void
    let recuperar: () -> Void
    let alEscribirLaClave: () -> Void
    @State private var verClave = false
    @FocusState private var foco: Campo?
    @Environment(\.dynamicTypeSize) private var letra

    private enum Campo { case nombre, iglesia, correo, clave }

    private func ejemplo(_ t: String) -> Text { Text(t).foregroundStyle(ColorDeAlta.ejemplo) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            grupo(L.t("Tú y tu iglesia", "You and your church")) {
                FilaAlta(rotulo: L.t("Tu nombre", "Your name")) {
                    TextField(L.t("Tu nombre", "Your name"), text: $registro.nombre,
                              prompt: ejemplo(L.t("Nombre y apellido", "First and last name")))
                        .textContentType(.name)
                        .textInputAutocapitalization(.words)
                        // Con `prompt`, VoiceOver leería el ejemplo y no el rótulo.
                        .accessibilityLabel(L.t("Tu nombre", "Your name"))
                        .focused($foco, equals: .nombre)
                        .submitLabel(.next)
                        .onSubmit { foco = .iglesia }
                }
                .padding(.horizontal, 16)
                Divider()
                FilaAlta(rotulo: L.t("Iglesia", "Church")) {
                    TextField(L.t("Nombre de la iglesia", "Church name"), text: $registro.iglesia,
                              prompt: ejemplo(L.t("p. ej. Iglesia Nueva Vida", "e.g. New Life Church")))
                        .textContentType(.organizationName)
                        .textInputAutocapitalization(.words)
                        .accessibilityLabel(L.t("Nombre de la iglesia", "Church name"))
                        .focused($foco, equals: .iglesia)
                        .submitLabel(.next)
                        .onSubmit { foco = .correo }
                }
                .padding(.horizontal, 16)
            }

            VStack(alignment: .leading, spacing: 9) {
                grupo(L.t("Con lo que vas a entrar", "What you’ll sign in with")) {
                    FilaAlta(rotulo: L.t("Correo", "Email")) {
                        TextField(L.t("Correo", "Email"), text: $registro.correo,
                                  prompt: ejemplo(L.t("nombre@iglesia.org", "name@church.org")))
                            .textContentType(.username)
                            .keyboardType(.emailAddress)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .accessibilityLabel(L.t("Correo", "Email"))
                            .focused($foco, equals: .correo)
                            .submitLabel(.next)
                            .onSubmit { foco = .clave }
                    }
                    .padding(.horizontal, 16)
                    if registro.aviso == .correoExiste { yaTieneCuenta }
                    Divider()
                    FilaAlta(rotulo: L.t("Contraseña", "Password")) {
                        HStack(spacing: 0) {
                            Group {
                                if verClave {
                                    TextField(L.t("Contraseña", "Password"), text: $registro.contrasena,
                                              prompt: ejemplo("••••••••"))
                                        .textInputAutocapitalization(.never)
                                        .autocorrectionDisabled()
                                } else {
                                    SecureField(L.t("Contraseña", "Password"), text: $registro.contrasena,
                                                prompt: ejemplo("••••••••"))
                                }
                            }
                            .textContentType(.newPassword)
                            .accessibilityLabel(L.t("Contraseña", "Password"))
                            .focused($foco, equals: .clave)
                            .submitLabel(.continue)
                            .onSubmit { Task { await registro.continuar() } }
                            BotonOjo(visible: Binding(get: { verClave }, set: { nuevo in
                                // Como en la puerta: el teclado no se cierra.
                                let estaba = foco
                                verClave = nuevo
                                Task { @MainActor in foco = estaba }
                            }), color: ColorDeAlta.rotulo)
                        }
                    }
                    .padding(.leading, 16)
                    .padding(.trailing, 6)
                }
                ReglaPorPartes(contrasena: registro.contrasena, letra: .footnote,
                               apilada: letra.isAccessibilitySize)
                    .padding(.horizontal, 16)
                    .id("regla")
            }
        }
        .disabled(registro.enviando)
        .onAppear { if registro.nombre.isEmpty { foco = .nombre } }
        .onChange(of: foco) { _, nuevo in
            guard nuevo == .clave else { return }
            // Tras subir el teclado, que es cuando se sabe cuánto queda.
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(350))
                alEscribirLaClave()
            }
        }
        // Con un aviso, el teclado se baja para no taparlo.
        .onChange(of: registro.aviso) { _, a in
            guard let a else { return }
            foco = nil
            let texto = switch a {
            case .correoExiste: textoYaTieneCuenta
            case .general(let t): t
            }
            AccessibilityNotification.Announcement(texto).post()
        }
    }

    private func grupo<C: View>(_ titulo: String, @ViewBuilder _ filas: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(titulo)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(ColorDeAlta.rotulo)
                .padding(.horizontal, 16)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 0, content: filas)
                .background(Color(.secondarySystemGroupedBackground))
                .clipShape(.rect(cornerRadius: 20, style: .continuous))
        }
    }

    private var textoYaTieneCuenta: String {
        L.t("Ese correo ya tiene una cuenta en Tamio.", "That email already has a Tamio account.")
    }

    /// Pegado al correo, que es lo que falla, y con las dos salidas ahí mismo.
    private var yaTieneCuenta: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 9) {
                Image(systemName: "exclamationmark.circle.fill").foregroundStyle(Paleta.negativo)
                Text(textoYaTieneCuenta).fixedSize(horizontal: false, vertical: true)
            }
            .font(.subheadline)
            let salidas = letra.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
                : AnyLayout(HStackLayout(spacing: 22))
            salidas {
                enlace(L.t("Entrar", "Sign in"), volver)
                enlace(L.t("Olvidé mi contraseña", "I forgot my password"), recuperar)
            }
            .padding(.leading, 28)
        }
        .padding(.top, 11)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ColorDeAlta.fondoAviso)
    }

    private func enlace(_ t: String, _ accion: @escaping () -> Void) -> some View {
        Button(action: accion) {
            Text(t).font(.subheadline.weight(.semibold))
                .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(Paleta.enlace)
    }
}

/// «Continuar» con el aviso general encima, donde se mira después de pulsar.
private struct BotonContinuar: View {
    let registro: RegistroTamio

    var body: some View {
        VStack(spacing: 10) {
            if case .general(let texto)? = registro.aviso {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Image(systemName: "exclamationmark.circle.fill").foregroundStyle(Paleta.negativo)
                    Text(texto).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .font(.subheadline)
                .padding(.horizontal, 14).padding(.vertical, 11)
                .background(ColorDeAlta.fondoAviso, in: .rect(cornerRadius: 16, style: .continuous))
                .accessibilityElement(children: .combine)
            }
            Button { Task { await registro.continuar() } } label: {
                HStack(spacing: 9) {
                    if registro.enviando { ProgressView().tint(Paleta.sobreRelleno) }
                    Text(registro.enviando ? L.t("Creando tu cuenta…", "Creating your account…")
                                           : L.t("Continuar", "Continue"))
                }
            }
            .buttonStyle(BotonAlta(ocupado: registro.enviando))
            .disabled(!registro.puedeContinuar)
            .accessibilityIdentifier("continuarAlta")
        }
    }
}

private struct YaTengoCuenta: View {
    let registro: RegistroTamio
    let volver: () -> Void

    var body: some View {
        Button(action: volver) {
            (Text(L.t("Ya tengo cuenta · ", "I already have an account · "))
                .foregroundStyle(ColorDeAlta.rotulo)
             + Text(L.t("Entrar", "Sign in"))
                .fontWeight(.semibold)
                .foregroundStyle(registro.enviando ? ColorDeAlta.rotulo : Paleta.enlace))
                .font(.subheadline)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(registro.enviando)
    }
}

/// **R2: el código que llegó al correo.** Sin botón: al sexto dígito se
/// comprueba solo.
private struct CodigoDeAlta: View {
    let registro: RegistroTamio
    @FocusState private var foco: Bool
    @Environment(\.dynamicTypeSize) private var letra
    @ScaledMetric(relativeTo: .title) private var alto: CGFloat = 58

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 0) {
                (Text(L.t("Te mandamos un código a ", "We sent a code to "))
                    .foregroundStyle(ColorDeAlta.rotulo)
                 + Text(registro.correoLimpio).fontWeight(.semibold))
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                Button { registro.paso = .datos } label: {
                    Text(L.t("Cambiar el correo", "Change the email"))
                        .font(.subheadline.weight(.semibold))
                        .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(registro.comprobando ? ColorDeAlta.rotulo : Paleta.enlace)
                .disabled(registro.comprobando)
            }
            CajasDelCodigo(registro: registro, foco: $foco, alto: alto,
                           dosRenglones: letra.isAccessibilitySize,
                           fondo: Color(.secondarySystemGroupedBackground))
            EstadoDelCodigo(registro: registro, letra: .subheadline, letraNota: .footnote)
        }
        .onAppear { foco = true }
    }
}

/// El campo blanco de la puerta: alto de 54, esquina de 21 y letra negra.
struct CampoBlanco: TextFieldStyle {
    func _body(configuration: TextField<Self._Label>) -> some View {
        configuration
            .font(.escalada(17, relativeTo: .body))
            .foregroundStyle(.black)
            .tint(Marca.verde)
            .padding(.horizontal, 18)
            .frame(height: 56)
    }
}

/// **El ojo que enseña u oculta una contraseña.** Uno solo para la puerta y
/// para la hoja de recuperar, con su etiqueta para VoiceOver: un icono sin
/// nombre se lee como «botón» y nada más.
struct BotonOjo: View {
    @Binding var visible: Bool
    var color: Color = .secondary

    var body: some View {
        Button { visible.toggle() } label: {
            Image(systemName: visible ? "eye.slash" : "eye")
                .font(.system(size: 17))
                .foregroundStyle(color)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(visible ? L.t("Ocultar contraseña", "Hide password")
                                    : L.t("Mostrar contraseña", "Show password"))
    }
}

// MARK: - Recuperar la contraseña

/// **Los dos pasos de recuperar el acceso, en una hoja.**
///
/// Es el mismo flujo del web (`Login.tsx`) y con sus mismos textos: se pide el
/// correo, Supabase manda un código al correo —de 8 cifras con la configuración
/// de hoy del proyecto—, y con el código se pone la contraseña nueva. **No es un enlace**: un enlace de recuperación abre el
/// navegador y deja la sesión iniciada fuera de la app.
///
/// Al terminar el segundo paso **ya se está dentro** —`verifyOTP` inicia la
/// sesión—, así que la hoja se cierra sola y la raíz cambia de pantalla. No se
/// vuelve a pedir la contraseña recién escrita.
struct RecuperarClaveView: View {
    let sesion: SesionSupabase
    /// El correo que ya estaba escrito en la puerta, para no teclearlo dos veces.
    let correo: String

    @Environment(\.dismiss) private var cerrar

    @State private var destino = ""
    @State private var codigo = ""
    @State private var nueva = ""
    @State private var repetida = ""
    @State private var verNueva = false
    @FocusState private var enClave: Int?
    @State private var paso: Paso = .pedirCorreo
    @State private var trabajando = false
    @State private var error: String?
    @State private var aviso: String?

    private enum Paso { case pedirCorreo, ponerClave }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if paso == .pedirCorreo {
                        TextField(L.t("Correo", "Email"), text: $destino)
                            .textContentType(.emailAddress)
                            .keyboardType(.emailAddress)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    } else {
                        TextField(L.t("Código de verificación", "Verification code"), text: $codigo)
                            .keyboardType(.numberPad)
                            .textContentType(.oneTimeCode)
                        campoClave(L.t("Nueva contraseña", "New password"), $nueva, 1)
                        // **Se escribe dos veces** (25-sep). Con una sola, un
                        // error de tecleo quedaba guardado como contraseña y
                        // la persona no podía volver a entrar.
                        campoClave(L.t("Confirmar contraseña", "Confirm password"), $repetida, 2)
                    }
                } header: {
                    Text(paso == .pedirCorreo
                         ? L.t("Te enviaremos un código de verificación a tu correo.",
                               "We'll send a verification code to your email.")
                         : L.t("Escribe el código que te llegó y tu nueva contraseña.",
                               "Enter the code you received and your new password."))
                } footer: {
                    VStack(alignment: .leading, spacing: 8) {
                        if let error {
                            Text(error).foregroundStyle(Paleta.negativo)
                        }
                        if let aviso {
                            Text(aviso).foregroundStyle(Paleta.brand)
                        }
                        if paso == .pedirCorreo {
                            Text(L.t("Te enviaremos un código para poner una contraseña nueva. Revisa también la carpeta de spam.",
                                     "We'll send you a code to set a new password. Check your spam folder too."))
                        } else {
                            if !repetida.isEmpty && repetida != nueva {
                                Text(ReglasContrasena.textoNoCoinciden)
                                    .foregroundStyle(Paleta.negativo)
                            }
                            Text(ReglasContrasena.texto)
                                .foregroundStyle(!nueva.isEmpty && !ReglasContrasena.cumple(nueva)
                                                 ? Paleta.negativo : .secondary)
                        }
                    }
                }

                Section {
                    Button(action: avanzar) {
                        if trabajando {
                            ProgressView().frame(maxWidth: .infinity)
                        } else {
                            Text(paso == .pedirCorreo
                                 ? L.t("Enviar código", "Send code")
                                 : L.t("Cambiar contraseña", "Change password"))
                                .frame(maxWidth: .infinity)
                                .font(.body.weight(.semibold))
                        }
                    }
                    .disabled(trabajando || !completo)
                }
            }
            .navigationTitle(paso == .pedirCorreo
                             ? L.t("Recuperar contraseña", "Reset password")
                             : L.t("Nueva contraseña", "New password"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L.t("Volver", "Back")) { cerrar() }
                }
            }
        }
        .onAppear { destino = correo }
    }

    private var completo: Bool {
        switch paso {
        case .pedirCorreo: !destino.trimmingCharacters(in: .whitespaces).isEmpty
        case .ponerClave:  codigo.trimmingCharacters(in: .whitespaces).count >= 6
                           && ReglasContrasena.cumple(nueva) && nueva == repetida
        }
    }

    /// Un campo de contraseña con su ojo. Los dos campos comparten el mismo
    /// `verNueva`: quien quiere ver una quiere ver las dos, para compararlas.
    private func campoClave(_ titulo: String, _ texto: Binding<String>, _ cual: Int) -> some View {
        HStack(spacing: 0) {
            Group {
                if verNueva {
                    TextField(titulo, text: texto)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } else {
                    SecureField(titulo, text: texto)
                }
            }
            .textContentType(.newPassword)
            .focused($enClave, equals: cual)
            BotonOjo(visible: Binding(get: { verNueva }, set: { nuevo in
                // Como en la puerta: el teclado se queda en el campo donde se
                // estaba escribiendo, no se cierra al cambiar de vista.
                let donde = enClave
                verNueva = nuevo
                Task { @MainActor in enClave = donde }
            }))
        }
    }

    private func avanzar() {
        let limpio = destino.trimmingCharacters(in: .whitespaces)
        trabajando = true
        error = nil
        Task {
            switch paso {
            case .pedirCorreo:
                error = await sesion.enviarCodigoDeRecuperacion(correo: limpio)
                if error == nil {
                    aviso = L.t("Te enviamos un código a \(limpio). Revisa tu correo (y la carpeta de spam).",
                                "We sent a code to \(limpio). Check your email (and spam folder).")
                    paso = .ponerClave
                }
            case .ponerClave:
                error = await sesion.cambiarContrasena(
                    correo: limpio,
                    codigo: codigo.trimmingCharacters(in: .whitespaces),
                    nueva: nueva)
                // Con la sesión ya iniciada, cerrar la hoja deja ver la app.
                if error == nil { cerrar() }
            }
            trabajando = false
        }
    }
}

// MARK: - Configuración inicial

/// **La segunda mitad de la bienvenida, ya con sesión.**
///
/// Es el final del `Welcome.tsx` del web —nombre de iglesia, ciudad y moneda—
/// con sus mismos textos. Aquí va después del acceso y no antes por lo de
/// siempre: sin `auth.uid()` no se sabe a qué iglesia pertenece nadie.
///
/// **Cuándo aparece: cuando la iglesia no tiene nombre Y la bajada ya
/// terminó.** Las dos condiciones, no una. La primera sola es una trampa
/// conocida en este repo: la sincronización corre al arrancar, y una pantalla
/// que se dibuje antes de que acabe ve la iglesia vacía aunque tenga tres años
/// de datos en el servidor. Al segundo miembro que entra a una iglesia ya
/// montada no se le puede pedir que la configure otra vez.
///
/// **No lleva el "Explorar con datos de ejemplo" del web.** Allí ese botón
/// siembra la base de la propia iglesia con una congregación ficticia; aquí
/// eso escribiría en el Supabase de verdad. Lo equivalente en iOS es el modo
/// revisión, que se enciende al compilar y no se ofrece al usuario.
///
/// Cualquier miembro de la iglesia puede guardarla: la política
/// `actualizar_mi_iglesia` va por `church_id`, no por rol.
struct ConfiguracionInicialView: View {
    /// La sesión, si la iglesia **se acaba de crear en este aparato** (R3 del
    /// registro). Entonces el nombre ya se escribió: viene puesto y el cursor
    /// empieza en la ciudad.
    var alta: SesionSupabase?
    let alTerminar: () -> Void

    @State private var cfg = ConfiguracionIglesiaViewModel.compartido
    @State private var nombre = ""
    @State private var ciudad = ""
    @State private var moneda = Catalogos.monedaPorDefecto.codigo
    @State private var guardando = false
    @State private var error: String?
    @FocusState private var enfocado: Bool
    @FocusState private var enCiudad: Bool

    private var nombreVacio: Bool {
        nombre.trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// **Si hay que pedir la configuración inicial.** Vive aquí y no dentro de
    /// la raíz para poder probarla: es una regla con dos condiciones y una de
    /// ellas —la de la sincronización— es justo la que no se ve fallar.
    ///
    /// - **El nombre es el que siembra el registro.** `crear_perfil_al_registrarse`
    ///   crea la iglesia con `coalesce(nullif(meta->>'iglesia',''), 'Mi Iglesia')`,
    ///   así que una iglesia recién nacida NO se llama "": se llama
    ///   **"Mi Iglesia"**. El web compara contra ese literal
    ///   (`esPrimerArranque`) y aquí se hacía contra vacío — que no ocurre
    ///   nunca, o sea que esta pantalla no se enseñaba JAMÁS. Se descubrió el
    ///   8-sep-2026 mirando la cuenta de una persona real, no el código.
    ///   El vacío se sigue tratando como sin configurar, por si alguien lo
    ///   borra a mano.
    /// - `ultimaSincronizacion` no nula: la bajada terminó al menos una vez.
    ///   Sin esto, el primer arranque de un aparato ve la base local en blanco
    ///   y le pide al segundo miembro de una iglesia ya montada que la
    ///   configure otra vez — pisándole el nombre.
    /// - `yaConfigurado`: la bandera de este aparato, equivalente al
    ///   `localStorage` del web. Una iglesia puede llamarse "Mi Iglesia" de
    ///   verdad; sin esta bandera se le pediría configurarse en cada arranque.
    static func haceFalta(nombre: String,
                          ultimaSincronizacion: Date?,
                          yaConfigurado: Bool = false,
                          baseCaida: Bool = false) -> Bool {
        // **Con la base caída no se pide configurar nada.** Medido en un iPad
        // el 10-sep: con la base en memoria la configuración está vacía, así
        // que el nombre es el de fábrica y esta hoja se abría encima de la
        // franja que dice «nada de lo que captures aquí se está guardando».
        // Dos elementos contradiciéndose en la misma pantalla — y como la hoja
        // es modal, dejaba el iPad SIN SALIDA a Ajustes (`Show Sidebar` no se
        // podía tocar), que es justo donde se explica la avería.
        guard !baseCaida else { return false }
        guard ultimaSincronizacion != nil, !yaConfigurado else { return false }
        let n = nombre.trimmingCharacters(in: .whitespacesAndNewlines)
        return n.isEmpty || n.compare(Self.nombreSembrado,
                                      options: .caseInsensitive) == .orderedSame
    }

    /// El literal que escribe el disparador de registro en Supabase. Si
    /// cambia allí, cambia aquí: son el mismo dato en dos sitios y no hay
    /// forma de que el compilador lo note.
    static let nombreSembrado = "Mi Iglesia"

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(spacing: 8) {
                        Image(systemName: "building.2.fill")
                            .font(.escalada(42, weight: .light, relativeTo: .largeTitle))
                            .foregroundStyle(Paleta.brand)
                        Text(L.t("Bienvenido a Tamio", "Welcome to Tamio"))
                            .font(.title2.weight(.semibold))
                        Text(L.t("Configura tu iglesia en un minuto — todo se puede cambiar después en Ajustes.",
                                 "Set up your church in a minute — everything can be changed later in Settings."))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .listRowBackground(Color.clear)
                }

                Section {
                    // Los rótulos van CORTOS, como en el web: en una fila de
                    // teléfono "Nombre de la iglesia" no deja sitio para
                    // escribir. El largo se queda en Ajustes, que es donde hay
                    // espacio y donde se va a volver a leer.
                    campo(L.t("Iglesia", "Church"), $nombre,
                          L.t("p. ej. Iglesia Nueva Vida", "e.g. New Life Church"))
                        .focused($enfocado)
                        .submitLabel(.go)
                        .onChange(of: nombre) { if !nombreVacio { error = nil } }
                        // Sin el `if`: con el nombre vacío, "go" no hacía
                        // nada y no decía por qué. Ahora entra en `comenzar`,
                        // que es quien avisa.
                        .onSubmit { comenzar() }
                    campo(L.t("Ciudad", "City"), $ciudad,
                          L.t("Opcional", "Optional"))
                        .focused($enCiudad)
                        .submitLabel(.go)
                        .onSubmit { comenzar() }
                    FilaAlta(rotulo: L.t("Moneda", "Currency"), alto: 30) {
                        Picker(L.t("Moneda", "Currency"), selection: $moneda) {
                            ForEach(Catalogos.monedas) { m in
                                Text("\(m.codigo) \(m.simbolo)").tag(m.codigo)
                            }
                        }.labelsHidden()
                    }
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        if let error {
                            Label(error, systemImage: "exclamationmark.circle.fill")
                                .fontWeight(.medium)
                                .foregroundStyle(Paleta.negativo)
                        }
                        Text(L.t("La moneda se usa en todos los importes y en los PDF. Se puede cambiar después en Ajustes › Iglesia.",
                                 "The currency is used in every amount and in the PDFs. You can change it later in Settings › Church."))
                    }
                }
                .listRowBackground(Color(.secondarySystemGroupedBackground))

            }
            .listStyle(.insetGrouped)
            .navigationBarTitleDisplayMode(.inline)
            // **El botón fuera de la lista y en una barra de abajo.** Dentro
            // de la `List` el teclado lo tapaba entero: el campo se enfoca solo
            // al abrir, así que la primera vista de esta pantalla era un
            // formulario sin forma de continuar. Un `safeAreaInset` sube con
            // el teclado, medido con la app corriendo.
            // **Y `safeAreaBar`, no `safeAreaInset`.** Al quitar el `.bar`
            // que tenía debajo, un inset a secas deja pasar la lista NÍTIDA
            // por detrás del botón —"Currency · USD" cruzando por debajo de
            // "Get started"—, y `.scrollEdgeEffectStyle` no puede ayudar
            // porque un inset cualquiera no es una barra y no hay borde bajo
            // el que desvanecer. Con `safeAreaBar` sí lo es. Lo que NO cambia
            // es que suba con el teclado, que es la razón de que el botón viva
            // aquí fuera y no dentro de la `List`: vuelto a medir con la app
            // corriendo y el campo enfocado.
            .safeAreaBar(edge: .bottom) {
                Button(action: comenzar) {
                    if guardando {
                        HStack(spacing: 9) {
                            ProgressView().tint(Paleta.brand)
                            Text(L.t("Guardando…", "Saving…"))
                                .font(.body.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity)
                    } else {
                        Text(L.t("Comenzar", "Get started"))
                            .frame(maxWidth: .infinity)
                            .font(.body.weight(.semibold))
                    }
                }
                // **`.glassProminent` y no `.borderedProminent`.** El
                // bordeado es el botón lleno de UIKit: un rectángulo opaco de
                // color plano, que dentro de una barra de cristal se lee como
                // pegado encima. Con el estilo de cristal el relleno de marca
                // se mantiene —sigue siendo la acción principal, y la única de
                // la pantalla— pero refracta la lista que pasa por debajo.
                .buttonStyle(.glassProminent)
                .tint(Paleta.brand)
                .controlSize(.large)
                // **Solo se apaga mientras guarda, no por estar el nombre
                // vacío.** Deshabilitado por defecto, este botón medía 1.42:1
                // de contraste —lo peor de la app— y era lo PRIMERO que veía
                // alguien que estrena Tamio: un formulario y una barra gris sin
                // texto. No se puede arreglar desde la etiqueta: `.disabled`
                // sobre `.borderedProminent` no atenúa el texto, repinta el
                // botón entero, así que ni `apagadoLegible` ni un color
                // explícito ni el `tint` mueven el número (medido: 1.42:1 las
                // tres veces).
                //
                // Así que no se maquilla el botón apagado: se quita el motivo
                // de apagarlo. Ahora dice qué falta y lleva al campo, que es lo
                // que el usuario necesita saber. Mismo razonamiento que ya está
                // escrito en `RevisarView`: una cápsula que parece botón y no
                // responde promete algo que no cumple.
                .disabled(guardando)
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
            }
        }
        .interactiveDismissDisabled()
        .task {
            guard let alta else {
                moneda = cfg.config.moneda.isEmpty ? Catalogos.monedaPorDefecto.codigo
                                                   : cfg.config.moneda
                enfocado = true
                return
            }
            // Con lo que se escribió, sin esperar a la red. Solo falta si se
            // cerró Tamio en esta pantalla: entonces se baja, y sin hacer cola
            // detrás de la App Store.
            nombre = alta.iglesiaDelAlta
            enCiudad = true
            Task { await SuscripcionApple.compartido.mirarPrueba() }
            guard nombre.isEmpty else { return }
            await cfg.cargar()
            if nombre.isEmpty { nombre = cfg.config.nombre }
            await SesionSupabase.sincronizarYEsperar()
            await cfg.recargar()
            if nombre.isEmpty { nombre = cfg.config.nombre }
        }
    }

    private func campo(_ rotulo: String, _ bind: Binding<String>, _ ejemplo: String) -> some View {
        FilaAlta(rotulo: rotulo, alto: 30) {
            TextField(rotulo, text: bind,
                      prompt: Text(ejemplo).foregroundStyle(ColorDeAlta.ejemplo))
                .accessibilityLabel(rotulo)
        }
    }

    /// Guarda y espera. **`guardarYa()` y no dejar que lo recoja el guardado
    /// diferido**: si la app se cierra en los segundos siguientes, la iglesia
    /// se queda sin nombre y la pantalla vuelve a salir en el próximo arranque
    /// como si no se hubiera hecho nada.
    private func comenzar() {
        // Sin nombre no se puede seguir —una iglesia sin nombre no tiene
        // membrete—, pero eso se DICE, no se deja adivinar por un botón gris.
        guard !nombreVacio else {
            error = L.t("Escribe el nombre de la iglesia para continuar.",
                        "Enter your church's name to continue.")
            enfocado = true
            return
        }
        guardando = true
        error = nil
        if let alta {
            Task {
                error = await alta.guardarIglesiaNueva(
                    nombre: nombre.trimmingCharacters(in: .whitespaces),
                    ciudad: ciudad.trimmingCharacters(in: .whitespaces),
                    moneda: moneda)
                guardando = false
                if error == nil { alTerminar() }
            }
            return
        }
        Task {
            // **Sobre la ficha recién releída, no sobre la de memoria.**
            // Si todavía no ha bajado ninguna, no hay sobre qué escribir: se
            // dice, en vez de cerrar la hoja sin haber guardado nada.
            await cfg.recargar()
            if !cfg.hayFicha {
                await SesionSupabase.sincronizarYEsperar()
                await cfg.recargar()
            }
            guard cfg.hayFicha else {
                guardando = false
                error = SesionSupabase.textoSinConexion
                return
            }
            cfg.config.nombre = nombre.trimmingCharacters(in: .whitespaces)
            cfg.config.ciudad = ciudad.trimmingCharacters(in: .whitespaces)
            cfg.config.moneda = moneda
            await cfg.guardarYa()
            PreferenciasApp.iglesiaConfigurada = true
            // Que suba ahora y no en el próximo arranque: es el primer dato de
            // esta iglesia y el web lo está esperando.
            await MotorSincronizacion.compartido.sincronizar()
            guardando = false
            alTerminar()
        }
    }
}
