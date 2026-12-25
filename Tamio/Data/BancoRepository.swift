import Foundation
import GRDB
import Supabase
import SwiftUI

/// **El banco de la iglesia (Plaid), para las pantallas.** Ver `docs/PLAID.md`.
///
/// Dos mitades que no se mezclan:
///
/// - **Leer** es local: la bandeja, los candidatos, «Visto en el banco» y el
///   contador salen de la base del aparato (`bancoLinea`, `deposito`,
///   `movimiento`), así que se ven sin red — «Ves la bandeja de hace 2 h».
/// - **Emparejar, deshacer, «no es de los libros», asignar, conectar** van
///   DIRECTO al servidor y no por la cola de salida. Sin red se apagan (lo
///   pide el diseño): una pareja hecha sin conexión no la podría comprobar el
///   disparador `banco_pareja_valida` hasta más tarde, y mientras tanto la
///   pantalla diría que el dinero llegó. Al contestar el servidor se aplica
///   también aquí, para no esperar a la próxima sincronización.
///
/// El dinero en céntimos y **con el signo de Tamio: positivo = entra**, igual
/// que `banco_movimientos.monto`.
enum BancoRepository {

    private static var cola: DatabaseQueue { BaseLocal.compartida.cola }

    /// **Algo del banco cambió en este aparato** (una pareja, una asignación,
    /// lo que trajo «Actualizar»). Lo escucha la barra lateral para su
    /// contador: sin esto se quedaba con el número de antes de emparejar
    /// hasta cambiar de sección.
    static let cambio = Notification.Name("BancoRepository.cambio")

    private static func avisar() {
        Task { @MainActor in NotificationCenter.default.post(name: cambio, object: nil) }
    }

    // MARK: - Lo que hay conectado

    struct Estado {
        var conexiones: [BancoConexionFila]
        var cuentas: [BancoCuentaFila]

        /// Las que se ven: las desconectadas se quedan en la base (sus líneas
        /// son historia de los libros) pero no se administran.
        var activas: [BancoConexionFila] { conexiones.filter { $0.estado != "desconectada" } }
        var hayBanco: Bool { !activas.isEmpty }
        var cuentasActivas: [BancoCuentaFila] {
            let ids = Set(activas.map(\.id))
            return cuentas.filter { ids.contains($0.conexionId) }
        }
        func conexion(de cuenta: BancoCuentaFila) -> BancoConexionFila? {
            conexiones.first { $0.id == cuenta.conexionId }
        }
        /// La que pide volver a entrar, si alguna: el «!» naranja.
        var pideLogin: BancoConexionFila? { activas.first { $0.estado == "pide_login" } }
        /// Plaid todavía está mandando el historial: «Trayendo movimientos…».
        var trayendo: Bool { activas.contains { $0.historial == "trayendo" } }
    }

    static func estado() -> Estado {
        (try? cola.read { db in
            Estado(conexiones: try BancoConexionFila.order(Column("creadaEn")).fetchAll(db),
                   cuentas: try BancoCuentaFila.order(Column("tipo"), Column("nombre")).fetchAll(db))
        }) ?? Estado(conexiones: [], cuentas: [])
    }

    // MARK: - Los filtros de la bandeja

    /// La cuenta (nil = todas) y el mes («2026-09»; nil = todos).
    struct Filtro: Equatable {
        var cuentaId: String?
        var mes: String?

        func deja(_ l: BancoLineaFila) -> Bool {
            (cuentaId == nil || l.cuentaId == cuentaId) && (mes == nil || l.fecha.hasPrefix(mes!))
        }
    }

    // MARK: - Un apunte de Tamio, como lo enseña el banco

    /// Un depósito o un movimiento de Tamio, con lo que la bandeja necesita
    /// para ponerlo al lado de una línea del banco.
    struct Apunte: Identifiable, Hashable {
        enum Tipo: String { case deposito, movimiento }
        let tipo: Tipo
        let id: String
        /// «Depósito · Corte 21 sep», «Ofrenda · Misiones».
        let titulo: String
        /// «Registrado 22 sep · Cuenta general», «I-0877 · 16 sep».
        let detalle: String
        /// Con el signo del banco: un gasto, negativo.
        let monto: Centavos
        let dia: Date
        /// Solo movimientos: para saber si es efectivo, cheque, tarjeta…
        let metodo: String
        /// Solo movimientos: `ingreso` o `gasto`.
        let esGasto: Bool
        /// A quién: beneficiario o aportante. Para buscar y desempatar.
        let quien: String
        /// «G-0231»; vacío en un depósito o si el servidor aún no lo asignó.
        var folio: String = ""
        /// Solo movimientos: la clave de la categoría, para su icono.
        var categoria: String = ""
    }

    /// Todos los apuntes de Tamio que una línea del banco podría ser: los
    /// depósitos y los movimientos vivos y no rechazados.
    private static func apuntes(_ db: Database) throws -> [Apunte] {
        let cortes = try CorteFila.filter(Column("borrado") == false).fetchAll(db)
        let cortePorDeposito = Dictionary(cortes.compactMap { c in c.depositoId.map { ($0, c) } },
                                          uniquingKeysWith: { a, _ in a })

        var todos: [Apunte] = try DepositoFila.filter(Column("borrado") == false).fetchAll(db).map { d in
            let dia = Fechas.diaDeCalendario(d.fecha) ?? .distantPast
            let corte = cortePorDeposito[d.id]
            let titulo = corte.map { L.t("Depósito · Corte \(Fechas.diaLegibleCorto($0.fecha))",
                                        "Deposit · Count \(Fechas.diaLegibleCorto($0.fecha))") }
                ?? L.t("Depósito", "Deposit")
            let detalle = [L.t("Registrado \(Fechas.diaLegibleCorto(d.fecha))",
                               "Recorded \(Fechas.diaLegibleCorto(d.fecha))"), d.cuenta]
                .filter { !$0.isEmpty }.joined(separator: " · ")
            return Apunte(tipo: .deposito, id: d.id, titulo: titulo, detalle: detalle,
                          monto: d.monto, dia: dia, metodo: "", esGasto: false, quien: "")
        }
        todos += try MovimientoFila
            .filter(Column("borrado") == false && Column("estadoRevision") != "rechazado")
            .fetchAll(db).map { m in
                let dia = Date(timeIntervalSince1970: m.fecha)
                let gasto = m.tipo == "gasto"
                let quien = (gasto ? m.pagadoA : (m.aportanteNombre ?? m.persona)) ?? ""
                // Un folio vacío o «0» es que el servidor aún no lo asignó.
                let folio = (m.folio.isEmpty || m.folio == "0") ? "" : (gasto ? "G-" : "I-") + m.folio
                // El nombre de la categoría, no su clave: «Varios», no «varios».
                let titulo = [Catalogos.etiquetaDeCategoria(m.categoria), quien]
                    .filter { !$0.isEmpty }.joined(separator: " · ")
                let detalle = [folio, Fechas.diaLegibleCorto(Fechas.claveDia(dia))]
                    .filter { !$0.isEmpty }.joined(separator: " · ")
                return Apunte(tipo: .movimiento, id: m.id, titulo: titulo, detalle: detalle,
                              monto: gasto ? -m.monto : m.monto, dia: dia, metodo: m.metodo,
                              esGasto: gasto, quien: quien, folio: folio, categoria: m.categoria)
            }
        return todos
    }

    /// Lo que ya tiene pareja en el banco, o es la comisión de una: no se
    /// ofrece otra vez.
    private static func ocupados(_ db: Database) throws -> Set<String> {
        let lineas = try BancoLineaFila.fetchAll(db)
        return Set(lineas.compactMap(\.emparejadoId) + lineas.compactMap(\.comisionId))
    }

    /// **Lo que va en un corte llega al banco dentro de su depósito**, no por su
    /// cuenta: ni «Sin llegar» ni el «Según Tamio» lo esperan suelto. Antes solo
    /// se apartaba el efectivo, y un cheque depositado en su corte contaba dos
    /// veces: $500 en efectivo y $500 en cheque daban $1,500 con $1,000 en el
    /// banco (23-dic). Un cheque sin corte —el que se deposita con el teléfono—
    /// sí tiene línea propia y se sigue esperando.
    ///
    /// La misma regla está en `20261223c_el_cheque_va_en_su_deposito.sql`.
    private static func enCorte(_ db: Database) throws -> Set<String> {
        Set(try String.fetchAll(db, sql: """
            select cm.movimientoId from corteMovimiento cm
            join corte c on c.id = cm.corteId and c.borrado = 0
            where cm.borrado = 0
            """))
    }

    // MARK: - Las tres listas

    /// **Solo las cuentas de bancos que siguen conectados.** Las de una
    /// conexión desconectada se quedan en la base (son historia de los libros
    /// y sus parejas siguen valiendo), pero no son trabajo pendiente: sin esto
    /// el contador de la barra lateral sumaba las 194 líneas de un banco de
    /// prueba ya quitado.
    private static func cuentasVivas(_ db: Database) throws -> Set<String> {
        let activas = Set(try BancoConexionFila.filter(Column("estado") != "desconectada").fetchAll(db).map(\.id))
        return Set(try BancoCuentaFila.fetchAll(db).filter { activas.contains($0.conexionId) }.map(\.id))
    }

    /// Sin apuntar en Tamio: las asentadas sin pareja, y aparte las pendientes
    /// del banco (se ven apagadas y no se emparejan).
    static func sinApuntar(_ f: Filtro) -> (asentadas: [BancoLineaFila], pendientes: [BancoLineaFila]) {
        let todas = (try? cola.read { db -> [BancoLineaFila] in
            let vivas = try cuentasVivas(db)
            return try BancoLineaFila
                .filter(Column("emparejadoId") == nil && Column("ignorado") == false)
                .order(Column("fecha").desc).fetchAll(db)
                .filter { vivas.contains($0.cuentaId) }
        }) ?? []
        let visibles = todas.filter(f.deja)
        return (visibles.filter { !$0.pendiente }, visibles.filter(\.pendiente))
    }

    /// Emparejados: con pareja o marcadas «no es de los libros».
    static func emparejados(_ f: Filtro) -> [BancoLineaFila] {
        ((try? cola.read { db -> [BancoLineaFila] in
            let vivas = try cuentasVivas(db)
            return try BancoLineaFila
                .filter(Column("emparejadoId") != nil || Column("ignorado") == true)
                .order(Column("fecha").desc).fetchAll(db)
                .filter { vivas.contains($0.cuentaId) }
        }) ?? []).filter(f.deja)
    }

    /// **Una pareja, lista para el papel** (la conciliación impresa): la línea
    /// del banco con su apunte de Tamio, su comisión y su cuenta.
    struct Emparejada: Identifiable {
        let linea: BancoLineaFila
        let cuenta: BancoCuentaFila?
        /// El depósito o el movimiento de Tamio. Nil en «no es de los libros»,
        /// en el pago de la tarjeta y si el apunte ya no está en el aparato.
        let pareja: Apunte?
        let comision: Apunte?
        var id: String { linea.id }
        /// Sin apunte a propósito: «no es de los libros» o el pago de la tarjeta.
        var fueraDeLosLibros: Bool { linea.ignorado || linea.emparejadoTipo == "linea" }
        /// Lo que Tamio apuntó de más (+) o de menos (−) respecto al banco.
        var diferencia: Centavos { pareja.map { abs($0.monto) - abs(linea.monto) } ?? 0 }
    }

    /// Lo de «Emparejados», con todo lo que la hoja necesita leído de una vez:
    /// `pareja(de:)` lee todos los apuntes en cada llamada, y una hoja de
    /// «Todos los meses» son cientos de líneas.
    static func emparejadasParaImprimir(_ f: Filtro) -> [Emparejada] {
        let lineas = emparejados(f)
        guard !lineas.isEmpty else { return [] }
        return (try? cola.read { db -> [Emparejada] in
            let todos = Dictionary(try apuntes(db).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            let cuentas = Dictionary(try BancoCuentaFila.fetchAll(db).map { ($0.id, $0) },
                                     uniquingKeysWith: { a, _ in a })
            return lineas.map { l in
                Emparejada(linea: l, cuenta: cuentas[l.cuentaId],
                           pareja: l.emparejadoTipo == "linea" ? nil : l.emparejadoId.flatMap { todos[$0] },
                           comision: l.comisionId.flatMap { todos[$0] })
            }
        }) ?? []
    }

    /// **Sin llegar al banco**: apuntado en Tamio hace más de 7 días y el
    /// banco todavía no lo muestra. Depósitos y movimientos que no son
    /// efectivo ni van en un corte (llegan dentro de su depósito), sin
    /// pareja, sin ser la comisión de una pareja, y desde que el banco trae
    /// historia: lo anterior ya está en su saldo.
    static let diasDeEspera = 7

    static func sinLlegar(_ f: Filtro, hoy: Date = Date()) -> [Apunte] {
        (try? cola.read { db -> [Apunte] in
            let est = Estado(conexiones: try BancoConexionFila.fetchAll(db),
                             cuentas: try BancoCuentaFila.fetchAll(db))
            guard est.hayBanco else { return [] }
            let lineas = try BancoLineaFila.fetchAll(db)
            let desdeTexto = est.activas.compactMap(\.historiaDesde).min()
                ?? lineas.map(\.fecha).min() ?? Fechas.claveDia(hoy)
            guard let desde = Fechas.diaDeCalendario(desdeTexto),
                  let limite = Calendar.current.date(byAdding: .day, value: -diasDeEspera, to: hoy)
            else { return [] }
            let usados = try ocupados(db).union(enCorte(db))
            return try apuntes(db)
                .filter { a in
                    !usados.contains(a.id) && a.dia >= desde && a.dia <= limite
                        && (a.tipo == .deposito || Catalogos.clave(deMetodo: a.metodo) != .efectivo)
                        && (f.mes == nil || Fechas.claveDia(a.dia).hasPrefix(f.mes!))
                }
                .sorted { $0.dia > $1.dia }
        }) ?? []
    }

    /// **Lo que pudo quedar pendiente antes del primer cierre** (C20b): apuntado
    /// antes de ese día y sin línea del banco. Lo cobrado en mano no está: el
    /// efectivo y los cheques que entran van al banco dentro de su depósito.
    static func sinVer(antesDe dia: String) -> [ResumenCierre.Partida] {
        (try? cola.read { db in
            let usados = try ocupados(db).union(enCorte(db))
            return try apuntes(db).filter { a in
                let metodo = Catalogos.clave(deMetodo: a.metodo)
                return !usados.contains(a.id) && Fechas.claveDia(a.dia) < dia
                    && (a.tipo == .deposito || metodo != .efectivo && (a.esGasto || metodo != .cheque))
            }
            .sorted { $0.dia > $1.dia }
            .map { a in
                .init(tipo: a.tipo.rawValue, uid: a.id, clase: a.tipo == .deposito ? "deposito" : a.esGasto ? "gasto" : "ingreso",
                      dia: Fechas.claveDia(a.dia), monto: a.monto, quien: a.quien,
                      folio: String(a.folio.drop { !$0.isNumber }), metodo: a.metodo, visto: nil, dias: 0)
            }
        }) ?? []
    }

    // MARK: - Banco y libros (Reportes, D y 5a)

    /// **El «Según Tamio» de una cuenta, y de qué está hecha la diferencia.**
    /// La misma regla que `banco_conciliacion()` en el servidor, calculada con
    /// la base del aparato: así sale sin internet, como el resto de Tamio, y
    /// trae los nombres que enseña la tarjeta («Home Depot, comisión…»), que la
    /// función del servidor no da. Si una cambia, la otra también.
    ///
    ///     libros = banco + depósitos, ingresos y gastos que no llegaron
    ///                    − líneas sin apuntar + lo que difieren las parejas
    ///
    /// A diferencia de la lista «Sin llegar» de la bandeja, aquí no se esperan
    /// 7 días: para cuadrar, todo lo apuntado que el banco aún no enseña cuenta.
    struct Conciliacion: Identifiable {
        let cuenta: BancoCuentaFila
        let conexion: BancoConexionFila?
        /// En la tarjeta, negativo: lo que se debe.
        let saldoBanco: Centavos
        let cargosSinApuntar: [BancoLineaFila]
        let entradasSinApuntar: [BancoLineaFila]
        let depositosSinLlegar: [Apunte]
        let ingresosSinLlegar: [Apunte]
        /// Con el signo del banco: negativos.
        let gastosSinLlegar: [Apunte]
        /// Tamio − banco − comisión, en lo emparejado.
        let diferenciaParejas: Centavos
        /// Lo pendiente en el banco: no cuenta hasta que se asiente.
        let pendientes: [BancoLineaFila]

        var id: String { cuenta.id }
        var segunTamio: Centavos {
            saldoBanco + suma(depositosSinLlegar) + suma(ingresosSinLlegar) + suma(gastosSinLlegar)
                - suma(cargosSinApuntar) - suma(entradasSinApuntar) + diferenciaParejas
        }
        /// Banco − libros. Cero es que cuadra.
        var diferencia: Centavos { saldoBanco - segunTamio }

        private func suma(_ a: [Apunte]) -> Centavos { a.reduce(0) { $0 + $1.monto } }
        private func suma(_ l: [BancoLineaFila]) -> Centavos { l.reduce(0) { $0 + $1.monto } }
    }

    /// Una por cuenta de un banco conectado: las asignadas a una cuenta o a un
    /// método de Tamio, y la única de cheques o ahorro aunque no esté asignada
    /// (la misma excepción que al emparejar). Las demás no se comparan.
    static func conciliaciones() -> [Conciliacion] {
        (try? cola.read { db -> [Conciliacion] in
            let conexiones = try BancoConexionFila.filter(Column("estado") != "desconectada").fetchAll(db)
            let porId = Dictionary(conexiones.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            let cuentas = try BancoCuentaFila.fetchAll(db)
                .filter { porId[$0.conexionId] != nil && ($0.tipo == "depository" || $0.tipo == "credit") }
            guard !cuentas.isEmpty else { return [] }
            let lineas = try BancoLineaFila.fetchAll(db)
            let usados = try ocupados(db).union(enCorte(db))
            let todos = try apuntes(db)
            let asignada = { (c: BancoCuentaFila) in Catalogos.normalizar(c.cuentaTamio ?? "") }

            // Desde cuándo trae historia cada cuenta: lo anterior ya está en su saldo.
            var desde: [String: String] = [:]
            for c in cuentas {
                desde[c.id] = porId[c.conexionId]?.historiaDesde
                    ?? lineas.filter { $0.cuentaId == c.id }.map(\.fecha).min()
            }
            let deposito = cuentas.filter { $0.tipo == "depository" }
            let unaSola = deposito.count == 1
            // La principal de cheques: ahí van los movimientos que no son de
            // una tarjeta asignada. Cheques antes que ahorro, y entre varias
            // la que más parejas tiene.
            let parejas = Dictionary(grouping: lineas.filter { $0.emparejadoTipo == "movimiento" }, by: \.cuentaId)
                .mapValues(\.count)
            let principal = deposito.sorted {
                ($0.subtipo == "checking" ? 0 : 1, -(parejas[$0.id] ?? 0), $0.nombre, $0.id)
                    < ($1.subtipo == "checking" ? 0 : 1, -(parejas[$1.id] ?? 0), $1.nombre, $1.id)
            }.first

            /// A qué cuenta va un movimiento: la tarjeta cuyo método asignado es
            /// el suyo; si no, la principal de cheques.
            func cuentaDe(_ a: Apunte) -> String? {
                let metodo = Catalogos.normalizar(a.metodo)
                if let t = cuentas.filter({ $0.tipo == "credit" && !asignada($0).isEmpty && asignada($0) == metodo })
                    .min(by: { $0.id < $1.id }) { return t.id }
                return principal?.id
            }

            let depositos = try DepositoFila.filter(Column("borrado") == false).fetchAll(db)
            let cuentaDeDeposito = Dictionary(depositos.map { ($0.id, Catalogos.normalizar($0.cuenta)) },
                                              uniquingKeysWith: { a, _ in a })

            return cuentas
                .filter { !asignada($0).isEmpty || ($0.tipo == "depository" && unaSola) }
                .sorted { ($0.tipo == "depository" ? 0 : 1, $0.nombre) < ($1.tipo == "depository" ? 0 : 1, $1.nombre) }
                .map { c in
                    let dia = desde[c.id] ?? "9999-12-31"
                    let libres = todos.filter { !usados.contains($0.id) && Fechas.claveDia($0.dia) >= dia }
                    let deps = c.tipo != "depository" ? [] : libres.filter { a in
                        guard a.tipo == .deposito else { return false }
                        let destino = cuentaDeDeposito[a.id] ?? ""
                        return asignada(c).isEmpty ? unaSola : destino == asignada(c)
                    }
                    let movs = libres.filter {
                        $0.tipo == .movimiento && Catalogos.clave(deMetodo: $0.metodo) != .efectivo
                            && cuentaDe($0) == c.id
                    }
                    let suyas = lineas.filter { $0.cuentaId == c.id }
                    let sueltas = suyas.filter { $0.emparejadoId == nil && !$0.ignorado && !$0.pendiente }
                    // Lo que difiere cada pareja: 500 apuntados que llegaron
                    // como 497, menos los 3 de su comisión.
                    var diferencia: Centavos = 0
                    for l in suyas where l.emparejadoTipo == "deposito" || l.emparejadoTipo == "movimiento" {
                        guard let id = l.emparejadoId, let a = todos.first(where: { $0.id == id }) else { continue }
                        let comision = l.comisionId.flatMap { cid in todos.first { $0.id == cid } }.map { abs($0.monto) } ?? 0
                        diferencia += a.monto - l.monto - comision
                    }
                    let saldo = c.saldoActual ?? 0
                    return Conciliacion(
                        cuenta: c, conexion: porId[c.conexionId],
                        saldoBanco: c.tipo == "credit" ? -saldo : saldo,
                        cargosSinApuntar: sueltas.filter { $0.monto < 0 }.sorted { $0.fecha > $1.fecha },
                        entradasSinApuntar: sueltas.filter { $0.monto > 0 }.sorted { $0.fecha > $1.fecha },
                        depositosSinLlegar: deps.sorted { $0.dia > $1.dia },
                        ingresosSinLlegar: movs.filter { !$0.esGasto }.sorted { $0.dia > $1.dia },
                        gastosSinLlegar: movs.filter(\.esGasto).sorted { $0.dia > $1.dia },
                        diferenciaParejas: diferencia,
                        pendientes: suyas.filter { $0.pendiente && $0.emparejadoId == nil && !$0.ignorado })
                }
        }) ?? []
    }

    /// El número de la fila Banco en la barra lateral: lo que pide a alguien.
    static func contador() -> Int {
        guard estado().hayBanco else { return 0 }
        return sinApuntar(Filtro()).asentadas.count + sinLlegar(Filtro()).count
    }

    // MARK: - Qué podría ser una línea

    struct Candidato: Identifiable, Hashable {
        let apunte: Apunte
        /// Tamio − banco. Cero = «Mismo monto».
        let diferencia: Centavos
        var id: String { apunte.id }
    }

    /// Los sugeridos para una línea: mismo sentido del dinero, monto igual o
    /// cercano (hasta un 10 %), a menos de 30 días. Primero el monto, después
    /// la fecha. **En una tarjeta, solo gastos pagados con tarjeta**: lo pagado
    /// en efectivo o cheque no compite (F del iPad).
    static func candidatos(para l: BancoLineaFila, maximo: Int = 4) -> [Candidato] {
        candidatos(para: [l], maximo: maximo)[l.id] ?? []
    }

    /// Los de toda una lista con UNA lectura. La tabla del Mac los pedía línea
    /// por línea y cada una releía todos los apuntes: con 128 líneas la ventana
    /// se quedaba parada medio minuto.
    static func candidatos(para lineas: [BancoLineaFila], maximo: Int = 4) -> [String: [Candidato]] {
        (try? cola.read { db -> [String: [Candidato]] in
            let usados = try ocupados(db)
            let libres = try apuntes(db).filter { !usados.contains($0.id) }
            var cuentas: [String: BancoCuentaFila] = [:]
            for c in try BancoCuentaFila.fetchAll(db) { cuentas[c.id] = c }
            var hallados: [String: [Candidato]] = [:]
            for l in lineas {
                let cuenta = cuentas[l.cuentaId]
                let diaLinea = Fechas.diaDeCalendario(l.fecha) ?? Date()
                let tolerancia = max(abs(l.monto) / 10, 100)
                hallados[l.id] = libres
                    .filter { a in
                        guard (a.monto > 0) == (l.monto > 0) else { return false }
                        guard abs(abs(a.monto) - abs(l.monto)) <= tolerancia else { return false }
                        guard abs(a.dia.timeIntervalSince(diaLinea)) <= 30 * 86_400 else { return false }
                        if a.tipo == .deposito { return cuenta?.esTarjeta != true }
                        if cuenta?.esTarjeta == true { return pagadoCon(tarjeta: cuenta, metodo: a.metodo) }
                        return true
                    }
                    .map { Candidato(apunte: $0, diferencia: abs($0.monto) - abs(l.monto)) }
                    .sorted {
                        (abs($0.diferencia), abs($0.apunte.dia.timeIntervalSince(diaLinea)))
                            < (abs($1.diferencia), abs($1.apunte.dia.timeIntervalSince(diaLinea)))
                    }
                    .prefix(maximo).map { $0 }
            }
            return hallados
        }) ?? [:]
    }

    /// **El parecido que se enseña en la lista** (handoff 4e): solo el claro,
    /// mismo monto y a ±3 días. Los de `candidatos` son más flojos (10 %, 30
    /// días) y en la lista engañaban: un McDonald's de $2.16 salía «parecido» a
    /// una comisión de $3.07 de quince días antes. Esos siguen en la ficha.
    /// Una sola lectura para toda la lista.
    static func parecidosClaros(_ lineas: [BancoLineaFila]) -> [String: Candidato] {
        (try? cola.read { db -> [String: Candidato] in
            let usados = try ocupados(db)
            let libres = try apuntes(db).filter { !usados.contains($0.id) }
            let porMonto = Dictionary(grouping: libres, by: \.monto)
            var cuentas: [String: BancoCuentaFila] = [:]
            for c in try BancoCuentaFila.fetchAll(db) { cuentas[c.id] = c }
            var hallados: [String: Candidato] = [:]
            for l in lineas where !l.pendiente {
                guard let dia = Fechas.diaDeCalendario(l.fecha) else { continue }
                let cuenta = cuentas[l.cuentaId]
                let cerca = (porMonto[l.monto] ?? []).filter { a in
                    guard abs(a.dia.timeIntervalSince(dia)) <= 3.5 * 86_400 else { return false }
                    if a.tipo == .deposito { return cuenta?.esTarjeta != true }
                    if cuenta?.esTarjeta == true { return pagadoCon(tarjeta: cuenta, metodo: a.metodo) }
                    return true
                }
                if let a = cerca.min(by: { abs($0.dia.timeIntervalSince(dia)) < abs($1.dia.timeIntervalSince(dia)) }) {
                    hallados[l.id] = Candidato(apunte: a, diferencia: 0)
                }
            }
            return hallados
        }) ?? [:]
    }

    /// Una vez anterior con el mismo comercio, ya emparejada con un movimiento.
    struct Antecedente: Identifiable {
        let linea: BancoLineaFila
        let apunte: Apunte
        var id: String { linea.id }
    }

    /// **«Antes con Dunkin'»** (handoff 4e): las últimas veces que este
    /// comercio salió en el banco y se emparejó con un movimiento. De aquí sale
    /// la categoría que se propone al crear: la que usó la iglesia, no la que
    /// adivina Plaid.
    static func antecedentes(de l: BancoLineaFila, maximo: Int = 3) -> [Antecedente] {
        guard !l.comercio.isEmpty else { return [] }
        let lineas = (try? cola.read { db in
            try BancoLineaFila
                .filter(Column("comercio") == l.comercio && Column("id") != l.id
                        && Column("emparejadoTipo") == "movimiento")
                .order(Column("fecha").desc).limit(maximo).fetchAll(db)
        }) ?? []
        return lineas.compactMap { x in x.emparejadoId.flatMap(apunte).map { Antecedente(linea: x, apunte: $0) } }
    }

    /// La categoría que más se usó en esas veces; nil si no hay ninguna.
    static func categoriaDeAntes(_ antes: [Antecedente]) -> String? {
        let veces = Dictionary(grouping: antes.map(\.apunte.categoria).filter { !$0.isEmpty }, by: { $0 })
        return veces.max { $0.value.count < $1.value.count }?.key
    }

    /// «Buscar otro en Tamio»: cualquier apunte libre del mismo sentido cuyo
    /// título, folio o monto contenga el texto.
    ///
    /// **El monto se compara solo con cifras y punto**, sin «$» ni comas: antes
    /// se buscaba el texto tal cual dentro de «$1,000.00», y «1000» no
    /// encontraba el gasto de mil — había que escribir la coma.
    static func buscar(_ texto: String, para l: BancoLineaFila) -> [Candidato] {
        let q = Catalogos.normalizar(texto)
        guard !q.isEmpty else { return [] }
        let cifras = soloCifras(texto)
        return (try? cola.read { db -> [Candidato] in
            let usados = try ocupados(db)
            return try apuntes(db)
                .filter { a in
                    !usados.contains(a.id) && (a.monto > 0) == (l.monto > 0)
                        && (Catalogos.normalizar(a.titulo + " " + a.detalle + " " + a.quien).contains(q)
                            || (!cifras.isEmpty && soloCifras(Money.fmt(abs(a.monto))).contains(cifras)))
                }
                .sorted { $0.dia > $1.dia }.prefix(30)
                .map { Candidato(apunte: $0, diferencia: abs($0.monto) - abs(l.monto)) }
        }) ?? []
    }

    /// «$1,000.00» → «1000.00». Vacío si el texto no trae ninguna cifra.
    private static func soloCifras(_ s: String) -> String {
        guard s.contains(where: \.isNumber) else { return "" }
        return String(s.filter { $0.isNumber || $0 == "." })
    }

    /// El gasto se pagó con esta tarjeta: su método es el asignado a ella o,
    /// si no tiene asignado, cualquier «tarjeta».
    static func pagadoCon(tarjeta: BancoCuentaFila?, metodo: String) -> Bool {
        let asignado = Catalogos.normalizar(tarjeta?.cuentaTamio ?? "")
        if !asignado.isEmpty { return Catalogos.normalizar(metodo) == asignado }
        return Catalogos.clave(deMetodo: metodo) == .tarjeta
    }

    // MARK: - Lo que dice una pareja

    /// El apunte de Tamio con el que está emparejada una línea, si es un
    /// depósito o un movimiento (y sigue en la base).
    static func pareja(de l: BancoLineaFila) -> Apunte? {
        guard let id = l.emparejadoId, l.emparejadoTipo != "linea" else { return nil }
        return try? cola.read { db in try apuntes(db).first { $0.id == id } }
    }

    /// El movimiento entero, para abrir su ficha desde la línea emparejada.
    static func movimiento(_ id: String) -> Movimiento? {
        try? cola.read { db in try MovimientoFila.fetchOne(db, key: id)?.movimiento }
    }

    /// Un apunte de Tamio por su id (la comisión de una pareja, por ejemplo).
    static func apunte(_ id: String) -> Apunte? {
        try? cola.read { db in try apuntes(db).first { $0.id == id } }
    }

    /// La otra línea de un par (el pago de la tarjeta).
    static func otraLinea(de l: BancoLineaFila) -> BancoLineaFila? {
        guard l.emparejadoTipo == "linea", let id = l.emparejadoId else { return nil }
        return try? cola.read { db in try BancoLineaFila.fetchOne(db, key: id) }
    }

    /// **«Visto en el banco»**: la línea con la que está emparejado un
    /// depósito o un movimiento. Nil si el banco no lo ha mostrado.
    static func vistoEnBanco(_ id: String) -> BancoLineaFila? {
        try? cola.read { db in
            try BancoLineaFila.filter(Column("emparejadoId") == id && Column("emparejadoTipo") != "linea").fetchOne(db)
        }
    }

    /// Las marcas de una lista (4b), leídas de una vez y no una consulta por
    /// fila: qué apuntes vio el banco (y cuándo) y cuáles no llegaron.
    static func marcasDeLista() -> (vistos: [String: BancoLineaFila], sinLlegar: Set<String>) {
        let parejas = (try? cola.read { db in
            try BancoLineaFila.filter(Column("emparejadoId") != nil && Column("emparejadoTipo") != "linea").fetchAll(db)
        }) ?? []
        let vistos = Dictionary(parejas.compactMap { l in l.emparejadoId.map { ($0, l) } },
                                uniquingKeysWith: { a, _ in a })
        return (vistos, Set(sinLlegar(Filtro()).map(\.id)))
    }

    /// Los métodos de pago de tarjeta que ya usa la iglesia en sus gastos, para
    /// asignar una tarjeta de crédito (F): «Tarjeta», «Card», «Tarjeta de la
    /// iglesia»… Tal como están escritos, porque la pareja compara el texto.
    static func metodosDeTarjeta() -> [String] {
        let usados = (try? cola.read { db in
            try String.fetchAll(db, sql: "select distinct metodo from movimiento where borrado = 0 and tipo = 'gasto'")
        }) ?? []
        return usados.filter { Catalogos.clave(deMetodo: $0) == .tarjeta }.sorted()
    }

    static func cuenta(_ id: String) -> BancoCuentaFila? {
        try? cola.read { db in try BancoCuentaFila.fetchOne(db, key: id) }
    }

    // MARK: - Emparejar (directo al servidor)

    enum Fallo: LocalizedError {
        case sinConexion
        case soloLectura
        case sinPermiso
        case yaEmparejada
        /// Se guardó en Tamio pero no llegó al servidor, y sin eso la línea no
        /// se puede emparejar con él.
        case noSubio
        case servidor(String)

        var errorDescription: String? {
            switch self {
            case .sinConexion:
                return L.t("Sin internet. Emparejar vuelve cuando haya conexión.",
                           "No internet. Matching comes back when you’re online.")
            case .soloLectura:
                return L.t("El plan venció: Tamio sigue leyendo el banco, pero no se puede emparejar hasta renovar.",
                           "The plan expired: Tamio keeps reading the bank, but matching needs a renewal.")
            case .sinPermiso:
                return L.t("Emparejar lo hace el tesorero o el administrador.",
                           "Matching is done by the treasurer or the administrator.")
            case .yaEmparejada:
                return L.t("Otra persona la emparejó mientras tanto.",
                           "Someone else matched it in the meantime.")
            case .noSubio:
                return L.t("Se guardó en Tamio, pero no llegó al servidor y la línea sigue sin emparejar. Cuando suba, se puede emparejar desde la bandeja.",
                           "Saved in Tamio, but it didn’t reach the server and the line is still unmatched. Once it uploads, you can match it from the inbox.")
            case .servidor(let texto):
                return texto
            }
        }
    }

    private static func traducir(_ error: Error) -> Error {
        if let e = error as? URLError,
           [.notConnectedToInternet, .networkConnectionLost, .timedOut,
            .cannotFindHost, .cannotConnectToHost, .dataNotAllowed].contains(e.code) {
            return Fallo.sinConexion
        }
        if let e = error as? PostgrestError {
            switch e.code {
            case "42501": return SoloLectura.activo ? Fallo.soloLectura : Fallo.sinPermiso
            case "23505": return Fallo.yaEmparejada
            default: return Fallo.servidor(e.message)
            }
        }
        return error
    }

    private struct Pareja: Encodable {
        let emparejadoTipo: String?
        let emparejadoUid: String?
        let emparejadoPor: String?
        let ignorado: Bool
        let comisionUid: String?
        enum CodingKeys: String, CodingKey {
            case ignorado
            case emparejadoTipo = "emparejado_tipo"
            case emparejadoUid  = "emparejado_uid"
            case emparejadoPor  = "emparejado_por"
            case comisionUid    = "comision_uid"
        }
        /// Se manda `null` explícito: deshacer tiene que borrar la pareja.
        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(emparejadoTipo, forKey: .emparejadoTipo)
            try c.encode(emparejadoUid, forKey: .emparejadoUid)
            try c.encode(emparejadoPor, forKey: .emparejadoPor)
            try c.encode(ignorado, forKey: .ignorado)
            try c.encode(comisionUid, forKey: .comisionUid)
        }
    }

    /// Escribe la pareja en el servidor y, si la acepta, aquí.
    private static func escribir(_ linea: BancoLineaFila, _ p: Pareja) async throws {
        try SoloLectura.comprobar()
        do {
            try await supabase.from("banco_movimientos").update(p)
                .eq("uid", value: linea.id).execute()
        } catch {
            throw traducir(error)
        }
        var fila = linea
        fila.emparejadoTipo = p.emparejadoTipo
        fila.emparejadoId = p.emparejadoUid
        fila.emparejadoPor = p.emparejadoPor
        fila.ignorado = p.ignorado
        fila.comisionId = p.comisionUid
        fila.emparejadoEn = (p.emparejadoUid != nil || p.ignorado) ? Fechas.iso() : nil
        let guardada = fila
        try? await cola.write { db in try guardada.save(db) }
        avisar()
    }

    /// Empareja una línea con un depósito o un movimiento. `comision`: el gasto
    /// que se creó para la diferencia («Comisión del banco»).
    static func emparejar(_ linea: BancoLineaFila, con a: Apunte, comision: String? = nil) async throws {
        try await escribir(linea, Pareja(emparejadoTipo: a.tipo.rawValue, emparejadoUid: a.id,
                                         emparejadoPor: autorActual, ignorado: false,
                                         comisionUid: comision))
    }

    // MARK: - Crear en Tamio (G) y la comisión

    /// **Lo que la hoja propone para una línea** (G): la categoría de Tamio
    /// que corresponde a la de Plaid, el método según la cuenta y el nombre.
    /// Una tarjeta propone su método asignado; en cheques, una compra en un
    /// comercio es la tarjeta de débito («Tarjeta») y lo demás, transferencia.
    static func propuesta(para l: BancoLineaFila) -> (categoria: String, metodo: String, descripcion: String) {
        let c = cuenta(l.cuentaId)
        let metodo: String
        if c?.esTarjeta == true {
            metodo = (c?.cuentaTamio).flatMap { $0.isEmpty ? nil : $0 } ?? L.t("Tarjeta", "Card")
        } else if !l.comercio.isEmpty && l.monto < 0 {
            metodo = L.t("Tarjeta", "Card")
        } else {
            metodo = L.t("Transferencia", "Transfer")
        }
        // La propuesta solo si es del tipo que toca: una categoría de gasto
        // no vale para un ingreso.
        let tipo: TipoMovimiento = l.monto < 0 ? .gasto : .ingreso
        let clave = BancoCategoria.tamio(de: l)?.rawValue ?? ""
        let categoria = Catalogos.clavesDeCategoria(tipo).contains(clave) ? clave : ""
        let descripcion = l.comercio.isEmpty ? l.nombre.capitalized : l.comercio
        return (categoria, metodo, descripcion)
    }

    /// **Crea el movimiento, lo sube y lo empareja con la línea.** El servidor
    /// solo empareja con lo que ya tiene (`a2_banco_pareja_valida`), así que
    /// no basta con guardarlo en el aparato: se espera a que suba.
    static func crearYEmparejar(_ m: Movimiento, con linea: BancoLineaFila) async throws {
        var nuevo = m
        if nuevo.id.isEmpty { nuevo.id = UUID().uuidString }
        try await repositorioMovimientos().crear(nuevo)
        try await subir(nuevo.id)
        guard let a = apunte(nuevo.id) else { throw Fallo.noSubio }
        try await emparejar(linea, con: a)
    }

    /// **«Crear gasto» de un toque** (handoff 4e): lo mismo que guardaría la
    /// hoja «Nuevo gasto» abierta desde la línea sin tocar nada —el monto y la
    /// fecha del banco, el comercio en «Pagado a», marcado para Por revisar y
    /// fuera del corte—, con la categoría que se propuso en la ficha. Un
    /// ingreso nace depositado: ya está en el banco, no es dinero por llevar.
    static func crearYEmparejar(_ linea: BancoLineaFila, categoria: String, folio: String) async throws {
        let p = propuesta(para: linea)
        let gasto = linea.monto < 0
        let autor = autorActual.isEmpty ? L.t("Sin identificar", "Unidentified") : autorActual
        let dia = (Fechas.diaDeCalendario(linea.fecha) ?? Date()).addingTimeInterval(12 * 3600)
        var m = Movimiento(
            id: UUID().uuidString, tipo: gasto ? .gasto : .ingreso, categoria: categoria,
            persona: gasto ? p.descripcion : nil, folio: folio, metodo: p.metodo, monto: abs(linea.monto),
            hora: "12:00", fecha: dia, registradoPor: autor, miembro: nil,
            categoriaCompleta: categoria, nota: gasto ? nil : p.descripcion, sinDepositar: false,
            comprobante: nil,
            auditoria: [AuditEntry(id: "1", titulo: L.t("Creado · \(autor)", "Created · \(autor)"),
                                   detalle: L.t("Desde el banco · \(linea.nombre)", "From the bank · \(linea.nombre)"))],
            pagadoA: gasto ? p.descripcion : nil)
        m.estadoRevision = .pendiente
        m.incluidoEnCorte = false
        // El fondo de la categoría sugerida, como al capturar (F3 nota 4).
        m.fondo = await MainActor.run { FondosViewModel.compartido.fondoPorOmision(categoria: categoria) }
        try await crearYEmparejar(m, con: linea)
    }

    /// **«Comisión del banco»** (3b, M1): el depósito de $500 llegó como $497.
    /// Crea el gasto de los $3 con la fecha de la línea, lo sube y empareja
    /// con él ligado (`comision_uid`): así no sale en «Sin llegar» y la
    /// diferencia de la pareja da cero.
    static func emparejarConComision(_ linea: BancoLineaFila, con a: Apunte) async throws {
        let comision = a.monto - linea.monto
        guard comision > 0 else { return try await emparejar(linea, con: a) }
        let banco = cuenta(linea.cuentaId).flatMap { c in
            try? cola.read { db in try BancoConexionFila.fetchOne(db, key: c.conexionId) }
        }?.institucion ?? ""
        let quien = banco.isEmpty ? L.t("Banco", "Bank") : banco
        let autor = autorActual.isEmpty ? L.t("Sin identificar", "Unidentified") : autorActual
        // A mediodía: la fecha de la línea es un día, y a medianoche un cambio
        // de zona la movería al anterior.
        let dia = (Fechas.diaDeCalendario(linea.fecha) ?? Date()).addingTimeInterval(12 * 3600)
        let categoria = (BancoCategoria.info("BANK_FEES")?.tamio ?? .varios).rawValue
        var m = Movimiento(
            id: UUID().uuidString, tipo: .gasto, categoria: categoria, persona: quien, folio: "",
            metodo: L.t("Domiciliado", "Direct debit"), monto: comision, hora: "12:00", fecha: dia,
            registradoPor: autor, miembro: nil, categoriaCompleta: categoria,
            nota: L.t("Comisión del banco", "Bank fee"), sinDepositar: false, comprobante: nil,
            auditoria: [AuditEntry(id: "1", titulo: L.t("Creado · \(autor)", "Created · \(autor)"),
                                   detalle: L.t("Comisión de la pareja con \(a.titulo)",
                                                "Fee from the match with \(a.titulo)"))],
            pagadoA: quien)
        m.fondo = await MainActor.run { FondosViewModel.compartido.fondoPorOmision(categoria: categoria) }
        try await repositorioMovimientos().crear(m)
        try await subir(m.id)
        try await emparejar(linea, con: a, comision: m.id)
    }

    /// **«Del papel»** (C5): un cargo que está en el estado de cuenta y el banco
    /// no mandó. Crea el movimiento, lo sube y el servidor escribe la línea a
    /// mano con su pareja. Si el banco la manda después, las junta. Nace
    /// aprobado: pendiente, impediría cerrar el mes que se está cuadrando.
    static func apuntarDelPapel(_ c: CargoDelPapel) async throws {
        if let p = c.pareja {
            try await lineaDelPapel(c, tipo: p.tipo, apunte: p.uid)
            return
        }
        let gasto = c.monto < 0
        let autor = autorActual.isEmpty ? L.t("Sin identificar", "Unidentified") : autorActual
        let dia = FechasCierre.texto(c.dia)
        let metodo = L.t("Domiciliado", "Direct debit")
        var m = Movimiento(
            id: UUID().uuidString, tipo: gasto ? .gasto : .ingreso, categoria: c.categoria,
            persona: gasto ? c.nombre : nil, folio: "", metodo: gasto ? metodo : L.t("Transferencia", "Transfer"),
            monto: abs(c.monto), hora: "12:00",
            fecha: Fechas.calendarioIglesia.date(bySettingHour: 12, minute: 0, second: 0,
                                                of: Fechas.desdeISO(dia + "T17:00:00Z") ?? c.dia) ?? c.dia,
            registradoPor: autor, miembro: nil, categoriaCompleta: c.categoria,
            nota: L.t("Del papel", "From the statement"), sinDepositar: false, comprobante: nil,
            auditoria: [AuditEntry(id: "1", titulo: L.t("Creado · \(autor)", "Created · \(autor)"),
                                   detalle: L.t("Desde el estado de cuenta", "From the bank statement"))],
            pagadoA: gasto ? c.nombre : nil)
        m.estadoRevision = .aprobado
        m.incluidoEnCorte = false
        m.fondo = c.fondo
        try await repositorioMovimientos().crear(m)
        try await subir(m.id)
        try await lineaDelPapel(c, tipo: "movimiento", apunte: m.id)
    }

    private static func lineaDelPapel(_ c: CargoDelPapel, tipo: String, apunte: String) async throws {
        _ = try await supabase.rpc("apuntar_del_papel", params: [
            "p_uid": AnyJSON.string(UUID().uuidString), "p_cuenta": .string(c.cuenta), "p_fecha": .string(FechasCierre.texto(c.dia)),
            "p_monto": .integer(c.monto), "p_movimiento": .string(apunte), "p_nombre": .string(c.nombre),
            "p_tipo": .string(tipo)]).execute()
        await MotorSincronizacion.compartido.sincronizar()
        avisar()
    }

    /// Espera a que el movimiento salga de la cola de subida. El motor no
    /// sube dos veces a la vez: si ya estaba en una vuelta, se le da tiempo.
    @MainActor
    private static func subir(_ id: String) async throws {
        func enCola() -> Bool {
            ((try? cola.read { db in
                try OperacionPendiente.filter(Column("registroId") == id).fetchCount(db)
            }) ?? 1) > 0
        }
        for _ in 0..<8 {
            await MotorSincronizacion.compartido.sincronizar()
            if !enCola() { return }
            try await Task.sleep(nanoseconds: 1_000_000_000)
        }
        throw Fallo.noSubio
    }

    /// «No es de los libros»: un traspaso entre cuentas de la iglesia.
    static func noEsDeLosLibros(_ linea: BancoLineaFila) async throws {
        try await escribir(linea, Pareja(emparejadoTipo: nil, emparejadoUid: nil,
                                         emparejadoPor: autorActual, ignorado: true, comisionUid: nil))
    }

    /// Deshace la pareja o el «no es de los libros». Si es un par de líneas
    /// (el pago de la tarjeta), deshace las dos: una sola dejaría a la otra
    /// apuntando a una que ya no la reconoce.
    static func deshacer(_ linea: BancoLineaFila) async throws {
        let otra = otraLinea(de: linea)
        let vacia = Pareja(emparejadoTipo: nil, emparejadoUid: nil, emparejadoPor: nil,
                           ignorado: false, comisionUid: nil)
        try await escribir(linea, vacia)
        if let otra, otra.emparejadoId == linea.id { try await escribir(otra, vacia) }
    }

    /// Asigna una cuenta del banco a una cuenta de Tamio (cheques, ahorro) o a
    /// un método de pago (tarjeta). Vacío = sin asignar. Solo el administrador.
    static func asignar(_ cuenta: BancoCuentaFila, a valor: String?) async throws {
        struct Cambio: Encodable {
            let cuentaBancoTamio: String?
            enum CodingKeys: String, CodingKey { case cuentaBancoTamio = "cuenta_banco_tamio" }
            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encode(cuentaBancoTamio, forKey: .cuentaBancoTamio)
            }
        }
        try SoloLectura.comprobar()
        let limpio = valor?.trimmingCharacters(in: .whitespaces)
        let v = (limpio?.isEmpty ?? true) ? nil : limpio
        do {
            try await supabase.from("banco_cuentas").update(Cambio(cuentaBancoTamio: v))
                .eq("uid", value: cuenta.id).execute()
        } catch {
            throw traducir(error)
        }
        var fila = cuenta
        fila.cuentaTamio = v
        let guardada = fila
        try? await cola.write { db in try guardada.save(db) }
        avisar()
    }

    // MARK: - La función `banco` (conectar, actualizar, desconectar)

    private struct Respuesta: Decodable {
        let ok: Bool?
        let linkToken: String?
        let conexionUid: String?
        let error: String?
        let codigo: String?
        /// Conectar en el navegador (Mac): la URL de Plaid, y al preguntar,
        /// si ya terminó y si fue cancelada.
        var url: String? = nil
        var listo: Bool? = nil
        var cancelada: Bool? = nil
        enum CodingKeys: String, CodingKey {
            case ok, error, codigo, url, listo, cancelada
            case linkToken   = "link_token"
            case conexionUid = "conexion_uid"
        }
    }

    private static func llamar(_ cuerpo: [String: String]) async throws -> Respuesta {
        #if DEBUG
        // **Solo para ver las franjas de E en el simulador**, que usa la red del
        // Mac y no se puede dejar sin internet: `-banco.simular sinInternet` o
        // `fallo` hace que la función «no conteste» como lo haría de verdad.
        switch UserDefaults.standard.string(forKey: "banco.simular") {
        case "sinInternet": throw Fallo.sinConexion
        case "fallo": throw Fallo.servidor(L.t("El banco no contesta (simulado).", "The bank isn’t answering (simulated)."))
        default: break
        }
        #endif
        do {
            let r: Respuesta = try await supabase.functions.invoke(
                "banco", options: FunctionInvokeOptions(body: cuerpo))
            if let codigo = r.codigo { throw Fallo.servidor(explicacion(codigo, r.error)) }
            return r
        } catch let f as Fallo {
            throw f
        } catch let FunctionsError.httpError(_, data) {
            let r = try? JSONDecoder().decode(Respuesta.self, from: data)
            throw Fallo.servidor(explicacion(r?.codigo ?? "", r?.error))
        } catch {
            throw traducir(error)
        }
    }

    private static func explicacion(_ codigo: String, _ texto: String?) -> String {
        switch codigo {
        case "sin-permiso":
            return L.t("Solo el administrador conecta el banco.", "Only the administrator connects the bank.")
        case "solo-lectura":
            return SoloLectura.Rechazo().errorDescription ?? ""
        case "fuera-de-cobertura":
            return L.t("El banco solo se conecta en iglesias de Estados Unidos (USD).",
                       "The bank can only be connected for churches in the United States (USD).")
        case "banco-apagado":
            return L.t("La conexión con bancos no está disponible ahora.",
                       "Bank connections aren’t available right now.")
        case "sin-sesion":
            return L.t("Tu sesión ha caducado. Vuelve a entrar.", "Your session expired. Please sign in again.")
        case "segundo-factor-falta":
            return L.t("Para conectar el banco, activa la verificación en dos pasos en Ajustes › Cuenta › Seguridad.",
                       "To connect the bank, turn on two-step verification in Settings › Account › Security.")
        case "segundo-factor":
            return L.t("Para conectar el banco, sal y vuelve a entrar con el código de tu app de autenticación.",
                       "To connect the bank, sign out and back in with the code from your authenticator app.")
        default:
            return texto ?? L.t("No se pudo hablar con el banco.", "Couldn’t reach the bank.")
        }
    }

    /// **El administrador conecta el banco solo con la verificación en dos
    /// pasos** (6-oct-2026): Plaid aprobó producción contra la promesa de MFA
    /// antes de abrir su ventana, y la función `banco` (v17) lo exige. Las dos
    /// pantallas de Ajustes › Banco miran esto ANTES de pedir el enlace y, si
    /// falta, abren la hoja del alta con este motivo; al terminar, siguen
    /// solas. Sin red (`nil`) se sigue: el servidor tiene la última palabra.
    struct PedidoSegundoFactor: Identifiable {
        let id = UUID()
        let volviendo: BancoConexionFila?
    }

    /// «Otro nombre…» al asignar una cuenta de cheques o ahorro: se propone el
    /// nombre del banco con sus últimos dígitos, que es como la reconoce quien
    /// apunta los depósitos.
    static func nombrePropuesto(_ c: BancoCuentaFila) -> String {
        c.mascara.isEmpty ? c.nombre : "\(c.nombre) ••\(c.mascara)"
    }

    /// La etiqueta especial del selector que abre «Otro nombre…».
    static let otroNombre = "\u{1}otro"

    static var motivoSegundoFactor: String {
        L.t("Para conectar el banco de la iglesia, primero activa la verificación en dos pasos. Se hace una sola vez.",
            "To connect the church’s bank, first turn on two-step verification. You only do this once.")
    }

    static func faltaSegundoFactor() async -> Bool {
        (try? await SesionSupabase.tieneSegundoFactor()) == false
    }

    /// El `link_token` para abrir la ventana de Plaid. Con `conexion`, el modo
    /// «volver a entrar».
    static func enlace(conexion: String? = nil) async throws -> String {
        var cuerpo = ["accion": "enlace", "idioma": L.esEspanol ? "es" : "en"]
        if let conexion { cuerpo["conexion_uid"] = conexion }
        guard let t = try await llamar(cuerpo).linkToken else {
            throw Fallo.servidor(L.t("Plaid no devolvió el enlace.", "Plaid didn’t return a link."))
        }
        return t
    }

    /// **La Mac conecta en el navegador** (Hosted Link, M2): el enlace de
    /// Plaid y su dirección web, que la Mac abre en Safari.
    static func enlaceNavegador(conexion: String? = nil) async throws -> (linkToken: String, url: URL) {
        var cuerpo = ["accion": "enlace", "idioma": L.esEspanol ? "es" : "en", "navegador": "1"]
        if let conexion { cuerpo["conexion_uid"] = conexion }
        let r = try await llamar(cuerpo)
        guard let t = r.linkToken, let u = r.url.flatMap(URL.init(string:)) else {
            throw Fallo.servidor(L.t("Plaid no devolvió el enlace.", "Plaid didn’t return a link."))
        }
        return (t, u)
    }

    /// Cómo va la sesión del navegador: `nil` si aún no termina; `true` si
    /// conectó (o volvió a entrar); `false` si la persona la cerró sin banco.
    static func terminoNavegador(_ linkToken: String, conexion: String? = nil) async throws -> Bool? {
        var cuerpo = ["accion": "conectar-navegador", "link_token": linkToken]
        if let conexion { cuerpo["conexion_uid"] = conexion }
        let r = try await llamar(cuerpo)
        guard r.listo == true else { return nil }
        if r.cancelada == true { return false }
        await MotorSincronizacion.compartido.sincronizarBanco()
        avisar()
        return true
    }

    /// Cambia el `public_token` de la ventana de Plaid por la conexión.
    @discardableResult
    static func conectar(publicToken: String) async throws -> String? {
        let r = try await llamar(["accion": "conectar", "public_token": publicToken])
        await MotorSincronizacion.compartido.sincronizarBanco()
        avisar()
        return r.conexionUid
    }

    /// «Actualizar»: pide al banco lo nuevo (y el servidor empareja lo seguro),
    /// y después lo baja aquí.
    static func actualizar() async throws {
        _ = try await llamar(["accion": "sincronizar"])
        await MotorSincronizacion.compartido.sincronizarBanco()
        avisar()
    }

    static func desconectar(_ conexion: BancoConexionFila) async throws {
        _ = try await llamar(["accion": "desconectar", "conexion_uid": conexion.id])
        await MotorSincronizacion.compartido.sincronizarBanco()
        avisar()
    }
}

// MARK: - La categoría de Plaid

/// **Lo que Plaid dice que es una línea, en Tamio.** Plaid manda la categoría
/// general (`personal_finance_category.primary`) y un icono suyo; la app NO usa
/// ese icono —es un PNG de su estilo, que baja de su servidor— y pinta uno
/// propio a partir del código, que sigue a la app, se ve en oscuro y funciona
/// sin red (decidido por Iván el 29-sep).
///
/// `tamio` es la categoría de Tamio que se propone al crear un movimiento
/// desde la línea (paso 5 de la fase 5). Nil cuando no hay una que encaje: se
/// pide, no se adivina.
enum BancoCategoria {
    struct Info {
        let simbolo: String
        let es: String
        let en: String
        let tamio: CategoriaClave?
        var nombre: String { L.t(es, en) }
    }

    /// Las categorías generales de Plaid (PFC). Una que no esté aquí —Plaid
    /// añade alguna de vez en cuando— no rompe nada: la fila cae a la flecha.
    static let catalogo: [String: Info] = [
        "INCOME":                    Info(simbolo: "arrow.down.circle", es: "Ingreso", en: "Income", tamio: nil),
        "TRANSFER_IN":               Info(simbolo: "arrow.down.left.circle", es: "Transferencia recibida", en: "Transfer in", tamio: nil),
        "TRANSFER_OUT":              Info(simbolo: "arrow.up.right.circle", es: "Transferencia enviada", en: "Transfer out", tamio: nil),
        "LOAN_PAYMENTS":             Info(simbolo: "creditcard", es: "Pago de préstamo o tarjeta", en: "Loan or card payment", tamio: nil),
        "LOAN_DISBURSEMENTS":        Info(simbolo: "banknote", es: "Préstamo recibido", en: "Loan received", tamio: nil),
        "BANK_FEES":                 Info(simbolo: "building.columns", es: "Comisión del banco", en: "Bank fee", tamio: .varios),
        "ENTERTAINMENT":             Info(simbolo: "ticket", es: "Entretenimiento", en: "Entertainment", tamio: .eventos),
        "FOOD_AND_DRINK":            Info(simbolo: "fork.knife", es: "Comida y bebida", en: "Food and drink", tamio: .alimentos),
        "GENERAL_MERCHANDISE":       Info(simbolo: "bag", es: "Compras", en: "Shopping", tamio: .suministros),
        "HOME_IMPROVEMENT":          Info(simbolo: "hammer", es: "Mantenimiento", en: "Home improvement", tamio: .mantenimiento),
        "MEDICAL":                   Info(simbolo: "cross.case", es: "Salud", en: "Medical", tamio: .ayudas),
        "PERSONAL_CARE":             Info(simbolo: "sparkles", es: "Cuidado personal", en: "Personal care", tamio: .varios),
        "GENERAL_SERVICES":          Info(simbolo: "wrench.and.screwdriver", es: "Servicios", en: "Services", tamio: .varios),
        "GOVERNMENT_AND_NON_PROFIT": Info(simbolo: "building.2", es: "Gobierno y donativos", en: "Government and non-profit", tamio: .donativo),
        "TRANSPORTATION":            Info(simbolo: "car", es: "Transporte", en: "Transportation", tamio: .transporte),
        "TRAVEL":                    Info(simbolo: "airplane", es: "Viajes", en: "Travel", tamio: .transporte),
        "RENT_AND_UTILITIES":        Info(simbolo: "bolt", es: "Renta y servicios", en: "Rent and utilities", tamio: .utilidades),
    ]

    static func info(_ codigo: String?) -> Info? {
        codigo.flatMap { catalogo[$0] }
    }

    /// El detalle que cambia la propuesta de Tamio: la renta no es luz.
    static func tamio(de l: BancoLineaFila) -> CategoriaClave? {
        if l.categoriaDetalle == "RENT_AND_UTILITIES_RENT" { return .renta }
        if l.categoriaDetalle?.hasPrefix("GENERAL_SERVICES_INSURANCE") == true { return .seguros }
        return info(l.categoria)?.tamio
    }
}

// MARK: - El icono de una línea (iPhone, iPad y Mac)

/// **El icono de una línea**: el logo del comercio si Plaid lo reconoce; si
/// no, el icono de Tamio para su categoría; si tampoco, la flecha de entra o
/// sale. El pago de la tarjeta lleva ⇄ y la pendiente, el círculo discontinuo.
///
/// El logo baja de Plaid y se guarda en la caché de URLs del sistema: sin red
/// y sin caché, se ve el icono de la categoría, que no necesita red.
///
/// Vive aquí y no en `BancoView` para que lo compile también la Mac, que no
/// ve `Tamio/Views` (2-oct: en la Mac las líneas salían sin icono).
struct BancoIcono: View {
    let linea: BancoLineaFila
    var esPagoTarjeta = false
    var tamano: CGFloat = 28

    var body: some View {
        Group {
            if !esPagoTarjeta, !linea.pendiente, let texto = linea.logoUrl, let url = URL(string: texto) {
                // **Entero y con esquinas redondeadas, no recortado en círculo.**
                // Plaid manda los logos cuadrados: con `scaledToFill` y un
                // círculo se perdían las esquinas —McDonald's, E-ZPass— y solo
                // se veían bien los que ya eran redondos (Iván, 8-oct).
                AsyncImage(url: url) { fase in
                    if let imagen = fase.image {
                        imagen.resizable().scaledToFit()
                            .clipShape(RoundedRectangle(cornerRadius: tamano * 0.24, style: .continuous))
                    } else {
                        simbolo
                    }
                }
                .frame(width: tamano, height: tamano)
            } else {
                simbolo
            }
        }
        .accessibilityHidden(true)
    }

    private var simbolo: some View {
        let categoria = BancoCategoria.info(linea.categoria)
        let nombre = esPagoTarjeta ? "arrow.left.arrow.right"
            : linea.pendiente ? "circle.dashed"
            : categoria?.simbolo ?? (linea.monto > 0 ? "arrow.down" : "arrow.up")
        return Image(systemName: nombre)
            .font(.system(size: tamano * 0.5, weight: .semibold))
            .foregroundStyle(esPagoTarjeta || linea.pendiente ? Color.secondary
                             : linea.monto > 0 ? Paleta.brand : Color.primary)
            .frame(width: tamano, height: tamano)
            .background(Color.rellenoTerciario, in: Circle())
    }
}

/// **El icono de un apunte de Tamio** en el banco («Sigue sin llegar»): el de
/// su categoría, el mismo que en Movimientos, y el del banco para un
/// depósito. En el círculo gris de `BancoIcono`, para que las dos listas del
/// banco se lean igual (5-oct: en la Mac la columna salía sin iconos).
struct BancoIconoApunte: View {
    let apunte: BancoRepository.Apunte
    var tamano: CGFloat = 28

    var body: some View {
        let nombre = apunte.tipo == .deposito ? "building.columns.fill"
            : Paleta.iconoCategoria(Catalogos.clave(deEtiqueta: apunte.categoria),
                                    nombre: Catalogos.etiquetaDeCategoria(apunte.categoria))
        Image(systemName: nombre)
            .font(.system(size: tamano * 0.5, weight: .semibold))
            .foregroundStyle(apunte.monto > 0 ? Paleta.brand : Color.primary)
            .frame(width: tamano, height: tamano)
            .background(Color.rellenoTerciario, in: Circle())
            .accessibilityHidden(true)
    }
}

private extension Color {
    /// El círculo de detrás del símbolo, el mismo gris de relleno en los dos
    /// sistemas.
    static var rellenoTerciario: Color {
        #if canImport(UIKit)
        Color(.tertiarySystemFill)
        #else
        Color(nsColor: .tertiarySystemFill)
        #endif
    }
}

// MARK: - Textos compartidos (iPhone, iPad y Mac)

enum BancoTextos {
    /// El color del monto de una línea del banco. Lo que no es de los libros
    /// va en azul (`Paleta.traspaso`); lo demás, verde si entra y rojo si
    /// sale. Aquí y no en cada pantalla para que el iPhone y el Mac no se
    /// separen. Lo pendiente lo atenúa quien lo pinta.
    static func color(de l: BancoLineaFila) -> Color {
        if l.ignorado || l.emparejadoTipo == "linea" { return Paleta.traspaso }
        return l.monto > 0 ? Paleta.brand : l.monto < 0 ? Paleta.negativo : .primary
    }

    /// La búsqueda de «Buscar otro en Tamio» no dio nada. Dice también por qué
    /// puede faltar algo que sí está: lo ya emparejado no sale.
    static func sinResultados(_ texto: String) -> String {
        L.t("Nada libre en Tamio con «\(texto)». Lo que ya está emparejado no sale aquí.",
            "Nothing free in Tamio matching “\(texto)”. Entries already matched don’t show here.")
    }

    /// «Checking ••1234».
    static func nombre(_ c: BancoCuentaFila) -> String {
        c.mascara.isEmpty ? c.nombre : "\(c.nombre) ••\(c.mascara)"
    }

    /// «VISA ••7702», para la etiqueta de las líneas de tarjeta.
    static func etiquetaCorta(_ c: BancoCuentaFila) -> String {
        let primera = c.nombre.split(separator: " ").first.map(String.init) ?? c.nombre
        return c.mascara.isEmpty ? primera.uppercased() : "\(primera.uppercased()) ••\(c.mascara)"
    }

    /// «hace 2 h», desde un `timestamptz` del servidor.
    static func hace(_ iso: String?) -> String {
        guard let iso, let d = Fechas.desdeISO(iso) ?? Fechas.desdeTexto(iso) else {
            return L.t("hace un rato", "a while ago")
        }
        // El reloj del servidor va unos segundos por delante del aparato: recién
        // conectado decía «Actualizado dentro de 0 s». Lo del último minuto es
        // «ahora mismo», y nunca en futuro.
        let ahora = Date()
        if d > ahora.addingTimeInterval(-60) { return L.t("ahora mismo", "just now") }
        let f = RelativeDateTimeFormatter()
        f.locale = L.locale
        f.unitsStyle = .short
        return f.localizedString(for: d, relativeTo: ahora)
    }

    /// El día de un `timestamptz` del servidor (`sincronizada_en`,
    /// `creada_en`), en la zona del aparato. `Fechas.diaLegible` es para
    /// fechas de DÍA y lee en UTC a propósito: con un instante, conectar a las
    /// 8 PM de Houston decía «el 30 sept» un 29.
    static func dia(_ iso: String?, corto: Bool = false) -> String {
        guard let iso, let d = Fechas.desdeISO(iso) ?? Fechas.desdeTexto(iso) else { return iso ?? "" }
        let f = L.formateador(corto ? L.t("d MMM", "MMM d") : L.t("d MMM yyyy", "MMM d, yyyy"))
        f.timeZone = .current
        return f.string(from: d)
    }

    /// El título de una línea: el comercio si Plaid lo reconoce, si no el
    /// texto del banco. «Depósito» para una entrada sin comercio.
    static func titulo(_ l: BancoLineaFila) -> String {
        if !l.comercio.isEmpty { return l.comercio }
        // El pago de la tarjeta, visto desde la tarjeta: entra, pero no es un depósito.
        if l.emparejadoTipo == "linea" && l.monto > 0 { return L.t("Pago a la tarjeta", "Card payment") }
        if l.monto > 0 { return L.t("Depósito", "Deposit") }
        return l.nombre.capitalized
    }

    /// Si el texto del banco no dice nada que no diga ya el título: «McDonald's»
    /// y «McDonald's», «NJ E-ZPass» y «NJ EZPASS», «Dunkin'» y «Dunkin' Donuts»
    /// (Iván, 11-oct: salía dos veces lo mismo). Sin mayúsculas, acentos,
    /// signos ni espacios, el uno empieza por el otro.
    static func repiteTitulo(_ l: BancoLineaFila) -> Bool {
        func limpio(_ s: String) -> String {
            String(s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
                .unicodeScalars.filter(CharacterSet.alphanumerics.contains).map(Character.init))
        }
        let t = limpio(titulo(l)), n = limpio(l.nombre)
        guard !t.isEmpty, !n.isEmpty else { return false }
        return t.hasPrefix(n) || n.hasPrefix(t)
    }

    static func monto(_ c: Centavos) -> String {
        (c > 0 ? "+" : c < 0 ? "−" : "") + Money.fmt(abs(c))
    }

    /// «A mano · Iván García, 12 sep 18:40» o «Tamio».
    static func quien(_ l: BancoLineaFila) -> String {
        guard let por = l.emparejadoPor, por != "auto" else { return "Tamio" }
        guard let en = l.emparejadoEn, let d = Fechas.desdeISO(en) ?? Fechas.desdeTexto(en) else { return por }
        return "\(por), \(L.formateador(L.t("d MMM HH:mm", "MMM d HH:mm")).string(from: d))"
    }
}

// MARK: - Banco y libros: la explicación de la diferencia

/// Lo comparten la tarjeta del iPad y la de la Mac: qué renglones explican la
/// resta entre el banco y los libros y con qué signo.
extension BancoRepository.Conciliacion {
    struct Renglon: Identifiable {
        let id: String
        let monto: Centavos
        let titulo: String
        let nombres: String
        /// La lista de la bandeja que lo abre: `sinApuntar`, `sinLlegar`, `emparejados`.
        let lista: String
    }

    /// Libros + renglones = banco, así que cada renglón lleva el signo con el
    /// que mueve los libros hacia el banco: un cargo sin apuntar resta, un
    /// cheque sin cobrar suma (el banco aún tiene ese dinero), un depósito
    /// sin llegar resta.
    var renglones: [Renglon] {
        var r: [Renglon] = []
        func nombres(_ n: [String]) -> String {
            let vistos = n.filter { !$0.isEmpty }
            let tres = vistos.prefix(3).joined(separator: ", ")
            return vistos.count > 3 ? tres + L.t(" y \(vistos.count - 3) más", " and \(vistos.count - 3) more") : tres
        }
        if !cargosSinApuntar.isEmpty {
            let n = cargosSinApuntar.count
            r.append(Renglon(id: "cargos", monto: cargosSinApuntar.reduce(0) { $0 + $1.monto },
                             titulo: L.t("\(n) cargo\(n == 1 ? "" : "s") sin apuntar", "\(n) charge\(n == 1 ? "" : "s") not recorded"),
                             nombres: nombres(cargosSinApuntar.map(BancoTextos.titulo)), lista: "sinApuntar"))
        }
        if !entradasSinApuntar.isEmpty {
            let n = entradasSinApuntar.count
            r.append(Renglon(id: "entradas", monto: entradasSinApuntar.reduce(0) { $0 + $1.monto },
                             titulo: L.t("\(n) entrada\(n == 1 ? "" : "s") sin apuntar", "\(n) deposit\(n == 1 ? "" : "s") not recorded"),
                             nombres: nombres(entradasSinApuntar.map(BancoTextos.titulo)), lista: "sinApuntar"))
        }
        if !gastosSinLlegar.isEmpty {
            let n = gastosSinLlegar.count
            let cheques = gastosSinLlegar.allSatisfy { Catalogos.clave(deMetodo: $0.metodo) == .cheque }
            r.append(Renglon(id: "gastos", monto: -gastosSinLlegar.reduce(0) { $0 + $1.monto },
                             titulo: cheques
                                ? L.t("\(n) cheque\(n == 1 ? "" : "s") sin cobrar", "\(n) uncashed check\(n == 1 ? "" : "s")")
                                : L.t("\(n) gasto\(n == 1 ? "" : "s") sin llegar al banco", "\(n) expense\(n == 1 ? "" : "s") not at the bank yet"),
                             nombres: nombres(gastosSinLlegar.map { a in
                                 Catalogos.clave(deMetodo: a.metodo) == .cheque
                                     ? [a.metodo, a.quien].filter { !$0.isEmpty }.joined(separator: " · ")
                                     : (a.quien.isEmpty ? a.titulo : a.quien)
                             }), lista: "sinLlegar"))
        }
        if !depositosSinLlegar.isEmpty {
            let n = depositosSinLlegar.count
            r.append(Renglon(id: "depositos", monto: -depositosSinLlegar.reduce(0) { $0 + $1.monto },
                             titulo: L.t("\(n) depósito\(n == 1 ? "" : "s") sin llegar", "\(n) deposit\(n == 1 ? "" : "s") not at the bank yet"),
                             // «Depósito · Corte 14 sep» → «Corte 14 sep».
                             nombres: nombres(depositosSinLlegar.map { $0.titulo.components(separatedBy: " · ").last ?? $0.titulo }),
                             lista: "sinLlegar"))
        }
        if !ingresosSinLlegar.isEmpty {
            let n = ingresosSinLlegar.count
            r.append(Renglon(id: "ingresos", monto: -ingresosSinLlegar.reduce(0) { $0 + $1.monto },
                             titulo: L.t("\(n) ingreso\(n == 1 ? "" : "s") sin llegar", "\(n) income entr\(n == 1 ? "y" : "ies") not at the bank yet"),
                             nombres: nombres(ingresosSinLlegar.map { $0.quien.isEmpty ? $0.titulo : $0.quien }),
                             lista: "sinLlegar"))
        }
        if diferenciaParejas != 0 {
            r.append(Renglon(id: "parejas", monto: -diferenciaParejas,
                             titulo: L.t("Diferencias en lo emparejado", "Differences in matches"),
                             nombres: "", lista: "emparejados"))
        }
        return r
    }

    /// «Lo pendiente en el banco (Amazon, −$42.18) no cuenta hasta que se asiente.»
    var notaPendientes: String? {
        guard !pendientes.isEmpty else { return nil }
        let lista = pendientes.prefix(3).map { "\(BancoTextos.titulo($0)), \(BancoTextos.monto($0.monto))" }
            .joined(separator: "; ")
        return L.t("Lo pendiente en el banco (\(lista)) no cuenta hasta que se asiente.",
                   "What’s pending at the bank (\(lista)) doesn’t count until it posts.")
    }
}
