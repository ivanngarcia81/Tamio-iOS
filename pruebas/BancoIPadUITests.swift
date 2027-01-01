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
/// Solo leen, salvo `testEmparejarYDeshacer` y `testConectarConPlaid`, que
/// escriben en el servidor y lo dejan como estaba.
final class BancoIPadUITests: XCTestCase {

    var app: XCUIApplication!

    override func setUpWithError() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "solo iPad")
        // **Desde el 7-oct-2026 el banco habla con Plaid de PRODUCCIÓN**: First
        // Platypus y `user_good` ya no existen, y las líneas de sandbox de la
        // Iglesia de prueba (las de $777.13, `e2e-f4-*`) se borraron al pasar.
        // Sin sandbox estas pruebas fallarían con mensajes que no dicen eso, así
        // que se saltan. Para correrlas hace falta volver a un entorno de
        // sandbox y pasarles `TEST_RUNNER_BANCO_SANDBOX=1` (ver `docs/PLAID.md`).
        try XCTSkipUnless(ProcessInfo.processInfo.environment["BANCO_SANDBOX"] == "1",
                          "el banco está en producción: estas pruebas piden sandbox (TEST_RUNNER_BANCO_SANDBOX=1)")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .landscapeLeft
        app = XCUIApplication()
        // `iglesiaConfigurada`: la iglesia de conectar desde cero se llama
        // «Mi Iglesia», el nombre de fábrica, y sin la bandera la app le pide
        // configurarla encima de todo (`ConfiguracionInicialView.haceFalta`).
        app.launchArguments = ["-prefs.bienvenidaVista", "1", "-bloqueo.biometrico", "NO",
                               "-prefs.iglesiaConfigurada", "YES", "-prefs.traerDatosOfrecido", "YES",
                               "-AppleLanguages", "(es)", "-AppleLocale", "es_US"]
        app.launch()
        try entrarSiHaceFalta()
    }

    private func parada(_ nombre: String, segundos: Double = 4) {
        print("MARCA: \(nombre)")
        fflush(stdout)
        Thread.sleep(forTimeInterval: segundos)
        #if !targetEnvironment(simulator)
        // En un aparato de verdad no hay `simctl io` desde fuera: la captura
        // va como adjunto del .xcresult (`xcresulttool export attachments`).
        let captura = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        captura.name = nombre
        captura.lifetime = .keepAlways
        add(captura)
        #endif
    }

    /// La pantalla de acceso, si sale: correo, contraseña y «Entrar».
    private func entrarSiHaceFalta() throws {
        let correo = app.textFields["Correo"]
        guard correo.waitForExistence(timeout: 6) else { return }
        let clave = ProcessInfo.processInfo.environment["CLAVE_PRUEBA"] ?? ""
        try XCTSkipIf(clave.isEmpty, "falta TEST_RUNNER_CLAVE_PRUEBA para entrar")
        correo.tap()
        // `CORREO_PRUEBA` para entrar en otra iglesia (la de conectar desde
        // cero, que tiene que estar sin banco).
        correo.typeText(ProcessInfo.processInfo.environment["CORREO_PRUEBA"] ?? "ig07644+prueba@gmail.com")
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
        app.bandejaEnTodosLosMeses()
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

    /// **1a y la ventana de Plaid, de verdad, y lo deja como estaba.** Necesita
    /// una iglesia en USD, SIN banco y con el administrador: la Iglesia de
    /// prueba ya tiene tres, así que se corre con otra cuenta
    /// (`TEST_RUNNER_CORREO_PRUEBA`) y en otro simulador, para no perder la
    /// sesión de la Iglesia de prueba. Usuario de sandbox `user_good`.
    ///
    /// Las pantallas de Plaid no son nuestras y cambian: en vez de un guion
    /// fijo, en cada vuelta hace lo primero que reconozca y deja el árbol en el
    /// log (`ARBOL`) para ver dónde se atascó. Al final desconecta.
    func testConectarConPlaid() {
        guard conectarConPlaid() else { return }
        // De vuelta en Ajustes › Banco: la conexión nueva, con sus cuentas.
        parada("C-recien-conectado", segundos: 2)
        // El aviso de Plaid trae las líneas unos segundos después.
        parada("C-tras-el-aviso", segundos: 20)
        desconectarDesdeAjustes()
    }

    /// **H: «Trayendo movimientos…»**, el estado real de justo después de
    /// conectar: la bandeja se abre en cuanto se cierra la ventana de Plaid.
    /// Luego la bandeja normal, y el mes de antes, que en «Mi Iglesia» no
    /// tiene nada (el banco trae desde el día 1 del mes en que se conecta). **Deja el banco conectado**
    /// para `testVolverAEntrar`.
    func testConectarYTraer() {
        guard conectarConPlaid() else { return }
        let banco = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Banco'")).allElementsBoundByIndex
            .filter { $0.exists && $0.isHittable }.min(by: { $0.frame.minX < $1.frame.minX })
        XCTAssertNotNil(banco, "no aparece Banco en la barra lateral")
        banco?.tap()
        parada("H-trayendo", segundos: 1)
        let sinApuntar = boton("Sin apuntar")
        XCTAssertTrue(sinApuntar.waitForExistence(timeout: 60), "no terminó de traer")
        parada("A-mi-iglesia", segundos: 2)
        let antes = Calendar.current.date(byAdding: .month, value: -1, to: Date())!
        app.bandejaEnElMes(antes)
        parada("B-mes-de-antes-sin-nada", segundos: 2)
    }

    /// Solo mira la bandeja tal como esté y con todos los meses. Para H se pone antes la
    /// conexión en `historial = 'trayendo'` (con sandbox dura un segundo).
    func testMirarBandeja() {
        let banco = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Banco'")).allElementsBoundByIndex
            .filter { $0.exists && $0.isHittable }.min(by: { $0.frame.minX < $1.frame.minX })
        XCTAssertNotNil(banco, "no aparece Banco en la barra lateral")
        banco?.tap()
        parada("bandeja", segundos: 6)
        app.bandejaEnTodosLosMeses()
        parada("todos-los-meses", segundos: 2)
    }

    /// **B y 1c: el banco pide volver a entrar.** Necesita que antes se haya
    /// mandado el aviso `ITEM/ERROR` de sandbox (`probar-aviso` de la función
    /// `banco`) a la conexión de «Mi Iglesia». Entra otra vez con la ventana
    /// de Plaid y, al final, desconecta.
    func testVolverAEntrar() {
        let banco = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Banco'")).allElementsBoundByIndex
            .filter { $0.exists && $0.isHittable }.min(by: { $0.frame.minX < $1.frame.minX })
        XCTAssertNotNil(banco, "no aparece Banco en la barra lateral")
        banco?.tap()
        let franja = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'pide que vuelvas a entrar'")).firstMatch
        XCTAssertTrue(franja.waitForExistence(timeout: 20), "no sale la franja de volver a entrar")
        parada("B-pide-login")
        abrirAjustesBanco()
        let volver = app.buttons["Volver a entrar"]
        XCTAssertTrue(volver.waitForExistence(timeout: 10), "no está «Volver a entrar» en Ajustes")
        parada("1c-pide-login")
        volver.tap()
        activarSegundoFactorSiLoPide()
        XCTAssertTrue(recorrerPlaid(), "la ventana de Plaid no terminó")
        let reparado = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Actualizado'")).firstMatch
        XCTAssertTrue(reparado.waitForExistence(timeout: 40), "no volvió a «Actualizado…»")
        parada("1c-reparado", segundos: 2)
        desconectarDesdeAjustes()
    }

    private func abrirAjustesBanco() {
        let config = boton("Configuración")
        XCTAssertTrue(config.waitForExistence(timeout: 40))
        config.tap()
        // Dos «Banco»: el de la barra lateral de la app y el de Ajustes. El de
        // Ajustes es el que está más a la derecha.
        let bancos = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Banco'")).allElementsBoundByIndex
        bancos.filter { $0.exists && $0.isHittable }.max(by: { $0.frame.minX < $1.frame.minX })?.tap()
    }

    /// Ajustes › Banco › «Conectar banco» y la ventana de Plaid hasta el
    /// final. Vuelve con la conexión hecha, en Ajustes › Banco.
    /// **El segundo factor es obligatorio para conectar** (7-oct, `banco` v17):
    /// sin él, «Conectar banco» abre antes la hoja del alta. La prueba lee la
    /// clave que enseña y escribe el código, y la app sigue sola hasta Plaid.
    /// Si la cuenta ya lo tiene, no sale nada y no hace nada.
    private func activarSegundoFactorSiLoPide() {
        guard app.staticTexts["Activar la verificación en dos pasos"].waitForExistence(timeout: 8) else { return }
        let clave = app.staticTexts.matching(NSPredicate(format: "label MATCHES '^[A-Z2-7]{4}( [A-Z2-7]{1,4})+$'")).firstMatch
        XCTAssertTrue(clave.waitForExistence(timeout: 20), "la hoja no enseñó la clave")
        let secreto = clave.label.replacingOccurrences(of: " ", with: "")
        parada("segundo-factor", segundos: 1)
        app.textFields.firstMatch.tap()
        app.textFields.firstMatch.typeText(SegundoFactorYPlaidUITests.totp(secreto))
    }

    private func conectarConPlaid() -> Bool {
        abrirAjustesBanco()
        let conectar = app.buttons["Conectar banco"]
        guard conectar.waitForExistence(timeout: 10) else {
            XCTFail("no está «Conectar banco»: ¿la iglesia ya tiene banco?"); return false
        }
        parada("1a-sin-banco")
        conectar.tap()
        activarSegundoFactorSiLoPide()
        XCTAssertTrue(recorrerPlaid(), "la ventana de Plaid no terminó")
        let desconectar = app.buttons["Desconectar banco…"]
        XCTAssertTrue(desconectar.waitForExistence(timeout: 40), "no aparece la conexión")
        return desconectar.exists
    }

    /// La ventana de Plaid, paso a paso, hasta que se cierra.
    private func recorrerPlaid() -> Bool {
        let web = app.webViews.firstMatch
        XCTAssertTrue(web.waitForExistence(timeout: 30), "no se abrió la ventana de Plaid")
        for vuelta in 1...20 {
            Thread.sleep(forTimeInterval: 3)
            quitarPresentacionDelTeclado()
            // Volvió a Tamio: la ventana se cerró.
            if !app.webViews.firstMatch.exists { return true }
            let paso = pasoDePlaid()
            print("PLAID \(vuelta): \(paso)")
            parada("plaid-\(vuelta)-\(paso)", segundos: 1)
            if paso == "nada" { print("ARBOL:\n\(app.debugDescription)") }
        }
        return false
    }

    private func desconectarDesdeAjustes() {
        let desconectar = app.buttons["Desconectar banco…"]
        XCTAssertTrue(desconectar.waitForExistence(timeout: 10))
        desconectar.tap()
        let si = app.alerts.buttons["Desconectar"]
        XCTAssertTrue(si.waitForExistence(timeout: 5))
        parada("1e-desconectar", segundos: 2)
        si.tap()
        XCTAssertTrue(app.buttons["Conectar banco"].waitForExistence(timeout: 30), "no volvió a «sin banco»")
        parada("1a-otra-vez-sin-banco", segundos: 2)
    }

    /// **E: sin internet y el banco que no contesta**, con el interruptor de
    /// DEBUG `-banco.simular` (el simulador usa la red del Mac). Solo mira.
    func testSinInternetYError() {
        for (modo, nombre) in [("sinInternet", "E-sin-internet"), ("fallo", "E-fallo")] {
            app.terminate()
            app.launchArguments += ["-banco.simular", modo]
            app.launch()
            let banco = boton("Banco")
            XCTAssertTrue(banco.waitForExistence(timeout: 40))
            banco.tap()
            app.bandejaEnTodosLosMeses()
            let actualizar = app.buttons["Actualizar"]
            XCTAssertTrue(actualizar.waitForExistence(timeout: 10), "no está «Actualizar»")
            actualizar.tap()
            parada(nombre)
            if modo == "sinInternet" {
                // El detalle de una línea también lo dice, sin acciones.
                let linea = app.buttons.matching(NSPredicate(format: "label CONTAINS '777.13'")).firstMatch
                if linea.waitForExistence(timeout: 5) { linea.tap(); parada("E-sin-internet-detalle") }
            } else {
                // A la tercera: «tiene problemas; lo intentamos solos cada hora».
                for _ in 0..<2 {
                    let reintentar = app.buttons["Reintentar"]
                    if reintentar.waitForExistence(timeout: 5) { reintentar.tap() }
                    Thread.sleep(forTimeInterval: 2)
                }
                parada("E-fallo-tres-veces")
            }
            app.launchArguments.removeLast(2)
        }
    }

    /// La presentación del teclado bilingüe («Type español e inglés ·
    /// Continue») sale la primera vez que se teclea en un simulador nuevo y
    /// tapa media pantalla. Es del sistema: XCUITest no la quita solo.
    private func quitarPresentacionDelTeclado() {
        let aviso = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Type '")).firstMatch
        guard aviso.exists else { return }
        let seguir = app.buttons.matching(NSPredicate(format: "label == 'Continue'")).allElementsBoundByIndex
            .last(where: { $0.isHittable })
        seguir?.tap()
        print("PLAID: quitada la presentación del teclado")
    }

    /// Lo primero que se reconoce en la ventana de Plaid, hecho. Devuelve qué
    /// fue, para el nombre de la captura.
    private func pasoDePlaid() -> String {
        let web = app.webViews.firstMatch
        func btn(_ textos: [String]) -> XCUIElement? {
            for t in textos {
                let b = web.buttons.matching(NSPredicate(format: "label ==[c] %@", t)).firstMatch
                if b.exists && b.isHittable { return b }
            }
            return nil
        }
        func campo(_ nombres: [String]) -> XCUIElement? {
            for n in nombres {
                for q in [web.textFields, web.secureTextFields] {
                    let c = q.matching(NSPredicate(format: "label CONTAINS[c] %@ OR placeholderValue CONTAINS[c] %@", n, n)).firstMatch
                    if c.exists { return c }
                }
            }
            return nil
        }
        // Credenciales del banco de sandbox.
        // Una sola vez: si Plaid tarda en pasar de pantalla, volver a teclear
        // escribe «user_gooduser_good». Se envía con Intro, porque el teclado
        // tapa «Enviar» y el botón deja de ser tocable.
        if let usuario = campo(["Username", "usuario"]), let clave = campo(["Password", "contraseña"]) {
            if (usuario.value as? String ?? "").contains("user_good") {
                if let enviar = btn(["Submit", "Enviar"]) { enviar.tap() }
                return "credenciales-esperando"
            }
            usuario.tap(); quitarPresentacionDelTeclado(); usuario.typeText("user_good")
            clave.tap(); quitarPresentacionDelTeclado(); clave.typeText("pass_good\n")
            return "credenciales"
        }
        // El banco en la lista (o buscarlo).
        let platypus = web.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'First Platypus'")).firstMatch
        if platypus.exists && platypus.isHittable { platypus.tap(); return "banco" }
        if let buscar = campo(["Search", "Buscar"]) {
            buscar.tap(); quitarPresentacionDelTeclado(); buscar.typeText("First Platypus")
            return "buscar"
        }
        // El teléfono de «recordarme»: se salta.
        if let sin = btn(["Continue without phone number", "Continuar sin número de teléfono",
                          "Continue as guest", "Continuar como invitado", "Not now", "Ahora no"]) {
            sin.tap(); return "sin-telefono"
        }
        if let seguir = btn(["Continue", "Continuar", "Submit", "Enviar", "Done", "Listo", "Terminar",
                             "Allow", "Permitir", "Connect account information", "Conectar"]) {
            seguir.tap(); return "continuar"
        }
        return "nada"
    }

    /// **4a y 4b: «Visto en el banco».** El corte `e2e-f5-corte` (sembrado a
    /// mano, depositado con el depósito de $910 que llegó como $906.93 y su
    /// comisión) en la lista y en su detalle, y un gasto emparejado solo
    /// (Office Depot, con la Visa). Solo mira.
    func testVistoEnBanco() {
        let depositos = boton("Depósitos")
        XCTAssertTrue(depositos.waitForExistence(timeout: 40))
        depositos.tap()
        let depositados = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Depositados'")).firstMatch
        if depositados.waitForExistence(timeout: 5) { depositados.tap() }
        let corte = app.buttons.matching(NSPredicate(format: "label CONTAINS 'prueba banco'")).firstMatch
        XCTAssertTrue(corte.waitForExistence(timeout: 10), "no está el corte e2e-f5")
        parada("4b-lista-depositos")
        corte.tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Visto en el banco'")).firstMatch
                        .waitForExistence(timeout: 5), "el corte no dice «Visto en el banco»")
        parada("4a-corte")

        // Office Depot (con la Visa 4b). La fila no es un botón con etiqueta:
        // se toca su texto, el de más a la izquierda (el detalle lo repite).
        boton("Gastos").tap()
        let textos = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Office Depot'"))
        XCTAssertTrue(textos.firstMatch.waitForExistence(timeout: 10), "no está el gasto de Office Depot")
        textos.allElementsBoundByIndex.filter(\.isHittable).min(by: { $0.frame.minX < $1.frame.minX })?.tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Visto en el banco'")).firstMatch
                        .waitForExistence(timeout: 5), "el gasto no dice «Visto en el banco»")
        parada("4a-movimiento")
        // 4b en la lista de Gastos: la marca pequeña se lee «Visto en el banco
        // el…» (el detalle dice «Visto en el banco · …»).
        let marcas = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Visto en el banco el'"))
        XCTAssertGreaterThan(marcas.count, 0, "la lista de Gastos no lleva la marca del banco")
    }

    /// **D: «Banco y libros» en Reportes.** La tarjeta de Iglesia Checking (con
    /// diferencia) y la de Visa 4b (cuadra), y un renglón que lleva a la
    /// bandeja ya filtrada. Solo mira.
    func testBancoYLibros() {
        let reportes = boton("Reportes")
        XCTAssertTrue(reportes.waitForExistence(timeout: 40))
        reportes.tap()
        let tarjeta = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'BANCO Y LIBROS'")).firstMatch
        XCTAssertTrue(tarjeta.waitForExistence(timeout: 10), "no sale la tarjeta «Banco y libros»")
        parada("D-banco-y-libros")
        app.swipeUp(velocity: .slow)
        parada("D-cuadra")
        app.swipeDown(velocity: .slow)
        let renglon = app.buttons.matching(NSPredicate(format: "label CONTAINS 'sin apuntar'")).firstMatch
        XCTAssertTrue(renglon.waitForExistence(timeout: 5), "no hay renglón «sin apuntar»")
        renglon.tap()
        XCTAssertTrue(app.staticTexts["Banco"].waitForExistence(timeout: 5) || boton("Sin apuntar").waitForExistence(timeout: 5),
                      "el renglón no llevó a la bandeja")
        parada("D-a-la-bandeja")
    }

    /// **G: «Crear movimiento con estos datos».** Escribe en el servidor: crea
    /// un gasto con la línea «Service Fee −$35.07» de Iglesia Checking y la
    /// empareja con él. Lo deshace quien la corre (ver `docs/PLAID.md`).
    func testCrearDesdeElBanco() {
        let banco = boton("Banco")
        XCTAssertTrue(banco.waitForExistence(timeout: 40))
        banco.tap()
        app.bandejaEnTodosLosMeses()
        let linea = app.buttons.matching(NSPredicate(format: "label CONTAINS '35.07'")).firstMatch
        XCTAssertTrue(linea.waitForExistence(timeout: 5), "no está la línea de 35.07")
        linea.tap()
        let crear = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Crear movimiento con estos datos'")).firstMatch
        XCTAssertTrue(crear.waitForExistence(timeout: 5), "no está «Crear movimiento con estos datos»")
        crear.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Desde el banco'")).firstMatch
                        .waitForExistence(timeout: 5), "la hoja no enseña la línea del banco")
        parada("G-hoja")
        app.buttons["Guardar"].tap()
        // Sale de Sin apuntar cuando el servidor tiene la pareja.
        let sigue = app.buttons.matching(NSPredicate(format: "label CONTAINS '35.07'")).firstMatch
        let fuera = NSPredicate(format: "exists == false")
        expectation(for: fuera, evaluatedWith: sigue)
        waitForExpectations(timeout: 30)
        parada("G-emparejada")
        boton("Emparejados").tap()
        let emparejada = app.buttons.matching(NSPredicate(format: "label CONTAINS '35.07'")).firstMatch
        XCTAssertTrue(emparejada.waitForExistence(timeout: 5), "no aparece en Emparejados")
        emparejada.tap()
        parada("G-en-emparejados")
    }

    /// **3b: «Comisión del banco».** Escribe en el servidor: deshace la pareja
    /// del depósito de $910 que llegó como $906.93 y la rehace eligiendo la
    /// comisión, que crea un gasto nuevo de $3.07 y lo liga a la pareja.
    func testComisionDelBanco() {
        let banco = boton("Banco")
        XCTAssertTrue(banco.waitForExistence(timeout: 40))
        banco.tap()
        app.bandejaEnTodosLosMeses()
        // Si una corrida anterior se quedó a medias, la línea ya está suelta.
        boton("Emparejados").tap()
        let emparejada = app.buttons.matching(NSPredicate(format: "label CONTAINS '906.93'")).firstMatch
        if emparejada.waitForExistence(timeout: 5) {
            emparejada.tap()
            app.buttons["Deshacer pareja"].tap()
        }
        boton("Sin apuntar").tap()
        let linea = app.buttons.matching(NSPredicate(format: "label CONTAINS '906.93'")).firstMatch
        XCTAssertTrue(linea.waitForExistence(timeout: 10), "no volvió a Sin apuntar")
        linea.tap()
        // Con un solo candidato ya viene elegido: tocarlo lo soltaría.
        let comision = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Comisión del banco'")).firstMatch
        if !comision.waitForExistence(timeout: 3) {
            let candidato = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Difiere'")).firstMatch
            XCTAssertTrue(candidato.waitForExistence(timeout: 5), "no hay candidato con diferencia")
            candidato.tap()
        }
        XCTAssertTrue(comision.waitForExistence(timeout: 5), "no está la opción «Comisión del banco»")
        comision.tap()
        parada("3b-comision-elegida")
        app.buttons["Emparejar con diferencia"].tap()
        let sigue = app.buttons.matching(NSPredicate(format: "label CONTAINS '906.93' AND label CONTAINS 'DEPOSIT'")).firstMatch
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: sigue)
        waitForExpectations(timeout: 30)
        boton("Emparejados").tap()
        let otraVez = app.buttons.matching(NSPredicate(format: "label CONTAINS '906.93'")).firstMatch
        XCTAssertTrue(otraVez.waitForExistence(timeout: 5), "no volvió a Emparejados")
        otraVez.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'son una comisión'")).firstMatch
                        .waitForExistence(timeout: 5), "la pareja no dice que la diferencia es una comisión")
        parada("3d-con-la-comision-nueva")
    }

    /// A, 2b y 2c: la bandeja con sus tres listas y la columna de detalle.
    func testBandeja() {
        let banco = boton("Banco")
        XCTAssertTrue(banco.waitForExistence(timeout: 40), "no aparece la fila Banco en la barra lateral")
        // Control: el título grande de la pantalla hermana.
        boton("Depósitos").tap()
        parada("control-depositos", segundos: 3)
        banco.tap()
        app.bandejaEnTodosLosMeses()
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

/// **Lo del banco que ya le llega al iPhone** (su diseño propio, 1a–6c, está
/// por hacer): la marca en las listas, «Visto en el banco» en los detalles y
/// «Banco y libros» en Reportes. Con la Iglesia de prueba abierta. Solo mira.
/// En un aparato de verdad las capturas van como adjuntos del .xcresult.
final class BancoIPhoneUITests: XCTestCase {

    var app: XCUIApplication!

    override func setUpWithError() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "solo iPhone")
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .portrait
        app = XCUIApplication()
        // `-prefs.idioma espanol`: el aparato de Iván tiene la app en inglés y
        // las pruebas buscan los rótulos en español. Solo vale para esta corrida.
        app.launchArguments = ["-prefs.bienvenidaVista", "1", "-bloqueo.biometrico", "NO",
                               "-prefs.iglesiaConfigurada", "YES", "-prefs.traerDatosOfrecido", "YES",
                               "-prefs.idioma", "espanol",
                               "-AppleLanguages", "(es)", "-AppleLocale", "es_US"]
        app.launch()
    }

    /// Con el banco en producción, lo que hay conectado es una cuenta DE VERDAD:
    /// el 1-ene-2027 la suite entera corrió `testDesconectarIPhone` y soltó el
    /// KeyBank de la Iglesia de prueba, que solo se recupera volviendo a entrar
    /// en el banco. Y las demás buscan líneas de sandbox que ya no existen.
    private func pideSandbox() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["BANCO_SANDBOX"] == "1",
                          "el banco está en producción: pide sandbox (TEST_RUNNER_BANCO_SANDBOX=1)")
    }

    private func parada(_ nombre: String, segundos: Double = 3) {
        print("MARCA: \(nombre)")
        fflush(stdout)
        Thread.sleep(forTimeInterval: segundos)
        let captura = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        captura.name = nombre
        captura.lifetime = .keepAlways
        add(captura)
    }

    private func boton(_ empieza: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", empieza)).firstMatch
    }

    private func tesoreria() {
        let tab = app.tabBars.buttons["Tesorería"]
        XCTAssertTrue(tab.waitForExistence(timeout: 40), "no está la pestaña Tesorería")
        tab.tap()
        // Un segundo toque vuelve a la raíz del hub si se quedó dentro.
        tab.tap()
    }

    /// El hub de Tesorería, para ver los mosaicos (el degradado). Entra con
    /// `CORREO_PRUEBA`/`CLAVE_PRUEBA` si el simulador no tiene sesión.
    func testHubTesoreria() throws {
        let correo = app.textFields["Correo"]
        if correo.waitForExistence(timeout: 6) {
            let clave = ProcessInfo.processInfo.environment["CLAVE_PRUEBA"] ?? ""
            try XCTSkipIf(clave.isEmpty, "falta TEST_RUNNER_CLAVE_PRUEBA para entrar")
            correo.tap()
            correo.typeText(ProcessInfo.processInfo.environment["CORREO_PRUEBA"] ?? "ig07644+prueba@gmail.com")
            let campo = app.secureTextFields["Contraseña"]
            campo.tap()
            campo.typeText(clave)
            app.buttons["Entrar"].tap()
        }
        tesoreria()
        XCTAssertTrue(boton("Movimientos").waitForExistence(timeout: 20), "no se ve el hub de Tesorería")
        parada("hub-tesoreria", segundos: 3)
        // El mosaico Banco (solo en iglesias en dólares) y adónde lleva.
        let banco = boton("Banco")
        if banco.waitForExistence(timeout: 3) {
            banco.tap()
            parada("banco-desde-el-hub", segundos: 3)
        }
    }

    /// El hub de Secretaría, para ver sus mosaicos. Necesita sesión.
    func testHubSecretaria() {
        let tab = app.tabBars.buttons["Secretaría"]
        XCTAssertTrue(tab.waitForExistence(timeout: 40), "no está la pestaña Secretaría")
        tab.tap()
        tab.tap()
        parada("hub-secretaria", segundos: 3)
    }

    /// **La bandeja del iPhone y sus hojas** (2a–2c, 3a, 3b, 3d). En «Mi
    /// Iglesia» con un banco de sandbox y los gastos `e2e-f5i-*`: mira la
    /// diferencia del Uber de $5.40 sin emparejar, empareja el de $6.33 y lo
    /// deshace deslizando. Lo deja como estaba.
    /// Solo mira: la etiqueta de la cuenta en «Pagos a la tarjeta» va en un
    /// renglón y cede el título (se partía en dos y se montaba encima).
    func testPagoTarjetaIPhone() throws {
        try pideSandbox()
        tesoreria()
        let banco = boton("Banco")
        XCTAssertTrue(banco.waitForExistence(timeout: 20), "no está el mosaico Banco")
        banco.tap()
        app.bandejaEnTodosLosMeses()
        let seccion = app.staticTexts["PAGOS A LA TARJETA"]
        for _ in 0..<12 where !seccion.isHittable { app.swipeUp() }
        XCTAssertTrue(seccion.exists, "no está «Pagos a la tarjeta»")
        app.swipeUp()
        parada("pago-tarjeta")
    }

    /// El engranaje de la bandeja abre Ajustes › Banco encima. Solo mira.
    func testAjustesDesdeLaBandejaIPhone() throws {
        try pideSandbox()
        tesoreria()
        let banco = boton("Banco")
        XCTAssertTrue(banco.waitForExistence(timeout: 20), "no está el mosaico Banco")
        banco.tap()
        let engranaje = app.navigationBars.buttons["Ajustes del banco"]
        XCTAssertTrue(engranaje.waitForExistence(timeout: 10), "no está el engranaje en la bandeja")
        parada("bandeja-engranaje")
        engranaje.tap()
        XCTAssertTrue(app.staticTexts["CUENTAS"].waitForExistence(timeout: 10), "no abrió Ajustes › Banco")
        parada("bandeja-ajustes-banco")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(engranaje.waitForExistence(timeout: 5), "no volvió a la bandeja")
    }

    /// Los montos de las tres listas: rojo lo que sale, verde lo que entra
    /// (1-oct). Solo mira.
    func testColoresBandejaIPhone() throws {
        try pideSandbox()
        tesoreria()
        let banco = boton("Banco")
        XCTAssertTrue(banco.waitForExistence(timeout: 20), "no está el mosaico Banco")
        banco.tap()
        app.bandejaEnTodosLosMeses()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Uber'")).firstMatch
                        .waitForExistence(timeout: 10), "no hay líneas")
        parada("colores-sin-apuntar")
        app.swipeUp()
        parada("colores-sin-apuntar-abajo")
        app.swipeDown()
        boton("Sin llegar").tap()
        parada("colores-sin-llegar")
        boton("Emparejados").tap()
        parada("colores-emparejados")
    }

    func testBandejaIPhone() throws {
        try pideSandbox()
        tesoreria()
        let banco = boton("Banco")
        XCTAssertTrue(banco.waitForExistence(timeout: 20), "no está el mosaico Banco")
        banco.tap()
        app.bandejaEnTodosLosMeses()
        let linea540 = app.buttons.matching(NSPredicate(format: "label CONTAINS '5.40'")).firstMatch
        XCTAssertTrue(linea540.waitForExistence(timeout: 10), "no está el Uber de 5.40")
        parada("2a-sin-apuntar")

        // 3a y 3b con diferencia: solo mirar.
        linea540.tap()
        XCTAssertTrue(app.navigationBars["Línea del banco"].waitForExistence(timeout: 5), "no se abrió la hoja")
        parada("3a-linea")
        let difiere = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Difiere'")).firstMatch
        XCTAssertTrue(difiere.waitForExistence(timeout: 5), "no hay candidato con diferencia")
        difiere.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '¿QUÉ SON'")).firstMatch
                        .waitForExistence(timeout: 5), "no sale «¿Qué son los $X?»")
        parada("3b-emparejar-con-diferencia")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["Cerrar"].tap()

        // Emparejar el de 6.33 desde la hoja.
        let linea633 = app.buttons.matching(NSPredicate(format: "label CONTAINS '6.33'")).firstMatch
        XCTAssertTrue(linea633.waitForExistence(timeout: 5))
        linea633.tap()
        let mismo = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Mismo monto'")).firstMatch
        XCTAssertTrue(mismo.waitForExistence(timeout: 5), "no hay candidato del mismo monto")
        mismo.tap()
        parada("3b-mismo-monto", segundos: 2)
        app.buttons["Emparejar"].tap()
        XCTAssertTrue(app.navigationBars["Línea del banco"].waitForNonExistence(timeout: 20), "la hoja no se cerró")

        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Sin llegar'")).firstMatch.tap()
        parada("2b-sin-llegar")
        app.buttons["Emparejados"].tap()
        let emparejada = app.buttons.matching(NSPredicate(format: "label CONTAINS '6.33'")).firstMatch
        XCTAssertTrue(emparejada.waitForExistence(timeout: 10), "no está en Emparejados")
        parada("2c-emparejados")
        emparejada.tap()
        parada("3d-emparejada")
        app.buttons["Cerrar"].tap()

        // Deshacer deslizando (2c).
        emparejada.swipeLeft()
        let deshacer = app.buttons["Deshacer"]
        XCTAssertTrue(deshacer.waitForExistence(timeout: 5), "no sale «Deshacer» al deslizar")
        parada("2c-deslizar", segundos: 1)
        deshacer.tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Sin apuntar'")).firstMatch.tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS '6.33'")).firstMatch
                        .waitForExistence(timeout: 15), "no volvió a Sin apuntar")
        parada("2a-otra-vez")
    }

    /// **6a y 6b en el iPhone**, con el interruptor de DEBUG `-banco.simular`:
    /// tirar hacia abajo pide al banco y falla como sin internet o como un
    /// banco que no contesta. Sin internet, una línea se abre solo para mirar.
    func testEstadosIPhone() throws {
        try pideSandbox()
        for (modo, nombre) in [("sinInternet", "6b-sin-internet"), ("fallo", "6b-fallo")] {
            app.terminate()
            app.launchArguments += ["-banco.simular", modo]
            app.launch()
            tesoreria()
            let banco = boton("Banco")
            XCTAssertTrue(banco.waitForExistence(timeout: 20), "no está el mosaico Banco")
            banco.tap()
            app.bandejaEnTodosLosMeses()
            let primera = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Uber'")).firstMatch
            XCTAssertTrue(primera.waitForExistence(timeout: 10))
            // Tirar hacia abajo desde arriba de la lista: el `swipeDown` desde
            // el centro no lo toma como «tirar para actualizar».
            let arriba = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.22))
            arriba.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75)))
            Thread.sleep(forTimeInterval: 3)
            parada(nombre)
            if modo == "sinInternet" {
                primera.tap()
                parada("6a-sin-internet")
            }
            app.launchArguments.removeLast(2)
        }
    }

    /// **Ajustes › Banco en el iPhone** (1b o 1d, según esté el banco, y 1c).
    /// Solo mira. El banco se conecta antes con la función (`conectar-prueba`).
    func testAjustesBancoIPhone() throws {
        try pideSandbox()
        let tab = app.tabBars.buttons["Ajustes"]
        XCTAssertTrue(tab.waitForExistence(timeout: 40))
        tab.tap()
        tab.tap()
        var banco = boton("Banco")
        var vueltas = 0
        while !banco.waitForExistence(timeout: 2) && vueltas < 4 { app.swipeUp(); vueltas += 1; banco = boton("Banco") }
        XCTAssertTrue(banco.exists, "no está Banco en Ajustes")
        banco.tap()
        XCTAssertTrue(app.staticTexts["CUENTAS"].waitForExistence(timeout: 10), "no está la lista de cuentas")
        parada("1b-o-1d")
        let enTamio = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'En Tamio'")).firstMatch
        if enTamio.waitForExistence(timeout: 3) {
            enTamio.tap()
            XCTAssertTrue(app.navigationBars["Asignar cuentas"].waitForExistence(timeout: 5), "no se abrió Asignar cuentas")
            parada("1c-asignar")
            app.buttons["Listo"].tap()
        }
        app.swipeUp()
        parada("1b-abajo")
        // 1e sin desconectar: la hoja de acciones sale y se cancela.
        let desconectar = app.buttons["Desconectar banco"]
        if desconectar.isHittable {
            desconectar.tap()
            let confirmar = app.buttons["Desconectar"]
            XCTAssertTrue(confirmar.waitForExistence(timeout: 5), "no salió la hoja de desconectar")
            XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Tamio deja de leer'"))
                            .firstMatch.exists, "la hoja no dice lo que se queda")
            parada("1e-confirmar")
            // En iOS 26 la hoja es un globo sin «Cancelar»: se cierra tocando fuera.
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15)).tap()
            XCTAssertTrue(confirmar.waitForNonExistence(timeout: 5), "la hoja no se cerró")
            XCTAssertTrue(desconectar.exists, "cancelar desconectó")
        }
    }

    /// **La secretaria no ve el banco** (Iván, 30-sep): ni la fila en Ajustes
    /// ni el mosaico. Con `-rolForzado secretaria` (solo DEBUG). Solo mira.
    func testSecretariaNoVeBancoIPhone() {
        app.terminate()
        app.launchArguments += ["-rolForzado", "secretaria"]
        app.launch()
        let tab = app.tabBars.buttons["Ajustes"]
        XCTAssertTrue(tab.waitForExistence(timeout: 40))
        XCTAssertFalse(app.tabBars.buttons["Tesorería"].exists, "la secretaria ve Tesorería")
        tab.tap()
        tab.tap()
        XCTAssertTrue(boton("Preferencias").waitForExistence(timeout: 10), "no cargó Ajustes")
        parada("secretaria-ajustes")
        XCTAssertFalse(boton("Banco").exists, "la secretaria ve Banco en Ajustes")
        app.swipeUp()
        parada("secretaria-ajustes-abajo")
        XCTAssertFalse(boton("Banco").exists, "la secretaria ve Banco en Ajustes")
    }

    /// **Con el interruptor apagado no hay banco** (`iglesias.banco_habilitado`,
    /// 1-oct): ni el mosaico en Tesorería ni la fila en Ajustes, aunque quien
    /// entra sea el administrador. Solo corre con `TEST_RUNNER_BANCO_APAGADO=1`,
    /// después de apagarlo en el servidor a mano (y volver a encenderlo).
    func testBancoApagadoIPhone() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["BANCO_APAGADO"] == "1",
                          "pide el interruptor apagado en el servidor (TEST_RUNNER_BANCO_APAGADO=1)")
        tesoreria()
        XCTAssertTrue(boton("Movimientos").waitForExistence(timeout: 20), "no se ve el hub de Tesorería")
        Thread.sleep(forTimeInterval: 8)   // que baje la ficha de la iglesia
        parada("apagado-tesoreria")
        XCTAssertFalse(boton("Banco").exists, "se ve el mosaico Banco con el interruptor apagado")
        let ajustes = app.tabBars.buttons["Ajustes"]
        ajustes.tap()
        ajustes.tap()
        XCTAssertTrue(boton("Preferencias").waitForExistence(timeout: 10), "no cargó Ajustes")
        parada("apagado-ajustes")
        XCTAssertFalse(boton("Banco").exists, "se ve Banco en Ajustes con el interruptor apagado")
    }

    /// **6c: el iPhone en oscuro y en inglés.** Recorre la bandeja, una línea y
    /// Settings › Bank con `-prefs.tema oscuro` y `-prefs.idioma ingles`. Solo mira.
    func testOscuroEnInglesIPhone() throws {
        try pideSandbox()
        app.terminate()
        app.launchArguments = ["-prefs.bienvenidaVista", "1", "-bloqueo.biometrico", "NO",
                               "-prefs.iglesiaConfigurada", "YES", "-prefs.traerDatosOfrecido", "YES",
                               "-prefs.idioma", "ingles", "-prefs.tema", "oscuro",
                               "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let tesoreria = app.tabBars.buttons["Treasury"]
        XCTAssertTrue(tesoreria.waitForExistence(timeout: 40), "no está la pestaña Treasury")
        tesoreria.tap()
        tesoreria.tap()
        let banco = boton("Bank")
        XCTAssertTrue(banco.waitForExistence(timeout: 20), "no está el mosaico Bank")
        parada("6c-hub")
        banco.tap()
        app.bandejaEnTodosLosMeses(ingles: true)
        let linea = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Uber'")).firstMatch
        XCTAssertTrue(linea.waitForExistence(timeout: 10), "no hay líneas en la bandeja")
        parada("6c-bandeja")
        app.swipeUp()
        parada("6c-bandeja-abajo")
        app.swipeDown()
        linea.tap()
        XCTAssertTrue(app.navigationBars["Bank line"].waitForExistence(timeout: 5), "no se abrió la línea")
        parada("6c-linea")
        app.buttons["Close"].tap()
        boton("Matched").tap()
        parada("6c-emparejados")

        let ajustes = app.tabBars.buttons["Settings"]
        XCTAssertTrue(ajustes.waitForExistence(timeout: 5), "no está la pestaña Settings")
        ajustes.tap()
        ajustes.tap()
        var fila = boton("Bank")
        var vueltas = 0
        while !fila.waitForExistence(timeout: 2) && vueltas < 4 { app.swipeUp(); vueltas += 1; fila = boton("Bank") }
        fila.tap()
        XCTAssertTrue(app.staticTexts["ACCOUNTS"].waitForExistence(timeout: 10), "no está la lista de cuentas")
        parada("6c-ajustes-banco")
        app.swipeUp()
        let desconectar = app.buttons["Disconnect bank"]
        if desconectar.isHittable {
            desconectar.tap()
            XCTAssertTrue(app.buttons["Disconnect"].waitForExistence(timeout: 5), "no salió la hoja de desconectar")
            parada("6c-1e")
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15)).tap()
        }
    }

    /// 1e en el iPhone: «Desconectar banco» pide confirmar y desconecta.
    /// **Escribe**: desconecta el banco de la iglesia del simulador.
    func testDesconectarIPhone() throws {
        try pideSandbox()
        let tab = app.tabBars.buttons["Ajustes"]
        XCTAssertTrue(tab.waitForExistence(timeout: 40))
        tab.tap()
        tab.tap()
        var banco = boton("Banco")
        var vueltas = 0
        while !banco.waitForExistence(timeout: 2) && vueltas < 4 { app.swipeUp(); vueltas += 1; banco = boton("Banco") }
        banco.tap()
        XCTAssertTrue(app.staticTexts["CUENTAS"].waitForExistence(timeout: 10), "no está la lista de cuentas")
        let desconectar = app.buttons["Desconectar banco"]
        for _ in 0..<5 where !desconectar.isHittable { app.swipeUp() }
        parada("1e-boton")
        XCTAssertTrue(desconectar.isHittable, "no se ve «Desconectar banco»")
        desconectar.tap()
        let confirmar = app.buttons["Desconectar"]
        let salio = confirmar.waitForExistence(timeout: 5)
        parada("1e-confirmar")
        XCTAssertTrue(salio, "no salió la confirmación")
        confirmar.tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Conectar'")).firstMatch
                        .waitForExistence(timeout: 20), "no volvió a «Conectar»")
        parada("1e-desconectado")
    }

    func testBancoEnElIPhone() throws {
        try pideSandbox()
        // 4b y 4a en Depósitos.
        tesoreria()
        let depositos = boton("Depósitos")
        XCTAssertTrue(depositos.waitForExistence(timeout: 10), "no está Depósitos en el hub")
        depositos.tap()
        let depositados = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Depositados'")).firstMatch
        if depositados.waitForExistence(timeout: 5) { depositados.tap() }
        let corte = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'prueba banco'")).firstMatch
        XCTAssertTrue(corte.waitForExistence(timeout: 10), "no está el corte e2e-f5")
        parada("iphone-4b-depositos")
        corte.tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Visto en el banco'"))
                        .firstMatch.waitForExistence(timeout: 5), "el corte no dice «Visto en el banco»")
        parada("iphone-4a-corte")

        // La marca en Gastos, y el detalle de Office Depot.
        tesoreria()
        let movimientos = boton("Movimientos")
        XCTAssertTrue(movimientos.waitForExistence(timeout: 10), "no está Movimientos en el hub")
        movimientos.tap()
        let gastos = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Gastos'")).firstMatch
        if gastos.waitForExistence(timeout: 5) { gastos.tap() }
        let office = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Office Depot'")).firstMatch
        XCTAssertTrue(office.waitForExistence(timeout: 10), "no está Office Depot en Gastos")
        parada("iphone-4b-gastos")
        office.tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Visto en el banco'"))
                        .firstMatch.waitForExistence(timeout: 5), "el gasto no dice «Visto en el banco»")
        parada("iphone-4a-gasto")

        // «Banco y libros» en el Estado financiero.
        tesoreria()
        let reportes = boton("Reportes")
        XCTAssertTrue(reportes.waitForExistence(timeout: 10), "no está Reportes en el hub")
        reportes.tap()
        let estado = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Estado financiero'")).firstMatch
        XCTAssertTrue(estado.waitForExistence(timeout: 10), "no está el Estado financiero")
        // La tarjeta entera es un botón con «Ver reporte» y «Vista previa PDF»
        // dentro: tocada en el centro abría el PDF. Arriba, sobre el título.
        estado.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        let tarjeta = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'BANCO Y LIBROS'")).firstMatch
        XCTAssertTrue(tarjeta.waitForExistence(timeout: 10), "no sale «Banco y libros»")
        parada("iphone-D-banco-y-libros")
        app.swipeUp(velocity: .slow)
        parada("iphone-D-explicacion")
        app.swipeUp(velocity: .slow)
        parada("iphone-D-cuadra")
    }
}

extension XCUIApplication {
    /// La bandeja abre en el mes en curso, y las líneas de sandbox de las
    /// pruebas son de septiembre de 2026: desde el 1-oct ya no se ven al
    /// abrirla. «Todos los meses» las enseña en cualquier mes.
    func bandejaEnTodosLosMeses(ingles: Bool = false) {
        abrirMenuDelMes(ingles: ingles)
        let rotulo = ingles ? "All months" : "Todos los meses"
        let todos = descendants(matching: .any).matching(NSPredicate(format: "label == %@", rotulo)).firstMatch
        XCTAssertTrue(todos.waitForExistence(timeout: 5), "no sale «\(rotulo)»")
        todos.tap()
    }

    /// Uno de los seis meses del menú (el en curso y los cinco de antes).
    func bandejaEnElMes(_ mes: Date, ingles: Bool = false) {
        abrirMenuDelMes(ingles: ingles)
        let rotulo = Self.nombreDelMes(mes, ingles: ingles)
        let opcion = descendants(matching: .any).matching(NSPredicate(format: "label == %@", rotulo)).firstMatch
        XCTAssertTrue(opcion.waitForExistence(timeout: 5), "no sale «\(rotulo)» en el menú del mes")
        opcion.tap()
    }

    /// El botón del menú lleva el mes en curso, como lo escribe `BancoView`
    /// (`L.mesSuelto(…).capitalized`).
    private func abrirMenuDelMes(ingles: Bool) {
        let rotulo = Self.nombreDelMes(Date(), ingles: ingles)
        let menu = buttons.matching(NSPredicate(format: "label BEGINSWITH %@", rotulo)).firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 10), "no está el menú del mes («\(rotulo)»)")
        menu.tap()
    }

    private static func nombreDelMes(_ d: Date, ingles: Bool) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: ingles ? "en_US" : "es_US")
        f.dateFormat = "LLLL"
        return f.string(from: d).capitalized
    }
}
