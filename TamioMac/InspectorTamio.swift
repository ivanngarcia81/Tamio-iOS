import SwiftUI
import AppKit

/// **El panel de la derecha.**
///
/// La maqueta tiene una regla sobre él que conviene no perder: *los campos y
/// el historial solo salen cuando hay algo que enseñar*. Una ficha con los
/// rótulos puestos y los valores en blanco parece que no cargó.
/// **Lo que el inspector tiene delante.**
///
/// Empezó siendo un `Movimiento?` y dejó de valer en cuanto entró el Registro:
/// cada pantalla enseña una ficha distinta, y encadenar opcionales —uno por
/// tipo— deja estados imposibles, como dos fichas a la vez. Un enum solo puede
/// ser una cosa.
enum FichaInspector {
    case nada
    case movimiento(Movimiento)
    /// Un gasto o ingreso fijo que se repite cada mes (Mac 2).
    case serie(MovimientoRecurrente)
    case apunte(Apunte)
    case servicio(Servicio)
    case aportante(Aportante, anio: Int)
    case miembro(Miembro)
    case corte(Corte)
    /// El fondo elegido en Tesorería › Fondos (F4 nota 7). nil es el General.
    case fondo(String?, abrir: () -> Void, traspaso: (() -> Void)?)
    /// C14: lo que llegó con su mes ya cerrado.
    case noEntro(Revision)
    /// Para las pantallas que no eligen una fila sino que resumen lo que hay
    /// delante: Inicio, Cartas, Informes y Servicios. El handoff les da a las
    /// cuatro su propio contenido de inspector.
    case resumen(Resumen)

    struct Resumen {
        let antetitulo: String
        let titulo: String
        let subtitulo: String
        let campos: [(String, String)]
        /// La cápsula de estado debajo (8h–8m).
        var estado: String? = nil
        var tono: TonoMac = .ok
        /// Tinta propia de algún valor, por su rótulo. «Falta» ya sale en
        /// naranja y «—» en gris sin decirlo.
        var tintas: [String: Color] = [:]
        /// Una segunda tarjeta con su título: FIRMAS, LO QUE SE GUARDÓ.
        var titulo2: String? = nil
        var campos2: [(String, String)] = []
        var nota: String? = nil
        var acciones: [AccionInspector] = []
    }
}

/// Un botón del inspector. El primero `principal` va en verde; uno apagado
/// dice por qué en su `ayuda`.
struct AccionInspector: Identifiable {
    let titulo: String
    var principal = false
    var activa = true
    var ayuda: String? = nil
    let hacer: () -> Void
    var id: String { titulo }
}

struct InspectorTamio: View {
    let seccion: SeccionMac
    let ficha: FichaInspector
    /// La línea del banco de cada movimiento, para el logo de Plaid.
    @State private var marcas = MarcasBancoMac.compartido
    @State private var candado = CandadoDeMeses.compartido

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                switch ficha {
                case .movimiento(let m): fichaMovimiento(m)
                case .serie(let r):      FichaSerieMac(r: r).id(r.id)
                case .apunte(let a):     fichaApunte(a)
                case .servicio(let s):   fichaServicio(s)
                case .aportante(let a, let anio): fichaAportante(a, anio: anio)
                case .miembro(let m):    fichaMiembro(m)
                case .corte(let c):      fichaCorte(c)
                case .resumen(let r):    fichaResumen(r)
                case .fondo(let id, let abrir, let traspaso):
                    FichaFondoInspectorMac(fondoId: id, abrir: abrir, traspaso: traspaso)
                case .noEntro(let r):    FichaNoEntroMac(asunto: r).id(r.id)
                case .nada:              vacio
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
        }
        .inspectorColumnWidth(min: 260, ideal: 312, max: 420)
    }

    // MARK: - Con algo seleccionado

    @ViewBuilder
    private func fichaMovimiento(_ m: Movimiento) -> some View {
        // **La cabecera del handoff 9 (8a/8b)**: qué es y su folio, la cifra
        // grande, de qué y cuándo, y el estado en su cápsula.
        Text((m.esIngreso ? L.t("INGRESO", "INCOME") : L.t("GASTO", "EXPENSE"))
             + " · " + L.t("FOLIO", "FOLIO") + " \(m.folio)")
            .font(.sistema(size: 11, weight: .bold))
            .kerning(0.55)
            .foregroundStyle(.secondary)

        HStack(spacing: 10) {
            // **El logo del comercio, como en la ficha del iPad**: solo cuando
            // la línea emparejada lo trae; sin él la cabecera queda como era.
            if let l = marcas.vistos[m.id], !l.pendiente, l.logoUrl != nil {
                BancoIcono(linea: l, tamano: 36)
            }
            Text(Money.firmado(m.monto, ingreso: m.esIngreso))
                .font(.sistema(size: 30, weight: .heavy))
                .kerning(-0.8)
                .monospacedDigit()
                .foregroundStyle(Money.color(ingreso: m.esIngreso))
        }
        .padding(.top, 3)

        // En la lengua de la app, como la tabla: se guarda la clave
        // («diezmo»), y aquí salía tal cual con la app en inglés (24-sep).
        Text("\(Catalogos.etiquetaDeCategoria(m.categoria)) · "
             + L.formateador(L.t("EEEE d MMM yyyy", "EEEE, MMM d, yyyy")).string(from: m.fecha)
             + (m.hora.isEmpty ? "" : ", \(m.hora)"))
            .font(.sistema(size: 13))
            .foregroundStyle(.secondary)
            .padding(.top, 3)

        PildoraMac(texto: EstadoFila(m).texto, tono: EstadoFila(m).tono)
            .padding(.top, 8)
        if candado.bloqueado(m.fecha) { FranjaMesCerradoMac(periodo: CandadoDeMeses.periodo(m.fecha)).padding(.top, 14) }
        BotonesMovimientoMac(m: m).padding(.top, 14)

        // Los datos que no dice la cabecera.
        VStack(spacing: 0) {
            campo(L.t("Método", "Method"), Catalogos.etiquetaDeMetodo(m.metodo))
            campo(m.esIngreso ? L.t("Aportante", "Contributor")
                              : L.t("Beneficiario", "Payee"),
                  ((m.esIngreso ? m.persona : m.pagadoA) ?? "").isEmpty ? "—"
                      : ((m.esIngreso ? m.persona : m.pagadoA) ?? ""))
            campo(L.t("Registró", "Recorded by"), m.registradoPor, ultimo: true)
        }
        .tarjetaMac(14)
        .padding(.top, 14)

        // F3 nota 5: el fondo, debajo de lo de arriba, y se cambia aquí mismo.
        FondoInspectorMac(m: m).padding(.top, 10)
        ComprobanteInspectorMac(m: m).padding(.top, 18)

        // M4: con qué línea del banco casa, o que todavía no llega.
        VistoEnBancoMac(id: m.id).padding(.top, 14)

        if let nota = m.nota, !nota.trimmingCharacters(in: .whitespaces).isEmpty {
            Text(L.t("NOTA", "NOTE"))
                .font(.sistema(size: 11, weight: .bold))
                .kerning(0.55)
                .foregroundStyle(.secondary)
                .padding(.top, 18)
            Text(nota)
                .font(.sistema(size: 12.5))
                .padding(.top, 6)
        }

        // **El historial, el mismo del iPhone y el iPad.** Leía `m.auditoria`,
        // que no se guarda en ningún sitio, y con `if !isEmpty` la sección no
        // salía nunca.
        HistorialMovimientoMac(m: m).padding(.top, 18)

        // «Aprobar» de la maqueta sigue sin ponerse: mueve el estado de revisión
        // y su sitio es Por revisar. El papel de un gasto sí: el comprobante de
        // donativo entregado (Iván, 2-nov), con la hoja compartida de `PiezasPDF`.
        if m.tipo == .gasto { BotonDonativoMac(m: m).padding(.top, 18) }
    }

    private func campo(_ rotulo: String, _ valor: String,
                       tinta: Color? = nil, importe: Bool = false, ultimo: Bool = false) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                // El rótulo entero en una línea («Fecha de membresía»); el
                // valor es el que se parte si no cabe. Con un importe es al
                // revés: «$1,280.0 / 0» no se lee, y cede el rótulo.
                Text(rotulo)
                    .font(.sistema(size: 13))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(importe ? 0.85 : 1)
                    .frame(minWidth: importe ? nil : Letra.pt(104), maxWidth: importe ? .infinity : nil, alignment: .leading)
                    .fixedSize(horizontal: !importe, vertical: true)
                    .help(importe ? rotulo : "")
                Text(valor)
                    .font(.sistema(size: 13, weight: .semibold))
                    .foregroundStyle(tinta ?? .primary)
                    .multilineTextAlignment(.trailing)
                    .fixedSize(horizontal: importe, vertical: false)
                    .frame(maxWidth: importe ? nil : .infinity, alignment: .trailing)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            if !ultimo { Divider().padding(.horizontal, 14) }
        }
    }

    // MARK: - Un apunte del registro

    @ViewBuilder
    private func fichaApunte(_ a: Apunte) -> some View {
        // La cabecera del 8m: de qué área y qué folio, qué pasó, cuándo y
        // quién, y la acción en su cápsula (la alerta, si la hay).
        let antetitulo = (a.esNota ? L.t("NOTA", "NOTE") : a.area.etiqueta.uppercased())
            + (a.folio.map { " · " + L.t("FOLIO", "FOLIO") + " \($0)" } ?? "")
        let cuando = L.formateador(L.t("EEEE d MMM yyyy, H:mm", "EEEE, MMM d, yyyy, h:mm a")).string(from: a.creadoEn)
        encabezado(antetitulo, a.resumen, a.tipo.etiquetaAlerta ?? a.accion.0,
                   detalle: [cuando, a.autor].filter { !$0.isEmpty }.joined(separator: " · "),
                   tono: a.accion.1)

        VStack(spacing: 0) {
            campo(L.t("Quién", "Who"), a.autor.isEmpty ? "—" : a.autor)
            campo(L.t("Área", "Area"), a.area.etiqueta, ultimo: a.folio == nil)
            if let folio = a.folio {
                campo(L.t("Folio", "Folio"), folio, ultimo: true)
            }
        }
        .tarjetaMac(14)
        .padding(.top, 14)

        // **Las piezas, y no por capricho.** `texto` compone la frase a partir
        // de `datos`, y si una clave falta la frase sale con un guión. Cuando
        // alguien viene a auditar y la frase no cuadra, esto es lo único que
        // dice qué se guardó de verdad.
        let guardado = a.guardadoLegible
        if !guardado.isEmpty {
            Text(L.t("LO QUE SE GUARDÓ", "WHAT WAS SAVED"))
                .font(.sistema(size: 11, weight: .bold))
                .kerning(0.55)
                .foregroundStyle(.secondary)
                .padding(.top, 18)
            VStack(spacing: 0) {
                ForEach(Array(guardado.enumerated()), id: \.offset) { i, f in
                    campo(f.etiqueta, f.valor, ultimo: i == guardado.count - 1)
                }
            }
            .tarjetaMac(14)
            .padding(.top, 8)
        }

        // Lo que decía el pie de la tabla, aquí donde se mira un apunte.
        Text(L.t("Copia congelada: conserva el nombre y el folio como estaban, aunque el registro ya no exista. No se puede editar ni borrar.",
                 "Frozen copy: it keeps the name and folio as they were, even if the record no longer exists. It can't be edited or deleted."))
            .font(.sistema(size: 12.5))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 14)

        Button {
            let ref = [antetitulo, a.texto, cuando, a.autor].filter { !$0.isEmpty }.joined(separator: " · ")
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(ref, forType: .string)
        } label: {
            Text(L.t("Copiar referencia", "Copy reference")).frame(maxWidth: .infinity)
        }
        .controlTamio(.large)
        .buttonStyle(.bordered)
        .padding(.top, 18)
    }

    // MARK: - Un servicio

    /// **Aquí es donde el Mac le gana al iPad.** En el teléfono el detalle de
    /// un culto vive en otra pantalla a la que hay que entrar y de la que hay
    /// que salir; aquí está al lado de la tabla, y se puede recorrer la lista
    /// con las flechas viendo la ficha cambiar. Comparar dos domingos deja de
    /// ser ir y volver.
    @ViewBuilder
    private func fichaServicio(_ s: Servicio) -> some View {
        Text(L.t("CULTO", "SERVICE"))
            .font(.sistema(size: 11, weight: .bold))
            .kerning(0.55)
            .foregroundStyle(.secondary)
        Text(s.titulo)
            .font(.sistema(size: 19, weight: .bold))
            .padding(.top, 5)
        Text(s.fechaLegible)
            .font(.sistema(size: 12.5))
            .foregroundStyle(.secondary)
            .padding(.top, 2)

        VStack(spacing: 0) {
            campo(L.t("Dirige", "Led by"), s.dirige.isEmpty ? "—" : s.dirige)
            campo(L.t("Predica", "Preacher"), s.predica.isEmpty ? "—" : s.predica)
            campo(L.t("Texto", "Scripture"),
                  s.textoBiblico.isEmpty ? "—" : s.textoBiblico, ultimo: true)
        }
        .tarjetaMac(14)
        .padding(.top, 14)

        if !s.tituloMensaje.isEmpty {
            Text(L.t("MENSAJE", "MESSAGE"))
                .font(.sistema(size: 11, weight: .bold))
                .kerning(0.55)
                .foregroundStyle(.secondary)
                .padding(.top, 18)
            Text(s.tituloMensaje)
                .font(.sistema(size: 14, weight: .semibold))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 5)
            if !s.resumenMensaje.isEmpty {
                Text(s.resumenMensaje)
                    .font(.sistema(size: 12.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4)
            }
        }

        // **El desglose, no solo el total.** La tabla enseña la suma porque es
        // lo que se compara entre domingos; lo que dice si la iglesia está
        // creciendo o envejeciendo es el reparto, y eso vive aquí.
        if s.totalAsistencia > 0 {
            Text(L.t("ASISTENCIA", "ATTENDANCE"))
                .font(.sistema(size: 11, weight: .bold))
                .kerning(0.55)
                .foregroundStyle(.secondary)
                .padding(.top, 18)
            VStack(spacing: 0) {
                campo(L.t("Niños", "Children"), "\(s.ninos)")
                campo(L.t("Jóvenes", "Youth"), "\(s.jovenes)")
                campo(L.t("Adultos", "Adults"), "\(s.adultos)")
                campo(L.t("Total", "Total"), "\(s.totalAsistencia)",
                      tinta: Paleta.brand, ultimo: true)
            }
            .tarjetaMac(14)
            .padding(.top, 8)
        }

        if !s.visitantes.isEmpty {
            Text(L.t("VISITANTES", "VISITORS"))
                .font(.sistema(size: 11, weight: .bold))
                .kerning(0.55)
                .foregroundStyle(.secondary)
                .padding(.top, 18)
            ForEach(s.visitantes) { v in
                HStack(spacing: 8) {
                    Text(v.nombre).font(.sistema(size: 12.5))
                    // Quien viene por primera vez es a quien hay que llamar
                    // esta semana. Se marca.
                    if v.primeraVisita {
                        Text(L.t("Primera visita", "First visit"))
                            .font(.sistema(size: 10, weight: .bold))
                            .foregroundStyle(Paleta.brand)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(Paleta.brandFill,
                                        in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                    }
                    Spacer(minLength: 0)
                }
                .padding(.top, 6)
            }
        }

        if !s.puestos.isEmpty {
            Text(L.t("EQUIPO", "TEAM"))
                .font(.sistema(size: 11, weight: .bold))
                .kerning(0.55)
                .foregroundStyle(.secondary)
                .padding(.top, 18)
            VStack(spacing: 0) {
                ForEach(Array(s.puestos.enumerated()), id: \.element.id) { i, p in
                    campo(p.etiqueta, p.asignado ? p.nombre : L.t("Sin asignar", "Unassigned"),
                          tinta: p.asignado ? nil : Paleta.aviso,
                          ultimo: i == s.puestos.count - 1)
                }
            }
            .tarjetaMac(14)
            .padding(.top, 8)
        }

        if !s.orden.isEmpty {
            Text(L.t("ORDEN DEL CULTO", "ORDER OF SERVICE"))
                .font(.sistema(size: 11, weight: .bold))
                .kerning(0.55)
                .foregroundStyle(.secondary)
                .padding(.top, 18)
            ForEach(s.orden.sorted { $0.posicion < $1.posicion }) { p in
                HStack(alignment: .top, spacing: 10) {
                    Text(p.hora.isEmpty ? "—" : p.hora)
                        .font(.sistema(size: 11))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: Letra.pt(44), alignment: .leading)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(p.titulo).font(.sistema(size: 12, weight: .medium))
                        if !p.encargado.isEmpty {
                            Text(p.encargado)
                                .font(.sistema(size: 11))
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.top, 8)
            }
        }
    }

    // MARK: - Un aportante

    @ViewBuilder
    private func fichaAportante(_ a: Aportante, anio: Int) -> some View {
        let t = a.total(anio: anio)
        encabezado(L.t("APORTANTE", "CONTRIBUTOR"), a.nombre, a.estado.etiqueta,
                   detalle: a.frecuencia.etiqueta + " · "
                       + (t > 0 ? L.t("\(Money.fmt(t)) en \(String(anio))", "\(Money.fmt(t)) in \(String(anio))")
                                : L.t("sin aportes en \(String(anio))", "no gifts in \(String(anio))")))

        VStack(spacing: 0) {
            campo(L.t("Acumulado \(anio)", "\(anio) total"), Money.fmt(a.total(anio: anio)),
                  tinta: Paleta.brand)
            campo(L.t("Frecuencia", "Frequency"), a.frecuencia.etiqueta)
            campo(L.t("Último aporte", "Last gift"),
                  a.ultimoAporte.map { Fechas.cortaIglesia($0) } ?? "—")
            campo(L.t("Congrega desde", "Attending since"),
                  a.congregaDesde.isEmpty ? "—" : a.congregaDesde, ultimo: true)
        }
        .tarjetaMac(14)
        .padding(.top, 14)

        contacto(telefono: a.telefono, correo: a.correo, direccion: a.direccion)
    }

    // MARK: - Un miembro

    @ViewBuilder
    private func fichaMiembro(_ m: Miembro) -> some View {
        // 8g: debajo del nombre, lo que hay que ir a arreglar.
        encabezado(L.t("MIEMBRO", "MEMBER"), m.nombre, m.estado.etiqueta,
                   detalle: m.expedienteCompleto ? L.t("Expediente completo", "Complete file")
                                                 : L.t("Expediente incompleto", "Incomplete file"),
                   tono: TonoMac(m.estado.estadoVisual))

        VStack(spacing: 0) {
            campo(L.t("Cargo", "Role"), m.cargoLegible, tinta: m.cargos.isEmpty ? .secondary : nil)
            campo(L.t("Ministerio", "Ministry"), m.ministerioLegible,
                  tinta: m.ministerios.isEmpty ? .secondary : nil)
            campo(L.t("Asistencia", "Attendance"),
                  m.asistenciaResumen == nil ? L.t("Sin listas", "No lists")
                                             : "\(m.asistenciaPct)%",
                  tinta: m.asistenciaResumen == nil ? .secondary : m.tintaDeAsistencia)
            // Lo que falta, en naranja y dicho: «Falta», no un guion.
            campo(L.t("Ingresó", "Joined"),
                  m.fechaIngreso.isEmpty ? L.t("Falta", "Missing") : Fechas.diaLegible(m.fechaIngreso),
                  tinta: m.fechaIngreso.isEmpty ? Paleta.aviso : nil)
            campo(L.t("Bautizado", "Baptized"),
                  m.bautizadoAgua ? L.t("Sí", "Yes") : L.t("No", "No"), ultimo: true)
        }
        .tarjetaMac(14)
        .padding(.top, 14)

        contacto(telefono: m.telefono, correo: m.correo, direccion: m.direccion)
    }

    // MARK: - Un corte

    @ViewBuilder
    private func fichaCorte(_ c: Corte) -> some View {
        // La cabecera del handoff 9 (8e): qué es, la cifra grande, de dónde y
        // el estado en su cápsula.
        Text(L.t("CORTE", "BATCH") + (c.titulo.isEmpty ? "" : " · \(c.titulo.uppercased())"))
            .font(.sistema(size: 11, weight: .bold))
            .kerning(0.55)
            .foregroundStyle(.secondary)
            .lineLimit(1)
        Text(Money.fmt(c.suma))
            .font(.sistema(size: 30, weight: .heavy))
            .kerning(-0.8)
            .monospacedDigit()
            .padding(.top, 3)
        Text([c.registro.cuenta, c.registro.fecha.isEmpty ? "" : Fechas.diaLegible(c.registro.fecha)]
                .filter { !$0.isEmpty }.joined(separator: " · "))
            .font(.sistema(size: 13))
            .foregroundStyle(.secondary)
            .padding(.top, 3)
        PildoraMac(texto: c.pastilla.0, tono: c.pastilla.1 == Paleta.aviso ? .aviso : .ok)
            .padding(.top, 8)

        // C12c: uno abierto no, aunque lleve su fecha: se deposita en el mes que sigue.
        let mesDelDeposito = String(FechasCierre.dia(c.registro.fecha).prefix(7))
        if !c.sinDepositar, candado.bloqueado(periodo: mesDelDeposito) {
            FranjaMesCerradoMac(periodo: mesDelDeposito, caso: .corte).padding(.top, 14)
        }

        VStack(spacing: 0) {
            campo(L.t("Folios", "Folios"), c.rangoDeFolios)
            campo(L.t("Partidas", "Items"), "\(c.cuantosMovimientos)", ultimo: true)
        }
        .tarjetaMac(14)
        .padding(.top, 14)

        // 4a: antes de lo que lleva, para ver de un vistazo si el banco ya lo recibió.
        if let d = c.deposito { VistoEnBancoMac(id: d.id).padding(.top, 14) }

        // **Lo que hay dentro del corte, movimiento a movimiento.** Es lo que
        // se cuadra contra el talonario, y en el iPad hay que entrar a otra
        // pantalla para verlo.
        if !c.movimientos.isEmpty {
            Text(L.t("LO QUE LLEVA", "WHAT IT HOLDS"))
                .font(.sistema(size: 11, weight: .bold))
                .kerning(0.55)
                .foregroundStyle(.secondary)
                .padding(.top, 18)
            VStack(spacing: 0) {
                ForEach(Array(c.movimientos.enumerated()), id: \.element.id) { i, m in
                    campo("\(m.folio) · \(Catalogos.etiquetaDeCategoria(m.categoria))", Money.fmt(m.monto),
                          importe: true, ultimo: i == c.movimientos.count - 1)
                }
            }
            .tarjetaMac(14)
            .padding(.top, 8)
        }
    }

    // MARK: - Un resumen de pantalla

    @ViewBuilder
    private func fichaResumen(_ r: FichaInspector.Resumen) -> some View {
        encabezado(r.antetitulo, r.titulo, r.estado, detalle: r.subtitulo, tono: r.tono)
        if !r.campos.isEmpty {
            tarjetaDeCampos(r.campos, tintas: r.tintas).padding(.top, 14)
        }
        if let t = r.titulo2, !r.campos2.isEmpty {
            Text(t)
                .font(.sistema(size: 11, weight: .bold))
                .kerning(0.55)
                .foregroundStyle(.secondary)
                .padding(.top, 18)
            tarjetaDeCampos(r.campos2, tintas: r.tintas).padding(.top, 8)
        }
        if let n = r.nota {
            Text(n)
                .font(.sistema(size: 12.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 14)
        }
        if !r.acciones.isEmpty {
            VStack(spacing: 8) {
                ForEach(r.acciones) { a in
                    Button(action: a.hacer) {
                        Text(a.titulo)
                            .frame(maxWidth: .infinity)
                            .modifier(EtiquetaPrincipal(activa: a.principal && a.activa))
                    }
                    .controlTamio(.large)
                    .modifier(TintePrincipal(principal: a.principal && a.activa))
                    .disabled(!a.activa)
                    .help(a.ayuda ?? "")
                }
            }
            .padding(.top, 18)
        }
    }

    private func tarjetaDeCampos(_ cs: [(String, String)], tintas: [String: Color]) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(cs.enumerated()), id: \.offset) { i, c in
                campo(c.0, c.1, tinta: tintas[c.0] ?? tintaPorValor(c.1), ultimo: i == cs.count - 1)
            }
        }
        .tarjetaMac(14)
    }

    /// Lo que falta, en naranja y dicho; lo que no hay, en gris.
    private func tintaPorValor(_ v: String) -> Color? {
        if v == L.t("Falta", "Missing") { return Paleta.aviso }
        if v == "—" || v == L.t("Pendiente", "Pending") || v == L.t("Sin hora", "No time")
            || v == L.t("Sin asignar", "Unassigned") || v == L.t("Sin listas", "No lists") { return .secondary }
        return nil
    }

    // MARK: - Piezas compartidas

    @ViewBuilder
    /// La cabecera del handoff 9: antetítulo, el nombre, de qué va y el estado
    /// en su cápsula.
    private func encabezado(_ antetitulo: String, _ nombre: String, _ estado: String?,
                            detalle: String = "", tono: TonoMac = .ok) -> some View {
        Text(antetitulo)
            .font(.sistema(size: 11, weight: .bold))
            .kerning(0.55)
            .foregroundStyle(.secondary)
        Text(nombre)
            .font(.sistema(size: 19, weight: .bold))
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 3)
        if !detalle.isEmpty {
            Text(detalle)
                .font(.sistema(size: 13))
                .foregroundStyle(.secondary)
                .padding(.top, 3)
        }
        if let estado {
            PildoraMac(texto: estado, tono: tono)
                .padding(.top, 8)
        }
    }

    /// **Solo si hay algo.** Un bloque de contacto con tres guiones ocupa el
    /// mismo sitio que uno con datos y no dice nada.
    @ViewBuilder
    private func contacto(telefono: String, correo: String, direccion: String) -> some View {
        let hay = ![telefono, correo, direccion]
            .allSatisfy { $0.trimmingCharacters(in: .whitespaces).isEmpty }
        if hay {
            Text(L.t("CONTACTO", "CONTACT"))
                .font(.sistema(size: 11, weight: .bold))
                .kerning(0.55)
                .foregroundStyle(.secondary)
                .padding(.top, 18)
            VStack(spacing: 0) {
                if !telefono.isEmpty { campo(L.t("Teléfono", "Phone"), telefono) }
                if !correo.isEmpty { campo(L.t("Correo", "Email"), correo) }
                if !direccion.isEmpty { campo(L.t("Dirección", "Address"), direccion) }
            }
            .tarjetaMac(14)
            .padding(.top, 8)
        }
    }

    // MARK: - Sin nada seleccionado

    @ViewBuilder
    private var vacio: some View {
        Text(antetitulo)
            .font(.sistema(size: 11, weight: .bold))
            .kerning(0.55)
            .foregroundStyle(.secondary)
        Text(L.t("Nada seleccionado", "Nothing selected"))
            .font(.sistema(size: 19, weight: .bold))
            .padding(.top, 5)
        Text(subtituloVacio)
            .font(.sistema(size: 12.5))
            .foregroundStyle(.secondary)
            .padding(.top, 2)
    }

    private var antetitulo: String {
        switch seccion {
        case .porRevisar: return L.t("BANDEJA", "TRAY")
        case .reportes:   return L.t("REPORTE", "REPORT")
        case .config:     return L.t("CONFIGURACIÓN", "SETTINGS")
        case .registro:   return L.t("REGISTRO", "LOG")
        case .servicios:  return L.t("SERVICIOS", "SERVICES")
        default:          return seccion.titulo.uppercased()
        }
    }

    private var subtituloVacio: String {
        switch seccion {
        case .config:
            return L.t("La configuración se edita en el panel de la izquierda",
                       "Settings are edited in the panel on the left")
        case .ingresos:
            return L.t("Elige un ingreso o un recurrente para ver su ficha.", "Pick an income entry or a recurring one to see its details.")
        case .gastos:
            return L.t("Elige un gasto o un recurrente para ver su ficha.", "Pick an expense or a recurring one to see its details.")
        case .registro, .servicios, .miembros, .membresia, .depositos:
            return L.t("Elige una fila para ver su ficha aquí",
                       "Pick a row to see its details here")
        case .porRevisar:
            return L.t("Nada espera una decisión", "Nothing needs a decision")
        default:
            return L.t("Esta pantalla todavía no alimenta el inspector",
                       "This screen does not feed the inspector yet")
        }
    }
}

/// El botón principal del inspector, verde y con la etiqueta legible encima.
private struct TintePrincipal: ViewModifier {
    let principal: Bool
    func body(content: Content) -> some View {
        if principal {
            content.buttonStyle(.borderedProminent).tint(Paleta.brand)
        } else {
            content.buttonStyle(.bordered)
        }
    }
}

private struct EtiquetaPrincipal: ViewModifier {
    let activa: Bool
    func body(content: Content) -> some View {
        if activa { content.etiquetaSobreRelleno() } else { content }
    }
}

/// El historial de un movimiento en el inspector: `Movimiento.historial`, con
/// el corte y la línea del banco leídos aquí, como hace la ficha del iPad.
private struct HistorialMovimientoMac: View {
    let m: Movimiento
    @State private var corte: OfflineDepositosRepository.CorteDeMovimiento?
    @State private var eventos: [EventoMovimiento] = []
    @State private var marcas = MarcasBancoMac.compartido
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(L.t("HISTORIAL", "HISTORY"))
                .font(.sistema(size: 11, weight: .bold))
                .kerning(0.55)
                .foregroundStyle(.secondary)

            ForEach(Array(m.historial(corte: corte, linea: linea, eventos: eventos).enumerated()), id: \.offset) { _, e in
                HStack(alignment: .top, spacing: 10) {
                    Circle()
                        .fill(Paleta.brand)
                        .frame(width: Letra.pt(7), height: Letra.pt(7))
                        .padding(.top, 5)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(e.texto).font(.sistema(size: 12, weight: .medium))
                        if let detalle = e.detalle {
                            Text(detalle)
                                .font(.sistema(size: 11))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if !e.cuando.isEmpty {
                            Text(e.cuando)
                                .font(.sistema(size: 11))
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.top, 10)
            }
        }
        .task(id: m) { cargar() }
        // La edición se apunta en el servidor y baja en la vuelta siguiente.
        .onChange(of: MotorSincronizacion.compartido.ultimaSincronizacion) { cargar() }
    }

    private func cargar() {
        corte = OfflineDepositosRepository.corteDelMovimiento(m.id)
        eventos = OfflineMovimientosRepository.historial(de: m.id)
    }

    /// La del movimiento o, si entró en un corte, la de su depósito. Sin
    /// permiso de banco no sale, igual que «Visto en el banco» encima.
    private var linea: BancoLineaFila? {
        guard Permisos.vigentes(sesion).veBanco else { return nil }
        return marcas.vistos[m.id] ?? corte?.depositoId.flatMap { marcas.vistos[$0] }
    }
}

// MARK: - El fondo de un movimiento (F3)

/// **El menú «Fondo» de la ficha del inspector** (F3 nota 5). Cambiarlo guarda
/// el movimiento: es la forma de arreglar un restringido en negativo sin abrir
/// nada más (F10). Solo sale si la iglesia separa fondos; en solo lectura, el
/// menú apagado.
private struct FondoInspectorMac: View {
    let m: Movimiento
    @Environment(EstadoVentana.self) private var estado
    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?
    @State private var fondos = FondosViewModel.compartido
    @State private var fondo: String?
    @State private var tocado = true
    @State private var listo = false

    var body: some View {
        if fondos.hayFondos {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 10) {
                    Text(L.t("Fondo", "Fund"))
                        .font(.sistema(size: 13)).foregroundStyle(.secondary)
                        .frame(minWidth: Letra.pt(104), alignment: .leading)
                    SelectorFondoMac(fondo: $fondo, tocado: $tocado)
                        .disabled(!Permisos.vigentes(sesion).escribe || CandadoDeMeses.compartido.bloqueado(m.fecha))
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 14).padding(.vertical, 6)
                .tarjetaMac(14)
                if let aviso = fondos.avisoRestringido(fondo: fondo, tipo: m.tipo, monto: m.monto, original: m) {
                    Label(aviso, systemImage: "exclamationmark.triangle.fill")
                        .font(.sistema(size: 11.5)).foregroundStyle(Paleta.aviso)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .task(id: m.id) {
                listo = false
                fondo = m.fondo
                await fondos.cargarSaldos()
                listo = true
            }
            .onChange(of: fondo) { _, nuevo in
                guard listo, nuevo != m.fondo else { return }
                var cambiado = m
                cambiado.fondo = nuevo
                Task {
                    try? await repositorioMovimientos().actualizar(cambiado)
                    estado.recargar()
                    await fondos.cargarSaldos()
                    await MotorSincronizacion.compartido.sincronizar()
                }
            }
        }
    }
}

/// **El inspector de Tesorería › Fondos** (F4 nota 7): el fondo elegido con su
/// pastilla y su saldo, sus seis meses en barras y las categorías que le llevan
/// dinero. «Abrir detalle» va a F5; en solo lectura, «Hacer traspaso…» apagado.
private struct FichaFondoInspectorMac: View {
    let fondoId: String?
    let abrir: () -> Void
    let traspaso: (() -> Void)?
    @State private var vm = FondosViewModel.compartido

    private var fondo: Fondo? { vm.fondo(fondoId) }
    private var categorias: [String] {
        guard let id = fondoId else { return [] }
        return vm.ligaduras.filter { $0.fondo == id }.map { Catalogos.etiquetaDeCategoria($0.categoria) }.sorted()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(vm.nombre(fondoId)).font(.sistema(size: 17, weight: .bold))
                if let f = fondo {
                    if f.restringido {
                        Label(L.t("Restringido", "Restricted"), systemImage: "lock.fill")
                            .font(.sistema(size: 11.5, weight: .semibold)).foregroundStyle(Paleta.morado)
                            .padding(.horizontal, 8).padding(.vertical, 2)
                            .background(Paleta.morado.opacity(0.15), in: Capsule())
                    } else {
                        PildoraMac(texto: L.t("Libre", "Unrestricted"), tono: .neu, chica: true)
                    }
                }
            }
            if let p = fondo?.proposito, !p.isEmpty {
                Text(p).font(.sistema(size: 13)).foregroundStyle(.secondary).padding(.top, 3)
            }
            let saldo = vm.saldo(fondoId)?.final ?? 0
            Text(Money.saldo(saldo))
                .font(.sistema(size: 28, weight: .heavy)).kerning(-0.6).monospacedDigit()
                .foregroundStyle(saldo < 0 ? Paleta.negativo : .primary)
                .padding(.top, 8)

            Text(L.t("ÚLTIMOS 6 MESES", "LAST 6 MONTHS"))
                .font(.sistema(size: 11, weight: .bold)).kerning(0.55).foregroundStyle(.secondary)
                .padding(.top, 18)
            BarrasCierreFondo(meses: vm.barrasUltimosMeses(fondo: fondoId), alto: 110)
                .padding(.top, 8)

            if fondo != nil {
                Text(L.t("LE LLEVAN DINERO", "CATEGORIES THAT FEED IT"))
                    .font(.sistema(size: 11, weight: .bold)).kerning(0.55).foregroundStyle(.secondary)
                    .padding(.top, 18)
                Text(categorias.isEmpty ? L.t("Ninguna categoría: se elige en cada movimiento.",
                                              "No categories: it’s chosen on each transaction.")
                                        : categorias.joined(separator: "\n"))
                    .font(.sistema(size: 13)).foregroundStyle(categorias.isEmpty ? .secondary : .primary)
                    .padding(.top, 6)
            }

            VStack(spacing: 8) {
                Button(action: abrir) { Text(L.t("Abrir detalle", "Open details")).frame(maxWidth: .infinity) }
                    .controlTamio(.large)
                Button { traspaso?() } label: {
                    Text(L.t("Hacer traspaso…", "Make a transfer…")).frame(maxWidth: .infinity)
                }
                .controlTamio(.large)
                .disabled(traspaso == nil)
            }
            .padding(.top, 22)
        }
    }
}


// MARK: - El comprobante de donativo entregado

/// **«Comprobante de donativo entregado…»** en la ficha de un gasto (Iván,
/// 2-nov): la iglesia dio una ayuda y quien la recibe firma que la recibió.
private struct BotonDonativoMac: View {
    let m: Movimiento
    @State private var viendo = false

    var body: some View {
        Button { viendo = true } label: {
            Label(L.t("Comprobante de donativo entregado…", "Receipt for a donation given…"), systemImage: "doc.text")
                .frame(maxWidth: .infinity)
        }
        .controlTamio(.large)
        .buttonStyle(.bordered)
        .sheet(isPresented: $viendo) {
            VistaPreviaDonativoMac(hoja: DonativoEntregadoHojaPDF(
                m: m, iglesia: ConfiguracionIglesiaViewModel.compartido.config,
                fondo: m.fondo == nil ? nil : FondosViewModel.compartido.fondo(m.fondo)?.nombre))
        }
    }
}

/// La hoja como saldrá, con «Abrir PDF» (Vista Previa imprime) y Compartir:
/// lo mismo que la vista previa de las cartas.
private struct VistaPreviaDonativoMac: View {
    let hoja: DonativoEntregadoHojaPDF
    @Environment(\.dismiss) private var cerrar
    @Environment(\.openURL) private var abrir
    @State private var url: URL?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text(L.t("Donativo entregado · Folio \(hoja.m.folio)", "Donation given · Folio \(hoja.m.folio)"))
                    .font(.sistema(size: 13, weight: .semibold))
                Spacer(minLength: 0)
                if let url {
                    Button(L.t("Abrir PDF", "Open PDF")) { abrir(url) }
                    ShareLink(item: url) {
                        Label(L.t("Compartir", "Share"), systemImage: "square.and.arrow.up")
                    }
                }
                Button(L.t("Cerrar", "Close")) { cerrar() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 18).padding(.vertical, 12)
            Divider()
            ScrollView {
                hoja.padding(24).frame(maxWidth: .infinity)
            }
            .background(Color.suelo)
        }
        .frame(width: PDFExport.anchoCarta + 88, height: Letra.pt(760))
        .onAppear { url = PDFExport.render(hoja, nombre: DonativoEntregadoHojaPDF.nombreArchivo(hoja.m)) }
    }
}
