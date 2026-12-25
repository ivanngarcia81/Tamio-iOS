import Foundation
import GRDB

/// `DepositosRepository` contra la base del teléfono, con los cambios en la
/// cola de salida. Nunca toca la red: de eso se encarga `MotorSincronizacion`.
///
/// **El corte se resuelve con un JOIN, no con una copia.** `corte` guarda el
/// sobre y `corteMovimiento` guarda a qué apunta; los importes salen de sumar
/// los movimientos de verdad. Es la misma forma que tienen `cortes` y
/// `corte_movimientos` en Supabase, y el mismo cálculo que hacía `PuenteCortes`
/// en memoria.
struct OfflineDepositosRepository: DepositosRepository {

    private var cola: DatabaseQueue { BaseLocal.compartida.cola }

    // MARK: - Lectura

    func cortes(estado: EstadoDeposito) async throws -> [Corte] {
        let buscado = estado == .depositado ? CorteFila.depositado : CorteFila.abierto
        return try await cola.read { db in
            let filas = try CorteFila
                .filter(Column("estado") == buscado && Column("borrado") == false)
                .order(Column("fecha").desc)
                .fetchAll(db)
            let caja = try Self.efectivoEnCaja(db)
            return try filas.map { try Self.resolver($0, db, efectivoEnCaja: caja) }
        }
    }

    func movimientosLibres() async throws -> [Movimiento] {
        try await cola.read { db in
            try Self.libres(db)
        }
    }

    func cuentas() async throws -> [String] {
        // Las cuentas todavía no tienen tabla propia: su sitio es la
        // configuración de la iglesia. Mientras tanto salen de los cortes que
        // ya existen, más las que el usuario haya dado de alta en esta sesión.
        let deCortes: [String] = try await cola.read { db in
            try String.fetchAll(db, sql: """
                select distinct cuenta from corte where cuenta <> '' and borrado = 0
                """)
        }
        // Y las que el administrador nombró al asignar una cuenta del banco
        // («Key Smart Checking ••3610», con «Otro nombre…»): sin esto, en una
        // iglesia nueva no habría ninguna cuenta donde apuntar el primer corte.
        let delBanco = BancoRepository.estado().cuentasActivas
            .filter { !$0.esTarjeta }.compactMap(\.cuentaTamio)
        return Self.ordenadas(Set(deCortes + delBanco).union(Self.cuentasAltas)
            .filter { !Corte.esSinCuenta($0) })
    }

    // MARK: - Escritura

    func crear(_ corte: Corte) async throws {
        let fila = CorteFila(corte)
        try await cola.write { db in
            try fila.insert(db)
            try Self.encolar(db, entidad: "corte", id: fila.id, operacion: .crear)
        }
    }

    func actualizar(_ corte: Corte) async throws {
        let fila = CorteFila(corte)
        try await cola.write { db in
            guard let actual = try CorteFila.fetchOne(db, key: fila.id) else { return }
            var nueva = fila
            // Lo que no decide la pantalla se conserva.
            nueva.depositoId = actual.depositoId
            nueva.registradoPor = actual.registradoPor
            nueva.actualizadoEn = actual.actualizadoEn
            try nueva.update(db)
            try Self.encolar(db, entidad: "corte", id: fila.id, operacion: .actualizar)
        }
    }

    /// Crea la fila del depósito y engancha el corte. Las dos escrituras van en
    /// la MISMA transacción: un corte marcado depositado que apunte a un
    /// depósito inexistente sería peor que no haberlo cerrado.
    func registrarDeposito(corteId: String, _ deposito: DepositoBancario) async throws {
        let llegoAlBanco: [String: String]? = try await cola.write { db in
            try Self.enganchar(deposito, corteId: corteId, db)
        }
        if let foto = llegoAlBanco {
            await anotarSuceso(.corteDepositado, foto)
        }
    }

    /// Devuelve la foto del corte si acaba de cruzar el umbral.
    static func enganchar(_ deposito: DepositoBancario, corteId: String, _ db: Database) throws -> [String: String]? {
        try DepositoFila(deposito).insert(db)
        try Self.encolar(db, entidad: "deposito", id: deposito.id, operacion: .crear)

        guard var corte = try CorteFila.fetchOne(db, key: corteId) else { return nil }
        // Solo al CRUZAR el umbral: volver a registrar el depósito de un
        // corte que ya está en el banco no es llevarlo dos veces.
        let yaEstaba = corte.estado == CorteFila.depositado
        corte.estado = CorteFila.depositado
        corte.depositoId = deposito.id
        corte.fecha = deposito.fecha
        corte.periodo = deposito.periodo
        corte.descripcion = L.t("Depositado el \(Fechas.diaLegible(deposito.fecha))",
                                "Deposited \(Fechas.diaLegible(deposito.fecha))")
        try corte.update(db)
        try Self.encolar(db, entidad: "corte", id: corteId, operacion: .actualizar)
        return yaEstaba ? nil : try Self.fotoDelCorte(corte, db)
    }

    /// El recibo ya está en el bucket: se guarda la ruta y se suelta la copia
    /// local, que era solo el seguro contra quedarse sin señal.
    ///
    /// Lo llama el motor, que sube el recibo por su cuenta: por eso pasa aunque
    /// la app esté en solo lectura (`permitidaEnSoloLectura`).
    func reciboSubido(depositoId: String, comprobantePath: String) async throws {
        let local: String? = try await cola.write { db in
            guard var fila = try DepositoFila.fetchOne(db, key: depositoId) else { return nil }
            let previo = fila.archivoLocal
            fila.comprobantePath = comprobantePath
            fila.archivoLocal = nil
            try fila.update(db)
            try Self.encolar(db, entidad: "deposito", id: depositoId, operacion: .actualizar,
                             permitidaEnSoloLectura: true)
            return previo
        }
        if let local { RecibosLocales.borrar(local) }
    }

    /// **El corte es el momento en que el dinero SALE DE LA CAJA**, y eso en el
    /// teléfono no pasa al crearlo: aquí un corte nace vacío y el tesorero le va
    /// echando movimientos, mientras que en el web se crea ya con ellos dentro
    /// y por eso allí el apunte va en `crearCorte`. El equivalente honesto es la
    /// PRIMERA vez que el corte deja de estar vacío: antes de eso no ha salido
    /// nada, y un apunte que dijera «con 0 movimiento(s)» no diría nada.
    func agregarAlCorte(corteId: String, movimientoIds: [String]) async throws {
        let entregado: [String: String]? = try await cola.write { db in
            let antes = try Self.cuantosEnElCorte(corteId, db)
            for movId in movimientoIds {
                // **Un movimiento vivo pertenece a UN corte.** El índice único
                // lo impone igual que Postgres; se comprueba antes para poder
                // ignorar el duplicado en vez de reventar la escritura entera.
                let ocupado = try CorteMovimientoFila
                    .filter(Column("movimientoId") == movId && Column("borrado") == false)
                    .fetchCount(db) > 0
                if ocupado { continue }

                let fila = CorteMovimientoFila(id: UUID().uuidString,
                                               corteId: corteId,
                                               movimientoId: movId,
                                               actualizadoEn: nil,
                                               borrado: false)
                try fila.insert(db)
                try Self.encolar(db, entidad: "corteMovimiento", id: fila.id,
                                 operacion: .crear)
            }
            let ahora = try Self.cuantosEnElCorte(corteId, db)
            guard antes == 0, ahora > 0,
                  let corte = try CorteFila.fetchOne(db, key: corteId) else { return nil }
            return try Self.fotoDelCorte(corte, db)
        }
        if let foto = entregado {
            // Cuántos movimientos lleva es lo que permite mirar el apunte meses
            // después y saber si aquel domingo fue normal o raro, sin abrir
            // nada. Es la razón por la que el web lo guarda.
            await anotarSuceso(.corteEntregado, foto)
        }
    }

    func quitarDelCorte(corteId: String, movimientoId: String) async throws {
        try await cola.write { db in
            guard var fila = try CorteMovimientoFila
                .filter(Column("corteId") == corteId
                        && Column("movimientoId") == movimientoId
                        && Column("borrado") == false)
                .fetchOne(db) else { return }
            // Borrado lógico, igual que en Supabase: el movimiento vuelve a
            // quedar libre y el borrado se puede sincronizar.
            fila.borrado = true
            try fila.update(db)
            try Self.encolar(db, entidad: "corteMovimiento", id: fila.id,
                             operacion: .eliminar)
        }
    }

    func agregarCuenta(_ nombre: String) async throws {
        Self.cuentasAltas.insert(nombre)
    }

    /// La segunda firma. **Sin nombre y con conteo es un descuadre**: alguien
    /// contó, no cuadró y lo dejó anotado sin firmar. La cifra se guarda igual;
    /// borrarla dejaría el doble conteo sin servir para nada.
    func firmar(corteId: String, nombre: String?, rol: String?,
                modo: ModoSegundaFirma, conteo: Centavos?) async throws {
        let limpio = nombre?.trimmingCharacters(in: .whitespacesAndNewlines)
        let hayNombre = !(limpio?.isEmpty ?? true)
        let anotar: (TipoSuceso, [String: String])? = try await cola.write { db in
            guard var fila = try CorteFila.fetchOne(db, key: corteId) else { return nil }
            // Contra lo que había ANTES, para anotar solo al cruzar el umbral:
            // volver a guardar la misma firma —o el mismo conteo— no es firmar
            // otra vez. Se lee aquí porque abajo la fila ya está pisada.
            let firmaPrevia = fila.segundaFirma
            let conteoPrevio = fila.segundaConteo
            fila.segundaFirma = hayNombre ? limpio : nil
            fila.segundaFirmaRol = hayNombre ? rol : nil
            fila.segundaFirmaModo = modo.rawValue
            fila.segundaConteo = conteo
            // La fecha solo existe si hay firma: sin nombre no hay nada firmado.
            // ISO 8601, como lo que guarda `datetime('now')` en la app web:
            // esta columna es una marca de tiempo para el rastro, no un texto
            // que se enseñe, así que no se localiza.
            fila.segundaFirmaEn = hayNombre ? Self.selloDeTiempo() : nil
            try fila.update(db)
            try Self.encolar(db, entidad: "corte", id: corteId, operacion: .actualizar)

            if hayNombre, let quien = limpio, quien != firmaPrevia {
                return (.segundaFirma, try Self.fotoDelCorte(fila, db)
                    .merging(["firmante": quien, "modo": modo.rawValue]) { _, nuevo in nuevo })
            }
            // **Sin nombre y CON conteo es un descuadre**: alguien contó, no le
            // cuadró y lo dejó anotado sin firmar. Es el apunte más valioso de
            // los diez junto con la baja de un movimiento —dice que el efectivo
            // y lo registrado no coincidieron— y hasta hoy solo vivía en una
            // columna del corte que nadie miraba salvo abriéndolo.
            if !hayNombre, let contado = conteo, contado != conteoPrevio {
                return (.descuadre, try Self.fotoDelCorte(fila, db)
                    .merging(["contado": Money.fmt(contado)]) { _, nuevo in nuevo })
            }
            return nil
        }
        if let (tipo, datos) = anotar { await anotarSuceso(tipo, datos) }
    }

    /// Deshace la segunda firma. Para el caso honesto de haberla dado por error
    /// o de haber contado mal.
    func quitarFirma(corteId: String) async throws {
        try await cola.write { db in
            guard var fila = try CorteFila.fetchOne(db, key: corteId) else { return }
            fila.segundaFirma = nil
            fila.segundaFirmaRol = nil
            fila.segundaFirmaEn = nil
            fila.segundaFirmaModo = nil
            fila.segundaConteo = nil
            try fila.update(db)
            try Self.encolar(db, entidad: "corte", id: corteId, operacion: .actualizar)
        }
    }

    /// **Pedir (o dejar de pedir) la segunda firma de este corte.**
    ///
    /// Apagarla borra la firma que hubiera: un comprobante que dice que alguien
    /// contó el dinero no puede quedarse colgando de un corte que ya no pide
    /// que nadie lo cuente. Es la misma limpieza que hace `quitarFirma`.
    func pedirSegundaFirma(corteId: String, _ pedida: Bool) async throws {
        try await cola.write { db in
            guard var fila = try CorteFila.fetchOne(db, key: corteId) else { return }
            fila.dobleFirmaPedida = pedida
            if !pedida {
                fila.segundaFirma = nil
                fila.segundaFirmaRol = nil
                fila.segundaFirmaEn = nil
                fila.segundaFirmaModo = nil
                fila.segundaConteo = nil
            }
            try fila.update(db)
            try Self.encolar(db, entidad: "corte", id: corteId, operacion: .actualizar)
        }
    }

    // MARK: - Resolución

    /// **Cómo estaba el corte en el momento del apunte** (handoff 7, 4n): «Lo
    /// que se guardó» es una copia, no un enlace, y sigue siendo cierta aunque
    /// el corte cambie o se borre. `corteId` es lo único que enlaza, para
    /// «Abrir el corte» sin buscarlo por un título que se puede cambiar.
    ///
    /// El monto va con la moneda, igual que el de `movEliminado`. La primera
    /// firma es quien registró el corte; si no se sabe, la clave no va.
    static func fotoDelCorte(_ corte: CorteFila, _ db: Database) throws -> [String: String] {
        // **La misma cifra que enseña Depósitos** (`Corte.montoTotal`): solo
        // efectivo y cheques, que es lo que se lleva al banco. Una
        // transferencia metida en el corte cuenta como entrada, no como monto.
        let filas = try Row.fetchAll(db, sql: """
            select m.monto as monto, m.metodo as metodo
            from corteMovimiento cm
            join movimiento m on m.id = cm.movimientoId and m.borrado = 0
            where cm.corteId = ? and cm.borrado = 0
            """, arguments: [corte.id])
        let cuantos = filas.count
        let total: Int = filas.reduce(0) { suma, f in
            let clave = Catalogos.clave(deMetodo: f["metodo"] ?? "")
            return clave == .efectivo || clave == .cheque ? suma + (f["monto"] as Int? ?? 0) : suma
        }
        var datos = ["corte": corte.titulo, "corteId": corte.id,
                     "monto": "\(Money.fmt(total)) \(Money.codigo)",
                     "movimientos": String(cuantos)]
        let primera = corte.registradoPor.trimmingCharacters(in: .whitespacesAndNewlines)
        if !primera.isEmpty { datos["primeraFirma"] = primera }
        return datos
    }

    /// Cuántos movimientos vivos apunta un corte. Es el `JOIN` reducido a un
    /// número, para saber si el corte estaba vacío antes de esta escritura.
    private static func cuantosEnElCorte(_ corteId: String, _ db: Database) throws -> Int {
        try CorteMovimientoFila
            .filter(Column("corteId") == corteId && Column("borrado") == false)
            .fetchCount(db)
    }

    /// Rellena el corte con los movimientos que apunta y con el efectivo en
    /// caja. Ninguno de los dos se guarda: son el `JOIN`.
    private static func resolver(_ fila: CorteFila, _ db: Database,
                                 efectivoEnCaja: Centavos) throws -> Corte {
        var c = fila.corte
        let ids = try String.fetchAll(db, sql: """
            select movimientoId from corteMovimiento where corteId = ? and borrado = 0
            """, arguments: [fila.id])
        c.movimientos = try MovimientoFila
            .filter(ids.contains(Column("id")) && Column("borrado") == false)
            .fetchAll(db)
            .map(\.movimiento)
            .map { Self.conDeposito($0, db) }
        c.efectivoEnCaja = efectivoEnCaja
        if let dep = fila.depositoId {
            c.deposito = try DepositoFila.fetchOne(db, key: dep)?.deposito
        }
        // Los ingresos marcados por revisar que NO están en ningún corte: son
        // los que el checklist avisa que se quedan fuera del depósito.
        c.porRevisar = try Int.fetchOne(db, sql: """
            select count(*) from movimiento m
            left join corteMovimiento cm on cm.movimientoId = m.id and cm.borrado = 0
            where m.tipo = 'ingreso' and m.borrado = 0
              and m.estadoRevision = 'pendiente' and cm.id is null
            """) ?? 0
        return c
    }

    /// `sinDepositar` se resuelve al leer: es una ausencia en la tabla puente,
    /// no un campo del movimiento.
    private static func conDeposito(_ m: Movimiento, _ db: Database) -> Movimiento {
        var m = m
        m.sinDepositar = (try? Self.sinDepositar(m.id, db)) ?? true
        m.incluidoEnCorte = (try? Self.enAlgunCorte(m.id, db)) ?? false
        return m
    }

    static func sinDepositar(_ movimientoId: String, _ db: Database) throws -> Bool {
        let estado = try String.fetchOne(db, sql: """
            select c.estado from corteMovimiento cm
            join corte c on c.id = cm.corteId and c.borrado = 0
            where cm.movimientoId = ? and cm.borrado = 0
            """, arguments: [movimientoId])
        guard let estado else { return true }   // ningún corte lo reclama
        return estado != CorteFila.depositado
    }

    /// **En qué corte va cada ingreso y cuándo**, para las listas del teléfono
    /// y del iPad: «Depósito: 9 oct» o «Corte 12 oct». Movimiento → la fecha
    /// "YYYY-MM-DD" y si ese corte ya se depositó. Depositado, manda la fecha
    /// del depósito (o la del corte si no tiene fila de depósito); sin
    /// depositar, la del corte, que es cuándo se juntó el dinero.
    ///
    /// Va aparte y no como campo de `Movimiento` porque solo lo quieren las
    /// listas, y meterlo en el modelo obligaría a resolverlo en cada lectura
    /// de los dos targets.
    static func cortesDeIngresos() -> [String: (fecha: String, depositado: Bool)] {
        let filas = (try? BaseLocal.compartida.cola.read { db in
            try Row.fetchAll(db, sql: """
                select cm.movimientoId as id, c.estado as estado,
                       case when c.estado = ? then coalesce(nullif(d.fecha, ''), c.fecha)
                            else c.fecha end as fecha
                from corteMovimiento cm
                join corte c on c.id = cm.corteId and c.borrado = 0
                left join deposito d on d.id = c.depositoId and d.borrado = 0
                where cm.borrado = 0
                """, arguments: [CorteFila.depositado])
        }) ?? []
        var cortes: [String: (fecha: String, depositado: Bool)] = [:]
        for f in filas {
            if let id: String = f["id"], let fecha: String = f["fecha"], !fecha.isEmpty {
                let estado: String? = f["estado"]
                cortes[id] = (fecha, estado == CorteFila.depositado)
            }
        }
        return cortes
    }

    /// **El corte de UN movimiento, para su ficha** (handoff 7, 4i): de la
    /// ofrenda al banco hay que saber en qué corte va, cuándo, con cuántas
    /// entradas más y si ya se depositó. `nil` si ningún corte lo reclama (o
    /// en la maqueta, que no tiene base).
    struct CorteDeMovimiento: Equatable {
        let id: String
        let titulo: String
        /// "YYYY-MM-DD": la del corte.
        let fecha: String
        let depositado: Bool
        /// "YYYY-MM-DD": la de la ficha del banco, si se registró.
        let fechaDeposito: String?
        /// El depósito del corte: el efectivo llega al banco emparejado con
        /// él, no con cada ingreso.
        let depositoId: String?
        let entradas: Int
    }

    /// Si el corte sigue vivo: «Abrir el corte» del Registro solo sale si hay
    /// adónde ir.
    static func existeCorte(_ id: String) -> Bool {
        ((try? BaseLocal.compartida.cola.read { db in
            try CorteFila.filter(Column("id") == id && Column("borrado") == false).fetchCount(db)
        }) ?? 0) > 0
    }

    static func corteDelMovimiento(_ movimientoId: String) -> CorteDeMovimiento? {
        try? BaseLocal.compartida.cola.read { db -> CorteDeMovimiento? in
            guard let f = try Row.fetchOne(db, sql: """
                select c.id as id, c.titulo as titulo, c.fecha as fecha, c.estado as estado,
                       nullif(d.fecha, '') as fechaDeposito, d.id as depositoId,
                       (select count(*) from corteMovimiento x
                         join movimiento mx on mx.id = x.movimientoId and mx.borrado = 0
                         where x.corteId = c.id and x.borrado = 0) as entradas
                from corteMovimiento cm
                join corte c on c.id = cm.corteId and c.borrado = 0
                left join deposito d on d.id = c.depositoId and d.borrado = 0
                where cm.movimientoId = ? and cm.borrado = 0
                limit 1
                """, arguments: [movimientoId]) else { return nil }
            let estado: String? = f["estado"]
            return CorteDeMovimiento(id: f["id"], titulo: f["titulo"] ?? "", fecha: f["fecha"] ?? "",
                                     depositado: estado == CorteFila.depositado,
                                     fechaDeposito: f["fechaDeposito"], depositoId: f["depositoId"],
                                     entradas: f["entradas"] ?? 0)
        } ?? nil
    }

    static func enAlgunCorte(_ movimientoId: String, _ db: Database) throws -> Bool {
        try CorteMovimientoFila
            .filter(Column("movimientoId") == movimientoId && Column("borrado") == false)
            .fetchCount(db) > 0
    }

    /// Los ingresos que ningún corte reclama: lo que se puede meter en uno.
    static func libres(_ db: Database) throws -> [Movimiento] {
        try MovimientoFila.fetchAll(db, sql: """
            select m.* from movimiento m
            left join corteMovimiento cm
              on cm.movimientoId = m.id and cm.borrado = 0
            where m.tipo = 'ingreso' and m.borrado = 0 and cm.id is null
            order by m.fecha desc
            """).map(\.movimiento)
    }

    /// **El efectivo que hay en caja.** Como lo contado se deposita íntegro
    /// —nunca sale un gasto del dinero de la ofrenda—, es lo recibido en
    /// efectivo que ningún corte YA DEPOSITADO reclama.
    ///
    /// El filtro por forma de pago se hace en Swift y no en SQL a propósito: el
    /// método viaja como texto traducido y con el número pegado ("Cheque 8823",
    /// "Cash"), así que `where metodo = 'Efectivo'` fallaría con la app en
    /// inglés. `Catalogos.clave(deMetodo:)` reconoce la raíz en los dos idiomas.
    static func efectivoEnCaja(_ db: Database) throws -> Centavos {
        let filas = try MovimientoFila.fetchAll(db, sql: """
            select m.* from movimiento m
            left join corteMovimiento cm
              on cm.movimientoId = m.id and cm.borrado = 0
            left join corte c
              on c.id = cm.corteId and c.borrado = 0
            where m.tipo = 'ingreso' and m.borrado = 0
              and (c.estado is null or c.estado <> ?)
            """, arguments: [CorteFila.depositado])
        return filas.map(\.movimiento)
            .filter(\.esEfectivo)
            .reduce(0) { $0 + $1.monto }
    }

    // MARK: - Interno

    private static func selloDeTiempo() -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f.string(from: Date())
    }

    /// Cuentas dadas de alta en esta sesión. Provisional: su sitio definitivo
    /// es la configuración de la iglesia, con su propia tabla.
    private static var cuentasAltas: Set<String> = []

    private static func ordenadas(_ s: Set<String>) -> [String] {
        s.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    /// Igual que en movimientos: un alta que todavía no ha salido sigue siendo
    /// un alta aunque se edite después.
    private static func encolar(_ db: Database, entidad: String, id: String,
                                operacion: OperacionPendiente.Operacion,
                                permitidaEnSoloLectura: Bool = false) throws {
        let previa = try OperacionPendiente
            .filter(Column("entidad") == entidad && Column("registroId") == id)
            .fetchOne(db)

        let efectiva: OperacionPendiente.Operacion
        if previa?.operacion == OperacionPendiente.Operacion.crear.rawValue,
           operacion == .actualizar {
            efectiva = .crear
        } else {
            efectiva = operacion
        }

        try OperacionPendiente
            .filter(Column("entidad") == entidad && Column("registroId") == id)
            .deleteAll(db)

        var nueva = OperacionPendiente(id: nil, entidad: entidad, registroId: id,
                                       operacion: efectiva.rawValue,
                                       creadoEn: previa?.creadoEn ?? Date().timeIntervalSince1970,
                                       intentos: 0, ultimoError: nil,
                                       permitidaEnSoloLectura: permitidaEnSoloLectura)
        try nueva.insert(db)
    }
}

/// El repositorio de depósitos que usa la app: la base del teléfono, siempre.
/// En modo revisión son datos de ejemplo, porque sin sesión iniciada Supabase
/// no devolvería ni aceptaría nada que sincronizar.
func repositorioDepositos() -> DepositosRepository {
    ModoRevision.sinLogin ? MockDepositosRepository() : OfflineDepositosRepository()
}
