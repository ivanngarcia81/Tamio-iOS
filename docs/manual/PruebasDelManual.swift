// NO está en ningún target: `docs/manual/capturar.sh` lo pega al final de
// `CapturasTienda` (pruebas/CapturasTiendaUITests.swift) en una COPIA del repo
// y corre la prueba que se le pida. Se apoya en sus ayudantes (`pestana`,
// `abrirFila`, `tocarTexto`, `parada`, `abrirSidebarSiHaceFalta`…).
//
// Una función por captura del manual. `parada("nombre")` hace que
// `pruebas/capturar.sh` dispare la captura con ese nombre.

    // MARK: - Manual · capítulo 11 (Registro de servicios)

    /// Página 22 del manual: un culto por dentro en el iPhone, bajado hasta el rol.
    func testManualTelefono() {
        pestana(t("Secretaría", "Secretary"))
        if abrirFila(t("Registro de servicios", "Service log")) {
            if tocarTexto(t("Culto dominical", "Sunday service")) {
                app.swipeUp(velocity: .slow); sleep(2)
                parada("telefono-servicio")
            } else { volcado("sin culto") }
        } else { volcado("sin fila") }
    }

    /// Página 23: el Registro de servicios del iPad en apaisado, con el culto elegido.
    func testManualIPad() {
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(2)
        abrirSidebarSiHaceFalta()
        let b = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", t("Registro de servicios", "Service log"))).firstMatch
        guard b.waitForExistence(timeout: 5), b.isHittable else { volcado("sin seccion"); return }
        b.tap(); sleep(3)
        tocarTexto(t("Culto dominical", "Sunday service"))
        sleep(2)
        parada("ipad-servicio")
    }

    // MARK: - Manual · capítulos 18–20 (Fondos, Presupuesto, QuickBooks) y el donativo del 5

    /// Un botón por el principio de su etiqueta («Fondos, 2 fondos…»).
    private func botonQueEmpieza(_ prefijo: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", prefijo)).firstMatch
    }

    private func bajarA(_ e: XCUIElement, veces: Int = 6) {
        for _ in 0..<veces where !(e.exists && e.isHittable) { app.swipeUp(velocity: .slow); sleep(1) }
    }

    /// Vuelve a la raíz de una pestaña: el primer toque cambia de pestaña y el
    /// segundo regresa al hub si se quedó dentro.
    private func raiz(_ es: String, _ en: String) {
        pestana(t(es, en)); pestana(t(es, en))
    }

    /// Todo en una corrida porque la maqueta guarda en memoria: los fondos que
    /// se crean al principio son los que salen en el gasto, el traspaso y el
    /// presupuesto. En el iPhone.
    func testManualCapitulosNuevos() {
        // 1 · Ajustes › Fondos: «Misiones», restringido, con su categoría.
        pestana(t("Ajustes", "Settings"))
        let fondos = botonQueEmpieza(t("Fondos", "Funds"))
        bajarA(fondos)
        guard fondos.exists else { volcado("sin Fondos en Ajustes"); return }
        fondos.tap(); sleep(2)
        let crear = botonQueEmpieza(t("Crear el primer fondo", "Create the first fund"))
        guard crear.waitForExistence(timeout: 5) else { volcado("sin crear fondo"); return }
        crear.tap(); sleep(2)
        let campos = app.textFields
        campos.element(boundBy: 0).tap(); app.typeText(t("Misiones", "Missions"))
        campos.element(boundBy: 1).tap(); app.typeText(t("Ofrendas para misioneros", "Offerings for missionaries"))
        app.buttons[t("Restringido", "Restricted")].firstMatch.tap()
        campos.element(boundBy: 2).tap(); app.typeText("1250")
        let elegir = botonQueEmpieza(t("Elegir categorías", "Choose categories"))
        bajarA(elegir)
        elegir.tap(); sleep(2)
        botonQueEmpieza(t("Misiones", "Missions")).tap(); sleep(1)
        app.buttons[t("Listo", "Done")].tap(); sleep(1)
        app.swipeDown(velocity: .slow); sleep(1)
        parada("m-fondo-nuevo")
        app.buttons[t("Guardar", "Save")].tap(); sleep(2)

        // 2 · Un gasto de Misiones toma el fondo solo, y avisa del negativo.
        raiz("Inicio", "Home")
        app.buttons[t("Nuevo", "New")].firstMatch.tap(); sleep(2)
        app.buttons[t("Gasto", "Expense")].firstMatch.tap(); sleep(1)
        app.typeText("2000")
        let categoria = botonQueEmpieza(t("Categoría", "Category"))
        guard categoria.waitForExistence(timeout: 5) else { volcado("sin categoría en el alta"); return }
        categoria.tap(); sleep(2)
        botonQueEmpieza(t("Misiones", "Missions")).tap(); sleep(2)
        parada("m-gasto-fondo")
        let pagadoA = app.textFields[t("Pagado a", "Paid to")]
        bajarA(pagadoA)
        pagadoA.tap(); app.typeText(t("Misionero López", "Missionary Lopez"))
        app.buttons[t("Guardar", "Save")].firstMatch.tap(); sleep(3)

        // 3 · Tesorería › Fondos, el traspaso y el detalle.
        raiz("Tesorería", "Treasury")
        let mosaico = botonQueEmpieza(t("Fondos", "Funds"))
        bajarA(mosaico)
        mosaico.tap(); sleep(3)
        parada("m-fondos-lista")
        let hacer = app.buttons[t("Hacer traspaso", "Make a transfer")]
        if hacer.waitForExistence(timeout: 5) {
            hacer.tap(); sleep(2)
            parada("m-traspaso")
            app.buttons[t("Hacer", "Make")].tap(); sleep(2)
        } else { volcado("sin Hacer traspaso") }
        botonQueEmpieza(t("Misiones", "Missions")).tap(); sleep(3)
        parada("m-fondo-detalle")

        // 4 · El comprobante del donativo que la iglesia entrega, desde el gasto.
        raiz("Tesorería", "Treasury")
        abrirFila(t("Movimientos", "Transactions"))
        app.buttons[t("Gastos", "Expenses")].firstMatch.tap(); sleep(2)
        if tocarTexto(t("Misionero López", "Missionary Lopez")) {
            sleep(1)
            app.buttons[t("Compartir", "Share")].firstMatch.tap(); sleep(2)
            let opcion = botonQueEmpieza(t("Comprobante de donativo entregado", "Receipt for a donation given"))
            if opcion.waitForExistence(timeout: 5) {
                opcion.tap(); sleep(4)
                parada("m-donativo")
                app.buttons[t("Cerrar", "Close")].firstMatch.tap(); sleep(1)
            } else { volcado("sin comprobante en Compartir") }
        }

        // 5 · El presupuesto: en blanco, cuatro líneas, aprobado y el mes.
        raiz("Tesorería", "Treasury")
        let pres = botonQueEmpieza(t("Presupuesto", "Budget"))
        bajarA(pres)
        pres.tap(); sleep(3)
        let blanco = botonQueEmpieza(t("Empezar en blanco", "Start blank"))
        guard blanco.waitForExistence(timeout: 8) else { volcado("sin Empezar en blanco"); return }
        blanco.tap(); sleep(3)
        // (sección, cuál del menú, monto del año): la sección 0 es Gastos y la 1
        // Ingresos; tres gastos y el diezmo, para que la barra diga «Sobra».
        for (seccion, cual, monto) in [(0, 0, "60000"), (0, 1, "36000"), (0, 2, "18000"), (1, 0, "120000")] {
            let agregar = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", t("Agregar categoría", "Add category")))
                .element(boundBy: seccion)
            bajarA(agregar)
            guard agregar.exists else { volcado("sin Agregar categoría"); break }
            agregar.tap(); sleep(2)
            let opciones = app.collectionViews.buttons
            guard opciones.firstMatch.waitForExistence(timeout: 3) else { volcado("menú vacío"); break }
            let e = opciones.count > cual ? opciones.element(boundBy: cual) : opciones.firstMatch
            e.tap(); sleep(2)
            let anual = app.textFields.firstMatch
            guard anual.waitForExistence(timeout: 5) else { volcado("sin campo del año"); break }
            anual.tap(); app.typeText(monto)
            app.buttons[t("Guardar", "Save")].firstMatch.tap(); sleep(2)
        }
        app.swipeDown(velocity: .slow); sleep(1)
        parada("m-pres-editor")
        app.buttons[t("Cerrar", "Close")].firstMatch.tap(); sleep(2)

        // 6 · QuickBooks: la primera vez lleva al mapeo; luego, la hoja de exportar.
        raiz("Tesorería", "Treasury")
        abrirFila(t("Reportes", "Reports"))
        parada("m-reportes")
        let qb = botonQueEmpieza(t("Exportar para QuickBooks", "Export for QuickBooks"))
        bajarA(qb)
        guard qb.exists else { volcado("sin QuickBooks en Reportes"); return }
        // Que no quede debajo de la barra de pestañas, que flota encima de la
        // lista: ahí el toque cae en «Por revisar».
        let barra = app.tabBars.firstMatch.frame
        for _ in 0..<4 where qb.frame.maxY > barra.minY - 8 { app.swipeUp(velocity: .slow); sleep(1) }
        print("  .. fila QB \(qb.frame) · barra \(barra)")
        qb.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.3)).tap(); sleep(2)
        let preparar = botonQueEmpieza(t("Preparar el mapeo", "Prepare the mapping"))
        if preparar.waitForExistence(timeout: 5) {
            preparar.tap(); sleep(3)
            parada("m-qb-mapeo")
            app.navigationBars.buttons.firstMatch.tap(); sleep(2)
        } else { volcado("sin Preparar el mapeo") }
        parada("m-qb-exportar")

        // 7 · El año y el mes con el presupuesto de muestra de la maqueta (sacado
        // de lo real de la semilla, con Mantenimiento que se pasa): otra vez la
        // app, que con el de cuatro líneas de arriba la pantalla dice poco.
        app.terminate()
        app.launchArguments += ["-modoRevision.presupuesto", "aprobado"]
        app.launch(); sleep(4)
        raiz("Tesorería", "Treasury")
        let pres2 = botonQueEmpieza(t("Presupuesto", "Budget"))
        bajarA(pres2)
        pres2.tap(); sleep(3)
        app.buttons[t("Año completo", "Full year")].firstMatch.tap(); sleep(2)
        parada("m-pres-anio")
        // «En lo que va», no el mes: la semilla junta lo real en los últimos
        // meses y el mes de la muestra sale al 600 %.
        app.segmentedControls.firstMatch.buttons.element(boundBy: 1).tap(); sleep(2)
        parada("m-pres-va")
    }

    // MARK: - Manual · capítulo 21 (Cierre de mes)

    /// El cierre desde Tesorería, con octubre en el punto que se pida
    /// (`MockCierreRepository`). Cada caso es un arranque: la maqueta vive en memoria.
    private func cierre(_ caso: String, rol: String = "administrador", entrar: Bool = true) {
        app.terminate()
        if let i = app.launchArguments.firstIndex(of: "-modoRevision.cierre") { app.launchArguments[i + 1] = caso }
        if let i = app.launchArguments.firstIndex(of: "-modoRevision.rol") { app.launchArguments[i + 1] = rol }
        else { app.launchArguments += ["-modoRevision.rol", rol] }
        app.launch(); sleep(3)
        pestana(t("Tesorería", "Treasury"))
        abrirFila(t("Cierre de mes", "Month-end close"))
        if entrar { toca("seguirCierre") }
    }

    private func toca(_ id: String) {
        let b = app.buttons[id].firstMatch
        _ = b.waitForExistence(timeout: 5)
        bajarA(b)
        guard b.exists else { volcado("sin \(id)"); return }
        b.tap(); sleep(2)
    }

    func testManualCierre() {
        cierre("primeravez", entrar: false); parada("c-primera-vez")
        cierre("medias", entrar: false); parada("c-lista")
        toca("seguirCierre"); parada("c-preparar")
        cierre("nocuadra"); toca("cuenta-cheques"); parada("c-no-cuadra")
        toca("encontrarDiferencia"); parada("c-diferencia")
        cierre("listo", rol: "tesorero"); parada("c-listo")
        toca("revisarYCerrar"); parada("c-firmar")
        cierre("porfirmar"); toca("darSegundaFirma"); parada("c-segunda-firma")
        app.buttons["accionHoja"].firstMatch.tap(); sleep(3); parada("c-cerrado")
        toca("verPDF"); sleep(2); parada("c-pdf")
    }
}
