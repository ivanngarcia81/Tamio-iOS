import SwiftUI

// MARK: - Actas

/// **Siete estados aquí, cinco en el web.** Se guardan LOS SIETE en la base
/// local —por eso el `String` de respaldo— y la traducción a los cinco del web
/// se hace al subir, que es donde se traduce todo lo demás.
///
/// Guardar directamente la clave del web perdía el matiz nada más recargar:
/// firmar un acta la enseñaba como "Aprobada" al volver a entrar, porque
/// `firmada` sube como `aprobada` y volvía como `aprobada`. Lo cazó una
/// prueba, no se vio en pantalla.
/// `CaseIterable` desde el 21-sep: el selector de estado del Mac ofrece **los
/// siete**, que son los del web. El handoff los recortaba a tres y eso habría
/// escrito en la columna estados que allá no significan nada.
enum EstadoActa: String, Equatable, CaseIterable {
    case borrador, pendienteAprobacion, aprobada, enmendada, archivada, firmada, cerrada

    var etiqueta: String {
        switch self {
        case .borrador:            return L.t("Borrador", "Draft")
        case .pendienteAprobacion: return L.t("Pendiente", "Pending approval")
        case .aprobada:            return L.t("Aprobada", "Approved")
        case .enmendada:           return L.t("Enmendada", "Amended")
        case .archivada:           return L.t("Archivada", "Archived")
        case .firmada:             return L.t("Firmada", "Signed")
        case .cerrada:             return L.t("Cerrada", "Closed")
        }
    }
    var estadoVisual: Paleta.Estado {
        switch self {
        // Las dos esperan algo de ti, y llevaban dos naranjas distintos.
        case .borrador, .pendienteAprobacion: return .pendiente
        case .aprobada, .firmada:             return .correcto
        case .enmendada:                      return .informativo
        case .archivada, .cerrada:            return .terminal
        }
    }
    var color: Color { estadoVisual.color }

    /// **La clave del web**, que solo tiene cinco estados:
    /// `borrador | pendiente | aprobada | corregida | archivada`.
    ///
    /// Aquí hay siete porque el iOS separa dos pasos que allá no son estados:
    /// `firmada` —el web guarda las firmas en su propia columna `firmas`, y
    /// un acta con firmas es una acta aprobada— y `cerrada`, que allá es
    /// archivarla. Se mandan como `aprobada` y `archivada`. Es una pérdida
    /// consciente: el matiz vive en la columna `firmas`, que es donde el web
    /// lo busca.
    var clave: String {
        switch self {
        case .borrador:            return "borrador"
        case .pendienteAprobacion: return "pendiente"
        case .aprobada, .firmada:  return "aprobada"
        case .enmendada:           return "corregida"
        case .archivada, .cerrada: return "archivada"
        }
    }

    init(clave: String) {
        switch clave {
        case "pendiente":  self = .pendienteAprobacion
        case "aprobada":   self = .aprobada
        case "corregida":  self = .enmendada
        case "archivada":  self = .archivada
        // Lo desconocido vuelve como borrador: es el estado que no afirma
        // nada, y dar por aprobada un acta que no se entendió sería peor.
        default:           self = .borrador
        }
    }
}

/// **Los tres renglones de firma de un acta**, en el orden en que se imprimen.
/// Las claves son las del web (`ROLES_FIRMA_ACTA` en `src/db.ts`).
enum RolFirmaActa: String, CaseIterable, Identifiable {
    case preside, secretario, testigo
    var id: String { rawValue }

    var etiqueta: String {
        switch self {
        case .preside:    return L.t("Preside", "Chair")
        case .secretario: return L.t("Secretario de actas", "Recording secretary")
        case .testigo:    return L.t("Testigo", "Witness")
        }
    }

    init(clave: String) { self = RolFirmaActa(rawValue: clave) ?? .testigo }
}

/// Quién ha firmado un acta. **No es la imagen de una firma** —eso es
/// `FirmasLocales`, que a propósito no se sincroniza—: es la casilla de que
/// esa persona ya firmó, y el día. Igual que `ActaFirma` en el web.
struct FirmaActa: Identifiable, Hashable {
    let rol: RolFirmaActa
    var firmado: Bool
    /// `"YYYY-MM-DD"`, el día en que firmó. Nulo mientras no haya firmado.
    var fecha: String?

    var id: String { rol.rawValue }
}

struct AcuerdoActa: Identifiable, Equatable {
    let id: Int
    let texto: String
}

/// **Un acta guarda sus campos, no su prosa.**
///
/// Antes tenía siete: folio, tipo, una fecha ya escrita para leer, el número
/// de acuerdos, el estado, un `cuerpo` de texto corrido y los acuerdos. El
/// formulario recogía QUINCE —lugar, horas, quién preside, quién levanta el
/// acta, presentes, ausentes, invitados, quórum, orden del día, resumen,
/// mociones, confidencial— y los fundía todos en ese `cuerpo` antes de
/// devolver el acta. Se veían en pantalla y no existían en ninguna parte:
/// no se podían editar, ni buscar, ni mandar al web, que sí tiene una columna
/// para cada uno.
///
/// Ahora se guardan como los guarda el web (`public.actas`) y `cuerpo` se
/// CALCULA de ellos. Es la regla de siempre: si dos cosas tienen que decir lo
/// mismo, una se deriva de la otra.
struct Acta: Identifiable, Hashable {
    let id: String
    let folio: String
    /// La clave del catálogo del web, no la etiqueta traducida. Ver
    /// `TipoActa`: se guardaba "Consejo" y en inglés "Council", así que la
    /// misma acta cambiaba de tipo al cambiar de idioma.
    let tipo: TipoActa
    /// `"YYYY-MM-DD"`, como en el web. Era la fecha ya escrita —"21 de
    /// agosto"— y con eso no se puede ordenar, ni filtrar, ni guardar.
    let fecha: String
    var estado: EstadoActa
    /// `var`: desde el handoff 9 los acuerdos se añaden desde la ficha del
    /// iPad, sobre el borrador.
    var items: [AcuerdoActa]
    var tituloPersonalizado: String? = nil

    // Lo que el formulario recogía y se perdía.
    var lugar: String = ""
    var horaInicio: String? = nil
    var horaCierre: String? = nil
    var preside: String = ""
    var secretario: String = ""
    /// **El tercer firmante, y faltaba en el modelo.**
    ///
    /// La columna `testigo` existe en `acta` desde siempre y el repositorio la
    /// conservaba a ciegas —`testigo: previa?.testigo ?? ""`—, o sea que se
    /// respetaba lo que hubiera escrito el web y **no había forma de ponerlo
    /// desde la app**. El handoff del Mac pide los tres roles que firman —quien
    /// preside, quien levanta el acta y el testigo—, así que ahora viaja.
    var testigo: String = ""
    var presentes: [String] = []
    var ausentes: [String] = []
    var invitados: [String] = []
    var quorum: Bool = false
    var agenda: String = ""
    var resumen: String = ""
    var mociones: [String] = []
    var confidencial: Bool = false
    /// **Quién ha firmado.** La hoja de firmas las recogía en un `Set` en
    /// memoria y al terminar solo cambiaba el estado a "Firmada": el acta
    /// decía que estaba firmada y no constaba nadie. La columna del web
    /// llevaba tiempo viajando vacía.
    var firmas: [FirmaActa] = []

    /// **Cuándo se guardó, en ISO.** La pantalla decía "Guardado hace 2
    /// minutos" escrito a mano bajo cada borrador: lo decía de un acta recién
    /// tecleada y de una de hace tres meses, con las mismas cuatro palabras.
    /// El dato estaba en `acta.actualizadoEn` de la base y no llegaba hasta
    /// aquí. `nil` mientras no se haya guardado nunca.
    var actualizadoEn: String? = nil

    /// **Se cuentan, no se guardan.** Iba como un `Int` propio al lado de
    /// `items`: dos números sobre lo mismo que podían discrepar, que es
    /// exactamente lo que ya pasó en los informes de membresía.
    var acuerdos: Int { items.count }

    /// "Guardado hace 5 min" · "Guardado el 21 ago 2026". **Relativo mientras
    /// es reciente y con fecha cuando ya no lo es**: "hace 94 días" no dice
    /// nada que "el 5 de junio" no diga mejor.
    var guardadoLegible: String? {
        guard let actualizadoEn,
              let fecha = ISO8601DateFormatter().date(from: actualizadoEn) else { return nil }
        let minutos = Int(Date().timeIntervalSince(fecha) / 60)
        if minutos < 1  { return L.t("Guardado hace un momento", "Saved just now") }
        if minutos < 60 { return L.t("Guardado hace \(minutos) min", "Saved \(minutos) min ago") }
        let horas = minutos / 60
        if horas < 24 {
            return horas == 1 ? L.t("Guardado hace 1 hora", "Saved 1 hour ago")
                              : L.t("Guardado hace \(horas) horas", "Saved \(horas) hours ago")
        }
        let f = DateFormatter()
        f.locale = L.locale
        f.dateStyle = .medium
        return L.t("Guardado el \(f.string(from: fecha))", "Saved \(f.string(from: fecha))")
    }

    var titulo: String {
        if let t = tituloPersonalizado, !t.isEmpty { return t }
        return L.t("Acta \(folio) · \(tipo.etiqueta)", "Minutes \(folio) · \(tipo.etiqueta)")
    }

    /// **Sin el estado**: lo dice la pastilla de la fila, al lado, y repetirlo
    /// cortaba el título —"Minutes 2026-07 · Asse…"—. Lo que queda es lo que la
    /// pastilla NO dice: cuándo fue y cuántos acuerdos salieron.
    var subtitulo: String {
        let ac = acuerdos == 0 ? ""
            : acuerdos == 1 ? " · 1 \(L.t("acuerdo", "agreement"))"
            : " · \(acuerdos) \(L.t("acuerdos", "agreements"))"
        return "\(fechaLegible)\(ac)"
    }

    /// `"21 de agosto"` · `"August 21"`. En UTC como el resto de fechas
    /// guardadas; ver `Fechas.diaLegible`.
    var fechaLegible: String {
        guard let d = Fechas.desdeTexto(fecha) else { return fecha }
        let f = L.formateador(L.t("d 'de' MMMM", "MMMM d"))
        f.timeZone = TimeZone(identifier: "UTC")
        return f.string(from: d)
    }

    /// El acta redactada. **Se arma de los campos cada vez**, así que corregir
    /// el lugar o añadir un ausente cambia el texto; antes el `cuerpo` se
    /// escribía una vez al crear el acta y se quedaba con lo de aquel día.
    var cuerpo: String {
        let fmtLargo = L.formateador(L.t("d 'de' MMMM 'de' yyyy", "MMMM d, yyyy"))
        fmtLargo.timeZone = TimeZone(identifier: "UTC")
        let fechaLarga = Fechas.desdeTexto(fecha).map { fmtLargo.string(from: $0) } ?? fecha

        let horaTxt = horaInicio.map {
            L.t(", a las \($0) horas", ", at \($0)")
        } ?? ""
        let cierreTxt = horaCierre.map {
            L.t(" Cierre: \($0) h.", " Close: \($0).")
        } ?? ""
        let donde = lugar.isEmpty ? "" : L.t(" en \(lugar)", " at \(lugar)")
        let pres = presentes.isEmpty
            ? L.t("los miembros convocados", "the members convened")
            : presentes.joined(separator: ", ")

        var partes: [String] = []
        partes.append(L.t(
            """
            El \(fechaLarga)\(horaTxt) se celebró \(tipo.fraseEnActa)\(donde).\(cierreTxt)
            Presidió: \(preside.isEmpty ? "—" : preside). Secretaria de actas: \(secretario.isEmpty ? "—" : secretario).
            Miembros presentes: \(pres).
            """,
            """
            On \(fechaLarga)\(horaTxt), \(tipo.fraseEnActa) was held\(donde).\(cierreTxt)
            Presided by: \(preside.isEmpty ? "—" : preside). Recording secretary: \(secretario.isEmpty ? "—" : secretario).
            Members present: \(pres).
            """
        ))
        if !ausentes.isEmpty {
            partes.append(L.t("Ausentes: \(ausentes.joined(separator: ", ")).",
                              "Absent: \(ausentes.joined(separator: ", "))."))
        }
        if !invitados.isEmpty {
            partes.append(L.t("Invitados: \(invitados.joined(separator: ", ")).",
                              "Guests: \(invitados.joined(separator: ", "))."))
        }
        if !agenda.isEmpty {
            partes.append(L.t("Orden del día:\n\(agenda)", "Agenda:\n\(agenda)"))
        }
        if !resumen.isEmpty { partes.append(resumen) }
        if !mociones.isEmpty {
            let lista = mociones.map { "· \($0)" }.joined(separator: "\n")
            partes.append(L.t("Mociones y propuestas:\n\(lista)",
                              "Motions and proposals:\n\(lista)"))
        }
        return partes.joined(separator: "\n\n")
    }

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

/// El catálogo de tipos de acta del web (`Acta.tipo` en `src/db.ts`). Se
/// guardaba la ETIQUETA traducida —"Consejo", y en inglés "Council"—, así que
/// la misma acta cambiaba de tipo al cambiar de idioma y ninguno de los dos
/// valores era el que el web sabe leer.
enum TipoActa: String, CaseIterable, Equatable {
    case administrativa, lideres, asamblea, pastoral, eleccion
    case nombramiento, recepcion, compraventa, presupuesto, disciplina, otra

    var etiqueta: String {
        switch self {
        case .administrativa: return L.t("Administrativa", "Administrative")
        case .lideres:        return L.t("Consejo", "Council")
        case .asamblea:       return L.t("Asamblea", "Assembly")
        case .pastoral:       return L.t("Pastoral", "Pastoral")
        case .eleccion:       return L.t("Elección", "Election")
        case .nombramiento:   return L.t("Nombramiento", "Appointment")
        case .recepcion:      return L.t("Recepción", "Reception")
        case .compraventa:    return L.t("Compraventa", "Purchase or sale")
        case .presupuesto:    return L.t("Presupuesto", "Budget")
        case .disciplina:     return L.t("Disciplina", "Discipline")
        case .otra:           return L.t("Extraordinaria", "Extraordinary")
        }
    }

    /// **El tipo dicho dentro de la frase del acta, con su artículo.**
    ///
    /// El cuerpo decía "se reunió el \(tipo.lowercased())", que funcionaba
    /// cuando los tipos eran "Consejo" o "Directiva". Con el catálogo del web
    /// —administrativa, pastoral, elección— salió "se reunió el
    /// administrativa": el artículo no concuerda y varias etiquetas son
    /// adjetivos, no sustantivos. Se dice entero aquí en vez de pegar un
    /// artículo fijo a una etiqueta que no se sabe cómo es.
    var fraseEnActa: String {
        switch self {
        case .administrativa: return L.t("la reunión administrativa", "the administrative meeting")
        case .lideres:        return L.t("el consejo", "the council")
        case .asamblea:       return L.t("la asamblea", "the assembly")
        case .pastoral:       return L.t("la reunión pastoral", "the pastoral meeting")
        case .eleccion:       return L.t("la elección", "the election")
        case .nombramiento:   return L.t("el nombramiento", "the appointment")
        case .recepcion:      return L.t("la recepción de miembros", "the reception of members")
        case .compraventa:    return L.t("la sesión de compraventa", "the purchase or sale session")
        case .presupuesto:    return L.t("la reunión de presupuesto", "the budget meeting")
        case .disciplina:     return L.t("la sesión de disciplina", "the discipline session")
        case .otra:           return L.t("la sesión extraordinaria", "the extraordinary session")
        }
    }

    /// Lo que no se reconoce cae en `otra` en vez de tumbar la lista.
    init(clave: String) { self = TipoActa(rawValue: clave) ?? .otra }
}

// MARK: - Servicios

/// Cuánto del roster está cubierto. **Se deduce de los puestos**, no se
/// guarda: un estado escrito a mano y una lista de puestos son dos verdades
/// sobre lo mismo.
enum EstadoRoster: Equatable {
    case completo, parcial, sinAsignar

    /// **En mayúscula, como las demás píldoras.** Estas tres eran la única
    /// excepción de la app: las otras dos docenas —"Activo", "Baja",
    /// "Borrador", "Sin depositar", "Traslado en curso", "Primera visita"…—
    /// empiezan todas en mayúscula, y nada documentaba por qué estas no. Se
    /// cambian las tres juntas: dentro de su familia sí eran coherentes, y
    /// arreglar una sola habría roto eso también.
    ///
    /// Esta etiqueta solo se usa en la píldora de un servicio. Las frases de
    /// la agenda que dicen "10:00 · roster completo" son otra cosa —texto
    /// dentro de una oración— y siguen en minúscula, que es donde toca.
    var etiqueta: String {
        switch self {
        case .completo:   return L.t("Roster completo", "Full roster")
        case .parcial:    return L.t("Roster parcial", "Partial roster")
        case .sinAsignar: return L.t("Sin asignar", "Unassigned")
        }
    }
    var estadoVisual: Paleta.Estado {
        switch self {
        case .completo:   return .correcto
        case .parcial:    return .pendiente
        case .sinAsignar: return .terminal
        }
    }
    var color: Color { estadoVisual.color }
}

/// Un culto pasado con lo que se contó, para la gráfica del detalle.
struct AsistenciaServicio: Identifiable, Equatable {
    let id: String
    let fecha: String
    let presentes: Int
    let total: Int
    var pct: Double { total > 0 ? Double(presentes) / Double(total) : 0 }
}

/// Quién hace qué en un culto. Espejo de `servicio_puestos`.
///
/// `miembroId` es opcional a propósito, como allí: quien toca el bajo un
/// domingo puede no tener ficha. `nombre` se guarda igual, y es el que la
/// persona tenía ese día.
struct PuestoServicio: Identifiable, Hashable {
    let id: String
    var puesto: String          // clave de `Puestos`
    var nombre: String
    var miembroId: String?

    var asignado: Bool { !nombre.trimmingCharacters(in: .whitespaces).isEmpty }
    var etiqueta: String { Puestos.etiqueta(puesto) }
    var display: String { asignado ? nombre : L.t("Asignar encargado", "Assign person") }
}

/// Los puestos habituales de un culto. Catálogo ABIERTO como los del padrón:
/// una iglesia con "Proyección" la escribe y se guarda tal cual.
enum Puestos {
    static let habituales = ["predicacion", "alabanza", "ujieres", "ofrenda",
                             "sonido", "ninos", "oracion"]

    static func etiqueta(_ clave: String) -> String {
        switch clave {
        case "predicacion": return L.t("Predicación", "Preaching")
        case "alabanza":    return L.t("Alabanza", "Worship")
        case "ujieres":     return L.t("Ujieres", "Ushers")
        case "ofrenda":     return L.t("Ofrenda", "Offering")
        case "sonido":      return L.t("Sonido", "Sound")
        case "ninos":       return L.t("Niños", "Children")
        case "oracion":     return L.t("Oración", "Prayer")
        default:            return clave
        }
    }
}

struct PuntoOrden: Identifiable, Hashable {
    let id: String
    var posicion: Int
    var hora: String
    var titulo: String
    var encargado: String
}

/// Una persona que vino sin tener ficha. Viaja dentro de
/// `servicios.visitantes` como JSON, que es donde el web la guarda.
struct VisitanteServicio: Codable, Hashable, Identifiable {
    var id: String { nombre }
    var nombre: String
    var telefono: String?
    var correo: String?
    var invitadoPor: String?
    var primeraVisita: Bool = false
    var notas: String?

    enum CodingKeys: String, CodingKey {
        case nombre, telefono, correo, notas
        case invitadoPor   = "invitado_por"
        case primeraVisita = "primera_visita"
    }
}

/// Un culto: **la fila, con forma de fila.**
///
/// Antes tenía forma de pantalla —`diaSemana`, `numDia`, `hora`, `lugar`,
/// `titulo`— y ninguno de esos cinco existe en `servicios`. Lo que hay allí es
/// la fecha y el tipo; el titular y el día se calculan. `hora` y `lugar` se
/// van: el servidor no los tiene, y la hora de verdad está en el orden del
/// culto, punto por punto.
struct Servicio: Identifiable, Hashable {
    let id: String
    var fecha: String = ""        // "YYYY-MM-DD"
    var tipo: String = "dominical"
    var dirige = ""
    var predica = ""
    var tituloMensaje = ""
    var textoBiblico = ""
    var resumenMensaje = ""
    var participaciones: [String] = []
    var temaEscuela = ""
    var maestroEscuela = ""
    var visitantes: [VisitanteServicio] = []
    var ninos = 0
    var jovenes = 0
    var adultos = 0
    var eventos = ""
    /// De `servicioPuesto` y `servicioOrden`.
    var puestos: [PuestoServicio] = []
    var orden: [PuntoOrden] = []
    /// Lo que se contó, para la gráfica del detalle. Se cuenta, no se guarda.
    var historial: [AsistenciaServicio] = []

    // MARK: Derivados

    var titulo: String { Cultos.etiqueta(tipo) }

    /// "DOM" · "SUN". Del formateador y no de una tabla: el día de la semana
    /// de una fecha no se traduce a mano.
    ///
    /// **Y en UTC.** Las dos leían la fecha con el calendario del aparato
    /// mientras el subtítulo la leía con `diaLegible`, que fija UTC: la
    /// pastilla decía "SAT 5" al lado de "Sep 6, 2026", que es domingo. Un día
    /// entero de diferencia dentro de la misma fila, y en la pantalla que
    /// justamente sirve para saber qué culto es cuál.
    var diaSemana: String { Fechas.diaSemanaCorto(fecha) }
    var numDia: String { Fechas.numeroDeDia(fecha) }
    var fechaLegible: String { fecha.isEmpty ? "" : Fechas.diaLegible(fecha) }

    var estadoRoster: EstadoRoster {
        let asignados = puestos.filter(\.asignado).count
        if puestos.isEmpty || asignados == 0 { return .sinAsignar }
        return asignados == puestos.count ? .completo : .parcial
    }

    /// **Quien predica es un solo dato**, aunque el servidor lo guarde en dos
    /// sitios: la columna `predica` y el puesto "predicacion" del rol. Iván
    /// los vio discrepar en el mismo culto —«Predica: Falta» arriba y
    /// «Predicación: PRUEBA Predica h9» abajo— y pidió que fueran uno.
    ///
    /// Gana el que se cambió respecto de `antes`; si ninguno (al cargar, o un
    /// culto nuevo), el vacío toma el valor del otro. Dos nombres distintos
    /// que nadie tocó se dejan: no hay forma de saber cuál es el bueno.
    /// Un culto sin puesto de predicación no gana uno: el rol es de la iglesia.
    mutating func unificarPredica(antes: Servicio?) {
        guard let i = puestos.firstIndex(where: { $0.puesto == "predicacion" }) else { return }
        let campo = predica.trimmingCharacters(in: .whitespaces)
        let puesto = puestos[i].nombre.trimmingCharacters(in: .whitespaces)
        guard campo != puesto else { return }
        let campoAntes = antes?.predica.trimmingCharacters(in: .whitespaces)
        let puestoAntes = antes?.puestos.first { $0.puesto == "predicacion" }?
            .nombre.trimmingCharacters(in: .whitespaces) ?? ""
        let delCampo: Bool
        if let campoAntes, campo != campoAntes { delCampo = true }
        else if antes != nil, puesto != puestoAntes { delCampo = false }
        else if puesto.isEmpty { delCampo = true }
        else if campo.isEmpty { delCampo = false }
        else { return }
        if delCampo {
            puestos[i].nombre = campo
            puestos[i].miembroId = nil   // la ficha era la del nombre de antes
        } else {
            predica = puesto
        }
    }

    /// **Sin el estado del roster.** Lo dice la pastilla de la fila, a dos
    /// centímetros, y repetirlo aquí gastaba el ancho que necesita el título:
    /// "Culto dominical" se cortaba para dejar sitio a un dato que ya estaba
    /// puesto al lado. La fecha sí, que la pastilla no la dice.
    var subtitulo: String { fechaLegible }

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

// MARK: - Cartas

enum TipoPlantilla: String, CaseIterable, Identifiable {
    // Ordered to match web app screenshot
    case recomendacion, certificadoMiembro, buenaConducta, presentacion
    case invitacion, agradecimiento, autorizacion, solicitud
    case nombramiento, reconocimiento, certificadoServicio
    case traslado, personalizada
    /// **Del catálogo del web y no estaba aquí.** Lo destapó la primera
    /// sincronización con la cuenta real: dos de las cinco cartas de la
    /// iglesia son de tipo `certificacion` y salían como "Personalizada",
    /// porque el `rawValue` no existía. Ver `clave`.
    case certificacion
    /// **La carta del sueldo del pastor**, para rentar, pedir un préstamo o
    /// un trámite de migración: "la iglesia le paga tanto". La pidió la
    /// primera iglesia de verdad (30-sep), con su propio modelo en Word, y
    /// Iván la quiso como plantilla fija donde solo se cambian el pastor, el
    /// salario, la iglesia y el tesorero. Es la única que firma el tesorero y la única con espacio para
    /// el notario. Viaja con este nombre (`clave`): el web no la tiene.
    case salarioPastoral
    // Legacy — kept for existing mock data
    case bautismo, bienvenida
    var id: String { rawValue }

    /// **La clave del web** (`TIPOS_INICIALES` en
    /// `services/cartas/plantillas.ts`), que no es el nombre del `case` en
    /// tres de ellas: allá se llaman `constanciaActivo` y `constanciaServicio`
    /// —aquí `certificadoMiembro` y `certificadoServicio`— y existe
    /// `certificacion`, que aquí no existía.
    ///
    /// Sin esto, una carta bajada del web con cualquiera de esos tres tipos
    /// se leía como `personalizada`: se veía bien en la lista porque la fila
    /// enseña el nombre del destinatario, y el tipo equivocado solo salía al
    /// abrirla. Los cinco que no están en su catálogo —autorizacion,
    /// solicitud, reconocimiento, bautismo, bienvenida— viajan con su propio
    /// nombre, que es lo que ya hacían.
    var clave: String {
        switch self {
        case .certificadoMiembro:  return "constanciaActivo"
        case .certificadoServicio: return "constanciaServicio"
        default:                   return rawValue
        }
    }

    /// Lo que no se reconoce vuelve como `personalizada`, que es como el web
    /// llama a una carta que no sigue plantilla.
    init(clave: String) {
        self = TipoPlantilla.allCases.first { $0.clave == clave } ?? .personalizada
    }

    var titulo: String {
        switch self {
        case .recomendacion:        return L.t("Carta de recomendación", "Recommendation letter")
        case .certificadoMiembro:   return L.t("Constancia de membresía activa", "Active member certificate")
        case .buenaConducta:        return L.t("Carta de buena conducta", "Good conduct letter")
        case .presentacion:         return L.t("Carta de presentación", "Introduction letter")
        case .invitacion:           return L.t("Carta de invitación", "Invitation")
        case .agradecimiento:       return L.t("Carta de agradecimiento", "Thank you letter")
        case .autorizacion:         return L.t("Carta de autorización", "Authorization")
        case .solicitud:            return L.t("Solicitud", "Request")
        case .nombramiento:         return L.t("Nombramiento ministerial", "Ministerial appointment")
        case .reconocimiento:       return L.t("Reconocimiento", "Recognition")
        case .certificadoServicio:  return L.t("Constancia de servicio", "Certificate of service")
        case .traslado:             return L.t("Carta de traslado", "Transfer letter")
        case .certificacion:        return L.t("Certificación", "Certification")
        case .salarioPastoral:      return L.t("Constancia de salario pastoral", "Pastor salary letter")
        case .personalizada:        return L.t("Personalizada", "Custom")
        case .bautismo:             return L.t("Constancia de bautismo", "Baptism certificate")
        case .bienvenida:           return L.t("Carta de bienvenida", "Welcome letter")
        }
    }
    var subtitulo: String {
        switch self {
        case .recomendacion:       return L.t("Buena conducta y membresía", "Good conduct & membership")
        case .certificadoMiembro:  return L.t("Con folio y datos de membresía", "With membership number and data")
        case .buenaConducta:       return L.t("Para gestiones externas", "For external procedures")
        case .presentacion:        return L.t("Ante otra congregación o institución", "To another congregation")
        case .invitacion:          return L.t("Para evento o actividad", "For an event or activity")
        case .agradecimiento:      return L.t("Donativo o servicio recibido", "For a donation or service rendered")
        case .autorizacion:        return L.t("Permiso o delegación de funciones", "Permission or delegation")
        case .solicitud:           return L.t("Petición formal a institución", "Formal request to an institution")
        case .nombramiento:        return L.t("Cargo pastoral o ministerial", "Pastoral or ministerial role")
        case .reconocimiento:      return L.t("Años de servicio o logro", "Years of service or achievement")
        case .certificadoServicio: return L.t("Historial de participación", "Participation record")
        case .certificacion:       return L.t("Certificación general", "General certification")
        case .salarioPastoral:     return L.t("Lo que la iglesia le paga al pastor", "What the church pays its pastor")
        case .traslado:            return L.t("Aportante que cambia de iglesia", "Member changing church")
        case .personalizada:       return L.t("Sin plantilla predefinida", "No predefined template")
        case .bautismo:            return L.t("Con fecha y oficiante", "With date and officiant")
        case .bienvenida:          return L.t("Nuevo miembro recibido", "New member received")
        }
    }
    var icono: String {
        switch self {
        // `doc.badge.checkmark` NO existe en SF Symbols, así que la primera
        // plantilla de la lista salía con el cuadro en blanco. Comprobados los
        // 104 nombres de símbolo del proyecto contra el catálogo del sistema:
        // era el único inválido.
        case .recomendacion:       return "text.badge.checkmark"
        case .certificadoMiembro:  return "checkmark.circle"
        case .buenaConducta:       return "checkmark.seal"
        case .presentacion:        return "hand.raised"
        case .invitacion:          return "envelope.badge"
        case .agradecimiento:      return "heart.text.clipboard"
        case .autorizacion:        return "pencil.circle"
        case .solicitud:           return "doc.text"
        case .nombramiento:        return "star.circle"
        case .reconocimiento:      return "star.fill"
        case .certificadoServicio: return "list.bullet.rectangle"
        case .certificacion:       return "rosette"
        case .salarioPastoral:     return "dollarsign.circle"
        case .traslado:            return "arrow.right.doc.on.clipboard"
        case .personalizada:       return "doc.badge.plus"
        case .bautismo:            return "drop.circle"
        case .bienvenida:          return "hand.wave"
        }
    }
}

/// **Una carta emitida guarda la carta, no un renglón de lista.**
///
/// Tenía cuatro campos: id, iniciales, un texto "Javier Medina · traslado" y
/// el tipo. El editor recogía la fecha y el lugar de emisión, el
/// destinatario y su dirección, el asunto, el saludo, el cuerpo, la despedida,
/// los firmantes y las notas internas, y `emitirCarta()` los tiraba todos para
/// quedarse con el nombre. Emitir una carta no dejaba la carta en ninguna
/// parte: dejaba una fila que decía que se había emitido.
///
/// Los campos son los de `public.cartas`. `iniciales` y `persona` se derivan,
/// que es lo que siempre fueron.
struct CartaEmitida: Identifiable {
    let id: String
    let folio: String
    let tipo: TipoPlantilla
    /// `"YYYY-MM-DD"`, como en el web.
    let fechaEmision: String
    var lugarEmision: String = ""
    var destinatarioTipo: String = ""
    var destinatarioNombre: String = ""
    var destinatarioDireccion: String = ""
    var asunto: String = ""
    var saludo: String = ""
    var cuerpo: String = ""
    var despedida: String = ""
    var firmas: [String] = []
    var observaciones: String = ""
    /// `borrador | emitida | entregada`, como allá.
    var estado: String = "borrador"
    var entregadaA: String = ""
    var fechaEntrega: String? = nil

    /// Lo que la fila enseña: "Javier Medina · traslado". Se armaba a mano al
    /// emitir y se guardaba ya escrito, así que en inglés seguía diciendo
    /// "traslado".
    var persona: String {
        destinatarioNombre.isEmpty
            ? tipo.titulo
            : "\(destinatarioNombre) · \(tipo.titulo.lowercased())"
    }

    var iniciales: String {
        destinatarioNombre.split(separator: " ").prefix(2)
            .compactMap(\.first).map(String.init).joined().uppercased()
    }

    /// **El estado en palabras y traducido**, que no es lo mismo que la clave.
    /// La columna guarda `borrador`, `emitida`, `aprobada`, `entregada` —del
    /// web— y enseñarlas con `.capitalized` deja la app en inglés diciendo
    /// "Borrador" y "Emitida", que es lo que hacía el inspector del Mac.
    ///
    /// **El caso por omisión es de verdad.** El web escribe aquí, y en la base
    /// de su iglesia ya apareció un `aprobada` que el comentario de arriba no
    /// menciona. Un `switch` sin salida dejaría esa carta sin estado a la
    /// vista; así al menos enseña lo que diga la columna.
    var estadoLegible: String { Self.estadoLegible(estado) }

    static func estadoLegible(_ e: String) -> String {
        switch e {
        case "borrador":  return L.t("Borrador", "Draft")
        case "emitida":   return L.t("Emitida", "Issued")
        case "aprobada":  return L.t("Aprobada", "Approved")
        case "entregada": return L.t("Entregada", "Delivered")
        default:          return e.capitalized
        }
    }
}

/// **Nace VACÍA.** Traía cuatro valores de maqueta escritos dentro —"Javier
/// Medina Cruz", "Iglesia El Buen Pastor", "2018", "Pastor Abel Ramos"—, y esos
/// cuatro son exactamente los tres que cuenta `camposCompletos` más la firma:
/// con ellos puestos, la comprobación de "faltan campos por completar" se
/// cumplía sola y se podía firmar y emitir una carta **sin haber escrito
/// nada**, a nombre de una persona que no existe y firmada por un pastor que
/// tampoco.
///
/// No es teoría: el 7 de septiembre aparecieron en el registro de la iglesia
/// tres cartas emitidas a Javier Medina Cruz con veinte minutos de diferencia,
/// y no hay ninguna persona con ese nombre en el padrón. Iván lo confirmó —"las
/// tres cartas son maquetas"— y de ahí salió esto.
///
/// La firma la propone la iglesia de Ajustes, que es de donde salen el membrete
/// y los cargos: proponer un dato de la iglesia es ayudar, inventarlo es otra
/// cosa.
struct CartaEnEdicion {
    // Campos existentes (usados por el editor de detalle)
    var tipo: TipoPlantilla = .traslado
    var aportante: String = ""
    var iglesiaDestino: String = ""
    var miembroDesde: String = ""
    var firma: String = ConfiguracionIglesiaViewModel.compartido.config.pastorNombre

    /// **La firma cuenta.** El formulario dibuja cuatro filas y el contador
    /// decía "0 de 3": la firma se enseñaba como un campo más pero no se
    /// contaba, así que el ojo veía cuatro y el número tres.
    ///
    /// Contarla no es solo cosmética: este contador es lo que deja emitir
    /// —`camposCompletos < camposTotales` convierte "Firmar y enviar" en un
    /// aviso de campos incompletos—, y hasta ahora una carta podía emitirse
    /// sin ningún firmante. Sale por omisión del pastor de Ajustes, y si ahí
    /// está en blanco se escribe en la fila, que es un campo de texto normal.
    var camposCompletos: Int {
        camposQueCuentan.filter { !$0.isEmpty }.count
    }
    var camposTotales: Int { camposQueCuentan.count }

    /// **La del salario pide otros cuatro**: el pastor, el salario, la
    /// iglesia y el tesorero que firma. Iván la quiso así —una plantilla fija
    /// donde solo se reemplazan esos—, y contarle una "iglesia de destino" y
    /// un "miembro desde" que no aparecen en su texto dejaría la carta sin
    /// poder firmarse nunca.
    private var camposQueCuentan: [String] {
        tipo == .salarioPastoral
            ? [aportante, salario, iglesiaPropia, firma]
            : [aportante, iglesiaDestino, miembroDesde, firma]
    }

    /// **El nombre de la iglesia tal como lo dirá la carta**, si se cambió.
    /// Vacío es "el de Ajustes". Lo pidió Iván para la del salario: el nombre
    /// legal puede no ser el de uso —la primera que la pidió firma como
    /// "…, INC"—. El membrete sigue saliendo de Ajustes: esto cambia el
    /// texto, no el papel.
    var iglesiaPropia: String = ""

    /// Lo que la iglesia le paga al pastor, **escrito como se dirá en la
    /// carta**: "$700.00 semanales", "$2,800 al mes". Es texto y no un monto
    /// con su frecuencia a propósito: la carta solo lo repite, no suma nada.
    var salario: String = ""

    /// **Lo que se propone al elegir el tipo**, sacado de Ajustes. La del
    /// salario trae el pastor y la iglesia, para cambiarlos si hace falta, y
    /// la firma el tesorero —el pastor no certifica su propio sueldo,
    /// y en el modelo que mandó la iglesia firma la tesorera— y trae el nombre
    /// de la iglesia para poder cambiarlo; las demás las firma el pastor, que
    /// es la omisión de siempre. Solo se cambia la firma si sigue siendo la
    /// propuesta del otro tipo: lo que alguien escribió a mano no se pisa.
    mutating func proponerDatos(_ iglesia: ConfiguracionIglesia) {
        let pastor = iglesia.pastorNombre, tesorero = iglesia.tesoreroNombre
        if tipo == .salarioPastoral {
            if (firma.isEmpty || firma == pastor) && !tesorero.isEmpty { firma = tesorero }
            if iglesiaPropia.isEmpty { iglesiaPropia = iglesia.nombre }
            // El pastor de Ajustes, que es de quien se escribe casi siempre;
            // es texto y se cambia si la carta es de un pastor asociado.
            if aportante.isEmpty { aportante = iglesia.pastorNombre }
        } else if firma.isEmpty || (firma == tesorero && !pastor.isEmpty) {
            firma = pastor
        }
    }

    /// **El contexto con el que se rellenan las `{{variables}}` de la
    /// plantilla.** Reflejo de `contextoDe` del web, con lo que esta pantalla
    /// tiene: los cuatro campos de la carta y la ficha de la iglesia.
    ///
    /// Las que aquí no se pueden llenar —`numero_documento`, que lo da el
    /// servidor al guardar, `estado_membresia` e `iglesia_procedencia`— se
    /// quedan fuera. **Desde el 21-sep eso significa que desaparecen del
    /// texto**, no que se impriman con llaves: ver `VariablesCarta.aplicar`.
    func contextoVariables(_ iglesia: ConfiguracionIglesia) -> [String: String] {
        [
            "iglesia_nombre":    iglesiaPropia.trimmingCharacters(in: .whitespaces).isEmpty
                                     ? iglesia.nombre : iglesiaPropia,
            "iglesia_direccion": iglesia.direccion,
            "iglesia_telefono":  iglesia.telefono,
            "iglesia_correo":    iglesia.correo,
            "ciudad":            iglesia.ciudad,
            "fecha_actual":      Fechas.diaLegibleLargo(Date()),
            "miembro_nombre":    aportante,
            "fecha_membresia":   miembroDesde,
            "iglesia_destino":   iglesiaDestino,
            "pastor_nombre":     iglesia.pastorNombre,
            "secretaria_nombre": iglesia.secretarioNombre,
            "fecha_emision":     Fechas.diaLegibleLargo(fechaEmision),
            "salario":           salario,
        ]
    }

    // Campos del formulario de creación
    var fechaEmision: Date = Date()
    var lugarEmision: String = ""
    var tipoDestinatario: String = ""
    var miembroSeleccionado: String = ""
    var direccionDestinatario: String = ""
    var asunto: String = ""
    var saludo: String = ""
    var cuerpoTexto: String = ""
    var cierre: String = ""
    var firmantes: [String] = []
    var estadoCarta: String = ""
    var notasInternas: String = ""
}

/// **El texto de la carta del salario.** Lo trae la app y no el servidor:
/// ver `Plantilla.salarioPastoral`. Lo que cambia de una carta a otra son el pastor (`miembro_nombre`),
/// el salario, la iglesia y el tesorero, que firma; lo demás es fijo, como lo
/// pidió Iván.
enum TextoSalarioPastoral {
    static var asunto: String {
        L.t("Constancia de salario pastoral — {{miembro_nombre}}", "Pastor salary letter — {{miembro_nombre}}")
    }
    static var saludo: String { L.t("A quien corresponda:", "To whom it may concern:") }
    /// Sin "el Pastor" delante del nombre, aunque el modelo de la iglesia lo
    /// llevaba: el nombre de Ajustes puede traer ya el título ("Pastor Abel
    /// Ramos") y la carta decía "el Pastor Pastor Abel Ramos". Visto en el
    /// Mac con la maqueta el 30-sep. Quien quiera el título lo escribe en el
    /// nombre.
    static var cuerpo: String {
        L.t("Por medio de la presente confirmamos que {{miembro_nombre}} sirve como pastor de {{iglesia_nombre}}. Nuestra congregación le otorga una contribución salarial de {{salario}} por sus servicios pastorales.\n\nAgradecemos su tiempo y atención.",
            "Through this letter, we wish to confirm that {{miembro_nombre}} serves as the pastor of {{iglesia_nombre}}. Our congregation provides a salary contribution of {{salario}} for these pastoral services.\n\nThank you for your time and consideration.")
    }
    static var despedida: String { L.t("Atentamente,", "Sincerely,") }
}

// MARK: - Agenda

enum TipoEvento: CaseIterable {
    // Originales (mantenidos para mock existente)
    case culto, reunion, deposito, carta, tarea
    // Nuevos — coinciden con la app web
    case cultoEspecial, reunionLideres, reunionAdministrativa
    case asamblea, cenaPascual, bautismo, dedicacionNino
    case boda, vigilia, campana, conferencia, retiro
    case ensayo, actividadJovenes, actividadHombres, actividadDamas
    case actividadNinos, actividadComunitaria, fechaLimite, otro

    var titulo: String {
        switch self {
        case .culto:                 return L.t("Culto regular", "Regular service")
        case .cultoEspecial:         return L.t("Culto especial", "Special service")
        case .reunionLideres:        return L.t("Reunión de líderes", "Leaders' meeting")
        case .reunionAdministrativa: return L.t("Reunión administrativa", "Administrative meeting")
        case .reunion:               return L.t("Reunión", "Meeting")
        case .asamblea:              return L.t("Asamblea", "Assembly")
        case .cenaPascual:           return L.t("Cena del Señor", "Lord's Supper")
        case .bautismo:              return L.t("Bautismo", "Baptism")
        case .dedicacionNino:        return L.t("Dedicación de niño", "Child dedication")
        case .boda:                  return L.t("Boda", "Wedding")
        case .vigilia:               return L.t("Vigilia", "Vigil")
        case .campana:               return L.t("Campaña", "Campaign")
        case .conferencia:           return L.t("Conferencia", "Conference")
        case .retiro:                return L.t("Retiro", "Retreat")
        case .ensayo:                return L.t("Ensayo", "Rehearsal")
        case .actividadJovenes:      return L.t("Actividad de jóvenes", "Youth activity")
        case .actividadHombres:      return L.t("Actividad de hombres", "Men's activity")
        case .actividadDamas:        return L.t("Actividad de damas", "Women's activity")
        case .actividadNinos:        return L.t("Actividad de niños", "Children's activity")
        case .actividadComunitaria:  return L.t("Actividad comunitaria", "Community activity")
        case .deposito:              return L.t("Depósito", "Deposit")
        case .carta:                 return L.t("Carta", "Letter")
        case .fechaLimite:           return L.t("Fecha límite", "Deadline")
        case .tarea:                 return L.t("Tarea", "Task")
        case .otro:                  return L.t("Otra actividad", "Other activity")
        }
    }

    var color: Color {
        switch self {
        case .culto, .cultoEspecial, .cenaPascual, .bautismo,
             .dedicacionNino, .boda, .vigilia, .campana:
            return Paleta.brand
        case .reunion, .reunionLideres, .reunionAdministrativa, .asamblea:
            return Color(hex: 0x7C3AED)
        case .conferencia, .retiro, .ensayo, .actividadJovenes, .actividadHombres,
             .actividadDamas, .actividadNinos, .actividadComunitaria:
            return Color(hex: 0x3B82F6)
        case .deposito:
            return Color(hex: 0xF97316)
        case .carta:
            return Color(hex: 0x06B6D4)
        case .tarea, .fechaLimite, .otro:
            return .etiquetaSecundaria
        }
    }

    /// **La clave con la que se guarda, que es la del web** (`TIPOS_ACTIVIDAD`
    /// en `src/db.ts`). No es el nombre del `case`: el web lleva años con
    /// `cultoRegular`, `santaCena` o `actividadJuvenil` escritos en su tabla y
    /// quien manda en el esquema es él. Un `enum` sin `rawValue` no puede
    /// viajar, y ponerle uno derivado del nombre habría escrito `culto` donde
    /// el web espera `cultoRegular`.
    ///
    /// Las cuatro de abajo —`reunion`, `deposito`, `carta`, `tarea`— no existen
    /// en el catálogo del web: vienen de la semilla de la maqueta, que mezclaba
    /// actividades de verdad con recordatorios derivados de otras tablas (un
    /// depósito pendiente, una carta sin firmar, la bandeja por revisar). Se
    /// guardan como `otra` para no meter en `agenda` un tipo que el web no
    /// sabría dibujar, y por eso no sobreviven a un viaje de ida y vuelta.
    var clave: String {
        switch self {
        case .culto:                 return "cultoRegular"
        case .cultoEspecial:         return "cultoEspecial"
        case .reunionLideres:        return "reunionLideres"
        case .reunionAdministrativa: return "reunionAdministrativa"
        case .asamblea:              return "asamblea"
        case .cenaPascual:           return "santaCena"
        case .bautismo:              return "bautismo"
        case .dedicacionNino:        return "presentacionNinos"
        case .boda:                  return "boda"
        case .vigilia:               return "vigilia"
        case .campana:               return "campana"
        case .conferencia:           return "congreso"
        case .retiro:                return "retiro"
        case .ensayo:                return "ensayo"
        case .actividadJovenes:      return "actividadJuvenil"
        case .actividadHombres:      return "actividadCaballeros"
        case .actividadDamas:        return "actividadDamas"
        case .actividadNinos:        return "actividadInfantil"
        case .actividadComunitaria:  return "actividadComunitaria"
        case .fechaLimite:           return "fechaLimite"
        case .reunion, .deposito, .carta, .tarea, .otro: return "otra"
        }
    }

    /// De vuelta. Lo que no se reconoce cae en `otro` en vez de tumbar la
    /// lectura: el web tiene `escuelaBiblica` y `funeral`, que aquí no existen
    /// todavía, y una agenda que no abre por un tipo desconocido es peor que
    /// una que dibuja un icono genérico.
    init(clave: String) {
        // `otra` primero: cinco casos comparten esa clave —las cuatro de la
        // maqueta y `otro`— y buscar por clave devolvería `reunion`, que es la
        // primera del `allCases`. Lo genérico tiene que volver como genérico.
        guard clave != "otra" else { self = .otro; return }
        self = TipoEvento.allCases.first { $0.clave == clave } ?? .otro
    }
}

struct EventoAgenda: Identifiable {
    let id: String
    /// **`"YYYY-MM-DD"`, la fecha entera.** Era solo el día del mes, y con eso
    /// la agenda no podía guardarse: un evento del 21 valía para el 21 de
    /// cualquier mes de cualquier año. El formulario ya recogía la fecha
    /// completa —`fechaEvento` es un `Date`— y `guardar()` la tiraba para
    /// quedarse con el número. El web guarda `fecha` y lo dice en su tipo:
    /// "YYYY-MM-DD (fecha local, nunca UTC)".
    let fecha: String
    let hora: String?
    let titulo: String
    let descripcion: String
    let tipo: TipoEvento
    /// `var` para «Marcar como hecho» del calendario del iPad, que guarda la
    /// misma actividad con esto en verdadero (el repositorio escribe el estado).
    var completado: Bool
    // Campos extendidos (con defaults para no romper mock existente)
    var todoDia: Bool = false
    var horaFin: String? = nil
    var lugar: String = ""
    /// **El nombre de quien responde, para leer.** Cuando es alguien del
    /// padrón lo rellena el repositorio a partir de `responsableId`, así que
    /// una persona que se case y cambie de apellido no deja actividades
    /// hablando de quien ya no se llama así.
    var responsable: String = ""
    /// **Y su id, que es lo que se guarda.** El web tiene las dos columnas y
    /// son EXCLUYENTES: si el responsable es del padrón guarda el id y deja el
    /// nombre en nulo; si es de fuera, al revés. Aquí faltaba el id entero, así
    /// que una actividad creada en el web con responsable del padrón llegaba al
    /// teléfono sin responsable ninguno —el nombre venía vacío—, y una creada
    /// aquí subía un texto que el web no podía enlazar con nadie.
    var responsableId: String? = nil
    var ministerio: String = ""
    var presupuesto: String = ""
    var notaPie: String = ""
    /// **Los tres que la columna tenía y el modelo no llevaba**, añadidos el
    /// 21-sep con el handoff del Mac, que los pide por su nombre.
    ///
    /// `invitado` y `contacto` son del web —un orador, una iglesia que visita,
    /// y cómo localizarlo—. Estaban en `agenda` desde el principio y el
    /// repositorio **usaba la columna `invitado` para guardar `notaPie`**, así
    /// que lo que el web escribía como invitado la app lo enseñaba como nota al
    /// pie y viceversa. Ahora cada uno es lo que dice.
    var tipoPersonalizado: String = ""
    var invitado: String = ""
    var contacto: String = ""
    var repeticion: String = ""
    var estadoEvento: String = ""
    var esFechaImportante: Bool = false
    var recordatorios: [String] = []
    /// **Si es una fecha de una serie que se repite, de qué serie y qué fecha.**
    /// El web guarda la serie como UNA fila —la maestra, con su regla en
    /// `recurrencia`— y no como copias, así que cada culto del domingo que se
    /// ve en la rejilla es esa fila puesta en otra fecha. `id` lleva entonces
    /// `serie@fecha` para que dos domingos no se pisen en una lista, y estos
    /// dos dicen a qué fila y a qué fecha original hay que escribir.
    var serieId: String? = nil
    var fechaOriginal: String? = nil

    var esDeSerie: Bool { serieId != nil }
    /// La maestra de una serie, abierta desde «Toda la serie». Guardarla no
    /// lleva al mes en que empezó la serie, y la hoja lo dice en su título.
    var esMaestraDeSerie = false

    /// El día del mes, para la rejilla. **Se calcula de `fecha`**: el mes lo
    /// filtra el repositorio, así que dentro de una pantalla de agenda dos
    /// eventos con el mismo `dia` son del mismo mes.
    ///
    /// En UTC como el resto de fechas guardadas, por la razón de
    /// `Fechas.diaSemanaCorto`: "2026-09-21" se parsea como medianoche UTC y
    /// leerlo con el calendario del aparato lo corre al 20 en cualquier huso
    /// al oeste de Greenwich, que es donde está la iglesia.
    var dia: Int {
        guard let d = Fechas.desdeTexto(fecha) else { return 1 }
        return Fechas.calendarioUTC.component(.day, from: d)
    }

    /// **Para la semilla de la maqueta, que va por día del mes.** Sus eventos
    /// no tienen año ni mes a propósito —así valen para el mes que se esté
    /// mirando, ver `AgendaViewModel`—, y este init les pone el mes que se les
    /// pida. No lo use código nuevo: un evento de verdad tiene fecha.
    init(id: String, dia: Int, hora: String?, titulo: String, descripcion: String,
         tipo: TipoEvento, completado: Bool, en mes: Date = Date(),
         todoDia: Bool = false, horaFin: String? = nil, lugar: String = "",
         responsable: String = "", responsableId: String? = nil,
         ministerio: String = "", presupuesto: String = "",
         notaPie: String = "", repeticion: String = "", estadoEvento: String = "",
         esFechaImportante: Bool = false, recordatorios: [String] = []) {
        var comps = Calendar.current.dateComponents([.year, .month], from: mes)
        comps.day = dia
        let fecha = Calendar.current.date(from: comps) ?? mes
        self.init(id: id, fecha: Fechas.claveDia(fecha), hora: hora, titulo: titulo,
                  descripcion: descripcion, tipo: tipo, completado: completado,
                  todoDia: todoDia, horaFin: horaFin, lugar: lugar,
                  responsable: responsable, responsableId: responsableId,
                  ministerio: ministerio,
                  presupuesto: presupuesto, notaPie: notaPie, repeticion: repeticion,
                  estadoEvento: estadoEvento, esFechaImportante: esFechaImportante,
                  recordatorios: recordatorios)
    }

    init(id: String, fecha: String, hora: String?, titulo: String, descripcion: String,
         tipo: TipoEvento, completado: Bool,
         todoDia: Bool = false, horaFin: String? = nil, lugar: String = "",
         responsable: String = "", responsableId: String? = nil,
         ministerio: String = "", presupuesto: String = "",
         notaPie: String = "", repeticion: String = "", estadoEvento: String = "",
         esFechaImportante: Bool = false, recordatorios: [String] = []) {
        self.id = id; self.fecha = fecha; self.hora = hora
        self.titulo = titulo; self.descripcion = descripcion
        self.tipo = tipo; self.completado = completado
        self.todoDia = todoDia; self.horaFin = horaFin; self.lugar = lugar
        self.responsable = responsable; self.responsableId = responsableId
        self.ministerio = ministerio
        self.presupuesto = presupuesto; self.notaPie = notaPie
        self.repeticion = repeticion; self.estadoEvento = estadoEvento
        self.esFechaImportante = esFechaImportante; self.recordatorios = recordatorios
    }
}

// MARK: - Informes

struct MesAlta: Identifiable {
    let id: Int
    let mes: String
    let altas: Int
}

struct MovimientoTraslado: Identifiable {
    /// **Salida o entrada, como clave y no como texto.** La tabla del informe
    /// pintaba la pastilla comparando `tipoTraslado` con `L.t("Enviado",
    /// "Sent")`, un rótulo que nadie generaba —el origen dice "Salida"—, así
    /// que la condición era falsa siempre y las salidas salían del color de
    /// las entradas. Es el mismo error que ya documentan `Catalogos` y
    /// `TipoActa`: comparar contra texto traducido no acierta ni en el idioma
    /// en el que se escribió.
    enum Sentido {
        case salida, entrada

        var etiqueta: String {
            switch self {
            case .salida:  return L.t("Salida", "Outgoing")
            case .entrada: return L.t("Entrada", "Incoming")
            }
        }
    }

    let id: Int
    let folio: String
    let sentido: Sentido
    let persona: String
    let iglesia: String
    let fecha: String
    let estado: String

    var tipoTraslado: String { sentido.etiqueta }

    /// El folio, listo para enseñar. Una ENTRADA no lo tiene y no es un olvido:
    /// el expediente lo abre y lo numera la iglesia que envía.
    var folioLegible: String { folio.isEmpty ? "—" : folio }
}

struct InformeResumen {
    let totalMiembros: Int
    let periodo: String
    let porEstado: [(String, Int)]
    let porMinisterio: [(String, Int)]
    let expedienteCompleto: Int
    let expedienteIncompleto: Int
    let altasPorMes: [MesAlta]
    let traslados: [MovimientoTraslado]
}
