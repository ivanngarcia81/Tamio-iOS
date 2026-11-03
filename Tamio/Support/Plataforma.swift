import SwiftUI
import CoreGraphics
import Charts

#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

// MARK: - Los dos nombres que cambian

/// **Una imagen, se llame como se llame donde corra.**
///
/// Es lo único que UIKit y AppKit no comparten de lo que esta app usa de
/// verdad: el resto del trabajo con imágenes —recortar por el canal alfa,
/// quitarle el fondo a la foto de una firma, componer el PDF— ya está escrito
/// en Core Graphics, que es el mismo marco en los dos sistemas.
///
/// **Por eso hay alias y no dos copias del archivo.** La alternativa era
/// duplicar `FirmasLocales` y `LogoIglesia` con un `#if` alrededor de cada
/// uno, y entonces el recorte de la firma viviría por duplicado: el día que se
/// corrigiera el umbral de tinta en uno, el otro se quedaría atrás. Lo que se
/// duplica aquí abajo son cuatro operaciones de fontanería; la lógica no.
#if canImport(UIKit)
typealias ImagenPlataforma = UIImage
typealias ColorPlataforma = UIColor
#else
typealias ImagenPlataforma = NSImage
typealias ColorPlataforma = NSColor
#endif

// MARK: - Imágenes

extension ImagenPlataforma {

    /// La imagen de Core Graphics que hay debajo.
    ///
    /// En UIKit es una propiedad y en AppKit un método con tres argumentos que
    /// casi siempre van en `nil`. Se unifica como propiedad porque es lo que
    /// son los diez sitios que la usan: un acceso, no una decisión.
    var cgImagen: CGImage? {
        #if canImport(UIKit)
        return cgImage
        #else
        return cgImage(forProposedRect: nil, context: nil, hints: nil)
        #endif
    }

    /// Píxeles por punto.
    ///
    /// `UIImage` la lleva puesta. `NSImage` no tiene tal cosa —una imagen de
    /// AppKit puede traer varias representaciones a distintas resoluciones—,
    /// así que se deduce de la primera: píxeles de ancho entre puntos de ancho.
    /// Es lo que hace falta para que el recorte de una firma mantenga su tamaño
    /// en el papel, que es el único sitio donde esto se nota.
    var escala: CGFloat {
        #if canImport(UIKit)
        return scale
        #else
        guard let rep = representations.first, size.width > 0 else { return 1 }
        return CGFloat(rep.pixelsWide) / size.width
        #endif
    }

    /// PNG. **Conserva la transparencia**, que es justo por lo que las firmas
    /// se guardan así y no en JPEG: una firma con el fondo relleno de blanco es
    /// un rectángulo tapando la raya del documento.
    func datosPNG() -> Data? {
        #if canImport(UIKit)
        return pngData()
        #else
        return representacion(.png, propiedades: [:])
        #endif
    }

    /// JPEG con calidad de 0 a 1.
    func datosJPEG(calidad: CGFloat) -> Data? {
        #if canImport(UIKit)
        return jpegData(compressionQuality: calidad)
        #else
        return representacion(.jpeg, propiedades: [.compressionFactor: calidad])
        #endif
    }

    #if !canImport(UIKit)
    private func representacion(_ tipo: NSBitmapImageRep.FileType,
                                propiedades: [NSBitmapImageRep.PropertyKey: Any]) -> Data? {
        // Se construye el mapa de bits DESDE el `CGImage` y no desde
        // `TIFFRepresentation`, que es el camino corto y el equivocado: ese
        // aplana a la resolución en puntos y una firma hecha en una pantalla
        // Retina salía a la mitad de píxeles, borrosa al imprimirla.
        guard let cg = cgImagen else { return nil }
        let rep = NSBitmapImageRep(cgImage: cg)
        rep.size = size
        return rep.representation(using: tipo, properties: propiedades)
    }
    #endif

    /// Una imagen nueva a partir de un `CGImage` ya procesado, **conservando la
    /// orientación de la original**.
    ///
    /// Importa solo en iOS: una foto hecha con la cámara llega girada y con la
    /// orientación anotada aparte, así que perderla al recortar deja la firma
    /// de lado. En Mac la foto entra por un archivo y no trae ese dato.
    static func desde(cg: CGImage, comoEn original: ImagenPlataforma) -> ImagenPlataforma {
        #if canImport(UIKit)
        return UIImage(cgImage: cg, scale: original.escala, orientation: original.imageOrientation)
        #else
        return desde(cg: cg, escala: original.escala)
        #endif
    }

    /// Una imagen nueva ya derecha: lo que sale de redibujar píxel a píxel, que
    /// se escribe siempre en la orientación natural.
    static func desde(cg: CGImage, escala: CGFloat) -> ImagenPlataforma {
        let e = escala > 0 ? escala : 1
        #if canImport(UIKit)
        return UIImage(cgImage: cg, scale: e, orientation: .up)
        #else
        return NSImage(cgImage: cg, size: NSSize(width: CGFloat(cg.width) / e,
                                                 height: CGFloat(cg.height) / e))
        #endif
    }
}

// MARK: - Colores que cambian con la apariencia

extension Color {

    /// Un color que se resuelve solo según la apariencia del sistema.
    ///
    /// En UIKit se hace con el bloque de `UIColor` y el `userInterfaceStyle`;
    /// en AppKit, con un `NSColor` con nombre que recibe la `NSAppearance` y
    /// tiene que preguntarle cuál de las dos se le parece más —`darkAqua` no
    /// se compara con `==` porque una apariencia real puede ser
    /// `darkAqua.vibrant` o la de alto contraste, y ninguna es igual a la
    /// básica—. `bestMatch(from:)` es lo que resuelve eso bien.
    static func dinamico(claro: UInt32, oscuro: UInt32) -> Color {
        #if canImport(UIKit)
        return Color(UIColor { t in
            UIColor(Color(hex: t.userInterfaceStyle == .dark ? oscuro : claro))
        })
        #else
        return Color(NSColor(name: nil) { ap in
            let esOscuro = ap.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return NSColor(Color(hex: esOscuro ? oscuro : claro))
        })
        #endif
    }

    /// Igual, pero en oscuro deja intacto un color DEL SISTEMA.
    static func dinamico(claro: UInt32, oscuroSistema: ColorPlataforma) -> Color {
        #if canImport(UIKit)
        return Color(UIColor { t in
            t.userInterfaceStyle == .dark ? oscuroSistema : UIColor(Color(hex: claro))
        })
        #else
        return Color(NSColor(name: nil) { ap in
            ap.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                ? oscuroSistema : NSColor(Color(hex: claro))
        })
        #endif
    }
}

// MARK: - Colores semánticos del sistema

extension Color {

    /// Texto secundario del sistema.
    ///
    /// Los dos sistemas tienen el mismo rol con distinto nombre. Se envuelve
    /// aquí en vez de escribir `Color(.secondaryLabel)` suelto, que es UIKit y
    /// no compila en el Mac.
    static var etiquetaSecundaria: Color {
        #if canImport(UIKit)
        return Color(UIColor.secondaryLabel)
        #else
        return Color(NSColor.secondaryLabelColor)
        #endif
    }

    /// El gris de debajo de una lista agrupada: lo que se ve ENTRE las
    /// tarjetas y por eso no puede ser blanco.
    ///
    /// En iOS es `systemGroupedBackground`. En macOS el rol equivalente es
    /// `windowBackgroundColor`, que es el gris sobre el que Ajustes del Mac
    /// apoya sus tarjetas — el mismo papel y la misma relación de contraste
    /// contra el blanco de la tarjeta.
    static var fondoAgrupado: Color {
        #if canImport(UIKit)
        return Color(UIColor.systemGroupedBackground)
        #else
        return Color(NSColor.windowBackgroundColor)
        #endif
    }
}

// MARK: - De qué aparato se trata

/// Para el rastro de auditoría. **Un rastro que miente sobre el aparato no
/// sirve para lo que existe**, que es poder decir desde dónde se tocó el libro.
enum Dispositivo {
    static var nombre: String {
        #if os(macOS)
        return "Mac"
        #else
        return UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
        #endif
    }
}

// MARK: - El logo del banco

/// **El logo del banco conectado, o su inicial.** Plaid da el logo como PNG
/// en base64 y no de todos los bancos (en sandbox, de ninguno); sin logo, la
/// inicial en blanco sobre el color del banco; sin color, en gris, como antes.
/// Lo comparten el iPhone, el iPad y la Mac.
struct LogoBanco: View {
    let conexion: BancoConexionFila
    var lado: CGFloat = 44
    var radio: CGFloat = 11

    var body: some View {
        let forma = RoundedRectangle(cornerRadius: radio, style: .continuous)
        if let imagen = Self.imagen(conexion.logo) {
            Image(plataforma: imagen)
                .resizable().scaledToFit()
                .padding(lado * 0.1)
                .frame(width: lado, height: lado)
                .background(Color.white, in: forma)
                .overlay(forma.strokeBorder(Color.primary.opacity(0.08)))
                .accessibilityHidden(true)
        } else if let fondo = conexion.color.flatMap(Color.init(hexTexto:)) {
            inicial.foregroundStyle(.white)
                .frame(width: lado, height: lado)
                .background(fondo, in: forma)
        } else {
            inicial.foregroundStyle(.secondary)
                .frame(width: lado, height: lado)
                .background(Color.primary.opacity(0.08), in: forma)
        }
    }

    private var inicial: some View {
        Text(String(conexion.institucion.prefix(1)).uppercased())
            .font(.system(size: lado * 0.42, weight: .bold))
            .accessibilityHidden(true)
    }

    /// Decodificar el PNG en cada redibujo sale caro en una lista: se guarda
    /// por texto, que no cambia mientras el banco no cambie de logo.
    @MainActor private static var cache: [String: ImagenPlataforma] = [:]

    @MainActor private static func imagen(_ base64: String?) -> ImagenPlataforma? {
        guard let base64, !base64.isEmpty else { return nil }
        if let hecha = cache[base64] { return hecha }
        guard let datos = Data(base64Encoded: base64), let img = ImagenPlataforma(data: datos) else { return nil }
        cache[base64] = img
        return img
    }
}

// MARK: - Fondos: lo que dibujan igual los tres aparatos

/// **El saldo al cierre de cada mes** (F5 nota 3 y el inspector del Mac, F4
/// nota 7): barras como `MonthlyBarChart`, el mes en curso en verde lleno y los
/// demás atenuados. Un cierre en negativo baja de la línea, en rojo. Los meses
/// que aún no llegan (nil) dejan su hueco sin barra.
struct BarrasCierreFondo: View {
    let meses: [(etiqueta: String, saldo: Centavos?)]
    /// El que va en verde lleno; nil = el último con cifra.
    var actual: Int? = nil
    var alto: CGFloat = 120

    private var resaltado: Int? { actual ?? meses.lastIndex { $0.saldo != nil } }

    var body: some View {
        Chart {
            ForEach(Array(meses.enumerated()), id: \.offset) { i, m in
                BarMark(x: .value("mes", "\(i)·\(m.etiqueta)"),
                        y: .value("saldo", Double(m.saldo ?? 0) / 100))
                    .foregroundStyle(color(i, m.saldo))
                    .cornerRadius(3)
            }
            RuleMark(y: .value("cero", 0)).foregroundStyle(.secondary.opacity(0.3)).lineStyle(StrokeStyle(lineWidth: 0.5))
        }
        .chartXAxis {
            AxisMarks { v in
                AxisValueLabel {
                    if let s = v.as(String.self) { Text(s.split(separator: "·").last.map(String.init) ?? "") }
                }
            }
        }
        .chartYAxis(.hidden)
        .frame(height: alto)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L.t("Saldo al cierre de cada mes", "Balance at each month’s close"))
        .accessibilityValue(meses.compactMap { m in m.saldo.map { "\(m.etiqueta): \(Money.saldo($0))" } }
            .joined(separator: ", "))
    }

    private func color(_ i: Int, _ saldo: Centavos?) -> Color {
        if (saldo ?? 0) < 0 { return Paleta.negativo.opacity(i == resaltado ? 1 : 0.45) }
        return i == resaltado ? Paleta.brand : Paleta.brand.opacity(0.25)
    }
}

/// **El icono del traspaso** (F5 nota 4): flechas en gris dentro de un círculo
/// de borde discontinuo. Nunca verde ni rojo: no es ingreso ni gasto.
struct IconoTraspaso: View {
    var lado: CGFloat = 30

    var body: some View {
        Image(systemName: "arrow.left.arrow.right")
            .font(.system(size: lado * 0.42, weight: .semibold))
            .foregroundStyle(.secondary)
            .frame(width: lado, height: lado)
            .background(Circle().fill(Color.secondary.opacity(0.12)))
            .overlay(Circle().strokeBorder(Color.secondary.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [3, 2])))
            .accessibilityHidden(true)
    }
}

/// Lo que entró y lo que salió de un fondo en el periodo, traspasos incluidos
/// (F4 nota 3): «+$9,850.00 · −$9,209.50». Lo que es cero no se escribe.
func entroYSalio(_ s: SaldoFondo) -> String {
    let entro = s.entradas + max(s.traspasos, 0)
    let salio = s.salidas + max(-s.traspasos, 0)
    return [entro > 0 ? "+" + Money.fmt(entro) : nil, salio > 0 ? "−" + Money.fmt(salio) : nil]
        .compactMap { $0 }.joined(separator: " · ")
}

/// Lo que abre la hoja de traspaso: uno que se edita, o uno nuevo con lo que
/// ya se sabe (el «Hacer traspaso» del aviso trae el destino y la cifra).
struct PedidoTraspaso: Identifiable {
    let id = UUID()
    var original: TraspasoFondo? = nil
    var de: String? = nil
    var a: String? = nil
    var monto: Centavos? = nil
}

/// Un fondo elegido para empujar su detalle. `id` nil es el General.
struct FondoElegido: Hashable { let id: String? }

extension FondosViewModel {
    /// Las barras del año de un fondo, con la inicial de cada mes (iPhone) o
    /// su abreviatura (Mac).
    func barrasDelAnio(fondo: String?, anio: Int, corto: Bool) -> [(etiqueta: String, saldo: Centavos?)] {
        let cierres = cierres(fondo: fondo, anio: anio)
        let f = L.formateador(corto ? "MMMMM" : "MMM")
        return cierres.enumerated().map { i, s in
            let d = Calendar.current.date(from: DateComponents(year: anio, month: i + 1)) ?? Date()
            return (f.string(from: d).replacingOccurrences(of: ".", with: ""), s)
        }
    }

    func barrasUltimosMeses(fondo: String?, _ n: Int = 6) -> [(etiqueta: String, saldo: Centavos?)] {
        let f = L.formateador("MMM")
        return ultimosMeses(fondo: fondo, n).map { (f.string(from: $0.mes).replacingOccurrences(of: ".", with: ""), $0.saldo) }
    }
}

// MARK: - Presupuesto: lo que dibujan igual los tres aparatos

extension EstadoFilaPresupuesto {
    /// Verde va bien, naranja cerca, rojo se pasó; en ingresos, pasar es verde.
    var color: Color {
        switch self {
        case .bien, .porEncima: return Paleta.brand
        case .cerca:            return Paleta.aviso
        case .sePaso:           return Paleta.negativo
        case .sinPresupuesto:   return .secondary
        }
    }
}

extension FilaPresupuesto {
    /// **Lo que dice la fila con palabras** (P1 nota 2): no solo el color.
    var leyenda: String {
        switch estado {
        case .sePaso:
            return presupuestado == 0 ? L.t("Sin presupuesto", "No budget")
                                      : L.t("Se pasó \(Money.fmt(real - presupuestado))", "Over by \(Money.fmt(real - presupuestado))")
        case .porEncima: return L.t("Por encima \(Money.fmt(real - presupuestado))", "Above by \(Money.fmt(real - presupuestado))")
        case .sinPresupuesto: return L.t("Sin presupuesto", "No budget")
        case .bien, .cerca:
            let pct = Int((proporcion * 100).rounded())
            return tipo == .ingreso
                ? L.t("Faltan \(Money.fmt(max(0, diferencia))) · \(pct) %", "\(Money.fmt(max(0, diferencia))) to go · \(pct) %")
                : L.t("Queda \(Money.fmt(max(0, diferencia))) · \(pct) %", "\(Money.fmt(max(0, diferencia))) left · \(pct) %")
        }
    }
}

/// **La barra de una fila** (P1): lo real sobre lo presupuestado, con el
/// color de su estado, y la raya fina de «hoy» cuando la vista la lleva.
struct BarraPresupuesto: View {
    let proporcion: Double
    let estado: EstadoFilaPresupuesto
    var fraccion: Double? = nil
    var alto: CGFloat = 6

    @Environment(\.colorScheme) private var esquema

    /// **Un `Canvas` y no un `GeometryReader`.** Dentro de las celdas de la
    /// tabla del Mac, el `GeometryReader` le devolvía su ancho a la maqueta y
    /// la celda volvía a medirse: un bucle de restricciones que acabó en un
    /// cierre (1-nov). El `Canvas` dibuja con el tamaño que le dan y no opina.
    var body: some View {
        Canvas { ctx, size in
            // La barra al centro; la raya de hoy sobresale 3 pt arriba y abajo.
            let barra = CGRect(x: 0, y: 3, width: size.width, height: size.height - 6)
            let r = barra.height / 2
            ctx.fill(Path(roundedRect: barra, cornerRadius: r), with: .color(Color.secondary.opacity(0.18)))
            let w = barra.width * min(max(proporcion, 0), 1)
            if w > 0 {
                ctx.fill(Path(roundedRect: CGRect(x: 0, y: barra.minY, width: max(w, barra.height), height: barra.height),
                              cornerRadius: r),
                         with: .color(estado.color))
            }
            if let f = fraccion {
                let x = barra.width * min(max(f, 0), 1)
                // Blanca al 60 % en oscuro, visible sobre verde, naranja y rojo (P1 nota 9).
                ctx.fill(Path(CGRect(x: min(max(x - 0.75, 0), size.width - 1.5), y: 0, width: 1.5, height: size.height)),
                         with: .color(esquema == .dark ? Color.white.opacity(0.6) : Color.primary.opacity(0.6)))
            }
        }
        // Mide `alto` para la maqueta; dibuja 3 pt de más por cada lado.
        .frame(height: alto + 6)
        .padding(.vertical, -3)
        .accessibilityElement(children: .ignore)
        .accessibilityValue("\(Int((proporcion * 100).rounded())) %")
    }
}

/// **El mes a mes de una fila** (P2): el presupuesto como barra hueca y lo
/// real llena encima, roja si se pasó.
struct BarrasMesAMes: View {
    let meses: [(mes: Int, presupuestado: Centavos, real: Centavos)]
    let ingreso: Bool
    var alto: CGFloat = 130

    var body: some View {
        let tope = Double(max(1, meses.map { max($0.presupuestado, $0.real) }.max() ?? 1))
        // Sin línea (nada presupuestado en el año) no hay de qué pasarse: la barra
        // va en verde, no en rojo (Iván, 2-nov). Un mes en 0 de una línea
        // repartida a mano sí se pasa si se gastó en él.
        let sinPresupuesto = meses.allSatisfy { $0.presupuestado == 0 }
        HStack(alignment: .bottom, spacing: 6) {
            ForEach(meses, id: \.mes) { m in
                VStack(spacing: 4) {
                    ZStack(alignment: .bottom) {
                        RoundedRectangle(cornerRadius: 3)
                            .strokeBorder(Color.secondary.opacity(0.5), lineWidth: 1)
                            .frame(height: alto * Double(m.presupuestado) / tope)
                        RoundedRectangle(cornerRadius: 3)
                            .fill(!ingreso && !sinPresupuesto && m.real > m.presupuestado ? Paleta.negativo : Paleta.brand)
                            .frame(height: alto * Double(m.real) / tope)
                    }
                    .frame(height: alto, alignment: .bottom)
                    Text(String(L.formateador("MMMMM").string(from: Calendar.current.date(from: DateComponents(year: 2026, month: m.mes)) ?? Date())))
                        .font(.caption2).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L.t("Mes a mes", "Month by month"))
    }
}
