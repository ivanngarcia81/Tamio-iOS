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
}

/// Una cápsula de estado: «Sin depositar», «Contabilizado», «En caja».
struct PildoraMac: View {
    let texto: String
    let tono: TonoMac

    var body: some View {
        Text(texto)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(tono.tinta)
            .lineLimit(1)
            .padding(.horizontal, 9).padding(.vertical, 3)
            .background(tono.relleno, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .fixedSize()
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
                .font(.system(size: 10, weight: .bold)).kerning(0.3)
                .foregroundStyle(.secondary)
            Text("\(cal.component(.day, from: fecha))")
                .font(.system(size: 20, weight: .bold)).monospacedDigit()
        }
        .frame(width: 40)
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

    var body: some View {
        HStack(spacing: 10) {
            if let g = glifo {
                Image(systemName: g.simbolo)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(g.tinta)
                    .frame(width: 30, height: 30)
                    .background(g.relleno, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            } else if let ini = iniciales {
                Text(ini)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(inicialesActivas ? Paleta.brand : .secondary)
                    .frame(width: 30, height: 30)
                    .background(inicialesActivas ? Paleta.brandFill : Color.primary.opacity(0.06), in: Circle())
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(titulo).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                if !detalle.isEmpty {
                    Text(detalle)
                        .font(detalleMono ? .system(size: 12, design: .monospaced) : .system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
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
    var id: String { rotulo }
}

/// **Arriba de cada tabla, los totales que importan** (handoff 9: «ya no hay
/// filas vacías rayadas: arriba de cada tabla van los totales que importan»).
struct FranjaKPIMac: View {
    let kpis: [KPIMac]

    var body: some View {
        HStack(spacing: 10) {
            ForEach(kpis) { k in
                VStack(alignment: .leading, spacing: 2) {
                    Text(k.rotulo).font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
                        .lineLimit(1)
                    Text(k.valor)
                        .font(.system(size: 24, weight: .bold)).kerning(-0.5).monospacedDigit()
                        .foregroundStyle(k.color)
                        .lineLimit(1).minimumScaleFactor(0.6)
                    if let d = k.detalle {
                        Text(d).font(.system(size: 12)).foregroundStyle(k.colorDetalle).lineLimit(1)
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .tarjetaMac(14)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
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
        guard filas > 0 else { return 180 }
        return 56 + CGFloat(filas) * (alto + 12)
    }
}
