import SwiftUI

/// **El Registro, según el handoff 9 (8m).**
///
/// Una TABLA en su tarjeta, agrupada por día («HOY · JUEVES 15 OCT»), con la
/// hora, la acción en su cápsula —roja lo que hizo desaparecer dinero—, qué
/// pasó en corto, y el folio y el monto en columnas propias para poder
/// recorrerlos con la vista. La frase entera y lo que se guardó están en el
/// inspector, que también explica por qué esto no se edita.
struct TablaRegistro: View {
    let vm: RegistroViewModel
    @Environment(EstadoVentana.self) private var estado
    @Binding var seleccion: Set<Apunte.ID>

    /// **El alta del Registro es una nota**, y la presenta esta pantalla como
    /// las demás presentan la suya. Lo único que una persona puede añadir aquí:
    /// el resto lo escribe la app sola y no se toca.
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?

    /// Lo más reciente arriba: un registro se lee por el final.
    private var filas: [Apunte] { vm.visibles.sorted { $0.creadoEn > $1.creadoEn } }

    private struct Dia: Identifiable {
        let id: Date
        let titulo: String
        let apuntes: [Apunte]
    }

    private var dias: [Dia] {
        let cal = Calendar.current
        let porDia = Dictionary(grouping: filas) { cal.startOfDay(for: $0.creadoEn) }
        let f = L.formateador(L.t("EEEE d MMM", "EEEE, MMM d"))
        return porDia.keys.sorted(by: >).map { d in
            var t = f.string(from: d).uppercased().replacingOccurrences(of: ".", with: "")
            if cal.isDateInToday(d) { t = L.t("HOY · ", "TODAY · ") + t }
            else if cal.isDateInYesterday(d) { t = L.t("AYER · ", "YESTERDAY · ") + t }
            return Dia(id: d, titulo: t, apuntes: porDia[d] ?? [])
        }
    }

    /// Con la ventana estrecha, «CAR-2026-0031» va en dos renglones y se parte
    /// por el último guion: solo, el sistema lo partía por «CAR-2026-0».
    private func folioPartido(_ folio: String?, _ estrecha: Bool) -> String {
        guard let folio else { return "—" }
        guard estrecha, folio.count > 8, let guion = folio.lastIndex(of: "-") else { return folio }
        return folio[...guion] + "\n" + folio[folio.index(after: guion)...]
    }

    var body: some View {
        // **El `Table` va dentro de un contenedor, y no suelto**: con la hoja
        // de nota colgada directamente del `Table`, abrirla creaba una ventana
        // de más (un `AXDialog` de 280×168 fuera de la pantalla).
        VStack(alignment: .leading, spacing: 14) {
            Picker("", selection: Binding(get: { vm.filtro }, set: { vm.filtro = $0 })) {
                ForEach(vm.filtrosVisibles()) { f in
                    Text("\(f.etiqueta)  \(vm.count(f))").tag(f)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            tabla
                .overlay { if filas.isEmpty { vacio } }
                .tablaEnTarjetaMac()
                .frame(maxHeight: AltoTablaMac.para(filas: filas.count + dias.count, alto: max(estado.altoDeFila, Letra.pt(40))))
            Spacer(minLength: 0)
        }
        .margenPantallaMac()
        .sheet(isPresented: Binding(
            get: { estado.pidiendoAlta },
            set: { estado.pidiendoAlta = $0 }
        )) {
            NuevaNotaMac(vm: vm, autor: sesion?.perfil.firma ?? "")
        }
    }

    /// **A menos ancho la tabla suelta Quién**, que ya está en el inspector
    /// (handoff 9). `Table` no encoge sus columnas por debajo de su ancho
    /// ideal: sin esto Monto y Quién se salían por la derecha.
    private static var anchoCompleto: CGFloat { (70 + 124 + 300 + 50 + 84 + 130 + 70 + 7 * 17 + 24) * Letra.escala }

    private var tabla: some View {
        ViewThatFits(in: .horizontal) {
            tabla(estrecha: false)
                .frame(minWidth: 0, idealWidth: Self.anchoCompleto, maxWidth: .infinity, maxHeight: .infinity)
            tabla(estrecha: true)
        }
    }

    private func tabla(estrecha: Bool) -> some View {
        Table(of: Apunte.self, selection: $seleccion) {
            TableColumn(L.t("Hora", "Time")) { a in
                Text(a.hora)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(height: max(estado.altoDeFila, Letra.pt(40)))
            }
            .anchoTamio(min: 60, ideal: 70, max: 90)

            TableColumn(L.t("Acción", "Action")) { a in
                PildoraMac(texto: a.accion.0, tono: a.accion.1)
            }
            .anchoTamio(min: 100, ideal: 124, max: 170)

            TableColumn(L.t("Qué pasó", "What happened")) { a in
                Text(a.resumen)
                    .font(.sistema(size: 14, weight: .semibold))
                    .lineLimit(1)
                    .help(a.texto)
            }
            // `Table` no baja del ancho ideal: con 260, a 1280 el Monto se salía
            // por la derecha. Lo que sobre se lo queda esta columna igual.
            .anchoTamio(min: 160, ideal: estrecha ? 164 : 300)

            TableColumn(L.t("Folio", "Folio")) { a in
                Text(folioPartido(a.folio, estrecha)).monospacedDigit()
                    .foregroundStyle(a.folio == nil ? .secondary : .primary)
                    .font(.sistema(size: (a.folio?.count ?? 0) > 8 ? 12 : 13))
                    .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    .help(a.folio ?? "")
            }
            .anchoTamio(min: 40, ideal: estrecha ? 66 : 100, max: 120)

            TableColumn(L.t("Monto", "Amount")) { a in
                Text(a.montoCorto ?? "—").monospacedDigit()
                    .foregroundStyle(a.montoCorto == nil ? .secondary : .primary)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .anchoTamio(min: 64, ideal: 84, max: 110)

            if !estrecha {
                TableColumn(L.t("Quién", "Who")) { a in
                    Text(a.autor.isEmpty ? "—" : a.autor)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .anchoTamio(min: 90, ideal: 130, max: 220)
                // C19. Los de antes y los del web no lo guardan.
                TableColumn(L.t("Aparato", "Device")) { a in
                    Text(a.dispositivo ?? "—").foregroundStyle(.secondary).lineLimit(1)
                }
                .anchoTamio(min: 56, ideal: 70, max: 100)
            }
        } rows: {
            ForEach(dias) { d in
                Section(d.titulo) {
                    ForEach(d.apuntes) { TableRow($0) }
                }
            }
        }
        // **Sin rayas alternas**: las pinta en todo el alto, también donde no
        // hay datos.
        .tableStyle(.inset)
        .alternatingRowBackgrounds(.disabled)
    }

    /// Con «Todo» puesto no hay filtro que quitar: decía «Nada con este
    /// filtro» en un registro vacío (QA, 12-oct). Las mismas dos frases que el
    /// iPhone.
    private var vacio: some View {
        let sinFiltro = vm.filtro == .todo
        return VStack(spacing: 5) {
            Text(sinFiltro ? L.t("Todavía no hay apuntes", "No entries yet")
                           : L.t("Nada con este filtro", "Nothing with this filter"))
                .font(.sistema(size: 13, weight: .semibold))
            Text(sinFiltro
                 ? L.t("Aquí se va anotando solo lo que se hace en la app.",
                       "What gets done in the app is logged here on its own.")
                 : L.t("Cambia el filtro de arriba para ver el resto del registro.",
                       "Change the filter above to see the rest of the log."))
                .font(.sistema(size: 12))
                .foregroundStyle(.secondary)
        }
        .padding(.top, 30)
    }
}

extension Apunte {
    /// La acción en una o dos palabras, con su tono (8m): rojo lo que hizo
    /// desaparecer dinero o no cuadró, verde lo que cerró un paso.
    var accion: (String, TonoMac) {
        switch tipo {
        case .movEliminado:    return (L.t("Eliminado", "Deleted"), .neg)
        case .traspasoEliminado: return (L.t("Traspaso eliminado", "Transfer deleted"), .neu)
        case .noEntroDescartado: return (L.t("No entró", "Didn’t go in"), .neu)
        case .recurrenteSaltado: return (L.t("Mes sin registrar", "Month skipped"), .neu)
        case .presupuestoReabierto: return (L.t("Presupuesto reabierto", "Budget reopened"), .neu)
        case .mesCerrado, .mesFirmado, .mesDevuelto, .mesReabierto, .mesVueltoACerrar, .mesUnaFirma:
            return (estiloDelCierre.capsula, estiloDelCierre.pide ? .aviso : .ok)
        case .descuadre:       return (L.t("No cuadró", "Didn't match"), .neg)
        case .corteEntregado:  return (L.t("Salió de caja", "Left the cash box"), .neu)
        case .corteDepositado: return (L.t("Depositado", "Deposited"), .ok)
        case .segundaFirma:    return (L.t("Segunda firma", "Second signature"), .ok)
        case .estadoMiembro:   return (L.t("Cambio de estado", "Status change"), .neu)
        case .bajaMiembro:     return (L.t("Baja", "Removed"), .neu)
        case .cartaEmitida:    return (L.t("Carta emitida", "Letter issued"), .ok)
        case .actaCerrada:     return (L.t("Acta cerrada", "Minutes closed"), .ok)
        case .nota:            return (L.t("Nota", "Note"), .neu)
        }
    }

    /// Qué pasó, en corto: el folio y el monto ya van en sus columnas.
    var resumen: String {
        func d(_ k: String) -> String { (datos[k] ?? "").isEmpty ? "—" : datos[k]! }
        switch tipo {
        case .movEliminado:
            return L.t("Se eliminó «\(d("concepto"))»", "“\(d("concepto"))” was deleted")
        case .corteEntregado:
            let n = d("movimientos")
            return n == "1"
                ? L.t("El corte «\(d("corte"))» salió de caja con 1 movimiento",
                      "The “\(d("corte"))” batch left the cash box with 1 transaction")
                : L.t("El corte «\(d("corte"))» salió de caja con \(n) movimientos",
                      "The “\(d("corte"))” batch left the cash box with \(n) transactions")
        case .segundaFirma:
            return L.t("Segunda firma del corte «\(d("corte"))»", "Second signature of the “\(d("corte"))” batch")
        default:
            return texto
        }
    }

    /// «$12.50», sin la moneda cuando es la de siempre.
    var montoCorto: String? {
        guard let m = datos["monto"], !m.isEmpty else { return nil }
        return m.hasSuffix(" USD") ? String(m.dropLast(4)) : m
    }

    /// Para ordenar por la columna de área. Las notas al final: son lo que
    /// alguien escribió a mano, no lo que la app registró sola.
    var ordenDeArea: Int {
        if esNota { return 2 }
        return area == .tesoreria ? 0 : 1
    }
}

// MARK: - Escribir una nota

/// La única cosa que se puede AÑADIR a un registro de auditoría: una nota
/// humana. Lo demás lo escribe la app sola y no se toca.
struct NuevaNotaMac: View {
    let vm: RegistroViewModel
    let autor: String

    @Environment(\.dismiss) private var cerrar
    @State private var texto = ""
    /// «Todos» de entrada, como el web y el iPhone: con Tesorería puesta, la
    /// secretaria que no la cambiaba escribía una nota que su propio registro
    /// escondía (QA, 12-oct).
    @State private var area: ApunteArea = .general
    @State private var guardando = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L.t("Nueva nota", "New note"))
                .font(.sistema(size: 17, weight: .bold))

            Text(L.t("Queda en el registro con tu nombre y la hora. No se puede borrar.",
                     "It stays in the log with your name and the time. It can't be deleted."))
                .font(.sistema(size: 12.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Picker(L.t("Quién la ve", "Who sees it"), selection: $area) {
                ForEach(vm.areasDeNota, id: \.self) { a in
                    Text(a == .general ? L.t("Todos", "Everyone") : a.etiqueta).tag(a)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            // **`TextField` de varias líneas y no `TextEditor`.**
            //
            // Con `TextEditor`, abrir esta hoja creaba una ventana de más —un
            // `AXDialog` de 280×168, transparente y fuera de la pantalla— que
            // ninguna otra hoja creaba. Es el único sitio de la app que lo
            // usaba; las demás escriben párrafos con `TextField(axis:)`, que es
            // lo que hace `FilaArea`. Medido: con el cambio, `count of windows`
            // deja de subir.
            TextField("", text: $texto, axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .font(.sistema(size: 13))
                .lineLimit(5...9)

            HStack {
                Spacer()
                Button(L.t("Cancelar", "Cancel")) { cerrar() }
                    .keyboardShortcut(.cancelAction)
                Button {
                    guardando = true
                    Task {
                        await vm.escribirNota(
                            texto: texto.trimmingCharacters(in: .whitespacesAndNewlines),
                            area: area, autor: autor)
                        cerrar()
                    }
                } label: {
                    Text(L.t("Anotar", "Add")).etiquetaSobreRelleno()
                }
                .buttonStyle(.borderedProminent)
                .tint(Paleta.brand)
                .disabled(guardando || texto.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: Letra.pt(420))
    }
}
