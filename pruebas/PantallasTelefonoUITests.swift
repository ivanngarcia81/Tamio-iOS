import XCTest

/// **Todas las pantallas del teléfono · 17-oct.** Pasa por cada pestaña y cada
/// mosaico, con una `MARCA:` arriba y otra tras bajar, para mirarlas con letra
/// normal y con letra grande (el tamaño lo pone quien la lanza con `simctl ui`).
/// Solo navega: no toca botones que escriban.
final class PantallasTelefonoUITests: XCTestCase {

    var app: XCUIApplication!
    private var en: Bool { ProcessInfo.processInfo.environment["IDIOMA"] == "en" }
    private var prefijo: String { ProcessInfo.processInfo.environment["PREFIJO"] ?? "n" }
    private func t(_ es: String, _ en: String) -> String { self.en ? en : es }
    private var cuenta = 0

    override func setUpWithError() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "solo iPhone")
        continueAfterFailure = true
        app = XCUIApplication()
        app.launchArguments = ["-prefs.bienvenidaVista", "1", "-bloqueo.biometrico", "NO",
                               "-modoRevision", "NO",
                               "-prefs.iglesiaConfigurada", "YES", "-prefs.traerDatosOfrecido", "YES",
                               "-prefs.idioma", en ? "ingles" : "espanol",
                               "-AppleLanguages", en ? "(en-US)" : "(es-MX)",
                               "-AppleLocale", en ? "en_US" : "es_MX"]
        app.launch()
        sleep(5)
    }

    private func parada(_ nombre: String) {
        cuenta += 1
        print("MARCA:\(prefijo)-\(String(format: "%02d", cuenta))-\(nombre)")
        fflush(stdout)
        Thread.sleep(forTimeInterval: 2.5)
    }

    /// Arriba, y una o dos veces más abajo si la pantalla se desplaza.
    private func mirar(_ nombre: String, bajadas: Int = 2) {
        parada(nombre)
        for i in 0..<bajadas {
            app.swipeUp(velocity: .slow); sleep(1)
            parada("\(nombre)-abajo\(i + 1)")
        }
        for _ in 0...bajadas { app.swipeDown(velocity: .fast) }
        sleep(1)
    }

    private func pestana(_ es: String, _ en: String) -> Bool {
        let b = app.tabBars.buttons[t(es, en)]
        guard b.waitForExistence(timeout: 8) else { print("QA-AVISO: no está la pestaña \(t(es, en))"); return false }
        b.tap(); sleep(2)
        // Volver a la raíz si la pestaña se quedó dentro.
        b.tap(); sleep(1)
        return true
    }

    @discardableResult
    private func mosaico(_ es: String, _ en: String) -> Bool {
        let p = NSPredicate(format: "label BEGINSWITH %@", t(es, en))
        var e = app.buttons.matching(p).firstMatch
        if !e.waitForExistence(timeout: 4) {
            app.swipeUp(velocity: .slow); sleep(1)
            e = app.buttons.matching(p).firstMatch
        }
        guard e.waitForExistence(timeout: 4) else { print("QA-AVISO: no está el mosaico \(t(es, en))"); return false }
        e.tap(); sleep(2)
        return true
    }

    private func volver() {
        let atras = app.navigationBars.buttons.element(boundBy: 0)
        if atras.exists && atras.isHittable { atras.tap(); sleep(2) }
    }

    /// Abre la primera celda de la lista, mira la ficha y vuelve.
    private func primeraFicha(_ nombre: String) {
        // En el Registro la entrada se abre tocando el nombre de la tarjeta.
        if nombre.hasPrefix("registro") {
            let t = app.staticTexts.matching(NSPredicate(format: "label == %@", "Pruebas")).firstMatch
            if t.waitForExistence(timeout: 4) { t.tap(); sleep(2); mirar(nombre, bajadas: 1); volver() }
            else { print("QA-AVISO: sin tarjeta Pruebas en el Registro") }
            return
        }
        // La primera celda puede ser la cabecera: la primera que se deje tocar.
        let celda = app.cells.allElementsBoundByIndex.first { $0.isHittable && !$0.staticTexts.allElementsBoundByIndex.isEmpty && $0.frame.height > 50 } ?? app.cells.element(boundBy: 0)
        guard celda.waitForExistence(timeout: 4), celda.isHittable else { print("QA-AVISO: sin celda en \(nombre)"); return }
        celda.tap(); sleep(2)
        mirar(nombre, bajadas: 1)
        volver()
    }

    func testRecorrido() {
        if pestana("Inicio", "Home") { mirar("inicio") }

        if pestana("Tesorería", "Treasury") {
            mirar("tesoreria", bajadas: 1)
            let tesoreria: [(String, String, String, Bool)] = [
                ("Movimientos", "Transactions", "movimientos", true),
                ("Aportantes", "Contributors", "aportantes", true),
                ("Depósitos", "Deposits", "depositos", false),
                ("Reportes", "Reports", "reportes", false),
                ("Registro", "Log", "registro", true),
                ("Banco", "Bank", "banco", false),
            ]
            for (es, en, nombre, ficha) in tesoreria {
                if mosaico(es, en) {
                    mirar(nombre)
                    if ficha { primeraFicha("\(nombre)-ficha") }
                    _ = pestana("Tesorería", "Treasury")
                }
            }
        }

        if pestana("Por revisar", "To review") { mirar("revisar") }
        if pestana("Reportes", "Reports") { mirar("reportes-pestana") }

        if pestana("Secretaría", "Secretary") {
            mirar("secretaria", bajadas: 1)
            let secretaria: [(String, String, String, Bool)] = [
                ("Membresía", "Membership", "membresia", true),
                ("Informes de membresía", "Membership reports", "informes", false),
                ("Agenda", "Calendar", "agenda", false),
                ("Registro de servicios", "Service log", "servicios", true),
                ("Actas", "Minutes", "actas", true),
                ("Cartas y traslados", "Letters & transfers", "cartas", false),
            ]
            for (es, en, nombre, ficha) in secretaria {
                if mosaico(es, en) {
                    mirar(nombre)
                    if ficha { primeraFicha("\(nombre)-ficha") }
                    _ = pestana("Secretaría", "Secretary")
                }
            }
        }

        if pestana("Ajustes", "Settings") { mirar("ajustes", bajadas: 3) }
    }
}
