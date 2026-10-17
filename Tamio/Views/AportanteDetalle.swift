import SwiftUI
import Charts

/// Ficha del aportante: cabecera, sub-pestañas Datos/Aportes/Familia/Constancia,
/// tarjeta de datos y tarjeta de aportes con gráfica, selector de año e
/// historial. Layout seguro (sin el combo que colgaba la app).
struct AportanteDetalle: View {
    let a: Aportante
    var onEditar: (() -> Void)? = nil
    /// Ya no se puede borrar a nadie desde aquí: dar de baja a una persona
    /// es del padrón, y el padrón lo lleva Secretaría. Un botón que borra
    /// fichas en una pantalla de Tesorería es la peor versión de tener el dato
    /// en el sitio equivocado.
    @State private var subtab = 0   // 0 Datos · 1 Aportes · 2 Familia · 3 Constancia (teléfono)
    /// La sección del iPad. Son otras que las del teléfono: abre en Resumen y
    /// la Constancia vive dentro de él.
    @State private var seccion: SeccionAncha = .resumen
    /// El año que se está mirando. Era el `String` "2026" fijo y el total que
    /// tenía al lado no dependía de él: cambiar de año en el segmentado no
    /// movía ni la cifra ni la gráfica.
    @State private var anio = Fechas.anio(de: Date())

    /// Texto de la constancia anual, para compartir/exportar.
    @State private var documento: DocumentoAportanteView.Tipo?
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var tamanoLetra
    /// En iPad la ficha es la COLUMNA de detalle, no la pantalla: subir sus
    /// controles a la barra los alejaría de la ficha y los pondría junto a los
    /// de la lista. Misma frontera que en el resto de la app.
    private var compacto: Bool { sizeClass == .compact }

    var body: some View {
        ScrollView {
            // **El iPad y el teléfono ya no comparten ficha** (handoff 7, 4k y
            // 4l): el iPad abre en un Resumen que el teléfono no tiene. El
            // teléfono sigue como estaba.
            if compacto { contenidoTelefono } else { contenidoAncho }
        }
        .colchonInferior()
        .background(Color(.systemGroupedBackground))
        .scrollEdgeEffectStyle(.soft, for: .all)
        // **La ficha no pone título, nunca.** En iPad vive dentro del mismo
        // `NavigationStack` que la lista, así que su título no era el suyo:
        // pisaba el de la columna, y el encabezado de Aportantes decía "Ana
        // Torres · 9 activos · 0 bajas". El nombre ya estaba dos veces —en esa
        // barra y en el H1 de la ficha, con su avatar—, así que se queda el H1.
        //
        // En compacto lo pone quien la empuja (`MiembrosView`), que es el que
        // sabe de dónde viene.
        .toolbar { barra }
        .sheet(item: $documento) { tipo in
            DocumentoAportanteView(aportante: a, tipo: tipo)
        }
    }

    /// **Cápsulas de cristal, no un `Picker(.segmented)`.** Esto se dibuja solo
    /// en el cuerpo del iPad (`if !compacto`), donde no hay cápsula del sistema
    /// que aprovechar: el fondo opaco de UIKit quedaba como un control de otra
    /// versión pegado sobre el cristal. En el teléfono la sección va como MENÚ
    /// de la barra —por lo que ya explica `barra`: cuatro palabras largas se
    /// truncaban a "Det… Givi… Fam… Con…"— y eso no cambia.
    ///
    /// Va con el precedente de Categorías, que es la misma receta.
    /// **El de años es distinto a los demás selectores de cristal, y por eso no
    /// usa la misma forma.** Los otros tienen una cuenta FIJA —dos tipos, tres
    /// periodos, cuatro secciones— y reparten el ancho a partes iguales con
    /// `.frame(maxWidth: .infinity)`. Aquí la cuenta la pone el aportante:
    /// `aniosConAportes` puede ser uno o pueden ser doce, y doce cápsulas
    /// repartiéndose la columna salen a un dígito cada una.
    ///
    /// Así que las cápsulas miden su contenido y la tira se desplaza si no
    /// cabe. `ScrollView` horizontal y no `ViewThatFits`: con años de más no
    /// hay disposición alternativa que quepa, lo que hay es que poder llegar a
    /// ellos.
    private var selectorAnio: some View {
        ScrollView(.horizontal) {
            GlassEffectContainer(spacing: Esp.hueco) {
                HStack(spacing: Esp.hueco) {
                    ForEach(a.aniosConAportes, id: \.self) { chipAnio($0) }
                }
            }
        }
        // Sin barra y sin recortar el cristal: el borde de una cápsula se sale
        // un pelo de su caja, y con el recorte por defecto se le come el filo.
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
    }

    @ViewBuilder
    private func chipAnio(_ valor: Int) -> some View {
        let activa = anio == valor
        if activa {
            Button { anio = valor } label: { etiquetaAnio(String(valor), activa: true) }
                .buttonStyle(.glassProminent)
                .tint(Paleta.brand)
                .accessibilityAddTraits(.isSelected)
        } else {
            Button { anio = valor } label: { etiquetaAnio(String(valor), activa: false) }
                .buttonStyle(.glass)
                .tint(Color.primary)
        }
    }

    private func etiquetaAnio(_ nombre: String, activa: Bool) -> some View {
        Text(nombre)
            .font(.subheadline.weight(activa ? .semibold : .regular))
            .monospacedDigit()
            .lineLimit(1)
            .padding(.horizontal, Esp.chip)
            .padding(.vertical, 5)
    }

    private var contenidoTelefono: some View {
        VStack(alignment: .leading, spacing: 20) {
            cabecera
            // Izquierda: cambia con la pestaña. Derecha: Aportes (siempre).
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 16) {
                    tarjetaIzquierda.frame(maxWidth: .infinity, alignment: .topLeading)
                    tarjetaAportes.frame(maxWidth: .infinity, alignment: .topLeading)
                }
                VStack(spacing: 16) { tarjetaIzquierda; tarjetaAportes }
            }
        }
        .padding(Esp.panel)
    }

    private var segmentado: some View {
        GlassEffectContainer(spacing: Esp.hueco) {
            HStack(spacing: Esp.hueco) {
                ForEach(SeccionAncha.allCases, id: \.self) { chipSeccion($0) }
            }
        }
    }

    /// **Lo del tinte heredado ya no se reproduce en iOS 27.** La regla de la
    /// casa —`.glass` hereda el tinte del `TabView`, así que las no elegidas
    /// hay que bajarlas a `.tint(Color.primary)` o salen todas verdes— se midió
    /// sobre iOS 26. Vuelto a medir el 16-sep-2026 con `pixdiff` y
    /// `contraste.py`, quitando y poniendo el destinte y comprobando que el
    /// binario se recompilaba: **píxeles idénticos** en el iPad (58,58,60) y en
    /// el iPhone bajo `TabView` (31,31,31), en claro y en oscuro. Hoy quien
    /// distingue a la elegida es `.glassProminent`, no el destinte de las
    /// otras.
    ///
    /// Se conserva igualmente: cuesta cero, mantiene la receta uniforme y
    /// vuelve a hacer falta sola si Apple lo revierte o si estas cápsulas
    /// acaban bajo otro contenedor con tinte propio.
    /// La elegida va `.glassProminent` y teñida; las demás `.glass` destintadas
    /// a `.primary`, que si no heredan el verde del TabView y las cuatro se leen
    /// activas. Dos ramas y no un `buttonStyle` calculado.
    @ViewBuilder
    private func chipSeccion(_ valor: SeccionAncha) -> some View {
        if seccion == valor {
            Button { seccion = valor } label: { etiquetaSeccion(valor.nombre, activa: true) }
                .buttonStyle(.glassProminent)
                .tint(Paleta.brand)
                .accessibilityAddTraits(.isSelected)
        } else {
            Button { seccion = valor } label: { etiquetaSeccion(valor.nombre, activa: false) }
                .buttonStyle(.glass)
                .tint(Color.primary)
        }
    }

    /// A su medida y no repartidas a partes iguales: en el handoff las cuatro
    /// van juntas a la izquierda y los botones de la ficha, a la derecha.
    private func etiquetaSeccion(_ nombre: String, activa: Bool) -> some View {
        Text(nombre)
            .font(.subheadline.weight(activa ? .semibold : .regular))
            .lineLimit(1)
            .padding(.horizontal, 6)
            .padding(.vertical, 5)
    }

    /// **La barra del teléfono: la sección en el lugar del título y las dos
    /// acciones fundidas a la derecha.**
    ///
    /// La sección va como MENÚ y no como segmentado: "Datos · Aportes ·
    /// Familia · Constancia" son cuatro palabras largas y en la barra se
    /// truncaban a "Det… Givi… Fam… Con…", que no dice ninguna de las cuatro.
    /// Es la misma salida que en Reportes cuando el ancho no da: la etiqueta
    /// dice dónde estás y el menú enseña las cuatro enteras.
    @ToolbarContentBuilder
    private var barra: some ToolbarContent {
        if compacto {
            ToolbarItem(placement: .title) {
                menuSeccion
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                botonEditar
                menuDocumentos
            }
        }
    }

    /// Las cuatro secciones de la ficha, con la que se está viendo por
    /// etiqueta.
    private var menuSeccion: some View {
        Menu {
            ForEach(Array(Self.secciones.enumerated()), id: \.offset) { i, nombre in
                Button { subtab = i } label: {
                    if i == subtab { Label(nombre, systemImage: "checkmark") } else { Text(nombre) }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(Self.secciones[min(subtab, Self.secciones.count - 1)]).lineLimit(1)
                Image(systemName: "chevron.down").font(.caption2)
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.primary)
            // **La cápsula va aquí, con `.glassEffect`, y no con un
            // `buttonStyle`.** En `ToolbarItem(placement: .title)` el sistema no
            // pone cápsula —a diferencia de `.topBarTrailing`, donde sí la pone
            // y añadir otra da la cápsula doble— y **`.buttonStyle(.glass)` ahí
            // se IGNORA**: se probó, y el título seguía saliendo como texto
            // suelto. Lo que sí funciona es el efecto sobre la etiqueta.
            //
            // Decisión de Iván, y la razón es que preguntó DOS VECES por este
            // mismo elemento: si un control hay que explicarlo, no se explica
            // solo. Aquí el menú del título no es adorno —es cómo se cambia de
            // informe, de vista o de sección— y tiene que verse tocable.
            //
            // Lo que se quitó fue la cápsula DIBUJADA con `tertiarySystemFill`,
            // opaca dentro de una barra de cristal. Esta es de cristal.
            .padding(.horizontal, 12).padding(.vertical, 6)
            .glassEffect(.regular, in: .capsule)
            // **`.glass` aquí SÍ, y no es contradicción.** En
            // `ToolbarItem(placement: .title)` el sistema NO pone cápsula —se
            // ve en Informes, donde este mismo menú queda como texto suelto—,
            // al contrario que en `.topBarTrailing`. Así que aquí el cristal no
            // se apila sobre nada: es la única cápsula, y sin ella el menú no
            // parece tocable.
            //
            // Lo que se quitó fue la cápsula DIBUJADA con `tertiarySystemFill`,
            // que era opaca. Esta es de cristal.
            // **Sin cápsula dibujada.** Llevaba
            // `.background(Color(.tertiarySystemFill), in: Capsule())`, y este
            // menú vive en el `toolbar`: el sistema ya le pone su cápsula de
            // cristal, así que salía una pastilla gris DENTRO de ella. Y un
            // relleno opaco dentro del cristal es lo que la regla prohíbe,
            // porque no deja nada que refractar.
            //
            // El `grep` de `.buttonStyle(.glass)` NO encuentra esto: aquí la
            // cápsula estaba pintada a mano. Lo encontró Iván mirando la app.
        }
    }

    /// Un solo sitio con los cuatro nombres: el segmentado del iPad y el menú
    /// del teléfono los leían por separado y podían separarse sin que nadie lo
    /// decidiera.
    private static var secciones: [String] {
        [L.t("Datos", "Details"), L.t("Aportes", "Giving"),
         L.t("Familia", "Family"), L.t("Constancia", "Consistency")]
    }

    private var botonEditar: some View {
        Button { onEditar?() } label: {
            Label(L.t("Editar", "Edit"), systemImage: "pencil")
        }
        // Sin `.buttonStyle(.glass)` aquí: este botón va en la BARRA, donde la
        // cápsula la pone el sistema. El cristal se lo pone desde fuera quien
        // lo usa en el cuerpo de una pantalla, que es el único sitio donde
        // hace falta. Ver la nota larga en `botonNuevo`.
        .tint(Color.secondary)
    }

    // MARK: - Cabecera

    private var cabecera: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 14) { avatar; info; Spacer(minLength: 8); botones }
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center, spacing: 14) { avatar; info }
                botones
            }
        }
    }

    private var avatar: some View {
        Avatar(iniciales: a.iniciales, color: a.estado.color, lado: 60)
    }

    private var info: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(a.nombre).font(.title.weight(.bold)).lineLimit(2).minimumScaleFactor(0.8)
            // Antes aquí salían el año de bautismo y los ministerios: son del
            // padrón, que lleva Secretaría, y no le dicen nada al tesorero.
            // Con letra de accesibilidad bajan de renglón: en fila salía
            // «Ac-tivo», «dona-dor» y «ocasio-nal».
            (tamanoLetra.isAccessibilitySize
                ? AnyLayout(RenglonesQueSeParten(espacio: 8)) : AnyLayout(HStackLayout(spacing: 8))) {
                Pill(texto: a.estado.etiqueta, color: a.estado.color)
                Text(a.rol).font(.caption).foregroundStyle(.secondary)
                Text("·").foregroundStyle(.secondary)
                Text(L.t("Aporta \(a.frecuencia.etiqueta.lowercased())",
                         "Gives \(a.frecuencia.etiqueta.lowercased())"))
                    .font(.caption).foregroundStyle(.secondary)
                if a.atrasadoEnAportes {
                    Pill(texto: L.t("Sin aportar", "Lapsed"), color: Paleta.aviso)
                }
            }
        }
    }

    /// Antes aquí había un `ShareLink` que compartía **cinco líneas de texto**
    /// pese a que el botón decía "(PDF)". Ahora son dos documentos de verdad.
    private var menuDocumentos: some View {
        Menu {
            Button {
                documento = .reporte
            } label: {
                Label(L.t("Reporte de aportes…", "Giving report…"), systemImage: "doc.text")
            }
            Button {
                documento = .constancia
            } label: {
                Label(L.t("Constancia anual…", "Annual statement…"), systemImage: "doc.badge.gearshape")
            }
        } label: {
            Label(L.t("Documentos", "Documents"), systemImage: "doc.text").fontWeight(.semibold)
        }
        // `.glass` con el verde de marca: el relleno verde con el texto en
        // blanco da ~2.4:1 en oscuro, que es por lo que se quitó de la app.
        .labelStyle(.titleAndIcon)
        .buttonStyle(.glass).tint(Paleta.brand)
    }

    @ViewBuilder
    private var botones: some View {
        if compacto {
            // Ya viven en la barra.
            EmptyView()
        } else {
            botonesColumna
        }
    }

    private var botonesColumna: some View {
        ViewThatFits(in: .horizontal) {
            // Ancho (iPad): tres en línea
            HStack(spacing: 8) {
                botonEditar.buttonStyle(.glass)
                menuDocumentos.buttonStyle(.glass)
            }
            // Estrecho (iPhone): Editar arriba, documentos abajo. (El botón
            // de eliminar se fue con 6f7a544: dar de baja a alguien del padrón
            // es de Secretaría, no de Tesorería.)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) { botonEditar.buttonStyle(.glass) }
                menuDocumentos.buttonStyle(.glass)
            }
        }
    }

    // MARK: - Columna izquierda (cambia por pestaña)

    @ViewBuilder
    private var tarjetaIzquierda: some View {
        switch subtab {
        case 1: tarjetaAportesCompleto
        case 2: tarjetaFamilia
        case 3: tarjetaConstancia
        default: tarjetaDatos
        }
    }

    private var tarjetaFamilia: some View {
        Tarjeta {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(a.familia.enumerated()), id: \.element.id) { i, p in
                    HStack {
                        Text(p.etiqueta).font(.subheadline).foregroundStyle(.secondary)
                            .frame(width: 110, alignment: .leading)
                        Text(p.nombre).font(.subheadline)
                        Spacer()
                    }
                    .padding(.vertical, 10)
                    if i < a.familia.count - 1 { Divider() }
                }
                Divider()
                // El parentesco lo mantiene Secretaría, que es quien lleva el
                // padrón. Aquí se consulta —sirve para la constancia anual
                // conjunta de un matrimonio— pero no se edita: un dato con dos
                // dueños acaba desactualizado en los dos sitios.
                Text(L.t("Los parentescos se editan en Secretaría · Miembros.",
                         "Family links are managed in Secretary · Members."))
                    .font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 10)
            }
        }
    }

    /// Sustituye a la antigua pestaña "Asistencia", que era dato de Secretaría.
    /// Aquí la pregunta equivalente es la del tesorero: ¿esta persona sigue
    /// aportando con el ritmo que se le conoce?
    private var tarjetaConstancia: some View {
        Tarjeta {
            VStack(spacing: 0) {
                filaDato(L.t("Ritmo esperado", "Expected rhythm"), a.frecuencia.etiqueta)
                Divider()
                filaDato(L.t("Último aporte", "Last gift"), textoUltimoAporte)
                if let reciente = a.constanciaReciente() {
                    Divider()
                    filaDato(L.t("Últimos \(reciente.total) periodos", "Last \(reciente.total) periods"),
                             L.t("\(reciente.conAporte) con aporte", "\(reciente.conAporte) with a gift"))
                }
                if let atraso = a.periodosSinAportar, atraso > 0 {
                    Divider()
                    HStack {
                        Text(L.t("Sin aportar", "Lapsed"))
                            .font(.subheadline).foregroundStyle(.secondary)
                        Spacer()
                        Text(a.frecuencia.periodos(atraso))
                            .font(.subheadline.weight(.semibold))
                            // El color solo cuando de verdad hay que mirarlo: si
                            // todo lo que se retrasa se pinta de naranja, deja
                            // de significar nada.
                            .foregroundStyle(a.atrasadoEnAportes ? Paleta.aviso : .primary)
                    }
                    .padding(.vertical, 10)
                }
                if a.frecuencia == .ocasional {
                    Divider()
                    Text(L.t("Aporta de forma ocasional, así que no se vigila su constancia.",
                             "Gives occasionally, so consistency isn't tracked."))
                        .font(.caption).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 10)
                }
            }
        }
    }

    private var textoUltimoAporte: String {
        guard let fecha = a.ultimoAporte else {
            return L.t("Nunca ha aportado", "No gifts yet")
        }
        return Fechas.cortaIglesia(fecha)
    }

    private var tarjetaAportesCompleto: some View {
        Tarjeta {
            VStack(spacing: 0) {
                ForEach(Array(a.aportes.enumerated()), id: \.element.id) { i, ap in
                    HStack {
                        Text(Fechas.cortaIglesia(ap.fecha)).font(.subheadline).foregroundStyle(.secondary)
                            .frame(width: 120, alignment: .leading)
                        // Ver la tarjeta de aportes: el concepto cede, la cifra
                        // no.
                        Text(ap.concepto).font(.subheadline).lineLimit(1)
                        Spacer(minLength: 8)
                        Text(Money.fmt(ap.monto)).font(.subheadline.weight(.semibold)).monospacedDigit()
                            .lineLimit(1).minimumScaleFactor(0.5)
                    }
                    .padding(.vertical, 10)
                    // Ver la tarjeta de aportes recientes: el separador va
                    // colgado de la fila y no de hermano suyo.
                    .overlay(alignment: .bottom) {
                        if i < a.aportes.count - 1 { Divider() }
                    }
                }
            }
        }
    }

    // MARK: - Datos

    private var tarjetaDatos: some View {
        Tarjeta {
            VStack(spacing: 0) {
                filaDato(L.t("Teléfono", "Phone"), a.telefono)
                Divider(); filaDato(L.t("Correo", "Email"), a.correo)
                Divider(); filaDato(L.t("Nacimiento", "Birth"), a.nacimiento)
                Divider(); filaDato(L.t("Dirección", "Address"), a.direccion)
                Divider(); filaDato(L.t("Estado civil", "Marital status"), a.estadoCivil)
                Divider(); filaDato(L.t("ID fiscal", "Tax ID"), a.idFiscal)
                Divider(); filaDato(L.t("Miembro desde", "Member since"), a.miembroDesde)
                Divider(); filaDato(L.t("Congrega desde", "Attends since"), a.congregaDesde)
                Divider(); filaDato(L.t("Aporta", "Gives"), a.frecuencia.etiqueta)
            }
        }
    }

    private func filaDato(_ label: String, _ valor: String) -> some View {
        // Con letra de accesibilidad el rótulo va encima, como en `FieldRow`:
        // en sus 120 pt salía «Telé-fono» y «Naci-miento».
        let disposicion = tamanoLetra.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        return disposicion {
            Text(label).font(.subheadline).foregroundStyle(.secondary)
                .frame(width: tamanoLetra.isAccessibilitySize ? nil : 120, alignment: .leading)
            Text(valor).font(.subheadline).frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 10)
    }

    // MARK: - Aportes

    /// La barra en verde. En el año en curso es el mes en curso; en un año
    /// cerrado, diciembre. Antes era "la última de la serie", que con doce
    /// meses sería siempre diciembre aunque estemos en marzo.
    private var mesDestacado: String {
        let cal = Fechas.calendarioIglesia
        let hoy = Date()
        let esAnioEnCurso = cal.component(.year, from: hoy) == anio
        let mes = esAnioEnCurso ? cal.component(.month, from: hoy) : 12
        guard let fecha = cal.date(from: DateComponents(year: anio, month: mes, day: 15)) else { return "" }
        return L.mesCorto(fecha)
    }

    private var tarjetaAportes: some View {
        Tarjeta {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(L.t("Total \(String(anio))", "Total \(String(anio))"))
                        .font(.subheadline).foregroundStyle(.secondary)
                    Spacer()
                    Text(Money.fmt(a.total(anio: anio)))
                        .font(.title3.weight(.bold)).monospacedDigit()
                }
                Chart(a.serie(anio: anio)) { m in
                    BarMark(x: .value("Mes", m.mes), y: .value(L.t("Importe", "Amount"), m.monto))
                        .foregroundStyle(m.mes == mesDestacado ? Paleta.brand : Paleta.brandMuted)
                        .cornerRadius(3)
                }
                .chartYAxis(.hidden)
                .frame(height: 80)
                Text(a.promedio(anio: anio)).font(.caption).foregroundStyle(.secondary)

                // Los años que la persona tiene, no 2026/2025/2024 escritos a
                // mano: con esos, en 2027 no se ofrecería el año en curso.
                selectorAnio

                ForEach(Array(a.aportesRecientes.enumerated()), id: \.element.id) { i, ap in
                    HStack {
                        // **El que cede es el concepto, no el importe.** Sin
                        // `lineLimit`, esta etiqueta pedía todo su ancho y el
                        // `minimumScaleFactor` del importe se lo daba
                        // encogiéndolo: en la misma tarjeta salían dos aportes
                        // con la cifra pequeña y uno con la cifra grande, como
                        // si fueran de distinta clase. La regla de §4 es que
                        // una cifra de dinero no se parte ni se recorta; aquí
                        // hacía falta además que no se encoja sola.
                        //
                        // **Y quien la encogía era el `Divider` de en medio**,
                        // no el ancho: medido, las dos filas que llevan
                        // separador debajo salían al 50 % y la última —que no
                        // lo lleva— a tamaño entero, con la MISMA etiqueta a la
                        // izquierda y sitio de sobra. Ver el separador, abajo.
                        Text("\(ap.concepto) · \(Fechas.cortaIglesia(ap.fecha))")
                            .font(.subheadline).lineLimit(1)
                        Spacer(minLength: 8)
                        Text(Money.fmt(ap.monto)).font(.subheadline.weight(.semibold)).monospacedDigit()
                            .lineLimit(1).minimumScaleFactor(0.5)
                    }
                    .padding(.vertical, 6)
                    // **El separador va COLGADO de la fila, no al lado.** Como
                    // hermano dentro del `ForEach` apretaba a su fila: medido,
                    // las dos que llevaban `Divider` debajo salían con el
                    // importe al 50 % y la última —la que no lo lleva— a tamaño
                    // entero, con la misma etiqueta a la izquierda y sitio de
                    // sobra. Ni `lineLimit`, ni `layoutPriority`, ni
                    // `fixedSize` en el importe lo evitan; quitar el separador
                    // sí, así que es él. En un `overlay` dibuja lo mismo y deja
                    // de opinar sobre el ancho.
                    .overlay(alignment: .bottom) {
                        if i < a.aportesRecientes.count - 1 { Divider() }
                    }
                }
            }
        }
    }
}

// MARK: - iPad · handoff 7 (4k y 4l)

/// Las secciones de la ficha en el iPad. El Resumen es nuevo y va primero; la
/// Constancia del teléfono no tiene pestaña aquí porque el Resumen la enseña
/// mes por mes.
enum SeccionAncha: CaseIterable {
    case resumen, aportes, familia, datos

    var nombre: String {
        switch self {
        case .resumen: return L.t("Resumen", "Summary")
        case .aportes: return L.t("Aportes", "Giving")
        case .familia: return L.t("Familia", "Family")
        case .datos:   return L.t("Datos", "Details")
        }
    }
}

/// Un mes de la tarjeta «Constancia». Cómo se pinta lo decide la regla, no
/// la vista: con ritmo, un mes ya pasado sin aporte es una falta (naranja);
/// sin ritmo (ocasional), es solo un mes vacío.
private struct MesDeConstancia: Identifiable {
    enum Clase { case conAporte, falta, vacio, futuro }
    let id: Int          // 1…12
    let etiqueta: String // "Ene"
    let monto: Centavos
    let clase: Clase
    let enCurso: Bool
}

extension AportanteDetalle {

    /// El Resumen mira siempre el año en curso: la constancia que se está
    /// juntando y lo que va de año. Los años anteriores siguen en Aportes.
    fileprivate var anioEnCurso: Int { Fechas.anio(de: Date()) }

    var contenidoAncho: some View {
        VStack(alignment: .leading, spacing: 16) {
            barraAncha
            tarjetaCabecera
            switch seccion {
            case .resumen:
                tarjetaMeses
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 14) {
                        tarjetaRecientes.frame(maxHeight: .infinity, alignment: .top)
                        tarjetaDonativos.frame(width: 250).frame(maxHeight: .infinity, alignment: .top)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    VStack(spacing: 14) { tarjetaRecientes; tarjetaDonativos }
                }
            case .aportes:
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 16) {
                        tarjetaAportesCompleto.frame(maxWidth: .infinity, alignment: .topLeading)
                        tarjetaAportes.frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                    VStack(spacing: 16) { tarjetaAportesCompleto; tarjetaAportes }
                }
            case .familia:
                tarjetaFamilia
            case .datos:
                tarjetaDatos
            }
        }
        .padding(Esp.panel)
    }

    // MARK: Barra

    /// Las secciones a la izquierda; a la derecha, los dos documentos y Editar.
    /// Si la columna no da (Split View), los botones bajan a otra línea.
    private var barraAncha: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { segmentado; Spacer(minLength: 8); accionesAncha }
            VStack(alignment: .leading, spacing: 10) { segmentado; accionesAncha }
        }
    }

    private var accionesAncha: some View {
        HStack(spacing: 8) {
            // El de compartir es el reporte de aportes; el de la hoja, la
            // constancia anual. Los dos abren la misma hoja que el menú
            // «Documentos» del teléfono.
            Button { documento = .reporte } label: {
                Image(systemName: "square.and.arrow.up").font(.body.weight(.medium))
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.glass).buttonBorderShape(.circle).tint(Color.primary)
            .accessibilityLabel(L.t("Reporte de aportes", "Giving report"))
            Button { documento = .constancia } label: {
                Image(systemName: "doc.text").font(.body.weight(.medium))
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.glass).buttonBorderShape(.circle).tint(Color.primary)
            .accessibilityLabel(L.t("Constancia anual", "Annual statement"))
            Button { onEditar?() } label: {
                Label(L.t("Editar", "Edit"), systemImage: "pencil").fontWeight(.semibold)
                    .padding(.horizontal, 4)
            }
            .buttonStyle(.glass).tint(Paleta.brand)
        }
    }

    // MARK: Cabecera

    private var tarjetaCabecera: some View {
        let total = a.total(anio: anioEnCurso)
        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center, spacing: 12) {
                    Text(textoUltimoLargo).font(.body).foregroundStyle(.secondary).lineLimit(1)
                    Spacer(minLength: 8)
                    HStack(spacing: 8) {
                        Pill(texto: a.frecuencia.etiqueta, color: .secondary)
                        Pill(texto: a.estado.etiqueta, color: a.estado.color)
                    }
                }
                RenglonCabecera {
                    HStack(alignment: .center, spacing: 14) {
                        Avatar(iniciales: a.iniciales, color: a.estado.color, lado: 56)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(a.nombre).font(.title.weight(.heavy))
                                .lineLimit(2).minimumScaleFactor(0.8)
                            Text(subtituloCabecera).font(.body).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    VStack(alignment: .trailing, spacing: 2) {
                        AmountText(cents: total, size: 40, color: total == 0 ? .secondary : Paleta.brand)
                        Text(L.t("Total \(String(anioEnCurso))", "Total \(String(anioEnCurso))"))
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.horizontal, 22).padding(.top, 20).padding(.bottom, 18)
            franja
        }
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    /// «Último aporte · Dom 11 oct 2026».
    private var textoUltimoLargo: String {
        guard let fecha = a.ultimoAporte else { return L.t("Sin aportes todavía", "No gifts yet") }
        let f = Fechas.formateadorIglesia(L.t("EEE d MMM yyyy", "EEE, MMM d, yyyy")).string(from: fecha)
            .replacingOccurrences(of: ".", with: "")
        return L.t("Último aporte · ", "Last gift · ") + f.prefix(1).uppercased() + f.dropFirst()
    }

    /// «Diezmo · 10 aportes en 2026». El concepto es el que más se repite en
    /// el año: es lo que la persona suele dar.
    private var subtituloCabecera: String {
        let delAnio = a.aportes(anio: anioEnCurso)
        let n = delAnio.count
        let cuantos = L.t("\(n) aporte\(n == 1 ? "" : "s") en \(String(anioEnCurso))",
                          "\(n) gift\(n == 1 ? "" : "s") in \(String(anioEnCurso))")
        let conteo = Dictionary(grouping: delAnio, by: \.concepto).mapValues(\.count)
        guard let concepto = conteo.max(by: { $0.value < $1.value })?.key, !concepto.isEmpty
        else { return cuantos }
        return "\(Catalogos.etiquetaDeCategoria(concepto)) · \(cuantos)"
    }

    // MARK: Franja

    private struct DatoFranja: Identifiable {
        var id: String { clave }
        let clave: String
        let valor: String
        var aviso = false
    }

    private var franja: some View {
        HStack(alignment: .top, spacing: 16) {
            ForEach(datosFranja) { d in
                VStack(alignment: .leading, spacing: 2) {
                    Text(d.clave).font(.footnote.weight(.semibold)).foregroundStyle(Paleta.brand)
                        .lineLimit(1)
                    Text(d.valor).font(.body.weight(.semibold)).monospacedDigit()
                        .foregroundStyle(d.aviso ? Paleta.aviso : .primary)
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, 22).padding(.vertical, 12)
        .background(Paleta.brand.opacity(0.10))
    }

    /// 4k (con ritmo): promedio al mes, meses con aporte y cuándo toca el
    /// siguiente. 4l (ocasional): promedio por aporte, cuántos y cuánto hace
    /// del último — sin ritmo no hay «siguiente» que esperar.
    private var datosFranja: [DatoFranja] {
        let delAnio = a.aportes(anio: anioEnCurso)
        let total = delAnio.reduce(0) { $0 + $1.monto }
        let anio = String(anioEnCurso)
        if a.frecuencia == .ocasional {
            let promedio = delAnio.isEmpty ? "—" : Money.fmt(total / delAnio.count)
            return [
                DatoFranja(clave: L.t("Promedio por aporte", "Average gift"), valor: promedio),
                DatoFranja(clave: L.t("Aportes en \(anio)", "Gifts in \(anio)"), valor: "\(delAnio.count)"),
                DatoFranja(clave: L.t("Desde el último", "Since the last"), valor: textoDesdeUltimo),
            ]
        }
        let meses = mesesDeConstancia
        let conAporte = meses.filter { $0.clase == .conAporte }.count
        let contados = meses.filter { $0.clase == .conAporte || $0.clase == .falta }.count
        let promedio = conAporte == 0 ? "—" : Money.fmt(total / conAporte)
        return [
            DatoFranja(clave: L.t("Promedio al mes", "Monthly average"), valor: promedio),
            DatoFranja(clave: L.t("Meses con aporte", "Months with a gift"),
                       valor: contados == 0 ? "—" : L.t("\(conAporte) de \(contados)", "\(conAporte) of \(contados)")),
            siguiente,
        ]
    }

    private var textoDesdeUltimo: String {
        guard let ultimo = a.ultimoAporte else { return "—" }
        let cal = Fechas.calendarioIglesia
        let dias = cal.dateComponents([.day], from: cal.startOfDay(for: ultimo),
                                      to: cal.startOfDay(for: Date())).day ?? 0
        if dias <= 0 { return L.t("Hoy", "Today") }
        return L.t("\(dias) día\(dias == 1 ? "" : "s")", "\(dias) day\(dias == 1 ? "" : "s")")
    }

    /// Cuándo toca el siguiente aporte. Si ya lleva tres periodos sin aportar
    /// (la regla de `atrasadoEnAportes`), en lugar de eso dice cuánto lleva,
    /// en naranja.
    private var siguiente: DatoFranja {
        let clave = L.t("Siguiente", "Next")
        if a.atrasadoEnAportes, let n = a.periodosSinAportar {
            // «Atraso», como la fila de la lista: la misma cifra con el mismo
            // nombre en los dos sitios.
            return DatoFranja(clave: L.t("Atraso", "Behind"), valor: a.frecuencia.periodos(n), aviso: true)
        }
        guard let ultimo = a.ultimoAporte, let dias = a.frecuencia.dias else {
            return DatoFranja(clave: clave, valor: "—")
        }
        let cal = Fechas.calendarioIglesia
        let hoy = Date()
        if a.frecuencia == .mensual {
            // El mes, no un día: quien aporta al mes no tiene fecha fija.
            let yaEsteMes = cal.isDate(ultimo, equalTo: hoy, toGranularity: .month)
            let mes = yaEsteMes ? (cal.date(byAdding: .month, value: 1, to: hoy) ?? hoy) : hoy
            let nombre = Fechas.formateadorIglesia("LLLL").string(from: mes)
            return DatoFranja(clave: clave, valor: nombre.prefix(1).uppercased() + nombre.dropFirst())
        }
        let toca = cal.date(byAdding: .day, value: dias, to: ultimo) ?? ultimo
        let f = Fechas.formateadorIglesia(L.t("EEE d MMM", "EEE, MMM d")).string(from: toca)
            .replacingOccurrences(of: ".", with: "")
        return DatoFranja(clave: clave, valor: f.prefix(1).uppercased() + f.dropFirst(),
                          aviso: cal.startOfDay(for: toca) < cal.startOfDay(for: hoy))
    }

    // MARK: Constancia por mes

    /// Los doce meses del año en curso.
    /// - Con aporte: la barra, a escala del mes más alto.
    /// - Falta (solo con ritmo): un mes ya cerrado sin nada, desde el primer
    ///   aporte de la persona. Antes de empezar a aportar no se le cuenta.
    /// - Vacío: el mes en curso todavía sin aporte, los de antes de empezar y,
    ///   en un ocasional, cualquier mes sin aporte.
    /// - Futuro: lo que queda del año.
    private var mesesDeConstancia: [MesDeConstancia] {
        let cal = Fechas.calendarioIglesia
        let hoy = Date()
        let mesHoy = cal.component(.month, from: hoy)
        let serie = a.serie(anio: anioEnCurso)
        let primero = a.aportes.map(\.fecha).min()
        let mesInicio: Int = {
            guard let primero else { return 13 }
            let anio = Fechas.anio(de: primero)
            if anio < anioEnCurso { return 1 }
            if anio > anioEnCurso { return 13 }
            return cal.component(.month, from: primero)
        }()
        return serie.enumerated().map { i, m in
            let mes = i + 1
            let clase: MesDeConstancia.Clase
            if mes > mesHoy { clase = .futuro }
            else if m.monto > 0 { clase = .conAporte }
            else if mes == mesHoy || mes < mesInicio || a.frecuencia == .ocasional { clase = .vacio }
            else { clase = .falta }
            return MesDeConstancia(id: mes, etiqueta: m.mes, monto: m.monto, clase: clase, enCurso: mes == mesHoy)
        }
    }

    private var tarjetaMeses: some View {
        let meses = mesesDeConstancia
        let ocasional = a.frecuencia == .ocasional
        let faltas = meses.filter { $0.clase == .falta }.count
        let tope = max(1, meses.map(\.monto).max() ?? 1)
        let anio = String(anioEnCurso)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 12) {
                Text(ocasional ? L.t("APORTES POR MES · \(anio)", "GIFTS BY MONTH · \(anio)")
                               : L.t("CONSTANCIA \(anio)", "CONSISTENCY \(anio)"))
                    .font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                Spacer(minLength: 8)
                insigniaMeses(ocasional: ocasional, faltas: faltas, meses: meses)
            }
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(meses) { columnaMes($0, tope: tope, ocasional: ocasional) }
            }
            Text(pieMeses(ocasional: ocasional, faltas: faltas, meses: meses))
                .font(.subheadline).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 22).padding(.vertical, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    @ViewBuilder
    private func insigniaMeses(ocasional: Bool, faltas: Int, meses: [MesDeConstancia]) -> some View {
        if ocasional {
            Text(L.t("Sin compromiso mensual", "No monthly commitment"))
                .font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                .padding(.horizontal, 10).padding(.vertical, 4)
                .background(Color.secondary.opacity(0.14), in: Capsule())
        } else if faltas > 0 || a.atrasadoEnAportes {
            // Con atraso manda el atraso, con la cifra de la lista y de la
            // franja: los meses en naranja no lo cuentan igual (el mes en
            // curso todavía no es falta) y dos cifras para lo mismo confunden.
            // Y quien aporta cada semana puede llevar tres sin aportar sin que
            // ningún MES quede vacío.
            let texto = a.atrasadoEnAportes
                ? L.t("Atraso \(a.frecuencia.periodos(a.periodosSinAportar ?? 0))",
                      "\(a.frecuencia.periodos(a.periodosSinAportar ?? 0)) behind")
                : L.t("\(faltas) mes\(faltas == 1 ? "" : "es") sin aporte", "\(faltas) month\(faltas == 1 ? "" : "s") without a gift")
            Label(texto, systemImage: "exclamationmark.circle.fill")
                .font(.subheadline.weight(.semibold)).foregroundStyle(Paleta.aviso)
                .padding(.horizontal, 12).padding(.vertical, 5)
                .background(Paleta.aviso.opacity(0.12), in: Capsule())
        } else if meses.contains(where: { $0.clase == .conAporte }) {
            Label(L.t("Al día", "Up to date"), systemImage: "checkmark.circle.fill")
                .font(.subheadline.weight(.semibold)).foregroundStyle(Paleta.brand)
                .padding(.horizontal, 12).padding(.vertical, 5)
                .background(Paleta.brand.opacity(0.12), in: Capsule())
        }
    }

    private func pieMeses(ocasional: Bool, faltas: Int, meses: [MesDeConstancia]) -> String {
        if ocasional {
            return L.t("Aporta de vez en cuando, así que los meses sin aporte no se marcan como atraso.",
                       "Gives now and then, so months without a gift aren't marked as late.")
        }
        guard meses.contains(where: { $0.clase == .conAporte }) else {
            return L.t("Todavía no tiene aportes este año.", "No gifts yet this year.")
        }
        if faltas > 0 {
            let empezoEsteAnio = meses.first.map { $0.clase == .vacio } ?? false
            return empezoEsteAnio
                ? L.t("Los meses sin aporte van en naranja. Antes de su primer aporte no se cuentan.",
                      "Months without a gift are in orange. Months before the first gift don't count.")
                : L.t("Los meses sin aporte van en naranja.", "Months without a gift are in orange.")
        }
        if a.atrasadoEnAportes {
            return L.t("Cada mes tiene algún aporte, pero lleva \(a.frecuencia.periodos(a.periodosSinAportar ?? 0)) sin aportar.",
                       "Every month has a gift, but it's been \(a.frecuencia.periodos(a.periodosSinAportar ?? 0)) without one.")
        }
        // Quien empezó a aportar a medio año no aportó «todos los meses del
        // año»: los de antes no se le cuentan, y el pie lo dice.
        if let inicio = meses.first(where: { $0.clase == .conAporte }), inicio.id > 1,
           !meses.prefix(inicio.id - 1).contains(where: { $0.clase == .falta }),
           a.aportes(anio: anioEnCurso - 1).isEmpty,
           let fecha = Fechas.calendarioIglesia.date(from: DateComponents(year: anioEnCurso, month: inicio.id, day: 15)) {
            let mes = Fechas.formateadorIglesia("LLLL").string(from: fecha)
            return L.t("Aportó todos los meses desde \(mes). Si pasa un mes sin aporte, aquí se marca en naranja.",
                       "Gave every month since \(mes.capitalized). If a month goes by without a gift, it shows here in orange.")
        }
        return L.t("Aportó todos los meses del año. Si pasa un mes sin aporte, aquí se marca en naranja.",
                   "Gave every month of the year. If a month goes by without a gift, it shows here in orange.")
    }

    private func columnaMes(_ m: MesDeConstancia, tope: Centavos, ocasional: Bool) -> some View {
        let alto: CGFloat = 96
        let forma = RoundedRectangle(cornerRadius: 8, style: .continuous)
        return VStack(spacing: 6) {
            Text(m.clase == .conAporte ? Self.cifraCorta(m.monto) : "—")
                .font(.footnote.weight(.semibold)).monospacedDigit()
                .foregroundStyle(m.clase == .falta ? Paleta.aviso
                                 : m.enCurso && m.clase == .conAporte ? Paleta.brand
                                 : m.clase == .conAporte ? .primary : .secondary)
                .lineLimit(1).minimumScaleFactor(0.6)
            ZStack(alignment: .bottom) {
                Color.clear.frame(height: alto)
                switch m.clase {
                case .conAporte:
                    // El mes en curso en verde lleno; los demás, claros. En el
                    // ocasional todos llenos: cada barra es un aporte suelto.
                    forma.fill(m.enCurso || ocasional ? Paleta.brand : Paleta.brand.opacity(0.3))
                        .frame(height: max(10, alto * CGFloat(m.monto) / CGFloat(tope)))
                case .falta:
                    forma.fill(Paleta.aviso.opacity(0.14))
                        .overlay(forma.strokeBorder(Paleta.aviso, lineWidth: 1.5))
                        .frame(height: alto)
                case .vacio:
                    Capsule().fill(Color(.systemFill)).frame(height: 3)
                case .futuro:
                    Rayado().stroke(Color(.separator), lineWidth: 1)
                        .clipShape(forma)
                        .overlay(forma.strokeBorder(Color(.separator), lineWidth: 1))
                        .frame(height: alto)
                }
            }
            Text(m.etiqueta)
                .font(.footnote.weight(m.enCurso ? .bold : .regular))
                .foregroundStyle(m.enCurso ? .primary : .secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(m.etiqueta): \(m.clase == .conAporte ? Money.fmt(m.monto) : "—")")
    }

    /// «$200» sin centavos cuando son cero; con ellos, si los hay, hasta
    /// $1,000. De ahí para arriba, al dólar: doce columnas no dan para
    /// «$14,971.43» y la cifra exacta está en la lista de aportes.
    fileprivate static func cifraCorta(_ c: Centavos) -> String {
        let redondo = c >= 1_000_00 ? (c + 50) / 100 * 100 : c
        let texto = Money.fmt(redondo)
        return texto.hasSuffix(".00") ? String(texto.dropLast(3)) : texto
    }

    // MARK: Aportes recientes y constancia

    private var tarjetaRecientes: some View {
        let recientes = a.aportesRecientes
        let dia = Fechas.formateadorIglesia(L.t("d MMM", "MMM d"))
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(L.t("APORTES RECIENTES", "RECENT GIFTS"))
                    .font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                Spacer(minLength: 8)
                if a.aportes.count > recientes.count {
                    Button(L.t("Ver los \(a.aportes.count)", "See all \(a.aportes.count)")) { seccion = .aportes }
                        .font(.subheadline.weight(.medium)).tint(Paleta.enlace)
                        .buttonStyle(.borderless)
                }
            }
            .padding(.bottom, 4)
            if recientes.isEmpty {
                Text(L.t("Sin aportes todavía.", "No gifts yet."))
                    .font(.subheadline).foregroundStyle(.secondary).padding(.vertical, 11)
            }
            ForEach(Array(recientes.enumerated()), id: \.element.id) { i, ap in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(dia.string(from: ap.fecha).replacingOccurrences(of: ".", with: ""))
                        .font(.subheadline).foregroundStyle(.secondary)
                        .lineLimit(1).fixedSize()
                        .frame(minWidth: 52, alignment: .leading)
                    let concepto = Catalogos.etiquetaDeCategoria(ap.concepto)
                    Text(ap.folio.isEmpty ? concepto
                                          : "\(concepto) · " + "Folio \(ap.folio)")
                        .font(.body).lineLimit(1)
                    Spacer(minLength: 8)
                    Text(Money.fmt(ap.monto)).font(.body.weight(.semibold)).monospacedDigit()
                        .foregroundStyle(Paleta.brand)
                        .lineLimit(1).fixedSize()
                }
                .padding(.vertical, 11)
                .overlay(alignment: .top) { if i > 0 { Divider() } }
            }
        }
        .padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private var tarjetaDonativos: some View {
        let anio = String(anioEnCurso)
        let total = Money.fmt(a.total(anio: anioEnCurso))
        return VStack(alignment: .leading, spacing: 10) {
            Text(L.t("CONSTANCIA DE DONATIVOS", "GIVING STATEMENT"))
                .font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
            Text(L.t("La de \(anio) queda lista en enero. Hasta hoy suma \(total).",
                     "The \(anio) statement is ready in January. So far it adds up to \(total)."))
                .font(.body).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button { documento = .constancia } label: {
                Text(L.t("Vista previa", "Preview")).fontWeight(.semibold).padding(.horizontal, 4)
            }
            .buttonStyle(.glass).tint(Paleta.brand)
        }
        .padding(.horizontal, 20).padding(.vertical, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

/// Rayas diagonales para los meses que todavía no llegan.
private struct Rayado: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        var x = r.minX - r.height
        while x < r.maxX {
            p.move(to: CGPoint(x: x, y: r.maxY))
            p.addLine(to: CGPoint(x: x + r.height, y: r.minY))
            x += 7
        }
        return p
    }
}
