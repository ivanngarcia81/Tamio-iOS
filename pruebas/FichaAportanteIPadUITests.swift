import XCTest

/// **La ficha del aportante en el iPad con el handoff 7 (4k y 4l) · 15-oct.**
/// Solo navega: abre Aportantes, toca a cada persona de `NOMBRES` y se para
/// en su Resumen (y en Aportes, la primera) para que el shell dispare
/// `xcrun simctl io <udid> screenshot` en cada `MARCA:`.
///
/// Con la maqueta (`TEST_RUNNER_MAQUETA=1`, que lanza con `-modoRevision YES`)
/// salen los casos que la Iglesia de prueba no tiene: mensual al día
/// (Jorge), mensual atrasado (Sofía), semanal atrasado (Javier) y ocasional
/// (Lucía). Sin ella, la sesión de la Iglesia de prueba (Marcos Rios,
/// ocasional con aportes de verdad).
///
/// `TEST_RUNNER_NOMBRES="Jorge,Sofía" pruebas/aparato.sh <udid-del-iPad> -only-testing:PruebasUIAparato/FichaAportanteIPadUITests`
final class FichaAportanteIPadUITests: XCTestCase {

    var app: XCUIApplication!
    private var entorno: [String: String] { ProcessInfo.processInfo.environment }

    override func setUpWithError() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "solo iPad")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .landscapeLeft
        app = XCUIApplication()
        var args = ["-prefs.bienvenidaVista", "1", "-bloqueo.biometrico", "NO",
                    "-prefs.iglesiaConfigurada", "YES", "-prefs.traerDatosOfrecido", "YES",
                    "-AppleLanguages", "(\(entorno["IDIOMA"] ?? "es"))",
                    "-AppleLocale", entorno["IDIOMA"] == "en" ? "en_US" : "es_US"]
        if entorno["MAQUETA"] == "1" { args += ["-modoRevision", "YES"] }
        app.launchArguments = args
        app.launch()
    }

    private func parada(_ nombre: String, segundos: Double = 3) {
        print("MARCA: \(nombre)")
        fflush(stdout)
        Thread.sleep(forTimeInterval: segundos)
    }

    func testRecorrerFichas() {
        let es = entorno["IDIOMA"] != "en"
        let seccion = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@",
                                                       es ? "Aportantes" : "Givers")).firstMatch
        XCTAssertTrue(seccion.waitForExistence(timeout: 30), "no está Aportantes en la barra lateral")
        parada("arranque", segundos: 6)
        seccion.tap()

        let nombres = (entorno["NOMBRES"] ?? "Marcos").split(separator: ",").map(String.init)
        for (i, nombre) in nombres.enumerated() {
            let fila = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", nombre, ", ")).firstMatch
            // Las filas bajo el pliegue no están en el árbol: un deslizamiento.
            // Las filas bajo el pliegue no están en el árbol: se busca por nombre.
            let buscador = app.textFields.matching(NSPredicate(format: "placeholderValue BEGINSWITH %@",
                                                                 es ? "Buscar por" : "Search by")).firstMatch
            if !fila.waitForExistence(timeout: 4), buscador.exists {
                buscador.tap()
                buscador.typeText(nombre + "\n")
            }
            guard fila.waitForExistence(timeout: 8) else {
                print("QA-AVISO: no está «\(nombre)» en la lista")
                print(app.debugDescription)
                continue
            }
            fila.tap()
            parada("ficha-\(i + 1)-resumen")
            if i == 0 {
                let aportes = app.buttons[es ? "Aportes" : "Giving"].firstMatch
                if aportes.waitForExistence(timeout: 5) {
                    aportes.tap()
                    parada("ficha-\(i + 1)-aportes")
                    app.buttons[es ? "Resumen" : "Summary"].firstMatch.tap()
                }
            }
        }
    }
}
