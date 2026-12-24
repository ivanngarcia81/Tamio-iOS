import StoreKit
import SwiftUI

// MARK: - Secciones

/// Las secciones viven en `SeccionAjustes`, compartidas con el teléfono. Aquí
/// había una copia con sus propios iconos y colores, y por eso ninguna fila
/// coincidía entre las dos plataformas.
private typealias SeccionConfig = SeccionAjustes

// MARK: - Helpers de layout
//
// **Los tamaños de esta pantalla escalan con Dynamic Type.** Estaban escritos
// como `Font.system(size:)`, que es un tamaño FIJO: setenta y ocho, y medido
// con la app corriendo en AX1 daban exactamente el mismo alto que en tamaño
// normal —el título "Settings", las filas, las tarjetas y hasta "Sign out"—.
// La sidebar de al lado sí crecía, así que la pantalla se leía a dos escalas.
//
// `Font.escalada` (en `AccesoView.swift`) es el mismo tamaño pasado por
// `UIFontMetrics`: a tamaño de fábrica no mueve ni un píxel, y a partir de ahí
// crece. El `relativeTo` dice con qué escala, que no es la misma para un
// rótulo de 12 pt que para un titular de 27.

private struct GrupoConf<C: View>: View {
    var titulo: String = ""
    var nota: String? = nil
    @ViewBuilder let contenido: C

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !titulo.isEmpty {
                Text(titulo)
                    .font(.escalada(12, weight: .bold, relativeTo: .caption1))
                    .tracking(0.5)
                    .textCase(.uppercase)
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, Esp.hueco)
            }
            VStack(spacing: 0) {
                contenido
            }
            .background(Color(.secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: Esp.radioTarjeta, style: .continuous))
            if let nota {
                Text(nota)
                    .font(.escalada(12.5, relativeTo: .caption1))
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, Esp.hueco)
            }
        }
    }
}

private struct HeroCard: View {
    @Environment(\.colorScheme) private var esquema
    let seccion: SeccionConfig

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(seccion.color)
                .frame(width: 60, height: 60)
                .overlay(
                    Image(systemName: seccion.icono)
                        .font(.escalada(26, weight: .medium, relativeTo: .title1))
                        .foregroundStyle(Paleta.sobre(seccion.color, esquema))
                )
            VStack(alignment: .leading, spacing: 8) {
                Text(seccion.titulo)
                    .font(.escalada(26, weight: .bold, relativeTo: .title1))
                Text(seccion.descripcion)
                    .font(.escalada(15, relativeTo: .subheadline))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Esp.panel)
        .background(
            Color(.secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: Esp.radioTarjeta, style: .continuous)
        )
    }
}

// Fila label / valor estática
private struct FilaConf: View {
    let label: String
    var valor: String? = nil
    var valorColor: Color = .secondary
    var chevron: Bool = false
    var accion: (() -> Void)? = nil

    var body: some View {
        Group {
            if let accion {
                Button(action: accion) { fila }
                    .buttonStyle(.plain)
            } else {
                fila
            }
        }
    }

    private var fila: some View {
        HStack(spacing: 12) {
            Text(label)
                .font(.escalada(15.5, relativeTo: .subheadline))
                .foregroundStyle(Color(.label))
            Spacer()
            if let v = valor {
                Text(v).font(.escalada(15.5, relativeTo: .subheadline)).foregroundStyle(valorColor)
            }
            if chevron {
                Image(systemName: "chevron.right")
                    .font(.caption2).foregroundStyle(.tertiary)
            }
        }
        .frame(minHeight: Esp.altoFila)
        .padding(.horizontal, Esp.pantalla)
        .contentShape(Rectangle())
    }
}

// Fila de texto editable
private struct FilaEditable: View {
    let label: String
    @Binding var texto: String
    /// El ejemplo en gris mientras el campo está vacío ("p. ej. …").
    var ejemplo: String = ""

    var body: some View {
        HStack(spacing: 12) {
            Text(label)
                .font(.escalada(15.5, relativeTo: .subheadline))
                .foregroundStyle(.secondary)
                .layoutPriority(1)
            TextField(ejemplo, text: $texto)
                .font(.escalada(15.5, relativeTo: .subheadline))
                .multilineTextAlignment(.trailing)
        }
        .frame(minHeight: Esp.altoFila)
        .padding(.horizontal, Esp.pantalla)
    }
}

// MARK: - Raíz

struct ConfiguracionView: View {
    @Environment(\.colorScheme) private var esquema
    @Environment(\.horizontalSizeClass) private var hSizeClass
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?
    @State private var cfg = ConfiguracionIglesiaViewModel.compartido
    @State private var seccion: SeccionConfig = .cuenta

    /// Quién ve qué sección. La misma pregunta que hace el teléfono y la misma
    /// respuesta: las ocho filas se pintaban aquí para todo el mundo.
    private var permisos: Permisos {
        Permisos(rol: sesion?.perfil.rol ?? .administrador, iglesia: cfg.config)
    }

    /// Las secciones de un grupo que este rol puede ver.
    private func visibles(_ items: [SeccionConfig]) -> [SeccionConfig] {
        items.filter { permisos.veAjuste($0) }
    }

    var body: some View {
        Group {
            if hSizeClass == .regular {
                HStack(spacing: 0) {
                    settingsSidebar
                        .frame(width: Esp.columnaMaestra)
                        .background(Color(.systemBackground))
                    Divider()
                    detalleContenido
                }
            } else {
                listaCompacta
                    .encabezadoNav(L.t("Configuración", "Settings"),
                                   L.t("Iglesia, accesos y respaldos", "Church, access & backups"))
            }
        }
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: Sidebar de ajustes

    private var settingsSidebar: some View {
        VStack(spacing: 0) {
            HStack {
                Text(L.t("Configuración", "Settings"))
                    .font(.escalada(27, weight: .bold, relativeTo: .title1))
                    .tracking(-0.6)
                Spacer()
            }
            .padding(.horizontal, Esp.pantalla)
            .padding(.top, 16)
            .padding(.bottom, 10)

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    // Cuenta
                    Button { seccion = .cuenta } label: {
                        HStack(spacing: 12) {
                            // Del enum, como el resto: aquí iban el gris y el
                            // "person" escritos otra vez, y ni el color ni el
                            // símbolo coincidían con los de la tarjeta grande
                            // de la misma sección.
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(SeccionConfig.cuenta.color)
                                .frame(width: 30, height: 30)
                                .overlay(
                                    Image(systemName: SeccionConfig.cuenta.icono)
                                        .font(.escalada(15, weight: .medium, relativeTo: .subheadline))
                                        .foregroundStyle(Paleta.sobre(SeccionConfig.cuenta.color, esquema))
                                )
                            Text(L.t("Cuenta", "Account"))
                                .font(.escalada(16, relativeTo: .body))
                                .foregroundStyle(seccion == .cuenta ? Paleta.brand : .primary)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption2).foregroundStyle(.tertiary)
                        }
                        .padding(.horizontal, Esp.fila)
                        .frame(minHeight: 52)
                        .background(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(seccion == .cuenta ? Paleta.brandFill : Color(.systemFill))
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(seccion == .cuenta ? .isSelected : [])
                    .padding(.horizontal, Esp.pantalla)
                    .padding(.bottom, 20)

                    grupoSidebar(titulo: L.t("IGLESIA", "CHURCH"),
                                 items: [.iglesia, .institucion, .tesorero, .acceso])
                        .padding(.bottom, 20)

                    grupoSidebar(titulo: L.t("GENERAL", "GENERAL"),
                                 items: visibles([.categorias, .fondos, .quickbooks, .banco, .datos, .preferencias]))
                }
                .padding(.bottom, 12)
            }

            if permisos.veAjuste(.zona) {
                Divider()

                // Zona de riesgo
                Button { seccion = .zona } label: {
                    HStack(spacing: 11) {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(SeccionConfig.zona.color)
                            .frame(width: 28, height: 28)
                            .overlay(
                                Image(systemName: SeccionConfig.zona.icono)
                                    .font(.escalada(12, weight: .medium, relativeTo: .caption1))
                                    .foregroundStyle(Paleta.sobre(SeccionConfig.zona.color, esquema))
                            )
                        Text(L.t("Zona de riesgo", "Danger zone"))
                            .font(.escalada(15.5, weight: seccion == .zona ? .semibold : .medium, relativeTo: .subheadline))
                            .foregroundStyle(seccion == .zona ? SeccionConfig.zona.color : .primary)
                        Spacer()
                    }
                    .padding(.horizontal, Esp.chip)
                    .frame(minHeight: 44)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(seccion == .zona ? SeccionConfig.zona.color.opacity(0.10) : .clear)
                    )
                    // Sin elegir, el fondo es `.clear` y no se toca: solo las
                    // letras respondían. Igual en las secciones de abajo.
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(seccion == .zona ? .isSelected : [])
                .padding(.horizontal, Esp.pantalla)
                .padding(.vertical, 10)
            }
        }
    }

    private func grupoSidebar(titulo: String, items: [SeccionConfig]) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(titulo)
                .font(.escalada(11.5, weight: .bold, relativeTo: .caption2))
                .tracking(0.6)
                .textCase(.uppercase)
                .foregroundStyle(.tertiary)
                .padding(.horizontal, Esp.pantalla)
                .padding(.bottom, 1)
            ForEach(items) { s in
                Button { seccion = s } label: {
                    HStack(spacing: 11) {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(s.color)
                            .frame(width: 28, height: 28)
                            .overlay(
                                Image(systemName: s.icono)
                                    .font(.escalada(13, weight: .medium, relativeTo: .footnote))
                                    .foregroundStyle(Paleta.sobre(s.color, esquema))
                            )
                        Text(s.titulo)
                            .font(.escalada(15.5, weight: seccion == s ? .semibold : .medium, relativeTo: .subheadline))
                            .foregroundStyle(seccion == s ? Paleta.brand : .primary)
                            .lineLimit(1)
                        Spacer()
                    }
                    .padding(.horizontal, Esp.chip)
                    .frame(minHeight: 44)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(seccion == s ? Paleta.brandFill : .clear)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                // Ver `Sidebar`: la sección abierta se dice, no solo se pinta.
                .accessibilityAddTraits(seccion == s ? .isSelected : [])
                .padding(.horizontal, Esp.pantalla)
            }
        }
    }

    // MARK: Detalle

    @ViewBuilder
    private var detalleContenido: some View {
        switch seccion {
        case .cuenta:       SeccionCuenta()
        case .iglesia:      SeccionIglesia()
        case .institucion:  SeccionInstitucion()
        case .tesorero:     SeccionTesorero()
        case .acceso:       SeccionAcceso()
        case .categorias:   SeccionCategorias()
        case .fondos:       SeccionFondos()
        case .quickbooks:   QuickBooksAjustesIOS()
        case .banco:        SeccionBanco()
        case .datos:        SeccionDatos()
        case .preferencias: SeccionPreferencias()
        case .zona:         SeccionZona()
        }
    }

    // Lista compacta iPhone (diseño propio pendiente)
    private var listaCompacta: some View {
        ScrollView {
            VStack(spacing: 2) {
                ForEach(visibles(SeccionConfig.allCases)) { s in
                    HStack(spacing: 12) {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(s.color)
                            .frame(width: 30, height: 30)
                            .overlay(
                                Image(systemName: s.icono)
                                    .font(.escalada(14, weight: .medium, relativeTo: .subheadline))
                                    .foregroundStyle(Paleta.sobre(s.color, esquema))
                            )
                        Text(s.titulo).font(.subheadline)
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, Esp.fila)
                    .frame(minHeight: 44)
                }
            }
            .padding(.top, 8)
        }
    }
}

// MARK: - Cuenta

private struct SeccionCuenta: View {
    /// Opcional a propósito: las previews de esta sección se montan sin la
    /// sesión en el entorno, y un `@Environment` no opcional las haría caer.
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?
    @Environment(\.openURL) private var abrirURL
    private let motor = MotorSincronizacion.compartido
    @State private var bloqueo = BloqueoBiometrico.compartido
    @State private var confirmarCierre = false
    @State private var confirmarBorrado = false
    @State private var borrando = false
    @State private var errorBorrado: String?

    /// Se pregunta al construir y no dentro del `body`: `canEvaluatePolicy`
    /// toca el sistema de seguridad y el `body` se reevalúa muchas veces.
    private let biometria = BloqueoBiometrico.disponible()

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
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HeroCard(seccion: .cuenta)

                // Perfil
                GrupoConf {
                    // Sin `Button`: era uno con la acción vacía y un chevron,
                    // o sea una tarjeta que prometía una pantalla de perfil
                    // que no existe.
                    let p = sesion?.perfil ?? SesionSupabase.Perfil()
                    HStack(spacing: 16) {
                        Text(p.iniciales)
                            .font(.escalada(22, weight: .bold, relativeTo: .title2))
                            .foregroundStyle(Paleta.brand)
                            .frame(width: 66, height: 66)
                            .background(Paleta.brandFill, in: Circle())
                        VStack(alignment: .leading, spacing: 3) {
                            Text(p.nombre.isEmpty ? L.t("Tu cuenta", "Your account") : p.nombre)
                                .font(.escalada(20, weight: .bold, relativeTo: .title3))
                                .foregroundStyle(.primary)
                            Text(p.correo)
                                .font(.escalada(14.5, relativeTo: .subheadline))
                                .foregroundStyle(.secondary)
                            Text(AjustesRol.legible(p.rol))
                                .font(.escalada(14, relativeTo: .subheadline))
                                .foregroundStyle(.secondary)
                            // **El estado de la sincronización, en un renglón
                            // del perfil, como en el teléfono.** Era una tarjeta
                            // suelta del tamaño de las filas que llevan a algún
                            // sitio, así que parecía el lugar de la
                            // sincronización y al tocarla no pasaba nada. Lo que
                            // se toca —«Sincronizar ahora», lo que falta por
                            // subir— vive en Zona de riesgo, en los dos
                            // (decidido por Iván el 27-sep).
                            HStack(spacing: 5) {
                                // Decía "Sincronizado" siempre, aunque no se
                                // hubiera sincronizado nunca. Ver
                                // `MotorSincronizacion`.
                                Circle()
                                    .fill(motor.haFallado ? Paleta.negativo : Paleta.brand)
                                    .frame(width: 8, height: 8)
                                Text(motor.estadoLegible)
                                    .font(.escalada(13, relativeTo: .caption1))
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.top, 2)
                        }
                        Spacer()
                    }
                    .padding(Esp.tarjeta)
                }

                // Aplicación
                GrupoConf(titulo: L.t("APLICACIÓN", "APPLICATION")) {
                    // "Ayuda" y "Acerca de" estaban aquí, en "Próximamente"
                    // desde siempre. Se quitaron el 7-sep-2026: ver el
                    // comentario del teléfono, que es donde se explica. La
                    // ayuda volvió el 25-oct como el manual (`ManualDeUso`).
                    FilaConf(label: L.t("Versión", "Version"), valor: VersionApp.completa)
                    Divider().padding(.leading, Esp.pantalla)
                    FilaConf(label: L.t("Manual de uso", "User guide"), valor: "PDF",
                             valorColor: Color(.tertiaryLabel), chevron: true) {
                        abrirURL(ManualDeUso.url)
                    }
                }

                // Seguridad. El candado de ESTE aparato, que no es lo mismo
                // que "Acceso y áreas": aquello decide quién entra al servidor
                // de la iglesia, esto quién abre esta app en este iPad.
                GrupoConf(titulo: L.t("SEGURIDAD", "SECURITY"), nota: pieSeguridad) {
                    HStack(alignment: .top, spacing: 16) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(L.t("Pedir \(BloqueoBiometrico.nombreBiometria) al abrir",
                                     "Require \(BloqueoBiometrico.nombreBiometria) to open"))
                                .font(.escalada(16, relativeTo: .body))
                            Text(L.t("También tapa las cuentas en el conmutador de apps.",
                                     "Also hides the accounts in the app switcher."))
                                .font(.escalada(13, relativeTo: .footnote)).foregroundStyle(.tertiary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer()
                        Toggle("", isOn: $bloqueo.activo)
                            .labelsHidden().tint(Paleta.brand)
                            .disabled(!biometria.puede)
                    }
                    .padding(.horizontal, Esp.pantalla).padding(.vertical, 14)
                    // La cuenta, no el aparato: viaja con ella a todos.
                    if !ModoRevision.sinLogin {
                        Divider().padding(.leading, Esp.pantalla)
                        ControlSegundoFactor()
                            .font(.escalada(16, relativeTo: .body))
                            .padding(.horizontal, Esp.pantalla).padding(.vertical, 14)
                    }
                }

                // Cerrar sesión
                VStack(alignment: .leading, spacing: 8) {
                    Button { pedirCierre() } label: {
                        Text(L.t("Cerrar sesión", "Sign out"))
                            .font(.escalada(16.5, relativeTo: .body))
                            .foregroundStyle(Paleta.negativo)
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: Esp.altoBoton)
                            .background(
                                Color(.secondarySystemGroupedBackground),
                                in: RoundedRectangle(cornerRadius: Esp.radioTarjeta, style: .continuous)
                            )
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
                    Text(SesionSupabase.Aviso.nota)
                        .font(.escalada(12.5, relativeTo: .caption1))
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, Esp.hueco)
                }

                // **Borrar la cuenta va AQUÍ, al lado de cerrar sesión.** La
                // regla 5.1.1(v) de Apple pide que se pueda borrar la cuenta
                // desde dentro de la app y que se ENCUENTRE, y quien la busca
                // la busca en «Cuenta». No vale la Zona de riesgo, que además
                // habla de otra cosa: allí «Borrar datos de este iPad» se lleva
                // la copia local y deja la cuenta viva. Mismo sitio que en el
                // teléfono (`IPhoneAjustesView`), por la misma razón.
                //
                // **Estaba solo en el teléfono.** La app es universal, así que
                // en el iPad no había ninguna forma de borrar la cuenta — y es
                // justo lo que el revisor de Apple prueba.
                VStack(alignment: .leading, spacing: 8) {
                    Button(role: .destructive) { confirmarBorrado = true } label: {
                        Group {
                            if borrando {
                                ProgressView()
                            } else {
                                Text(L.t("Borrar mi cuenta", "Delete my account"))
                                    .font(.escalada(16.5, relativeTo: .body))
                                    .foregroundStyle(Paleta.negativo)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: Esp.altoBoton)
                        .background(
                            Color(.secondarySystemGroupedBackground),
                            in: RoundedRectangle(cornerRadius: Esp.radioTarjeta, style: .continuous)
                        )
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
                        Text(errorBorrado)
                            .font(.escalada(12.5, relativeTo: .caption1))
                            .foregroundStyle(Paleta.negativo)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, Esp.hueco)
                    }
                    Text(BorradoDeCuenta.aviso)
                        .font(.escalada(12.5, relativeTo: .caption1))
                        .foregroundStyle(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, Esp.hueco)
                }
            }
            .padding(Esp.panel)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .background(Color(.systemGroupedBackground))
        .scrollEdgeEffectStyle(.soft, for: .all)
    }

    /// Los avisos y los tres pasos viven en `BorradoDeCuenta`, junto a la
    /// sesión: esta pantalla y la del teléfono ofrecen lo mismo, y escrito dos
    /// veces se corrige una y la otra se queda mintiendo sobre una operación
    /// que no tiene vuelta atrás.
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

private struct SeccionIglesia: View {
    /// Mismo origen que el iPhone y que los documentos. Antes esta pantalla
    /// tenía sus propios `@State` con "Iglesia Getsemaní" escrito dentro,
    /// mientras el teléfono decía "Iglesia Nueva Vida" y el PDF, otra cosa.
    @State private var cfg = ConfiguracionIglesiaViewModel.compartido
    @State private var aperturaTexto = ""
    /// C12f: con meses cerrados, ni el saldo de apertura ni la moneda se mueven.
    @State private var candado = CandadoDeMeses.compartido

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HeroCard(seccion: .iglesia)

                // Logo
                GrupoConf(nota: L.t("El logo se guarda para toda la iglesia: sale en los documentos que genere cualquier aparato. Las firmas, en cambio, se quedan en el aparato donde se dibujan.",
                                    "The logo is saved for the whole church: it appears on documents generated from any device. Signatures, on the other hand, stay on the device where they're drawn.")) {
                    SelectorLogo(enLista: false)
                }

                // Información
                GrupoConf(titulo: L.t("INFORMACIÓN DE LA IGLESIA", "CHURCH INFORMATION")) {
                    FilaEditable(label: L.t("Nombre de la iglesia", "Church name"), texto: $cfg.config.nombre)
                    Divider()
                    FilaEditable(label: L.t("Ciudad (opcional)", "City (optional)"), texto: $cfg.config.ciudad)
                    Divider()
                    FilaEditable(label: L.t("Estado/Provincia (opcional)", "State/Province (optional)"), texto: $cfg.config.estado)
                    Divider()
                    FilaEditable(label: L.t("País (opcional)", "Country (optional)"), texto: $cfg.config.pais)
                    Divider()
                    FilaEditable(label: L.t("Código postal (opcional)", "ZIP (optional)"), texto: $cfg.config.codigoPostal)
                }

                // Fiscal
                GrupoConf(titulo: L.t("FISCAL Y CONTABLE", "FISCAL & ACCOUNTING")) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(L.t("EIN / identificación fiscal", "EIN / Tax ID"))
                            .font(.escalada(13.5, relativeTo: .footnote))
                            .foregroundStyle(.secondary)
                        TextField(L.t("p. ej. 12-3456789", "e.g. 12-3456789"), text: $cfg.config.idFiscal)
                            .font(.escalada(16, relativeTo: .body))
                    }
                    .padding(.horizontal, Esp.pantalla)
                    .padding(.vertical, 12)
                    Divider()
                    // Era una fila con chevron y acción VACÍA que decía
                    // "MXN — Peso mexicano" pasara lo que pasara: ni enseñaba
                    // la moneda configurada ni dejaba cambiarla.
                    HStack {
                        Text(L.t("Moneda", "Currency"))
                            .font(.escalada(16, relativeTo: .body))
                        Spacer()
                        Picker("", selection: $cfg.config.moneda) {
                            ForEach(Catalogos.monedas) { m in
                                Text(m.etiqueta).tag(m.codigo)
                            }
                        }
                        .labelsHidden()
                        .disabled(candado.ultimo != nil)
                    }
                    .padding(.horizontal, Esp.pantalla)
                    .padding(.vertical, 12)
                    Divider()
                    // El iPad no tenía este campo: el teléfono ofrecía un saldo
                    // de apertura y aquí no existía, así que las dos pantallas
                    // de la misma configuración no coincidían.
                    VStack(alignment: .leading, spacing: 6) {
                        Text(L.t("Saldo de apertura", "Opening balance"))
                            .font(.escalada(13.5, relativeTo: .footnote))
                            .foregroundStyle(.secondary)
                        TextField("0.00", text: $aperturaTexto)
                            .font(.escalada(16, relativeTo: .body))
                            .onSubmit { fijarApertura() }
                            .foregroundStyle(candado.ultimo == nil ? .primary : .secondary)
                            .disabled(candado.ultimo != nil)
                    }
                    .padding(.horizontal, Esp.pantalla)
                    .padding(.vertical, 12)
                }

                if candado.ultimo != nil { FranjaApertura() }

                // Se dice para qué NO sirve todavía: "saldo en caja" en Tamio
                // es el efectivo sin depositar, y sumarle una apertura
                // falsearía justo la cifra que dice cuánto dinero hay delante.
                Text(L.t("El saldo de apertura es el dinero que la tesorería ya tenía antes del primer movimiento registrado. No se suma al saldo en caja, que es el efectivo todavía sin depositar.",
                         "Opening balance is money the treasury already had before the first recorded transaction. It is not added to cash on hand, which is money not yet deposited."))
                    .font(.escalada(12.5, relativeTo: .caption1))
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, Esp.hueco)
            }
            .padding(Esp.panel)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .background(Color(.systemGroupedBackground))
        .scrollEdgeEffectStyle(.soft, for: .all)
        .task { await cfg.cargar() }
        .onAppear { aperturaTexto = textoApertura }
        .onDisappear {
            fijarApertura()
            Task { await cfg.guardarYa() }
        }
    }

    private var textoApertura: String {
        cfg.config.saldoInicial == 0 ? "" : Money.fmt(cfg.config.saldoInicial)
    }

    /// Lo tecleado se convierte a centavos y se vuelve a escribir formateado,
    /// así que en pantalla queda exactamente lo que se guardó. Si no se
    /// entiende, se deja lo anterior: un cero silencioso en una cifra de dinero
    /// es peor que no aceptar el texto.
    private func fijarApertura() {
        guard candado.ultimo == nil else { return }
        let limpio = aperturaTexto.trimmingCharacters(in: .whitespaces)
        if limpio.isEmpty {
            cfg.config.saldoInicial = 0
        } else if let centavos = Money.desdeTexto(limpio) {
            cfg.config.saldoInicial = centavos
        }
        aperturaTexto = textoApertura
    }
}

// MARK: - Institución

/// Rótulo y ejemplo de cada campo del membrete, en el orden del handoff. El
/// campo al que escribe cada uno lo pone `SeccionInstitucion.enlace(_:)`.
private let membreteItems: [(String, String)] = [
    (L.t("Dirección de la iglesia", "Church address"),
     L.t("p. ej. Av. Constitución 1420, Col. Centro", "e.g. 1420 Constitution Ave.")),
    (L.t("Estado / provincia", "State / province"),
     L.t("p. ej. Nuevo León", "e.g. New Jersey")),
    (L.t("Teléfono", "Phone"),
     L.t("p. ej. 81 8340 1122", "e.g. 555-123-4567")),
    (L.t("Correo institucional", "Institutional email"),
     L.t("p. ej. contacto@iglesia.org", "e.g. info@church.org")),
    (L.t("Pie institucional (opcional)", "Footer (optional)"),
     L.t("p. ej. lema o registro legal", "e.g. motto or legal registration")),
    (L.t("Nombre de la secretaria", "Secretary name"),
     L.t("p. ej. Lucía Márquez Peña", "e.g. Jane Smith")),
    (L.t("Cargo", "Title"),
     L.t("p. ej. Secretaria", "e.g. Secretary")),
]

private struct SeccionInstitucion: View {
    /// **La configuración de verdad.** Hasta el 23-sep esta sección era la
    /// maqueta del prototipo: siete textos fijos «p. ej. …» y ningún campo, así
    /// que en el iPad no se podía escribir la dirección, el teléfono, el correo,
    /// el pie ni el secretario del membrete —el iPhone sí—. Lo destapó
    /// `TrasladosYMembrete` en el iPad físico. Se guarda solo, como el resto de
    /// Ajustes (`ConfiguracionIglesiaViewModel.programarGuardado`).
    @State private var cfg = ConfiguracionIglesiaViewModel.compartido
    @State private var verMembrete = false

    /// Los mismos campos que escribe el iPhone (`AjustesInstitucionView`),
    /// incluido «Estado / provincia» → `ciudad`: los dos aparatos tienen que
    /// guardar lo mismo en el mismo sitio.
    private func enlace(_ i: Int) -> Binding<String> {
        switch i {
        case 0: return $cfg.config.direccion
        case 1: return $cfg.config.ciudad
        case 2: return $cfg.config.telefono
        case 3: return $cfg.config.correo
        case 4: return $cfg.config.pieInstitucional
        case 5: return $cfg.config.secretarioNombre
        default: return $cfg.config.secretarioCargo
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HeroCard(seccion: .institucion)

                // Preview membrete
                GrupoConf {
                    VStack(spacing: 14) {
                        Text(ConfiguracionIglesiaViewModel.compartido.config.nombre)
                            .font(.escalada(17, weight: .bold, relativeTo: .body))
                            .foregroundStyle(Paleta.brand)
                            .frame(maxWidth: .infinity, alignment: .center)
                        Divider()
                    }
                    .padding(.horizontal, Esp.tarjeta)
                    .padding(.vertical, 20)
                }
                Text(L.t("Así se ve el membrete de los PDF con lo que hay escrito abajo.",
                         "This is how the PDF letterhead looks with what's written below."))
                    .font(.escalada(12.5, relativeTo: .caption1))
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, Esp.hueco)
                    .padding(.top, -16)

                // Datos
                GrupoConf(titulo: L.t("DATOS DEL MEMBRETE", "LETTERHEAD DATA"),
                          nota: L.t("Lo que quede vacío no se imprime: el membrete se cierra sin dejar renglones en blanco.",
                                    "Empty fields won't print — the letterhead closes without blank lines.")) {
                    ForEach(Array(membreteItems.enumerated()), id: \.offset) { idx, item in
                        FilaEditable(label: item.0, texto: enlace(idx), ejemplo: item.1)
                        if idx < membreteItems.count - 1 { Divider() }
                    }
                }

                // Vista previa PDF · **ahora sí lleva a algún sitio**: la hoja
                // del membrete, con el mismo visor y las mismas piezas que el
                // iPhone («Ver cómo queda el membrete»). La previa de arriba solo
                // enseña el nombre; esta enseña el papel entero, con el pie.
                GrupoConf {
                    Button { verMembrete = true } label: {
                        HStack(spacing: 13) {
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(.black)
                                .frame(width: 40, height: 40)
                                .overlay(
                                    Image(systemName: "doc.text.fill")
                                        .font(.escalada(20, relativeTo: .title3))
                                        .foregroundStyle(.white)
                                )
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L.t("Ver cómo queda el membrete", "See how the letterhead looks"))
                                    .font(.escalada(16.5, weight: .bold, relativeTo: .body))
                                    .foregroundStyle(.primary)
                                Text(L.t("Así se verá el encabezado de tus reportes",
                                         "This is how your report headers will look"))
                                    .font(.escalada(13.5, relativeTo: .footnote))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.escalada(14, weight: .semibold, relativeTo: .subheadline))
                                .foregroundStyle(.tertiary)
                        }
                        .frame(minHeight: Esp.altoFilaDoble)
                        .padding(.horizontal, Esp.pantalla)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(Esp.panel)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .background(Color(.systemGroupedBackground))
        .scrollEdgeEffectStyle(.soft, for: .all)
        .sheet(isPresented: $verMembrete) {
            DocumentoPDFSheet(titulo: L.t("Membrete", "Letterhead"),
                              nombreArchivo: "Membrete") {
                MembreteHojaPDF()
            }
        }
    }
}

// MARK: - Tesorero

/// **Tesorero y pastor, ahora editables.**
///
/// La sección entera era texto FIJO: ni el nombre ni el cargo ni el correo ni
/// el teléfono se podían tocar. Parecían campos —etiqueta arriba, valor gris
/// debajo, como los de la sección de al lado, que sí lo son— y no lo eran, así
/// que el iPad enseñaba una configuración que solo se podía cambiar desde el
/// teléfono. El correo y el teléfono además no tenían dónde guardarse: sus
/// columnas se crearon el 2026-09-04.
private struct SeccionTesorero: View {
    @State private var cfg = ConfiguracionIglesiaViewModel.compartido
    @State private var firmas = FirmasLocales.compartidas
    @State private var firmando: FirmasLocales.Firmante?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HeroCard(seccion: .tesorero)

                persona(titulo: L.t("INFORMACIÓN DEL TESORERO", "TREASURER INFORMATION"),
                        firmante: .tesorero,
                        cargos: Catalogos.Cargos.tesoreria,
                        nombre: $cfg.config.tesoreroNombre,
                        cargo: cargoB($cfg.config.tesoreroCargo, .tesorero),
                        correo: $cfg.config.tesoreroCorreo,
                        telefono: $cfg.config.tesoreroTelefono)

                persona(titulo: L.t("INFORMACIÓN DEL PASTOR", "PASTOR INFORMATION"),
                        firmante: .pastor,
                        cargos: Catalogos.Cargos.pastoral,
                        nombre: $cfg.config.pastorNombre,
                        cargo: cargoB($cfg.config.pastorCargo, .pastor),
                        correo: $cfg.config.pastorCorreo,
                        telefono: $cfg.config.pastorTelefono)

                GrupoConf {
                    Toggle(isOn: $cfg.config.imprimirFirmas) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(L.t("Imprimir firmas en los PDF", "Print signatures on PDFs"))
                                .font(.escalada(16, relativeTo: .body))
                            // Decía que apagado salen "con la línea en blanco".
                            // Es al revés: apagado, el bloque desaparece entero.
                            Text(L.t("Apagado, el bloque de firmas no se imprime: ni la línea, ni el nombre, ni el cargo.",
                                     "When off, the signature block isn't printed at all: no line, no name, no title."))
                                .font(.escalada(13, relativeTo: .footnote)).foregroundStyle(.tertiary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .tint(Paleta.brand)
                    .padding(.horizontal, Esp.pantalla).padding(.vertical, 14)
                }
            }
            .padding(Esp.panel)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .background(Color(.systemGroupedBackground))
        .scrollEdgeEffectStyle(.soft, for: .all)
        .task { await cfg.cargar() }
        .onDisappear { Task { await cfg.guardarYa() } }
        .sheet(item: $firmando) { HojaFirma(firmante: $0) }
    }

    /// Igual que en el teléfono: la omisión se ENSEÑA traducida y solo se
    /// escribe si alguien elige. Ver `Catalogos.Cargos.omision`.
    private func cargoB(_ b: Binding<String>, _ p: Catalogos.Cargos.Puesto) -> Binding<String> {
        Binding(get: { Catalogos.Cargos.cargo(b.wrappedValue, o: p) },
                set: { b.wrappedValue = $0 })
    }

    private func persona(titulo: String, firmante f: FirmasLocales.Firmante, cargos: [String],
                         nombre: Binding<String>, cargo: Binding<String>,
                         correo: Binding<String>, telefono: Binding<String>) -> some View {
        // La nota ya no habla de PNG con fondo transparente: prometía una
        // subida de imagen que no existe en ninguna parte de la app.
        GrupoConf(titulo: titulo,
                  nota: L.t("El correo y el teléfono son los de la persona, no los de la iglesia: esos van en Institución, que es lo que sale en el membrete.",
                            "Email and phone here belong to the person, not the church: those go in Institution, which is what prints on the letterhead.")) {
            FilaEditable(label: L.t("Nombre completo", "Full name"), texto: nombre)
            Divider()
            HStack {
                Text(L.t("Cargo", "Title")).font(.escalada(15.5, relativeTo: .subheadline)).foregroundStyle(.secondary)
                Spacer()
                // `conValorVigente`: un cargo guardado en el otro idioma no
                // está entre las opciones y el Picker saldría en blanco.
                Picker("", selection: cargo) {
                    ForEach(Catalogos.conValorVigente(cargos, cargo.wrappedValue), id: \.self) {
                        Text($0)
                    }
                }
                .labelsHidden()
            }
            .frame(minHeight: Esp.altoFila).padding(.horizontal, Esp.pantalla)
            Divider()
            FilaEditable(label: L.t("Correo (opcional)", "Email (optional)"), texto: correo)
                .textContentType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Divider()
            FilaEditable(label: L.t("Teléfono (opcional)", "Phone (optional)"), texto: telefono)
                .textContentType(.telephoneNumber)
            Divider()
            Button { firmando = f } label: {
                HStack(spacing: 12) {
                    Text(f.titulo).font(.escalada(15.5, relativeTo: .subheadline)).foregroundStyle(.primary)
                    Spacer()
                    if let imagen = firmas.imagen(f) {
                        // La firma de verdad y no un "Guardada": lo que hay que
                        // poder comprobar de un vistazo es que es la suya y que
                        // no salió torcida, no que exista un archivo.
                        Image(uiImage: imagen)
                            .resizable().scaledToFit()
                            .frame(maxWidth: 160, maxHeight: 40)
                            .accessibilityLabel(f.titulo)
                        Button(role: .destructive) { firmas.borrar(f) } label: {
                            Image(systemName: "trash").font(.escalada(14, relativeTo: .subheadline))
                                .foregroundStyle(Paleta.negativo)
                        }
                        .buttonStyle(.plain)
                    } else {
                        Text(L.t("Firmar", "Sign"))
                            .font(.escalada(15, relativeTo: .subheadline)).foregroundStyle(Paleta.brand)
                    }
                }
                .frame(minHeight: Esp.altoFilaDoble)
                .padding(.horizontal, Esp.pantalla).padding(.vertical, 10)
                // **La fila entera se toca.** Con `.plain` solo responden los
                // píxeles que pintan algo, y el `Spacer` es transparente: había
                // que acertar en las letras de «Firmar». Lo midió FirmaIPad en
                // el iPad físico el 23-sep, tocando el centro de la fila.
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}

// MARK: - Acceso

private struct SeccionAcceso: View {
    /// Singleton observable: leer sus propiedades dentro de `body` basta para
    /// que la pantalla se refresque cuando la sincronización avanza. Antes
    /// esta sección tenía tres `@State` propios —"Sincronizado" fijo y dos
    /// contadores a cero— que no miraban el motor: enseñaba un estado
    /// inventado mientras la sincronización de verdad podía estar fallando.
    private let motor = MotorSincronizacion.compartido

    /// Los permisos son de la iglesia y viven donde vive la iglesia. Aquí
    /// había UN `@State` —y solo uno de los dos permisos, además— que no salía
    /// de la pantalla: ni al servidor, ni al teléfono, ni al arranque siguiente.
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?
    @State private var cfg = ConfiguracionIglesiaViewModel.compartido
    @State private var guardandoPermiso = false
    @State private var errorPermiso: String?
    @State private var invEmail = ""
    @State private var invNom = ""
    @State private var invRol: SesionSupabase.Perfil.Rol = .tesorero
    @State private var invitando = false
    @State private var avisoInvitacion: String?
    @State private var comprando = false
    @State private var gestionando = false

    private var permisos: Permisos {
        Permisos(rol: sesion?.perfil.rol ?? .administrador, iglesia: cfg.config)
    }

    private var puedeInvitar: Bool {
        permisos.administraPermisos && !invitando && invEmail.contains("@")
    }

    /// Qué verá quien reciba la invitación, según el rol elegido. La nota decía
    /// siempre "Verá Tesorería" aunque se invitara a Secretaría.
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

    /// La fila de invitar, con botón o sin él. Ver el cuerpo.
    @ViewBuilder
    private var filaInvitar: some View {
        HStack(spacing: 8) {
            Text(invitando
                 ? L.t("Enviando…", "Sending…")
                 : L.t("Enviar invitación", "Send invitation"))
                .font(.escalada(16, relativeTo: .body))
                // **Un solo `foregroundStyle` con la condición dentro.** Con
                // dos encadenados —el verde y `apagadoLegible`— gana uno u
                // otro según el orden y no se puede razonar de memoria:
                // medido en pantalla, las dos combinaciones dejaban el rótulo
                // verde. Así el color apagado es el mismo `.primary` rebajado
                // que §4 dejó medido, y además dice lo que es: gris, no una
                // acción.
                .foregroundStyle(puedeInvitar
                                 ? AnyShapeStyle(Paleta.brand)
                                 : AnyShapeStyle(.primary.opacity(0.7)))
            if invitando { ProgressView() }
        }
        .frame(maxWidth: .infinity).frame(minHeight: Esp.altoBoton)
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

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HeroCard(seccion: .acceso)

                // Personas. La lista de quién tiene acceso no se puede
                // enseñar: la política de `perfiles` deja a cada cuenta leer
                // SOLO la suya. Los tres campos de abajo eran además texto
                // fijo —"tesorero@iglesia.org" no era un marcador, era una
                // fila estática— sobre un botón con la acción vacía.
                GrupoConf(titulo: L.t("PERSONAS", "PEOPLE"),
                          nota: L.t("Por ahora solo se ve tu propia cuenta: el servidor no deja que un aparato lea los perfiles de los demás. Invitar sí funciona, aquí abajo.",
                                    "For now only your own account is visible: the server doesn't let a device read other people's profiles. Inviting does work, below.")) {
                    let p = sesion?.perfil ?? SesionSupabase.Perfil()
                    HStack(spacing: 12) {
                        Text(p.iniciales)
                            .font(.escalada(14, weight: .bold, relativeTo: .subheadline)).foregroundStyle(Paleta.sobreRelleno)
                            .frame(width: 34, height: 34)
                            .background(Paleta.brand, in: Circle())
                        VStack(alignment: .leading, spacing: 1) {
                            Text(p.nombre.isEmpty ? L.t("Tu cuenta", "Your account") : p.nombre)
                                .font(.escalada(16, relativeTo: .body))
                            Text(AjustesRol.corto(p.rol))
                                .font(.escalada(13, relativeTo: .footnote)).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(L.t("Tú", "You")).font(.escalada(14, relativeTo: .subheadline)).foregroundStyle(.tertiary)
                    }
                    .frame(minHeight: Esp.altoFilaDoble).padding(.horizontal, Esp.pantalla)
                }

                // Invitar
                GrupoConf(titulo: L.t("INVITAR A ALGUIEN", "INVITE SOMEONE"),
                          nota: avisoInvitacion
                            ?? (permisos.administraPermisos
                                ? rolExplicado
                                : L.t("Solo el administrador de la iglesia puede invitar.",
                                      "Only the church administrator can invite people."))) {
                    FilaEditable(label: L.t("Correo electrónico", "Email"), texto: $invEmail)
                    Divider()
                    FilaEditable(label: L.t("Nombre (opcional)", "Name (optional)"), texto: $invNom)
                    Divider()
                    HStack {
                        Text(L.t("Rol", "Role")).font(.escalada(15.5, relativeTo: .subheadline))
                        Spacer()
                        // Los TRES roles de acceso que acepta el servidor. La
                        // fila decía "Tesorero" fijo y no dejaba cambiarlo.
                        Picker("", selection: $invRol) {
                            ForEach([SesionSupabase.Perfil.Rol.tesorero, .secretaria, .administrador],
                                    id: \.self) { Text(AjustesRol.corto($0)).tag($0) }
                        }
                        .labelsHidden()
                    }
                    .frame(minHeight: Esp.altoFila).padding(.horizontal, Esp.pantalla)
                    Divider()
                    // **Sin correo escrito no hay botón, hay una frase.**
                    //
                    // Iba siempre en `Button` con `.disabled`, y ese estado se
                    // medía en **1.74:1** en claro y 2.48:1 en oscuro —el
                    // mínimo de un texto normal es 4.5:1—: el rótulo se
                    // borraba. El gris estaba puesto dos veces, el de
                    // `.secondary` y el que el sistema añade al apagar.
                    //
                    // Y no se arregla con color: medido, `apagadoLegible` deja
                    // 2.14:1 y darle la vuelta al orden de los
                    // `foregroundStyle` 1.67:1, porque `.disabled` sobre un
                    // botón `.plain` atenúa por encima de lo que pinte la
                    // etiqueta. Es la misma trampa que §4 tiene medida en
                    // `.borderedProminent`.
                    //
                    // Así que se hace lo que ya decidió `RevisarView` con "0
                    // de N listos": cuando no puede hacer nada, no se dibuja
                    // como botón. Sin `disabled` que atenúe, el texto se lee, y
                    // deja de prometer lo que no cumple.
                    if puedeInvitar {
                        Button { Task { await invitar() } } label: { filaInvitar }
                            .buttonStyle(.plain)
                    } else {
                        filaInvitar
                    }
                }

                // Plan. **Se compra aquí** (12-nov, `SuscripcionApple`): hasta
                // entonces solo se consultaba, porque sin compra integrada la
                // 3.1.3(f) no dejaba decir dónde se pagaba.
                GrupoConf(titulo: L.t("TU PLAN", "YOUR PLAN"),
                          nota: cfg.config.notaDelPlan(esAdmin: permisos.administraPermisos)) {
                    FilaConf(label: L.t("Plan", "Plan"), valor: cfg.config.planLegible)
                    Divider()
                    FilaConf(label: L.t("Suscripción", "Subscription"),
                             valor: cfg.config.suscripcionLegible)
                    if let boton = cfg.config.botonDelPlan(esAdmin: permisos.administraPermisos) {
                        Divider()
                        FilaConf(label: boton, chevron: true) {
                            if cfg.config.compraEnLaApp() == .gestionar { gestionando = true } else { comprando = true }
                        }
                    }
                }
                .sheet(isPresented: $comprando) { HojaSuscripcion(config: cfg.config) }
                .manageSubscriptionsSheet(isPresented: $gestionando)

                // Permisos. Los DOS: faltaba el del borrado, que es el que
                // de verdad quita algo.
                GrupoConf(titulo: L.t("PERMISOS DEL ROL TESORERÍA", "TREASURY ROLE PERMISSIONS"),
                          nota: errorPermiso
                            ?? (permisos.administraPermisos
                                ? L.t("Son de la iglesia, no de la persona: valen para quien ocupe el puesto. Los guarda el servidor.",
                                      "These are church-level settings, not per-person. Stored on the server.")
                                : L.t("Solo el administrador de la iglesia puede cambiarlos.",
                                      "Only the church administrator can change these."))) {
                    permisoF(L.t("Ver el padrón de Secretaría", "View Secretary roster"),
                             L.t("Le abre Membresía cuando entra con rol Tesorería.",
                                 "Opens Membership when accessing with Treasury role."),
                             valor: cfg.config.tesoreroVePadron) { nuevo in
                        await cfg.fijarPermisos(vePadron: nuevo,
                                                puedeEliminar: cfg.config.tesoreroPuedeEliminar)
                    }
                    Divider()
                    permisoF(L.t("Eliminar movimientos", "Delete transactions"),
                             L.t("Apagado, el botón Eliminar desaparece de Ingresos y Gastos.",
                                 "When off, the Delete button disappears from Income and Expenses."),
                             valor: cfg.config.tesoreroPuedeEliminar) { nuevo in
                        await cfg.fijarPermisos(vePadron: cfg.config.tesoreroVePadron,
                                                puedeEliminar: nuevo)
                    }
                }
            }
            .padding(Esp.panel)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .background(Color(.systemGroupedBackground))
        .scrollEdgeEffectStyle(.soft, for: .all)
        // El contador solo se recalculaba al terminar una sincronización, así
        // que al abrir Ajustes después de capturar sin señal decía cero.
        .task { await motor.recontarPendientes() }
        .task { await cfg.cargar() }
    }

    /// Un permiso. El interruptor enseña lo guardado y no se mueve hasta que
    /// el servidor acepta. Ver la nota del teléfono.
    private func permisoF(_ titulo: String, _ nota: String, valor: Bool,
                          cambiar: @escaping (Bool) async -> String?) -> some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(titulo).font(.escalada(16, relativeTo: .body))
                Text(nota).font(.escalada(13, relativeTo: .footnote)).foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Toggle("", isOn: Binding(get: { valor }, set: { nuevo in
                guardandoPermiso = true
                errorPermiso = nil
                Task {
                    errorPermiso = await cambiar(nuevo)
                    guardandoPermiso = false
                }
            }))
            .labelsHidden()
            .tint(Paleta.brand)
            .disabled(guardandoPermiso || !permisos.administraPermisos)
        }
        .padding(.horizontal, Esp.pantalla).padding(.vertical, 14)
    }
}

// MARK: - Categorías

/// **Las mismas categorías que en el teléfono**, y por el mismo motivo: eran
/// dos listas literales distintas —quince filas aquí, quince allí, con nombres
/// y conteos que no coincidían entre sí ni con lo capturado— y el "+" de abajo
/// era un `Button { }` vacío.
private struct SeccionCategorias: View {
    @State private var vm = CategoriasViewModel.compartido
    @State private var tipo: TipoMovimiento = .ingreso
    @State private var creando = false
    @State private var nombreNuevo = ""

    private var filas: [CategoriasViewModel.FilaCategoria] { vm.filas(tipo) }

    private var tituloTab: String {
        tipo == .ingreso ? L.t("Ingresos", "Income") : L.t("Gastos", "Expenses")
    }
    private var labelNueva: String {
        tipo == .ingreso
            ? L.t("Nueva categoría de ingreso", "New income category")
            : L.t("Nueva categoría de egreso", "New expense category")
    }

    /// **Dos cápsulas de cristal, no un segmentado dibujado a mano.**
    ///
    /// Era un `HStack` de botones `.plain` con el estilo de iOS 18: relleno de
    /// `tertiarySystemFill`, píldora de `secondarySystemGroupedBackground` para
    /// la elegida y una sombra haciendo de pulgar. No es un `Picker` —así que
    /// no lo delataba ningún `pickerStyle`—, pero se lee igual de ajeno dentro
    /// del cristal: es un control de otra versión del sistema, pintado a mano.
    ///
    /// **Tampoco se sustituye por un `Picker` nativo**: su fondo es opaco y
    /// taparía el cristal, la misma razón por la que las bandas de
    /// `.regularMaterial` hay que quitarlas y no esconderlas. Y aquí no hay
    /// cápsula del sistema que aprovechar: esto vive en el CUERPO de la lista,
    /// no en el `toolbar`.
    ///
    /// Es la receta de `AjustesCategoriasView.selectorTipo` (`e0a962d`), que es
    /// esta misma pantalla en el teléfono: las dos tenían el mismo control con
    /// dos aspectos distintos.
    private var selectorTipo: some View {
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
    /// como dos acciones. `isSelected` lo dice para quien no ve el relleno.
    ///
    /// Dos ramas y no un `buttonStyle` calculado: los estilos de botón no se
    /// pueden borrar de tipo en SwiftUI. Y el destinte de la no elegida va con
    /// `.tint(Color.primary)` y NO con `.foregroundStyle` —probado en Agenda:
    /// el estilo de botón pinta por encima—, que si no `.glass` hereda el verde
    /// del TabView y las dos parecen activas.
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
                .buttonStyle(.glass)
                .tint(Color.primary)
        }
    }

    private func etiquetaTipo(_ nombre: String, activa: Bool) -> some View {
        Text(nombre)
            // No se parte: en AX1 "Expenses" salía a dos renglones dentro de la
            // cápsula y el control crecía. Misma regla que el teléfono.
            .font(.escalada(15, weight: activa ? .semibold : .regular, relativeTo: .subheadline))
            .lineLimit(1).minimumScaleFactor(0.75)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 5)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HeroCard(seccion: .categorias)

                selectorTipo

                // Lista
                GrupoConf(titulo: tituloTab,
                          nota: L.t("Las categorías integradas no se pueden eliminar. Las personalizadas aparecen en formularios, filtros y PDFs igual que las demás; al borrar una, los movimientos que ya la usan la conservan.",
                                    "Built-in categories can't be deleted. Custom ones appear in forms, filters, and PDFs just like the rest; deleting one keeps it on transactions that already use it.")) {
                    ForEach(Array(filas.enumerated()), id: \.element.id) { idx, f in
                        HStack(spacing: 13) {
                            // El punto de una integrada es el mismo que se ve
                            // en Ingresos y Gastos. Ver la nota del teléfono.
                            Circle()
                                .fill(f.deFabrica
                                      ? Paleta.categoria(f.clave, nombre: f.nombre)
                                      : (Color(hexTexto: f.colorHex ?? "") ?? Paleta.pizarra))
                                .frame(width: 12, height: 12)
                                .opacity(f.huerfana ? 0.35 : 1)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(f.nombre).font(.escalada(16, relativeTo: .body)).lineLimit(1)
                                if f.huerfana {
                                    Text(L.t("Ya no está en el catálogo", "No longer in the catalog"))
                                        .font(.escalada(12, relativeTo: .caption1)).foregroundStyle(.tertiary)
                                }
                            }
                            Spacer()
                            Text(f.movimientos == 1
                                 ? L.t("1 movimiento", "1 transaction")
                                 : L.t("\(f.movimientos) movimientos", "\(f.movimientos) transactions"))
                                .font(.escalada(15, relativeTo: .subheadline)).foregroundStyle(.secondary)
                            if let c = f.custom {
                                Button(role: .destructive) {
                                    Task { await vm.eliminar(c) }
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.escalada(14, relativeTo: .subheadline))
                                        .foregroundStyle(Paleta.negativo)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .frame(minHeight: Esp.altoFila)
                        .padding(.horizontal, Esp.pantalla)
                        if idx < filas.count - 1 { Divider() }
                    }
                    Divider()
                    Button { nombreNuevo = ""; creando = true } label: {
                        HStack(spacing: 12) {
                            Text("+").font(.escalada(16, relativeTo: .body)).foregroundStyle(Paleta.sobreRelleno)
                                .frame(width: 24, height: 24)
                                .background(Paleta.brand, in: Circle())
                            Text(labelNueva).font(.escalada(16, relativeTo: .body)).foregroundStyle(.primary)
                            Spacer()
                        }
                        .frame(minHeight: Esp.altoFila).padding(.horizontal, Esp.pantalla)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(Esp.panel)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .background(Color(.systemGroupedBackground))
        .scrollEdgeEffectStyle(.soft, for: .all)
        .task { await vm.cargar() }
        .alert(L.t("Nueva categoría", "New category"), isPresented: $creando) {
            TextField(L.t("Nombre", "Name"), text: $nombreNuevo)
            Button(L.t("Crear", "Create")) {
                Task { await vm.crear(nombre: nombreNuevo, tipo: tipo) }
            }
            .disabled(nombreNuevo.trimmingCharacters(in: .whitespaces).isEmpty)
            Button(L.t("Cancelar", "Cancel"), role: .cancel) { }
        } message: {
            Text(vm.existe(nombreNuevo.trimmingCharacters(in: .whitespacesAndNewlines), tipo: tipo)
                 ? L.t("Ya hay una categoría con ese nombre.", "A category with that name already exists.")
                 : L.t("Saldrá en los formularios de alta, en los filtros y en los reportes.",
                       "It will appear in entry forms, filters, and reports."))
        }
    }
}

// MARK: - Preferencias

/// **Las mismas tres preferencias que en el teléfono**, y por el mismo motivo:
/// eran cuatro `@State` que no salían de la pantalla. Aquí además el idioma era
/// una fila con chevron y acción VACÍA que decía "Español" pasara lo que pasara.
private struct SeccionPreferencias: View {
    @State private var prefs = PreferenciasApp.compartidas

    private var tamanos: [PreferenciasApp.Tamano] { PreferenciasApp.Tamano.allCases }

    /// El deslizador trabaja con el índice del tamaño elegido. Se lee y se
    /// escribe sobre la preferencia, no sobre un `@State` paralelo: eran dos
    /// verdades para el mismo ajuste.
    private var nivel: Binding<Double> {
        Binding(
            get: { Double(tamanos.firstIndex(of: prefs.tamano) ?? 2) },
            set: { prefs.tamano = tamanos[min(max(Int($0), 0), tamanos.count - 1)] }
        )
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HeroCard(seccion: .preferencias)

                // Apariencia. El selector de color de acento se retira: la ley
                // de color de `Paleta` reserva el verde para lo seleccionado y
                // las cifras, así que "tiñe botones y enlaces" prometía algo que
                // el diseño de Tamio no quiere hacer.
                GrupoConf(titulo: L.t("APARIENCIA", "APPEARANCE"),
                          nota: L.t("\"Automático\" sigue el modo del sistema.",
                                    "\"Automatic\" follows the system mode.")) {
                    let temas = PreferenciasApp.Tema.allCases
                    ForEach(Array(temas.enumerated()), id: \.element) { idx, t in
                        Button { prefs.tema = t } label: {
                            HStack {
                                Text(t.etiqueta).font(.escalada(16, relativeTo: .body)).foregroundStyle(.primary)
                                Spacer()
                                if prefs.tema == t {
                                    Image(systemName: "checkmark")
                                        .font(.escalada(15, weight: .semibold, relativeTo: .subheadline))
                                        .foregroundStyle(Paleta.brand)
                                }
                            }
                            .frame(minHeight: Esp.altoFila).padding(.horizontal, Esp.pantalla)
                            // **La fila entera se toca** (Iván, 13-oct, en su
                            // iPad): con `.plain` solo respondían las letras, y
                            // tocar a la derecha, donde sale la palomita, no
                            // hacía nada. Medido: 52 pt de «Oscuro» de 558.
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        if idx < temas.count - 1 { Divider() }
                    }
                }

                // Idioma y texto
                GrupoConf(titulo: L.t("IDIOMA Y TEXTO", "LANGUAGE & TEXT"),
                          nota: L.t("\"Automático\" usa el idioma del sistema: español si está en español, inglés en cualquier otro caso. \"Normal\" respeta el tamaño de letra de los ajustes del aparato; los demás lo sustituyen.",
                                    "\"Automatic\" uses the system language: Spanish if set to Spanish, English otherwise. \"Normal\" respects the device text size; the others override it.")) {
                    HStack {
                        Text(L.t("Idioma", "Language")).font(.escalada(16, relativeTo: .body))
                        Spacer()
                        Picker("", selection: $prefs.idioma) {
                            ForEach(PreferenciasApp.Idioma.allCases, id: \.self) {
                                Text($0.etiqueta).tag($0)
                            }
                        }
                        .labelsHidden()
                    }
                    .frame(minHeight: Esp.altoFila).padding(.horizontal, Esp.pantalla)
                    Divider()
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(L.t("Tamaño de texto", "Text size")).font(.escalada(16, relativeTo: .body))
                            Spacer()
                            Text(prefs.tamano.etiqueta)
                                .font(.escalada(15, relativeTo: .subheadline)).foregroundStyle(.secondary)
                        }
                        HStack(spacing: 12) {
                            Text("A").font(.escalada(13, relativeTo: .footnote)).foregroundStyle(.tertiary)
                            Slider(value: nivel, in: 0...Double(tamanos.count - 1), step: 1)
                                .tint(Paleta.brand)
                            Text("A").font(.escalada(21, relativeTo: .title3)).foregroundStyle(.tertiary)
                        }
                    }
                    .padding(.horizontal, Esp.pantalla).padding(.vertical, 12)
                    // El propio control no crece con la preferencia: si lo
                    // hiciera, elegir "Muy grande" desbordaría la fila justo en
                    // el mando que sirve para volver atrás.
                    .dynamicTypeSize(.medium)
                }
            }
            .padding(Esp.panel)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .background(Color(.systemGroupedBackground))
        .scrollEdgeEffectStyle(.soft, for: .all)
    }
}

// MARK: - Datos

/// **La casa fija de «Trae tus datos» en el iPad** (handoff, P5): importar
/// personas, importar aportes y las plantillas. Los aportes, solo a quien
/// además ve Tesorería. La del teléfono es `AjustesDatosView`.
private struct SeccionDatos: View {
    @Environment(Navegacion.self) private var navegacion
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?

    var body: some View {
        let p = Permisos.vigentes(sesion)
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HeroCard(seccion: .datos)
                GrupoConf(titulo: L.t("DATOS", "DATA"),
                          nota: L.t("Desde un CSV de Excel, de Google o de otro sistema. Si importas el mismo archivo dos veces, no se duplica nadie. Los aportes, siempre después de las personas.",
                                    "From a CSV from Excel, Google or another system. Importing the same file twice won’t duplicate anyone. Gifts always go after people.")) {
                    FilaConf(label: L.t("Importar personas (CSV)…", "Import people (CSV)…"), chevron: true) {
                        navegacion.pidiendoImportar = .personas
                    }
                    if p.ve(.tesoreria) {
                        Divider().padding(.leading, Esp.pantalla)
                        FilaConf(label: L.t("Importar aportes (CSV)…", "Import gifts (CSV)…"), chevron: true) {
                            navegacion.pidiendoImportar = .aportes
                        }
                    }
                    Divider().padding(.leading, Esp.pantalla)
                    BotonPlantilla(tipo: .personas, estilo: .fila)
                        .frame(minHeight: Esp.altoFila)
                        .padding(.horizontal, Esp.pantalla)
                    if p.ve(.tesoreria) {
                        Divider().padding(.leading, Esp.pantalla)
                        BotonPlantilla(tipo: .aportes, estilo: .fila)
                            .frame(minHeight: Esp.altoFila)
                            .padding(.horizontal, Esp.pantalla)
                    }
                }
                if Importaciones.puedeImportar(p) {
                    GrupoConf(titulo: L.t("INGRESOS Y GASTOS", "INCOME AND EXPENSES"),
                              nota: L.t("Lo que ya llevabas en Excel o en otro programa. Los ingresos entran como ya depositados, y una importación se puede deshacer entera.",
                                        "What you already kept in Excel or another program. Income comes in as already deposited, and an import can be undone entirely.")) {
                        FilaConf(label: L.t("Importar movimientos (CSV)…", "Import transactions (CSV)…"), chevron: true) {
                            navegacion.pidiendoImportar = .movimientos
                        }
                        Divider().padding(.leading, Esp.pantalla)
                        BotonPlantilla(tipo: .movimientos, estilo: .fila)
                            .frame(minHeight: Esp.altoFila)
                            .padding(.horizontal, Esp.pantalla)
                        ListaImportaciones()
                            .frame(minHeight: Esp.altoFila)
                            .padding(.horizontal, Esp.pantalla)
                    }
                }
            }
            .padding(Esp.panel)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .background(Color(.systemGroupedBackground))
        .scrollEdgeEffectStyle(.soft, for: .all)
        .cargaImportaciones()
    }
}

// MARK: - Zona de riesgo

/// **La zona de riesgo del iPad, con el respaldo funcionando.** Ver la del
/// teléfono: es el mismo trabajo y las mismas decisiones.
private struct SeccionZona: View {

    /// El mismo texto que la de teléfono, palabra por palabra: son la misma
    /// avería contada a la misma persona, y dos redacciones distintas del
    /// mismo problema es lo que hace que una de las dos envejezca mal.
    static func explicacion(de que: BaseLocal.Caida.Que) -> String {
        switch que {
        case .enMemoria:
            return L.t("La base de datos de este aparato no se pudo abrir, así que nada de lo que captures aquí se está guardando. Cierra la app y vuelve a abrirla; si el aviso sigue, reinstálala y restaura tu último respaldo.",
                       "This device's database couldn't be opened, so nothing you record here is being saved. Close the app and reopen it; if the warning persists, reinstall it and restore your latest backup.")
        case .seEmpezoDeCero(let apartadoEn):
            return L.t("La base de datos de este aparato estaba dañada y se empezó una limpia. La app vuelve a guardar; lo que ya se había sincronizado baja solo, y lo que no, se recupera restaurando tu último respaldo. La dañada se guardó como \(apartadoEn).",
                       "This device's database was damaged and a clean one was started. The app is saving again; anything already synced comes back on its own, and the rest is recovered by restoring your latest backup. The damaged one was kept as \(apartadoEn).")
        }
    }

    @State private var trabajando = false
    @State private var paquete: URL?
    @State private var csvMovimientos: URL?
    @State private var csvAportantes: URL?
    @State private var error: String?
    @State private var ultimo = Respaldo.ultimoLegible
    @State private var eligiendoRespaldo = false
    @State private var confirmarReinicio = false
    @State private var confirmarPurgar = false
    @State private var porRestaurar: (url: URL, manifiesto: Respaldo.Manifiesto)?
    @State private var hecho: String?
    @State private var estadoBase: Compactacion.Estado?
    private let motor = MotorSincronizacion.compartido
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?

    /// La fila de sincronizar, con botón o sin él. Ver el cuerpo.
    private var filaSincronizar: some View {
        Text(L.t("Sincronizar ahora", "Sync now"))
            .font(.escalada(16, relativeTo: .body))
            // Un solo `foregroundStyle`, como `filaInvitar`.
            .foregroundStyle(motor.puedeSincronizar
                             ? AnyShapeStyle(Paleta.brand)
                             : AnyShapeStyle(.primary.opacity(0.7)))
            .frame(maxWidth: .infinity).frame(minHeight: Esp.altoBoton)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                // **La sincronización va aquí y no en Acceso y áreas.** Estaba
                // entre los permisos y las invitaciones, que no tienen nada que
                // ver: lo que responde es "¿mis datos están en algún sitio
                // además de este aparato?", que es la pregunta de los respaldos.
                //
                // Va la PRIMERA, y no junto a los borrados, porque es lo único
                // de esta pantalla que se hace a diario y no rompe nada.
                GrupoConf(titulo: L.t("SINCRONIZACIÓN", "SYNC"),
                          nota: L.t("Se sincroniza sola al abrir, al guardar y al reconectar. Aquí puedes forzarla a mano.",
                                    "Syncs automatically on open, save, and reconnect. Tap to force a manual sync.")) {
                    FilaConf(label: L.t("Estado", "Status"), valor: motor.estadoLegible)
                    Divider()
                    // "Sin subir" y no "último cambio": lo que le importa a
                    // quien mira esto es si algo suyo se quedó en el aparato,
                    // no cuántas filas viajaron la última vez.
                    FilaConf(label: L.t("Sin subir", "Not uploaded"),
                             valor: motor.pendientesLegible)
                    Divider()
                    // Sin nada que sincronizar no hay botón, hay una frase.
                    if motor.puedeSincronizar {
                        Button {
                            Task { await motor.sincronizar(reintentarLoAtascado: true) }
                        } label: { filaSincronizar }
                        .buttonStyle(.plain)
                    } else {
                        filaSincronizar
                    }
                }

                HeroCard(seccion: .zona)

                // Advertencia + respaldar
                GrupoConf(nota: error) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(L.t("Antes de tocar nada", "Before doing anything"))
                            .font(.escalada(17, weight: .bold, relativeTo: .body))
                        Text(Respaldo.ultimo == nil
                             ? L.t("Un respaldo tarda unos segundos y es lo único que puede devolver lo que se pierda. Todavía no has hecho ninguno desde este aparato.",
                                   "A backup takes a few seconds and is the only thing that can restore lost data. You haven't made one from this device yet.")
                             : L.t("Un respaldo tarda unos segundos y es lo único que puede devolver lo que se pierda.",
                                   "A backup takes a few seconds and is the only thing that can restore lost data."))
                            .font(.escalada(14.5, relativeTo: .subheadline)).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, Esp.pantalla).padding(.vertical, 18)
                    Divider()
                    Button { Task { await respaldar() } } label: {
                        HStack(spacing: 8) {
                            Text(trabajando
                                 ? L.t("Preparando…", "Preparing…")
                                 : L.t("Respaldar ahora", "Backup now"))
                                .font(.escalada(17, weight: .semibold, relativeTo: .body))
                                .foregroundStyle(trabajando ? .secondary : Paleta.brand)
                            if trabajando { ProgressView() }
                        }
                        .frame(maxWidth: .infinity).frame(minHeight: Esp.altoBoton)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(trabajando)
                }

                // Respaldos
                GrupoConf(titulo: L.t("RESPALDOS", "BACKUPS"),
                          nota: L.t("El respaldo lleva la base entera y los recibos del banco, y se guarda donde tú elijas: Archivos, iCloud o cualquier app. Los CSV son para abrirlos en una hoja de cálculo.",
                                    "The backup includes the whole database and bank receipts, and is saved wherever you choose: Files, iCloud, or any app. The CSVs are for opening in a spreadsheet.")) {
                    // "Preparado" y no "guardado": el sistema no le dice a la
                    // app si quien compartió llegó a elegir dónde ponerlo.
                    FilaConf(label: L.t("Último respaldo preparado", "Last backup prepared"),
                             valor: ultimo)
                    Divider()
                    FilaConf(label: L.t("Exportar movimientos (CSV)", "Export transactions (CSV)"),
                             valorColor: Paleta.brand, chevron: true,
                             accion: { Task { await exportar(.movimientos) } })
                    Divider()
                    FilaConf(label: L.t("Exportar aportantes (CSV)", "Export contributors (CSV)"),
                             valorColor: Paleta.brand, chevron: true,
                             accion: { Task { await exportar(.aportantes) } })
                }

                // Mantenimiento
                GrupoConf(titulo: L.t("MANTENIMIENTO", "MAINTENANCE"),
                          nota: L.t("Lo que se borra queda marcado y sigue ocupando sitio: es lo que permite que la baja se propague a los demás aparatos. Al liberar espacio se va de verdad lo que lleve más de \(Compactacion.diasParaPurgar) días borrado y ya haya subido. Los apuntes del Registro nunca se tocan.",
                                    "Deleted items stay marked and keep taking space: that's what lets the deletion propagate to other devices. Freeing space permanently removes what has been deleted for more than \(Compactacion.diasParaPurgar) days and has already been uploaded. Log entries are never touched.")) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(L.t("Espacio en este aparato", "Storage on this device"))
                            .font(.escalada(16, relativeTo: .body))
                        // **«Midiendo…» no puede quedarse puesto para
                        // siempre.** `Compactacion.medir()` devuelve `nil` en
                        // dos casos que no se parecen: aún no ha terminado, o
                        // la base no se pudo abrir y no hay nada que medir.
                        // La del teléfono ya lo distinguía
                        // (`IPhoneAjustesView:1540`); esta no, y se quedaba
                        // midiendo indefinidamente con la base caída.
                        if let caida = BaseLocal.caida {
                            // Rojo solo cuando NADA se guarda; la base
                            // empezada de cero sí guarda, así que es aviso.
                            let enMemoria: Bool = { if case .enMemoria = caida.que { return true }; return false }()
                            Text(Self.explicacion(de: caida.que))
                                .font(.escalada(13.5, relativeTo: .footnote))
                                .foregroundStyle(enMemoria ? Paleta.negativo : Paleta.aviso)
                                .fixedSize(horizontal: false, vertical: true)
                            // El error tal cual, para quien pueda hacer algo
                            // con él. No se traduce: es lo que dijo SQLite.
                            Text(caida.motivo)
                                .font(.escalada(11.5, relativeTo: .caption2).monospaced())
                                .foregroundStyle(.tertiary).textSelection(.enabled)
                        } else {
                            Text(estadoBase?.resumen ?? L.t("Midiendo…", "Measuring…"))
                                .font(.escalada(13.5, relativeTo: .footnote)).foregroundStyle(.tertiary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if let e = estadoBase, e.filasPurgables > 0 {
                            Button { confirmarPurgar = true } label: {
                                Text(L.t("Liberar espacio", "Free up space"))
                                    .font(.escalada(15, relativeTo: .subheadline)).foregroundStyle(Paleta.brand)
                            }
                            .buttonStyle(.plain)
                            .disabled(trabajando)
                            .padding(.top, 4)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Esp.pantalla).padding(.vertical, 14)
                }

                // Restaurar
                GrupoConf {
                    HStack(spacing: 14) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(L.t("Restaurar un respaldo", "Restore a backup"))
                                .font(.escalada(16, relativeTo: .body)).foregroundStyle(.primary)
                            Text(L.t("Reemplaza todo lo capturado después de la fecha del respaldo.",
                                     "Replaces everything captured after the backup date."))
                                .font(.escalada(13.5, relativeTo: .footnote)).foregroundStyle(.tertiary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer()
                        Button { eligiendoRespaldo = true } label: {
                            Text(L.t("Elegir un archivo…", "Choose a file…"))
                                .font(.escalada(15, relativeTo: .subheadline)).foregroundStyle(Paleta.brand)
                        }
                        .buttonStyle(.plain)
                        .disabled(trabajando)
                    }
                    .padding(.horizontal, Esp.pantalla).padding(.vertical, 14)
                }

                // Borrar datos
                GrupoConf {
                    Button(role: .destructive) { confirmarReinicio = true } label: {
                        HStack {
                            Text(L.t("Borrar datos de este iPad", "Erase data from this iPad"))
                                .font(.escalada(16, relativeTo: .body)).foregroundStyle(Paleta.negativo)
                            Spacer()
                        }
                        .frame(minHeight: Esp.altoFila).padding(.horizontal, Esp.pantalla)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(trabajando)
                    Text(L.t("Borra solo la copia de este aparato; lo que ya se sincronizó sigue en el servidor de la iglesia y vuelve a bajar en cuanto alguien entre.",
                             "It erases only this device's copy; anything already synced stays on the church server and comes back down as soon as someone signs in."))
                        .font(.escalada(12.5, relativeTo: .caption1)).foregroundStyle(.tertiary)
                        .padding(.horizontal, Esp.pantalla).padding(.bottom, 14)
                }
            }
            .padding(Esp.panel)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .background(Color(.systemGroupedBackground))
        .scrollEdgeEffectStyle(.soft, for: .all)
        .task { estadoBase = await Compactacion.medir() }
        .sheet(item: $paquete) { CompartirArchivo(url: $0) }
        .sheet(item: $csvMovimientos) { CompartirArchivo(url: $0) }
        .sheet(item: $csvAportantes) { CompartirArchivo(url: $0) }
        .fileImporter(isPresented: $eligiendoRespaldo,
                      allowedContentTypes: [.zip]) { resultado in
            guard case .success(let url) = resultado else { return }
            Task { await inspeccionar(url) }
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
            Text(L.t("Se van de verdad \(estadoBase?.filasPurgables ?? 0) registros que llevan más de \(Compactacion.diasParaPurgar) días borrados y ya subieron. No se pueden recuperar ni desde otro aparato.",
                     "\(estadoBase?.filasPurgables ?? 0) records deleted for more than \(Compactacion.diasParaPurgar) days and already uploaded will be permanently removed. They can't be recovered, not even from another device."))
        }
        .alert(L.t("Borrar datos de este iPad", "Erase data from this iPad"),
               isPresented: $confirmarReinicio) {
            Button(L.t("Cancelar", "Cancel"), role: .cancel) {}
            Button(L.t("Borrar", "Erase"), role: .destructive) {
                Task { await reiniciar() }
            }
        } message: {
            Text(L.t("Este aparato queda como recién instalado y se cierra la sesión. Lo que está en el servidor NO se borra.",
                     "This device is left as newly installed and the session is closed. What's on the server is NOT deleted."))
        }
        .alert(L.t("Listo", "Done"), isPresented: .init(get: { hecho != nil },
                                                        set: { if !$0 { hecho = nil } })) {
            Button("OK", role: .cancel) { hecho = nil }
        } message: {
            if let hecho { Text(hecho) }
        }
    }

    private func inspeccionar(_ url: URL) async {
        trabajando = true; error = nil
        do { porRestaurar = (url, try await Respaldo.inspeccionar(url)) }
        catch { self.error = error.localizedDescription }
        trabajando = false
    }

    private func restaurar(_ url: URL) async {
        porRestaurar = nil
        trabajando = true; error = nil
        do {
            let m = try await Respaldo.restaurar(url)
            hecho = L.t("Restaurado el respaldo de \(m.iglesia).",
                        "Restored the backup from \(m.iglesia).")
        } catch { self.error = error.localizedDescription }
        trabajando = false
        estadoBase = await Compactacion.medir()
    }

    private func purgar() async {
        trabajando = true; error = nil
        do {
            let r = try await Compactacion.purgar()
            hecho = r.bytesLiberados > 0
                ? L.t("Se fueron \(r.filas) registros y se liberaron \(Compactacion.legible(r.bytesLiberados)).",
                      "\(r.filas) records removed, \(Compactacion.legible(r.bytesLiberados)) freed.")
                : L.t("Se fueron \(r.filas) registros. El archivo no encogió: SQLite reutilizará ese hueco.",
                      "\(r.filas) records removed. The file didn't shrink: SQLite will reuse that space.")
        } catch { self.error = error.localizedDescription }
        trabajando = false
        estadoBase = await Compactacion.medir()
    }

    private func reiniciar() async {
        trabajando = true; error = nil
        do {
            try await BorradoMasivo.reinicioDeFabrica()
            await sesion?.cerrarSesion()
        } catch { self.error = error.localizedDescription }
        trabajando = false
    }

    private enum Exportacion { case movimientos, aportantes }

    private func respaldar() async {
        trabajando = true
        error = nil
        do {
            let url = try await Respaldo.crear()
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
            let todos = ((try? await repo.lista(tipo: .ingreso)) ?? [])
                + ((try? await repo.lista(tipo: .gasto)) ?? [])
            if todos.isEmpty {
                error = L.t("No hay movimientos que exportar.", "There are no transactions to export.")
            } else {
                csvMovimientos = ExportadorMovimientos.csv(todos)
            }
        case .aportantes:
            // `.todos`: un respaldo sin las bajas no es el padrón, es una foto
            // de los activos de hoy.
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

// MARK: - Fondos (F1 · F2, `docs/diseno-fondos/Fondos-F1-F2-*`)

/// La pastilla de tipo de un fondo. **Restringido lleva candado**: así no
/// depende solo del color (diseño, F1 nota 4). Libre, gris.
struct PastillaFondo: View {
    let restringido: Bool

    var body: some View {
        if restringido {
            Label(L.t("Restringido", "Restricted"), systemImage: "lock.fill")
                .labelStyle(.titleAndIcon)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .foregroundStyle(Paleta.morado)
                .padding(.horizontal, Esp.chip)
                .padding(.vertical, 3)
                .background(Paleta.morado.opacity(0.15), in: Capsule())
        } else {
            Pill(texto: L.t("Libre", "Unrestricted"))
        }
    }
}

/// **Ajustes › Fondos en el iPhone y el iPad (F1).** El total arriba, el
/// General siempre primero, la suma al pie con su check y los restringidos en
/// negativo avisados. Sin fondos, el estado vacío.
struct ListaFondosIOS: View {
    let puedeEscribir: Bool
    let alElegir: (Fondo) -> Void
    let alCrear: () -> Void

    @State private var vm = FondosViewModel.compartido
    @State private var verArchivados = false

    private var activos: [Fondo] { vm.fondos.filter(\.activo) }
    private var archivados: [Fondo] { vm.fondos.filter { !$0.activo } }
    private var negativos: [SaldoFondo] { vm.saldos.filter(\.restringidoEnNegativo) }

    var body: some View {
        List {
            if vm.fondos.isEmpty {
                Section { filaGeneral(subtitulo: L.t("Todo el dinero de la iglesia", "All of the church’s money")) }
                    header: { Text(L.t("Fondos", "Funds")).textCase(nil) }
                Section { vacio.listRowBackground(Color.clear) }
            } else {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(L.t("Saldo de tesorería", "Treasury balance"))
                            .font(.subheadline).foregroundStyle(.secondary)
                        Text(Money.saldo(vm.saldoTesoreria))
                            .font(.title.weight(.bold)).monospacedDigit()
                            .foregroundStyle(vm.saldoTesoreria < 0 ? Paleta.negativo : .primary)
                        Text(activos.count == 1 ? L.t("Repartido en 1 fondo", "Split across 1 fund")
                                                : L.t("Repartido en \(activos.count) fondos", "Split across \(activos.count) funds"))
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    .listRowBackground(Color.clear)
                }
                Section {
                    filaGeneral(subtitulo: L.t("Lo que no está apartado", "What isn’t set aside"))
                    ForEach(activos) { f in filaFondo(f) }
                    filaSuma
                } header: { Text(L.t("Fondos", "Funds")).textCase(nil) }

                ForEach(negativos) { s in
                    if let f = s.fondo {
                        Section {
                            Label {
                                // En negrita el fondo y la cifra. Era Markdown dentro de un
                            // `String`, y un `String` no se interpreta: salían los
                            // asteriscos (visto en el Mac el 31-oct).
                            (Text(L.t("\(f.nombre) está en \(Money.saldo(s.final)).", "\(f.nombre) is at \(Money.saldo(s.final)).")).bold()
                             + Text(L.t(" Es restringido: el dinero de otro fondo no debería cubrirlo.",
                                        " It’s restricted: money from another fund shouldn’t cover it.")))
                                .font(.subheadline)
                            } icon: {
                                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Paleta.aviso)
                            }
                            .listRowBackground(Paleta.avisoFill)
                        }
                    }
                }

                if !archivados.isEmpty {
                    Section {
                        Button { withAnimation { verArchivados.toggle() } } label: {
                            HStack {
                                Label(L.t("Archivados", "Archived"), systemImage: "archivebox")
                                    .foregroundStyle(.primary)
                                Spacer()
                                Text("\(archivados.count)").foregroundStyle(.secondary)
                                Image(systemName: verArchivados ? "chevron.down" : "chevron.right")
                                    .font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                            }
                        }
                        if verArchivados { ForEach(archivados) { f in filaFondo(f) } }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .task { await vm.cargarSaldos() }
        .refreshable { await vm.cargarSaldos() }
    }

    /// **El Fondo general va siempre primero, sin pastilla**, y no se abre: no
    /// se borra, ni se archiva, ni se renombra (F1 nota 2).
    private func filaGeneral(subtitulo: String) -> some View {
        FilaConCola {
            VStack(alignment: .leading, spacing: 2) {
                Text(L.t("Fondo general", "General fund"))
                Text(subtitulo).font(.footnote).foregroundStyle(.secondary)
            }
        } cola: {
            cifra(vm.saldo(nil)?.final ?? vm.saldoTesoreria)
        }
    }

    private func filaFondo(_ f: Fondo) -> some View {
        Button { alElegir(f) } label: {
            FilaConCola {
                VStack(alignment: .leading, spacing: 2) {
                    Text(f.nombre).foregroundStyle(.primary)
                    if let p = f.proposito, !p.isEmpty {
                        Text(p).font(.footnote).foregroundStyle(.secondary)
                    }
                }
            } cola: {
                HStack(spacing: 8) {
                    VStack(alignment: .trailing, spacing: 4) {
                        cifra(vm.saldo(f.id)?.final ?? f.saldoInicial)
                        PastillaFondo(restringido: f.restringido)
                    }
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// La suma al pie con su check. Si no cuadrara sería un fallo de Tamio, no
    /// de quien captura (F1 nota 3): por construcción siempre cuadra.
    private var filaSuma: some View {
        FilaConCola {
            VStack(alignment: .leading, spacing: 2) {
                Text(L.t("Suma de los fondos", "Sum of funds")).fontWeight(.semibold)
                HStack(spacing: 4) {
                    Image(systemName: "checkmark.circle.fill")
                    Text(L.t("Cuadra con el saldo de tesorería", "Matches the treasury balance"))
                }
                .font(.footnote).foregroundStyle(Paleta.brand)
            }
        } cola: {
            cifra(vm.saldos.reduce(0) { $0 + $1.final })
        }
        .listRowBackground(Color(.tertiarySystemFill))
    }

    private func cifra(_ c: Centavos) -> some View {
        Text(Money.saldo(c)).monospacedDigit()
            .foregroundStyle(c < 0 ? Paleta.negativo : .primary)
    }

    /// Mientras no haya fondos, nada más cambia en la app (F1 nota 6).
    private var vacio: some View {
        VStack(spacing: 10) {
            Image(systemName: "banknote").font(.system(size: 40)).foregroundStyle(.secondary)
            Text(L.t("Aparta dinero con nombre", "Set money aside by name")).font(.headline)
            Text(L.t("Un fondo guarda dinero para algo: el templo nuevo, las misiones, ayudar a una familia. El saldo de la iglesia no cambia: solo se reparte.",
                     "A fund holds money for something: the new building, missions, helping a family. The church’s balance doesn’t change; it’s only split."))
                .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            if puedeEscribir {
                Button(action: alCrear) {
                    Label(L.t("Crear el primer fondo", "Create the first fund"), systemImage: "plus")
                        .etiquetaSobreRelleno()
                }
                .buttonStyle(.borderedProminent).tint(Paleta.brand)
                .padding(.top, 6)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
    }
}

/// **La ficha de un fondo (F2)**, para crearlo (en hoja) o editarlo (empujada).
/// Rótulos a la izquierda (la regla de `FilaCampo`), Tipo en segmentado, la
/// apertura que se descuenta del General y las categorías que le llevan dinero.
struct FichaFondoIOS: View {
    /// nil = nuevo.
    let original: Fondo?
    let puedeEscribir: Bool
    let alTerminar: () -> Void

    @State private var vm = FondosViewModel.compartido
    @State private var nombre = ""
    @State private var proposito = ""
    @State private var restringido = false
    @State private var apertura = ""
    @State private var categorias: Set<String> = []
    @State private var eligiendo = false
    @State private var error: String?
    @State private var preguntandoBorrar = false
    /// C12f: la apertura de un fondo sale del General y mueve todos los meses.
    @State private var candado = CandadoDeMeses.compartido

    private var nuevo: Bool { original == nil }
    private var usos: Int { original.map { vm.usos[$0.id] ?? 0 } ?? 0 }
    private var saldoHoy: Centavos { original.flatMap { vm.saldo($0.id)?.final } ?? 0 }
    private var nombreLimpio: String { nombre.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        Form {
            if puedeEscribir {
                Section {
                    FilaCampo(L.t("Nombre", "Name"), $nombre)
                    FilaCampo(L.t("Para qué", "Purpose"), $proposito)
                }
                Section {
                    Picker(L.t("Tipo", "Type"), selection: $restringido) {
                        Text(L.t("Libre", "Unrestricted")).tag(false)
                        Label(L.t("Restringido", "Restricted"), systemImage: "lock.fill").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                } header: { Text(L.t("Tipo", "Type")).textCase(nil) } footer: {
                    Text(restringido
                         ? L.t("El donante dijo para qué y no se puede usar en otra cosa. Tamio avisa si un gasto lo deja en negativo.",
                               "The donor said what it’s for and it can’t be used for anything else. Tamio warns you if an expense takes it below zero.")
                         : L.t("La junta lo apartó y puede cambiar de idea.", "The board set it aside and can change its mind."))
                }
                Section {
                    LabeledContent(L.t("Saldo de apertura", "Opening balance")) {
                        TextField("$0.00", text: $apertura)
                            .multilineTextAlignment(.trailing)
                            .keyboardType(.decimalPad)
                            .foregroundStyle(candado.ultimo == nil ? .primary : .secondary)
                    }
                    .disabled(candado.ultimo != nil)
                } footer: {
                    Text(L.t("Lo que este fondo ya tenía antes de usar Tamio. Se descuenta del Fondo general.",
                             "What this fund already had before using Tamio. It’s taken from the general fund."))
                }
                if candado.ultimo != nil { Section { FranjaApertura().filaSuelta() } }
            } else {
                Section {
                    LabeledContent(L.t("Nombre", "Name"), value: nombre)
                    LabeledContent(L.t("Para qué", "Purpose"), value: proposito)
                    LabeledContent(L.t("Tipo", "Type"),
                                   value: restringido ? L.t("Restringido", "Restricted") : L.t("Libre", "Unrestricted"))
                    LabeledContent(L.t("Saldo de apertura", "Opening balance"), value: apertura)
                }
            }

            Section {
                ForEach(categorias.sorted(), id: \.self) { c in
                    Text(Catalogos.etiquetaDeCategoria(c))
                }
                if puedeEscribir {
                    Button(L.t("Elegir categorías…", "Choose categories…")) { eligiendo = true }
                        .foregroundStyle(Paleta.brand)
                }
            } header: {
                Text(L.t("Categorías que le llevan dinero", "Categories that feed it")).textCase(nil)
            } footer: {
                Text(L.t("Un ingreso o gasto de estas categorías entra a este fondo sin preguntar. En cada movimiento se puede cambiar.",
                         "Income or expenses in these categories go to this fund automatically. You can change it on each transaction."))
            }

            if let original, puedeEscribir {
                Section {
                    if usos == 0 {
                        Button(L.t("Borrar fondo", "Delete fund"), role: .destructive) { preguntandoBorrar = true }
                            .disabled(candado.ultimo != nil && original.saldoInicial != 0)
                    } else if original.activo {
                        Button { archivar(true) } label: {
                            Label(L.t("Archivar fondo", "Archive fund"), systemImage: "archivebox")
                        }
                        .disabled(saldoHoy != 0)
                    } else {
                        Button { archivar(false) } label: {
                            Label(L.t("Reactivar", "Reactivate"), systemImage: "arrow.uturn.backward")
                        }
                    }
                } footer: {
                    if usos > 0 && original.activo {
                        Text(L.t("Tiene \(usos) movimientos: no se borra, se archiva. Para archivarlo, el saldo tiene que quedar en $0.00; hoy tiene \(Money.saldo(saldoHoy)).",
                                 "It has \(usos) transactions, so it can’t be deleted, only archived. To archive it, its balance must be $0.00; today it’s \(Money.saldo(saldoHoy))."))
                    }
                }
            }

            if let error {
                Section { Text(error).foregroundStyle(Paleta.negativo) }
            }
        }
        .navigationTitle(nuevo ? L.t("Nuevo fondo", "New fund") : (original?.nombre ?? ""))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if nuevo {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L.t("Cancelar", "Cancel"), action: alTerminar)
                }
            }
            if puedeEscribir {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L.t("Guardar", "Save"), action: guardar)
                        .disabled(nombreLimpio.isEmpty)
                }
            }
        }
        .sheet(isPresented: $eligiendo) {
            NavigationStack {
                ElegirCategoriasFondo(fondo: original?.id, marcadas: $categorias)
            }
        }
        .confirmationDialog(L.t("¿Borrar este fondo?", "Delete this fund?"), isPresented: $preguntandoBorrar,
                            titleVisibility: .visible) {
            Button(L.t("Borrar fondo", "Delete fund"), role: .destructive) { borrar() }
            Button(L.t("Cancelar", "Cancel"), role: .cancel) {}
        }
        .onAppear(perform: rellenar)
    }

    private func rellenar() {
        guard let f = original else { return }
        nombre = f.nombre
        proposito = f.proposito ?? ""
        restringido = f.restringido
        apertura = f.saldoInicial == 0 ? "" : Money.fmt(f.saldoInicial)
        categorias = Set(vm.ligaduras.filter { $0.fondo == f.id }.map { Catalogos.categoriaGuardable($0.categoria) })
    }

    private func guardar() {
        let limpia = apertura.trimmingCharacters(in: .whitespaces)
        let centavos: Centavos
        if limpia.isEmpty { centavos = 0 } else if let c = Money.desdeTexto(limpia) { centavos = c } else {
            // Un cero silencioso en una cifra de dinero es peor que no aceptar el
            // texto: misma regla que la apertura de la iglesia.
            error = L.t("No se entiende el saldo de apertura.", "The opening balance isn’t a valid amount.")
            return
        }
        var f = original ?? Fondo(nombre: nombreLimpio, orden: (vm.fondos.map(\.orden).max() ?? 0) + 1)
        f.nombre = nombreLimpio
        let p = proposito.trimmingCharacters(in: .whitespaces)
        f.proposito = p.isEmpty ? nil : p
        f.restringido = restringido
        f.saldoInicial = centavos
        let fondo = f
        Task {
            do {
                try await vm.guardar(fondo, categorias: categorias)
                alTerminar()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    private func archivar(_ si: Bool) {
        guard var f = original else { return }
        f.activo = !si
        let fondo = f
        Task {
            do {
                try await vm.guardar(fondo, categorias: categorias)
                alTerminar()
            } catch { self.error = error.localizedDescription }
        }
    }

    private func borrar() {
        guard let f = original else { return }
        Task {
            do {
                try await vm.eliminar(f)
                await vm.cargarSaldos()
                alTerminar()
            } catch { self.error = error.localizedDescription }
        }
    }
}

/// **Las categorías que le llevan dinero a un fondo.** Una categoría lleva a un
/// solo fondo: si ya es de otro, la fila lo dice («Ahora va a Construcción») y
/// marcarla la cambia (F2 nota 9).
struct ElegirCategoriasFondo: View {
    let fondo: String?
    @Binding var marcadas: Set<String>
    @Environment(\.dismiss) private var cerrar
    @State private var vm = FondosViewModel.compartido

    var body: some View {
        List {
            seccion(.ingreso, L.t("Ingresos", "Income"))
            seccion(.gasto, L.t("Gastos", "Expenses"))
        }
        .listStyle(.insetGrouped)
        .navigationTitle(L.t("Categorías", "Categories"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) { Button(L.t("Listo", "Done")) { cerrar() } }
        }
    }

    private func seccion(_ tipo: TipoMovimiento, _ titulo: String) -> some View {
        Section {
            ForEach(Catalogos.categorias(tipo), id: \.self) { etiqueta in
                let clave = Catalogos.categoriaGuardable(etiqueta)
                let marcada = marcadas.contains(clave)
                Button {
                    if marcada { marcadas.remove(clave) } else { marcadas.insert(clave) }
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(etiqueta).foregroundStyle(.primary)
                            if !marcada, let otro = vm.fondoDe(categoria: clave), otro != fondo,
                               let nombre = vm.fondo(otro)?.nombre {
                                Text(L.t("Ahora va a \(nombre)", "Now goes to \(nombre)"))
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        if marcada { Image(systemName: "checkmark").foregroundStyle(Paleta.brand) }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(marcada ? .isSelected : [])
            }
        } header: { Text(titulo).textCase(nil) }
    }
}

/// **Configuración › Fondos en el iPad**: la lista en el panel derecho con «+»
/// en la barra; crear es una hoja de formulario, y tocar un fondo pone su
/// ficha en el mismo panel, no en otra hoja (F1 · F2 iPad y Mac, nota 2).
private struct SeccionFondos: View {
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?
    @State private var vm = FondosViewModel.compartido
    @State private var creando = false
    @State private var abierto: Fondo?

    private var puedeEscribir: Bool { Permisos.vigentes(sesion).escribe }

    var body: some View {
        Group {
            if let f = abierto {
                // Sin pila propia: la ficha usa la barra de Configuración, con
                // su «‹ Fondos» para volver a la lista en el mismo panel.
                FichaFondoIOS(original: f, puedeEscribir: puedeEscribir) { abierto = nil }
                    .id(f.id)
                    .toolbar {
                        ToolbarItem(placement: .navigation) {
                            Button { abierto = nil } label: {
                                Label(L.t("Fondos", "Funds"), systemImage: "chevron.backward")
                            }
                        }
                    }
            } else {
                ListaFondosIOS(puedeEscribir: puedeEscribir, alElegir: { abierto = $0 },
                               alCrear: { creando = true })
                    .toolbar {
                        // Vacío, el botón está en el centro (F1, «Vacío»).
                        if puedeEscribir && !vm.fondos.isEmpty {
                            ToolbarItem(placement: .primaryAction) {
                                Button { creando = true } label: { Image(systemName: "plus") }
                                    .accessibilityLabel(L.t("Nuevo fondo", "New fund"))
                            }
                        }
                    }
            }
        }
        .sheet(isPresented: $creando) {
            NavigationStack {
                FichaFondoIOS(original: nil, puedeEscribir: puedeEscribir) { creando = false }
            }
            .presentationSizing(.form)
        }
    }
}

// MARK: - El fondo al capturar (F3)

/// **La fila «Fondo» de la hoja de alta, la ficha y los recurrentes**, justo
/// debajo de Categoría y solo si la iglesia separa fondos (F3 nota 1). Viene
/// elegida por la categoría y lo dice («Por la categoría»); tocarla la fija.
/// En un gasto que deja un restringido por debajo de $0.00, el aviso con el
/// saldo que quedaría: avisa, no bloquea (nota 2).
struct FilaFondoIOS: View {
    @Binding var fondo: String?
    /// La persona eligió a mano: ya no se mueve al cambiar la categoría.
    @Binding var tocado: Bool
    let tipo: TipoMovimiento
    let monto: Centavos
    /// El movimiento que se edita, si es una edición: su importe ya cuenta en
    /// el saldo de hoy y no se resta dos veces.
    var original: Movimiento? = nil

    @State private var vm = FondosViewModel.compartido

    /// Los activos y, si el que lleva es uno archivado, ese también: si no,
    /// el selector lo enseñaría vacío.
    private var opciones: [Fondo] {
        vm.activos + vm.fondos.filter { !$0.activo && $0.id == fondo }
    }

    var body: some View {
        Picker(selection: Binding(get: { fondo ?? "" },
                                  set: { fondo = $0.isEmpty ? nil : $0; tocado = true })) {
            Text(L.t("Fondo general", "General fund")).tag("")
            ForEach(opciones) { f in
                // El candado en los restringidos (F3 nota 6): no depende del color.
                if f.restringido {
                    Label(f.nombre, systemImage: "lock.fill").tag(f.id)
                } else {
                    Text(f.nombre).tag(f.id)
                }
            }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(L.t("Fondo", "Fund"))
                if !tocado && fondo != nil {
                    Text(L.t("Por la categoría", "From the category"))
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .pickerStyle(.menu)
        if let aviso = vm.avisoRestringido(fondo: fondo, tipo: tipo, monto: monto, original: original) {
            Label {
                Text(aviso).font(.footnote)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Paleta.aviso)
            }
        }
    }
}

// MARK: - Ajustes › QuickBooks (Q2 · Q3) y la hoja de exportar (Q1 · Q5)

/// **Ajustes › QuickBooks en el iPhone y el iPad** (Q2 · Q3): Mapeo y
/// Exportaciones en un segmentado arriba. Lo que falta se ve sin buscar —la
/// palabra y el triángulo, no solo el color—, y un filtro deja solo eso.
struct QuickBooksAjustesIOS: View {
    enum Pestana: Hashable { case mapeo, exportaciones }

    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?
    @State private var vm = QuickBooksViewModel.compartido
    @State private var pestana: Pestana = .mapeo
    @State private var soloFaltan = false
    @State private var editando: FilaMapeoQB?
    @State private var abierta: ExportacionContable?
    @State private var preguntandoRestaurar = false

    private var puedeEscribir: Bool { Permisos.vigentes(sesion).escribe }

    var body: some View {
        List {
            Section {
                Picker("", selection: $pestana) {
                    Text(L.t("Mapeo", "Mapping")).tag(Pestana.mapeo)
                    Text(L.t("Exportaciones", "Exports")).tag(Pestana.exportaciones)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
            if pestana == .mapeo { mapeo } else { exportaciones }
        }
        .listStyle(.insetGrouped)
        .encabezadoNav("QuickBooks", vm.faltan > 0
                       ? L.t("\(vm.faltan) sin asignar", "\(vm.faltan) unassigned") : nil)
        .navigationBarTitleDisplayMode(.inline)
        .task { await vm.cargar() }
        .navigationDestination(item: $editando) { f in CuentaQBIOS(fila: f, puedeEscribir: puedeEscribir) }
        .navigationDestination(item: $abierta) { e in CambiosQBIOS(exportacion: e) }
        .confirmationDialog(L.t("¿Restaurar las sugerencias?", "Restore the suggestions?"),
                            isPresented: $preguntandoRestaurar, titleVisibility: .visible) {
            Button(L.t("Restaurar", "Restore")) { Task { await vm.restaurar() } }
        } message: {
            Text(L.t("Solo cambian las que siguen sugeridas. Las que alguien cambió a mano se quedan.",
                     "Only the ones still suggested change. Those someone changed by hand stay."))
        }
    }

    @ViewBuilder
    private var mapeo: some View {
        Section {
            HStack(spacing: 8) {
                chip(L.t("Todo", "All"), activo: !soloFaltan) { soloFaltan = false }
                chip(L.t("Solo lo que falta · \(vm.faltan)", "Only what’s missing · \(vm.faltan)"), activo: soloFaltan) {
                    soloFaltan = true
                }
                Spacer()
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
        }
        ForEach(GrupoMapeoQB.allCases) { g in
            let todas = vm.filas.filter { $0.grupo == g }
            let filas = soloFaltan ? todas.filter(\.falta) : todas
            Section {
                if g == .fondos {
                    Toggle(isOn: Binding(get: { vm.separarFondos },
                                         set: { v in Task { await vm.fijarSepararFondos(v) } })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L.t("Separar fondos con Class", "Separate funds with Class"))
                            Text(L.t("Necesita QuickBooks Online Plus o Advanced", "Needs QuickBooks Online Plus or Advanced"))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .tint(Paleta.brand)
                    .disabled(!puedeEscribir)
                }
                if soloFaltan && filas.isEmpty {
                    Label(L.t("Las \(todas.count) tienen cuenta", "All \(todas.count) have an account"), systemImage: "checkmark")
                        .foregroundStyle(.secondary)
                } else if g != .fondos || vm.separarFondos {
                    ForEach(filas) { f in
                        Button { editando = f } label: { filaMapeo(f) }.buttonStyle(.plain)
                    }
                }
            } header: {
                Text(g.titulo).textCase(nil)
            }
        }
        if puedeEscribir {
            Section {
                Button(L.t("Restaurar las sugerencias", "Restore the suggestions")) { preguntandoRestaurar = true }
                    .foregroundStyle(Paleta.brand)
            }
        }
    }

    private func filaMapeo(_ f: FilaMapeoQB) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                nombre(f)
                Spacer(minLength: 8)
                valor(f)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            }
            // Letra grande: el valor baja debajo del nombre (Q2 nota 9).
            VStack(alignment: .leading, spacing: 4) { nombre(f); valor(f) }
        }
        .contentShape(Rectangle())
    }

    private func nombre(_ f: FilaMapeoQB) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(f.etiqueta).foregroundStyle(f.archivada ? .secondary : .primary)
            if f.archivada {
                Text(L.t("Archivado", "Archived")).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func valor(_ f: FilaMapeoQB) -> some View {
        if f.falta {
            Label(L.t("Falta", "Missing"), systemImage: "exclamationmark.triangle")
                .foregroundStyle(Paleta.aviso).font(.subheadline.weight(.semibold))
        } else {
            Text(f.cuenta).foregroundStyle(.secondary).lineLimit(1)
        }
    }

    private func chip(_ t: String, activo: Bool, _ accion: @escaping () -> Void) -> some View {
        Button(action: accion) {
            Text(t).font(.subheadline.weight(activo ? .semibold : .regular))
                .foregroundStyle(activo ? Paleta.sobreRelleno : .primary)
                .padding(.horizontal, 14).padding(.vertical, 7)
                .background(activo ? Paleta.brand : Color(.secondarySystemGroupedBackground), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    /// Q3: por año, del más reciente al más viejo. La pastilla naranja dice
    /// cuántos movimientos cambiaron después.
    @ViewBuilder
    private var exportaciones: some View {
        if vm.exportaciones.isEmpty {
            Section {
                Text(L.t("Todavía no se ha exportado nada.", "Nothing has been exported yet."))
                    .foregroundStyle(.secondary)
            }
        }
        let porAnio = Dictionary(grouping: vm.exportaciones) { String($0.desde.prefix(4)) }
        ForEach(porAnio.keys.sorted(by: >), id: \.self) { anio in
            Section {
                ForEach(porAnio[anio] ?? []) { e in
                    Button { abierta = e } label: { filaExportacion(e) }.buttonStyle(.plain)
                }
            } header: { Text(anio).textCase(nil) }
        }
    }

    private func filaExportacion(_ e: ExportacionContable) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(QuickBooksAjustesIOS.periodo(e)).font(.body.weight(.medium))
                Text("\(e.forma.etiqueta) · " + (e.asientos == 1 ? L.t("1 asiento", "1 entry") : L.t("\(e.asientos) asientos", "\(e.asientos) entries")))
                    .font(.caption).foregroundStyle(.secondary)
                Text([e.creadaPor, e.creadaEn.flatMap(Fechas.desdeISO).map { Fechas.corta($0) }].compactMap { $0 }
                        .joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if let n = vm.cambios[e.id]?.count, n > 0 {
                Text(n == 1 ? L.t("1 cambió", "1 changed") : L.t("\(n) cambiaron", "\(n) changed"))
                    .font(.caption.weight(.semibold)).foregroundStyle(Paleta.aviso)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Paleta.avisoFill, in: Capsule())
            }
            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .contentShape(Rectangle())
    }

    static func periodo(_ e: ExportacionContable) -> String {
        let d = String(e.desde.prefix(7)), h = String(e.hasta.prefix(7))
        return d == h ? Fechas.periodoLegible(d) : "\(Fechas.periodoLegible(d)) – \(Fechas.periodoLegible(h))"
    }
}

/// **Una cuenta** (Q2): campo libre —el plan de cuentas es del contador— y,
/// debajo, las cuentas ya usadas para elegir de un toque.
struct CuentaQBIOS: View {
    let fila: FilaMapeoQB
    let puedeEscribir: Bool
    @Environment(\.dismiss) private var cerrar
    @State private var vm = QuickBooksViewModel.compartido
    @State private var cuenta = ""
    @FocusState private var enfocado: Bool

    private var subtitulo: String {
        switch fila.grupo {
        case .ingresos: return L.t("Categoría de ingreso", "Income category")
        case .gastos:   return L.t("Categoría de gasto", "Expense category")
        case .metodos:  return L.t("Método de pago", "Payment method")
        case .fondos:   return L.t("Fondo · Class", "Fund · Class")
        }
    }

    var body: some View {
        List {
            Section {
                if puedeEscribir {
                    TextField(fila.tipo == .fondo ? L.t("Escribe la Class…", "Type the class…")
                                                  : L.t("Escribe la cuenta…", "Type the account…"), text: $cuenta)
                        .focused($enfocado)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.words)
                        .submitLabel(.done)
                        .onSubmit { Task { await guardar() } }
                } else {
                    Text(cuenta.isEmpty ? "—" : cuenta)
                }
            } header: {
                Text(fila.tipo == .fondo ? L.t("Class de QuickBooks", "QuickBooks class")
                                         : L.t("Cuenta de QuickBooks", "QuickBooks account")).textCase(nil)
            } footer: {
                Text(L.t("Escríbela igual que en el plan de cuentas del contador. Para una subcuenta: Cuenta:Subcuenta.",
                         "Write it exactly as in the accountant’s chart of accounts. For a sub-account: Account:Sub-account."))
            }
            let usadas = (vm.cuentasUsadas + (fila.sugerencia.isEmpty ? [] : [fila.sugerencia]))
            let unicas = Array(Set(usadas)).sorted()
            if puedeEscribir && fila.tipo != .fondo && !unicas.isEmpty {
                Section {
                    ForEach(unicas, id: \.self) { c in
                        Button { cuenta = c } label: {
                            HStack {
                                Text(c).foregroundStyle(.primary)
                                Spacer()
                                if c == fila.sugerencia && !vm.cuentasUsadas.contains(c) {
                                    Text(L.t("sugerida", "suggested")).font(.caption).foregroundStyle(.secondary)
                                }
                                if c == cuenta { Image(systemName: "checkmark").foregroundStyle(Paleta.brand) }
                            }
                        }
                    }
                } header: {
                    Text(L.t("Ya usadas en Tamio", "Already used in Tamio")).textCase(nil)
                } footer: {
                    Text(L.t("Dos categorías pueden ir a la misma cuenta: en el resumen mensual se suman.",
                             "Two categories can go to the same account: in the monthly summary they’re added up."))
                }
            }
        }
        .listStyle(.insetGrouped)
        .encabezadoNav(fila.etiqueta, subtitulo)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if puedeEscribir {
                ToolbarItem(placement: .confirmationAction) {
                    Button { Task { await guardar() } } label: { Image(systemName: "checkmark") }
                        .buttonStyle(.glassProminent).tint(Paleta.brand)
                        .accessibilityLabel(L.t("Guardar", "Save"))
                }
            }
        }
        .onAppear { cuenta = fila.cuenta; enfocado = fila.falta && puedeEscribir }
    }

    private func guardar() async {
        await vm.guardar(fila, cuenta: cuenta)
        cerrar()
    }
}

/// **Lo que cambió después de exportar** (Q3): cada cambio con qué campo, de
/// qué a qué, cuándo y quién; la lista para el contador y «Ya se corrigió».
struct CambiosQBIOS: View {
    let exportacion: ExportacionContable
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?
    @State private var vm = QuickBooksViewModel.compartido

    private var lista: [CambioDespues] { vm.cambios[exportacion.id] ?? [] }

    var body: some View {
        List {
            Section {
                LabeledContent(L.t("Forma", "Format"), value: exportacion.forma.etiqueta)
                LabeledContent(L.t("Asientos", "Entries"), value: "\(exportacion.asientos)")
                LabeledContent(L.t("Movimientos", "Transactions"), value: "\(exportacion.movimientos)")
                if let quien = exportacion.creadaPor { LabeledContent(L.t("La hizo", "Made by"), value: quien) }
                if let cuando = exportacion.creadaEn.flatMap(Fechas.desdeISO) {
                    LabeledContent(L.t("Cuándo", "When"), value: Fechas.corta(cuando))
                }
                if let a = exportacion.archivo { LabeledContent(L.t("Archivo", "File"), value: a) }
            }
            Section {
                if lista.isEmpty {
                    Text(exportacion.cambiosVistosEn == nil
                         ? L.t("Nada cambió después de exportarlo.", "Nothing changed after it was exported.")
                         : L.t("Los cambios ya se corrigieron en QuickBooks.", "The changes were already fixed in QuickBooks."))
                        .foregroundStyle(.secondary)
                }
                ForEach(lista) { c in
                    VStack(alignment: .leading, spacing: 3) {
                        Text((c.tipo == .ingreso ? L.t("Ingreso", "Income") : L.t("Gasto", "Expense"))
                             + " \(c.folio) · \(Catalogos.etiquetaDeCategoria(c.categoria))").font(.body.weight(.medium))
                        Text(c.evento.texto + (c.evento.cuando.map { " · " + Fechas.corta($0) } ?? ""))
                            .font(.subheadline).foregroundStyle(.secondary)
                        if let d = c.evento.detalle { Text(d).font(.caption).foregroundStyle(.secondary) }
                    }
                }
            } header: {
                Text(L.t("Cambiaron después", "Changed afterwards")).textCase(nil)
            }
            if !lista.isEmpty {
                Section {
                    ShareLink(item: vm.textoCambios(exportacion)) {
                        Label(L.t("Mandar la lista al contador", "Send the list to the accountant"),
                              systemImage: "square.and.arrow.up")
                    }
                    Button { Task { await vm.marcarVistos(exportacion) } } label: {
                        Label(L.t("Ya se corrigió en QuickBooks", "Already fixed in QuickBooks"), systemImage: "checkmark")
                    }
                    .disabled(!Permisos.vigentes(sesion).escribe)
                }
            }
        }
        .listStyle(.insetGrouped)
        .encabezadoNav(QuickBooksAjustesIOS.periodo(exportacion), L.t("Exportación", "Export"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// **La hoja «Exportar para QuickBooks»** (Q1), o la primera vez (Q5), que
/// lleva al mapeo sin parecer un error. Ningún aviso impide exportar.
struct HojaExportarQBIOS: View {
    @Environment(\.dismiss) private var cerrar
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?
    @State private var vm = QuickBooksViewModel.compartido
    @State private var candado = CandadoDeMeses.compartido
    @State private var desde = ""
    @State private var hasta = ""
    @State private var forma: FormaExportacion = .resumen
    @State private var compartir: PaqueteCompartir?
    @State private var mapeando = false
    @State private var error: String?

    private var vista: VistaPreviaQB? {
        guard !desde.isEmpty, !hasta.isEmpty else { return nil }
        return vm.vistaPrevia(desde: min(desde, hasta), hasta: max(desde, hasta), forma: forma)
    }

    var body: some View {
        NavigationStack {
            Group {
                if vm.configurado { exportar } else { primeraVez }
            }
            .navigationTitle(L.t("Exportar para QuickBooks", "Export for QuickBooks"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { cerrar() } label: { Image(systemName: "xmark") }
                        .accessibilityLabel(L.t("Cerrar", "Close"))
                }
                if vm.configurado {
                    ToolbarItem(placement: .primaryAction) {
                        Button { mapeando = true } label: { Image(systemName: "gearshape") }
                            .accessibilityLabel(L.t("Mapeo", "Mapping"))
                    }
                }
            }
            .navigationDestination(isPresented: $mapeando) { QuickBooksAjustesIOS() }
        }
        .task {
            await vm.cargar()
            if desde.isEmpty { desde = vm.meses.first ?? Fechas.claveMes(Date()); hasta = desde }
        }
        .sheet(item: $compartir) { p in CompartirArchivos(urls: p.urls) }
    }

    /// Q5: dos frases de qué falta y un botón que lleva al mapeo.
    private var primeraVez: some View {
        ScrollView {
            VStack(spacing: 16) {
                Image(systemName: "arrow.up.doc").font(.system(size: 40)).foregroundStyle(.secondary).padding(.top, 40)
                Text(L.t("Primero, a qué cuenta va cada cosa", "First, which account each thing goes to"))
                    .font(.title2.weight(.bold)).multilineTextAlignment(.center)
                Text(L.t("Tu contador lleva las cuentas en QuickBooks Online. Dile a Tamio a qué cuenta de QuickBooks va cada categoría, cada método de pago y cada fondo. Se hace una vez y vale para toda la iglesia.",
                         "Your accountant keeps the books in QuickBooks Online. Tell Tamio which QuickBooks account each category, payment method and fund goes to. You do it once and it works for the whole church."))
                    .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                Button {
                    Task { await vm.preparar(); mapeando = true }
                } label: {
                    Text(L.t("Preparar el mapeo", "Prepare the mapping")).fontWeight(.semibold).frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent).tint(Paleta.brand).controlSize(.large)
                .disabled(!Permisos.vigentes(sesion).escribe)
                Text(L.t("Ya viene relleno con sugerencias en inglés. Solo revisa.",
                         "It comes filled in with suggestions in English. Just review."))
                    .font(.caption).foregroundStyle(.secondary)
                notaConexion.padding(.top, 12)
            }
            .padding(Esp.pantalla)
        }
        .background(Color(.systemGroupedBackground))
    }

    private var notaConexion: some View {
        Label {
            Text(L.t("No es una conexión. Tamio prepara un archivo y tú se lo mandas al contador. Tamio no entra en su cuenta de QuickBooks.",
                     "It isn’t a connection. Tamio prepares a file and you send it to your accountant. Tamio doesn’t sign in to their QuickBooks account."))
        } icon: { Image(systemName: "info.circle") }
        .font(.footnote).foregroundStyle(.secondary)
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var exportar: some View {
        List {
            Section {
                Picker(L.t("Desde", "From"), selection: $desde) {
                    ForEach(vm.meses, id: \.self) { Text(Fechas.periodoLegible($0)).tag($0) }
                }
                Picker(L.t("Hasta", "To"), selection: $hasta) {
                    ForEach(vm.meses, id: \.self) { Text(Fechas.periodoLegible($0)).tag($0) }
                }
            }
            Section {
                Picker(L.t("Forma", "Format"), selection: $forma) {
                    ForEach(FormaExportacion.allCases) { Text($0.etiqueta).tag($0) }
                }
                .pickerStyle(.segmented)
            } header: { Text(L.t("Forma", "Format")).textCase(nil) } footer: {
                Text(forma == .resumen
                     ? L.t("Un asiento por mes, con el total de cada categoría y fondo.",
                           "One entry per month, with the total for each category and fund.")
                     : L.t("Un asiento por movimiento, con su folio y su concepto.",
                           "One entry per transaction, with its folio and description."))
            }
            if let v = vista {
                Section {
                    LabeledContent(L.t("Ingresos", "Income")) {
                        Text(Money.fmt(v.ingresos)).foregroundStyle(Paleta.brand).monospacedDigit()
                    }
                    LabeledContent(L.t("Gastos", "Expenses")) {
                        Text(Money.fmt(v.gastos)).foregroundStyle(.primary).monospacedDigit()
                    }
                    LabeledContent(L.t("Asientos", "Entries"),
                                   value: L.t("\(v.asientos) · \(v.lineas.count) líneas", "\(v.asientos) · \(v.lineas.count) lines"))
                    if v.archivos.count > 1 {
                        LabeledContent(L.t("Archivos", "Files"), value: "\(v.archivos.count)")
                    }
                } header: { Text(L.t("Va en el archivo", "Goes in the file")).textCase(nil) }
                avisos(v)
                avisoSinCerrar
                Section {
                    Button { Task { await exportarYCompartir(v) } } label: {
                        Label(v.antes.isEmpty ? L.t("Exportar y compartir", "Export and share")
                                              : L.t("Exportar otra vez", "Export again"),
                              systemImage: "square.and.arrow.up")
                            .fontWeight(.semibold).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent).tint(Paleta.brand).controlSize(.large)
                    .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                    .disabled(v.lineas.isEmpty)
                }
                if let error { Section { Text(error).foregroundStyle(Paleta.negativo) } }
            }
        }
        .listStyle(.insetGrouped)
    }

    /// C16c: a partir del primer cierre, los meses del periodo que siguen
    /// abiertos. Tampoco impide.
    @ViewBuilder
    private var avisoSinCerrar: some View {
        let abiertos = vm.meses.filter { $0 >= min(desde, hasta) && $0 <= max(desde, hasta) && candado.linea($0)?.cerrado == false }.sorted()
        if let p = abiertos.first {
            Section {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(abiertos.count == 1 ? L.t("\(FechasCierre.Mes(p)) no está cerrado", "\(FechasCierre.Mes(p)) isn’t closed")
                             : L.t("\(abiertos.count) meses no están cerrados", "\(abiertos.count) months aren’t closed"))
                            .fontWeight(.semibold).foregroundStyle(Paleta.aviso)
                        Text(L.t("Si cambia algo después de exportar, el contador tendrá cifras viejas. Puedes exportar igual.",
                                 "If something changes after you export, your accountant will have old figures. You can still export."))
                            .font(.subheadline)
                    }
                } icon: { Image(systemName: "lock.open").foregroundStyle(Paleta.aviso) }
                .listRowBackground(Paleta.avisoFill)
                .accessibilityElement(children: .combine).accessibilityIdentifier("avisoSinCerrar")
            }
        }
    }

    /// Los avisos, en el orden del diseño (Q1 nota 4). Ninguno impide.
    @ViewBuilder
    private func avisos(_ v: VistaPreviaQB) -> some View {
        if let e = v.antes.first {
            aviso(L.t("\(QuickBooksAjustesIOS.periodo(e)) ya se exportó el \(e.creadaEn.flatMap(Fechas.desdeISO).map { Fechas.corta($0) } ?? "")\(e.creadaPor.map { " (\($0), \(e.forma.etiqueta.lowercased()))" } ?? ""). Si el contador lo sube otra vez, QuickBooks lo duplica y allí no se deshace.",
                      "\(QuickBooksAjustesIOS.periodo(e)) was exported on \(e.creadaEn.flatMap(Fechas.desdeISO).map { Fechas.corta($0) } ?? "")\(e.creadaPor.map { " (\($0), \(e.forma.etiqueta.lowercased()))" } ?? ""). If the accountant uploads it again, QuickBooks duplicates it and it can’t be undone there."))
        }
        if v.cambios > 0 {
            aviso(v.cambios == 1 ? L.t("1 movimiento de esos meses cambió después.", "1 transaction in those months changed afterwards.")
                                 : L.t("\(v.cambios) movimientos de esos meses cambiaron después.", "\(v.cambios) transactions in those months changed afterwards."))
        }
        if v.pendientes.cuantos > 0 {
            aviso(v.pendientes.cuantos == 1
                  ? L.t("1 pendiente no va (\(Money.fmt(v.pendientes.suma))). Apruébalo en Por revisar si debe ir.",
                        "1 pending doesn’t go (\(Money.fmt(v.pendientes.suma))). Approve it in To review if it should.")
                  : L.t("\(v.pendientes.cuantos) pendientes no van (\(Money.fmt(v.pendientes.suma))). Apruébalos en Por revisar si deben ir.",
                        "\(v.pendientes.cuantos) pending don’t go (\(Money.fmt(v.pendientes.suma))). Approve them in To review if they should."))
        }
        if !v.sinCuenta.isEmpty {
            aviso(L.t("Sin cuenta: \(v.sinCuenta.joined(separator: ", ")). Irán a «Uncategorized».",
                      "No account: \(v.sinCuenta.joined(separator: ", ")). They’ll go to “Uncategorized”."))
        }
        if !v.separarFondos && FondosViewModel.compartido.hayFondos {
            aviso(L.t("Sin Class, QuickBooks no separa los fondos.", "Without Class, QuickBooks doesn’t separate the funds."))
        }
    }

    private func aviso(_ t: String) -> some View {
        Section {
            Label(t, systemImage: "exclamationmark.triangle")
                .font(.subheadline).foregroundStyle(Paleta.aviso)
                .listRowBackground(Paleta.avisoFill)
        }
    }

    private func exportarYCompartir(_ v: VistaPreviaQB) async {
        do {
            let csv = try await vm.exportar(v, autor: sesion?.perfil.firma ?? "")
            compartir = PaqueteCompartir(urls: csv + vm.comoSubirlo(v))
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}
