import XCTest

/// **C1–C11, C15 y C20–C23 en el iPhone, con la maqueta y sin servidor.** `-modoRevision.cierre`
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
        lanzar(caso, rol: rol)
        let mosaico = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", t("Cierre de mes", "Month-end close"))).firstMatch
        hasta(mosaico)
        if caso == "medias" { foto("C1a-tesoreria") }
        mosaico.tap()
    }

    /// La app en Tesorería, sin entrar en el cierre.
    private func lanzar(_ caso: String, rol: String = "administrador") {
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
        if UIDevice.current.userInterfaceIdiom == .pad { XCUIDevice.shared.orientation = .landscapeLeft }
        app.launch()
        if UIDevice.current.userInterfaceIdiom == .pad { return }
        let pestana = app.tabBars.buttons[t("Tesorería", "Treasury")]
        XCTAssertTrue(pestana.waitForExistence(timeout: 20))
        pestana.tap()
    }
    private func boton(_ texto: String) -> XCUIElement {
        app.buttons.containing(NSPredicate(format: "label CONTAINS[c] %@", texto)).firstMatch
    }
    private func entrar(_ mosaico: String) { let b = boton(mosaico); hasta(b); b.tap() }

    /// En el iPad, el mes va a la derecha: por el centro se movería la lista.
    /// Tramos cortos: con el teclado fuera, uno largo se pasa del botón. Y en el
    /// iPhone por el margen izquierdo: sobre un campo se mueve el cursor y no la
    /// pantalla, y a la derecha se agarra la barrita de desplazamiento.
    /// La altura alterna: junto al campo activo, el dedo tampoco mueve la pantalla.
    /// Y al subir se empieza por debajo de los filtros flotantes de Por revisar.
    private var alto = false
    private func baja(_ sube: Bool = false) {
        alto.toggle()
        let x = UIDevice.current.userInterfaceIdiom == .pad ? 0.8 : 0.025, y = alto ? 0.48 : 0.6, a = sube ? y + 0.02 : y, b = sube ? y + 0.26 : y - 0.24
        app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: a))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: b)),
                   withVelocity: .default, thenHoldForDuration: 0.1)
    }
    /// A la vista y sin la barra de pestañas encima: debajo de ella dice que se
    /// puede tocar, y el toque se lo lleva la barra.
    private func libre(_ e: XCUIElement) -> Bool {
        guard e.exists && e.isHittable else { return false }
        let barra = app.tabBars.firstMatch
        guard !barra.exists || !barra.isHittable || e.frame.midY < barra.frame.minY else { return false }
        // La franja de «Listo», encima del teclado, también se lleva el toque.
        let listo = app.toolbars.buttons[t("Listo", "Done")].firstMatch
        guard !listo.exists || !listo.isHittable || e.frame.midY < listo.frame.minY - 8 || e.frame == listo.frame else { return false }
        // Los filtros de Por revisar flotan sobre la lista, y se llevarían el toque.
        let filtro = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", t("Archivados", "Archived"))).firstMatch
        return !filtro.exists || e.frame.midY > filtro.frame.maxY
    }
    /// Baja, y si no está sube, hasta que el elemento se pueda tocar.
    private func hasta(_ e: XCUIElement, _ veces: Int = ProcessInfo.processInfo.environment["CIERRE_LETRA"] == "1" ? 45 : 24) {
        _ = e.waitForExistence(timeout: 5)
        for n in 0..<(veces * 2) where !libre(e) { baja(n >= veces) }
        if !libre(e) { foto("FALLO") }
        XCTAssertTrue(libre(e), "no se alcanza \(e)")
    }
    /// Entran por la barra de pestañas o por «Seguir con octubre», que en el iPad
    /// no existen: el mes ya está abierto a la derecha. Allí esos mismos pasos los
    /// recorren las `testP…`.
    private func soloIPhone() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "en el iPad, testP1 a testP6")
    }
    private func soloIPad() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "solo iPad")
    }
    private func toca(_ id: String) { let b = app.buttons[id].firstMatch; hasta(b); b.tap() }

    private func foto(_ nombre: String) {
        Thread.sleep(forTimeInterval: 0.7)
        let a = XCTAttachment(screenshot: UIDevice.current.userInterfaceIdiom == .pad ? XCUIScreen.main.screenshot() : app.screenshot())
        a.name = nombre; a.lifetime = .keepAlways
        add(a)
    }
    private func hay(_ texto: String, _ mensaje: String = "") {
        let e = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", texto)).firstMatch
        if e.waitForExistence(timeout: 6) { return }
        // Con letra grande puede estar más abajo, y las listas no lo crean hasta llegar.
        if ProcessInfo.processInfo.environment["CIERRE_LETRA"] == "1" { for _ in 0..<40 where !e.exists { baja() } }
        if !e.exists { foto("FALLO") }
        XCTAssertTrue(e.exists, "falta «\(texto)» \(mensaje)")
    }
    /// En el iPad, el primer botón de la barra es el de la barra lateral.
    private func atras() {
        let b = app.navigationBars.buttons["BackButton"].firstMatch
        (b.exists ? b : app.navigationBars.buttons.element(boundBy: 0)).tap()
    }

    /// El simulador del iPad a veces esconde el teclado en ese mismo toque y se lo come.
    private func soltarCampo() {
        let b = app.toolbars.buttons[t("Listo", "Done")].firstMatch
        b.tap()
        Thread.sleep(forTimeInterval: 1)
        if b.exists && b.isHittable { b.tap() }
    }

    private func escribir(_ campo: XCUIElement, _ texto: String) {
        hasta(campo)
        campo.tap()
        let v = (campo.value as? String) ?? ""
        campo.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: v.count) + texto)
    }

    /// El botón de la hoja después de `escribir`. `typeText` escribe como un
    /// teclado físico: al tocar luego la pantalla, el simulador saca o esconde
    /// el suyo y ese gesto se come el toque. Solo se repite si la hoja sigue ahí.
    /// Que a una persona le basta uno lo mira `testUnSoloToque`.
    private func accionTrasEscribir() {
        let b = app.buttons["accionHoja"]
        b.tap()
        Thread.sleep(forTimeInterval: 1.5)
        if b.exists && b.isHittable { b.tap() }
    }

    /// C1, C2, C3 de la tarjeta, C6 y C2 sin lo que falta.
    func test1Preparar() throws {
        try soloIPhone()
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
        accionTrasEscribir()
        hay(t("Falta 1 cosa para cerrar", "1 thing left before closing"))
    }

    /// **Con las teclas de la pantalla, como una persona:** contar la caja y
    /// guardar de un solo toque. Vale para el iPhone y para el iPad.
    func testUnSoloToque() {
        if UIDevice.current.userInterfaceIdiom == .pad { tableta("medias") } else { abrir("medias"); toca("seguirCierre") }
        toca("pasoCaja")
        app.textFields["contado"].tap()
        for n in ["4", "9", "0"] {
            let tecla = app.keys[n].firstMatch
            XCTAssertTrue(tecla.waitForExistence(timeout: 5), "no sale el teclado en pantalla")
            tecla.tap()
        }
        hay(t("Cuadra", "It balances")); foto("C6-con-teclas")
        app.buttons["accionHoja"].tap()
        XCTAssertTrue(app.buttons["accionHoja"].waitForNonExistence(timeout: 5), "un solo toque no guardó")
    }

    /// C3 que no cuadra, C5 y su hoja.
    func test2NoCuadra() throws {
        try soloIPhone()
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
    func test3Partidas() throws {
        try soloIPhone()
        abrir("anotada")
        toca("seguirCierre"); toca("cuenta-cheques")
        hay(t("Conciliada", "Reconciled")); foto("C3d-conciliada")
        app.swipeUp(); foto("C3f-libros")
        toca("verPartidas")
        hay(t("Depósitos en tránsito", "Deposits in transit")); foto("C4-partidas")
    }

    /// C2 listo, C7, C8, y la espera de la segunda firma.
    func test4Cerrar() throws {
        try soloIPhone()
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
    func test5FirmarYReabrir() throws {
        try soloIPhone()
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
        accionTrasEscribir()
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

    /// C20 y C20b, hasta C2.
    func test7PrimeraVez() throws {
        try soloIPhone()
        abrir("primeravez")
        hay(t("Cierra cada mes", "Close every month")); foto("C20-primera-vez")
        toca("otroMes"); app.buttons[t("Agosto 2026", "August 2026")].tap()
        hay(t("Empezar con agosto", "Start with August"))
        app.buttons.containing(NSPredicate(format: "label CONTAINS %@", t("Octubre 2026", "October 2026"))).firstMatch.tap()
        toca("empezarCierre")
        hay(t("Con cuánto empezó", "Starting balances"))
        escribir(app.textFields["inicial-cheques"], "12450")
        escribir(app.textFields["inicial-visa"], "310")
        soltarCampo()
        hay(t("El de octubre empieza el 1 de octubre", "October’s starts on October 1")); foto("C20b-corte")
        toca("anadirPrevia"); foto("C20b-elegir")
        app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "1042")).firstMatch.tap()
        app.buttons["accionHoja"].tap()
        hay("1042"); foto("C20b-con-cuanto-empezo")
        toca("prepararMes")
        hay(t("En preparación", "In preparation")); foto("C20-ya-en-C2")
        toca("cuenta-cheques")
        hay(t("Escribe el saldo final", "Enter the ending balance"))
        escribir(app.textFields["saldoFinal"], "13854.60")
        hay(t("Conciliada", "Reconciled")); foto("C20-cuadra")
        atras(); atras()
        hay(t("Toca cerrar", "Next to close"))
    }

    /// C21 y C21b.
    func test8SinBanco() throws {
        try soloIPhone()
        abrir("sinbanco")
        toca("seguirCierre")
        hay(t("Aquí no hay banco conectado", "There’s no bank connected here"))
        hay(t("Falta 1 cosa para cerrar", "1 thing left before closing")); foto("C21-sin-banco")
        toca("pasoIglesia")
        hay(t("Escribe el saldo de cada cuenta", "Enter each account’s balance"))
        escribir(app.textFields["aMano"], "13999.25")
        soltarCampo()
        hay(t("La iglesia entera cuadra", "The whole church balances")); foto("C21b-iglesia"); app.swipeUp(); foto("C21b-iglesia-abajo")
        atras()
        hay(t("Todo listo para cerrar", "Everything’s ready to close"))
    }

    /// C22: trayendo, pide volver a entrar y el historial a medias, con sus dos salidas.
    func test9BancoNoListo() throws {
        try soloIPhone()
        abrir("trayendo")
        toca("seguirCierre"); foto("C22-en-C2"); toca("cuenta-cheques")
        hay(t("Trayendo movimientos", "Bringing in transactions")); foto("C22a-trayendo")
        app.terminate()
        abrir("pidelogin", rol: "tesorero")
        toca("seguirCierre"); toca("cuenta-cheques")
        hay(t("Pide a Iván García", "Ask Iván García"))
        app.terminate()
        abrir("pidelogin")
        toca("seguirCierre"); toca("cuenta-cheques")
        escribir(app.textFields["saldoFinal"], "13854.60")
        hay(t("Faltan líneas de octubre", "October lines are missing")); foto("C22b-pide-login")
        XCTAssertFalse(app.buttons["encontrarDiferencia"].exists, "la diferencia sería falsa")
        app.terminate()
        abrir("historial")
        toca("seguirCierre"); toca("cuenta-cheques")
        hay(t("Faltan las líneas del 1 al 11", "Lines from October 1 to 11 are missing")); foto("C22c-historial")
        toca("lineasDelPapel")
        app.typeText("125")
        XCTAssertFalse(app.staticTexts[t("Ya está en Tamio", "Already in Tamio")].exists, "el cheque 1047 es del 28: no pudo cobrarse el 1")
        app.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 3) + "350")
        hay(t("Ya está en Tamio", "Already in Tamio")); foto("C22c-ya-esta")
        app.buttons[t("Cerrar", "Close")].firstMatch.tap()
        toca("cerrarSinConciliar")
        hay(t("Sin conciliar con el banco", "Not reconciled with the bank")); foto("C22d-sin-conciliar")
        hay(t("Esta cuenta no se compara con el banco", "This account isn’t compared with the bank"))
        toca("conciliarDeNuevo")
        hay(t("Historial incompleto", "Incomplete history"))
    }

    /// C23: Ruth lo cierra mientras aquí se escribe el saldo.
    func testADosPersonas() throws {
        try soloIPhone()
        abrir("dos")
        toca("seguirCierre"); toca("cuenta-visa")
        escribir(app.textFields["saldoFinal"], "548.10")
        soltarCampo()
        hay(t("Ruth Garza ya cerró octubre", "Ruth Garza already closed October"))
        hay("$548.10"); foto("C23-dos-personas")
        app.buttons["verElCierre"].tap()
        hay(t("Falta la segunda firma", "Second signature missing")); foto("C23-ver-el-cierre")
    }

    /// C15: el aviso en C1, en el mes, y anotado.
    func testBElBancoCambio() {
        abrir("cambio")
        hay(t("El banco cambió 1 línea", "The bank changed 1 line")); foto("C15-en-C1")
        app.buttons.containing(NSPredicate(format: "label CONTAINS %@", t("Octubre", "October"))).firstMatch.tap()
        hay(t("Son $1.80 de diferencia", "That’s a $1.80 difference")); foto("C15-el-banco-cambio")
        toca("dejarAnotado")
        let anotado = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", t("Anotó Iván García", "Noted by Iván García"))).firstMatch
        hasta(anotado); foto("C15-anotado")
        XCTAssertFalse(app.buttons["dejarAnotado"].exists)
    }

    /// C12a, b y g: los movimientos de octubre, con octubre cerrado.
    func testCMovimientoCerrado() throws {
        try soloIPhone()
        lanzar("cerrado")
        entrar(t("Movimientos", "Transactions")); foto("C12b-antes")
        app.navigationBars.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", t("filtr", "filter"))).firstMatch.tap(); foto("C12b-filtros")
        app.buttons.matching(NSPredicate(format: "label IN %@", [t("Octubre", "October"), t("Octubre 2026", "October 2026")])).firstMatch.tap()
        if app.buttons[t("Listo", "Done")].exists { app.buttons[t("Listo", "Done")].tap() }
        hay(t("Mes cerrado", "Month closed")); foto("C12b-lista")
        let cifras = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "$"))
        // Con letra grande solo cabe un movimiento, y la cifra 0 es el total.
        let cifra = cifras.element(boundBy: ProcessInfo.processInfo.environment["CIERRE_LETRA"] == "1" ? 1 : 2)
        hasta(cifra); cifra.tap()
        hay(t("Octubre está cerrado", "October is closed")); foto("C12a-movimiento")
        app.swipeUp(); foto("C12a-movimiento-abajo")
    }

    /// C13a: el aviso sale al elegir la fecha, y «Usar el 1 de noviembre».
    func testDFechaCerrada() throws {
        try soloIPhone()
        lanzar("cerrado")
        entrar(t("Movimientos", "Transactions"))
        app.navigationBars.buttons.matching(NSPredicate(format: "label IN %@", ["Nuevo", "New", "Add", "Agregar", "Nuevo ingreso", "New income"])).firstMatch.tap()
        let fecha = app.datePickers.firstMatch
        hasta(fecha); fecha.tap()
        // El alta nace en el día del simulador: se retrocede hasta octubre.
        let hoy = Calendar.current.dateComponents([.year, .month], from: Date())
        for _ in 0..<((hoy.year! - 2026) * 12 + hoy.month! - 10) { app.buttons.matching(NSPredicate(format: "label ==[c] %@", t("Mes anterior", "Previous Month"))).firstMatch.tap(); Thread.sleep(forTimeInterval: 0.6) }
        foto("C13-calendario")
        // Con el día de la semana: las filas de la lista de detrás también dicen «30 de octubre».
        app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@ AND label CONTAINS[c] %@", t("viernes", "Friday"), t("30 de octubre", "October 30"))).firstMatch.tap()
        foto("C13-elegido")
        // Por el borde: con letra grande, abajo está el menú del método de pago.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5)).tap()
        foto("C13-despues")
        hay(t("Octubre ya está cerrado", "October is already closed")); foto("C13a-fecha-cerrada")
        XCTAssertFalse(app.keyboards.firstMatch.exists, "el teclado tapa el aviso")
        hasta(app.buttons["usarDiaAbierto"])
        app.swipeDown(velocity: .fast)
        app.textFields.firstMatch.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "tocar el importe sí saca el teclado")
        app.textFields.firstMatch.typeText("5")
        XCTAssertTrue(((app.textFields.firstMatch.value as? String) ?? "").contains("5"))
        toca("usarDiaAbierto"); foto("C13a-uno-de-noviembre")
        XCTAssertFalse(app.buttons["usarDiaAbierto"].exists)
    }

    /// C12e: un traspaso de octubre, y otro en noviembre.
    func testETraspaso() throws {
        try soloIPhone()
        lanzar("cerrado")
        entrar(t("Fondos", "Funds")); foto("C12e-fondos")
        entrar(t("Misiones", "Missions")); foto("C12e-fondo")
        // El traspaso de la maqueta es de 2026: en otro año, se elige debajo.
        let hoy = Calendar.current.component(.year, from: Date())
        boton(String(hoy)).tap()
        if hoy != 2026 { boton("2026").tap(); foto("C12e-otro-anio") }
        app.swipeUp(); foto("C12e-anio")
        boton("$300.00").tap()
        hay(t("Octubre está cerrado", "October is closed")); foto("C12e-traspaso")
    }

    /// C17 y C14: los avisos, lo que no entró, y ponerle fecha.
    func testFPorRevisar() throws {
        try soloIPhone()
        lanzar("porfirmar")
        app.tabBars.buttons[t("Por revisar", "To review")].tap()
        hay(t("Cierre de octubre", "October close")); hay(t("Ruth Garza cerró octubre", "Ruth Garza closed October")); foto("C17-avisos")
        toca("aviso-noEntro")
        hay(t("No entró: octubre ya estaba cerrado", "Didn’t go in: October was already closed")); foto("C14-no-entro")
        toca("descartar"); foto("C14-descartar")
        app.buttons[t("Cancelar", "Cancel")].exists ? app.buttons[t("Cancelar", "Cancel")].tap() : app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5)).tap()
        toca("usarDiaAbierto"); foto("C14-recien-entro")
        hay(t("entró con fecha del 1 de noviembre", "went in dated November 1")); foto("C14-entro")
        XCTAssertFalse(app.buttons["aviso-noEntro"].exists)
        // La firma es la primera de la lista: está más arriba.
        for _ in 0..<12 where !libre(app.buttons["aviso-firmaCierre"].firstMatch) { baja(true) }
        toca("aviso-firmaCierre")
        hay(t("Falta la segunda firma", "Second signature missing")); foto("C17-a-firmar")
    }

    /// C14b, c y d: un depósito, un traspaso y un cambio.
    func testMLoQueNoEntro() throws {
        try soloIPhone()
        lanzar("fuera")
        app.tabBars.buttons[t("Por revisar", "To review")].tap()
        let avisos = app.buttons.matching(identifier: "aviso-noEntro")
        hay(t("Depósito · 31 oct", "Deposit · Oct 31")); hay(t("Traspaso · 30 oct", "Transfer · Oct 30")); foto("C14-lista")
        func abre(_ texto: String) {
            let b = avisos.containing(NSPredicate(format: "label CONTAINS %@", texto)).firstMatch
            hasta(b); b.tap()
        }
        abre(t("Depósito · ", "Deposit · "))
        hay(t("El dinero sigue en caja, sin depositar.", "The money is still in the cash box")); hay(t("$180.00 en efectivo", "$180.00 in cash")); foto("C14b-deposito")
        atras()
        abre(t("Traspaso · ", "Transfer · "))
        hay(t("Los dos fondos siguen como estaban.", "Both funds stay as they were.")); foto("C14c-traspaso")
        toca("usarDiaAbierto"); hay(t("entró con fecha del 1 de noviembre", "went in dated November 1"))
        abre(t("El cambio no entró", "The change didn’t go in"))
        hay(t("Sigue como estaba", "Stays as it was")); foto("C14d-cambio")
        XCTAssertFalse(app.buttons["usarDiaAbierto"].exists, "a un cambio no se le pone otra fecha")
        toca("descartar"); foto("C14d-descartar")
        app.buttons.matching(NSPredicate(format: "label == %@", t("Descartar el cambio", "Discard the change"))).allElementsBoundByIndex.last!.tap()
        hay(t("Queda en el Registro", "It stays in the Log"))
        XCTAssertEqual(avisos.count, 1, "queda el depósito")
    }

    /// C20c y d: dejar octubre y volver a elegir. El tesorero no puede.
    func testNEmpezarPorOtro() {
        for rol in ["tesorero", "administrador"] {
            lanzar("primeravez", rol: rol)
            entrar(t("Cierre de mes", "Month-end close"))
            toca("empezarCierre"); toca("prepararMes")
            hay(t("Octubre es el primer mes que cierras", "October is the first month you’re closing"))
            foto("C20c-\(rol)")
            guard rol == "administrador" else {
                XCTAssertFalse(app.buttons["empezarPorOtro"].isEnabled)
                hay(t("Solo el administrador puede empezar por otro mes", "Only the administrator can start with another month"))
                app.terminate(); continue
            }
            toca("empezarPorOtro")
            hay(t("No se borra ningún movimiento.", "No transactions are deleted.")); foto("C20d-confirmar")
            app.buttons[t("Borrar y elegir otro mes", "Delete and pick another month")].firstMatch.tap()
            hay(t("Cierra cada mes", "Close every month")); foto("C20d-otra-vez")
        }
    }

    /// C15 desde Por revisar; y quien cerró no ve el aviso de firma.
    func testGAvisos() throws {
        try soloIPhone()
        lanzar("cambio")
        app.tabBars.buttons[t("Por revisar", "To review")].tap()
        hay(t("El banco cambió 1 línea", "The bank changed 1 line")); foto("C17-banco")
        toca("aviso-bancoCambio")
        hay(t("Son $1.80 de diferencia", "That’s a $1.80 difference"))
        app.terminate()
        lanzar("espera")
        app.tabBars.buttons[t("Por revisar", "To review")].tap()
        XCTAssertTrue(app.buttons["aviso-noEntro"].waitForExistence(timeout: 6))
        XCTAssertFalse(app.buttons["aviso-firmaCierre"].exists, "quien cerró no puede dar la segunda")
    }

    /// C17i y C17r.
    func testHInicio() throws {
        try soloIPhone()
        lanzar("medias")
        app.tabBars.buttons[t("Inicio", "Home")].tap()
        hay(t("Octubre está por cerrar", "October is due to close")); foto("C17i-por-cerrar")
        toca("cerrarDesdeInicio")
        hay(t("Faltan 3 cosas para cerrar", "3 things left before closing"))
        toca("pasoPorRevisar"); hay(t("Impiden cerrar octubre", "Keeping October from closing")); foto("C17r-de-octubre")
        app.terminate()
        lanzar("listo", rol: "tesorero")
        app.tabBars.buttons[t("Inicio", "Home")].tap()
        hay(t("Octubre está listo para cerrar", "October is ready to close")); foto("C17i-listo")
        app.terminate()
        lanzar("primeravez")
        app.tabBars.buttons[t("Inicio", "Home")].tap()
        Thread.sleep(forTimeInterval: 3)
        XCTAssertFalse(app.buttons["cerrarDesdeInicio"].exists, "nada antes del primer cierre")
    }

    /// C16.
    func testIReportes() throws {
        try soloIPhone()
        lanzar("cerrado")
        entrar(t("Reportes", "Reports"))
        hay(t("Provisional", "Provisional")); foto("C16-noviembre")
        boton(t("nov 2026", "Nov 2026")).tap(); boton(t("ctubre", "ctober")).tap()
        hay(t("Cerrado el 5 nov", "Closed Nov 5")); foto("C16a-octubre"); app.swipeUp(); foto("C16a-octubre-abajo")
        app.swipeDown()
        boton(t("Estado financiero", "Financial statement")).tap(); foto("C16b-pdf-o-reporte")
    }

    /// C19, y la secretaria no lo ve.
    func testJRegistro() throws {
        try soloIPhone()
        lanzar("cerrado")
        entrar(t("Registro", "Log"))
        boton(t("Cierres de mes", "Month-end closes")).tap()
        hay(t("Se volvió a cerrar octubre de 2026 con $14,179.25", "October 2026 was closed again at $14,179.25")); foto("C19-registro")
        app.swipeUp(); foto("C19-registro-abajo")
    }

    /// C18: el PDF desde el mes, desde la segunda firma y desde Reportes.
    func testLPDF() throws {
        try soloIPhone()
        lanzar("cerrado")
        entrar(t("Reportes", "Reports"))
        boton(t("nov 2026", "Nov 2026")).tap(); boton(t("ctubre", "ctober")).tap()
        entrar(t("Vista previa PDF, Cierre de mes", "PDF preview, Month-end close"))
        hay(t("Cierre de octubre", "October close")); hay(t("5 páginas", "5 pages")); foto("C18v-visor")
        for i in 1...4 { app.swipeUp(); foto("C18v-\(i)") }
        app.buttons[t("Cerrar", "Close")].firstMatch.tap()
        app.terminate()
        abrir("porfirmar")
        boton(t("Octubre", "October")).tap()
        toca("verPDF"); hay(t("Provisional: falta la segunda firma", "Provisional: second signature missing")); foto("C18-provisional")
        app.buttons[t("Cerrar", "Close")].firstMatch.tap()
        app.swipeDown(); app.swipeDown()
        toca("darSegundaFirma"); toca("verPDF"); foto("C18-desde-la-firma")
    }

    /// C12f: el saldo de apertura.
    func testKApertura() throws {
        try soloIPhone()
        lanzar("cerrado")
        app.tabBars.buttons[t("Ajustes", "Settings")].tap(); foto("C12f-ajustes")
        entrar(t("Iglesia", "Church")); app.swipeUp(); foto("C12f-iglesia")
        hay(t("Hay meses cerrados", "Some months are closed"))
    }

    // MARK: - iPad

    /// La app en horizontal, en una sección de la barra lateral.
    private func tableta(_ caso: String, _ seccion: (String, String) = ("Cierre de mes", "Month-end close"), rol: String = "administrador") {
        lanzar(caso, rol: rol)
        // «Registro» también empieza «Registro de servicios».
        let nombre = t(seccion.0, seccion.1)
        let fila = app.buttons.matching(NSPredicate(format: "label == %@ OR label MATCHES %@", nombre, nombre + "[, ]+[0-9].*")).firstMatch
        XCTAssertTrue(fila.waitForExistence(timeout: 20), "la barra lateral no enseña \(seccion.0)")
        fila.tap()
    }

    /// C1 con C2 a la derecha, C3 a dos columnas y C6.
    func testP1Preparar() throws {
        try soloIPad()
        tableta("medias")
        hay(t("Toca cerrar", "Next to close")); hay(t("Faltan 3 cosas para cerrar", "3 things left before closing")); foto("C1-ipad")
        XCTAssertFalse(app.buttons["revisarYCerrar"].isEnabled)
        app.buttons["mes-2026-09"].tap(); hay(t("Versión 1", "Version 1")); foto("C1-ipad-septiembre")
        app.buttons["mes-2026-10"].tap()
        toca("cuenta-visa"); foto("C3a-ipad")
        escribir(app.textFields["saldoFinal"], "548.10")
        soltarCampo()
        hay(t("Conciliada", "Reconciled")); foto("C3e-ipad")
        atras()
        hay(t("Faltan 2 cosas para cerrar", "2 things left before closing"))
        toca("pasoCaja"); escribir(app.textFields["contado"], "490"); foto("C6-ipad")
        accionTrasEscribir()
        hay(t("Falta 1 cosa para cerrar", "1 thing left before closing"))
    }

    /// C3b con C5 al lado, C3c y C3f con C4 al lado.
    func testP2Cuentas() throws {
        try soloIPad()
        tableta("nocuadra")
        toca("cuenta-cheques")
        // Con la letra al máximo la cuenta va en una columna, como en el iPhone.
        if ProcessInfo.processInfo.environment["CIERRE_LETRA"] == "1" { toca("encontrarDiferencia") }
        hay(t("Lo más probable", "Most likely")); foto("C3b-ipad")
        XCTAssertFalse(app.buttons["encontrarDiferencia"].exists)
        toca("apuntarCargo"); foto("C5p-ipad"); app.buttons["accionHoja"].tap()
        if ProcessInfo.processInfo.environment["CIERRE_LETRA"] == "1" { hay(t("Conciliada", "Reconciled")); atras() }
        hay(t("Cuadra, pero quedan 2 líneas", "Balances, but 2 lines are left")); foto("C3c-ipad")
        app.terminate()
        tableta("anotada")
        toca("cuenta-cheques")
        if ProcessInfo.processInfo.environment["CIERRE_LETRA"] == "1" { toca("verPartidas") }
        hay(t("Depósitos en tránsito", "Deposits in transit")); foto("C3f-ipad")
    }

    /// C2 listo, C7, C8, C9, C10 y C11.
    func testP3Cerrar() throws {
        try soloIPad()
        tableta("listo", rol: "tesorero")
        hay(t("Todo listo para cerrar", "Everything’s ready to close"))
        toca("pasoIglesia"); foto("C7-ipad"); atras()
        app.buttons["revisarYCerrar"].tap(); foto("C8-ipad")
        app.buttons["accionHoja"].tap()
        hay(t("Octubre ya está bloqueado", "October is already locked")); foto("C9e-ipad")
        app.terminate()
        tableta("porfirmar")
        toca("darSegundaFirma"); foto("C9-ipad")
        app.buttons["accionHoja"].tap()
        hay(t("Cerrado el", "Closed")); foto("C10-ipad")
        toca("reabrirMes"); foto("C11-ipad")
        app.buttons[t("Cerrar", "Close")].firstMatch.tap()
        app.terminate()
        tableta("v2", rol: "tesorero"); hay(t("Versión 2", "Version 2")); foto("C10b-ipad")
        toca("verPDF"); foto("C18v-ipad")
    }

    /// C20, C21, C22, C23 y C15.
    func testP4Casos() throws {
        try soloIPad()
        tableta("primeravez"); hay(t("Cierra cada mes", "Close every month")); foto("C20-ipad")
        toca("empezarCierre"); hay(t("Con cuánto empezó", "Starting balances")); foto("C20b-ipad")
        toca("prepararMes"); hay(t("Faltan 4 cosas para cerrar", "4 things left before closing")); foto("C20-ipad-ya")
        app.terminate()
        tableta("sinbanco"); foto("C21-ipad")
        toca("pasoIglesia"); escribir(app.textFields["aMano"], "13999.25")
        soltarCampo(); foto("C21b-ipad")
        app.terminate()
        tableta("pidelogin"); toca("cuenta-cheques"); foto("C22-ipad")
        app.terminate()
        tableta("cambio"); hay(t("Son $1.80 de diferencia", "That’s a $1.80 difference")); foto("C15-ipad")
        app.terminate()
        tableta("dos"); toca("cuenta-visa"); escribir(app.textFields["saldoFinal"], "548.10")
        soltarCampo()
        hay(t("Ruth Garza ya cerró octubre", "Ruth Garza already closed October")); foto("C23-ipad")
        app.buttons["verElCierre"].tap()
        hay(t("Falta la segunda firma", "Second signature missing"))
    }

    /// C14b y C20d en el iPad.
    func testP6Nuevos() throws {
        try soloIPad()
        tableta("fuera", ("Por revisar", "To review"))
        app.buttons.matching(identifier: "aviso-noEntro").element(boundBy: 2).tap()
        hay(t("Lo que se quiso cambiar", "What was going to change")); foto("C14d-ipad")
        app.terminate()
        tableta("primeravez"); toca("empezarCierre"); toca("prepararMes")
        toca("empezarPorOtro"); foto("C20d-ipad")
        app.buttons[t("Borrar y elegir otro mes", "Delete and pick another month")].firstMatch.tap()
        hay(t("Cierra cada mes", "Close every month")); foto("C20d-ipad-otra-vez")
    }

    /// C12, C16, C17 y C19 en sus pantallas.
    func testP5Resto() throws {
        try soloIPad()
        tableta("listo", ("Inicio", "Home")); foto("C17i-ipad")
        app.terminate()
        tableta("porfirmar", ("Por revisar", "To review")); foto("C17-ipad")
        toca("aviso-noEntro"); foto("C14-ipad")
        app.terminate()
        tableta("cerrado", ("Reportes", "Reports"))
        XCTAssertTrue(app.buttons[t("Estado financiero", "Financial statement")].firstMatch.waitForExistence(timeout: 20))
        boton(t("noviembre 2026", "November 2026")).tap(); boton(t("ctubre", "ctober")).tap()
        let hojas = app.buttons.matching(NSPredicate(format: "label == %@", t("Cierre de mes", "Month-end close"))).allElementsBoundByIndex
        XCTAssertGreaterThan(hojas.count, 1, "en octubre sale la hoja del cierre")
        hojas.max { $0.frame.minX < $1.frame.minX }!.tap(); Thread.sleep(forTimeInterval: 1.5)
        foto("C16-ipad")
        app.terminate()
        tableta("cerrado", ("Registro", "Log")); foto("C19-ipad")
        app.terminate()
        tableta("cerrado", ("Gastos", "Expenses")); foto("C12-ipad")
    }
}
