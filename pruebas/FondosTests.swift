import XCTest
@testable import Tamio

/// **Los saldos de los fondos** (`CalculadoraFondos`, plan §1 de
/// `docs/PLAN-FONDOS-PRESUPUESTO-QUICKBOOKS.md`). Lo que no puede fallar: que
/// la suma de los fondos sea el saldo de la iglesia, pase lo que pase.
final class FondosTests: XCTestCase {

    private let cal = Calendar.current
    private func dia(_ y: Int, _ m: Int, _ d: Int) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: d))!
    }

    private func mov(_ tipo: TipoMovimiento, _ monto: Centavos, _ fecha: Date, fondo: String? = nil,
                     categoria: String = "otro", estado: EstadoRevision = .aprobado) -> Movimiento {
        var m = Movimiento(id: UUID().uuidString, tipo: tipo, categoria: categoria, persona: nil, folio: "1",
                           metodo: "Efectivo", monto: monto, hora: "10:00", fecha: fecha,
                           registradoPor: "Prueba", miembro: nil, categoriaCompleta: categoria, nota: nil,
                           sinDepositar: false, comprobante: nil, auditoria: [],
                           estadoRevision: estado)
        m.fondo = fondo
        return m
    }

    private let misiones = Fondo(id: "mis", nombre: "Misiones", restringido: true, saldoInicial: 1_250_00)
    private let templo = Fondo(id: "tem", nombre: "Construcción", saldoInicial: 8_000_00, orden: 1)

    /// La apertura del General es la de la iglesia menos las de los demás; los
    /// traspasos no cambian el total; la suma de los finales es apertura +
    /// ingresos − gastos aprobados. Lo pendiente no cuenta.
    func testLaSumaDeLosFondosEsElSaldoDeLaIglesia() {
        let movs = [
            mov(.ingreso, 5_000_00, dia(2026, 10, 4)),
            mov(.ingreso, 620_00, dia(2026, 10, 5), fondo: "mis"),
            mov(.gasto, 1_200_00, dia(2026, 10, 6)),
            mov(.gasto, 300_00, dia(2026, 10, 7), fondo: "tem"),
            mov(.gasto, 9_999_00, dia(2026, 10, 8), estado: .pendiente),
        ]
        let tras = [TraspasoFondo(fecha: dia(2026, 10, 9), de: nil, a: "tem", monto: 500_00)]
        let s = CalculadoraFondos.saldos(fondos: [templo, misiones], movimientos: movs, traspasos: tras,
                                         aperturaIglesia: 20_000_00, hasta: dia(2026, 11, 1))

        XCTAssertEqual(s.map(\.id), ["", "mis", "tem"], "### el General primero, luego por orden")
        XCTAssertEqual(s[0].anterior, 20_000_00 - 1_250_00 - 8_000_00)
        XCTAssertEqual(s[0].final, 10_750_00 + 5_000_00 - 1_200_00 - 500_00)
        XCTAssertEqual(s[1].final, 1_250_00 + 620_00)
        XCTAssertEqual(s[2].final, 8_000_00 - 300_00 + 500_00)
        XCTAssertEqual(s.reduce(0) { $0 + $1.final }, 20_000_00 + 5_620_00 - 1_500_00,
                       "### la suma de los fondos tiene que ser el saldo de tesorería")
    }

    /// En un periodo, lo de antes va a «anterior» y lo del periodo a sus
    /// columnas; las cuatro cifras cuadran.
    func testElPeriodoSeparaLoAnterior() {
        let movs = [mov(.ingreso, 100_00, dia(2026, 9, 20), fondo: "mis"),
                    mov(.gasto, 30_00, dia(2026, 10, 2), fondo: "mis")]
        let tras = [TraspasoFondo(fecha: dia(2026, 9, 25), de: "mis", a: nil, monto: 10_00),
                    TraspasoFondo(fecha: dia(2026, 10, 3), de: nil, a: "mis", monto: 40_00)]
        let s = CalculadoraFondos.saldos(fondos: [misiones], movimientos: movs, traspasos: tras,
                                         aperturaIglesia: 5_000_00, desde: dia(2026, 10, 1),
                                         hasta: dia(2026, 11, 1))
        let m = s[1]
        XCTAssertEqual(m.anterior, 1_250_00 + 100_00 - 10_00)
        XCTAssertEqual(m.entradas, 0)
        XCTAssertEqual(m.salidas, 30_00)
        XCTAssertEqual(m.traspasos, 40_00)
        XCTAssertEqual(m.final, m.anterior + m.entradas - m.salidas + m.traspasos)
    }

    /// Un movimiento con un fondo que el aparato aún no conoce (o que se borró)
    /// cuenta en el General: el total no se puede descuadrar.
    func testUnFondoDesconocidoCuentaEnElGeneral() {
        let s = CalculadoraFondos.saldos(fondos: [misiones],
                                         movimientos: [mov(.gasto, 50_00, dia(2026, 10, 1), fondo: "no-existe")],
                                         traspasos: [], aperturaIglesia: 2_000_00, hasta: dia(2026, 11, 1))
        XCTAssertEqual(s[0].salidas, 50_00)
        XCTAssertEqual(s.reduce(0) { $0 + $1.final }, 2_000_00 - 50_00)
    }

    /// Un restringido en negativo se marca; uno libre no.
    func testRestringidoEnNegativo() {
        let s = CalculadoraFondos.saldos(fondos: [misiones, templo],
                                         movimientos: [mov(.gasto, 1_300_00, dia(2026, 10, 1), fondo: "mis"),
                                                       mov(.gasto, 9_000_00, dia(2026, 10, 1), fondo: "tem")],
                                         traspasos: [], aperturaIglesia: 20_000_00, hasta: dia(2026, 11, 1))
        XCTAssertTrue(s[1].restringidoEnNegativo)
        XCTAssertFalse(s[2].restringidoEnNegativo, "### un fondo libre en negativo no avisa")
    }

    /// Decisión 1.g: el fondo de la categoría si está ligada a uno activo,
    /// ingreso o gasto, y la etiqueta en cualquier idioma vale lo que su clave.
    /// Ligada a uno archivado, o sin ligar: el General.
    func testElFondoPorOmisionSaleDeLaCategoria() {
        let lig = [FondoCategoria(categoria: "misiones", fondo: "mis"),
                   FondoCategoria(categoria: "renta", fondo: "tem")]
        var archivado = templo
        archivado.activo = false
        XCTAssertEqual(CalculadoraFondos.fondoPorOmision(categoria: "misiones", ligaduras: lig,
                                                         fondos: [misiones, templo]), "mis")
        XCTAssertEqual(CalculadoraFondos.fondoPorOmision(categoria: "Misiones", ligaduras: lig,
                                                         fondos: [misiones, templo]), "mis")
        XCTAssertNil(CalculadoraFondos.fondoPorOmision(categoria: "renta", ligaduras: lig,
                                                       fondos: [misiones, archivado]))
        XCTAssertNil(CalculadoraFondos.fondoPorOmision(categoria: "diezmo", ligaduras: lig,
                                                       fondos: [misiones, templo]))
    }

    /// La fila local guarda y devuelve el fondo del movimiento y del
    /// recurrente (antes de esto, `fondo` no existía y se perdía al guardar).
    func testLaFilaLocalGuardaElFondo() {
        let m = mov(.gasto, 10_00, dia(2026, 10, 1), fondo: "mis")
        XCTAssertEqual(MovimientoFila(m).movimiento.fondo, "mis")
        let r = MovimientoRecurrente(id: "r", tipo: .gasto, categoria: "renta", subcategoria: nil, nota: nil,
                                     monto: 100_00, metodo: "Cheque", pagadoA: nil, rfc: nil, dia: 1,
                                     mesInicio: "2026-10", ultimoMesGenerado: nil, activo: true, fondo: "tem")
        XCTAssertEqual(MovimientoRecurrenteFila(r).recurrente.fondo, "tem")
        XCTAssertEqual(MaterializadorRecurrentes.definicion(desde: m).fondo, "mis",
                       "### la regla recurrente nace con el fondo del movimiento")
    }

    /// F5: el cierre de cada mes es la apertura más lo de antes; los meses que
    /// aún no llegan van en nil, y un traspaso cambia el cierre del mes en que
    /// se hizo.
    func testLosCierresDeCadaMes() {
        let movs = [mov(.ingreso, 100_00, dia(2026, 1, 10), fondo: "mis"),
                    mov(.gasto, 30_00, dia(2026, 3, 5), fondo: "mis")]
        let tras = [TraspasoFondo(fecha: dia(2026, 2, 20), de: "mis", a: nil, monto: 20_00)]
        let c = CalculadoraFondos.cierresMensuales(fondo: "mis", anio: 2026, fondos: [misiones], movimientos: movs,
                                                   traspasos: tras, aperturaIglesia: 5_000_00,
                                                   hoy: dia(2026, 4, 15))
        XCTAssertEqual(c.count, 12)
        XCTAssertEqual(c[0], 1_250_00 + 100_00)
        XCTAssertEqual(c[1], 1_250_00 + 100_00 - 20_00)
        XCTAssertEqual(c[2], 1_250_00 + 100_00 - 20_00 - 30_00)
        XCTAssertEqual(c[3], c[2], "### abril, sin nada, cierra igual que marzo")
        XCTAssertNil(c[4], "### mayo aún no llega")
    }

    /// F5: la lista de un fondo trae sus movimientos aprobados y sus traspasos,
    /// con signo; un traspaso sale en los dos fondos, entrando en uno y saliendo
    /// del otro. Lo pendiente no sale.
    func testLosRenglonesDeUnFondo() {
        let movs = [mov(.ingreso, 640_00, dia(2026, 10, 12), fondo: "tem"),
                    mov(.gasto, 1_140_00, dia(2026, 10, 30), fondo: "tem"),
                    mov(.gasto, 99_00, dia(2026, 10, 20), fondo: "tem", estado: .pendiente),
                    mov(.ingreso, 5_00, dia(2026, 10, 1))]
        let tras = [TraspasoFondo(fecha: dia(2026, 10, 15), de: nil, a: "tem", monto: 500_00)]
        let r = CalculadoraFondos.renglones(fondo: "tem", fondos: [templo], movimientos: movs, traspasos: tras,
                                            desde: dia(2026, 10, 1), hasta: dia(2026, 11, 1))
        XCTAssertEqual(r.map(\.monto), [-1_140_00, 500_00, 640_00], "### lo más reciente primero, con su signo")
        let g = CalculadoraFondos.renglones(fondo: nil, fondos: [templo], movimientos: movs, traspasos: tras,
                                            desde: dia(2026, 10, 1), hasta: dia(2026, 11, 1))
        XCTAssertEqual(g.map(\.monto), [-500_00, 5_00], "### en el General, el traspaso sale")
    }

    /// F10: un aviso por restringido en negativo, no por gasto, con lo que le
    /// falta y el último gasto que lo tocó; un libre en negativo no avisa, y
    /// con un traspaso que lo devuelve a $0.00 el aviso se va.
    func testElAvisoDeFondoEnNegativo() {
        let g1 = mov(.gasto, 1_000_00, dia(2026, 10, 1), fondo: "mis")
        let g2 = mov(.gasto, 400_00, dia(2026, 10, 5), fondo: "mis")
        let libre = mov(.gasto, 9_000_00, dia(2026, 10, 5), fondo: "tem")
        let a = CalculadoraFondos.avisos(fondos: [misiones, templo], movimientos: [g1, g2, libre],
                                         traspasos: [], aperturaIglesia: 20_000_00)
        XCTAssertEqual(a.count, 1, "### uno por fondo restringido, ninguno por el libre")
        XCTAssertEqual(a.first?.tipo, .fondoNegativo)
        XCTAssertEqual(a.first?.faltante, 150_00)
        XCTAssertEqual(a.first?.movimientoId, g2.id, "### el último gasto que lo dejó así")
        let repuesto = CalculadoraFondos.avisos(fondos: [misiones, templo], movimientos: [g1, g2, libre],
                                                traspasos: [TraspasoFondo(fecha: dia(2026, 10, 6), de: nil, a: "mis", monto: 150_00)],
                                                aperturaIglesia: 20_000_00)
        XCTAssertTrue(repuesto.isEmpty, "### en $0.00 el aviso se va solo")
    }

    /// El `uid` de la ligadura es la categoría: una por categoría y por iglesia.
    func testLaLigaduraEsUnaPorCategoria() {
        XCTAssertEqual(FondoCategoria.id(categoria: "misiones", iglesia: "abc"), "abc:misiones")
    }
}

/// **El CSV para QuickBooks** (plan §2, Q1). Lo que el contador sube y no se
/// puede deshacer: cada asiento cuadra, nada se queda sin cuenta y ningún
/// asiento se parte entre dos archivos.
final class ExportarQuickBooksTests: XCTestCase {

    private let cal = Calendar.current
    private func dia(_ y: Int, _ m: Int, _ d: Int) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: d))!
    }

    private func mov(_ tipo: TipoMovimiento, _ monto: Centavos, _ fecha: Date, folio: String,
                     categoria: String, metodo: String = "Efectivo", fondo: String? = nil,
                     estado: EstadoRevision = .aprobado) -> Movimiento {
        var m = Movimiento(id: UUID().uuidString, tipo: tipo, categoria: categoria, persona: "María", folio: folio,
                           metodo: metodo, monto: monto, hora: "10:00", fecha: fecha,
                           registradoPor: "Prueba", miembro: nil, categoriaCompleta: categoria, nota: nil,
                           sinDepositar: false, comprobante: nil, auditoria: [], estadoRevision: estado)
        m.fondo = fondo
        return m
    }

    /// El mapeo de las sugerencias, menos «Eventos», que se deja sin cuenta.
    private func cuenta(_ t: TipoMapeoQB, _ o: String) -> String {
        o == "ingreso:eventos" ? "" : ExportadorQuickBooks.sugerencia(t, origen: o)
    }

    private func lineas(_ movs: [Movimiento], _ tras: [TraspasoFondo] = [], forma: FormaExportacion,
                        separar: Bool = true) -> [LineaQB] {
        ExportadorQuickBooks.lineas(movimientos: movs, traspasos: tras, forma: forma, cuenta: cuenta,
                                    clase: { $0 == "mis" ? "Missions Fund" : "General Fund" },
                                    nombreFondo: { $0 == "mis" ? "Misiones" : "Fondo general" },
                                    separarFondos: separar)
    }

    private func cuadra(_ l: [LineaQB]) -> Bool {
        Dictionary(grouping: l, by: \.asiento).values.allSatisfy { a in
            a.reduce(0) { $0 + $1.debito } == a.reduce(0) { $0 + $1.credito }
        }
    }

    private var octubre: [Movimiento] {
        [mov(.ingreso, 1_200_00, dia(2026, 10, 4), folio: "1043", categoria: "diezmo"),
         mov(.ingreso, 300_00, dia(2026, 10, 5), folio: "1044", categoria: "ofrenda", metodo: "Cheque 88"),
         mov(.ingreso, 620_00, dia(2026, 10, 6), folio: "1045", categoria: "misiones", fondo: "mis"),
         mov(.ingreso, 50_00, dia(2026, 10, 7), folio: "1046", categoria: "eventos"),
         mov(.gasto, 400_00, dia(2026, 10, 8), folio: "521", categoria: "renta", metodo: "Transferencia"),
         mov(.gasto, 99_00, dia(2026, 10, 9), folio: "522", categoria: "renta", estado: .pendiente)]
    }

    /// Resumen: un asiento por mes que cuadra, solo con lo aprobado, y los
    /// renglones suman por cuenta y Class.
    func testElResumenMensualCuadra() {
        let l = lineas(octubre, forma: .resumen)
        XCTAssertEqual(Set(l.map(\.asiento)), ["TAMIO-2026-10"])
        XCTAssertTrue(cuadra(l), "### débitos ≠ créditos")
        XCTAssertEqual(l.reduce(0) { $0 + $1.debito }, 1_200_00 + 300_00 + 620_00 + 50_00 + 400_00,
                       "### lo pendiente no va")
        XCTAssertEqual(l.first { $0.cuenta == "Tithes" }?.credito, 1_200_00)
        XCTAssertEqual(l.first { $0.cuenta == "Missions Income" }?.clase, "Missions Fund")
        XCTAssertEqual(l.first { $0.cuenta == ExportadorQuickBooks.sinCuentaIngreso }?.credito, 50_00,
                       "### sin cuenta va a Uncategorized Income")
        XCTAssertEqual(l.filter { $0.cuenta == "Undeposited Funds" && $0.clase == "General Fund" }
                        .reduce(0) { $0 + $1.debito }, 1_250_00, "### el efectivo del General, sumado")
    }

    /// Detalle: un asiento por movimiento con el tipo en el número, para que
    /// el ingreso 521 y el gasto 521 no se junten.
    func testElDetalleNumeraConElTipo() {
        let l = lineas(octubre + [mov(.ingreso, 10_00, dia(2026, 10, 10), folio: "521", categoria: "diezmo")],
                       forma: .detalle)
        XCTAssertTrue(cuadra(l))
        XCTAssertTrue(l.contains { $0.asiento == "TAMIO-I-521" })
        XCTAssertTrue(l.contains { $0.asiento == "TAMIO-G-521" })
        XCTAssertEqual(Dictionary(grouping: l, by: \.asiento)["TAMIO-G-521"]?.count, 2)
        XCTAssertFalse(l.contains { $0.descripcion.contains("María") }, "### sin nombres (decisión 2.b)")
    }

    /// Un traspaso entre fondos: la misma cuenta, de una Class a otra. Sin
    /// Class no sale, y ningún renglón lleva Class.
    func testElTraspasoYSinClass() {
        let t = TraspasoFondo(fecha: dia(2026, 10, 15), de: nil, a: "mis", monto: 500_00)
        let con = lineas([], [t], forma: .resumen)
        XCTAssertEqual(con.count, 4)
        XCTAssertTrue(cuadra(con))
        XCTAssertEqual(Set(con.map(\.cuenta)), ["Checking", ExportadorQuickBooks.cuentaTraspasos])
        XCTAssertEqual(con.first { $0.debito > 0 && $0.cuenta == "Checking" }?.clase, "Missions Fund")
        // Cada fondo cuadra solo: el banco y el patrimonio se mueven juntos
        // (sin la contrapartida, el sandbox daba General −$1,000 y Misiones
        // +$1,000 en el Balance Sheet por Class, 2-nov).
        for clase in Set(con.map(\.clase)) {
            XCTAssertTrue(cuadra(con.filter { $0.clase == clase }), "### la Class \(clase) no cuadra sola")
        }
        // En detalle lleva su propio asiento, y el número cabe en QuickBooks:
        // con 23 caracteres el sandbox lo rechazó (1-nov).
        let detalle = lineas(octubre, [t], forma: .detalle)
        let delTraspaso = detalle.filter { $0.asiento.hasPrefix("TAMIO-T-20261015-") }
        XCTAssertEqual(delTraspaso.count, 4)
        for clase in Set(delTraspaso.map(\.clase)) {
            XCTAssertTrue(cuadra(delTraspaso.filter { $0.clase == clase }), "### en detalle, la Class \(clase) no cuadra sola")
        }
        XCTAssertTrue(detalle.allSatisfy { $0.asiento.count <= ExportadorQuickBooks.largoNumero },
                      "### un número de asiento pasa de 21 caracteres")
        let sin = lineas(octubre, [t], forma: .resumen, separar: false)
        XCTAssertTrue(sin.allSatisfy { $0.clase.isEmpty })
        XCTAssertFalse(sin.contains { $0.descripcion.contains("Transfer") })
        XCTAssertFalse(sin.contains { $0.cuenta == ExportadorQuickBooks.cuentaTraspasos })
        XCTAssertTrue(cuadra(sin))
    }

    /// Más de 1,000 renglones: un archivo por mes, ninguno pasa del límite y
    /// ningún asiento queda en dos archivos.
    func testElCorteNoParteUnAsiento() {
        var movs: [Movimiento] = []
        for i in 0..<700 { movs.append(mov(.ingreso, 1_00, dia(2026, 9, 1 + i % 28), folio: "\(i)", categoria: "diezmo")) }
        for i in 0..<700 { movs.append(mov(.gasto, 1_00, dia(2026, 10, 1 + i % 28), folio: "\(i)", categoria: "renta")) }
        let a = ExportadorQuickBooks.archivos(lineas(movs, forma: .detalle), desde: "2026-09", hasta: "2026-10")
        XCTAssertTrue(a.allSatisfy { $0.lineas.count <= ExportadorQuickBooks.limite })
        XCTAssertEqual(a.reduce(0) { $0 + $1.lineas.count }, 2_800)
        var visto: [String: String] = [:]
        for f in a { for l in f.lineas {
            if let otro = visto[l.asiento] { XCTAssertEqual(otro, f.nombre, "### \(l.asiento) en dos archivos") }
            visto[l.asiento] = f.nombre
        } }
        XCTAssertEqual(ExportadorQuickBooks.archivos(lineas(octubre, forma: .resumen), desde: "2026-10",
                                                     hasta: "2026-10").map(\.nombre), ["tamio-quickbooks-2026-10.csv"])
    }

    /// El CSV: la cabecera de QuickBooks, fechas MM/dd/yyyy, cifras sin
    /// símbolo y comillas donde hay coma.
    func testElCSV() {
        let l = [LineaQB(asiento: "TAMIO-2026-10", fecha: dia(2026, 10, 31), cuenta: "Repairs, Maintenance",
                         debito: 1_234_56, credito: 0, descripcion: "Tamio", clase: "General Fund")]
        let csv = ExportadorQuickBooks.csv(l)
        XCTAssertTrue(csv.hasPrefix("Journal No.,Journal Date,Account Name,Debits,Credits,Description,Name,Class\r\n"))
        XCTAssertTrue(csv.contains("TAMIO-2026-10,10/31/2026,\"Repairs, Maintenance\",1234.56,,Tamio,,General Fund"))
    }
}

/// **El presupuesto contra lo real** (plan §3, P1 y P8).
final class PresupuestoTests: XCTestCase {

    private let cal = Calendar.current
    private func dia(_ y: Int, _ m: Int, _ d: Int) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: d))!
    }

    private func mov(_ tipo: TipoMovimiento, _ monto: Centavos, _ fecha: Date, categoria: String,
                     fondo: String? = nil, estado: EstadoRevision = .aprobado) -> Movimiento {
        var m = Movimiento(id: UUID().uuidString, tipo: tipo, categoria: categoria, persona: nil, folio: "1",
                           metodo: "Efectivo", monto: monto, hora: "10:00", fecha: fecha,
                           registradoPor: "Prueba", miembro: nil, categoriaCompleta: categoria, nota: nil,
                           sinDepositar: false, comprobante: nil, auditoria: [], estadoRevision: estado)
        m.fondo = fondo
        return m
    }

    /// Repartido igual, los centavos que sobran van a diciembre; a mano, los
    /// doce meses tal cual.
    func testElRepartoPorMes() {
        let l = LineaPresupuesto(tipo: .gasto, categoria: "renta", montoAnual: 1_000_00)
        XCTAssertEqual(l.mes(1), 83_33)
        XCTAssertEqual(l.mes(12), 1_000_00 - 83_33 * 11)
        XCTAssertEqual((1...12).reduce(0) { $0 + l.mes($1) }, 1_000_00)
        var a = l
        a.meses = [0, 0, 0, 0, 0, 1_000_00, 0, 0, 0, 0, 0, 0]
        XCTAssertEqual(a.mes(6), 1_000_00)
        XCTAssertFalse(a.mesesDescuadrados)
        a.meses?[0] = 1
        XCTAssertTrue(a.mesesDescuadrados)
    }

    /// Un mes: lo que se pasó en rojo y primero, lo naranja cuando pasó del 90 %
    /// y va por delante del mes, ingresos por encima en verde, lo pendiente
    /// fuera y lo gastado sin línea con «Sin presupuesto».
    func testElMesContraLoReal() {
        let lineas = [LineaPresupuesto(tipo: .gasto, categoria: "renta", montoAnual: 12_000_00),
                      LineaPresupuesto(tipo: .gasto, categoria: "mantenimiento", montoAnual: 4_800_00),
                      LineaPresupuesto(tipo: .gasto, categoria: "suministros", montoAnual: 1_200_00),
                      LineaPresupuesto(tipo: .ingreso, categoria: "diezmo", montoAnual: 60_000_00)]
        let movs = [mov(.gasto, 1_000_00, dia(2026, 10, 1), categoria: "renta"),
                    mov(.gasto, 486_19, dia(2026, 10, 5), categoria: "mantenimiento"),
                    mov(.gasto, 95_00, dia(2026, 10, 6), categoria: "suministros"),
                    mov(.gasto, 999_00, dia(2026, 10, 7), categoria: "renta", estado: .pendiente),
                    mov(.gasto, 50_00, dia(2026, 10, 8), categoria: "publicidad"),
                    mov(.ingreso, 6_000_00, dia(2026, 10, 9), categoria: "diezmo")]
        let r = CalculadoraPresupuesto.resumen(lineas: lineas, movimientos: movs, vista: .mes(10), anio: 2026,
                                               hoy: dia(2026, 10, 15))
        XCTAssertEqual(r.gastos.first?.categoria, "mantenimiento", "### lo que se pasó, primero")
        XCTAssertEqual(r.gastos.first?.estado, .sePaso)
        XCTAssertEqual(r.gastos.first?.diferencia, 400_00 - 486_19)
        XCTAssertEqual(r.filas.first { $0.categoria == "suministros" }?.estado, .cerca, "### 95 % a mitad de mes")
        XCTAssertEqual(r.filas.first { $0.categoria == "renta" }?.estado, .cerca,
                       "### pagada entera a mitad de mes: 100 %, por delante del mes")
        XCTAssertEqual(r.filas.first { $0.categoria == "renta" }?.real, 1_000_00, "### lo pendiente no cuenta")
        XCTAssertEqual(r.filas.first { $0.categoria == "publicidad" }?.estado, .sinPresupuesto)
        XCTAssertEqual(r.filas.first { $0.categoria == "diezmo" }?.estado, .porEncima)
        XCTAssertEqual(r.pendientes, 1)
        XCTAssertEqual(r.gastosReales, 1_000_00 + 486_19 + 95_00 + 50_00, "### lo sin línea suma al total")
        XCTAssertEqual(r.sePasaron, 1, "### el número rojo cuenta las que se pasaron, no las sin presupuesto")
    }

    /// Una línea con fondo se lleva lo de su fondo; la de la misma categoría
    /// sin fondo, el resto.
    func testLasLineasConFondo() {
        let lineas = [LineaPresupuesto(tipo: .gasto, categoria: "misiones", fondo: "mis", montoAnual: 1_200_00),
                      LineaPresupuesto(tipo: .gasto, categoria: "misiones", montoAnual: 600_00)]
        let movs = [mov(.gasto, 80_00, dia(2026, 3, 1), categoria: "misiones", fondo: "mis"),
                    mov(.gasto, 30_00, dia(2026, 3, 2), categoria: "misiones"),
                    mov(.gasto, 20_00, dia(2026, 3, 3), categoria: "misiones", fondo: "otro")]
        let r = CalculadoraPresupuesto.resumen(lineas: lineas, movimientos: movs, vista: .anio, anio: 2026,
                                               hoy: dia(2027, 1, 5))
        XCTAssertEqual(r.filas.first { $0.fondo == "mis" }?.real, 80_00)
        XCTAssertEqual(r.filas.first { $0.fondo == nil }?.real, 50_00)
    }

    /// Iván, 2-nov: con la categoría presupuestada SOLO para un fondo, lo gastado
    /// en ella sin fondo (de antes de crear los fondos) va a esa línea y no a
    /// «Sin presupuesto». Con dos líneas de fondo no hay a cuál: sigue aparte.
    func testLaUnicaLineaDeFondoSeLlevaLoSinFondo() {
        let movs = [mov(.gasto, 80_00, dia(2026, 3, 1), categoria: "misiones", fondo: "mis"),
                    mov(.gasto, 30_00, dia(2026, 3, 2), categoria: "misiones"),
                    mov(.gasto, 20_00, dia(2026, 3, 3), categoria: "misiones", fondo: "otro")]
        let una = CalculadoraPresupuesto.resumen(
            lineas: [LineaPresupuesto(tipo: .gasto, categoria: "misiones", fondo: "mis", montoAnual: 1_200_00)],
            movimientos: movs, vista: .anio, anio: 2026, hoy: dia(2027, 1, 5))
        XCTAssertEqual(una.filas.first { $0.fondo == "mis" }?.real, 110_00, "### lo sin fondo no fue a la única línea")
        XCTAssertNil(una.filas.first { $0.fondo == nil }, "### lo sin fondo siguió en «Sin presupuesto»")
        XCTAssertEqual(una.filas.first { $0.fondo == "otro" }?.estado, .sinPresupuesto, "### lo de otro fondo sí va aparte")
        XCTAssertEqual(una.gastosReales, 130_00)

        let dos = CalculadoraPresupuesto.resumen(
            lineas: [LineaPresupuesto(tipo: .gasto, categoria: "misiones", fondo: "mis", montoAnual: 1_200_00),
                     LineaPresupuesto(tipo: .gasto, categoria: "misiones", fondo: "otro", montoAnual: 600_00)],
            movimientos: movs, vista: .anio, anio: 2026, hoy: dia(2027, 1, 5))
        XCTAssertEqual(dos.filas.first { $0.fondo == "mis" }?.real, 80_00)
        XCTAssertEqual(dos.filas.first { $0.fondo == nil }?.estado, .sinPresupuesto)
    }

    /// Copiar lo real del año que no ha cerrado lo proyecta al año entero, con
    /// el ajuste; copiar lo presupuestado ajusta y cuadra los meses.
    func testCopiarElAnioPasado() {
        let movs = [mov(.gasto, 500_00, dia(2026, 2, 1), categoria: "renta"),
                    mov(.gasto, 500_00, dia(2026, 3, 1), categoria: "renta")]
        let reales = CalculadoraPresupuesto.copiar(desdePresupuesto: nil, movimientosDelAnio: movs, anio: 2026,
                                                   ajuste: 10, hoy: dia(2026, 7, 2))
        XCTAssertEqual(reales.count, 1)
        XCTAssertGreaterThan(reales[0].montoAnual, 2_000_00, "### proyectado al año (≈ el doble a mitad de año)")
        var previa = LineaPresupuesto(tipo: .gasto, categoria: "renta", montoAnual: 1_000_00)
        previa.meses = Array(repeating: 83_33, count: 11) + [83_37]
        let copia = CalculadoraPresupuesto.copiar(desdePresupuesto: [previa], movimientosDelAnio: [], anio: 2026,
                                                  ajuste: 3)
        XCTAssertEqual(copia[0].montoAnual, 1_030_00)
        XCTAssertFalse(copia[0].mesesDescuadrados, "### el redondeo va a diciembre")
    }

    /// «Redondear a $10» (P3): el año y cada mes a mano en decenas, y lo que
    /// no cuadre a diciembre, que también queda en decenas. Apagado, como antes.
    func testCopiarRedondeaADiez() {
        let igual = LineaPresupuesto(tipo: .gasto, categoria: "renta", montoAnual: 6_403_17)
        var aMano = LineaPresupuesto(tipo: .gasto, categoria: "mantenimiento", montoAnual: 4_986_60)
        aMano.meses = Array(repeating: 415_55, count: 12)
        let c = CalculadoraPresupuesto.copiar(desdePresupuesto: [igual, aMano], movimientosDelAnio: [], anio: 2026,
                                              ajuste: 5, redondear: true)
        XCTAssertEqual(c[0].montoAnual, 6_720_00, "### 6,403.17 × 1.05 = 6,723.33 → 6,720")
        XCTAssertNil(c[0].meses)
        XCTAssertEqual(c[1].montoAnual, 5_240_00, "### 4,986.60 × 1.05 = 5,235.93 → 5,240")
        XCTAssertTrue((c[1].meses ?? []).allSatisfy { $0 % 1_000 == 0 }, "### algún mes no quedó en decenas: \(c[1].meses ?? [])")
        XCTAssertFalse(c[1].mesesDescuadrados, "### los meses redondeados no suman el año")
        let sin = CalculadoraPresupuesto.copiar(desdePresupuesto: [igual], movimientosDelAnio: [], anio: 2026, ajuste: 5)
        XCTAssertEqual(sin[0].montoAnual, 6_723_33, "### sin la casilla no se redondea")

        let movs = [mov(.gasto, 1_234_56, dia(2026, 3, 1), categoria: "renta")]
        let reales = CalculadoraPresupuesto.copiar(desdePresupuesto: nil, movimientosDelAnio: movs, anio: 2026,
                                                   ajuste: 0, redondear: true, hoy: dia(2027, 1, 5))
        XCTAssertEqual(reales[0].montoAnual, 1_230_00, "### lo real del año cerrado, redondeado")
    }

    /// P8: un aviso por categoría y mes que se pasó, y «Enterado» lo quita.
    func testElAvisoDePresupuesto() {
        let lineas = [LineaPresupuesto(tipo: .gasto, categoria: "mantenimiento", montoAnual: 4_800_00)]
        let movs = [mov(.gasto, 300_00, dia(2026, 10, 3), categoria: "mantenimiento"),
                    mov(.gasto, 186_19, dia(2026, 10, 9), categoria: "mantenimiento"),
                    mov(.gasto, 100_00, dia(2026, 9, 9), categoria: "mantenimiento")]
        let a = CalculadoraPresupuesto.avisos(lineas: lineas, movimientos: movs, anio: 2026, vistos: [],
                                              hoy: dia(2026, 10, 20))
        XCTAssertEqual(a.map(\.id), ["pr-2026-10-mantenimiento"], "### uno por mes, no por gasto")
        XCTAssertTrue(a[0].archivado, "### solo para enterarse")
        XCTAssertTrue(CalculadoraPresupuesto.avisos(lineas: lineas, movimientos: movs, anio: 2026,
                                                    vistos: ["2026-10|mantenimiento"], hoy: dia(2026, 10, 20)).isEmpty)
    }
}
