import XCTest

/// **El handoff 8 en el teléfono · 15-oct.** Recorre las cuatro pantallas
/// rediseñadas —el Registro (6a) y su entrada (7a), Depósitos (7b) y Por
/// revisar (7c)— con una `MARCA:` en cada parada para que `capturar.sh`
/// fotografíe. Solo navega y desliza: no aprueba, no edita y no escribe nada.
///
/// `IDIOMA=en` la corre en inglés; el tema lo pone quien la lanza con
/// `simctl ui`. Desde `xcodebuild`, con el prefijo `TEST_RUNNER_`.
final class Handoff8TelefonoUITests: XCTestCase {

    var app: XCUIApplication!
    private var en: Bool { ProcessInfo.processInfo.environment["IDIOMA"] == "en" }
    private func t(_ es: String, _ en: String) -> String { self.en ? en : es }

    override func setUpWithError() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "solo iPhone")
        continueAfterFailure = true
        app = XCUIApplication()
        app.launchArguments = ["-prefs.bienvenidaVista", "1", "-bloqueo.biometrico", "NO",
                               "-prefs.iglesiaConfigurada", "YES", "-prefs.traerDatosOfrecido", "YES",
                               "-prefs.idioma", en ? "ingles" : "espanol",
                               "-AppleLanguages", en ? "(en-US)" : "(es-MX)",
                               "-AppleLocale", en ? "en_US" : "es_MX"]
        app.launch()
        sleep(4)
    }

    private func parada(_ nombre: String, segundos: Double = 2.5) {
        print("MARCA: \(nombre)")
        fflush(stdout)
        Thread.sleep(forTimeInterval: segundos)
    }

    private func pestana(_ es: String, _ en: String) {
        let b = app.tabBars.buttons[t(es, en)]
        guard b.waitForExistence(timeout: 8) else { print("QA-AVISO: no está la pestaña \(t(es, en))"); return }
        b.tap(); sleep(2)
    }

    @discardableResult
    private func tocar(_ p: NSPredicate, en q: XCUIElementQuery, _ que: String) -> Bool {
        let e = q.matching(p).firstMatch
        guard e.waitForExistence(timeout: 6) else { print("QA-AVISO: no está \(que)"); return false }
        e.tap(); sleep(2)
        return true
    }

    private func volver() {
        let atras = app.navigationBars.buttons.element(boundBy: 0)
        if atras.exists && atras.isHittable { atras.tap(); sleep(2) }
    }

    func testRecorrido() {
        // 6a · Registro: la lista, un filtro y la entrada.
        pestana("Tesorería", "Treasury")
        if tocar(NSPredicate(format: "label BEGINSWITH %@", t("Registro", "Log")), en: app.buttons, "el mosaico del Registro") {
            parada("01-registro")
            app.swipeUp(velocity: .slow); sleep(2)
            parada("02-registro-abajo")
            app.swipeDown(velocity: .fast); app.swipeDown(velocity: .fast); sleep(1)
            if tocar(NSPredicate(format: "label BEGINSWITH %@", t("Eliminados", "Deleted")), en: app.buttons, "el filtro Eliminados") {
                parada("03-registro-eliminados")
                tocar(NSPredicate(format: "label BEGINSWITH %@", t("Todo", "All")), en: app.buttons, "el filtro Todo")
            }
            // 7a · La entrada: se abre tocando el nombre de la primera tarjeta.
            if tocar(NSPredicate(format: "label CONTAINS %@", "Pruebas"), en: app.staticTexts, "una tarjeta de corte") {
                parada("04-entrada")
                app.swipeUp(velocity: .slow); sleep(2)
                parada("05-entrada-abajo")
                volver()
            }
            volver()
        }
        // 7b · Depósitos: Pendientes y Depositados.
        if tocar(NSPredicate(format: "label BEGINSWITH %@", t("Depósitos", "Deposits")), en: app.buttons, "el mosaico de Depósitos") {
            parada("06-depositos")
            if tocar(NSPredicate(format: "label BEGINSWITH %@", t("Depositados", "Deposited")), en: app.buttons, "Depositados") {
                parada("07-depositados")
            }
            volver()
        }
        // 7c · Por revisar: la lista y una tarjeta deslizada.
        pestana("Por revisar", "To review")
        parada("08-revisar")
        let tarjeta = app.staticTexts.matching(NSPredicate(format: "label == %@", "Walmart")).firstMatch
        if tarjeta.waitForExistence(timeout: 6) {
            tarjeta.swipeLeft(velocity: .slow); sleep(2)
            parada("09-revisar-deslizada")
        } else {
            print("QA-AVISO: no está la tarjeta de Walmart")
        }
    }
}
