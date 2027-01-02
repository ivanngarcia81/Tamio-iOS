import SwiftUI
import AppKit
import PDFKit

// MARK: - Configuración › Banco (M2, M3, M6, M10, M11)

/// **Configuración › Banco en la Mac** (handoff `Banco Mac`). Sin banco, la
/// tarjeta de «Compara los libros con el banco» en horizontal (M6); conectado,
/// la cabecera del banco y la asignación como tabla con menús (M3), con las
/// tarjetas en su propio grupo (M10). El tesorero y la secretaria ven los
/// menús como texto (M11).
///
/// **La Mac conecta en el navegador** (M2): el SDK de Plaid es solo de iPhone y
/// iPad. «Conectar banco…» abre Plaid en Safari y una hoja espera aquí,
/// preguntando a la función `banco` cada pocos segundos, hasta que termina.
struct SeccionBancoMac: View {
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?
    @State private var cfg = ConfiguracionIglesiaViewModel.compartido

    @State private var estado = BancoRepository.Estado(conexiones: [], cuentas: [])
    @State private var cuentasTamio: [String] = []
    @State private var metodosTarjeta: [String] = []
    @State private var trabajando = false
    @State private var actualizando = false
    @State private var error: String?
    @State private var aDesconectar: BancoConexionFila?
    @State private var nombrandoMetodo: BancoCuentaFila?
    @State private var nombrandoCuenta: BancoCuentaFila?
    @State private var cuentaNueva = ""
    @State private var metodoNuevo = ""
    /// M2: la sesión de Plaid abierta en el navegador.
    @State private var enNavegador: SesionNavegador?
    @State private var pideSegundoFactor: BancoRepository.PedidoSegundoFactor?

    struct SesionNavegador: Identifiable {
        let linkToken: String
        let url: URL
        /// «Volver a entrar»: la conexión que pidió entrar otra vez.
        let conexion: String?
        var id: String { linkToken }
    }

    private var permisos: Permisos {
        Permisos(rol: sesion?.perfil.rol ?? .administrador, iglesia: cfg.config)
    }
    private var esAdmin: Bool { permisos.rol == .administrador && permisos.escribe }
    private var actualiza: Bool { permisos.rol != .secretaria }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if estado.hayBanco {
                // Uno solo: pide lo nuevo a todos los bancos a la vez.
                if actualiza {
                    HStack {
                        Spacer()
                        Button(actualizando ? L.t("Actualizando…", "Updating…") : L.t("Actualizar", "Update")) {
                            Task { await actualizar() }
                        }
                        .disabled(actualizando || trabajando)
                    }
                }
                ForEach(estado.activas, id: \.id) { c in conexion(c) }
            } else {
                sinBanco
            }
            if let error {
                Text(error).font(.sistema(size: 12.5)).foregroundStyle(Paleta.negativo)
            }
        }
        .task { await cargar() }
        .onReceive(NotificationCenter.default.publisher(for: BancoRepository.cambio)) { _ in
            Task { await cargar() }
        }
        .sheet(item: $pideSegundoFactor) { p in
            HojaAltaSegundoFactor(motivo: BancoRepository.motivoSegundoFactor) {
                Task {
                    try? await Task.sleep(nanoseconds: 500_000_000)
                    await conectar(volviendo: p.volviendo)
                }
            }
        }
        .sheet(item: $enNavegador) { s in
            HojaNavegadorBanco(sesion: s) { resultado in
                enNavegador = nil
                if resultado == false {
                    error = L.t("Se cerró Plaid sin conectar el banco.", "Plaid was closed without connecting the bank.")
                }
                Task { await cargar() }
            }
        }
        .alert(aDesconectar.map { L.t("¿Desconectar \($0.institucion)?", "Disconnect \($0.institucion)?") } ?? "",
               isPresented: Binding(get: { aDesconectar != nil }, set: { if !$0 { aDesconectar = nil } }),
               presenting: aDesconectar) { c in
            Button(L.t("Desconectar", "Disconnect"), role: .destructive) {
                Task { await hacer { try await BancoRepository.desconectar(c) } }
            }
            Button(L.t("Cancelar", "Cancel"), role: .cancel) {}
        } message: { _ in
            let n = BancoRepository.emparejados(.init()).count + BancoRepository.sinApuntar(.init()).asentadas.count
            Text(L.t("Tamio deja de leer la cuenta. Las \(n) líneas ya traídas y sus parejas se quedan: son historia de los libros.",
                     "Tamio stops reading the account. The \(n) lines already brought in and their matches stay: they’re part of the books."))
        }
        .alert(L.t("Método de pago de la tarjeta", "Card payment method"),
               isPresented: Binding(get: { nombrandoMetodo != nil }, set: { if !$0 { nombrandoMetodo = nil } })) {
            TextField(L.t("Tarjeta de la iglesia", "Church card"), text: $metodoNuevo)
            Button(L.t("Asignar", "Assign")) {
                if let c = nombrandoMetodo { Task { await hacer { try await BancoRepository.asignar(c, a: metodoNuevo) } } }
            }
            Button(L.t("Cancelar", "Cancel"), role: .cancel) {}
        } message: {
            Text(L.t("El nombre con el que eliges esta tarjeta en cada gasto.", "The name you pick for this card on each expense."))
        }
        .alert(L.t("Cuenta en Tamio", "Account in Tamio"),
               isPresented: Binding(get: { nombrandoCuenta != nil }, set: { if !$0 { nombrandoCuenta = nil } })) {
            TextField(L.t("Cuenta de cheques", "Checking account"), text: $cuentaNueva)
            Button(L.t("Asignar", "Assign")) {
                let n = cuentaNueva.trimmingCharacters(in: .whitespaces)
                if let c = nombrandoCuenta, !Corte.esSinCuenta(n) {
                    Task { await hacer { try await BancoRepository.asignar(c, a: n) } }
                }
            }
            Button(L.t("Cancelar", "Cancel"), role: .cancel) {}
        } message: {
            Text(L.t("El nombre con el que eliges esta cuenta al apuntar un corte o un depósito.",
                     "The name you pick for this account when recording a count or a deposit."))
        }
    }

    private func cargar() async {
        estado = BancoRepository.estado()
        cuentasTamio = ((try? await repositorioDepositos().cuentas()) ?? []).filter { !Corte.esSinCuenta($0) }
        metodosTarjeta = BancoRepository.metodosDeTarjeta()
    }

    // MARK: M6 · sin banco

    private var sinBanco: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 18) {
                Image(systemName: "building.columns.fill")
                    .font(.sistema(size: 24, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: Letra.pt(56), height: Letra.pt(56))
                    .background(Color(nsColor: .systemGray), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(L.t("Compara los libros con el banco", "Compare the books with the bank"))
                            .font(.sistema(size: 18, weight: .bold))
                        Text(L.t("Conecta la cuenta de la iglesia y Tamio te enseña lo que no cuadra: lo que salió del banco sin apuntarse y lo apuntado que nunca llegó.",
                                 "Connect the church account and Tamio shows you what doesn’t match: what left the bank without being recorded, and what was recorded but never arrived."))
                            .font(.sistema(size: 13)).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    HStack(alignment: .top, spacing: 18) {
                        punto("eye", L.t("Solo lectura", "Read-only"),
                              L.t("Tamio ve la cuenta. No mueve dinero, no paga y no transfiere.",
                                  "Tamio sees the account. It doesn’t move money, pay or transfer."))
                        punto("lock", L.t("La contraseña no pasa por Tamio", "Your password never goes through Tamio"),
                              L.t("Se escribe en la ventana de Plaid, en el navegador.",
                                  "You type it in Plaid’s window, in the browser."))
                        punto("link", L.t("Se desconecta cuando quieras", "Disconnect whenever you want"),
                              L.t("Lo ya traído se queda en los libros.", "What was already brought in stays in the books."))
                    }
                    if esAdmin {
                        HStack(spacing: 12) {
                            Button { Task { await conectar() } } label: {
                                Text(L.t("Conectar banco…", "Connect bank…")).fontWeight(.semibold)
                            }
                            .buttonStyle(.borderedProminent).tint(Paleta.brand)
                            .disabled(trabajando)
                            Text(L.t("Se abre Plaid en el navegador. Cheques, ahorro y tarjeta de crédito.",
                                     "Plaid opens in the browser. Checking, savings and credit card."))
                                .font(.sistema(size: 12)).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .padding(22)
            .frame(maxWidth: .infinity, alignment: .leading)
            .tarjetaMac(16)
            Text(L.t("Solo el administrador conecta el banco.", "Only the administrator connects the bank."))
                .font(.sistema(size: 12)).foregroundStyle(.secondary)
                .padding(.horizontal, 4)
        }
    }

    private func punto(_ icono: String, _ titulo: String, _ texto: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icono)
                .font(.sistema(size: 12, weight: .semibold))
                .foregroundStyle(Paleta.brand)
                .frame(width: Letra.pt(28), height: Letra.pt(28))
                .background(Paleta.brandFill, in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(titulo).font(.sistema(size: 13, weight: .semibold))
                Text(texto).font(.sistema(size: 12)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: M3, M10 · conectado

    private func conexion(_ c: BancoConexionFila) -> some View {
        let cuentas = estado.cuentas.filter { $0.conexionId == c.id }
        let deposito = cuentas.filter { !$0.esTarjeta }
        let tarjetas = cuentas.filter(\.esTarjeta)
        let pideLogin = c.estado == "pide_login"
        return VStack(alignment: .leading, spacing: 14) {
            if pideLogin {
                HStack(alignment: .center, spacing: 14) {
                    (Text(L.t("\(c.institucion) pide que vuelvas a entrar. ", "\(c.institucion) needs you to sign in again. ")).bold()
                     + Text(L.t("Desde el \(BancoTextos.dia(c.sincronizadaEn, corto: true)) no llegan movimientos nuevos. Pasa cuando cambia la contraseña o el banco lo pide cada cierto tiempo.",
                                "No new transactions since \(BancoTextos.dia(c.sincronizadaEn, corto: true)). It happens when the password changes or the bank asks every so often.")))
                        .font(.sistema(size: 13))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    if esAdmin {
                        Button(L.t("Volver a entrar…", "Sign in again…")) { Task { await conectar(volviendo: c) } }
                            .buttonStyle(.borderedProminent).tint(Paleta.aviso)
                            .disabled(trabajando)
                    }
                }
                .padding(14)
                .background(Paleta.avisoFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 12) {
                    LogoBanco(conexion: c, lado: 36, radio: 8)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(c.institucion.isEmpty ? L.t("Banco", "Bank") : c.institucion)
                            .font(.sistema(size: 14, weight: .semibold))
                        Text(pideLogin ? L.t("Datos del \(BancoTextos.dia(c.sincronizadaEn, corto: true))",
                                             "Data from \(BancoTextos.dia(c.sincronizadaEn, corto: true))")
                                       : L.t("Actualizado \(BancoTextos.hace(c.sincronizadaEn))",
                                             "Updated \(BancoTextos.hace(c.sincronizadaEn))"))
                            .font(.sistema(size: 12))
                            .foregroundStyle(pideLogin ? Paleta.aviso : .secondary)
                    }
                    Spacer()
                    Text(L.t("Solo lectura · Tamio no mueve dinero", "Read-only · Tamio doesn’t move money"))
                        .font(.sistema(size: 12)).foregroundStyle(.secondary)
                }
                .padding(16)
                if !deposito.isEmpty {
                    Divider()
                    cabeceraTabla(L.t("Cuenta del banco", "Bank account"), L.t("Saldo", "Balance"),
                                  L.t("Disponible", "Available"), L.t("Cuenta en Tamio", "Tamio account"))
                    ForEach(deposito, id: \.id) { cuenta in
                        Divider()
                        filaCuenta(cuenta)
                    }
                }
                if !tarjetas.isEmpty {
                    Divider()
                    cabeceraTabla(L.t("Tarjeta de crédito", "Credit card"), L.t("Se debe", "Owed"),
                                  L.t("Crédito libre", "Available credit"), L.t("Método de pago en Tamio", "Tamio payment method"))
                    ForEach(tarjetas, id: \.id) { t in
                        Divider()
                        filaTarjeta(t)
                    }
                }
            }
            .tarjetaMac(14)
            Text(tarjetas.isEmpty
                 ? L.t("Sin asignar = no se compara. Se puede cambiar cuando quieras; las parejas ya hechas no se mueven.",
                       "Unassigned = not compared. You can change it anytime; matches already made don’t move.")
                 : L.t("Las tarjetas se asignan al método de pago que ya se elige en cada gasto: así sus cargos se emparejan con gastos pagados con esa tarjeta.",
                       "Cards are assigned to the payment method you already pick on each expense: that way their charges match expenses paid with that card."))
                .font(.sistema(size: 12)).foregroundStyle(.secondary)
                .padding(.horizontal, 4)
            Divider().padding(.top, 10)
            HStack {
                if let creada = c.creadaEn {
                    Text(esAdmin
                         ? L.t("Conectado por \(c.conectadaPor) el \(BancoTextos.dia(creada)). Solo el administrador conecta y desconecta.",
                               "Connected by \(c.conectadaPor) on \(BancoTextos.dia(creada)). Only the administrator connects and disconnects.")
                         : L.t("Conectado por \(c.conectadaPor) el \(BancoTextos.dia(creada)).",
                               "Connected by \(c.conectadaPor) on \(BancoTextos.dia(creada))."))
                        .font(.sistema(size: 12)).foregroundStyle(.secondary)
                }
                Spacer()
                if esAdmin {
                    Button(L.t("Desconectar banco…", "Disconnect bank…"), role: .destructive) { aDesconectar = c }
                        .foregroundStyle(Paleta.negativo)
                        .disabled(trabajando)
                }
            }
            if !esAdmin {
                Label(actualiza
                      ? L.t("Conectar, asignar y desconectar lo hace el administrador. Tú puedes actualizar y ver.",
                            "Connecting, assigning and disconnecting is done by the administrator. You can update and view.")
                      : L.t("Conectar, asignar y desconectar lo hace el administrador.",
                            "Connecting, assigning and disconnecting is done by the administrator."),
                      systemImage: "lock")
                    .font(.sistema(size: 12)).foregroundStyle(.secondary)
            }
        }
    }

    private func cabeceraTabla(_ a: String, _ b: String, _ c: String, _ d: String) -> some View {
        HStack(spacing: 12) {
            Text(a).frame(maxWidth: .infinity, alignment: .leading)
            Text(b).frame(width: Letra.pt(92), alignment: .trailing)
            Text(c).frame(width: Letra.pt(96), alignment: .trailing)
            Text(d).frame(width: Letra.pt(176), alignment: .leading)
        }
        .font(.sistema(size: 11.5, weight: .semibold))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 16).padding(.vertical, 7)
    }

    private func filaCuenta(_ c: BancoCuentaFila) -> some View {
        HStack(spacing: 12) {
            nombreCuenta(c, tipo: c.subtipo == "savings" ? L.t("Ahorro", "Savings") : L.t("Cheques", "Checking"))
            Text(Money.saldo(c.saldoActual ?? 0)).font(.sistema(size: 13, weight: .semibold)).monospacedDigit()
                .frame(width: Letra.pt(92), alignment: .trailing)
            Text(c.saldoDisponible.map(Money.saldo) ?? "—").font(.sistema(size: 13)).monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: Letra.pt(96), alignment: .trailing)
            asignacion(c).frame(width: Letra.pt(176), alignment: .leading)
        }
        .padding(.horizontal, 16).padding(.vertical, 9)
    }

    private func filaTarjeta(_ c: BancoCuentaFila) -> some View {
        let debe = c.saldoActual ?? 0
        return HStack(spacing: 12) {
            nombreCuenta(c, tipo: L.t("Crédito", "Credit"))
            Text(Money.saldo(debe)).font(.sistema(size: 13, weight: .semibold)).monospacedDigit()
                .frame(width: Letra.pt(92), alignment: .trailing)
            // Sin «corte», «pago mínimo» ni «vence»: son de un producto de Plaid
            // que no se contrató (decidido por Iván el 28-sep).
            Text(c.saldoLimite.map { Money.saldo($0 - debe) } ?? "—").font(.sistema(size: 13)).monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: Letra.pt(96), alignment: .trailing)
            asignacionTarjeta(c).frame(width: Letra.pt(176), alignment: .leading)
        }
        .padding(.horizontal, 16).padding(.vertical, 9)
    }

    /// El nombre arriba y el tipo debajo: en una línea, «Plaid Business
    /// Credit Card ••9999 · Crédito» no cabía en el panel y salía cortado.
    private func nombreCuenta(_ c: BancoCuentaFila, tipo: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(BancoTextos.nombre(c)).font(.sistema(size: 13, weight: .semibold))
                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
            Text(tipo).font(.sistema(size: 11.5)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func asignacion(_ c: BancoCuentaFila) -> some View {
        let actual = c.cuentaTamio?.isEmpty == false ? c.cuentaTamio! : nil
        if esAdmin {
            Picker("", selection: Binding(get: { actual ?? "" }, set: { v in
                if v == BancoRepository.otroNombre {
                    cuentaNueva = BancoRepository.nombrePropuesto(c)
                    nombrandoCuenta = c
                } else {
                    Task { await hacer { try await BancoRepository.asignar(c, a: v.isEmpty ? nil : v) } }
                }
            })) {
                Text(L.t("Sin asignar", "Unassigned")).tag("")
                ForEach(Array(Set(cuentasTamio + [actual].compactMap { $0 })).sorted(), id: \.self) { Text($0).tag($0) }
                Divider()
                Text(L.t("Otro nombre…", "Another name…")).tag(BancoRepository.otroNombre)
            }
            .labelsHidden()
            .disabled(trabajando)
        } else {
            Text(actual ?? L.t("Sin asignar", "Unassigned")).font(.sistema(size: 13))
                .foregroundStyle(actual == nil ? .secondary : .primary)
        }
    }

    @ViewBuilder
    private func asignacionTarjeta(_ c: BancoCuentaFila) -> some View {
        let actual = c.cuentaTamio?.isEmpty == false ? c.cuentaTamio! : nil
        if esAdmin {
            Menu(actual ?? L.t("Sin asignar", "Unassigned")) {
                ForEach(Array(Set(metodosTarjeta + [actual].compactMap { $0 })).sorted(), id: \.self) { m in
                    Button { Task { await hacer { try await BancoRepository.asignar(c, a: m) } } } label: {
                        if m == actual { Label(m, systemImage: "checkmark") } else { Text(m) }
                    }
                }
                Button(L.t("Otro nombre…", "Another name…")) {
                    metodoNuevo = L.t("Tarjeta de la iglesia", "Church card")
                    nombrandoMetodo = c
                }
                Divider()
                Button(L.t("Sin asignar", "Unassigned")) { Task { await hacer { try await BancoRepository.asignar(c, a: nil) } } }
            }
            .disabled(trabajando)
        } else {
            Text(actual ?? L.t("Sin asignar", "Unassigned")).font(.sistema(size: 13))
                .foregroundStyle(actual == nil ? .secondary : .primary)
        }
    }

    // MARK: Acciones

    private func hacer(_ trabajo: () async throws -> Void) async {
        trabajando = true
        error = nil
        do { try await trabajo() } catch { self.error = error.localizedDescription }
        trabajando = false
        await cargar()
    }

    private func actualizar() async {
        actualizando = true
        await hacer { try await BancoRepository.actualizar() }
        actualizando = false
    }

    /// M2: pide el enlace, abre Safari y deja la hoja esperando.
    private func conectar(volviendo: BancoConexionFila? = nil) async {
        if await BancoRepository.faltaSegundoFactor() {
            pideSegundoFactor = .init(volviendo: volviendo)
            return
        }
        await hacer {
            let e = try await BancoRepository.enlaceNavegador(conexion: volviendo?.id)
            abrirEnNavegador(e.url)
            enNavegador = SesionNavegador(linkToken: e.linkToken, url: e.url, conexion: volviendo?.id)
        }
    }
}

/// **M2 · «Termina de conectar en el navegador».** Hoja de la ventana, no
/// alerta: la persona se va a Safari y al volver tiene que encontrarla. Pregunta
/// cada 3 s a la función si la sesión de Plaid terminó; al terminar, se cierra
/// sola. «Cancelar» (esc) deja de esperar: el enlace de Plaid caduca solo.
struct HojaNavegadorBanco: View {
    let sesion: SeccionBancoMac.SesionNavegador
    /// `true` conectó, `false` se cerró sin banco, `nil` se canceló aquí.
    let alTerminar: (Bool?) -> Void
    @State private var error: String?

    var body: some View {
        VStack(spacing: 14) {
            ProgressView()
                .controlSize(.regular)
                .frame(width: Letra.pt(52), height: Letra.pt(52))
                .background(Paleta.brandFill, in: Circle())
            Text(L.t("Termina de conectar en el navegador", "Finish connecting in your browser"))
                .font(.sistema(size: 15, weight: .bold))
            Text(L.t("Se abrió Plaid en Safari. Escoge el banco y entra ahí; al terminar, vuelve y Tamio seguirá solo. Tamio nunca ve la contraseña.",
                     "Plaid opened in Safari. Pick the bank and sign in there; when you’re done, come back and Tamio will carry on. Tamio never sees the password."))
                .font(.sistema(size: 12.5)).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 4) {
                Text(L.t("¿No se abrió?", "Didn’t open?")).foregroundStyle(.secondary)
                Button(L.t("Abrir otra vez", "Open again")) { abrirEnNavegador(sesion.url) }
                    .buttonStyle(.link)
            }
            .font(.sistema(size: 12))
            if let error {
                Text(error).font(.sistema(size: 12)).foregroundStyle(Paleta.negativo)
                    .multilineTextAlignment(.center)
            }
            HStack {
                Spacer()
                Button(L.t("Cancelar", "Cancel")) { alTerminar(nil) }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(24)
        .frame(width: Letra.pt(440))
        .task { await esperar() }
    }

    private func esperar() async {
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            if Task.isCancelled { return }
            do {
                if let hecho = try await BancoRepository.terminoNavegador(sesion.linkToken, conexion: sesion.conexion) {
                    alTerminar(hecho)
                    return
                }
                error = nil
            } catch {
                // Un fallo suelto (sin red un momento) no corta la espera.
                self.error = error.localizedDescription
            }
        }
    }
}

// MARK: - La bandeja (M1, M5, M7, M8, M9, M10, M11)

/// **Banco · la bandeja de la Mac** (handoff `Banco Mac`). En el lenguaje de la
/// Mac: tabla en el centro e inspector a la derecha, y emparejar es trabajo de
/// escritorio, en lote y con teclado. ⏎ empareja con el sugerido marcado, ⌥⌘N
/// crea el movimiento con los datos del banco y ⌘⌫ marca «No es de los
/// libros»; en Emparejados, ⌫ deshace.
///
/// El inspector es propio de esta pantalla (no el de la ventana): lo que
/// enseña depende de la lista y de lo elegido, y es donde se trabaja.
struct PantallaBanco: View {
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?
    @Environment(EstadoVentana.self) private var ventana
    @State private var cfg = ConfiguracionIglesiaViewModel.compartido

    @State private var estado = BancoRepository.Estado(conexiones: [], cuentas: [])
    @State private var lista: Lista = .sinApuntar
    @State private var filtro = BancoRepository.Filtro(cuentaId: nil, mes: Self.mesAlAbrir)

    private static var mesAlAbrir: String {
        #if DEBUG
        // `-modoRevision.mes 2026-10`, como en Ingresos y Gastos.
        if ModoRevision.sinLogin, let m = UserDefaults.standard.string(forKey: "modoRevision.mes") { return m }
        #endif
        return Fechas.claveMes()
    }
    @State private var sinApuntar: [BancoLineaFila] = []
    /// «Tamio sugiere» de cada línea (8f), calculado una vez por lista y no
    /// en cada celda: buscar candidatos lee la base, y una tabla pinta muchas.
    @State private var sugerencias: [String: SugerenciaFila] = [:]
    @State private var pendientes: [BancoLineaFila] = []
    @State private var pagosTarjeta: [BancoLineaFila] = []
    @State private var sinLlegar: [BancoRepository.Apunte] = []
    @State private var emparejados: [BancoLineaFila] = []
    @State private var seleccion: Set<String> = []
    @State private var quien: Quien = .todos
    @State private var conexion: Conexion = .normal
    /// C12d: el mes cerrado en el que ya se contó la pareja que se quiso deshacer.
    @State private var parejaCerrada: String?
    @State private var fallosSeguidos = 0
    /// M12: las líneas de las que se crean movimientos (una o varias).
    @State private var creando: [BancoLineaFila]?
    /// La franja del resultado de una acción en lote (M12).
    @State private var resultado: Resultado?
    @State private var trabajando = false
    /// La conciliación impresa de «Emparejados», ya repartida en páginas.
    @State private var conciliacion: ConciliacionEnPDF?

    enum Lista: Hashable { case sinApuntar, sinLlegar, emparejados }
    enum Quien: Hashable { case todos, tamio, aMano }
    enum Conexion: Equatable { case normal, actualizando, sinInternet, fallo }

    struct Resultado: Equatable {
        let hechas: Int
        let total: Int
        let fallos: [String]
        let verbo: String
    }

    private var permisos: Permisos {
        Permisos(rol: sesion?.perfil.rol ?? .administrador, iglesia: cfg.config)
    }
    private var puedeEmparejar: Bool { permisos.rol != .secretaria && permisos.escribe }
    private var sinRed: Bool { conexion == .sinInternet }
    private var acciones: Bool { puedeEmparejar && !sinRed }

    var body: some View {
        VStack(spacing: 0) {
            barra
            if let franja = franjaConexion { franja }
            if let resultado { franjaResultado(resultado) }
            HStack(spacing: 0) {
                Group {
                    if estado.trayendo {
                        esqueleto
                    } else if todoCuadra {
                        todoCuadraVista
                    } else {
                        VStack(spacing: 0) {
                            if lista == .emparejados { filtroQuien }
                            tabla
                            pieTabla
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                Divider()
                inspector
                    .frame(width: Letra.pt(300))
                    .frame(maxHeight: .infinity, alignment: .top)
                    .background(Color(nsColor: .windowBackgroundColor))
            }
        }
        .background(Color.suelo)
        // La tabla nace en el ancho ideal de sus columnas; sin un ideal propio
        // la ventana se ensancha sola al entrar aquí.
        .frame(minWidth: 0, idealWidth: Letra.pt(900), maxWidth: .infinity, maxHeight: .infinity)
        .task { cargar() }
        .onChange(of: ventana.bancoLista, initial: true) { tomarLista() }
        .onChange(of: subtitulo, initial: true) { ventana.subtituloBanco = subtitulo }
        .onChange(of: puedeCrear, initial: true) { ventana.bancoPuedeCrear = puedeCrear }
        .onDisappear { ventana.bancoPuedeCrear = false }
        .onChange(of: ventana.recarga) { cargar() }
        .onReceive(NotificationCenter.default.publisher(for: BancoRepository.cambio)) { _ in cargar() }
        .onChange(of: lista) { seleccion = []; resultado = nil; elegirPrimeraSiHaceFalta() }
        // ⌥⌘N desde el menú Archivo: crear con la línea elegida (M12).
        .onChange(of: ventana.pidiendoAlta) { _, pide in
            guard pide else { return }
            ventana.pidiendoAlta = false
            let lineas = lineasElegidas.filter { !$0.pendiente }
            if acciones, lista == .sinApuntar, !lineas.isEmpty { creando = lineas }
        }
        .alert(parejaCerrada.map(FranjaMesCerradoMac.titulo) ?? "", isPresented: Binding(get: { parejaCerrada != nil }, set: { if !$0 { parejaCerrada = nil } })) {
            Button(L.t("Entendido", "OK"), role: .cancel) {}
        } message: { Text(parejaCerrada.map { FranjaMesCerradoMac.texto($0, .pareja) } ?? "") }
        .sheet(item: $conciliacion) { c in VistaPreviaConciliacionMac(hoja: c.hoja) }
        .sheet(item: Binding(get: { creando.map(LoteCrear.init) }, set: { if $0 == nil { creando = nil } })) { lote in
            HojaCrearDesdeBanco(lineas: lote.lineas) { hechas, fallos in
                creando = nil
                if lote.lineas.count > 1 || !fallos.isEmpty {
                    resultado = Resultado(hechas: hechas, total: lote.lineas.count, fallos: fallos,
                                          verbo: L.t("creados y emparejados", "created and matched"))
                }
                cargar()
            }
        }
    }

    private struct LoteCrear: Identifiable {
        let lineas: [BancoLineaFila]
        var id: String { lineas.map(\.id).joined() }
    }

    // MARK: Cargar

    private func cargar() {
        estado = BancoRepository.estado()
        let s = BancoRepository.sinApuntar(filtro)
        sinApuntar = s.asentadas
        pendientes = s.pendientes
        let emp = BancoRepository.emparejados(filtro)
        pagosTarjeta = emp.filter { $0.emparejadoTipo == "linea" && $0.monto > 0 && BancoRepository.cuenta($0.cuentaId)?.esTarjeta == true }
        emparejados = emp
        sinLlegar = BancoRepository.sinLlegar(filtro)
        let vivos = Set((sinApuntar + pendientes + pagosTarjeta + emparejados).map(\.id) + sinLlegar.map(\.id))
        seleccion = seleccion.intersection(vivos)
        elegirPrimeraSiHaceFalta()
    }

    /// **En «Sin apuntar» siempre hay una línea elegida**, si hay alguna
    /// asentada: la primera al entrar y la siguiente al emparejar o crear la
    /// que estaba. Sin elegir nada, el + estaba apagado y el inspector decía
    /// «Elige una línea», y parecía roto (Iván, 7-oct). Con las flechas se
    /// recorre la lista sin tocar el ratón.
    private func elegirPrimeraSiHaceFalta() {
        guard lista == .sinApuntar else { return }
        let enLaLista = Set(filasSinApuntar.map(\.id))
        if seleccion.isDisjoint(with: enLaLista), let primera = sinApuntar.first {
            seleccion = [primera.id]
        }
    }

    private func tomarLista() {
        guard let pedida = ventana.bancoLista else { return }
        ventana.bancoLista = nil
        switch pedida {
        case "sinLlegar":   lista = .sinLlegar
        case "emparejados": lista = .emparejados
        default:            lista = .sinApuntar
        }
        // Lo de Reportes y del inspector no es solo de este mes.
        filtro.mes = nil
        if let c = ventana.bancoCuenta { filtro.cuentaId = c; ventana.bancoCuenta = nil }
        cargar()
    }

    private var todoCuadra: Bool {
        estado.hayBanco && sinApuntar.isEmpty && sinLlegar.isEmpty && lista != .emparejados && pendientes.isEmpty
    }

    private func linea(_ id: String) -> BancoLineaFila? {
        (sinApuntar + pendientes + pagosTarjeta + emparejados).first { $0.id == id }
    }

    private var lineasElegidas: [BancoLineaFila] { seleccion.compactMap(linea) }

    /// Lo mismo que mira `pidiendoAlta`: el + solo se enciende si va a crear.
    private var puedeCrear: Bool {
        acciones && lista == .sinApuntar && lineasElegidas.contains { !$0.pendiente }
    }

    // MARK: La barra (título, segmentado, filtros, Actualizar)

    private var barra: some View {
        HStack(spacing: 10) {
            Picker("", selection: $lista) {
                Text(conNumero(L.t("Sin apuntar", "Not in Tamio"), estado.trayendo ? nil : sinApuntar.count)).tag(Lista.sinApuntar)
                Text(conNumero(L.t("Sin llegar", "Not in bank"), estado.trayendo ? nil : sinLlegar.count)).tag(Lista.sinLlegar)
                Text(L.t("Emparejados", "Matched")).tag(Lista.emparejados)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .disabled(estado.trayendo)
            Spacer(minLength: 8)
            Picker("", selection: Binding(get: { filtro.cuentaId ?? "" },
                                          set: { filtro.cuentaId = $0.isEmpty ? nil : $0; cargar() })) {
                Text(L.t("Todas las cuentas", "All accounts")).tag("")
                ForEach(estado.cuentasActivas, id: \.id) { c in Text(BancoTextos.nombre(c)).tag(c.id) }
            }
            .labelsHidden()
            .frame(maxWidth: Letra.pt(200))
            .disabled(estado.trayendo)
            Picker("", selection: Binding(get: { filtro.mes ?? "" },
                                          set: { filtro.mes = $0.isEmpty ? nil : $0; cargar() })) {
                ForEach((0..<6).compactMap { Calendar.current.date(byAdding: .month, value: -$0, to: Date()) }, id: \.self) { m in
                    Text(L.formateador(L.t("MMMM yyyy", "MMMM yyyy")).string(from: m).capitalized).tag(Fechas.claveMes(m))
                }
                Text(L.t("Todos los meses", "All months")).tag("")
            }
            .labelsHidden().fixedSize()
            .disabled(estado.trayendo)
            // **Lo emparejado, en papel** (Iván, 13-oct): con la cuenta y el
            // mes de al lado, lo mismo que enseña la lista. Sin el filtro de
            // quién emparejó: la conciliación es de todo lo emparejado.
            if lista == .emparejados && !emparejados.isEmpty && !estado.trayendo {
                Button {
                    conciliacion = ConciliacionEnPDF(hoja: ConciliacionHojaPDF(filtro: filtro))
                } label: {
                    Label(L.t("Conciliación en PDF", "Reconciliation PDF"), systemImage: "printer")
                }
                .help(L.t("Ver e imprimir lo emparejado", "View and print what was matched"))
            }
            if permisos.rol != .secretaria {
                Button(L.t("Actualizar", "Update")) { Task { await actualizar() } }
                    .disabled(conexion == .actualizando || sinRed || estado.trayendo)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .background(Color(nsColor: .windowBackgroundColor))
        .overlay(alignment: .bottom) { Divider() }
    }

    private func conNumero(_ nombre: String, _ n: Int?) -> String {
        guard let n else { return "\(nombre) —" }
        return n > 0 ? "\(nombre) \(n)" : nombre
    }

    /// «Chase · actualizado hace 2 h», «datos del 24 sept», «se ve lo de hace
    /// 2 h», «actualizando…», «conectado ahora» (M8, M9).
    private var subtitulo: String {
        guard let c = estado.pideLogin ?? estado.activas.first else { return "" }
        let banco = c.institucion.isEmpty ? L.t("Banco", "Bank") : c.institucion
        if estado.trayendo { return "\(banco) · " + L.t("conectado ahora", "connected now") }
        if estado.pideLogin != nil {
            return "\(banco) · " + L.t("datos del \(BancoTextos.dia(c.sincronizadaEn, corto: true))",
                                        "data from \(BancoTextos.dia(c.sincronizadaEn, corto: true))")
        }
        switch conexion {
        case .actualizando: return "\(banco) · " + L.t("actualizando…", "updating…")
        case .sinInternet:  return "\(banco) · " + L.t("se ve lo de \(BancoTextos.hace(c.sincronizadaEn))",
                                                      "showing \(BancoTextos.hace(c.sincronizadaEn))")
        default:            return "\(banco) · " + L.t("actualizado \(BancoTextos.hace(c.sincronizadaEn))",
                                                      "updated \(BancoTextos.hace(c.sincronizadaEn))")
        }
    }

    // MARK: Franjas (M3 volver a entrar, M8 sin internet y error)

    private var franjaConexion: AnyView? {
        if let c = estado.pideLogin {
            return AnyView(franja(color: Paleta.avisoFill, icono: "exclamationmark.circle.fill", tinta: Paleta.aviso,
                                  negrita: L.t("\(c.institucion) pide que vuelvas a entrar.", "\(c.institucion) needs you to sign in again."),
                                  texto: L.t("Desde el \(BancoTextos.dia(c.sincronizadaEn, corto: true)) no llegan líneas nuevas; lo que ves puede estar incompleto.",
                                             "No new lines since \(BancoTextos.dia(c.sincronizadaEn, corto: true)); what you see may be incomplete."),
                                  boton: permisos.rol == .administrador ? L.t("Volver a entrar…", "Sign in again…") : nil) {
                ventana.seccion = .config
            })
        }
        if sinRed {
            return AnyView(franja(color: Color.primary.opacity(0.07), icono: "wifi.slash", tinta: .secondary,
                                  negrita: L.t("Sin internet.", "No internet."),
                                  texto: L.t("Ves la bandeja de \(BancoTextos.hace(estado.activas.first?.sincronizadaEn)). Emparejar vuelve cuando haya conexión.",
                                             "You’re seeing the inbox from \(BancoTextos.hace(estado.activas.first?.sincronizadaEn)). Matching comes back when you’re online."),
                                  boton: nil) {})
        }
        if conexion == .fallo {
            let banco = estado.activas.first?.institucion ?? L.t("el banco", "the bank")
            return AnyView(franja(color: Color(nsColor: .controlBackgroundColor), icono: "circle.fill", tinta: Paleta.negativo,
                                  negrita: fallosSeguidos >= 3 ? L.t("\(banco) tiene problemas;", "\(banco) is having trouble;")
                                                               : L.t("No se pudo hablar con \(banco).", "Couldn’t reach \(banco)."),
                                  texto: fallosSeguidos >= 3 ? L.t("lo intentamos solos cada hora.", "we’ll keep trying every hour.")
                                                             : L.t("Ves lo de \(BancoTextos.hace(estado.activas.first?.sincronizadaEn)).",
                                                                   "You’re seeing \(BancoTextos.hace(estado.activas.first?.sincronizadaEn))."),
                                  boton: L.t("Reintentar", "Retry")) { Task { await actualizar() } })
        }
        return nil
    }

    private func franja(color: Color, icono: String, tinta: Color, negrita: String, texto: String,
                        boton: String?, accion: @escaping () -> Void) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icono).font(.sistema(size: icono == "circle.fill" ? 7 : 13)).foregroundStyle(tinta)
            (Text(negrita).bold() + Text(" " + texto)).font(.sistema(size: 12.5))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if let boton {
                Button(boton, action: accion)
                    .buttonStyle(.borderedProminent)
                    .tint(icono == "circle.fill" ? Paleta.brand : Paleta.aviso)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(color)
        .overlay(alignment: .bottom) { Divider() }
    }

    /// M12: «3 de 4 creados y emparejados. Pasan por Por revisar.» y lo que no
    /// entró, con el motivo.
    private func franjaResultado(_ r: Resultado) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Image(systemName: r.fallos.isEmpty ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                    .foregroundStyle(r.fallos.isEmpty ? Paleta.brand : Paleta.aviso)
                (Text(L.t("\(r.hechas) de \(r.total) \(r.verbo).", "\(r.hechas) of \(r.total) \(r.verbo).")).bold()
                 + Text(r.verbo.contains(L.t("cread", "creat")) ? L.t(" Pasan por Por revisar.", " They go to To review.") : ""))
                    .font(.sistema(size: 12.5))
                Spacer()
                Button { resultado = nil } label: { Image(systemName: "xmark") }.buttonStyle(.plain)
                    .foregroundStyle(.secondary)
            }
            ForEach(r.fallos, id: \.self) { f in
                (Text(L.t("No entró: ", "Not done: ")).foregroundColor(Paleta.negativo) + Text(f))
                    .font(.sistema(size: 12))
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
        .background(Color(nsColor: .controlBackgroundColor))
        .overlay(alignment: .bottom) { Divider() }
    }

    // MARK: La tabla

    private var tabla: some View {
        Group {
            switch lista {
            case .sinApuntar: tablaSinApuntar
            case .sinLlegar:  tablaSinLlegar
            case .emparejados: tablaEmparejados
            }
        }
        .tableStyle(.inset)
        .alternatingRowBackgrounds(.disabled)
    }

    /// Sin permiso, una sola fila elegible (para ver el inspector «Podría ser»).
    private var seleccionUna: Binding<Set<String>> {
        Binding(get: { seleccion.count > 1 ? [] : seleccion }, set: { seleccion = Set($0.prefix(1)) })
    }

    private var filasSinApuntar: [BancoLineaFila] { sinApuntar + pagosTarjeta + pendientes }

    private var tablaSinApuntar: some View {
        Table(filasSinApuntar, selection: acciones ? $seleccion : seleccionUna) {
                // El día grande (8f).
                TableColumn("") { l in
                    Group {
                        if let d = Fechas.desdeTexto(l.fecha) { DiaMac(fecha: d, enUTC: true) }
                        else { Text(Fechas.diaLegibleCorto(l.fecha)) }
                    }
                    .opacity(l.pendiente ? 0.45 : 1)
                    .frame(height: max(ventana.altoDeFila, Letra.pt(48)))
                }
                .anchoTamio(min: 44, ideal: 48, max: 56)
                // **El nombre limpio con su logo y, debajo, como lo escribe el
                // banco** (8f): las dos cosas que antes eran dos columnas. El
                // nombre es lo que se busca con la vista (Iván, 3-oct); el
                // texto del banco, lo que se cuadra contra el estado de cuenta.
                TableColumn(L.t("Movimiento · como lo escribe el banco", "Entry · as the bank writes it")) { l in
                    HStack(spacing: 10) {
                        BancoIcono(linea: l, esPagoTarjeta: l.emparejadoTipo == "linea", tamano: 30)
                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 6) {
                                if l.emparejadoTipo == "linea" {
                                    Image(systemName: "arrow.left.arrow.right").foregroundStyle(.secondary)
                                }
                                Text(l.comercio.isEmpty ? l.nombre.capitalized : l.comercio)
                                    .font(.sistema(size: 14, weight: l.pendiente ? .regular : .semibold))
                                if l.pendiente {
                                    Text(L.t("PENDIENTE", "PENDING"))
                                        .font(.sistema(size: 9.5, weight: .semibold)).foregroundStyle(.secondary)
                                        .padding(.horizontal, 5).padding(.vertical, 1)
                                        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(style: StrokeStyle(lineWidth: 0.8, dash: [2, 2])).foregroundStyle(.secondary))
                                }
                            }
                            Text(l.nombre).font(.sistema(size: 12, design: .monospaced)).foregroundStyle(.secondary)
                        }
                        .lineLimit(1)
                    }
                    .foregroundStyle(l.pendiente ? .tertiary : .primary)
                }
                .anchoTamio(min: 200, ideal: 330)
                TableColumn(L.t("Cuenta", "Account")) { l in etiquetaCuenta(l) }
                    .anchoTamio(min: 60, ideal: 70, max: 120)
                TableColumn(L.t("Tamio sugiere", "Tamio suggests")) { l in
                    if let s = sugerencias[l.id] { PildoraMac(texto: s.texto, tono: s.tono, cede: true).help(s.texto) }
                    else { Text("—").foregroundStyle(.tertiary) }
                }
                .anchoTamio(min: 110, ideal: 170, max: 240)
                TableColumn(L.t("Monto", "Amount")) { l in
                    Text(BancoTextos.monto(l.monto)).font(.sistema(size: 14, weight: .bold)).monospacedDigit()
                        .foregroundStyle(l.pendiente ? Color.secondary : (l.monto > 0 ? Paleta.brand : Paleta.negativo))
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .anchoTamio(min: 90, ideal: 110, max: 140)
            }
            .task(id: filasSinApuntar.map(\.id)) { calcularSugerencias() }
    }

    /// Lo primero que casa en Tamio, en verde; si no hay, lo que se crearía.
    private func calcularSugerencias() {
        var d: [String: SugerenciaFila] = [:]
        let lineas = filasSinApuntar.filter { !$0.pendiente && $0.emparejadoTipo != "linea" }
        let parecidos = BancoRepository.candidatos(para: lineas, maximo: 1)
        for l in lineas {
            if let c = parecidos[l.id]?.first {
                d[l.id] = SugerenciaFila(texto: c.apunte.titulo, tono: .ok)
            } else {
                let p = BancoRepository.propuesta(para: l)
                d[l.id] = p.categoria.isEmpty
                    ? SugerenciaFila(texto: l.monto < 0 ? L.t("Crear gasto", "Create expense") : L.t("Crear ingreso", "Create income"), tono: .neu)
                    : SugerenciaFila(texto: Catalogos.etiquetaDeCategoria(p.categoria), tono: .neu)
            }
        }
        sugerencias = d
    }

    private var tablaSinLlegar: some View {
            Table(sinLlegar, selection: seleccionUna) {
                TableColumn(L.t("Fecha", "Date")) { a in
                    Text(Fechas.diaLegibleCorto(Fechas.claveDia(a.dia))).frame(height: ventana.altoDeFila)
                }
                .anchoTamio(min: 64, ideal: 78, max: 110)
                TableColumn(L.t("En Tamio", "In Tamio")) { a in
                    HStack(spacing: 6) {
                        BancoIconoApunte(apunte: a, tamano: 20)
                        Text(a.titulo).fontWeight(.semibold).lineLimit(1)
                    }
                }
                    .anchoTamio(min: 150, ideal: 240)
                TableColumn(L.t("Sigue sin llegar", "Still not in bank")) { a in
                    let dias = Calendar.current.dateComponents([.day], from: a.dia, to: Date()).day ?? 0
                    Text(L.t("Hace \(dias) días", "\(dias) days ago")).modifier(TintaEnFila(tinta: Paleta.aviso))
                }
                .anchoTamio(min: 100, ideal: 140)
                TableColumn(L.t("Detalle", "Detail")) { a in Text(a.detalle).foregroundStyle(.secondary).lineLimit(1) }
                    .anchoTamio(min: 110, ideal: 180)
                TableColumn(L.t("Importe", "Amount")) { a in
                    Text(BancoTextos.monto(a.monto)).monospacedDigit().fontWeight(.semibold)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .anchoTamio(min: 90, ideal: 110, max: 140)
            }
    }

    private var tablaEmparejados: some View {
            Table(emparejadosFiltrados, selection: seleccionUna) {
                TableColumn("") { l in
                    Image(systemName: l.emparejadoPor == "auto" ? "circle.fill" : "circle")
                        .font(.sistema(size: 7)).modifier(TintaEnFila(tinta: Paleta.brand))
                        .frame(height: ventana.altoDeFila)
                }
                .anchoTamio(16)
                TableColumn(L.t("Fecha", "Date")) { l in Text(Fechas.diaLegibleCorto(l.fecha)).foregroundStyle(.secondary) }
                    .anchoTamio(min: 60, ideal: 72, max: 100)
                TableColumn(L.t("En el banco", "At the bank")) { l in
                    HStack(spacing: 6) {
                        BancoIcono(linea: l, esPagoTarjeta: l.emparejadoTipo == "linea", tamano: 20)
                        Text(l.comercio.isEmpty ? l.nombre : l.comercio).lineLimit(1)
                            .font(l.comercio.isEmpty ? .sistema(size: 12, design: .monospaced) : .sistema(size: 13))
                    }
                }
                .anchoTamio(min: 130, ideal: 200)
                TableColumn(L.t("Pareja en Tamio", "Match in Tamio")) { l in parejaEnTamio(l) }
                    .anchoTamio(min: 150, ideal: 230)
                TableColumn(L.t("Quién", "Who")) { l in
                    Text(quienCorto(l)).foregroundStyle(.secondary).lineLimit(1)
                }
                .anchoTamio(min: 80, ideal: 120)
                TableColumn(L.t("Importe", "Amount")) { l in
                    Text(BancoTextos.monto(l.monto)).monospacedDigit().fontWeight(.semibold)
                        .foregroundStyle(BancoTextos.color(de: l))
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .anchoTamio(min: 90, ideal: 110, max: 140)
            }
            .contextMenu(forSelectionType: String.self) { ids in
                if let id = ids.first, let l = linea(id) {
                    if acciones {
                        Button(L.t("Deshacer pareja", "Undo match")) { Task { await deshacer(l) } }
                    }
                    Button(L.t("Copiar texto del banco", "Copy bank text")) {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(l.nombre, forType: .string)
                    }
                }
            }
    }

    private var emparejadosFiltrados: [BancoLineaFila] {
        switch quien {
        case .todos: return emparejados
        case .tamio: return emparejados.filter { $0.emparejadoPor == "auto" }
        case .aMano: return emparejados.filter { $0.emparejadoPor != "auto" }
        }
    }

    /// M7: «Quién: Todos · 35  ● Tamio · 31  ○ A mano · 4», lo que pide el auditor.
    private var filtroQuien: some View {
        let auto = emparejados.filter { $0.emparejadoPor == "auto" }.count
        return HStack(spacing: 8) {
            Text(L.t("Quién:", "Who:")).foregroundStyle(.secondary)
            Picker("", selection: $quien) {
                Text(L.t("Todos · \(emparejados.count)", "All · \(emparejados.count)")).tag(Quien.todos)
                Text("● Tamio · \(auto)").tag(Quien.tamio)
                Text(L.t("○ A mano · \(emparejados.count - auto)", "○ By hand · \(emparejados.count - auto)")).tag(Quien.aMano)
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize()
            Spacer()
        }
        .font(.sistema(size: 12))
        .padding(.horizontal, 16).padding(.vertical, 8)
    }

    @ViewBuilder
    private func etiquetaCuenta(_ l: BancoLineaFila) -> some View {
        if let c = BancoRepository.cuenta(l.cuentaId) {
            if c.esTarjeta {
                Text(BancoTextos.etiquetaCorta(c))
                    .font(.sistema(size: 10, weight: .bold)).foregroundStyle(Paleta.bancoTarjeta)
                    .padding(.horizontal, 5).padding(.vertical, 1)
                    .background(Paleta.bancoTarjeta.opacity(0.12), in: RoundedRectangle(cornerRadius: 4))
            } else {
                Text(c.mascara.isEmpty ? c.nombre : "••\(c.mascara)").foregroundStyle(.secondary).lineLimit(1)
            }
        } else {
            Text("—").foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func parejaEnTamio(_ l: BancoLineaFila) -> some View {
        if l.ignorado {
            Label(L.t("No es de los libros", "Not in the books"), systemImage: "arrow.left.arrow.right")
                .foregroundStyle(Paleta.traspaso)
        } else if l.emparejadoTipo == "linea" {
            Label(L.t("Pago a la tarjeta", "Card payment"), systemImage: "arrow.left.arrow.right")
                .foregroundStyle(Paleta.traspaso)
        } else if let p = BancoRepository.pareja(de: l) {
            HStack(spacing: 6) {
                Text(p.titulo).lineLimit(1)
                if abs(p.monto) != abs(l.monto) {
                    Text(BancoTextos.monto(abs(l.monto) - abs(p.monto)))
                        .font(.sistema(size: 11, weight: .semibold)).foregroundStyle(Paleta.aviso).monospacedDigit()
                }
            }
        } else {
            Text("—").foregroundStyle(.secondary)
        }
    }

    private func quienCorto(_ l: BancoLineaFila) -> String {
        guard let por = l.emparejadoPor, por != "auto" else { return "Tamio" }
        // Quien emparejó sin nombre en el perfil queda como su correo: basta la parte de antes de la @.
        let base = por.contains("@") ? String(por.prefix { $0 != "@" && $0 != "+" }) : por
        let nombre = base.split(separator: " ").first.map(String.init) ?? base
        guard let en = l.emparejadoEn, let d = Fechas.desdeISO(en) ?? Fechas.desdeTexto(en) else { return nombre }
        return "\(nombre) · \(L.formateador(L.t("d MMM", "MMM d")).string(from: d))"
    }

    /// El pie: cuántas elegidas y qué se puede hacer con varias (M1, M11).
    private var pieTabla: some View {
        HStack(spacing: 6) {
            switch lista {
            case .sinApuntar:
                if !acciones {
                    Text(L.t("Sin acciones en lote.", "No batch actions."))
                } else {
                    let n = seleccion.count
                    Text(L.t("\(n) de \(sinApuntar.count) seleccionada\(n == 1 ? "" : "s") · ⇧ o ⌘ para varias · las pendientes no se emparejan",
                             "\(n) of \(sinApuntar.count) selected · ⇧ or ⌘ for several · pending lines can’t be matched"))
                    Spacer()
                    if n > 1 {
                        Text(L.t("Con varias:", "With several:"))
                        Button(L.t("No es de los libros", "Not in the books")) { Task { await noEsDeLosLibrosLote() } }
                            .buttonStyle(.link)
                            .foregroundStyle(Color.accentColor)
                        Text("·")
                        Button(L.t("Crear movimientos", "Create entries")) {
                            creando = lineasElegidas.filter { !$0.pendiente && $0.emparejadoTipo != "linea" }
                        }
                        .buttonStyle(.link)
                        .foregroundStyle(Color.accentColor)
                    }
                }
            case .sinLlegar:
                Text(L.t("El efectivo no se busca sobre por sobre: se espera el depósito con la suma del corte.",
                         "Cash isn’t matched envelope by envelope: the deposit with the count’s total is what arrives."))
            case .emparejados:
                Text(acciones ? L.t("Clic derecho en una fila, o ⌫ con la fila elegida, para deshacer.",
                                    "Right-click a row, or ⌫ with the row selected, to undo.")
                              : L.t("Punto lleno = lo emparejó Tamio; aro = una persona.",
                                    "Filled dot = matched by Tamio; ring = matched by a person."))
            }
            if lista != .sinApuntar { Spacer() }
        }
        .font(.sistema(size: 11.5))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 16).padding(.vertical, 7)
    }

    // MARK: M5 todo cuadra, M9 trayendo

    @ViewBuilder
    private var todoCuadraVista: some View {
        let total = BancoRepository.emparejados(filtro).count
        if total == 0 {
            ContentUnavailableView {
                Label(L.t("Nada del banco", "Nothing from the bank"), systemImage: "tray")
            } description: {
                Text(L.t("No hay líneas del banco con estos filtros.", "No bank lines with these filters."))
            }
        } else {
            ContentUnavailableView {
                Label(L.t("Todo cuadra", "All matched"), systemImage: "checkmark.seal").foregroundStyle(Paleta.brand)
            } description: {
                Text(L.t("Las \(total) líneas \(filtro.mes == nil ? "" : "del mes ")están en los libros, y todo lo apuntado ya llegó al banco.",
                         "All \(total) lines \(filtro.mes == nil ? "" : "this month ")are in the books, and everything recorded reached the bank."))
            } actions: {
                Button(L.t("Ver emparejados", "See matched")) { lista = .emparejados }
            }
        }
    }

    /// M9: la tabla con sus columnas reales, en esqueleto.
    private var esqueleto: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(0..<6, id: \.self) { i in
                HStack(spacing: 24) {
                    ForEach([60, 200 - i * 12, 120, 60, 70], id: \.self) { w in
                        RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.08))
                            .frame(width: CGFloat(w), height: Letra.pt(9))
                    }
                }
                .padding(.horizontal, 16).frame(height: Letra.pt(30))
            }
            Spacer()
        }
        .padding(.top, 12)
    }

    // MARK: El inspector

    @ViewBuilder
    private var inspector: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if estado.trayendo {
                    inspectorTrayendo
                } else if seleccion.count > 1 {
                    Text(L.t("\(seleccion.count) líneas elegidas", "\(seleccion.count) lines selected"))
                        .font(.sistema(size: 14, weight: .semibold))
                    Text(L.t("Usa las acciones de abajo de la tabla, o elige una sola para emparejarla.",
                             "Use the actions below the table, or pick just one to match it."))
                        .font(.sistema(size: 12)).foregroundStyle(.secondary)
                } else if let id = seleccion.first, let l = linea(id) {
                    InspectorLineaMac(linea: l, acciones: acciones, sinRed: sinRed,
                                      esSecretaria: permisos.rol == .secretaria,
                                      alCrear: { creando = [l] },
                                      alTerminar: { cargar() },
                                      alSinRed: { conexion = .sinInternet })
                        // Cambia de estado (emparejada, deshecha) → inspector nuevo.
                        .id("\(l.id)|\(l.emparejadoId ?? "")|\(l.ignorado)")
                } else if let id = seleccion.first, let a = sinLlegar.first(where: { $0.id == id }) {
                    inspectorSinLlegar(a)
                } else {
                    Text(L.t("Elige una línea", "Pick a line"))
                        .font(.sistema(size: 13)).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity).padding(.top, 60)
                }
            }
            .padding(18)
        }
    }

    private var inspectorTrayendo: some View {
        let banco = estado.activas.first?.institucion ?? L.t("El banco", "The bank")
        let desde = estado.activas.compactMap(\.historiaDesde).min()
        return VStack(alignment: .leading, spacing: 12) {
            ProgressView().frame(width: Letra.pt(40), height: Letra.pt(40)).background(Paleta.brandFill, in: Circle())
            Text(L.t("Trayendo movimientos…", "Bringing in transactions…")).font(.sistema(size: 15, weight: .bold))
            Text(L.t("\(banco) está mandando las líneas desde el \(desde.map(Fechas.diaLegibleCorto) ?? "día 1"). Suele tardar menos de un minuto; puedes seguir en Tamio y te avisamos.",
                     "\(banco) is sending the lines since \(desde.map(Fechas.diaLegibleCorto) ?? "the 1st"). It usually takes under a minute; you can keep using Tamio."))
                .font(.sistema(size: 12)).foregroundStyle(.secondary)
            Divider()
            ForEach(estado.cuentasActivas, id: \.id) { c in
                let n = BancoRepository.sinApuntar(.init(cuentaId: c.id, mes: nil)).asentadas.count
                    + BancoRepository.emparejados(.init(cuentaId: c.id, mes: nil)).count
                Label(n > 0 ? "\(BancoTextos.nombre(c)) · " + L.plural(n, es: "línea", en: "line") : BancoTextos.nombre(c),
                      systemImage: n > 0 ? "checkmark.circle.fill" : "circle.dotted")
                    .font(.sistema(size: 12.5))
                    .foregroundStyle(n > 0 ? Color.primary : Color.secondary)
            }
        }
    }

    private func inspectorSinLlegar(_ a: BancoRepository.Apunte) -> some View {
        let dias = Calendar.current.dateComponents([.day], from: a.dia, to: Date()).day ?? 0
        return VStack(alignment: .leading, spacing: 10) {
            Text(L.t("APUNTADO EN TAMIO", "RECORDED IN TAMIO")).font(.sistema(size: 10.5, weight: .bold)).kerning(0.5).foregroundStyle(.secondary)
            Text(BancoTextos.monto(a.monto)).font(.sistema(size: 24, weight: .bold)).monospacedDigit()
            Text(a.titulo).font(.sistema(size: 13, weight: .semibold))
            Text(a.detalle).font(.sistema(size: 12)).foregroundStyle(.secondary)
            Divider()
            Text(L.t("Apuntado hace \(dias) días y el banco todavía no lo muestra.",
                     "Recorded \(dias) days ago and the bank doesn’t show it yet."))
                .font(.sistema(size: 12.5)).foregroundStyle(Paleta.aviso)
            Text(L.t("Aquí no se empareja. Cuando el banco lo muestre, se empareja solo o baja a Sin apuntar.",
                     "Nothing to match here. When the bank shows it, it gets matched or moves to Not in Tamio."))
                .font(.sistema(size: 12)).foregroundStyle(.secondary)
            Button(a.tipo == .deposito ? L.t("Abrir en Depósitos", "Open in Deposits")
                   : a.esGasto ? L.t("Abrir en Gastos", "Open in Expenses") : L.t("Abrir en Ingresos", "Open in Income")) {
                ventana.seccion = a.tipo == .deposito ? .depositos : (a.esGasto ? .gastos : .ingresos)
            }
            .buttonStyle(.link)
        }
    }

    // MARK: Acciones

    private func actualizar() async {
        conexion = .actualizando
        do {
            try await BancoRepository.actualizar()
            conexion = .normal
            fallosSeguidos = 0
        } catch BancoRepository.Fallo.sinConexion {
            conexion = .sinInternet
        } catch {
            fallosSeguidos += 1
            conexion = .fallo
        }
        cargar()
    }

    private func deshacer(_ l: BancoLineaFila) async {
        // C12d: la que ya se contó en un cierre se queda como está.
        if let p = await CandadoDeMeses.compartido.cierre(deLaLinea: l.id, fecha: l.fecha) { parejaCerrada = p; return }
        do { try await BancoRepository.deshacer(l) }
        catch BancoRepository.Fallo.sinConexion { conexion = .sinInternet }
        catch {}
        cargar()
    }

    /// El servidor revisa cada pareja por separado: un rechazo no frena el resto.
    private func noEsDeLosLibrosLote() async {
        let lineas = lineasElegidas.filter { !$0.pendiente }
        var hechas = 0
        var fallos: [String] = []
        for l in lineas {
            do { try await BancoRepository.noEsDeLosLibros(l); hechas += 1 }
            catch { fallos.append("\(BancoTextos.titulo(l)) · \(BancoTextos.monto(l.monto)) — \(error.localizedDescription)") }
        }
        resultado = Resultado(hechas: hechas, total: lineas.count, fallos: fallos,
                              verbo: L.t("marcadas «no es de los libros»", "marked “not in the books”"))
        seleccion = []
        cargar()
    }
}

// MARK: - El inspector de una línea (M1, M7, M10, M11)

/// Lo que se hace con una línea: los sugeridos con radio, el buscador, la resta
/// y la comisión cuando hay diferencia, y las dos salidas que no son emparejar.
/// Ya emparejada: con qué, quién y cuándo, y deshacer. Sin permiso o sin plan:
/// «Podría ser» y una nota (M11).
struct InspectorLineaMac: View {
    let linea: BancoLineaFila
    let acciones: Bool
    let sinRed: Bool
    let esSecretaria: Bool
    let alCrear: () -> Void
    let alTerminar: () -> Void
    let alSinRed: () -> Void

    /// C12d: el mes cerrado en el que ya se contó esta pareja.
    @State private var cerradaEn: String?
    @State private var candidatos: [BancoRepository.Candidato] = []
    @State private var elegido: BancoRepository.Candidato?
    @State private var texto = ""
    @State private var esComision = false
    @State private var trabajando = false
    @State private var error: String?

    private var cuenta: BancoCuentaFila? { BancoRepository.cuenta(linea.cuentaId) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            cabecera
            if let cerradaEn, linea.emparejada || linea.ignorado { FranjaMesCerradoMac(periodo: cerradaEn, caso: .pareja) }
            Divider()
            if linea.emparejada || linea.ignorado {
                emparejada
            } else if linea.pendiente {
                Text(L.t("Pendiente en el banco: aún no se asienta. Se empareja cuando el banco la dé por buena.",
                         "Pending at the bank: not posted yet. It gets matched once the bank settles it."))
                    .font(.sistema(size: 12)).foregroundStyle(.secondary)
            } else {
                sugeridos
                if acciones {
                    TextField(L.t("Buscar en Tamio…", "Search Tamio…"), text: $texto)
                        .textFieldStyle(.roundedBorder)
                    ForEach(BancoRepository.buscar(texto, para: linea)) { c in filaCandidato(c) }
                    if let c = elegido { resta(c) }
                    Divider()
                    Button(L.t("Crear movimiento…", "Create entry…"), action: alCrear)
                        .buttonStyle(.link)
                        .help("⌥⌘N")
                    Button(L.t("No es de los libros", "Not in the books")) {
                        Task { await hacer { try await BancoRepository.noEsDeLosLibros(linea) } }
                    }
                    .buttonStyle(.link)
                    .keyboardShortcut(.delete, modifiers: .command)
                    .help("⌘⌫")
                } else {
                    notaSinAcciones
                }
            }
            if let error {
                Text(error).font(.sistema(size: 12)).foregroundStyle(Paleta.negativo)
            }
        }
        .task {
            cerradaEn = await CandadoDeMeses.compartido.cierre(deLaLinea: linea.id, fecha: linea.fecha)
            candidatos = BancoRepository.candidatos(para: linea)
            if let primero = candidatos.first, candidatos.count == 1 || primero.diferencia == 0 { elegido = primero }
        }
    }

    private var cabecera: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(L.t("LÍNEA DEL BANCO", "BANK LINE")).font(.sistema(size: 10.5, weight: .bold)).kerning(0.5).foregroundStyle(.secondary)
            Text(BancoTextos.monto(linea.monto)).font(.sistema(size: 24, weight: .bold)).monospacedDigit()
                .foregroundStyle(BancoTextos.color(de: linea))
            HStack(spacing: 6) {
                BancoIcono(linea: linea, esPagoTarjeta: linea.emparejadoTipo == "linea", tamano: 20)
                if linea.comercio.isEmpty {
                    Text(linea.nombre).font(.sistema(size: 12, design: .monospaced))
                } else {
                    Text(linea.comercio).font(.sistema(size: 13, weight: .semibold))
                }
            }
            if !linea.comercio.isEmpty, !BancoTextos.repiteTitulo(linea) {
                Text(linea.nombre).font(.sistema(size: 12, design: .monospaced))
            }
            HStack(spacing: 5) {
                Text(Fechas.diaLegibleCorto(linea.fecha))
                if let c = cuenta {
                    Text("·")
                    if c.esTarjeta {
                        Text(BancoTextos.etiquetaCorta(c)).font(.sistema(size: 10, weight: .bold)).foregroundStyle(Paleta.bancoTarjeta)
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(Paleta.bancoTarjeta.opacity(0.12), in: RoundedRectangle(cornerRadius: 4))
                    } else {
                        Text(BancoTextos.nombre(c))
                    }
                }
                if !linea.pendiente { Text("· " + L.t("asentada", "posted")) }
            }
            .font(.sistema(size: 11.5)).foregroundStyle(.secondary)
        }
    }

    private var sugeridos: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(titulo).font(.sistema(size: 10.5, weight: .bold)).kerning(0.5).foregroundStyle(.secondary)
            if candidatos.isEmpty {
                Text(L.t("Nada parecido en Tamio.", "Nothing similar in Tamio.")).font(.sistema(size: 12)).foregroundStyle(.secondary)
            }
            VStack(spacing: 0) {
                ForEach(Array(candidatos.enumerated()), id: \.element.id) { i, c in
                    if i > 0 { Divider() }
                    filaCandidato(c)
                }
            }
            .tarjetaMac(10)
        }
    }

    private var titulo: String {
        if !acciones { return L.t("PODRÍA SER", "COULD BE") }
        if let c = cuenta, c.esTarjeta { return L.t("SUGERIDOS · PAGADOS CON TARJETA", "SUGGESTED · PAID BY CARD") }
        return L.t("SUGERIDOS", "SUGGESTED")
    }

    private func filaCandidato(_ c: BancoRepository.Candidato) -> some View {
        let marcado = elegido?.id == c.id
        return Button { if acciones { elegido = marcado ? nil : c; esComision = false } } label: {
            HStack(spacing: 8) {
                if acciones {
                    Image(systemName: marcado ? "largecircle.fill.circle" : "circle")
                        .foregroundStyle(marcado ? Paleta.brand : Color.secondary)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(c.apunte.titulo).font(.sistema(size: 12.5, weight: .semibold)).lineLimit(1)
                    Text(c.apunte.detalle).font(.sistema(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 1) {
                    Text(Money.fmt(abs(c.apunte.monto))).font(.sistema(size: 12.5, weight: .semibold)).monospacedDigit()
                    if c.diferencia != 0 {
                        Text(L.t("Difiere \(Money.fmt(abs(c.diferencia)))", "Off by \(Money.fmt(abs(c.diferencia)))"))
                            .font(.sistema(size: 10.5)).foregroundStyle(Paleta.aviso)
                    }
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(marcado ? Paleta.brandFill : .clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!acciones)
    }

    @ViewBuilder
    private func resta(_ c: BancoRepository.Candidato) -> some View {
        let cargo = c.apunte.monto - linea.monto > 0
        VStack(alignment: .leading, spacing: 10) {
            if c.diferencia != 0 {
                VStack(spacing: 5) {
                    cifra(L.t("En el banco", "At the bank"), abs(linea.monto))
                    cifra(L.t("En Tamio", "In Tamio"), abs(c.apunte.monto))
                    Divider()
                    HStack {
                        Text(L.t("Diferencia", "Difference")).fontWeight(.semibold)
                        Spacer()
                        Text(BancoTextos.monto(-c.diferencia)).fontWeight(.bold).monospacedDigit()
                    }
                    .foregroundStyle(Paleta.aviso)
                }
                .font(.sistema(size: 12.5))
                .padding(10)
                .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
                if cargo {
                    let dif = Money.fmt(abs(c.diferencia))
                    Picker("", selection: $esComision) {
                        Text(L.t("Comisión del banco · crea gasto \(dif)", "Bank fee · creates a \(dif) expense")).tag(true)
                        Text(L.t("Dejar la diferencia anotada", "Just note the difference")).tag(false)
                    }
                    .pickerStyle(.radioGroup).labelsHidden()
                    .font(.sistema(size: 12.5))
                }
            }
            Button {
                Task {
                    await hacer {
                        if esComision && cargo {
                            try await BancoRepository.emparejarConComision(linea, con: c.apunte)
                        } else {
                            try await BancoRepository.emparejar(linea, con: c.apunte)
                        }
                    }
                }
            } label: {
                HStack {
                    Text(c.diferencia == 0 ? L.t("Emparejar", "Match") : L.t("Emparejar con diferencia", "Match with difference"))
                        .fontWeight(.semibold)
                    Image(systemName: "return")
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent).tint(Paleta.brand)
            .controlTamio(.large)
            .keyboardShortcut(.defaultAction)
            .disabled(trabajando)
        }
    }

    private func cifra(_ t: String, _ m: Centavos) -> some View {
        HStack { Text(t).foregroundStyle(.secondary); Spacer(); Text(Money.fmt(m)).fontWeight(.semibold).monospacedDigit() }
    }

    @ViewBuilder
    private var emparejada: some View {
        let pareja = BancoRepository.pareja(de: linea)
        VStack(alignment: .leading, spacing: 8) {
            Text(linea.ignorado ? L.t("NO ES DE LOS LIBROS", "NOT IN THE BOOKS") : L.t("EMPAREJADA CON", "MATCHED WITH"))
                .font(.sistema(size: 10.5, weight: .bold)).kerning(0.5).foregroundStyle(.secondary)
            if let pareja {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(pareja.titulo).font(.sistema(size: 13, weight: .semibold))
                        Text(pareja.detalle).font(.sistema(size: 11.5)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(Money.fmt(abs(pareja.monto))).font(.sistema(size: 13, weight: .semibold)).monospacedDigit()
                }
                if abs(pareja.monto) != abs(linea.monto) {
                    let dif = Money.fmt(abs(abs(pareja.monto) - abs(linea.monto)))
                    if let id = linea.comisionId {
                        let folio = BancoRepository.apunte(id).map(\.folio).flatMap { $0.isEmpty ? nil : " (\($0))" } ?? ""
                        Text(L.t("Diferencia de \(dif): comisión\(folio).", "Difference of \(dif): bank fee\(folio)."))
                            .font(.sistema(size: 12)).foregroundStyle(.secondary)
                    } else {
                        Text(L.t("Diferencia de \(dif)", "Difference of \(dif)")).font(.sistema(size: 12)).foregroundStyle(Paleta.aviso)
                    }
                }
            } else if let otra = BancoRepository.otraLinea(de: linea), let c = BancoRepository.cuenta(otra.cuentaId) {
                Text(L.t("Pareja: \(BancoTextos.nombre(c)) · \(BancoTextos.monto(otra.monto)). Se anulan entre sí.",
                         "Pair: \(BancoTextos.nombre(c)) · \(BancoTextos.monto(otra.monto)). They cancel out."))
                    .font(.sistema(size: 12)).foregroundStyle(.secondary)
            }
            Label((linea.emparejadoPor == "auto" ? "" : L.t("A mano · ", "By hand · ")) + BancoTextos.quien(linea),
                  systemImage: linea.emparejadoPor == "auto" ? "circle.fill" : "circle")
                .font(.sistema(size: 11.5)).foregroundStyle(.secondary)
            Divider()
            if acciones {
                Button(role: .destructive) { Task { await hacer { try await BancoRepository.deshacer(linea) } } } label: {
                    Text(linea.ignorado ? L.t("Volver a Sin apuntar", "Back to Not in Tamio")
                                        : L.t("Deshacer pareja", "Undo match")).frame(maxWidth: .infinity)
                }
                .keyboardShortcut(.delete, modifiers: [])
                .disabled(trabajando || cerradaEn != nil)
                Text(linea.ignorado
                     ? L.t("La línea vuelve a la bandeja para apuntarla o emparejarla.",
                           "The line goes back to the inbox to record or match it.")
                     : L.t("La línea vuelve a Sin apuntar y el apunte pierde «Visto en el banco». Nada se borra.",
                           "The line goes back to Not in Tamio and the record loses “Seen at the bank”. Nothing is deleted."))
                    .font(.sistema(size: 11.5)).foregroundStyle(.secondary)
            } else {
                notaSinAcciones
            }
        }
    }

    private var notaSinAcciones: some View {
        Label {
            Text(sinRed
                 ? L.t("Emparejar · sin conexión", "Matching · offline")
                 : esSecretaria
                    ? L.t("Secretaría puede ver el banco. Emparejar lo hace el tesorero o el administrador.",
                          "The secretary can see the bank. Matching is done by the treasurer or the administrator.")
                    : L.t("El plan venció: Tamio sigue leyendo el banco, pero no se puede emparejar hasta renovar.",
                          "The plan expired: Tamio keeps reading the bank, but matching needs a renewal."))
        } icon: { Image(systemName: "eye") }
        .font(.sistema(size: 12)).foregroundStyle(.secondary)
    }

    private func hacer(_ trabajo: () async throws -> Void) async {
        trabajando = true
        error = nil
        do {
            try await trabajo()
            alTerminar()
        } catch BancoRepository.Fallo.sinConexion {
            alSinRed()
        } catch {
            self.error = error.localizedDescription
        }
        trabajando = false
    }
}

// MARK: - M12 · crear movimiento con los datos del banco (una línea o varias)

/// Una línea: la hoja de nuevo gasto o ingreso, con la línea del banco arriba
/// y lo que viene de ella marcado BANCO. Varias: una tabla con la categoría
/// editable por fila y «Categoría para todas»; se crea uno por línea, nunca un
/// movimiento que sume varias (rompería la pareja 1 a 1). El botón se apaga
/// mientras quede alguna fila sin categoría.
struct HojaCrearDesdeBanco: View {
    let lineas: [BancoLineaFila]
    /// Cuántos entraron y, de los que no, el porqué.
    let alTerminar: (Int, [String]) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var filas: [Fila] = []
    @State private var paraTodas = ""
    @State private var trabajando = false

    struct Fila: Identifiable {
        let linea: BancoLineaFila
        var monto: String
        var fecha: Date
        var descripcion: String
        var categoria: String
        var metodo: String
        var persona: String
        var id: String { linea.id }
        var tipo: TipoMovimiento { linea.monto < 0 ? .gasto : .ingreso }
    }

    private var unaSola: Bool { lineas.count == 1 }
    private var mezclados: Bool { Set(filas.map(\.tipo)).count > 1 }
    private var cerradas: [Fila] { filas.filter { CandadoDeMeses.compartido.bloqueado($0.fecha) } }
    private var faltaCategoria: Bool { filas.contains { $0.categoria.isEmpty } }

    private var titulo: String {
        if unaSola { return filas.first?.tipo == .ingreso ? L.t("Nuevo ingreso", "New income") : L.t("Nuevo gasto", "New expense") }
        if mezclados { return L.t("Crear \(lineas.count) movimientos", "Create \(lineas.count) entries") }
        return filas.first?.tipo == .ingreso ? L.t("Crear \(lineas.count) ingresos", "Create \(lineas.count) income entries")
                                             : L.t("Crear \(lineas.count) gastos", "Create \(lineas.count) expenses")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(titulo).font(.sistema(size: 15, weight: .bold))
            if unaSola, let i = filas.indices.first {
                formulario(i)
            } else if !filas.isEmpty {
                lote
            }
            if let c = cerradas.first { avisoCerradas(c) }
            HStack {
                Spacer()
                Button(L.t("Cancelar", "Cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button {
                    Task { await crear() }
                } label: {
                    Text(unaSola ? L.t("Guardar y emparejar", "Save and match")
                                 : L.t("Crear \(lineas.count) y emparejar", "Create \(lineas.count) and match"))
                        .fontWeight(.semibold)
                }
                .buttonStyle(.borderedProminent).tint(Paleta.brand)
                .keyboardShortcut(.defaultAction)
                .disabled(trabajando || faltaCategoria || !cerradas.isEmpty)
            }
        }
        .padding(22)
        .frame(width: unaSola ? 480 : 600)
        .onAppear { if filas.isEmpty { filas = lineas.map(Self.fila) } }
    }

    /// C13b: el banco la trae de un mes que ya se cerró.
    private func avisoCerradas(_ c: Fila) -> some View {
        let candado = CandadoDeMeses.compartido, n = cerradas.count, dia = candado.diaAbiertoLegible, p = CandadoDeMeses.periodo(c.fecha)
        return AvisoMesCerradoMac(
            periodo: cerradas.allSatisfy { CandadoDeMeses.periodo($0.fecha) == p } ? p : "",
            titulo: unaSola ? nil : n == 1 ? L.t("1 línea es de un mes cerrado", "1 line is from a closed month")
                : L.t("\(n) líneas son de meses cerrados", "\(n) lines are from closed months"),
            texto: unaSola ? L.t("Esta línea del banco es del \(FechasCierre.largo(FechasCierre.clave(c.fecha))).", "This bank line is from \(FechasCierre.largo(FechasCierre.clave(c.fecha))).")
                : SeccionCerradasMac.reparto(cerradas.map { CandadoDeMeses.periodo($0.fecha) }),
            boton: !unaSola ? (n == 1 ? L.t("Ponerle el \(dia)", "Date it \(dia)") : L.t("Ponerles el \(dia)", "Date them \(dia)"))
                : c.tipo == .gasto ? L.t("Crear el gasto el \(dia)", "Create the expense on \(dia)") : L.t("Crear el ingreso el \(dia)", "Create the income on \(dia)"),
            ocupado: trabajando) {
            guard let d = candado.primerDiaAbierto else { return }
            for i in filas.indices where candado.bloqueado(filas[i].fecha) { filas[i].fecha = d }
            if unaSola && !faltaCategoria { Task { await crear() } }
        }
    }

    private static func fila(_ l: BancoLineaFila) -> Fila {
        let p = BancoRepository.propuesta(para: l)
        return Fila(linea: l, monto: Money.fmt(abs(l.monto)).replacingOccurrences(of: "$", with: ""),
                    fecha: (Fechas.diaDeCalendario(l.fecha) ?? Date()).addingTimeInterval(12 * 3600),
                    descripcion: p.descripcion, categoria: p.categoria, metodo: p.metodo, persona: "")
    }

    private func formulario(_ i: Int) -> some View {
        let l = filas[i].linea
        let cuenta = BancoRepository.cuenta(l.cuentaId)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "building.columns").foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 1) {
                    Text(L.t("Desde el banco · ", "From the bank · ") + Fechas.diaLegibleCorto(l.fecha)
                         + (cuenta.map { $0.mascara.isEmpty ? "" : " · ••\($0.mascara)" } ?? ""))
                        .font(.sistema(size: 11.5)).foregroundStyle(.secondary)
                    Text(l.nombre).font(.sistema(size: 12, design: .monospaced))
                }
                Spacer()
                Text(BancoTextos.monto(l.monto)).font(.sistema(size: 13, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(l.monto > 0 ? Paleta.brand : Paleta.negativo)
            }
            .padding(10)
            .tarjetaMac(10)
            Form {
                LabeledContent(L.t("Monto:", "Amount:")) {
                    HStack { TextField("", text: $filas[i].monto).labelsHidden(); insignia }
                }
                LabeledContent(L.t("Fecha:", "Date:")) {
                    HStack { DatePicker("", selection: $filas[i].fecha, displayedComponents: .date).labelsHidden().environment(\.locale, L.locale); Spacer(); insignia }
                }
                LabeledContent(L.t("Descripción:", "Description:")) {
                    HStack { TextField("", text: $filas[i].descripcion).labelsHidden(); insignia }
                }
                Divider()
                LabeledContent(L.t("Categoría:", "Category:")) { selectorCategoria($filas[i].categoria, tipo: filas[i].tipo) }
                LabeledContent(L.t("Método:", "Method:")) {
                    Picker("", selection: $filas[i].metodo) {
                        ForEach(Catalogos.conValorVigente(Catalogos.metodos, filas[i].metodo), id: \.self) { Text($0).tag($0) }
                    }
                    .labelsHidden()
                }
                LabeledContent(L.t("Persona:", "Person:")) {
                    TextField(L.t("Opcional", "Optional"), text: $filas[i].persona).labelsHidden()
                }
            }
            .formStyle(.columns)
            Text(L.t("Al guardar queda emparejado y pasa por Por revisar.", "Saving matches it and sends it to To review."))
                .font(.sistema(size: 11.5)).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    private var insignia: some View {
        Text(L.t("BANCO", "BANK")).font(.sistema(size: 9.5, weight: .bold)).foregroundStyle(.secondary)
    }

    private func selectorCategoria(_ valor: Binding<String>, tipo: TipoMovimiento) -> some View {
        Picker("", selection: valor) {
            if valor.wrappedValue.isEmpty { Text(L.t("Elegir…", "Choose…")).tag("") }
            ForEach(Catalogos.clavesDeCategoria(tipo), id: \.self) { Text(Catalogos.etiquetaDeCategoria($0)).tag($0) }
        }
        .labelsHidden()
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(valor.wrappedValue.isEmpty ? Paleta.aviso : .clear, lineWidth: 1.5))
    }

    private var lote: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L.t("Uno por línea del banco, cada uno emparejado con la suya. Fecha, monto y descripción vienen del banco.",
                     "One per bank line, each matched with its own. Date, amount and description come from the bank."))
                .font(.sistema(size: 12)).foregroundStyle(.secondary)
            VStack(spacing: 0) {
                HStack {
                    Text(L.t("Descripción", "Description")).frame(maxWidth: .infinity, alignment: .leading)
                    Text(L.t("Fecha", "Date")).frame(width: Letra.pt(70), alignment: .leading)
                    Text(L.t("Categoría", "Category")).frame(width: Letra.pt(190), alignment: .leading)
                    Text(L.t("Monto", "Amount")).frame(width: Letra.pt(90), alignment: .trailing)
                }
                .font(.sistema(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                .padding(.horizontal, 12).padding(.vertical, 7)
                ForEach(filas.indices, id: \.self) { i in
                    Divider()
                    HStack {
                        Text(filas[i].descripcion).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                        Text(FechasCierre.corto(FechasCierre.clave(filas[i].fecha))).foregroundStyle(.secondary).frame(width: Letra.pt(70), alignment: .leading)
                        selectorCategoria($filas[i].categoria, tipo: filas[i].tipo).frame(width: Letra.pt(190))
                        Text(BancoTextos.monto(filas[i].linea.monto)).monospacedDigit().fontWeight(.semibold)
                            .foregroundStyle(filas[i].linea.monto > 0 ? Paleta.brand : Paleta.negativo)
                            .frame(width: Letra.pt(90), alignment: .trailing)
                    }
                    .font(.sistema(size: 12.5))
                    .padding(.horizontal, 12).padding(.vertical, 5)
                }
            }
            .tarjetaMac(10)
            if !mezclados, let tipo = filas.first?.tipo {
                HStack {
                    Text(L.t("Categoría para todas:", "Category for all:")).font(.sistema(size: 12)).foregroundStyle(.secondary)
                    Picker("", selection: Binding(get: { paraTodas }, set: { v in
                        paraTodas = v
                        if !v.isEmpty { for i in filas.indices { filas[i].categoria = v } }
                    })) {
                        Text("—").tag("")
                        ForEach(Catalogos.clavesDeCategoria(tipo), id: \.self) { Text(Catalogos.etiquetaDeCategoria($0)).tag($0) }
                    }
                    .labelsHidden().fixedSize()
                }
            }
        }
    }

    private func crear() async {
        trabajando = true
        var hechas = 0
        var fallos: [String] = []
        let autor = autorActual.isEmpty ? L.t("Sin identificar", "Unidentified") : autorActual
        for f in filas {
            let m = Movimiento(
                id: UUID().uuidString, tipo: f.tipo, categoria: f.categoria,
                persona: f.persona.isEmpty ? (f.tipo == .gasto ? f.descripcion : nil) : f.persona,
                folio: "", metodo: f.metodo,
                monto: Money.desdeTexto(f.monto) ?? abs(f.linea.monto),
                hora: "12:00", fecha: f.fecha, registradoPor: autor,
                miembro: f.tipo == .ingreso ? (f.persona.isEmpty ? nil : f.persona) : nil,
                categoriaCompleta: f.categoria, nota: f.tipo == .ingreso ? f.descripcion : nil,
                sinDepositar: false, comprobante: nil,
                auditoria: [AuditEntry(id: "1", titulo: L.t("Creado · \(autor)", "Created · \(autor)"),
                                       detalle: L.t("Desde el banco · \(f.linea.nombre)", "From the bank · \(f.linea.nombre)"))],
                pagadoA: f.tipo == .gasto ? (f.persona.isEmpty ? f.descripcion : f.persona) : nil,
                estadoRevision: .pendiente, incluidoEnCorte: false)
            do {
                try await BancoRepository.crearYEmparejar(m, con: f.linea)
                hechas += 1
            } catch {
                fallos.append("\(f.descripcion) · \(BancoTextos.monto(f.linea.monto)) · \(Fechas.diaLegibleCorto(f.linea.fecha)) — \(error.localizedDescription)")
            }
        }
        trabajando = false
        alTerminar(hechas, fallos)
    }
}

/// Para las tablas de la Mac: la línea se identifica por su id de Plaid.
extension BancoLineaFila: Identifiable {}

// MARK: - M4 · Visto en el banco, en las tablas y el inspector

/// La columna «Banco» de Ingresos, Gastos y Depósitos: el día en que el banco
/// lo mostró, «Sin llegar» en naranja si pasó la espera, y nada si todavía es
/// pronto. Solo aparece con un banco conectado.
struct CeldaBancoMac: View {
    let linea: BancoLineaFila?
    let sinLlegar: Bool

    var body: some View {
        if let linea {
            Label(Fechas.diaLegibleCorto(linea.fecha), systemImage: "building.columns")
                .font(.sistema(size: 11.5, weight: .semibold))
                .foregroundStyle(Paleta.brand)
                .help(L.t("Visto en el banco el \(Fechas.diaLegible(linea.fecha))",
                          "Seen at the bank on \(Fechas.diaLegible(linea.fecha))"))
        } else if sinLlegar {
            Text(L.t("Sin llegar", "Not in bank"))
                .font(.sistema(size: 11.5, weight: .semibold))
                .foregroundStyle(Paleta.aviso)
        }
    }
}

/// Las marcas de todas las filas de una vez, releídas cuando cambia el banco.
/// Una tabla de Mac pinta cientos de filas: una consulta por celda no.
@MainActor @Observable
final class MarcasBancoMac {
    static let compartido = MarcasBancoMac()
    private(set) var hayBanco = false
    private(set) var vistos: [String: BancoLineaFila] = [:]
    private(set) var sinLlegar: Set<String> = []
    private var observador: NSObjectProtocol?

    private init() {
        leer()
        observador = NotificationCenter.default.addObserver(forName: BancoRepository.cambio, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.leer() }
        }
    }

    func leer() {
        hayBanco = BancoRepository.estado().hayBanco
        let m = BancoRepository.marcasDeLista()
        vistos = m.vistos
        sinLlegar = m.sinLlegar
    }
}

/// «Visto en el banco» en el inspector de un movimiento o un depósito: la
/// línea con la que casa, cómo la escribe el banco y quién la emparejó.
struct VistoEnBancoMac: View {
    let id: String
    @State private var marcas = MarcasBancoMac.compartido
    @Environment(EstadoVentana.self) private var ventana
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?

    var body: some View {
        if !Permisos.vigentes(sesion).veBanco {
            EmptyView()
        } else if let l = marcas.vistos[id] {
            VStack(alignment: .leading, spacing: 6) {
                Text(L.t("VISTO EN EL BANCO", "SEEN AT THE BANK"))
                    .font(.sistema(size: 10.5, weight: .bold)).kerning(0.5).foregroundStyle(.secondary)
                HStack(alignment: .firstTextBaseline) {
                    Image(systemName: "building.columns").foregroundStyle(Paleta.brand)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(l.nombre).font(.sistema(size: 12, design: .monospaced)).lineLimit(1)
                        Text("\(Fechas.diaLegibleCorto(l.fecha)) · \(BancoRepository.cuenta(l.cuentaId).map(BancoTextos.nombre) ?? "")")
                            .font(.sistema(size: 11.5)).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 4)
                    Text(BancoTextos.monto(l.monto)).font(.sistema(size: 12.5, weight: .semibold)).monospacedDigit()
                }
                Text((l.emparejadoPor == "auto" ? "" : L.t("A mano · ", "By hand · ")) + BancoTextos.quien(l))
                    .font(.sistema(size: 11)).foregroundStyle(.secondary)
                Button(L.t("Ver en Banco", "View in Bank")) {
                    ventana.bancoLista = "emparejados"
                    ventana.seccion = .banco
                }
                .buttonStyle(.link)
            }
            .padding(12)
            .tarjetaMac(10)
        } else if marcas.sinLlegar.contains(id) {
            Label(L.t("Sin llegar al banco", "Not at the bank yet"), systemImage: "clock")
                .font(.sistema(size: 12, weight: .semibold))
                .foregroundStyle(Paleta.aviso)
        }
    }
}

// MARK: - D · Banco y libros (Reportes de la Mac)

/// La tarjeta del iPad en el lenguaje de la Mac: las dos cifras y la resta a
/// la izquierda, y a la derecha los renglones que la explican. Cada renglón
/// abre la bandeja en su lista.
struct TarjetaBancoYLibrosMac: View {
    let c: BancoRepository.Conciliacion
    @Environment(EstadoVentana.self) private var ventana

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            rotulo(L.t("BANCO Y LIBROS · AL \(dia.uppercased())", "BANK AND BOOKS · AS OF \(dia.uppercased())"))
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 28) {
                    cifras.frame(minWidth: Letra.pt(220), maxWidth: Letra.pt(300), alignment: .leading)
                    if !c.renglones.isEmpty { explicacion.frame(minWidth: Letra.pt(300), maxWidth: .infinity, alignment: .leading) }
                }
                VStack(alignment: .leading, spacing: 18) {
                    cifras
                    if !c.renglones.isEmpty { explicacion }
                }
            }
            if let nota = c.notaPendientes {
                Text(nota).font(.sistema(size: 11.5)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .tarjetaMac(14)
    }

    private var dia: String { BancoTextos.dia(c.conexion?.sincronizadaEn ?? c.cuenta.saldoEn, corto: true) }

    private func rotulo(_ t: String) -> some View {
        Text(t).font(.sistema(size: 11, weight: .bold)).kerning(0.5).foregroundStyle(.secondary)
    }

    private var cifras: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                rotulo(L.t("EN EL BANCO", "AT THE BANK"))
                Text(Money.saldo(c.saldoBanco)).font(.sistema(size: 22, weight: .bold)).monospacedDigit()
                Text("\(BancoTextos.nombre(c.cuenta)) · \(BancoTextos.hace(c.conexion?.sincronizadaEn))")
                    .font(.sistema(size: 11.5)).foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 2) {
                rotulo(L.t("EN LOS LIBROS", "IN THE BOOKS"))
                Text(Money.saldo(c.segunTamio)).font(.sistema(size: 22, weight: .bold)).monospacedDigit()
                Text(L.t("Según Tamio", "Per Tamio")).font(.sistema(size: 11.5)).foregroundStyle(.secondary)
            }
            if c.diferencia == 0 {
                Label(L.t("Cuadra con el banco", "Matches the bank"), systemImage: "checkmark.circle.fill")
                    .font(.sistema(size: 12.5, weight: .semibold))
                    .foregroundStyle(Paleta.brand)
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Paleta.brandFill, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            } else {
                HStack {
                    Text(L.t("Diferencia", "Difference"))
                    Spacer()
                    Text(Money.fmt(abs(c.diferencia))).monospacedDigit()
                }
                .font(.sistema(size: 12.5, weight: .semibold))
                .foregroundStyle(Paleta.aviso)
                .padding(.horizontal, 10).padding(.vertical, 7)
                .background(Paleta.avisoFill, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            }
        }
    }

    private var explicacion: some View {
        VStack(alignment: .leading, spacing: 0) {
            rotulo(L.t("SE EXPLICA POR LA BANDEJA", "EXPLAINED BY THE INBOX")).padding(.bottom, 6)
            ForEach(Array(c.renglones.enumerated()), id: \.element.id) { i, r in
                if i > 0 { Divider() }
                Button {
                    ventana.bancoLista = r.lista
                    ventana.seccion = .banco
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(BancoTextos.monto(r.monto))
                            .font(.sistema(size: 12.5, weight: .semibold)).monospacedDigit()
                            .frame(minWidth: Letra.pt(88), alignment: .trailing)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(r.titulo).font(.sistema(size: 12.5))
                            if !r.nombres.isEmpty {
                                Text(r.nombres).font(.sistema(size: 11.5)).foregroundStyle(.secondary).lineLimit(2)
                            }
                        }
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right").font(.sistema(size: 10, weight: .semibold)).foregroundStyle(.tertiary)
                    }
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Divider()
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(BancoTextos.monto(c.diferencia))
                    .font(.sistema(size: 12.5, weight: .bold)).monospacedDigit()
                    .frame(minWidth: Letra.pt(88), alignment: .trailing)
                Text(L.t("Libros + \(c.renglones.count == 1 ? "este renglón" : "estos renglones") = banco",
                         "Books + \(c.renglones.count == 1 ? "this line" : "these lines") = bank"))
                    .font(.sistema(size: 11.5)).foregroundStyle(.secondary)
            }
            .padding(.top, 8)
        }
    }
}

/// Plaid se abre en el navegador de la persona. En DEBUG, `-banco.navegador
/// com.apple.Safari` fuerza uno, para probar Hosted Link en Safari sin tocar
/// el navegador predeterminado del Mac.
@MainActor
func abrirEnNavegador(_ url: URL) {
    #if DEBUG
    if let id = UserDefaults.standard.string(forKey: "banco.navegador"),
       let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
        NSWorkspace.shared.open([url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
        return
    }
    #endif
    NSWorkspace.shared.open(url)
}

// MARK: - La conciliación en PDF

/// **La conciliación a tamaño de papel, con Compartir e Imprimir.** Sigue a la
/// previa del corte (`TablaDepositos.swift`): las páginas sueltas, a escala 1,
/// y el PDF sale de la MISMA hoja que se ve.
private struct VistaPreviaConciliacionMac: View {
    let hoja: ConciliacionHojaPDF

    @Environment(\.dismiss) private var dismiss
    @State private var ancla = AnclaCompartir()

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text(L.t("Conciliación bancaria", "Bank reconciliation"))
                    .font(.sistema(size: 13, weight: .semibold))
                    .lineLimit(1)
                Spacer(minLength: 0)
                Button {
                    compartir()
                } label: {
                    Label(L.t("Compartir", "Share"), systemImage: "square.and.arrow.up")
                }
                .background(VistaAncla(ancla: ancla))
                Button {
                    imprimir()
                } label: {
                    Label(L.t("Imprimir…", "Print…"), systemImage: "printer")
                }
                .keyboardShortcut("p", modifiers: .command)
                Button(L.t("Cerrar", "Close")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .overlay(alignment: .bottom) { Divider() }

            ScrollView {
                VStack(spacing: 20) {
                    ForEach(0..<hoja.numeroDePaginas, id: \.self) { i in
                        hoja.pagina(i)
                            .compositingGroup()
                            .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
                    }
                }
                .padding(28)
                .frame(maxWidth: .infinity)
            }
            .background(Color.suelo)
        }
        .frame(minWidth: PDFExport.anchoCarta + 56 + 40, idealWidth: Letra.pt(760),
               minHeight: 560, idealHeight: 820)
    }

    private var archivo: URL? {
        PDFExport.render(hoja, nombre: ConciliacionHojaPDF.nombreArchivo(hoja.filtro))
    }

    private func compartir() {
        guard let url = archivo, let vista = ancla.vista else { return }
        NSSharingServicePicker(items: [url])
            .show(relativeTo: vista.bounds, of: vista, preferredEdge: .minY)
    }

    /// **El PDF ya hecho, no la vista**: imprimir el PDF da las mismas
    /// páginas carta que se comparten, con sus cortes donde van. A escala 1 y
    /// sin girar: la hoja ya mide lo que mide el papel.
    private func imprimir() {
        guard let url = archivo, let doc = PDFDocument(url: url) else { return }
        let info = NSPrintInfo.shared.copy() as! NSPrintInfo
        info.jobDisposition = .spool
        guard let op = doc.printOperation(for: info, scalingMode: .pageScaleNone, autoRotate: false) else { return }
        op.jobTitle = ConciliacionHojaPDF.nombreArchivo(hoja.filtro)
        if let ventana = ancla.vista?.window {
            op.runModal(for: ventana, delegate: nil, didRun: nil, contextInfo: nil)
        } else {
            op.run()
        }
    }
}

/// Lo que la columna «Tamio sugiere» enseña de una línea.
struct SugerenciaFila: Equatable {
    let texto: String
    let tono: TonoMac
}
