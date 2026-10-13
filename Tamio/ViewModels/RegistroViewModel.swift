import Foundation
import Observation

@Observable
final class RegistroViewModel {
    private let repo: RegistroRepository

    /// **Solo los apuntes de las áreas que este rol puede ver.**
    ///
    /// El recorte va aquí y no en la vista, a propósito: `todos` alimenta
    /// también los conteos de las pestañas y la selección del detalle, así que
    /// filtrar solo la lista dejaría a la secretaria viendo "Tesorería 14" en
    /// una pestaña vacía —y contando movimientos de dinero que la navegación le
    /// cierra por delante—. La bitácora no puede ser la puerta de atrás.
    private(set) var todos: [Apunte] = []
    /// Las áreas permitidas. Las pone la vista con los permisos vigentes; por
    /// omisión están las dos, que es lo que ve un administrador.
    var areas: [ApunteArea] = [.tesoreria, .secretaria] {
        didSet { if areas != oldValue { aplicarAreas() } }
    }
    private var sinFiltrar: [Apunte] = []
    var filtro: FiltroRegistro = .todo
    var seleccionId: String?

    init(repo: RegistroRepository = repositorioRegistro()) {
        self.repo = repo
    }

    @MainActor
    func cargar() async {
        sinFiltrar = await repo.apuntes()
        aplicarAreas()
    }

    private func aplicarAreas() {
        // `general` pasa siempre: es, literalmente, "lo que ve todo el mundo".
        // Sin esto una nota sin área se quedaba fuera de su propia pestaña.
        todos = sinFiltrar.filter { $0.area == .general || areas.contains($0.area) }
        // La selección puede haber quedado fuera: un detalle abierto de un
        // apunte que ya no se ve seguiría enseñándolo.
        if let id = seleccionId, !todos.contains(where: { $0.id == id }) {
            seleccionId = nil
        }
        // Y el filtro: «Tesorería» puesto cuando el rol ya no la ve dejaría la
        // lista vacía sin opción en el menú para quitarlo.
        if !filtrosVisibles().contains(filtro) { filtro = .todo }
    }

    /// Los filtros que tiene sentido ofrecer. Con una sola área, la pestaña de
    /// esa área dice lo mismo que "Todo" y sobra.
    func filtrosVisibles() -> [FiltroRegistro] {
        guard areas.count > 1 else { return [.todo, .notas] }
        return FiltroRegistro.allCases
    }

    var seleccion: Apunte? { todos.first { $0.id == seleccionId } }

    /// **A quién puede ir una nota: a todos o a un área que quien escribe
    /// ve.** La hoja ofrecía Tesorería y Secretaría a cualquiera, con
    /// Tesorería puesta: la secretaria que no la cambiaba escribía una nota
    /// que su propio registro escondía al guardar (QA, 12-oct). «Todos» es
    /// `general`, lo que el web pone a cada nota («La verán: Todos»).
    var areasDeNota: [ApunteArea] { [.general] + areas }

    /// La cabecera del menú de filtros: qué parte del registro le toca a
    /// este rol. Decía «Ves todo: administrador» a cualquiera.
    var rotuloAlcance: String {
        switch Set(areas) {
        case [.tesoreria, .secretaria]: return L.t("Ves todo el registro", "You see the whole log")
        case [.tesoreria]: return L.t("Ves Tesorería y las notas", "You see Treasury and notes")
        case [.secretaria]: return L.t("Ves Secretaría y las notas", "You see Secretary and notes")
        default: return L.t("Ves las notas", "You see notes")
        }
    }

    /// Apuntes que pasan el filtro activo.
    var visibles: [Apunte] {
        switch filtro {
        case .todo: return todos
        case .tesoreria: return todos.filter { $0.area == .tesoreria && !$0.esNota }
        case .secretaria: return todos.filter { $0.area == .secretaria && !$0.esNota }
        case .notas: return todos.filter { $0.esNota }
        }
    }

    /// Apuntes visibles agrupados por día, en el orden en que aparecen.
    var grupos: [(titulo: String, apuntes: [Apunte])] {
        var orden: [String] = []
        var mapa: [String: [Apunte]] = [:]
        for a in visibles {
            if mapa[a.grupo] == nil { orden.append(a.grupo) }
            mapa[a.grupo, default: []].append(a)
        }
        return orden.map { ($0, mapa[$0] ?? []) }
    }

    // Conteos para las pestañas y las tarjetas del estado vacío.
    var totalCount: Int { todos.count }
    var tesoreriaCount: Int { todos.filter { $0.area == .tesoreria && !$0.esNota }.count }
    var secretariaCount: Int { todos.filter { $0.area == .secretaria && !$0.esNota }.count }
    var notasCount: Int { todos.filter { $0.esNota }.count }

    func count(_ f: FiltroRegistro) -> Int {
        switch f {
        case .todo: return totalCount
        case .tesoreria: return tesoreriaCount
        case .secretaria: return secretariaCount
        case .notas: return notasCount
        }
    }

    /// Escribe una nota a mano (aparece arriba, en HOY).
    @MainActor
    func escribirNota(texto: String, area: ApunteArea, autor: String) async {
        // La fecha iba escrita a mano —"Hoy · 30 de agosto"—, así que una nota
        // escrita hoy decía 30 de agosto. Ahora se guarda el instante y la
        // pantalla compone el texto.
        let nuevo = Apunte(
            id: UUID().uuidString,
            tipo: .nota,
            cuerpo: texto,
            // De la sesión, no escrito a mano: un apunte del registro sin el
            // autor de verdad no vale como apunte. El respaldo va AQUÍ y no
            // en cada pantalla: el iPhone lo ponía y el Mac no, y su nota
            // subía sin autor (QA, 12-oct).
            autor: autor.trimmingCharacters(in: .whitespaces).isEmpty
                ? L.t("Sin identificar", "Unidentified") : autor,
            creadoEn: Date(),
            area: area
        )
        await repo.anotar(nuevo)
        await cargar()
        seleccionId = nuevo.id
    }
}
