import SwiftUI

/// **Agenda, según el handoff 9 (8l)**: el mes entero en una tarjeta que
/// llena la ventana, con los días de los meses vecinos en gris, hoy en un
/// círculo verde y el día elegido con su aro. Cada actividad es una cápsula
/// naranja mientras está sin hacer y verde cuando ya se hizo; al pulsarla
/// llena el inspector, que es donde se marca como hecha.
struct PantallaAgenda: View {
    let vm: AgendaViewModel
    /// La actividad que se mira en el inspector.
    @Binding var seleccion: String?

    /// **El testigo de la hoja no es `@State` de esta vista.** Lo dispara la
    /// orden del menú Archivo, que es una escena hermana de la ventana y no
    /// alcanza el estado privado de una vista — ver `EstadoVentana`.
    @Environment(EstadoVentana.self) private var estado

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            cabecera
            rejilla
        }
        .padding(.leading, 22).padding(.trailing, 20).padding(.top, 6).padding(.bottom, 20)
        .background(Color.suelo)
        .sheet(isPresented: Binding(
            get: { estado.pidiendoAlta },
            set: { estado.pidiendoAlta = $0 }
        )) {
            NuevaActividad(mesActual: vm.mesActual,
                           diaInicial: vm.diaSeleccionado,
                           proximoId: vm.proximoId) { ev in
                Task {
                    await vm.añadir(ev)
                    // Que salga hacia el servidor ya, por lo mismo que la
                    // captura rápida y el borrado: en el Mac la app no se va al
                    // fondo, así que la vuelta de "volver al frente" no llega y
                    // el alta se quedaría en la cola hasta el próximo arranque.
                    await MotorSincronizacion.compartido.sincronizar()
                }
            }
        }
    }

    // MARK: - Mes y navegación

    private var cabecera: some View {
        HStack(spacing: 12) {
            // **Asíncronos**: cambiar de mes vuelve a pedir sus eventos, no
            // solo mueve la fecha.
            HStack(spacing: 2) {
                Button { Task { await vm.irAlMesAnterior() } } label: {
                    Image(systemName: "chevron.left").frame(width: Letra.pt(24), height: Letra.pt(24))
                }
                Button(L.t("Hoy", "Today")) { Task { await vm.irAHoy() } }
                    .font(.sistema(size: 13, weight: .semibold))
                    .padding(.horizontal, 6)
                Button { Task { await vm.irAlMesSiguiente() } } label: {
                    Image(systemName: "chevron.right").frame(width: Letra.pt(24), height: Letra.pt(24))
                }
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 4)
            .frame(height: Letra.pt(32))
            .tarjetaMac(9)
            Text(vm.etiquetaMes)
                .font(.sistema(size: 22, weight: .bold))
            Spacer(minLength: 0)
            if vm.pendientesMes > 0 {
                PildoraMac(texto: L.t("\(vm.pendientesMes) sin hacer", "\(vm.pendientesMes) not done"),
                           tono: .aviso)
            }
            // El alta nace en el día elegido, que es el que lleva el aro.
            Button {
                estado.pidiendoAlta = true
            } label: {
                Label(L.t("Nueva actividad", "New activity"), systemImage: "plus").etiquetaSobreRelleno()
            }
            .buttonStyle(.borderedProminent)
            .tint(Paleta.brand)
            .help(L.t("En el día \(vm.diaSeleccionado)", "On day \(vm.diaSeleccionado)"))
        }
    }

    // MARK: - La rejilla

    /// Una casilla: un día del mes o uno de los vecinos, en gris.
    private struct Casilla: Identifiable {
        let id: Int
        let numero: Int
        let delMes: Bool
    }

    /// El mes con los días del anterior delante y del siguiente detrás, hasta
    /// cerrar la última semana.
    private var casillas: [Casilla] {
        let cal = Calendar.current
        let antes = vm.primerDiaOffset
        let anterior = cal.date(byAdding: .month, value: -1, to: vm.mesActual) ?? vm.mesActual
        let diasAnterior = cal.range(of: .day, in: .month, for: anterior)?.count ?? 30
        var c = (0..<antes).map { Casilla(id: -100 - $0, numero: diasAnterior - antes + 1 + $0, delMes: false) }
        c += (1...max(1, vm.diasEnMes)).map { Casilla(id: $0, numero: $0, delMes: true) }
        var n = 1
        while c.count % 7 != 0 { c.append(Casilla(id: 100 + n, numero: n, delMes: false)); n += 1 }
        return c
    }

    private var rejilla: some View {
        let semanas = stride(from: 0, to: casillas.count, by: 7).map { Array(casillas[$0..<min($0 + 7, casillas.count)]) }
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(Array(nombresDeDia.enumerated()), id: \.offset) { _, n in
                    Text(n)
                        .font(.sistema(size: 11, weight: .bold)).kerning(0.4)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12)
                }
            }
            .frame(height: Letra.pt(30))
            .overlay(alignment: .bottom) { Divider() }
            ForEach(Array(semanas.enumerated()), id: \.offset) { i, semana in
                HStack(spacing: 0) {
                    ForEach(Array(semana.enumerated()), id: \.element.id) { j, c in
                        casilla(c)
                            .overlay(alignment: .trailing) {
                                if j < 6 { Rectangle().fill(Color.primary.opacity(0.07)).frame(width: 1) }
                            }
                    }
                }
                .frame(maxHeight: .infinity)
                .overlay(alignment: .bottom) {
                    if i < semanas.count - 1 { Rectangle().fill(Color.primary.opacity(0.07)).frame(height: 1) }
                }
            }
        }
        .frame(maxHeight: .infinity)
        .tarjetaMac(16)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    /// Los siete rótulos del sistema, de domingo a sábado: la rejilla empieza
    /// en domingo (`primerDiaOffset`), así que los rótulos también.
    private var nombresDeDia: [String] {
        let f = DateFormatter()
        f.locale = L.locale
        let simbolos = f.shortStandaloneWeekdaySymbols ?? ["S", "M", "T", "W", "T", "F", "S"]
        return simbolos.map { $0.uppercased().replacingOccurrences(of: ".", with: "") }
    }

    @ViewBuilder
    private func casilla(_ c: Casilla) -> some View {
        if c.delMes {
            let dia = c.numero
            let esHoy = vm.diaHoy == dia
            let elegido = vm.diaSeleccionado == dia
            let eventos = vm.eventos(dia: dia)
            VStack(alignment: .leading, spacing: 6) {
                Text("\(dia)")
                    .font(.sistema(size: 13, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(esHoy ? Paleta.sobreRelleno : .primary)
                    .frame(minWidth: Letra.pt(24), minHeight: Letra.pt(24))
                    .background(esHoy ? Paleta.brand : .clear, in: Circle())
                ForEach(eventos.prefix(3)) { e in capsula(e, dia: dia) }
                // **No se recorta en silencio.**
                if eventos.count > 3 {
                    Text(L.t("+\(eventos.count - 3) más", "+\(eventos.count - 3) more"))
                        .font(.sistema(size: 11)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(elegido ? Paleta.brand.opacity(0.06) : Color.clear)
            .overlay {
                if elegido { Rectangle().strokeBorder(Paleta.brand, lineWidth: 2) }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                vm.diaSeleccionado = dia
                seleccion = eventos.first?.id
            }
        } else {
            Text("\(c.numero)")
                .font(.sistema(size: 13, weight: .semibold)).monospacedDigit()
                .foregroundStyle(.tertiary)
                .frame(minWidth: Letra.pt(24), minHeight: Letra.pt(24))
                .padding(.horizontal, 10).padding(.vertical, 8)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(Color.primary.opacity(0.03))
        }
    }

    /// Naranja mientras está sin hacer, verde cuando ya se hizo (8l).
    private func capsula(_ e: EventoAgenda, dia: Int) -> some View {
        let tono: TonoMac = e.completado ? .ok : .aviso
        return Button {
            vm.diaSeleccionado = dia
            seleccion = e.id
        } label: {
            HStack(spacing: 6) {
                Circle().fill(tono.tinta).frame(width: Letra.pt(6), height: Letra.pt(6))
                Text(e.titulo).lineLimit(1)
            }
            .font(.sistema(size: 12, weight: .semibold))
            .foregroundStyle(tono.tinta)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(tono.relleno, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay {
                if seleccion == e.id {
                    RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(tono.tinta, lineWidth: 1)
                }
            }
        }
        .buttonStyle(.plain)
    }
}
