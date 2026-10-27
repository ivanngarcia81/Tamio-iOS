import SwiftUI

// La hoja de revisar aportes que vivía aquí se rehízo dentro de
// `HojaImportarIOS` (ImportarAportantesView.swift), con el dinero delante como
// pide el handoff «Trae tus datos» (I7 · P4). Quedan aquí las dos piezas de
// ese handoff que no son la hoja.

// MARK: - Ajustes › Datos, en el iPhone (P5)

/// **La casa fija de «Trae tus datos»** en el teléfono: importar personas,
/// importar aportes y las plantillas. Los aportes, solo a quien además ve
/// Tesorería: son dinero. El iPad tiene la suya en `ConfiguracionView`.
struct AjustesDatosView: View {
    @Environment(Navegacion.self) private var navegacion
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?

    var body: some View {
        let p = Permisos.vigentes(sesion)
        List {
            Section {
                fila(L.t("Importar personas (CSV)…", "Import people (CSV)…"), icono: "arrow.down") {
                    navegacion.pidiendoImportar = .personas
                }
                if p.ve(.tesoreria) {
                    fila(L.t("Importar aportes (CSV)…", "Import gifts (CSV)…"), icono: "dollarsign") {
                        navegacion.pidiendoImportar = .aportes
                    }
                }
                BotonPlantilla(tipo: .personas, estilo: .fila)
                if p.ve(.tesoreria) { BotonPlantilla(tipo: .aportes, estilo: .fila) }
            } header: {
                Text(L.t("Datos", "Data")).textCase(nil)
            } footer: {
                Text(L.t("Desde un CSV de Excel, de Google o de otro sistema. Si importas el mismo archivo dos veces, no se duplica nadie. Los aportes, siempre después de las personas.",
                         "From a CSV from Excel, Google or another system. Importing the same file twice won’t duplicate anyone. Gifts always go after people."))
            }
            .listRowBackground(Color(.secondarySystemGroupedBackground))
            if Importaciones.puedeImportar(p) {
                Section {
                    fila(L.t("Importar movimientos (CSV)…", "Import transactions (CSV)…"),
                         icono: "arrow.left.arrow.right") {
                        navegacion.pidiendoImportar = .movimientos
                    }
                    BotonPlantilla(tipo: .movimientos, estilo: .fila)
                    ListaImportaciones()
                } header: {
                    Text(L.t("Ingresos y gastos", "Income and expenses")).textCase(nil)
                } footer: {
                    Text(L.t("Lo que ya llevabas en Excel o en otro programa. Los ingresos entran como ya depositados, y una importación se puede deshacer entera.",
                             "What you already kept in Excel or another program. Income comes in as already deposited, and an import can be undone entirely."))
                }
                .listRowBackground(Color(.secondarySystemGroupedBackground))
            }
        }
        .listStyle(.insetGrouped)
        .cargaImportaciones()
        .navigationTitle(L.t("Datos", "Data"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func fila(_ titulo: String, icono: String, accion: @escaping () -> Void) -> some View {
        Button(action: accion) {
            HStack(spacing: 12) {
                Image(systemName: icono)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 29, height: 29)
                    .background(Paleta.brand, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                Text(titulo).foregroundStyle(.primary)
                Spacer()
                Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Las importaciones de movimientos

/// **Cada importación de movimientos, con su «Deshacer».** Una fila por
/// archivo: cuántos entraron, cuándo y quién. Deshacer da de baja todo lo que
/// entró con él (y su corte), después de preguntarlo. Sirve igual en la lista
/// del iPhone y en el grupo del iPad: son filas sueltas, y por eso la carga la
/// hace quien la contiene (`.cargaImportaciones()`), no ella.
struct ListaImportaciones: View {
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?
    private var lista: [ImportacionFila] { ImportacionesVivas.compartida.lista }
    @State private var aDeshacer: ImportacionFila?
    @State private var deshaciendo: String?

    var body: some View {
        let permisos = Permisos.vigentes(sesion)
        let miId = sesion?.perfil.id ?? ""
        ForEach(lista) { imp in
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(imp.archivo.isEmpty ? L.t("Archivo sin nombre", "Unnamed file") : imp.archivo)
                        .lineLimit(1)
                        .strikethrough(imp.deshechaEn != nil)
                    Text(detalle(imp)).font(.footnote).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                if imp.deshechaEn != nil {
                    Text(L.t("Deshecha", "Undone")).font(.subheadline).foregroundStyle(.secondary)
                } else if deshaciendo == imp.id {
                    ProgressView()
                } else if Importaciones.puedeDeshacer(imp, permisos: permisos, miId: miId) {
                    Button(L.t("Deshacer", "Undo"), role: .destructive) { aDeshacer = imp }
                        .buttonStyle(.borderless)
                }
            }
        }
        .confirmationDialog(L.t("¿Deshacer esta importación?", "Undo this import?"),
                            isPresented: Binding(get: { aDeshacer != nil }, set: { if !$0 { aDeshacer = nil } }),
                            titleVisibility: .visible, presenting: aDeshacer) { imp in
            Button(imp.movimientos == 1 ? L.t("Dar de baja 1 movimiento", "Delete 1 transaction")
                                        : L.t("Dar de baja \(imp.movimientos) movimientos", "Delete \(imp.movimientos) transactions"),
                   role: .destructive) { deshacer(imp) }
            Button(L.t("Cancelar", "Cancel"), role: .cancel) {}
        } message: { imp in
            Text(L.t("Se da de baja todo lo que entró con «\(imp.archivo)». Queda anotado en el Registro.",
                     "Everything that came in with “\(imp.archivo)” is deleted. It’s noted in the Log."))
        }
    }

    private func detalle(_ imp: ImportacionFila) -> String {
        let n = imp.movimientos == 1 ? L.t("1 movimiento", "1 transaction")
                                     : L.t("\(imp.movimientos) movimientos", "\(imp.movimientos) transactions")
        let cuando = Fechas.desdeTexto(imp.creadaEn).map(Fechas.corta) ?? ""
        return [n, cuando, imp.creadaPor ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func deshacer(_ imp: ImportacionFila) {
        deshaciendo = imp.id
        Task { @MainActor in
            try? await Importaciones.deshacer(imp)
            await MotorSincronizacion.compartido.sincronizar()
            await ImportacionesVivas.compartida.recargar()
            deshaciendo = nil
        }
    }
}

extension View {
    /// Carga la lista de importaciones al aparecer y tras cada sincronización.
    func cargaImportaciones() -> some View {
        self
            .task { await ImportacionesVivas.compartida.recargar() }
            .onChange(of: MotorSincronizacion.compartido.ultimaSincronizacion) {
                Task { await ImportacionesVivas.compartida.recargar() }
            }
    }
}

// MARK: - El padrón vacío (I8)

/// **«Aún no hay nadie en el padrón»**, con la salida a la importación. Es
/// donde busca quien se saltó la invitación: la casa fija es Ajustes › Datos,
/// pero aquí es donde se nota que falta la gente.
struct PadronVacioView: View {
    /// Quien no puede dar de alta ve solo el aviso.
    let puedeDarDeAlta: Bool
    let agregar: () -> Void

    @Environment(Navegacion.self) private var navegacion

    var body: some View {
        VStack(spacing: 10) {
            Spacer(minLength: 0)
            Image(systemName: "arrow.down")
                .font(.title2)
                .foregroundStyle(Paleta.brand)
                .frame(width: 56, height: 56)
                .background(Paleta.brandFill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            Text(L.t("Aún no hay nadie en el padrón", "No one on the roll yet"))
                .font(.title3.bold())
            Text(L.t("Trae tu lista de un Excel o agrega a las personas una por una.",
                     "Bring in your list from Excel or add people one by one."))
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
            if puedeDarDeAlta {
                VStack(spacing: 10) {
                    Button {
                        navegacion.pidiendoImportar = .personas
                    } label: {
                        Text(L.t("Importar una lista…", "Import a list…"))
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .etiquetaSobreRelleno()
                    }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.roundedRectangle(radius: 14))
                    .tint(Paleta.brand)
                    Button(action: agregar) {
                        Text(L.t("Agregar persona", "Add person"))
                            .font(.headline)
                            .foregroundStyle(Paleta.brand)
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .background(Paleta.brandFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
                .frame(maxWidth: 420)
            }
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 24)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
