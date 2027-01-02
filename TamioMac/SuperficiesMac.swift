import SwiftUI
import AppKit

/// **Las superficies del Mac, con los valores del handoff.**
///
/// Aquí hubo dos intentos fallidos y conviene dejarlos escritos, porque los
/// dos parecían razonables:
///
/// 1. `.background.secondary` de SwiftUI para las tarjetas. En modo CLARO
///    pinta gris, y el fondo de la ventana es blanco: la tarjeta salía más
///    oscura que su suelo y la jerarquía quedaba del revés.
/// 2. Los colores semánticos del sistema —`controlBackgroundColor` encima,
///    `windowBackgroundColor` debajo—. **En macOS 27 los dos son `#FFFFFF`**,
///    comprobado en el aparato: cambiar uno por otro no cambiaba nada, y por
///    eso la segunda captura se veía igual que la primera.
///
/// La lección es que en este sistema los nombres semánticos ya no separan
/// planos en claro. El handoff no los usa: escribe su paleta, y su jerarquía
/// en claro NO la hace el relleno —sus tarjetas también son blancas— sino un
/// filo de medio punto y una sombra muy corta. En oscuro sí cambia el relleno.
///
/// Se sigue eso, con una diferencia a propósito: el suelo va en `#F6F6F8`
/// —`--surface2` de su propia paleta— en vez de blanco. Con el filo solo, en
/// una pantalla grande y a plena luz, las tarjetas seguían costando de
/// distinguir.
extension Color {
    /// Lo que está ENCIMA. `--surface` del handoff.
    static let tarjeta = Color.dinamico(claro: 0xFFFFFF, oscuro: 0x262629)

    /// El suelo ENTRE tarjetas. `--surface2` en claro, `--content` en oscuro.
    static let suelo = Color.dinamico(claro: 0xF6F6F8, oscuro: 0x1E1E20)

    /// El filo de medio punto. `--sep` del handoff: negro al 10 % en claro,
    /// blanco al 12 % en oscuro.
    static let filo = Color.dinamico(claro: 0x000000, oscuro: 0xFFFFFF)
}

extension View {
    /// **Una tarjeta: relleno, filo y sombra corta.**
    ///
    /// Las tres cosas juntas y en un solo sitio, porque separarlas fue el
    /// error: se cambiaba el relleno creyendo que bastaba, y lo que de verdad
    /// dibuja el borde de una tarjeta en modo claro es el filo.
    func tarjetaMac(_ radio: CGFloat = 14) -> some View {
        self
            .background(Color.tarjeta,
                        in: RoundedRectangle(cornerRadius: radio, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: radio, style: .continuous)
                    .stroke(Color.filo.opacity(0.10), lineWidth: 0.5)
            )
            .shadow(color: .black.opacity(0.05), radius: 1.5, y: 1)
    }
}

// MARK: - El ancla de «Compartir»

/// **Guarda la `NSView` que hay debajo de un botón «Compartir»** para que
/// `NSSharingServicePicker` sepa de dónde colgar su menú. Es una clase y no un
/// valor porque la vista la crea AppKit después de que SwiftUI arme el cuerpo:
/// el botón lee la referencia cuando se pulsa, no cuando se dibuja.
///
/// Estuvo copiada tres veces, `private` en Reportes, Actas y el corte; al
/// tercer uso tocaba sacarla aquí, y aquí está.
final class AnclaCompartir {
    weak var vista: NSView?
}

/// Una `NSView` vacía del tamaño del botón, puesta en su `.background`. No
/// pinta nada ni recibe clics (`hitTest` devuelve nil), así que el botón sigue
/// siendo el que se pulsa.
struct VistaAncla: NSViewRepresentable {
    let ancla: AnclaCompartir

    func makeNSView(context: Context) -> NSView {
        let v = VistaTransparente()
        ancla.vista = v
        return v
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        ancla.vista = nsView
    }

    private final class VistaTransparente: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

// MARK: - Las piezas de las tablas del handoff 9 (8a–8m)

/// Los cuatro tonos de cápsula del handoff: verde cuando está hecho, naranja
/// cuando pide algo, rojo cuando se perdió algo y gris para lo neutro.
enum TonoMac {
    case ok, aviso, neg, neu

    var tinta: Color {
        switch self {
        case .ok:    return Paleta.brand
        case .aviso: return Paleta.aviso
        case .neg:   return Paleta.negativo
        case .neu:   return Color.primary.opacity(0.78)
        }
    }

    var relleno: Color {
        switch self {
        case .ok:    return Paleta.brandFill
        case .aviso: return Paleta.avisoFill
        case .neg:   return Paleta.negativoFill
        case .neu:   return Color.primary.opacity(0.08)
        }
    }

    /// El tono del estado de la app (`Paleta.Estado`): lo informativo y lo
    /// terminal van en gris, como en el handoff.
    init(_ e: Paleta.Estado) {
        switch e {
        case .correcto:  self = .ok
        case .pendiente: self = .aviso
        case .informativo, .terminal: self = .neu
        }
    }
}

/// **Un suelo opaco debajo del relleno, solo en la fila elegida de una `Table`.**
/// Los rellenos son translúcidos: sobre el verde de la selección se perdían
/// ellos y su tinta, y ni el estado ni el icono se veían justo en la fila que
/// se está mirando.
private struct SueloEnFilaElegida<S: Shape>: ViewModifier {
    let forma: S
    /// `.increased` cuando la fila está pintada con el color de la selección.
    /// Con la ventana detrás de otra la fila es gris y no hace falta.
    @Environment(\.backgroundProminence) private var prominencia

    func body(content: Content) -> some View {
        content
            // Con suelo propio ya no está sobre la selección: sin esto
            // `.primary` y `.secondary` salen en blanco, sobre blanco.
            .environment(\.backgroundProminence, .standard)
            .background(prominencia == .increased ? Color(nsColor: .textBackgroundColor) : .clear,
                        in: forma)
    }
}

private extension View {
    func sueloEnFilaElegida<S: Shape>(_ forma: S) -> some View {
        modifier(SueloEnFilaElegida(forma: forma))
    }
}

/// Una cápsula de estado: «Sin depositar», «Contabilizado», «En caja».
struct PildoraMac: View {
    let texto: String
    let tono: TonoMac
    /// La de las tarjetas de la columna maestra, un punto más chica (8h).
    var chica = false
    /// En una columna de ancho fijo, el texto largo se corta con «…» en vez de
    /// montarse en la columna de al lado.
    var cede = false

    var body: some View {
        Text(texto)
            .font(.sistema(size: chica ? 11 : 12, weight: .semibold))
            .foregroundStyle(tono.tinta)
            .lineLimit(1)
            .padding(.horizontal, chica ? 8 : 9).padding(.vertical, chica ? 2 : 3)
            .background(tono.relleno, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .sueloEnFilaElegida(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .fixedSize(horizontal: !cede, vertical: true)
    }
}

/// **El día grande a la izquierda de la fila**: «MIÉ» encima y «7» debajo.
struct DiaMac: View {
    let fecha: Date
    /// Para las fechas guardadas como día de calendario ("2026-10-07"), que se
    /// leen en UTC para no correrlas un día al oeste de Greenwich.
    var enUTC = false

    var body: some View {
        let cal = enUTC ? Fechas.calendarioUTC : Calendar.current
        let f = L.formateador("EEE")
        if enUTC { f.timeZone = TimeZone(identifier: "UTC") }
        return VStack(spacing: 0) {
            Text(f.string(from: fecha).uppercased().replacingOccurrences(of: ".", with: ""))
                .font(.sistema(size: 10, weight: .bold)).kerning(0.3)
                .foregroundStyle(.secondary)
            Text("\(cal.component(.day, from: fecha))")
                .font(.sistema(size: 20, weight: .bold)).monospacedDigit()
        }
        .frame(width: Letra.pt(40))
    }
}

/// El icono de la fila, en su cuadro de color.
struct GlifoMac {
    let simbolo: String
    let tinta: Color
    let relleno: Color

    static let ingreso = GlifoMac(simbolo: "arrow.down", tinta: Paleta.brand, relleno: Paleta.brandFill)
    static let gasto = GlifoMac(simbolo: "arrow.up", tinta: Paleta.negativo, relleno: Paleta.negativoFill)
}

/// **La columna principal**: el icono o las iniciales, el nombre en negrita y
/// el detalle debajo.
struct CeldaPrincipalMac: View {
    var glifo: GlifoMac? = nil
    var iniciales: String? = nil
    var inicialesActivas = false
    let titulo: String
    var detalle: String = ""
    /// El detalle con letra de máquina: es como escribe el banco.
    var detalleMono = false
    /// **El logo del comercio que manda Plaid** (Walmart, E-ZPass), como en
    /// las listas del iPhone y del iPad: va en lugar del glifo cuando la
    /// línea del banco emparejada lo trae. Sin red o sin logo, el glifo.
    var logo: URL? = nil

    var body: some View {
        HStack(spacing: 10) {
            if let logo {
                AsyncImage(url: logo) { fase in
                    if let imagen = fase.image {
                        imagen.resizable().scaledToFit()
                            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    } else {
                        vistaGlifo
                    }
                }
                .frame(width: Letra.pt(30), height: Letra.pt(30))
                .accessibilityHidden(true)
            } else if glifo != nil {
                vistaGlifo
            } else if let ini = iniciales {
                Text(ini)
                    .font(.sistema(size: 12, weight: .bold))
                    .foregroundStyle(inicialesActivas ? Paleta.brand : .secondary)
                    .frame(width: Letra.pt(30), height: Letra.pt(30))
                    .background(inicialesActivas ? Paleta.brandFill : Color.primary.opacity(0.06), in: Circle())
                    .sueloEnFilaElegida(Circle())
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(titulo).font(.sistema(size: 14, weight: .semibold)).lineLimit(1)
                if !detalle.isEmpty {
                    Text(detalle)
                        .font(detalleMono ? .sistema(size: 12, design: .monospaced) : .sistema(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
    }

    @ViewBuilder
    private var vistaGlifo: some View {
        if let g = glifo {
            Image(systemName: g.simbolo)
                .font(.sistema(size: 13, weight: .semibold))
                .foregroundStyle(g.tinta)
                .frame(width: Letra.pt(30), height: Letra.pt(30))
                .background(g.relleno, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .sueloEnFilaElegida(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
    }
}

/// Una de las tarjetas de totales de arriba de la tabla.
struct KPIMac: Identifiable {
    let rotulo: String
    let valor: String
    var color: Color = .primary
    var detalle: String? = nil
    var colorDetalle: Color = .secondary
    /// Los totales que filtran la tabla (8g): el elegido lleva el aro verde.
    var elegido = false
    var accion: (() -> Void)? = nil
    var id: String { rotulo }
}

/// **Arriba de cada tabla, los totales que importan** (handoff 9: «ya no hay
/// filas vacías rayadas: arriba de cada tabla van los totales que importan»).
struct FranjaKPIMac: View {
    let kpis: [KPIMac]
    /// Los rótulos a su ancho entero, para que `ViewThatFits` pase a dos filas
    /// antes que cortarlos (8g, seis totales).
    var enteros = false

    var body: some View {
        HStack(spacing: 10) {
            ForEach(kpis) { k in
                if let accion = k.accion {
                    Button(action: accion) { tarjeta(k) }
                        .buttonStyle(.plain)
                } else {
                    tarjeta(k)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func tarjeta(_ k: KPIMac) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(k.rotulo).font(.sistema(size: 12, weight: .semibold)).foregroundStyle(.secondary)
                .lineLimit(1)
                .fixedSize(horizontal: enteros, vertical: false)
            Text(k.valor)
                .font(.sistema(size: 24, weight: .bold)).kerning(-0.5).monospacedDigit()
                .foregroundStyle(k.color)
                .lineLimit(1).minimumScaleFactor(0.6)
            if let d = k.detalle {
                Text(d).font(.sistema(size: 12)).foregroundStyle(k.colorDetalle).lineLimit(1)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .tarjetaMac(14)
        .overlay {
            if k.elegido {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Paleta.brand, lineWidth: 2)
            }
        }
        .contentShape(Rectangle())
    }
}

extension View {
    /// La tabla dentro de su tarjeta blanca, como en 8a–8m.
    func tablaEnTarjetaMac() -> some View {
        self
            .scrollContentBackground(.hidden)
            .padding(.horizontal, 6).padding(.top, 4).padding(.bottom, 6)
            .tarjetaMac(16)
    }

    /// El margen del contenido de una pantalla de tabla.
    func margenPantallaMac() -> some View {
        self
            .padding(.leading, 22).padding(.trailing, 20)
            .padding(.top, 6).padding(.bottom, 20)
            .background(Color.suelo)
    }
}

/// **Cuánto mide una tabla con sus filas**, para que la tarjeta no se estire
/// hasta abajo con dos movimientos. La cabecera y el margen de `.inset` más
/// cada fila con su separación; medido en la ventana de 1440 (17-oct).
enum AltoTablaMac {
    static func para(filas: Int, alto: CGFloat) -> CGFloat {
        // La cabecera crece con la letra; `alto` ya viene escalado.
        guard filas > 0 else { return Letra.pt(180) }
        return Letra.pt(56) + CGFloat(filas) * (alto + 12)
    }
}

// MARK: - Maestro y detalle (8h, 8i, 8k)

/// **La columna de la izquierda de Actas, Servicios y Cartas**: las pestañas
/// con su cuenta, el rótulo del grupo y las tarjetas, sobre el gris de columna.
struct ColumnaMaestraMac<Pestana: Hashable, Contenido: View>: View {
    let pestanas: [(Pestana, String, Int?)]
    @Binding var pestana: Pestana
    let rotulo: String
    @ViewBuilder let contenido: Contenido

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if pestanas.count > 1 {
                PestanasMac(pestanas: pestanas, pestana: $pestana)
            }
            if !rotulo.isEmpty {
                Text(rotulo)
                    .font(.sistema(size: 12, weight: .bold)).kerning(0.4)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4).padding(.top, 4)
            }
            ScrollView {
                LazyVStack(spacing: 10) { contenido }
                    .padding(3)
            }
            .scrollIndicators(.never)
        }
        .padding(.top, 8).padding(.leading, 18).padding(.trailing, 14)
        .frame(width: Letra.pt(300))
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Paleta.sueloColumna)
        .overlay(alignment: .trailing) {
            Rectangle().fill(Color(nsColor: .separatorColor)).frame(width: 0.5)
        }
    }
}

/// **Las pestañas de la columna maestra, hechas a mano**: el control
/// segmentado del sistema no encoge por debajo de su ancho y empujaba la
/// columna. Estas reparten el ancho y la elegida va en verde, como en el 8h.
struct PestanasMac<Pestana: Hashable>: View {
    let pestanas: [(Pestana, String, Int?)]
    @Binding var pestana: Pestana

    var body: some View {
        HStack(spacing: 2) {
            ForEach(pestanas, id: \.0) { p in
                let on = p.0 == pestana
                Button { pestana = p.0 } label: {
                    HStack(spacing: 4) {
                        Text(p.1)
                        if let n = p.2 { Text("\(n)").fontWeight(.medium).opacity(0.7) }
                    }
                    .font(.sistema(size: 12, weight: .semibold))
                    .lineLimit(1)
                    .foregroundStyle(on ? Color.white : Color.primary)
                    .padding(.vertical, 6).padding(.horizontal, 4)
                    .frame(maxWidth: .infinity)
                    .background(on ? Paleta.brand : Color.clear,
                                in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Color.tarjeta.opacity(0.7), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Color.filo.opacity(0.08), lineWidth: 0.5))
    }
}

/// Una tarjeta de la columna maestra: blanca, y la elegida con el aro verde.
struct TarjetaMaestraMac<Contenido: View>: View {
    let elegida: Bool
    let accion: () -> Void
    @ViewBuilder let contenido: Contenido

    var body: some View {
        Button(action: accion) {
            HStack(alignment: .top, spacing: 12) { contenido }
                .padding(.horizontal, 14).padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .tarjetaMac(14)
                .overlay {
                    if elegida {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(Paleta.brand, lineWidth: 2)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// El día de la tarjeta maestra: como `DiaMac`, en verde si está elegida.
struct DiaMaestroMac: View {
    let clave: String
    var elegida = false

    var body: some View {
        let fecha = Fechas.desdeTexto(clave)
        let f = L.formateador("EEE")
        f.timeZone = TimeZone(identifier: "UTC")
        return VStack(spacing: 0) {
            Text(fecha.map { f.string(from: $0).uppercased().replacingOccurrences(of: ".", with: "") } ?? "—")
                .font(.sistema(size: 10, weight: .bold))
                .foregroundStyle(elegida ? Paleta.brand : .secondary)
            Text(fecha.map { "\(Fechas.calendarioUTC.component(.day, from: $0))" } ?? "")
                .font(.sistema(size: 20, weight: .bold)).monospacedDigit()
        }
        .frame(width: Letra.pt(34))
    }
}

/// El rótulo de la columna maestra: «SEPTIEMBRE 2026» si todo cae en un mes.
enum RotuloMesMac {
    static func de(_ fechas: [String], siVarios: String) -> String {
        let meses = Set(fechas.map { String($0.prefix(7)) })
        guard meses.count == 1, let f = Fechas.desdeTexto(fechas.first) else { return siVarios }
        let x = L.formateador("MMMM yyyy")
        x.timeZone = TimeZone(identifier: "UTC")
        return x.string(from: f).uppercased()
    }
}

/// La cabecera de una tarjeta de documento: el rótulo pequeño en mayúsculas.
struct RotuloMac: View {
    let texto: String
    var body: some View {
        Text(texto)
            .font(.sistema(size: 12, weight: .semibold)).kerning(0.4)
            .foregroundStyle(.secondary)
    }
}

// MARK: - El foco al cerrar un popover

extension View {
    /// **Al cerrarse un popover el foco no salta a «Filtrar».** AppKit le
    /// devuelve la ventana el foco a la primera vista que lo acepta, y en esta
    /// ventana es el campo de `searchable` de la barra: tras guardar un nombre
    /// el cursor parpadeaba en «Filtrar» y lo siguiente que se tecleaba
    /// filtraba la lista. Se suelta el foco si acabó allí; si otra vista lo
    /// tiene, no se toca. Va en el CONTENIDO del popover, que es lo que
    /// desaparece al cerrarse.
    func sueltaElFocoAlCerrar() -> some View {
        onDisappear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                guard let ventana = NSApp.keyWindow,
                      let editor = ventana.firstResponder as? NSText,
                      editor.delegate is NSSearchField else { return }
                ventana.makeFirstResponder(nil)
            }
        }
    }
}

/// **Un texto con color propio dentro de una tabla.** La fila elegida se pinta
/// de verde, y un importe verde encima no se lee: ahí va en blanco, como hace
/// solo el texto que no lleva color.
struct TintaEnFila: ViewModifier {
    let tinta: Color
    @Environment(\.backgroundProminence) private var prominencia

    func body(content: Content) -> some View {
        content.foregroundStyle(prominencia == .increased ? Color.white : tinta)
    }
}
