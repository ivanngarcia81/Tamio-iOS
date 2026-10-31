import SwiftUI

/// Hub de Tesorería para iPhone, fiel al handoff del 27-sep (opción 1a, al
/// estilo de Salud): la tarjeta del saldo en caja y los mosaicos de
/// Movimientos, Aportantes, Depósitos y Reportes, con el Registro a lo ancho.
///
/// **Los mosaicos no llevan subtítulo**, como en Salud. Lo que decían las
/// filas y hace falta sigue a la vista: lo sin depositar, bajo el saldo; los
/// cortes pendientes, en la insignia de Depósitos; la cuenta, en la cabecera.
struct IPhoneTesoreriaView: View {
    @State private var vm = DashboardViewModel()
    /// Solo para el conteo de cortes pendientes del mosaico "Depósitos": decía
    /// "1 corte pendiente · Banorte ••4821" escrito a mano, y al entrar había
    /// tres, repartidos entre dos bancos. La puerta mentía sobre la sala.
    @State private var depositos = DepositosViewModel()
    /// El mosaico Banco: si hay banco, cuántas líneas piden a alguien y si el
    /// banco pide volver a entrar. La misma cuenta que la barra del iPad.
    @State private var banco: (hay: Bool, pendientes: Int?, pideLogin: Bool) = (false, nil, false)
    @SwiftUI.Environment(SesionSupabase.self) private var sesion: SesionSupabase?
    @SwiftUI.Environment(Navegacion.self) private var nav: Navegacion?
    /// **«Ir al corte» de Por revisar entra hasta Depósitos.** En el iPhone
    /// solo cambiaba a esta pestaña y se quedaba en el hub: Depósitos no estaba
    /// en la pila, así que nadie leía el corte señalado (QA del 12-oct). Ahora
    /// se empuja Depósitos, y Depósitos abre el corte.
    @State private var abrirDepositos = false
    @State private var fondos = FondosViewModel.compartido

    /// **Solo iglesias en dólares**: Plaid solo cubre Estados Unidos. Es la
    /// misma regla que enseña Banco en Ajustes.
    private var veBanco: Bool {
        Permisos(rol: sesion?.perfil.rol ?? .administrador,
                 iglesia: ConfiguracionIglesiaViewModel.compartido.config).veAjuste(.banco)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                TarjetaHub { kpiSaldo }

                Text(L.t("Categorías de Tesorería", "Treasury Categories"))
                    .font(.system(size: 22, weight: .bold))
                    .tracking(-0.3)
                    .padding(.horizontal, 4)
                    .padding(.top, 4)
                    .accessibilityAddTraits(.isHeader)

                // **Las cinco tienen su botón de volver**, con el
                // mismo criterio que el hub de Secretaría: las dos salidas que
                // justificaban quitarlo —la pestaña y el gesto de borde— existen,
                // pero ninguna se VE.
                //
                // Contadas en el teléfono con la app corriendo, comparando la
                // barra antes y después de devolver el chevron: Aportantes pasa a
                // cinco cápsulas y no pierde ninguna, Depósitos a cuatro,
                // Reportes tiene la barra vacía hasta que se abre un informe, y
                // Por revisar y Agenda usan una.
                //
                // **Movimientos fue la última, y no cabía**: con el chevron el
                // sistema tiraba el `+` y la pantalla se quedaba sin crear un
                // movimiento. Se resolvió mandando la lupa al cajón que se abre al
                // tirar hacia abajo (ver `MovimientosView.pantalla`), que libera
                // la cápsula sin quitarle nada a nadie.
                //
                // **El Registro, también aquí** (27-sep, decidido por Iván). Solo
                // tenía puerta en el hub de Secretaría, y el tesorero no tiene esa
                // pestaña: `Permisos` le da el Registro y el teléfono no le dejaba
                // llegar a él, justo a lo suyo —un descuadre, un movimiento dado de
                // baja—. Sin `permisos.ve(.registro)`: los dos roles que abren
                // este hub, administrador y tesorero, lo ven siempre.
                // **El Registro y el Banco, lado a lado** (30-sep, decidido por
                // Iván con la maqueta): el Registro deja de ir a lo ancho y el
                // Banco ocupa la otra mitad. En una iglesia que no es en dólares
                // no hay Banco, y el Registro vuelve a lo ancho para no dejar un
                // hueco. Billete y azul, elegidos por Iván: el edificio del banco
                // ya es de Depósitos, justo encima.
                //
                // **Fondos, después de Reportes** (F4 nota 1), solo si la iglesia
                // separa fondos. Con él la cuenta queda impar, y el Registro vuelve
                // a lo ancho o se pone al lado de Fondos para no dejar un hueco.
                cuadricula
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .background(Color(.systemGroupedBackground))
        // La cuenta, solo si la dice `cuentaResumen`, como la fila de
        // Depósitos: decía "Banorte ••4821" escrito a mano, y en la iglesia de
        // prueba la fila de debajo decía "Chase" (visto el 27-sep).
        .encabezadoNav(L.t("Tesorería", "Treasury"),
                       depositos.cuentaResumen.map { "\(L.mesEnCurso) · \($0)" } ?? L.mesEnCurso)
        .navigationBarTitleDisplayMode(.inline)
        .task { await vm.cargar() }
        .sincronizable { await vm.cargar(); cargarBanco() }
        .task { await depositos.cargar() }
        .task { cargarBanco() }
        .task { await fondos.cargarSaldos() }
        .onReceive(NotificationCenter.default.publisher(for: BancoRepository.cambio)) { _ in cargarBanco() }
        .navigationDestination(isPresented: $abrirDepositos) { DepositosView() }
        .onChange(of: nav?.corteDestacado) { _, id in if id != nil { abrirDepositos = true } }
        .onAppear { if nav?.corteDestacado != nil { abrirDepositos = true } }
    }

    @ViewBuilder
    private var cuadricula: some View {
        if fondos.hayFondos {
            CuadriculaMosaicos(entradas: mosaicos + [mosaicoFondos] + (veBanco ? [mosaicoBanco] : [registro(ancho: false)]),
                               ancha: veBanco ? registro(ancho: true) : nil)
        } else {
            CuadriculaMosaicos(entradas: mosaicos + (veBanco ? [registro(ancho: false), mosaicoBanco] : []),
                               ancha: veBanco ? nil : registro(ancho: true))
        }
    }

    /// La insignia cuenta los restringidos en negativo, y se va sola cuando
    /// vuelven a $0.00 (F4 nota 6).
    private var mosaicoFondos: EntradaMosaico {
        EntradaMosaico(MosaicoHub(icono: "chart.pie",
                                  titulo: L.t("Fondos", "Funds"),
                                  degradado: .morado,
                                  badge: fondos.enNegativo.isEmpty ? nil : fondos.enNegativo.count)) {
            FondosTesoreriaView()
        }
    }

    private func cargarBanco() {
        let e = BancoRepository.estado()
        banco = (e.hayBanco, e.trayendo ? nil : BancoRepository.contador(), e.pideLogin != nil)
    }

    private var mosaicos: [EntradaMosaico] {
                [
                    EntradaMosaico(MosaicoHub(icono: "arrow.left.arrow.right",
                                              titulo: L.t("Movimientos", "Transactions"),
                                              degradado: .esmeralda)) {
                        MovimientosView(tipo: .ingreso)
                    },
                    EntradaMosaico(MosaicoHub(icono: "person.2",
                                              titulo: L.t("Aportantes", "Contributors"),
                                              degradado: .teal)) {
                        MiembrosView()
                    },
                    EntradaMosaico(MosaicoHub(icono: "building.columns",
                                              titulo: L.t("Depósitos", "Deposits"),
                                              degradado: .naranja,
                                              badge: depositos.pendientesCount > 0
                                                  ? depositos.pendientesCount : nil)) {
                        DepositosView()
                    },
                    EntradaMosaico(MosaicoHub(icono: "chart.bar",
                                              titulo: L.t("Reportes", "Reports"),
                                              degradado: .cielo)) {
                        ReportesView()
                    },
                ]
    }

    private func registro(ancho: Bool) -> EntradaMosaico {
        EntradaMosaico(MosaicoHub(icono: "list.bullet.rectangle",
                                  titulo: L.t("Registro", "Log"),
                                  degradado: .pizarra, ancho: ancho)) {
            RegistroView()
        }
    }

    /// Sin banco lleva a «Compara los libros con el banco» (1a), donde se
    /// conecta; con banco, a la bandeja. Insignia: lo que pide a alguien, o
    /// el «!» naranja si el banco pide volver a entrar.
    private var mosaicoBanco: EntradaMosaico {
        EntradaMosaico(MosaicoHub(icono: "banknote",
                                  titulo: L.t("Banco", "Bank"),
                                  degradado: .azul,
                                  badge: banco.hay && !banco.pideLogin && (banco.pendientes ?? 0) > 0 ? banco.pendientes : nil,
                                  aviso: banco.hay && banco.pideLogin)) {
            if banco.hay {
                BancoView()
            } else {
                SeccionBanco()
                    .navigationTitle(L.t("Banco", "Bank"))
                    .navigationBarTitleDisplayMode(.inline)
            }
        }
    }

    /// Cuántos ingresos siguen sin depositar. Era "14" escrito a mano debajo de
    /// un saldo que ahora se calcula.
    private var pieSaldo: String {
        guard let n = vm.data?.sinDepositarCount else { return "" }
        return L.t("\(n) movimiento\(n == 1 ? "" : "s") sin depositar",
                   "\(n) transaction\(n == 1 ? "" : "s") undeposited")
    }

    /// Medidas del handoff: rótulo de 13, cifra de 34 y pie de 15.
    private var kpiSaldo: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L.t("SALDO EN CAJA", "CASH ON HAND"))
                .font(.system(size: 13, weight: .semibold))
                .tracking(0.3)
                .foregroundStyle(.secondary)
            Group {
                if let d = vm.data {
                    AmountText(cents: d.saldoCaja, size: 34)
                } else {
                    Text("—").font(.system(size: 34, weight: .bold)).foregroundStyle(.secondary)
                }
            }
            Text(pieSaldo)
                .font(.system(size: 15))
                .foregroundStyle(.secondary)
        }
    }
}

/// Punto de entrada unificado para Ingresos y Gastos: selector en la barra
/// de navegación que conmuta entre las dos vistas existentes.

// MARK: - Tesorería › Fondos (F4 · F5 · F6)

/// El periodo del detalle de un fondo (F5 nota 1): el mes en curso o el año.
enum PeriodoFondo: Hashable {
    case mes, anio

    /// `[desde, hasta)` de hoy.
    var rango: (desde: Date, hasta: Date) {
        let cal = Calendar.current
        let comp: Set<Calendar.Component> = self == .mes ? [.year, .month] : [.year]
        let desde = cal.date(from: cal.dateComponents(comp, from: Date())) ?? Date()
        let hasta = cal.date(byAdding: self == .mes ? .month : .year, value: 1, to: desde) ?? Date()
        return (desde, hasta)
    }

    /// «Al 1 de octubre» · «Al 1 de enero».
    var alEmpezar: String {
        let f = L.formateador(L.t("d 'de' MMMM", "MMMM d"))
        return L.t("Al ", "As of ") + f.string(from: rango.desde)
    }
}

/// **F4 en el iPhone y en el iPad estrecho**: arriba el saldo de tesorería, el
/// aviso de cada restringido en negativo, cada fondo con lo que entró y salió
/// este mes, y al pie la suma con su check. En el iPad ancho, la tabla del Mac
/// (F4 nota 9).
struct FondosTesoreriaView: View {
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?
    @Environment(\.horizontalSizeClass) private var clase
    @State private var vm = FondosViewModel.compartido
    @State private var traspaso: PedidoTraspaso?
    @State private var abierto: FondoElegido?

    private var puedeEscribir: Bool { Permisos.vigentes(sesion).escribe }
    private var mes: [SaldoFondo] {
        let r = PeriodoFondo.mes.rango
        return vm.periodo(desde: r.desde, hasta: r.hasta)
    }

    var body: some View {
        Group {
            if clase == .regular {
                TablaFondosIPad(saldos: mes) { abierto = FondoElegido(id: $0) }
            } else {
                lista
            }
        }
        .encabezadoNav(L.t("Fondos", "Funds"), L.mesEnCurso)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { traspaso = PedidoTraspaso() } label: {
                    Image(systemName: "arrow.left.arrow.right")
                }
                .disabled(!puedeEscribir)
                .accessibilityLabel(L.t("Traspaso entre fondos", "Transfer between funds"))
            }
        }
        .task { await vm.cargarSaldos() }
        .sincronizable { await vm.cargarSaldos() }
        .sheet(item: $traspaso) { p in HojaTraspasoIOS(pedido: p) }
        .navigationDestination(item: $abierto) { DetalleFondoIOS(fondoId: $0.id) }
    }

    private var lista: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L.t("SALDO DE TESORERÍA", "TREASURY BALANCE"))
                        .font(.system(size: 13, weight: .semibold)).tracking(0.3)
                        .foregroundStyle(.secondary)
                    AmountText(cents: vm.saldoTesoreria, size: 34)
                    Text(L.t("Lo mismo que el Estado financiero", "Same as the financial statement"))
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
                .accessibilityElement(children: .combine)
            }

            ForEach(vm.enNegativo) { s in
                Section { avisoNegativo(s) }
            }

            Section {
                ForEach(mes) { s in
                    Button { abierto = FondoElegido(id: s.fondo?.id) } label: { fila(s) }
                        .buttonStyle(.plain)
                }
                HStack {
                    Text(L.t("Suma de los fondos", "Sum of funds")).font(.body.weight(.semibold))
                    Spacer()
                    Image(systemName: "checkmark").foregroundStyle(Paleta.brand)
                        .accessibilityLabel(L.t("Cuadra", "Matches"))
                    Text(Money.saldo(mes.reduce(0) { $0 + $1.final }))
                        .font(.body.weight(.semibold)).monospacedDigit()
                }
            } footer: {
                Text(L.t("Debajo de cada fondo, lo que entró y salió este mes, traspasos incluidos.",
                         "Under each fund, what came in and went out this month, transfers included."))
            }
        }
        .listStyle(.insetGrouped)
    }

    private func fila(_ s: SaldoFondo) -> some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(s.fondo?.nombre ?? vm.general).font(.body)
                let mov = entroYSalio(s)
                if !mov.isEmpty {
                    Text(mov).font(.caption).foregroundStyle(.secondary).monospacedDigit()
                }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 4) {
                Text(Money.saldo(s.final))
                    .font(.body.weight(.semibold)).monospacedDigit()
                    .foregroundStyle(s.final < 0 ? Paleta.negativo : .primary)
                if let f = s.fondo { PastillaFondo(restringido: f.restringido) }
            }
            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }

    private func avisoNegativo(_ s: SaldoFondo) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Paleta.aviso)
            VStack(alignment: .leading, spacing: 6) {
                Text(L.t("\(s.fondo?.nombre ?? "") está en \(Money.saldo(s.final)). Es restringido.",
                         "\(s.fondo?.nombre ?? "") is at \(Money.saldo(s.final)). It’s restricted."))
                    .font(.subheadline.weight(.semibold))
                if puedeEscribir {
                    Button(L.t("Hacer traspaso", "Make a transfer")) {
                        traspaso = PedidoTraspaso(a: s.fondo?.id, monto: -s.final)
                    }
                    .font(.subheadline)
                    .foregroundStyle(Paleta.enlace)
                    .buttonStyle(.borderless)
                }
            }
        }
        .listRowBackground(Paleta.avisoFill)
    }
}

/// **F4 en el iPad ancho**: la tabla del Mac en el panel, sin inspector; tocar
/// una fila empuja el detalle (F4 nota 9).
private struct TablaFondosIPad: View {
    let saldos: [SaldoFondo]
    let alElegir: (String?) -> Void
    @State private var vm = FondosViewModel.compartido

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top, spacing: 12) {
                    cifra(L.t("SALDO DE TESORERÍA", "TREASURY BALANCE"), vm.saldoTesoreria,
                          L.t("Igual al Estado financiero", "Same as the financial statement"))
                    cifra(L.t("EN FONDOS LIBRES", "IN UNRESTRICTED FUNDS"),
                          saldos.filter { !($0.fondo?.restringido ?? false) }.reduce(0) { $0 + $1.final }, nil)
                    cifra(L.t("EN FONDOS RESTRINGIDOS", "IN RESTRICTED FUNDS"),
                          saldos.filter { $0.fondo?.restringido ?? false }.reduce(0) { $0 + $1.final }, nil)
                }
                .fixedSize(horizontal: false, vertical: true)
                VStack(spacing: 0) {
                    encabezado
                    Divider()
                    ForEach(saldos) { s in
                        Button { alElegir(s.fondo?.id) } label: { renglon(s) }.buttonStyle(.plain)
                        Divider()
                    }
                    renglonSuma
                }
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                Text(L.t("Los traspasos suman $0.00: mueven dinero entre fondos, no entran ni salen de la iglesia.",
                         "Transfers add up to $0.00: they move money between funds; they don’t come into or leave the church."))
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .padding(Esp.pantalla)
        }
        .background(Color(.systemGroupedBackground))
    }

    private func cifra(_ titulo: String, _ c: Centavos, _ pie: String?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(titulo).font(.caption2.weight(.semibold)).tracking(0.3).foregroundStyle(.secondary)
            Text(Money.saldo(c)).font(.title3.weight(.bold)).monospacedDigit()
            if let pie { Text(pie).font(.caption).foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var encabezado: some View {
        HStack {
            Text(L.t("Fondo", "Fund")).frame(maxWidth: .infinity, alignment: .leading)
            Text(PeriodoFondo.mes.alEmpezar).frame(width: 110, alignment: .trailing)
            Text(L.t("Entradas", "In")).frame(width: 100, alignment: .trailing)
            Text(L.t("Salidas", "Out")).frame(width: 100, alignment: .trailing)
            Text(L.t("Traspasos", "Transfers")).frame(width: 100, alignment: .trailing)
            Text(L.t("Saldo", "Balance")).frame(width: 110, alignment: .trailing)
        }
        .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
        .padding(.horizontal, 14).padding(.vertical, 10)
    }

    private func renglon(_ s: SaldoFondo) -> some View {
        HStack {
            HStack(spacing: 8) {
                Text(s.fondo?.nombre ?? vm.general).font(.subheadline.weight(.semibold)).lineLimit(1)
                if s.restringidoEnNegativo {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Paleta.aviso).font(.caption)
                }
                if let f = s.fondo { PastillaFondo(restringido: f.restringido) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(Money.saldo(s.anterior)).frame(width: 110, alignment: .trailing)
            Text(Money.fmt(s.entradas)).frame(width: 100, alignment: .trailing)
            Text(Money.fmt(s.salidas)).frame(width: 100, alignment: .trailing)
            Text(s.traspasos == 0 ? "—" : (s.traspasos > 0 ? "+" : "−") + Money.fmt(abs(s.traspasos)))
                .frame(width: 100, alignment: .trailing)
            Text(Money.saldo(s.final)).fontWeight(.semibold)
                .foregroundStyle(s.final < 0 ? Paleta.negativo : .primary)
                .frame(width: 110, alignment: .trailing)
        }
        .font(.subheadline).monospacedDigit()
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background(s.restringidoEnNegativo ? Paleta.avisoFill : .clear)
        .contentShape(Rectangle())
    }

    private var renglonSuma: some View {
        HStack {
            Text(L.t("Suma de los fondos", "Sum of funds")).frame(maxWidth: .infinity, alignment: .leading)
            Text(Money.saldo(saldos.reduce(0) { $0 + $1.anterior })).frame(width: 110, alignment: .trailing)
            Text(Money.fmt(saldos.reduce(0) { $0 + $1.entradas })).frame(width: 100, alignment: .trailing)
            Text(Money.fmt(saldos.reduce(0) { $0 + $1.salidas })).frame(width: 100, alignment: .trailing)
            Text(Money.fmt(saldos.reduce(0) { $0 + $1.traspasos })).frame(width: 100, alignment: .trailing)
            Text(Money.saldo(saldos.reduce(0) { $0 + $1.final })).frame(width: 110, alignment: .trailing)
        }
        .font(.subheadline.weight(.semibold)).monospacedDigit()
        .padding(.horizontal, 14).padding(.vertical, 12)
    }
}

/// **F5 · el detalle de un fondo**: su pastilla, para qué es y el saldo de hoy;
/// el mes o el año en cuatro cifras que cuadran; el saldo al cierre de cada mes
/// y lo que lo movió, con los traspasos en su forma gris. `fondoId` nil es el
/// General, que tiene el mismo detalle sin «Editar fondo» (F5 nota 9).
struct DetalleFondoIOS: View {
    let fondoId: String?

    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?
    @State private var vm = FondosViewModel.compartido
    @State private var periodo: PeriodoFondo = .mes
    @State private var traspaso: PedidoTraspaso?
    @State private var editando = false
    @State private var movimiento: Movimiento?

    private var puedeEscribir: Bool { Permisos.vigentes(sesion).escribe }
    private var fondo: Fondo? { vm.fondo(fondoId) }
    private var nombre: String { vm.nombre(fondoId) }
    private var cifras: SaldoFondo? {
        let r = periodo.rango
        return vm.periodo(desde: r.desde, hasta: r.hasta).first { $0.id == (fondoId ?? "") }
    }
    private var renglones: [RenglonFondo] {
        let r = periodo.rango
        return vm.renglones(fondo: fondoId, desde: r.desde, hasta: r.hasta)
    }
    private var anio: Int { Calendar.current.component(.year, from: Date()) }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        if let f = fondo { PastillaFondo(restringido: f.restringido) }
                        if let p = fondo?.proposito, !p.isEmpty {
                            Text(p).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    AmountText(cents: vm.saldo(fondoId)?.final ?? 0, size: 34)
                    Picker(L.t("Periodo", "Period"), selection: $periodo) {
                        Text(L.mesSuelto(Date()).capitalized).tag(PeriodoFondo.mes)
                        Text(String(anio)).tag(PeriodoFondo.anio)
                    }
                    .pickerStyle(.segmented)
                    .padding(.top, 4)
                }
                .padding(.vertical, 4)
            }

            if let c = cifras {
                Section {
                    Grid(horizontalSpacing: 12, verticalSpacing: 12) {
                        GridRow {
                            cifra(periodo.alEmpezar, Money.saldo(c.anterior), nil)
                            cifra(L.t("Entradas", "In"), (c.entradas == 0 ? "" : "+") + Money.fmt(c.entradas),
                                  c.entradas == 0 ? nil : Paleta.brand)
                        }
                        GridRow {
                            cifra(L.t("Salidas", "Out"), (c.salidas == 0 ? "" : "−") + Money.fmt(c.salidas), nil)
                            cifra(L.t("Traspasos", "Transfers"),
                                  c.traspasos == 0 ? Money.fmt(0) : (c.traspasos > 0 ? "+" : "−") + Money.fmt(abs(c.traspasos)), nil)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }

            Section {
                BarrasCierreFondo(meses: vm.barrasDelAnio(fondo: fondoId, anio: anio, corto: true))
                    .padding(.vertical, 6)
            } header: {
                Text(L.t("Saldo al cierre de cada mes", "Balance at each month’s close")).textCase(nil)
            }

            ForEach(gruposPorMes, id: \.0) { titulo, filas in
                Section {
                    ForEach(filas) { r in renglon(r) }
                } header: { Text(titulo).textCase(nil) }
            }
            if renglones.isEmpty {
                Section {
                    Text(L.t("Nada movió este fondo en el periodo.", "Nothing moved this fund in the period."))
                        .foregroundStyle(.secondary)
                }
            } else {
                Section {} footer: {
                    Text(L.t("Un traspaso no es ingreso ni gasto: no entra en el Estado financiero ni en el presupuesto.",
                             "A transfer isn’t income or an expense: it’s not in the financial statement or the budget."))
                }
            }
        }
        .listStyle(.insetGrouped)
        .encabezadoNav(nombre, nil)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if puedeEscribir {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        if fondo != nil {
                            Button { editando = true } label: { Label(L.t("Editar fondo", "Edit fund"), systemImage: "pencil") }
                        }
                        Button { traspaso = PedidoTraspaso(a: fondoId) } label: {
                            Label(L.t("Traspaso", "Transfer"), systemImage: "arrow.left.arrow.right")
                        }
                    } label: { Image(systemName: "ellipsis") }
                    .accessibilityLabel(L.t("Más", "More"))
                }
            }
        }
        .task { await vm.cargarSaldos(); await vm.cargarActas() }
        .sheet(item: $traspaso) { p in HojaTraspasoIOS(pedido: p) }
        .sheet(isPresented: $editando) {
            NavigationStack {
                FichaFondoIOS(original: fondo, puedeEscribir: puedeEscribir) { editando = false }
            }
        }
        .navigationDestination(item: $movimiento) { MovimientoDetalle(m: $0) }
    }

    /// Por mes, el más reciente primero: «Movimientos de octubre», «Septiembre».
    private var gruposPorMes: [(String, [RenglonFondo])] {
        let cal = Calendar.current
        var orden: [Date] = []
        var porMes: [Date: [RenglonFondo]] = [:]
        for r in renglones {
            let m = cal.date(from: cal.dateComponents([.year, .month], from: r.fecha)) ?? r.fecha
            if porMes[m] == nil { orden.append(m) }
            porMes[m, default: []].append(r)
        }
        return orden.enumerated().map { i, m in
            let nombreMes = L.mesSuelto(m)
            let titulo = i == 0 ? L.t("Movimientos de \(nombreMes)", "\(nombreMes.capitalized) activity")
                                : nombreMes.capitalized
            return (titulo, porMes[m] ?? [])
        }
    }

    private func cifra(_ titulo: String, _ valor: String, _ color: Color?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(titulo).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
            Text(valor).font(.body.weight(.semibold)).monospacedDigit()
                .foregroundStyle(color ?? .primary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func renglon(_ r: RenglonFondo) -> some View {
        switch r {
        case .movimiento(let m):
            Button { movimiento = m } label: {
                HStack(spacing: 12) {
                    Image(systemName: m.tipo == .ingreso ? "arrow.down" : "arrow.up")
                        .font(.caption.weight(.bold)).foregroundStyle(.white)
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(m.tipo == .ingreso ? Paleta.brand : Color.secondary))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(m.nota.flatMap { $0.isEmpty ? nil : $0 } ?? m.titular).lineLimit(1)
                        Text("\(Fechas.corta(m.fecha)) · \(Catalogos.etiquetaDeCategoria(m.categoria))")
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    Text((m.tipo == .ingreso ? "+" : "−") + Money.fmt(m.monto))
                        .font(.body.weight(.semibold)).monospacedDigit()
                        .foregroundStyle(m.tipo == .ingreso ? Paleta.brand : .primary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        case .traspaso(let t, let entra):
            Button { if puedeEscribir { traspaso = PedidoTraspaso(original: t) } } label: {
                HStack(spacing: 12) {
                    IconoTraspaso()
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entra ? L.t("Traspaso desde \(vm.nombre(t.de))", "Transfer from \(vm.nombre(t.de))")
                                   : L.t("Traspaso a \(vm.nombre(t.a))", "Transfer to \(vm.nombre(t.a))"))
                            .lineLimit(2)
                        Text([Fechas.corta(t.fecha), vm.folioActa(t.acta).map { L.t("Acta \($0)", "Minutes \($0)") }]
                                .compactMap { $0 }.joined(separator: " · "))
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    Text((entra ? "+" : "−") + Money.fmt(t.monto))
                        .font(.body.weight(.semibold)).monospacedDigit()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .listRowBackground(Color.secondary.opacity(0.08))
        }
    }
}

/// **F6 · la hoja de traspaso entre fondos.** Enseña cómo quedan los dos fondos
/// antes de hacerlo y que el saldo de tesorería no cambia. «Hacer» se queda
/// vivo: si falta algo, lo dice y lleva el foco (§4, «Comenzar»). Avisa al
/// sacar de un restringido o dejar «De» en negativo, sin impedir. Al editar,
/// trae quién lo hizo y cuándo, y «Eliminar traspaso…».
struct HojaTraspasoIOS: View {
    let pedido: PedidoTraspaso

    @Environment(\.dismiss) private var cerrar
    @State private var vm = FondosViewModel.compartido
    @State private var montoTexto = ""
    @State private var de: String? = nil
    @State private var a: String? = nil
    @State private var fecha = Date()
    @State private var motivo = ""
    @State private var acta: String? = nil
    @State private var error: String?
    @State private var preguntandoBorrar = false
    @State private var guardando = false
    @FocusState private var enfocado: Campo?

    private enum Campo { case monto, motivo }

    private var original: TraspasoFondo? { pedido.original }
    private var monto: Centavos { Money.desdeTexto(montoTexto) ?? 0 }

    /// El General, los activos y, si el traspaso apunta a un archivado, ese.
    private var opciones: [Fondo] {
        var o = vm.activos
        for id in [original?.de, original?.a].compactMap({ $0 }) where !o.contains(where: { $0.id == id }) {
            if let f = vm.fondo(id) { o.append(f) }
        }
        return o
    }

    /// El saldo de hoy sin este traspaso, si se está editando.
    private func tiene(_ id: String?) -> Centavos {
        var s = vm.saldo(id)?.final ?? 0
        if let o = original {
            if o.de == id { s += o.monto }
            if o.a == id { s -= o.monto }
        }
        return s
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("$0.00", text: $montoTexto)
                        .font(.system(size: 34, weight: .bold)).monospacedDigit()
                        .multilineTextAlignment(.center)
                        .keyboardType(.decimalPad)
                        .focused($enfocado, equals: .monto)
                        .accessibilityLabel(L.t("Monto", "Amount"))
                }
                Section {
                    selector(L.t("De", "From"), $de)
                    selector(L.t("A", "To"), $a)
                }
                Section {
                    DatePicker(L.t("Fecha", "Date"), selection: $fecha, displayedComponents: .date)
                    LabeledContent(L.t("Motivo", "Reason")) {
                        TextField(L.t("Para qué", "What for"), text: $motivo)
                            .multilineTextAlignment(.trailing)
                            .focused($enfocado, equals: .motivo)
                    }
                    Picker(L.t("Acta · opcional", "Minutes · optional"), selection: $acta) {
                        Text(L.t("Ninguna", "None")).tag(String?.none)
                        ForEach(vm.actas) { a in
                            Text("\(a.folio) · \(Fechas.diaLegible(a.fecha))").tag(Optional(a.id))
                        }
                    }
                }
                let avisos = vm.avisosTraspaso(de: de, monto: monto, original: original)
                if !avisos.isEmpty {
                    Section {
                        ForEach(avisos, id: \.self) { t in
                            Label(t, systemImage: "exclamationmark.triangle.fill")
                                .font(.subheadline).foregroundStyle(Paleta.aviso)
                        }
                    }
                }
                if de != a {
                    Section {
                        comoQueda(de, -monto)
                        comoQueda(a, monto)
                    } header: { Text(L.t("Cómo quedan", "How they end up")).textCase(nil) } footer: {
                        Text(L.t("El saldo de tesorería no cambia: \(Money.saldo(vm.saldoTesoreria)).",
                                 "The treasury balance doesn’t change: \(Money.saldo(vm.saldoTesoreria))."))
                    }
                }
                if let error {
                    Section { Text(error).foregroundStyle(Paleta.negativo) }
                }
                if let o = original {
                    Section {
                        if let quien = o.registradoPor, !quien.isEmpty {
                            LabeledContent(L.t("Lo hizo", "Made by"), value: quien)
                        }
                        if let cuando = o.creadoEn.flatMap(Fechas.desdeISO) {
                            LabeledContent(L.t("Anotado", "Recorded"), value: Fechas.cortaConHora(cuando, hora: horaDe(cuando)))
                        }
                        Button(L.t("Eliminar traspaso…", "Delete transfer…"), role: .destructive) { preguntandoBorrar = true }
                    } footer: {
                        Text(L.t("Eliminarlo devuelve los \(Money.fmt(o.monto)) a \(vm.nombre(o.de)). Queda en el Registro.",
                                 "Deleting it returns the \(Money.fmt(o.monto)) to \(vm.nombre(o.de)). It stays in the Log."))
                    }
                }
            }
            .navigationTitle(L.t("Traspaso entre fondos", "Transfer between funds"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { cerrar() } label: { Image(systemName: "xmark") }
                        .accessibilityLabel(L.t("Cancelar", "Cancel"))
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(original == nil ? L.t("Hacer", "Make") : L.t("Guardar", "Save")) { Task { await hacer() } }
                        .disabled(guardando)
                }
            }
            .confirmationDialog(L.t("¿Eliminar este traspaso?", "Delete this transfer?"),
                                isPresented: $preguntandoBorrar, titleVisibility: .visible) {
                Button(L.t("Eliminar", "Delete"), role: .destructive) { Task { await borrar() } }
            }
        }
        .task {
            await vm.cargarActas()
            if let o = original {
                montoTexto = Money.fmt(o.monto); de = o.de; a = o.a; fecha = o.fecha
                motivo = o.motivo ?? ""; acta = o.acta
            } else {
                de = pedido.de; a = pedido.a
                // «Hacer traspaso» al restringido en negativo: del General, si
                // el destino no es el General.
                if de == a { de = nil; if a == nil { a = vm.activos.first?.id } }
                if let m = pedido.monto, m > 0 { montoTexto = Money.fmt(m) }
                if montoTexto.isEmpty { enfocado = .monto }
            }
        }
    }

    private func horaDe(_ d: Date) -> String {
        L.formateador("h:mm a").string(from: d)
    }

    private func selector(_ titulo: String, _ valor: Binding<String?>) -> some View {
        Picker(selection: valor) {
            Text(vm.general).tag(String?.none)
            ForEach(opciones) { f in
                if f.restringido {
                    Label(f.nombre, systemImage: "lock.fill").tag(Optional(f.id))
                } else {
                    Text(f.nombre).tag(Optional(f.id))
                }
            }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(titulo)
                Text(L.t("Tiene \(Money.saldo(tiene(valor.wrappedValue)))", "Has \(Money.saldo(tiene(valor.wrappedValue)))"))
                    .font(.caption)
                    .foregroundStyle(tiene(valor.wrappedValue) < 0 ? Paleta.negativo : .secondary)
            }
        }
        .pickerStyle(.menu)
    }

    private func comoQueda(_ id: String?, _ cambio: Centavos) -> some View {
        let antes = tiene(id)
        return HStack {
            Text(vm.nombre(id))
            Spacer()
            Text(Money.saldo(antes)).foregroundStyle(antes < 0 ? Paleta.negativo : .secondary)
            Image(systemName: "arrow.right").font(.caption).foregroundStyle(.secondary)
            Text(Money.saldo(antes + cambio)).fontWeight(.semibold)
                .foregroundStyle(antes + cambio < 0 ? Paleta.negativo : .primary)
        }
        .monospacedDigit()
        .accessibilityElement(children: .combine)
    }

    private func hacer() async {
        guard monto > 0 else {
            error = L.t("Falta el monto.", "The amount is missing."); enfocado = .monto; return
        }
        guard de != a else {
            error = L.t("«De» y «A» son el mismo fondo.", "«From» and «To» are the same fund."); return
        }
        guardando = true
        defer { guardando = false }
        let limpio = motivo.trimmingCharacters(in: .whitespaces)
        let t = TraspasoFondo(id: original?.id ?? UUID().uuidString, fecha: fecha, de: de, a: a, monto: monto,
                              motivo: limpio.isEmpty ? nil : limpio, acta: acta,
                              registradoPor: original?.registradoPor ?? (autorActual.isEmpty ? nil : autorActual),
                              registradoPorId: original?.registradoPorId,
                              creadoEn: original?.creadoEn ?? Fechas.iso())
        do {
            try await vm.guardar(t)
            cerrar()
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func borrar() async {
        guard let o = original else { return }
        do {
            try await vm.eliminar(o)
            cerrar()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// **F7 · la tarjeta «Fondos» de Inicio**: hasta tres fondos de mayor a menor
/// saldo, sin el General; un restringido en negativo entra siempre, con el
/// triángulo. Abajo, el General y el saldo de tesorería (F4 nota 4). En el
/// iPad va a lo ancho, en su propia fila (P7/F7 = Mac).
struct TarjetaFondosInicio<Enlace: View>: View {
    @ViewBuilder let enlace: Enlace
    @State private var vm = FondosViewModel.compartido

    private var principales: [SaldoFondo] {
        let otros = vm.saldos.filter { $0.fondo?.activo ?? false }
        let negativos = otros.filter(\.restringidoEnNegativo)
        let resto = otros.filter { !$0.restringidoEnNegativo }.sorted { $0.final > $1.final }
        return (resto.prefix(max(0, 3 - negativos.count)) + negativos).sorted {
            $0.restringidoEnNegativo == $1.restringidoEnNegativo ? $0.final > $1.final : !$0.restringidoEnNegativo
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(L.t("Fondos", "Funds")).font(.headline.weight(.semibold))
                Text("\(vm.saldos.count)")
                    .font(.caption2.weight(.bold)).foregroundStyle(Color(.systemBackground))
                    .frame(minWidth: 18, minHeight: 18)
                    .background(Circle().fill(Color.primary))
                    .accessibilityLabel(L.t("\(vm.saldos.count) fondos", "\(vm.saldos.count) funds"))
                Spacer()
                enlace
            }
            .padding(.vertical, -6)
            VStack(spacing: 0) {
                ForEach(principales) { s in
                    fila(s.fondo?.nombre ?? "", s.final, fondo: s.fondo, triangulo: s.restringidoEnNegativo)
                }
                Divider().padding(.vertical, 4)
                fila(vm.general, vm.saldo(nil)?.final ?? 0, fondo: nil, triangulo: false)
                HStack {
                    Text(L.t("Saldo de tesorería", "Treasury balance")).font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(Money.saldo(vm.saldoTesoreria)).font(.subheadline.weight(.semibold)).monospacedDigit()
                }
                .padding(.vertical, 8)
            }
            .padding(.horizontal, Esp.tarjeta)
            .padding(.vertical, 4)
            .background(Color(.secondarySystemGroupedBackground),
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color(.separator), lineWidth: 0.75))
        }
    }

    private func fila(_ nombre: String, _ saldo: Centavos, fondo: Fondo?, triangulo: Bool) -> some View {
        HStack(spacing: 8) {
            Text(nombre).font(.subheadline).lineLimit(1)
            if triangulo {
                Image(systemName: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(Paleta.aviso)
                    .accessibilityLabel(L.t("Restringido en negativo", "Restricted fund below zero"))
            }
            Spacer(minLength: 8)
            if let f = fondo {
                if f.restringido {
                    Image(systemName: "lock.fill").font(.caption2).foregroundStyle(Paleta.morado)
                        .padding(5).background(Circle().fill(Paleta.morado.opacity(0.15)))
                        .accessibilityLabel(L.t("Restringido", "Restricted"))
                } else {
                    PastillaFondo(restringido: false)
                }
            }
            Text(Money.saldo(saldo)).font(.subheadline.weight(.semibold)).monospacedDigit()
                .foregroundStyle(saldo < 0 ? Paleta.negativo : .primary)
        }
        .padding(.vertical, 8)
    }
}
