import SwiftUI

/// La franja del pie de la ventana, solo para lo que no tiene otro sitio:
/// «Cargando…» y los errores. **Sin los atajos** desde el handoff 9 (8a–8m:
/// «sin atajos visibles, siguen en el menú»), que viven en el menú Ir.
struct BarraEstado: View {
    let estado: String

    var body: some View {
        HStack(spacing: 14) {
            Text(estado)
            Spacer(minLength: 0)
        }
        .font(.sistema(size: 11.5))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 16)
        .frame(height: Letra.pt(26))
        .background(.quaternary.opacity(0.35))
        .overlay(alignment: .top) { Divider() }
    }
}
