import XCTest

/// **El presupuesto con fondos, en pantalla y contra la Iglesia de prueba.**
/// Va después de `PresupuestoContraElServidorTests.test1Subir` (y de la 2, que
/// lo vuelve a bajar todo desde cero): un fondo restringido «PRUEBA Misiones»,
/// un gasto de $300 en él y el presupuesto del año aprobado con una línea en
/// ese fondo. Aquí se mira P1 agrupado por fondo, se reabre, se ve el fondo en
/// el editor y en el reparto, se aprueba otra vez desde la pantalla y se pasa
/// por Tesorería › Fondos e Inicio. **Escribe en el servidor** (reabrir y
/// aprobar): `TEST_RUNNER_TAMIO_SERVIDOR=1`. Capturas en `TAMIO_FOTOS`.
final class PresupuestoServidorUITests: XCTestCase {
    private let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = true
    }

    private func foto(_ nombre: String) {
        let dir = ProcessInfo.processInfo.environment["TAMIO_FOTOS"] ?? "/tmp"
        try? XCUIScreen.main.screenshot().pngRepresentation
            .write(to: URL(fileURLWithPath: "\(dir)/\(nombre).png"))
    }

    private func boton(_ prefijo: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", prefijo)).firstMatch
    }

    private func texto(_ contiene: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", contiene)).firstMatch
    }

    private func bajarHasta(_ e: XCUIElement, veces: Int = 6) {
        for _ in 0..<veces where !(e.exists && e.isHittable) { app.swipeUp(velocity: .slow); sleep(1) }
    }

    func testPresupuestoConFondosEnElIPhone() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["TAMIO_SERVIDOR"] == "1",
                          "escribe en el servidor: TEST_RUNNER_TAMIO_SERVIDOR=1")
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "solo iPhone")
        app.launchArguments += ["-bloqueo.biometrico", "NO", "-prefs.idioma", "espanol", "-prefs.tema", "claro"]
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Tesorería"].waitForExistence(timeout: 30))
        sleep(8) // la primera vuelta de sincronización
        app.tabBars.buttons["Tesorería"].tap(); sleep(2)
        foto("srv-pres-0-hub")
        let mosaico = boton("Presupuesto")
        bajarHasta(mosaico)
        XCTAssertTrue(mosaico.exists, "### el hub sin el mosaico «Presupuesto»")
        mosaico.tap(); sleep(3)
        foto("srv-pres-1-p1")
        XCTAssertTrue(texto("Aprobado").exists, "### el subtítulo no dice «Aprobado»")
        XCTAssertTrue(texto("Gastos · Fondo general").exists, "### P1 sin el grupo del Fondo general")
        let grupo = texto("Gastos · PRUEBA Misiones")
        bajarHasta(grupo, veces: 3)
        foto("srv-pres-2-grupos")
        XCTAssertTrue(grupo.exists, "### P1 sin el grupo «Gastos · PRUEBA Misiones»")
        try? app.debugDescription.write(toFile: (ProcessInfo.processInfo.environment["TAMIO_FOTOS"] ?? "/tmp") + "/srv-pres-arbol.txt",
                                        atomically: true, encoding: .utf8)

        // Reabrir desde la pantalla, y el fondo en el editor y en el reparto.
        app.buttons["Más"].firstMatch.tap(); sleep(1)
        boton("Reabrir").tap(); sleep(1)
        let reabrir = app.buttons.matching(NSPredicate(format: "label == %@", "Reabrir")).firstMatch
        XCTAssertTrue(reabrir.waitForExistence(timeout: 3), "### no pregunta antes de reabrir")
        reabrir.tap(); sleep(3)
        foto("srv-pres-3-reabierto")
        app.buttons["Más"].firstMatch.tap(); sleep(1)
        boton("Editar").tap(); sleep(3)
        foto("srv-pres-4-editor")
        XCTAssertTrue(texto("PRUEBA Misiones").exists, "### el editor no dice el fondo de la línea")
        let misiones = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Misiones")).firstMatch
        XCTAssertTrue(misiones.exists, "### el editor sin la línea de Misiones")
        misiones.tap(); sleep(2)
        foto("srv-pres-5-reparto")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "PRUEBA Misiones")).firstMatch.exists
                      || texto("PRUEBA Misiones").exists, "### el reparto no enseña el fondo")
        app.navigationBars.buttons.firstMatch.tap(); sleep(2)
        app.buttons["Cerrar"].firstMatch.tap(); sleep(2)

        // Aprobar otra vez desde la pantalla.
        app.buttons["Más"].firstMatch.tap(); sleep(1)
        boton("Aprobar").tap(); sleep(2)
        foto("srv-pres-6-aprobar")
        let aprobar = app.buttons.matching(NSPredicate(format: "label == %@", "Aprobar")).firstMatch
        bajarHasta(aprobar)
        aprobar.tap(); sleep(5)
        foto("srv-pres-7-reaprobado")
        XCTAssertTrue(texto("Aprobado").exists, "### no volvió a «Aprobado»")
        sleep(10) // que la subida inmediata termine antes de mirar el servidor

        // Una fila del fondo: P2.
        let fila = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Misiones")).firstMatch
        bajarHasta(fila, veces: 3)
        if fila.exists { fila.tap(); sleep(2); foto("srv-pres-8-detalle"); app.navigationBars.buttons.firstMatch.tap(); sleep(2) }

        // Tesorería › Fondos (F4) e Inicio (P7, F7).
        app.tabBars.buttons["Tesorería"].tap(); sleep(1)
        app.tabBars.buttons["Tesorería"].tap(); sleep(2)
        let fondos = boton("Fondos")
        bajarHasta(fondos)
        XCTAssertTrue(fondos.exists, "### el hub sin el mosaico «Fondos»")
        fondos.tap(); sleep(3)
        foto("srv-pres-9-fondos")
        XCTAssertTrue(texto("PRUEBA Misiones").exists, "### F4 sin el fondo de prueba")
        app.tabBars.buttons["Inicio"].tap(); sleep(3)
        foto("srv-pres-10-inicio")
        app.swipeUp(velocity: .slow); sleep(1)
        foto("srv-pres-11-inicio-abajo")
    }

    /// **La columna Fondo del editor del iPad apaisado**, con un fondo creado.
    /// Con la maqueta (`-modoRevision YES`: nada sube): el iPad de pruebas no
    /// tiene sesión de la Iglesia de prueba, y la maqueta nace sin fondos, así
    /// que la columna no se había visto nunca.
    func testColumnaFondoEnElEditorDelIPad() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "solo iPad")
        XCUIDevice.shared.orientation = .landscapeLeft
        app.launchArguments += ["-modoRevision", "YES", "-bloqueo.biometrico", "NO",
                                "-prefs.idioma", "espanol", "-prefs.tema", "claro"]
        app.launch()
        let config = boton("Configuración")
        XCTAssertTrue(config.waitForExistence(timeout: 30))
        config.tap(); sleep(2)
        boton("Fondos").tap(); sleep(2)
        boton("Crear el primer fondo").tap(); sleep(2)
        let campos = app.textFields
        XCTAssertTrue(campos.element(boundBy: 0).waitForExistence(timeout: 5))
        campos.element(boundBy: 0).tap(); app.typeText("Fondo Misiones")
        app.buttons["Restringido"].firstMatch.tap()
        campos.element(boundBy: 2).tap(); app.typeText("500")
        app.buttons["Guardar"].tap(); sleep(2)
        foto("ipad-fondo-1-creado")

        let fila = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Presupuesto")).allElementsBoundByIndex
            .first { $0.frame.minX < 200 }
        XCTAssertNotNil(fila, "### no hay fila «Presupuesto» en la barra lateral del iPad")
        fila?.tap(); sleep(3)
        boton("Empezar en blanco").tap(); sleep(3)
        for n in 0..<2 {
            boton("Categoría").tap(); sleep(1)
            if !app.collectionViews.firstMatch.exists { boton("Categoría").tap(); sleep(1) }
            app.collectionViews.buttons.element(boundBy: n).tap(); sleep(2)
            let campo = app.textFields.element(boundBy: n)
            XCTAssertTrue(campo.waitForExistence(timeout: 5), "### la tabla sin el campo del año")
            campo.tap(); app.typeText(n == 0 ? "24000" : "6000")
        }
        app.staticTexts["Gastos"].firstMatch.tap(); sleep(2)
        foto("ipad-fondo-2-columna")
        XCTAssertTrue(texto("Fondo").exists, "### la tabla sin la cabecera «Fondo»")
        try? app.debugDescription.write(toFile: (ProcessInfo.processInfo.environment["TAMIO_FOTOS"] ?? "/tmp") + "/ipad-fondo-arbol.txt",
                                        atomically: true, encoding: .utf8)
        let menu = app.buttons.matching(NSPredicate(format: "label == %@", "Fondo general")).element(boundBy: 1)
        XCTAssertTrue(menu.exists, "### la segunda línea sin el menú «Fondo general»")
        menu.tap(); sleep(1)
        foto("ipad-fondo-3-menu")
        app.buttons["Fondo Misiones"].firstMatch.tap(); sleep(2)
        foto("ipad-fondo-4-elegido")
        boton("Aprobar").tap(); sleep(2)
        let aprobar = app.buttons.matching(NSPredicate(format: "label == %@", "Aprobar")).firstMatch
        bajarHasta(aprobar)
        aprobar.tap(); sleep(3)
        foto("ipad-fondo-5-tras-aprobar")
        // ¿El editor sigue editable con el presupuesto ya aprobado? Se cambia
        // la cifra de la segunda línea sin reabrir y se mira P1.
        let campo2 = app.textFields.element(boundBy: 1)
        if campo2.exists && campo2.isEnabled {
            campo2.tap(); sleep(1)
            campo2.press(forDuration: 1.2); sleep(1)
            if app.menuItems["Select All"].exists { app.menuItems["Select All"].tap() }
            app.typeText("7000"); sleep(2)
            app.staticTexts["Gastos"].firstMatch.tap(); sleep(2)
            foto("ipad-fondo-6-editado-aprobado")
        }
        let volver = app.navigationBars.buttons["BackButton"].exists
            ? app.navigationBars.buttons["BackButton"] : app.navigationBars.buttons.element(boundBy: 1)
        volver.tap(); sleep(3)
        foto("ipad-fondo-7-p1")
        XCTAssertTrue(texto("· Fondo Misiones").exists, "### P1 del iPad sin el grupo del fondo")
    }
}
