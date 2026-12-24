import Foundation

/// Un aporte individual (renglón del historial).
struct Aporte: Identifiable, Equatable {
    let id: String
    let concepto: String   // "Diezmo", "Misiones"
    /// Fecha real, no el texto ya formateado. Antes era un `String` como
    /// "27 ago": servía para pintarlo y para nada más — con eso no se puede
    /// saber cuánto lleva alguien sin aportar.
    /// `var` por C13d: al importar, lo de un mes cerrado puede entrar con el
    /// primer día abierto.
    var fecha: Date
    let monto: Centavos
    /// El folio del ingreso, para que la ficha diga «Diezmo · Folio 1038»
    /// (handoff 7, 4k) y el tesorero lo encuentre en Ingresos. Vacío en los
    /// que no vienen de un movimiento (la maqueta, el importador antes de
    /// guardar).
    var folio: String = ""
    /// El fondo del ingreso (null = el General): la constancia lo desglosa si
    /// la persona dio a más de uno en el año (F9).
    var fondo: String? = nil
}

/// Cada cuánto se espera que aporte una persona.
///
/// Es por persona y no una regla de la iglesia porque no todos dan igual: hay
/// quien diezma cada semana y quien lo hace al cobrar, una vez al mes.
enum FrecuenciaAporte: String, CaseIterable, Identifiable, Hashable {
    case semanal, quincenal, mensual, ocasional

    var id: String { rawValue }

    var etiqueta: String {
        switch self {
        case .semanal:   return L.t("Semanal", "Weekly")
        case .quincenal: return L.t("Quincenal", "Biweekly")
        case .mensual:   return L.t("Mensual", "Monthly")
        case .ocasional: return L.t("Ocasional", "Occasional")
        }
    }

    /// Días que dura un periodo. `nil` en "ocasional": a quien da de forma
    /// suelta no se le puede reprochar un retraso, así que no se le vigila.
    var dias: Int? {
        switch self {
        case .semanal:   return 7
        case .quincenal: return 14
        case .mensual:   return 30
        case .ocasional: return nil
        }
    }

    /// Nombre del periodo en plural, para los textos ("3 semanas sin aportar").
    func periodos(_ n: Int) -> String {
        switch self {
        case .semanal:   return L.t("\(n) semanas", "\(n) weeks")
        case .quincenal: return L.t("\(n) quincenas", "\(n) biweekly periods")
        case .mensual:   return L.t("\(n) meses", "\(n) months")
        case .ocasional: return ""
        }
    }
}

/// Un mes de la gráfica de aportes.
struct MesAporte: Identifiable, Equatable {
    var id: String { mes }
    let mes: String
    let monto: Centavos
}

/// El catálogo de parentescos, y su inverso.
///
/// **Los términos son neutros** —"Padre o madre", "Hijo o hija"— y no por
/// corrección: la ficha de la persona NO guarda sexo, así que "hija" sería un
/// dato que inventa la interfaz. De regalo, cada inverso queda único: el
/// inverso de "hijo" es "padre" y punto; con términos con sexo habría que
/// adivinar cuál de los dos poner, y adivinar es lo que esta app no hace.
///
/// Es el catálogo del app web, que es quien escribió la tabla `parentescos`
/// —ver `docs/PADRON-WEB.md`—, y son sus CLAVES lo que se guarda. La etiqueta
/// se traduce al pintar: si se guardara "Cónyuge", la app en inglés enseñaría
/// español y la misma relación se leería distinta en cada aparato.
enum Parentescos {
    /// Las claves, en el orden en que se ofrecen.
    static let tipos = ["conyuge", "padre", "hijo", "hermano", "abuelo",
                        "nieto", "tio", "sobrino", "primo", "otro"]

    /// Cómo se lee la misma fila desde la otra ficha. Se guarda UNA fila por
    /// relación: escribirla en las dos fichas sería la misma relación dos
    /// veces, libre de contradecirse.
    static let inverso: [String: String] = [
        "conyuge": "conyuge", "padre": "hijo", "hijo": "padre",
        "hermano": "hermano", "abuelo": "nieto", "nieto": "abuelo",
        "tio": "sobrino", "sobrino": "tio", "primo": "primo", "otro": "otro",
    ]

    static func etiqueta(_ tipo: String) -> String {
        switch tipo {
        case "conyuge":  return L.t("Cónyuge", "Spouse")
        case "padre":    return L.t("Padre o madre", "Parent")
        case "hijo":     return L.t("Hijo o hija", "Child")
        case "hermano":  return L.t("Hermano o hermana", "Sibling")
        case "abuelo":   return L.t("Abuelo o abuela", "Grandparent")
        case "nieto":    return L.t("Nieto o nieta", "Grandchild")
        case "tio":      return L.t("Tío o tía", "Uncle or aunt")
        case "sobrino":  return L.t("Sobrino o sobrina", "Nephew or niece")
        case "primo":    return L.t("Primo o prima", "Cousin")
        case "otro":     return L.t("Otro", "Other")
        // Catálogo cerrado, pero una fila que venga con algo más se enseña tal
        // cual antes que desaparecer de la ficha.
        default:         return tipo
        }
    }
}

/// Un pariente (pestaña Familia).
///
/// **Los dos extremos son personas del padrón.** No hay nombre suelto: el
/// nombre se lee de la ficha del otro y por eso `nombre` es un derivado, no un
/// dato guardado. Un pariente escrito a mano sería una relación que solo
/// existe en un lado —la otra ficha no podría enseñarla— y media relación no
/// es una relación.
struct Pariente: Identifiable, Equatable {
    /// Id de la FILA de parentesco, no de la persona. Son cosas distintas: la
    /// misma persona puede ser el pariente de varias, y usar su id aquí
    /// convertía en una sola fila dos relaciones que no lo son.
    let id: String
    /// Clave del catálogo, ya vista desde la ficha que pregunta.
    let tipo: String
    /// La otra persona de la relación.
    let parienteId: String
    /// Su nombre, derivado de su ficha.
    let nombre: String

    var etiqueta: String { Parentescos.etiqueta(tipo) }
}

/// Un aportante (Miembros · Tesorería): sus datos fiscales/personales y su
/// historial de aportes. Distinto de `Miembro` (Secretaría, asistencia).
struct Aportante: Identifiable, Hashable {
    var id: String   // var: Supabase asigna el UID al crear (vacío = nuevo)
    let nombre: String
    /// `var`: la bandeja reactiva a un aportante dado de baja desde su asunto
    /// "Restaurar", que antes solo apagaba el aviso sin tocar al aportante.
    var estado: EstadoMiembro
    let rol: String            // "diezmo" / "donador" — para el subtítulo de la lista
    let miembroDesde: String   // "2018"

    // Ficha. Bautismo, ministerios y cargos NO viven aquí: son del padrón, que
    // lleva Secretaría. Están en `Miembro`, sobre la misma fila de `members`.
    let telefono: String
    let correo: String
    let nacimiento: String
    let direccion: String
    let estadoCivil: String
    let idFiscal: String
    let congregaDesde: String  // "2016"
    /// Ritmo con el que se espera que aporte, para medir su constancia.
    let frecuencia: FrecuenciaAporte

    // Aportes. **Solo el historial se guarda**: el total, el promedio y la
    // gráfica se derivan de él.
    //
    // Los tres iban como campos y cada constructor los rellenaba por su
    // cuenta: el mock ponía un total distinto por persona, el MISMO texto de
    // promedio para todo el mundo y la MISMA gráfica de ocho meses. Para Ana
    // Lucía la ficha decía Total $19,600, el promedio $3,275 × 8 meses =
    // $26,200 y la constancia —que sí sumaba el historial— $23,000. Tres
    // cifras para la misma persona, dos de ellas en la misma tarjeta. Como
    // derivados no hay dónde mentir.
    let aportes: [Aporte]         // historial completo

    // Familia.
    let familia: [Pariente]


    /// Los tres aportes más recientes, para el resumen.
    var aportesRecientes: [Aporte] { Array(aportes.prefix(3)) }

    // MARK: - Aportes derivados

    /// Todo lo aportado, de siempre. Es lo que suma el pie de la lista.
    var aportesTotal: Centavos { aportes.reduce(0) { $0 + $1.monto } }

    /// **En la zona de la iglesia (Eastern).** Ver `Fechas.anio(de:)`.
    func aportes(anio: Int) -> [Aporte] {
        aportes.filter { Fechas.anio(de: $0.fecha) == anio }
    }

    /// Lo aportado en un año: lo que encabeza la ficha y lo que certifica la
    /// constancia de ese año. Es la MISMA función para los dos.
    func total(anio: Int) -> Centavos {
        aportes(anio: anio).reduce(0) { $0 + $1.monto }
    }

    /// Los años con aporte, del más reciente al más antiguo, y siempre el año
    /// en curso: quien no ha dado nada este año también tiene ficha que mirar.
    var aniosConAportes: [Int] {
        // El año en curso SÍ se lee con el calendario local: "hoy" es hoy en la
        // zona de quien mira. Los de los aportes, en UTC, que es como se
        // guardaron. Son dos preguntas distintas y no llevan el mismo reloj.
        let enCurso = Fechas.anio(de: Date())
        return Set(aportes.map { Fechas.anio(de: $0.fecha) } + [enCurso])
            .sorted(by: >)
    }

    /// "Promedio $3,275.00 en 8 meses con aporte" — sobre los meses en que de
    /// verdad aportó, no sobre doce: quien da solo en diciembre no tiene un
    /// promedio mensual de una doceava parte.
    func promedio(anio: Int) -> String {
        let delAnio = aportes(anio: anio)
        guard !delAnio.isEmpty else {
            return L.t("Sin aportes en \(anio)", "No giving in \(anio)")
        }
        // El mes en la zona de la iglesia, igual que el año: con el del
        // aparato, un aporte podía contar en un mes y su año en otro.
        let meses = Set(delAnio.map { Fechas.mes(de: $0.fecha) }).count
        let media = delAnio.reduce(0) { $0 + $1.monto } / max(1, meses)
        return L.t("Promedio \(Money.fmt(media)) en \(meses) meses con aporte",
                   "Avg \(Money.fmt(media)) over \(meses) months with giving")
    }

    /// Los doce meses del año para la gráfica. Los meses sin aporte van a cero
    /// y no desaparecen: el hueco es justo lo que se quiere ver.
    func serie(anio: Int) -> [MesAporte] {
        let delAnio = aportes(anio: anio)
        return (1...12).compactMap { mes in
            // El día 15 solo da nombre a la columna: lejos del cambio de mes.
            guard let fecha = Fechas.calendarioIglesia.date(from: DateComponents(year: anio, month: mes, day: 15))
            else { return nil }
            let suma = delAnio
                .filter { Fechas.mes(de: $0.fecha) == mes }
                .reduce(0) { $0 + $1.monto }
            return MesAporte(mes: L.mesCorto(fecha), monto: suma)
        }
    }

    // MARK: - Constancia
    //
    // El equivalente en Tesorería de lo que la asistencia es en Secretaría: a
    // la secretaria le importa quién lleva tres domingos sin venir; al tesorero,
    // quién diezma cada semana y lleva tres semanas sin hacerlo. Un aportante
    // constante que desaparece es o alguien que se alejó, o un cobro
    // traspapelado: las dos cosas se quieren ver.

    /// A la tercera falta se avisa.
    static let periodosParaAvisar = 3

    var ultimoAporte: Date? { aportes.map(\.fecha).max() }

    /// Periodos completos transcurridos desde el último aporte. `nil` cuando no
    /// hay ritmo que vigilar (ocasional) o cuando la persona no ha aportado
    /// nunca, que no es un retraso sino otra cosa.
    var periodosSinAportar: Int? {
        guard let dias = frecuencia.dias, let ultimo = ultimoAporte else { return nil }
        let transcurridos = Calendar.current.dateComponents([.day], from: ultimo, to: Date()).day ?? 0
        return max(0, transcurridos / dias)
    }

    var atrasadoEnAportes: Bool {
        (periodosSinAportar ?? 0) >= Self.periodosParaAvisar
    }

    /// En cuántos de los últimos periodos hubo aporte. Da contexto al retraso:
    /// no es lo mismo fallar tres veces tras un año perfecto que fallar siempre.
    func constanciaReciente(periodos: Int = 6) -> (conAporte: Int, total: Int)? {
        guard let dias = frecuencia.dias else { return nil }
        let cal = Calendar.current
        let hoy = Date()
        var cumplidos = 0
        for i in 0..<periodos {
            guard let fin = cal.date(byAdding: .day, value: -dias * i, to: hoy),
                  let inicio = cal.date(byAdding: .day, value: -dias, to: fin) else { continue }
            if aportes.contains(where: { $0.fecha > inicio && $0.fecha <= fin }) { cumplidos += 1 }
        }
        return (cumplidos, periodos)
    }

    /// El año de ingreso, para leer.
    ///
    /// `miembroDesde` es el campo "para leer" del padrón —la semilla trae
    /// "2018"— pero con datos reales llega de `fecha_ingreso` y viene en ISO,
    /// así que la fila enseñaba "Member since 2026-08-15…", truncada. El año
    /// es lo único que la fila necesita, que es lo que ya hacía
    /// `Miembro.añoIngreso`. Lo que no tenga forma de fecha se respeta tal
    /// cual: puede ser texto escrito a mano.
    var desdeLegible: String? {
        let texto = miembroDesde.trimmingCharacters(in: .whitespaces)
        guard !texto.isEmpty else { return nil }
        let anio = texto.prefix(4)
        return anio.count == 4 && anio.allSatisfy(\.isNumber) ? String(anio) : texto
    }

    /// Subtítulo de la fila: "Miembro desde 2018 · diezmo".
    ///
    /// Cada mitad puede faltar, y entonces no se escribe: sin fecha de ingreso
    /// la fila decía "Member since  · donor", con el separador huérfano y dos
    /// espacios. Queda el rol solo, que es lo que se sabe.
    var subtitulo: String {
        let papel = rol.trimmingCharacters(in: .whitespaces)
        guard let desde = desdeLegible else { return papel }
        let entrada = L.t("Miembro desde \(desde)", "Member since \(desde)")
        return papel.isEmpty ? entrada : "\(entrada) · \(papel)"
    }

    var iniciales: String {
        let ini = nombre.split(separator: " ").prefix(2).compactMap { $0.first }.map(String.init).joined()
        return ini.uppercased()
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
