import Foundation
import SwiftUI

/// Tipo de asunto por revisar. Gobierna el glifo, el color y la etiqueta.
///
/// **Aquí solo hay tipos que la bandeja SABE producir.** Había un octavo,
/// `recurrenteVencido`, con su etiqueta, su forma corta y su inicial "R", que
/// `CalculadoraRevisiones` no generaba nunca: la pantalla prometía un aviso que
/// no podía dar, y el filtro por tipo lo listaba como una opción que siempre
/// devolvía cero. No se puede construir desde aquí — hace falta antes que un
/// movimiento recurrente sepa desde cuándo se repite y cuándo se generó por
/// última vez, y eso vive en `Movimiento.repiteMensual`, donde queda anotado
/// qué falta. Cuando el modelo lo soporte, este caso vuelve.
enum RevisionTipo: String, CaseIterable, Identifiable {
    case vistoBueno, sinComprobante, duplicado, categoriaVacia
    case sinVincular, faltaFirma, archivado
    /// Un fondo restringido por debajo de $0.00 (F10): uno por fondo, no por
    /// gasto, y se va solo cuando vuelve a $0.00 o más.
    case fondoNegativo
    /// Una categoría de gasto que se pasó del presupuesto en un mes (P8,
    /// decisión 3.c). Solo para enterarse: «Enterado» lo archiva.
    case presupuesto
    /// Los tres del cierre de mes (C14, C15 y C17): falta la segunda firma, algo
    /// anotado sin conexión llegó con el mes cerrado, y el banco cambió una
    /// línea que ya se contó.
    case firmaCierre, noEntro, bancoCambio
    var id: String { rawValue }

    var esDelCierre: Bool { [.firmaCierre, .noEntro, .bancoCambio].contains(self) }

    var etiqueta: String {
        switch self {
        case .vistoBueno: return L.t("Espera visto bueno", "Awaiting approval")
        case .sinComprobante: return L.t("Gasto sin comprobante", "Expense without receipt")
        case .duplicado: return L.t("Duplicado probable", "Likely duplicate")
        case .categoriaVacia: return L.t("Categoría vacía", "Empty category")
        case .sinVincular: return L.t("Aportante sin vincular", "Unlinked giver")
        case .faltaFirma: return L.t("Falta la segunda firma", "Second signature missing")
        case .archivado: return L.t("Miembro archivado", "Archived member")
        case .fondoNegativo: return L.t("Fondo restringido en negativo", "Restricted fund below zero")
        case .presupuesto: return L.t("Se pasó del presupuesto", "Over budget")
        case .firmaCierre: return L.t("Falta la segunda firma", "Second signature missing")
        case .noEntro: return L.t("No entró: mes cerrado", "Didn’t go in: month closed")
        case .bancoCambio: return L.t("El banco cambió un mes cerrado", "The bank changed a closed month")
        }
    }

    var etiquetaCorta: String {
        switch self {
        case .vistoBueno:        return L.t("Visto bueno", "Needs approval")
        case .sinComprobante:    return L.t("Sin comprobante", "No receipt")
        case .duplicado:         return L.t("Duplicado", "Duplicate")
        case .categoriaVacia:    return L.t("Sin categoría", "No category")
        case .sinVincular:       return L.t("Sin aportante", "No giver")
        case .faltaFirma:        return L.t("Falta firma", "Missing signature")
        case .archivado:         return L.t("Archivado", "Archived")
        case .fondoNegativo:     return L.t("Fondo en negativo", "Fund below zero")
        case .presupuesto:       return L.t("Presupuesto", "Budget")
        case .firmaCierre:       return L.t("Firmar", "Sign")
        case .noEntro:           return L.t("Elegir fecha", "Pick a date")
        case .bancoCambio:       return L.t("Ver", "View")
        }
    }

    var glifo: String {
        switch self {
        case .vistoBueno, .sinComprobante: return "!"
        case .duplicado: return "D"
        case .categoriaVacia: return "C"
        case .sinVincular: return "M"
        case .faltaFirma: return "F"
        case .archivado: return "A"
        case .fondoNegativo: return "$"
        case .presupuesto: return "P"
        case .firmaCierre: return "F"
        case .noEntro: return "!"
        case .bancoCambio: return "B"
        }
    }

    /// **«3 aportantes sin vincular», con el número delante y el plural bien
    /// puesto.** El resumen de la bandeja del Mac pegaba el número a
    /// `etiqueta` en minúsculas y salía «10 aportante sin vincular» y «2
    /// miembro archivado» (QA, 3-oct).
    func contado(_ n: Int) -> String {
        let uno = n == 1
        switch self {
        case .vistoBueno:
            return uno ? L.t("1 espera visto bueno", "1 awaiting approval")
                       : L.t("\(n) esperan visto bueno", "\(n) awaiting approval")
        case .sinComprobante:
            return uno ? L.t("1 gasto sin comprobante", "1 expense without receipt")
                       : L.t("\(n) gastos sin comprobante", "\(n) expenses without receipt")
        case .duplicado:
            return uno ? L.t("1 duplicado probable", "1 likely duplicate")
                       : L.t("\(n) duplicados probables", "\(n) likely duplicates")
        case .categoriaVacia:
            return uno ? L.t("1 sin categoría", "1 with no category")
                       : L.t("\(n) sin categoría", "\(n) with no category")
        case .sinVincular:
            return uno ? L.t("1 aportante sin vincular", "1 unlinked giver")
                       : L.t("\(n) aportantes sin vincular", "\(n) unlinked givers")
        case .faltaFirma:
            return uno ? L.t("1 sin la segunda firma", "1 missing second signature")
                       : L.t("\(n) sin la segunda firma", "\(n) missing second signature")
        case .archivado:
            return uno ? L.t("1 miembro archivado", "1 archived member")
                       : L.t("\(n) miembros archivados", "\(n) archived members")
        case .fondoNegativo:
            return uno ? L.t("1 fondo en negativo", "1 fund below zero")
                       : L.t("\(n) fondos en negativo", "\(n) funds below zero")
        case .presupuesto:
            return uno ? L.t("1 se pasó del presupuesto", "1 over budget")
                       : L.t("\(n) se pasaron del presupuesto", "\(n) over budget")
        case .firmaCierre:
            return uno ? L.t("1 cierre sin la segunda firma", "1 close missing its second signature")
                       : L.t("\(n) cierres sin la segunda firma", "\(n) closes missing their second signature")
        case .noEntro:
            return uno ? L.t("1 no entró por el mes cerrado", "1 didn’t go in: month closed")
                       : L.t("\(n) no entraron por el mes cerrado", "\(n) didn’t go in: month closed")
        case .bancoCambio:
            return uno ? L.t("1 mes cerrado que el banco cambió", "1 closed month the bank changed")
                       : L.t("\(n) meses cerrados que el banco cambió", "\(n) closed months the bank changed")
        }
    }

    var estadoVisual: Paleta.Estado {
        // Todo lo que está en la bandeja espera algo de ti; lo archivado ya no.
        self == .archivado ? .terminal : .pendiente
    }
    var color: Color { estadoVisual.color }
}

/// Qué hace un botón del detalle.
/// Qué hace un botón del detalle. **Cada caso es un comportamiento distinto**:
/// antes `aprobar`, `devolver` y `resolver` acababan los tres en la misma
/// llamada y solo cambiaba el texto del aviso, así que devolver un movimiento
/// al tesorero hacía lo mismo que aprobarlo. Y `pedir` no pedía nada a nadie:
/// enseñaba "Se pidió más información" y ahí acababa.
enum AccionKind: Equatable {
    /// Da el visto bueno: el movimiento pasa a `aprobado` y cuenta en los
    /// totales. **Solo tiene sentido en un movimiento pendiente**: las demás
    /// alertas no cuelgan del estado sino del dato, así que aprobar no las
    /// apagaría y el usuario pulsaría un botón que no cambia nada.
    case aprobar
    /// Abre la hoja de edición, que es donde se arregla el hueco. El nombre del
    /// botón dice qué se va a hacer allí ("Adjuntar y aprobar", "Vincular
    /// aportante"), no cómo se llama la pantalla que abre.
    case editar
    /// Devuelve al tesorero: pasa a `rechazado` y deja de contar en el mes.
    case devolver
    /// Lleva al corte que espera la segunda firma.
    case irAlCorte
    /// Sube el comprobante que falta y lo deja en el movimiento. Es lo único
    /// que apaga «gasto sin comprobante»: antes ese botón abría la hoja de
    /// editar, que no tiene dónde adjuntar nada (QA del 12-oct).
    case adjuntar
    /// Reactiva a un aportante dado de baja.
    case restaurar
    /// F10: abre el traspaso con este fondo en «A» y lo que falta.
    case traspaso
    /// F10: abre el gasto que lo dejó así, con su fondo a la mano.
    case cambiarFondo
    /// P8: lleva al presupuesto con la categoría elegida.
    case verPresupuesto
    /// P8: «Enterado» archiva el aviso.
    case enterado
    /// C15 y C17: abre el mes, donde se firma o se deja anotado.
    case verCierre
    /// C14: entra con el primer día del mes abierto más antiguo.
    case usarDiaAbierto
    /// C14: se descarta, con apunte en el Registro.
    case descartar
}

/// Un botón de acción del detalle ("Aprobar", "Editar", "Adjuntar comprobante"…).
struct AccionRevision: Identifiable, Equatable {
    var id: String { label }
    let label: String
    let kind: AccionKind
    var prominente: Bool = false
    /// La acción solo lleva a otra pantalla; no resuelve el pendiente. Se
    /// dibuja distinto: aprobar y navegar no pueden verse igual, y menos
    /// apiladas una tras otra.
    var navegacion: Bool = false
}

/// Resalte de un campo del detalle (verde para montos, rojo para faltantes).
enum ResalteCampo: Equatable { case ninguno, verde, rojo }

/// Un campo "etiqueta: valor" del detalle del asunto.
struct CampoRevision: Identifiable, Equatable {
    var id: String { label }
    let label: String
    let valor: String
    var resalte: ResalteCampo = .ninguno
}

/// Un asunto por revisar (bandeja de Tesorería/Secretaría).
struct Revision: Identifiable {
    let id: String
    let tipo: RevisionTipo
    let concepto: String        // "Ofrenda del domingo" / nombre del miembro
    let detalleLista: String    // subtítulo en la lista
    var archivado: Bool = false

    // Detalle
    let descripcion: String
    let seccionTitulo: String
    let campos: [CampoRevision]
    var seccionSecundaria: String? = nil        // duplicado: "EL OTRO MOVIMIENTO"
    var camposSecundarios: [CampoRevision] = []
    var notaPie: String? = nil
    let acciones: [AccionRevision]

    // Para la hoja "Editar ingreso/gasto" (solo movimientos)
    var esGasto: Bool = false
    var editImporte: String? = nil       // "8,420.00"
    var editCategoria: String? = nil
    var editMetodo: String? = nil
    var editAportante: String? = nil
    /// La ficha del padrón del aportante (`members.uid`). Es lo que mira la
    /// regla de «aportante sin vincular»: con solo el nombre, vincular desde la
    /// bandeja no apagaba nunca el aviso.
    var editMemberUid: String? = nil
    /// **La nota del movimiento, que es lo que la hoja llama "Concepto".**
    /// Va aparte de `concepto` a propósito: ese es el TITULAR de la lista y sale
    /// compuesto de categoría y persona (`Movimiento.titular`), o sea que no es
    /// un campo que exista para escribirlo. La hoja prellenaba el campo con el
    /// titular, así que guardarlo habría metido "Misiones · Iglesia La
    /// Esperanza" dentro de la nota. La hoja de alta ya mapea su "Concepto" a
    /// `nota`; ahora las dos coinciden.
    var editNota: String? = nil
    /// La fecha del movimiento. La hoja la ofrece con un `DatePicker` y hasta
    /// ahora no se escribía en ninguna parte.
    var editFecha: Date? = nil

    /// Mensaje del toast al resolver con la acción primaria (kind .resolver).
    var toastResuelto: String = ""

    /// El aviso de fondo (F10): cuál, cuánto le falta para volver a $0.00 y
    /// el gasto que lo dejó así.
    var fondoId: String? = nil
    var faltante: Centavos = 0
    var movimientoId: String? = nil
    /// El aviso de presupuesto (P8): el mes `"YYYY-MM"` y la categoría.
    var presupuestoMes: String? = nil
    var presupuestoCategoria: String? = nil
    /// Los del cierre: su mes, la cifra de la fila y, en C14, lo que no entró.
    var cierrePeriodo: String? = nil
    var cifra: Centavos? = nil
    var noEntro: NoEntro? = nil
    var ficha: FichaNoEntro? = nil

    var editable: Bool { editImporte != nil }
}

// MARK: - Igualdad

/// **La igualdad de un asunto es su CONTENIDO, no su id.**
///
/// Aquí había `static func == (l, r) { l.id == r.id }`, y eso hace que SwiftUI
/// dé por buena la vista que ya tiene: dos asuntos con el mismo id y distinto
/// importe son "iguales", así que corregir la cifra escribía el dato y **la
/// pantalla se quedaba con la vieja**. Medido con la app corriendo el 9-sep: el
/// log decía `asuntos(): 106 vale 100` mientras la ficha seguía enseñando
/// −$600.00, y salir del detalle y volver a entrar tampoco lo refrescaba.
///
/// **Solo se toca `Revision`.** El mismo `==` por id está escrito en
/// `Movimiento`, `Aportante`, `Acta`, `Servicio`, `Corte`, `Miembro` y
/// `Apunte`, y cambiarlos todos mueve los `Picker`, los `onChange` y los `Set`
/// de la app entera: eso es una decisión de Iván con una tanda de regresión
/// detrás, y está anotado como tal en `docs/CONTEXTO.md` §0.-7. Aquí se puede
/// hacer suelto porque **`Revision` no está en ningún `Set` ni en ningún
/// `onChange`** —comprobado con grep— y su `Identifiable` sigue siendo el id,
/// que es lo que usan `ForEach` y `.sheet(item:)`.
///
/// El `hash` sigue siendo el id a propósito: dos asuntos iguales tienen el mismo
/// id, así que sigue cumpliendo que lo igual comparta hash, y no cambia el
/// comportamiento de nada que ya lo estuviera usando.
extension Revision: Equatable {
    static func == (l: Revision, r: Revision) -> Bool {
        l.id == r.id && l.tipo == r.tipo && l.concepto == r.concepto
            && l.detalleLista == r.detalleLista && l.archivado == r.archivado
            && l.descripcion == r.descripcion && l.seccionTitulo == r.seccionTitulo
            && l.campos == r.campos && l.seccionSecundaria == r.seccionSecundaria
            && l.camposSecundarios == r.camposSecundarios && l.notaPie == r.notaPie
            && l.acciones == r.acciones && l.esGasto == r.esGasto
            && l.editImporte == r.editImporte && l.editCategoria == r.editCategoria
            && l.editMetodo == r.editMetodo && l.editAportante == r.editAportante
            && l.editMemberUid == r.editMemberUid
            && l.editNota == r.editNota && l.editFecha == r.editFecha
            && l.toastResuelto == r.toastResuelto
            && l.fondoId == r.fondoId && l.faltante == r.faltante && l.movimientoId == r.movimientoId
            && l.presupuestoMes == r.presupuestoMes && l.presupuestoCategoria == r.presupuestoCategoria
            && l.cierrePeriodo == r.cierrePeriodo && l.cifra == r.cifra && l.noEntro == r.noEntro && l.ficha == r.ficha
    }
}

extension Revision: Hashable {
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}
