import SwiftUI

/// Hoja para escribir una nota a mano en el Registro. Devuelve texto + área;
/// la vista padre la agrega vía el ViewModel/repositorio.
struct NuevaNotaView: View {
    @Environment(\.dismiss) private var dismiss

    /// A quién puede ir: «Todos» y las áreas que ve quien escribe
    /// (`RegistroViewModel.areasDeNota`).
    var areas: [ApunteArea] = [.general, .tesoreria, .secretaria]
    let onGuardar: (_ texto: String, _ area: ApunteArea) -> Void

    @State private var texto = ""
    /// Se enciende al intentar guardar, no al abrir.
    @State private var mostrarFaltan = false
    private var faltan: [String] {
        texto.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? [L.t("el texto de la nota", "the note text")] : []
    }

    /// «Todos» de entrada, como el web: una nota que nadie mueve la ve
    /// cualquiera, también quien la escribió.
    @State private var area: ApunteArea = .general

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker(L.t("Quién la ve", "Who sees it"), selection: $area) {
                        ForEach(areas, id: \.self) { a in
                            Text(a == .general ? L.t("Todos", "Everyone") : a.etiqueta).tag(a)
                        }
                    }
                    .pickerStyle(.segmented)
                } header: {
                    // Lo que elige el segmentado, que no enseña su rótulo:
                    // decía «Nota a mano» encima de Tesorería/Secretaría y no
                    // se entendía que eso decide quién la lee (QA, 12-oct).
                    Text(L.t("Quién la ve", "Who sees it"))
                }

                Section {
                    TextField(L.t("Escribe lo que pasó…", "Write what happened…"),
                              text: $texto, axis: .vertical)
                        .lineLimit(4...10)
                } footer: {
                    Text(L.t("Las notas quedan guardadas en el registro y no se editan ni se borran.",
                             "Notes are kept in the log and are not edited or deleted."))
                }
            }
            .navigationTitle(L.t("Escribir una nota", "Write a note"))
            .navigationBarTitleDisplayMode(.inline)
            .avisoDeFaltantes(faltan, visible: mostrarFaltan)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L.t("Cancelar", "Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L.t("Guardar", "Save")) {
                        guard faltan.isEmpty else {
                            withAnimation(.snappy) { mostrarFaltan = true }; return
                        }
                        onGuardar(texto.trimmingCharacters(in: .whitespacesAndNewlines), area)
                        dismiss()
                    }
                    .fontWeight(.semibold).tint(Paleta.brand)
                    .disabled(texto.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .hojaFormulario()
    }
}
