import XCTest

/// **Por revisar en el iPad con el handoff 7 (4m) · 15-oct.** Solo navega:
/// abre Por revisar desde la barra lateral, se para en el asunto elegido y en
/// la bandeja de Archivados para que el shell dispare `simctl io screenshot`.
/// No aprueba ni devuelve nada.
///
/// `pruebas/aparato.sh <udid-del-iPad> -only-testing:PruebasUIAparato/RevisarIPadUITests`
final class RevisarIPadUITests: XCTestCase {

    var app: XCUIApplication!

    override func setUpWithError() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "solo iPad")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .landscapeLeft
        app = XCUIApplication()
        var args = ["-prefs.bienvenidaVista", "1", "-bloqueo.biometrico", "NO",
                    "-prefs.iglesiaConfigurada", "YES", "-prefs.traerDatosOfrecido", "YES",
                    "-AppleLanguages", "(es)", "-AppleLocale", "es_US"]
        if ProcessInfo.processInfo.environment["MAQUETA"] == "1" { args += ["-modoRevision", "YES"] }
        app.launchArguments = args
        app.launch()
    }

    private func parada(_ nombre: String, segundos: Double = 3) {
        print("MARCA: \(nombre)")
        fflush(stdout)
        Thread.sleep(forTimeInterval: segundos)
    }

    func testRecorrerBandeja() {
        let seccion = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Por revisar'")).firstMatch
        XCTAssertTrue(seccion.waitForExistence(timeout: 30), "no está Por revisar en la barra lateral")
        parada("arranque", segundos: 6)
        seccion.tap()
        parada("pendientes")
        // Los demás asuntos de la lista, uno por uno (hasta tres).
        let filas = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Folio' OR label CONTAINS 'Falta firma' OR label CONTAINS 'Archivado'"))
        for i in 1..<min(3, filas.count) {
            filas.element(boundBy: i).tap()
            parada("asunto-\(i + 1)")
        }
        let archivados = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Archivados'")).firstMatch
        if archivados.waitForExistence(timeout: 5) {
            archivados.tap()
            parada("archivados")
        } else {
            print("QA-AVISO: no está el segmento Archivados")
        }
    }
}
