import SwiftUI

/// **La ventana de captura rápida (⌥⌘N). Ahora guarda de verdad.**
///
/// Es una ventana aparte y no una hoja encima de la principal: la idea es
/// poder dejarla abierta mientras se mira la lista de atrás, que es como se
/// captura un domingo entero de ofrendas.
///
/// La frase del handoff —"Tab moves through every field. Nothing here needs
/// the mouse"— es un requisito, no un adorno: quien captura ochenta sobres no
/// suelta el teclado. Por eso el importe tiene el foco al abrir y ⌘S guarda.
struct CapturaRapida: View {
    static let idVentana = "captura-rapida"

    let estado: EstadoVentana
    let sesion: SesionSupabase?

    @Environment(\.dismiss) private var cerrar
    @State private var ingresos = MovimientosViewModel(tipo: .ingreso)
    @State private var gastos = MovimientosViewModel(tipo: .gasto)
    @State private var categorias = CategoriasViewModel.compartido
    @State private var aportantes = MiembrosViewModel()

    @State private var tipo: Tipo = .ingreso
    @State private var importe = ""
    @State private var categoria = ""
    /// De qué fondo es; nil = el General. Viene de la categoría hasta que se
    /// elige a mano (F3 nota 1).
    @State private var fondo: String?
    @State private var fondoTocado = false
    @State private var fondos = FondosViewModel.compartido
    @State private var metodo = Catalogos.metodos.first ?? ""
    @State private var quien = ""
    @State private var nota = ""
    @State private var fecha = Date()
    @State private var folio = ""
    @State private var guardando = false
    @State private var fallo: String?
    @State private var guardadas = 0
    @FocusState private var foco: Casilla?

    private enum Casilla { case importe, quien, nota }

    enum Tipo: String, CaseIterable, Identifiable {
        case ingreso, gasto
        var id: String { rawValue }
        var titulo: String {
            switch self {
            case .ingreso: return L.t("Ingreso", "Income")
            case .gasto:   return L.t("Gasto", "Expense")
            }
        }
        var movimiento: TipoMovimiento { self == .ingreso ? .ingreso : .gasto }
        /// El verde de la marca para lo que entra, el rojo para lo que sale.
        var tinta: Color { self == .ingreso ? Paleta.brand : Paleta.negativo }
        var rotuloParte: String {
            switch self {
            case .ingreso: return L.t("Aportante", "Contributor")
            case .gasto:   return L.t("Beneficiario", "Payee")
            }
        }
    }

    private var vm: MovimientosViewModel { tipo == .ingreso ? ingresos : gastos }

    /// Los centavos tecleados, o `nil` si lo escrito no es dinero.
    private var centavos: Centavos? {
        guard let c = Money.desdeTexto(importe), c > 0 else { return nil }
        return c
    }

    /// **Lo que hace falta para poder guardar.**
    ///
    /// Un importe que sea dinero y mayor que cero, una categoría, y —solo en
    /// los gastos— a quién se le pagó: el modelo lo marca como obligatorio
    /// («beneficiario del gasto, required para gastos») y un gasto sin
    /// beneficiario no se puede justificar después.
    private var puedeGuardar: Bool {
        centavos != nil
            && !categoria.isEmpty
            && (tipo == .ingreso || !quien.trimmingCharacters(in: .whitespaces).isEmpty)
            && !guardando
            && !CandadoDeMeses.compartido.bloqueado(fecha)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Picker("", selection: $tipo) {
                ForEach(Tipo.allCases) { Text($0.titulo).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: Letra.pt(210))
            .onChange(of: tipo) { alCambiarDeTipo() }
            .onChange(of: categoria) { _, nueva in
                if !fondoTocado { fondo = fondos.fondoPorOmision(categoria: nueva) }
            }

            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 12) {
                GridRow {
                    campo(L.t("Importe", "Amount")) {
                        TextField("", text: $importe, prompt: Text("0.00"))
                            .textFieldStyle(.roundedBorder)
                            .font(.sistema(size: 20, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(centavos == nil ? .primary : tipo.tinta)
                            .focused($foco, equals: .importe)
                            .sinAutorrelleno()
                    }
                    campo(L.t("Folio (automático)", "Folio (auto)")) {
                        Text(folio.isEmpty ? L.t("Se asigna al guardar", "Assigned on save")
                                           : folio)
                            .font(.sistema(size: folio.isEmpty ? 13 : 20,
                                          weight: folio.isEmpty ? .regular : .bold))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                GridRow {
                    campo(L.t("Categoría", "Category")) {
                        Picker("", selection: $categoria) {
                            ForEach(nombresDeCategoria, id: \.self) { Text($0).tag($0) }
                        }
                        .labelsHidden()
                    }
                    campo(tipo.rotuloParte) {
                        // En ingresos se ofrece el padrón, pero se puede
                        // escribir: una ofrenda suelta no viene de un aportante
                        // fichado, y obligar a elegir uno metería un nombre
                        // falso en el libro.
                        TextField("", text: $quien,
                                  prompt: Text(tipo == .ingreso
                                               ? L.t("Nombre, o vacío si es anónimo",
                                                     "Name, or leave empty if anonymous")
                                               : L.t("A quién se le pagó", "Who was paid")))
                            .textFieldStyle(.roundedBorder)
                            .focused($foco, equals: .quien)
                            .sinAutorrelleno()
                    }
                }
                if fondos.hayFondos {
                    GridRow {
                        campo(L.t("Fondo", "Fund")) {
                            VStack(alignment: .leading, spacing: 4) {
                                SelectorFondoMac(fondo: $fondo, tocado: $fondoTocado)
                                if let aviso = fondos.avisoRestringido(fondo: fondo, tipo: tipo.movimiento,
                                                                       monto: centavos ?? 0) {
                                    Label(aviso, systemImage: "exclamationmark.triangle.fill")
                                        .font(.sistema(size: 11.5))
                                        .foregroundStyle(Paleta.aviso)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                        Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                    }
                }
                GridRow {
                    campo(L.t("Método", "Method")) {
                        Picker("", selection: $metodo) {
                            ForEach(Catalogos.metodos, id: \.self) { Text($0).tag($0) }
                        }
                        .labelsHidden()
                    }
                    campo(L.t("Fecha", "Date")) {
                        // Con `L.locale`: a secas toma el formato del sistema y,
                        // con el Mac en inglés y Tamio en español, salía «11/ 1/2026».
                        DatePicker("", selection: $fecha, displayedComponents: .date)
                            .labelsHidden()
                            .environment(\.locale, L.locale)
                            .overlay(RoundedRectangle(cornerRadius: 6)
                                .stroke(CandadoDeMeses.compartido.bloqueado(fecha) ? Paleta.aviso : .clear, lineWidth: 1.5))
                    }
                }
            }
            // C13: al elegir la fecha, no al guardar.
            AvisoFechaCerradaMac(fecha: $fecha, que: tipo == .gasto ? L.t("Un gasto", "An expense") : L.t("Un ingreso", "Income"))
                .environment(sesion)

            campo(L.t("Nota", "Note")) {
                TextField("", text: $nota,
                          prompt: Text(L.t("Opcional — sale en el recibo",
                                           "Optional — shows on the receipt")),
                          axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(2...4)
                    .focused($foco, equals: .nota)
                    .sinAutorrelleno()
            }

            if !importe.isEmpty && centavos == nil {
                aviso(L.t("Ese importe no se entiende. Escribe solo la cifra, como 1250.50.",
                          "That amount isn't valid. Type just the figure, like 1250.50."),
                      tinta: Paleta.negativo)
            }
            if let fallo {
                aviso(fallo, tinta: Paleta.negativo)
            }
            if guardadas > 0 {
                aviso(guardadas == 1
                      ? L.t("1 movimiento guardado en esta ventana.",
                            "1 movement saved in this window.")
                      : L.t("\(guardadas) movimientos guardados en esta ventana.",
                            "\(guardadas) movements saved in this window."),
                      tinta: Paleta.brand)
            }

            HStack(spacing: 9) {
                // **Dice lo que de verdad hace, y no lo que pedía el
                // handoff.** Su frase era "Tab moves through every field.
                // Nothing here needs the mouse", y es falsa en un Mac recién
                // estrenado: con la navegación por teclado del sistema apagada
                // —que es como viene—, el tabulador SE SALTA los `Picker`.
                // Medido tecla a tecla: importe → quien → fecha → nota →
                // importe, con Categoría y Método fuera del ciclo.
                //
                // Se intentaron dos salidas y ninguna sirve, así que no se
                // vuelven a intentar:
                //
                //  1. Escribir `AppleKeyboardUIMode` en el dominio de la app.
                //     El valor QUEDA escrito —`defaults read` lo devuelve— y
                //     AppKit lo ignora: lee el global, y ese no se le toca a
                //     nadie desde aquí.
                //  2. `.focusable()` en los dos `Picker`. Peor: el foco se
                //     quedaba clavado en el importe y el tabulador dejaba de
                //     mover NADA.
                //
                // Queda prometer lo cierto y decir dónde se enciende el resto.
                Text(L.t("El tabulador recorre las casillas de texto. Para que llegue también a los selectores, enciende la navegación por teclado en Ajustes del Sistema › Teclado.",
                         "Tab moves through the text fields. To reach the pickers too, turn on keyboard navigation in System Settings › Keyboard."))
                    .fixedSize(horizontal: false, vertical: true)
                    .font(.sistema(size: 11.5))
                    .foregroundStyle(.tertiary)
                Spacer(minLength: 0)
                Button(L.t("Cancelar", "Cancel")) { cerrar() }
                    .keyboardShortcut(.cancelAction)
                Button(L.t("Guardar y otro", "Save and new")) { guardar(cerrando: false) }
                    .keyboardShortcut("s", modifiers: [.command, .shift])
                    .disabled(!puedeGuardar)
                Button { guardar(cerrando: true) } label: {
                    Text(L.t("Guardar", "Save")).etiquetaSobreRelleno()
                }
                    .keyboardShortcut("s", modifiers: .command)
                    .buttonStyle(.borderedProminent)
                    .tint(tipo.tinta)
                    .disabled(!puedeGuardar)
            }
        }
        .padding(18)
        .frame(width: Letra.pt(596))
        // **Cada vez que la ventana aparece, no solo la primera.**
        //
        // `Window` no destruye la escena al cerrarla, así que el `@State`
        // sobrevive: sin este vaciado, la ventana se reabría con el importe,
        // la persona, la nota y la FECHA del apunte anterior. Cubre también
        // las salidas por "Cancelar" y por el botón rojo, que no pasan por
        // `guardar`.
        .task {
            importe = ""
            quien = ""
            nota = ""
            // La fecha de hoy, no la del día en que se abrió por última vez.
            fecha = Date()
            guardadas = 0
            fallo = nil
            await categorias.cargar()
            await fondos.cargarSaldos()
            await aportantes.cargar()
            alCambiarDeTipo()
            aplicarPlantilla()
            foco = .importe
        }
        // Si la ventana ya estaba abierta el `.task` no vuelve a correr: un
        // segundo "Duplicar" llega por aquí.
        .onChange(of: estado.plantillaCaptura) { aplicarPlantilla() }
    }

    /// Rellena con lo que dejó "Duplicar", y lo consume. No guarda nada.
    private func aplicarPlantilla() {
        guard let p = estado.plantillaCaptura else { return }
        estado.plantillaCaptura = nil
        tipo = p.tipo == .gasto ? .gasto : .ingreso
        importe = String(format: "%d.%02d", p.monto / 100, p.monto % 100)
        metodo = p.metodo
        quien = ""; nota = ""; fecha = Date(); fallo = nil
        // **Por clave, no por texto.** El movimiento guarda `diezmo` y el
        // selector ofrece nombres —"Diezmo", "Tithe"—, así que comparar el
        // texto no casaba nunca. Después de cambiar el tipo, para que su
        // `onChange` no pise la categoría.
        DispatchQueue.main.async {
            let buscada = Catalogos.clave(deEtiqueta: p.categoria)
            let igual = nombresDeCategoria.first { n in
                if let buscada { return Catalogos.clave(deEtiqueta: n) == buscada }
                return Catalogos.normalizar(n) == Catalogos.normalizar(p.categoria)
            }
            if let igual { categoria = igual }
        }
        foco = .importe
    }

    // MARK: - Piezas

    private func campo<C: View>(_ rotulo: String,
                                @ViewBuilder contenido: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(rotulo).font(.sistema(size: 11.5)).foregroundStyle(.secondary)
            contenido()
        }
    }

    private func aviso(_ t: String, tinta: Color) -> some View {
        Label(t, systemImage: tinta == Paleta.brand
              ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
            .font(.sistema(size: 11.5))
            .foregroundStyle(tinta)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var nombresDeCategoria: [String] {
        let filas = categorias.filas(tipo.movimiento).map(\.nombre)
        return filas.isEmpty ? Catalogos.categorias(tipo.movimiento) : filas
    }

    // MARK: - Guardar

    /// **El folio se pide al cambiar de tipo, no al guardar.**
    ///
    /// Así quien captura ve de antemano con qué número va a quedar el apunte,
    /// que es lo que se apunta en el sobre. Es el mismo que asigna el
    /// repositorio al crear.
    private func alCambiarDeTipo() {
        fallo = nil
        if !nombresDeCategoria.contains(categoria) {
            categoria = nombresDeCategoria.first ?? ""
        }
        if tipo == .ingreso { quien = "" }
        Task { folio = await vm.nuevoFolio() }
    }

    private func guardar(cerrando: Bool) {
        guard let monto = centavos, puedeGuardar else { return }
        guardando = true
        fallo = nil

        let autor = sesion?.perfil.firma ?? ""
        let limpio = quien.trimmingCharacters(in: .whitespaces)
        // **POSIX para la hora.** Se guarda y se ordena; no se elige por
        // preferencia del aparato. Es la misma regla que `NuevoMovimientoView`.
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm"

        let m = Movimiento(
            // Vacío: Supabase asigna el UID real en el INSERT.
            id: "",
            tipo: tipo.movimiento,
            // **La clave, no el nombre que se ve.** El selector ofrece nombres
            // («Donation», «Diezmo») y se guardaban tal cual: con la Mac en
            // inglés quedaba `Donation` en vez de `donativo` (7-oct, con el
            // banco real). Las de la iglesia, sin clave, se quedan con su nombre.
            categoria: Catalogos.categoriaGuardable(categoria),
            // **Misma casilla para los dos**, y por eso no hay ternario: en un
            // ingreso `quien` es el aportante y en un gasto el beneficiario,
            // pero `persona` guarda al otro lado de la operación en ambos
            // casos. Lo que sí cambia es `miembro` y `pagadoA`, más abajo.
            persona: limpio.isEmpty ? nil : limpio,
            folio: folio,
            metodo: metodo,
            monto: monto,
            hora: f.string(from: fecha),
            fecha: fecha,
            // De la sesión, nunca escrito a mano: un rastro de auditoría que
            // firma siempre a la misma persona no sirve para lo que existe.
            registradoPor: autor,
            miembro: tipo == .ingreso ? (limpio.isEmpty ? nil : limpio) : nil,
            categoriaCompleta: categoria,
            nota: nota.isEmpty ? nil : nota,
            // Un ingreso nace sin depositar; un gasto no pasa por caja.
            sinDepositar: tipo == .ingreso,
            comprobante: nil,
            auditoria: [
                AuditEntry(id: "1",
                           titulo: L.t("Creado · \(autor)", "Created · \(autor)"),
                           detalle: L.t("Ahora · \(Dispositivo.nombre)",
                                        "Just now · \(Dispositivo.nombre)"))
            ],
            pagadoA: tipo == .gasto ? (limpio.isEmpty ? nil : limpio) : nil,
            // Es la columna que viaja: sin ella el nombre se veía aquí y
            // desaparecía en cuanto el servidor devolvía la fila.
            aportanteNombre: tipo == .ingreso && !limpio.isEmpty ? limpio : nil,
            fondo: fondos.hayFondos ? fondo : nil
        )

        Task {
            await vm.crear(m)
            guardando = false
            if let e = vm.error {
                fallo = e
                vm.descartarError()
                return
            }
            guardadas += 1
            // El siguiente apunte vuelve a tomar el fondo de su categoría.
            fondoTocado = false
            fondo = fondos.fondoPorOmision(categoria: categoria)
            await fondos.cargarSaldos()
            // Que la ventana de atrás relea: la creación escribe en la base y
            // las tablas ya cargadas no se enteran solas.
            estado.recargar()
            // **Y que salga hacia el servidor ya.**
            //
            // Capturando un domingo entero la app no se va al fondo ni una
            // vez, así que la vuelta de "volver al frente" no llega nunca y el
            // apunte se quedaría esperando al próximo arranque. El motor se
            // protege solo de las llamadas encimadas (`estado !=
            // .sincronizando`), así que no hay que contarlas aquí.
            Task { await MotorSincronizacion.compartido.sincronizar() }
            if cerrando {
                // **Se cierra limpia.** `Window` mantiene viva la escena, así
                // que sin esto al reabrirla seguían ahí el importe, la persona
                // y la nota del apunte anterior —y, lo que de verdad pica, su
                // FECHA—: reabrir y pulsar ⌘S repetía el movimiento con la
                // fecha de otro día. Lo que se conserva es lo mismo que
                // conserva "Guardar y otro", que es lo que se repite.
                importe = ""
                quien = ""
                nota = ""
                fecha = Date()
                guardadas = 0
                cerrar()
            } else {
                // **Se conserva el tipo, la categoría, el método y la fecha**,
                // que es lo que se repite al capturar un domingo entero; se
                // limpia lo que cambia en cada sobre.
                importe = ""
                quien = ""
                nota = ""
                folio = await vm.nuevoFolio()
                foco = .importe
            }
        }
    }
}

extension View {
    /// **Sin el Autorrelleno del sistema.** Al abrir la ventana salía, pegada
    /// bajo el Importe, una ventanita vacía de 226×110: el panel de
    /// Autorrelleno de macOS (`NSAutoFillHeuristicController`, una
    /// `SPRoundedWindow` de SafariPlatformSupport con la lista en otro
    /// proceso). Con la casilla sin tipo de contenido AppKit adivina qué se
    /// escribe y abre el panel aunque no tenga nada que ofrecer; también salía
    /// en Aportante y en Nota al darles el foco.
    ///
    /// Un tipo propio le dice que la casilla no es de contactos, claves ni
    /// tarjetas, y el panel ya no se abre. Medido al abrir la ventana: sin él
    /// salía cada vez; con él, ninguna. `.textContentType(nil)` no sirve: nil
    /// es lo que ya tenía.
    func sinAutorrelleno() -> some View {
        textContentType(NSTextContentType(rawValue: "church.tamio.sinAutorrelleno"))
    }
}

// MARK: - Mac 1 · Editar un movimiento

/// **La hoja de editar**, con los mismos campos que la del iPhone
/// (`NuevoMovimientoView`). El folio no cambia y no se enseña; el tipo tampoco
/// se cambia desde aquí.
struct HojaEditarMovimientoMac: View {
    let m: Movimiento
    let vm: MovimientosViewModel
    @State private var importe: String
    @State private var categoria: String
    @State private var subcategoria: String
    @State private var aporta: Aporta
    @State private var otra: String
    @State private var pagadoA: String
    @State private var rfc: String
    @State private var fondo: String?
    @State private var fecha: Date
    @State private var metodo: String
    @State private var concepto: String
    @State private var notas: String
    @State private var constancia: Bool
    @State private var repite: Bool
    @State private var pendiente: Bool
    @State private var enCorte: Bool
    @State private var comprobante: String?
    @State private var subiendo: String?
    @State private var falloArchivo: String?
    @State private var padron: [AportanteBreve] = []
    @State private var fondos = FondosViewModel.compartido
    @State private var candado = CandadoDeMeses.compartido
    @FocusState private var enImporte: Bool
    @Environment(EstadoVentana.self) private var estado
    @Environment(\.dismiss) private var cerrar

    private enum Aporta: Hashable { case nadie, miembro(String), otra }

    init(m: Movimiento, vm: MovimientosViewModel) {
        self.m = m
        self.vm = vm
        _importe = State(initialValue: Money.fmt(m.monto))
        _categoria = State(initialValue: Catalogos.categoriaGuardable(m.categoria))
        _subcategoria = State(initialValue: m.subcategoria ?? "")
        // Lo capturado en el Mac antes de hoy lleva el nombre solo en `miembro`.
        let suelto = [m.aportanteNombre, m.memberUid == nil ? m.miembro : nil].compactMap { $0 }.first { !$0.isEmpty }
        _aporta = State(initialValue: m.memberUid.map(Aporta.miembro) ?? (suelto == nil ? .nadie : .otra))
        _otra = State(initialValue: suelto ?? "")
        _pagadoA = State(initialValue: m.pagadoA ?? "")
        _rfc = State(initialValue: m.rfc ?? "")
        _fondo = State(initialValue: m.fondo)
        _fecha = State(initialValue: m.fecha)
        _metodo = State(initialValue: m.metodo)
        _concepto = State(initialValue: m.nota ?? "")
        _notas = State(initialValue: m.notasAuditoria ?? "")
        _constancia = State(initialValue: m.darConstanciaAnual)
        _repite = State(initialValue: m.repiteMensual)
        _pendiente = State(initialValue: m.estadoRevision == .pendiente)
        _enCorte = State(initialValue: m.incluidoEnCorte)
        _comprobante = State(initialValue: m.comprobante)
    }

    private var esIngreso: Bool { m.tipo == .ingreso }

    var body: some View {
        let cerrada = candado.bloqueado(fecha)
        HojaCierreMac(titulo: L.t("Editar movimiento", "Edit entry"), ancho: 596, boton: L.t("Guardar", "Save"),
                      apagado: cerrada || subiendo != nil, cancelar: true, guardaConS: true, accion: guardar) {
            VStack(spacing: 2) {
                Text(L.t("Importe en \(moneda)", "Amount in \(moneda)")).font(.sistema(size: 12)).foregroundStyle(.secondary)
                TextField("", text: $importe, prompt: Text(Money.fmt(0)))
                    .textFieldStyle(.plain).multilineTextAlignment(.center)
                    .font(.sistema(size: 38, weight: .bold)).monospacedDigit()
                    .focused($enImporte).sinAutorrelleno()
                    .accessibilityLabel(L.t("Importe", "Amount")).accessibilityIdentifier("importeEditar")
            }
            .frame(maxWidth: .infinity)
            // C13: antes que los campos, que es donde se mira al abrir.
            AvisoFechaCerradaMac(fecha: $fecha, que: esIngreso ? L.t("Un ingreso", "Income") : L.t("Un gasto", "An expense"))
            TarjetaCierreMac { campos(cerrada) }
            TarjetaCierreMac { interruptores }
        }
        .task {
            await fondos.cargarSaldos()
            padron = (try? await catalogoAportantes().activos()) ?? []
        }
        .onAppear { enImporte = true }
    }

    @ViewBuilder
    private func campos(_ cerrada: Bool) -> some View {
        FilaCampoMac(L.t("Categoría", "Category")) {
            ElegirMac(L.t("Categoría", "Category"), $categoria, Catalogos.conValorVigente(Catalogos.clavesDeCategoria(m.tipo), categoria).map { ($0, Catalogos.etiquetaDeCategoria($0)) })
        }
        TextoFilaMac(L.t("Subcategoría", "Subcategory"), $subcategoria)
        if esIngreso {
            FilaCampoMac(L.t("Aportante", "Contributor")) {
                ElegirMac(L.t("Aportante", "Contributor"), $aporta, opcionesAporta)
            }
            if aporta == .otra { TextoFilaMac(L.t("Nombre", "Name"), $otra, vacio: L.t("Quién lo dio", "Who gave it")) }
        } else {
            TextoFilaMac(L.t("Pagado a", "Paid to"), $pagadoA, vacio: L.t("A quién se le pagó", "Who was paid"))
            TextoFilaMac(L.t("ID fiscal", "Tax ID"), $rfc)
        }
        if fondos.hayFondos {
            FilaCampoMac(L.t("Fondo", "Fund"), debajo: fondos.avisoRestringido(fondo: fondo, tipo: m.tipo, monto: Money.desdeTexto(importe) ?? 0, original: m)) {
                ElegirFondoMac(fondo: $fondo)
            }
        }
        FilaCampoMac(L.t("Fecha y hora", "Date and time")) {
            Group {
                DatePicker("", selection: $fecha, displayedComponents: .date).accessibilityLabel(L.t("Fecha", "Date"))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(cerrada ? Paleta.aviso : .clear, lineWidth: 1.5))
                DatePicker("", selection: $fecha, displayedComponents: .hourAndMinute).accessibilityLabel(L.t("Hora", "Time"))
            }
            .datePickerStyle(.compact).labelsHidden().environment(\.locale, L.locale)
        }
        FilaCampoMac(L.t("Método", "Method")) {
            ElegirMac(L.t("Método", "Method"), $metodo, Catalogos.conValorVigente(Catalogos.metodos, metodo).map { ($0, Catalogos.etiquetaDeMetodo($0)) })
        }
        TextoFilaMac(L.t("Concepto", "Description"), $concepto, varias: true)
        TextoFilaMac(L.t("Notas", "Notes"), $notas, varias: true)
        FilaCampoMac(L.t("Comprobante", "Receipt"), debajo: falloArchivo, ultimo: true) {
            if let subiendo {
                ProgressView().controlSize(.small)
                Text(L.t("Subiendo \(subiendo)…", "Uploading \(subiendo)…")).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            } else {
                if let comprobante { Text(ComprobantesMac.compartido.nombre(comprobante)).lineLimit(1).truncationMode(.middle) }
                Button { adjuntar() } label: {
                    Label(comprobante == nil ? L.t("Adjuntar comprobante", "Attach receipt") : L.t("Reemplazar", "Replace"), systemImage: "paperclip")
                        .foregroundStyle(Paleta.brand).fontWeight(.medium).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityIdentifier("adjuntarEnHoja")
            }
        }
    }

    @ViewBuilder
    private var interruptores: some View {
        if esIngreso {
            FilaInterruptorMac(L.t("Dar constancia anual", "Annual receipt"), $constancia,
                               debajo: aportante == nil ? L.t("Elige un aportante para poder emitir la constancia.", "Pick a contributor to issue the receipt.") : nil)
                .disabled(aportante == nil)
        }
        FilaInterruptorMac(L.t("Se repite cada mes", "Repeats monthly"), $repite)
        if !esIngreso { FilaInterruptorMac(L.t("Marcar como pendiente", "Flag for review"), $pendiente) }
        FilaInterruptorMac(L.t("Incluir en el corte del domingo", "Include in Sunday deposit"), $enCorte, ultimo: true)
    }

    private var moneda: String {
        switch Money.codigo {
        case "USD": return L.t("dólares", "dollars")
        case "MXN": return L.t("pesos", "pesos")
        case "EUR": return L.t("euros", "euros")
        case let c: return c
        }
    }

    /// El padrón y, al final, «Otra persona…». La ficha de alguien ya dado de
    /// baja se añade: un menú no puede marcar lo que no tiene.
    private var opcionesAporta: [(Aporta, String)] {
        var o: [(Aporta, String)] = [(.nadie, L.t("Sin asignar", "Unassigned"))]
        if case .miembro(let uid) = aporta, !padron.contains(where: { $0.id == uid }) { o.append((aporta, m.miembro ?? uid)) }
        o += padron.map { (.miembro($0.id), $0.nombre) }
        return o + [(.otra, L.t("Otra persona…", "Someone else…"))]
    }

    private var aportante: String? {
        switch aporta {
        case .nadie: return nil
        case .miembro(let uid): return padron.first { $0.id == uid }?.nombre ?? (uid == m.memberUid ? m.miembro : nil)
        case .otra: return Self.limpio(otra)
        }
    }

    private static func limpio(_ s: String) -> String? {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }

    private func adjuntar() {
        guard let url = ComprobantesMac.elegir() else { return }
        subiendo = url.lastPathComponent
        falloArchivo = nil
        Task {
            defer { subiendo = nil }
            do { comprobante = try await ComprobantesMac.compartido.subir(url) }
            catch { falloArchivo = L.t("No se pudo subir: \(error.localizedDescription)", "Couldn’t upload: \(error.localizedDescription)") }
        }
    }

    /// Lo que falta se dice al guardar y con el nombre de la fila, como en el iPhone.
    private func guardar() async throws {
        let monto = Money.desdeTexto(importe) ?? 0
        var faltan: [String] = []
        if monto <= 0 { faltan.append(L.t("el importe", "the amount")) }
        if categoria.isEmpty { faltan.append(L.t("la categoría", "the category")) }
        if !esIngreso, Self.limpio(pagadoA) == nil { faltan.append(L.t("a quién se pagó", "who it was paid to")) }
        guard faltan.isEmpty else { throw FalloHojaMac(L.t("Falta \(faltan.formatted(.list(type: .and).locale(L.locale))).", "Missing: \(faltan.formatted(.list(type: .and).locale(L.locale))).")) }

        // POSIX: la hora se guarda y se ordena, no se elige por preferencia.
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm"
        let sub = Self.limpio(subcategoria), quien = esIngreso ? aportante : Self.limpio(pagadoA)
        var uid: String?
        if esIngreso, case .miembro(let u) = aporta { uid = u }
        let n = Movimiento(
            id: m.id, tipo: m.tipo, categoria: categoria, persona: quien, folio: m.folio, metodo: metodo, monto: monto,
            hora: fecha == m.fecha ? m.hora : f.string(from: fecha), fecha: fecha,
            // Quien lo registró sigue siendo quien lo registró.
            registradoPor: m.registradoPor,
            miembro: esIngreso ? quien : nil,
            categoriaCompleta: sub.map { "\(categoria) · \($0)" } ?? categoria,
            nota: Self.limpio(concepto), sinDepositar: m.sinDepositar, comprobante: comprobante, auditoria: m.auditoria,
            pagadoA: esIngreso ? nil : quien, rfc: esIngreso ? m.rfc : Self.limpio(rfc), notasAuditoria: Self.limpio(notas),
            // Un ingreso no enseña «pendiente»: se queda como estaba.
            estadoRevision: esIngreso ? m.estadoRevision : pendiente ? .pendiente : m.estadoRevision == .pendiente ? .aprobado : m.estadoRevision,
            incluidoEnCorte: enCorte, darConstanciaAnual: esIngreso && constancia && quien != nil,
            repiteMensual: repite, recurrenteId: m.recurrenteId,
            memberUid: uid, subcategoria: sub, aportanteNombre: esIngreso && aporta == .otra ? quien : nil,
            importacion: m.importacion, fondo: fondos.hayFondos ? fondo : m.fondo)
        await vm.actualizar(n)
        if let e = vm.error {
            vm.descartarError()
            throw FalloHojaMac(e)
        }
        estado.recargar()
        Task {
            await fondos.cargarSaldos()
            await MotorSincronizacion.compartido.sincronizar()
        }
        cerrar()
    }
}

struct FalloHojaMac: LocalizedError {
    let errorDescription: String?
    init(_ t: String) { errorDescription = t }
}

// MARK: - Mac 2 · Editar un recurrente

/// Lo que se edita es la regla y no lo ya registrado. Lo demás de la serie se
/// lee: cambiarlo reescribiría meses que ya están contados.
struct HojaEditarSerieMac: View {
    let r: MovimientoRecurrente
    let vm: MovimientosViewModel
    @State private var concepto: String
    @State private var importe: String
    @State private var dia: Int
    @State private var fondo: String?
    @State private var parando: MovimientoRecurrente?
    @State private var fondos = FondosViewModel.compartido
    @Environment(\.dismiss) private var cerrar

    init(r: MovimientoRecurrente, vm: MovimientosViewModel) {
        self.r = r
        self.vm = vm
        _concepto = State(initialValue: r.nota ?? "")
        _importe = State(initialValue: Money.fmt(r.monto))
        _dia = State(initialValue: r.dia)
        _fondo = State(initialValue: r.fondo)
    }

    var body: some View {
        HojaCierreMac(titulo: L.t("Editar recurrente", "Edit recurring"), ancho: 440, boton: L.t("Guardar", "Save"),
                      cancelar: true, guardaConS: true, accion: guardar) {
            BotonMac(L.t("Dejar de repetir", "Stop repeating"), estilo: .rojo, id: "pararEnHoja") { parando = r }
        } contenido: {
            VStack(alignment: .leading, spacing: 8) {
                TarjetaCierreMac {
                    TextoFilaMac(L.t("Concepto", "Description"), $concepto, vacio: Catalogos.etiquetaDeCategoria(r.categoria))
                    TextoFilaMac(L.t("Importe", "Amount"), $importe, vacio: Money.fmt(0))
                    FilaCampoMac(L.t("Día del mes", "Day of month"), ultimo: !fondos.hayFondos) {
                        ElegirMac(L.t("Día del mes", "Day of month"), $dia, (1...31).map { ($0, "\($0)") })
                    }
                    if fondos.hayFondos {
                        FilaCampoMac(L.t("Fondo", "Fund"), ultimo: true) { ElegirFondoMac(fondo: $fondo) }
                    }
                }
                PieMac(L.t("Solo afecta a los meses que se registren de aquí en adelante. En los meses más cortos se registra el último día.",
                           "Only affects months recorded from now on. In shorter months it lands on the last day."))
            }
            VStack(alignment: .leading, spacing: 8) {
                TituloMac(L.t("De la serie", "About this series"))
                VStack(spacing: 0) {
                    let datos = r.datosDeLaSerie(completos: false)
                    ForEach(Array(datos.enumerated()), id: \.offset) { i, d in
                        FilaDatoMac(d.0, d.1)
                        if i < datos.count - 1 { Divider() }
                    }
                }
                .padding(.horizontal, 14).padding(.vertical, 2)
                .background(TonoMac.neu.relleno.opacity(0.6), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
        .task { await fondos.cargar() }
        .preguntaPararSerie($parando, vm: vm) { cerrar() }
    }

    private func guardar() async throws {
        guard let monto = Money.desdeTexto(importe), monto > 0 else { throw FalloHojaMac(L.t("Falta el importe.", "Missing: the amount.")) }
        try SoloLectura.comprobar()
        var n = r
        let t = concepto.trimmingCharacters(in: .whitespaces)
        n.nota = t.isEmpty ? nil : t
        n.monto = monto
        n.dia = dia
        n.fondo = fondos.hayFondos ? fondo : r.fondo
        try await repositorioRecurrentes().actualizar(n)
        await vm.cargar()
        Task { await MotorSincronizacion.compartido.sincronizar() }
        cerrar()
    }
}

// MARK: - Las filas de las hojas de editar

/// Rótulo a la izquierda, valor a la derecha y su raya debajo.
struct FilaCampoMac<V: View>: View {
    let rotulo: String
    let debajo: String?
    let ultimo: Bool
    let valor: V
    init(_ rotulo: String, debajo: String? = nil, ultimo: Bool = false, @ViewBuilder valor: () -> V) {
        self.rotulo = rotulo; self.debajo = debajo; self.ultimo = ultimo; self.valor = valor()
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Text(rotulo).fixedSize()
                Spacer(minLength: 12)
                valor
            }
            .font(.sistema(size: 13)).frame(minHeight: Letra.pt(33))
            if let debajo {
                Text(debajo).font(.sistema(size: 11.5)).foregroundStyle(Paleta.aviso).fixedSize(horizontal: false, vertical: true).padding(.bottom, 7)
            }
            if !ultimo { Divider() }
        }
    }
}

struct TextoFilaMac: View {
    let rotulo: String
    @Binding var texto: String
    let vacio: String
    let varias: Bool
    init(_ rotulo: String, _ texto: Binding<String>, vacio: String = L.t("Opcional", "Optional"), varias: Bool = false) {
        self.rotulo = rotulo; _texto = texto; self.vacio = vacio; self.varias = varias
    }
    var body: some View {
        FilaCampoMac(rotulo) {
            TextField("", text: $texto, prompt: Text(vacio), axis: varias ? .vertical : .horizontal)
                .textFieldStyle(.plain).multilineTextAlignment(.trailing).fontWeight(.medium).lineLimit(varias ? 1...4 : 1...1)
                .padding(.vertical, varias ? 7 : 0)
                .sinAutorrelleno().accessibilityLabel(rotulo)
        }
    }
}

/// El valor en verde con su flecha; al pulsarlo, el menú con la marca puesta.
struct ElegirMac<T: Hashable>: View {
    let rotulo: String
    @Binding var valor: T
    let opciones: [(T, String)]
    init(_ rotulo: String, _ valor: Binding<T>, _ opciones: [(T, String)]) { self.rotulo = rotulo; _valor = valor; self.opciones = opciones }
    var body: some View {
        let actual = opciones.first { $0.0 == valor }?.1 ?? L.t("Elegir", "Choose")
        Menu {
            Picker(rotulo, selection: $valor) { ForEach(opciones, id: \.0) { Text($0.1).tag($0.0) } }
                .pickerStyle(.inline).labelsHidden()
        } label: {
            HStack(spacing: 5) {
                Text(actual).fontWeight(.medium).lineLimit(1)
                Image(systemName: "chevron.down").font(.sistema(size: 9.5, weight: .semibold))
            }
            .foregroundStyle(Paleta.brand).contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .accessibilityLabel(rotulo).accessibilityValue(actual)
    }
}

private struct ElegirFondoMac: View {
    @Binding var fondo: String?
    @State private var vm = FondosViewModel.compartido
    var body: some View {
        ElegirMac(L.t("Fondo", "Fund"), Binding(get: { fondo ?? "" }, set: { fondo = $0.isEmpty ? nil : $0 }),
                  [("", L.t("General", "General"))] + (vm.activos + vm.fondos.filter { !$0.activo && $0.id == fondo }).map { ($0.id, $0.nombre) })
    }
}

private struct FilaInterruptorMac: View {
    let rotulo: String
    @Binding var puesto: Bool
    let debajo: String?
    let ultimo: Bool
    init(_ rotulo: String, _ puesto: Binding<Bool>, debajo: String? = nil, ultimo: Bool = false) {
        self.rotulo = rotulo; _puesto = puesto; self.debajo = debajo; self.ultimo = ultimo
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Toggle(isOn: $puesto) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(rotulo).font(.sistema(size: 13))
                    if let debajo { Text(debajo).font(.sistema(size: 11.5)).foregroundStyle(.secondary) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .toggleStyle(.switch).tint(Paleta.brand).padding(.vertical, debajo == nil ? 0 : 5).frame(minHeight: Letra.pt(33))
            if !ultimo { Divider() }
        }
    }
}
