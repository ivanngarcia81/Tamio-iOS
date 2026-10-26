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
}
