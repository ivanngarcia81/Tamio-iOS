import SwiftUI

/// **Configuración, según el handoff.**
///
/// Barra propia a la izquierda —la Cuenta suelta arriba, los grupos IGLESIA y
/// GENERAL, y la Zona de riesgo separada al pie— y a la derecha una columna de
/// 640 pt con la tarjeta de cabecera y los grupos de ajustes.
///
/// Las ocho secciones, sus iconos, sus colores y sus descripciones salen de
/// `SeccionAjustes`, que ya las tenía: esta pantalla no inventa ninguna.
struct PantallaConfiguracion: View {
    @Binding var seccion: SeccionAjustes
    @State private var cfg = ConfiguracionIglesiaViewModel.compartido
    @State private var firmas = FirmasLocales.compartidas
    @State private var logo = LogoIglesia.compartido
    @State private var errorLogo: String?
    @State private var confirmarQuitarLogo = false
    /// Los ingresos del mes por categoría, para el porcentaje del handoff.
    @State private var composicionDelMes: [CategoriaMonto] = []
    @State private var prefs = PreferenciasApp.compartidas
    @State private var categorias = CategoriasViewModel.compartido
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?
    @Environment(EstadoVentana.self) private var estado

    /// **Observable, así que leerlo en el `body` basta para que la pantalla se
    /// entere.** Es el mismo motor que mira la barra de estado; aquí se
    /// consulta y se puede forzar a mano.
    private let motor = MotorSincronizacion.compartido
    @State private var bloqueo = BloqueoBiometrico.compartido

    /// **Se pregunta al construir y no dentro del `body`**, como en iOS:
    /// `canEvaluatePolicy` toca el sistema de seguridad y el `body` se
    /// reevalúa muchas veces.
    private let biometria = BloqueoBiometrico.disponible()

    /// **La barra de secciones se cambia por un riel cuando no cabe** (handoff
    /// 8). Por debajo de barra + panel (320 + 1 + 420 = 741, unos 961 de
    /// ventana) queda un riel de iconos de 60 pt, y la lista entera abre
    /// flotando desde su primer botón. Eran los 61 pt que faltaban para media
    /// pantalla (`LO-QUE-EL-HANDOFF-NO-TRAE.md` §6).
    @State private var seccionesAbiertas = false
    private static let anchoBarra: CGFloat = 320
    private static let anchoRiel: CGFloat = 60
    private static let minimoPanel: CGFloat = 420

    @State private var invEmail = ""
    @State private var invNom = ""
    @State private var invRol: SesionSupabase.Perfil.Rol = .tesorero
    @State private var invitando = false
    @State private var avisoInvitacion: String?

    /// El saldo de apertura se teclea como texto y se guarda en centavos: ver
    /// `fijarApertura`.
    @State private var aperturaTexto = ""

    // Zona de riesgo.
    @State private var trabajando = false
    @State private var errorZona: String?
    @State private var hecho: String?
    @State private var ultimoRespaldo = Respaldo.ultimoLegible
    @State private var protegerRespaldo = false
    @State private var contrasenaRespaldo = ""
    @State private var estadoBase: Compactacion.Estado?
    @State private var porRestaurar: (url: URL, manifiesto: Respaldo.Manifiesto)?
    @State private var confirmarPurgar = false
    @State private var confirmarReinicio = false
    @State private var cuantosMovimientos: Int?
    @State private var cuantosAportantes: Int?

    @State private var confirmarCierre = false
    @State private var confirmarBorrado = false
    @State private var borrando = false
    @State private var errorBorrado: String?
    @State private var comprando = false
    @Environment(\.openURL) private var openURL

    /// Abre el diálogo de cerrar sesión, que cuenta los cambios que aún no
    /// han subido (`SesionSupabase.Aviso`). **Primero se cuenta y después se
    /// abre**: el aviso del Mac fija su texto al aparecer, y abierto antes de
    /// contar decía «todo ya subió» con un cambio atascado detrás (28-sep).
    /// Después intenta subir lo que falte, por si hay señal.
    private func pedirCierre() {
        Task {
            await motor.recontarPendientes()
            confirmarCierre = true
            await motor.sincronizar()
        }
    }

    var body: some View {
        // **`HStack` y no `HSplitView`, y es lo que hace que esta pantalla
        // quepa.**
        //
        // El `HSplitView` clavaba la barra de secciones en su `maxWidth: 360`
        // y **no la comprimía nunca**: ni apretando la ventana ni arrastrando
        // su separador —probado, el ancho no se movía—. Con la barra de la app
        // en 220 y el contenido en 521, el mínimo de la ventana se iba a 1101,
        // y media pantalla de una MacBook de 14" son 900.
        //
        // Un `HStack` sí respeta el `minWidth` cuando falta sitio: 220 + 240 +
        // 420 = 880, y cabe. El precio es el separador arrastrable entre la
        // barra de secciones y el panel, que en una pantalla de ajustes no
        // vale lo que cuesta: la lista de secciones no es una columna que uno
        // quiera ensanchar, y el divisor de la ventana principal sigue ahí.
        // **`ViewThatFits` y no medir el ancho**, por la misma caída que
        // Reportes: un `@State` con el ancho medido cambiaba la vista a mitad
        // del layout de AppKit cuando el inspector se plegaba al cambiar de
        // sección (`PantallaReportes`, 24-sep). Aquí la elección es parte del
        // layout, y con propuesta cero se queda con el riel: ese es el mínimo.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) {
                // **Mínimo 300 y no 240.** Con 240 la barra se RECORTABA: su
                // contenido natural es más ancho y SwiftUI lo centra y lo corta
                // por los dos lados. Se leía "tings" en vez de "Settings" y "AL"
                // en vez de "GENERAL". Caber rompiendo es peor que no caber.
                barra.frame(minWidth: Self.anchoBarra, idealWidth: Self.anchoBarra, maxWidth: Letra.pt(360))
                Divider()
                panel
            }
            HStack(spacing: 0) {
                riel
                Divider()
                panel
            }
            .overlay(alignment: .topLeading) {
                if seccionesAbiertas { seccionesFlotando }
            }
            .onDisappear { seccionesAbiertas = false }
        }
        // **El saldo se relee al ENTRAR en Iglesia y se fija al SALIR.**
        // En el iPad eso lo hacen el `onAppear`/`onDisappear` de una
        // pantalla empujada; aquí no hay tal cosa —la columna se queda
        // montada y solo cambia lo de dentro—, así que la señal es el
        // cambio de sección. Van aquí y no en el panel, que existe dos veces
        // (una por estado): se ejecutan una sola vez.
        .onChange(of: seccion) { anterior, _ in
            // Elegir una sección cierra también la lista flotante.
            seccionesAbiertas = false
            if anterior == .iglesia { fijarApertura() }
            if Self.editanLaFicha.contains(anterior) { subirFicha() }
            aperturaTexto = textoApertura
        }
        .onAppear { aperturaTexto = textoApertura }
        // Importar movimientos (Archivo › …) puede ajustar la apertura con
        // Iglesia abierta: sin releerla, el campo se quedaba con la cifra vieja
        // y `fijarApertura` la volvía a guardar al salir, deshaciendo el ajuste
        // sin decir nada (visto el 31-oct).
        .onChange(of: cfg.config.saldoInicial) { aperturaTexto = textoApertura }
        // Una sección que no le toca no se abre ni llegando por otro lado.
        .onChange(of: seccion, initial: true) {
            if !Permisos.vigentes(sesion).veAjuste(seccion) { seccion = .cuenta }
        }
        // El menú Tamio › Cerrar sesión… (ver `EstadoVentana`). `initial`
        // porque el menú puede llegar antes de que esta pantalla exista.
        .onChange(of: estado.pidiendoCierreSesion, initial: true) { _, pedido in
            guard pedido else { return }
            estado.pidiendoCierreSesion = false
            seccion = .cuenta
            pedirCierre()
        }
        // Salir de Ajustes por la barra de la app no cambia `seccion`: sin
        // esto, lo tecleado en la ficha esperaba a la próxima vuelta al frente.
        .onDisappear {
            if seccion == .iglesia { fijarApertura() }
            if Self.editanLaFicha.contains(seccion) { subirFicha() }
        }
        .sheet(item: $firmando) { quien in
            HojaFirmaMac(firmante: quien, firmas: firmas)
        }
        .alert(L.t("¿Quitar el logo?", "Remove the logo?"),
               isPresented: $confirmarQuitarLogo) {
            Button(L.t("Cancelar", "Cancel"), role: .cancel) {}
            Button(L.t("Quitar", "Remove"), role: .destructive) {
                Task { await quitarLogo() }
            }
        } message: {
            Text(L.t("Los documentos volverán a salir sin logo, en todos los aparatos de la iglesia.",
                     "Documents will print without a logo again, on every device in the church."))
        }
        .task {
            composicionDelMes = await repositorioReportes()
                .estadoFinanciero(periodo: Fechas.clavePeriodo(), categoria: nil)?
                .composicion ?? []
        }
    }

    private var panel: some View {
        ScrollView {
            VStack(spacing: 24) {
                cabecera
                contenido
            }
            .frame(maxWidth: Letra.pt(640))
            .frame(maxWidth: .infinity)
            .padding(24)
        }
        // El `idealWidth` es lo que mira `ViewThatFits` para decidir si la
        // barra de secciones cabe al lado.
        .frame(minWidth: Self.minimoPanel, idealWidth: Self.minimoPanel,
               maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.suelo)
    }

    // MARK: - La barra de secciones

    private var barra: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(L.t("Configuración", "Settings"))
                .font(.sistema(size: 26, weight: .bold))
                .padding(.horizontal, 16)
                .padding(.top, 16)
                .padding(.bottom, 10)

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    fila(.cuenta, alto: 52, radio: 16, fuente: 16)
                        .padding(.bottom, 20)
                    grupo(L.t("IGLESIA", "CHURCH"), seccionesIglesia)
                    grupo(L.t("GENERAL", "GENERAL"), seccionesGenerales)
                }
                .padding(.bottom, 12)
            }

            // **La zona de riesgo va separada y al pie**, como en el handoff.
            // No es una sección más: es la única desde la que se puede borrar
            // lo que no vuelve. Solo para el administrador (`veAjuste`), como
            // en el iPad: exporta la tesorería y el padrón enteros.
            if Permisos.vigentes(sesion).veAjuste(.zona) {
                Divider()
                fila(.zona, alto: 44, radio: 12, fuente: 15.5)
                    .padding(.vertical, 10)
            }
        }
    }

    /// Las secciones de los dos grupos, las mismas que enseña la barra.
    private var seccionesIglesia: [SeccionAjustes] { [.iglesia, .institucion, .tesorero, .acceso] }
    private var seccionesGenerales: [SeccionAjustes] {
        [.categorias, .fondos, .quickbooks, .banco, .datos, .preferencias].filter { Permisos.vigentes(sesion).veAjuste($0) }
    }

    /// **El riel de 60 pt del handoff 8**: el botón que abre la lista, y cada
    /// sección como su placa de color. El nombre va en `help` y en VoiceOver.
    /// La Zona de riesgo, al pie y aparte, como en la barra.
    private var riel: some View {
        VStack(spacing: 4) {
            Button { seccionesAbiertas.toggle() } label: {
                Image(systemName: "sidebar.left")
                    .font(.sistema(size: 14))
                    .foregroundStyle(.secondary)
                    .frame(width: Letra.pt(40), height: Letra.pt(32))
                    .background(seccionesAbiertas ? Color.primary.opacity(0.08) : .clear,
                                in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(L.t("Ver secciones", "Show sections"))
            .accessibilityLabel(L.t("Ver secciones", "Show sections"))
            Rectangle().fill(Color.primary.opacity(0.12)).frame(width: Letra.pt(28), height: 1).padding(.vertical, 6)
            ForEach([SeccionAjustes.cuenta] + seccionesIglesia + seccionesGenerales, id: \.self) { icono($0) }
            Spacer(minLength: 0)
            if Permisos.vigentes(sesion).veAjuste(.zona) { icono(.zona) }
        }
        .padding(.top, 12)
        .padding(.bottom, 10)
        .frame(width: Self.anchoRiel)
        .frame(maxHeight: .infinity)
    }

    private func icono(_ s: SeccionAjustes) -> some View {
        let activa = seccion == s
        return Button { seccion = s } label: {
            Image(systemName: s.icono)
                .font(.sistema(size: 14, weight: .medium))
                .foregroundStyle(Paleta.sobre(s.color, prefs.tema.esquema ?? .light))
                .frame(width: Letra.pt(28), height: Letra.pt(28))
                .background(s.color, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .frame(width: Letra.pt(44), height: Letra.pt(44))
                .background(fondo(activa: activa, esZona: s == .zona, color: s.color),
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(s.titulo)
        .accessibilityLabel(s.titulo)
    }

    /// La barra entera, flotando a la derecha del riel. Un clic fuera la
    /// cierra; Escape también.
    private var seccionesFlotando: some View {
        ZStack(alignment: .topLeading) {
            Color.black.opacity(0.001)
                .contentShape(Rectangle())
                .onTapGesture { seccionesAbiertas = false }
            barra
                .frame(width: Self.anchoBarra)
                .frame(maxHeight: .infinity)
                // El fondo, hecho de vista y no de un color suelto: un color subía
                // por detrás de la barra de herramientas y tapaba sus botones.
                .background {
                    Rectangle()
                        .fill(Color(nsColor: .windowBackgroundColor))
                        .shadow(color: .black.opacity(0.22), radius: 18, x: 6)
                }
                // **El borde, una línea vertical y no `Divider()`.** Fuera de un
                // `HStack` un `Divider` es horizontal y se centraba a media altura:
                // una raya gris de lado a lado de la capa (24-sep).
                .overlay(alignment: .trailing) {
                    Rectangle().fill(Color(nsColor: .separatorColor)).frame(width: 1)
                }
                .padding(.leading, Self.anchoRiel + 1)
                .onKeyPress(.escape) { seccionesAbiertas = false; return .handled }
        }
    }

    private func grupo(_ titulo: String, _ secciones: [SeccionAjustes]) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(titulo)
                .font(.sistema(size: 11.5, weight: .bold))
                .kerning(0.6)
                .foregroundStyle(.tertiary)
                .padding(.horizontal, 16)
                .padding(.bottom, 2)
            ForEach(secciones, id: \.self) { fila($0, alto: 44, radio: 12, fuente: 15.5) }
        }
        .padding(.bottom, 20)
    }

    private func fila(_ s: SeccionAjustes, alto: CGFloat,
                      radio: CGFloat, fuente: CGFloat) -> some View {
        let activa = seccion == s
        let esZona = s == .zona
        return Button { seccion = s } label: {
            HStack(spacing: 11) {
                Image(systemName: s.icono)
                    .font(.sistema(size: alto > 48 ? 16 : 15, weight: .medium))
                    // El símbolo va del color que `Paleta.sobre` elija para
                    // esa placa, no blanco fijo: sobre un cian claro el blanco
                    // se hunde.
                    .foregroundStyle(Paleta.sobre(s.color, prefs.tema.esquema ?? .light))
                    .frame(width: alto > 48 ? 30 : 28, height: alto > 48 ? 30 : 28)
                    .background(s.color, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                Text(s.titulo)
                    .font(.sistema(size: fuente, weight: activa ? .semibold : .regular))
                    .foregroundStyle(activa ? (esZona ? s.color : Paleta.brand) : .primary)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if s == .cuenta {
                    Image(systemName: "chevron.right")
                        .font(.sistema(size: 10, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, s == .cuenta ? 16 : 12)
            .frame(height: alto)
            .background(fondo(activa: activa, esZona: esZona, color: s.color),
                        in: RoundedRectangle(cornerRadius: radio, style: .continuous))
            .padding(.horizontal, 16)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func fondo(activa: Bool, esZona: Bool, color: Color) -> Color {
        guard activa else { return .clear }
        return esZona ? color.opacity(0.12) : Paleta.brandFill
    }

    // MARK: - La cabecera de la sección

    private var cabecera: some View {
        VStack(alignment: .leading, spacing: 0) {
            Image(systemName: seccion.icono)
                .font(.sistema(size: 26, weight: .medium))
                .foregroundStyle(Paleta.sobre(seccion.color, prefs.tema.esquema ?? .light))
                .frame(width: Letra.pt(60), height: Letra.pt(60))
                .background(seccion.color,
                            in: RoundedRectangle(cornerRadius: 15, style: .continuous))
            Text(seccion.titulo)
                .font(.sistema(size: 25, weight: .bold))
                .padding(.top, 14)
            Text(seccion.descripcion)
                .font(.sistema(size: 14.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(24)
        .tarjetaMac(18)
    }

    // MARK: - El contenido de cada sección

    @ViewBuilder
    private var contenido: some View {
        switch seccion {
        case .cuenta:       seccionCuenta
        case .iglesia:      seccionIglesia
        case .institucion:  seccionInstitucion
        case .tesorero:     seccionTesorero
        case .acceso:       seccionAcceso
        case .categorias:   seccionCategorias
        case .fondos:       SeccionFondosMac()
        case .quickbooks:   SeccionQuickBooksMac()
        // Conecta por el navegador (M2): ver `SeccionBancoMac`.
        case .banco:        SeccionBancoMac()
        case .datos:        seccionDatos
        case .preferencias: seccionPreferencias
        case .zona:         seccionZona
        }
    }

    // MARK: Cuenta

    @ViewBuilder
    private var seccionCuenta: some View {
        Grupo {
            HStack(spacing: 16) {
                Text(sesion?.perfil.iniciales ?? "—")
                    .font(.sistema(size: 22, weight: .bold))
                    .foregroundStyle(Paleta.brand)
                    .frame(width: Letra.pt(66), height: Letra.pt(66))
                    .background(Paleta.brandFill, in: Circle())
                VStack(alignment: .leading, spacing: 3) {
                    Text(sesion?.perfil.firma ?? L.t("Sin sesión", "Signed out"))
                        .font(.sistema(size: 20, weight: .bold))
                    Text(sesion?.perfil.correo ?? "—")
                        .font(.sistema(size: 14.5)).foregroundStyle(.secondary)
                    Text(rolEscrito)
                        .font(.sistema(size: 14)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(16)
        }
        // **El estado de la sincronización, pegado al perfil.** Es el orden
        // del handoff, y tiene su razón: la primera pregunta de quien abre su
        // cuenta es si lo suyo está en algún sitio además de este Mac.
        Grupo {
            HStack(spacing: 10) {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.sistema(size: 15))
                    .foregroundStyle(motor.haFallado ? Paleta.negativo : Paleta.brand)
                Text(motor.estadoLegible)
                    .font(.sistema(size: 14.5))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: Letra.pt(50))
        }
        Grupo(titulo: L.t("APLICACIÓN", "APPLICATION")) {
            Fila(L.t("Versión", "Version"), VersionApp.completa)
        }
        if let s = sesion, s.modoSinConexion {
            Nota(L.t("La sesión se restauró sin conexión: lo que hable con el servidor fallará hasta que vuelva la red.",
                     "The session was restored offline: anything that talks to the server will fail until the network is back."))
        }

        // **El candado de ESTE Mac**, que no es lo mismo que "Acceso y áreas":
        // aquello decide quién entra al servidor de la iglesia, esto quién abre
        // esta app en este ordenador. Mismo texto que el iPad.
        Grupo(titulo: L.t("SEGURIDAD", "SECURITY")) {
            Interruptor(L.t("Pedir \(BloqueoBiometrico.nombreBiometria) al abrir",
                            "Require \(BloqueoBiometrico.nombreBiometria) to open"),
                        sub: L.t("También tapa las cuentas cuando el Mac se bloquea o se duerme la pantalla.",
                                 "Also covers the accounts when the Mac locks or the display sleeps."),
                        activo: $bloqueo.activo)
                .disabled(!biometria.puede)
            // La cuenta, no el Mac: viaja con ella a todos los aparatos.
            if !ModoRevision.sinLogin {
                Divider()
                ControlSegundoFactor()
                    .padding(.horizontal, 16).padding(.vertical, 10)
            }
        }
        Nota(pieSeguridad)

        // **Cerrar sesión y borrar la cuenta, aquí y no en la Zona de riesgo.**
        // La regla 5.1.1(v) de Apple pide que se pueda borrar la cuenta desde
        // dentro de la app y que se ENCUENTRE, y quien la busca la busca en
        // «Cuenta». Mismo sitio que en el iPhone y el iPad, por lo mismo.
        BotonRiesgo(L.t("Cerrar sesión", "Sign out"),
                    nota: SesionSupabase.Aviso.nota,
                    activo: sesion != nil) { pedirCierre() }
            .confirmationDialog(L.t("¿Cerrar sesión?", "Sign out?"),
                                isPresented: $confirmarCierre, titleVisibility: .visible) {
                Button(L.t("Cerrar sesión", "Sign out"), role: .destructive) {
                    Task { await sesion?.cerrarSesion() }
                }
                Button(L.t("Cancelar", "Cancel"), role: .cancel) { }
            } message: {
                Text(SesionSupabase.Aviso.mensaje(pendientes: motor.pendientes))
            }

        BotonRiesgo(L.t("Borrar mi cuenta", "Delete my account"),
                    nota: BorradoDeCuenta.aviso, error: errorBorrado,
                    trabajando: borrando,
                    activo: sesion != nil && !borrando) { confirmarBorrado = true }
            .confirmationDialog(L.t("¿Borrar tu cuenta?", "Delete your account?"),
                                isPresented: $confirmarBorrado, titleVisibility: .visible) {
                Button(L.t("Sí, borrar mi cuenta", "Yes, delete my account"),
                       role: .destructive) { Task { await borrarCuenta() } }
                Button(L.t("Cancelar", "Cancel"), role: .cancel) { }
            } message: {
                Text(BorradoDeCuenta.avisoCorto)
            }
    }

    /// Lo que el Mac puede pedir, dicho por su nombre. Si no puede, el motivo
    /// sustituye a la explicación: un interruptor apagado sin decir por qué
    /// manda a buscar un ajuste de Tamio que no existe.
    private var pieSeguridad: String {
        if let motivo = biometria.motivo { return motivo }
        return L.t("Si \(BloqueoBiometrico.nombreBiometria) no te reconoce, la contraseña del Mac también abre: nadie se queda fuera de su propia contabilidad.",
                   "If \(BloqueoBiometrico.nombreBiometria) doesn't recognize you, the Mac password also opens it: nobody gets locked out of their own books.")
    }

    /// Los avisos y los tres pasos viven en `BorradoDeCuenta`, junto a la
    /// sesión: el Mac, el iPad y el teléfono ofrecen lo mismo, y escrito tres
    /// veces se corrige uno y los otros se quedan mintiendo sobre una operación
    /// que no tiene vuelta atrás.
    private func borrarCuenta() async {
        borrando = true
        errorBorrado = nil
        do { try await BorradoDeCuenta.ejecutar(sesion) }
        catch { errorBorrado = error.localizedDescription }
        borrando = false
    }

    private var rolEscrito: String {
        guard let rol = sesion?.perfil.rol else { return L.t("Nadie ha entrado", "Nobody signed in") }
        switch rol {
        case .administrador: return L.t("Administrador", "Administrator")
        case .tesorero:      return L.t("Tesorero", "Treasurer")
        case .secretaria:    return L.t("Secretaría", "Secretary")
        }
    }

    // MARK: Iglesia

    private var seccionIglesia: some View {
        // `@Bindable` se declara DENTRO de cada sección y no se pasa como
        // parámetro: `Bindable<...>` no es el tipo del ViewModel, y el
        // compilador lo dice sin rodeos.
        @Bindable var cfg = cfg
        return Group {
        Grupo {
            HStack(spacing: 14) {
                // Con logo, el logo. Sin él, las iniciales de la IGLESIA sobre
                // el verde de marca, que es lo que va a salir en el papel
                // mientras no haya imagen.
                Group {
                    if let imagen = logo.imagen {
                        Image(nsImage: imagen)
                            .resizable().scaledToFit()
                            .padding(4)
                            .background(.quaternary.opacity(0.5),
                                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    } else {
                        Text(cfg.config.iniciales)
                            .font(.sistema(size: 17, weight: .semibold))
                            .foregroundStyle(Paleta.sobreRelleno)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(Paleta.brand,
                                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
                .frame(width: Letra.pt(46), height: Letra.pt(46))
                VStack(alignment: .leading, spacing: 2) {
                    Text(L.t("Logo de la iglesia", "Church logo"))
                        .font(.sistema(size: 15.5))
                    Text(logo.imagen == nil
                         ? L.t("Sale en el membrete de cartas, actas y reportes.",
                               "Appears on the letterhead of letters, minutes, and reports.")
                         : nombreDelLogo)
                        .font(.sistema(size: 12.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                if logo.trabajando { ProgressView().controlSize(.small) }
                if logo.imagen != nil {
                    Button(L.t("Quitar", "Remove")) { confirmarQuitarLogo = true }
                        .buttonStyle(.plain)
                        .font(.sistema(size: 14))
                        .foregroundStyle(Paleta.negativo)
                }
                Button(logo.imagen == nil ? L.t("Elegir…", "Choose…")
                                          : L.t("Reemplazar", "Replace")) { elegirLogo() }
                    .buttonStyle(.plain)
                    .font(.sistema(size: 14))
                    .foregroundStyle(Paleta.brand)
            }
            .padding(16)
            if let errorLogo {
                Text(errorLogo)
                    .font(.sistema(size: 12.5))
                    .foregroundStyle(Paleta.negativo)
                    .padding(.horizontal, 16).padding(.bottom, 12)
            }
        }
        // Nota del handoff, palabra por palabra: explica una regla que no se
        // deduce mirando la pantalla.
        Nota(L.t("El logo se guarda para toda la iglesia: sale en los documentos que genere cualquier aparato. Las firmas, en cambio, se quedan en el aparato donde se dibujan.",
                 "The logo is saved for the whole church: it appears on documents generated from any device. Signatures, on the other hand, stay on the device where they're drawn."))

        Grupo(titulo: L.t("DATOS DE LA IGLESIA", "CHURCH INFORMATION")) {
            Campo(L.t("Nombre", "Church name"), texto: $cfg.config.nombre)
            // **"(opcional)" en las cuatro, como el handoff.** No es adorno: el
            // nombre es el único que hace falta para el membrete, y sin la
            // marca parecen cinco casillas obligatorias.
            Campo(L.t("Ciudad (opcional)", "City (optional)"), texto: $cfg.config.ciudad)
            Campo(L.t("Estado o provincia (opcional)", "State/Province (optional)"),
                  texto: $cfg.config.estado)
            Campo(L.t("País (opcional)", "Country (optional)"), texto: $cfg.config.pais)
            Campo(L.t("Código postal (opcional)", "ZIP (optional)"),
                  texto: $cfg.config.codigoPostal, ultimo: true)
        }
        Grupo(titulo: L.t("FISCAL Y CONTABLE", "FISCAL & ACCOUNTING")) {
            Campo(L.t("Identificación fiscal", "Tax ID"), texto: $cfg.config.idFiscal)
            // Era una fila de solo lectura que enseñaba el CÓDIGO —"USD"— y no
            // dejaba cambiarlo; el handoff le pone chevron, o sea que se elige.
            // Las monedas son las del catálogo compartido, no una lista nueva.
            SelectorFila(L.t("Moneda", "Currency"), seleccion: $cfg.config.moneda,
                         opciones: Catalogos.monedas.map(\.codigo),
                         rotulo: { Catalogos.moneda($0).etiqueta })
            Campo(L.t("Saldo de apertura", "Opening balance"), texto: $aperturaTexto,
                  ultimo: true)
                .onSubmit { fijarApertura() }
                .disabled(CandadoDeMeses.compartido.ultimo != nil)
        }
        if CandadoDeMeses.compartido.ultimo != nil { FranjaAperturaMac() }
        Nota(L.t("El saldo inicial es el dinero que la tesorería ya tenía antes del primer movimiento registrado. No se suma al saldo en caja, que es el dinero todavía sin depositar.",
                 "The opening balance is money the treasury already had before the first recorded transaction. It is not added to cash on hand, which is money not yet deposited."))
        }
    }

    /// **El porcentaje que pide el handoff, calculado con la MISMA función que
    /// los reportes.**
    ///
    /// `composicion` es `porCategoria` de los ingresos del periodo, lo mismo
    /// que alimenta la dona de Reportes. Calcularlo aquí por separado sería
    /// pedir que dos pantallas de la misma app discrepen sobre el mismo mes.
    /// Vacío mientras no haya movimientos de esa categoría: un "0%" dice que se
    /// midió y salió cero, y no es lo mismo que no haber ingresado nada.
    private func porcentaje(_ nombre: String) -> String {
        guard let c = composicionDelMes.first(where: { $0.nombre == nombre }),
              totalDelMes > 0 else { return "" }
        let parte = Int((Double(c.monto) / Double(totalDelMes) * 100).rounded())
        return parte > 0 ? "\(parte)%" : ""
    }

    /// Lo que va a la derecha de una categoría: su parte del mes si la tiene, y
    /// si no, "Personalizada" cuando no es de fábrica —que es lo que el handoff
    /// pone en su "Building fund"—. **Sin chevron**: en el Mac todavía no hay
    /// pantalla de editar una categoría, y una flecha prometería una.
    private func valorDe(_ f: CategoriasViewModel.FilaCategoria) -> String {
        let parte = porcentaje(f.nombre)
        if !parte.isEmpty { return parte }
        return f.deFabrica ? "" : L.t("Personalizada", "Custom")
    }

    private var totalDelMes: Centavos {
        composicionDelMes.reduce(0) { $0 + $1.monto }
    }

    // MARK: El logo

    private var nombreDelLogo: String {
        let ruta = cfg.config.logoPath
        guard !ruta.isEmpty else { return "" }
        return (ruta as NSString).lastPathComponent
    }

    /// **El panel de archivos, no el carrete.** El iPhone abre `PhotosPicker`
    /// porque allí las imágenes viven en Fotos; en un Mac el logo de una
    /// iglesia está en una carpeta, y `PhotosPicker` ni existe aquí.
    private func elegirLogo() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.png, .jpeg, .image]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let imagen = NSImage(contentsOf: url) else {
            errorLogo = L.t("No se pudo leer esa imagen.", "That image couldn't be read.")
            return
        }
        Task {
            errorLogo = nil
            do {
                // La ruta se escribe DESPUÉS de que la subida salga bien:
                // guardarla antes dejaría a los demás aparatos buscando un
                // archivo que no llegó a existir.
                let nueva = try await logo.poner(imagen, reemplazando: cfg.config.logoPath)
                await cfg.fijarLogo(nueva)
            } catch { errorLogo = error.localizedDescription }
        }
    }

    private func quitarLogo() async {
        errorLogo = nil
        await logo.quitar(rutaAnterior: cfg.config.logoPath)
        await cfg.fijarLogo("")
    }

    // MARK: Firmas

    /// Cuál se está firmando ahora mismo; `nil` si no hay hoja abierta.
    @State private var firmando: FirmasLocales.Firmante?

    private var textoApertura: String {
        cfg.config.saldoInicial == 0 ? "" : Money.fmt(cfg.config.saldoInicial)
    }

    /// Lo tecleado se convierte a centavos y se vuelve a escribir formateado,
    /// así que en pantalla queda exactamente lo que se guardó. Si no se
    /// entiende, se deja lo anterior: un cero silencioso en una cifra de dinero
    /// es peor que no aceptar el texto. Misma regla que en el iPad.
    /// Las tres secciones que escriben en la ficha de la iglesia.
    private static let editanLaFicha: Set<SeccionAjustes> = [.iglesia, .institucion, .tesorero]

    /// **La ficha sube al salir de donde se edita, no al volver la app al
    /// frente** (25-sep). Antes solo se guardaba en la base, y en el Mac, con
    /// la ventana abierta días, el iPhone no veía el pastor nuevo hasta que
    /// alguien cambiaba de app. Se ESPERA al guardado antes de sincronizar,
    /// como en Membresía: lanzados a la vez, la vuelta salía antes de que la
    /// operación estuviera en la cola.
    private func subirFicha() {
        Task {
            await cfg.guardarYa()
            await motor.sincronizar()
        }
    }

    private func fijarApertura() {
        let limpio = aperturaTexto.trimmingCharacters(in: .whitespaces)
        if limpio.isEmpty {
            cfg.config.saldoInicial = 0
        } else if let centavos = Money.desdeTexto(limpio) {
            cfg.config.saldoInicial = centavos
        }
        aperturaTexto = textoApertura
    }

    // MARK: Institución

    private var seccionInstitucion: some View {
        @Bindable var cfg = cfg
        return Group {
        // **La previa del membrete, arriba del todo.** Es lo primero del
        // handoff en esta sección y contesta la única pregunta que tiene:
        // ¿cómo sale impreso lo que estoy escribiendo aquí abajo?
        Grupo {
            VStack(spacing: 12) {
                Text(cfg.config.nombre.isEmpty
                     ? L.t("Tu iglesia", "Your church") : cfg.config.nombre)
                    .font(.sistema(size: 17, weight: .bold))
                    .foregroundStyle(Paleta.brand)
                if !cfg.config.ubicacionLegible.isEmpty {
                    Text(cfg.config.ubicacionLegible)
                        .font(.sistema(size: 12))
                        .foregroundStyle(.secondary)
                }
                Divider()
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 16)
            .padding(.vertical, 20)
        }
        Nota(L.t("Así se ve el membrete de los PDF con lo que hay escrito abajo.",
                 "This is how the PDF letterhead looks with what's written below."))

        Grupo(titulo: L.t("DATOS DEL MEMBRETE", "LETTERHEAD DATA")) {
            Campo(L.t("Dirección de la iglesia", "Church address"), texto: $cfg.config.direccion)
            // **Sale dos veces, aquí y en Iglesia, y es la MISMA columna.** Lo
            // pide así el handoff y así lo tiene el iPad: quien escribe el
            // membrete no debería tener que ir a otra sección a por la mitad.
            Campo(L.t("Estado / provincia", "State / province"), texto: $cfg.config.estado)
            Campo(L.t("Teléfono", "Phone"), texto: $cfg.config.telefono)
            Campo(L.t("Correo institucional", "Institutional email"), texto: $cfg.config.correo)
            Campo(L.t("Pie (opcional)", "Footer (optional)"), texto: $cfg.config.pieInstitucional)
            Campo(L.t("Nombre del secretario", "Secretary name"), texto: $cfg.config.secretarioNombre)
            Campo(L.t("Cargo", "Title"), texto: $cfg.config.secretarioCargo, ultimo: true)
        }
        Nota(L.t("Las casillas vacías no se imprimen: el membrete se cierra sin renglones en blanco.",
                 "Empty fields won't print — the letterhead closes without blank lines."))
        }
    }

    // MARK: Tesorero y pastor

    private var seccionTesorero: some View {
        @Bindable var cfg = cfg
        return Group {
        Grupo(titulo: L.t("TESORERO", "TREASURER")) {
            Campo(L.t("Nombre", "Full name"), texto: $cfg.config.tesoreroNombre)
            Campo(L.t("Cargo", "Title"), texto: $cfg.config.tesoreroCargo)
            Campo(L.t("Correo", "Email"), texto: $cfg.config.tesoreroCorreo)
            Campo(L.t("Teléfono", "Phone"), texto: $cfg.config.tesoreroTelefono, ultimo: true)
        }
        Grupo(titulo: L.t("PASTOR", "PASTOR")) {
            Campo(L.t("Nombre", "Full name"), texto: $cfg.config.pastorNombre)
            Campo(L.t("Cargo", "Title"), texto: $cfg.config.pastorCargo)
            Campo(L.t("Correo", "Email"), texto: $cfg.config.pastorCorreo)
            Campo(L.t("Teléfono", "Phone"), texto: $cfg.config.pastorTelefono, ultimo: true)
        }
        // **Las firmas son de ESTE Mac**, no de la iglesia: es la regla que el
        // propio handoff escribe al lado del logo —*"Signatures, on the other
        // hand, stay on the device where they're drawn"*— y la razón por la que
        // el respaldo se las lleva en su carpeta.
        Grupo(titulo: L.t("FIRMAS DE ESTE MAC", "SIGNATURES ON THIS MAC")) {
            FilaFirma(.tesorero, firmas: firmas) { firmando = .tesorero }
            FilaFirma(.pastor, firmas: firmas, ultimo: true) { firmando = .pastor }
        }
        Grupo {
            Interruptor(L.t("Imprimir las firmas en los PDF", "Print signatures on PDFs"),
                        sub: L.t("Apagado, el bloque de firmas no se imprime: ni raya, ni nombre, ni cargo.",
                                 "When off, the signature block isn't printed at all: no line, no name, no title."),
                        activo: $cfg.config.imprimirFirmas)
        }
        Nota(L.t("El correo y el teléfono de aquí son de la persona, no de la iglesia: esos van en Institución, que es lo que se imprime en el membrete.",
                 "Email and phone here belong to the person, not the church: those go in Institution, which is what prints on the letterhead."))
        }
    }

    // MARK: Acceso

    @ViewBuilder
    private var seccionAcceso: some View {
        Grupo(titulo: L.t("ÁREAS", "AREAS")) {
            Interruptor(L.t("El tesorero puede ver el padrón", "The treasurer can see the roster"),
                        sub: L.t("Membresía es la única parte de Secretaría a la que llega un tesorero.",
                                 "Membership is the only part of Secretary a treasurer can reach."),
                        activo: Binding(
                            get: { cfg.config.tesoreroVePadron },
                            set: { v in Task { _ = await cfg.fijarPermisos(vePadron: v,
                                puedeEliminar: cfg.config.tesoreroPuedeEliminar) } }))
            Interruptor(L.t("El tesorero puede eliminar movimientos", "The treasurer can delete transactions"),
                        sub: L.t("Con esto apagado, el servidor frena el borrado además de la app.",
                                 "With this off, the server blocks deletion as well as the app."),
                        activo: Binding(
                            get: { cfg.config.tesoreroPuedeEliminar },
                            set: { v in Task { _ = await cfg.fijarPermisos(
                                vePadron: cfg.config.tesoreroVePadron, puedeEliminar: v) } }))
        }
        // Como en el iPad: los ve todo el mundo, los mueve el administrador.
        // El servidor ya se lo negaba a los demás, pero el interruptor se
        // movía y volvía solo.
        .disabled(!permisos.administraPermisos)
        if !permisos.administraPermisos {
            Nota(L.t("Solo el administrador de la iglesia puede cambiarlos.",
                     "Only the church administrator can change these."))
        }
        // **Invitar a alguien**, tal cual lo pide el handoff. El envío lo hace
        // `Invitaciones.invitar`, la misma función que el iPhone: la llama una
        // función del servidor que crea la cuenta y manda el correo.
        Grupo(titulo: L.t("INVITAR A ALGUIEN", "INVITE SOMEONE")) {
            Campo(L.t("Correo", "Email"), texto: $invEmail)
            Campo(L.t("Nombre (opcional)", "Name (optional)"), texto: $invNom)
            SelectorFila(L.t("Rol", "Role"), seleccion: $invRol,
                         opciones: [.tesorero, .secretaria, .administrador],
                         rotulo: Self.rolCorto)
            FilaBoton(invitando ? L.t("Enviando…", "Sending…")
                                : L.t("Enviar invitación", "Send invitation"),
                      ultimo: true, activo: puedeInvitar) {
                Task { await invitar() }
            }
        }
        // **La nota dice qué verá QUIEN RECIBE, según el rol elegido**, y
        // cambia con el selector: decía siempre "Verá Tesorería" aunque se
        // invitara a Secretaría, y eso ya se arregló una vez en el iPhone.
        Nota(avisoInvitacion ?? (permisos.administraPermisos
             ? rolExplicado
             : L.t("Solo el administrador de la iglesia puede invitar.",
                   "Only the church administrator can invite people.")))

        // **La sincronización, donde la pone el handoff.** En el iPad vive en
        // la Zona de riesgo porque allí contesta "¿esto está en algún sitio
        // además de este aparato?"; aquí el diseño la quiso al lado de los
        // permisos, y es igual de cierta: las dos hablan de lo que sale de este
        // Mac hacia la iglesia.
        Grupo(titulo: L.t("SINCRONIZACIÓN", "SYNC")) {
            Fila(L.t("Estado", "Status"), motor.estadoLegible)
            // "Sin subir" y no "último cambio": lo que le importa a quien mira
            // esto es si algo suyo se quedó en el aparato.
            Fila(L.t("Sin subir", "Not uploaded"), motor.pendientesLegible)
            // **El handoff no dibuja este botón y entra igual.** Un estado que
            // dice "3 sin subir" y no deja hacer nada es un callejón; el iPhone
            // ya lo ofrece y la función es la misma.
            FilaBoton(L.t("Sincronizar ahora", "Sync now"),
                      ultimo: true, activo: motor.puedeSincronizar) {
                Task { await motor.sincronizar(reintentarLoAtascado: true) }
            }
        }

        Grupo(titulo: L.t("PLAN", "PLAN")) {
            let boton = cfg.config.botonDelPlan(esAdmin: permisos.administraPermisos)
            Fila(L.t("Plan", "Plan"), cfg.config.planLegible)
            // Los rótulos del web, no las claves: salía «cortesia» y la fecha
            // en crudo («2027-03-12»).
            Fila(L.t("Estado", "Status"), cfg.config.estadoSuscripcionLegible)
            Fila(L.t("Vence", "Renews"), cfg.config.venceLegible ?? "—", ultimo: boton == nil)
            // **Se compra aquí** (12-nov, `SuscripcionApple`), como en el
            // iPhone y el iPad. «Gestionar» abre las suscripciones de la App
            // Store: en macOS no hay `manageSubscriptionsSheet`.
            if let boton {
                FilaBoton(boton, ultimo: true) {
                    if cfg.config.compraEnLaApp() == .gestionar {
                        openURL(URL(string: "https://apps.apple.com/account/subscriptions")!)
                    } else {
                        comprando = true
                    }
                }
            }
        }
        .sheet(isPresented: $comprando) { HojaSuscripcion(config: cfg.config) }
        Nota(cfg.config.notaDelPlan(esAdmin: permisos.administraPermisos))
        Nota(L.t("Estos permisos no son solo de la app: el servidor los aplica también, así que cambiarlos aquí cambia lo que se puede hacer desde cualquier aparato.",
                 "These permissions aren't only in the app: the server enforces them too, so changing them here changes what can be done from any device."))
    }

    private var permisos: Permisos {
        Permisos(rol: sesion?.perfil.rol ?? .administrador, iglesia: cfg.config)
    }

    private var puedeInvitar: Bool {
        permisos.administraPermisos && !invitando && invEmail.contains("@")
    }

    /// Qué verá quien reciba la invitación, según el rol elegido.
    private var rolExplicado: String {
        switch invRol {
        case .tesorero:
            return L.t("Verá Tesorería: ingresos, gastos, depósitos y reportes.",
                       "They'll see Treasury: income, expenses, deposits, and reports.")
        case .secretaria:
            return L.t("Verá Secretaría: padrón, actas, servicios y cartas.",
                       "They'll see Secretary: roster, minutes, services, and letters.")
        case .administrador:
            return L.t("Verá todo, y podrá invitar a otros y cambiar los permisos.",
                       "They'll see everything, and can invite others and change permissions.")
        }
    }

    /// El nombre corto de un rol, para el selector. `AjustesRol` hace esto
    /// mismo en iOS y no se puede reusar: vive en `Tamio/Views`, que el Mac no
    /// compila.
    static func rolCorto(_ rol: SesionSupabase.Perfil.Rol) -> String {
        switch rol {
        case .tesorero:      return L.t("Tesorero", "Treasurer")
        case .secretaria:    return L.t("Secretaría", "Secretary")
        case .administrador: return L.t("Administrador", "Administrator")
        }
    }

    private func invitar() async {
        invitando = true
        avisoInvitacion = nil
        do {
            let r = try await Invitaciones.invitar(correo: invEmail, nombre: invNom, rol: invRol)
            avisoInvitacion = r.mensaje
            invEmail = ""
            invNom = ""
        } catch {
            avisoInvitacion = error.localizedDescription
        }
        invitando = false
    }

    // MARK: Categorías

    @ViewBuilder
    private var seccionCategorias: some View {
        Grupo(titulo: L.t("INGRESOS", "INCOME")) {
            let filas = categorias.filas(.ingreso)
            let colores = Paleta.coloresSinRepetir(filas.map(\.nombre))
            ForEach(Array(filas.enumerated()), id: \.offset) { i, f in
                FilaCategoriaVista(nombre: f.nombre, valor: valorDe(f),
                                   ultimo: i == filas.count - 1, color: colores[f.nombre])
            }
        }
        Grupo(titulo: L.t("GASTOS", "EXPENSES")) {
            let filas = categorias.filas(.gasto)
            let colores = Paleta.coloresSinRepetir(filas.map(\.nombre))
            ForEach(Array(filas.enumerated()), id: \.offset) { i, f in
                FilaCategoriaVista(nombre: f.nombre, valor: valorDe(f),
                                   ultimo: i == filas.count - 1, color: colores[f.nombre])
            }
        }
        Nota(L.t("Las categorías se comparten con la app web: renombrar una aquí la renombra en todos los reportes y PDF.",
                 "Categories are shared with the web app: renaming one here renames it in every report and PDF."))
    }

    // MARK: Preferencias

    @ViewBuilder
    private var seccionPreferencias: some View {
        @Bindable var prefs = prefs
        Grupo(titulo: L.t("APARIENCIA", "APPEARANCE")) {
            SelectorFila(L.t("Tema", "Theme"), seleccion: $prefs.tema,
                         opciones: PreferenciasApp.Tema.allCases, rotulo: \.etiqueta)
        }
        Grupo(titulo: L.t("GENERAL", "GENERAL")) {
            SelectorFila(L.t("Idioma", "Language"), seleccion: $prefs.idioma,
                         opciones: PreferenciasApp.Idioma.allCases, rotulo: \.etiqueta)
            SelectorFila(L.t("Tamaño del texto", "Text size"), seleccion: $prefs.tamano,
                         opciones: PreferenciasApp.Tamano.allCases, rotulo: \.etiqueta,
                         ultimo: true)
        }
        Nota(L.t("Tamio sigue la apariencia que elijas aquí, no la del sistema: las tesoreras trabajan a menudo en un salón iluminado con la pantalla oscura.",
                 "Tamio follows the appearance you pick here, not the system one — treasurers often work in a lit hall with a dark screen."))
    }

    // MARK: Datos

    /// **La casa fija de «Trae tus datos»** (handoff, P5 y M6): importar
    /// personas, importar aportes y las dos plantillas. Los aportes, solo a
    /// quien además ve Tesorería: son dinero.
    @ViewBuilder
    private var seccionDatos: some View {
        let p = Permisos.vigentes(sesion)
        Grupo(titulo: L.t("DATOS", "DATA")) {
            FilaBoton(L.t("Importar personas (CSV)…", "Import people (CSV)…")) {
                estado.pidiendoImportarAportantes = true
            }
            if p.ve(.tesoreria) {
                FilaBoton(L.t("Importar aportes (CSV)…", "Import gifts (CSV)…")) {
                    estado.pidiendoImportarAportes = true
                }
            }
            FilaBoton(L.t("Descargar las plantillas", "Download the templates"), ultimo: true) {
                PlantillaImportar.guardarAmbas()
            }
        }
        Nota(L.t("Desde un CSV de Excel, de Google o de otro sistema. Si importas el mismo archivo dos veces, no se duplica nadie. Los aportes, siempre después de las personas.",
                 "From a CSV from Excel, Google or another system. Importing the same file twice won’t duplicate anyone. Gifts always go after people."))

        if Importaciones.puedeImportar(p) {
            let importaciones = ImportacionesVivas.compartida.lista
            Grupo(titulo: L.t("INGRESOS Y GASTOS", "INCOME AND EXPENSES")) {
                FilaBoton(L.t("Importar movimientos (CSV)…", "Import transactions (CSV)…")) {
                    estado.pidiendoImportarMovimientos = true
                }
                FilaBoton(L.t("Descargar la plantilla de movimientos", "Download the transactions template"),
                          ultimo: importaciones.isEmpty) {
                    PlantillaImportar.guardar(.movimientos)
                }
                ForEach(importaciones) { imp in
                    FilaImportacionMac(imp: imp, permisos: p, miId: sesion?.perfil.id ?? "",
                                       ultimo: imp.id == importaciones.last?.id)
                }
            }
            .task { await ImportacionesVivas.compartida.recargar() }
            .onChange(of: MotorSincronizacion.compartido.ultimaSincronizacion) {
                Task { await ImportacionesVivas.compartida.recargar() }
            }
            Nota(L.t("Lo que ya llevabas en Excel o en otro programa. Los ingresos entran como ya depositados, y una importación se puede deshacer entera.",
                     "What you already kept in Excel or another program. Income comes in as already deposited, and an import can be undone entirely."))
        }
    }

    // MARK: Zona de riesgo

    @ViewBuilder
    private var seccionZona: some View {
        Grupo(titulo: L.t("ESTE APARATO", "THIS MAC")) {
            Fila(L.t("Base local", "Local database"),
                 BaseLocal.caida == nil ? L.t("En disco", "On disk")
                                        : L.t("En memoria", "In memory"), ultimo: true)
        }

        Grupo(titulo: L.t("RESPALDO", "BACKUP")) {
            // "Preparado" y no "guardado": la app sabe que hizo el paquete, no
            // si quien lo guardó llegó a elegir dónde ponerlo.
            Fila(L.t("Último respaldo preparado", "Last backup prepared"), ultimoRespaldo)
            Interruptor(L.t("Proteger con una contraseña", "Protect with a password"),
                        sub: L.t("Sin ella, el paquete es un zip que abre cualquiera con acceso al archivo.",
                                 "Without it, the package is a zip anyone with the file can open."),
                        activo: $protegerRespaldo)
            if protegerRespaldo {
                CampoSecreto(L.t("Contraseña", "Password"), texto: $contrasenaRespaldo)
            }
            FilaBoton(L.t("Preparar un respaldo…", "Prepare a backup…"),
                      activo: !trabajando) { Task { await respaldar() } }
            FilaBoton(L.t("Exportar movimientos (CSV)", "Export transactions (CSV)"),
                      valor: cuentaLegible(cuantosMovimientos, L.t("movimientos", "records")),
                      activo: !trabajando) { Task { await exportar(.movimientos) } }
            FilaBoton(L.t("Exportar aportantes (CSV)", "Export contributors (CSV)"),
                      valor: cuentaLegible(cuantosAportantes, L.t("aportantes", "records")),
                      ultimo: true, activo: !trabajando) { Task { await exportar(.aportantes) } }
        }
        // **El handoff dice aquí que "el respaldo va cifrado con la clave de la
        // iglesia", y hoy no es verdad**: va cifrado solo si se pide arriba, y
        // la contraseña la elige quien lo hace, no la iglesia. Una nota que
        // promete un cifrado que no existe es peor que no tener nota, así que
        // se escribe la regla de verdad — y la mitad que sí vale del handoff:
        // el que lo protege necesita esa misma contraseña para restaurarlo.
        Nota(L.t("El respaldo lleva la base entera y los recibos. Si lo proteges, restaurarlo en otro Mac pide esa misma contraseña, y no hay forma de recuperarla. Los CSV son para abrirlos en una hoja de cálculo.",
                 "The backup includes the whole database and the receipts. If you protect it, restoring it on another Mac needs that same password, and there's no way to recover it. The CSVs are for opening in a spreadsheet."))

        Grupo(titulo: L.t("MANTENIMIENTO", "MAINTENANCE")) {
            FilaBoton(L.t("Compactar la base", "Compact the database"),
                      valor: tamanoDeLaBase,
                      activo: !trabajando && (estadoBase?.filasPurgables ?? 0) > 0) {
                confirmarPurgar = true
            }
            FilaBoton(L.t("Restaurar desde un respaldo…", "Restore from a backup…"),
                      ultimo: true, activo: !trabajando) { elegirRespaldo() }
        }
        Nota(L.t("Lo que se borra queda marcado y sigue ocupando sitio: es lo que permite que la baja llegue a los demás aparatos. Al compactar se va de verdad lo que lleve más de \(Compactacion.diasParaPurgar) días borrado y ya haya subido. Los apuntes del Registro nunca se tocan.",
                 "Deleted items stay marked and keep taking space: that's what lets the deletion reach other devices. Compacting permanently removes what has been deleted for more than \(Compactacion.diasParaPurgar) days and has already been uploaded. Log entries are never touched."))

        BotonRiesgo(L.t("Borrar los datos de este Mac", "Erase the data on this Mac"),
                    nota: L.t("Se lleva la copia local y todo lo que no se haya sincronizado todavía, incluida la cola de salida. Tu cuenta y lo que está en el servidor de la iglesia se quedan.",
                              "This removes the local copy and everything that has not synced yet, including the outbox. Your account and the church's server data stay."),
                    error: errorZona, trabajando: trabajando, activo: !trabajando) {
            confirmarReinicio = true
        }
        .confirmationDialog(L.t("¿Borrar los datos de este Mac?", "Erase the data on this Mac?"),
                            isPresented: $confirmarReinicio, titleVisibility: .visible) {
            Button(L.t("Borrar", "Erase"), role: .destructive) { Task { await reiniciar() } }
            Button(L.t("Cancelar", "Cancel"), role: .cancel) { }
        } message: {
            Text(L.t("Este Mac queda como recién instalado y se cierra la sesión. Lo que está en el servidor NO se borra.",
                     "This Mac is left as newly installed and the session is closed. What's on the server is NOT deleted."))
        }
        .confirmationDialog(L.t("¿Compactar la base?", "Compact the database?"),
                            isPresented: $confirmarPurgar, titleVisibility: .visible) {
            Button(L.t("Compactar", "Compact"), role: .destructive) { Task { await purgar() } }
            Button(L.t("Cancelar", "Cancel"), role: .cancel) { }
        } message: {
            Text(L.t("Se van de verdad \(estadoBase?.filasPurgables ?? 0) registros que llevan más de \(Compactacion.diasParaPurgar) días borrados y ya subieron. No se pueden recuperar ni desde otro aparato.",
                     "\(estadoBase?.filasPurgables ?? 0) records deleted for more than \(Compactacion.diasParaPurgar) days and already uploaded will be permanently removed. They can't be recovered, not even from another device."))
        }
        .confirmationDialog(tituloRestaurar, isPresented: Binding(
            get: { porRestaurar != nil }, set: { if !$0 { porRestaurar = nil } }),
                            titleVisibility: .visible) {
            Button(L.t("Restaurar", "Restore"), role: .destructive) {
                if let u = porRestaurar?.url { Task { await restaurar(u) } }
            }
            Button(L.t("Cancelar", "Cancel"), role: .cancel) { porRestaurar = nil }
        } message: {
            if let m = porRestaurar?.manifiesto { Text(ResumenRespaldo.frase(m)) }
        }
        .alert(L.t("Listo", "Done"), isPresented: Binding(
            get: { hecho != nil }, set: { if !$0 { hecho = nil } })) {
            Button("OK", role: .cancel) { hecho = nil }
        } message: {
            if let hecho { Text(hecho) }
        }
        .task {
            estadoBase = await Compactacion.medir()
            await contarLoExportable()
        }
    }

    // MARK: Zona de riesgo · lo que hace cada botón

    private enum Exportacion { case movimientos, aportantes }

    private var tamanoDeLaBase: String {
        guard let e = estadoBase else { return "—" }
        return Compactacion.legible(e.bytesBase)
    }

    private var tituloRestaurar: String {
        L.t("¿Restaurar este respaldo?", "Restore this backup?")
    }

    /// "14 movimientos", o un guion mientras se cuentan. El handoff pone la
    /// cifra en la fila: sin ella, exportar es una apuesta a ciegas —y un CSV
    /// vacío no se distingue de un fallo—.
    private func cuentaLegible(_ n: Int?, _ que: String) -> String {
        guard let n else { return "—" }
        return "\(n) \(que)"
    }

    private func contarLoExportable() async {
        let repo = repositorioMovimientos()
        let movs = ((try? await repo.lista(tipo: .ingreso)) ?? []).count
            + ((try? await repo.lista(tipo: .gasto)) ?? []).count
        // `.todos`: un respaldo sin las bajas no es el padrón, es una foto de
        // los activos de hoy.
        let gente = ((try? await repositorioMiembros().lista(filtro: .todos)) ?? []).count
        cuantosMovimientos = movs
        cuantosAportantes = gente
    }

    private func respaldar() async {
        trabajando = true; errorZona = nil
        do {
            let url = try await Respaldo.crear(
                protegidoCon: protegerRespaldo ? contrasenaRespaldo : nil)
            Respaldo.anotarHecho()
            ultimoRespaldo = Respaldo.ultimoLegible
            guardar(url, como: url.lastPathComponent)
        } catch { errorZona = error.localizedDescription }
        trabajando = false
    }

    private func exportar(_ que: Exportacion) async {
        trabajando = true; errorZona = nil
        switch que {
        case .movimientos:
            let repo = repositorioMovimientos()
            let todos = ((try? await repo.lista(tipo: .ingreso)) ?? [])
                + ((try? await repo.lista(tipo: .gasto)) ?? [])
            if todos.isEmpty {
                errorZona = L.t("No hay movimientos que exportar.",
                                "There are no transactions to export.")
            } else if let url = ExportadorMovimientos.csv(todos) {
                guardar(url, como: url.lastPathComponent)
            }
        case .aportantes:
            let lista = (try? await repositorioMiembros().lista(filtro: .todos)) ?? []
            if lista.isEmpty {
                errorZona = L.t("No hay aportantes que exportar.",
                                "There are no contributors to export.")
            } else if let url = ExportadorAportantes.aportantes(lista) {
                guardar(url, como: url.lastPathComponent)
            }
        }
        trabajando = false
    }

    /// **En el Mac no se "comparte": se guarda donde uno diga.** El iPhone abre
    /// la hoja de compartir porque allí no hay Finder; aquí el gesto es el
    /// panel de guardar de siempre, y el archivo que preparamos se copia
    /// encima del destino elegido.
    private func guardar(_ origen: URL, como nombre: String) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = nombre
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let destino = panel.url else { return }
        do {
            try? FileManager.default.removeItem(at: destino)
            try FileManager.default.copyItem(at: origen, to: destino)
        } catch { errorZona = error.localizedDescription }
    }

    private func elegirRespaldo() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task { await inspeccionar(url) }
    }

    /// **Se mira el manifiesto ANTES de restaurar**, que es lo que deja
    /// preguntar "¿de qué iglesia y de qué día es este paquete?" en vez de
    /// "¿seguro?". Un respaldo protegido no se puede inspeccionar sin su
    /// contraseña: entonces se pide la misma que esté escrita arriba.
    private func inspeccionar(_ url: URL) async {
        trabajando = true; errorZona = nil
        let clave = Respaldo.pideContrasena(url) ? contrasenaRespaldo : nil
        do {
            porRestaurar = (url, try await Respaldo.inspeccionar(url, contrasena: clave))
        } catch {
            errorZona = Respaldo.pideContrasena(url) && (clave ?? "").isEmpty
                ? L.t("Ese respaldo está protegido: escribe su contraseña arriba y vuelve a elegirlo.",
                      "That backup is protected: type its password above and pick it again.")
                : error.localizedDescription
        }
        trabajando = false
    }

    private func restaurar(_ url: URL) async {
        porRestaurar = nil
        trabajando = true; errorZona = nil
        let clave = Respaldo.pideContrasena(url) ? contrasenaRespaldo : nil
        do {
            let m = try await Respaldo.restaurar(url, contrasena: clave)
            hecho = L.t("Restaurado el respaldo de \(m.iglesia).",
                        "Restored the backup from \(m.iglesia).")
        } catch { errorZona = error.localizedDescription }
        trabajando = false
        estadoBase = await Compactacion.medir()
        await contarLoExportable()
    }

    private func purgar() async {
        trabajando = true; errorZona = nil
        do {
            let r = try await Compactacion.purgar()
            hecho = r.bytesLiberados > 0
                ? L.t("Se fueron \(r.filas) registros y se liberaron \(Compactacion.legible(r.bytesLiberados)).",
                      "\(r.filas) records removed, \(Compactacion.legible(r.bytesLiberados)) freed.")
                : L.t("Se fueron \(r.filas) registros. El archivo no encogió: SQLite reutilizará ese hueco.",
                      "\(r.filas) records removed. The file didn't shrink: SQLite will reuse that space.")
        } catch { errorZona = error.localizedDescription }
        trabajando = false
        estadoBase = await Compactacion.medir()
    }

    private func reiniciar() async {
        trabajando = true; errorZona = nil
        do {
            try await BorradoMasivo.reinicioDeFabrica()
            await sesion?.cerrarSesion()
        } catch { errorZona = error.localizedDescription }
        trabajando = false
    }
}

// MARK: - Las piezas de una hoja de ajustes

/// Un grupo de filas, con su rótulo opcional. Es la tarjeta de
/// `ConfiguracionView` traducida al Mac: mismo radio, mismo fondo.
struct Grupo<C: View>: View {
    var titulo: String? = nil
    @ViewBuilder let contenido: () -> C

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let titulo {
                Text(titulo)
                    .font(.sistema(size: 12, weight: .bold))
                    .kerning(0.5)
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 8)
            }
            VStack(spacing: 0) { contenido() }
                .tarjetaMac(18)
        }
    }
}

/// **Una importación de movimientos, con su «Deshacer»** (Configuración ›
/// Datos). Deshacer da de baja todo lo que entró con ella y su corte, después
/// de preguntarlo; un tesorero sin permiso de borrar, solo lo suyo.
struct FilaImportacionMac: View {
    let imp: ImportacionFila
    let permisos: Permisos
    let miId: String
    var ultimo = false

    @State private var preguntando = false
    @State private var deshaciendo = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(imp.archivo.isEmpty ? L.t("Archivo sin nombre", "Unnamed file") : imp.archivo)
                        .font(.sistema(size: 15.5))
                        .strikethrough(imp.deshechaEn != nil)
                        .lineLimit(1)
                    Text(detalle).font(.sistema(size: 12.5)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 12)
                if imp.deshechaEn != nil {
                    Text(L.t("Deshecha", "Undone")).font(.sistema(size: 13)).foregroundStyle(.secondary)
                } else if deshaciendo {
                    ProgressView().controlSize(.small)
                } else if Importaciones.puedeDeshacer(imp, permisos: permisos, miId: miId) {
                    Button(L.t("Deshacer…", "Undo…")) { preguntando = true }
                        .buttonStyle(.plain)
                        .font(.sistema(size: 13))
                        .foregroundStyle(Paleta.negativo)
                }
            }
            .padding(.horizontal, 16)
            .frame(minHeight: Letra.pt(56))
            if !ultimo { Divider().padding(.leading, 16) }
        }
        .confirmationDialog(L.t("¿Deshacer esta importación?", "Undo this import?"),
                            isPresented: $preguntando, titleVisibility: .visible) {
            Button(imp.movimientos == 1 ? L.t("Dar de baja 1 movimiento", "Delete 1 transaction")
                                        : L.t("Dar de baja \(imp.movimientos) movimientos", "Delete \(imp.movimientos) transactions"),
                   role: .destructive) { deshacer() }
            Button(L.t("Cancelar", "Cancel"), role: .cancel) {}
        } message: {
            Text(Importaciones.avisoAlDeshacer(imp))
        }
    }

    private var detalle: String {
        let n = imp.movimientos == 1 ? L.t("1 movimiento", "1 transaction")
                                     : L.t("\(imp.movimientos) movimientos", "\(imp.movimientos) transactions")
        let cuando = Fechas.desdeTexto(imp.creadaEn).map(Fechas.corta) ?? ""
        return [n, cuando, imp.creadaPor ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func deshacer() {
        deshaciendo = true
        Task { @MainActor in
            try? await Importaciones.deshacer(imp)
            await MotorSincronizacion.compartido.sincronizar()
            await ImportacionesVivas.compartida.recargar()
            deshaciendo = false
        }
    }
}

/// Un renglón de solo lectura.
struct Fila: View {
    let rotulo: String
    let valor: String
    var ultimo = false
    init(_ r: String, _ v: String, ultimo: Bool = false) {
        rotulo = r; valor = v; self.ultimo = ultimo
    }
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(rotulo).font(.sistema(size: 15.5))
                Spacer(minLength: 12)
                Text(valor)
                    .font(.sistema(size: 15.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: Letra.pt(50))
            if !ultimo { Divider().padding(.leading, 16) }
        }
    }
}

/// Un renglón que se puede escribir. **Guarda solo cuando se sale de la
/// casilla**: `ConfiguracionIglesiaViewModel` ya reprograma el guardado a cada
/// cambio, y escribir letra a letra dispararía una subida por tecla.
struct Campo: View {
    let rotulo: String
    @Binding var texto: String
    var ultimo = false
    init(_ r: String, texto: Binding<String>, ultimo: Bool = false) {
        rotulo = r; _texto = texto; self.ultimo = ultimo
    }
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(rotulo)
                    .font(.sistema(size: 15.5))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 12)
                TextField("", text: $texto)
                    .textFieldStyle(.plain)
                    .multilineTextAlignment(.trailing)
                    .font(.sistema(size: 15.5))
            }
            .padding(.horizontal, 16)
            .frame(minHeight: Letra.pt(50))
            if !ultimo { Divider().padding(.leading, 16) }
        }
    }
}

/// Como `Campo`, pero lo que se teclea no se lee por encima del hombro. Solo lo
/// usa la contraseña del respaldo, que es la única de esta pantalla.
struct CampoSecreto: View {
    let rotulo: String
    @Binding var texto: String
    var ultimo = false
    init(_ r: String, texto: Binding<String>, ultimo: Bool = false) {
        rotulo = r; _texto = texto; self.ultimo = ultimo
    }
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(rotulo)
                    .font(.sistema(size: 15.5))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 12)
                SecureField("", text: $texto)
                    .textFieldStyle(.plain)
                    .multilineTextAlignment(.trailing)
                    .font(.sistema(size: 15.5))
            }
            .padding(.horizontal, 16)
            .frame(minHeight: Letra.pt(50))
            if !ultimo { Divider().padding(.leading, 16) }
        }
    }
}

struct Interruptor: View {
    let rotulo: String
    let sub: String
    @Binding var activo: Bool
    init(_ r: String, sub: String, activo: Binding<Bool>) {
        rotulo = r; self.sub = sub; _activo = activo
    }
    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(rotulo).font(.sistema(size: 16))
                Text(sub)
                    .font(.sistema(size: 13))
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Toggle("", isOn: $activo).labelsHidden().toggleStyle(.switch)
        }
        .padding(16)
    }
}

struct SelectorFila<T: Hashable>: View {
    let rotulo: String
    @Binding var seleccion: T
    let opciones: [T]
    let etiqueta: (T) -> String
    var ultimo = false

    init(_ r: String, seleccion: Binding<T>, opciones: [T],
         rotulo etiqueta: @escaping (T) -> String, ultimo: Bool = false) {
        self.rotulo = r; _seleccion = seleccion; self.opciones = opciones
        self.etiqueta = etiqueta; self.ultimo = ultimo
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(rotulo).font(.sistema(size: 15.5))
                Spacer(minLength: 12)
                Picker("", selection: $seleccion) {
                    ForEach(opciones, id: \.self) { Text(etiqueta($0)).tag($0) }
                }
                .labelsHidden()
                .fixedSize()
            }
            .padding(.horizontal, 16)
            .frame(minHeight: Letra.pt(50))
            if !ultimo { Divider().padding(.leading, 16) }
        }
    }
}

struct FilaCategoriaVista: View {
    let nombre: String
    var valor: String = ""
    var ultimo = false
    /// El de `Paleta.coloresSinRepetir` de toda la pestaña; sin él, el suyo suelto.
    var color: Color? = nil
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(color ?? Paleta.categoria(Catalogos.clave(deEtiqueta: nombre), nombre: nombre))
                    .frame(width: Letra.pt(10), height: Letra.pt(10))
                Text(nombre).font(.sistema(size: 15.5))
                Spacer(minLength: 0)
                if !valor.isEmpty {
                    Text(valor)
                        .font(.sistema(size: 15.5))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            .padding(.horizontal, 16)
            .frame(minHeight: Letra.pt(46))
            if !ultimo { Divider().padding(.leading, 16) }
        }
    }
}

/// **Una acción de las que no se deshacen, con su explicación debajo.**
///
/// Es el `sAction` del handoff: una tarjeta del ancho de la columna, el rótulo
/// en rojo centrado, y la nota fuera. No lleva chevron porque no lleva a
/// ninguna parte —pregunta y actúa—, y todas las que hay preguntan antes.
struct BotonRiesgo: View {
    let rotulo: String
    let nota: String
    var error: String? = nil
    var trabajando = false
    var activo = true
    let accion: () -> Void

    init(_ r: String, nota: String, error: String? = nil, trabajando: Bool = false,
         activo: Bool = true, accion: @escaping () -> Void) {
        rotulo = r; self.nota = nota; self.error = error
        self.trabajando = trabajando; self.activo = activo; self.accion = accion
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(action: accion) {
                Group {
                    if trabajando {
                        ProgressView().controlSize(.small)
                    } else {
                        Text(rotulo)
                            .font(.sistema(size: 15.5))
                            .foregroundStyle(activo ? Paleta.negativo : Color.secondary)
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(minHeight: Letra.pt(50))
                .tarjetaMac(18)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!activo)
            if let error {
                Text(error)
                    .font(.sistema(size: 12.5))
                    .foregroundStyle(Paleta.negativo)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 8)
            }
            Nota(nota)
        }
    }
}

/// Un renglón que hace algo: exportar, restaurar, liberar espacio. El rótulo va
/// en verde de marca cuando se puede pulsar —es lo que lo distingue de una
/// `Fila`, que solo informa— y en gris cuando no.
struct FilaBoton: View {
    let rotulo: String
    var valor: String = ""
    var ultimo = false
    var activo = true
    let accion: () -> Void

    init(_ r: String, valor: String = "", ultimo: Bool = false,
         activo: Bool = true, accion: @escaping () -> Void) {
        rotulo = r; self.valor = valor; self.ultimo = ultimo
        self.activo = activo; self.accion = accion
    }

    var body: some View {
        VStack(spacing: 0) {
            Button(action: accion) {
                HStack {
                    Text(rotulo)
                        .font(.sistema(size: 15.5))
                        // Un solo `foregroundStyle` con la condición dentro:
                        // encadenar dos deja el color a merced del orden, y
                        // está medido en el iPad que salían los dos verdes.
                        .foregroundStyle(activo ? AnyShapeStyle(Paleta.brand)
                                                : AnyShapeStyle(.primary.opacity(0.7)))
                    Spacer(minLength: 12)
                    if !valor.isEmpty {
                        Text(valor)
                            .font(.sistema(size: 15.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Image(systemName: "chevron.right")
                        .font(.sistema(size: 10, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 16)
                .frame(minHeight: Letra.pt(50))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!activo)
            if !ultimo { Divider().padding(.leading, 16) }
        }
    }
}

/// El texto explicativo de debajo de un grupo.
struct Nota: View {
    let texto: String
    init(_ t: String) { texto = t }
    var body: some View {
        Text(texto)
            .font(.sistema(size: 12.5))
            .foregroundStyle(.tertiary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
    }
}

// MARK: - Las firmas, en el Mac

/// La fila de una firma: su nombre, si la hay, y la miniatura de lo dibujado.
struct FilaFirma: View {
    let firmante: FirmasLocales.Firmante
    let firmas: FirmasLocales
    var ultimo = false
    let accion: () -> Void

    init(_ f: FirmasLocales.Firmante, firmas: FirmasLocales,
         ultimo: Bool = false, accion: @escaping () -> Void) {
        firmante = f; self.firmas = firmas; self.ultimo = ultimo; self.accion = accion
    }

    var body: some View {
        VStack(spacing: 0) {
            Button(action: accion) {
                HStack(spacing: 12) {
                    Text(firmante.titulo).font(.sistema(size: 15.5))
                    Spacer(minLength: 12)
                    if let imagen = firmas.imagen(firmante) {
                        // **La miniatura y no solo la palabra "Guardada".** Una
                        // firma se reconoce mirándola; con el rótulo solo, la
                        // del pastor y la del tesorero cambiadas de sitio no se
                        // notarían hasta ver el PDF.
                        Image(nsImage: imagen)
                            .resizable().scaledToFit()
                            .frame(height: Letra.pt(26))
                            .frame(maxWidth: Letra.pt(140))
                    }
                    Text(firmas.tiene(firmante)
                         ? L.t("Cambiar", "Replace")
                         : L.t("Firmar", "Sign"))
                        .font(.sistema(size: 15.5))
                        .foregroundStyle(Paleta.brand)
                    Image(systemName: "chevron.right")
                        .font(.sistema(size: 10, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 16)
                .frame(minHeight: Letra.pt(50))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if !ultimo { Divider().padding(.leading, 16) }
        }
    }
}

/// **Firmar con el trackpad, que es como se firma en un Mac.**
///
/// El iPhone y el iPad usan `PKCanvasView` de PencilKit, que no existe aquí, así
/// que el lienzo es propio: se guardan los trazos como listas de puntos y se
/// pintan con `Canvas`. Es lo mismo que hace Vista Previa para capturar una
/// firma, y da el mismo resultado —un PNG con el trazo y el fondo transparente—
/// que es lo único que el PDF necesita.
///
/// **Se recorta antes de guardar, y NADA MÁS.** Una rúbrica pequeña hecha en
/// una esquina saldría diminuta dentro del hueco del PDF, que se ajusta al alto
/// disponible; por eso el recorte.
///
/// **Lo que NO se le pasa es `sinFondo`**, aunque esté ahí al lado y suene a lo
/// que uno quiere. Esa función es para una FOTO de una firma en papel: mete la
/// imagen en un contexto de grises sin canal alfa y convierte lo oscuro en
/// tinta. Un dibujo que ya nace transparente entra con el fondo valiendo cero
/// —o sea, negro— y sale un rectángulo negro macizo. Medido aquí: la primera
/// firma guardada en el Mac salió así en la miniatura de la fila.
struct HojaFirmaMac: View {
    let firmante: FirmasLocales.Firmante
    let firmas: FirmasLocales
    @Environment(\.dismiss) private var cerrar

    @State private var trazos: [[CGPoint]] = []
    @State private var actual: [CGPoint] = []
    @State private var error: String?

    /// El lienzo en puntos. Ancho de firma de documento: el recorte se encarga
    /// de que firmar pequeño no salga pequeño.
    private let ancho: CGFloat = 520
    private let alto: CGFloat = 200

    private var hayAlgo: Bool { !trazos.isEmpty || actual.count > 1 }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(firmante.titulo).font(.sistema(size: 13.5, weight: .semibold))
                Spacer(minLength: 0)
                Button(L.t("Cerrar", "Close")) { cerrar() }
                    .buttonStyle(.plain)
                    .font(.sistema(size: 12.5))
                    .foregroundStyle(Paleta.enlace)
            }
            .padding(.horizontal, 16)
            .frame(height: Letra.pt(46))
            Divider()

            VStack(alignment: .leading, spacing: 10) {
                Text(L.t("Firma con el trackpad o el ratón, manteniendo pulsado.",
                         "Sign with the trackpad or mouse, holding the button down."))
                    .font(.sistema(size: 12.5))
                    .foregroundStyle(.secondary)

                lienzo

                Text(L.t("La firma se queda en este Mac. El respaldo se la lleva; la sincronización no.",
                         "The signature stays on this Mac. A backup takes it along; syncing doesn't."))
                    .font(.sistema(size: 11.5))
                    .foregroundStyle(.tertiary)
                if let error {
                    Text(error).font(.sistema(size: 12)).foregroundStyle(Paleta.negativo)
                }
            }
            .padding(18)

            Divider()
            HStack(spacing: 9) {
                if firmas.tiene(firmante) {
                    Button(L.t("Borrar la guardada", "Delete the saved one"), role: .destructive) {
                        firmas.borrar(firmante)
                        cerrar()
                    }
                }
                Spacer(minLength: 0)
                Button(L.t("Empezar de nuevo", "Start over")) {
                    trazos = []; actual = []
                }
                .disabled(!hayAlgo)
                Button { guardar() } label: {
                    Text(L.t("Guardar la firma", "Save the signature")).etiquetaSobreRelleno()
                }
                    .buttonStyle(.borderedProminent)
                    .tint(Paleta.brand)
                    .disabled(!hayAlgo)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
        }
        .frame(width: Letra.pt(560))
    }

    private var lienzo: some View {
        Canvas { ctx, _ in
            for t in trazos + [actual] { ctx.stroke(camino(t), with: .color(.black),
                                                    style: trazoFino) }
        }
        .frame(width: ancho, height: alto)
        // Blanco siempre, también en modo oscuro: se está mirando el papel, no
        // la app. Es la misma regla que `HojaCarta`.
        .background(.white, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.black.opacity(0.25))
                .frame(height: 1)
                .padding(.horizontal, 28)
                .padding(.bottom, 44)
        }
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .strokeBorder(.quaternary, lineWidth: 1))
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { g in actual.append(g.location) }
                .onEnded { _ in
                    // Un clic suelto no es un trazo: dejaría un punto en el
                    // PNG y el recorte lo trataría como dibujo.
                    if actual.count > 1 { trazos.append(actual) }
                    actual = []
                }
        )
    }

    private var trazoFino: StrokeStyle {
        StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round)
    }

    private func camino(_ puntos: [CGPoint]) -> Path {
        var p = Path()
        guard let primero = puntos.first else { return p }
        p.move(to: primero)
        for punto in puntos.dropFirst() { p.addLine(to: punto) }
        return p
    }

    /// **Se pinta en un `NSBitmapImageRep` propio y ya a escala, no con
    /// `lockFocus`.**
    ///
    /// Dos trampas, las dos medidas aquí y las dos con el mismo síntoma —la
    /// firma guardada a 1×, pixelada en el PDF—:
    ///
    /// - `lockFocus` **añade una representación nueva** a la escala de la
    ///   pantalla y dibuja en ella, así que la de 3× que se le hubiera puesto a
    ///   la imagen se queda sin usar.
    /// - Y una `NSImage` de 520×200 puntos con una representación de 1560×600
    ///   píxeles **se rasteriza a 520×200** al pedirle su `CGImage`
    ///   (`cgImage(forProposedRect: nil, …)`, que es lo que hacen `recortada` y
    ///   `datosPNG`). En iOS no pasa porque `UIImage.cgImage` es el bitmap de
    ///   verdad; aquí el punto y el píxel se separan y gana el punto.
    ///
    /// Por eso el bitmap es de 1× y grande —los trazos se escalan al
    /// dibujarlos—, y el margen del recorte se escala con ellos para que la
    /// firma quede enmarcada igual que en el teléfono.
    private func guardar() {
        let escala: CGFloat = 3
        let anchoPx = Int(ancho * escala), altoPx = Int(alto * escala)
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil,
                                         pixelsWide: anchoPx, pixelsHigh: altoPx,
                                         bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB,
                                         bytesPerRow: 0, bitsPerPixel: 0),
              let ctx = NSGraphicsContext(bitmapImageRep: rep) else {
            error = L.t("No se pudo preparar la firma.",
                        "The signature could not be prepared.")
            return
        }

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        NSColor.black.setStroke()
        for t in trazos {
            guard let primero = t.first else { continue }
            let ruta = NSBezierPath()
            ruta.lineWidth = 2.2 * escala
            ruta.lineCapStyle = .round
            ruta.lineJoinStyle = .round
            // El eje Y de AppKit va al revés que el de SwiftUI.
            ruta.move(to: NSPoint(x: primero.x * escala, y: (alto - primero.y) * escala))
            for punto in t.dropFirst() {
                ruta.line(to: NSPoint(x: punto.x * escala, y: (alto - punto.y) * escala))
            }
            ruta.stroke()
        }
        NSGraphicsContext.restoreGraphicsState()

        let imagen = NSImage(size: NSSize(width: anchoPx, height: altoPx))
        imagen.addRepresentation(rep)

        do {
            try firmas.guardar(FirmasLocales.recortada(imagen, margen: 12 * escala),
                               para: firmante)
            cerrar()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

// MARK: - Fondos (F1 · F2, `docs/diseno-fondos/Fondos-F1-F2-iPad-Mac.dc.html`)

/// **Configuración › Fondos en el Mac.** La tabla de cuatro columnas con la
/// suma al pie; elegir un fondo abre su ficha y «Nuevo fondo» la misma en
/// blanco.
///
/// **La ficha va en hoja y no en el inspector** del diseño: Configuración no
/// alimenta el inspector (`SeccionMac.alimentaInspector`), y encenderlo solo
/// para una sección es el quitar-y-poner del inspector al cambiar de sección,
/// sospechoso de la caída del 23-sep (CONTEXTO, «Lo que queda» 6). La hoja es
/// la misma que el diseño dibuja para crear.
struct SeccionFondosMac: View {
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?
    @State private var vm = FondosViewModel.compartido
    @State private var creando = false
    @State private var abierto: Fondo?
    @State private var verArchivados = false

    private var puedeEscribir: Bool { Permisos.vigentes(sesion).escribe }
    private var activos: [Fondo] { vm.fondos.filter(\.activo) }
    private var archivados: [Fondo] { vm.fondos.filter { !$0.activo } }
    private var visibles: [Fondo] { verArchivados ? archivados : activos }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Spacer()
                Button { creando = true } label: { Label(L.t("Nuevo fondo", "New fund"), systemImage: "plus") }
                    .keyboardShortcut("n", modifiers: [.command, .option])
                    .disabled(!puedeEscribir)
            }
            if vm.fondos.isEmpty {
                vacio
            } else {
                Grupo {
                    cabecera
                    if !verArchivados { filaGeneral }
                    ForEach(visibles) { f in filaFondo(f) }
                    if !verArchivados { filaSuma }
                }
                if !archivados.isEmpty || verArchivados {
                    Button(verArchivados
                           ? L.t("Ver los activos", "Show active funds")
                           : (archivados.count == 1 ? L.t("1 fondo archivado · Ver archivados", "1 archived fund · Show archived")
                                                    : L.t("\(archivados.count) fondos archivados · Ver archivados",
                                                          "\(archivados.count) archived funds · Show archived"))) {
                        verArchivados.toggle()
                    }
                    .buttonStyle(.plain)
                    .font(.sistema(size: 12.5))
                    .foregroundStyle(Paleta.enlace)
                    .padding(.horizontal, 8)
                }
                ForEach(vm.saldos.filter(\.restringidoEnNegativo)) { s in
                    if let f = s.fondo {
                        Label {
                            // En negrita el fondo y la cifra. Era Markdown dentro de un
                            // `String`, y un `String` no se interpreta: salían los
                            // asteriscos (visto en el Mac el 31-oct).
                            (Text(L.t("\(f.nombre) está en \(Money.saldo(s.final)).", "\(f.nombre) is at \(Money.saldo(s.final)).")).bold()
                             + Text(L.t(" Es restringido: el dinero de otro fondo no debería cubrirlo.",
                                        " It’s restricted: money from another fund shouldn’t cover it.")))
                                .font(.sistema(size: 12.5))
                        } icon: {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Paleta.aviso)
                        }
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Paleta.aviso.opacity(0.12), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    }
                }
            }
        }
        .task { await vm.cargarSaldos() }
        .sheet(isPresented: $creando) { FichaFondoMac(original: nil, puedeEscribir: puedeEscribir) }
        .sheet(item: $abierto) { f in FichaFondoMac(original: f, puedeEscribir: puedeEscribir) }
    }

    private var vacio: some View {
        Grupo {
            VStack(spacing: 10) {
                Image(systemName: "banknote").font(.sistema(size: 36)).foregroundStyle(.secondary)
                Text(L.t("Aparta dinero con nombre", "Set money aside by name")).font(.sistema(size: 15, weight: .semibold))
                Text(L.t("Un fondo guarda dinero para algo: el templo nuevo, las misiones, ayudar a una familia. El saldo de la iglesia no cambia: solo se reparte.",
                         "A fund holds money for something: the new building, missions, helping a family. The church’s balance doesn’t change; it’s only split."))
                    .font(.sistema(size: 13)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Button { creando = true } label: {
                    Text(L.t("Crear el primer fondo", "Create the first fund")).etiquetaSobreRelleno()
                }
                .buttonStyle(.borderedProminent).tint(Paleta.brand)
                .disabled(!puedeEscribir)
            }
            .frame(maxWidth: .infinity)
            .padding(28)
        }
    }

    private func columnas<A: View, B: View, C: View, D: View>(
        @ViewBuilder _ a: () -> A, @ViewBuilder _ b: () -> B, @ViewBuilder _ c: () -> C, @ViewBuilder _ d: () -> D
    ) -> some View {
        HStack(spacing: 12) {
            a().frame(maxWidth: .infinity, alignment: .leading)
            b().frame(width: Letra.pt(120), alignment: .leading)
            c().frame(width: Letra.pt(110), alignment: .trailing)
            d().frame(width: Letra.pt(120), alignment: .trailing)
        }
        .padding(.horizontal, 16)
    }

    private var cabecera: some View {
        VStack(spacing: 0) {
            columnas { rotulo(L.t("FONDO", "FUND")) } _: { rotulo(L.t("TIPO", "TYPE")) } _: {
                rotulo(L.t("APERTURA", "OPENING"))
            } _: { rotulo(L.t("SALDO", "BALANCE")) }
            .frame(minHeight: Letra.pt(34))
            Divider()
        }
    }

    private func rotulo(_ t: String) -> some View {
        Text(t).font(.sistema(size: 11, weight: .bold)).kerning(0.5).foregroundStyle(.tertiary)
    }

    private func nombre(_ n: String, _ sub: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(n).font(.sistema(size: 14.5))
            if let sub, !sub.isEmpty { Text(sub).font(.sistema(size: 12)).foregroundStyle(.secondary) }
        }
    }

    private func cifra(_ c: Centavos, negrita: Bool = false) -> some View {
        Text(Money.saldo(c)).font(.sistema(size: 14.5, weight: negrita ? .semibold : .regular)).monospacedDigit()
            .foregroundStyle(c < 0 ? Paleta.negativo : .primary)
    }

    /// **La apertura del General dice «resto»: no se escribe** (nota 4).
    private var filaGeneral: some View {
        VStack(spacing: 0) {
            columnas { nombre(L.t("Fondo general", "General fund"), L.t("Lo que no está apartado", "What isn’t set aside")) }
            _: { Text("—").foregroundStyle(.tertiary) }
            _: { Text(L.t("resto", "remainder")).font(.sistema(size: 13)).foregroundStyle(.secondary) }
            _: { cifra(vm.saldo(nil)?.final ?? 0) }
            .frame(minHeight: Letra.pt(48))
            Divider().padding(.leading, 16)
        }
    }

    private func filaFondo(_ f: Fondo) -> some View {
        Button { abierto = f } label: {
            VStack(spacing: 0) {
                columnas { nombre(f.nombre, f.proposito) }
                _: { PastillaFondoMac(restringido: f.restringido) }
                _: { Text(Money.saldo(f.saldoInicial)).font(.sistema(size: 14)).monospacedDigit().foregroundStyle(.secondary) }
                _: { cifra(vm.saldo(f.id)?.final ?? f.saldoInicial) }
                .frame(minHeight: Letra.pt(48))
                .contentShape(Rectangle())
                Divider().padding(.leading, 16)
            }
        }
        .buttonStyle(.plain)
    }

    private var filaSuma: some View {
        columnas {
            VStack(alignment: .leading, spacing: 2) {
                Text(L.t("Suma de los fondos", "Sum of funds")).font(.sistema(size: 14.5, weight: .semibold))
                Label(L.t("Cuadra con el saldo de tesorería", "Matches the treasury balance"), systemImage: "checkmark.circle.fill")
                    .font(.sistema(size: 12)).foregroundStyle(Paleta.brand)
            }
        } _: { EmptyView() } _: { EmptyView() } _: { cifra(vm.saldoTesoreria, negrita: true) }
        .frame(minHeight: Letra.pt(52))
        .background(Color.primary.opacity(0.04))
    }
}

/// La pastilla de tipo en el Mac: candado en los restringidos (nota 4).
struct PastillaFondoMac: View {
    let restringido: Bool
    var body: some View {
        HStack(spacing: 4) {
            if restringido { Image(systemName: "lock.fill").font(.sistema(size: 9.5)) }
            Text(restringido ? L.t("Restringido", "Restricted") : L.t("Libre", "Unrestricted"))
        }
        .font(.sistema(size: 11.5, weight: .semibold))
        .lineLimit(1)
        .foregroundStyle(restringido ? Paleta.morado : Color.secondary)
        .padding(.horizontal, 8).padding(.vertical, 3)
        .background((restringido ? Paleta.morado : Color.secondary).opacity(0.14), in: Capsule())
    }
}

/// **La ficha de un fondo en el Mac (F2)**, para crearlo o editarlo. Las
/// categorías con casillas: si una ya lleva a otro fondo, su nombre va al lado
/// en gris, y marcarla la cambia de fondo (nota 5).
struct FichaFondoMac: View {
    let original: Fondo?
    let puedeEscribir: Bool

    @Environment(\.dismiss) private var cerrar
    @State private var vm = FondosViewModel.compartido
    @State private var nombre = ""
    @State private var proposito = ""
    @State private var restringido = false
    @State private var apertura = ""
    @State private var categorias: Set<String> = []
    @State private var intento = false
    @State private var preguntandoBorrar = false

    private var usos: Int { original.map { vm.usos[$0.id] ?? 0 } ?? 0 }
    private var saldoHoy: Centavos { original.flatMap { vm.saldo($0.id)?.final } ?? 0 }
    private var nombreLimpio: String { nombre.trimmingCharacters(in: .whitespaces) }
    private var aperturaValida: Centavos? {
        let t = apertura.trimmingCharacters(in: .whitespaces)
        return t.isEmpty ? 0 : Money.desdeTexto(t)
    }
    private var faltan: [String] {
        var f: [String] = []
        if nombreLimpio.isEmpty { f.append(L.t("el nombre", "the name")) }
        if aperturaValida == nil { f.append(L.t("un saldo de apertura válido", "a valid opening balance")) }
        return f
    }

    var body: some View {
        HojaMac(titulo: original == nil ? L.t("Nuevo fondo", "New fund") : (original?.nombre ?? ""),
                rotuloGuardar: original == nil ? L.t("Crear fondo", "Create fund") : L.t("Guardar cambios", "Save changes"),
                faltan: faltan, intentoGuardar: intento, alGuardar: guardar) {
            // Solo lectura apaga los campos, no la hoja: «Cancelar» tiene que
            // seguir cerrándola.
            Group { campos }.disabled(!puedeEscribir)
        }
        .onAppear(perform: rellenar)
        .confirmationDialog(L.t("¿Borrar este fondo?", "Delete this fund?"), isPresented: $preguntandoBorrar) {
            Button(L.t("Borrar fondo", "Delete fund"), role: .destructive) {
                guard let f = original else { return }
                Task { try? await vm.eliminar(f); await vm.cargarSaldos(); cerrar() }
            }
        }
    }

    @ViewBuilder
    private var campos: some View {
            SeccionHoja(titulo: L.t("FONDO", "FUND")) {
                FilaTexto(rotulo: L.t("Nombre", "Name"), valor: $nombre)
                FilaTexto(rotulo: L.t("Para qué", "Purpose"), valor: $proposito, marcador: L.t("Templo nuevo · fase 2", "New building · phase 2"))
                ArmazonFila {
                    HStack(spacing: 12) {
                        RotuloFila(texto: L.t("Tipo", "Type"))
                        Picker("", selection: $restringido) {
                            Text(L.t("Libre", "Unrestricted")).tag(false)
                            Text(L.t("Restringido", "Restricted")).tag(true)
                        }
                        .pickerStyle(.segmented).labelsHidden().frame(width: Letra.pt(240))
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                FilaTexto(rotulo: L.t("Saldo de apertura", "Opening balance"), valor: $apertura, marcador: "$0.00")
                    .disabled(CandadoDeMeses.compartido.ultimo != nil)
            }
            if CandadoDeMeses.compartido.ultimo != nil { FranjaAperturaMac { cerrar() } }
            Text(restringido
                 ? L.t("El donante dijo para qué y no se puede usar en otra cosa. Tamio avisa si un gasto lo deja en negativo. El saldo de apertura se descuenta del Fondo general.",
                       "The donor said what it’s for and it can’t be used for anything else. Tamio warns you if an expense takes it below zero. The opening balance is taken from the general fund.")
                 : L.t("La junta lo apartó y puede cambiar de idea. El saldo de apertura se descuenta del Fondo general.",
                       "The board set it aside and can change its mind. The opening balance is taken from the general fund."))
                .font(.sistema(size: 11.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)

            SeccionHoja(titulo: L.t("CATEGORÍAS QUE LE LLEVAN DINERO", "CATEGORIES THAT FEED IT"),
                        nota: L.t("Un ingreso o gasto de estas categorías entra a este fondo sin preguntar. En cada movimiento se puede cambiar.",
                                  "Income or expenses in these categories go to this fund automatically. You can change it on each transaction.")) {
                ForEach(todasLasCategorias, id: \.self) { etiqueta in casilla(etiqueta) }
            }

            if let f = original, let anio = vm.delAnio.first(where: { $0.id == f.id }) {
                SeccionHoja(titulo: L.t("ESTE AÑO", "THIS YEAR")) {
                    filaDato(L.t("Entradas", "In"), Money.fmt(anio.entradas))
                    filaDato(L.t("Salidas", "Out"), Money.fmt(anio.salidas))
                    filaDato(L.t("Movimientos", "Transactions"), "\(usos)")
                }
            }

            if let f = original {
                HStack(spacing: 10) {
                    if usos == 0 {
                        Button(L.t("Borrar fondo…", "Delete fund…"), role: .destructive) { preguntandoBorrar = true }
                    } else if f.activo {
                        Button(L.t("Archivar…", "Archive…")) { archivar(true) }.disabled(saldoHoy != 0)
                    } else {
                        Button(L.t("Reactivar", "Reactivate")) { archivar(false) }
                    }
                    Spacer()
                }
                .disabled(!puedeEscribir)
                if usos > 0 && f.activo && saldoHoy != 0 {
                    Text(L.t("Para archivar, el saldo tiene que quedar en $0.00. Hoy tiene \(Money.saldo(saldoHoy)).",
                             "To archive it, its balance must be $0.00. Today it’s \(Money.saldo(saldoHoy))."))
                        .font(.sistema(size: 11.5)).foregroundStyle(.secondary)
                }
            }
    }

    private var todasLasCategorias: [String] {
        var vistas = Set<String>()
        return (Catalogos.categorias(.ingreso) + Catalogos.categorias(.gasto)).filter {
            vistas.insert(Catalogos.categoriaGuardable($0)).inserted
        }
    }

    private func casilla(_ etiqueta: String) -> some View {
        let clave = Catalogos.categoriaGuardable(etiqueta)
        let otro = vm.fondoDe(categoria: clave).flatMap { $0 == original?.id ? nil : vm.fondo($0)?.nombre }
        return ArmazonFila(alto: 34) {
            Toggle(isOn: Binding(get: { categorias.contains(clave) },
                                 set: { if $0 { categorias.insert(clave) } else { categorias.remove(clave) } })) {
                HStack(spacing: 6) {
                    Text(etiqueta).font(.sistema(size: 13))
                    if let otro, !categorias.contains(clave) {
                        Text(L.t("· va a \(otro)", "· goes to \(otro)")).font(.sistema(size: 12)).foregroundStyle(.secondary)
                    }
                }
            }
            .toggleStyle(.checkbox)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func filaDato(_ r: String, _ v: String) -> some View {
        ArmazonFila(alto: 34) {
            HStack {
                Text(r).font(.sistema(size: 12.5)).foregroundStyle(.secondary)
                Spacer()
                Text(v).font(.sistema(size: 13)).monospacedDigit()
            }
        }
    }

    private func rellenar() {
        guard let f = original else { return }
        nombre = f.nombre
        proposito = f.proposito ?? ""
        restringido = f.restringido
        apertura = f.saldoInicial == 0 ? "" : Money.fmt(f.saldoInicial)
        categorias = Set(vm.ligaduras.filter { $0.fondo == f.id }.map { Catalogos.categoriaGuardable($0.categoria) })
    }

    private func guardar() -> Bool {
        guard puedeEscribir else { return true }
        intento = true
        guard faltan.isEmpty, let centavos = aperturaValida else { return false }
        var f = original ?? Fondo(nombre: nombreLimpio, orden: (vm.fondos.map(\.orden).max() ?? 0) + 1)
        f.nombre = nombreLimpio
        let p = proposito.trimmingCharacters(in: .whitespaces)
        f.proposito = p.isEmpty ? nil : p
        f.restringido = restringido
        f.saldoInicial = centavos
        let fondo = f, marcadas = categorias
        Task { try? await vm.guardar(fondo, categorias: marcadas) }
        return true
    }

    private func archivar(_ si: Bool) {
        guard var f = original else { return }
        f.activo = !si
        let fondo = f, marcadas = categorias
        Task { try? await vm.guardar(fondo, categorias: marcadas); cerrar() }
    }
}

/// **El menú «Fondo» del Mac** (captura rápida, inspector y recurrentes): el
/// General y los fondos activos, con candado en los restringidos; elegir uno a
/// mano lo fija y ya no se mueve con la categoría (F3 nota 1). Si el que lleva
/// está archivado, también sale, para no enseñarlo vacío.
struct SelectorFondoMac: View {
    @Binding var fondo: String?
    @Binding var tocado: Bool
    @State private var vm = FondosViewModel.compartido

    var body: some View {
        HStack(spacing: 8) {
            Picker("", selection: Binding(get: { fondo ?? "" },
                                          set: { fondo = $0.isEmpty ? nil : $0; tocado = true })) {
                Text(L.t("Fondo general", "General fund")).tag("")
                ForEach(vm.activos + vm.fondos.filter { !$0.activo && $0.id == fondo }) { f in
                    if f.restringido {
                        Label(f.nombre, systemImage: "lock.fill").tag(f.id)
                    } else {
                        Text(f.nombre).tag(f.id)
                    }
                }
            }
            .labelsHidden()
            .accessibilityLabel(L.t("Fondo", "Fund"))
            if !tocado && fondo != nil {
                Text(L.t("Por la categoría", "From the category"))
                    .font(.sistema(size: 11.5)).foregroundStyle(.secondary)
            }
        }
    }
}


// MARK: - Configuración › QuickBooks (Q2 · Q3) y la hoja de exportar (Q1 · Q5)

/// **El mapeo en el Mac** (Q2): tabla agrupada con la cuenta editable en cada
/// fila (Tab baja a la siguiente), el estado a la derecha y «Falta» en naranja
/// con su triángulo. Mapeo y Exportaciones arriba, «Solo lo que falta» y
/// «Exportar…».
struct SeccionQuickBooksMac: View {
    enum Pestana: Hashable { case mapeo, exportaciones }

    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?
    @State private var vm = QuickBooksViewModel.compartido
    @State private var pestana: Pestana = .mapeo
    @State private var soloFaltan = false
    @State private var exportando = false
    @State private var abierta: ExportacionContable?
    @State private var preguntandoRestaurar = false

    private var puedeEscribir: Bool { Permisos.vigentes(sesion).escribe }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Picker("", selection: $pestana) {
                    Text(L.t("Mapeo", "Mapping")).tag(Pestana.mapeo)
                    Text(L.t("Exportaciones", "Exports")).tag(Pestana.exportaciones)
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
                Spacer()
                if pestana == .mapeo {
                    Toggle(L.t("Solo lo que falta · \(vm.faltan)", "Only what’s missing · \(vm.faltan)"), isOn: $soloFaltan)
                        .toggleStyle(.button)
                }
                Button { exportando = true } label: { Label(L.t("Exportar…", "Export…"), systemImage: "arrow.up.doc") }
            }
            if pestana == .mapeo { mapeo } else { exportaciones }
        }
        .task { await vm.cargar() }
        .sheet(isPresented: $exportando) { HojaExportarQBMac() }
        .sheet(item: $abierta) { e in CambiosQBMac(exportacion: e) }
        .confirmationDialog(L.t("¿Restaurar las sugerencias?", "Restore the suggestions?"), isPresented: $preguntandoRestaurar) {
            Button(L.t("Restaurar", "Restore")) { Task { await vm.restaurar() } }
        } message: {
            Text(L.t("Solo cambian las que siguen sugeridas. Las que alguien cambió a mano se quedan.",
                     "Only the ones still suggested change. Those someone changed by hand stay."))
        }
    }

    @ViewBuilder
    private var mapeo: some View {
        if !vm.configurado {
            VStack(alignment: .leading, spacing: 10) {
                Text(L.t("Tamio trae sugerencias en inglés para cada categoría, método de pago y fondo. Prepáralas y revisa solo lo que no le cuadre al contador.",
                         "Tamio brings suggestions in English for each category, payment method and fund. Prepare them and review only what doesn’t fit the accountant."))
                    .font(.sistema(size: 12.5)).foregroundStyle(.secondary)
                Button(L.t("Preparar el mapeo", "Prepare the mapping")) { Task { await vm.preparar() } }
                    .buttonStyle(.borderedProminent).tint(Paleta.brand).disabled(!puedeEscribir)
            }
        } else {
            Text(L.t("A qué cuenta de QuickBooks Online va cada cosa de Tamio. Vale para toda la iglesia. Escribe la cuenta como en el plan de cuentas del contador; Tab pasa a la siguiente.",
                     "Which QuickBooks Online account each thing in Tamio goes to. It’s for the whole church. Type the account as in the accountant’s chart of accounts; Tab moves to the next one."))
                .font(.sistema(size: 12)).foregroundStyle(.secondary)
            VStack(spacing: 0) {
                HStack {
                    Text(L.t("En Tamio", "In Tamio")).frame(width: Letra.pt(220), alignment: .leading)
                    Text(L.t("Cuenta o Class de QuickBooks", "QuickBooks account or class")).frame(maxWidth: .infinity, alignment: .leading)
                    Text(L.t("Estado", "Status")).frame(width: Letra.pt(90), alignment: .leading)
                }
                .font(.sistema(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                .padding(.horizontal, 12).padding(.vertical, 8)
                ForEach(GrupoMapeoQB.allCases) { g in grupo(g) }
            }
            .tarjetaMac(12)
            if puedeEscribir {
                Button(L.t("Restaurar las sugerencias…", "Restore the suggestions…")) { preguntandoRestaurar = true }
                    .buttonStyle(.link)
            }
        }
    }

    @ViewBuilder
    private func grupo(_ g: GrupoMapeoQB) -> some View {
        let todas = vm.filas.filter { $0.grupo == g }
        let filas = soloFaltan ? todas.filter(\.falta) : todas
        HStack {
            Text(g.titulo.uppercased()).font(.sistema(size: 10.5, weight: .bold)).kerning(0.5).foregroundStyle(.secondary)
            Spacer()
            if g == .fondos {
                Toggle(L.t("Separar fondos con Class", "Separate funds with Class"),
                       isOn: Binding(get: { vm.separarFondos }, set: { v in Task { await vm.fijarSepararFondos(v) } }))
                    .toggleStyle(.checkbox).font(.sistema(size: 11))
                    .disabled(!puedeEscribir)
                    .help(L.t("Las clases solo existen en QuickBooks Online Plus y Advanced.",
                              "Classes exist only in QuickBooks Online Plus and Advanced."))
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(Color.primary.opacity(0.04))
        if soloFaltan && filas.isEmpty {
            Label(L.t("Las \(todas.count) tienen cuenta", "All \(todas.count) have an account"), systemImage: "checkmark")
                .font(.sistema(size: 12.5)).foregroundStyle(.secondary)
                .padding(.horizontal, 12).padding(.vertical, 8)
        } else if g != .fondos || vm.separarFondos {
            ForEach(filas) { f in FilaMapeoMac(fila: f, puedeEscribir: puedeEscribir) }
        }
    }

    @ViewBuilder
    private var exportaciones: some View {
        if vm.exportaciones.isEmpty {
            Text(L.t("Todavía no se ha exportado nada.", "Nothing has been exported yet."))
                .font(.sistema(size: 12.5)).foregroundStyle(.secondary)
        } else {
            VStack(spacing: 0) {
                ForEach(vm.exportaciones) { e in
                    Button { abierta = e } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(QuickBooksAjustesMac.periodo(e)).font(.sistema(size: 13, weight: .semibold))
                                Text([e.forma.etiqueta, e.asientos == 1 ? L.t("1 asiento", "1 entry") : L.t("\(e.asientos) asientos", "\(e.asientos) entries"),
                                      e.creadaPor, e.creadaEn.flatMap(Fechas.desdeISO).map { Fechas.corta($0) }]
                                        .compactMap { $0 }.joined(separator: " · "))
                                    .font(.sistema(size: 11.5)).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if let n = vm.cambios[e.id]?.count, n > 0 {
                                PildoraMac(texto: n == 1 ? L.t("1 cambió", "1 changed") : L.t("\(n) cambiaron", "\(n) changed"),
                                           tono: .aviso, chica: true)
                            }
                            Image(systemName: "chevron.right").font(.sistema(size: 10, weight: .semibold)).foregroundStyle(.tertiary)
                        }
                        .padding(.horizontal, 12).padding(.vertical, 9)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Divider()
                }
            }
            .tarjetaMac(12)
        }
    }
}

enum QuickBooksAjustesMac {
    static func periodo(_ e: ExportacionContable) -> String {
        let d = String(e.desde.prefix(7)), h = String(e.hasta.prefix(7))
        return d == h ? Fechas.periodoLegible(d) : "\(Fechas.periodoLegible(d)) – \(Fechas.periodoLegible(h))"
    }
}

/// Una fila editable del mapeo: guarda al pulsar Intro o al salir del campo.
private struct FilaMapeoMac: View {
    let fila: FilaMapeoQB
    let puedeEscribir: Bool
    @State private var vm = QuickBooksViewModel.compartido
    @State private var texto = ""
    @FocusState private var enfocado: Bool

    var body: some View {
        HStack(spacing: 10) {
            Text(fila.etiqueta).font(.sistema(size: 13)).foregroundStyle(fila.archivada ? .secondary : .primary)
                .frame(width: Letra.pt(210), alignment: .leading)
            HStack(spacing: 6) {
                if puedeEscribir {
                    TextField("", text: $texto,
                              prompt: Text(fila.tipo == .fondo ? L.t("Escribe la Class…", "Type the class…")
                                                               : L.t("Escribe la cuenta…", "Type the account…")))
                        .textFieldStyle(.roundedBorder)
                        .focused($enfocado)
                        .onSubmit { guardar() }
                        .onChange(of: enfocado) { _, ahora in if !ahora { guardar() } }
                    // **Las ya usadas, en un menú y no en `.textInputSuggestions`.**
                    // Con las sugerencias puestas en las filas, al preparar el
                    // mapeo la ventana entraba en un bucle de maquetación (2-nov,
                    // en el Mac de Iván: 100 % de CPU y 4 GB sin parar): cada
                    // puente de sugerencias rehacía su ventanita, eso pedía medir
                    // la ventana y medirla volvía a rehacerlas. Pasaba con la
                    // lista vacía también, y desde que se hizo la pantalla. Es lo
                    // mismo que ofrece el iPhone: «Ya usadas en Tamio».
                    if fila.tipo != .fondo, !usadas.isEmpty {
                        Menu {
                            Section(L.t("Ya usadas en Tamio", "Already used in Tamio")) {
                                ForEach(usadas, id: \.self) { c in
                                    Button(c) { texto = c; guardar() }
                                }
                            }
                        } label: { Image(systemName: "chevron.down") }
                        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                        .help(L.t("Ya usadas en Tamio", "Already used in Tamio"))
                        .accessibilityLabel(L.t("Ya usadas en Tamio", "Already used in Tamio"))
                    }
                } else {
                    Text(fila.cuenta.isEmpty ? "—" : fila.cuenta).font(.sistema(size: 13))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Group {
                if fila.falta {
                    Label(L.t("Falta", "Missing"), systemImage: "exclamationmark.triangle")
                        .foregroundStyle(Paleta.aviso)
                } else {
                    Text(fila.estado).foregroundStyle(.secondary)
                }
            }
            .font(.sistema(size: 12)).frame(width: Letra.pt(90), alignment: .leading)
        }
        .padding(.horizontal, 12).padding(.vertical, 5)
        .background(enfocado ? Paleta.brandFill : .clear)
        .onAppear { texto = fila.cuenta }
        .onChange(of: fila.cuenta) { _, c in if !enfocado { texto = c } }
    }

    /// Como en el iPhone: las cuentas ya puestas en otras filas y la sugerida
    /// de esta, sin repetir.
    private var usadas: [String] {
        Array(Set(vm.cuentasUsadas + (fila.sugerencia.isEmpty ? [] : [fila.sugerencia]))).sorted()
    }

    private func guardar() {
        let limpio = texto.trimmingCharacters(in: .whitespaces)
        guard limpio != fila.cuenta else { return }
        Task { await vm.guardar(fila, cuenta: limpio) }
    }
}

/// Lo que cambió después de una exportación (Q3), en hoja.
private struct CambiosQBMac: View {
    let exportacion: ExportacionContable
    @Environment(\.dismiss) private var cerrar
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?
    @State private var vm = QuickBooksViewModel.compartido

    var body: some View {
        let lista = vm.cambios[exportacion.id] ?? []
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(QuickBooksAjustesMac.periodo(exportacion)).font(.sistema(size: 15, weight: .bold))
                Spacer()
                Button(L.t("Cerrar", "Close")) { cerrar() }.keyboardShortcut(.cancelAction)
            }
            Text([exportacion.forma.etiqueta, exportacion.archivo, exportacion.creadaPor].compactMap { $0 }.joined(separator: " · "))
                .font(.sistema(size: 12)).foregroundStyle(.secondary)
            Divider()
            if lista.isEmpty {
                Text(L.t("Nada cambió después de exportarlo.", "Nothing changed after it was exported."))
                    .foregroundStyle(.secondary)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(lista) { c in
                            VStack(alignment: .leading, spacing: 2) {
                                Text((c.tipo == .ingreso ? L.t("Ingreso", "Income") : L.t("Gasto", "Expense"))
                                     + " \(c.folio) · \(Catalogos.etiquetaDeCategoria(c.categoria))").font(.sistema(size: 13, weight: .semibold))
                                Text(c.evento.texto + (c.evento.cuando.map { " · " + Fechas.corta($0) } ?? ""))
                                    .font(.sistema(size: 12)).foregroundStyle(.secondary)
                                if let d = c.evento.detalle { Text(d).font(.sistema(size: 11.5)).foregroundStyle(.secondary) }
                            }
                        }
                    }
                }
                .frame(maxHeight: Letra.pt(320))
                HStack {
                    Button(L.t("Mandar la lista al contador…", "Send the list to the accountant…")) {
                        NSSharingService(named: .composeEmail)?.perform(withItems: [vm.textoCambios(exportacion)])
                    }
                    Spacer()
                    Button(L.t("Ya se corrigió en QuickBooks", "Already fixed in QuickBooks")) {
                        Task { await vm.marcarVistos(exportacion); cerrar() }
                    }
                    .buttonStyle(.borderedProminent).tint(Paleta.brand)
                    .disabled(!Permisos.vigentes(sesion).escribe)
                }
            }
        }
        .padding(20)
        .frame(width: Letra.pt(520))
    }
}

/// **«Exportar para QuickBooks» en el Mac** (Q1 · Q5): periodo, forma, la
/// vista previa del asiento que cuadra, los avisos, «Correo al contador…» y
/// «Guardar en el Mac…». La primera vez, Q5 lleva al mapeo.
struct HojaExportarQBMac: View {
    @Environment(\.dismiss) private var cerrar
    @Environment(EstadoVentana.self) private var estado
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?
    @State private var vm = QuickBooksViewModel.compartido
    @State private var desde = ""
    @State private var hasta = ""
    @State private var forma: FormaExportacion = .resumen
    @State private var hecho: String?

    private var vista: VistaPreviaQB? {
        guard !desde.isEmpty, !hasta.isEmpty else { return nil }
        return vm.vistaPrevia(desde: min(desde, hasta), hasta: max(desde, hasta), forma: forma)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if vm.configurado { exportar } else { primeraVez }
        }
        .frame(width: Letra.pt(640))
        .task {
            // Con lo ya cargado primero: releer tarda y la hoja salía con el
            // periodo en blanco un par de segundos.
            if desde.isEmpty, let m = vm.meses.first { desde = m; hasta = m }
            await vm.cargar()
            if desde.isEmpty { desde = vm.meses.first ?? Fechas.claveMes(Date()); hasta = desde }
        }
    }

    private var primeraVez: some View {
        VStack(spacing: 12) {
            Image(systemName: "arrow.up.doc").font(.sistema(size: 30)).foregroundStyle(.secondary).padding(.top, 24)
            Text(L.t("Primero, a qué cuenta va cada cosa", "First, which account each thing goes to"))
                .font(.sistema(size: 15, weight: .bold))
            Text(L.t("Tu contador lleva las cuentas en QuickBooks Online. Dile a Tamio a qué cuenta de QuickBooks va cada categoría, cada método de pago y cada fondo. Se hace una vez y vale para toda la iglesia.",
                     "Your accountant keeps the books in QuickBooks Online. Tell Tamio which QuickBooks account each category, payment method and fund goes to. You do it once and it works for the whole church."))
                .font(.sistema(size: 12.5)).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Text(L.t("Ya viene relleno con sugerencias en inglés. Solo revisa.", "It comes filled in with suggestions in English. Just review."))
                .font(.sistema(size: 11.5)).foregroundStyle(.secondary)
            notaConexion
            HStack {
                Spacer()
                Button(L.t("Cancelar", "Cancel")) { cerrar() }.keyboardShortcut(.cancelAction)
                Button(L.t("Preparar el mapeo…", "Prepare the mapping…")) {
                    Task {
                        await vm.preparar()
                        cerrar()
                        estado.seccion = .config
                        estado.ajustePedido = .quickbooks
                    }
                }
                .buttonStyle(.borderedProminent).tint(Paleta.brand)
                .disabled(!Permisos.vigentes(sesion).escribe)
            }
            .padding(.top, 6)
        }
        .padding(22)
    }

    private var notaConexion: some View {
        Label {
            Text(L.t("No es una conexión. Tamio prepara un archivo y tú se lo mandas al contador. Tamio no entra en su cuenta de QuickBooks.",
                     "It isn’t a connection. Tamio prepares a file and you send it to your accountant. Tamio doesn’t sign in to their QuickBooks account."))
        } icon: { Image(systemName: "info.circle") }
        .font(.sistema(size: 11.5)).foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    private var exportar: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L.t("Exportar para QuickBooks", "Export for QuickBooks")).font(.sistema(size: 14, weight: .bold))
                    Text(L.t("Un archivo CSV de asientos (Journal entries) para QuickBooks Online. Tamio no entra en la cuenta del contador.",
                             "A CSV file of journal entries for QuickBooks Online. Tamio doesn’t sign in to the accountant’s account."))
                        .font(.sistema(size: 11.5)).foregroundStyle(.secondary)
                }
                Spacer()
                Button(L.t("Mapeo…", "Mapping…")) {
                    cerrar(); estado.seccion = .config; estado.ajustePedido = .quickbooks
                }
                .buttonStyle(.link)
            }
            HStack(spacing: 8) {
                Text(L.t("Periodo", "Period")).foregroundStyle(.secondary).frame(width: Letra.pt(70), alignment: .trailing)
                Picker("", selection: $desde) { ForEach(vm.meses, id: \.self) { Text(Fechas.periodoLegible($0)).tag($0) } }
                    .labelsHidden().frame(width: Letra.pt(160))
                Text(L.t("a", "to"))
                Picker("", selection: $hasta) { ForEach(vm.meses, id: \.self) { Text(Fechas.periodoLegible($0)).tag($0) } }
                    .labelsHidden().frame(width: Letra.pt(160))
            }
            .font(.sistema(size: 12.5))
            HStack(spacing: 8) {
                Text(L.t("Forma", "Format")).foregroundStyle(.secondary).frame(width: Letra.pt(70), alignment: .trailing)
                Picker("", selection: $forma) {
                    Text(L.t("Resumen mensual", "Monthly summary")).tag(FormaExportacion.resumen)
                    Text(L.t("Detalle (un asiento por movimiento)", "Detail (one entry per transaction)")).tag(FormaExportacion.detalle)
                }
                .pickerStyle(.radioGroup).horizontalRadioGroupLayout().labelsHidden()
            }
            .font(.sistema(size: 12.5))
            if let v = vista {
                previa(v)
                avisos(v)
                AvisoSinCerrarMac(meses: vm.meses.filter { $0 >= min(desde, hasta) && $0 <= max(desde, hasta) })
            }
            if let hecho {
                Label(hecho, systemImage: "checkmark.circle.fill").font(.sistema(size: 12)).foregroundStyle(Paleta.brand)
            }
            HStack {
                Button(L.t("Cancelar", "Cancel")) { cerrar() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button { Task { await correo() } } label: { Label(L.t("Correo al contador…", "Email the accountant…"), systemImage: "envelope") }
                    .disabled(vista?.lineas.isEmpty ?? true)
                Button(vista?.antes.isEmpty == false ? L.t("Exportar otra vez…", "Export again…") : L.t("Guardar en el Mac…", "Save to Mac…")) {
                    Task { await guardarEnElMac() }
                }
                .buttonStyle(.borderedProminent).tint(Paleta.brand)
                .keyboardShortcut(.defaultAction)
                .disabled(vista?.lineas.isEmpty ?? true)
            }
        }
        .padding(20)
    }

    /// La vista previa del asiento (solo el Mac, Q1 nota 7): las primeras
    /// líneas y al pie que débitos y créditos cuadran.
    private func previa(_ v: VistaPreviaQB) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text("Journal No.").frame(width: Letra.pt(120), alignment: .leading)
                Text("Account").frame(maxWidth: .infinity, alignment: .leading)
                Text("Class").frame(width: Letra.pt(110), alignment: .leading)
                Text("Debits").frame(width: Letra.pt(90), alignment: .trailing)
                Text("Credits").frame(width: Letra.pt(90), alignment: .trailing)
            }
            .font(.sistema(size: 10.5, weight: .semibold)).foregroundStyle(.secondary).padding(.vertical, 6)
            Divider()
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(v.lineas.prefix(40).enumerated()), id: \.offset) { _, l in
                        HStack {
                            Text(l.asiento).frame(width: Letra.pt(120), alignment: .leading)
                            Text(l.cuenta).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                            Text(l.clase.isEmpty ? "—" : l.clase).lineLimit(1).frame(width: Letra.pt(110), alignment: .leading)
                            Text(l.debito == 0 ? "" : Money.fmt(l.debito)).frame(width: Letra.pt(90), alignment: .trailing)
                            Text(l.credito == 0 ? "" : Money.fmt(l.credito)).frame(width: Letra.pt(90), alignment: .trailing)
                        }
                        .font(.sistema(size: 11.5)).monospacedDigit().padding(.vertical, 4)
                    }
                    if v.lineas.count > 40 {
                        Text(L.t("\(v.lineas.count - 40) líneas más…", "\(v.lineas.count - 40) more lines…"))
                            .font(.sistema(size: 11)).foregroundStyle(.secondary).padding(.vertical, 4)
                    }
                }
            }
            .frame(maxHeight: Letra.pt(220))
            Divider()
            HStack {
                Text(v.debitos == v.creditos ? L.t("Cuadra: débitos = créditos", "Balances: debits = credits")
                                             : L.t("No cuadra", "Doesn’t balance"))
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(Money.fmt(v.debitos)).frame(width: Letra.pt(90), alignment: .trailing)
                Text(Money.fmt(v.creditos)).frame(width: Letra.pt(90), alignment: .trailing)
            }
            .font(.sistema(size: 11.5, weight: .bold)).monospacedDigit().padding(.vertical, 6)
        }
        .padding(.horizontal, 10)
        .tarjetaMac(10)
    }

    @ViewBuilder
    private func avisos(_ v: VistaPreviaQB) -> some View {
        let lineas: [String] = [
            v.antes.first.map { e in
                L.t("\(QuickBooksAjustesMac.periodo(e)) ya se exportó\(e.creadaPor.map { " (\($0))" } ?? ""). Si el contador lo sube otra vez, QuickBooks lo duplica.",
                    "\(QuickBooksAjustesMac.periodo(e)) was already exported\(e.creadaPor.map { " (\($0))" } ?? ""). If the accountant uploads it again, QuickBooks duplicates it.")
            },
            v.cambios > 1 ? L.t("\(v.cambios) movimientos de esos meses cambiaron después.", "\(v.cambios) transactions in those months changed afterwards.") : nil,
            v.pendientes.cuantos == 1 ? L.t("1 pendiente no va (\(Money.fmt(v.pendientes.suma))).",
                                            "1 pending doesn’t go (\(Money.fmt(v.pendientes.suma)))." )
                : v.pendientes.cuantos > 1 ? L.t("\(v.pendientes.cuantos) pendientes no van (\(Money.fmt(v.pendientes.suma))).",
                                                 "\(v.pendientes.cuantos) pending don’t go (\(Money.fmt(v.pendientes.suma)))." ) : nil,
            v.cambios == 1 ? L.t("1 movimiento de esos meses cambió después.", "1 transaction in those months changed afterwards.") : nil,
            v.sinCuenta.isEmpty ? nil : L.t("Sin cuenta: \(v.sinCuenta.joined(separator: ", ")). Irán a «Uncategorized».",
                                            "No account: \(v.sinCuenta.joined(separator: ", ")). They’ll go to “Uncategorized”."),
            !v.separarFondos && FondosViewModel.compartido.hayFondos
                ? L.t("Sin Class, QuickBooks no separa los fondos.", "Without Class, QuickBooks doesn’t separate the funds.") : nil,
        ].compactMap { $0 }
        if !lineas.isEmpty {
            Label(lineas.joined(separator: " "), systemImage: "exclamationmark.triangle")
                .font(.sistema(size: 12)).foregroundStyle(Paleta.aviso)
                .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                .background(Paleta.avisoFill, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
    }

    private func archivos() async -> [URL]? {
        guard let v = vista, let csv = try? await vm.exportar(v, autor: sesion?.perfil.firma ?? "") else { return nil }
        return csv + vm.comoSubirlo(v)
    }

    private func guardarEnElMac() async {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = L.t("Guardar aquí", "Save here")
        panel.message = L.t("Elige la carpeta para el archivo de QuickBooks", "Choose the folder for the QuickBooks file")
        guard panel.runModal() == .OK, let carpeta = panel.url, let urls = await archivos() else { return }
        var escritos: [URL] = []
        for u in urls {
            let destino = carpeta.appendingPathComponent(u.lastPathComponent)
            try? FileManager.default.removeItem(at: destino)
            if (try? FileManager.default.copyItem(at: u, to: destino)) != nil { escritos.append(destino) }
        }
        NSWorkspace.shared.activateFileViewerSelecting(escritos)
        hecho = L.t("Guardado y apuntado en Exportaciones.", "Saved and logged in Exports.")
    }

    private func correo() async {
        guard let urls = await archivos() else { return }
        let servicio = NSSharingService(named: .composeEmail)
        servicio?.subject = L.t("Archivo para QuickBooks", "File for QuickBooks")
        servicio?.perform(withItems: urls)
        hecho = L.t("Listo para el correo y apuntado en Exportaciones.", "Ready to email and logged in Exports.")
    }
}
