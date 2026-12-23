import XCTest

/// **El registro desde la app, sin tocar el servidor** (23-dic).
///
/// `-altaSimulada` contesta lo que contestaría Supabase en cada caso, para
/// recorrer todos los estados sin crear cuentas de verdad ni gastar correos.
/// Cada parada guarda su captura en el resultado.
///
/// **Con el autorrelleno del simulador APAGADO**, o iOS mete su «contraseña
/// segura» en el campo y solo deja la última letra tecleada (medido 23-dic):
/// `xcrun simctl spawn <UDID> defaults write com.apple.WebUI AutoFillPasswords -bool NO`
final class AltaUITests: XCTestCase {

    private var app: XCUIApplication!
    private var ingles = false

    override func setUp() { continueAfterFailure = true }

    private func abrir(_ caso: String, ingles: Bool = false, extra: [String] = []) {
        self.ingles = ingles
        app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", ingles ? "(en-US)" : "(es-MX)",
                               "-AppleLocale", ingles ? "en_US" : "es_MX",
                               "-prefs.bienvenidaVista", "YES", "-prefs.traerDatosOfrecido", "YES",
                               "-bloqueo.biometrico", "NO",
                               "-modoRevision", "YES", "-altaSimulada", caso] + extra
        app.launch()
        XCTAssertTrue(app.buttons["crearCuenta"].waitForExistence(timeout: 20))
    }

    private func foto(_ nombre: String) {
        Thread.sleep(forTimeInterval: 0.8)
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = nombre
        a.lifetime = .keepAlways
        add(a)
    }

    private func t(_ es: String, _ en: String) -> String { ingles ? en : es }

    private func rellenar(clave: String = "Nueva24!x") {
        app.buttons["crearCuenta"].tap()
        let nombre = app.textFields[t("Tu nombre", "Your name")]
        XCTAssertTrue(nombre.waitForExistence(timeout: 5))
        nombre.tap(); nombre.typeText("Ana Morales\n")
        app.textFields[t("Nombre de la iglesia", "Church name")].typeText("Iglesia Nueva Vida\n")
        app.textFields[t("Correo", "Email")].typeText("ana@iglesia.org\n")
        app.secureTextFields[t("Contraseña", "Password")].typeText(clave)
    }

    private var continuar: XCUIElement { app.buttons["continuarAlta"] }

    private func escribirCodigo(_ c: String) {
        let campo = app.textFields["codigoDeAlta"]
        XCTAssertTrue(campo.waitForExistence(timeout: 8))
        campo.typeText(c)
    }

    /// El camino entero, y que «Continuar» no se encienda antes de tiempo.
    func test1CaminoEntero() {
        abrir("ok", extra: ["-vigenciaForzada", "nueva"])
        foto("R0-puerta")
        app.buttons["crearCuenta"].tap()
        foto("R1a-vacia")
        XCTAssertFalse(continuar.isEnabled)
        app.buttons["Entrar"].firstMatch.tap()
        XCTAssertTrue(app.buttons["crearCuenta"].waitForExistence(timeout: 5))
        rellenar(clave: "Nueva24")
        foto("R1b-a-medias")
        XCTAssertFalse(continuar.isEnabled, "falta el símbolo y un carácter")
        app.secureTextFields.firstMatch.typeText("!x")
        XCTAssertTrue(continuar.isEnabled)
        foto("R1b-completa")
        continuar.tap()
        XCTAssertTrue(app.textFields["codigoDeAlta"].waitForExistence(timeout: 8))
        foto("R2a-codigo")
        escribirCodigo("000000")
        XCTAssertTrue(app.staticTexts[t("Ese código no es correcto. Míralo en el correo y escríbelo otra vez.", "")]
            .waitForExistence(timeout: 6))
        foto("R2d-incorrecto")
        escribirCodigo("482913")
        let comenzar = app.buttons["Comenzar"]
        XCTAssertTrue(comenzar.waitForExistence(timeout: 10))
        foto("R3-configura")
        comenzar.tap()
        XCTAssertTrue(app.buttons["Ahora no"].waitForExistence(timeout: 30))
        Thread.sleep(forTimeInterval: 3)
        foto("R4a-suscripcion")
        app.buttons["Ahora no"].tap()
        XCTAssertTrue(app.buttons["franjaDeInvitacion"].waitForExistence(timeout: 6))
        foto("R4c-franja")
    }

    func test2CorreoQueYaExiste() {
        abrir("existe")
        rellenar(); continuar.tap()
        XCTAssertTrue(app.buttons["Olvidé mi contraseña"].waitForExistence(timeout: 6))
        foto("R1d-ya-existe")
        // Volver a la puerta con el correo puesto.
        app.buttons.matching(identifier: "Entrar").allElementsBoundByIndex.last?.tap()
        XCTAssertTrue(app.buttons["crearCuenta"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.textFields.firstMatch.value as? String, "ana@iglesia.org")
        foto("R0-de-vuelta")
    }

    func test3SinRed() {
        abrir("red")
        rellenar(); continuar.tap()
        Thread.sleep(forTimeInterval: 2)
        foto("R1e-sin-conexion")
        XCTAssertEqual(app.textFields["Correo"].value as? String, "ana@iglesia.org", "no se borra lo escrito")
    }

    func test4Enviando() {
        abrir("espera")
        rellenar(); continuar.tap()
        foto("R1c-enviando")
    }

    func test5CodigoCaducadoYComprobando() {
        abrir("caducado")
        rellenar(); continuar.tap()
        escribirCodigo("000000")
        XCTAssertTrue(app.staticTexts["Ese código ya no vale. Te mandamos otro."].waitForExistence(timeout: 6))
        foto("R2e-caducado")
        escribirCodigo("999999")
        foto("R2c-comprobando")
    }

    func test6EnIngles() {
        abrir("existe", ingles: true)
        foto("EN-R0")
        rellenar(); foto("EN-R1b"); continuar.tap()
        XCTAssertTrue(app.buttons["I forgot my password"].waitForExistence(timeout: 6))
        foto("EN-R1d")
    }

    func test7LetraGrande() {
        abrir("ok", extra: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"])
        foto("AX-R0")
        rellenar(); foto("AX-R1b")
        app.swipeDown(velocity: .slow); foto("AX-R1b-arriba")
        if !continuar.isHittable { app.swipeUp() }
        continuar.tap()
        XCTAssertTrue(app.textFields["codigoDeAlta"].waitForExistence(timeout: 8))
        foto("AX-R2")
        escribirCodigo("482913")
        XCTAssertTrue(app.buttons["Comenzar"].waitForExistence(timeout: 10))
        foto("AX-R3")
    }

    func test8Terminos() {
        abrir("ok")
        app.buttons["crearCuenta"].tap()
        let enlace = app.links["Términos"]
        XCTAssertTrue(enlace.waitForExistence(timeout: 5))
        enlace.tap()
        XCTAssertTrue(app.buttons["Listo"].waitForExistence(timeout: 8))
        Thread.sleep(forTimeInterval: 4)
        foto("Terminos")
    }
}
