import XCTest

/// **La ficha de un ingreso o un gasto en el iPad con el handoff 7 (4i y 4j)
/// · 15-oct.** Solo navega: abre Ingresos o Gastos desde la barra lateral,
/// toca la fila de cada folio de `FOLIOS` («i24,g84,g85»: i = ingreso,
/// g = gasto) y se para para que el shell dispare `simctl io screenshot`.
///
/// Con la sesión de la Iglesia de prueba: el corte, el depósito y el banco
/// salen de su base, y la maqueta no los tiene.
///
/// `TEST_RUNNER_FOLIOS="i24,g84" pruebas/aparato.sh <udid-del-iPad> -only-testing:PruebasUIAparato/FichaMovimientoIPadUITests`
final class FichaMovimientoIPadUITests: XCTestCase {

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

    func testRecorrerFichas() {
        let ingresos = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Ingresos'")).firstMatch
        XCTAssertTrue(ingresos.waitForExistence(timeout: 30), "no está Ingresos en la barra lateral")
        parada("arranque", segundos: 6)
        let gastos = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Gastos'")).firstMatch

        let folios = (entorno["FOLIOS"] ?? "i24,g84").split(separator: ",").map(String.init)
        for codigo in folios {
            let esIngreso = codigo.hasPrefix("i")
            let folio = String(codigo.dropFirst())
            (esIngreso ? ingresos : gastos).tap()
            Thread.sleep(forTimeInterval: 1.5)
            // `MES=Septiembre` para los folios de otro mes: el filtro abre en
            // el mes en curso.
            if let mes = entorno["MES"] {
                app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Octubre'")).firstMatch.tap()
                let opcion = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", mes)).firstMatch
                if opcion.waitForExistence(timeout: 4) { opcion.tap() } else { print("QA-AVISO: no está el mes \(mes)") }
                Thread.sleep(forTimeInterval: 1.5)
            }
            let fila = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Folio \(folio),")).firstMatch
            guard fila.waitForExistence(timeout: 10) else {
                print("QA-AVISO: no está el folio \(folio)")
                print(app.debugDescription)
                continue
            }
            fila.tap()
            parada("ficha-\(codigo)")
        }
    }
}
