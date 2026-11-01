import XCTest

/// **Hecha y Desmarcar en la Agenda del iPhone · 22-oct.** Un círculo al final
/// de cada actividad (Iván lo eligió): un toque la marca hecha, otro la
/// desmarca. Antes solo se podía abriendo la ficha y cambiando el Estado.
///
/// Corre con la maqueta (`-modoRevision YES`, guarda en memoria). Deja capturas
/// en `TAMIO_FOTOS` (o /tmp), también con la letra «Muy grande» de Tamio.
final class AgendaHechaTelefonoUITests: XCTestCase {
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

    private func botones(_ etiqueta: String) -> XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "label == %@", etiqueta))
    }

    /// Tocable y por encima de la barra de pestañas, que tapa la última fila.
    private func aLaVista(_ e: XCUIElement) -> Bool {
        e.exists && e.isHittable && e.frame.maxY < app.tabBars.firstMatch.frame.minY
    }

    private func abrirAgenda(_ extra: [String] = []) {
        app.launchArguments += ["-modoRevision", "YES", "-bloqueo.biometrico", "NO",
                                "-prefs.idioma", "espanol", "-prefs.tema", "claro"] + extra
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Secretaría"].waitForExistence(timeout: 30))
        app.tabBars.buttons["Secretaría"].tap()
        sleep(2)
        let mosaico = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Agenda'")).firstMatch
        for _ in 0..<4 where !(mosaico.exists && mosaico.isHittable) { app.swipeUp(); sleep(1) }
        mosaico.tap()
        sleep(3)
    }

    func testMarcarYDesmarcarDesdeLaLista() {
        abrirAgenda()
        botones("Lista").firstMatch.tap()
        sleep(2)
        foto("agenda-lista-antes")

        XCTAssertGreaterThan(botones("Marcar como hecha").count + botones("Desmarcar").count, 0,
                             "### la lista no tiene círculos")

        // Marcar la primera que falta.
        // La primera por hacer puede quedar bajo la barra de pestañas: se baja
        // hasta tenerla a la vista. Los conteos se toman ya ahí, que la lista
        // es perezosa y cuenta lo que ha dibujado.
        let marcar = botones("Marcar como hecha").firstMatch
        XCTAssertTrue(marcar.waitForExistence(timeout: 5), "### no hay ninguna por hacer")
        for _ in 0..<5 where !(marcar.isHittable && marcar.frame.maxY < app.tabBars.firstMatch.frame.minY) {
            app.swipeUp(velocity: .slow); sleep(1)
        }
        let pendientes = botones("Marcar como hecha").count
        let hechas = botones("Desmarcar").count
        foto("agenda-lista-antes-de-tocar")
        let alto = marcar.frame.midY
        marcar.tap()
        sleep(2)
        foto("agenda-lista-marcada")
        // La fila no se mueve bajo el dedo: en su sitio sale ahora «Desmarcar».
        XCTAssertTrue(botones("Desmarcar").allElementsBoundByIndex.contains { abs($0.frame.midY - alto) < 2 },
                      "### al marcarla, la actividad cambió de sitio")
        XCTAssertEqual(botones("Desmarcar").count, hechas + 1, "### el toque no la marcó hecha")
        XCTAssertEqual(botones("Marcar como hecha").count, pendientes - 1)

        // Y deshacerlo: vuelve a como estaba.
        print("QA-AGENDA lista: \(pendientes) por hacer, \(hechas) hechas")
        let desmarcar = botones("Desmarcar").allElementsBoundByIndex
            .last { $0.isHittable && $0.frame.maxY < app.tabBars.firstMatch.frame.minY }
        XCTAssertNotNil(desmarcar, "### no hay ninguna hecha a la vista")
        desmarcar?.tap()
        sleep(2)
        foto("agenda-lista-desmarcada")
        XCTAssertEqual(botones("Desmarcar").count, hechas, "### Desmarcar no la devolvió")
        XCTAssertEqual(botones("Marcar como hecha").count, pendientes)

        // Tocar la fila (no el círculo) sigue abriendo la ficha.
        let fila = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Revisar bandeja'")).firstMatch
        if fila.waitForExistence(timeout: 3) {
            fila.tap()
            sleep(2)
            foto("agenda-lista-ficha")
            XCTAssertTrue(app.buttons["Cancelar"].waitForExistence(timeout: 5)
                          || app.navigationBars.buttons.count > 0,
                          "### tocar la fila no abrió la ficha")
        }
    }

    func testSemanaYLetraMuyGrande() {
        abrirAgenda(["-prefs.tamano", "muyGrande"])
        // El 23 se abre desde el MES, que siempre lo tiene, y al volver se pasa
        // a Semana, que enseña la semana del día elegido. Buscarlo en Semana
        // solo funcionaba la semana del 23: el 1-nov la semana era del 1 al 7
        // y la prueba salía roja sin que la app hubiera cambiado.
        botones("Mes").firstMatch.tap()
        sleep(2)
        // Un día con actividades: en la maqueta, el 23 tiene dos. Tocarlo
        // abre el día entero, con la tarjeta grande.
        let dia23 = app.buttons.matching(NSPredicate(format: "label CONTAINS '23'")).firstMatch
        if dia23.waitForExistence(timeout: 3) { dia23.tap(); sleep(3) }
        foto("agenda-dia-muygrande")
        XCTAssertGreaterThan(botones("Marcar como hecha").count + botones("Desmarcar").count, 0,
                             "### el día abierto no tiene círculos")
        // De vuelta, la semana enseña ese día con las tarjetas compactas.
        app.navigationBars.buttons.element(boundBy: 0).tap()
        sleep(2)
        botones("Semana").firstMatch.tap()
        sleep(2)
        foto("agenda-semana-muygrande")
        XCTAssertGreaterThan(botones("Marcar como hecha").count + botones("Desmarcar").count, 0,
                             "### la semana no tiene círculos")
        botones("Lista").firstMatch.tap()
        sleep(2)
        foto("agenda-lista-muygrande")
        XCTAssertGreaterThan(botones("Marcar como hecha").count + botones("Desmarcar").count, 0,
                             "### con letra muy grande no salen los círculos")
    }

    /// **Una actividad sin hora se queda sin hora** (22-oct). La hoja le ponía
    /// la de ese momento y guardar la dejaba escrita. «Revisar bandeja» de la
    /// maqueta no tiene hora: se abre, se guarda sin tocar nada, se vuelve a
    /// abrir y sigue «Sin hora»; «Añadir hora» trae los selectores.
    func testActividadSinHoraSeQuedaSinHora() {
        abrirAgenda()
        botones("Lista").firstMatch.tap()
        sleep(2)
        let fila = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Revisar bandeja'")).firstMatch
        for _ in 0..<5 where !aLaVista(fila) { app.swipeUp(velocity: .slow); sleep(1) }
        XCTAssertTrue(fila.exists, "### no está «Revisar bandeja»")
        fila.tap()
        sleep(2)
        foto("agenda-sin-hora-hoja")
        XCTAssertTrue(app.staticTexts["Sin hora"].waitForExistence(timeout: 5), "### la hoja no dice «Sin hora»")
        XCTAssertFalse(app.datePickers["Hora inicio"].exists, "### la hoja inventa una hora de inicio")

        app.buttons["Guardar"].tap()
        sleep(2)
        let otraVez = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Revisar bandeja'")).firstMatch
        for _ in 0..<5 where !aLaVista(otraVez) { app.swipeUp(velocity: .slow); sleep(1) }
        otraVez.tap()
        sleep(2)
        XCTAssertTrue(app.staticTexts["Sin hora"].waitForExistence(timeout: 5),
                      "### guardar sin tocar nada le puso hora")

        app.buttons["Añadir hora"].tap()
        sleep(1)
        foto("agenda-sin-hora-anadida")
        XCTAssertTrue(app.datePickers.firstMatch.exists, "### «Añadir hora» no trajo los selectores")
        app.buttons["Cancelar"].tap()
    }
}
