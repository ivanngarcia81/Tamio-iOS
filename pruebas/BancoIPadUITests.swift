import XCTest

/// **El banco (Plaid) en el iPad · fase 5 de `docs/PLAID.md`.** Recorre la
/// bandeja y Ajustes › Banco parándose en cada estado del handoff para que el
/// shell dispare `xcrun simctl io <udid> screenshot` (ver `parada`).
///
/// **Necesita sesión en la Iglesia de prueba**, que es donde están los bancos
/// de sandbox a medida (`e2e-f4-*`, `e2e-f4b-*`). Si la app arranca en la
/// pantalla de acceso, entra con `ig07644+prueba@gmail.com`. **La contraseña
/// no va en el repo**: se pasa al correr, con
/// `TEST_RUNNER_CLAVE_PRUEBA=… pruebas/aparato.sh <udid> -only-testing:…`, y
/// xcodebuild se la da a la prueba como `CLAVE_PRUEBA`.
///
/// Solo lee: no empareja ni conecta nada.
final class BancoIPadUITests: XCTestCase {

    var app: XCUIApplication!

    override func setUpWithError() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "solo iPad")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .landscapeLeft
        app = XCUIApplication()
        app.launchArguments = ["-prefs.bienvenidaVista", "1", "-bloqueo.biometrico", "NO",
                               "-AppleLanguages", "(es)", "-AppleLocale", "es_US"]
        app.launch()
        try entrarSiHaceFalta()
    }

    private func parada(_ nombre: String, segundos: Double = 4) {
        print("MARCA: \(nombre)")
        fflush(stdout)
        Thread.sleep(forTimeInterval: segundos)
    }

    /// La pantalla de acceso, si sale: correo, contraseña y «Entrar».
    private func entrarSiHaceFalta() throws {
        let correo = app.textFields["Correo"]
        guard correo.waitForExistence(timeout: 6) else { return }
        let clave = ProcessInfo.processInfo.environment["CLAVE_PRUEBA"] ?? ""
        try XCTSkipIf(clave.isEmpty, "falta TEST_RUNNER_CLAVE_PRUEBA para entrar")
        correo.tap()
        correo.typeText("ig07644+prueba@gmail.com")
        let campo = app.secureTextFields["Contraseña"]
        campo.tap()
        campo.typeText(clave)
        app.buttons["Entrar"].tap()
        // La barra lateral es la señal de que entró.
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Ingresos'"))
                        .firstMatch.waitForExistence(timeout: 40), "no entró")
    }

    /// Paso 1: que la sincronización baje las tablas del banco. La prueba solo
    /// espera; lo que bajó se mira desde fuera en la base del simulador.
    func testSincronizaElBanco() {
        parada("sincronizando", segundos: 25)
    }

    private func boton(_ empieza: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", empieza)).firstMatch
    }

    /// **Escribe en el servidor, y lo deja como estaba**: empareja la línea de
    /// $777.13 con uno de sus dos depósitos, se para (el shell mira la base) y
    /// la deshace. Emparejar y deshacer van directos al servidor.
    func testEmparejarYDeshacer() {
        let banco = boton("Banco")
        XCTAssertTrue(banco.waitForExistence(timeout: 40))
        banco.tap()
        let linea = app.buttons.matching(NSPredicate(format: "label CONTAINS '777.13'")).firstMatch
        XCTAssertTrue(linea.waitForExistence(timeout: 5), "no está la línea de 777.13")
        linea.tap()
        let candidato = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Mismo monto'")).firstMatch
        XCTAssertTrue(candidato.waitForExistence(timeout: 3))
        candidato.tap()
        app.buttons["Emparejar"].tap()
        // Sale de Sin apuntar: la lista ya no la tiene.
        let sigue = app.buttons.matching(NSPredicate(format: "label CONTAINS '777.13' AND label CONTAINS 'DEPOSIT'")).firstMatch
        XCTAssertFalse(sigue.waitForExistence(timeout: 3), "la línea sigue en Sin apuntar")
        parada("E1-emparejada", segundos: 8)

        boton("Emparejados").tap()
        let emparejada = app.buttons.matching(NSPredicate(format: "label CONTAINS '777.13'")).firstMatch
        XCTAssertTrue(emparejada.waitForExistence(timeout: 5), "no aparece en Emparejados")
        emparejada.tap()
        parada("E2-en-emparejados")
        app.buttons["Deshacer pareja"].tap()
        boton("Sin apuntar").tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS '777.13'")).firstMatch
                        .waitForExistence(timeout: 5), "no volvió a Sin apuntar")
        parada("E3-deshecha", segundos: 8)
    }

    /// C y F: Ajustes › Banco con las conexiones de prueba, sus cuentas, la
    /// asignación y las tarjetas. Solo mira.
    func testAjustesBanco() {
        let config = boton("Configuración")
        XCTAssertTrue(config.waitForExistence(timeout: 40))
        config.tap()
        // Dos «Banco»: el de la barra lateral de la app y el de Ajustes. El de
        // Ajustes es el que está más a la derecha.
        let bancos = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Banco'")).allElementsBoundByIndex
        guard let ajuste = bancos.filter({ $0.exists && $0.isHittable }).max(by: { $0.frame.minX < $1.frame.minX }) else {
            XCTFail("no está Banco en Ajustes"); return
        }
        ajuste.tap()
        parada("C-ajustes-banco")
        app.swipeUp()
        parada("F-ajustes-tarjetas")
    }

    /// A, 2b y 2c: la bandeja con sus tres listas y la columna de detalle.
    func testBandeja() {
        let banco = boton("Banco")
        XCTAssertTrue(banco.waitForExistence(timeout: 40), "no aparece la fila Banco en la barra lateral")
        // Control: el título grande de la pantalla hermana.
        boton("Depósitos").tap()
        parada("control-depositos", segundos: 3)
        banco.tap()
        parada("A1-sin-apuntar")

        // La línea de $777.13: dos depósitos iguales en Tamio, por eso no se emparejó sola.
        let linea = app.buttons.matching(NSPredicate(format: "label CONTAINS '777.13'")).firstMatch
        if linea.waitForExistence(timeout: 5) {
            linea.tap()
            parada("A2-linea-dos-candidatos")
            let candidato = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Mismo monto'")).firstMatch
            if candidato.waitForExistence(timeout: 3) {
                candidato.tap()
                parada("A3-candidato-elegido")
            }
        } else {
            print("AVISO: no encontré la línea de 777.13")
        }

        boton("Sin llegar").tap()
        parada("2b-sin-llegar")

        boton("Emparejados").tap()
        parada("2c-emparejados")
        let emparejada = app.buttons.matching(NSPredicate(format: "label CONTAINS '906.93'")).firstMatch
        if emparejada.waitForExistence(timeout: 3) {
            emparejada.tap()
            parada("3d-emparejada-con-comision")
        }
    }
}
