import SwiftUI

/// **La pantalla de acceso del Mac, según el handoff 7** (bloque `locked`).
///
/// Un panel verde de 380 a la izquierda —el lema y la promesa de que nada se
/// borra— y el formulario a la derecha: correo, contraseña con «Mostrar»,
/// el aviso del fallo encima del botón y «¿Olvidaste tu contraseña?».
///
/// **Dos piezas del handoff no entran, y no por olvido:**
///
/// - **«Mantener la sesión en este Mac».** Cerrar la sesión en Tamio BORRA
///   la base del aparato (`SesionSupabase.cerrarSesion` → `BaseLocal.limpiar`),
///   porque los datos de una iglesia no pueden quedarse para el siguiente que
///   entre. Con la casilla desmarcada, cerrar la app se llevaría lo que aún
///   no hubiera subido —la ofrenda capturada sin señal—.
/// - **«Desbloquear con Touch ID».** Aquí se llega SIN sesión, y Touch ID no
///   puede iniciarla sin guardar la contraseña. El desbloqueo con Touch ID
///   existe y es el candado (`CandadoMac`), que tapa una sesión ya abierta.
///
/// Decidido por Iván el 24-sep: las dos se quedan fuera.
///
/// Se apoya en el MISMO `SesionSupabase` que el iPhone: mismas credenciales,
/// mismo perfil, mismo rol.
struct AccesoMac: View {
    let sesion: SesionSupabase

    @State private var correo = ""
    @State private var contrasena = ""
    @State private var mostrar = false
    @State private var recuperando = false
    /// El registro a medias. Sobrevive a «Cancelar»: lo escrito sigue ahí.
    /// Se crea UNA vez, en el `init`: creado dentro de la hoja, cada redibujo
    /// estrenaba uno y borraba lo que se acababa de escribir.
    @State private var registro: RegistroTamio
    @State private var registrando = false
    /// Al cerrar el alta, si hay que abrir «Recuperar la contraseña». Dos
    /// hojas a la vez no pueden: espera a que la primera se vaya.
    @State private var recuperarAlCerrar = false
    /// Al terminar el alta: la raíz abre la ventana y ofrece la suscripción.
    let alConfigurar: () -> Void

    init(sesion: SesionSupabase, alConfigurar: @escaping () -> Void = {}) {
        self.sesion = sesion
        self.alConfigurar = alConfigurar
        _registro = State(initialValue: RegistroTamio(sesion: sesion))
    }

    /// El aviso de campos vacíos, que es de esta pantalla y no del servidor.
    @State private var faltanDatos = false
    @FocusState private var foco: Casilla?

    private enum Casilla { case correo, contrasena }

    @Environment(\.colorScheme) private var esquema
    /// **El texto sobre el verde, legible en los dos modos.** En oscuro el
    /// verde de marca se aclara y el blanco encima daba 2,41:1 (medido); el
    /// handoff «Trae tus datos» usa ahí texto casi negro (`--sobre`), que es
    /// lo que decide `Paleta.sobre`.
    private var sobreVerde: Color { Paleta.sobre(Paleta.brand, esquema) }
    private var relleno: Color { esquema == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.05) }

    /// El error que se enseña: el de los campos vacíos o el del servidor.
    private var error: String? {
        faltanDatos ? L.t("Escribe tu correo y tu contraseña.", "Type your email and your password.")
                    : sesion.error
    }

    var body: some View {
        HStack(spacing: 0) {
            panel
            formulario
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.background)
        }
        .ignoresSafeArea()
        .toolbar(removing: .title)
        .toolbarBackground(.hidden, for: .windowToolbar)
        .sheet(isPresented: $recuperando) {
            RecuperarContrasenaMac(sesion: sesion, correoInicial: correo)
        }
        .sheet(isPresented: $registrando, onDismiss: {
            if !registro.correoLimpio.isEmpty { correo = registro.correoLimpio }
            if recuperarAlCerrar { recuperarAlCerrar = false; recuperando = true }
        }) {
            PanelDeAltaMac(sesion: sesion, registro: registro) {
                recuperarAlCerrar = true
                registrando = false
            } alConfigurar: {
                registrando = false
                Task {
                    // Que la hoja se vaya antes que la ventana que la sostiene.
                    try? await Task.sleep(for: .milliseconds(350))
                    alConfigurar()
                }
            }
        }
        .onAppear {
            foco = .correo
            // Cerró Tamio con la cuenta ya creada y sin configurar.
            if sesion.configurando { registrando = true }
        }
    }

    private func crearCuenta() {
        let escrito = correo.trimmingCharacters(in: .whitespaces)
        if !escrito.isEmpty { registro.correo = escrito }
        registro.paso = .datos
        faltanDatos = false
        sesion.limpiarError()
        registrando = true
    }

    // MARK: El panel verde

    private var panel: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image("LogoTamio")
                    .resizable()
                    .scaledToFit()
                    .frame(width: Letra.pt(34), height: Letra.pt(34))
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                Text("Tamio")
                    .font(.sistema(size: 19, weight: .bold))
                    .tracking(-0.19)
            }
            Text(L.t("Los libros de la iglesia, en orden.", "The church’s books, kept straight."))
                .font(.sistema(size: 27, weight: .bold))
                .tracking(-0.54)
                .lineSpacing(4)
                .padding(.top, 44)
                .fixedSize(horizontal: false, vertical: true)
            Text(L.t("Tesorería y Secretaría en un solo sitio. Lo que registras en este Mac es tuyo aunque no haya señal: se sincroniza cuando la hay.",
                     "Treasury and Secretary in one place. What you record on this Mac is yours even with no signal: it syncs when there is one."))
                .font(.sistema(size: 13.5))
                .lineSpacing(5)
                .foregroundStyle(sobreVerde.opacity(0.9))
                .padding(.top, 12)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 20)
            Text(L.t("Cada apunte queda con tu nombre. Nada se borra.",
                     "Every entry is logged with your name. Nothing is deleted."))
                .font(.sistema(size: 12))
                .foregroundStyle(sobreVerde.opacity(0.82))
        }
        .foregroundStyle(sobreVerde)
        // 46 de la barra de título que el verde cubre, como en la bienvenida.
        .padding(.top, 30 + 46)
        .padding(.bottom, 30)
        .padding(.horizontal, 32)
        .frame(width: Letra.pt(380), alignment: .leading)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Paleta.brand)
    }

    // MARK: El formulario

    private var formulario: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(L.t("Iniciar sesión", "Sign in"))
                .font(.sistema(size: 21, weight: .bold))
                .tracking(-0.21)
            Text(L.t("Con la cuenta que te dio tu iglesia.", "With the account your church gave you."))
                .font(.sistema(size: 12.5))
                .foregroundStyle(.secondary)
                .padding(.top, 4)

            VStack(alignment: .leading, spacing: 5) {
                Text(L.t("Correo", "Email"))
                    .font(.sistema(size: 11.5)).foregroundStyle(.secondary)
                TextField("", text: $correo, prompt: Text(verbatim: "nombre@iglesia.org"))
                    .textContentType(.username)
                    .focused($foco, equals: .correo)
                    .onSubmit { foco = .contrasena }
                    .modifier(CasillaAcceso(relleno: relleno, conError: error != nil))
            }
            .padding(.top, 22)

            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(L.t("Contraseña", "Password"))
                        .font(.sistema(size: 11.5)).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    Button(mostrar ? L.t("Ocultar", "Hide") : L.t("Mostrar", "Show")) { mostrar.toggle() }
                        .buttonStyle(.plain)
                        .font(.sistema(size: 11.5))
                        .foregroundStyle(Paleta.enlace)
                }
                Group {
                    if mostrar {
                        TextField("", text: $contrasena, prompt: Text(verbatim: "••••••••"))
                    } else {
                        SecureField("", text: $contrasena, prompt: Text(verbatim: "••••••••"))
                    }
                }
                .textContentType(.password)
                .focused($foco, equals: .contrasena)
                .onSubmit { entrar() }
                .modifier(CasillaAcceso(relleno: relleno, conError: error != nil))
            }
            .padding(.top, 12)

            // El fallo, donde se mira después de pulsar: justo encima del
            // botón y no en una esquina.
            if let error {
                HStack(spacing: 9) {
                    Image(systemName: "exclamationmark.circle")
                        .foregroundStyle(Paleta.negativo)
                    Text(error)
                        .font(.sistema(size: 12.5))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 13).padding(.vertical, 10)
                .background(Paleta.negativo.opacity(0.12),
                            in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                .padding(.top, 12)
            }

            HStack {
                Spacer(minLength: 0)
                Button(L.t("¿Olvidaste tu contraseña?", "Forgot your password?")) { recuperando = true }
                    .buttonStyle(.plain)
                    .font(.sistema(size: 12.5))
                    .foregroundStyle(Paleta.enlace)
            }
            .padding(.top, 16)

            Button(action: entrar) {
                HStack(spacing: 8) {
                    if sesion.ocupada { ProgressView().controlSize(.small).tint(sobreVerde) }
                    Text(sesion.ocupada ? L.t("Entrando…", "Signing in…")
                                        : L.t("Iniciar sesión", "Sign in"))
                        .font(.sistema(size: 14, weight: .semibold))
                    if !sesion.ocupada { Text("↩").opacity(0.75) }
                }
                .foregroundStyle(sobreVerde)
                .frame(maxWidth: .infinity, minHeight: Letra.pt(40))
                .background(Paleta.brand, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(sesion.ocupada)
            .keyboardShortcut(.defaultAction)
            .padding(.top, 20)

            Rectangle().fill(Color.primary.opacity(0.12)).frame(height: 1)
                .padding(.top, 22)
            HStack(spacing: 5) {
                Text(L.t("¿Tu iglesia es nueva en Tamio?", "New to Tamio?"))
                    .foregroundStyle(ColorDeAlta.rotulo)
                Button(L.t("Crear cuenta", "Create an account"), action: crearCuenta)
                    .buttonStyle(.plain)
                    .fontWeight(.semibold)
                    .foregroundStyle(Paleta.enlace)
                    .disabled(sesion.ocupada)
                    .accessibilityIdentifier("crearCuenta")
            }
            .font(.sistema(size: 13))
            .frame(maxWidth: .infinity)
            .padding(.top, 14)
        }
        .frame(maxWidth: Letra.pt(420))
        .padding(.horizontal, 46)
        .padding(.bottom, 40)
        // Y el del servidor también: si se queda, parece que lo recién
        // corregido sigue mal (25-sep, igual que en el iPhone).
        .onChange(of: correo) { faltanDatos = false; sesion.limpiarError() }
        .onChange(of: contrasena) { faltanDatos = false; sesion.limpiarError() }
    }

    /// **El botón no se apaga: avisa**, como en el handoff. Apagado no decía
    /// por qué no se podía entrar; ahora lo dice encima del botón.
    private func entrar() {
        let c = correo.trimmingCharacters(in: .whitespaces)
        guard !c.isEmpty, !contrasena.trimmingCharacters(in: .whitespaces).isEmpty else {
            faltanDatos = true
            return
        }
        guard !sesion.ocupada else { return }
        Task {
            await sesion.iniciarSesion(correo: c, contrasena: contrasena)
            // Creó la cuenta y no llegó a poner el código: otro, y a escribirlo.
            guard let pendiente = sesion.sinConfirmar else { return }
            registro.correo = pendiente
            registro.contrasena = contrasena
            registrando = true
            await registro.retomarDesdeLaPuerta()
        }
    }
}

// MARK: - Crear la cuenta

/// **El alta en el Mac: un panel de 500 sobre la puerta, en tres pasos.** En el
/// iPhone son pantallas que se empujan; aquí una hoja cuyo contenido cambia sin
/// cerrarse, con sus botones abajo a la derecha.
///
/// El paso 3 no tiene «Cancelar» ni se cierra con Esc: la cuenta ya existe y
/// sin nombre de iglesia ni moneda no hay nada que abrir.
private struct PanelDeAltaMac: View {
    let sesion: SesionSupabase
    @Bindable var registro: RegistroTamio
    let recuperar: () -> Void
    let alConfigurar: () -> Void

    @Environment(\.dismiss) private var cerrar
    @Environment(\.colorScheme) private var esquema
    @State private var mostrar = false
    @State private var iglesia = ""
    @State private var ciudad = ""
    @State private var moneda = Catalogos.monedaPorDefecto.codigo
    @State private var guardando = false
    @State private var error: String?
    @FocusState private var foco: Casilla?
    @FocusState private var enCodigo: Bool

    private enum Casilla { case nombre, iglesia, correo, clave, nombreFinal, ciudad }

    private var paso: Int { sesion.configurando ? 3 : (registro.paso == .datos ? 1 : 2) }
    private let anchoRotulo: CGFloat = 128

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            encabezado
            switch paso {
            case 1: datos
            case 2: codigo
            default: configura
            }
            pie
            if paso == 1 {
                LineaLegal(letra: .sistema(size: 11.5))
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .disabled(registro.enviando)
            }
        }
        .padding(20)
        .frame(width: Letra.pt(500))
        .interactiveDismissDisabled(paso == 3 || registro.enviando || registro.comprobando)
        .task(id: paso) {
            switch paso {
            case 1: foco = registro.nombre.isEmpty ? .nombre : .clave
            case 2: enCodigo = true
            default: await prepararPaso3()
            }
        }
        .onChange(of: registro.aviso) { _, a in
            guard case .general(let t)? = a else { return }
            AccessibilityNotification.Announcement(t).post()
        }
    }

    private var encabezado: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(paso == 1 ? L.t("Crear cuenta", "Create account")
                     : paso == 2 ? L.t("Revisa tu correo", "Check your email")
                     : L.t("Configura tu iglesia", "Set up your church"))
                    .font(.sistema(size: 17, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 12)
                Text(L.t("Paso \(paso) de 3", "Step \(paso) of 3"))
                    .font(.sistema(size: 12))
                    .foregroundStyle(ColorDeAlta.rotulo)
            }
            Group {
                if paso == 2 {
                    Text(L.t("Te mandamos un código a ", "We sent a code to "))
                        .foregroundStyle(ColorDeAlta.rotulo)
                    + Text(registro.correoLimpio).fontWeight(.semibold)
                } else {
                    Text(paso == 1
                         ? L.t("Se crea tu iglesia en Tamio y tú quedas como su administrador.",
                               "This creates your church in Tamio and makes you its administrator.")
                         : L.t("Revisa el nombre y añade lo que falta. Todo se puede cambiar después en Configuración › Iglesia.",
                               "Check the name and add what’s missing. Everything can be changed later in Settings › Church."))
                        .foregroundStyle(ColorDeAlta.rotulo)
                }
            }
            .font(.sistema(size: 12.5))
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Paso 1

    private var datos: some View {
        VStack(alignment: .leading, spacing: 10) {
            fila(L.t("Tu nombre", "Your name")) {
                TextField("", text: $registro.nombre,
                          prompt: ejemplo(L.t("Nombre y apellido", "First and last name")))
                    .textContentType(.name)
                    .accessibilityLabel(L.t("Tu nombre", "Your name"))
                    .focused($foco, equals: .nombre)
                    .onSubmit { foco = .iglesia }
                    .modifier(casilla(.nombre))
            }
            fila(L.t("Nombre de la iglesia", "Church name")) {
                TextField("", text: $registro.iglesia,
                          prompt: ejemplo(L.t("p. ej. Iglesia Nueva Vida", "e.g. New Life Church")))
                    .accessibilityLabel(L.t("Nombre de la iglesia", "Church name"))
                    .focused($foco, equals: .iglesia)
                    .onSubmit { foco = .correo }
                    .modifier(casilla(.iglesia))
            }
            fila(L.t("Correo", "Email")) {
                TextField("", text: $registro.correo,
                          prompt: ejemplo(L.t("nombre@iglesia.org", "name@church.org")))
                    // `.emailAddress` y no `.username`: aquí el Mac desplegaría
                    // las contraseñas guardadas encima del formulario.
                    .textContentType(.emailAddress)
                    .accessibilityLabel(L.t("Correo", "Email"))
                    .focused($foco, equals: .correo)
                    .onSubmit { foco = .clave }
                    .modifier(casilla(.correo, conError: registro.aviso == .correoExiste))
            }
            if registro.aviso == .correoExiste {
                AvisoAltaMac(texto: L.t("Ese correo ya tiene una cuenta en Tamio.",
                                        "That email already has a Tamio account.")) {
                    HStack(spacing: 16) {
                        enlace(L.t("Entrar", "Sign in")) { cerrar() }
                        enlace(L.t("Olvidé mi contraseña", "I forgot my password"), recuperar)
                    }
                }
                .padding(.leading, Letra.pt(anchoRotulo) + 10)
            }
            fila(L.t("Contraseña", "Password")) {
                HStack(spacing: 10) {
                    Group {
                        if mostrar {
                            TextField("", text: $registro.contrasena, prompt: ejemplo("••••••••"))
                        } else {
                            SecureField("", text: $registro.contrasena, prompt: ejemplo("••••••••"))
                        }
                    }
                    .textContentType(.newPassword)
                    .accessibilityLabel(L.t("Contraseña", "Password"))
                    .focused($foco, equals: .clave)
                    .modifier(casilla(.clave))
                    Button(mostrar ? L.t("Ocultar", "Hide") : L.t("Mostrar", "Show")) {
                        let estaba = foco
                        mostrar.toggle()
                        Task { @MainActor in foco = estaba }
                    }
                    .buttonStyle(.plain)
                    .font(.sistema(size: 12))
                    .foregroundStyle(Paleta.enlace)
                }
            }
            ReglaPorPartes(contrasena: registro.contrasena, letra: .sistema(size: 12), separacion: 5)
                .padding(.leading, Letra.pt(anchoRotulo) + 10)
            if case .general(let t)? = registro.aviso {
                AvisoAltaMac(texto: t) { EmptyView() }
            }
        }
        .disabled(registro.enviando)
    }

    // MARK: Paso 2

    private var codigo: some View {
        VStack(alignment: .leading, spacing: 12) {
            CajasDelCodigo(registro: registro, foco: $enCodigo, ancho: Letra.pt(44), alto: Letra.pt(48),
                           radio: 9, letra: .sistema(size: 22, weight: .semibold), fondo: fondoCasilla)
            EstadoDelCodigo(registro: registro, letra: .sistema(size: 12.5), letraNota: .sistema(size: 12.5),
                            altoDeToque: 24)
        }
    }

    // MARK: Paso 3

    private var configura: some View {
        VStack(alignment: .leading, spacing: 10) {
            fila(L.t("Nombre de la iglesia", "Church name")) {
                TextField("", text: $iglesia, prompt: ejemplo(L.t("p. ej. Iglesia Nueva Vida", "e.g. New Life Church")))
                    .accessibilityLabel(L.t("Nombre de la iglesia", "Church name"))
                    .focused($foco, equals: .nombreFinal)
                    .onSubmit { foco = .ciudad }
                    .modifier(casilla(.nombreFinal, conError: error != nil && iglesiaVacia))
            }
            fila(L.t("Ciudad", "City")) {
                TextField("", text: $ciudad, prompt: ejemplo(L.t("Opcional", "Optional")))
                    .accessibilityLabel(L.t("Ciudad", "City"))
                    .focused($foco, equals: .ciudad)
                    .modifier(casilla(.ciudad))
            }
            fila(L.t("Moneda", "Currency")) {
                Picker(L.t("Moneda", "Currency"), selection: $moneda) {
                    ForEach(Catalogos.monedas) { Text($0.etiqueta).tag($0.codigo) }
                }
                .labelsHidden()
                .fixedSize()
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Text(L.t("La moneda se usa en todos los importes y en los PDF.",
                     "The currency is used in every amount and in the PDFs."))
                .font(.sistema(size: 12))
                .foregroundStyle(ColorDeAlta.rotulo)
                .padding(.leading, Letra.pt(anchoRotulo) + 10)
            if let error { AvisoAltaMac(texto: error) { EmptyView() } }
        }
        .disabled(guardando)
        .onChange(of: iglesia) { error = nil }
    }

    private var iglesiaVacia: Bool { iglesia.trimmingCharacters(in: .whitespaces).isEmpty }

    private func prepararPaso3() async {
        iglesia = sesion.iglesiaDelAlta
        foco = .ciudad
        Task { await SuscripcionApple.compartido.mirarPrueba() }
        guard iglesia.isEmpty else { return }
        // Se cerró Tamio en este paso: el nombre lo sabe el servidor, y no hace
        // cola detrás de la App Store.
        let cfg = ConfiguracionIglesiaViewModel.compartido
        await cfg.cargar()
        if iglesia.isEmpty { iglesia = cfg.config.nombre }
        await SesionSupabase.sincronizarYEsperar()
        await cfg.recargar()
        if iglesia.isEmpty { iglesia = cfg.config.nombre }
    }

    private func comenzar() {
        guard !iglesiaVacia else {
            error = L.t("Escribe el nombre de la iglesia para continuar.",
                        "Enter your church’s name to continue.")
            foco = .nombreFinal
            return
        }
        guardando = true
        error = nil
        Task {
            error = await sesion.guardarIglesiaNueva(nombre: iglesia.trimmingCharacters(in: .whitespaces),
                                                     ciudad: ciudad.trimmingCharacters(in: .whitespaces),
                                                     moneda: moneda)
            guardando = false
            if error == nil { alConfigurar() }
        }
    }

    // MARK: Los botones

    private var pie: some View {
        HStack(spacing: 8) {
            if paso == 1 {
                Text(L.t("Ya tengo cuenta ·", "I already have an account ·"))
                    .font(.sistema(size: 12.5))
                    .foregroundStyle(ColorDeAlta.rotulo)
                enlace(L.t("Entrar", "Sign in")) { cerrar() }.disabled(registro.enviando)
            } else if paso == 2 {
                enlace(L.t("Cambiar el correo", "Change the email")) { registro.paso = .datos }
                    .disabled(registro.comprobando)
            }
            Spacer(minLength: 12)
            if paso < 3 {
                Button(L.t("Cancelar", "Cancel")) { cerrar() }
                    .buttonStyle(BotonAltaMac(principal: false))
                    .keyboardShortcut(.cancelAction)
                    .disabled(registro.enviando || registro.comprobando)
            }
            Button(action: seguir) {
                HStack(spacing: 7) {
                    if ocupado { ProgressView().controlSize(.small).tint(Paleta.sobreRelleno) }
                    Text(rotuloSeguir)
                }
            }
            .buttonStyle(BotonAltaMac(principal: true, ocupado: ocupado))
            .keyboardShortcut(.defaultAction)
            .disabled(ocupado || !puedeSeguir)
            .accessibilityIdentifier("continuarAlta")
        }
        .padding(.top, 2)
    }

    private var ocupado: Bool { registro.enviando || registro.comprobando || guardando }
    private var puedeSeguir: Bool {
        switch paso {
        case 1: registro.puedeContinuar
        case 2: registro.codigo.count == RegistroTamio.cifras
        default: true
        }
    }
    private var rotuloSeguir: String {
        if guardando { return L.t("Guardando…", "Saving…") }
        if registro.enviando { return L.t("Creando tu cuenta…", "Creating your account…") }
        return paso == 3 ? L.t("Comenzar", "Get started") : L.t("Continuar", "Continue")
    }

    private func seguir() {
        switch paso {
        case 1: Task { await registro.continuar() }
        case 2: Task { await registro.comprobar() }
        default: comenzar()
        }
    }

    // MARK: Piezas

    private var fondoCasilla: Color { esquema == .dark ? Color(hex: 0x3A3A3D) : .white }
    private func ejemplo(_ t: String) -> Text { Text(t).foregroundStyle(ColorDeAlta.ejemplo) }
    private func casilla(_ c: Casilla, conError: Bool = false) -> CasillaAltaMac {
        CasillaAltaMac(fondo: fondoCasilla, enfocada: foco == c, conError: conError)
    }

    private func enlace(_ t: String, _ accion: @escaping () -> Void) -> some View {
        Button(t, action: accion)
            .buttonStyle(.plain)
            .font(.sistema(size: 12.5, weight: .semibold))
            .foregroundStyle(Paleta.enlace)
            .frame(minHeight: 24)
    }

    private func fila<C: View>(_ rotulo: String, @ViewBuilder _ contenido: () -> C) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(rotulo)
                .font(.sistema(size: 13))
                .frame(width: Letra.pt(anchoRotulo), alignment: .trailing)
                .accessibilityHidden(true)
            contenido().frame(maxWidth: .infinity)
        }
    }
}

private struct CasillaAltaMac: ViewModifier {
    let fondo: Color
    let enfocada: Bool
    let conError: Bool

    func body(content: Content) -> some View {
        let forma = RoundedRectangle(cornerRadius: 7, style: .continuous)
        content
            .textFieldStyle(.plain)
            .font(.sistema(size: 13))
            .padding(.horizontal, 8)
            .frame(minHeight: Letra.pt(28))
            .background(fondo, in: forma)
            .overlay { forma.strokeBorder(conError ? Paleta.negativo : enfocada ? Paleta.brand
                                                    : Color.primary.opacity(0.18), lineWidth: 1) }
            .background { if enfocada { forma.stroke(Paleta.brand.opacity(0.35), lineWidth: 6) } }
    }
}

/// Los botones del panel. Con su propio apagado, legible: «Continuar» está
/// apagado casi todo el rato, mientras se escribe.
private struct BotonAltaMac: ButtonStyle {
    let principal: Bool
    var ocupado = false
    @Environment(\.isEnabled) private var activo
    @Environment(\.colorScheme) private var esquema

    func makeBody(configuration: Configuration) -> some View {
        let lleno = principal && (activo || ocupado)
        let forma = RoundedRectangle(cornerRadius: 8, style: .continuous)
        configuration.label
            .font(.sistema(size: 13, weight: principal ? .semibold : .regular))
            .foregroundStyle(lleno ? Paleta.sobreRelleno : principal ? ColorDeAlta.rotulo : .primary)
            .padding(.horizontal, 14)
            .frame(minWidth: Letra.pt(84), minHeight: Letra.pt(30))
            .background(lleno ? Paleta.brand
                        : principal ? ColorDeAlta.botonApagado
                        : esquema == .dark ? Color(hex: 0x3A3A3D) : .white, in: forma)
            .overlay { if !principal { forma.strokeBorder(Color.primary.opacity(0.18), lineWidth: 1) } }
            .opacity(configuration.isPressed ? 0.8 : (principal || activo ? 1 : 0.6))
            .contentShape(forma)
    }
}

private struct AvisoAltaMac<Salidas: View>: View {
    let texto: String
    @ViewBuilder var salidas: Salidas

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "exclamationmark.circle.fill").foregroundStyle(Paleta.negativo)
            VStack(alignment: .leading, spacing: 2) {
                Text(texto).fixedSize(horizontal: false, vertical: true)
                salidas
            }
            Spacer(minLength: 0)
        }
        .font(.sistema(size: 12.5))
        .padding(.horizontal, 11).padding(.vertical, 8)
        .background(ColorDeAlta.fondoAviso, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

/// La casilla del handoff: relleno suave, radio 9 y un filo que se pone rojo
/// cuando hay un fallo.
private struct CasillaAcceso: ViewModifier {
    let relleno: Color
    let conError: Bool
    func body(content: Content) -> some View {
        content
            .textFieldStyle(.plain)
            .font(.sistema(size: 13))
            .padding(.horizontal, 12).padding(.vertical, 9)
            .background(relleno, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(conError ? Paleta.negativo : Color.primary.opacity(0.12), lineWidth: 1))
    }
}

// MARK: - La bienvenida

/// **La bienvenida del Mac: una sola pantalla que dice dónde está cada cosa.**
///
/// Es la del handoff (`welVals()` y el bloque `welcome` de `Tamio macOS.dc.html`)
/// y no el recorrido de cuatro diapositivas del iPhone. Allí se desliza con el
/// dedo; aquí una ventana enseña las tres áreas a la vez y se quita de en medio
/// con un ↩. Es la regla de que el Mac, el iPad y el iPhone son apps distintas.
///
/// **Va ANTES del acceso**, como en el handoff —`welcome` gana a `locked`— y como
/// en iOS. Por eso el saludo y la iglesia son condicionales: sin sesión no se
/// sabe quién es ni de qué iglesia, porque RLS exige `auth.uid()`. Con sesión
/// —un Mac que ya había entrado, o volviendo a ella desde Ayuda— salen el
/// nombre y la iglesia de verdad, que es lo que dibuja el handoff.
///
/// La bandera es la MISMA del iPhone, `PreferenciasApp.bienvenidaVista`: del
/// aparato, y el reinicio de fábrica la borra.
struct BienvenidaMac: View {
    let sesion: SesionSupabase
    /// Se llama con "Empezar". Quien manda la bandera es la raíz.
    let alEmpezar: () -> Void

    @State private var iglesia = ConfiguracionIglesiaViewModel.compartido
    @Environment(\.colorScheme) private var esquema
    /// **El texto sobre el verde, legible en los dos modos.** En oscuro el
    /// verde de marca se aclara y el blanco encima daba 2,41:1 (medido); el
    /// handoff «Trae tus datos» usa ahí texto casi negro (`--sobre`), que es
    /// lo que decide `Paleta.sobre`.
    private var sobreVerde: Color { Paleta.sobre(Paleta.brand, esquema) }

    private struct Tarjeta {
        let icono: String
        let titulo: String
        let texto: String
        let donde: String
    }

    /// Los tres textos del handoff, palabra por palabra. Los iconos son los SF
    /// Symbols que dibujan lo mismo que sus trazos: una hoja con renglones, dos
    /// personas y una caja de archivo.
    private var tarjetas: [Tarjeta] {
        [.init(icono: "doc.text",
               titulo: L.t("Dinero que cuadra", "Money that adds up"),
               texto: L.t("Ofrendas, gastos y depósitos, cada uno con su folio, su comprobante y el nombre de quien lo registró.",
                          "Offerings, expenses and deposits, each one with its folio, its receipt and the name of whoever recorded it."),
               donde: L.t("Tesorería · Inicio, Movimientos, Depósitos",
                          "Treasury · Home, Movements, Deposits")),
         .init(icono: "person.2",
               titulo: L.t("Personas a las que se conoce", "People who are known"),
               texto: L.t("El registro, las ausencias, el seguimiento y las cartas de traslado salen de la misma ficha: la persona se escribe una vez.",
                          "The registry, absences, follow-up and transfer letters come out of the same file: you write the person once."),
               donde: L.t("Secretaría · Membresía, Servicios, Cartas",
                          "Secretary · Membership, Services, Letters")),
         .init(icono: "archivebox",
               titulo: L.t("Un registro que se queda", "A record that stays"),
               texto: L.t("Actas, registro y reportes. Nada se borra: una corrección se escribe junto a lo que corrige.",
                          "Minutes, log and reports. Nothing is deleted: a correction is written down next to what it corrects."),
               donde: L.t("Actas, Registro, Reportes", "Minutes, Log, Reports"))]
    }

    private var haySesion: Bool {
        if case .autenticada = sesion.estado { return true }
        return false
    }

    /// El nombre de pila, como en "Welcome to Tamio, Iván.". Sin sesión, nada.
    private var nombre: String? {
        guard haySesion,
              let primero = sesion.perfil.nombre.split(separator: " ").first
        else { return nil }
        return String(primero)
    }

    private var titulo: String {
        if let nombre {
            return L.t("Te damos la bienvenida a Tamio, \(nombre).", "Welcome to Tamio, \(nombre).")
        }
        return L.t("Te damos la bienvenida a Tamio.", "Welcome to Tamio.")
    }

    /// "Cornerstone Church" solo si hay sesión y la iglesia ya tiene nombre;
    /// antes de entrar, la configuración que hay es la de fábrica.
    private var deLaIglesia: String {
        let n = iglesia.config.nombre.trimmingCharacters(in: .whitespaces)
        guard haySesion, !n.isEmpty else {
            return L.t("de tu iglesia", "of your church")
        }
        return L.t("de \(n)", "of \(n)")
    }

    // Los rellenos del handoff que la paleta no tiene con nombre.
    private var rellenoMarca: Color { Paleta.brand.opacity(esquema == .dark ? 0.22 : 0.12) }
    /// `--content`: el suelo de las tres tarjetas.
    private var fondoTarjetas: Color { esquema == .dark ? Color(white: 0x1E / 255) : .white }
    /// `--surface2`: el pie.
    private var fondoPie: Color { esquema == .dark ? Color(white: 0x2B / 255) : Color(white: 0xF6 / 255) }

    var body: some View {
        VStack(spacing: 0) {
            cabecera
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Paleta.brand)
            Rectangle().fill(Color.filo.opacity(0.10)).frame(height: 0.5)
            fila
            Rectangle().fill(Color.filo.opacity(0.10)).frame(height: 0.5)
            pie
        }
        // El verde sube hasta el borde de arriba, por debajo de los semáforos,
        // como en el handoff: la barra de título no se pinta aparte.
        .ignoresSafeArea()
        .toolbar(removing: .title)
        .toolbarBackground(.hidden, for: .windowToolbar)
    }

    private var cabecera: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image("LogoTamio")
                    .resizable()
                    .scaledToFit()
                    .frame(width: Letra.pt(40), height: Letra.pt(40))
                    .shadow(color: .black.opacity(0.25), radius: 3, y: 2)
                Text("Tamio")
                    .font(.sistema(size: 19, weight: .bold))
                    .tracking(-0.19)
                Text(L.t("para Mac", "for Mac"))
                    .font(.sistema(size: 11.5, weight: .semibold))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3)
                    .background(sobreVerde.opacity(0.16), in: Capsule())
                    .padding(.leading, 4)
            }

            Text(titulo)
                .font(.sistema(size: 36, weight: .bold))
                .tracking(-0.9)
                .frame(maxWidth: Letra.pt(620))
                .padding(.top, 34)

            Text(L.t("La tesorería y la secretaría \(deLaIglesia), juntas en este Mac. Esto es solo para que sepas dónde está cada cosa.",
                     "The treasury and the secretary’s desk \(deLaIglesia), together on this Mac. This is only so you know where things are."))
                .font(.sistema(size: 14.5))
                .lineSpacing(5.5)
                .foregroundStyle(sobreVerde.opacity(0.92))
                .frame(maxWidth: Letra.pt(560))
                .padding(.top, 14)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .foregroundStyle(sobreVerde)
        // 46 de la barra de título que el handoff dibuja dentro del verde, más
        // sus 6 de aire; 38 abajo.
        .padding(.top, 52)
        .padding(.bottom, 38)
        .padding(.horizontal, 54)
    }

    /// Las tres áreas, separadas por un filo de un punto como el `gap:1px` del
    /// handoff sobre su `--sep`.
    private var fila: some View {
        HStack(spacing: 0) {
            ForEach(Array(tarjetas.enumerated()), id: \.offset) { i, t in
                if i > 0 {
                    Rectangle().fill(Color.filo.opacity(0.10)).frame(width: 1)
                }
                tarjeta(t)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .background(fondoTarjetas)
    }

    private func tarjeta(_ t: Tarjeta) -> some View {
        VStack(spacing: 10) {
            Image(systemName: t.icono)
                .font(.sistema(size: 15, weight: .regular))
                .foregroundStyle(Paleta.brand)
                .frame(width: Letra.pt(30), height: Letra.pt(30))
                .background(rellenoMarca, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            Text(t.titulo)
                .font(.sistema(size: 14.5, weight: .semibold))
                .tracking(-0.145)
            Text(t.texto)
                .font(.sistema(size: 12.5))
                .lineSpacing(5)
                .foregroundStyle(.secondary)
            Text(t.donde)
                .font(.sistema(size: 11.5))
                .foregroundStyle(.tertiary)
                .padding(.top, 2)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.top, 26)
        .padding(.bottom, 30)
        .padding(.horizontal, 28)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var pie: some View {
        VStack(spacing: 16) {
            VStack(spacing: 5) {
                Text(L.t("Funciona sin señal.", "It works with no signal."))
                    .font(.sistema(size: 12.5, weight: .semibold))
                // La versión, del bundle: el handoff escribe "1.4.0 (218)"
                // como ejemplo, y una inventada manda a buscar fallos a otro
                // sitio (ver `VersionApp`).
                Text(L.t("Lo que registras se queda en este Mac y sube cuando hay internet. Versión \(VersionApp.completa).",
                         "What you record stays on this Mac and goes up when there is internet. Version \(VersionApp.completa)."))
                    .font(.sistema(size: 11.5))
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)

            Button(action: alEmpezar) {
                HStack(spacing: 8) {
                    Text(L.t("Empezar", "Get started"))
                        .font(.sistema(size: 14, weight: .semibold))
                    Text("↩")
                        .font(.sistema(size: 14, weight: .medium))
                        .opacity(0.75)
                }
                .foregroundStyle(sobreVerde)
                .padding(.horizontal, 24)
                .frame(minHeight: Letra.pt(40))
                .background(Paleta.brand, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.defaultAction)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 24)
        .padding(.bottom, 28)
        .padding(.horizontal, 54)
        .background(fondoPie)
    }
}

// MARK: - Trae tus datos

/// **«Trae tus datos», la invitación que sigue a la bienvenida** (handoff
/// «Trae tus datos», M1). Misma forma que `BienvenidaMac` —franja verde, fila
/// de tarjetas y pie— porque es su segunda página: dos tarjetas en vez de tres
/// y un pie que dice dónde se encuentra después.
///
/// Solo se enseña con el padrón vacío y a quien puede dar de alta personas; lo
/// decide la raíz (`ofrecerTraerDatosSiToca`). ↩ elige el archivo y Esc lo deja
/// para después, como dicen las notas del handoff.
struct TraerDatosMac: View {
    let importar: () -> Void
    let descargarPlantilla: () -> Void
    let despues: () -> Void

    @Environment(\.colorScheme) private var esquema
    /// **El texto sobre el verde, legible en los dos modos.** En oscuro el
    /// verde de marca se aclara y el blanco encima daba 2,41:1 (medido); el
    /// handoff «Trae tus datos» usa ahí texto casi negro (`--sobre`), que es
    /// lo que decide `Paleta.sobre`.
    private var sobreVerde: Color { Paleta.sobre(Paleta.brand, esquema) }

    private var rellenoMarca: Color { Paleta.brand.opacity(esquema == .dark ? 0.22 : 0.12) }
    private var fondoTarjetas: Color { esquema == .dark ? Color(white: 0x1E / 255) : .white }
    private var fondoPie: Color { esquema == .dark ? Color(white: 0x2B / 255) : Color(white: 0xF6 / 255) }
    /// `--suelo` del handoff: el recuadro de «Sirve un archivo CSV…».
    private var suelo: Color { esquema == .dark ? Color(white: 0x1C / 255) : Color(red: 0xEA / 255, green: 0xEA / 255, blue: 0xEF / 255) }

    var body: some View {
        VStack(spacing: 0) {
            cabecera
                .frame(maxWidth: .infinity)
                .background(Paleta.brand)
            Rectangle().fill(Color.filo.opacity(0.10)).frame(height: 0.5)
            HStack(spacing: 0) {
                tarjetaImportar
                Rectangle().fill(Color.filo.opacity(0.10)).frame(width: 0.5)
                tarjetaPlantilla
            }
            .frame(maxHeight: .infinity)
            .background(fondoTarjetas)
            Rectangle().fill(Color.filo.opacity(0.10)).frame(height: 0.5)
            pie
        }
        .ignoresSafeArea()
        .toolbar(removing: .title)
        .toolbarBackground(.hidden, for: .windowToolbar)
    }

    private var cabecera: some View {
        VStack(spacing: 0) {
            Image("LogoTamio")
                .resizable()
                .scaledToFit()
                .frame(width: Letra.pt(40), height: Letra.pt(40))
                .shadow(color: .black.opacity(0.25), radius: 3, y: 2)
            Text(L.t("Trae a tu gente", "Bring your people"))
                .font(.sistema(size: 32, weight: .bold))
                .tracking(-0.8)
                .padding(.top, 22)
            Text(L.t("Si ya tienes a las personas de la iglesia en un Excel, una hoja de Google u otro sistema, pásalas a Tamio de una vez. No se guarda nada hasta que lo revises.",
                     "If your church’s people are already in Excel, a Google Sheet or another system, bring them into Tamio in one go. Nothing is saved until you review it."))
                .font(.sistema(size: 14.5))
                .lineSpacing(5.5)
                .foregroundStyle(sobreVerde.opacity(0.92))
                .frame(maxWidth: Letra.pt(560))
                .padding(.top, 12)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .foregroundStyle(sobreVerde)
        .padding(.top, 52)
        .padding(.bottom, 34)
        .padding(.horizontal, 54)
    }

    private func icono(_ nombre: String) -> some View {
        Image(systemName: nombre)
            .font(.sistema(size: 15))
            .foregroundStyle(Paleta.brand)
            .frame(width: Letra.pt(30), height: Letra.pt(30))
            .background(rellenoMarca, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    private var tarjetaImportar: some View {
        VStack(spacing: 10) {
            icono("arrow.down")
            Text(L.t("Importar mi lista de personas", "Import my list of people"))
                .font(.sistema(size: 15, weight: .semibold))
            Text(L.t("Eliges el archivo, dices qué columna es cuál y ves qué va a pasar antes de guardar.",
                     "Choose the file, say which column is which, and see what will happen before saving."))
                .font(.sistema(size: 12.5))
                .lineSpacing(4)
                .foregroundStyle(.secondary)
                .frame(maxWidth: Letra.pt(320))
            // La frase del formato: la única que cambia el día que se lea el
            // .xlsx directamente.
            Text(L.t("Sirve un archivo CSV. En Excel: Archivo › Guardar como › CSV.",
                     "Use a CSV file. In Excel: File › Save As › CSV."))
                .font(.sistema(size: 12))
                .lineSpacing(3)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(suelo, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .frame(maxWidth: Letra.pt(320))
                .padding(.top, 4)
            Button(action: importar) {
                HStack(spacing: 8) {
                    Text(L.t("Elegir archivo…", "Choose file…"))
                        .font(.sistema(size: 13.5, weight: .semibold))
                    Text("↩").opacity(0.75)
                }
                .foregroundStyle(sobreVerde)
                .padding(.horizontal, 20)
                .frame(height: Letra.pt(34))
                .background(Paleta.brand, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.defaultAction)
            .padding(.top, 8)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 30)
        .padding(.horizontal, 36)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var tarjetaPlantilla: some View {
        VStack(spacing: 10) {
            icono("doc.plaintext")
            Text(L.t("Descargar la plantilla", "Download the template"))
                .font(.sistema(size: 15, weight: .semibold))
            Text(L.t("¿No tienes nada ordenado? Rellena esta hoja con las columnas ya puestas y vuelve.",
                     "Nothing organized yet? Fill in this sheet with the columns already set, then come back."))
                .font(.sistema(size: 12.5))
                .lineSpacing(4)
                .foregroundStyle(.secondary)
                .frame(maxWidth: Letra.pt(320))
            Text(PlantillaImportar.personas.nombreDeArchivo)
                .font(.sistema(size: 12, design: .monospaced))
                .foregroundStyle(.tertiary)
            Button(L.t("Descargar", "Download"), action: descargarPlantilla)
                .padding(.top, 8)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 30)
        .padding(.horizontal, 36)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var pie: some View {
        HStack(spacing: 12) {
            Text(L.t("Lo encontrarás después en Configuración › Datos.",
                     "You’ll find it later in Settings › Data."))
                .font(.sistema(size: 12))
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
            Button(L.t("Lo haré después", "I’ll do it later"), action: despues)
                .buttonStyle(.plain)
                .font(.sistema(size: 13))
                .foregroundStyle(Paleta.enlace)
                .keyboardShortcut(.cancelAction)
            Text("esc")
                .font(.sistema(size: 11.5))
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
        .background(fondoPie)
    }
}

// MARK: - Recuperar la contraseña

/// Los dos pasos del mismo camino que usa el iPhone: Supabase manda un código
/// al correo y aquí se teclea junto con la contraseña nueva, dos veces.
///
/// **El texto no dice cuántas cifras** (25-sep). Decía «seis» y el proyecto
/// manda ocho (Auth → Email OTP Length): quien contaba las cifras creía que le
/// había llegado otra cosa. El número lo decide un ajuste de Supabase, no la app.
///
/// **Sin enlace de redirección**, igual que allí: un enlace abriría el
/// navegador y dejaría la sesión iniciada FUERA de la app, que es lo contrario
/// de lo que quiere quien está mirando esta ventana.
struct RecuperarContrasenaMac: View {
    let sesion: SesionSupabase
    let correoInicial: String

    @Environment(\.dismiss) private var cerrar
    @State private var correo = ""
    @State private var codigo = ""
    @State private var nueva = ""
    @State private var repetida = ""
    @State private var mostrar = false
    @State private var enviado = false
    @State private var trabajando = false
    @State private var fallo: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(enviado ? L.t("Escribe el código", "Enter the code")
                         : L.t("Recuperar la contraseña", "Reset your password"))
                .font(.sistema(size: 17, weight: .bold))

            Text(enviado
                 ? L.t("Te mandamos un código a \(correo). Revisa también la carpeta de spam.",
                       "We sent a code to \(correo). Check your spam folder too.")
                 : L.t("Te mandaremos un código para que puedas poner una nueva.",
                       "We'll send you a code so you can set a new one."))
                .font(.sistema(size: 12.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if enviado {
                TextField(L.t("Código", "Code"), text: $codigo)
                // Mostrar y ocultar como en la puerta, y la contraseña dos
                // veces: un error de tecleo guardado es una cuenta cerrada.
                HStack {
                    Spacer(minLength: 0)
                    Button(mostrar ? L.t("Ocultar", "Hide") : L.t("Mostrar", "Show")) { mostrar.toggle() }
                        .buttonStyle(.plain)
                        .font(.sistema(size: 11.5))
                        .foregroundStyle(Paleta.enlace)
                }
                campo(L.t("Contraseña nueva", "New password"), $nueva)
                campo(L.t("Confirmar contraseña", "Confirm password"), $repetida)
                Text(!repetida.isEmpty && repetida != nueva
                     ? ReglasContrasena.textoNoCoinciden : ReglasContrasena.texto)
                    .font(.sistema(size: 11.5))
                    .foregroundStyle((!repetida.isEmpty && repetida != nueva)
                                     || (!nueva.isEmpty && !ReglasContrasena.cumple(nueva))
                                     ? Paleta.negativo : .secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                TextField(L.t("Correo", "Email"), text: $correo)
            }

            if let fallo {
                Text(fallo)
                    .font(.sistema(size: 12))
                    .foregroundStyle(Paleta.negativo)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                Spacer()
                Button(L.t("Cancelar", "Cancel")) { cerrar() }
                    .keyboardShortcut(.cancelAction)
                Button {
                    actuar()
                } label: {
                    Text(enviado ? L.t("Cambiarla", "Change it")
                                 : L.t("Mandar el código", "Send the code"))
                        .etiquetaSobreRelleno()
                }
                .buttonStyle(.borderedProminent)
                .tint(Paleta.brand)
                // Intro envía, como en la puerta: quien acaba de pegar el
                // código tiene las manos en el teclado, no en el ratón.
                .keyboardShortcut(.defaultAction)
                .disabled(trabajando || !hayLoNecesario)
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(20)
        .frame(width: Letra.pt(360))
        .onAppear { correo = correoInicial }
    }

    private var hayLoNecesario: Bool {
        enviado ? (!codigo.isEmpty && ReglasContrasena.cumple(nueva) && nueva == repetida)
                : !correo.trimmingCharacters(in: .whitespaces).isEmpty
    }

    @ViewBuilder
    private func campo(_ titulo: String, _ texto: Binding<String>) -> some View {
        if mostrar {
            TextField(titulo, text: texto)
        } else {
            SecureField(titulo, text: texto)
        }
    }

    private func actuar() {
        trabajando = true
        fallo = nil
        Task {
            let limpio = correo.trimmingCharacters(in: .whitespaces)
            if enviado {
                if let e = await sesion.cambiarContrasena(correo: limpio, codigo: codigo, nueva: nueva) {
                    fallo = e
                } else {
                    cerrar()
                }
            } else {
                if let e = await sesion.enviarCodigoDeRecuperacion(correo: limpio) {
                    fallo = e
                } else {
                    enviado = true
                }
            }
            trabajando = false
        }
    }
}

// MARK: - El candado de este Mac

/// **La app tapada, esperando a que la abran.**
///
/// Vive aquí y no en un archivo suyo porque es lo mismo que `AccesoMac`: la
/// pantalla de quien todavía no puede ver las cuentas. La diferencia es cuál de
/// las dos puertas está cerrada — aquélla es la de la iglesia, en el servidor;
/// ésta es la de este ordenador.
///
/// **Las palabras son las del iPhone**, `PantallaBloqueo`, y a propósito: es el
/// mismo candado contado a la misma persona, y dos redacciones distintas
/// envejecen mal. Lo que no se puede compartir es la vista: aquélla vive en
/// `Tamio/Views`, que el Mac no compila, y pinta con colores de UIKit.
struct CandadoMac: View {
    @Bindable var bloqueo: BloqueoBiometrico

    var body: some View {
        ZStack {
            // Opaco del todo: un candado que deja leer el saldo por detrás no
            // es un candado. Va sobre `Color.suelo`, que es el fondo de la app
            // y sigue al tema elegido.
            Color.suelo.ignoresSafeArea()

            VStack(spacing: 20) {
                Image(systemName: "lock.fill")
                    .font(.sistema(size: 44, weight: .medium))
                    .foregroundStyle(Paleta.brand)

                VStack(spacing: 8) {
                    Text("Tamio").font(.sistema(size: 22, weight: .bold))
                    Text(L.t("Las cuentas de la iglesia están bloqueadas.",
                             "The church's accounts are locked."))
                        .font(.sistema(size: 13.5))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }

                Button {
                    Task { await bloqueo.abrir() }
                } label: {
                    Text(L.t("Desbloquear con \(BloqueoBiometrico.nombreBiometria)",
                             "Unlock with \(BloqueoBiometrico.nombreBiometria)"))
                        .font(.sistema(size: 14, weight: .medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 3)
                        .etiquetaSobreRelleno()
                }
                .buttonStyle(.borderedProminent)
                .tint(Paleta.brand)
                .keyboardShortcut(.defaultAction)

                if let error = bloqueo.error {
                    Text(error)
                        .font(.sistema(size: 12.5))
                        .foregroundStyle(Paleta.negativo)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(40)
        }
        // Se pide en cuanto aparece: tener que pulsar un botón para que salga
        // el diálogo del sistema es un gesto de más en algo que se repite
        // varias veces al día. El botón se queda para reintentar.
        .task { await bloqueo.abrir() }
    }
}
