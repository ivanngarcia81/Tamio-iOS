import StoreKit
import SwiftUI

// MARK: - Rutas de navegación

/// Las secciones son las mismas que en el iPad, y ahora también el mismo tipo.
/// Aquí había una enumeración gemela con sus propios iconos y colores: por eso
/// ninguna fila usaba el mismo símbolo en las dos plataformas.
private typealias AjustesRuta = SeccionAjustes

// MARK: - Vista principal

struct IPhoneAjustesView: View {
    @Environment(\.colorScheme) private var esquema
    /// Los datos de la iglesia ya no son `@State` de esta pantalla: vienen del
    /// origen único que comparten iPhone, iPad y los documentos. Antes cada
    /// pantalla tenía los suyos y no coincidían — el teléfono decía "Iglesia
    /// Nueva Vida" y el iPad "Iglesia Getsemaní".
    @State private var cfg = ConfiguracionIglesiaViewModel.compartido
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?
    @State private var invEmail    = ""
    @State private var invNom      = ""

    var body: some View {
        List {
            Section {
                NavigationLink(value: AjustesRuta.cuenta) { perfil }
            }
            .listRowBackground(Color(.secondarySystemGroupedBackground))

            Section {
                filaNav(.iglesia, val: cfg.config.nombre.isEmpty
                        ? L.t("Sin configurar", "Not set") : cfg.config.nombre)
                filaNav(.institucion)
                filaNav(.tesorero)
                filaNav(.acceso)
            } header: {
                Text(L.t("Iglesia", "Church")).textCase(nil)
            } footer: {
                Text(L.t("Define quién entra a Tesorería y quién a Secretaría.",
                         "Defines who can access Treasury and who accesses Secretary."))
            }
            .listRowBackground(Color(.secondarySystemGroupedBackground))

            Section {
                // Las categorías son las de ingresos y gastos: no las ve quien
                // no entra a Tesorería.
                if permisos.veAjuste(.categorias) { filaNav(.categorias) }
                if permisos.veAjuste(.fondos) { filaNav(.fondos) }
                if permisos.veAjuste(.quickbooks) { filaNav(.quickbooks) }
                // Solo iglesias en dólares (Plaid). La ruta ya existía y no
                // tenía fila: en el teléfono no se llegaba a conectar el banco
                // más que desde el mosaico de Tesorería.
                if permisos.veAjuste(.banco) { filaNav(.banco) }
                if permisos.veAjuste(.datos) { filaNav(.datos) }
                filaNav(.preferencias)
            } header: {
                Text(L.t("General", "General")).textCase(nil)
            } footer: {
                // Para quien no ve la Zona de riesgo, la última sección de la
                // lista es esta, y la versión tiene que seguir estando: es lo
                // primero que se pregunta cuando algo va mal.
                if !permisos.veAjuste(.zona) { pieVersion }
            }
            .listRowBackground(Color(.secondarySystemGroupedBackground))

            if permisos.veAjuste(.zona) {
                Section {
                    // Era la única fila sin icono de toda la pantalla, y encima
                    // la que más conviene reconocer de un vistazo.
                    filaNav(.zona, destacada: true)
                } footer: {
                    // La versión va aquí, al pie de la última sección, y no
                    // flotando sobre la lista con `safeAreaInset`. Con el borde
                    // suave de iOS 26 el contenido corre por debajo de la barra
                    // de pestañas, así que ese texto acababa impreso encima de
                    // la fila de Preferencias.
                    VStack(alignment: .leading, spacing: 10) {
                        // Nombra lo que hay DENTRO, y en el orden en que sale.
                        // Al mover aquí la sincronización, la frase anterior
                        // —"los cambios aquí no se pueden deshacer"— pasó a ser
                        // falsa para lo primero que se ve.
                        Text(L.t("Sincronización, respaldos y borrado de datos. Lo de abajo no se puede deshacer.",
                                 "Sync, backups, and data deletion. What's at the bottom cannot be undone."))
                        pieVersion
                    }
                }
                .listRowBackground(Color(.secondarySystemGroupedBackground))
            }
        }
        .listStyle(.insetGrouped)
        .scrollEdgeEffectStyle(.soft, for: .all)
        .navigationTitle(L.t("Ajustes", "Settings"))
        .navigationBarTitleDisplayMode(.large)
        .navigationDestination(for: AjustesRuta.self) { ruta in destino(ruta) }
        .task { await cfg.cargar() }
        .onDisappear { Task { await cfg.guardarYa() } }
    }

    /// Los de la sesión y los de la iglesia. La cuenta la hace `Permisos`, no
    /// esta vista: el iPad pregunta lo mismo y tiene que contestar igual.
    private var permisos: Permisos {
        Permisos(rol: sesion?.perfil.rol ?? .administrador, iglesia: cfg.config)
    }

    /// El número de versión, que va al pie de la ÚLTIMA sección de la lista —y
    /// cuál es la última depende del rol.
    private var pieVersion: some View {
        Text(VersionApp.pie)
            .foregroundStyle(.tertiary)
            .frame(maxWidth: .infinity, alignment: .center)
    }

    // MARK: - Fila perfil (compacta, índice)

    /// Quien ha entrado, del perfil de la sesión. Iban su nombre, su correo y
    /// sus iniciales escritos a mano aquí, en la pantalla de Cuenta, en la del
    /// iPad y en el pie de la sidebar: cuatro copias del mismo dato para una
    /// app en la que cada iglesia tiene sus propios usuarios.
    private var perfil: some View {
        let p = sesion?.perfil ?? SesionSupabase.Perfil()
        return HStack(spacing: 14) {
            Text(p.iniciales)
                .font(.subheadline.weight(.bold)).foregroundStyle(Paleta.sobreRelleno)
                .frame(width: 44, height: 44)
                .background(Paleta.brand, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(p.nombre.isEmpty ? L.t("Tu cuenta", "Your account") : p.nombre)
                    .font(.headline)
                Text(L.t("Cuenta · \(p.correo)", "Account · \(p.correo)"))
                    .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .padding(.vertical, 6)
    }

    // MARK: - Fila con icono de color

    /// El título, el símbolo y el color salen de la sección: eran tres
    /// argumentos que había que escribir bien en cada llamada, y basta con
    /// equivocarse en uno para que el teléfono y el iPad dejen de coincidir.
    private func filaNav(_ ruta: AjustesRuta, val: String = "",
                         destacada: Bool = false) -> some View {
        NavigationLink(value: ruta) {
            HStack(spacing: 14) {
                Image(systemName: ruta.icono)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Paleta.sobre(ruta.color, esquema))
                    .frame(width: 32, height: 32)
                    .background(ruta.color, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                Text(ruta.titulo)
                    .font(.body)
                    .foregroundStyle(destacada ? Paleta.negativo : .primary)
                if !val.isEmpty {
                    Spacer()
                    Text(val).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }
    }

    // MARK: - Destinos

    @ViewBuilder
    private func destino(_ ruta: AjustesRuta) -> some View {
        switch ruta {
        case .cuenta:
            AjustesCuentaView()
        case .iglesia:
            AjustesIglesiaView(nombre: $cfg.config.nombre, ciudad: $cfg.config.ciudad,
                               estado: $cfg.config.estado, pais: $cfg.config.pais,
                               cp: $cfg.config.codigoPostal,
                               ein: $cfg.config.idFiscal, moneda: $cfg.config.moneda,
                               apertura: $cfg.config.saldoInicial)
        case .institucion:
            AjustesInstitucionView(nombreIglesia: cfg.config.nombre,
                                   dir: $cfg.config.direccion, estado2: $cfg.config.ciudad,
                                   tel: $cfg.config.telefono, correo: $cfg.config.correo,
                                   pie: $cfg.config.pieInstitucional,
                                   sec: $cfg.config.secretarioNombre,
                                   cargo: $cfg.config.secretarioCargo)
        case .tesorero:
            AjustesTesorerosView(cfg: cfg)
        case .acceso:
            AjustesAccesoView(invEmail: $invEmail, invNom: $invNom)
        case .categorias:
            AjustesCategoriasView()
        case .fondos:
            AjustesFondosView()
        case .quickbooks:
            QuickBooksAjustesIOS()
        // La misma vista: en el teléfono pinta su diseño propio (1b–1d).
        case .banco:
            SeccionBanco()
                .navigationTitle(L.t("Banco", "Bank"))
                .navigationBarTitleDisplayMode(.inline)
        case .datos:
            AjustesDatosView()
        case .preferencias:
            AjustesPreferenciasView()
        case .zona:
            AjustesZonaView()
        }
    }
}

// MARK: - Cuenta

/// El rol, en el idioma de la app. `perfiles.rol` guarda `tesorero`,
/// `secretaria` o `administrador`, que son claves y no texto para leer.
enum AjustesRol {
    /// Solo el nombre del rol, para listas y selectores.
    static func corto(_ rol: SesionSupabase.Perfil.Rol) -> String {
        switch rol {
        case .tesorero:      return L.t("Tesorero", "Treasurer")
        case .secretaria:    return L.t("Secretaría", "Secretary")
        case .administrador: return L.t("Administrador", "Administrator")
        }
    }

    static func legible(_ rol: SesionSupabase.Perfil.Rol) -> String {
        switch rol {
        case .tesorero:      return L.t("Tesorero · Tesorería", "Treasurer · Treasury")
        case .secretaria:    return L.t("Secretaría", "Secretary")
        case .administrador: return L.t("Administrador · Tesorería y Secretaría",
                                        "Administrator · Treasury & Secretary")
        }
    }
}

private struct AjustesCuentaView: View {
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?
    private let motor = MotorSincronizacion.compartido
    @State private var bloqueo = BloqueoBiometrico.compartido
    @State private var confirmarCierre = false
    @State private var confirmarBorrado = false
    @State private var borrando = false
    @State private var errorBorrado: String?

    /// Lo que puede el aparato. Se pregunta una vez al construir la vista y no
    /// dentro del `body`: `canEvaluatePolicy` toca el sistema de seguridad y el
    /// `body` se reevalúa muchas veces.
    private let biometria = BloqueoBiometrico.disponible()

    /// El candado de este aparato, y por qué está donde está: no es un permiso
    /// de la iglesia —eso es "Acceso y áreas", que decide quién entra al
    /// servidor— sino quién abre ESTA app en ESTE teléfono.
    @ViewBuilder
    private var seguridad: some View {
        Toggle(isOn: $bloqueo.activo) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L.t("Pedir \(BloqueoBiometrico.nombreBiometria) al abrir",
                         "Require \(BloqueoBiometrico.nombreBiometria) to open"))
                    .font(.subheadline)
                Text(L.t("También tapa las cuentas en el conmutador de apps.",
                         "Also hides the accounts in the app switcher."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .tint(Paleta.brand)
        .disabled(!biometria.puede)
    }

    private var pieSeguridad: String {
        if let motivo = biometria.motivo { return motivo }
        return L.t("Si \(BloqueoBiometrico.nombreBiometria) no reconoce la cara, se puede abrir con el código del aparato: nadie se queda fuera de su propia contabilidad.",
                   "If \(BloqueoBiometrico.nombreBiometria) doesn't recognize you, the device passcode also opens it: nobody gets locked out of their own books.")
    }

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
        List {
            // Cabecera de perfil completa (fiel al handoff)
            Section {
                let p = sesion?.perfil ?? SesionSupabase.Perfil()
                HStack(spacing: 14) {
                    Text(p.iniciales)
                        .font(.title2.weight(.bold)).foregroundStyle(Paleta.sobreRelleno)
                        .frame(width: 64, height: 64)
                        .background(Paleta.brand, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(p.nombre.isEmpty ? L.t("Tu cuenta", "Your account") : p.nombre)
                            .font(.title3.weight(.semibold))
                        Text(p.correo).font(.subheadline).foregroundStyle(.secondary)
                        // El rol de verdad, no "Administrador" escrito a mano:
                        // a un tesorero le decía que era administrador.
                        Text(AjustesRol.legible(p.rol))
                            .font(.caption).foregroundStyle(.secondary)
                        HStack(spacing: 4) {
                            // El punto verde decía "Sincronizado" siempre, en
                            // la misma pantalla donde ahora el estado se lee
                            // del motor. Ver `MotorSincronizacion`.
                            Circle()
                                .fill(motor.haFallado ? Paleta.negativo : Paleta.brand)
                                .frame(width: 7, height: 7)
                            Text(motor.estadoLegible)
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.vertical, 6)
            }
            .listRowBackground(Color(.secondarySystemGroupedBackground))

            Section {
                HStack {
                    Text(L.t("Versión", "Version")).font(.subheadline)
                    Spacer()
                    Text(VersionApp.completa).font(.subheadline).foregroundStyle(.secondary)
                }
                // **Aquí estaban "Ayuda" y "Acerca de", las dos en
                // "Próximamente".** Se quitaron el 7 de septiembre de 2026 en
                // vez de rellenarlas: una ayuda necesita texto escrito por
                // alguien que conozca a las iglesias que la van a leer, y un
                // "Acerca de" no tiene nada que decir que no esté ya en la fila
                // de arriba. Dos filas que llevan meses sin llevar a ninguna
                // parte enseñan que la pantalla no se mira, y eso contagia al
                // resto. Vuelven cuando haya qué poner dentro.
                //
                // La ayuda volvió el 25-oct con el manual de uso, que abre el
                // PDF en Safari (ver `ManualDeUso`). "Acerca de" sigue fuera.
                Link(destination: ManualDeUso.url) {
                    HStack {
                        // En el verde de los enlaces, como "Cerrar sesión" en
                        // rojo: dice que se toca y que sale de la app.
                        Text(L.t("Manual de uso", "User guide")).font(.subheadline)
                        Spacer()
                        Image(systemName: "arrow.up.right")
                            .font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                    }
                }
            } header: {
                Text(L.t("Aplicación", "Application")).textCase(nil)
            }
            .listRowBackground(Color(.secondarySystemGroupedBackground))

            Section {
                seguridad
                // La cuenta, no el aparato: viaja con ella a todos.
                if !ModoRevision.sinLogin { ControlSegundoFactor().font(.subheadline) }
            } header: {
                Text(L.t("Seguridad", "Security")).textCase(nil)
            } footer: {
                Text(pieSeguridad)
            }
            .listRowBackground(Color(.secondarySystemGroupedBackground))

            Section {
                Button(role: .destructive) { pedirCierre() } label: {
                    Text(L.t("Cerrar sesión", "Sign out")).foregroundStyle(Paleta.negativo)
                        .font(.subheadline).frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                .disabled(sesion == nil)
                .confirmationDialog(L.t("¿Cerrar sesión?", "Sign out?"),
                                    isPresented: $confirmarCierre,
                                    titleVisibility: .visible) {
                    Button(L.t("Cerrar sesión", "Sign out"), role: .destructive) {
                        Task { await sesion?.cerrarSesion() }
                    }
                    Button(L.t("Cancelar", "Cancel"), role: .cancel) { }
                } message: {
                    Text(SesionSupabase.Aviso.mensaje(pendientes: motor.pendientes))
                }
            } footer: {
                Text(SesionSupabase.Aviso.nota)
            }
            .listRowBackground(Color(.secondarySystemGroupedBackground))

            // **Borrar la cuenta va AQUÍ y no en la Zona de riesgo.** La regla
            // 5.1.1(v) de Apple pide que se pueda borrar la cuenta desde
            // dentro de la app y que se encuentre; quien la busca la busca en
            // "Cuenta", al lado de cerrar sesión, no en una zona que habla de
            // respaldos y de datos.
            Section {
                Button(role: .destructive) { confirmarBorrado = true } label: {
                    if borrando {
                        ProgressView().frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        Text(L.t("Borrar mi cuenta", "Delete my account"))
                            .foregroundStyle(Paleta.negativo)
                            .font(.subheadline).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .buttonStyle(.plain)
                .disabled(sesion == nil || borrando)
                .confirmationDialog(L.t("¿Borrar tu cuenta?", "Delete your account?"),
                                    isPresented: $confirmarBorrado,
                                    titleVisibility: .visible) {
                    Button(L.t("Sí, borrar mi cuenta", "Yes, delete my account"),
                           role: .destructive) {
                        Task { await borrarCuenta() }
                    }
                    Button(L.t("Cancelar", "Cancel"), role: .cancel) { }
                } message: {
                    Text(BorradoDeCuenta.avisoCorto)
                }
                if let errorBorrado {
                    Text(errorBorrado).font(.caption).foregroundStyle(Paleta.negativo)
                }
            } footer: {
                Text(BorradoDeCuenta.aviso)
            }
            .listRowBackground(Color(.secondarySystemGroupedBackground))
        }
        .listStyle(.insetGrouped)
        .scrollEdgeEffectStyle(.soft, for: .all)
        .navigationTitle(L.t("Cuenta", "Account"))
        .navigationBarTitleDisplayMode(.inline)
    }

    /// Los avisos y los tres pasos viven en `BorradoDeCuenta`, junto a la
    /// sesión: esta pantalla y la del iPad ofrecen lo mismo, y escrito dos
    /// veces se corrige una y la otra se queda mintiendo.
    private func borrarCuenta() async {
        borrando = true
        errorBorrado = nil
        do {
            try await BorradoDeCuenta.ejecutar(sesion)
        } catch {
            errorBorrado = error.localizedDescription
        }
        borrando = false
    }
}

// MARK: - Iglesia

private struct AjustesIglesiaView: View {
    @Binding var nombre: String
    @Binding var ciudad: String
    @Binding var estado: String
    @Binding var pais: String
    @Binding var cp: String
    @Binding var ein: String
    @Binding var moneda: String
    /// En centavos, como todo el dinero de la app. Era un `String` suelto que
    /// no salía de la pantalla: se tecleaba "5000", se veía escrito, y al salir
    /// se perdía. Y como texto libre, "cinco mil" era un valor válido.
    @Binding var apertura: Centavos
    @State private var aperturaTexto = ""
    /// C12f: con meses cerrados, ni el saldo de apertura ni la moneda se mueven.
    @State private var candado = CandadoDeMeses.compartido

    var body: some View {
        List {
            Section {
                SelectorLogo()
            } footer: {
                // Lo que hace distinto al logo de la firma, dicho donde se
                // decide: la firma se queda en el aparato a propósito, el logo
                // no. Sin esto, quien conoce una regla supone la otra.
                Text(L.t("El logo se guarda para toda la iglesia: sale en los documentos que genere cualquier aparato. Las firmas, en cambio, se quedan en el aparato donde se dibujan.",
                         "The logo is saved for the whole church: it appears on documents generated from any device. Signatures, on the other hand, stay on the device where they're drawn."))
            }
            .listRowBackground(Color(.secondarySystemGroupedBackground))

            Section {
                // Los ejemplos de los campos se TRADUCEN cambiándolos, no
                // traduciéndolos: un formulario en inglés que sugiere "Nuevo
                // León" o "Lucía Márquez" no está sugiriendo nada. Es el
                // criterio que ya usaba el iPad, y de ahí salen los siete del
                // membrete; los de aquí faltaban y salían en español con la app
                // en inglés.
                campoF(L.t("Nombre de la iglesia", "Church name"), $nombre,
                       L.t("p. ej. Iglesia Nueva Vida", "e.g. New Life Church"))
                campoF(L.t("Ciudad (opcional)", "City (optional)"), $ciudad,
                       L.t("p. ej. Monterrey", "e.g. Newark"))
                campoF(L.t("Estado/Provincia (opcional)", "State/Province (optional)"), $estado,
                       L.t("p. ej. Nuevo León", "e.g. New Jersey"))
                campoF(L.t("País (opcional)", "Country (optional)"), $pais,
                       L.t("p. ej. México", "e.g. United States"))
                campoF(L.t("Código postal (opcional)", "ZIP code (optional)"), $cp,
                       L.t("p. ej. 64000", "e.g. 07102"))
            } header: {
                Text(L.t("Información de la iglesia", "Church information")).textCase(nil)
            }
            .listRowBackground(Color(.secondarySystemGroupedBackground))

            Section {
                campoF(L.t("EIN / identificación fiscal", "EIN / tax ID"), $ein,
                       L.t("p. ej. 12-3456789", "e.g. 12-3456789"))
                HStack {
                    Text(L.t("Moneda", "Currency")).font(.subheadline).foregroundStyle(.secondary)
                    Spacer()
                    // Guardaba la etiqueta ("USD $") en el campo del código,
                    // así que lo que se salvaba no era una moneda. Ahora las
                    // opciones son el catálogo y lo que se guarda es el código.
                    Picker("", selection: $moneda) {
                        ForEach(Catalogos.monedas) { m in
                            Text("\(m.codigo) \(m.simbolo)").tag(m.codigo)
                        }
                    }.labelsHidden()
                }
                .disabled(candado.ultimo != nil)
                HStack {
                    Text(L.t("Saldo de apertura", "Opening balance"))
                        .font(.subheadline).foregroundStyle(.secondary)
                        .frame(maxWidth: 160, alignment: .leading)
                    TextField("0.00", text: $aperturaTexto)
                        .font(.subheadline).multilineTextAlignment(.trailing)
                        .keyboardType(.decimalPad)
                        // Al salir del campo: lo tecleado se convierte a
                        // centavos y se vuelve a escribir ya formateado, así
                        // que lo que queda en pantalla es exactamente lo que
                        // se guardó. Si no se entiende, se deja lo anterior en
                        // vez de guardar cero — un cero silencioso en una cifra
                        // de dinero es peor que no aceptar el texto.
                        .onSubmit { fijarApertura() }
                        .foregroundStyle(candado.ultimo == nil ? .primary : .secondary)
                }
                .disabled(candado.ultimo != nil)
            } header: {
                Text(L.t("Fiscal y contable", "Fiscal & accounting")).textCase(nil)
            } footer: {
                // Se dice para qué NO sirve todavía. "Saldo en caja" en Tamio
                // es el efectivo sin depositar, y el saldo de apertura no es
                // efectivo de ofrenda esperando ir al banco: entra en el
                // acumulado del estado financiero, que aún no existe.
                Text(L.t("La identificación fiscal es opcional y solo se imprime si está llena. El saldo de apertura es el dinero que la tesorería ya tenía antes del primer movimiento registrado; se guarda y se sincroniza, y entrará en el acumulado del estado financiero. No se suma al saldo en caja, que es el efectivo todavía sin depositar.",
                         "The tax ID is optional and only prints if filled. Opening balance is money the treasury already had before the first recorded transaction; it's saved and synced, and will feed the cumulative financial statement. It is not added to cash on hand, which is money not yet deposited."))
            }
            .listRowBackground(Color(.secondarySystemGroupedBackground))
            if candado.ultimo != nil { Section { FranjaApertura().filaSuelta() } }
        }
        .listStyle(.insetGrouped)
        .scrollEdgeEffectStyle(.soft, for: .all)
        .navigationTitle(L.t("Iglesia", "Church"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { aperturaTexto = apertura == 0 ? "" : Money.fmt(apertura) }
        .onDisappear { fijarApertura() }
    }

    private func fijarApertura() {
        guard candado.ultimo == nil else { return }
        let limpio = aperturaTexto.trimmingCharacters(in: .whitespaces)
        if limpio.isEmpty {
            apertura = 0
        } else if let centavos = Money.desdeTexto(limpio) {
            apertura = centavos
        }
        aperturaTexto = apertura == 0 ? "" : Money.fmt(apertura)
    }

    private func campoF(_ label: String, _ bind: Binding<String>, _ hint: String) -> some View {
        HStack {
            Text(label).font(.subheadline).foregroundStyle(.secondary).frame(maxWidth: 160, alignment: .leading)
            TextField(hint, text: bind).font(.subheadline).multilineTextAlignment(.trailing)
        }
    }
}

// MARK: - Institución

private struct AjustesInstitucionView: View {
    @State private var verMembrete = false
    let nombreIglesia: String
    @Binding var dir: String
    @Binding var estado2: String
    @Binding var tel: String
    @Binding var correo: String
    @Binding var pie: String
    @Binding var sec: String
    @Binding var cargo: String

    var body: some View {
        List {
            Section {
                Text(nombreIglesia.isEmpty
                     ? ConfiguracionIglesiaViewModel.compartido.config.nombre
                     : nombreIglesia)
                    .font(.subheadline).foregroundStyle(.secondary)
            } footer: {
                Text(L.t("Así se ve el membrete de los PDF con lo que hay escrito abajo.",
                         "This is how the PDF letterhead looks with the data below."))
            }
            .listRowBackground(Color(.secondarySystemGroupedBackground))

            Section {
                campoF(L.t("Dirección de la iglesia", "Church address"), $dir,
                       L.t("p. ej. Av. Constitución 1420", "e.g. 1420 Main St."))
                campoF(L.t("Estado / provincia", "State / province"), $estado2,
                       L.t("p. ej. Nuevo León", "e.g. New Jersey"))
                campoF(L.t("Teléfono", "Phone"), $tel,
                       L.t("p. ej. 81 8340 1122", "e.g. 555-123-4567"))
                campoF(L.t("Correo institucional", "Institutional email"), $correo,
                       L.t("p. ej. contacto@iglesia.org", "e.g. info@church.org"))
                campoF(L.t("Pie institucional (opcional)", "Footer (optional)"), $pie,
                       L.t("p. ej. lema o registro legal", "e.g. motto or legal reg."))
                campoF(L.t("Nombre de la secretaria", "Secretary name"), $sec,
                       L.t("p. ej. Lucía Márquez", "e.g. Jane Smith"))
                campoF(L.t("Cargo", "Title"), $cargo,
                       L.t("p. ej. Secretaria de actas", "e.g. Recording secretary"))
            } header: {
                Text(L.t("Datos del membrete", "Letterhead data")).textCase(nil)
            } footer: {
                Text(L.t("Lo que dejes vacío no se imprime; el membrete se ajusta sin dejar renglones en blanco.",
                         "Empty fields are not printed; the letterhead adjusts without blank lines."))
            }
            .listRowBackground(Color(.secondarySystemGroupedBackground))

            Section {
                // Ya existe el visor: es el mismo `DocumentoPDFSheet` de las
                // cartas y las actas, y la hoja se arma con las piezas con las
                // que se arman los documentos de verdad.
                Button { verMembrete = true } label: {
                    HStack {
                        Text(L.t("Ver cómo queda el membrete", "See how the letterhead looks"))
                            .font(.subheadline).foregroundStyle(Paleta.brand)
                        Spacer()
                        Image(systemName: "doc.text").font(.subheadline).foregroundStyle(Paleta.brand)
                    }
                }
                .buttonStyle(.plain)
            } footer: {
                Text(L.t("Es el encabezado y el pie que llevan las cartas, las actas y los reportes, con lo que hay escrito aquí.",
                         "It's the header and footer used by letters, minutes, and reports, with what's written here."))
            }
            .listRowBackground(Color(.secondarySystemGroupedBackground))
        }
        .listStyle(.insetGrouped)
        .scrollEdgeEffectStyle(.soft, for: .all)
        .navigationTitle(L.t("Institución", "Institution"))
        .sheet(isPresented: $verMembrete) {
            DocumentoPDFSheet(titulo: L.t("Membrete", "Letterhead"),
                              nombreArchivo: "Membrete") {
                MembreteHojaPDF()
            }
        }
        .navigationBarTitleDisplayMode(.inline)
    }

    private func campoF(_ label: String, _ bind: Binding<String>, _ hint: String) -> some View {
        HStack {
            Text(label).font(.subheadline).foregroundStyle(.secondary).frame(maxWidth: 150, alignment: .leading)
            TextField(hint, text: bind).font(.subheadline).multilineTextAlignment(.trailing)
        }
    }
}

// MARK: - Tesorero y pastor

private struct AjustesTesorerosView: View {
    /// El ViewModel entero y no cinco `@Binding` sueltos: eran cinco
    /// argumentos que había que enchufar bien en la llamada, y al añadir el
    /// correo y el teléfono habrían sido nueve.
    @Bindable var cfg: ConfiguracionIglesiaViewModel
    @State private var firmas = FirmasLocales.compartidas
    @State private var firmando: FirmasLocales.Firmante?

    var body: some View {
        List {
            Section {
                campoF(L.t("Nombre del tesorero", "Treasurer name"),
                       $cfg.config.tesoreroNombre,
                       L.t("p. ej. Iván García", "e.g. John Miller"))
                pickerF(L.t("Cargo", "Title"),
                        cargoB($cfg.config.tesoreroCargo, .tesorero),
                        Catalogos.Cargos.tesoreria)
                // Correo y teléfono son NUEVOS aquí: el iPad los enseñaba
                // desde el principio —como texto fijo, sin dónde guardarlos— y
                // el teléfono no los tenía en absoluto.
                correoF($cfg.config.tesoreroCorreo)
                telefonoF($cfg.config.tesoreroTelefono)
                filaFirma(.tesorero)
            } header: {
                Text(L.t("Tesorería", "Treasury")).textCase(nil)
            } footer: {
                Text(L.t("La firma se imprime en los reportes de tesorería y en las constancias. El correo y el teléfono son los de la persona, no los de la iglesia: esos van en Institución.",
                         "The signature prints on treasury reports and contribution receipts. Email and phone belong to the person, not the church: those go in Institution."))
            }
            .listRowBackground(Color(.secondarySystemGroupedBackground))

            Section {
                campoF(L.t("Nombre del pastor", "Pastor name"),
                       $cfg.config.pastorNombre,
                       L.t("p. ej. Samuel Ríos", "e.g. David Brooks"))
                pickerF(L.t("Cargo", "Title"),
                        cargoB($cfg.config.pastorCargo, .pastor),
                        Catalogos.Cargos.pastoral)
                correoF($cfg.config.pastorCorreo)
                telefonoF($cfg.config.pastorTelefono)
                filaFirma(.pastor)
            } header: {
                Text(L.t("Pastor", "Pastor")).textCase(nil)
            } footer: {
                Text(L.t("Firma las cartas de traslado, las constancias de miembro y las actas.",
                         "Signs transfer letters, membership certificates, and meeting minutes."))
            }
            .listRowBackground(Color(.secondarySystemGroupedBackground))

            Section {
                Toggle(isOn: $cfg.config.imprimirFirmas) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L.t("Imprimir firmas en los PDF", "Print signatures on PDFs")).font(.subheadline)
                        // Decía que apagado salen "con la línea en blanco". Es
                        // al revés: apagado, el bloque de firmas desaparece
                        // ENTERO —ni línea, ni nombre, ni cargo—.
                        Text(L.t("Apagado, el bloque de firmas no se imprime: ni la línea, ni el nombre, ni el cargo.",
                                 "When off, the signature block isn't printed at all: no line, no name, no title."))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .tint(Paleta.brand)
            }
            .listRowBackground(Color(.secondarySystemGroupedBackground))
        }
        .listStyle(.insetGrouped)
        .scrollEdgeEffectStyle(.soft, for: .all)
        .navigationTitle(L.t("Tesorero y pastor", "Treasurer & pastor"))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $firmando) { HojaFirma(firmante: $0) }
    }

    /// La fila de firma: enseña la que hay, o invita a hacerla.
    private func filaFirma(_ f: FirmasLocales.Firmante) -> some View {
        HStack {
            Text(L.t("Firma", "Signature")).font(.subheadline)
            Spacer()
            if let imagen = firmas.imagen(f) {
                // La firma de verdad y no un "Guardada": lo que hay que poder
                // comprobar de un vistazo es que es la suya y que no salió
                // torcida, no que exista un archivo.
                Image(uiImage: imagen)
                    .resizable().scaledToFit()
                    .frame(maxWidth: 120, maxHeight: 34)
                    .accessibilityLabel(f.titulo)
            } else {
                Text(L.t("Sin firma", "No signature"))
                    .font(.subheadline).foregroundStyle(.tertiary)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { firmando = f }
        .swipeActions(edge: .trailing) {
            if firmas.tiene(f) {
                Button(role: .destructive) { firmas.borrar(f) } label: {
                    Label(L.t("Quitar", "Remove"), systemImage: "trash")
                }
            }
        }
    }

    private func campoF(_ label: String, _ bind: Binding<String>, _ hint: String) -> some View {
        HStack {
            Text(label).font(.subheadline).foregroundStyle(.secondary).frame(maxWidth: 160, alignment: .leading)
            TextField(hint, text: bind).font(.subheadline).multilineTextAlignment(.trailing)
        }
    }

    /// Un correo se teclea en minúsculas y sin que nadie lo autocorrija: sin
    /// esto el teclado escribe "Correo@" y el corrector cambia el dominio.
    private func correoF(_ bind: Binding<String>) -> some View {
        campoF(L.t("Correo (opcional)", "Email (optional)"), bind,
               L.t("correo@ejemplo.com", "name@example.com"))
            .textContentType(.emailAddress)
            .keyboardType(.emailAddress)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
    }

    private func telefonoF(_ bind: Binding<String>) -> some View {
        campoF(L.t("Teléfono (opcional)", "Phone (optional)"), bind,
               L.t("Número de teléfono", "Phone number"))
            .textContentType(.telephoneNumber)
            .keyboardType(.phonePad)
    }

    /// **Enseña la omisión traducida, pero no la escribe.** El Picker
    /// necesita un valor entre sus opciones o sale en blanco; guardarlo al
    /// pasar por la pantalla es justo lo que hacía que iOS pisara la
    /// traducción del web. Solo se escribe si alguien ELIGE.
    private func cargoB(_ b: Binding<String>, _ p: Catalogos.Cargos.Puesto) -> Binding<String> {
        Binding(get: { Catalogos.Cargos.cargo(b.wrappedValue, o: p) },
                set: { b.wrappedValue = $0 })
    }

    private func pickerF(_ label: String, _ bind: Binding<String>, _ opts: [String]) -> some View {
        HStack {
            Text(label).font(.subheadline).foregroundStyle(.secondary)
            Spacer()
            // `conValorVigente`: un cargo guardado en el otro idioma no está
            // entre las opciones y el Picker saldría en blanco, que es el
            // mismo fallo que Catalogos documenta para las categorías.
            Picker("", selection: bind) {
                ForEach(Catalogos.conValorVigente(opts, bind.wrappedValue), id: \.self) { Text($0) }
            }
            .labelsHidden()
        }
    }
}

// MARK: - Acceso y áreas

private struct AjustesAccesoView: View {
    /// Singleton observable: leer sus propiedades dentro de `body` basta para
    /// que la pantalla se refresque cuando la sincronización avanza.
    private let motor = MotorSincronizacion.compartido

    @State private var equipo: [EquipoIglesia.Persona] = []
    @State private var errorEquipo: String?

    @Binding var invEmail: String
    @Binding var invNom: String
    /// El rol de la invitación es un `Rol`, no una cadena.
    ///
    /// Era texto salido de `Catalogos.Cargos.roles`, que ofrece cuatro
    /// opciones —incluida "Pastor"— cuando la función de invitar solo acepta
    /// tres: tesorero, secretaria y administrador. Invitar a alguien como
    /// Pastor habría sido un error del servidor. Y como el catálogo devuelve la
    /// etiqueta TRADUCIDA, con la app en inglés se habría mandado "Treasurer",
    /// que tampoco es ninguno de los tres.
    @State private var invRol: SesionSupabase.Perfil.Rol = .tesorero
    @State private var invitando = false
    @State private var avisoInvitacion: String?
    @State private var invitacionOK = false

    /// Los permisos son de la iglesia y viven donde vive la iglesia. Eran dos
    /// `@State` de la pantalla: se movían, se veían moverse, y no salían de
    /// ahí — ni al servidor, ni al iPad, ni al arranque siguiente.
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?
    @State private var cfg = ConfiguracionIglesiaViewModel.compartido
    @State private var guardandoPermiso = false
    @State private var errorPermiso: String?
    @State private var comprando = false
    @State private var gestionando = false

    private var permisos: Permisos {
        Permisos(rol: sesion?.perfil.rol ?? .administrador, iglesia: cfg.config)
    }

    var body: some View {
        List {
            // **La lista sale del servidor, no de aquí.** Antes esta sección
            // enseñaba solo tu cuenta porque la única política de lectura de
            // `perfiles` era `auth.uid() = id`. Con
            // `leer_perfiles_de_mi_iglesia` aplicada, la misma consulta trae a
            // todo el equipo; sin aplicar, trae una fila. Por eso no hay dos
            // caminos en la app: hay uno que crece cuando el servidor lo
            // permite.
            Section {
                if equipo.isEmpty {
                    filaYo
                } else {
                    ForEach(equipo) { filaPersona($0) }
                }
            } header: {
                Text(L.t("Personas", "People")).textCase(nil)
            } footer: {
                if let errorEquipo {
                    Text(errorEquipo).foregroundStyle(Paleta.negativo)
                } else if equipo.count <= 1 {
                    // Una lista de uno bajo el título "Personas" se lee como un
                    // error. Decir por qué cuesta un renglón.
                    Text(L.t("Solo se ve tu cuenta. Si acabas de invitar a alguien, aparecerá aquí en cuanto entre por primera vez.",
                             "Only your account is visible. If you just invited someone, they'll show up here once they sign in for the first time."))
                } else {
                    Text(L.plural(equipo.count, es: "persona", esPlural: "personas",
                                  en: "person", enPlural: "people")
                         + L.t(" con acceso a esta iglesia.", " with access to this church."))
                }
            }
            .listRowBackground(Color(.secondarySystemGroupedBackground))

            Section {
                campoF(L.t("Correo electrónico", "Email"), $invEmail,
                       L.t("tesorero@iglesia.org", "treasurer@church.org"))
                campoF(L.t("Nombre", "Name"), $invNom, L.t("Opcional", "Optional"))
                HStack {
                    Text(L.t("Rol", "Role")).font(.subheadline).foregroundStyle(.secondary)
                    Spacer()
                    Picker("", selection: $invRol) {
                        ForEach([SesionSupabase.Perfil.Rol.tesorero, .secretaria, .administrador],
                                id: \.self) { Text(AjustesRol.corto($0)).tag($0) }
                    }
                    .labelsHidden()
                }
                Button { Task { await invitar() } } label: {
                    HStack {
                        Text(invitando
                             ? L.t("Enviando…", "Sending…")
                             : L.t("Enviar invitación", "Send invitation"))
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(puedeInvitar ? Paleta.brand : Color(.tertiaryLabel))
                        Spacer()
                        if invitando { ProgressView() }
                    }
                }
                .disabled(!puedeInvitar)
            } header: {
                Text(L.t("Invitar a alguien", "Invite someone")).textCase(nil)
            } footer: {
                if let avisoInvitacion {
                    Text(avisoInvitacion)
                        .foregroundStyle(invitacionOK ? Paleta.brand : Paleta.negativo)
                } else if !permisos.administraPermisos {
                    Text(L.t("Solo el administrador de la iglesia puede invitar.",
                             "Only the church administrator can invite people."))
                } else {
                    Text(rolExplicado)
                }
            }
            .listRowBackground(Color(.secondarySystemGroupedBackground))

            Section {
                valorF(L.t("Plan", "Plan"), cfg.config.planLegible)
                valorF(L.t("Suscripción", "Subscription"), cfg.config.suscripcionLegible)
                // **Se compra aquí** (12-nov, `SuscripcionApple`). Hasta
                // entonces la sección solo se consultaba: sin compra integrada,
                // la 3.1.3(f) no dejaba decir dónde se pagaba.
                if let boton = cfg.config.botonDelPlan(esAdmin: permisos.administraPermisos) {
                    Button(boton) {
                        if cfg.config.compraEnLaApp() == .gestionar { gestionando = true } else { comprando = true }
                    }
                    .foregroundStyle(Paleta.brand)
                }
            } header: {
                Text(L.t("Tu plan", "Your plan")).textCase(nil)
            } footer: {
                Text(cfg.config.notaDelPlan(esAdmin: permisos.administraPermisos))
            }
            .listRowBackground(Color(.secondarySystemGroupedBackground))

            Section {
                permisoF(L.t("Ver el padrón de Secretaría", "View Secretary roster"),
                         L.t("Abre Membresía: domicilios, bautismos y familias.",
                             "Opens Membership: addresses, baptisms, and families."),
                         valor: cfg.config.tesoreroVePadron) { nuevo in
                    await cfg.fijarPermisos(vePadron: nuevo,
                                            puedeEliminar: cfg.config.tesoreroPuedeEliminar)
                }

                permisoF(L.t("Eliminar movimientos", "Delete transactions"),
                         L.t("Apagado, el botón Eliminar desaparece de Ingresos y Gastos.",
                             "When off, the Delete button disappears from Income and Expenses."),
                         valor: cfg.config.tesoreroPuedeEliminar) { nuevo in
                    await cfg.fijarPermisos(vePadron: cfg.config.tesoreroVePadron,
                                            puedeEliminar: nuevo)
                }
            } header: {
                Text(L.t("Permisos del rol Tesorería", "Treasury role permissions")).textCase(nil)
            } footer: {
                if let errorPermiso {
                    Text(errorPermiso).foregroundStyle(Paleta.negativo)
                } else if permisos.administraPermisos {
                    Text(L.t("Son de la iglesia, no de la persona: valen para quien ocupe el puesto. Los guarda el servidor.",
                             "These are church-level settings, not per-person. Stored on the server."))
                } else {
                    // El RPC solo acepta al administrador. Decirlo aquí evita
                    // que alguien mueva un interruptor y vea cómo se vuelve.
                    Text(L.t("Solo el administrador de la iglesia puede cambiarlos.",
                             "Only the church administrator can change these."))
                }
            }
            .listRowBackground(Color(.secondarySystemGroupedBackground))
        }
        .listStyle(.insetGrouped)
        .scrollEdgeEffectStyle(.soft, for: .all)
        .navigationTitle(L.t("Acceso y áreas", "Access & areas"))
        .navigationBarTitleDisplayMode(.inline)
        // **En la List, no en la Section del plan**: colgada de la Section,
        // «Suscribirse…» no abría nada (visto en el simulador el 15-nov).
        .sheet(isPresented: $comprando) { HojaSuscripcion(config: cfg.config) }
        .manageSubscriptionsSheet(isPresented: $gestionando)
        // El contador solo se recalculaba al terminar una sincronización, así
        // que al abrir Ajustes después de capturar sin señal decía cero.
        .task { await motor.recontarPendientes() }
        .task { await cargarEquipo() }
    }

    private func campoF(_ label: String, _ bind: Binding<String>, _ hint: String) -> some View {
        HStack {
            Text(label).font(.subheadline).foregroundStyle(.secondary).frame(maxWidth: 130, alignment: .leading)
            TextField(hint, text: bind).font(.subheadline).multilineTextAlignment(.trailing)
        }
    }

    /// Tu propia cuenta, dibujada desde la sesión. Es el RESPALDO: se usa
    /// mientras la lista del servidor no ha llegado —o si no llega—, para que
    /// la sección nunca aparezca vacía.
    private var filaYo: some View {
        let p = sesion?.perfil ?? SesionSupabase.Perfil()
        return HStack(spacing: 12) {
            Text(p.iniciales)
                .font(.caption.weight(.bold)).foregroundStyle(Paleta.sobreRelleno)
                .frame(width: 30, height: 30)
                .background(Paleta.brand, in: Circle())
            VStack(alignment: .leading, spacing: 1) {
                Text(p.nombre.isEmpty ? L.t("Tu cuenta", "Your account") : p.nombre)
                    .font(.subheadline)
                Text(AjustesRol.corto(p.rol)).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(L.t("Tú", "You")).font(.caption).foregroundStyle(.tertiary)
        }
        .padding(.vertical, 2)
    }

    /// Igual que `filaYo`, pero para los demás: mismo círculo, mismo rol
    /// debajo. A ti se te marca con "Tú" para no buscarte en la lista.
    private func filaPersona(_ p: EquipoIglesia.Persona) -> some View {
        let soyYo = p.id == sesion?.perfil.id
        return HStack(spacing: 12) {
            Text(p.iniciales)
                .font(.caption.weight(.bold)).foregroundStyle(Paleta.sobreRelleno)
                .frame(width: 30, height: 30)
                .background(soyYo ? Paleta.brand : Color.secondary, in: Circle())
            VStack(alignment: .leading, spacing: 1) {
                Text(p.nombre.isEmpty ? L.t("Sin nombre", "No name") : p.nombre)
                    .font(.subheadline)
                    .foregroundStyle(p.nombre.isEmpty ? .secondary : .primary)
                Text(AjustesRol.corto(p.rol)).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if soyYo {
                Text(L.t("Tú", "You")).font(.caption).foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 2)
    }

    /// Se recarga también después de invitar: quien acaba de aceptar tiene que
    /// aparecer sin salir de la pantalla.
    private func cargarEquipo() async {
        do {
            equipo = try await EquipoIglesia.cargar()
            errorEquipo = nil
        } catch {
            // No se vacía lo que ya había: media pantalla con datos viejos es
            // mejor que una lista que desaparece al perder la red un segundo.
            errorEquipo = error.localizedDescription
        }
    }

    private var puedeInvitar: Bool {
        permisos.administraPermisos && !invitando
            && invEmail.trimmingCharacters(in: .whitespaces).contains("@")
    }

    /// Qué verá quien reciba la invitación, según el rol elegido. Decía siempre
    /// "Verá Tesorería" aunque se estuviera invitando a Secretaría.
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

    private func invitar() async {
        invitando = true
        avisoInvitacion = nil
        do {
            let r = try await Invitaciones.invitar(correo: invEmail, nombre: invNom, rol: invRol)
            invitacionOK = true
            avisoInvitacion = r.mensaje
            // Los campos se vacían solo si salió bien: si falló, quien lo
            // escribió no tiene por qué volver a teclearlo.
            invEmail = ""
            invNom = ""
            // Si ya tenía cuenta, se unió en este momento y debe salir en la
            // lista de arriba sin salir de la pantalla.
            await cargarEquipo()
        } catch {
            invitacionOK = false
            avisoInvitacion = error.localizedDescription
        }
        invitando = false
    }

    /// Un permiso. **El interruptor no es la fuente**: enseña lo que hay
    /// guardado, y el cambio se pide al servidor. Mientras el servidor decide,
    /// el interruptor no se mueve; si lo rechaza, tampoco. Un permiso que se
    /// pinta encendido y luego se cae solo es peor que uno lento.
    private func permisoF(_ titulo: String, _ nota: String, valor: Bool,
                          cambiar: @escaping (Bool) async -> String?) -> some View {
        Toggle(isOn: Binding(get: { valor }, set: { nuevo in
            guardandoPermiso = true
            errorPermiso = nil
            Task {
                errorPermiso = await cambiar(nuevo)
                guardandoPermiso = false
            }
        })) {
            VStack(alignment: .leading, spacing: 2) {
                Text(titulo).font(.subheadline)
                Text(nota).font(.caption).foregroundStyle(.secondary)
            }
        }
        .tint(Paleta.brand)
        .disabled(guardandoPermiso || !permisos.administraPermisos)
    }
}

// MARK: - Categorías

/// **Las categorías de la iglesia, no una lista escrita en la vista.**
///
/// Era un array literal de quince filas con el número de movimientos puesto a
/// mano —"Diezmo: 9", "Ofrenda: 4"— que no salía de ningún sitio: ni coincidía
/// con lo que había capturado la iglesia, ni con la lista del iPad, ni con el
/// catálogo que de verdad ofrecen los formularios de alta. Y el "+" de abajo
/// tenía un `onTapGesture { }` vacío, así que crear una categoría no era ni
/// siquiera posible.
///
/// Ahora las integradas salen de `Catalogos`, las propias de la tabla que ya
/// existía en Supabase, y la cuenta se calcula sobre los movimientos.
/// **Ajustes › Iglesia › Fondos en el iPhone (F1 · F2).** La lista; tocar un
/// fondo empuja su ficha, y «+» la abre en hoja para crear uno.
private struct AjustesFondosView: View {
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?
    @State private var vm = FondosViewModel.compartido
    @State private var creando = false
    @State private var abierto: Fondo?

    private var puedeEscribir: Bool { Permisos.vigentes(sesion).escribe }

    var body: some View {
        ListaFondosIOS(puedeEscribir: puedeEscribir, alElegir: { abierto = $0 }, alCrear: { creando = true })
            .navigationTitle(L.t("Fondos", "Funds"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // Vacío, el botón está en el centro (F1, «Vacío»).
                if puedeEscribir && !vm.fondos.isEmpty {
                    ToolbarItem(placement: .primaryAction) {
                        Button { creando = true } label: { Image(systemName: "plus") }
                            .accessibilityLabel(L.t("Nuevo fondo", "New fund"))
                    }
                }
            }
            .navigationDestination(item: $abierto) { f in
                FichaFondoIOS(original: f, puedeEscribir: puedeEscribir) { abierto = nil }
            }
            .sheet(isPresented: $creando) {
                NavigationStack {
                    FichaFondoIOS(original: nil, puedeEscribir: puedeEscribir) { creando = false }
                }
            }
    }
}

private struct AjustesCategoriasView: View {
    @State private var vm = CategoriasViewModel.compartido
    @State private var tipo: TipoMovimiento = .ingreso
    @State private var creando = false
    @State private var nombreNuevo = ""
    @State private var renombrando: CategoriaCustom?
    @State private var nombreEditado = ""

    private var filas: [CategoriasViewModel.FilaCategoria] { vm.filas(tipo) }

    /// **Dos cápsulas de cristal, no un `Picker(.segmented)`.** Lo pidió Iván
    /// rodeándolo en una captura, igual que el de Agenda en su día.
    ///
    /// El `Picker` no se envuelve en `.glassEffect`: su fondo es opaco y taparía
    /// el cristal —la misma razón por la que las bandas de `.regularMaterial`
    /// había que quitarlas y no esconderlas—. Van cápsulas en un
    /// `GlassEffectContainer`, que además se funden entre sí al estar cerca.
    ///
    /// Y **no contradice al segmentado de Ingresos**, que se queda `Picker` a
    /// propósito: aquel vive en el `toolbar` y el sistema ya le pone su cápsula
    /// —glass dentro de glass, que es lo que Apple desaconseja—. Este vive en el
    /// cuerpo de la lista, donde no hay ninguna.
    private var selectorTipo: some View {
        GlassEffectContainer(spacing: Esp.hueco) {
            HStack(spacing: Esp.hueco) {
                chipTipo(.ingreso, L.t("Ingresos", "Income"))
                chipTipo(.gasto,   L.t("Gastos", "Expenses"))
            }
        }
    }

    /// La elegida va `.glassProminent` y teñida: en un control de "elige uno" el
    /// relleno es lo único que dice cuál está activa, y sin él dos cápsulas
    /// iguales se leen como dos acciones. `isSelected` lo dice para quien no ve
    /// el relleno.
    /// Dos ramas y no un `buttonStyle` calculado: los estilos de botón no se
    /// pueden borrar de tipo en SwiftUI, así que no hay forma de elegir entre
    /// `.glassProminent` y `.glass` en una sola expresión. Es la misma forma que
    /// tiene `chipVista` en Agenda.
    @ViewBuilder
    private func chipTipo(_ valor: TipoMovimiento, _ nombre: String) -> some View {
        let activa = tipo == valor
        if activa {
            Button { tipo = valor } label: { etiquetaTipo(nombre, activa: true) }
                .buttonStyle(.glassProminent)
                .tint(Paleta.brand)
                .accessibilityAddTraits(.isSelected)
        } else {
            Button { tipo = valor } label: { etiquetaTipo(nombre, activa: false) }
                // **El tinte a `.primary` en la NO elegida.** `.glass` hereda el
                // del TabView, así que las dos salían en verde y las dos se
                // leían activas. Se hace con `.tint` y NO con `.foregroundStyle`
                // en la etiqueta: probado en Agenda, el estilo de botón pinta
                // por encima.
                .buttonStyle(.glass)
                .tint(Color.primary)
        }
    }

    private func etiquetaTipo(_ nombre: String, activa: Bool) -> some View {
        Text(nombre)
            .font(.subheadline.weight(activa ? .semibold : .regular))
            // No se parte: en AX1 "Expenses" salía a dos renglones dentro de la
            // cápsula y el control crecía. Misma regla que Agenda.
            .lineLimit(1).minimumScaleFactor(0.75)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 5)
    }


    var body: some View {
        List {
            Section {
                selectorTipo
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
            }

            Section {
                ForEach(filas) { f in
                    fila(f)
                }
                Button { nombreNuevo = ""; creando = true } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "plus.circle.fill").foregroundStyle(Paleta.brand)
                        Text(tipo == .ingreso
                             ? L.t("Nueva categoría de ingreso", "New income category")
                             : L.t("Nueva categoría de egreso", "New expense category"))
                            .font(.subheadline).foregroundStyle(Paleta.brand)
                    }
                }
                .buttonStyle(.plain)
            } header: {
                Text(tipo == .ingreso ? L.t("Ingresos", "Income") : L.t("Gastos", "Expenses"))
                    .textCase(nil)
            } footer: {
                Text(L.t("Las categorías integradas no se pueden eliminar. Las personalizadas aparecen en formularios, filtros y reportes igual que las demás; al borrar una, los movimientos que ya la usan la conservan.",
                         "Built-in categories cannot be deleted. Custom ones appear in forms, filters, and reports just like the built-ins; deleting one keeps it on transactions that already use it."))
            }
            .listRowBackground(Color(.secondarySystemGroupedBackground))
        }
        .listStyle(.insetGrouped)
        .scrollEdgeEffectStyle(.soft, for: .all)
        .navigationTitle(L.t("Categorías", "Categories"))
        .navigationBarTitleDisplayMode(.inline)
        .task { await vm.cargar() }
        .alert(L.t("Nueva categoría", "New category"), isPresented: $creando) {
            TextField(L.t("Nombre", "Name"), text: $nombreNuevo)
            Button(L.t("Crear", "Create")) {
                Task { await vm.crear(nombre: nombreNuevo, tipo: tipo) }
            }
            .disabled(nombreNuevo.trimmingCharacters(in: .whitespaces).isEmpty)
            Button(L.t("Cancelar", "Cancel"), role: .cancel) { }
        } message: {
            Text(avisoNombre(nombreNuevo)
                 ?? L.t("Saldrá en los formularios de alta, en los filtros y en los reportes.",
                        "It will appear in entry forms, filters, and reports."))
        }
        .alert(L.t("Cambiar el nombre", "Rename"),
               isPresented: Binding(get: { renombrando != nil },
                                    set: { if !$0 { renombrando = nil } })) {
            TextField(L.t("Nombre", "Name"), text: $nombreEditado)
            Button(L.t("Guardar", "Save")) {
                if let c = renombrando {
                    Task { await vm.renombrar(c, a: nombreEditado) }
                }
            }
            Button(L.t("Cancelar", "Cancel"), role: .cancel) { }
        } message: {
            // Renombrar NO reescribe los movimientos ya capturados: guardan la
            // etiqueta, no un puntero. Decirlo aquí evita que alguien crea que
            // corrige una errata en toda la contabilidad.
            Text(L.t("Los movimientos ya capturados conservan el nombre anterior.",
                     "Transactions already recorded keep the previous name."))
        }
    }

    @ViewBuilder
    private func fila(_ f: CategoriasViewModel.FilaCategoria) -> some View {
        HStack(spacing: 12) {
            // El punto de una integrada es el MISMO que se ve en Ingresos y
            // Gastos, o sea gris para casi todas: la ley de color de Paleta no
            // reparte acentos entre veintitrés categorías. Antes esta lista
            // pintaba un arcoíris propio que no se correspondía con nada de lo
            // que la app enseña en ninguna otra pantalla.
            Circle()
                .fill(f.deFabrica
                      ? Paleta.categoria(f.clave, nombre: f.nombre)
                      : (Color(hexTexto: f.colorHex ?? "") ?? Paleta.pizarra))
                .frame(width: 12, height: 12)
                .opacity(f.huerfana ? 0.35 : 1)
            VStack(alignment: .leading, spacing: 1) {
                Text(f.nombre).font(.subheadline)
                if f.huerfana {
                    Text(L.t("Ya no está en el catálogo", "No longer in the catalog"))
                        .font(.caption2).foregroundStyle(.tertiary)
                }
            }
            Spacer()
            Text(f.movimientos == 1
                 ? L.t("1 movimiento", "1 transaction")
                 : L.t("\(f.movimientos) movimientos", "\(f.movimientos) transactions"))
                .font(.caption).foregroundStyle(.secondary)
        }
        .contentShape(Rectangle())
        .swipeActions(edge: .trailing) {
            if let c = f.custom {
                Button(role: .destructive) {
                    Task { await vm.eliminar(c) }
                } label: {
                    Label(L.t("Eliminar", "Delete"), systemImage: "trash")
                }
                Button {
                    nombreEditado = c.nombre
                    renombrando = c
                } label: {
                    Label(L.t("Renombrar", "Rename"), systemImage: "pencil")
                }
                .tint(Paleta.brand)
            }
        }
    }

    /// Lo que impide crearla, si algo lo impide. Sale en el propio diálogo en
    /// vez de dejar que el botón "Crear" no haga nada, que es lo que pasaba
    /// antes con cualquier nombre repetido.
    private func avisoNombre(_ nombre: String) -> String? {
        let limpio = nombre.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !limpio.isEmpty else { return nil }
        return vm.existe(limpio, tipo: tipo)
            ? L.t("Ya hay una categoría con ese nombre.", "A category with that name already exists.")
            : nil
    }
}

// MARK: - Preferencias

/// **Preferencias que se aplican de verdad y sobreviven al cierre.**
///
/// Eran seis `@State` de esta pantalla: se movían, se veían moverse, y no
/// pasaba nada. El tema no cambiaba el tema, el idioma no cambiaba el idioma, y
/// al volver a abrir Ajustes todo estaba como al principio.
///
/// Quedan tres. El **color de acento** se va porque contradice la ley de color
/// de `Paleta` —el verde solo en lo seleccionado y en las cifras—, y los
/// **sonidos** porque no existe ninguno: un interruptor y tres "juegos de
/// sonidos" con nombres inventados prometían algo que no está en el código.
private struct AjustesPreferenciasView: View {
    @State private var prefs = PreferenciasApp.compartidas

    var body: some View {
        List {
            Section {
                ForEach(PreferenciasApp.Tema.allCases, id: \.self) { t in
                    HStack {
                        Text(t.etiqueta).font(.subheadline)
                        Spacer()
                        if prefs.tema == t {
                            Image(systemName: "checkmark")
                                .foregroundStyle(Paleta.brand).fontWeight(.semibold)
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { prefs.tema = t }
                }
            } header: {
                Text(L.t("Apariencia", "Appearance")).textCase(nil)
            } footer: {
                Text(L.t("\"Automático\" sigue el modo del sistema.",
                         "\"Automatic\" follows the system mode."))
            }
            .listRowBackground(Color(.secondarySystemGroupedBackground))

            Section {
                HStack {
                    Text(L.t("Idioma", "Language")).font(.subheadline).foregroundStyle(.secondary)
                    Spacer()
                    Picker("", selection: $prefs.idioma) {
                        ForEach(PreferenciasApp.Idioma.allCases, id: \.self) {
                            Text($0.etiqueta).tag($0)
                        }
                    }.labelsHidden()
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text(L.t("Tamaño de texto", "Text size")).font(.subheadline).foregroundStyle(.secondary)
                    HStack(spacing: 4) {
                        ForEach(PreferenciasApp.Tamano.allCases, id: \.self) { t in
                            Button { prefs.tamano = t } label: {
                                let act = prefs.tamano == t
                                Text(t.etiqueta)
                                    .font(.caption2.weight(act ? .semibold : .regular))
                                    .foregroundStyle(act ? .white : .primary)
                                    .padding(.horizontal, Esp.hueco).padding(.vertical, 5)
                                    .background(act ? Paleta.brand : Color(.tertiarySystemFill),
                                                in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    // El tamaño de las píldoras NO sigue a la preferencia: si
                    // lo hiciera, elegir "Muy grande" desbordaría la fila justo
                    // en el control que sirve para volver atrás.
                    .dynamicTypeSize(.medium)
                }
                .padding(.vertical, 4)
            } header: {
                Text(L.t("Idioma y texto", "Language & text")).textCase(nil)
            } footer: {
                Text(L.t("\"Automático\" usa el idioma del sistema operativo. \"Normal\" respeta el tamaño de letra que tengas puesto en los ajustes del teléfono; los demás lo sustituyen.",
                         "\"Automatic\" uses the operating system language. \"Normal\" respects the text size set on your device; the others override it."))
            }
            .listRowBackground(Color(.secondarySystemGroupedBackground))
        }
        .listStyle(.insetGrouped)
        .scrollEdgeEffectStyle(.soft, for: .all)
        .navigationTitle(L.t("Preferencias", "Preferences"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Zona de riesgo

/// **La zona de riesgo, con el respaldo funcionando.**
///
/// "Respaldar ahora" estaba apagado y "Último respaldo" decía "Ninguno" para
/// siempre, los dos justo debajo de un texto que asegura que un respaldo es lo
/// único que puede devolver lo que se pierda.
/// Una fila de "etiqueta a la izquierda, valor a la derecha".
///
/// A ámbito de archivo y no dentro de una vista porque la usan DOS desde que la
/// sincronización se mudó a la Zona de riesgo. Duplicarla era la otra salida, y
/// dos filas que tienen que verse iguales no pueden estar escritas dos veces.
private func valorF(_ label: String, _ val: String) -> some View {
    HStack {
        Text(label).font(.subheadline)
        Spacer()
        Text(val).font(.subheadline).foregroundStyle(.secondary)
    }
}

private struct AjustesZonaView: View {
    @State private var confirmarBorrar = false
    @State private var confirmarReinicio = false
    @State private var confirmarPurgar = false
    @State private var protegerRespaldo = false
    @State private var contrasenaRespaldo = ""
    /// El paquete elegido que pide contraseña, y la que se va escribiendo.
    @State private var paqueteProtegido: URL?
    @State private var contrasenaAbrir = ""
    /// Se recuerda mientras dura la restauración: se pide al elegir el archivo
    /// y hace falta otra vez al restaurarlo de verdad.
    @State private var contrasenaEnUso: String?
    @State private var trabajando = false
    @State private var eligiendoRespaldo = false
    /// Lo que trae el paquete elegido, leído SIN tocar nada. La confirmación no
    /// puede ser un "¿seguro?" genérico: hay que poder ver que el archivo es de
    /// esta iglesia y no de otra, que es el fallo que la app web ya cometió.
    @State private var porRestaurar: (url: URL, manifiesto: Respaldo.Manifiesto)?
    @State private var hecho: String?
    @State private var paquete: URL?
    @State private var csvMovimientos: URL?
    @State private var csvAportantes: URL?
    @State private var error: String?
    /// Se lee al aparecer y se refresca al terminar: `Respaldo.ultimo` vive en
    /// `UserDefaults` y no es observable.
    @State private var ultimo = Respaldo.ultimoLegible
    @State private var estadoBase: Compactacion.Estado?
    private let motor = MotorSincronizacion.compartido
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?

    var body: some View {
        List {
            // **La sincronización va aquí y no en Acceso y áreas.** Estaba
            // entre los permisos y las invitaciones, que no tienen nada que ver:
            // lo que responde esta sección es "¿mis datos están en algún sitio
            // además de este teléfono?", que es exactamente la pregunta de los
            // respaldos, dos secciones más abajo.
            //
            // Va la PRIMERA, y no junto a los borrados, porque es lo único de
            // esta pantalla que se hace a diario y no rompe nada: quien viene a
            // mirar "Sin subir" no tiene por qué pasar por delante del reinicio
            // de fábrica para llegar.
            Section {
                valorF(L.t("Estado", "Status"), motor.estadoLegible)
                valorF(L.t("Sin subir", "Not uploaded"), motor.pendientesLegible)
                Button { Task { await motor.sincronizar(reintentarLoAtascado: true) } } label: {
                    Text(L.t("Sincronizar ahora", "Sync now")).font(.subheadline)
                        .foregroundStyle(motor.puedeSincronizar ? Paleta.brand : .secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .disabled(!motor.puedeSincronizar)
            } header: {
                Text(L.t("Sincronización", "Sync")).textCase(nil)
            } footer: {
                Text(L.t("Se sincroniza sola al abrir, al guardar y al reconectar. Aquí puedes forzarla a mano.",
                         "Syncs automatically on open, save, and reconnect. Tap to force a manual sync."))
            }
            .listRowBackground(Color(.secondarySystemGroupedBackground))

            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text(L.t("Antes de tocar nada", "Before touching anything"))
                        .font(.subheadline.weight(.semibold))
                    Text(avisoPrevio)
                        .font(.caption).foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
                // **La casilla, no un ajuste guardado.** Se decide en cada
                // respaldo porque depende de a dónde va: el que se guarda en el
                // Mac de casa no necesita contraseña y el que se manda por
                // correo sí.
                Toggle(isOn: $protegerRespaldo) {
                    Text(L.t("Proteger con contraseña", "Protect with a password"))
                        .font(.subheadline)
                }
                .tint(Paleta.brand)
                if protegerRespaldo {
                    SecureField(L.t("Contraseña", "Password"), text: $contrasenaRespaldo)
                        .font(.subheadline)
                        .textContentType(.newPassword)
                    Text(L.t("Sin ella no se puede abrir ese respaldo, ni tú. Apúntala donde no se pierda.",
                             "Without it nobody can open that backup, not even you. Write it down somewhere safe."))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Button {
                    Task { await respaldar() }
                } label: {
                    HStack {
                        Text(trabajando
                             ? L.t("Preparando…", "Preparing…")
                             : L.t("Respaldar ahora", "Backup now"))
                            .font(.subheadline).foregroundStyle(Paleta.brand)
                        Spacer()
                        if trabajando { ProgressView() }
                    }
                }
                .disabled(trabajando || (protegerRespaldo && contrasenaRespaldo.isEmpty))
            } footer: {
                if let error {
                    Text(error).foregroundStyle(Paleta.negativo)
                }
            }
            .listRowBackground(Color(.secondarySystemGroupedBackground))

            Section {
                HStack {
                    // "Preparado" y no "guardado": la app arma el paquete y lo
                    // ofrece, pero el sistema no le dice si quien compartió
                    // llegó a elegir dónde ponerlo o cerró la hoja.
                    Text(L.t("Último respaldo preparado", "Last backup prepared")).font(.subheadline)
                    Spacer()
                    Text(ultimo).font(.subheadline).foregroundStyle(.secondary)
                }
                Button { Task { await exportar(.movimientos) } } label: {
                    filaExportar(L.t("Exportar movimientos (CSV)", "Export transactions (CSV)"))
                }
                .disabled(trabajando)
                Button { Task { await exportar(.aportantes) } } label: {
                    filaExportar(L.t("Exportar aportantes (CSV)", "Export contributors (CSV)"))
                }
                .disabled(trabajando)
            } header: {
                Text(L.t("Respaldos", "Backups")).textCase(nil)
            } footer: {
                Text(L.t("El respaldo lleva la base entera y los recibos del banco, y se guarda donde tú elijas: Archivos, iCloud o cualquier app. Los CSV son para abrirlos en una hoja de cálculo.",
                         "The backup includes the whole database and bank receipts, and is saved wherever you choose: Files, iCloud, or any app. The CSVs are for opening in a spreadsheet."))
            }
            .listRowBackground(Color(.secondarySystemGroupedBackground))

            Section {
                VStack(alignment: .leading, spacing: 4) {
                    // **"Compactar base de datos" era el título de una acción
                    // que no existe.** Primero decía "La base ya está compacta"
                    // sin haber mirado; luego pasó a decir lo medido, pero el
                    // título seguía nombrando un botón que no hay. Esta fila
                    // INFORMA, así que se llama por lo que hace.
                    Text(L.t("Espacio en este aparato", "Storage on this device"))
                        .font(.subheadline.weight(.medium))
                    // **"Midiendo…" no puede quedarse puesto para siempre.**
                    // `Compactacion.medir()` devuelve `nil` en dos casos que no
                    // se parecen en nada: aún no ha terminado, o la base de este
                    // aparato no se pudo abrir y no hay nada que medir. Con la
                    // base caída esta fila se quedaba en "Midiendo…" indefinida,
                    // que es exactamente lo contrario de avisar.
                    if let caida = BaseLocal.caida {
                        // El detalle de la caída manda sobre la medida: con la
                        // base empezada de cero `medir()` sí devuelve algo, y
                        // "0 registros borrados" no es lo que hay que contar.
                        // Sin markdown: `L.t` devuelve un `String` y `Text` solo
                        // interpreta los asteriscos en un literal; puestos ahí
                        // salen tal cual en pantalla.
                        switch caida.que {
                        case .enMemoria:
                            Text(L.t("La base de datos de este aparato no se pudo abrir, así que nada de lo que captures aquí se está guardando. Cierra la app y vuelve a abrirla; si el aviso sigue, reinstálala y restaura tu último respaldo.",
                                     "This device's database couldn't be opened, so nothing you record here is being saved. Close the app and reopen it; if the warning persists, reinstall it and restore your latest backup."))
                                .font(.caption).foregroundStyle(Paleta.negativo)
                        case .seEmpezoDeCero(let apartadoEn):
                            Text(L.t("La base de datos de este aparato estaba dañada y se empezó una limpia. La app vuelve a guardar; lo que ya se había sincronizado baja solo, y lo que no, se recupera restaurando tu último respaldo.",
                                     "This device's database was damaged and a clean one was started. The app is saving again; anything already synced comes back on its own, and the rest is recovered by restoring your latest backup."))
                                .font(.caption).foregroundStyle(Paleta.aviso)
                            // **Dónde quedó la dañada.** No se borra: es lo único
                            // de lo que se podría rescatar algo, y quien sepa
                            // hacerlo necesita el nombre.
                            Text(L.t("La dañada se guardó como \(apartadoEn).",
                                     "The damaged one was kept as \(apartadoEn)."))
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                        // El error tal cual, para quien pueda hacer algo con él.
                        // No se traduce: es lo que dijo SQLite.
                        Text(caida.motivo)
                            .font(.caption2.monospaced()).foregroundStyle(.tertiary)
                            .textSelection(.enabled)
                    } else if let e = estadoBase {
                        Text(e.resumen).font(.caption).foregroundStyle(.secondary)
                    } else {
                        Text(L.t("Midiendo…", "Measuring…"))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)

                // El botón solo aparece cuando hay algo que quitar: uno que no
                // hace nada al tocarlo enseña que la pantalla no mira.
                if let e = estadoBase, e.filasPurgables > 0 {
                    Button { confirmarPurgar = true } label: {
                        HStack {
                            Text(L.t("Liberar espacio", "Free up space"))
                                .font(.subheadline).foregroundStyle(Paleta.brand)
                            Spacer()
                            if trabajando { ProgressView() }
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(trabajando)
                }

                // **Cómo está protegido el archivo**, preguntado al sistema.
                // Es una de las dos medidas que faltaban para decidir sobre el
                // cifrado local, y solo se puede tomar en un aparato de verdad.
                VStack(alignment: .leading, spacing: 4) {
                    Text(L.t("Protección del archivo", "File protection"))
                        .font(.subheadline.weight(.medium))
                    Text(Compactacion.proteccionLegible(estadoBase?.proteccion))
                        .font(.caption).foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            } header: {
                Text(L.t("Mantenimiento", "Maintenance")).textCase(nil)
            } footer: {
                // El pie prometía la compactación —"hasta que se compacta"— y
                // esa limpieza se descartó (7-sep-2026). Lo que queda es decir
                // qué pasa de verdad con lo borrado, que no es poco: explica la
                // cifra de arriba.
                Text(L.t("Lo que se borra queda marcado y sigue ocupando sitio: es lo que permite que la baja se propague a los demás aparatos. Al liberar espacio se va de verdad lo que lleve más de \(Compactacion.diasParaPurgar) días borrado y ya haya subido. Los apuntes del Registro nunca se tocan.",
                         "Deleted items stay marked and keep taking space: that's what lets the deletion propagate to other devices. Freeing space permanently removes what has been deleted for more than \(Compactacion.diasParaPurgar) days and has already been uploaded. Log entries are never touched."))
            }
            .listRowBackground(Color(.secondarySystemGroupedBackground))

            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L.t("Restaurar un respaldo", "Restore a backup")).font(.subheadline.weight(.medium))
                    Text(L.t("Reemplaza todo lo capturado después de la fecha del respaldo.",
                             "Replaces everything captured after the backup date."))
                        .font(.caption).foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
                Button {
                    eligiendoRespaldo = true
                } label: {
                    Text(L.t("Elegir un archivo…", "Choose a file…"))
                        .font(.subheadline).foregroundStyle(Paleta.brand)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                .disabled(trabajando)
            }
            .listRowBackground(Color(.secondarySystemGroupedBackground))

            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L.t("Borrar todos los registros", "Delete all records"))
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Paleta.negativo)
                    Text(L.t("Se van los movimientos, los miembros y las actividades. El borrado se propaga a los demás aparatos. La configuración se conserva.",
                             "Removes transactions, members, and activities. Deletion propagates to other devices. Configuration is preserved."))
                        .font(.caption).foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
                Button(role: .destructive) { confirmarBorrar = true } label: {
                    Text(L.t("Continuar…", "Continue…")).foregroundStyle(Paleta.negativo).font(.subheadline)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                .disabled(trabajando)
            }
            .listRowBackground(Color(.secondarySystemGroupedBackground))

            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L.t("Reinicio de fábrica", "Factory reset"))
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Paleta.negativo)
                    Text(L.t("Se va todo: registros y configuración. La app vuelve como recién instalada.",
                             "Erases everything: records and configuration. The app returns to its initial state."))
                        .font(.caption).foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
                Button(role: .destructive) { confirmarReinicio = true } label: {
                    Text(L.t("Continuar…", "Continue…")).foregroundStyle(Paleta.negativo).font(.subheadline)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                .disabled(trabajando)
            } footer: {
                VStack(alignment: .leading, spacing: 10) {
                    Text(L.t("Ninguna de las dos se puede deshacer. Haz un respaldo antes: es lo único que puede devolver lo que se vaya.",
                             "Neither can be undone. Make a backup first: it's the only thing that can bring back what's lost."))
                    Text(VersionApp.pie)
                        .foregroundStyle(.quaternary)
                        .frame(maxWidth: .infinity, alignment: .center)
                }
            }
            .listRowBackground(Color(.secondarySystemGroupedBackground))
        }
        .listStyle(.insetGrouped)
        .scrollEdgeEffectStyle(.soft, for: .all)
        .navigationTitle(L.t("Zona de riesgo", "Danger zone"))
        .navigationBarTitleDisplayMode(.inline)
        .task { estadoBase = await Compactacion.medir() }
        // Una hoja por archivo: `ShareLink` necesita el item al construirse y
        // aquí no existe hasta que el trabajo termina.
        .sheet(item: $paquete) { CompartirArchivo(url: $0) }
        .sheet(item: $csvMovimientos) { CompartirArchivo(url: $0) }
        .sheet(item: $csvAportantes) { CompartirArchivo(url: $0) }
        // `.zip` a secas: el paquete lo arma `NSFileCoordinator` y ese es su
        // tipo. Aceptar cualquier archivo dejaría elegir un PDF para luego
        // decir que no sirve.
        // `.data` además de `.zip`: un respaldo protegido ya no es un zip y el
        // selector no lo dejaría elegir.
        .fileImporter(isPresented: $eligiendoRespaldo,
                      allowedContentTypes: [.zip, .data]) { resultado in
            guard case .success(let url) = resultado else { return }
            if Respaldo.pideContrasena(url) {
                contrasenaAbrir = ""
                paqueteProtegido = url
            } else {
                Task { await inspeccionar(url) }
            }
        }
        .alert(L.t("Este respaldo está protegido", "This backup is protected"),
               isPresented: .init(get: { paqueteProtegido != nil },
                                  set: { if !$0 { paqueteProtegido = nil } })) {
            SecureField(L.t("Contraseña", "Password"), text: $contrasenaAbrir)
            Button(L.t("Cancelar", "Cancel"), role: .cancel) { paqueteProtegido = nil }
            Button(L.t("Abrir", "Open")) {
                if let url = paqueteProtegido {
                    let clave = contrasenaAbrir
                    paqueteProtegido = nil
                    Task { await inspeccionar(url, contrasena: clave) }
                }
            }
        } message: {
            Text(L.t("Escribe la contraseña con la que se creó.",
                     "Type the password it was created with."))
        }
        .alert(L.t("Restaurar este respaldo", "Restore this backup"),
               isPresented: .init(get: { porRestaurar != nil },
                                  set: { if !$0 { porRestaurar = nil } })) {
            Button(L.t("Cancelar", "Cancel"), role: .cancel) { porRestaurar = nil }
            Button(L.t("Restaurar", "Restore"), role: .destructive) {
                if let p = porRestaurar { Task { await restaurar(p.url) } }
            }
        } message: {
            if let m = porRestaurar?.manifiesto { Text(ResumenRespaldo.frase(m)) }
        }
        .alert(L.t("Liberar espacio", "Free up space"), isPresented: $confirmarPurgar) {
            Button(L.t("Cancelar", "Cancel"), role: .cancel) {}
            Button(L.t("Liberar", "Free up"), role: .destructive) {
                Task { await purgar() }
            }
        } message: {
            Text(L.t("Se van de verdad \(estadoBase?.filasPurgables ?? 0) registros que llevan más de \(Compactacion.diasParaPurgar) días borrados y ya subieron al servidor. Es lo único de esta pantalla que no deja rastro: no se pueden recuperar ni desde otro aparato.",
                     "\(estadoBase?.filasPurgables ?? 0) records that have been deleted for more than \(Compactacion.diasParaPurgar) days and already uploaded will be permanently removed. This is the only thing on this screen that leaves no trace: they can't be recovered, not even from another device."))
        }
        .alert(L.t("Borrar todos los registros", "Delete all records"),
               isPresented: $confirmarBorrar) {
            Button(L.t("Cancelar", "Cancel"), role: .cancel) {}
            Button(L.t("Borrar", "Delete"), role: .destructive) {
                Task { await borrarRegistros() }
            }
        } message: {
            Text(L.t("Se dan de baja los movimientos, los aportantes, el padrón, los servicios, las actas y las cartas, y la baja se propaga a los demás aparatos de la iglesia. La configuración se conserva. Esto no se puede deshacer sin un respaldo.",
                     "Transactions, contributors, the roster, services, minutes, and letters are all removed, and the removal propagates to the church's other devices. Configuration is preserved. This can't be undone without a backup."))
        }
        .alert(L.t("Reinicio de fábrica", "Factory reset"), isPresented: $confirmarReinicio) {
            Button(L.t("Cancelar", "Cancel"), role: .cancel) {}
            Button(L.t("Reiniciar", "Reset"), role: .destructive) {
                Task { await reiniciar() }
            }
        } message: {
            Text(L.t("Este aparato queda como recién instalado y se cierra la sesión. Lo que está en el servidor NO se borra: vuelve a bajar en cuanto alguien entre.",
                     "This device is left as newly installed and the session is closed. What's on the server is NOT deleted: it comes back down as soon as someone signs in."))
        }
        .alert(L.t("Listo", "Done"), isPresented: .init(get: { hecho != nil },
                                                        set: { if !$0 { hecho = nil } })) {
            Button("OK", role: .cancel) { hecho = nil }
        } message: {
            if let hecho { Text(hecho) }
        }
    }

    private func inspeccionar(_ url: URL, contrasena: String? = nil) async {
        trabajando = true
        error = nil
        do {
            porRestaurar = (url, try await Respaldo.inspeccionar(url, contrasena: contrasena))
            contrasenaEnUso = contrasena
        } catch {
            self.error = error.localizedDescription
        }
        trabajando = false
        estadoBase = await Compactacion.medir()
    }

    private func restaurar(_ url: URL) async {
        porRestaurar = nil
        trabajando = true
        error = nil
        do {
            let m = try await Respaldo.restaurar(url, contrasena: contrasenaEnUso)
            hecho = L.t("Restaurado el respaldo de \(m.iglesia). Cierra y vuelve a abrir las pantallas para verlo.",
                        "Restored the backup from \(m.iglesia). Close and reopen screens to see it.")
        } catch {
            self.error = error.localizedDescription
        }
        trabajando = false
        estadoBase = await Compactacion.medir()
    }

    private func purgar() async {
        trabajando = true
        error = nil
        do {
            let r = try await Compactacion.purgar()
            hecho = r.bytesLiberados > 0
                ? L.t("Se fueron \(r.filas) registros y se liberaron \(Compactacion.legible(r.bytesLiberados)).",
                      "\(r.filas) records removed, \(Compactacion.legible(r.bytesLiberados)) freed.")
                : L.t("Se fueron \(r.filas) registros. El archivo no encogió: SQLite reutilizará ese hueco.",
                      "\(r.filas) records removed. The file didn't shrink: SQLite will reuse that space.")
        } catch {
            self.error = error.localizedDescription
        }
        trabajando = false
        estadoBase = await Compactacion.medir()
    }

    private func borrarRegistros() async {
        trabajando = true
        error = nil
        do {
            let n = try await BorradoMasivo.borrarRegistros()
            hecho = L.t("Se dieron de baja \(n) registros. La baja se sube en la próxima sincronización.",
                        "\(n) records were removed. The removal uploads on the next sync.")
        } catch {
            self.error = error.localizedDescription
        }
        trabajando = false
    }

    private func reiniciar() async {
        trabajando = true
        error = nil
        do {
            try await BorradoMasivo.reinicioDeFabrica()
            await sesion?.cerrarSesion()
        } catch {
            self.error = error.localizedDescription
        }
        trabajando = false
    }

    private var avisoPrevio: String {
        Respaldo.ultimo == nil
            ? L.t("Un respaldo tarda unos segundos y es lo único que puede devolver lo que se pierda. Todavía no has hecho ninguno desde este aparato.",
                  "A backup takes seconds and is the only way to recover lost data. You haven't made one from this device yet.")
            : L.t("Un respaldo tarda unos segundos y es lo único que puede devolver lo que se pierda.",
                  "A backup takes seconds and is the only way to recover lost data.")
    }

    private func filaExportar(_ titulo: String) -> some View {
        HStack {
            Text(titulo).font(.subheadline).foregroundStyle(Paleta.brand)
            Spacer()
            Image(systemName: "square.and.arrow.up")
                .font(.subheadline).foregroundStyle(Paleta.brand)
        }
    }

    private enum Exportacion { case movimientos, aportantes }

    private func respaldar() async {
        trabajando = true
        error = nil
        do {
            let url = try await Respaldo.crear(
                protegidoCon: protegerRespaldo ? contrasenaRespaldo : nil)
            Respaldo.anotarHecho()
            ultimo = Respaldo.ultimoLegible
            paquete = url
        } catch {
            self.error = error.localizedDescription
        }
        trabajando = false
    }

    private func exportar(_ que: Exportacion) async {
        trabajando = true
        error = nil
        switch que {
        case .movimientos:
            let repo = repositorioMovimientos()
            let ingresos = (try? await repo.lista(tipo: .ingreso)) ?? []
            let gastos = (try? await repo.lista(tipo: .gasto)) ?? []
            let todos = ingresos + gastos
            if todos.isEmpty {
                error = L.t("No hay movimientos que exportar.", "There are no transactions to export.")
            } else {
                csvMovimientos = ExportadorMovimientos.csv(todos)
            }
        case .aportantes:
            // `.todos`: un respaldo que se deja fuera las bajas no es un
            // respaldo del padrón, es una foto de los activos de hoy.
            let lista = (try? await repositorioMiembros().lista(filtro: .todos)) ?? []
            if lista.isEmpty {
                error = L.t("No hay aportantes que exportar.", "There are no contributors to export.")
            } else {
                csvAportantes = ExportadorAportantes.aportantes(lista)
            }
        }
        trabajando = false
    }
}
