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
    @State private var presupuesto = PresupuestoViewModel.compartido
    @State private var cierre = CierreViewModel.compartido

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
        .task { await presupuesto.cargar() }
        .task { await cierre.cargar() }
        .onReceive(NotificationCenter.default.publisher(for: BancoRepository.cambio)) { _ in cargarBanco() }
        .navigationDestination(isPresented: $abrirDepositos) { DepositosView() }
        .onChange(of: nav?.corteDestacado) { _, id in if id != nil { abrirDepositos = true } }
        .onAppear { if nav?.corteDestacado != nil { abrirDepositos = true } }
    }

    /// **La regla de la cuadrícula**: los cinco de siempre, Fondos si la
    /// iglesia separa fondos, Presupuesto y Banco si es en dólares. Si la
    /// cuenta queda impar, el Registro entra en la cuadrícula para no dejar un
    /// hueco; si queda par, va a lo ancho.
    private var cuadricula: some View {
        let entradas = mosaicos + (fondos.hayFondos ? [mosaicoFondos] : []) + [mosaicoPresupuesto]
            + (veBanco ? [mosaicoBanco] : [])
        let impar = entradas.count % 2 == 1
        return CuadriculaMosaicos(entradas: entradas + (impar ? [registro(ancho: false)] : []),
                                  ancha: impar ? nil : registro(ancho: true))
    }

    /// La insignia, en rojo: las categorías de gasto que se pasaron en el año.
    private var mosaicoPresupuesto: EntradaMosaico {
        EntradaMosaico(MosaicoHub(icono: "gauge.with.dots.needle.33percent",
                                  titulo: L.t("Presupuesto", "Budget"),
                                  degradado: .azul,
                                  badge: presupuesto.sePasaronEnElAnio > 0 ? presupuesto.sePasaronEnElAnio : nil)) {
            PresupuestoIOS()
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
                    // C1: detrás de Depósitos. La insignia, un mes por cerrar o
                    // que espera la firma de quien mira; nunca pasa de 1.
                    EntradaMosaico(MosaicoHub(icono: "calendar.badge.checkmark",
                                              titulo: L.t("Cierre de mes", "Month-end close"),
                                              degradado: .verde,
                                              badge: cierre.insignia)) {
                        CierreDeMesView()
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
    /// El mes en curso, o un año entero.
    case mes, anio(Int)

    /// `[desde, hasta)`.
    var rango: (desde: Date, hasta: Date) {
        let cal = Calendar.current
        let partes: DateComponents
        if case .anio(let a) = self { partes = DateComponents(year: a) }
        else { partes = cal.dateComponents([.year, .month], from: Date()) }
        let desde = cal.date(from: partes) ?? Date()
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
    /// El que se mira: el elegido, o el de hoy.
    private var anio: Int { Calendar.current.component(.year, from: periodo.rango.desde) }
    /// El último año elegido: se conserva al ir y volver del mes.
    @State private var anioElegido = Calendar.current.component(.year, from: Date())
    /// Los años en que algo movió este fondo, y el de hoy. Sin esto, cada 1 de
    /// enero dejaba de llegarse a los traspasos del año que acababa.
    private var anios: [Int] {
        let hoy = Calendar.current.component(.year, from: Date())
        let con = vm.renglones(fondo: fondoId, desde: .distantPast, hasta: PeriodoFondo.anio(hoy).rango.hasta)
            .map { Calendar.current.component(.year, from: $0.fecha) }
        return Set(con + [hoy]).sorted()
    }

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
                        Text(String(anioElegido)).tag(PeriodoFondo.anio(anioElegido))
                    }
                    .pickerStyle(.segmented)
                    .padding(.top, 4)
                    // El mismo selector de años que la lista del cierre.
                    if periodo != .mes, anios.count > 1 {
                        Picker(L.t("Año", "Year"), selection: Binding(get: { anioElegido }, set: { anioElegido = $0; periodo = .anio($0) })) {
                            ForEach(anios, id: \.self) { Text(String($0)).tag($0) }
                        }
                        .pickerStyle(.segmented)
                    }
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

    /// «Hacer un traspaso en noviembre», desde uno de un mes cerrado: la hoja
    /// deja de mirar aquel y empieza otro.
    @State private var haciendoOtro = false
    @State private var candado = CandadoDeMeses.compartido
    private var original: TraspasoFondo? { haciendoOtro ? nil : pedido.original }
    /// C12e: ya movió saldos que se cerraron. Se ve; no se cambia.
    private var cerrado: Bool { original.map { candado.bloqueado(periodo: CandadoDeMeses.periodo(delDia: $0.fecha)) } ?? false }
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
                if let o = original, cerrado {
                    Section {
                        FranjaMesCerrado(periodo: CandadoDeMeses.periodo(delDia: o.fecha), caso: .traspaso) { otro() }.filaSuelta()
                    }
                }
                Section {
                    TextField("$0.00", text: $montoTexto)
                        .font(.system(size: 34, weight: .bold)).monospacedDigit()
                        .multilineTextAlignment(.center)
                        .keyboardType(.decimalPad)
                        .focused($enfocado, equals: .monto)
                        .accessibilityLabel(L.t("Monto", "Amount"))
                }
                .disabled(cerrado)
                Section {
                    selector(L.t("De", "From"), $de)
                    selector(L.t("A", "To"), $a)
                }
                .disabled(cerrado)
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
                .disabled(cerrado)
                if !cerrado, candado.bloqueado(periodo: CandadoDeMeses.periodo(delDia: fecha)) {
                    Section { AvisoFechaCerrada(fecha: $fecha, que: L.t("Un traspaso", "A transfer"), soloDia: true).filaSuelta() }
                }
                let avisos = cerrado ? [] : vm.avisosTraspaso(de: de, monto: monto, original: original)
                if !avisos.isEmpty {
                    Section {
                        ForEach(avisos, id: \.self) { t in
                            Label(t, systemImage: "exclamationmark.triangle.fill")
                                .font(.subheadline).foregroundStyle(Paleta.aviso)
                        }
                    }
                }
                if de != a, !cerrado {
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
                            .disabled(cerrado)
                    } footer: {
                        if !cerrado {
                            Text(L.t("Eliminarlo devuelve los \(Money.fmt(o.monto)) a \(vm.nombre(o.de)). Queda en el Registro.",
                                     "Deleting it returns the \(Money.fmt(o.monto)) to \(vm.nombre(o.de)). It stays in the Log."))
                        }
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
                        .disabled(guardando || cerrado || candado.bloqueado(periodo: CandadoDeMeses.periodo(delDia: fecha)))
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

    private func otro() {
        haciendoOtro = true
        montoTexto = ""; motivo = ""; acta = nil
        fecha = candado.primerDiaAbierto ?? Date()
        enfocado = .monto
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
            error = L.t("«De» y «A» son el mismo fondo.", "“From” and “To” are the same fund."); return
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

// MARK: - Presupuesto (P1 · P2 · P3 · P4 · P5 · P7)

/// **El presupuesto del año** (P1), o el año vacío (P5). En el iPad ancho, la
/// lista en una columna y el detalle de la fila elegida al lado (P1 nota 1 del
/// iPad); en el teléfono y el iPad estrecho, la fila empuja su detalle.
struct PresupuestoIOS: View {
    /// **Reportes › Presupuesto** (P1 nota 8): solo el aprobado, sin Editar,
    /// Aprobar ni Reabrir. Es lo que ve la secretaría.
    var soloLectura = false
    /// Dentro de la columna de Reportes en el iPad, que ya tiene su barra.
    var embebido = false
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?
    @Environment(\.horizontalSizeClass) private var clase
    @State private var vm = PresupuestoViewModel.compartido
    @State private var fondos = FondosViewModel.compartido
    @State private var vista: VistaPresupuesto = .anio
    @State private var abierta: FilaPresupuesto?
    @State private var elegida: FilaPresupuesto?
    @State private var editando = false
    /// En el iPad ancho el editor no es una hoja: ocupa el panel (P3 iPad).
    @State private var editandoEnPila = false
    @State private var aprobando = false
    @State private var copiando = false
    @State private var preguntandoReabrir = false
    @State private var pdf: PresupuestoPDFSheet.Pedido?
    @State private var error: String?

    private var permisos: Permisos { Permisos.vigentes(sesion) }
    private var puedeEditar: Bool { !soloLectura && permisos.escribe && permisos.ve(.tesoreria) }
    /// Lo que se puede enseñar en solo lectura: lo aprobado, también mientras
    /// se reabre (se enseña la copia aprobada).
    private var hayAprobado: Bool { vm.aprobado || vm.reabierto }
    private var esAdmin: Bool { (sesion?.perfil.rol ?? .administrador) == .administrador }

    var body: some View {
        Group {
            if soloLectura && !hayAprobado {
                ContentUnavailableView(
                    L.t("El presupuesto de \(String(vm.anio)) todavía no se aprueba", "The \(String(vm.anio)) budget isn’t approved yet"),
                    systemImage: "gauge.with.dots.needle.33percent",
                    description: Text(L.t("Sale aquí cuando el administrador lo apruebe.", "It shows up here once the administrator approves it.")))
            } else if vm.presupuesto == nil {
                vacio
            } else if clase == .regular && !embebido {
                HStack(spacing: 0) {
                    lista.frame(width: 360)
                    Divider()
                    if let f = elegida ?? vm.resumen(vista).filas.first {
                        DetallePresupuestoIOS(fila: f, vista: vista, enPanel: true).id(f.id)
                    } else {
                        Color(.systemGroupedBackground)
                    }
                }
            } else {
                lista
            }
        }
        .modifier(EncabezadoSiNoEmbebido(embebido: embebido, titulo: L.t("Presupuesto \(String(vm.anio))", "\(String(vm.anio)) budget"),
                                         subtitulo: vm.estadoLegible))
        .toolbar {
            if vm.presupuesto != nil && (!soloLectura || hayAprobado) {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        // **El año, también con uno creado.** El selector solo
                        // estaba en P5 (el año vacío): con 2026 hecho no había
                        // forma de llegar a 2027 en el iPhone. El diseño no lo
                        // dibuja en P1; aquí no cambia la pantalla.
                        if !soloLectura {
                            Picker(selection: $vm.anio) {
                                ForEach(aniosElegibles, id: \.self) { Text(String($0)).tag($0) }
                            } label: {
                                Label(L.t("Año", "Year"), systemImage: "calendar")
                            }
                            .pickerStyle(.menu)
                        }
                        if puedeEditar && !(vm.aprobado) {
                            Button { editar() } label: { Label(L.t("Editar", "Edit"), systemImage: "pencil") }
                        }
                        if puedeEditar && vm.aprobado {
                            Button { preguntandoReabrir = true } label: {
                                Label(L.t("Reabrir…", "Reopen…"), systemImage: "lock.open")
                            }
                            .disabled(!esAdmin)
                        } else if puedeEditar {
                            Button { aprobando = true } label: {
                                Label(L.t("Aprobar…", "Approve…"), systemImage: "checkmark.seal")
                            }
                            .disabled(!esAdmin)
                        }
                        Button { verPDF() } label: { Label(L.t("Ver PDF", "View PDF"), systemImage: "doc.text") }
                    } label: { Image(systemName: "ellipsis") }
                    .accessibilityLabel(L.t("Más", "More"))
                }
            }
        }
        .task { await vm.cargar(); await fondos.cargarSaldos(); await fondos.cargarActas() }
        .sincronizable { await vm.cargar() }
        .onChange(of: vm.anio) { elegida = nil; Task { await vm.cargar() } }
        .navigationDestination(item: $abierta) { f in DetallePresupuestoIOS(fila: f, vista: vista) }
        // Al cerrar el editor la copia ya no se deshace (aquí y no en el
        // `onDisappear` del editor, que salta también al abrir un reparto).
        .sheet(isPresented: $editando, onDismiss: { vm.olvidarCopia(); Task { await vm.cargar() } }) { EditorPresupuestoIOS() }
        .sheet(isPresented: $aprobando) { AprobarPresupuestoIOS() }
        .sheet(isPresented: $copiando) { CopiarPresupuestoIOS { editar() } }
        .navigationDestination(isPresented: $editandoEnPila) { EditorPresupuestoIPad() }
        .onChange(of: editandoEnPila) { _, abierto in if !abierto { vm.olvidarCopia(); Task { await vm.cargar() } } }
        .sheet(item: $pdf) { PresupuestoPDFSheet(pedido: $0) }
        .confirmationDialog(L.t("¿Reabrir el presupuesto \(String(vm.anio))?", "Reopen the \(String(vm.anio)) budget?"),
                            isPresented: $preguntandoReabrir, titleVisibility: .visible) {
            Button(L.t("Reabrir", "Reopen")) {
                Task { do { try await vm.reabrir() } catch { self.error = error.localizedDescription } }
            }
        } message: {
            Text(L.t("Reabrir el presupuesto \(String(vm.anio)) aprobado. Vuelve a borrador hasta que se apruebe otra vez, y queda en el Registro.",
                     "Reopen the approved \(String(vm.anio)) budget. It goes back to draft until it’s approved again, and it’s logged."))
        }
        .alert(L.t("No se pudo", "Couldn’t do it"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button(L.t("Entendido", "OK"), role: .cancel) {}
        } message: { Text(error ?? "") }
    }

    private func editar() {
        if clase == .regular && !embebido { editandoEnPila = true } else { editando = true }
    }

    /// El año pasado, este y el que viene, como el selector de P5 y el del Mac.
    private var aniosElegibles: [Int] {
        let hoy = Calendar.current.component(.year, from: Date())
        return [hoy - 1, hoy, hoy + 1]
    }

    private func verPDF() {
        let r = vm.resumen(vista)
        pdf = .init(hoja: PresupuestoHojaPDF(anio: vm.anio, periodo: vm.nombre(vista), resumen: r, estado: vm.estadoLegible,
                                             nombreFondo: fondos.nombre),
                    nombre: L.t("Presupuesto-\(vm.anio)", "Budget-\(vm.anio)"))
    }

    // MARK: P5 · el año vacío

    private var vacio: some View {
        ScrollView {
            VStack(spacing: 16) {
                Picker(L.t("Año", "Year"), selection: $vm.anio) {
                    ForEach(aniosElegibles, id: \.self) { Text(String($0)).tag($0) }
                }
                .pickerStyle(.segmented)
                Image(systemName: "gauge.with.dots.needle.33percent").font(.system(size: 36)).foregroundStyle(.secondary)
                    .padding(.top, 40)
                Text(L.t("Aún no hay presupuesto para \(String(vm.anio))", "There’s no budget for \(String(vm.anio)) yet"))
                    .font(.title2.weight(.bold)).multilineTextAlignment(.center)
                Text(L.t("Cuánto piensa la iglesia recibir y gastar en el año, por categoría. Después Tamio lo compara con lo real cada mes.",
                         "How much the church plans to receive and spend this year, by category. Then Tamio compares it with the actual figures each month."))
                    .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                if puedeEditar {
                    if vm.puedeCopiar {
                        Button { copiando = true } label: {
                            Label(L.t("Copiar de \(String(vm.anio - 1))…", "Copy from \(String(vm.anio - 1))…"), systemImage: "doc.on.doc")
                                .fontWeight(.semibold).frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.glassProminent).tint(Paleta.brand).controlSize(.large)
                    }
                    Button {
                        Task { try? await vm.empezarEnBlanco(); editar() }
                    } label: {
                        Text(L.t("Empezar en blanco", "Start blank")).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glass).controlSize(.large)
                    if vm.puedeCopiar {
                        Text(L.t("Al copiar eliges lo presupuestado o lo real de \(String(vm.anio - 1)) y un ajuste para todo, como +5 %.",
                                 "When copying you pick \(String(vm.anio - 1))’s budget or actual figures and an adjustment for everything, like +5%."))
                            .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                }
            }
            .padding(Esp.pantalla)
        }
        .background(Color(.systemGroupedBackground))
    }

    // MARK: P1 · la lista

    private var lista: some View {
        let r = vm.resumen(vista)
        return List {
            Section {
                Picker(L.t("Vista", "View"), selection: $vista) {
                    Text(vm.nombre(.mes(vm.mesActual))).tag(VistaPresupuesto.mes(vm.mesActual))
                    Text(vm.nombre(.acumulado)).tag(VistaPresupuesto.acumulado)
                    Text(vm.nombre(.anio)).tag(VistaPresupuesto.anio)
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
            }
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    if vista == .anio {
                        HStack {
                            Text(L.t("VA EL \(Int((vm.fraccionDelAnio * 100).rounded())) % DEL AÑO", "\(Int((vm.fraccionDelAnio * 100).rounded()))% OF THE YEAR GONE"))
                                .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                            Spacer()
                            Text(L.t("\(vm.diasParaCerrar) días para cerrar", "\(vm.diasParaCerrar) days to close"))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    total(L.t("Gastos", "Expenses"), r.gastosReales, r.gastosPresupuestados, ingreso: false, fraccion: r.fraccion)
                    total(L.t("Ingresos", "Income"), r.ingresosReales, r.ingresosPresupuestados, ingreso: true, fraccion: r.fraccion)
                    if r.pendientes > 0 {
                        Text(L.t("No incluye \(r.pendientes) pendiente\(r.pendientes == 1 ? "" : "s") por \(Money.fmt(r.pendientesSuma)).",
                                 "Excludes \(r.pendientes) pending for \(Money.fmt(r.pendientesSuma))."))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }
            grupos(r.gastos, titulo: L.t("Gastos", "Expenses"), fraccion: r.fraccion)
            grupos(r.ingresos, titulo: L.t("Ingresos", "Income"), fraccion: r.fraccion)
        }
        .listStyle(.insetGrouped)
    }

    private func total(_ titulo: String, _ real: Centavos, _ presu: Centavos, ingreso: Bool, fraccion: Double?) -> some View {
        let est = CalculadoraPresupuesto.estado(ingreso: ingreso, presupuestado: presu, real: real, fraccion: fraccion)
        let pct = presu > 0 ? Int((Double(real) / Double(presu) * 100).rounded()) : 0
        return VStack(alignment: .leading, spacing: 6) {
            // En la columna del iPad no cabe en un renglón: el % sube junto al
            // título y las cifras bajan.
            ViewThatFits(in: .horizontal) {
                HStack {
                    Text(titulo).font(.headline)
                    Spacer()
                    Text("\(Money.fmt(real))").font(.subheadline.weight(.semibold)).monospacedDigit()
                    + Text(presu > 0 ? L.t(" de \(Money.fmt(presu)) · \(pct) %", " of \(Money.fmt(presu)) · \(pct)%") : "").font(.subheadline).foregroundStyle(.secondary)
                }
                .lineLimit(1)
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(titulo).font(.headline)
                        Spacer()
                        if presu > 0 { Text("\(pct) %").font(.subheadline.weight(.semibold)).monospacedDigit() }
                    }
                    Text("\(Money.fmt(real))").font(.subheadline.weight(.semibold)).monospacedDigit()
                    + Text(presu > 0 ? L.t(" de \(Money.fmt(presu))", " of \(Money.fmt(presu))") : "").font(.subheadline).foregroundStyle(.secondary)
                }
            }
            // **Sin nada presupuestado, sin comparación** (Iván, 2-nov): decía
            // «de $0.00 · 0 %» con la barra vacía. Sale solo lo que entró, como
            // una categoría sin línea.
            if presu > 0 {
                BarraPresupuesto(proporcion: Double(real) / Double(presu), estado: est, fraccion: fraccion, alto: 8)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// Agrupado por fondo solo si alguna línea lo usa (P1 nota 4).
    @ViewBuilder
    private func grupos(_ filas: [FilaPresupuesto], titulo: String, fraccion: Double?) -> some View {
        let conFondo = fondos.hayFondos && filas.contains { $0.fondo != nil }
        if conFondo {
            let porFondo = Dictionary(grouping: filas) { $0.fondo ?? "" }
            ForEach(porFondo.keys.sorted { ($0.isEmpty ? 0 : 1, $0) < ($1.isEmpty ? 0 : 1, $1) }, id: \.self) { k in
                Section {
                    ForEach(porFondo[k] ?? []) { f in filaBoton(f, fraccion: fraccion) }
                } header: {
                    HStack(spacing: 6) {
                        Text("\(titulo) · \(fondos.nombre(k.isEmpty ? nil : k))").textCase(nil)
                        if let fo = fondos.fondo(k), fo.restringido { PastillaFondo(restringido: true) }
                    }
                }
            }
        } else if !filas.isEmpty {
            Section {
                ForEach(filas) { f in filaBoton(f, fraccion: fraccion) }
            } header: { Text(titulo).textCase(nil) }
        }
    }

    private func cifras(_ f: FilaPresupuesto) -> Text {
        if f.estado == .sinPresupuesto {
            return Text(Money.fmt(f.real)).font(.subheadline.weight(.semibold)).monospacedDigit()
        }
        return Text(Money.fmt(f.real)).font(.subheadline.weight(.semibold)).monospacedDigit()
            + Text(L.t(" de \(Money.fmt(f.presupuestado))", " of \(Money.fmt(f.presupuestado))"))
                .font(.subheadline).foregroundStyle(.secondary)
    }

    private func filaBoton(_ f: FilaPresupuesto, fraccion: Double?) -> some View {
        Button {
            if clase == .regular && !embebido { elegida = f } else { abierta = f }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                // Con letra grande, nombre y cifras no caben en una línea: antes
                // que cortar «Fondo de constr…», las cifras bajan debajo.
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(Catalogos.etiquetaDeCategoria(f.categoria)).lineLimit(1)
                        Spacer()
                        cifras(f)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Catalogos.etiquetaDeCategoria(f.categoria))
                        cifras(f)
                    }
                }
                if f.estado != .sinPresupuesto {
                    BarraPresupuesto(proporcion: f.proporcion, estado: f.estado, fraccion: fraccion)
                }
                HStack(spacing: 4) {
                    if f.estado == .sePaso { Image(systemName: "exclamationmark.triangle") }
                    if f.estado == .sinPresupuesto {
                        Text(f.leyenda).padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Color.secondary.opacity(0.15), in: Capsule())
                    } else {
                        Text(f.leyenda)
                    }
                }
                .font(.caption).foregroundStyle(f.estado == .bien ? .secondary : f.estado.color)
            }
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(elegida?.id == f.id && clase == .regular && !embebido ? Paleta.brandFill : nil)
    }
}

/// El título de la pantalla, salvo dentro de Reportes en el iPad, donde la
/// barra es de Reportes.
private struct EncabezadoSiNoEmbebido: ViewModifier {
    let embebido: Bool
    let titulo: String
    let subtitulo: String?
    func body(content: Content) -> some View {
        if embebido {
            content
        } else {
            content.encabezadoNav(titulo, subtitulo).navigationBarTitleDisplayMode(.inline)
        }
    }
}

/// **El detalle de una categoría** (P2): lo real grande, el mes a mes y los
/// movimientos del periodo; los pendientes en gris, con «no cuenta».
struct DetallePresupuestoIOS: View {
    let fila: FilaPresupuesto
    let vista: VistaPresupuesto
    /// El panel derecho del iPad ancho (P1 nota 1): la barra es de P1, y el
    /// mes a mes va en tabla en lugar de las barras dobles del iPhone.
    var enPanel = false
    @State private var vm = PresupuestoViewModel.compartido
    @State private var fondos = FondosViewModel.compartido

    var body: some View {
        let meses = vm.porMes(fila)
        let anual = meses.reduce((p: Centavos(0), r: Centavos(0))) { ($0.p + $1.presupuestado, $0.r + $1.real) }
        List {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text((fila.tipo == .ingreso ? L.t("Ingreso", "Income") : L.t("Gasto", "Expense"))
                         + " · \(fondos.nombre(fila.fondo)) · \(String(vm.anio))")
                        .font(.caption).foregroundStyle(.secondary)
                    AmountText(cents: anual.r, size: 32)
                    // **Sin línea, sin comparación** (Iván, 2-nov): decía «de $0.00
                    // presupuestados» y «Se pasó» en rojo por todo lo gastado.
                    Text(anual.p > 0 ? L.t("de \(Money.fmt(anual.p)) presupuestados", "of \(Money.fmt(anual.p)) budgeted")
                                     : L.t("Sin presupuesto", "No budget"))
                        .font(.subheadline).foregroundStyle(.secondary)
                    let est = CalculadoraPresupuesto.estado(ingreso: fila.tipo == .ingreso, presupuestado: anual.p,
                                                            real: anual.r, fraccion: vm.fraccionDelAnio)
                    if anual.p > 0 && (est == .sePaso || est == .cerca || est == .porEncima) {
                        Label(est == .sePaso ? L.t("Se pasó \(Money.fmt(anual.r - anual.p)) en el año", "Over by \(Money.fmt(anual.r - anual.p)) this year")
                              : est == .porEncima ? L.t("Por encima \(Money.fmt(anual.r - anual.p)) en el año", "Above by \(Money.fmt(anual.r - anual.p)) this year")
                              : L.t("Ya va en \(Int((Double(anual.r) / Double(max(anual.p, 1)) * 100).rounded())) % y el año no cierra", "Already at \(Int((Double(anual.r) / Double(max(anual.p, 1)) * 100).rounded()))% before the year ends"),
                              systemImage: "exclamationmark.triangle")
                            .font(.subheadline).foregroundStyle(est.color)
                    }
                }
                .padding(.vertical, 4)
            }
            Section {
                if enPanel {
                    tablaMeses(meses, anual: anual)
                } else {
                    BarrasMesAMes(meses: meses, ingreso: fila.tipo == .ingreso).padding(.vertical, 6)
                }
            } header: { Text(L.t("Mes a mes", "Month by month")).textCase(nil) }
            let movs = vm.movimientos(de: fila, vista: vista)
            Section {
                if movs.isEmpty {
                    Text(L.t("Nada en este periodo.", "Nothing in this period.")).foregroundStyle(.secondary)
                }
                ForEach(movs) { m in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(m.nota.flatMap { $0.isEmpty ? nil : $0 } ?? m.titular).lineLimit(1)
                            // El pendiente aún no tiene folio que cuente: dice que
                            // espera visto bueno y que no suma (P2).
                            Text(Fechas.corta(m.fecha) + (m.estadoRevision == .aprobado
                                 ? " · Folio \(m.folio)" : L.t(" · Por aprobar · no cuenta", " · Pending · doesn’t count")))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(Money.fmt(m.monto)).monospacedDigit()
                            .foregroundStyle(m.estadoRevision == .aprobado ? .primary : .secondary)
                    }
                }
            } header: { Text(vm.nombre(vista)).textCase(nil) }
        }
        .listStyle(.insetGrouped)
        .modifier(EncabezadoSiNoEmbebido(embebido: enPanel, titulo: Catalogos.etiquetaDeCategoria(fila.categoria), subtitulo: nil))
    }

    /// Mes, presupuesto, real y diferencia; los meses que aún no llegan, con
    /// «—»; al pie, el año.
    @ViewBuilder
    private func tablaMeses(_ meses: [(mes: Int, presupuestado: Centavos, real: Centavos)],
                            anual: (p: Centavos, r: Centavos)) -> some View {
        let hoy = Calendar.current.dateComponents([.year, .month], from: Date())
        renglonMes(L.t("Mes", "Month"), L.t("Presupuesto", "Budget"), L.t("Real", "Actual"), L.t("Diferencia", "Difference"),
                   cabecera: true)
        ForEach(meses, id: \.mes) { m in
            let futuro = vm.anio > (hoy.year ?? 0) || (vm.anio == hoy.year && m.mes > (hoy.month ?? 12))
            let dif = m.presupuestado - m.real
            let sin = anual.p == 0
            renglonMes(Calendar.current.date(from: DateComponents(year: vm.anio, month: m.mes)).map { L.mesSuelto($0).capitalized } ?? "",
                       sin ? "—" : Money.fmt(m.presupuestado), futuro ? "—" : Money.fmt(m.real),
                       futuro || sin ? "—" : Money.saldo(dif),
                       rojo: !futuro && !sin && dif < 0 && fila.tipo == .gasto)
        }
        renglonMes(L.t("Año", "Year"), anual.p == 0 ? "—" : Money.fmt(anual.p), Money.fmt(anual.r),
                   anual.p == 0 ? "—" : Money.saldo(anual.p - anual.r), negrita: true)
    }

    private func renglonMes(_ a: String, _ b: String, _ c: String, _ d: String,
                            cabecera: Bool = false, negrita: Bool = false, rojo: Bool = false) -> some View {
        HStack {
            Text(a).frame(maxWidth: .infinity, alignment: .leading)
            Text(b).frame(width: 110, alignment: .trailing)
            Text(c).frame(width: 110, alignment: .trailing)
            Text(d).frame(width: 110, alignment: .trailing).foregroundStyle(rojo ? Paleta.negativo : cabecera ? .secondary : .primary)
        }
        .font(cabecera ? .caption.weight(.semibold) : negrita ? .subheadline.weight(.bold) : .subheadline)
        .foregroundStyle(cabecera ? .secondary : .primary)
        .monospacedDigit()
    }
}

/// **El editor** (P3): una lista que se edita con el pulgar —el monto es un
/// campo grande a la derecha—, los totales siempre a la vista y el reparto al
/// tocar el nombre. Se guarda solo, como borrador.
struct EditorPresupuestoIOS: View {
    /// Dentro de la pila del iPad estrecho: sin su propia pila ni la ✕.
    var enPila = false
    @Environment(\.dismiss) private var cerrar
    @State private var vm = PresupuestoViewModel.compartido
    @State private var repartiendo: LineaPresupuesto?
    @State private var copiando = false

    private var ingresos: Centavos { vm.lineas.filter(\.esIngreso).reduce(0) { $0 + $1.montoAnual } }
    private var gastos: Centavos { vm.lineas.filter { !$0.esIngreso }.reduce(0) { $0 + $1.montoAnual } }

    var body: some View {
        if enPila { contenido } else { NavigationStack { contenido } }
    }

    private var contenido: some View {
            List {
                if let c = vm.copiaDeshacible {
                    Section { AvisoCopiaIOS(copia: c) }.listRowBackground(Paleta.brandFill)
                }
                if vm.reabierto {
                    Section {
                        Label(L.t("Reabierto: mientras lo editas, todo se compara con el aprobado.",
                                  "Reopened: while you edit it, everything is compared with the approved one."),
                              systemImage: "lock.open").font(.subheadline)
                    }
                }
                seccion(.gasto, L.t("Gastos", "Expenses"))
                seccion(.ingreso, L.t("Ingresos", "Income"))
            }
            .listStyle(.insetGrouped)
            .safeAreaInset(edge: .bottom) { totales }
            .navigationTitle(L.t("Presupuesto \(String(vm.anio))", "\(String(vm.anio)) budget"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !enPila {
                    ToolbarItem(placement: .cancellationAction) {
                        Button { cerrar() } label: { Image(systemName: "xmark") }.accessibilityLabel(L.t("Cerrar", "Close"))
                    }
                }
                // Reabierto, no: es el presupuesto de este año que ya se aprobó,
                // y copiar el del año pasado encima lo pisaría.
                if vm.puedeCopiar && !vm.reabierto {
                    ToolbarItem(placement: .primaryAction) {
                        Menu {
                            Button { copiando = true } label: {
                                Label(L.t("Copiar de \(String(vm.anio - 1))…", "Copy from \(String(vm.anio - 1))…"), systemImage: "doc.on.doc")
                            }
                        } label: { Image(systemName: "ellipsis") }
                        .accessibilityLabel(L.t("Más acciones", "More actions"))
                    }
                }
            }
            .navigationDestination(item: $repartiendo) { l in RepartoIOS(linea: l) }
            .sheet(isPresented: $copiando) { CopiarPresupuestoIOS {} }
            // Si se aprueba en otro aparato mientras está abierto (llega al
            // sincronizar), se cierra: aprobado ya no se edita. En la pila del
            // iPad lo cierra `EditorPresupuestoIPad`.
            .onChange(of: vm.aprobado) { _, aprobado in if aprobado && !enPila { cerrar() } }
    }

    private func seccion(_ tipo: TipoMovimiento, _ titulo: String) -> some View {
        Section {
            ForEach(vm.lineas.filter { $0.tipoMovimiento == tipo }) { l in
                FilaEditorIOS(linea: l) { repartiendo = l }
            }
            .onDelete { idx in
                let ls = vm.lineas.filter { $0.tipoMovimiento == tipo }
                for i in idx { Task { try? await vm.eliminar(ls[i]) } }
            }
            Menu {
                ForEach(vm.sinLinea(tipo), id: \.self) { c in
                    Button(Catalogos.etiquetaDeCategoria(c)) {
                        let l = LineaPresupuesto(tipo: tipo, categoria: c,
                                                 fondo: FondosViewModel.compartido.fondoPorOmision(categoria: c),
                                                 montoAnual: 0, orden: vm.lineas.count)
                        Task { try? await vm.guardar(l); repartiendo = l }
                    }
                }
            } label: {
                // A lo ancho: sin esto solo respondía sobre el texto, y tocar el
                // resto de la fila no abría nada.
                Label(L.t("Agregar categoría", "Add category"), systemImage: "plus").foregroundStyle(Paleta.brand)
                    .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }
        } header: { Text(titulo).textCase(nil) }
    }

    /// Ingresos, gastos y lo que sobra; «Falta», en rojo, si los gastos pasan
    /// a los ingresos (P3 nota 2).
    private var totales: some View {
        HStack {
            cifra(L.t("Ingresos", "Income"), ingresos, color: .primary)
            cifra(L.t("Gastos", "Expenses"), gastos, color: .primary)
            cifra(ingresos >= gastos ? L.t("Sobra", "Left over") : L.t("Falta", "Short"), abs(ingresos - gastos),
                  color: ingresos >= gastos ? .primary : Paleta.negativo)
        }
        .padding(.horizontal, Esp.pantalla).padding(.vertical, 10)
        .background(.bar)
    }

    private func cifra(_ t: String, _ c: Centavos, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(t).font(.caption2).foregroundStyle(.secondary)
            // Una sola línea: con la letra AX del sistema «$58,720.00» se
            // partía en «$58,720.0» y un «0» suelto debajo.
            Text(Money.fmt(c)).font(.subheadline.weight(.bold)).monospacedDigit().foregroundStyle(color)
                .lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Una línea del editor: el nombre (abre el reparto) y el monto del año en un
/// campo grande a la derecha.
private struct FilaEditorIOS: View {
    let linea: LineaPresupuesto
    let alRepartir: () -> Void
    @State private var vm = PresupuestoViewModel.compartido
    @State private var texto = ""
    @FocusState private var enfocado: Bool
    @Environment(\.dynamicTypeSize) private var tamanoLetra
    /// El ancho del monto crece con la letra: a 120 fijos, con la letra AX del
    /// sistema «$2,860.00» salía «$2,860…».
    @ScaledMetric(relativeTo: .body) private var anchoMonto: CGFloat = 120

    /// **Con letra AX, el nombre arriba y el monto debajo, a lo ancho.** Lado a
    /// lado, el campo se comía media fila y el nombre se partía con guion
    /// («Manten-imiento»).
    private var apilada: Bool { tamanoLetra.isAccessibilitySize }

    var body: some View {
        let disposicion = apilada ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                                  : AnyLayout(HStackLayout(spacing: 10))
        disposicion {
            Button(action: alRepartir) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Catalogos.etiquetaDeCategoria(linea.categoria)).foregroundStyle(.primary)
                    HStack(spacing: 4) {
                        if linea.meses != nil {
                            Text(L.t("A mano", "By hand"))
                            if linea.mesesDescuadrados {
                                let falta = linea.montoAnual - (linea.meses ?? []).reduce(0, +)
                                Text(falta > 0 ? L.t("Faltan \(Money.fmt(falta))", "\(Money.fmt(falta)) missing")
                                               : L.t("Sobran \(Money.fmt(-falta))", "\(Money.fmt(-falta)) extra"))
                                    .foregroundStyle(Paleta.negativo)
                            }
                        } else {
                            Text(L.t("\(Money.fmt(linea.mes(1))) al mes", "\(Money.fmt(linea.mes(1))) a month"))
                        }
                        if let f = linea.fondo {
                            Text("· \(FondosViewModel.compartido.nombre(f))")
                        }
                    }
                    .font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            TextField("$0", text: $texto)
                .font(.body.weight(.semibold)).monospacedDigit()
                .multilineTextAlignment(.trailing)
                .keyboardType(.decimalPad)
                .focused($enfocado)
                .frame(width: apilada ? nil : anchoMonto)
                .padding(.vertical, 8).padding(.horizontal, 10)
                .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .onChange(of: enfocado) { _, ahora in if !ahora { guardar() } }
                .onSubmit { guardar() }
                // **También tras una pausa al escribir**: solo al salir del
                // campo se perdía lo escrito si otra línea se agregaba antes
                // (la fila se redibuja y el campo ya no avisa al soltarse).
                .task(id: texto) {
                    try? await Task.sleep(for: .milliseconds(700))
                    if !Task.isCancelled { guardar() }
                }
        }
        .onAppear { texto = linea.montoAnual == 0 ? "" : Money.fmt(linea.montoAnual) }
        // Copiar sobre una línea que ya estaba, o deshacer la copia, le cambia
        // el monto sin rehacer la fila: sin esto el campo enseñaba el de antes
        // y, al soltarlo, lo volvía a guardar encima.
        .onChange(of: linea.montoAnual) { _, c in if !enfocado { texto = c == 0 ? "" : Money.fmt(c) } }
    }

    private func guardar() {
        let c = Money.desdeTexto(texto) ?? 0
        guard c != linea.montoAnual else { return }
        var l = linea
        l.montoAnual = c
        Task { try? await vm.guardar(l) }
    }
}

/// **«Copiado de lo presupuestado en 2026, +5 %. Deshacer»** (P3, el aviso
/// verde de arriba del editor): vuelve a como estaba antes de copiar.
struct AvisoCopiaIOS: View {
    let copia: PresupuestoViewModel.CopiaDeshacible
    @State private var vm = PresupuestoViewModel.compartido

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: "doc.on.doc").foregroundStyle(Paleta.brand)
            Text(copia.descripcion).font(.subheadline).frame(maxWidth: .infinity, alignment: .leading)
            Button(L.t("Deshacer", "Undo")) { Task { try? await vm.deshacerCopia(copia.id) } }
                .font(.subheadline.weight(.semibold)).foregroundStyle(Paleta.brand)
                .buttonStyle(.borderless).fixedSize()
        }
    }
}

/// **El reparto** (P3): el año, «Igual cada mes» o «A mano» con los doce
/// meses, el aviso si no suman y el fondo de la línea.
struct RepartoIOS: View {
    let linea: LineaPresupuesto
    @Environment(\.dismiss) private var cerrar
    @State private var vm = PresupuestoViewModel.compartido
    @State private var fondos = FondosViewModel.compartido
    @State private var anual = ""
    @State private var aMano = false
    @State private var meses: [String] = Array(repeating: "", count: 12)
    @State private var fondo: String?

    private var anualC: Centavos { Money.desdeTexto(anual) ?? 0 }
    private var mesesC: [Centavos] { meses.map { Money.desdeTexto($0) ?? 0 } }
    private var suma: Centavos { mesesC.reduce(0, +) }

    var body: some View {
        List {
            Section {
                LabeledContent(L.t("En el año", "For the year")) {
                    TextField("$0", text: $anual).multilineTextAlignment(.trailing).keyboardType(.decimalPad)
                        .font(.body.weight(.semibold)).monospacedDigit()
                }
                if fondos.hayFondos {
                    Picker(L.t("Fondo", "Fund"), selection: $fondo) {
                        Text(fondos.general).tag(String?.none)
                        ForEach(fondos.activos) { Text($0.nombre).tag(Optional($0.id)) }
                    }
                }
            }
            Section {
                Picker(L.t("Reparto", "Spread"), selection: $aMano) {
                    Text(L.t("Igual cada mes", "Same each month")).tag(false)
                    Text(L.t("A mano", "By hand")).tag(true)
                }
                .pickerStyle(.segmented)
                if aMano {
                    ForEach(0..<12, id: \.self) { i in
                        LabeledContent(nombreMes(i + 1)) {
                            TextField("$0", text: $meses[i]).multilineTextAlignment(.trailing).keyboardType(.decimalPad)
                                .monospacedDigit()
                        }
                    }
                } else {
                    Text(L.t("\(Money.fmt(anualC / 12)) cada mes; los centavos que sobran van a diciembre.",
                             "\(Money.fmt(anualC / 12)) each month; leftover cents go to December."))
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            } header: { Text(L.t("Reparto", "Spread")).textCase(nil) }
            if aMano && suma != anualC {
                Section {
                    Label(L.t("Los meses suman \(Money.fmt(suma)): \(suma < anualC ? "faltan" : "sobran") \(Money.fmt(abs(anualC - suma))) para el año.",
                              "The months add up to \(Money.fmt(suma)): \(Money.fmt(abs(anualC - suma))) \(suma < anualC ? "short of" : "over") the year."),
                          systemImage: "exclamationmark.triangle")
                        .foregroundStyle(Paleta.aviso).font(.subheadline)
                    Button(L.t("Dejar el año en \(Money.fmt(suma))", "Set the year to \(Money.fmt(suma))")) { anual = Money.fmt(suma) }
                    Button(L.t("Repartir los \(Money.fmt(abs(anualC - suma)))", "Spread the \(Money.fmt(abs(anualC - suma)))")) { repartirDiferencia() }
                }
            }
        }
        .listStyle(.insetGrouped)
        .encabezadoNav(Catalogos.etiquetaDeCategoria(linea.categoria),
                       "\(String(vm.anio)) · " + (linea.esIngreso ? L.t("Ingreso", "Income") : L.t("Gasto", "Expense")))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button { guardar() } label: { Image(systemName: "checkmark") }
                    .buttonStyle(.glassProminent).tint(Paleta.brand).accessibilityLabel(L.t("Guardar", "Save"))
            }
        }
        .onAppear {
            anual = linea.montoAnual == 0 ? "" : Money.fmt(linea.montoAnual)
            aMano = linea.meses != nil
            meses = (1...12).map { Money.fmt(linea.mes($0)) }
            fondo = linea.fondo
        }
    }

    private func nombreMes(_ m: Int) -> String {
        Calendar.current.date(from: DateComponents(year: vm.anio, month: m)).map { L.mesSuelto($0).capitalized } ?? "\(m)"
    }

    private func repartirDiferencia() {
        let dif = anualC - suma
        let cada = dif / 12
        var ms = mesesC.map { $0 + cada }
        ms[11] += dif - cada * 12
        meses = ms.map { Money.fmt($0) }
    }

    private func guardar() {
        var l = linea
        l.montoAnual = anualC
        l.meses = aMano ? mesesC : nil
        l.fondo = fondo
        Task { try? await vm.guardar(l); cerrar() }
    }
}

/// **«Copiar de 2026…»** (P3 nota 6): lo presupuestado o lo real (proyectado
/// al año si aún no cierra), el ajuste para todo y la vista previa.
struct CopiarPresupuestoIOS: View {
    let alTerminar: () -> Void
    @Environment(\.dismiss) private var cerrar
    @State private var vm = PresupuestoViewModel.compartido
    @State private var loReal = false
    @State private var ajuste: Double = 0
    /// Encendido de entrada, como lo dibuja el diseño.
    @State private var redondear = true

    private var vista: [LineaPresupuesto] {
        CalculadoraPresupuesto.copiar(desdePresupuesto: loReal ? nil : vm.lineasAnteriores,
                                      movimientosDelAnio: vm.movimientos, anio: vm.anio - 1, ajuste: ajuste,
                                      redondear: redondear)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("", selection: $loReal) {
                        Text(L.t("Lo presupuestado", "The budget")).tag(false)
                        Text(L.t("Lo real (proyectado al año)", "Actual (projected to the year)")).tag(true)
                    }
                    .pickerStyle(.inline).labelsHidden()
                } header: { Text(L.t("Copiar de \(String(vm.anio - 1))", "Copy from \(String(vm.anio - 1))")).textCase(nil) }
                Section {
                    Stepper(value: $ajuste, in: -50...50, step: 1) {
                        LabeledContent(L.t("Ajuste para todo", "Adjust everything"),
                                       value: "\(ajuste >= 0 ? "+" : "")\(Int(ajuste)) %")
                    }
                    Toggle(L.t("Redondear a $10", "Round to $10"), isOn: $redondear)
                }
                Section {
                    let v = vista
                    LabeledContent(L.t("Gastos", "Expenses"), value: Money.fmt(v.filter { !$0.esIngreso }.reduce(0) { $0 + $1.montoAnual }))
                    LabeledContent(L.t("Ingresos", "Income"), value: Money.fmt(v.filter(\.esIngreso).reduce(0) { $0 + $1.montoAnual }))
                    LabeledContent(L.t("Categorías", "Categories"), value: "\(v.count)")
                } header: { Text(L.t("Quedaría así", "It would look like this")).textCase(nil) } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        if loReal {
                            Text(L.t("Lo real es lo aprobado; si el año no ha cerrado, se proyecta al año entero.",
                                     "Actual is what was approved; if the year hasn’t closed, it’s projected to the full year."))
                        }
                        Text(vm.lineas.isEmpty
                             ? L.t("Se puede deshacer.", "You can undo it.")
                             : L.t("Reemplaza los montos de \(String(vm.anio)) que ya escribiste. Se puede deshacer.",
                                   "Replaces the \(String(vm.anio)) amounts you already wrote. You can undo it."))
                    }
                }
            }
            .navigationTitle(L.t("Copiar del año pasado", "Copy last year"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L.t("Cancelar", "Cancel")) { cerrar() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L.t("Copiar", "Copy")) {
                        Task {
                            try? await vm.copiar(de: vm.anio - 1, loReal: loReal, ajuste: ajuste, redondear: redondear)
                            cerrar()
                            alTerminar()
                        }
                    }
                    .fontWeight(.semibold)
                }
            }
            .task { await vm.cargarAnterior(); if vm.lineasAnteriores.isEmpty { loReal = true } }
        }
    }
}

/// **Aprobar** (P4, solo el administrador): el resumen, el acta (de tipo
/// Presupuesto, opcional) y la fecha; y la propuesta en PDF.
struct AprobarPresupuestoIOS: View {
    @Environment(\.dismiss) private var cerrar
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?
    @State private var vm = PresupuestoViewModel.compartido
    @State private var fondos = FondosViewModel.compartido
    @State private var acta: String?
    @State private var fecha = Date()
    @State private var pdf: PresupuestoPDFSheet.Pedido?
    @State private var error: String?

    private var actas: [Acta] { fondos.actas.filter { $0.tipo == .presupuesto } }
    private var esAdmin: Bool { (sesion?.perfil.rol ?? .administrador) == .administrador }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent(L.t("Ingresos", "Income")) {
                        Text(Money.fmt(vm.lineas.filter(\.esIngreso).reduce(0) { $0 + $1.montoAnual })).foregroundStyle(Paleta.brand)
                    }
                    LabeledContent(L.t("Gastos", "Expenses"), value: Money.fmt(vm.lineas.filter { !$0.esIngreso }.reduce(0) { $0 + $1.montoAnual }))
                    LabeledContent(L.t("Categorías", "Categories"), value: "\(vm.lineas.count)")
                }
                Section {
                    Picker(L.t("Acta", "Minutes"), selection: $acta) {
                        Text(L.t("Sin acta por ahora", "No minutes for now")).tag(String?.none)
                        ForEach(actas) { a in Text("\(a.folio) · \(a.tipo.etiqueta)").tag(Optional(a.id)) }
                    }
                    DatePicker(L.t("Fecha", "Date"), selection: $fecha, displayedComponents: .date)
                } header: { Text(L.t("Lo aprobó", "Approved by")).textCase(nil) } footer: {
                    Text(L.t("Solo salen las actas de tipo Presupuesto. Si aún no hay acta, apruébalo sin ella y lígala después.",
                             "Only Budget minutes show up. If there are no minutes yet, approve it without them and link them later."))
                }
                Section {
                    Label(L.t("Aprobado ya no se edita. Para cambiarlo hay que reabrirlo, y eso queda en el Registro.",
                              "Once approved it can’t be edited. To change it, reopen it, and that’s logged."),
                          systemImage: "lock").font(.subheadline).foregroundStyle(.secondary)
                }
                Section {
                    Button {
                        Task {
                            do { try await vm.aprobar(acta: acta, fecha: fecha, quien: sesion?.perfil.firma ?? ""); cerrar() }
                            catch { self.error = error.localizedDescription }
                        }
                    } label: {
                        Label(L.t("Aprobar", "Approve"), systemImage: "checkmark.seal").fontWeight(.semibold).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent).tint(Paleta.brand).controlSize(.large)
                    .disabled(!esAdmin)
                    .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                    Button { verPropuesta() } label: {
                        Label(L.t("Ver la propuesta en PDF", "See the proposal as PDF"), systemImage: "doc.text").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glass).controlSize(.large)
                    .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                    if !esAdmin {
                        Text(L.t("Solo el administrador lo aprueba.", "Only the administrator approves it."))
                            .font(.caption).foregroundStyle(.secondary).listRowBackground(Color.clear)
                    }
                }
                if let error { Section { Text(error).foregroundStyle(Paleta.negativo) } }
            }
            .navigationTitle(L.t("Aprobar presupuesto \(String(vm.anio))", "Approve the \(String(vm.anio)) budget"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { cerrar() } label: { Image(systemName: "xmark") }.accessibilityLabel(L.t("Cancelar", "Cancel"))
                }
            }
            .task {
                await fondos.cargarActas()
                await vm.cargarAnterior()
                if let a = actas.first { acta = a.id; fecha = Fechas.desdeTexto(a.fecha) ?? Date() }
            }
            .onChange(of: acta) { _, a in
                if let f = a.flatMap({ id in actas.first { $0.id == id } }).flatMap({ Fechas.desdeTexto($0.fecha) }) { fecha = f }
            }
            .sheet(item: $pdf) { PresupuestoPDFSheet(pedido: $0) }
        }
    }

    private func verPropuesta() {
        pdf = .init(hoja: PresupuestoHojaPDF(propuesta: vm.anio, lineas: vm.lineas, anterior: vm.referenciaAnterior,
                                             nombreFondo: fondos.nombre),
                    nombre: L.t("Propuesta-presupuesto-\(vm.anio)", "Budget-proposal-\(vm.anio)"))
    }
}

/// **P7 · la tarjeta «Presupuesto» de Inicio**: los gastos del año contra lo
/// presupuestado, con la raya del año corrido, y la categoría que más se pasó.
/// Sin presupuesto aprobado del año, no sale.
struct TarjetaPresupuestoInicio<Enlace: View>: View {
    /// iPad y Mac: también el % gastado contra el % del año, hasta dos
    /// categorías (la que se pasó y la que va cerca) y los ingresos.
    var detallada = false
    @ViewBuilder let enlace: Enlace
    @State private var vm = PresupuestoViewModel.compartido

    var body: some View {
        let r = vm.resumen(.anio)
        let pasadas = r.gastos.filter { $0.estado == .sePaso && $0.presupuestado > 0 }
            .sorted { ($0.real - $0.presupuestado) > ($1.real - $1.presupuestado) }
        let cerca = r.gastos.filter { $0.estado == .cerca }.sorted { $0.proporcion > $1.proporcion }
        let pct = r.gastosPresupuestados > 0 ? Int((Double(r.gastosReales) / Double(r.gastosPresupuestados) * 100).rounded()) : 0
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(L.t("Presupuesto \(String(vm.anio))", "\(String(vm.anio)) budget")).font(.headline.weight(.semibold))
                Spacer()
                enlace
            }
            .padding(.vertical, -6)
            VStack(alignment: .leading, spacing: 8) {
                // Letra grande: la cifra baja debajo del rótulo (P6–P8 nota 9).
                ViewThatFits(in: .horizontal) {
                    HStack { cifraGastos(r); Spacer() }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L.t("Gastos del año", "Expenses this year")).font(.subheadline)
                        Text(Money.fmt(r.gastosReales)).font(.subheadline.weight(.bold))
                            + Text(L.t(" de \(Money.fmt(r.gastosPresupuestados))", " of \(Money.fmt(r.gastosPresupuestados))"))
                                .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                BarraPresupuesto(proporcion: r.gastosPresupuestados > 0 ? Double(r.gastosReales) / Double(r.gastosPresupuestados) : 0,
                                 estado: CalculadoraPresupuesto.estado(ingreso: false, presupuestado: r.gastosPresupuestados,
                                                                      real: r.gastosReales, fraccion: r.fraccion),
                                 fraccion: r.fraccion, alto: 8)
                if detallada {
                    Text(L.t("\(pct) % gastado · \(Int((vm.fraccionDelAnio * 100).rounded())) % del año",
                             "\(pct)% spent · \(Int((vm.fraccionDelAnio * 100).rounded()))% of the year"))
                        .font(.caption).foregroundStyle(.secondary)
                }
                let renglones = (pasadas.prefix(1).map { ($0, true) }
                                 + (detallada ? cerca.prefix(1).map { ($0, false) } : []))
                if renglones.isEmpty {
                    Text(L.t("Todo va dentro del presupuesto", "Everything is within budget")).font(.caption).foregroundStyle(.secondary)
                }
                ForEach(renglones, id: \.0.id) { f, paso in
                    let nombre = Catalogos.etiquetaDeCategoria(f.categoria)
                    Label(paso ? L.t("\(nombre) se pasó \(Money.fmt(f.real - f.presupuestado))", "\(nombre) is over by \(Money.fmt(f.real - f.presupuestado))")
                               : L.t("\(nombre) en \(Int((f.proporcion * 100).rounded())) %", "\(nombre) at \(Int((f.proporcion * 100).rounded()))%"),
                          systemImage: paso ? "exclamationmark.triangle" : "circle.fill")
                        .font(.caption).foregroundStyle(paso ? Paleta.negativo : Paleta.aviso)
                }
                if detallada && r.ingresosPresupuestados > 0 {
                    Text(L.t("Ingresos: \(Money.fmt(r.ingresosReales)) de \(Money.fmt(r.ingresosPresupuestados)) · \(Int((Double(r.ingresosReales) / Double(r.ingresosPresupuestados) * 100).rounded())) %",
                             "Income: \(Money.fmt(r.ingresosReales)) of \(Money.fmt(r.ingresosPresupuestados)) · \(Int((Double(r.ingresosReales) / Double(r.ingresosPresupuestados) * 100).rounded()))%"))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(Esp.tarjeta)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color(.separator), lineWidth: 0.75))
        }
    }

    private func cifraGastos(_ r: ResumenPresupuesto) -> some View {
        Text(L.t("Gastos del año: ", "Expenses this year: ")).font(.subheadline)
            + Text(Money.fmt(r.gastosReales)).font(.subheadline.weight(.bold))
            + Text(L.t(" de \(Money.fmt(r.gastosPresupuestados))", " of \(Money.fmt(r.gastosPresupuestados))"))
                .font(.subheadline).foregroundStyle(.secondary)
    }
}

/// **P3 en el iPad apaisado** (Faltaba iPhone/iPad, notas 6–8): ni la lista
/// del iPhone ni la tabla del Mac, sino una tabla para el dedo, con filas de
/// 54 pt y el monto del año como campo grande. Las dos columnas del año pasado
/// son de referencia, en gris. En vertical o en ventana estrecha, la lista del
/// iPhone.
struct EditorPresupuestoIPad: View {
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?
    @Environment(\.dismiss) private var cerrar
    @State private var vm = PresupuestoViewModel.compartido
    @State private var fondos = FondosViewModel.compartido
    @State private var copiando = false
    @State private var aprobando = false

    private var esAdmin: Bool { (sesion?.perfil.rol ?? .administrador) == .administrador }
    private var ingresos: Centavos { vm.lineas.filter(\.esIngreso).reduce(0) { $0 + $1.montoAnual } }
    private var gastos: Centavos { vm.lineas.filter { !$0.esIngreso }.reduce(0) { $0 + $1.montoAnual } }

    var body: some View {
        GeometryReader { geo in
            if geo.size.width >= 760 {
                tabla
                    .encabezadoNav(L.t("Presupuesto \(String(vm.anio))", "\(String(vm.anio)) budget"), vm.estadoLegible)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { barra }
            } else {
                EditorPresupuestoIOS(enPila: true)
            }
        }
        .sheet(isPresented: $copiando) { CopiarPresupuestoIOS {} }
        .sheet(isPresented: $aprobando) { AprobarPresupuestoIOS() }
        .task { await vm.cargarAnterior() }
        // **Aprobado, el editor se cierra** (vuelve a P1): se quedaba abierto,
        // con «Aprobar…» encendido y las cifras editables sin reabrir, y P1
        // comparaba contra la cifra nueva sin pasar por el Registro.
        .onChange(of: vm.aprobado) { _, aprobado in if aprobado { cerrar() } }
    }

    @ToolbarContentBuilder
    private var barra: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            // Con texto, como el diseño: en la barra del iPad un `Label` se
            // queda en el icono solo, y «+» no dice que agrega una categoría.
            if vm.puedeCopiar && !vm.reabierto {
                Button(L.t("Copiar del año pasado", "Copy last year")) { copiando = true }
            }
            Menu {
                Section(L.t("Gastos", "Expenses")) { botonesAgregar(.gasto) }
                Section(L.t("Ingresos", "Income")) { botonesAgregar(.ingreso) }
            } label: {
                Text(L.t("+ Categoría", "+ Category"))
            }
            .accessibilityLabel(L.t("Categoría", "Category"))
        }
        ToolbarSpacer(.fixed, placement: .primaryAction)
        ToolbarItem(placement: .primaryAction) {
            // Solo el administrador (decisión 3.b): al tesorero le sale apagado.
            Button { aprobando = true } label: { Text(L.t("Aprobar…", "Approve…")).fontWeight(.semibold) }
                .buttonStyle(.glassProminent).tint(Paleta.brand)
                .disabled(!esAdmin || vm.lineas.isEmpty)
        }
    }

    private func botonesAgregar(_ tipo: TipoMovimiento) -> some View {
        ForEach(vm.sinLinea(tipo), id: \.self) { c in
            Button(Catalogos.etiquetaDeCategoria(c)) {
                let l = LineaPresupuesto(tipo: tipo, categoria: c, fondo: fondos.fondoPorOmision(categoria: c),
                                         montoAnual: 0, orden: vm.lineas.count)
                Task { try? await vm.guardar(l) }
            }
        }
    }

    private var tabla: some View {
        let presu = vm.referenciaAnterior
        let real = vm.realAnterior
        return ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 14) {
                    totalTarjeta(L.t("Ingresos \(String(vm.anio))", "\(String(vm.anio)) income"), ingresos, color: Paleta.brand)
                    totalTarjeta(L.t("Gastos \(String(vm.anio))", "\(String(vm.anio)) expenses"), gastos, color: .primary)
                    totalTarjeta(ingresos >= gastos ? L.t("Sobra", "Left over") : L.t("Falta", "Short"), abs(ingresos - gastos),
                                 color: ingresos >= gastos ? .primary : Paleta.negativo)
                }
                if let c = vm.copiaDeshacible {
                    AvisoCopiaIOS(copia: c)
                        .padding(.horizontal, 14).padding(.vertical, 12)
                        .background(Paleta.brandFill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                if vm.reabierto {
                    Label(L.t("Reabierto: mientras lo editas, todo se compara con el aprobado.",
                              "Reopened: while you edit it, everything is compared with the approved one."),
                          systemImage: "lock.open").font(.subheadline).foregroundStyle(.secondary)
                }
                seccion(.gasto, L.t("Gastos", "Expenses"), presu: presu, real: real)
                seccion(.ingreso, L.t("Ingresos", "Income"), presu: presu, real: real)
                Text(L.t("* Proyectado al año: lo aprobado de \(String(vm.anio - 1)) ÷ la parte del año que ha pasado; si ya cerró, el año entero.",
                         "* Projected to the year: what was approved in \(String(vm.anio - 1)) ÷ the share of the year gone by; if it closed, the full year."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding(Esp.pantalla)
        }
        .background(Color(.systemGroupedBackground))
    }

    private func totalTarjeta(_ t: String, _ c: Centavos, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(t).font(.subheadline).foregroundStyle(.secondary)
            Text(Money.fmt(c)).font(.title2.weight(.bold)).monospacedDigit().foregroundStyle(color)
                .lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Esp.tarjeta)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func seccion(_ tipo: TipoMovimiento, _ titulo: String, presu: [String: Centavos], real: [String: Centavos]) -> some View {
        let ls = vm.lineas.filter { $0.tipoMovimiento == tipo }
        return VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text(titulo).font(.headline).frame(maxWidth: .infinity, alignment: .leading)
                if fondos.hayFondos { cabecera(L.t("Fondo", "Fund"), ancho: FilaTablaPresupuesto.anchoFondo, izquierda: true) }
                cabecera(L.t("\(String(vm.anio - 1)) presup.", "\(String(vm.anio - 1)) budget"), ancho: FilaTablaPresupuesto.anchoReferencia)
                cabecera(L.t("\(String(vm.anio - 1)) real*", "\(String(vm.anio - 1)) actual*"), ancho: FilaTablaPresupuesto.anchoReferencia)
                cabecera(String(vm.anio), ancho: FilaTablaPresupuesto.anchoCampo)
                cabecera(L.t("Reparto", "Spread"), ancho: FilaTablaPresupuesto.anchoReparto, izquierda: true)
            }
            .padding(.horizontal, 14).frame(height: 44)
            Divider()
            ForEach(ls) { l in
                let k = "\(l.tipo)|\(Catalogos.categoriaGuardable(l.categoria))"
                FilaTablaPresupuesto(linea: l, presupuestoAnterior: presu[k], realAnterior: real[k])
                if l.id != ls.last?.id { Divider().padding(.leading, 14) }
            }
            if ls.isEmpty {
                Text(L.t("Sin líneas. Agrégalas con «Categoría».", "No lines. Add them with “Category”."))
                    .font(.subheadline).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(14)
            }
        }
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func cabecera(_ t: String, ancho: CGFloat, izquierda: Bool = false) -> some View {
        Text(t).font(.caption.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1)
            .frame(width: ancho, alignment: izquierda ? .leading : .trailing)
    }
}

/// Una fila de la tabla del iPad: tocar el campo abre el teclado numérico y
/// tocar «Reparto» abre los doce meses en un popover (notas 6 y 7).
private struct FilaTablaPresupuesto: View {
    static let anchoFondo: CGFloat = 130
    static let anchoReferencia: CGFloat = 100
    static let anchoCampo: CGFloat = 150
    static let anchoReparto: CGFloat = 150

    let linea: LineaPresupuesto
    let presupuestoAnterior: Centavos?
    let realAnterior: Centavos?
    @State private var vm = PresupuestoViewModel.compartido
    @State private var fondos = FondosViewModel.compartido
    @State private var texto = ""
    @State private var repartiendo = false
    @FocusState private var enfocado: Bool

    var body: some View {
        HStack(spacing: 12) {
            Text(Catalogos.etiquetaDeCategoria(linea.categoria)).lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            if fondos.hayFondos {
                Menu {
                    Picker("", selection: Binding(get: { linea.fondo }, set: { f in
                        var l = linea; l.fondo = f; Task { try? await vm.guardar(l) }
                    })) {
                        Text(fondos.general).tag(String?.none)
                        ForEach(fondos.activos) { Text($0.nombre).tag(Optional($0.id)) }
                    }
                } label: {
                    Text(fondos.nombre(linea.fondo)).lineLimit(1).foregroundStyle(.secondary)
                }
                .frame(width: Self.anchoFondo, alignment: .leading)
            }
            referencia(presupuestoAnterior)
            referencia(realAnterior)
            TextField("$0", text: $texto)
                .font(.body.weight(.semibold)).monospacedDigit()
                .multilineTextAlignment(.trailing)
                .keyboardType(.decimalPad)
                .focused($enfocado)
                .padding(.vertical, 8).padding(.horizontal, 12)
                .background(enfocado ? Color(.systemBackground) : Color(.tertiarySystemFill),
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(Paleta.brand, lineWidth: enfocado ? 2 : 0))
                .frame(width: Self.anchoCampo)
                .onChange(of: enfocado) { _, ahora in if !ahora { guardar() } }
                .onSubmit { guardar() }
                // **También tras una pausa al escribir**: solo al salir del
                // campo se perdía lo escrito si otra línea se agregaba antes
                // (la fila se redibuja y el campo ya no avisa al soltarse).
                .task(id: texto) {
                    try? await Task.sleep(for: .milliseconds(700))
                    if !Task.isCancelled { guardar() }
                }
            Button { repartiendo = true } label: {
                VStack(alignment: .leading, spacing: 1) {
                    if linea.meses != nil {
                        Text(L.t("A mano", "By hand")).foregroundStyle(Paleta.brand)
                        if linea.mesesDescuadrados {
                            let falta = linea.montoAnual - (linea.meses ?? []).reduce(0, +)
                            Text(falta > 0 ? L.t("Faltan \(Money.fmt(falta))", "\(Money.fmt(falta)) missing")
                                           : L.t("Sobran \(Money.fmt(-falta))", "\(Money.fmt(-falta)) extra"))
                                .font(.caption).foregroundStyle(Paleta.negativo)
                        }
                    } else {
                        Text(L.t("\(Money.fmt(linea.mes(1))) al mes", "\(Money.fmt(linea.mes(1))) a month")).foregroundStyle(Paleta.brand)
                    }
                }
                .font(.subheadline)
                .frame(width: Self.anchoReparto, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .popover(isPresented: $repartiendo) {
                NavigationStack { RepartoIOS(linea: linea) }
                    .frame(idealWidth: 380, idealHeight: 640)
            }
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 54)
        .contextMenu {
            Button(role: .destructive) { Task { try? await vm.eliminar(linea) } } label: {
                Label(L.t("Quitar la línea", "Remove line"), systemImage: "trash")
            }
        }
        .onAppear { texto = linea.montoAnual == 0 ? "" : Money.fmt(linea.montoAnual) }
        .onChange(of: linea.montoAnual) { _, c in if !enfocado { texto = c == 0 ? "" : Money.fmt(c) } }
    }

    private func referencia(_ c: Centavos?) -> some View {
        Text(c.map { Money.fmt($0) } ?? "—").monospacedDigit().foregroundStyle(.secondary).lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(width: Self.anchoReferencia, alignment: .trailing)
    }

    private func guardar() {
        let c = Money.desdeTexto(texto) ?? 0
        guard c != linea.montoAnual else { return }
        var l = linea
        l.montoAnual = c
        Task { try? await vm.guardar(l) }
    }
}
