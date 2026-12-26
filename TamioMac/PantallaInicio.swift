import SwiftUI
import Charts

/// **Inicio, tal como lo dibuja la maqueta.**
///
/// Cuatro tarjetas arriba, la gráfica de ingresos contra gastos y la dona de
/// categorías, y abajo la actividad reciente junto a la semana. Todo sale de
/// `DashboardData`, que ya traía exactamente estas piezas — barras de seis
/// meses, dona de ingresos por categoría, recientes y agenda— porque el
/// Dashboard de iOS pinta lo mismo con otra forma.
struct PantallaInicio: View {
    let vm: DashboardViewModel
    let nombre: String
    /// Para que "Ver todos" y "Abrir bandeja" lleven a algún sitio.
    let ir: (SeccionMac) -> Void

    private var d: DashboardData? { vm.data }
    @State private var fondos = FondosViewModel.compartido
    @State private var presupuesto = PresupuestoViewModel.compartido
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                saludo
                tarjetas
                if Permisos.vigentes(sesion).ve(.tesoreria) { TarjetaCierreInicioMac() }
                // **P7 y F7, una fila nueva bajo las cuatro tarjetas** (nota 3):
                // Presupuesto a lo ancho y Fondos a 300 pt a la derecha. Si
                // solo hay una de las dos, ocupa la fila entera; sin ninguna,
                // la fila no existe.
                let conFondos = fondos.hayFondos && Permisos.vigentes(sesion).ve(.tesoreria)
                if muestraPresupuesto && conFondos {
                    HStack(alignment: .top, spacing: 14) {
                        tarjetaPresupuesto.frame(maxWidth: .infinity)
                        tarjetaFondos.frame(width: Letra.pt(300))
                    }
                } else if muestraPresupuesto {
                    tarjetaPresupuesto
                } else if conFondos {
                    tarjetaFondos
                }
                HStack(alignment: .top, spacing: 14) {
                    grafica.frame(maxWidth: .infinity)
                    dona.frame(width: Letra.pt(300))
                }
                HStack(alignment: .top, spacing: 14) {
                    recientes.frame(maxWidth: .infinity)
                    semana.frame(width: Letra.pt(300))
                }
            }
            .padding(26)
        }
        // **El suelo gris bajo las tarjetas.** Es la otra mitad de la
        // jerarquía: sin él las tarjetas blancas flotan sobre blanco y no se
        // distingue dónde acaba una.
        .background(Color.suelo)
        .task { await vm.cargar() }
        .task { await fondos.cargarSaldos() }
        .task { await presupuesto.cargar() }
    }

    // MARK: - Presupuesto (P7)

    /// Solo con un presupuesto aprobado del año en curso, y nunca para la
    /// secretaría (P6–P8 notas 1 y 7).
    private var muestraPresupuesto: Bool {
        Permisos.vigentes(sesion).ve(.tesoreria) && (presupuesto.aprobado || presupuesto.reabierto)
            && presupuesto.anio == Calendar.current.component(.year, from: Date())
    }

    /// Los gastos del año contra lo presupuestado, con la raya del año
    /// corrido; la categoría que más se pasó y la que va cerca; los ingresos.
    private var tarjetaPresupuesto: some View {
        let r = presupuesto.resumen(.anio)
        let pct = r.gastosPresupuestados > 0 ? Int((Double(r.gastosReales) / Double(r.gastosPresupuestados) * 100).rounded()) : 0
        let pasada = r.gastos.filter { $0.estado == .sePaso && $0.presupuestado > 0 }
            .max { ($0.real - $0.presupuestado) < ($1.real - $1.presupuestado) }
        let cerca = r.gastos.filter { $0.estado == .cerca }.max { $0.proporcion < $1.proporcion }
        return Tarjeta(titulo: L.t("Presupuesto \(String(presupuesto.anio))", "\(String(presupuesto.anio)) budget"),
                       enlace: L.t("Ver presupuesto", "View budget"), accion: { ir(.presupuesto) }) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    (Text(L.t("Gastos del año: ", "Expenses this year: ")) + Text(Money.fmt(r.gastosReales)).bold()
                     + Text(L.t(" de \(Money.fmt(r.gastosPresupuestados))", " of \(Money.fmt(r.gastosPresupuestados))")).foregroundStyle(.secondary))
                        .font(.sistema(size: 13))
                    Spacer()
                    Text(L.t("\(pct) % gastado · \(Int((presupuesto.fraccionDelAnio * 100).rounded())) % del año",
                             "\(pct)% spent · \(Int((presupuesto.fraccionDelAnio * 100).rounded()))% of the year"))
                        .font(.sistema(size: 12)).foregroundStyle(.secondary)
                }
                BarraPresupuesto(proporcion: r.gastosPresupuestados > 0 ? Double(r.gastosReales) / Double(r.gastosPresupuestados) : 0,
                                 estado: CalculadoraPresupuesto.estado(ingreso: false, presupuestado: r.gastosPresupuestados,
                                                                      real: r.gastosReales, fraccion: r.fraccion),
                                 fraccion: r.fraccion, alto: 8)
                if pasada == nil && cerca == nil {
                    Text(L.t("Todo va dentro del presupuesto", "Everything is within budget")).font(.sistema(size: 12)).foregroundStyle(.secondary)
                }
                if let p = pasada {
                    Label(L.t("\(Catalogos.etiquetaDeCategoria(p.categoria)) se pasó \(Money.fmt(p.real - p.presupuestado))",
                              "\(Catalogos.etiquetaDeCategoria(p.categoria)) is over by \(Money.fmt(p.real - p.presupuestado))"),
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.sistema(size: 12)).foregroundStyle(Paleta.negativo)
                }
                if let c = cerca {
                    Label(L.t("\(Catalogos.etiquetaDeCategoria(c.categoria)) en \(Int((c.proporcion * 100).rounded())) %",
                              "\(Catalogos.etiquetaDeCategoria(c.categoria)) at \(Int((c.proporcion * 100).rounded()))%"),
                          systemImage: "circle.fill")
                        .font(.sistema(size: 12)).foregroundStyle(Paleta.aviso)
                }
                if r.ingresosPresupuestados > 0 {
                    Text(L.t("Ingresos: \(Money.fmt(r.ingresosReales)) de \(Money.fmt(r.ingresosPresupuestados)) · \(Int((Double(r.ingresosReales) / Double(r.ingresosPresupuestados) * 100).rounded())) %",
                             "Income: \(Money.fmt(r.ingresosReales)) of \(Money.fmt(r.ingresosPresupuestados)) · \(Int((Double(r.ingresosReales) / Double(r.ingresosPresupuestados) * 100).rounded()))%"))
                        .font(.sistema(size: 12)).foregroundStyle(.secondary)
                }
            }
            .padding(.top, 8)
        }
    }

    // MARK: - Fondos (F7)

    /// Hasta tres fondos de mayor a menor saldo, sin el General; un
    /// restringido en negativo entra siempre, con el triángulo. Abajo, el
    /// General y el saldo de tesorería (F4 nota 4).
    private var tarjetaFondos: some View {
        let otros = fondos.saldos.filter { $0.fondo?.activo ?? false }
        let negativos = otros.filter(\.restringidoEnNegativo)
        let resto = otros.filter { !$0.restringidoEnNegativo }.sorted { $0.final > $1.final }
        let filas = Array(resto.prefix(max(0, 3 - negativos.count))) + negativos
        return Tarjeta(titulo: L.t("Fondos", "Funds"), enlace: L.t("Ver todos", "See all"), accion: { ir(.fondos) }) {
            VStack(spacing: 0) {
                ForEach(filas) { s in filaFondo(s.fondo?.nombre ?? "", s.final, s.fondo, aviso: s.restringidoEnNegativo) }
                Divider().padding(.vertical, 4)
                filaFondo(fondos.general, fondos.saldo(nil)?.final ?? 0, nil, aviso: false)
                HStack {
                    Text(L.t("Saldo de tesorería", "Treasury balance")).font(.sistema(size: 13, weight: .semibold))
                    Spacer()
                    Text(Money.saldo(fondos.saldoTesoreria)).font(.sistema(size: 13, weight: .bold)).monospacedDigit()
                }
                .padding(.vertical, 5)
            }
            .padding(.top, 8)
        }
    }

    private func filaFondo(_ nombre: String, _ saldo: Centavos, _ f: Fondo?, aviso: Bool) -> some View {
        HStack(spacing: 6) {
            Text(nombre).font(.sistema(size: 13)).lineLimit(1)
            if f?.restringido == true {
                Image(systemName: "lock.fill").font(.sistema(size: 10)).foregroundStyle(Paleta.morado)
                    .help(L.t("Restringido", "Restricted"))
            }
            if aviso {
                Image(systemName: "exclamationmark.triangle.fill").font(.sistema(size: 11)).foregroundStyle(Paleta.aviso)
                    .help(L.t("Restringido en negativo", "Restricted fund below zero"))
            }
            Spacer()
            Text(Money.saldo(saldo)).font(.sistema(size: 13, weight: .semibold)).monospacedDigit()
                .foregroundStyle(saldo < 0 ? Paleta.negativo : .primary)
        }
        .padding(.vertical, 5)
    }

    // MARK: - Saludo

    private var saludo: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(salutacion)
                .font(.sistema(size: 26, weight: .bold))
            Text(subtituloDelDia)
                .font(.sistema(size: 13))
                .foregroundStyle(.secondary)
        }
    }

    /// **Buenos días, buenas tardes o buenas noches.** La maqueta dice "Good
    /// morning" porque la dibujaron a las 9:41; una app que saluda con "buenos
    /// días" a las once de la noche se nota enseguida que no mira la hora.
    private var salutacion: String {
        let h = Calendar.current.component(.hour, from: Date())
        let saludo: String
        switch h {
        case 0..<12:  saludo = L.t("Buenos días", "Good morning")
        case 12..<19: saludo = L.t("Buenas tardes", "Good afternoon")
        default:      saludo = L.t("Buenas noches", "Good evening")
        }
        let n = nombre.split(separator: " ").first.map(String.init) ?? ""
        return n.isEmpty ? saludo : "\(saludo), \(n)"
    }

    private var subtituloDelDia: String {
        // **Con `L.locale`.** `formatted` a secas usa el idioma del sistema, y
        // con el Mac en inglés y Tamio en español salía «Sunday, November 1».
        let hoy = Date().formatted(.dateTime.weekday(.wide).day().month(.wide).locale(L.locale))
        guard let dias = d?.corteDias, dias > 0 else { return hoy }
        // Con un día, «en 1 días» salía el penúltimo día de cada mes.
        if dias == 1 { return L.t("\(hoy) · el mes cierra mañana", "\(hoy) · month closes tomorrow") }
        return L.t("\(hoy) · el mes cierra en \(dias) días",
                   "\(hoy) · month closes in \(dias) days")
    }

    // MARK: - Las cuatro tarjetas

    private var tarjetas: some View {
        HStack(spacing: 14) {
            TarjetaKPI(rotulo: L.t("Saldo en caja", "Cash on hand"),
                       valor: Money.saldo(d?.saldoCaja ?? 0),
                       delta: d?.deltaSaldo, contra: vm.periodoAnteriorLegible,
                       nota: d.map { L.t("\($0.sinDepositarCount) sin depositar",
                                         "\($0.sinDepositarCount) not deposited") })
            TarjetaKPI(rotulo: L.t("Ingresos del periodo", "Period income"),
                       valor: Money.fmt(d?.ingresos ?? 0),
                       delta: d?.deltaIngresos, contra: vm.periodoAnteriorLegible,
                       nota: d.map { registros($0.registrosIngreso) })
            TarjetaKPI(rotulo: L.t("Gastos del periodo", "Period expenses"),
                       valor: Money.fmt(d?.gastos ?? 0),
                       delta: d?.deltaGastos, contra: vm.periodoAnteriorLegible,
                       deltaAlRevés: true,
                       nota: d.map { registros($0.registrosGasto) })
            TarjetaKPI(rotulo: L.t("Por revisar", "To review"),
                       valor: "\(d?.pendientes ?? 0)",
                       enlace: L.t("Abrir la bandeja →", "Open tray →"),
                       accion: { ir(.porRevisar) })
        }
    }

    private func registros(_ n: Int) -> String {
        n == 1 ? L.t("1 registro", "1 record") : L.t("\(n) registros", "\(n) records")
    }

    // MARK: - Ingresos contra gastos

    private var grafica: some View {
        Tarjeta(titulo: L.t("Ingresos contra gastos", "Income vs expenses"),
                extra: L.t("Últimos 6 meses", "Last 6 months")) {
            if let tramos = d?.tramos, !tramos.isEmpty {
                Chart {
                    ForEach(tramos) { t in
                        BarMark(x: .value("Mes", t.etiqueta),
                                y: .value("Importe", Double(t.ingresos) / 100))
                            .foregroundStyle(Paleta.brand)
                            .position(by: .value("Serie", L.t("Ingresos", "Income")))
                        BarMark(x: .value("Mes", t.etiqueta),
                                y: .value("Importe", Double(t.gastos) / 100))
                            .foregroundStyle(Paleta.brandMuted)
                            .position(by: .value("Serie", L.t("Gastos", "Expenses")))
                    }
                }
                .chartLegend(position: .bottom, alignment: .leading)
                .frame(height: Letra.pt(168))
                .padding(.top, 12)
            } else {
                vacio(L.t("Todavía no hay meses que comparar",
                          "No months to compare yet"))
            }
        }
    }

    // MARK: - La dona

    private var dona: some View {
        Tarjeta(titulo: L.t("Ingresos por categoría", "Income by category")) {
            let cats = d?.ingresosPorCategoria ?? []
            if cats.isEmpty {
                vacio(L.t("Sin ingresos en el periodo", "No income this period"))
            } else {
                let total = cats.reduce(0) { $0 + $1.monto }
                // Un color por categoría, sin repetir dentro de la dona.
                let colores = Paleta.coloresSinRepetir(cats.map(\.nombre))
                Chart(cats) { c in
                    SectorMark(angle: .value("Importe", Double(c.monto) / 100),
                               innerRadius: .ratio(0.62), angularInset: 1.5)
                        .foregroundStyle(colores[c.nombre] ?? Paleta.pizarra)
                        .cornerRadius(3)
                }
                // **El total va DENTRO del agujero**, como en el handoff. Sin
                // él la dona solo dice cómo se reparte; con él dice además de
                // cuánto se reparte, que es la mitad de la pregunta.
                .chartBackground { _ in
                    // Dentro del agujero (0,62 de 140 = 86 pt): con letra grande
                    // «Noviembre 2026» se salía por los lados.
                    VStack(spacing: 0) {
                        Text(Money.compact(total))
                            .font(.sistema(size: 14, weight: .bold))
                            .monospacedDigit()
                        Text(vm.periodoLegible)
                            .font(.sistema(size: 10))
                            .foregroundStyle(.secondary)
                    }
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .frame(maxWidth: Letra.pt(76))
                }
                .frame(height: Letra.pt(140))
                .padding(.top, 10)

                VStack(spacing: 7) {
                    ForEach(cats) { c in
                        HStack(spacing: 8) {
                            RoundedRectangle(cornerRadius: 2, style: .continuous)
                                .fill(colores[c.nombre] ?? Paleta.pizarra)
                                .frame(width: Letra.pt(9), height: Letra.pt(9))
                            Text(c.nombre).font(.sistema(size: 12)).lineLimit(1)
                            Spacer(minLength: 6)
                            // **Porcentaje y no importe.** El importe ya está
                            // en el centro de la dona; repetirlo por categoría
                            // gasta el renglón en el dato que menos dice. Lo
                            // que se viene a ver aquí es el REPARTO.
                            Text(total > 0 ? "\(Int((Double(c.monto) / Double(total) * 100).rounded()))%" : "—")
                                .font(.sistema(size: 12))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.top, 12)
            }
        }
    }

    // MARK: - Reciente y la semana

    private var recientes: some View {
        Tarjeta(titulo: L.t("Actividad reciente", "Recent activity"),
                enlace: L.t("Ver todos", "See all"),
                accion: { ir(.ingresos) }) {
            let tx = d?.recientes ?? []
            if tx.isEmpty {
                vacio(L.t("Todavía no hay movimientos", "No transactions yet"))
            } else {
                VStack(spacing: 0) {
                    ForEach(tx) { t in
                        HStack(spacing: 11) {
                            Text(t.titular.prefix(1).uppercased())
                                .font(.sistema(size: 12, weight: .semibold))
                                .foregroundStyle(Paleta.sobreRelleno)
                                .frame(width: Letra.pt(30), height: Letra.pt(30))
                                .background(Paleta.categoria(Catalogos.clave(deEtiqueta: t.categoria),
                                                             nombre: t.categoria),
                                            in: Circle())
                            // El handoff pone la CATEGORÍA y la persona en el
                            // renglón de arriba, y el folio con el método
                            // debajo. Estaba al revés: el nombre arriba solo y
                            // la categoría abajo, que esconde el folio — el
                            // dato con el que se busca un movimiento.
                            VStack(alignment: .leading, spacing: 1) {
                                // `titular` ya trae la categoría en la lengua de
                                // la app; `t.categoria` es la clave guardada.
                                Text(t.titular)
                                    .font(.sistema(size: 12.5, weight: .medium))
                                    .lineLimit(1)
                                // `subtitulo` traduce el método: se guarda como
                                // se capturó, y un diezmo apuntado en español
                                // salía «Folio 28 · Efectivo» con la app en
                                // inglés (26-oct).
                                Text(t.subtitulo)
                                    .font(.sistema(size: 11.5))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 6)
                            Text(Money.firmado(t.monto, ingreso: t.tipo == .ingreso))
                                .font(.sistema(size: 13, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(Money.color(ingreso: t.tipo == .ingreso))
                        }
                        .padding(.vertical, 9)
                        .overlay(alignment: .top) { Divider() }
                    }
                }
                .padding(.top, 2)
            }
        }
    }

    private var semana: some View {
        Tarjeta(titulo: L.t("Esta semana", "This week"),
                enlace: L.t("Agenda", "Calendar"),
                accion: { ir(.agenda) }) {
            let items = d?.semana ?? []
            if items.isEmpty {
                vacio(L.t("Nada agendado esta semana", "Nothing scheduled this week"))
            } else {
                VStack(spacing: 0) {
                    ForEach(items) { e in
                        HStack(spacing: 11) {
                            VStack(spacing: 0) {
                                Text(e.dia)
                                    .font(.sistema(size: 10.5, weight: .semibold))
                                    .foregroundStyle(.secondary)
                                Text(e.num)
                                    .font(.sistema(size: 15, weight: .semibold))
                                    .monospacedDigit()
                            }
                            .frame(width: Letra.pt(34))
                            VStack(alignment: .leading, spacing: 1) {
                                Text(e.titulo)
                                    .font(.sistema(size: 12.5, weight: .medium))
                                    .lineLimit(1)
                                Text(e.subtitulo)
                                    .font(.sistema(size: 11.5))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 0)
                            // El punto por familia de actividad. Faltaba, y es
                            // lo que deja distinguir de un vistazo un culto de
                            // una reunión o de un vencimiento.
                            Circle()
                                .fill(Paleta.agenda[min(e.familia, Paleta.agenda.count - 1)])
                                .frame(width: Letra.pt(8), height: Letra.pt(8))
                        }
                        .padding(.vertical, 9)
                        .overlay(alignment: .top) { Divider() }
                    }
                }
                .padding(.top, 2)
            }
        }
    }

    private func vacio(_ texto: String) -> some View {
        Text(texto)
            .font(.sistema(size: 12))
            .foregroundStyle(.tertiary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 24)
    }
}

// MARK: - Piezas

/// Una tarjeta de cifra. La variación va con su flecha y su color.
struct TarjetaKPI: View {
    let rotulo: String
    let valor: String
    var delta: Double? = nil
    /// "vs agosto", ya con el "vs": `periodoAnteriorLegible` lo trae puesto, y
    /// añadirlo aquí también daba "vs vs septiembre" (1-oct, el primer día en
    /// que la maqueta tuvo mes anterior con que comparar).
    /// El handoff lo escribe y sin ello un "▲ 4,2 %" no dice
    /// respecto a qué: el mismo número significa cosas distintas comparado
    /// con el mes pasado o con el año pasado.
    var contra: String? = nil
    /// **Para Gastos, subir es malo.** Sin esto la tarjeta pintaría en verde
    /// que este mes se gastó un 12 % más, que es exactamente al revés.
    var deltaAlRevés: Bool = false
    var nota: String? = nil
    var enlace: String? = nil
    var accion: (() -> Void)? = nil

    private func flecha(_ d: Double) -> String { d >= 0 ? "▲" : "▼" }

    private func lineaNota(conContra: Bool) -> some View {
        HStack(spacing: 6) {
            if let nota {
                Text(nota).foregroundStyle(.secondary).lineLimit(1)
            }
            // **La variación solo si HAY con qué comparar.** En el primer
            // mes de una iglesia no hay periodo anterior, y un "▲ 0 %"
            // inventado es peor que no decir nada.
            if let delta {
                // Se arma como String y no con `specifier:` dentro del
                // literal: eso lo convierte en `LocalizedStringKey`, que no
                // se puede concatenar con el " vs agosto" de detrás.
                Text(flecha(delta) + " " + String(format: "%.1f", abs(delta * 100)) + "%"
                     + (conContra ? contra.map { " \($0)" } ?? "" : ""))
                    .fontWeight(.semibold)
                    .foregroundStyle(tintaDelta)
                    .lineLimit(1)
            }
        }
        .fixedSize(horizontal: conContra, vertical: false)
    }

    private var tintaDelta: Color {
        guard let delta else { return .secondary }
        let bueno = deltaAlRevés ? delta < 0 : delta > 0
        return bueno ? Paleta.brand : Paleta.negativo
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(rotulo)
                .font(.sistema(size: 12.5))
                .foregroundStyle(.secondary)
                .lineLimit(1).minimumScaleFactor(0.8)
            // **La cifra, en una línea.** Con el inspector abierto, o con la
            // letra «Muy grande», «$28,633.00» se partía en «$28,633.0» y un
            // «0» debajo: mejor encogerla un poco que partir un número.
            Text(valor)
                .font(.sistema(size: 25, weight: .bold))
                .monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.6)
                .padding(.top, 6)
            // **Si "vs septiembre" no cabe, se cae él y no la cifra.** A 1440
            // de ancho la tarjeta mide unos 195 puntos y "3 registros ▼ 75.4%
            // vs septiembre" salía "vs se…". Es lo mismo que decidió el
            // iPhone (`DashboardView`): el porcentaje solo se entiende igual.
            ViewThatFits(in: .horizontal) {
                lineaNota(conContra: true)
                lineaNota(conContra: false)
            }
            .font(.sistema(size: 12))
            .padding(.top, 5)

            if let enlace, let accion {
                Button(enlace, action: accion)
                    .buttonStyle(.link)
                    .font(.sistema(size: 12, weight: .semibold))
                    .padding(.top, 5)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(15)
        .tarjetaMac(14)
    }
}

/// El contenedor blanco con su título, y opcionalmente un enlace a la derecha.
struct Tarjeta<C: View>: View {
    let titulo: String
    var extra: String? = nil
    var enlace: String? = nil
    var accion: (() -> Void)? = nil
    @ViewBuilder let contenido: () -> C

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(titulo).font(.sistema(size: 13, weight: .semibold))
                Spacer(minLength: 8)
                if let extra {
                    Text(extra).font(.sistema(size: 11.5)).foregroundStyle(.secondary)
                }
                if let enlace, let accion {
                    Button(enlace, action: accion)
                        .buttonStyle(.link)
                        .font(.sistema(size: 12))
                }
            }
            contenido()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .tarjetaMac(14)
    }
}
