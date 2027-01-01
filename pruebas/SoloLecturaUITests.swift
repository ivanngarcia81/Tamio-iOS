import XCTest

/// **Que en solo lectura el iPhone y el iPad no guarden, y lo digan.**
///
/// La barrera está en la cola de salida (`OperacionPendiente.willInsert`) y el
/// aviso lo pinta la raíz (`AvisoSoloLectura`). En el Mac se vio el 26-sep; esto
/// es lo mismo en el iPhone y el iPad, con una sesión de verdad: con la maqueta el
/// interruptor no hace nada y la maqueta guarda en memoria, sin cola.
///
/// Se corre con `-vigenciaForzada soloLectura` (solo DEBUG), sin tocar la
/// suscripción en el servidor. Si la barrera fallara, quedaría un ingreso de
/// 1.23 en la iglesia de la sesión: comprobar la cola antes y después.
///
/// Vio el 27-sep, en el iPhone y en el iPad, que el aviso de la raíz se quedaba
/// callado para toda la sesión tras el «Couldn't save» de Inicio
/// (`AvisoSoloLectura.rechazado`).
final class SoloLecturaEnAparato: XCTestCase {
    var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = true
        // En el iPad, apaisado: la barra lateral se ve sin abrirla.
        if UIDevice.current.userInterfaceIdiom == .pad {
            XCUIDevice.shared.orientation = .landscapeLeft
        }
        app = XCUIApplication()
        app.launchArguments += ["-prefs.idioma", "ingles", "-AppleLanguages", "(en)"]
        app.launchArguments += ["-bloqueo.biometrico", "NO", "-vigenciaForzada", "soloLectura"]
        app.launch(); sleep(3)
    }

    func foto(_ nombre: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = nombre
        a.lifetime = .keepAlways
        add(a)
        print("MARCA:\(nombre)"); fflush(stdout)
    }

    /// En el iPad el teclado de números es una ventanita, y el primer toque
    /// fuera solo la cierra: hace falta otro para llegar a «Save».
    func guardar() {
        app.buttons["Save"].firstMatch.tap(); sleep(1)
        if UIDevice.current.userInterfaceIdiom == .pad, !app.alerts.firstMatch.exists {
            app.buttons["Save"].firstMatch.tap(); sleep(1)
        }
    }

    func testGuardarUnIngresoDaElAvisoYNoSeGuarda() {
        foto("1-inicio")
        let nuevo = app.buttons["New"].firstMatch
        guard nuevo.waitForExistence(timeout: 5) else {
            print("BOTONES:" + app.buttons.allElementsBoundByIndex.map(\.label).joined(separator: "|"))
            return XCTFail("no hay botón New en Inicio")
        }
        print("NEW-ACTIVO:\(nuevo.isEnabled)")
        nuevo.tap(); sleep(3)

        let campo = app.textFields.element(boundBy: 0)
        guard campo.waitForExistence(timeout: 5) else { return XCTFail("no se abrió la hoja") }
        campo.tap(); sleep(1)
        campo.typeText("1.23"); sleep(1)
        foto("2-hoja-llena")

        guardar(); sleep(1)
        foto("3-tras-guardar")

        // Inicio atrapa el error y lo enseña en su «Couldn't save», con el
        // motivo de la barrera: vale cualquiera de los dos avisos.
        let aviso = app.alerts["Tamio is read-only"]
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 5), "no salió ningún aviso")
        XCTAssertTrue(app.alerts.firstMatch.staticTexts.allElementsBoundByIndex
            .contains { $0.label.contains("read-only") }, "el aviso no dice que es solo lectura")
        print("ALERTAS:" + app.alerts.allElementsBoundByIndex.map(\.label).joined(separator: "|"))
        print("TEXTOS-ALERTA:" + app.alerts.firstMatch.staticTexts.allElementsBoundByIndex
            .map(\.label).joined(separator: "|"))
        if aviso.exists { aviso.buttons["OK"].tap(); sleep(2) }
        foto("4-tras-ok")

        // ¿Sigue abierta la hoja, con lo tecleado? ¿Salió otra alerta detrás?
        print("ALERTAS-DESPUES:" + app.alerts.allElementsBoundByIndex.map(\.label).joined(separator: "|"))
        print("HOJA-ABIERTA:\(app.buttons["Save"].exists)")
        if app.alerts.firstMatch.exists {
            foto("5-otra-alerta")
            app.alerts.firstMatch.buttons.firstMatch.tap(); sleep(2)
        }
        if app.buttons["Cancel"].exists { app.buttons["Cancel"].tap(); sleep(2) }
        foto("6-final")
    }

    /// Un alta de la Agenda, que guarda con `try?`: lo único que puede avisar es
    /// `AvisoSoloLectura`, desde la raíz.
    func altaEnAgenda(_ pref: String) -> Bool {
        // En el iPhone, por la pestaña Secretary; en el iPad, la fila de la
        // barra lateral, que empieza igual.
        if UIDevice.current.userInterfaceIdiom == .phone {
            app.tabBars.buttons["Secretary"].tap(); sleep(2)
        }
        let fila = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Calendar'")).firstMatch
        guard fila.waitForExistence(timeout: 5) else {
            print("BOTONES:" + app.buttons.allElementsBoundByIndex.map(\.label).joined(separator: "|"))
            XCTFail("no encuentro Calendar"); return false
        }
        fila.tap(); sleep(3)
        let nuevo = app.navigationBars.buttons["New"].firstMatch
        // Con el calendario grande del iPad no va en la barra y dice «New event».
        (nuevo.exists ? nuevo : app.buttons["New event"].firstMatch).tap(); sleep(3)
        let titulo = app.textFields["Title"].firstMatch
        guard titulo.waitForExistence(timeout: 5) else { XCTFail("no se abrió la hoja"); return false }
        titulo.tap(); titulo.typeText("Prueba solo lectura"); sleep(1)
        app.buttons["Save"].firstMatch.tap(); sleep(1)
        foto("\(pref)-agenda-tras-guardar")
        let aviso = app.alerts["Tamio is read-only"]
        let salio = aviso.waitForExistence(timeout: 8)
        foto("\(pref)-agenda-aviso")
        print("AGENDA-\(pref)-AVISO:\(salio) ALERTAS:" + app.alerts.allElementsBoundByIndex.map(\.label).joined(separator: "|"))
        if salio { aviso.buttons["OK"].tap(); sleep(2) }
        return salio
    }

    func testAgendaSolaDaElAviso() {
        XCTAssertTrue(altaEnAgenda("A"), "la Agenda sola no avisó")
    }

    /// Lo mismo, pero después del «Couldn't save» de Inicio: si el aviso de la
    /// raíz se quedó en `mostrando` sin llegar a salir, aquí ya no sale.
    func testAgendaTrasInicioDaElAviso() {
        app.buttons["New"].firstMatch.tap(); sleep(3)
        let campo = app.textFields.element(boundBy: 0)
        guard campo.waitForExistence(timeout: 5) else { return XCTFail("no se abrió la hoja") }
        campo.tap(); campo.typeText("1.23"); sleep(1)
        guardar(); sleep(2)
        print("INICIO-ALERTAS:" + app.alerts.allElementsBoundByIndex.map(\.label).joined(separator: "|"))
        if app.alerts.firstMatch.exists { app.alerts.firstMatch.buttons.firstMatch.tap(); sleep(4) }
        XCTAssertTrue(altaEnAgenda("B"), "tras Inicio, la Agenda no avisó")
    }
}
