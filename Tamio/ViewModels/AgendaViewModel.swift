import Foundation

@Observable
final class AgendaViewModel {
    var eventos: [EventoAgenda] = []
    var diaSeleccionado: Int
    var vistaActual = 0
    var cargando = false
    var mesActual: Date

    private let repo: AgendaRepository
    private let cal = Calendar.current

    /// Abre en el mes real y en el día real. Arrancaba clavada en agosto de
    /// 2026 "para coincidir con el handoff", así que en septiembre el botón
    /// "Hoy" llevaba al pasado y el anillo de hoy no se dibujaba nunca: el
    /// círculo verde del 20 que se veía era el estado *seleccionado*.
    ///
    /// La semilla no hace falta tocarla: sus eventos van por día del mes, no
    /// por fecha, así que valen para el mes que sea.
    init(repo: AgendaRepository = repositorioAgenda()) {
        self.repo = repo
        self.mesActual = Date()
        self.diaSeleccionado = Calendar.current.component(.day, from: Date())
    }

    // MARK: - Calendar geometry

    var diasEnMes: Int {
        cal.range(of: .day, in: .month, for: mesActual)?.count ?? 30
    }

    /// Offset del primer día del mes (0 = Dom … 6 = Sáb).
    var primerDiaOffset: Int {
        let comps = cal.dateComponents([.year, .month], from: mesActual)
        guard let primero = cal.date(from: comps) else { return 0 }
        return cal.component(.weekday, from: primero) - 1
    }

    /// Una celda de la cuadrícula del mes: un día, o un hueco antes del día 1.
    /// Los huecos llevan id negativo para que **no se crucen con los días**.
    struct CeldaMes: Identifiable {
        let id: Int
        let dia: Int?
    }

    /// La cuadrícula entera, en un solo recorrido. Antes eran dos `ForEach`
    /// hermanos dentro del mismo `LazyVGrid`, los dos con `id: \.self` sobre
    /// enteros: los huecos usaban 0…5 y los días 1…31, así que los ids 1 a 5
    /// estaban repetidos y la cuadrícula se quedaba con una sola celda por id.
    /// Los cinco primeros días del mes no se dibujaban: en agosto de 2026, que
    /// empieza en sábado, el mes arrancaba visualmente en el 6.
    var celdasDelMes: [CeldaMes] {
        (0..<primerDiaOffset).map { CeldaMes(id: -($0 + 1), dia: nil) }
        + (1...max(1, diasEnMes)).map { CeldaMes(id: $0, dia: $0) }
    }

    var etiquetaMes: String {
        let fmt = DateFormatter()
        fmt.dateFormat = "MMMM yyyy"
        fmt.locale = L.locale
        return fmt.string(from: mesActual).capitalized
    }

    /// Día del mes "hoy" si el mes que se está viendo es el mes real. `nil` si
    /// no, que es cuando no hay ningún día que anillar.
    var diaHoy: Int? {
        guard cal.isDate(mesActual, equalTo: Date(), toGranularity: .month) else { return nil }
        return cal.component(.day, from: Date())
    }

    // MARK: - Navigation

    // **Cambiar de mes recarga.** La lista era de todos los eventos y la
    // rejilla los repartía por día, así que en octubre seguían viéndose los de
    // septiembre en los mismos números. Ahora cada mes pide los suyos.
    @MainActor func irAlMesSiguiente() async {
        mesActual = cal.date(byAdding: .month, value: 1, to: mesActual) ?? mesActual
        diaSeleccionado = 1
        await cargar()
    }

    @MainActor func irAlMesAnterior() async {
        mesActual = cal.date(byAdding: .month, value: -1, to: mesActual) ?? mesActual
        diaSeleccionado = 1
        await cargar()
    }

    /// Lleva la selección a una fecha cualquiera, cruce o no de mes.
    ///
    /// **La semana no vive dentro del mes**, y el carrusel de semanas lo
    /// atraviesa todo el rato: la semana del 27 de septiembre de 2026 termina
    /// en octubre. Por eso esto recibe una `Date` y no un número de día —"29
    /// + 7" no es "36"—, y si el destino cae en otro mes se cambia `mesActual`
    /// y se vuelve a pedir la lista, igual que `irAlMesSiguiente`: los eventos
    /// se cargan por mes, así que sin recargar octubre enseñaría los de
    /// septiembre en los mismos números. Si no cruza, no se recarga.
    @MainActor func seleccionar(fecha: Date) async {
        let cambiaDeMes = !cal.isDate(fecha, equalTo: mesActual, toGranularity: .month)
        mesActual = fecha
        diaSeleccionado = cal.component(.day, from: fecha)
        if cambiaDeMes { await cargar() }
    }

    /// La fecha completa del día elegido, que es lo que el carrusel necesita
    /// para saber en qué semana está parado.
    var fechaSeleccionada: Date {
        let comps = cal.dateComponents([.year, .month], from: mesActual)
        guard let primero = cal.date(from: comps),
              let d = cal.date(byAdding: .day, value: diaSeleccionado - 1, to: primero)
        else { return mesActual }
        return d
    }

    @MainActor func irAHoy() async {
        let cambiaDeMes = !cal.isDate(mesActual, equalTo: Date(), toGranularity: .month)
        mesActual = Date()
        diaSeleccionado = cal.component(.day, from: Date())
        if cambiaDeMes { await cargar() }
    }

    // MARK: - Events

    var eventosDia: [EventoAgenda] {
        eventos.filter { $0.dia == diaSeleccionado }
    }

    func eventos(dia: Int) -> [EventoAgenda] {
        eventos.filter { $0.dia == dia }
    }

    /// Todos los eventos agrupados por día, en orden.
    var eventosOrdenados: [(dia: Int, lista: [EventoAgenda])] {
        let grupos = Dictionary(grouping: eventos, by: { $0.dia })
        return grupos.keys.sorted().map { d in (dia: d, lista: grupos[d]!) }
    }

    /// Sin completar de hoy en adelante: lo que de verdad queda por hacer este
    /// mes. Contaba también los días ya pasados, así que el culto del domingo
    /// anterior que nadie marcó como hecho seguía sumando para siempre. Mismo
    /// criterio que `ResumenAgenda.pendientes` y que las «Próximas» del web.
    /// Se compara el texto "YYYY-MM-DD": hoy en el calendario del aparato
    /// contra la fecha guardada, sin parsear y sin husos.
    var pendientesMes: Int {
        let hoy = Fechas.claveDia(Date())
        return eventos.filter { !$0.completado && $0.fecha >= hoy }.count
    }

    var proximoId: String { UUID().uuidString }

    // MARK: - Tramos que cruzan meses (calendario del iPad, handoff 4t)

    /// **El mes de antes, este y el siguiente.** La semana del calendario del
    /// iPad cruza meses —la del 27 de septiembre termina en octubre— y la
    /// lista de `eventos` es de un mes solo. Con los dos vecinos cualquier
    /// semana del mes que se mira sale entera.
    private(set) var vecinos: [EventoAgenda] = []

    /// **Lo que viene: de hoy al final del mes que sigue**, mire el mes que se
    /// mire. Es la columna «Próximos» y la vista Lista del iPad; no depende de
    /// `mesActual` porque «lo que viene» siempre se cuenta desde hoy.
    private(set) var proximos: [EventoAgenda] = []

    /// Los siete días, de domingo a sábado, de la semana del día elegido.
    var diasDeSemanaSeleccionada: [Date] {
        let f = fechaSeleccionada
        let atras = cal.component(.weekday, from: f) - 1
        guard let domingo = cal.date(byAdding: .day, value: -atras, to: cal.startOfDay(for: f)) else { return [] }
        return (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: domingo) }
    }

    /// Las de un día cualquiera de la semana, aunque sea de otro mes.
    func eventos(en fecha: Date) -> [EventoAgenda] {
        let clave = Fechas.claveDia(fecha)
        return vecinos.filter { $0.fecha == clave }
    }

    /// **Hecha.** Se guarda la misma actividad con `completado`: el
    /// repositorio escribe `estado = "completada"`, y si es una fecha de una
    /// serie la guarda como excepción de esa fecha y no toca las demás. No
    /// pasa por `añadir` porque marcar algo de noviembre desde la lista no
    /// tiene que llevar el calendario a noviembre.
    @MainActor func marcarHecha(_ ev: EventoAgenda) async {
        var e = ev
        e.completado = true
        e.estadoEvento = "completada"
        try? await repo.guardar(e)
        await cargar()
    }

    /// **Deshacer «Hecha».** Vuelve a `programada`, que es el estado con que
    /// nace una actividad: el que tenía antes (`confirmada`, `borrador`) no se
    /// guarda en ningún sitio al marcarla. No para una cancelada: también
    /// cuenta como `completado`, pero no se «desmarca».
    @MainActor func desmarcarHecha(_ ev: EventoAgenda) async {
        var e = ev
        e.completado = false
        e.estadoEvento = "programada"
        try? await repo.guardar(e)
        await cargar()
    }

    /// **Guarda de verdad y luego recarga.** Antes solo hacía `append` a un
    /// array: la actividad se veía hasta que se salía de la pantalla y
    /// entonces desaparecía sin decir nada, porque `cargar()` volvía a pedirle
    /// la lista al repositorio y allí nunca se había escrito.
    ///
    /// Se recarga en vez de insertar en memoria para no tener dos verdades: el
    /// repositorio ordena, filtra por mes y traduce el estado, y repetir aquí
    /// ese criterio es cómo se acaba con una pantalla que enseña una cosa
    /// antes de recargar y otra después.
    @MainActor func añadir(_ ev: EventoAgenda) async {
        try? await repo.guardar(ev)
        // La serie entera se queda donde se estaba mirando: su fecha es la
        // del primer culto, y saltar a enero por cambiar el lugar despista.
        if ev.esMaestraDeSerie { return await cargar() }
        // Dar de alta algo de otro mes lleva a ese mes: si no, se guarda bien
        // y parece que no se guardó nada. Se comparan los "YYYY-MM" y no dos
        // `Date`: la fecha guardada se parsea en UTC y el mes en curso es
        // local, y en el borde del mes eso no coincide.
        let mesDelEvento = String(ev.fecha.prefix(7))
        if mesDelEvento != Fechas.claveMes(mesActual),
           let f = Fechas.inicioDeMesDeClave(mesDelEvento) {
            mesActual = f
        }
        await cargar()
        diaSeleccionado = ev.dia
    }

    @MainActor func eliminar(id: String) async {
        try? await repo.eliminar(id: id)
        await cargar()
    }

    @MainActor func eliminar(_ e: EventoAgenda, alcance: AlcanceSerie) async {
        try? await repo.eliminar(e, alcance: alcance)
        await cargar()
    }

    /// La maestra de la serie, para «Toda la serie».
    func maestra(de e: EventoAgenda) async -> EventoAgenda? {
        guard let id = e.serieId else { return nil }
        return try? await repo.evento(id: id)
    }

    /// **En el hilo principal, como todo lo que cambia `eventos`.** Sin
    /// `@MainActor` una función `async` de esta clase corre fuera de él, y en
    /// el Mac «Marcar como hecha» guardaba bien pero el calendario y el
    /// inspector seguían enseñando lo de antes hasta el siguiente clic
    /// (18-oct): la lista cambiaba sin que SwiftUI se enterara.
    @MainActor func cargar() async {
        cargando = true
        eventos = (try? await repo.eventos(mes: mesActual)) ?? []
        await cargarTramos()
        cargando = false
    }

    /// Los meses se leen de la base local, así que son cuatro lecturas
    /// baratas; se piden siempre para que nunca enseñen otra cosa que `eventos`.
    @MainActor private func cargarTramos() async {
        func mes(_ desde: Date, _ n: Int) async -> [EventoAgenda] {
            guard let m = cal.date(byAdding: .month, value: n, to: desde) else { return [] }
            return (try? await repo.eventos(mes: m)) ?? []
        }
        // Una vez cada id: la maqueta da el mismo mes pida el que pida, y
        // sin esto «Próximos» salía repetido.
        func unaVez(_ xs: [EventoAgenda]) -> [EventoAgenda] {
            var vistos = Set<String>()
            return xs.filter { vistos.insert($0.id).inserted }
        }
        // El mes que se mira primero: si un id se repite, gana el suyo.
        vecinos = unaVez(eventos + (await mes(mesActual, -1)) + (await mes(mesActual, 1)))
        let hoy = Fechas.claveDia(Date())
        // Ordenada aquí y no solo en el repositorio: la maqueta (la que ve el
        // revisor de Apple) deja al final la que se acaba de guardar, y
        // «Desmarcar» en el iPad mandaba la actividad al fondo de su semana.
        proximos = unaVez(await mes(Date(), 0) + mes(Date(), 1)).filter { $0.fecha >= hoy }
            .sorted { ($0.fecha, $0.hora ?? "") < ($1.fecha, $1.hora ?? "") }
    }
}
