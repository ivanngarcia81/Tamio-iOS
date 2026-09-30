import XCTest
@testable import Tamio

/// **Una carta nueva no puede venir con destinatario puesto.**
///
/// `CartaEnEdicion` traía cuatro valores de maqueta escritos dentro, y son
/// justo los que cuenta la comprobación de "faltan campos por completar": con
/// ellos, se podía firmar y emitir sin escribir nada, a nombre de alguien que
/// no existe. Pasó tres veces en la iglesia de verdad el 7 de septiembre.
@MainActor
final class CartaNaceVaciaTests: XCTestCase {

    func testUnaCartaNuevaNoTraeDestinatario() {
        let c = CartaEnEdicion()
        XCTAssertTrue(c.aportante.isEmpty, "«Javier Medina Cruz» no es de esta iglesia")
        XCTAssertTrue(c.iglesiaDestino.isEmpty)
        XCTAssertTrue(c.miembroDesde.isEmpty)
    }

    func testYPorEsoNoSePuedeFirmarSinEscribirNada() {
        let c = CartaEnEdicion()
        XCTAssertEqual(c.camposCompletos, 0)
        XCTAssertLessThan(c.camposCompletos, c.camposTotales,
                          "la comprobación de campos incompletos se cumplía sola")
    }

    /// **Cuatro y no tres desde `d13d775`**: el contador pasó a mirar también
    /// la firma, porque el formulario dibuja cuatro filas y el número decía
    /// tres. La prueba se quedó atrás y empezó a fallar; se pone la firma a
    /// mano y no se hereda del pastor de Ajustes, que en el anfitrión de las
    /// pruebas puede estar vacío o no según lo que haya corrido antes.
    func testConLosCuatroCamposPuestosSiSePuede() {
        var c = CartaEnEdicion()
        c.aportante = "María Hernández"
        c.iglesiaDestino = "Iglesia Betel"
        c.miembroDesde = "2019"
        c.firma = "Samuel Ruvalcaba"
        XCTAssertEqual(c.camposCompletos, c.camposTotales)
    }

    /// Y sin firma no se puede, que es lo que ese cambio vino a conseguir.
    func testSinFirmaFaltaUnCampo() {
        var c = CartaEnEdicion()
        c.aportante = "María Hernández"
        c.iglesiaDestino = "Iglesia Betel"
        c.miembroDesde = "2019"
        c.firma = ""
        XCTAssertLessThan(c.camposCompletos, c.camposTotales,
                          "### una carta sin firmante no debería poder emitirse")
    }

    /// **La del salario pide otros cuatro**: pastor, salario, iglesia y el
    /// tesorero que firma. Con los de las demás cartas no se podría firmar
    /// nunca —no tiene iglesia de destino ni "miembro desde"—.
    func testLaDelSalarioPideSusCuatro() {
        var c = CartaEnEdicion()
        c.tipo = .salarioPastoral
        c.aportante = "Junior Castillo"
        c.salario = "$700 semanales"
        c.iglesiaPropia = "Iglesia Pentecostal del Dios Fiel y Verdadero, INC"
        c.firma = "Brenda Rosado"
        XCTAssertEqual(c.camposTotales, 4)
        XCTAssertEqual(c.camposCompletos, 4)
        c.salario = ""
        XCTAssertLessThan(c.camposCompletos, c.camposTotales, "sin salario no se firma")
    }

    /// Al elegirla, la firma pasa al tesorero y la iglesia y el pastor se
    /// proponen desde Ajustes; y el nombre de la iglesia de la carta es el que
    /// se escribió, no el de Ajustes.
    func testLaDelSalarioLaFirmaElTesoreroYLaIglesiaSeCambia() {
        var iglesia = ConfiguracionIglesia()
        iglesia.nombre = "Iglesia Pentecostal"
        iglesia.pastorNombre = "Junior Castillo"
        iglesia.tesoreroNombre = "Brenda Rosado"
        var c = CartaEnEdicion()
        c.firma = "Junior Castillo"
        c.tipo = .salarioPastoral
        c.proponerDatos(iglesia)
        XCTAssertEqual(c.firma, "Brenda Rosado")
        XCTAssertEqual(c.aportante, "Junior Castillo")
        XCTAssertEqual(c.iglesiaPropia, "Iglesia Pentecostal")
        c.iglesiaPropia = "Iglesia Pentecostal, INC"
        c.salario = "$700 semanales"
        let texto = VariablesCarta.aplicar(TextoSalarioPastoral.cuerpo, c.contextoVariables(iglesia))
        XCTAssertTrue(texto.contains("Junior Castillo"))
        XCTAssertTrue(texto.contains("Iglesia Pentecostal, INC"))
        XCTAssertTrue(texto.contains("$700 semanales"))
        XCTAssertFalse(texto.contains("{{"))
    }

    func testLaFirmaLaPropoveLaIglesia() {
        // Un dato de la iglesia se propone; uno inventado, no. Con Ajustes sin
        // pastor, la firma queda vacía y la línea sale en blanco para firmar a
        // mano, que es lo que hace el papel.
        ConfiguracionIglesiaViewModel.compartido.config.pastorNombre = "Pastor de prueba"
        XCTAssertEqual(CartaEnEdicion().firma, "Pastor de prueba")
        ConfiguracionIglesiaViewModel.compartido.config.pastorNombre = ""
        XCTAssertTrue(CartaEnEdicion().firma.isEmpty)
    }
}
