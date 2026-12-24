import SwiftUI

/// Hoja "Editar ingreso/gasto" desde la bandeja Por revisar.
///
/// Antes se construía con un helper `campo(_:)` propio: `TextField` con
/// `.roundedBorder`, chips a mano, y dos estilos de caja distintos dentro de la
/// misma hoja (Concepto con borde blanco, Importe con relleno gris). Al lado de
/// la hoja de alta —que sí usa `Form` con `Section`, `Picker` y `DatePicker`—
/// una parecía app de iOS y la otra un formulario web. Ahora las dos son el
/// mismo `Form`, con las mismas secciones y los mismos controles.
struct EditarAsuntoView: View {
    @Environment(\.dismiss) private var dismiss

    let r: Revision
    /// El aportante viaja con su ficha (`members.uid`) además del nombre: es
    /// la ficha lo que apaga «aportante sin vincular».
    let onGuardar: (_ concepto: String, _ importe: String, _ categoria: String,
                    _ metodo: String, _ aportante: String?, _ aportanteUid: String?,
                    _ fecha: Date) -> Void

    @State private var concepto: String
    @State private var importe: String
    @State private var categoria: String
    @State private var metodo: String
    /// Lo elegido en el selector: la ficha del padrón, «sin asignar», o el
    /// nombre suelto que ya traía el movimiento (un visitante sin ficha).
    @State private var eleccion: String
    @State private var fecha: Date
    @FocusState private var importeEnfocado: Bool

    /// **El padrón de la iglesia, no una lista inventada.** Aquí había cuatro
    /// nombres escritos a mano —"Pedro Salas Aguirre", "Karla Villalobos
    /// Ruiz"…—, que es exactamente lo que se quitó el 6-sep de los tres
    /// selectores de Secretaría y que a este se le pasó: corregir el aportante
    /// de un ingreso le ponía el nombre de alguien que puede no existir en el
    /// padrón, y eso rompe la constancia anual y el total del aportante.
    @State private var aportantes: [PersonaDelPadron] = []

    /// Centinelas del Picker: sin aportante, y el nombre suelto que ya traía.
    private static let sinAsignar = "∅"
    private static let suelto = "~"

    init(r: Revision,
         onGuardar: @escaping (String, String, String, String, String?, String?, Date) -> Void) {
        self.r = r
        self.onGuardar = onGuardar
        // **La nota, no el titular.** El titular sale compuesto de categoría y
        // persona, así que prellenar con él y guardarlo metía "Misiones ·
        // Iglesia La Esperanza" dentro de la nota. Es el mismo campo que la
        // hoja de alta llama "Concepto".
        _concepto = State(initialValue: r.editNota ?? "")
        _importe = State(initialValue: r.editImporte ?? "")
        // El asunto puede llegar sin categoría ("Sin categoría", en rojo); si
        // trae una que no está en el catálogo, `conValorVigente` la conserva
        // como opción en lugar de perderla.
        // **Claves, no etiquetas**, igual que la hoja de alta: lo guardado no
        // puede depender del idioma de la app. Y lo heredado se normaliza a su
        // clave al abrir, así que un `Tithe` viejo sale guardado como `diezmo`.
        let cats = Catalogos.clavesDeCategoria(r.esGasto ? .gasto : .ingreso)
        _categoria = State(initialValue: r.editCategoria.map(Catalogos.categoriaGuardable)
                           ?? (cats.first ?? ""))
        // En el idioma de ahora: un «Cash» guardado en inglés sale marcado
        // como «Efectivo» y no como una opción más al lado.
        _metodo = State(initialValue: r.editMetodo.map(Catalogos.etiquetaDeMetodo)
                        ?? (Catalogos.metodos.first ?? ""))
        _eleccion = State(initialValue: r.editMemberUid
                          ?? ((r.editAportante ?? "").isEmpty ? Self.sinAsignar : Self.suelto))
        // La fecha viene ya hecha del movimiento. Antes se recomponía leyendo
        // el TEXTO del campo "Fecha" del asunto con `desdeSemilla`, que es un
        // parseador de la maqueta: con un formato que no reconociera caía en
        // `Date()` y la hoja proponía hoy en lugar del día del movimiento.
        _fecha = State(initialValue: r.editFecha ?? Date())
    }

    /// Mismo catálogo y misma regla que la hoja de alta.
    private var categorias: [String] {
        Catalogos.conValorVigente(Catalogos.clavesDeCategoria(r.esGasto ? .gasto : .ingreso), categoria)
    }
    private var metodos: [String] { Catalogos.conValorVigente(Catalogos.metodos, metodo) }
    private var folio: String {
        r.campos.first { $0.label == L.t("Folio", "Folio") }?.valor ?? ""
    }

    private var muevoACerrado: Bool {
        CandadoDeMeses.compartido.bloqueado(fecha) && !(r.editFecha.map(CandadoDeMeses.compartido.bloqueado) ?? false)
    }

    /// Se enciende al intentar guardar, no al abrir.
    @State private var mostrarFaltan = false
    private var faltan: [String] {
        (Money.desdeTexto(importe) ?? 0) <= 0
            ? [L.t("un importe mayor que cero", "an amount greater than zero")] : []
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 4) {
                        // La moneda de la iglesia, como en la hoja de alta.
                        Text(Money.moneda.simbolo).foregroundStyle(.secondary)
                        // El marcador con el separador del aparato, como en la
                        // hoja de alta: en región española decía "0.00" y
                        // proponía un punto que el `.decimalPad` de esa región
                        // no ofrece.
                        TextField(NuevoMovimientoView.aTexto(0), text: $importe)
                            .keyboardType(.decimalPad)
                            .focused($importeEnfocado)
                            .font(.system(size: 28, weight: .bold, design: .rounded))
                            .monospacedDigit()
                    }
                } header: {
                    Text(L.t("IMPORTE", "AMOUNT"))
                } footer: {
                    Text(L.t("Los cambios se guardan en el movimiento; el asunto sigue en la bandeja hasta que lo resuelvas.",
                             "Changes are saved to the entry; the item stays in the tray until you resolve it."))
                }

                Section(header: Text(L.t("DETALLE", "DETAILS"))) {
                    TextField(L.t("Concepto", "Description"), text: $concepto)
                        .autocorrectionDisabled()
                    pickerCategoria
                    DatePicker(L.t("Fecha", "Date"), selection: $fecha, displayedComponents: .date)
                    Picker(L.t("Método de pago", "Payment method"), selection: $metodo) {
                        ForEach(metodos, id: \.self) { Text($0).tag($0) }
                    }
                    .pickerStyle(.menu)
                }
                // Si ya estaba en un mes cerrado, la fecha no es lo que se vino
                // a cambiar: solo se avisa de la que se elige.
                if muevoACerrado {
                    Section { AvisoFechaCerrada(fecha: $fecha, que: r.esGasto ? L.t("Un gasto", "An expense") : L.t("Un ingreso", "Income")).filaSuelta() }
                }

                if !r.esGasto {
                    Section(header: Text(L.t("APORTANTE", "CONTRIBUTOR"))) {
                        Picker(L.t("Aportante", "Contributor"), selection: $eleccion) {
                            Text(L.t("Sin asignar", "Unassigned")).tag(Self.sinAsignar)
                            // «sin ficha»: el nombre suelto y la ficha del padrón
                            // con el mismo nombre salían como dos opciones iguales.
                            if r.editMemberUid == nil, let nombre = r.editAportante, !nombre.isEmpty {
                                Text(L.t("\(nombre) (sin ficha)", "\(nombre) (no record)")).tag(Self.suelto)
                            }
                            if let uid = r.editMemberUid, !aportantes.contains(where: { $0.id == uid }) {
                                Text(r.editAportante ?? uid).tag(uid)
                            }
                            ForEach(aportantes) { Text($0.nombre).tag($0.id) }
                        }
                        .pickerStyle(.menu)
                        .task { if aportantes.isEmpty { aportantes = await padronParaSelector() } }
                    }
                }

                if !folio.isEmpty {
                    Section { } footer: {
                        Text(L.t("Folio \(folio)", "Folio \(folio)"))
                    }
                }
            }
            .navigationTitle(r.esGasto ? L.t("Editar gasto", "Edit expense") : L.t("Editar ingreso", "Edit income"))
            .navigationBarTitleDisplayMode(.inline)
            .avisoDeFaltantes(faltan, visible: mostrarFaltan)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L.t("Cancelar", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L.t("Guardar cambios", "Save changes")) {
                        guard faltan.isEmpty else {
                            withAnimation(.snappy) { mostrarFaltan = true }; return
                        }
                        let (nombre, uid) = aportanteElegido
                        onGuardar(concepto, importe, categoria, metodo,
                                  r.esGasto ? nil : nombre, r.esGasto ? nil : uid, fecha)
                        dismiss()
                    }
                    .fontWeight(.semibold).tint(Paleta.brand)
                    .disabled(muevoACerrado)
                    // **Un importe que no se entiende no se guarda.** Antes
                    // bastaba con que el campo no estuviera vacío, y el texto
                    // viajaba sin que nadie lo leyera nunca. Y el concepto ya
                    // no apaga el botón: es la nota, y una nota vacía es
                    // legítima —la hoja de alta tampoco la exige—.
                }
            }
        }
        // Formulario corto: media pantalla basta, y se puede expandir. Antes
        // ocupaba la pantalla completa y dejaba medio lienzo vacío.
        // El ingreso entra entera: lo que se viene a hacer en «Vincular
        // aportante» es su última sección, y a media pantalla quedaba debajo
        // del borde sin nada que dijera que estaba ahí (QA, 12-oct).
        .hojaEleccion(grande: !r.esGasto)
        .presentationDragIndicator(.visible)
    }

    /// Misma regla que la hoja de alta: si el catálogo pasa de una decena, el
    /// Picker empuja una pantalla con lista; si no, menú. Dos ramas y no un
    /// ternario en `.pickerStyle`, que son tipos distintos y no compila.
    @ViewBuilder
    private var pickerCategoria: some View {
        if categorias.count > 10 {
            pickerCategoriaBase.pickerStyle(.navigationLink)
        } else {
            pickerCategoriaBase.pickerStyle(.menu)
        }
    }

    private var pickerCategoriaBase: some View {
        Picker(r.esGasto ? L.t("Categoría", "Category")
                         : L.t("Tipo de ingreso", "Income type"),
               selection: $categoria) {
            // La clave es el valor; la etiqueta, lo que se lee.
            ForEach(categorias, id: \.self) {
                Text(Catalogos.etiquetaDeCategoria($0)).tag($0)
            }
        }
    }

    /// Lo que se guarda: `("", nil)` quita el aportante; el nombre suelto se
    /// devuelve sin ficha y el repositorio lo deja como estaba; una ficha va
    /// con su uid. El padrón más lo que ya tuviera el movimiento, porque un
    /// `Picker` no puede marcar una opción que no esté entre las suyas — la
    /// misma regla que `NuevoMovimientoView`.
    private var aportanteElegido: (String, String?) {
        switch eleccion {
        case Self.sinAsignar: return ("", nil)
        case Self.suelto: return (r.editAportante ?? "", nil)
        default:
            let nombre = aportantes.first { $0.id == eleccion }?.nombre ?? r.editAportante ?? ""
            return (nombre, eleccion)
        }
    }
}
