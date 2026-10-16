import XCTest

/// **El handoff 9 en el iPad · 15-oct.** Actas, Registro de servicios y Cartas
/// con su ficha nueva. Abre las hojas de «+ Asignar», «Agregar acuerdo» y de un
/// puesto del rol, y las CANCELA: no escribe nada. Una `MARCA:` en cada parada
/// para que `capturar.sh` fotografíe.
///
/// Variantes por entorno (con el prefijo `TEST_RUNNER_` desde `xcodebuild`):
/// `IDIOMA=en`, `MAQUETA=1`, `ORIENTACION=vertical`.
final class Secretaria9IPadUITests: XCTestCase {

    var app: XCUIApplication!
    private var entorno: [String: String] { ProcessInfo.processInfo.environment }
    private var en: Bool { entorno["IDIOMA"] == "en" }
    private func t(_ es: String, _ en: String) -> String { self.en ? en : es }

    override func setUpWithError() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "solo iPad")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = entorno["ORIENTACION"] == "vertical" ? .portrait : .landscapeLeft
        app = XCUIApplication()
        var args = ["-prefs.bienvenidaVista", "1", "-bloqueo.biometrico", "NO",
                    "-prefs.iglesiaConfigurada", "YES", "-prefs.traerDatosOfrecido", "YES",
                    "-prefs.idioma", en ? "ingles" : "espanol",
                    "-AppleLanguages", en ? "(en-US)" : "(es-MX)",
                    "-AppleLocale", en ? "en_US" : "es_MX"]
        if entorno["MAQUETA"] == "1" { args += ["-modoRevision", "YES"] }
        app.launchArguments = args
        app.launch()
        sleep(2)
        if entorno["ORIENTACION"] != "vertical" {
            for lado in [UIDeviceOrientation.landscapeRight, .landscapeLeft, .landscapeRight, .landscapeLeft]
            where app.frame.width < app.frame.height {
                XCUIDevice.shared.orientation = .portrait
                sleep(1)
                XCUIDevice.shared.orientation = lado
                sleep(2)
            }
        }
        print("QA-VENTANA: \(Int(app.frame.width))x\(Int(app.frame.height))")
    }

    private func parada(_ nombre: String, segundos: Double = 2.5) {
        print("MARCA: \(nombre)")
        fflush(stdout)
        Thread.sleep(forTimeInterval: segundos)
    }

    private func seccion(_ es: String, _ en: String) -> Bool {
        let nombre = t(es, en)
        let b = app.buttons.matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", nombre, nombre + ",")).firstMatch
        if !b.waitForExistence(timeout: 4) || !b.isHittable { abrirBarraLateral() }
        guard b.waitForExistence(timeout: 6) else { print("QA-AVISO: no está la sección \(nombre)"); return false }
        b.tap()
        Thread.sleep(forTimeInterval: 2)
        return true
    }

    private func abrirBarraLateral() {
        let p = NSPredicate(format: "label CONTAINS[c] 'sidebar' OR label CONTAINS[c] 'barra lateral'")
        let boton = app.buttons.matching(p).firstMatch
        guard boton.waitForExistence(timeout: 3) else { return }
        boton.tap()
        Thread.sleep(forTimeInterval: 1.5)
    }

    @discardableResult
    private func tocar(_ predicado: NSPredicate, en consulta: XCUIElementQuery, _ que: String) -> Bool {
        let e = consulta.matching(predicado).firstMatch
        guard e.waitForExistence(timeout: 6) else { print("QA-AVISO: no está \(que)"); return false }
        e.tap()
        Thread.sleep(forTimeInterval: 1.5)
        return true
    }

    private func cancelarHoja(_ que: String) {
        let c = app.buttons.matching(NSPredicate(format: "label == %@", t("Cancelar", "Cancel"))).firstMatch
        if c.waitForExistence(timeout: 4) { c.tap(); Thread.sleep(forTimeInterval: 1.5) }
        else { print("QA-AVISO: la hoja \(que) no tiene Cancelar") }
    }

    /// Solo el título de Actas: ¿está detrás de las cápsulas o no está?
    func testTituloActas() {
        let arranque = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", t("Actas", "Minutes"))).firstMatch
        if !arranque.waitForExistence(timeout: 20) { abrirBarraLateral() }
        guard seccion("Actas", "Minutes") else { return }
        parada("t1-actas")
        let t = app.navigationBars.staticTexts.allElementsBoundByIndex.map(\.label)
        print("QA-TITULOS: \(t)")
        let fila = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'ACTA-'")).firstMatch
        if fila.waitForExistence(timeout: 4) {
            let a = fila.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            a.press(forDuration: 0.1, thenDragTo: a.withOffset(CGVector(dx: 0, dy: 300)))
            Thread.sleep(forTimeInterval: 1.5)
            parada("t2-actas-tirada")
        }
        _ = seccion("Registro de servicios", "Service log")
        _ = seccion("Actas", "Minutes")
        parada("t3-actas-otra-vez")
    }

    /// ¿Les falta el título a las demás pantallas en horizontal, o solo a las nuevas?
    func testTitulosOtras() {
        let arranque = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", t("Actas", "Minutes"))).firstMatch
        if !arranque.waitForExistence(timeout: 20) { abrirBarraLateral() }
        if seccion("Depósitos", "Deposits") { parada("o1-depositos") }
        if seccion("Membresía", "Membership") { parada("o2-membresia") }
        if seccion("Registro de servicios", "Service log") { parada("o3-servicios") }
    }

    /// **Escribe** en la iglesia de prueba (toda de pruebas): completa el
    /// acta ACTA-2026-005, asigna Predicación en el culto y prueba «Firmar» en
    /// la carta del salario. Todo lo escrito lleva «PRUEBA».
    func testEditar() {
        let arranque = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", t("Actas", "Minutes"))).firstMatch
        if !arranque.waitForExistence(timeout: 20) { abrirBarraLateral() }
        if seccion("Actas", "Minutes"),
           tocar(NSPredicate(format: "label CONTAINS 'ACTA-2026-005'"), en: app.descendants(matching: .any), "el acta 005") {
            parada("e01-acta")
            for nombre in ["PRUEBA Preside h9", "PRUEBA Secretario h9"] {
                let enlace = app.links.firstMatch
                guard enlace.waitForExistence(timeout: 4) else { print("QA-AVISO: sin «+ Asignar»"); break }
                enlace.tap(); Thread.sleep(forTimeInterval: 1.5)
                let campo = app.textFields.firstMatch
                if campo.waitForExistence(timeout: 4) {
                    campo.tap(); campo.typeText(nombre + "\n"); Thread.sleep(forTimeInterval: 2.5)
                }
            }
            parada("e02-acta-asignada")
            if tocar(NSPredicate(format: "label CONTAINS %@", t("Agregar acuerdo", "Add agreement")), en: app.buttons, "Agregar acuerdo") {
                let campo = app.textViews.firstMatch.exists ? app.textViews.firstMatch : app.textFields.firstMatch
                if campo.waitForExistence(timeout: 4) {
                    campo.tap(); campo.typeText("PRUEBA acuerdo del handoff 9")
                    tocar(NSPredicate(format: "label == %@", t("Agregar", "Add")), en: app.buttons, "Agregar")
                    Thread.sleep(forTimeInterval: 2)
                }
            }
            app.swipeUp(); Thread.sleep(forTimeInterval: 1.5)
            parada("e03-acta-completa")
            let cerrar = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", t("Cerrar acta", "Close minutes"))).firstMatch
            print("QA-CERRAR: existe=\(cerrar.exists) activo=\(cerrar.isEnabled)")
        }
        if seccion("Registro de servicios", "Service log"),
           tocar(NSPredicate(format: "label CONTAINS %@", t("Predicación", "Preaching")), en: app.buttons, "Predicación") {
            let campo = app.textFields.firstMatch
            if campo.waitForExistence(timeout: 4) {
                campo.tap(); campo.typeText("PRUEBA Predica h9\n"); Thread.sleep(forTimeInterval: 2.5)
            }
            parada("e04-servicio-asignado")
        }
        if seccion("Cartas y traslados", "Letters & transfers"),
           tocar(NSPredicate(format: "label CONTAINS[c] %@", t("salario", "salary")), en: app.descendants(matching: .any), "la del salario") {
            let firma = app.textFields.matching(NSPredicate(format: "placeholderValue CONTAINS %@", t("quien firma", "Signer"))).firstMatch
            if firma.waitForExistence(timeout: 4) {
                firma.tap(); firma.typeText("PRUEBA Tesorero h9\n"); Thread.sleep(forTimeInterval: 1.5)
            }
            parada("e05-carta-con-firmante")
            if tocar(NSPredicate(format: "label BEGINSWITH %@ AND NOT (label CONTAINS %@)", t("Firmar", "Sign"), t("enviar", "send")),
                     en: app.buttons, "Firmar") {
                parada("e06-firmar")
                cancelarHoja("firma")
                parada("e07-tras-firmar")
            }
        }
    }

    /// Solo «Firmar» en la carta del salario: escribe quién firma, toca
    /// Firmar y cancela la hoja de firma. No guarda nada.
    func testFirmarCarta() {
        let arranque = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", t("Actas", "Minutes"))).firstMatch
        if !arranque.waitForExistence(timeout: 20) { abrirBarraLateral() }
        Thread.sleep(forTimeInterval: 6)   // deja subir la cola al arrancar
        guard seccion("Cartas y traslados", "Letters & transfers"),
              tocar(NSPredicate(format: "label CONTAINS[c] %@", t("salario", "salary")), en: app.descendants(matching: .any), "la del salario")
        else { return }
        let firma = app.textFields.matching(NSPredicate(format: "placeholderValue CONTAINS %@", t("quien firma", "Signer"))).firstMatch
        if firma.waitForExistence(timeout: 4) {
            firma.tap(); firma.typeText("PRUEBA Tesorero h9")
            parada("f01-escribiendo")
            firma.typeText("\n"); Thread.sleep(forTimeInterval: 1.5)
        }
        parada("f02-con-firmante")
        if tocar(NSPredicate(format: "label BEGINSWITH %@ AND NOT (label CONTAINS %@)", t("Firmar", "Sign"), t("enviar", "send")),
                 en: app.buttons, "Firmar") {
            parada("f03-hoja-firma")
            cancelarHoja("firma")
            parada("f04-tras-cancelar")
        }
    }

    func testSecretaria() {
        let arranque = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", t("Actas", "Minutes"))).firstMatch
        if !arranque.waitForExistence(timeout: 20) { abrirBarraLateral() }
        XCTAssertTrue(arranque.waitForExistence(timeout: 10), "no arrancó")
        parada("00-arranque", segundos: 4)

        // 4o · Actas: un borrador, con lo que falta en naranja.
        if seccion("Actas", "Minutes") {
            parada("01-actas")
            // La fila de vuelo lee todo junto («ACTA-… · Consejo, Borrador, …»);
            // la cápsula «Borrador 4» no lleva folio.
            if tocar(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS 'ACTA-'", t("Borrador", "Draft")),
                     en: app.descendants(matching: .any), "un borrador") {
                parada("02-acta-borrador")
                let enlace = app.links.firstMatch
                if enlace.waitForExistence(timeout: 3) {
                    enlace.tap(); Thread.sleep(forTimeInterval: 2)
                    parada("03-hoja-asignar")
                    cancelarHoja("asignar")
                } else {
                    print("QA-AVISO: no hay «+ Asignar» en el texto (¿acta completa?)")
                }
                app.swipeUp(); Thread.sleep(forTimeInterval: 1.5)
                parada("04-acta-firmas")
                if tocar(NSPredicate(format: "label CONTAINS %@", t("Agregar acuerdo", "Add agreement")), en: app.buttons, "Agregar acuerdo") {
                    parada("05-hoja-acuerdo")
                    cancelarHoja("acuerdo")
                }
            }
        }

        // 4p · Registro de servicios.
        if seccion("Registro de servicios", "Service log") {
            parada("06-servicios")
            if tocar(NSPredicate(format: "label CONTAINS %@", t("Asignar", "Assign")), en: app.buttons, "un puesto") {
                parada("07-hoja-puesto")
                cancelarHoja("puesto")
            }
            app.swipeUp(); Thread.sleep(forTimeInterval: 1.5)
            parada("08-servicios-abajo")
        }

        // 4q · Cartas: la del salario pastoral.
        if seccion("Cartas y traslados", "Letters & transfers") {
            parada("09-cartas")
            if tocar(NSPredicate(format: "label CONTAINS[c] %@", t("salario", "salary")), en: app.descendants(matching: .any), "la del salario") {
                parada("10-carta-salario")
                app.swipeUp(); Thread.sleep(forTimeInterval: 1.5)
                parada("11-carta-previa")
            }
            if tocar(NSPredicate(format: "label BEGINSWITH %@", t("Emitidas", "Issued")), en: app.buttons, "Emitidas") {
                parada("12-emitidas")
            }
        }
    }
}
