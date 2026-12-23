import XCTest
import GRDB
@testable import Tamio

/// **El cheque va en su depósito, y el corte sabe cuál es · 23-dic.**
///
/// Dos fallos publicados: un cheque depositado en su corte contaba dos veces en
/// «Según Tamio», y el corte perdía el enlace con su depósito al sincronizar
/// porque `deposito_uid` no se subía. Las cifras son las mismas que las de
/// `supabase/pruebas/cheque_en_su_deposito.sql`: las dos cuentas tienen que dar
/// lo mismo.
///
/// Corre contra la base del contenedor, sin sesión: nada sube.
@MainActor
final class ChequeEnSuDepositoTests: XCTestCase {

    private let depositos = OfflineDepositosRepository()
    private let hoy = Fechas.diaDeCalendario("2031-02-15")!

    override func setUp() async throws {
        try await super.setUp()
        try BaseLocal.compartida.limpiar()
        try await BaseLocal.compartida.cola.write { db in
            try BancoConexionFila(id: "con", institucion: "Banco", estado: "activa", error: nil,
                                  conectadaPor: "", sincronizadaEn: nil, historial: "completo",
                                  historiaDesde: "2031-01-01", creadaEn: nil, actualizadoEn: nil).insert(db)
            try BancoCuentaFila(id: "chk", conexionId: "con", nombre: "Checking", mascara: "1234",
                                tipo: "depository", subtipo: "checking", saldoActual: 100_000,
                                saldoDisponible: nil, saldoLimite: nil, saldoEn: nil,
                                cuentaTamio: nil, actualizadoEn: nil).insert(db)
        }
    }

    override func tearDown() async throws { try BaseLocal.compartida.limpiar() }

    private func ingreso(_ id: String, _ monto: Centavos, _ metodo: String, _ dia: String) async throws {
        try await OfflineMovimientosRepository().crear(
            Movimiento(id: id, tipo: .ingreso, categoria: "Diezmo", persona: nil, folio: "", metodo: metodo,
                       monto: monto, hora: "11:00", fecha: Fechas.diaDeCalendario(dia)!,
                       registradoPor: "Tesorero", miembro: nil, categoriaCompleta: "Diezmo", nota: nil,
                       sinDepositar: true, comprobante: nil, auditoria: []))
    }

    private func corte(_ id: String, con movimientos: [String]) async throws {
        try await BaseLocal.compartida.cola.write { db in
            var fila = CorteFila(id: id)
            fila.fecha = "2031-01-04"
            try fila.insert(db)
        }
        try await depositos.agregarAlCorte(corteId: id, movimientoIds: movimientos)
    }

    /// $500 en efectivo y $500 en cheque, en un corte depositado que el banco ya vio.
    private func depositadosJuntos() async throws {
        try await ingreso("ef", 50_000, "Cash", "2031-01-04")
        try await ingreso("chq", 50_000, "Check 881", "2031-01-04")
        try await corte("c1", con: ["ef", "chq"])
        try await depositos.registrarDeposito(
            corteId: "c1", DepositoBancario(id: "d1", fecha: "2031-01-05", periodo: "2031-01", monto: 100_000,
                                            cuenta: "Principal", referencia: ""))
        try await BaseLocal.compartida.cola.write { db in
            try BancoLineaFila(id: "l1", cuentaId: "chk", fecha: "2031-01-06", monto: 100_000, nombre: "DEPOSIT",
                               comercio: "", pendiente: false, emparejadoTipo: "deposito", emparejadoId: "d1",
                               emparejadoPor: "auto", emparejadoEn: nil, comisionId: nil, ignorado: false,
                               actualizadoEn: nil).insert(db)
        }
    }

    private func cuenta() throws -> BancoRepository.Conciliacion {
        try XCTUnwrap(BancoRepository.conciliaciones().first)
    }
    private var sinLlegar: [String] {
        BancoRepository.sinLlegar(BancoRepository.Filtro(), hoy: hoy).map(\.id).sorted()
    }

    // MARK: - 1 · El cheque

    func testDepositadosJuntosElChequeNoSeCuentaOtraVez() async throws {
        try await depositadosJuntos()
        XCTAssertEqual(try cuenta().segunTamio, 100_000)
        XCTAssertEqual(try cuenta().diferencia, 0)
        XCTAssertEqual(sinLlegar, [])
    }

    func testUnChequeEnUnCorteSinDepositarEstaEnLaMano() async throws {
        try await depositadosJuntos()
        try await ingreso("abi", 30_000, "Check", "2031-01-11")
        try await corte("c2", con: ["abi"])
        XCTAssertEqual(try cuenta().segunTamio, 100_000)
        XCTAssertEqual(sinLlegar, [])
    }

    func testUnChequeSinCorteSiEsperaAlBanco() async throws {
        try await depositadosJuntos()
        try await ingreso("tel", 12_345, "Check", "2031-01-20")
        XCTAssertEqual(try cuenta().segunTamio, 112_345)
        XCTAssertEqual(sinLlegar, ["tel"])
    }

    func testElDepositoQueNoLlegaSigueSaliendo() async throws {
        try await depositadosJuntos()
        try await BaseLocal.compartida.cola.write { db in try db.execute(sql: "delete from bancoLinea") }
        XCTAssertEqual(sinLlegar, ["d1"], "sale el depósito, y una sola vez")
        XCTAssertEqual(try cuenta().segunTamio, 200_000)
    }

    // MARK: - 2 · El enlace con el depósito

    private func subida(_ fila: CorteFila) throws -> [String: Any] {
        let datos = try JSONEncoder().encode(MotorSincronizacion.CorteRemoto(fila, churchId: "iglesia"))
        return try XCTUnwrap(JSONSerialization.jsonObject(with: datos) as? [String: Any])
    }
    private func bajada(_ json: String) throws -> MotorSincronizacion.CorteRemotoLeido {
        try JSONDecoder().decode(MotorSincronizacion.CorteRemotoLeido.self, from: Data(json.utf8))
    }
    private func corteGuardado() async throws -> CorteFila {
        let f = try await BaseLocal.compartida.cola.read { db in try CorteFila.fetchOne(db, key: "c1") }
        return try XCTUnwrap(f)
    }

    func testElCorteDepositadoSubeSuDeposito() async throws {
        try await depositadosJuntos()
        let json = try subida(try await corteGuardado())
        XCTAssertEqual(json["deposito_uid"] as? String, "d1")
        XCTAssertEqual(json["estado"] as? String, "depositado")
        XCTAssertEqual(json["church_id"] as? String, "iglesia")
    }

    /// Un aparato que ya perdió el enlace no puede borrar el que subió otro.
    func testSinDepositoLaClaveNoViajaPeroLaFirmaVaciaSi() throws {
        let json = try subida(CorteFila(id: "x"))
        XCTAssertNil(json["deposito_uid"])
        XCTAssertFalse(json.keys.contains("deposito_uid"))
        XCTAssertTrue(json["segunda_firma"] is NSNull, "vaciar la firma tiene que seguir llegando")
    }

    func testUnNuloDelServidorNoBorraElEnlaceDeUnCorteDepositado() async throws {
        try await depositadosJuntos()
        let previo = try await corteGuardado()
        let baja = try bajada(#"{"uid":"c1","estado":"depositado","fecha":"2031-01-05","deposito_uid":null}"#)
        XCTAssertEqual(MotorSincronizacion.corteLocal(baja, previo: previo).depositoId, "d1")
    }

    func testElDelServidorMandaYUnCorteReabiertoLoSuelta() async throws {
        try await depositadosJuntos()
        let previo = try await corteGuardado()
        let otro = try bajada(#"{"uid":"c1","estado":"depositado","deposito_uid":"d9"}"#)
        XCTAssertEqual(MotorSincronizacion.corteLocal(otro, previo: previo).depositoId, "d9")
        XCTAssertEqual(MotorSincronizacion.corteLocal(otro, previo: nil).depositoId, "d9")
        let abierto = try bajada(#"{"uid":"c1","estado":"abierto","deposito_uid":null}"#)
        XCTAssertNil(MotorSincronizacion.corteLocal(abierto, previo: previo).depositoId)
    }
}
