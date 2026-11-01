import SwiftUI

extension Color {
    /// Inicializador por hex (0xRRGGBB).
    init(hex: UInt32) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: 1)
    }

    /// Por hex en TEXTO ("1A7F37", con o sin almohadilla). Lo necesitan las
    /// categorías personalizadas: su color viaja como cadena porque así lo
    /// guarda `categorias_custom`, que es una tabla compartida con la app web.
    /// Devuelve `nil` en vez de un color inventado si el texto no es un hex:
    /// pintar de negro una fila cuyo color se guardó mal esconde el fallo.
    init?(hexTexto: String) {
        let limpio = hexTexto.trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: "#", with: "")
        guard limpio.count == 6, let valor = UInt32(limpio, radix: 16) else { return nil }
        self.init(hex: valor)
    }
}

/// **La ley de color del diseño** (nota al pie del handoff del iPad):
/// «Toda la interfaz se apoya en la escala de grises de iPadOS. El color propio
/// de Tamio solo aparece en lo seleccionado y en las cifras.»
///
/// Por eso aquí NO hay acentos decorativos: el verde de Tamio se usa solo para
/// el estado seleccionado (sidebar, segmentado, botón Nuevo) y para las cifras
/// que comunican signo (montos y variaciones). El resto es gris del sistema.
///
/// **Modo claro y oscuro.** Todos los colores viven en `Assets.xcassets` como
/// Color Sets con apariencia Any + Dark; aquí solo se nombran. Antes eran hex
/// fijos y en oscuro quedaban apagados.
///
/// Los rellenos (`…Fill`), atenuados (`…Muted`) y bordes (`…Stroke`) **ya
/// llevan el alpha dentro del Color Set**. No les apliques `.opacity()` encima:
/// un verde al 12% sobre blanco es un verde pálido legible, pero ese mismo 12%
/// sobre negro es prácticamente negro. Por eso el alpha del modo oscuro es casi
/// el doble que el del claro, y por eso tiene que estar en el catálogo y no en
/// la vista. La única excepción legítima es una **sombra**, donde el alpha sí es
/// parte del efecto (ver `ServiciosView`).
enum Paleta {
    /// El verde propio de Tamio (logo, seleccionado, botón Nuevo, cifras en +).
    /// **El color de un porcentaje de asistencia**, con sus dos umbrales.
    /// Vivía privado en `MembresiaView` y el informe de Asistencia lo
    /// necesitaba igual: duplicarlo era garantizar que un día el 85 de una
    /// pantalla fuera el 80 de la otra y el mismo miembro saliera verde en una
    /// y ámbar en la otra.
    static func porcentajeAsistencia(_ p: Int) -> Color {
        p >= 85 ? brand : (p >= 65 ? aviso : negativo)
    }

    static let brand = Color("TamioBrand")

    /// El azul de la etiqueta de una tarjeta del banco («PLAID ••3333»): el del
    /// mosaico Banco en claro, más luminoso en oscuro para leerse sobre gris.
    static let bancoTarjeta = Color.dinamico(claro: 0x2563EB, oscuro: 0x7AA7FF)
    /// **El dinero que se mueve entre cuentas de la iglesia** (Iván, 13-oct):
    /// un traspaso, el pago de la tarjeta. Ni entra ni sale, así que ni verde
    /// ni rojo; antes iba en gris y se confundía con lo pendiente. Es el mismo
    /// azul de la tarjeta: 5,2:1 sobre blanco y, el de oscuro, sobre negro.
    static let traspaso = bancoTarjeta
    /// **Lo que va ENCIMA de un relleno vivo**, y no `.white` a secas.
    ///
    /// Los tres colores fuertes de la paleta —marca, aviso y negativo— son
    /// oscuros en claro y CLAROS en oscuro, a propósito: en oscuro tienen que
    /// leerse como texto sobre negro, y ahí dan 8.81:1, 10.30:1 y 7.57:1. El
    /// precio es que el blanco ENCIMA de ellos se hunde: 2.38, 2.04 y 2.78.
    ///
    /// No se arregla moviendo los colores —haría ilegible el texto de color
    /// sobre negro, que es su otro trabajo—. Se arregla cambiando lo que va
    /// encima: blanco en claro y casi negro en oscuro. Con eso los mismos tres
    /// pasan a 6.4:1, 7.3:1 y 6.5:1 en claro, y a ~8.8:1 en oscuro.
    ///
    /// Es el papel "on-color" de cualquier sistema de diseño, que aquí faltaba.
    /// **Sirve para los tres**, y por eso no se llama `sobreMarca`: se probó ese
    /// nombre primero y mentía en cuanto apareció el primer relleno rojo.
    static let sobreRelleno = Color("TamioSobreRelleno")

    /// **La etiqueta de un botón `.borderedProminent` teñido de marca, aviso o
    /// negativo.** Medido el 26-sep: en oscuro ese botón pinta el texto BLANCO
    /// sobre el verde claro, 2.38:1, en el iPhone y en el Mac. Los de las
    /// barras no: ahí el sistema ya elige negro (§4). Con esto, 6.37:1 en
    /// oscuro y 6.28:1 en claro, medidos en «Aprobar todo lo seguro».
    ///
    /// **Va en la etiqueta, no en el botón.** En el Mac, `.foregroundStyle`
    /// sobre el `Button` no hace nada —lo dibuja AppKit y el texto sigue
    /// blanco, medido—; dentro de la etiqueta, sí.
    ///
    /// **Y solo si el botón está activo.** Apagado, el sistema repinta el
    /// relleno de gris y atenúa la etiqueta; un color fijo encima dejaría casi
    /// negro sobre gris oscuro.
    struct EtiquetaSobreRelleno: ViewModifier {
        @Environment(\.isEnabled) private var activo
        func body(content: Content) -> some View {
            if activo { content.foregroundStyle(Paleta.sobreRelleno) } else { content }
        }
    }

    /// **Lo que va encima de un color CUALQUIERA**, elegido por su luminancia.
    ///
    /// `sobreRelleno` sirve para los tres colores de la paleta, que se conocen.
    /// Esto es para los que no: el color de una categoría, el de una sección de
    /// Ajustes, el de un estado. Ahí el fondo puede ser un morado oscuro —donde
    /// el blanco va bien— o un cian claro —donde el blanco se hunde—, así que no
    /// vale un color fijo.
    ///
    /// Se calcula la luminancia del fondo y se devuelve el que MÁS contrasta,
    /// blanco o casi negro. Es el mecanismo que faltaba y por el que estos ocho
    /// sitios se quedaron fuera del barrido de `.foregroundStyle(.white)`.
    ///
    /// **El esquema se pasa a mano y no se lee del entorno global**: dentro de
    /// un `body` de SwiftUI la apariencia "actual" no siempre es la de la
    /// vista, y resolver con la equivocada devolvería el color del otro tema.
    /// Quien lo llame tiene `@Environment(\.colorScheme)` a mano.
    ///
    /// **Se resuelve con `Color.resolve(in:)`, que es de SwiftUI y no de
    /// UIKit.** Antes esto construía un `UITraitCollection` y sacaba los
    /// canales de un `UIColor`, que era lo único que ataba este archivo —y con
    /// él toda la paleta— a iOS. El camino nuevo funciona igual en el Mac.
    ///
    /// Y de paso desaparece la conversión a luz lineal escrita a mano:
    /// `Color.Resolved` ya trae los canales en lineal, que es justo lo que pide
    /// la fórmula de luminancia. Menos sitio donde equivocarse con un exponente.
    static func sobre(_ fondo: Color, _ esquema: ColorScheme) -> Color {
        var entorno = EnvironmentValues()
        entorno.colorScheme = esquema
        let c = fondo.resolve(in: entorno)
        let luz = 0.2126 * Double(c.linearRed)
                + 0.7152 * Double(c.linearGreen)
                + 0.0722 * Double(c.linearBlue)
        // Contraste contra blanco y contra el casi negro de la paleta.
        let conBlanco = 1.05 / (luz + 0.05)
        let conNegro  = (luz + 0.05) / (0.0106 + 0.05)   // #06210F
        return conNegro > conBlanco ? Color(red: 6/255, green: 33/255, blue: 15/255) : .white
    }
    /// Fondo de lo seleccionado: filas, píldoras de filtro, cabecera de nav.
    static let brandFill = Color("TamioBrandFill")
    /// Verde atenuado de las barras secundarias (meses que no son el último).
    static let brandMuted = Color("TamioBrandMuted")
    /// Borde de píldora de filtro activo.
    static let brandStroke = Color("TamioBrandStroke")

    /// Cifras negativas y variaciones malas.
    static let negativo = Color("TamioNegativo")
    /// Fondo de badge/cápsula en rojo.
    static let negativoFill = Color("TamioNegativoFill")

    /// Avisos suaves ("Sin depositar", pendientes). Naranja.
    static let aviso = Color("TamioAviso")
    /// Fondo de cápsula de aviso.
    static let avisoFill = Color("TamioAvisoFill")
    /// Borde de recuadro de aviso.
    static let avisoStroke = Color("TamioAvisoStroke")

    /// Fondo de la barra de navegación. Era `brandFill`, que en oscuro sube al
    /// 22%: la barra quedaba de un verde medio y todo lo que va encima —el
    /// subtítulo gris del sistema y el verde del botón de volver— se apagaba
    /// contra ella. Este baja al 10% en oscuro, así que la barra es casi negra
    /// y los dos vuelven a recortarse. En claro es el mismo verde de siempre.
    static let barra = Color("TamioBarra")

    /// Superficie de una fila-tarjeta. `secondarySystemGroupedBackground` vale
    /// en claro, pero en oscuro (#1C1C1E) es casi el mismo tono que el material
    /// de la columna: en Membresía y Actas las filas solo se distinguían por el
    /// hueco entre ellas. Este sube un escalón en oscuro.
    static let superficieFila = Color("TamioSuperficieFila")

    /// **El suelo de una lista, que es el par de `superficieFila`.** Va junto
    /// porque los dos solo tienen sentido uno contra el otro: cuando la fila es
    /// una tarjeta —el teléfono— el suelo tiene que ser el gris agrupado, y
    /// cuando la fila va transparente —la columna del iPad— el suelo es la
    /// superficie clara sobre la que corre el contenido.
    ///
    /// Escrito a mano en cada pantalla, el 7-sep se cambió el suelo de siete
    /// listas a `secondarySystemGroupedBackground` para la columna del iPad y
    /// en el teléfono quedó **blanco sobre blanco**: las tarjetas de Membresía
    /// dejaron de verse enteras, no había gris entre ellas. La regla es la
    /// misma que la de la fila, así que vive en el mismo sitio y se le pasa el
    /// mismo `columna` que a `filaDeLista`.
    static func sueloLista(columna: Bool) -> Color {
        columna ? sueloColumna : .fondoAgrupado
    }

    /// **El suelo de la columna maestra del iPad.** Es un rol aparte del de
    /// arriba porque ahí el gris agrupado ya está ocupado: lo usa el panel de
    /// detalle, a la derecha, y con el mismo tono las dos columnas se leen
    /// como una sola superficie partida por una raya. Este baja un escalón
    /// más, lo justo para que la columna se separe del detalle y para que la
    /// tarjeta blanca de la fila destaque un poco más que sobre el agrupado.
    static let sueloColumna = Color("TamioSueloColumna")

    /// Enlaces de acción ("Ver todos", "Abrir bandeja →", "Ver ficha").
    static let enlace = Color("TamioEnlace")
    /// Badge de conteo urgente (Por revisar 7, Mensajes 2).
    static let badge = Color("TamioNegativo")

    // MARK: - Placas de icono

    /// **Una placa de icono no es un color de texto, y por eso necesita su
    /// propio tono.**
    ///
    /// Los hubs del iPhone llevan el símbolo dentro de un círculo de color. Ese
    /// círculo se pintaba con seis hex sueltos repartidos entre
    /// `IPhoneSecretariaView` e `IPhoneTesoreriaView`, heredados del handoff, y
    /// todos eran tonos pensados para verse sobre un fondo OSCURO. Con el
    /// símbolo en blanco encima medían entre 2.43:1 (el cian #06B6D4) y 3.74:1
    /// (el teal #0D9488); el mínimo es 4.5:1.
    ///
    /// La salida no es poner el símbolo en negro —eso deja media fila con
    /// símbolos blancos y media con negros—, sino que la PLACA cambie con el
    /// tema, igual que ya hacen `brand`, `aviso` y `enlace`:
    ///
    /// - En **claro** el tono baja hasta que el blanco llega a **5:1**, no a
    ///   4.5. Medio punto de más, y es medido: apuntando al 4.51 el iPhone
    ///   físico daba 4.34, porque la pantalla es P3 y el píxel que vuelve no es
    ///   el que se pidió —`#0C857B` sale `#0F867D`—. Cinco placas se quedaron
    ///   por debajo del mínimo pareciendo aprobadas en el simulador.
    ///   Se baja solo el brillo (HSB): el tono y la saturación no se tocan, así
    ///   que el cian sigue siendo el mismo cian, más hondo.
    /// - En **oscuro** se queda el tono original, que es donde se diseñó, y el
    ///   símbolo pasa a ser el casi negro de `sobreRelleno`. Los dos morados y
    ///   el gris, que en oscuro no daban contra el casi negro (2.99 y 3.58),
    ///   suben un escalón de luz para que sí.
    ///
    /// Resultado medido EN EL APARATO: **5:1 pedido, nunca menos de 4.5 en
    /// pantalla**, en las dos apariencias, y
    /// dentro de cada una todos los símbolos del mismo color —blancos en claro,
    /// casi negros en oscuro—. Quien las pinta no elige: lo hace `sobre(_:_:)`.
    ///
    /// No valen para texto ni para puntos de agenda. Son el relleno de una
    /// placa, y ese es su único trabajo.
    static func placa(claro: UInt32, oscuro: UInt32) -> Color {
        .dinamico(claro: claro, oscuro: oscuro)
    }

    /// Igual, pero en oscuro deja el color DEL SISTEMA tal cual.
    ///
    /// Las ocho placas de Ajustes usan `.green`, `.cyan`, `.orange`… porque es
    /// lo que usa Ajustes de iOS. Medidos en el aparato, **ninguno de los
    /// catorce colores de sistema llega a 4.5:1 contra el blanco**: el mejor es
    /// `indigo` en claro con 5.09 y el resto va de 5.09 a 1.51. Apple los usa
    /// así porque el símbolo de una placa es decorativo y va con su rótulo al
    /// lado; aquí se corrige igual, porque no cuesta nada.
    ///
    /// En OSCURO no hace falta tocarlos —contra el casi negro los catorce dan
    /// 4.70:1 o más—, así que se deja el del sistema y se gana que la placa
    /// siga a iOS si Apple lo cambia. Solo se sustituye el de claro.
    static func placa(claro: UInt32, oscuroSistema: ColorPlataforma) -> Color {
        .dinamico(claro: claro, oscuroSistema: oscuroSistema)
    }

    /// Agenda. Claro 5.01:1 · oscuro 5.01:1.
    static let placaTeal      = placa(claro: 0x0B7D73, oscuro: 0x0E9C8F)
    /// Actas. Claro 5.70:1 · oscuro 5.02:1.
    static let placaMorado    = placa(claro: 0x7C3AED, oscuro: 0xA26EFD)
    /// Cartas. Claro 5.02:1 · oscuro 7.02:1.
    static let placaCian      = placa(claro: 0x047A8F, oscuro: 0x06B6D4)
    /// Registro. Claro 5.03:1 · oscuro 5.02:1.
    static let placaPizarra   = placa(claro: 0x617087, oscuro: 0x798DA8)
    /// Movimientos. Claro 5.01:1 · oscuro 6.72:1.
    static let placaEsmeralda = placa(claro: 0x0B7F59, oscuro: 0x10B981)
    /// Aportantes. Claro 5.05:1 · oscuro 6.15:1.
    static let placaCielo     = placa(claro: 0x0A76A7, oscuro: 0x0EA5E9)
    /// Presupuesto (F8 nota 1: «azul para Presupuesto»). Blanco encima: claro
    /// 5.17:1; en oscuro, el mismo azul del mosaico.
    static let placaAzul      = placa(claro: 0x2563EB, oscuro: 0x4C8DFF)

    // MARK: - Categorías

    /// Los colores de categoría también tienen variante oscura: sobre negro el
    /// morado #7C3AED es el que peor se lee de todos. En Dark cada tono sube un
    /// escalón de luminosidad (`TamioCat1`…`TamioCat6` en el catálogo).
    static let morado   = Color("TamioCat1")
    static let cian     = Color("TamioCat2")
    static let naranja  = Color("TamioCat3")
    static let azulCielo = Color("TamioCat4")
    static let ambar    = Color("TamioCat5")
    static let pizarra  = Color("TamioCat6")
    /// Solo para las categorías propias cuando los seis de arriba ya están
    /// tomados en la misma gráfica (`coloresSinRepetir`). Ninguna categoría de
    /// fábrica lo usa, así que nunca se confunde con una.
    static let rosa     = Color.dinamico(claro: 0xDB2777, oscuro: 0xF472B6)

    /// Colores de la dona de INGRESOS por categoría, en orden de tamaño:
    /// Diezmos (verde) · Ofrendas (morado) · Misiones (cian) · Eventos (naranja).
    static let donut: [Color] = [brand, morado, cian, naranja]

    /// Color por categoría, para el ícono de la lista de movimientos y la
    /// etiqueta del detalle. Espeja los colores de la dona (Diezmos verde,
    /// Ofrendas morado, Misiones cian, Eventos naranja) y añade los de gasto.
    ///
    /// Recibe la CLAVE y no la etiqueta: antes comparaba `contains("diezmo")`
    /// contra un texto que en inglés dice "Tithe", así que no acertaba ninguna
    /// rama y toda la lista salía del mismo gris. Ver `CategoriaClave`.
    /// **Color de una categoría, con su nombre por si no está en el catálogo.**
    ///
    /// Las que la iglesia se inventa —"Fondo de edificación", "Ofrenda de
    /// jóvenes"— no tienen clave, y sin el nombre solo cabía darles el gris de
    /// "no reconocida". En una lista donde el resto lleva color, ese gris se
    /// lee como error y no como "esta categoría es tuya": el catálogo tiene
    /// seis claves de ingreso y un fondo de edificación no es un caso raro en
    /// una iglesia, es de lo primero que se crea.
    ///
    /// Ahora reciben color propio, derivado del NOMBRE y por tanto estable: la
    /// misma categoría sale siempre del mismo color, en esta pantalla y en la
    /// siguiente. El gris queda para lo que no tiene nombre.
    static func categoria(_ clave: CategoriaClave?, nombre: String? = nil) -> Color {
        if clave == nil || clave == .otro, let nombre, !nombre.isEmpty {
            // «Otras» es el cajón donde las donas juntan lo que no cabe, no
            // una categoría: por el nombre le tocaba el mismo verde que al
            // diezmo en español y naranja en inglés.
            if nombre == L.t("Otras", "Other") { return pizarra }
            return propia(nombre)
        }
        switch clave {
        case .diezmo:        return donut[0]   // verde
        case .ofrenda:       return donut[1]   // morado
        case .misiones:      return donut[2]   // cian
        case .eventos:       return donut[3]   // naranja
        case .utilidades:    return azulCielo
        case .mantenimiento: return ambar
        // Gris solo para el resto del catálogo y para lo que la iglesia se
        // invente en Ajustes. La ley de color prohíbe repartir acentos
        // decorativos entre veintitrés categorías.
        default:             return pizarra
        }
    }

    /// SF Symbol por categoría, para la fila de movimientos. Antes la fila
    /// abría con un punto de 8×8 teñido con `categoria(_:)`: sin leyenda, y con
    /// gris azulado, gris, cian y verde conviviendo, no había forma de deducir
    /// qué significaba cada color, y a ese tamaño varios eran indistinguibles.
    /// Un símbolo se identifica solo.
    static func iconoCategoria(_ clave: CategoriaClave?, nombre: String? = nil) -> String {
        if clave == nil, let nombre, !nombre.isEmpty { return iconoPropio(nombre) }
        switch clave {
        // Diezmo y donativo, con símbolos de dinero (Iván, 16-oct): las manos
        // —aplaudiendo, levantada— no decían que era dinero que entraba.
        case .diezmo:        return "dollarsign.circle.fill"
        case .ofrenda:       return "gift.fill"
        case .misiones:      return "globe.americas.fill"
        case .eventos:       return "calendar"
        case .donativo:      return "banknote.fill"
        case .compensacion,
             .pastores:      return "person.crop.circle.fill"
        case .musicos:       return "music.note"
        case .suministros:   return "shippingbox.fill"
        case .mobiliario:    return "chair.fill"
        case .limpieza:      return "sparkles"
        case .utilidades:    return "bolt.fill"
        case .mantenimiento: return "wrench.and.screwdriver.fill"
        case .alimentos:     return "fork.knife"
        case .tecnologia:    return "desktopcomputer"
        case .ayudas,
             .ayudaSocial:   return "heart.fill"
        case .transporte:    return "car.fill"
        case .publicidad:    return "megaphone.fill"
        case .renta:         return "building.2.fill"
        case .seguros:       return "shield.fill"
        case .varios,
             .otro:          return "tray.fill"
        // Sin clave y sin nombre: no hay de dónde sacar nada.
        case nil:            return "circle.fill"
        }
    }

    // MARK: - Categorías propias de la iglesia

    /// La paleta de las categorías propias. Son los mismos acentos que ya usa
    /// la app —no se inventan colores nuevos—, y el reparto es estable porque
    /// sale del nombre: no depende del orden de la lista ni de cuántas haya.
    ///
    /// El último era `morado` otra vez —ya está en `donut[1]`, el de Ofrenda—:
    /// dos de cada siete propias salían moradas y en la dona no se distinguían
    /// de la ofrenda (QA de la Mac, 3-oct). Ahora es `rosa`.
    private static var acentosPropios: [Color] {
        [donut[0], donut[1], donut[2], donut[3], azulCielo, ambar, rosa]
    }

    /// Los símbolos de las propias. Genéricos a propósito: no se puede acertar
    /// con el icono de una categoría que aún no existe, pero sí darle uno que
    /// se lea como categoría y no como hueco.
    private static let simbolosPropios = [
        "building.columns.fill", "star.fill", "leaf.fill", "flame.fill",
        "book.fill", "figure.2.and.child.holdinghands", "bell.fill",
    ]

    /// **Estable entre arranques y entre idiomas.** Un `hashValue` de Swift
    /// cambia en cada ejecución, así que la misma categoría saldría de un color
    /// distinto cada vez que se abre la app. Esta suma no cambia nunca. Y se
    /// normaliza el nombre para que "Fondo de edificación" y "fondo de
    /// edificacion" no acaben en dos colores.
    private static func indicePropio(_ nombre: String, _ modulo: Int) -> Int {
        let limpio = nombre.folding(options: [.diacriticInsensitive, .caseInsensitive],
                                    locale: Locale(identifier: "en_US_POSIX"))
            .filter { !$0.isWhitespace }
        let suma = limpio.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) % 100_003 }
        return abs(suma) % modulo
    }

    static func propia(_ nombre: String) -> Color {
        acentosPropios[indicePropio(nombre, acentosPropios.count)]
    }

    /// **Los colores de una gráfica, sin repetir.** `categoria(_:nombre:)` da
    /// el color de cada una por separado, y una propia —o «Otro»— podía caer
    /// en el mismo que una de fábrica: en la dona de la maqueta, Ofrenda, Otro
    /// y «Fondo de construcción» salían las tres moradas (QA, 3-oct).
    ///
    /// Las de fábrica conservan siempre el suyo, también el gris; las propias
    /// y «Otro» conservan el suyo si nadie de la lista lo tiene ya, y si no
    /// toman el primero libre de la reserva. Se pide con la lista ENTERA de la gráfica
    /// (la dona y su leyenda, o una pestaña de Ajustes), para que dentro de
    /// ella no se repita ninguno.
    static func coloresSinRepetir(_ nombres: [String]) -> [String: Color] {
        var colores: [String: Color] = [:]
        // Los grises no cuentan como «tomados»: el gris es el de todas las de
        // fábrica sin acento, y repetirlo es lo esperado (la ley de color).
        var usados: [Color] = []
        var propias: [String] = []
        for n in nombres where colores[n] == nil {
            if let c = Catalogos.clave(deEtiqueta: n), c != .otro {
                let color = categoria(c)
                colores[n] = color
                if color != pizarra { usados.append(color) }
            } else {
                propias.append(n)
            }
        }
        let reserva = [azulCielo, ambar, rosa, cian, naranja, morado, brand]
        for n in propias where colores[n] == nil {
            let suyo = categoria(Catalogos.clave(deEtiqueta: n), nombre: n)
            let color = usados.contains(suyo) ? (reserva.first { !usados.contains($0) } ?? suyo) : suyo
            colores[n] = color
            usados.append(color)
        }
        return colores
    }

    static func iconoPropio(_ nombre: String) -> String {
        simbolosPropios[indicePropio(nombre, simbolosPropios.count)]
    }

    /// **La regla de los badges.** Un badge dice en qué punto está algo, y su
    /// color dice qué se espera de quien lo lee. Había cinco colores repartidos
    /// sin regla —dos naranjas distintos (`Paleta.aviso` y #F97316), un azul,
    /// un cian, un morado y un gris #64748B a mano—, así que el color no se
    /// podía leer: "Borrador", "Sin depositar" y "Traslado" compartían naranja
    /// por casualidad y no por significado.
    ///
    /// Cuatro roles y ninguno más. El de la izquierda es lo que se espera de
    /// ti; el color, la consecuencia. `TipoChequeo` ya usaba tres de ellos con
    /// estas mismas palabras: aquí quedan escritos para toda la app.
    ///
    /// No vale para los colores de CATEGORÍA (la dona, los tipos de evento de
    /// la agenda): esos identifican, no califican.
    enum Estado {
        /// Correcto, hecho, al día.
        case correcto
        /// Pide una acción tuya. Es el único que reclama algo.
        case pendiente
        /// Dice algo que conviene saber, pero no hay nada que hacer.
        case informativo
        /// Terminal: se acabó, con o sin buen final.
        case terminal

        var color: Color {
            switch self {
            case .correcto:    return Paleta.brand
            case .pendiente:   return Paleta.aviso
            case .informativo: return Paleta.cian
            case .terminal:    return .etiquetaSecundaria
            }
        }
    }

    /// Puntos de color de la agenda ("Esta semana"), por familia de actividad.
    static let agenda: [Color] = [morado, brand, naranja, cian]
}

extension View {
    /// **El texto de un botón apagado tiene que seguir leyéndose.**
    ///
    /// `.disabled` sobre `.buttonStyle(.glass)` deja la etiqueta en 1.70:1 de
    /// contraste; el mínimo para texto normal es 4.5:1. El arreglo ya estaba
    /// medido en `RevisarView` —`.primary` al 70 % da 8.4:1 en claro y 8.3:1
    /// en oscuro, porque `.primary` cambia de lado con la apariencia— pero
    /// vivía suelto en un solo sitio.
    ///
    /// Va **dentro** de la etiqueta del botón, no fuera: aplicado por encima
    /// de `.buttonStyle` el estilo lo pisa con su propio tinte.
    ///
    /// Solo cambia el color, y solo cuando el botón está apagado: encendido no
    /// toca nada, así que el tinte de cada botón sigue mandando.
    @ViewBuilder
    func apagadoLegible(_ apagado: Bool) -> some View {
        if apagado { foregroundStyle(.primary.opacity(0.7)) } else { self }
    }

    /// Dentro de la etiqueta de un `.borderedProminent` teñido: ver
    /// `Paleta.EtiquetaSobreRelleno`.
    func etiquetaSobreRelleno() -> some View {
        modifier(Paleta.EtiquetaSobreRelleno())
    }
}
