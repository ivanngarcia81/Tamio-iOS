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
                CuadriculaMosaicos(entradas: [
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
                ], ancha: EntradaMosaico(MosaicoHub(icono: "list.bullet.rectangle",
                                                    titulo: L.t("Registro", "Log"),
                                                    degradado: .pizarra, ancho: true)) {
                    RegistroView()
                })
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
        .sincronizable { await vm.cargar() }
        .task { await depositos.cargar() }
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
