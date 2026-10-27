import Foundation

/// **Las categorías y los métodos de pago, en un solo sitio.**
///
/// Antes cada hoja llevaba su propia lista y no coincidían: el alta ofrecía
/// "Ofrenda" donde la edición ofrecía "Ofrenda general" y "Ofrenda misionera",
/// y "Utilidades" donde la otra decía "Servicios". El mismo campo, dos
/// vocabularios según por dónde se entrara.
///
/// Peor: las del alta eran literales españoles sin `L.t`, mientras los
/// movimientos guardan el valor ya resuelto por `L.t`. Con el sistema en
/// inglés, abrir a editar un movimiento cuya categoría es "Tithe" daba un
/// `Picker` cuyas opciones eran "Diezmo", "Ofrenda"… — ninguna coincidía con la
/// selección, así que salía sin nada marcado.
///
/// En la app real esto lo alimentará Ajustes → Categorías, que es donde la
/// iglesia las crea; de momento es el catálogo del prototipo.
/// **La identidad de una categoría, independiente del idioma.**
///
/// `Movimiento.categoria` guarda la etiqueta ya resuelta por `L.t`: "Diezmo"
/// con el sistema en español, "Tithe" en inglés. Todo lo que decidía algo
/// mirando ese texto —el color y el ícono de la fila— comparaba contra
/// literales españoles (`contains("diezmo")`), así que en inglés no acertaba
/// NINGUNA rama y las nueve filas de Ingresos salían con el mismo círculo gris.
/// Es el mismo fallo que `Catalogos` ya documenta para el `Picker`, una capa
/// más abajo.
///
/// La clave rompe el vínculo: el catálogo dice qué clave es cada etiqueta, y
/// el color y el ícono se eligen por clave. La etiqueta vuelve a ser lo que
/// debe ser, texto para leer.
enum CategoriaClave: String, CaseIterable {
    // Ingreso
    case diezmo, ofrenda, misiones, eventos, donativo
    // Gasto
    case compensacion, pastores, musicos, suministros, mobiliario, limpieza
    case utilidades, mantenimiento, alimentos, tecnologia, ayudas, ayudaSocial
    case transporte, publicidad, renta, seguros, varios
    // Ambos
    case otro
}

enum Catalogos {
    /// Una entrada del catálogo: la clave manda, la etiqueta solo se lee.
    struct Categoria {
        let clave: CategoriaClave
        /// Las dos etiquetas, siempre las dos. Se guardan juntas para poder
        /// reconocer un movimiento capturado en el otro idioma.
        let es: String
        let en: String
        var etiqueta: String { L.t(es, en) }
    }

    static let catalogoIngreso: [Categoria] = [
        Categoria(clave: .diezmo,   es: "Diezmo",   en: "Tithe"),
        Categoria(clave: .ofrenda,  es: "Ofrenda",  en: "Offering"),
        Categoria(clave: .misiones, es: "Misiones", en: "Missions"),
        Categoria(clave: .eventos,  es: "Eventos",  en: "Events"),
        Categoria(clave: .donativo, es: "Donativo", en: "Donation"),
        Categoria(clave: .otro,     es: "Otro",     en: "Other"),
    ]

    static let catalogoGasto: [Categoria] = [
        Categoria(clave: .compensacion,  es: "Compensación",  en: "Compensation"),
        Categoria(clave: .pastores,      es: "Pastores",      en: "Pastors"),
        Categoria(clave: .musicos,       es: "Músicos",       en: "Musicians"),
        Categoria(clave: .suministros,   es: "Suministros",   en: "Supplies"),
        Categoria(clave: .mobiliario,    es: "Mobiliario",    en: "Furniture"),
        Categoria(clave: .limpieza,      es: "Limpieza",      en: "Cleaning"),
        Categoria(clave: .utilidades,    es: "Utilidades",    en: "Utilities"),
        Categoria(clave: .mantenimiento, es: "Mantenimiento", en: "Maintenance"),
        Categoria(clave: .alimentos,     es: "Alimentos",     en: "Food"),
        Categoria(clave: .tecnologia,    es: "Tecnología",    en: "Technology"),
        Categoria(clave: .misiones,      es: "Misiones",      en: "Missions"),
        Categoria(clave: .ayudas,        es: "Ayudas",        en: "Assistance"),
        Categoria(clave: .ayudaSocial,   es: "Ayuda social",  en: "Social aid"),
        Categoria(clave: .transporte,    es: "Transporte",    en: "Transport"),
        Categoria(clave: .publicidad,    es: "Publicidad",    en: "Advertising"),
        Categoria(clave: .renta,         es: "Renta",         en: "Rent"),
        Categoria(clave: .seguros,       es: "Seguros",       en: "Insurance"),
        Categoria(clave: .varios,        es: "Varios",        en: "Misc"),
        Categoria(clave: .otro,          es: "Otro",          en: "Other"),
    ]

    static func catalogo(_ tipo: TipoMovimiento) -> [Categoria] {
        tipo == .ingreso ? catalogoIngreso : catalogoGasto
    }

    static var categoriasIngreso: [String] { catalogoIngreso.map(\.etiqueta) }
    static var categoriasGasto: [String] { catalogoGasto.map(\.etiqueta) }

    /// **Las categorías personalizadas de la iglesia**, puestas aquí por
    /// `CategoriasViewModel` al cargar y al cambiar.
    ///
    /// Vive en el catálogo y no en cada pantalla porque el comentario de arriba
    /// llevaba tiempo prometiéndolo: «en la app real esto lo alimentará Ajustes
    /// → Categorías». Mientras no estuvo, crear una categoría en Ajustes no
    /// servía para nada — ni siquiera se guardaba— y los formularios seguían
    /// ofreciendo solo la lista de fábrica.
    static var personalizadas: [CategoriaCustom] = []

    /// El catálogo de fábrica **más** lo que haya creado la iglesia. Es lo que
    /// ven los `Picker` de alta y edición, y por tanto lo único que puede
    /// quedar guardado en `Movimiento.categoria`.
    static func categorias(_ tipo: TipoMovimiento) -> [String] {
        catalogo(tipo).map(\.etiqueta)
            + personalizadas.filter { $0.tipo == tipo }.map(\.nombre)
    }

    /// **Lo que se GUARDA: la clave, no la etiqueta.** Las de la iglesia van
    /// por su nombre, porque no tienen clave.
    ///
    /// Misma pauta que los catálogos del padrón —ministerios, cargos, estado
    /// civil—, que guardan claves y traducen al pintar porque así las escribió
    /// el web. Las categorías eran la excepción y por eso el mismo diezmo
    /// acababa en `diezmo`, `Diezmo` y `Tithe` según el idioma que tuviera la
    /// app al capturarlo.
    static func clavesDeCategoria(_ tipo: TipoMovimiento) -> [String] {
        catalogo(tipo).map(\.clave.rawValue)
            + personalizadas.filter { $0.tipo == tipo }.map(\.nombre)
    }

    /// Lo que hay que guardar para una categoría venga como venga: su clave si
    /// la reconoce, y el texto tal cual si es de la iglesia. Es lo que convierte
    /// un `Tithe` heredado en `diezmo` la primera vez que alguien abre esa
    /// ficha, sin migración ni aviso.
    static func categoriaGuardable(_ guardado: String) -> String {
        clave(deEtiqueta: guardado)?.rawValue ?? guardado
    }

    /// Las de fábrica a secas, sin las de la iglesia. Ajustes las separa
    /// porque las integradas no se pueden borrar y las otras sí.
    static func categoriasDeFabrica(_ tipo: TipoMovimiento) -> [String] {
        catalogo(tipo).map(\.etiqueta)
    }

    // MARK: - De etiqueta a clave

    /// Raíces que reconocen una categoría **escrita a mano** o heredada de
    /// otra versión del catálogo: la semilla trae "Ofrenda misionera" y
    /// "Ofrenda de gratitud", y una iglesia puede haber capturado "Servicios"
    /// cuando el catálogo llamaba así a Utilidades. El orden importa: lo más
    /// específico primero, o "Ayuda social" se resolvería como "Ayudas".
    private static let raices: [(CategoriaClave, [String])] = [
        (.ayudaSocial,   ["ayuda social", "social aid"]),
        (.diezmo,        ["diezmo", "tithe"]),
        (.ofrenda,       ["ofrenda", "offering"]),
        (.misiones,      ["mision", "mission"]),
        (.eventos,       ["evento", "event"]),
        (.donativo,      ["donativ", "donaci", "donation"]),
        (.compensacion,  ["compensa", "compensation"]),
        (.pastores,      ["pastor"]),
        (.musicos,       ["music"]),
        (.suministros,   ["suministro", "material", "suppl"]),
        (.mobiliario,    ["mobiliario", "furniture"]),
        (.limpieza,      ["limpieza", "cleaning"]),
        (.utilidades,    ["utilidad", "utilit", "servicio", "service"]),
        (.mantenimiento, ["manten", "maintenance"]),
        (.alimentos,     ["aliment", "food"]),
        (.tecnologia,    ["tecnolog", "technolog"]),
        (.ayudas,        ["ayuda", "assistance"]),
        (.transporte,    ["transport"]),
        (.publicidad,    ["publicidad", "advertis"]),
        (.renta,         ["renta", "rent"]),
        (.seguros,       ["seguro", "insurance"]),
        (.varios,        ["varios", "misc"]),
    ]

    /// Todas las etiquetas del catálogo, en los dos idiomas, con su clave —y
    /// **la clave misma**, que es lo que se guarda desde el 13-sep-2026.
    ///
    /// Las claves se resolvían antes por CASUALIDAD: casi todas se escriben
    /// igual que su etiqueta española, así que `"diezmo"` encontraba
    /// `.diezmo` por la puerta de las etiquetas. `ayudaSocial` no, porque va en
    /// camello —normalizada es `"ayudasocial"` y la etiqueta es
    /// `"ayuda social"`, con espacio— y ninguna raíz la alcanza. Ponerlas
    /// todas a mano convierte la casualidad en contrato.
    private static let porEtiqueta: [String: CategoriaClave] = {
        var tabla: [String: CategoriaClave] = [:]
        for c in catalogoIngreso + catalogoGasto {
            tabla[normalizar(c.es)] = c.clave
            tabla[normalizar(c.en)] = c.clave
        }
        for clave in CategoriaClave.allCases {
            tabla[normalizar(clave.rawValue)] = clave
        }
        return tabla
    }()

    /// **La etiqueta que se enseña, venga guardada como venga.**
    ///
    /// Desde el 13-sep lo que se guarda es la CLAVE (`diezmo`), no la etiqueta
    /// traducida (`Diezmo`/`Tithe`): lo escrito no puede depender del idioma que
    /// tuviera la app, o el mismo concepto acaba en tres cubos distintos y el
    /// reparto por categoría del estado financiero lo enseña partido. Ver
    /// `docs/ACUERDO-CON-EL-WEB.md` §2.
    ///
    /// Esto traduce lo guardado a la lengua de ahora. **Lo que no reconoce lo
    /// devuelve tal cual**, que es lo correcto para una categoría que la
    /// iglesia se inventó: esas se llaman como su dueño las llamó.
    static func etiquetaDeCategoria(_ guardado: String) -> String {
        guard let clave = clave(deEtiqueta: guardado) else { return guardado }
        return etiqueta(de: clave)
    }

    /// Sin acentos, sin mayúsculas y sin espacios de sobra: "Tecnología" y
    /// "tecnologia" son la misma categoría. Público porque contar movimientos
    /// por categoría necesita comparar con la misma vara.
    static func normalizar(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            .trimmingCharacters(in: .whitespaces)
    }

    /// La etiqueta canónica de una clave, en el idioma de la app. Es con la
    /// que se rotula un grupo de categorías (la dona de Inicio), para no tener
    /// que elegir una de las variantes que la iglesia haya escrito.
    static func etiqueta(de clave: CategoriaClave) -> String {
        (catalogoIngreso + catalogoGasto).first { $0.clave == clave }?.etiqueta
            ?? clave.rawValue
    }

    /// La clave de una etiqueta guardada, venga del idioma que venga. `nil`
    /// para una categoría que la iglesia se inventó y que no se parece a
    /// ninguna del catálogo: esas son las que salen en gris, y ahora **solo**
    /// esas.
    static func clave(deEtiqueta etiqueta: String) -> CategoriaClave? {
        let n = normalizar(etiqueta)
        guard !n.isEmpty else { return nil }
        if let exacta = porEtiqueta[n] { return exacta }
        return raices.first { _, formas in formas.contains { n.contains($0) } }?.0
    }

    /// **Las monedas que la iglesia puede elegir en Ajustes.**
    ///
    /// El dólar va primero porque es el que usa la iglesia; el peso y el euro
    /// quedan para cuando haga falta. Antes "MXN" estaba escrito a mano en
    /// siete sitios —el campo de importe, dos pies de lista, el texto que se
    /// comparte de Reportes, el detalle de Por revisar, el motor y la base—
    /// mientras el `Picker` de Ajustes del teléfono guardaba "USD $" como si
    /// fuera un código y el de iPad no guardaba nada: era una fila muerta que
    /// decía "MXN — Peso mexicano" pasara lo que pasara.
    struct Moneda: Identifiable, Hashable {
        let codigo: String
        let simbolo: String
        let es: String
        let en: String
        var id: String { codigo }
        var nombre: String { L.t(es, en) }
        /// "USD — Dólar estadounidense", para el selector.
        var etiqueta: String { "\(codigo) — \(nombre)" }
    }

    static let monedas: [Moneda] = [
        Moneda(codigo: "USD", simbolo: "$", es: "Dólar estadounidense", en: "US dollar"),
        Moneda(codigo: "MXN", simbolo: "$", es: "Peso mexicano",        en: "Mexican peso"),
        Moneda(codigo: "EUR", simbolo: "€", es: "Euro",                 en: "Euro"),
    ]

    static let monedaPorDefecto = monedas[0]

    /// La moneda de un código guardado. Tolera lo que dejó el `Picker` viejo
    /// ("USD $") quedándose con las tres primeras letras, y cae al dólar si no
    /// reconoce nada: una cifra sin moneda no se puede leer.
    static func moneda(_ codigo: String) -> Moneda {
        let clave = codigo.prefix(3).uppercased()
        return monedas.first { $0.codigo == clave } ?? monedaPorDefecto
    }

    /// Cargos y roles de las personas de la iglesia. Iban como literales
    /// españoles dentro de los `Picker` de Ajustes, así que con la app en
    /// inglés el cuerpo del PDF salía traducido y las firmas debajo decían
    /// "Pastor / Tesorero / Secretario". Lo que la iglesia ESCRIBE en esos
    /// campos es suyo y se respeta; lo que la app OFRECE es interfaz.
    enum Cargos {
        /// "Tesorero" y "Tesorera" son la misma palabra en inglés. Sin quitar
        /// el repetido, el `ForEach(id: \.self)` del Picker tendría dos
        /// opciones con la misma identidad, que SwiftUI no sabe distinguir.
        private static func sinRepetir(_ v: [String]) -> [String] {
            var vistos = Set<String>()
            return v.filter { vistos.insert($0).inserted }
        }

        static var tesoreria: [String] {
            sinRepetir([L.t("Tesorero", "Treasurer"),
                        L.t("Tesorera", "Treasurer"),
                        L.t("Administrador", "Administrator")])
        }
        static var pastoral: [String] {
            [L.t("Pastor", "Pastor"),
             L.t("Pastor principal", "Lead pastor"),
             L.t("Pastor asociado", "Associate pastor")]
        }
        static var roles: [String] {
            [L.t("Tesorero", "Treasurer"),
             L.t("Secretaria", "Secretary"),
             L.t("Pastor", "Pastor"),
             L.t("Administrador", "Administrator")]
        }

        enum Puesto { case pastor, tesorero, secretaria }

        /// **El cargo cuando la iglesia no ha escrito ninguno.** No es un
        /// valor guardado: es lo que se enseña y se imprime mientras la
        /// columna esté vacía, y se traduce con la app.
        ///
        /// Es la regla del app web, que la resuelve al imprimir
        /// (`church.secretaria_cargo ?? t("cartas.rolSecretaria")`) y deja la
        /// columna NULA. iOS hacía lo contrario: la omisión era un literal
        /// español dentro del modelo y otro dentro de la bajada, así que el
        /// primer aparato que guardara Ajustes escribía "Secretario" en la
        /// columna COMPARTIDA y le apagaba al web su traducción para siempre.
        /// De paso, la fila de Cargo enseñaba "Tesorero" con la app en inglés
        /// mientras su propio Picker ofrecía "Treasurer".
        static func omision(_ p: Puesto) -> String {
            switch p {
            case .pastor:     return L.t("Pastor", "Pastor")
            case .tesorero:   return L.t("Tesorero", "Treasurer")
            // "Secretaria" y no "Secretario": es lo que dice el web
            // (`cartas.rolSecretaria`) y lo que dice el rótulo del campo de
            // al lado, "Nombre de la secretaria".
            case .secretaria: return L.t("Secretaria", "Secretary")
            }
        }

        /// El cargo escrito si lo hay; si no, la omisión traducida.
        static func cargo(_ escrito: String, o p: Puesto) -> String {
            let s = escrito.trimmingCharacters(in: .whitespaces)
            return s.isEmpty ? omision(p) : s
        }

        /// **Lo que baja del servidor, sin la semilla vieja.**
        ///
        /// Vaciar la columna en el aparato no bastaba: la siguiente bajada
        /// traía "Secretario" otra vez, porque el servidor lo tiene escrito
        /// desde que alguna versión anterior lo subió. Aquí se reconoce esa
        /// semilla exacta y se trata como lo que era, un hueco.
        ///
        /// No hay forma de distinguirla de un "Tesorero" tecleado a mano, y no
        /// hace falta: vacío se imprime igual "Tesorero" en español y
        /// "Treasurer" en inglés, que es lo que esa iglesia quiere en los dos
        /// casos. Un cargo que NO sea la semilla —"Tesorera", "Pastor
        /// asociado"— no se toca nunca.
        static func sinSemilla(_ s: String?) -> String {
            let v = (s ?? "").trimmingCharacters(in: .whitespaces)
            return semillasViejas.contains(v) ? "" : v
        }

        static let semillasViejas: Set<String> = ["Pastor", "Tesorero", "Secretario"]
    }

    static var metodos: [String] {
        [L.t("Efectivo", "Cash"),
         L.t("Transferencia", "Transfer"),
         L.t("Cheque", "Check"),
         L.t("Tarjeta", "Card"),
         L.t("Domiciliado", "Direct debit")]
    }

    // MARK: - El método de pago como identidad

    /// **La forma del dinero, no su etiqueta.** El corte tiene que separar
    /// efectivo de cheques para totalizar, y eso no se puede decidir comparando
    /// contra "Efectivo": con la app en inglés el texto guardado es "Cash" y la
    /// comparación falla en silencio, que es el fallo que ya se arregló en el
    /// enlace del checklist de Depósitos.
    ///
    /// Además el método guardado trae el número pegado —"Cheque 8823",
    /// "Transferencia SPEI"—, así que ni siquiera una igualdad exacta serviría:
    /// hace falta reconocer la raíz.
    enum MetodoClave: String {
        case efectivo, cheque, transferencia, tarjeta, domiciliado
    }

    /// Raíces en los dos idiomas. Igual que `raices` de las categorías, y por
    /// el mismo motivo: la iglesia pudo capturar el método a mano o heredarlo
    /// de otra versión del catálogo.
    private static let raicesMetodo: [(MetodoClave, [String])] = [
        (.efectivo,      ["efectivo", "cash"]),
        (.cheque,        ["cheque", "check"]),
        (.transferencia, ["transferencia", "transfer", "spei", "wire", "ach"]),
        (.tarjeta,       ["tarjeta", "card"]),
        (.domiciliado,   ["domicilia", "direct debit", "debit"]),
    ]

    static func clave(deMetodo metodo: String) -> MetodoClave? {
        let n = normalizar(metodo)
        guard !n.isEmpty else { return nil }
        return raicesMetodo.first { _, formas in formas.contains { n.contains($0) } }?.0
    }

    /// **El método en el idioma de ahora, si es uno del catálogo tal cual.**
    /// Se guarda la etiqueta del idioma en que se capturó, así que con la app
    /// en español la bandeja decía «Método de pago: Cash», y la hoja de editar
    /// ofrecía «Cash» y «Efectivo» como si fueran dos métodos. Solo se traduce
    /// lo que es exactamente una raíz («cash», «tarjeta»…): «Cheque 8823» o
    /// «Transferencia SPEI» llevan algo más y se enseñan como se escribieron.
    static func etiquetaDeMetodo(_ metodo: String) -> String {
        let n = normalizar(metodo)
        guard let (clave, _) = raicesMetodo.first(where: { $0.1.contains(n) }) else { return metodo }
        return etiqueta(deMetodo: clave)
    }

    static func etiqueta(deMetodo clave: MetodoClave) -> String {
        switch clave {
        case .efectivo:      return L.t("Efectivo", "Cash")
        case .transferencia: return L.t("Transferencia", "Transfer")
        case .cheque:        return L.t("Cheque", "Check")
        case .tarjeta:       return L.t("Tarjeta", "Card")
        case .domiciliado:   return L.t("Domiciliado", "Direct debit")
        }
    }

    /// **El método como se guarda al importar.** Un Excel trae «bank transfer»
    /// o «transferencia bancaria», y guardado tal cual se veía en minúsculas
    /// junto a los «Transfer» capturados a mano (el archivo de demo de Iván,
    /// 27-oct). Si el texto es solo la forma del dinero —su raíz más palabras
    /// de relleno como «bank» o «bancaria»— entra con la etiqueta del catálogo;
    /// un cheque con número, como «Cheque 1042». Lo que dice algo más («SPEI»,
    /// «de débito», un método que inventó la iglesia) se queda como venía.
    static func metodoGuardable(_ metodo: String) -> String {
        let texto = metodo.trimmingCharacters(in: .whitespaces)
        let n = normalizar(texto)
        guard let clave = clave(deMetodo: texto) else { return texto }
        let rotulo = etiqueta(deMetodo: clave)
        if clave == .cheque, let numero = numeroDeCheque(texto) { return "\(rotulo) \(numero)" }
        if raicesMetodo.contains(where: { $0.1.contains(n) }) { return rotulo }
        // Solo las dos raíces genéricas (la española y la inglesa): «SPEI» o
        // «ACH» dicen por dónde fue la transferencia y no se tiran.
        let raices = Set(raicesMetodo.first { $0.0 == clave }!.1.prefix(2))
        let relleno: Set<String> = ["bank", "wire", "electronic", "online", "payment", "bancaria",
                                    "bancario", "electronica", "en", "por", "de", "pago"]
        let palabras = n.split(whereSeparator: { !$0.isLetter }).map(String.init)
        return palabras.allSatisfy { raices.contains($0) || relleno.contains($0) } ? rotulo : texto
    }

    /// El número que viaja pegado al método: "Cheque 8823" → "8823". Es lo que
    /// el banco pide en la ficha, y hasta ahora solo se podía leer a ojo.
    static func numeroDeCheque(_ metodo: String) -> String? {
        guard clave(deMetodo: metodo) == .cheque else { return nil }
        let digitos = metodo.split(whereSeparator: { !$0.isNumber }).joined()
        return digitos.isEmpty ? nil : digitos
    }

    /// Las opciones del catálogo **más el valor vigente si no está en él**. Un
    /// `Picker` solo puede mostrar marcada una selección que exista entre sus
    /// opciones: sin esto, abrir un movimiento con una categoría que ya no está
    /// en el catálogo —o escrita de otra forma, como "Ofrenda de gratitud"—
    /// dejaba el control en blanco y al guardar se perdía el valor.
    static func conValorVigente(_ opciones: [String], _ vigente: String) -> [String] {
        guard !vigente.isEmpty, !opciones.contains(vigente) else { return opciones }
        return [vigente] + opciones
    }
}

// MARK: - Los catálogos del padrón

/// **Los catálogos del padrón, con las claves del app web.**
///
/// Ministerios, cargos, instrumentos, habilidades y estado civil se guardan
/// como CLAVES sin acentos —`musica`, `ensenanza`, `liderJovenes`, `soltero`—
/// porque así están en `members`, que escribió el web (ver
/// `docs/PADRON-WEB.md`). La etiqueta se traduce al pintar. `MembresiaView`
/// tenía las mismas listas, en el mismo orden, pero con la etiqueta en
/// español: guardarlas así dejaba a la misma persona sirviendo en "Música"
/// para el teléfono y en "musica" para el web —dos ministerios—, y la app en
/// inglés enseñando español.
///
/// Los catálogos son ABIERTOS, como allí: una clave que no esté aquí es texto
/// libre que alguien escribió, y se enseña tal cual antes que desaparecer.
enum Padron {
    static let ministerios = ["musica", "ujieres", "ensenanza", "evangelismo", "ninos",
                              "jovenes", "medios", "cocina", "mantenimiento", "intercesion"]
    static let cargos = ["diacono", "anciano", "maestro", "liderJovenes", "liderDamas",
                         "liderCaballeros", "ujierJefe", "misionero"]
    static let instrumentos = ["piano", "guitarra", "bajo", "bateria", "percusion", "metales", "voz"]
    static let habilidades = ["electricidad", "plomeria", "carpinteria", "construccion",
                              "contabilidad", "informatica", "diseno", "fotografia",
                              "conduccion", "cocina", "enfermeria"]
    /// Sin valor no es "soltero": es que no se ha preguntado.
    static let estadosCiviles = ["soltero", "casado", "unionLibre", "divorciado", "viudo", "separado"]

    static func etiqueta(_ clave: String) -> String {
        switch clave {
        // Ministerios
        case "musica":        return L.t("Música", "Music")
        case "ujieres":       return L.t("Ujieres", "Ushers")
        case "ensenanza":     return L.t("Enseñanza", "Teaching")
        case "evangelismo":   return L.t("Evangelismo", "Evangelism")
        case "ninos":         return L.t("Niños", "Children")
        case "jovenes":       return L.t("Jóvenes", "Youth")
        case "medios":        return L.t("Medios", "Media")
        case "cocina":        return L.t("Cocina", "Kitchen")
        case "mantenimiento": return L.t("Mantenimiento", "Maintenance")
        case "intercesion":   return L.t("Intercesión", "Intercession")
        // Cargos
        case "diacono":         return L.t("Diácono", "Deacon")
        case "anciano":         return L.t("Anciano", "Elder")
        case "maestro":         return L.t("Maestro(a)", "Teacher")
        case "liderJovenes":    return L.t("Líder de jóvenes", "Youth leader")
        case "liderDamas":      return L.t("Líder de damas", "Women's leader")
        case "liderCaballeros": return L.t("Líder de caballeros", "Men's leader")
        case "ujierJefe":       return L.t("Jefe de ujieres", "Head usher")
        case "misionero":       return L.t("Misionero(a)", "Missionary")
        // Instrumentos
        case "piano":     return L.t("Piano", "Piano")
        case "guitarra":  return L.t("Guitarra", "Guitar")
        case "bajo":      return L.t("Bajo", "Bass")
        case "bateria":   return L.t("Batería", "Drums")
        case "percusion": return L.t("Percusión", "Percussion")
        case "metales":   return L.t("Metales", "Brass")
        case "voz":       return L.t("Voz", "Voice")
        // Habilidades
        case "electricidad": return L.t("Electricidad", "Electrical")
        case "plomeria":     return L.t("Plomería", "Plumbing")
        case "carpinteria":  return L.t("Carpintería", "Carpentry")
        case "construccion": return L.t("Construcción", "Construction")
        case "contabilidad": return L.t("Contabilidad", "Accounting")
        case "informatica":  return L.t("Informática", "IT")
        case "diseno":       return L.t("Diseño", "Design")
        case "fotografia":   return L.t("Fotografía", "Photography")
        case "conduccion":   return L.t("Conducción", "Driving")
        case "enfermeria":   return L.t("Enfermería", "Nursing")
        // Estado civil
        case "soltero":    return L.t("Soltero(a)", "Single")
        case "casado":     return L.t("Casado(a)", "Married")
        case "unionLibre": return L.t("Unión libre", "Domestic partnership")
        case "divorciado": return L.t("Divorciado(a)", "Divorced")
        case "viudo":      return L.t("Viudo(a)", "Widowed")
        case "separado":   return L.t("Separado(a)", "Separated")
        default:           return clave
        }
    }

    /// Las etiquetas de una lista, unidas para leer: "Enseñanza, Niños".
    static func etiquetas(_ claves: [String]) -> String {
        claves.map(etiqueta).joined(separator: ", ")
    }

    // MARK: JSON en texto, como en `members`

    /// De la columna a la lista. Con la tolerancia de `parseLista` del web: si
    /// el JSON no es un array de cadenas, lista vacía en vez de reventar.
    static func lista(_ json: String) -> [String] {
        guard let datos = json.data(using: .utf8),
              let v = try? JSONSerialization.jsonObject(with: datos) as? [Any] else { return [] }
        return v.compactMap { $0 as? String }
    }

    static func json(_ lista: [String]) -> String {
        guard let datos = try? JSONSerialization.data(withJSONObject: lista),
              let s = String(data: datos, encoding: .utf8) else { return "[]" }
        return s
    }
}
