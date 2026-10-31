import XCTest

/// **«Importar movimientos (CSV)…» de punta a punta en el iPhone**, con la
/// maqueta (`-modoRevision YES`: los movimientos, la importación y el corte se
/// quedan en memoria; nada sube).
///
/// Necesita `pruebas/libreta-prueba.csv` en «En mi iPhone» del simulador
/// (copiarlo a la carpeta `File Provider Storage` del AppGroup de Archivos):
/// una libreta con Entradas y Salidas, una categoría que Tamio no tiene
/// («Luz»), los músicos dos domingos seguidos y una fila mala. Deja capturas
/// en `TAMIO_FOTOS` (o /tmp).
final class ImportarMovimientosUITests: XCTestCase {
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

    private func toque(_ dx: CGFloat, _ dy: CGFloat) {
        app.coordinate(withNormalizedOffset: CGVector(dx: dx, dy: dy)).tap()
    }

    private func boton(_ prefijo: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", prefijo)).firstMatch
    }

    private func bajarHasta(_ e: XCUIElement, veces: Int = 6) {
        for _ in 0..<veces where !(e.exists && e.isHittable) { app.swipeUp(velocity: .slow); sleep(1) }
    }

    func testImportarYDeshacer() {
        app.launchArguments += ["-modoRevision", "YES", "-bloqueo.biometrico", "NO",
                                "-prefs.idioma", "espanol", "-prefs.tema", "claro"]
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Ajustes"].waitForExistence(timeout: 30))
        app.tabBars.buttons["Ajustes"].tap(); sleep(2)
        let datos = boton("Datos")
        bajarHasta(datos)
        datos.tap(); sleep(2)
        foto("mov-0-datos")

        let importar = boton("Importar movimientos")
        bajarHasta(importar)
        XCTAssertTrue(importar.exists, "### no hay «Importar movimientos (CSV)…» en Ajustes › Datos")
        importar.tap(); sleep(3)

        // El selector de Archivos es de otro proceso: se busca por nombre.
        toque(0.5, 0.176); sleep(1)
        app.typeText("libreta-prueba")
        sleep(3)
        toque(0.176, 0.398); sleep(4)
        let continuar = app.buttons["Continuar"].firstMatch
        XCTAssertTrue(continuar.waitForExistence(timeout: 8), "### elegir el CSV no llevó a las columnas")
        foto("mov-1-columnas")
        continuar.tap(); sleep(3)
        foto("mov-2-revisar")

        // 5 que entran (1 ingreso, 4 gastos), 1 fila mala.
        XCTAssertTrue(app.staticTexts["+$1,250.00"].exists || app.staticTexts["+$1.250,00"].exists
                      || app.staticTexts.matching(NSPredicate(format: "label CONTAINS '1,250.00' OR label CONTAINS '1.250,00'")).count > 0,
                      "### el resumen no enseña la entrada de 1,250")
        app.swipeUp(velocity: .slow); sleep(1)
        foto("mov-3-revisar-abajo")
        XCTAssertTrue(app.staticTexts["Luz"].exists || app.buttons.matching(NSPredicate(format: "label CONTAINS 'Luz'")).count > 0,
                      "### «Luz» no sale entre las categorías que Tamio no tiene")
        app.swipeUp(velocity: .slow); sleep(1)
        foto("mov-4-revisar-fondo")

        let importarN = boton("Importar 5 movimientos")
        XCTAssertTrue(importarN.waitForExistence(timeout: 5), "### no hay «Importar 5 movimientos»")
        importarN.tap()
        let listo = app.buttons["Listo"].firstMatch
        XCTAssertTrue(listo.waitForExistence(timeout: 30), "### no llegó al «Hecho»")
        sleep(1)
        foto("mov-5-hecho")
        XCTAssertTrue(app.staticTexts["5 movimientos registrados"].exists, "### el título del Hecho no dice 5")
        listo.tap(); sleep(2)

        // La importación en la lista, con su «Deshacer».
        let deshacer = app.buttons["Deshacer"].firstMatch
        bajarHasta(deshacer)
        foto("mov-6-lista")
        XCTAssertTrue(deshacer.exists, "### la importación no sale en Ajustes › Datos con «Deshacer»")
        deshacer.tap(); sleep(1)
        foto("mov-7-confirmar")
        let confirmar = boton("Dar de baja 5")
        XCTAssertTrue(confirmar.waitForExistence(timeout: 5), "### no pregunta antes de deshacer")
        confirmar.tap(); sleep(3)
        foto("mov-8-deshecha")
        XCTAssertTrue(app.staticTexts["Deshecha"].waitForExistence(timeout: 10), "### no quedó marcada como deshecha")
    }
    // MARK: - Contra el servidor

    /// **Escriben en la Iglesia de prueba de verdad**, así que solo corren si
    /// se piden: `TEST_RUNNER_TAMIO_SERVIDOR=1`. Importa
    /// `pruebas/servidor-prueba.csv` (tres movimientos «PRUEBA … importada»
    /// de este mes, categorías del catálogo: ni apertura ni categorías nuevas)
    /// y espera a que suba. Lo que llegó se mira con SQL; después se corre
    /// `testDeshacerContraElServidor` y se vuelve a mirar.
    private func conSesion() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["TAMIO_SERVIDOR"] == "1",
                          "escribe en el servidor: TEST_RUNNER_TAMIO_SERVIDOR=1")
        app.launchArguments += ["-bloqueo.biometrico", "NO", "-prefs.idioma", "espanol", "-prefs.tema", "claro"]
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Ajustes"].waitForExistence(timeout: 30))
        app.tabBars.buttons["Ajustes"].tap(); sleep(2)
        let datos = boton("Datos")
        bajarHasta(datos)
        datos.tap(); sleep(2)
    }

    func testImportarContraElServidor() throws {
        try importarContraElServidor("servidor-prueba", conApertura: false)
    }

    /// `pruebas/servidor-apertura.csv`: enero y febrero de 2024, antes del
    /// primer movimiento de la Iglesia de prueba (3-mar-2024). Con la apertura
    /// en $5,000.00 (puesta antes por SQL) se ofrece ajustarla a $5,250.00, y
    /// la importación sube con `ajuste_apertura` = 25000. Deshacer:
    /// `testDeshacerContraElServidor`, que debe dejarla otra vez en 5,000.
    func testImportarConAperturaContraElServidor() throws {
        try importarContraElServidor("servidor-apertura", conApertura: true)
    }

    private func importarContraElServidor(_ archivo: String, conApertura: Bool) throws {
        try conSesion()
        let importar = boton("Importar movimientos")
        bajarHasta(importar)
        importar.tap(); sleep(3)
        toque(0.5, 0.176); sleep(1)
        app.typeText(archivo)
        sleep(3)
        toque(0.176, 0.398); sleep(4)
        let continuar = app.buttons["Continuar"].firstMatch
        XCTAssertTrue(continuar.waitForExistence(timeout: 8), "### elegir el CSV no llevó a las columnas")
        continuar.tap(); sleep(3)
        foto("srv-1-revisar")
        if conApertura {
            let ajuste = app.descendants(matching: .any)
                .matching(NSPredicate(format: "label CONTAINS %@", "$5,000.00 → $5,250.00")).firstMatch
            bajarHasta(ajuste)
            foto("srv-1b-apertura")
            XCTAssertTrue(ajuste.exists, "### no ofrece ajustar la apertura de $5,000.00 a $5,250.00")
        }
        let importarN = boton("Importar 3 movimientos")
        XCTAssertTrue(importarN.waitForExistence(timeout: 5), "### no hay «Importar 3 movimientos»")
        importarN.tap()
        let listo = app.buttons["Listo"].firstMatch
        XCTAssertTrue(listo.waitForExistence(timeout: 60), "### no llegó al «Hecho»")
        foto("srv-2-hecho")
        listo.tap(); sleep(2)
        foto("srv-3-lista")
    }

    func testDeshacerContraElServidor() throws {
        try conSesion()
        let deshacer = app.buttons["Deshacer"].firstMatch
        bajarHasta(deshacer)
        foto("srv-3b-antes-de-deshacer")
        XCTAssertTrue(deshacer.waitForExistence(timeout: 10), "### no hay importación que deshacer")
        deshacer.tap(); sleep(1)
        let confirmar = boton("Dar de baja 3")
        XCTAssertTrue(confirmar.waitForExistence(timeout: 5), "### no pregunta antes de deshacer")
        confirmar.tap()
        XCTAssertTrue(app.staticTexts["Deshecha"].waitForExistence(timeout: 60), "### no quedó deshecha")
        sleep(5)
        foto("srv-4-deshecha")
    }
}
