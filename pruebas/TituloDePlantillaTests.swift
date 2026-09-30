import XCTest
@testable import Tamio

/// **El título de una plantilla sale en el idioma de la app**, y una iglesia
/// con las dos versiones no las enseña repetidas.
///
/// Visto el 30-sep en el iPhone de Iván con la app en inglés: «Carta de
/// traslado» junto a «Pastor salary letter», con subtítulos en inglés. El
/// nombre de una plantilla es un dato de la iglesia y llega en el idioma en
/// que se sembró. Las pruebas no fijan el idioma: comparan con `L.t`, que es
/// lo que la pantalla usa.
final class TituloDePlantillaTests: XCTestCase {

    private func semilla(_ id: String, _ nombre: String, _ tipo: TipoPlantilla) -> Plantilla {
        Plantilla(id: id, nombre: nombre, tipo: tipo, cuerpoHtml: "<p>…</p>")
    }

    func testElNombreDeFabricaSaleEnElIdiomaDeLaApp() {
        let espanola = semilla("a", "Carta de traslado", .traslado)
        let inglesa = semilla("b", "Transfer letter", .traslado)
        let esperado = L.t("Carta de traslado", "Transfer letter")
        XCTAssertEqual(espanola.titulo, esperado)
        XCTAssertEqual(inglesa.titulo, esperado)
        // Los tres que en el web se llaman distinto que en el `enum`.
        XCTAssertEqual(semilla("c", "Constancia de miembro activo", .certificadoMiembro).titulo,
                       L.t("Constancia de miembro activo", "Active member certificate"))
        XCTAssertEqual(semilla("d", "Thank-you letter", .agradecimiento).titulo,
                       L.t("Agradecimiento", "Thank-you letter"))
    }

    /// Un nombre que puso la iglesia es suyo: no se traduce.
    func testElNombrePropioNoSeToca() {
        XCTAssertEqual(semilla("a", "Traslado a la iglesia madre", .traslado).titulo,
                       "Traslado a la iglesia madre")
    }

    /// La Pentecostal tiene las once en los dos idiomas: se enseña una por
    /// tipo, la del idioma de la app, y la del salario una sola vez.
    func testConLosDosIdiomasSaleUnaPorTipo() async {
        struct Base: PlantillasRepository {
            func yaSeIntentoBajarlas() async -> Bool { true }
            func catalogo() async -> CatalogoPlantillas {
                CatalogoPlantillas(lista: [
                    Plantilla(id: "es", nombre: "Carta de traslado", tipo: .traslado, cuerpoHtml: "<p>es</p>"),
                    Plantilla(id: "en", nombre: "Transfer letter", tipo: .traslado, cuerpoHtml: "<p>en</p>"),
                    Plantilla(id: "propia", nombre: "Traslado especial", tipo: .traslado, cuerpoHtml: "<p>x</p>"),
                ])
            }
        }
        let lista = await PlantillasConRespaldo(base: Base()).catalogo().lista
        let traslados = lista.filter { $0.tipo == .traslado }
        XCTAssertEqual(traslados.count, 2, "la de fábrica del idioma de la app y la propia")
        XCTAssertTrue(traslados.contains { $0.id == L.t("es", "en") })
        XCTAssertTrue(traslados.contains { $0.id == "propia" })
        XCTAssertEqual(lista.filter { $0.tipo == .salarioPastoral }.count, 1)
    }

    /// Con un solo idioma no se esconde nada: la del otro idioma es la única
    /// que hay, y se enseña con el título traducido.
    func testConUnSoloIdiomaNoSeEscondeNada() async {
        struct Base: PlantillasRepository {
            func yaSeIntentoBajarlas() async -> Bool { true }
            func catalogo() async -> CatalogoPlantillas {
                CatalogoPlantillas(lista: [
                    Plantilla(id: "es", nombre: "Carta de traslado", tipo: .traslado, cuerpoHtml: "<p>es</p>"),
                ])
            }
        }
        let lista = await PlantillasConRespaldo(base: Base()).catalogo().lista
        XCTAssertEqual(lista.filter { $0.tipo == .traslado }.count, 1)
    }
}
