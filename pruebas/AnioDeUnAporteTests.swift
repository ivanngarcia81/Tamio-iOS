import XCTest
@testable import Tamio

/// **El año (y el mes) de un aporte, que deciden lo que dice una constancia
/// firmada — en la zona de la iglesia: Eastern.**
///
/// Los movimientos se guardan como INSTANTE en UTC («2026-10-08T02:17:51Z»).
/// Hasta el 15-oct el año se leía en UTC y el mes en la zona del aparato, así
/// que un mismo aporte podía caer en dos meses, y una ofrenda del 31 de
/// diciembre por la noche se iba a la constancia del año siguiente. Desde
/// entonces todo se lee en `America/New_York` (Iván: «La fecha debería ser
/// eastern time»), y la respuesta ya no depende de la zona del aparato: estas
/// pruebas no se saltan en ninguna.
final class AnioDeUnAporteTests: XCTestCase {

    private func aportante(_ fechas: [String]) -> Aportante {
        Aportante(id: "a1", nombre: "María", estado: .activo, rol: "diezmo",
                  miembroDesde: "2018", telefono: "", correo: "", nacimiento: "",
                  direccion: "", estadoCivil: "", idFiscal: "", congregaDesde: "2016",
                  frecuencia: .mensual,
                  aportes: fechas.enumerated().map { i, f in
                      Aporte(id: "ap\(i)", concepto: "Diezmo",
                             fecha: Fechas.desdeTexto(f) ?? Date(), monto: 100_00)
                  },
                  familia: [])
    }

    func testMedianocheDelPrimeroDeEneroEnEasternCuentaEnSuAnio() {
        // 05:00Z en enero es medianoche en Eastern: es lo que guarda el
        // importador desde un aparato en EE. UU.
        let a = aportante(["2026-01-01T05:00:00Z"])
        XCTAssertEqual(a.total(anio: 2026), 100_00)
        XCTAssertEqual(a.total(anio: 2025), 0)
    }

    func testLaOfrendaDelTreintaYUnoPorLaNocheNoSeVaAlAnioSiguiente() {
        // 31-dic a las 21:00 en Eastern; en UTC ya es 1 de enero.
        let a = aportante(["2027-01-01T02:00:00Z"])
        XCTAssertEqual(a.total(anio: 2026), 100_00,
                       "en UTC se iba a la constancia del año siguiente")
        XCTAssertEqual(a.total(anio: 2027), 0)
    }

    func testElMesSeLeeEnEasternIgualQueElAnio() {
        // 31-oct a las 22:00 en Eastern; en UTC ya es 1 de noviembre.
        let a = aportante(["2026-11-01T02:00:00Z"])
        let serie = a.serie(anio: 2026)
        XCTAssertEqual(serie[9].monto, 100_00, "octubre")
        XCTAssertEqual(serie[10].monto, 0, "noviembre")
    }

    func testLosAniosOfrecidosSonLosDeVerdad() {
        let a = aportante(["2026-01-01T05:00:00Z", "2025-12-31T17:00:00Z"])
        // La lista añade siempre el año en curso: en enero de 2027 pasó a traer tres.
        XCTAssertEqual(a.aniosConAportes, Set([2026, 2025, Fechas.anio(de: Date())]).sorted(by: >),
                       "un año que no existe en la lista es una constancia en blanco")
    }

    func testElAnioDelPdfEmpiezaElUnoDeEneroEnEastern() {
        let rango = PeriodoReporte.anio.intervalo(desde: Date(), hasta: Date())
        let anio = Fechas.anio(de: Date())
        var c = DateComponents(year: anio, month: 1, day: 1)
        c.timeZone = Fechas.zonaIglesia
        let medianoche = Calendar(identifier: .gregorian).date(from: c)!
        XCTAssertTrue(rango.contains(medianoche), "el periodo Año dejaba fuera el aporte del día 1")
        XCTAssertFalse(rango.contains(medianoche.addingTimeInterval(-60)),
                       "ni se cuela el 31 de diciembre")
    }
}
