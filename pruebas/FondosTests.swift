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

    /// El `uid` de la ligadura es la categoría: una por categoría y por iglesia.
    func testLaLigaduraEsUnaPorCategoria() {
        XCTAssertEqual(FondoCategoria.id(categoria: "misiones", iglesia: "abc"), "abc:misiones")
    }
}
