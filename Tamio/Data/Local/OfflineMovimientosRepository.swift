import Foundation
import GRDB

/// `MovimientosRepository` que trabaja contra la base del teléfono y deja los
/// cambios en la cola de salida. Nunca toca la red: de eso se encarga
/// `MotorSincronizacion`, que corre aparte.
///
/// Que la escritura no espere al servidor es justo el punto: el tesorero
/// captura el sobre en el templo, con señal o sin ella, y la app se ocupa
/// después.
struct OfflineMovimientosRepository: MovimientosRepository {

    private var cola: DatabaseQueue { BaseLocal.compartida.cola }

    /// **Lo que el servidor apuntó de UN movimiento**, para su ficha: altas,
    /// ediciones, aprobaciones, comprobantes, bajas. Síncrono, como
    /// `corteDelMovimiento`: es una consulta por índice y la ficha la pide al
    /// abrirse. Vacío sin base (la maqueta) o si aún no ha bajado nada.
    static func historial(de movimientoId: String) -> [EventoMovimiento] {
        let filas = (try? BaseLocal.compartida.cola.read { db in
            try MovimientoHistorialFila
                .filter(Column("movimientoId") == movimientoId)
                .order(Column("cuando"))
                .fetchAll(db)
        }) ?? []
        return filas.map(\.evento)
    }

    func lista(tipo: TipoMovimiento) async throws -> [Movimiento] {
        let tipoStr = tipo == .ingreso ? "ingreso" : "gasto"
        return try await cola.read { db in
            try MovimientoFila
                .filter(Column("tipo") == tipoStr && Column("borrado") == false
                        // Un devuelto se conserva pero no cuenta en el mes.
                        && Column("estadoRevision") != EstadoRevision.rechazado.rawValue)
                .order(Column("fecha").desc)
                .fetchAll(db)
                .map(\.movimiento)
                // `sinDepositar` se resuelve aquí, contra la tabla puente: es
                // una AUSENCIA —que ningún corte depositado lo reclame—, no un
                // campo del movimiento. La columna local existe por espejo del
                // esquema, pero su valor guardado no manda.
                .map { m in
                    var m = m
                    m.sinDepositar = (try? OfflineDepositosRepository.sinDepositar(m.id, db)) ?? true
                    m.incluidoEnCorte = (try? OfflineDepositosRepository.enAlgunCorte(m.id, db)) ?? false
                    return m
                }
        }
    }

    func porId(_ id: String) async throws -> Movimiento? {
        try await cola.read { db in
            try MovimientoFila.fetchOne(db, key: id)?.movimiento
        }
    }

    func crear(_ m: Movimiento) async throws {
        var nuevo = m
        // El id se genera aquí, no en el servidor: sin eso no se podría crear
        // nada sin red, ni referenciarlo hasta que llegara la respuesta.
        if nuevo.id.isEmpty { nuevo.id = UUID().uuidString }
        let seq = try await siguienteFolioLocal(tipo: nuevo.tipo)
        nuevo.folio = String(seq)

        // Copia inmutable antes del closure: capturar la `var` es un error en
        // Swift 6, no solo un aviso.
        let aInsertar = nuevo
        try await cola.write { db in
            try MovimientoFila(aInsertar, folioProvisional: true).insert(db)
            try Self.encolar(db, id: aInsertar.id, operacion: .crear)
        }
    }

    func actualizar(_ m: Movimiento) async throws {
        try await cola.write { db in
            guard let actual = try MovimientoFila.fetchOne(db, key: m.id) else { return }
            // El folio y su condición de provisional no los decide la pantalla.
            var fila = MovimientoFila(m,
                                      folioProvisional: actual.folioProvisional,
                                      actualizadoEn: actual.actualizadoEn)
            fila.folio = actual.folio
            fila.folioSeq = actual.folioSeq
            // La marca de importación tampoco: nace con el movimiento.
            fila.importacion = actual.importacion
            try fila.update(db)
            try Self.encolar(db, id: m.id, operacion: .actualizar)
        }
    }

    /// **Dar de baja un movimiento es el único acto que hace desaparecer
    /// dinero de las cuentas**, y por eso es el que más falta hace en el
    /// registro. Lo dice así el web, que lo anota desde `deleteTx`.
    func eliminar(id: String) async throws {
        // La fila se devuelve para componer el apunte FUERA de la escritura:
        // dentro no se puede esperar, y el registro guarda copias y no
        // referencias — dentro de un mes este movimiento ya no se consulta y
        // el apunte tiene que seguir diciendo cuál era.
        let dadoDeBaja: MovimientoFila? = try await cola.write { db in
            guard var fila = try MovimientoFila.fetchOne(db, key: id),
                  // Solo al CRUZAR el umbral: borrar dos veces lo ya borrado no
                  // hace desaparecer el dinero dos veces.
                  !fila.borrado else { return nil }
            // Borrado lógico, igual que en Supabase: así el borrado se puede
            // propagar. Un DELETE de verdad no se puede sincronizar.
            fila.borrado = true
            try fila.update(db)
            try Self.encolar(db, id: id, operacion: .eliminar)
            return fila
        }
        guard let m = dadoDeBaja else { return }
        await anotarSuceso(.movEliminado, [
            // `concepto` es lo que en iOS se llama `nota`; sin ella, la
            // categoría, que es lo que enseña la lista. Un apunte que dijera
            // «—» no serviría para encontrar qué se borró.
            "concepto": (m.nota?.isEmpty == false ? m.nota! : m.categoriaCompleta),
            "monto": "\(Money.fmt(m.monto)) \(Money.codigo)",
            // El folio COMO SE ENSEÑA: uno capturado en el teléfono y aún sin
            // subir lleva el suyo provisional ("P-3"), y ese es el que la
            // persona tiene delante. El apunte tiene que decir el mismo número
            // que la pantalla de la que se borró.
            "folio": m.movimiento.folio,
            // Ingreso o gasto: el Registro del iPad lo dice bajo el concepto
            // (handoff 7, 4n). Clave, no texto, para leerlo en los dos idiomas.
            "tipoMovimiento": m.tipo])
    }

    /// **Deshacer una importación de un golpe.** Da de baja todo lo que entró
    /// con ella, y el corte depositado que reclamaba sus ingresos, en una sola
    /// escritura. No pasa por `eliminar` a propósito: cada baja dejaría su
    /// apunte en el Registro, y deshacer un archivo de 300 filas son 300
    /// alertas rojas de «movimiento eliminado». Quien llama deja UNO que lo
    /// resume. Devuelve cuántos y cuánto.
    func darDeBajaImportacion(_ importacion: String) async throws -> (cuantos: Int, total: Centavos) {
        try await cola.write { db in
            let filas = try MovimientoFila
                .filter(Column("importacion") == importacion && Column("borrado") == false)
                .fetchAll(db)
            let cortes = try String.fetchAll(db, sql: """
                select distinct cm.corteId from corteMovimiento cm
                join movimiento m on m.id = cm.movimientoId
                where m.importacion = ? and cm.borrado = 0
                """, arguments: [importacion])
            for var fila in filas {
                fila.borrado = true
                try fila.update(db)
                try Self.encolar(db, id: fila.id, operacion: .eliminar)
            }
            // El corte solo si no reclama nada más que lo importado: si alguien
            // le metió después un ingreso suyo, el corte se queda.
            for corteId in cortes {
                let ajenos = try Int.fetchOne(db, sql: """
                    select count(*) from corteMovimiento cm
                    join movimiento m on m.id = cm.movimientoId
                    where cm.corteId = ? and cm.borrado = 0 and m.borrado = 0
                    """, arguments: [corteId]) ?? 0
                guard ajenos == 0 else { continue }
                try db.execute(sql: "update corte set borrado = 1 where id = ?", arguments: [corteId])
                try Self.encolarOtra(db, entidad: "corte", id: corteId, operacion: .eliminar)
            }
            return (filas.count, filas.reduce(0) { $0 + $1.monto })
        }
    }

    /// `encolar` para otra entidad, con la misma regla: se releva la operación
    /// anterior conservando su `creadoEn`, y un alta sin subir sigue siendo
    /// alta si solo se edita.
    static func encolarOtra(_ db: Database, entidad: String, id: String,
                            operacion: OperacionPendiente.Operacion) throws {
        let previa = try OperacionPendiente
            .filter(Column("entidad") == entidad && Column("registroId") == id)
            .fetchOne(db)
        let efectiva: OperacionPendiente.Operacion =
            previa?.operacion == OperacionPendiente.Operacion.crear.rawValue && operacion == .actualizar
            ? .crear : operacion
        try OperacionPendiente
            .filter(Column("entidad") == entidad && Column("registroId") == id)
            .deleteAll(db)
        var nueva = OperacionPendiente(id: nil, entidad: entidad, registroId: id,
                                       operacion: efectiva.rawValue,
                                       creadoEn: previa?.creadoEn ?? Date().timeIntervalSince1970,
                                       intentos: 0, ultimoError: nil)
        try nueva.insert(db)
    }

    /// Vista previa para la hoja de captura.
    func siguienteFolio(tipo: TipoMovimiento) async -> String {
        guard let seq = try? await siguienteFolioLocal(tipo: tipo) else { return "" }
        return "P-\(seq)"
    }

    // MARK: - Privado

    /// Numeración local provisional. No pretende coincidir con la del
    /// servidor: solo distingue un movimiento de otro hasta que el contador
    /// de Supabase le dé su folio definitivo al sincronizar.
    private func siguienteFolioLocal(tipo: TipoMovimiento) async throws -> Int {
        let tipoStr = tipo == .ingreso ? "ingreso" : "gasto"
        return try await cola.read { db in
            // `fetchOne` ya devuelve `Int?`; el `?? 0` de la consulta lo dejaba
            // en `Int`, así que el segundo `??` no se ejecutaba nunca. Sin
            // tabla vacía se notaba poco, pero era el caso que pretendía cubrir.
            let maximo = try Int.fetchOne(db, sql: """
                select max(folioSeq) from movimiento where tipo = ?
                """, arguments: [tipoStr])
            return (maximo ?? 0) + 1
        }
    }

    /// Deja constancia de que este registro tiene algo que subir.
    ///
    /// Si ya había una operación pendiente para el mismo registro se sustituye:
    /// al servidor le da igual por cuántas ediciones haya pasado, solo importa
    /// cómo quedó. La excepción es un borrado sobre algo que aún no se ha
    /// creado allí, que se resuelve al subir.
    private static func encolar(_ db: Database, id: String,
                                operacion: OperacionPendiente.Operacion) throws {
        let previa = try OperacionPendiente
            .filter(Column("entidad") == "movimiento" && Column("registroId") == id)
            .fetchOne(db)

        // Un alta que todavía no ha salido sigue siendo un alta aunque se edite.
        let efectiva: OperacionPendiente.Operacion
        if previa?.operacion == OperacionPendiente.Operacion.crear.rawValue,
           operacion == .actualizar {
            efectiva = .crear
        } else {
            efectiva = operacion
        }

        try OperacionPendiente
            .filter(Column("entidad") == "movimiento" && Column("registroId") == id)
            .deleteAll(db)

        var nueva = OperacionPendiente(id: nil, entidad: "movimiento", registroId: id,
                                       operacion: efectiva.rawValue,
                                       creadoEn: previa?.creadoEn ?? Date().timeIntervalSince1970,
                                       intentos: 0, ultimoError: nil)
        try nueva.insert(db)
    }
}
