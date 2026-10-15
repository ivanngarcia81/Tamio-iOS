import XCTest

/// **QA del handoff 7 en el iPad · 15-oct.** Recorre las cuatro pantallas
/// rediseñadas —Aportantes, Ingresos y Gastos, Registro y Por revisar— y toca
/// los botones que SOLO navegan (Ver los N, Ir a Depósitos / Ver corte, Buscar
/// en Banco, Abrir el corte, Archivados), con una `MARCA:` en cada parada para
/// que el shell fotografíe. No aprueba, no adjunta y no escribe nada.
///
/// Variantes por entorno: `IDIOMA=en`, `MAQUETA=1` (`-modoRevision YES`),
/// `ORIENTACION=vertical`, `VENTANA=media|tercio|0.75` (la ventana estrechada desde
/// su esquina, como en `EstrechoIPadUITests`). El tema y el tamaño de letra los
/// pone quien la lanza con `simctl ui`. Desde `xcodebuild` las variables van
/// con el prefijo `TEST_RUNNER_`: sin él no llegan a la prueba y el iPad no gira.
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
        sleep(2)
        // **Del vertical al horizontal el simulador no siempre gira** a la
        // primera (de horizontal a vertical, sí): se insiste pasando por el otro
        // lado hasta que la ventana quede apaisada.
        if entorno["ORIENTACION"] != "vertical" {
            for lado in [UIDeviceOrientation.landscapeRight, .landscapeLeft, .landscapeRight, .landscapeLeft]
            where app.frame.width < app.frame.height {
                XCUIDevice.shared.orientation = .portrait
                sleep(1)
                XCUIDevice.shared.orientation = lado
                sleep(2)
            }
        }
        print("QA-ORIENTACION: pedida \(entorno["ORIENTACION"] ?? "horizontal") · aparato \(XCUIDevice.shared.orientation.rawValue) · ventana \(Int(app.frame.width))x\(Int(app.frame.height))")
        estrechar()
    }

    /// El tamaño de la ventana sobrevive a la corrida (ver `EstrechoIPadUITests`):
    /// se devuelve a pantalla completa al terminar.
    override func tearDown() {
        if entorno["VENTANA"] != nil { restaurarVentana() }
        super.tearDown()
    }

    private func estrechar() {
        let destino: CGFloat
        switch entorno["VENTANA"] {
        case "media": destino = 0.5
        case "tercio": destino = 0.32
        case let v?: guard let d = Double(v) else { return }; destino = CGFloat(d)
        default: return
        }
        sleep(3)
        let esquina = app.coordinate(withNormalizedOffset: CGVector(dx: 0.999, dy: 0.999))
        esquina.press(forDuration: 1.0,
                      thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: destino, dy: 0.999)))
        sleep(4)
        print("QA-VENTANA: \(Int(app.frame.minX))..\(Int(app.frame.maxX)) · ancho \(Int(app.frame.width))")
    }

    private func restaurarVentana() {
        let sb = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for etiqueta in ["Window Controls", "Controles de ventana"] {
            let wc = sb.buttons.matching(NSPredicate(format: "label CONTAINS %@", etiqueta)).firstMatch
            if wc.exists && wc.isHittable { wc.tap(); sleep(1); break }
        }
        let zoom = sb.buttons.matching(NSPredicate(format: "label CONTAINS 'Zoom'")).firstMatch
        if zoom.waitForExistence(timeout: 3) { zoom.tap(); sleep(3) }
        print("QA-VENTANA restaurada: \(Int(XCUIApplication().frame.width))")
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
        Thread.sleep(forTimeInterval: 1.5)
        // Quien la abrió para cambiar de sección la vuelve a cerrar: es como se
        // usa en vertical. `BARRA=abierta` la deja, para ver la ficha apretada.
        if entorno["BARRA"] != "abierta" {
            let ocultar = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'hide sidebar' OR label CONTAINS[c] 'ocultar barra lateral'")).firstMatch
            if ocultar.exists && ocultar.isHittable { ocultar.tap(); Thread.sleep(forTimeInterval: 1.5) }
            else if UIDevice.current.orientation.isPortrait || app.frame.height > app.frame.width {
                let todos = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'sidebar' OR label CONTAINS[c] 'barra lateral'"))
                print("QA-BARRA: \(todos.allElementsBoundByIndex.map { "\($0.label) hit=\($0.isHittable)" })")
            }
        }
        return true
    }

    /// **En vertical, y en una ventana estrecha, la barra lateral nace escondida:**
    /// las secciones no están hasta que se abre con su botón de la barra.
    private func abrirBarraLateral() {
        let p = NSPredicate(format: "label CONTAINS[c] 'sidebar' OR label CONTAINS[c] 'barra lateral'")
        let boton = app.buttons.matching(p).firstMatch
        guard boton.waitForExistence(timeout: 3) else { print("QA-AVISO: no está el botón de la barra lateral"); return }
        boton.tap()
        Thread.sleep(forTimeInterval: 1.5)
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
        if !barra.waitForExistence(timeout: 20) { abrirBarraLateral() }
        XCTAssertTrue(barra.waitForExistence(timeout: 10), "no arrancó")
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
        // 2b · Un ingreso en efectivo de un corte ya depositado (la ofrenda de
        // $300 del corte «prueba banco»; el diezmo de $610 está rechazado), para ver el paso «En el banco» por su depósito. La
        // línea emparejada solo existe si quien lanza la puso en la base local.
        if seccion("Ingresos", "Income") {
            tocar(NSPredicate(format: "label BEGINSWITH %@", t("Octubre", "October")), en: app.buttons, "el mes")
            tocar(NSPredicate(format: "label BEGINSWITH %@", t("Septiembre", "September")), en: app.buttons, "septiembre")
            parada("04a-septiembre")
            if tocar(NSPredicate(format: "label CONTAINS '+$300.00'"), en: app.staticTexts, "la ofrenda de $300") {
                parada("04b-ingreso-depositado")
            }
        }
        // 2c · Depósitos: la ficha de ese corte.
        if seccion("Depósitos", "Deposits") {
            parada("04c-depositos")
            tocar(boton("Depositados", "Deposited"), en: app.buttons, "Depositados")
            if tocar(NSPredicate(format: "label CONTAINS %@", "prueba banco"), en: app.staticTexts, "el corte «prueba banco»") {
                parada("04d-deposito-ficha")
            }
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
            // En la ventana estrecha la ficha no está al lado: se abre tocando.
            if !app.buttons.matching(NSPredicate(format: "label == %@", t("Aprobar", "Approve"))).firstMatch.exists,
               tocar(NSPredicate(format: "label CONTAINS 'Walmart'"), en: app.staticTexts, "el asunto") {
                parada("10b-revisar-ficha")
                app.navigationBars.buttons.element(boundBy: 0).tap()
                Thread.sleep(forTimeInterval: 1.5)
            }
            if tocar(boton("Archivados", "Archived"), en: app.buttons, "Archivados") { parada("11-revisar-archivados") }
        }
    }
}
