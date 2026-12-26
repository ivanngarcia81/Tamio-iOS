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
        /// Como la guarda `cierre_cuentas.previas`.
        var clave: String { tipo + ":" + uid }
    }

    /// Una pareja que no suma lo mismo: $500.00 en Tamio, $497.00 en el banco.
    struct Anotada: Codable, Equatable {
        var linea: String
        var dia: String?
        var quien: String?
        var enTamio: Centavos
        var enBanco: Centavos
        var diferencia: Centavos
        enum CodingKeys: String, CodingKey {
            case linea, dia, quien, diferencia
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
        var rotuloCorto: String { Self.rotuloCorto(nombre, mascara) }
        static func rotuloCorto(_ nombre: String, _ mascara: String?) -> String {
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

        /// **El banco no está listo** (C22): faltan líneas, y con ellas la
        /// diferencia sería falsa. Un historial a medias deja de faltar cuando
        /// cuadra: se completó con las líneas del papel. Un banco que pide volver
        /// a entrar solo estorba si dejó de mandar antes del corte.
        func espera(_ b: DetalleCierre.Banco?, diferencia d: Centavos?) -> EsperaBanco? {
            if sinConciliar { return nil }
            if trayendo { return .trayendo(desde: b?.historiaDesde) }
            if d == 0 { return nil }
            if pideLogin && (b?.ultimaVez ?? "") < hasta { return .pideLogin(desde: b?.ultimaVez) }
            if sinHistoria { return .historial(desde: b?.historiaDesde) }
            return nil
        }
    }

    enum EsperaBanco: Equatable {
        case trayendo(desde: String?), pideLogin(desde: String?), historial(desde: String?)

        func titulo(_ periodo: String) -> String {
            let mes = FechasCierre.mes(periodo)
            return switch self {
            case .trayendo: L.t("Trayendo movimientos…", "Bringing in transactions…")
            case .pideLogin: L.t("Faltan líneas de \(mes)", "\(mes) lines are missing")
            case .historial: L.t("Historial incompleto", "Incomplete history")
            }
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
        struct Renglon: Codable, Equatable { var nombre: String; var dia: String; var monto: Centavos }
        var aviso: String
        var cuantos: Int
        /// Los gastos sin comprobante, por su nombre: el PDF sale de esta foto.
        var renglones: [Renglon]?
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
    /// Sin banco, el saldo de cada cuenta (C21): ver `SaldoAMano`.
    var cuentasFueraNota: String?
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
    /// «Dejar anotado» (C15).
    var cambiosAnotados: [CambiosAnotados]?

    enum CodingKeys: String, CodingKey {
        case uid, periodo, version, estado, nota, resumen
        case efectivoContado = "efectivo_contado", efectivoNota = "efectivo_nota", cuentasFuera = "cuentas_fuera"
        case cuentasFueraNota = "cuentas_fuera_nota", cambiosAnotados = "cambios_anotados"
        case sinExplicarMotivo = "sin_explicar_motivo", unaFirma = "una_firma"
        case cerradoPor = "cerrado_por", cerradoPorId = "cerrado_por_id", cerradoEn = "cerrado_en"
        case firmadoPor = "firmado_por", firmadoPorId = "firmado_por_id", firmadoEn = "firmado_en"
        case devueltoPor = "devuelto_por", devueltoNota = "devuelto_nota"
        case reabiertoPor = "reabierto_por", reabiertoEn = "reabierto_en", reabiertoMotivo = "reabierto_motivo"
    }

    static let columnas = "uid,periodo,version,estado,nota,resumen,efectivo_contado,efectivo_nota,cuentas_fuera,cuentas_fuera_nota,cambios_anotados,"
        + "sin_explicar_motivo,una_firma,cerrado_por,cerrado_por_id,cerrado_en,firmado_por,firmado_por_id,firmado_en,"
        + "devuelto_por,devuelto_nota,reabierto_por,reabierto_en,reabierto_motivo"

    var id: String { uid }
    /// Bloqueado: también mientras falta la segunda firma.
    var bloquea: Bool { estado == .porFirmar || estado == .cerrado }
    /// Cuándo quedó cerrado del todo.
    var completoEn: String? { firmadoEn ?? cerradoEn }
    var aMano: [SaldoAMano] { SaldoAMano.leer(cuentasFueraNota ?? "") }

    /// Con un nombre en cada firma, también en las de quien no puso el suyo.
    var conNombres: CierreFila {
        var c = self
        c.cerradoPor = cerradoPor.map(FirmanteCierre.nombrado); c.firmadoPor = firmadoPor.map(FirmanteCierre.nombrado)
        c.devueltoPor = devueltoPor.map(FirmanteCierre.nombrado); c.reabiertoPor = reabiertoPor.map(FirmanteCierre.nombrado)
        c.cambiosAnotados = cambiosAnotados?.map { .init(en: $0.en, por: FirmanteCierre.nombrado($0.por), cambios: $0.cambios) }
        return c
    }
}

/// **Sin banco, el saldo de cada cuenta se escribe a mano** (C21). El servidor
/// guarda una sola cifra, `cuentas_fuera`; el reparto va en su nota, una cuenta
/// por renglón, legible también para quien mire la base: «Cheques: 13999.25».
struct SaldoAMano: Equatable, Identifiable {
    var nombre: String
    var saldo: Centavos
    var id: String { nombre }

    static func leer(_ t: String) -> [SaldoAMano] {
        t.split(separator: "\n").compactMap { r in
            guard let dos = r.range(of: ": ", options: .backwards) else { return nil }
            let cifra = r[dos.upperBound...], partes = cifra.drop { $0 == "-" }.split(separator: ".")
            guard partes.count == 2, partes[1].count == 2, let e = Int(partes[0]), let c = Int(partes[1]) else { return nil }
            return .init(nombre: String(r[..<dos.lowerBound]), saldo: (cifra.hasPrefix("-") ? -1 : 1) * (e * 100 + c))
        }
    }
    static func escribir(_ s: [SaldoAMano]) -> String {
        s.map { "\($0.nombre.replacingOccurrences(of: "\n", with: " ")): \($0.saldo < 0 ? "-" : "")"
            + String(format: "%d.%02d", abs($0.saldo) / 100, abs($0.saldo) % 100) }.joined(separator: "\n")
    }
}

/// Lo que el banco cambió en un mes cerrado (C15), y cómo quedó anotado.
struct CambioDelBanco: Codable, Equatable, Identifiable {
    var linea: String
    var cuenta: String
    /// Vacío: la línea no estaba al cerrar.
    var antes: Centavos?
    /// Vacío: el banco la quitó.
    var ahora: Centavos?
    var nombre: String
    var dia: String?
    var id: String { linea }
    var diferencia: Centavos { (ahora ?? 0) - (antes ?? 0) }
}
struct CambiosDelBanco: Codable, Equatable {
    var uid: String
    var periodo: String
    var cambios: [CambioDelBanco]
    /// Se anota lo que se vio: `anotar_cambios` la pide.
    var huella: String
}
struct CambiosAnotados: Codable, Equatable {
    var en: String
    var por: String
    var cambios: [CambioDelBanco]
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

    /// **Hay perfiles sin nombre** (la invitación no lo pide), y «␣ recibe el
    /// aviso» o «Cerró ␣» no dicen nada. «Tesorería» encaja en todas las frases.
    static func nombrado(_ n: String) -> String {
        let limpio = n.trimmingCharacters(in: .whitespacesAndNewlines)
        return limpio.isEmpty ? L.t("Tesorería", "Treasury") : limpio
    }

    /// Quien sí tiene nombre va antes: es a quien se nombra para la segunda firma.
    static func ordenar(_ e: [FirmanteCierre]) -> [FirmanteCierre] {
        let vacio = { (f: FirmanteCierre) in f.nombre.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        return (e.filter { !vacio($0) } + e.filter(vacio)).map { .init(id: $0.id, nombre: nombrado($0.nombre), rol: $0.rol) }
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
    /// Lo del banco que sabe el aparato: desde qué día trae líneas y hasta cuál.
    struct Banco: Equatable {
        var historiaDesde: String?
        var ultimaVez: String?
    }
    var cortes = 0
    var sinComprobante: [Renglon] = []
    var bancos: [String: Banco] = [:]
}

/// Una cuenta que se va a conciliar, antes de que haya cierre (C20b).
struct CuentaPorEmpezar: Equatable, Identifiable {
    var id: String
    var rotuloCorto: String
    var esTarjeta: Bool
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
    /// El total, y sin banco también el reparto.
    case cuentasFuera(Centavos, aMano: [SaldoAMano])
    case motivo(String)
    case nota(String)
    case saldoFinal(cuenta: String, Centavos?)
    case corte(cuenta: String, String)
    case sinConciliar(cuenta: String, Bool)
    /// La primera vez (C20b): con cuánto empezó cada cuenta y qué día, y lo que
    /// ya venía pendiente, `movimiento:<uid>` o `deposito:<uid>`. Después, los
    /// dos salen del cierre anterior.
    case inicio(saldos: [String: Centavos], desde: [String: String], previas: [String])

    /// Lo que se escribió y no entró, para enseñarlo (C23).
    func perdido(_ r: ResumenCierre?) -> CierreAjeno.Perdido? {
        func cuenta(_ id: String) -> ResumenCierre.Cuenta? { r?.cuentas.first { $0.cuenta == id } }
        switch self {
        case .efectivo(let c, _): return .init(titulo: L.t("Efectivo contado", "Cash counted"), valor: Money.saldo(c))
        case .cuentasFuera(let c, let m):
            return .init(titulo: m.count == 1 ? m[0].nombre : L.t("Saldo de las cuentas", "Account balances"), valor: Money.saldo(c))
        case .motivo(let t), .nota(let t): return t.isEmpty ? nil : .init(titulo: "«\(t)»", valor: "")
        case .saldoFinal(let id, let c):
            guard let q = cuenta(id), let c else { return nil }
            return .init(titulo: L.t("Saldo de \(q.rotuloCorto)", "\(q.rotuloCorto) balance"), valor: Money.saldo(c * q.signo))
        case .corte(let id, let d):
            return .init(titulo: L.t("Corte de \(cuenta(id)?.rotuloCorto ?? "")", "\(cuenta(id)?.rotuloCorto ?? "") statement date"),
                         valor: FechasCierre.corto(d))
        case .sinConciliar: return nil
        case .inicio: return .init(titulo: L.t("Saldos iniciales", "Starting balances"), valor: "")
        }
    }

    /// El campo que cambia, si es de los que se guardan solos al dejarlos. Los
    /// demás tienen su botón: si falla, lo escrito sigue delante de quien lo pulsó.
    var campo: String? {
        switch self {
        case .saldoFinal(let id, _): "saldo-" + id
        case .corte(let id, _): "corte-" + id
        case .motivo: "motivo"
        case .cuentasFuera: "fuera"
        case .efectivo, .nota, .sinConciliar, .inicio: nil
        }
    }

    /// Lo que se escribió y lo que hay en el servidor, con la misma forma: así
    /// se sabe si ya entró o si otra persona lo cambió mientras tanto.
    var valor: String {
        switch self {
        case .saldoFinal(_, let c): c.map(String.init) ?? ""
        case .corte(_, let d): d
        case .motivo(let t): t
        case .cuentasFuera(let c, let m): "\(c)|\(SaldoAMano.escribir(m))"
        case .efectivo, .nota, .sinConciliar, .inicio: ""
        }
    }
    func guardado(_ c: CierreFila?, _ r: ResumenCierre?) -> String {
        func cuenta(_ id: String) -> ResumenCierre.Cuenta? { r?.cuentas.first { $0.cuenta == id } }
        switch self {
        case .saldoFinal(let id, _): return cuenta(id)?.saldoFinal.map(String.init) ?? ""
        case .corte(let id, _): return cuenta(id)?.hasta ?? ""
        case .motivo: return c?.sinExplicarMotivo ?? ""
        case .cuentasFuera: return "\(c?.cuentasFuera ?? 0)|\(SaldoAMano.escribir(c?.aMano ?? []))"
        case .efectivo, .nota, .sinConciliar, .inicio: return ""
        }
    }
}

/// Alguien cerró el mes mientras se preparaba en este aparato (C23).
struct CierreAjeno: Equatable, Identifiable {
    struct Perdido: Equatable { var titulo: String; var valor: String }
    var uid: String
    var perdido: Perdido?
    var id: String { uid }
}

struct CargoDelPapel {
    var cuenta: String
    /// Con el signo del banco: un cargo, negativo.
    var monto: Centavos
    var dia: Date
    var categoria: String
    var fondo: String?
    var nombre: String
    /// Ya estaba apuntado en Tamio: se empareja con eso y no se crea nada.
    var pareja: ResumenCierre.Partida?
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
    /// El mes que frenó una escritura, si fue el candado: «2026-10».
    static func mesCerrado(_ e: PostgrestError) -> String? {
        let d = e.details ?? ""
        return d.hasPrefix("mes_cerrado:") ? String(d.dropFirst("mes_cerrado:".count)) : nil
    }

    static func de(_ error: Error) -> Error {
        if let e = error as? URLError,
           [.notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotFindHost,
            .cannotConnectToHost, .dataNotAllowed].contains(e.code) { return FalloCierre.sinConexion }
        guard let e = error as? PostgrestError else { return error }
        switch e.details ?? "" {
        // El segundo es el candado: se quiso escribir en un mes que otra
        // persona acababa de cerrar.
        case "cierre_ya_cerrado": return FalloCierre.yaCerrado
        case let d where d.hasPrefix("mes_cerrado:"): return FalloCierre.yaCerrado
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
    func empezarPorOtro(_ uid: String) async throws
    func calcular(_ uid: String) async throws -> ResumenCierre
    func detalle(periodo: String) async -> DetalleCierre
    func lineas(cuenta: String, desde: String, hasta: String) async -> [LineaCierre]
    func guardar(_ uid: String, _ cambio: CambioCierre) async throws
    func apuntar(_ cargo: CargoDelPapel) async throws
    func cerrar(_ uid: String, huella: String) async throws
    func firmar(_ uid: String) async throws
    func devolver(_ uid: String, nota: String) async throws
    func reabrir(_ uid: String, motivo: String) async throws
    /// La primera vez (C20): qué cuentas hay y qué pudo quedar pendiente.
    func porEmpezar() async -> [CuentaPorEmpezar]
    func candidatas(antesDe periodo: String) async -> [ResumenCierre.Partida]
    func previas(_ uid: String) async -> [String]
    /// Sin banco (C21): las cuentas de Tamio.
    func cuentasAMano() async -> [String]
    /// Los meses cerrados en los que el banco cambió algo (C15).
    func cambiosDelBanco() async throws -> [CambiosDelBanco]
    /// El día en que el banco tocó una línea por última vez.
    func cuandoCambio(_ linea: String) async -> String?
    func anotar(_ uid: String, huella: String) async throws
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
        let filas: [CierreFila] = try await intentar {
            try await supabase.from("cierres").select(CierreFila.columnas)
                .eq("church_id", value: iglesia).eq("deleted", value: false)
                .order("periodo", ascending: false).order("version", ascending: false).execute().value
        }
        return filas.map(\.conNombres)
    }

    func equipo() async throws -> [FirmanteCierre] {
        try await intentar {
            FirmanteCierre.ordenar(try await EquipoIglesia.cargar().filter { $0.rol != .secretaria }
                .map { FirmanteCierre(id: $0.id.lowercased(), nombre: $0.nombre, rol: $0.rol) })
        }
    }

    func yo() async -> String { ((try? await supabase.auth.session)?.user.id.uuidString ?? "").lowercased() }

    func empezar(periodo: String) async throws -> String {
        try SoloLectura.comprobar()
        let otras: [CierreFila] = try await cierres().filter { $0.periodo == periodo }
        // Lo pudo empezar ya otro aparato.
        if let viva = otras.first(where: { $0.estado != .reabierto }) { return viva.uid }
        // Si se cerró, se reabrió y se dejó por otro mes, toca la versión siguiente.
        let version = (otras.map(\.version).max() ?? 0) + 1
        let uid = "\(iglesia):\(periodo):\(version)"
        try await intentar {
            // Dos aparatos que empiezan el mismo mes escriben la misma fila.
            _ = try await supabase.from("cierres")
                .upsert(["uid": AnyJSON.string(uid), "church_id": .string(iglesia), "periodo": .string(periodo),
                         "version": .integer(version)], onConflict: "uid", ignoreDuplicates: true).execute()
        }
        return uid
    }

    func empezarPorOtro(_ uid: String) async throws { try await llamar("empezar_por_otro_mes", ["p_uid": uid]) }

    func calcular(_ uid: String) async throws -> ResumenCierre {
        try await intentar { try await supabase.rpc("cierre_ver", params: ["p_uid": uid]).execute().value }
    }

    func detalle(periodo: String) async -> DetalleCierre {
        (try? await BaseLocal.compartida.cola.read { db -> DetalleCierre in
            var d = DetalleCierre()
            let conexiones = Dictionary(try BancoConexionFila.fetchAll(db).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            for c in try BancoCuentaFila.fetchAll(db) {
                guard let k = conexiones[c.conexionId] else { continue }
                d.bancos[c.id] = .init(historiaDesde: k.historiaDesde, ultimaVez: k.sincronizadaEn.map(FechasCierre.dia))
            }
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
        func deCuentas(_ filas: [String: [String: AnyJSON]]) async throws {
            try await intentar {
                _ = try await supabase.from("cierre_cuentas").upsert(filas.map { id, campos in
                    campos.merging(["uid": AnyJSON.string("\(uid):\(id)"), "church_id": .string(iglesia),
                                    "cierre_uid": .string(uid), "cuenta_uid": .string(id)]) { a, _ in a }
                }, onConflict: "uid").execute()
            }
        }
        switch cambio {
        case .efectivo(let contado, let nota):
            try await cierre(["efectivo_contado": .integer(contado), "efectivo_nota": .string(nota),
                              "efectivo_contado_en": .string(Fechas.iso())])
        case .cuentasFuera(let c, let m):
            try await cierre(["cuentas_fuera": .integer(c), "cuentas_fuera_nota": .string(SaldoAMano.escribir(m))])
        case .motivo(let t): try await cierre(["sin_explicar_motivo": .string(t)])
        case .nota(let t): try await cierre(["nota": .string(t)])
        case .saldoFinal(let id, let c): try await deCuentas([id: ["saldo_final": c.map { .integer($0) } ?? .null]])
        case .corte(let id, let dia): try await deCuentas([id: ["corte": .string(dia)]])
        case .sinConciliar(let id, let si): try await deCuentas([id: ["sin_conciliar": .bool(si)]])
        case .inicio(let saldos, let desde, let previas):
            // Las previas van en todas: el servidor sabe de qué cuenta es cada
            // apunte y no mira las de las demás. Y todas las filas con las mismas
            // columnas: se suben juntas y la que no la lleva quedaría en nulo.
            guard !desde.isEmpty else { return }
            try await deCuentas(Dictionary(uniqueKeysWithValues: desde.map { id, dia in
                (id, ["saldo_inicial": saldos[id].map { .integer($0) } ?? .null, "desde": .string(dia),
                      "previas": .array(previas.map { .string($0) })])
            }))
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

    func porEmpezar() async -> [CuentaPorEmpezar] {
        BancoRepository.conciliaciones().map {
            .init(id: $0.cuenta.id, rotuloCorto: ResumenCierre.Cuenta.rotuloCorto($0.cuenta.nombre, $0.cuenta.mascara),
                  esTarjeta: $0.cuenta.esTarjeta)
        }
    }
    func candidatas(antesDe periodo: String) async -> [ResumenCierre.Partida] {
        BancoRepository.sinVer(antesDe: periodo + "-01")
    }
    func previas(_ uid: String) async -> [String] {
        struct Fila: Decodable { var previas: [String] }
        let f: [Fila] = (try? await supabase.from("cierre_cuentas").select("previas").eq("cierre_uid", value: uid)
            .eq("deleted", value: false).execute().value) ?? []
        return Array(Set(f.flatMap(\.previas)))
    }
    func cuentasAMano() async -> [String] { (try? await repositorioDepositos().cuentas()) ?? [] }
    func cambiosDelBanco() async throws -> [CambiosDelBanco] {
        try await intentar { try await supabase.rpc("cierres_con_cambios").execute().value }
    }
    func cuandoCambio(_ linea: String) async -> String? {
        try? await BaseLocal.compartida.cola.read { db in
            try BancoLineaFila.fetchOne(db, key: linea)?.actualizadoEn.map(FechasCierre.dia)
        }
    }
    func anotar(_ uid: String, huella: String) async throws {
        try await llamar("anotar_cambios", ["p_uid": uid, "p_huella": huella])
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
    /// «Vie 30 oct 2026» · «Fri, Oct 30, 2026».
    static func conDia(_ d: String) -> String {
        let t = fmt("EEE d MMM yyyy", "EEE, MMM d, yyyy").string(from: fecha(d)).replacingOccurrences(of: ".", with: "")
        return t.prefix(1).uppercased() + t.dropFirst()
    }
    static func diaAnterior(_ dia: String) -> String {
        texto(Fechas.calendarioUTC.date(byAdding: .day, value: -1, to: fecha(dia))!)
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
    /// En el papel, con año: «5 de noviembre de 2026» · «5 nov 2026».
    static func largoAnio(_ d: String) -> String { largo(d) + L.t(" de ", ", ") + d.prefix(4) }
    static func cortoAnio(_ d: String) -> String { corto(d) + L.t(" ", ", ") + d.prefix(4) }
    /// «5 nov 2026, 10:12 a. m.», o con el mes entero.
    static func selloAnio(_ iso: String?, largo: Bool = false) -> String {
        guard let d = iso.flatMap(Fechas.desdeISO) else { return "" }
        return (largo ? largoAnio(clave(d)) : cortoAnio(clave(d))) + ", " + Fechas.formateadorIglesia("h:mm a").string(from: d)
    }
    static func selloDia(_ iso: String?) -> String { iso.flatMap(Fechas.desdeISO).map { corto(clave($0)) } ?? "" }
}

// MARK: - Textos y partidas

/// Lo que se repite en C2, C8, C9, Por revisar y el PDF.
enum TextosCierre {
    static func sinComprobante(_ n: Int) -> String {
        n == 1 ? L.t("1 gasto sin comprobante", "1 expense without receipt")
            : L.t("\(n) gastos sin comprobante", "\(n) expenses without receipt")
    }
    static func esCheque(_ p: ResumenCierre.Partida) -> Bool {
        let m = p.metodo.lowercased()
        return p.clase == "gasto" && (m.hasPrefix("cheque") || m.hasPrefix("check"))
    }
    /// «Cheque 1042», «Transferencia»… o lo que sea la partida.
    static func medio(_ p: ResumenCierre.Partida) -> String {
        if esCheque(p) {
            let numero = p.metodo.split(separator: " ").dropFirst().joined(separator: " ")
            return L.t("Cheque", "Check") + (numero.isEmpty ? "" : " " + numero)
        }
        return p.metodo
    }
    /// «Cheque 1042 · Familia Ortiz», «Corte del 31 de octubre».
    static func titulo(_ p: ResumenCierre.Partida) -> String {
        p.clase == "deposito" ? L.t("Corte del \(FechasCierre.largo(p.dia))", "\(FechasCierre.largo(p.dia)) batch")
            : [medio(p), p.quien].filter { !$0.isEmpty }.joined(separator: " · ")
    }
    /// C22d: la franja y la tarjeta de una cuenta que se cierra sin conciliar.
    static func sinConciliar(_ c: ResumenCierre.Cuenta) -> String {
        c.saldoFinal == nil ? L.t("Falta escribir el saldo final", "The ending balance is missing")
            : L.t("El paso está hecho. El PDF lo dice.", "This step is done. The PDF says so.")
    }
    static func noSeCompara(_ mes: String, _ Mes: String) -> String {
        L.t("Por eso aquí no sale ninguna diferencia. Mientras \(mes) siga abierto, puedes volver a conciliarla.",
            "That’s why no difference shows here. While \(Mes) stays open, you can go back to reconciling it.")
    }
    /// C20b, debajo de la fecha de corte de una tarjeta.
    static func corteAnterior(_ periodo: String, desde: String) -> String {
        let antes = FechasCierre.mover(periodo, -1)
        return L.t("El corte es el del estado de \(FechasCierre.mes(antes)). El de \(FechasCierre.mes(periodo)) empieza el \(FechasCierre.largo(desde)).",
                   "This is the \(FechasCierre.Mes(antes)) statement date. \(FechasCierre.Mes(periodo))’s starts on \(FechasCierre.largo(desde)).")
    }
    // C20c y d: empezar por otro mes.
    static func elPrimero(_ p: String) -> String {
        L.t("\(FechasCierre.Mes(p)) es el primer mes que cierras", "\(FechasCierre.Mes(p)) is the first month you’re closing")
    }
    static func sePuedeCambiar(_ admin: Bool) -> String {
        admin ? L.t("Hasta cerrarlo se puede empezar por otro.", "Until it’s closed, you can start with a different one.")
            : L.t("Solo el administrador puede empezar por otro mes", "Only the administrator can start with another month")
    }
    static var porOtroTitulo: String { L.t("¿Empezar por otro mes?", "Start with another month?") }
    static var porOtroSi: String { L.t("Borrar y elegir otro mes", "Delete and pick another month") }
    static func porOtro(_ p: String) -> String {
        L.t("Se borra lo que escribiste para \(FechasCierre.mes(p)): los saldos, las fechas de corte y el efectivo contado. No se borra ningún movimiento.",
            "What you entered for \(FechasCierre.Mes(p)) is deleted: the balances, the statement dates and the cash count. No transactions are deleted.")
    }
    static var saldoAMano: String {
        L.t("Escribe el saldo del papel, menos los cheques que no se han cobrado y más los depósitos que no han llegado.",
            "Enter the statement balance, minus checks that haven’t cleared and plus deposits that haven’t arrived.")
    }
    /// Lo escrito sin conexión, que espera a la red.
    static var noSeGuardo: String { L.t("No se guardó", "Not saved") }
    static var seGuardara: String {
        L.t("Se guardará al volver la conexión. No cierres Tamio.", "It’ll save when you’re back online. Don’t quit Tamio.")
    }
    static func noSeGuardo(_ p: [CierreAjeno.Perdido]) -> String {
        (p.map { $0.valor.isEmpty ? $0.titulo : "\($0.titulo): \($0.valor)" } + [seGuardara]).joined(separator: "\n")
    }
    static var loCambioOtro: String { L.t("Alguien lo cambió antes que tú", "Someone changed it before you") }
    static func loCambioOtro(_ p: CierreAjeno.Perdido) -> String {
        L.t("Sin conexión escribiste esto y no se guardó:", "You typed this offline and it wasn’t saved:")
            + "\n" + (p.valor.isEmpty ? p.titulo : "\(p.titulo): \(p.valor)")
    }

    static func cambios(_ n: Int) -> String {
        n == 1 ? L.t("El banco cambió 1 línea", "The bank changed 1 line")
            : L.t("El banco cambió \(n) líneas", "The bank changed \(n) lines")
    }
    static func viejas(_ n: Int, _ r: ResumenCierre, hace: Bool) -> String {
        let cheques = r.pendientes.filter { $0.dias > 90 }.allSatisfy(esCheque)
        let de = hace ? "de hace más de 90 días" : "de más de 90 días"
        switch (cheques, n == 1) {
        case (true, true): return L.t("1 cheque \(de)", "1 check over 90 days old")
        case (true, false): return L.t("\(n) cheques \(de)", "\(n) checks over 90 days old")
        case (false, true): return L.t("1 partida \(de)", "1 item over 90 days old")
        case (false, false): return L.t("\(n) partidas \(de)", "\(n) items over 90 days old")
        }
    }
    static func cortes(_ a: ResumenCierre.Aviso) -> String {
        a.aviso == "corte_sin_firma"
            ? a.cuantos == 1 ? L.t("1 corte sin segunda firma", "1 batch without second signature")
                : L.t("\(a.cuantos) cortes sin segunda firma", "\(a.cuantos) batches without second signature")
            : a.cuantos == 1 ? L.t("1 corte sin depositar", "1 batch not deposited")
                : L.t("\(a.cuantos) cortes sin depositar", "\(a.cuantos) batches not deposited")
    }
    /// «1 gasto sin comprobante y 1 cheque de más de 90 días».
    static func avisos(_ r: ResumenCierre) -> String {
        var t: [String] = []
        for a in r.avisos where a.cuantos > 0 {
            switch a.aviso {
            case "sin_comprobante": t.append(sinComprobante(a.cuantos))
            case "partida_vieja": t.append(viejas(a.cuantos, r, hace: false))
            case "corte_sin_depositar", "corte_sin_firma": t.append(cortes(a))
            default: break
            }
        }
        guard t.count > 1 else { return t.first ?? "" }
        return t.dropLast().joined(separator: ", ") + L.t(" y ", " and ") + t.last!
    }
}

/// Las partidas por lo que son. Lo que no es ni un depósito ni un pago
/// (un traspaso entre cuentas, algo apuntado antes de tiempo) suma aparte.
struct GrupoPartidas: Identifiable {
    enum Clase: Int { case deposito, pago, otra }
    var clase: Clase
    var partidas: [ResumenCierre.Partida]
    var id: Int { clase.rawValue }
    var suma: Centavos { partidas.reduce(0) { $0 + $1.monto } }

    static func de(_ p: [ResumenCierre.Partida]) -> [GrupoPartidas] {
        Dictionary(grouping: p) { x -> Clase in
            switch x.clase { case "deposito", "ingreso": .deposito; case "gasto": .pago; default: .otra }
        }
        .map { GrupoPartidas(clase: $0.key, partidas: $0.value.sorted { $0.dia > $1.dia }) }
        .sorted { $0.id < $1.id }
    }

    var titulo: String {
        switch clase {
        case .deposito: L.t("Depósitos en tránsito", "Deposits in transit")
        case .pago: L.t("Cheques y pagos sin cobrar", "Outstanding checks and payments")
        case .otra: L.t("Otras partidas", "Other items")
        }
    }
    /// «2 cheques».
    var corta: String {
        let n = partidas.count
        switch clase {
        case .deposito: return n == 1 ? L.t("1 depósito", "1 deposit") : L.t("\(n) depósitos", "\(n) deposits")
        case .pago where partidas.allSatisfy(TextosCierre.esCheque):
            return n == 1 ? L.t("1 cheque", "1 check") : L.t("\(n) cheques", "\(n) checks")
        case .pago: return n == 1 ? L.t("1 pago", "1 payment") : L.t("\(n) pagos", "\(n) payments")
        case .otra: return n == 1 ? L.t("1 más", "1 other") : L.t("\(n) más", "\(n) others")
        }
    }
    /// «2 cheques sin cobrar».
    var cuenta: String {
        let n = partidas.count
        switch clase {
        case .deposito: return n == 1 ? L.t("1 depósito en tránsito", "1 deposit in transit")
            : L.t("\(n) depósitos en tránsito", "\(n) deposits in transit")
        case .pago where partidas.allSatisfy(TextosCierre.esCheque):
            return n == 1 ? L.t("1 cheque sin cobrar", "1 outstanding check") : L.t("\(n) cheques sin cobrar", "\(n) outstanding checks")
        case .pago: return n == 1 ? L.t("1 pago sin cobrar", "1 outstanding payment")
            : L.t("\(n) cheques y pagos sin cobrar", "\(n) outstanding checks and payments")
        case .otra: return n == 1 ? L.t("1 partida más", "1 other item") : L.t("\(n) partidas más", "\(n) other items")
        }
    }
}

// MARK: - C12 a C14 · El candado

struct MesCerrado: Codable, Equatable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "mesCerrado"
    var periodo: String
    /// `por_firmar` o `cerrado`: los dos bloquean.
    var estado: String
    /// Cuándo quedó con todas sus firmas; mientras falta una, cuándo se cerró.
    var cerradoEn: String?
}

/// **Qué meses están cerrados, sabido en el aparato.** Quien de verdad frena es
/// el servidor (`a4_mes_cerrado`); esto sirve para decirlo ANTES de escribir, y
/// también sin conexión: por eso la lista se guarda en la base local, que se
/// vacía sola al cambiar de iglesia. La ve también la secretaria, que no puede
/// leer los cierres.
///
/// Se bloquea todo hasta el último mes cerrado, igual que `cerrado_hasta`:
/// también lo anterior al primer cierre.
@MainActor
@Observable
final class CandadoDeMeses {
    static let compartido = CandadoDeMeses()

    private(set) var meses: [MesCerrado]
    /// Los meses de cada recurrente que se cerraron sin su apunte (C13c).
    private(set) var saltados: [MesSaltado] = []
    /// Lo que el servidor no dejó entrar porque el mes ya estaba cerrado (C14).
    private(set) var noEntro: [NoEntro] = []

    init(_ meses: [MesCerrado] = []) { self.meses = meses }

    var ultimo: String? { meses.map(\.periodo).max() }
    var primero: String? { meses.map(\.periodo).min() }
    /// El mes abierto más antiguo.
    var mesAbierto: String? { ultimo.map { FechasCierre.mover($0, 1) } }

    /// El mes de un instante. **La medianoche UTC justa es un día suelto**: así
    /// se lee una fecha que el servidor guarda sin hora, y allí cuenta como ese
    /// día, no como la noche anterior de la iglesia.
    nonisolated static func periodo(_ fecha: Date) -> String {
        let s = fecha.timeIntervalSince1970
        return String((s.truncatingRemainder(dividingBy: 86_400) == 0 ? FechasCierre.texto(fecha) : FechasCierre.clave(fecha)).prefix(7))
    }
    /// El mes de un depósito o de un traspaso, que se guardan con el día del
    /// aparato y sin hora.
    nonisolated static func periodo(delDia fecha: Date) -> String { String(Fechas.claveDia(fecha).prefix(7)) }

    func bloqueado(_ fecha: Date) -> Bool { bloqueado(periodo: Self.periodo(fecha)) }
    func bloqueado(periodo: String) -> Bool { ultimo.map { periodo <= $0 } ?? false }
    /// Va antes del primer cierre: nadie lo cerró, pero moverlo cambiaría con
    /// cuánto empezó ese primer mes.
    func previo(_ periodo: String) -> Bool { primero.map { periodo < $0 } ?? false }
    /// Solo se reabre el último: los demás van detrás, de uno en uno.
    func esElUltimo(_ periodo: String) -> Bool { periodo == ultimo }
    func estado(_ periodo: String) -> MesCerrado? { meses.first { $0.periodo == periodo } }

    /// **El día 1 del mes abierto más antiguo**, a mediodía en la zona de la
    /// iglesia: a medianoche, en un aparato más al oeste sería el día anterior.
    var primerDiaAbierto: Date? {
        mesAbierto.flatMap { m in
            let n = m.split(separator: "-").compactMap { Int($0) }
            return Fechas.calendarioIglesia.date(from: DateComponents(year: n[0], month: n[1], day: 1, hour: 12))
        }
    }
    /// «1 de noviembre» · «November 1».
    var diaAbiertoLegible: String { mesAbierto.map { FechasCierre.largo($0 + "-01") } ?? "" }

    /// **La línea de un reporte** (C16): «Cerrado el 5 nov» o «Provisional: el
    /// mes no está cerrado». Antes del primer mes cerrado no hay ninguna: esos
    /// meses nadie los iba a cerrar. El que espera la segunda firma todavía no
    /// está cerrado, y su PDF dice lo mismo.
    func linea(_ periodo: String) -> (texto: String, cerrado: Bool)? {
        guard ultimo != nil, !previo(periodo) else { return nil }
        guard let m = estado(periodo), m.estado == "cerrado" else {
            return (L.t("Provisional: el mes no está cerrado", "Provisional: this month isn’t closed"), false)
        }
        guard let d = m.cerradoEn.flatMap(Fechas.desdeISO) else { return (L.t("Cerrado", "Closed"), true) }
        let dia = FechasCierre.corto(FechasCierre.clave(d))
        return (L.t("Cerrado el \(dia)", "Closed \(dia)"), true)
    }

    /// Lo que hay guardado en el aparato, sin esperar a la red.
    func recordar() {
        if ModoRevision.sinLogin {
            guard ModoRevision.casoDeCierre != nil else { return }
            meses = MockCierreRepository.compartido.cerrados
        } else {
            meses = (try? BaseLocal.compartida.cola.read { try MesCerrado.fetchAll($0) }) ?? []
        }
        recordarLoQueQuedoFuera()
    }
    func recordarLoQueQuedoFuera() {
        saltados = MesSaltado.vigentes()
        noEntro = NoEntro.todos()
    }

    /// Pregunta al servidor. **Si no contesta, vale lo guardado**: sin conexión,
    /// el candado sigue puesto.
    func cargar() async {
        if !ModoRevision.sinLogin {
            struct Fila: Decodable {
                let periodo, estado: String
                let cerrado_en: String?
            }
            if let f: [Fila] = try? await supabase.rpc("meses_cerrados").execute().value {
                let nuevos = f.map { MesCerrado(periodo: $0.periodo, estado: $0.estado, cerradoEn: $0.cerrado_en) }
                try? await BaseLocal.compartida.cola.write { db in
                    try MesCerrado.deleteAll(db)
                    for m in nuevos { try m.insert(db) }
                }
            }
        }
        let antes = ultimo
        recordar()
        // **Se reabrió un mes**: lo que se quedó fuera por él ya puede entrar.
        if let antes, ultimo.map({ $0 < antes }) ?? true {
            await NoEntro.reintentar()
            await MotorSincronizacion.compartido.despertarAtascadas()
        }
    }

    /// **Una pareja que ya se contó en un cierre no se deshace** (C12d). Se
    /// pregunta por la línea y no por la fecha: el estado de cuenta de una
    /// tarjeta corta otro día, y una línea del 29 puede no estar en octubre.
    func cierre(deLaLinea uid: String, fecha: String) async -> String? {
        guard ultimo != nil else { return nil }
        if ModoRevision.sinLogin {
            let p = String(fecha.prefix(7))
            return estado(p) == nil ? nil : p
        }
        struct Fila: Decodable { let periodo: String }
        let dentro = "{\"cuentas\":[{\"sin_conciliar\":false,\"lineas\":[\"\(uid)\"]}]}"
        let f: [Fila]? = try? await supabase.from("cierres").select("periodo")
            .eq("church_id", value: churchIdActivo.lowercased()).eq("deleted", value: false)
            .in("estado", values: ["por_firmar", "cerrado"])
            .contains("resumen", value: dentro).limit(1).execute().value
        return f?.first?.periodo
    }

    // MARK: Lo que se dice

    /// «un administrador reabre octubre», o de octubre hacia atrás si hay otros
    /// cerrados encima.
    func quienLoReabre(_ periodo: String) -> String {
        guard let u = ultimo, let p = primero else { return "" }
        let hasta = max(periodo, p)
        if hasta == u {
            let m = FechasCierre.mes(u)
            return L.t("un administrador reabre \(m)", "an administrator reopens \(m)")
        }
        let a = FechasCierre.mes(u), b = FechasCierre.mes(hasta)
        return L.t("un administrador reabre de \(a) a \(b), mes por mes", "an administrator reopens from \(a) back to \(b), month by month")
    }
    /// El nombre del mes, con el año cuando no es el del último cierre.
    func nombre(_ periodo: String) -> String {
        guard let u = ultimo, u.prefix(4) != periodo.prefix(4) else { return FechasCierre.Mes(periodo) }
        return L.t("\(FechasCierre.Mes(periodo)) de \(periodo.prefix(4))", "\(FechasCierre.Mes(periodo)) \(periodo.prefix(4))")
    }
    /// Por qué el saldo de apertura no se toca (C12f).
    var porQueNoLaApertura: String {
        let n = meses.count
        let cuales = n <= 6 ? Self.lista(meses.map(\.periodo)) : L.t("los \(n) meses cerrados", "\(n) closed months")
        let mover = L.t("Cambiar el saldo de apertura movería \(cuales).", "Changing the opening balance would move \(cuales).")
        if n == 1 { return mover + " " + L.t("Para cambiarlo hay que reabrirlo.", "To change it, reopen it.") }
        return mover + " " + L.t("Para cambiarlo hay que reabrirlos todos, del último al primero.",
                                 "To change it, reopen them all, from last to first.")
    }

    /// «julio, agosto, septiembre y octubre».
    static func lista(_ periodos: [String]) -> String {
        let n = periodos.sorted().map(FechasCierre.mes)
        guard n.count > 1 else { return n.first ?? "" }
        let y = L.t("y", "and"), antes = n.dropLast().joined(separator: ", ")
        return "\(antes) \(y) \(n.last!)"
    }
}

/// **Un mes que se cerró antes de que Tamio apuntara un recurrente** (C13c). No
/// se registra solo: alguien elige ponerlo el día 1 del mes abierto o reabrir.
/// Vive en el aparato que lo vio; en otro se calcula igual, de la misma marca.
struct MesSaltado: Codable, Equatable, Identifiable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "mesSaltado"
    var recurrenteId: String
    var periodo: String
    var id: String { MaterializadorRecurrentes.idDelGenerado(recurrenteId: recurrenteId, mes: periodo) }

    enum CodingKeys: String, CodingKey { case recurrenteId, periodo }

    private static var maqueta: [MesSaltado] = []

    static func todos() -> [MesSaltado] {
        if ModoRevision.sinLogin { return maqueta }
        return (try? BaseLocal.compartida.cola.read { try fetchAll($0) }) ?? []
    }
    /// Sin los que ya se decidieron, aquí o en otro aparato: si se registró, su
    /// apunte lleva el id del mes; si se dijo que no, lo dice el Registro.
    static func vigentes() -> [MesSaltado] {
        if ModoRevision.sinLogin { return maqueta }
        let fuera = descartados()
        return (try? BaseLocal.compartida.cola.read { db in
            try fetchAll(db).filter { try !fuera.contains($0.id) && MovimientoFila.fetchOne(db, key: $0.id) == nil }
        }) ?? []
    }
    /// Los meses que alguien decidió no registrar, por su id.
    static func descartados() -> Set<String> {
        if ModoRevision.sinLogin { return maquetaDescartados }
        let filas = (try? BaseLocal.compartida.cola.read { db in
            try ApunteFila.filter(Column("tipo") == TipoSuceso.recurrenteSaltado.rawValue && Column("borrado") == false).fetchAll(db)
        }) ?? []
        return Set(filas.compactMap { OfflineRegistroRepository.aApunte($0).datos["recurrente"] })
    }
    private static var maquetaDescartados: Set<String> = []
    /// En la maqueta el Registro no se consulta: se recuerda aquí.
    static func descartarEnMaqueta(_ s: MesSaltado) { if ModoRevision.sinLogin { maquetaDescartados.insert(s.id) } }

    static func apuntar(_ s: MesSaltado) {
        if ModoRevision.sinLogin {
            if !maqueta.contains(s) { maqueta.append(s) }
        } else {
            _ = try? BaseLocal.compartida.cola.write { try s.insert($0, onConflict: .ignore) }
        }
    }
    static func quitar(_ s: MesSaltado) {
        if ModoRevision.sinLogin {
            maqueta.removeAll { $0 == s }
        } else {
            _ = try? BaseLocal.compartida.cola.write { db in
                try filter(Column("recurrenteId") == s.recurrenteId && Column("periodo") == s.periodo).deleteAll(db)
            }
        }
    }
}

/// **Lo que se hizo sin conexión y llegó con el mes ya cerrado** (C14): un
/// movimiento, un depósito o un traspaso nuevos, o un cambio en algo que ya
/// estaba. No cuenta en ningún total, y se queda aquí entero hasta que alguien
/// decide qué hacer con él.
struct NoEntro: Codable, Equatable, Identifiable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "noEntro"
    enum Clase: String { case movimiento, deposito, traspaso = "traspasoFondo" }

    var id: String
    /// Como en la cola.
    var entidad = Clase.movimiento.rawValue
    /// `crear`, `actualizar` o `eliminar`, como en la cola.
    var operacion: String
    /// La fila tal como se escribió aquí, en JSON.
    var fila: String
    /// Cómo está en el servidor lo que se quiso cambiar. En un depósito, su
    /// corte, que vuelve a estar abierto.
    var antes: String?
    /// En un depósito, cuánto era efectivo.
    var efectivo: Int?
    /// La cola es de quien tiene la sesión: al salir se vacía.
    var autor = ""
    var periodo: String
    /// Ponerle otra fecha lo resuelve. Con un cambio o una baja, no: moverlo
    /// también es cambiarlo.
    var sePuedeMover: Bool
    var creadoEn: Double

    static func json(_ x: some Encodable) throws -> String { String(decoding: try JSONEncoder().encode(x), as: UTF8.self) }
    private func leer<T: Decodable>(_ s: String?) -> T? { s.flatMap { try? JSONDecoder().decode(T.self, from: Data($0.utf8)) } }

    var clase: Clase { Clase(rawValue: entidad) ?? .movimiento }
    var movimiento: Movimiento? { clase == .movimiento ? (leer(fila) as MovimientoFila?)?.movimiento : nil }
    var movimientoAntes: Movimiento? { clase == .movimiento ? (leer(antes) as MovimientoFila?)?.movimiento : nil }
    var deposito: DepositoFila? { clase == .deposito ? leer(fila) : nil }
    var corte: CorteFila? { clase == .deposito ? leer(antes) : nil }
    var traspaso: TraspasoFondoFila? { clase == .traspaso ? leer(fila) : nil }
    var traspasoAntes: TraspasoFondoFila? { clase == .traspaso ? leer(antes) : nil }
    var esAlta: Bool { operacion == OperacionPendiente.Operacion.crear.rawValue }
    var esBaja: Bool { operacion == OperacionPendiente.Operacion.eliminar.rawValue }

    /// «2026-10-31», la que se le puso.
    var dia: String {
        switch clase {
        case .movimiento: movimiento.map { FechasCierre.clave($0.fecha) } ?? periodo + "-01"
        case .deposito: FechasCierre.dia(deposito?.fecha ?? periodo + "-01")
        case .traspaso: FechasCierre.dia(traspaso?.fecha ?? periodo + "-01")
        }
    }

    private static var maqueta: [NoEntro]?

    static func todos() -> [NoEntro] {
        if ModoRevision.sinLogin {
            if maqueta == nil { maqueta = MockCierreRepository.compartido.noEntro }
            return maqueta ?? []
        }
        return (try? BaseLocal.compartida.cola.read { try order(Column("creadoEn")).fetchAll($0) }) ?? []
    }

    /// **Con otra fecha, el mismo apunte**: entra como si se anotara ahora, con
    /// su id, para que una subida que sí llegó a medias no lo duplique.
    func entrar(con fecha: Date? = nil) async throws {
        try SoloLectura.comprobar()
        let op = OperacionPendiente.Operacion(rawValue: operacion) ?? .crear
        let cola = BaseLocal.compartida.cola, prueba = ModoRevision.sinLogin
        switch clase {
        case .movimiento:
            guard var f: MovimientoFila = leer(fila) else { return }
            if let fecha { f.fecha = fecha.timeIntervalSince1970 }
            let fila = f
            if prueba {
                if esAlta { try await repositorioMovimientos().crear(fila.movimiento) } else { try await repositorioMovimientos().actualizar(fila.movimiento) }
            } else {
                try await cola.write { db in
                    try fila.save(db)
                    try OfflineMovimientosRepository.encolarOtra(db, entidad: "movimiento", id: fila.id, operacion: op)
                }
            }
        case .deposito:
            guard var d = deposito, let corte else { return }
            if let fecha { d.fecha = Fechas.claveDia(fecha); d.periodo = Fechas.clavePeriodo(fecha) }
            // Mientras esperaba, el dinero seguía en caja y se pudo depositar
            // otra vez: entonces este sobra.
            let abierto = prueba ? true : try await cola.read { db in
                try CorteFila.fetchOne(db, key: corte.id).map { $0.estado == CorteFila.abierto && !$0.borrado } ?? false
            }
            let deposito = d.deposito
            if abierto, fecha != nil || prueba {
                try await repositorioDepositos().registrarDeposito(corteId: corte.id, deposito)
            } else if abierto {
                // Con su fecha de siempre, el Registro ya lo dice: se apuntó al hacerlo.
                try await cola.write { _ = try OfflineDepositosRepository.enganchar(deposito, corteId: corte.id, $0) }
            }
        case .traspaso:
            guard var x = traspaso else { return }
            if let fecha { x.fecha = Fechas.claveDia(fecha) }
            let fila = x
            if prueba { try await repositorioFondos().guardar(fila.traspaso) } else {
                try await cola.write { db in
                    try fila.save(db)
                    try OfflineMovimientosRepository.encolarOtra(db, entidad: Clase.traspaso.rawValue, id: fila.id, operacion: op)
                }
            }
        }
        try await quitar()
    }

    /// Descartar deja apunte en el Registro: es dinero que alguien anotó.
    func descartar() async throws {
        try SoloLectura.comprobar()
        if let m = movimiento, esAlta {
            await anotarSuceso(.movEliminado, [
                "concepto": (m.nota?.isEmpty == false ? m.nota! : m.categoriaCompleta),
                "monto": "\(Money.fmt(m.monto)) \(Money.codigo)",
                "folio": m.folio, "tipoMovimiento": m.esIngreso ? "ingreso" : "gasto"])
        } else {
            let f = await FichaNoEntro(self, fondos: (try? await repositorioFondos().fondos()) ?? [])
            await anotarSuceso(.noEntroDescartado, [
                "que": esAlta ? entidad : esBaja ? "baja" : "cambio", "concepto": f?.nombre ?? "",
                "monto": "\(Money.fmt(abs(f?.cifra ?? 0))) \(Money.codigo)", "periodo": periodo])
        }
        if let foto = deposito?.archivoLocal { RecibosLocales.borrar(foto) }
        try await quitar()
    }

    private func quitar() async throws {
        if ModoRevision.sinLogin { Self.maqueta?.removeAll { $0.id == id } }
        else { let uid = id; _ = try await BaseLocal.compartida.cola.write { try Self.deleteOne($0, key: uid) } }
        await CandadoDeMeses.compartido.recordarLoQueQuedoFuera()
    }

    /// Al reabrirse el mes entran solos: ya no hay nada que decidir.
    static func reintentar() async {
        let candado = await CandadoDeMeses.compartido
        for n in todos() {
            guard await !candado.bloqueado(periodo: String(n.dia.prefix(7))), await !candado.bloqueado(periodo: n.periodo) else { continue }
            try? await n.entrar()
        }
    }
}

/// Lo que se dice de algo que no entró, en los tres aparatos.
struct FichaNoEntro: Equatable {
    struct Dato: Equatable { var rotulo: String; var detalle: String?; var valor: String; var fuerte = false }
    /// «Corte del sáb 31 oct», «De General a Benevolencia», «Ferretería El Clavo».
    var nombre = ""
    var debajo = ""
    /// Con signo solo en un movimiento: ni un depósito ni un traspaso entran o salen.
    var cifra: Centavos = 0
    var conSigno = false
    /// En la lista: «No entró: octubre está cerrado» y «Depósito · 31 oct».
    var enLista = ""
    var detalleLista = ""
    var simbolo = "lock"
    var titulo = ""
    var texto = ""
    var tituloDatos = L.t("Datos", "Details")
    var datos: [Dato] = []
    var descartar = L.t("Descartar", "Discard")
    var alDescartar = ""

    @MainActor
    init?(_ n: NoEntro, fondos: [Fondo]) {
        let mes = FechasCierre.mes(n.periodo), Mes = FechasCierre.Mes(n.periodo)
        let dia = FechasCierre.largo(FechasCierre.clave(Date(timeIntervalSince1970: n.creadoEn)))
        let corto = FechasCierre.corto(n.dia)
        let aparato = Apunte(id: "", tipo: .nota, datos: ["dispositivo": Apunte.dispositivoActual], autor: "", creadoEn: Date()).dispositivo
        let autor = n.autor.isEmpty ? n.movimiento?.registradoPor ?? n.traspaso?.registradoPor ?? "" : n.autor
        let quien = autor.split(separator: " ").first.map(String.init) ?? L.t("Alguien", "Someone")
        let firma = [autor, aparato ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
        let cerro = L.t(" El mes se cerró antes de que subiera.", " The month was closed before it uploaded.")
        func fondo(_ id: String?) -> String {
            fondos.first { $0.id == id }?.nombre ?? L.t("General", "General")
        }
        func deA(_ t: TraspasoFondoFila) -> String {
            L.t("De \(fondo(t.deFondo)) a \(fondo(t.aFondo))", "From \(fondo(t.deFondo)) to \(fondo(t.aFondo))")
        }

        switch n.clase {
        case .movimiento:
            guard let m = n.movimiento else { return nil }
            let x = n.movimientoAntes ?? m
            nombre = (x.nota?.isEmpty == false ? x.nota! : x.titular).trimmingCharacters(in: .whitespaces)
            debajo = FechasCierre.conDia(FechasCierre.clave(x.fecha))
            cifra = x.esIngreso ? x.monto : -x.monto
            conSigno = true
            datos = [.init(rotulo: L.t("Categoría", "Category"), valor: Catalogos.etiquetaDeCategoria(m.categoria)),
                     .init(rotulo: L.t("Método", "Method"), valor: Catalogos.etiquetaDeMetodo(m.metodo)),
                     .init(rotulo: L.t("Anotó", "Recorded by"), valor: firma)]
            texto = L.t("\(quien) lo anotó sin conexión el \(dia).", "\(quien) recorded it offline on \(dia).") + cerro
                + L.t(" No se perdió: está aquí y todavía no cuenta.", " It isn’t lost: it’s here and doesn’t count yet.")
            if !n.esAlta {
                cambio(n, mes, quien, dia, corto, sigue: x.esIngreso ? L.t("El ingreso sigue como estaba.", "The income stays as it was.")
                       : L.t("El gasto sigue como estaba.", "The expense stays as it was."))
                func dinero(_ y: Movimiento) -> String { Money.firmado(y.monto, ingreso: y.esIngreso) }
                func que(_ y: Movimiento) -> String { y.nota?.isEmpty == false ? y.nota! : y.titular }
                comparar(n, [(L.t("Importe", "Amount"), dinero(x), dinero(m)),
                             (L.t("Fecha", "Date"), FechasCierre.corto(FechasCierre.clave(x.fecha)), corto),
                             (L.t("Concepto", "Description"), que(x), que(m)),
                             (L.t("Categoría", "Category"), Catalogos.etiquetaDeCategoria(x.categoria), Catalogos.etiquetaDeCategoria(m.categoria)),
                             (L.t("Método", "Method"), Catalogos.etiquetaDeMetodo(x.metodo), Catalogos.etiquetaDeMetodo(m.metodo)),
                             (L.t("Fondo", "Fund"), fondo(x.fondo), fondo(m.fondo))])
            }

        case .deposito:
            guard let d = n.deposito else { return nil }
            nombre = n.corte?.titulo ?? L.t("Depósito", "Deposit")
            cifra = d.monto
            let billetes = n.efectivo ?? d.monto, otros = d.monto - billetes
            debajo = [otros == 0 ? L.t("Efectivo", "Cash") : billetes == 0 ? L.t("Cheques", "Checks") : L.t("Efectivo y cheques", "Cash and checks"),
                      d.cuenta].filter { !$0.isEmpty }.joined(separator: " · ")
            simbolo = "building.columns"
            enLista = L.t("Depósito", "Deposit")
            texto = L.t("\(quien) registró este depósito sin conexión el \(dia).", "\(quien) recorded this deposit offline on \(dia).") + cerro
                + L.t(" El dinero sigue en caja, sin depositar.", " The money is still in the cash box, undeposited.")
            datos = [.init(rotulo: L.t("Lleva", "Contains"),
                           valor: otros == 0 ? L.t("\(Money.fmt(billetes)) en efectivo", "\(Money.fmt(billetes)) in cash")
                           : billetes == 0 ? L.t("\(Money.fmt(otros)) en cheques", "\(Money.fmt(otros)) in checks")
                           : L.t("\(Money.fmt(billetes)) en efectivo y \(Money.fmt(otros)) en cheques",
                                 "\(Money.fmt(billetes)) in cash and \(Money.fmt(otros)) in checks")),
                     .init(rotulo: L.t("Anotó", "Recorded by"), valor: firma)]

        case .traspaso:
            guard let t = n.traspaso else { return nil }
            let x = n.traspasoAntes ?? t
            nombre = deA(x)
            debajo = FechasCierre.conDia(FechasCierre.dia(x.fecha))
            cifra = x.monto
            simbolo = "arrow.left.arrow.right"
            enLista = L.t("Traspaso", "Transfer")
            datos = [.init(rotulo: L.t("Motivo", "Reason"), valor: t.motivo ?? ""), .init(rotulo: L.t("Hizo", "Made by"), valor: firma)]
                .filter { !$0.valor.isEmpty }
            texto = L.t("\(quien) hizo este traspaso sin conexión el \(dia).", "\(quien) made this transfer offline on \(dia).") + cerro
                + L.t(" Los dos fondos siguen como estaban.", " Both funds stay as they were.")
            if !n.esAlta {
                cambio(n, mes, quien, dia, corto, sigue: L.t("El traspaso sigue como estaba.", "The transfer stays as it was."))
                comparar(n, [(L.t("Importe", "Amount"), Money.fmt(x.monto), Money.fmt(t.monto)),
                             (L.t("Fecha", "Date"), FechasCierre.corto(FechasCierre.dia(x.fecha)), corto),
                             (L.t("Fondos", "Funds"), deA(x), deA(t)),
                             (L.t("Motivo", "Reason"), x.motivo ?? "", t.motivo ?? "")])
            }
        }
        if n.esAlta {
            detalleLista = (n.clase == .movimiento ? nombre : enLista) + " · " + corto
            enLista = L.t("No entró: \(mes) está cerrado", "Didn’t go in: \(Mes) is closed")
            titulo = L.t("No entró: \(mes) ya estaba cerrado", "Didn’t go in: \(Mes) was already closed")
            alDescartar = n.clase == .deposito ? L.t("El dinero se queda en caja, sin depositar. Queda apuntado en el Registro.",
                                                     "The money stays in the cash box, undeposited. It stays noted in the Log.")
                : n.clase == .traspaso ? L.t("Los dos fondos se quedan como están. Queda apuntado en el Registro.",
                                             "Both funds stay as they are. It stays noted in the Log.")
                : L.t("No contará en ningún mes. Queda apuntado en el Registro.", "It won’t count in any month. It stays noted in the Log.")
        }
    }

    private mutating func cambio(_ n: NoEntro, _ mes: String, _ quien: String, _ dia: String, _ corto: String, sigue: String) {
        let Mes = FechasCierre.Mes(n.periodo)
        simbolo = n.esBaja ? "trash" : "pencil"
        enLista = n.esBaja ? L.t("El borrado no entró", "The deletion didn’t go in") : L.t("El cambio no entró", "The change didn’t go in")
        detalleLista = nombre + " · " + FechasCierre.corto(n.diaAntes)
        titulo = enLista + L.t(": \(mes) ya estaba cerrado", ": \(Mes) was already closed")
        texto = (n.esBaja ? L.t("\(quien) lo borró sin conexión el \(dia). ", "\(quien) deleted it offline on \(dia). ")
                 : L.t("\(quien) lo cambió sin conexión el \(dia). ", "\(quien) changed it offline on \(dia). ")) + sigue
        descartar = n.esBaja ? L.t("Descartar el borrado", "Discard the deletion") : L.t("Descartar el cambio", "Discard the change")
        alDescartar = sigue + L.t(" Queda apuntado en el Registro.", " It stays noted in the Log.")
    }

    /// Lo que decía, lo que se quiso poner y cómo sigue, de cada campo que cambia.
    private mutating func comparar(_ n: NoEntro, _ campos: [(String, String, String)]) {
        let distintos = campos.filter { $0.1 != $0.2 }
        guard !n.esBaja, !distintos.isEmpty else { return }
        tituloDatos = L.t("Lo que se quiso cambiar", "What was going to change")
        datos = distintos.flatMap { c, decia, puso in
            [Dato(rotulo: L.t("\(c) que decía", "\(c) before"), valor: decia.isEmpty ? "—" : decia),
             Dato(rotulo: L.t("\(c) que se quiso poner", "\(c) they entered"), valor: puso.isEmpty ? "—" : puso),
             Dato(rotulo: L.t("\(c) ahora", "\(c) now"), detalle: L.t("Sigue como estaba", "Stays as it was"), valor: decia.isEmpty ? "—" : decia, fuerte: true)]
        }
    }
}

extension NoEntro {
    /// El día que tiene en el servidor lo que se quiso cambiar.
    var diaAntes: String {
        movimientoAntes.map { FechasCierre.clave($0.fecha) } ?? traspasoAntes.map { FechasCierre.dia($0.fecha) } ?? dia
    }
}

/// **Lo del cierre que espera en Por revisar** (C14, C15 y C17). Se calcula,
/// como el resto de la bandeja; ninguno sale antes del primer cierre.
@MainActor
enum AvisosDelCierre {
    static func asuntos() async -> [Revision] {
        let candado = CandadoDeMeses.compartido, vm = CierreViewModel.compartido
        guard candado.ultimo != nil else { return [] }
        // La vuelta de sincronización sabe qué meses están cerrados; quién los
        // cerró y qué cambió el banco solo lo sabe el cierre, que se relee
        // cuando no coinciden.
        if !vm.cargado || candado.meses.contains(where: { vm.vigente($0.periodo)?.estado.rawValue != $0.estado }) { await vm.cargar() }
        let fondos = candado.noEntro.isEmpty ? [] : (try? await repositorioFondos().fondos()) ?? []
        return firmas(vm) + candado.noEntro.compactMap { quedoFuera($0, fondos) } + banco(vm)
    }

    /// Solo a quien puede darla.
    private static func firmas(_ vm: CierreViewModel) -> [Revision] {
        vm.cierres.filter { vm.puedeFirmar($0) }.map { c in
            let mes = FechasCierre.mes(c.periodo), quien = c.cerradoPor ?? "", dia = c.cerradoEn.map(FechasCierre.dia) ?? ""
            let cuando = dia == vm.hoyClave ? L.t("hoy", "today") : L.t("el \(FechasCierre.largo(dia))", "on \(FechasCierre.largo(dia))")
            var r = Revision(id: "ci-\(c.uid)-firma", tipo: .firmaCierre, concepto: L.t("Falta la segunda firma", "Second signature missing"),
                             detalleLista: L.t("\(quien) cerró \(mes) \(cuando)", "\(quien) closed \(mes) \(cuando)"),
                             descripcion: L.t("Revisa las cifras y firma, o devuélvelo con una nota.", "Review the figures and sign, or send it back with a note."),
                             seccionTitulo: L.t("EL CIERRE", "THE CLOSE"),
                             campos: [.init(label: L.t("Mes", "Month"), valor: FechasCierre.mesAnio(c.periodo)),
                                      .init(label: L.t("Cerró", "Closed by"), valor: quien),
                                      .init(label: L.t("Saldo", "Balance"), valor: Money.saldo(c.resumen?.libros.fin ?? 0))],
                             acciones: [.init(label: L.t("Ver el cierre", "View the close"), kind: .verCierre, prominente: true)])
            r.cierrePeriodo = c.periodo
            return r
        }
    }

    private static func banco(_ vm: CierreViewModel) -> [Revision] {
        vm.cambios.values.sorted { $0.periodo > $1.periodo }.map { b in
            let n = b.cambios.count, x = b.cambios.first
            let detalle = n == 1 ? [x?.nombre, x?.dia.map(FechasCierre.corto)].compactMap { $0 }.joined(separator: " · ")
                : L.t("\(x?.nombre ?? "") y \(n - 1) más", "\(x?.nombre ?? "") and \(n - 1) more")
            var r = Revision(id: "ci-\(b.uid)-banco", tipo: .bancoCambio, concepto: TextosCierre.cambios(n), detalleLista: detalle,
                             descripcion: L.t("El mes sigue cerrado con las cifras de antes.", "The month stays closed with the earlier figures."),
                             seccionTitulo: L.t("EL CIERRE", "THE CLOSE"),
                             campos: b.cambios.map { .init(label: $0.nombre, valor: [$0.antes, $0.ahora].map { $0.map { Money.saldo($0) } ?? "—" }.joined(separator: " → ")) },
                             acciones: [.init(label: L.t("Ver el cierre", "View the close"), kind: .verCierre, prominente: true)])
            r.cierrePeriodo = b.periodo
            r.cifra = abs(b.cambios.reduce(0) { $0 + $1.diferencia })
            return r
        }
    }

    private static func quedoFuera(_ n: NoEntro, _ fondos: [Fondo]) -> Revision? {
        guard let f = FichaNoEntro(n, fondos: fondos) else { return nil }
        let abierto = CandadoDeMeses.compartido.diaAbiertoLegible
        var r = Revision(id: "ne-\(n.id)-noEntro", tipo: .noEntro, concepto: f.nombre, detalleLista: f.detalleLista, descripcion: f.texto,
                         seccionTitulo: f.tituloDatos.uppercased(),
                         campos: f.datos.map { .init(label: $0.rotulo, valor: $0.valor) },
                         acciones: (n.sePuedeMover ? [.init(label: L.t("Usar el \(abierto)", "Use \(abierto)"), kind: .usarDiaAbierto, prominente: true)] : [])
                            + [.init(label: f.descartar, kind: .descartar)],
                         esGasto: f.conSigno && f.cifra < 0)
        r.notaPie = f.enLista
        r.cierrePeriodo = n.periodo
        r.cifra = f.cifra
        r.noEntro = n
        r.ficha = f
        return r
    }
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
    func pasos(_ detalle: DetalleCierre, saldosAMano: Bool = true) -> [PasoCierre] {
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
                           titulo: c.rotulo, detalle: texto(c, suyas, detalle.bancos[c.cuenta])))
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
        // Sin banco, los saldos se escriben ahí mismo (C21).
        let sinSaldos = sinBanco && !saldosAMano
        p.append(.init(clase: .iglesia, estado: sinSaldos ? .impide : !listo ? .espera : motivo ? .impide : .hecho,
                       titulo: L.t("La iglesia entera", "The whole church"),
                       detalle: sinSaldos ? L.t("Escribe el saldo de cada cuenta", "Enter each account’s balance")
                       : !listo ? L.t("Se calcula al terminar lo de arriba", "Calculated once the steps above are done")
                       : sinExplicar == 0 ? L.t("Cuadra: sin explicar \(Money.fmt(0))", "Balances: unexplained \(Money.fmt(0))")
                       : L.t("Sin explicar \(Money.saldo(sinExplicar))", "Unexplained \(Money.saldo(sinExplicar))")))
        return p
    }

    private func texto(_ c: Cuenta, _ faltan: [Falta], _ banco: DetalleCierre.Banco?) -> String {
        let claves = Set(faltan.map(\.falta))
        if c.sinConciliar && c.saldoFinal != nil { return L.t("Sin conciliar con el banco", "Not reconciled with the bank") }
        if let e = c.espera(banco, diferencia: c.diferencia) { return e.titulo(periodo) }
        if claves.contains("saldo_final") {
            return L.t("Falta el saldo del estado de cuenta", "Statement balance missing")
        }
        if claves.contains("saldo_inicial") { return L.t("Falta el saldo inicial", "Starting balance missing") }
        if claves.contains("corte") { return L.t("Revisa la fecha de corte", "Check the statement date") }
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
    /// Las cuentas que tocará conciliar, para la primera vez (C20).
    private(set) var porEmpezar: [CuentaPorEmpezar] = []
    /// Lo que el banco cambió en un mes cerrado y nadie ha anotado, por uid.
    private(set) var cambios: [String: CambiosDelBanco] = [:]
    var error: String?

    /// **Alguien cerró el mes** mientras se escribía aquí (C23). Primero espera:
    /// si se estaba en una hoja, el aviso no puede salir hasta que se vaya.
    var ajeno: CierreAjeno?
    @ObservationIgnored private var ajenoEnEspera: CierreAjeno?
    func avisarDelCierreAjeno() {
        guard let a = ajenoEnEspera else { return }
        ajenoEnEspera = nil
        ajeno = a
    }

    /// Cerrar, firmar, devolver y reabrir los hace el servidor: sin conexión
    /// sus botones salen apagados.
    private(set) var conConexion = true
    @ObservationIgnored private let red = NWPathMonitor()

    init(repo: CierreRepository = repositorioCierre()) {
        self.repo = repo
        red.pathUpdateHandler = { [weak self] camino in
            let hay = camino.status == .satisfied
            Task { @MainActor in
                guard let self else { return }
                let vuelve = hay && !self.conConexion
                self.conConexion = hay
                if vuelve { await self.volvioLaRed() }
            }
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
            if primero == nil { porEmpezar = await repo.porEmpezar() }
            if ultimoCerrado != nil {
                let c = (try? await repo.cambiosDelBanco()) ?? Array(cambios.values)
                cambios = Dictionary(c.map { ($0.uid, $0) }, uniquingKeysWith: { a, _ in a })
            }
            error = nil
            if let p = porCerrar, let c = vigente(p) { await calcular(c.uid) }
            // Cerrar, devolver o reabrir cambia lo que se puede tocar en toda la app.
            if self === Self.compartido { await CandadoDeMeses.compartido.cargar() }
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
    /// Uno reabierto que se dejó por otro mes ya no cuenta (C20d).
    var primero: String? { cierres.filter { $0.estado != .reabierto }.map(\.periodo).min() }
    /// **El primero, mientras no se cierre, se puede cambiar por otro** (C20c).
    func esElPrimero(_ c: CierreFila) -> Bool { c.estado == .preparando && ultimoCerrado == nil && c.periodo == primero }

    /// **El que toca** (C1): el más antiguo sin cerrar. Con uno esperando firma,
    /// ese. Nulo si el siguiente aún no termina, o si nunca se empezó (C20).
    var porCerrar: String? {
        if let p = cierres.filter({ $0.estado == .porFirmar }).map(\.periodo).min() { return p }
        let p = ultimoCerrado.map { FechasCierre.mover($0, 1) } ?? primero
        return p.flatMap { $0 < mesEnCurso ? $0 : nil }
    }

    /// Los que se pueden elegir la primera vez: los dos últimos que terminaron
    /// y, en «Otro mes», los de los dos años anteriores.
    var paraEmpezar: [String] { (1...24).map { FechasCierre.mover(mesEnCurso, -$0) } }

    /// **Lo primero, con cuánto empezó cada cuenta** (C20b): mientras no haya
    /// ningún cierre del que salga y falte alguno.
    func faltaInicio(_ periodo: String) -> Bool {
        guard ultimoCerrado == nil else { return false }
        guard let c = vigente(periodo) else { return !porEmpezar.isEmpty }
        return resumen(c.uid)?.cuentas.contains { !$0.sinConciliar && !$0.encadenada && $0.saldoInicial == nil } ?? false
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

    /// El que se acaba de dejar por otro. La pantalla de un mes lo empieza ella
    /// sola al abrirse, y la que se está cerrando volvería a crearlo.
    @ObservationIgnored private var dejado: String?
    func entrar(_ periodo: String) async { if periodo != dejado { await empezar(periodo) } }
    /// Elegirlo a propósito sí vale, aunque sea el mismo.
    func elegir(_ periodo: String) { if dejado == periodo { dejado = nil } }

    /// Borra lo escrito y deja elegir mes otra vez. Los movimientos se quedan.
    func empezarPorOtro(_ uid: String) async throws {
        try await repo.empezarPorOtro(uid)
        dejado = cierre(uid)?.periodo
        resumenes[uid] = nil; detalles[uid] = nil
        cierres.removeAll { $0.uid == uid }
        await cargar()
        // Las líneas del papel se van con lo escrito.
        await MotorSincronizacion.compartido.sincronizar()
    }

    func calcular(_ uid: String) async {
        guard let c = cierre(uid), !c.bloquea else { return }
        do {
            let r = try await repo.calcular(uid)
            detalles[uid] = await repo.detalle(periodo: c.periodo)
            resumenes[uid] = r
            error = nil
            await reintentar(uid)
        } catch { self.error = error.localizedDescription }
    }

    /// Lo guardado al cerrar si está cerrado; si no, lo último calculado.
    func resumen(_ uid: String) -> ResumenCierre? {
        guard let c = cierre(uid) else { return nil }
        return c.bloquea || c.estado == .reabierto ? c.resumen : resumenes[uid]
    }
    func pasos(_ uid: String) -> [PasoCierre] {
        resumen(uid)?.pasos(detalles[uid] ?? DetalleCierre(), saldosAMano: !(cierre(uid)?.aMano.isEmpty ?? true)) ?? []
    }

    func lineas(_ c: ResumenCierre.Cuenta) async -> [LineaCierre] {
        await repo.lineas(cuenta: c.cuenta, desde: c.desde, hasta: c.hasta)
    }

    func guardar(_ uid: String, _ cambio: CambioCierre) async throws {
        do { try await repo.guardar(uid, cambio) } catch FalloCierre.yaCerrado {
            if let k = cambio.campo { olvidar(uid, k) }
            await seCerro(uid, cambio.perdido(resumen(uid)))
            throw FalloCierre.yaCerrado
        } catch FalloCierre.sinConexion {
            apartar(uid, cambio)
            throw FalloCierre.sinConexion
        }
        if let k = cambio.campo { olvidar(uid, k) }
        if !reintentando { choque = nil }
        cierres = try await repo.cierres()
        await calcular(uid)
    }

    // MARK: Lo que se escribió sin conexión

    /// **Estos campos se guardan solos al salir de la pantalla**, y sin red lo
    /// escrito se perdía sin que nadie lo dijera (26-dic): al volver a entrar, el
    /// campo estaba vacío. Se conserva aquí y se manda cuando vuelve la red.
    ///
    /// **Solo en memoria**: si Tamio se cierra, se pierde, y el aviso lo dice.
    /// Preparar el mes entero sin conexión es otra cosa y sigue sin estar
    /// (`ServidorCierreRepository`).
    struct SinGuardar: Identifiable {
        var uid: String
        var cambio: CambioCierre
        /// Lo que había en el servidor cuando se escribió.
        var habia: String
        var quien: String
        var id: String { uid + (cambio.campo ?? "") }
    }
    private(set) var sinGuardar: [SinGuardar] = []
    /// Lo que no se mandó porque otra persona cambió ese campo mientras tanto.
    var choque: CierreAjeno.Perdido?
    @ObservationIgnored private var reintentando = false

    func borrador(_ uid: String, _ campo: String) -> CambioCierre? {
        sinGuardar.first { $0.uid == uid && $0.cambio.campo == campo }?.cambio
    }
    func quedaSinGuardar(_ uid: String, cuenta: String) -> Bool {
        borrador(uid, "saldo-" + cuenta) != nil || borrador(uid, "corte-" + cuenta) != nil
    }
    /// Lo que enseña cada campo: lo escrito, o lo que hay en el servidor.
    func saldoEscrito(_ uid: String, _ c: ResumenCierre.Cuenta) -> Centavos? {
        if case .saldoFinal(_, let s)? = borrador(uid, "saldo-" + c.cuenta) { return s }
        return c.saldoFinal
    }
    func corteEscrito(_ uid: String, _ c: ResumenCierre.Cuenta) -> String {
        if case .corte(_, let d)? = borrador(uid, "corte-" + c.cuenta) { return d }
        return c.hasta
    }
    func motivoEscrito(_ uid: String) -> String? {
        if case .motivo(let t)? = borrador(uid, "motivo") { return t }
        return nil
    }
    func fueraEscrito(_ uid: String) -> (total: Centavos, aMano: [SaldoAMano]) {
        if case .cuentasFuera(let c, let m)? = borrador(uid, "fuera") { return (c, m) }
        return (cierre(uid)?.cuentasFuera ?? 0, cierre(uid)?.aMano ?? [])
    }

    private func apartar(_ uid: String, _ cambio: CambioCierre) {
        guard let k = cambio.campo else { return }
        olvidar(uid, k)
        sinGuardar.append(.init(uid: uid, cambio: cambio, habia: cambio.guardado(cierre(uid), resumen(uid)), quien: autorActual))
    }
    /// También cuando se vuelve a dejar el campo como estaba.
    func olvidar(_ uid: String, _ campo: String) {
        sinGuardar.removeAll { $0.uid == uid && $0.cambio.campo == campo }
    }
    func olvidarTodo() { sinGuardar = []; choque = nil }

    /// El aviso de que hay red llega antes de que la red conteste.
    private func volvioLaRed() async {
        for segundos in [1, 5, 15] where !sinGuardar.isEmpty {
            try? await Task.sleep(for: .seconds(segundos))
            for uid in Set(sinGuardar.map(\.uid)) { await calcular(uid) }
        }
    }

    /// Después de calcular, que es cuando se sabe qué hay en el servidor. **Lo
    /// que otra persona cambió mientras tanto no se pisa**: se enseña.
    private func reintentar(_ uid: String) async {
        guard !reintentando, sinGuardar.contains(where: { $0.uid == uid }) else { return }
        reintentando = true
        defer { reintentando = false }
        guard let nuevos = try? await repo.cierres() else { return }
        cierres = nuevos
        for s in sinGuardar where s.uid == uid {
            let ahora = s.cambio.guardado(cierre(uid), resumen(uid)), campo = s.cambio.campo ?? ""
            if ahora == s.cambio.valor || s.quien != autorActual { olvidar(uid, campo); continue }
            guard ahora == s.habia else {
                olvidar(uid, campo)
                choque = s.cambio.perdido(resumen(uid))
                continue
            }
            do { try await guardar(uid, s.cambio) } catch FalloCierre.yaCerrado { avisarDelCierreAjeno() } catch {}
        }
    }

    /// Lo guardado antes del cierre entró; esto último, no.
    private func seCerro(_ uid: String, _ perdido: CierreAjeno.Perdido?) async {
        cierres = (try? await repo.cierres()) ?? cierres
        guard cierre(uid)?.bloquea == true else { return }
        ajenoEnEspera = CierreAjeno(uid: uid, perdido: perdido)
    }
    func candidatas(_ periodo: String) async -> [ResumenCierre.Partida] { await repo.candidatas(antesDe: periodo) }
    /// Los días en que pudo cortar el estado de cuenta de antes (C20b).
    func mesAnterior(_ periodo: String) -> ClosedRange<Date> {
        let p = FechasCierre.mover(periodo, -1)
        return FechasCierre.fecha(p)...FechasCierre.fecha(FechasCierre.finDeMes(p))
    }
    func previas(_ uid: String) async -> [String] { await repo.previas(uid) }
    func cuentasAMano() async -> [String] { await repo.cuentasAMano() }
    func cuandoCambio(_ linea: String) async -> String? { await repo.cuandoCambio(linea) }
    func anotar(_ c: CambiosDelBanco) async throws { try await mover(c.uid) { try await repo.anotar(c.uid, huella: c.huella) } }

    func apuntar(_ uid: String, _ cargo: CargoDelPapel) async throws {
        try await repo.apuntar(cargo)
        await calcular(uid)
    }

    func cerrar(_ uid: String, huella: String) async throws {
        do { try await mover(uid) { try await repo.cerrar(uid, huella: huella) } } catch FalloCierre.yaCerrado {
            await seCerro(uid, nil)
            throw FalloCierre.yaCerrado
        }
        traerElApunte()
    }
    func firmar(_ uid: String) async throws { try await mover(uid) { try await repo.firmar(uid) }; traerElApunte() }
    func devolver(_ uid: String, nota: String) async throws { try await mover(uid) { try await repo.devolver(uid, nota: nota) }; traerElApunte() }
    /// El apunte del Registro lo escribe el servidor: sin bajarlo, aquí no se
    /// vería lo que se acaba de hacer. Aparte, para no hacer esperar a la hoja.
    private func traerElApunte() { Task { await MotorSincronizacion.compartido.sincronizar() } }
    func reabrir(_ uid: String, motivo: String) async throws {
        try await mover(uid) { try await repo.reabrir(uid, motivo: motivo) }
        // Lo que esperaba acaba de volver a contar aquí. Que suba ya: hasta la
        // vuelta siguiente, las cifras del mes que se prepara no lo tendrían.
        await MotorSincronizacion.compartido.sincronizar()
    }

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
        enum Clase { case cerro, firmo, reabrio, anoto }
        var clase: Clase
        var titulo: String
        var iso: String?
        var version: Int
        var texto: String?
        var cuando: String { FechasCierre.sello(iso) }
        var id: String { "\(version)-\(clase)-\(cuando)" }
    }

    func historial(_ periodo: String) -> [Suceso] {
        versiones(periodo).flatMap { c -> [Suceso] in
            var s: [Suceso] = []
            if c.estado == .reabierto, let q = c.reabiertoPor {
                s.append(.init(clase: .reabrio, titulo: L.t("Reabrió \(q)", "Reopened by \(q)"),
                               iso: c.reabiertoEn, version: c.version, texto: c.reabiertoMotivo))
            }
            for a in (c.cambiosAnotados ?? []).reversed() {
                let n = a.cambios.count
                s.append(.init(clase: .anoto, titulo: L.t("Anotó \(a.por)", "Noted by \(a.por)"),
                               iso: a.en, version: c.version,
                               texto: n == 1 ? L.t("El banco cambió 1 línea", "The bank changed 1 line")
                                   : L.t("El banco cambió \(n) líneas", "The bank changed \(n) lines")))
            }
            if let q = c.firmadoPor {
                s.append(.init(clase: .firmo, titulo: L.t("Firmó \(q)", "Signed by \(q)"),
                               iso: c.firmadoEn, version: c.version))
            }
            if let q = c.cerradoPor {
                s.append(.init(clase: .cerro, titulo: c.version > 1 ? L.t("Volvió a cerrar \(q)", "Closed again by \(q)")
                               : L.t("Cerró \(q)", "Closed by \(q)"),
                               iso: c.cerradoEn, version: c.version))
            }
            return s
        }
    }
}

// MARK: - La maqueta

/// **El octubre del encargo**, para recorrer las pantallas sin servidor: una
/// cuenta de cheques, una Visa y la caja, con «hoy» en el 5 de noviembre.
/// `-modoRevision.cierre` elige dónde empieza: `medias` (por omisión), `nocuadra`,
/// `sueltas`, `anotada`, `listo`, `porfirmar`, `espera`, `cerrado`, `v2`, `unafirma`;
/// y los raros: `primeravez`, `sinbanco`, `trayendo`, `pidelogin`, `historial`,
/// `cambio` (el banco corrigió octubre) y `dos` (Ruth lo cierra mientras escribes).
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
    private var previasGuardadas: [String] = []
    /// Las pruebas la cortan y la devuelven.
    var sinRed = false
    /// Con octubre a medio preparar.
    private static let aMedias = ["medias", "nocuadra", "sueltas", "anotada", "dos", "trayendo", "pidelogin", "historial", "primeravez"]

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
                  anotadas: caso == "anotada" ? [.init(linea: "l9", dia: "2026-10-12", quien: L.t("Corte del 11 de octubre", "October 11 batch"), enTamio: 500_00, enBanco: 497_00, diferencia: 3_00)] : [],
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
                  saldoFinal: Self.aMedias.contains(caso) ? nil : -548_10,
                  diferencia: nil, sinApuntar: 0, anotadas: [], anotadasTotal: 0, sinHistoria: false, trayendo: false,
                  pideLogin: false,
                  partidas: [.init(tipo: "movimiento", uid: "pap", clase: "gasto", dia: "2026-10-29", monto: -72_25,
                                   quien: "Papelería Central", folio: "873", metodo: "Visa", visto: "2026-10-29", dias: 0)],
                  saldoLibros: nil),
        ]
        switch caso {
        case "primeravez":
            for i in cuentas.indices { cuentas[i].encadenada = false; cuentas[i].saldoInicial = nil; cuentas[i].desde = "2026-10-01" }
            cuentas[0].saldoFinal = nil; cuentas[1].hasta = "2026-10-31"
            return
        case "sinbanco": cuentas = []
        case "trayendo": cuentas[0].trayendo = true
        case "pidelogin": cuentas[0].pideLogin = true; cuentas[0].salidas = -6_700_00; cuentas[0].saldoFinal = nil
        case "historial": cuentas[0].sinHistoria = true; cuentas[0].salidas = -6_700_00; cuentas[0].saldoFinal = nil
        default: break
        }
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
        if !Self.aMedias.contains(caso) {
            porRevisar = 0
            o.efectivoContado = 490_00
            o.nota = L.t("El cheque 1042 es de julio. Hablé con la familia Ortiz y lo cobrarán este mes.",
                         "Check 1042 is from July. I spoke with the Ortiz family and they’ll cash it this month.")
        }
        filas.append(o)
        let quien = ["espera", "unafirma"].contains(caso) ? ivan : ruth
        if ["porfirmar", "espera", "cerrado", "v2", "unafirma", "cambio", "fuera"].contains(caso) { sellar(o.uid, quien) }
        if ["cerrado", "v2", "cambio", "fuera"].contains(caso) { firma(o.uid, "2026-11-05T23:40:00Z") }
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
            if x.sinConciliar {
                x.saldoLibros = x.saldoFinal; x.partidas = []; x.anotadas = []; x.anotadasTotal = 0
                if x.saldoFinal == nil { faltan.append(.init(falta: "saldo_final", cuenta: x.cuenta)) }
                return x
            }
            x.diferencia = x.saldoFinal.flatMap { f in x.deberia.map { f - $0 } }
            x.saldoLibros = x.saldoFinal.map { $0 + x.partidas.reduce(0) { $0 + $1.monto } + x.anotadasTotal }
            if !x.encadenada { x.partidas = x.partidas.filter { $0.dia >= x.desde || previasGuardadas.contains($0.tipo + ":" + $0.uid) } }
            if x.saldoFinal == nil { faltan.append(.init(falta: "saldo_final", cuenta: x.cuenta)) }
            else if x.saldoInicial == nil { faltan.append(.init(falta: "saldo_inicial", cuenta: x.cuenta)) }
            else if x.trayendo || x.sinHistoria && x.diferencia != 0 { faltan.append(.init(falta: "historial", cuenta: x.cuenta)) }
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
            cuentasFuera: c.cuentasFuera, total: total, sinExplicar: sin, sinExplicarAnterior: 0, sinBanco: cuentas.isEmpty,
            faltan: faltan, avisos: [.init(aviso: "sin_comprobante", cuantos: 1, renglones: [.init(nombre: "Ferretería El Clavo", dia: "2026-10-14", monto: 84_20)]), cuentas.isEmpty ? nil : .init(aviso: "partida_vieja", cuantos: 1)].compactMap { $0 },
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

    /// Lo que contestaría `meses_cerrados`.
    var cerrados: [MesCerrado] {
        filas.filter(\.bloquea).map { MesCerrado(periodo: $0.periodo, estado: $0.estado.rawValue, cerradoEn: $0.firmadoEn ?? $0.cerradoEn) }
    }
    /// C14: Ruth lo anotó sin conexión el 4, un día antes de cerrar.
    var noEntro: [NoEntro] {
        guard cerrados.contains(where: { $0.periodo == "2026-10" }) else { return [] }
        let m = Movimiento(id: "dulces", tipo: .gasto, categoria: "Escuela dominical", persona: nil, folio: "P-874", metodo: "Efectivo",
                           monto: 37_80, hora: "11:20", fecha: Fechas.desdeISO("2026-10-30T16:20:00Z")!, registradoPor: ruth.nombre,
                           miembro: nil, categoriaCompleta: "Escuela dominical", nota: L.t("Dulces de la escuela", "Candy for Sunday school"),
                           sinDepositar: false, comprobante: nil, auditoria: [], pagadoA: L.t("Dulces de la escuela", "Candy for Sunday school"))
        guard let j = try? JSONEncoder().encode(MovimientoFila(m, folioProvisional: true)) else { return [] }
        let cuando = Fechas.desdeISO("2026-11-04T16:20:00Z")!.timeIntervalSince1970
        let dulces = NoEntro(id: m.id, operacion: "crear", fila: String(decoding: j, as: UTF8.self), autor: ruth.nombre,
                             periodo: "2026-10", sePuedeMover: true, creadoEn: cuando)
        guard caso == "fuera" else { return [dulces] }
        // C14b, c y d: un depósito, un traspaso y un cambio.
        var corte = CorteFila(id: "c31")
        corte.titulo = L.t("Corte del sáb 31 oct", "Batch of Sat, Oct 31")
        let deposito = DepositoFila(DepositoBancario(id: "d-fuera", fecha: "2026-10-31", periodo: "2026-10", monto: 180_00, cuenta: "First Valley"))
        let traspaso = TraspasoFondoFila(TraspasoFondo(id: "t-fuera", fecha: Fechas.desdeISO("2026-10-30T16:20:00Z")!, de: nil, a: "benevolencia",
                                                       monto: 150_00, motivo: L.t("Ayuda a una familia", "Help for a family"), registradoPor: ruth.nombre))
        var clavo = m
        clavo.monto = 84_20; clavo.nota = "Ferretería El Clavo"; clavo.categoria = "Mantenimiento"
        clavo.fecha = Fechas.desdeISO("2026-10-14T16:20:00Z")!
        var otro = clavo
        otro.monto = 48_20
        func json(_ x: some Encodable) -> String { (try? NoEntro.json(x)) ?? "" }
        func fuera(_ id: String, _ e: NoEntro.Clase, _ op: String, _ fila: String, _ antes: String?, mover: Bool) -> NoEntro {
            NoEntro(id: id, entidad: e.rawValue, operacion: op, fila: fila, antes: antes, autor: ruth.nombre, periodo: "2026-10",
                    sePuedeMover: mover, creadoEn: cuando)
        }
        return [fuera("d-fuera", .deposito, "crear", json(deposito), json(corte), mover: true),
                fuera("t-fuera", .traspaso, "crear", json(traspaso), nil, mover: true),
                fuera("clavo", .movimiento, "actualizar", json(MovimientoFila(otro, folioProvisional: false)),
                      json(MovimientoFila(clavo, folioProvisional: false)), mover: false)]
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
    func empezarPorOtro(_ uid: String) async throws {
        filas.removeAll { $0.uid == uid }
        delPapel = []; previasGuardadas = []
        for k in cuentas.indices { cuentas[k].saldoInicial = nil; cuentas[k].saldoFinal = nil; cuentas[k].sinConciliar = false }
    }
    func calcular(_ uid: String) async throws -> ResumenCierre {
        if sinRed { throw FalloCierre.sinConexion }
        return calculo(filas[indice(uid)])
    }
    func detalle(periodo: String) async -> DetalleCierre {
        DetalleCierre(cortes: 4, sinComprobante: [.init(id: "858", titulo: "Ferretería El Clavo", monto: 84_20, dia: "2026-10-14")],
                      bancos: ["cheques": .init(historiaDesde: caso == "historial" ? "2026-10-12" : "2026-07-01",
                                                ultimaVez: caso == "pidelogin" ? "2026-10-24" : "2026-11-05")])
    }
    func lineas(cuenta: String, desde: String, hasta: String) async -> [LineaCierre] {
        guard cuenta == "cheques" else { return [] }
        let sueltas = (cuentas[0].sinApuntar > 0)
        return [.init(id: "l1", nombre: "Valley Electric", dia: "2026-10-21", monto: -214_60, suelta: sueltas),
                .init(id: "l2", nombre: L.t("Zelle de Rosa Medina", "Zelle from Rosa Medina"), dia: "2026-10-30",
                      monto: 150_00, suelta: sueltas)] + delPapel
    }
    func guardar(_ uid: String, _ cambio: CambioCierre) async throws {
        if sinRed { throw FalloCierre.sinConexion }
        let i = indice(uid)
        // Ruth lo cierra justo antes de que entre lo último.
        if caso == "dos" && !filas[i].bloquea {
            porRevisar = 0
            filas[i].efectivoContado = 490_00
            cuentas[1].saldoFinal = -548_10
            sellar(uid, ruth, Fechas.iso(hoy))
        }
        guard !filas[i].bloquea else { throw FalloCierre.yaCerrado }
        switch cambio {
        case .efectivo(let c, let n): filas[i].efectivoContado = c; filas[i].efectivoNota = n
        case .cuentasFuera(let c, let m): filas[i].cuentasFuera = c; filas[i].cuentasFueraNota = SaldoAMano.escribir(m)
        case .sinConciliar(let id, let si): if let k = cuentas.firstIndex(where: { $0.cuenta == id }) { cuentas[k].sinConciliar = si }
        case .inicio(let saldos, let desde, let previas):
            for k in cuentas.indices {
                if let s = saldos[cuentas[k].cuenta] { cuentas[k].saldoInicial = s }
                if let d = desde[cuentas[k].cuenta] { cuentas[k].desde = d }
            }
            previasGuardadas = previas
        case .motivo(let t): filas[i].sinExplicarMotivo = t
        case .nota(let t): filas[i].nota = t
        case .saldoFinal(let id, let c): if let k = cuentas.firstIndex(where: { $0.cuenta == id }) { cuentas[k].saldoFinal = c }
        case .corte(let id, let d): if let k = cuentas.firstIndex(where: { $0.cuenta == id }) { cuentas[k].hasta = d }
        }
    }
    func apuntar(_ cargo: CargoDelPapel) async throws {
        guard let k = cuentas.firstIndex(where: { $0.cuenta == cargo.cuenta }) else { return }
        if let p = cargo.pareja { cuentas[k].partidas.removeAll { $0.id == p.id } }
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

    func porEmpezar() async -> [CuentaPorEmpezar] {
        cuentas.map { .init(id: $0.cuenta, rotuloCorto: $0.rotuloCorto, esTarjeta: $0.esTarjeta) }
    }
    func candidatas(antesDe periodo: String) async -> [ResumenCierre.Partida] {
        cuentas.flatMap(\.partidas).filter { $0.dia < periodo } + [
            .init(tipo: "movimiento", uid: "988", clase: "gasto", dia: "2026-09-18", monto: -60_00, quien: "Lucía Peña",
                  folio: "798", metodo: "Cheque 988", visto: nil, dias: 0)]
    }
    func previas(_ uid: String) async -> [String] { previasGuardadas }
    func cuentasAMano() async -> [String] { [L.t("Cuenta de cheques", "Checking account")] }
    func cambiosDelBanco() async throws -> [CambiosDelBanco] {
        guard caso == "cambio", let c = filas.last, c.bloquea, (c.cambiosAnotados ?? []).isEmpty else { return [] }
        return [.init(uid: c.uid, periodo: c.periodo, cambios: [
            .init(linea: "agua", cuenta: "cheques", antes: -92_40, ahora: -94_20, nombre: "Valley Water", dia: "2026-10-16")], huella: "1")]
    }
    func cuandoCambio(_ linea: String) async -> String? { "2026-11-07" }
    func anotar(_ uid: String, huella: String) async throws {
        reloj += 1
        let c = try await cambiosDelBanco()
        guard let mio = c.first(where: { $0.uid == uid }) else { return }
        filas[indice(uid)].cambiosAnotados = [.init(en: Fechas.iso(hoy), por: await yo() == ruth.id ? ruth.nombre : ivan.nombre, cambios: mio.cambios)]
    }
}
