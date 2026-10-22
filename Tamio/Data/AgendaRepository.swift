import Foundation
import GRDB

protocol AgendaRepository {
    /// **Las actividades DE UN MES, no todas.** Iba sin argumento y la vista
    /// las repartía por día del mes, así que al pasar a octubre seguía viendo
    /// las de septiembre colocadas en los mismos números. Mientras los eventos
    /// no tenían fecha entera daba igual; con fecha, no.
    func eventos(mes: Date) async throws -> [EventoAgenda]
    /// Alta o edición, la misma función: lo que llega es la actividad entera y
    /// el repositorio decide. Igual que `MembresiaRepository.guardar`.
    func guardar(_ e: EventoAgenda) async throws
    /// Borra de verdad para quien mira, lápida para quien sincroniza.
    func eliminar(id: String) async throws
    /// Borrar una fecha de una serie que se repite: solo esa, esa y las que
    /// siguen, o la serie entera. Lo que no es de serie se borra sin más.
    func eliminar(_ e: EventoAgenda, alcance: AlcanceSerie) async throws
    /// La fila tal cual está guardada, sin expandir. Para «Toda la serie»: se
    /// edita la maestra, con su fecha de inicio, y no la fecha que se tocó.
    func evento(id: String) async throws -> EventoAgenda?
}

/// Hasta dónde llega un cambio hecho sobre una fecha de una serie. Los mismos
/// tres que ofrece el web al borrar (`Agenda.tsx`, `elegirEliminar`).
enum AlcanceSerie {
    case soloEsta, estaYSiguientes, todaLaSerie
}

extension AgendaRepository {
    // La maqueta no tiene series: borrar es borrar y no hay maestra que leer.
    func eliminar(_ e: EventoAgenda, alcance: AlcanceSerie) async throws {
        try await eliminar(id: e.serieId ?? e.id)
    }
    func evento(id: String) async throws -> EventoAgenda? { nil }
}

/// **El hub de Secretaría necesita más que la lista: necesita las cuentas.**
///
/// Las llevaba escritas a mano —"MAÑANA · 19:00", "VIE 21", "En agosto 7"—
/// copiadas del handoff de agosto. En septiembre eso decía que el consejo de
/// ancianos era mañana viernes 21 estando a domingo 6, y anunciaba agosto dos
/// filas debajo de una Agenda que ya encabezaba septiembre. Un compromiso que
/// miente en la primera pantalla es peor que no enseñarlo.
///
/// Todo lo de aquí SE CALCULA de `eventos()` contra la fecha de hoy, así que
/// no puede volver a quedarse en un mes viejo, y el día que exista un
/// `OfflineAgendaRepository` heredará las cuentas sin escribir una línea.
struct ResumenAgenda {
    /// Los que vienen, del más cercano al más lejano. Solo sin completar: un
    /// compromiso ya hecho no es un compromiso.
    let proximos: [CompromisoProximo]
    /// Sin completar de hoy en adelante, dentro del mes. Es el número que el
    /// hub anuncia en su fila de Agenda y el que resume la tarjeta.
    ///
    /// **De hoy en adelante**, como las «Próximas» del web: contaba también el
    /// culto del domingo pasado que nadie marcó como hecho, así que el número
    /// solo crecía y dejaba de decir cuánto queda por hacer.
    let pendientes: Int
    /// Sin completar que caen en lo que queda de la semana en curso.
    let estaSemana: Int

    var proximo: CompromisoProximo? { proximos.first }

    static let vacio = ResumenAgenda(proximos: [], pendientes: 0, estaSemana: 0)
}

/// Un compromiso con su fecha ya resuelta. La semilla guarda el día del mes y
/// nada más —vale para el mes que sea, ver `AgendaViewModel`—, así que el día
/// de la semana hay que calcularlo, no leerlo.
struct CompromisoProximo: Identifiable {
    let evento: EventoAgenda
    let fecha: Date
    /// Días entre hoy y el compromiso. 0 = hoy, 1 = mañana.
    let enDias: Int

    var id: String { evento.id }

    /// `"VIE"` · `"FRI"`. **Con el calendario del aparato, no en UTC**: esta
    /// fecha se ARMA aquí a partir del día del mes y de hoy, no se lee de un
    /// texto guardado, así que no le aplica el aviso de `Fechas.diaSemanaCorto`.
    var diaSemana: String {
        L.formateador("EEE").string(from: fecha).uppercased()
    }

    var numDia: String { String(Calendar.current.component(.day, from: fecha)) }

    /// `"19:00 mañana"` · `"todo el día"`. Lo cercano se dice con palabras,
    /// que es como lo diría una secretaria; a partir de pasado mañana la
    /// palabra no aporta y basta la hora, porque la fila ya lleva su fecha.
    var cuando: String {
        let relativo: String? = switch enDias {
        case 0: L.t("hoy", "today")
        case 1: L.t("mañana", "tomorrow")
        default: nil
        }
        guard let hora = evento.hora else {
            return relativo ?? L.t("todo el día", "all day")
        }
        guard let relativo else { return hora }
        return "\(hora) \(relativo)"
    }

    /// `"MAÑANA · 19:00"`, la línea que encabeza la tarjeta.
    var titularCorto: String {
        let cuando = switch enDias {
        case 0: L.t("HOY", "TODAY")
        case 1: L.t("MAÑANA", "TOMORROW")
        default: "\(diaSemana) \(numDia)"
        }
        guard let hora = evento.hora else { return cuando }
        return "\(cuando) · \(hora)"
    }
}

extension AgendaRepository {
    /// Las cuentas del hub, calculadas de `eventos()`. Va en la extensión del
    /// protocolo a propósito: es aritmética sobre la lista, no algo que cada
    /// implementación deba repetir a su manera y con su propio criterio.
    func resumen(hoy: Date = Date()) async -> ResumenAgenda {
        let todos = (try? await eventos(mes: hoy)) ?? []
        let cal = Calendar.current
        let comps = cal.dateComponents([.year, .month], from: hoy)
        let inicioDeHoy = cal.startOfDay(for: hoy)

        // Sin completar: lo hecho no es un compromiso. Mismo criterio que la
        // fila de Agenda del hub, para que las dos cifras no discrepen.
        let pendientes = todos.filter { !$0.completado }

        let conFecha: [CompromisoProximo] = pendientes.compactMap { e in
            guard let fecha = Fechas.desdeTexto(e.fecha) else { return nil }
            // La fecha guardada se parsea en UTC; para restarla contra hoy hay
            // que traerla al día que representa en el calendario del aparato,
            // o "mañana" se convierte en "hoy" al oeste de Greenwich.
            var c = comps
            c.year = Fechas.calendarioUTC.component(.year, from: fecha)
            c.month = Fechas.calendarioUTC.component(.month, from: fecha)
            c.day = Fechas.calendarioUTC.component(.day, from: fecha)
            guard let local = cal.date(from: c) else { return nil }
            let dias = cal.dateComponents([.day], from: inicioDeHoy,
                                          to: cal.startOfDay(for: local)).day ?? 0
            return CompromisoProximo(evento: e, fecha: local, enDias: dias)
        }

        return ResumenAgenda(
            // Los de hoy en adelante, y dentro del mismo día los de todo el
            // día antes que los que tienen hora.
            proximos: conFecha
                .filter { $0.enDias >= 0 }
                .sorted { ($0.enDias, $0.evento.hora ?? "") < ($1.enDias, $1.evento.hora ?? "") },
            pendientes: conFecha.filter { $0.enDias >= 0 }.count,
            // También de hoy en adelante: el domingo pasado cae en la semana
            // en curso y la tarjeta decía «1 esta semana» con el próximo
            // compromiso a trece días.
            estaSemana: conFecha.filter {
                $0.enDias >= 0 && cal.isDate($0.fecha, equalTo: hoy, toGranularity: .weekOfYear)
            }.count)
    }
}

/// La agenda de verdad: tabla `agenda` de la base local, y de ahí a
/// `public.agenda` por el motor de sincronización.
///
/// **El `estado` es la fuente de si algo está hecho.** El web no tiene un
/// booleano `completado`: tiene `estado` con cinco valores, y "completada" es
/// uno de ellos. Aquí se traduce en las dos direcciones en vez de guardar los
/// dos y dejar que se contradigan. Una actividad cancelada NO cuenta como
/// completada —no se hizo— pero tampoco es un compromiso que siga en pie, así
/// que a efectos del hub se da por cerrada igual.
struct OfflineAgendaRepository: AgendaRepository {

    private var cola: DatabaseQueue { BaseLocal.compartida.cola }

    /// **Las del mes, con las series ya puestas en cada fecha.**
    ///
    /// Antes era un `like "2026-10%"` y nada más, así que una serie creada en
    /// el web —«Culto dominical, cada domingo» desde enero— salía UNA vez, el
    /// día que empezó, y en octubre no salía ninguna. El web guarda la serie
    /// como una fila con su regla y la expande al pintar; aquí se hace lo
    /// mismo, con la misma regla (`SerieAgenda`).
    ///
    /// Por eso se leen también las filas de meses anteriores: una serie que
    /// empezó en enero tiene fechas en octubre. Las sueltas siguen acotadas
    /// por texto, "YYYY-MM-DD" contra "YYYY-MM-DD", sin husos.
    func eventos(mes: Date) async throws -> [EventoAgenda] {
        let clave = Fechas.claveMes(mes)
        let desde = "\(clave)-01", hasta = "\(clave)-31"
        return try await cola.read { db in
            // Los nombres del padrón, para poner el de quien responde. Se leen
            // de una vez y no uno por fila: son las mismas cinco personas
            // repitiéndose en las actividades del mes.
            let nombres = try Self.nombresDelPadron(db)
            let filas = try EventoAgendaFila
                .filter(Column("borrado") == false)
                .filter(Column("fecha") <= hasta)
                .fetchAll(db)
            var lista: [EventoAgenda] = []
            for f in filas {
                guard SerieAgenda.repite(f.recurrencia) else {
                    if f.fecha >= desde { lista.append(Self.aEvento(f, nombres: nombres)) }
                    continue
                }
                for (fila, fechaOriginal) in SerieAgenda.fechas(de: f, desde: desde, hasta: hasta) {
                    var e = Self.aEvento(fila, nombres: nombres)
                    e.serieId = f.id
                    e.fechaOriginal = fechaOriginal
                    lista.append(e)
                }
            }
            // Por fecha y, dentro del día, las de todo el día primero: el
            // mismo orden que daba el `order by fecha, horaInicio` de antes.
            return lista.sorted { ($0.fecha, $0.hora ?? "") < ($1.fecha, $1.hora ?? "") }
        }
    }

    func evento(id: String) async throws -> EventoAgenda? {
        try await cola.read { db in
            guard let f = try EventoAgendaFila.fetchOne(db, key: id) else { return nil }
            var e = Self.aEvento(f, nombres: try Self.nombresDelPadron(db))
            e.esMaestraDeSerie = SerieAgenda.repite(f.recurrencia)
            return e
        }
    }

    func guardar(_ e: EventoAgenda) async throws {
        try await cola.write { db in
            // **Una fecha de una serie se guarda como excepción de la maestra**,
            // que es como lo hace el web con «Solo esta». Guardarla por su id
            // (`serie@fecha`) habría creado una fila suelta nueva y dejado la
            // fecha original en la serie: el culto saldría dos veces.
            if let serie = e.serieId, let fechaOriginal = e.fechaOriginal {
                guard var maestra = try EventoAgendaFila.fetchOne(db, key: serie) else { return }
                let editada = Self.aFila(e, previa: maestra)
                var enSuFecha = maestra
                enSuFecha.fecha = fechaOriginal
                maestra.excepciones = SerieAgenda.conCambios(
                    maestra.excepciones, fechaOriginal: fechaOriginal,
                    cambios: SerieAgenda.diferencias(editada, respectoDe: enSuFecha,
                                                     nombreResponsable: e.responsable))
                try maestra.update(db)
                try Self.encolar(db, id: serie, operacion: .actualizar)
                return
            }
            let previa = try EventoAgendaFila.fetchOne(db, key: e.id)
            try Self.aFila(e, previa: previa).save(db)
            try Self.encolar(db, id: e.id, operacion: previa == nil ? .crear : .actualizar)
        }
    }

    func eliminar(_ e: EventoAgenda, alcance: AlcanceSerie) async throws {
        guard let serie = e.serieId, let fechaOriginal = e.fechaOriginal else {
            return try await eliminar(id: e.id)
        }
        let todaLaSerie: Bool = try await cola.write { db in
            guard var maestra = try EventoAgendaFila.fetchOne(db, key: serie) else { return false }
            switch alcance {
            case .todaLaSerie:
                return true
            case .estaYSiguientes:
                // Cortar en la primera fecha es borrar la serie entera, y una
                // regla que termina antes de empezar no la entiende nadie.
                if fechaOriginal <= maestra.fecha { return true }
                (maestra.recurrencia, maestra.excepciones) =
                    SerieAgenda.cortada(maestra.recurrencia, maestra.excepciones, desde: fechaOriginal)
            case .soloEsta:
                maestra.excepciones = SerieAgenda.sinFecha(maestra.excepciones, fechaOriginal: fechaOriginal)
            }
            try maestra.update(db)
            try Self.encolar(db, id: serie, operacion: .actualizar)
            return false
        }
        if todaLaSerie { try await eliminar(id: serie) }
    }

    func eliminar(id: String) async throws {
        try await cola.write { db in
            // Lápida, no borrado: si desapareciera de la tabla, el otro
            // aparato no se enteraría nunca de que ya no está.
            guard var fila = try EventoAgendaFila.fetchOne(db, key: id) else { return }
            fila.borrado = true
            try fila.update(db)
            try Self.encolar(db, id: id, operacion: .eliminar)
        }
    }

    // MARK: - Traducción

    /// `uid` → nombre, del padrón que ya vive en el teléfono.
    static func nombresDelPadron(_ db: Database) throws -> [String: String] {
        var mapa: [String: String] = [:]
        let filas = try Row.fetchAll(db, sql: """
            select id, nombre from aportante where borrado = 0
            """)
        for f in filas { mapa[f["id"]] = f["nombre"] }
        return mapa
    }

    static func aEvento(_ f: EventoAgendaFila, nombres: [String: String] = [:]) -> EventoAgenda {
        // **Los tres de abajo se asignan fuera del `init`, y no por gusto:**
        // con ellos dentro, el compilador dejaba de poder comprobar la
        // expresión en un tiempo razonable —son veinte argumentos, la mitad
        // con ternarios—. Partirlo es lo que pide el propio error.
        var e = EventoAgenda(
            id: f.id,
            fecha: f.fecha,
            hora: f.diaCompleto ? nil : f.horaInicio,
            titulo: f.nombre,
            // **La descripción es la descripción, y ya.** Antes se leía como
            // `lugar · descripcion` y se guardaba tal cual, así que cada vuelta
            // de editar volvía a anteponer el lugar: `Salón · charla` pasaba a
            // `Salón · Salón · charla`. Misma forma que el fallo de las fechas
            // que documentan los `init` de las hojas. El lugar ya viaja en su
            // propio campo y las vistas lo pintan aparte.
            descripcion: f.descripcion,
            tipo: f.tipo == "otra" && !f.tipoPersonalizado.isEmpty
                ? .otro : TipoEvento(clave: f.tipo),
            completado: f.estado == "completada" || f.estado == "cancelada",
            todoDia: f.diaCompleto,
            horaFin: f.horaFin,
            lugar: f.lugar,
            // **Del padrón si lo hay, y si no el texto.** Son excluyentes,
            // como en el web: una actividad cuyo responsable es miembro trae el
            // id y el texto vacío, así que leer solo el texto la dejaba sin
            // responsable. Si el id apunta a alguien que ya no está, queda el
            // texto —normalmente vacío— antes que un id crudo en pantalla.
            responsable: f.miembroId.flatMap { nombres[$0] } ?? f.responsablePersona,
            responsableId: f.miembroId,
            ministerio: f.responsableMinisterio,
            estadoEvento: f.estado,
            esFechaImportante: f.esFechaImportante,
            recordatorios: Self.lista(f.recordatorios))
        // `notaPie` y `presupuesto` **no tienen columna**: se quedan vacíos al
        // leer y no se escriben. Ver el comentario de `aFila`.
        e.tipoPersonalizado = f.tipoPersonalizado
        e.invitado = f.invitado
        e.contacto = f.contacto
        return e
    }

    /// **Lo que esta app no edita, se conserva; no se pisa.**
    ///
    /// Se escribían en blanco `tipoPersonalizado` y `contacto`, y con un valor
    /// fijo `recurrencia` y `excepciones`: guardar una actividad desde la app
    /// **borraba del servidor** el tipo propio, el contacto del invitado, la
    /// repetición entera y sus excepciones. Ahora los tres primeros los edita
    /// la hoja del Mac y los otros dos se conservan de la fila previa.
    ///
    /// **La repetición se conserva y no se escribe**, aunque el handoff la
    /// ofrezca: el JSON de `recurrencia` es del web y aquí no se conocen sus
    /// claves. Escribir "semanal" a ojo sería repetir el fallo del `estado`
    /// traducido —valores que allá no significan nada—, así que hasta saberlas
    /// la hoja no la pregunta.
    ///
    /// **`notaPie` y `presupuesto` no tienen columna.** `notaPie` viajaba
    /// ocupando `invitado`, que es de otra cosa; al devolverle su significado
    /// se quedan los dos sin sitio y no se guardan. Pendiente de columna en el
    /// web, como `Movimiento.auditoria`.
    static func aFila(_ e: EventoAgenda, previa: EventoAgendaFila?) -> EventoAgendaFila {
        EventoAgendaFila(
            id: e.id,
            fecha: e.fecha,
            nombre: e.titulo,
            tipo: e.tipo.clave,
            tipoPersonalizado: e.tipoPersonalizado,
            horaInicio: e.todoDia ? nil : e.hora,
            horaFin: e.todoDia ? nil : e.horaFin,
            diaCompleto: e.todoDia,
            lugar: e.lugar,
            descripcion: e.descripcion,
            miembroId: e.responsableId,
            // Excluyentes, como en el web (`Agenda.tsx`): con id, el texto va
            // vacío. Guardar los dos deja dos verdades que pueden separarse —el
            // nombre se queda viejo en cuanto la persona cambie de apellido.
            responsablePersona: e.responsableId == nil ? e.responsable : "",
            responsableMinisterio: e.ministerio,
            invitado: e.invitado,
            contacto: e.contacto,
            // `completado` manda sobre el estado escrito: si la ficha dice
            // hecha, el estado tiene que decir lo mismo. Y una actividad nueva
            // sin estado nace "programada", como en el web.
            estado: e.completado ? "completada"
                                 : (e.estadoEvento.isEmpty ? "programada" : e.estadoEvento),
            recurrencia: previa?.recurrencia ?? #"{"tipo":"ninguna"}"#,
            excepciones: previa?.excepciones ?? "[]",
            recordatorios: Self.json(e.recordatorios),
            esFechaImportante: e.esFechaImportante,
            actualizadoEn: previa?.actualizadoEn,
            borrado: false)
    }

    /// El JSON de `recordatorios` va y viene como lista de textos. Si trae
    /// cualquier otra cosa —el web guarda offsets numéricos en algunas
    /// versiones— se devuelve vacío en vez de tumbar la lectura de la agenda.
    static func lista(_ json: String) -> [String] {
        guard let d = json.data(using: .utf8),
              let v = try? JSONDecoder().decode([String].self, from: d) else { return [] }
        return v
    }

    static func json(_ v: [String]) -> String {
        guard let d = try? JSONEncoder().encode(v),
              let s = String(data: d, encoding: .utf8) else { return "[]" }
        return s
    }

    private static func encolar(_ db: Database, id: String,
                                operacion: OperacionPendiente.Operacion) throws {
        let previa = try OperacionPendiente
            .filter(Column("entidad") == "evento" && Column("registroId") == id)
            .fetchOne(db)
        // Un alta que todavía no ha salido y se edita sigue siendo un alta:
        // mandar `update` de algo que allá no existe no actualiza nada.
        let efectiva: OperacionPendiente.Operacion =
            (previa?.operacion == OperacionPendiente.Operacion.crear.rawValue
             && operacion == .actualizar) ? .crear : operacion
        try OperacionPendiente
            .filter(Column("entidad") == "evento" && Column("registroId") == id)
            .deleteAll(db)
        var nueva = OperacionPendiente(id: nil, entidad: "evento", registroId: id,
                                       operacion: efectiva.rawValue,
                                       creadoEn: previa?.creadoEn ?? Date().timeIntervalSince1970,
                                       intentos: 0, ultimoError: nil)
        try nueva.insert(db)
    }
}

/// **La repetición del web, leída y escrita con sus propias claves.**
///
/// Una serie es UNA fila de `agenda`: la maestra, con su primera fecha en
/// `fecha`, su regla en `recurrencia` y lo que cambia en fechas concretas en
/// `excepciones`. Es un port de `services/agenda/recurrencia.ts` del web, regla
/// por regla, para que el iPhone y el web pongan los cultos en los mismos
/// días; si allí cambia, aquí tiene que cambiar igual.
///
/// - `recurrencia`: `{"tipo": "semanal", "intervalo": 1, "diasSemana": [0],
///   "fin": {"tipo": "nunca"}}`. Tipos: ninguna, semanal, quincenal, mensual,
///   anual, personalizada. `diasSemana` va de 0 = domingo a 6 = sábado. `fin`
///   es nunca, `hasta` (fecha incluida) o `conteo` (cuántas fechas).
/// - `excepciones`: `[{"fechaOriginal": "2026-10-18", "eliminada": true}]` o
///   `{"fechaOriginal": …, "cambios": {"hora_inicio": "11:00", …}}`, con los
///   nombres de columna del web.
///
/// Se lee y se escribe como diccionario y no con un `Codable`: lo que esta app
/// no conoce tiene que volver al servidor igual que llegó.
enum SerieAgenda {

    /// Si la fila es una serie. Un JSON roto cuenta como suelta, como en el web.
    static func repite(_ recurrencia: String) -> Bool {
        let tipo = (objeto(recurrencia) as? [String: Any])?["tipo"] as? String ?? "ninguna"
        return tipo != "ninguna"
    }

    /// Las fechas de la serie que caen entre `desde` y `hasta`, cada una con
    /// su fila ya lista —la maestra en esa fecha, con sus cambios aplicados— y
    /// su fecha original, que es la que identifica la excepción.
    static func fechas(de maestra: EventoAgendaFila, desde: String,
                       hasta: String) -> [(EventoAgendaFila, String)] {
        let regla = (objeto(maestra.recurrencia) as? [String: Any]) ?? [:]
        let fin = regla["fin"] as? [String: Any]
        let finHasta = fin?["tipo"] as? String == "hasta" ? fin?["hasta"] as? String : nil
        let finConteo = fin?["tipo"] as? String == "conteo" ? (fin?["conteo"] as? NSNumber)?.intValue : nil
        var porFecha: [String: [String: Any]] = [:]
        for e in lista(maestra.excepciones) {
            if let f = e["fechaOriginal"] as? String { porFecha[f] = e }
        }
        // Margen de un mes, como el web: una fecha de noviembre movida a
        // octubre con un cambio tiene que salir en octubre.
        let tope = dia(hasta).flatMap { cal.date(byAdding: .day, value: 31, to: $0) }.map(texto) ?? hasta

        var salida: [(EventoAgendaFila, String)] = []
        var cuenta = 0
        recorrer(regla, ancla: maestra.fecha) { fechaOriginal in
            if let finHasta, fechaOriginal > finHasta { return false }
            cuenta += 1
            if let finConteo, cuenta > finConteo { return false }
            if fechaOriginal > tope { return false }
            let exc = porFecha[fechaOriginal]
            if (exc?["eliminada"] as? Bool) == true { return true }
            var fila = maestra
            fila.id = "\(maestra.id)@\(fechaOriginal)"
            fila.fecha = fechaOriginal
            if let cambios = exc?["cambios"] as? [String: Any] { aplicar(cambios, a: &fila) }
            if fila.fecha >= desde && fila.fecha <= hasta { salida.append((fila, fechaOriginal)) }
            return true
        }
        return salida
    }

    /// `fechasSerie` del web: las fechas en orden, hasta que `siguiente` diga
    /// basta. Con un tope duro por si una regla rara no terminara nunca.
    private static func recorrer(_ regla: [String: Any], ancla: String,
                                 siguiente: (String) -> Bool) {
        guard let inicio = dia(ancla) else { return }
        let tipo = regla["tipo"] as? String ?? "ninguna"
        let crudo = (regla["intervalo"] as? NSNumber)?.intValue ?? 0
        let intervalo = crudo > 0 ? crudo : (tipo == "quincenal" ? 2 : 1)
        let topeDuro = 3000

        if tipo == "mensual" || tipo == "anual" {
            let paso = tipo == "mensual" ? intervalo : intervalo * 12
            let c = cal.dateComponents([.year, .month, .day], from: inicio)
            for k in 0..<topeDuro {
                let meses = (c.month! - 1) + k * paso
                var d = DateComponents(year: c.year! + meses / 12, month: meses % 12 + 1, day: 1)
                guard let primero = cal.date(from: d),
                      let largo = cal.range(of: .day, in: .month, for: primero)?.count else { return }
                // El 31 cae en el último día de los meses que no lo tienen.
                d.day = min(c.day!, largo)
                guard let f = cal.date(from: d), siguiente(texto(f)) else { return }
            }
            return
        }

        // Familia semanal: semanal (1), quincenal (2), personalizada (la suya).
        let cada = tipo == "quincenal" ? 2 : tipo == "semanal" ? 1 : intervalo
        let diaDeAncla = cal.component(.weekday, from: inicio) - 1
        let marcados = ((regla["diasSemana"] as? [NSNumber])?.map(\.intValue) ?? [])
            .filter { (0...6).contains($0) }
        let dias = (marcados.isEmpty ? [diaDeAncla] : marcados).sorted()
        guard let domingo = cal.date(byAdding: .day, value: -diaDeAncla, to: inicio) else { return }
        var dadas = 0
        var semana = 0
        while dadas < topeDuro {
            defer { semana += cada }
            for d in dias {
                guard let f = cal.date(byAdding: .day, value: semana * 7 + d, to: domingo) else { return }
                guard f >= inicio else { continue }
                dadas += 1
                if !siguiente(texto(f)) { return }
            }
        }
    }

    /// Aplica los cambios de una excepción. `responsable_member_id` solo se
    /// toma si es un uid: el web guarda ahí su id LOCAL, un número que en otro
    /// aparato no señala a nadie, y entonces se deja el de la maestra.
    static func aplicar(_ c: [String: Any], a f: inout EventoAgendaFila) {
        func txt(_ k: String) -> String?? {
            guard let v = c[k] else { return nil }
            return .some(v as? String)
        }
        func bool(_ k: String) -> Bool? {
            (c[k] as? NSNumber)?.boolValue
        }
        if let v = txt("nombre") { f.nombre = v ?? "" }
        if let v = txt("tipo"), let v { f.tipo = v }
        if let v = txt("tipo_personalizado") { f.tipoPersonalizado = v ?? "" }
        if let v = txt("fecha"), let v, !v.isEmpty { f.fecha = v }
        if let v = txt("hora_inicio") { f.horaInicio = v }
        if let v = txt("hora_fin") { f.horaFin = v }
        if let v = bool("dia_completo") { f.diaCompleto = v }
        if let v = txt("lugar") { f.lugar = v ?? "" }
        if let v = txt("descripcion") { f.descripcion = v ?? "" }
        if let v = c["responsable_member_id"] {
            if v is NSNull { f.miembroId = nil } else if let uid = v as? String { f.miembroId = uid }
        }
        if let v = txt("responsable_persona") { f.responsablePersona = v ?? "" }
        if let v = txt("responsable_ministerio") { f.responsableMinisterio = v ?? "" }
        if let v = txt("invitado") { f.invitado = v ?? "" }
        if let v = txt("contacto") { f.contacto = v ?? "" }
        if let v = txt("estado"), let v { f.estado = v }
        if let v = bool("es_fecha_importante") { f.esFechaImportante = v }
    }

    /// Lo que cambió en esa fecha respecto de la serie, en el formato de
    /// `payloadACambios` del web: vacíos como `null`, booleanos como 0/1.
    ///
    /// Solo lo que cambió, no la ficha entera como hace el web: así, si luego
    /// se cambia el lugar de toda la serie, esta fecha lo sigue.
    ///
    /// **El responsable del padrón viaja como texto**: el web lee en
    /// `responsable_member_id` su id local, no el uid, y un uid ahí lo dejaría
    /// sin nombre. Con el nombre en `responsable_persona` se ve igual en los dos.
    static func diferencias(_ a: EventoAgendaFila, respectoDe b: EventoAgendaFila,
                            nombreResponsable: String) -> [String: Any] {
        func nulo(_ s: String?) -> Any { (s?.isEmpty ?? true) ? NSNull() : s! }
        var c: [String: Any] = [:]
        if a.nombre != b.nombre { c["nombre"] = a.nombre }
        if a.tipo != b.tipo { c["tipo"] = a.tipo }
        if a.tipoPersonalizado != b.tipoPersonalizado { c["tipo_personalizado"] = nulo(a.tipoPersonalizado) }
        if a.fecha != b.fecha { c["fecha"] = a.fecha }
        if a.horaInicio != b.horaInicio { c["hora_inicio"] = nulo(a.horaInicio) }
        if a.horaFin != b.horaFin { c["hora_fin"] = nulo(a.horaFin) }
        if a.diaCompleto != b.diaCompleto { c["dia_completo"] = a.diaCompleto ? 1 : 0 }
        if a.lugar != b.lugar { c["lugar"] = nulo(a.lugar) }
        if a.descripcion != b.descripcion { c["descripcion"] = nulo(a.descripcion) }
        if a.miembroId != b.miembroId || a.responsablePersona != b.responsablePersona {
            c["responsable_member_id"] = NSNull()
            c["responsable_persona"] = nulo(a.miembroId == nil ? a.responsablePersona : nombreResponsable)
        }
        if a.responsableMinisterio != b.responsableMinisterio {
            c["responsable_ministerio"] = nulo(a.responsableMinisterio)
        }
        if a.invitado != b.invitado { c["invitado"] = nulo(a.invitado) }
        if a.contacto != b.contacto { c["contacto"] = nulo(a.contacto) }
        if a.estado != b.estado { c["estado"] = a.estado }
        if a.esFechaImportante != b.esFechaImportante { c["es_fecha_importante"] = a.esFechaImportante ? 1 : 0 }
        return c
    }

    /// Pone los cambios de una fecha, sustituyendo los que hubiera. Si la
    /// excepción anterior traía un responsable con id local del web y ahora
    /// no se tocó el responsable, ese se conserva: aquí no se sabe leer, pero
    /// el web sí.
    static func conCambios(_ excepciones: String, fechaOriginal: String,
                           cambios: [String: Any]) -> String {
        var todas = lista(excepciones)
        let previa = todas.first { $0["fechaOriginal"] as? String == fechaOriginal }
        todas.removeAll { $0["fechaOriginal"] as? String == fechaOriginal }
        var finales = cambios
        if let antes = previa?["cambios"] as? [String: Any],
           let id = antes["responsable_member_id"], id is NSNumber,
           cambios["responsable_member_id"] == nil {
            finales["responsable_member_id"] = id
            if let p = antes["responsable_persona"] { finales["responsable_persona"] = p }
        }
        if !finales.isEmpty {
            todas.append(["fechaOriginal": fechaOriginal, "cambios": finales])
        }
        return json(todas, siFalla: excepciones)
    }

    /// «Solo esta»: la fecha sale de la serie.
    static func sinFecha(_ excepciones: String, fechaOriginal: String) -> String {
        var todas = lista(excepciones)
        todas.removeAll { $0["fechaOriginal"] as? String == fechaOriginal }
        todas.append(["fechaOriginal": fechaOriginal, "eliminada": true])
        return json(todas, siFalla: excepciones)
    }

    /// «Esta y las siguientes»: la serie termina el día antes, y las
    /// excepciones de ahí en adelante se van con ella. `truncarSerieAgenda`.
    static func cortada(_ recurrencia: String, _ excepciones: String,
                        desde: String) -> (String, String) {
        guard var regla = objeto(recurrencia) as? [String: Any],
              let d = dia(desde), let antes = cal.date(byAdding: .day, value: -1, to: d)
        else { return (recurrencia, excepciones) }
        regla["fin"] = ["tipo": "hasta", "hasta": texto(antes)]
        let quedan = lista(excepciones).filter { ($0["fechaOriginal"] as? String ?? "") < desde }
        return (json(regla, siFalla: recurrencia), json(quedan, siFalla: excepciones))
    }

    // MARK: - Fechas y JSON

    /// Gregoriano en UTC: aquí se cuentan días de calendario, y en un huso con
    /// horario de verano sumar 7 días a medianoche puede caer en el día de antes.
    private static let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    private static func dia(_ s: String) -> Date? {
        let p = s.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        return cal.date(from: DateComponents(year: p[0], month: p[1], day: p[2]))
    }

    private static func texto(_ d: Date) -> String {
        let c = cal.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }

    private static func objeto(_ s: String) -> Any? {
        s.data(using: .utf8).flatMap { try? JSONSerialization.jsonObject(with: $0) }
    }

    private static func lista(_ s: String) -> [[String: Any]] {
        (objeto(s) as? [Any])?.compactMap { $0 as? [String: Any] } ?? []
    }

    private static func json(_ v: Any, siFalla: String) -> String {
        guard let d = try? JSONSerialization.data(withJSONObject: v, options: [.sortedKeys]),
              let s = String(data: d, encoding: .utf8) else { return siFalla }
        return s
    }
}

/// El único sitio donde se elige implementación: maqueta sin sesión, base con
/// ella. Igual que `repositorioMembresia()` y `repositorioServicios()`.
func repositorioAgenda() -> AgendaRepository {
    ModoRevision.sinLogin ? MockAgendaRepository() : OfflineAgendaRepository()
}

struct MockAgendaRepository: AgendaRepository {
    /// La semilla va por día del mes, así que se coloca en el mes que se pida
    /// y la maqueta enseña algo se mire el mes que se mire. Lo que se dé de
    /// alta en modo revisión vive en `añadidos` mientras dure la app: sin eso,
    /// crear una actividad y volver a entrar la hacía desaparecer, que es
    /// justo lo que la pantalla promete que no pasa.
    func eventos(mes: Date) async throws -> [EventoAgenda] {
        try? await Task.sleep(nanoseconds: 100_000_000)
        let base = Self.semilla.map {
            EventoAgenda(id: $0.id, dia: $0.dia, hora: $0.hora, titulo: $0.titulo,
                         descripcion: $0.descripcion, tipo: $0.tipo,
                         completado: $0.completado, en: mes,
                         todoDia: $0.todoDia, horaFin: $0.horaFin, lugar: $0.lugar,
                         responsable: $0.responsable, ministerio: $0.ministerio,
                         presupuesto: $0.presupuesto, notaPie: $0.notaPie,
                         repeticion: $0.repeticion, estadoEvento: $0.estadoEvento,
                         esFechaImportante: $0.esFechaImportante,
                         recordatorios: $0.recordatorios)
        }
        let clave = Fechas.claveMes(mes)
        // Una actividad de la semilla que se editó o se borró en esta sesión
        // deja de salir como semilla: editarla la duplicaba y borrarla no
        // hacía nada, ahora que la agenda deja hacer las dos cosas.
        //
        // **La editada se queda en su sitio**, como en la base de verdad, que
        // actualiza la fila sin moverla. Iba al final: marcar «Hecha» con el
        // círculo del iPhone mandaba la actividad al fondo de su día, bajo el
        // dedo (22-oct). Si la edición la llevó a otro mes, sale de este.
        let editadas = Dictionary(Self.añadidos.map { ($0.id, $0) }, uniquingKeysWith: { $1 })
        let enSuSitio = base.filter { !Self.borrados.contains($0.id) }.compactMap { semilla in
            guard let editada = editadas[semilla.id] else { return semilla }
            return editada.fecha.hasPrefix(clave) ? editada : nil
        }
        let deLaSemilla = Set(base.map(\.id))
        return enSuSitio + Self.añadidos.filter { !deLaSemilla.contains($0.id) && $0.fecha.hasPrefix(clave) }
    }

    func guardar(_ e: EventoAgenda) async throws {
        Self.añadidos.removeAll { $0.id == e.id }
        Self.añadidos.append(e)
    }

    func eliminar(id: String) async throws {
        Self.añadidos.removeAll { $0.id == id }
        Self.borrados.insert(id)
    }

    nonisolated(unsafe) private static var borrados: Set<String> = []

    /// Lo dado de alta en esta sesión. Estático porque el repositorio se crea
    /// nuevo en cada llamada a `repositorioAgenda()`.
    nonisolated(unsafe) private static var añadidos: [EventoAgenda] = []

    /// Compromisos sin completar del mes. La sidebar del iPad y el hub de
    /// Secretaría lo leen de aquí en vez de llevar cada uno su propio número.
    static var pendientesCount: Int { semilla.filter { !$0.completado }.count }

    private static let semilla: [EventoAgenda] = [
            EventoAgenda(id: "1",  dia: 2,  hora: "10:00", titulo: L.t("Culto matutino", "Morning service"),             descripcion: L.t("roster completo", "full roster"),                     tipo: .culto,    completado: true),
            EventoAgenda(id: "2",  dia: 5,  hora: "19:30", titulo: L.t("Reunión de oración", "Prayer meeting"),          descripcion: "",                                                        tipo: .reunion,  completado: true),
            EventoAgenda(id: "3",  dia: 9,  hora: "10:00", titulo: L.t("Culto matutino", "Morning service"),             descripcion: L.t("roster completo", "full roster"),                     tipo: .culto,    completado: true),
            EventoAgenda(id: "4",  dia: 12, hora: "19:30", titulo: L.t("Reunión de oración", "Prayer meeting"),          descripcion: "",                                                        tipo: .reunion,  completado: true),
            EventoAgenda(id: "5",  dia: 16, hora: "10:00", titulo: L.t("Culto matutino", "Morning service"),             descripcion: L.t("roster completo", "full roster"),                     tipo: .culto,    completado: true),
            EventoAgenda(id: "6",  dia: 16, hora: nil,     titulo: L.t("Depósito bancario", "Bank deposit"),             descripcion: L.t("Banorte · pendiente", "Chase · pending"),            tipo: .deposito, completado: true),
            EventoAgenda(id: "7",  dia: 19, hora: "19:30", titulo: L.t("Reunión de oración", "Prayer meeting"),          descripcion: "",                                                        tipo: .reunion,  completado: true),
            EventoAgenda(id: "8",  dia: 20, hora: nil,     titulo: L.t("Revisar bandeja", "Review tray"),                descripcion: L.t("7 movimientos pendientes · vence hoy", "7 pending transactions · due today"), tipo: .tarea, completado: false),
            EventoAgenda(id: "9",  dia: 20, hora: nil,     titulo: L.t("Llamar a Javier Medina", "Call Javier Medina"),  descripcion: L.t("Confirmar iglesia destino del traslado", "Confirm destination church for transfer"), tipo: .tarea, completado: false),
            EventoAgenda(id: "10", dia: 20, hora: nil,     titulo: L.t("Firmar acta 2026-07", "Sign minutes 2026-07"),   descripcion: L.t("Completado el 19 de agosto", "Completed on August 19"), tipo: .tarea, completado: true),
            EventoAgenda(id: "11", dia: 21, hora: "19:00", titulo: L.t("Consejo de ancianos", "Elders council"),         descripcion: L.t("salón anexo · levantar acta", "annex hall · take minutes"), tipo: .reunion, completado: false),
            EventoAgenda(id: "12", dia: 23, hora: "10:00", titulo: L.t("Culto matutino", "Morning service"),             descripcion: L.t("roster completo", "full roster"),                     tipo: .culto,    completado: false),
            EventoAgenda(id: "13", dia: 23, hora: nil,     titulo: L.t("Depósito bancario", "Bank deposit"),             descripcion: L.t("Banorte · 14 movimientos sin depositar", "Chase · 14 undeposited transactions"), tipo: .deposito, completado: false),
            EventoAgenda(id: "14", dia: 26, hora: nil,     titulo: L.t("Carta de traslado · J. Medina", "Transfer letter · J. Medina"), descripcion: L.t("Pendiente de firma del pastor", "Awaiting pastor's signature"), tipo: .carta, completado: false),
            EventoAgenda(id: "15", dia: 26, hora: "19:30", titulo: L.t("Reunión de oración", "Prayer meeting"),          descripcion: "",                                                        tipo: .reunion,  completado: false),
    ]
}
