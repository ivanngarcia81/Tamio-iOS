import Foundation

/// Un tipo de reporte de la lista.
struct ReporteTipo: Identifiable, Hashable {
    let id: String
    let titulo: String
    let subtitulo: String
}

/// Un periodo contable elegible en el filtro. **La clave manda y la etiqueta
/// solo se lee**: comparar por el texto escrito rompía en inglés, y además el
/// menú y las filas de la tabla tenían que coincidir carácter a carácter.
struct PeriodoContable: Identifiable, Hashable {
    /// `"2026-08"`, la misma clave que `depositos_bancarios.periodo`.
    let clave: String
    var id: String { clave }
    var etiqueta: String { Fechas.periodoLegible(clave) }
}

/// Una fila del resumen mensual (tabla).
struct FilaMensual: Identifiable {
    /// `"2026-08"`. El id es la clave, no el mes escrito.
    let clave: String
    var id: String { clave }
    var mes: String { Fechas.periodoLegible(clave) }
    let ingresos: Centavos
    let gastos: Centavos
    var balance: Centavos { ingresos - gastos }
    /// Variación del balance contra el mes anterior. `nil` cuando no hay mes
    /// anterior con el que comparar, que no es lo mismo que un 0%.
    let delta: Double?
}

/// Los datos del reporte "Estado financiero" de un periodo.
///
/// **Todo lo que es una suma es una propiedad calculada.** Los totales venían
/// escritos en el repositorio —48.320,00, 21.145,50 y seis meses literales—
/// mientras Ingresos, Depósitos e Inicio contaban los mismos movimientos por
/// su cuenta: la misma pregunta tenía dos respuestas y la que se imprime y se
/// firma era la inventada.
struct EstadoFinanciero {
    let periodo: PeriodoContable

    let ingresosMes: Centavos
    let gastosMes: Centavos
    var balanceNeto: Centavos { ingresosMes - gastosMes }

    let deltaIngresos: Double?
    let deltaGastos: Double?
    let deltaBalance: Double?
    /// Balance del mes anterior y cómo se llama. `nil` si no hay mes anterior.
    let mesAnterior: Centavos?
    let mesAnteriorNombre: String?

    /// **Saldo de tesorería al cierre del periodo anterior**: el saldo de
    /// apertura de Ajustes más todo lo aprobado antes de este mes. Es lo que
    /// convierte el reporte en una ecuación contable en vez de en el resultado
    /// suelto de un mes, y es el único sitio donde el saldo de apertura entra
    /// en una cifra. Misma definición que `saldoAnteriorDe` en la app web.
    let saldoAnterior: Centavos
    var saldoFinal: Centavos { saldoAnterior + ingresosMes - gastosMes }

    /// Los últimos meses del balance, para la mini gráfica.
    let saldoSerie: [MesAporte]

    /// Ingresos por categoría (la dona).
    let composicion: [CategoriaMonto]
    /// Gastos por categoría. **Sustituye a "gasto contra presupuesto"**, que
    /// enseñaba cuatro porcentajes fijos bajo un rótulo que en Tamio no existe:
    /// no hay tabla, ni columna, ni pantalla donde se capture un presupuesto,
    /// ni en iOS ni en la app web.
    let gastosPorCategoria: [CategoriaMonto]
    var gastoTotal: Centavos { gastosMes }

    /// Los depósitos bancarios del periodo. **No entran en el saldo**: son
    /// traspasos de caja a banco, no ingresos, y pueden superar lo ingresado
    /// en el mes porque arrastran efectivo de meses anteriores.
    let depositos: [DepositoBancario]
    var depositosTotal: Centavos { depositos.reduce(0) { $0 + $1.monto } }

    /// Cuántos movimientos del periodo esperan visto bueno y por eso **no**
    /// están en estas cifras. Un reporte que se firma tiene que decir qué dejó
    /// fuera; si no, la diferencia con la pantalla de Ingresos parece un error.
    let pendientes: Int

    let mensual: [FilaMensual]

    /// Etiqueta corta del centro de la dona ("agosto" · "August").
    var composicionMesCorto: String {
        guard let d = Fechas.fechaDePeriodo(periodo.clave) else { return periodo.etiqueta }
        return L.mesSuelto(d)
    }
}

/// Los datos del "Reporte anual": los doce meses en una hoja.
///
/// Es el SEGUNDO documento del dominio, y el único que faltaba: en la app web
/// hay exactamente dos PDF de Reportes, el mensual y este. Los otros tres que
/// la lista prometía —ingresos por categoría, depósitos del periodo— son
/// secciones del mensual, y ya viven dentro de él.
struct ReporteAnual {
    /// `"2026"`.
    let anio: String
    /// Solo los meses con movimientos. Un año que empezó en marzo no llena
    /// nueve filas de ceros.
    let meses: [FilaMensual]

    var totalIngresos: Centavos { meses.reduce(0) { $0 + $1.ingresos } }
    var totalGastos: Centavos { meses.reduce(0) { $0 + $1.gastos } }
    var balance: Centavos { totalIngresos - totalGastos }

    let ingresosPorCategoria: [CategoriaMonto]
    /// **Aquí el porcentaje va contra el total de GASTOS**, no contra el
    /// ingreso como en el mensual. No es un descuido: en el anual la pregunta
    /// es en qué se repartió el gasto del año, y esa es la regla de la app web.
    let gastosPorCategoria: [CategoriaMonto]

    /// Todo lo depositado en el año. Igual que en el mensual: no es un ingreso
    /// y no entra en el balance.
    let depositosTotal: Centavos

    /// Movimientos del año que esperan visto bueno y no cuentan.
    let pendientes: Int
}

// MARK: - Exportar a QuickBooks (Q1–Q5)

/// Qué cosa de Tamio se mapea a QuickBooks.
enum TipoMapeoQB: String, CaseIterable {
    case categoria, metodo, fondo
}

/// **A qué cuenta (o Class) de QuickBooks va una cosa de Tamio** (Q2). `origen`
/// es la clave de la categoría (como `transactions.categoria`), la del método
/// (`Catalogos.MetodoClave`, u «otro»), o el uid del fondo ("" el General).
/// `cuenta` vacía = sin asignar: el renglón va a «Uncategorized».
struct MapeoQB: Identifiable, Equatable {
    let tipo: TipoMapeoQB
    let origen: String
    var cuenta: String
    /// La puso Tamio y nadie la cambió (Q2: «Sugerida» / «Cambiada»).
    var sugerida: Bool

    var id: String { "\(tipo.rawValue):\(origen)" }

    /// El `uid` del servidor ES la cosa (`quickbooks_mapeo_uid_es_la_cosa`):
    /// una fila por categoría, método o fondo, y la cola nunca se atasca.
    static func uid(tipo: TipoMapeoQB, origen: String, iglesia: String) -> String {
        "\(iglesia):\(tipo.rawValue):\(origen)"
    }
}

/// Resumen mensual (decisión 2.a) o un asiento por movimiento.
enum FormaExportacion: String, CaseIterable, Identifiable {
    case resumen, detalle
    var id: String { rawValue }
    var etiqueta: String {
        self == .resumen ? L.t("Resumen mensual", "Monthly summary") : L.t("Detalle", "Detail")
    }
}

/// **Un archivo que se mandó a QuickBooks** (Q3). Con él se sabe qué meses ya
/// se exportaron y qué cambió después.
struct ExportacionContable: Identifiable, Equatable {
    let id: String
    /// `"YYYY-MM-DD"`: el primer y el último día.
    let desde: String
    let hasta: String
    let forma: FormaExportacion
    let movimientos: Int
    let asientos: Int
    var archivo: String?
    var creadaPor: String?
    var creadaPorId: String?
    /// ISO 8601; lo pone el servidor.
    var creadaEn: String?
    /// «Ya se corrigió en QuickBooks»: los cambios anteriores dejan de avisar.
    var cambiosVistosEn: String?
}
