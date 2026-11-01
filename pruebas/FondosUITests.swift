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
}
