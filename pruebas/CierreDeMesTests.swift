import XCTest
@testable import Tamio

/// **El cierre de mes, sin pantalla**: que se lee lo que manda `cierre_ver`,
/// que los pasos salen de lo que FALTA, y las búsquedas de C5. Las cuentas del
/// cierre no se prueban aquí: son del servidor (`supabase/pruebas/cierre_de_mes.sql`).
@MainActor
final class CierreDeMesTests: XCTestCase {

    private func modelo(_ caso: String) async -> (CierreViewModel, String) {
        let vm = CierreViewModel(repo: MockCierreRepository(caso))
        await vm.cargar()
        return (vm, vm.vigente("2026-10")!.uid)
    }

    /// Las claves tal cual las escribe la migración, con nulos incluidos.
    func testLeeLoQueMandaElServidor() throws {
        let json = """
        {"periodo":"2026-10","version":1,"cuentas":[{"cuenta":"c1","nombre":"Cheques","mascara":"4821",
        "institucion":"First Valley","tipo":"depository","sin_conciliar":false,"encadenada":false,
        "desde":"2026-10-01","hasta":"2026-10-31","saldo_inicial":null,"entradas":100,"salidas":-50,
        "saldo_final":null,"diferencia":null,"sin_apuntar":2,"sin_apuntar_total":-5,
        "anotadas":[{"linea":"l","dia":"2026-10-02","tipo":"deposito","uid":"d","quien":"","en_tamio":50000,"en_banco":49700,"diferencia":300}],
        "anotadas_total":300,"sin_historia":false,"trayendo":true,"pide_login":false,
        "partidas":[{"tipo":"movimiento","uid":"m","clase":"gasto","dia":"2026-07-22","monto":-35000,"quien":"Ortiz",
        "folio":"604","metodo":"Cheque","visto":null,"dias":101}],"saldo_libros":null,"lineas":{"l":100}}],
        "caja":{"esperado":null,"desde_entonces":0,"contado":null,"contado_dia":null,"al_terminar":null,"diferencia":null},
        "libros":{"inicio":1,"ingresos":2,"gastos":-1,"fin":2},"fondos":[{"fondo":null,"nombre":"","restringido":false,"saldo":2}],
        "cuentas_fuera":0,"total":2,"sin_explicar":0,"sin_explicar_anterior":0,"sin_banco":false,
        "faltan":[{"falta":"efectivo"},{"falta":"diferencia","cuenta":"c1","monto":-4500}],
        "avisos":[{"aviso":"partida_vieja","cuantos":1}],"huella":"abc"}
        """
        let r = try JSONDecoder().decode(ResumenCierre.self, from: Data(json.utf8))
        XCTAssertTrue(r.cuentas[0].trayendo)
        XCTAssertEqual(r.cuentas[0].anotadas[0].enBanco, 497_00)
        XCTAssertFalse(r.cuentas[0].conciliada)
        XCTAssertNil(r.caja.debeHaberHoy)
        XCTAssertEqual(r.aviso("partida_vieja"), 1)
    }

    /// La fila de `cierres` que devuelve PostgREST, reabierta y con su foto nula.
    func testLeeLaFila() throws {
        let json = """
        {"uid":"i:2026-10:1","periodo":"2026-10","version":1,"estado":"por_firmar","nota":"","resumen":null,
        "efectivo_contado":49000,"efectivo_nota":"","cuentas_fuera":0,"sin_explicar_motivo":"","una_firma":false,
        "cerrado_por":"Ruth","cerrado_por_id":"r","cerrado_en":"2026-11-05T15:12:00.123456+00:00","firmado_por":null,
        "firmado_por_id":null,"firmado_en":null,"devuelto_por":null,"devuelto_nota":null,"reabierto_por":null,
        "reabierto_en":null,"reabierto_motivo":null}
        """
        let c = try JSONDecoder().decode(CierreFila.self, from: Data(json.utf8))
        XCTAssertEqual(c.estado, .porFirmar)
        XCTAssertTrue(c.bloquea)
        XCTAssertFalse(FechasCierre.sello(c.cerradoEn).isEmpty, "el sello de Postgres trae microsegundos")
    }

    func testPasosDelDibujo() async {
        let (vm, uid) = await modelo("medias")
        XCTAssertEqual(vm.pasos(uid).map(\.estado), [.impide, .hecho, .hecho, .impide, .impide, .espera])
        XCTAssertEqual(vm.porCerrar, "2026-10")
        XCTAssertEqual(vm.insignia, 1)
        XCTAssertEqual(vm.meses(2026), ["2026-11", "2026-09", "2026-08", "2026-07"])
    }

    /// Las cifras del encargo tienen que cuadrar entre ellas.
    func testLaMaquetaCuadra() async {
        let (vm, uid) = await modelo("listo")
        let r = vm.resumen(uid)!
        XCTAssertEqual(r.faltan, [])
        XCTAssertEqual(r.sinExplicar, 0)
        XCTAssertEqual(r.total, 14_179_25)
        XCTAssertEqual(r.cuentas.map(\.saldoLibros), [14_619_60, -620_35])
        XCTAssertEqual(r.fondos?.reduce(0) { $0 + $1.saldo }, 14_179_25)
        XCTAssertEqual(vm.pasos(uid).last?.estado, .hecho)
    }

    /// Cerrar, devolver, volver a cerrar, firmar y reabrir.
    func testElCaminoEntero() async throws {
        let (vm, uid) = await modelo("listo")
        do { try await vm.cerrar(uid, huella: "vieja"); XCTFail("cerró con otra huella") }
        catch { XCTAssertEqual(error as? FalloCierre, .cambio) }

        try await vm.cerrar(uid, huella: vm.resumen(uid)!.huella)
        XCTAssertEqual(vm.cierre(uid)?.estado, .porFirmar)
        XCTAssertFalse(vm.puedeFirmar(vm.cierre(uid)!), "quien cierra no da la segunda")
        XCTAssertNil(vm.insignia)

        try await vm.devolver(uid, nota: "Falta el comprobante")
        XCTAssertEqual(vm.cierre(uid)?.estado, .preparando)
        XCTAssertEqual(vm.cierre(uid)?.version, 1, "devolver no crea versión")

        try await vm.cerrar(uid, huella: vm.resumen(uid)!.huella)
        try await vm.firmar(uid)
        XCTAssertNil(vm.porCerrar, "noviembre no ha terminado")

        try await vm.reabrir(uid, motivo: "Un diezmo")
        XCTAssertEqual(vm.vigente("2026-10")?.version, 2)
        XCTAssertEqual(vm.porCerrar, "2026-10")
        XCTAssertEqual(vm.historial("2026-10").map(\.clase), [.reabrio, .firmo, .cerro])
    }

    func testBuscarLaDiferencia() async {
        let (vm, uid) = await modelo("nocuadra")
        let c = vm.resumen(uid)!.cuentas[0]
        XCTAssertEqual(c.diferencia, -45_00)
        let lineas = await vm.lineas(c)
        let b = BusquedaDiferencia(diferencia: -45_00, lineas: lineas, pendientes: c.pendientes)
        XCTAssertEqual(b.delMonto, [])
        XCTAssertEqual(b.deLaMitad, [])
        XCTAssertEqual(b.sueltasTotal, -64_60)
        XCTAssertEqual(b.queLaSuman, [])
        XCTAssertNil(BusquedaDiferencia(diferencia: -45_01, lineas: [], pendientes: []).deLaMitad, "no se parte en dos")
        XCTAssertEqual(BusquedaDiferencia(diferencia: 64_60, lineas: lineas, pendientes: []).queLaSuman, ["l1", "l2"])
        XCTAssertEqual(BusquedaDiferencia(diferencia: 350_00, lineas: [], pendientes: c.pendientes).delMonto.count, 1)

        try? await vm.apuntar(uid, CargoDelPapel(cuenta: "cheques", monto: -45_00, dia: FechasCierre.fecha("2026-10-30"),
                                                 categoria: "varios", fondo: nil, nombre: "First Valley"))
        XCTAssertEqual(vm.resumen(uid)!.cuentas[0].diferencia, 0)
    }

    /// Lo «adelantado» no es de después del corte aunque traiga `visto`.
    func testDondeVaCadaPartida() async {
        let (vm, uid) = await modelo("listo")
        var c = vm.resumen(uid)!.cuentas[1]
        XCTAssertEqual(c.hastaFinDeMes.count, 1)
        c.partidas[0].clase = "adelantado"
        XCTAssertEqual(c.hastaFinDeMes.count, 0)
        XCTAssertEqual(c.pendientes.count, 1)
        XCTAssertEqual(GrupoPartidas.de(c.pendientes).map(\.clase), [.otra])
        XCTAssertEqual(c.rotuloCorto.suffix(6), "••0044")
        XCTAssertEqual(["Tarjeta Visa ••0044", "Visa card ••0044"].contains(c.rotulo), true)
        XCTAssertEqual(c.rotuloCorto, "Visa ••0044")
        c.nombre = "Plaid Saving"
        XCTAssertEqual(c.rotuloCorto, "Plaid Saving ••0044", "el nombre del banco no se cambia por «Cheques»")
    }

    func testFechas() {
        XCTAssertEqual(FechasCierre.finDeMes("2028-02"), "2028-02-29")
        XCTAssertEqual(FechasCierre.mover("2026-01", -1), "2025-12")
        XCTAssertEqual(FechasCierre.diaSiguiente("2026-12-31"), "2027-01-01")
        XCTAssertEqual(FechasCierre.dia("2026-11-01T03:30:00Z"), "2026-10-31", "el día es el de la iglesia")
    }
}
