import Foundation
import GRDB

protocol CartasRepository {
    func emitidas() async throws -> [CartaEmitida]
    /// Alta o edición: lo que llega es la carta entera. No existía, y por eso
    /// emitir una carta solo la metía en un array del view model.
    func guardar(_ c: CartaEmitida) async throws
    func eliminar(id: String) async throws
    /// **El folio lo decide el repositorio, no la pantalla.** Estaba en el
    /// ViewModel, contando de la lista que tuviera cargada y con OTRO formato
    /// —"2026-014" frente al `CAR-2026-0014` del web—, así que la misma iglesia
    /// llevaba dos series de folios y la del teléfono no veía las cartas
    /// emitidas desde el escritorio: contaba solo las suyas.
    ///
    /// Es la misma razón por la que el registro se anota aquí: emitir una carta
    /// desde otro sitio tiene que numerarla igual.
    func siguienteFolio(fecha: Date) async -> String
}

/// `CAR-2026-0007`. **El formato es el del web** (`nextFolio` en su `db.ts`):
/// prefijo, año de la fecha de emisión y cuatro dígitos.
enum FolioCarta {
    static let prefijo = "CAR"

    static func texto(anio: String, seq: Int) -> String {
        "\(prefijo)-\(anio)-\(String(format: "%04d", seq))"
    }

    /// `"P-6"`. El que lleva una carta que todavía no ha subido. La marca es la
    /// misma que la de los movimientos: quien lo vea sabe que ese número aún no
    /// es el suyo, y por eso no se imprime.
    static func provisional(seq: Int) -> String { "P-\(seq)" }

    /// El número de un folio provisional. **Cuenta para el siguiente**: sin
    /// esto, dos borradores sin subir salían los dos "P-1" y en la lista no se
    /// distinguían. Lo cazó una prueba, no la pantalla.
    static func seqProvisional(de folio: String) -> Int? {
        guard folio.hasPrefix("P-") else { return nil }
        return Int(folio.dropFirst(2))
    }

    /// El número de un folio de ese año, o `nil` si no lo es. Con esto, contar
    /// mira TODAS las cartas de la iglesia —las que subió el escritorio
    /// incluidas—, que es lo que evita repetir número.
    static func seq(de folio: String, anio: String) -> Int? {
        let esperado = "\(prefijo)-\(anio)-"
        guard folio.hasPrefix(esperado) else { return nil }
        return Int(folio.dropFirst(esperado.count))
    }
}

extension CartasRepository {
    /// El siguiente libre del año, contado de las cartas que ya existen. La
    /// cuenta es idéntica a la del web —`MAX(seq) + 1` del año— y por eso vive
    /// en la extensión del protocolo: no es algo que cada implementación deba
    /// repetir a su manera.
    func siguienteFolio(_ emitidas: [CartaEmitida], fecha: Date) -> String {
        let anio = String(Fechas.claveDia(fecha).prefix(4))
        let maximo = emitidas.compactMap { FolioCarta.seq(de: $0.folio, anio: anio) }.max() ?? 0
        return FolioCarta.texto(anio: anio, seq: maximo + 1)
    }
}

struct MockCartasRepository: CartasRepository {
    func emitidas() async throws -> [CartaEmitida] {
        try? await Task.sleep(nanoseconds: 100_000_000)
        // Lo emitido en esta sesión primero.
        return Self.añadidas.reversed() + Self.semilla
    }

    func guardar(_ c: CartaEmitida) async throws {
        Self.añadidas.removeAll { $0.id == c.id }
        Self.añadidas.append(c)
    }

    func siguienteFolio(fecha: Date) async -> String {
        siguienteFolio((try? await emitidas()) ?? [], fecha: fecha)
    }

    func eliminar(id: String) async throws {
        Self.añadidas.removeAll { $0.id == id }
    }

    nonisolated(unsafe) private static var añadidas: [CartaEmitida] = []

    /// El año es el corriente para que la maqueta no envejezca, como pasó con
    /// los compromisos del hub.
    private static var semilla: [CartaEmitida] {
        let año = Calendar.current.component(.year, from: Date())
        return [
            CartaEmitida(id: "1", folio: FolioCarta.texto(anio: String(año), seq: 1), tipo: .traslado,
                         fechaEmision: "\(año)-08-20",
                         lugarEmision: L.t("Monterrey, Nuevo León", "Houston, Texas"),
                         destinatarioTipo: "iglesia",
                         destinatarioNombre: "Javier Medina Cruz",
                         asunto: L.t("Carta de traslado", "Transfer letter"),
                         // **Con cuerpo, no en blanco.** Las dos cartas de la
                         // maqueta salían con "[El cuerpo de la carta todavía
                         // está en blanco]", y son las que se fotografían para
                         // la ficha de la tienda (24-sep).
                         saludo: L.t("Estimados hermanos:", "Dear brothers and sisters:"),
                         cuerpo: L.t("Por medio de la presente hacemos constar que el hermano Javier Medina Cruz ha sido miembro en plena comunión de esta congregación desde noviembre de 2016, bautizado en agua y activo en el ministerio de enseñanza.\n\nA petición suya, y por cambio de residencia, lo encomendamos a su congregación con nuestra recomendación y afecto, confiando en que será recibido como tal.",
                                     "This letter certifies that brother Javier Medina Cruz has been a member in full communion of this congregation since November 2016, baptized in water and active in the teaching ministry.\n\nAt his request, and because he is moving, we commend him to your congregation with our recommendation and affection, trusting that he will be received as such."),
                         despedida: L.t("En Cristo,", "In Christ,"),
                         estado: "emitida"),
            CartaEmitida(id: "2", folio: FolioCarta.texto(anio: String(año), seq: 2), tipo: .certificadoMiembro,
                         fechaEmision: "\(año)-08-28",
                         lugarEmision: L.t("Monterrey, Nuevo León", "Houston, Texas"),
                         destinatarioTipo: "miembro",
                         destinatarioNombre: "Ana Lucía Torres",
                         asunto: L.t("Constancia de membresía", "Membership certificate"),
                         saludo: L.t("A quien corresponda:", "To whom it may concern:"),
                         cuerpo: L.t("Hacemos constar que la hermana Ana Lucía Torres es miembro activo de esta congregación desde agosto de 2016. Fue bautizada en agua y sirve en el equipo de intercesión.\n\nSe extiende la presente a petición de la interesada, para los fines que a ella convengan.",
                                     "We certify that sister Ana Lucía Torres has been an active member of this congregation since August 2016. She was baptized in water and serves on the intercession team.\n\nThis certificate is issued at her request, for whatever purpose she may need it."),
                         despedida: L.t("Atentamente,", "Sincerely,"),
                         estado: "emitida"),
        ]
    }
}

/// Las cartas de verdad: tabla `carta` de la base local, y de ahí a
/// `public.cartas` por el motor de sincronización.
struct OfflineCartasRepository: CartasRepository {

    private var cola: DatabaseQueue { BaseLocal.compartida.cola }

    func emitidas() async throws -> [CartaEmitida] {
        try await cola.read { db in
            try CartaFila
                .filter(Column("borrado") == false)
                .order(Column("fechaEmision").desc)
                .fetchAll(db)
                .map(Self.aCarta)
        }
    }

    func guardar(_ c: CartaEmitida) async throws {
        let previa = try await cola.read { db in try CartaFila.fetchOne(db, key: c.id) }
        try await cola.write { db in
            try Self.aFila(c, previa: previa).save(db)
            try Self.encolar(db, id: c.id, operacion: previa == nil ? .crear : .actualizar)
        }
        // **El registro se anota aquí y no en la pantalla.** Emitir una carta
        // desde otro sitio —el iPad, un flujo nuevo— tiene que dejar el mismo
        // rastro. Y solo al PASAR a emitida: guardar dos veces una carta ya
        // emitida no es emitirla dos veces.
        if c.estado == "emitida" && previa?.estado != "emitida" {
            // `destinatario`, no `nombre`: las claves de `datos` las lee
            // también el web, y allí la frase pide esa. Ver `SUCESOS` en su
            // `src/db.ts`.
            await anotarSuceso(.cartaEmitida, ["folio": c.folio,
                                               "destinatario": c.destinatarioNombre])
        }
    }

    /// **Un folio PROVISIONAL, porque el bueno lo da el servidor.**
    ///
    /// Contarlo aquí es lo que hizo nacer cuatro actas con el mismo folio: dos
    /// aparatos sin sincronizar calculan el mismo número. El definitivo lo
    /// entrega el contador de Postgres al subir, en un solo statement, y hasta
    /// entonces la carta lleva este —marcado con "P-", como los movimientos—
    /// que se ve y no se imprime.
    ///
    /// Se cuentan también las borradas: su número se emitió y está citado.
    func siguienteFolio(fecha: Date) async -> String {
        let anio = String(Fechas.claveDia(fecha).prefix(4))
        let maximo = (try? await cola.read { db in
            let folios = try String.fetchAll(db, sql: "select folio from carta")
            // Los definitivos del año y los provisionales que esperan turno:
            // el siguiente tiene que ir por delante de los dos.
            return folios.compactMap {
                FolioCarta.seq(de: $0, anio: anio) ?? FolioCarta.seqProvisional(de: $0)
            }.max()
        }) ?? nil
        return FolioCarta.provisional(seq: (maximo ?? 0) + 1)
    }

    func eliminar(id: String) async throws {
        try await cola.write { db in
            guard var fila = try CartaFila.fetchOne(db, key: id) else { return }
            fila.borrado = true
            try fila.update(db)
            try Self.encolar(db, id: id, operacion: .eliminar)
        }
    }

    // MARK: - Traducción

    static func aCarta(_ f: CartaFila) -> CartaEmitida {
        CartaEmitida(id: f.id,
                     folio: f.folio,
                     // Por la CLAVE del web, no por el nombre del `case`:
                     // `constanciaActivo`, `constanciaServicio` y
                     // `certificacion` no coinciden. Ver `TipoPlantilla.clave`.
                     tipo: TipoPlantilla(clave: f.tipo),
                     fechaEmision: f.fechaEmision,
                     lugarEmision: f.lugarEmision,
                     destinatarioTipo: f.destinatarioTipo,
                     destinatarioNombre: f.destinatarioNombre,
                     destinatarioDireccion: f.destinatarioDireccion,
                     asunto: f.asunto,
                     saludo: f.saludo,
                     cuerpo: f.cuerpoHtml,
                     despedida: f.despedida,
                     firmas: Self.firmas(f.firmas),
                     observaciones: f.observaciones,
                     estado: f.estado,
                     entregadaA: f.entregadaA,
                     fechaEntrega: f.fechaEntrega)
    }

    /// **Una carta nueva nace con folio provisional**; una que se edita conserva
    /// lo que ya tuviera. Las que bajan del servidor llegan con el suyo bueno y
    /// no pasan por aquí.
    ///
    /// **Un folio ya bueno no lo pisa la pantalla.** La carta que llega aquí
    /// es la que la pantalla tenía cargada, y puede ser de ANTES de que el
    /// servidor le diera su número: visto el 17-oct en el Mac, un borrador
    /// subió como CAR-2026-0009, se emitió desde la lista sin recargar y el
    /// servidor quedó con «P-3» y sin marca para pedir otro.
    static func aFila(_ c: CartaEmitida, previa: CartaFila?) -> CartaFila {
        CartaFila(id: c.id,
                  folio: previa.map { $0.folioProvisional ? c.folio : $0.folio } ?? c.folio,
                  tipo: c.tipo.clave,
                  fechaEmision: c.fechaEmision,
                  lugarEmision: c.lugarEmision,
                  miembroId: previa?.miembroId,
                  destinatarioTipo: c.destinatarioTipo,
                  destinatarioNombre: c.destinatarioNombre,
                  destinatarioDireccion: c.destinatarioDireccion,
                  asunto: c.asunto,
                  saludo: c.saludo,
                  cuerpoHtml: c.cuerpo,
                  despedida: c.despedida,
                  firmas: Self.jsonFirmas(c.firmas),
                  observaciones: c.observaciones,
                  estado: c.estado,
                  // El historial lo lleva el web; aquí no se toca para no
                  // borrarlo al reeditar una carta que vino de allá.
                  historialEstados: previa?.historialEstados ?? "[]",
                  entregadaA: c.entregadaA,
                  fechaEntrega: c.fechaEntrega,
                  actualizadoEn: previa?.actualizadoEn,
                  borrado: false,
                  // Nueva: el folio que lleva es el provisional. Editada:
                  // conserva lo que tuviera, que puede ser un folio ya bueno.
                  folioProvisional: previa?.folioProvisional ?? true)
    }

    /// **La firma del web es un objeto**, con nombre y cargo; el iOS solo pide
    /// el nombre. Se leen los dos y se escribe el nombre con el cargo vacío,
    /// igual que con los acuerdos de las actas.
    private struct FirmaJSON: Codable {
        var nombre: String
        var cargo: String = ""
    }

    static func firmas(_ json: String) -> [String] {
        guard let d = json.data(using: .utf8) else { return [] }
        if let v = try? JSONDecoder().decode([FirmaJSON].self, from: d) { return v.map(\.nombre) }
        // Una fila vieja puede traer una lista de cadenas.
        return (try? JSONDecoder().decode([String].self, from: d)) ?? []
    }

    static func jsonFirmas(_ nombres: [String]) -> String {
        let v = nombres.map { FirmaJSON(nombre: $0) }
        guard let d = try? JSONEncoder().encode(v),
              let s = String(data: d, encoding: .utf8) else { return "[]" }
        return s
    }

    private static func encolar(_ db: Database, id: String,
                                operacion: OperacionPendiente.Operacion) throws {
        let previa = try OperacionPendiente
            .filter(Column("entidad") == "carta" && Column("registroId") == id)
            .fetchOne(db)
        let efectiva: OperacionPendiente.Operacion =
            (previa?.operacion == OperacionPendiente.Operacion.crear.rawValue
             && operacion == .actualizar) ? .crear : operacion
        try OperacionPendiente
            .filter(Column("entidad") == "carta" && Column("registroId") == id)
            .deleteAll(db)
        var nueva = OperacionPendiente(id: nil, entidad: "carta", registroId: id,
                                       operacion: efectiva.rawValue,
                                       creadoEn: previa?.creadoEn ?? Date().timeIntervalSince1970,
                                       intentos: 0, ultimoError: nil)
        try nueva.insert(db)
    }
}

// MARK: - Las plantillas

/// **Las `{{variables}}` de una plantilla, sustituidas.** Reflejo de
/// `aplicarVariables` y `contextoDe` de `services/cartas/plantillas.ts` del web:
/// mismas quince claves y misma expresión regular.
///
/// **Donde ya NO es reflejo del web es en la regla de las que no tienen
/// valor**, y es a propósito: allá la variable se queda a la vista para avisar
/// de que falta algo; aquí se sustituye por nada —lo decidió Iván el 21-sep— y
/// el aviso lo da la pantalla con `faltantes`. Las dos mitades de esa decisión
/// viven juntas aquí para que no se separe una de la otra.
///
/// **Esto no existía.** El cuerpo de una plantilla de la iglesia llega del web
/// con sus variables dentro, `cuerpoLlano` las conserva a propósito —el editor
/// del iPhone es de texto llano— y el comentario que lo explica decía que "las
/// sustituye quien imprime". No las sustituía nadie: ni la vista previa ni el
/// PDF. Al llenar "Nombre del miembro" con "Jose", la carta seguía diciendo
/// "We certify that {{miembro_nombre}} is an active member of
/// {{iglesia_nombre}}". Lo vio Iván en su iPhone, con una carta de verdad.
enum VariablesCarta {

    /// Las quince del web, en su orden, y `salario`, que es de la carta del
    /// sueldo del pastor y el web no tiene. Están escritas aquí para que se
    /// vea qué se puede poner en una plantilla; el `switch` de abajo es quien
    /// las llena.
    static let claves = [
        "iglesia_nombre", "iglesia_direccion", "iglesia_telefono", "iglesia_correo",
        "ciudad", "fecha_actual", "miembro_nombre", "fecha_membresia",
        "estado_membresia", "iglesia_destino", "iglesia_procedencia",
        "pastor_nombre", "secretaria_nombre", "numero_documento", "fecha_emision",
        "salario",
    ]

    /// **Las tres que esta app no sabe llenar**, ni aquí ni en el teléfono:
    /// `CartaEnEdicion.contextoVariables` no las pone. `numero_documento` lo
    /// asigna el servidor al subir —es el folio bueno—, y las otras dos son
    /// datos de la ficha que la carta no pregunta.
    ///
    /// Se separan de las demás en el aviso porque no se arreglan igual: una
    /// `fecha_membresia` vacía se rellena en la hoja, y estas tres no tienen
    /// campo donde rellenarse. O se quitan del cuerpo, o se escribe el dato a
    /// mano.
    static let sinOrigen: Set<String> = [
        "numero_documento", "estado_membresia", "iglesia_procedencia",
    ]

    /// La misma expresión que el web: admite espacios dentro de las llaves.
    /// **Una sola para las dos funciones**: si `aplicar` y `faltantes` no leen
    /// exactamente las mismas llaves, el aviso deja de corresponderse con lo
    /// que de verdad se va a borrar del texto.
    private static let expresion =
        try? NSRegularExpression(pattern: "\\{\\{\\s*([a-z_]+)\\s*\\}\\}")

    /// **Sustituye `{{clave}}` por su valor, y por NADA cuando no lo tiene.**
    ///
    /// Antes dejaba intacta la que no tuviera valor, copiando al web. El precio
    /// se vio el 21-sep en una carta de traslado guardada desde el Mac: salía
    /// impresa *"…ha sido miembro desde {{fecha_membresia}} y solicita su
    /// traslado. La encomendamos a {{iglesia_destino}}…"*. Una carta con llaves
    /// dentro no se puede entregar, y el hueco al menos se lee como un hueco.
    ///
    /// **Es una diferencia deliberada con el web**, decidida por Iván: allá la
    /// variable sin valor se queda a la vista para avisar de que falta algo.
    /// Aquí no se imprime nunca, y el aviso de lo que falta tiene que darlo la
    /// pantalla antes de emitir — que es lo que queda pendiente.
    static func aplicar(_ texto: String, _ contexto: [String: String]) -> String {
        guard texto.contains("{{") else { return texto }
        guard let re = expresion else { return texto }
        var salida = texto
        let ns = texto as NSString
        // De atrás hacia delante, para que los rangos no se muevan al sustituir.
        for m in re.matches(in: texto, range: NSRange(location: 0, length: ns.length)).reversed() {
            let clave = ns.substring(with: m.range(at: 1))
            // Sin valor, cadena vacía: lo que no se puede llenar desaparece en
            // vez de imprimirse con llaves.
            let valor = contexto[clave] ?? ""
            let r = Range(m.range, in: salida)!
            salida.replaceSubrange(r, with: valor)
        }
        return salida
    }

    /// **Las variables que van a salir en blanco**, en el orden en que
    /// aparecen en el texto y sin repetir.
    ///
    /// Es la otra mitad de `aplicar`, y existe por lo que esa cambió: desde que
    /// una variable sin valor se sustituye por NADA, el hueco ya no se ve —"ha
    /// sido miembro desde  y solicita su traslado"— y el único que puede
    /// avisar es quien enseña la pantalla.
    ///
    /// **Y tiene que avisar ANTES de guardar.** Una carta se guarda ya
    /// resuelta, así que en cuanto se guarda no queda rastro de cuáles eran:
    /// `CartaEmitida` no tiene dónde apuntarlo y mirar su texto ya no
    /// distingue un hueco de una frase que se escribió así.
    ///
    /// Una clave que el contexto no trae y una que trae vacía cuentan igual,
    /// porque las dos imprimen nada; `sinOrigen` dice cuáles de ellas no
    /// tienen campo donde rellenarse.
    static func faltantes(en textos: [String], contexto: [String: String]) -> [String] {
        guard let re = expresion else { return [] }
        var vistas: Set<String> = []
        var salida: [String] = []
        for texto in textos where texto.contains("{{") {
            let ns = texto as NSString
            for m in re.matches(in: texto, range: NSRange(location: 0, length: ns.length)) {
                let clave = ns.substring(with: m.range(at: 1))
                let valor = contexto[clave] ?? ""
                guard valor.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
                if vistas.insert(clave).inserted { salida.append(clave) }
            }
        }
        return salida
    }

    /// **Cada variable por su nombre en palabras.** El aviso dice "la fecha de
    /// membresía" y no `{{fecha_membresia}}`: quien redacta una carta no tiene
    /// por qué leer llaves. El caso por omisión las enseña crudas antes que
    /// callarse una que no esté en la lista.
    static func rotulo(_ clave: String) -> String {
        switch clave {
        case "iglesia_nombre":      return L.t("el nombre de la iglesia", "the church name")
        case "iglesia_direccion":   return L.t("la dirección de la iglesia", "the church address")
        case "iglesia_telefono":    return L.t("el teléfono de la iglesia", "the church phone")
        case "iglesia_correo":      return L.t("el correo de la iglesia", "the church email")
        case "ciudad":              return L.t("la ciudad", "the city")
        case "fecha_actual":        return L.t("la fecha de hoy", "today's date")
        case "miembro_nombre":      return L.t("el nombre del miembro", "the member's name")
        case "fecha_membresia":     return L.t("la fecha de membresía", "the membership date")
        case "estado_membresia":    return L.t("el estado de membresía", "the membership status")
        case "iglesia_destino":     return L.t("la iglesia de destino", "the receiving church")
        case "iglesia_procedencia": return L.t("la iglesia de procedencia", "the sending church")
        case "pastor_nombre":       return L.t("el nombre del pastor", "the pastor's name")
        case "secretaria_nombre":   return L.t("el nombre del secretario", "the secretary's name")
        case "numero_documento":    return L.t("el número de documento", "the document number")
        case "fecha_emision":       return L.t("la fecha de emisión", "the issue date")
        case "salario":             return L.t("el salario", "the salary")
        default:                    return "{{\(clave)}}"
        }
    }

    /// Las de `faltantes` ya escritas en una frase: "la ciudad y el nombre del
    /// pastor". La coma final es "y"/"and" porque el aviso se lee, no se
    /// enumera.
    static func frase(_ claves: [String]) -> String {
        let nombres = claves.map(rotulo)
        guard nombres.count > 1 else { return nombres.first ?? "" }
        return nombres.dropLast().joined(separator: ", ")
            + L.t(" y ", " and ") + nombres[nombres.count - 1]
    }
}

/// Una plantilla de carta, como la guarda el web.
struct Plantilla: Identifiable, Hashable {
    let id: String
    let nombre: String
    let tipo: TipoPlantilla
    var asunto: String = ""
    var saludo: String = ""
    /// **En HTML y con variables `{{miembro_nombre}}`**, tal como llega. No se
    /// interpreta al guardar: el web lo escribe así y lo imprime así.
    var cuerpoHtml: String = ""
    var despedida: String = ""
    var predeterminada: Bool = false

    /// El cuerpo en texto llano, que es lo que el editor del iPhone sabe
    /// enseñar. **Se pierde el formato a propósito**: meter HTML crudo en un
    /// `TextField` sería peor que quitarlo, y un editor de texto con formato
    /// es otra pantalla. Las variables se dejan como están —quien redacta las
    /// reconoce— y las sustituye quien imprime.
    var cuerpoLlano: String {
        var t = cuerpoHtml
        for (etiqueta, corte) in [("</p>", "\n\n"), ("<br>", "\n"), ("<br/>", "\n"),
                                  ("<br />", "\n"), ("</div>", "\n")] {
            t = t.replacingOccurrences(of: etiqueta, with: corte)
        }
        t = t.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

extension Plantilla {
    /// **Los nombres de fábrica, en los dos idiomas**: los que siembran el web
    /// (`cartas.tipoDoc.*` de `src/i18n`) y el servidor
    /// (`sembrar_plantillas`), más el de la carta del salario.
    static let nombresDeFabrica: [TipoPlantilla: (es: String, en: String)] = [
        .traslado:            ("Carta de traslado", "Transfer letter"),
        .recomendacion:       ("Carta de recomendación", "Recommendation letter"),
        .certificacion:       ("Certificación de membresía", "Membership certification"),
        .certificadoMiembro:  ("Constancia de miembro activo", "Active member certificate"),
        .buenaConducta:       ("Carta de buena conducta", "Good conduct letter"),
        .presentacion:        ("Carta de presentación", "Introduction letter"),
        .invitacion:          ("Invitación", "Invitation"),
        .agradecimiento:      ("Agradecimiento", "Thank-you letter"),
        .nombramiento:        ("Nombramiento ministerial", "Ministerial appointment"),
        .certificadoServicio: ("Constancia de servicio", "Certificate of service"),
        .personalizada:       ("Personalizada", "Custom"),
        .salarioPastoral:     ("Constancia de salario pastoral", "Pastor salary letter"),
    ]

    /// En qué idioma está el nombre, si sigue siendo el de fábrica: "es",
    /// "en", o `nil` si la iglesia le puso uno suyo.
    var idiomaDeFabrica: String? {
        guard let par = Self.nombresDeFabrica[tipo] else { return nil }
        if nombre == par.es { return "es" }
        if nombre == par.en { return "en" }
        return nil
    }

    /// **El título que se enseña, en el idioma de la app.** El nombre de una
    /// plantilla es un dato de la iglesia y llega en el idioma en que se
    /// sembró: con la app en inglés, «Mi Iglesia» salía con «Carta de
    /// traslado» junto a «Pastor salary letter» y a subtítulos en inglés. Lo
    /// vio Iván el 30-sep. Si el nombre sigue siendo el de fábrica, se traduce;
    /// si la iglesia le puso uno suyo, ese manda. El TEXTO de la carta no
    /// cambia: es lo que se imprime.
    var titulo: String {
        if idiomaDeFabrica != nil, let par = Self.nombresDeFabrica[tipo] {
            return L.t(par.es, par.en)
        }
        return nombre.isEmpty ? tipo.titulo : nombre
    }

    /// **La carta del salario la trae la app**, no el servidor. Es de texto
    /// fijo —solo cambian el pastor, el salario, la iglesia y el tesorero— y
    /// el web no la conoce, así que sembrarla en `plantillas` no daría nada
    /// que la app no tenga ya, y obligaría a esperar a que todos los aparatos
    /// actualicen antes de aplicar la migración. Se añade a la lista de cada
    /// iglesia que no tenga una suya (`PlantillasConRespaldo`).
    static var salarioPastoral: Plantilla {
        Plantilla(id: "app-salarioPastoral", nombre: TipoPlantilla.salarioPastoral.titulo,
                  tipo: .salarioPastoral,
                  asunto: TextoSalarioPastoral.asunto, saludo: TextoSalarioPastoral.saludo,
                  cuerpoHtml: TextoSalarioPastoral.cuerpo,
                  despedida: TextoSalarioPastoral.despedida)
    }
}

/// **Las plantillas y de dónde salieron.**
///
/// Lo segundo no es un detalle de implementación: una plantilla de respaldo
/// trae el nombre de su tipo y NADA más —sin asunto, sin saludo, sin cuerpo y
/// sin despedida—, así que redactar con ella da una carta en blanco. Quien la
/// elige tiene derecho a saber que no es la que la iglesia escribió en el web.
struct CatalogoPlantillas {
    var lista: [Plantilla] = []
    /// Por qué son los tipos del `enum`, o `nil` si son las de la iglesia.
    var motivo: MotivoDelRespaldo?

    var deRespaldo: Bool { motivo != nil }

    /// **Vacío y vacío no son lo mismo, y la frase que se enseña cambia.**
    ///
    /// Cuando el aviso nació decía siempre "no han bajado todavía", y el
    /// primer teléfono en el que se vio no era ese caso: la sesión era la de
    /// "Revisión App Store", cuya iglesia de demo no siembra plantillas
    /// —`docs/demo-revision.sql` crea ocho tablas y esa no está—. Decirle a
    /// quien espera una sincronización que espere más es mandarlo a mirar la
    /// red cuando el problema es la cuenta.
    ///
    /// Se distinguen con el cursor de `syncEstado`, que ya estaba escrito: las
    /// bajadas no lo mueven cuando el servidor no devuelve ni una fila
    /// (`guard !filas.isEmpty`), así que **sin cursor = no ha bajado nunca** y
    /// **con cursor y cero filas = allá no hay ninguna**.
    enum MotivoDelRespaldo {
        /// La tabla no se ha traído nunca: primera sincronización, o se cayó.
        case noHanBajado
        /// Se trajo y el servidor no tenía ninguna para esta iglesia.
        case laIglesiaNoTiene
    }
}

protocol PlantillasRepository {
    func catalogo() async -> CatalogoPlantillas

    /// Si la sincronización ha traído esta tabla alguna vez. Ver
    /// `CatalogoPlantillas.MotivoDelRespaldo`.
    func yaSeIntentoBajarlas() async -> Bool
}

extension PlantillasRepository {
    /// Una maqueta no tiene base detrás ni cursor que mirar. Contesta que no
    /// se han intentado, que es lo cierto de ella.
    func yaSeIntentoBajarlas() async -> Bool { false }
}

/// **La maqueta, con las mismas plantillas que recibe una iglesia de verdad**:
/// las once que siembra el servidor (`sembrar_plantillas`, migración
/// `20260930`), con sus textos, en el idioma de la app, y la del salario.
///
/// Antes las derivaba del `enum`: diecisiete tipos con el nombre y nada más,
/// así que el revisor de Apple —que entra en la maqueta— veía «Sin asunto» en
/// todas y «Nueva carta» abría con el cuerpo en blanco (QA de la Mac, 3-oct).
/// Los textos se copiaron de la migración con un guion, no a mano: si el
/// servidor los cambia, cambiarlos también aquí.
///
/// **No se marcan de respaldo aquí.** En modo revisión son las únicas que hay
/// y son las que toca enseñar; lo de respaldo lo decide quien cae en ellas
/// teniendo una base detrás, que es `PlantillasConRespaldo`.
struct MockPlantillasRepository: PlantillasRepository {
    func catalogo() async -> CatalogoPlantillas {
        let deFabrica = Self.semilla.map { tipo, asuntoEs, asuntoEn, cuerpoEs, cuerpoEn in
            Plantilla(id: "maqueta-\(tipo.rawValue)",
                      nombre: Plantilla.nombresDeFabrica[tipo].map { L.t($0.es, $0.en) } ?? tipo.titulo,
                      tipo: tipo,
                      asunto: L.t(asuntoEs, asuntoEn),
                      saludo: L.t("A quien corresponda:", "To whom it may concern:"),
                      cuerpoHtml: L.t(cuerpoEs, cuerpoEn),
                      despedida: L.t("Atentamente, en el amor de Cristo,", "Sincerely, in the love of Christ,"),
                      predeterminada: true)
        }
        return CatalogoPlantillas(lista: deFabrica + [.salarioPastoral])
    }

    /// (tipo, asunto es, asunto en, cuerpo es, cuerpo en), en el orden de la
    /// migración.
    private static let semilla: [(TipoPlantilla, String, String, String, String)] = [
        (.traslado,
         "Carta de traslado — {{miembro_nombre}}", "Transfer letter — {{miembro_nombre}}",
         "<p>Por medio de la presente hacemos constar que <b>{{miembro_nombre}}</b> es miembro de <b>{{iglesia_nombre}}</b> desde el {{fecha_membresia}} y ha solicitado su traslado.</p><p>Lo(a) encomendamos a la comunión de <b>{{iglesia_destino}}</b>, agradeciendo el recibimiento que le brinden.</p>",
         "<p>We hereby certify that <b>{{miembro_nombre}}</b> has been a member of <b>{{iglesia_nombre}}</b> since {{fecha_membresia}} and has requested their transfer.</p><p>We commend them to the fellowship of <b>{{iglesia_destino}}</b>, and we thank you for the welcome you extend to them.</p>"),
        (.recomendacion,
         "Carta de recomendación — {{miembro_nombre}}", "Recommendation letter — {{miembro_nombre}}",
         "<p>Hacemos constar que <b>{{miembro_nombre}}</b> es miembro de <b>{{iglesia_nombre}}</b> desde el {{fecha_membresia}}, donde ha demostrado fidelidad, buen testimonio y disposición para servir.</p><p>Lo(a) recomendamos sin reserva alguna.</p>",
         "<p>We certify that <b>{{miembro_nombre}}</b> has been a member of <b>{{iglesia_nombre}}</b> since {{fecha_membresia}}, showing faithfulness, a good testimony, and a willingness to serve.</p><p>We recommend them without reservation.</p>"),
        (.certificacion,
         "Certificación de membresía — {{miembro_nombre}}", "Membership certification — {{miembro_nombre}}",
         "<p>Certificamos que <b>{{miembro_nombre}}</b> es miembro de <b>{{iglesia_nombre}}</b> desde el {{fecha_membresia}}, con estado actual: {{estado_membresia}}.</p><p>Se extiende la presente a solicitud del interesado, en {{ciudad}}, el {{fecha_emision}}.</p>",
         "<p>We certify that <b>{{miembro_nombre}}</b> has been a member of <b>{{iglesia_nombre}}</b> since {{fecha_membresia}}, with current status: {{estado_membresia}}.</p><p>Issued at the interested party's request, in {{ciudad}}, on {{fecha_emision}}.</p>"),
        (.certificadoMiembro,
         "Constancia de miembro activo — {{miembro_nombre}}", "Active member certificate — {{miembro_nombre}}",
         "<p>Hacemos constar que <b>{{miembro_nombre}}</b> es miembro <b>activo</b> de <b>{{iglesia_nombre}}</b> y participa regularmente de nuestros servicios y actividades.</p>",
         "<p>We certify that <b>{{miembro_nombre}}</b> is an <b>active</b> member of <b>{{iglesia_nombre}}</b> and regularly participates in our services and activities.</p>"),
        (.buenaConducta,
         "Carta de buena conducta — {{miembro_nombre}}", "Good conduct letter — {{miembro_nombre}}",
         "<p>Hacemos constar que <b>{{miembro_nombre}}</b>, miembro de <b>{{iglesia_nombre}}</b>, ha mantenido una conducta íntegra y un buen testimonio dentro y fuera de nuestra congregación.</p>",
         "<p>We certify that <b>{{miembro_nombre}}</b>, a member of <b>{{iglesia_nombre}}</b>, has maintained an upright conduct and a good testimony inside and outside our congregation.</p>"),
        (.presentacion,
         "Carta de presentación — {{miembro_nombre}}", "Introduction letter — {{miembro_nombre}}",
         "<p>Presentamos a <b>{{miembro_nombre}}</b>, miembro de <b>{{iglesia_nombre}}</b>, y agradecemos la atención y las facilidades que puedan brindarle.</p>",
         "<p>We introduce <b>{{miembro_nombre}}</b>, a member of <b>{{iglesia_nombre}}</b>, and we appreciate any attention and assistance you can extend to them.</p>"),
        (.invitacion,
         "Invitación", "Invitation",
         "<p>En nombre de <b>{{iglesia_nombre}}</b> nos complace extenderle una cordial invitación a nuestra actividad, que se celebrará próximamente en {{ciudad}}.</p><p>Su presencia será de gran bendición para nosotros.</p>",
         "<p>On behalf of <b>{{iglesia_nombre}}</b>, we are pleased to extend a cordial invitation to our upcoming event in {{ciudad}}.</p><p>Your presence will be a great blessing to us.</p>"),
        (.agradecimiento,
         "Agradecimiento", "Thank-you letter",
         "<p>En nombre de <b>{{iglesia_nombre}}</b> queremos expresarle nuestro más sincero agradecimiento por su apoyo y colaboración.</p><p>Que el Señor le recompense abundantemente.</p>",
         "<p>On behalf of <b>{{iglesia_nombre}}</b>, we wish to express our most sincere gratitude for your support and collaboration.</p><p>May the Lord reward you abundantly.</p>"),
        (.nombramiento,
         "Nombramiento ministerial — {{miembro_nombre}}", "Ministerial appointment — {{miembro_nombre}}",
         "<p>Hacemos constar que <b>{{miembro_nombre}}</b> ha sido nombrado(a) para servir en <b>{{iglesia_nombre}}</b>, con vigencia a partir del {{fecha_emision}}.</p><p>Pedimos a Dios que respalde su labor.</p>",
         "<p>We certify that <b>{{miembro_nombre}}</b> has been appointed to serve at <b>{{iglesia_nombre}}</b>, effective {{fecha_emision}}.</p><p>We pray that God blesses their labor.</p>"),
        (.certificadoServicio,
         "Constancia de servicio — {{miembro_nombre}}", "Certificate of service — {{miembro_nombre}}",
         "<p>Hacemos constar que <b>{{miembro_nombre}}</b> ha servido fielmente en <b>{{iglesia_nombre}}</b>, cumpliendo sus responsabilidades con dedicación y excelencia.</p>",
         "<p>We certify that <b>{{miembro_nombre}}</b> has served faithfully at <b>{{iglesia_nombre}}</b>, fulfilling their responsibilities with dedication and excellence.</p>"),
        (.personalizada,
         "", "",
         "<p>Escribe aquí el contenido. Puedes insertar variables como {{miembro_nombre}}, {{iglesia_nombre}} o {{fecha_actual}} desde el menú de arriba.</p>",
         "<p>Write the content here. You can insert variables such as {{miembro_nombre}}, {{iglesia_nombre}}, or {{fecha_actual}} from the menu above.</p>"),
    ]
}

/// **Las de la iglesia.** Solo bajan: el iPhone todavía no crea ni edita
/// plantillas, así que no hay `subirPlantilla` —escribir código de subida para
/// algo que nadie puede cambiar es código que nunca se ejecuta y que nadie
/// prueba—. Se editan en el web y llegan aquí.
struct OfflinePlantillasRepository: PlantillasRepository {

    private var cola: DatabaseQueue { BaseLocal.compartida.cola }

    /// Hay cursor de `plantilla` en cuanto una bajada trajo al menos una fila.
    func yaSeIntentoBajarlas() async -> Bool {
        let cursor = try? await cola.read { db in
            try String.fetchOne(db, sql: "select cursor from syncEstado where entidad = 'plantilla'")
        }
        return (cursor ?? nil) != nil
    }

    func catalogo() async -> CatalogoPlantillas {
        CatalogoPlantillas(lista: (try? await cola.read { db in
            try PlantillaFila
                .filter(Column("borrado") == false && Column("activa") == true)
                .order(Column("nombre").asc)
                .fetchAll(db)
                .map {
                    Plantilla(id: $0.id, nombre: $0.nombre,
                              tipo: TipoPlantilla(clave: $0.tipo),
                              asunto: $0.asunto, saludo: $0.saludo,
                              cuerpoHtml: $0.cuerpoHtml, despedida: $0.despedida,
                              predeterminada: $0.predeterminada)
                }
        }) ?? [])
    }
}

/// **La base, y la maqueta si la base no tiene ninguna.**
///
/// Este respaldo estaba escrito en el comentario de `repositorioPlantillas()`
/// desde el día que las plantillas dejaron de salir del `enum` y **nunca se
/// programó**: la función solo miraba si había sesión. Con sesión y la tabla
/// `plantilla` vacía —porque la sincronización se cayó antes de llegar a
/// ella—, Cartas se abría con el carrusel en blanco y "0 templates", que se
/// lee como "la iglesia borró sus plantillas" y no como "no han bajado".
///
/// Lo vio Iván en su iPhone. El respaldo tapa el síntoma: la causa era la
/// vuelta de sincronización, y está en `MotorSincronizacion.PasoFallido`.
struct PlantillasConRespaldo: PlantillasRepository {
    let base: PlantillasRepository

    func catalogo() async -> CatalogoPlantillas {
        var deLaIglesia = await base.catalogo()
        guard deLaIglesia.lista.isEmpty else {
            // **Una por tipo en una iglesia con los dos idiomas** (la
            // Pentecostal): si hay versión de fábrica en el idioma de la app,
            // la del otro idioma no se enseña. Con el título ya traducido
            // (`titulo`) las dos saldrían iguales, una encima de la otra.
            let idioma = L.t("es", "en")
            let todas = deLaIglesia.lista
            deLaIglesia.lista = todas.filter { p in
                guard let suyo = p.idiomaDeFabrica, suyo != idioma else { return true }
                return !todas.contains { $0.tipo == p.tipo && $0.idiomaDeFabrica == idioma }
            }
            // La del salario, si la iglesia no tiene una propia: ver
            // `Plantilla.salarioPastoral`.
            if !deLaIglesia.lista.contains(where: { $0.tipo == .salarioPastoral }) {
                deLaIglesia.lista.append(.salarioPastoral)
            }
            return deLaIglesia
        }
        let seIntento = await base.yaSeIntentoBajarlas()
        return CatalogoPlantillas(
            lista: await MockPlantillasRepository().catalogo().lista,
            motivo: seIntento ? .laIglesiaNoTiene : .noHanBajado)
    }

    /// Lo contesta la base, que es la que tiene el cursor.
    func yaSeIntentoBajarlas() async -> Bool { await base.yaSeIntentoBajarlas() }
}

/// Maqueta sin sesión, base con ella —y la maqueta de respaldo si la base
/// todavía no las ha bajado: una pantalla de cartas sin ninguna plantilla no es
/// utilizable, y la primera sincronización puede tardar.
func repositorioPlantillas() -> PlantillasRepository {
    ModoRevision.sinLogin
        ? MockPlantillasRepository()
        : PlantillasConRespaldo(base: OfflinePlantillasRepository())
}

/// Maqueta sin sesión, base con ella.
func repositorioCartas() -> CartasRepository {
    ModoRevision.sinLogin ? MockCartasRepository() : OfflineCartasRepository()
}
