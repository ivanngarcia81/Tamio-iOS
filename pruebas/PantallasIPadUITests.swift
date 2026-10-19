import XCTest

/// **Las pantallas del iPad que tocó el arreglo del teléfono · 17-oct.** El
/// método y la categoría traducidos, «1 acuerdo», la ficha del miembro sin
/// huecos, y `Pill`, `FieldRow` y `FilaConCola`, que el iPad también usa.
/// Solo navega: no toca botones que escriban.
///
/// Pensada para el iPad FÍSICO: las capturas se escriben en `Documents/` del
/// runner con `XCUIScreen` (en un aparato no hay `simctl io`) y se sacan con
/// `devicectl device copy from --domain-identifier
/// church.tamio.native.PruebasUIAparato.xctrunner`.
///
/// `TEST_RUNNER_TAMANO=muyGrande` usa el tamaño de letra de la app.
///
/// `pruebas/aparato.sh <udid-del-iPad> -only-testing:PruebasUIAparato/PantallasIPadUITests`
final class PantallasIPadUITests: XCTestCase {

    var app: XCUIApplication!
    private var entorno: [String: String] { ProcessInfo.processInfo.environment }
    private var en: Bool { entorno["IDIOMA"] == "en" }
    private var prefijo: String { entorno["PREFIJO"] ?? "ipad" }
    private func t(_ es: String, _ en: String) -> String { self.en ? en : es }
    private var cuenta = 0

    override func setUpWithError() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "solo iPad")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = entorno["ORIENTACION"] == "vertical" ? .portrait : .landscapeLeft
        app = XCUIApplication()
        app.launchArguments = ["-prefs.bienvenidaVista", "1", "-bloqueo.biometrico", "NO",
                               "-modoRevision", entorno["MAQUETA"] == "1" ? "YES" : "NO",
                               "-prefs.iglesiaConfigurada", "YES", "-prefs.traerDatosOfrecido", "YES",
                               "-prefs.idioma", en ? "ingles" : "espanol",
                               "-AppleLanguages", en ? "(en-US)" : "(es-MX)",
                               "-AppleLocale", en ? "en_US" : "es_MX"]
        // El tamaño de letra de la propia app (Ajustes · Idioma y texto): en un
        // aparato el del sistema solo se cambia a mano, el de la app no.
        if let tamano = entorno["TAMANO"] { app.launchArguments += ["-prefs.tamano", tamano] }
        // Con la maqueta (solo DEBUG, en memoria) hay actividades con hora en
        // varios días, que la iglesia de prueba no tiene.

        app.launch()
        sleep(5)
        print("QA-VENTANA: \(Int(app.frame.width))x\(Int(app.frame.height))")
    }

    private func foto(_ nombre: String) {
        cuenta += 1
        Thread.sleep(forTimeInterval: 1.5)
        let img = XCUIScreen.main.screenshot().pngRepresentation
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let archivo = "\(prefijo)-\(String(format: "%02d", cuenta))-\(nombre).png"
        try? img.write(to: dir.appendingPathComponent(archivo))
        print("CAPTURA: \(archivo) (\(img.count) bytes)")
        fflush(stdout)
    }

    private func abrirBarraLateral() {
        let p = NSPredicate(format: "label CONTAINS[c] 'sidebar' OR label CONTAINS[c] 'barra lateral'")
        let boton = app.buttons.matching(p).firstMatch
        guard boton.waitForExistence(timeout: 3) else { return }
        boton.tap()
        Thread.sleep(forTimeInterval: 1.5)
    }

    private func seccion(_ es: String, _ en: String) -> Bool {
        let nombre = t(es, en)
        let b = app.buttons.matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", nombre, nombre + ",")).firstMatch
        if !b.waitForExistence(timeout: 4) || !b.isHittable { abrirBarraLateral() }
        guard b.waitForExistence(timeout: 6) else { print("QA-AVISO: no está la sección \(nombre)"); return false }
        b.tap()
        Thread.sleep(forTimeInterval: 2.5)
        return true
    }

    /// Abre la primera fila que se deje tocar de la lista (la cabecera no cuenta).
    private func primeraFila(_ nombre: String) {
        let celda = app.cells.allElementsBoundByIndex.first {
            $0.isHittable && !$0.staticTexts.allElementsBoundByIndex.isEmpty && $0.frame.height > 50
        }
        guard let celda else { print("QA-AVISO: sin fila en \(nombre)"); return }
        celda.tap()
        Thread.sleep(forTimeInterval: 2)
        foto(nombre)
        app.swipeUp(velocity: .slow); sleep(1)
        foto("\(nombre)-abajo")
    }

    /// La Agenda del handoff v2 (4t): Mes, Semana y Lista. Con la iglesia de
    /// verdad solo navega; «Hecha» y «Desmarcar» escriben, y solo con la maqueta.
    func testAgenda() {
        let arranque = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", t("Inicio", "Home"))).firstMatch
        if !arranque.waitForExistence(timeout: 20) { abrirBarraLateral() }
        guard seccion("Agenda", "Calendar") else { return }
        foto("agenda-mes")
        for (es, en, nombre) in [("Semana", "Week", "agenda-semana"), ("Lista", "List", "agenda-lista"),
                                 ("Mes", "Month", "agenda-mes-otra-vez")] {
            let b = app.buttons.matching(NSPredicate(format: "label == %@", t(es, en))).firstMatch
            guard b.waitForExistence(timeout: 4) else { print("QA-AVISO: sin el botón \(t(es, en))"); continue }
            b.tap()
            foto(nombre)
        }
        // Lo que escribe, solo con la maqueta (en memoria): «Hecha» en la
        // lista y abrir una actividad tocando su cápsula del mes.
        guard entorno["MAQUETA"] == "1" else { return }
        app.buttons.matching(NSPredicate(format: "label == %@", t("Lista", "List"))).firstMatch.tap()
        sleep(1)
        let hecha = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", t("Hecha", "Done"))).firstMatch
        if hecha.waitForExistence(timeout: 4) { hecha.tap(); sleep(2); foto("agenda-lista-tras-hecha") }
        else { print("QA-AVISO: sin botón Hecha") }
        // Y su vuelta atrás: «Desmarcar» en una hecha la devuelve a pendiente.
        let desmarcar = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", t("Desmarcar", "Undo")))
        let antes = desmarcar.count
        XCTAssertGreaterThan(antes, 0, "sin botón Desmarcar en las hechas")
        if antes > 0 {
            desmarcar.firstMatch.tap(); sleep(2)
            XCTAssertEqual(desmarcar.count, antes - 1, "Desmarcar no devolvió la actividad a pendiente")
            foto("agenda-lista-tras-desmarcar")
        }
        app.buttons.matching(NSPredicate(format: "label == %@", t("Mes", "Month"))).firstMatch.tap()
        sleep(1)
        let chip = app.buttons.matching(NSPredicate(format: "label == %@", t("Revisar bandeja", "Review tray"))).firstMatch
        if chip.waitForExistence(timeout: 4) {
            chip.tap(); sleep(2); foto("agenda-hoja-de-la-capsula")
            let cancelar = app.buttons.matching(NSPredicate(format: "label == %@", t("Cancelar", "Cancel"))).firstMatch
            if cancelar.waitForExistence(timeout: 3) { cancelar.tap() }
        } else { print("QA-AVISO: sin la cápsula Revisar bandeja") }
    }

    func testRecorrido() {
        let arranque = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", t("Inicio", "Home"))).firstMatch
        if !arranque.waitForExistence(timeout: 20) { abrirBarraLateral() }

        if seccion("Inicio", "Home") { foto("inicio") }
        if seccion("Ingresos", "Income") { foto("ingresos"); primeraFila("ingresos-ficha") }
        if seccion("Gastos", "Expenses") { foto("gastos"); primeraFila("gastos-ficha") }
        if seccion("Aportantes", "Contributors") { foto("aportantes"); primeraFila("aportantes-ficha") }
        if seccion("Reportes", "Reports") { foto("reportes") }
        if seccion("Banco", "Bank") { foto("banco") }
        if seccion("Membresía", "Membership") { foto("membresia"); primeraFila("membresia-ficha") }
        if seccion("Actas", "Minutes") { foto("actas") }
        if seccion("Registro de servicios", "Service log") { foto("servicios") }
        if seccion("Registro", "Log") { foto("registro") }
    }
}
