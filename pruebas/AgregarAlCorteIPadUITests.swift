import XCTest

/// **«Agregar $N» de la sugerencia de Depósitos, contra Supabase · 15-oct.**
/// La ficha del iPad (handoff 6) propone «Meter el efectivo sin depositar» en
/// un corte abierto y lo hace de un toque. Esta prueba abre el corte «Pruebas»
/// de la Iglesia de prueba, toca el botón y manda la app al fondo y de vuelta:
/// en iOS meter algo en un corte NO dispara la subida, la cola sale al volver
/// al frente (o al arrancar). Lo que quedó se mira desde fuera, con SQL.
///
/// **ESCRIBE EN EL SERVIDOR**: deja el efectivo suelto dentro de «Pruebas».
/// Para repetirla hay que sacarlo antes (`corte_movimientos.deleted = true`,
/// o «Quitar» en la ficha). Necesita sesión en la Iglesia de prueba
/// (`84c92ad0`); con otra, se salta.
///
/// `pruebas/aparato.sh <udid-del-iPad> -only-testing:PruebasUIAparato/AgregarAlCorteIPadUITests`
final class AgregarAlCorteIPadUITests: XCTestCase {

    var app: XCUIApplication!

    override func setUpWithError() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "solo iPad")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
        app = XCUIApplication()
        app.launchArguments = ["-prefs.bienvenidaVista", "1", "-bloqueo.biometrico", "NO",
                               "-prefs.iglesiaConfigurada", "YES", "-prefs.traerDatosOfrecido", "YES",
                               "-AppleLanguages", "(es)", "-AppleLocale", "es_US"]
        app.launch()
        try XCTSkipIf(app.textFields["Correo"].waitForExistence(timeout: 6), "sin sesión")
    }

    private func parada(_ nombre: String, segundos: Double = 4) {
        print("MARCA: \(nombre)")
        fflush(stdout)
        Thread.sleep(forTimeInterval: segundos)
    }

    func testAgregarElEfectivoSuelto() {
        let seccion = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Depósitos'")).firstMatch
        XCTAssertTrue(seccion.waitForExistence(timeout: 30), "no está Depósitos en la barra lateral")
        // Que la sincronización de arranque termine antes de tocar nada.
        parada("arranque", segundos: 12)
        seccion.tap()

        // La fila de vuelo no siempre sale como botón: se busca en todo el árbol.
        let fila = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS 'Pruebas'")).firstMatch
        if !fila.waitForExistence(timeout: 15) { print(app.debugDescription) }
        XCTAssertTrue(fila.exists, "no está el corte «Pruebas»")
        fila.tap()

        let agregar = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Agregar $'")).firstMatch
        if !agregar.waitForExistence(timeout: 10) { print(app.debugDescription) }
        XCTAssertTrue(agregar.exists, "la ficha no sugiere «Agregar $N»")
        print("QA-BOTON: \(agregar.label)")
        parada("antes")
        agregar.tap()

        // La sugerencia desaparece cuando ya no queda efectivo suelto.
        let fuera = NSPredicate(format: "exists == false")
        expectation(for: fuera, evaluatedWith: agregar)
        waitForExpectations(timeout: 10)
        parada("despues")
        // La cola solo sale al volver al frente: sin esto, el 15-oct las seis
        // operaciones se quedaron en `outbox` con 0 intentos.
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 2)
        app.activate()
        parada("subida", segundos: 15)
    }
}
