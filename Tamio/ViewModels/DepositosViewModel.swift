import Foundation
import Observation

/// Cómo ordenar la lista de cortes.
enum OrdenCorte: String, CaseIterable, Identifiable {
    case reciente, monto
    var id: String { rawValue }
    var etiqueta: String {
        switch self {
        case .reciente: return L.t("Más recientes", "Most recent")
        case .monto: return L.t("Mayor monto", "Highest amount")
        }
    }
}

@Observable
final class DepositosViewModel {
    private let repo: DepositosRepository

    var estado: EstadoDeposito = .pendiente {
        didSet { if estado != oldValue { Task { await cargar() } } }
    }
    var orden: OrdenCorte = .reciente {
        didSet { if orden != oldValue { items = Self.ordenar(items, por: orden) } }
    }
    private(set) var items: [Corte] = []
    private(set) var pendientesTotal: Int = 0   // siempre refleja los pendientes reales
    /// Cuánto dinero está sin depositar ahora mismo. Es el dato que justifica
    /// que la pantalla exista, así que viaja con el conteo: un número de cortes
    /// no dice si lo que espera en caja son $300 o $15,000.
    private(set) var pendientesMonto: Centavos = 0
    /// Cuántas entradas suman los pendientes, y cuántos cortes ya se
    /// depositaron: los números del segmentado y de «Por depositar» en el
    /// teléfono (handoff 8, 7b).
    private(set) var pendientesEntradas: Int = 0
    private(set) var depositadosTotal: Int = 0
    var seleccionId: String?

    /// Cuentas bancarias donde se puede depositar. **Vienen del repositorio**,
    /// no de un literal en el ViewModel: estaban escritas a mano aquí, así que
    /// una iglesia con otro banco no tenía forma de nombrarlo y el corte se
    /// quedaba "Sin asignar" para siempre. Su sitio definitivo es Ajustes.
    private(set) var cuentas: [String] = []

    init(repo: DepositosRepository = repositorioDepositos()) {
        self.repo = repo
    }

    @MainActor
    func cargar() async {
        let traidos = (try? await repo.cortes(estado: estado)) ?? []
        items = Self.ordenar(traidos, por: orden)
        if seleccionId == nil || !items.contains(where: { $0.id == seleccionId }) {
            seleccionId = items.first?.id
        }
        // Carga los pendientes por separado para que el subtítulo siempre sea correcto,
        // independientemente de la pestaña activa (pendientes vs. depositados).
        let todosLospendientes = estado == .pendiente
            ? traidos : ((try? await repo.cortes(estado: .pendiente)) ?? [])
        let depositados = estado == .depositado
            ? traidos : ((try? await repo.cortes(estado: .depositado)) ?? [])
        pendientesTotal = todosLospendientes.count
        pendientesMonto = todosLospendientes.reduce(0) { $0 + $1.montoTotal }
        pendientesEntradas = todosLospendientes.reduce(0) { $0 + $1.cuantos }
        depositadosTotal = depositados.count
        todos = todosLospendientes + depositados
        cuentas = (try? await repo.cuentas()) ?? []
        await cargarLibres()
    }

    var seleccion: Corte? { items.first { $0.id == seleccionId } }
    var pendientesCount: Int { pendientesTotal }

    /// Los cortes de las dos pestañas, recién leídos. Ver `corte(_:)`.
    /// **Es lo que pinta el Mac**, que no tiene pestañas: con `items` solo
    /// enseñaba los pendientes, y lo ya depositado no salía en ningún sitio.
    private(set) var todos: [Corte] = []

    /// Corte por id (para el detalle en la ruta compacta, siempre fresco).
    ///
    /// **Busca en las dos pestañas, no solo en la abierta.** Al registrar el
    /// depósito, el corte pasa de Pendientes a Depositados y salía de `items`;
    /// la ficha del iPhone caía entonces en la copia de cuando se abrió —sin
    /// la firma que se dio después— y pedía «Falta la segunda firma». Volver a
    /// firmar sí guardaba, pero la ficha seguía pintando la copia vieja.
    func corte(_ id: String) -> Corte? {
        items.first { $0.id == id } ?? todos.first { $0.id == id }
    }

    /// **El corte que pide «Ir al corte» de Por revisar, esté en la pestaña
    /// que esté.** Se buscaba solo en `items`, que al aparecer la pantalla aún
    /// no se había cargado y que además es solo la pestaña abierta: un corte ya
    /// depositado que espera la segunda firma no se encontraba nunca, y la
    /// pantalla abría el primero de la lista como si fuera ese (QA del 12-oct).
    @MainActor
    func destacar(_ id: String) async -> Corte? {
        // `items` y no `corte(_:)`: aquí importa que esté en la pestaña
        // abierta, que es la que pinta la lista y la selección del iPad.
        if !items.contains(where: { $0.id == id }) {
            for e in [EstadoDeposito.pendiente, .depositado] {
                if let lista = try? await repo.cortes(estado: e), lista.contains(where: { $0.id == id }) {
                    if estado != e { estado = e }
                    break
                }
            }
            await cargar()
        }
        guard let c = corte(id) else { return nil }
        seleccionId = id
        return c
    }

    /// La cuenta que enseña el subtítulo de la barra. Era "Banorte ··4821"
    /// escrito a mano: la barra nombraba una cuenta aunque ningún corte
    /// pendiente fuera a ella.
    var cuentaResumen: String? {
        let cuentasPendientes = Set(items.filter(\.sinDepositar).map(\.registro.cuenta))
            .filter { !Corte.esSinCuenta($0) }
        return cuentasPendientes.count == 1 ? cuentasPendientes.first : nil
    }

    // MARK: - Acciones

    /// Los ingresos que ningún corte reclama, para el selector.
    private(set) var libres: [Movimiento] = []

    @MainActor
    func cargarLibres() async {
        libres = (try? await repo.movimientosLibres()) ?? []
    }

    /// Mete en el corte ingresos que YA existen en Ingresos. Antes esto
    /// capturaba un movimiento nuevo dentro del corte, así que el dinero de un
    /// depósito no aparecía en ninguna otra pantalla.
    @MainActor
    func agregarAlCorte(corteId: String, ids: [String]) async {
        try? await repo.agregarAlCorte(corteId: corteId, movimientoIds: ids)
        await cargar()
    }

    /// Saca un movimiento del corte. No lo borra: vuelve a estar libre para
    /// otro corte, que es lo que hace la tabla puente al marcar la fila
    /// `deleted`.
    @MainActor
    func quitarDelCorte(corteId: String, movimientoId: String) async {
        try? await repo.quitarDelCorte(corteId: corteId, movimientoId: movimientoId)
        await cargar()
    }

    /// Asigna la cuenta bancaria del depósito.
    @MainActor
    func asignarCuenta(corteId: String, cuenta: String) async {
        await editar(corteId) { $0.registro.cuenta = cuenta }
    }

    /// Da de alta una cuenta y se la asigna al corte.
    @MainActor
    func agregarCuenta(_ nombre: String, aCorte corteId: String?) async {
        let limpio = nombre.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !limpio.isEmpty else { return }
        try? await repo.agregarCuenta(limpio)
        cuentas = (try? await repo.cuentas()) ?? cuentas
        if let corteId { await asignarCuenta(corteId: corteId, cuenta: limpio) }
    }

    /// Cambia el periodo contable al que suma el depósito. El checklist decía
    /// "cambia el periodo al registrar el depósito" y no había dónde cambiarlo.
    @MainActor
    func cambiarPeriodo(corteId: String, _ periodo: String) async {
        await editar(corteId) { $0.registro.periodo = periodo }
    }

    /// Cambia la fecha del depósito. Un corte podía quedarse en "Por definir".
    @MainActor
    func cambiarFecha(corteId: String, _ fecha: Date) async {
        await editar(corteId) { $0.registro.fecha = Self.textoFecha(fecha) }
    }

    /// Firma la segunda revisión del corte.
    @MainActor
    func firmar(corteId: String, nombre: String, rol: String?,
                modo: ModoSegundaFirma, conteo: Centavos?) async {
        try? await repo.firmar(corteId: corteId, nombre: nombre, rol: rol,
                               modo: modo, conteo: conteo)
        await cargar()
        subirYa()
    }

    /// Contó, no cuadró, y lo deja anotado **sin firmar**. La cifra se guarda
    /// igual: es el apunte más valioso del control, porque dice que el efectivo
    /// y lo registrado no coincidieron.
    @MainActor
    func registrarDescuadre(corteId: String, conteo: Centavos) async {
        try? await repo.firmar(corteId: corteId, nombre: nil, rol: nil,
                               modo: .conteo, conteo: conteo)
        await cargar()
        subirYa()
    }

    @MainActor
    func quitarFirma(corteId: String) async {
        try? await repo.quitarFirma(corteId: corteId)
        await cargar()
        subirYa()
    }

    /// **La segunda firma sube en el momento, no al volver a la app.** En el
    /// iPhone la cola solo salía al arrancar o al volver al frente, así que
    /// una firma dada con la app abierta tardaba minutos en llegar (el 22-oct,
    /// tres) y el Mac o el iPad seguían viendo el corte sin firmar. Quien
    /// firma suele estar junto a quien va a mirar si ya firmó.
    private func subirYa() {
        Task { await MotorSincronizacion.compartido.sincronizar() }
    }

    @MainActor
    func pedirSegundaFirma(corteId: String, _ pedida: Bool) async {
        try? await repo.pedirSegundaFirma(corteId: corteId, pedida)
        await cargar()
    }

    /// Quién puede firmar: los cargos de la iglesia menos quien armó el corte.
    func candidatos(para corte: Corte) -> [(nombre: String, cargo: String)] {
        let registro = corte.registradoPor.trimmingCharacters(in: .whitespaces)
        return ConfiguracionIglesiaViewModel.compartido.config.personas
            .filter { $0.nombre.caseInsensitiveCompare(registro) != .orderedSame }
    }

    /// Registra el depósito: crea la fila de `depositos_bancarios` con su
    /// recibo y cierra el corte. Antes esto solo cambiaba un estado, así que la
    /// fecha real de ir al banco y el recibo no tenían dónde vivir.
    @MainActor
    func registrarDeposito(corteId: String, _ deposito: DepositoBancario) async {
        try? await repo.registrarDeposito(corteId: corteId, deposito)
        await cargar()
        // El recibo ya está guardado en el teléfono; subirlo puede esperar a
        // que haya señal, y de eso se encarga el motor por su cuenta.
        Task { await MotorSincronizacion.compartido.sincronizar() }
    }

    /// Crea un corte nuevo (pendiente). **Sin importe tecleado**: el monto de
    /// un corte es la suma de sus movimientos, así que un número escrito aquí
    /// era una cifra sin nada detrás que además desaparecía al primer toque.
    @MainActor
    func crearCorte(titulo: String, cuenta: String) async {
        let nuevo = Corte(
            id: UUID().uuidString,
            titulo: titulo.trimmingCharacters(in: .whitespaces).isEmpty
                ? L.t("Corte sin título", "Untitled batch")
                : titulo.trimmingCharacters(in: .whitespaces),
            descripcion: L.t("Corte creado hoy · elige qué dinero sin depositar va en él",
                             "Batch created today · pick which undeposited money goes in it"),
            estado: .pendiente,
            movimientos: [],
            registro: RegistroDeposito(cuenta: cuenta.isEmpty ? Corte.sinAsignar : cuenta,
                                       fecha: Self.textoFecha(Date()),
                                       periodo: Self.periodoActual)
        )
        try? await repo.crear(nuevo)
        estado = .pendiente
        await cargar()
        seleccionId = nuevo.id
    }

    // MARK: - Interno

    /// Aplica un cambio al corte en memoria y lo persiste. Los ocho métodos de
    /// arriba repetían este mismo `firstIndex` + `actualizar`.
    @MainActor
    private func editar(_ corteId: String, _ cambio: (inout Corte) -> Void) async {
        guard let ci = items.firstIndex(where: { $0.id == corteId }) else { return }
        cambio(&items[ci])
        try? await repo.actualizar(items[ci])
    }

    private static func ordenar(_ cortes: [Corte], por orden: OrdenCorte) -> [Corte] {
        switch orden {
        case .reciente: return cortes
        case .monto: return cortes.sorted { $0.montoTotal > $1.montoTotal }
        }
    }

    /// La fecha con la que se GUARDA un corte o un depósito. Devolvía
    /// "Lunes 17 de agosto", que acababa en dos columnas de fecha de Supabase
    /// donde el resto de las filas están en ISO. Lo que se enseña sale de
    /// `Fechas.diaLegible`.
    static func textoFecha(_ fecha: Date) -> String { Fechas.claveDia(fecha) }

    static var periodoActual: String { periodo(Date()) }

    /// **El periodo contable de un corte, en clave estable (`"2026-08"`).**
    /// Devolvía el mes escrito —"Agosto 2026"—, que es lo que acababa en
    /// `depositos_bancarios.periodo` y viajaba a Supabase: la app web agrupa
    /// por `"YYYY-MM"`, así que un depósito hecho desde el teléfono no
    /// aparecía en su estado financiero. Lo que se ENSEÑA sale de
    /// `Fechas.periodoLegible`.
    static func periodo(_ fecha: Date) -> String { Fechas.clavePeriodo(fecha) }

    /// Los doce meses alrededor de hoy, para el menú de periodo contable.
    static var periodosCercanos: [String] {
        let cal = Calendar.current
        return (-6...5).compactMap { cal.date(byAdding: .month, value: $0, to: Date()) }
            .map { periodo($0) }
    }
}
