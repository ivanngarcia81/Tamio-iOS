import Foundation
import GRDB

protocol ReportesRepository {
    func tipos() -> [ReporteTipo]
    /// Periodos con movimientos, del más reciente al más antiguo.
    func periodos() async -> [PeriodoContable]
    /// Categorías de ingreso presentes en los datos, para filtrar.
    func categorias() async -> [String]
    /// Estado financiero de un periodo, opcionalmente acotado a una categoría
    /// de ingreso. `categoria == nil` significa "todas". `nil` si no hay nada
    /// que reportar todavía.
    func estadoFinanciero(periodo: String, categoria: String?) async -> EstadoFinanciero?
    /// Años con movimientos, del más reciente al más antiguo.
    func anios() async -> [String]
    /// El reporte anual de un año.
    func anual(anio: String) async -> ReporteAnual?
}

/// **El reporte no es un dato: es una consulta.**
///
/// Lee los mismos movimientos que enseña Ingresos/Gastos, los mismos depósitos
/// que enseña Depósitos y el saldo de apertura que se teclea en Ajustes.
/// Sustituye a `MockReportesRepository`, que llevaba el estado financiero
/// entero escrito a mano —48.320,00 de ingresos, 21.145,50 de gastos, seis
/// meses de tabla y cuatro porcentajes de presupuesto— y era la única pantalla
/// de Tesorería que no tocaba un movimiento real. La cifra que se imprime,
/// se firma y se manda al pastor era la única que nadie había calculado.
struct ReportesCalculados: ReportesRepository {
    private let movimientos = repositorioMovimientos()
    private let depositos = repositorioDepositos()

    func tipos() -> [ReporteTipo] {
        [
            ReporteTipo(id: "estado", titulo: L.t("Estado financiero", "Financial statement"),
                        subtitulo: L.t("Ingresos, gastos y saldo", "Income, expenses & balance")),
            ReporteTipo(id: "anual", titulo: L.t("Reporte anual", "Annual report"),
                        subtitulo: L.t("Los doce meses en una hoja", "All twelve months on one page")),
        ]
    }

    func periodos() async -> [PeriodoContable] {
        let claves = Set(await aprobados().map { Fechas.clavePeriodo($0.fecha) })
        return claves.sorted(by: >).map(PeriodoContable.init)
    }

    func categorias() async -> [String] {
        let ingresos = await aprobados().filter(\.esIngreso)
        return CalculadoraReportes.porCategoria(ingresos, agrupar: false).map(\.nombre)
    }

    func estadoFinanciero(periodo: String, categoria: String?) async -> EstadoFinanciero? {
        async let movs = aprobados()
        async let pend = pendientes()
        async let deps = depositosBancarios()
        return CalculadoraReportes.estado(
            periodo: periodo,
            categoria: categoria,
            movimientos: await movs,
            pendientes: await pend,
            depositos: await deps,
            saldoApertura: ConfiguracionIglesiaViewModel.compartido.config.saldoInicial
        )
    }

    func anios() async -> [String] {
        let claves = Set(await aprobados().map { Fechas.claveAnio($0.fecha) })
        return claves.sorted(by: >)
    }

    func anual(anio: String) async -> ReporteAnual? {
        async let movs = aprobados()
        async let pend = pendientes()
        async let deps = depositosBancarios()
        return CalculadoraReportes.anual(anio: anio, movimientos: await movs,
                                         pendientes: await pend, depositos: await deps)
    }

    // MARK: - Origen

    /// **Solo lo aprobado cuenta.** Es la regla de la app web, que filtra por
    /// `estado = 'aprobado'` en todas sus agregaciones, y la que ya declara el
    /// propio modelo: un movimiento que espera visto bueno todavía no es un
    /// hecho contable. Los devueltos no llegan siquiera: la lista los excluye.
    private func aprobados() async -> [Movimiento] {
        await todos().filter { $0.estadoRevision == .aprobado }
    }

    private func pendientes() async -> [Movimiento] {
        await todos().filter(\.marcadoPendiente)
    }

    private func todos() async -> [Movimiento] {
        async let ingresos = try? movimientos.lista(tipo: .ingreso)
        async let gastos = try? movimientos.lista(tipo: .gasto)
        return ((await ingresos) ?? []) + ((await gastos) ?? [])
    }

    /// Los depósitos ya registrados. Solo un corte depositado tiene fila en
    /// `depositos_bancarios`: mientras el dinero no ha ido al banco no hay
    /// depósito que reportar, únicamente un corte armado.
    private func depositosBancarios() async -> [DepositoBancario] {
        let cortes = (try? await depositos.cortes(estado: .depositado)) ?? []
        return cortes.compactMap(\.deposito)
    }
}

/// La aritmética del estado financiero, aparte del repositorio para que se
/// pueda leer entera de una vez. Igual que `CalculadoraRevisiones`: entra lo
/// que ya existe, sale lo que la pantalla enseña, y nada se guarda.
enum CalculadoraReportes {

    /// Cuántos meses enseña la mini gráfica y la tabla mensual.
    static let mesesDeHistoria = 6

    static func estado(periodo: String,
                       categoria: String?,
                       movimientos: [Movimiento],
                       pendientes: [Movimiento],
                       depositos: [DepositoBancario],
                       saldoApertura: Centavos) -> EstadoFinanciero? {
        let porMes = Dictionary(grouping: movimientos) { Fechas.clavePeriodo($0.fecha) }
        guard !porMes.isEmpty else { return nil }
        // Un periodo que no existe en los datos cae al más reciente: es lo que
        // pasa al arrancar con un filtro guardado de un mes que se quedó vacío.
        let clave = porMes[periodo] != nil ? periodo : (porMes.keys.max() ?? periodo)
        let delMes = porMes[clave] ?? []

        // La tabla mensual y la serie salen de TODOS los meses, no solo del
        // elegido: son el contexto contra el que se lee el mes.
        let filas = mensual(porMes)
        guard let i = filas.firstIndex(where: { $0.clave == clave }) else { return nil }
        let fila = filas[i]
        let previa = i > 0 ? filas[i - 1] : nil

        // El filtro de categoría acota los INGRESOS. Los gastos no se tocan:
        // las categorías del menú son de ingreso, y recortar el gasto por una
        // de ellas daría un balance que no significa nada.
        var ingresos = delMes.filter(\.esIngreso)
        if let categoria {
            ingresos = ingresos.filter { nombreCategoria($0) == categoria }
        }
        let ingresosMes = suma(ingresos)
        let gastosMes = fila.gastos
        let balance = ingresosMes - gastosMes

        return EstadoFinanciero(
            periodo: PeriodoContable(clave: clave),
            ingresosMes: ingresosMes,
            gastosMes: gastosMes,
            deltaIngresos: variacion(de: previa?.ingresos, a: ingresosMes),
            deltaGastos: variacion(de: previa?.gastos, a: gastosMes),
            deltaBalance: variacion(de: previa?.balance, a: balance),
            mesAnterior: previa?.balance,
            mesAnteriorNombre: previa?.mes,
            saldoAnterior: saldoAnterior(hasta: clave, movimientos: movimientos,
                                         apertura: saldoApertura),
            saldoSerie: serie(filas, hasta: i),
            composicion: porCategoria(ingresos),
            gastosPorCategoria: porCategoria(delMes.filter { !$0.esIngreso }),
            depositos: depositos.filter { $0.periodo == clave }
                .sorted { $0.fecha < $1.fecha },
            pendientes: pendientes.filter { Fechas.clavePeriodo($0.fecha) == clave }.count,
            mensual: Array(filas.suffix(mesesDeHistoria))
        )
    }

    /// **El saldo de tesorería al cierre del mes anterior**: lo que la iglesia
    /// ya tenía antes del primer movimiento registrado (Ajustes → Iglesia) más
    /// todo lo aprobado con fecha anterior a este periodo. Cubre los dos casos,
    /// la iglesia que arrancó en Tamio desde cero y la que llegó con dinero ya
    /// en caja. Es la misma definición que `saldoAnteriorDe` en la app web.
    static func saldoAnterior(hasta clave: String,
                              movimientos: [Movimiento],
                              apertura: Centavos) -> Centavos {
        let anteriores = movimientos.filter { Fechas.clavePeriodo($0.fecha) < clave }
        let ingresos = suma(anteriores.filter(\.esIngreso))
        let gastos = suma(anteriores.filter { !$0.esIngreso })
        return apertura + ingresos - gastos
    }

    /// Un resumen por mes, del más antiguo al más reciente. Solo meses con
    /// movimientos: un mes vacío en medio de la tabla no informa de nada y en
    /// una iglesia que empezó en marzo llenaría el reporte de ceros.
    static func mensual(_ porMes: [String: [Movimiento]]) -> [FilaMensual] {
        var previo: Centavos?
        return porMes.keys.sorted().map { clave in
            let movs = porMes[clave] ?? []
            let ingresos = suma(movs.filter(\.esIngreso))
            let gastos = suma(movs.filter { !$0.esIngreso })
            let balance = ingresos - gastos
            let fila = FilaMensual(clave: clave, ingresos: ingresos, gastos: gastos,
                                   delta: variacion(de: previo, a: balance))
            previo = balance
            return fila
        }
    }

    /// La serie de la mini gráfica: los meses que preceden al elegido, sin
    /// pasarse de él. Antes se copiaba siempre la misma lista de la semilla,
    /// así que cambiar de mes movía los KPI y dejaba la gráfica en agosto.
    ///
    /// **Seis meses SEGUIDOS, con 0 en los que no tuvieron movimientos.** Antes
    /// salían solo los meses con datos y sin año, así que la Iglesia de prueba
    /// enseñaba «Mar Nov Ene Sep Oct» —de 2024 a 2026— y parecía un orden roto.
    private static func serie(_ filas: [FilaMensual], hasta i: Int) -> [MesAporte] {
        let clave = filas[i].clave
        guard let fin = Fechas.fechaDePeriodo(clave) else {
            return [MesAporte(mes: clave, monto: filas[i].balance)]
        }
        let balances = Dictionary(uniqueKeysWithValues: filas.map { ($0.clave, $0.balance) })
        return (0..<mesesDeHistoria).reversed().compactMap { atras in
            guard let fecha = Calendar.current.date(byAdding: .month, value: -atras, to: fin)
            else { return nil }
            return MesAporte(mes: L.mesCorto(fecha),
                             monto: balances[Fechas.clavePeriodo(fecha)] ?? 0)
        }
    }

    /// Agrupa por CLAVE de categoría y no por la etiqueta escrita: "Ofrenda
    /// misionera" y "Ofrenda del miércoles" son las dos ofrendas, y la dona no
    /// tiene por qué partirlas. La que la iglesia se inventó conserva su
    /// nombre. Con `agrupar`, a partir del cuarto se acumulan en "Otras" para
    /// que la suma de la dona siga siendo el total del periodo.
    static func porCategoria(_ movs: [Movimiento], agrupar: Bool = true) -> [CategoriaMonto] {
        let ordenadas = Dictionary(grouping: movs, by: nombreCategoria)
            .map { CategoriaMonto(nombre: $0.key, monto: suma($0.value)) }
            .sorted { $0.monto > $1.monto }
        guard agrupar, ordenadas.count > Paleta.donut.count else { return ordenadas }
        let visibles = ordenadas.prefix(Paleta.donut.count - 1)
        let resto = ordenadas.dropFirst(Paleta.donut.count - 1).reduce(0) { $0 + $1.monto }
        return visibles + [CategoriaMonto(nombre: L.t("Otras", "Other"), monto: resto)]
    }

    /// El nombre con el que se agrupa: la etiqueta de su clave, o lo escrito
    /// si no se parece a nada del catálogo.
    static func nombreCategoria(_ m: Movimiento) -> String {
        m.claveCategoria.map(Catalogos.etiqueta(de:)) ?? m.categoria
    }

    private static func suma(_ movs: [Movimiento]) -> Centavos {
        movs.reduce(0) { $0 + $1.monto }
    }

    /// El reporte anual. Reusa `mensual` —la tabla de meses es la misma
    /// consulta acotada al año— y agrupa las categorías del año entero.
    static func anual(anio: String,
                      movimientos: [Movimiento],
                      pendientes: [Movimiento],
                      depositos: [DepositoBancario]) -> ReporteAnual? {
        let delAnio = movimientos.filter { Fechas.claveAnio($0.fecha) == anio }
        guard !delAnio.isEmpty else { return nil }
        let porMes = Dictionary(grouping: delAnio) { Fechas.clavePeriodo($0.fecha) }
        return ReporteAnual(
            anio: anio,
            meses: mensual(porMes),
            // Sin agrupar en "Otras": el anual es una tabla, no una dona, y
            // esconder categorías del año en una fila de resto es justo lo que
            // un reporte anual no debe hacer.
            ingresosPorCategoria: porCategoria(delAnio.filter(\.esIngreso), agrupar: false),
            gastosPorCategoria: porCategoria(delAnio.filter { !$0.esIngreso }, agrupar: false),
            depositosTotal: depositos.filter { $0.periodo.hasPrefix(anio) }
                .reduce(0) { $0 + $1.monto },
            pendientes: pendientes.filter { Fechas.claveAnio($0.fecha) == anio }.count
        )
    }

    /// `nil` si no hay periodo anterior o fue cero: eso no es un +100%, es que
    /// no hay con qué comparar.
    private static func variacion(de anterior: Centavos?, a actual: Centavos) -> Double? {
        guard let anterior, anterior > 0 else { return nil }
        return Double(actual - anterior) / Double(anterior)
    }
}

/// El repositorio que usa la pantalla. **También en modo revisión se calcula**:
/// los datos de ejemplo son movimientos y cortes de verdad, así que el reporte
/// sale de ellos igual que en producción. Es lo mismo que ya se hizo con la
/// bandeja "Por revisar".
func repositorioReportes() -> ReportesRepository { ReportesCalculados() }

// MARK: - Exportar a QuickBooks

/// El mapeo tal como vive en SQLite (`v36_quickbooks`). El `id` es el `uid`
/// del servidor (`MapeoQB.uid`): una fila por categoría, método o fondo.
struct MapeoQBFila: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "quickbooksMapeo"

    var id: String
    var tipo: String
    var origen: String
    var cuenta: String
    var sugerida: Bool
    var actualizadoEn: String?
    var borrado: Bool

    var mapeo: MapeoQB? {
        TipoMapeoQB(rawValue: tipo).map { MapeoQB(tipo: $0, origen: origen, cuenta: cuenta, sugerida: sugerida) }
    }
}

/// Una exportación. Espejo de `public.exportaciones_contables`.
struct ExportacionContableFila: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "exportacionContable"

    var id: String
    var desde: String
    var hasta: String
    var forma: String
    var movimientos: Int
    var asientos: Int
    var archivo: String?
    var creadaPor: String?
    var creadaPorId: String?
    var creadaEn: String?
    var cambiosVistosEn: String?
    var actualizadoEn: String?
    var borrado: Bool

    init(_ e: ExportacionContable, actualizadoEn: String? = nil, borrado: Bool = false) {
        id = e.id; desde = e.desde; hasta = e.hasta; forma = e.forma.rawValue
        movimientos = e.movimientos; asientos = e.asientos; archivo = e.archivo
        creadaPor = e.creadaPor; creadaPorId = e.creadaPorId; creadaEn = e.creadaEn
        cambiosVistosEn = e.cambiosVistosEn
        self.actualizadoEn = actualizadoEn
        self.borrado = borrado
    }

    var exportacion: ExportacionContable {
        ExportacionContable(id: id, desde: desde, hasta: hasta, forma: FormaExportacion(rawValue: forma) ?? .resumen,
                            movimientos: movimientos, asientos: asientos, archivo: archivo,
                            creadaPor: creadaPor, creadaPorId: creadaPorId, creadaEn: creadaEn,
                            cambiosVistosEn: cambiosVistosEn)
    }
}

/// Frontera de datos del mapeo y de lo exportado.
protocol QuickBooksRepository {
    func mapeo() async throws -> [MapeoQB]
    func guardar(_ m: [MapeoQB]) async throws
    func exportaciones() async throws -> [ExportacionContable]
    func guardar(_ e: ExportacionContable) async throws
    /// **Lo que cambió después de exportar** (Q3): los eventos del historial
    /// de los movimientos de `[desde, hasta)` posteriores a `despuesDe` (ISO).
    func cambiosDespues(desde: Date, hasta: Date, despuesDe: String) async -> [CambioDespues]
}

/// Un cambio a un movimiento de un mes que ya se exportó.
struct CambioDespues: Identifiable, Equatable {
    let id: String
    let folio: String
    let tipo: TipoMovimiento
    let categoria: String
    let evento: EventoMovimiento
}

/// Guarda en el aparato y encola, como los fondos.
struct OfflineQuickBooksRepository: QuickBooksRepository {
    private var cola: DatabaseQueue { BaseLocal.compartida.cola }

    func mapeo() async throws -> [MapeoQB] {
        try await cola.read { db in
            try MapeoQBFila.filter(Column("borrado") == false).fetchAll(db).compactMap(\.mapeo)
        }
    }

    func guardar(_ lista: [MapeoQB]) async throws {
        let iglesia = churchIdActivo
        try await cola.write { db in
            for m in lista {
                let id = MapeoQB.uid(tipo: m.tipo, origen: m.origen, iglesia: iglesia)
                let previa = try MapeoQBFila.fetchOne(db, key: id)
                try MapeoQBFila(id: id, tipo: m.tipo.rawValue, origen: m.origen, cuenta: m.cuenta,
                                sugerida: m.sugerida, actualizadoEn: previa?.actualizadoEn, borrado: false).save(db)
                try OfflineMovimientosRepository.encolarOtra(db, entidad: "mapeoQB", id: id,
                                                             operacion: previa == nil ? .crear : .actualizar)
            }
        }
    }

    func exportaciones() async throws -> [ExportacionContable] {
        try await cola.read { db in
            try ExportacionContableFila.filter(Column("borrado") == false)
                .order(Column("desde").desc).fetchAll(db).map(\.exportacion)
        }
    }

    func cambiosDespues(desde: Date, hasta: Date, despuesDe: String) async -> [CambioDespues] {
        // Las ediciones, bajas y vistos buenos: lo que mueve cifras ya subidas.
        let acciones = ["editado", "eliminado", "aprobado", "devuelto", "restaurado"]
        return (try? await cola.read { db in
            let filas = try Row.fetchAll(db, sql: """
                select h.id, h.accion, h.cambios, h.quien, h.cuando, m.folio, m.tipo, m.categoria
                from movimientoHistorial h join movimiento m on m.id = h.movimientoId
                where m.fecha >= ? and m.fecha < ? and h.cuando > ?
                  and h.accion in (\(acciones.map { _ in "?" }.joined(separator: ",")))
                order by h.cuando desc
                """, arguments: StatementArguments([desde.timeIntervalSince1970, hasta.timeIntervalSince1970,
                                                    despuesDe] as [DatabaseValueConvertible] + acciones))
            return filas.map { r in
                CambioDespues(id: r["id"], folio: r["folio"],
                              tipo: (r["tipo"] as String) == "ingreso" ? .ingreso : .gasto, categoria: r["categoria"],
                              evento: EventoMovimiento(accion: r["accion"],
                                                       cambios: EventoMovimiento.cambios(deJSON: r["cambios"]),
                                                       quien: r["quien"], cuando: EventoMovimiento.fecha(r["cuando"])))
            }
        }) ?? []
    }

    func guardar(_ e: ExportacionContable) async throws {
        try await cola.write { db in
            let vivo = try ExportacionContableFila.fetchOne(db, key: e.id)
            var fila = ExportacionContableFila(e, actualizadoEn: vivo?.actualizadoEn)
            // Quién y cuándo los pone el servidor y no cambian.
            fila.creadaPorId = vivo?.creadaPorId ?? fila.creadaPorId
            fila.creadaEn = vivo?.creadaEn ?? fila.creadaEn
            try fila.save(db)
            try OfflineMovimientosRepository.encolarOtra(db, entidad: "exportacionContable", id: e.id,
                                                         operacion: vivo == nil ? .crear : .actualizar)
        }
    }
}

/// En la maqueta, en memoria y sin mapeo: así se ve la primera vez (Q5).
struct MockQuickBooksRepository: QuickBooksRepository {
    private static var filas: [String: MapeoQB] = [:]
    private static var hechas: [ExportacionContable] = []

    func mapeo() async throws -> [MapeoQB] { Array(Self.filas.values) }
    func guardar(_ lista: [MapeoQB]) async throws { for m in lista { Self.filas[m.id] = m } }
    func exportaciones() async throws -> [ExportacionContable] { Self.hechas.sorted { $0.desde > $1.desde } }
    func guardar(_ e: ExportacionContable) async throws {
        Self.hechas.removeAll { $0.id == e.id }
        Self.hechas.append(e)
    }
    func cambiosDespues(desde: Date, hasta: Date, despuesDe: String) async -> [CambioDespues] { [] }
}

func repositorioQuickBooks() -> QuickBooksRepository {
    ModoRevision.sinLogin ? MockQuickBooksRepository() : OfflineQuickBooksRepository()
}

// MARK: - Presupuesto

/// El presupuesto de un año en SQLite (`v37_presupuesto`). El `id` es el `uid`
/// del servidor (`Presupuesto.uid`): uno por año.
struct PresupuestoFila: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "presupuesto"

    var id: String
    var anio: Int
    var estado: String
    var aprobadoEn: String?
    var acta: String?
    var aprobadoPor: String?
    var notas: String?
    /// JSON de `[LineaPresupuesto]`.
    var aprobadoLineas: String?
    var actualizadoEn: String?
    var borrado: Bool

    init(_ p: Presupuesto, actualizadoEn: String? = nil, borrado: Bool = false) {
        id = p.id; anio = p.anio; estado = p.estado.rawValue; aprobadoEn = p.aprobadoEn
        acta = p.acta; aprobadoPor = p.aprobadoPor; notas = p.notas
        aprobadoLineas = p.aprobadoLineas.flatMap { try? String(data: JSONEncoder().encode($0), encoding: .utf8) }
        self.actualizadoEn = actualizadoEn
        self.borrado = borrado
    }

    var presupuesto: Presupuesto {
        Presupuesto(id: id, anio: anio, estado: EstadoPresupuesto(rawValue: estado) ?? .borrador,
                    aprobadoEn: aprobadoEn, acta: acta, aprobadoPor: aprobadoPor, notas: notas,
                    aprobadoLineas: aprobadoLineas.flatMap { try? JSONDecoder().decode([LineaPresupuesto].self, from: Data($0.utf8)) })
    }
}

/// Una línea. `meses` en JSON.
struct PresupuestoLineaFila: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "presupuestoLinea"

    var id: String
    var presupuestoId: String
    var tipo: String
    var categoria: String
    var fondo: String?
    var montoAnual: Int
    var meses: String?
    var orden: Int
    var actualizadoEn: String?
    var borrado: Bool

    init(_ l: LineaPresupuesto, presupuestoId: String, actualizadoEn: String? = nil, borrado: Bool = false) {
        id = l.id; self.presupuestoId = presupuestoId; tipo = l.tipo; categoria = l.categoria
        fondo = l.fondo; montoAnual = l.montoAnual; orden = l.orden
        meses = l.meses.flatMap { try? String(data: JSONEncoder().encode($0), encoding: .utf8) }
        self.actualizadoEn = actualizadoEn
        self.borrado = borrado
    }

    var linea: LineaPresupuesto {
        var l = LineaPresupuesto(id: id, tipo: tipo == "ingreso" ? .ingreso : .gasto, categoria: categoria,
                                 fondo: fondo, montoAnual: montoAnual, orden: orden)
        l.meses = meses.flatMap { try? JSONDecoder().decode([Centavos].self, from: Data($0.utf8)) }
        return l
    }
}

/// «Enterado» en un aviso de presupuesto: `id` = `church:YYYY-MM:categoria`.
struct PresupuestoAvisoFila: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "presupuestoAviso"
    var id: String
    var mes: String
    var categoria: String
    var actualizadoEn: String?
    var borrado: Bool
}

protocol PresupuestoRepository {
    func presupuestos() async throws -> [Presupuesto]
    func lineas(de presupuesto: String) async throws -> [LineaPresupuesto]
    func guardar(_ p: Presupuesto) async throws
    func guardar(_ l: LineaPresupuesto, en presupuesto: String) async throws
    func eliminar(linea id: String) async throws
    /// Los avisos ya vistos, como `"YYYY-MM|categoria"`.
    func avisosVistos() async -> Set<String>
    func marcarVisto(mes: String, categoria: String) async throws
}

struct OfflinePresupuestoRepository: PresupuestoRepository {
    private var cola: DatabaseQueue { BaseLocal.compartida.cola }

    func presupuestos() async throws -> [Presupuesto] {
        try await cola.read { db in
            try PresupuestoFila.filter(Column("borrado") == false).order(Column("anio").desc).fetchAll(db).map(\.presupuesto)
        }
    }

    func lineas(de presupuesto: String) async throws -> [LineaPresupuesto] {
        try await cola.read { db in
            try PresupuestoLineaFila.filter(Column("presupuestoId") == presupuesto && Column("borrado") == false)
                .order(Column("orden")).fetchAll(db).map(\.linea)
        }
    }

    func guardar(_ p: Presupuesto) async throws {
        try await cola.write { db in
            let vivo = try PresupuestoFila.fetchOne(db, key: p.id)
            try PresupuestoFila(p, actualizadoEn: vivo?.actualizadoEn).save(db)
            try OfflineMovimientosRepository.encolarOtra(db, entidad: "presupuesto", id: p.id,
                                                         operacion: vivo == nil ? .crear : .actualizar)
        }
        // **Aprobar, reabrir o empezar el año sube en el momento**, con las
        // líneas que esperaban en la cola. En el iPhone y el iPad la cola solo
        // sale al arrancar o al volver al frente: el 1-nov, aprobado desde la
        // pantalla contra la Iglesia de prueba, seguía sin llegar al servidor
        // un minuto después, y la secretaria no lo veía en Reportes. Como la
        // segunda firma del corte (`DepositosViewModel.subirYa`). Las líneas
        // no lo hacen: se guardan solas al teclear.
        Task { await MotorSincronizacion.compartido.sincronizar() }
    }

    func guardar(_ l: LineaPresupuesto, en presupuesto: String) async throws {
        try await cola.write { db in
            let vivo = try PresupuestoLineaFila.fetchOne(db, key: l.id)
            try PresupuestoLineaFila(l, presupuestoId: presupuesto, actualizadoEn: vivo?.actualizadoEn).save(db)
            try OfflineMovimientosRepository.encolarOtra(db, entidad: "presupuestoLinea", id: l.id,
                                                         operacion: vivo == nil ? .crear : .actualizar)
        }
    }

    func eliminar(linea id: String) async throws {
        try await cola.write { db in
            try db.execute(sql: "update presupuestoLinea set borrado = 1 where id = ?", arguments: [id])
            try OfflineMovimientosRepository.encolarOtra(db, entidad: "presupuestoLinea", id: id, operacion: .eliminar)
        }
    }

    func avisosVistos() async -> Set<String> {
        (try? await cola.read { db in
            Set(try PresupuestoAvisoFila.filter(Column("borrado") == false).fetchAll(db).map { "\($0.mes)|\($0.categoria)" })
        }) ?? []
    }

    func marcarVisto(mes: String, categoria: String) async throws {
        let id = "\(churchIdActivo):\(mes):\(categoria)"
        try await cola.write { db in
            let vivo = try PresupuestoAvisoFila.fetchOne(db, key: id)
            try PresupuestoAvisoFila(id: id, mes: mes, categoria: categoria,
                                     actualizadoEn: vivo?.actualizadoEn, borrado: false).save(db)
            try OfflineMovimientosRepository.encolarOtra(db, entidad: "presupuestoAviso", id: id,
                                                         operacion: vivo == nil ? .crear : .actualizar)
        }
    }
}

/// En la maqueta, en memoria y sin presupuesto: así se ve el año vacío (P5).
///
/// Con `-modoRevision.presupuesto anterior` arranca con el del año pasado
/// aprobado (para «Copiar de…»), y con `aprobado` también con el de este año,
/// sacado de lo real de la maqueta y con un gasto que se pasa. Es lo que
/// necesitan el tesorero y la secretaría para ver algo: ninguno de los dos
/// puede aprobar.
struct MockPresupuestoRepository: PresupuestoRepository {
    private static var hechos: [String: Presupuesto] = semilla.hechos
    private static var renglones: [String: (String, LineaPresupuesto)] = semilla.renglones

    private static let semilla: (hechos: [String: Presupuesto], renglones: [String: (String, LineaPresupuesto)]) = {
        let pedido = UserDefaults.standard.string(forKey: "modoRevision.presupuesto") ?? ""
        guard pedido == "anterior" || pedido == "aprobado" else { return ([:], [:]) }
        let cal = Calendar.current
        let anio = cal.component(.year, from: Date())
        // Lo real de este año por categoría, de la semilla de movimientos.
        var real: [String: (TipoMovimiento, Centavos)] = [:]
        for m in MockMovimientosRepository.todos where cal.component(.year, from: m.fecha) == anio {
            let cat = Catalogos.categoriaGuardable(m.categoria)
            real["\(m.tipo)|\(cat)", default: (m.tipo, 0)].1 += m.monto
        }
        let ordenadas = real.sorted { $0.key < $1.key }
        var hechos: [String: Presupuesto] = [:]
        var renglones: [String: (String, LineaPresupuesto)] = [:]
        func armar(_ a: Int, factor: Double, pasado: Bool) {
            let id = Presupuesto.uid(anio: a, iglesia: churchIdActivo)
            var lineas: [LineaPresupuesto] = []
            var gastoPasado = false
            for (n, (clave, v)) in ordenadas.enumerated() {
                let cat = String(clave.split(separator: "|", maxSplits: 1)[1])
                // El primer gasto se queda corto a propósito: que haya un «se pasó».
                let corto = pasado && v.0 == .gasto && !gastoPasado
                if corto { gastoPasado = true }
                let anual = Centavos(Double(v.1) * (corto ? 0.6 : factor) / 100) * 100
                lineas.append(LineaPresupuesto(tipo: v.0, categoria: cat, montoAnual: max(anual, 10_000), orden: n))
            }
            for l in lineas { renglones[l.id] = (id, l) }
            hechos[id] = Presupuesto(id: id, anio: a, estado: .aprobado, aprobadoEn: "\(a)-01-15",
                                     acta: nil, aprobadoPor: "Iván García", notas: nil, aprobadoLineas: lineas)
        }
        armar(anio - 1, factor: 1.1, pasado: false)
        if pedido == "aprobado" { armar(anio, factor: 1.4, pasado: true) }
        return (hechos, renglones)
    }()
    private static var vistos: Set<String> = []

    func presupuestos() async throws -> [Presupuesto] { Self.hechos.values.sorted { $0.anio > $1.anio } }
    func lineas(de presupuesto: String) async throws -> [LineaPresupuesto] {
        Self.renglones.values.filter { $0.0 == presupuesto }.map(\.1).sorted { $0.orden < $1.orden }
    }
    func guardar(_ p: Presupuesto) async throws { Self.hechos[p.id] = p }
    func guardar(_ l: LineaPresupuesto, en presupuesto: String) async throws { Self.renglones[l.id] = (presupuesto, l) }
    func eliminar(linea id: String) async throws { Self.renglones[id] = nil }
    func avisosVistos() async -> Set<String> { Self.vistos }
    func marcarVisto(mes: String, categoria: String) async throws { Self.vistos.insert("\(mes)|\(categoria)") }
}

func repositorioPresupuesto() -> PresupuestoRepository {
    ModoRevision.sinLogin ? MockPresupuestoRepository() : OfflinePresupuestoRepository()
}
