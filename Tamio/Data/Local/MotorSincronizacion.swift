import Foundation
import GRDB
import Network
import Observation
import Supabase

/// **Un opcional que sube como `null`, no como clave ausente.**
///
/// El `Encodable` sintetizado omite los opcionales en `nil`, y un `update` o un
/// `upsert` sin la clave deja la columna como estaba: vaciar un campo en la app
/// no llegaba nunca al servidor, y la bajada siguiente lo devolvía al aparato
/// (visto el 22-oct con «Quitar la firma» del corte). Va solo en los campos que
/// una persona puede vaciar y que la bajada lee de vuelta; los que pone el
/// sistema —folios, el último mes generado— se siguen omitiendo en `nil`, para
/// no borrar en el servidor lo que este aparato todavía no ha bajado.
@propertyWrapper
struct NuloExplicito<Valor: Encodable>: Encodable {
    var wrappedValue: Valor?
    init(wrappedValue: Valor?) { self.wrappedValue = wrappedValue }
    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        if let v = wrappedValue { try c.encode(v) } else { try c.encodeNil() }
    }
}

/// Lleva y trae entre la base del teléfono y Supabase.
///
/// El orden importa: **primero se sube y luego se baja**. Al revés, lo que baja
/// pisaría los cambios locales que aún no han salido.
@Observable
final class MotorSincronizacion {

    static let compartido = MotorSincronizacion()

    enum Estado: Equatable {
        case reposo
        case sincronizando
        /// No se pudo completar; el detalle es para enseñarlo, no para tragárselo.
        case fallo(String)
    }

    private(set) var estado: Estado = .reposo
    private(set) var ultimaSincronizacion: Date?
    /// Cuántos cambios esperan turno para subir. La UI lo enseña para que
    /// nadie crea que algo está guardado en el servidor cuando no lo está.
    private(set) var pendientes = 0

    /// **Cuántas se han rendido**, de las que esperan turno.
    ///
    /// `intentos` y `ultimoError` llevaban desde la primera versión
    /// escribiéndose en el `catch` de `subirPendientes` y **no los leía nadie**:
    /// cuatro apariciones en todo el proyecto —una escritura, dos
    /// declaraciones y la migración que crea las columnas— y cero lecturas. Sin
    /// tope y sin nadie mirando, una operación que no puede salir se reintenta
    /// en cada vuelta para siempre, el contador se queda clavado en "N cambios"
    /// y el motor sigue diciendo `.reposo`: la pantalla asegura que todo está
    /// bien mientras algo lleva días sin subir.
    ///
    /// Ya pasó, aunque se anotara como accidente de pruebas: dos operaciones se
    /// quedaron en la cola intentando subir `m1` y `m2` contra `members_pkey`.
    /// No tenían forma de salir por sí solas.
    private(set) var atascadas = 0

    /// Lo que dijo el servidor la última vez que se intentó una de las
    /// atascadas. Es el único hilo del que tirar cuando algo no sube.
    private(set) var ultimoErrorDeSubida: String?

    /// **Qué registros están esperando turno, para poder marcarlos en su fila.**
    ///
    /// El contador de Ajustes dice CUÁNTOS, y eso no bastó: el 8 de septiembre
    /// decía "2 cambios" durante un día entero y no había forma de saber
    /// cuáles. Iván acabó leyendo el color del icono de la fila —que es el de
    /// la categoría— como si fuera el estado de subida, porque era lo único de
    /// color que había en la pantalla donde estaba mirando.
    ///
    /// La clave es `entidad` y `registroId` juntos, que es como se identifica
    /// una operación en la cola: dos entidades pueden compartir `registroId`
    /// —`aportante` y `miembro` son las dos caras de la misma fila de
    /// `members`— y una fila de padrón no debe marcarse porque Tesorería tenga
    /// algo pendiente de esa persona.
    private(set) var enCola: Set<String> = []
    /// Las que además se rindieron tras `maxIntentos`. Subconjunto de `enCola`:
    /// apartarse no es salirse.
    private(set) var seRindieron: Set<String> = []

    /// Cómo va la subida de un registro concreto, para su fila.
    enum Subida {
        /// No hay nada pendiente suyo: lo que se ve es lo que hay en el servidor.
        case alDia
        /// Esperando turno. **Naranja, no rojo**: todavía no ha fallado nada, y
        /// pintar de rojo lo que lleva tres segundos en la cola es gritar por
        /// costumbre. Quien grita siempre deja de ser creído.
        case enCola
        /// Se intentó `maxIntentos` veces y no salió. Esto SÍ es rojo: alguien
        /// tiene que mirarlo, y hasta hoy nadie podía.
        case noSubio
    }

    func subida(_ entidad: String, _ id: String) -> Subida {
        let clave = Self.clave(entidad, id)
        if seRindieron.contains(clave) { return .noSubio }
        return enCola.contains(clave) ? .enCola : .alDia
    }

    /// El separador es un carácter que no puede salir en un uuid ni en un
    /// nombre de entidad, para que no haya dos claves distintas que colisionen.
    private static func clave(_ entidad: String, _ id: String) -> String {
        "\(entidad)\u{1}\(id)"
    }

    /// Cuántas veces se reintenta una operación antes de dejarla descansar.
    ///
    /// **No se tira: se aparta.** Descartarla sería perder un cambio que
    /// alguien escribió; seguir reintentándola cada vez es gastar una petición
    /// por vuelta en algo que ya falló cinco veces seguidas. Así que se queda en
    /// la cola, deja de estorbar, y el botón de sincronizar a mano las despierta
    /// —quien lo pulsa está pidiendo justamente eso—.
    static let maxIntentos = 5

    private var cola: DatabaseQueue { BaseLocal.compartida.cola }
    private let repoRemoto = SupabaseMovimientosRepository()

    #if os(iOS)
    @ObservationIgnored private let red = NWPathMonitor()
    @ObservationIgnored private var espera: Task<Void, Never>?
    /// Se guardó algo y aún no ha salido: se manda en cuanto haya red.
    @ObservationIgnored private var porSubir = false

    /// La app vio la red caída. `porSubir` vive en memoria: cerrarla sin
    /// conexión y volver a abrirla lo olvidaba, y lo guardado se quedaba en la
    /// cola aunque volviera la red, hasta salir de la app y entrar otra vez
    /// (1-ene, en un iPhone de verdad). `subirPronto` mira si queda algo.
    @ObservationIgnored private var sinRed = false

    private init() {
        red.pathUpdateHandler = { [weak self] camino in
            let hay = camino.status == .satisfied
            Task { @MainActor in
                guard let self else { return }
                let vuelve = hay && self.sinRed
                self.sinRed = !hay
                if hay, vuelve || self.porSubir { self.subirPronto() }
            }
        }
        red.start(queue: .global(qos: .utility))
    }

    /// **Lo guardado sale al guardar.** En el iPhone y el iPad un gasto, su
    /// recibo o su corrección esperaban a que la app se cerrara y volviera: en
    /// un iPad abierto sobre la mesa son horas, y mientras tanto el Mac y el
    /// cierre de mes no lo tenían (26-dic).
    ///
    /// Espera un momento para que un guardado de varias filas suba de una vez.
    /// Sin red no lo intenta: cada intento fallido acerca a `maxIntentos`.
    @MainActor
    func subirPronto() {
        // Las pruebas unitarias cuentan la cola: que no se vacíe sola.
        guard !ModoRevision.sinLogin, NSClassFromString("XCTestCase") == nil else { return }
        porSubir = true
        espera?.cancel()
        espera = Task {
            try? await Task.sleep(for: .milliseconds(600))
            // Al arrancar, o en Por revisar, puede haberlo subido ya otra vuelta.
            guard !Task.isCancelled, await quedaPorSubir() else { return }
            // La que está en marcha pudo leer la cola antes de este cambio.
            while estado == .sincronizando, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(300)) }
            guard !Task.isCancelled, red.currentPath.status == .satisfied else { return }
            porSubir = false
            // Aparte: guardar otra cosa cancela la espera, no la subida.
            Task {
                await sincronizar()
                if await quedaPorSubir() { porSubir = true }
            }
        }
    }

    private func quedaPorSubir() async -> Bool {
        ((try? await cola.read { db in
            try OperacionPendiente.filter(Column("intentos") < Self.maxIntentos).fetchCount(db)
        }) ?? 0) > 0
    }
    #else
    private init() {}
    #endif

    // MARK: - Lo que se enseña

    /// El estado del motor en una frase, para las dos pantallas de Ajustes.
    ///
    /// Vivía suelto dentro de la vista del iPhone, así que el iPad no lo tenía
    /// y se inventaba el suyo: un `@State` que decía "Sincronizado" siempre y
    /// un contador que subía de tres en tres al pulsar. Quien lo enseña no
    /// puede ser quien decide qué dice.
    var estadoLegible: String {
        // Sin sesión, `sincronizar()` se da la vuelta en la primera línea. Si
        // no se dice, la pantalla queda en "Sin sincronizar todavía" y el
        // botón parece roto: no lo está, es que no hay a dónde subir.
        guard !ModoRevision.sinLogin else {
            return L.t("Sin sesión", "Not signed in")
        }
        switch estado {
        case .sincronizando: return L.t("Sincronizando…", "Syncing…")
        case .fallo(let detalle): return detalle
        case .reposo:
            guard let fecha = ultimaSincronizacion else {
                return L.t("Sin sincronizar todavía", "Not synced yet")
            }
            let f = DateFormatter()
            f.locale = L.locale
            f.dateStyle = .short
            f.timeStyle = .short
            return f.string(from: fecha)
        }
    }

    /// Los cambios que esperan turno, en la frase que se lee en pantalla.
    /// La última vuelta no terminó. Es para el punto de color de Ajustes: un
    /// punto verde fijo junto a "Sincronizado" era lo que había antes, y decía
    /// lo mismo con la sincronización rota.
    var haFallado: Bool {
        if case .fallo = estado { return true }
        return false
    }

    /// Si tiene sentido ofrecer el botón de sincronizar a mano.
    var puedeSincronizar: Bool { !ModoRevision.sinLogin && estado != .sincronizando }

    var pendientesLegible: String {
        pendientes == 1
            ? L.t("1 cambio", "1 change")
            : L.t("\(pendientes) cambios", "\(pendientes) changes")
    }

    // MARK: - API

    /// - Parameter reintentarLoAtascado: despierta las operaciones que se
    ///   habían rendido tras `maxIntentos`. Lo pasan los tres sitios donde el
    ///   usuario pide sincronizar A MANO —el botón de las dos pantallas de
    ///   Ajustes y el tirón de refresco—, porque eso es exactamente lo que está
    ///   pidiendo. Las vueltas automáticas no las tocan: si ya falló cinco
    ///   veces, volver a intentarlo cada vez que la app pasa a primer plano no
    ///   la va a arreglar.
    @MainActor
    func sincronizar(reintentarLoAtascado: Bool = false) async {
        guard estado != .sincronizando, !ModoRevision.sinLogin else { return }
        estado = .sincronizando
        if reintentarLoAtascado { await despertarAtascadas() }

        var fallidos: [PasoFallido] = []
        /// Un paso de la vuelta. **Si lanza, se anota y se sigue**: ver
        /// `PasoFallido`.
        func paso(_ nombre: String, _ cuerpo: () async throws -> Void) async {
            do { try await cuerpo() } catch { fallidos.append(PasoFallido(nombre: nombre, error: error)) }
        }

        // Subir va PRIMERO, como siempre. Que falle ya no cancela las bajadas:
        // ninguna puede pisar un cambio local sin subir, porque todas saltan
        // las filas con operación en la cola (`avance.saltada()`) y el cursor
        // no pasa del hueco.
        await paso(L.t("Subir cambios", "Uploading changes")) { try await self.subirPendientes() }
        await paso(L.t("Movimientos", "Transactions")) { try await self.bajarCambios() }
        await paso(L.t("Historial de movimientos", "Transaction history")) { try await self.bajarHistorialMovimientos() }
        await paso(L.t("Aportantes", "Members")) { try await self.bajarAportantes() }
        // Los parentescos DESPUÉS de las personas: cada fila apunta a dos
        // fichas por uid, y una relación cuyo otro extremo no ha bajado
        // se salta entera hasta la vuelta siguiente.
        await paso(L.t("Parentescos", "Relationships")) { try await self.bajarParentescos() }
        // La asistencia DESPUÉS de los cultos: cada marca apunta a uno por
        // id, y una lista cuyo culto no ha bajado no se puede colocar.
        await paso(L.t("Cultos", "Services")) { try await self.bajarCultos() }
        await paso(L.t("Agenda", "Calendar")) { try await self.bajarAgenda() }
        await paso(L.t("Actas", "Minutes")) { try await self.bajarActas() }
        await paso(L.t("Cartas", "Letters")) { try await self.bajarCartas() }
        await paso(L.t("Registro", "Log")) { try await self.bajarRegistro() }
        await paso(L.t("Plantillas", "Templates")) { try await self.bajarPlantillas() }
        // Después de los miembros: cada traslado apunta a una persona por
        // uid, igual que los parentescos.
        await paso(L.t("Traslados", "Transfers")) { try await self.bajarTraslados() }
        // Las tres hijas del culto, después de él y por la misma razón que
        // los parentescos van después de las personas.
        await paso(L.t("Asistencia", "Attendance")) { try await self.bajarAsistencia() }
        await paso(L.t("Puestos", "Service roles")) { try await self.bajarPuestos() }
        await paso(L.t("Orden del culto", "Service order")) { try await self.bajarOrden() }
        await paso(L.t("Iglesia", "Church")) { try await self.bajarIglesia() }
        // Los cortes DESPUÉS de los movimientos: el corte apunta a
        // movimientos por id, y resolver un puntero a algo que todavía no
        // ha bajado deja el corte vacío hasta la vuelta siguiente.
        await paso(L.t("Cortes", "Counts")) { try await self.bajarCortes() }
        await paso(L.t("Movimientos del corte", "Count transactions")) { try await self.bajarCorteMovimientos() }
        await paso(L.t("Depósitos", "Deposits")) { try await self.bajarDepositos() }
        // El banco DESPUÉS de depósitos y movimientos: sus líneas apuntan a
        // ellos por uid («Visto en el banco»).
        await paso(L.t("Banco", "Bank")) { try await self.bajarBanco() }
        await paso(L.t("Categorías", "Categories")) { try await self.bajarCategorias() }
        await paso(L.t("Importaciones", "Imports")) { try await self.bajarImportaciones() }
        await paso(L.t("Fondos", "Funds")) { try await self.bajarFondos() }
        await paso("QuickBooks") { try await self.bajarQuickBooks() }
        await paso(L.t("Presupuesto", "Budget")) { try await self.bajarPresupuesto() }
        // Las definiciones recurrentes, ANTES de que la app las
        // materialice: si otro aparato creó la renta, este tiene que
        // conocerla para no volver a registrarla por su cuenta.
        await paso(L.t("Recurrentes", "Recurring")) { try await self.bajarRecurrentes() }
        // Los recibos al final: son archivos, tardan, y ninguna otra cosa
        // depende de ellos. Que falle la subida de una foto no puede dejar
        // sin sincronizar el resto.
        try? await subirRecibosPendientes()
        // Los meses cerrados al final y sin poder fallar: si no contesta, vale
        // lo que había.
        await CandadoDeMeses.compartido.cargar()

        if fallidos.isEmpty {
            ultimaSincronizacion = Date()
            estado = .reposo
        } else {
            // **No se toca `ultimaSincronizacion`.** La vuelta no terminó
            // entera, y poner la hora de ahora sería decir que sí.
            estado = .fallo(Self.legible(fallidos))
        }

        await recontarPendientes()
        // Terminar sin excepciones no es terminar bien: lo que se rindió sigue
        // ahí, y callarlo es lo que dejaba a la pantalla diciendo que todo
        // estaba sincronizado con cambios de hace días sin subir.
        if atascadas > 0, estado == .reposo {
            estado = .fallo(atascadasLegible)
        }
    }

    /// **Solo el banco**, sin la vuelta entera: lo llaman «Actualizar»,
    /// conectar y desconectar, que acaban de cambiar esas tres tablas en el
    /// servidor y quieren verlo ya. Un fallo aquí no es un fallo de la
    /// sincronización: se queda lo que había y la próxima vuelta lo trae.
    @MainActor
    func sincronizarBanco() async {
        guard !ModoRevision.sinLogin else { return }
        try? await bajarBanco()
    }

    /// Un paso de la vuelta que lanzó, con el nombre de lo que traía.
    ///
    /// **Los pasos ya no se cancelan entre ellos.** Eran veinte `try await`
    /// seguidos dentro de un solo `do`: el primero que lanzara se llevaba por
    /// delante TODOS los de abajo, y el `catch` guardaba un mensaje de
    /// servidor sin decir de qué paso, así que ni se podía saber cuáles.
    ///
    /// El día que se escribió esto, la pantalla de Cartas del iPhone decía
    /// "0 templates · 0 issued in September" con Tesorería llena y "Por
    /// revisar" en 9. Cartas y plantillas son los pasos 8 y 10; los
    /// movimientos, el 2. **Esa forma exacta —lo de arriba bien y lo de abajo
    /// vacío— es la firma de este `do`**, y con el mensaje de entonces no
    /// había manera de confirmar qué paso se cayó: por eso `legible` ahora
    /// nombra el paso.
    ///
    /// Y lo mismo les pasaba, calladas, a las diez entidades de detrás:
    /// traslados, asistencia, puestos, orden, iglesia, cortes, sus
    /// movimientos, depósitos, categorías y recurrentes.
    ///
    /// **El orden se conserva** —las hijas después de sus padres—, que es
    /// otra cosa: una fila cuyo padre no bajó se salta sola hasta la vuelta
    /// siguiente, y eso ya estaba resuelto (`AvanceCursor`). Lo que no puede
    /// ser es que no baje nadie porque uno se cayó.
    private struct PasoFallido {
        let nombre: String
        let error: Error
    }

    /// Qué se quedó sin bajar, en la frase que se lee en Ajustes. **Dice el
    /// nombre del paso**: un mensaje de PostgREST suelto no deja saber qué
    /// pantalla va a salir incompleta, que es lo único que importa aquí.
    private static func legible(_ fallidos: [PasoFallido]) -> String {
        let detalle = fallidos[0].error.localizedDescription
        guard fallidos.count > 1 else {
            return L.t("\(fallidos[0].nombre) no se pudo sincronizar: \(detalle)",
                       "\(fallidos[0].nombre) couldn't sync: \(detalle)")
        }
        let otros = fallidos.count - 1
        let resto = otros == 1
            ? L.t("y 1 parte más", "and 1 more")
            : L.t("y \(otros) partes más", "and \(otros) more")
        return L.t("\(fallidos[0].nombre) \(resto) no se pudieron sincronizar: \(detalle)",
                   "\(fallidos[0].nombre) \(resto) couldn't sync: \(detalle)")
    }

    /// El texto que sustituye a la fecha cuando algo se quedó por el camino.
    /// Dice CUÁNTAS y QUÉ dijo el servidor: sin lo segundo no hay por dónde
    /// empezar a mirar.
    private var atascadasLegible: String {
        let cuantas = atascadas == 1
            ? L.t("1 cambio no pudo subir", "1 change couldn't be uploaded")
            : L.t("\(atascadas) cambios no pudieron subir", "\(atascadas) changes couldn't be uploaded")
        guard let detalle = ultimoErrorDeSubida, !detalle.isEmpty else { return cuantas }
        return "\(cuantas): \(detalle)"
    }

    /// Vuelve a poner a cero el contador de intentos de las que se rindieron.
    /// No borra nada: lo que estaba en la cola sigue en la cola.
    func despertarAtascadas() async {
        try? await cola.write { db in
            try db.execute(sql: "update outbox set intentos = 0 where intentos >= ?",
                           arguments: [Self.maxIntentos])
        }
    }

    @MainActor
    func recontarPendientes() async {
        // Se leen ENTERAS y no solo su cuenta: las filas necesitan saber cuáles
        // son suyas. La cola es una cola —lo normal es que esté vacía o con
        // unas pocas—, así que traérselas no es caro.
        let todas = (try? await cola.read { db in
            try OperacionPendiente.order(Column("creadoEn")).fetchAll(db)
        }) ?? []
        let rendidas = todas.filter { $0.intentos >= Self.maxIntentos }

        pendientes = todas.count
        atascadas = rendidas.count
        // La más vieja primero: la que lleva más tiempo atascada es la que
        // mejor explica por qué, y las que vinieron detrás suelen ser la misma
        // causa repetida.
        ultimoErrorDeSubida = rendidas.first?.ultimoError
        enCola = Set(todas.map { Self.clave($0.entidad, $0.registroId) })
        seRindieron = Set(rendidas.map { Self.clave($0.entidad, $0.registroId) })
    }

    // MARK: - Subida

    private func subirPendientes() async throws {
        let operaciones = try await cola.read { db in
            try OperacionPendiente.order(Column("creadoEn")).fetchAll(db)
        }

        for op in operaciones {
            // Se aparta, no se tira: la operación sigue en la cola y el botón
            // de sincronizar a mano la despierta. Ver `maxIntentos`.
            guard op.intentos < Self.maxIntentos else { continue }
            do {
                try await subir(op)
                _ = try await cola.write { db in
                    try OperacionPendiente.deleteOne(db, key: op.id)
                }
            } catch let error as PostgrestError where FalloCierre.mesCerrado(error) != nil {
                try? await apartarPorMesCerrado(op, FalloCierre.mesCerrado(error)!)
            } catch {
                // Se anota el fallo y se sigue con las demás: que un registro
                // dé problemas no puede bloquear la cola entera para siempre.
                // **Quedarse sin red no cuenta como intento**: el registro no
                // tiene nada malo, y con cinco se quedaría apartado hasta que
                // alguien sincronizara a mano.
                let intento = Self.esFaltaDeRed(error) ? 0 : 1
                try? await cola.write { db in
                    try db.execute(sql: """
                        update outbox set intentos = intentos + ?, ultimoError = ?
                        where id = ?
                        """, arguments: [intento, error.localizedDescription, op.id])
                }
            }
        }
    }

    /// Sin `timedOut`: uno que siempre tarda demasiado sí tiene algo que mirar.
    static func esFaltaDeRed(_ error: Error) -> Bool {
        guard let e = error as? URLError else { return false }
        return [.notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost, .dataNotAllowed].contains(e.code)
    }

    /// **El mes se cerró antes de que esto subiera** (C14). Reintentarlo no lo
    /// arregla: lo decide una persona. Deja de contar aquí —en el servidor no
    /// está— y espera en Por revisar; un cambio en algo que ya estaba vuelve a
    /// verse como está allí. Lo que no es de esos tres (la cuenta de un corte ya
    /// depositado) se queda en la cola diciendo por qué, y entra si se reabre.
    func apartarPorMesCerrado(_ op: OperacionPendiente, _ periodo: String) async throws {
        switch op.entidad {
        case "movimiento": try await apartarMovimiento(op, periodo)
        case "traspasoFondo": try await apartarTraspaso(op, periodo)
        case "deposito" where op.operacion == OperacionPendiente.Operacion.crear.rawValue:
            try await apartarDeposito(op.registroId, periodo)
        case "corte":
            // El corte se marcó depositado con su depósito: si ese aún no subió,
            // los dos esperan juntos, y el corte sube después, abierto.
            let deposito = try await cola.read { db -> String? in
                guard let d = try CorteFila.fetchOne(db, key: op.registroId)?.depositoId else { return nil }
                return try Self.alta(db, "deposito", d) == nil ? nil : d
            }
            if let deposito { try await apartarDeposito(deposito, periodo) } else { try await dejarEnCola(op, periodo) }
        default: try await dejarEnCola(op, periodo)
        }
    }

    private static func alta(_ db: Database, _ entidad: String, _ id: String) throws -> OperacionPendiente? {
        try OperacionPendiente.filter(Column("entidad") == entidad && Column("registroId") == id
                                      && Column("operacion") == OperacionPendiente.Operacion.crear.rawValue).fetchOne(db)
    }

    private func dejarEnCola(_ op: OperacionPendiente, _ periodo: String) async throws {
        let mes = FechasCierre.Mes(periodo)
        let motivo = L.t("\(mes) ya está cerrado. Usa una fecha de un mes abierto o pide que lo reabran.",
                         "\(mes) is already closed. Use a date in an open month or ask to have it reopened.")
        try await cola.write { db in
            try db.execute(sql: "update outbox set intentos = ?, ultimoError = ? where id = ?",
                           arguments: [Self.maxIntentos, motivo, op.id])
        }
    }

    private func apartarMovimiento(_ op: OperacionPendiente, _ periodo: String) async throws {
        let alta = op.operacion == OperacionPendiente.Operacion.crear.rawValue, autor = autorActual
        // Sin saber cómo está en el servidor no se puede deshacer aquí: la
        // operación sigue en la cola y se prueba en la vuelta siguiente.
        let remota = alta ? nil : try await filaRemota(op.registroId)
        try await cola.write { db in
            guard let fila = try MovimientoFila.fetchOne(db, key: op.registroId) else {
                _ = try OperacionPendiente.deleteOne(db, key: op.id)
                return
            }
            // Si en el servidor ya no está, no queda nada que cambiar.
            if alta || remota != nil {
                try NoEntro(id: fila.id, operacion: op.operacion, fila: NoEntro.json(fila), antes: remota.map(NoEntro.json), autor: autor,
                            periodo: periodo, sePuedeMover: alta && !fila.borrado, creadoEn: op.creadoEn).save(db)
            }
            if alta {
                // Con él se va de su corte: allí tampoco puede contar.
                try db.execute(sql: "delete from outbox where entidad = 'corteMovimiento' and registroId in (select id from corteMovimiento where movimientoId = ?)",
                               arguments: [fila.id])
                try db.execute(sql: "delete from corteMovimiento where movimientoId = ?", arguments: [fila.id])
                try fila.delete(db)
            } else if let remota {
                try remota.save(db)
            } else {
                try fila.delete(db)
            }
            _ = try OperacionPendiente.deleteOne(db, key: op.id)
        }
    }

    /// **El dinero vuelve a la caja**: el corte se queda abierto, como si nadie
    /// hubiera ido al banco, y conserva sus movimientos y su segunda firma.
    private func apartarDeposito(_ id: String, _ periodo: String) async throws {
        let autor = autorActual
        try await cola.write { db in
            guard let op = try Self.alta(db, "deposito", id) else { return }
            guard let d = try DepositoFila.fetchOne(db, key: id) else {
                _ = try OperacionPendiente.deleteOne(db, key: op.id)
                return
            }
            var corte = try CorteFila.filter(Column("depositoId") == id && Column("borrado") == false).fetchOne(db)
            let dentro = try MovimientoFila.fetchAll(db, sql: """
                select m.* from movimiento m join corteMovimiento c on c.movimientoId = m.id
                where c.corteId = ? and c.borrado = 0 and m.borrado = 0
                """, arguments: [corte?.id ?? ""])
            corte?.estado = CorteFila.abierto
            corte?.depositoId = nil
            corte?.descripcion = ""
            let efectivo = dentro.isEmpty ? d.monto : dentro.filter { Catalogos.clave(deMetodo: $0.metodo) == .efectivo }
                .reduce(0) { $0 + ($1.tipo == "gasto" ? -$1.monto : $1.monto) }
            try NoEntro(id: id, entidad: NoEntro.Clase.deposito.rawValue, operacion: op.operacion, fila: NoEntro.json(d),
                        antes: corte.map(NoEntro.json), efectivo: min(max(efectivo, 0), d.monto), autor: autor, periodo: periodo,
                        sePuedeMover: corte != nil, creadoEn: op.creadoEn).save(db)
            if let corte {
                try corte.update(db)
                // Lo pudo subir ya otra vuelta como depositado, o llevar otros cambios.
                try OfflineMovimientosRepository.encolarOtra(db, entidad: "corte", id: corte.id, operacion: .actualizar)
            }
            try d.delete(db)
            _ = try OperacionPendiente.deleteOne(db, key: op.id)
        }
    }

    private func apartarTraspaso(_ op: OperacionPendiente, _ periodo: String) async throws {
        let alta = op.operacion == OperacionPendiente.Operacion.crear.rawValue, autor = autorActual
        let filas: [TraspasoFondoLeido] = alta ? [] : try await supabase.from("traspasos_fondo").select()
            .eq("church_id", value: churchIdActivo).eq("uid", value: op.registroId).limit(1).execute().value
        let remota = filas.first.flatMap { $0.deleted == true ? nil : $0.local }
        try await cola.write { db in
            if let fila = try TraspasoFondoFila.fetchOne(db, key: op.registroId) {
                if alta || remota != nil {
                    try NoEntro(id: fila.id, entidad: op.entidad, operacion: op.operacion, fila: NoEntro.json(fila), antes: remota.map(NoEntro.json),
                                autor: autor, periodo: periodo, sePuedeMover: alta && !fila.borrado, creadoEn: op.creadoEn).save(db)
                }
                if let remota { try remota.save(db) } else { try fila.delete(db) }
            }
            _ = try OperacionPendiente.deleteOne(db, key: op.id)
        }
    }

    /// Cómo está un movimiento en el servidor; nil si allí ya no está.
    private func filaRemota(_ uid: String) async throws -> MovimientoFila? {
        let filas: [FilaRemota] = try await supabase.from("transactions").select()
            .eq("church_id", value: churchIdActivo).eq("uid", value: uid).limit(1).execute().value
        return filas.first.flatMap { $0.deleted == true ? nil : $0.fila }
    }

    private func subir(_ op: OperacionPendiente) async throws {
        if op.entidad == "iglesia" {
            try await subirIglesia(op.registroId)
            return
        }
        if op.entidad == "aportante" {
            try await subirAportante(op)
            return
        }
        if op.entidad == "miembro" {
            try await subirMiembro(op)
            return
        }
        if op.entidad == "parentesco" {
            try await subirParentesco(op)
            return
        }
        if op.entidad == "culto" {
            try await subirCulto(op)
            return
        }
        if op.entidad == "evento" {
            try await subirEvento(op)
            return
        }
        if op.entidad == "acta" {
            try await subirActa(op)
            return
        }
        if op.entidad == "carta" {
            try await subirCarta(op)
            return
        }
        if op.entidad == "apunte" {
            try await subirApunte(op)
            return
        }
        if op.entidad == "asistencia" {
            try await subirAsistencia(op)
            return
        }
        if op.entidad == "puesto" {
            try await subirPuesto(op)
            return
        }
        if op.entidad == "orden" {
            try await subirOrden(op)
            return
        }
        if op.entidad == "corte" {
            try await subirCorte(op)
            return
        }
        if op.entidad == "corteMovimiento" {
            try await subirCorteMovimiento(op)
            return
        }
        if op.entidad == "deposito" {
            try await subirDeposito(op)
            return
        }
        if op.entidad == "categoriaCustom" {
            try await subirCategoria(op)
            return
        }
        if op.entidad == "movimientoRecurrente" {
            try await subirRecurrente(op)
            return
        }
        if op.entidad == "importacion" {
            try await subirImportacion(op)
            return
        }
        if op.entidad == "fondo" {
            try await subirFondo(op)
            return
        }
        if op.entidad == "fondoCategoria" {
            try await subirFondoCategoria(op)
            return
        }
        if op.entidad == "traspasoFondo" {
            try await subirTraspasoFondo(op)
            return
        }
        if op.entidad == "mapeoQB" {
            try await subirMapeoQB(op)
            return
        }
        if op.entidad == "exportacionContable" {
            try await subirExportacionContable(op)
            return
        }
        if op.entidad == "presupuesto" {
            try await subirPresupuesto(op)
            return
        }
        if op.entidad == "presupuestoLinea" {
            try await subirPresupuestoLinea(op)
            return
        }
        if op.entidad == "presupuestoAviso" {
            try await subirPresupuestoAviso(op)
            return
        }
        guard let fila = try await cola.read({ db in
            try MovimientoFila.fetchOne(db, key: op.registroId)
        }) else { return }

        switch OperacionPendiente.Operacion(rawValue: op.operacion) {
        case .crear:
            // `crear` del repositorio remoto pide el folio al contador de
            // Postgres: aquí es donde el provisional se convierte en definitivo.
            try await repoRemoto.crear(fila.movimientoSinPrefijo)
            try await marcarSubido(op.registroId)

        case .actualizar:
            try await repoRemoto.actualizar(fila.movimientoSinPrefijo)
            try await marcarSubido(op.registroId)

        case .eliminar:
            try await repoRemoto.eliminar(id: op.registroId)
            _ = try await cola.write { db in
                try MovimientoFila.deleteOne(db, key: op.registroId)
            }

        case .none:
            return
        }
    }

    /// Tras subir, el registro deja de ser provisional. El folio definitivo lo
    /// traerá la bajada, que es quien lee lo que quedó realmente en el servidor.
    private func marcarSubido(_ id: String) async throws {
        _ = try await cola.write { db in
            try db.execute(sql: "update movimiento set folioProvisional = 0 where id = ?",
                           arguments: [id])
        }
    }

    // MARK: - Hasta dónde puede llegar el cursor

    /// **Lleva la cuenta de hasta dónde puede avanzar el cursor de una bajada.**
    ///
    /// Las dieciséis bajadas piden lo cambiado desde una marca —`updated_at`
    /// mayor que el cursor guardado—, aplican fila por fila y al terminar
    /// guardan la marca de la ÚLTIMA fila del lote. El problema es lo que hay en
    /// medio: una fila cuyo registro tiene algo pendiente de subir **no se
    /// aplica**, para no pisar lo local. Y el cursor pasaba por encima igual.
    ///
    /// O sea que esa versión del servidor no se aplicaba y no se volvía a pedir
    /// nunca: el cursor ya estaba más allá y la consulta es `>`. Como se sube
    /// antes de bajar, quedar pendiente en ese momento significa que la subida
    /// ACABA de fallar, así que las dos mitades se juntan en el peor sitio: lo
    /// mío no salió, lo suyo se descartó, y las dos copias divergen en silencio.
    ///
    /// La regla es la de cualquier marca de agua: **avanza hasta el primer
    /// hueco y ahí se planta**. Lo que viene después del hueco sí se aplica
    /// —guardar dos veces la misma fila no hace daño, y no aplicarla sería
    /// perder tiempo—, pero no se da por leído: la vuelta siguiente vuelve a
    /// pedir desde el hueco y lo reintenta. En cuanto la operación pendiente
    /// sale, el hueco se cierra y el cursor sigue.
    struct AvanceCursor {
        private var hasta: String?
        private var hayHueco = false

        /// Esta fila se aplicó. Solo mueve la marca si no ha habido huecos
        /// antes: pasado uno, lo que venga detrás se aplica pero no cuenta.
        mutating func aplicada(_ marca: String?) {
            guard !hayHueco, let marca else { return }
            hasta = marca
        }

        /// Esta fila se saltó. A partir de aquí el cursor ya no se mueve.
        mutating func saltada() { hayHueco = true }

        /// La marca que se puede guardar, o `nil` si el hueco estaba en la
        /// primera fila y no hay nada nuevo que dar por leído.
        var cursor: String? { hasta }
    }

    // MARK: - Que el servidor conteste QUÉ tocó

    /// Una fila que el servidor devuelve para decir "esta la escribí yo".
    ///
    /// Solo se pide `uid`: el cuerpo entero no se usa para nada y en `members`
    /// son cuarenta columnas por cada persona de una bajada de quinientas.
    struct FilaTocada: Decodable { let uid: String }

    /// **Un `update` que no toca ninguna fila NO es un error para PostgREST.**
    ///
    /// Devuelve 204 y se va tan tranquilo. Eso ya costó todo lo que se escribía
    /// en Ajustes · Iglesia —la moneda volvía a MXN en cada arranque, el logo
    /// desaparecía— sin un solo error por ninguna parte: la operación se
    /// borraba de la cola como si hubiera salido bien y la siguiente bajada
    /// traía los valores viejos encima. `subirIglesia` se blindó entonces
    /// (`nadieRecibioLaIglesia`) y las otras once subidas se quedaron como
    /// estaban; esto es aquello, extraído para que valga en todas.
    ///
    /// Pasa siempre que el servidor decide no escribir sin quejarse: una
    /// política de RLS que filtra a este rol, o un `uid` que allí no existe.
    ///
    /// **El borrado es la excepción**: que no haya nada que borrar es el final
    /// que se buscaba, no un fallo. Se llega ahí de una forma corriente —crear
    /// algo sin red y darlo de baja antes de que llegue a salir: `encolar` deja
    /// un solo `eliminar`, porque el colapso solo cubre `crear` + `actualizar`,
    /// y la cola acaba pidiendo borrar una fila que allá no se creó nunca—.
    /// Exigirle al servidor que confirme haber tocado algo la dejaría atascada
    /// para siempre.
    private func exigir(_ tocadas: [FilaTocada], tabla: String,
                        _ op: OperacionPendiente) throws {
        guard op.operacion != OperacionPendiente.Operacion.eliminar.rawValue else { return }
        guard !tocadas.isEmpty else {
            throw FalloDeSubida.nadieRecibio(tabla: tabla, id: op.registroId)
        }
    }

    // MARK: - Aportantes

    private struct AportanteEscritura: Encodable {
        let uid: String
        let churchId: String
        let nombre: String
        @NuloExplicito var telefono: String?
        @NuloExplicito var email: String?
        @NuloExplicito var rfc: String?
        @NuloExplicito var direccion: String?
        @NuloExplicito var estadoCivil: String?
        @NuloExplicito var fechaNacimiento: String?
        @NuloExplicito var fechaIngreso: String?
        @NuloExplicito var fechaCongregacion: String?
        let estadoMembresia: String
        /// **La bandera de la baja**, como entero 0/1 porque así está
        /// declarada en `members`. Sin ella, una baja hecha desde el teléfono
        /// dejaba a la persona contada como activa en el app web.
        let activo: Int
        @NuloExplicito var fechaBaja: String?
        @NuloExplicito var motivoBaja: String?
        let frecuenciaAporte: String
        let deleted: Bool

        enum CodingKeys: String, CodingKey {
            case uid, nombre, telefono, email, rfc, direccion, deleted, activo
            case churchId          = "church_id"
            case estadoCivil       = "estado_civil"
            case fechaNacimiento   = "fecha_nacimiento"
            case fechaIngreso      = "fecha_ingreso"
            case fechaCongregacion = "fecha_congregacion"
            case estadoMembresia   = "estado_membresia"
            case fechaBaja         = "fecha_baja"
            case motivoBaja        = "motivo_baja"
            case frecuenciaAporte  = "frecuencia_aporte"
        }
    }

    private func subirAportante(_ op: OperacionPendiente) async throws {
        guard let fila = try await cola.read({ db in
            try AportanteFila.fetchOne(db, key: op.registroId)
        }) else { return }

        let cuerpo = AportanteEscritura(
            uid: fila.id, churchId: churchIdActivo, nombre: fila.nombre,
            telefono: fila.telefono, email: fila.correo, rfc: fila.idFiscal,
            direccion: fila.direccion, estadoCivil: fila.estadoCivil,
            fechaNacimiento: fila.nacimiento, fechaIngreso: fila.miembroDesde,
            fechaCongregacion: fila.congregaDesde, estadoMembresia: fila.estado,
            activo: fila.activo ? 1 : 0,
            // Nulos y no vacíos, que es lo que el web deja al restaurar.
            fechaBaja: fila.activo ? nil : fila.fechaBaja,
            motivoBaja: fila.activo ? nil : fila.motivoBaja,
            frecuenciaAporte: fila.frecuencia,
            // `fila.borrado` TAMBIÉN, no solo la operación. Ver `subirMiembro`,
            // que es la otra cara de esta misma fila de `members`.
            deleted: fila.borrado || op.operacion == OperacionPendiente.Operacion.eliminar.rawValue)

        switch OperacionPendiente.Operacion(rawValue: op.operacion) {
        case .crear:
            let tocadas: [FilaTocada] = try await supabase.from("members")
                .upsert(cuerpo, onConflict: "uid")
                .select("uid").execute().value
            try exigir(tocadas, tabla: "members", op)
        case .actualizar, .eliminar:
            let tocadas: [FilaTocada] = try await supabase.from("members").update(cuerpo)
                .eq("uid", value: fila.id).eq("church_id", value: churchIdActivo)
                .select("uid").execute().value
            try exigir(tocadas, tabla: "members", op)
        case .none:
            return
        }
    }

    // MARK: - La asistencia

    /// Lo que el aparato escribe en `servicios`. **`asistentes` y `ausentes`
    /// van vacías a propósito**: el web las marca como legado y las escribe
    /// así; el roster de verdad son las filas de `servicio_asistencia`.
    private struct CultoEscritura: Encodable {
        let uid, churchId, fecha, tipo: String
        @NuloExplicito var dirige: String?
        @NuloExplicito var predica: String?
        @NuloExplicito var tituloMensaje: String?
        @NuloExplicito var textoBiblico: String?
        @NuloExplicito var resumenMensaje: String?
        @NuloExplicito var participaciones: String?
        @NuloExplicito var temaEscuela: String?
        @NuloExplicito var maestroEscuela: String?
        let asistentes, ausentes, visitantes: String
        let ninos, jovenes, adultos: Int
        @NuloExplicito var eventos: String?
        let deleted: Bool

        enum CodingKeys: String, CodingKey {
            case uid, fecha, tipo, dirige, predica, participaciones, visitantes
            case ninos, jovenes, adultos, eventos, deleted, asistentes, ausentes
            case churchId       = "church_id"
            case tituloMensaje  = "titulo_mensaje"
            case textoBiblico   = "texto_biblico"
            case resumenMensaje = "resumen_mensaje"
            case temaEscuela    = "tema_escuela"
            case maestroEscuela = "maestro_escuela"
        }

        init(_ f: ServicioFila, churchId: String, deleted: Bool) {
            func o(_ s: String) -> String? { s.isEmpty ? nil : s }
            uid = f.id; self.churchId = churchId; fecha = f.fecha; tipo = f.tipo
            dirige = o(f.dirige); predica = o(f.predica)
            tituloMensaje = o(f.tituloMensaje); textoBiblico = o(f.textoBiblico)
            resumenMensaje = o(f.resumenMensaje); participaciones = f.participaciones
            temaEscuela = o(f.temaEscuela); maestroEscuela = o(f.maestroEscuela)
            asistentes = "[]"; ausentes = "[]"; visitantes = f.visitantes
            ninos = f.ninos; jovenes = f.jovenes; adultos = f.adultos
            eventos = o(f.eventos)
            self.deleted = deleted
        }
    }

    private func subirCulto(_ op: OperacionPendiente) async throws {
        guard let fila = try await cola.read({ db in
            try ServicioFila.fetchOne(db, key: op.registroId)
        }) else { return }
        let cuerpo = CultoEscritura(fila, churchId: churchIdActivo,
                                    deleted: fila.borrado || op.operacion == OperacionPendiente.Operacion.eliminar.rawValue)
        switch OperacionPendiente.Operacion(rawValue: op.operacion) {
        case .crear:
            let tocadas: [FilaTocada] = try await supabase.from("servicios")
                .upsert(cuerpo, onConflict: "uid")
                .select("uid").execute().value
            try exigir(tocadas, tabla: "servicios", op)
        case .actualizar, .eliminar:
            let tocadas: [FilaTocada] = try await supabase.from("servicios").update(cuerpo)
                .eq("uid", value: fila.id).eq("church_id", value: churchIdActivo)
                .select("uid").execute().value
            try exigir(tocadas, tabla: "servicios", op)
        case .none:
            return
        }
    }

    // MARK: - La agenda

    /// Lo que el aparato escribe en `agenda`. Los nombres son los del web
    /// (`sync-ag1-agenda-mensajes.sql`), que es quien manda en el esquema.
    ///
    /// `dia_completo` y `es_fecha_importante` son `int` allá, no booleanos:
    /// el web los guarda como 0/1 y mandarle `true` cambiaría el tipo de la
    /// columna a lo que decida Postgres. Se mandan como número.
    private struct EventoEscritura: Encodable {
        let uid, churchId: String
        let memberUid, nombre, tipo, tipoPersonalizado, fecha: String?
        let horaInicio, horaFin: String?
        let diaCompleto: Int
        let lugar, descripcion: String?
        let responsablePersona, responsableMinisterio, invitado, contacto: String?
        let estado, recurrencia, excepciones, recordatorios: String
        let esFechaImportante: Int
        let deleted: Bool

        enum CodingKeys: String, CodingKey {
            case uid, nombre, tipo, fecha, lugar, descripcion, invitado, contacto
            case estado, recurrencia, excepciones, recordatorios, deleted
            case churchId              = "church_id"
            case memberUid             = "member_uid"
            case tipoPersonalizado     = "tipo_personalizado"
            case horaInicio            = "hora_inicio"
            case horaFin               = "hora_fin"
            case diaCompleto           = "dia_completo"
            case responsablePersona    = "responsable_persona"
            case responsableMinisterio = "responsable_ministerio"
            case esFechaImportante     = "es_fecha_importante"
        }

        init(_ f: EventoAgendaFila, churchId: String, deleted: Bool) {
            func o(_ s: String) -> String? { s.isEmpty ? nil : s }
            uid = f.id; self.churchId = churchId
            memberUid = f.miembroId; nombre = o(f.nombre); tipo = o(f.tipo)
            tipoPersonalizado = o(f.tipoPersonalizado); fecha = o(f.fecha)
            horaInicio = f.horaInicio; horaFin = f.horaFin
            diaCompleto = f.diaCompleto ? 1 : 0
            lugar = o(f.lugar); descripcion = o(f.descripcion)
            responsablePersona = o(f.responsablePersona)
            responsableMinisterio = o(f.responsableMinisterio)
            invitado = o(f.invitado); contacto = o(f.contacto)
            estado = f.estado; recurrencia = f.recurrencia
            excepciones = f.excepciones; recordatorios = f.recordatorios
            esFechaImportante = f.esFechaImportante ? 1 : 0
            self.deleted = deleted
        }
    }

    private func subirEvento(_ op: OperacionPendiente) async throws {
        guard let fila = try await cola.read({ db in
            try EventoAgendaFila.fetchOne(db, key: op.registroId)
        }) else { return }
        let cuerpo = EventoEscritura(
            fila, churchId: churchIdActivo,
            deleted: fila.borrado || op.operacion == OperacionPendiente.Operacion.eliminar.rawValue)
        switch OperacionPendiente.Operacion(rawValue: op.operacion) {
        case .crear:
            let tocadas: [FilaTocada] = try await supabase.from("agenda")
                .upsert(cuerpo, onConflict: "uid")
                .select("uid").execute().value
            try exigir(tocadas, tabla: "agenda", op)
        case .actualizar, .eliminar:
            let tocadas: [FilaTocada] = try await supabase.from("agenda").update(cuerpo)
                .eq("uid", value: fila.id).eq("church_id", value: churchIdActivo)
                .select("uid").execute().value
            try exigir(tocadas, tabla: "agenda", op)
        case .none:
            return
        }
    }

    // MARK: - Las actas

    /// Lo que el aparato escribe en `actas`. `quorum` y `confidencial` son
    /// `int` allá, no booleanos, igual que en la agenda.
    private struct ActaEscritura: Encodable {
        let uid, churchId: String
        let folio: String?
        @NuloExplicito var tipo: String?
        @NuloExplicito var titulo: String?
        @NuloExplicito var fecha: String?
        @NuloExplicito var horaInicio: String?
        @NuloExplicito var horaCierre: String?
        @NuloExplicito var lugar: String?
        @NuloExplicito var preside: String?
        @NuloExplicito var secretario: String?
        @NuloExplicito var testigo: String?
        let presentes, ausentes, invitados: String
        let quorum: Int
        @NuloExplicito var agenda: String?
        @NuloExplicito var resumen: String?
        let mociones, acuerdos, estado: String
        let confidencial: Int
        @NuloExplicito var fechaAprobacion: String?
        let firmas: String
        let deleted: Bool

        enum CodingKeys: String, CodingKey {
            case uid, folio, tipo, titulo, fecha, lugar, preside, secretario, testigo
            case presentes, ausentes, invitados, quorum, agenda, resumen
            case mociones, acuerdos, estado, confidencial, firmas, deleted
            case churchId         = "church_id"
            case horaInicio       = "hora_inicio"
            case horaCierre       = "hora_cierre"
            case fechaAprobacion  = "fecha_aprobacion"
        }

        init(_ f: ActaFila, churchId: String, deleted: Bool) {
            func o(_ s: String) -> String? { s.isEmpty ? nil : s }
            uid = f.id; self.churchId = churchId
            folio = o(f.folio); tipo = o(f.tipo); titulo = o(f.titulo); fecha = o(f.fecha)
            horaInicio = f.horaInicio; horaCierre = f.horaCierre
            lugar = o(f.lugar); preside = o(f.preside)
            secretario = o(f.secretario); testigo = o(f.testigo)
            presentes = f.presentes; ausentes = f.ausentes; invitados = f.invitados
            quorum = f.quorum ? 1 : 0
            agenda = o(f.agenda); resumen = o(f.resumen)
            mociones = f.mociones; acuerdos = f.acuerdos
            // De los siete de aquí a los cinco de allá. `firmada` sube como
            // `aprobada` y `cerrada` como `archivada`: el matiz de la firma
            // vive en la columna `firmas`, que es donde el web lo busca.
            estado = (EstadoActa(rawValue: f.estado) ?? .borrador).clave
            confidencial = f.confidencial ? 1 : 0
            fechaAprobacion = f.fechaAprobacion
            firmas = f.firmas
            self.deleted = deleted
        }
    }

    private func subirActa(_ op: OperacionPendiente) async throws {
        guard var fila = try await cola.read({ db in
            try ActaFila.fetchOne(db, key: op.registroId)
        }) else { return }
        // Tres dígitos, que es como numera las actas el web (`ACTA-2026-001`).
        if fila.folioProvisional, !fila.borrado {
            let anio = Int(fila.fecha.prefix(4)) ?? Calendar.current.component(.year, from: Date())
            if let folio = try await canjearFolio(tabla: "acta", serie: "acta", prefijo: "ACTA",
                                                  id: fila.id, anio: anio, digitos: 3) {
                fila.folio = folio
                fila.folioProvisional = false
            }
        }
        let cuerpo = ActaEscritura(
            fila, churchId: churchIdActivo,
            deleted: fila.borrado || op.operacion == OperacionPendiente.Operacion.eliminar.rawValue)
        switch OperacionPendiente.Operacion(rawValue: op.operacion) {
        case .crear:
            let tocadas: [FilaTocada] = try await supabase.from("actas")
                .upsert(cuerpo, onConflict: "uid")
                .select("uid").execute().value
            try exigir(tocadas, tabla: "actas", op)
        case .actualizar, .eliminar:
            let tocadas: [FilaTocada] = try await supabase.from("actas").update(cuerpo)
                .eq("uid", value: fila.id).eq("church_id", value: churchIdActivo)
                .select("uid").execute().value
            try exigir(tocadas, tabla: "actas", op)
        case .none:
            return
        }
    }

    private func bajarActas() async throws {
        struct FilaRemota: Decodable {
            let uid: String
            let folio, tipo, titulo, fecha: String?
            let horaInicio, horaCierre, lugar, preside, secretario, testigo: String?
            let presentes, ausentes, invitados: String?
            let quorum: Int?
            let agenda, resumen, mociones, acuerdos, estado: String?
            let confidencial: Int?
            let fechaAprobacion, firmas, updatedAt: String?
            let deleted: Bool?
            enum CodingKeys: String, CodingKey {
                case uid, folio, tipo, titulo, fecha, lugar, preside, secretario, testigo
                case presentes, ausentes, invitados, quorum, agenda, resumen
                case mociones, acuerdos, estado, confidencial, firmas, deleted
                case horaInicio      = "hora_inicio"
                case horaCierre      = "hora_cierre"
                case fechaAprobacion = "fecha_aprobacion"
                case updatedAt       = "updated_at"
            }
        }
        let cursor = try await cola.read { db in
            try String.fetchOne(db, sql: "select cursor from syncEstado where entidad = 'acta'")
        }
        var consulta = supabase.from("actas").select().eq("church_id", value: churchIdActivo)
        if let cursor { consulta = consulta.gt("updated_at", value: cursor) }
        let filas: [FilaRemota] = try await consulta
            .order("updated_at", ascending: true).limit(500).execute().value
        guard !filas.isEmpty else { return }

        try await cola.write { db in
            var avance = AvanceCursor()
            for r in filas {
                let pendiente = try OperacionPendiente
                    .filter(Column("entidad") == "acta" && Column("registroId") == r.uid)
                    .fetchCount(db) > 0
                if pendiente { avance.saltada(); continue }
                avance.aplicada(r.updatedAt)
                try ActaFila(
                    id: r.uid, folio: r.folio ?? "", tipo: r.tipo ?? "otra",
                    titulo: r.titulo ?? "", fecha: r.fecha ?? "",
                    horaInicio: r.horaInicio, horaCierre: r.horaCierre,
                    lugar: r.lugar ?? "", preside: r.preside ?? "",
                    secretario: r.secretario ?? "", testigo: r.testigo ?? "",
                    presentes: r.presentes ?? "[]", ausentes: r.ausentes ?? "[]",
                    invitados: r.invitados ?? "[]", quorum: (r.quorum ?? 0) != 0,
                    agenda: r.agenda ?? "", resumen: r.resumen ?? "",
                    mociones: r.mociones ?? "[]", acuerdos: r.acuerdos ?? "[]",
                    // Y de vuelta a un caso de iOS. Lo que viene del web no
                    // distingue firmada de aprobada porque allá no existe.
                    estado: EstadoActa(clave: r.estado ?? "borrador").rawValue,
                    confidencial: (r.confidencial ?? 0) != 0,
                    fechaAprobacion: r.fechaAprobacion,
                    firmas: r.firmas ?? "[]",
                    actualizadoEn: r.updatedAt,
                    borrado: r.deleted ?? false).save(db)
            }
            if let ultimo = avance.cursor {
                try db.execute(sql: """
                    insert into syncEstado (entidad, cursor) values ('acta', ?)
                    on conflict(entidad) do update set cursor = excluded.cursor
                    """, arguments: [ultimo])
            }
        }
    }

    // MARK: - Las cartas

    private struct CartaEscritura: Encodable {
        let uid, churchId: String
        let memberUid, folio, tipo, fechaEmision, lugarEmision: String?
        let destinatarioTipo, destinatarioNombre, destinatarioDireccion: String?
        let asunto, saludo, despedida, observaciones: String?
        let cuerpoHtml, firmas, estado, historialEstados: String
        let entregadaA, fechaEntrega: String?
        let deleted: Bool

        enum CodingKeys: String, CodingKey {
            case uid, folio, tipo, asunto, saludo, despedida, firmas
            case observaciones, estado, deleted
            case churchId              = "church_id"
            case memberUid             = "member_uid"
            case fechaEmision          = "fecha_emision"
            case lugarEmision          = "lugar_emision"
            case destinatarioTipo      = "destinatario_tipo"
            case destinatarioNombre    = "destinatario_nombre"
            case destinatarioDireccion = "destinatario_direccion"
            case cuerpoHtml            = "cuerpo_html"
            case historialEstados      = "historial_estados"
            case entregadaA            = "entregada_a"
            case fechaEntrega          = "fecha_entrega"
        }

        init(_ f: CartaFila, churchId: String, deleted: Bool) {
            func o(_ s: String) -> String? { s.isEmpty ? nil : s }
            uid = f.id; self.churchId = churchId; memberUid = f.miembroId
            folio = o(f.folio); tipo = o(f.tipo)
            fechaEmision = o(f.fechaEmision); lugarEmision = o(f.lugarEmision)
            destinatarioTipo = o(f.destinatarioTipo)
            destinatarioNombre = o(f.destinatarioNombre)
            destinatarioDireccion = o(f.destinatarioDireccion)
            asunto = o(f.asunto); saludo = o(f.saludo)
            despedida = o(f.despedida); observaciones = o(f.observaciones)
            cuerpoHtml = f.cuerpoHtml; firmas = f.firmas
            estado = f.estado; historialEstados = f.historialEstados
            entregadaA = o(f.entregadaA); fechaEntrega = f.fechaEntrega
            self.deleted = deleted
        }
    }

    // MARK: - El folio de un documento

    /// **Pide el folio bueno al contador del servidor y lo guarda.**
    ///
    /// Cartas y actas lo calculaban en el cliente —`max + 1` de lo que tuviera
    /// delante— y así nacieron las cuatro actas con el folio ACTA-2026-001 que
    /// hay en la base de la iglesia: dos aparatos sin sincronizar calculan el
    /// mismo número. El RPC lo entrega y lo reserva en un solo statement, que
    /// es lo que hace imposible repetirlo.
    ///
    /// Solo se pide UNA vez, al subir por primera vez: mientras el documento
    /// lleve folio provisional. Un folio ya emitido no se vuelve a pedir aunque
    /// el documento se edite diez veces.
    ///
    /// Devuelve el folio definitivo, o `nil` si no había que canjearlo.
    private func canjearFolio(tabla: String, serie: String, prefijo: String,
                              id: String, anio: Int, digitos: Int) async throws -> String? {
        struct Params: Encodable {
            let churchId: String, serie: String, anio: Int
            enum CodingKeys: String, CodingKey {
                case churchId = "p_church_id"
                case serie    = "p_serie"
                case anio     = "p_anio"
            }
        }
        let seq: Int = try await supabase
            .rpc("siguiente_folio_anual",
                 params: Params(churchId: churchIdActivo, serie: serie, anio: anio))
            .execute()
            .value
        let folio = "\(prefijo)-\(anio)-\(String(format: "%0\(digitos)d", seq))"
        // Se guarda ANTES de subir: si la subida falla después, el documento ya
        // tiene su número reservado y no pide otro en el reintento. Gastar un
        // folio es barato; repetirlo, no.
        _ = try await cola.write { db in
            try db.execute(sql: "update \(tabla) set folio = ?, folioProvisional = 0 where id = ?",
                           arguments: [folio, id])
        }
        return folio
    }

    private func subirCarta(_ op: OperacionPendiente) async throws {
        guard var fila = try await cola.read({ db in
            try CartaFila.fetchOne(db, key: op.registroId)
        }) else { return }
        if fila.folioProvisional, !fila.borrado {
            let anio = Int(fila.fechaEmision.prefix(4)) ?? Calendar.current.component(.year, from: Date())
            if let folio = try await canjearFolio(tabla: "carta", serie: "carta", prefijo: "CAR",
                                                  id: fila.id, anio: anio, digitos: 4) {
                fila.folio = folio
                fila.folioProvisional = false
            }
        }
        let cuerpo = CartaEscritura(
            fila, churchId: churchIdActivo,
            deleted: fila.borrado || op.operacion == OperacionPendiente.Operacion.eliminar.rawValue)
        switch OperacionPendiente.Operacion(rawValue: op.operacion) {
        case .crear:
            let tocadas: [FilaTocada] = try await supabase.from("cartas")
                .upsert(cuerpo, onConflict: "uid")
                .select("uid").execute().value
            try exigir(tocadas, tabla: "cartas", op)
        case .actualizar, .eliminar:
            let tocadas: [FilaTocada] = try await supabase.from("cartas").update(cuerpo)
                .eq("uid", value: fila.id).eq("church_id", value: churchIdActivo)
                .select("uid").execute().value
            try exigir(tocadas, tabla: "cartas", op)
        case .none:
            return
        }
    }

    private func bajarCartas() async throws {
        struct FilaRemota: Decodable {
            let uid: String
            let memberUid, folio, tipo, fechaEmision, lugarEmision: String?
            let destinatarioTipo, destinatarioNombre, destinatarioDireccion: String?
            let asunto, saludo, cuerpoHtml, despedida, firmas: String?
            let observaciones, estado, historialEstados: String?
            let entregadaA, fechaEntrega, updatedAt: String?
            let deleted: Bool?
            enum CodingKeys: String, CodingKey {
                case uid, folio, tipo, asunto, saludo, despedida, firmas
                case observaciones, estado, deleted
                case memberUid             = "member_uid"
                case fechaEmision          = "fecha_emision"
                case lugarEmision          = "lugar_emision"
                case destinatarioTipo      = "destinatario_tipo"
                case destinatarioNombre    = "destinatario_nombre"
                case destinatarioDireccion = "destinatario_direccion"
                case cuerpoHtml            = "cuerpo_html"
                case historialEstados      = "historial_estados"
                case entregadaA            = "entregada_a"
                case fechaEntrega          = "fecha_entrega"
                case updatedAt             = "updated_at"
            }
        }
        let cursor = try await cola.read { db in
            try String.fetchOne(db, sql: "select cursor from syncEstado where entidad = 'carta'")
        }
        var consulta = supabase.from("cartas").select().eq("church_id", value: churchIdActivo)
        if let cursor { consulta = consulta.gt("updated_at", value: cursor) }
        let filas: [FilaRemota] = try await consulta
            .order("updated_at", ascending: true).limit(500).execute().value
        guard !filas.isEmpty else { return }

        try await cola.write { db in
            var avance = AvanceCursor()
            for r in filas {
                let pendiente = try OperacionPendiente
                    .filter(Column("entidad") == "carta" && Column("registroId") == r.uid)
                    .fetchCount(db) > 0
                if pendiente { avance.saltada(); continue }
                avance.aplicada(r.updatedAt)
                try CartaFila(
                    id: r.uid, folio: r.folio ?? "", tipo: r.tipo ?? "personalizada",
                    fechaEmision: r.fechaEmision ?? "", lugarEmision: r.lugarEmision ?? "",
                    miembroId: r.memberUid,
                    destinatarioTipo: r.destinatarioTipo ?? "",
                    destinatarioNombre: r.destinatarioNombre ?? "",
                    destinatarioDireccion: r.destinatarioDireccion ?? "",
                    asunto: r.asunto ?? "", saludo: r.saludo ?? "",
                    cuerpoHtml: r.cuerpoHtml ?? "", despedida: r.despedida ?? "",
                    firmas: r.firmas ?? "[]", observaciones: r.observaciones ?? "",
                    estado: r.estado ?? "borrador",
                    historialEstados: r.historialEstados ?? "[]",
                    entregadaA: r.entregadaA ?? "", fechaEntrega: r.fechaEntrega,
                    actualizadoEn: r.updatedAt,
                    borrado: r.deleted ?? false).save(db)
            }
            if let ultimo = avance.cursor {
                try db.execute(sql: """
                    insert into syncEstado (entidad, cursor) values ('carta', ?)
                    on conflict(entidad) do update set cursor = excluded.cursor
                    """, arguments: [ultimo])
            }
        }
    }

    // MARK: - El registro

    /// **El registro no se edita ni se borra: solo se añade.** Es una
    /// bitácora, y por eso solo hay `insert`. Las funciones que registran
    /// tampoco pueden fallar por culpa del apunte —"la operación es lo
    /// importante y el apunte es su sombra", como lo dice el web—, pero eso lo
    /// resuelve la cola: un apunte que no sube se reintenta y no bloquea nada.
    private struct ApunteEscritura: Encodable {
        let uid, churchId, tipo, area, datos: String
        let cuerpo, quien, creadoEn: String?
        let deleted: Bool

        enum CodingKeys: String, CodingKey {
            case uid, tipo, area, datos, cuerpo, quien, deleted
            case churchId = "church_id"
            case creadoEn = "creado_en"
        }

        init(_ f: ApunteFila, churchId: String, deleted: Bool) {
            func o(_ s: String) -> String? { s.isEmpty ? nil : s }
            uid = f.id; self.churchId = churchId
            tipo = f.tipo; area = f.area; datos = f.datos
            cuerpo = o(f.cuerpo); quien = o(f.quien); creadoEn = o(f.creadoEn)
            self.deleted = deleted
        }
    }

    private func subirApunte(_ op: OperacionPendiente) async throws {
        guard let fila = try await cola.read({ db in
            try ApunteFila.fetchOne(db, key: op.registroId)
        }) else { return }
        let cuerpo = ApunteEscritura(fila, churchId: churchIdActivo, deleted: fila.borrado)
        switch OperacionPendiente.Operacion(rawValue: op.operacion) {
        case .crear:
            let tocadas: [FilaTocada] = try await supabase.from("registro")
                .upsert(cuerpo, onConflict: "uid")
                .select("uid").execute().value
            try exigir(tocadas, tabla: "registro", op)
        case .actualizar, .eliminar:
            let tocadas: [FilaTocada] = try await supabase.from("registro").update(cuerpo)
                .eq("uid", value: fila.id).eq("church_id", value: churchIdActivo)
                .select("uid").execute().value
            try exigir(tocadas, tabla: "registro", op)
        case .none:
            return
        }
    }

    /// **Las plantillas solo BAJAN.** El iPhone no las crea ni las edita —se
    /// hacen en el web—, así que no hay `subirPlantilla` ni entidad en la cola
    /// de salida: código de subida que nadie puede ejecutar es código que
    /// nadie prueba.
    private func bajarPlantillas() async throws {
        struct FilaRemota: Decodable {
            let uid: String
            let nombre, tipo, asunto, saludo, cuerpoHtml, despedida: String?
            let activa, predeterminada: Int?
            let updatedAt: String?
            let deleted: Bool?
            enum CodingKeys: String, CodingKey {
                case uid, nombre, tipo, asunto, saludo, despedida, activa, deleted
                case cuerpoHtml     = "cuerpo_html"
                case predeterminada = "predeterminada"
                case updatedAt      = "updated_at"
            }
        }
        let cursor = try await cola.read { db in
            try String.fetchOne(db, sql: "select cursor from syncEstado where entidad = 'plantilla'")
        }
        var consulta = supabase.from("plantillas").select().eq("church_id", value: churchIdActivo)
        if let cursor { consulta = consulta.gt("updated_at", value: cursor) }
        let filas: [FilaRemota] = try await consulta
            .order("updated_at", ascending: true).limit(500).execute().value
        guard !filas.isEmpty else { return }

        try await cola.write { db in
            var avance = AvanceCursor()
            for r in filas {
                // Solo BAJAN: no hay operación pendiente que las pueda
                // dejar sin aplicar, así que ninguna fila es un hueco.
                avance.aplicada(r.updatedAt)
                try PlantillaFila(
                    id: r.uid, nombre: r.nombre ?? "", tipo: r.tipo ?? "personalizada",
                    asunto: r.asunto ?? "", saludo: r.saludo ?? "",
                    cuerpoHtml: r.cuerpoHtml ?? "", despedida: r.despedida ?? "",
                    activa: (r.activa ?? 1) != 0,
                    predeterminada: (r.predeterminada ?? 0) != 0,
                    actualizadoEn: r.updatedAt,
                    borrado: r.deleted ?? false).save(db)
            }
            if let ultimo = avance.cursor {
                try db.execute(sql: """
                    insert into syncEstado (entidad, cursor) values ('plantilla', ?)
                    on conflict(entidad) do update set cursor = excluded.cursor
                    """, arguments: [ultimo])
            }
        }
    }

    /// **El historial de los movimientos solo BAJA**, como las plantillas:
    /// lo escribe un disparador de `transactions` en el servidor
    /// (`20261026_el_historial_de_cada_movimiento`), así que ninguna app lo
    /// sube ni lo puede falsear. Las líneas no cambian nunca: el cursor es el
    /// momento en que se apuntaron.
    ///
    /// Baja en páginas hasta vaciar: la primera vez puede haber más de 500.
    /// **Si la tabla todavía no existe** —una app nueva contra un servidor sin
    /// la migración— se salta sin error: el historial es un extra de la
    /// ficha, y un aviso de «no se pudo sincronizar» por él sería mentira
    /// para todo lo demás.
    private func bajarHistorialMovimientos() async throws {
        struct FilaRemota: Decodable {
            let uid: String
            let txUid: String
            let accion: String
            let cambios: [String: [ValorDeCambio]]?
            let quien: String?
            let updatedAt: String
            enum CodingKeys: String, CodingKey {
                case uid, accion, cambios, quien
                case txUid     = "tx_uid"
                case updatedAt = "updated_at"
            }
        }
        while true {
            let cursor = try await cola.read { db in
                try String.fetchOne(db, sql: "select cursor from syncEstado where entidad = 'movimientoHistorial'")
            }
            var consulta = supabase.from("transaction_historial").select().eq("church_id", value: churchIdActivo)
            if let cursor { consulta = consulta.gt("updated_at", value: cursor) }
            let filas: [FilaRemota]
            do {
                filas = try await consulta.order("updated_at", ascending: true).limit(500).execute().value
            } catch let e as PostgrestError where e.code == "PGRST205" || e.code == "42P01" {
                return
            }
            guard let ultimo = filas.last?.updatedAt else { return }

            try await cola.write { db in
                for r in filas {
                    let cambios = (r.cambios ?? [:]).mapValues { $0.map(\.texto) }
                    let json = (try? JSONEncoder().encode(cambios)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
                    try MovimientoHistorialFila(id: r.uid, movimientoId: r.txUid, accion: r.accion,
                                                cambios: json, quien: r.quien, cuando: r.updatedAt).save(db)
                }
                try db.execute(sql: """
                    insert into syncEstado (entidad, cursor) values ('movimientoHistorial', ?)
                    on conflict(entidad) do update set cursor = excluded.cursor
                    """, arguments: [ultimo])
            }
            if filas.count < 500 { return }
        }
    }

    /// Un valor de `cambios`: texto, número (el importe en céntimos) o nulo.
    /// Se guarda todo como texto; quien lo enseña sabe qué es cada campo.
    private struct ValorDeCambio: Decodable {
        let texto: String?
        init(from decoder: Decoder) throws {
            let c = try decoder.singleValueContainer()
            if c.decodeNil() { texto = nil }
            else if let s = try? c.decode(String.self) { texto = s }
            else if let n = try? c.decode(Double.self) { texto = String(Int(n.rounded())) }
            else if let b = try? c.decode(Bool.self) { texto = b ? "true" : "false" }
            else { texto = nil }
        }
    }

    /// Los traslados de salida. **Solo bajan**, como las plantillas: el
    /// expediente se lleva en el escritorio. Aquí sirven para una sola cosa —
    /// saber de quién hay un traslado abierto— y esa cosa no se decide en el
    /// teléfono.
    private func bajarTraslados() async throws {
        struct FilaRemota: Decodable {
            let uid: String
            let memberUid, folio, fechaSolicitud, iglesiaDestino, estado: String?
            let updatedAt: String?
            let deleted: Bool?
            enum CodingKeys: String, CodingKey {
                case uid, folio, estado, deleted
                case memberUid       = "member_uid"
                case fechaSolicitud  = "fecha_solicitud"
                case iglesiaDestino  = "iglesia_destino"
                case updatedAt       = "updated_at"
            }
        }
        let cursor = try await cola.read { db in
            try String.fetchOne(db, sql: "select cursor from syncEstado where entidad = 'trasladoSalida'")
        }
        var consulta = supabase.from("traslados_salida").select().eq("church_id", value: churchIdActivo)
        if let cursor { consulta = consulta.gt("updated_at", value: cursor) }
        let filas: [FilaRemota] = try await consulta
            .order("updated_at", ascending: true).limit(500).execute().value
        guard !filas.isEmpty else { return }

        try await cola.write { db in
            var avance = AvanceCursor()
            for r in filas {
                // Solo BAJAN: no hay operación pendiente que las pueda
                // dejar sin aplicar, así que ninguna fila es un hueco.
                avance.aplicada(r.updatedAt)
                try TrasladoSalidaFila(
                    id: r.uid, miembroId: r.memberUid, folio: r.folio ?? "",
                    fechaSolicitud: r.fechaSolicitud ?? "",
                    iglesiaDestino: r.iglesiaDestino ?? "",
                    estado: r.estado ?? "borrador",
                    actualizadoEn: r.updatedAt,
                    borrado: r.deleted ?? false).save(db)
            }
            if let ultimo = avance.cursor {
                try db.execute(sql: """
                    insert into syncEstado (entidad, cursor) values ('trasladoSalida', ?)
                    on conflict(entidad) do update set cursor = excluded.cursor
                    """, arguments: [ultimo])
            }
        }
    }

    private func bajarRegistro() async throws {
        struct FilaRemota: Decodable {
            let uid: String
            let tipo, area, datos, cuerpo, quien, creadoEn, updatedAt: String?
            let deleted: Bool?
            enum CodingKeys: String, CodingKey {
                case uid, tipo, area, datos, cuerpo, quien, deleted
                case creadoEn  = "creado_en"
                case updatedAt = "updated_at"
            }
        }
        let cursor = try await cola.read { db in
            try String.fetchOne(db, sql: "select cursor from syncEstado where entidad = 'apunte'")
        }
        var consulta = supabase.from("registro").select().eq("church_id", value: churchIdActivo)
        if let cursor { consulta = consulta.gt("updated_at", value: cursor) }
        let filas: [FilaRemota] = try await consulta
            .order("updated_at", ascending: true).limit(500).execute().value
        guard !filas.isEmpty else { return }

        try await cola.write { db in
            var avance = AvanceCursor()
            for r in filas {
                let pendiente = try OperacionPendiente
                    .filter(Column("entidad") == "apunte" && Column("registroId") == r.uid)
                    .fetchCount(db) > 0
                if pendiente { avance.saltada(); continue }
                avance.aplicada(r.updatedAt)
                try ApunteFila(
                    id: r.uid, tipo: r.tipo ?? "nota", area: r.area ?? "general",
                    datos: r.datos ?? "{}", cuerpo: r.cuerpo ?? "",
                    quien: r.quien ?? "",
                    // Si el apunte llegara sin instante quedaría fuera de todo
                    // orden; el `updated_at` de Postgres es lo más cercano.
                    creadoEn: r.creadoEn ?? r.updatedAt ?? "",
                    actualizadoEn: r.updatedAt,
                    borrado: r.deleted ?? false).save(db)
            }
            if let ultimo = avance.cursor {
                try db.execute(sql: """
                    insert into syncEstado (entidad, cursor) values ('apunte', ?)
                    on conflict(entidad) do update set cursor = excluded.cursor
                    """, arguments: [ultimo])
            }
        }
    }

    private struct AsistenciaEscritura: Encodable {
        let uid, churchId, servicioUid, memberUid: String
        let presente: Int
        let razon, razonOtra: String?
        let seguimiento: Int
        let nombreSnapshot: String
        let deleted: Bool

        enum CodingKeys: String, CodingKey {
            case uid, presente, razon, seguimiento, deleted
            case churchId       = "church_id"
            case servicioUid    = "servicio_uid"
            case memberUid      = "member_uid"
            case razonOtra      = "razon_otra"
            case nombreSnapshot = "nombre_snapshot"
        }

        init(_ f: AsistenciaFila, churchId: String, deleted: Bool) {
            func o(_ s: String) -> String? { s.isEmpty ? nil : s }
            uid = f.id; self.churchId = churchId
            servicioUid = f.servicioId; memberUid = f.miembroId
            presente = f.presente ? 1 : 0
            razon = o(f.razon); razonOtra = o(f.razonOtra)
            seguimiento = f.seguimiento ? 1 : 0
            nombreSnapshot = f.nombreSnapshot
            self.deleted = deleted
        }
    }

    private func subirAsistencia(_ op: OperacionPendiente) async throws {
        guard let fila = try await cola.read({ db in
            try AsistenciaFila.fetchOne(db, key: op.registroId)
        }) else { return }
        let cuerpo = AsistenciaEscritura(fila, churchId: churchIdActivo,
                                         deleted: fila.borrado || op.operacion == OperacionPendiente.Operacion.eliminar.rawValue)
        switch OperacionPendiente.Operacion(rawValue: op.operacion) {
        case .crear:
            let tocadas: [FilaTocada] = try await supabase.from("servicio_asistencia")
                .upsert(cuerpo, onConflict: "uid")
                .select("uid").execute().value
            try exigir(tocadas, tabla: "servicio_asistencia", op)
        case .actualizar, .eliminar:
            let tocadas: [FilaTocada] = try await supabase.from("servicio_asistencia").update(cuerpo)
                .eq("uid", value: fila.id).eq("church_id", value: churchIdActivo)
                .select("uid").execute().value
            try exigir(tocadas, tabla: "servicio_asistencia", op)
        case .none:
            return
        }
    }

    private struct PuestoEscritura: Encodable {
        let uid, churchId, servicioUid, puesto, nombre: String
        @NuloExplicito var memberUid: String?
        let deleted: Bool
        enum CodingKeys: String, CodingKey {
            case uid, puesto, nombre, deleted
            case churchId    = "church_id"
            case servicioUid = "servicio_uid"
            case memberUid   = "member_uid"
        }
    }

    private func subirPuesto(_ op: OperacionPendiente) async throws {
        guard let f = try await cola.read({ db in
            try ServicioPuestoFila.fetchOne(db, key: op.registroId)
        }) else { return }
        let cuerpo = PuestoEscritura(
            uid: f.id, churchId: churchIdActivo, servicioUid: f.servicioId,
            puesto: f.puesto, nombre: f.nombre, memberUid: f.miembroId,
            deleted: f.borrado || op.operacion == OperacionPendiente.Operacion.eliminar.rawValue)
        switch OperacionPendiente.Operacion(rawValue: op.operacion) {
        case .crear:
            let tocadas: [FilaTocada] = try await supabase.from("servicio_puestos")
                .upsert(cuerpo, onConflict: "uid")
                .select("uid").execute().value
            try exigir(tocadas, tabla: "servicio_puestos", op)
        case .actualizar, .eliminar:
            let tocadas: [FilaTocada] = try await supabase.from("servicio_puestos").update(cuerpo)
                .eq("uid", value: f.id).eq("church_id", value: churchIdActivo)
                .select("uid").execute().value
            try exigir(tocadas, tabla: "servicio_puestos", op)
        case .none: return
        }
    }

    private struct OrdenEscritura: Encodable {
        let uid, churchId, servicioUid, hora, titulo, encargado: String
        let posicion: Int
        let deleted: Bool
        enum CodingKeys: String, CodingKey {
            case uid, posicion, hora, titulo, encargado, deleted
            case churchId    = "church_id"
            case servicioUid = "servicio_uid"
        }
    }

    private func subirOrden(_ op: OperacionPendiente) async throws {
        guard let f = try await cola.read({ db in
            try ServicioOrdenFila.fetchOne(db, key: op.registroId)
        }) else { return }
        let cuerpo = OrdenEscritura(
            uid: f.id, churchId: churchIdActivo, servicioUid: f.servicioId,
            hora: f.hora, titulo: f.titulo, encargado: f.encargado, posicion: f.posicion,
            deleted: f.borrado || op.operacion == OperacionPendiente.Operacion.eliminar.rawValue)
        switch OperacionPendiente.Operacion(rawValue: op.operacion) {
        case .crear:
            let tocadas: [FilaTocada] = try await supabase.from("servicio_orden")
                .upsert(cuerpo, onConflict: "uid")
                .select("uid").execute().value
            try exigir(tocadas, tabla: "servicio_orden", op)
        case .actualizar, .eliminar:
            let tocadas: [FilaTocada] = try await supabase.from("servicio_orden").update(cuerpo)
                .eq("uid", value: f.id).eq("church_id", value: churchIdActivo)
                .select("uid").execute().value
            try exigir(tocadas, tabla: "servicio_orden", op)
        case .none: return
        }
    }

    private func bajarPuestos() async throws {
        struct FilaRemota: Decodable {
            let uid: String
            let servicioUid, puesto, nombre, memberUid: String?
            let updatedAt: String?
            let deleted: Bool?
            enum CodingKeys: String, CodingKey {
                case uid, puesto, nombre, deleted
                case servicioUid = "servicio_uid"
                case memberUid   = "member_uid"
                case updatedAt   = "updated_at"
            }
        }
        let cursor = try await cola.read { db in
            try String.fetchOne(db, sql: "select cursor from syncEstado where entidad = 'puesto'")
        }
        var consulta = supabase.from("servicio_puestos").select().eq("church_id", value: churchIdActivo)
        if let cursor { consulta = consulta.gt("updated_at", value: cursor) }
        let filas: [FilaRemota] = try await consulta
            .order("updated_at", ascending: true).limit(1000).execute().value
        guard !filas.isEmpty else { return }
        try await cola.write { db in
            var avance = AvanceCursor()
            for r in filas {
                guard let s = r.servicioUid, !s.isEmpty else { continue }
                let pendiente = try OperacionPendiente
                    .filter(Column("entidad") == "puesto" && Column("registroId") == r.uid)
                    .fetchCount(db) > 0
                if pendiente { avance.saltada(); continue }
                avance.aplicada(r.updatedAt)
                try ServicioPuestoFila(id: r.uid, servicioId: s, puesto: r.puesto ?? "",
                                       nombre: r.nombre ?? "", miembroId: r.memberUid,
                                       actualizadoEn: r.updatedAt,
                                       borrado: r.deleted ?? false).save(db)
            }
            if let ultimo = avance.cursor {
                try db.execute(sql: """
                    insert into syncEstado (entidad, cursor) values ('puesto', ?)
                    on conflict(entidad) do update set cursor = excluded.cursor
                    """, arguments: [ultimo])
            }
        }
    }

    private func bajarOrden() async throws {
        struct FilaRemota: Decodable {
            let uid: String
            let servicioUid, hora, titulo, encargado: String?
            let posicion: Int?
            let updatedAt: String?
            let deleted: Bool?
            enum CodingKeys: String, CodingKey {
                case uid, posicion, hora, titulo, encargado, deleted
                case servicioUid = "servicio_uid"
                case updatedAt   = "updated_at"
            }
        }
        let cursor = try await cola.read { db in
            try String.fetchOne(db, sql: "select cursor from syncEstado where entidad = 'orden'")
        }
        var consulta = supabase.from("servicio_orden").select().eq("church_id", value: churchIdActivo)
        if let cursor { consulta = consulta.gt("updated_at", value: cursor) }
        let filas: [FilaRemota] = try await consulta
            .order("updated_at", ascending: true).limit(1000).execute().value
        guard !filas.isEmpty else { return }
        try await cola.write { db in
            var avance = AvanceCursor()
            for r in filas {
                guard let s = r.servicioUid, !s.isEmpty else { continue }
                let pendiente = try OperacionPendiente
                    .filter(Column("entidad") == "orden" && Column("registroId") == r.uid)
                    .fetchCount(db) > 0
                if pendiente { avance.saltada(); continue }
                avance.aplicada(r.updatedAt)
                try ServicioOrdenFila(id: r.uid, servicioId: s, posicion: r.posicion ?? 0,
                                      hora: r.hora ?? "", titulo: r.titulo ?? "",
                                      encargado: r.encargado ?? "", actualizadoEn: r.updatedAt,
                                      borrado: r.deleted ?? false).save(db)
            }
            if let ultimo = avance.cursor {
                try db.execute(sql: """
                    insert into syncEstado (entidad, cursor) values ('orden', ?)
                    on conflict(entidad) do update set cursor = excluded.cursor
                    """, arguments: [ultimo])
            }
        }
    }

    private func bajarCultos() async throws {
        struct FilaRemota: Decodable {
            let uid: String
            let fecha, tipo, dirige, predica: String?
            let tituloMensaje, textoBiblico, resumenMensaje: String?
            let participaciones, temaEscuela, maestroEscuela, visitantes, eventos: String?
            let ninos, jovenes, adultos: Int?
            let updatedAt: String?
            let deleted: Bool?
            enum CodingKeys: String, CodingKey {
                case uid, fecha, tipo, dirige, predica, participaciones, visitantes
                case ninos, jovenes, adultos, eventos, deleted
                case tituloMensaje  = "titulo_mensaje"
                case textoBiblico   = "texto_biblico"
                case resumenMensaje = "resumen_mensaje"
                case temaEscuela    = "tema_escuela"
                case maestroEscuela = "maestro_escuela"
                case updatedAt      = "updated_at"
            }
        }
        let cursor = try await cola.read { db in
            try String.fetchOne(db, sql: "select cursor from syncEstado where entidad = 'culto'")
        }
        var consulta = supabase.from("servicios").select().eq("church_id", value: churchIdActivo)
        if let cursor { consulta = consulta.gt("updated_at", value: cursor) }
        let filas: [FilaRemota] = try await consulta
            .order("updated_at", ascending: true).limit(500).execute().value
        guard !filas.isEmpty else { return }

        try await cola.write { db in
            var avance = AvanceCursor()
            for r in filas {
                let pendiente = try OperacionPendiente
                    .filter(Column("entidad") == "culto" && Column("registroId") == r.uid)
                    .fetchCount(db) > 0
                if pendiente { avance.saltada(); continue }
                avance.aplicada(r.updatedAt)
                try ServicioFila(id: r.uid, fecha: r.fecha ?? "", tipo: r.tipo ?? "dominical",
                                 dirige: r.dirige ?? "", predica: r.predica ?? "",
                                 tituloMensaje: r.tituloMensaje ?? "", textoBiblico: r.textoBiblico ?? "",
                                 resumenMensaje: r.resumenMensaje ?? "",
                                 participaciones: r.participaciones ?? "[]",
                                 temaEscuela: r.temaEscuela ?? "", maestroEscuela: r.maestroEscuela ?? "",
                                 visitantes: r.visitantes ?? "[]",
                                 ninos: r.ninos ?? 0, jovenes: r.jovenes ?? 0, adultos: r.adultos ?? 0,
                                 eventos: r.eventos ?? "", actualizadoEn: r.updatedAt,
                                 borrado: r.deleted ?? false).save(db)
            }
            if let ultimo = avance.cursor {
                try db.execute(sql: """
                    insert into syncEstado (entidad, cursor) values ('culto', ?)
                    on conflict(entidad) do update set cursor = excluded.cursor
                    """, arguments: [ultimo])
            }
        }
    }

    private func bajarAgenda() async throws {
        struct FilaRemota: Decodable {
            let uid: String
            let memberUid, nombre, tipo, tipoPersonalizado, fecha: String?
            let horaInicio, horaFin: String?
            let diaCompleto: Int?
            let lugar, descripcion: String?
            let responsablePersona, responsableMinisterio, invitado, contacto: String?
            let estado, recurrencia, excepciones, recordatorios: String?
            let esFechaImportante: Int?
            let updatedAt: String?
            let deleted: Bool?
            enum CodingKeys: String, CodingKey {
                case uid, nombre, tipo, fecha, lugar, descripcion, invitado, contacto
                case estado, recurrencia, excepciones, recordatorios, deleted
                case memberUid             = "member_uid"
                case tipoPersonalizado     = "tipo_personalizado"
                case horaInicio            = "hora_inicio"
                case horaFin               = "hora_fin"
                case diaCompleto           = "dia_completo"
                case responsablePersona    = "responsable_persona"
                case responsableMinisterio = "responsable_ministerio"
                case esFechaImportante     = "es_fecha_importante"
                case updatedAt             = "updated_at"
            }
        }
        let cursor = try await cola.read { db in
            try String.fetchOne(db, sql: "select cursor from syncEstado where entidad = 'evento'")
        }
        var consulta = supabase.from("agenda").select().eq("church_id", value: churchIdActivo)
        if let cursor { consulta = consulta.gt("updated_at", value: cursor) }
        let filas: [FilaRemota] = try await consulta
            .order("updated_at", ascending: true).limit(500).execute().value
        guard !filas.isEmpty else { return }

        try await cola.write { db in
            var avance = AvanceCursor()
            for r in filas {
                // Lo que está en la cola de salida se respeta: lo de este
                // aparato todavía no ha llegado allá, y pisarlo con lo de
                // antes perdería la edición que aún no ha subido.
                let pendiente = try OperacionPendiente
                    .filter(Column("entidad") == "evento" && Column("registroId") == r.uid)
                    .fetchCount(db) > 0
                if pendiente { avance.saltada(); continue }
                avance.aplicada(r.updatedAt)
                try EventoAgendaFila(
                    id: r.uid,
                    fecha: r.fecha ?? "",
                    nombre: r.nombre ?? "",
                    tipo: r.tipo ?? "otra",
                    tipoPersonalizado: r.tipoPersonalizado ?? "",
                    horaInicio: r.horaInicio,
                    horaFin: r.horaFin,
                    diaCompleto: (r.diaCompleto ?? 0) != 0,
                    lugar: r.lugar ?? "",
                    descripcion: r.descripcion ?? "",
                    miembroId: r.memberUid,
                    responsablePersona: r.responsablePersona ?? "",
                    responsableMinisterio: r.responsableMinisterio ?? "",
                    invitado: r.invitado ?? "",
                    contacto: r.contacto ?? "",
                    estado: r.estado ?? "programada",
                    recurrencia: r.recurrencia ?? #"{"tipo":"ninguna"}"#,
                    excepciones: r.excepciones ?? "[]",
                    recordatorios: r.recordatorios ?? "[]",
                    esFechaImportante: (r.esFechaImportante ?? 0) != 0,
                    actualizadoEn: r.updatedAt,
                    borrado: r.deleted ?? false).save(db)
            }
            if let ultimo = avance.cursor {
                try db.execute(sql: """
                    insert into syncEstado (entidad, cursor) values ('evento', ?)
                    on conflict(entidad) do update set cursor = excluded.cursor
                    """, arguments: [ultimo])
            }
        }
    }

    private func bajarAsistencia() async throws {
        struct FilaRemota: Decodable {
            let uid: String
            let servicioUid, memberUid, razon, razonOtra, nombreSnapshot: String?
            let presente, seguimiento: Int?
            let updatedAt: String?
            let deleted: Bool?
            enum CodingKeys: String, CodingKey {
                case uid, presente, razon, seguimiento, deleted
                case servicioUid    = "servicio_uid"
                case memberUid      = "member_uid"
                case razonOtra      = "razon_otra"
                case nombreSnapshot = "nombre_snapshot"
                case updatedAt      = "updated_at"
            }
        }
        let cursor = try await cola.read { db in
            try String.fetchOne(db, sql: "select cursor from syncEstado where entidad = 'asistencia'")
        }
        var consulta = supabase.from("servicio_asistencia").select().eq("church_id", value: churchIdActivo)
        if let cursor { consulta = consulta.gt("updated_at", value: cursor) }
        let filas: [FilaRemota] = try await consulta
            .order("updated_at", ascending: true).limit(1000).execute().value
        guard !filas.isEmpty else { return }

        try await cola.write { db in
            var avance = AvanceCursor()
            for r in filas {
                // Una marca sin culto o sin persona no se puede colocar.
                guard let s = r.servicioUid, let m = r.memberUid, !s.isEmpty, !m.isEmpty else { continue }
                let pendiente = try OperacionPendiente
                    .filter(Column("entidad") == "asistencia" && Column("registroId") == r.uid)
                    .fetchCount(db) > 0
                if pendiente { avance.saltada(); continue }
                avance.aplicada(r.updatedAt)
                try AsistenciaFila(id: r.uid, servicioId: s, miembroId: m,
                                   presente: (r.presente ?? 0) != 0,
                                   razon: r.razon ?? "", razonOtra: r.razonOtra ?? "",
                                   seguimiento: (r.seguimiento ?? 0) != 0,
                                   nombreSnapshot: r.nombreSnapshot ?? "",
                                   actualizadoEn: r.updatedAt,
                                   borrado: r.deleted ?? false).save(db)
            }
            if let ultimo = avance.cursor {
                try db.execute(sql: """
                    insert into syncEstado (entidad, cursor) values ('asistencia', ?)
                    on conflict(entidad) do update set cursor = excluded.cursor
                    """, arguments: [ultimo])
            }
        }
    }

    // MARK: - El padrón: la otra cara de la misma fila

    /// Lo que el padrón escribe en `members`: todo lo que `MiembroFila` lleva,
    /// y nada de `frecuencia_aporte`, que es de Tesorería y va en
    /// `AportanteEscritura`. Si las dos entidades tienen algo pendiente sobre
    /// la misma persona, cada una manda sus columnas y las compartidas salen
    /// iguales, porque las dos las leen de la misma fila local.
    ///
    /// Los booleanos van como 0/1: así están declarados allí.
    private struct MiembroEscritura: Encodable {
        let uid: String
        let churchId: String
        let nombre: String
        @NuloExplicito var telefono: String?
        @NuloExplicito var email: String?
        @NuloExplicito var rfc: String?
        @NuloExplicito var direccion: String?
        @NuloExplicito var estadoCivil: String?
        @NuloExplicito var fechaNacimiento: String?
        @NuloExplicito var fechaIngreso: String?
        @NuloExplicito var fechaCongregacion: String?
        let estadoMembresia: String
        let activo: Int
        @NuloExplicito var fechaBaja: String?
        @NuloExplicito var motivoBaja: String?
        @NuloExplicito var iglesiaAnterior: String?
        let bautizadoAgua: Int
        @NuloExplicito var fechaBautismoAgua: String?
        let bautizadoEspiritu: Int
        @NuloExplicito var fechaBautismoEspiritu: String?
        let cursoMembresia: Int
        let ministerios, ministeriosInteres, cargos, instrumentos, habilidades, etiquetas: String
        @NuloExplicito var disponibilidad: String?
        let interesServir: Int
        @NuloExplicito var notas: String?
        let historialEstados, seguimientoNotas: String
        let seguimientoRevisadoEn: String?
        let deleted: Bool

        enum CodingKeys: String, CodingKey {
            case uid, nombre, telefono, email, rfc, direccion, deleted, activo
            case ministerios, cargos, instrumentos, habilidades, etiquetas, disponibilidad, notas
            case churchId              = "church_id"
            case estadoCivil           = "estado_civil"
            case fechaNacimiento       = "fecha_nacimiento"
            case fechaIngreso          = "fecha_ingreso"
            case fechaCongregacion     = "fecha_congregacion"
            case estadoMembresia       = "estado_membresia"
            case fechaBaja             = "fecha_baja"
            case motivoBaja            = "motivo_baja"
            case iglesiaAnterior       = "iglesia_anterior"
            case bautizadoAgua         = "bautizado_agua"
            case fechaBautismoAgua     = "fecha_bautismo_agua"
            case bautizadoEspiritu     = "bautizado_espiritu"
            case fechaBautismoEspiritu = "fecha_bautismo_espiritu"
            case cursoMembresia        = "curso_membresia"
            case ministeriosInteres    = "ministerios_interes"
            case interesServir         = "interes_servir"
            case historialEstados      = "historial_estados"
            case seguimientoNotas      = "seguimiento_notas"
            case seguimientoRevisadoEn = "seguimiento_revisado_en"
        }

        init(_ f: MiembroFila, churchId: String, deleted: Bool) {
            func o(_ s: String) -> String? { s.isEmpty ? nil : s }
            uid = f.id; self.churchId = churchId; nombre = f.nombre
            telefono = o(f.telefono); email = o(f.correo); rfc = o(f.idFiscal)
            direccion = o(f.direccion); estadoCivil = o(f.estadoCivil); fechaNacimiento = o(f.nacimiento)
            fechaIngreso = o(f.miembroDesde); fechaCongregacion = o(f.congregaDesde)
            estadoMembresia = f.estado
            activo = f.activo ? 1 : 0
            // Nulos y no vacíos, que es lo que el web deja al restaurar.
            fechaBaja = f.activo ? nil : o(f.fechaBaja)
            motivoBaja = f.activo ? nil : o(f.motivoBaja)
            iglesiaAnterior = o(f.iglesiaAnterior)
            bautizadoAgua = f.bautizadoAgua ? 1 : 0
            fechaBautismoAgua = o(f.fechaBautismoAgua)
            bautizadoEspiritu = f.bautizadoEspiritu ? 1 : 0
            fechaBautismoEspiritu = o(f.fechaBautismoEspiritu)
            cursoMembresia = f.cursoMembresia ? 1 : 0
            ministerios = f.ministerios; ministeriosInteres = f.ministeriosInteres
            cargos = f.cargos; instrumentos = f.instrumentos; habilidades = f.habilidades
            etiquetas = f.etiquetas
            disponibilidad = o(f.disponibilidad)
            interesServir = f.interesServir ? 1 : 0
            notas = o(f.notas)
            historialEstados = f.historialEstados; seguimientoNotas = f.seguimientoNotas
            seguimientoRevisadoEn = o(f.seguimientoRevisadoEn)
            self.deleted = deleted
        }
    }

    private func subirMiembro(_ op: OperacionPendiente) async throws {
        guard let fila = try await cola.read({ db in
            try MiembroFila.fetchOne(db, key: op.registroId)
        }) else { return }
        // **La baja se lee de la FILA, no solo de la operación.**
        //
        // `encolar` releva un `eliminar` pendiente por un `actualizar`: el
        // colapso solo protege el par `crear` + `actualizar`. Así que una baja
        // que todavía no había salido, si la ficha se toca después, subía como
        // una actualización corriente con `deleted: false` encima de una fila
        // que en el teléfono tiene `borrado = 1`. La persona quedaba viva en el
        // servidor y muerta aquí, y la siguiente bajada la resucitaba.
        //
        // Las otras seis subidas ya lo hacían así; estas dos —las dos caras de
        // `members`— se habían quedado mirando solo la operación.
        let cuerpo = MiembroEscritura(fila, churchId: churchIdActivo,
                                      deleted: fila.borrado || op.operacion == OperacionPendiente.Operacion.eliminar.rawValue)
        switch OperacionPendiente.Operacion(rawValue: op.operacion) {
        case .crear:
            let tocadas: [FilaTocada] = try await supabase.from("members")
                .upsert(cuerpo, onConflict: "uid")
                .select("uid").execute().value
            try exigir(tocadas, tabla: "members", op)
        case .actualizar, .eliminar:
            let tocadas: [FilaTocada] = try await supabase.from("members").update(cuerpo)
                .eq("uid", value: fila.id).eq("church_id", value: churchIdActivo)
                .select("uid").execute().value
            try exigir(tocadas, tabla: "members", op)
        case .none:
            return
        }
    }

    private struct ParentescoEscritura: Encodable {
        let uid: String
        let churchId: String
        let memberUid: String
        let parienteUid: String
        let tipo: String
        let deleted: Bool
        enum CodingKeys: String, CodingKey {
            case uid, tipo, deleted
            case churchId    = "church_id"
            case memberUid   = "member_uid"
            case parienteUid = "pariente_uid"
        }
    }

    private func subirParentesco(_ op: OperacionPendiente) async throws {
        guard let fila = try await cola.read({ db in
            try ParentescoFila.fetchOne(db, key: op.registroId)
        }) else { return }
        let cuerpo = ParentescoEscritura(
            uid: fila.id, churchId: churchIdActivo, memberUid: fila.miembroId,
            parienteUid: fila.parienteId, tipo: fila.tipo,
            deleted: fila.borrado || op.operacion == OperacionPendiente.Operacion.eliminar.rawValue)
        switch OperacionPendiente.Operacion(rawValue: op.operacion) {
        case .crear:
            let tocadas: [FilaTocada] = try await supabase.from("parentescos")
                .upsert(cuerpo, onConflict: "uid")
                .select("uid").execute().value
            try exigir(tocadas, tabla: "parentescos", op)
        case .actualizar, .eliminar:
            let tocadas: [FilaTocada] = try await supabase.from("parentescos").update(cuerpo)
                .eq("uid", value: fila.id).eq("church_id", value: churchIdActivo)
                .select("uid").execute().value
            try exigir(tocadas, tabla: "parentescos", op)
        case .none:
            return
        }
    }

    private func bajarParentescos() async throws {
        struct FilaRemota: Decodable {
            let uid: String
            let memberUid, parienteUid, tipo: String?
            let updatedAt: String?
            let deleted: Bool?
            enum CodingKeys: String, CodingKey {
                case uid, tipo, deleted
                case memberUid   = "member_uid"
                case parienteUid = "pariente_uid"
                case updatedAt   = "updated_at"
            }
        }
        let cursor = try await cola.read { db in
            try String.fetchOne(db, sql: "select cursor from syncEstado where entidad = 'parentesco'")
        }
        var consulta = supabase.from("parentescos").select()
            .eq("church_id", value: churchIdActivo)
        if let cursor { consulta = consulta.gt("updated_at", value: cursor) }
        let filas: [FilaRemota] = try await consulta
            .order("updated_at", ascending: true)
            .limit(500)
            .execute()
            .value
        guard !filas.isEmpty else { return }

        try await cola.write { db in
            var avance = AvanceCursor()
            for r in filas {
                // Media relación no es una relación: sin los dos extremos no
                // hay fila que guardar.
                guard let m = r.memberUid, let p = r.parienteUid, !m.isEmpty, !p.isEmpty else { continue }
                let pendiente = try OperacionPendiente
                    .filter(Column("entidad") == "parentesco" && Column("registroId") == r.uid)
                    .fetchCount(db) > 0
                if pendiente { avance.saltada(); continue }
                avance.aplicada(r.updatedAt)
                try ParentescoFila(id: r.uid, miembroId: m, parienteId: p, tipo: r.tipo ?? "otro",
                                   actualizadoEn: r.updatedAt, borrado: r.deleted ?? false).save(db)
            }
            if let ultimo = avance.cursor {
                try db.execute(sql: """
                    insert into syncEstado (entidad, cursor) values ('parentesco', ?)
                    on conflict(entidad) do update set cursor = excluded.cursor
                    """, arguments: [ultimo])
            }
        }
    }

    private func bajarAportantes() async throws {
        struct FilaRemota: Decodable {
            let uid: String
            let nombre: String?
            let telefono, email, rfc, direccion: String?
            let estadoCivil, fechaNacimiento, fechaIngreso, fechaCongregacion: String?
            let estadoMembresia, frecuenciaAporte: String?
            let activo: Int?
            let fechaBaja, motivoBaja: String?
            // El padrón (v15). Todo lo que el web guarda en la misma fila.
            let iglesiaAnterior, fechaBautismoAgua, fechaBautismoEspiritu: String?
            let bautizadoAgua, bautizadoEspiritu, cursoMembresia, interesServir: Int?
            let ministerios, ministeriosInteres, cargos, instrumentos, habilidades, etiquetas: String?
            let disponibilidad, notas, historialEstados, seguimientoNotas, seguimientoRevisadoEn: String?
            let updatedAt: String?
            let deleted: Bool?
            enum CodingKeys: String, CodingKey {
                case uid, nombre, telefono, email, rfc, direccion, deleted, activo
                case ministerios, cargos, instrumentos, habilidades, etiquetas, disponibilidad, notas
                case fechaBaja         = "fecha_baja"
                case motivoBaja        = "motivo_baja"
                case iglesiaAnterior       = "iglesia_anterior"
                case bautizadoAgua         = "bautizado_agua"
                case fechaBautismoAgua     = "fecha_bautismo_agua"
                case bautizadoEspiritu     = "bautizado_espiritu"
                case fechaBautismoEspiritu = "fecha_bautismo_espiritu"
                case cursoMembresia        = "curso_membresia"
                case ministeriosInteres    = "ministerios_interes"
                case interesServir         = "interes_servir"
                case historialEstados      = "historial_estados"
                case seguimientoNotas      = "seguimiento_notas"
                case seguimientoRevisadoEn = "seguimiento_revisado_en"
                case estadoCivil       = "estado_civil"
                case fechaNacimiento   = "fecha_nacimiento"
                case fechaIngreso      = "fecha_ingreso"
                case fechaCongregacion = "fecha_congregacion"
                case estadoMembresia   = "estado_membresia"
                case frecuenciaAporte  = "frecuencia_aporte"
                case updatedAt         = "updated_at"
            }
        }

        let cursor = try await cola.read { db in
            try String.fetchOne(db, sql: "select cursor from syncEstado where entidad = 'aportante'")
        }
        var consulta = supabase.from("members").select()
            .eq("church_id", value: churchIdActivo)
        if let cursor { consulta = consulta.gt("updated_at", value: cursor) }
        let filas: [FilaRemota] = try await consulta
            .order("updated_at", ascending: true)
            .limit(500)
            .execute()
            .value
        guard !filas.isEmpty else { return }

        try await cola.write { db in
            var avance = AvanceCursor()
            for r in filas {
                // Dos entidades escriben esta fila —Tesorería y el padrón—,
                // y lo que cualquiera de las dos tenga pendiente de subir no
                // se pisa con lo que baja.
                let pendiente = try OperacionPendiente
                    .filter((Column("entidad") == "aportante" || Column("entidad") == "miembro")
                            && Column("registroId") == r.uid)
                    .fetchCount(db) > 0
                if pendiente { avance.saltada(); continue }
                avance.aplicada(r.updatedAt)

                var a = Aportante(
                    id: r.uid, nombre: r.nombre ?? "",
                    estado: AportanteFila.estado(registro: r.estadoMembresia ?? "activo",
                                                 activo: (r.activo ?? 1) != 0,
                                                 fechaBaja: r.fechaBaja ?? "",
                                                 motivoBaja: r.motivoBaja ?? ""),
                    rol: "", miembroDesde: r.fechaIngreso ?? "",
                    telefono: r.telefono ?? "", correo: r.email ?? "",
                    nacimiento: r.fechaNacimiento ?? "", direccion: r.direccion ?? "",
                    estadoCivil: r.estadoCivil ?? "", idFiscal: r.rfc ?? "",
                    congregaDesde: r.fechaCongregacion ?? "",
                    frecuencia: FrecuenciaAporte(rawValue: r.frecuenciaAporte ?? "") ?? .ocasional,
                    aportes: [], familia: [])
                a.id = r.uid
                try AportanteFila(a, actualizadoEn: r.updatedAt,
                                  borrado: r.deleted ?? false).save(db)

                // Y la otra cara de la misma fila: las columnas del padrón.
                // `MiembroFila` no lleva `frecuencia`, así que no toca lo que
                // acaba de escribir la línea de arriba.
                var m = Miembro(id: r.uid, nombre: r.nombre ?? "")
                m.estado = a.estado
                m.telefono = a.telefono; m.correo = a.correo; m.nacimiento = a.nacimiento
                m.direccion = a.direccion; m.estadoCivil = a.estadoCivil; m.idFiscal = a.idFiscal
                m.fechaIngreso = a.miembroDesde; m.fechaCongregacion = a.congregaDesde
                m.iglesiaAnterior = r.iglesiaAnterior ?? ""
                m.bautizadoAgua = (r.bautizadoAgua ?? 0) != 0
                m.fechaBautismoAgua = r.fechaBautismoAgua ?? ""
                m.bautizadoEspiritu = (r.bautizadoEspiritu ?? 0) != 0
                m.fechaBautismoEspiritu = r.fechaBautismoEspiritu ?? ""
                m.cursoMembresia = (r.cursoMembresia ?? 0) != 0
                m.ministerios = Padron.lista(r.ministerios ?? "[]")
                m.ministeriosInteres = Padron.lista(r.ministeriosInteres ?? "[]")
                m.cargos = Padron.lista(r.cargos ?? "[]")
                m.instrumentos = Padron.lista(r.instrumentos ?? "[]")
                m.habilidades = Padron.lista(r.habilidades ?? "[]")
                m.etiquetas = Padron.lista(r.etiquetas ?? "[]")
                m.disponibilidad = r.disponibilidad ?? ""
                m.interesServir = (r.interesServir ?? 0) != 0
                m.notas = r.notas ?? ""
                m.historialEstados = MiembroFila.lista(r.historialEstados ?? "[]")
                m.seguimientoNotas = MiembroFila.lista(r.seguimientoNotas ?? "[]")
                m.seguimientoRevisadoEn = r.seguimientoRevisadoEn ?? ""
                try MiembroFila(m, actualizadoEn: r.updatedAt,
                                borrado: r.deleted ?? false).update(db)
            }
            if let ultimo = avance.cursor {
                try db.execute(sql: """
                    insert into syncEstado (entidad, cursor) values ('aportante', ?)
                    on conflict(entidad) do update set cursor = excluded.cursor
                    """, arguments: [ultimo])
            }
        }
    }

    /// Lo que el servidor acepta sin decir nada y no hay que dar por hecho.
    enum FalloDeSubida: LocalizedError {
        case nadieRecibioLaIglesia
        /// El servidor contestó que sí y no tocó ninguna fila. `tabla` es la
        /// remota, que es la que sale en el mensaje de error del servidor y por
        /// tanto la que sirve para buscar.
        case nadieRecibio(tabla: String, id: String)

        var errorDescription: String? {
            switch self {
            case .nadieRecibioLaIglesia:
                return L.t("El servidor no aceptó los datos de la iglesia. Se reintentará.",
                           "The server didn't accept the church data. It will be retried.")
            case .nadieRecibio(let tabla, let id):
                return L.t("El servidor no aceptó el cambio en \(tabla) (\(id)). Se reintentará.",
                           "The server didn't accept the change to \(tabla) (\(id)). It will be retried.")
            }
        }
    }

    // MARK: - Configuración de la iglesia

    private func subirIglesia(_ id: String) async throws {
        guard let fila = try await cola.read({ db in
            try IglesiaFila.fetchOne(db, key: id)
        }) else { return }

        // **Se comprueba que el update TOCÓ algo.**
        //
        // Un `update` que RLS filtra no da error: afecta a cero filas y
        // devuelve 204. Esta función lo daba por bueno, la operación se
        // borraba de la cola y en la siguiente bajada el servidor devolvía los
        // valores viejos, que pisaban lo editado. Así se perdió TODO lo que se
        // escribía en Ajustes · Iglesia —la moneda volvía a MXN en cada
        // arranque, el logo desaparecía— sin un solo error por ninguna parte,
        // y sin que el contador de "sin subir" dijera nada, porque la cola se
        // vaciaba igual.
        //
        // La política que faltaba está en `20260907_iglesias_se_pueden_actualizar.sql`,
        // pero esto se queda: si mañana otra regla del servidor vuelve a
        // filtrar una subida en silencio, la operación tiene que quedarse en la
        // cola y decirlo, no desaparecer como si hubiera salido bien.
        struct IglesiaTocada: Decodable { let id: String }

        // **Solo los campos que este aparato cambió** (`CamposIglesia`): los
        // demás pueden haberlos cambiado otros mientras tanto, y subirlos
        // enteros los deshacía. Sin base —filas de antes del 24-sep— sube
        // lo que no esté como de fábrica.
        let parche = CamposIglesia.parche(fila.configuracion, base: fila.base)
        // Nada distinto de lo que tiene el servidor: no hay nada que subir, y
        // la operación se da por hecha.
        if parche.isEmpty { return }

        let tocadas: [IglesiaTocada] = try await supabase
            .from("iglesias")
            .update(parche)
            .eq("id", value: id)
            .select("id")
            .execute()
            .value

        guard !tocadas.isEmpty else {
            throw FalloDeSubida.nadieRecibioLaIglesia
        }

        // Lo subido ya es del servidor: pasa a la base.
        var nueva = CamposIglesia.leer(fila.base) ?? [:]
        for (k, v) in parche { nueva[k] = v }
        let json = CamposIglesia.escribir(nueva)
        try await cola.write { db in
            try db.execute(sql: "update iglesia set base = ? where id = ?", arguments: [json, id])
        }
    }

    private func bajarIglesia() async throws {
        // No se pisa si hay cambios locales sin subir: los suyos van primero.
        // Salvo lo que solo cambia el servidor, aquí abajo.
        let pendiente = try await cola.read { db in
            try OperacionPendiente.filter(Column("entidad") == "iglesia").fetchCount(db) > 0
        }

        struct FilaIglesia: Decodable {
            let nombre: String?
            let direccion, ciudad, estado, pais: String?
            let codigoPostal, idFiscal, telefono, correo, moneda: String?
            let pieInstitucional: String?
            let logoPath: String?
            let saldoInicial: Int?
            let pastorNombre, pastorCargo: String?
            let tesoreroNombre, tesoreroCargo: String?
            let tesoreroEmail, tesoreroTelefono: String?
            let pastorEmail, pastorTelefono: String?
            let secretarioNombre, secretarioCargo: String?
            let imprimirFirmas: Bool?
            // Bajan pero no suben: ver `ConfiguracionIglesia`.
            let tesoreroVePadron: Bool?
            let tesoreroPuedeEliminar: Bool?
            let plan: String?
            let subEstado: String?
            let subVence: String?
            let subOrigen: String?
            let bancoHabilitado: Bool?
            let qbSepararFondos: Bool?
            enum CodingKeys: String, CodingKey {
                case nombre, direccion, ciudad, estado, pais, telefono, correo, moneda
                case codigoPostal      = "codigo_postal"
                case idFiscal          = "id_fiscal"
                case pieInstitucional  = "pie_institucional"
                case logoPath          = "logo_path"
                case saldoInicial      = "saldo_inicial"
                case pastorNombre      = "pastor_nombre"
                case pastorCargo       = "pastor_cargo"
                case tesoreroNombre    = "tesorero_nombre"
                case tesoreroCargo     = "tesorero_cargo"
                case tesoreroEmail     = "tesorero_email"
                case tesoreroTelefono  = "tesorero_telefono"
                case pastorEmail       = "pastor_email"
                case pastorTelefono    = "pastor_telefono"
                case secretarioNombre  = "secretario_nombre"
                case secretarioCargo   = "secretario_cargo"
                case imprimirFirmas    = "imprimir_firmas"
                case tesoreroVePadron      = "tesorero_ve_padron"
                case tesoreroPuedeEliminar = "tesorero_puede_eliminar"
                case plan
                case subEstado             = "sub_estado"
                case subVence              = "sub_vence"
                case subOrigen             = "sub_origen"
                case bancoHabilitado       = "banco_habilitado"
                case qbSepararFondos       = "qb_separar_fondos"
            }
        }

        let filas: [FilaIglesia] = try await supabase
            .from("iglesias")
            .select()
            .eq("id", value: churchIdActivo)
            .limit(1)
            .execute()
            .value
        guard let r = filas.first else { return }

        // **El plan, la suscripción, los permisos del tesorero y el interruptor
        // del banco bajan SIEMPRE**
        // (26-sep). Nunca suben —el disparador los congela—, así que no hay
        // cambio local que proteger. Antes esperaban a que se vaciara la cola,
        // y un cambio de la ficha atascado dejaba la suscripción congelada
        // para siempre: una iglesia que renovaba seguía en solo lectura.
        if pendiente {
            let campos: [DatabaseValueConvertible] = [
                r.plan ?? "", r.subEstado ?? "", r.subVence ?? "", r.subOrigen ?? "",
                r.tesoreroVePadron ?? false, r.tesoreroPuedeEliminar ?? true,
                r.bancoHabilitado ?? false, churchIdActivo,
            ]
            try await cola.write { db in
                try db.execute(sql: """
                    update iglesia set plan = ?, subEstado = ?, subVence = ?, subOrigen = ?,
                        tesoreroVePadron = ?, tesoreroPuedeEliminar = ?, bancoHabilitado = ?
                    where id = ?
                    """, arguments: StatementArguments(campos))
            }
            return
        }

        var c = ConfiguracionIglesia()
        c.nombre = r.nombre ?? ""
        c.direccion = r.direccion ?? ""
        c.ciudad = r.ciudad ?? ""
        c.estado = r.estado ?? ""
        c.pais = r.pais ?? ""
        c.codigoPostal = r.codigoPostal ?? ""
        c.idFiscal = r.idFiscal ?? ""
        c.telefono = r.telefono ?? ""
        c.correo = r.correo ?? ""
        c.moneda = r.moneda ?? Catalogos.monedaPorDefecto.codigo
        c.pieInstitucional = r.pieInstitucional ?? ""
        c.logoPath = r.logoPath ?? ""
        c.saldoInicial = r.saldoInicial ?? 0
        c.pastorNombre = r.pastorNombre ?? ""
        c.pastorCargo = Catalogos.Cargos.sinSemilla(r.pastorCargo)
        c.tesoreroNombre = r.tesoreroNombre ?? ""
        c.tesoreroCargo = Catalogos.Cargos.sinSemilla(r.tesoreroCargo)
        c.tesoreroCorreo = r.tesoreroEmail ?? ""
        c.tesoreroTelefono = r.tesoreroTelefono ?? ""
        c.pastorCorreo = r.pastorEmail ?? ""
        c.pastorTelefono = r.pastorTelefono ?? ""
        c.secretarioNombre = r.secretarioNombre ?? ""
        c.secretarioCargo = Catalogos.Cargos.sinSemilla(r.secretarioCargo)
        c.imprimirFirmas = r.imprimirFirmas ?? true
        c.tesoreroVePadron = r.tesoreroVePadron ?? false
        c.tesoreroPuedeEliminar = r.tesoreroPuedeEliminar ?? true
        c.plan = r.plan ?? ""
        c.subEstado = r.subEstado ?? ""
        c.subVence = r.subVence ?? ""
        c.subOrigen = r.subOrigen ?? ""
        c.bancoHabilitado = r.bancoHabilitado ?? false
        c.qbSepararFondos = r.qbSepararFondos ?? true

        // Copia inmutable antes de entrar al closure: capturar la `var` es un
        // error en Swift 6, no solo un aviso.
        let configuracion = c
        try await cola.write { db in
            // Lo que baja es, por definición, lo que tiene el servidor: la base.
            try IglesiaFila(id: churchIdActivo, configuracion,
                            base: CamposIglesia.escribir(CamposIglesia.de(configuracion))).save(db)
        }
    }

    // MARK: - Bajada

    private func bajarCambios() async throws {
        let cursor = try await cola.read { db in
            try String.fetchOne(db, sql: "select cursor from syncEstado where entidad = 'movimiento'")
        }

        var consulta = supabase
            .from("transactions")
            .select()
            .eq("church_id", value: churchIdActivo)
        if let cursor {
            consulta = consulta.gt("updated_at", value: cursor)
        }
        let filas: [FilaRemota] = try await consulta
            .order("updated_at", ascending: true)
            .limit(500)
            .execute()
            .value

        guard !filas.isEmpty else { return }

        try await cola.write { db in
            var avance = AvanceCursor()
            for remota in filas {
                // Nunca se pisa un registro con cambios locales sin subir: los
                // suyos van primero y ya bajará su versión en la próxima vuelta.
                let tienePendiente = try OperacionPendiente
                    .filter(Column("entidad") == "movimiento" && Column("registroId") == remota.uid)
                    .fetchCount(db) > 0
                if tienePendiente { avance.saltada(); continue }
                avance.aplicada(remota.updatedAt)

                if remota.deleted == true {
                    try MovimientoFila.deleteOne(db, key: remota.uid)
                } else {
                    try remota.fila.save(db)
                }
            }
            if let ultimo = avance.cursor {
                try db.execute(sql: """
                    insert into syncEstado (entidad, cursor) values ('movimiento', ?)
                    on conflict(entidad) do update set cursor = excluded.cursor
                    """, arguments: [ultimo])
            }
        }
    }

    // MARK: - Depósitos

    /// Lo que viaja a `cortes`. **`periodo` y `ficha` no van**: en Supabase no
    /// tienen columna en esta tabla, pertenecen a `depositos_bancarios`, que
    /// solo nace cuando el dinero llega al banco. Hasta entonces viven como
    /// borrador en el teléfono.
    struct CorteRemoto: Encodable {
        let uid: String
        let churchId: String
        let nombre: String
        let fecha: String
        let cuentaBanco: String
        let estado: String
        let notas: String
        let dobleFirmaPedida: Bool
        let segundaFirma: String?
        let segundaFirmaRol: String?
        let segundaFirmaEn: String?
        let segundaFirmaModo: String?
        let segundaConteo: Int?
        let depositoUid: String?
        let deleted: Bool

        init(_ fila: CorteFila, churchId: String) {
            uid = fila.id
            self.churchId = churchId
            nombre = fila.titulo
            fecha = fila.fecha
            cuentaBanco = fila.cuenta
            estado = fila.estado
            notas = fila.descripcion
            dobleFirmaPedida = fila.dobleFirmaPedida
            segundaFirma = fila.segundaFirma
            segundaFirmaRol = fila.segundaFirmaRol
            segundaFirmaEn = fila.segundaFirmaEn
            segundaFirmaModo = fila.segundaFirmaModo
            segundaConteo = fila.segundaConteo
            depositoUid = fila.depositoId
            deleted = fila.borrado
        }

        enum CodingKeys: String, CodingKey {
            case uid, nombre, fecha, estado, notas, deleted
            case depositoUid       = "deposito_uid"
            case churchId          = "church_id"
            case cuentaBanco       = "cuenta_banco"
            case dobleFirmaPedida  = "doble_firma_pedida"
            case segundaFirma      = "segunda_firma"
            case segundaFirmaRol   = "segunda_firma_rol"
            case segundaFirmaEn    = "segunda_firma_en"
            case segundaFirmaModo  = "segunda_firma_modo"
            case segundaConteo     = "segunda_conteo"
        }

        /// **`null` explícito en la firma**, como la pareja del Banco. El
        /// `Encodable` sintetizado omite los opcionales en `nil`, y un upsert
        /// sin la clave deja la columna como estaba: «Quitar la firma» y
        /// apagar la segunda firma no llegaban nunca al servidor, y la bajada
        /// siguiente devolvía la firma al aparato (visto el 22-oct).
        ///
        /// **`deposito_uid` es al revés: sin valor, no viaja.** Hasta el 23-dic
        /// no se subía nunca, así que hay aparatos con el corte depositado y el
        /// enlace ya perdido. Un `null` suyo, al firmar el corte por ejemplo,
        /// borraría el bueno que subió otro. Ninguna pantalla desengancha un
        /// depósito, así que nunca hay que mandar el vacío.
        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(uid, forKey: .uid)
            try c.encode(churchId, forKey: .churchId)
            try c.encode(nombre, forKey: .nombre)
            try c.encode(fecha, forKey: .fecha)
            try c.encode(cuentaBanco, forKey: .cuentaBanco)
            try c.encode(estado, forKey: .estado)
            try c.encode(notas, forKey: .notas)
            try c.encode(dobleFirmaPedida, forKey: .dobleFirmaPedida)
            try c.encode(segundaFirma, forKey: .segundaFirma)
            try c.encode(segundaFirmaRol, forKey: .segundaFirmaRol)
            try c.encode(segundaFirmaEn, forKey: .segundaFirmaEn)
            try c.encode(segundaFirmaModo, forKey: .segundaFirmaModo)
            try c.encode(segundaConteo, forKey: .segundaConteo)
            try c.encodeIfPresent(depositoUid, forKey: .depositoUid)
            try c.encode(deleted, forKey: .deleted)
        }
    }

    private func subirCorte(_ op: OperacionPendiente) async throws {
        guard let fila = try await cola.read({ db in
            try CorteFila.fetchOne(db, key: op.registroId)
        }) else { return }

        let remoto = CorteRemoto(fila, churchId: churchIdActivo)

        switch OperacionPendiente.Operacion(rawValue: op.operacion) {
        case .crear, .actualizar, .eliminar:
            // `upsert` y no `insert`/`update` por separado: el mismo corte
            // puede haber salido ya desde otro aparato, y un alta repetida no
            // debe reventar la cola entera.
            try await supabase.from("cortes").upsert(remoto, onConflict: "uid")
                .execute()
        case .none:
            return
        }
    }

    /// La tabla puente: dos columnas útiles y nada más.
    private struct CorteMovimientoRemoto: Encodable {
        let uid: String
        let churchId: String
        let corteUid: String
        let txUid: String
        let deleted: Bool

        enum CodingKeys: String, CodingKey {
            case uid, deleted
            case churchId = "church_id"
            case corteUid = "corte_uid"
            case txUid    = "tx_uid"
        }
    }

    private func subirCorteMovimiento(_ op: OperacionPendiente) async throws {
        guard let fila = try await cola.read({ db in
            try CorteMovimientoFila.fetchOne(db, key: op.registroId)
        }) else { return }

        let remoto = CorteMovimientoRemoto(
            uid: fila.id, churchId: churchIdActivo,
            corteUid: fila.corteId, txUid: fila.movimientoId,
            deleted: fila.borrado)
        try await supabase.from("corte_movimientos").upsert(remoto, onConflict: "uid")
            .execute()
    }

    struct CorteRemotoLeido: Decodable {
        let uid: String
        let nombre: String?
        let fecha: String?
        let cuentaBanco: String?
        let estado: String?
        let notas: String?
        let depositoUid: String?
        let registradoPor: String?
        let dobleFirmaPedida: Bool?
        let segundaFirma: String?
        let segundaFirmaRol: String?
        let segundaFirmaEn: String?
        let segundaFirmaModo: String?
        let segundaConteo: Int?
        let updatedAt: String?
        let deleted: Bool?

        enum CodingKeys: String, CodingKey {
            case uid, nombre, fecha, estado, notas, deleted
            case cuentaBanco       = "cuenta_banco"
            case depositoUid       = "deposito_uid"
            case registradoPor     = "registrado_por"
            case dobleFirmaPedida  = "doble_firma_pedida"
            case segundaFirma      = "segunda_firma"
            case segundaFirmaRol   = "segunda_firma_rol"
            case segundaFirmaEn    = "segunda_firma_en"
            case segundaFirmaModo  = "segunda_firma_modo"
            case segundaConteo     = "segunda_conteo"
            case updatedAt         = "updated_at"
        }
    }

    /// La fila local de un corte que baja. `periodo` y `ficha` son borrador
    /// local y no viajan, así que se conservan los que ya hubiera en vez de
    /// vaciarlos.
    static func corteLocal(_ r: CorteRemotoLeido, previo: CorteFila?) -> CorteFila {
        // Campo a campo y no en un solo `init`: con veinte argumentos y sus
        // `??`, el comprobador de tipos de Swift se rinde.
        var fila = previo ?? CorteFila(id: r.uid)
        fila.titulo = r.nombre ?? ""
        fila.descripcion = r.notas ?? ""
        fila.estado = r.estado ?? CorteFila.abierto
        fila.cuenta = r.cuentaBanco ?? ""
        fila.fecha = r.fecha ?? ""
        // **Un corte depositado no suelta su depósito porque el servidor no lo
        // sepa**: las versiones anteriores al 23-dic no lo suben, y este nulo
        // borraba el enlace que el aparato sí tenía. Si el corte vuelve a estar
        // abierto, el nulo sí vale.
        if r.depositoUid != nil || fila.estado != CorteFila.depositado {
            fila.depositoId = r.depositoUid
        }
        fila.registradoPor = r.registradoPor ?? ""
        fila.dobleFirmaPedida = r.dobleFirmaPedida ?? false
        fila.segundaFirma = r.segundaFirma
        fila.segundaFirmaRol = r.segundaFirmaRol
        fila.segundaFirmaEn = r.segundaFirmaEn
        fila.segundaFirmaModo = r.segundaFirmaModo
        fila.segundaConteo = r.segundaConteo
        fila.actualizadoEn = r.updatedAt
        fila.borrado = false
        return fila
    }

    private func bajarCortes() async throws {
        let cursor = try await cola.read { db in
            try String.fetchOne(db, sql: "select cursor from syncEstado where entidad = 'corte'")
        }
        var consulta = supabase.from("cortes").select().eq("church_id", value: churchIdActivo)
        if let cursor { consulta = consulta.gt("updated_at", value: cursor) }
        let filas: [CorteRemotoLeido] = try await consulta
            .order("updated_at", ascending: true).limit(500).execute().value
        guard !filas.isEmpty else { return }

        try await cola.write { db in
            var avance = AvanceCursor()
            for r in filas {
                let tienePendiente = try OperacionPendiente
                    .filter(Column("entidad") == "corte" && Column("registroId") == r.uid)
                    .fetchCount(db) > 0
                if tienePendiente { avance.saltada(); continue }
                avance.aplicada(r.updatedAt)

                if r.deleted == true {
                    try CorteFila.deleteOne(db, key: r.uid)
                    continue
                }
                let previo = try CorteFila.fetchOne(db, key: r.uid)
                let fila = Self.corteLocal(r, previo: previo)
                try fila.save(db)
            }
            if let ultimo = avance.cursor {
                try db.execute(sql: """
                    insert into syncEstado (entidad, cursor) values ('corte', ?)
                    on conflict(entidad) do update set cursor = excluded.cursor
                    """, arguments: [ultimo])
            }
        }
    }

    private struct CorteMovimientoLeido: Decodable {
        let uid: String
        let corteUid: String?
        let txUid: String?
        let updatedAt: String?
        let deleted: Bool?

        enum CodingKeys: String, CodingKey {
            case uid, deleted
            case corteUid  = "corte_uid"
            case txUid     = "tx_uid"
            case updatedAt = "updated_at"
        }
    }

    private func bajarCorteMovimientos() async throws {
        let cursor = try await cola.read { db in
            try String.fetchOne(db, sql: "select cursor from syncEstado where entidad = 'corteMovimiento'")
        }
        var consulta = supabase.from("corte_movimientos").select()
            .eq("church_id", value: churchIdActivo)
        if let cursor { consulta = consulta.gt("updated_at", value: cursor) }
        let filas: [CorteMovimientoLeido] = try await consulta
            .order("updated_at", ascending: true).limit(1000).execute().value
        guard !filas.isEmpty else { return }

        try await cola.write { db in
            var avance = AvanceCursor()
            for r in filas {
                let tienePendiente = try OperacionPendiente
                    .filter(Column("entidad") == "corteMovimiento" && Column("registroId") == r.uid)
                    .fetchCount(db) > 0
                if tienePendiente { avance.saltada(); continue }
                avance.aplicada(r.updatedAt)
                guard let corteUid = r.corteUid, let txUid = r.txUid else { continue }

                if r.deleted == true {
                    // Borrado lógico: el movimiento vuelve a quedar libre. Se
                    // BORRA la fila local en vez de marcarla, porque el índice
                    // único solo mira las vivas y una fila muerta no aporta.
                    try CorteMovimientoFila.deleteOne(db, key: r.uid)
                    continue
                }
                // El índice único local rechazaría un segundo corte vivo para
                // el mismo movimiento. Si el servidor manda uno, gana el
                // servidor: se retira el anterior antes de guardar.
                try db.execute(sql: """
                    delete from corteMovimiento where movimientoId = ? and id <> ? and borrado = 0
                    """, arguments: [txUid, r.uid])

                try CorteMovimientoFila(id: r.uid, corteId: corteUid,
                                        movimientoId: txUid,
                                        actualizadoEn: r.updatedAt,
                                        borrado: false).save(db)
            }
            if let ultimo = avance.cursor {
                try db.execute(sql: """
                    insert into syncEstado (entidad, cursor) values ('corteMovimiento', ?)
                    on conflict(entidad) do update set cursor = excluded.cursor
                    """, arguments: [ultimo])
            }
        }
    }

    // MARK: - Depósitos bancarios

    /// `monto` va en **CÉNTIMOS**, igual que `transactions.monto` y que la fila
    /// local, aunque la columna sea `double precision`.
    ///
    /// **Este comentario decía lo contrario hasta el 18-sep-2026** —«va en
    /// UNIDADES […] y solo divide aquí, en la frontera»— y era de antes del
    /// cambio del 13-sep, cuando se quitaron las siete conversiones del lado
    /// iOS para que subiera céntimos como ya hacía el web
    /// (`docs/ACUERDO-CON-EL-WEB.md` §1). El código de abajo nunca llegó a
    /// dividir; solo el comentario se quedó atrás.
    ///
    /// Se deja dicho porque hizo daño: alguien lo leyó, lo dio por bueno, y
    /// generalizó a `transactions` la unidad de otra tabla. Un comentario
    /// caducado no da error de compilación y se cree más que el código.
    private struct DepositoRemoto: Encodable {
        let uid: String
        let churchId: String
        let fecha: String
        let periodo: String
        let monto: Double
        let moneda: String
        let cuentaBanco: String
        let referencia: String
        let comprobantePath: String?
        let deleted: Bool

        enum CodingKeys: String, CodingKey {
            case uid, fecha, periodo, monto, moneda, referencia, deleted
            case churchId         = "church_id"
            case cuentaBanco      = "cuenta_banco"
            case comprobantePath  = "comprobante_path"
        }
    }

    private func subirDeposito(_ op: OperacionPendiente) async throws {
        guard let fila = try await cola.read({ db in
            try DepositoFila.fetchOne(db, key: op.registroId)
        }) else { return }

        let remoto = DepositoRemoto(
            uid: fila.id, churchId: churchIdActivo,
            fecha: fila.fecha, periodo: fila.periodo,
            // En CÉNTIMOS, como la fila local y como el web. Ver
            // `docs/ACUERDO-CON-EL-WEB.md` §1.
            monto: Double(fila.monto),
            moneda: Money.codigo,
            cuentaBanco: fila.cuenta, referencia: fila.referencia,
            comprobantePath: fila.comprobantePath,
            deleted: fila.borrado)
        try await supabase.from("depositos_bancarios")
            .upsert(remoto, onConflict: "uid").execute()
    }

    /// **Los recibos que siguen solo en el teléfono.**
    ///
    /// El recibo se guarda en local en cuanto se toma la foto, sin esperar a la
    /// red: se hace EN EL BANCO, que es donde peor señal hay, y el papel se
    /// tira. Esto es lo que lo lleva al bucket cuando por fin hay cobertura, y
    /// solo entonces se suelta la copia local.
    private func subirRecibosPendientes() async throws {
        let pendientes = try await cola.read { db in
            try DepositoFila
                .filter(Column("comprobantePath") == nil && Column("borrado") == false)
                .fetchAll(db)
        }
        guard !pendientes.isEmpty else { return }
        let almacen = SupabaseComprobantesStorage()

        for fila in pendientes {
            guard let nombre = fila.archivoLocal,
                  let url = RecibosLocales.url(nombre),
                  FileManager.default.fileExists(atPath: url.path) else { continue }
            do {
                let ruta = try await almacen.subir(url)
                try await OfflineDepositosRepository()
                    .reciboSubido(depositoId: fila.id, comprobantePath: ruta)
            } catch {
                // Se reintenta en la siguiente vuelta. El archivo NO se borra:
                // mientras no esté arriba, la copia local es la única que hay.
                continue
            }
        }
    }

    private struct DepositoRemotoLeido: Decodable {
        let uid: String
        let fecha: String?
        let periodo: String?
        let monto: Double?
        let cuentaBanco: String?
        let referencia: String?
        let comprobantePath: String?
        let updatedAt: String?
        let deleted: Bool?

        enum CodingKeys: String, CodingKey {
            case uid, fecha, periodo, monto, referencia, deleted
            case cuentaBanco     = "cuenta_banco"
            case comprobantePath = "comprobante_path"
            case updatedAt       = "updated_at"
        }
    }

    private func bajarDepositos() async throws {
        let cursor = try await cola.read { db in
            try String.fetchOne(db, sql: "select cursor from syncEstado where entidad = 'deposito'")
        }
        var consulta = supabase.from("depositos_bancarios").select()
            .eq("church_id", value: churchIdActivo)
        if let cursor { consulta = consulta.gt("updated_at", value: cursor) }
        let filas: [DepositoRemotoLeido] = try await consulta
            .order("updated_at", ascending: true).limit(500).execute().value
        guard !filas.isEmpty else { return }

        try await cola.write { db in
            var avance = AvanceCursor()
            for r in filas {
                let tienePendiente = try OperacionPendiente
                    .filter(Column("entidad") == "deposito" && Column("registroId") == r.uid)
                    .fetchCount(db) > 0
                if tienePendiente { avance.saltada(); continue }
                avance.aplicada(r.updatedAt)
                if r.deleted == true {
                    try DepositoFila.deleteOne(db, key: r.uid)
                    continue
                }
                let previo = try DepositoFila.fetchOne(db, key: r.uid)
                var fila = previo ?? DepositoFila(DepositoBancario(id: r.uid, fecha: "",
                                                                   periodo: "", monto: 0,
                                                                   cuenta: ""))
                fila.fecha = r.fecha ?? ""
                fila.periodo = r.periodo ?? ""
                // En céntimos, sin convertir. Ver `docs/ACUERDO-CON-EL-WEB.md` §1.
                fila.monto = Int((r.monto ?? 0).rounded())
                fila.cuenta = r.cuentaBanco ?? ""
                fila.referencia = r.referencia ?? ""
                fila.comprobantePath = r.comprobantePath
                fila.actualizadoEn = r.updatedAt
                fila.borrado = false
                try fila.save(db)
            }
            if let ultimo = avance.cursor {
                try db.execute(sql: """
                    insert into syncEstado (entidad, cursor) values ('deposito', ?)
                    on conflict(entidad) do update set cursor = excluded.cursor
                    """, arguments: [ultimo])
            }
        }
    }

    // MARK: - El banco (Plaid)

    /// **Solo de bajada**, y por eso más simple que las demás: no hay cola de
    /// salida que respetar (emparejar va directo al servidor), así que no hay
    /// filas que saltar ni huecos en el cursor.
    ///
    /// **Pagina hasta vaciar**, a diferencia del resto (500 por vuelta): al
    /// conectar llegan cientos de líneas de golpe, y la bandeja a medias
    /// enseñaría un «Sin apuntar» que no es.
    private func bajarBanco() async throws {
        struct ConexionRemota: Decodable {
            let uid: String
            let institucion: String?
            let estado: String?
            let error: String?
            let conectadaPor: String?
            let sincronizadaEn: String?
            let historial: String?
            let historiaDesde: String?
            let createdAt: String?
            let updatedAt: String?
            let logo: String?
            let color: String?
            enum CodingKeys: String, CodingKey {
                case uid, institucion, estado, error, historial, logo, color
                case conectadaPor   = "conectada_por"
                case sincronizadaEn = "sincronizada_en"
                case historiaDesde  = "historia_desde"
                case createdAt      = "created_at"
                case updatedAt      = "updated_at"
            }
        }
        struct CuentaRemota: Decodable {
            let uid: String
            let conexionUid: String?
            let nombre: String?
            let mascara: String?
            let tipo: String?
            let subtipo: String?
            let saldoActual: Int?
            let saldoDisponible: Int?
            let saldoLimite: Int?
            let saldoEn: String?
            let cuentaBancoTamio: String?
            let updatedAt: String?
            let deleted: Bool?
            enum CodingKeys: String, CodingKey {
                case uid, nombre, mascara, tipo, subtipo, deleted
                case conexionUid      = "conexion_uid"
                case saldoActual      = "saldo_actual"
                case saldoDisponible  = "saldo_disponible"
                case saldoLimite      = "saldo_limite"
                case saldoEn          = "saldo_en"
                case cuentaBancoTamio = "cuenta_banco_tamio"
                case updatedAt        = "updated_at"
            }
        }
        struct LineaRemota: Decodable {
            let uid: String
            let cuentaUid: String?
            let fecha: String?
            let monto: Int?
            let nombre: String?
            let comercio: String?
            let pendiente: Bool?
            let emparejadoTipo: String?
            let emparejadoUid: String?
            let emparejadoPor: String?
            let emparejadoEn: String?
            let comisionUid: String?
            let ignorado: Bool?
            let categoria: String?
            let categoriaDetalle: String?
            let logoUrl: String?
            let updatedAt: String?
            let deleted: Bool?
            enum CodingKeys: String, CodingKey {
                case uid, fecha, monto, nombre, comercio, pendiente, ignorado, deleted, categoria
                case categoriaDetalle = "categoria_detalle"
                case logoUrl        = "logo_url"
                case cuentaUid      = "cuenta_uid"
                case emparejadoTipo = "emparejado_tipo"
                case emparejadoUid  = "emparejado_uid"
                case emparejadoPor  = "emparejado_por"
                case emparejadoEn   = "emparejado_en"
                case comisionUid    = "comision_uid"
                case updatedAt      = "updated_at"
            }
        }

        /// Trae una tabla desde su cursor, de 500 en 500, y aplica cada página.
        ///
        /// **El cursor es la pareja (`updated_at`, `uid`), no solo la fecha.**
        /// El servidor escribe las líneas en lotes (hasta 500 por sentencia) y
        /// el emparejamiento toca decenas de una vez: todas las filas de una
        /// sentencia llevan el MISMO `updated_at`. Con `updated_at > cursor` a
        /// secas, una página que cortara un lote por la mitad dejaría la otra
        /// mitad fuera para siempre. Con la pareja, la página siguiente sigue
        /// justo donde se quedó, aunque la fecha se repita.
        func bajar<T: Decodable>(_ tabla: String, entidad: String,
                                 marca: @escaping (T) -> (String, String)?,
                                 aplicar: @escaping (Database, [T]) throws -> Void) async throws {
            while true {
                let cursor = try await cola.read { db in
                    try String.fetchOne(db, sql: "select cursor from syncEstado where entidad = ?",
                                        arguments: [entidad])
                }
                var consulta = supabase.from(tabla).select().eq("church_id", value: churchIdActivo)
                if let cursor, let corte = cursor.firstIndex(of: "|") {
                    let fecha = String(cursor[..<corte])
                    let uid = String(cursor[cursor.index(after: corte)...])
                    consulta = consulta.or(
                        "updated_at.gt.\"\(fecha)\",and(updated_at.eq.\"\(fecha)\",uid.gt.\"\(uid)\")")
                }
                let filas: [T] = try await consulta
                    .order("updated_at", ascending: true).order("uid", ascending: true)
                    .limit(500).execute().value
                guard !filas.isEmpty else { return }
                // La última de la página ES la mayor: van ordenadas por la pareja.
                let ultimo = filas.last.flatMap(marca).map { "\($0.0)|\($0.1)" }
                try await cola.write { db in
                    try aplicar(db, filas)
                    if let ultimo {
                        try db.execute(sql: """
                            insert into syncEstado (entidad, cursor) values (?, ?)
                            on conflict(entidad) do update set cursor = excluded.cursor
                            """, arguments: [entidad, ultimo])
                    }
                }
                if filas.count < 500 { return }
            }
        }

        try await bajar("banco_conexiones", entidad: "bancoConexion",
                        marca: { (r: ConexionRemota) in r.updatedAt.map { ($0, r.uid) } }) { db, filas in
            for r in filas {
                try BancoConexionFila(
                    id: r.uid, institucion: r.institucion ?? "", estado: r.estado ?? "activa",
                    error: r.error, conectadaPor: r.conectadaPor ?? "",
                    sincronizadaEn: r.sincronizadaEn, historial: r.historial ?? "trayendo",
                    historiaDesde: r.historiaDesde, creadaEn: r.createdAt,
                    actualizadoEn: r.updatedAt, logo: r.logo, color: r.color).save(db)
            }
        }
        try await bajar("banco_cuentas", entidad: "bancoCuenta",
                        marca: { (r: CuentaRemota) in r.updatedAt.map { ($0, r.uid) } }) { db, filas in
            for r in filas {
                if r.deleted == true { try BancoCuentaFila.deleteOne(db, key: r.uid); continue }
                try BancoCuentaFila(
                    id: r.uid, conexionId: r.conexionUid ?? "", nombre: r.nombre ?? "",
                    mascara: r.mascara ?? "", tipo: r.tipo ?? "", subtipo: r.subtipo ?? "",
                    saldoActual: r.saldoActual, saldoDisponible: r.saldoDisponible,
                    saldoLimite: r.saldoLimite, saldoEn: r.saldoEn,
                    cuentaTamio: r.cuentaBancoTamio, actualizadoEn: r.updatedAt).save(db)
            }
        }
        try await bajar("banco_movimientos", entidad: "bancoLinea",
                        marca: { (r: LineaRemota) in r.updatedAt.map { ($0, r.uid) } }) { db, filas in
            for r in filas {
                if r.deleted == true { try BancoLineaFila.deleteOne(db, key: r.uid); continue }
                try BancoLineaFila(
                    id: r.uid, cuentaId: r.cuentaUid ?? "", fecha: r.fecha ?? "",
                    monto: r.monto ?? 0, nombre: r.nombre ?? "", comercio: r.comercio ?? "",
                    pendiente: r.pendiente ?? false, emparejadoTipo: r.emparejadoTipo,
                    emparejadoId: r.emparejadoUid, emparejadoPor: r.emparejadoPor,
                    emparejadoEn: r.emparejadoEn, comisionId: r.comisionUid,
                    ignorado: r.ignorado ?? false, actualizadoEn: r.updatedAt,
                    categoria: r.categoria, categoriaDetalle: r.categoriaDetalle,
                    logoUrl: r.logoUrl).save(db)
            }
        }
    }

    // MARK: - Categorías de la iglesia

    private struct CategoriaRemota: Encodable {
        let uid: String
        let churchId: String
        let tipo: String
        let nombre: String
        let color: String
        let deleted: Bool

        enum CodingKeys: String, CodingKey {
            case uid, tipo, nombre, color, deleted
            case churchId = "church_id"
        }
    }

    private func subirCategoria(_ op: OperacionPendiente) async throws {
        guard let fila = try await cola.read({ db in
            try CategoriaCustomFila.fetchOne(db, key: op.registroId)
        }) else { return }

        let remoto = CategoriaRemota(uid: fila.id, churchId: churchIdActivo,
                                     tipo: fila.tipo, nombre: fila.nombre,
                                     color: fila.color, deleted: fila.borrado)
        try await supabase.from("categorias_custom")
            .upsert(remoto, onConflict: "uid").execute()
    }

    private struct CategoriaRemotaLeida: Decodable {
        let uid: String
        let tipo: String?
        let nombre: String?
        let color: String?
        let updatedAt: String?
        let deleted: Bool?

        enum CodingKeys: String, CodingKey {
            case uid, tipo, nombre, color, deleted
            case updatedAt = "updated_at"
        }
    }

    private func bajarCategorias() async throws {
        let cursor = try await cola.read { db in
            try String.fetchOne(db, sql: "select cursor from syncEstado where entidad = 'categoriaCustom'")
        }
        var consulta = supabase.from("categorias_custom").select()
            .eq("church_id", value: churchIdActivo)
        if let cursor { consulta = consulta.gt("updated_at", value: cursor) }
        let filas: [CategoriaRemotaLeida] = try await consulta
            .order("updated_at", ascending: true).limit(500).execute().value
        guard !filas.isEmpty else { return }

        try await cola.write { db in
            var avance = AvanceCursor()
            for r in filas {
                let tienePendiente = try OperacionPendiente
                    .filter(Column("entidad") == "categoriaCustom" && Column("registroId") == r.uid)
                    .fetchCount(db) > 0
                if tienePendiente { avance.saltada(); continue }
                avance.aplicada(r.updatedAt)
                if r.deleted == true {
                    // Se borra la fila local en vez de marcarla: nada apunta a
                    // una categoría por id —los movimientos guardan su nombre—,
                    // así que una fila muerta aquí no sirve de nada.
                    try CategoriaCustomFila.deleteOne(db, key: r.uid)
                    continue
                }
                try CategoriaCustomFila(
                    CategoriaCustom(id: r.uid,
                                    tipo: r.tipo == "ingreso" ? .ingreso : .gasto,
                                    nombre: r.nombre ?? "",
                                    color: r.color ?? ""),
                    actualizadoEn: r.updatedAt).save(db)
            }
            if let ultimo = avance.cursor {
                try db.execute(sql: """
                    insert into syncEstado (entidad, cursor) values ('categoriaCustom', ?)
                    on conflict(entidad) do update set cursor = excluded.cursor
                    """, arguments: [ultimo])
            }
        }
    }

    // MARK: - Importaciones de movimientos

    private struct ImportacionRemota: Encodable {
        let uid: String
        let churchId: String
        let archivo: String
        let movimientos: Int
        let creadaPor: String?
        let createdAt: String
        @NuloExplicito var deshechaEn: String?
        let deleted: Bool
        let ajusteApertura: Int?

        // Sin `creada_por_id`: lo pone el servidor con la sesión
        // (`importacion_fijar_autor`), diga lo que diga el cuerpo.
        enum CodingKeys: String, CodingKey {
            case uid, archivo, movimientos, deleted
            case churchId   = "church_id"
            case creadaPor  = "creada_por"
            case createdAt  = "created_at"
            case deshechaEn = "deshecha_en"
            case ajusteApertura = "ajuste_apertura"
        }

        /// `ajuste_apertura` solo va cuando lo hay: un servidor sin la
        /// migración del 31-oct rechazaría la fila entera por una columna que
        /// no conoce, y así lo que no toca la apertura sigue subiendo.
        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(uid, forKey: .uid)
            try c.encode(churchId, forKey: .churchId)
            try c.encode(archivo, forKey: .archivo)
            try c.encode(movimientos, forKey: .movimientos)
            try c.encodeIfPresent(creadaPor, forKey: .creadaPor)
            try c.encode(createdAt, forKey: .createdAt)
            try c.encode(_deshechaEn, forKey: .deshechaEn)
            try c.encode(deleted, forKey: .deleted)
            try c.encodeIfPresent(ajusteApertura, forKey: .ajusteApertura)
        }
    }

    /// Crear, deshacer y dar de baja son el mismo upsert: la fila entera, con
    /// su `deshecha_en` y su `deleted`. **Al deshacer, esta sube ANTES que las
    /// bajas de sus movimientos** (la cola va por orden de entrada): el
    /// servidor solo deja a un tesorero sin permiso de borrar dar de baja lo
    /// de una importación suya que ya conste deshecha.
    private func subirImportacion(_ op: OperacionPendiente) async throws {
        guard let fila = try await cola.read({ db in
            try ImportacionFila.fetchOne(db, key: op.registroId)
        }) else { return }
        let remoto = ImportacionRemota(uid: fila.id, churchId: churchIdActivo,
                                       archivo: fila.archivo, movimientos: fila.movimientos,
                                       creadaPor: fila.creadaPor, createdAt: fila.creadaEn,
                                       deshechaEn: fila.deshechaEn, deleted: fila.borrado,
                                       ajusteApertura: fila.ajusteApertura)
        try await supabase.from("importaciones")
            .upsert(remoto, onConflict: "uid").execute()
    }

    private struct ImportacionLeida: Decodable {
        let uid: String
        let archivo: String?
        let movimientos: Int?
        let creadaPor: String?
        let creadaPorId: String?
        let createdAt: String?
        let deshechaEn: String?
        let updatedAt: String?
        let deleted: Bool?
        let ajusteApertura: Int?

        enum CodingKeys: String, CodingKey {
            case uid, archivo, movimientos, deleted
            case creadaPor   = "creada_por"
            case creadaPorId = "creada_por_id"
            case createdAt   = "created_at"
            case deshechaEn  = "deshecha_en"
            case updatedAt   = "updated_at"
            case ajusteApertura = "ajuste_apertura"
        }
    }

    /// Como las categorías, más dos cosas: páginas hasta vaciar, y **sin la
    /// tabla en el servidor se salta sin error** (una app nueva contra un
    /// servidor sin la migración no puede quedarse con «no se pudo
    /// sincronizar» por esto).
    private func bajarImportaciones() async throws {
        while true {
            let cursor = try await cola.read { db in
                try String.fetchOne(db, sql: "select cursor from syncEstado where entidad = 'importacion'")
            }
            var consulta = supabase.from("importaciones").select()
                .eq("church_id", value: churchIdActivo)
            if let cursor { consulta = consulta.gt("updated_at", value: cursor) }
            let filas: [ImportacionLeida]
            do {
                filas = try await consulta.order("updated_at", ascending: true).limit(500).execute().value
            } catch let e as PostgrestError where e.code == "PGRST205" || e.code == "42P01" {
                return
            }
            guard !filas.isEmpty else { return }

            // Si todas las filas de la página tienen algo por subir, el cursor
            // no avanza: sin cortar aquí, la siguiente vuelta pediría la misma
            // página para siempre.
            let avanzo: Bool = try await cola.write { db in
                var avance = AvanceCursor()
                for r in filas {
                    let tienePendiente = try OperacionPendiente
                        .filter(Column("entidad") == "importacion" && Column("registroId") == r.uid)
                        .fetchCount(db) > 0
                    if tienePendiente { avance.saltada(); continue }
                    avance.aplicada(r.updatedAt)
                    try ImportacionFila(id: r.uid, archivo: r.archivo ?? "",
                                        movimientos: r.movimientos ?? 0,
                                        creadaPor: r.creadaPor, creadaPorId: r.creadaPorId,
                                        creadaEn: r.createdAt ?? r.updatedAt ?? "",
                                        deshechaEn: r.deshechaEn, actualizadoEn: r.updatedAt,
                                        borrado: r.deleted ?? false,
                                        ajusteApertura: r.ajusteApertura).save(db)
                }
                if let ultimo = avance.cursor {
                    try db.execute(sql: """
                        insert into syncEstado (entidad, cursor) values ('importacion', ?)
                        on conflict(entidad) do update set cursor = excluded.cursor
                        """, arguments: [ultimo])
                }
                return avance.cursor != nil
            }
            if filas.count < 500 || !avanzo { return }
        }
    }

    // MARK: - Fondos

    private struct FondoRemoto: Encodable {
        let uid: String
        let churchId: String
        let nombre: String
        let restringido: Bool
        @NuloExplicito var proposito: String?
        let saldoInicial: Int
        let orden: Int
        let activo: Bool
        let deleted: Bool

        enum CodingKeys: String, CodingKey {
            case uid, nombre, restringido, proposito, orden, activo, deleted
            case churchId     = "church_id"
            case saldoInicial = "saldo_inicial"
        }
    }

    private func subirFondo(_ op: OperacionPendiente) async throws {
        guard let f = try await cola.read({ db in try FondoFila.fetchOne(db, key: op.registroId) })
        else { return }
        try await supabase.from("fondos").upsert(
            FondoRemoto(uid: f.id, churchId: churchIdActivo, nombre: f.nombre,
                        restringido: f.restringido, proposito: f.proposito,
                        saldoInicial: f.saldoInicial, orden: f.orden, activo: f.activo,
                        deleted: f.borrado),
            onConflict: "uid").execute()
    }

    private struct FondoCategoriaRemota: Encodable {
        let uid: String
        let churchId: String
        let categoria: String
        let fondo: String
        let deleted: Bool

        enum CodingKeys: String, CodingKey {
            case uid, categoria, fondo, deleted
            case churchId = "church_id"
        }
    }

    /// El `uid` es la categoría (`fondo_categorias_uid_es_la_categoria`): se
    /// rehace con la iglesia de AHORA, por si la fila se escribió con otra.
    private func subirFondoCategoria(_ op: OperacionPendiente) async throws {
        guard let f = try await cola.read({ db in try FondoCategoriaFila.fetchOne(db, key: op.registroId) })
        else { return }
        try await supabase.from("fondo_categorias").upsert(
            FondoCategoriaRemota(uid: FondoCategoria.id(categoria: f.categoria, iglesia: churchIdActivo),
                                 churchId: churchIdActivo, categoria: f.categoria,
                                 fondo: f.fondo, deleted: f.borrado),
            onConflict: "uid").execute()
    }

    private struct TraspasoFondoRemoto: Encodable {
        let uid: String
        let churchId: String
        let fecha: String
        @NuloExplicito var deFondo: String?
        @NuloExplicito var aFondo: String?
        let monto: Int
        @NuloExplicito var motivo: String?
        @NuloExplicito var actaUid: String?
        @NuloExplicito var registradoPor: String?
        let deleted: Bool

        // Sin `registrado_por_id` ni `created_at`: los pone el servidor
        // (`traspaso_fijar_autor`) y no cambian.
        enum CodingKeys: String, CodingKey {
            case uid, fecha, monto, motivo, deleted
            case churchId      = "church_id"
            case deFondo       = "de_fondo"
            case aFondo        = "a_fondo"
            case actaUid       = "acta_uid"
            case registradoPor = "registrado_por"
        }
    }

    private func subirTraspasoFondo(_ op: OperacionPendiente) async throws {
        guard let t = try await cola.read({ db in try TraspasoFondoFila.fetchOne(db, key: op.registroId) })
        else { return }
        try await supabase.from("traspasos_fondo").upsert(
            TraspasoFondoRemoto(uid: t.id, churchId: churchIdActivo, fecha: t.fecha,
                                deFondo: t.deFondo, aFondo: t.aFondo, monto: t.monto,
                                motivo: t.motivo, actaUid: t.acta,
                                registradoPor: t.registradoPor, deleted: t.borrado),
            onConflict: "uid").execute()
    }

    private struct FondoLeido: Decodable {
        let uid: String
        let nombre: String?
        let restringido: Bool?
        let proposito: String?
        let saldoInicial: Int?
        let orden: Int?
        let activo: Bool?
        let updatedAt: String?
        let deleted: Bool?

        enum CodingKeys: String, CodingKey {
            case uid, nombre, restringido, proposito, orden, activo, deleted
            case saldoInicial = "saldo_inicial"
            case updatedAt    = "updated_at"
        }
    }

    private struct FondoCategoriaLeida: Decodable {
        let uid: String
        let categoria: String?
        let fondo: String?
        let updatedAt: String?
        let deleted: Bool?

        enum CodingKeys: String, CodingKey {
            case uid, categoria, fondo, deleted
            case updatedAt = "updated_at"
        }
    }

    private struct TraspasoFondoLeido: Decodable {
        let uid: String
        let fecha: String?
        let deFondo: String?
        let aFondo: String?
        let monto: Int?
        let motivo: String?
        let actaUid: String?
        let registradoPor: String?
        let registradoPorId: String?
        let createdAt: String?
        let updatedAt: String?
        let deleted: Bool?

        enum CodingKeys: String, CodingKey {
            case uid, fecha, monto, motivo, deleted
            case deFondo         = "de_fondo"
            case aFondo          = "a_fondo"
            case actaUid         = "acta_uid"
            case registradoPor   = "registrado_por"
            case registradoPorId = "registrado_por_id"
            case createdAt       = "created_at"
            case updatedAt       = "updated_at"
        }

        var local: TraspasoFondoFila {
            var t = TraspasoFondoFila(
                TraspasoFondo(id: uid, fecha: Date(), de: deFondo, a: aFondo, monto: monto ?? 0, motivo: motivo, acta: actaUid,
                              registradoPor: registradoPor, registradoPorId: registradoPorId, creadoEn: createdAt),
                actualizadoEn: updatedAt, borrado: deleted ?? false)
            t.fecha = String((fecha ?? "").prefix(10))
            return t
        }
    }

    /// Las tres tablas de fondos, cada una con su cursor, como las
    /// importaciones: páginas hasta vaciar y, **sin la tabla en el servidor,
    /// se salta sin error**. Las tres guardan la lápida (`borrado`) en vez de
    /// borrar la fila: los movimientos apuntan al fondo por id.
    private func bajarFondos() async throws {
        try await bajarPaginas("fondo", tabla: "fondos") { (r: FondoLeido) in
            (r.uid, r.updatedAt, { db in
                try FondoFila(Fondo(id: r.uid, nombre: r.nombre ?? "", restringido: r.restringido ?? false,
                                    proposito: r.proposito, saldoInicial: r.saldoInicial ?? 0,
                                    orden: r.orden ?? 0, activo: r.activo ?? true),
                              actualizadoEn: r.updatedAt, borrado: r.deleted ?? false).save(db)
            })
        }
        try await bajarPaginas("fondoCategoria", tabla: "fondo_categorias") { (r: FondoCategoriaLeida) in
            // La fila local lleva el mismo `uid` que el servidor, que es la
            // categoría: ligarla en este aparato reescribe esta misma.
            (r.uid, r.updatedAt, { db in
                try FondoCategoriaFila(id: r.uid, categoria: r.categoria ?? "", fondo: r.fondo ?? "",
                                       actualizadoEn: r.updatedAt, borrado: r.deleted ?? false).save(db)
            })
        }
        try await bajarPaginas("traspasoFondo", tabla: "traspasos_fondo") { (r: TraspasoFondoLeido) in
            (r.uid, r.updatedAt, { db in
                try r.local.save(db)
            })
        }
    }

    // MARK: - QuickBooks

    private struct MapeoQBRemoto: Encodable {
        let uid: String
        let churchId: String
        let tipo: String
        let origen: String
        let cuentaQb: String
        let sugerida: Bool
        let deleted: Bool

        enum CodingKeys: String, CodingKey {
            case uid, tipo, origen, sugerida, deleted
            case churchId = "church_id"
            case cuentaQb = "cuenta_qb"
        }
    }

    /// El `uid` es la cosa (`quickbooks_mapeo_uid_es_la_cosa`): se rehace con
    /// la iglesia de AHORA, como el de `fondo_categorias`.
    private func subirMapeoQB(_ op: OperacionPendiente) async throws {
        guard let f = try await cola.read({ db in try MapeoQBFila.fetchOne(db, key: op.registroId) }),
              let tipo = TipoMapeoQB(rawValue: f.tipo) else { return }
        try await supabase.from("quickbooks_mapeo").upsert(
            MapeoQBRemoto(uid: MapeoQB.uid(tipo: tipo, origen: f.origen, iglesia: churchIdActivo),
                          churchId: churchIdActivo, tipo: f.tipo, origen: f.origen,
                          cuentaQb: f.cuenta, sugerida: f.sugerida, deleted: f.borrado),
            onConflict: "uid").execute()
    }

    private struct ExportacionContableRemota: Encodable {
        let uid: String
        let churchId: String
        let desde: String
        let hasta: String
        let forma: String
        let movimientos: Int
        let asientos: Int
        @NuloExplicito var archivo: String?
        @NuloExplicito var creadaPor: String?
        @NuloExplicito var cambiosVistosEn: String?
        let deleted: Bool

        // Sin `creada_por_id` ni `created_at`: los pone el servidor.
        enum CodingKeys: String, CodingKey {
            case uid, desde, hasta, forma, movimientos, asientos, archivo, deleted
            case churchId        = "church_id"
            case creadaPor       = "creada_por"
            case cambiosVistosEn = "cambios_vistos_en"
        }
    }

    private func subirExportacionContable(_ op: OperacionPendiente) async throws {
        guard let e = try await cola.read({ db in try ExportacionContableFila.fetchOne(db, key: op.registroId) })
        else { return }
        try await supabase.from("exportaciones_contables").upsert(
            ExportacionContableRemota(uid: e.id, churchId: churchIdActivo, desde: e.desde, hasta: e.hasta,
                                      forma: e.forma, movimientos: e.movimientos, asientos: e.asientos,
                                      archivo: e.archivo, creadaPor: e.creadaPor,
                                      cambiosVistosEn: e.cambiosVistosEn, deleted: e.borrado),
            onConflict: "uid").execute()
    }

    private struct MapeoQBLeido: Decodable {
        let uid: String
        let tipo: String?
        let origen: String?
        let cuentaQb: String?
        let sugerida: Bool?
        let updatedAt: String?
        let deleted: Bool?

        enum CodingKeys: String, CodingKey {
            case uid, tipo, origen, sugerida, deleted
            case cuentaQb  = "cuenta_qb"
            case updatedAt = "updated_at"
        }
    }

    private struct ExportacionContableLeida: Decodable {
        let uid: String
        let desde: String?
        let hasta: String?
        let forma: String?
        let movimientos: Int?
        let asientos: Int?
        let archivo: String?
        let creadaPor: String?
        let creadaPorId: String?
        let cambiosVistosEn: String?
        let createdAt: String?
        let updatedAt: String?
        let deleted: Bool?

        enum CodingKeys: String, CodingKey {
            case uid, desde, hasta, forma, movimientos, asientos, archivo, deleted
            case creadaPor       = "creada_por"
            case creadaPorId     = "creada_por_id"
            case cambiosVistosEn = "cambios_vistos_en"
            case createdAt       = "created_at"
            case updatedAt       = "updated_at"
        }
    }

    /// El mapeo y lo exportado, con su cursor cada uno. A la secretaria el
    /// servidor no le da filas (decisión 2.c): baja cero y no pasa nada.
    private func bajarQuickBooks() async throws {
        try await bajarPaginas("mapeoQB", tabla: "quickbooks_mapeo") { (r: MapeoQBLeido) in
            (r.uid, r.updatedAt, { db in
                try MapeoQBFila(id: r.uid, tipo: r.tipo ?? "", origen: r.origen ?? "", cuenta: r.cuentaQb ?? "",
                                sugerida: r.sugerida ?? true, actualizadoEn: r.updatedAt,
                                borrado: r.deleted ?? false).save(db)
            })
        }
        try await bajarPaginas("exportacionContable", tabla: "exportaciones_contables") { (r: ExportacionContableLeida) in
            (r.uid, r.updatedAt, { db in
                try ExportacionContableFila(
                    ExportacionContable(id: r.uid, desde: r.desde ?? "", hasta: r.hasta ?? "",
                                        forma: FormaExportacion(rawValue: r.forma ?? "") ?? .resumen,
                                        movimientos: r.movimientos ?? 0, asientos: r.asientos ?? 0,
                                        archivo: r.archivo, creadaPor: r.creadaPor, creadaPorId: r.creadaPorId,
                                        creadaEn: r.createdAt, cambiosVistosEn: r.cambiosVistosEn),
                    actualizadoEn: r.updatedAt, borrado: r.deleted ?? false).save(db)
            })
        }
    }

    // MARK: - Presupuesto

    private struct PresupuestoRemoto: Encodable {
        let uid: String
        let churchId: String
        let anio: Int
        let estado: String
        @NuloExplicito var aprobadoEn: String?
        @NuloExplicito var actaUid: String?
        @NuloExplicito var aprobadoPor: String?
        @NuloExplicito var notas: String?
        @NuloExplicito var aprobadoLineas: [LineaPresupuesto]?
        let deleted: Bool

        enum CodingKeys: String, CodingKey {
            case uid, anio, estado, notas, deleted
            case churchId       = "church_id"
            case aprobadoEn     = "aprobado_en"
            case actaUid        = "acta_uid"
            case aprobadoPor    = "aprobado_por"
            case aprobadoLineas = "aprobado_lineas"
        }
    }

    /// El `uid` es el año (`presupuestos_uid_es_el_anio`): se rehace con la
    /// iglesia de AHORA. Aprobar o reabrir lo frena el servidor si no es el
    /// administrador (42501): la operación se queda en la cola y lo dice.
    private func subirPresupuesto(_ op: OperacionPendiente) async throws {
        guard let f = try await cola.read({ db in try PresupuestoFila.fetchOne(db, key: op.registroId) }) else { return }
        let p = f.presupuesto
        try await supabase.from("presupuestos").upsert(
            PresupuestoRemoto(uid: Presupuesto.uid(anio: p.anio, iglesia: churchIdActivo), churchId: churchIdActivo,
                              anio: p.anio, estado: p.estado.rawValue, aprobadoEn: p.aprobadoEn, actaUid: p.acta,
                              aprobadoPor: p.aprobadoPor, notas: p.notas, aprobadoLineas: p.aprobadoLineas,
                              deleted: f.borrado),
            onConflict: "uid").execute()
    }

    private struct PresupuestoLineaRemota: Encodable {
        let uid: String
        let churchId: String
        let presupuestoUid: String
        let tipo: String
        let categoria: String
        @NuloExplicito var fondo: String?
        let montoAnual: Int
        @NuloExplicito var meses: [Int]?
        let orden: Int
        let deleted: Bool

        enum CodingKeys: String, CodingKey {
            case uid, tipo, categoria, fondo, meses, orden, deleted
            case churchId       = "church_id"
            case presupuestoUid = "presupuesto_uid"
            case montoAnual     = "monto_anual"
        }
    }

    private func subirPresupuestoLinea(_ op: OperacionPendiente) async throws {
        guard let f = try await cola.read({ db in try PresupuestoLineaFila.fetchOne(db, key: op.registroId) }) else { return }
        let l = f.linea
        try await supabase.from("presupuesto_lineas").upsert(
            PresupuestoLineaRemota(uid: f.id, churchId: churchIdActivo, presupuestoUid: f.presupuestoId,
                                   tipo: l.tipo, categoria: l.categoria, fondo: l.fondo, montoAnual: l.montoAnual,
                                   meses: l.meses, orden: l.orden, deleted: f.borrado),
            onConflict: "uid").execute()
    }

    private struct PresupuestoAvisoRemoto: Encodable {
        let uid: String
        let churchId: String
        let mes: String
        let categoria: String
        let deleted: Bool
        enum CodingKeys: String, CodingKey {
            case uid, mes, categoria, deleted
            case churchId = "church_id"
        }
    }

    private func subirPresupuestoAviso(_ op: OperacionPendiente) async throws {
        guard let f = try await cola.read({ db in try PresupuestoAvisoFila.fetchOne(db, key: op.registroId) }) else { return }
        try await supabase.from("presupuesto_avisos").upsert(
            PresupuestoAvisoRemoto(uid: "\(churchIdActivo):\(f.mes):\(f.categoria)", churchId: churchIdActivo,
                                   mes: f.mes, categoria: f.categoria, deleted: f.borrado),
            onConflict: "uid").execute()
    }

    private struct PresupuestoLeido: Decodable {
        let uid: String
        let anio: Int?
        let estado: String?
        let aprobadoEn: String?
        let actaUid: String?
        let aprobadoPor: String?
        let notas: String?
        let aprobadoLineas: [LineaPresupuesto]?
        let updatedAt: String?
        let deleted: Bool?
        enum CodingKeys: String, CodingKey {
            case uid, anio, estado, notas, deleted
            case aprobadoEn     = "aprobado_en"
            case actaUid        = "acta_uid"
            case aprobadoPor    = "aprobado_por"
            case aprobadoLineas = "aprobado_lineas"
            case updatedAt      = "updated_at"
        }
    }

    private struct PresupuestoLineaLeida: Decodable {
        let uid: String
        let presupuestoUid: String?
        let tipo: String?
        let categoria: String?
        let fondo: String?
        let montoAnual: Int?
        let meses: [Int]?
        let orden: Int?
        let updatedAt: String?
        let deleted: Bool?
        enum CodingKeys: String, CodingKey {
            case uid, tipo, categoria, fondo, meses, orden, deleted
            case presupuestoUid = "presupuesto_uid"
            case montoAnual     = "monto_anual"
            case updatedAt      = "updated_at"
        }
    }

    private struct PresupuestoAvisoLeido: Decodable {
        let uid: String
        let mes: String?
        let categoria: String?
        let updatedAt: String?
        let deleted: Bool?
        enum CodingKeys: String, CodingKey {
            case uid, mes, categoria, deleted
            case updatedAt = "updated_at"
        }
    }

    private func bajarPresupuesto() async throws {
        try await bajarPaginas("presupuesto", tabla: "presupuestos") { (r: PresupuestoLeido) in
            (r.uid, r.updatedAt, { db in
                try PresupuestoFila(Presupuesto(id: r.uid, anio: r.anio ?? 0,
                                                estado: EstadoPresupuesto(rawValue: r.estado ?? "") ?? .borrador,
                                                aprobadoEn: r.aprobadoEn, acta: r.actaUid, aprobadoPor: r.aprobadoPor,
                                                notas: r.notas, aprobadoLineas: r.aprobadoLineas),
                                    actualizadoEn: r.updatedAt, borrado: r.deleted ?? false).save(db)
            })
        }
        try await bajarPaginas("presupuestoLinea", tabla: "presupuesto_lineas") { (r: PresupuestoLineaLeida) in
            (r.uid, r.updatedAt, { db in
                var l = LineaPresupuesto(id: r.uid, tipo: r.tipo == "ingreso" ? .ingreso : .gasto,
                                         categoria: r.categoria ?? "", fondo: r.fondo,
                                         montoAnual: r.montoAnual ?? 0, orden: r.orden ?? 0)
                l.meses = r.meses
                try PresupuestoLineaFila(l, presupuestoId: r.presupuestoUid ?? "", actualizadoEn: r.updatedAt,
                                         borrado: r.deleted ?? false).save(db)
            })
        }
        try await bajarPaginas("presupuestoAviso", tabla: "presupuesto_avisos") { (r: PresupuestoAvisoLeido) in
            (r.uid, r.updatedAt, { db in
                try PresupuestoAvisoFila(id: r.uid, mes: r.mes ?? "", categoria: r.categoria ?? "",
                                         actualizadoEn: r.updatedAt, borrado: r.deleted ?? false).save(db)
            })
        }
    }

    /// Una bajada por cursor de una tabla de la iglesia, con las reglas de
    /// todas: lo que tiene algo por subir no se pisa y planta el cursor (ver
    /// `AvanceCursor`), y sin la tabla en el servidor se calla. `leer` da de
    /// cada fila su uid, su `updated_at` y cómo guardarla.
    private func bajarPaginas<Fila: Decodable>(
        _ entidad: String, tabla: String,
        leer: @escaping (Fila) -> (uid: String, updatedAt: String?, guardar: (Database) throws -> Void)
    ) async throws {
        while true {
            let cursor = try await cola.read { db in
                try String.fetchOne(db, sql: "select cursor from syncEstado where entidad = ?",
                                    arguments: [entidad])
            }
            var consulta = supabase.from(tabla).select().eq("church_id", value: churchIdActivo)
            if let cursor { consulta = consulta.gt("updated_at", value: cursor) }
            let filas: [Fila]
            do {
                filas = try await consulta.order("updated_at", ascending: true).limit(500).execute().value
            } catch let e as PostgrestError where e.code == "PGRST205" || e.code == "42P01" {
                return
            }
            guard !filas.isEmpty else { return }

            let avanzo: Bool = try await cola.write { db in
                var avance = AvanceCursor()
                for r in filas {
                    let fila = leer(r)
                    let tienePendiente = try OperacionPendiente
                        .filter(Column("entidad") == entidad && Column("registroId") == fila.uid)
                        .fetchCount(db) > 0
                    if tienePendiente { avance.saltada(); continue }
                    avance.aplicada(fila.updatedAt)
                    try fila.guardar(db)
                }
                if let ultimo = avance.cursor {
                    try db.execute(sql: """
                        insert into syncEstado (entidad, cursor) values (?, ?)
                        on conflict(entidad) do update set cursor = excluded.cursor
                        """, arguments: [entidad, ultimo])
                }
                return avance.cursor != nil
            }
            if filas.count < 500 || !avanzo { return }
        }
    }

    // MARK: - Movimientos recurrentes

    /// La DEFINICIÓN, no los movimientos que genera: esos suben como cualquier
    /// otro movimiento, con su `recurrente_uid` a cuestas.
    ///
    /// Que la definición viaje es lo que permite que la renta se registre sola
    /// en el iPad del pastor aunque se creara en el iPhone del tesorero. Y es
    /// justo lo que no pasaba: `repiteMensual` era una columna local que no
    /// tenía a dónde ir.
    private struct RecurrenteRemoto: Encodable {
        let uid: String
        let churchId: String
        let tipo: String
        let categoria: String
        @NuloExplicito var subcategoria: String?
        @NuloExplicito var concepto: String?
        let monto: Double
        let metodoPago: String
        @NuloExplicito var beneficiario: String?
        @NuloExplicito var beneficiarioRfc: String?
        let dia: Int
        let mesInicio: String
        let ultimoMesGenerado: String?
        let activo: Bool
        let deleted: Bool
        /// Null = el General. Con `@NuloExplicito`: volver al General tiene que
        /// borrar el fondo en el servidor, no dejarlo como estaba.
        @NuloExplicito var fondo: String?

        enum CodingKeys: String, CodingKey {
            case uid, tipo, categoria, subcategoria, concepto, monto, dia, activo, deleted, fondo
            case churchId          = "church_id"
            case metodoPago        = "metodo_pago"
            case beneficiario
            case beneficiarioRfc   = "beneficiario_rfc"
            case mesInicio         = "mes_inicio"
            case ultimoMesGenerado = "ultimo_mes_generado"
        }
    }

    private func subirRecurrente(_ op: OperacionPendiente) async throws {
        guard let fila = try await cola.read({ db in
            try MovimientoRecurrenteFila.fetchOne(db, key: op.registroId)
        }) else { return }

        let remoto = RecurrenteRemoto(
            uid: fila.id, churchId: churchIdActivo, tipo: fila.tipo,
            categoria: fila.categoria, subcategoria: fila.subcategoria,
            concepto: fila.nota,
            // En CÉNTIMOS, como `transactions.monto` y como la fila local.
            // Decía «en pesos» y dividía: ver `docs/ACUERDO-CON-EL-WEB.md` §1.
            monto: Double(fila.monto),
            metodoPago: fila.metodo, beneficiario: fila.pagadoA,
            beneficiarioRfc: fila.rfc, dia: fila.dia,
            mesInicio: fila.mesInicio, ultimoMesGenerado: fila.ultimoMesGenerado,
            activo: fila.activo, deleted: fila.borrado, fondo: fila.fondo)
        try await supabase.from("movimientos_recurrentes")
            .upsert(remoto, onConflict: "uid").execute()
    }

    private struct RecurrenteRemotoLeido: Decodable {
        let uid: String
        let tipo: String?
        let categoria: String?
        let subcategoria: String?
        let concepto: String?
        let monto: Double?
        let metodoPago: String?
        let beneficiario: String?
        let beneficiarioRfc: String?
        let dia: Int?
        let mesInicio: String?
        let ultimoMesGenerado: String?
        let activo: Bool?
        let fondo: String?
        let updatedAt: String?
        let deleted: Bool?

        enum CodingKeys: String, CodingKey {
            case uid, tipo, categoria, subcategoria, concepto, monto, dia, activo, deleted, fondo
            case metodoPago        = "metodo_pago"
            case beneficiario
            case beneficiarioRfc   = "beneficiario_rfc"
            case mesInicio         = "mes_inicio"
            case ultimoMesGenerado = "ultimo_mes_generado"
            case updatedAt         = "updated_at"
        }
    }

    private func bajarRecurrentes() async throws {
        let cursor = try await cola.read { db in
            try String.fetchOne(db, sql: "select cursor from syncEstado where entidad = 'movimientoRecurrente'")
        }
        var consulta = supabase.from("movimientos_recurrentes").select()
            .eq("church_id", value: churchIdActivo)
        if let cursor { consulta = consulta.gt("updated_at", value: cursor) }
        let filas: [RecurrenteRemotoLeido] = try await consulta
            .order("updated_at", ascending: true).limit(500).execute().value
        guard !filas.isEmpty else { return }

        try await cola.write { db in
            var avance = AvanceCursor()
            for r in filas {
                let tienePendiente = try OperacionPendiente
                    .filter(Column("entidad") == "movimientoRecurrente" && Column("registroId") == r.uid)
                    .fetchCount(db) > 0
                if tienePendiente { avance.saltada(); continue }
                avance.aplicada(r.updatedAt)
                // Borrado LÓGICO, al revés que las categorías: aquí sí hay
                // quien apunte a la definición por id —los movimientos que
                // generó— y borrar la fila dejaría ese vínculo colgando.
                guard let mesInicio = r.mesInicio else { continue }
                let def = MovimientoRecurrente(
                    id: r.uid,
                    tipo: r.tipo == "ingreso" ? .ingreso : .gasto,
                    categoria: r.categoria ?? "",
                    subcategoria: r.subcategoria,
                    nota: r.concepto,
                    // En céntimos, sin convertir. Ver `docs/ACUERDO-CON-EL-WEB.md` §1.
                    monto: Int((r.monto ?? 0).rounded()),
                    metodo: r.metodoPago ?? "Efectivo",
                    pagadoA: r.beneficiario,
                    rfc: r.beneficiarioRfc,
                    dia: r.dia ?? 1,
                    mesInicio: mesInicio,
                    ultimoMesGenerado: r.ultimoMesGenerado,
                    activo: r.activo ?? true,
                    fondo: r.fondo)
                try MovimientoRecurrenteFila(def, actualizadoEn: r.updatedAt,
                                             borrado: r.deleted ?? false).save(db)
            }
            if let ultimo = avance.cursor {
                try db.execute(sql: """
                    insert into syncEstado (entidad, cursor) values ('movimientoRecurrente', ?)
                    on conflict(entidad) do update set cursor = excluded.cursor
                    """, arguments: [ultimo])
            }
        }
    }
}

// MARK: - Fila remota

private extension MotorSincronizacion {
    /// Lo que devuelve `transactions`, en crudo.
    struct FilaRemota: Decodable {
        let uid: String
        let memberUid: String?
        let tipo: String?
        let categoria: String?
        let subcategoria: String?
        let concepto: String?
        let fecha: String?
        let monto: Double?
        let metodoPago: String?
        let beneficiario: String?
        let beneficiarioRfc: String?
        let comprobantePath: String?
        let aportanteNombre: String?
        let emitirConstancia: Int?
        let notas: String?
        let estado: String?
        let registradoPor: String?
        let folio: String?
        let folioSeq: Int?
        let recurrenteUid: String?
        let importacion: String?
        let fondo: String?
        let updatedAt: String?
        let deleted: Bool?

        enum CodingKeys: String, CodingKey {
            case uid, tipo, categoria, subcategoria, concepto, fecha, monto
            case notas, estado, folio, deleted, beneficiario, importacion, fondo
            case recurrenteUid     = "recurrente_uid"
            case memberUid         = "member_uid"
            case metodoPago        = "metodo_pago"
            case beneficiarioRfc   = "beneficiario_rfc"
            case comprobantePath   = "comprobante_path"
            case aportanteNombre   = "aportante_nombre"
            case emitirConstancia  = "emitir_constancia"
            case registradoPor     = "registrado_por"
            case folioSeq          = "folio_seq"
            case updatedAt         = "updated_at"
        }

        var fila: MovimientoFila {
            let esIngreso = tipo == "ingreso"
            let nombre = aportanteNombre
            let fechaDate = Fechas.desdeTexto(fecha) ?? Date()
            let hf = DateFormatter()
            hf.locale = Locale(identifier: "en_US_POSIX")
            hf.dateFormat = "HH:mm"
            let cat = categoria ?? ""

            return MovimientoFila(
                id: uid,
                tipo: esIngreso ? "ingreso" : "gasto",
                categoria: cat,
                subcategoria: subcategoria,
                persona: esIngreso ? nombre : beneficiario,
                folio: folio ?? String(folioSeq ?? 0),
                folioSeq: folioSeq,
                metodo: metodoPago ?? "Efectivo",
                // En céntimos, sin convertir. Ver `docs/ACUERDO-CON-EL-WEB.md` §1.
                monto: Int((monto ?? 0).rounded()),
                hora: hf.string(from: fechaDate),
                fecha: fechaDate.timeIntervalSince1970,
                registradoPor: registradoPor ?? "",
                miembro: nombre,
                memberUid: memberUid,
                aportanteNombre: aportanteNombre,
                categoriaCompleta: subcategoria.map { "\(cat) · \($0)" } ?? cat,
                nota: concepto,
                sinDepositar: esIngreso,
                comprobante: comprobantePath,
                pagadoA: beneficiario,
                rfc: beneficiarioRfc,
                notasAuditoria: notas,
                estadoRevision: estado ?? "aprobado",
                incluidoEnCorte: false,
                darConstanciaAnual: (emitirConstancia ?? 0) != 0,
                // Igual que en el repositorio remoto: se deriva del vínculo con
                // la serie. En `false` fijo, cada bajada borraba la marca de
                // recurrente de un movimiento que sí lo era.
                repiteMensual: recurrenteUid != nil,
                recurrenteId: recurrenteUid,
                importacion: importacion,
                fondo: fondo,
                actualizadoEn: updatedAt,
                folioProvisional: false,
                borrado: deleted ?? false
            )
        }
    }
}

private extension MovimientoFila {
    /// El folio provisional se enseña con "P-" delante, pero eso es adorno de
    /// pantalla: lo que se manda al servidor no lo lleva.
    var movimientoSinPrefijo: Movimiento {
        var m = movimiento
        m.folio = folio
        return m
    }

    init(id: String, tipo: String, categoria: String, subcategoria: String?,
         persona: String?, folio: String, folioSeq: Int?, metodo: String, monto: Int,
         hora: String, fecha: Double, registradoPor: String, miembro: String?,
         memberUid: String?, aportanteNombre: String?, categoriaCompleta: String,
         nota: String?, sinDepositar: Bool, comprobante: String?, pagadoA: String?,
         rfc: String?, notasAuditoria: String?, estadoRevision: String,
         incluidoEnCorte: Bool, darConstanciaAnual: Bool, repiteMensual: Bool,
         recurrenteId: String? = nil, importacion: String? = nil, fondo: String? = nil,
         actualizadoEn: String?, folioProvisional: Bool, borrado: Bool) {
        self.id = id; self.tipo = tipo; self.categoria = categoria
        self.subcategoria = subcategoria; self.persona = persona; self.folio = folio
        self.folioSeq = folioSeq; self.metodo = metodo; self.monto = monto
        self.hora = hora; self.fecha = fecha; self.registradoPor = registradoPor
        self.miembro = miembro; self.memberUid = memberUid
        self.aportanteNombre = aportanteNombre; self.categoriaCompleta = categoriaCompleta
        self.nota = nota; self.sinDepositar = sinDepositar; self.comprobante = comprobante
        self.pagadoA = pagadoA; self.rfc = rfc; self.notasAuditoria = notasAuditoria
        self.estadoRevision = estadoRevision; self.incluidoEnCorte = incluidoEnCorte
        self.darConstanciaAnual = darConstanciaAnual; self.repiteMensual = repiteMensual
        self.recurrenteId = recurrenteId; self.importacion = importacion; self.fondo = fondo
        self.actualizadoEn = actualizadoEn; self.folioProvisional = folioProvisional
        self.borrado = borrado
    }
}
