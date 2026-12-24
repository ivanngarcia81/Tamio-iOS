import Foundation
import Observation
import GRDB

@Observable
final class MovimientosViewModel {
    private let repo: MovimientosRepository

    var tipo: TipoMovimiento {
        didSet {
            guard tipo != oldValue else { return }
            // Los filtros son del tipo que se estaba viendo: "Sin depositar"
            // no significa nada en Gastos, y una categoría de gasto no existe
            // entre los ingresos. Arrastrarlos dejaba la lista vacía sin que
            // se viera por qué.
            filtroCategoria = nil
            soloSinDepositar = false
            soloPendientes = false
            Task { await cargar() }
        }
    }
    private(set) var items: [Movimiento] = []
    var seleccionId: String?
    /// Último fallo del repositorio. Antes `cargar()` usaba `try?` y devolvía
    /// una lista vacía: si RLS negaba el acceso o se caía la red, la pantalla
    /// se quedaba en blanco sin decir por qué, que es el fallo más difícil de
    /// diagnosticar. Ahora el mensaje sube a la vista.
    private(set) var error: String?
    private(set) var cargando = false

    // Filtros de la lista.
    var busqueda = ""
    var filtroCategoria: String? = nil
    /// **El fondo** (F12): nil = todos, "" = el Fondo general, si no el `id`.
    /// No se borra al cambiar de tipo: un fondo es de ingresos y de gastos.
    var filtroFondo: String? = nil
    /// Estado propio del ingreso: aún no entró en un corte.
    var soloSinDepositar = false
    /// Estado propio del gasto: se marcó para que alguien lo revise.
    var soloPendientes = false
    /// Mes que se está viendo, normalizado al día 1; `nil` = todos los meses.
    /// Antes no existía: la lista traía TODO el historial mientras la barra y
    /// el chip anunciaban el mes en curso, así que el total del pie era el de
    /// siempre y no el del mes que se decía estar viendo.
    var mes: Date? = Fechas.inicioDeMes(ModoRevision.hoy)
    /// **Un periodo libre, el del Mac** (Semana, Mes o Año con ‹ ›). Puesto,
    /// manda sobre `mes`; el iPhone y el iPad no lo ponen y siguen con `mes`.
    /// Antes el selector del Mac no hacía nada y no había forma de ver otro
    /// mes que el en curso (18-oct).
    var intervalo: DateInterval? = nil

    /// Las definiciones recurrentes VIVAS del tipo que se está viendo. Van
    /// aquí y no en una pantalla aparte porque es donde están en la app web, y
    /// porque el sitio donde se mira lo que se gasta es el sitio donde se
    /// entiende qué se va a volver a gastar.
    private(set) var recurrentes: [MovimientoRecurrente] = []

    init(tipo: TipoMovimiento, repo: MovimientosRepository = repositorioMovimientos()) {
        self.tipo = tipo
        self.repo = repo
    }

    @MainActor
    func cargar() async {
        cargando = true
        do {
            items = try await repo.lista(tipo: tipo)
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        // Solo las activas: una serie parada ya no se va a repetir, así que
        // anunciarla en "lo que viene cada mes" sería mentir. Su historial
        // sigue en la lista de movimientos, que es donde le toca.
        recurrentes = ((try? await repositorioRecurrentes().lista()) ?? [])
            .filter { $0.tipo == tipo && $0.activo }
            .sorted { $0.dia < $1.dia }
        cargando = false
        ajustarMes()
        if seleccionId == nil || !items.contains(where: { $0.id == seleccionId }) {
            seleccionId = itemsFiltrados.first?.id
        }
    }

    // MARK: - CRUD (todo pasa por el repositorio → el motor solo cambia la impl)

    @MainActor func crear(_ m: Movimiento) async {
        let conSerie = await enlazarSerie(m)
        await ejecutar { try await self.repo.crear(conSerie) }
        irAlMesDe(conSerie)
        await cargar()
        seleccionId = conSerie.id
    }

    @MainActor func actualizar(_ m: Movimiento) async {
        let conSerie = await enlazarSerie(m)
        await ejecutar { try await self.repo.actualizar(conSerie) }
        irAlMesDe(conSerie)
        await cargar()
        seleccionId = conSerie.id
    }

    /// Cambia el importe, el día o el concepto de una serie. **Solo afecta a
    /// los meses que se generen de aquí en adelante**: los ya registrados
    /// están contados en cierres pasados y reescribirlos los descuadraría.
    @MainActor func guardarSerie(_ r: MovimientoRecurrente) async {
        try? await repositorioRecurrentes().actualizar(r)
        await cargar()
    }

    /// **Parar, no borrar.** La serie deja de generar meses y su historial se
    /// queda donde está. Es lo que hace falta cuando un contrato acaba o cuando
    /// la renta sube y hay que crear otra.
    @MainActor func pararSerie(_ r: MovimientoRecurrente) async {
        var parada = r
        parada.activo = false
        await guardarSerie(parada)
    }

    /// **El interruptor "se repite cada mes" crea la regla.** Antes guardaba un
    /// booleano que no generaba nada y que además se borraba solo al
    /// sincronizar: la app decía que el gasto se repetía y el mes siguiente no
    /// aparecía, así que el tesorero acababa capturándolo a mano igual.
    ///
    /// Encenderlo crea la definición; apagarlo la **para**, no la borra: los
    /// meses que ya generó están registrados y contados, y hacerlos desaparecer
    /// descuadraría cierres pasados.
    private func enlazarSerie(_ m: Movimiento) async -> Movimiento {
        let repoRec = repositorioRecurrentes()

        if m.repiteMensual, m.recurrenteId == nil {
            let def = MaterializadorRecurrentes.definicion(desde: m)
            guard (try? await repoRec.crear(def)) != nil else { return m }
            var enlazado = m
            enlazado.recurrenteId = def.id
            return enlazado
        }

        if !m.repiteMensual, let serie = m.recurrenteId {
            if var def = try? await repoRec.lista().first(where: { $0.id == serie }), def.activo {
                def.activo = false
                try? await repoRec.actualizar(def)
            }
            var suelto = m
            // El movimiento conserva de qué serie salió: es su procedencia, y
            // borrarla dejaría un registro automático sin explicación en el
            // rastro de auditoría.
            suelto.repiteMensual = false
            return suelto
        }

        return m
    }

    /// Capturar (o refechar) un movimiento en un mes distinto del que se está
    /// viendo lo dejaría fuera del filtro: se guarda bien y aun así desaparece
    /// de la lista, que es indistinguible de que no se haya guardado. La vista
    /// se mueve al mes del movimiento. Si se estaban viendo todos los meses no
    /// hay nada que mover.
    private func irAlMesDe(_ m: Movimiento) {
        guard mes != nil else { return }
        mes = Fechas.inicioDeMes(m.fecha)
    }

    @MainActor func eliminar(_ m: Movimiento) async {
        await ejecutar { try await self.repo.eliminar(id: m.id) }
        if seleccionId == m.id { seleccionId = nil }
        await cargar()
    }

    /// Una escritura que falla en silencio hace creer que el registro se
    /// guardó. Se recoge el error para que la vista pueda avisar.
    @MainActor
    private func ejecutar(_ operacion: () async throws -> Void) async {
        do { try await operacion(); error = nil }
        catch { self.error = error.localizedDescription }
    }

    @MainActor func descartarError() { error = nil }

    /// Si el mes elegido no tiene movimientos —al abrir en un mes sin capturas,
    /// o al pasar de Ingresos a Gastos— se cae al más reciente que sí tenga.
    /// Sin esto la pantalla abriría en blanco con todo escondido tras el chip.
    private func ajustarMes() {
        guard let mes, !mesesDisponibles.contains(mes) else { return }
        self.mes = mesesDisponibles.first
    }

    /// Folio previsto para la serie que se está viendo. Orientativo: el
    /// definitivo lo asigna el repositorio al guardar.
    func nuevoFolio() async -> String { await repo.siguienteFolio(tipo: tipo) }

    // MARK: - Derivados

    var seleccion: Movimiento? { items.first { $0.id == seleccionId } }

    /// La lista tras aplicar buscador y chips.
    var itemsFiltrados: [Movimiento] {
        items.filter { m in
            enPeriodo(m)
            && (filtroCategoria == nil || m.categoria == filtroCategoria)
            && (filtroFondo == nil || (m.fondo ?? "") == filtroFondo)
            && (!soloSinDepositar || m.sinDepositar)
            && (!soloPendientes || m.marcadoPendiente)
            && (busqueda.isEmpty
                || m.titular.localizedCaseInsensitiveContains(busqueda)
                // Y por lo guardado: quien escribe «diezmo» con la app en
                // inglés tiene que encontrar sus diezmos aunque se lean «Tithe».
                || m.categoria.localizedCaseInsensitiveContains(busqueda)
                || m.folio.contains(busqueda)
                || (m.nota?.localizedCaseInsensitiveContains(busqueda) ?? false))
        }
    }

    private func enPeriodo(_ m: Movimiento) -> Bool {
        if let intervalo { return m.fecha >= intervalo.start && m.fecha < intervalo.end }
        return mes == nil || Fechas.inicioDeMes(m.fecha) == mes
    }

    var total: Centavos { itemsFiltrados.reduce(0) { $0 + $1.monto } }

    /// Los meses que de verdad tienen movimientos de este tipo, del más
    /// reciente al más antiguo. Es lo que ofrece el selector: un calendario
    /// libre dejaría elegir meses vacíos.
    var mesesDisponibles: [Date] {
        Set(items.map { Fechas.inicioDeMes($0.fecha) }).sorted(by: >)
    }

    /// Las categorías que de verdad aparecen en la lista. Antes eran tres
    /// literales escritos en el código: en Gastos, donde el catálogo tiene
    /// diecinueve, dieciséis no se podían filtrar, y una categoría antigua que
    /// ya no estuviera en el catálogo tampoco. Además estaban sin `L.t`, así
    /// que en inglés no casaban con ningún movimiento y el filtro vaciaba la
    /// lista.
    var categoriasChip: [String] {
        Set(items.map(\.categoria))
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    var grupos: [(encabezado: String, items: [Movimiento])] {
        let cal = Calendar.current
        let porDia = Dictionary(grouping: itemsFiltrados) { cal.startOfDay(for: $0.fecha) }
        return porDia.keys.sorted(by: >).map { dia in
            (encabezado: encabezado(dia), items: porDia[dia]!.sorted { $0.hora > $1.hora })
        }
    }

    /// `"HOY · DOMINGO 7 SEP"`. **Con el mes**, que era invisible en el
    /// teléfono: el selector de mes solo se dibuja en el iPad, así que una
    /// lista de agosto y una de septiembre se veían exactamente igual —"VIERNES
    /// 29" y nada más— y con "Todos los meses" puesto se mezclaban sin que nada
    /// lo dijera. El sitio donde ponerlo es este, que es donde el ojo ya está;
    /// en el botón de filtros no cabía y el sistema se lo comía.
    private func encabezado(_ dia: Date) -> String {
        let f = DateFormatter()
        f.locale = L.locale
        f.dateFormat = "EEEE d MMM"
        // El formateador mete un punto en los meses abreviados de algunos
        // idiomas ("7 sept."), y en mayúsculas queda como una errata.
        let s = f.string(from: dia).replacingOccurrences(of: ".", with: "").uppercased()
        return Calendar.current.isDateInToday(dia) ? L.t("HOY · ", "TODAY · ") + s : s
    }
}

// MARK: - Importar movimientos desde un CSV

/// **La lista de importaciones que enseña Ajustes › Datos**, viva. Estaba en
/// un `@State` de la propia lista con su `.task` colgado del `ForEach`, y un
/// `ForEach` vacío no pinta nada, así que la carga no corría nunca: al abrir la
/// app la importación de ayer no salía (visto el 27-oct contra el servidor).
/// La cargan las pantallas que la contienen y la refresca cada importación.
@MainActor
@Observable
final class ImportacionesVivas {
    static let compartida = ImportacionesVivas()
    private(set) var lista: [ImportacionFila] = []
    private init() {}

    func recargar() async { lista = await Importaciones.lista() }
}

/// **Importar y deshacer una importación de movimientos** (paso 4 de
/// `docs/PLAN-IMPORTAR-MOVIMIENTOS.md`). Lo que analiza
/// `ImportadorMovimientos` entra aquí ya revisado por quien importa.
///
/// Lo que decidió Iván el 27-oct y vive aquí:
/// - **Los ingresos entran ya depositados:** un corte depositado
///   «Movimientos importados · archivo» los reclama, como a los aportes
///   importados. No suman al efectivo en caja ni piden depósito.
/// - **Cada movimiento lleva la marca de su importación**, que Por revisar
///   mira para no pedir el recibo de un gasto de hace seis meses.
/// - **Se puede deshacer entera.** Un tesorero sin permiso de borrar, solo la
///   suya (`puedeDeshacer`, y lo mismo exige el servidor).
@MainActor
enum Importaciones {

    /// **En la maqueta, en memoria.** Allí los movimientos van a un almacén de
    /// mentira, pero la base de disco es la de la iglesia de verdad del
    /// aparato: guardar ahí la importación la subiría en el siguiente arranque
    /// normal, sin un solo movimiento detrás.
    private static var deLaMaqueta: [ImportacionFila] = []


    /// Las importaciones de la iglesia, la más reciente primero.
    static func lista() async -> [ImportacionFila] {
        if ModoRevision.sinLogin { return deLaMaqueta.sorted { $0.creadaEn > $1.creadaEn } }
        return (try? await BaseLocal.compartida.cola.read { db in
            try ImportacionFila
                .filter(Column("borrado") == false)
                .order(Column("creadaEn").desc)
                .fetchAll(db)
        }) ?? []
    }

    /// Quién importa: quien escribe movimientos, que en el servidor son el
    /// administrador y el tesorero (`tx_insert`).
    static func puedeImportar(_ permisos: Permisos) -> Bool {
        permisos.escribe && permisos.rol != .secretaria
    }

    /// Quién puede deshacer: quien puede dar de baja movimientos, y además
    /// —aunque no pueda— quien hizo la importación.
    static func puedeDeshacer(_ imp: ImportacionFila, permisos: Permisos, miId: String) -> Bool {
        guard imp.deshechaEn == nil, puedeImportar(permisos) else { return false }
        return permisos.puedeEliminarMovimientos || (!miId.isEmpty && imp.creadaPorId == miId)
    }

    /// **El saldo de apertura que deja las cuentas como estaban**, o `nil` si
    /// no hace falta tocarlo.
    ///
    /// La apertura es «el dinero antes del primer movimiento registrado», y
    /// Reportes calcula el saldo de cada mes como apertura + todo lo anterior.
    /// Si se importan meses ANTERIORES al primer movimiento que ya había, esa
    /// apertura ya incluía su dinero: sin restárselo, contaría dos veces. La
    /// cuenta es exacta y no hay que preguntar ninguna cifra: la apertura
    /// nueva es la vieja menos lo que entró y salió en esos meses.
    static func aperturaAjustada(apertura: Centavos, importados: [Movimiento],
                                 existentes: [Movimiento]) -> Centavos? {
        guard apertura != 0 else { return nil }
        let cal = Calendar.current
        let primera = existentes.map { cal.startOfDay(for: $0.fecha) }.min() ?? .distantFuture
        let antes = importados.filter { cal.startOfDay(for: $0.fecha) < primera }
        guard !antes.isEmpty else { return nil }
        let neto = antes.reduce(Centavos(0)) { $0 + ($1.tipo == .ingreso ? $1.monto : -$1.monto) }
        return neto == 0 ? nil : apertura - neto
    }

    /// **Importa.** En orden de fecha, para que los folios que da el servidor
    /// sigan la cronología del archivo. Las categorías nuevas se crean como
    /// propias de la iglesia antes que los movimientos que las usan.
    ///
    /// `progreso` recibe cuántos van.
    @discardableResult
    static func importar(_ movimientos: [Movimiento],
                         categoriasNuevas: [ImportadorMovimientos.CategoriaNueva],
                         fondosNuevos: [ImportadorMovimientos.FondoNuevo] = [],
                         decisionesFondo: [String: ImportadorMovimientos.DecisionFondo] = [:],
                         archivo: String, autor: String, autorId: String,
                         ajustarApertura: Centavos? = nil,
                         progreso: ((Int) -> Void)? = nil) async throws -> ImportacionFila {
        try SoloLectura.comprobar()
        let ahora = ISO8601DateFormatter().string(from: Date())
        var imp = ImportacionFila(id: UUID().uuidString, archivo: archivo, movimientos: 0,
                                  creadaPor: autor.isEmpty ? nil : autor,
                                  creadaPorId: autorId.isEmpty ? nil : autorId,
                                  creadaEn: ahora, deshechaEn: nil, actualizadoEn: nil, borrado: false)
        // La importación ANTES que sus movimientos en la cola: si el aparato se
        // queda sin señal a la mitad, lo que llegue al servidor ya sabe de
        // qué importación es.
        try await guardar(imp, operacion: .crear)

        for c in categoriasNuevas {
            await CategoriasViewModel.compartido.crear(nombre: c.nombre, tipo: c.tipo)
        }

        // **Los fondos que el archivo trae y la iglesia no tiene** (F11): los
        // que quedaron en «Crear» se crean aquí, y sus movimientos pasan de la
        // marca `nuevo:` al id de verdad. Deshacer la importación los deja,
        // como a las categorías (decisión 1.f).
        var fondosCreados: [String: String] = [:]
        let fondos = FondosViewModel.compartido
        for f in fondosNuevos {
            guard case .crear(let restringido) = decisionesFondo[f.id]
                    ?? f.propuesto.map({ .usar($0) }) ?? .crear(restringido: false) else { continue }
            let nuevo = Fondo(nombre: f.nombre, restringido: restringido, orden: fondos.fondos.count + fondosCreados.count)
            try? await fondos.guardar(nuevo)
            fondosCreados[f.marca] = nuevo.id
        }
        let movimientos = movimientos.map { m -> Movimiento in
            var m = m
            if let marca = m.fondo, marca.hasPrefix("nuevo:") { m.fondo = fondosCreados[marca] }
            return m
        }

        let repo = repositorioMovimientos()
        var ingresos: [String] = []
        var creados = 0
        for var m in movimientos.sorted(by: { $0.fecha < $1.fecha }) {
            m.importacion = imp.id
            do {
                try await repo.crear(m)
                creados += 1
                if m.tipo == .ingreso { ingresos.append(m.id) }
            } catch {}
            progreso?(creados)
        }

        if !ingresos.isEmpty {
            let hoy = Date()
            let depositos = repositorioDepositos()
            let corte = Corte(
                id: UUID().uuidString,
                titulo: archivo.isEmpty ? L.t("Movimientos importados", "Imported transactions")
                                        : L.t("Movimientos importados · \(archivo)", "Imported transactions · \(archivo)"),
                descripcion: L.t("Ingresos importados el \(Fechas.diaLegible(Fechas.claveDia(hoy))) desde un archivo. No pasaron por la caja de hoy: este corte los da por depositados.",
                                 "Income imported from a file on \(Fechas.diaLegible(Fechas.claveDia(hoy))). It never went through today’s cash box: this batch counts it as deposited."),
                estado: .depositado,
                movimientos: [],
                registro: RegistroDeposito(cuenta: Corte.sinAsignar,
                                           fecha: Fechas.claveDia(hoy),
                                           periodo: Fechas.clavePeriodo(hoy)))
            try? await depositos.crear(corte)
            try? await depositos.agregarAlCorte(corteId: corte.id, movimientoIds: ingresos)
        }

        // La importación apunta cuánto movió la apertura: deshacerla lo resta.
        if let apertura = ajustarApertura, creados > 0 {
            let cfg = ConfiguracionIglesiaViewModel.compartido
            let ajuste = apertura - cfg.config.saldoInicial
            if ajuste != 0 { imp.ajusteApertura = ajuste }
            cfg.config.saldoInicial = apertura
            await cfg.guardarYa()
        }

        imp.movimientos = creados
        try await guardar(imp, operacion: .actualizar)
        return imp
    }

    /// **La apertura que deja deshacer `imp`**, o `nil` si no la toca. Resta
    /// lo que la importación le sumó y no vuelve a la cifra de antes: si
    /// alguien la cambió a mano después, su cambio se queda.
    static func aperturaAlDeshacer(_ imp: ImportacionFila,
                                   apertura: Centavos = ConfiguracionIglesiaViewModel.compartido.config.saldoInicial) -> Centavos? {
        guard let ajuste = imp.ajusteApertura, ajuste != 0 else { return nil }
        return apertura - ajuste
    }

    /// Lo que dice el diálogo de deshacer, en el iPhone, el iPad y el Mac.
    static func avisoAlDeshacer(_ imp: ImportacionFila) -> String {
        var texto = L.t("Se da de baja todo lo que entró con «\(imp.archivo)». Queda anotado en el Registro.",
                        "Everything that came in with “\(imp.archivo)” is deleted. It’s noted in the Log.")
        if let apertura = aperturaAlDeshacer(imp) {
            texto += " " + L.t("El saldo de apertura vuelve a \(Money.fmt(apertura)).",
                               "The opening balance goes back to \(Money.fmt(apertura)).")
        }
        return texto
    }

    /// **Deshace.** Primero se marca la importación como deshecha y después se
    /// dan de baja sus movimientos: en la cola sube en ese orden, que es el que
    /// pide el servidor para dejar a un tesorero sin permiso de borrar.
    static func deshacer(_ imp: ImportacionFila) async throws {
        try SoloLectura.comprobar()
        var hecha = imp
        hecha.deshechaEn = ISO8601DateFormatter().string(from: Date())
        try await guardar(hecha, operacion: .actualizar)

        let repo = repositorioMovimientos()
        let cuantos: Int, total: Centavos
        if let offline = repo as? OfflineMovimientosRepository {
            (cuantos, total) = try await offline.darDeBajaImportacion(imp.id)
        } else {
            // La maqueta: sin base de disco, movimiento a movimiento.
            var n = 0, t: Centavos = 0
            for tipo in [TipoMovimiento.ingreso, .gasto] {
                for m in (try? await repo.lista(tipo: tipo)) ?? [] where m.importacion == imp.id {
                    try? await repo.eliminar(id: m.id)
                    n += 1; t += m.monto
                }
            }
            (cuantos, total) = (n, t)
        }
        // Lo que la importación sumó a la apertura se va con ella (31-oct:
        // antes se quedaba, y Reportes contaba de más o de menos para siempre).
        if let apertura = aperturaAlDeshacer(imp) {
            let cfg = ConfiguracionIglesiaViewModel.compartido
            cfg.config.saldoInicial = apertura
            await cfg.guardarYa()
        }
        // UN apunte para toda la importación, del mismo tipo que una baja
        // suelta: las versiones publicadas lo leen igual.
        await anotarSuceso(.movEliminado, [
            "concepto": L.t("Importación deshecha · \(imp.archivo) · \(cuantos) movimientos",
                            "Import undone · \(imp.archivo) · \(cuantos) transactions"),
            "monto": "\(Money.fmt(total)) \(Money.codigo)",
            "folio": "—"])
    }

    private static func guardar(_ imp: ImportacionFila, operacion: OperacionPendiente.Operacion) async throws {
        defer { Task { await ImportacionesVivas.compartida.recargar() } }
        if ModoRevision.sinLogin {
            deLaMaqueta.removeAll { $0.id == imp.id }
            deLaMaqueta.append(imp)
            return
        }
        try await BaseLocal.compartida.cola.write { db in
            try imp.save(db)
            try OfflineMovimientosRepository.encolarOtra(db, entidad: "importacion", id: imp.id,
                                                         operacion: operacion)
        }
    }
}
