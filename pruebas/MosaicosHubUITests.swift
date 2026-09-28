import XCTest

/// **Los mosaicos de Tesorería y Secretaría** (handoff del 27-sep, opción 1a).
///
/// Tres cosas por mosaico, en claro y en oscuro:
///
/// 1. **Que lleve a su pantalla.** Se toca y el título del hub tiene que
///    desaparecer; se vuelve tocando otra vez la pestaña.
/// 2. **Que no quede debajo de la barra de pestañas.** El Registro de
///    Secretaría es el último y, sin desplazar, cae bajo la barra: se baja
///    hasta que se puede tocar y su borde inferior tiene que quedar encima.
/// 3. **Que el rótulo blanco se lea.** Se mira el píxel del degradado justo
///    a la derecha del final del rótulo, que es donde el fondo ya es más
///    claro que bajo la última letra, y se le pide 3:1 contra el blanco: el
///    mínimo para un rótulo de 19 semibold.
///
/// Con la maqueta (`-modoRevision YES`): no escribe nada y las cifras son
/// siempre las mismas.
final class MosaicosHubUITests: XCTestCase {

    var app: XCUIApplication!

    override func setUpWithError() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "solo iPhone")
        continueAfterFailure = true
    }

    func abrir(_ tema: String) {
        app = XCUIApplication()
        app.launchArguments = ["-prefs.bienvenidaVista", "YES",
                               "-prefs.idioma", "ingles", "-AppleLanguages", "(en)",
                               "-prefs.tema", tema, "-modoRevision", "YES",
                               "-bloqueo.biometrico", "NO"]
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 25))
        sleep(3)
    }

    func parada(_ n: String) {
        print("MARCA:\(n)"); fflush(stdout)
        Thread.sleep(forTimeInterval: 2.5)
    }

    func testTesoreria() {
        for tema in ["claro", "oscuro"] {
            abrir(tema)
            recorrer(pestana: "Treasury", titulo: "Treasury Categories",
                     mosaicos: ["Transactions", "Contributors", "Deposits", "Reports", "Log"],
                     tema: tema)
        }
    }

    func testSecretaria() {
        for tema in ["claro", "oscuro"] {
            abrir(tema)
            recorrer(pestana: "Secretary", titulo: "Secretary Categories",
                     mosaicos: ["Membership", "Membership reports", "Calendar", "Service log",
                                "Minutes", "Letters & transfers", "Log"],
                     tema: tema)
        }
    }

    // MARK: - El recorrido

    func recorrer(pestana: String, titulo: String, mosaicos: [String], tema: String) {
        let tab = app.tabBars.buttons[pestana]
        XCTAssertTrue(tab.waitForExistence(timeout: 10), "### no encontré la pestaña \(pestana)")
        tab.tap(); sleep(2)
        parada("mosaicos-\(pestana)-\(tema)")

        for nombre in mosaicos {
            // El botón se llama como el rótulo, o "Rótulo, 3" con insignia.
            // Por igualdad y no por prefijo: "Membership" casaría también
            // con "Membership reports".
            let boton = app.buttons.matching(
                NSPredicate(format: "label == %@ OR label BEGINSWITH %@", nombre, "\(nombre), ")
            ).firstMatch
            XCTAssertTrue(boton.waitForExistence(timeout: 5), "### no encontré el mosaico \(nombre)")

            for _ in 0..<5 where !boton.isHittable || boton.frame.maxY > tabBarMinY() {
                app.swipeUp(velocity: .slow); sleep(1)
            }
            XCTAssertTrue(boton.isHittable, "### \(nombre) no se puede tocar")
            XCTAssertLessThanOrEqual(boton.frame.maxY, tabBarMinY(),
                                     "### \(nombre) queda debajo de la barra de pestañas: \(boton.frame)")

            if let c = contrasteTrasElRotulo(en: boton.frame, ancho: nombre == "Log") {
                print("### contraste \(pestana)/\(nombre)/\(tema): \(String(format: "%.2f", c.0)) sobre \(c.1)")
                XCTAssertGreaterThanOrEqual(c.0, 3.0,
                    "### el rótulo \(nombre) (\(tema)) queda sobre \(c.1): \(c.0):1")
            } else {
                XCTFail("### no pude medir el rótulo de \(nombre) (\(tema))")
            }

            boton.tap(); sleep(2)
            let cabecera = app.staticTexts[titulo].firstMatch
            XCTAssertFalse(cabecera.isHittable, "### tocar \(nombre) no llevó a ninguna parte")
            parada("destino-\(pestana)-\(nombre.replacingOccurrences(of: " ", with: "_").replacingOccurrences(of: "&", with: "y"))-\(tema)")

            // Tocar la pestaña ya elegida vuelve a la raíz de su pila.
            tab.tap(); sleep(2)
            XCTAssertTrue(cabecera.waitForExistence(timeout: 5),
                          "### no volví al hub desde \(nombre)")
            app.swipeDown(velocity: .fast); sleep(1)
        }
    }

    func tabBarMinY() -> CGFloat {
        let barra = app.tabBars.firstMatch
        return barra.exists ? barra.frame.minY : app.frame.maxY
    }

    // MARK: - La medida

    /// El contraste del blanco contra el degradado **justo después del
    /// rótulo**.
    ///
    /// **No se usa el marco del rótulo**: en un mosaico sin insignia el botón
    /// absorbe el texto y XCUITest devuelve como marco del rótulo el del
    /// mosaico entero, así que la muestra caía fuera, sobre el fondo de la
    /// pantalla (1.12:1 en claro, 21:1 en oscuro: los dos, mentira). Se busca
    /// el final del texto en los píxeles: en la franja del rótulo —la parte
    /// de abajo del mosaico, o el centro si es ancho— el píxel casi blanco más
    /// a la derecha es la última letra. Se mide 4 pt más allá, a media altura
    /// de la franja, y se queda el píxel más claro de una columna de 6 pt: un
    /// resto de letra suavizada solo puede bajar el resultado.
    func contrasteTrasElRotulo(en marco: CGRect, ancho: Bool) -> (Double, String)? {
        let captura = XCUIScreen.main.screenshot()
        guard let cg = captura.image.cgImage else { return nil }
        let esc = CGFloat(cg.width) / captura.image.size.width
        // La franja: en el pequeño, los 50 pt de abajo menos el relleno; en el
        // ancho, 24 pt centrados. Sin la columna de la derecha (la insignia).
        let franja = ancho
            ? CGRect(x: marco.minX + 60, y: marco.midY - 12, width: marco.width - 100, height: 24)
            : CGRect(x: marco.minX + 10, y: marco.maxY - 64, width: marco.width - 20, height: 50)
        let caja = CGRect(x: franja.minX * esc, y: franja.minY * esc,
                          width: franja.width * esc, height: franja.height * esc).integral
        guard caja.maxX <= CGFloat(cg.width), caja.maxY <= CGFloat(cg.height),
              let recorte = cg.cropping(to: caja) else { return nil }

        let an = recorte.width, al = recorte.height
        var bytes = [UInt8](repeating: 0, count: an * al * 4)
        guard let ctx = CGContext(data: &bytes, width: an, height: al,
                                  bitsPerComponent: 8, bytesPerRow: an * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        ctx.draw(recorte, in: CGRect(x: 0, y: 0, width: an, height: al))
        func px(_ x: Int, _ y: Int) -> (UInt8, UInt8, UInt8) {
            let i = (y * an + x) * 4; return (bytes[i], bytes[i + 1], bytes[i + 2])
        }

        // La última letra: el píxel casi blanco más a la derecha, y su renglón.
        var finX = -1, finY = 0
        for y in 0..<al { for x in 0..<an {
            let (r, g, b) = px(x, y)
            if r > 235, g > 235, b > 235, x > finX { finX = x; finY = y }
        } }
        guard finX >= 0 else { return nil }

        func lineal(_ v: UInt8) -> Double {
            let c = Double(v) / 255
            return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        let x = min(an - 1, finX + Int(4 * esc))
        var peor = (luz: -1.0, hex: "")
        for y in max(0, finY - Int(3 * esc))..<min(al, finY + Int(3 * esc)) {
            let (r, g, b) = px(x, y)
            let luz = 0.2126 * lineal(r) + 0.7152 * lineal(g) + 0.0722 * lineal(b)
            if luz > peor.luz { peor = (luz, String(format: "#%02X%02X%02X", r, g, b)) }
        }
        return (1.05 / (peor.luz + 0.05), peor.hex)
    }
}
