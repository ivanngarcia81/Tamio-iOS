import XCTest

/// **La segunda firma no deja ver el total · 23-oct.** En el iPad la hoja salía
/// en el centro y detrás seguían a la vista el total del corte (arriba a la
/// derecha del detalle) y el de su tarjeta en la lista: quien vuelve a contar
/// podía copiarlo. Iván lo vio en su iPad con un corte de $1,000. Ahora se abre
/// a pantalla entera.
///
/// Con la hoja abierta no puede haber a la vista ningún texto con una cifra en
/// dólares: la hoja no enseña ninguna hasta «Comprobar».
///
/// Corre con la maqueta (`-modoRevision YES`). Deja capturas en `TAMIO_FOTOS`
/// (o /tmp).
final class SegundaFirmaTapaElTotalUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = true
    }

    private let app = XCUIApplication()

    private func foto(_ nombre: String) {
        let dir = ProcessInfo.processInfo.environment["TAMIO_FOTOS"] ?? "/tmp"
        try? XCUIScreen.main.screenshot().pngRepresentation
            .write(to: URL(fileURLWithPath: "\(dir)/\(nombre).png"))
    }

    /// Los textos con una cifra en dólares que se pueden ver ahora mismo.
    private func cifrasALaVista() -> [String] {
        app.staticTexts.allElementsBoundByIndex
            .filter { $0.label.contains("$") && $0.isHittable }
            .map(\.label)
    }

    func testConLaHojaAbiertaNoSeVeNingunTotal() {
        app.launchArguments += ["-modoRevision", "YES", "-bloqueo.biometrico", "NO",
                                "-prefs.idioma", "espanol", "-prefs.tema", "claro",
                                "-prefs.bienvenidaVista", "YES"]
        app.launch()
        sleep(3)

        if UIDevice.current.userInterfaceIdiom == .pad {
            let seccion = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Depósitos'")).firstMatch
            if !(seccion.exists && seccion.isHittable) {
                app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'sidebar' OR label CONTAINS[c] 'barra lateral'"))
                    .firstMatch.tap()
                sleep(1)
            }
            XCTAssertTrue(seccion.waitForExistence(timeout: 10), "### no está Depósitos en la barra")
            seccion.tap()
        } else {
            XCTAssertTrue(app.tabBars.buttons["Tesorería"].waitForExistence(timeout: 30))
            app.tabBars.buttons["Tesorería"].tap()
            sleep(2)
            let mosaico = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Depósitos'")).firstMatch
            for _ in 0..<4 where !(mosaico.exists && mosaico.isHittable) { app.swipeUp(); sleep(1) }
            mosaico.tap()
        }
        sleep(3)

        // Un corte pendiente: en el iPad puede venir ya elegido; en el iPhone
        // hay que abrirlo.
        let pedir = app.buttons["Segunda firma"]
        if !pedir.waitForExistence(timeout: 3) {
            let corte = app.descendants(matching: .any)
                .matching(NSPredicate(format: "label CONTAINS 'domingo 6'")).firstMatch
            if corte.waitForExistence(timeout: 5) { corte.tap(); sleep(3) }
            for _ in 0..<4 where !(pedir.exists && pedir.isHittable) { app.swipeUp(); sleep(1) }
        }
        // Sin exigir `isHittable`: en el iPad el botón queda bajo el pliegue
        // de la columna de detalle y XCUITest lo alcanza solo al tocarlo.
        XCTAssertTrue(pedir.exists, "### no está el botón «Segunda firma»")
        XCTAssertFalse(cifrasALaVista().isEmpty, "### antes de abrir la hoja no se ve ninguna cifra: la prueba no mide nada")
        foto("segunda-firma-antes")

        pedir.tap()
        sleep(2)
        XCTAssertTrue(app.navigationBars["Segunda firma"].waitForExistence(timeout: 5), "### no se abrió la hoja")
        foto("segunda-firma-abierta")
        let vistas = cifrasALaVista()
        XCTAssertTrue(vistas.isEmpty, "### con la hoja abierta se ve: \(vistas.joined(separator: " · "))")

        app.buttons["Cancelar"].tap()
        sleep(2)
        XCTAssertTrue(pedir.waitForExistence(timeout: 5), "### Cancelar no devolvió al corte")
    }
}
