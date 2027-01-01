import XCTest
@testable import Tamio

/// **La ficha de la iglesia sube solo lo que cambió** (`CamposIglesia`, 24-sep).
///
/// Hasta ese día la subida mandaba la ficha entera y ganaba la última: un
/// aparato con un cambio guardado sin conexión lo subía días después y
/// deshacía todo lo que otros hubieran cambiado mientras tanto, en cualquier
/// campo. Así volvió a la iglesia de prueba el nombre de 500 caracteres de
/// `TextoBruto`.
///
/// Probado además de punta a punta contra la iglesia de prueba, con el Mac: la
/// ciudad cambiada «desde otro aparato» en Supabase y el teléfono pendiente en
/// la cola del Mac acabaron los dos en el servidor.
final class CamposIglesiaTests: XCTestCase {

    private func ficha() -> ConfiguracionIglesia {
        var c = ConfiguracionIglesia()
        c.nombre = "Iglesia de prueba"
        c.ciudad = "Saltillo"
        c.telefono = ""
        c.pastorCargo = "Pastor"
        return c
    }

    /// Sin base —las filas de antes del 24-sep— sube lo que tiene algo, y lo
    /// que sigue de fábrica no: no se sabe si el servidor lo tiene lleno.
    func testSinBaseNoSubeLoVacio() {
        let parche = CamposIglesia.parche(ficha(), base: nil)
        XCTAssertEqual(parche, ["nombre": .texto("Iglesia de prueba"),
                                "ciudad": .texto("Saltillo"),
                                "pastor_cargo": .texto("Pastor")])
    }

    /// **Una ficha en blanco no vacía la del servidor** (1-ene-2027).
    func testLaFichaEnBlancoSinBaseNoSubeNada() {
        XCTAssertTrue(CamposIglesia.parche(ConfiguracionIglesia(), base: nil).isEmpty)
    }

    /// La pantalla seguía con la ficha vieja y mientras tanto bajó otra: solo
    /// cuenta lo que se tocó aquí.
    func testMezclarConservaLoQueBajoMientrasTanto() {
        let leida = ficha()
        var c = leida
        c.telefono = "(844) 555-0142"
        var actual = leida
        actual.nombre = "Iglesia renombrada"
        actual.plan = "completo"
        let r = CamposIglesia.mezclar(c, leida: leida, sobre: actual)
        XCTAssertEqual(r.telefono, "(844) 555-0142")
        XCTAssertEqual(r.nombre, "Iglesia renombrada")
        XCTAssertEqual(r.plan, "completo")
    }

    /// Todo lo que sube se puede mezclar: un campo nuevo en `de` que se olvide
    /// en `mezclar` no se guardaría nunca.
    func testMezclarLlevaTodosLosCamposQueSuben() {
        var c = ConfiguracionIglesia()
        c.nombre = "1"; c.direccion = "2"; c.ciudad = "3"; c.estado = "4"; c.pais = "5"
        c.codigoPostal = "6"; c.idFiscal = "7"; c.telefono = "8"; c.correo = "9"
        c.moneda = "MXN"; c.pieInstitucional = "10"; c.logoPath = "11"; c.saldoInicial = 12
        c.pastorNombre = "13"; c.pastorCargo = "14"; c.pastorCorreo = "15"; c.pastorTelefono = "16"
        c.tesoreroNombre = "17"; c.tesoreroCargo = "18"; c.tesoreroCorreo = "19"; c.tesoreroTelefono = "20"
        c.secretarioNombre = "21"; c.secretarioCargo = "22"
        c.imprimirFirmas = false; c.qbSepararFondos = false
        let fabrica = ConfiguracionIglesia()
        let r = CamposIglesia.mezclar(c, leida: fabrica, sobre: fabrica)
        XCTAssertEqual(CamposIglesia.de(r), CamposIglesia.de(c))
        XCTAssertEqual(CamposIglesia.parche(c, base: nil).count, CamposIglesia.de(c).count,
                       "### hay un campo que sube y esta prueba no toca")
    }

    /// Con la base igual a la ficha no hay nada que subir.
    func testBaseIgualNoSubeNada() {
        let base = CamposIglesia.escribir(CamposIglesia.de(ficha()))
        XCTAssertTrue(CamposIglesia.parche(ficha(), base: base).isEmpty)
    }

    /// Un campo cambiado sube solo, y los demás no viajan: eso es lo que deja
    /// intacto lo que otro aparato cambió mientras tanto.
    func testUnCampoSubeSolo() {
        let base = CamposIglesia.escribir(CamposIglesia.de(ficha()))
        var c = ficha()
        c.telefono = "(844) 555-0142"
        let parche = CamposIglesia.parche(c, base: base)
        XCTAssertEqual(parche, ["telefono": .texto("(844) 555-0142")])
    }

    /// El cargo vacío sube NULO —el web solo traduce su respaldo con nulo— y
    /// vaciarlo cuenta como cambio.
    func testCargoVacioSubeNulo() {
        let base = CamposIglesia.escribir(CamposIglesia.de(ficha()))
        var c = ficha()
        c.pastorCargo = "  "
        let parche = CamposIglesia.parche(c, base: base)
        XCTAssertEqual(parche, ["pastor_cargo": .texto(nil)])
    }

    /// La base sobrevive a su propio JSON: números, booleanos y nulos incluidos.
    func testLaBaseSeLeeComoSeEscribio() {
        var c = ficha()
        c.saldoInicial = 2_500_000
        c.imprimirFirmas = false
        c.secretarioCargo = ""
        let campos = CamposIglesia.de(c)
        XCTAssertEqual(CamposIglesia.leer(CamposIglesia.escribir(campos)), campos)
    }
}
