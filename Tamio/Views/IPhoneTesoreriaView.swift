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
                CuadriculaMosaicos(entradas: mosaicos + (veBanco ? [registro(ancho: false), mosaicoBanco] : []),
                                   ancha: veBanco ? nil : registro(ancho: true))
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
        .onReceive(NotificationCenter.default.publisher(for: BancoRepository.cambio)) { _ in cargarBanco() }
        .navigationDestination(isPresented: $abrirDepositos) { DepositosView() }
        .onChange(of: nav?.corteDestacado) { _, id in if id != nil { abrirDepositos = true } }
        .onAppear { if nav?.corteDestacado != nil { abrirDepositos = true } }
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
