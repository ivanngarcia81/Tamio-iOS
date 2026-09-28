import SwiftUI

/// Hub de Tesorería para iPhone, fiel al handoff: KPI de saldo en caja,
/// sección REGISTRO (Movimientos, Aportantes, Depósitos) y ANÁLISIS (Reportes),
/// más EQUIPO (el Registro de la iglesia), que el handoff no traía.
struct IPhoneTesoreriaView: View {
    @State private var vm = DashboardViewModel()
    /// Solo para el conteo de cortes pendientes de la fila "Depósitos": decía
    /// "1 corte pendiente · Banorte ••4821" escrito a mano, y al entrar había
    /// tres, repartidos entre dos bancos. La puerta mentía sobre la sala.
    @State private var depositos = DepositosViewModel()

    var body: some View {
        List {
            Section {
                kpiSaldo
            }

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
            Section(L.t("REGISTRO", "RECORDS")) {
                NavigationLink { MovimientosView(tipo: .ingreso) } label: {
                    HubRow(icono: "arrow.left.arrow.right", color: Paleta.placaEsmeralda,
                           titulo: L.t("Movimientos", "Transactions"),
                           subtitulo: subtituloMovimientos)
                }
                NavigationLink { MiembrosView() } label: {
                    HubRow(icono: "person.2.fill", color: Paleta.placaTeal,
                           titulo: L.t("Aportantes", "Contributors"),
                           subtitulo: L.t("Diezmos y ofrendas por persona",
                                          "Tithes & offerings per person"))
                }
                NavigationLink { DepositosView() } label: {
                    HubRow(icono: "building.columns.fill", color: Paleta.aviso,
                           titulo: L.t("Depósitos", "Deposits"),
                           subtitulo: subtituloDepositos,
                           badge: depositos.pendientesCount)
                }
            }

            Section(L.t("ANÁLISIS", "ANALYSIS")) {
                NavigationLink { ReportesView() } label: {
                    HubRow(icono: "chart.bar.fill", color: Paleta.placaCielo,
                           titulo: L.t("Reportes", "Reports"),
                           subtitulo: L.t("Documentos del mes · PDF y hoja",
                                          "Monthly docs · PDF & spreadsheet"))
                }
            }

            // **El Registro, también aquí** (27-sep, decidido por Iván). Solo
            // tenía puerta en el hub de Secretaría, y el tesorero no tiene esa
            // pestaña: `Permisos` le da el Registro y el teléfono no le dejaba
            // llegar a él, justo a lo suyo —un descuadre, un movimiento dado de
            // baja—. Sin `permisos.ve(.registro)`: los dos roles que abren
            // este hub, administrador y tesorero, lo ven siempre.
            Section(L.t("EQUIPO", "TEAM")) {
                NavigationLink { RegistroView() } label: {
                    HubRow(icono: "list.bullet.rectangle", color: Paleta.placaPizarra,
                           titulo: L.t("Registro", "Log"),
                           subtitulo: L.t("Lo que ha pasado en la iglesia",
                                          "What has happened at the church"))
                }
            }
        }
        .listStyle(.insetGrouped)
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

    private var subtituloMovimientos: String {
        guard let d = vm.data else { return "" }
        return L.t("\(d.movimientosTotal) registros · \(d.sinDepositarCount) sin depositar",
                   "\(d.movimientosTotal) records · \(d.sinDepositarCount) undeposited")
    }

    /// La cuenta solo se nombra si todos los cortes pendientes van a la misma.
    private var subtituloDepositos: String {
        let n = depositos.pendientesCount
        let cortes = L.t("\(n) corte\(n == 1 ? "" : "s") pendiente\(n == 1 ? "" : "s")",
                         "\(n) pending cut\(n == 1 ? "" : "s")")
        guard let cuenta = depositos.cuentaResumen else { return cortes }
        return "\(cortes) · \(cuenta)"
    }

    private var kpiSaldo: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L.t("SALDO EN CAJA", "CASH ON HAND"))
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Group {
                if let d = vm.data {
                    AmountText(cents: d.saldoCaja, size: 26)
                } else {
                    Text("—").font(.system(size: 26, weight: .bold)).foregroundStyle(.secondary)
                }
            }
            Text(pieSaldo)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 6)
    }
}

/// Punto de entrada unificado para Ingresos y Gastos: selector en la barra
/// de navegación que conmuta entre las dos vistas existentes.
