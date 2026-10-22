import XCTest

/// **La segunda firma sigue a la vista después de depositar · 22-oct, iPhone.**
///
/// Iván firmó un corte, lo marcó depositado y la ficha volvió a pedir «Falta la
/// segunda firma»; firmó otra vez y la hoja la aceptaba, pero la ficha seguía
/// igual. La firma SÍ estaba guardada (en Supabase quedó la de John): lo que
/// fallaba era la ficha, que buscaba el corte solo en la pestaña abierta
/// (Pendientes) y, al pasar a Depositados, caía en la copia de cuando se abrió.
///
/// Corre con la maqueta (`-modoRevision YES`): guarda en memoria, no en la
/// iglesia de prueba. El corte es «Culto domingo 6 de septiembre», que pide
/// segunda firma y todavía no la tiene.
final class FirmaTrasDepositarUITests: XCTestCase {
    override func setUpWithError() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "solo iPhone")
        continueAfterFailure = true
    }

    private let app = XCUIApplication()
    private let firmante = "PRUEBA Segunda Firma"

    private func foto(_ nombre: String) {
        let dir = ProcessInfo.processInfo.environment["TAMIO_FOTOS"] ?? "/tmp"
        try? XCUIScreen.main.screenshot().pngRepresentation
            .write(to: URL(fileURLWithPath: "\(dir)/\(nombre).png"))
    }

    private func texto(_ contiene: String) -> XCUIElement {
        app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", contiene)).firstMatch
    }

    func testLaFirmaSigueTrasDepositar() {
        app.launchArguments += ["-modoRevision", "YES", "-bloqueo.biometrico", "NO",
                                "-prefs.idioma", "espanol", "-prefs.tema", "claro"]
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Tesorería"].waitForExistence(timeout: 30))
        app.tabBars.buttons["Tesorería"].tap()
        sleep(2)
        let depositos = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Depósitos'")).firstMatch
        for _ in 0..<4 where !(depositos.exists && depositos.isHittable) { app.swipeUp(); sleep(1) }
        depositos.tap()
        sleep(3)
        foto("firma-0-lista")
        print("QA-BOTONES: " + app.buttons.allElementsBoundByIndex.prefix(40).map(\.label).joined(separator: " ‖ "))

        let fila = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS 'domingo 6'")).firstMatch
        XCTAssertTrue(fila.waitForExistence(timeout: 10), "### no está el corte del domingo 6")
        fila.tap()
        sleep(3)
        foto("firma-1-antes")

        // Firmar («Revisé el registro»: así no hay que acertar el total tapado).
        let pedir = app.buttons["Segunda firma"]
        for _ in 0..<4 where !(pedir.exists && pedir.isHittable) { app.swipeUp(); sleep(1) }
        XCTAssertTrue(pedir.exists, "### no está el botón «Segunda firma»")
        pedir.tap()
        sleep(2)
        let campo = app.textFields["O escribe el nombre"]
        XCTAssertTrue(campo.waitForExistence(timeout: 5), "### no se abrió la hoja de la firma")
        campo.tap()
        campo.typeText(firmante)
        app.buttons.containing(NSPredicate(format: "label CONTAINS 'Revisé el registro'")).firstMatch.tap()
        sleep(1)
        app.buttons["Firmar"].tap()
        sleep(3)
        foto("firma-2-firmado")
        XCTAssertTrue(texto(firmante).exists, "### recién firmado, la ficha no enseña la firma")

        // Depositar: el corte pasa de Pendientes a Depositados.
        app.buttons["Marcar depositado"].tap()
        sleep(2)
        XCTAssertTrue(app.buttons["Registrar"].waitForExistence(timeout: 5), "### no se abrió Registrar depósito")
        app.buttons["Registrar"].tap()
        sleep(3)
        foto("firma-3-depositado")

        for _ in 0..<3 where !texto(firmante).exists { app.swipeUp(); sleep(1) }
        foto("firma-4-depositado-abajo")
        XCTAssertTrue(texto(firmante).exists, "### tras depositar, la ficha ya no enseña la firma")
        XCTAssertFalse(texto("Falta la segunda firma").exists,
                       "### tras depositar, la ficha vuelve a pedir la segunda firma")
    }
}
