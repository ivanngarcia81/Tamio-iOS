import XCTest
import CryptoKit

/// **El segundo factor y la ventana de Plaid, en el iPhone** (6-oct-2026).
///
/// Plaid aprobó producción contra la promesa de MFA en la app donde se abre su
/// ventana, y en el iPhone nunca se había probado un banco con OAuth (Chase,
/// Wells Fargo y Bank of America conectan así en producción). Una sola pasada:
///
/// 1. activa la verificación en dos pasos (la prueba calcula el código TOTP
///    con el secreto que enseña la hoja),
/// 2. cierra sesión y vuelve a entrar con contraseña y código,
/// 3. conecta First Platypus (sin OAuth) y lo desconecta,
/// 4. intenta conectar «Platypus OAuth Bank» y deja el árbol en el log.
///
/// **Necesita una cuenta DESECHABLE** con el banco encendido en su iglesia
/// (USD, `banco_habilitado`): `TEST_RUNNER_CORREO_PRUEBA` y
/// `TEST_RUNNER_CLAVE_PRUEBA`. Le deja el segundo factor puesto; la cuenta se
/// borra después con `borrar-cuenta`, que también suelta los bancos en Plaid.
/// Cada paso adjunta su captura al `.xcresult`.
final class SegundoFactorYPlaidUITests: XCTestCase {

    var app: XCUIApplication!
    private var secreto = ""

    override func setUpWithError() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "solo iPhone")
        // **Desde el 7-oct-2026 el banco habla con Plaid de PRODUCCIÓN**: First
        // Platypus y `user_good` ya no existen, y las líneas de sandbox de la
        // Iglesia de prueba (las de $777.13, `e2e-f4-*`) se borraron al pasar.
        // Sin sandbox estas pruebas fallarían con mensajes que no dicen eso, así
        // que se saltan. Para correrlas hace falta volver a un entorno de
        // sandbox y pasarles `TEST_RUNNER_BANCO_SANDBOX=1` (ver `docs/PLAID.md`).
        try XCTSkipUnless(ProcessInfo.processInfo.environment["BANCO_SANDBOX"] == "1",
                          "el banco está en producción: estas pruebas piden sandbox (TEST_RUNNER_BANCO_SANDBOX=1)")
        continueAfterFailure = true
        app = XCUIApplication()
        app.launchArguments = ["-prefs.bienvenidaVista", "1", "-bloqueo.biometrico", "NO",
                               "-prefs.iglesiaConfigurada", "YES", "-prefs.traerDatosOfrecido", "YES",
                               "-AppleLanguages", "(es)", "-AppleLocale", "es_US"]
        app.launch()
    }

    private var correo: String { ProcessInfo.processInfo.environment["CORREO_PRUEBA"] ?? "" }
    private var clave: String { ProcessInfo.processInfo.environment["CLAVE_PRUEBA"] ?? "" }

    private func foto(_ nombre: String, segundos: Double = 1.5) {
        Thread.sleep(forTimeInterval: segundos)
        let captura = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        captura.name = nombre
        captura.lifetime = .keepAlways
        add(captura)
        print("FOTO: \(nombre)")
    }

    private func boton(_ empieza: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", empieza)).firstMatch
    }

    func testSegundoFactorYPlaid() throws {
        try XCTSkipIf(correo.isEmpty || clave.isEmpty, "falta TEST_RUNNER_CORREO_PRUEBA / CLAVE_PRUEBA")
        entrar(conCodigo: false)
        // `TEST_RUNNER_SOLO_OAUTH=1`: solo el banco con OAuth (lo demás ya pasó).
        if ProcessInfo.processInfo.environment["SOLO_OAUTH"] == "1" {
            conectar(banco: "Platypus OAuth", nombre: "oauth")
            return
        }
        // `TEST_RUNNER_SOLO_BANCO=1`: un administrador SIN segundo factor toca
        // «Conectar banco»: la app le pide activarlo antes (obligatorio desde
        // la v17 de `banco`) y después sigue sola hasta Plaid.
        if ProcessInfo.processInfo.environment["SOLO_BANCO"] == "1" {
            conectar(banco: "First Platypus", nombre: "obligatorio")
            desconectar()
            return
        }
        activarSegundoFactor()
        guard !secreto.isEmpty else { XCTFail("no se leyó el secreto"); return }
        cerrarSesion()
        entrar(conCodigo: true)
        conectar(banco: "First Platypus", nombre: "platypus")
        desconectar()
        conectar(banco: "Platypus OAuth", nombre: "oauth")
    }

    // MARK: - Entrar y el segundo factor

    private func entrar(conCodigo: Bool) {
        // Una corrida anterior pudo dejar la sesión a medias, en la pantalla
        // del código y con un secreto que ya no se conoce: se sale.
        let otra = app.buttons["Usar otra cuenta"]
        if !conCodigo && otra.waitForExistence(timeout: 6) {
            foto("0-arranca-pidiendo-codigo")
            otra.tap()
        }
        let campo = app.textFields["Correo"]
        if campo.waitForExistence(timeout: 10) {
            campo.tap(); campo.typeText(correo)
            let c = app.secureTextFields["Contraseña"]
            c.tap(); c.typeText(clave)
            foto(conCodigo ? "3-acceso-otra-vez" : "0-acceso")
            app.buttons["Entrar"].tap()
        }
        if conCodigo {
            let titulo = app.staticTexts["Verificación en dos pasos"]
            XCTAssertTrue(titulo.waitForExistence(timeout: 20), "no pidió el código al entrar")
            foto("4-pide-codigo")
            // Un código malo primero: tiene que decirlo y no entrar.
            let campoCodigo = app.textFields.firstMatch
            campoCodigo.tap(); campoCodigo.typeText("000000")
            XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Código incorrecto'"))
                            .firstMatch.waitForExistence(timeout: 15), "no avisó del código malo")
            foto("5-codigo-malo")
            // El código primero (puede esperar a la ventana siguiente) y después
            // el campo, que tras el código malo tiene que seguir con el teclado.
            let bueno = Self.totp(secreto, siguiente: true)
            campoCodigo.typeText(bueno)
        }
        XCTAssertTrue(app.tabBars.buttons["Ajustes"].waitForExistence(timeout: 60), "no entró")
        foto(conCodigo ? "6-dentro-con-codigo" : "0-dentro", segundos: 3)
    }

    /// Recién entrada, la app ignora el primer toque en la barra mientras
    /// termina de cargar (se quedaba en Inicio): se insiste hasta que la
    /// pestaña queda elegida, y un toque más vuelve a la raíz de Ajustes.
    private func irAAjustes() {
        let tab = app.tabBars.buttons["Ajustes"]
        XCTAssertTrue(tab.waitForExistence(timeout: 20))
        for _ in 0..<6 where !tab.isSelected {
            tab.tap(); Thread.sleep(forTimeInterval: 1.5)
        }
        tab.tap()
        Thread.sleep(forTimeInterval: 1)
    }

    private func abrirCuenta() {
        irAAjustes()
        // La fila del perfil («Tu cuenta» / «Cuenta · correo»): se toca su texto,
        // que la celda de la lista no siempre sale como botón.
        let fila = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Cuenta ·'")).firstMatch
        XCTAssertTrue(fila.waitForExistence(timeout: 10), "no está la fila de la cuenta en Ajustes")
        fila.tap()
        XCTAssertTrue(app.navigationBars["Cuenta"].waitForExistence(timeout: 5), "no se abrió Cuenta")
    }

    private func activarSegundoFactor() {
        abrirCuenta()
        // De una corrida anterior puede seguir puesta, y su secreto ya no se
        // conoce: se quita (eso también se prueba) y se vuelve a activar.
        let quitar = app.buttons["Quitar"]
        if quitar.waitForExistence(timeout: 8) {
            foto("1a-ya-activada")
            let marco = quitar.frame
            quitar.tap()
            Thread.sleep(forTimeInterval: 1.5)
            foto("1a-confirmar-quitar", segundos: 0.3)
            let si = app.buttons.matching(NSPredicate(format: "label == 'Quitar'")).allElementsBoundByIndex
                .filter { $0.isHittable && $0.frame != marco }.last
            XCTAssertNotNil(si, "no salió la confirmación de quitar")
            si?.tap()
            XCTAssertTrue(app.buttons["Activar…"].waitForExistence(timeout: 20), "no se quitó")
            foto("1b-quitada")
        }
        let activar = app.buttons["Activar…"]
        var vueltas = 0
        while !activar.waitForExistence(timeout: 3) && vueltas < 4 { app.swipeUp(); vueltas += 1 }
        XCTAssertTrue(activar.exists, "no está «Activar…» en Cuenta › Seguridad")
        foto("1-cuenta-seguridad")
        activar.tap()
        // La clave, de cuatro en cuatro: el único texto que es todo base32.
        let clave = app.staticTexts.matching(NSPredicate(format: "label MATCHES '^[A-Z2-7]{4}( [A-Z2-7]{1,4})+$'")).firstMatch
        XCTAssertTrue(clave.waitForExistence(timeout: 20), "la hoja no enseñó la clave")
        secreto = clave.label.replacingOccurrences(of: " ", with: "")
        foto("2-hoja-alta")
        let campoCodigo = app.textFields.firstMatch
        campoCodigo.tap(); campoCodigo.typeText(Self.totp(secreto))
        XCTAssertTrue(app.buttons["Quitar"].waitForExistence(timeout: 20), "no quedó activada")
        foto("2b-activada")
    }

    private func cerrarSesion() {
        let cerrar = app.buttons["Cerrar sesión"]
        var vueltas = 0
        while !(cerrar.exists && cerrar.isHittable) && vueltas < 5 { app.swipeUp(); vueltas += 1 }
        let marco = cerrar.frame
        cerrar.tap()
        Thread.sleep(forTimeInterval: 1.5)
        // La confirmación también se llama «Cerrar sesión»: la que se toca es
        // la del globo, no la fila de la lista que queda debajo.
        let si = app.buttons.matching(NSPredicate(format: "label == 'Cerrar sesión'")).allElementsBoundByIndex
            .filter { $0.isHittable && $0.frame != marco }.last
        XCTAssertNotNil(si, "no salió la confirmación de cerrar sesión")
        foto("2c-confirmar-cierre", segundos: 0.5)
        si?.tap()
    }

    // MARK: - El banco

    private func abrirAjustesBanco() {
        irAAjustes()
        var banco = boton("Banco")
        var vueltas = 0
        while !banco.waitForExistence(timeout: 2) && vueltas < 4 { app.swipeUp(); vueltas += 1; banco = boton("Banco") }
        XCTAssertTrue(banco.exists, "no está Banco en Ajustes")
        banco.tap()
    }

    private func conectar(banco: String, nombre: String) {
        abrirAjustesBanco()
        let conectar = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Conectar'")).firstMatch
        // De una corrida anterior puede seguir conectado: primero se suelta.
        if !conectar.waitForExistence(timeout: 8) {
            if app.navigationBars["Asignar cuentas"].exists { app.buttons["Listo"].tap() }
            if app.buttons["Desconectar banco"].exists { desconectar() }
        }
        XCTAssertTrue(conectar.waitForExistence(timeout: 10), "no está «Conectar banco»")
        foto("\(nombre)-0-sin-banco")
        conectar.tap()
        // Sin segundo factor, la app abre antes la hoja para activarlo.
        let hoja = app.staticTexts["Activar la verificación en dos pasos"]
        if hoja.waitForExistence(timeout: 8) {
            XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Para conectar el banco'"))
                            .firstMatch.exists, "la hoja no dice por qué se pide")
            let clave = app.staticTexts.matching(NSPredicate(format: "label MATCHES '^[A-Z2-7]{4}( [A-Z2-7]{1,4})+$'")).firstMatch
            XCTAssertTrue(clave.waitForExistence(timeout: 20), "la hoja no enseñó la clave")
            secreto = clave.label.replacingOccurrences(of: " ", with: "")
            foto("\(nombre)-pide-segundo-factor", segundos: 0.5)
            app.textFields.firstMatch.tap(); app.textFields.firstMatch.typeText(Self.totp(secreto))
        }
        let web = app.webViews.firstMatch
        XCTAssertTrue(web.waitForExistence(timeout: 40), "no se abrió la ventana de Plaid")
        var terminado = false
        for vuelta in 1...25 {
            Thread.sleep(forTimeInterval: 3)
            if !app.webViews.firstMatch.exists && !hayOAuthFuera() { terminado = true; break }
            let paso = pasoDePlaid(banco: banco)
            print("PLAID \(nombre) \(vuelta): \(paso)")
            foto("\(nombre)-\(vuelta)-\(paso)", segundos: 0.5)
            if paso == "nada" { print("ARBOL:\n\(app.debugDescription)") }
        }
        XCTAssertTrue(terminado, "la ventana de Plaid no terminó (\(nombre))")
        let hecho = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Desconectar'")).firstMatch
        XCTAssertTrue(hecho.waitForExistence(timeout: 40), "no aparece la conexión (\(nombre))")
        // Recién conectado se abre «Asignar cuentas» encima (es lo esperado, y
        // tapaba «Desconectar banco»): se mira y se cierra con «Listo».
        if app.navigationBars["Asignar cuentas"].waitForExistence(timeout: 10) {
            foto("\(nombre)-asignar-cuentas", segundos: 1)
            app.buttons["Listo"].tap()
        }
        foto("\(nombre)-conectado", segundos: 6)
    }

    private func desconectar() {
        let d = app.buttons["Desconectar banco"]
        var vueltas = 0
        while !(d.exists && d.isHittable) && vueltas < 5 { app.swipeUp(); vueltas += 1 }
        d.tap()
        let si = app.buttons["Desconectar"]
        XCTAssertTrue(si.waitForExistence(timeout: 5), "no salió la confirmación")
        si.tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Conectar'")).firstMatch
                        .waitForExistence(timeout: 30), "no volvió a «Conectar»")
        foto("platypus-desconectado")
    }

    /// El OAuth de sandbox sale en una hoja del sistema (Safari) o en otra
    /// ventana web: mientras esté, la ventana de Plaid no ha terminado.
    private func hayOAuthFuera() -> Bool {
        let safari = XCUIApplication(bundleIdentifier: "com.apple.SafariViewService")
        return safari.state == .runningForeground
    }

    private func pasoDePlaid(banco: String) -> String {
        // El aviso del sistema «Tamio quiere usar plaid.com para iniciar sesión».
        let trampolin = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let seguirSistema = trampolin.buttons["Continuar"].exists ? trampolin.buttons["Continuar"] : trampolin.buttons["Continue"]
        if seguirSistema.exists { seguirSistema.tap(); return "permiso-sistema" }
        // La página OAuth de sandbox, si se abrió en la hoja de Safari.
        let safari = XCUIApplication(bundleIdentifier: "com.apple.SafariViewService")
        if safari.state == .runningForeground {
            // «Hide OAuth warnings» sale si a la integración le falta algo:
            // que salga ya es un fallo, y se deja anotado.
            if safari.buttons["Hide OAuth warnings"].exists { print("OAUTH-AVISO: Plaid avisa de problemas en la integración") }
            // El consentimiento del banco: con «Continue» apagado falta elegir
            // alguna cuenta. Se toca la fila de «Plaid Checking», como haría
            // una persona (tocar los 14 interruptores uno tras otro no los
            // dejaba marcados). Los datos extra (titulares, número de
            // cuenta) se dejan sin marcar: Tamio no los pide.
            let seguirConsentimiento = safari.buttons["Continue"]
            if seguirConsentimiento.exists && !seguirConsentimiento.isEnabled {
                let fila = safari.staticTexts["Plaid Checking"]
                if fila.exists { fila.tap(); return "oauth-marca-cheques" }
                print("ARBOL-SAFARI:\n\(safari.debugDescription)")
                return "oauth-sin-fila"
            }
            // La confirmación: aceptar los términos antes de «Connect account
            // information», que hasta entonces está apagado.
            let conectarInfo = safari.buttons["Connect account information"]
            let terminos = safari.staticTexts["I have read and accept the Terms and Conditions"]
            if conectarInfo.exists && !conectarInfo.isEnabled && terminos.exists {
                terminos.tap(); return "oauth-acepta-terminos"
            }
            for t in ["Sign in", "Get code", "Submit", "Continue", "Connect account information",
                      "Authorize", "Allow", "Approve", "Confirm"] {
                let b = safari.buttons.matching(NSPredicate(format: "label ==[c] %@", t)).firstMatch
                // El consentimiento es una página larga: «Continue» queda
                // abajo, fuera de la pantalla, y hay que bajar hasta él.
                var bajadas = 0
                while b.exists && b.isEnabled && !b.isHittable && bajadas < 8 { safari.swipeUp(); bajadas += 1 }
                if b.exists && b.isHittable { b.tap(); return "oauth-\(t)" }
            }
            print("ARBOL-SAFARI:\n\(safari.debugDescription)")
            return "oauth-nada"
        }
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
        if let usuario = campo(["Username", "usuario"]), let clave = campo(["Password", "contraseña"]) {
            if (usuario.value as? String ?? "").contains("user_good") {
                if let enviar = btn(["Submit", "Enviar"]) { enviar.tap() }
                return "credenciales-esperando"
            }
            usuario.tap(); usuario.typeText("user_good")
            clave.tap(); clave.typeText("pass_good\n")
            return "credenciales"
        }
        let elegido = web.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", banco)).firstMatch
        if elegido.exists && elegido.isHittable { elegido.tap(); return "banco" }
        if let buscar = campo(["Search", "Buscar"]) {
            if (buscar.value as? String ?? "").localizedCaseInsensitiveContains(banco) { return "buscando" }
            buscar.tap(); buscar.typeText(banco)
            return "buscar"
        }
        // «Guardar la cuenta en Plaid» (Plaid Passport): no se guarda.
        if let sin = btn(["Terminar sin guardar", "Finish without saving", "Continuar sin guardar",
                          "Continue without saving"]) {
            sin.tap(); return "sin-guardar"
        }
        if let sin = btn(["Continue without phone number", "Continuar sin número de teléfono",
                          "Continue as guest", "Continuar como invitado", "Not now", "Ahora no"]) {
            sin.tap(); return "sin-telefono"
        }
        if let seguir = btn(["Continue", "Continuar", "Continue to login", "Continuar para iniciar sesión",
                             "Continúe para iniciar sesión",
                             "Submit", "Enviar", "Done", "Listo", "Terminar", "Allow", "Permitir",
                             "Connect account information", "Conectar"]) {
            let etiqueta = seguir.label
            seguir.tap(); return "continuar-\(etiqueta.prefix(20))"
        }
        return "nada"
    }

    // MARK: - TOTP (RFC 6238, SHA-1, 30 s, 6 cifras)

    /// Con `siguiente`, espera a la ventana de 30 s siguiente: un código que
    /// ya se canjeó no vale otra vez en la misma ventana.
    static func totp(_ secreto: String, siguiente: Bool = false) -> String {
        if siguiente {
            let resto = 30 - Int(Date().timeIntervalSince1970) % 30
            Thread.sleep(forTimeInterval: Double(resto) + 1)
        }
        let clave = SymmetricKey(data: base32(secreto))
        var contador = UInt64(Date().timeIntervalSince1970 / 30).bigEndian
        let mensaje = Data(bytes: &contador, count: 8)
        let h = Array(HMAC<Insecure.SHA1>.authenticationCode(for: mensaje, using: clave))
        let o = Int(h[h.count - 1] & 0x0f)
        let n = (UInt32(h[o] & 0x7f) << 24) | (UInt32(h[o + 1]) << 16) | (UInt32(h[o + 2]) << 8) | UInt32(h[o + 3])
        return String(format: "%06d", n % 1_000_000)
    }

    static func base32(_ s: String) -> Data {
        let alfabeto = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567")
        var bits = 0, valor = 0
        var salida = Data()
        for c in s.uppercased() where c != "=" {
            guard let i = alfabeto.firstIndex(of: c) else { continue }
            valor = (valor << 5) | i
            bits += 5
            if bits >= 8 {
                salida.append(UInt8((valor >> (bits - 8)) & 0xff))
                bits -= 8
            }
        }
        return salida
    }
}
