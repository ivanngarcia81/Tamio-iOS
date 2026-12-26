import SwiftUI
import LinkKit

/// **Ajustes › Banco** (handoff `Banco iPad`, C y F; los textos, del iPhone
/// 1a–1e). Donde se conecta el banco con la ventana de Plaid, se asigna cada
/// cuenta a una cuenta de Tamio —o, la tarjeta, a un método de pago—, se
/// vuelve a entrar cuando el banco lo pide y se desconecta.
///
/// **Quién hace qué** (M11, y lo decidió Iván el 28-sep): solo el
/// administrador conecta, asigna y desconecta; el tesorero actualiza y ve; la
/// secretaria solo ve. Para ellos los menús de asignar pasan a texto.
///
/// La ventana de Plaid es el SDK oficial (`LinkKit`), solo del iPhone y el
/// iPad: el Mac conecta por el navegador (M2). El `access_token` nunca llega
/// aquí: la app manda el `public_token` a la función `banco`, que lo cambia.
struct SeccionBanco: View {
    @SwiftUI.Environment(SesionSupabase.self) private var sesion: SesionSupabase?
    @State private var cfg = ConfiguracionIglesiaViewModel.compartido

    @State private var estado = BancoRepository.Estado(conexiones: [], cuentas: [])
    @State private var cuentasTamio: [String] = []
    @State private var metodosTarjeta: [String] = []
    @State private var sesionPlaid: PlaidLinkSession?
    @State private var trabajando = false
    @State private var actualizando = false
    @State private var error: String?
    @State private var aDesconectar: BancoConexionFila?
    @State private var nombrandoMetodo: BancoCuentaFila?
    @State private var nombrandoCuenta: BancoCuentaFila?
    @State private var cuentaNueva = ""
    @State private var metodoNuevo = ""
    /// iPhone · 1c: la hoja de asignar cuentas. Sale sola al volver de Plaid.
    @State private var asignando = false
    @State private var pideSegundoFactor: BancoRepository.PedidoSegundoFactor?
    @SwiftUI.Environment(\.horizontalSizeClass) private var sizeClass

    /// **El iPhone tiene su diseño propio** (1b–1e): la tabla de cuentas del
    /// iPad, con el menú de asignar como tercera columna, no cabe en 390 pt.
    private var esTelefono: Bool {
        sizeClass == .compact && UIDevice.current.userInterfaceIdiom == .phone
    }

    private var permisos: Permisos {
        Permisos(rol: sesion?.perfil.rol ?? .administrador, iglesia: cfg.config)
    }
    private var esAdmin: Bool { permisos.rol == .administrador && permisos.escribe }
    private var actualiza: Bool { permisos.rol != .secretaria }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if estado.hayBanco {
                    ForEach(estado.activas, id: \.id) { c in conexion(c) }
                } else {
                    sinBanco
                }
                if let error {
                    Text(error).font(.footnote).foregroundStyle(Paleta.negativo)
                }
            }
            .padding(Esp.panel)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .background(Color(.systemGroupedBackground))
        .scrollEdgeEffectStyle(.soft, for: .all)
        .task { await cargar() }
        .recargaAlSincronizar { await cargar() }
        .onReceive(NotificationCenter.default.publisher(for: BancoRepository.cambio)) { _ in
            Task { await cargar() }
        }
        .sheet(isPresented: $asignando) { hojaAsignar }
        .sheet(item: $pideSegundoFactor) { p in
            HojaAltaSegundoFactor(motivo: BancoRepository.motivoSegundoFactor) {
                // Deja que la hoja se cierre antes de que Plaid abra la suya.
                Task {
                    try? await Task.sleep(nanoseconds: 800_000_000)
                    await conectar(volviendo: p.volviendo)
                }
            }
        }
        // La ventana de Plaid, encima de la app (1a).
        .fullScreenCover(item: $sesionPlaid) { s in PlaidLinkSheet(s) }
        // 1e en el iPad; la hoja del iPhone cuelga de su botón.
        .alert(tituloDesconectar,
               isPresented: confirmandoDesconectar(telefono: false),
               presenting: aDesconectar) { c in
            Button(L.t("Desconectar", "Disconnect"), role: .destructive) { Task { await desconectar(c) } }
            Button(L.t("Cancelar", "Cancel"), role: .cancel) {}
        } message: { _ in avisoDesconectar }
        .alert(L.t("Método de pago de la tarjeta", "Card payment method"),
               isPresented: Binding(get: { nombrandoMetodo != nil }, set: { if !$0 { nombrandoMetodo = nil } })) {
            TextField(L.t("Tarjeta de la iglesia", "Church card"), text: $metodoNuevo)
            Button(L.t("Asignar", "Assign")) {
                if let c = nombrandoMetodo { Task { await asignar(c, metodoNuevo) } }
            }
            Button(L.t("Cancelar", "Cancel"), role: .cancel) {}
        } message: {
            Text(L.t("El nombre con el que eliges esta tarjeta en cada gasto.",
                     "The name you pick for this card on each expense."))
        }
        .alert(L.t("Cuenta en Tamio", "Account in Tamio"),
               isPresented: Binding(get: { nombrandoCuenta != nil }, set: { if !$0 { nombrandoCuenta = nil } })) {
            TextField(L.t("Cuenta de cheques", "Checking account"), text: $cuentaNueva)
            Button(L.t("Asignar", "Assign")) {
                let n = cuentaNueva.trimmingCharacters(in: .whitespaces)
                if let c = nombrandoCuenta, !Corte.esSinCuenta(n) { Task { await asignar(c, n) } }
            }
            Button(L.t("Cancelar", "Cancel"), role: .cancel) {}
        } message: {
            Text(L.t("El nombre con el que eliges esta cuenta al apuntar un corte o un depósito.",
                     "The name you pick for this account when recording a count or a deposit."))
        }
    }

    // MARK: - 1e · Desconectar

    private var tituloDesconectar: String {
        aDesconectar.map { L.t("¿Desconectar \($0.institucion)?", "Disconnect \($0.institucion)?") } ?? ""
    }

    private func confirmandoDesconectar(telefono: Bool) -> Binding<Bool> {
        Binding(get: { aDesconectar != nil && esTelefono == telefono },
                set: { if !$0 { aDesconectar = nil } })
    }

    /// Dice lo que NO se pierde, que es la duda real.
    private var avisoDesconectar: Text {
        let n = BancoRepository.emparejados(.init()).count + BancoRepository.sinApuntar(.init()).asentadas.count
        return Text(L.t("Tamio deja de leer la cuenta. Las \(n) líneas ya traídas y sus parejas se quedan: son historia de los libros.",
                        "Tamio stops reading the account. The \(n) lines already brought in and their matches stay: they’re part of the books."))
    }

    // MARK: - Cargar

    private func cargar() async {
        estado = BancoRepository.estado()
        let deCortes = (try? await repositorioDepositos().cuentas()) ?? []
        cuentasTamio = deCortes.filter { !Corte.esSinCuenta($0) }
        metodosTarjeta = BancoRepository.metodosDeTarjeta()
    }

    // MARK: - 1a · Sin banco

    private var sinBanco: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 8) {
                Text(L.t("Compara los libros con el banco", "Compare the books with the bank"))
                    .font(.title2.weight(.bold))
                Text(L.t("Conecta la cuenta de la iglesia y Tamio te enseña lo que no cuadra: lo que salió del banco sin apuntarse y lo apuntado que nunca llegó.",
                         "Connect the church account and Tamio shows you what doesn’t match: what left the bank without being recorded, and what was recorded but never arrived."))
                    .font(.body).foregroundStyle(.secondary)
            }
            Tarjeta {
                VStack(alignment: .leading, spacing: 16) {
                    punto("lock.fill", L.t("Solo lectura", "Read-only"),
                          L.t("Tamio ve la cuenta. No mueve dinero, no paga y no transfiere.",
                              "Tamio sees the account. It doesn’t move money, pay or transfer."))
                    punto("key.fill", L.t("La contraseña no pasa por Tamio", "Your password never goes through Tamio"),
                          L.t("Se escribe en la ventana de Plaid, el servicio que usan muchas apps de finanzas.",
                              "You type it in Plaid’s window, the service many finance apps use."))
                    punto("link", L.t("Se desconecta cuando quieras", "Disconnect whenever you want"),
                          L.t("Lo ya traído se queda en los libros.", "What was already brought in stays in the books."))
                }
            }
            if esAdmin {
                Button { Task { await conectar() } } label: {
                    HStack {
                        if trabajando { ProgressView().tint(Paleta.sobreRelleno) }
                        Text(L.t("Conectar banco", "Connect bank")).fontWeight(.semibold)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.glassProminent).tint(Paleta.brand)
                .disabled(trabajando)
                Text(L.t("Cheques, ahorro y tarjeta de crédito.", "Checking, savings and credit card."))
                    .font(.footnote).foregroundStyle(.secondary)
            } else {
                Text(L.t("Solo el administrador conecta el banco.", "Only the administrator connects the bank."))
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private func punto(_ icono: String, _ titulo: String, _ texto: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icono).foregroundStyle(Paleta.brand).frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(titulo).font(.subheadline.weight(.semibold))
                Text(texto).font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - C · Conectado

    @ViewBuilder
    private func conexion(_ c: BancoConexionFila) -> some View {
        if esTelefono { conexionTelefono(c) } else { conexionTableta(c) }
    }

    private func conexionTableta(_ c: BancoConexionFila) -> some View {
        let cuentas = estado.cuentas.filter { $0.conexionId == c.id }
        let deposito = cuentas.filter { !$0.esTarjeta }
        let tarjetas = cuentas.filter(\.esTarjeta)
        return VStack(alignment: .leading, spacing: 16) {
            cabecera(c)
            if c.estado == "pide_login" {
                BancoFranja(estilo: .naranja,
                            texto: L.t("\(c.institucion) pide que vuelvas a entrar. Pasa cuando cambia la contraseña o el banco lo pide cada cierto tiempo.",
                                       "\(c.institucion) needs you to sign in again. It happens when the password changes or the bank asks every so often."),
                            boton: esAdmin ? L.t("Volver a entrar", "Sign in again") : nil) {
                    Task { await conectar(volviendo: c) }
                }
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            if !deposito.isEmpty {
                Tarjeta {
                    VStack(alignment: .leading, spacing: 0) {
                        TituloSeccion(texto: L.t("CUENTAS Y A QUÉ CUENTA DE TAMIO VAN", "ACCOUNTS AND WHICH TAMIO ACCOUNT THEY GO TO"))
                            .padding(.bottom, 8)
                        ForEach(Array(deposito.enumerated()), id: \.element.id) { i, cuenta in
                            if i > 0 { Divider() }
                            filaDeposito(cuenta)
                        }
                        Text(L.t("Sin asignar = no se compara. Se puede cambiar cuando quieras; las parejas ya hechas no se mueven.",
                                 "Unassigned = not compared. You can change it anytime; matches already made don’t move."))
                            .font(.caption).foregroundStyle(.secondary).padding(.top, 8)
                    }
                }
            }
            if !tarjetas.isEmpty {
                Tarjeta {
                    VStack(alignment: .leading, spacing: 0) {
                        TituloSeccion(texto: L.t("TARJETAS DE CRÉDITO · EL SALDO ES LO QUE SE DEBE", "CREDIT CARDS · THE BALANCE IS WHAT’S OWED"))
                            .padding(.bottom, 8)
                        ForEach(Array(tarjetas.enumerated()), id: \.element.id) { i, t in
                            if i > 0 { Divider() }
                            filaTarjeta(t)
                        }
                        Text(L.t("Las tarjetas se asignan al método de pago que ya se elige en cada gasto: así sus cargos se emparejan con gastos pagados con esa tarjeta.",
                                 "Cards are assigned to the payment method you already pick on each expense: that way their charges match expenses paid with that card."))
                            .font(.caption).foregroundStyle(.secondary).padding(.top, 8)
                    }
                }
            }
            pie(c)
        }
    }

    /// «C · Chase · Actualizado hace 2 h · solo lectura…», y los estados de E.
    private func cabecera(_ c: BancoConexionFila) -> some View {
        HStack(spacing: 12) {
            LogoBanco(conexion: c)
            VStack(alignment: .leading, spacing: 2) {
                Text(c.institucion.isEmpty ? L.t("Banco", "Bank") : c.institucion).font(.headline)
                Group {
                    if actualizando {
                        Text(L.t("Actualizando…", "Updating…"))
                    } else if c.estado == "pide_login", let dia = c.sincronizadaEn {
                        Text(L.t("Sin movimientos nuevos desde el \(BancoTextos.dia(dia, corto: true))",
                                 "No new transactions since \(BancoTextos.dia(dia, corto: true))"))
                            .foregroundStyle(Paleta.aviso)
                    } else {
                        Text(L.t("Actualizado \(BancoTextos.hace(c.sincronizadaEn)) · solo lectura: Tamio no mueve dinero ni paga nada",
                                 "Updated \(BancoTextos.hace(c.sincronizadaEn)) · read-only: Tamio doesn’t move money or pay anything"))
                    }
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if actualiza {
                Button(L.t("Actualizar", "Update")) { Task { await actualizar() } }
                    .buttonStyle(.glass)
                    .disabled(actualizando)
            }
        }
    }

    private func filaDeposito(_ c: BancoCuentaFila) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(BancoTextos.nombre(c)).font(.subheadline.weight(.semibold))
                Text(c.subtipo == "savings" ? L.t("Ahorro", "Savings") : L.t("Cheques", "Checking"))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(c.saldoActual.map { Money.saldo($0) } ?? "—").font(.subheadline.weight(.semibold)).monospacedDigit()
                if let d = c.saldoDisponible {
                    Text(L.t("Disp. \(Money.saldo(d))", "Avail. \(Money.saldo(d))")).font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(minWidth: 110, alignment: .trailing)
            asignacion(c, opciones: cuentasTamio,
                       vacio: L.t("Sin asignar · no se compara", "Unassigned · not compared"))
                .frame(width: 210, alignment: .trailing)
        }
        .padding(.vertical, 10)
    }

    /// Con saldo a favor no se debe nada: «Debe −$35.10» había que traducirlo.
    private static func deuda(_ debe: Centavos) -> String {
        debe < 0 ? L.t("A favor \(Money.fmt(-debe))", "Credit balance \(Money.fmt(-debe))")
                 : L.t("Debe \(Money.fmt(debe))", "Owes \(Money.fmt(debe))")
    }

    private func filaTarjeta(_ c: BancoCuentaFila) -> some View {
        let debe = c.saldoActual ?? 0
        return HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(BancoTextos.nombre(c)).font(.subheadline.weight(.semibold))
                Text(L.t("Tarjeta de crédito", "Credit card")).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(Self.deuda(debe))
                    .font(.subheadline.weight(.semibold)).monospacedDigit()
                // «Crédito libre» = límite − lo que se debe (fase 3). Sin
                // «corte», «pago mínimo» ni «vence»: son de otro producto de
                // Plaid que no se contrató (decidido por Iván el 28-sep).
                if let limite = c.saldoLimite {
                    Text(L.t("Crédito libre \(Money.saldo(limite - debe))", "Available credit \(Money.saldo(limite - debe))"))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(minWidth: 130, alignment: .trailing)
            asignacionTarjeta(c).frame(width: 210, alignment: .trailing)
        }
        .padding(.vertical, 10)
    }

    /// El menú de la cuenta de Tamio. Para quien no es administrador, texto.
    @ViewBuilder
    private func asignacion(_ c: BancoCuentaFila, opciones: [String], vacio: String) -> some View {
        let actual = c.cuentaTamio?.isEmpty == false ? c.cuentaTamio! : nil
        if esAdmin {
            Menu {
                Picker("", selection: Binding(get: { actual ?? "" }, set: { v in
                    if v == BancoRepository.otroNombre {
                        cuentaNueva = BancoRepository.nombrePropuesto(c)
                        nombrandoCuenta = c
                    } else {
                        Task { await asignar(c, v) }
                    }
                })) {
                    ForEach(Array(Set(opciones + [actual].compactMap { $0 })).sorted(), id: \.self) { Text($0).tag($0) }
                    Text(L.t("Otro nombre…", "Another name…")).tag(BancoRepository.otroNombre)
                    Text(L.t("Sin asignar", "Unassigned")).tag("")
                }
            } label: {
                etiquetaMenu(actual ?? vacio, apagada: actual == nil)
            }
            .disabled(trabajando)
        } else {
            Text(actual ?? vacio).font(.subheadline).foregroundStyle(actual == nil ? .secondary : .primary)
        }
    }

    /// El método de pago de una tarjeta: los que ya usan los gastos pagados
    /// con tarjeta, y uno nuevo con su nombre («Tarjeta de la iglesia»).
    @ViewBuilder
    private func asignacionTarjeta(_ c: BancoCuentaFila) -> some View {
        let actual = c.cuentaTamio?.isEmpty == false ? c.cuentaTamio! : nil
        if esAdmin {
            Menu {
                ForEach(Array(Set(metodosTarjeta + [actual].compactMap { $0 })).sorted(), id: \.self) { m in
                    Button { Task { await asignar(c, m) } } label: {
                        if m == actual { Label(m, systemImage: "checkmark") } else { Text(m) }
                    }
                }
                Button(L.t("Otro nombre…", "Another name…")) {
                    metodoNuevo = L.t("Tarjeta de la iglesia", "Church card")
                    nombrandoMetodo = c
                }
                Divider()
                Button(L.t("Sin asignar", "Unassigned")) { Task { await asignar(c, nil) } }
            } label: {
                etiquetaMenu(actual ?? L.t("Sin asignar", "Unassigned"), apagada: actual == nil)
            }
            .disabled(trabajando)
        } else {
            Text(actual ?? L.t("Sin asignar", "Unassigned")).font(.subheadline)
                .foregroundStyle(actual == nil ? .secondary : .primary)
        }
    }

    private func etiquetaMenu(_ texto: String, apagada: Bool) -> some View {
        HStack(spacing: 4) {
            Text(texto).lineLimit(1)
            Image(systemName: "chevron.up.chevron.down").font(.caption2.weight(.semibold))
        }
        .font(.subheadline)
        .foregroundStyle(apagada ? Color.secondary : Paleta.brand)
    }

    /// «Conectado por Iván García el 2 sep 2026 · Desconectar banco…» y, para
    /// quien no es administrador, quién puede hacer qué (M11).
    private func pie(_ c: BancoConexionFila) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let creada = c.creadaEn {
                Text(L.t("Conectado por \(c.conectadaPor) el \(BancoTextos.dia(creada)).",
                         "Connected by \(c.conectadaPor) on \(BancoTextos.dia(creada))."))
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if esAdmin {
                Button(L.t("Desconectar banco…", "Disconnect bank…"), role: .destructive) { aDesconectar = c }
                    .buttonStyle(.glass)
                    .disabled(trabajando)
            } else {
                Text(actualiza
                     ? L.t("Conectar, asignar y desconectar lo hace el administrador. Tú puedes actualizar y ver.",
                           "Connecting, assigning and disconnecting is done by the administrator. You can update and view.")
                     : L.t("Conectar, asignar y desconectar lo hace el administrador.",
                           "Connecting, assigning and disconnecting is done by the administrator."))
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Acciones

    private func hacer(_ trabajo: () async throws -> Void) async {
        trabajando = true
        error = nil
        do { try await trabajo() } catch { self.error = error.localizedDescription }
        trabajando = false
        await cargar()
    }

    /// Abre la ventana de Plaid. Con `volviendo`, el modo «volver a entrar»:
    /// Plaid no devuelve nada que cambiar, así que al terminar solo se actualiza.
    private func conectar(volviendo: BancoConexionFila? = nil) async {
        if await BancoRepository.faltaSegundoFactor() {
            pideSegundoFactor = .init(volviendo: volviendo)
            return
        }
        await hacer {
            let token = try await BancoRepository.enlace(conexion: volviendo?.id)
            let config = LinkTokenConfiguration(
                token: token,
                onSuccess: { exito in
                    sesionPlaid = nil
                    Task {
                        await hacer {
                            if volviendo != nil {
                                try await BancoRepository.actualizar()
                            } else {
                                try await BancoRepository.conectar(publicToken: exito.publicToken)
                                // 1c: en el iPhone, asignar las cuentas es el paso siguiente.
                                if esTelefono && esAdmin { asignando = true }
                            }
                        }
                    }
                },
                onExit: { salida in
                    sesionPlaid = nil
                    if let e = salida.error { error = e.errorMessage }
                },
                onEvent: nil, onLoad: nil)
            sesionPlaid = try Plaid.createPlaidLinkSession(configuration: config)
        }
    }

    private func actualizar() async {
        actualizando = true
        await hacer { try await BancoRepository.actualizar() }
        actualizando = false
    }

    private func asignar(_ c: BancoCuentaFila, _ valor: String?) async {
        await hacer { try await BancoRepository.asignar(c, a: valor) }
    }

    private func desconectar(_ c: BancoConexionFila) async {
        await hacer { try await BancoRepository.desconectar(c) }
    }

    // MARK: - iPhone · 1b, 1c, 1d

    /// 1b conectado y 1d pide volver a entrar: la tarjeta del banco con su
    /// aviso, las cuentas en una lista (tocar «En Tamio» abre 1c), la nota de
    /// solo lectura y «Desconectar banco».
    private func conexionTelefono(_ c: BancoConexionFila) -> some View {
        // Cheques y ahorro primero, las tarjetas después (1b).
        let cuentas = estado.cuentas.filter { $0.conexionId == c.id }
            .sorted { ($0.esTarjeta ? 1 : 0, $0.nombre) < ($1.esTarjeta ? 1 : 0, $1.nombre) }
        let pideLogin = c.estado == "pide_login"
        return VStack(alignment: .leading, spacing: 16) {
            Tarjeta {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 12) {
                        LogoBanco(conexion: c)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(c.institucion.isEmpty ? L.t("Banco", "Bank") : c.institucion).font(.headline)
                            if pideLogin {
                                Text(L.t("Sin movimientos nuevos desde el \(BancoTextos.dia(c.sincronizadaEn, corto: true))",
                                         "No new transactions since \(BancoTextos.dia(c.sincronizadaEn, corto: true))"))
                                    .font(.caption.weight(.semibold)).foregroundStyle(Paleta.aviso)
                            } else {
                                Text(actualizando ? L.t("Actualizando…", "Updating…")
                                                  : L.t("Actualizado \(BancoTextos.hace(c.sincronizadaEn))",
                                                        "Updated \(BancoTextos.hace(c.sincronizadaEn))"))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Spacer(minLength: 8)
                        if actualiza && !pideLogin {
                            Button(L.t("Actualizar", "Update")) { Task { await actualizar() } }
                                .buttonStyle(.glass).tint(Paleta.brand)
                                .disabled(actualizando)
                        }
                    }
                    if pideLogin {
                        VStack(alignment: .leading, spacing: 12) {
                            (Text(L.t("\(c.institucion) pide que vuelvas a entrar. ", "\(c.institucion) needs you to sign in again. ")).bold()
                             + Text(L.t("Pasa cuando cambia la contraseña o cada cierto tiempo. Hasta entonces el saldo y las líneas se quedan como el \(BancoTextos.dia(c.sincronizadaEn, corto: true)).",
                                        "It happens when the password changes or every so often. Until then the balance and lines stay as of \(BancoTextos.dia(c.sincronizadaEn, corto: true)).")))
                                .font(.subheadline)
                                .fixedSize(horizontal: false, vertical: true)
                            if esAdmin {
                                Button { Task { await conectar(volviendo: c) } } label: {
                                    Text(L.t("Volver a entrar", "Sign in again")).fontWeight(.semibold)
                                        .frame(maxWidth: .infinity).padding(.vertical, 4)
                                }
                                .buttonStyle(.glassProminent).tint(Paleta.aviso)
                                .disabled(trabajando)
                            }
                        }
                        .padding(14)
                        .background(Paleta.avisoFill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                }
            }
            if !cuentas.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    TituloSeccion(texto: L.t("CUENTAS", "ACCOUNTS")).padding(.horizontal, 4)
                    Tarjeta {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(cuentas.enumerated()), id: \.element.id) { i, cuenta in
                                if i > 0 { Divider() }
                                filaCuentaTelefono(cuenta, apagada: pideLogin)
                            }
                        }
                    }
                    Text(pideLogin
                         ? L.t("Saldos del \(BancoTextos.dia(c.sincronizadaEn, corto: true)).",
                               "Balances as of \(BancoTextos.dia(c.sincronizadaEn, corto: true)).")
                         : L.t("Solo lectura. Tamio no mueve dinero ni paga nada desde esta cuenta.",
                               "Read-only. Tamio doesn’t move money or pay anything from this account."))
                        .font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 4)
                }
            }
            if esAdmin {
                Button(role: .destructive) { aDesconectar = c } label: {
                    Text(L.t("Desconectar banco", "Disconnect bank"))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16).padding(.vertical, 14)
                        .background(Color(.secondarySystemGroupedBackground),
                                    in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                }
                .buttonStyle(.plain)
                .foregroundStyle(Paleta.negativo)
                .disabled(trabajando)
                // 1e: la hoja de acciones del diseño. Va en el botón y no en la
                // pantalla porque iOS 26 la saca como globo desde quien la
                // lleva: colgada del ScrollView apuntaba al centro, a una cuenta.
                .confirmationDialog(tituloDesconectar,
                                    isPresented: confirmandoDesconectar(telefono: true),
                                    titleVisibility: .visible,
                                    presenting: aDesconectar) { c in
                    Button(L.t("Desconectar", "Disconnect"), role: .destructive) { Task { await desconectar(c) } }
                    Button(L.t("Cancelar", "Cancel"), role: .cancel) {}
                } message: { _ in avisoDesconectar }
            } else {
                Text(actualiza
                     ? L.t("Conectar, asignar y desconectar lo hace el administrador. Tú puedes actualizar y ver.",
                           "Connecting, assigning and disconnecting is done by the administrator. You can update and view.")
                     : L.t("Conectar, asignar y desconectar lo hace el administrador.",
                           "Connecting, assigning and disconnecting is done by the administrator."))
                    .font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 4)
            }
        }
    }

    /// «Checking ••1234 · $48,210.55 / Cheques · Disponible … / En Tamio: …».
    /// Con el banco pidiendo volver a entrar, solo nombre y saldo, apagados.
    private func filaCuentaTelefono(_ c: BancoCuentaFila, apagada: Bool) -> some View {
        let asignada = c.cuentaTamio?.isEmpty == false ? c.cuentaTamio : nil
        return VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(BancoTextos.nombre(c)).font(.subheadline.weight(.semibold))
                Spacer(minLength: 8)
                Text(c.esTarjeta ? Self.deuda(c.saldoActual ?? 0)
                                 : Money.saldo(c.saldoActual ?? 0))
                    .font(.subheadline.weight(.semibold)).monospacedDigit()
            }
            if !apagada {
                HStack(alignment: .firstTextBaseline) {
                    Text(tipoCuenta(c)).font(.caption).foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                    if c.esTarjeta, let limite = c.saldoLimite {
                        Text(L.t("Crédito libre \(Money.saldo(limite - (c.saldoActual ?? 0)))",
                                 "Available credit \(Money.saldo(limite - (c.saldoActual ?? 0)))"))
                            .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                    } else if let d = c.saldoDisponible {
                        Text(L.t("Disponible \(Money.saldo(d))", "Available \(Money.saldo(d))"))
                            .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                    }
                }
                Button { if esAdmin { asignando = true } } label: {
                    HStack(spacing: 4) {
                        Text(L.t("En Tamio:", "In Tamio:")).foregroundStyle(.secondary)
                        Text(asignada ?? (c.esTarjeta ? L.t("Sin asignar", "Unassigned")
                                                      : L.t("Sin asignar · no se compara", "Unassigned · not compared")))
                            .foregroundStyle(asignada == nil ? Color.secondary : Paleta.brand)
                        Spacer(minLength: 0)
                        if esAdmin { Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).foregroundStyle(.tertiary) }
                    }
                    .font(.footnote)
                    .padding(.top, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!esAdmin)
            }
        }
        .foregroundStyle(apagada ? Color.secondary : Color.primary)
        .padding(.vertical, 10)
    }

    private func tipoCuenta(_ c: BancoCuentaFila) -> String {
        if c.esTarjeta { return L.t("Tarjeta de crédito", "Credit card") }
        return c.subtipo == "savings" ? L.t("Ahorro", "Savings") : L.t("Cheques", "Checking")
    }

    /// 1c · «Asignar cuentas»: a qué cuenta de Tamio va cada una del banco (o,
    /// la tarjeta, a qué método de pago). Las cuentas de Tamio son las que ya
    /// se usan al registrar un depósito; aquí no se crean.
    private var hojaAsignar: some View {
        NavigationStack {
            List {
                Section {
                    Text(L.t("¿En qué cuenta de Tamio apuntas los depósitos de cada una? Se hace una vez y se puede cambiar.",
                             "Which Tamio account do you record each one’s deposits in? You do it once and can change it."))
                        .font(.subheadline).foregroundStyle(.secondary)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
                }
                ForEach(estado.cuentasActivas.sorted { ($0.esTarjeta ? 1 : 0, $0.nombre) < ($1.esTarjeta ? 1 : 0, $1.nombre) },
                        id: \.id) { c in
                    Section {
                        HStack(alignment: .firstTextBaseline) {
                            Text(BancoTextos.nombre(c)).font(.subheadline.weight(.semibold))
                            Spacer()
                            Text(tipoCuenta(c)).font(.caption).foregroundStyle(.secondary)
                        }
                        HStack {
                            Text("Tamio").font(.subheadline).foregroundStyle(.secondary)
                            Spacer()
                            if c.esTarjeta {
                                asignacionTarjeta(c)
                            } else {
                                asignacion(c, opciones: cuentasTamio, vacio: L.t("Sin asignar", "Unassigned"))
                            }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle(L.t("Asignar cuentas", "Assign accounts"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L.t("Listo", "Done")) { asignando = false }.fontWeight(.semibold)
                }
            }
            .alert(L.t("Método de pago de la tarjeta", "Card payment method"),
                   isPresented: Binding(get: { nombrandoMetodo != nil }, set: { if !$0 { nombrandoMetodo = nil } })) {
                TextField(L.t("Tarjeta de la iglesia", "Church card"), text: $metodoNuevo)
                Button(L.t("Asignar", "Assign")) {
                    if let c = nombrandoMetodo { Task { await asignar(c, metodoNuevo) } }
                }
                Button(L.t("Cancelar", "Cancel"), role: .cancel) {}
            }
            .alert(L.t("Cuenta en Tamio", "Account in Tamio"),
                   isPresented: Binding(get: { nombrandoCuenta != nil }, set: { if !$0 { nombrandoCuenta = nil } })) {
                TextField(L.t("Cuenta de cheques", "Checking account"), text: $cuentaNueva)
                Button(L.t("Asignar", "Assign")) {
                    let n = cuentaNueva.trimmingCharacters(in: .whitespaces)
                    if let c = nombrandoCuenta, !Corte.esSinCuenta(n) { Task { await asignar(c, n) } }
                }
                Button(L.t("Cancelar", "Cancel"), role: .cancel) {}
            } message: {
                Text(L.t("El nombre con el que eliges esta cuenta al apuntar un corte o un depósito.",
                         "The name you pick for this account when recording a count or a deposit."))
            }
        }
    }
}
