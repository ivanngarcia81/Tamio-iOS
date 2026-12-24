import Foundation
import GRDB

// MARK: - Fila local

/// La categoría personalizada tal y como vive en SQLite.
struct CategoriaCustomFila: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "categoriaCustom"

    var id: String
    var tipo: String
    var nombre: String
    var color: String
    var actualizadoEn: String?
    var borrado: Bool

    init(_ c: CategoriaCustom, actualizadoEn: String? = nil, borrado: Bool = false) {
        id = c.id
        tipo = c.tipo == .ingreso ? "ingreso" : "gasto"
        nombre = c.nombre
        color = c.color
        self.actualizadoEn = actualizadoEn
        self.borrado = borrado
    }

    var categoria: CategoriaCustom {
        CategoriaCustom(id: id,
                        tipo: tipo == "ingreso" ? .ingreso : .gasto,
                        nombre: nombre,
                        color: color)
    }
}

// MARK: - Frontera

/// Frontera de datos de las categorías que crea la iglesia.
protocol CategoriasRepository {
    func lista() async throws -> [CategoriaCustom]
    func crear(_ c: CategoriaCustom) async throws
    func actualizar(_ c: CategoriaCustom) async throws
    func eliminar(id: String) async throws
}

/// Guarda en el teléfono y encola para subir, igual que todo lo demás: crear
/// una categoría sin señal y usarla en el acto es el caso normal, no la
/// excepción.
struct OfflineCategoriasRepository: CategoriasRepository {

    private var cola: DatabaseQueue { BaseLocal.compartida.cola }

    func lista() async throws -> [CategoriaCustom] {
        try await cola.read { db in
            try CategoriaCustomFila
                .filter(Column("borrado") == false)
                .order(Column("nombre"))
                .fetchAll(db)
                .map(\.categoria)
        }
    }

    func crear(_ c: CategoriaCustom) async throws {
        try await guardar(c, operacion: .crear)
    }

    func actualizar(_ c: CategoriaCustom) async throws {
        try await guardar(c, operacion: .actualizar)
    }

    /// Borrado **lógico**, como en el resto de la app: un DELETE no se puede
    /// propagar, y los movimientos ya capturados con esa categoría siguen
    /// diciendo su nombre. Lo que desaparece es la opción de elegirla otra vez.
    func eliminar(id: String) async throws {
        try await cola.write { db in
            try db.execute(sql: """
                update categoriaCustom set borrado = 1 where id = ?
                """, arguments: [id])
            try Self.encolar(db, id: id, operacion: .eliminar)
        }
    }

    private func guardar(_ c: CategoriaCustom,
                         operacion: OperacionPendiente.Operacion) async throws {
        let fila = CategoriaCustomFila(c)
        try await cola.write { db in
            try fila.save(db)
            try Self.encolar(db, id: c.id, operacion: operacion)
        }
    }

    /// Una sola operación pendiente por categoría: al servidor le importa cómo
    /// quedó, no por cuántos cambios de nombre pasó. Un `eliminar` sí releva a
    /// lo anterior, porque después de borrarla no hay nada que actualizar.
    private static func encolar(_ db: Database, id: String,
                                operacion: OperacionPendiente.Operacion) throws {
        let previa = try OperacionPendiente
            .filter(Column("entidad") == "categoriaCustom" && Column("registroId") == id)
            .fetchOne(db)
        try OperacionPendiente
            .filter(Column("entidad") == "categoriaCustom" && Column("registroId") == id)
            .deleteAll(db)
        var op = OperacionPendiente(id: nil, entidad: "categoriaCustom",
                                    registroId: id,
                                    operacion: operacion.rawValue,
                                    creadoEn: previa?.creadoEn ?? Date().timeIntervalSince1970,
                                    intentos: 0, ultimoError: nil)
        try op.insert(db)
    }
}

/// En modo revisión no hay base que sincronizar: se recuerda en memoria para
/// poder recorrer la pantalla, crear una y verla aparecer en los formularios.
struct MockCategoriasRepository: CategoriasRepository {
    /// Estática y compartida, como el resto de mocks: si no, crear una
    /// categoría en Ajustes no se vería al abrir "Nuevo gasto".
    private static var almacen: [CategoriaCustom] = [
        CategoriaCustom(id: "mock-cafeteria", tipo: .gasto,
                        nombre: L.t("Cafetería", "Coffee bar"), color: "A44A00"),
    ]

    func lista() async throws -> [CategoriaCustom] {
        Self.almacen.sorted { $0.nombre < $1.nombre }
    }

    func crear(_ c: CategoriaCustom) async throws { Self.almacen.append(c) }

    func actualizar(_ c: CategoriaCustom) async throws {
        guard let i = Self.almacen.firstIndex(where: { $0.id == c.id }) else { return }
        Self.almacen[i] = c
    }

    func eliminar(id: String) async throws {
        Self.almacen.removeAll { $0.id == id }
    }
}

func repositorioCategorias() -> CategoriasRepository {
    ModoRevision.sinLogin ? MockCategoriasRepository() : OfflineCategoriasRepository()
}

// MARK: - Fondos

/// El fondo tal y como vive en SQLite (`v35_fondos`). Espejo de `public.fondos`.
struct FondoFila: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "fondo"

    var id: String
    var nombre: String
    var restringido: Bool
    var proposito: String?
    var saldoInicial: Int
    var orden: Int
    var activo: Bool
    var actualizadoEn: String?
    var borrado: Bool

    init(_ f: Fondo, actualizadoEn: String? = nil, borrado: Bool = false) {
        id = f.id; nombre = f.nombre; restringido = f.restringido
        proposito = f.proposito; saldoInicial = f.saldoInicial; orden = f.orden
        activo = f.activo
        self.actualizadoEn = actualizadoEn
        self.borrado = borrado
    }

    var fondo: Fondo {
        Fondo(id: id, nombre: nombre, restringido: restringido, proposito: proposito,
              saldoInicial: saldoInicial, orden: orden, activo: activo)
    }
}

/// Qué categoría lleva dinero a qué fondo. Espejo de `public.fondo_categorias`:
/// el `id` es `FondoCategoria.id(categoria:iglesia:)`, uno por categoría.
struct FondoCategoriaFila: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "fondoCategoria"

    var id: String
    var categoria: String
    var fondo: String
    var actualizadoEn: String?
    var borrado: Bool
}

/// Un traspaso entre fondos. Espejo de `public.traspasos_fondo`. La fecha es
/// la clave del día («2026-10-31») del aparato, como la de un corte.
struct TraspasoFondoFila: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "traspasoFondo"

    var id: String
    var fecha: String
    var deFondo: String?
    var aFondo: String?
    var monto: Int
    var motivo: String?
    var acta: String?
    var registradoPor: String?
    var registradoPorId: String?
    var creadoEn: String?
    var actualizadoEn: String?
    var borrado: Bool

    init(_ t: TraspasoFondo, actualizadoEn: String? = nil, borrado: Bool = false) {
        id = t.id; fecha = Fechas.claveDia(t.fecha); deFondo = t.de; aFondo = t.a
        monto = t.monto; motivo = t.motivo; acta = t.acta
        registradoPor = t.registradoPor; registradoPorId = t.registradoPorId
        creadoEn = t.creadoEn
        self.actualizadoEn = actualizadoEn
        self.borrado = borrado
    }

    var traspaso: TraspasoFondo {
        TraspasoFondo(id: id,
                      fecha: Fechas.inicioDeDiaDeClave(fecha) ?? Date(timeIntervalSince1970: 0),
                      de: deFondo, a: aFondo, monto: monto, motivo: motivo, acta: acta,
                      registradoPor: registradoPor, registradoPorId: registradoPorId,
                      creadoEn: creadoEn)
    }
}

/// Frontera de datos de los fondos, sus categorías y sus traspasos.
protocol FondosRepository {
    /// Los vivos, archivados incluidos: los reportes los necesitan.
    func fondos() async throws -> [Fondo]
    func guardar(_ f: Fondo) async throws
    /// Borrado lógico. Quien llama decide si se puede (sin movimientos).
    func eliminar(fondo id: String) async throws
    func ligaduras() async throws -> [FondoCategoria]
    /// Liga la categoría a un fondo, o la desliga con `nil`.
    func ligar(categoria: String, a fondo: String?) async throws
    func traspasos() async throws -> [TraspasoFondo]
    func guardar(_ t: TraspasoFondo) async throws
    func eliminar(traspaso id: String) async throws
}

/// Guarda en el aparato y encola, como las categorías: crear un fondo sin señal
/// y capturar en él en el acto es el caso normal.
struct OfflineFondosRepository: FondosRepository {

    private var cola: DatabaseQueue { BaseLocal.compartida.cola }

    func fondos() async throws -> [Fondo] {
        try await cola.read { db in
            try FondoFila.filter(Column("borrado") == false)
                .order(Column("orden"), Column("nombre"))
                .fetchAll(db).map(\.fondo)
        }
    }

    func guardar(_ f: Fondo) async throws {
        try await cola.write { db in
            let vivo = try FondoFila.fetchOne(db, key: f.id)
            try FondoFila(f, actualizadoEn: vivo?.actualizadoEn).save(db)
            try OfflineMovimientosRepository.encolarOtra(db, entidad: "fondo", id: f.id,
                                                         operacion: vivo == nil ? .crear : .actualizar)
        }
    }

    func eliminar(fondo id: String) async throws {
        try await cola.write { db in
            try db.execute(sql: "update fondo set borrado = 1 where id = ?", arguments: [id])
            try OfflineMovimientosRepository.encolarOtra(db, entidad: "fondo", id: id, operacion: .eliminar)
        }
    }

    func ligaduras() async throws -> [FondoCategoria] {
        try await cola.read { db in
            try FondoCategoriaFila.filter(Column("borrado") == false).fetchAll(db)
                .map { FondoCategoria(categoria: $0.categoria, fondo: $0.fondo) }
        }
    }

    func ligar(categoria: String, a fondo: String?) async throws {
        let id = FondoCategoria.id(categoria: categoria, iglesia: churchIdActivo)
        try await cola.write { db in
            let previa = try FondoCategoriaFila.fetchOne(db, key: id)
            if let fondo {
                try FondoCategoriaFila(id: id, categoria: categoria, fondo: fondo,
                                       actualizadoEn: previa?.actualizadoEn, borrado: false).save(db)
            } else if var previa {
                // Desligar es la lápida de la misma fila: la fila del servidor
                // sigue siendo una por categoría.
                previa.borrado = true
                try previa.update(db)
            } else {
                return
            }
            try OfflineMovimientosRepository.encolarOtra(db, entidad: "fondoCategoria", id: id,
                                                         operacion: previa == nil ? .crear : .actualizar)
        }
    }

    func traspasos() async throws -> [TraspasoFondo] {
        try await cola.read { db in
            try TraspasoFondoFila.filter(Column("borrado") == false)
                .order(Column("fecha").desc).fetchAll(db).map(\.traspaso)
        }
    }

    func guardar(_ t: TraspasoFondo) async throws {
        try await cola.write { db in
            let vivo = try TraspasoFondoFila.fetchOne(db, key: t.id)
            var fila = TraspasoFondoFila(t, actualizadoEn: vivo?.actualizadoEn)
            // Quién y cuándo los pone el servidor y no cambian: lo que ya bajó
            // se conserva aunque el modelo venga sin ellos.
            fila.registradoPorId = vivo?.registradoPorId ?? fila.registradoPorId
            fila.creadoEn = vivo?.creadoEn ?? fila.creadoEn
            try fila.save(db)
            try OfflineMovimientosRepository.encolarOtra(db, entidad: "traspasoFondo", id: t.id,
                                                         operacion: vivo == nil ? .crear : .actualizar)
        }
    }

    func eliminar(traspaso id: String) async throws {
        try await cola.write { db in
            try db.execute(sql: "update traspasoFondo set borrado = 1 where id = ?", arguments: [id])
            try OfflineMovimientosRepository.encolarOtra(db, entidad: "traspasoFondo", id: id, operacion: .eliminar)
        }
    }
}

/// En la maqueta, en memoria, como las categorías. Empieza sin fondos: una
/// iglesia que no los crea no ve nada nuevo, y la maqueta es esa iglesia.
struct MockFondosRepository: FondosRepository {
    /// Solo con `-modoRevision.cierre`: los fondos y el traspaso de C12e y f.
    private static var almacen: [Fondo] = ModoRevision.casoDeCierre == nil ? [] : [
        Fondo(id: "construccion", nombre: L.t("Construcción", "Building"), restringido: true, saldoInicial: 3_200_00, orden: 1),
        Fondo(id: "misiones", nombre: L.t("Misiones", "Missions"), restringido: true, saldoInicial: 1_500_00, orden: 2),
        Fondo(id: "benevolencia", nombre: L.t("Benevolencia", "Benevolence"), restringido: true, saldoInicial: 900_00, orden: 3),
    ]
    private static var ligadas: [String: String] = [:]
    private static var historial: [TraspasoFondo] = ModoRevision.casoDeCierre == nil ? [] : [
        TraspasoFondo(id: "oct", fecha: Fechas.desdeISO("2026-10-18T17:00:00Z")!, de: nil, a: "misiones", monto: 300_00,
                      motivo: L.t("Campaña de octubre", "October campaign"), registradoPor: "Ruth Garza"),
    ]

    func fondos() async throws -> [Fondo] {
        Self.almacen.sorted { ($0.orden, $0.nombre) < ($1.orden, $1.nombre) }
    }

    func guardar(_ f: Fondo) async throws {
        Self.almacen.removeAll { $0.id == f.id }
        Self.almacen.append(f)
    }

    func eliminar(fondo id: String) async throws { Self.almacen.removeAll { $0.id == id } }

    func ligaduras() async throws -> [FondoCategoria] {
        Self.ligadas.map { FondoCategoria(categoria: $0.key, fondo: $0.value) }
    }

    func ligar(categoria: String, a fondo: String?) async throws { Self.ligadas[categoria] = fondo }

    func traspasos() async throws -> [TraspasoFondo] { Self.historial.sorted { $0.fecha > $1.fecha } }

    func guardar(_ t: TraspasoFondo) async throws {
        Self.historial.removeAll { $0.id == t.id }
        Self.historial.append(t)
    }

    func eliminar(traspaso id: String) async throws { Self.historial.removeAll { $0.id == id } }
}

func repositorioFondos() -> FondosRepository {
    ModoRevision.sinLogin ? MockFondosRepository() : OfflineFondosRepository()
}
