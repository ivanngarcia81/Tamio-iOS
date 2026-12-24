import Foundation
import Observation

/// Aviso emergente tras resolver un asunto, con opción de deshacer.
struct ToastRevisar: Equatable {
    let id: Int
    let mensaje: String
    /// Sin «Deshacer» cuando no hay qué deshacer: restaurar a un aportante o
    /// adjuntar un comprobante no tienen vuelta desde aquí, y el botón
    /// prometía una que no hacía nada.
    var deshacible: Bool = true
}

@Observable
final class RevisarViewModel {
    /// **Una sola instancia para el conteo.** El badge del tab de iPhone, el de
    /// la sidebar del iPad y el KPI del Inicio responden a la misma pregunta;
    /// con un ViewModel por sitio, cada uno cargaba por su cuenta y llegaron a
    /// enseñar 8, 25 y 2 a la vez.
    static let compartido = RevisarViewModel()

    private let repo: RevisarRepository

    private(set) var todos: [Revision] = []
    /// nil = "Todos".
    var filtro: RevisionTipo?
    var seleccionId: String?
    var toast: ToastRevisar?

    /// Lo que «Deshacer» tiene que devolver: cada asunto con el estado que
    /// tenía ANTES. Una lista porque «Aprobar todo» toca varios; antes se
    /// guardaba solo el último asunto suelto, así que deshacer un «Aprobar
    /// todo» revertía otro asunto anterior, o ninguno.
    private var paraDeshacer: [(id: String, estado: EstadoRevision)] = []
    private var toastSeq = 0

    init(repo: RevisarRepository = repositorioRevisar()) {
        self.repo = repo
    }

    /// **Si la bandeja está vacía porque no hay nada o porque todavía no ha
    /// llegado.** Sin esto el estado vacío decía "Todo al día" durante la
    /// primera carga, que es dar por buena una bandeja que aún no se ha
    /// mirado.
    private(set) var cargando = false

    @MainActor
    func cargar() async {
        // Sin `defer`: su cierre no hereda el aislamiento del actor y el
        // compilador no deja tocar `cargando` desde ahí.
        cargando = true
        todos = await repo.asuntos()
        if seleccionId == nil || !todos.contains(where: { $0.id == seleccionId }) {
            seleccionId = visibles.first?.id
        }
        cargando = false
    }

    var seleccion: Revision? { todos.first { $0.id == seleccionId } }

    var visibles: [Revision] {
        guard let filtro else { return todos }
        return todos.filter { $0.tipo == filtro }
    }

    // Conteos
    var totalCount: Int { todos.count }
    var archivadosCount: Int { todos.filter { $0.archivado }.count }
    var porRevisarCount: Int { todos.filter { !$0.archivado }.count }
    func count(_ t: RevisionTipo) -> Int { todos.filter { $0.tipo == t }.count }
    var tiposPresentes: [RevisionTipo] { RevisionTipo.allCases.filter { count($0) > 0 } }

    // Tarjetas del estado vacío
    var esperanVistoBueno: Int { count(.vistoBueno) }
    var soloEnterarse: Int { archivadosCount }
    var pidenArreglo: Int { totalCount - esperanVistoBueno - soloEnterarse }

    // MARK: - Acciones

    @MainActor
    func resolver(_ r: Revision, kind: AccionKind) async {
        let sig = siguienteA(r.id)
        paraDeshacer = []
        switch kind {
        case .aprobar, .devolver:
            if let antes = await repo.estado(de: r.id) { paraDeshacer = [(r.id, antes)] }
            if kind == .aprobar { await repo.aprobar(id: r.id) } else { await repo.devolver(id: r.id) }
        case .restaurar: await repo.reactivarMiembro(id: r.id)
        case .enterado:
            // P8: archivar el aviso es apuntar que se vio; deja de calcularse.
            if let mes = r.presupuestoMes, let cat = r.presupuestoCategoria {
                try? await repositorioPresupuesto().marcarVisto(mes: mes, categoria: cat)
            }
        case .usarDiaAbierto, .descartar:
            guard let n = r.noEntro else { return }
            do {
                if kind == .descartar { try await n.descartar() } else { try await n.entrar(con: CandadoDeMeses.compartido.primerDiaAbierto) }
            } catch { avisar(error.localizedDescription); return }
        case .editar, .irAlCorte, .adjuntar, .traspaso, .cambiarFondo, .verPresupuesto, .verCierre:
            return   // los resuelve otra pantalla o `adjuntar`
        }
        await cargar()
        if seleccionId == r.id || seleccion == nil { seleccionId = sig ?? visibles.first?.id }
        mostrarToast(mensaje(r, kind), deshacible: !paraDeshacer.isEmpty)
    }

    /// El comprobante ya está subido; esto lo deja en el movimiento y el
    /// aviso deja de calcularse.
    @MainActor
    func adjuntar(_ r: Revision, ruta: String) async {
        let sig = siguienteA(r.id)
        paraDeshacer = []
        await repo.adjuntarComprobante(id: r.id, ruta: ruta)
        await cargar()
        if seleccionId == r.id || seleccion == nil { seleccionId = sig ?? visibles.first?.id }
        mostrarToast(L.t("Comprobante adjuntado a «\(r.concepto)».", "Receipt attached to «\(r.concepto)»."),
                     deshacible: false)
    }

    /// Un aviso sin acción detrás: un fallo al subir, por ejemplo.
    @MainActor
    func avisar(_ mensaje: String) {
        mostrarToast(mensaje, deshacible: false)
    }

    /// Lo que "Aprobar todo" puede aprobar. Solo el visto bueno: un duplicado
    /// probable, un gasto sin comprobante o una categoría vacía piden una
    /// decisión sobre ESE movimiento, y aprobarlos en bloque es exactamente lo
    /// que su bandera existe para evitar. Se resuelven uno a uno.
    static let aprobablesEnBloque: Set<RevisionTipo> = [.vistoBueno]

    var aprobablesCount: Int {
        todos.filter { !$0.archivado && Self.aprobablesEnBloque.contains($0.tipo) }.count
    }

    @MainActor
    func aprobarTodo() async {
        let cuantos = aprobablesCount
        // Todos esperaban visto bueno: deshacer los devuelve ahí.
        paraDeshacer = todos.filter { !$0.archivado && Self.aprobablesEnBloque.contains($0.tipo) }
            .map { ($0.id, EstadoRevision.pendiente) }
        await repo.aprobarPendientes()
        await cargar()
        seleccionId = visibles.first?.id
        // Con uno decía «Se aprobaron 1 asuntos» (QA, 12-oct).
        mostrarToast(cuantos == 1
                     ? L.t("Se aprobó 1 asunto que esperaba visto bueno.",
                           "1 item awaiting approval was approved.")
                     : L.t("Se aprobaron \(cuantos) asuntos que esperaban visto bueno.",
                           "\(cuantos) items awaiting approval were approved."))
    }

    @MainActor
    func deshacer() async {
        let lista = paraDeshacer
        guard !lista.isEmpty else { return }
        for (id, estado) in lista { await repo.revertir(id: id, a: estado) }
        paraDeshacer = []
        toast = nil
        await cargar()
        if let primero = lista.first?.id, todos.contains(where: { $0.id == primero }) { seleccionId = primero }
    }

    /// Guarda los cambios del formulario "Editar"; el asunto sigue en la bandeja.
    ///
    /// **Solo se rellenan los campos `edit*`, que son los que el repositorio
    /// escribe.** Antes esto recomponía además los `campos` del detalle y el
    /// `concepto` de la fila, uno por uno y a mano, para que la pantalla se
    /// viera al día antes de recargar. Era trabajo perdido y además mentía: la
    /// bandeja **se calcula del movimiento** (`CalculadoraRevisiones`), así que
    /// el `cargar()` de la línea siguiente rehace esos mismos campos con lo que
    /// de verdad quedó guardado. Mientras el repositorio no escribía nada, esa
    /// recomposición era justo lo que hacía parecer que la edición había
    /// entrado durante un instante.
    @MainActor
    func editar(id: String, concepto: String, importe: String, categoria: String,
                metodo: String, aportante: String?, aportanteUid: String? = nil, fecha: Date) async {
        guard var r = todos.first(where: { $0.id == id }) else { return }
        r.editImporte = importe
        r.editCategoria = categoria
        r.editMetodo = metodo
        r.editAportante = aportante
        r.editMemberUid = aportanteUid
        r.editNota = concepto
        r.editFecha = fecha
        await repo.actualizar(r)
        await cargar()
    }

    // MARK: - Helpers

    @MainActor
    private func mensaje(_ r: Revision, _ kind: AccionKind) -> String {
        switch kind {
        case .aprobar:
            return L.t("«\(r.concepto)» quedó aprobado: ya cuenta en los totales del mes.",
                       "«\(r.concepto)» was approved: it now counts in monthly totals.")
        case .devolver:
            // Dice lo que de verdad pasa: no es "revisado", es que sale de los
            // totales del mes hasta que alguien lo arregle.
            return L.t("«\(r.concepto)» se devolvió al tesorero y deja de contar en el mes.",
                       "«\(r.concepto)» was returned to the treasurer and no longer counts this month.")
        case .restaurar:
            return L.t("«\(r.concepto)» volvió al padrón.", "«\(r.concepto)» is back in the directory.")
        case .enterado:
            return L.t("Aviso archivado.", "Notice archived.")
        case .usarDiaAbierto:
            let dia = CandadoDeMeses.compartido.diaAbiertoLegible
            return L.t("«\(r.concepto)» entró con fecha del \(dia).", "«\(r.concepto)» went in dated \(dia).")
        case .descartar:
            return L.t("Se descartó «\(r.concepto)». Queda en el Registro.", "«\(r.concepto)» was discarded. It stays in the Log.")
        case .editar, .irAlCorte, .adjuntar, .traspaso, .cambiarFondo, .verPresupuesto, .verCierre:
            return ""
        }
    }

    @MainActor
    private func mostrarToast(_ mensaje: String, deshacible: Bool = true) {
        toastSeq += 1
        toast = ToastRevisar(id: toastSeq, mensaje: mensaje, deshacible: deshacible)
    }

    private func siguienteA(_ id: String) -> String? {
        let v = visibles
        guard let i = v.firstIndex(where: { $0.id == id }) else { return nil }
        if i + 1 < v.count { return v[i + 1].id }
        if i - 1 >= 0 { return v[i - 1].id }
        return nil
    }
}
