import Foundation

/// Analiza un CSV de aportes y dice qué pasaría antes de tocar nada, igual que
/// el de aportantes.
///
/// Este es más delicado: son cifras de dinero con fecha. Un aporte mal
/// importado descuadra un total anual y acaba en una constancia fiscal.
enum ImportadorAportes {

    enum Destino {
        case nuevo(aportanteId: String)
        /// Ese mismo aporte ya está registrado.
        case duplicado
        case error(String)
    }

    struct FilaAnalizada: Identifiable {
        let id = UUID()
        let linea: Int
        let aportante: String
        let fecha: String
        let concepto: String
        let monto: String
        let destino: Destino
        let aporte: Aporte?
    }

    struct Analisis: Identifiable {
        let id = UUID()
        let filas: [FilaAnalizada]
        let columnasFaltantes: [String]

        var nuevos: Int { filas.filter { if case .nuevo = $0.destino { return true }; return false }.count }
        var duplicados: Int { filas.filter { if case .duplicado = $0.destino { return true }; return false }.count }
        var errores: [FilaAnalizada] { filas.filter { if case .error = $0.destino { return true }; return false } }

        /// Aportes a añadir, agrupados por la persona a la que pertenecen.
        var porAportante: [String: [Aporte]] {
            var mapa: [String: [Aporte]] = [:]
            for f in filas {
                if case .nuevo(let id) = f.destino, let ap = f.aporte {
                    mapa[id, default: []].append(ap)
                }
            }
            return mapa
        }

        var aplicables: Int { nuevos }
    }

    private static let obligatorias = ["fecha", "monto"]

    /// Lo que la app necesita de un archivo de aportes. Ver
    /// `ImportadorAportantes.campos` para el porqué de los alias.
    ///
    /// **A quién se le apunta el aporte puede venir por nombre o por id**, y
    /// ninguno de los dos es obligatorio por separado: un diezmo de alguien sin
    /// ficha se registra igual, con el nombre suelto. Obligatorios solo la
    /// fecha y el importe, que sin ellos no hay aporte.
    static var campos: [CSVLector.Campo] {
        [.init("fecha", L.t("Fecha", "Date"), obligatorio: true,
               alias: ["date", "dia", "day", "fecha_del_aporte", "fecha_de_pago"]),
         .init("monto", L.t("Importe", "Amount"), obligatorio: true,
               alias: ["amount", "importe", "cantidad", "valor", "total", "monto_del_aporte"]),
         // Rótulos del handoff «Trae tus datos», y también como alias: son
         // los encabezados de la plantilla que se descarga.
         .init("aportante_nombre", L.t("Aportante (nombre)", "Contributor (name)"),
               alias: ["nombre", "name", "giver", "miembro", "member", "donante",
                       "aportante", "contributor", "contributor_name"]),
         .init("aportante_id", L.t("Id del aportante", "Contributor id"),
               alias: ["member_uid", "uid", "id", "id_del_aportante", "contributor_id"]),
         .init("concepto", L.t("Concepto", "Concept"),
               alias: ["description", "descripcion", "detalle", "memo", "nota", "concept"])]
    }

    /// **Recibe el documento ya mapeado, no el archivo.** Antes leía el URL y
    /// exigía que las cabeceras fueran las claves exactas; ahora quien llama
    /// pasa por `MapearColumnasView` primero, y lo que llega aquí ya trae las
    /// claves de la app. `columnasFaltantes` se queda como red de seguridad:
    /// con el mapeo delante no debería llenarse nunca.
    static func analizar(_ doc: CSVLector.Documento, existentes: [Aportante]) throws -> Analisis {
        let faltantes = obligatorias.filter { !doc.encabezados.contains($0) }
        guard faltantes.isEmpty else {
            return Analisis(filas: [], columnasFaltantes: faltantes)
        }

        let porId = Dictionary(existentes.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let porNombre = Dictionary(existentes.map { ($0.nombre.lowercased(), $0) },
                                   uniquingKeysWith: { a, _ in a })

        // Huella de lo que ya está registrado, para no volver a meterlo si se
        // importa el mismo archivo dos veces.
        var yaRegistrados = Set<String>()
        for a in existentes {
            for ap in a.aportes { yaRegistrados.insert(huella(a.id, ap.fecha, ap.concepto, ap.monto)) }
        }

        var analizadas: [FilaAnalizada] = []
        // El orden día/mes lo dice el archivo entero, no cada fila: ver
        // `LectorDeFechas`. Antes «03/04/2025» era siempre 3 de abril, y en
        // una iglesia de EE. UU. es 4 de marzo.
        let orden = LectorDeFechas.orden(de: doc.filas.map { doc.valor($0, "fecha") }).orden
            ?? .delAparato

        for (i, fila) in doc.filas.enumerated() {
            let linea = i + 2
            let nombre = doc.valor(fila, "aportante_nombre")
            let idArchivo = doc.valor(fila, "aportante_id")
            let textoFecha = doc.valor(fila, "fecha")
            let textoMonto = doc.valor(fila, "monto")
            let concepto = doc.valor(fila, "concepto")
            // Sin concepto en el archivo, «Otro» del catálogo. Era «Aporte» (o
            // «Gift», según el idioma de la app), que no es del catálogo: se
            // guardaba como texto suelto, en gris, partido en dos cubos según
            // el idioma de quien importó y fuera de «Otro» en los reportes.
            let conceptoFinal = concepto.isEmpty ? Catalogos.etiqueta(de: .otro) : concepto

            func fallo(_ motivo: String) -> FilaAnalizada {
                FilaAnalizada(linea: linea, aportante: nombre.isEmpty ? idArchivo : nombre,
                              fecha: textoFecha, concepto: conceptoFinal, monto: textoMonto,
                              destino: .error(motivo), aporte: nil)
            }

            guard let persona = porId[idArchivo] ?? porNombre[nombre.lowercased()] else {
                analizadas.append(fallo(L.t("No hay ningún aportante con ese nombre",
                                            "No contributor with that name")))
                continue
            }
            // **`diaDeCalendario`**: lo que viene del archivo es un DÍA, y
            // las dos cosas que se hacen con él formatean en local —la previa
            // con `Fechas.corta` y la huella con `CSV.fecha`—. Parseado en UTC,
            // un aporte del 27 se enseñaba como 26 y su huella se calculaba
            // sobre el 26, así que no casaba con la del mismo aporte ya
            // guardado y el duplicado se colaba.
            guard let fecha = LectorDeFechas.dia(textoFecha, orden: orden) else {
                analizadas.append(fallo(L.t("Fecha no válida", "Invalid date")))
                continue
            }
            guard let centavos = Money.desdeTexto(textoMonto), centavos > 0 else {
                analizadas.append(fallo(L.t("Importe no válido", "Invalid amount")))
                continue
            }

            let marca = huella(persona.id, fecha, conceptoFinal, centavos)
            let destino: Destino = yaRegistrados.contains(marca)
                ? .duplicado
                : .nuevo(aportanteId: persona.id)
            if case .nuevo = destino { yaRegistrados.insert(marca) }

            analizadas.append(FilaAnalizada(
                linea: linea, aportante: persona.nombre,
                fecha: Fechas.corta(fecha), concepto: conceptoFinal,
                monto: Money.fmt(centavos), destino: destino,
                aporte: Aporte(id: UUID().uuidString, concepto: conceptoFinal,
                               fecha: fecha, monto: centavos)))
        }

        return Analisis(filas: analizadas, columnasFaltantes: [])
    }

    /// Dos aportes de la misma persona, el mismo día, por el mismo concepto y
    /// el mismo importe se consideran el mismo. Puede haber un falso positivo
    /// —alguien que da dos veces lo mismo el mismo día— pero omitir de más es
    /// preferible a duplicar cifras de dinero.
    private static func huella(_ id: String, _ fecha: Date, _ concepto: String, _ monto: Centavos) -> String {
        // El concepto por su clave del catálogo: el aporte guardado dice
        // «diezmo» y el archivo «Diezmo» o «Tithe», y sin esto reimportar el
        // mismo archivo no reconocía ninguno como ya registrado.
        "\(id)|\(CSV.fecha(fecha))|\(Catalogos.clave(deEtiqueta: concepto)?.rawValue ?? concepto.lowercased())|\(monto)"
    }
}

// MARK: - Las fechas de un archivo ajeno

/// En qué orden vienen día y mes en las fechas con barras de un archivo.
enum OrdenDeFecha: Equatable {
    /// 03/04/2025 es 3 de abril (México, España, casi todo el mundo).
    case diaMes
    /// 03/04/2025 es 4 de marzo (Estados Unidos: lo que exporta Excel allí).
    case mesDia

    /// El del aparato, para cuando el archivo no lo deja claro.
    static var delAparato: OrdenDeFecha {
        let formato = DateFormatter.dateFormat(fromTemplate: "dMy", options: 0, locale: .current) ?? "d/M/y"
        let d = formato.firstIndex(of: "d"), m = formato.firstIndex(of: "M")
        if let d, let m, m < d { return .mesDia }
        return .diaMes
    }
}

/// **Leer las fechas de un archivo de otro programa.**
///
/// `Fechas.desdeTextoFlexible` prueba siempre día/mes primero, así que un
/// archivo de una iglesia de EE. UU. —«03/04/2025» es 4 de marzo— entraba con
/// el día y el mes cambiados sin avisar, y «3/4/25», que es lo que exporta su
/// Excel, salía en el año 25. Aquí el orden se decide **mirando el archivo
/// entero**: basta una fila con un 13 o más delante («13/04») o detrás
/// («04/13») para saberlo. Si ninguna lo deja claro, se usa el del aparato y
/// quien importa puede cambiarlo.
enum LectorDeFechas {

    /// El orden que dice el archivo, o `nil` si ninguna fecha lo deja claro.
    /// `conflicto` si unas filas dicen una cosa y otras la contraria (fechas
    /// pegadas de dos sitios): se decide por mayoría y las otras dan error.
    static func orden(de textos: [String]) -> (orden: OrdenDeFecha?, conflicto: Bool) {
        var diaMes = 0, mesDia = 0
        for t in textos {
            guard let (a, b, _) = partes(t) else { continue }
            if a > 12 && b <= 12 { diaMes += 1 }
            if b > 12 && a <= 12 { mesDia += 1 }
        }
        switch (diaMes, mesDia) {
        case (0, 0): return (nil, false)
        case (_, 0): return (.diaMes, false)
        case (0, _): return (.mesDia, false)
        default:     return (diaMes >= mesDia ? .diaMes : .mesDia, true)
        }
    }

    /// El día, a medianoche del aparato (como `Fechas.diaDeCalendario`).
    /// Acepta «2025-03-04», «2025/03/04», «04/03/2025», «4-3-25», «4.3.2025»
    /// y lo que ya entendía `Fechas` («4 mar 2025»), con hora detrás o sin
    /// ella.
    static func dia(_ texto: String, orden: OrdenDeFecha) -> Date? {
        let t = texto.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return nil }
        if let (a, b, c) = partes(t) {
            let (d, m, y): (Int, Int, Int)
            if a > 31 {
                (y, m, d) = (a, b, c)          // año delante: siempre año-mes-día
            } else {
                (d, m) = orden == .diaMes ? (a, b) : (b, a)
                y = c
            }
            return componer(dia: d, mes: m, anio: anioCompleto(y))
        }
        return Fechas.diaDeCalendario(t) ?? Fechas.desdeSemilla(t)
    }

    /// Los tres números de una fecha con separadores, sin la hora. `nil` si no
    /// tiene esa forma.
    private static func partes(_ texto: String) -> (Int, Int, Int)? {
        var t = texto.trimmingCharacters(in: .whitespaces)
        // «2025-03-04T10:00:00Z» o «3/4/2025 10:00»: la hora sobra.
        if let corte = t.firstIndex(where: { $0 == "T" || $0 == " " }) { t = String(t[..<corte]) }
        let piezas = t.split(whereSeparator: { "/-.".contains($0) })
        guard piezas.count == 3, piezas.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }),
              let a = Int(piezas[0]), let b = Int(piezas[1]), let c = Int(piezas[2]) else { return nil }
        // Año delante («2025-03-04») o detrás con 2 o 4 cifras.
        if piezas[0].count == 4 { return (a, b, c) }
        guard piezas[2].count == 2 || piezas[2].count == 4 else { return nil }
        return (a, b, c)
    }

    /// «25» es 2025; «98» es 1998. El corte es el año que viene: un archivo de
    /// tesorería no trae fechas de dentro de diez años.
    private static func anioCompleto(_ y: Int) -> Int {
        guard y < 100 else { return y }
        let siglo = Calendar.current.component(.year, from: Date()) % 100
        return y <= siglo + 1 ? 2000 + y : 1900 + y
    }

    /// Con validación de verdad: «31/02» no es el 3 de marzo.
    private static func componer(dia: Int, mes: Int, anio: Int) -> Date? {
        guard (1...12).contains(mes), (1...31).contains(dia), anio > 1900 else { return nil }
        var c = DateComponents()
        c.year = anio; c.month = mes; c.day = dia
        let cal = Calendar.current
        guard let fecha = cal.date(from: c),
              cal.component(.day, from: fecha) == dia,
              cal.component(.month, from: fecha) == mes else { return nil }
        return fecha
    }
}

// MARK: - Importar movimientos

/// **Analiza un CSV de ingresos y gastos** y dice qué pasaría antes de tocar
/// nada, como los de personas y aportes. Plan y decisiones de Iván en
/// `docs/PLAN-IMPORTAR-MOVIMIENTOS.md`.
///
/// Un Excel de tesorería dice si algo es ingreso o gasto de una de tres
/// maneras, y las tres valen:
///   1. una columna «Tipo» (ingreso/gasto, income/expense…);
///   2. el importe en negativo para los gastos («-500», «(500.00)»);
///   3. dos columnas, «Entradas» y «Salidas» — la libreta de toda la vida.
/// Si nada lo dice, la categoría del catálogo («Renta» solo es de gasto); y si
/// tampoco, lo que diga quien importa para todo el archivo (`tipoPorOmision`).
enum ImportadorMovimientos {

    enum Destino: Equatable {
        case nuevo
        /// Ese mismo movimiento ya está en Tamio (o más arriba en el archivo).
        case duplicado
        case error(String)
    }

    struct FilaAnalizada: Identifiable {
        let id = UUID()
        let linea: Int
        let tipo: TipoMovimiento?
        let fecha: String
        let monto: String
        let categoria: String
        let concepto: String
        let destino: Destino
        /// Listo para crear, sin la marca de importación: la pone quien
        /// importa, que es quien sabe el id de la importación.
        let movimiento: Movimiento?
    }

    struct Analisis: Identifiable {
        let id = UUID()
        let filas: [FilaAnalizada]
        let columnasFaltantes: [String]
        /// El orden de las fechas con que se leyó el archivo.
        let ordenDeFecha: OrdenDeFecha
        /// Ninguna fecha decía el orden: se usó el del aparato y conviene
        /// preguntarlo.
        let fechaAmbigua: Bool
        /// Categorías del archivo que no son del catálogo ni de la iglesia,
        /// con su tipo y cuántas filas las usan. Se pueden emparejar con una
        /// existente (`equivalencias`) o se crean como propias al importar.
        let categoriasNuevas: [CategoriaNueva]
        /// Fondos del archivo que Tamio no tiene (F11), con el que se les
        /// parece si hay uno. Los movimientos de un fondo que se va a crear
        /// llevan `fondo = "nuevo:<clave>"` hasta que `importar` lo crea.
        var fondosNuevos: [FondoNuevo] = []

        var aImportar: [Movimiento] {
            filas.compactMap { $0.destino == .nuevo ? $0.movimiento : nil }
        }
        var nuevos: Int { filas.filter { $0.destino == .nuevo }.count }
        var duplicados: Int { filas.filter { $0.destino == .duplicado }.count }
        var errores: [FilaAnalizada] {
            filas.filter { if case .error = $0.destino { return true }; return false }
        }
        var ingresos: [Movimiento] { aImportar.filter { $0.tipo == .ingreso } }
        var gastos: [Movimiento] { aImportar.filter { $0.tipo == .gasto } }
        /// El primer día que se importa: es lo que se compara con la fecha de
        /// apertura (Ajustes › Iglesia) para avisar del dinero contado dos veces.
        var primeraFecha: Date? { aImportar.map(\.fecha).min() }
        var ultimaFecha: Date? { aImportar.map(\.fecha).max() }
    }

    /// Un fondo del archivo que la iglesia no tiene (F11 nota 4).
    struct FondoNuevo: Identifiable, Hashable {
        let nombre: String
        let filas: Int
        /// El fondo de la iglesia que se le parece («Missions» → Misiones).
        let propuesto: String?
        var id: String { CSVLector.normalizar(nombre) }
        /// Lo que lleva el movimiento mientras el fondo no existe.
        var marca: String { "nuevo:" + id }
    }

    /// Qué hacer con un fondo que Tamio no tiene: crearlo, libre o
    /// restringido, o usar uno que ya existe (`nil` = el General).
    enum DecisionFondo: Hashable {
        case crear(restringido: Bool)
        case usar(String?)
    }

    /// **El que se parece**, para proponerlo: el mismo nombre sin acentos ni
    /// mayúsculas, o que empiecen igual (cinco letras: «Missions» y
    /// «Misiones» no; «Mision» y «Misiones» sí). Sin parecido, se propone
    /// crearlo.
    static func fondoParecido(_ nombre: String, en fondos: [Fondo]) -> Fondo? {
        let n = CSVLector.normalizar(nombre)
        if let igual = fondos.first(where: { CSVLector.normalizar($0.nombre) == n }) { return igual }
        guard n.count >= 5 else { return nil }
        return fondos.first { f in
            let o = CSVLector.normalizar(f.nombre)
            return o.count >= 5 && (o.hasPrefix(String(n.prefix(5))) || n.hasPrefix(String(o.prefix(5))))
        }
    }

    struct CategoriaNueva: Identifiable, Hashable {
        let nombre: String
        let tipo: TipoMovimiento
        let filas: Int
        var id: String { "\(tipo == .ingreso ? "i" : "g")|\(nombre)" }
    }

    /// Ver `ImportadorAportantes.campos` para el porqué de los alias. Solo la
    /// fecha es obligatoria en el mapeo: el importe puede venir en una columna
    /// o en dos (entradas y salidas), y eso lo comprueba `analizar`.
    static var campos: [CSVLector.Campo] {
        [.init("fecha", L.t("Fecha", "Date"), obligatorio: true,
               alias: ["date", "dia", "day", "fecha_de_pago", "fecha_del_movimiento",
                       "transaction_date", "posted_date", "posting_date"]),
         .init("monto", L.t("Importe", "Amount"),
               alias: ["amount", "importe", "cantidad", "valor", "total", "monto_total"]),
         .init("entrada", L.t("Entradas (ingresos)", "Money in (income)"),
               alias: ["entradas", "ingreso", "ingresos", "income", "credit", "credito", "creditos",
                       "deposito", "depositos", "deposit", "deposits", "abono", "abonos", "money_in", "inflow",
                       // Los rótulos, para que la plantilla vuelva reconocida.
                       "entradas_ingresos", "money_in_income"]),
         .init("salida", L.t("Salidas (gastos)", "Money out (expenses)"),
               alias: ["salidas", "gasto", "gastos", "egreso", "egresos", "expense", "expenses",
                       "debit", "debito", "debitos", "cargo", "cargos", "retiro", "retiros",
                       "withdrawal", "withdrawals", "money_out", "outflow", "payment", "payments",
                       "salidas_gastos", "money_out_expenses"]),
         .init("tipo", L.t("Tipo (ingreso o gasto)", "Type (income or expense)"),
               alias: ["type", "tipo_de_movimiento", "clase", "movimiento", "transaction_type",
                       "tipo_ingreso_o_gasto", "type_income_or_expense"]),
         .init("categoria", L.t("Categoría", "Category"),
               alias: ["category", "rubro", "partida", "cuenta_contable"]),
         .init("subcategoria", L.t("Subcategoría", "Subcategory"),
               alias: ["subcategory", "sub_categoria"]),
         .init("concepto", L.t("Concepto", "Description"),
               alias: ["description", "descripcion", "detalle", "memo", "concept"]),
         .init("metodo", L.t("Método de pago", "Payment method"),
               alias: ["method", "metodo_de_pago", "forma_de_pago", "payment_method", "medio"]),
         .init("persona", L.t("Persona (aportante o pagado a)", "Person (giver or paid to)"),
               alias: ["nombre", "name", "beneficiario", "pagado_a", "payee", "aportante",
                       "donante", "giver", "proveedor", "vendor", "member", "miembro", "person",
                       "persona_aportante_o_pagado_a", "person_giver_or_paid_to"]),
         .init("notas", L.t("Notas", "Notes"),
               alias: ["notes", "nota", "observaciones", "comentarios", "comments"]),
         // F11: opcional, después de Categoría en la hoja. «Class» es como
         // QuickBooks llama a los fondos.
         .init("fondo", L.t("Fondo", "Fund"),
               alias: ["fund", "fondos", "funds", "class", "clase_de_fondo", "fund_name", "nombre_del_fondo"])]
    }

    /// **Recibe el documento ya mapeado** (`CSVLector.aplicar`), como los otros
    /// dos importadores.
    ///
    /// - `existentes`: los movimientos vivos de la iglesia, para no duplicar.
    /// - `aportantes`: para ligar un ingreso a la ficha de quien lo dio.
    /// - `orden`: el que eligió quien importa; `nil` = el que diga el archivo.
    /// - `tipoPorOmision`: para las filas que no dicen si son ingreso o gasto.
    /// - `equivalencias`: categoría del archivo (normalizada) → la de Tamio.
    /// - `autor`: el nombre de quien importa, para «Registrado por».
    /// Las columnas de la plantilla que se descarga: la libreta de toda la
    /// vida (Entradas y Salidas). Sin «Importe» ni «Tipo», que son la otra
    /// forma de decir lo mismo y en la misma hoja confundirían.
    static var camposDeLaPlantilla: [CSVLector.Campo] {
        let fuera: Set<String> = ["monto", "tipo", "subcategoria"]
        return campos.filter { !fuera.contains($0.clave) }
    }

    static func analizar(_ doc: CSVLector.Documento,
                         existentes: [Movimiento],
                         aportantes: [Aportante],
                         orden elegido: OrdenDeFecha? = nil,
                         tipoPorOmision: TipoMovimiento? = nil,
                         equivalencias: [String: String] = [:],
                         fondos: [Fondo] = [],
                         decisionesFondo: [String: DecisionFondo] = [:],
                         fondoDeCategoria: (String) -> String? = { _ in nil },
                         autor: String = "") -> Analisis {
        let hayMonto = doc.filas.contains { !doc.valor($0, "monto").isEmpty }
        let hayEntradasSalidas = doc.filas.contains {
            !doc.valor($0, "entrada").isEmpty || !doc.valor($0, "salida").isEmpty
        }
        guard hayMonto || hayEntradasSalidas else {
            return Analisis(filas: [], columnasFaltantes: ["monto"], ordenDeFecha: .delAparato,
                            fechaAmbigua: false, categoriasNuevas: [])
        }

        let detectado = LectorDeFechas.orden(de: doc.filas.map { doc.valor($0, "fecha") })
        let orden = elegido ?? detectado.orden ?? .delAparato

        let porNombre = Dictionary(aportantes.map { (CSVLector.normalizar($0.nombre), $0) },
                                   uniquingKeysWith: { a, _ in a })
        let propias = Set(Catalogos.personalizadas.map { CSVLector.normalizar($0.nombre) })

        var yaEstan = Set(existentes.map { huella($0) })
        var analizadas: [FilaAnalizada] = []
        var nuevas: [String: (nombre: String, tipo: TipoMovimiento, filas: Int)] = [:]
        var fondosNuevos: [String: (nombre: String, filas: Int)] = [:]

        for (i, fila) in doc.filas.enumerated() {
            let linea = i + 2
            let textoFecha = doc.valor(fila, "fecha")
            let concepto = doc.valor(fila, "concepto")
            let categoriaArchivo = doc.valor(fila, "categoria")
            // Lo que se enseña en la previa: el importe tal como venía.
            let textoMonto = [doc.valor(fila, "monto"), doc.valor(fila, "entrada"), doc.valor(fila, "salida")]
                .first { !$0.isEmpty } ?? ""

            // Una fila sin nada (la de los totales, una separación) se salta
            // sin contarla como error.
            if fila.allSatisfy({ $0.trimmingCharacters(in: .whitespaces).isEmpty }) { continue }

            func fallo(_ motivo: String, tipo: TipoMovimiento? = nil) -> FilaAnalizada {
                FilaAnalizada(linea: linea, tipo: tipo, fecha: textoFecha, monto: textoMonto,
                              categoria: categoriaArchivo, concepto: concepto,
                              destino: .error(motivo), movimiento: nil)
            }

            // 1. Importe y tipo.
            let resuelto = importeYTipo(doc, fila, categoria: categoriaArchivo,
                                        porOmision: tipoPorOmision)
            let centavos: Centavos, tipo: TipoMovimiento
            switch resuelto {
            case .fallo(let motivo):
                analizadas.append(fallo(motivo)); continue
            case .ok(let c, let t):
                centavos = c; tipo = t
            }

            // 2. Fecha.
            guard let fecha = LectorDeFechas.dia(textoFecha, orden: orden) else {
                analizadas.append(fallo(textoFecha.isEmpty ? L.t("Sin fecha", "No date")
                                                           : L.t("Fecha no válida", "Invalid date"), tipo: tipo))
                continue
            }

            // 3. Categoría: la equivalencia elegida, la del catálogo o la de
            // la iglesia; si no, la del archivo tal cual (se creará como propia).
            let clave = CSVLector.normalizar(categoriaArchivo)
            let categoria: String
            if let elegida = equivalencias[clave] {
                categoria = Catalogos.categoriaGuardable(elegida)
            } else if categoriaArchivo.isEmpty {
                // Vacía se queda vacía: Por revisar la pide, que es su trabajo.
                categoria = ""
            } else if let delCatalogo = Catalogos.clave(deEtiqueta: categoriaArchivo) {
                categoria = delCatalogo.rawValue
            } else {
                categoria = categoriaArchivo
                if !propias.contains(clave) {
                    let k = "\(tipo == .ingreso ? "i" : "g")|\(clave)"
                    nuevas[k, default: (categoriaArchivo, tipo, 0)].filas += 1
                }
            }

            // 4. La persona: en un ingreso, la ficha si se llama igual.
            let persona = doc.valor(fila, "persona")
            let ficha = tipo == .ingreso && !persona.isEmpty ? porNombre[CSVLector.normalizar(persona)] : nil
            let subcategoria = doc.valor(fila, "subcategoria")
            let notas = doc.valor(fila, "notas")

            var m = Movimiento(
                id: UUID().uuidString, tipo: tipo, categoria: categoria,
                persona: persona.isEmpty ? nil : (ficha?.nombre ?? persona),
                folio: "", metodo: Catalogos.metodoGuardable(doc.valor(fila, "metodo")), monto: centavos, hora: "",
                fecha: fecha, registradoPor: autor,
                miembro: tipo == .ingreso && !persona.isEmpty ? (ficha?.nombre ?? persona) : nil,
                categoriaCompleta: subcategoria.isEmpty ? categoria : "\(categoria) · \(subcategoria)",
                nota: concepto.isEmpty ? nil : concepto,
                // Ya depositado (decisión de Iván, 27-oct): lo pone en un
                // corte depositado quien importa, como con los aportes.
                sinDepositar: false, comprobante: nil, auditoria: [],
                pagadoA: tipo == .gasto && !persona.isEmpty ? persona : nil,
                notasAuditoria: notas.isEmpty ? nil : notas,
                estadoRevision: .aprobado, incluidoEnCorte: tipo == .ingreso,
                // Un ingreso de una persona de la iglesia es su aporte: cuenta
                // para su constancia, como los aportes importados.
                darConstanciaAnual: ficha != nil,
                memberUid: ficha?.id,
                subcategoria: subcategoria.isEmpty ? nil : subcategoria,
                aportanteNombre: tipo == .ingreso && ficha == nil && !persona.isEmpty ? persona : nil)

            // 5. El fondo (F11 nota 3): el del archivo, o el de su categoría,
            // o el General. Uno que la iglesia no tiene se decide arriba.
            let fondoArchivo = doc.valor(fila, "fondo")
            if fondoArchivo.isEmpty {
                m.fondo = categoria.isEmpty ? nil : fondoDeCategoria(categoria)
            } else {
                let k = CSVLector.normalizar(fondoArchivo)
                if let igual = fondos.first(where: { CSVLector.normalizar($0.nombre) == k }) {
                    m.fondo = igual.id
                } else {
                    fondosNuevos[k, default: (fondoArchivo, 0)].filas += 1
                    switch decisionesFondo[k] ?? fondoParecido(fondoArchivo, en: fondos).map({ .usar($0.id) })
                            ?? .crear(restringido: false) {
                    case .usar(let id): m.fondo = id
                    case .crear: m.fondo = "nuevo:" + k
                    }
                }
            }

            let marca = huella(m)
            let destino: Destino = yaEstan.contains(marca) ? .duplicado : .nuevo
            if destino == .nuevo { yaEstan.insert(marca) }
            analizadas.append(FilaAnalizada(linea: linea, tipo: tipo, fecha: Fechas.corta(fecha),
                                            monto: Money.fmt(centavos), categoria: categoria,
                                            concepto: concepto, destino: destino, movimiento: m))
        }

        // Con fechas que se contradicen, las de la minoría no se leyeron: se
        // dice en su fila (arriba, «Fecha no válida») y aquí no se oculta.
        return Analisis(
            filas: analizadas, columnasFaltantes: [], ordenDeFecha: orden,
            fechaAmbigua: elegido == nil && detectado.orden == nil,
            categoriasNuevas: nuevas.values
                .map { CategoriaNueva(nombre: $0.nombre, tipo: $0.tipo, filas: $0.filas) }
                // Las empatadas, por nombre: sin desempate mandaba el orden
                // del diccionario y la lista saltaba en cada análisis.
                .sorted { $0.filas != $1.filas ? $0.filas > $1.filas
                                               : $0.nombre.localizedStandardCompare($1.nombre) == .orderedAscending },
            fondosNuevos: fondosNuevos.values
                .map { FondoNuevo(nombre: $0.nombre, filas: $0.filas,
                                  propuesto: fondoParecido($0.nombre, en: fondos)?.id) }
                .sorted { $0.filas != $1.filas ? $0.filas > $1.filas
                                               : $0.nombre.localizedStandardCompare($1.nombre) == .orderedAscending })
    }

    // MARK: - Piezas

    private enum ImporteYTipo {
        case ok(Centavos, TipoMovimiento)
        case fallo(String)
    }

    private static func importeYTipo(_ doc: CSVLector.Documento, _ fila: [String],
                                     categoria: String, porOmision: TipoMovimiento?) -> ImporteYTipo {
        let entrada = doc.valor(fila, "entrada"), salida = doc.valor(fila, "salida")
        let invalido = L.t("Importe no válido", "Invalid amount")

        // 3. Entradas y salidas: la columna dice el tipo.
        if !entrada.isEmpty || !salida.isEmpty {
            let e = entrada.isEmpty ? nil : importeConSigno(entrada)
            let s = salida.isEmpty ? nil : importeConSigno(salida)
            if !entrada.isEmpty && e == nil { return .fallo(invalido) }
            if !salida.isEmpty && s == nil { return .fallo(invalido) }
            // Un cero en la otra columna es lo normal en una libreta: no cuenta.
            let ve = e.map { $0.centavos } ?? 0, vs = s.map { $0.centavos } ?? 0
            switch (ve > 0, vs > 0) {
            case (true, true):
                return .fallo(L.t("Trae entrada y salida en la misma fila",
                                  "Has both money in and money out on the same row"))
            case (true, false): return .ok(ve, .ingreso)
            case (false, true): return .ok(vs, .gasto)
            case (false, false): return .fallo(L.t("El importe es cero", "The amount is zero"))
            }
        }

        let texto = doc.valor(fila, "monto")
        guard !texto.isEmpty else { return .fallo(L.t("Sin importe", "No amount")) }
        guard let (centavos, negativo) = importeConSigno(texto) else { return .fallo(invalido) }
        guard centavos > 0 else { return .fallo(L.t("El importe es cero", "The amount is zero")) }

        // 1. La columna «Tipo».
        let textoTipo = doc.valor(fila, "tipo")
        if !textoTipo.isEmpty {
            guard let t = tipo(deTexto: textoTipo) else {
                return .fallo(L.t("No se entiende el tipo «\(textoTipo)»", "Can’t tell what type «\(textoTipo)» is"))
            }
            return .ok(centavos, t)
        }
        // 2. El signo.
        if negativo { return .ok(centavos, .gasto) }
        // La categoría, si solo existe para uno de los dos.
        if let clave = Catalogos.clave(deEtiqueta: categoria) {
            let deIngreso = Catalogos.catalogoIngreso.contains { $0.clave == clave }
            let deGasto = Catalogos.catalogoGasto.contains { $0.clave == clave }
            if deIngreso && !deGasto { return .ok(centavos, .ingreso) }
            if deGasto && !deIngreso { return .ok(centavos, .gasto) }
        }
        if let porOmision { return .ok(centavos, porOmision) }
        return .fallo(L.t("No dice si es ingreso o gasto", "Doesn’t say whether it’s income or an expense"))
    }

    /// Lo que se escribe en una columna «Tipo». Por raíz, en los dos idiomas.
    static func tipo(deTexto texto: String) -> TipoMovimiento? {
        let n = CSVLector.normalizar(texto)
        let deIngreso = ["ingreso", "entrada", "income", "credit", "credito", "deposit", "deposito",
                         "abono", "in", "inflow", "revenue"]
        let deGasto = ["gasto", "egreso", "salida", "expense", "debit", "debito", "cargo",
                       "retiro", "withdrawal", "payment", "pago", "out", "outflow"]
        if deIngreso.contains(where: { n == $0 || (n.count > 3 && n.hasPrefix($0)) }) { return .ingreso }
        if deGasto.contains(where: { n == $0 || (n.count > 3 && n.hasPrefix($0)) }) { return .gasto }
        return nil
    }

    /// El importe y si venía en negativo: «-500», «-$1,234.50», «$-500»,
    /// «(500.00)» (así marca un negativo la contabilidad) o «500-».
    /// `Money.desdeTexto` no sabe de signos con símbolo delante ni de
    /// paréntesis —los paréntesis los quitaba y el gasto entraba en positivo—.
    static func importeConSigno(_ texto: String) -> (centavos: Centavos, negativo: Bool)? {
        var t = texto.trimmingCharacters(in: .whitespaces)
        var negativo = false
        if t.hasPrefix("(") && t.hasSuffix(")") {
            negativo = true
            t = String(t.dropFirst().dropLast())
        }
        if t.contains("-") {
            // Solo un menos, y fuera de las cifras: «12-50» no es un importe.
            guard t.filter({ $0 == "-" }).count == 1 else { return nil }
            let sinMenos = t.replacingOccurrences(of: "-", with: "")
            guard let i = t.firstIndex(of: "-") else { return nil }
            let antes = t[..<i], despues = t[t.index(after: i)...]
            let cifrasAntes = antes.contains(where: \.isNumber), cifrasDespues = despues.contains(where: \.isNumber)
            guard !(cifrasAntes && cifrasDespues) else { return nil }
            negativo.toggle()
            t = sinMenos
        }
        guard let c = Money.desdeTexto(t) else { return nil }
        return (abs(c), negativo)
    }

    /// Dos movimientos del mismo tipo, día, importe, categoría y concepto son
    /// el mismo. Como en los aportes, puede haber un falso positivo —dos
    /// ofrendas iguales el mismo día sin concepto—, pero omitir de más se ve en
    /// la previa y se corrige; duplicar dinero no se ve.
    static func huella(_ m: Movimiento) -> String {
        [m.tipo == .ingreso ? "i" : "g",
         CSV.fecha(m.fecha),
         String(m.monto),
         Catalogos.categoriaGuardable(m.categoria).lowercased(),
         CSVLector.normalizar(m.nota ?? "")].joined(separator: "|")
    }
}
