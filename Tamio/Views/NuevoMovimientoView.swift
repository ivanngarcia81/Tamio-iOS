import SwiftUI
import UniformTypeIdentifiers

struct NuevoMovimientoView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?

    /// Con quién se firma lo que se captura aquí. Si el perfil no trae nombre
    /// cae al correo, y solo si tampoco hay a un genérico: una auditoría sin
    /// autor no sirve, pero inventarse un autor sirve todavía menos.
    private var autor: String {
        let f = sesion?.perfil.firma ?? ""
        return f.isEmpty ? L.t("Sin identificar", "Unidentified") : f
    }

    private let existente: Movimiento?
    /// **G · «Crear movimiento con estos datos».** La línea del banco de la
    /// que sale: arriba como referencia fija, y lo que viene de ella lleva la
    /// etiqueta BANCO. Quien llama empareja al guardar.
    private let desdeBanco: DesdeBanco?
    private let onGuardar: (Movimiento) -> Void
    private let onNuevoFolio: (() async -> String)?

    @State private var folioActual: String
    @State private var tipo: TipoMovimiento
    @State private var importe: String
    @State private var categoria: String
    /// Desglose libre dentro de la categoría ("Otro → Reembolso"). La columna
    /// existía en Supabase y se conservaba al editar, pero la hoja nunca la
    /// pedía: no había forma de capturarla.
    @State private var subcategoria: String
    /// De qué fondo es; nil = el General (F3). Viene de la categoría hasta que
    /// alguien lo elige a mano (`fondoTocado`).
    @State private var fondo: String?
    @State private var fondoTocado: Bool
    @State private var fondos = FondosViewModel.compartido
    @State private var fecha: Date
    @State private var metodo: String
    @State private var concepto: String
    // Sección APORTANTE (ingreso)
    /// Quién aporta. Antes era un `String` elegido de una lista de cinco
    /// nombres escritos en el código, que no existían en el padrón: no se podía
    /// capturar a nadie real, y el pie que prometía escribir el nombre de un
    /// visitante no tenía dónde escribirlo.
    @State private var aportante: SeleccionAportante
    @State private var nombreVisitante: String
    @State private var catalogo: [AportanteBreve] = []
    @State private var darConstanciaAnual: Bool
    // Sección BENEFICIARIO (gasto)
    @State private var pagadoA: String
    @State private var rfc: String
    // Sección MÁS
    @State private var repiteMensual: Bool
    @State private var notas: String
    @State private var marcadoPendiente: Bool
    @State private var incluidoEnCorte: Bool
    /// Ruta del comprobante dentro del bucket: es lo que se guarda. Antes aquí
    /// vivía el nombre del archivo elegido y nada más, así que el documento no
    /// salía del teléfono.
    @State private var comprobante: String?
    /// Nombre original, solo para enseñarlo mientras dura esta edición: la ruta
    /// guardada es un UUID y no dice nada a quien la lee.
    @State private var nombreComprobante: String?
    @State private var subiendoComprobante = false
    @State private var errorComprobante: String?
    @State private var mostrarImportador = false
    /// El importe es el primer campo: se enfoca al presentar la hoja para que
    /// salga el teclado y se lea como editable y no como texto gris estático.
    @FocusState private var importeEnfocado: Bool
    /// Al cerrarse, el calendario le devuelve el teclado al importe. Encendido
    /// si se eligió un mes cerrado: el teclado taparía el aviso y sus botones.
    @State private var soltarTeclado = false
    /// Se enciende al intentar guardar, no al abrir.
    @State private var mostrarFaltan = false
    /// **Una hoja, un movimiento.** Guardar llama a `onGuardar` y luego a
    /// `dismiss()`, y entre las dos la hoja sigue recibiendo toques: un
    /// segundo toque rápido en un aparato de verdad crearía otro movimiento,
    /// con otro folio, que no parece duplicado. Visto por DobleToque en el
    /// iPhone físico el 23-sep (la prueba no llegó a dar el segundo toque,
    /// pero el hueco estaba en el código).
    @State private var guardado = false

    init(tipo: TipoMovimiento, folio: String, existente: Movimiento?,
         desdeBanco: DesdeBanco? = nil,
         onGuardar: @escaping (Movimiento) -> Void,
         onNuevoFolio: (() async -> String)? = nil) {
        self.existente = existente
        self.desdeBanco = desdeBanco
        self.onGuardar = onGuardar
        self.onNuevoFolio = onNuevoFolio
        let t = existente?.tipo ?? tipo
        _folioActual = State(initialValue: existente?.folio ?? folio)
        _tipo = State(initialValue: t)
        _importe = State(initialValue: existente.map { Self.aTexto($0.monto) } ?? "")
        // Un gasto nuevo arranca SIN categoría. Antes tomaba la primera del
        // catálogo, así que se guardaba como "Compensación" a quien no llegó a
        // tocar el campo, y un gasto mal clasificado no se nota hasta el
        // reporte anual. En un ingreso sí se preselecciona: es el diezmo del
        // domingo, cientos de capturas seguidas, y ahí obligar a un toque de
        // más por registro cuesta más de lo que evita.
        // Lo heredado se normaliza a su clave al abrir la ficha: un `Tithe`
        // viejo entra como `diezmo` y sale guardado así, sin migración ni
        // aviso. **Los paréntesis importan**: sin ellos el `.map` se aplica al
        // `String` —recorriendo sus CARACTERES— y no al opcional.
        let heredada = (existente?.categoria).map(Catalogos.categoriaGuardable)
        let catInicial = heredada ?? (t == .ingreso ? (Catalogos.clavesDeCategoria(t).first ?? "") : "")
        _categoria = State(initialValue: catInicial)
        // Editar no mueve el fondo de un movimiento que ya tiene uno: cuenta
        // como elegido.
        _fondo = State(initialValue: existente.map { $0.fondo }
                       ?? FondosViewModel.compartido.fondoPorOmision(categoria: catInicial))
        _fondoTocado = State(initialValue: existente != nil)
        _subcategoria = State(initialValue: existente?.subcategoria ?? "")
        _fecha = State(initialValue: existente?.fecha ?? Date())
        _metodo = State(initialValue: existente?.metodo ?? (Catalogos.metodos.first ?? ""))
        _concepto = State(initialValue: existente?.nota ?? "")
        _aportante = State(initialValue: Self.seleccionInicial(existente))
        _nombreVisitante = State(initialValue: existente?.aportanteNombre ?? "")
        _darConstanciaAnual = State(initialValue: existente?.darConstanciaAnual ?? false)
        _pagadoA = State(initialValue: existente?.pagadoA ?? "")
        _rfc = State(initialValue: existente?.rfc ?? "")
        _repiteMensual = State(initialValue: existente?.repiteMensual ?? false)
        _notas = State(initialValue: existente?.notasAuditoria ?? "")
        _marcadoPendiente = State(initialValue: existente?.marcadoPendiente ?? false)
        _incluidoEnCorte = State(initialValue: existente?.incluidoEnCorte ?? true)
        _comprobante = State(initialValue: existente?.comprobante)
        if let b = desdeBanco {
            _importe = State(initialValue: Self.aTexto(abs(b.monto)))
            _fecha = State(initialValue: b.fecha)
            // La que propone la categoría de Plaid; sin propuesta, vacía y
            // pedida en naranja: aquí no vale la primera del catálogo.
            _categoria = State(initialValue: b.categoria)
            // «Crear gasto» propone el fondo de la categoría sugerida (F3 nota 4).
            _fondo = State(initialValue: FondosViewModel.compartido.fondoPorOmision(categoria: b.categoria))
            _metodo = State(initialValue: b.metodo)
            _pagadoA = State(initialValue: t == .gasto ? b.descripcion : "")
            _concepto = State(initialValue: t == .ingreso ? b.descripcion : "")
            // Pasa por Por revisar, como cualquier movimiento importado.
            _marcadoPendiente = State(initialValue: true)
            // No es efectivo: no va al corte del domingo.
            _incluidoEnCorte = State(initialValue: false)
        }
    }

    /// Lo que la hoja toma de una línea del banco (G).
    struct DesdeBanco {
        /// «19 sept · ••1234».
        let referencia: String
        /// Como lo escribe el banco: «THE HOME DEPOT #6512».
        let nombre: String
        /// Con el signo del banco.
        let monto: Centavos
        let fecha: Date
        /// El comercio si Plaid lo reconoce: va a «Pagado a» o al concepto.
        let descripcion: String
        /// Clave de categoría propuesta, o vacía.
        let categoria: String
        let metodo: String
    }

    private var editando: Bool { existente != nil }

    /// Las tres formas de responder "¿quién aporta?".
    private enum SeleccionAportante: Hashable {
        case sinAsignar
        /// Una ficha del padrón, por su `members.uid`.
        case miembro(String)
        /// Alguien sin ficha: un visitante, una aseguradora.
        case visitante
    }

    private static let sinAsignar = L.t("Sin asignar", "Unassigned")
    private static let etiquetaVisitante = L.t("Otra persona o entidad…",
                                               "Someone else…")

    /// Con qué opción se abre la hoja al editar un movimiento existente.
    private static func seleccionInicial(_ m: Movimiento?) -> SeleccionAportante {
        guard let m else { return .sinAsignar }
        if let uid = m.memberUid { return .miembro(uid) }
        if let nombre = m.aportanteNombre, !nombre.isEmpty { return .visitante }
        return .sinAsignar
    }

    /// El catálogo, más la ficha del movimiento que se edita si ya no está en
    /// él: un `Picker` no puede marcar una opción que no existe entre las suyas.
    private var opcionesAportante: [AportanteBreve] {
        guard case .miembro(let uid) = aportante,
              !catalogo.contains(where: { $0.id == uid }) else { return catalogo }
        return [AportanteBreve(id: uid, nombre: existente?.miembro ?? uid)] + catalogo
    }

    /// El nombre a mostrar y guardar, ya resuelto.
    private var nombreAportante: String? {
        switch aportante {
        case .sinAsignar: return nil
        case .miembro(let uid): return opcionesAportante.first { $0.id == uid }?.nombre
        case .visitante:
            let limpio = nombreVisitante.trimmingCharacters(in: .whitespaces)
            return limpio.isEmpty ? nil : limpio
        }
    }

    /// Catálogo compartido con la hoja de edición, más el valor vigente si no
    /// está en él: un `Picker` no puede marcar una selección que no exista
    /// entre sus opciones.
    /// **Claves, no etiquetas.** Lo que el `Picker` marca es lo que se guarda,
    /// así que aquí van las claves y la etiqueta se pinta en el `Text`. Ver
    /// `Catalogos.clavesDeCategoria`.
    private var categorias: [String] {
        Catalogos.conValorVigente(Catalogos.clavesDeCategoria(tipo), categoria)
    }
    private var metodos: [String] { Catalogos.conValorVigente(Catalogos.metodos, metodo) }

    /// El importe tecleado, ya leído. `nil` mientras no sea un número.
    private var montoTecleado: Centavos? { Self.centavos(importe) }

    /// **Un movimiento de cero no es un movimiento, y uno negativo miente dos
    /// veces.** Antes esto era `!importe.isEmpty`, así que "..", "mil" o un
    /// importe pegado con símbolo encendían Guardar y entraba una fila de
    /// $0.00 —con su folio gastado, contando para el corte y para la constancia
    /// anual del aportante—. El signo lo lleva el tipo (ingreso o gasto): un
    /// importe negativo lo invertiría por segunda vez.
    ///
    /// Es la misma condición que `EditarRecurrenteView` ya usaba —
    /// `(Money.desdeTexto(importe) ?? 0) <= 0`—, que era la única pantalla de
    /// dinero que lo hacía bien.
    private var guardadoHabilitado: Bool { faltan.isEmpty }

    /// **C13: el día es de un mes cerrado.** Se dice al elegirlo y Guardar se
    /// apaga; aquí sí, porque el porqué está a la vista, debajo de la fecha.
    @State private var candado = CandadoDeMeses.compartido
    private var fechaCerrada: Bool { candado.bloqueado(fecha) }

    @ViewBuilder
    private var avisoFecha: some View {
        if fechaCerrada {
            Section {
                if desdeBanco == nil {
                    AvisoFechaCerrada(fecha: $fecha, que: tipo == .gasto ? L.t("Un gasto", "An expense") : L.t("Un ingreso", "Income"))
                } else {
                    let dia = FechasCierre.largo(FechasCierre.clave(fecha))
                    AvisoMesCerrado(periodo: CandadoDeMeses.periodo(fecha),
                                    texto: L.t("Esta línea del banco es del \(dia).", "This bank line is from \(dia)."),
                                    boton: tipo == .gasto
                                        ? L.t("Crear el gasto el \(candado.diaAbiertoLegible)", "Create the expense on \(candado.diaAbiertoLegible)")
                                        : L.t("Crear el ingreso el \(candado.diaAbiertoLegible)", "Create the income on \(candado.diaAbiertoLegible)")) {
                        if let d = candado.primerDiaAbierto { fecha = d }
                        if guardadoHabilitado { guardar() } else { avisarDeLoQueFalta() }
                    }
                }
            }
            .filaSuelta()
        }
    }

    /// **Lo que falta, con el nombre que se ve en la pantalla.**
    ///
    /// Antes esto era una sola condición de tres partes y el botón solo se
    /// apagaba: había que adivinar cuál de las tres. Lo dijo Iván usando la
    /// app. Ahora la misma regla nombra lo que falta, en el orden en que
    /// aparece en el formulario.
    private var faltan: [String] {
        var f: [String] = []
        if (montoTecleado ?? 0) <= 0 { f.append(L.t("el importe", "the amount")) }
        // **El aviso sigue al rótulo del selector, que cambia con el tipo.**
        // En un ingreso el selector se llama "Tipo de ingreso" y no "Categoría"
        // —lo decide `pickerCategoriaBase`—, así que decir "falta la categoría"
        // manda a buscar un campo que no se llama así.
        //
        // **Pero eso casi no se ve, y conviene saberlo.** Un ingreso NUEVO
        // nace con categoría puesta (la primera del catálogo), así que aquí
        // solo entra editando un movimiento que llegó sin ella. El caso que sí
        // se ve a diario es el GASTO, que nace vacío, y ahí el selector se
        // llama "Categoría" —que es lo que decía antes—. O sea: esto no
        // arreglaba la pantalla de todos los días, solo cierra el hueco de la
        // otra. Se comprobó corriendo, no leyendo.
        if categoria.isEmpty {
            f.append(tipo == .ingreso ? L.t("el tipo de ingreso", "the income type")
                                      : L.t("la categoría", "the category"))
        }
        if tipo == .gasto && pagadoA.isEmpty { f.append(L.t("a quién se pagó", "who it was paid to")) }
        return f
    }

    /// Enciende el aviso y lleva el foco al primer campo que falta. Se llama al
    /// PULSAR, no al abrir: un formulario que empieza gritando en rojo regaña
    /// antes de que nadie haya hecho nada.
    private func avisarDeLoQueFalta() {
        withAnimation(.snappy) { mostrarFaltan = true }
        if (montoTecleado ?? 0) <= 0 { importeEnfocado = true }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if let desdeBanco { referenciaBanco(desdeBanco).padding(.top, 8) }
                importeView.padding(.top, 8).padding(.bottom, 12)

                // **Al `Form` de esta hoja le faltan 25 pt de hueco de teclado, y se
                // le dan a mano, FIJOS.** Medido en el iPhone con
                // `TecladoYHojas/testLosCamposDeAbajoSubenAlTocarlos`: con el
                // teclado en y=711, el sistema deja la ventana visible del `Form`
                // en 736 —aporta 220 pt de los 245 del teclado— y al enfocar
                // las notas las coloca con su borde inferior justo en ese 736:
                // 25 pt tapados. El sistema SÍ recoloca la fila cuando crece;
                // lo que tiene mal es el borde. Un `safeAreaInset` se SUMA al
                // suyo: con 300 pt fijos las notas acabaron en 437. El nombre
                // del visitante nunca falló (232..254) porque tiene medio
                // formulario por debajo.
                //
                // **Constante y no calculado, y no por pereza.** Se probaron
                // tres versiones que leían el teclado —`keyboardWillChangeFrame`
                // con `UIScreen.main.bounds`, `willShow`/`willHide` con un
                // complemento fijo, y un `ScrollViewReader` con `scrollTo` al
                // crecer— y las cuatro corridas dieron 693..737 idénticas: el
                // hueco nunca llegó a aplicarse, o porque el teclado sube al
                // abrir la hoja antes de que la vista se suscriba, o porque el
                // `List` no vuelve a leer un inset que cambia tras aparecer.
                // Solo el valor fijo movió la fila. Con el teclado escondido
                // son 60 pt de aire al final del formulario, que no se ven sin
                // desplazar hasta el fondo.
                Form {
                    // Desde el banco la fecha ya viene mal: el aviso, lo primero.
                    if desdeBanco != nil { avisoFecha }
                    seccionDetalle
                    if desdeBanco == nil { avisoFecha }
                    if tipo == .ingreso { seccionAportante }
                    if tipo == .gasto   { seccionBeneficiario }
                    seccionMas
                    if !editando && desdeBanco == nil { seccionGuardarOtro }
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    Color.clear.frame(height: 60)
                }
            }
            // **El segmentado ocupa el lugar del título.** Decía lo mismo que
            // el título —"Nuevo ingreso" con "Ingreso" marcado debajo— y para
            // repetirlo se comía una fila entera encima del importe, que es lo
            // primero que se teclea. Al editar no aparece: el tipo de un
            // movimiento ya guardado no se cambia, y un segmentado desactivado
            // ocupa sitio para no dejar hacer nada.
            // **El aviso va en la barra fija, no en el pie de la última
            // sección.** Ahí era el único de los catorce formularios que no
            // usaba `avisoDeFaltantes`, con el motivo escrito de que el pie
            // queda "pegado a los botones y bajo el formulario entero, que es
            // donde se mira cuando algo no pasa". El motivo era falso: el botón
            // que se toca está en la BARRA DE ARRIBA, así que el aviso salía al
            // final de un formulario largo, fuera de pantalla. Tocabas Guardar
            // y no pasaba nada visible, que es la queja de la que salió todo
            // esto. Lo cazó la prueba en el iPhone, no la lectura del código.
            .avisoDeFaltantes(faltan, visible: mostrarFaltan)
            .navigationTitle(editando || desdeBanco != nil ? tituloPantalla : "")
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: tipo) { _, nuevo in
                categoria = nuevo == .ingreso ? (Catalogos.clavesDeCategoria(nuevo).first ?? "") : ""
            }
            .onChange(of: categoria) { _, nueva in
                if !fondoTocado { fondo = fondos.fondoPorOmision(categoria: nueva) }
            }
            .onChange(of: aportante) { _, _ in
                if sinAportante { darConstanciaAnual = false }
            }
            .toolbar {
                // Desde el banco el tipo lo decide el signo de la línea.
                if !editando && desdeBanco == nil {
                    ToolbarItem(placement: .title) {
                        Picker(L.t("Tipo", "Type"), selection: $tipo) {
                            Text(L.t("Ingreso", "Income")).tag(TipoMovimiento.ingreso)
                            Text(L.t("Gasto", "Expense")).tag(TipoMovimiento.gasto)
                        }
                        .pickerStyle(.segmented)
                        .frame(maxWidth: 200)
                    }
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button(L.t("Cancelar", "Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    // **Sin `.disabled`.** Responde siempre: si falta algo lo
                    // dice y lleva al campo. Es la decisión que ya tomó la
                    // configuración inicial —"no se maquilla el botón apagado,
                    // se quita el motivo de apagarlo"— y que no se había
                    // llevado a los otros diecinueve formularios.
                    Button(L.t("Guardar", "Save")) {
                        if guardadoHabilitado { guardar() } else { avisarDeLoQueFalta() }
                    }
                    .fontWeight(.semibold)
                    .tint(Paleta.brand)
                    .disabled(fechaCerrada)
                }
            }
            .elegirComprobante(isPresented: $mostrarImportador) { resultado in
                switch resultado {
                case .success(let url):
                    Task { await adjuntar(url) }
                case .failure(let error):
                    errorComprobante = error.localizedDescription
                }
            }
        }
        .hojaFormulario()
        .presentationDragIndicator(.visible)
        // Desde el banco el importe ya viene puesto: el teclado taparía la
        // mitad de la hoja para no escribir nada.
        .onAppear { if !editando && desdeBanco == nil { importeEnfocado = true } }
        .task { await fondos.cargarSaldos() }
        .task {
            // Si falla, el selector se queda con "Sin asignar" y la opción de
            // escribir el nombre a mano, que sigue sirviendo sin red.
            catalogo = (try? await catalogoAportantes().activos()) ?? []
        }
    }

    // MARK: - Secciones

    @ViewBuilder
    private var seccionDetalle: some View {
        Section(header: Text(L.t("DETALLE", "DETAILS"))) {
            pickerCategoria
            if fondos.hayFondos {
                FilaFondoIOS(fondo: $fondo, tocado: $fondoTocado, tipo: tipo,
                             monto: montoTecleado ?? 0, original: existente)
            }
            TextField(L.t("Subcategoría · opcional", "Subcategory · optional"), text: $subcategoria)
                    // Rótulo largo: como etiqueta a la izquierda se
                    // recortaba ("Place of issue · opti…"), así que se
                    // queda de marcador y el nombre va para VoiceOver.
                    .accessibilityLabel(L.t("Subcategoría · opcional", "Subcategory · optional"))
                .autocorrectionDisabled()
            // Para gastos el concepto es requerido y va justo tras la categoría
            if tipo == .gasto {
                TextField(L.t("Concepto", "Description"), text: $concepto)
                    .accessibilityLabel(L.t("Concepto", "Description"))
                    .autocorrectionDisabled()
            }
            DatePicker(selection: $fecha, displayedComponents: .date) {
                HStack(spacing: 6) {
                    Text(L.t("Fecha", "Date")).foregroundStyle(fechaCerrada ? Paleta.aviso : .primary)
                    if desdeBanco != nil { insigniaBanco }
                }
            }
            .onChange(of: fecha) { soltarTeclado = fechaCerrada }
            Picker(L.t("Método de pago", "Payment method"), selection: $metodo) {
                ForEach(metodos, id: \.self) { Text($0).tag($0) }
            }
            .pickerStyle(.menu)
            // Para ingresos el concepto es opcional y va al final de la sección
            if tipo == .ingreso {
                TextField(L.t("Concepto · opcional", "Description · optional"), text: $concepto)
                    .accessibilityLabel(L.t("Concepto · opcional", "Description · optional"))
                    .autocorrectionDisabled()
            }
        }
    }

    @ViewBuilder
    private var seccionAportante: some View {
        // El pie sobre visitantes describe la fila Aportante, no el toggle, así
        // que va pegado a ella: por eso son dos secciones y no una.
        Section {
            Picker(L.t("Aportante", "Contributor"), selection: $aportante) {
                Text(Self.sinAsignar).tag(SeleccionAportante.sinAsignar)
                ForEach(opcionesAportante) { a in
                    Text(a.nombre).tag(SeleccionAportante.miembro(a.id))
                }
                Text(Self.etiquetaVisitante).tag(SeleccionAportante.visitante)
            }
            .pickerStyle(.menu)
            if case .visitante = aportante {
                TextField(L.t("Nombre", "Name"), text: $nombreVisitante)
                    .accessibilityLabel(L.t("Nombre", "Name"))
                    .autocorrectionDisabled()
            }
        } header: {
            Text(L.t("APORTANTE", "CONTRIBUTOR"))
        } footer: {
            Text(L.t("Si es un visitante, escribe su nombre: se guarda sin ficha en el padrón.",
                     "For a visitor, enter their name: saved without a profile in the directory."))
        }
        Section {
            Toggle(L.t("Dar constancia anual", "Annual receipt"), isOn: $darConstanciaAnual)
                .disabled(sinAportante)
        } footer: {
            if sinAportante {
                Text(L.t("Elige un aportante para poder emitir la constancia.",
                         "Pick a contributor to issue the receipt."))
            }
        }
    }

    /// No hay aportante al que emitir constancia. Un visitante con nombre sí
    /// cuenta: la constancia se emite a quien dio el dinero, tenga ficha o no.
    private var sinAportante: Bool { nombreAportante == nil }

    /// El catálogo de gastos pasa de una decena, así que ahí el Picker empuja
    /// una pantalla con lista y palomitas —el mismo patrón que la hoja de
    /// Filtros— en vez de un menú de diecinueve renglones; los ingresos son
    /// seis y caben en el menú. La regla la decide el catálogo, así que la
    /// hoja de edición hace exactamente lo mismo.
    @ViewBuilder
    private var pickerCategoria: some View {
        // Dos ramas y no un ternario en `.pickerStyle`: los estilos son tipos
        // distintos y un ternario entre ellos no compila.
        if categorias.count > 10 {
            pickerCategoriaBase.pickerStyle(.navigationLink)
        } else {
            pickerCategoriaBase.pickerStyle(.menu)
        }
    }

    private var pickerCategoriaBase: some View {
        Picker(tipo == .ingreso ? L.t("Tipo de ingreso", "Income type")
                                : L.t("Categoría", "Category"),
               selection: $categoria) {
            // La opción vacía solo existe mientras no se ha elegido: una vez
            // hay categoría, dejar "Elegir categoría" en la lista invitaría a
            // volver a un estado que no se puede guardar.
            if categoria.isEmpty {
                Text(L.t("Elegir categoría", "Choose category"))
                    .foregroundStyle(.secondary)
                    .tag("")
            }
            // La clave es el valor; la etiqueta, lo que se lee.
            ForEach(categorias, id: \.self) {
                Text(Catalogos.etiquetaDeCategoria($0)).tag($0)
            }
        }
    }

    @ViewBuilder
    private var seccionBeneficiario: some View {
        Section(header: Text(L.t("BENEFICIARIO", "PAYEE"))) {
            HStack {
                TextField(L.t("Pagado a", "Paid to"), text: $pagadoA)
                        .accessibilityLabel(L.t("Pagado a", "Paid to"))
                    .autocorrectionDisabled()
                if desdeBanco != nil { insigniaBanco }
            }
            TextField(L.t("ID fiscal · opcional", "Tax ID · optional"), text: $rfc)
                    .accessibilityLabel(L.t("ID fiscal · opcional", "Tax ID · optional"))
                .autocorrectionDisabled()
                .textInputAutocapitalization(.characters)
        }
    }

    @ViewBuilder
    private var seccionMas: some View {
        Section {
            Toggle(L.t("Se repite cada mes", "Repeats monthly"), isOn: $repiteMensual)
            Button { mostrarImportador = true } label: {
                Label(etiquetaComprobante,
                      systemImage: comprobante == nil ? "paperclip" : "doc.fill")
            }
            .disabled(subiendoComprobante)
            if let errorComprobante {
                Text(errorComprobante)
                    .font(.caption)
                    .foregroundStyle(Paleta.negativo)
            }
            DatePicker(L.t("Hora", "Time"), selection: $fecha, displayedComponents: .hourAndMinute)
            TextField(L.t("Notas · opcional", "Notes · optional"), text: $notas, axis: .vertical)
                .lineLimit(2...4)
                .autocorrectionDisabled()
                // Rótulo para VoiceOver: el marcador se va en cuanto hay texto.
                .accessibilityLabel(L.t("Notas · opcional", "Notes · optional"))
            if tipo == .gasto {
                Toggle(L.t("Marcar como pendiente", "Flag for review"), isOn: $marcadoPendiente)
            }
            Toggle(L.t("Incluir en el corte del domingo", "Include in Sunday deposit"),
                   isOn: $incluidoEnCorte)
        } header: {
            Text(L.t("MÁS", "MORE"))
        } footer: {
            Text(L.t("Todos los campos de esta sección son opcionales.",
                     "All fields in this section are optional."))
        }
    }

    @ViewBuilder
    private var seccionGuardarOtro: some View {
        Section {
            Button {
                if guardadoHabilitado { guardarYAgregar() } else { avisarDeLoQueFalta() }
            } label: {
                Text(L.t("Guardar y agregar otro", "Save and add another"))
                    .frame(maxWidth: .infinity)
                    .foregroundStyle(fechaCerrada ? .secondary : Paleta.brand)
            }
            .disabled(fechaCerrada)
        }
    }

    // MARK: - Campo de monto

    private var importeView: some View {
        VStack(spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                // El símbolo de la moneda de la iglesia, no un "$" fijo: con
                // la iglesia en euros la lista decía "+€2,500.00" y esta misma
                // pantalla, dos renglones por encima del código "EUR", seguía
                // diciendo "$".
                Text(Money.moneda.simbolo)
                    .font(.system(size: 28, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
                // El marcador con el separador del aparato, no con un punto
                // fijo: en región española decía "0.00" y proponía un punto que
                // el `.decimalPad` de esa región no ofrece.
                TextField(Self.aTexto(0), text: $importe)
                    .keyboardType(.decimalPad)
                    .focused($importeEnfocado)
                    // Por el teclado y no por el foco: con el calendario abierto el
                    // importe sigue enfocado y `importeEnfocado` no cambia.
                    .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
                        guard soltarTeclado && importeEnfocado else { return }
                        soltarTeclado = false
                        DispatchQueue.main.async { importeEnfocado = false }
                    }
                    // Tocar el importe sí lo enfoca, aunque el mes esté cerrado.
                    .simultaneousGesture(TapGesture().onEnded { soltarTeclado = false; importeEnfocado = true })
                    .multilineTextAlignment(.center)
                    .font(.system(size: 44, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .fixedSize()
            }
            HStack(spacing: 6) {
                Text(Money.codigo)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if desdeBanco != nil { insigniaBanco }
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Desde el banco (G)

    /// «Desde el banco · 19 sept · ••1234 / THE HOME DEPOT #6512 / −$105.00»,
    /// fija arriba: es con lo que se compara lo que se teclea debajo.
    private func referenciaBanco(_ b: DesdeBanco) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L.t("Desde el banco · \(b.referencia)", "From the bank · \(b.referencia)"))
                .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline) {
                Text(b.nombre).font(.system(.subheadline, design: .monospaced)).lineLimit(1)
                Spacer(minLength: 8)
                Text((b.monto < 0 ? "−" : "+") + Money.fmt(abs(b.monto)))
                    .font(.subheadline.weight(.semibold)).monospacedDigit()
            }
            Text(L.t("Al guardar queda emparejado con la línea y pasa por Por revisar. Si cambias el monto o la fecha, la pareja enseña la diferencia.",
                     "Saving matches it with the line and sends it to To review. If you change the amount or date, the match shows the difference."))
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .padding(.horizontal, 16)
    }

    /// La etiqueta de lo que viene de la línea del banco.
    private var insigniaBanco: some View {
        Text(L.t("BANCO", "BANK"))
            .font(.caption2.weight(.bold))
            .foregroundStyle(Paleta.brand)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(Paleta.brandFill, in: Capsule())
            .accessibilityLabel(L.t("del banco", "from the bank"))
    }

    // MARK: - Helpers

    private var tituloPantalla: String {
        if editando { return L.t("Editar movimiento", "Edit entry") }
        return tipo == .ingreso ? L.t("Nuevo ingreso", "New income") : L.t("Nuevo gasto", "New expense")
    }

    /// Los dos campos del aportante son excluyentes: o ficha del padrón, o
    /// nombre suelto. Para un gasto no aplica ninguno.
    private var memberUidElegido: String? {
        guard tipo == .ingreso, case .miembro(let uid) = aportante else { return nil }
        return uid
    }

    private var aportanteNombreElegido: String? {
        guard tipo == .ingreso, case .visitante = aportante else { return nil }
        return nombreAportante
    }

    private var subcategoriaLimpia: String? {
        let limpio = subcategoria.trimmingCharacters(in: .whitespaces)
        return limpio.isEmpty ? nil : limpio
    }

    private func armarMovimiento() -> Movimiento {
        // POSIX: `hora` se guarda y se ordena, no se elige por preferencia.
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm"
        let persona: String?
        if tipo == .ingreso {
            persona = nombreAportante
        } else {
            persona = pagadoA.isEmpty ? nil : pagadoA
        }
        return Movimiento(
            id: existente?.id ?? "",
            tipo: tipo,
            categoria: categoria,
            persona: persona,
            folio: folioActual,
            metodo: metodo,
            // El `?? 0` no puede darse: `guardadoHabilitado` exige que
            // `centavos` devuelva algo mayor que cero para encender Guardar.
            monto: montoTecleado ?? 0,
            hora: f.string(from: fecha),
            fecha: fecha,
            // Quien lo captura, de la sesión. Iba escrito a mano, así que
            // TODO movimiento nuevo quedaba firmado por la misma persona
            // aunque lo hubiera capturado otra — y eso es justo lo que un
            // rastro de auditoría existe para no permitir.
            registradoPor: autor,
            miembro: tipo == .ingreso ? nombreAportante : nil,
            categoriaCompleta: subcategoriaLimpia.map { "\(categoria) · \($0)" } ?? categoria,
            nota: concepto.isEmpty ? nil : concepto,
            sinDepositar: existente?.sinDepositar ?? (tipo == .ingreso),
            comprobante: comprobante,
            auditoria: existente?.auditoria ?? [
                AuditEntry(id: "1", titulo: L.t("Creado · \(autor)", "Created · \(autor)"),
                           // El aparato iba escrito como "iPad" pasara lo que
                           // pasara: en un iPhone el rastro de auditoría decía
                           // que el movimiento se capturó en otro dispositivo.
                           detalle: L.t("Ahora · \(Dispositivo.nombre)",
                                        "Just now · \(Dispositivo.nombre)"))
            ],
            pagadoA: tipo == .gasto ? (pagadoA.isEmpty ? nil : pagadoA) : nil,
            rfc: rfc.isEmpty ? nil : rfc,
            notasAuditoria: notas.isEmpty ? nil : notas,
            // **Sin mirar el tipo.** Decía `tipo == .gasto &&`, porque el
            // interruptor solo sale en los gastos; pero un INGRESO creado desde
            // una línea del banco nace marcado —la hoja dice que «pasa por Por
            // revisar»— y se guardaba aprobado. Y editar un ingreso pendiente
            // lo aprobaba sin que nadie lo decidiera (QA del 12-oct).
            estadoRevision: marcadoPendiente ? .pendiente : .aprobado,
            incluidoEnCorte: incluidoEnCorte,
            darConstanciaAnual: tipo == .ingreso && darConstanciaAnual,
            repiteMensual: repiteMensual,
            // Sin él, editar una renta que registró su serie la dejaba suelta y
            // creaba otra serie igual: la renta del mes siguiente salía dos veces.
            recurrenteId: existente?.recurrenteId,
            // Se conservan los del movimiento original: la pantalla no los
            // edita, y perderlos aquí los borraría también en el servidor.
            // El `member_uid` solo se mantiene si el aportante sigue siendo el
            // mismo — todavía no se resuelve nombre → uid, y dejar el vínculo
            // viejo apuntando a otra persona sería peor que no tenerlo.
            memberUid: memberUidElegido,
            subcategoria: subcategoriaLimpia,
            aportanteNombre: aportanteNombreElegido,
            // El fondo sí se edita: va lo que diga la fila. Si la fila no sale
            // (la iglesia no separa fondos), se conserva el que tuviera.
            importacion: existente?.importacion,
            fondo: fondos.hayFondos ? fondo : existente?.fondo
        )
    }

    private var etiquetaComprobante: String {
        if subiendoComprobante { return L.t("Subiendo…", "Uploading…") }
        if let nombreComprobante { return nombreComprobante }
        if comprobante != nil { return L.t("Comprobante adjunto", "Receipt attached") }
        return L.t("Adjuntar comprobante", "Attach receipt")
    }

    /// Sube el archivo antes de guardar el movimiento. Si la subida falla se
    /// dice y no se deja ninguna ruta: es preferible un movimiento sin
    /// comprobante que uno que dice tenerlo y apunta a un archivo inexistente
    /// —que es justo lo que pasaba antes con el nombre suelto.
    @MainActor
    private func adjuntar(_ url: URL) async {
        // En solo lectura el movimiento no se va a guardar: no se sube un
        // comprobante que se quedaría huérfano en el almacén.
        if SoloLectura.activo { SoloLectura.avisar(); return }
        subiendoComprobante = true
        errorComprobante = nil
        do {
            comprobante = try await almacenComprobantes().subir(url)
            nombreComprobante = url.lastPathComponent
        } catch {
            comprobante = nil
            nombreComprobante = nil
            errorComprobante = L.t("No se pudo subir el comprobante: \(error.localizedDescription)",
                                   "Couldn't upload the receipt: \(error.localizedDescription)")
        }
        subiendoComprobante = false
    }

    private func guardar() {
        guard !guardado else { return }
        guardado = true
        onGuardar(armarMovimiento())
        dismiss()
    }

    private func guardarYAgregar() {
        onGuardar(armarMovimiento())
        // Reinicia el formulario sin cerrar la hoja
        importe = ""
        categoria = tipo == .ingreso ? (Catalogos.clavesDeCategoria(tipo).first ?? "") : ""
        fondoTocado = false
        fondo = fondos.fondoPorOmision(categoria: categoria)
        subcategoria = ""
        fecha = Date()
        metodo = "Efectivo"
        concepto = ""
        aportante = .sinAsignar
        nombreVisitante = ""
        darConstanciaAnual = false
        pagadoA = ""
        rfc = ""
        repiteMensual = false
        notas = ""
        marcadoPendiente = false
        incluidoEnCorte = true
        comprobante = nil
        nombreComprobante = nil
        errorComprobante = nil
        // Obtiene el siguiente folio del repositorio para evitar duplicados; si no
        // hay callback (modo standalone), incrementa localmente como fallback.
        if let onNuevoFolio {
            Task { folioActual = await onNuevoFolio() }
        } else if let n = Int(folioActual) {
            folioActual = String(n + 1)
        }
    }

    /// Un importe guardado, escrito en el campo para poder corregirlo.
    ///
    /// **Con el separador decimal del aparato, no con el punto siempre.** Antes
    /// era `String(format: "%.2f")`, o sea un punto pasara lo que pasara: en un
    /// iPhone con región española el campo se abría con "1960.00" y el
    /// `.decimalPad` de esa región **no tiene tecla de punto**, así que quien
    /// corrigiera un dígito no podía volver a escribirlo.
    static func aTexto(_ c: Centavos) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.usesGroupingSeparator = false     // el campo se teclea, no se lee
        f.minimumFractionDigits = 2
        f.maximumFractionDigits = 2
        return f.string(from: NSNumber(value: Double(c) / 100)) ?? String(format: "%.2f", Double(c) / 100)
    }

    /// **El importe tecleado, o `nil` si no es un importe.**
    ///
    /// Es `Money.desdeTexto`, el mismo parseador que usan el importador de
    /// aportes, los recurrentes y la segunda firma. Aquí había otro escrito a
    /// mano que borraba las comas y hacía `Double(...) ?? 0`, y eso costaba dos
    /// cosas a la vez:
    ///
    /// - **Un factor de cien.** Con la región del aparato en español el
    ///   `.decimalPad` ofrece `1|2|3|4|5|6|7|8|9|,|0|Delete` —volcado del
    ///   teclado con la app corriendo—: no es que la coma sea una opción, es
    ///   que no hay punto. Así que "12,50" es lo que se teclea para doce
    ///   cincuenta, y borrando la coma quedaba $1,250.00.
    /// - **Un cero.** Lo que no entendía valía 0, y el movimiento se guardaba
    ///   igual porque el botón solo miraba que el campo no estuviera vacío.
    ///
    /// Devuelve opcional a propósito: el que llama tiene que decidir qué hace
    /// con lo que no es un número, y la respuesta buena —no dejar guardar— no
    /// se puede dar desde aquí. Ver `guardadoHabilitado`.
    static func centavos(_ s: String) -> Centavos? {
        Money.desdeTexto(s)
    }
}
