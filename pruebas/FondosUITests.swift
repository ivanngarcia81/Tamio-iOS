import XCTest

/// **Ajustes › Fondos en el iPhone (F1 · F2)**, con la maqueta
/// (`-modoRevision YES`: los fondos viven en memoria; nada sube). Del estado
/// vacío a un fondo restringido con su apertura y su categoría, y su ficha.
/// Deja capturas en `TAMIO_FOTOS` (o /tmp).
final class FondosUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = true
    }

    private let app = XCUIApplication()

    private func foto(_ nombre: String) {
        let dir = ProcessInfo.processInfo.environment["TAMIO_FOTOS"] ?? "/tmp"
        try? XCUIScreen.main.screenshot().pngRepresentation
            .write(to: URL(fileURLWithPath: "\(dir)/\(nombre).png"))
    }

    private func boton(_ prefijo: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", prefijo)).firstMatch
    }

    private func bajarHasta(_ e: XCUIElement, veces: Int = 6) {
        for _ in 0..<veces where !(e.exists && e.isHittable) { app.swipeUp(velocity: .slow); sleep(1) }
    }

    /// **El comprobante de donativo entregado** (Iván, 2-nov), desde la ficha
    /// de un gasto: Compartir › «Comprobante de donativo entregado…» abre la
    /// hoja con su vista previa y Compartir.
    func testComprobanteDeDonativoEntregado() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "solo iPhone")
        app.launchArguments += ["-modoRevision", "YES", "-bloqueo.biometrico", "NO",
                                "-prefs.idioma", "espanol", "-prefs.tema", "claro"]
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Tesorería"].waitForExistence(timeout: 30))
        app.tabBars.buttons["Tesorería"].tap(); sleep(2)
        boton("Movimientos").tap(); sleep(3)
        app.buttons["Gastos"].firstMatch.tap(); sleep(2)
        let fila = app.staticTexts.allElementsBoundByIndex.first { $0.label == "Luz CFE" || $0.label == "PSE&G" }
        guard let fila else {
            foto("donativo-0-lista")
            print("TEXTOS:" + app.staticTexts.allElementsBoundByIndex.prefix(40).map(\.label).joined(separator: "|"))
            print("BOTONES:" + app.buttons.allElementsBoundByIndex.prefix(40).map(\.label).joined(separator: "|"))
            return XCTFail("### no hay ningún gasto en la lista")
        }
        fila.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.5)).tap(); sleep(3)
        foto("donativo-1-ficha")

        let compartir = app.buttons["Compartir"].firstMatch
        XCTAssertTrue(compartir.waitForExistence(timeout: 5), "### la ficha del gasto no tiene Compartir")
        compartir.tap(); sleep(2)
        foto("donativo-2-menu")
        let opcion = boton("Comprobante de donativo entregado")
        XCTAssertTrue(opcion.waitForExistence(timeout: 5), "### el menú de Compartir no ofrece el comprobante")
        opcion.tap(); sleep(4)
        XCTAssertTrue(app.navigationBars["Donativo entregado"].waitForExistence(timeout: 8), "### no se abrió la hoja")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "hace constar")).firstMatch.exists,
                      "### la hoja no enseña el texto del comprobante")
        foto("donativo-3-hoja")
        app.buttons["Cerrar"].tap(); sleep(1)
    }

    func testCrearUnFondoRestringido() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "solo iPhone")
        app.launchArguments += ["-modoRevision", "YES", "-bloqueo.biometrico", "NO",
                                "-prefs.idioma", "espanol", "-prefs.tema", "claro"]
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Ajustes"].waitForExistence(timeout: 30))
        app.tabBars.buttons["Ajustes"].tap(); sleep(2)

        let fondos = boton("Fondos")
        bajarHasta(fondos)
        XCTAssertTrue(fondos.exists, "### no hay fila «Fondos» en Ajustes")
        fondos.tap(); sleep(2)
        foto("fondos-1-vacio")

        let crear = boton("Crear el primer fondo")
        XCTAssertTrue(crear.waitForExistence(timeout: 5), "### el estado vacío no ofrece crear")
        crear.tap(); sleep(2)

        let campos = app.textFields
        XCTAssertTrue(campos.element(boundBy: 0).waitForExistence(timeout: 5))
        campos.element(boundBy: 0).tap(); app.typeText("Misiones")
        campos.element(boundBy: 1).tap(); app.typeText("Ofrendas para misioneros")
        app.buttons["Restringido"].firstMatch.tap()
        campos.element(boundBy: 2).tap(); app.typeText("1250")
        foto("fondos-2-nuevo")

        let elegir = boton("Elegir categorías")
        bajarHasta(elegir)
        elegir.tap(); sleep(2)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Misiones")).firstMatch.tap()
        foto("fondos-3-categorias")
        app.buttons["Listo"].tap(); sleep(1)

        app.buttons["Guardar"].tap(); sleep(2)
        foto("fondos-4-lista")
        XCTAssertTrue(app.staticTexts["Misiones"].waitForExistence(timeout: 5), "### el fondo no salió en la lista")
        XCTAssertTrue(app.staticTexts["Suma de los fondos"].exists, "### falta la suma al pie")

        app.staticTexts["Misiones"].tap(); sleep(2)
        foto("fondos-5-ficha")
        XCTAssertTrue(app.staticTexts["Categorías que le llevan dinero"].exists
                      || app.staticTexts["CATEGORÍAS QUE LE LLEVAN DINERO"].exists)

        // F3: un gasto de Misiones toma ese fondo solo, y uno de $2,000 deja
        // el restringido de $1,250 en −$750: avisa, no bloquea.
        app.tabBars.buttons["Inicio"].tap(); sleep(2)
        app.buttons["Nuevo"].firstMatch.tap(); sleep(2)
        app.buttons["Gasto"].firstMatch.tap(); sleep(1)
        app.typeText("2000")
        let categoria = boton("Categoría")
        XCTAssertTrue(categoria.waitForExistence(timeout: 5))
        categoria.tap(); sleep(2)
        foto("fondos-6a-categorias")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Misiones")).firstMatch.tap(); sleep(2)
        foto("fondos-6-gasto")
        XCTAssertTrue(app.staticTexts["Por la categoría"].exists, "### el fondo no vino de la categoría")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "queda en")).firstMatch.exists,
                      "### no avisa del restringido en negativo")

        // F4 · F6 · F5 · F7: se guarda igual; Tesorería › Fondos avisa del
        // negativo, «Hacer traspaso» trae los $750.00 del General, y después el
        // aviso se va y el detalle enseña el traspaso en gris.
        let pagadoA = app.textFields["Pagado a"]
        bajarHasta(pagadoA)
        pagadoA.tap(); app.typeText("Misionero Lopez")
        app.buttons["Guardar"].firstMatch.tap(); sleep(3)
        foto("fondos-7-guardado")
        if app.buttons["Guardar"].exists {
            XCTFail("### la hoja no se cerró al guardar")
            return
        }
        // F10: Por revisar trae un aviso del fondo, con sus dos acciones.
        app.tabBars.buttons["Por revisar"].tap(); sleep(3)
        foto("fondos-7b-porrevisar")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Misiones está en")).firstMatch
                        .waitForExistence(timeout: 5), "### Por revisar no avisa del fondo en negativo")
        app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Misiones está en")).firstMatch.tap(); sleep(2)
        foto("fondos-7c-aviso")
        XCTAssertTrue(boton("Cambiar el fondo del gasto").exists, "### el aviso no ofrece cambiar el fondo del gasto")
        if app.navigationBars.buttons.firstMatch.exists { app.navigationBars.buttons.firstMatch.tap(); sleep(1) }

        app.tabBars.buttons["Tesorería"].tap(); sleep(2)
        let mosaico = boton("Fondos")
        bajarHasta(mosaico)
        XCTAssertTrue(mosaico.exists, "### no hay mosaico «Fondos» en Tesorería")
        mosaico.tap(); sleep(2)
        foto("fondos-8-tesoreria")
        XCTAssertTrue(app.staticTexts["Suma de los fondos"].exists, "### F4 sin la suma al pie")
        let hacer = app.buttons["Hacer traspaso"]
        XCTAssertTrue(hacer.waitForExistence(timeout: 5), "### F4 no avisa del restringido en negativo")
        hacer.tap(); sleep(2)
        foto("fondos-9-traspaso")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "no cambia")).firstMatch.exists,
                      "### F6 no dice que el saldo de tesorería no cambia")
        app.buttons["Hacer"].tap(); sleep(2)
        foto("fondos-10-despues")
        XCTAssertFalse(app.buttons["Hacer traspaso"].exists, "### el aviso no se fue tras el traspaso")

        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Misiones")).firstMatch.tap(); sleep(2)
        foto("fondos-11-detalle")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Traspaso desde")).firstMatch.exists,
                      "### F5 no enseña el traspaso")
        app.swipeUp(velocity: .slow); sleep(1)
        foto("fondos-12-detalle-abajo")

        app.tabBars.buttons["Inicio"].tap(); sleep(2)
        let tarjeta = app.staticTexts["Saldo de tesorería"]
        bajarHasta(tarjeta)
        foto("fondos-13-inicio")
        XCTAssertTrue(tarjeta.exists, "### Inicio sin la tarjeta de Fondos")

        // F12: el filtro por fondo en la hoja de filtros, y su píldora con ×.
        // Dos toques: el primero cambia de pestaña y el segundo vuelve al hub.
        app.tabBars.buttons["Tesorería"].tap(); sleep(1)
        app.tabBars.buttons["Tesorería"].tap(); sleep(2)
        boton("Movimientos").tap(); sleep(2)
        app.buttons["Gastos"].firstMatch.tap(); sleep(1)
        boton("Periodo y filtros").tap(); sleep(2)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Misiones")).firstMatch.tap(); sleep(1)
        foto("fondos-14-filtros")
        app.buttons["Listo"].tap(); sleep(2)
        foto("fondos-15-filtrado")
        XCTAssertTrue(boton("Fondo: Misiones").exists, "### no sale la píldora del fondo filtrado")

        // F8: «Saldos por fondo» en Reportes, en pantalla y su PDF.
        app.tabBars.buttons["Tesorería"].tap(); sleep(1)
        app.tabBars.buttons["Tesorería"].tap(); sleep(2)
        boton("Reportes").tap(); sleep(3)
        foto("fondos-16-reportes")
        let saldos = app.staticTexts["Saldos por fondo"].firstMatch
        bajarHasta(saldos)
        XCTAssertTrue(saldos.exists, "### Reportes sin «Saldos por fondo»")
        saldos.tap(); sleep(3)
        foto("fondos-17-saldos")
        app.buttons["Vista previa PDF"].firstMatch.tap(); sleep(4)
        foto("fondos-18-pdf")
    }

    /// El iPad: Configuración › Fondos en el panel, «+» abre la hoja y tocar el
    /// fondo pone su ficha en el mismo panel (F1 · F2 iPad y Mac, nota 2).
    func testFondosEnElIPad() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "solo iPad")
        app.launchArguments += ["-modoRevision", "YES", "-bloqueo.biometrico", "NO",
                                "-prefs.idioma", "espanol", "-prefs.tema", "claro"]
        app.launch()
        let config = boton("Configuración")
        XCTAssertTrue(config.waitForExistence(timeout: 30))
        config.tap(); sleep(2)
        let fondos = boton("Fondos")
        XCTAssertTrue(fondos.waitForExistence(timeout: 5), "### no hay «Fondos» en Configuración")
        fondos.tap(); sleep(2)
        foto("fondos-ipad-1-vacio")

        boton("Crear el primer fondo").tap(); sleep(2)
        let campos = app.textFields
        XCTAssertTrue(campos.element(boundBy: 0).waitForExistence(timeout: 5))
        campos.element(boundBy: 0).tap(); app.typeText("Benevolencia")
        campos.element(boundBy: 1).tap(); app.typeText("Ayuda a familias")
        app.buttons["Restringido"].firstMatch.tap()
        // Apertura en negativo: el restringido nace por debajo de $0.00 y así
        // salen el aviso de Por revisar (F10) y el número de la barra.
        campos.element(boundBy: 2).tap(); app.typeText("-120")
        foto("fondos-ipad-2-hoja")
        app.buttons["Guardar"].tap(); sleep(2)
        foto("fondos-ipad-3-lista")
        XCTAssertTrue(app.staticTexts["Benevolencia"].waitForExistence(timeout: 5))
        app.staticTexts["Benevolencia"].tap(); sleep(2)
        foto("fondos-ipad-4-ficha")
        XCTAssertTrue(boton("Fondos").exists, "### la ficha no tiene «‹ Fondos» para volver")

        // F4 · F5 en el iPad ancho: la fila «Fondos» de la barra abre la tabla
        // del Mac en el panel; tocar un fondo empuja su detalle (F4 nota 9).
        let fila = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Fondos")).allElementsBoundByIndex
            .first { $0.frame.minX < 200 }
        XCTAssertNotNil(fila, "### no hay fila «Fondos» en la barra lateral del iPad")
        fila?.tap(); sleep(2)
        foto("fondos-ipad-5-tesoreria")
        XCTAssertTrue(app.staticTexts["Suma de los fondos"].exists, "### F4 iPad sin la suma")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Benevolencia")).firstMatch.tap(); sleep(2)
        foto("fondos-ipad-6-detalle")
        XCTAssertTrue(app.staticTexts["Saldo al cierre de cada mes"].exists
                      || app.staticTexts["SALDO AL CIERRE DE CADA MES"].exists, "### F5 iPad sin la gráfica")

        let inicio = boton("Inicio")
        inicio.tap(); sleep(2)
        foto("fondos-ipad-7-inicio")
        XCTAssertTrue(app.staticTexts["Saldo de tesorería"].exists, "### Inicio del iPad sin la tarjeta de Fondos")

        // F10 en el iPad ancho: la lista con su ficha y las dos acciones.
        boton("Por revisar").tap(); sleep(3)
        let aviso = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Benevolencia está en")).firstMatch
        XCTAssertTrue(aviso.waitForExistence(timeout: 5), "### Por revisar del iPad sin el aviso del fondo")
        aviso.tap(); sleep(2)
        foto("fondos-ipad-8-porrevisar")
        let hacer = boton("Hacer traspaso")
        XCTAssertTrue(hacer.exists, "### el aviso del iPad sin «Hacer traspaso»")
        hacer.tap(); sleep(2)
        foto("fondos-ipad-9-traspaso")
        app.buttons["Cancelar"].firstMatch.tap(); sleep(2)

        // F8: «Saldos por fondo» en Reportes, con su PDF.
        boton("Reportes").tap(); sleep(3)
        let chip = boton("Saldos por fondo")
        XCTAssertTrue(chip.waitForExistence(timeout: 5), "### Reportes del iPad sin «Saldos por fondo»")
        chip.tap(); sleep(3)
        foto("fondos-ipad-10-reporte")
        boton("Vista previa PDF").tap(); sleep(4)
        foto("fondos-ipad-11-pdf")
        app.buttons["Cerrar"].firstMatch.tap(); sleep(2)

        // F12: el filtro por fondo en Gastos.
        boton("Gastos").tap(); sleep(3)
        boton("Filtros").tap(); sleep(2)
        foto("fondos-ipad-12-filtros")
        XCTAssertTrue(app.staticTexts["FONDO"].exists || app.staticTexts["Fondo"].exists,
                      "### la hoja de filtros del iPad sin la sección Fondo")
    }

    /// **QuickBooks en el iPhone** (Q5 → Q2 → Q1), con la maqueta: la primera
    /// vez lleva al mapeo, el mapeo viene con sugerencias, y la hoja enseña lo
    /// que va en el archivo y lo comparte con su PDF.
    func testExportarParaQuickBooks() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "solo iPhone")
        app.launchArguments += ["-modoRevision", "YES", "-bloqueo.biometrico", "NO",
                                "-prefs.idioma", "espanol", "-prefs.tema", "claro"]
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Tesorería"].waitForExistence(timeout: 30))
        app.tabBars.buttons["Tesorería"].tap(); sleep(2)
        boton("Reportes").tap(); sleep(3)
        let fila = boton("Exportar para QuickBooks")
        bajarHasta(fila)
        XCTAssertTrue(fila.exists, "### Reportes sin «Exportar para QuickBooks…»")
        fila.tap(); sleep(2)
        foto("qb-1-primera-vez")
        let preparar = boton("Preparar el mapeo")
        XCTAssertTrue(preparar.waitForExistence(timeout: 5), "### la primera vez no lleva al mapeo (Q5)")
        preparar.tap(); sleep(3)
        foto("qb-2-mapeo")
        XCTAssertTrue(app.staticTexts["Tithes"].exists || app.staticTexts["Diezmo"].exists, "### el mapeo no salió")
        app.swipeUp(velocity: .slow); sleep(1)
        foto("qb-3-mapeo-abajo")
        app.navigationBars.buttons.firstMatch.tap(); sleep(2)
        foto("qb-4-exportar")
        XCTAssertTrue(app.staticTexts["Va en el archivo"].exists || app.staticTexts["VA EN EL ARCHIVO"].exists,
                      "### la hoja no enseña lo que va en el archivo")
        app.buttons["Detalle"].firstMatch.tap(); sleep(1)
        foto("qb-5-detalle")
        let exportar = boton("Exportar y compartir")
        bajarHasta(exportar)
        exportar.tap(); sleep(4)
        foto("qb-6-compartir")
    }

    // MARK: - Presupuesto (P1–P8)

    /// Del año vacío (P5) al borrador con dos líneas (P3), y aprobado (P4).
    /// Con la maqueta, el presupuesto vive en memoria: cada corrida empieza vacía.
    private func armarPresupuesto(prefijo: String) {
        foto("\(prefijo)-1-vacio")
        let blanco = boton("Empezar en blanco")
        XCTAssertTrue(blanco.waitForExistence(timeout: 8), "### P5 sin «Empezar en blanco»")
        blanco.tap(); sleep(3)
        foto("\(prefijo)-2-editor")
        for (n, monto) in [(0, "24000"), (1, "60000")] {
            let agregar = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Agregar categoría")).element(boundBy: n)
            bajarHasta(agregar)
            XCTAssertTrue(agregar.exists, "### el editor sin «Agregar categoría»")
            agregar.tap(); sleep(2)
            if n == 0 {
                foto("\(prefijo)-2b-categorias")
                try? app.debugDescription.write(toFile: "/tmp/pres-arbol.txt", atomically: true, encoding: .utf8)
            }
            let primera = app.collectionViews.buttons.firstMatch
            XCTAssertTrue(primera.waitForExistence(timeout: 3), "### «Agregar categoría» no abrió el menú")
            primera.tap(); sleep(2)
            let anual = app.textFields.firstMatch
            XCTAssertTrue(anual.waitForExistence(timeout: 5), "### el reparto sin el campo del año")
            anual.tap(); app.typeText(monto)
            if n == 0 { foto("\(prefijo)-3-reparto") }
            app.buttons["Guardar"].firstMatch.tap(); sleep(2)
        }
        foto("\(prefijo)-4-editor-con-lineas")
        XCTAssertTrue(app.staticTexts["Sobra"].exists || app.staticTexts["Falta"].exists, "### el editor sin la barra de totales")
        app.buttons["Cerrar"].firstMatch.tap(); sleep(2)
        foto("\(prefijo)-5-borrador")

        app.buttons["Más"].firstMatch.tap(); sleep(1)
        boton("Aprobar").tap(); sleep(2)
        foto("\(prefijo)-6-aprobar")
        let aprobar = app.buttons.matching(NSPredicate(format: "label == %@", "Aprobar")).firstMatch
        bajarHasta(aprobar)
        aprobar.tap(); sleep(3)
        foto("\(prefijo)-7-aprobado")
    }

    func testPresupuestoEnElIPhone() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "solo iPhone")
        app.launchArguments += ["-modoRevision", "YES", "-bloqueo.biometrico", "NO",
                                "-prefs.idioma", "espanol", "-prefs.tema", "claro"]
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Tesorería"].waitForExistence(timeout: 30))
        app.tabBars.buttons["Tesorería"].tap(); sleep(2)
        foto("pres-0-hub")
        let mosaico = boton("Presupuesto")
        bajarHasta(mosaico)
        XCTAssertTrue(mosaico.exists, "### el hub sin el mosaico «Presupuesto»")
        mosaico.tap(); sleep(3)
        armarPresupuesto(prefijo: "pres")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Aprobado")).firstMatch.exists,
                      "### el subtítulo no dice «Aprobado»")

        // El primer segmento es el mes en curso, se llame como se llame.
        app.segmentedControls.firstMatch.buttons.element(boundBy: 0).tap(); sleep(2)
        foto("pres-8-mes")
        app.buttons["Año completo"].firstMatch.tap(); sleep(1)
        let fila = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", " de $")).element(boundBy: 2)
        if fila.exists { fila.tap(); sleep(2); foto("pres-9-detalle"); app.navigationBars.buttons.firstMatch.tap(); sleep(2) }

        app.buttons["Más"].firstMatch.tap(); sleep(1)
        boton("Ver PDF").tap(); sleep(4)
        foto("pres-10-pdf")
        app.buttons["Cerrar"].firstMatch.tap(); sleep(2)

        app.tabBars.buttons["Inicio"].tap(); sleep(3)
        let tarjeta = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Gastos del año")).firstMatch
        bajarHasta(tarjeta, veces: 3)
        foto("pres-11-inicio")
        XCTAssertTrue(tarjeta.exists, "### Inicio sin la tarjeta del presupuesto (P7)")

        app.tabBars.buttons["Tesorería"].tap(); sleep(1)
        app.tabBars.buttons["Tesorería"].tap(); sleep(2)
        boton("Reportes").tap(); sleep(3)
        foto("pres-12-reportes")
        let carta = boton("Presupuesto contra lo real")
        bajarHasta(carta)
        XCTAssertTrue(carta.exists, "### Reportes sin «Presupuesto contra lo real»")
        carta.tap(); sleep(3)
        foto("pres-13-reporte")
    }

    /// **Sin nada presupuestado** (Iván, 2-nov): un borrador en blanco, así que
    /// no hay ingresos presupuestados y ninguna categoría tiene línea. P1 no
    /// compara contra $0.00 y el detalle de una categoría dice «Sin presupuesto»,
    /// sin «Se pasó» en rojo. En el iPhone y en el iPad.
    func testSinNadaPresupuestado() throws {
        app.launchArguments += ["-modoRevision", "YES", "-bloqueo.biometrico", "NO",
                                "-prefs.idioma", "espanol", "-prefs.tema", "claro"]
        app.launch()
        let pad = UIDevice.current.userInterfaceIdiom == .pad
        let p = pad ? "vacio-ipad" : "vacio-iphone"
        if pad {
            XCTAssertTrue(boton("Inicio").waitForExistence(timeout: 30))
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Presupuesto")).allElementsBoundByIndex
                .first { $0.frame.minX < 200 }?.tap()
        } else {
            XCTAssertTrue(app.tabBars.buttons["Tesorería"].waitForExistence(timeout: 30))
            app.tabBars.buttons["Tesorería"].tap(); sleep(2)
            let mosaico = boton("Presupuesto"); bajarHasta(mosaico); mosaico.tap()
        }
        sleep(3)
        boton("Empezar en blanco").tap(); sleep(3)
        for b in ["Cerrar", "Listo"] where app.buttons[b].firstMatch.exists { app.buttons[b].firstMatch.tap(); sleep(2); break }
        // En el iPad el editor se cierra con la flecha de atrás.
        if app.buttons["Categoría"].exists { app.navigationBars.buttons.element(boundBy: 0).tap(); sleep(3) }
        foto("\(p)-1-resumen")
        let vistos = app.staticTexts.allElementsBoundByIndex.map(\.label)
        print("TEXTOS-P1:" + vistos.prefix(60).joined(separator: "|"))
        XCTAssertFalse(vistos.contains { $0.contains("de $0.00") }, "### P1 todavía compara contra $0.00")

        // Una categoría sin línea: la primera fila con lo gastado.
        let fila = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Sin presupuesto")).firstMatch
        if !fila.exists { print("BOTONES-P1:" + app.buttons.allElementsBoundByIndex.prefix(60).map(\.label).joined(separator: "|")) }
        XCTAssertTrue(fila.waitForExistence(timeout: 5), "### no hay ninguna categoría «Sin presupuesto» que abrir")
        fila.tap(); sleep(3)
        foto("\(p)-2-detalle")
        let detalle = app.staticTexts.allElementsBoundByIndex.map(\.label)
        print("TEXTOS-P2:" + detalle.prefix(80).joined(separator: "|"))
        XCTAssertFalse(detalle.contains { $0.contains("presupuestados") }, "### el detalle todavía dice «de $0.00 presupuestados»")
        XCTAssertFalse(detalle.contains { $0.hasPrefix("Se pasó") }, "### el detalle pinta «Se pasó» sin presupuesto")
    }

    func testPresupuestoEnElIPad() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "solo iPad")
        app.launchArguments += ["-modoRevision", "YES", "-bloqueo.biometrico", "NO",
                                "-prefs.idioma", "espanol", "-prefs.tema", "claro"]
        app.launch()
        XCTAssertTrue(boton("Inicio").waitForExistence(timeout: 30))
        let fila = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Presupuesto")).allElementsBoundByIndex
            .first { $0.frame.minX < 200 }
        XCTAssertNotNil(fila, "### no hay fila «Presupuesto» en la barra lateral del iPad")
        fila?.tap(); sleep(3)
        foto("pres-ipad-1-vacio")
        boton("Empezar en blanco").tap(); sleep(3)
        // P3 en el iPad apaisado: la tabla para el dedo, con «Categoría» en la barra.
        for (n, monto) in [(0, "24000"), (1, "60000")] {
            if n == 1 { app.staticTexts["Gastos"].firstMatch.tap(); sleep(1) }
            boton("Categoría").tap(); sleep(1)
            if !app.collectionViews.firstMatch.exists { boton("Categoría").tap(); sleep(1) }
            let item = app.collectionViews.buttons.firstMatch
            if n == 0 { foto("pres-ipad-2-menu") }
            if n == 1 {
                // La primera de Ingresos: después de las de gastos.
                let diezmo = app.buttons["Diezmo"].firstMatch
                if diezmo.exists { diezmo.tap() } else { item.tap() }
            } else { item.tap() }
            sleep(2)
            let campo = app.textFields.element(boundBy: n)
            XCTAssertTrue(campo.waitForExistence(timeout: 5), "### la tabla del iPad sin el campo del año")
            campo.tap(); app.typeText(monto)
            if n == 0 { foto("pres-ipad-3-campo") }
        }
        app.staticTexts["Ingresos"].firstMatch.tap(); sleep(2)
        foto("pres-ipad-3b-tabla")
        try? app.debugDescription.write(toFile: "/tmp/pres-arbol-ipad.txt", atomically: true, encoding: .utf8)
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "al mes")).firstMatch.tap(); sleep(2)
        foto("pres-ipad-4-reparto")
        app.buttons["A mano"].firstMatch.tap(); sleep(1)
        foto("pres-ipad-5-a-mano")
        app.buttons["Guardar"].firstMatch.tap(); sleep(2)
        foto("pres-ipad-6-tabla")
        boton("Aprobar").tap(); sleep(2)
        foto("pres-ipad-7-aprobar")
        let aprobar = app.buttons.matching(NSPredicate(format: "label == %@", "Aprobar")).firstMatch
        bajarHasta(aprobar)
        aprobar.tap(); sleep(3)
        // Aprobado, el editor se cierra solo (antes había que volver a mano y
        // mientras tanto seguía editable).
        XCTAssertFalse(app.buttons["Categoría"].exists, "### aprobado y el editor del iPad sigue abierto")
        foto("pres-ipad-7b-aprobado")
        boton("Inicio").tap(); sleep(3)
        foto("pres-ipad-8-inicio")
        boton("Reportes").tap(); sleep(3)
        boton("Presupuesto contra lo real").tap(); sleep(3)
        foto("pres-ipad-9-reporte")
    }

    // MARK: - Presupuesto: lo que quedó sin ver (oscuro, letra grande, reabrir, roles)

    /// Con `-modoRevision.presupuesto aprobado` la maqueta trae el de este año
    /// aprobado (y el del pasado); con `anterior`, solo el del pasado.
    private func lanzarConPresupuesto(_ semilla: String, rol: String = "administrador",
                                      tema: String = "claro", tamano: String = "normal") {
        app.launchArguments += ["-modoRevision", "YES", "-bloqueo.biometrico", "NO",
                                "-prefs.idioma", "espanol", "-prefs.tema", tema, "-prefs.tamano", tamano,
                                "-modoRevision.presupuesto", semilla, "-modoRevision.rol", rol]
        app.launch()
    }

    private func abrirPresupuestoDesdeTesoreria() {
        XCTAssertTrue(app.tabBars.buttons["Tesorería"].waitForExistence(timeout: 30))
        app.tabBars.buttons["Tesorería"].tap(); sleep(2)
        let mosaico = boton("Presupuesto")
        bajarHasta(mosaico)
        XCTAssertTrue(mosaico.exists, "### el hub sin el mosaico «Presupuesto»")
        mosaico.tap(); sleep(3)
    }

    /// Oscuro y letra «Muy grande», y de paso reabrir y volver a aprobar.
    func testPresupuestoOscuroLetraGrandeYReabrir() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "solo iPhone")
        lanzarConPresupuesto("aprobado", tema: "oscuro", tamano: "muyGrande")
        abrirPresupuestoDesdeTesoreria()
        foto("rev-1-p1-anio")
        app.segmentedControls.firstMatch.buttons.element(boundBy: 0).tap(); sleep(2)
        foto("rev-2-p1-mes")
        app.swipeUp(velocity: .slow); sleep(1)
        foto("rev-3-p1-mes-abajo")
        app.swipeDown(velocity: .fast); app.swipeDown(velocity: .fast); sleep(1)
        app.segmentedControls.firstMatch.buttons.element(boundBy: 2).tap(); sleep(2)
        let fila = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", " de $")).firstMatch
        if fila.waitForExistence(timeout: 3) { fila.tap(); sleep(2); foto("rev-4-detalle"); app.navigationBars.buttons.firstMatch.tap(); sleep(2) }

        // Reabrir: el ⋯ ya no ofrece Editar, ofrece Reabrir…
        app.buttons["Más"].firstMatch.tap(); sleep(1)
        foto("rev-5-menu-aprobado")
        XCTAssertFalse(boton("Editar").exists, "### aprobado y el ⋯ sigue ofreciendo Editar")
        boton("Reabrir").tap(); sleep(1)
        foto("rev-6-confirmar-reabrir")
        app.buttons.matching(NSPredicate(format: "label == %@", "Reabrir")).firstMatch.tap(); sleep(3)
        foto("rev-7-reabierto")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "reabierto")).firstMatch.exists,
                      "### después de reabrir el subtítulo no dice «Reabierto»")

        app.buttons["Más"].firstMatch.tap(); sleep(1)
        boton("Editar").tap(); sleep(3)
        foto("rev-8-editor")
        let primera = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "$")).element(boundBy: 1)
        if primera.exists { primera.tap(); sleep(2); foto("rev-9-reparto"); app.navigationBars.buttons.firstMatch.tap(); sleep(1) }
        app.buttons["Cerrar"].firstMatch.tap(); sleep(2)

        app.buttons["Más"].firstMatch.tap(); sleep(1)
        boton("Aprobar").tap(); sleep(2)
        foto("rev-10-aprobar")
        let aprobar = app.buttons.matching(NSPredicate(format: "label == %@", "Aprobar")).firstMatch
        bajarHasta(aprobar)
        aprobar.tap(); sleep(3)
        foto("rev-11-aprobado-otra-vez")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Aprobado")).firstMatch.exists,
                      "### no volvió a quedar «Aprobado»")

        app.tabBars.buttons["Inicio"].tap(); sleep(3)
        let tarjeta = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Gastos del año")).firstMatch
        bajarHasta(tarjeta, veces: 4)
        foto("rev-12-inicio")
        app.tabBars.buttons["Tesorería"].tap(); sleep(1)
        app.tabBars.buttons["Tesorería"].tap(); sleep(2)
        boton("Reportes").tap(); sleep(3)
        let carta = boton("Presupuesto contra lo real")
        bajarHasta(carta)
        carta.tap(); sleep(3)
        foto("rev-13-reporte")
    }

    /// El tesorero arma y edita, pero no aprueba. Y «Copiar de» el año pasado.
    func testPresupuestoComoTesorero() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "solo iPhone")
        lanzarConPresupuesto("anterior", rol: "tesorero")
        abrirPresupuestoDesdeTesoreria()
        foto("tes-1-vacio")
        let copiar = boton("Copiar de")
        XCTAssertTrue(copiar.waitForExistence(timeout: 5), "### P5 sin «Copiar de…» habiendo presupuesto del año pasado")
        copiar.tap(); sleep(2)
        foto("tes-2-copiar")
        try? app.debugDescription.write(toFile: "/tmp/pres-arbol-copiar.txt", atomically: true, encoding: .utf8)
        app.buttons.matching(NSPredicate(format: "label == %@", "Copiar")).firstMatch.tap(); sleep(3)
        foto("tes-3-editor-copiado")
        app.buttons["Cerrar"].firstMatch.tap(); sleep(2)
        foto("tes-4-borrador")
        app.buttons["Más"].firstMatch.tap(); sleep(1)
        foto("tes-5-menu")
        let aprobarMenu = boton("Aprobar")
        XCTAssertTrue(aprobarMenu.exists, "### el ⋯ del tesorero sin «Aprobar…» (debe verse apagado)")
        XCTAssertFalse(aprobarMenu.isEnabled, "### el tesorero puede pulsar «Aprobar…»")
    }

    /// La secretaría: sin Tesorería, ve el presupuesto aprobado en Reportes.
    func testPresupuestoComoSecretaria() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "solo iPhone")
        lanzarConPresupuesto("aprobado", rol: "secretaria")
        XCTAssertTrue(app.tabBars.buttons["Reportes"].waitForExistence(timeout: 30), "### la secretaria sin pestaña Reportes")
        XCTAssertFalse(app.tabBars.buttons["Tesorería"].exists, "### la secretaria ve Tesorería")
        app.tabBars.buttons["Reportes"].tap(); sleep(3)
        foto("sec-1-reportes")
        let carta = boton("Presupuesto contra lo real")
        bajarHasta(carta)
        XCTAssertTrue(carta.exists, "### la secretaria no ve «Presupuesto contra lo real»")
        carta.tap(); sleep(3)
        foto("sec-2-reporte")
        app.swipeUp(velocity: .slow); sleep(1)
        foto("sec-3-reporte-abajo")
        XCTAssertFalse(boton("Editar").exists, "### la secretaria ve «Editar»")
        if app.buttons["Más"].exists {
            app.buttons["Más"].firstMatch.tap(); sleep(1)
            foto("sec-4-menu")
            XCTAssertFalse(boton("Reabrir").exists || boton("Aprobar").exists, "### la secretaria ve Aprobar/Reabrir")
        }
    }

    // MARK: - P3: «Redondear a $10», «Deshacer» la copia, y lo reabierto sin «Copiar de»

    private var aviso: XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Copiado de")).firstMatch
    }

    /// Los montos del año que se ven, como texto («$1,230.00»).
    private func montos() -> [String] {
        app.textFields.allElementsBoundByIndex.map { ($0.value as? String) ?? "" }.filter { $0.hasPrefix("$") }
    }

    /// En la hoja de copiar: el ajuste, la casilla y «Copiar».
    private func copiarEnLaHoja(subir: Int, redondear: Bool = true, foto nombre: String? = nil) {
        let casilla = app.switches.matching(NSPredicate(format: "label == %@", "Redondear a $10")).firstMatch
        XCTAssertTrue(casilla.waitForExistence(timeout: 5), "### la hoja de copiar sin «Redondear a $10»")
        XCTAssertEqual(casilla.value as? String, "1", "### «Redondear a $10» no viene encendido")
        if !redondear { casilla.switches.firstMatch.tap(); sleep(1) }
        let mas = app.steppers.firstMatch.buttons.element(boundBy: 1)
        for _ in 0..<subir { mas.tap() }
        if let nombre { foto(nombre) }
        app.buttons.matching(NSPredicate(format: "label == %@", "Copiar")).firstMatch.tap(); sleep(3)
    }

    /// iPhone: copiar +5 % redondeado, deshacer, copiar otra vez, copiar
    /// encima (reemplaza, no duplica) y deshacer esa, que devuelve lo de antes.
    func testCopiarRedondearYDeshacerEnElIPhone() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "solo iPhone")
        lanzarConPresupuesto("anterior")
        abrirPresupuestoDesdeTesoreria()
        boton("Copiar de").tap(); sleep(2)
        copiarEnLaHoja(subir: 5, foto: "cop-1-hoja")
        foto("cop-2-copiado")
        XCTAssertTrue(aviso.waitForExistence(timeout: 5), "### tras copiar no sale el aviso «Copiado de…»")
        XCTAssertEqual(aviso.label, "Copiado de lo presupuestado en \(Calendar.current.component(.year, from: Date()) - 1), +5 %.")
        let primera = montos()
        XCTAssertFalse(primera.isEmpty, "### el editor sin montos tras copiar")
        for m in primera { XCTAssertTrue(m.hasSuffix("0.00"), "### «\(m)» no está redondeado a $10") }

        app.buttons["Deshacer"].firstMatch.tap(); sleep(2)
        foto("cop-3-deshecho")
        XCTAssertFalse(aviso.exists, "### el aviso sigue tras deshacer")
        XCTAssertTrue(montos().isEmpty, "### deshacer no quitó las líneas copiadas: \(montos())")

        // Desde el ⋯ del editor, sin ajuste ni redondeo: los montos del año pasado tal cual.
        app.buttons["Más acciones"].firstMatch.tap(); sleep(1)
        boton("Copiar de").tap(); sleep(2)
        copiarEnLaHoja(subir: 0, redondear: false)
        let base = montos()
        XCTAssertEqual(base.count, primera.count, "### la segunda copia no trajo las mismas líneas")
        // Encima, +10 %: reemplaza los montos, no agrega líneas.
        app.buttons["Más acciones"].firstMatch.tap(); sleep(1)
        boton("Copiar de").tap(); sleep(2)
        foto("cop-4-hoja-encima")
        copiarEnLaHoja(subir: 10)
        foto("cop-5-encima")
        XCTAssertEqual(montos().count, base.count, "### copiar encima duplicó líneas: \(montos())")
        XCTAssertNotEqual(montos(), base, "### copiar encima no cambió los montos")
        XCTAssertTrue(aviso.label.contains("+10"), "### el aviso no dice +10 %: \(aviso.label)")
        app.buttons["Deshacer"].firstMatch.tap(); sleep(2)
        foto("cop-6-deshecho-encima")
        // La lista es perezosa: sin el aviso caben más filas, así que se
        // comparan las que se ven en las dos.
        let despues = montos(), n = min(despues.count, base.count)
        XCTAssertGreaterThan(n, 3)
        XCTAssertEqual(Array(despues.prefix(n)), Array(base.prefix(n)), "### deshacer no devolvió los montos de antes de copiar encima")
        XCTAssertFalse(aviso.exists, "### el aviso sigue tras deshacer")
        app.buttons["Cerrar"].firstMatch.tap(); sleep(2)
    }

    /// Reabierto, el editor ya no ofrece «Copiar de…»; y la hoja de aprobar
    /// tiene una sola salida, «Cancelar» (P4).
    func testReabiertoSinCopiarYAprobarConUnaSalida() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "solo iPhone")
        lanzarConPresupuesto("aprobado")
        abrirPresupuestoDesdeTesoreria()
        app.buttons["Más"].firstMatch.tap(); sleep(1)
        boton("Reabrir").tap(); sleep(1)
        app.buttons.matching(NSPredicate(format: "label == %@", "Reabrir")).firstMatch.tap(); sleep(3)
        app.buttons["Más"].firstMatch.tap(); sleep(1)
        boton("Editar").tap(); sleep(3)
        foto("reab-1-editor")
        XCTAssertFalse(app.buttons["Más acciones"].exists, "### el editor reabierto sigue con el ⋯ de «Copiar de…»")
        XCTAssertFalse(boton("Copiar de").exists, "### el editor reabierto ofrece «Copiar de…»")
        app.buttons["Cerrar"].firstMatch.tap(); sleep(2)
        app.buttons["Más"].firstMatch.tap(); sleep(1)
        boton("Aprobar").tap(); sleep(2)
        foto("reab-2-aprobar")
        XCTAssertTrue(app.buttons["Cancelar"].exists, "### la hoja de aprobar sin «Cancelar»")
        XCTAssertFalse(app.buttons["Cerrar"].exists, "### la hoja de aprobar tiene «Cerrar» además de «Cancelar»")
        app.buttons["Cancelar"].firstMatch.tap(); sleep(2)
    }

    /// Con el año de hoy creado, el ⋯ de P1 lleva a otro año (antes solo P5
    /// tenía selector) y P5 devuelve al de hoy.
    func testOtroAnioDesdeP1() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "solo iPhone")
        lanzarConPresupuesto("aprobado")
        abrirPresupuestoDesdeTesoreria()
        let hoy = Calendar.current.component(.year, from: Date())
        app.buttons["Más"].firstMatch.tap(); sleep(1)
        let anio = boton("Año")
        XCTAssertTrue(anio.waitForExistence(timeout: 3), "### el ⋯ de P1 sin «Año»")
        foto("anio-1-menu")
        anio.tap(); sleep(1)
        foto("anio-2-submenu")
        app.buttons[String(hoy + 1)].firstMatch.tap(); sleep(3)
        foto("anio-3-siguiente")
        XCTAssertTrue(app.staticTexts["Aún no hay presupuesto para \(hoy + 1)"].waitForExistence(timeout: 5),
                      "### elegir \(hoy + 1) en el ⋯ no llevó a su P5")
        app.segmentedControls.firstMatch.buttons[String(hoy)].tap(); sleep(3)
        foto("anio-4-de-vuelta")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Aprobado")).firstMatch.exists,
                      "### al volver a \(hoy) no salió el aprobado")
    }

    /// iPad apaisado: copiar desde P5 abre la tabla con el aviso y «Deshacer»;
    /// y reabierto, la barra ya no lleva «Copiar del año pasado».
    func testCopiarYDeshacerEnElIPad() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "solo iPad")
        XCUIDevice.shared.orientation = .landscapeLeft
        lanzarConPresupuesto("anterior")
        XCTAssertTrue(boton("Inicio").waitForExistence(timeout: 30))
        let fila = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Presupuesto")).allElementsBoundByIndex
            .first { $0.frame.minX < 200 }
        fila?.tap(); sleep(3)
        boton("Copiar de").tap(); sleep(2)
        copiarEnLaHoja(subir: 5, foto: "cop-ipad-1-hoja")
        foto("cop-ipad-2-copiado")
        XCTAssertTrue(aviso.waitForExistence(timeout: 5), "### el iPad sin el aviso «Copiado de…»")
        XCTAssertTrue(boton("Copiar del año pasado").exists, "### la tabla del iPad sin «Copiar del año pasado»")
        let copiados = montos()
        XCTAssertFalse(copiados.isEmpty)
        for m in copiados { XCTAssertTrue(m.hasSuffix("0.00"), "### «\(m)» no está redondeado a $10") }
        app.buttons["Deshacer"].firstMatch.tap(); sleep(2)
        foto("cop-ipad-3-deshecho")
        XCTAssertFalse(aviso.exists, "### el aviso sigue tras deshacer")
        XCTAssertTrue(montos().isEmpty, "### deshacer no quitó las líneas copiadas: \(montos())")
    }

    func testReabiertoSinCopiarEnElIPad() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "solo iPad")
        XCUIDevice.shared.orientation = .landscapeLeft
        lanzarConPresupuesto("aprobado")
        XCTAssertTrue(boton("Inicio").waitForExistence(timeout: 30))
        let fila = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Presupuesto")).allElementsBoundByIndex
            .first { $0.frame.minX < 200 }
        fila?.tap(); sleep(3)
        app.buttons["Más"].firstMatch.tap(); sleep(1)
        boton("Reabrir").tap(); sleep(1)
        app.buttons.matching(NSPredicate(format: "label == %@", "Reabrir")).firstMatch.tap(); sleep(3)
        app.buttons["Más"].firstMatch.tap(); sleep(1)
        boton("Editar").tap(); sleep(3)
        foto("reab-ipad-1-editor")
        XCTAssertFalse(boton("Copiar del año pasado").exists, "### el editor reabierto del iPad ofrece «Copiar del año pasado»")
        boton("Aprobar").tap(); sleep(2)
        foto("reab-ipad-2-aprobar")
        XCTAssertTrue(app.buttons["Cancelar"].exists, "### la hoja de aprobar sin «Cancelar»")
        XCTAssertFalse(app.buttons["Cerrar"].exists, "### la hoja de aprobar tiene «Cerrar» además de «Cancelar»")
        // Aprobar desde la barra del editor: se cierra y vuelve a P1, sin
        // dejar editar lo aprobado.
        let aprobar = app.buttons.matching(NSPredicate(format: "label == %@", "Aprobar")).firstMatch
        bajarHasta(aprobar)
        aprobar.tap(); sleep(3)
        foto("reab-ipad-3-aprobado")
        XCTAssertFalse(app.buttons["Categoría"].exists, "### aprobado y el editor del iPad sigue abierto")
        XCTAssertFalse(app.textFields.firstMatch.exists, "### aprobado y quedan campos editables")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Aprobado")).firstMatch.exists,
                      "### tras aprobar, P1 no dice «Aprobado»")
    }

    // MARK: - El estante de Reportes del iPhone («C · Paper shelf, native iOS»)

    /// **El estante de Reportes** (diseño del 3-nov). Un caso por corrida, con
    /// `TEST_RUNNER_ESTANTE` = admin (fondo y presupuesto aprobado) ·
    /// secretaria · vacio, y `TEST_RUNNER_ESTANTE_TEMA` / `_IDIOMA` / `_TAMANO`.
    /// Deja las capturas para compararlas con el dibujo.
    func testEstanteDeReportes() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "solo iPhone")
        let env = ProcessInfo.processInfo.environment
        let caso = env["ESTANTE"] ?? "admin"
        let tema = env["ESTANTE_TEMA"] ?? "claro"
        let idioma = env["ESTANTE_IDIOMA"] ?? "espanol"
        let tamano = env["ESTANTE_TAMANO"] ?? "normal"
        let es = idioma == "espanol"
        func t(_ a: String, _ b: String) -> String { es ? a : b }
        let p = "estante-\(caso)-\(tema)-\(idioma)-\(tamano)"
        app.launchArguments += ["-modoRevision", "YES", "-bloqueo.biometrico", "NO",
                                "-prefs.idioma", idioma, "-prefs.tema", tema, "-prefs.tamano", tamano,
                                "-modoRevision.presupuesto", caso == "admin" ? "aprobado" : "ninguno",
                                "-modoRevision.rol", caso == "secretaria" ? "secretaria" : "administrador",
                                "-modoRevision.vacia", caso == "vacio" ? "YES" : "NO"]
        app.launch()

        if caso == "admin" && env["ESTANTE_SIN_FONDO"] == nil {
            // Un fondo con saldo, para que salga «Saldos por fondo».
            XCTAssertTrue(app.tabBars.buttons[t("Ajustes", "Settings")].waitForExistence(timeout: 30))
            app.tabBars.buttons[t("Ajustes", "Settings")].tap(); sleep(2)
            let fondos = boton(t("Fondos", "Funds")); bajarHasta(fondos); fondos.tap(); sleep(2)
            boton(t("Crear el primer fondo", "Create the first fund")).tap(); sleep(2)
            let campos = app.textFields
            campos.element(boundBy: 0).tap(); app.typeText("Misiones")
            campos.element(boundBy: 2).tap(); app.typeText("1250")
            app.buttons[t("Guardar", "Save")].tap(); sleep(2)
        }

        if caso == "secretaria" {
            XCTAssertTrue(app.tabBars.buttons[t("Reportes", "Reports")].waitForExistence(timeout: 30))
            app.tabBars.buttons[t("Reportes", "Reports")].tap()
        } else {
            let tes = app.tabBars.buttons[t("Tesorería", "Treasury")]
            XCTAssertTrue(tes.waitForExistence(timeout: 30))
            tes.tap(); sleep(1); tes.tap(); sleep(2)
            let rep = boton(t("Reportes", "Reports")); bajarHasta(rep); rep.tap()
        }
        sleep(5)
        foto("\(p)-0-al-entrar")
        app.swipeDown(velocity: .slow); sleep(1)
        foto("\(p)-1")
        print("TEXTOS:" + app.staticTexts.allElementsBoundByIndex.prefix(60).map(\.label).joined(separator: "|"))
        print("BOTONES:" + app.buttons.allElementsBoundByIndex.prefix(60).map(\.label).joined(separator: "|"))
        app.swipeUp(velocity: .slow); sleep(1)
        foto("\(p)-2-abajo")
        app.swipeDown(velocity: .fast); sleep(1)

        // La pastilla del mes.
        let pastilla = boton(t("Periodo", "Period"))
        if pastilla.exists && pastilla.isEnabled {
            pastilla.tap(); sleep(1)
            foto("\(p)-3-menu")
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.95)).tap(); sleep(1)
        }

        // El nombre abre el reporte; la hoja, el PDF.
        let nombre = boton(t("Estado financiero", "Financial statement"))
        XCTAssertTrue(nombre.exists, "### el estante sin «Estado financiero»")
        nombre.tap(); sleep(3)
        foto("\(p)-4-reporte")
        app.navigationBars.buttons.firstMatch.tap(); sleep(2)
        let hoja = boton(t("Vista previa PDF, Estado", "PDF preview, Financial"))
        if hoja.exists && hoja.isEnabled {
            hoja.tap(); sleep(3)
            foto("\(p)-5-pdf")
            for b in ["Cerrar", "Close", "Listo", "Done"] where app.buttons[b].firstMatch.exists {
                app.buttons[b].firstMatch.tap(); sleep(2); break
            }
        }
        if caso == "vacio" {
            let crear = boton(t("Crear presupuesto", "Set up budget"))
            XCTAssertTrue(crear.exists, "### sin presupuesto el estante no ofrece crearlo")
            crear.tap(); sleep(3)
            foto("\(p)-6-crear")
        }
    }
}
