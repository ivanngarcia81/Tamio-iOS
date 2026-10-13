import XCTest

/// Recorre las cuatro listas con tarjeta grande del teléfono —Ingresos,
/// Gastos, Aportantes y Membresía— y deja una MARCA en cada parada para que
/// `capturar.sh` fotografíe desde fuera. El idioma llega en `IDIOMA`; el modo
/// oscuro y el tamaño de letra los pone quien la lanza, con `simctl ui`.
///
/// Corre contra la maqueta (`ModoRevision.activada = true` en la copia), así
/// que los nombres son los de la semilla.
final class TarjetasTelefono: XCTestCase {

    var app: XCUIApplication!

    private let enIngles = ProcessInfo.processInfo.environment["IDIOMA"] == "en"
    private func t(_ es: String, _ en: String) -> String { enIngles ? en : es }
    private var prefijo: String { ProcessInfo.processInfo.environment["PREFIJO"] ?? "" }

    override func setUpWithError() throws {
        continueAfterFailure = true
        app = XCUIApplication()
        app.launchArguments = [
            "-prefs.idioma", enIngles ? "ingles" : "espanol",
            "-prefs.bienvenidaVista", "1",
            "-AppleLanguages", enIngles ? "(en-US)" : "(es-MX)",
            "-AppleLocale", enIngles ? "en_US" : "es_MX",
            "-bloqueo.biometrico", "NO",
        ]
        app.launch()
        sleep(3)
    }

    private func parada(_ nombre: String) {
        print("MARCA:\(prefijo)\(nombre)")
        fflush(stdout)
        Thread.sleep(forTimeInterval: 3)
    }

    private func pestana(_ nombre: String) {
        let b = app.tabBars.buttons[nombre]
        guard b.waitForExistence(timeout: 6) else { print("  !! no existe la pestaña \(nombre)"); return }
        b.tap(); sleep(2)
    }

    @discardableResult
    private func abrirFila(_ inicio: String) -> Bool {
        let p = NSPredicate(format: "label BEGINSWITH %@", inicio)
        for intento in 0..<5 {
            let e = app.buttons.matching(p).firstMatch
            if e.waitForExistence(timeout: intento == 0 ? 5 : 1) && e.isHittable {
                e.tap(); sleep(2); return true
            }
            app.swipeUp(velocity: .slow); sleep(1)
        }
        print("  !! no encontré la fila \(inicio)")
        return false
    }

    private func tocarBoton(_ etiqueta: String) {
        let b = app.buttons.matching(NSPredicate(format: "label == %@", etiqueta)).firstMatch
        guard b.waitForExistence(timeout: 5) else { print("  !! no está el botón \(etiqueta)"); return }
        b.tap(); sleep(2)
    }

    private func volver() {
        let atras = app.navigationBars.buttons.element(boundBy: 0)
        if atras.exists && atras.isHittable { atras.tap(); sleep(2) }
    }

    /// Una pasada hacia abajo, para ver las tarjetas que no caben en la primera
    /// pantalla. Despacio: rápido, la lista sigue moviéndose en la captura.
    private func bajar() {
        app.swipeUp(velocity: .slow); sleep(2)
    }

    private func subir() {
        app.swipeDown(velocity: .fast); app.swipeDown(velocity: .fast); sleep(1)
    }

    /// Abre el ⋯ de la primera tarjeta, fotografía el menú y lo cierra.
    private func menuPrimeraTarjeta(_ nombre: String) {
        let b = app.buttons.matching(NSPredicate(format: "label == %@", t("Más acciones", "More actions"))).firstMatch
        guard b.waitForExistence(timeout: 4), b.isHittable else { print("  !! no hay ⋯ en \(nombre)"); return }
        b.tap(); sleep(1)
        parada(nombre)
        app.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.08)).tap(); sleep(1)
    }

    func testRecorrido() {
        pestana(t("Tesorería", "Treasury"))
        if abrirFila(t("Movimientos", "Transactions")) {
            parada("01-ingresos")
            bajar(); parada("02-ingresos-abajo")
            subir()
            menuPrimeraTarjeta("03-ingresos-menu")
            tocarBoton(t("Gastos", "Expenses"))
            parada("04-gastos")
            bajar(); parada("05-gastos-abajo")
            subir()
            menuPrimeraTarjeta("06-gastos-menu")
            volver()
        }
        if abrirFila(t("Aportantes", "Contributors")) {
            parada("07-aportantes")
            bajar(); parada("08-aportantes-abajo")
            subir()
            menuPrimeraTarjeta("09-aportantes-menu")
            volver()
        }
        pestana(t("Secretaría", "Secretary"))
        if abrirFila(t("Membresía", "Membership")) {
            parada("10-membresia")
            bajar(); parada("11-membresia-abajo")
            subir()
            menuPrimeraTarjeta("12-membresia-menu")
        }
    }
}
