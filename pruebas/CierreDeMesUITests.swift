import XCTest

/// **C1–C11 en el iPhone, con la maqueta y sin servidor.** `-modoRevision.cierre`
/// elige en qué punto está octubre. Cada parada guarda su captura, para
/// compararla con el dibujo del handoff. `TEST_RUNNER_CIERRE_EN=1` las saca en
/// inglés, `TEST_RUNNER_CIERRE_OSCURO=1` en oscuro y `TEST_RUNNER_CIERRE_LETRA=1`
/// con la letra más grande.
final class CierreDeMesUITests: XCTestCase {

    private var app: XCUIApplication!
    private var en: Bool { ProcessInfo.processInfo.environment["CIERRE_EN"] == "1" }
    private func t(_ es: String, _ en: String) -> String { self.en ? en : es }

    override func setUp() { continueAfterFailure = false }

    private func abrir(_ caso: String, rol: String = "administrador") {
        app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", en ? "(en-US)" : "(es-MX)", "-AppleLocale", en ? "en_US" : "es_MX",
                               "-prefs.idioma", en ? "en" : "es",
                               "-prefs.bienvenidaVista", "YES", "-prefs.traerDatosOfrecido", "YES",
                               "-bloqueo.biometrico", "NO", "-modoRevision", "YES",
                               "-modoRevision.rol", rol, "-modoRevision.cierre", caso]
        let e = ProcessInfo.processInfo.environment
        if e["CIERRE_OSCURO"] == "1" { app.launchArguments += ["-prefs.tema", "oscuro"] }
        if e["CIERRE_LETRA"] == "1" {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        }
        app.launch()
        let pestana = app.tabBars.buttons[t("Tesorería", "Treasury")]
        XCTAssertTrue(pestana.waitForExistence(timeout: 20))
        pestana.tap()
        let mosaico = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", t("Cierre de mes", "Month-end close"))).firstMatch
        hasta(mosaico)
        if caso == "medias" { foto("C1a-tesoreria") }
        mosaico.tap()
    }

    /// Baja hasta que el elemento se pueda tocar.
    private func hasta(_ e: XCUIElement, _ veces: Int = 14) {
        _ = e.waitForExistence(timeout: 5)
        for _ in 0..<veces where !(e.exists && e.isHittable) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(e.exists && e.isHittable, "no se alcanza \(e)")
    }
    private func toca(_ id: String) { let b = app.buttons[id].firstMatch; hasta(b); b.tap() }

    private func foto(_ nombre: String) {
        Thread.sleep(forTimeInterval: 0.7)
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = nombre; a.lifetime = .keepAlways
        add(a)
    }
    private func hay(_ texto: String, _ mensaje: String = "") {
        let e = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", texto)).firstMatch
        XCTAssertTrue(e.waitForExistence(timeout: 6), "falta «\(texto)» \(mensaje)")
    }
    private func atras() { app.navigationBars.buttons.element(boundBy: 0).tap() }

    private func escribir(_ campo: XCUIElement, _ texto: String) {
        hasta(campo)
        campo.tap()
        let v = (campo.value as? String) ?? ""
        campo.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: v.count) + texto)
    }

    /// C1, C2, C3 de la tarjeta, C6 y C2 sin lo que falta.
    func test1Preparar() {
        abrir("medias")
        hay(t("Toca cerrar", "Next to close")); foto("C1-lista")
        toca("seguirCierre")
        hay(t("Faltan 3 cosas para cerrar", "3 things left before closing")); foto("C2-preparar")
        toca("cuenta-visa")
        hay(t("Escribe el saldo final", "Enter the ending balance")); foto("C3a-sin-escribir")
        escribir(app.textFields["saldoFinal"], "548.10")
        hay(t("Conciliada", "Reconciled")); foto("C3e-tarjeta")
        app.swipeUp(); foto("C3e-tarjeta-abajo")
        atras()
        hay(t("Faltan 2 cosas para cerrar", "2 things left before closing"), "el saldo no se guardó al salir")
        toca("pasoCaja")
        let contado = app.textFields["contado"]
        escribir(contado, "430")
        hay(t("Faltan", "Short by")); foto("C6b-faltan")
        XCTAssertFalse(app.buttons["accionHoja"].isEnabled, "sin nota no se guarda")
        escribir(contado, "490")
        hay(t("Cuadra", "It balances")); foto("C6-cuadra")
        app.buttons["accionHoja"].tap()
        hay(t("Falta 1 cosa para cerrar", "1 thing left before closing"))
    }

    /// C3 que no cuadra, C5 y su hoja.
    func test2NoCuadra() {
        abrir("nocuadra")
        toca("seguirCierre"); toca("cuenta-cheques")
        hay(t("No cuadra: faltan", "Off by")); foto("C3b-no-cuadra")
        toca("encontrarDiferencia"); foto("C5-diferencia")
        app.swipeUp(); foto("C5-diferencia-abajo")
        app.swipeDown()
        toca("apuntarCargo"); foto("C5p-cargo")
        app.buttons["accionHoja"].tap()
        hay(t("Conciliada", "Reconciled"))
        atras()
        hay(t("Cuadra, pero quedan 2 líneas", "Balances, but 2 lines are left")); foto("C3c-lineas")
    }

    /// C3 con diferencias anotadas y C4.
    func test3Partidas() {
        abrir("anotada")
        toca("seguirCierre"); toca("cuenta-cheques")
        hay(t("Conciliada", "Reconciled")); foto("C3d-conciliada")
        app.swipeUp(); foto("C3f-libros")
        toca("verPartidas")
        hay(t("Depósitos en tránsito", "Deposits in transit")); foto("C4-partidas")
    }

    /// C2 listo, C7, C8, y la espera de la segunda firma.
    func test4Cerrar() {
        abrir("listo", rol: "tesorero")
        toca("seguirCierre")
        hay(t("Todo listo para cerrar", "Everything’s ready to close")); foto("C2b-listo")
        toca("pasoIglesia"); foto("C7-iglesia"); app.swipeUp(); foto("C7-iglesia-abajo")
        atras()
        toca("revisarYCerrar"); foto("C8-cerrar")
        app.swipeUp(); foto("C8-cerrar-abajo")
        app.buttons["accionHoja"].tap()
        hay(t("Octubre ya está bloqueado", "October is already locked")); foto("C9e-espera")
        XCTAssertFalse(app.buttons["darSegundaFirma"].exists)
    }

    /// C9, C9b, firmar, C10 y C11.
    func test5FirmarYReabrir() {
        abrir("porfirmar")
        toca("seguirCierre"); toca("darSegundaFirma"); foto("C9-segunda-firma")
        app.buttons[t("Devolver", "Send back")].tap(); foto("C9b-devolver")
        app.buttons[t("Cerrar", "Close")].firstMatch.tap()
        toca("darSegundaFirma")
        app.buttons["accionHoja"].tap()
        hay(t("Versión 1", "Version 1")); foto("C10-cerrado")
        app.swipeUp(); foto("C10-cerrado-abajo")
        hay(t("3 partidas pendientes", "3 outstanding items")); hay(t("4 fondos", "4 funds"))
        toca("reabrirMes")
        let nota = app.textViews["notaCierre"].exists ? app.textViews["notaCierre"] : app.textFields["notaCierre"]
        XCTAssertFalse(app.buttons["accionHoja"].isEnabled, "el motivo es obligatorio")
        escribir(nota, "Un diezmo estaba en otra categoria."); foto("C11-reabrir")
        app.buttons["accionHoja"].tap()
        hay(t("Reabierto", "Reopened"))
    }

    /// C10 con dos versiones, C10 del tesorero y C10 con una firma.
    func test6Cerrados() {
        abrir("v2", rol: "tesorero")
        app.buttons.containing(NSPredicate(format: "label CONTAINS %@", t("Octubre", "October"))).firstMatch.tap()
        hay(t("Versión 2", "Version 2")); foto("C10b-version-2")
        hasta(app.buttons["reabrirMes"])
        XCTAssertFalse(app.buttons["reabrirMes"].isEnabled, "el tesorero no reabre")
        hay(t("Pídeselo a Iván García", "Ask Iván García")); foto("C10b-tesorero")
        app.terminate()
        abrir("unafirma")
        app.buttons.containing(NSPredicate(format: "label CONTAINS %@", t("Octubre", "October"))).firstMatch.tap()
        hay(t("Cerrado con una sola firma", "Closed with one signature")); foto("C10u-una-firma")
    }
}
