import GRDB
import PDFKit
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

    // MARK: C18 · El PDF

    /// Lo dibuja, comprueba que ninguna hoja se parte ni sobra, y lo adjunta.
    private func pdf(_ vm: CierreViewModel, _ c: CierreFila, _ nombre: String) throws -> (hoja: HojaCierrePDF, hojas: [String]) {
        let iglesia = ConfiguracionIglesia(nombre: "Iglesia Getsemaní", direccion: "4210 Fannin St", ciudad: "Houston", estado: "Texas")
        let h = try XCTUnwrap(HojaCierrePDF(c, vm: vm, iglesia: iglesia))
        let url = try XCTUnwrap(PDFExport.render(h, nombre: h.nombreArchivo))
        let doc = try XCTUnwrap(PDFDocument(url: url))
        XCTAssertEqual(doc.pageCount, h.numeroDePaginas, "\(nombre): el papel y la previa tienen que llevar las mismas hojas")
        let a = XCTAttachment(contentsOfFile: url)
        a.name = nombre; a.lifetime = .keepAlways
        add(a)
        // Los espacios de cifras y fechas pueden ser finos o sin corte.
        return (h, (0..<doc.pageCount).map { (doc.page(at: $0)?.string ?? "").replacingOccurrences(of: "[\\s\u{202F}\u{00A0}]+", with: " ", options: .regularExpression) })
    }

    func testPDFCerrado() async throws {
        let (vm, uid) = await modelo("cerrado")
        let (h, p) = try pdf(vm, vm.cierre(uid)!, "cerrado")
        XCTAssertEqual(h.nombreArchivo, "Cierre-2026-10-v1")
        XCTAssertEqual(p.count, 5, "primera, dos cuentas, la iglesia entera, y notas y firmas")
        for (i, textos) in [["$12,765.90", "$8,215.00", "$14,179.25", "Ferretería El Clavo", "$84.20", "1042"],
                            ["$14,619.60", "$13,854.60", "604"], ["$620.35", "Papelería Central"], ["$14,179.25", "$180.00"], ["Ruth Garza", "Iván García"]].enumerated() {
            for t in textos { XCTAssertTrue(p[i].contains(t), "falta «\(t)» en la hoja \(i + 1)") }
        }
        XCTAssertFalse(p.joined().contains(L.t("Falta", "Missing")))
        XCTAssertTrue(p.allSatisfy { $0.contains(L.t(" de 5", " of 5")) })
    }

    func testPDFProvisional() async throws {
        let (vm, uid) = await modelo("porfirmar")
        let (h, p) = try pdf(vm, vm.cierre(uid)!, "provisional")
        XCTAssertEqual(h.nombreArchivo, "Cierre-2026-10-provisional")
        XCTAssertTrue(p[0].contains(L.t("falta la segunda firma", "second signature missing")))
        XCTAssertFalse(p[0].contains(L.t("Versión", "Version")), "el número se pone con todas las firmas")
        XCTAssertTrue(p[4].contains(L.t("Falta", "Missing")))
    }

    /// La versión 1 se conserva entera, y su PDF dice que ya no es la que vale.
    func testPDFDeCadaVersion() async throws {
        let (vm, _) = await modelo("v2")
        let v = vm.versiones("2026-10")
        XCTAssertEqual(v.map(\.version), [2, 1])
        let dos = try pdf(vm, v[0], "v2"), uno = try pdf(vm, v[1], "v1-reabierta")
        XCTAssertEqual([dos.hoja.nombreArchivo, uno.hoja.nombreArchivo], ["Cierre-2026-10-v2", "Cierre-2026-10-v1"])
        XCTAssertTrue(uno.hojas[0].contains(L.t("Reabierto el 8 de noviembre de 2026", "Reopened on November 8, 2026")))
        XCTAssertFalse(dos.hojas[0].contains(L.t("Reabierto", "Reopened")))
        XCTAssertFalse(uno.hojas.joined().contains(L.t("versión 2", "version 2")), "su historial acaba en ella")
    }

    func testPDFUnaFirmaYSinBanco() async throws {
        let (vm, uid) = await modelo("unafirma")
        let una = try pdf(vm, vm.cierre(uid)!, "unafirma").hojas
        XCTAssertTrue(una[0].contains(L.t("El cierre lleva una firma.", "The close has one signature.")))
        XCTAssertFalse(una.joined().contains(L.t("Segunda firma", "Second signature")))

        let (sin, id) = await modelo("sinbanco")
        try await sin.guardar(id, .cuentasFuera(13_999_25, aMano: [.init(nombre: "Cheques", saldo: 13_999_25)]))
        var c = sin.cierre(id)!
        c.resumen = sin.resumen(id); c.estado = .cerrado; c.cerradoPor = "Ruth Garza"; c.cerradoEn = "2026-11-05T15:12:00Z"
        let p = try pdf(sin, c, "sinbanco").hojas
        XCTAssertEqual(p.count, 3)
        XCTAssertTrue(p[0].contains(L.t("Sin conciliar con el banco", "Not reconciled with the bank")))
        XCTAssertFalse(p.joined().contains(L.t("Conciliación bancaria", "Bank reconciliation")), "sin banco no hay anexo")
    }

    /// Con muchas partidas la cuenta sigue en otra hoja y repite su cabecera.
    func testPDFLargo() async throws {
        let (vm, uid) = await modelo("cerrado")
        var c = vm.cierre(uid)!
        let una = c.resumen!.cuentas[0].pendientes[0]
        c.resumen!.cuentas[0].partidas = (1...60).map { var x = una; x.uid = "p\($0)"; return x }
        c.nota = String(repeating: "Una nota larga que alguien escribió al cerrar el mes y que la junta tiene que poder leer entera. ", count: 60)
        let (h, p) = try pdf(vm, c, "largo")
        XCTAssertGreaterThan(h.numeroDePaginas, 6)
        XCTAssertTrue(p[2].contains(c.resumen!.cuentas[0].rotulo))
        XCTAssertTrue(p[2].contains(L.t("Partida", "Item")), "la tabla repite sus títulos")
    }

    // MARK: C12 a C16 · El candado

    func testElCandado() {
        func f(_ iso: String) -> Date { Fechas.desdeISO(iso)! }
        XCTAssertEqual(CandadoDeMeses.periodo(f("2026-11-01T03:30:00Z")), "2026-10", "la noche del 31 en la iglesia")
        XCTAssertEqual(CandadoDeMeses.periodo(f("2026-11-01T00:00:00Z")), "2026-11", "la medianoche UTC justa es un día suelto")

        let nada = CandadoDeMeses()
        XCTAssertFalse(nada.bloqueado(periodo: "2020-01"))
        XCTAssertNil(nada.linea("2026-10"), "sin cierres, ni una palabra")
        XCTAssertNil(nada.primerDiaAbierto)

        let c = CandadoDeMeses([.init(periodo: "2026-09", estado: "cerrado", cerradoEn: "2026-10-05T15:00:00Z"),
                                .init(periodo: "2026-10", estado: "por_firmar", cerradoEn: "2026-11-05T15:00:00Z")])
        XCTAssertTrue(c.bloqueado(periodo: "2026-10"), "falta una firma, pero ya bloquea")
        XCTAssertTrue(c.bloqueado(periodo: "2026-03"), "lo de antes del primer cierre también")
        XCTAssertFalse(c.bloqueado(periodo: "2026-11"))
        XCTAssertTrue(c.previo("2026-08")); XCTAssertFalse(c.previo("2026-09"))
        XCTAssertEqual(c.mesAbierto, "2026-11")
        XCTAssertEqual(c.primerDiaAbierto.map { CandadoDeMeses.periodo($0) }, "2026-11")
        XCTAssertEqual(c.linea("2026-09")?.cerrado, true)
        XCTAssertEqual(c.linea("2026-10")?.cerrado, false, "sin la segunda firma sigue siendo provisional")
        XCTAssertEqual(c.linea("2026-11")?.cerrado, false)
        XCTAssertNil(c.linea("2026-08"))
    }

    func testFechas() {
        XCTAssertEqual(FechasCierre.cortoAnio("2026-11-05"), L.t("5 nov 2026", "Nov 5, 2026"))
        XCTAssertEqual(FechasCierre.largoAnio("2026-11-05"), L.t("5 de noviembre de 2026", "November 5, 2026"))
        XCTAssertEqual(FechasCierre.finDeMes("2028-02"), "2028-02-29")
        XCTAssertEqual(FechasCierre.mover("2026-01", -1), "2025-12")
        XCTAssertEqual(FechasCierre.diaSiguiente("2026-12-31"), "2027-01-01")
        XCTAssertEqual(FechasCierre.dia("2026-11-01T03:30:00Z"), "2026-10-31", "el día es el de la iglesia")
    }

    /// El reparto a mano va en una nota de texto: tiene que volver igual.
    func testLosSaldosAManoVanYVienen() {
        let s = [SaldoAMano(nombre: "Cheques: la grande", saldo: 13_999_25), .init(nombre: "Tarjeta", saldo: -5), .init(nombre: "Ahorro", saldo: 0)]
        XCTAssertEqual(SaldoAMano.escribir(s), "Cheques: la grande: 13999.25\nTarjeta: -0.05\nAhorro: 0.00")
        XCTAssertEqual(SaldoAMano.leer(SaldoAMano.escribir(s)), s)
        XCTAssertEqual(SaldoAMano.leer("una nota cualquiera"), [])
    }

    func testDondeEmpiezaElPrimerEstadoDeCuenta() {
        XCTAssertEqual(FechasCierre.diaSiguiente("2026-09-27"), "2026-09-28")
        XCTAssertEqual(FechasCierre.diaSiguiente("2026-09-30"), "2026-10-01")
        XCTAssertEqual(FechasCierre.diaAnterior("2026-01-01"), "2025-12-31")
    }

    /// Mientras faltan líneas no hay diferencia; en cuanto cuadra, dejan de faltar.
    func testElBancoQueNoEstaListo() async {
        let (vm, uid) = await modelo("historial")
        var c = vm.resumen(uid)!.cuentas[0]
        let b = vm.detalles[uid]!.bancos["cheques"]
        XCTAssertEqual(c.espera(b, diferencia: nil), .historial(desde: "2026-10-12"))
        XCTAssertEqual(c.espera(b, diferencia: -5), .historial(desde: "2026-10-12"))
        XCTAssertNil(c.espera(b, diferencia: 0), "se completó con el papel")
        c.sinHistoria = false; c.pideLogin = true
        XCTAssertNil(c.espera(.init(historiaDesde: nil, ultimaVez: "2026-11-02"), diferencia: -5), "dejó de mandar después del corte")
        XCTAssertEqual(c.espera(.init(historiaDesde: nil, ultimaVez: "2026-10-24"), diferencia: -5), .pideLogin(desde: "2026-10-24"))
        c.trayendo = true
        XCTAssertEqual(c.espera(b, diferencia: 0), .trayendo(desde: "2026-10-12"), "una diferencia de cero también puede ser casualidad")

        try? await vm.guardar(uid, .sinConciliar(cuenta: "cheques", true))
        try? await vm.guardar(uid, .saldoFinal(cuenta: "cheques", 14_619_60))
        XCTAssertEqual(vm.pasos(uid).first { $0.id == "cuenta-cheques" }?.estado, .hecho)
    }

    /// C20: hasta escribir con cuánto empezó, no se entra al mes; lo que no se
    /// añade como pendiente no cuenta.
    func testLaPrimeraVez() async throws {
        let vm = CierreViewModel(repo: MockCierreRepository("primeravez"))
        await vm.cargar()
        XCTAssertNil(vm.primero)
        XCTAssertNil(vm.insignia, "ningún aviso antes del primer cierre")
        XCTAssertEqual(vm.paraEmpezar.first, "2026-10")
        XCTAssertTrue(vm.faltaInicio("2026-10"))
        let empezado = await vm.empezar("2026-10")
        let uid = try XCTUnwrap(empezado)
        XCTAssertTrue(vm.faltaInicio("2026-10"))
        XCTAssertEqual(vm.resumen(uid)?.cuentas[0].partidas.count, 2, "el cheque de julio no se ha añadido")
        try await vm.guardar(uid, .inicio(saldos: ["cheques": 12_450_00, "visa": -310_00], desde: ["cheques": "2026-10-01", "visa": "2026-09-28"], previas: ["movimiento:1042"]))
        XCTAssertFalse(vm.faltaInicio("2026-10"))
        XCTAssertEqual(vm.resumen(uid)?.cuentas[0].partidas.count, 3)
    }

    /// C21: los saldos se escriben en la iglesia entera, y es lo único que falta.
    func testSinBanco() async throws {
        let (vm, uid) = await modelo("sinbanco")
        XCTAssertEqual(vm.pasos(uid).map(\.estado), [.hecho, .hecho, .hecho, .impide])
        try await vm.guardar(uid, .cuentasFuera(13_999_25, aMano: [.init(nombre: "Cheques", saldo: 13_999_25)]))
        XCTAssertEqual(vm.resumen(uid)?.sinExplicar, 0)
        XCTAssertEqual(vm.pasos(uid).last?.estado, .hecho)
    }

    /// C23: lo guardado antes entra, lo último no, y se dice qué era.
    func testDosPersonas() async {
        let (vm, uid) = await modelo("dos")
        do { try await vm.guardar(uid, .saldoFinal(cuenta: "visa", -548_10)); XCTFail("guardó en un mes cerrado") }
        catch { XCTAssertEqual(error as? FalloCierre, .yaCerrado) }
        XCTAssertNil(vm.ajeno, "espera a que se vaya la hoja")
        vm.avisarDelCierreAjeno()
        XCTAssertEqual(vm.ajeno?.perdido?.valor, "$548.10")
        XCTAssertEqual(vm.cierre(uid)?.estado, .porFirmar)
    }

    /// Lo escrito sin red no se pierde al salir, no cuenta como guardado y entra
    /// solo cuando la red vuelve.
    func testLoEscritoSinRedEntraAlVolver() async throws {
        let repo = MockCierreRepository("medias"), vm = CierreViewModel(repo: repo)
        await vm.cargar()
        let uid = vm.vigente("2026-10")!.uid
        func visa() -> ResumenCierre.Cuenta { vm.resumen(uid)!.cuentas.first { $0.cuenta == "visa" }! }
        repo.sinRed = true
        do { try await vm.guardar(uid, .saldoFinal(cuenta: "visa", -548_10)); XCTFail("guardó sin red") }
        catch { XCTAssertEqual(error as? FalloCierre, .sinConexion) }
        XCTAssertNil(visa().saldoFinal, "en el servidor no está")
        XCTAssertEqual(vm.saldoEscrito(uid, visa()), -548_10)
        XCTAssertTrue(vm.quedaSinGuardar(uid, cuenta: "visa"))
        XCTAssertFalse(vm.quedaSinGuardar(uid, cuenta: "cheques"))
        await vm.calcular(uid)
        XCTAssertEqual(vm.sinGuardar.count, 1, "sigue sin red")
        repo.sinRed = false
        await vm.calcular(uid)
        XCTAssertEqual(visa().saldoFinal, -548_10)
        XCTAssertTrue(vm.sinGuardar.isEmpty)
        XCTAssertNil(vm.choque)
    }

    /// Si otra persona puso otro mientras tanto, el suyo se queda y el mío se enseña.
    func testLoEscritoSinRedNoPisaLoDeOtro() async throws {
        let repo = MockCierreRepository("medias"), vm = CierreViewModel(repo: repo)
        await vm.cargar()
        let uid = vm.vigente("2026-10")!.uid
        repo.sinRed = true
        try? await vm.guardar(uid, .saldoFinal(cuenta: "visa", -548_10))
        try? await vm.guardar(uid, .motivo("Falta un recibo"))
        repo.sinRed = false
        try await repo.guardar(uid, .saldoFinal(cuenta: "visa", -600_00))
        await vm.calcular(uid)
        XCTAssertEqual(vm.resumen(uid)?.cuentas.first { $0.cuenta == "visa" }?.saldoFinal, -600_00)
        XCTAssertEqual(vm.choque?.valor, "$548.10")
        XCTAssertEqual(vm.cierre(uid)?.sinExplicarMotivo, "Falta un recibo", "lo que nadie tocó sí entra")
        XCTAssertTrue(vm.sinGuardar.isEmpty)
    }

    /// Lo que tiene botón no se guarda a espaldas de nadie.
    func testLoQueTieneBotonNoEspera() async {
        let repo = MockCierreRepository("medias"), vm = CierreViewModel(repo: repo)
        await vm.cargar()
        let uid = vm.vigente("2026-10")!.uid
        repo.sinRed = true
        try? await vm.guardar(uid, .efectivo(contado: 490_00, nota: ""))
        XCTAssertTrue(vm.sinGuardar.isEmpty)
    }

    /// Quedarse sin red no gasta los intentos de un registro que no tiene nada malo.
    func testSinRedNoCuentaComoIntento() {
        XCTAssertTrue(MotorSincronizacion.esFaltaDeRed(URLError(.notConnectedToInternet)))
        XCTAssertFalse(MotorSincronizacion.esFaltaDeRed(URLError(.timedOut)))
        XCTAssertFalse(MotorSincronizacion.esFaltaDeRed(FalloCierre.cambio))
    }

    /// C15: anotarlo quita el aviso y queda en el historial; las cifras no cambian.
    func testElBancoCambioAlgo() async throws {
        let (vm, uid) = await modelo("cambio")
        let c = try XCTUnwrap(vm.cambios[uid])
        XCTAssertEqual(c.cambios[0].diferencia, -1_80)
        let antes = vm.resumen(uid)
        try await vm.anotar(c)
        XCTAssertNil(vm.cambios[uid])
        XCTAssertEqual(vm.resumen(uid), antes)
        XCTAssertEqual(vm.historial("2026-10").first?.clase, .anoto)
    }

    func testLeeLoQueCambioElBanco() throws {
        let json = """
        [{"uid":"i:2026-10:1","periodo":"2026-10","huella":"h","cambios":[
          {"linea":"a","cuenta":"c","antes":-9240,"ahora":-9420,"nombre":"Water","dia":"2026-10-16"},
          {"linea":"b","cuenta":"c","antes":-100,"ahora":null,"nombre":"","dia":null}]}]
        """
        let c = try JSONDecoder().decode([CambiosDelBanco].self, from: Data(json.utf8))
        XCTAssertEqual(c[0].cambios.map(\.diferencia), [-180, 100])
    }

    // MARK: C14 y C20c

    /// Un depósito, un traspaso y un cambio: qué dice cada uno, y que solo lo
    /// nuevo ofrece otra fecha.
    func testLoQueNoEntroDiceQueEs() async throws {
        let n = MockCierreRepository("fuera").noEntro
        XCTAssertEqual(n.map(\.clase), [.deposito, .traspaso, .movimiento])
        XCTAssertEqual(n.map(\.sePuedeMover), [true, true, false])
        let fondos = try await MockFondosRepository().fondos()
        let f = n.compactMap { FichaNoEntro($0, fondos: fondos) }
        XCTAssertEqual(f.map(\.cifra), [180_00, 150_00, -84_20])
        XCTAssertEqual(f.map(\.conSigno), [false, false, true])
        XCTAssertFalse(f[1].nombre.contains("benevolencia"), "el nombre del fondo, no su clave")
        XCTAssertEqual(f[2].datos.count, 3, "solo el importe cambió")
        XCTAssertEqual(f[2].datos[0].valor, f[2].datos[2].valor, "ahora sigue como estaba")
        XCTAssertNotEqual(f[2].datos[1].valor, f[2].datos[0].valor)
    }

    /// Borrar no compara campos: no se quiso cambiar ninguno.
    func testUnBorradoNoComparaCampos() throws {
        var n = MockCierreRepository("fuera").noEntro[2]
        n.operacion = OperacionPendiente.Operacion.eliminar.rawValue
        let f = try XCTUnwrap(FichaNoEntro(n, fondos: []))
        XCTAssertEqual(f.simbolo, "trash")
        XCTAssertFalse(f.datos.contains { $0.fuerte })
    }

    /// Lo guardado antes de la v40 no trae esas columnas y sigue siendo un movimiento.
    func testLaColaViejaSigueSiendoMovimiento() throws {
        let cola = try DatabaseQueue()
        try BaseLocal.migrador.migrate(cola, upTo: "v39_mesesCerrados")
        let m = MockCierreRepository("cerrado").noEntro[0]
        try cola.write {
            try $0.execute(sql: "insert into noEntro (id, operacion, fila, periodo, sePuedeMover, creadoEn) values (?,?,?,?,?,?)",
                           arguments: [m.id, m.operacion, m.fila, m.periodo, m.sePuedeMover, m.creadoEn])
        }
        try BaseLocal.migrador.migrate(cola)
        let n = try XCTUnwrap(cola.read { try NoEntro.fetchOne($0) })
        XCTAssertEqual(n.clase, .movimiento)
        XCTAssertNotNil(n.movimiento)
        try cola.write { try MockCierreRepository("fuera").noEntro[0].save($0) }
        XCTAssertEqual(try cola.read { try NoEntro.fetchCount($0) }, 2)
    }

    func testEmpezarPorOtroMes() async throws {
        let vm = CierreViewModel(repo: MockCierreRepository("primeravez"))
        await vm.cargar()
        let empezado = await vm.empezar("2026-10")
        let uid = try XCTUnwrap(empezado)
        await vm.cargar()
        XCTAssertTrue(vm.esElPrimero(vm.cierre(uid)!))
        try await vm.empezarPorOtro(uid)
        XCTAssertNil(vm.vigente("2026-10"))
        XCTAssertNil(vm.primero)
        let (otro, _) = await modelo("cerrado")
        XCTAssertFalse(otro.esElPrimero(otro.vigente("2026-10")!), "cerrado ya no se cambia")
    }

    // MARK: La cola, contra la base del aparato y sin servidor

    private var cola: DatabaseQueue { BaseLocal.compartida.cola }
    private func limpiar() async throws {
        try await cola.write { db in
            for t in ["movimiento", "corte", "deposito", "traspasoFondo", "noEntro"] {
                try db.execute(sql: "delete from \(t) where id like 'qa-c14-%'")
            }
            try db.execute(sql: "delete from corteMovimiento where corteId like 'qa-c14-%'")
            try db.execute(sql: "delete from outbox where registroId like 'qa-c14-%'")
        }
    }
    private func op(_ entidad: String, _ id: String) async throws -> OperacionPendiente? {
        try await cola.read { try OperacionPendiente.filter(Column("entidad") == entidad && Column("registroId") == id).fetchOne($0) }
    }

    /// **El depósito que no entró devuelve el dinero a la caja**, venga primero
    /// en la cola el depósito o su corte; y al reabrir el mes vuelve a quedar
    /// igual que se hizo.
    func testElDepositoVuelveALaCajaYEntraAlReabrir() async throws {
        for primero in ["deposito", "corte"] {
            try await limpiar()
            let ingreso = Movimiento(id: "qa-c14-m", tipo: .ingreso, categoria: "Diezmo", persona: nil, folio: "", metodo: "Efectivo",
                                     monto: 120_00, hora: "", fecha: Date(), registradoPor: "", miembro: nil, categoriaCompleta: "Diezmo",
                                     nota: nil, sinDepositar: true, comprobante: nil, auditoria: [])
            let cheque: Movimiento = { var m = ingreso; m.id = "qa-c14-m2"; m.monto = 60_00; m.metodo = "Cheque"; return m }()
            let deposito = DepositoBancario(id: "qa-c14-d", fecha: "2026-10-31", periodo: "2026-10", monto: 180_00, cuenta: "First Valley")
            try await cola.write { db in
                var c = CorteFila(id: "qa-c14-c")
                c.titulo = "Corte"; c.segundaFirma = "Ana"
                try c.insert(db)
                for m in [ingreso, cheque] {
                    try MovimientoFila(m, folioProvisional: false).insert(db)
                    try CorteMovimientoFila(id: "qa-c14-cm-" + m.id, corteId: "qa-c14-c", movimientoId: m.id, actualizadoEn: nil, borrado: false).insert(db)
                }
                _ = try OfflineDepositosRepository.enganchar(deposito, corteId: "qa-c14-c", db)
            }
            let encolada = try await op(primero, primero == "corte" ? "qa-c14-c" : "qa-c14-d")
            await MotorSincronizacion.compartido.recontarPendientes()
            try await MotorSincronizacion.compartido.apartarPorMesCerrado(try XCTUnwrap(encolada), "2026-10")

            let (c, d, leido) = try await cola.read { db in
                (try CorteFila.fetchOne(db, key: "qa-c14-c"), try DepositoFila.fetchOne(db, key: "qa-c14-d"), try NoEntro.fetchOne(db, key: "qa-c14-d"))
            }
            let n = try XCTUnwrap(leido, primero)
            XCTAssertEqual(c?.estado, CorteFila.abierto)
            XCTAssertNil(c?.depositoId)
            XCTAssertEqual(c?.segundaFirma, "Ana", "la firma se queda")
            XCTAssertNil(d)
            XCTAssertEqual(n.efectivo, 120_00)
            XCTAssertTrue(n.sePuedeMover)
            let quedaDeposito = try await op("deposito", "qa-c14-d"), quedaCorte = try await op("corte", "qa-c14-c")
            XCTAssertNil(quedaDeposito)
            XCTAssertNotNil(quedaCorte, "el corte sube, abierto")

            try await n.entrar()
            let (c2, d2, n2) = try await cola.read { db in
                (try CorteFila.fetchOne(db, key: "qa-c14-c"), try DepositoFila.fetchOne(db, key: "qa-c14-d"), try NoEntro.fetchOne(db, key: "qa-c14-d"))
            }
            XCTAssertEqual(c2?.estado, CorteFila.depositado)
            XCTAssertEqual(c2?.depositoId, "qa-c14-d")
            XCTAssertEqual(d2?.monto, 180_00)
            XCTAssertNil(n2)
        }
        try await limpiar()
    }

    /// Si mientras tanto se depositó otra vez, el que esperaba no lo repite.
    func testNoSeDepositaDosVeces() async throws {
        try await limpiar()
        var c = CorteFila(id: "qa-c14-c")
        c.estado = CorteFila.depositado; c.depositoId = "qa-c14-otro"
        let d = DepositoFila(DepositoBancario(id: "qa-c14-d", fecha: "2026-10-31", periodo: "2026-10", monto: 180_00, cuenta: "First Valley"))
        let n = NoEntro(id: "qa-c14-d", entidad: "deposito", operacion: "crear", fila: try NoEntro.json(d), antes: try NoEntro.json(c),
                        periodo: "2026-10", sePuedeMover: true, creadoEn: 0)
        let fila = c
        try await cola.write { try fila.insert($0); try n.insert($0) }
        try await n.entrar(con: Fechas.desdeISO("2026-11-01T16:00:00Z")!)
        let (d2, n2) = try await cola.read { (try DepositoFila.fetchOne($0, key: "qa-c14-d"), try NoEntro.fetchOne($0, key: "qa-c14-d")) }
        XCTAssertNil(d2); XCTAssertNil(n2)
        try await limpiar()
    }

    /// Un traspaso nuevo sale de los fondos y vuelve con la fecha que se elija.
    func testElTraspasoEsperaYEntraConOtraFecha() async throws {
        try await limpiar()
        let t = TraspasoFondoFila(TraspasoFondo(id: "qa-c14-t", fecha: Fechas.desdeISO("2026-10-30T16:00:00Z")!, de: nil, a: "x", monto: 150_00,
                                                motivo: "Ayuda", registradoPor: "Ruth"))
        try await cola.write { db in
            try t.insert(db)
            try OfflineMovimientosRepository.encolarOtra(db, entidad: "traspasoFondo", id: t.id, operacion: .crear)
        }
        let encolada = try await op("traspasoFondo", t.id)
        try await MotorSincronizacion.compartido.apartarPorMesCerrado(try XCTUnwrap(encolada), "2026-10")
        let (fuera, leido) = try await cola.read { (try TraspasoFondoFila.fetchOne($0, key: t.id), try NoEntro.fetchOne($0, key: t.id)) }
        XCTAssertNil(fuera, "los fondos siguen como estaban")
        let n = try XCTUnwrap(leido)
        XCTAssertEqual(n.dia, "2026-10-30")
        try await n.entrar(con: Fechas.desdeISO("2026-11-01T16:00:00Z")!)
        let dentro = try await cola.read { try TraspasoFondoFila.fetchOne($0, key: t.id) }
        XCTAssertEqual(dentro.map { FechasCierre.dia($0.fecha) }, "2026-11-01")
        XCTAssertEqual(dentro?.monto, 150_00)
        let otra = try await op("traspasoFondo", t.id)
        XCTAssertEqual(otra?.operacion, "crear")
        try await limpiar()
    }

    /// En la iglesia de verdad hay perfiles sin nombre: «␣ recibe el aviso».
    func testQuienNoTieneNombreSaleComoTesoreria() {
        let e = FirmanteCierre.ordenar([.init(id: "a", nombre: "", rol: .administrador), .init(id: "b", nombre: " Ruth ", rol: .tesorero)])
        XCTAssertEqual(e.map(\.id), ["b", "a"], "se nombra antes a quien tiene nombre")
        XCTAssertEqual(e[0].nombre, "Ruth")
        XCTAssertEqual(e[1].nombre, L.t("Tesorería", "Treasury"))
        XCTAssertEqual(FirmanteCierre.nombrado("  "), e[1].nombre)
    }
}
