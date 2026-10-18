import XCTest

/// **Las firmas, con los nombres puestos · 18-oct, en el iPhone.** Sin quién
/// presidió y el secretario, «Recopilar firmas» y «Cerrar acta» se apagan, y el
/// nombre que falta se pone desde la chapa «+ Asignar» del texto, que el
/// teléfono no tenía. Corre contra la iglesia de prueba y NO guarda nada: la
/// hoja del nombre se abre y se cancela.
///
/// Cuenta con tres actas de esa iglesia: la 004 sin ningún nombre, la 005 con
/// los dos (borrador) y la 007 firmada y completa (vuelve como «Aprobada»).
/// Deja capturas en `TAMIO_FOTOS` (o /tmp) para mirarlas.
final class ActasConNombresUITests: XCTestCase {
    override func setUpWithError() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "solo iPhone")
        continueAfterFailure = true
    }

    private let app = XCUIApplication()

    private func foto(_ nombre: String) {
        let dir = ProcessInfo.processInfo.environment["TAMIO_FOTOS"] ?? "/tmp"
        try? XCUIScreen.main.screenshot().pngRepresentation
            .write(to: URL(fileURLWithPath: "\(dir)/\(nombre).png"))
    }

    /// La fila no lleva el folio: se busca por título y el folio se comprueba
    /// en la cabecera del documento. La 004 y la 003 se llaman igual; la lista
    /// va de la más nueva a la más vieja, así que la primera es la 004.
    private func abrir(_ titulo: String, folio: String) {
        let fila = app.cells.containing(NSPredicate(format: "label CONTAINS %@", titulo)).firstMatch
        XCTAssertTrue(fila.waitForExistence(timeout: 10), "### no está la fila «\(titulo)»")
        fila.tap()
        sleep(3)
        let cabecera = app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", folio)).firstMatch
        XCTAssertTrue(cabecera.exists, "### se abrió otra acta, no \(folio)")
    }

    private func volver() {
        app.navigationBars.buttons.element(boundBy: 0).tap()
        sleep(2)
    }

    func testFirmasPidenLosNombres() {
        app.launchArguments += ["-bloqueo.biometrico", "NO", "-prefs.idioma", "espanol", "-prefs.tema", "claro"]
        app.launch()
        XCTAssertTrue(app.buttons["Secretaría"].waitForExistence(timeout: 30))
        app.buttons["Secretaría"].tap()
        sleep(2)
        app.swipeUp(); sleep(1); app.swipeUp(); sleep(2)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Actas'")).firstMatch.tap()
        sleep(3)
        foto("iphone-actas-lista")

        // 004: sin nombres → todo apagado y la chapa en el texto.
        abrir("Nombrar a la comision", folio: "ACTA-2026-004")
        foto("iphone-acta-004")
        XCTAssertFalse(app.buttons["Recopilar firmas"].isEnabled, "### 004: Recopilar firmas encendido")
        XCTAssertFalse(app.buttons["Cerrar acta"].isEnabled, "### 004: Cerrar acta encendido")
        let chapa = app.links.firstMatch
        XCTAssertTrue(chapa.exists, "### 004: no hay chapa «+ Asignar»")
        if chapa.exists {
            chapa.tap()
            sleep(2)
            foto("iphone-acta-004-hoja")
            let cancelar = app.buttons["Cancelar"]
            XCTAssertTrue(cancelar.waitForExistence(timeout: 5), "### la chapa no abrió la hoja")
            if cancelar.exists { cancelar.tap(); sleep(2) }
        }
        volver()

        // 005: con los dos nombres → se pueden pedir las firmas.
        abrir("PRUEBA Acta con acuerdos", folio: "ACTA-2026-005")
        foto("iphone-acta-005")
        XCTAssertTrue(app.buttons["Recopilar firmas"].isEnabled, "### 005: Recopilar firmas apagado")
        app.swipeUp(); sleep(1)
        foto("iphone-acta-005-firmas")
        volver()

        // 007: firmada y completa → se puede cerrar (antes el botón no salía).
        abrir("PRUEBA Acta handoff7", folio: "ACTA-2026-007")
        foto("iphone-acta-007")
        XCTAssertFalse(app.buttons["Recopilar firmas"].exists, "### 007: sigue ofreciendo firmas")
        XCTAssertTrue(app.buttons["Cerrar acta"].exists && app.buttons["Cerrar acta"].isEnabled,
                      "### 007: Cerrar acta no está o está apagado")
        // Los renglones de firma dicen quién firma, no «Pastor/Secretaria».
        app.swipeUp(); sleep(1)
        foto("iphone-acta-007-firmas")
        XCTAssertTrue(app.staticTexts["PRUEBA Preside 007"].exists, "### 007: el renglón no dice quién preside")
        XCTAssertFalse(app.staticTexts["Pastor"].exists, "### 007: sigue diciendo «Pastor»")
    }
}
