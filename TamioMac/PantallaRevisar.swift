import SwiftUI

/// **Por revisar, según el handoff.**
///
/// Una franja de aviso arriba con cuántas cosas esperan decisión, y debajo una
/// tarjeta por cada una: la etiqueta de qué clase de problema es, el concepto,
/// el porqué y de dónde viene.
///
/// No va a tabla a propósito, y el handoff acierta: aquí no se compara, se
/// DECIDE. Cada tarjeta es un caso con su explicación, y esa explicación es lo
/// que permite decidir sin ir a buscar el movimiento a otra pantalla.
struct PantallaRevisar: View {
    let vm: RevisarViewModel
    /// **El asunto que se mira en el inspector.** Sin selección decía «Esta
    /// pantalla todavía no alimenta el inspector» (18-oct). Sin elegir nada
    /// cuenta el primero, como en Actas.
    @Binding var seleccion: String?
    @Environment(EstadoVentana.self) private var estado
    private var elegido: String? {
        vm.visibles.contains { $0.id == seleccion } ? seleccion : vm.visibles.first?.id
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if vm.porRevisarCount > 0 { franja }
                if !vm.tiposPresentes.isEmpty { filtros }
                if vm.visibles.isEmpty {
                    vacio
                } else {
                    // C17: lo del cierre, junto y arriba.
                    let delCierre = Dictionary(grouping: vm.visibles.filter(\.tipo.esDelCierre)) { $0.cierrePeriodo ?? "" }
                    ForEach(delCierre.keys.sorted(by: >), id: \.self) { p in
                        TarjetaAvisosCierreMac(periodo: p, asuntos: delCierre[p] ?? [], elegido: elegido) { r in
                            seleccion = r.id
                            if r.tipo == .noEntro { if !estado.inspectorVisible { estado.alternarInspector() } } else { Self.abrir(r, .verCierre, en: estado) }
                        }
                    }
                    ForEach(vm.visibles.filter { !$0.tipo.esDelCierre }) { tarjeta($0) }
                }
            }
            .frame(maxWidth: Letra.pt(980), alignment: .leading)
            .padding(.horizontal, 26)
            .padding(.vertical, 22)
            // La columna se queda en 980, pero el ScrollView llena el panel.
            // Sin esto medía lo que la columna, y en una ventana ancha el
            // fondo gris quedaba entre dos franjas blancas, con la barra de
            // desplazamiento a media pantalla (25-sep).
            .frame(maxWidth: .infinity)
        }
        .background(Color.suelo)
        .overlay(alignment: .bottom) { aviso }
        .animation(.snappy, value: vm.toast?.id)
    }

    private var franja: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.circle.fill")
                .foregroundStyle(Paleta.aviso)
            Text(vm.porRevisarCount == 1
                 ? L.t("1 cosa espera una decisión.", "1 item needs a decision.")
                 : L.t("\(vm.porRevisarCount) cosas esperan una decisión.",
                       "\(vm.porRevisarCount) items need a decision."))
                .font(.sistema(size: 12.5, weight: .semibold))
            Text(resumenDeTipos)
                .font(.sistema(size: 12.5))
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
            aprobarLoSeguro
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 11)
        .background(Paleta.aviso.opacity(0.12),
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .stroke(Paleta.aviso.opacity(0.35), lineWidth: 1))
    }

    /// "3 esperan visto bueno, 2 sin comprobante" — lo que hay, contado por su
    /// tipo. El handoff escribe una frase así y no un número suelto: saber
    /// QUÉ espera cambia por dónde se empieza.
    private var resumenDeTipos: String {
        vm.tiposPresentes
            .map { $0.contado(vm.count($0)) }
            .joined(separator: " · ")
    }

    /// **Una sola línea**: con letra grande, o con muchos tipos a la vez, cada
    /// filtro se partía en dos o tres renglones. Si no caben, se desplazan.
    private var filtros: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) {
                chips
                Spacer(minLength: 0)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) { chips }
            }
        }
    }

    @ViewBuilder
    private var chips: some View {
        chip(L.t("Todo", "All"), activo: vm.filtro == nil) { vm.filtro = nil }
        ForEach(vm.tiposPresentes, id: \.self) { t in
            chip("\(t.etiqueta) (\(vm.count(t)))", activo: vm.filtro == t) { vm.filtro = t }
        }
    }

    private func chip(_ r: String, activo: Bool, accion: @escaping () -> Void) -> some View {
        Button(action: accion) {
            Text(r)
                .font(.sistema(size: 12, weight: activo ? .semibold : .regular))
                .lineLimit(1).fixedSize()
                .foregroundStyle(activo ? Paleta.brand : Color.secondary)
                .padding(.horizontal, 12).padding(.vertical, 4)
                .background(activo ? Paleta.brandFill : Color.secondary.opacity(0.12),
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func tarjeta(_ r: Revision) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Text(r.tipo.etiqueta.uppercased())
                    .font(.sistema(size: 11, weight: .bold))
                    .kerning(0.5)
                    .foregroundStyle(Paleta.aviso)
                    .padding(.horizontal, 8).padding(.vertical, 2)
                    .background(Paleta.aviso.opacity(0.14),
                                in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                Text(r.concepto).font(.sistema(size: 13.5, weight: .semibold))
                Spacer(minLength: 0)
                if r.archivado {
                    Text(L.t("Solo para enterarse", "Just so you know"))
                        .font(.sistema(size: 11))
                        .foregroundStyle(.tertiary)
                }
            }

            // **El porqué, entero.** Es lo que distingue esta pantalla de una
            // lista de avisos: sin la razón hay que ir a buscar el movimiento
            // a otra parte para poder decidir.
            Text(r.descripcion)
                .font(.sistema(size: 12.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)

            // **Los botones, y a su derecha de dónde viene**, como en el
            // handoff. Entran solo Aprobar y Devolver, que son los que el
            // iPhone ya usa sobre el mismo repositorio. "Pedir datos" no existe
            // en ningún sitio —ni aquí ni en el web—, y "Editar", "Ir al corte"
            // y "Restaurar" abren otras pantallas que el Mac aún no enlaza: un
            // botón que no hace nada promete una decisión que no se toma.
            // Decidido por Iván el 23-sep.
            // F10: el aviso de fondo trae las suyas, que abren el traspaso o
            // el gasto (F10 nota 2).
            // P8: «Ver el presupuesto» lleva a P1 con la categoría elegida.
            let botones = r.acciones.filter { [.aprobar, .devolver, .traspaso, .cambiarFondo, .verPresupuesto, .enterado].contains($0.kind) }
            if !botones.isEmpty || !r.detalleLista.isEmpty {
                HStack(spacing: 8) {
                    ForEach(botones) { ac in
                        if ac.kind == .aprobar || ac.kind == .traspaso {
                            Button { resolver(r, ac.kind) } label: {
                                Text(ac.label).etiquetaSobreRelleno()
                            }
                                .buttonStyle(.borderedProminent)
                                .tint(Paleta.brand)
                        } else {
                            Button(ac.label) { resolver(r, ac.kind) }
                                .buttonStyle(.bordered)
                        }
                    }
                    Spacer(minLength: 0)
                    if !r.detalleLista.isEmpty {
                        Text(r.detalleLista)
                            .font(.sistema(size: 11.5))
                            .foregroundStyle(.tertiary)
                    }
                }
                .controlTamio(.small)
                .padding(.top, 12)
            }
        }
        .padding(15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .tarjetaMac(13)
        .overlay {
            if elegido == r.id {
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .strokeBorder(Paleta.brand, lineWidth: 2)
            }
        }
        // Un clic en la tarjeta la elige; sus botones siguen siendo botones.
        .contentShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        .onTapGesture { seleccion = r.id }
    }

    // MARK: - Acciones

    /// **"Aprobar todo lo seguro", y lo seguro es solo el visto bueno.** Un
    /// duplicado probable o un gasto sin comprobante piden mirar ESE
    /// movimiento; aprobarlos en bloque es justo lo que su bandera evita. Por
    /// eso el botón desaparece cuando no hay ninguno, en vez de apagarse: en
    /// el iPhone, apagado, prometía una acción que no podía hacer.
    @ViewBuilder
    private var aprobarLoSeguro: some View {
        if vm.aprobablesCount > 0 {
            Button {
                Task {
                    await vm.aprobarTodo()
                    await MotorSincronizacion.compartido.sincronizar()
                }
            } label: {
                Text(L.t("Aprobar todo lo seguro", "Approve all safe"))
                    .etiquetaSobreRelleno()
            }
            .buttonStyle(.borderedProminent)
            .tint(Paleta.brand)
            .controlTamio(.small)
            .help(L.t("Aprueba los \(vm.aprobablesCount) que solo esperan visto bueno. Los demás se deciden uno a uno.",
                      "Approves the \(vm.aprobablesCount) that only await approval. The rest are decided one by one."))
        }
    }

    /// **Se sube en cuanto se decide.** En el Mac no hay "volver al frente"
    /// que dispare la sincronización, y sin esto el visto bueno se quedaba en
    /// la cola hasta el próximo arranque, igual que le pasaba a Membresía.
    private func resolver(_ r: Revision, _ kind: AccionKind) {
        if kind == .verPresupuesto { Self.abrir(r, kind, en: estado); return }
        if kind == .enterado && SoloLectura.activo { SoloLectura.avisar(); return }
        if kind == .traspaso || kind == .cambiarFondo {
            if SoloLectura.activo { SoloLectura.avisar(); return }
            Self.abrir(r, kind, en: estado)
            return
        }
        Task {
            await vm.resolver(r, kind: kind)
            await MotorSincronizacion.compartido.sincronizar()
        }
    }

    /// Las dos del aviso de fondo: el traspaso con este fondo en «A» y lo que
    /// falta, o el gasto que lo dejó así. Las usa también el inspector.
    static func abrir(_ r: Revision, _ kind: AccionKind, en estado: EstadoVentana) {
        if kind == .verCierre {
            estado.verCierre(r.cierrePeriodo)
        } else if kind == .verPresupuesto {
            estado.presupuestoCategoria = r.presupuestoCategoria
            estado.editandoPresupuesto = false
            estado.seccion = .presupuesto
        } else if kind == .traspaso {
            estado.traspasoPedido = PedidoTraspaso(a: r.fondoId, monto: r.faltante)
        } else if let id = r.movimientoId {
            Task { estado.abrirGasto = try? await repositorioMovimientos().porId(id) }
        }
    }

    /// El aviso de lo que se acaba de hacer, con Deshacer: aprobar dinero con
    /// un clic de más no puede ser irreversible.
    @ViewBuilder
    private var aviso: some View {
        if let t = vm.toast {
            HStack(spacing: 14) {
                Text(t.mensaje)
                    .font(.sistema(size: 12.5))
                    .lineLimit(2)
                if t.deshacible {
                    Button(L.t("Deshacer", "Undo")) {
                        Task {
                            await vm.deshacer()
                            await MotorSincronizacion.compartido.sincronizar()
                        }
                    }
                    .buttonStyle(.link)
                    .font(.sistema(size: 12.5, weight: .semibold))
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(.regularMaterial, in: Capsule())
            .overlay(Capsule().stroke(Color.primary.opacity(0.08), lineWidth: 1))
            .padding(.bottom, 18)
            .frame(maxWidth: Letra.pt(560))
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .task(id: t.id) {
                try? await Task.sleep(for: .seconds(5))
                if vm.toast?.id == t.id { vm.toast = nil }
            }
        }
    }

    private var vacio: some View {
        ContentUnavailableView {
            Label(L.t("Nada que revisar", "Nothing to review"), systemImage: "checkmark.circle")
        } description: {
            Text(L.t("Todo lo capturado está en orden.",
                     "Everything captured is in order."))
        }
        // Centrado en la columna: sin esto mide su texto y, con el
        // ScrollView ya a lo ancho, se quedaba arrimado a la izquierda.
        .frame(maxWidth: .infinity)
        .padding(.top, 40)
    }
}
