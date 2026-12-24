import Foundation
import GRDB
import Network
import Observation
import Supabase

/// **El cierre de mes** (C1–C23 de `docs/ENCARGO-CIERRE-DE-MES.md`), compartido
/// por los tres aparatos: modelo, servidor, maqueta y lógica de los pasos.
///
/// **Las cuentas las hace SOLO el servidor** (`cierre_ver`, en
/// `20261224_el_cierre_de_mes.sql`): aquí no se suma nada que decida si un mes
/// cierra. La única resta que se repite es la diferencia de C3, porque tiene
/// que moverse con cada tecla, y sale de las cifras que mandó el servidor.

// MARK: - Lo que contesta `cierre_ver`

struct ResumenCierre: Codable, Equatable {
    struct Partida: Codable, Equatable, Identifiable {
        var tipo: String
        var uid: String
        /// `deposito`, `gasto`, `ingreso`, `adelantado` o `entre_cuentas`.
        var clase: String
        var dia: String
        var monto: Centavos
        var quien: String
        var folio: String
        var metodo: String
        /// Con fecha: el banco lo vio entre el corte y el fin de mes.
        var visto: String?
        var dias: Int
        var id: String { tipo + ":" + uid + ":" + clase }
    }

    /// Una pareja que no suma lo mismo: $500.00 en Tamio, $497.00 en el banco.
    struct Anotada: Codable, Equatable {
        var linea: String
        var enTamio: Centavos
        var enBanco: Centavos
        var diferencia: Centavos
        enum CodingKeys: String, CodingKey {
            case linea, diferencia
            case enTamio = "en_tamio", enBanco = "en_banco"
        }
    }

    struct Cuenta: Codable, Equatable, Identifiable {
        var cuenta: String
        var nombre: String
        var mascara: String?
        var institucion: String?
        var tipo: String
        var sinConciliar: Bool
        var encadenada: Bool
        var desde: String
        var hasta: String
        var saldoInicial: Centavos?
        var entradas: Centavos
        var salidas: Centavos
        var saldoFinal: Centavos?
        var diferencia: Centavos?
        var sinApuntar: Int
        var anotadas: [Anotada]
        var anotadasTotal: Centavos
        var sinHistoria: Bool
        var trayendo: Bool
        var pideLogin: Bool
        var partidas: [Partida]
        var saldoLibros: Centavos?

        enum CodingKeys: String, CodingKey {
            case cuenta, nombre, mascara, institucion, tipo, encadenada, desde, hasta, entradas, salidas
            case diferencia, anotadas, trayendo, partidas
            case sinConciliar = "sin_conciliar", saldoInicial = "saldo_inicial", saldoFinal = "saldo_final"
            case sinApuntar = "sin_apuntar", anotadasTotal = "anotadas_total", sinHistoria = "sin_historia"
            case pideLogin = "pide_login", saldoLibros = "saldo_libros"
        }

        var id: String { cuenta }
        var esTarjeta: Bool { tipo == "credit" }
        var rotulo: String { (mascara ?? "").isEmpty ? nombre : "\(nombre) ••\(mascara!)" }
        /// «Cheques ••4821»: el de los títulos, donde el entero no cabe.
        var rotuloCorto: String {
            var n = nombre
            for sobra in ["Cuenta de ", "Tarjeta "] where n.hasPrefix(sobra) { n.removeFirst(sobra.count) }
            for sobra in [" account", " card"] where n.hasSuffix(sobra) { n.removeLast(sobra.count) }
            n = n.prefix(1).uppercased() + n.dropFirst()
            return (mascara ?? "").isEmpty ? n : "\(n) ••\(mascara!)"
        }
        /// En la tarjeta, lo que se debe va en positivo en pantalla (C3).
        var signo: Int { esTarjeta ? -1 : 1 }
        /// Lo que el banco dice que debería haber al corte.
        var deberia: Centavos? { saldoInicial.map { $0 + entradas + salidas } }
        /// Las que siguen sin llegar, y las que pasaron entre el corte y el 31.
        /// Lo «adelantado» (el banco lo vio en el mes y en Tamio lleva fecha
        /// posterior) también trae `visto`, y no es de después del corte.
        var pendientes: [Partida] { partidas.filter { $0.visto == nil || $0.clase == "adelantado" } }
        var hastaFinDeMes: [Partida] { partidas.filter { $0.visto != nil && $0.clase != "adelantado" } }

        /// **Las dos pruebas** (C3): cuadra, y no queda nada suelto. Mientras el
        /// banco trae el historial la diferencia es falsa y no cuenta.
        var conciliada: Bool {
            !sinConciliar && saldoFinal != nil && diferencia == 0 && sinApuntar == 0 && !trayendo
        }
    }

    struct Caja: Codable, Equatable {
        /// Vacío en el primer cierre: no hay con qué comparar.
        var esperado: Centavos?
        var desdeEntonces: Centavos
        var contado: Centavos?
        var contadoDia: String?
        var alTerminar: Centavos?
        var diferencia: Centavos?
        enum CodingKeys: String, CodingKey {
            case esperado, contado, diferencia
            case desdeEntonces = "desde_entonces", contadoDia = "contado_dia", alTerminar = "al_terminar"
        }
        var debeHaberHoy: Centavos? { esperado.map { $0 + desdeEntonces } }
    }

    struct Libros: Codable, Equatable { var inicio, ingresos, gastos, fin: Centavos }

    struct FondoSaldo: Codable, Equatable, Identifiable {
        var fondo: String?
        var nombre: String
        var restringido: Bool
        var saldo: Centavos
        var id: String { fondo ?? "" }
    }

    struct Falta: Codable, Equatable {
        var falta: String
        var cuenta: String?
        var cuantos: Int?
        var monto: Centavos?
    }

    struct Aviso: Codable, Equatable {
        var aviso: String
        var cuantos: Int
    }

    var periodo: String
    var version: Int
    var cuentas: [Cuenta]
    var caja: Caja
    var libros: Libros
    var fondos: [FondoSaldo]?
    var cuentasFuera: Centavos
    var total: Centavos
    var sinExplicar: Centavos
    var sinExplicarAnterior: Centavos
    var sinBanco: Bool
    var faltan: [Falta]
    var avisos: [Aviso]
    /// Lo que se cierra tiene que ser lo que se vio: `cerrar_mes` la pide.
    var huella: String

    enum CodingKeys: String, CodingKey {
        case periodo, version, cuentas, caja, libros, fondos, total, faltan, avisos, huella
        case cuentasFuera = "cuentas_fuera", sinExplicar = "sin_explicar"
        case sinExplicarAnterior = "sin_explicar_anterior", sinBanco = "sin_banco"
    }

    func aviso(_ clave: String) -> Int { avisos.first { $0.aviso == clave }?.cuantos ?? 0 }
    var conciliadas: Int { cuentas.filter(\.conciliada).count }
    var pendientes: [Partida] { cuentas.flatMap(\.pendientes) }
}

// MARK: - La fila de `cierres`

struct CierreFila: Codable, Equatable, Identifiable {
    enum Estado: String, Codable { case preparando, porFirmar = "por_firmar", cerrado, reabierto }

    var uid: String
    var periodo: String
    var version: Int
    var estado: Estado
    var efectivoContado: Centavos?
    var efectivoNota: String
    var cuentasFuera: Centavos
    var sinExplicarMotivo: String
    var nota: String
    var resumen: ResumenCierre?
    var unaFirma: Bool
    var cerradoPor: String?
    var cerradoPorId: String?
    var cerradoEn: String?
    var firmadoPor: String?
    var firmadoPorId: String?
    var firmadoEn: String?
    var devueltoPor: String?
    var devueltoNota: String?
    var reabiertoPor: String?
    var reabiertoEn: String?
    var reabiertoMotivo: String?

    enum CodingKeys: String, CodingKey {
        case uid, periodo, version, estado, nota, resumen
        case efectivoContado = "efectivo_contado", efectivoNota = "efectivo_nota", cuentasFuera = "cuentas_fuera"
        case sinExplicarMotivo = "sin_explicar_motivo", unaFirma = "una_firma"
        case cerradoPor = "cerrado_por", cerradoPorId = "cerrado_por_id", cerradoEn = "cerrado_en"
        case firmadoPor = "firmado_por", firmadoPorId = "firmado_por_id", firmadoEn = "firmado_en"
        case devueltoPor = "devuelto_por", devueltoNota = "devuelto_nota"
        case reabiertoPor = "reabierto_por", reabiertoEn = "reabierto_en", reabiertoMotivo = "reabierto_motivo"
    }

    static let columnas = "uid,periodo,version,estado,nota,resumen,efectivo_contado,efectivo_nota,cuentas_fuera,"
        + "sin_explicar_motivo,una_firma,cerrado_por,cerrado_por_id,cerrado_en,firmado_por,firmado_por_id,firmado_en,"
        + "devuelto_por,devuelto_nota,reabierto_por,reabierto_en,reabierto_motivo"

    var id: String { uid }
    /// Bloqueado: también mientras falta la segunda firma.
    var bloquea: Bool { estado == .porFirmar || estado == .cerrado }
    /// Cuándo quedó cerrado del todo.
    var completoEn: String? { firmadoEn ?? cerradoEn }
}

/// Quien tiene acceso a Tesorería, para las firmas.
struct FirmanteCierre: Equatable, Identifiable {
    var id: String
    var nombre: String
    var rol: SesionSupabase.Perfil.Rol

    var cargo: String {
        switch rol {
        case .administrador: L.t("Administrador", "Administrator")
        case .tesorero: Catalogos.Cargos.omision(.tesorero)
        case .secretaria: Catalogos.Cargos.omision(.secretaria)
        }
    }
    var iniciales: String {
        nombre.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined().uppercased()
    }
}

/// Lo que las pantallas nombran y el servidor solo cuenta.
struct DetalleCierre: Equatable {
    struct Renglon: Equatable, Identifiable {
        var id: String
        var titulo: String
        var monto: Centavos
        var dia: String
    }
    var cortes = 0
    var sinComprobante: [Renglon] = []
}

/// Una línea del banco de la cuenta que se concilia.
struct LineaCierre: Equatable, Identifiable {
    var id: String
    var nombre: String
    var dia: String
    var monto: Centavos
    /// Sin pareja y sin «no es de los libros».
    var suelta: Bool
}

/// Lo que se escribe a mano. **Un cambio, una columna**: mandar la fila entera
/// pisaría lo que otra persona escribió en otro paso.
enum CambioCierre {
    case efectivo(contado: Centavos, nota: String)
    case cuentasFuera(Centavos)
    case motivo(String)
    case nota(String)
    case saldoFinal(cuenta: String, Centavos?)
    case corte(cuenta: String, String)
}

struct CargoDelPapel {
    var cuenta: String
    /// Con el signo del banco: un cargo, negativo.
    var monto: Centavos
    var dia: Date
    var categoria: String
    var fondo: String?
    var nombre: String
}

enum FalloCierre: LocalizedError, Equatable {
    case sinConexion, yaCerrado, cambio, sinPermiso, servidor(String)

    var errorDescription: String? {
        switch self {
        case .sinConexion: L.t("Hace falta conexión.", "You need to be online.")
        case .yaCerrado: L.t("Alguien ya cerró este mes.", "Someone already closed this month.")
        case .cambio: L.t("Las cifras cambiaron mientras lo revisabas.", "The figures changed while you were reviewing.")
        case .sinPermiso: L.t("Tu cuenta no puede hacer esto en el cierre de mes.",
                              "Your account can’t do this in the month-end close.")
        case .servidor(let t): t
        }
    }

    /// Los `detail` de las funciones de la migración. El texto del servidor
    /// viene en los dos idiomas, «es · en»: se enseña la mitad que toca.
    static func de(_ error: Error) -> Error {
        if let e = error as? URLError,
           [.notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotFindHost,
            .cannotConnectToHost, .dataNotAllowed].contains(e.code) { return FalloCierre.sinConexion }
        guard let e = error as? PostgrestError else { return error }
        switch e.details ?? "" {
        case "cierre_ya_cerrado": return FalloCierre.yaCerrado
        case "cierre_cambio": return FalloCierre.cambio
        case "cierre_rol": return FalloCierre.sinPermiso
        default:
            let partes = e.message.components(separatedBy: " · ")
            return FalloCierre.servidor(partes.count == 2 ? L.t(partes[0], partes[1]) : e.message)
        }
    }
}

// MARK: - El repositorio

protocol CierreRepository {
    var hoy: Date { get }
    func cierres() async throws -> [CierreFila]
    func equipo() async throws -> [FirmanteCierre]
    /// El id de quien mira, para saber si ya firmó.
    func yo() async -> String
    func empezar(periodo: String) async throws -> String
    func calcular(_ uid: String) async throws -> ResumenCierre
    func detalle(periodo: String) async -> DetalleCierre
    func lineas(cuenta: String, desde: String, hasta: String) async -> [LineaCierre]
    func guardar(_ uid: String, _ cambio: CambioCierre) async throws
    func apuntar(_ cargo: CargoDelPapel) async throws
    func cerrar(_ uid: String, huella: String) async throws
    func firmar(_ uid: String) async throws
    func devolver(_ uid: String, nota: String) async throws
    func reabrir(_ uid: String, motivo: String) async throws
}

func repositorioCierre() -> CierreRepository {
    ModoRevision.sinLogin ? MockCierreRepository.compartido : ServidorCierreRepository()
}

/// Directo al servidor. **Escribir sin conexión** (lo pide el encargo) necesita
/// las dos tablas en la base del aparato y en la cola; todavía no está.
struct ServidorCierreRepository: CierreRepository {
    var hoy: Date { Date() }
    private var iglesia: String { churchIdActivo.lowercased() }

    private func intentar<T>(_ f: () async throws -> T) async throws -> T {
        do { return try await f() } catch { throw FalloCierre.de(error) }
    }

    func cierres() async throws -> [CierreFila] {
        try await intentar {
            try await supabase.from("cierres").select(CierreFila.columnas)
                .eq("church_id", value: iglesia).eq("deleted", value: false)
                .order("periodo", ascending: false).order("version", ascending: false).execute().value
        }
    }

    func equipo() async throws -> [FirmanteCierre] {
        try await intentar {
            try await EquipoIglesia.cargar().filter { $0.rol != .secretaria }
                .map { FirmanteCierre(id: $0.id.lowercased(), nombre: $0.nombre, rol: $0.rol) }
        }
    }

    func yo() async -> String { ((try? await supabase.auth.session)?.user.id.uuidString ?? "").lowercased() }

    func empezar(periodo: String) async throws -> String {
        try SoloLectura.comprobar()
        let uid = "\(iglesia):\(periodo):1"
        try await intentar {
            // Dos aparatos que empiezan el mismo mes escriben la misma fila.
            _ = try await supabase.from("cierres")
                .upsert(["uid": AnyJSON.string(uid), "church_id": .string(iglesia), "periodo": .string(periodo),
                         "version": .integer(1)], onConflict: "uid", ignoreDuplicates: true).execute()
        }
        return uid
    }

    func calcular(_ uid: String) async throws -> ResumenCierre {
        try await intentar { try await supabase.rpc("cierre_ver", params: ["p_uid": uid]).execute().value }
    }

    func detalle(periodo: String) async -> DetalleCierre {
        (try? await BaseLocal.compartida.cola.read { db -> DetalleCierre in
            var d = DetalleCierre()
            d.cortes = try CorteFila.filter(Column("borrado") == false).fetchAll(db)
                .filter { FechasCierre.dia($0.fecha).hasPrefix(periodo) }.count
            d.sinComprobante = try MovimientoFila
                .filter(Column("borrado") == false && Column("tipo") == "gasto" && Column("estadoRevision") == "aprobado")
                .fetchAll(db)
                .filter { ($0.comprobante ?? "").isEmpty }
                .map { ($0, FechasCierre.clave(Date(timeIntervalSince1970: $0.fecha))) }
                .filter { $0.1.hasPrefix(periodo) }
                .map { m, dia in
                    .init(id: m.id, titulo: [m.pagadoA, m.persona].compactMap { $0 }.first { !$0.isEmpty }
                        ?? Catalogos.etiquetaDeCategoria(m.categoria), monto: m.monto, dia: dia)
                }
            return d
        }) ?? DetalleCierre()
    }

    func lineas(cuenta: String, desde: String, hasta: String) async -> [LineaCierre] {
        (try? await BaseLocal.compartida.cola.read { db in
            try BancoLineaFila.filter(Column("cuentaId") == cuenta && Column("pendiente") == false
                                      && Column("fecha") >= desde && Column("fecha") <= hasta)
                .order(Column("fecha")).fetchAll(db)
                .map { LineaCierre(id: $0.id, nombre: $0.comercio.isEmpty ? $0.nombre : $0.comercio, dia: $0.fecha,
                                   monto: $0.monto, suelta: $0.emparejadoId == nil && !$0.ignorado) }
        }) ?? []
    }

    func guardar(_ uid: String, _ cambio: CambioCierre) async throws {
        try SoloLectura.comprobar()
        func cierre(_ campos: [String: AnyJSON]) async throws {
            try await intentar { _ = try await supabase.from("cierres").update(campos).eq("uid", value: uid).execute() }
        }
        func deCuenta(_ id: String, _ campo: String, _ valor: AnyJSON) async throws {
            try await intentar {
                _ = try await supabase.from("cierre_cuentas")
                    .upsert(["uid": AnyJSON.string("\(uid):\(id)"), "church_id": .string(iglesia),
                             "cierre_uid": .string(uid), "cuenta_uid": .string(id), campo: valor],
                            onConflict: "uid").execute()
            }
        }
        switch cambio {
        case .efectivo(let contado, let nota):
            try await cierre(["efectivo_contado": .integer(contado), "efectivo_nota": .string(nota),
                              "efectivo_contado_en": .string(Fechas.iso())])
        case .cuentasFuera(let c): try await cierre(["cuentas_fuera": .integer(c)])
        case .motivo(let t): try await cierre(["sin_explicar_motivo": .string(t)])
        case .nota(let t): try await cierre(["nota": .string(t)])
        case .saldoFinal(let id, let c): try await deCuenta(id, "saldo_final", c.map { .integer($0) } ?? .null)
        case .corte(let id, let dia): try await deCuenta(id, "corte", .string(dia))
        }
    }

    func apuntar(_ cargo: CargoDelPapel) async throws {
        try SoloLectura.comprobar()
        try await intentar { try await BancoRepository.apuntarDelPapel(cargo) }
    }

    func cerrar(_ uid: String, huella: String) async throws {
        try await llamar("cerrar_mes", ["p_uid": uid, "p_huella": huella])
    }
    func firmar(_ uid: String) async throws { try await llamar("firmar_cierre", ["p_uid": uid]) }
    func devolver(_ uid: String, nota: String) async throws {
        try await llamar("devolver_cierre", ["p_uid": uid, "p_nota": nota])
    }
    func reabrir(_ uid: String, motivo: String) async throws {
        try await llamar("reabrir_cierre", ["p_uid": uid, "p_motivo": motivo])
    }

    private func llamar(_ f: String, _ p: [String: String]) async throws {
        try SoloLectura.comprobar()
        try await intentar { _ = try await supabase.rpc(f, params: p).execute() }
    }
}

// MARK: - Fechas del cierre

/// El mes es una clave («2026-10») y el día, un texto («2026-10-31») que se lee
/// en UTC: no es un instante. Los sellos de las firmas sí lo son, y van en la
/// zona de la iglesia.
enum FechasCierre {
    private static func fmt(_ es: String, _ en: String) -> DateFormatter {
        let f = L.formateador(L.t(es, en))
        f.timeZone = Fechas.calendarioUTC.timeZone
        return f
    }
    static func fecha(_ dia: String) -> Date {
        let n = dia.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard n.count >= 2 else { return Date(timeIntervalSince1970: 0) }
        return Fechas.calendarioUTC.date(from: DateComponents(year: n[0], month: n[1], day: n.count > 2 ? n[2] : 1))!
    }
    static func texto(_ d: Date) -> String {
        let c = Fechas.calendarioUTC.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }
    /// El día de la iglesia en que cae un instante.
    static func clave(_ instante: Date) -> String {
        let c = Fechas.calendarioIglesia.dateComponents([.year, .month, .day], from: instante)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }
    /// Un día suelto o un instante, como `cierre_dia` en el servidor.
    static func dia(_ t: String) -> String {
        t.count <= 10 ? t : (Fechas.desdeISO(t).map(clave) ?? String(t.prefix(10)))
    }
    static func mover(_ periodo: String, _ n: Int) -> String {
        String(texto(Fechas.calendarioUTC.date(byAdding: .month, value: n, to: fecha(periodo))!).prefix(7))
    }
    static func finDeMes(_ periodo: String) -> String {
        texto(Fechas.calendarioUTC.date(byAdding: .day, value: -1, to: fecha(mover(periodo, 1)))!)
    }
    static func diaSiguiente(_ dia: String) -> String {
        texto(Fechas.calendarioUTC.date(byAdding: .day, value: 1, to: fecha(dia))!)
    }
    /// «octubre» · «October».
    static func mes(_ p: String) -> String { fmt("LLLL", "LLLL").string(from: fecha(p)) }
    /// «Octubre» al empezar una frase.
    static func Mes(_ p: String) -> String { let m = mes(p); return m.prefix(1).uppercased() + m.dropFirst() }
    static func mesAnio(_ p: String) -> String { Mes(p) + " " + p.prefix(4) }
    /// «31 de octubre» · «October 31».
    static func largo(_ d: String) -> String { fmt("d 'de' MMMM", "MMMM d").string(from: fecha(d)) }
    /// «31 oct» · «Oct 31».
    static func corto(_ d: String) -> String {
        fmt("d MMM", "MMM d").string(from: fecha(d)).replacingOccurrences(of: ".", with: "")
    }
    /// «5 nov, 10:12 a. m.»
    static func sello(_ iso: String?) -> String {
        guard let d = iso.flatMap(Fechas.desdeISO) else { return "" }
        return corto(clave(d)) + ", " + Fechas.formateadorIglesia("h:mm a").string(from: d)
    }
    static func selloDia(_ iso: String?) -> String { iso.flatMap(Fechas.desdeISO).map { corto(clave($0)) } ?? "" }
}

// MARK: - C5 · Encontrar la diferencia

/// **Qué puede explicar lo que falta.** Se mira dentro de la cuenta: sus líneas
/// del banco y lo que Tamio tiene pendiente en ella. Un ajuste no está entre
/// las respuestas a propósito.
struct BusquedaDiferencia: Equatable {
    var delMonto: [String] = []
    /// Nulo si el monto no se parte en dos sin centavos sueltos.
    var deLaMitad: [String]?
    var sueltas = 0
    var sueltasTotal: Centavos = 0
    /// Las líneas sin apuntar que suman justo eso. Vacío: ninguna.
    var queLaSuman: [String] = []

    /// `diferencia`: saldo escrito − lo que debería.
    init(diferencia: Centavos, lineas: [LineaCierre], pendientes: [ResumenCierre.Partida]) {
        let d = abs(diferencia)
        func de(_ m: Centavos) -> [String] {
            pendientes.filter { abs($0.monto) == m }.map(\.id) + lineas.filter { abs($0.monto) == m }.map(\.id)
        }
        delMonto = de(d)
        deLaMitad = d % 2 == 0 ? de(d / 2) : nil
        let s = lineas.filter(\.suelta)
        sueltas = s.count
        sueltasTotal = s.reduce(0) { $0 + $1.monto }
        queLaSuman = Self.combinacion(s, d) ?? []
    }

    /// Dos o más líneas que sumen `d`, con cualquiera de los dos signos. Con
    /// muchas sueltas las combinaciones se disparan: se miran las 16 primeras.
    static func combinacion(_ lineas: [LineaCierre], _ d: Centavos) -> [String]? {
        let l = Array(lineas.prefix(16))
        guard l.count > 1, d != 0 else { return nil }
        for bits in 1..<(1 << l.count) where bits.nonzeroBitCount > 1 {
            var suma = 0
            for i in l.indices where bits >> i & 1 == 1 { suma += l[i].monto }
            if abs(suma) == d { return l.indices.filter { bits >> $0 & 1 == 1 }.map { l[$0].id } }
        }
        return nil
    }
}

// MARK: - Los pasos de C2

struct PasoCierre: Identifiable, Equatable {
    enum Clase: Equatable { case porRevisar, cortes, cuenta(String), caja, iglesia }
    enum Estado { case hecho, impide, espera, avisa }
    var clase: Clase
    var estado: Estado
    var titulo: String
    var detalle: String
    var id: String { if case .cuenta(let c) = clase { return "cuenta-" + c }; return "\(clase)" }
}

extension ResumenCierre {
    /// Cada cuenta es un paso; «La iglesia entera» espera a los demás.
    func pasos(_ detalle: DetalleCierre) -> [PasoCierre] {
        var p: [PasoCierre] = []

        let n = faltan.first { $0.falta == "por_revisar" }?.cuantos ?? 0
        p.append(.init(clase: .porRevisar, estado: n > 0 ? .impide : .hecho,
                       titulo: L.t("Por revisar", "To review"),
                       detalle: n == 0 ? L.t("Nada espera visto bueno", "Nothing awaiting approval")
                       : n == 1 ? L.t("1 movimiento espera visto bueno", "1 transaction awaiting approval")
                       : L.t("\(n) movimientos esperan visto bueno", "\(n) transactions awaiting approval")))

        // Un corte sin depositar o sin firma solo avisa.
        let sd = aviso("corte_sin_depositar"), sf = aviso("corte_sin_firma")
        let cortes: String
        if sd > 0 || sf > 0 {
            cortes = [sd > 0 ? L.t("\(sd) sin depositar", "\(sd) not deposited") : nil,
                      sf > 0 ? L.t("\(sf) sin segunda firma", "\(sf) without second signature") : nil]
                .compactMap { $0 }.joined(separator: " · ")
        } else if detalle.cortes == 0 {
            cortes = L.t("Ninguno este mes", "None this month")
        } else {
            cortes = detalle.cortes == 1 ? L.t("1 depositado y firmado", "1 deposited and signed")
                : L.t("\(detalle.cortes) depositados y firmados", "\(detalle.cortes) deposited and signed")
        }
        p.append(.init(clase: .cortes, estado: sd > 0 || sf > 0 ? .avisa : .hecho,
                       titulo: L.t("Cortes", "Batches"), detalle: cortes))

        for c in cuentas {
            let suyas = faltan.filter { $0.cuenta == c.cuenta }
            p.append(.init(clase: .cuenta(c.cuenta), estado: suyas.isEmpty ? .hecho : .impide,
                           titulo: c.rotulo, detalle: Self.texto(c, suyas)))
        }

        let faltaCaja = faltan.contains { $0.falta.hasPrefix("efectivo") }
        let textoCaja: String
        if let contado = caja.alTerminar {
            textoCaja = L.t("Contado: \(Money.saldo(contado))", "Counted: \(Money.saldo(contado))")
        } else if let e = caja.esperado {
            textoCaja = L.t("Tamio dice \(Money.saldo(e)); falta contarlo", "Tamio says \(Money.saldo(e)); not counted yet")
        } else {
            textoCaja = L.t("Falta contarlo", "Not counted yet")
        }
        p.append(.init(clase: .caja, estado: faltaCaja ? .impide : .hecho,
                       titulo: L.t("Efectivo en caja", "Cash on hand"), detalle: textoCaja))

        let listo = !p.contains { $0.estado == .impide }
        let motivo = faltan.contains { $0.falta == "motivo" }
        p.append(.init(clase: .iglesia, estado: !listo ? .espera : motivo ? .impide : .hecho,
                       titulo: L.t("La iglesia entera", "The whole church"),
                       detalle: !listo ? L.t("Se calcula al terminar lo de arriba", "Calculated once the steps above are done")
                       : sinExplicar == 0 ? L.t("Cuadra: sin explicar \(Money.fmt(0))", "Balances: unexplained \(Money.fmt(0))")
                       : L.t("Sin explicar \(Money.saldo(sinExplicar))", "Unexplained \(Money.saldo(sinExplicar))")))
        return p
    }

    private static func texto(_ c: Cuenta, _ faltan: [Falta]) -> String {
        let claves = Set(faltan.map(\.falta))
        if c.sinConciliar && c.saldoFinal != nil { return L.t("Sin conciliar con el banco", "Not reconciled with the bank") }
        if claves.contains("saldo_final") {
            return L.t("Falta el saldo del estado de cuenta", "Statement balance missing")
        }
        if claves.contains("saldo_inicial") { return L.t("Falta el saldo inicial", "Starting balance missing") }
        if claves.contains("corte") { return L.t("Revisa la fecha de corte", "Check the statement date") }
        if claves.contains("historial") { return L.t("El banco no está listo", "The bank isn’t ready") }
        if let d = faltan.first(where: { $0.falta == "diferencia" })?.monto {
            // En la tarjeta «faltan» es que el papel dice que se debe menos.
            return d * c.signo < 0 ? L.t("No cuadra: faltan \(Money.fmt(abs(d)))", "Off by \(Money.fmt(abs(d)))")
                : L.t("No cuadra: sobran \(Money.fmt(abs(d)))", "Off by \(Money.fmt(abs(d)))")
        }
        if let n = faltan.first(where: { $0.falta == "sin_apuntar" })?.cuantos {
            return n == 1 ? L.t("Queda 1 línea sin apuntar", "1 line not recorded")
                : L.t("Quedan \(n) líneas sin apuntar", "\(n) lines not recorded")
        }
        return L.t("Conciliada al \(FechasCierre.largo(c.hasta))", "Reconciled as of \(FechasCierre.largo(c.hasta))")
    }
}

// MARK: - El modelo de las pantallas

@MainActor
@Observable
final class CierreViewModel {
    static let compartido = CierreViewModel()

    @ObservationIgnored private let repo: CierreRepository
    private(set) var cierres: [CierreFila] = []
    private(set) var equipo: [FirmanteCierre] = []
    private(set) var yo = ""
    /// Lo calculado de los meses abiertos, por uid.
    private(set) var resumenes: [String: ResumenCierre] = [:]
    private(set) var detalles: [String: DetalleCierre] = [:]
    private(set) var cargado = false
    var error: String?

    /// Cerrar, firmar, devolver y reabrir los hace el servidor: sin conexión
    /// sus botones salen apagados.
    private(set) var conConexion = true
    @ObservationIgnored private let red = NWPathMonitor()

    init(repo: CierreRepository = repositorioCierre()) {
        self.repo = repo
        red.pathUpdateHandler = { [weak self] camino in
            let hay = camino.status == .satisfied
            Task { @MainActor in self?.conConexion = hay }
        }
        red.start(queue: .global(qos: .utility))
    }

    deinit { red.cancel() }

    var hoy: Date { repo.hoy }
    var hoyClave: String { FechasCierre.clave(repo.hoy) }
    var mesEnCurso: String { String(hoyClave.prefix(7)) }

    func cargar() async {
        do {
            cierres = try await repo.cierres()
            if equipo.isEmpty { equipo = (try? await repo.equipo()) ?? []; yo = await repo.yo() }
            error = nil
            if let p = porCerrar, let c = vigente(p) { await calcular(c.uid) }
        } catch { self.error = error.localizedDescription }
        cargado = true
    }

    /// La última versión de un mes que no esté reabierta.
    func vigente(_ periodo: String) -> CierreFila? {
        cierres.filter { $0.periodo == periodo && $0.estado != .reabierto }.max { $0.version < $1.version }
    }
    func versiones(_ periodo: String) -> [CierreFila] {
        cierres.filter { $0.periodo == periodo }.sorted { $0.version > $1.version }
    }
    func cierre(_ uid: String) -> CierreFila? { cierres.first { $0.uid == uid } }

    var ultimoCerrado: String? { cierres.filter(\.bloquea).map(\.periodo).max() }
    var primero: String? { cierres.map(\.periodo).min() }

    /// **El que toca** (C1): el más antiguo sin cerrar. Con uno esperando firma,
    /// ese. Nulo si el siguiente aún no termina, o si nunca se empezó (C20).
    var porCerrar: String? {
        if let p = cierres.filter({ $0.estado == .porFirmar }).map(\.periodo).min() { return p }
        let p = ultimoCerrado.map { FechasCierre.mover($0, 1) } ?? primero
        return p.flatMap { $0 < mesEnCurso ? $0 : nil }
    }

    /// Los meses del año, del más nuevo al más viejo, sin el que ya sale arriba.
    func meses(_ anio: Int) -> [String] {
        guard let desde = primero else { return [] }
        return (1...12).reversed().map { String(format: "%04d-%02d", anio, $0) }
            .filter { $0 >= desde && $0 <= mesEnCurso && $0 != porCerrar }
    }
    var anios: [Int] {
        guard let p = primero, let a = Int(p.prefix(4)), let b = Int(mesEnCurso.prefix(4)) else { return [] }
        return Array(a...max(a, b))
    }

    /// 1 si hay un mes por cerrar, o uno que espera la firma de quien mira.
    var insignia: Int? {
        guard let p = porCerrar else { return nil }
        if let c = vigente(p), c.estado == .porFirmar { return puedeFirmar(c) ? 1 : nil }
        return 1
    }

    func puedeFirmar(_ c: CierreFila) -> Bool { c.estado == .porFirmar && c.cerradoPorId?.lowercased() != yo }
    func persona(_ id: String?) -> FirmanteCierre? { equipo.first { $0.id == id?.lowercased() } }
    var miFirma: FirmanteCierre? { persona(yo) }
    /// Quién puede dar la segunda firma si cierra `id`.
    func otra(que id: String?) -> FirmanteCierre? { equipo.first { $0.id != (id?.lowercased() ?? yo) } }
    var administrador: FirmanteCierre? { equipo.first { $0.rol == .administrador } }

    /// En preparación desde el primer dato que se guarda; antes, abierto.
    func empezado(_ c: CierreFila) -> Bool {
        c.version > 1 || c.efectivoContado != nil || c.devueltoPor != nil || c.cuentasFuera != 0
            || (resumenes[c.uid]?.cuentas.contains { $0.saldoFinal != nil } ?? false)
    }

    @discardableResult
    func empezar(_ periodo: String) async -> String? {
        do {
            let uid: String
            if let c = vigente(periodo) { uid = c.uid } else { uid = try await repo.empezar(periodo: periodo) }
            if cierre(uid) == nil { cierres = try await repo.cierres() }
            await calcular(uid)
            return uid
        } catch { self.error = error.localizedDescription; return nil }
    }

    func calcular(_ uid: String) async {
        guard let c = cierre(uid), !c.bloquea else { return }
        do {
            let r = try await repo.calcular(uid)
            detalles[uid] = await repo.detalle(periodo: c.periodo)
            resumenes[uid] = r
            error = nil
        } catch { self.error = error.localizedDescription }
    }

    /// Lo guardado al cerrar si está cerrado; si no, lo último calculado.
    func resumen(_ uid: String) -> ResumenCierre? {
        guard let c = cierre(uid) else { return nil }
        return c.bloquea || c.estado == .reabierto ? c.resumen : resumenes[uid]
    }
    func pasos(_ uid: String) -> [PasoCierre] { resumen(uid)?.pasos(detalles[uid] ?? DetalleCierre()) ?? [] }

    func lineas(_ c: ResumenCierre.Cuenta) async -> [LineaCierre] {
        await repo.lineas(cuenta: c.cuenta, desde: c.desde, hasta: c.hasta)
    }

    func guardar(_ uid: String, _ cambio: CambioCierre) async throws {
        try await repo.guardar(uid, cambio)
        cierres = try await repo.cierres()
        await calcular(uid)
    }
    func apuntar(_ uid: String, _ cargo: CargoDelPapel) async throws {
        try await repo.apuntar(cargo)
        await calcular(uid)
    }

    func cerrar(_ uid: String, huella: String) async throws { try await mover(uid) { try await repo.cerrar(uid, huella: huella) } }
    func firmar(_ uid: String) async throws { try await mover(uid) { try await repo.firmar(uid) } }
    func devolver(_ uid: String, nota: String) async throws { try await mover(uid) { try await repo.devolver(uid, nota: nota) } }
    func reabrir(_ uid: String, motivo: String) async throws { try await mover(uid) { try await repo.reabrir(uid, motivo: motivo) } }

    /// Aunque falle se relee: «las cifras cambiaron» enseña las nuevas.
    private func mover(_ uid: String, _ f: () async throws -> Void) async throws {
        do { try await f() } catch {
            await cargar(); await calcular(uid)
            throw error
        }
        await cargar()
    }

    // MARK: El historial (C10)

    struct Suceso: Identifiable, Equatable {
        enum Clase { case cerro, firmo, reabrio }
        var clase: Clase
        var titulo: String
        var cuando: String
        var version: Int
        var texto: String?
        var id: String { "\(version)-\(clase)" }
    }

    func historial(_ periodo: String) -> [Suceso] {
        versiones(periodo).flatMap { c -> [Suceso] in
            var s: [Suceso] = []
            if c.estado == .reabierto, let q = c.reabiertoPor {
                s.append(.init(clase: .reabrio, titulo: L.t("Reabrió \(q)", "Reopened by \(q)"),
                               cuando: FechasCierre.sello(c.reabiertoEn), version: c.version, texto: c.reabiertoMotivo))
            }
            if let q = c.firmadoPor {
                s.append(.init(clase: .firmo, titulo: L.t("Firmó \(q)", "Signed by \(q)"),
                               cuando: FechasCierre.sello(c.firmadoEn), version: c.version))
            }
            if let q = c.cerradoPor {
                s.append(.init(clase: .cerro, titulo: c.version > 1 ? L.t("Volvió a cerrar \(q)", "Closed again by \(q)")
                               : L.t("Cerró \(q)", "Closed by \(q)"),
                               cuando: FechasCierre.sello(c.cerradoEn), version: c.version))
            }
            return s
        }
    }
}

// MARK: - La maqueta

/// **El octubre del encargo**, para recorrer las pantallas sin servidor: una
/// cuenta de cheques, una Visa y la caja, con «hoy» en el 5 de noviembre.
/// `-modoRevision.cierre` elige dónde empieza: `medias` (por omisión), `nocuadra`,
/// `sueltas`, `anotada`, `listo`, `porfirmar`, `espera`, `cerrado`, `v2`, `unafirma`.
///
/// Suma lo justo para que los botones respondan. **No es la regla**: la regla
/// está en el servidor y se prueba en `supabase/pruebas/cierre_de_mes.sql`.
final class MockCierreRepository: CierreRepository {
    static let compartido = MockCierreRepository(UserDefaults.standard.string(forKey: "modoRevision.cierre") ?? "medias")

    private let ruth = FirmanteCierre(id: "ruth", nombre: "Ruth Garza", rol: .tesorero)
    private let ivan = FirmanteCierre(id: "ivan", nombre: "Iván García", rol: .administrador)
    private var filas: [CierreFila] = []
    private var cuentas: [ResumenCierre.Cuenta] = []
    private var porRevisar = 2
    private var delPapel: [LineaCierre] = []
    private let caso: String
    private var reloj = 0

    var hoy: Date { Fechas.desdeISO("2026-11-05T15:12:00Z")!.addingTimeInterval(Double(reloj) * 60) }

    init(_ caso: String) {
        self.caso = caso
        cuentas = [
            .init(cuenta: "cheques", nombre: L.t("Cuenta de cheques", "Checking account"), mascara: "4821",
                  institucion: "First Valley", tipo: "depository", sinConciliar: false, encadenada: true,
                  desde: "2026-10-01", hasta: "2026-10-31", saldoInicial: 12_450_00,
                  entradas: caso == "anotada" ? 8_317_00 : 8_320_00, salidas: -6_915_40,
                  saldoFinal: caso == "nocuadra" ? 13_809_60 : caso == "anotada" ? 13_851_60 : 13_854_60,
                  diferencia: nil, sinApuntar: caso == "sueltas" || caso == "nocuadra" ? 2 : 0,
                  anotadas: caso == "anotada" ? [.init(linea: "l9", enTamio: 500_00, enBanco: 497_00, diferencia: 3_00)] : [],
                  anotadasTotal: caso == "anotada" ? 3_00 : 0, sinHistoria: false, trayendo: false, pideLogin: false,
                  partidas: [
                    .init(tipo: "movimiento", uid: "1042", clase: "gasto", dia: "2026-07-22", monto: -350_00,
                          quien: L.t("Familia Ortiz", "Ortiz family"), folio: "604", metodo: "Cheque 1042", visto: nil, dias: 101),
                    .init(tipo: "movimiento", uid: "1047", clase: "gasto", dia: "2026-10-28", monto: -125_00,
                          quien: "Ramón Salas", folio: "871", metodo: "Cheque 1047", visto: nil, dias: 3),
                    .init(tipo: "deposito", uid: "d31", clase: "deposito", dia: "2026-10-31", monto: 1_240_00,
                          quien: "", folio: "", metodo: "", visto: nil, dias: 0)], saldoLibros: nil),
            .init(cuenta: "visa", nombre: L.t("Tarjeta Visa", "Visa card"), mascara: "0044", institucion: "First Valley",
                  tipo: "credit", sinConciliar: false, encadenada: true, desde: "2026-09-28", hasta: "2026-10-27",
                  saldoInicial: -310_00, entradas: 560_00, salidas: -798_10,
                  saldoFinal: ["medias", "nocuadra", "sueltas", "anotada"].contains(caso) ? nil : -548_10,
                  diferencia: nil, sinApuntar: 0, anotadas: [], anotadasTotal: 0, sinHistoria: false, trayendo: false,
                  pideLogin: false,
                  partidas: [.init(tipo: "movimiento", uid: "pap", clase: "gasto", dia: "2026-10-29", monto: -72_25,
                                   quien: "Papelería Central", folio: "873", metodo: "Visa", visto: "2026-10-29", dias: 0)],
                  saldoLibros: nil),
        ]
        for (p, saldo) in [("2026-07", 11_310_75), ("2026-08", 11_982_40), ("2026-09", 12_765_90)] {
            var c = nueva(p, 1)
            let m = FechasCierre.mover(p, 1)
            c.estado = .cerrado
            c.resumen = foto(c, saldo: saldo)
            c.cerradoPor = ruth.nombre; c.cerradoPorId = ruth.id; c.cerradoEn = "\(m)-05T15:12:00Z"
            c.firmadoPor = ivan.nombre; c.firmadoPorId = ivan.id; c.firmadoEn = "\(m)-05T23:40:00Z"
            filas.append(c)
        }
        var o = nueva("2026-10", 1)
        if !["medias", "nocuadra", "sueltas", "anotada"].contains(caso) {
            porRevisar = 0
            o.efectivoContado = 490_00
            o.nota = L.t("El cheque 1042 es de julio. Hablé con la familia Ortiz y lo cobrarán este mes.",
                         "Check 1042 is from July. I spoke with the Ortiz family and they’ll cash it this month.")
        }
        filas.append(o)
        let quien = ["espera", "unafirma"].contains(caso) ? ivan : ruth
        if ["porfirmar", "espera", "cerrado", "v2", "unafirma"].contains(caso) { sellar(o.uid, quien) }
        if ["cerrado", "v2"].contains(caso) { firma(o.uid, "2026-11-05T23:40:00Z") }
        if caso == "unafirma" { filas[filas.count - 1].estado = .cerrado; filas[filas.count - 1].unaFirma = true }
        if caso == "v2" {
            abrir(o.uid, L.t("Un diezmo estaba en otra categoría", "A tithe was in the wrong category"), "2026-11-08T21:05:00Z")
            let dos = filas[filas.count - 1].uid
            sellar(dos, ruth, "2026-11-09T15:12:00Z")
            firma(dos, "2026-11-09T23:40:00Z")
        }
    }

    private func nueva(_ p: String, _ v: Int) -> CierreFila {
        CierreFila(uid: "maqueta:\(p):\(v)", periodo: p, version: v, estado: .preparando, efectivoContado: nil,
                   efectivoNota: "", cuentasFuera: 0, sinExplicarMotivo: "", nota: "", resumen: nil, unaFirma: false)
    }
    private func indice(_ uid: String) -> Int { filas.firstIndex { $0.uid == uid }! }

    private func foto(_ c: CierreFila, saldo: Centavos) -> ResumenCierre {
        var r = calculo(c)
        r.cuentas = []; r.fondos = nil; r.total = saldo; r.sinExplicar = 0
        r.libros = .init(inicio: saldo, ingresos: 0, gastos: 0, fin: saldo)
        return r
    }

    private func calculo(_ c: CierreFila) -> ResumenCierre {
        let gasto = delPapel.reduce(0) { $0 + $1.monto }
        var faltan: [ResumenCierre.Falta] = []
        if porRevisar > 0 { faltan.append(.init(falta: "por_revisar", cuantos: porRevisar)) }
        let cs = cuentas.map { c0 -> ResumenCierre.Cuenta in
            var x = c0
            x.diferencia = x.saldoFinal.map { $0 - x.saldoInicial! - x.entradas - x.salidas }
            x.saldoLibros = x.saldoFinal.map { $0 + x.partidas.reduce(0) { $0 + $1.monto } + x.anotadasTotal }
            if x.saldoFinal == nil { faltan.append(.init(falta: "saldo_final", cuenta: x.cuenta)) }
            else if x.diferencia != 0 { faltan.append(.init(falta: "diferencia", cuenta: x.cuenta, monto: x.diferencia)) }
            if x.saldoFinal != nil && x.sinApuntar > 0 {
                faltan.append(.init(falta: "sin_apuntar", cuenta: x.cuenta, cuantos: x.sinApuntar))
            }
            return x
        }
        let alTerminar = c.efectivoContado.map { $0 - 310_00 }
        let dif = alTerminar.map { $0 - 180_00 }
        if dif == nil { faltan.append(.init(falta: "efectivo")) }
        else if dif != 0 && c.efectivoNota.isEmpty { faltan.append(.init(falta: "efectivo_nota", monto: dif)) }
        let libros = ResumenCierre.Libros(inicio: 12_765_90, ingresos: 8_215_00, gastos: 6_801_65 - gasto, fin: 14_179_25 + gasto)
        let total = cs.reduce(0) { $0 + ($1.saldoLibros ?? 0) } + (alTerminar ?? 0) + c.cuentasFuera
        let sin = total - libros.fin
        if sin != 0 && c.sinExplicarMotivo.isEmpty { faltan.append(.init(falta: "motivo", monto: sin)) }
        return ResumenCierre(
            periodo: c.periodo, version: c.version, cuentas: cs,
            caja: .init(esperado: 180_00, desdeEntonces: 310_00, contado: c.efectivoContado,
                        contadoDia: c.efectivoContado == nil ? nil : "2026-11-05", alTerminar: alTerminar, diferencia: dif),
            libros: libros,
            fondos: [.init(fondo: nil, nombre: "", restringido: false, saldo: 6_329_25 + gasto),
                     .init(fondo: "f1", nombre: L.t("Construcción", "Building"), restringido: true, saldo: 4_500_00),
                     .init(fondo: "f2", nombre: L.t("Misiones", "Missions"), restringido: true, saldo: 2_150_00),
                     .init(fondo: "f3", nombre: L.t("Benevolencia", "Benevolence"), restringido: true, saldo: 1_200_00)],
            cuentasFuera: c.cuentasFuera, total: total, sinExplicar: sin, sinExplicarAnterior: 0, sinBanco: false,
            faltan: faltan, avisos: [.init(aviso: "sin_comprobante", cuantos: 1), .init(aviso: "partida_vieja", cuantos: 1)],
            huella: "\(total)|\(c.efectivoNota)|\(c.sinExplicarMotivo)|\(c.nota)|\(faltan.count)")
    }

    private func sellar(_ uid: String, _ q: FirmanteCierre, _ cuando: String = "2026-11-05T15:12:00Z") {
        let i = indice(uid)
        filas[i].resumen = calculo(filas[i])
        filas[i].estado = .porFirmar
        filas[i].cerradoPor = q.nombre; filas[i].cerradoPorId = q.id; filas[i].cerradoEn = cuando
    }
    private func firma(_ uid: String, _ cuando: String) {
        let i = indice(uid)
        let q = filas[i].cerradoPorId == ivan.id ? ruth : ivan
        filas[i].estado = .cerrado
        filas[i].firmadoPor = q.nombre; filas[i].firmadoPorId = q.id; filas[i].firmadoEn = cuando
    }
    private func abrir(_ uid: String, _ motivo: String, _ cuando: String) {
        let i = indice(uid)
        filas[i].estado = .reabierto
        filas[i].reabiertoPor = ivan.nombre; filas[i].reabiertoEn = cuando; filas[i].reabiertoMotivo = motivo
        var n = nueva(filas[i].periodo, filas[i].version + 1)
        n.efectivoContado = filas[i].efectivoContado; n.efectivoNota = filas[i].efectivoNota
        n.cuentasFuera = filas[i].cuentasFuera; n.sinExplicarMotivo = filas[i].sinExplicarMotivo; n.nota = filas[i].nota
        filas.append(n)
    }

    // El protocolo

    func cierres() async throws -> [CierreFila] {
        filas.sorted { ($0.periodo, $0.version) > ($1.periodo, $1.version) }
    }
    func equipo() async throws -> [FirmanteCierre] { [ivan, ruth] }
    func yo() async -> String {
        UserDefaults.standard.string(forKey: "modoRevision.rol") == "tesorero" ? ruth.id : ivan.id
    }
    func empezar(periodo: String) async throws -> String {
        let c = nueva(periodo, 1); filas.append(c); return c.uid
    }
    func calcular(_ uid: String) async throws -> ResumenCierre { calculo(filas[indice(uid)]) }
    func detalle(periodo: String) async -> DetalleCierre {
        DetalleCierre(cortes: 4, sinComprobante: [.init(id: "858", titulo: "Ferretería El Clavo", monto: 84_20, dia: "2026-10-14")])
    }
    func lineas(cuenta: String, desde: String, hasta: String) async -> [LineaCierre] {
        guard cuenta == "cheques" else { return [] }
        let sueltas = (cuentas[0].sinApuntar > 0)
        return [.init(id: "l1", nombre: "Valley Electric", dia: "2026-10-21", monto: -214_60, suelta: sueltas),
                .init(id: "l2", nombre: L.t("Zelle de Rosa Medina", "Zelle from Rosa Medina"), dia: "2026-10-30",
                      monto: 150_00, suelta: sueltas)] + delPapel
    }
    func guardar(_ uid: String, _ cambio: CambioCierre) async throws {
        let i = indice(uid)
        guard !filas[i].bloquea else { throw FalloCierre.yaCerrado }
        switch cambio {
        case .efectivo(let c, let n): filas[i].efectivoContado = c; filas[i].efectivoNota = n
        case .cuentasFuera(let c): filas[i].cuentasFuera = c
        case .motivo(let t): filas[i].sinExplicarMotivo = t
        case .nota(let t): filas[i].nota = t
        case .saldoFinal(let id, let c): if let k = cuentas.firstIndex(where: { $0.cuenta == id }) { cuentas[k].saldoFinal = c }
        case .corte(let id, let d): if let k = cuentas.firstIndex(where: { $0.cuenta == id }) { cuentas[k].hasta = d }
        }
    }
    func apuntar(_ cargo: CargoDelPapel) async throws {
        guard let k = cuentas.firstIndex(where: { $0.cuenta == cargo.cuenta }) else { return }
        if cargo.monto < 0 { cuentas[k].salidas += cargo.monto } else { cuentas[k].entradas += cargo.monto }
        delPapel.append(.init(id: "papel\(delPapel.count)", nombre: cargo.nombre, dia: FechasCierre.texto(cargo.dia),
                              monto: cargo.monto, suelta: false))
    }
    func cerrar(_ uid: String, huella: String) async throws {
        let c = filas[indice(uid)]
        guard c.estado == .preparando else { throw FalloCierre.yaCerrado }
        guard calculo(c).huella == huella else { throw FalloCierre.cambio }
        guard calculo(c).faltan.isEmpty else {
            throw FalloCierre.servidor(L.t("Falta algo antes de cerrar", "Something is still missing"))
        }
        reloj += 1
        sellar(uid, await yo() == ruth.id ? ruth : ivan, Fechas.iso(hoy))
    }
    func firmar(_ uid: String) async throws { reloj += 1; firma(uid, Fechas.iso(hoy)) }
    func devolver(_ uid: String, nota: String) async throws {
        let i = indice(uid)
        filas[i].estado = .preparando; filas[i].resumen = nil
        filas[i].cerradoPor = nil; filas[i].cerradoPorId = nil; filas[i].cerradoEn = nil
        filas[i].devueltoPor = ivan.nombre; filas[i].devueltoNota = nota
    }
    func reabrir(_ uid: String, motivo: String) async throws { reloj += 1; abrir(uid, motivo, Fechas.iso(hoy)) }
}
