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
