import SwiftUI

/// **La barra lateral de la maqueta.**
///
/// Tres piezas de arriba abajo: la iglesia —que además es el botón de ir a
/// Configuración—, la navegación por grupos, y quién ha entrado.
struct BarraLateral: View {
    @Binding var seleccion: SeccionMac
    @State private var iglesia = ConfiguracionIglesiaViewModel.compartido
    @State private var revisar = RevisarViewModel.compartido
    @State private var cierre = CierreViewModel.compartido
    /// Qué grupos están plegados. Vacío al arrancar: todo abierto.
    @State private var plegados: Set<SeccionMac.Grupo.ID> = []
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?
    /// Banco solo aparece con un banco conectado; su número es Sin apuntar y,
    /// si el banco pide volver a entrar, un «!» naranja en su lugar.
    @State private var banco = BancoRepository.Estado(conexiones: [], cuentas: [])
    @State private var bancoCuenta = 0
    @State private var fondos = FondosViewModel.compartido
    @State private var presupuesto = PresupuestoViewModel.compartido

    var body: some View {
        VStack(spacing: 0) {
            cabeceraIglesia
            lista
            Divider()
            pie
        }
        .task { await revisar.cargar() }
        .task { leerBanco() }
        .task { await fondos.cargarSaldos() }
        // Sin entrar en la sección: la insignia dice que hay un mes por cerrar.
        .task(id: visibles.contains(.cierre)) { if visibles.contains(.cierre) { await cierre.cargar() } }
        .task { await presupuesto.cargar() }
        .onReceive(NotificationCenter.default.publisher(for: BancoRepository.cambio)) { _ in leerBanco() }
        // La ventana arranca en Inicio, que la secretaria no tiene; y un
        // cambio de rol o del padrón del tesorero puede dejarla fuera de donde
        // está.
        .onChange(of: visibles, initial: true) { corregirSeleccion() }
        .onChange(of: seleccion) { corregirSeleccion() }
    }

    // MARK: - La iglesia

    private var cabeceraIglesia: some View {
        Button { seleccion = .config } label: {
            HStack(spacing: 10) {
                Text(iglesia.config.iniciales)
                    .font(.sistema(size: 13, weight: .bold))
                    .foregroundStyle(Paleta.sobreRelleno)
                    .frame(width: Letra.pt(34), height: Letra.pt(34))
                    .background(Paleta.brand, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text(nombreIglesia)
                        .font(.sistema(size: 13.5, weight: .semibold))
                        .lineLimit(1)
                    // El lugar, solo si está puesto. **Una línea que dice "·"
                    // y nada más es peor que no tener línea**: parece que algo
                    // no cargó.
                    if !lugar.isEmpty {
                        Text(lugar)
                            .font(.sistema(size: 11.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.sistema(size: 10, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 14)
            .padding(.top, 2)
            .padding(.bottom, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L.t("\(nombreIglesia), ir a Configuración",
                                "\(nombreIglesia), go to Settings"))
    }

    private var nombreIglesia: String {
        let n = iglesia.config.nombre.trimmingCharacters(in: .whitespaces)
        return n.isEmpty ? L.t("Tu iglesia", "Your church") : n
    }

    /// "Austin, TX" con lo que haya. Si no hay ciudad ni estado, cadena vacía.
    private var lugar: String {
        [iglesia.config.ciudad, iglesia.config.estado]
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: ", ")
    }

    /// Con banco conectado y si a este rol le toca (`Permisos.veBanco`).
    private var veBanco: Bool { banco.hayBanco && Permisos.vigentes(sesion).veBanco }

    /// Las secciones que le tocan a quien ha entrado (`SeccionMac.visible`).
    private var visibles: [SeccionMac] {
        let p = Permisos.vigentes(sesion)
        return SeccionMac.allCases.filter { $0.visible(p) }
    }

    private func leerBanco() {
        banco = BancoRepository.estado()
        bancoCuenta = BancoRepository.contador()
        if !veBanco, seleccion == .banco { seleccion = SeccionMac.inicial(Permisos.vigentes(sesion)) }
    }

    /// Si lo elegido no le toca, a donde arranca su rol. Banco, sin mirar si
    /// hay uno conectado: eso lo corrige `leerBanco`, que es quien lo sabe.
    private func corregirSeleccion() {
        let p = Permisos.vigentes(sesion)
        if !seleccion.visible(p) { seleccion = SeccionMac.inicial(p) }
    }

    // MARK: - La navegación

    private var lista: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 1) {
                ForEach(SeccionMac.Grupo.allCases) { grupo in
                    let secciones = SeccionMac.del(grupo).filter {
                        $0 == .banco ? veBanco : $0 == .fondos ? fondos.hayFondos && visibles.contains($0) : visibles.contains($0)
                    }
                    if !secciones.isEmpty {
                        if let titulo = grupo.titulo {
                            cabeceraGrupo(titulo, grupo: grupo)
                        }
                        if !plegados.contains(grupo.id) {
                            ForEach(secciones) { fila($0) }
                        }
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 8)
        }
    }

    private func cabeceraGrupo(_ titulo: String, grupo: SeccionMac.Grupo) -> some View {
        let plegado = plegados.contains(grupo.id)
        return Button {
            withAnimation(.easeOut(duration: 0.15)) {
                if plegado { plegados.remove(grupo.id) } else { plegados.insert(grupo.id) }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "chevron.down")
                    .font(.sistema(size: 9, weight: .heavy))
                    .rotationEffect(.degrees(plegado ? -90 : 0))
                Text(titulo)
                    .font(.sistema(size: 11, weight: .bold))
                    .kerning(0.6)
                Spacer(minLength: 0)
            }
            .foregroundStyle(.secondary)
            .padding(.top, 14)
            .padding(.bottom, 4)
            .padding(.horizontal, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func fila(_ s: SeccionMac) -> some View {
        let activa = seleccion == s
        return Button { seleccion = s } label: {
            HStack(spacing: 10) {
                Image(systemName: s.icono)
                    .font(.sistema(size: 13))
                    .frame(width: Letra.pt(15))
                Text(s.titulo)
                    .font(.sistema(size: 13, weight: activa ? .semibold : .regular))
                    .lineLimit(1)
                Spacer(minLength: 0)
                if s == .banco, banco.pideLogin != nil {
                    Text("!")
                        .font(.sistema(size: 11, weight: .heavy))
                        .foregroundStyle(Paleta.sobreRelleno)
                        .frame(width: Letra.pt(18), height: Letra.pt(18))
                        .background(Paleta.aviso, in: Circle())
                } else if s == .banco, bancoCuenta > 0 {
                    Text("\(bancoCuenta)")
                        .font(.sistema(size: 11, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 1)
                        .background(Color.primary.opacity(0.08), in: Capsule())
                }
                // Los restringidos en negativo, en naranja y sin cápsula: no es
                // algo por hacer y se va solo al volver a $0.00 (F4 nota 6).
                // Las categorías de gasto que se pasaron en el año, en rojo; no
                // sale si es 0 (P1 nota 5).
                if s == .presupuesto, presupuesto.sePasaronEnElAnio > 0 {
                    Text("\(presupuesto.sePasaronEnElAnio)")
                        .font(.sistema(size: 11, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Paleta.negativo)
                        .help(L.t("Categorías que se pasaron del presupuesto", "Categories over budget"))
                }
                if s == .fondos, !fondos.enNegativo.isEmpty {
                    Text("\(fondos.enNegativo.count)")
                        .font(.sistema(size: 11, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Paleta.aviso)
                        .help(L.t("Fondos restringidos en negativo", "Restricted funds below zero"))
                }
                // Un mes por cerrar o uno que espera su firma: nunca pasa de 1.
                if s == .cierre, let n = cierre.insignia {
                    Text("\(n)")
                        .font(.sistema(size: 11, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Paleta.sobreRelleno)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 1)
                        .background(Paleta.aviso, in: Capsule())
                }
                if s == .porRevisar, revisar.porRevisarCount > 0 {
                    Text("\(revisar.porRevisarCount)")
                        .font(.sistema(size: 11, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Paleta.sobreRelleno)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 1)
                        .background(Paleta.negativo, in: Capsule())
                }
            }
            .foregroundStyle(activa ? Paleta.brand : Color.primary)
            .padding(.horizontal, 8)
            .frame(height: Letra.pt(30))
            .background(activa ? Paleta.brandFill : .clear,
                        in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // **Sin el ⌘1…⌘9 escrito al lado** (handoff 9, 8a–8m: «sin atajos
        // visibles, siguen en el menú»). Viven en el menú Ir de
        // `ComandosTamio`, que es donde un Mac los enseña.
    }

    // MARK: - Quién ha entrado

    private var pie: some View {
        HStack(spacing: 9) {
            Text(sesion?.perfil.iniciales ?? "—")
                .font(.sistema(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: Letra.pt(28), height: Letra.pt(28))
                .background(.quaternary, in: Circle())
            VStack(alignment: .leading, spacing: 1) {
                Text(sesion?.perfil.firma ?? L.t("Sin sesión", "Signed out"))
                    .font(.sistema(size: 12.5, weight: .medium))
                    .lineLimit(1)
                Text(rolEscrito)
                    .font(.sistema(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Circle()
                .fill(sesion == nil ? Color.secondary : Paleta.brand)
                .frame(width: Letra.pt(8), height: Letra.pt(8))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }

    private var rolEscrito: String {
        guard let rol = sesion?.perfil.rol else {
            return L.t("Nadie ha entrado todavía", "Nobody signed in yet")
        }
        switch rol {
        case .administrador: return L.t("Administrador", "Administrator")
        case .tesorero:      return L.t("Tesorero", "Treasurer")
        case .secretaria:    return L.t("Secretaría", "Secretary")
        }
    }
}
