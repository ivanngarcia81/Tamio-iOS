import XCTest

/// **El Registro en el iPad con el handoff 7 (4n) · 15-oct.** Solo navega:
/// abre Registro desde la barra lateral y toca la primera fila que lleve cada
/// cápsula de `CAPSULAS` («Segunda firma,Eliminado,Salió de la caja»), y se
/// para para que el shell dispare `simctl io screenshot`.
///
/// `TEST_RUNNER_CAPSULAS="Segunda firma" pruebas/aparato.sh <udid-del-iPad> -only-testing:PruebasUIAparato/RegistroIPadUITests`
final class RegistroIPadUITests: XCTestCase {

    var app: XCUIApplication!
    private var entorno: [String: String] { ProcessInfo.processInfo.environment }

    override func setUpWithError() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "solo iPad")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .landscapeLeft
        app = XCUIApplication()
        app.launchArguments = ["-prefs.bienvenidaVista", "1", "-bloqueo.biometrico", "NO",
                               "-prefs.iglesiaConfigurada", "YES", "-prefs.traerDatosOfrecido", "YES",
                               "-AppleLanguages", "(es)", "-AppleLocale", "es_US"]
        app.launch()
    }

    private func parada(_ nombre: String, segundos: Double = 3) {
        print("MARCA: \(nombre)")
        fflush(stdout)
        Thread.sleep(forTimeInterval: segundos)
    }

    func testRecorrerRegistro() {
        // «Registro» a secas: «Registro de servicios» también empieza así.
        let seccion = app.buttons.matching(NSPredicate(format: "label == 'Registro' OR label BEGINSWITH 'Registro,'")).firstMatch
        XCTAssertTrue(seccion.waitForExistence(timeout: 30), "no está Registro en la barra lateral")
        parada("arranque", segundos: 6)
        seccion.tap()
        parada("lista")

        let capsulas = (entorno["CAPSULAS"] ?? "Segunda firma,Eliminado").split(separator: ",").map(String.init)
        for (i, capsula) in capsulas.enumerated() {
            let fila = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", capsula)).firstMatch
            guard fila.waitForExistence(timeout: 8) else {
                print("QA-AVISO: no hay fila con «\(capsula)»")
                print(app.debugDescription)
                continue
            }
            fila.tap()
            parada("ficha-\(i + 1)")
        }
    }
}
