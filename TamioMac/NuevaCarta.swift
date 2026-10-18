import SwiftUI

/// **Redactar una carta, según `handoff7`.**
///
/// Cuatro secciones en su orden: PLANTILLA, DESTINATARIO, CARTA y EMISIÓN. La
/// forma la pone `HojaMac`.
///
/// **Guarda un borrador, no emite.** El botón dice "Guardar el borrador" y el
/// folio que lleva es provisional; el definitivo lo pone el contador del
/// servidor al sincronizar, igual que con las actas. Emitir —firmar y dar
/// folio— es el otro paso, el que ya existe en la pantalla.
///
/// **Las `{{variables}}` se guardan resueltas.** El web da por hecho que una
/// carta guardada ya no las lleva dentro y las enseña tal cual; iOS llegó a
/// guardarlas crudas y una carta emitida desde el teléfono se leía en el
/// escritorio como *"Certificamos que {{miembro_nombre}}"*. Lo hace
/// `guardarBorrador`, que es donde está explicado.
struct NuevaCarta: View {

    let vm: CartasViewModel
    let alGuardar: (CartaEnEdicion) -> Void

    @State private var datos = CartaEnEdicion()
    @State private var intentoGuardar = false
    @State private var padron: [PersonaDelPadron] = []
    /// **La plantilla elegida, por su id y no por su tipo.** Una iglesia puede
    /// tener dos del mismo tipo —la Pentecostal las tiene en español y en
    /// inglés desde el 30-sep—, y con el tipo como valor del selector las dos
    /// eran la misma opción: elegir "Transfer letter" rellenaba con "Carta de
    /// traslado", que era la primera que encontraba.
    @State private var plantillaElegida = ""

    /// **Las seis claves del web, con la forma del handoff donde la dibuja.**
    ///
    /// El handoff ofrece cuatro —miembro, otra iglesia, portador y otra
    /// persona—, pero los catálogos se toman del web (`CartaEditor.tsx`,
    /// `DESTINATARIOS`): recortarlos escribe en la columna valores que el
    /// servidor no reconoce, que es el fallo del `estado` traducido. Los
    /// rótulos son los del handoff donde los tiene —"Un miembro", "Otra
    /// iglesia", "Otra persona" = `externo`— y los del web para las demás.
    /// **"Portador" no tiene clave en el web y no entra**: una clave a ojo en
    /// una columna del web es justo lo que no se hace.
    ///
    /// **Y son claves, no rótulos.** iOS guardaba aquí el texto traducido del
    /// selector; desde el 22-sep guarda las mismas seis claves.
    private let tiposDestinatario: [(String, String)] = [
        ("miembro", L.t("Un miembro", "A member")),
        ("iglesia", L.t("Otra iglesia", "Another church")),
        ("pastor", L.t("Pastor / ministro", "Pastor / minister")),
        ("institucion", L.t("Institución", "Institution")),
        ("externo", L.t("Otra persona", "Another person")),
        ("personalizado", L.t("Personalizado", "Custom")),
    ]

    /// **Lo que se va a borrar del texto al guardar, con nombre y apellido.**
    ///
    /// La carta se guarda con las `{{variables}}` ya sustituidas, y desde el
    /// 21-sep una que no tiene valor se sustituye por NADA. Eso deja una carta
    /// que se lee entera —"ha sido miembro desde  y solicita su traslado"— y
    /// que nadie puede sospechar mirándola: el hueco dejó de verse justo
    /// cuando dejó de imprimirse. **Aquí es el único sitio donde todavía se
    /// sabe cuáles eran**, así que aquí se dice.
    ///
    /// Se mira lo que de verdad se guarda —asunto, saludo, cuerpo y
    /// despedida—, los cuatro que `guardarBorrador` resuelve.
    private var enBlanco: [String] {
        VariablesCarta.faltantes(
            en: [datos.asunto, datos.saludo, datos.cuerpoTexto, datos.cierre],
            contexto: datos.contextoVariables(ConfiguracionIglesiaViewModel.compartido.config))
    }

    /// Las que se arreglan rellenando un campo de esta hoja o de Configuración.
    private var enBlancoConCampo: [String] {
        enBlanco.filter { !VariablesCarta.sinOrigen.contains($0) }
    }

    /// Las que no. Ver `VariablesCarta.sinOrigen`: no es que falte rellenarlas,
    /// es que no hay dónde.
    private var enBlancoSinCampo: [String] {
        enBlanco.filter { VariablesCarta.sinOrigen.contains($0) }
    }

    private var faltan: [String] {
        var f: [String] = []
        let esSalario = datos.tipo == .salarioPastoral
        if datos.aportante.trimmingCharacters(in: .whitespaces).isEmpty {
            f.append(esSalario ? L.t("el pastor", "the pastor")
                               : L.t("a quién va dirigida", "who it is addressed to"))
        }
        if esSalario && datos.salario.trimmingCharacters(in: .whitespaces).isEmpty {
            f.append(L.t("el salario", "the salary"))
        }
        return f
    }

    var body: some View {
        HojaMac(titulo: L.t("Nueva carta", "New letter"),
                rotuloGuardar: L.t("Guardar el borrador", "Save the draft"),
                faltan: faltan,
                intentoGuardar: intentoGuardar,
                alGuardar: guardar) {
            plantilla
            destinatario
            cuerpoDeLaCarta
            emision
        }
        .task {
            if padron.isEmpty { padron = await padronParaSelector() }
            // **La plantilla de arriba se aplica también al ABRIR.**
            //
            // El selector nace con una elegida, así que la hoja salía con su
            // nombre puesto y el asunto, el saludo y el cuerpo en blanco: el
            // rótulo prometía un texto que no estaba. `aplicarPlantilla` solo
            // corría al cambiar de opción.
            let inicial = vm.plantillas.first { $0.tipo == datos.tipo } ?? vm.plantillas.first
            aplicarPlantilla(inicial?.id ?? datos.tipo.rawValue)
        }
    }

    // MARK: - Las secciones

    private var plantilla: some View {
        SeccionHoja(
            titulo: L.t("PLANTILLA", "TEMPLATE"),
            nota: L.t("Elegir una plantilla rellena el asunto, el saludo, el cuerpo y la despedida con el texto que la iglesia escribió en el web. Nunca pisa lo que ya hayas escrito.",
                      "Picking a template fills the subject, greeting, body and closing with the text the church wrote in the web app. It never overwrites what you already typed.")
        ) {
            FilaSelector(rotulo: L.t("Plantilla de la iglesia", "Church template"),
                         valor: Binding(
                            get: { plantillaElegida },
                            set: { nuevo in aplicarPlantilla(nuevo) }),
                         opciones: opcionesDePlantilla)
            // **Si las plantillas son de respaldo, hay que decirlo.** Una
            // plantilla de respaldo trae el nombre del tipo y nada más —sin
            // asunto, sin saludo, sin cuerpo—, así que redactar con ella da una
            // carta en blanco con pinta de plantilla de la iglesia. Es la
            // lección de §0.-19 metida en la hoja.
            if let motivo = vm.motivoDelRespaldo {
                // **Y el aviso dice CUÁL de los dos vacíos es.** Mandar a mirar
                // la red cuando lo que pasa es que la iglesia no tiene
                // plantillas propias es mandar a buscar donde no está, y pasó
                // de verdad. Las palabras son las mismas que en iOS.
                FilaAviso(texto: {
                    switch motivo {
                    case .noHanBajado:
                        return L.t("Tipos genéricos: las plantillas de la iglesia no han bajado todavía",
                                   "Generic types: the church's templates haven't synced yet")
                    case .laIglesiaNoTiene:
                        return L.t("Tipos genéricos: esta iglesia no tiene plantillas propias",
                                   "Generic types: this church has no templates of its own")
                    }
                }())
            }
        }
    }

    /// Las de la iglesia si las hay; si no, los tipos genéricos. La lista sale
    /// del ViewModel y no de `TipoPlantilla.allCases`: cambiar el texto de una
    /// en el web tiene que llegar aquí.
    private var opcionesDePlantilla: [(String, String)] {
        vm.plantillas.isEmpty
            ? TipoPlantilla.allCases.map { ($0.rawValue, $0.titulo) }
            : vm.plantillas.map { ($0.id, $0.titulo) }
    }

    private func aplicarPlantilla(_ id: String) {
        plantillaElegida = id
        let elegida = vm.plantillas.first { $0.id == id }
        datos.tipo = elegida?.tipo ?? TipoPlantilla(rawValue: id) ?? .personalizada
        datos.proponerDatos(ConfiguracionIglesiaViewModel.compartido.config)
        // Rellena sin pisar, que es lo que pide la nota del handoff. La regla
        // ya está escrita en el ViewModel; aquí solo se le da la plantilla.
        guard let p = elegida else { return }
        if datos.asunto.isEmpty { datos.asunto = p.asunto }
        if datos.saludo.isEmpty { datos.saludo = p.saludo }
        if datos.cuerpoTexto.isEmpty { datos.cuerpoTexto = p.cuerpoLlano }
        if datos.cierre.isEmpty { datos.cierre = p.despedida }
    }

    @ViewBuilder
    private var destinatario: some View {
        if datos.tipo == .salarioPastoral { datosDelSalario } else { destinatarioComun }
    }

    /// **La del salario no tiene destinatario**: va "a quien corresponda". Lo
    /// que pide son las cuatro cosas que cambian de una a otra —el pastor, el
    /// salario, la iglesia y el tesorero que firma—; lo demás del texto es
    /// fijo. La iglesia y el tesorero vienen de Configuración.
    private var datosDelSalario: some View {
        SeccionHoja(
            titulo: L.t("PASTOR Y SALARIO", "PASTOR AND SALARY"),
            nota: L.t("El salario se escribe como se leerá en la carta: «$700 semanales», «$2,800 al mes».",
                      "Write the salary as it should read in the letter: “$700 per week”, “$2,800 per month”.")
        ) {
            FilaTexto(rotulo: L.t("Pastor", "Pastor"), valor: $datos.aportante,
                      marcador: L.t("Nombre del pastor", "Pastor's name"))
            FilaTexto(rotulo: L.t("Salario", "Salary"), valor: $datos.salario,
                      marcador: L.t("$700 semanales", "$700 per week"))
            FilaTexto(rotulo: L.t("Iglesia", "Church"), valor: $datos.iglesiaPropia)
            FilaTexto(rotulo: L.t("Tesorero que firma", "Treasurer who signs"), valor: $datos.firma)
        }
    }

    private var destinatarioComun: some View {
        SeccionHoja(titulo: L.t("DESTINATARIO", "RECIPIENT")) {
            FilaSelector(rotulo: L.t("Va dirigida a", "Addressed to"),
                         valor: $datos.tipoDestinatario,
                         opciones: [("", L.t("Elegir…", "Choose…"))] + tiposDestinatario)
            // **Elegir a alguien trae también su fecha de ingreso.** Sin esto
            // `{{fecha_membresia}}` salía siempre en blanco desde el Mac —«ha
            // sido miembro desde  y solicita…»—: no había de dónde sacarla.
            FilaSelector(rotulo: L.t("Miembro", "Member"),
                         valor: Binding(
                            get: { datos.aportante },
                            set: { nombre in
                                datos.aportante = nombre
                                let fecha = padron.first { $0.nombre == nombre }?.fechaIngreso ?? ""
                                datos.miembroDesde = Self.fechaParaCarta(fecha)
                            }),
                         opciones: [("", L.t("Elegir a alguien", "Pick someone"))]
                            + padron.map { ($0.nombre, $0.nombre) })
            FilaTexto(rotulo: L.t("Miembro desde", "Member since"),
                      valor: $datos.miembroDesde,
                      marcador: L.t("Sale de su ficha", "Taken from their record"))
            FilaTexto(rotulo: L.t("Iglesia de destino", "Receiving church"),
                      valor: $datos.iglesiaDestino,
                      marcador: L.t("Solo para un traslado", "Only for a transfer"))
            FilaTexto(rotulo: L.t("Dirección", "Address"),
                      valor: $datos.direccionDestinatario,
                      marcador: L.t("Opcional", "Optional"))
        }
    }

    /// `2026-09-21` → «21 de septiembre de 2026», como se lee en una carta. En
    /// UTC: la fecha de día se parsea como medianoche UTC y en Eastern se
    /// correría al 20. Lo que no es una fecha —un año suelto— pasa tal cual.
    static func fechaParaCarta(_ texto: String) -> String {
        guard let d = Fechas.desdeTexto(texto) else { return texto }
        let f = L.formateador(L.t("d 'de' MMMM 'de' yyyy", "MMMM d, yyyy"))
        f.timeZone = TimeZone(identifier: "UTC")
        return f.string(from: d)
    }

    private var cuerpoDeLaCarta: some View {
        SeccionHoja(
            titulo: L.t("CARTA", "LETTER"),
            nota: L.t("Las variables se escriben así: {{miembro_nombre}}. Se sustituyen por sus valores al guardar — una carta nunca se queda con ellas crudas dentro.",
                      "Variables are written as {{miembro_nombre}}. They are replaced with the real values when you issue the letter — a letter is never stored with them raw inside.")
        ) {
            FilaTexto(rotulo: L.t("Asunto", "Subject"), valor: $datos.asunto)
            FilaTexto(rotulo: L.t("Saludo", "Greeting"), valor: $datos.saludo)
            FilaArea(rotulo: L.t("Cuerpo", "Body"), valor: $datos.cuerpoTexto,
                     marcador: "{{miembro_nombre}}", lineas: 5...12)
            FilaTexto(rotulo: L.t("Despedida", "Closing"), valor: $datos.cierre)
            // **No bloquea: informa.** Una carta a la que le falta la fecha de
            // membresía se puede querer emitir igual, y decidirlo es de quien
            // firma. Lo que no puede pasar es que se firme sin saberlo, que es
            // lo que pasaba desde que el hueco dejó de imprimirse.
            if !enBlancoConCampo.isEmpty {
                FilaAviso(texto: enBlancoConCampo.count == 1
                          ? L.t("Al guardar, \(VariablesCarta.frase(enBlancoConCampo)) se sustituye por nada y el hueco no se verá. Se rellena arriba o en Configuración.",
                                "When saved, \(VariablesCarta.frase(enBlancoConCampo)) will be replaced by nothing and the gap won't show. Fill it in above or in Settings.")
                          : L.t("Al guardar, \(VariablesCarta.frase(enBlancoConCampo)) se sustituyen por nada y los huecos no se verán. Se rellenan arriba o en Configuración.",
                                "When saved, \(VariablesCarta.frase(enBlancoConCampo)) will be replaced by nothing and the gaps won't show. Fill them in above or in Settings."))
            }
            if !enBlancoSinCampo.isEmpty {
                FilaAviso(texto: enBlancoSinCampo.count == 1
                          ? L.t("No hay de dónde sacar \(VariablesCarta.frase(enBlancoSinCampo)): quítala del cuerpo o escribe el dato a mano.",
                                "There is nowhere to take \(VariablesCarta.frase(enBlancoSinCampo)) from: remove it from the body or type the value by hand.")
                          : L.t("No hay de dónde sacar \(VariablesCarta.frase(enBlancoSinCampo)): quítalas del cuerpo o escribe los datos a mano.",
                                "There is nowhere to take \(VariablesCarta.frase(enBlancoSinCampo)) from: remove them from the body or type the values by hand."))
            }
        }
    }

    private var emision: some View {
        SeccionHoja(
            titulo: L.t("EMISIÓN", "ISSUE"),
            nota: L.t("Un borrador guardado lleva folio provisional. El definitivo —CAR-2026-…— lo asigna el servidor cuando este Mac sincroniza.",
                      "A saved draft carries a provisional folio. The definitive CAR-2026-… folio is assigned by the server when this Mac syncs.")
        ) {
            FilaFecha(rotulo: L.t("Fecha de emisión", "Issue date"),
                      valor: $datos.fechaEmision)
            FilaTexto(rotulo: L.t("Lugar de emisión", "Place of issue"),
                      valor: $datos.lugarEmision)
            FilaFichas(rotulo: L.t("Firmas", "Signatures"), valores: $datos.firmantes,
                       marcador: L.t("Añadir quien firma", "Add signer"))
            FilaArea(rotulo: L.t("Notas internas", "Internal notes"),
                     valor: $datos.notasInternas,
                     marcador: L.t("No se imprimen", "Not printed"), lineas: 2...5)
        }
    }

    private func guardar() -> Bool {
        intentoGuardar = true
        guard faltan.isEmpty else { return false }
        alGuardar(datos)
        return true
    }
}
