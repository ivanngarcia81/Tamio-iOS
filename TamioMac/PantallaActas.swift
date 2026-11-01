import SwiftUI
import AppKit

/// **Actas, según el handoff 9 (8h): maestro y detalle.**
///
/// A la izquierda las reuniones del año en tarjetas, con sus pestañas Todas,
/// Borrador y Aprobadas. A la derecha el acta elegida: arriba en qué paso va
/// (borrador, firmas, cerrada) y qué le falta para cerrarse, y debajo el acta
/// escrita como se imprime, con «+ Asignar» donde falta un nombre.
///
/// Fue una rejilla de tarjetas sin detalle; el 8h la cambió por esto, que deja
/// ver y completar el acta sin abrir el PDF.
struct PantallaActas: View {
    let vm: ActasViewModel
    @Binding var seleccion: String?

    /// **El testigo del alta no es `@State` de esta vista.** Lo dispara el ⌘N
    /// del menú Archivo, que no alcanza el estado privado de una vista — ver
    /// `EstadoVentana.pidiendoAlta`.
    @Environment(EstadoVentana.self) private var estado

    /// El acta a la que se le están recogiendo firmas. **`item:` y no
    /// `isPresented:`**, por lo que ya midió el iPhone: la hoja recibe el acta
    /// que se abrió y no vuelve a leer la selección, que podría ser otra.
    @State private var actaFirmando: Acta?

    /// El acta cuya hoja se está mirando. `item:` por lo mismo que la de
    /// firmas: la vista previa enseña el acta que se abrió, no la que esté
    /// elegida cuando la hoja termine de presentarse.
    @State private var actaEnPDF: Acta?

    /// La configuración de la iglesia, para el membrete, las firmas y el pie.
    /// Observada y no leída una vez: si Ajustes cambia el nombre o el pie con
    /// la pantalla abierta, el PDF que se comparta tiene que decir lo nuevo.
    @State private var iglesia = ConfiguracionIglesiaViewModel.compartido

    @State private var pestana: Pestana = .todas
    /// Lo que se está escribiendo desde el acta: quién presidió, el
    /// secretario o un acuerdo nuevo.
    @State private var escribiendo: Campo?
    @State private var texto = ""

    enum Pestana: Hashable { case todas, borrador, aprobadas }
    enum Campo: String, Identifiable { case preside, secretario, acuerdo; var id: String { rawValue } }

    /// La elegida, sea cual sea su estado: un acta se imprime también cuando
    /// ya está firmada o archivada, que es justo cuando más se imprime.
    private var actaElegida: Acta? {
        vm.lista.first { $0.id == seleccion } ?? filtradas.first
    }

    /// La elegida, si ya se le pueden pedir las firmas.
    private var actaElegidaFirmable: Acta? {
        guard let a = actaElegida else { return nil }
        return Self.puedePedirFirmas(a) ? a : nil
    }

    static func admiteFirmas(_ a: Acta) -> Bool {
        a.estado == .borrador || a.estado == .pendienteAprobacion
    }

    /// **Las firmas, con los nombres puestos** (Iván, 18-oct). Se firmaba un
    /// acta sin secretario y luego no había dónde ponerlo: quedaba firmada,
    /// sin poder cerrarse y diciendo «Para cerrar falta el secretario».
    static func puedePedirFirmas(_ a: Acta) -> Bool {
        admiteFirmas(a) && datosQueFaltan(a).isEmpty
    }

    /// Los nombres que faltan se pueden poner hasta que se cierra: un acta
    /// firmada antes de esta regla, o la del web, tiene que poder completarse.
    /// Firmada vuelve de la base como `aprobada` (el web no tiene «firmada»).
    static func admiteNombres(_ a: Acta) -> Bool {
        admiteFirmas(a) || a.estado == .firmada || a.estado == .aprobada
    }

    private var filtradas: [Acta] {
        switch pestana {
        case .todas:     return vm.lista
        case .borrador:  return vm.lista.filter(Self.admiteFirmas)
        case .aprobadas: return vm.lista.filter { !Self.admiteFirmas($0) }
        }
    }

    var body: some View {
        Group {
            if vm.lista.isEmpty {
                VStack(spacing: 0) {
                    HStack { Spacer(); botonNueva }.padding(.horizontal, 20).padding(.top, 8)
                    ContentUnavailableView {
                        Label(L.t("Todavía no hay actas", "No minutes yet"), systemImage: "doc.text")
                    } description: {
                        Text(L.t("Las reuniones que se cierren aparecerán aquí.",
                                 "Meetings you close will show up here."))
                    }
                }
            } else {
                HStack(spacing: 0) {
                    ColumnaMaestraMac(
                        pestanas: [(.todas, L.t("Todas", "All"), vm.lista.count),
                                   (.borrador, L.t("Borrador", "Draft"), vm.lista.filter(Self.admiteFirmas).count),
                                   (.aprobadas, L.t("Aprobadas", "Approved"), vm.lista.filter { !Self.admiteFirmas($0) }.count)],
                        pestana: $pestana,
                        rotulo: L.t("REUNIONES DE \(String(Calendar.current.component(.year, from: Date())))",
                                    "MEETINGS IN \(String(Calendar.current.component(.year, from: Date())))")
                    ) {
                        ForEach(filtradas) { tarjeta($0) }
                    }
                    detalle
                }
            }
        }
        .frame(minWidth: Letra.pt(535))
        .background(Color.suelo)
        // Los botones del inspector (8h): «Pedir firmas…» abre la hoja de aquí.
        .onChange(of: estado.pedido) {
            switch estado.pedido {
            case .firmasActa: actaFirmando = actaElegidaFirmable; estado.pedido = nil
            case .pdfActa:    actaEnPDF = actaElegida; estado.pedido = nil
            default: break
            }
        }
        .sheet(isPresented: Binding(
            get: { estado.pidiendoAlta },
            set: { estado.pidiendoAlta = $0 }
        )) {
            NuevaActa(proximoId: vm.proximoId,
                      proximoNumeroProvisional: vm.lista.count + 1) { acta in
                Task {
                    // Guardar y LUEGO sincronizar, en ese orden y esperando:
                    // lanzarlos a la vez deja la vuelta saliendo antes de que la
                    // operación esté en la cola. Medido en Membresía.
                    await vm.agregarActa(acta)
                    seleccion = acta.id
                    await MotorSincronizacion.compartido.sincronizar()
                    // Releer: la subida le dio su folio bueno y la lista
                    // seguía con el «P-N» del borrador.
                    await vm.cargar()
                }
            }
        }
        .sheet(item: $actaEnPDF) { acta in
            VistaPreviaActaMac(acta: acta, iglesia: iglesia.config)
        }
        .sheet(item: $actaFirmando) { acta in
            FirmasActaMac(acta: acta) { firmas in
                Task {
                    // `firmarActa` es el del iPhone: guarda las firmas en su
                    // columna, pasa el acta a Firmada —que al web sube como
                    // "aprobada", ver `EstadoActa.clave`— y la encola. Después
                    // se sincroniza, esperando, como el alta de arriba.
                    await vm.firmarActa(id: acta.id, firmas: firmas)
                    await MotorSincronizacion.compartido.sincronizar()
                }
            }
        }
    }

    private var botonNueva: some View {
        Button { estado.pidiendoAlta = true } label: {
            Label(L.t("Nueva acta", "New minutes entry"), systemImage: "plus").etiquetaSobreRelleno()
        }
        .buttonStyle(.borderedProminent)
        .tint(Paleta.brand)
        .help("⇧⌘M")
    }

    // MARK: - La columna

    private func tarjeta(_ a: Acta) -> some View {
        let elegida = actaElegida?.id == a.id
        let todas = Self.firmasHechas(a) == RolFirmaActa.allCases.count
        return TarjetaMaestraMac(elegida: elegida, accion: { seleccion = a.id }) {
            DiaMaestroMac(clave: a.fecha, elegida: elegida)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(a.folio)
                        .font(.sistema(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .layoutPriority(1)
                    Spacer(minLength: 0)
                    PildoraMac(texto: a.estado.etiqueta, tono: TonoMac(a.estado.estadoVisual), chica: true)
                }
                Text(a.titulo)
                    .font(.sistema(size: 14, weight: .bold))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Text(todas ? RolFirmaActa.allCases.map { "✓ \(Self.rolCorto($0))" }.joined(separator: " · ")
                           : Self.resumenFirmas(a))
                    .font(.sistema(size: 12))
                    .foregroundStyle(todas ? Paleta.brand : .secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
        }
        .contextMenu {
            Button(L.t("Vista previa PDF", "PDF preview")) {
                seleccion = a.id
                actaEnPDF = a
            }
            if Self.admiteFirmas(a) {
                Button(L.t("Pedir firmas…", "Collect signatures…")) {
                    seleccion = a.id
                    actaFirmando = a
                }
                .disabled(!Self.puedePedirFirmas(a))
            }
        }
    }

    static func firmasHechas(_ a: Acta) -> Int { a.firmas.filter(\.firmado).count }

    /// «1 acuerdo · firmas 0 de 3».
    static func resumenFirmas(_ a: Acta) -> String {
        let acuerdos = a.items.isEmpty ? L.t("Sin acuerdos", "No resolutions")
            : (a.items.count == 1 ? L.t("1 acuerdo", "1 resolution")
                                  : L.t("\(a.items.count) acuerdos", "\(a.items.count) resolutions"))
        let n = RolFirmaActa.allCases.count
        return acuerdos + " · " + L.t("firmas \(firmasHechas(a)) de \(n)", "signatures \(firmasHechas(a)) of \(n)")
    }

    static func rolCorto(_ r: RolFirmaActa) -> String {
        r == .secretario ? L.t("Secretario", "Secretary") : r.etiqueta
    }

    /// Lo que falta para cerrar, dicho como en el acta.
    static func datosQueFaltan(_ a: Acta) -> [String] {
        var f: [String] = []
        if a.preside.isEmpty { f.append(L.t("quién presidió", "who chaired")) }
        if a.secretario.isEmpty { f.append(L.t("el secretario", "the secretary")) }
        return f
    }

    // MARK: - El detalle

    private var detalle: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Spacer(minLength: 0)
                    Button(L.t("PDF", "PDF")) { actaEnPDF = actaElegida }
                        .disabled(actaElegida == nil)
                        .help(L.t("Vista previa PDF", "PDF preview"))
                    botonNueva
                }
                if let a = actaElegida {
                    progreso(a)
                    documento(a)
                }
            }
            .frame(maxWidth: Letra.pt(820))
            .frame(maxWidth: .infinity)
            .padding(.leading, 22).padding(.trailing, 20)
            .padding(.top, 8).padding(.bottom, 20)
        }
    }

    /// Los tres pasos del acta y lo que le falta para cerrarse.
    private func progreso(_ a: Acta) -> some View {
        let faltan = Self.datosQueFaltan(a)
        let n = RolFirmaActa.allCases.count
        let firmadas = Self.firmasHechas(a)
        let cerrada = a.estado == .cerrada || a.estado == .archivada
        let hechos = [faltan.isEmpty, firmadas == n, cerrada]
        let actual = hechos.firstIndex(of: false)
        let pasos: [(String, String)] = [
            (L.t("Borrador", "Draft"),
             faltan.isEmpty ? L.t("Completo", "Complete")
                 : (faltan.count == 1 ? L.t("Falta 1 dato", "1 item missing")
                                      : L.t("Faltan \(faltan.count) datos", "\(faltan.count) items missing"))),
            (L.t("Firmas", "Signatures"), L.t("\(firmadas) de \(n)", "\(firmadas) of \(n)")),
            (L.t("Cerrada", "Closed"), L.t("Queda de solo lectura", "Becomes read-only")),
        ]
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                ForEach(0..<3, id: \.self) { i in
                    let tinta: Color = hechos[i] ? Paleta.brand : (i == actual ? Paleta.aviso : Color.primary.opacity(0.1))
                    VStack(alignment: .leading, spacing: 5) {
                        Capsule().fill(tinta).frame(height: Letra.pt(4))
                        Text(pasos[i].0)
                            .font(.sistema(size: 13, weight: .semibold))
                            .foregroundStyle(i == actual ? Paleta.aviso : .primary)
                        Text(pasos[i].1).font(.sistema(size: 12)).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            Divider()
            HStack(spacing: 8) {
                Circle().fill(actual == nil ? Paleta.brand : Paleta.aviso).frame(width: Letra.pt(7), height: Letra.pt(7))
                fraseDeCierre(a, faltan: faltan, firmadas: firmadas, n: n, cerrada: cerrada)
                    .font(.sistema(size: 13))
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 14)
        .tarjetaMac(16)
    }

    private func fraseDeCierre(_ a: Acta, faltan: [String], firmadas: Int, n: Int, cerrada: Bool) -> Text {
        if !faltan.isEmpty {
            let lista = faltan.map { Text($0).fontWeight(.semibold).foregroundColor(Paleta.aviso) }
            let unidas = lista.count == 2
                ? lista[0] + Text(L.t(" y ", " and ")) + lista[1]
                : lista[0]
            return Text(L.t("Para cerrar faltan ", "To close it still needs ")) + unidas + Text(".")
        }
        if firmadas < n {
            return Text(L.t("Para cerrar faltan \(n - firmadas) firmas.", "\(n - firmadas) signatures missing to close it."))
        }
        if !cerrada { return Text(L.t("Firmada: ya se puede cerrar.", "Signed: ready to close.")) }
        return Text(L.t("Cerrada: queda de solo lectura.", "Closed: read-only."))
    }

    /// **El acta escrita, como se imprime**, con «+ Asignar» donde falta un
    /// nombre. Lo que se asigna se guarda en el borrador (`guardarCambios`,
    /// el mismo camino que la ficha del iPad, 4o).
    private func documento(_ a: Acta) -> some View {
        let editable = Self.admiteFirmas(a)
        return VStack(alignment: .leading, spacing: 18) {
            VStack(spacing: 3) {
                Text(L.t("ACTA · \(a.tipo.etiqueta.uppercased())", "MINUTES · \(a.tipo.etiqueta.uppercased())"))
                    .font(.sistema(size: 14, weight: .bold)).kerning(1)
                Text([iglesia.config.nombre, a.folio].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.sistema(size: 12)).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.bottom, 14)
            .overlay(alignment: .bottom) { Divider() }

            prosa(a, editable: Self.admiteNombres(a))
                .font(.sistema(size: 15))
                .lineSpacing(9)
                .fixedSize(horizontal: false, vertical: true)
                .environment(\.openURL, OpenURLAction { url in
                    if let c = Campo(rawValue: url.host() ?? "") { texto = ""; escribiendo = c }
                    return .handled
                })
                .popover(item: $escribiendo, arrowEdge: .bottom) { c in editor(c, acta: a).sueltaElFocoAlCerrar() }

            VStack(alignment: .leading, spacing: 8) {
                RotuloMac(texto: L.t("ACUERDOS", "RESOLUTIONS"))
                if a.items.isEmpty {
                    Text(L.t("Sin acuerdos anotados.", "No resolutions recorded."))
                        .font(.sistema(size: 14)).foregroundStyle(.secondary)
                }
                ForEach(Array(a.items.enumerated()), id: \.element.id) { i, ac in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text("\(i + 1).").fontWeight(.bold).foregroundStyle(Paleta.brand)
                        Text(ac.texto).fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.sistema(size: 15))
                }
                if editable {
                    Button(L.t("+ Agregar acuerdo", "+ Add resolution")) { texto = ""; escribiendo = .acuerdo }
                        .buttonStyle(.plain)
                        .font(.sistema(size: 13, weight: .semibold))
                        .foregroundStyle(Paleta.brand)
                }
            }

            HStack(alignment: .top, spacing: 28) {
                ForEach(RolFirmaActa.allCases) { rol in
                    let f = a.firmas.first { $0.rol == rol && $0.firmado }
                    VStack(spacing: 5) {
                        Rectangle().fill(Color.primary.opacity(0.35)).frame(height: 1)
                        Text(Self.rolCorto(rol)).font(.sistema(size: 13, weight: .semibold))
                        Text(f.map { x in x.fecha.map { L.t("Firmó el \(Fechas.diaLegible($0))", "Signed \(Fechas.diaLegible($0))") }
                                     ?? L.t("Firmada", "Signed") } ?? L.t("Sin firmar", "Not signed"))
                            .font(.sistema(size: 11, weight: .semibold))
                            .foregroundStyle(f == nil ? Color.secondary : Paleta.brand)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.top, 22)
        }
        .padding(.horizontal, 30).padding(.vertical, 24)
        .tarjetaMac(16)
    }

    /// «El 21 de septiembre de 2026 se reunió el consejo. Presidió [+ Asignar]…».
    /// Lo que falta va como enlace dentro de la frase: así se pulsa donde se lee.
    private func prosa(_ a: Acta, editable: Bool) -> Text {
        func hueco(_ nombre: String, _ c: Campo) -> AttributedString {
            if !nombre.isEmpty {
                var x = AttributedString(nombre); x.inlinePresentationIntent = .stronglyEmphasized; return x
            }
            // Espacios que no cortan: la línea no se parte dentro de la chapa.
            var x = AttributedString(editable ? L.t("\u{00A0}+\u{00A0}Asignar\u{00A0}", "\u{00A0}+\u{00A0}Assign\u{00A0}")
                                              : L.t("\u{00A0}Falta\u{00A0}", "\u{00A0}Missing\u{00A0}"))
            x.foregroundColor = Paleta.aviso
            x.backgroundColor = Paleta.avisoFill
            x.font = .sistema(size: 13, weight: .semibold)
            if editable { x.link = URL(string: "tamio-acta://\(c.rawValue)") }
            return x
        }
        let fecha = Fechas.desdeTexto(a.fecha).map {
            let f = L.formateador(L.t("d 'de' MMMM 'de' yyyy", "MMMM d, yyyy"))
            f.timeZone = TimeZone(identifier: "UTC")
            return f.string(from: $0)
        } ?? a.fecha
        let presentes = a.presentes.isEmpty ? L.t("los miembros convocados", "the members called")
                                            : a.presentes.joined(separator: ", ")
        var s = AttributedString(L.t("El \(fecha) se reunió \(a.tipo.fraseEnActa). Presidió ",
                                     "On \(fecha) \(a.tipo.fraseEnActa) met. Chaired by "))
        s += hueco(a.preside, .preside)
        s += AttributedString(L.t(". Secretario de actas: ", ". Recording secretary: "))
        s += hueco(a.secretario, .secretario)
        s += AttributedString(L.t(". Presentes: \(presentes).", ". Present: \(presentes)."))
        return Text(s)
    }

    /// El cuadrito donde se escribe el nombre o el acuerdo.
    private func editor(_ c: Campo, acta: Acta) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(c == .preside ? L.t("¿Quién presidió?", "Who chaired?")
                 : c == .secretario ? L.t("Secretario de actas", "Recording secretary")
                 : L.t("Nuevo acuerdo", "New resolution"))
                .font(.sistema(size: 13, weight: .semibold))
            TextField(c == .acuerdo ? L.t("Lo que se acordó", "What was agreed") : L.t("Nombre", "Name"),
                      text: $texto)
                .textFieldStyle(.roundedBorder)
                .frame(width: Letra.pt(280))
                .onSubmit { guardar(c, acta: acta) }
            HStack {
                Spacer()
                Button(L.t("Cancelar", "Cancel")) { escribiendo = nil }
                    .keyboardShortcut(.cancelAction)
                Button(L.t("Guardar", "Save")) { guardar(c, acta: acta) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(texto.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(14)
    }

    private func guardar(_ c: Campo, acta: Acta) {
        let t = texto.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        var a = acta
        switch c {
        case .preside:    a.preside = t
        case .secretario: a.secretario = t
        case .acuerdo:    a.items.append(AcuerdoActa(id: (a.items.map(\.id).max() ?? 0) + 1, texto: t))
        }
        escribiendo = nil
        Task {
            await vm.guardarCambios(a)
            await MotorSincronizacion.compartido.sincronizar()
        }
    }

    /// La hoja tal como va al papel.
    ///
    /// **Blanca y en claro, pase lo que pase en la ventana.** `ActaHojaPDF` pinta
    /// con `.secondary` y el color de texto por omisión, que en un Mac en modo
    /// oscuro se resuelven a gris claro y blanco: en la previa salía texto
    /// claro sobre el fondo oscuro de la hoja modal y, en el PDF, sobre un
    /// papel sin fondo. Es lo que ya hacen `ReporteHojaPDF` y la constancia
    /// del aportante por dentro; se pone aquí fuera para no cambiarle al
    /// iPhone una hoja que no se tocaba.
    @MainActor
    static func hojaImprimible(_ acta: Acta, iglesia: ConfiguracionIglesia) -> some View {
        ActaHojaPDF(acta: acta, iglesia: iglesia)
            .background(.white)
            .environment(\.colorScheme, .light)
    }

    /// El folio, que es como se cita un acta y como se ordenan en una
    /// carpeta; el mismo nombre que le pone el iPhone. Un acta recién creada
    /// que todavía no tiene folio no deja el archivo en un "Acta-.pdf".
    static func nombreArchivo(_ acta: Acta) -> String {
        acta.folio.isEmpty ? "Acta" : "Acta-\(acta.folio)"
    }
}

// MARK: - Recopilar firmas

/// **La hoja de firmas del Mac**, con la forma común `HojaMac` y la regla del
/// iPhone (`FirmasSheet` en `ActasView`), que es la que ya cumple el web: se
/// marca a cada persona al recibir su firma en el papel, y el acta pasa a
/// Firmada solo cuando constan los tres renglones que se imprimen.
///
/// **No es una firma dibujada.** Eso es `FirmasLocales` y no se sincroniza; esto
/// es la casilla de que esa persona ya firmó, con el día, que es lo que guarda
/// la columna `firmas` del web.
///
/// **Por qué no se guarda a medias.** `firmarActa` pone el acta en Firmada al
/// guardar; dejar guardar con dos de tres firmaría un acta a la que le falta
/// una. Sin un estado "firmada en parte" —y no se inventa: el web no lo
/// reconocería— lo honrado es pedir las tres, como hace el iPhone.
private struct FirmasActaMac: View {
    let acta: Acta
    let alFirmar: ([FirmaActa]) -> Void

    @State private var firmados: Set<RolFirmaActa> = []
    @State private var intentoGuardar = false
    /// Para marcar lo ya firmado UNA vez al abrir, y no pisar lo que se toque
    /// después si la vista se vuelve a evaluar.
    @State private var cargado = false

    private let roles = RolFirmaActa.allCases

    /// Quién ocupa cada renglón, si el acta lo dice. El testigo no tiene campo
    /// y se queda con el nombre de su rol.
    private func nombre(_ rol: RolFirmaActa) -> String {
        switch rol {
        case .preside:    return acta.preside.isEmpty ? rol.etiqueta : acta.preside
        case .secretario: return acta.secretario.isEmpty ? rol.etiqueta : acta.secretario
        case .testigo:    return rol.etiqueta
        }
    }

    /// Lo que falta, con el nombre de quien falta: "falta la firma de Preside"
    /// no sirve de nada si el acta ya dice quién presidió.
    private var faltan: [String] {
        roles.filter { !firmados.contains($0) }
             .map { rol in
                 // Sin nombre, el testigo es un papel: "la firma de Testigo"
                 // se leía como si se llamara así.
                 rol == .testigo && nombre(rol) == rol.etiqueta
                     ? L.t("la firma del testigo", "the witness's signature")
                     : L.t("la firma de \(nombre(rol))", "\(nombre(rol))'s signature")
             }
    }

    var body: some View {
        HojaMac(titulo: L.t("Recopilar firmas · \(acta.titulo)",
                            "Collect signatures · \(acta.titulo)"),
                rotuloGuardar: L.t("Confirmar firmas", "Confirm signatures"),
                faltan: faltan,
                intentoGuardar: intentoGuardar,
                alGuardar: guardar) {
            SeccionHoja(titulo: L.t("FIRMAS REQUERIDAS", "REQUIRED SIGNATURES"),
                        nota: L.t("Marca a cada persona al recibir su firma en el papel. Al confirmar, el acta pasa a «Firmada».",
                                  "Tick each person as you receive their signature on paper. On confirm, the minutes change to “Signed”.")) {
                ForEach(roles) { rol in
                    FilaInterruptor(rotulo: nombre(rol),
                                    sub: subtitulo(rol),
                                    activo: Binding(
                                        get: { firmados.contains(rol) },
                                        set: { if $0 { firmados.insert(rol) } else { firmados.remove(rol) } }
                                    ))
                }
            }
        }
        // **Lo ya firmado viene marcado.** Sin esto, recoger la tercera firma
        // obligaba a volver a marcar las dos que ya estaban.
        .task {
            guard !cargado else { return }
            firmados = Set(acta.firmas.filter(\.firmado).map(\.rol))
            cargado = true
        }
    }

    /// El rol debajo del nombre y, si ya firmó, el día: un acta puede recoger
    /// la tercera firma semanas después de las dos primeras.
    private func subtitulo(_ rol: RolFirmaActa) -> String? {
        let yaFirmo = acta.firmas.first { $0.rol == rol && $0.firmado }
        let base = nombre(rol) == rol.etiqueta ? nil : rol.etiqueta
        guard let fecha = yaFirmo?.fecha, !fecha.isEmpty else { return base }
        let firmo = L.t("Firmó el \(Fechas.diaLegible(fecha))", "Signed \(Fechas.diaLegible(fecha))")
        return base.map { "\($0) · \(firmo)" } ?? firmo
    }

    private func guardar() -> Bool {
        intentoGuardar = true
        guard faltan.isEmpty else { return false }
        // El día se guarda por firma y se conserva el de quien ya había
        // firmado: volver a confirmar no le cambia la fecha a nadie.
        let hoy = Fechas.claveDia()
        alFirmar(roles.map { rol in
            let antes = acta.firmas.first { $0.rol == rol && $0.firmado }
            return FirmaActa(rol: rol, firmado: true, fecha: antes?.fecha ?? hoy)
        })
        return true
    }
}

// MARK: - Vista previa del PDF

/// **La hoja del acta a tamaño de papel, con su botón de compartir.**
///
/// Es la contraparte de `DocumentoPDFSheet` del iPhone, que no se puede usar
/// aquí: vive en `Views/Components`, que el Mac no compila, y está hecha de
/// `NavigationStack`, `ShareLink` y barra de iOS. La hoja, en cambio, es la
/// misma: lo que se ve aquí es exactamente lo que sale.
///
/// A escala 1 y no encogida: la ventana del Mac da los 612 puntos de la
/// carta, y una previa a su tamaño es la única que deja juzgar la letra.
private struct VistaPreviaActaMac: View {
    let acta: Acta
    let iglesia: ConfiguracionIglesia

    @Environment(\.dismiss) private var dismiss
    @State private var ancla = AnclaCompartir()

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text(L.t("Vista previa PDF · \(acta.titulo)", "PDF preview · \(acta.titulo)"))
                    .font(.sistema(size: 13, weight: .semibold))
                    .lineLimit(1)
                Spacer(minLength: 0)
                Button {
                    compartir()
                } label: {
                    Label(L.t("Compartir", "Share"), systemImage: "square.and.arrow.up")
                }
                .background(VistaAncla(ancla: ancla))
                Button(L.t("Cerrar", "Close")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .overlay(alignment: .bottom) { Divider() }

            ScrollView {
                // **Una hoja por página, con aire entre ellas**, como la hoja
                // de culto: la hoja ya viene repartida en páginas carta, y
                // pegadas una debajo de otra no se veía dónde cortaba.
                let hoja = ActaHojaPDF(acta: acta, iglesia: iglesia)
                VStack(spacing: 20) {
                    ForEach(0..<hoja.numeroDePaginas, id: \.self) { i in
                        hoja.pagina(i)
                            .compositingGroup()  // una sombra para el papel, no una por texto
                            .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
                    }
                }
                .padding(28)
                .frame(maxWidth: .infinity)
            }
            .background(Color.suelo)
        }
        // El ancho de la carta más sus márgenes: la hoja nunca se recorta.
        .frame(minWidth: PDFExport.anchoCarta + 56 + 40, idealWidth: Letra.pt(760),
               minHeight: 560, idealHeight: 820)
    }

    /// Se genera al pulsar, igual que desde la cabecera de la pantalla.
    private func compartir() {
        guard let url = PDFExport.render(PantallaActas.hojaImprimible(acta, iglesia: iglesia),
                                         nombre: PantallaActas.nombreArchivo(acta)),
              let vista = ancla.vista else { return }
        NSSharingServicePicker(items: [url])
            .show(relativeTo: vista.bounds, of: vista, preferredEdge: .minY)
    }
}
