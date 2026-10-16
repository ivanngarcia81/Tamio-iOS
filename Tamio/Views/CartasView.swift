import SwiftUI

struct CartasView: View {
    @State private var vm = CartasViewModel()
    @State private var mostrarNueva = false
    @State private var mostrarPrevia = false
    @State private var mostrarFirmaAlert = false
    @State private var panelAbierto = false
    /// Cuál de las dos páginas del teléfono se ve. El segmentado de la barra
    /// la cambia, igual que Ingresos/Gastos.
    @State private var pestaña: PestañaCartas = .plantillas
    /// **El contador que dispara el golpecito al mantener pulsada una
    /// tarjeta.** `sensoryFeedback` no se lanza a mano: reacciona a que este
    /// valor cambie, así que la pulsación larga lo sube en uno.
    ///
    /// Es la primera vibración del proyecto. Un toque normal NO la lleva: ahí
    /// la respuesta es la pantalla que aparece, y vibrar además sería ruido.
    /// La pulsación larga sí, porque durante medio segundo no pasa nada más y
    /// el golpe es lo único que dice "ya está, suelta".
    @State private var golpeAlPulsar = 0
    /// La plantilla centrada en el carrusel. La escribe el propio scroll; de
    /// ahí sale cuál punto se resalta. (La escribían también las flechas, que
    /// ya no existen.)
    @State private var plantillaVisible: String?
    /// **«Firmar» en el iPad** (handoff 9, 4q; Iván, 15-oct: la firma
    /// guardada). La firma ya no cuenta solo por tener un nombre escrito: hay
    /// que tocar «Firmar», que usa la firma de esa persona guardada en
    /// Ajustes o, si no hay, abre la hoja para firmar con el dedo.
    @State private var firmada = false
    @State private var firmandoCon: FirmasLocales.Firmante?
    @Environment(\.horizontalSizeClass) private var sizeClass
    /// `Paleta.sobre` no lo puede leer solo: ver su comentario.
    @Environment(\.colorScheme) private var esquema
    /// El membrete sale de Ajustes, no de esta vista. El nombre iba escrito a
    /// mano aquí y en otros nueve sitios, con DOS valores distintos —"Iglesia
    /// Getsemaní" y "Iglesia Nueva Vida"—, así que los documentos y la sidebar
    /// nombraban iglesias diferentes.
    @State private var cfg = ConfiguracionIglesiaViewModel.compartido
    private var iglesia: ConfiguracionIglesia { cfg.config }

    var body: some View {
        pantalla
        .toolbar { barra }
        .task { await vm.cargar(); await cfg.cargar() }
        // **El tirón NO va aquí.** Puesto sobre la pantalla lo recogía el
        // carrusel, que es horizontal, y la tarjeta se arrastraba arriba y
        // abajo. Va sobre las dos listas verticales, que es donde se tira.
        .recargaAlSincronizar { await vm.cargar() }
        .sheet(isPresented: $mostrarNueva) {
            NuevaCartaSheet { datos in
                vm.nuevaCarta(datos)
            }
        }
    }

    // MARK: - Pantalla

    /// **Teléfono de verdad, no solo ancho compacto.** El carrusel es un
    /// rediseño de iPhone; el iPad se queda exactamente como estaba, también
    /// en Slide Over, donde el `sizeClass` sí es compacto pero la pantalla
    /// sigue siendo la del iPad.
    private var compacto: Bool {
        sizeClass == .compact && UIDevice.current.userInterfaceIdiom == .phone
    }

    @ViewBuilder
    private var pantalla: some View {
        if compacto {
            // **Título grande, y el segmentado sigue en la barra.** Lo pidió
            // Iván sobre la captura: el hueco de arriba estaba vacío y la
            // pantalla no decía cómo se llama, porque el segmentado ocupa el
            // sitio del título EN LÍNEA. El grande es otro elemento, debajo de
            // la barra, así que caben los dos.
            contenidoTelefono
                .encabezadoNav(L.t("Cartas y traslados", "Letters & transfers"), nil)
                .navigationBarTitleDisplayMode(.large)
                .navigationDestination(isPresented: $panelAbierto) {
                    detalleColumna
                        .navigationBarTitleDisplayMode(.inline)
                }
        } else {
            // iPad: sin tocar.
            // Desde el handoff 9 (4q): plantillas agrupadas y la ficha con los
            // campos antes que la vista previa.
            GeometryReader { geo in
                if geo.size.width >= Esp.anchoMaestroDetalle {
                    HStack(spacing: 0) {
                        listaIPad
                            .frame(width: Esp.columnaLista(geo.size.width))
                        Divider()
                        fichaIPad
                    }
                } else {
                    listaIPad
                        .navigationDestination(isPresented: $panelAbierto) {
                            fichaIPad
                                .navigationBarTitleDisplayMode(.inline)
                        }
                }
            }
            .encabezadoNav(L.t("Cartas y traslados", "Letters & transfers"),
                           L.t("Plantillas, cartas emitidas y traslados", "Templates, issued letters & transfers"))
            // En la barra, como Depósitos: ver `ActasView`.
            .toolbarTitleDisplayMode(.inlineLarge)
        }
    }

    @ToolbarContentBuilder
    private var barra: some ToolbarContent {
        // **El segmentado se queda `Picker` y NO se envuelve en cristal**: en
        // el `toolbar` el sistema ya le pone su cápsula, y cristal dentro de
        // cristal es lo que Apple desaconseja. (En una `safeAreaBar` sería al
        // revés, ver Agenda.)
        //
        // Cápsulas en el teléfono: segmentado, `Nuevo` y el botón de volver.
        // Tres de las cuatro que caben — el sistema tira la quinta sin avisar.
        if compacto {
            ToolbarItem(placement: .title) {
                pickerPestaña.frame(maxWidth: 210)
            }
        }
        ToolbarItem(placement: .topBarTrailing) { botonNuevo }
    }

    private var botonNuevo: some View {
        Button { mostrarNueva = true } label: {
            Label(L.t("Nuevo", "New"), systemImage: "plus")
        }
        // **Sin `.buttonStyle(.glass)`: en una barra la cápsula la pone el
        // sistema.** Es la misma regla que ya obligaba a dejar el segmentado
        // como `Picker` en el `toolbar` —"glass dentro de glass es lo que Apple
        // desaconseja"—, escrita para los segmentados y nunca aplicada a los
        // botones. Lo cazó Iván en una captura, rodeando dos cápsulas donde
        // debía haber una.
        //
        // Comprobado quitándolo en una copia: sin él el símbolo queda dentro de
        // la cápsula del sistema, y con él aparece un segundo anillo dentro del
        // primero. También explica el "bulto gris más grande que el botón" al
        // pulsar, que estaba anotado como rareza de iOS 26: era la cápsula del
        // sistema asomando por detrás de la nuestra.
        //
        // El `.tint` SÍ se queda: es lo que colorea el símbolo.
        .tint(Paleta.brand)
    }

    private var pickerPestaña: some View {
        Picker(L.t("Página", "Page"), selection: $pestaña) {
            Text(L.t("Plantillas", "Templates")).tag(PestañaCartas.plantillas)
            Text(L.t("Emitidas", "Issued")).tag(PestañaCartas.emitidas)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }

    // MARK: - Teléfono

    @ViewBuilder
    private var contenidoTelefono: some View {
        switch pestaña {
        case .plantillas: paginaPlantillas
        case .emitidas:   paginaEmitidas
        }
    }

    private var paginaPlantillas: some View {
        GeometryReader { geo in
            // La tarjeta del diseño mide 340 pt sobre un teléfono de 402. El
            // recorte era de 96 —48 a cada lado— para dejar sitio a las
            // flechas; sin ellas vuelve al margen del diseño, 32, y la tarjeta
            // recupera los 48 pt de ancho que había cedido. El tope de 340
            // solo actúa en pantallas muy anchas.
            let lado = min(340, geo.size.width - 64)
            // El hueco entre tarjetas es el doble del margen lateral: así la
            // vecina cae JUSTO fuera de la pantalla y solo asoma mientras se
            // arrastra, que es lo que pide el diseño.
            let margen = max(0, (geo.size.width - lado) / 2)
            // **Un contenedor vertical para que la barra tenga a qué
            // engancharse.** El título grande sale un segundo tarde al entrar
            // —y otra vez al salir y volver—, y esta página no tenía ni un
            // scroll vertical: su único descendiente desplazable es el
            // carrusel, que es HORIZONTAL. La barra se enganchaba a él, y al
            // llegar las tarjetas de golpe —`cargar()` es asíncrono—
            // recalculaba.
            //
            // Es la misma trampa que ya está documentada en
            // `NavHeader.tironDeRefresco`: el carrusel es el primer contenedor
            // desplazable que SwiftUI encuentra, y allá se llevó el
            // `refreshable` de un ancestro. Aquí se lleva el título.
            //
            // **No cambia la geometría**: el `VStack` conserva su
            // `.frame(height: geo.size.height)`, así que el contenido mide
            // exactamente el hueco y no hay nada que desplazar. El
            // `scrollBounceBehavior` quita el rebote que un `ScrollView` daría
            // igualmente con el contenido justo.
            //
            // Y de propina arregla la trampa de origen: si algún día alguien
            // pone `sincronizable()` sobre esta pantalla, el `refreshable` lo
            // recogerá ESTE contenedor y no el carrusel.
            ScrollView(.vertical) {
                VStack(spacing: 0) {
                Spacer(minLength: 12)
                // Los puntos van pegados a la tarjeta, no al borde de la
                // pantalla: numeran el carrusel, así que se leen con él.
                //
                // **Y el resumen va con ellos, por lo mismo.** Estaba pegado
                // arriba, bajo la barra. Medido sobre una captura del iPhone:
                // alineado no estaba mal —su borde izquierdo cae en el mismo
                // píxel que el de la cápsula de volver—, el problema era la
                // DISTANCIA: unos 300 pt por encima de la tarjeta que cuenta,
                // con el tercio de arriba vacío, y siendo además el único
                // texto de la pantalla en el sitio donde el ojo busca un
                // título —que aquí no hay, porque el segmentado ocupa su
                // hueco—. Es la misma regla que ya aplicó Aportantes al meter
                // su conteo dentro de la etiqueta que filtra: el número lo
                // dice quien lo produce, y aquí quien lo produce es el
                // carrusel.
                VStack(spacing: 10) {
                    // **El rótulo del carrusel, encima de lo que rotula.**
                    // Iván lo pidió en ese hueco, no pegado al título, y así
                    // se arregla solo el problema que tenía como subtítulo de
                    // la barra: viviendo DENTRO de la página de plantillas no
                    // viaja a Emitidas, donde pedir que elijas una plantilla
                    // sobre una lista de cartas ya emitidas sería mentira.
                    //
                    // Y no va en `navigationSubtitle`: con un título grande y
                    // un `ToolbarItem(placement: .title)` a la vez, el nativo
                    // sale DOS veces —centrado bajo el segmentado y otra vez
                    // bajo el título—. Se vio en la captura.
                    //
                    // Centrado, que es como va el recuento de debajo: el
                    // bloque queda rotulado arriba y contado abajo.
                    Text(L.t("Elige una plantilla", "Choose a template"))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding(.bottom, 2)
                    carrusel(lado: lado, margen: margen)
                    puntosCarrusel
                    resumenPlantillas
                        .padding(.horizontal, Esp.pantalla)
                    if let motivo = vm.motivoDelRespaldo {
                        avisoDeRespaldo(motivo)
                            .padding(.horizontal, Esp.pantalla)
                    }
                }
                Spacer(minLength: 12)
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(Color(.systemGroupedBackground))
        // La plantilla centrada tiene que existir: las de la iglesia llegan
        // del web y pueden cambiar de una sincronización a otra, así que si la
        // que estaba centrada desaparece, el carrusel vuelve a la primera.
        .onChange(of: vm.plantillas, initial: true) { _, nuevas in
            if plantillaVisible == nil
                || !nuevas.contains(where: { $0.id == plantillaVisible }) {
                plantillaVisible = nuevas.first?.id
            }
        }
    }

    /// "12 plantillas · 6 emitidas en septiembre". Las dos cifras son cuentas
    /// sobre los datos cargados, no texto fijo: el número de plantillas lo pone
    /// la iglesia desde el web, y el de emitidas se filtra por el mes corriente
    /// —la lista de abajo las trae todas—.
    ///
    /// **Un solo `Text` y no un `HStack` de tres.** Al bajar bajo los puntos deja
    /// de ir alineado a la izquierda y pasa a ir centrado con ellos, y un
    /// `HStack` de tres `Text` centrado no sabe partirse: con el texto en AX1
    /// recorta el mes en vez de pasar a dos renglones. Concatenados se
    /// en uno solo se comporta como un párrafo —envuelve y se centra— sin
    /// perder el punto en `tertiary`, que es lo único que el `HStack` daba a
    /// cambio.
    private var resumenPlantillas: some View {
        // Interpolando un `Text` dentro de otro, que es lo que sustituye al
        // `Text + Text`: el `+` quedó obsoleto en iOS 26 y este proyecto
        // compila sin avisos, que es una propiedad que cuesta recuperar.
        let cuantas = vm.plantillas.count == 1
            ? L.t("1 plantilla", "1 template")
            : L.t("\(vm.plantillas.count) plantillas", "\(vm.plantillas.count) templates")
        let cuantasEmitidas = L.t("\(emitidasEsteMes) emitidas en \(Fechas.mes(Date()))",
                                  "\(emitidasEsteMes) issued in \(Fechas.mes(Date()))")
        return Text("\(cuantas)\(Text(" · ").foregroundStyle(Color(.tertiaryLabel)))\(cuantasEmitidas)")
            .font(.footnote)
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
    }

    /// **Estas no son las de la iglesia.** Se enseña cuando la tabla
    /// `plantilla` está vacía y el carrusel cayó en los tipos del `enum`:
    /// traen el nombre y nada más, así que redactar con una de ellas da una
    /// carta en blanco y quien la abre tiene que saberlo ANTES de elegirla.
    ///
    /// Sin el respaldo esto era un carrusel vacío y "0 templates", que se lee
    /// como que la iglesia borró sus plantillas. Sin el aviso sería peor: una
    /// lista de plantillas que parecen suyas y no lo son.
    ///
    /// **Y dice CUÁL de los dos vacíos es.** "No han bajado todavía" manda a
    /// mirar la red; "esta iglesia no tiene" manda a mirar la cuenta. Dar el
    /// primero cuando el caso es el segundo es mandar a buscar donde no está,
    /// y eso pasó de verdad: ver `CatalogoPlantillas.MotivoDelRespaldo`.
    private func avisoDeRespaldo(_ motivo: CatalogoPlantillas.MotivoDelRespaldo) -> some View {
        let texto = switch motivo {
        case .noHanBajado:
            L.t("Tipos genéricos: las plantillas de la iglesia no han bajado todavía",
                "Generic types: the church's templates haven't synced yet")
        case .laIglesiaNoTiene:
            L.t("Tipos genéricos: esta iglesia no tiene plantillas propias",
                "Generic types: this church has no templates of its own")
        }
        return Label(texto, systemImage: "exclamationmark.triangle")
            .font(.caption)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .labelStyle(.titleAndIcon)
    }

    /// El carrusel **abraza su alto**: sin `fixedSize` el `ScrollView` se come
    /// todo el hueco que le ofrece el `VStack` y los puntos se iban al borde
    /// de la pantalla, lejos de la tarjeta que numeran.
    private func carrusel(lado: CGFloat, margen: CGFloat) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: margen * 2) {
                ForEach(vm.plantillas) { plantilla in
                    tarjetaPlantilla(plantilla, lado: lado)
                        .id(plantilla.id)
                }
            }
            .scrollTargetLayout()
            .padding(.horizontal, margen)
            // **Sitio para la sombra, y medido.** Un `ScrollView` recorta su
            // contenido a su propio marco, así que la sombra sobrevive solo
            // hasta donde llegue este relleno. Con 12 pt bastaba para la
            // sombra de antes; con las dos nuevas no: medido sobre la captura,
            // el degradado bajaba de (186,186,190) a (213,213,217) y a los
            // 12.1 pt saltaba de golpe al fondo. Un corte seco, no un
            // desvanecido.
            //
            // **El alcance se MIDE, no se calcula.** Primero se pusieron 16 y
            // 44, sacados de `radius ± y`. Seguía cortando, y Iván lo volvió a
            // ver: un desenfoque gaussiano llega bastante más lejos que su
            // radio. La sombra anterior necesitaba 43.6 pt arriba y 73.8 abajo;
            // la densa de `sombraFlotante` sobre el cristal —que suma la suya—
            // llega a **64.4 pt hacia arriba y 112.8 hacia abajo** (medido
            // sobre la captura). De ahí 80 y 128: 16 pt de margen cada uno,
            // porque 64/112 lo dejaban justo en el corte.
            //
            // El síntoma de que falta sitio es un SALTO SECO al color del
            // fondo en vez de un degradado; con 16/44 saltaba desde
            // (236,236,241) y (235,235,240). Ahora el último valor antes del
            // fondo es (241,241,246), a un punto de él.
            //
            // Lo corta el `ScrollView`, no el fondo: el fondo va detrás y es
            // opaco, `systemGroupedBackground`. Reportes no tiene el problema
            // porque sus tarjetas van en un `VStack` — medido, 75.2 pt de
            // desvanecido completo.
            .padding(.top, 80)
            .padding(.bottom, 128)
        }
        .scrollTargetBehavior(.viewAligned)
        .scrollPosition(id: $plantillaVisible)
        .scrollIndicators(.hidden)
        .fixedSize(horizontal: false, vertical: true)
        // **Y el hueco de la sombra se devuelve al reparto.** El relleno de
        // arriba es para DIBUJAR; si además ocupara sitio, los puntos se irían
        // 32 pt más abajo y dejarían de estar pegados a la tarjeta, que es lo
        // único para lo que sirven. El negativo recorta lo que la vista ocupa
        // sin tocar lo que el `ScrollView` recorta, que sigue siendo su marco
        // con el relleno dentro.
        .padding(.top, -64)
        .padding(.bottom, -116)
        // Una vez aquí y no dieciséis veces, una por tarjeta.
        .sensoryFeedback(.impact, trigger: golpeAlPulsar)
        // **Sin flechas.** Se montaban sobre la tarjeta: medido sobre la
        // captura, la flecha ocupaba de 8.1 a 71 pt y la tarjeta empezaba en
        // 48 —23 pt de solape a cada lado—. El hueco reservado se había
        // calculado en 48, pero la cápsula de cristal mide 63 de ancho, no los
        // 38 del `frame`. Sobre la tarjeta blanca no se veía; sobre el color
        // sí, y en oscuro parecían un borrón gris encima del morado.
        //
        // Se quitan en vez de estrecharles sitio: el carrusel ya se arrastra
        // con el dedo y el "1 / 16" de debajo dice dónde estás, así que no
        // eran la única forma de pasar de tarjeta. Decisión de Iván, con las
        // cuatro salidas medidas delante.
    }

    /// **Puntos siempre, también con dieciséis.** Aquí había un "1 / 16" en
    /// texto porque dieciséis círculos a mano no caben; `PuntosDePagina` usa el
    /// `UIPageControl` de UIKit, que encoge los de los extremos en vez de
    /// desbordarse —es lo que hace la galería de widgets de iOS, que es de
    /// donde salió la idea— y de paso devuelve el "página 1 de 16" de VoiceOver
    /// que se fue con las flechas.
    private var puntosCarrusel: some View {
        PuntosDePagina(total: vm.plantillas.count, actual: Binding(
            get: { indiceVisible },
            set: { i in
                guard vm.plantillas.indices.contains(i) else { return }
                withAnimation(.snappy) { plantillaVisible = vm.plantillas[i].id }
            }))
    }

    private var indiceVisible: Int {
        guard let id = plantillaVisible,
              let i = vm.plantillas.firstIndex(where: { $0.id == id }) else { return 0 }
        return i
    }

    /// La tarjeta del carrusel. Enseña **el nombre que la iglesia le puso**,
    /// como la fila del iPad; el icono, la descripción y la pista salen del
    /// tipo, que es lo que los tiene.
    private func tarjetaPlantilla(_ plantilla: Plantilla, lado: CGFloat) -> some View {
        let tipo = plantilla.tipo
        let veces = usos(de: tipo)
        let tono = color(de: tipo)
        // **Un `Button` de verdad, no una forma con un gesto encima.** La
        // tarjeta traía de fábrica un botón reconstruido a mano: el aspecto, el
        // estado de pulsado (`@State pulsada` + `onPressingChanged` +
        // `scaleEffect`), el área tocable (`contentShape` + `onTapGesture`) y
        // hasta la semántica para VoiceOver (`accessibilityAddTraits(.isButton)`
        // + `accessibilityAction`). Cuatro cosas que un `Button` da gratis.
        //
        // Durante meses esta tarjeta NO fue de cristal, con tres motivos
        // escritos: "Redactar" iba en `.glassProminent` (cristal dentro de
        // cristal), el fondo plano no da nada que refractar, y "`.glass` no
        // usa el tinte (medido el 16-sep)". El primero ya no aplica —la
        // cápsula es opaca—, el segundo sigue siendo cierto, y el tercero era
        // de `.buttonStyle(.glass)`: `glassEffect(.tint)` sí conserva el tono,
        // medido el 18-sep. Ahora es de cristal por decisión de Iván; ver el
        // comentario del `glassEffect` más abajo.
        // **La tarjeta ES el color**, como las de Reportes y como los widgets
        // de color de iOS. La tinta la calcula `Paleta.sobre` por luminancia,
        // y aquí eso no es un lujo: de los siete tonos, CUATRO —cian, naranja,
        // azul cielo y ámbar— piden tinta negra y tres la piden blanca.
        // Escribir `.white` a mano habría dejado cuatro tarjetas ilegibles.
        let tinta = Paleta.sobre(tono, esquema)
        return Button { abrir(plantilla) } label: {
        VStack(alignment: .leading, spacing: 16) {
            // `.top` y no el centro: con un nombre de dos renglones —"Recommendation
            // letter"— el icono se quedaba flotando a media altura en vez de
            // arrancar con la primera línea, que es como lo hace el widget.
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: tipo.icono)
                    .font(.system(size: 26))
                    .frame(width: 60, height: 60)
                    .background(tinta.opacity(0.18),
                                in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                VStack(alignment: .leading, spacing: 4) {
                    Text(plantilla.titulo)
                        .font(.title3.weight(.bold))
                        .lineLimit(2).minimumScaleFactor(0.8)
                    Text(tipo.subtitulo)
                        .font(.subheadline).opacity(0.85)
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
            }
            // **El contador pierde su cápsula, y es una medida, no un gusto.**
            // Era `tono.opacity(0.15)` sobre blanco; sobre el color tendría que
            // ser `tinta.opacity(...)`, y eso aclara el fondo bajo su propio
            // texto: medido, lo mejor que da es 3.50:1 —con 0.18, y empeora al
            // subirlo—. Sin fondo, el texto va directo sobre el tono, que es
            // donde ya está medido entre 5.03 y 10.21. Misma razón por la que
            // la cápsula de Redactar es OPACA.
            HStack(spacing: 6) {
                if veces > 0 {
                    Text(veces == 1 ? L.t("Usada 1 vez", "Used once")
                                    : L.t("Usada \(veces) veces", "Used \(veces) times"))
                        .font(.caption.weight(.semibold))
                }
                Text(pista(de: tipo))
                    .font(.caption).opacity(0.85).lineLimit(1)
            }
            botonRedactar(plantilla, tono: tono, tinta: tinta)
        }
        .foregroundStyle(tinta)
        .padding(20)
        // **Ancho el del carrusel; el alto, el del contenido.** Era cuadrada
        // —`minHeight: lado`— con todo centrado. Con el reparto del widget
        // —cabecera arriba, cápsula abajo— el cuadrado dejaba un tercio vacío,
        // y un `Spacer` para rellenarlo es justo lo que se probó en Reportes y
        // salió mal: es voraz, y dentro de un `ScrollView` con
        // `fixedSize(vertical:)` pide alto infinito.
        .frame(width: lado, alignment: .leading)
        // **Cristal de verdad, con NUESTRO tono.** Decisión de Iván tras ver
        // tres experimentos medidos: el cristal sin tinte pierde el color y el
        // título queda a 1.04:1; con `.tint(.blue)` del sistema conserva el
        // azul pero el título da 3.57:1 —ningún color de sistema llega a 4.5
        // contra blanco—; con `.tint(tono)` de nuestra paleta oscurecida el
        // cuerpo sale al píxel del tono, (123,57,236) por (124,58,237). Radio
        // 28, como siempre.
        //
        // El filo lo pone el material —por eso no lleva trazo dibujado—,
        // más suave que el trazo que había (+36 contra +81 en verde). La sombra
        // sigue siendo la nuestra: la del cristal es de un ~19 %.
        //
        // **Y sin `rotation3DEffect`, que se probó y hay que dejarlo escrito:**
        // cristal + giro 3D infla la tarjeta de 329 a más de 375 pt de ancho
        // —se sale del iPhone—, la monta sobre los puntos y en claro oscurece
        // el cuerpo a (92,26,204). Cada cosa funciona sola; juntas no. Iván
        // eligió el material. Reportes se queda opaca por decisión suya.
        .glassEffect(.regular.tint(tono), in: .rect(cornerRadius: 28, style: .continuous))
        .sombraFlotante()
        }
        // El hundido, ahora en un `ButtonStyle` compartido: la vista deja de
        // llevar un `@State` con el id de la tarjeta apretada, que no era suyo.
        .buttonStyle(.tarjeta)
        // **El toque se queda.** Mantener pulsado es un atajo que se suma,
        // nunca la única forma de abrir: quien usa VoiceOver, o a quien le
        // cuesta sostener el dedo quieto medio segundo, se quedaría sin poder
        // redactar una carta. Va como gesto SIMULTÁNEO para no comerse el
        // toque normal del botón.
        .simultaneousGesture(
            LongPressGesture().onEnded { _ in
                golpeAlPulsar += 1
                abrir(plantilla)
            }
        )
        // **La tarjeta entera se lee de una.** Sin esto el lector recitaba
        // cuatro trozos sueltos —nombre, descripción, pista—. Lo que ya NO hace
        // falta es decir que es un botón ni darle una acción a mano: siéndolo
        // de verdad, eso viene puesto.
        .accessibilityElement(children: .combine)
    }

    /// **La cápsula de Redactar, opaca.** Rellena de `tinta` con el rótulo en
    /// `tono`, igual que en Reportes: una translúcida aclara el fondo bajo su
    /// propio texto y hunde el contraste. Así se queda en la cifra ya medida
    /// del par tono/tinta.
    ///
    /// Se mantiene el alto de 44, que es el mínimo de Apple para algo que se
    /// toca, y el ancho al texto y no a la tarjeta.
    private func botonRedactar(_ plantilla: Plantilla, tono: Color, tinta: Color) -> some View {
        Button { abrir(plantilla) } label: {
            Text(L.t("Redactar", "Compose"))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(tono)
                .padding(.horizontal, 26)
                .frame(minHeight: 44)
                .background(tinta, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    /// Cuántas cartas de este tipo se han emitido. **Es una cuenta sobre las
    /// emitidas cargadas**, no un contador guardado: la tabla `plantilla` no
    /// lleva ninguno, y `CartaEmitida` sí lleva el tipo.
    private func usos(de tipo: TipoPlantilla) -> Int {
        vm.emitidas.filter { $0.tipo == tipo }.count
    }

    /// `fechaEmision` es `"YYYY-MM-DD"` como en el web, así que el mes corriente
    /// es un prefijo y no hace falta convertirla a `Date`.
    private var emitidasEsteMes: Int {
        let mes = Fechas.claveMes()
        return vm.emitidas.filter { $0.fechaEmision.hasPrefix(mes) }.count
    }

    /// **El color de la tarjeta, por tipo de plantilla.** Sale de la paleta de
    /// categorías que la app ya tiene —los siete acentos que pintan la dona de
    /// ingresos, la agenda y las categorías propias—, no de colores nuevos:
    /// esos siete llevan variante oscura en el catálogo (`TamioCat1`…`Cat6`), y
    /// un tono inventado aquí no la tendría y se leería mal sobre negro.
    ///
    /// El reparto agrupa por para qué sirve la carta, no una por color: con
    /// dieciséis tipos y siete acentos, repartirlos al azar haría que dos
    /// cartas que no se parecen en nada salieran del mismo color por
    /// casualidad, y que dos hermanas salieran distintas.
    private func color(de tipo: TipoPlantilla) -> Color {
        switch tipo {
        // Lo que acredita pertenencia a la iglesia: el verde de la casa.
        case .certificadoMiembro, .certificacion, .certificadoServicio:
            return Paleta.brand
        // Movimiento entre congregaciones.
        case .traslado, .presentacion, .bienvenida:
            return Paleta.cian
        // Lo que se emite hacia fuera sobre la conducta de alguien.
        case .recomendacion, .buenaConducta:
            return Paleta.morado
        // Cargos y reconocimientos.
        case .nombramiento, .reconocimiento:
            return Paleta.ambar
        // Trato con personas e instituciones. La del salario va a un
        // arrendador, un banco o una oficina: hacia fuera, como estas.
        case .invitacion, .agradecimiento, .salarioPastoral:
            return Paleta.naranja
        // Trámites y sacramentos con fecha.
        case .bautismo, .autorizacion, .solicitud:
            return Paleta.azulCielo
        // Sin plantilla: sin color propio.
        //
        // **Pero no `Paleta.pizarra` tal cual.** Medido, es el ÚNICO de los
        // siete que no llega como fondo de tarjeta: 4.76:1 con tinta blanca en
        // claro, contra la meta de 5. Se usa el mismo par oscurecido que la
        // pasada de placas ya calculó para él —claro `#617087`, 5.03:1— y en
        // oscuro se deja el de categoría, que da 6.65 y tiene más margen.
        case .personalizada:
            return Paleta.placa(claro: 0x617087, oscuro: 0x94A3B8)
        }
    }

    /// La pista chica de la tarjeta. **Sale del mismo reparto que pone los
    /// nombres de los campos del formulario** (`labelCampo2`), no de una tabla
    /// aparte: así no puede prometer un dato que la carta luego no pida.
    private func pista(de tipo: TipoPlantilla) -> String {
        switch tipo {
        case .traslado:   return L.t("Pide iglesia destino", "Needs destination church")
        case .bautismo:   return L.t("Pide fecha y oficiante", "Needs date and officiant")
        case .bienvenida: return L.t("Pide iglesia de procedencia", "Needs previous church")
        case .salarioPastoral: return L.t("Pide pastor y salario", "Needs pastor and salary")
        default:          return L.t("Pide destinatario", "Needs a recipient")
        }
    }

    private var paginaEmitidas: some View {
        List {
            ForEach(vm.emitidas) { carta in
                filaEmitida(carta)
            }
        }
        .tironDeRefresco { await vm.cargar() }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Paleta.sueloLista(columna: false))
        .overlay {
            // **La lista trae TODAS las emitidas, no las del mes.** La cabecera
            // que tenía decía "Emitidas este mes" sobre una lista sin filtrar:
            // al pasar a página propia se queda con el nombre que sí es cierto,
            // y la cuenta del mes vive en el resumen de Plantillas.
            if vm.emitidas.isEmpty && !vm.cargando {
                ContentUnavailableView(
                    L.t("Sin cartas emitidas", "No issued letters"),
                    systemImage: "tray",
                    description: Text(L.t("Las cartas que firmes y emitas aparecerán aquí.",
                                          "Letters you sign and issue will appear here."))
                )
            }
        }
    }

    private func abrir(_ plantilla: Plantilla) {
        vm.seleccionar(plantilla)
        panelAbierto = true
    }

    private var firmaAlertTitulo: String {
        vm.carta.camposCompletos < vm.carta.camposTotales
            ? L.t("Campos incompletos", "Incomplete fields")
            : L.t("Firmar y enviar", "Sign & send")
    }
    private var firmaAlertMensaje: String {
        guard vm.carta.camposCompletos == vm.carta.camposTotales else {
            return L.t("Faltan \(vm.carta.camposTotales - vm.carta.camposCompletos) campo(s) por completar antes de firmar.",
                       "\(vm.carta.camposTotales - vm.carta.camposCompletos) field(s) must be completed before signing.")
        }
        let queda = L.t("La carta quedará registrada y se añadirá al historial de emitidas.",
                        "The letter will be recorded and added to the issued history.")
        guard !variablesEnBlanco.isEmpty else { return queda }
        let cuales = VariablesCarta.frase(variablesEnBlanco)
        return variablesEnBlanco.count == 1
            ? L.t("Se emitirá sin \(cuales): la plantilla la nombra y no hay valor, así que desaparece del texto sin dejar hueco. \(queda)",
                  "It will be issued without \(cuales): the template names it and there is no value, so it vanishes from the text leaving no gap. \(queda)")
            : L.t("Se emitirá sin \(cuales): la plantilla las nombra y no hay valores, así que desaparecen del texto sin dejar hueco. \(queda)",
                  "It will be issued without \(cuales): the template names them and there are no values, so they vanish from the text leaving no gap. \(queda)")
    }

    /// **Las `{{variables}}` que van a salir en blanco.** Los cuatro campos que
    /// `emitirCarta()` guarda resueltos, medidos con el mismo contexto que ella
    /// usa —si se midiera con otro, el aviso hablaría de una carta distinta de
    /// la que se guarda—.
    ///
    /// El aviso va aquí, en el último paso antes de firmar, porque después ya
    /// no se sabe: la carta se guarda con las variables sustituidas y una que
    /// no tenía valor no deja rastro ninguno. Ver `VariablesCarta.faltantes`.
    private var variablesEnBlanco: [String] {
        VariablesCarta.faltantes(
            en: [vm.carta.asunto, vm.carta.saludo, vm.carta.cuerpoTexto, vm.carta.cierre],
            contexto: vm.carta.contextoVariables(iglesia))
    }

    // MARK: - Lista

    private func filaEmitida(_ carta: CartaEmitida) -> some View {
        HStack(spacing: 12) {
            Avatar(iniciales: carta.iniciales, color: Paleta.brand, lado: 34)
            Text(carta.persona)
                .font(.subheadline).lineLimit(1)
            Spacer()
        }
        .padding(.vertical, 9)
        .filaDeLista(seleccionada: false, columna: sizeClass == .regular)
    }

    // MARK: - Detalle

    private var detalleColumna: some View {
        conPreviaYFirma(detalleTelefono)
    }

    private var detalleTelefono: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // Progreso campos
                HStack(spacing: 10) {
                    Text(L.t("Campos: \(vm.carta.camposCompletos) de \(vm.carta.camposTotales) completos",
                             "Fields: \(vm.carta.camposCompletos) of \(vm.carta.camposTotales) complete"))
                        .font(.subheadline).foregroundStyle(.secondary)
                        // En una línea: con los dos botones al lado se partía
                        // por la mitad de la cifra —"Fields: 1 of" / "4
                        // complete"—, que es justo donde no se puede cortar.
                        .lineLimit(1).minimumScaleFactor(0.75)
                    Spacer()
                    // Pintados a mano: el primario iba con `Paleta.brand` de
                    // fondo y el texto en blanco, los mismos ~2.4:1 en oscuro
                    // que se quitaron del resto de la app. Ahora son botones de
                    // verdad, con el estilo que ya llevan los demás: glass con
                    // el verde de marca el que actúa, glass en gris el otro.
                    Button { mostrarPrevia = true } label: {
                        Text(L.t("Vista previa", "Preview"))
                            .font(.subheadline.weight(.medium)).lineLimit(1)
                    }
                    .buttonStyle(.glass).tint(Color.secondary).fixedSize()
                    Button { mostrarFirmaAlert = true } label: {
                        Text(L.t("Firmar y enviar", "Sign & send"))
                            .font(.subheadline.weight(.semibold)).lineLimit(1)
                    }
                    .buttonStyle(.glass).tint(Paleta.brand).fixedSize()
                }

                // Preview de la carta
                Tarjeta {
                    VStack(alignment: .leading, spacing: 16) {
                        // Encabezado de la iglesia
                        VStack(alignment: .center, spacing: 3) {
                            // Centrado y encima del nombre: la carta encabeza
                            // centrada, al contrario que los reportes.
                            LogoMembrete(alto: 44)
                            Text(iglesia.nombre)
                                .font(.subheadline.weight(.bold))
                            Text(iglesia.ubicacionLegible)
                                .font(.caption).foregroundStyle(.secondary)
                            // **La fecha de emisión de ESTA carta.** Estaba
                            // escrita a mano —"20 de agosto de 2026"—, así que
                            // la previa del detalle fechaba en agosto una carta
                            // de cualquier día. Es la misma fecha que imprime
                            // `CartaHojaPDF`: la del formulario, no la de hoy.
                            Text(Fechas.diaLegibleLargo(vm.carta.fechaEmision))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)

                        Divider()

                        // Cuerpo
                        Text(cuerpoPlantilla)
                            .font(.subheadline)
                            .lineSpacing(5)

                        Divider()

                        // Firma
                        Text(vm.carta.firma)
                            .font(.subheadline.weight(.medium))
                    }
                }

                // Campos del formulario
                Tarjeta {
                    VStack(alignment: .leading, spacing: 0) {
                        TituloSeccion(texto: L.t("CAMPOS DE LA CARTA", "LETTER FIELDS"))
                            .padding(.bottom, 12)
                        campoFila(labelCampo1, $vm.carta.aportante)
                        Divider()
                        // **La del salario pide sus cuatro**, que no son los de
                        // las demás: ver `CartaEnEdicion.camposQueCuentan`.
                        if vm.carta.tipo == .salarioPastoral {
                            campoFila(L.t("Salario", "Salary"), $vm.carta.salario,
                                      marcador: L.t("$700 semanales", "$700 per week"))
                            Divider()
                            campoFila(L.t("Iglesia", "Church"), $vm.carta.iglesiaPropia)
                            Divider()
                            campoFila(L.t("Firma (tesorero)", "Signature (treasurer)"), $vm.carta.firma)
                        } else {
                            campoFila(labelCampo2, $vm.carta.iglesiaDestino)
                            Divider()
                            campoFila(labelCampo3, $vm.carta.miembroDesde)
                            Divider()
                            campoFila(L.t("Firma (pastor)", "Signature (pastor)"), $vm.carta.firma)
                        }
                    }
                }
            }
            .padding(Esp.panel)
        }
        .background(Color(.systemGroupedBackground))
        // **La alerta y la previa cuelgan del EDITOR, no de la raíz.**
        //
        // Estaban en la vista raíz de `CartasView`, y el botón que las dispara
        // vive aquí, en una pantalla EMPUJADA con `navigationDestination`. Una
        // alerta colgada de una vista que ya no es la de arriba no se presenta:
        // se queda esperando. El síntoma que vio Iván es exactamente ese —tocar
        // "Firmar y enviar" no hacía nada, y el aviso aparecía de golpe al
        // volver atrás, encima del carrusel de plantillas—.
        //
        // La previa tenía el mismo defecto de origen y se mueve con ella.
    }

    /// La vista previa y el aviso de «Firmar y enviar», para la ficha del
    /// teléfono y la del iPad.
    fileprivate func conPreviaYFirma<V: View>(_ v: V) -> some View {
        v
        .sheet(isPresented: $mostrarPrevia) {
            VistaPreviaSheet(carta: vm.carta,
                             tipo: vm.plantillaSeleccionada,
                             cuerpo: cuerpoPlantilla)
        }
        .alert(firmaAlertTitulo, isPresented: $mostrarFirmaAlert) {
            if vm.carta.camposCompletos < vm.carta.camposTotales {
                Button(L.t("Aceptar", "OK"), role: .cancel) { }
            } else {
                Button(L.t("Cancelar", "Cancel"), role: .cancel) { }
                Button(L.t("Firmar y emitir", "Sign & issue")) {
                    Task {
                        // **El cuerpo que se ve es el que se guarda.** La
                        // previa de arriba dibuja `cuerpoPlantilla`, que cuando
                        // la carta no trae texto propio cae en el párrafo
                        // escrito aquí; `emitirCarta` guardaba `cuerpoTexto` a
                        // secas. Abrir una plantilla GENÉRICA desde la lista
                        // —las de respaldo de §0.-19 no traen cuerpo— y firmar
                        // emitía una carta con el cuerpo VACÍO, después de
                        // haber enseñado el párrafo entero en pantalla. Y en
                        // este editor no hay campo de cuerpo donde notarlo.
                        if vm.carta.cuerpoTexto.isEmpty { vm.carta.cuerpoTexto = cuerpoPlantilla }
                        await vm.emitirCarta()
                    }
                }
            }
        } message: {
            Text(firmaAlertMensaje)
        }
    }

    private var cuerpoPlantilla: String { cuerpo { _ in "___" } }

    /// El texto de la carta con cada dato que falta escrito por `hueco`:
    /// «___» en el papel y la vista previa, y una marca en la ficha del iPad
    /// para pintarlo en naranja con su nombre.
    private func cuerpo(hueco: (String) -> String) -> String {
        let destino = vm.carta.iglesiaDestino.isEmpty ? hueco(labelCampo2) : vm.carta.iglesiaDestino
        let persona = vm.carta.aportante.isEmpty ? hueco(labelCampo1) : vm.carta.aportante
        let desde   = vm.carta.miembroDesde.isEmpty ? hueco(labelCampo3) : vm.carta.miembroDesde
        // El membrete ya salía de Ajustes y el cuerpo no: cuatro plantillas
        // certificaban pertenencia a la iglesia de maqueta. Si Ajustes no tiene
        // nombre va el hueco, como los otros tres de arriba; inventar una
        // congregación en un certificado de miembro es peor que dejarlo vacío.
        let propia  = iglesia.nombre.isEmpty ? hueco(L.t("Iglesia", "Church")) : iglesia.nombre

        // **Con las variables sustituidas.** El cuerpo de una plantilla de la
        // iglesia llega del web con `{{miembro_nombre}}` y compañía dentro, y
        // aquí se devolvía crudo: al llenar los campos de la carta, la vista
        // previa seguía diciendo "We certify that {{miembro_nombre}} is an
        // active member of {{iglesia_nombre}}". Lo vio Iván en su iPhone.
        // La del salario, con sus huecos a la vista mientras se llenan, como
        // los `___` de las demás. Solo en pantalla: al emitir, `emitirCarta`
        // resuelve con el contexto de verdad.
        var ctx = vm.carta.contextoVariables(iglesia)
        if vm.plantillaSeleccionada == .salarioPastoral {
            let nombres = ["miembro_nombre": labelCampo1, "salario": L.t("Salario", "Salary"),
                           "iglesia_nombre": L.t("Iglesia", "Church")]
            for (clave, nombre) in nombres
            where (ctx[clave] ?? "").trimmingCharacters(in: .whitespaces).isEmpty {
                ctx[clave] = hueco(nombre)
            }
        }
        if !vm.carta.cuerpoTexto.isEmpty {
            return VariablesCarta.aplicar(vm.carta.cuerpoTexto, ctx)
        }

        switch vm.plantillaSeleccionada {
        case .salarioPastoral:
            return VariablesCarta.aplicar(TextoSalarioPastoral.cuerpo, ctx)
        case .traslado:
            return L.t(
                "A la congregación hermana \(destino):\n\nPor medio de la presente hacemos constar que \(persona) ha sido miembro en plena comunión de esta congregación desde \(desde), habiendo mostrado conducta ejemplar y participación fiel.\n\nLo encomendamos a su cuidado pastoral.",
                "To the sister congregation \(destino):\n\nWe hereby certify that \(persona) has been a member in full communion of this congregation since \(desde), having shown exemplary conduct and faithful participation.\n\nWe commend them to your pastoral care."
            )
        case .certificadoMiembro:
            return L.t(
                "Certificamos que \(persona) es miembro activo de \(propia) y participa regularmente en nuestros servicios y actividades desde \(desde).",
                "We certify that \(persona) is an active member of \(propia) and regularly participates in our services and activities since \(desde)."
            )
        case .recomendacion, .buenaConducta:
            return L.t(
                "Por medio de la presente recomendamos a \(persona), quien ha sido miembro fiel de esta congregación desde \(desde), demostrando conducta cristiana ejemplar en todo momento.",
                "By means of this letter, we recommend \(persona), who has been a faithful member of this congregation since \(desde), demonstrating exemplary Christian conduct at all times."
            )
        case .presentacion:
            return L.t(
                "Tenemos el agrado de presentar a \(persona), miembro de nuestra congregación desde \(desde), a quien encomendamos fraternalmente ante \(destino).",
                "We have the pleasure of introducing \(persona), a member of our congregation since \(desde), whom we fraternally commend to \(destino)."
            )
        case .nombramiento:
            return L.t(
                "Por medio de la presente nombramos a \(persona) en el cargo de \(destino) a partir de la fecha, con las responsabilidades y atribuciones que el mismo conlleva.",
                "By means of this letter, we appoint \(persona) to the position of \(destino), effective from this date, with all responsibilities and authority that the position entails."
            )
        case .reconocimiento:
            return L.t(
                "En reconocimiento a los años de servicio fiel y dedicado, \(propia) otorga la presente distinción a \(persona), cuya entrega ha sido una bendición para esta congregación.",
                "In recognition of faithful and dedicated years of service, \(propia) bestows this distinction upon \(persona), whose commitment has been a blessing to this congregation."
            )
        case .certificadoServicio:
            return L.t(
                "Certificamos que \(persona) ha prestado servicio activo en esta congregación desde \(desde), participando fielmente en las actividades y ministerios de la iglesia.",
                "We certify that \(persona) has rendered active service in this congregation since \(desde), faithfully participating in the activities and ministries of the church."
            )
        case .bautismo:
            return L.t(
                "Hacemos constar que \(persona) recibió el bautismo en agua el \(destino), siendo \(desde) el oficiante del sacramento.",
                "We certify that \(persona) received water baptism on \(destino), with \(desde) serving as officiant of the sacrament."
            )
        case .bienvenida:
            return L.t(
                "Con gran alegría damos la bienvenida a \(persona) como nuevo miembro de \(propia). Procede de \(destino) y fue recibido el \(desde).",
                "With great joy we welcome \(persona) as a new member of \(propia). They come from \(destino) and were received on \(desde)."
            )
        default:
            return L.t(
                "La presente carta es emitida en favor de \(persona), miembro de \(propia), para los fines que estime convenientes.",
                "This letter is issued in favor of \(persona), member of \(propia), for the purposes deemed appropriate."
            )
        }
    }

    private func campoFila(_ label: String, _ binding: Binding<String>,
                           marcador: String? = nil) -> some View {
        HStack(spacing: 12) {
            Text(label)
                .font(.subheadline).foregroundStyle(.secondary)
                .frame(width: 120, alignment: .leading)
            TextField(marcador ?? label, text: binding)
                .accessibilityLabel(label)
                .font(.subheadline)
                .textFieldStyle(.plain)
        }
        .padding(.vertical, 10)
    }

    // MARK: - Labels por tipo de plantilla

    private var labelCampo1: String {
        switch vm.plantillaSeleccionada {
        case .traslado, .recomendacion, .buenaConducta, .presentacion,
             .invitacion, .agradecimiento, .autorizacion, .solicitud,
             .nombramiento, .reconocimiento, .certificadoServicio,
             .certificadoMiembro, .certificacion, .personalizada:
            return L.t("Nombre del miembro", "Member name")
        case .salarioPastoral: return L.t("Nombre del pastor", "Pastor's name")
        case .bautismo: return L.t("Nombre del bautizado", "Baptized name")
        case .bienvenida: return L.t("Nombre del nuevo miembro", "New member name")
        }
    }
    private var labelCampo2: String {
        switch vm.plantillaSeleccionada {
        case .traslado:    return L.t("Iglesia destino", "Destination church")
        case .bautismo:    return L.t("Fecha de bautismo", "Baptism date")
        case .bienvenida:  return L.t("Iglesia de procedencia", "Previous church")
        default:           return L.t("Destinatario", "Recipient")
        }
    }
    private var labelCampo3: String {
        switch vm.plantillaSeleccionada {
        case .bautismo:  return L.t("Oficiante", "Officiant")
        case .bienvenida: return L.t("Fecha de recepción", "Reception date")
        default:          return L.t("Miembro desde", "Member since")
        }
    }
}

// MARK: - Sheet: Nueva carta

private struct NuevaCartaSheet: View {
    let onGuardar: (CartaEnEdicion) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var datos = CartaEnEdicion()
    @State private var templateSeleccionada: String? = nil
    @State private var plantillas: [Plantilla] = []

    /// **El padrón de verdad.** Eran cuatro nombres a mano, y emitir una carta
    /// a quien no está en el padrón es emitirla a nadie.
    @State private var padron: [PersonaDelPadron] = []
    /// **Clave y rótulo, y se guarda la clave.** Antes se guardaba el rótulo
    /// traducido —"Miembro registrado", "Registered member"— en
    /// `destinatario_tipo`, donde el web espera una de sus seis claves
    /// (`CartaEditor.tsx`, `DESTINATARIOS`). Es el mismo fallo que el `estado`
    /// de la agenda (§0.-21). Las seis son las del web, en su orden y con sus
    /// rótulos (`i18n/es.ts`, `cartas.destinatarios`).
    private let tiposDestinatario: [(clave: String, rotulo: String)] = [
        ("miembro", L.t("Miembro registrado", "Registered member")),
        ("iglesia", L.t("Iglesia", "Church")),
        ("pastor", L.t("Pastor / ministro", "Pastor / minister")),
        ("institucion", L.t("Institución", "Institution")),
        ("externo", L.t("Persona externa", "External person")),
        ("personalizado", L.t("Personalizado", "Custom")),
    ]
    private let firmantesOpciones = [
        L.t("Pastor", "Pastor"),
        L.t("Secretaria", "Secretary"),
        L.t("Presidente", "President"),
        L.t("Tesorero", "Treasurer"),
        L.t("Otro rol", "Other role"),
    ]
    private let estadosOpciones = [
        L.t("Borrador", "Draft"),
        L.t("Listo para enviar", "Ready to send"),
        L.t("Enviado", "Sent"),
        L.t("Archivado", "Archived"),
    ]

    private var esDestinatarioMiembro: Bool {
        datos.tipoDestinatario == "miembro" || datos.tipoDestinatario.isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                seccionDocumento
                seccionDestinatario
                if datos.tipo == .salarioPastoral { seccionSalario }
                seccionContenido
                seccionFirmantes
                seccionEstado
            }
            .navigationTitle(L.t("Nueva carta", "New letter"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L.t("Cancelar", "Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L.t("Guardar borrador", "Save draft")) {
                        onGuardar(datos)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(Paleta.brand)
                }
            }
            .onAppear { aplicarAutoFill() }
            .onChange(of: datos.tipo) { _, _ in
                datos.proponerDatos(ConfiguracionIglesiaViewModel.compartido.config)
                aplicarAutoFill()
            }
        }
        // El padrón y las plantillas, al abrir la hoja: los dos selectores
        // los leen.
        .task {
            if padron.isEmpty { padron = await padronParaSelector() }
            if plantillas.isEmpty { plantillas = await repositorioPlantillas().catalogo().lista }
        }
        .hojaFormulario()
    }

    // MARK: - Sections

    @ViewBuilder
    private var seccionDocumento: some View {
        Section(L.t("DOCUMENTO", "DOCUMENT")) {
            Picker(L.t("Tipo de carta", "Letter type"), selection: $datos.tipo) {
                ForEach(TipoPlantilla.allCases) { tipo in
                    Text(tipo.titulo).tag(tipo)
                }
            }
            HStack {
                Text(L.t("Número interno", "Internal number")).foregroundStyle(.secondary)
                Spacer()
                Text(L.t("Asignado al guardar", "Assigned when saved"))
                    .font(.caption).foregroundStyle(.tertiary)
            }
            DatePicker(L.t("Fecha de emisión", "Issue date"),
                       selection: $datos.fechaEmision, displayedComponents: .date)
            TextField(L.t("Lugar de emisión · opcional", "Place of issue · optional"), text: $datos.lugarEmision)
                    // Rótulo largo: como etiqueta a la izquierda se
                    // recortaba ("Place of issue · opti…"), así que se
                    // queda de marcador y el nombre va para VoiceOver.
                    .accessibilityLabel(L.t("Lugar de emisión · opcional", "Place of issue · optional"))
                .autocorrectionDisabled()
        }
    }

    @ViewBuilder
    private var seccionDestinatario: some View {
        Section(L.t("DESTINATARIO", "RECIPIENT")) {
            Picker(L.t("Tipo de destinatario", "Recipient type"), selection: $datos.tipoDestinatario) {
                ForEach(tiposDestinatario, id: \.clave) { Text($0.rotulo).tag($0.clave) }
            }
            if esDestinatarioMiembro {
                Picker(L.t("Miembro registrado", "Registered member"),
                       selection: $datos.miembroSeleccionado) {
                    Text(L.t("Elegir miembro...", "Choose a member...")).tag("")
                    ForEach(padron) { p in Text(p.nombre).tag(p.nombre) }
                }
                .onChange(of: datos.miembroSeleccionado) { _, _ in
                    datos.asunto = asuntoAutoFill()
                    if !datos.miembroSeleccionado.isEmpty {
                        datos.aportante = datos.miembroSeleccionado
                    }
                }
            } else {
                TextField(L.t("Nombre del destinatario", "Recipient name"), text: $datos.miembroSeleccionado)
                    .accessibilityLabel(L.t("Nombre del destinatario", "Recipient name"))
                    .autocorrectionDisabled()
            }
            TextField(L.t("Dirección del destinatario · opcional", "Recipient address · optional"), text: $datos.direccionDestinatario)
                    // Rótulo largo: como etiqueta a la izquierda se
                    // recortaba ("Place of issue · opti…"), así que se
                    // queda de marcador y el nombre va para VoiceOver.
                    .accessibilityLabel(L.t("Dirección del destinatario · opcional", "Recipient address · optional"))
                .autocorrectionDisabled()
        }
    }

    /// **Lo que la carta del salario reemplaza**, además del pastor, que es
    /// el miembro de arriba. La iglesia y el tesorero salen de Ajustes y se
    /// pueden cambiar aquí.
    @ViewBuilder
    private var seccionSalario: some View {
        Section(L.t("SALARIO", "SALARY")) {
            TextField(L.t("Salario · p. ej. $700 semanales", "Salary · e.g. $700 per week"),
                      text: $datos.salario)
                .accessibilityLabel(L.t("Salario", "Salary"))
                .autocorrectionDisabled()
            TextField(L.t("Iglesia", "Church"), text: $datos.iglesiaPropia)
                .accessibilityLabel(L.t("Iglesia", "Church"))
                .autocorrectionDisabled()
            TextField(L.t("Tesorero que firma", "Treasurer who signs"), text: $datos.firma)
                .accessibilityLabel(L.t("Tesorero que firma", "Treasurer who signs"))
                .autocorrectionDisabled()
        }
    }

    @ViewBuilder
    private var seccionContenido: some View {
        Section(L.t("CONTENIDO", "CONTENT")) {
            TextField(L.t("Asunto", "Subject"), text: $datos.asunto)
                    .accessibilityLabel(L.t("Asunto", "Subject"))
                .autocorrectionDisabled()
            TextField(L.t("Saludo · p. ej. A quien corresponda",
                          "Salutation · e.g. To whom it may concern"),
                      text: $datos.saludo)
                .autocorrectionDisabled()
                // Rótulo para VoiceOver: el marcador se va en cuanto hay texto.
                .accessibilityLabel(L.t("Saludo · p. ej. A quien corresponda", "Salutation · e.g. To whom it may concern"))
            // **Las plantillas de la iglesia.** Ofrecía los quince casos del
            // `enum` y rellenaba con `cuerpoTemplate`, un `switch` de textos
            // escritos aquí: lo que la iglesia hubiera redactado en el web no
            // se usaba. Ese `switch` se queda como respaldo para el modo
            // revisión, donde no hay base de la que leerlas.
            Picker(L.t("Usar plantilla", "Use template"),
                   selection: $templateSeleccionada) {
                Text(L.t("Elegir plantilla...", "Choose a template...")).tag(nil as String?)
                ForEach(plantillas) { p in
                    Text(p.titulo).tag(p.id as String?)
                }
            }
            .onChange(of: templateSeleccionada) { _, nuevo in
                guard let id = nuevo, let p = plantillas.first(where: { $0.id == id }) else { return }
                datos.tipo = p.tipo
                let cuerpo = p.cuerpoLlano
                datos.cuerpoTexto = cuerpo.isEmpty ? cuerpoTemplate(p.tipo) : cuerpo
                if datos.asunto.isEmpty { datos.asunto = p.asunto }
                if datos.saludo.isEmpty { datos.saludo = p.saludo }
                if datos.cierre.isEmpty { datos.cierre = p.despedida }
            }
            TextField(L.t("Cuerpo de la carta", "Letter body"),
                      text: $datos.cuerpoTexto, axis: .vertical)
                .lineLimit(6...14)
                .autocorrectionDisabled()
                // Rótulo para VoiceOver: el marcador se va en cuanto hay texto.
                .accessibilityLabel(L.t("Cuerpo de la carta", "Letter body"))
            TextField(L.t("Cierre · p. ej. Atentamente,", "Closing · e.g. Sincerely,"), text: $datos.cierre)
                    // Rótulo largo: como etiqueta a la izquierda se
                    // recortaba ("Place of issue · opti…"), así que se
                    // queda de marcador y el nombre va para VoiceOver.
                    .accessibilityLabel(L.t("Cierre · p. ej. Atentamente,", "Closing · e.g. Sincerely,"))
                .autocorrectionDisabled()
        }
    }

    @ViewBuilder
    private var seccionFirmantes: some View {
        Section(L.t("FIRMANTES", "SIGNATORIES")) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(firmantesOpciones, id: \.self) { firmante in
                        let sel = datos.firmantes.contains(firmante)
                        Button {
                            if sel { datos.firmantes.removeAll { $0 == firmante } }
                            else   { datos.firmantes.append(firmante) }
                        } label: {
                            Text(firmante)
                                .font(.subheadline)
                                .padding(.horizontal, Esp.chip).padding(.vertical, 7)
                                .background(sel ? Paleta.brand : Color(.tertiarySystemFill),
                                            in: Capsule())
                                .foregroundStyle(sel ? .white : .primary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    @ViewBuilder
    private var seccionEstado: some View {
        Section(L.t("ESTADO Y ENTREGA", "STATUS AND DELIVERY")) {
            Picker(L.t("Estado", "Status"), selection: $datos.estadoCarta) {
                ForEach(estadosOpciones, id: \.self) { Text($0).tag($0) }
            }
            TextField(L.t("Notas internas · opcional", "Internal notes · optional"),
                      text: $datos.notasInternas, axis: .vertical)
                .lineLimit(2...4)
                .autocorrectionDisabled()
                // Rótulo para VoiceOver: el marcador se va en cuanto hay texto.
                .accessibilityLabel(L.t("Notas internas · opcional", "Internal notes · optional"))
        }
    }

    // MARK: - Auto-fill helpers

    private func asuntoAutoFill() -> String {
        let nombre = datos.miembroSeleccionado.isEmpty
            ? L.t("{{nombre_miembro}}", "{{member_name}}")
            : datos.miembroSeleccionado
        return "\(datos.tipo.titulo) — \(nombre)"
    }

    private func aplicarAutoFill() {
        if datos.asunto.isEmpty { datos.asunto = asuntoAutoFill() }
        if datos.saludo.isEmpty { datos.saludo = L.t("A quien corresponda:", "To whom it may concern:") }
        if datos.cierre.isEmpty { datos.cierre = L.t("Atentamente,", "Sincerely,") }
        if datos.estadoCarta.isEmpty { datos.estadoCarta = L.t("Borrador", "Draft") }
        if datos.tipoDestinatario.isEmpty { datos.tipoDestinatario = "miembro" }
        if datos.cuerpoTexto.isEmpty { datos.cuerpoTexto = cuerpoTemplate(datos.tipo) }
    }

    private func cuerpoTemplate(_ tipo: TipoPlantilla) -> String {
        let nombre = datos.miembroSeleccionado.isEmpty
            ? L.t("{{nombre_miembro}}", "{{member_name}}")
            : datos.miembroSeleccionado
        // Ver `cuerpoPlantilla`: el nombre de la iglesia sale de Ajustes.
        let propiaCfg = ConfiguracionIglesiaViewModel.compartido.config.nombre
        let propia = propiaCfg.isEmpty ? "___" : propiaCfg
        switch tipo {
        case .salarioPastoral:
            // Con sus `{{variables}}`: se resuelven al guardar, con el
            // salario, la iglesia y el tesorero de la sección de arriba.
            return TextoSalarioPastoral.cuerpo
        case .certificadoMiembro:
            return L.t(
                "Certificamos que \(nombre) es miembro activo de \(propia) y participa regularmente en nuestros servicios y actividades.",
                "We certify that \(nombre) is an active member of \(propia) and regularly participates in our services and activities."
            )
        case .recomendacion, .buenaConducta:
            return L.t(
                "Por medio de la presente recomendamos a \(nombre), quien ha sido miembro fiel de esta congregación y ha demostrado conducta cristiana ejemplar en todo momento.",
                "By means of this letter, we recommend \(nombre), who has been a faithful member of this congregation and has demonstrated exemplary Christian conduct at all times."
            )
        case .traslado:
            return L.t(
                "Por medio de la presente hacemos constar que \(nombre) ha sido miembro en plena comunión de esta congregación, habiendo mostrado conducta ejemplar y participación fiel en la vida de la iglesia.\n\nLo encomendamos a su cuidado pastoral.",
                "We hereby certify that \(nombre) has been a member in full communion of this congregation, having shown exemplary conduct and faithful participation in the life of the church.\n\nWe commend them to your pastoral care."
            )
        case .presentacion:
            return L.t(
                "Tenemos el agrado de presentar a \(nombre), miembro de nuestra congregación, a quien encomendamos fraternalmente.",
                "We have the pleasure of introducing \(nombre), a member of our congregation, whom we fraternally commend."
            )
        case .nombramiento:
            return L.t(
                "Por medio de la presente nombramos a \(nombre) en el cargo correspondiente a partir de la fecha indicada, con las responsabilidades y atribuciones que el mismo conlleva.",
                "By means of this letter, we appoint \(nombre) to the corresponding position from the indicated date, with all responsibilities and authority that the position entails."
            )
        case .reconocimiento:
            return L.t(
                "En reconocimiento a los años de servicio fiel y dedicado, \(propia) otorga la presente distinción a \(nombre), cuya entrega ha sido una bendición para esta congregación.",
                "In recognition of faithful and dedicated years of service, \(propia) bestows this distinction upon \(nombre), whose commitment has been a blessing to this congregation."
            )
        case .certificadoServicio:
            return L.t(
                "Certificamos que \(nombre) ha prestado servicio activo en esta congregación, participando fielmente en las actividades y ministerios de la iglesia.",
                "We certify that \(nombre) has rendered active service in this congregation, faithfully participating in the activities and ministries of the church."
            )
        default:
            return ""
        }
    }
}

// MARK: - Sheet: Vista previa

private struct VistaPreviaSheet: View {
    let carta: CartaEnEdicion
    let tipo: TipoPlantilla
    let cuerpo: String

    /// Mismo origen que la lista: el membrete no puede depender de por dónde
    /// se haya abierto la carta.
    @State private var cfg = ConfiguracionIglesiaViewModel.compartido

    private var completa: Bool { carta.camposCompletos == carta.camposTotales }

    /// El nombre con el que el archivo llega a Mail o a Archivos. Lleva a quién
    /// se refiere: "Carta.pdf" en la bandeja de alguien no dice nada, y de
    /// estas se mandan varias el mismo día.
    private var nombreArchivo: String {
        let quien = carta.aportante.trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: " ", with: "-")
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        let fecha = f.string(from: carta.fechaEmision)
        return quien.isEmpty ? "Carta-\(fecha)" : "Carta-\(quien)-\(fecha)"
    }

    var body: some View {
        // **La previa ES la hoja que se imprime**, escalada. Antes era una
        // tarjeta aparte, con su propio membrete y la fecha "20 de agosto de
        // 2026" escrita a mano: dos documentos distintos llamados igual, y el
        // que se veía no era el que se iba a entregar. Ahora hay uno.
        DocumentoPDFSheet(titulo: L.t("Vista previa", "Preview"),
                          nombreArchivo: nombreArchivo,
                          // Una carta a medias se mira, no se entrega. El botón
                          // ya estaba bloqueado; lo que faltaba era que hubiera
                          // algo detrás del botón.
                          marcaDeAgua: completa ? nil : L.t("BORRADOR", "DRAFT"),
                          puedeCompartir: completa) {
            CartaHojaPDF(carta: carta, tipo: tipo, cuerpo: cuerpo, iglesia: cfg.config)
        }
        .task { await cfg.cargar() }
    }
}

/// Las dos páginas del teléfono. En iPad no existen: allá la columna enseña
/// las dos listas a la vez.
private enum PestañaCartas {
    case plantillas, emitidas
}

// MARK: - iPad · handoff 9 (4q)

/// Los tres grupos del diseño. Lo que el diseño no dibuja se reparte por su
/// parecido (Iván, 15-oct): bautismo, bienvenida y reconocimiento acreditan
/// algo, como los certificados; autorización, solicitud y las plantillas
/// propias de la iglesia son cartas.
private enum GrupoPlantilla: CaseIterable {
    case certificados, cartas, ministerio

    var etiqueta: String {
        switch self {
        case .certificados: return L.t("Certificados", "Certificates")
        case .cartas:       return L.t("Cartas", "Letters")
        case .ministerio:   return L.t("Ministerio y traslados", "Ministry & transfers")
        }
    }

    static func de(_ t: TipoPlantilla) -> GrupoPlantilla {
        switch t {
        case .certificadoMiembro, .certificadoServicio, .certificacion,
             .bautismo, .bienvenida, .reconocimiento:
            return .certificados
        case .nombramiento, .salarioPastoral, .traslado:
            return .ministerio
        default:
            return .cartas
        }
    }
}

/// Un campo de la carta en la ficha del iPad.
private struct CampoCarta {
    let titulo: String
    let valor: Binding<String>
    let marcador: String
}

extension CartasView {

    // MARK: Lista

    fileprivate var listaIPad: some View {
        List {
            if pestaña == .plantillas {
                ForEach(GrupoPlantilla.allCases, id: \.self) { g in
                    let items = plantillasEnGrupos.filter { GrupoPlantilla.de($0.tipo) == g }
                    if !items.isEmpty {
                        Section {
                            ForEach(Array(items.enumerated()), id: \.element.id) { i, p in
                                let sel = p.tipo == vm.plantillaSeleccionada
                                let anteriorSel = i > 0 && items[i - 1].tipo == vm.plantillaSeleccionada
                                filaPlantillaIPad(p, sel: sel)
                                    .contentShape(Rectangle())
                                    .onTapGesture { abrir(p) }
                                    .filaDePanel(primera: i == 0, ultima: i == items.count - 1,
                                                 raya: i > 0 && !sel && !anteriorSel, seleccionada: sel)
                            }
                        } header: {
                            Text(g.etiqueta.uppercased()).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                        }
                    }
                }
                Section {
                    BotonRayado(texto: L.t("Carta personalizada", "Custom letter")) {
                        if let p = plantillaEnBlanco { abrir(p) } else { mostrarNueva = true }
                    }
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 8, leading: Esp.chip, bottom: 8, trailing: Esp.chip))
                } footer: {
                    // El iPad y el Mac leen la misma tabla y caen en el mismo respaldo.
                    if let motivo = vm.motivoDelRespaldo { avisoDeRespaldo(motivo) }
                }
            } else {
                Section {
                    ForEach(Array(vm.emitidas.enumerated()), id: \.element.id) { i, c in
                        filaEmitidaIPad(c)
                            .filaDePanel(primera: i == 0, ultima: i == vm.emitidas.count - 1,
                                         raya: i > 0, seleccionada: false)
                    }
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Paleta.sueloLista(columna: true))
        .overlay {
            if pestaña == .emitidas && vm.emitidas.isEmpty && !vm.cargando {
                ContentUnavailableView(
                    L.t("Sin cartas emitidas", "No issued letters"),
                    systemImage: "tray",
                    description: Text(L.t("Las cartas que firmes y emitas aparecerán aquí.",
                                          "Letters you sign and issue will appear here."))
                )
            }
        }
        .tironDeRefresco { await vm.cargar() }
        .scrollEdgeEffectStyle(.soft, for: .all)
        .safeAreaBar(edge: .top, spacing: 0) {
            FilaCapsulasFiltro(opciones: [
                (PestañaCartas.plantillas, L.t("Plantillas", "Templates"), plantillasEnGrupos.count),
                (PestañaCartas.emitidas, L.t("Emitidas", "Issued"), vm.emitidas.count),
            ], elegida: $pestaña)
        }
        .colchonInferior()
    }

    /// **La «Personalizada» genérica es el botón de rayas, no una fila más.**
    /// Las personalizadas que la iglesia nombró en el web sí van en la lista.
    private var plantillaEnBlanco: Plantilla? {
        vm.plantillas.first { $0.tipo == .personalizada && $0.titulo == TipoPlantilla.personalizada.titulo }
    }

    private var plantillasEnGrupos: [Plantilla] {
        vm.plantillas.filter { $0.id != plantillaEnBlanco?.id }
    }

    private func filaPlantillaIPad(_ p: Plantilla, sel: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: p.tipo.icono)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(sel ? Paleta.sobre(Paleta.brand, esquema) : Color.primary.opacity(0.8))
                .frame(width: 32, height: 32)
                .background(sel ? Paleta.brand : Color(.tertiarySystemFill), in: Circle())
            VStack(alignment: .leading, spacing: 1) {
                Text(p.titulo)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(sel ? Paleta.brand : .primary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(p.tipo.subtitulo).font(.footnote).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 9).padding(.horizontal, 8)
        .accessibilityAddTraits(.isButton)
    }

    private func filaEmitidaIPad(_ c: CartaEmitida) -> some View {
        HStack(spacing: 12) {
            Avatar(iniciales: c.iniciales, color: Paleta.brand, lado: 34)
            VStack(alignment: .leading, spacing: 1) {
                Text(c.persona).font(.body.weight(.semibold)).lineLimit(2)
                Text("\(c.tipo.titulo) · \(Fechas.diaLegible(c.fechaEmision))")
                    .font(.footnote).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            Text(c.folio).font(.footnote).foregroundStyle(.secondary).monospacedDigit()
        }
        .padding(.vertical, 10).padding(.horizontal, 8)
        .accessibilityElement(children: .combine)
    }

    // MARK: Ficha

    private var camposIPad: [CampoCarta] {
        if vm.carta.tipo == .salarioPastoral {
            return [
                CampoCarta(titulo: labelCampo1, valor: $vm.carta.aportante,
                           marcador: L.t("Escribe el nombre", "Type the name")),
                CampoCarta(titulo: L.t("Salario", "Salary"), valor: $vm.carta.salario,
                           marcador: L.t("p. ej. $700 por semana", "e.g. $700 per week")),
                CampoCarta(titulo: L.t("Iglesia", "Church"), valor: $vm.carta.iglesiaPropia,
                           marcador: iglesia.nombre.isEmpty ? L.t("Nombre de la iglesia", "Church name") : iglesia.nombre),
            ]
        }
        return [
            CampoCarta(titulo: labelCampo1, valor: $vm.carta.aportante,
                       marcador: L.t("Escribe el nombre", "Type the name")),
            CampoCarta(titulo: labelCampo2, valor: $vm.carta.iglesiaDestino, marcador: labelCampo2),
            CampoCarta(titulo: labelCampo3, valor: $vm.carta.miembroDesde, marcador: labelCampo3),
        ]
    }

    private func lleno(_ t: String) -> Bool { !t.trimmingCharacters(in: .whitespaces).isEmpty }

    /// Quién firma esta carta, para buscar su firma guardada. El PDF pone la
    /// imagen cuando el nombre es el del pastor o el del tesorero de Ajustes
    /// (`CartaHojaPDF.imagenFirma`); si es otro, por el tipo de carta.
    private var firmanteDeLaCarta: FirmasLocales.Firmante {
        let quien = vm.carta.firma
        if !quien.isEmpty && quien == iglesia.tesoreroNombre { return .tesorero }
        if !quien.isEmpty && quien == iglesia.pastorNombre { return .pastor }
        return vm.carta.tipo == .salarioPastoral ? .tesorero : .pastor
    }

    /// **¿Quien firma es el pastor o el tesorero de Ajustes?** Solo entonces el
    /// PDF pone su firma guardada (`CartaHojaPDF.imagenFirma`), así que solo
    /// entonces se busca o se pide. Con otro nombre, «Firmar» marca la carta
    /// para firmarla en papel.
    private var firmaDeAjustes: Bool {
        let quien = vm.carta.firma
        return !quien.isEmpty && (quien == iglesia.tesoreroNombre || quien == iglesia.pastorNombre)
    }

    private var imagenFirma: UIImage? {
        firmaDeAjustes ? FirmasLocales.compartidas.imagen(firmanteDeLaCarta) : nil
    }

    private var firmaLista: Bool { firmada && lleno(vm.carta.firma) }

    private var hechosIPad: Int { camposIPad.filter { lleno($0.valor.wrappedValue) }.count + (firmaLista ? 1 : 0) }
    private var totalIPad: Int { camposIPad.count + 1 }

    private func firmar() {
        if !firmaDeAjustes || imagenFirma != nil { firmada = true } else { firmandoCon = firmanteDeLaCarta }
    }

    fileprivate var fichaIPad: some View {
        conPreviaYFirma(fichaIPadCuerpo)
            .sheet(item: $firmandoCon, onDismiss: {
                // Firmó en la hoja: ya hay firma guardada y la carta queda firmada.
                if imagenFirma != nil { firmada = true }
            }) { HojaFirma(firmante: $0) }
            // Otra plantilla, otro firmante o una carta ya emitida: se vuelve a firmar.
            .onChange(of: vm.plantillaSeleccionada) { firmada = false }
            .onChange(of: vm.carta.firma) { firmada = false }
            .onChange(of: vm.emitidas.count) { firmada = false }
    }

    private var fichaIPadCuerpo: some View {
        let tipo = vm.plantillaSeleccionada
        let plantilla = vm.plantillas.first { $0.tipo == tipo }
        let completa = hechosIPad == totalIPad
        return ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 8) {
                    Spacer(minLength: 0)
                    Button { mostrarPrevia = true } label: {
                        Label(L.t("Vista previa", "Preview"), systemImage: "eye").lineLimit(1)
                    }
                    .buttonStyle(.glass).tint(Color.primary).fixedSize()
                    Button { mostrarFirmaAlert = true } label: {
                        Label(L.t("Firmar y enviar", "Sign & send"), systemImage: "lock")
                            .fontWeight(.semibold).lineLimit(1)
                    }
                    .buttonStyle(.glassProminent).tint(Paleta.brand).fixedSize()
                    // No se firma una carta incompleta: lo que falta está en naranja.
                    .disabled(!completa)
                }
                CabeceraFichaIPad(
                    antetitulo: L.t("PLANTILLA · \(GrupoPlantilla.de(tipo).etiqueta.uppercased())",
                                    "TEMPLATE · \(GrupoPlantilla.de(tipo).etiqueta.uppercased())"),
                    titulo: plantilla?.titulo ?? tipo.titulo,
                    subtitulo: tipo.subtitulo)

                tarjetaCampos(completa: completa)

                HStack(alignment: .firstTextBaseline) {
                    Text(L.t("VISTA PREVIA", "PREVIEW")).rotuloFicha()
                    Spacer()
                    Text(L.t("Se actualiza al escribir", "Updates as you type"))
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 6).padding(.top, 4)

                previaIPad
            }
            .padding(Esp.panel)
        }
        .background(Color(.systemGroupedBackground))
    }

    private func tarjetaCampos(completa: Bool) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text(L.t("CAMPOS DE LA CARTA", "LETTER FIELDS")).rotuloFicha()
                Spacer()
                Text(L.t("\(hechosIPad) de \(totalIPad) completos", "\(hechosIPad) of \(totalIPad) complete"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(completa ? Paleta.brand : Paleta.aviso)
            }
            BarraTramos(total: totalIPad, hechos: hechosIPad)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 12, alignment: .top)],
                      alignment: .leading, spacing: 12) {
                ForEach(Array(camposIPad.enumerated()), id: \.offset) { _, c in campoIPad(c) }
                campoFirma
            }
        }
        .tarjetaFicha(horizontal: 20, vertical: 18)
    }

    private func tituloCampo(_ t: String, hecho: Bool) -> some View {
        HStack(spacing: 6) {
            Text(t).font(.subheadline.weight(.semibold)).foregroundStyle(Color.etiquetaSecundariaFuerte)
            if hecho {
                Image(systemName: "checkmark").font(.caption.weight(.bold)).foregroundStyle(Paleta.brand)
            }
        }
    }

    private func campoIPad(_ c: CampoCarta) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            tituloCampo(c.titulo, hecho: lleno(c.valor.wrappedValue))
            cajaTexto(c)
        }
    }

    private func cajaTexto(_ c: CampoCarta) -> some View {
        let hecho = lleno(c.valor.wrappedValue)
        return TextField(c.titulo, text: c.valor,
                      prompt: Text(c.marcador).foregroundStyle(hecho ? Color.secondary : Paleta.aviso))
                .font(.body)
                .textFieldStyle(.plain)
                .autocorrectionDisabled()
                .padding(.horizontal, 14).frame(minHeight: 46)
                .background(hecho ? Color(.tertiarySystemFill) : Paleta.avisoFill,
                            in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(hecho ? Color.clear : Paleta.avisoStroke, lineWidth: 1.5))
    }

    /// La firma: un nombre y el gesto de firmar, no un texto más.
    private var campoFirma: some View {
        let titulo = firmanteDeLaCarta == .tesorero ? L.t("Firma del tesorero", "Treasurer signature")
                                                    : L.t("Firma del pastor", "Pastor signature")
        return VStack(alignment: .leading, spacing: 6) {
            tituloCampo(titulo, hecho: firmaLista)
            // **Sin nombre en Ajustes, el nombre se escribe aquí y el campo se
            // queda**, con «Firmar» debajo. Si el campo dependía de lo escrito,
            // con la primera letra se volvía el botón y no dejaba seguir
            // (visto en el iPad el 15-oct).
            if (firmanteDeLaCarta == .tesorero ? iglesia.tesoreroNombre : iglesia.pastorNombre).isEmpty {
                cajaTexto(CampoCarta(titulo: titulo, valor: $vm.carta.firma,
                                     marcador: L.t("Nombre de quien firma", "Signer's name")))
            }
            if firmaLista {
                Button { firmada = false } label: {
                    HStack(spacing: 10) {
                        Text(vm.carta.firma).font(.body.weight(.medium)).foregroundStyle(.primary).lineLimit(1)
                        Spacer(minLength: 4)
                        if let img = imagenFirma {
                            Image(uiImage: img).resizable().scaledToFit().frame(height: 28)
                        }
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 14).frame(minHeight: 46)
                    .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint(L.t("Quita la firma", "Removes the signature"))
            } else if lleno(vm.carta.firma) {
                Button { firmar() } label: {
                    HStack(spacing: 8) {
                        Text(L.t("Firmar", "Sign")).font(.body.weight(.semibold))
                        Text(vm.carta.firma).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                        Spacer(minLength: 4)
                        Image(systemName: "signature")
                    }
                    .foregroundStyle(Paleta.brand)
                    .padding(.horizontal, 14).frame(minHeight: 46)
                    .background(Paleta.brandFill.opacity(0.6), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Paleta.brandStroke, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    /// El texto con cada dato que falta como una chapa naranja con su nombre.
    private var textoConHuecos: AttributedString {
        let marca = "\u{2063}"
        let crudo = cuerpo { "\(marca)\($0)\(marca)" }
        var out = AttributedString()
        for (i, trozo) in crudo.components(separatedBy: marca).enumerated() {
            if i % 2 == 1 {
                var chapa = AttributedString(" \(trozo) ")
                chapa.backgroundColor = Paleta.avisoFill
                chapa.foregroundColor = Paleta.aviso
                chapa.font = .subheadline.weight(.semibold)
                out += chapa
            } else {
                out += AttributedString(trozo)
            }
        }
        return out
    }

    private var previaIPad: some View {
        let rol = firmanteDeLaCarta == .tesorero ? L.t("Tesorero", "Treasurer") : L.t("Pastor", "Pastor")
        return VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(iglesia.nombre).font(.headline)
                    if !iglesia.ubicacionLegible.isEmpty {
                        Text(iglesia.ubicacionLegible).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 8)
                Text(Fechas.diaLegibleLargo(vm.carta.fechaEmision))
                    .font(.subheadline).foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
            }
            .padding(.bottom, 16)
            .overlay(alignment: .bottom) { Divider() }

            Text(textoConHuecos)
                .font(.body)
                .lineSpacing(7)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 6) {
                if firmaLista, let img = imagenFirma {
                    Image(uiImage: img).resizable().scaledToFit().frame(height: 40)
                }
                Rectangle().fill(Color(.separator)).frame(height: 1)
                Text(lleno(vm.carta.firma) ? vm.carta.firma : rol).font(.subheadline.weight(.semibold))
                if lleno(vm.carta.firma) { Text(rol).font(.caption).foregroundStyle(.secondary) }
                Text(firmaLista ? L.t("Firmada", "Signed") : L.t("Falta firma", "Not signed yet"))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(firmaLista ? Paleta.brand : Paleta.aviso)
            }
            .frame(maxWidth: 240, alignment: .leading)
            .padding(.top, 20)
        }
        .tarjetaFicha(horizontal: 36, vertical: 28)
    }
}
