import XCTest
@testable import Tamio

/// **El analizador de «Importar movimientos (CSV)…»** (paso 3 de
/// `docs/PLAN-IMPORTAR-MOVIMIENTOS.md`). Archivos como los que de verdad
/// traen las iglesias: la libreta en español con Entradas y Salidas, el Excel
/// de EE. UU. con fechas mes/día y gastos en negativo, y uno con columna Tipo.
/// Pasan por `CSVLector.mapeoSugerido` y `aplicar`, como en la pantalla.
final class ImportarMovimientosTests: XCTestCase {

    private func doc(_ encabezados: [String], _ filas: [[String]]) -> CSVLector.Documento {
        let crudo = CSVLector.Documento(encabezados: encabezados, filas: filas)
        let campos = ImportadorMovimientos.campos
        return CSVLector.aplicar(CSVLector.mapeoSugerido(crudo, campos: campos), a: crudo, campos: campos)
    }

    private func analizar(_ d: CSVLector.Documento, existentes: [Movimiento] = [],
                          aportantes: [Aportante] = [], orden: OrdenDeFecha? = nil,
                          tipo: TipoMovimiento? = nil,
                          equivalencias: [String: String] = [:]) -> ImportadorMovimientos.Analisis {
        ImportadorMovimientos.analizar(d, existentes: existentes, aportantes: aportantes,
                                       orden: orden, tipoPorOmision: tipo,
                                       equivalencias: equivalencias, autor: "Prueba")
    }

    private func dia(_ y: Int, _ m: Int, _ d: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: y, month: m, day: d))!
    }

    private func maria() -> Aportante {
        Aportante(id: "a1", nombre: "María Hernández", estado: .activo, rol: "diezmo",
                  miembroDesde: "2018", telefono: "", correo: "", nacimiento: "",
                  direccion: "", estadoCivil: "", idFiscal: "", congregaDesde: "2016",
                  frecuencia: .mensual, aportes: [], familia: [])
    }

    // MARK: - Las tres formas

    /// La libreta: Entradas y Salidas, importes a la española, día/mes (el 13
    /// lo deja claro), la fila de totales vacía en medio.
    func testLibretaConEntradasYSalidas() throws {
        let d = doc(["Fecha", "Concepto", "Entradas", "Salidas", "Categoría"], [
            ["13/01/2025", "Ofrenda del domingo", "1.234,50", "", "Ofrenda"],
            ["04/02/2025", "Recibo de luz", "", "850,00", "Luz"],
            ["", "", "", "", ""],
            ["05/02/2025", "Renta del local", "0", "5.000,00", "Renta"],
        ])
        let a = analizar(d)
        XCTAssertEqual(a.ordenDeFecha, .diaMes)
        XCTAssertFalse(a.fechaAmbigua)
        XCTAssertEqual(a.nuevos, 3, "### errores: \(a.errores.map { "\($0.linea) \($0.destino)" })")
        let ofrenda = try XCTUnwrap(a.ingresos.first)
        XCTAssertEqual(ofrenda.monto, 123_450)
        XCTAssertEqual(ofrenda.categoria, "ofrenda")
        XCTAssertEqual(ofrenda.fecha, dia(2025, 1, 13))
        XCTAssertEqual(a.gastos.count, 2)
        XCTAssertEqual(a.gastos.first { $0.categoria == "renta" }?.monto, 500_000,
                       "### un 0 en Entradas no es «entrada y salida a la vez»")
        // 04/02 es 4 de febrero, no 2 de abril: el 13 de la primera fila manda.
        XCTAssertEqual(a.gastos.first { $0.categoria == "Luz" }?.fecha, dia(2025, 2, 4))
        XCTAssertEqual(a.categoriasNuevas.map(\.nombre), ["Luz"])
        XCTAssertEqual(a.categoriasNuevas.first?.tipo, .gasto)
    }

    /// El Excel de EE. UU.: mes/día, año de dos cifras, gastos en negativo
    /// con el símbolo delante y entre paréntesis.
    func testExcelDeEstadosUnidos() throws {
        let d = doc(["Date", "Description", "Amount", "Category"], [
            ["3/14/25", "Sunday offering", "$1,234.50", "Offering"],
            ["3/4/25", "Electric bill", "-$45.00", "Utilities"],
            ["3/5/25", "Rent", "(500.00)", "Rent"],
        ])
        let a = analizar(d)
        XCTAssertEqual(a.ordenDeFecha, .mesDia)
        XCTAssertEqual(a.nuevos, 3, "### errores: \(a.errores.map { "\($0.linea) \($0.destino)" })")
        XCTAssertEqual(a.ingresos.first?.fecha, dia(2025, 3, 14))
        XCTAssertEqual(a.ingresos.first?.monto, 123_450)
        let luz = try XCTUnwrap(a.gastos.first { $0.categoria == "utilidades" })
        XCTAssertEqual(luz.monto, 4_500)
        XCTAssertEqual(luz.fecha, dia(2025, 3, 4), "### 3/4/25 en un archivo mes/día es 4 de marzo de 2025")
        XCTAssertEqual(a.gastos.first { $0.categoria == "renta" }?.monto, 50_000,
                       "### (500.00) es un gasto, no un ingreso")
    }

    func testColumnaTipo() {
        let d = doc(["Fecha", "Tipo", "Importe", "Categoría"], [
            ["2025-03-01", "Income", "100", "Misiones"],
            ["2025-03-02", "Gasto", "40", "Misiones"],
            ["2025-03-03", "Transferencia", "10", "Otro"],
        ])
        let a = analizar(d)
        XCTAssertEqual(a.ingresos.count, 1)
        XCTAssertEqual(a.gastos.count, 1)
        XCTAssertEqual(a.errores.count, 1, "### «Transferencia» no dice si es ingreso o gasto")
    }

    // MARK: - Lo que no dice el tipo

    /// Sin tipo ni signo: la categoría lo dice si solo es de uno; si es de los
    /// dos («Misiones»), hace falta `tipoPorOmision`.
    func testElTipoPorLaCategoriaOPorOmision() {
        let d = doc(["Fecha", "Importe", "Categoría"], [
            ["2025-03-01", "100", "Renta"],
            ["2025-03-02", "50", "Diezmo"],
            ["2025-03-03", "70", "Misiones"],
        ])
        let sin = analizar(d)
        XCTAssertEqual(sin.gastos.map(\.categoria), ["renta"])
        XCTAssertEqual(sin.ingresos.map(\.categoria), ["diezmo"])
        XCTAssertEqual(sin.errores.count, 1)
        let con = analizar(d, tipo: .gasto)
        XCTAssertEqual(con.errores.count, 0)
        XCTAssertEqual(con.gastos.count, 2)
    }

    // MARK: - Fechas

    func testFechasAmbiguasSePreguntan() {
        let d = doc(["Fecha", "Importe", "Tipo"], [
            ["03/04/2025", "10", "gasto"],
            ["05/06/2025", "20", "gasto"],
        ])
        let a = analizar(d)
        XCTAssertTrue(a.fechaAmbigua, "### ninguna fila dice el orden: hay que preguntarlo")
        let mesDia = analizar(d, orden: .mesDia)
        XCTAssertFalse(mesDia.fechaAmbigua)
        XCTAssertEqual(mesDia.gastos.first?.fecha, dia(2025, 3, 4))
        XCTAssertEqual(analizar(d, orden: .diaMes).gastos.first?.fecha, dia(2025, 4, 3))
    }

    func testFechasQueNoExisten() {
        XCTAssertNil(LectorDeFechas.dia("31/02/2025", orden: .diaMes))
        XCTAssertNil(LectorDeFechas.dia("2025-13-01", orden: .diaMes))
        XCTAssertEqual(LectorDeFechas.dia("2025-03-04T10:00:00Z", orden: .mesDia), dia(2025, 3, 4),
                       "### con el año delante el orden del archivo no cuenta")
        XCTAssertEqual(LectorDeFechas.dia("4.3.2025", orden: .diaMes), dia(2025, 3, 4))
        XCTAssertEqual(LectorDeFechas.dia("4/3/98", orden: .diaMes), dia(1998, 3, 4))
    }

    // MARK: - Importes

    func testImportesConSigno() {
        let casos: [(String, Centavos, Bool)] = [
            ("500", 50_000, false), ("-500", 50_000, true), ("-$1,234.50", 123_450, true),
            ("$-12.00", 1_200, true), ("(500.00)", 50_000, true), ("500-", 50_000, true),
            ("1.234,56 MXN", 123_456, false), ("-1.234,56", 123_456, true),
        ]
        for (texto, centavos, negativo) in casos {
            let r = ImportadorMovimientos.importeConSigno(texto)
            XCTAssertEqual(r?.centavos, centavos, "### «\(texto)»")
            XCTAssertEqual(r?.negativo, negativo, "### «\(texto)»")
        }
        XCTAssertNil(ImportadorMovimientos.importeConSigno("12-50"))
        XCTAssertNil(ImportadorMovimientos.importeConSigno("--5"))
        XCTAssertNil(ImportadorMovimientos.importeConSigno("doce"))
    }

    func testFilasQueNoSeEntienden() {
        let d = doc(["Fecha", "Entradas", "Salidas"], [
            ["2025-03-01", "10", "20"],
            ["2025-03-02", "abc", ""],
            ["", "10", ""],
            ["2025-03-04", "0", "0"],
        ])
        let a = analizar(d)
        XCTAssertEqual(a.nuevos, 0)
        XCTAssertEqual(a.errores.map(\.linea), [2, 3, 4, 5])
    }

    func testSinColumnaDeImporte() {
        let d = doc(["Fecha", "Concepto"], [["2025-03-01", "Algo"]])
        XCTAssertEqual(analizar(d).columnasFaltantes, ["monto"])
    }

    // MARK: - Duplicados, categorías y personas

    /// Importar el mismo archivo dos veces no duplica nada; y dos filas
    /// idénticas en el mismo archivo entran una vez.
    func testElMismoArchivoDosVeces() {
        let d = doc(["Fecha", "Concepto", "Importe", "Categoría", "Tipo"], [
            ["2025-03-01", "Luz", "850", "Utilidades", "gasto"],
            ["2025-03-01", "Luz", "850", "Utilidades", "gasto"],
            ["2025-03-02", "Ofrenda", "100", "Ofrenda", "ingreso"],
        ])
        let primera = analizar(d)
        XCTAssertEqual(primera.nuevos, 2)
        XCTAssertEqual(primera.duplicados, 1)
        let segunda = analizar(d, existentes: primera.aImportar)
        XCTAssertEqual(segunda.nuevos, 0, "### reimportar el mismo archivo duplicaría dinero")
        XCTAssertEqual(segunda.duplicados, 3)
    }

    func testEquivalenciaDeCategoria() {
        let d = doc(["Fecha", "Importe", "Categoría", "Tipo"], [
            ["2025-03-01", "850", "Luz", "gasto"],
            ["2025-03-02", "300", "Agua", "gasto"],
        ])
        let a = analizar(d, equivalencias: [CSVLector.normalizar("Luz"): "Utilidades"])
        XCTAssertEqual(a.gastos.first { $0.monto == 85_000 }?.categoria, "utilidades")
        XCTAssertEqual(a.categoriasNuevas.map(\.nombre), ["Agua"])
    }

    /// Deshacer resta de la apertura lo que la importación le sumó, y nada si
    /// no la tocó. Sobre la cifra de HOY: si alguien la cambió a mano después
    /// de importar, ese cambio se queda (31-oct).
    @MainActor
    func testDeshacerDevuelveLaApertura() {
        var imp = ImportacionFila(id: "i1", archivo: "a.csv", movimientos: 5, creadaPor: nil,
                                  creadaPorId: nil, creadaEn: "", deshechaEn: nil,
                                  actualizadoEn: nil, borrado: false)
        XCTAssertNil(Importaciones.aperturaAlDeshacer(imp, apertura: 5_250_00))
        imp.ajusteApertura = 250_00
        XCTAssertEqual(Importaciones.aperturaAlDeshacer(imp, apertura: 5_250_00), 5_000_00)
        XCTAssertEqual(Importaciones.aperturaAlDeshacer(imp, apertura: 6_250_00), 6_000_00,
                       "### lo cambiado a mano después de importar se respeta")
        imp.ajusteApertura = -970_00
        XCTAssertEqual(Importaciones.aperturaAlDeshacer(imp, apertura: 4_030_00), 5_000_00)
    }

    /// Las categorías nuevas, de la más usada a la menos, y las empatadas por
    /// nombre. Sin desempate el orden lo ponía el diccionario y la lista del
    /// Mac saltaba al cambiar el orden de las fechas (visto el 31-oct).
    func testLasCategoriasNuevasNoCambianDeOrden() {
        let nombres = ["Kermés", "Luz", "Proyecto techo", "Agua", "Gas", "Viajes", "Bodas", "Sonido"]
        let d = doc(["Fecha", "Importe", "Categoría", "Tipo"],
                    nombres.enumerated().map { ["2025-03-\(10 + $0.offset)", "100", $0.element, "gasto"] }
                    + [["2025-03-30", "100", "Sonido", "gasto"]])
        let esperado = ["Sonido", "Agua", "Bodas", "Gas", "Kermés", "Luz", "Proyecto techo", "Viajes"]
        for _ in 0..<20 {
            XCTAssertEqual(analizar(d).categoriasNuevas.map(\.nombre), esperado)
        }
    }

    /// El ingreso de alguien de la iglesia se liga a su ficha y cuenta para su
    /// constancia; el de alguien de fuera se queda con el nombre suelto. En un
    /// gasto, la persona es a quién se pagó.
    func testPersonas() throws {
        let d = doc(["Fecha", "Importe", "Tipo", "Nombre", "Categoría"], [
            ["2025-03-01", "100", "ingreso", "maría hernández", "Diezmo"],
            ["2025-03-02", "50", "ingreso", "Un visitante", "Ofrenda"],
            ["2025-03-03", "900", "gasto", "CFE", "Utilidades"],
        ])
        let a = analizar(d, aportantes: [maria()])
        let deMaria = try XCTUnwrap(a.ingresos.first { $0.monto == 10_000 })
        XCTAssertEqual(deMaria.memberUid, "a1")
        XCTAssertTrue(deMaria.darConstanciaAnual)
        let visita = try XCTUnwrap(a.ingresos.first { $0.monto == 5_000 })
        XCTAssertNil(visita.memberUid)
        XCTAssertEqual(visita.aportanteNombre, "Un visitante")
        XCTAssertFalse(visita.darConstanciaAnual)
        XCTAssertEqual(a.gastos.first?.pagadoA, "CFE")
    }

    /// Lo importado entra aprobado, sin depositar NO (lo reclama un corte
    /// depositado) y sin folio: el folio lo da el servidor al subir.
    func testComoNaceUnMovimientoImportado() throws {
        let d = doc(["Fecha", "Importe", "Tipo"], [["2025-03-01", "100", "ingreso"]])
        let m = try XCTUnwrap(analizar(d).aImportar.first)
        XCTAssertEqual(m.estadoRevision, .aprobado)
        XCTAssertFalse(m.sinDepositar)
        XCTAssertEqual(m.folio, "")
        XCTAssertEqual(m.registradoPor, "Prueba")
        XCTAssertNil(m.importacion, "### la marca la pone quien importa, con el id de la importación")
    }

    /// El archivo de demo de Iván (27-oct) traía «bank transfer» y entró tal
    /// cual, en minúsculas, junto a los «Transfer» de lo capturado a mano. Lo
    /// que es solo la forma del dinero entra con la etiqueta del catálogo; lo
    /// que trae un dato de más («Transferencia SPEI») se queda como venía.
    func testElMetodoEntraConLaEtiquetaDelCatalogo() {
        let filas = ["bank transfer", "Wire transfer", "transferencia bancaria", "cash", "EFECTIVO",
                     "card", "check", "Check #1042", "cheque 1042", "Direct debit",
                     "Transferencia SPEI", "Tarjeta de débito", "PayPal", ""]
        let d = doc(["Fecha", "Importe", "Tipo", "Método"],
                    filas.enumerated().map { ["2025-03-\(String(format: "%02d", $0.offset + 1))", "10", "gasto", $0.element] })
        let metodos = analizar(d).aImportar.sorted { $0.fecha < $1.fecha }.map(\.metodo)
        let transferencia = L.t("Transferencia", "Transfer"), efectivo = L.t("Efectivo", "Cash")
        XCTAssertEqual(metodos, [
            transferencia, transferencia, transferencia, efectivo, efectivo,
            L.t("Tarjeta", "Card"), L.t("Cheque", "Check"),
            L.t("Cheque 1042", "Check 1042"), L.t("Cheque 1042", "Check 1042"),
            L.t("Domiciliado", "Direct debit"),
            "Transferencia SPEI", "Tarjeta de débito", "PayPal", "",
        ])
    }

    // MARK: - Los aportes, con el mismo lector

    /// El de aportes leía «03/04/2025» siempre como 3 de abril. Con un 13 en
    /// el segundo puesto en otra fila, el archivo es mes/día.
    func testLosAportesTambienLeenMesDia() throws {
        let d = CSVLector.Documento(encabezados: ["fecha", "monto", "aportante_nombre", "concepto"],
                                    filas: [["03/04/2025", "100", "María Hernández", "Diezmo"],
                                            ["03/13/2025", "100", "María Hernández", "Diezmo"]])
        let a = try ImportadorAportes.analizar(d, existentes: [maria()])
        XCTAssertEqual(a.filas.first?.aporte?.fecha, dia(2025, 3, 4))
    }
    // MARK: - Por revisar (paso 5)

    private func gasto(_ id: String, _ monto: Centavos, dia d: Int, importacion: String?) -> Movimiento {
        Movimiento(id: id, tipo: .gasto, categoria: "musicos", persona: nil, folio: id, metodo: "",
                   monto: monto, hora: "", fecha: dia(2025, 3, d), registradoPor: "Prueba",
                   miembro: nil, categoriaCompleta: "musicos", nota: "Músicos", sinDepositar: false,
                   comprobante: nil, auditoria: [], importacion: importacion)
    }

    /// Un gasto importado de $1,000 o más no pide recibo; el mismo capturado
    /// a mano, sí (lo de siempre no cambia).
    func testPorRevisarNoPideReciboALoImportado() {
        let r = CalculadoraRevisiones.calcular(
            movimientos: [gasto("imp", 150_000, dia: 1, importacion: "i1"),
                          gasto("mano", 150_000, dia: 20, importacion: nil)],
            archivados: [], cortesSinFirma: [])
        let sinRecibo = r.filter { $0.tipo == .sinComprobante }
        XCTAssertEqual(sinRecibo.count, 1, "### \(sinRecibo.map(\.id))")
    }

    /// Los músicos, $200 cada domingo: dentro de la misma importación no son
    /// duplicados probables. Capturados a mano, o uno importado y otro a mano,
    /// sí lo siguen siendo.
    func testPorRevisarNoVeDuplicadosDentroDeUnaImportacion() {
        let importados = CalculadoraRevisiones.calcular(
            movimientos: [gasto("a", 20_000, dia: 2, importacion: "i1"),
                          gasto("b", 20_000, dia: 9, importacion: "i1")],
            archivados: [], cortesSinFirma: [])
        XCTAssertTrue(importados.filter { $0.tipo == .duplicado }.isEmpty)

        let aMano = CalculadoraRevisiones.calcular(
            movimientos: [gasto("a", 20_000, dia: 2, importacion: nil),
                          gasto("b", 20_000, dia: 9, importacion: nil)],
            archivados: [], cortesSinFirma: [])
        XCTAssertEqual(aMano.filter { $0.tipo == .duplicado }.count, 1)

        let mezcla = CalculadoraRevisiones.calcular(
            movimientos: [gasto("a", 20_000, dia: 2, importacion: "i1"),
                          gasto("b", 20_000, dia: 9, importacion: nil)],
            archivados: [], cortesSinFirma: [])
        XCTAssertEqual(mezcla.filter { $0.tipo == .duplicado }.count, 1,
                       "### lo capturado a mano encima de lo importado sí puede ser un duplicado")
    }

    // MARK: - La columna Fondo (F11)

    /// «Fund» se reconoce sola; el fondo que la iglesia ya tiene se usa, uno
    /// que se le parece se propone, uno nuevo se crea libre por omisión, y una
    /// fila sin fondo toma el de su categoría.
    func testLaColumnaFondo() throws {
        let d = doc(["Date", "Amount", "Category", "Fund"], [
            ["01/13/2025", "100", "Ofrenda", "Misiones"],
            ["01/14/2025", "200", "Ofrenda", "Misiones Mundiales"],
            ["01/15/2025", "300", "Ofrenda", "Youth Camp"],
            ["01/16/2025", "-40", "Renta", ""],
        ])
        let mis = Fondo(id: "mis", nombre: "Misiones", restringido: true)
        let tem = Fondo(id: "tem", nombre: "Construcción")
        let a = ImportadorMovimientos.analizar(d, existentes: [], aportantes: [], fondos: [mis, tem],
                                               fondoDeCategoria: { $0 == "renta" ? "tem" : nil }, autor: "Prueba")
        XCTAssertEqual(a.nuevos, 4, "### errores: \(a.errores.map { "\($0.linea) \($0.destino)" })")
        let porMonto = Dictionary(uniqueKeysWithValues: a.aImportar.map { ($0.monto, $0.fondo) })
        XCTAssertEqual(porMonto[100_00], "mis", "### el mismo nombre es el mismo fondo")
        XCTAssertEqual(porMonto[200_00], "mis", "### «Misiones Mundiales» se parece a Misiones: se propone usarlo")
        XCTAssertEqual(porMonto[300_00], "nuevo:youth_camp", "### uno que no existe queda marcado para crearse")
        XCTAssertEqual(porMonto[40_00], "tem", "### sin fondo en el archivo, el de su categoría")
        XCTAssertEqual(Set(a.fondosNuevos.map(\.nombre)), ["Misiones Mundiales", "Youth Camp"])
        XCTAssertEqual(a.fondosNuevos.first { $0.nombre == "Misiones Mundiales" }?.propuesto, "mis")

        let crear = ImportadorMovimientos.analizar(d, existentes: [], aportantes: [], fondos: [mis, tem],
                                                   decisionesFondo: ["misiones_mundiales": .crear(restringido: true)],
                                                   autor: "Prueba")
        XCTAssertEqual(crear.aImportar.first { $0.monto == 200_00 }?.fondo, "nuevo:misiones_mundiales",
                       "### elegir «Crear» gana a la propuesta")
    }
}
