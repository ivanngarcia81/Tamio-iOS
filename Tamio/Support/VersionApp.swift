import Foundation

/// **La versión de la app, leída del bundle.**
///
/// Iba escrita a mano: "1.3.5" en tres pantallas y "Compilación del 2026-08-29
/// 18:09 UTC" en el pie de la zona de riesgo. El bundle dice 0.1.0 (1). Eso no
/// es un detalle cosmético: la primera pregunta de cualquier soporte es qué
/// versión tiene instalada, y un número inventado manda a buscar el fallo a
/// otro sitio. Además una fecha de compilación fija envejece sola, y al mes
/// siguiente asegura que la app es más vieja de lo que es.
enum VersionApp {

    /// "1.0.0", de `CFBundleShortVersionString`.
    static var corta: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
    }

    /// El número de compilación, de `CFBundleVersion`.
    static var compilacion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—"
    }

    /// "0.1.0 (1)". La compilación se enseña junto a la versión porque entre
    /// dos aparatos con la misma versión es lo único que los distingue.
    static var completa: String { "\(corta) (\(compilacion))" }

    /// "Tamio 0.1.0 (1)", para el pie de Ajustes.
    static var pie: String { "Tamio \(completa)" }
}

/// **El manual de uso, que vive en la web y no dentro de la app.**
///
/// Son unos 6 MB por idioma con capturas de los tres aparatos. Dentro de la
/// app pesarían en cada descarga para algo que casi nadie abre, y cada errata
/// esperaría a una versión nueva y a la revisión de Apple; en tamio.church se
/// cambia el PDF y todos leen el bueno. Los mismos dos archivos salen en
/// `soporte.html` (rama `pages` de Tamio-app, carpeta `docs/manual/`).
///
/// El idioma es el de Tamio (`L.esEspanol`, que respeta Preferencias), no el
/// del aparato: quien tiene la app en inglés recibe el manual en inglés.
///
/// **El manual no dice dónde se paga, y tiene que seguir así.** Se abre desde
/// la app, y lo que dice cuenta como dicho por ella: una frase como «el plan se
/// renueva en tamio.church» es la llamada a comprar fuera que prohíbe la
/// 3.1.3(f). Ver `docs/APP-STORE.md`.
enum ManualDeUso {
    static var url: URL {
        URL(string: L.esEspanol
            ? "https://tamio.church/manual/Tamio-Manual-de-uso.pdf"
            : "https://tamio.church/manual/Tamio-User-Guide.pdf")!
    }
}
