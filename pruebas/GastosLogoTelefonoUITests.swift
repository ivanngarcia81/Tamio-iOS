import XCTest

/// **El logo de Plaid en las tarjetas de Gastos del teléfono · 15-oct.** Solo
/// navega: Tesorería › Movimientos › Gastos y se para para la captura. Con la
/// sesión de la Iglesia de prueba (Walmart y E-ZPass tienen línea con logo).
final class GastosLogoTelefonoUITests: XCTestCase {

    var app: XCUIApplication!

    override func setUpWithError() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "solo teléfono")
        continueAfterFailure = true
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

    func testGastos() {
        let tesoreria = app.tabBars.buttons["Tesorería"]
        XCTAssertTrue(tesoreria.waitForExistence(timeout: 30), "no está la pestaña Tesorería")
        parada("arranque", segundos: 6)
        tesoreria.tap()
        let movimientos = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Movimientos'")).firstMatch
        XCTAssertTrue(movimientos.waitForExistence(timeout: 8), "no está Movimientos")
        movimientos.tap()
        let gastos = app.buttons.matching(NSPredicate(format: "label == 'Gastos'")).firstMatch
        if gastos.waitForExistence(timeout: 6) { gastos.tap() }
        parada("gastos", segundos: 4)
    }
}
