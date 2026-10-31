import SwiftUI

/// **Una fila de formulario que sigue diciendo qué es cuando tiene dato.**
///
/// El primer argumento de `TextField` es el MARCADOR DE POSICIÓN, y un marcador
/// solo se ve con el campo vacío. Usarlo de rótulo —que es como estaban
/// escritos casi todos los formularios de la app— funciona hasta que hay algo
/// escrito: a partir de ahí la fila enseña un valor suelto y no dice de qué es.
/// Al EDITAR un aportante la hoja entera era una columna de "2018",
/// "TOBA880101AB1", "Married", "2016".
///
/// Y no es solo de mirar: medido con XCUITest, esos campos daban la etiqueta de
/// accesibilidad **vacía**, así que VoiceOver leía el valor sin decir de qué
/// campo era. `LabeledContent` arregla las dos cosas a la vez.
///
/// **No vale para todo, y por eso no está aplicada en todas partes.** Se queda
/// el marcador donde el texto no es un rótulo sino una instrucción —"+ Agregar
/// acuerdo", "Buscar por nombre", "Salutation · e.g. To whom it may concern"—,
/// en los editores de varias líneas, cuyo nombre lo dice la cabecera de su
/// sección, y donde el rótulo es tan largo que no cabe a la izquierda de su
/// propio valor en 390 pt.
struct FilaCampo: View {
    let rotulo: String
    @Binding var texto: String

    init(_ rotulo: String, _ texto: Binding<String>) {
        self.rotulo = rotulo
        self._texto = texto
    }

    var body: some View {
        LabeledContent(rotulo) {
            // El marcador va VACÍO: con el rótulo ya a la izquierda, repetirlo
            // aquí lo escribe dos veces en la misma fila mientras el campo esté
            // sin llenar. Se vio en la primera captura, no leyendo el código.
            TextField("", text: $texto)
                .multilineTextAlignment(.trailing)
                .foregroundStyle(.primary)
        }
    }
}

/// Etiqueta redonda con tinte de color ("Diezmo", "Folio 1042", "Sin
/// depositar"). El color solo aparece aquí porque es dato, no decoración.
struct Pill: View {
    let texto: String
    var color: Color = .gray

    var body: some View {
        // Un solo renglón: con letra de accesibilidad se partía con guion
        // («Borra-dor», «Ac-tivo», «Sin deposi-tar»). Si no cabe, encoge.
        Text(texto)
            .font(.caption.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(color)
            .padding(.horizontal, Esp.chip)
            .padding(.vertical, 3)
            .background(color.opacity(0.15), in: Capsule())
    }
}

/// Fila de "campo: valor" del detalle, con un enlace opcional ("Ver ficha").
/// Antes aceptaba un `link:` que pintaba texto con `Paleta.enlace` y NADA
/// más: parecía tocable y no lo era. Se quitó en vez de darle acción para que
/// no vuelva a colarse un falso enlace por copiar esta pieza.
struct FieldRow: View {
    let label: String
    let value: String
    @Environment(\.dynamicTypeSize) private var tamano

    var body: some View {
        // Con letra de accesibilidad el rótulo va encima: en sus 120 pt
        // salía «Telé-fono», «Cate-goría», «Naci-miento».
        if tamano.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 2) {
                Text(label).font(.subheadline).foregroundStyle(.secondary)
                Text(value).font(.subheadline)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 10)
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(label)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(width: 120, alignment: .leading)
                Text(value).font(.subheadline)
                Spacer(minLength: 8)
            }
            .padding(.vertical, 10)
        }
    }
}

/// **Una fila de lista con algo a la derecha (la cifra, la pastilla) que, con
/// letra de accesibilidad, baja a su propio renglón.** En fila, el título se
/// quedaba en «PRUEB…» o «Zell…» y la cifra se partía en «$1,000. / 00»
/// (AX3 en el iPhone 17 Pro Max, 17-oct). Abajo va a la derecha, como en las
/// tarjetas.
struct FilaConCola<Cabeza: View, Cola: View>: View {
    var espacio: CGFloat = 12
    var minimo: CGFloat = 8
    @ViewBuilder let cabeza: Cabeza
    @ViewBuilder let cola: Cola
    @Environment(\.dynamicTypeSize) private var tamano

    var body: some View {
        if tamano.isAccessibilitySize {
            VStack(alignment: .trailing, spacing: 4) {
                cabeza.frame(maxWidth: .infinity, alignment: .leading)
                cola
            }
        } else {
            HStack(spacing: espacio) {
                cabeza
                Spacer(minLength: minimo)
                cola
            }
        }
    }
}

/// Un renglón con la letra normal; con la de accesibilidad, hasta `ax`. Para
/// los títulos de las filas, que con `FilaConCola` ya tienen el ancho entero.
private struct RenglonesSegunLetra: ViewModifier {
    let normal: Int, ax: Int
    @Environment(\.dynamicTypeSize) private var tamano
    func body(content: Content) -> some View {
        content.lineLimit(tamano.isAccessibilitySize ? ax : normal)
    }
}

extension View {
    func renglones(_ normal: Int = 1, ax: Int = 3) -> some View {
        modifier(RenglonesSegunLetra(normal: normal, ax: ax))
    }

    /// **Los controles crecen hasta «Muy grande» y no más** (22-oct). Pestañas,
    /// cápsulas y menús de filtro van de lado a lado en un ancho fijo, y con
    /// la letra de accesibilidad del sistema se cortaban: «Deposita… 3»,
    /// «Trim…», «Todas…». Es el tope de la rejilla de la Agenda y el que ya
    /// pone el sistema a sus barras; lo que se lee —las tarjetas, las fichas—
    /// sigue creciendo entero.
    func topeDeControl() -> some View {
        dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
}

/// Envoltura de tarjeta blanca con borde, para no repetir el fondo redondeado.
struct Tarjeta<Contenido: View>: View {
    @ViewBuilder let contenido: Contenido
    var body: some View {
        contenido
            .padding(Esp.tarjeta)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground),
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color(.separator), lineWidth: 0.75))
    }
}

/// Título de sección en versalitas grises ("RASTRO DE AUDITORÍA").
struct TituloSeccion: View {
    let texto: String
    var body: some View {
        Text(texto)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
    }
}

// MARK: - Mosaicos de hub

/// **Los hubs del iPhone, como la pestaña Explorar de Salud** (handoff
/// «Diseño de página Tesorería», 27-sep, opción 1a de Tesorería y de
/// Secretaría, elegida por Iván). La lista agrupada con placas redondas se
/// parecía a Ajustes; los mosaicos dicen «aquí se entra a trabajar».
///
/// El degradado va de izquierda a derecha, del tono de la placa en claro a uno
/// más luminoso. En oscuro el primer tono es el mismo y el segundo es la placa
/// de oscuro de `Paleta`: es la regla de las dos maquetas oscuras más
/// completas del handoff (Secretaría 2a y Tesorería 1d). La 2a de Tesorería
/// repetía los de claro y además no traía el mosaico del Registro.
struct DegradadoMosaico {
    let claro: (UInt32, UInt32)
    let oscuro: (UInt32, UInt32)

    /// **Una curva que aclara al final, sin meseta.** La primera versión dejaba
    /// la mitad izquierda lisa y empezaba el degradado en el centro, por el
    /// contraste del rótulo (con el degradado de borde a borde el final de
    /// "Transactions" quedaba en 2.75:1; el mínimo para 19 semibold es 3:1).
    /// Pero el cambio de golpe en el centro se veía como una raya: lo vio Iván
    /// en el iPhone el 30-sep. Ahora el tono sigue `t^2.6`: sale oscuro, aclara
    /// sin quiebros y se aclara de verdad solo donde ya no hay rótulo. Medido
    /// donde acaba el rótulo más largo (72 % del ancho): igual o mejor que la
    /// meseta en los seis mosaicos, en claro y en oscuro (peor punto 3.43:1,
    /// Esmeralda en claro).
    func paradas(_ esquema: ColorScheme) -> [Gradient.Stop] {
        let (a, b) = esquema == .dark ? oscuro : claro
        return (0...8).map { i in
            let t = Double(i) / 8
            return .init(color: Self.mezcla(a, b, pow(t, 2.6)), location: t)
        }
    }

    /// Entre dos colores, en sRGB: lo mismo que haría el degradado entre dos
    /// paradas, así que las nueve paradas no cambian el tono, solo la curva.
    private static func mezcla(_ a: UInt32, _ b: UInt32, _ f: Double) -> Color {
        func canal(_ x: UInt32, _ s: UInt32) -> Double { Double((x >> s) & 0xFF) / 255 }
        func m(_ s: UInt32) -> Double { canal(a, s) * (1 - f) + canal(b, s) * f }
        return Color(.sRGB, red: m(16), green: m(8), blue: m(0))
    }

    static let esmeralda = DegradadoMosaico(claro: (0x0B7F59, 0x3CC594), oscuro: (0x0B7F59, 0x10B981))
    static let teal      = DegradadoMosaico(claro: (0x0B7D73, 0x3FC2B5), oscuro: (0x0B7D73, 0x0E9C8F))
    static let naranja   = DegradadoMosaico(claro: (0xB8430C, 0xF08A45), oscuro: (0xA63F0B, 0xD9661F))
    static let cielo     = DegradadoMosaico(claro: (0x0A76A7, 0x45B4E8), oscuro: (0x0A76A7, 0x0EA5E9))
    static let pizarra   = DegradadoMosaico(claro: (0x617087, 0x8F9BB0), oscuro: (0x617087, 0x798DA8))
    static let verde     = DegradadoMosaico(claro: (0x136E44, 0x3FB57A), oscuro: (0x136E44, 0x2FBF71))
    static let azul      = DegradadoMosaico(claro: (0x2563EB, 0x5B8DF5), oscuro: (0x2563EB, 0x4C8DFF))
    static let morado    = DegradadoMosaico(claro: (0x7C3AED, 0xA77BF5), oscuro: (0x7C3AED, 0xA26EFD))
    static let cian      = DegradadoMosaico(claro: (0x047A8F, 0x2DB8CF), oscuro: (0x047A8F, 0x06B6D4))
}

/// Un mosaico: símbolo arriba, nombre abajo, en blanco sobre su degradado. El
/// ancho ocupa las dos columnas y pone el símbolo a la izquierda del nombre.
struct MosaicoHub: View {
    let icono: String
    let titulo: String
    let degradado: DegradadoMosaico
    var badge: Int? = nil
    var ancho = false
    /// El «!» naranja en lugar del número: algo pide que alguien actúe (el
    /// banco que pide volver a entrar), como en la barra lateral del iPad.
    var aviso = false

    @Environment(\.colorScheme) private var esquema

    var body: some View {
        Group {
            if ancho {
                HStack(spacing: 14) {
                    simbolo(32)
                    rotulo
                    Spacer(minLength: 0)
                    insignia
                }
                .padding(.horizontal, 18)
                .frame(maxWidth: .infinity, minHeight: 96)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    simbolo(30)
                    Spacer(minLength: 0)
                    rotulo
                }
                .padding(16)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .frame(minHeight: 132)
                .overlay(alignment: .topTrailing) { insignia.padding(14) }
            }
        }
        .foregroundStyle(.white)
        .background(LinearGradient(stops: degradado.paradas(esquema),
                                   startPoint: .leading, endPoint: .trailing),
                    in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    private func simbolo(_ lado: CGFloat) -> some View {
        Image(systemName: icono)
            .font(.system(size: lado * 0.85, weight: .medium))
            .frame(width: lado, height: lado, alignment: .leading)
            .accessibilityHidden(true)
    }

    private var rotulo: some View {
        Text(titulo)
            .font(.system(size: 19, weight: .semibold))
            .tracking(-0.3)
            .lineLimit(2)
            .minimumScaleFactor(0.8)
            .multilineTextAlignment(.leading)
    }

    /// Blanca con el número en rojo, como en el handoff: el rojo de `badge`
    /// sobre un degradado naranja o morado se perdía, y el blanco no.
    /// `#C62828` sobre blanco da 5.62:1.
    @ViewBuilder
    private var insignia: some View {
        if aviso {
            // `#C2410C` sobre blanco da 5.18:1, igual de legible que el rojo.
            Text("!")
                .font(.system(size: 15, weight: .heavy))
                .foregroundStyle(Color(hex: 0xC2410C))
                .frame(minWidth: 26, minHeight: 26)
                .background(.white, in: Capsule())
                .accessibilityLabel(L.t("Pide atención", "Needs attention"))
        } else if let badge {
            Text("\(badge)")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(Color(hex: 0xC62828))
                .padding(.horizontal, 7)
                .frame(minWidth: 26, minHeight: 26)
                .background(.white, in: Capsule())
        }
    }
}

/// Una entrada de la cuadrícula: el mosaico y adónde lleva.
struct EntradaMosaico: Identifiable {
    let id: String
    let mosaico: MosaicoHub
    let destino: AnyView

    init<D: View>(_ mosaico: MosaicoHub, @ViewBuilder destino: () -> D) {
        id = mosaico.titulo
        self.mosaico = mosaico
        self.destino = AnyView(destino())
    }
}

/// La cuadrícula de dos columnas y, debajo, el mosaico ancho. Las entradas
/// llegan ya filtradas por permisos, así que una fila puede quedar con un
/// solo mosaico: se queda en su media columna, no se estira.
struct CuadriculaMosaicos: View {
    let entradas: [EntradaMosaico]
    var ancha: EntradaMosaico? = nil

    var body: some View {
        Grid(horizontalSpacing: 12, verticalSpacing: 12) {
            ForEach(Array(stride(from: 0, to: entradas.count, by: 2)), id: \.self) { i in
                GridRow {
                    enlace(entradas[i])
                    if i + 1 < entradas.count {
                        enlace(entradas[i + 1])
                    } else {
                        Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                    }
                }
            }
            if let ancha {
                GridRow { enlace(ancha).gridCellColumns(2) }
            }
        }
    }

    private func enlace(_ e: EntradaMosaico) -> some View {
        NavigationLink { e.destino } label: { e.mosaico }
            .buttonStyle(.plain)
    }
}

/// La tarjeta blanca de los hubs: el saldo, el padrón, los compromisos.
struct TarjetaHub<Contenido: View>: View {
    @ViewBuilder let contenido: Contenido

    var body: some View {
        contenido
            .padding(.horizontal, 20)
            .padding(.vertical, 18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground),
                        in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }
}

/// **Las iniciales de una persona en un disco de color.**
///
/// Nueve copias de las mismas cuatro líneas había repartidas por la app, todas
/// con la inicial BLANCA sobre el color pleno del estado: sobre el verde de
/// marca eso da ~2:1, y parecido sobre el naranja y el azul. Aquí el disco va
/// tintado y la inicial en el color pleno —el mismo trato que ya reciben los
/// íconos de categoría de la lista de movimientos—, que sube a ~4:1 y aguanta
/// las dos apariencias con los colores que ya hay.
///
/// El tamaño de letra sale del diámetro: los avatares miden entre 30 y 60 pt
/// según dónde estén y cada copia elegía su fuente a mano.
struct Avatar: View {
    let iniciales: String
    let color: Color
    var lado: CGFloat = 38

    var body: some View {
        Text(iniciales)
            .font(.system(size: lado * 0.36, weight: .bold))
            .foregroundStyle(color)
            .frame(width: lado, height: lado)
            .background(color.opacity(0.25), in: Circle())
    }
}

// MARK: - Previa de documento

private struct AltoHojaKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

private struct AnchoDisponibleKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// **Una hoja de ancho carta enseñada dentro del ancho que haya.**
///
/// Las hojas de los documentos llevan `.frame(width: PDFExport.anchoCarta)`,
/// 612 pt, porque es el papel que van a ocupar. Metidas tal cual en la previa,
/// en un iPhone de ~393 pt se salían por los dos lados: se leía "sia Nueva
/// Vida", "ing report" y "ucía Torres Beltrán". Y como la hoja estiraba a 612
/// la columna entera, el segmentado de periodo que tenía encima quedaba
/// cortado por los dos lados también.
///
/// Se ESCALA en vez de reflowear a propósito: la previa tiene que enseñar el
/// papel que va a salir de la impresora, no una versión adaptada de él. La
/// generación del PDF sigue a 612 pt sin tocar; aquí solo se mira.
///
/// En iPad, donde los 612 pt caben, la escala queda en 1 y no cambia nada.
struct HojaCartaEscalada<Contenido: View>: View {
    @ViewBuilder let contenido: Contenido

    /// Alto natural de la hoja a tamaño real. Hace falta medirlo porque
    /// `scaleEffect` no cambia el espacio que el contenido reserva: sin este
    /// alto la previa dejaría debajo un hueco del tamaño de la hoja sin
    /// escalar.
    @State private var altoHoja: CGFloat = 0
    /// Se arranca en ancho carta para que la primera pasada no dé escala cero
    /// y la hoja parpadee en blanco.
    @State private var anchoDisponible: CGFloat = PDFExport.anchoCarta

    private var escala: CGFloat { min(1, anchoDisponible / PDFExport.anchoCarta) }

    /// **El ancho se mide en una capa que la hoja no toca.**
    ///
    /// Antes el medidor colgaba del mismo `frame` que ya contenía la hoja, y
    /// una hoja de 612 pt no deja a su contenedor medir menos de 612:
    /// `maxWidth: .infinity` da el máximo entre lo propuesto y lo que pide el
    /// hijo. Así que en un iPhone de 393 pt se medían 612, la escala salía 1 y
    /// el bucle se quedaba quieto ahí — el componente existía para arreglar
    /// este fallo exacto y no lo arreglaba.
    ///
    /// Ahora el que mide es un `Color.clear` sin hijos, que sí se conforma con
    /// lo que le proponga el padre, y la hoja va encima en un `overlay`, que no
    /// participa en el layout y por eso no puede volver a empujar la medida.
    var body: some View {
        Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: altoHoja * escala)
            .background(GeometryReader { g in
                Color.clear.preference(key: AnchoDisponibleKey.self, value: g.size.width)
            })
            .overlay(alignment: .top) {
                contenido
                    // **Papel, también en oscuro.** El PDF sale de
                    // `ImageRenderer`, que dibuja en claro sobre el blanco del
                    // papel, y la previa seguía al tema y dejaba ver el fondo
                    // de detrás: en oscuro, una hoja negra con letra blanca que
                    // no se parecía a lo que se imprime (26-sep). El blanco va
                    // solo aquí; la hoja que se exporta no lo lleva.
                    .environment(\.colorScheme, .light)
                    .background(Color.white)
                    // **La hoja se dibuja a su alto natural, pase lo que pase.**
                    //
                    // `altoHoja` arranca en 0, así que en la primera pasada el
                    // contenido se mide dentro de una caja de alto cero: un
                    // párrafo que necesita dos renglones se conforma con uno y
                    // se recorta con puntos suspensivos, y el alto que se
                    // publica es el del párrafo YA recortado. El bucle converge
                    // ahí y la hoja se queda así.
                    //
                    // Se veía en la constancia anual: "This certifies that the
                    // person named above made the following voluntary co…" en
                    // el documento que se le entrega a quien aporta. Con
                    // `fixedSize` vertical el texto pide su alto de verdad y la
                    // medida sale de una hoja entera.
                    .fixedSize(horizontal: false, vertical: true)
                    // La medida del alto se toma ANTES de escalar y las escalas
                    // se aplican después: así ninguna de las dos depende de la
                    // otra y el layout converge en vez de ciclar.
                    .background(GeometryReader { g in
                        Color.clear.preference(key: AltoHojaKey.self, value: g.size.height)
                    })
                    .scaleEffect(escala, anchor: .top)
                    // `alignment: .top`, y no es un detalle: `scaleEffect` no
                    // cambia el tamaño que el contenido ocupa en el layout, así
                    // que este frame recorta una caja más baja alrededor de un
                    // bloque que sigue midiendo el alto sin escalar. Centrado
                    // —lo que hace por omisión— el dibujo se sube media hoja y
                    // la previa arranca por la mitad del documento. Con escala
                    // 1 no se nota, que es por lo que en iPad nunca se vio.
                    .frame(width: PDFExport.anchoCarta * escala,
                           height: altoHoja * escala, alignment: .top)
            }
            .onPreferenceChange(AltoHojaKey.self) { altoHoja = $0 }
            .onPreferenceChange(AnchoDisponibleKey.self) { anchoDisponible = $0 }
    }
}

/// **La barra inferior del teléfono**: una acción a la izquierda, un resumen en
/// cápsula de glass a la derecha.
///
/// **Por qué es un componente.** Estaba escrita dos veces, en `MovimientosView`
/// y en `MiembrosView`, con el mismo `HStack`, los mismos `Esp.hueco` /
/// `Esp.chip` / `Esp.pantalla` y el mismo `glassEffect`. Dos copias todavía se
/// sostienen; con Depósitos serían tres, y a partir de ahí las barras empiezan
/// a separarse una de otra sin que nadie lo decida — que es exactamente cómo
/// aparecieron los quince espaciados y los siete anchos de columna que ya
/// hicieron falta unificar.
///
/// **Va con `safeAreaInset` y no con `ToolbarItem(placement: .bottomBar)`**,
/// que sería lo natural, por una razón medida en pantalla: dentro del `TabView`
/// de iPhone la barra inferior del sistema queda DEBAJO de la barra de pestañas
/// flotante de iOS 26 y no se ve ninguna de las dos. Con `safeAreaInset` se
/// apila por encima. Esa llamada la hace cada pantalla; aquí vive la forma.
///
/// **A la izquierda va la acción, no la lupa.** La lupa la genera `.searchable`
/// y la coloca el sistema arriba; una pantalla sin buscador —Depósitos— no
/// tiene nada que poner ahí salvo su propia acción.
struct BarraInferior<Lider: View, Resumen: View>: View {
    private let lider: Lider
    private let resumen: Resumen
    /// Un resumen vacío no debe dejar una cápsula de glass flotando sola.
    private let conResumen: Bool

    init(@ViewBuilder lider: () -> Lider,
         @ViewBuilder resumen: () -> Resumen) {
        self.lider = lider()
        self.resumen = resumen()
        self.conResumen = true
    }

    var body: some View {
        HStack(spacing: Esp.hueco) {
            lider
            Spacer(minLength: Esp.hueco)
            if conResumen {
                // Cápsula de material, pero SIN estilo de botón: el resumen
                // informa y no se toca, y darle apariencia de control mentiría
                // sobre eso. El material está para que las filas se difuminen
                // por debajo al desplazarse.
                resumen
                    .padding(.horizontal, Esp.chip)
                    .padding(.vertical, 8)
                    .glassEffect(.regular, in: .capsule)
            }
        }
        .padding(.horizontal, Esp.pantalla)
        .padding(.bottom, Esp.hueco)
    }
}

extension BarraInferior where Resumen == EmptyView {
    /// Barra con acción y sin resumen.
    init(@ViewBuilder lider: () -> Lider) {
        self.init(lider: lider, resumen: { EmptyView() }, conResumen: false)
    }
}

extension BarraInferior {
    fileprivate init(@ViewBuilder lider: () -> Lider,
                     @ViewBuilder resumen: () -> Resumen,
                     conResumen: Bool) {
        self.lider = lider()
        self.resumen = resumen()
        self.conResumen = conResumen
    }
}

extension View {
    /// El fondo de una tarjeta de plantilla (Cartas) o de reporte: el color
    /// propio de la tarjeta entrando por la esquina de arriba y disolviéndose
    /// hacia la de abajo.
    ///
    /// **El 8 % no es un número suelto: va por debajo del 15 % de la placa del
    /// icono**, y esa diferencia es la que mantiene al icono como lo más
    /// marcado de la tarjeta. Subirlo iguala los dos y el icono deja de
    /// destacar sobre su propio fondo; bajarlo de ahí desaparece en oscuro,
    /// donde cualquier tinte por debajo del 10 % se traga. Elegido por Iván
    /// sobre una escala de cinco, en claro y en oscuro.
    ///
    /// El degradado es el tono que la tarjeta YA tiene, no una decoración
    /// aparte: refuerza lo que el icono dice en vez de añadir un color nuevo
    /// que no signifique nada.
    func fondoDeTarjeta(_ tono: Color, radio: CGFloat = 28) -> some View {
        background {
            let forma = RoundedRectangle(cornerRadius: radio, style: .continuous)
            forma
                .fill(Color(.secondarySystemGroupedBackground))
                .overlay {
                    LinearGradient(colors: [tono.opacity(0.08), .clear],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                }
                .clipShape(forma)
        }
    }
}

/// **El hundido de una tarjeta que se toca, en un estilo y no en cada vista.**
///
/// Las tarjetas grandes —las plantillas de Cartas, y las de Reportes— se hunden
/// un poco mientras las tienes apretadas. Sin eso la tarjeta no contesta al
/// dedo hasta que aparece la pantalla siguiente, y medio segundo de nada se lee
/// como que el toque no ha entrado.
///
/// Estaba resuelto a mano en la vista: un `@State` con el id de la pulsada, un
/// `onPressingChanged` para moverlo y un `.scaleEffect` leyéndolo. Tres piezas
/// para algo que un `ButtonStyle` ya sabe: `configuration.isPressed`. Al
/// pasarlo aquí, la vista deja de llevar estado que no es suyo y el hundido
/// sale igual en todas las tarjetas.
/// **`hunde: false` para quien ya tiene su propia animación.** Las tarjetas de
/// Reportes llevan `contextMenu`, que trae su vibración y su forma de levantar
/// la tarjeta; añadirles el hundido sería una segunda animación peleando con la
/// del sistema. Necesitan el `Button` —por el toque y por VoiceOver— pero no el
/// efecto, y un `.plain` no vale porque pinta su propio apagado al apretar.
struct TarjetaPulsable: ButtonStyle {
    var hunde = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(hunde && configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == TarjetaPulsable {
    static var tarjeta: TarjetaPulsable { TarjetaPulsable() }
    static func tarjeta(hunde: Bool) -> TarjetaPulsable { TarjetaPulsable(hunde: hunde) }
}

/// **El aviso de lo que falta para poder guardar.**
///
/// Nace de algo que dijo Iván usando la app: *"a veces uno le quiere dar save y
/// no salva porque quedan cosas incompletas… uno tiene que estar adivinando qué
/// hace falta"*. De veinte formularios con el botón de guardar apagado, solo uno
/// decía por qué.
///
/// La forma la decidió antes esta misma app, en la configuración inicial: **no
/// se maquilla el botón apagado, se quita el motivo de apagarlo**. El botón
/// responde siempre; si falta algo, lo DICE en rojo y lleva el foco al campo.
/// Una cápsula que parece botón y no responde promete algo que no cumple.
///
/// Se pasa la lista de lo que falta, ya nombrado como el usuario lo ve en la
/// pantalla —"Importe", "Categoría"—, no el nombre de la variable.
struct AvisoFaltan: View {
    let faltan: [String]

    var body: some View {
        if !faltan.isEmpty {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "exclamationmark.circle.fill")
                    .font(.caption)
                Text(texto)
                    .font(.footnote)
                    .fixedSize(horizontal: false, vertical: true)
            }
            // `Paleta.negativo`, que desde el 17-sep pasa el 4.5:1 en claro.
            .foregroundStyle(Paleta.negativo)
            .accessibilityElement(children: .combine)
        }
    }

    /// "Falta el Importe" · "Faltan Importe y Categoría" · "Faltan A, B y C".
    private var texto: String {
        if faltan.count == 1 {
            return L.t("Falta \(faltan[0])", "\(faltan[0]) is missing")
        }
        let todos = faltan.dropLast().joined(separator: ", ")
        let ultimo = faltan[faltan.count - 1]
        return L.t("Faltan \(todos) y \(ultimo)", "\(todos) and \(ultimo) are missing")
    }
}

extension View {
    /// **El aviso de lo que falta, en una línea por formulario.**
    ///
    /// Va colgado de una `safeAreaBar` para que salga siempre en el mismo sitio
    /// —pegado abajo, sobre el teclado si lo hay— independientemente de si el
    /// formulario es un `Form`, una `List` o un `ScrollView`. Con veinte
    /// pantallas que arreglar, lo que no puede pasar es que el aviso aparezca en
    /// un sitio distinto en cada una.
    ///
    /// Lleva su propio `.glassEffect`: una `safeAreaBar` no pinta nada, y esto
    /// es texto desnudo (ver la nota de los pies de columna del 16-sep). Y se
    /// colapsa a cero cuando no hay nada que decir.
    func avisoDeFaltantes(_ faltan: [String], visible: Bool) -> some View {
        safeAreaBar(edge: .bottom, spacing: 0) {
            if visible && !faltan.isEmpty {
                AvisoFaltan(faltan: faltan)
                    .padding(.horizontal, Esp.pantalla)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .glassEffect(.regular, in: .capsule)
                    .padding(.horizontal, Esp.chip)
                    .padding(.bottom, 6)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }
}

/// **Los puntos de página de un carrusel, con el `UIPageControl` de UIKit.**
///
/// SwiftUI no tiene un control de página suelto: `TabView(.page)` trae el suyo,
/// pero exige que el carrusel SEA un `TabView`, y el de Cartas es un
/// `ScrollView` horizontal con `scrollTargetBehavior`, que es lo que le da el
/// encaje y el asomo de la vecina.
///
/// A mano tampoco sale: dieciséis círculos de 7 pt con su área tocable de 28 no
/// caben en un teléfono, y esa es la razón por la que Cartas enseñaba un
/// "1 / 16" en su lugar. `UIPageControl` resuelve las dos cosas de fábrica:
///
/// - **Con muchas páginas encoge los puntos de los extremos** en vez de
///   desbordarse, que es exactamente lo que hace la galería de widgets de iOS.
/// - **Es `adjustable` para VoiceOver** —dice "página 1 de 16" y se cambia
///   deslizando arriba y abajo—, que es el atajo que se perdió al quitar las
///   flechas del carrusel.
///
/// `hidesForSinglePage` va encendido: con una sola plantilla el control no dice
/// nada que la pantalla no diga ya.
struct PuntosDePagina: UIViewRepresentable {
    let total: Int
    @Binding var actual: Int
    var tinte: Color = Paleta.brand

    func makeUIView(context: Context) -> UIPageControl {
        let control = UIPageControl()
        control.hidesForSinglePage = true
        control.addTarget(context.coordinator,
                          action: #selector(Coordinador.cambio(_:)),
                          for: .valueChanged)
        return control
    }

    func updateUIView(_ control: UIPageControl, context: Context) {
        context.coordinator.alCambiar = { actual = $0 }
        control.numberOfPages = total
        // Solo si cambió: escribirlo en cada pasada corta la animación del
        // propio control mientras el dedo arrastra.
        if control.currentPage != actual { control.currentPage = actual }
        control.currentPageIndicatorTintColor = UIColor(tinte)
        control.pageIndicatorTintColor = UIColor(Color(.tertiaryLabel))
    }

    func makeCoordinator() -> Coordinador { Coordinador() }

    final class Coordinador {
        var alCambiar: (Int) -> Void = { _ in }
        @objc func cambio(_ control: UIPageControl) { alCambiar(control.currentPage) }
    }
}

extension View {
    /// **La sombra que hace flotar la tarjeta.** Una sola para Reportes y
    /// Cartas, porque las dos pantallas se separaban con cada retoque.
    ///
    /// La versión anterior —0.16/6/3 + 0.20/26/14— se calibró contra la
    /// galería de widgets: 47.5 % de caída de luminancia bajo el borde contra
    /// su 47.1 %. Iván la quiso más densa aún, "para que parezca flotando", y
    /// señaló que en la galería la tarjeta va inclinada y la sombra es lo que
    /// da el brillo a los bordes. La corta define el borde; la larga hace la
    /// profundidad. Las cifras nuevas se miden después, no se deducen: el
    /// alcance de un desenfoque no sale de `radius + y` (ya falló dos veces).
    ///
    /// Segunda vuelta de densidad (0.22 + 0.40), pedida al elegir el cristal
    /// para Cartas: "sombras más oscuras". Va en las dos pantallas porque es
    /// la misma pieza; si Reportes quedara pesada, se separa.
    func sombraFlotante() -> some View {
        self
            .shadow(color: .black.opacity(0.22), radius: 8, y: 4)
            .shadow(color: .black.opacity(0.40), radius: 34, y: 20)
    }
}


// MARK: - Tarjeta de lista del teléfono

/// **La tarjeta grande de las cuatro listas del teléfono**: Ingresos, Gastos,
/// Aportantes y Membresía (handoff «Rediseño tarjetas tesorería iOS», 13-oct).
/// Arriba la fecha y el estado en cápsula sólida, en medio el nombre y la cifra
/// en grande, y abajo una franja con tres datos.
///
/// **Solo en el teléfono.** En la columna del iPad (320 pt) no cabe: el
/// nombre y la cifra a 22 pt se pisaban. El iPad sigue con la fila de siempre
/// hasta que llegue su diseño.
///
/// **22 pt y no los 27 de la segunda vuelta del diseño.** Medido sobre los
/// 370 pt de la tarjeta: a 27, «+$19,600.00» se come 165 pt y a «Lucía
/// Torres Beltrán» le quedan ~100, así que el nombre se partía en tres
/// renglones y descuadraba la fila. A 22 caben los dos. Decidido con Iván.
///
/// Todo va con los estilos de texto del sistema y no con puntos fijos, para
/// que con la letra grande de accesibilidad crezca todo junto y no se
/// descuadre: el nombre y la cifra son `.title2`.
struct TarjetaLista<Icono: View, Acciones: View>: View {
    let cabecera: String
    var capsulas: [CapsulaTarjeta] = []
    let icono: Icono
    let titulo: String
    var detalle: String? = nil
    var cifra: String? = nil
    var colorCifra: Color = .primary
    var pieCifra: String? = nil
    let franja: [DatoFranja]
    var tono: TonoFranja = .gris
    /// **Tope de renglones del nombre, y la cifra siempre al lado.** Para el
    /// banco: «Zelle W/D Ivan Garcia 5Bp1Ookhd» pedía tres renglones junto a
    /// la cifra, así que la cifra bajaba y no quedaba en la línea del nombre
    /// (Iván, 13-oct). Ahí la cola es una referencia que no se lee; entera
    /// está en el detalle. Con letra de accesibilidad no aplica.
    var renglonesTitulo: Int? = nil
    @ViewBuilder var acciones: () -> Acciones

    @Environment(\.colorScheme) private var esquema
    @Environment(\.dynamicTypeSize) private var tamano

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                cabeceraVista
                let tope = tamano.isAccessibilitySize ? nil : renglonesTitulo
                CuerpoTarjeta(conDetalle: detalle != nil, conCifra: cifra != nil, cifraAlLado: tope != nil) {
                    icono
                    Text(titulo)
                        .font(.title2.bold())
                        .foregroundStyle(.primary)
                        .lineLimit(tope)
                    if let detalle {
                        Text(detalle)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            // Con letra de accesibilidad un renglón no da ni
                            // para «Miembro desde 2018».
                            .lineLimit(tamano.isAccessibilitySize ? 2 : 1)
                    }
                    if let cifra { cifraVista(cifra) }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 16)
            franjaVista
        }
        .background(Paleta.superficieFila)
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        // Dos capas (Iván, 13-oct: la del 6 % no se veía): una corta que
        // marca el canto y otra amplia que levanta la tarjeta del suelo. En
        // oscuro no hay sombra: contra el negro no se ve y solo ensucia el
        // canto; la tarjeta ya se separa del suelo por su gris.
        .shadow(color: .black.opacity(esquema == .dark ? 0 : 0.08), radius: 2, y: 1)
        .shadow(color: .black.opacity(esquema == .dark ? 0 : 0.12), radius: 14, y: 7)
    }

    // MARK: Cabecera

    /// Fecha y cápsulas a la izquierda, el ⋯ siempre arriba a la derecha.
    /// **Las cápsulas no se parten**: si no caben junto a la fecha bajan de
    /// renglón, y si tampoco caben juntas, una debajo de otra.
    private var cabeceraVista: some View {
        HStack(alignment: .top, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { textoCabecera; filaCapsulas }
                VStack(alignment: .leading, spacing: 6) { textoCabecera; filaCapsulas }
                VStack(alignment: .leading, spacing: 6) {
                    textoCabecera
                    ForEach(capsulas, id: \.self) { capsula($0) }
                }
            }
            .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
            .accessibilityElement(children: .combine)
            menu
        }
    }

    private var textoCabecera: some View {
        Text(cabecera)
            .font(.headline)
            .foregroundStyle(.primary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var filaCapsulas: some View {
        HStack(spacing: 6) { ForEach(capsulas, id: \.self) { capsula($0) } }
    }

    private func capsula(_ c: CapsulaTarjeta) -> some View {
        Text(c.texto)
            .font(.footnote.bold())
            .lineLimit(1)
            .foregroundStyle(Paleta.sobre(c.color, esquema))
            .padding(.horizontal, 9).padding(.vertical, 4)
            .background(c.color, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .fixedSize()
    }

    /// El ⋯ en vertical, como en el diseño. 44 pt de toque aunque el dibujo
    /// sea pequeño: es lo mínimo que pide Apple para un dedo.
    private var menu: some View {
        Menu { acciones() } label: {
            Image(systemName: "ellipsis")
                .rotationEffect(.degrees(90))
                .font(.body.weight(.bold))
                .foregroundStyle(Color.etiquetaSecundaria)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        // Sin esto el ⋯ toma el verde de la app: es un control secundario y
        // en verde competía con la cifra, que es lo que lleva el color.
        .buttonStyle(.plain)
        .padding(.top, -8).padding(.trailing, -12).padding(.bottom, -8)
        .accessibilityLabel(L.t("Más acciones", "More actions"))
    }

    // MARK: Cifra

    /// **Una cifra no se parte ni se recorta** (§4): un renglón y, si no
    /// cabe, se encoge.
    private func cifraVista(_ cifra: String) -> some View {
        VStack(alignment: .trailing, spacing: 1) {
            Text(cifra)
                .font(.title2.bold())
                .monospacedDigit()
                .foregroundStyle(colorCifra)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            if let pieCifra {
                Text(pieCifra)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }

    // MARK: Franja

    @ViewBuilder
    private var franjaVista: some View {
        let c = coloresFranja
        Group {
            // Con la letra de accesibilidad los tres datos no caben en fila:
            // van uno por renglón, rótulo a la izquierda y valor a la derecha.
            if tamano.isAccessibilitySize {
                VStack(spacing: 0) {
                    ForEach(Array(franja.enumerated()), id: \.offset) { i, d in
                        if i > 0 { Rectangle().fill(c.raya).frame(height: 1) }
                        // Al lado del rótulo si cabe entero; si no, debajo y
                        // en un renglón. A la derecha se partía a media
                        // palabra: «Transferen-/cia», y un correo en «Hizo»
                        // en trozos (22-oct).
                        ViewThatFits(in: .horizontal) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(d.rotulo).font(.callout.weight(.semibold)).foregroundStyle(c.rotulo)
                                Spacer(minLength: 12)
                                Text(d.valor).font(.body.bold()).foregroundStyle(.primary)
                                    .lineLimit(1).fixedSize()
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(d.rotulo).font(.callout.weight(.semibold)).foregroundStyle(c.rotulo)
                                Text(d.valor).font(.body.bold()).foregroundStyle(.primary)
                                    .lineLimit(1).minimumScaleFactor(0.6)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.vertical, 10)
                    }
                }
                .padding(.vertical, 4)
            } else {
                // Primero cada columna a su medida, que es lo que dibuja el
                // diseño y lo que deja «Transferencia» entera. Si no cabe
                // —«Transferencia SPEI», «Promedio por aporte»—, tres columnas
                // iguales donde el rótulo y el valor bajan de renglón por sus
                // espacios en vez de cortarse.
                // **Cuatro datos, dos por fila** (Por revisar con fondos, F3
                // nota 3): cuatro columnas no caben en un teléfono.
                if franja.count == 4 {
                    VStack(spacing: 10) {
                        filaFranja(Array(franja.prefix(2)), ajustada: false)
                        Rectangle().fill(c.raya).frame(height: 1)
                        filaFranja(Array(franja.suffix(2)), ajustada: false)
                    }
                    .padding(.vertical, 12)
                } else {
                    ViewThatFits(in: .horizontal) {
                        filaFranja(franja, ajustada: true)
                        filaFranja(franja, ajustada: false)
                    }
                    .padding(.vertical, 12)
                }
            }
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity)
        .background(c.fondo)
        .accessibilityElement(children: .combine)
    }

    /// **Alineados por el valor, no por el rótulo.** «Faltas seguidas» o
    /// «Promedio por aporte» ocupan dos renglones, y arriba alineados dejaban
    /// su valor más abajo que los otros.
    private func filaFranja(_ datos: [DatoFranja], ajustada: Bool) -> some View {
        let c = coloresFranja
        return HStack(alignment: .lastTextBaseline, spacing: ajustada ? 0 : 12) {
            ForEach(Array(datos.enumerated()), id: \.offset) { i, d in
                if i > 0 {
                    if ajustada { Spacer(minLength: 10) }
                    Rectangle().fill(c.raya).frame(width: 1, height: 36)
                        .alignmentGuide(.lastTextBaseline) { $0[.bottom] }
                    if ajustada { Spacer(minLength: 10) }
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(d.rotulo)
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(c.rotulo)
                        .fixedSize(horizontal: ajustada, vertical: true)
                    Text(d.valor)
                        .font(.body.bold())
                        .foregroundStyle(.primary)
                        .lineLimit(ajustada ? 1 : 2)
                        .fixedSize(horizontal: ajustada, vertical: true)
                }
                .frame(maxWidth: ajustada ? nil : .infinity, alignment: .leading)
            }
        }
    }

    /// **En claro, la franja va casi al doble que los `…Fill`** (Iván, 13-oct:
    /// en su teléfono el 12–15 % del diseño se perdía contra el blanco). Es el
    /// mismo tono del relleno con su alpha propio, no `.opacity()` sobre el
    /// asset. En oscuro se quedan los rellenos del catálogo: ya van al doble y,
    /// más fuertes, el rótulo naranja baja de 4,5:1.
    private var coloresFranja: (fondo: Color, rotulo: Color, raya: Color) {
        let oscuro = esquema == .dark
        switch tono {
        case .gris:
            // El `systemFill` (20 %) quedaba casi del gris del fondo de la
            // lista y, como la franja es el borde de abajo de la tarjeta, la
            // tarjeta parecía no terminar (Iván, 13-oct). Al 30 % se separa.
            return (oscuro ? Color(.tertiarySystemFill) : Color(hex: 0x787880).opacity(0.30),
                    oscuro ? .secondary : .etiquetaSecundariaFuerte, Color(.separator))
        case .aviso:
            return (oscuro ? Paleta.avisoFill : Color(hex: 0xEA580C).opacity(0.26),
                    Paleta.aviso, Paleta.avisoStroke)
        case .verde:
            return (oscuro ? Paleta.brandFill : Color(hex: 0x157A4B).opacity(0.22),
                    Paleta.brand, Paleta.brandStroke)
        case .azul:
            // El rótulo, un azul más hondo que `traspaso` en claro: el de la
            // paleta sobre su propio relleno al 16 % se quedaba en 4,2:1.
            return (oscuro ? Paleta.traspaso.opacity(0.24) : Color(hex: 0x2563EB).opacity(0.16),
                    oscuro ? Paleta.traspaso : Color(hex: 0x1D4ED8), Paleta.traspaso.opacity(0.4))
        case .rojo:
            return (oscuro ? Paleta.negativoFill : Color(hex: 0xDC2626).opacity(0.22),
                    Paleta.negativo, Paleta.negativo.opacity(0.4))
        }
    }
}

/// El color de la franja. **Lo pone la cápsula que manda**, no cada pantalla
/// por su cuenta: rojo si no subió, naranja si pide algo, verde si ya está en
/// el banco, gris si no hay nada que hacer. Azul, lo del banco que no es de
/// los libros: un traspaso, el pago de la tarjeta.
enum TonoFranja { case gris, aviso, verde, rojo, azul }

/// Una cápsula de estado de la tarjeta: relleno sólido y el texto encima que
/// más contrasta (`Paleta.sobre`).
struct CapsulaTarjeta: Hashable {
    let texto: String
    let color: Color

    /// El gris de lo que ya terminó (una baja, un traslado cerrado) como
    /// relleno. `etiquetaSecundaria` es un gris con transparencia y el texto
    /// encima no se podía calcular bien; este es sólido.
    static let grisTerminal: Color = .dinamico(claro: 0x636366, oscuro: 0xAEAEB2)
}

/// Uno de los tres datos de la franja: «Folio: 84».
struct DatoFranja: Hashable {
    let rotulo: String
    let valor: String
}

/// **El icono, el nombre y la cifra**, con una regla que un `HStack` no sabe
/// cumplir: el nombre puede ocupar DOS renglones junto a la cifra; si
/// necesitara tres, la cifra baja al renglón de abajo, alineada a la derecha.
///
/// `ViewThatFits` no sirve aquí: compara el ancho IDEAL, que es el del nombre
/// en un solo renglón, así que mandaba la cifra abajo en cuanto el nombre
/// tenía que partirse, aunque partido en dos cupiera de sobra.
///
/// Hijos, en orden: icono, título, detalle (si `conDetalle`) y cifra (si
/// `conCifra`).
private struct CuerpoTarjeta: Layout {
    let conDetalle: Bool
    let conCifra: Bool
    /// El nombre ya tiene tope de renglones: la cifra no baja por su alto.
    var cifraAlLado = false
    private let hueco: CGFloat = 12
    private let huecoTexto: CGFloat = 2
    private let huecoCifraAbajo: CGFloat = 6

    private struct Medida {
        var alLado: Bool
        var icono: CGSize
        var anchoTexto: CGFloat
        var titulo: CGFloat
        var detalle: CGFloat
        var bloqueTexto: CGFloat
        var cifra: CGSize
        var alto: CGFloat
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let ancho = proposal.width ?? 360
        return CGSize(width: ancho, height: medir(ancho, subviews).alto)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let m = medir(bounds.width, subviews)
        let cuerpoAlto = m.alLado ? m.alto : m.alto - huecoCifraAbajo - m.cifra.height
        // El icono va centrado con el texto mientras el texto no sea más alto
        // que él; si lo es (nombre en dos renglones), se queda arriba.
        let yIcono = m.bloqueTexto > m.icono.height ? 0 : (cuerpoAlto - m.icono.height) / 2
        subviews[0].place(at: CGPoint(x: bounds.minX, y: bounds.minY + yIcono),
                          proposal: ProposedViewSize(m.icono))
        let xTexto = bounds.minX + m.icono.width + hueco
        var y = bounds.minY + max(0, (cuerpoAlto - m.bloqueTexto) / 2)
        subviews[1].place(at: CGPoint(x: xTexto, y: y),
                          proposal: ProposedViewSize(width: m.anchoTexto, height: m.titulo))
        y += m.titulo + huecoTexto
        if conDetalle {
            subviews[2].place(at: CGPoint(x: xTexto, y: y),
                              proposal: ProposedViewSize(width: m.anchoTexto, height: m.detalle))
        }
        if conCifra, let cifra = subviews.last {
            let yCifra = m.alLado ? (m.alto - m.cifra.height) / 2 : cuerpoAlto + huecoCifraAbajo
            cifra.place(at: CGPoint(x: bounds.maxX - m.cifra.width, y: bounds.minY + yCifra),
                        proposal: ProposedViewSize(m.cifra))
        }
    }

    private func medir(_ ancho: CGFloat, _ s: Subviews) -> Medida {
        let icono = s[0].sizeThatFits(.unspecified)
        let titulo = s[1]
        let detalle: LayoutSubview? = conDetalle ? s[2] : nil
        let anchoSinCifra = max(0, ancho - icono.width - hueco)
        var cifra = CGSize.zero
        var alLado = true
        var anchoTexto = anchoSinCifra
        if conCifra, let vista = s.last {
            let ideal = vista.sizeThatFits(.unspecified)
            // La cifra nunca más ancha que la tarjeta: ahí se encoge sola.
            cifra = vista.sizeThatFits(ProposedViewSize(width: min(ideal.width, ancho), height: nil))
            let anchoAlLado = anchoSinCifra - cifra.width - hueco
            let renglon = titulo.sizeThatFits(.unspecified).height
            let altoAlLado = titulo.sizeThatFits(ProposedViewSize(width: max(1, anchoAlLado), height: nil)).height
            // Medio renglón de holgura: dos renglones no miden exactamente el
            // doble de uno, y con `+ 1` se iba la cifra abajo con nombres que
            // sí cabían en dos.
            // **Y un ancho que crezca con la letra.** Con 60 pt fijos, en AX3
            // «Pruebas» cabía en dos renglones… partido en «Prue-bas», y el
            // detalle quedaba en «Corte de de…» (15-oct). Tres renglones y
            // medio de alto son ~100 pt con la letra normal (la cifra sigue al
            // lado de «Lucía Torres Beltrán») y ~210 en AX3.
            alLado = anchoAlLado > max(60, renglon * 3.5) && (cifraAlLado || altoAlLado < renglon * 2.5)
            if alLado { anchoTexto = anchoAlLado }
        }
        let altoTitulo = titulo.sizeThatFits(ProposedViewSize(width: anchoTexto, height: nil)).height
        let altoDetalle = detalle?.sizeThatFits(ProposedViewSize(width: anchoTexto, height: nil)).height ?? 0
        let bloque = altoTitulo + (conDetalle ? huecoTexto + altoDetalle : 0)
        let cuerpo = max(icono.height, bloque)
        let alto = alLado ? max(cuerpo, cifra.height) : cuerpo + huecoCifraAbajo + cifra.height
        return Medida(alLado: alLado, icono: icono, anchoTexto: anchoTexto,
                      titulo: altoTitulo, detalle: altoDetalle, bloqueTexto: bloque,
                      cifra: cifra, alto: alto)
    }
}

extension View {
    /// El hueco y el suelo de una tarjeta grande dentro de un `List`: 16 pt a
    /// los lados y 14 entre tarjetas, como el diseño. Es el par de
    /// `filaDeLista` para estas tarjetas, que traen su propio fondo y radio.
    func tarjetaDeLista() -> some View {
        self
            .listRowInsets(EdgeInsets(top: 0, leading: Esp.pantalla,
                                      bottom: 14, trailing: Esp.pantalla))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }
}

/// El icono redondo de 44 pt de la tarjeta, para lo que no son iniciales (la
/// categoría de un movimiento). Mismo trato que `Avatar`: disco tintado y el
/// símbolo en el color pleno.
struct IconoTarjeta: View {
    let simbolo: String
    let color: Color
    @ScaledMetric(relativeTo: .title2) private var lado: CGFloat = 44

    var body: some View {
        Image(systemName: simbolo)
            .font(.system(size: lado * 0.42, weight: .semibold))
            .foregroundStyle(color)
            .frame(width: lado, height: lado)
            .background(color.opacity(0.16), in: Circle())
    }
}

/// Las iniciales de la tarjeta, a 44 pt que crecen con la letra.
struct AvatarTarjeta: View {
    let iniciales: String
    let color: Color
    @ScaledMetric(relativeTo: .title2) private var lado: CGFloat = 44

    var body: some View { Avatar(iniciales: iniciales, color: color, lado: lado) }
}

// MARK: - Fila del iPad, al estilo de la lista de vuelos

extension Esp {
    /// **La columna de la lista en el iPad, con las filas grandes.** 420 pt
    /// cuando a la ficha de la derecha le quedan al menos 430 —que es lo que
    /// mide hoy en el iPad de 13" en vertical y ahí se lee bien—; si no, la
    /// columna de siempre, 320, con las mismas filas.
    ///
    /// Medido sobre el ancho que le queda a la pantalla al lado de la barra
    /// lateral: 13" en horizontal ≈ 1094 → 420; 11" en horizontal ≈ 898 → 420;
    /// 13" en vertical ≈ 750 → 320.
    static func columnaLista(_ disponible: CGFloat) -> CGFloat {
        disponible - columnaListaAncha >= 430 ? columnaListaAncha : columnaMaestra
    }

    static let columnaListaAncha: CGFloat = 420
}

/// Uno de los estados de la esquina de arriba a la derecha: «Depósito
/// **Pendiente**». El prefijo va en gris y el valor en su color.
struct EstadoFila: Hashable {
    var prefijo: String = ""
    let texto: String
    let color: Color
}

/// Uno de los dos datos de abajo, con su icono en un círculo.
struct DatoFila: Hashable {
    let simbolo: String
    let texto: String
    var colorTexto: Color = .etiquetaSecundariaFuerte
    /// Relleno del círculo; `nil` = el gris de siempre.
    var fondo: Color? = nil
    var tintaIcono: Color = .etiquetaSecundariaFuerte
}

extension Color {
    /// El gris oscuro de los datos secundarios de la fila (#3C3C43 en claro).
    static var etiquetaSecundariaFuerte: Color { Color(.label).opacity(0.78) }
}

/// **La fila de la lista del iPad** (handoff «Maestro detalle iPad», 13-oct),
/// copiada de la lista de vuelos que eligió Iván: un dato grande a la
/// izquierda con su rótulo debajo —el día, o el % de asistencia—; arriba el
/// folio y el estado en color a la derecha; el nombre completo en negrita; y
/// abajo el monto y el método, cada uno con su icono en círculo.
///
/// **El nombre no se recorta.** La fila de antes decía «Diezmo · Ana L…» en la
/// columna de 320 pt; esta deja que el nombre baje de renglón.
struct FilaVuelo: View {
    let grande: String
    var colorGrande: Color = .primary
    let rotuloGrande: String
    var anchoIzquierda: CGFloat = 48
    let simboloArriba: String
    var colorSimboloArriba: Color = .secondary
    let arriba: String
    var estados: [EstadoFila] = []
    let titulo: String
    let dato1: DatoFila
    var dato2: DatoFila? = nil
    /// El logo al lado del nombre: el del comercio en el Banco (handoff 4e).
    var icono: AnyView? = nil

    @ScaledMetric(relativeTo: .body) private var circulo: CGFloat = 20

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(spacing: 2) {
                Text(grande)
                    .font(.system(.title, design: .default).weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(colorGrande)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text(rotuloGrande)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(width: anchoIzquierda)

            VStack(alignment: .leading, spacing: 5) {
                // Si el estado no cabe junto al folio, baja debajo de él en vez
                // de recortarse: en la columna de 320 «Pendiente de revisar»
                // no entra al lado.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) { lineaArriba; Spacer(minLength: 8); lineaEstados }
                    VStack(alignment: .leading, spacing: 3) { lineaArriba; lineaEstados }
                }
                HStack(spacing: 10) {
                    icono
                    Text(titulo)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 16) { datos(fijos: true) }
                    VStack(alignment: .leading, spacing: 4) { datos(fijos: false) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 15)
        .padding(.leading, 8)
        .padding(.trailing, 14)
        .accessibilityElement(children: .combine)
    }

    private var lineaArriba: some View {
        HStack(spacing: 6) {
            Image(systemName: simboloArriba)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(colorSimboloArriba)
            Text(arriba)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    private var lineaEstados: some View {
        HStack(spacing: 10) {
            ForEach(estados, id: \.self) { e in
                (Text(e.prefijo.isEmpty ? "" : e.prefijo + " ").foregroundStyle(.secondary)
                 + Text(e.texto).fontWeight(.semibold).foregroundStyle(e.color))
                    .font(.subheadline)
                    .lineLimit(1)
                    .fixedSize()
            }
        }
    }

    /// Uno debajo del otro ya no se fijan al ancho: un dato más largo que la
    /// columna («Folio 82 · Compensación · marcos» en el Banco) se corta con
    /// «…» en vez de ensanchar la fila y correrla fuera de su lugar.
    @ViewBuilder
    private func datos(fijos: Bool) -> some View {
        dato(dato1, peso: .semibold).fixedSize(horizontal: fijos, vertical: false)
        if let dato2 { dato(dato2, peso: .medium).fixedSize(horizontal: fijos, vertical: false) }
    }

    private func dato(_ d: DatoFila, peso: Font.Weight) -> some View {
        HStack(spacing: 6) {
            Image(systemName: d.simbolo)
                .font(.system(size: circulo * 0.55, weight: .bold))
                .foregroundStyle(d.tintaIcono)
                .frame(width: circulo, height: circulo)
                .background(d.fondo ?? Color(.tertiarySystemFill), in: Circle())
            Text(d.texto)
                .font(.body.weight(peso))
                .monospacedDigit()
                .foregroundStyle(d.colorTexto)
                .lineLimit(1)
        }
    }
}

extension View {
    /// **Las filas del iPad van en un solo panel**, no en tarjetas sueltas: un
    /// fondo blanco corrido con rayas finas entre fila y fila, como la lista de
    /// vuelos. La primera fila redondea las esquinas de arriba y la última las
    /// de abajo —sin eso el panel acababa en esquina viva cuando la lista no
    /// llena la columna—; la raya no va encima de la primera ni pegada a la
    /// seleccionada, que ya se separa por su relleno.
    func filaDePanel(primera: Bool, ultima: Bool, raya: Bool, seleccionada: Bool) -> some View {
        self
            .background(seleccionada ? Paleta.brandFill : .clear,
                        in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(alignment: .top) {
                if raya {
                    Rectangle().fill(Color(.separator)).frame(height: 0.5)
                        .padding(.horizontal, 12)
                }
            }
            .padding(.horizontal, 6)
            .padding(.top, primera ? 6 : 0)
            .padding(.bottom, ultima ? 6 : 0)
            .accessibilityAddTraits(seleccionada ? .isSelected : [])
            .listRowInsets(EdgeInsets(top: 0, leading: Esp.chip, bottom: 0, trailing: Esp.chip))
            .listRowBackground(
                UnevenRoundedRectangle(topLeadingRadius: primera ? 24 : 0,
                                       bottomLeadingRadius: ultima ? 24 : 0,
                                       bottomTrailingRadius: ultima ? 24 : 0,
                                       topTrailingRadius: primera ? 24 : 0, style: .continuous)
                    .fill(Paleta.superficieFila)
                    .padding(.horizontal, Esp.chip)
            )
            .listRowSeparator(.hidden)
    }
}

/// El icono del método de pago, para la fila del iPad.
enum SimboloMetodo {
    static func de(_ metodo: String) -> String {
        switch Catalogos.clave(deMetodo: metodo) {
        case .efectivo:      return "banknote"
        case .cheque:        return "signature"
        case .transferencia: return "arrow.left.arrow.right"
        case .tarjeta:       return "creditcard"
        case .domiciliado:   return "arrow.triangle.2.circlepath"
        case nil:            return "ellipsis"
        }
    }
}

// MARK: - Nombre y cifra de la cabecera de una ficha del iPad

/// **Icono y nombre a la izquierda, cifra a la derecha, si al nombre le quedan
/// `minimoNombre` pt; si no, la cifra baja a su propio renglón.**
///
/// Con la sidebar fijada en vertical, o en una ventana estrecha, a la ficha le
/// quedaban ~430 pt y la cifra de 40 pt dejaba al nombre ~120: partía
/// «Prue-bas» y «Dona-tivo» con guion, y «Ana / Torres» en dos. Un
/// `ViewThatFits` no sirve: compara el nombre en UN renglón, así que en el
/// iPad ancho bajaba la cifra de cualquier nombre largo que antes cabía bien
/// en dos renglones. Aquí solo cuenta el sitio que le queda al nombre.
///
/// Dos subviews: el bloque del icono y el nombre, y la cifra. `minimoNombre`
/// incluye el icono (56 + 14): con 200 caben enteras «Donativo» y «Pruebas» en
/// `.title` grueso.
struct RenglonCabecera: Layout {
    var minimoNombre: CGFloat = 200
    var espacio: CGFloat = 8
    var espacioVertical: CGFloat = 10

    private func apilar(_ ancho: CGFloat, _ cifra: CGSize) -> Bool {
        ancho - cifra.width - espacio < minimoNombre
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard subviews.count == 2 else { return .zero }
        let cifra = subviews[1].sizeThatFits(.unspecified)
        let ancho = proposal.width
            ?? subviews[0].sizeThatFits(.unspecified).width + espacio + cifra.width
        if apilar(ancho, cifra) {
            let nombre = subviews[0].sizeThatFits(ProposedViewSize(width: ancho, height: nil))
            return CGSize(width: ancho, height: nombre.height + espacioVertical + cifra.height)
        }
        let nombre = subviews[0].sizeThatFits(ProposedViewSize(width: ancho - cifra.width - espacio, height: nil))
        return CGSize(width: ancho, height: max(nombre.height, cifra.height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 2 else { return }
        let cifra = subviews[1].sizeThatFits(.unspecified)
        if apilar(bounds.width, cifra) {
            let nombre = subviews[0].sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
            subviews[0].place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: nombre.height))
            subviews[1].place(at: CGPoint(x: bounds.minX, y: bounds.minY + nombre.height + espacioVertical),
                              proposal: ProposedViewSize(cifra))
        } else {
            subviews[0].place(at: CGPoint(x: bounds.minX, y: bounds.midY), anchor: .leading,
                              proposal: ProposedViewSize(width: bounds.width - cifra.width - espacio, height: nil))
            subviews[1].place(at: CGPoint(x: bounds.maxX, y: bounds.midY), anchor: .trailing,
                              proposal: ProposedViewSize(cifra))
        }
    }
}

/// **Botones en fila, repartiéndose el ancho, si caben enteros; si no, uno bajo
/// el otro a todo lo ancho.** Mide cada botón a su tamaño ideal —con el relleno
/// del estilo de cristal—, que es lo que `ViewThatFits` no hacía bien: daba por
/// buena la fila cortando «Devolver al tes…» en el iPad en vertical.
struct FilaOColumna: Layout {
    var espacio: CGFloat = 10

    private func cabe(_ ancho: CGFloat, _ subviews: Subviews) -> Bool {
        let ideales = subviews.map { $0.sizeThatFits(.unspecified).width }
        // Repartidos a partes iguales: el más ancho manda.
        let mayor = ideales.max() ?? 0
        return mayor * CGFloat(subviews.count) + espacio * CGFloat(max(subviews.count - 1, 0)) <= ancho
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        let ancho = proposal.width ?? subviews.reduce(0) { $0 + $1.sizeThatFits(.unspecified).width }
            + espacio * CGFloat(subviews.count - 1)
        if cabe(ancho, subviews) {
            let cada = (ancho - espacio * CGFloat(subviews.count - 1)) / CGFloat(subviews.count)
            let alto = subviews.map { $0.sizeThatFits(ProposedViewSize(width: cada, height: nil)).height }.max() ?? 0
            return CGSize(width: ancho, height: alto)
        }
        let altos = subviews.map { $0.sizeThatFits(ProposedViewSize(width: ancho, height: nil)).height }
        return CGSize(width: ancho, height: altos.reduce(0, +) + espacio * CGFloat(subviews.count - 1))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard !subviews.isEmpty else { return }
        if cabe(bounds.width, subviews) {
            let cada = (bounds.width - espacio * CGFloat(subviews.count - 1)) / CGFloat(subviews.count)
            var x = bounds.minX
            for s in subviews {
                s.place(at: CGPoint(x: x, y: bounds.midY), anchor: .leading,
                        proposal: ProposedViewSize(width: cada, height: bounds.height))
                x += cada + espacio
            }
        } else {
            var y = bounds.minY
            for s in subviews {
                let alto = s.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil)).height
                s.place(at: CGPoint(x: bounds.minX, y: y), proposal: ProposedViewSize(width: bounds.width, height: alto))
                y += alto + espacio
            }
        }
    }
}

/// **La fila de filtros del teléfono, una cápsula por opción con su número**
/// (handoff 8: Registro y Por revisar). La elegida, teñida de verde; las
/// otras, de cristal. Si no caben en un renglón, bajan al siguiente.
///
/// **De cristal y no rellenas, como dibuja el diseño**: van en la
/// `safeAreaBar` de una lista, y ahí lo que no es cristal queda DEBAJO del
/// desvanecido del borde. Rellenas de blanco y verde no se veían (se tocaban,
/// pero no se veían); es la misma regla que ya llevan las cabeceras de
/// Depósitos y Membresía.
struct FilaCapsulasFiltro<ID: Hashable>: View {
    let opciones: [(id: ID, etiqueta: String, n: Int)]
    @Binding var elegida: ID
    @Environment(\.colorScheme) private var esquema

    var body: some View {
        // **Sin `ScrollView`: si no caben, bajan de renglón.** Dentro de la
        // barra de la lista, una fila con scroll horizontal no se dibujaba
        // (se tocaba, pero no se veía; medido en el iPhone 17 Pro Max el
        // 15-oct, con y sin su propio desvanecido).
        GlassEffectContainer(spacing: 8) {
                RenglonesQueSeParten(espacio: 8) {
                    ForEach(opciones, id: \.id) { o in
                        let activa = o.id == elegida
                        Button { withAnimation(.snappy) { elegida = o.id } } label: {
                            HStack(spacing: 6) {
                                Text(o.etiqueta).fontWeight(.semibold)
                                Text("\(o.n)").fontWeight(.medium).opacity(0.75).monospacedDigit()
                            }
                            .font(.subheadline)
                            .lineLimit(1)
                            .foregroundStyle(activa ? Paleta.sobre(Paleta.brand, esquema) : Color.primary)
                            .padding(.horizontal, 14).frame(minHeight: 36)
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .glassEffect(activa ? .regular.tint(Paleta.brand).interactive() : .regular.interactive(),
                                     in: .capsule)
                        .accessibilityAddTraits(activa ? .isSelected : [])
                    }
                }
            }
            .padding(.horizontal, Esp.pantalla)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            // Con AX3 eran cuatro renglones de cápsulas antes de la lista.
            .topeDeControl()
    }
}

/// Las vistas en fila, y la que no cabe baja al renglón siguiente, como las
/// palabras de un párrafo. Para las cápsulas de `FilaCapsulasFiltro`.
struct RenglonesQueSeParten: Layout {
    var espacio: CGFloat = 8

    private func renglones(_ ancho: CGFloat, _ subviews: Subviews) -> [[(Int, CGSize)]] {
        var r: [[(Int, CGSize)]] = [[]]
        var x: CGFloat = 0
        for (i, s) in subviews.enumerated() {
            // Lo que no cabe ni solo en un renglón se mide a ese ancho (un
            // texto largo con letra grande baja de línea en vez de salirse).
            var t = s.sizeThatFits(.unspecified)
            if t.width > ancho { t = s.sizeThatFits(ProposedViewSize(width: ancho, height: nil)) }
            if x > 0 && x + t.width > ancho { r.append([]); x = 0 }
            r[r.count - 1].append((i, t))
            x += t.width + espacio
        }
        return r
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let ancho = proposal.width ?? .infinity
        let r = renglones(ancho, subviews)
        let alto = r.map { $0.map(\.1.height).max() ?? 0 }.reduce(0, +) + espacio * CGFloat(max(r.count - 1, 0))
        let usado = r.map { $0.map(\.1.width).reduce(0, +) + espacio * CGFloat(max($0.count - 1, 0)) }.max() ?? 0
        return CGSize(width: proposal.width ?? usado, height: alto)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for renglon in renglones(bounds.width, subviews) {
            var x = bounds.minX
            let alto = renglon.map(\.1.height).max() ?? 0
            for (i, t) in renglon {
                subviews[i].place(at: CGPoint(x: x, y: y + (alto - t.height) / 2), proposal: ProposedViewSize(t))
                x += t.width + espacio
            }
            y += alto + espacio
        }
    }
}

// MARK: - Secretaría en el iPad (handoff 9: Actas, Servicios y Cartas)

/// Lo común a las tres fichas de Secretaría del iPad: el mismo patrón de filas
/// que 4a–4n en la lista y, en la ficha, una cabecera con su estado, tarjetas
/// blancas y lo que falta en naranja.
enum SecretariaIPad {
    /// «SEPTIEMBRE 2026» de «2026-09-21». En UTC, como todas las fechas de día
    /// (ver `Fechas.diaLegible`).
    static func tituloMes(_ fecha: String) -> String {
        guard let d = Fechas.desdeTextoFlexible(fecha) else { return L.t("SIN FECHA", "NO DATE") }
        let f = L.formateador("LLLL yyyy")
        f.timeZone = TimeZone(identifier: "UTC")
        return f.string(from: d).uppercased()
    }

    /// «lunes 21 de septiembre de 2026». La ficha la escribe entera: es la
    /// fecha de un documento.
    static func fechaLarga(_ fecha: String) -> String {
        guard let d = Fechas.desdeTextoFlexible(fecha) else { return fecha }
        let f = L.formateador(L.t("EEEE d 'de' MMMM 'de' yyyy", "EEEE, MMMM d, yyyy"))
        f.timeZone = TimeZone(identifier: "UTC")
        return f.string(from: d)
    }

    /// Por mes y en el orden en que vienen: la lista ya llega ordenada.
    static func porMes<T>(_ xs: [T], fecha: (T) -> String) -> [(titulo: String, items: [T])] {
        var grupos: [(titulo: String, items: [T])] = []
        for x in xs {
            let t = tituloMes(fecha(x))
            if grupos.last?.titulo == t { grupos[grupos.count - 1].items.append(x) }
            else { grupos.append((t, [x])) }
        }
        return grupos
    }

    /// El mes sobre su panel de filas.
    static func rotuloMes(_ titulo: String) -> some View {
        Text(titulo).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
            .padding(.top, 10).padding(.bottom, 2)
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 0, leading: Esp.pantalla + 4, bottom: 4, trailing: Esp.pantalla))
            .accessibilityAddTraits(.isHeader)
    }

    /// «quién presidió y el secretario» · «who presided and the secretary».
    static func enumerar(_ partes: [String]) -> String {
        guard partes.count > 1 else { return partes.first ?? "" }
        return partes.dropLast().joined(separator: ", ") + L.t(" y ", " and ") + (partes.last ?? "")
    }
}

/// La cabecera de una ficha: estado y antetítulo, el nombre en grande y debajo
/// de qué es y cuándo.
struct CabeceraFichaIPad: View {
    var estado: (texto: String, color: Color)? = nil
    let antetitulo: String
    let titulo: String
    let subtitulo: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                if let estado { Pill(texto: estado.texto, color: estado.color) }
                Text(antetitulo)
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Text(titulo)
                .font(.title.weight(.heavy))
                .fixedSize(horizontal: false, vertical: true)
            Text(subtitulo)
                .font(.body).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension View {
    /// La tarjeta blanca de las fichas del iPad, la misma de 4n.
    func tarjetaFicha(horizontal: CGFloat = 20, vertical: CGFloat = 16) -> some View {
        self
            .padding(.horizontal, horizontal).padding(.vertical, vertical)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground),
                        in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    /// El rótulo en versalitas de una tarjeta o de un bloque («ACUERDOS»).
    func rotuloFicha() -> some View {
        self.font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
    }
}

/// Una barra de avance partida en tramos: «1 de 4 completos».
struct BarraTramos: View {
    let total: Int
    let hechos: Int
    var color: Color = Paleta.brand

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<max(total, 1), id: \.self) { i in
                Capsule().fill(i < hechos ? color : Color(.systemFill)).frame(height: 5)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(L.t("\(hechos) de \(total)", "\(hechos) of \(total)"))
    }
}

/// El botón con borde de rayas para añadir algo dentro de una tarjeta
/// («Agregar acuerdo», «Carta personalizada»).
struct BotonRayado: View {
    let texto: String
    var alto: CGFloat = 48
    let accion: () -> Void

    var body: some View {
        Button(action: accion) {
            Label(texto, systemImage: "plus")
                .font(.body.weight(.semibold))
                .foregroundStyle(Paleta.brand)
                .frame(maxWidth: .infinity, minHeight: alto)
                .overlay(RoundedRectangle(cornerRadius: alto / 2, style: .continuous)
                    .strokeBorder(Color(.separator), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// **Elegir a una persona del padrón o escribir un nombre.** Para «+ Asignar»
/// en el acta y en el rol del culto. Los dos guardan TEXTO —como el web, que
/// no exige ficha: quien toca el bajo un domingo puede no tenerla—, así que el
/// padrón solo propone.
struct HojaElegirPersona: View {
    let titulo: String
    let actual: String
    let onElegir: (String) -> Void

    @State private var texto = ""
    @State private var padron: [PersonaDelPadron] = []
    @Environment(\.dismiss) private var dismiss

    private var escrito: String { texto.trimmingCharacters(in: .whitespaces) }
    private var filtrado: [PersonaDelPadron] {
        escrito.isEmpty ? padron : padron.filter { $0.nombre.localizedCaseInsensitiveContains(escrito) }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField(L.t("Escribe un nombre", "Type a name"), text: $texto)
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                        .onSubmit { if !escrito.isEmpty { elegir(escrito) } }
                    if !escrito.isEmpty && !padron.contains(where: { $0.nombre == escrito }) {
                        Button { elegir(escrito) } label: {
                            Label(L.t("Usar «\(escrito)»", "Use “\(escrito)”"), systemImage: "text.cursor")
                        }
                    }
                }
                if !filtrado.isEmpty {
                    Section(L.t("Del padrón", "From the roster")) {
                        ForEach(filtrado) { p in
                            // En negro, como cualquier lista de nombres: el
                            // verde de la hoja los pintaba como enlaces.
                            Button { elegir(p.nombre) } label: {
                                HStack {
                                    Text(p.nombre).foregroundStyle(.primary)
                                    Spacer()
                                    if p.nombre == actual {
                                        Image(systemName: "checkmark").foregroundStyle(Paleta.brand)
                                    }
                                }
                            }
                            .tint(.primary)
                        }
                    }
                }
                if !actual.isEmpty {
                    Section {
                        Button(L.t("Dejar sin asignar", "Leave unassigned"), role: .destructive) { elegir("") }
                    }
                }
            }
            .navigationTitle(titulo)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L.t("Cancelar", "Cancel")) { dismiss() }
                }
            }
        }
        .task { padron = await padronParaSelector() }
        .hojaFormulario()
    }

    private func elegir(_ nombre: String) {
        onElegir(nombre)
        dismiss()
    }
}

/// Una hoja con un solo texto largo: el acuerdo nuevo de un acta.
struct HojaEscribirTexto: View {
    let titulo: String
    let marcador: String
    let onGuardar: (String) -> Void

    @State private var texto = ""
    @FocusState private var enfocado: Bool
    @Environment(\.dismiss) private var dismiss

    private var limpio: String { texto.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                TextField(marcador, text: $texto, axis: .vertical)
                    .lineLimit(3...10)
                    .focused($enfocado)
            }
            .navigationTitle(titulo)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L.t("Cancelar", "Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L.t("Agregar", "Add")) { onGuardar(limpio); dismiss() }
                        .fontWeight(.semibold)
                        .disabled(limpio.isEmpty)
                        .tint(Paleta.brand)
                }
            }
        }
        .onAppear { enfocado = true }
        .hojaFormulario()
    }
}
