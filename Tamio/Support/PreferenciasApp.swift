import SwiftUI
import Observation

/// **Las preferencias de la app en este aparato.**
///
/// Eran seis `@State` dentro de la pantalla de Ajustes: se movían, se veían
/// moverse, y no hacían nada ni sobrevivían a cerrar la app. Quedan tres, y las
/// tres se aplican de verdad.
///
/// Van en `UserDefaults` y **no** en la iglesia: el tema, el idioma y el tamaño
/// de letra son de quien mira la pantalla, no de la congregación. Dos personas
/// de la misma iglesia pueden querer cosas distintas, y una tesorera que
/// prefiere el modo oscuro no tiene por qué imponérselo al pastor.
///
/// **Las dos que faltan, y por qué no están:**
///
/// - *Color de acento.* La ley de color de `Paleta` dice que el verde de Tamio
///   solo aparece en lo seleccionado y en las cifras; repartir cinco acentos
///   por la app contradice eso, y el selector de cinco círculos prometía teñir
///   "botones y enlaces" que están pintados con `Paleta.brand` en decenas de
///   sitios.
/// - *Sonidos.* No hay ninguno. Un interruptor de sonido y un selector de
///   "juego de sonidos" con tres nombres inventados prometían algo que no
///   existe en ninguna parte del código.
@Observable
final class PreferenciasApp {

    static let compartidas = PreferenciasApp()

    enum Tema: String, CaseIterable {
        case claro, oscuro, automatico

        var etiqueta: String {
            switch self {
            case .claro:      return L.t("Claro", "Light")
            case .oscuro:     return L.t("Oscuro", "Dark")
            case .automatico: return L.t("Automático", "Automatic")
            }
        }

        /// `nil` en automático: sin `preferredColorScheme` la app sigue al
        /// sistema, que es exactamente lo que "automático" significa.
        var esquema: ColorScheme? {
            switch self {
            case .claro:      return .light
            case .oscuro:     return .dark
            case .automatico: return nil
            }
        }
    }

    enum Idioma: String, CaseIterable {
        /// **«Automático» va primero porque es el valor por omisión**, y el
        /// orden de los `case` ES el orden de las tres cápsulas: `allCases`
        /// alimenta el selector de la bienvenida y los dos de Ajustes. Con
        /// «Español» delante, en un estreno la cápsula blanca arrancaba en la
        /// tercera posición —la elegida a la derecha del todo, las otras dos
        /// a su izquierda—, que es al revés de como se lee un segmentado de
        /// iOS: lo neutro primero y las opciones concretas después.
        ///
        /// El `rawValue` es el nombre del `case`, no su posición, así que
        /// moverlos no toca lo que ya está guardado en `UserDefaults`.
        case automatico, espanol, ingles

        /// Sin `L.t`: el nombre de un idioma se escribe en ESE idioma, o quien
        /// no entiende el actual no sabe cuál elegir para salir de él.
        var etiqueta: String {
            switch self {
            case .espanol:    return "Español"
            case .ingles:     return "English"
            case .automatico: return L.t("Automático", "Automatic")
            }
        }
    }

    /// El tamaño de letra. **"Normal" no fuerza nada**: deja pasar el ajuste de
    /// accesibilidad del sistema, que es lo que hay que respetar cuando nadie
    /// ha pedido otra cosa. Los demás sí lo sustituyen, porque entonces sí lo
    /// ha pedido alguien.
    enum Tamano: String, CaseIterable {
        case pequeno, compacto, normal, grande, muyGrande

        var etiqueta: String {
            switch self {
            case .pequeno:   return L.t("Pequeño", "Small")
            case .compacto:  return L.t("Compacto", "Compact")
            case .normal:    return L.t("Normal", "Normal")
            case .grande:    return L.t("Grande", "Large")
            case .muyGrande: return L.t("Muy grande", "Extra large")
            }
        }

        var dynamicType: DynamicTypeSize? {
            switch self {
            case .pequeno:   return .xSmall
            case .compacto:  return .small
            case .normal:    return nil
            case .grande:    return .xLarge
            case .muyGrande: return .xxxLarge
            }
        }
    }

    var tema: Tema {
        didSet { guardar(tema.rawValue, en: Self.claveTema) }
    }
    var idioma: Idioma {
        didSet { guardar(idioma.rawValue, en: Self.claveIdioma) }
    }
    var tamano: Tamano {
        didSet { guardar(tamano.rawValue, en: Self.claveTamano) }
    }

    private static let claveTema   = "prefs.tema"
    private static let claveIdioma = "prefs.idioma"
    private static let claveTamano = "prefs.tamano"
    private static let claveBienvenida = "prefs.bienvenidaVista"
    private static let claveConfigurada = "prefs.iglesiaConfigurada"
    private static let claveTraerDatos = "prefs.traerDatosOfrecido"
    private static let claveAlta = "prefs.altaPorConfigurar"

    /// Todas las de este aparato, en un sitio. Las usa el reinicio de fábrica:
    /// vaciar el dominio entero de `UserDefaults` se llevaría por delante lo
    /// que guardan las SDK de Apple y de Supabase, y borrar por una lista
    /// escrita en otro archivo es cómo se olvida la siguiente.
    static var claves: [String] { [claveTema, claveIdioma, claveTamano, claveBienvenida, claveConfigurada, claveTraerDatos, claveAlta] }

    private init() {
        let d = UserDefaults.standard
        tema = Tema(rawValue: d.string(forKey: Self.claveTema) ?? "") ?? .automatico
        idioma = Idioma(rawValue: d.string(forKey: Self.claveIdioma) ?? "") ?? .automatico
        tamano = Tamano(rawValue: d.string(forKey: Self.claveTamano) ?? "") ?? .normal
    }

    private func guardar(_ valor: String, en clave: String) {
        UserDefaults.standard.set(valor, forKey: clave)
    }

    /// **Si ya se vio el recorrido de bienvenida en este aparato.**
    ///
    /// Del APARATO y no de la iglesia: explica qué es Tamio, y eso se lee una
    /// vez por persona. El segundo aparato de la misma tesorera es otra
    /// persona sentada delante de otra pantalla. Va en la lista de arriba, así
    /// que el reinicio de fábrica lo borra y la app vuelve a presentarse, que
    /// es lo que debe pasar si el aparato cambia de manos.
    static var bienvenidaVista: Bool {
        get { UserDefaults.standard.bool(forKey: claveBienvenida) }
        set { UserDefaults.standard.set(newValue, forKey: claveBienvenida) }
    }

    /// **Si ya se pasó por la configuración inicial en este aparato.**
    ///
    /// Es el equivalente del `localStorage("tesoreria-welcomed")` del web, y
    /// hace falta por lo mismo: la señal de "iglesia sin configurar" es que se
    /// llame "Mi Iglesia", y una iglesia puede llamarse así de verdad. Sin
    /// esta bandera, a esa se le pediría configurarse en cada arranque.
    /// **Si ya se ofreció «Trae tus datos» en este aparato.** En iOS la
    /// bienvenida va antes de la sesión, así que la invitación no puede
    /// colgar de ella como en el Mac: sale una vez por aparato, después de la
    /// primera bajada. El reinicio de fábrica la borra.
    static var traerDatosOfrecido: Bool {
        get { UserDefaults.standard.bool(forKey: claveTraerDatos) }
        set { UserDefaults.standard.set(newValue, forKey: claveTraerDatos) }
    }

    static var iglesiaConfigurada: Bool {
        get { UserDefaults.standard.bool(forKey: claveConfigurada) }
        set { UserDefaults.standard.set(newValue, forKey: claveConfigurada) }
    }

    /// **La iglesia que se acaba de crear en este aparato y falta configurar**
    /// (23-dic). Su `church_id`, o `nil`. Se guarda, y no vive solo en memoria,
    /// porque la cuenta ya existe: si alguien cierra Tamio en «Configura tu
    /// iglesia», al volver le tiene que salir otra vez. Va el id y no un sí/no
    /// para no pedírsela a otra cuenta que entre después en el mismo aparato.
    static var altaPorConfigurar: String? {
        get { UserDefaults.standard.string(forKey: claveAlta) }
        set { UserDefaults.standard.set(newValue, forKey: claveAlta) }
    }

    /// El idioma elegido, leído sin pasar por el objeto observable.
    ///
    /// `L` es un `enum` de funciones estáticas al que llaman cientos de vistas
    /// y no puede depender de un `@Observable`; esto le da la respuesta desde
    /// `UserDefaults`, que es donde vive. Que la pantalla se redibuje al
    /// cambiarlo lo resuelve la raíz con un `.id`, no esto.
    static var idiomaGuardado: Idioma {
        Idioma(rawValue: UserDefaults.standard.string(forKey: claveIdioma) ?? "") ?? .automatico
    }
}
