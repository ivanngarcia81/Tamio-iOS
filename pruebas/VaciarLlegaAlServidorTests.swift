import XCTest
import GRDB
import Supabase
@testable import Tamio

/// **Vaciar un campo también llega al servidor · 22-oct.**
///
/// El `Encodable` sintetizado omite los opcionales en `nil`, y un `UPDATE` sin
/// la clave deja la columna como estaba: «Quitar la firma» del corte no
/// llegaba nunca, y lo mismo cualquier campo que se vaciara. `NuloExplicito`
/// los manda como `null`. Aquí se prueba con un gasto: se sube con el concepto
/// y a quién se pagó, se vacían los dos y se mira el servidor.
///
/// De paso, que el folio NO se borra: `actualizar` reusa la carga de `crear`
/// con `folio_seq` en `nil`, y ese campo se sigue omitiendo a propósito.
final class VaciarLlegaAlServidorTests: XCTestCase {

    private struct FilaRemota: Decodable {
        let concepto: String?
        let beneficiario: String?
        let folioSeq: Int?
        enum CodingKeys: String, CodingKey {
            case concepto, beneficiario
            case folioSeq = "folio_seq"
        }
    }

    private func remota(_ uid: String) async throws -> FilaRemota? {
        let filas: [FilaRemota] = try await supabase.from("transactions")
            .select("concepto,beneficiario,folio_seq").eq("uid", value: uid)
            .execute().value
        return filas.first
    }

    func testVaciarUnCampoLlegaAlServidor() async throws {
        XCTAssertFalse(ModoRevision.sinLogin,
                       "con el modo revisión encendido no se toca Supabase")

        let movimientos = OfflineMovimientosRepository()
        let motor = MotorSincronizacion.compartido

        let id = UUID().uuidString
        let marca = "QANULO\(Int(Date().timeIntervalSince1970) % 1_000_000)"
        let m = Movimiento(
            id: id, tipo: .gasto, categoria: "Limpieza",
            persona: "Prueba de aparato", folio: marca, metodo: "Efectivo",
            monto: 1_23, hora: "10:00", fecha: Date(),
            registradoPor: "prueba-aparato", miembro: nil,
            categoriaCompleta: "Limpieza",
            nota: marca, sinDepositar: false,
            comprobante: nil, auditoria: [],
            pagadoA: "Proveedor de prueba", estadoRevision: .pendiente,
            incluidoEnCorte: false, darConstanciaAnual: false,
            repiteMensual: false)
        try await movimientos.crear(m)
        print("QA-NULO-UID:\(id)")

        await motor.sincronizar()
        let trasCrear = try await remota(id)
        print("QA-NULO-TRAS-CREAR:\(String(describing: trasCrear))")
        XCTAssertEqual(trasCrear?.concepto, marca, "el gasto no subió con su concepto")
        XCTAssertEqual(trasCrear?.beneficiario, "Proveedor de prueba")
        let folio = trasCrear?.folioSeq
        XCTAssertNotNil(folio, "el gasto subió sin folio")

        // Se vacían los dos, sobre la fila que dejó la bajada (con su folio
        // definitivo), que es lo que tendría delante la pantalla.
        guard var vaciado = try await movimientos.porId(id) else {
            return XCTFail("el gasto no está en la base del aparato")
        }
        vaciado.nota = nil
        vaciado.pagadoA = nil
        try await movimientos.actualizar(vaciado)
        await motor.sincronizar()

        let trasVaciar = try await remota(id)
        print("QA-NULO-TRAS-VACIAR:\(String(describing: trasVaciar))")
        XCTAssertNil(trasVaciar?.concepto, "vaciar el concepto NO llegó al servidor")
        XCTAssertNil(trasVaciar?.beneficiario, "vaciar a quién se pagó NO llegó al servidor")
        XCTAssertEqual(trasVaciar?.folioSeq, folio, "actualizar borró o cambió el folio")
    }

    /// Da de baja lo que siembra, como `ActualizarLlegaAlServidorTests`.
    override func tearDown() async throws {
        let movimientos = OfflineMovimientosRepository()
        let ids = (try? await BaseLocal.compartida.cola.read { db in
            try String.fetchAll(db, sql: """
                select id from movimiento
                where registradoPor = 'prueba-aparato' and borrado = 0
                """)
        }) ?? []
        for id in ids { try? await movimientos.eliminar(id: id) }
        if !ids.isEmpty {
            print("QA-LIMPIEZA: dadas de baja \(ids.count) filas de prueba")
            await MotorSincronizacion.compartido.sincronizar()
        }
    }
}
