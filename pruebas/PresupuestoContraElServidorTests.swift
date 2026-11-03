import XCTest
import GRDB
import Supabase
@testable import Tamio

/// **El presupuesto y los fondos contra la Iglesia de prueba** (v35 y v37 en
/// el servidor), que hasta el 1-nov solo se habían visto con la maqueta.
///
/// **Escriben en el servidor de verdad**: solo corren con
/// `TEST_RUNNER_TAMIO_SERVIDOR=1`, y solo si la sesión es la de la Iglesia de
/// prueba. Se corren en orden y una por una (`-only-testing`):
///
/// 1. `test1Subir`: un fondo restringido «PRUEBA Misiones» con su categoría
///    (misiones), un traspaso desde el General y un gasto de $300 en él; y el
///    presupuesto del año en curso con cuatro líneas (una con fondo, una
///    repartida a mano), editado, con una línea borrada, aprobado, reabierto y
///    aprobado otra vez. Y el del año que viene, creado en blanco. Cada paso
///    se sube y se mira EN EL SERVIDOR desde la propia prueba.
/// 2. `test2BajarComoOtroAparato`: vacía la base del aparato (`limpiar`, lo
///    que hace cerrar sesión) y sincroniza desde cero: lo que baja tiene que
///    ser lo mismo que subió.
/// 3. `test3CopiarYDeshacer` (2-nov): copia lo aprobado del año en curso al que
///    viene, con +5 % y «Redondear a $10», encima de la línea que ya tenía; y lo
///    deshace. En el servidor: la copia sube (la línea del fondo, con su fondo)
///    y deshacer devuelve lo de antes.
/// 4. `test4AprobadoSinConexion` (2-nov): la barrera del servidor
///    (`20261102_lo_aprobado_no_se_edita.sql`) contra la cola de verdad. La
///    operación del presupuesto conserva la hora de cuando se empezó el año, así
///    que aprobado sin conexión sube ANTES que las líneas: tienen que pasar, y la
///    cola quedar vacía. Y cambiar una cifra aprobada directo en el servidor, no.
/// 9. `test9Limpiar`: borra lo que dejaron las otras (y deja el presupuesto del
///    año en curso como estaba: borrador vacío y sin copia aprobada).
final class PresupuestoContraElServidorTests: XCTestCase {

    private static let iglesiaDePrueba = "84c92ad0-5362-49f8-8962-0c7b8c34b858"
    private static let nombreFondo = "PRUEBA Misiones"
    private static let marca = "prueba-aparato"

    private var anio: Int { Calendar.current.component(.year, from: Date()) }

    override func setUp() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["TAMIO_SERVIDOR"] == "1",
                          "escribe en el servidor: TEST_RUNNER_TAMIO_SERVIDOR=1")
        XCTAssertFalse(ModoRevision.sinLogin, "con el modo revisión no se toca Supabase")
        try XCTSkipUnless(churchIdActivo == Self.iglesiaDePrueba,
                          "la sesión no es de la Iglesia de prueba (\(churchIdActivo)): no se escribe")
    }

    // MARK: - Ayudas

    /// Una vuelta entera, esperando a la que ya estuviera en marcha: con el
    /// motor ocupado `sincronizar()` se vuelve sin hacer nada, y la prueba
    /// miraría el servidor antes de que nada subiera.
    @MainActor
    private func vuelta(_ etiqueta: String) async {
        let m = MotorSincronizacion.compartido
        for _ in 0..<240 where m.estado == .sincronizando { try? await Task.sleep(nanoseconds: 500_000_000) }
        await m.sincronizar()
        let cola = (try? await BaseLocal.compartida.cola.read { db in
            try Row.fetchAll(db, sql: """
                select entidad, registroId, operacion, intentos, ultimoError from outbox
                where entidad in ('presupuesto','presupuestoLinea','presupuestoAviso','fondo','fondoCategoria','traspasoFondo','movimiento')
                """)
        }) ?? []
        print("QA-VUELTA[\(etiqueta)]: \(m.estadoLegible) · en cola: \(cola.count)")
        for r in cola { print("QA-COLA: \(r)") }
        XCTAssertTrue(cola.isEmpty, "### [\(etiqueta)] quedó algo sin subir: \(cola)")
    }

    private struct PresupuestoSrv: Decodable {
        let uid: String; let anio: Int; let estado: String
        let aprobado_en: String?; let aprobado_por: String?
        let aprobado_lineas: [LineaPresupuesto]?; let deleted: Bool
    }
    private struct LineaSrv: Decodable {
        let uid: String; let presupuesto_uid: String; let tipo: String; let categoria: String
        let fondo: String?; let monto_anual: Int; let meses: [Int]?; let orden: Int; let deleted: Bool
    }
    private struct FondoSrv: Decodable {
        let uid: String; let nombre: String; let restringido: Bool; let saldo_inicial: Int
        let activo: Bool; let deleted: Bool
    }
    private struct LigaduraSrv: Decodable { let uid: String; let categoria: String; let fondo: String; let deleted: Bool }
    private struct TraspasoSrv: Decodable {
        let uid: String; let de_fondo: String?; let a_fondo: String?; let monto: Int
        let registrado_por_id: String?; let deleted: Bool
    }
    private struct MovSrv: Decodable { let uid: String; let fondo: String?; let estado: String?; let deleted: Bool? }

    private func presupuestoSrv(_ a: Int) async throws -> PresupuestoSrv? {
        let f: [PresupuestoSrv] = try await supabase.from("presupuestos").select()
            .eq("uid", value: Presupuesto.uid(anio: a, iglesia: churchIdActivo)).execute().value
        return f.first
    }
    private func lineasSrv(_ a: Int) async throws -> [LineaSrv] {
        try await supabase.from("presupuesto_lineas").select()
            .eq("presupuesto_uid", value: Presupuesto.uid(anio: a, iglesia: churchIdActivo))
            .order("orden").execute().value
    }

    @MainActor
    private func fondoDePrueba() -> Fondo? {
        FondosViewModel.compartido.fondos.first { $0.nombre == Self.nombreFondo }
    }

    // MARK: - 1. Subir

    @MainActor
    func test1Subir() async throws {
        await vuelta("arranque")
        let fondos = FondosViewModel.compartido
        await fondos.cargarSaldos()
        XCTAssertNil(fondoDePrueba(), "### ya hay un «\(Self.nombreFondo)»: correr antes test9Limpiar")

        // ── Fondos: el fondo con su categoría, un traspaso y un gasto en él.
        let f = Fondo(nombre: Self.nombreFondo, restringido: true, proposito: "Prueba del aparato",
                      saldoInicial: 50_000, orden: 1)
        try await fondos.guardar(f, categorias: ["misiones"])
        try await fondos.guardar(TraspasoFondo(fecha: Date(), de: nil, a: f.id, monto: 10_000,
                                               motivo: "PRUEBA traspaso", registradoPor: "Prueba del aparato"))
        var m = Movimiento(
            id: UUID().uuidString, tipo: .gasto, categoria: "misiones",
            persona: "Prueba de aparato", folio: "", metodo: "Efectivo",
            monto: 30_000, hora: "10:00", fecha: Date(),
            registradoPor: Self.marca, miembro: nil, categoriaCompleta: "misiones",
            nota: "PRUEBA presupuesto con fondo", sinDepositar: false,
            comprobante: nil, auditoria: [], pagadoA: "Misionero de prueba", estadoRevision: .aprobado,
            incluidoEnCorte: false, darConstanciaAnual: false, repiteMensual: false)
        m.fondo = f.id
        try await OfflineMovimientosRepository().crear(m)
        print("QA-FONDO:\(f.id) QA-MOV:\(m.id)")
        await vuelta("fondos")

        let fs: [FondoSrv] = try await supabase.from("fondos").select().eq("uid", value: f.id).execute().value
        print("QA-SRV-FONDO: \(fs)")
        XCTAssertEqual(fs.first?.nombre, Self.nombreFondo, "### el fondo no llegó")
        XCTAssertEqual(fs.first?.restringido, true)
        XCTAssertEqual(fs.first?.saldo_inicial, 50_000)
        let ls: [LigaduraSrv] = try await supabase.from("fondo_categorias").select()
            .eq("uid", value: FondoCategoria.id(categoria: "misiones", iglesia: churchIdActivo)).execute().value
        print("QA-SRV-LIGADURA: \(ls)")
        XCTAssertEqual(ls.first?.fondo, f.id, "### la categoría no quedó ligada en el servidor")
        let ts: [TraspasoSrv] = try await supabase.from("traspasos_fondo").select().eq("a_fondo", value: f.id).execute().value
        print("QA-SRV-TRASPASO: \(ts)")
        XCTAssertEqual(ts.count, 1); XCTAssertEqual(ts.first?.monto, 10_000)
        XCTAssertNil(ts.first?.de_fondo, "### «de» debía ir en null (el General)")
        XCTAssertNotNil(ts.first?.registrado_por_id, "### el servidor no puso el autor del traspaso")
        let ms: [MovSrv] = try await supabase.from("transactions").select("uid,fondo,estado,deleted")
            .eq("uid", value: m.id).execute().value
        print("QA-SRV-MOV: \(ms)")
        XCTAssertEqual(ms.first?.fondo, f.id, "### el gasto subió sin su fondo")

        // ── Presupuesto del año en curso: cuatro líneas.
        let vm = PresupuestoViewModel.compartido
        vm.anio = anio
        await vm.cargar()
        print("QA-PRES-ANTES: \(String(describing: vm.presupuesto)) líneas \(vm.lineas.count)")
        XCTAssertTrue(vm.lineas.isEmpty, "### el presupuesto \(anio) ya tenía líneas: correr antes test9Limpiar")
        try await vm.empezarEnBlanco()
        let conFondo = LineaPresupuesto(tipo: .gasto, categoria: "misiones", fondo: f.id, montoAnual: 120_000, orden: 0)
        var aMano = LineaPresupuesto(tipo: .gasto, categoria: "mantenimiento", montoAnual: 300_000, orden: 1)
        aMano.meses = [10_000, 10_000, 10_000, 40_000, 10_000, 10_000, 10_000, 10_000, 10_000, 40_000, 70_000, 60_000]
        let diezmo = LineaPresupuesto(tipo: .ingreso, categoria: "diezmo", montoAnual: 8_000_000, orden: 2)
        let sobra = LineaPresupuesto(tipo: .gasto, categoria: "limpieza", montoAnual: 200_000, orden: 3)
        for l in [conFondo, aMano, diezmo, sobra] { try await vm.guardar(l) }
        await vuelta("líneas")
        var srv = try await lineasSrv(anio)
        print("QA-SRV-LINEAS-1: \(srv)")
        XCTAssertEqual(srv.filter { !$0.deleted }.count, 4, "### no subieron las cuatro líneas")
        XCTAssertEqual(srv.first { $0.uid == conFondo.id }?.fondo, f.id, "### la línea subió sin su fondo")
        XCTAssertEqual(srv.first { $0.uid == aMano.id }?.meses, aMano.meses, "### el reparto a mano no llegó igual")
        XCTAssertNil(srv.first { $0.uid == diezmo.id }?.meses)
        let enBorrador = try await presupuestoSrv(anio)
        XCTAssertEqual(enBorrador?.estado, "borrador")

        // ── Editar: otra cifra, otro reparto, quitar el fondo de una y borrar otra.
        var editada = conFondo; editada.montoAnual = 150_000
        try await vm.guardar(editada)
        var reparto = aMano; reparto.meses = nil
        try await vm.guardar(reparto)
        try await vm.eliminar(sobra)
        await vuelta("editar")
        srv = try await lineasSrv(anio)
        print("QA-SRV-LINEAS-2: \(srv)")
        XCTAssertEqual(srv.first { $0.uid == conFondo.id }?.monto_anual, 150_000, "### la edición no llegó")
        XCTAssertNil(srv.first { $0.uid == aMano.id }?.meses, "### volver a «igual cada mes» no vació los meses en el servidor")
        XCTAssertEqual(srv.first { $0.uid == sobra.id }?.deleted, true, "### la línea borrada sigue viva en el servidor")

        // ── Aprobar, reabrir y aprobar otra vez.
        try await vm.aprobar(acta: nil, fecha: Date(), quien: "Prueba del aparato")
        await vuelta("aprobar")
        var p = try await presupuestoSrv(anio)
        print("QA-SRV-APROBADO: estado \(p?.estado ?? "-") en \(p?.aprobado_en ?? "-") copia \(p?.aprobado_lineas?.count ?? -1)")
        XCTAssertEqual(p?.estado, "aprobado", "### aprobar no llegó")
        XCTAssertEqual(p?.aprobado_lineas?.count, 3, "### la copia aprobada no tiene las tres líneas vivas")
        XCTAssertEqual(p?.aprobado_lineas?.first { $0.id == conFondo.id }?.fondo, f.id)

        try await vm.reabrir()
        await vuelta("reabrir")
        p = try await presupuestoSrv(anio)
        print("QA-SRV-REABIERTO: estado \(p?.estado ?? "-") copia \(p?.aprobado_lineas?.count ?? -1)")
        XCTAssertEqual(p?.estado, "borrador", "### reabrir no llegó")
        XCTAssertEqual(p?.aprobado_lineas?.count, 3, "### reabrir perdió la copia aprobada")
        XCTAssertTrue(vm.reabierto)

        var masDiezmo = diezmo; masDiezmo.montoAnual = 9_000_000
        try await vm.guardar(masDiezmo)
        try await vm.aprobar(acta: nil, fecha: Date(), quien: "Prueba del aparato")
        await vuelta("reaprobar")
        p = try await presupuestoSrv(anio)
        XCTAssertEqual(p?.estado, "aprobado")
        XCTAssertEqual(p?.aprobado_lineas?.first { $0.id == diezmo.id }?.montoAnual, 9_000_000,
                       "### la copia aprobada no tomó lo editado al reabrir")

        // Lo que P1 agrupa: una fila con el fondo.
        await fondos.cargarSaldos(); await vm.cargar()
        let r = vm.resumen(.anio)
        print("QA-RESUMEN: \(r.filas.map { "\($0.categoria)|\($0.fondo ?? "-")|\($0.presupuestado)|\($0.real)" })")
        let fila = r.filas.first { $0.fondo == f.id }
        XCTAssertNotNil(fila, "### P1 no tendría el grupo del fondo")
        XCTAssertEqual(fila?.real, 30_000, "### lo real del fondo no es el gasto de $300")

        // ── El año que viene: crearlo en blanco (P5 › «Empezar en blanco»).
        vm.anio = anio + 1
        await vm.cargar()
        if vm.presupuesto == nil { try await vm.empezarEnBlanco() }
        try await vm.guardar(LineaPresupuesto(tipo: .gasto, categoria: "misiones", fondo: f.id, montoAnual: 240_000))
        await vuelta("año que viene")
        let siguiente = try await presupuestoSrv(anio + 1)
        let lineasSiguiente = try await lineasSrv(anio + 1)
        print("QA-SRV-SIGUIENTE: \(String(describing: siguiente)) líneas \(lineasSiguiente.count)")
        XCTAssertEqual(siguiente?.estado, "borrador", "### el presupuesto nuevo no llegó")
        vm.anio = anio
        await vm.cargar()
    }

    // MARK: - 2. Bajar en «otro aparato»

    @MainActor
    func test2BajarComoOtroAparato() async throws {
        await vuelta("antes de vaciar")
        let iglesia = churchIdActivo
        try BaseLocal.compartida.limpiar()
        UserDefaults.standard.set(iglesia, forKey: BaseLocal.claveDeLaIglesia)
        let cuenta = try await BaseLocal.compartida.cola.read { db in
            try Int.fetchOne(db, sql: "select (select count(*) from presupuesto) + (select count(*) from fondo) + (select count(*) from movimiento)") ?? -1
        }
        XCTAssertEqual(cuenta, 0, "### la base no quedó vacía")
        await vuelta("desde cero")

        let fondos = FondosViewModel.compartido
        await fondos.cargarSaldos()
        guard let f = fondoDePrueba() else { return XCTFail("### el fondo no bajó") }
        print("QA-BAJO-FONDO: \(f) ligaduras \(fondos.ligaduras) traspasos \(fondos.traspasos.map { ($0.de ?? "General", $0.a ?? "General", $0.monto, $0.registradoPorId ?? "-") })")
        XCTAssertTrue(f.restringido); XCTAssertEqual(f.saldoInicial, 50_000)
        XCTAssertEqual(fondos.fondoDe(categoria: "misiones"), f.id, "### la ligadura no bajó")
        XCTAssertEqual(fondos.traspasos.filter { $0.a == f.id }.map(\.monto), [10_000], "### el traspaso no bajó")
        XCTAssertNotNil(fondos.traspasos.first { $0.a == f.id }?.registradoPorId, "### bajó sin el autor")
        let saldo = fondos.saldo(f.id)
        print("QA-BAJO-SALDO: \(String(describing: saldo))")
        XCTAssertEqual(saldo?.final, 50_000 + 10_000 - 30_000, "### el saldo del fondo no cuadra tras bajar")

        let vm = PresupuestoViewModel.compartido
        vm.anio = anio
        await vm.cargar()
        print("QA-BAJO-PRES: \(String(describing: vm.presupuesto))")
        print("QA-BAJO-LINEAS: \(vm.lineas)")
        XCTAssertEqual(vm.presupuesto?.estado, .aprobado, "### el presupuesto bajó sin aprobar")
        XCTAssertEqual(vm.lineas.count, 3, "### no bajaron las tres líneas vivas")
        XCTAssertEqual(vm.presupuesto?.aprobadoLineas?.count, 3, "### la copia aprobada no bajó")
        let conFondo = vm.lineas.first { $0.fondo == f.id }
        XCTAssertEqual(conFondo?.montoAnual, 150_000)
        XCTAssertEqual(vm.lineas.first { $0.categoria == "diezmo" }?.montoAnual, 9_000_000)
        XCTAssertNil(vm.lineas.first { $0.categoria == "mantenimiento" }?.meses)
        let fila = vm.resumen(.anio).filas.first { $0.fondo == f.id }
        XCTAssertEqual(fila?.real, 30_000, "### tras bajar, P1 no ve el gasto del fondo")
        XCTAssertNotNil(vm.presupuesto(de: anio + 1), "### el presupuesto del año que viene no bajó")
    }

    // MARK: - 3. Copiar y deshacer

    @MainActor
    func test3CopiarYDeshacer() async throws {
        await vuelta("antes de copiar")
        await FondosViewModel.compartido.cargarSaldos()
        let vm = PresupuestoViewModel.compartido
        vm.anio = anio + 1
        await vm.cargar()
        let antes = vm.lineas
        print("QA-COPIA-ANTES: \(antes)")
        XCTAssertEqual(antes.count, 1, "### el año que viene no tiene su línea de misiones: correr antes test1Subir")
        XCTAssertNotNil(vm.presupuesto(de: anio), "### no está el año en curso para copiarlo")

        try await vm.copiar(de: anio, loReal: false, ajuste: 5, redondear: true)   // en %, no en fracción
        XCTAssertNotNil(vm.copiaDeshacible, "### copiar no dejó nada que deshacer")
        await vuelta("copiar")
        var srv = try await lineasSrv(anio + 1).filter { !$0.deleted }
        print("QA-SRV-COPIA: \(srv)")
        XCTAssertEqual(srv.count, 3, "### la copia no dejó tres líneas vivas en el servidor (¿duplicó misiones?)")
        let misiones = srv.first { $0.categoria == "misiones" }
        XCTAssertEqual(misiones?.uid, antes.first?.id, "### la copia no reemplazó la línea que ya había")
        XCTAssertNotEqual(misiones?.monto_anual, 240_000, "### la línea de misiones conserva la cifra de antes")
        // Con fondos creados: la línea del fondo llega al servidor con su fondo.
        XCTAssertNotNil(fondoDePrueba(), "### sin el fondo de prueba: correr antes test1Subir")
        XCTAssertEqual(misiones?.fondo, fondoDePrueba()?.id, "### la copia subió la línea del fondo sin su fondo")
        XCTAssertEqual(srv.filter { $0.fondo != nil }.count, 1, "### la copia le puso fondo a otra línea")
        XCTAssertEqual((misiones?.monto_anual ?? 1) % 1_000, 0, "### sin redondear a $10")
        XCTAssertEqual(srv.first { $0.categoria == "diezmo" }?.monto_anual, 9_450_000)
        XCTAssertEqual(srv.first { $0.categoria == "mantenimiento" }?.monto_anual, 315_000)

        try await vm.deshacerCopia()
        await vuelta("deshacer")
        srv = try await lineasSrv(anio + 1)
        print("QA-SRV-DESHECHO: \(srv)")
        let vivas = srv.filter { !$0.deleted }
        XCTAssertEqual(vivas.count, 1, "### deshacer no dio de baja en el servidor las líneas creadas")
        XCTAssertEqual(vivas.first?.uid, antes.first?.id)
        XCTAssertEqual(vivas.first?.monto_anual, 240_000, "### deshacer no devolvió la cifra de antes al servidor")
        XCTAssertEqual(vivas.first?.fondo, fondoDePrueba()?.id, "### deshacer devolvió la línea sin su fondo")
        vm.anio = anio
        await vm.cargar()
    }

    // MARK: - 4. Aprobado sin conexión

    @MainActor
    func test4AprobadoSinConexion() async throws {
        await vuelta("antes")
        let vm = PresupuestoViewModel.compartido
        let a = anio + 2
        vm.anio = a
        await vm.cargar()
        if vm.presupuesto == nil { try await vm.empezarEnBlanco() }
        await vuelta("empezar")
        let empezado = try await presupuestoSrv(a)
        XCTAssertEqual(empezado?.estado, "borrador")

        // Sin red: dos líneas y aprobar. Se aprueba escribiendo la base local
        // (como `aprobar`, pero sin su `sincronizar()` del momento, que es justo
        // lo que no hay sin conexión), y la operación del presupuesto queda la
        // más vieja de la cola, como cuando se empezó el año sin red.
        let l1 = LineaPresupuesto(tipo: .gasto, categoria: "mantenimiento", montoAnual: 120_000, orden: 0)
        var l2 = LineaPresupuesto(tipo: .ingreso, categoria: "diezmo", montoAnual: 1_200_000, orden: 1)
        l2.meses = [100_000, 100_000, 100_000, 100_000, 100_000, 100_000, 100_000, 100_000, 100_000, 100_000, 100_000, 100_000]
        for l in [l1, l2] { try await vm.guardar(l) }
        guard var p = vm.presupuesto else { return XCTFail("### sin presupuesto local") }
        p.estado = .aprobado; p.aprobadoEn = Fechas.claveDia(Date()); p.aprobadoPor = "Prueba del aparato"
        p.aprobadoLineas = vm.lineas
        try await BaseLocal.compartida.cola.write { db in
            try PresupuestoFila(p).save(db)
            try OfflineMovimientosRepository.encolarOtra(db, entidad: "presupuesto", id: p.id, operacion: .actualizar)
            try db.execute(sql: "update outbox set creadoEn = 0 where entidad = 'presupuesto' and registroId = ?",
                           arguments: [p.id])
        }
        let orden = try await BaseLocal.compartida.cola.read { db in
            try String.fetchAll(db, sql: "select entidad from outbox order by creadoEn")
        }
        print("QA-ORDEN-COLA: \(orden)")
        XCTAssertEqual(orden.first, "presupuesto", "### la prueba no armó el caso: el presupuesto no va primero")

        await vuelta("aprobado sin conexión")   // falla si algo se quedó en la cola
        let srvP = try await presupuestoSrv(a)
        let srv = try await lineasSrv(a).filter { !$0.deleted }
        print("QA-SRV-SIN-CONEXION: \(srvP?.estado ?? "-") \(srv)")
        XCTAssertEqual(srvP?.estado, "aprobado")
        XCTAssertEqual(srv.count, 2, "### la barrera rechazó las líneas que llegaron después de aprobar")
        XCTAssertEqual(srv.first { $0.uid == l2.id }?.meses, l2.meses)

        // Y lo que sí tiene que frenar: otra cifra en lo aprobado.
        do {
            try await supabase.from("presupuesto_lineas").update(["monto_anual": 999_000])
                .eq("uid", value: l1.id).execute()
            XCTFail("### el servidor dejó cambiar una cifra aprobada")
        } catch {
            print("QA-BARRERA: \(error)")
        }
        let tras = try await lineasSrv(a)
        XCTAssertEqual(tras.first { $0.uid == l1.id }?.monto_anual, 120_000, "### la cifra aprobada cambió en el servidor")
        vm.anio = anio
        await vm.cargar()
    }

    // MARK: - 9. Limpiar

    /// Da de baja lo de la 1 por el camino de la app (lápidas que suben) y
    /// devuelve el presupuesto del año en curso a como estaba el 1-nov: borrador
    /// vacío, sin copia aprobada. El del año que viene queda con `deleted`.
    @MainActor
    func test9Limpiar() async throws {
        await vuelta("antes de limpiar")
        let vm = PresupuestoViewModel.compartido
        let repo = OfflinePresupuestoRepository()
        for a in [anio, anio + 1, anio + 2] {
            vm.anio = a
            await vm.cargar()
            // Reabrir ANTES de borrar: lo aprobado ya no se edita (ni en la app
            // ni en el servidor), y borrar las líneas no haría nada.
            if vm.aprobado { try await vm.reabrir() }
            for l in vm.lineas { try await vm.eliminar(l) }
            guard var p = vm.presupuesto else { continue }
            if a == anio {
                p = vm.presupuesto ?? p
                p.estado = .borrador; p.aprobadoEn = nil; p.aprobadoPor = nil; p.acta = nil; p.aprobadoLineas = nil
                try await repo.guardar(p)
            } else {
                try await BaseLocal.compartida.cola.write { db in
                    try PresupuestoFila(p, borrado: true).save(db)
                    try OfflineMovimientosRepository.encolarOtra(db, entidad: "presupuesto", id: p.id, operacion: .actualizar)
                }
            }
        }
        vm.anio = anio
        await vm.cargar()

        let movs = OfflineMovimientosRepository()
        let ids = try await BaseLocal.compartida.cola.read { db in
            try String.fetchAll(db, sql: "select id from movimiento where registradoPor = ? and borrado = 0", arguments: [Self.marca])
        }
        for id in ids { try await movs.eliminar(id: id) }

        let fondos = FondosViewModel.compartido
        await fondos.cargarSaldos()
        if let f = fondoDePrueba() {
            for t in fondos.traspasos where t.a == f.id || t.de == f.id { try await fondos.eliminar(t) }
            try await fondos.eliminar(f)
        }
        await vuelta("limpiar")
        print("QA-LIMPIEZA: \(ids.count) movimientos dados de baja")
    }
}
