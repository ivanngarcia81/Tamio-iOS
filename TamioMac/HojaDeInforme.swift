import SwiftUI

/// **Las piezas del papel.**
///
/// Vivían dentro de la primera versión de Informes de membresía y se fueron
/// con ella al rehacerla contra el handoff. Las usa la vista previa PDF de
/// Reportes, así que su sitio es un archivo propio y no el interior de una
/// pantalla: lo que sirve a dos no pertenece a ninguna.
///
/// **La hoja es blanca también en modo oscuro.** No es un descuido: esto no es
/// una vista de la app, es una previsualización del papel, y el papel es
/// blanco. Pintarla de gris en oscuro enseñaría algo que no se corresponde con
/// lo que va a salir de la impresora. Por eso los colores de dentro van
/// escritos y no salen de la paleta del tema.
///
/// **Se reparte en páginas carta.** Era una vista larga que `PDFExport`
/// cortaba cada 792 puntos sin mirar: con muchas categorías, la segunda página
/// empezaba pegada al borde y el corte podía partir un renglón (QA, 12-oct).
/// Ahora se arma con `ArmadoHoja`, igual que los papeles del iPhone: cada
/// renglón es un bloque, un título no se queda solo al pie y las firmas van al
/// fondo de la última hoja.
@MainActor
struct ArmadoInforme {
    private var h = ArmadoHoja(margen: 48, lateral: 52, marca: false)

    private static let tinta = Color(red: 0.11, green: 0.11, blue: 0.12)
    private static let gris = Color(red: 0.41, green: 0.41, blue: 0.43)

    init(titulo: String, periodo: String, linea: String? = nil,
         iglesia: ConfiguracionIglesia = ConfiguracionIglesiaViewModel.compartido.config) {
        poner(Self.membrete(iglesia), margen: 0)
        poner(Text(titulo).font(.system(size: 19, weight: .bold)), margen: 26, arrastra: true)
        if !periodo.isEmpty {
            poner(Text(periodo).font(.system(size: 12)).foregroundStyle(Self.gris),
                  margen: 2, arrastra: true)
        }
        // C16: «Cerrado el 5 nov» o «Provisional: …», también en el papel.
        if let linea { poner(Text(linea).font(.system(size: 11, weight: .semibold)), margen: 3, arrastra: true) }
    }

    /// Todo con la tinta de la hoja: el papel es blanco aunque la app esté en
    /// oscuro, y el negro del sistema se aclararía.
    mutating func poner(_ v: some View, margen: CGFloat, arrastra: Bool = false,
                        alFondo: Bool = false) {
        h.poner(v.foregroundStyle(Self.tinta).environment(\.colorScheme, .light),
                margen: margen, arrastra: arrastra, alFondo: alFondo)
    }

    mutating func cifras(_ valores: [(String, String)]) {
        poner(CifrasDeCabecera(valores: valores), margen: 22)
    }

    /// **Lo que el papel deja fuera, dicho en el papel**, como en el PDF del
    /// iPhone: la pantalla avisaba de los movimientos sin visto bueno y la hoja
    /// que se firma se lo callaba, así que sus cifras no cuadraban con
    /// Ingresos sin explicar por qué (QA, 12-oct).
    mutating func aviso(_ texto: String) {
        poner(Text(texto).font(.system(size: 11)).foregroundStyle(Self.gris), margen: 10)
    }

    /// Un bloque con título y sus renglones. El título baja con el primero.
    mutating func bloque(_ titulo: String, _ renglones: [RenglonInforme]) {
        poner(Text(titulo).font(.system(size: 12.5, weight: .bold)), margen: 26, arrastra: true)
        for (i, r) in renglones.enumerated() { poner(r, margen: i == 0 ? 4 : 0) }
    }

    /// Las firmas, al fondo de la última hoja; el último renglón baja con
    /// ellas para que no queden solas en una página.
    mutating func firmas(_ iglesia: ConfiguracionIglesia = ConfiguracionIglesiaViewModel.compartido.config) {
        h.arrastrarUltimo()
        poner(FirmasPDF(iglesia: iglesia), margen: 30, alFondo: true)
    }

    func hoja() -> HojaInforme { HojaInforme(repartida: h.repartir()) }

    private static func membrete(_ iglesia: ConfiguracionIglesia) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Text(iglesia.iniciales)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 42, height: 42)
                .background(Paleta.brand,
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(iglesia.nombre.isEmpty
                     ? L.t("Tu iglesia", "Your church") : iglesia.nombre)
                    .font(.system(size: 16, weight: .bold))
                if !lineaDeDireccion(iglesia).isEmpty {
                    Text(lineaDeDireccion(iglesia)).font(.system(size: 11)).foregroundStyle(gris)
                }
            }
            Spacer(minLength: 0)
            // En el idioma de la app: sin decirlo, sale en el del sistema y el
            // informe en español llevaba «Dec 25, 2026» en un Mac en inglés.
            Text(Date().formatted(.dateTime.day().month(.abbreviated).year().locale(L.locale)))
                .font(.system(size: 11))
                .foregroundStyle(gris)
        }
        .padding(.bottom, 14)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Paleta.brand).frame(height: 2)
        }
    }

    /// **Las piezas vacías no se imprimen**, que es la misma regla que ya
    /// documenta Configuración para el membrete: se cierra sin renglones en
    /// blanco.
    private static func lineaDeDireccion(_ iglesia: ConfiguracionIglesia) -> String {
        [iglesia.direccion, iglesia.ciudad, iglesia.estado, iglesia.idFiscal]
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }
}

/// La hoja ya repartida. **Sin sombra aquí**: esta misma vista es la que
/// `PDFExport.render` imprime al compartir, y la sombra salía en el papel. La
/// pone la vista previa, por fuera, a cada página.
struct HojaInforme: HojaPaginadaPDF {
    let repartida: HojaRepartida
    var body: some View { juntas }
}

/// Las cifras de cabecera de una hoja: tres en el anual, cuatro en el
/// mensual, que se leen de izquierda a derecha como la cuenta del mes.
struct CifrasDeCabecera: View {
    let valores: [(String, String)]

    var body: some View {
        HStack(spacing: 12) {
            ForEach(Array(valores.enumerated()), id: \.offset) { _, v in
                VStack(alignment: .leading, spacing: 3) {
                    Text(v.0)
                        .font(.system(size: 11))
                        .foregroundStyle(Color(red: 0.41, green: 0.41, blue: 0.43))
                    Text(v.1)
                        .font(.system(size: 17, weight: .bold))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(Color(white: 0.96),
                            in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            }
        }
    }
}

/// Un renglón de la hoja. Con `total`, pinta además la proporción — que es lo
/// que convierte "18" en información: 18 de 40 no es lo mismo que 18 de 400.
struct RenglonInforme: View {
    let rotulo: String
    let valor: String
    var total: Int? = nil
    /// La parte, en las MISMAS unidades que `total`. Con dinero hace falta:
    /// el valor viene formateado en dólares y el total en centavos, y leer la
    /// parte del texto dividía 500 entre 60 000 —la barra de un 83 % salía
    /// como una rayita en el PDF—.
    var parte: Int? = nil
    /// El color de la barra: verde lo que entra, rojo lo que sale, como en la
    /// pantalla de Reportes.
    var tinta: Color = Paleta.brand

    init(_ rotulo: String, _ valor: String, total: Int? = nil, parte: Int? = nil,
         tinta: Color = Paleta.brand) {
        self.rotulo = rotulo
        self.valor = valor
        self.total = total
        self.parte = parte
        self.tinta = tinta
    }

    /// **Se lee del valor solo si es un número.** En Reportes el valor es
    /// dinero ya formateado ("$15.035,67"), así que `Double(valor)` falla y la
    /// barra no se pinta: mejor sin barra que con una barra inventada.
    private var fraccion: Double {
        guard let total, total > 0 else { return 0 }
        if let parte { return min(1, Double(parte) / Double(total)) }
        let limpio = valor.filter { $0.isNumber || $0 == "." || $0 == "," }
            .replacingOccurrences(of: ",", with: "")
        guard let n = Double(limpio) else { return 0 }
        return min(1, n / Double(total))
    }

    var body: some View {
        HStack(spacing: 10) {
            Text(rotulo).font(.system(size: 12))
            Spacer(minLength: 8)
            if total != nil, fraccion > 0 {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color(white: 0.92))
                        Capsule().fill(tinta).frame(width: g.size.width * fraccion)
                    }
                }
                .frame(width: 110, height: 5)
            }
            Text(valor)
                .font(.system(size: 12, weight: .semibold))
                .monospacedDigit()
                .frame(minWidth: 80, alignment: .trailing)
        }
        .padding(.vertical, 5)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color(white: 0.94)).frame(height: 1)
        }
    }
}
