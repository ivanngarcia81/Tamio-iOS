import Foundation
import Observation

@Observable
final class ReportesViewModel {
    private let repo: ReportesRepository

    private let base: [ReporteTipo]
    var seleccionId: String

    /// **«Fondos» es un tipo más, después de Anual** (F8 nota 1), y solo si la
    /// iglesia separa fondos: sin ellos, Reportes sale igual que antes.
    private(set) var conFondos = false
    /// El reporte de fondos, del mes elegido o del año elegido.
    var fondosAnual = false
    /// **«Presupuesto contra lo real», siempre, el último** (F8 nota 1): es
    /// por donde la secretaría ve el presupuesto aprobado (P1 nota 8).
    var tipos: [ReporteTipo] {
        base + (conFondos ? [ReporteTipo(id: "fondos", titulo: L.t("Saldos por fondo", "Fund balances"),
                                         subtitulo: L.t("Cada fondo y su saldo", "Each fund and its balance"))] : [])
             + [ReporteTipo(id: "presupuesto", titulo: L.t("Presupuesto contra lo real", "Budget vs. actual"),
                            subtitulo: L.t("Lo que se planeó y lo que pasó", "What was planned and what happened"))]
    }

    /// **Los periodos salen de los datos**, así que ya no se pueden saber al
    /// construir el ViewModel: se cargan con el resto. Antes eran los seis
    /// meses de la semilla, escritos en el repositorio.
    private(set) var periodos: [PeriodoContable] = []
    private(set) var categorias: [String] = []
    /// Clave del periodo elegido (`"2026-08"`), no su etiqueta.
    private(set) var periodoSel = ""
    /// `nil` = todas las categorías.
    private(set) var categoriaSel: String?

    private(set) var estado: EstadoFinanciero?

    /// Años con movimientos y el elegido, para el reporte anual. Van aparte de
    /// los periodos: el anual se filtra por año, no por mes, y compartir el
    /// mismo chip haría que cambiar de mes moviera el otro reporte.
    private(set) var anios: [String] = []
    private(set) var anioSel = ""
    private(set) var anual: ReporteAnual?

    private(set) var cargando = true

    init(repo: ReportesRepository = repositorioReportes()) {
        self.repo = repo
        self.base = repo.tipos()
        self.seleccionId = base.first?.id ?? "estado"
    }

    var seleccion: ReporteTipo? { tipos.first { $0.id == seleccionId } }

    /// Etiqueta del chip de periodo. Vacía mientras no hay datos.
    var periodoEtiqueta: String {
        estado?.periodo.etiqueta ?? Fechas.periodoLegible(periodoSel)
    }

    var categoriaEtiqueta: String {
        categoriaSel ?? L.t("Todas las categorías", "All categories")
    }

    /// No hay ni un movimiento aprobado: no es que el reporte esté vacío, es
    /// que todavía no hay nada que reportar.
    var sinDatos: Bool { !cargando && estado == nil }

    /// Qué reporte se está viendo. El chip de la barra y la barra inferior
    /// cambian con esto.
    var esAnual: Bool { seleccionId == "anual" }

    @MainActor
    func cargar() async {
        periodos = await repo.periodos()
        if periodoSel.isEmpty || !periodos.contains(where: { $0.clave == periodoSel }) {
            periodoSel = periodos.first?.clave ?? ""
        }
        categorias = await repo.categorias()
        // La categoría elegida puede no existir en el mes nuevo.
        if let c = categoriaSel, !categorias.contains(c) { categoriaSel = nil }
        estado = await repo.estadoFinanciero(periodo: periodoSel, categoria: categoriaSel)
        // El repositorio cae al mes más reciente si el pedido se quedó sin
        // datos; el chip tiene que decir el mes que se está viendo de verdad.
        if let clave = estado?.periodo.clave { periodoSel = clave }

        anios = await repo.anios()
        if anioSel.isEmpty || !anios.contains(anioSel) { anioSel = anios.first ?? "" }
        anual = await repo.anual(anio: anioSel)

        await FondosViewModel.compartido.cargarSaldos()
        conFondos = FondosViewModel.compartido.hayFondos
        if !conFondos && seleccionId == "fondos" { seleccionId = base.first?.id ?? "estado" }

        cargando = false
    }

    @MainActor
    func seleccionarPeriodo(_ clave: String) async {
        periodoSel = clave
        await cargar()
    }

    @MainActor
    func seleccionarAnio(_ a: String) async {
        anioSel = a
        anual = await repo.anual(anio: a)
    }

    @MainActor
    func seleccionarCategoria(_ c: String?) async {
        categoriaSel = c
        await cargar()
    }

    /// Resumen del reporte anual para "Compartir".
    var resumenAnual: String {
        guard let a = anual else { return "" }
        func linea(_ es: String, _ en: String, _ c: Centavos) -> String {
            "\(L.t(es, en)): \(Money.fmt(c)) \(Money.codigo)"
        }
        return [
            L.t("Reporte anual — \(a.anio)", "Annual report — \(a.anio)"),
            linea("Ingresos del año", "Income for the year", a.totalIngresos),
            linea("Gastos del año", "Expenses for the year", a.totalGastos),
            linea("Balance del año", "Year balance", a.balance),
        ].joined(separator: "\n")
    }

    /// Resumen en texto plano para "Compartir" (cuando no se quiere el PDF).
    /// Lleva el saldo final porque es la cifra por la que pregunta quien lo
    /// recibe: el balance del mes solo dice cómo fue el mes.
    var resumenTexto: String {
        guard let e = estado else { return "" }
        func linea(_ es: String, _ en: String, _ c: Centavos) -> String {
            "\(L.t(es, en)): \(Money.fmt(c)) \(Money.codigo)"
        }
        return [
            L.t("Estado financiero — \(e.periodo.etiqueta)",
                "Financial statement — \(e.periodo.etiqueta)"),
            linea("Saldo anterior", "Previous balance", e.saldoAnterior),
            linea("Ingresos", "Income", e.ingresosMes),
            linea("Gastos", "Expenses", e.gastosMes),
            linea("Saldo final", "Ending balance", e.saldoFinal),
        ].joined(separator: "\n")
    }
}

// MARK: - Exportar a QuickBooks (Q1)

/// Un renglón del CSV de asientos de diario de QuickBooks Online.
struct LineaQB: Equatable {
    let asiento: String
    let fecha: Date
    let cuenta: String
    let debito: Centavos
    let credito: Centavos
    let descripcion: String
    /// La Class: el fondo. Vacía sin «Separar fondos con Class».
    let clase: String
}

/// Un archivo listo para el contador.
struct ArchivoQB: Identifiable {
    let nombre: String
    let lineas: [LineaQB]
    var id: String { nombre }
    var asientos: Int { Set(lineas.map(\.asiento)).count }
    var csv: String { ExportadorQuickBooks.csv(lineas) }
}

/// **El CSV de asientos de diario que sube el contador** (plan §2). Puro: lo
/// prueban las unitarias sin base.
///
/// - Solo lo aprobado, como Reportes.
/// - Ingreso: cargo a la cuenta de su método (banco, caja) y abono a la de su
///   categoría. Gasto: cargo a la de su categoría y abono a la de su método. El
///   fondo va de Class en los dos renglones.
/// - Traspaso entre fondos: el mismo monto en la cuenta del banco, de una Class
///   a otra, y su contrapartida en «Transfers Between Funds» (patrimonio) en las
///   dos. Sin ella el banco cambiaba de fondo pero el patrimonio no, y el balance
///   de cada fondo no cuadraba (sandbox, 2-nov: General −$1,000, Misiones
///   +$1,000). Sin Class no se exporta: no movería nada.
/// - Sin cuenta, «Uncategorized Income / Expense / Asset», que existen en todo
///   QuickBooks Online: el archivo sube igual (diseño, Q1 nota 5).
/// - Más de 1,000 renglones: un archivo por mes, y nunca se parte un asiento.
enum ExportadorQuickBooks {
    static let sinCuentaIngreso = "Uncategorized Income"
    static let sinCuentaGasto = "Uncategorized Expense"
    static let sinCuentaPago = "Uncategorized Asset"
    /// La cuenta de patrimonio (Equity) de los traspasos entre fondos. Suma
    /// cero en la iglesia; cuadra el balance de cada Class. El importador no
    /// crea cuentas: sale en la lista de la guía.
    static let cuentaTraspasos = "Transfers Between Funds"
    static let limite = 1000
    /// El largo máximo del «Journal No.» en QuickBooks Online.
    static let largoNumero = 21

    /// El `origen` de una categoría: con su tipo delante, porque «misiones» y
    /// «otro» existen como ingreso y como gasto, y van a cuentas distintas.
    static func origen(categoria: String, tipo: TipoMovimiento) -> String {
        "\(tipo == .ingreso ? "ingreso" : "gasto"):\(Catalogos.categoriaGuardable(categoria))"
    }

    /// El `origen` de un método: su clave, u «otro».
    static func origen(metodo: String) -> String {
        Catalogos.clave(deMetodo: metodo)?.rawValue ?? "otro"
    }

    /// **Las sugerencias, en inglés** (Q2 nota 4): las cuentas que trae casi
    /// cualquier plan de cuentas de una iglesia en QuickBooks Online. Una
    /// categoría propia no tiene sugerencia: nace como «Falta».
    static func sugerencia(_ tipo: TipoMapeoQB, origen: String, fondo: Fondo? = nil) -> String {
        switch tipo {
        case .metodo:
            switch origen {
            case "efectivo": return "Undeposited Funds"
            case "tarjeta":  return "Credit Card"
            default:         return "Checking"
            }
        case .fondo:
            return fondo?.nombre ?? "General Fund"
        case .categoria:
            let ingresos: [String: String] = [
                "diezmo": "Tithes", "ofrenda": "Offerings", "misiones": "Missions Income",
                "eventos": "Event Income", "donativo": "Donations", "otro": "Other Income",
            ]
            let gastos: [String: String] = [
                "compensacion": "Salaries & Wages", "pastores": "Pastoral Compensation",
                "musicos": "Contract Labor", "suministros": "Supplies",
                "mobiliario": "Furniture & Equipment", "limpieza": "Janitorial",
                "utilidades": "Utilities", "mantenimiento": "Repairs & Maintenance",
                "alimentos": "Meals", "tecnologia": "Software & Technology", "misiones": "Missions",
                "ayudas": "Benevolence", "ayudaSocial": "Benevolence", "transporte": "Travel",
                "publicidad": "Advertising & Marketing", "renta": "Rent or Lease",
                "seguros": "Insurance", "varios": "Miscellaneous", "otro": "Other Expenses",
            ]
            let partes = origen.split(separator: ":", maxSplits: 1).map(String.init)
            guard partes.count == 2 else { return "" }
            return (partes[0] == "ingreso" ? ingresos : gastos)[partes[1]] ?? ""
        }
    }

    /// Las cuentas a usar: `cuenta(tipo, origen)` da la del mapeo ("" si
    /// falta); `clase(fondo)` la Class, o "" sin «Separar fondos».
    static func lineas(movimientos: [Movimiento], traspasos: [TraspasoFondo], forma: FormaExportacion,
                       cuenta: (TipoMapeoQB, String) -> String, clase: (String?) -> String,
                       nombreFondo: (String?) -> String, separarFondos: Bool,
                       cal: Calendar = .current) -> [LineaQB] {
        let aprobados = movimientos.filter { $0.estadoRevision == .aprobado }
            .sorted { ($0.fecha, $0.folio) < ($1.fecha, $1.folio) }
        func cuentaCategoria(_ m: Movimiento) -> String {
            let c = cuenta(.categoria, origen(categoria: m.categoria, tipo: m.tipo))
            return c.isEmpty ? (m.tipo == .ingreso ? sinCuentaIngreso : sinCuentaGasto) : c
        }
        func cuentaPago(_ metodo: String) -> String {
            let c = cuenta(.metodo, origen(metodo: metodo))
            return c.isEmpty ? sinCuentaPago : c
        }
        func cl(_ fondo: String?) -> String { separarFondos ? clase(fondo) : "" }
        let banco = cuentaPago(Catalogos.etiqueta(deMetodo: .transferencia))

        switch forma {
        case .detalle:
            var out: [LineaQB] = []
            for m in aprobados {
                let asiento = "TAMIO-\(m.tipo == .ingreso ? "I" : "G")-\(m.folio)"
                let desc = ["Folio \(m.folio)", Catalogos.etiquetaDeCategoria(m.categoria),
                            m.nota.flatMap { $0.isEmpty ? nil : $0 }].compactMap { $0 }.joined(separator: " · ")
                let pago = LineaQB(asiento: asiento, fecha: m.fecha, cuenta: cuentaPago(m.metodo),
                                   debito: m.tipo == .ingreso ? m.monto : 0, credito: m.tipo == .gasto ? m.monto : 0,
                                   descripcion: desc, clase: cl(m.fondo))
                let cat = LineaQB(asiento: asiento, fecha: m.fecha, cuenta: cuentaCategoria(m),
                                  debito: m.tipo == .gasto ? m.monto : 0, credito: m.tipo == .ingreso ? m.monto : 0,
                                  descripcion: desc, clase: cl(m.fondo))
                out += m.tipo == .ingreso ? [pago, cat] : [cat, pago]
            }
            if separarFondos {
                for t in traspasos.sorted(by: { $0.fecha < $1.fecha }) {
                    // El día sin guiones: QuickBooks no acepta más de 21
                    // caracteres en el número, y con ellos eran 23 (el
                    // sandbox lo rechazó y el resto del archivo sí entró).
                    let dia = Fechas.claveDia(t.fecha).replacingOccurrences(of: "-", with: "")
                    let asiento = "TAMIO-T-\(dia)-\(t.id.prefix(4))"
                    let desc = "Transfer \(nombreFondo(t.de)) → \(nombreFondo(t.a))"
                    out += [LineaQB(asiento: asiento, fecha: t.fecha, cuenta: banco, debito: t.monto, credito: 0,
                                    descripcion: desc, clase: clase(t.a)),
                            LineaQB(asiento: asiento, fecha: t.fecha, cuenta: cuentaTraspasos, debito: 0, credito: t.monto,
                                    descripcion: desc, clase: clase(t.a)),
                            LineaQB(asiento: asiento, fecha: t.fecha, cuenta: cuentaTraspasos, debito: t.monto, credito: 0,
                                    descripcion: desc, clase: clase(t.de)),
                            LineaQB(asiento: asiento, fecha: t.fecha, cuenta: banco, debito: 0, credito: t.monto,
                                    descripcion: desc, clase: clase(t.de))]
                }
            }
            return out

        case .resumen:
            // Un asiento por mes: los renglones suman por cuenta y Class, y el
            // asiento lleva fecha del último día del mes.
            struct Llave: Hashable { let cuenta: String; let clase: String; let debe: Bool }
            var porMes: [String: (fecha: Date, sumas: [Llave: Centavos], orden: [Llave])] = [:]
            func sumar(_ mes: String, _ fin: Date, _ k: Llave, _ c: Centavos) {
                var e = porMes[mes] ?? (fin, [:], [])
                if e.sumas[k] == nil { e.orden.append(k) }
                e.sumas[k, default: 0] += c
                porMes[mes] = e
            }
            func finDeMes(_ d: Date) -> Date {
                let inicio = cal.date(from: cal.dateComponents([.year, .month], from: d)) ?? d
                return cal.date(byAdding: DateComponents(month: 1, day: -1), to: inicio) ?? d
            }
            for m in aprobados {
                let mes = Fechas.claveMes(m.fecha), fin = finDeMes(m.fecha)
                if m.tipo == .ingreso {
                    sumar(mes, fin, Llave(cuenta: cuentaPago(m.metodo), clase: cl(m.fondo), debe: true), m.monto)
                    sumar(mes, fin, Llave(cuenta: cuentaCategoria(m), clase: cl(m.fondo), debe: false), m.monto)
                } else {
                    sumar(mes, fin, Llave(cuenta: cuentaCategoria(m), clase: cl(m.fondo), debe: true), m.monto)
                    sumar(mes, fin, Llave(cuenta: cuentaPago(m.metodo), clase: cl(m.fondo), debe: false), m.monto)
                }
            }
            if separarFondos {
                for t in traspasos {
                    let mes = Fechas.claveMes(t.fecha), fin = finDeMes(t.fecha)
                    sumar(mes, fin, Llave(cuenta: banco, clase: clase(t.a), debe: true), t.monto)
                    sumar(mes, fin, Llave(cuenta: cuentaTraspasos, clase: clase(t.a), debe: false), t.monto)
                    sumar(mes, fin, Llave(cuenta: cuentaTraspasos, clase: clase(t.de), debe: true), t.monto)
                    sumar(mes, fin, Llave(cuenta: banco, clase: clase(t.de), debe: false), t.monto)
                }
            }
            return porMes.keys.sorted().flatMap { mes -> [LineaQB] in
                let e = porMes[mes]!
                let asiento = "TAMIO-\(mes)"
                let desc = "Tamio \(Fechas.periodoLegible(mes))"
                // Primero los cargos y luego los abonos, como un asiento en papel.
                return (e.orden.filter(\.debe) + e.orden.filter { !$0.debe }).map { k in
                    LineaQB(asiento: asiento, fecha: e.fecha, cuenta: k.cuenta,
                            debito: k.debe ? e.sumas[k]! : 0, credito: k.debe ? 0 : e.sumas[k]!,
                            descripcion: desc, clase: k.clase)
                }
            }
        }
    }

    /// **Los archivos**: uno solo si cabe; si no, uno por mes; y si un mes
    /// solo no cabe, en trozos que nunca parten un asiento.
    static func archivos(_ lineas: [LineaQB], desde: String, hasta: String) -> [ArchivoQB] {
        let base = desde == hasta ? "tamio-quickbooks-\(desde)" : "tamio-quickbooks-\(desde)-a-\(hasta)"
        guard lineas.count > limite else { return [ArchivoQB(nombre: base + ".csv", lineas: lineas)] }
        var out: [ArchivoQB] = []
        let porMes = Dictionary(grouping: lineas) { Fechas.claveMes($0.fecha) }
        for mes in porMes.keys.sorted() {
            var trozo: [LineaQB] = [], n = 1
            var asientos: [[LineaQB]] = []
            for l in porMes[mes]! {
                if asientos.last?.first?.asiento == l.asiento { asientos[asientos.count - 1].append(l) }
                else { asientos.append([l]) }
            }
            for a in asientos {
                if trozo.count + a.count > limite, !trozo.isEmpty {
                    out.append(ArchivoQB(nombre: "tamio-quickbooks-\(mes)-\(n).csv", lineas: trozo))
                    trozo = []; n += 1
                }
                trozo += a
            }
            out.append(ArchivoQB(nombre: n == 1 ? "tamio-quickbooks-\(mes).csv" : "tamio-quickbooks-\(mes)-\(n).csv",
                                 lineas: trozo))
        }
        return out
    }

    /// El CSV que pide QuickBooks Online (Settings › Import data › Journal
    /// entries). Las fechas en MM/dd/yyyy y las cifras sin símbolo.
    static func csv(_ lineas: [LineaQB]) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "MM/dd/yyyy"
        func cifra(_ c: Centavos) -> String {
            c == 0 ? "" : String(format: "%d.%02d", c / 100, c % 100)
        }
        func campo(_ s: String) -> String {
            s.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" })
                ? "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : s
        }
        let cabecera = "Journal No.,Journal Date,Account Name,Debits,Credits,Description,Name,Class"
        return ([cabecera] + lineas.map { l in
            [l.asiento, f.string(from: l.fecha), l.cuenta, cifra(l.debito), cifra(l.credito),
             l.descripcion, "", l.clase].map(campo).joined(separator: ",")
        }).joined(separator: "\r\n") + "\r\n"
    }
}

/// Los grupos de Q2, en su orden.
enum GrupoMapeoQB: CaseIterable, Identifiable {
    case ingresos, gastos, metodos, fondos
    var id: Self { self }
    var titulo: String {
        switch self {
        case .ingresos: return L.t("Categorías · ingresos", "Categories · income")
        case .gastos:   return L.t("Categorías · gastos", "Categories · expenses")
        case .metodos:  return L.t("Métodos de pago", "Payment methods")
        case .fondos:   return L.t("Fondos · Class", "Funds · Class")
        }
    }
}

/// **Una fila del mapeo** (Q2): lo de Tamio a la izquierda, la cuenta o Class
/// de QuickBooks a la derecha, y su estado.
struct FilaMapeoQB: Identifiable, Hashable {
    let tipo: TipoMapeoQB
    let origen: String
    let etiqueta: String
    let grupo: GrupoMapeoQB
    var cuenta: String
    var sugerida: Bool
    let sugerencia: String
    /// Una categoría o un fondo archivado: en gris, al final de su grupo.
    var archivada = false
    var id: String { "\(tipo.rawValue):\(origen)" }
    var falta: Bool { cuenta.trimmingCharacters(in: .whitespaces).isEmpty }
    var estado: String {
        falta ? L.t("Falta", "Missing") : sugerida ? L.t("Sugerida", "Suggested") : L.t("Cambiada", "Changed")
    }
}

/// **Lo que va en el archivo** de un periodo (Q1), antes de exportarlo.
struct VistaPreviaQB {
    /// `"YYYY-MM"`.
    let desde: String
    let hasta: String
    let forma: FormaExportacion
    let lineas: [LineaQB]
    let archivos: [ArchivoQB]
    let ingresos: Centavos
    let gastos: Centavos
    let movimientos: Int
    let pendientes: (cuantos: Int, suma: Centavos)
    /// Categorías y métodos del periodo que no tienen cuenta: irán a
    /// «Uncategorized» (Q1 nota 5).
    let sinCuenta: [String]
    /// Exportaciones anteriores que tocan alguno de estos meses (Q1 nota 4).
    let antes: [ExportacionContable]
    /// Cuántos movimientos de esos meses cambiaron después de exportarlos.
    let cambios: Int
    let separarFondos: Bool

    var asientos: Int { Set(lineas.map(\.asiento)).count }
    var debitos: Centavos { lineas.reduce(0) { $0 + $1.debito } }
    var creditos: Centavos { lineas.reduce(0) { $0 + $1.credito } }
}

/// **El mapeo, lo exportado y la hoja de exportar** (Q1–Q5), compartido por
/// los tres aparatos como los fondos: lo que se mapea en el Mac vale en el iPhone.
@MainActor
@Observable
final class QuickBooksViewModel {
    static let compartido = QuickBooksViewModel()

    private(set) var guardado: [MapeoQB] = []
    private(set) var exportaciones: [ExportacionContable] = []
    /// Los cambios después de cada exportación, aún sin «Ya se corrigió».
    private(set) var cambios: [String: [CambioDespues]] = [:]
    /// Los meses con movimientos, el más reciente primero (`"YYYY-MM"`).
    private(set) var meses: [String] = []
    private var todos: [Movimiento] = []

    private let repo = repositorioQuickBooks()
    private var fondos: FondosViewModel { .compartido }
    private var cfg: ConfiguracionIglesiaViewModel { .compartido }

    private init() {}

    /// La primera vez no hay nada guardado: la hoja de exportar lleva al mapeo (Q5).
    var configurado: Bool { !guardado.isEmpty }
    var separarFondos: Bool { cfg.config.qbSepararFondos }

    func cargar() async {
        guardado = (try? await repo.mapeo()) ?? []
        exportaciones = (try? await repo.exportaciones()) ?? []
        await fondos.cargar()
        let movs = repositorioMovimientos()
        todos = ((try? await movs.lista(tipo: .ingreso)) ?? []) + ((try? await movs.lista(tipo: .gasto)) ?? [])
        meses = Set(todos.map { Fechas.claveMes($0.fecha) }).sorted(by: >)
        var c: [String: [CambioDespues]] = [:]
        for e in exportaciones {
            guard let (d, h) = rango(e.desde, e.hasta) else { continue }
            let desde = [e.creadaEn, e.cambiosVistosEn].compactMap { $0 }.max() ?? e.creadaEn ?? ""
            let lista = await repo.cambiosDespues(desde: d, hasta: h, despuesDe: desde)
            if !lista.isEmpty { c[e.id] = lista }
        }
        cambios = c
    }

    // MARK: Q2 · el mapeo

    /// Todas las filas: las categorías del catálogo y de la iglesia, los
    /// métodos y los fondos, con lo guardado encima de la sugerencia.
    var filas: [FilaMapeoQB] {
        let porId = Dictionary(guardado.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        func fila(_ tipo: TipoMapeoQB, _ origen: String, _ etiqueta: String, _ grupo: GrupoMapeoQB,
                  fondo: Fondo? = nil, archivada: Bool = false) -> FilaMapeoQB {
            let sug = ExportadorQuickBooks.sugerencia(tipo, origen: origen, fondo: fondo)
            let g = porId["\(tipo.rawValue):\(origen)"]
            return FilaMapeoQB(tipo: tipo, origen: origen, etiqueta: etiqueta, grupo: grupo,
                               cuenta: g?.cuenta ?? "", sugerida: g?.sugerida ?? true, sugerencia: sug,
                               archivada: archivada)
        }
        var out: [FilaMapeoQB] = []
        for (tipo, grupo) in [(TipoMovimiento.ingreso, GrupoMapeoQB.ingresos), (.gasto, .gastos)] {
            for clave in Catalogos.clavesDeCategoria(tipo) {
                out.append(fila(.categoria, ExportadorQuickBooks.origen(categoria: clave, tipo: tipo),
                                Catalogos.etiquetaDeCategoria(clave), grupo))
            }
        }
        for clave in ["efectivo", "cheque", "transferencia", "tarjeta", "domiciliado"] {
            let etiqueta = Catalogos.MetodoClave(rawValue: clave).map(Catalogos.etiqueta(deMetodo:)) ?? clave
            out.append(fila(.metodo, clave, etiqueta, .metodos))
        }
        out.append(fila(.metodo, "otro", L.t("Otro método", "Other method"), .metodos))
        out.append(fila(.fondo, "", fondos.general, .fondos))
        for f in fondos.fondos.sorted(by: { ($0.activo ? 0 : 1, $0.orden) < ($1.activo ? 0 : 1, $1.orden) }) {
            out.append(fila(.fondo, f.id, f.nombre, .fondos, fondo: f, archivada: !f.activo))
        }
        return out
    }

    /// Lo que falta: categorías y métodos sin cuenta y, con Class, fondos sin Class.
    var faltan: Int {
        filas.filter { $0.falta && !$0.archivada && ($0.tipo != .fondo || separarFondos) }.count
    }

    /// Las cuentas ya usadas, para elegir de un toque (Q2 nota 3).
    var cuentasUsadas: [String] {
        Array(Set(guardado.filter { $0.tipo != .fondo }.map(\.cuenta).filter { !$0.isEmpty })).sorted()
    }

    /// «Preparar el mapeo» (Q5): guarda las sugerencias de todo lo que aún no
    /// tiene fila. Lo que no tiene sugerencia queda vacío: «Falta».
    func preparar() async {
        let nuevas = filas.filter { f in !guardado.contains { $0.id == f.id } }
            .map { MapeoQB(tipo: $0.tipo, origen: $0.origen, cuenta: $0.sugerencia, sugerida: true) }
        try? await repo.guardar(nuevas)
        await cargar()
    }

    func guardar(_ f: FilaMapeoQB, cuenta: String) async {
        let limpia = cuenta.trimmingCharacters(in: .whitespaces)
        try? await repo.guardar([MapeoQB(tipo: f.tipo, origen: f.origen, cuenta: limpia,
                                         sugerida: limpia == f.sugerencia)])
        await cargar()
    }

    /// «Restaurar las sugerencias» (Q2 nota 4): solo las que siguen sugeridas,
    /// más las que no tienen fila. Las cambiadas a mano se quedan.
    func restaurar() async {
        let lista = filas.filter(\.sugerida)
            .map { MapeoQB(tipo: $0.tipo, origen: $0.origen, cuenta: $0.sugerencia, sugerida: true) }
        try? await repo.guardar(lista)
        await cargar()
    }

    func fijarSepararFondos(_ v: Bool) async {
        cfg.config.qbSepararFondos = v
        await cfg.guardarYa()
    }

    // MARK: Q1 · exportar

    private func rango(_ desde: String, _ hasta: String) -> (Date, Date)? {
        let d = Fechas.inicioDeMesDeClave(String(desde.prefix(7))) ?? Fechas.inicioDeDiaDeClave(desde)
        guard let d, let inicioH = Fechas.inicioDeMesDeClave(String(hasta.prefix(7))),
              let h = Calendar.current.date(byAdding: .month, value: 1, to: inicioH) else { return nil }
        return (d, h)
    }

    func cuenta(_ tipo: TipoMapeoQB, _ origen: String) -> String {
        guardado.first { $0.tipo == tipo && $0.origen == origen }?.cuenta ?? ""
    }

    /// La Class de un fondo: la del mapeo o, si falta, su nombre.
    func clase(_ fondo: String?) -> String {
        let c = cuenta(.fondo, fondo ?? "")
        return c.isEmpty ? (fondo.flatMap(fondos.fondo)?.nombre ?? "General Fund") : c
    }

    func vistaPrevia(desde: String, hasta: String, forma: FormaExportacion) -> VistaPreviaQB? {
        guard let (d, h) = rango(desde, hasta) else { return nil }
        let delPeriodo = todos.filter { $0.fecha >= d && $0.fecha < h }
        let aprobados = delPeriodo.filter { $0.estadoRevision == .aprobado }
        let pendientes = delPeriodo.filter { $0.estadoRevision == .pendiente }
        let lineas = ExportadorQuickBooks.lineas(
            movimientos: aprobados, traspasos: fondos.traspasos.filter { $0.fecha >= d && $0.fecha < h },
            forma: forma, cuenta: cuenta, clase: clase, nombreFondo: fondos.nombre, separarFondos: separarFondos)
        var sinCuenta: [String] = []
        for m in aprobados {
            let cat = ExportadorQuickBooks.origen(categoria: m.categoria, tipo: m.tipo)
            if cuenta(.categoria, cat).isEmpty { sinCuenta.append(Catalogos.etiquetaDeCategoria(m.categoria)) }
            if cuenta(.metodo, ExportadorQuickBooks.origen(metodo: m.metodo)).isEmpty {
                sinCuenta.append(Catalogos.etiquetaDeMetodo(m.metodo))
            }
        }
        let antes = exportaciones.filter { e in
            String(e.desde.prefix(7)) <= hasta && String(e.hasta.prefix(7)) >= desde
        }
        return VistaPreviaQB(
            desde: desde, hasta: hasta, forma: forma, lineas: lineas,
            archivos: ExportadorQuickBooks.archivos(lineas, desde: desde, hasta: hasta),
            ingresos: aprobados.filter { $0.tipo == .ingreso }.reduce(0) { $0 + $1.monto },
            gastos: aprobados.filter { $0.tipo == .gasto }.reduce(0) { $0 + $1.monto },
            movimientos: aprobados.count,
            pendientes: (pendientes.count, pendientes.reduce(0) { $0 + $1.monto }),
            sinCuenta: Array(Set(sinCuenta)).sorted(),
            antes: antes, cambios: antes.reduce(0) { $0 + (cambios[$1.id]?.count ?? 0) },
            separarFondos: separarFondos)
    }

    /// **Escribe los archivos y lo apunta en Q3.** Devuelve los CSV en una
    /// carpeta temporal, para la hoja de compartir o el panel de guardar.
    func exportar(_ v: VistaPreviaQB, autor: String) async throws -> [URL] {
        let carpeta = FileManager.default.temporaryDirectory.appendingPathComponent("quickbooks-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: carpeta, withIntermediateDirectories: true)
        var urls: [URL] = []
        for a in v.archivos {
            let url = carpeta.appendingPathComponent(a.nombre)
            try a.csv.write(to: url, atomically: true, encoding: .utf8)
            urls.append(url)
        }
        let fin = Fechas.inicioDeMesDeClave(v.hasta)
            .flatMap { Calendar.current.date(byAdding: DateComponents(month: 1, day: -1), to: $0) }
        try await repo.guardar(ExportacionContable(
            id: UUID().uuidString, desde: v.desde + "-01", hasta: fin.map { Fechas.claveDia($0) } ?? v.hasta,
            forma: v.forma, movimientos: v.movimientos, asientos: v.asientos,
            archivo: v.archivos.map(\.nombre).joined(separator: ", "),
            creadaPor: autor.isEmpty ? nil : autor, creadaEn: Fechas.iso()))
        await cargar()
        return urls
    }

    /// **El PDF para el contador** (Q4): en inglés siempre y, si la app está
    /// en español, también en español (Q3 · Q4 nota 5).
    func comoSubirlo(_ v: VistaPreviaQB) -> [URL] {
        var urls: [URL] = []
        if let en = PDFExport.render(ComoSubirloQBHojaPDF(v: v, ingles: true), nombre: "how-to-upload-to-quickbooks") {
            urls.append(en)
        }
        if L.esEspanol, let es = PDFExport.render(ComoSubirloQBHojaPDF(v: v, ingles: false),
                                                  nombre: "como-subirlo-a-quickbooks") {
            urls.append(es)
        }
        return urls
    }

    /// La lista de cambios para el contador (Q3 nota 3), en texto.
    func textoCambios(_ e: ExportacionContable) -> String {
        let lista = cambios[e.id] ?? []
        let periodo = String(e.desde.prefix(7)) == String(e.hasta.prefix(7))
            ? Fechas.periodoLegible(String(e.desde.prefix(7)))
            : "\(Fechas.periodoLegible(String(e.desde.prefix(7)))) – \(Fechas.periodoLegible(String(e.hasta.prefix(7))))"
        return ([L.t("Cambios en \(periodo) después de exportarlo a QuickBooks:",
                     "Changes in \(periodo) after it was exported to QuickBooks:")]
                + lista.map { c in
                    let quien = (c.tipo == .ingreso ? L.t("Ingreso", "Income") : L.t("Gasto", "Expense"))
                        + " \(c.folio) · \(Catalogos.etiquetaDeCategoria(c.categoria))"
                    let cuando = c.evento.cuando.map { Fechas.corta($0) } ?? ""
                    return "• \(quien): \(c.evento.texto)\(cuando.isEmpty ? "" : " · \(cuando)")"
                        + (c.evento.detalle.map { "\n  " + $0.replacingOccurrences(of: "\n", with: "\n  ") } ?? "")
                }).joined(separator: "\n")
    }

    /// «Ya se corrigió en QuickBooks» (Q3 nota 3).
    func marcarVistos(_ e: ExportacionContable) async {
        var e = e
        e.cambiosVistosEn = Fechas.iso()
        try? await repo.guardar(e)
        await cargar()
    }
}

// MARK: - Presupuesto (P1–P8)

/// Qué periodo se mira (P1): un mes, en lo que va del año o el año entero.
enum VistaPresupuesto: Hashable {
    case mes(Int), acumulado, anio
}

/// Cómo va una fila (P1 nota 2).
enum EstadoFilaPresupuesto {
    /// Va bien (verde).
    case bien
    /// Pasó del 90 % y va por delante del año (naranja).
    case cerca
    /// Lo real supera lo presupuestado en un gasto (rojo, «Se pasó $X»).
    case sePaso
    /// En ingresos, pasar es bueno (verde, «Por encima $X»).
    case porEncima
    /// Se gastó o entró en una categoría sin línea («Sin presupuesto»).
    case sinPresupuesto
}

/// Una fila de P1: una línea del presupuesto con lo real del periodo, o lo
/// real de una categoría sin línea.
struct FilaPresupuesto: Identifiable, Hashable {
    let tipo: TipoMovimiento
    let categoria: String
    let fondo: String?
    let presupuestado: Centavos
    let real: Centavos
    let estado: EstadoFilaPresupuesto
    var id: String { "\(tipo == .ingreso ? "i" : "g")|\(categoria)|\(fondo ?? "")" }
    /// Presupuesto − real: positiva es lo que queda (P1 nota 3).
    var diferencia: Centavos { presupuestado - real }
    var proporcion: Double { presupuestado > 0 ? Double(real) / Double(presupuestado) : 0 }
}

struct ResumenPresupuesto: Equatable {
    let filas: [FilaPresupuesto]
    /// Cuánto del periodo pasó (la raya de «hoy»); nil si no hay raya.
    let fraccion: Double?
    let pendientes: Int
    let pendientesSuma: Centavos

    var ingresos: [FilaPresupuesto] { filas.filter { $0.tipo == .ingreso } }
    var gastos: [FilaPresupuesto] { filas.filter { $0.tipo == .gasto } }
    var ingresosPresupuestados: Centavos { ingresos.reduce(0) { $0 + $1.presupuestado } }
    var ingresosReales: Centavos { ingresos.reduce(0) { $0 + $1.real } }
    var gastosPresupuestados: Centavos { gastos.reduce(0) { $0 + $1.presupuestado } }
    var gastosReales: Centavos { gastos.reduce(0) { $0 + $1.real } }
    /// Las categorías de gasto que se pasaron (el número rojo de la barra).
    var sePasaron: Int { gastos.filter { $0.estado == .sePaso }.count }
}

/// **Presupuestado contra lo real** (plan §3). Puro: lo prueban las unitarias.
enum CalculadoraPresupuesto {

    /// El periodo de una vista: desde, hasta, cuánto de cada línea cae en él
    /// y la raya de hoy.
    static func periodo(_ vista: VistaPresupuesto, anio: Int, hoy: Date = Date(), cal: Calendar = .current)
        -> (desde: Date, hasta: Date, presupuesto: (LineaPresupuesto) -> Centavos, fraccion: Double?) {
        let inicioAnio = cal.date(from: DateComponents(year: anio)) ?? hoy
        let finAnio = cal.date(byAdding: .year, value: 1, to: inicioAnio) ?? hoy
        let esteAnio = cal.component(.year, from: hoy) == anio
        let mesHoy = cal.component(.month, from: hoy)
        func fraccionDelMes(_ m: Int) -> Double {
            guard let inicio = cal.date(from: DateComponents(year: anio, month: m)),
                  let dias = cal.range(of: .day, in: .month, for: inicio)?.count else { return 1 }
            return Double(cal.component(.day, from: hoy)) / Double(dias)
        }
        switch vista {
        case .mes(let m):
            let desde = cal.date(from: DateComponents(year: anio, month: m)) ?? inicioAnio
            let hasta = cal.date(byAdding: .month, value: 1, to: desde) ?? finAnio
            let fr: Double? = esteAnio && m == mesHoy ? fraccionDelMes(m) : nil
            return (desde, hasta, { $0.mes(m) }, fr)
        case .acumulado:
            // De enero a hoy: el presupuesto también, con el mes en curso por
            // la parte que ya pasó. Aquí no hay raya (P1 nota 1).
            guard esteAnio else { return (inicioAnio, finAnio, { $0.montoAnual }, nil) }
            let manana = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: hoy)) ?? hoy
            let f = fraccionDelMes(mesHoy)
            return (inicioAnio, manana, { l in
                (1..<mesHoy).reduce(0) { $0 + l.mes($1) } + Centavos((Double(l.mes(mesHoy)) * f).rounded())
            }, nil)
        case .anio:
            var fr: Double? = nil
            if esteAnio, let dias = cal.range(of: .day, in: .year, for: hoy)?.count {
                fr = Double(cal.ordinality(of: .day, in: .year, for: hoy) ?? 1) / Double(dias)
            }
            return (inicioAnio, finAnio, { $0.montoAnual }, fr)
        }
    }

    /// **Las filas.** Una línea con fondo se lleva lo de su fondo; la línea sin
    /// fondo de esa categoría se lleva el resto. Lo que no tiene línea sale
    /// aparte, «Sin presupuesto», y suma al total (P1 nota 4). Solo lo aprobado.
    static func resumen(lineas: [LineaPresupuesto], movimientos: [Movimiento], vista: VistaPresupuesto,
                        anio: Int, hoy: Date = Date(), cal: Calendar = .current) -> ResumenPresupuesto {
        let p = periodo(vista, anio: anio, hoy: hoy, cal: cal)
        let enPeriodo = movimientos.filter { $0.fecha >= p.desde && $0.fecha < p.hasta }
        let aprobados = enPeriodo.filter { $0.estadoRevision == .aprobado }
        let pendientes = enPeriodo.filter { $0.estadoRevision == .pendiente }

        struct Llave: Hashable { let tipo: String; let cat: String; let fondo: String? }
        func tipo(_ m: Movimiento) -> String { m.tipo == .ingreso ? "ingreso" : "gasto" }
        var real: [Llave: Centavos] = [:]
        for m in aprobados {
            real[Llave(tipo: tipo(m), cat: Catalogos.categoriaGuardable(m.categoria), fondo: m.fondo), default: 0] += m.monto
        }

        var filas: [FilaPresupuesto] = []
        var usado = Set<Llave>()
        let porCategoria = Dictionary(grouping: lineas) { Llave(tipo: $0.tipo, cat: Catalogos.categoriaGuardable($0.categoria), fondo: nil) }
        for (cat, ls) in porCategoria {
            let fondosConLinea = Set(ls.compactMap(\.fondo))
            for l in ls {
                var r: Centavos
                if let f = l.fondo {
                    let k = Llave(tipo: cat.tipo, cat: cat.cat, fondo: f)
                    r = real[k] ?? 0
                    usado.insert(k)
                    // **Lo de esa categoría sin fondo, a su única línea** (Iván,
                    // 2-nov). Con Misiones presupuestada solo para el fondo
                    // Misiones, los gastos de antes de crear los fondos salían
                    // sueltos en «Sin presupuesto». Si hay dos líneas de fondo y
                    // ninguna sin fondo, no hay a cuál dárselo: siguen aparte.
                    if ls.count == 1 {
                        let sinFondo = Llave(tipo: cat.tipo, cat: cat.cat, fondo: nil)
                        r += real[sinFondo] ?? 0
                        usado.insert(sinFondo)
                    }
                } else {
                    let ks = real.keys.filter { $0.tipo == cat.tipo && $0.cat == cat.cat
                        && !($0.fondo.map(fondosConLinea.contains) ?? false) }
                    r = ks.reduce(0) { $0 + (real[$1] ?? 0) }
                    usado.formUnion(ks)
                }
                let presu = p.presupuesto(l)
                filas.append(FilaPresupuesto(tipo: l.tipoMovimiento, categoria: l.categoria, fondo: l.fondo,
                                             presupuestado: presu, real: r,
                                             estado: estado(ingreso: l.esIngreso, presupuestado: presu, real: r,
                                                            fraccion: p.fraccion)))
            }
        }
        for (k, r) in real where !usado.contains(k) && r > 0 {
            filas.append(FilaPresupuesto(tipo: k.tipo == "ingreso" ? .ingreso : .gasto, categoria: k.cat,
                                         fondo: k.fondo, presupuestado: 0, real: r, estado: .sinPresupuesto))
        }
        // Lo que se pasó primero, luego lo naranja, luego por monto (P1 nota 2).
        func rango(_ e: EstadoFilaPresupuesto) -> Int {
            switch e { case .sePaso: return 0; case .cerca: return 1; default: return 2 }
        }
        filas.sort { a, b in
            if a.tipo != b.tipo { return a.tipo == .gasto }
            if rango(a.estado) != rango(b.estado) { return rango(a.estado) < rango(b.estado) }
            return max(a.presupuestado, a.real) > max(b.presupuestado, b.real)
        }
        return ResumenPresupuesto(filas: filas, fraccion: p.fraccion, pendientes: pendientes.count,
                                  pendientesSuma: pendientes.reduce(0) { $0 + $1.monto })
    }

    static func estado(ingreso: Bool, presupuestado: Centavos, real: Centavos, fraccion: Double?) -> EstadoFilaPresupuesto {
        if ingreso { return real > presupuestado && presupuestado > 0 ? .porEncima : .bien }
        guard presupuestado > 0 else { return real > 0 ? .sePaso : .bien }
        if real > presupuestado { return .sePaso }
        let p = Double(real) / Double(presupuestado)
        if p >= 0.9 && p > (fraccion ?? 0) { return .cerca }
        return .bien
    }

    /// **«Copiar de 2026…»** (P3 nota 6): lo presupuestado ese año, o lo real
    /// (aprobado), proyectado al año entero si aún no cierra; con el ajuste
    /// en % para todo y, si se pide, **redondeado a $10** (la casilla del
    /// popover): con +5 % salen montos como $6,723.45 que nadie aprueba así.
    static func copiar(desdePresupuesto previas: [LineaPresupuesto]?, movimientosDelAnio: [Movimiento],
                       anio: Int, ajuste: Double, redondear: Bool = false,
                       hoy: Date = Date(), cal: Calendar = .current) -> [LineaPresupuesto] {
        // A $10 = 1.000 centavos, al más cercano. El año y cada mes a mano se
        // redondean por separado y lo que no cuadre va a diciembre, que así
        // también queda en decenas.
        func ajustar(_ c: Centavos) -> Centavos {
            let a = Centavos((Double(c) * (1 + ajuste / 100)).rounded())
            return redondear ? Centavos((Double(a) / 1_000).rounded()) * 1_000 : a
        }
        if let previas {
            return previas.enumerated().map { i, l in
                LineaPresupuesto(tipo: l.tipoMovimiento, categoria: l.categoria, fondo: l.fondo,
                                 montoAnual: ajustar(l.montoAnual), meses: l.meses.map { $0.map(ajustar) }, orden: i)
                .conMesesCuadrados()
            }
        }
        var fraccion = 1.0
        if cal.component(.year, from: hoy) == anio,
           let dias = cal.range(of: .day, in: .year, for: hoy)?.count {
            fraccion = Double(cal.ordinality(of: .day, in: .year, for: hoy) ?? dias) / Double(dias)
        }
        struct Llave: Hashable { let tipo: TipoMovimiento; let cat: String }
        var suma: [Llave: Centavos] = [:]
        for m in movimientosDelAnio where m.estadoRevision == .aprobado && cal.component(.year, from: m.fecha) == anio {
            suma[Llave(tipo: m.tipo, cat: Catalogos.categoriaGuardable(m.categoria)), default: 0] += m.monto
        }
        return suma.sorted { ($0.key.tipo == .ingreso ? 0 : 1, -$0.value) < ($1.key.tipo == .ingreso ? 0 : 1, -$1.value) }
            .enumerated().map { i, e in
                LineaPresupuesto(tipo: e.key.tipo, categoria: e.key.cat,
                                 montoAnual: ajustar(Centavos((Double(e.value) / max(fraccion, 0.01)).rounded())), orden: i)
            }
    }

    /// **Los avisos de Por revisar** (P8, decisión 3.c): uno por categoría de
    /// gasto y mes que se pasó, de enero al mes de hoy, sin los ya vistos.
    static func avisos(lineas: [LineaPresupuesto], movimientos: [Movimiento], anio: Int, vistos: Set<String>,
                       hoy: Date = Date(), cal: Calendar = .current) -> [Revision] {
        let gastos = lineas.filter { !$0.esIngreso }
        guard !gastos.isEmpty else { return [] }
        let hastaMes = cal.component(.year, from: hoy) == anio ? cal.component(.month, from: hoy)
                     : (cal.component(.year, from: hoy) > anio ? 12 : 0)
        guard hastaMes > 0 else { return [] }
        let porCategoria = Dictionary(grouping: gastos) { Catalogos.categoriaGuardable($0.categoria) }
        var out: [Revision] = []
        for m in 1...hastaMes {
            guard let inicio = cal.date(from: DateComponents(year: anio, month: m)),
                  let fin = cal.date(byAdding: .month, value: 1, to: inicio) else { continue }
            let clave = Fechas.claveMes(inicio)
            for (cat, ls) in porCategoria {
                guard !vistos.contains("\(clave)|\(cat)") else { continue }
                let presu = ls.reduce(0) { $0 + $1.mes(m) }
                let real = movimientos.filter {
                    $0.tipo == .gasto && $0.estadoRevision == .aprobado && $0.fecha >= inicio && $0.fecha < fin
                        && Catalogos.categoriaGuardable($0.categoria) == cat
                }.reduce(0) { $0 + $1.monto }
                guard presu > 0, real > presu else { continue }
                let anual = ls.reduce(0) { $0 + $1.montoAnual }
                let realAnio = movimientos.filter {
                    $0.tipo == .gasto && $0.estadoRevision == .aprobado && cal.component(.year, from: $0.fecha) == anio
                        && Catalogos.categoriaGuardable($0.categoria) == cat
                }.reduce(0) { $0 + $1.monto }
                let nombre = Catalogos.etiquetaDeCategoria(cat)
                let mesNombre = L.mesSuelto(inicio)
                out.append(Revision(
                    id: "pr-\(clave)-\(cat)", tipo: .presupuesto,
                    concepto: L.t("\(nombre) se pasó del presupuesto de \(mesNombre)", "\(nombre) went over the \(mesNombre) budget"),
                    detalleLista: "\(nombre) · \(Fechas.periodoLegible(clave))", archivado: true,
                    descripcion: L.t("\(Money.fmt(real)) de \(Money.fmt(presu)): \(Money.fmt(real - presu)) de más. En el año va \(Money.fmt(realAnio)) de \(Money.fmt(anual)).",
                                     "\(Money.fmt(real)) of \(Money.fmt(presu)): \(Money.fmt(real - presu)) over. For the year: \(Money.fmt(realAnio)) of \(Money.fmt(anual))."),
                    seccionTitulo: L.t("PRESUPUESTO", "BUDGET"),
                    campos: [CampoRevision(label: L.t("Presupuesto del mes", "Month’s budget"), valor: Money.fmt(presu)),
                             CampoRevision(label: L.t("Real del mes", "Month’s actual"), valor: Money.fmt(real), resalte: .rojo),
                             CampoRevision(label: L.t("De más", "Over"), valor: Money.fmt(real - presu), resalte: .rojo)],
                    seccionSecundaria: L.t("EN EL AÑO", "THIS YEAR"),
                    camposSecundarios: [CampoRevision(label: L.t("Presupuesto del año", "Year’s budget"), valor: Money.fmt(anual)),
                                        CampoRevision(label: L.t("Real del año", "Year’s actual"), valor: Money.fmt(realAnio))],
                    acciones: [AccionRevision(label: L.t("Ver el presupuesto", "See the budget"), kind: .verPresupuesto,
                                              prominente: true, navegacion: true),
                               AccionRevision(label: L.t("Enterado", "Got it"), kind: .enterado)],
                    presupuestoMes: clave, presupuestoCategoria: cat))
            }
        }
        return out
    }
}

extension LineaPresupuesto {
    /// Tras ajustar en %, los meses a mano pueden no sumar el año por un
    /// centavo de redondeo: la diferencia va a diciembre.
    func conMesesCuadrados() -> LineaPresupuesto {
        guard var m = meses, m.count == 12 else { return self }
        m[11] += montoAnual - m.reduce(0, +)
        var l = self
        l.meses = m
        return l
    }
}

/// **El presupuesto, compartido por los tres aparatos** (P1–P7). Edita el
/// borrador (administrador y tesorero) y aprueba o reabre (solo el
/// administrador, decisión 3.b; el servidor lo hace cumplir).
@MainActor
@Observable
final class PresupuestoViewModel {
    static let compartido = PresupuestoViewModel()

    var anio = Calendar.current.component(.year, from: Date())
    private(set) var presupuestos: [Presupuesto] = []
    private(set) var lineas: [LineaPresupuesto] = []
    private(set) var movimientos: [Movimiento] = []
    private let repo = repositorioPresupuesto()

    private init() {}

    var presupuesto: Presupuesto? { presupuestos.first { $0.anio == anio } }
    func presupuesto(de anio: Int) -> Presupuesto? { presupuestos.first { $0.anio == anio } }
    var aprobado: Bool { presupuesto?.estado == .aprobado }
    /// Reabierto: en borrador, pero con una copia aprobada.
    var reabierto: Bool { presupuesto?.estado == .borrador && presupuesto?.aprobadoLineas != nil }

    /// **Contra qué se compara** (P4 nota 5): mientras un presupuesto
    /// reabierto se edita, contra la copia aprobada.
    var lineasDeComparacion: [LineaPresupuesto] {
        reabierto ? (presupuesto?.aprobadoLineas ?? []) : lineas
    }

    func cargar() async {
        presupuestos = (try? await repo.presupuestos()) ?? []
        lineas = []
        if let p = presupuesto { lineas = (try? await repo.lineas(de: p.id)) ?? [] }
        let movs = repositorioMovimientos()
        movimientos = ((try? await movs.lista(tipo: .ingreso)) ?? []) + ((try? await movs.lista(tipo: .gasto)) ?? [])
    }

    func resumen(_ vista: VistaPresupuesto) -> ResumenPresupuesto {
        CalculadoraPresupuesto.resumen(lineas: lineasDeComparacion, movimientos: movimientos, vista: vista, anio: anio)
    }

    /// Los movimientos de una fila en un periodo, lo pendiente incluido (P2).
    func movimientos(de f: FilaPresupuesto, vista: VistaPresupuesto) -> [Movimiento] {
        let p = CalculadoraPresupuesto.periodo(vista, anio: anio)
        let conLinea = Set(lineasDeComparacion.filter {
            $0.tipoMovimiento == f.tipo && Catalogos.categoriaGuardable($0.categoria) == Catalogos.categoriaGuardable(f.categoria)
        }.compactMap(\.fondo))
        return movimientos.filter { m in
            m.tipo == f.tipo && m.fecha >= p.desde && m.fecha < p.hasta
                && Catalogos.categoriaGuardable(m.categoria) == Catalogos.categoriaGuardable(f.categoria)
                && (f.fondo.map { m.fondo == $0 } ?? !(m.fondo.map(conLinea.contains) ?? false))
        }.sorted { $0.fecha > $1.fecha }
    }

    /// El total del año de una fila, mes por mes (P2): presupuestado y real.
    func porMes(_ f: FilaPresupuesto) -> [(mes: Int, presupuestado: Centavos, real: Centavos)] {
        (1...12).map { m in
            let r = CalculadoraPresupuesto.resumen(lineas: lineasDeComparacion, movimientos: movimientos,
                                                   vista: .mes(m), anio: anio).filas.first { $0.id == f.id }
            return (m, r?.presupuestado ?? 0, r?.real ?? 0)
        }
    }

    /// «Octubre», «En lo que va», «Año completo».
    func nombre(_ v: VistaPresupuesto) -> String {
        switch v {
        case .mes(let m):
            return (Calendar.current.date(from: DateComponents(year: anio, month: m)).map { L.mesSuelto($0) } ?? "").capitalized
        case .acumulado: return L.t("En lo que va", "Year to date")
        case .anio:      return L.t("Año completo", "Full year")
        }
    }

    /// La vista del mes en curso, o diciembre si el año ya pasó.
    var mesActual: Int {
        let cal = Calendar.current
        if cal.component(.year, from: Date()) == anio { return cal.component(.month, from: Date()) }
        return cal.component(.year, from: Date()) > anio ? 12 : 1
    }

    /// «Aprobado · ACT-2026-0003», «Borrador», «Reabierto».
    var estadoLegible: String {
        guard let p = presupuesto else { return L.t("Sin presupuesto", "No budget") }
        if reabierto { return L.t("Reabierto · se compara con el aprobado", "Reopened · compared with the approved one") }
        if p.estado == .borrador { return L.t("Borrador · se guarda solo", "Draft · saves itself") }
        let folio = p.acta.flatMap { a in FondosViewModel.compartido.actas.first { $0.id == a }?.folio }
        let fecha = p.aprobadoEn.map(Fechas.diaLegible)
        return ([L.t("Aprobado", "Approved")] + [fecha, folio].compactMap { $0 }).joined(separator: " · ")
    }

    /// Cuánto del año pasó y cuántos días quedan (P1 nota 1).
    var fraccionDelAnio: Double { CalculadoraPresupuesto.periodo(.anio, anio: anio).fraccion ?? 1 }
    var diasParaCerrar: Int {
        let cal = Calendar.current
        guard let fin = cal.date(from: DateComponents(year: anio + 1)) else { return 0 }
        return max(0, cal.dateComponents([.day], from: cal.startOfDay(for: Date()), to: fin).day ?? 0)
    }

    /// Lo del año anterior, cargado aparte para la propuesta y la copia.
    private(set) var lineasAnteriores: [LineaPresupuesto] = []
    func cargarAnterior() async {
        guard let p = presupuesto(de: anio - 1) else { lineasAnteriores = []; return }
        let suyas = (try? await repo.lineas(de: p.id)) ?? []
        lineasAnteriores = p.estado == .aprobado ? suyas : (p.aprobadoLineas ?? suyas)
    }
    var referenciaAnterior: [String: Centavos] {
        var out: [String: Centavos] = [:]
        for l in lineasAnteriores { out["\(l.tipo)|\(Catalogos.categoriaGuardable(l.categoria))", default: 0] += l.montoAnual }
        return out
    }
    /// Lo real del año anterior, proyectado al año si aún no cierra: la
    /// columna «real*» del editor del iPad y del Mac (P3 nota 7). Mismas
    /// claves que `referenciaAnterior`.
    var realAnterior: [String: Centavos] {
        var out: [String: Centavos] = [:]
        for l in CalculadoraPresupuesto.copiar(desdePresupuesto: nil, movimientosDelAnio: movimientos, anio: anio - 1, ajuste: 0) {
            out["\(l.tipo)|\(Catalogos.categoriaGuardable(l.categoria))", default: 0] += l.montoAnual
        }
        return out
    }
    /// Si hay de dónde copiar: un presupuesto del año anterior o movimientos.
    var puedeCopiar: Bool {
        presupuesto(de: anio - 1) != nil
            || movimientos.contains { Calendar.current.component(.year, from: $0.fecha) == anio - 1 }
    }

    /// Las categorías de gasto que se pasaron en el año: el número rojo de la
    /// barra lateral y del mosaico (P1 nota 5). Solo con un presupuesto aprobado.
    var sePasaronEnElAnio: Int {
        guard aprobado || reabierto else { return 0 }
        return resumen(.anio).sePasaron
    }

    // MARK: Crear y editar (P3 · P5)

    private func asegurar() async throws -> Presupuesto {
        if let p = presupuesto { return p }
        let p = Presupuesto(id: Presupuesto.uid(anio: anio, iglesia: churchIdActivo), anio: anio, estado: .borrador)
        try await repo.guardar(p)
        await cargar()
        return p
    }

    func empezarEnBlanco() async throws {
        try SoloLectura.comprobar()
        _ = try await asegurar()
    }

    /// **Lo que hace falta para deshacer la última copia** (P3: «Copiado de lo
    /// presupuestado en 2026, +5 %. Deshacer» en el iPhone y el iPad; ⌘Z en el
    /// Mac). Solo lo que la copia tocó: lo que se agregó después a mano no se
    /// pierde al deshacer.
    struct CopiaDeshacible: Equatable {
        let id = UUID()
        let anio: Int
        /// «Copiado de lo presupuestado en 2026, +5 %.»
        let descripcion: String
        /// Las líneas que la copia pisó, como estaban antes.
        let pisadas: [LineaPresupuesto]
        /// Las que la copia creó: deshacer las quita.
        let creadas: [String]
    }
    private var copiaHecha: CopiaDeshacible?
    /// La copia que se puede deshacer, si es de este año.
    var copiaDeshacible: CopiaDeshacible? { copiaHecha?.anio == anio ? copiaHecha : nil }

    /// «Copiar de 2026…»: lo presupuestado o lo real, con el ajuste en % y el
    /// redondeo a $10. **Reemplaza** los montos de las categorías que ya
    /// tenían línea («Reemplaza los montos de 2027 que ya escribiste», P3):
    /// antes las sumaba como líneas nuevas y la categoría salía dos veces.
    func copiar(de anterior: Int, loReal: Bool, ajuste: Double, redondear: Bool = false) async throws {
        try SoloLectura.comprobar()
        guard !aprobado else { return }
        let previas: [LineaPresupuesto]?
        if loReal {
            previas = nil
        } else if let p = presupuesto(de: anterior) {
            let suyas = try await repo.lineas(de: p.id)
            previas = p.estado == .aprobado ? suyas : (p.aprobadoLineas ?? suyas)
        } else {
            previas = []
        }
        let nuevas = CalculadoraPresupuesto.copiar(desdePresupuesto: previas, movimientosDelAnio: movimientos,
                                                   anio: anterior, ajuste: ajuste, redondear: redondear)
        let p = try await asegurar()
        var libres = lineas
        var pisadas: [LineaPresupuesto] = []
        var creadas: [String] = []
        func misma(_ a: LineaPresupuesto, _ b: LineaPresupuesto) -> Bool {
            a.tipo == b.tipo && Catalogos.categoriaGuardable(a.categoria) == Catalogos.categoriaGuardable(b.categoria)
        }
        for var l in nuevas {
            // Primero la del mismo fondo; si no, la de la misma categoría, que
            // conserva el fondo que se le eligió a mano.
            if let i = libres.firstIndex(where: { misma($0, l) && $0.fondo == l.fondo })
                ?? libres.firstIndex(where: { misma($0, l) }) {
                let vieja = libres.remove(at: i)
                l.id = vieja.id
                l.orden = vieja.orden
                l.fondo = l.fondo ?? vieja.fondo
                pisadas.append(vieja)
            } else {
                l.orden = lineas.count + creadas.count
                creadas.append(l.id)
            }
            try await repo.guardar(l, en: p.id)
        }
        let fuente = loReal ? L.t("Copiado de lo real de \(String(anterior))", "Copied from \(String(anterior)) actuals")
                            : L.t("Copiado de lo presupuestado en \(String(anterior))", "Copied from the \(String(anterior)) budget")
        let pct = ajuste == 0 ? "" : ", \(ajuste > 0 ? "+" : "")\(Int(ajuste))" + L.t(" %", "%")
        copiaHecha = CopiaDeshacible(anio: anio, descripcion: fuente + pct + ".", pisadas: pisadas, creadas: creadas)
        await cargar()
    }

    /// **Deshacer la copia**: quita lo que creó y devuelve lo que pisó como
    /// estaba. Con `id`, solo si sigue siendo esa copia (el ⌘Z del Mac puede
    /// llegar tarde, cuando ya hubo otra o se aprobó).
    func deshacerCopia(_ id: UUID? = nil) async throws {
        guard let c = copiaDeshacible, id == nil || c.id == id, let p = presupuesto, !aprobado else { return }
        try SoloLectura.comprobar()
        copiaHecha = nil
        for l in c.creadas { try await repo.eliminar(linea: l) }
        for l in c.pisadas { try await repo.guardar(l, en: p.id) }
        await cargar()
    }

    /// Al cerrar el editor la copia ya no se deshace: el aviso no volvería
    /// a salir y no se sabría qué deshace.
    func olvidarCopia() { copiaHecha = nil }

    /// Guarda una línea (se guarda sola, como borrador: P3 nota 1).
    ///
    /// **Aprobado no se edita** (P4): si llega una escritura con el
    /// presupuesto ya aprobado —el editor del iPad se quedaba abierto tras
    /// aprobar, o el guardado de 700 ms de un campo llega tarde—, no hace nada.
    /// Cambiarlo pide reabrirlo, que queda en el Registro.
    func guardar(_ l: LineaPresupuesto) async throws {
        try SoloLectura.comprobar()
        guard !aprobado else { return }
        let p = try await asegurar()
        try await repo.guardar(l, en: p.id)
        await cargar()
    }

    func eliminar(_ l: LineaPresupuesto) async throws {
        try SoloLectura.comprobar()
        guard !aprobado else { return }
        try await repo.eliminar(linea: l.id)
        await cargar()
    }

    /// Las categorías que aún no tienen línea, para añadirlas.
    func sinLinea(_ tipo: TipoMovimiento) -> [String] {
        let tienen = Set(lineas.filter { $0.tipoMovimiento == tipo }.map { Catalogos.categoriaGuardable($0.categoria) })
        return Catalogos.clavesDeCategoria(tipo).filter { !tienen.contains(Catalogos.categoriaGuardable($0)) }
    }

    // MARK: Aprobar y reabrir (P4)

    func aprobar(acta: String?, fecha: Date, quien: String) async throws {
        try SoloLectura.comprobar()
        guard var p = presupuesto else { return }
        p.estado = .aprobado
        p.aprobadoEn = Fechas.claveDia(fecha)
        p.acta = acta
        p.aprobadoPor = quien.isEmpty ? nil : quien
        p.aprobadoLineas = lineas
        try await repo.guardar(p)
        copiaHecha = nil
        await cargar()
    }

    /// Reabrir: vuelve a borrador hasta que se apruebe otra vez, y queda en el
    /// Registro. La copia aprobada se queda para comparar.
    func reabrir() async throws {
        try SoloLectura.comprobar()
        guard var p = presupuesto else { return }
        p.estado = .borrador
        try await repo.guardar(p)
        copiaHecha = nil
        await anotarSuceso(.presupuestoReabierto, ["anio": String(p.anio), "aprobadoEn": p.aprobadoEn ?? ""])
        await cargar()
    }
}
