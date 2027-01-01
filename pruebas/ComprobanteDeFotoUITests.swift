import XCTest

/// **El comprobante desde Fotos · 27-oct.** «Adjuntar comprobante» solo abría
/// Archivos, y mucha gente guarda el recibo como foto (Iván). Ahora pregunta
/// de dónde: cámara (donde la hay), Fotos o Archivos.
///
/// Corre con la maqueta (`-modoRevision YES`: el almacén de comprobantes se
/// simula y nada sube). Elige la primera foto del carrete del simulador y mira
/// que la hoja de alta diga «Foto del recibo.jpg». Deja capturas en
/// `TAMIO_FOTOS` (o /tmp).
final class ComprobanteDeFotoUITests: XCTestCase {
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

    private func abrirGastoNuevo() {
        app.launchArguments += ["-modoRevision", "YES", "-bloqueo.biometrico", "NO",
                                "-prefs.idioma", "espanol", "-prefs.tema", "claro"]
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Tesorería"].waitForExistence(timeout: 30))
        app.tabBars.buttons["Tesorería"].tap()
        sleep(2)
        let movimientos = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Movimientos'")).firstMatch
        XCTAssertTrue(movimientos.waitForExistence(timeout: 6), "### no hay fila Movimientos")
        movimientos.tap()
        sleep(2)
        // La lista abre en Ingresos; el gasto es lo que pidió Iván.
        let gastos = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Gastos'")).firstMatch
        if gastos.exists { gastos.tap(); sleep(1) }
        let nuevo = app.buttons["Nuevo"]
        XCTAssertTrue(nuevo.waitForExistence(timeout: 6), "### no hay botón Nuevo")
        nuevo.tap()
        sleep(2)
    }

    func testAdjuntarDesdeFotos() {
        abrirGastoNuevo()
        let adjuntar = app.buttons["Adjuntar comprobante"]
        // Por encima del teclado, que sale solo al abrir el alta: `swipeUp` lo
        // arrastra a él y la hoja no se mueve.
        for _ in 0..<8 where !(adjuntar.exists && adjuntar.isHittable) {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.5))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.22)))
            sleep(1)
        }
        XCTAssertTrue(adjuntar.waitForExistence(timeout: 5), "### no hay «Adjuntar comprobante»")
        adjuntar.tap()
        sleep(1)
        foto("comprobante-1-dialogo")

        XCTAssertTrue(app.buttons["Buscar en Archivos"].exists, "### falta Archivos")
        let fotos = app.buttons["Elegir de Fotos"]
        XCTAssertTrue(fotos.exists, "### falta Fotos")
        fotos.tap()
        // La primera vez el carrete se queda unos segundos en «Loading…».
        _ = app.buttons["Collections"].waitForExistence(timeout: 30)
        sleep(2)
        foto("comprobante-2-carrete")

        // El carrete corre fuera de la app y `app.images.firstMatch` cae en el
        // menú de ordenar: se toca la primera celda de la cuadrícula por
        // posición (bajo el aviso de «Private Access to Photos»).
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.17, dy: 0.40)).tap()
        sleep(4)
        foto("comprobante-3-adjunto")

        XCTAssertTrue(app.buttons["Foto del recibo.jpg"].waitForExistence(timeout: 10),
                      "### la hoja no dice «Foto del recibo.jpg»")
    }
}
