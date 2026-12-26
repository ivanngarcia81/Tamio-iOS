import Foundation
import GRDB

/// Un movimiento tal y como vive en SQLite. Existe aparte de `Movimiento`
/// porque la fila guarda cosas que la pantalla no conoce —si el folio es
/// provisional, la marca de tiempo del servidor, el borrado lógico— y porque
/// `Movimiento` arrastra el rastro de auditoría, que no se persiste todavía.
struct MovimientoFila: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "movimiento"

    var id: String
    var tipo: String
    var categoria: String
    var subcategoria: String?
    var persona: String?
    var folio: String
    var folioSeq: Int?
    var metodo: String
    var monto: Int
    var hora: String
    var fecha: Double
    var registradoPor: String
    var miembro: String?
    var memberUid: String?
    var aportanteNombre: String?
    var categoriaCompleta: String
    var nota: String?
    var sinDepositar: Bool
    var comprobante: String?
    var pagadoA: String?
    var rfc: String?
    var notasAuditoria: String?
    /// Los tres valores de `transactions.estado`. Era un booleano
    /// `marcadoPendiente`, y por eso "devolver al tesorero" no tenía dónde
    /// escribirse.
    var estadoRevision: String
    var incluidoEnCorte: Bool
    var darConstanciaAnual: Bool
    var repiteMensual: Bool
    /// Qué serie recurrente generó este movimiento, si lo generó alguna. Es lo
    /// que permite cambiarle el importe a toda una renta o retirarla entera.
    var recurrenteId: String?
    /// De qué importación vino (ver `Movimiento.importacion`).
    var importacion: String?
    /// De qué fondo es; null = el General (ver `Movimiento.fondo`).
    var fondo: String?
    var actualizadoEn: String?
    var folioProvisional: Bool
    var borrado: Bool

    // MARK: - Conversión

    init(_ m: Movimiento, folioProvisional: Bool = false,
         actualizadoEn: String? = nil, borrado: Bool = false) {
        id = m.id
        tipo = m.tipo == .ingreso ? "ingreso" : "gasto"
        categoria = m.categoria
        subcategoria = m.subcategoria
        persona = m.persona
        folio = m.folio
        folioSeq = Int(m.folio)
        metodo = m.metodo
        monto = m.monto
        hora = m.hora
        fecha = m.fecha.timeIntervalSince1970
        registradoPor = m.registradoPor
        miembro = m.miembro
        memberUid = m.memberUid
        aportanteNombre = m.aportanteNombre
        categoriaCompleta = m.categoriaCompleta
        nota = m.nota
        sinDepositar = m.sinDepositar
        comprobante = m.comprobante
        pagadoA = m.pagadoA
        rfc = m.rfc
        notasAuditoria = m.notasAuditoria
        estadoRevision = m.estadoRevision.rawValue
        incluidoEnCorte = m.incluidoEnCorte
        darConstanciaAnual = m.darConstanciaAnual
        repiteMensual = m.repiteMensual
        recurrenteId = m.recurrenteId
        importacion = m.importacion
        fondo = m.fondo
        self.actualizadoEn = actualizadoEn
        self.folioProvisional = folioProvisional
        self.borrado = borrado
    }

    var movimiento: Movimiento {
        Movimiento(
            id: id,
            tipo: tipo == "ingreso" ? .ingreso : .gasto,
            categoria: categoria,
            persona: persona,
            // Un folio que aún no ha pasado por el contador del servidor se
            // enseña marcado, para que nadie lo apunte como definitivo.
            folio: folioProvisional ? "P-\(folio)" : folio,
            metodo: metodo,
            monto: monto,
            hora: hora,
            fecha: Date(timeIntervalSince1970: fecha),
            registradoPor: registradoPor,
            miembro: miembro,
            categoriaCompleta: categoriaCompleta,
            nota: nota,
            sinDepositar: sinDepositar,
            comprobante: comprobante,
            auditoria: [],
            pagadoA: pagadoA,
            rfc: rfc,
            notasAuditoria: notasAuditoria,
            estadoRevision: EstadoRevision(rawValue: estadoRevision) ?? .aprobado,
            incluidoEnCorte: incluidoEnCorte,
            darConstanciaAnual: darConstanciaAnual,
            repiteMensual: repiteMensual,
            recurrenteId: recurrenteId,
            memberUid: memberUid,
            subcategoria: subcategoria,
            aportanteNombre: aportanteNombre,
            importacion: importacion,
            fondo: fondo
        )
    }
}

/// Una operación pendiente de subir.
struct OperacionPendiente: Codable, FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "outbox"

    enum Operacion: String, Codable {
        case crear, actualizar, eliminar
    }

    var id: Int64?
    var entidad: String
    var registroId: String
    var operacion: String
    /// **Cuándo entró en la cola, y no cuándo se tocó por última vez.**
    ///
    /// `subirPendientes` sube por este campo, así que es el que decide el
    /// orden. Los doce `encolar` relevan la operación anterior borrándola e
    /// insertando una nueva; si esa nueva estrenara fecha, editar algo que ya
    /// esperaba turno lo mandaría al FINAL de la cola y podría salir después de
    /// cosas que dependen de él. De ahí que cada `encolar` conserve el
    /// `creadoEn` de la operación que releva.
    ///
    /// Lo que eso rompía, con nombre y apellido: una persona dada de alta en
    /// Membresía y editada después en Tesorería son dos entidades —`miembro` y
    /// `aportante`— sobre la MISMA fila de `members`. Corregir la ficha otra
    /// vez movía el alta detrás de la edición, así que el `update` salía
    /// primero contra un `uid` que allá no existía todavía: cero filas, 204, y
    /// hasta el commit de esta semana ni siquiera un error. Después entraba el
    /// alta, con solo sus columnas, y lo que había escrito Tesorería no llegaba.
    ///
    /// Las dos excepciones son `BorradoMasivo` y `Respaldo.reencolar`, que no
    /// relevan nada: rehacen la cola entera desde cero.
    var creadoEn: Double
    var intentos: Int
    var ultimoError: String?
    /// **La excepción al candado de solo lectura.** No es columna. La pone
    /// solo el motor, para lo que sube por su cuenta —el recibo de un depósito
    /// anotado ANTES de vencer—: negarlo dejaba el archivo subido y la fila
    /// sin marcar, y se volvía a subir en cada sincronización.
    var permitidaEnSoloLectura = false

    enum CodingKeys: String, CodingKey {
        case id, entidad, registroId, operacion, creadoEn, intentos, ultimoError
    }

    /// Lo que mueve dinero y ninguna pantalla del iPhone mandaba al guardarlo.
    /// Los cortes, el presupuesto y la agenda ya lo hacen por su cuenta.
    static let subenAlGuardar: Set<String> = ["movimiento", "movimientoRecurrente", "traspasoFondo"]

    /// **La barrera de solo lectura** (`SoloLectura`). Todo lo que la app va a
    /// subir entra por aquí, en la misma transacción que su fila local: lanzar
    /// deshace las dos. La bajada del servidor no inserta en esta tabla.
    mutating func willInsert(_ db: Database) throws {
        if permitidaEnSoloLectura { return }
        if entidad == "iglesia" && SoloLectura.dejaGuardarLaIglesia { return }
        try SoloLectura.comprobar()
        #if os(iOS)
        // Al confirmarse, no antes: hasta entonces no hay nada que subir. El Mac
        // ya lo pide en cada pantalla.
        if Self.subenAlGuardar.contains(entidad) {
            db.afterNextTransaction { _ in Task { @MainActor in MotorSincronizacion.compartido.subirPronto() } }
        }
        #endif
    }

    mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }
}

// MARK: - Depósitos

/// Un corte tal y como vive en SQLite. Espejo de `cortes` de Supabase, más dos
/// campos de borrador —`periodo` y `ficha`— que allí no tienen columna porque
/// pertenecen a `depositos_bancarios`, la fila que solo nace cuando el dinero
/// llega al banco.
struct CorteFila: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "corte"

    var id: String
    var titulo: String
    var descripcion: String
    var estado: String
    var cuenta: String
    var fecha: String
    var periodo: String
    var ficha: String?
    var depositoId: String?
    var registradoPor: String
    var dobleFirmaPedida: Bool
    var segundaFirma: String?
    var segundaFirmaRol: String?
    var segundaFirmaEn: String?
    var segundaFirmaModo: String?
    var segundaConteo: Int?
    var actualizadoEn: String?
    var borrado: Bool

    /// Los estados de Supabase, que no son los de la app: allí un corte está
    /// "abierto" o "cerrado", aquí `pendiente` o `depositado`.
    static let abierto = "abierto"
    static let depositado = "depositado"

    /// Corte vacío con solo su id, para rellenarlo campo a campo al bajarlo.
    init(id: String) {
        self.id = id
        titulo = ""; descripcion = ""; estado = Self.abierto
        cuenta = ""; fecha = ""; periodo = ""
        ficha = nil; depositoId = nil; registradoPor = ""
        dobleFirmaPedida = false
        segundaFirma = nil; segundaFirmaRol = nil
        segundaFirmaEn = nil; segundaFirmaModo = nil; segundaConteo = nil
        actualizadoEn = nil; borrado = false
    }

    init(_ c: Corte, actualizadoEn: String? = nil, borrado: Bool = false) {
        id = c.id
        titulo = c.titulo
        descripcion = c.descripcion
        estado = c.estado == .depositado ? Self.depositado : Self.abierto
        cuenta = c.registro.cuenta
        fecha = c.registro.fecha
        periodo = c.registro.periodo
        // El recibo NO vive aquí: vive en el depósito, que es la fila que nace
        // al ir al banco. La columna `ficha` de la v4 se queda sin uso —era el
        // borrador de cuando el corte guardaba el nombre del archivo— y no se
        // borra porque una migración destructiva por un campo muerto no vale
        // la pena; ninguna lectura la mira.
        ficha = nil
        depositoId = nil
        registradoPor = c.registradoPor
        dobleFirmaPedida = c.dobleFirmaPedida
        segundaFirma = c.segundaFirma
        segundaFirmaRol = c.segundaFirmaRol
        segundaFirmaEn = c.segundaFirmaEn
        segundaFirmaModo = c.segundaFirmaModo
        segundaConteo = c.segundaConteo
        self.actualizadoEn = actualizadoEn
        self.borrado = borrado
    }

    /// El corte SIN sus movimientos: los resuelve el repositorio desde la tabla
    /// puente. Aquí no se guarda ninguna copia que pueda quedarse vieja.
    var corte: Corte {
        Corte(
            id: id,
            titulo: titulo,
            descripcion: descripcion,
            estado: estado == Self.depositado ? .depositado : .pendiente,
            movimientos: [],
            registro: RegistroDeposito(cuenta: cuenta, fecha: fecha, periodo: periodo),
            registradoPor: registradoPor,
            dobleFirmaPedida: dobleFirmaPedida,
            segundaFirma: segundaFirma,
            segundaFirmaRol: segundaFirmaRol,
            segundaFirmaEn: segundaFirmaEn,
            segundaFirmaModo: segundaFirmaModo,
            segundaConteo: segundaConteo
        )
    }
}

/// La tabla puente `corte_movimientos`: qué movimiento va en qué corte y nada
/// más. Sin importe, sin categoría — el dinero vive en `movimiento`.
struct CorteMovimientoFila: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "corteMovimiento"

    var id: String
    var corteId: String
    var movimientoId: String
    var actualizadoEn: String?
    var borrado: Bool
}

/// Un depósito bancario en SQLite. Espejo de `depositos_bancarios`.
struct DepositoFila: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "deposito"

    var id: String
    var fecha: String
    var periodo: String
    var monto: Int
    var cuenta: String
    var referencia: String
    var archivoLocal: String?
    var comprobantePath: String?
    var actualizadoEn: String?
    var borrado: Bool

    init(_ d: DepositoBancario, actualizadoEn: String? = nil, borrado: Bool = false) {
        id = d.id
        fecha = d.fecha
        periodo = d.periodo
        monto = d.monto
        cuenta = d.cuenta
        referencia = d.referencia
        archivoLocal = d.archivoLocal
        comprobantePath = d.comprobantePath
        self.actualizadoEn = actualizadoEn
        self.borrado = borrado
    }

    var deposito: DepositoBancario {
        DepositoBancario(id: id, fecha: fecha, periodo: periodo, monto: monto,
                         cuenta: cuenta, referencia: referencia,
                         archivoLocal: archivoLocal, comprobantePath: comprobantePath)
    }
}

// MARK: - El banco (Plaid)

/// **Solo de bajada.** Las tres tablas del banco las escribe el servidor (la
/// función `banco` y el emparejamiento automático); desde el aparato solo se
/// empareja, y eso va directo al servidor porque sin conexión no se puede
/// (lo apaga el diseño). Aquí se guardan para que la bandeja se vea sin red:
/// «Sin internet. Ves la bandeja de hace 2 h». Ver `docs/PLAID.md`.

/// Un banco conectado. Espejo de `banco_conexiones`.
struct BancoConexionFila: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "bancoConexion"

    var id: String
    var institucion: String
    /// `activa`, `pide_login` o `desconectada`.
    var estado: String
    var error: String?
    var conectadaPor: String
    /// Cuándo se habló con el banco por última vez con éxito. Es el «hace 2 h».
    var sincronizadaEn: String?
    /// `trayendo`, `inicial` o `completo`: la pantalla «Trayendo movimientos…».
    var historial: String
    /// «YYYY-MM-DD». Desde qué día trae el banco; lo anterior ya está en el saldo.
    var historiaDesde: String?
    var creadaEn: String?
    var actualizadoEn: String?
    /// El logo del banco según Plaid, PNG en base64; vacío si no tiene.
    var logo: String? = nil
    /// Su color principal («#095aa6»), para la inicial cuando no hay logo.
    var color: String? = nil
}

/// Una cuenta de ese banco. Espejo de `banco_cuentas`. Dinero en céntimos.
struct BancoCuentaFila: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "bancoCuenta"

    var id: String
    var conexionId: String
    var nombre: String
    /// Los últimos dígitos: «1234».
    var mascara: String
    /// `depository` o `credit`, como Plaid.
    var tipo: String
    /// `checking`, `savings`, `credit card`.
    var subtipo: String
    var saldoActual: Int?
    var saldoDisponible: Int?
    /// El límite de una tarjeta; con `saldoActual` da el crédito libre.
    var saldoLimite: Int?
    var saldoEn: String?
    /// A qué cuenta de Tamio va (cheques y ahorro) o a qué método de pago
    /// (tarjeta). Vacío o nulo: sin asignar, no se compara.
    var cuentaTamio: String?
    var actualizadoEn: String?

    var esTarjeta: Bool { tipo == "credit" }
}

/// Lo que dice el banco. Espejo de `banco_movimientos`. **`monto` en céntimos
/// y con el signo de Tamio: positivo = entra.**
struct BancoLineaFila: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "bancoLinea"

    var id: String
    var cuentaId: String
    /// «YYYY-MM-DD».
    var fecha: String
    var monto: Int
    /// Como lo escribe el banco: «ACH DEP 0923 CHASE».
    var nombre: String
    /// El comercio, si Plaid lo reconoce: «Home Depot».
    var comercio: String
    var pendiente: Bool
    /// `deposito`, `movimiento`, `linea` o nulo.
    var emparejadoTipo: String?
    var emparejadoId: String?
    /// `auto` o el nombre de quien lo emparejó a mano.
    var emparejadoPor: String?
    var emparejadoEn: String?
    /// El gasto de la comisión que explica la diferencia de la pareja.
    var comisionId: String?
    /// «No es de los libros».
    var ignorado: Bool
    var actualizadoEn: String?
    /// La categoría general de Plaid (`FOOD_AND_DRINK`) y la detallada. La app
    /// pinta su propio icono a partir de ella (`BancoCategoria`).
    var categoria: String? = nil
    var categoriaDetalle: String? = nil
    /// El logo del comercio (PNG de 100×100), si Plaid lo reconoce.
    var logoUrl: String? = nil

    var emparejada: Bool { emparejadoId != nil }
}

// MARK: - Movimientos recurrentes

/// Una definición recurrente en SQLite. Espejo de `movimientos_recurrentes`.
///
/// Guarda los campos del movimiento que va a generar —importe, categoría,
/// método, beneficiario— más los dos que hacen que sea una regla y no un
/// movimiento: desde qué mes se repite y hasta cuál se ha registrado ya.
struct MovimientoRecurrenteFila: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "movimientoRecurrente"

    var id: String
    var tipo: String
    var categoria: String
    var subcategoria: String?
    var nota: String?
    var monto: Int
    var metodo: String
    var pagadoA: String?
    var rfc: String?
    var dia: Int
    /// "YYYY-MM" las dos. Se comparan como texto, que es lo que ordena bien.
    var mesInicio: String
    var ultimoMesGenerado: String?
    var activo: Bool
    var fondo: String?
    var actualizadoEn: String?
    var borrado: Bool

    init(_ r: MovimientoRecurrente, actualizadoEn: String? = nil, borrado: Bool = false) {
        id = r.id
        tipo = r.tipo == .ingreso ? "ingreso" : "gasto"
        categoria = r.categoria
        subcategoria = r.subcategoria
        nota = r.nota
        monto = r.monto
        metodo = r.metodo
        pagadoA = r.pagadoA
        rfc = r.rfc
        dia = r.dia
        mesInicio = r.mesInicio
        ultimoMesGenerado = r.ultimoMesGenerado
        activo = r.activo
        fondo = r.fondo
        self.actualizadoEn = actualizadoEn
        self.borrado = borrado
    }

    var recurrente: MovimientoRecurrente {
        MovimientoRecurrente(
            id: id,
            tipo: tipo == "ingreso" ? .ingreso : .gasto,
            categoria: categoria,
            subcategoria: subcategoria,
            nota: nota,
            monto: monto,
            metodo: metodo,
            pagadoA: pagadoA,
            rfc: rfc,
            dia: dia,
            mesInicio: mesInicio,
            ultimoMesGenerado: ultimoMesGenerado,
            activo: activo,
            fondo: fondo
        )
    }
}

/// Una importación de movimientos desde un CSV. Espejo de
/// `public.importaciones` (ver `v33_importaciones`).
struct ImportacionFila: Codable, FetchableRecord, PersistableRecord, Identifiable {
    static let databaseTableName = "importacion"

    var id: String
    /// El nombre del archivo, como se eligió.
    var archivo: String
    /// Cuántos movimientos entraron.
    var movimientos: Int
    var creadaPor: String?
    /// Quién la hizo, por su id de usuario. Lo fija el servidor al subirla;
    /// aquí se pone el de la sesión para no esperar a la bajada. Es lo que
    /// decide si un tesorero sin permiso de borrar puede deshacerla.
    var creadaPorId: String?
    /// ISO 8601.
    var creadaEn: String
    /// Cuándo se deshizo (ISO 8601). Null mientras está viva.
    var deshechaEn: String?
    var actualizadoEn: String?
    var borrado: Bool
    /// Cuánto sumó al saldo de apertura (nueva − anterior), en centavos; nil
    /// si no lo tocó. Deshacer resta justo esto (`v34_importacionApertura`).
    var ajusteApertura: Centavos? = nil
}

/// Una línea del historial de un movimiento. Espejo de
/// `public.transaction_historial`, que escribe un disparador del servidor:
/// aquí solo baja (ver `v32_historialMovimiento`).
struct MovimientoHistorialFila: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "movimientoHistorial"

    var id: String
    var movimientoId: String
    var accion: String
    /// JSON tal cual llega: `{"campo": [antes, después]}`.
    var cambios: String
    var quien: String?
    /// ISO 8601, del servidor.
    var cuando: String

    var evento: EventoMovimiento {
        EventoMovimiento(accion: accion, cambios: EventoMovimiento.cambios(deJSON: cambios),
                         quien: quien, cuando: EventoMovimiento.fecha(cuando))
    }
}
