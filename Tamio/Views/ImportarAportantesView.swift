import SwiftUI
import UniformTypeIdentifiers

// MARK: - «Trae tus datos» en el iPhone y el iPad
//
// Del handoff «Trae tus datos» (I1–I10 en el iPhone, P1–P5 en el iPad). El
// Mac tiene lo mismo con su propia forma en `TamioMac/TablaAportantes.swift`:
// son apps distintas, no copias. Lo que comparten es lo que decide —
// `ImportadorAportantes`, `ImportadorAportes`, `CSVLector`,
// `PlantillaImportar` y `MiembrosViewModel.importar…`—.
//
// Sustituye a las dos hojas seguidas que había aquí (`MapearColumnasView` e
// `ImportarAportantesView`): el handoff las rehace con el botón principal
// abajo, al alcance del pulgar, y con el «Hecho» dentro de la misma hoja.

// MARK: - La invitación (I1 · P1)

/// **La invitación, una sola vez por aparato**, después de la primera bajada
/// y solo con el padrón vacío (lo decide `TamioApp`). En el iPhone es una
/// página más de la bienvenida, con las tres salidas en el tercio de abajo; en
/// el iPad, el porqué a la izquierda y las salidas a la derecha.
struct TraerDatosView: View {
    let importar: () -> Void
    let despues: () -> Void

    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.colorScheme) private var esquema
    private var compacto: Bool { sizeClass == .compact }
    /// El texto sobre el verde: blanco en claro, casi negro en oscuro, donde
    /// el verde se aclara y el blanco no llega a 4,5:1.
    private var sobreVerde: Color { Paleta.sobre(Paleta.brand, esquema) }

    private var titulo: String { L.t("Trae a tu gente", "Bring your people") }
    private var cuerpo: String {
        L.t("Si ya tienes a las personas de la iglesia en un Excel, una hoja de Google u otro sistema, pásalas a Tamio de una vez. No se guarda nada hasta que lo revises.",
            "If your church’s people are already in Excel, a Google Sheet or another system, bring them into Tamio in one go. Nothing is saved until you review it.")
    }
    private var formato: String {
        L.t("Sirve un archivo CSV. En Excel: Archivo › Guardar como › CSV.",
            "Use a CSV file. In Excel: File › Save As › CSV.")
    }
    private var donde: String {
        L.t("Lo encontrarás después en Ajustes › Datos.", "You’ll find it later in Settings › Data.")
    }

    var body: some View {
        if compacto { telefono } else { tableta }
    }

    private var logo: some View {
        Image("LogoTamio")
            .resizable()
            .scaledToFit()
            .shadow(color: .black.opacity(0.25), radius: 3, y: 2)
    }

    /// I1: la franja verde arriba y las tres salidas abajo.
    private var telefono: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                logo.frame(width: 52, height: 52).padding(.top, 40)
                Text(titulo)
                    .font(.largeTitle.bold())
                    .padding(.top, 22)
                Text(cuerpo)
                    .font(.body)
                    .opacity(0.92)
                    .padding(.top, 10)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(sobreVerde)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 28)
            .padding(.bottom, 30)
            .background(Paleta.brand.ignoresSafeArea(edges: .top))

            VStack(spacing: 12) {
                Text(formato)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 4)
                Spacer(minLength: 0)
                Button(action: importar) {
                    Text(L.t("Importar mi lista de personas", "Import my list of people"))
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .etiquetaSobreRelleno()
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.roundedRectangle(radius: 14))
                .tint(Paleta.brand)
                BotonPlantilla(tipo: .personas, estilo: .relleno)
                Button(L.t("Lo haré después", "I’ll do it later"), action: despues)
                    .font(.body)
                    .foregroundStyle(Paleta.brand)
                    .frame(minHeight: 44)
                Text(donde)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 12)
            }
            .padding(.horizontal, 20)
            .padding(.top, 20)
        }
        .background(Color(.systemGroupedBackground))
    }

    /// P1: dos mitades.
    private var tableta: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Spacer()
                logo.frame(width: 64, height: 64)
                Text(titulo)
                    .font(.system(size: 40, weight: .bold))
                    .tracking(-1)
                    .padding(.top, 28)
                Text(cuerpo)
                    .font(.title3)
                    .opacity(0.92)
                    .frame(maxWidth: 440, alignment: .leading)
                    .padding(.top, 16)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
            }
            .foregroundStyle(sobreVerde)
            .padding(.horizontal, 56)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(Paleta.brand.ignoresSafeArea())

            VStack(spacing: 14) {
                Spacer()
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 12) {
                        icono("arrow.down")
                        Text(L.t("Importar mi lista de personas", "Import my list of people"))
                            .font(.title3.weight(.semibold))
                    }
                    Text(L.t("Eliges el archivo, dices qué columna es cuál y ves qué va a pasar antes de guardar.",
                             "Choose the file, say which column is which, and see what will happen before saving."))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text(formato)
                        .font(.subheadline)
                        .padding(.horizontal, 12).padding(.vertical, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(.systemGroupedBackground),
                                    in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    Button(action: importar) {
                        Text(L.t("Elegir archivo…", "Choose file…"))
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .etiquetaSobreRelleno()
                    }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.roundedRectangle(radius: 14))
                    .tint(Paleta.brand)
                    .padding(.top, 4)
                }
                .padding(22)
                .background(Color(.secondarySystemGroupedBackground),
                            in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                BotonPlantilla(tipo: .personas, estilo: .tarjeta)

                Spacer()
                VStack(spacing: 6) {
                    Button(L.t("Lo haré después", "I’ll do it later"), action: despues)
                        .font(.body.weight(.medium))
                        .foregroundStyle(Paleta.brand)
                        .padding(12)
                    Text(donde)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 48)
            .padding(.vertical, 40)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(.systemGroupedBackground))
        }
    }

    private func icono(_ nombre: String) -> some View {
        Image(systemName: nombre)
            .font(.body.weight(.semibold))
            .foregroundStyle(Paleta.brand)
            .frame(width: 36, height: 36)
            .background(Paleta.brandFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

/// **«Descargar la plantilla»**, que en iOS es compartirla: la hoja del
/// sistema deja guardarla en Archivos, mandarla por correo o abrirla en Excel.
struct BotonPlantilla: View {
    enum Estilo { case relleno, tarjeta, enlace, fila }
    let tipo: PlantillaImportar
    var estilo: Estilo = .enlace

    private var titulo: String {
        switch tipo {
        case .personas:    return L.t("Descargar la plantilla", "Download the template")
        case .aportes:     return L.t("Descargar la plantilla de aportes", "Download the gifts template")
        case .movimientos: return L.t("Descargar la plantilla de movimientos", "Download the transactions template")
        }
    }

    var body: some View {
        if let url = tipo.archivoTemporal {
            ShareLink(item: url) { etiqueta }
                .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private var etiqueta: some View {
        switch estilo {
        case .relleno:
            Text(titulo)
                .font(.headline)
                .foregroundStyle(Paleta.brand)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(Paleta.brandFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        case .tarjeta:
            HStack(spacing: 12) {
                Image(systemName: "doc.plaintext")
                    .foregroundStyle(Paleta.brand)
                    .frame(width: 36, height: 36)
                    .background(Paleta.brandFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(titulo).font(.body).foregroundStyle(.primary)
                    Text(L.t("¿No tienes nada ordenado? Rellena esta hoja con las columnas ya puestas y vuelve.",
                             "Nothing organized yet? Fill in this sheet with the columns already set, then come back."))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 22).padding(.vertical, 16)
            .background(Color(.secondarySystemGroupedBackground),
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        case .enlace:
            Text(titulo)
                .font(.subheadline)
                .foregroundStyle(Paleta.brand)
                .frame(minHeight: 32)
        case .fila:
            HStack {
                Text(titulo).foregroundStyle(Paleta.brand)
                Spacer()
            }
            .contentShape(Rectangle())
        }
    }
}

// MARK: - El importador, colgado de la raíz

/// El CSV leído, esperando a que se revise.
private struct PorImportar: Identifiable {
    let id = UUID()
    let documento: CSVLector.Documento
    let archivo: String
    let tipo: PlantillaImportar
}

/// Por qué no se pudo leer, con el nombre del archivo (I9).
private enum FalloDeLectura: Identifiable {
    case formato(String), vacio(String)
    var id: String {
        switch self { case .formato(let n): return "f\(n)"; case .vacio(let n): return "v\(n)" }
    }
    var mensaje: String {
        switch self {
        case .formato(let n):
            return L.t("«\(n)» no es un CSV. En Excel: Archivo › Guardar como › CSV, y vuelve a elegirlo.",
                       "“\(n)” isn’t a CSV. In Excel: File › Save As › CSV, then choose it again.")
        case .vacio(let n):
            return L.t("«\(n)» está vacío: no tiene ninguna fila debajo de los encabezados.",
                       "“\(n)” is empty: there are no rows under the headers.")
        }
    }
}

/// **Importar, desde cualquier sitio.** Lo piden la invitación, Ajustes ›
/// Datos, Membresía vacía y Aportantes, dejando el testigo en
/// `Navegacion.pidiendoImportar`. Cuelga de la raíz y no de una pantalla: en
/// iOS varias presentaciones sobre la MISMA vista no conviven (ver
/// `MiembrosView.HojaAportante`), así que esto vive aparte de las hojas de
/// cada pantalla.
struct ImportarDatosIOS: ViewModifier {
    @Environment(Navegacion.self) private var navegacion
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?

    @State private var eligiendo = false
    @State private var tipo: PlantillaImportar = .personas
    @State private var porImportar: PorImportar?
    @State private var fallo: FalloDeLectura?
    @State private var vm = MiembrosViewModel()

    private var permisos: Permisos { Permisos.vigentes(sesion) }
    private func puede(_ t: PlantillaImportar) -> Bool {
        switch t {
        case .personas:    return permisos.administraPadron
        case .aportes:     return permisos.administraPadron && permisos.ve(.tesoreria)
        case .movimientos: return Importaciones.puedeImportar(permisos)
        }
    }

    func body(content: Content) -> some View {
        content
            .onChange(of: navegacion.pidiendoImportar, initial: true) { _, pedido in
                guard let pedido else { return }
                navegacion.pidiendoImportar = nil
                guard puede(pedido) else { return }
                tipo = pedido
                eligiendo = true
            }
            .fileImporter(isPresented: $eligiendo,
                          allowedContentTypes: [.commaSeparatedText, .plainText, .text, .data],
                          allowsMultipleSelection: false) { resultado in
                guard let url = try? resultado.get().first else { return }
                abrir(url)
            }
            .sheet(item: $porImportar) { p in
                HojaImportarIOS(documento: p.documento, archivo: p.archivo, tipo: p.tipo, vm: vm,
                                puedeAportes: puede(.aportes),
                                cambiarArchivo: { eligiendo = true })
            }
            .alert(L.t("No se pudo leer el archivo", "Couldn’t read the file"),
                   isPresented: Binding(get: { fallo != nil }, set: { if !$0 { fallo = nil } }),
                   presenting: fallo) { _ in
                Button(L.t("Elegir otro archivo", "Choose another file")) {
                    fallo = nil
                    eligiendo = true
                }
                if let url = tipo.archivoTemporal {
                    ShareLink(item: url) {
                        Text(L.t("Descargar la plantilla", "Download the template"))
                    }
                }
                Button(L.t("Cancelar", "Cancel"), role: .cancel) { fallo = nil }
            } message: { f in
                Text(f.mensaje)
            }
            .task { await vm.cargar() }
    }

    private func abrir(_ url: URL) {
        let nombre = url.lastPathComponent
        // Un Excel o un PDF se «leerían» como texto: el lector cae a Latin-1,
        // que acepta cualquier byte. Por la extensión se sabe antes.
        guard ["csv", "txt", "tsv"].contains(url.pathExtension.lowercased()) else {
            fallo = .formato(nombre); return
        }
        do {
            let doc = try CSVLector.leer(url)
            Task { @MainActor in
                // La lista al día antes de analizar: decide quién ya existe.
                await vm.cargar()
                porImportar = PorImportar(documento: doc, archivo: nombre, tipo: tipo)
            }
        } catch CSVLector.Fallo.vacio {
            fallo = .vacio(nombre)
        } catch {
            fallo = .formato(nombre)
        }
    }
}

// MARK: - La hoja

/// **Importar personas o aportes** (I2–I7, I10 · P2a, P3, P4).
///
/// - **iPhone:** dos pantallas seguidas —Columnas y Revisar— con el botón
///   principal siempre abajo, al alcance del pulgar.
/// - **iPad:** P2a, que eligió Iván: las columnas a la izquierda y lo que va
///   a pasar a la derecha, en vivo. Es lo mismo que el Mac.
///
/// El «Hecho» va dentro de la misma hoja, que no se cierra: así el paso de
/// aportes queda a un toque. Nada se escribe hasta confirmar.
private struct HojaImportarIOS: View {
    let documento: CSVLector.Documento
    let archivo: String
    let tipo: PlantillaImportar
    let vm: MiembrosViewModel
    let puedeAportes: Bool
    let cambiarArchivo: () -> Void

    @Environment(\.dismiss) private var cerrar
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(Navegacion.self) private var navegacion
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?

    private enum Paso: Equatable {
        case columnas, revisar
        case importando(hechas: Int, de: Int)
        case hecho(cuantos: Int, sinConexion: Bool)
    }

    @State private var paso: Paso = .columnas
    @State private var mapeo: [String: String] = [:]
    @State private var preparado = false
    @State private var motivo: String?
    @State private var viendoOmitidas = false
    /// Lo que se omitió y lo que se sumó, en el momento de importar: después la
    /// lista cambia y el análisis ya no diría lo mismo.
    @State private var omitidasAlImportar = 0
    @State private var totalAlImportar: Centavos = 0
    @State private var aniosAlImportar: [Int] = []

    // Movimientos (docs/PLAN-IMPORTAR-MOVIMIENTOS.md). El análisis se guarda
    // y se rehace solo cuando cambia algo: compara cada fila con todo lo que
    // ya hay, y como propiedad calculada corría en cada redibujado.
    @State private var existentes: [Movimiento] = []
    @State private var analisisMov: ImportadorMovimientos.Analisis?
    /// Las categorías nuevas del archivo ANTES de emparejarlas: la lista no
    /// puede encogerse mientras se eligen, o la fila elegida desaparecería.
    @State private var categoriasDelArchivo: [ImportadorMovimientos.CategoriaNueva] = []
    @State private var ordenElegido: OrdenDeFecha?
    @State private var tipoPorOmision: TipoMovimiento?
    @State private var equivalencias: [String: String] = [:]
    /// F11: los fondos del archivo que la iglesia no tiene, y qué hacer con
    /// cada uno. Como las categorías, la lista no encoge mientras se elige.
    @State private var fondosDelArchivo: [ImportadorMovimientos.FondoNuevo] = []
    @State private var decisionesFondo: [String: ImportadorMovimientos.DecisionFondo] = [:]
    @State private var ajustarApertura = true
    /// C13d: las filas de meses cerrados no entran, salvo que se les ponga el
    /// primer día abierto.
    @State private var candado = CandadoDeMeses.compartido
    @State private var moverCerradas = false
    @State private var ingresosAlImportar: (Int, Centavos) = (0, 0)
    @State private var gastosAlImportar: (Int, Centavos) = (0, 0)

    private var compacto: Bool { sizeClass == .compact }
    private var esPersonas: Bool { tipo == .personas }
    private var esMovimientos: Bool { tipo == .movimientos }
    private var campos: [CSVLector.Campo] {
        switch tipo {
        case .personas:    return ImportadorAportantes.campos
        case .aportes:     return ImportadorAportes.campos
        case .movimientos: return ImportadorMovimientos.campos
        }
    }

    // MARK: Los dos análisis

    private var mapeado: CSVLector.Documento { CSVLector.aplicar(mapeo, a: documento, campos: campos) }
    private var analisisPersonas: ImportadorAportantes.Analisis? {
        esPersonas ? try? ImportadorAportantes.analizar(mapeado, existentes: vm.items) : nil
    }
    private var analisisAportes: ImportadorAportes.Analisis? {
        tipo == .aportes ? try? ImportadorAportes.analizar(mapeado, existentes: vm.items) : nil
    }

    private func reanalizar(categorias: Bool = true) {
        guard esMovimientos else { return }
        let fondos = FondosViewModel.compartido
        func analizar(_ eq: [String: String],
                      _ df: [String: ImportadorMovimientos.DecisionFondo] = [:]) -> ImportadorMovimientos.Analisis {
            ImportadorMovimientos.analizar(mapeado, existentes: existentes, aportantes: vm.items,
                                           orden: ordenElegido, tipoPorOmision: tipoPorOmision,
                                           equivalencias: eq, fondos: fondos.fondos, decisionesFondo: df,
                                           fondoDeCategoria: fondos.fondoPorOmision,
                                           autor: sesion?.perfil.firma ?? "")
        }
        if categorias {
            let base = analizar([:])
            categoriasDelArchivo = base.categoriasNuevas
            fondosDelArchivo = base.fondosNuevos
        }
        analisisMov = analizar(equivalencias, decisionesFondo)
    }

    private var movimientosNuevos: [Movimiento] { conCandado(analisisMov?.aImportar ?? [], \.fecha) }
    /// Con meses cerrados la apertura no se toca (C12f).
    private var aperturaPropuesta: Centavos? {
        candado.ultimo != nil ? nil : Importaciones.aperturaAjustada(apertura: ConfiguracionIglesiaViewModel.compartido.config.saldoInicial,
                                       importados: movimientosNuevos, existentes: existentes)
    }

    private var personasAplicables: [Aportante] {
        (analisisPersonas?.filas ?? []).compactMap { f in
            switch f.destino { case .nuevo, .actualiza: return f.aportante; case .error: return nil }
        }
    }
    private var aportesNuevos: [Aporte] { conCandado(aportesDelArchivo, \.fecha) }
    private var aportesDelArchivo: [Aporte] {
        (analisisAportes?.filas ?? []).compactMap { f in
            if case .nuevo = f.destino { return f.aporte }
            return nil
        }
    }

    /// Lo que puede entrar: sin las filas de meses cerrados, o con su fecha
    /// cambiada al primer día abierto.
    private func conCandado<T>(_ filas: [T], _ fecha: WritableKeyPath<T, Date>) -> [T] {
        guard candado.ultimo != nil else { return filas }
        guard moverCerradas, let dia = candado.primerDiaAbierto else { return filas.filter { !candado.bloqueado($0[keyPath: fecha]) } }
        return filas.map { f in
            var f = f
            if candado.bloqueado(f[keyPath: fecha]) { f[keyPath: fecha] = dia }
            return f
        }
    }

    private struct FilaCerrada: Identifiable {
        let id: String, dia: String, periodo: String, titulo: String, detalle: String, cifra: String, ingreso: Bool
    }
    /// Las del archivo que caen en un mes cerrado, la más reciente primero.
    private var filasCerradas: [FilaCerrada] {
        guard candado.ultimo != nil else { return [] }
        let movs = (analisisMov?.aImportar ?? []).filter { candado.bloqueado($0.fecha) }.enumerated().map { i, m in
            FilaCerrada(id: "m\(i)", dia: FechasCierre.clave(m.fecha), periodo: CandadoDeMeses.periodo(m.fecha), titulo: m.titular,
                        detalle: m.esIngreso ? L.t("Ingreso", "Income") : L.t("Gasto", "Expense"),
                        cifra: Money.firmado(m.monto, ingreso: m.esIngreso), ingreso: m.esIngreso)
        }
        let aportes = tipo != .aportes ? [] : aportesDelArchivo.filter { candado.bloqueado($0.fecha) }.enumerated().map { i, a in
            FilaCerrada(id: "a\(i)", dia: FechasCierre.clave(a.fecha), periodo: CandadoDeMeses.periodo(a.fecha),
                        titulo: a.concepto, detalle: L.t("Ingreso", "Income"),
                        cifra: Money.firmado(a.monto, ingreso: true), ingreso: true)
        }
        return (movs + aportes).sorted { $0.dia > $1.dia }
    }

    /// C13d: cuántas no entran, de qué meses son y qué se puede hacer.
    @ViewBuilder
    private var seccionCerradas: some View {
        let f = filasCerradas
        if let ultimo = candado.ultimo, !f.isEmpty {
            // Reabrir solo sirve si con ese mes basta (C13e).
            let solo = f.allSatisfy { $0.periodo == ultimo }
            let mes = FechasCierre.mes(ultimo), n = f.count, otras = cuantos
            if moverCerradas {
                Section {
                    LabeledContent(L.t("Con fecha del \(candado.diaAbiertoLegible)", "Dated \(candado.diaAbiertoLegible)"), value: "\(n)")
                    Button(L.t("Dejarlas fuera", "Leave them out")) { withAnimation(.snappy) { moverCerradas = false } }
                        .foregroundStyle(Paleta.brand)
                } footer: {
                    Text(L.t("Eran de \(mes) o de antes, que ya están cerrados.", "They were from \(mes) or earlier, which are already closed."))
                }
            } else {
                Section {
                    LabeledContent { Text("\(otras)").monospacedDigit() } label: { Text(L.t("Entran", "Going in")) }
                    LabeledContent { Text("\(n)").monospacedDigit().foregroundStyle(Paleta.aviso) } label: {
                        Text(L.t("No entran", "Not going in"))
                        Text(solo ? L.t("Tienen fecha de \(mes)", "Dated \(FechasCierre.Mes(ultimo))")
                                 : L.t("Tienen fecha de \(mes) o antes", "Dated \(FechasCierre.Mes(ultimo)) or earlier"))
                    }
                }
                Section {
                    AvisoMesCerrado(periodo: solo ? ultimo : "",
                                    titulo: solo ? (n == 1 ? L.t("1 fila es de \(mes), que está cerrado", "1 row is from \(FechasCierre.Mes(ultimo)), which is closed")
                                                    : L.t("\(n) filas son de \(mes), que está cerrado", "\(n) rows are from \(FechasCierre.Mes(ultimo)), which is closed"))
                                        : n == 1 ? L.t("1 fila es de un mes cerrado", "1 row is from a closed month")
                                                   : L.t("\(n) filas son de meses cerrados", "\(n) rows are from closed months"),
                                    texto: (solo ? "" : Self.reparto(f.map(\.periodo)) + (otras == 0 ? "" : " ")) + (otras == 0 ? "" : (otras == 1
                                        ? L.t("La otra se puede importar.", "The other one can be imported.")
                                        : L.t("Las otras \(otras) se pueden importar.", "The other \(otras) can be imported."))),
                                    boton: n == 1 ? L.t("Ponerle el \(candado.diaAbiertoLegible)", "Date it \(candado.diaAbiertoLegible)")
                                                  : L.t("Ponerles el \(candado.diaAbiertoLegible)", "Date them \(candado.diaAbiertoLegible)")) {
                        withAnimation(.snappy) { moverCerradas = true }
                    }
                }
                .filaSuelta()
                Section {
                    ForEach(f.prefix(3)) { c in
                        HStack {
                            VStack(alignment: .leading, spacing: 1) {
                                Text([FechasCierre.corto(c.dia), c.titulo].filter { !$0.isEmpty }.joined(separator: " · "))
                                Text(c.detalle).font(.subheadline).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(c.cifra).monospacedDigit().foregroundStyle(Money.color(ingreso: c.ingreso))
                        }
                    }
                    if n > 3 { Text(L.t("y \(n - 3) más", "and \(n - 3) more")).foregroundStyle(.secondary) }
                }
            }
        }
    }

    /// «5 de octubre y 2 de septiembre.»
    static func reparto(_ periodos: [String]) -> String {
        let g = Dictionary(grouping: periodos) { $0 }.sorted { $0.key > $1.key }
        let t = g.map { L.t("\($0.value.count) de \(FechasCierre.mes($0.key))", "\($0.value.count) from \(FechasCierre.mes($0.key))") }
        guard t.count > 1 else { return (t.first ?? "") + "." }
        return t.dropLast().joined(separator: ", ") + L.t(" y ", " and ") + t.last! + "."
    }
    private var cuantos: Int {
        switch tipo {
        case .personas:    return personasAplicables.count
        case .aportes:     return aportesNuevos.count
        case .movimientos: return movimientosNuevos.count
        }
    }
    private var total: Centavos { aportesNuevos.reduce(0) { $0 + $1.monto } }

    /// Las omitidas de cualquiera de los dos, con lo que cada una enseña.
    private struct Omitida: Identifiable {
        let id: UUID
        let linea: Int
        let nombre: String
        let detalle: String?
        let motivo: String
    }
    private var omitidas: [Omitida] {
        if let a = analisisPersonas {
            return a.errores.map { f in
                var m = ""
                if case .error(let t) = f.destino { m = t }
                return Omitida(id: f.id, linea: f.linea,
                               nombre: f.nombre == "—" ? "" : f.nombre, detalle: nil, motivo: m)
            }
        }
        if let a = analisisAportes {
            return a.errores.map { f in
                var m = ""
                if case .error(let t) = f.destino { m = t }
                return Omitida(id: f.id, linea: f.linea, nombre: f.aportante,
                               detalle: "\(f.fecha) · \(f.monto)", motivo: m)
            }
        }
        if let a = analisisMov {
            return a.errores.map { f in
                var m = ""
                if case .error(let t) = f.destino { m = t }
                return Omitida(id: f.id, linea: f.linea,
                               nombre: f.concepto.isEmpty ? f.categoria : f.concepto,
                               detalle: [f.fecha, f.monto].filter { !$0.isEmpty }.joined(separator: " · "),
                               motivo: m)
            }
        }
        return []
    }

    /// En movimientos, además de la fecha, el importe: en una columna o en
    /// Entradas/Salidas, así que no puede ser un obligatorio suelto del mapeo.
    private var faltaObligatorio: Bool {
        !CSVLector.faltantes(mapeo, campos: campos).isEmpty
            || (esMovimientos && mapeo["monto"] == nil && mapeo["entrada"] == nil && mapeo["salida"] == nil)
    }

    private var porAnio: [(anio: Int, cuantos: Int, monto: Centavos)] {
        let cal = Calendar.current
        let g = Dictionary(grouping: aportesNuevos) { cal.component(.year, from: $0.fecha) }
        return g.keys.sorted().map { a in
            let l = g[a] ?? []
            return (a, l.count, l.reduce(0) { $0 + $1.monto })
        }
    }

    private var importando: Bool {
        if case .importando = paso { return true }
        return false
    }

    private var titulo: String {
        switch tipo {
        case .personas:    return L.t("Importar personas", "Import people")
        case .aportes:     return L.t("Importar aportes", "Import gifts")
        case .movimientos: return L.t("Importar movimientos", "Import transactions")
        }
    }
    private var filasDelArchivo: String {
        documento.filas.count == 1 ? L.t("1 fila", "1 row")
                                   : L.t("\(documento.filas.count) filas", "\(documento.filas.count) rows")
    }

    /// Adónde se va al terminar: Membresía, o Aportantes en el plan solo
    /// Tesorería. Los aportes, a Inicio.
    private var vePadron: Bool { Permisos.vigentes(sesion).vePadron }

    // MARK: Cuerpo

    var body: some View {
        NavigationStack {
            Group {
                if case .hecho(let n, let sinConexion) = paso {
                    hecho(n, sinConexion)
                } else if compacto {
                    if paso == .columnas { listaColumnas } else { listaRevisar }
                } else {
                    dosColumnas
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { barra }
            .safeAreaInset(edge: .bottom) { pie }
        }
        .interactiveDismissDisabled(importando)
        .presentationSizing(.page)
        .onAppear {
            guard !preparado else { return }
            preparado = true
            mapeo = CSVLector.mapeoSugerido(documento, campos: campos)
            // En el iPad no hay dos pasos: columnas y resumen van juntos.
            if !compacto { paso = .revisar }
        }
        .task {
            guard esMovimientos else { return }
            let repo = repositorioMovimientos()
            existentes = ((try? await repo.lista(tipo: .ingreso)) ?? []) + ((try? await repo.lista(tipo: .gasto)) ?? [])
            reanalizar()
        }
        .onChange(of: mapeo) { reanalizar() }
        .onChange(of: ordenElegido) { reanalizar() }
        .onChange(of: tipoPorOmision) { reanalizar() }
        .onChange(of: equivalencias) { reanalizar(categorias: false) }
        .onChange(of: decisionesFondo) { reanalizar(categorias: false) }
        .task { await FondosViewModel.compartido.cargar() }
    }

    @ToolbarContentBuilder
    private var barra: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            VStack(spacing: 0) {
                Text(tituloBarra).font(.headline)
                if !compacto, case .hecho = paso {} else if !compacto {
                    Text("\(archivo) · \(filasDelArchivo)")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        switch paso {
        case .columnas:
            ToolbarItem(placement: .cancellationAction) {
                Button(L.t("Cancelar", "Cancel")) { cerrar() }
            }
        case .revisar:
            ToolbarItem(placement: .cancellationAction) {
                if compacto {
                    Button { paso = .columnas } label: {
                        Label(L.t("Columnas", "Columns"), systemImage: "chevron.left").labelStyle(.titleAndIcon)
                    }
                } else {
                    Button(L.t("Cancelar", "Cancel")) { cerrar() }
                }
            }
            // P2a lleva «Importar 48» arriba; P4, el de aportes, abajo con la
            // cifra: allí el botón tiene que repetir el dinero.
            if !compacto && esPersonas && cuantos > 0 {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L.t("Importar \(cuantos)", "Import \(cuantos)"), action: importar)
                        .fontWeight(.semibold)
                        .tint(Paleta.brand)
                }
            }
        case .importando:
            ToolbarItem(placement: .cancellationAction) {
                Text(L.t("Columnas", "Columns")).foregroundStyle(.tertiary)
            }
        case .hecho:
            ToolbarItem(placement: .confirmationAction) {
                Button(L.t("Listo", "Done")) { cerrar() }.fontWeight(.semibold)
            }
        }
    }

    private var tituloBarra: String {
        switch paso {
        case .columnas: return compacto ? L.t("Columnas", "Columns") : titulo
        case .revisar, .importando:
            return compacto ? (esPersonas ? L.t("Revisar", "Review") : titulo) : titulo
        case .hecho: return ""
        }
    }

    // MARK: Paso 1 (I2)

    private var listaColumnas: some View {
        List {
            Section { progreso(1) }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
            Section {
                HStack(spacing: 12) {
                    Text("CSV")
                        .font(.caption2.bold())
                        .foregroundStyle(Paleta.brand)
                        .frame(width: 32, height: 32)
                        .background(Paleta.brandFill, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(archivo).font(.subheadline.weight(.medium)).lineLimit(1)
                        Text(filasDelArchivo).font(.footnote).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(L.t("Cambiar", "Change")) {
                        cerrar()
                        cambiarArchivo()
                    }
                    .foregroundStyle(Paleta.brand)
                }
            }
            seccionColumnas
        }
        .listStyle(.insetGrouped)
    }

    private func progreso(_ en: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Capsule().fill(Paleta.brand).frame(height: 4)
                Capsule().fill(en >= 2 ? Paleta.brand : Color(.tertiarySystemFill)).frame(height: 4)
            }
            Text(en == 1 ? L.t("Paso 1 de 2", "Step 1 of 2") : L.t("Paso 2 de 2", "Step 2 of 2"))
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var seccionColumnas: some View {
        Section {
            ForEach(campos) { campo in
                Picker(selection: Binding(
                    get: { mapeo[campo.clave] ?? "" },
                    set: { nueva in
                        // Una columna del archivo no alimenta dos campos.
                        if !nueva.isEmpty {
                            for (k, v) in mapeo where v == nueva && k != campo.clave { mapeo[k] = nil }
                        }
                        mapeo[campo.clave] = nueva.isEmpty ? nil : nueva
                    })) {
                    Text(L.t("— No importar —", "— Don’t import —")).tag("")
                    ForEach(documento.encabezados.filter { !$0.isEmpty }, id: \.self) { Text($0).tag($0) }
                } label: {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(campo.rotulo)
                        if campo.obligatorio {
                            Text(L.t("obligatorio", "required"))
                                .font(.caption)
                                .foregroundStyle(mapeo[campo.clave] == nil ? Paleta.negativo : .secondary)
                        }
                    }
                }
                .pickerStyle(.menu)
                .tint(mapeo[campo.clave] == nil ? .secondary : .primary)
            }
        } header: {
            Text(L.t("Qué columna es cuál", "Which column is which")).textCase(nil)
        } footer: {
            Text(esPersonas
                 ? L.t("Lo que dejes sin columna se queda vacío y se puede completar después en cada ficha.",
                       "Anything left unmapped stays empty and can be filled in later on each record.")
                 : esMovimientos
                 ? L.t("Basta con la fecha y el importe: en una sola columna (en negativo los gastos) o en Entradas y Salidas.",
                       "Date and amount are enough: in one column (expenses negative) or in Money in and Money out.")
                 : L.t("Cada aporte se apunta a una persona que ya esté en Tamio, por su id o por su nombre.",
                       "Each gift is linked to a person already in Tamio, by id or by name."))
        }
    }

    // MARK: Paso 2 (I3, I4, I7, I10)

    private var listaRevisar: some View {
        List {
            if compacto {
                Section { progreso(2) }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
            }
            contenidoRevisar
        }
        .listStyle(.insetGrouped)
        .disabled(importando)
        .opacity(importando ? 0.45 : 1)
    }

    @ViewBuilder
    private var contenidoRevisar: some View {
        if cuantos == 0, filasCerradas.isEmpty { avisoNada }
        switch tipo {
        case .personas:    resumenPersonas
        case .aportes:
            resumenAportes
            seccionCerradas
        case .movimientos:
            if esMovimientos && analisisMov == nil {
                Section { ProgressView().frame(maxWidth: .infinity) }
            } else {
                resumenMovimientos
                seccionCerradas
                opcionesMovimientos
            }
        }
        if !omitidas.isEmpty { seccionOmitidas }
    }

    /// I10: nada que importar, y por qué. Casi siempre, que la columna del
    /// nombre no es la que se eligió.
    private var avisoNada: some View {
        let n = documento.filas.count
        let sinNombre = esPersonas && (faltaObligatorio || omitidas.allSatisfy { $0.nombre.isEmpty })
        // Reimportar el mismo archivo de aportes: no hay nada malo, es que ya
        // están. Decir «revisa las omitidas» mandaba a buscar un fallo.
        let yaEstaban = (analisisAportes?.duplicados ?? 0) > 0 || (analisisMov?.duplicados ?? 0) > 0
        return Section {
            VStack(alignment: .leading, spacing: 4) {
                Text(L.t("Ninguna fila se puede importar", "No row can be imported"))
                    .font(.headline)
                Text(sinNombre
                     ? L.t("Ninguna de las \(n) filas tiene nombre. Revisa qué columna es la del nombre.",
                           "None of the \(n) rows has a name. Check which column holds the name.")
                     : yaEstaban
                     ? (esMovimientos
                        ? L.t("Los movimientos de este archivo ya estaban registrados: no se suma nada dos veces.",
                              "The transactions in this file were already recorded: nothing is added twice.")
                        : L.t("Los aportes de este archivo ya estaban registrados: no se suma nada dos veces.",
                              "The gifts in this file were already recorded: nothing is added twice."))
                     : L.t("Revisa las filas que se omiten, más abajo.", "Check the skipped rows below."))
                    .font(.subheadline)
                if compacto {
                    Button {
                        paso = .columnas
                    } label: {
                        Label(L.t("Columnas", "Columns"), systemImage: "chevron.left")
                    }
                    .foregroundStyle(Paleta.brand)
                    .padding(.top, 6)
                }
            }
            .padding(.vertical, 4)
            .listRowBackground(Paleta.aviso.opacity(0.13))
        }
    }

    private var resumenPersonas: some View {
        let a = analisisPersonas
        return Section {
            filaResumen("plus.circle.fill", Paleta.brand, a?.nuevos ?? 0, L.t("personas nuevas", "new people"))
            filaResumen("arrow.triangle.2.circlepath", Paleta.enlace, a?.actualizados ?? 0,
                        L.t("ya existen y se actualizarán", "already exist, will be updated"))
            filaResumen("exclamationmark.triangle.fill", Paleta.aviso, omitidas.count,
                        L.t("filas con problemas, se omitirán", "rows with problems, will be skipped"))
        } header: {
            Text(L.t("Qué va a pasar", "What will happen")).textCase(nil)
        } footer: {
            Text(L.t("Se reconocen por id, identificación fiscal o nombre. Si importas el mismo archivo otra vez, no se duplica nadie.",
                     "Matched by id, tax ID or name. Importing the same file again won’t duplicate anyone."))
        }
    }

    /// I7 · P4: el dinero, lo más grande de la pantalla.
    private var resumenAportes: some View {
        let anios = porAnio
        let mayor = anios.map(\.monto).max() ?? 1
        return Section {
            VStack(alignment: .leading, spacing: 10) {
                Text(L.t("Se va a sumar", "Will be added"))
                    .font(.footnote).foregroundStyle(.secondary)
                Text(Money.fmt(total))
                    .font(.system(size: 34, weight: .bold))
                    .tracking(-0.6)
                    .monospacedDigit()
                    .foregroundStyle(aportesNuevos.isEmpty ? .tertiary : .primary)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                Text(aportesNuevos.count == 1 ? L.t("1 aporte nuevo", "1 new gift")
                                              : L.t("\(aportesNuevos.count) aportes nuevos", "\(aportesNuevos.count) new gifts"))
                    .font(.subheadline).foregroundStyle(.secondary)
                ForEach(anios, id: \.anio) { a in
                    HStack(spacing: 10) {
                        Text(String(a.anio)).font(.subheadline).monospacedDigit()
                            .foregroundStyle(.secondary).frame(width: 44, alignment: .leading)
                        GeometryReader { g in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Paleta.brandFill)
                                Capsule().fill(Paleta.brand)
                                    .frame(width: g.size.width * CGFloat(a.monto) / CGFloat(max(mayor, 1)))
                            }
                        }
                        .frame(height: 8)
                        Text(Money.fmt(a.monto)).font(.subheadline.weight(.semibold)).monospacedDigit()
                            .frame(minWidth: 96, alignment: .trailing)
                    }
                }
                if !aportesNuevos.isEmpty {
                    Divider()
                    Text(avisoDinero).font(.footnote)
                }
            }
            .padding(.vertical, 6)
            filaResumen("equal.circle.fill", Paleta.enlace, analisisAportes?.duplicados ?? 0,
                        L.t("ya estaban registrados, se omiten", "already recorded, will be skipped"))
            filaResumen("exclamationmark.triangle.fill", Paleta.aviso, omitidas.count,
                        L.t("filas con problemas, se omiten", "rows with problems, will be skipped"))
        }
    }

    private var aniosLegibles: String {
        let a = porAnio.map { String($0.anio) }
        guard a.count > 1 else { return a.first ?? "" }
        return a.dropLast().joined(separator: ", ") + L.t(" y ", " and ") + a.last!
    }

    private var avisoDinero: String {
        L.t("Se sumarán \(Money.fmt(total)) a los informes y constancias de \(aniosLegibles). Comprueba que el total coincida con tus registros.",
            "\(Money.fmt(total)) will be added to the reports and statements for \(aniosLegibles). Check that the total matches your records.")
    }

    private func filaResumen(_ icono: String, _ tinta: Color, _ n: Int, _ texto: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icono).foregroundStyle(tinta).font(.title3)
            Text("\(n)").font(.title3.weight(.bold)).monospacedDigit()
                .foregroundStyle(n == 0 ? .tertiary : .primary)
            Text(texto).font(.subheadline).foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
    }

    // MARK: Movimientos

    /// Lo que entra y lo que sale, lo más grande de la pantalla, como el
    /// dinero de los aportes (P4).
    private var resumenMovimientos: some View {
        let a = analisisMov
        let ingresos = a?.ingresos ?? [], gastos = a?.gastos ?? []
        let suma: ([Movimiento]) -> Centavos = { $0.reduce(0) { $0 + $1.monto } }
        return Section {
            VStack(alignment: .leading, spacing: 10) {
                filaDinero(L.t("Entradas", "Money in"), ingresos.count == 1 ? L.t("1 ingreso", "1 income")
                           : L.t("\(ingresos.count) ingresos", "\(ingresos.count) incomes"),
                           "+\(Money.fmt(suma(ingresos)))", Paleta.brand, vacio: ingresos.isEmpty)
                filaDinero(L.t("Salidas", "Money out"), gastos.count == 1 ? L.t("1 gasto", "1 expense")
                           : L.t("\(gastos.count) gastos", "\(gastos.count) expenses"),
                           "−\(Money.fmt(suma(gastos)))", .primary, vacio: gastos.isEmpty)
                if let d = a?.primeraFecha, let h = a?.ultimaFecha {
                    Text(L.t("Del \(Fechas.corta(d)) al \(Fechas.corta(h))", "From \(Fechas.corta(d)) to \(Fechas.corta(h))"))
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 6)
            filaResumen("equal.circle.fill", Paleta.enlace, a?.duplicados ?? 0,
                        L.t("ya estaban registrados, se omiten", "already recorded, will be skipped"))
            filaResumen("exclamationmark.triangle.fill", Paleta.aviso, omitidas.count,
                        L.t("filas con problemas, se omiten", "rows with problems, will be skipped"))
        } header: {
            Text(L.t("Qué va a pasar", "What will happen")).textCase(nil)
        } footer: {
            Text(L.t("Los ingresos entran como ya depositados: no suman al efectivo en caja. Por revisar no pedirá el recibo de estos gastos. Si algo sale mal, se deshace entero desde Ajustes › Datos.",
                     "Income comes in as already deposited: it doesn’t add to cash on hand. To review won’t ask for receipts for these expenses. If something goes wrong, undo the whole import from Settings › Data."))
        }
    }

    private func filaDinero(_ titulo: String, _ cuantos: String, _ cifra: String,
                            _ tinta: Color, vacio: Bool) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 1) {
                Text(titulo).font(.footnote).foregroundStyle(.secondary)
                Text(cuantos).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Text(cifra)
                .font(.system(size: 26, weight: .bold)).monospacedDigit()
                .foregroundStyle(vacio ? AnyShapeStyle(.tertiary) : AnyShapeStyle(tinta))
                .minimumScaleFactor(0.6).lineLimit(1)
        }
    }

    /// Las preguntas que solo salen cuando hacen falta: el orden de las
    /// fechas, qué son las filas que no dicen su tipo, las categorías que
    /// Tamio no tiene y el saldo de apertura.
    @ViewBuilder
    private var opcionesMovimientos: some View {
        if let a = analisisMov {
            if a.fechaAmbigua || ordenElegido != nil { seccionFechas(a) }
            let sinTipo = L.t("No dice si es ingreso o gasto", "Doesn’t say whether it’s income or an expense")
            let cuantasSinTipo = a.errores.filter { $0.destino == .error(sinTipo) }.count
            if cuantasSinTipo > 0 || tipoPorOmision != nil { seccionSinTipo(cuantasSinTipo) }
            if !categoriasDelArchivo.isEmpty { seccionCategorias }
            if !fondosDelArchivo.isEmpty { seccionFondos }
            if let nueva = aperturaPropuesta { seccionApertura(nueva) }
        }
    }

    private func seccionFechas(_ a: ImportadorMovimientos.Analisis) -> some View {
        Section {
            Picker(L.t("Orden", "Order"), selection: Binding(
                get: { ordenElegido ?? a.ordenDeFecha },
                set: { ordenElegido = $0 })) {
                Text(L.t("Día/mes", "Day/month")).tag(OrdenDeFecha.diaMes)
                Text(L.t("Mes/día", "Month/day")).tag(OrdenDeFecha.mesDia)
            }
            .pickerStyle(.segmented)
        } header: {
            Text(L.t("Las fechas", "Dates")).textCase(nil)
        } footer: {
            Text(L.t("Ninguna fecha del archivo lo deja claro. Con día/mes, 03/04 es 3 de abril; con mes/día, 4 de marzo.",
                     "No date in the file makes it clear. With day/month, 03/04 is April 3; with month/day, March 4."))
        }
    }

    private func seccionSinTipo(_ cuantas: Int) -> some View {
        Section {
            Picker(L.t("Son", "They are"), selection: $tipoPorOmision) {
                Text(L.t("Omitirlas", "Skip them")).tag(TipoMovimiento?.none)
                Text(L.t("Ingresos", "Income")).tag(TipoMovimiento?.some(.ingreso))
                Text(L.t("Gastos", "Expenses")).tag(TipoMovimiento?.some(.gasto))
            }
        } header: {
            Text(L.t("Filas que no dicen si son ingreso o gasto", "Rows that don’t say income or expense")).textCase(nil)
        } footer: {
            Text(tipoPorOmision == nil
                 ? L.t("\(cuantas) filas tienen el importe en positivo y ni columna Tipo ni una categoría que lo diga.",
                       "\(cuantas) rows have a positive amount and neither a Type column nor a category that says.")
                 : L.t("Las filas que no lo dicen entran así. Las que sí lo dicen, como lo dicen.",
                       "Rows that don’t say come in like this. Rows that do, as they say."))
        }
    }

    /// Cada categoría que Tamio no tiene: se crea como propia de la iglesia, o
    /// se empareja con una que ya existe («Luz» → Utilidades).
    private var seccionCategorias: some View {
        Section {
            ForEach(categoriasDelArchivo) { c in
                let clave = CSVLector.normalizar(c.nombre)
                Picker(selection: Binding(
                    get: { equivalencias[clave] ?? "" },
                    set: { equivalencias[clave] = $0.isEmpty ? nil : $0 })) {
                    Text(L.t("Crear «\(c.nombre)»", "Create “\(c.nombre)”")).tag("")
                    ForEach(Catalogos.categorias(c.tipo), id: \.self) { Text($0).tag($0) }
                } label: {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(c.nombre)
                        Text((c.tipo == .ingreso ? L.t("Ingreso", "Income") : L.t("Gasto", "Expense"))
                             + " · " + (c.filas == 1 ? L.t("1 fila", "1 row") : L.t("\(c.filas) filas", "\(c.filas) rows")))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .pickerStyle(.menu)
            }
        } header: {
            Text(L.t("Categorías que Tamio no tiene", "Categories Tamio doesn’t have")).textCase(nil)
        } footer: {
            Text(L.t("Las que dejes en «Crear» se añaden a las categorías de la iglesia.",
                     "Those left on “Create” are added to the church’s categories."))
        }
    }

    /// **Cada fondo que Tamio no tiene** (F11 nota 4): crearlo libre o
    /// restringido, o usar uno que ya existe. Se propone el que se parece; si
    /// no hay, crearlo libre.
    private var seccionFondos: some View {
        let fondos = FondosViewModel.compartido
        return Section {
            ForEach(fondosDelArchivo) { f in
                let porOmision: ImportadorMovimientos.DecisionFondo = f.propuesto.map { .usar($0) } ?? .crear(restringido: false)
                Picker(selection: Binding(
                    get: { decisionesFondo[f.id] ?? porOmision },
                    set: { decisionesFondo[f.id] = $0 })) {
                    Text(L.t("Crear «\(f.nombre)» · libre", "Create “\(f.nombre)” · unrestricted"))
                        .tag(ImportadorMovimientos.DecisionFondo.crear(restringido: false))
                    Label(L.t("Crear «\(f.nombre)» · restringido", "Create “\(f.nombre)” · restricted"), systemImage: "lock.fill")
                        .tag(ImportadorMovimientos.DecisionFondo.crear(restringido: true))
                    Divider()
                    Text(L.t("Usar «\(fondos.general)»", "Use “\(fondos.general)”"))
                        .tag(ImportadorMovimientos.DecisionFondo.usar(nil))
                    ForEach(fondos.activos) { e in
                        Text(L.t("Usar «\(e.nombre)»", "Use “\(e.nombre)”")).tag(ImportadorMovimientos.DecisionFondo.usar(e.id))
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 4) {
                            Text(f.nombre)
                            if decisionesFondo[f.id] == .crear(restringido: true) {
                                Image(systemName: "lock.fill").font(.caption).foregroundStyle(Paleta.morado)
                            }
                        }
                        Text((f.filas == 1 ? L.t("1 fila", "1 row") : L.t("\(f.filas) filas", "\(f.filas) rows"))
                             + (f.propuesto != nil && decisionesFondo[f.id] == nil ? L.t(" · propuesto", " · suggested") : ""))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .pickerStyle(.menu)
            }
        } header: {
            Text(L.t("Fondos que Tamio no tiene", "Funds Tamio doesn’t have")).textCase(nil)
        } footer: {
            Text(L.t("Los que dejes en «Crear» se añaden a los fondos de la iglesia. Las filas sin fondo van al de su categoría o al General.",
                     "Those left on “Create” are added to the church’s funds. Rows without a fund go to their category’s fund or the general fund."))
        }
    }

    private func seccionApertura(_ nueva: Centavos) -> some View {
        let actual = ConfiguracionIglesiaViewModel.compartido.config.saldoInicial
        return Section {
            Toggle(isOn: $ajustarApertura) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L.t("Ajustar el saldo de apertura", "Adjust the opening balance"))
                    Text("\(Money.fmt(actual)) → \(Money.fmt(nueva))")
                        .font(.subheadline).monospacedDigit().foregroundStyle(.secondary)
                }
            }
            .tint(Paleta.brand)
        } header: {
            Text(L.t("Saldo de apertura", "Opening balance")).textCase(nil)
        } footer: {
            Text(L.t("Hay movimientos anteriores a los que ya están en Tamio, y la apertura (Ajustes › Iglesia) ya incluía ese dinero. Sin ajustarla, en Reportes contaría dos veces.",
                     "Some transactions are older than what’s already in Tamio, and the opening balance (Settings › Church) already included that money. Without adjusting it, Reports would count it twice."))
        }
    }

    /// Cada omitida en dos renglones (línea y nombre; el motivo en rojo
    /// debajo) para que en pantalla estrecha no se corten. Con más de diez,
    /// un filtro por motivo (I4); se ven cincuenta y luego «y N más…».
    private var seccionOmitidas: some View {
        let todas = omitidas
        let motivos = Array(Set(todas.map(\.motivo))).sorted()
        let filtradas = motivo.map { m in todas.filter { $0.motivo == m } } ?? todas
        return Section {
            if todas.count > 10 && motivos.count > 1 {
                Picker("", selection: $motivo) {
                    Text(L.t("Todas \(todas.count)", "All \(todas.count)")).tag(String?.none)
                    ForEach(motivos, id: \.self) { m in
                        Text("\(m) \(todas.filter { $0.motivo == m }.count)").tag(String?.some(m))
                    }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
            ForEach(filtradas.prefix(50)) { o in
                VStack(alignment: .leading, spacing: 1) {
                    (Text(L.t("Línea \(o.linea) · ", "Row \(o.linea) · ")).foregroundColor(.secondary)
                     + Text(o.nombre.isEmpty ? L.t("(sin nombre)", "(no name)") : o.nombre)
                        .foregroundColor(o.nombre.isEmpty ? .secondary : .primary)
                        .fontWeight(.medium))
                        .font(.body)
                    Text(o.motivo).font(.subheadline).foregroundStyle(Paleta.negativo)
                    if let d = o.detalle {
                        Text(d).font(.footnote).monospacedDigit().foregroundStyle(.secondary)
                    }
                }
            }
            if filtradas.count > 50 {
                Text(L.t("y \(filtradas.count - 50) más…", "and \(filtradas.count - 50) more…"))
                    .font(.footnote).foregroundStyle(.secondary)
            }
        } header: {
            Text(L.t("Filas que se omiten", "Skipped rows")).textCase(nil)
        } footer: {
            Text(esPersonas || esMovimientos
                 ? L.t("Arregla estas filas en tu archivo y vuelve a importarlo: las que ya entraron no se duplican.",
                       "Fix these rows in your file and import it again: the ones already in won’t be duplicated.")
                 : L.t("Arregla estas filas en tu archivo y vuelve a importarlo: los aportes que ya entraron no se duplican.",
                       "Fix these rows in your file and import it again: gifts already in won’t be duplicated."))
        }
    }

    // MARK: iPad (P2a · P4)

    private var dosColumnas: some View {
        HStack(spacing: 0) {
            List { seccionColumnas }
                .listStyle(.insetGrouped)
                .frame(maxWidth: .infinity)
                .disabled(importando)
            Divider()
            List { contenidoRevisar }
                .listStyle(.insetGrouped)
                .frame(maxWidth: .infinity)
                .opacity(importando ? 0.45 : 1)
        }
    }

    // MARK: Pie

    @ViewBuilder
    private var pie: some View {
        switch paso {
        case .columnas:
            VStack(spacing: 8) {
                botonGrande(L.t("Continuar", "Continue"), activo: !faltaObligatorio) { paso = .revisar }
                BotonPlantilla(tipo: tipo, estilo: .enlace)
            }
            .barraInferiorImportar()
        case .revisar:
            // En el iPad las personas se importan desde la barra (P2a); los
            // aportes, abajo y con la cifra (P4).
            if compacto || !esPersonas {
                Group {
                    if cuantos == 0 {
                        botonGrande(L.t("Nada que importar", "Nothing to import"), activo: false) {}
                    } else {
                        botonGrande(rotuloImportar, activo: true, accion: importar)
                    }
                }
                .frame(maxWidth: compacto ? .infinity : 400)
                .frame(maxWidth: .infinity, alignment: compacto ? .center : .trailing)
                .barraInferiorImportar()
            }
        case .importando(let hechas, let de):
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(esPersonas
                         ? (de == 1 ? L.t("Importando 1 persona…", "Importing 1 person…")
                                    : L.t("Importando \(de) personas…", "Importing \(de) people…"))
                         : esMovimientos
                         ? (de == 1 ? L.t("Importando 1 movimiento…", "Importing 1 transaction…")
                                    : L.t("Importando \(de) movimientos…", "Importing \(de) transactions…"))
                         : (de == 1 ? L.t("Importando 1 aporte…", "Importing 1 gift…")
                                    : L.t("Importando \(de) aportes…", "Importing \(de) gifts…")))
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Text("\(hechas) / \(de)").font(.subheadline).monospacedDigit().foregroundStyle(.secondary)
                }
                ProgressView(value: Double(hechas), total: Double(max(de, 1)))
                    .tint(Paleta.brand)
                Text(L.t("Tarda unos segundos.", "This takes a few seconds."))
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .barraInferiorImportar()
        case .hecho:
            VStack(spacing: 10) {
                if esPersonas && puedeAportes {
                    Button {
                        cerrar()
                        navegacion.pidiendoImportar = .aportes
                    } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L.t("Opcional", "Optional"))
                                    .font(.caption.weight(.semibold)).foregroundStyle(Paleta.brand)
                                Text(L.t("Trae también los aportes de años anteriores",
                                         "Also bring in gifts from past years"))
                                    .font(.body.weight(.semibold)).foregroundStyle(.primary)
                                    .multilineTextAlignment(.leading)
                                if !compacto {
                                    Text(L.t("Así los informes y las constancias anuales salen completos desde hoy.",
                                             "So reports and annual statements are complete from today."))
                                        .font(.subheadline).foregroundStyle(.secondary)
                                        .multilineTextAlignment(.leading)
                                }
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                        }
                        .padding(.horizontal, 16).padding(.vertical, 14)
                        .background(Color(.secondarySystemGroupedBackground),
                                    in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
                botonGrande(destinoRotulo, activo: true) {
                    irAlDestino()
                    cerrar()
                }
            }
            .frame(maxWidth: compacto ? .infinity : 560)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
        }
    }

    private var rotuloImportar: String {
        if !moverCerradas, !filasCerradas.isEmpty, cuantos > 0 {
            return cuantos == 1 ? L.t("Importar la otra", "Import the other one")
                                : L.t("Importar las otras \(cuantos)", "Import the other \(cuantos)")
        }
        if esPersonas { return L.t("Importar \(cuantos)", "Import \(cuantos)") }
        if esMovimientos {
            return cuantos == 1 ? L.t("Importar 1 movimiento", "Import 1 transaction")
                                : L.t("Importar \(cuantos) movimientos", "Import \(cuantos) transactions")
        }
        if !compacto {
            return L.t("Importar \(cuantos) · \(Money.fmt(total))", "Import \(cuantos) · \(Money.fmt(total))")
        }
        return cuantos == 1 ? L.t("Importar 1 aporte", "Import 1 gift")
                            : L.t("Importar \(cuantos) aportes", "Import \(cuantos) gifts")
    }

    private var destinoRotulo: String {
        if !esPersonas { return L.t("Ir al Inicio", "Go to Home") }
        return vePadron ? L.t("Ir a Membresía", "Go to Membership") : L.t("Ir a Aportantes", "Go to Contributors")
    }

    private func irAlDestino() {
        let seccion = !esPersonas ? "inicio" : (vePadron ? "membresia" : "miembros")
        navegacion.seccion = seccion
        navegacion.pestana = Navegacion.pestana(de: seccion)
    }

    @ViewBuilder
    private func botonGrande(_ titulo: String, activo: Bool, accion: @escaping () -> Void) -> some View {
        if activo {
            Button(action: accion) {
                Text(titulo)
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .etiquetaSobreRelleno()
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.roundedRectangle(radius: 14))
            .tint(Paleta.brand)
        } else {
            // **Apagado pero legible**, como «Nada que importar» del handoff:
            // `.disabled` sobre el botón verde lo dejaba casi en blanco sobre
            // la barra, y ese texto es justo lo que explica por qué no se puede.
            Text(titulo)
                .font(.headline)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(Color(.tertiarySystemFill),
                            in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .accessibilityAddTraits(.isButton)
                .accessibilityRemoveTraits(.isStaticText)
        }
    }

    // MARK: Hecho (I6 · P3)

    private func hecho(_ n: Int, _ sinConexion: Bool) -> some View {
        ScrollView {
            VStack(spacing: 12) {
                Image(systemName: "checkmark")
                    .font(.system(size: 30, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 64, height: 64)
                    .background(Paleta.brand, in: Circle())
                Text(tituloHecho(n))
                    .font(.system(size: 26, weight: .bold))
                    .tracking(-0.4)
                Text(cuerpoHecho)
                    .font(.body)
                    .foregroundStyle(.secondary)
                if omitidasAlImportar > 0 && esPersonas {
                    Button(omitidasAlImportar == 1
                           ? L.t("Ver la fila omitida", "See the skipped row")
                           : L.t("Ver las \(omitidasAlImportar) filas omitidas",
                                 "See the \(omitidasAlImportar) skipped rows")) {
                        viendoOmitidas.toggle()
                    }
                    .foregroundStyle(Paleta.brand)
                }
                if sinConexion {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Image(systemName: "icloud").foregroundStyle(.secondary)
                        (Text(aparato).bold()
                         + Text(" · ")
                         + Text(L.t("Ahora no hay internet. Ya están en Tamio y subirán solas cuando vuelva la conexión.",
                                    "There’s no internet right now. They’re already in Tamio and will upload on their own when you’re back online."))
                            .foregroundColor(.secondary))
                            .font(.subheadline)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 12)
                    .background(Color(.secondarySystemGroupedBackground),
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .padding(.top, 6)
                }
                if viendoOmitidas {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(omitidas.prefix(50)) { o in
                            VStack(alignment: .leading, spacing: 1) {
                                Text(L.t("Línea \(o.linea) · ", "Row \(o.linea) · ")
                                     + (o.nombre.isEmpty ? L.t("(sin nombre)", "(no name)") : o.nombre))
                                Text(o.motivo).font(.subheadline).foregroundStyle(Paleta.negativo)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(14)
                    .background(Color(.secondarySystemGroupedBackground),
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: 480)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24)
            .padding(.top, 36)
        }
        .background(Color(.systemGroupedBackground))
    }

    private var aparato: String {
        UIDevice.current.userInterfaceIdiom == .pad ? L.t("Guardado en este iPad", "Saved on this iPad")
                                                    : L.t("Guardado en este iPhone", "Saved on this iPhone")
    }

    private func tituloHecho(_ n: Int) -> String {
        if esMovimientos {
            return n == 1 ? L.t("1 movimiento registrado", "1 transaction recorded")
                          : L.t("\(n) movimientos registrados", "\(n) transactions recorded")
        }
        if esPersonas {
            return n == 1 ? L.t("1 persona ya está en Tamio", "1 person is now in Tamio")
                          : L.t("\(n) personas ya están en Tamio", "\(n) people are now in Tamio")
        }
        return n == 1 ? L.t("1 aporte registrado", "1 gift recorded")
                      : L.t("\(n) aportes registrados", "\(n) gifts recorded")
    }

    private var cuerpoHecho: String {
        if esMovimientos {
            let (ni, ti) = ingresosAlImportar, (ng, tg) = gastosAlImportar
            let ingresos = ni == 1 ? L.t("1 ingreso", "1 income entry") : L.t("\(ni) ingresos", "\(ni) income entries")
            let gastos = ng == 1 ? L.t("1 gasto", "1 expense") : L.t("\(ng) gastos", "\(ng) expenses")
            return L.t("\(ingresos) por \(Money.fmt(ti)) y \(gastos) por \(Money.fmt(tg)). Ya cuentan en Inicio y en Reportes. Si algo no cuadra, se deshace entero desde Ajustes › Datos.",
                       "\(ingresos) for \(Money.fmt(ti)) and \(gastos) for \(Money.fmt(tg)). They already count in Home and Reports. If something’s off, undo the whole import from Settings › Data.")
        }
        if !esPersonas {
            let rango: String
            if let a = aniosAlImportar.first, let b = aniosAlImportar.last, a != b {
                rango = L.t("entre \(a) y \(b)", "across \(a)–\(b)")
            } else {
                rango = L.t("en \(aniosAlImportar.first.map(String.init) ?? "")",
                            "in \(aniosAlImportar.first.map(String.init) ?? "")")
            }
            return L.t("Suman \(Money.fmt(totalAlImportar)) \(rango). Los informes y las constancias de esos años ya los incluyen.",
                       "They total \(Money.fmt(totalAlImportar)) \(rango). Reports and statements for those years already include them.")
        }
        let donde = vePadron ? L.t("Las encontrarás en Membresía.", "You’ll find them in Membership.")
                             : L.t("Las encontrarás en Aportantes.", "You’ll find them in Contributors.")
        guard omitidasAlImportar > 0 else { return donde }
        return donde + " " + (omitidasAlImportar == 1
            ? L.t("1 fila se quedó fuera: arréglala en el archivo e impórtalo otra vez.",
                  "1 row was left out: fix it in the file and import it again.")
            : L.t("\(omitidasAlImportar) filas se quedaron fuera: arréglalas en el archivo e impórtalo otra vez.",
                  "\(omitidasAlImportar) rows were left out: fix them in the file and import it again."))
    }

    // MARK: Importar

    private func importar() {
        let n = cuantos
        guard n > 0 else { return }
        omitidasAlImportar = omitidas.count
        totalAlImportar = total
        aniosAlImportar = porAnio.map(\.anio)
        let personas = personasAplicables
        let lote = (analisisAportes?.porAportante ?? [:]).mapValues { conCandado($0, \.fecha) }
        let movimientos = movimientosNuevos
        let nuevas = analisisMov?.categoriasNuevas ?? []
        let fondosNuevos = analisisMov?.fondosNuevos ?? []
        let apertura = ajustarApertura ? aperturaPropuesta : nil
        let suma: ([Movimiento]) -> Centavos = { $0.reduce(0) { $0 + $1.monto } }
        let ing = movimientos.filter { $0.tipo == .ingreso }, gas = movimientos.filter { $0.tipo == .gasto }
        ingresosAlImportar = (ing.count, suma(ing))
        gastosAlImportar = (gas.count, suma(gas))
        paso = .importando(hechas: 0, de: n)
        Task { @MainActor in
            if esMovimientos {
                _ = try? await Importaciones.importar(
                    movimientos, categoriasNuevas: nuevas, fondosNuevos: fondosNuevos,
                    decisionesFondo: decisionesFondo, archivo: archivo,
                    autor: sesion?.perfil.firma ?? "", autorId: sesion?.perfil.id ?? "",
                    ajustarApertura: apertura) { k in paso = .importando(hechas: k, de: n) }
            } else if esPersonas {
                await vm.importar(personas) { k in paso = .importando(hechas: k, de: n) }
            } else {
                await vm.importarAportes(lote, archivo: archivo, autor: sesion?.perfil.firma ?? "") { k in
                    paso = .importando(hechas: k, de: n)
                }
            }
            await MotorSincronizacion.compartido.sincronizar()
            let motor = MotorSincronizacion.compartido
            paso = .hecho(cuantos: n, sinConexion: motor.haFallado || motor.pendientes > 0)
        }
    }
}

private extension View {
    /// La barra de abajo de la hoja: fondo de barra y el botón a una mano.
    func barraInferiorImportar() -> some View {
        self
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 8)
            .frame(maxWidth: .infinity)
            .background(.bar)
    }
}
