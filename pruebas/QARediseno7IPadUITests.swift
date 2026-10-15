import XCTest

/// **QA del handoff 7 en el iPad · 15-oct.** Recorre las cuatro pantallas
/// rediseñadas —Aportantes, Ingresos y Gastos, Registro y Por revisar— y toca
/// los botones que SOLO navegan (Ver los N, Ir a Depósitos / Ver corte, Buscar
/// en Banco, Abrir el corte, Archivados), con una `MARCA:` en cada parada para
/// que el shell fotografíe. No aprueba, no adjunta y no escribe nada.
///
/// Variantes por entorno: `IDIOMA=en`, `MAQUETA=1` (`-modoRevision YES`),
/// `ORIENTACION=vertical`. El tema y el tamaño de letra los pone quien la lanza
/// con `simctl ui`.
final class QARediseno7IPadUITests: XCTestCase {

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
    }

    private func parada(_ nombre: String, segundos: Double = 2.5) {
        print("MARCA: \(nombre)")
        fflush(stdout)
        Thread.sleep(forTimeInterval: segundos)
    }

    private func seccion(_ es: String, _ en: String) -> Bool {
        let nombre = t(es, en)
        let b = app.buttons.matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", nombre, nombre + ",")).firstMatch
        guard b.waitForExistence(timeout: 10) else { print("QA-AVISO: no está la sección \(nombre)"); return false }
        b.tap()
        Thread.sleep(forTimeInterval: 1.5)
        return true
    }

    /// Toca el primer elemento cuya etiqueta cumpla el predicado.
    @discardableResult
    private func tocar(_ predicado: NSPredicate, en consulta: XCUIElementQuery, _ que: String) -> Bool {
        let e = consulta.matching(predicado).firstMatch
        guard e.waitForExistence(timeout: 6) else { print("QA-AVISO: no está \(que)"); return false }
        e.tap()
        Thread.sleep(forTimeInterval: 1.5)
        return true
    }

    private func boton(_ es: String, _ en: String) -> NSPredicate {
        NSPredicate(format: "label BEGINSWITH %@", t(es, en))
    }

    func testQA() {
        let barra = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", t("Ingresos", "Income"))).firstMatch
        XCTAssertTrue(barra.waitForExistence(timeout: 30), "no arrancó")
        parada("00-arranque", segundos: 5)

        // 1 · Aportantes: la ficha y «Ver los N».
        if seccion("Aportantes", "Contributors") {
            tocar(NSPredicate(format: "label CONTAINS ', '"), en: app.staticTexts, "una fila de aportante")
            parada("01-aportante")
            if tocar(boton("Ver los", "See all"), en: app.buttons, "Ver los N") { parada("02-aportante-ver-todos") }
        }
        // 2 · Ingresos: la ficha y su botón (Ir a Depósitos o Ver corte).
        if seccion("Ingresos", "Income") {
            tocar(NSPredicate(format: "label CONTAINS 'Folio'"), en: app.staticTexts, "una fila de ingreso")
            parada("03-ingreso")
            let ir = NSPredicate(format: "label == %@ OR label == %@",
                                 t("Ir a Depósitos", "Go to Deposits"), t("Ver corte", "View batch"))
            if tocar(ir, en: app.buttons, "Ir a Depósitos / Ver corte") { parada("04-ingreso-boton") }
        }
        // 3 · Gastos: la ficha y «Buscar en Banco».
        if seccion("Gastos", "Expenses") {
            tocar(NSPredicate(format: "label CONTAINS 'Folio'"), en: app.staticTexts, "una fila de gasto")
            parada("05-gasto")
            if tocar(boton("Buscar en Banco", "Find in Bank"), en: app.buttons, "Buscar en Banco") { parada("06-gasto-boton") }
        }
        // 4 · Registro: la ficha y «Abrir el corte».
        if seccion("Registro", "Log") {
            parada("07-registro-lista")
            tocar(NSPredicate(format: "label CONTAINS %@", t("Salió de la caja", "Left the cash box")), en: app.buttons, "un apunte de corte")
            parada("08-registro-ficha")
            if tocar(boton("Abrir el corte", "Open the batch"), en: app.buttons, "Abrir el corte") { parada("09-registro-abrir") }
        }
        // 5 · Por revisar: Pendientes y Archivados.
        if seccion("Por revisar", "To review") {
            parada("10-revisar")
            if tocar(boton("Archivados", "Archived"), en: app.buttons, "Archivados") { parada("11-revisar-archivados") }
        }
    }
}
