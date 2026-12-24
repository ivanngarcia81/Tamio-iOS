import Foundation
import GRDB

protocol RegistroRepository {
    func apuntes() async -> [Apunte]
    /// Añade un apunte. Se llamaba `escribirNota` y solo lo usaba la hoja de
    /// notas; el nombre estrechaba lo que es: una bitácora donde también caen
    /// los sucesos que la app anota sola.
    func anotar(_ apunte: Apunte) async
}

/// **Anota un suceso. Lo llaman las funciones que hacen la cosa, no la
/// interfaz** — igual que en el web, y por la misma razón: si lo llamara la
/// pantalla, el mismo cambio hecho desde otro sitio no dejaría rastro.
///
/// **Nunca lanza y nunca estorba.** Un registro que falla no puede impedir que
/// se emita una carta o se cierre un acta: la operación es lo importante y el
/// apunte es su sombra. Por eso no devuelve nada y por eso el repositorio de
/// abajo se traga sus errores.
@MainActor
func anotarSuceso(_ tipo: TipoSuceso, _ datos: [String: String]) async {
    // **Desde qué aparato** (handoff 7, 4n: «Dispositivo iPad»). Va como
    // clave —`iphone`, `ipad`, `mac`— y la pantalla la traduce. Los apuntes
    // del web y los de antes no la llevan, y su ficha no la enseña.
    var datos = datos
    if datos["dispositivo"] == nil { datos["dispositivo"] = Apunte.dispositivoActual }
    await repositorioRegistro().anotar(
        Apunte(id: UUID().uuidString, tipo: tipo, datos: datos,
               // Sin sesión no hay nombre: un apunte sin autor no sirve para
               // una auditoría, pero uno que dice "sin identificar" al menos
               // dice cuándo pasó.
               autor: autorActual.isEmpty ? L.t("Sin identificar", "Unidentified") : autorActual,
               creadoEn: Date()))
}

/// **La maqueta, con instantes en vez de "HOY" escrito.** La semilla llevaba
/// `hora`, `grupo` y `fecha` como texto —"12:40", "HOY", "Hoy · 30 de agosto"—,
/// así que al día siguiente los apuntes seguían diciendo HOY y la fecha se
/// quedó clavada en agosto. Ahora se colocan a partir de ahora mismo y la
/// pantalla los agrupa sola.
struct MockRegistroRepository: RegistroRepository {
    nonisolated(unsafe) private static var almacen: [Apunte] = semilla

    func apuntes() async -> [Apunte] {
        try? await Task.sleep(nanoseconds: 120_000_000)
        return Self.almacen.sorted { $0.creadoEn > $1.creadoEn }
    }

    func anotar(_ apunte: Apunte) async {
        Self.almacen.insert(apunte, at: 0)
    }

    /// C19, solo con `-modoRevision.cierre`: lo que escribe el servidor.
    private static var delCierre: [Apunte] {
        guard ModoRevision.casoDeCierre != nil else { return [] }
        func el(_ dia: String, _ tipo: TipoSuceso, _ autor: String, _ aparato: String, _ extra: [String: String]) -> Apunte {
            Apunte(id: "cierre-" + dia, tipo: tipo, datos: ["periodo": "2026-10", "dispositivo": aparato].merging(extra) { $1 },
                   autor: autor, creadoEn: Fechas.desdeISO(dia + ":00-05:00")!)
        }
        let motivo = L.t("Un diezmo estaba en otra categoría", "A tithe was in the wrong category")
        let falta = L.t("Falta el comprobante de Ferretería El Clavo", "The Ferretería El Clavo receipt is missing")
        return [
            el("2026-11-09T18:40", .mesFirmado, "Iván García", "mac", ["version": "2"]),
            el("2026-11-09T10:12", .mesVueltoACerrar, "Ruth Garza", "ipad", ["version": "2", "total": "1417925"]),
            el("2026-11-08T16:05", .mesReabierto, "Iván García", "iphone", ["version": "1", "nota": motivo]),
            el("2026-11-05T18:40", .mesFirmado, "Iván García", "iphone", ["version": "1"]),
            el("2026-11-05T10:12", .mesCerrado, "Ruth Garza", "iphone", ["version": "1", "total": "1417925"]),
            el("2026-11-04T20:15", .mesDevuelto, "Iván García", "iphone", ["version": "1", "nota": falta]),
            el("2026-10-05T11:30", .mesUnaFirma, "Ruth Garza", "iphone", ["periodo": "2026-09", "version": "1", "total": "1276590"]),
        ]
    }

    /// Cuántas horas atrás va cada apunte. Se leen como los del handoff —cinco
    /// hoy, cuatro ayer, el resto atrás— sin depender de qué día se mire.
    private static var semilla: [Apunte] {
        func hace(_ horas: Double, _ tipo: TipoSuceso, _ datos: [String: String],
                  autor: String = "Tamio", cuerpo: String = "") -> Apunte {
            Apunte(id: UUID().uuidString, tipo: tipo, datos: datos, cuerpo: cuerpo,
                   autor: autor,
                   creadoEn: Date().addingTimeInterval(-horas * 3600))
        }
        return delCierre + [
            // Hoy
            hace(1,  .nota, [:], autor: "Rocío Ibarra",
                 cuerpo: L.t("El pastor pidió que el corte del domingo se deposite el lunes temprano: en la tarde cierran la sucursal.",
                             "The pastor asked to deposit Sunday's batch early Monday: the branch closes in the afternoon.")),
            hace(3,  .corteDepositado, ["corte": L.t("Domingo 23 de agosto", "Sunday Aug 23")]),
            hace(4,  .segundaFirma,    ["corte": L.t("Domingo 23 de agosto", "Sunday Aug 23"),
                                        "firmante": "Marta Solís", "modo": "conteo"]),
            hace(5,  .cartaEmitida,    ["folio": "CAR-2026-0031", "destinatario": "Javier Medina Rojas"]),
            hace(6,  .corteEntregado,  ["corte": L.t("Domingo 23 de agosto", "Sunday Aug 23"),
                                        "movimientos": "18"]),
            // Ayer
            hace(26, .descuadre,       ["corte": L.t("Miércoles 19 de agosto", "Wednesday Aug 19"),
                                        "contado": "$4,180.00"]),
            hace(28, .estadoMiembro,   ["nombre": "Ana Lucía Torres",
                                        "de": "visitante", "a": "activo"]),
            hace(30, .actaCerrada,     ["folio": "2026-07"]),
            hace(32, .nota, [:], autor: "Rocío Ibarra",
                 cuerpo: L.t("Falta la firma del pastor en el acta de julio; se la llevo el domingo.",
                             "The pastor's signature is missing on July's minutes; I'll take it to him Sunday.")),
            // Antes
            // Con las claves que escriben el web y la app: la maqueta llevaba
            // las viejas y sin `concepto`, así que enseñaba «—» (QA, 12-oct).
            hace(54, .movEliminado,    ["folio": "ING-2026-0184", "monto": "$1,200.00",
                                        "concepto": L.t("Ofrenda de misiones", "Missions offering")]),
            hace(56, .bajaMiembro,     ["nombre": "Rosa Elena Vega",
                                        "motivo": "traslado"]),
            hace(78, .corteDepositado, ["corte": L.t("Domingo 16 de agosto", "Sunday Aug 16")]),
            hace(80, .corteEntregado,  ["corte": L.t("Domingo 16 de agosto", "Sunday Aug 16"),
                                        "movimientos": "21"]),
        ]
    }
}

/// El registro de verdad: tabla `registro` de la base local, y de ahí a
/// `public.registro` por el motor de sincronización.
struct OfflineRegistroRepository: RegistroRepository {

    private var cola: DatabaseQueue { BaseLocal.compartida.cola }

    func apuntes() async -> [Apunte] {
        (try? await cola.read { db in
            try ApunteFila
                .filter(Column("borrado") == false)
                .order(Column("creadoEn").desc)
                // Una bitácora crece sin parar y la pantalla enseña lo
                // reciente: traerla entera solo para descartarla es trabajo
                // que se nota en un teléfono viejo.
                .limit(500)
                .fetchAll(db)
                .map(Self.aApunte)
        })?
        // **Y otra vez por el instante, ya leído.** El `order` de arriba es
        // sobre el TEXTO, y el web escribe `2026-10-12 19:14:00` donde iOS
        // escribe `2026-10-12T23:14:00Z`: el espacio va antes que la `T`, así
        // que cada día todos los apuntes de iOS salían encima de los del web
        // sin mirar la hora. El Mac ya reordenaba por fecha (QA, 12-oct).
        .sorted { $0.creadoEn > $1.creadoEn } ?? []
    }

    func anotar(_ apunte: Apunte) async {
        try? await cola.write { db in
            try Self.aFila(apunte).save(db)
            try Self.encolar(db, id: apunte.id, operacion: .crear)
        }
    }

    // MARK: - Traducción

    static func aApunte(_ f: ApunteFila) -> Apunte {
        Apunte(id: f.id,
               tipo: TipoSuceso(clave: f.tipo),
               datos: Self.datos(f.datos),
               cuerpo: f.cuerpo,
               autor: f.quien,
               creadoEn: Fechas.desdeISO(f.creadoEn) ?? Date(),
               area: ApunteArea(clave: f.area))
    }

    static func aFila(_ a: Apunte) -> ApunteFila {
        ApunteFila(id: a.id,
                   tipo: a.tipo.rawValue,
                   // Es la columna por la que el web decide quién ve qué:
                   // una consulta no puede depender de que el lector sepa
                   // derivarla del tipo.
                   area: a.area.rawValue,
                   datos: Self.json(a.datos),
                   cuerpo: a.cuerpo,
                   quien: a.autor,
                   creadoEn: Fechas.iso(a.creadoEn),
                   actualizadoEn: nil,
                   borrado: false)
    }

    /// Las piezas del texto. Lo que llegue ilegible se lee como vacío: un
    /// apunte con los datos rotos enseña guiones, pero la bitácora abre.
    ///
    /// **No todo lo que escribe el web son cadenas.** `corteEntregado` guarda
    /// `movimientos` como NÚMERO —`txIds.length`—, y un `decode([String: String])`
    /// no falla en esa clave: falla en el objeto entero y devuelve vacío, así
    /// que el apunte se quedaba en guiones de punta a punta. Se lee suelto y
    /// cada valor se pasa a texto.
    static func datos(_ json: String) -> [String: String] {
        guard let d = json.data(using: .utf8),
              let objeto = try? JSONSerialization.jsonObject(with: d) as? [String: Any]
        else { return [:] }
        return objeto.reduce(into: [:]) { acc, par in
            switch par.value {
            case let s as String: acc[par.key] = s
            case let n as NSNumber: acc[par.key] = n.stringValue
            case is NSNull: break
            default: acc[par.key] = String(describing: par.value)
            }
        }
    }

    static func json(_ v: [String: String]) -> String {
        guard let d = try? JSONEncoder().encode(v),
              let s = String(data: d, encoding: .utf8) else { return "{}" }
        return s
    }

    private static func encolar(_ db: Database, id: String,
                                operacion: OperacionPendiente.Operacion) throws {
        let previa = try OperacionPendiente
            .filter(Column("entidad") == "apunte" && Column("registroId") == id)
            .fetchOne(db)
        try OperacionPendiente
            .filter(Column("entidad") == "apunte" && Column("registroId") == id)
            .deleteAll(db)
        var nueva = OperacionPendiente(id: nil, entidad: "apunte", registroId: id,
                                       operacion: operacion.rawValue,
                                       creadoEn: previa?.creadoEn ?? Date().timeIntervalSince1970,
                                       intentos: 0, ultimoError: nil)
        try nueva.insert(db)
    }
}

/// Maqueta sin sesión, base con ella.
func repositorioRegistro() -> RegistroRepository {
    ModoRevision.sinLogin ? MockRegistroRepository() : OfflineRegistroRepository()
}
