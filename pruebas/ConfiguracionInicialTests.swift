import XCTest
@testable import Tamio

/// **Cuándo se pide la configuración inicial de la iglesia.**
///
/// La condición peligrosa no es la del nombre: es la de la sincronización. Sin
/// ella, el primer arranque de un aparato ve la base local en blanco y le pide
/// al segundo miembro de una iglesia con tres años de datos que la configure
/// otra vez — pisándole el nombre al guardar.
final class ConfiguracionInicialTests: XCTestCase {

    private let yaBajo = Date()

    func testIglesiaReciennCreadaYaBajada() {
        XCTAssertTrue(ConfiguracionInicialView.haceFalta(nombre: "", ultimaSincronizacion: yaBajo))
    }

    /// **El caso que de verdad ocurre, y que esta prueba no cubría.**
    ///
    /// El disparador de registro NO deja el nombre vacío: crea la iglesia
    /// llamándola "Mi Iglesia". Comprobar solo el vacío hacía que esta
    /// pantalla no se enseñara nunca. Se descubrió mirando la cuenta de una
    /// persona real el 8-sep-2026.
    func testUnaIglesiaReciennRegistradaSeLlamaMiIglesia() {
        XCTAssertTrue(ConfiguracionInicialView.haceFalta(nombre: "Mi Iglesia",
                                                         ultimaSincronizacion: yaBajo),
                      "### al recién registrado no se le pide configurar su iglesia")
        // Como el literal viene del servidor, se acepta con otro espaciado o
        // capitalización antes que dejar a alguien sin la pantalla.
        XCTAssertTrue(ConfiguracionInicialView.haceFalta(nombre: "  mi iglesia ",
                                                         ultimaSincronizacion: yaBajo))
    }

    /// Y la bandera del aparato, que es lo que impide preguntárselo cada vez a
    /// una iglesia que se llame así de verdad.
    func testSiYaSeConfiguroNoSeVuelveAPreguntar() {
        XCTAssertFalse(ConfiguracionInicialView.haceFalta(nombre: "Mi Iglesia",
                                                          ultimaSincronizacion: yaBajo,
                                                          yaConfigurado: true),
                       "### se le pediría configurar en cada arranque")
    }

    func testIglesiaConNombreNoSePregunta() {
        XCTAssertFalse(ConfiguracionInicialView.haceFalta(nombre: "Iglesia Nueva Vida",
                                                          ultimaSincronizacion: yaBajo))
    }

    /// El caso que este repo ya se comió una vez con Inicio en ceros: la
    /// pantalla dibujada antes de que termine la bajada.
    func testSinHaberBajadoNuncaNoSePregunta() {
        XCTAssertFalse(ConfiguracionInicialView.haceFalta(nombre: "", ultimaSincronizacion: nil),
                       "### le pediría configurar la iglesia a alguien que aún no ha bajado nada")
    }

    /// Y tampoco se pregunta si el servidor sí trajo el nombre pero la bajada
    /// no ha terminado: las dos condiciones, no una.
    func testNiConNombreNiBajada() {
        XCTAssertFalse(ConfiguracionInicialView.haceFalta(nombre: "Iglesia Nueva Vida",
                                                          ultimaSincronizacion: nil))
    }

    /// Un nombre de espacios en blanco es un nombre vacío. Pasó con los cargos:
    /// lo que parece puesto y no lo está es lo que se cuela.
    func testUnNombreDeEspaciosEsVacio() {
        XCTAssertTrue(ConfiguracionInicialView.haceFalta(nombre: "   \n ", ultimaSincronizacion: yaBajo))
    }
}

/// Lo que decide el registro desde la app (23-dic).
final class AltaTests: XCTestCase {

    private func iglesia(_ estado: String, vence: String = "", origen: String = "") -> ConfiguracionIglesia {
        var c = ConfiguracionIglesia()
        c.subEstado = estado; c.subVence = vence; c.subOrigen = origen
        return c
    }

    /// Solo la que nació en la app es «nunca suscrita»: a quien pagó y venció,
    /// o tuvo cortesía, le toca la franja roja y el solo lectura de siempre.
    func testNuncaSuscritaSoloLaRecienCreada() {
        XCTAssertTrue(iglesia("vencida").nuncaSuscrita)
        XCTAssertEqual(iglesia("vencida").vigencia(), .soloLectura)
        XCTAssertFalse(iglesia("vencida", vence: "2026-10-01", origen: "apple").nuncaSuscrita)
        XCTAssertFalse(iglesia("vencida", origen: "web").nuncaSuscrita)
        XCTAssertFalse(iglesia("vencida", vence: "2026-10-01").nuncaSuscrita)
        XCTAssertFalse(iglesia("activa").nuncaSuscrita)
        XCTAssertFalse(iglesia("cortesia").nuncaSuscrita)
    }

    /// En solo lectura, los datos de la iglesia se guardan únicamente mientras
    /// nunca se haya suscrito.
    func testLosDatosDeLaIglesiaSeGuardanAntesDeSuscribirse() {
        defer { SoloLectura.fijar(iglesia("activa")) }
        SoloLectura.fijar(iglesia("vencida"))
        XCTAssertTrue(SoloLectura.activo)
        XCTAssertTrue(SoloLectura.dejaGuardarLaIglesia)
        SoloLectura.fijar(iglesia("vencida", vence: "2026-10-01", origen: "apple"))
        XCTAssertTrue(SoloLectura.activo)
        XCTAssertFalse(SoloLectura.dejaGuardarLaIglesia)
    }

    @MainActor
    func testContinuarPideTodo() {
        let r = RegistroTamio(sesion: SesionSupabase())
        r.nombre = "Ana"; r.iglesia = "Nueva Vida"; r.contrasena = "Nueva24!x"
        for malo in ["", "ana", "ana@", "ana@iglesia", "ana @iglesia.org", "ana@iglesia."] {
            r.correo = malo
            XCTAssertFalse(r.datosValidos, malo)
        }
        r.correo = " ana@iglesia.org "
        XCTAssertTrue(r.datosValidos)
        r.contrasena = "Nueva24x"
        XCTAssertFalse(r.datosValidos, "sin símbolo")
        r.contrasena = "Nueva24!x"; r.iglesia = "   "
        XCTAssertFalse(r.datosValidos)
    }

    /// Pegado con espacios o con texto alrededor: se queda con las seis cifras.
    @MainActor
    func testElCodigoSeQuedaConLasCifras() {
        let r = RegistroTamio(sesion: SesionSupabase())
        r.escribir("12 a3-4")
        XCTAssertEqual(r.codigo, "1234")
    }
}
