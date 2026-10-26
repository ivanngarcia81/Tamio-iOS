import XCTest
@testable import Tamio

/// **Un aporte importado sin concepto entra como «Otro», del catálogo.**
///
/// Entraba como «Aporte» —o «Gift», si la app estaba en inglés—, que no es del
/// catálogo: se guardaba como texto suelto, salía en gris como categoría
/// inventada, partía en dos cubos lo mismo según quién importó y quedaba fuera
/// de «Otro» en los reportes. Llama al importador, no a `Catalogos`: una prueba
/// que solo mire el catálogo pasaría también sin el arreglo.
final class ConceptoVacioDeUnAporteTests: XCTestCase {

    private func aportante() -> Aportante {
        Aportante(id: "a1", nombre: "María", estado: .activo, rol: "diezmo",
                  miembroDesde: "2018", telefono: "", correo: "", nacimiento: "",
                  direccion: "", estadoCivil: "", idFiscal: "", congregaDesde: "2016",
                  frecuencia: .mensual, aportes: [], familia: [])
    }

    private func analizar(concepto: String) throws -> ImportadorAportes.FilaAnalizada {
        let doc = CSVLector.Documento(encabezados: ["fecha", "monto", "aportante_nombre", "concepto"],
                                      filas: [["2026-07-27", "100.00", "María", concepto]])
        let a = try ImportadorAportes.analizar(doc, existentes: [aportante()])
        return try XCTUnwrap(a.filas.first)
    }

    func testSinConceptoEsOtroDelCatalogo() throws {
        let fila = try analizar(concepto: "")
        let aporte = try XCTUnwrap(fila.aporte)
        XCTAssertEqual(Catalogos.clave(deEtiqueta: aporte.concepto), .otro,
                       "### un aporte sin concepto entra como «\(aporte.concepto)», que no es del catálogo")
    }

    /// Lo que sí trae concepto se queda como venía.
    func testConConceptoSeRespeta() throws {
        let fila = try analizar(concepto: "Diezmo")
        XCTAssertEqual(fila.aporte?.concepto, "Diezmo")
    }
}
