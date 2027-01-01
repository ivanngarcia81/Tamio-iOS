import XCTest
import GRDB
@testable import Tamio

/// **La ficha de una iglesia no se guarda nunca en otra.**
///
/// El 23-sep la iglesia del revisor de Apple amaneció con el nombre, la
/// ciudad, la moneda y los cargos de la iglesia de prueba. La ficha vive en
/// memoria (`ConfiguracionIglesiaViewModel.compartido`), `cargar()` no vuelve
/// a leer, y `guardar` escribe bajo `churchIdActivo`: cerrar sesión y entrar
/// con otra cuenta sin cerrar la app subía la ficha vieja a la iglesia nueva.
@MainActor
final class FichaDeOtraIglesiaTests: XCTestCase {

    private let otra = "prueba-ficha-de-otra-iglesia"
    private var original = ""

    override func setUp() async throws {
        original = churchIdActivo
    }

    override func tearDown() async throws {
        churchIdActivo = original
        // Si la prueba fallara, que no quede nada escrito para la iglesia
        // inventada: ni la fila ni la subida pendiente.
        try await BaseLocal.compartida.cola.write { [otra] db in
            try db.execute(sql: "delete from iglesia where id = ?", arguments: [otra])
            try db.execute(sql: "delete from outbox where entidad = 'iglesia' and registroId = ?",
                           arguments: [otra])
        }
        ConfiguracionIglesiaViewModel.compartido.olvidar()
        await ConfiguracionIglesiaViewModel.compartido.cargar()
    }

    private func escritoPara(_ id: String) async throws -> Bool {
        try await BaseLocal.compartida.cola.read { db in
            let fila = try Int.fetchOne(db, sql: "select count(*) from iglesia where id = ?",
                                        arguments: [id]) ?? 0
            let cola = try Int.fetchOne(db, sql: "select count(*) from outbox where entidad = 'iglesia' and registroId = ?",
                                        arguments: [id]) ?? 0
            return fila + cola > 0
        }
    }

    func testGuardarTrasCambiarDeIglesiaNoEscribeEnLaNueva() async throws {
        let vm = ConfiguracionIglesiaViewModel.compartido
        await vm.recargar()                 // la ficha es de `original`
        churchIdActivo = otra               // entra otra cuenta sin cerrar la app
        await vm.guardarYa()                // p. ej., al salir de Ajustes
        let escrito = try await escritoPara(otra)
        XCTAssertFalse(escrito, "### la ficha de una iglesia se guardó en otra")
    }

    func testEditarTrasCambiarDeIglesiaTampocoEscribe() async throws {
        let vm = ConfiguracionIglesiaViewModel.compartido
        await vm.recargar()
        churchIdActivo = otra
        vm.config.ciudad = vm.config.ciudad + " (editada)"   // programa el guardado
        try await Task.sleep(nanoseconds: 1_300_000_000)      // más que los 800 ms
        let escrito = try await escritoPara(otra)
        XCTAssertFalse(escrito, "### una edición se guardó en la iglesia equivocada")
    }

    /// Y lo que sí tiene que seguir funcionando: en su propia iglesia, guarda.
    func testEnSuPropiaIglesiaSiGuarda() async throws {
        let vm = ConfiguracionIglesiaViewModel.compartido
        try await bajaLaFicha(nombre: "Iglesia bajada")
        vm.olvidar()
        churchIdActivo = otra
        await vm.recargar()
        vm.config.ciudad = "Saltillo"
        await vm.guardarYa()
        let (nombre, ciudad, cola) = try await comoQuedo()
        XCTAssertEqual(nombre, "Iglesia bajada")
        XCTAssertEqual(ciudad, "Saltillo", "### una ficha leída de su iglesia ya no se guarda")
        XCTAssertEqual(cola, 1)
    }

    /// **Recién entrado, la ficha aún no ha bajado.** Salir de Ajustes en ese
    /// momento guardaba la de fábrica y la subía entera: el 1-ene-2027 dejó en
    /// blanco la ficha de la Iglesia de prueba en el servidor.
    func testSinFichaBajadaNoSeGuardaLaDeFabrica() async throws {
        let vm = ConfiguracionIglesiaViewModel.compartido
        vm.olvidar()
        churchIdActivo = otra
        await vm.cargar()
        await vm.guardarYa()                // salir de Ajustes
        let escrito = try await escritoPara(otra)
        XCTAssertFalse(escrito, "### se guardó una ficha en blanco que nadie leyó")
    }

    /// Y si baja mientras la pantalla sigue con la de fábrica, tampoco la pisa;
    /// al releer, se ve.
    func testLaFichaQueBajaDespuesNoLaPisaLaDeFabrica() async throws {
        let vm = ConfiguracionIglesiaViewModel.compartido
        vm.olvidar()
        churchIdActivo = otra
        await vm.cargar()
        try await bajaLaFicha(nombre: "Iglesia bajada")
        await vm.guardarYa()
        let (nombre, _, cola) = try await comoQuedo()
        XCTAssertEqual(nombre, "Iglesia bajada")
        XCTAssertEqual(cola, 0)
        await vm.cargar()
        XCTAssertEqual(vm.config.nombre, "Iglesia bajada")
    }

    /// Salir de Ajustes sin tocar nada no encola una subida.
    func testSalirSinTocarNadaNoEncola() async throws {
        let vm = ConfiguracionIglesiaViewModel.compartido
        try await bajaLaFicha(nombre: "Iglesia bajada")
        vm.olvidar()
        churchIdActivo = otra
        await vm.recargar()
        await vm.guardarYa()
        let (_, _, cola) = try await comoQuedo()
        XCTAssertEqual(cola, 0)
    }

    private func bajaLaFicha(nombre: String) async throws {
        var c = ConfiguracionIglesia()
        c.nombre = nombre
        let fila = IglesiaFila(id: otra, c, base: CamposIglesia.escribir(CamposIglesia.de(c)))
        try await BaseLocal.compartida.cola.write { db in try fila.save(db) }
    }

    private func comoQuedo() async throws -> (String?, String?, Int) {
        try await BaseLocal.compartida.cola.read { [otra] db in
            let f = try IglesiaFila.fetchOne(db, key: otra)
            let n = try Int.fetchOne(db, sql: "select count(*) from outbox where entidad = 'iglesia' and registroId = ?",
                                     arguments: [otra]) ?? 0
            return (f?.nombre, f?.ciudad, n)
        }
    }
}
