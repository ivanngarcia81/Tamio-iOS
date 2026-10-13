import XCTest

/// Fotografía las cuatro listas del iPad con su ficha al lado: Ingresos,
/// Gastos, Aportantes y Membresía.
/// `IDIOMA` (es/en) y `ORIENTACION` (apaisado/vertical) llegan del entorno.
final class MaestroDetalleIPad: XCTestCase {

    var app: XCUIApplication!

    private let entorno = ProcessInfo.processInfo.environment
    private var enIngles: Bool { entorno["IDIOMA"] == "en" }
    private var apaisado: Bool { entorno["ORIENTACION"] != "vertical" }
    private var prefijo: String { entorno["PREFIJO"] ?? "" }
    private func t(_ es: String, _ en: String) -> String { enIngles ? en : es }

    override func setUpWithError() throws {
        continueAfterFailure = true
        XCUIDevice.shared.orientation = apaisado ? .landscapeLeft : .portrait
        app = XCUIApplication()
        app.launchArguments = [
            "-prefs.idioma", enIngles ? "ingles" : "espanol",
            "-prefs.bienvenidaVista", "1",
            "-AppleLanguages", enIngles ? "(en-US)" : "(es-MX)",
            "-AppleLocale", enIngles ? "en_US" : "es_MX",
            "-bloqueo.biometrico", "NO",
        ]
        app.launch()
        sleep(3)
    }

    private func parada(_ nombre: String) {
        print("MARCA:\(prefijo)\(nombre)")
        fflush(stdout)
        Thread.sleep(forTimeInterval: 3)
    }

    private func abrirSidebarSiHaceFalta() {
        let boton = app.buttons.matching(NSPredicate(
            format: "label CONTAINS 'Sidebar' OR label CONTAINS 'barra lateral'")).firstMatch
        guard boton.exists, boton.isHittable else { return }
        let yaSeVe = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", t("Reportes", "Reports"))).firstMatch
        if !yaSeVe.exists || !yaSeVe.isHittable { boton.tap(); sleep(1) }
    }

    private func seccion(_ nombre: String) {
        abrirSidebarSiHaceFalta()
        let b = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", nombre)).firstMatch
        guard b.waitForExistence(timeout: 5), b.isHittable else { print("  !! no está \(nombre)"); return }
        b.tap(); sleep(3)
    }

    /// Las filas de una `List` se tocan por su texto y por coordenada.
    private func tocarTexto(_ texto: String) {
        let e = app.staticTexts.matching(NSPredicate(format: "label == %@", texto)).firstMatch
        guard e.waitForExistence(timeout: 5) else { print("  !! no encontré \(texto)"); return }
        e.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.5)).tap()
        sleep(2)
    }

    func testIngresosYGastos() {
        seccion(t("Ingresos", "Income"))
        parada("01-ingresos")
        // El folio 1043 lleva comprobante, nota y tres entradas de historial:
        // es la ficha más completa de la semilla.
        tocarTexto(t("Diezmo · María Hernández", "Tithe · María Hernández"))
        parada("02-ingresos-ficha-completa")

        seccion(t("Gastos", "Expenses"))
        parada("03-gastos")
        tocarTexto(t("Misiones · Iglesia Misionera La Esperanza", "Missions · Iglesia Misionera La Esperanza"))
        parada("04-gastos-pendiente")

        seccion(t("Aportantes", "Contributors"))
        parada("05-aportantes")
        app.swipeUp(velocity: .slow); sleep(2)
        parada("06-aportantes-abajo")

        seccion(t("Membresía", "Membership"))
        parada("07-membresia")
        app.swipeUp(velocity: .slow); sleep(2)
        parada("08-membresia-abajo")
    }
}
