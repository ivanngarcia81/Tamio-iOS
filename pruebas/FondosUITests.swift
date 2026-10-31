import XCTest

/// **Ajustes › Fondos en el iPhone (F1 · F2)**, con la maqueta
/// (`-modoRevision YES`: los fondos viven en memoria; nada sube). Del estado
/// vacío a un fondo restringido con su apertura y su categoría, y su ficha.
/// Deja capturas en `TAMIO_FOTOS` (o /tmp).
final class FondosUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = true
    }

    private let app = XCUIApplication()

    private func foto(_ nombre: String) {
        let dir = ProcessInfo.processInfo.environment["TAMIO_FOTOS"] ?? "/tmp"
        try? XCUIScreen.main.screenshot().pngRepresentation
            .write(to: URL(fileURLWithPath: "\(dir)/\(nombre).png"))
    }

    private func boton(_ prefijo: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", prefijo)).firstMatch
    }

    private func bajarHasta(_ e: XCUIElement, veces: Int = 6) {
        for _ in 0..<veces where !(e.exists && e.isHittable) { app.swipeUp(velocity: .slow); sleep(1) }
    }

    func testCrearUnFondoRestringido() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "solo iPhone")
        app.launchArguments += ["-modoRevision", "YES", "-bloqueo.biometrico", "NO",
                                "-prefs.idioma", "espanol", "-prefs.tema", "claro"]
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Ajustes"].waitForExistence(timeout: 30))
        app.tabBars.buttons["Ajustes"].tap(); sleep(2)

        let fondos = boton("Fondos")
        bajarHasta(fondos)
        XCTAssertTrue(fondos.exists, "### no hay fila «Fondos» en Ajustes")
        fondos.tap(); sleep(2)
        foto("fondos-1-vacio")

        let crear = boton("Crear el primer fondo")
        XCTAssertTrue(crear.waitForExistence(timeout: 5), "### el estado vacío no ofrece crear")
        crear.tap(); sleep(2)

        let campos = app.textFields
        XCTAssertTrue(campos.element(boundBy: 0).waitForExistence(timeout: 5))
        campos.element(boundBy: 0).tap(); app.typeText("Misiones")
        campos.element(boundBy: 1).tap(); app.typeText("Ofrendas para misioneros")
        app.buttons["Restringido"].firstMatch.tap()
        campos.element(boundBy: 2).tap(); app.typeText("1250")
        foto("fondos-2-nuevo")

        let elegir = boton("Elegir categorías")
        bajarHasta(elegir)
        elegir.tap(); sleep(2)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Misiones")).firstMatch.tap()
        foto("fondos-3-categorias")
        app.buttons["Listo"].tap(); sleep(1)

        app.buttons["Guardar"].tap(); sleep(2)
        foto("fondos-4-lista")
        XCTAssertTrue(app.staticTexts["Misiones"].waitForExistence(timeout: 5), "### el fondo no salió en la lista")
        XCTAssertTrue(app.staticTexts["Suma de los fondos"].exists, "### falta la suma al pie")

        app.staticTexts["Misiones"].tap(); sleep(2)
        foto("fondos-5-ficha")
        XCTAssertTrue(app.staticTexts["Categorías que le llevan dinero"].exists
                      || app.staticTexts["CATEGORÍAS QUE LE LLEVAN DINERO"].exists)

        // F3: un gasto de Misiones toma ese fondo solo, y uno de $2,000 deja
        // el restringido de $1,250 en −$750: avisa, no bloquea.
        app.tabBars.buttons["Inicio"].tap(); sleep(2)
        app.buttons["Nuevo"].firstMatch.tap(); sleep(2)
        app.buttons["Gasto"].firstMatch.tap(); sleep(1)
        app.typeText("2000")
        let categoria = boton("Categoría")
        XCTAssertTrue(categoria.waitForExistence(timeout: 5))
        categoria.tap(); sleep(2)
        foto("fondos-6a-categorias")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Misiones")).firstMatch.tap(); sleep(2)
        foto("fondos-6-gasto")
        XCTAssertTrue(app.staticTexts["Por la categoría"].exists, "### el fondo no vino de la categoría")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "queda en")).firstMatch.exists,
                      "### no avisa del restringido en negativo")
    }

    /// El iPad: Configuración › Fondos en el panel, «+» abre la hoja y tocar el
    /// fondo pone su ficha en el mismo panel (F1 · F2 iPad y Mac, nota 2).
    func testFondosEnElIPad() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "solo iPad")
        app.launchArguments += ["-modoRevision", "YES", "-bloqueo.biometrico", "NO",
                                "-prefs.idioma", "espanol", "-prefs.tema", "claro"]
        app.launch()
        let config = boton("Configuración")
        XCTAssertTrue(config.waitForExistence(timeout: 30))
        config.tap(); sleep(2)
        let fondos = boton("Fondos")
        XCTAssertTrue(fondos.waitForExistence(timeout: 5), "### no hay «Fondos» en Configuración")
        fondos.tap(); sleep(2)
        foto("fondos-ipad-1-vacio")

        boton("Crear el primer fondo").tap(); sleep(2)
        let campos = app.textFields
        XCTAssertTrue(campos.element(boundBy: 0).waitForExistence(timeout: 5))
        campos.element(boundBy: 0).tap(); app.typeText("Benevolencia")
        campos.element(boundBy: 1).tap(); app.typeText("Ayuda a familias")
        app.buttons["Restringido"].firstMatch.tap()
        foto("fondos-ipad-2-hoja")
        app.buttons["Guardar"].tap(); sleep(2)
        foto("fondos-ipad-3-lista")
        XCTAssertTrue(app.staticTexts["Benevolencia"].waitForExistence(timeout: 5))
        app.staticTexts["Benevolencia"].tap(); sleep(2)
        foto("fondos-ipad-4-ficha")
        XCTAssertTrue(boton("Fondos").exists, "### la ficha no tiene «‹ Fondos» para volver")
    }
}
