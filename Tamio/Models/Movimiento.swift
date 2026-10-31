import Foundation

/// El punto de la revisión en que está un movimiento. Los rawValue son los que
/// viajan a `transactions.estado`.
enum EstadoRevision: String {
    case pendiente, aprobado, rechazado

    var etiqueta: String {
        switch self {
        case .pendiente: return L.t("Espera visto bueno", "Awaiting approval")
        case .aprobado:  return L.t("Aprobado", "Approved")
        case .rechazado: return L.t("Devuelto al tesorero", "Returned to treasurer")
        }
    }
}

/// Un movimiento completo, como lo pide la pantalla Ingresos/Gastos del handoff:
/// además de lo de la lista, trae los campos del detalle, la nota, el estado de
/// depósito, el comprobante y el rastro de auditoría.
struct Movimiento: Identifiable {
    /// `var` (no `let`): al crear un movimiento nuevo se manda con id vacío
    /// y Supabase asigna el UID real en el INSERT.
    var id: String
    let tipo: TipoMovimiento
    /// Categoría corta para el titular y el punto ("Diezmo", "Servicios").
    /// `var`: la bandeja "Por revisar" la asigna cuando un movimiento llegó sin
    /// ella —lo típico al importar un CSV con la columna en blanco—.
    var categoria: String
    /// **Los siete campos que la bandeja «Por revisar» corrige.**
    ///
    /// `persona`, `metodo`, `monto`, `fecha`, `miembro`, `categoriaCompleta` y
    /// `nota` eran `let`. No era una decisión: nadie los escribía porque
    /// `RevisarCalculado.actualizar` solo tocaba `categoria`, así que la hoja
    /// "Editar ingreso/gasto" ofrecía seis campos y tiraba cinco. Ahora se
    /// escriben, y por eso son `var` — como ya lo eran `categoria`, `folio`,
    /// `sinDepositar`, `comprobante`, `pagadoA` y `estadoRevision`, cada uno
    /// por su motivo.
    var persona: String?
    /// `var` por el mismo motivo que `id`: el número definitivo lo asigna el
    /// contador del servidor al guardar, no la hoja de captura.
    var folio: String
    var metodo: String
    var monto: Centavos
    let hora: String            // "11:20"
    var fecha: Date
    let registradoPor: String
    /// Valores largos del detalle.
    var miembro: String?
    var categoriaCompleta: String
    var nota: String?
    /// **Derivado, no capturado.** Un ingreso está "sin depositar" mientras
    /// ningún corte YA DEPOSITADO lo reclame. No es una casilla que alguien
    /// marca: es una ausencia en la tabla puente `corte_movimientos`. `var`
    /// porque el repositorio lo resuelve al leer — antes valía `tipo ==
    /// .ingreso`, así que TODO ingreso salía sin depositar para siempre.
    var sinDepositar: Bool
    var comprobante: String?    // "sobre-1042.jpg" — var: se puede adjuntar/reemplazar
    let auditoria: [AuditEntry]
    // Campos adicionales del formulario completo
    var pagadoA: String? = nil          // beneficiario del gasto (required para gastos)
    var rfc: String? = nil
    var notasAuditoria: String? = nil
    /// **En qué punto de la revisión está.** Tres valores, los mismos que
    /// `transactions.estado` en Supabase: `pendiente` espera visto bueno,
    /// `aprobado` cuenta en los totales, `rechazado` fue devuelto al tesorero y
    /// NO cuenta en ningún sitio.
    ///
    /// Antes solo existía `marcadoPendiente`, un booleano, así que "devolver al
    /// tesorero" no tenía dónde escribirse: la bandeja hacía lo mismo que
    /// aprobar y solo cambiaba el texto del aviso. Dos acciones opuestas con el
    /// mismo efecto.
    var estadoRevision: EstadoRevision = .aprobado

    /// Conveniencia sobre `estadoRevision`, para no reescribir los sitios que
    /// solo preguntan "¿espera visto bueno?".
    var marcadoPendiente: Bool {
        get { estadoRevision == .pendiente }
        set { estadoRevision = newValue ? .pendiente : .aprobado }
    }
    var incluidoEnCorte: Bool = true
    /// Solo ingresos. **Por omisión NO**, igual que la hoja de captura y que la
    /// app web (`emitir_constancia` nace en 0). Estaba en `true` aquí, y como
    /// la bandeja avisa de "aportante sin vincular" cuando un ingreso va a la
    /// constancia y no tiene miembro, ese default hacía saltar la regla en
    /// TODOS los ingresos de golpe.
    var darConstanciaAnual: Bool = false
    /// **Se repite cada mes, y nada más: no sabe desde cuándo ni hasta cuándo.**
    ///
    /// Con un booleano suelto no se puede saber si un recurrente VENCIÓ, que es
    /// lo que la bandeja tendría que avisar: "el pago de la luz se repite cada
    /// mes y este mes no está". Hacen falta dos datos que hoy no existen —desde
    /// qué mes se repite y cuál fue el último generado— y probablemente una
    /// tabla propia, porque un recurrente no es un movimiento: es la regla que
    /// los crea.
    ///
    /// Por eso "Por revisar" NO tiene la regla de recurrente vencido. Estuvo
    /// declarada en `RevisionTipo` con etiqueta e inicial, sin que nada la
    /// generara nunca; se quitó de allí y la deuda queda escrita aquí, que es
    /// donde se va a resolver. Mientras tanto el interruptor de la hoja de
    /// captura guarda la intención, y el detalle la enseña.
    var repiteMensual: Bool = false
    /// **Qué serie recurrente lo generó**, si lo generó alguna. Apunta a
    /// `MovimientoRecurrente.id` y viaja a `transactions.recurrente_uid`.
    ///
    /// Sirve para lo que un movimiento suelto no puede: cambiarle el importe a
    /// una renta entera cuando sube, o retirar la serie completa cuando el
    /// contrato acaba. Sin este vínculo, los movimientos que genera un
    /// recurrente son indistinguibles de los capturados a mano.
    var recurrenteId: String? = nil
    /// Claves que la pantalla no edita pero que viven en la fila remota. Se
    /// arrastran en el round-trip porque, si no, una edición cualquiera las
    /// sobrescribe con nulo y se pierde el vínculo con el miembro y el
    /// desglose de la categoría.
    var memberUid: String? = nil
    var subcategoria: String? = nil
    /// Nombre del aportante que no tiene ficha en el padrón (un visitante, una
    /// aseguradora). Excluyente con `memberUid`: si está en el padrón se usa el
    /// uid y esto queda nulo.
    var aportanteNombre: String? = nil
    /// **De qué importación vino**, si vino de un CSV: el `uid` de
    /// `importaciones`. Null en todo lo capturado a mano. Lo pone el
    /// importador al crear y no cambia después (el servidor tampoco deja):
    /// Por revisar se fía de él para no pedirle el recibo a un gasto de hace
    /// seis meses, y «Deshacer esta importación» para saber qué dar de baja.
    var importacion: String? = nil
    /// **De qué fondo es el dinero**: el `uid` de `fondos`. Null = el Fondo
    /// general, que no tiene fila (ver `Fondo`). Sí se cambia después: quien
    /// captura se equivoca de fondo y lo corrige, y el aviso de «restringido en
    /// negativo» se arregla cambiando el fondo del gasto.
    var fondo: String? = nil

    /// La categoría como identidad y no como texto: es lo que eligen el ícono
    /// y el color. `nil` si la iglesia la escribió a mano y no se parece a
    /// ninguna del catálogo.
    var claveCategoria: CategoriaClave? { Catalogos.clave(deEtiqueta: categoria) }

    /// La forma del dinero. Es lo que decide si suma en el chip de efectivo o
    /// en el de cheques del corte.
    var claveMetodo: Catalogos.MetodoClave? { Catalogos.clave(deMetodo: metodo) }
    var esEfectivo: Bool { claveMetodo == .efectivo }
    var esCheque: Bool { claveMetodo == .cheque }
    /// "Cheque 8823" → "8823". El número que pide el banco en la ficha.
    var numeroCheque: String? { Catalogos.numeroDeCheque(metodo) }

    /// **La categoría en la lengua de la app, no la clave guardada.** Desde el
    /// 13-sep se guarda `diezmo`, no `Tithe`; esto la pintaba tal cual, así que
    /// con la app en inglés las listas decían «diezmo · Marcos Rios» mientras
    /// la dona de Inicio y la ficha decían «Tithe». Y al editar un asunto de
    /// Por revisar —que reescribe la clave— la fila cambiaba de nombre.
    /// `etiquetaDeCategoria` deja igual lo que no reconoce: una categoría que
    /// se inventó la iglesia se llama como su dueño la llamó.
    var titular: String {
        let cat = Catalogos.etiquetaDeCategoria(categoria)
        if let persona, !persona.isEmpty { return "\(cat) · \(persona)" }
        return cat
    }
    /// El método en el idioma de ahora: se guarda como se capturó, y en Inicio
    /// salía «Folio 84 · Cash» con la app en español.
    var subtitulo: String { "Folio \(folio) · \(Catalogos.etiquetaDeMetodo(metodo))" }
    var esIngreso: Bool { tipo == .ingreso }
}

extension Movimiento: Hashable {
    // **La igualdad es el CONTENIDO, no el id.** Swift la sintetiza a partir de
    // todos los campos; aquí había `l.id == r.id`, y con eso SwiftUI da por
    // buena la vista que ya tiene: dos fichas con el mismo id y distinto
    // contenido son "iguales", así que se cambiaba un dato y la pantalla seguía
    // enseñando el viejo. Visto por Iván en su iPhone el 10-sep: la ficha de un
    // donativo decía "Folio P-9" —sin subir— mientras la lista y el servidor ya
    // decían "Folio 9".
    //
    // **El `hash` sigue siendo el id a propósito:** dos valores iguales tienen
    // el mismo id, así que se cumple que lo igual comparta hash, y nada de lo
    // que ya lo usara cambia de comportamiento.
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// Una entrada del rastro de auditoría (título + detalle).
///
/// `Equatable` porque `Movimiento` la lleva dentro y su igualdad es por
/// contenido: sin esto, cambiar el rastro no redibujaría la ficha.
struct AuditEntry: Identifiable, Equatable {
    let id: String
    let titulo: String
    let detalle: String
}

/// Una línea del historial de un movimiento, ya para enseñar.
struct LineaHistorial: Equatable {
    let texto: String
    /// Lo que cambió, en una edición: «Importe: $450.00 → $500.00».
    var detalle: String? = nil
    let cuando: String
}

/// Lo que el servidor apuntó de un movimiento (`public.transaction_historial`,
/// que escribe un disparador: ninguna app lo puede falsear).
struct EventoMovimiento: Equatable {
    /// creado · editado · aprobado · devuelto · pendiente · comprobante ·
    /// eliminado · restaurado
    let accion: String
    /// `campo → [antes, después]`, con los valores como se guardan: el importe
    /// en céntimos, la categoría y el método por su clave o como se capturó.
    let cambios: [String: [String?]]
    let quien: String?
    let cuando: Date?

    static func cambios(deJSON texto: String) -> [String: [String?]] {
        (try? JSONDecoder().decode([String: [String?]].self, from: Data(texto.utf8))) ?? [:]
    }

    static func fecha(_ texto: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: texto) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: texto) ?? Fechas.diaDeCalendario(texto)
    }

    /// La frase de la línea: «Editado por Ana», o sin «por» si escribió el
    /// servidor (el banco, el panel).
    var texto: String {
        func por(_ es: String, _ en: String) -> String {
            guard let quien, !quien.isEmpty else { return L.t(es, en) }
            return L.t("\(es) por \(quien)", "\(en) by \(quien)")
        }
        switch accion {
        case "creado":      return por("Registrado", "Recorded")
        case "editado":     return por("Editado", "Edited")
        case "aprobado":    return por("Aprobado", "Approved")
        case "devuelto":    return por("Devuelto al tesorero", "Returned to treasurer")
        case "pendiente":   return por("Marcado para revisar", "Flagged for review")
        case "eliminado":   return por("Dado de baja", "Deleted")
        case "restaurado":  return por("Restaurado", "Restored")
        case "comprobante":
            let par = cambios["comprobante"] ?? []
            let antes = par.first ?? nil, despues = par.count > 1 ? par[1] : nil
            if antes == nil { return por("Comprobante adjuntado", "Receipt attached") }
            if despues == nil { return por("Comprobante quitado", "Receipt removed") }
            return por("Comprobante reemplazado", "Receipt replaced")
        default:            return por("Cambiado", "Changed")
        }
    }

    /// **Qué cambió, campo por campo y en el idioma de quien mira.** Solo en
    /// las ediciones. El orden es el de la ficha, no el del JSON.
    var detalle: String? {
        guard accion == "editado", !cambios.isEmpty else { return nil }
        let orden: [(clave: String, rotulo: String)] = [
            ("monto", L.t("Importe", "Amount")), ("tipo", L.t("Tipo", "Type")),
            ("categoria", L.t("Categoría", "Category")), ("subcategoria", L.t("Subcategoría", "Subcategory")),
            ("fecha", L.t("Fecha", "Date")), ("metodo", L.t("Método", "Method")),
            ("persona", L.t("Aportante", "Contributor")), ("beneficiario", L.t("Pagado a", "Paid to")),
            ("rfc", L.t("ID fiscal", "Tax ID")), ("concepto", L.t("Concepto", "Concept")),
            ("detalle", L.t("Detalle", "Detail")), ("notas", L.t("Notas", "Notes")),
        ]
        let conocidas = Set(orden.map(\.clave))
        let lineas = (orden + cambios.keys.filter { !conocidas.contains($0) }.sorted().map { ($0, $0) })
            .compactMap { c -> String? in
                guard let par = cambios[c.clave] else { return nil }
                let antes = par.first ?? nil, despues = par.count > 1 ? par[1] : nil
                return "\(c.rotulo): \(Self.legible(c.clave, antes)) → \(Self.legible(c.clave, despues))"
            }
        return lineas.isEmpty ? nil : lineas.joined(separator: "\n")
    }

    private static func legible(_ campo: String, _ valor: String?) -> String {
        guard let valor, !valor.isEmpty else { return "—" }
        switch campo {
        case "monto":     return Int(valor).map { Money.fmt(Centavos($0)) } ?? valor
        case "tipo":      return valor == "ingreso" ? L.t("Ingreso", "Income")
                               : valor == "gasto" ? L.t("Gasto", "Expense") : valor
        case "categoria": return Catalogos.etiquetaDeCategoria(valor)
        case "metodo":    return Catalogos.etiquetaDeMetodo(valor)
        case "fecha":     return Fechas.diaDeCalendario(valor).map(Fechas.corta) ?? valor
        default:          return valor
        }
    }
}

extension Movimiento {
    /// **El historial de un movimiento**, el mismo en los tres aparatos.
    ///
    /// Junta dos fuentes. La primera, lo que apunta el servidor
    /// (`eventos`, de `public.transaction_historial`): quién lo creó, lo
    /// editó y qué cambió, lo aprobó, le puso comprobante o lo dio de baja. La
    /// segunda, lo que se deduce de otras tablas: el corte, el depósito y el
    /// banco. `auditoria` no sirve para esto: se arma en memoria al crear el
    /// movimiento y llega vacía en cuanto se relee (foto de Iván, 26-oct).
    ///
    /// Los movimientos de antes del 26-oct no tienen eventos: para ellos el
    /// «Registrado» sale de `registradoPor` y la fecha del movimiento, como
    /// hasta ahora.
    func historial(corte: OfflineDepositosRepository.CorteDeMovimiento?,
                   linea: BancoLineaFila?,
                   eventos: [EventoMovimiento] = []) -> [LineaHistorial] {
        let dia = L.formateador(L.t("d MMM", "MMM d"))
        let reloj = L.formateador("HH:mm")
        // Lo que solo tiene día (corte, depósito, banco) se ordena al final
        // de ese día: lo apuntado a una hora concreta ese mismo día —el alta,
        // una edición— casi siempre fue antes.
        func finDe(_ d: Date) -> Date { d.addingTimeInterval(24 * 3600 - 1) }
        func corto(_ d: Date) -> String { dia.string(from: d).replacingOccurrences(of: ".", with: "") }
        var e: [(orden: Date, linea: LineaHistorial)] = []

        if !eventos.contains(where: { $0.accion == "creado" }) {
            e.append((fecha, LineaHistorial(
                texto: registradoPor.isEmpty ? L.t("Registrado", "Recorded")
                                             : L.t("Registrado por \(registradoPor)", "Recorded by \(registradoPor)"),
                cuando: hora.isEmpty ? corto(fecha) : "\(corto(fecha)), \(self.hora)")))
        }
        for ev in eventos {
            let cuando = ev.cuando.map { "\(corto($0)), \(reloj.string(from: $0))" } ?? ""
            e.append((ev.cuando ?? fecha, LineaHistorial(texto: ev.texto, detalle: ev.detalle, cuando: cuando)))
        }
        if let c = corte {
            let d = finDe(Fechas.diaDeCalendario(c.fecha) ?? fecha)
            e.append((d, LineaHistorial(texto: L.t("En el corte «\(c.titulo)»", "In the batch “\(c.titulo)”"),
                                        cuando: Fechas.diaLegibleCorto(c.fecha))))
            if c.depositado {
                let dd = c.fechaDeposito.flatMap(Fechas.diaDeCalendario).map(finDe) ?? d
                e.append((dd, LineaHistorial(texto: L.t("Depositado en el banco", "Deposited at the bank"),
                                             cuando: c.fechaDeposito.map(Fechas.diaLegibleCorto) ?? "")))
            }
        }
        if let linea {
            e.append((finDe(Fechas.diaDeCalendario(linea.fecha) ?? fecha),
                      LineaHistorial(texto: L.t("Visto en el banco", "Seen at the bank"),
                                     cuando: Fechas.diaLegibleCorto(linea.fecha))))
        }
        // Por fecha, y a igual fecha en el orden en que se añadieron: así lo
        // del mismo día sale en el orden natural (registrado, corte, banco).
        return e.enumerated()
            .sorted { $0.element.orden != $1.element.orden ? $0.element.orden < $1.element.orden : $0.offset < $1.offset }
            .map(\.element.linea)
    }
}
