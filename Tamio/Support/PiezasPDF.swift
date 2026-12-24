import SwiftUI

/// **Las piezas de papel que comparten todos los documentos**, y el acta.
///
/// Vivían en `Views/Components` —`SecretariaPDF.swift`, `ReportePDF.swift` y
/// `LogoMembrete.swift`—, que el Mac no compila, y eso dejaba al Mac sin poder
/// sacar ni un solo PDF de los que ya sabe hacer el iPhone: el acta, la hoja
/// de culto, el corte (ver `docs/CONTEXTO.md` §0.-23). Se mudaron aquí, a
/// `Support`, que compilan los dos targets, **con el mismo nombre y la misma
/// firma**: ninguna llamada del iPhone cambió.
///
/// Lo único que no era común era el tipo de la imagen —`UIImage` en iOS,
/// `NSImage` en macOS—, y eso ya lo resuelve `ImagenPlataforma`
/// (`Plataforma.swift`). Aquí solo falta la otra mitad: pintarla.
///
/// Lo que sigue en `Views/Components` son las hojas de un solo documento y las
/// hojas modales de iOS (`DocumentoPDFSheet`, `ReportePDFSheet`…): esas usan
/// `NavigationStack`, `ShareLink` y la barra de iOS, y el Mac las resuelve a
/// su manera en cada pantalla.

// MARK: - Pintar una imagen de la plataforma

extension Image {
    /// Una `Image` de SwiftUI a partir de la imagen nativa, sea cual sea.
    ///
    /// Existe para que las piezas de abajo no lleven un `#if` cada una: la
    /// firma y el logo se pintan igual en los dos sistemas y lo único que
    /// cambia es el nombre del inicializador.
    init(plataforma imagen: ImagenPlataforma) {
        #if canImport(UIKit)
        self.init(uiImage: imagen)
        #else
        self.init(nsImage: imagen)
        #endif
    }
}

// MARK: - El logo del membrete

/// **El logo dentro del membrete de un documento**, con las dos disposiciones
/// que usan los papeles de Tamio.
///
/// Existe para que el logo entre en los seis membretes sin copiar seis veces la
/// misma decisión de tamaño y de qué hacer cuando no hay logo. Y lo que hace
/// cuando no lo hay es **nada**: ni un hueco reservado ni un marcador con las
/// iniciales. Un documento oficial de una iglesia que todavía no subió su logo
/// tiene que salir como salía antes —sin un rectángulo vacío donde debería ir
/// algo—, y las iniciales sobre verde son un recurso de pantalla, no de papel.
///
/// El alto va en puntos y el ancho lo pone la imagen: un logo apaisado y uno
/// cuadrado tienen que ocupar el mismo renglón, no la misma caja.
struct LogoMembrete: View {
    var alto: CGFloat = 52

    /// Una propiedad normal y no un `@State`, igual que `FirmasPDF` con las
    /// firmas. No es un detalle de estilo: **el PDF se dibuja con
    /// `ImageRenderer`, fuera de la jerarquía de vistas**, y ahí el `@State`
    /// no llega a instalarse — el logo salía en Ajustes y no en el papel, que
    /// es justo donde tenía que salir.
    var logo: LogoIglesia = .compartido

    var body: some View {
        if let imagen = logo.imagen {
            Image(plataforma: imagen)
                .resizable()
                .scaledToFit()
                // Altura fija y ancho libre: con `maxHeight` el `scaledToFit`
                // colapsa a cero cuando el contenedor propone cero, que es lo
                // que hace `ImageRenderer` al medir la página.
                .frame(height: alto)
        }
    }
}

// MARK: - Una línea de firma

/// La raya con su nombre debajo y, si la hay, la firma dibujada encima.
///
/// La mecánica es la de `FirmasPDF` y por el mismo motivo: **la firma va ENCIMA
/// de la raya, no en lugar de ella**, así el documento se lee igual firmado en
/// la app o a mano sobre el papel, y quien no tenga firma guardada sigue
/// teniendo dónde firmar. Se saca aparte porque ahora la usan tres documentos
/// con tres repartos distintos —el reporte firma con los cargos de la iglesia,
/// la carta con uno solo, el acta con los tres roles del acta— y la única forma
/// de que las tres se vean iguales es que sean la misma.
struct FirmaEnLinea: View {
    let nombre: String
    let cargo: String
    var imagen: ImagenPlataforma? = nil
    /// El acta marca quién ya firmó; la carta y el reporte no llevan esa
    /// casilla y no enseñan nada aquí.
    var fechaFirma: String? = nil

    var body: some View {
        VStack(spacing: 6) {
            if let imagen {
                Image(plataforma: imagen)
                    .resizable().scaledToFit()
                    .frame(height: 34)
                    .frame(maxWidth: .infinity, alignment: .center)
            } else {
                Color.clear.frame(height: 34)
            }
            Rectangle().fill(.secondary.opacity(0.5)).frame(height: 0.75)
            Text(nombre.isEmpty ? " " : nombre).font(.caption.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.center)
            Text(cargo).font(.caption2).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.center)
            if let fechaFirma, !fechaFirma.isEmpty {
                Text(L.t("Firmó el \(Fechas.diaLegible(fechaFirma))",
                         "Signed \(Fechas.diaLegible(fechaFirma))"))
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - El notario

/// **El espacio para el notario**, al pie de la carta del salario del pastor.
///
/// Es la costumbre de EE. UU. para una carta que va a un arrendador, un banco
/// o una oficina de migración: la iglesia la firma y un notario da fe con su
/// firma y su sello. Así venía en el modelo que mandó la primera iglesia que
/// la pidió, con el año escrito a mano ("…, 2024"); aquí sale el de la fecha
/// de emisión.
///
/// Los colores van fijos y no `.secondary`: el papel es blanco también con la
/// app en oscuro, y el Mac lo dibuja en pantalla con su propia tinta.
struct BloqueNotarioPDF: View {
    let anio: String

    private let tinta = Color(red: 0.11, green: 0.11, blue: 0.12)
    private let gris = Color(red: 0.41, green: 0.41, blue: 0.43)

    private func raya(_ ancho: CGFloat) -> some View {
        Rectangle().fill(gris).frame(width: ancho, height: 0.75)
            .alignmentGuide(.firstTextBaseline) { d in d[.bottom] - 1 }
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: 24) {
            VStack(alignment: .leading, spacing: 12) {
                Text(L.t("Jurado y suscrito ante mí el día", "Sworn and subscribed before me this"))
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    raya(34)
                    Text(L.t("de", "day of"))
                    raya(96)
                    Text(L.t("de \(anio)", ", \(anio)"))
                }
                raya(200).padding(.top, 30)
                Text(L.t("Notario público", "Notary Public")).foregroundStyle(gris)
            }
            .font(.system(size: 11))
            .foregroundStyle(tinta)
            Spacer(minLength: 0)
            RoundedRectangle(cornerRadius: 5)
                .strokeBorder(gris.opacity(0.7), style: StrokeStyle(lineWidth: 0.75, dash: [3, 3]))
                .frame(width: 96, height: 96)
                .overlay(Text(L.t("Sello del notario", "Notary seal"))
                    .font(.system(size: 9)).foregroundStyle(gris)
                    .multilineTextAlignment(.center))
        }
    }
}

// MARK: - Las firmas de la iglesia

/// Bloque de firmas al pie de un documento. Las líneas salen de Ajustes y solo
/// se imprimen las de quien tiene nombre: una raya con un cargo debajo y nadie
/// encima no vale para nada.
struct FirmasPDF: View {
    let iglesia: ConfiguracionIglesia
    /// Las firmas guardadas en ESTE aparato. No viajan: un documento generado
    /// desde otro teléfono sale con la raya en blanco, y eso es lo esperado
    /// (ver `FirmasLocales`).
    var firmas: FirmasLocales = .compartidas

    var body: some View {
        let firmantes = iglesia.firmantes
        if !firmantes.isEmpty {
            VStack(alignment: .leading, spacing: 28) {
                Divider()
                HStack(alignment: .top, spacing: 32) {
                    ForEach(Array(firmantes.enumerated()), id: \.offset) { i, f in
                        VStack(spacing: 6) {
                            // La firma va ENCIMA de la raya, no en lugar de
                            // ella: así el documento se lee igual esté firmado
                            // en la app o a mano sobre el papel, y quien no
                            // tenga firma guardada sigue teniendo dónde firmar.
                            if let imagen = firma(para: i) {
                                Image(plataforma: imagen)
                                    .resizable().scaledToFit()
                                    .frame(height: 34)
                                    .frame(maxWidth: .infinity, alignment: .center)
                            } else {
                                Color.clear.frame(height: 34)
                            }
                            Rectangle().fill(.secondary.opacity(0.5))
                                .frame(height: 0.75)
                            Text(f.nombre).font(.caption.weight(.semibold))
                            Text(f.cargo).font(.caption2).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
        }
    }

    /// `firmantes` va en orden pastor, tesorero, secretario, y solo trae a los
    /// que tienen nombre: por eso no vale el índice para saber quién es cada
    /// uno. Se compara con el nombre configurado.
    private func firma(para indice: Int) -> ImagenPlataforma? {
        let f = iglesia.firmantes[indice]
        if f.nombre == iglesia.tesoreroNombre { return firmas.imagen(.tesorero) }
        if f.nombre == iglesia.pastorNombre { return firmas.imagen(.pastor) }
        return nil
    }
}

// MARK: - El pie

/// Pie institucional: la línea libre de Ajustes, con los datos de contacto.
struct PieInstitucionalPDF: View {
    let iglesia: ConfiguracionIglesia

    private var contacto: String {
        [iglesia.direccion, iglesia.telefono, iglesia.correo]
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            if !contacto.isEmpty {
                Text(contacto).font(.caption2).foregroundStyle(.secondary)
            }
            if !iglesia.pieInstitucional.isEmpty {
                Text(iglesia.pieInstitucional).font(.caption2).foregroundStyle(.secondary)
            }
            if !iglesia.idFiscal.isEmpty {
                Text(L.t("ID fiscal: \(iglesia.idFiscal)", "Tax ID: \(iglesia.idFiscal)"))
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - El membrete, a solas

/// **Cómo queda el membrete con lo que hay escrito en Ajustes.**
///
/// La fila "Vista previa del PDF" de Ajustes · Institución llevaba desde
/// siempre en "Próximamente". No hacía falta inventar nada para cumplirla: los
/// documentos ya se arman con estas mismas piezas —`LogoMembrete`, `FirmasPDF`,
/// `PieInstitucionalPDF`—, así que la previa es literalmente lo que va a salir
/// impreso, sin datos de ejemplo de por medio.
///
/// El cuerpo es una franja gris y no un texto falso: **lo que esta pantalla
/// configura es el marco**, no lo que va dentro. Poner una carta inventada
/// ahí invitaría a revisar la prosa en vez del membrete, que es lo que se está
/// mirando.
struct MembreteHojaPDF: View {
    var iglesia: ConfiguracionIglesia = ConfiguracionIglesiaViewModel.compartido.config

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .center, spacing: 4) {
                LogoMembrete(alto: 60)
                if !iglesia.nombre.isEmpty {
                    Text(iglesia.nombre).font(.system(.title3, design: .serif).weight(.bold))
                }
                if !iglesia.ubicacionLegible.isEmpty {
                    Text(iglesia.ubicacionLegible).font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity)
            .multilineTextAlignment(.center)
            .padding(.bottom, 20)

            Divider().padding(.bottom, 24)

            // El hueco del documento. Cuatro rayas y no un párrafo de mentira:
            // aquí se mira el marco.
            // El ancho útil de la hoja: la página menos sus dos márgenes. Se
            // calcula y no se escribe a mano para que las rayas sigan al papel
            // si algún día cambia el margen.
            let util = PDFExport.anchoCarta - 96
            VStack(alignment: .leading, spacing: 10) {
                ForEach([1.0, 0.94, 0.97, 0.62], id: \.self) { proporcion in
                    RoundedRectangle(cornerRadius: 3)
                        .fill(.secondary.opacity(0.16))
                        .frame(width: util * proporcion, height: 11)
                }
            }
            .padding(.bottom, 36)

            FirmasPDF(iglesia: iglesia)
            Spacer(minLength: 24)
            PieInstitucionalPDF(iglesia: iglesia)
        }
        .padding(48)
        .frame(width: PDFExport.anchoCarta, alignment: .leading)
    }
}

// MARK: - Acta

/// La hoja de un acta. Lleva lo que el formulario recoge y la pantalla enseña,
/// más el bloque de firmas que el pie de Ajustes lleva prometiendo.
///
/// Vive aquí y no con la carta porque es la que el Mac necesitaba ya: el acta
/// se redacta y se firma en el Mac igual que en el iPhone, y sin esta hoja no
/// había forma de sacarla en papel. La carta sigue en `SecretariaPDF.swift`
/// porque depende de `CartaEnEdicion`, que es de la pantalla de iOS.
struct ActaHojaPDF: HojaPaginadaPDF {
    let acta: Acta
    let iglesia: ConfiguracionIglesia
    let firmas: FirmasLocales
    /// Repartir obliga a medir, y medir es dibujar fuera de pantalla: se hace
    /// una vez al crear la hoja y no en cada `body`.
    private(set) var repartida = HojaRepartida.vacia

    init(acta: Acta,
         iglesia: ConfiguracionIglesia = ConfiguracionIglesiaViewModel.compartido.config,
         firmas: FirmasLocales = .compartidas) {
        self.acta = acta
        self.iglesia = iglesia
        self.firmas = firmas
        repartida = armar().repartir()
    }

    var body: some View { juntas }

    private func armar() -> ArmadoHoja {
        var h = ArmadoHoja(margen: 48, marca: false)
        h.poner(VStack(alignment: .center, spacing: 4) {
            LogoMembrete(alto: 52)
            Text(L.t("ACTA · \(acta.tipo.etiqueta.uppercased())",
                     "MINUTES · \(acta.tipo.etiqueta.uppercased())"))
                .font(.system(.title3, design: .serif).weight(.bold))
                .multilineTextAlignment(.center)
            Text(L.t("\(iglesia.nombre) · Acta \(acta.folio)",
                     "\(iglesia.nombre) · Minutes \(acta.folio)"))
                .font(.caption).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            if !acta.fecha.isEmpty {
                Text(Fechas.diaLegible(acta.fecha))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .multilineTextAlignment(.center), margen: 0)

        h.poner(Divider(), margen: 20)

        // **El quórum, que es lo único que el cuerpo no dice.** Aquí
        // hubo primero una tabla con lugar, hora, quién preside, presentes
        // y ausentes: al verla impresa resultó que `Acta.cuerpo` ya narra
        // todo eso, así que el acta salía diciendo dos veces la lista de
        // asistentes. El cuerpo manda; esta línea completa lo que le falta.
        if acta.quorum {
            h.poner(Text(L.t("Se declara quórum.", "Quorum declared."))
                .font(.caption).foregroundStyle(.secondary), margen: 20)
        }

        // El cuerpo se parte por renglones y, si hace falta, entre palabras:
        // un acta larga sigue en la página siguiente sin perder una línea.
        if !acta.cuerpo.isEmpty {
            h.texto(acta.cuerpo, margen: 20, interlineado: 5) {
                AnyView($0.font(.subheadline).lineSpacing(5)
                    .fixedSize(horizontal: false, vertical: true))
            }
        }

        if !acta.items.isEmpty {
            h.poner(Text(L.t("ACUERDOS", "AGREEMENTS"))
                .font(.caption.weight(.bold)).foregroundStyle(.secondary),
                    margen: 20, arrastra: true)
            // **El número cabe entero.** La columna medía 20 puntos, que dan
            // para «9.» y no para «10.»: del décimo acuerdo en adelante salía
            // «…» en lugar del número (QA, 12-oct).
            let ancho: CGFloat = acta.items.count >= 10 ? 28 : 20
            for (idx, item) in acta.items.enumerated() {
                h.poner(HStack(alignment: .top, spacing: 10) {
                    Text("\(idx + 1).")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Paleta.brand)
                        .frame(width: ancho, alignment: .trailing)
                    Text(item.texto).font(.subheadline).lineSpacing(4)
                        .fixedSize(horizontal: false, vertical: true)
                }, margen: 10)
            }
        }

        // Las firmas y el pie, al fondo de la última página. Lo último del
        // acta baja con ellas: una hoja con firmas y nada encima no dice qué
        // se firmó.
        h.arrastrarUltimo()
        h.poner(VStack(alignment: .leading, spacing: 20) {
            Divider()
            HStack(alignment: .top, spacing: 32) {
                ForEach(RolFirmaActa.allCases) { rol in
                    FirmaEnLinea(nombre: nombre(rol), cargo: rol.etiqueta,
                                 imagen: imagen(rol), fechaFirma: fechaFirma(rol))
                        .frame(maxWidth: .infinity)
                }
            }
            PieInstitucionalPDF(iglesia: iglesia)
        }, margen: 44, alFondo: true)
        return h
    }

    /// Quién ocupa cada rol. Del acta, no de Ajustes: quien presidió esa
    /// reunión puede no ser el pastor, y el acta ya lo guarda.
    private func nombre(_ rol: RolFirmaActa) -> String {
        switch rol {
        case .preside:    return acta.preside.isEmpty ? iglesia.pastorNombre : acta.preside
        case .secretario: return acta.secretario.isEmpty ? iglesia.secretarioNombre : acta.secretario
        case .testigo:    return ""
        }
    }

    /// La rúbrica guardada solo si quien ocupa el rol es la persona de Ajustes
    /// que la dibujó, y solo si el acta consta como firmada por ese rol: una
    /// firma estampada en un acta que nadie ha firmado es exactamente lo que un
    /// acta no puede hacer.
    private func imagen(_ rol: RolFirmaActa) -> ImagenPlataforma? {
        guard firmo(rol) else { return nil }
        let quien = nombre(rol)
        if quien == iglesia.pastorNombre { return firmas.imagen(.pastor) }
        if quien == iglesia.tesoreroNombre { return firmas.imagen(.tesorero) }
        return nil
    }

    private func firmo(_ rol: RolFirmaActa) -> Bool {
        acta.firmas.first { $0.rol == rol }?.firmado ?? false
    }

    private func fechaFirma(_ rol: RolFirmaActa) -> String? {
        acta.firmas.first { $0.rol == rol && $0.firmado }?.fecha
    }
}

// MARK: - Páginas

/// **Un documento que sabe en qué páginas se reparte.** La vista previa las
/// enseña sueltas, como un visor de PDF, y no como una tira pegada: sin eso no
/// se ve dónde acaba una hoja y empieza la siguiente.
protocol DocumentoPaginado: View {
    associatedtype Pagina: View
    var numeroDePaginas: Int { get }
    func pagina(_ i: Int) -> Pagina
}

/// Un trozo de hoja que no se parte entre dos páginas: el membrete, una
/// tarjeta de cifras, un título, una fila de tabla.
struct BloqueHoja {
    let vista: AnyView
    let alto: CGFloat
    /// El aire encima. Se pierde cuando el bloque abre página: arriba ya está
    /// el margen del papel.
    var margen: CGFloat
    /// La tabla a la que pertenece la fila, si esa tabla tiene cabecera de
    /// columnas: la cabecera se repite arriba cuando la tabla sigue en la
    /// página siguiente. Una tabla que continúa sin decir qué columna es cada
    /// cifra no se lee.
    var tabla: String? = nil
    /// No se queda solo al pie de una página: baja con lo que lo sigue. Lo
    /// llevan los títulos, las cabeceras de columnas y el último párrafo de
    /// una carta, que no deja la firma sola en la hoja siguiente.
    var arrastra = false
    /// Va al fondo de la página y no detrás de lo anterior: las firmas y el
    /// pie institucional de un acta o de una carta.
    var alFondo = false
    /// Para lo que sí se puede partir —un párrafo, una tabla que va dentro de
    /// otra pieza—: con el alto que queda en la página, la parte que cabe y
    /// el resto. `nil` si no cabe ni la primera pieza.
    var partir: (@MainActor (CGFloat) -> (BloqueHoja, BloqueHoja)?)? = nil
}

/// **Las hojas se reparten en páginas carta, y se reparten sabiendo qué hay
/// en ellas.**
///
/// Antes cada hoja era UNA vista larga, y `PDFExport.render` la cortaba cada
/// 792 puntos sin mirar: la segunda página arrancaba pegada al borde, sin
/// margen, y el corte caía donde cayera —en mitad de una fila de cifras, de un
/// acuerdo del acta, de un renglón de una carta—. La vista previa ni siquiera
/// cortaba: enseñaba la tira entera (Iván, 12-oct).
///
/// Ahora la hoja se describe como bloques que se miden con `ImageRenderer` —el
/// mismo motor que hace el PDF— y se llenan las páginas de arriba abajo con lo
/// que quepa. Cada página mide 792 exactos, así que el corte de `PDFExport` cae
/// siempre en la junta entre dos y no hay que tocarlo. Es lo que ya hacía la
/// hoja de culto, escrito una vez para todas las demás.
@MainActor
struct ArmadoHoja {
    /// El aire entre secciones de los reportes, el de su `VStack` de antes.
    static let aire: CGFloat = 22
    /// Lo mínimo entre lo último de la página y el pie.
    static let aireAntesDelPie: CGFloat = 16
    /// Menos de esto al pie no merece empezar un párrafo: se baja entero.
    static let minimoParaPartir: CGFloat = 40

    let margenPapel: CGFloat
    /// El margen de los lados, si no es el mismo que el de arriba y abajo: la
    /// hoja de reportes del Mac lleva 52 a los lados y 48 arriba.
    let lateral: CGFloat
    /// «Generado por Tamio» al pie. Lo llevan los reportes; una carta o un
    /// acta, que firma la iglesia, no.
    let marca: Bool
    /// El ancho útil: la página menos sus dos márgenes.
    let util: CGFloat

    private(set) var bloques: [BloqueHoja] = []
    private var cabeceras: [String: BloqueHoja] = [:]

    init(margen: CGFloat = Esp.hoja, lateral: CGFloat? = nil, marca: Bool = true) {
        margenPapel = margen
        self.lateral = lateral ?? margen
        self.marca = marca
        util = PDFExport.anchoCarta - 2 * (lateral ?? margen)
    }

    mutating func poner(_ v: some View, margen: CGFloat = aire, tabla: String? = nil,
                        arrastra: Bool = false, alFondo: Bool = false) {
        let alto = Self.medir(v, ancho: util)
        // **Lo que no dibuja nada no se pone.** El pie institucional de una
        // iglesia sin dirección ni teléfono mide cero, pero su aire de encima
        // seguía contando: a la carta le faltaban seis puntos para cerrar en
        // la segunda hoja y abría una tercera en blanco solo para él (QA,
        // 12-oct).
        guard alto > 0 else { return }
        bloques.append(BloqueHoja(vista: AnyView(v), alto: alto, margen: margen,
                                  tabla: tabla, arrastra: arrastra, alFondo: alFondo))
    }

    /// La cabecera de columnas de `tabla`: va en su sitio y se guarda para
    /// repetirla en cada página donde la tabla siga.
    mutating func cabecera(_ v: some View, de tabla: String, margen: CGFloat = aire) {
        let antes = bloques.count
        poner(v, margen: margen, arrastra: true)
        guard bloques.count > antes else { return }
        cabeceras[tabla] = BloqueHoja(vista: AnyView(v), alto: bloques[bloques.count - 1].alto,
                                      margen: 0, arrastra: true)
    }

    /// Algo hecho de `n` piezas que no se parten y que sí se puede partir
    /// entre ellas. `vista` dibuja un tramo de piezas.
    mutating func partible(_ n: Int, margen: CGFloat, arrastra: Bool = false,
                           vista: @escaping @MainActor (Range<Int>) -> AnyView) {
        guard n > 0 else { return }
        var b = Self.trozo(0..<n, margen: margen, ancho: util, vista: vista)
        b.arrastra = arrastra
        bloques.append(b)
    }

    /// **Un párrafo que se parte entre palabras y no a media línea.** Se busca
    /// cuántas palabras caben en lo que queda de página, midiendo: con el
    /// mismo ancho, las primeras N palabras se acomodan en renglones igual que
    /// dentro del párrafo entero, así que el corte cae al final de un renglón
    /// y en la página siguiente el párrafo sigue como si nada.
    mutating func parrafo(_ texto: String, margen: CGFloat, arrastra: Bool = false,
                          estilo: @escaping @MainActor (Text) -> AnyView) {
        let palabras = texto.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        partible(palabras.count, margen: margen, arrastra: arrastra) { r in
            estilo(Text(palabras[r].joined(separator: " ")))
        }
    }

    /// Un texto de varios renglones: cada renglón es un párrafo que se puede
    /// partir, y un renglón vacío deja el hueco de una línea. Es como se
    /// escriben el cuerpo de una carta y el de un acta.
    mutating func texto(_ s: String, margen: CGFloat, interlineado: CGFloat,
                        estilo: @escaping @MainActor (Text) -> AnyView) {
        let hueco = Self.medir(estilo(Text(" ")), ancho: util) + interlineado
        var siguiente = margen
        var primero = true
        for renglon in s.components(separatedBy: "\n") {
            if renglon.trimmingCharacters(in: .whitespaces).isEmpty {
                if !primero { siguiente += hueco }
                continue
            }
            parrafo(renglon, margen: siguiente, estilo: estilo)
            primero = false
            siguiente = interlineado
        }
    }

    /// Marca el último bloque puesto para que no se quede solo al pie.
    mutating func arrastrarUltimo() {
        if !bloques.isEmpty { bloques[bloques.count - 1].arrastra = true }
    }

    private static func trozo(_ r: Range<Int>, margen: CGFloat, ancho: CGFloat,
                              vista: @escaping @MainActor (Range<Int>) -> AnyView) -> BloqueHoja {
        let v = vista(r)
        var b = BloqueHoja(vista: v, alto: medir(v, ancho: ancho), margen: margen)
        guard r.count > 1 else { return b }
        b.partir = { espacio in
            var bajo = r.lowerBound + 1, alto = r.upperBound - 1
            var mejor: Int?
            while bajo <= alto {
                let medio = (bajo + alto) / 2
                if medir(vista(r.lowerBound..<medio), ancho: ancho) <= espacio {
                    mejor = medio; bajo = medio + 1
                } else {
                    alto = medio - 1
                }
            }
            guard let k = mejor else { return nil }
            return (trozo(r.lowerBound..<k, margen: margen, ancho: ancho, vista: vista),
                    trozo(k..<r.upperBound, margen: 0, ancho: ancho, vista: vista))
        }
        return b
    }

    /// Llena las páginas de arriba abajo.
    func repartir() -> HojaRepartida {
        let total = PDFExport.altoCarta - 2 * margenPapel
        // Sin marca, una hoja que cabe en una página no lleva pie: ni «Página
        // 1 de 1» ni un hueco reservado para él. Una carta que antes cabía
        // justa tiene que seguir cabiendo.
        if !marca {
            let una = llenar(total)
            if una.count == 1 {
                return HojaRepartida(paginas: una, margen: margenPapel, lateral: lateral,
                                     marca: marca, conPie: false, disponible: total)
            }
        }
        let disponible = total - Self.aireAntesDelPie
            - Self.medir(PieHoja(numero: 9, de: 9, marca: true), ancho: util)
        return HojaRepartida(paginas: llenar(disponible), margen: margenPapel, lateral: lateral,
                             marca: marca, conPie: true, disponible: disponible)
    }

    /// Las páginas sin pie ni márgenes, para la hoja que pone los suyos.
    func paginas(de alto: CGFloat) -> [[BloqueHoja]] { llenar(alto) }

    private func llenar(_ disponible: CGFloat) -> [[BloqueHoja]] {
        func alto(_ p: [BloqueHoja]) -> CGFloat {
            p.enumerated().reduce(0) { $0 + $1.element.alto + ($1.offset == 0 ? 0 : $1.element.margen) }
        }
        var paginas: [[BloqueHoja]] = [[]]
        var usado: CGFloat = 0
        var cola = bloques
        var i = 0
        // Recién abierta por este mismo bloque: si tampoco cabe aquí, se queda
        // y se recorta. Sin esto, un bloque más alto que una hoja abriría
        // páginas para siempre.
        var abierta = false
        while i < cola.count {
            let b = cola[i]
            let actual = paginas[paginas.count - 1]
            let aire = actual.isEmpty ? 0 : b.margen
            if usado + aire + b.alto <= disponible {
                paginas[paginas.count - 1].append(b)
                usado += aire + b.alto
                i += 1; abierta = false
                continue
            }
            let resto = disponible - usado - aire
            if let partir = b.partir, resto >= Self.minimoParaPartir, let (cabeza, cola2) = partir(resto) {
                var cabeza = cabeza; cabeza.margen = b.margen
                var resto = cola2; resto.tabla = b.tabla; resto.arrastra = b.arrastra; resto.alFondo = b.alFondo
                paginas[paginas.count - 1].append(cabeza)
                paginas.append([])
                usado = 0
                cola[i] = resto
                abierta = false
                continue
            }
            if actual.isEmpty || abierta {
                paginas[paginas.count - 1].append(b)
                usado += aire + b.alto
                i += 1; abierta = false
                continue
            }
            // Lo que arrastra baja con el bloque: un «Resumen mensual» solo
            // al pie, con la tabla en la página siguiente, se lee como una
            // sección vacía.
            var pagina = actual
            var bajan: [BloqueHoja] = []
            while let ultimo = pagina.last, ultimo.arrastra, pagina.count > 1 {
                bajan.insert(pagina.removeLast(), at: 0)
            }
            paginas[paginas.count - 1] = pagina
            var nueva = bajan
            if bajan.isEmpty, let t = b.tabla, let c = cabeceras[t] { nueva.append(c) }
            paginas.append(nueva)
            usado = alto(nueva)
            abierta = true
        }
        return paginas
    }

    /// El alto con el ancho útil ya fijado y el tamaño de letra de serie: el
    /// papel no crece con el texto grande de quien lo mira, y la página que se
    /// enseña tiene que medir lo mismo que la que se midió.
    static func medir(_ vista: some View, ancho: CGFloat) -> CGFloat {
        let r = ImageRenderer(content: vista
            .frame(width: ancho, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .environment(\.colorScheme, .light)
            .dynamicTypeSize(.large))
        r.proposedSize = .init(width: ancho, height: nil)
        var alto: CGFloat = 0
        // Solo se lee el tamaño; no se dibuja nada.
        r.render { tam, _ in alto = tam.height }
        return ceil(alto)
    }
}

/// Las páginas ya repartidas de una hoja.
struct HojaRepartida {
    let paginas: [[BloqueHoja]]
    let margen: CGFloat
    var lateral: CGFloat
    let marca: Bool
    let conPie: Bool
    /// El alto para el contenido, ya sin el pie.
    let disponible: CGFloat

    /// Lo que lleva una hoja mientras se arma, antes de repartirla.
    static let vacia = HojaRepartida(paginas: [[]], margen: 0, lateral: 0, marca: false,
                                     conPie: false, disponible: 0)
}

/// El pie de cada página: «Generado por Tamio» si la hoja lo lleva, y el
/// número cuando hay más de una.
struct PieHoja: View {
    let numero: Int
    let de: Int
    let marca: Bool
    var body: some View {
        HStack {
            if marca { Text(L.t("Generado por Tamio", "Generated by Tamio")) }
            Spacer()
            // «Página 1 de 1» no dice nada.
            if de > 1 { Text(L.t("Página \(numero) de \(de)", "Page \(numero) of \(de)")) }
        }
        .font(.caption2).foregroundStyle(.tertiary)
    }
}

/// Una página suelta, a tamaño carta exacto.
struct PaginaHoja: View {
    let hoja: HojaRepartida
    let indice: Int

    var body: some View {
        let bloques = hoja.paginas[indice]
        let util = PDFExport.anchoCarta - 2 * hoja.lateral
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(bloques.indices.filter { !bloques[$0].alFondo }, id: \.self) { j in
                    bloque(bloques, j, util)
                }
                Spacer(minLength: 0)
                ForEach(bloques.indices.filter { bloques[$0].alFondo }, id: \.self) { j in
                    bloque(bloques, j, util)
                }
            }
            .frame(width: util, height: hoja.disponible, alignment: .top)
            if hoja.conPie {
                Spacer(minLength: 0)
                PieHoja(numero: indice + 1, de: hoja.paginas.count, marca: hoja.marca)
            }
        }
        .padding(.vertical, hoja.margen)
        .padding(.horizontal, hoja.lateral)
        // **792 exactos, pase lo que pase.** Si una página midiera 792,4 por
        // un redondeo, `PDFExport` cortaría la siguiente a media línea.
        .frame(width: PDFExport.anchoCarta, height: PDFExport.altoCarta, alignment: .top)
        .background(Color.white)
        .clipped()
        .environment(\.colorScheme, .light)   // el papel siempre en claro
        .dynamicTypeSize(.large)
    }

    private func bloque(_ bloques: [BloqueHoja], _ j: Int, _ util: CGFloat) -> some View {
        bloques[j].vista
            .frame(width: util, alignment: .leading)
            .padding(.top, j == 0 ? 0 : bloques[j].margen)
    }
}

/// Una hoja hecha con `ArmadoHoja`: sus páginas, sueltas o juntas.
protocol HojaPaginadaPDF: DocumentoPaginado where Pagina == PaginaHoja {
    var repartida: HojaRepartida { get }
}

extension HojaPaginadaPDF {
    var numeroDePaginas: Int { repartida.paginas.count }

    func pagina(_ i: Int) -> PaginaHoja { PaginaHoja(hoja: repartida, indice: i) }

    /// Las páginas una encima de otra y sin hueco: es lo que `PDFExport`
    /// corta de 792 en 792. Es el `body` de cada hoja.
    var juntas: some View {
        VStack(spacing: 0) {
            ForEach(0..<numeroDePaginas, id: \.self) { i in pagina(i) }
        }
        .frame(width: PDFExport.anchoCarta)
    }
}

// MARK: - Saldos por fondo (F8)

/// **La hoja de «Saldos por fondo»** (F8 nota 3): el membrete de los reportes,
/// la tabla por fondo cerrando en el «Saldo de tesorería», los restringidos
/// aparte —es lo que pregunta un auditor— y los traspasos con su acta. Firmas
/// al pie, como el Estado financiero. Vive aquí y no con los reportes del
/// iPhone porque el Mac la imprime igual.
struct SaldosFondoHojaPDF: HojaPaginadaPDF {
    let r: ReporteFondos
    let repartida: HojaRepartida

    init(r: ReporteFondos, folioActa: (String?) -> String? = { _ in nil },
         iglesia: ConfiguracionIglesia = ConfiguracionIglesiaViewModel.compartido.config) {
        self.r = r
        self.repartida = Self.armar(r, folioActa, iglesia).repartir()
    }

    var body: some View { juntas }

    /// Medido en la vista previa: con 78 y el tipo a 66, a «Fondo» le quedaban
    /// 36 puntos y salía «Fon…»; con 66, «$53,383…». A 72 caben las cifras de
    /// cinco dígitos sueltas pero no las de la fila del total, en negrita. A 76
    /// todas iguales caben, y el nombre del fondo baja a dos renglones si no
    /// cabe en uno.
    private static let ancho: CGFloat = 76

    private static func armar(_ r: ReporteFondos, _ folioActa: (String?) -> String?,
                              _ iglesia: ConfiguracionIglesia) -> ArmadoHoja {
        var h = ArmadoHoja()
        let general = L.t("Fondo general", "General fund")
        func nombre(_ s: SaldoFondo) -> String {
            guard let f = s.fondo else { return general }
            return f.activo ? f.nombre : L.t("\(f.nombre) (archivado)", "\(f.nombre) (archived)")
        }
        func tipo(_ s: SaldoFondo) -> String {
            guard let f = s.fondo else { return "—" }
            return f.restringido ? L.t("Restringido", "Restricted") : L.t("Libre", "Unrestricted")
        }
        func signo(_ c: Centavos) -> String { c == 0 ? "—" : (c > 0 ? "+" : "−") + Money.fmt(abs(c)) }

        h.poner(HStack(alignment: .top, spacing: 14) {
            LogoMembrete()
            VStack(alignment: .leading, spacing: 4) {
                Text(L.t("Saldos por fondo", "Fund balances")).font(.system(.title, design: .serif).weight(.bold))
                Text(r.periodo).font(.headline).foregroundStyle(.secondary)
                // C16. El del año junta meses cerrados y abiertos: sin línea.
                if !r.anual, let l = CandadoDeMeses.compartido.linea(CandadoDeMeses.periodo(r.desde)) {
                    Text(l.texto).font(.subheadline.weight(.semibold))
                }
                if !iglesia.membrete.isEmpty {
                    Text(iglesia.membrete).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }, margen: 0)
        h.poner(Divider())

        let alEmpezar = r.anual ? L.t("AL 1 DE ENERO", "AS OF JAN 1") : L.t("SALDO ANTERIOR", "PREVIOUS")
        h.cabecera(VStack(spacing: 0) {
            HStack(spacing: 3) {
                Text(L.t("FONDO", "FUND")).frame(maxWidth: .infinity, alignment: .leading)
                Text(alEmpezar).fixedSize(horizontal: false, vertical: true).frame(width: ancho, alignment: .trailing)
                Text(L.t("ENTRADAS", "IN")).frame(width: ancho, alignment: .trailing)
                Text(L.t("SALIDAS", "OUT")).frame(width: ancho, alignment: .trailing)
                Text(L.t("TRASPASOS", "TRANSFERS")).frame(width: ancho, alignment: .trailing)
                Text(L.t("SALDO FINAL", "ENDING")).frame(width: ancho, alignment: .trailing)
            }
            .font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            .padding(.bottom, 6)
            Divider()
        }, de: "fondos")
        for s in r.saldos {
            h.poner(VStack(spacing: 0) {
                HStack(spacing: 3) {
                    // **El tipo, debajo del nombre y no en su columna**: con
                    // la columna, en el iPad salía «Benevo-lencia» partido.
                    VStack(alignment: .leading, spacing: 1) {
                        Text(nombre(s)).lineLimit(2)
                        if s.fondo != nil {
                            Text(tipo(s)).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Text(Money.saldo(s.anterior)).cifraEnHoja().frame(width: ancho, alignment: .trailing)
                    Text(Money.fmt(s.entradas)).cifraEnHoja().frame(width: ancho, alignment: .trailing)
                    Text(Money.fmt(s.salidas)).cifraEnHoja().frame(width: ancho, alignment: .trailing)
                    Text(signo(s.traspasos)).cifraEnHoja().frame(width: ancho, alignment: .trailing)
                    Text(Money.saldo(s.final)).fontWeight(.semibold)
                        .foregroundStyle(s.final < 0 ? Paleta.negativo : .primary)
                        .cifraEnHoja().frame(width: ancho, alignment: .trailing)
                }
                .font(.caption).monospacedDigit()
                .padding(.vertical, 6)
                Divider()
            }, margen: 0, tabla: "fondos")
        }
        h.poner(HStack(spacing: 3) {
            Text(L.t("Saldo de tesorería", "Treasury balance")).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
            Text(Money.saldo(r.anterior)).cifraEnHoja().frame(width: ancho, alignment: .trailing)
            Text(Money.fmt(r.entradas)).cifraEnHoja().frame(width: ancho, alignment: .trailing)
            Text(Money.fmt(r.salidas)).cifraEnHoja().frame(width: ancho, alignment: .trailing)
            Text(Money.fmt(0)).cifraEnHoja().frame(width: ancho, alignment: .trailing)
            Text(Money.saldo(r.final)).cifraEnHoja().frame(width: ancho, alignment: .trailing)
        }
        .font(.caption.weight(.bold)).monospacedDigit()
        .padding(.vertical, 7), margen: 0, tabla: "fondos")

        var nota = L.t("Libre: apartado por decisión de la junta. Restringido: el donante indicó para qué se usa. Los traspasos mueven dinero entre fondos; no son ingresos ni gastos y suman $0.00.",
                       "Unrestricted: set aside by the board. Restricted: the donor said what it’s for. Transfers move money between funds; they aren’t income or expenses and add up to $0.00.")
        if r.pendientes > 0 {
            nota += " " + (r.pendientes == 1
                ? L.t("No incluye 1 movimiento del periodo que espera visto bueno.",
                      "Excludes 1 transaction from the period awaiting approval.")
                : L.t("No incluye \(r.pendientes) movimientos del periodo que esperan visto bueno.",
                      "Excludes \(r.pendientes) transactions from the period awaiting approval."))
        }
        h.poner(Text(nota).font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true),
                margen: 10)

        if !r.restringidos.isEmpty {
            h.poner(Text(L.t("Fondos restringidos", "Restricted funds")).font(.headline), arrastra: true)
            h.cabecera(VStack(spacing: 0) {
                HStack {
                    Text(L.t("FONDO", "FUND")).frame(width: 150, alignment: .leading)
                    Text(L.t("PARA QUÉ", "PURPOSE")).frame(maxWidth: .infinity, alignment: .leading)
                    Text(L.t("SALDO FINAL", "ENDING")).frame(width: 100, alignment: .trailing)
                }
                .font(.caption2.weight(.semibold)).foregroundStyle(.secondary).padding(.bottom, 6)
                Divider()
            }, de: "restringidos", margen: 8)
            for s in r.restringidos {
                h.poner(VStack(spacing: 0) {
                    HStack {
                        Text(nombre(s)).lineLimit(1).frame(width: 150, alignment: .leading)
                        Text(s.fondo?.proposito ?? "—").lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                        Text(Money.saldo(s.final)).foregroundStyle(s.final < 0 ? Paleta.negativo : .primary)
                            .cifraEnHoja().frame(width: 100, alignment: .trailing)
                    }
                    .font(.caption).monospacedDigit().padding(.vertical, 6)
                    Divider()
                }, margen: 0, tabla: "restringidos")
            }
            h.poner(HStack {
                Text(L.t("Total restringido", "Total restricted")).frame(maxWidth: .infinity, alignment: .leading)
                Text(Money.saldo(r.restringidos.reduce(0) { $0 + $1.final })).cifraEnHoja()
                    .frame(width: 100, alignment: .trailing)
            }
            .font(.caption.weight(.bold)).monospacedDigit().padding(.vertical, 7), margen: 0, tabla: "restringidos")
        }

        h.poner(Text(L.t("Traspasos del periodo", "Transfers in the period")).font(.headline), arrastra: true)
        if r.traspasos.isEmpty {
            h.poner(Text(L.t("Ninguno.", "None.")).font(.caption).foregroundStyle(.secondary), margen: 8)
        } else {
            let fecha = L.formateador(L.t("d MMM", "MMM d"))
            h.cabecera(VStack(spacing: 0) {
                HStack(spacing: 6) {
                    Text(L.t("FECHA", "DATE")).frame(width: 50, alignment: .leading)
                    Text(L.t("DE", "FROM")).frame(width: 100, alignment: .leading)
                    Text(L.t("A", "TO")).frame(width: 100, alignment: .leading)
                    Text(L.t("MOTIVO", "REASON")).frame(maxWidth: .infinity, alignment: .leading)
                    Text(L.t("ACTA", "MINUTES")).frame(width: 90, alignment: .leading)
                    Text(L.t("IMPORTE", "AMOUNT")).frame(width: 80, alignment: .trailing)
                }
                .font(.caption2.weight(.semibold)).foregroundStyle(.secondary).padding(.bottom, 6)
                Divider()
            }, de: "traspasos", margen: 8)
            let fondos = r.saldos.compactMap(\.fondo)
            func n(_ id: String?) -> String { id.flatMap { i in fondos.first { $0.id == i }?.nombre } ?? general }
            for t in r.traspasos {
                h.poner(VStack(spacing: 0) {
                    HStack(spacing: 6) {
                        Text(fecha.string(from: t.fecha).replacingOccurrences(of: ".", with: ""))
                            .frame(width: 50, alignment: .leading)
                        Text(n(t.de)).lineLimit(1).frame(width: 100, alignment: .leading)
                        Text(n(t.a)).lineLimit(1).frame(width: 100, alignment: .leading)
                        Text(t.motivo ?? "—").lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                        Text(folioActa(t.acta) ?? "—").lineLimit(1).frame(width: 90, alignment: .leading)
                        Text(Money.fmt(t.monto)).cifraEnHoja().frame(width: 80, alignment: .trailing)
                    }
                    .font(.caption).monospacedDigit().padding(.vertical, 6)
                    Divider()
                }, margen: 0, tabla: "traspasos")
            }
        }

        h.poner(FirmasPDF(iglesia: iglesia))
        h.poner(PieInstitucionalPDF(iglesia: iglesia))
        return h
    }
}

extension View {
    /// Una cifra en columna fija no se parte en dos renglones (ver
    /// `cifraDeColumna` en los reportes del iPhone; esta hoja la imprime
    /// también el Mac).
    func cifraEnHoja() -> some View { lineLimit(1) }
}

/// **«Por fondo» dentro del Estado financiero** (F8 nota 4): después del saldo
/// de tesorería, cada fondo con su tipo y su saldo final, y una línea con los
/// traspasos del periodo. Sin fondos creados no se pone. La usan la hoja del
/// iPhone y la del Mac.
struct SeccionPorFondoPDF: View {
    let r: ReporteFondos

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L.t("Por fondo", "By fund")).font(.headline)
            VStack(spacing: 0) {
                ForEach(r.saldos) { s in
                    HStack {
                        Text(s.fondo?.nombre ?? L.t("Fondo general", "General fund"))
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(s.fondo.map { $0.restringido ? L.t("Restringido", "Restricted") : L.t("Libre", "Unrestricted") } ?? "—")
                            .foregroundStyle(.secondary).frame(width: 110, alignment: .leading)
                        Text(Money.saldo(s.final)).foregroundStyle(s.final < 0 ? Paleta.negativo : .primary)
                            .cifraEnHoja().frame(width: 130, alignment: .trailing)
                    }
                    .font(.subheadline).monospacedDigit().padding(.vertical, 6)
                    Divider()
                }
                HStack {
                    Text(L.t("Traspasos del periodo: \(r.traspasos.count), \(Money.fmt(r.traspasado))",
                             "Transfers in the period: \(r.traspasos.count), \(Money.fmt(r.traspasado))"))
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.top, 6)
            }
        }
    }
}

// MARK: - Donativo entregado

/// **El comprobante de un donativo que DA la iglesia** (Iván, 2-nov): una ayuda,
/// una ofrenda a un misionero. Sale de un gasto ya capturado —el gasto es el
/// asiento; esto es el papel—: se imprime, quien lo recibe firma «Recibí» y su
/// foto se adjunta al mismo gasto como comprobante. Una hoja.
struct DonativoEntregadoHojaPDF: View {
    let m: Movimiento
    let iglesia: ConfiguracionIglesia
    /// El nombre del fondo, o nada si es del General.
    var fondo: String? = nil

    static func nombreArchivo(_ m: Movimiento) -> String {
        L.t("Donativo-entregado-folio-\(m.folio)", "Donation-given-folio-\(m.folio)")
    }

    /// A quién se le dio: el «Pagado a» del gasto, y si no, la persona.
    private var quien: String {
        [m.pagadoA, m.persona].compactMap { $0?.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty } ?? "—"
    }

    private var concepto: String {
        let cat = Catalogos.etiquetaDeCategoria(m.categoria)
        guard let nota = m.nota?.trimmingCharacters(in: .whitespacesAndNewlines), !nota.isEmpty else { return cat }
        return "\(cat) · \(nota)"
    }

    /// «mil quinientos dólares 00/100» · «one thousand five hundred dollars and 00/100».
    static func conLetra(_ c: Centavos, moneda: String) -> String {
        let f = NumberFormatter()
        f.numberStyle = .spellOut
        f.locale = L.locale
        let enteros = abs(c) / 100, cent = abs(c) % 100
        var numero = f.string(from: NSNumber(value: enteros)) ?? "\(enteros)"
        // Delante del nombre de la moneda, «uno» se apocopa: «un peso»,
        // «veintiún dólares», «treinta y un pesos».
        if L.esEspanol {
            if numero.hasSuffix("veintiuno") { numero = String(numero.dropLast(4)) + "ún" }
            else if numero.hasSuffix("uno") { numero.removeLast() }
        }
        let unidad: String
        switch moneda {
        case "MXN": unidad = L.t(enteros == 1 ? "peso" : "pesos", enteros == 1 ? "peso" : "pesos")
        case "USD": unidad = L.t(enteros == 1 ? "dólar" : "dólares", enteros == 1 ? "dollar" : "dollars")
        default: unidad = moneda
        }
        return L.t("\(numero) \(unidad) \(String(format: "%02d", cent))/100",
                   "\(numero) \(unidad) and \(String(format: "%02d", cent))/100")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(alignment: .top, spacing: 14) {
                LogoMembrete()
                VStack(alignment: .leading, spacing: 4) {
                    if !iglesia.nombre.isEmpty {
                        Text(iglesia.nombre).font(.system(.title2, design: .serif).weight(.bold))
                    }
                    if !iglesia.ubicacionLegible.isEmpty {
                        Text(iglesia.ubicacionLegible).font(.subheadline).foregroundStyle(.secondary)
                    }
                    if !iglesia.idFiscal.isEmpty {
                        Text(L.t("ID fiscal: \(iglesia.idFiscal)", "Tax ID: \(iglesia.idFiscal)"))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 2) {
                    Text("Folio \(m.folio)").font(.subheadline.weight(.semibold)).monospacedDigit()
                    Text(Fechas.diaLegibleLargo(m.fecha)).font(.caption).foregroundStyle(.secondary)
                }
            }

            Divider()

            Text(L.t("Comprobante de donativo entregado", "Receipt for a donation given"))
                .font(.system(.title3, design: .serif).weight(.bold))

            Text(L.t("\(iglesia.nombre.isEmpty ? "La iglesia" : iglesia.nombre) hace constar que el \(Fechas.diaLegibleLargo(m.fecha)) entregó a \(quien) la cantidad de \(Money.fmt(m.monto)) (\(Self.conLetra(m.monto, moneda: iglesia.moneda))) como donativo.",
                     "\(iglesia.nombre.isEmpty ? "The church" : iglesia.nombre) certifies that on \(Fechas.diaLegibleLargo(m.fecha)) it gave \(quien) the amount of \(Money.fmt(m.monto)) (\(Self.conLetra(m.monto, moneda: iglesia.moneda))) as a donation."))
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)

            VStack(spacing: 0) {
                renglon(L.t("Entregado a", "Given to"), quien)
                renglon(L.t("Importe", "Amount"), Money.fmt(m.monto), cifra: true)
                renglon(L.t("Concepto", "Purpose"), concepto)
                renglon(L.t("Forma de entrega", "Paid by"), Catalogos.etiquetaDeMetodo(m.metodo))
                if let fondo { renglon(L.t("Fondo", "Fund"), fondo) }
                if let rfc = m.rfc?.trimmingCharacters(in: .whitespaces), !rfc.isEmpty {
                    renglon(L.t("ID fiscal de quien recibe", "Recipient’s tax ID"), rfc)
                }
                renglon(L.t("Folio del gasto", "Expense folio"), m.folio, ultimo: true)
            }

            // Las dos firmas: la de la iglesia (las de Ajustes, como en las
            // constancias) y la de quien recibe, que es la que hace de recibo.
            FirmasPDF(iglesia: iglesia)
            VStack(spacing: 6) {
                Color.clear.frame(height: 34)
                Rectangle().fill(.secondary.opacity(0.5)).frame(height: 0.75)
                Text(L.t("Recibí: \(quien)", "Received by: \(quien)")).font(.caption.weight(.semibold))
                Text(L.t("Nombre y firma", "Name and signature")).font(.caption2).foregroundStyle(.secondary)
            }
            .frame(width: 240)
            .frame(maxWidth: .infinity, alignment: .center)

            PieInstitucionalPDF(iglesia: iglesia)
        }
        .padding(Esp.hoja)
        .frame(width: PDFExport.anchoCarta, alignment: .leading)
        .background(.white)
        .environment(\.colorScheme, .light)
    }

    private func renglon(_ a: String, _ b: String, cifra: Bool = false, ultimo: Bool = false) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(a).foregroundStyle(.secondary).frame(width: 190, alignment: .leading)
                if cifra {
                    Text(b).fontWeight(.semibold).monospacedDigit().cifraEnHoja()
                } else {
                    Text(b)
                }
                Spacer(minLength: 0)
            }
            .font(.subheadline)
            .padding(.vertical, 7)
            if !ultimo { Divider() }
        }
    }
}

// MARK: - Constancia anual (fiscal)

/// Comprobante de lo aportado en un año. A diferencia del reporte, este sí
/// lleva identificación fiscal de la iglesia y firmas: es el documento que el
/// aportante puede presentar para deducir.
struct ConstanciaHojaPDF: View {
    let aportante: Aportante
    let aportes: [Aporte]
    let anio: Int
    let iglesia: ConfiguracionIglesia
    /// Con fondos, el desglose sale si la persona dio a más de uno (F9). El
    /// Mac deja quitarlo para la tanda entera.
    var desglosar = true

    private var total: Centavos { aportes.reduce(0) { $0 + $1.monto } }

    /// Lo dado a cada fondo, el General primero. Un fondo que este aparato no
    /// conoce cuenta en el General, como en los saldos.
    private var porFondo: [(fondo: Fondo?, monto: Centavos)] {
        let fondos = FondosViewModel.compartido.fondos
        let grupos = Dictionary(grouping: aportes) { a in a.fondo.flatMap { id in fondos.first { $0.id == id }?.id } ?? "" }
        return grupos.map { (k, v) in (fondos.first { $0.id == k }, v.reduce(0) { $0 + $1.monto }) }
            .sorted { ($0.fondo == nil ? 0 : 1, $1.monto) < ($1.fondo == nil ? 0 : 1, $0.monto) }
    }

    private var seccionPorFondo: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L.t("Por fondo", "By fund")).font(.headline)
            VStack(spacing: 0) {
                HStack {
                    Text(L.t("FONDO", "FUND")).frame(maxWidth: .infinity, alignment: .leading)
                    Text(L.t("TIPO", "TYPE")).frame(width: 120, alignment: .leading)
                    Text(L.t("IMPORTE", "AMOUNT")).frame(width: 140, alignment: .trailing)
                }
                .font(.caption2.weight(.semibold)).foregroundStyle(.secondary).padding(.bottom, 6)
                Divider()
                ForEach(Array(porFondo.enumerated()), id: \.offset) { _, f in
                    HStack {
                        Text(f.fondo?.nombre ?? L.t("Fondo general", "General fund"))
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(f.fondo.map { $0.restringido ? L.t("Restringido", "Restricted") : L.t("Libre", "Unrestricted") } ?? "—")
                            .foregroundStyle(.secondary).frame(width: 120, alignment: .leading)
                        Text(Money.fmt(f.monto)).cifraEnHoja().frame(width: 140, alignment: .trailing)
                    }
                    .font(.subheadline).monospacedDigit().padding(.vertical, 6)
                    Divider()
                }
                HStack {
                    Text(L.t("Total", "Total")).fontWeight(.semibold).frame(maxWidth: .infinity, alignment: .leading)
                    Text(Money.fmt(total)).fontWeight(.semibold).cifraEnHoja().frame(width: 140, alignment: .trailing)
                }
                .font(.subheadline).monospacedDigit().padding(.vertical, 6)
            }
            Text(L.t("El desglose por fondo es informativo: el total aportado es el mismo.",
                     "The breakdown by fund is for information: the total given is the same."))
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    /// Suma por concepto: es el desglose que suele pedirse, más útil que
    /// cincuenta renglones sueltos.
    private var porConcepto: [(concepto: String, monto: Centavos)] {
        Dictionary(grouping: aportes, by: \.concepto)
            .map { ($0.key, $0.value.reduce(0) { $0 + $1.monto }) }
            .sorted { $0.monto > $1.monto }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            // **La constancia también.** Este encabezado se escribe con
            // `iglesia.nombre` y no con `membrete`, así que no aparecía al
            // buscar los membretes — y es el documento que la gente lleva a
            // hacer su declaración: el que más falta le hace el logo.
            HStack(alignment: .top, spacing: 14) {
                LogoMembrete()
                VStack(alignment: .leading, spacing: 4) {
                    if !iglesia.nombre.isEmpty {
                        Text(iglesia.nombre)
                            .font(.system(.title2, design: .serif).weight(.bold))
                    }
                    if !iglesia.ubicacionLegible.isEmpty {
                        Text(iglesia.ubicacionLegible).font(.subheadline).foregroundStyle(.secondary)
                    }
                    if !iglesia.idFiscal.isEmpty {
                        Text(L.t("ID fiscal: \(iglesia.idFiscal)", "Tax ID: \(iglesia.idFiscal)"))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
            }

            Divider()

            Text(L.t("Constancia de aportaciones \(String(anio))",
                     "\(String(anio)) giving statement"))
                .font(.system(.title3, design: .serif).weight(.bold))

            VStack(alignment: .leading, spacing: 3) {
                Text(aportante.nombre).font(.headline)
                if !aportante.idFiscal.isEmpty {
                    Text(L.t("ID fiscal: \(aportante.idFiscal)", "Tax ID: \(aportante.idFiscal)"))
                        .font(.caption).foregroundStyle(.secondary)
                }
                if !aportante.direccion.isEmpty {
                    Text(aportante.direccion).font(.caption).foregroundStyle(.secondary)
                }
            }

            Text(L.t("Se hace constar que la persona arriba señalada realizó durante el año \(String(anio)) las aportaciones voluntarias que se detallan a continuación.",
                     "This certifies that the person named above made the following voluntary contributions during \(String(anio))."))
                .font(.subheadline)

            VStack(spacing: 0) {
                ForEach(Array(porConcepto.enumerated()), id: \.offset) { i, fila in
                    HStack {
                        Text(fila.concepto).frame(maxWidth: .infinity, alignment: .leading)
                        Text(Money.fmt(fila.monto)).cifraEnHoja().frame(width: 140, alignment: .trailing)
                    }
                    .font(.subheadline).monospacedDigit()
                    .padding(.vertical, 8)
                    if i < porConcepto.count - 1 { Divider() }
                }
            }

            HStack {
                Text(L.t("Total aportado en \(String(anio))", "Total given in \(String(anio))"))
                    .font(.body.weight(.semibold))
                Spacer()
                Text(Money.fmt(total))
                    .font(.title3.weight(.semibold)).monospacedDigit()
                    .foregroundStyle(Paleta.brand)
            }
            .padding(Esp.tarjeta)
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(.secondary.opacity(0.3)))

            // **F9: por fondo, solo si dio a más de uno.** Con uno solo la
            // constancia queda como siempre; los conceptos y el total no cambian.
            if desglosar && porFondo.count > 1 { seccionPorFondo }

            // **La frase que pide el IRS** (Iván, 2-nov): para deducir un donativo
            // de $250 o más, el recibo tiene que decir si la iglesia dio algo a
            // cambio (Pub. 1771). Solo en las iglesias en dólares, que son las de
            // EE. UU.: en México no aplica.
            if iglesia.moneda == "USD" {
                Text(L.t("La iglesia no entregó bienes ni servicios a cambio de estas aportaciones, salvo beneficios religiosos intangibles.",
                         "No goods or services were provided in exchange for these contributions other than intangible religious benefits."))
                    .font(.subheadline)
            }

            FirmasPDF(iglesia: iglesia)
            PieInstitucionalPDF(iglesia: iglesia)
        }
        .padding(Esp.hoja)
        .frame(width: PDFExport.anchoCarta, alignment: .leading)
        .background(.white)
        .environment(\.colorScheme, .light)
    }
}

// MARK: - Cómo subirlo a QuickBooks (Q4)

/// **La hoja para el contador** (Q4): los pasos de la ayuda de Intuit para
/// importar asientos de diario, con los nombres reales del archivo —cuentas,
/// clases, renglones y la suma de débitos y créditos—. En inglés por omisión
/// (es para el contador); `ingles: false` la da en español.
struct ComoSubirloQBHojaPDF: HojaPaginadaPDF {
    let v: VistaPreviaQB
    let ingles: Bool
    let repartida: HojaRepartida

    init(v: VistaPreviaQB, ingles: Bool = true,
         iglesia: ConfiguracionIglesia = ConfiguracionIglesiaViewModel.compartido.config) {
        self.v = v
        self.ingles = ingles
        self.repartida = Self.armar(v, ingles, iglesia).repartir()
    }

    var body: some View { juntas }

    private static func armar(_ v: VistaPreviaQB, _ ingles: Bool, _ iglesia: ConfiguracionIglesia) -> ArmadoHoja {
        func t(_ es: String, _ en: String) -> String { ingles ? en : es }
        // Sin «Generado por Tamio» ni el número de página, que salen en el
        // idioma de la app: esta hoja va en el del contador.
        var h = ArmadoHoja(marca: false)
        let cuentas = Array(Set(v.lineas.map(\.cuenta))).sorted()
        let clases = Array(Set(v.lineas.map(\.clase).filter { !$0.isEmpty })).sorted()
        // El mes en el idioma de la hoja, no en el de la app.
        func mes(_ clave: String) -> String {
            let f = DateFormatter()
            f.locale = Locale(identifier: ingles ? "en_US" : "es_MX")
            f.dateFormat = "LLLL yyyy"
            return Fechas.inicioDeMesDeClave(clave).map { f.string(from: $0).capitalized } ?? clave
        }
        let periodo = v.desde == v.hasta ? mes(v.desde) : "\(mes(v.desde)) – \(mes(v.hasta))"

        h.poner(HStack(alignment: .top, spacing: 14) {
            LogoMembrete()
            VStack(alignment: .leading, spacing: 4) {
                Text(t("Cómo subirlo a QuickBooks", "How to upload it to QuickBooks"))
                    .font(.system(.title, design: .serif).weight(.bold))
                Text("\(iglesia.nombre) · \(periodo)").font(.headline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }, margen: 0)
        h.poner(Divider())

        h.poner(VStack(alignment: .leading, spacing: 6) {
            Text(t("El archivo", "The file")).font(.headline)
            Text(v.archivos.map(\.nombre).joined(separator: "\n")).font(.subheadline.monospaced())
            Text(t("\(v.lineas.count) renglones en \(v.asientos == 1 ? "1 asiento" : "\(v.asientos) asientos") de diario. Débitos \(Money.fmt(v.debitos)) = créditos \(Money.fmt(v.creditos)).",
                   "\(v.lineas.count) lines in \(v.asientos == 1 ? "1 journal entry" : "\(v.asientos) journal entries"). Debits \(Money.fmt(v.debitos)) = credits \(Money.fmt(v.creditos))."))
                .font(.subheadline)
            Text(t("Lo preparó Tamio con los movimientos aprobados. Tamio no entra en su cuenta de QuickBooks.",
                   "Prepared by Tamio from approved transactions. Tamio does not sign in to your QuickBooks account."))
                .font(.caption).foregroundStyle(.secondary)
            if !v.separarFondos {
                Text(t("Este archivo no separa los fondos (sin Class).", "This file does not separate funds (no Class)."))
                    .font(.caption.weight(.semibold))
            }
        })

        var pasos: [String] = []
        if v.separarFondos && !clases.isEmpty {
            pasos.append(t("Encienda el seguimiento de clases: Configuración › Cuenta y ajustes › Avanzado › Categorías › Seguimiento de clases. Las clases solo existen en QuickBooks Online Plus y Advanced. Cree las clases de la lista de abajo si no existen.",
                           "Turn on class tracking: Settings › Account and settings › Advanced › Categories › Track classes. Classes exist only in QuickBooks Online Plus and Advanced. Create the classes listed below if they don’t exist."))
        }
        pasos.append(t("Revise que todas las cuentas de la lista de abajo existan en su plan de cuentas, escritas igual. Una subcuenta va como Cuenta:Subcuenta.",
                       "Make sure every account listed below exists in your chart of accounts, spelled the same. A sub-account is written Account:Sub-account."))
        if cuentas.contains(ExportadorQuickBooks.cuentaTraspasos) {
            pasos.append(t("Los traspasos entre fondos usan la cuenta «\(ExportadorQuickBooks.cuentaTraspasos)». Si no existe, créela de tipo Equity (patrimonio). En el total de la iglesia suma cero; sirve para que el balance de cada fondo cuadre.",
                           "Transfers between funds use the account “\(ExportadorQuickBooks.cuentaTraspasos)”. If it doesn’t exist, create it as an Equity account. It nets to zero for the church; it keeps each fund’s balance sheet in balance."))
        }
        pasos.append(t("Si usa números de cuenta, apáguelos mientras importa: Configuración › Cuenta y ajustes › Avanzado › Plan de cuentas.",
                       "If you use account numbers, turn them off while importing: Settings › Account and settings › Advanced › Chart of accounts."))
        pasos.append(t("Vaya a Configuración › Importar datos › Asientos de diario, elija el archivo y empareje las columnas: Journal No., Journal Date, Account Name, Debits, Credits, Description, Name y Class.",
                       "Go to Settings › Import data › Journal entries, choose the file and map the columns: Journal No., Journal Date, Account Name, Debits, Credits, Description, Name and Class."))
        pasos.append(t("Revise e importe. Una importación no se puede deshacer. Si QuickBooks avisa de un número de asiento repetido, ese mes ya se importó: no lo suba otra vez.",
                       "Review and import. An import can’t be undone. If QuickBooks warns about a duplicate journal number, that month was already imported: don’t upload it again."))
        h.poner(Text(t("Los pasos", "The steps")).font(.headline), arrastra: true)
        for (i, p) in pasos.enumerated() {
            h.poner(HStack(alignment: .top, spacing: 10) {
                Text("\(i + 1)").font(.subheadline.weight(.bold)).frame(width: 18, alignment: .leading)
                Text(p).font(.subheadline).fixedSize(horizontal: false, vertical: true)
            }, margen: 8)
        }

        h.poner(Text(t("Cuentas que usa el archivo", "Accounts used in the file")).font(.headline), arrastra: true)
        // En dos columnas: una por renglón llenaba la hoja con la lista.
        let mitad = (cuentas.count + 1) / 2
        h.poner(HStack(alignment: .top, spacing: 24) {
            Text(cuentas.prefix(mitad).joined(separator: "\n")).frame(maxWidth: .infinity, alignment: .leading)
            Text(cuentas.dropFirst(mitad).joined(separator: "\n")).frame(maxWidth: .infinity, alignment: .leading)
        }.font(.subheadline), margen: 8)
        if v.separarFondos && !clases.isEmpty {
            h.poner(Text(t("Clases (fondos)", "Classes (funds)")).font(.headline), arrastra: true)
            h.poner(Text(clases.joined(separator: "\n")).font(.subheadline), margen: 8)
        }
        return h
    }
}

// MARK: - Presupuesto contra lo real y la propuesta (P6)

/// **«Presupuesto contra lo real»** para la junta y la asamblea, o **la
/// propuesta** para aprobarla (P6). Gastos primero (es lo que pregunta la
/// junta); «SE PASÓ» y «POR ENCIMA» escritos, para leerse en blanco y negro.
struct PresupuestoHojaPDF: HojaPaginadaPDF {
    let repartida: HojaRepartida

    /// Contra lo real: el resumen de la vista elegida.
    init(anio: Int, periodo: String, resumen: ResumenPresupuesto, estado: String,
         nombreFondo: @escaping (String?) -> String,
         iglesia: ConfiguracionIglesia = ConfiguracionIglesiaViewModel.compartido.config) {
        var h = ArmadoHoja()
        Self.membrete(&h, L.t("Presupuesto contra lo real", "Budget vs. actual"), "\(anio) · \(periodo)", estado, iglesia)
        h.poner(HStack(spacing: 10) {
            Self.cifra(L.t("Gastos", "Expenses"), resumen.gastosReales, de: resumen.gastosPresupuestados)
            Self.cifra(L.t("Ingresos", "Income"), resumen.ingresosReales, de: resumen.ingresosPresupuestados)
            Self.cifra(L.t("Resultado", "Result"), resumen.ingresosReales - resumen.gastosReales, de: nil)
        })
        for (titulo, filas) in [(L.t("Gastos", "Expenses"), resumen.gastos), (L.t("Ingresos", "Income"), resumen.ingresos)] {
            h.poner(Text(titulo).font(.headline), arrastra: true)
            Self.cabecera(&h, de: titulo, [L.t("CATEGORÍA", "CATEGORY"), L.t("PRESUPUESTO", "BUDGET"),
                                           L.t("REAL", "ACTUAL"), L.t("DIFERENCIA", "DIFFERENCE"), "%"])
            for f in filas {
                // Los restringidos, con la palabra y sin color (P6 nota 5).
                let restringido = f.fondo.flatMap { FondosViewModel.compartido.fondo($0) }?.restringido == true
                let nombre = Catalogos.etiquetaDeCategoria(f.categoria)
                    + (f.fondo.map { " · \(nombreFondo($0))" } ?? "")
                    + (restringido ? L.t(" (restringido)", " (restricted)") : "")
                let marca: String = f.estado == .sePaso ? L.t("SE PASÓ", "OVER")
                    : f.estado == .porEncima ? L.t("POR ENCIMA", "ABOVE")
                    : f.estado == .sinPresupuesto ? L.t("SIN PRESUPUESTO", "NO BUDGET") : ""
                // Sin línea no hay presupuesto ni diferencia que leer: «—»,
                // como en pantalla, y no un $0.00 que parece una cifra.
                let sin = f.estado == .sinPresupuesto
                Self.fila(&h, de: titulo, [nombre, sin ? "—" : Money.fmt(f.presupuestado), Money.fmt(f.real),
                                           sin ? "—" : Money.saldo(f.diferencia),
                                           f.presupuestado > 0 ? "\(Int((f.proporcion * 100).rounded())) %" : "—"],
                          marca: marca)
            }
            Self.fila(&h, de: titulo, [L.t("Total", "Total"),
                                       Money.fmt(filas.reduce(0) { $0 + $1.presupuestado }),
                                       Money.fmt(filas.reduce(0) { $0 + $1.real }),
                                       Money.saldo(filas.reduce(0) { $0 + $1.diferencia }), ""], negrita: true)
        }
        if resumen.pendientes > 0 {
            let n = resumen.pendientes, suma = Money.fmt(resumen.pendientesSuma)
            h.poner(Text(n == 1
                         ? L.t("No incluye 1 movimiento del periodo que espera visto bueno (\(suma)).",
                               "Excludes 1 transaction from the period awaiting approval (\(suma)).")
                         : L.t("No incluye \(n) movimientos del periodo que esperan visto bueno (\(suma)).",
                               "Excludes \(n) transactions from the period awaiting approval (\(suma))."))
                .font(.caption).foregroundStyle(.secondary))
        }
        h.poner(FirmasPDF(iglesia: iglesia))
        h.poner(PieInstitucionalPDF(iglesia: iglesia))
        repartida = h.repartir()
    }

    /// La propuesta: el año pasado de referencia, el año nuevo en negrita y
    /// el cambio en %; al pie, renglones para el acta y la fecha.
    init(propuesta anio: Int, lineas: [LineaPresupuesto], anterior: [String: Centavos],
         nombreFondo: @escaping (String?) -> String,
         iglesia: ConfiguracionIglesia = ConfiguracionIglesiaViewModel.compartido.config) {
        var h = ArmadoHoja()
        Self.membrete(&h, L.t("Propuesta de presupuesto", "Budget proposal"), String(anio),
                      L.t("Borrador para aprobar", "Draft for approval"), iglesia)
        for (titulo, ingreso) in [(L.t("Gastos", "Expenses"), false), (L.t("Ingresos", "Income"), true)] {
            let ls = lineas.filter { $0.esIngreso == ingreso }
            guard !ls.isEmpty else { continue }
            h.poner(Text(titulo).font(.headline), arrastra: true)
            Self.cabecera(&h, de: titulo, [L.t("CATEGORÍA", "CATEGORY"), String(anio - 1), String(anio), L.t("AL MES", "MONTHLY"),
                                           L.t("CAMBIO", "CHANGE")])
            for l in ls {
                let antes = anterior["\(l.tipo)|\(Catalogos.categoriaGuardable(l.categoria))"] ?? 0
                let cambio = antes > 0 ? "\(Int(((Double(l.montoAnual) / Double(antes) - 1) * 100).rounded())) %" : "—"
                Self.fila(&h, de: titulo, [Catalogos.etiquetaDeCategoria(l.categoria) + (l.fondo.map { " · \(nombreFondo($0))" } ?? ""),
                                           antes > 0 ? Money.fmt(antes) : "—", Money.fmt(l.montoAnual),
                                           l.meses == nil ? Money.fmt(l.mes(1)) : L.t("varía", "varies"), cambio], marca: "")
            }
            Self.fila(&h, de: titulo, [L.t("Total", "Total"),
                                       { let t = ls.reduce(0) { $0 + (anterior["\($1.tipo)|\(Catalogos.categoriaGuardable($1.categoria))"] ?? 0) }
                                         return t > 0 ? Money.fmt(t) : "—" }(),
                                       Money.fmt(ls.reduce(0) { $0 + $1.montoAnual }), "", ""], negrita: true)
        }
        h.poner(VStack(alignment: .leading, spacing: 18) {
            Text(L.t("Aprobado en el acta: ________________________   Fecha: ______________",
                     "Approved in minutes: ________________________   Date: ______________"))
        }.font(.subheadline))
        h.poner(FirmasPDF(iglesia: iglesia))
        repartida = h.repartir()
    }

    var body: some View { juntas }

    private static let anchos: [CGFloat] = [90, 90, 90, 56]

    private static func membrete(_ h: inout ArmadoHoja, _ titulo: String, _ periodo: String, _ estado: String,
                                 _ iglesia: ConfiguracionIglesia) {
        h.poner(HStack(alignment: .top, spacing: 14) {
            LogoMembrete()
            VStack(alignment: .leading, spacing: 4) {
                Text(titulo).font(.system(.title, design: .serif).weight(.bold))
                Text(periodo).font(.headline).foregroundStyle(.secondary)
                Text(estado).font(.caption).foregroundStyle(.secondary)
                if !iglesia.membrete.isEmpty { Text(iglesia.membrete).font(.subheadline).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 0)
        }, margen: 0)
        h.poner(Divider())
    }

    private static func cifra(_ titulo: String, _ c: Centavos, de: Centavos?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(titulo).font(.caption).foregroundStyle(.secondary)
            Text(Money.saldo(c)).font(.title3.weight(.bold)).monospacedDigit()
            if let de { Text(L.t("de \(Money.fmt(de))", "of \(Money.fmt(de))")).font(.caption).foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(.secondary.opacity(0.3)))
    }

    private static func cabecera(_ h: inout ArmadoHoja, de tabla: String, _ t: [String]) {
        h.cabecera(VStack(spacing: 0) {
            HStack(spacing: 4) {
                Text(t[0]).frame(maxWidth: .infinity, alignment: .leading)
                ForEach(1..<t.count, id: \.self) { i in Text(t[i]).frame(width: anchos[i - 1], alignment: .trailing) }
            }
            .font(.caption2.weight(.semibold)).foregroundStyle(.secondary).padding(.bottom, 6)
            Divider()
        }, de: tabla)
    }

    private static func fila(_ h: inout ArmadoHoja, de tabla: String, _ c: [String], marca: String = "", negrita: Bool = false) {
        h.poner(VStack(spacing: 0) {
            HStack(spacing: 4) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(c[0]).lineLimit(2)
                    if !marca.isEmpty { Text(marca).font(.caption2.weight(.bold)) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                ForEach(1..<c.count, id: \.self) { i in
                    Text(c[i]).cifraEnHoja().frame(width: anchos[i - 1], alignment: .trailing)
                }
            }
            .font(negrita ? .caption.weight(.bold) : .caption).monospacedDigit()
            .padding(.vertical, 6)
            Divider()
        }, margen: 0, tabla: tabla)
    }
}
