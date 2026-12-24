// `Dispositivo` vivía aquí y se mudó a `Plataforma.swift`, que es donde están
// las tres cosas que cambian según dónde corra la app. Ahora dice "Mac" cuando
// toca, en vez de jurar que todo se capturó en un iPhone.
import SwiftUI

/// Convierte una vista SwiftUI en un PDF tamaño carta y devuelve su URL temporal.
/// Se usa para "Vista previa PDF" y "Compartir" de los reportes. Cuando entre el
/// motor, la vista imprimible se alimenta de los mismos datos: esto no cambia.
enum PDFExport {
    /// Ancho de página carta en puntos (8.5" × 72).
    static let anchoCarta: CGFloat = 612
    /// Alto de página carta (11" × 72). **Antes no existía**: el PDF se
    /// generaba como UNA página con la altura del contenido, así que un
    /// documento de tres pantallas salía como una tira de papel de metro y
    /// medio. En pantalla no se nota; al imprimirlo, sí.
    static let altoCarta: CGFloat = 792

    @MainActor
    static func render(_ contenido: some View, nombre: String) -> URL? {
        let renderer = ImageRenderer(content: contenido.frame(width: anchoCarta))
        renderer.proposedSize = .init(width: anchoCarta, height: nil)
        // **A escala 1, SwiftUI redondea a puntos enteros**, y una raya de 0.75
        // o de 0.5 puntos se queda en cero según dónde caiga: el PDF salía sin
        // la mitad de los filetes que la pantalla sí enseñaba (24-dic-2026).
        renderer.scale = 4
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(nombre).pdf")
        var ok = false
        renderer.render { size, dibujar in
            var caja = CGRect(x: 0, y: 0, width: anchoCarta, height: altoCarta)
            guard let ctx = CGContext(url as CFURL, mediaBox: &caja, nil) else { return }
            // **El contenido se reparte en páginas de tamaño carta.** El PDF va
            // en coordenadas con el origen abajo, así que la página 0 es la
            // banda MÁS ALTA del contenido: se desplaza el dibujo entero hacia
            // abajo y cada página enseña su franja. La última puede quedar con
            // blanco al pie, que es lo que hace cualquier documento.
            // **El margen de pie no merece una página para él solo.**
            //
            // `ceil` sobre la altura entera daba una página EN BLANCO cada vez
            // que el contenido se pasaba de un múltiplo de la página por menos
            // de lo que mide el margen: el estado financiero de septiembre
            // salía en tres páginas y la tercera estaba vacía.
            //
            // No es una tolerancia a ojo. **Toda hoja que pasa por aquí acaba
            // con un margen**, y el más pequeño de los que hay es `Esp.hoja`
            // —las de Secretaría usan 48—, así que un sobrante que no llegue a
            // eso es blanco por construcción y no puede llevarse contenido por
            // delante. Un sobrante mayor sí trae texto y conserva su página.
            let blancoDePie = Esp.hoja
            let paginas = max(1, Int(ceil((size.height - blancoDePie) / altoCarta)))
            for p in 0..<paginas {
                ctx.beginPDFPage(nil)
                ctx.saveGState()
                ctx.translateBy(x: 0, y: altoCarta * CGFloat(p + 1) - size.height)
                dibujar(ctx)
                ctx.restoreGState()
                ctx.endPDFPage()
            }
            ctx.closePDF()
            ok = true
        }
        return ok ? url : nil
    }
}
