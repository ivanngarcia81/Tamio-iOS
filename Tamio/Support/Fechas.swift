import Foundation

/// **Un solo formato de fecha para las vistas de detalle.** El detalle de
/// aprobación mostraba "Aug 30, 2026" y el de transacción "September 3, 2026,
/// 12:05": el mismo tipo de dato con dos formatos distintos según la pantalla.
/// Aquí vive el único, y sigue al idioma de la APP (`L.locale`), no al del
/// dispositivo: con el iPhone en español y la app en inglés, `Locale.current`
/// escribía los meses en español dentro de una pantalla traducida.
enum Fechas {
    /// "28 ago 2026" · "Aug 28, 2026" — la forma de las filas de campo.
    static func corta(_ d: Date) -> String {
        fmt(L.t("d MMM yyyy", "MMM d, yyyy")).string(from: d)
    }

    /// "28 ago 2026, 12:05" · "Aug 28, 2026, 12:05" — forma corta con hora,
    /// para la fila "Fecha y hora" del detalle de transacción.
    /// `corta`, en la zona de la iglesia: para las fechas de los aportes.
    static func cortaIglesia(_ d: Date) -> String {
        formateadorIglesia(L.t("d MMM yyyy", "MMM d, yyyy")).string(from: d)
    }

    static func cortaConHora(_ d: Date, hora: String) -> String {
        "\(corta(d)), \(hora)"
    }

    /// El intervalo de un periodo del Dashboard. `hace: 1` devuelve el mismo
    /// periodo inmediatamente anterior, que es contra el que se compara para
    /// dar la variación.
    static func intervalo(_ periodo: Periodo, hace periodos: Int = 0,
                          desde hoy: Date = Date()) -> Range<Date> {
        let cal = Calendar.current
        switch periodo {
        case .mes:
            let inicio = cal.date(byAdding: .month, value: -periodos, to: inicioDeMes(hoy)) ?? hoy
            return inicio ..< (cal.date(byAdding: .month, value: 1, to: inicio) ?? inicio)
        case .trimestre:
            // El trimestre acaba al final del mes en curso, no en el trimestre
            // natural: es "los últimos tres meses", que es lo que se consulta.
            let fin = cal.date(byAdding: .month, value: 1 - periodos * 3,
                               to: inicioDeMes(hoy)) ?? hoy
            return (cal.date(byAdding: .month, value: -3, to: fin) ?? fin) ..< fin
        case .anio:
            let anio = cal.component(.year, from: hoy) - periodos
            let inicio = cal.date(from: DateComponents(year: anio, month: 1, day: 1)) ?? hoy
            let fin = cal.date(from: DateComponents(year: anio + 1, month: 1, day: 1)) ?? hoy
            return inicio ..< fin
        }
    }

    /// Días naturales que faltan para el corte de mes. Hoy el corte es el
    /// último día del mes natural; el día en que Ajustes deje configurar otro
    /// (muchas iglesias cierran el último domingo), este es el único sitio que
    /// hay que tocar.
    static func diasParaCorteDeMes(desde hoy: Date = Date()) -> Int {
        let cal = Calendar.current
        let dia = cal.startOfDay(for: hoy)
        guard let rango = cal.range(of: .day, in: .month, for: dia) else { return 0 }
        return max(0, (rango.upperBound - 1) - cal.component(.day, from: dia))
    }

    /// Primer día del mes de `d`, a medianoche: la clave con la que la lista
    /// de movimientos agrupa y compara meses.
    static func inicioDeMes(_ d: Date) -> Date {
        let cal = Calendar.current
        return cal.date(from: cal.dateComponents([.year, .month], from: d)) ?? d
    }

    /// "Septiembre" · "September" dentro del año en curso, y "Septiembre 2025"
    /// fuera de él: en un historial de varios años el mes a secas es ambiguo.
    static func mes(_ d: Date) -> String {
        let cal = Calendar.current
        let mismoAnio = cal.component(.year, from: d) == cal.component(.year, from: Date())
        return fmt(mismoAnio ? "LLLL" : "LLLL yyyy").string(from: d).capitalized
    }

    private static func fmt(_ formato: String) -> DateFormatter { L.formateador(formato) }

    // MARK: - Lectura de la semilla

    /// Meses abreviados en los dos idiomas, para reconstruir un `Date` a partir
    /// de las cadenas de la semilla ("30 ago 2026", "Aug 30, 2026"). Tabla fija
    /// y no `DateFormatter` por lo mismo que en `L`: en español ICU abrevia
    /// septiembre como "sept" según la versión del sistema.
    private static let meses: [String: Int] = [
        "ene": 1, "jan": 1, "feb": 2, "mar": 3, "abr": 4, "apr": 4,
        "may": 5, "jun": 6, "jul": 7, "ago": 8, "aug": 8,
        "sep": 9, "oct": 10, "nov": 11, "dic": 12, "dec": 12,
    ]

    /// Convierte una fecha de la semilla en `Date`, en cualquiera de los dos
    /// órdenes ("30 ago 2026" o "Aug 30, 2026"). `nil` si no la reconoce.
    /// Interpreta las fechas que devuelve Supabase, que llegan en varios
    /// formatos según la columna: ISO completo, ISO sin zona, o solo el día.
    static func desdeTexto(_ texto: String?) -> Date? {
        guard let texto, !texto.isEmpty else { return nil }
        // **Todo lo que lleva HORA se prueba antes que el día suelto**, y esto
        // incluye al `ISO8601DateFormatter`: con `.withFullDate` también acepta
        // que la cadena siga, así que `"2026-07-12 02:28"` le casaba y devolvía
        // medianoche UTC ANTES de llegar a los formatos de abajo. Añadir el
        // formato con `HH:mm` sin mover este bloque no arregló nada — lo cazó
        // `FechasDelServidorTests` en el simulador, que siguió imprimiendo
        // `-> 2026-07-12T00:00:00Z`.
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]
        if let d = iso.date(from: texto) { return d }
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = iso.date(from: texto) { return d }
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = TimeZone(identifier: "UTC")
        // **El orden manda, y por eso las que llevan hora van primero.**
        // `DateFormatter.date(from:)` acepta que la cadena SIGA después de lo
        // que el formato describe: `"yyyy-MM-dd"` casa con
        // `"2026-07-12 02:28"` y devuelve medianoche, tirando la hora sin
        // avisar. Así es como se perdían el día y la hora de los movimientos
        // que escribe la app web —33 de las 84 filas que había el 12-sep—, y
        // por qué el fallo parecía «solo» un desvío de zona.
        //
        // `HH:mm` sin segundos es justo la forma del web
        // (`2026-07-12 02:28`); las de segundos estaban y se quedan.
        for formato in ["yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd HH:mm:ss",
                        "yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd HH:mm"] {
            df.dateFormat = formato
            if let d = df.date(from: texto) { return d }
        }
        // Y solo ahora, el día suelto: medianoche UTC. Es lo último que se
        // prueba precisamente porque casa con el principio de cualquier cosa.
        iso.formatOptions = [.withFullDate]
        if let d = iso.date(from: texto) { return d }
        df.dateFormat = "yyyy-MM-dd"
        return df.date(from: texto)
    }

    /// **Un día de CALENDARIO, leído en el calendario del aparato.**
    ///
    /// `desdeTexto` y `desdeTextoFlexible` leen `"2026-09-06"` como medianoche
    /// **UTC**, que es lo correcto cuando lo que va a formatear la fecha
    /// también fija UTC —`diaLegible`, `diaSemanaCorto` y `numeroDeDia` lo
    /// hacen a propósito—. Pero para un valor que se vuelve a ESCRIBIR con
    /// `claveDia`, que formatea en la zona del aparato, esa lectura resta un
    /// día en cada vuelta al oeste de Greenwich: medido el 10-sep en un iPad
    /// en Nueva York, la fecha de una nota de seguimiento iba
    /// `2026-09-06 → 05 → 04 → 03`, una por guardado.
    ///
    /// **La alternativa obvia no sirve**, y por eso está escrito aquí: cambiar
    /// la ESCRITURA a UTC arregla la ida y vuelta y rompe la nota nueva, que
    /// nace con `Date()` —la hora actual, no medianoche—. Una nota creada a
    /// las 23:50 en Nueva York son las 03:50 UTC del día siguiente, así que
    /// escribiría mañana. Los dos extremos tienen que hablar de DÍAS, no de
    /// instantes, y eso es lo que hace esto: devuelve la medianoche LOCAL del
    /// día escrito, que es la misma que `claveDia` vuelve a escribir igual.
    ///
    /// Solo se desvía para la forma canónica `yyyy-MM-dd`, que es la que
    /// escriben los dos clientes; cualquier otra cosa —incluido un ISO con
    /// hora, que sí es un instante— sigue por el camino de siempre.
    static func diaDeCalendario(_ texto: String) -> Date? {
        guard texto.count == 10, texto.dropFirst(4).hasPrefix("-") else {
            return desdeTextoFlexible(texto)
        }
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = .current
        df.dateFormat = "yyyy-MM-dd"
        return df.date(from: texto) ?? desdeTextoFlexible(texto)
    }

    /// Fecha escrita por una persona o exportada por otro programa. Se prueba
    /// primero el ISO que genera la app y luego los formatos habituales de
    /// Excel. El día-primero va antes que el mes-primero: la app se usa en
    /// México y España, donde 03/09 es 3 de septiembre.
    static func desdeTextoFlexible(_ texto: String) -> Date? {
        if let d = desdeTexto(texto) { return d }
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        for formato in ["dd/MM/yyyy", "d/M/yyyy", "dd-MM-yyyy", "MM/dd/yyyy", "yyyy/MM/dd"] {
            df.dateFormat = formato
            if let d = df.date(from: texto) { return d }
        }
        return nil
    }

    static func desdeSemilla(_ texto: String) -> Date? {
        let piezas = texto
            .replacingOccurrences(of: ",", with: " ")
            .split(separator: " ")
            .map { String($0).lowercased() }
            .filter { !$0.isEmpty }
        guard piezas.count >= 3 else { return nil }

        var dia: Int?, mes: Int?, anio: Int?
        for pieza in piezas {
            if let m = meses[String(pieza.prefix(3))], mes == nil {
                mes = m
            } else if let n = Int(pieza) {
                if n > 31 { anio = n } else if dia == nil { dia = n }
            }
        }
        guard let dia, let mes, let anio else { return nil }
        return Calendar.current.date(from: DateComponents(year: anio, month: mes, day: dia))
    }

    // MARK: - Periodo contable

    /// **La clave de un periodo contable: `"2026-08"`.**
    ///
    /// Es un CONTRATO, no un texto para leer: viaja a
    /// `depositos_bancarios.periodo` y es con lo que la app web agrupa el
    /// estado financiero (`substr(fecha, 1, 7)`). Por eso va en
    /// `en_US_POSIX`, como el resto de formateadores de la capa de datos.
    ///
    /// Antes el periodo se guardaba escrito —"Agosto 2026"—, así que un
    /// depósito registrado desde el iPhone no lo encontraba ninguna consulta
    /// de la web, y el mismo depósito quedaba con una clave distinta según el
    /// idioma en que estuviera el teléfono al registrarlo.
    static func clavePeriodo(_ d: Date = Date()) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM"
        return f.string(from: d)
    }

    /// La clave de vuelta a `Date` (el día 1 de ese mes). `nil` si no es una
    /// clave: sirve para distinguir lo ya migrado de lo que sigue escrito.
    static func fechaDePeriodo(_ clave: String) -> Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM"
        return f.date(from: clave)
    }

    /// `"2026-08"` → `"Agosto 2026"` · `"August 2026"`. Lo que se ENSEÑA.
    /// Si le llega algo que no es una clave lo devuelve tal cual: los datos
    /// viejos siguen siendo legibles mientras no se migran.
    static func periodoLegible(_ clave: String) -> String {
        guard let d = fechaDePeriodo(clave) else { return clave }
        let s = L.formateador("LLLL yyyy").string(from: d)
        return s.prefix(1).uppercased() + s.dropFirst()
    }

    /// Traduce un periodo escrito a su clave. Reconoce los dos idiomas por la
    /// misma tabla de meses que lee la semilla, así que "Agosto 2026" y
    /// "August 2026" caen los dos en `"2026-08"`.
    static func claveDePeriodoEscrito(_ texto: String) -> String? {
        if fechaDePeriodo(texto) != nil { return texto }
        let piezas = texto.lowercased()
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map(String.init)
        var mes: Int?, anio: Int?
        for pieza in piezas {
            if let m = meses[String(pieza.prefix(3))], mes == nil { mes = m }
            else if let n = Int(pieza), n > 1900 { anio = n }
        }
        guard let mes, let anio else { return nil }
        return String(format: "%04d-%02d", anio, mes)
    }

    /// **La fecha de un día, en clave estable (`"2026-08-17"`).** Igual que
    /// `clavePeriodo`, es un contrato: viaja a `cortes.fecha` y a
    /// `depositos_bancarios.fecha`, donde todas las filas de Supabase están
    /// en ISO. Se escribía con el mes en palabras —"Lunes 17 de agosto"—, así
    /// que la columna de fecha guardaba una frase: no se podía ordenar, ni
    /// comparar, ni volver a leer como fecha, y la app web la usa para las dos
    /// cosas (`substr(fecha, 1, 10) <= ?`).
    /// `"2026-09"`. **El mes de un `Date` del aparato**, para acotar consultas
    /// por prefijo sobre una columna `fecha` de tipo "YYYY-MM-DD".
    ///
    /// Local a propósito, y por eso existe: el mes que se está mirando lo pone
    /// el usuario con `Date()` y `date(byAdding:)`, que son locales. Pasarle
    /// aquí una fecha PARSEADA —`desdeTexto` devuelve medianoche UTC— la corre
    /// al día anterior al oeste de Greenwich, y el 1 de octubre se convierte en
    /// el 30 de septiembre: la agenda de octubre salía vacía. Para ir en la
    /// otra dirección está `inicioDeMesDeClave`, que no pasa por UTC.
    /// **Un instante, no un día.** ISO 8601 en UTC, que es como el web guarda
    /// `creado_en` en el registro: ahí la hora importa —dos apuntes del mismo
    /// día se ordenan entre sí— y una clave de día no la lleva.
    ///
    /// En `en_US_POSIX` y UTC a propósito: es un formato de datos, no una
    /// preferencia. Ver el comentario de `locale`.
    static func iso(_ d: Date = Date()) -> String {
        isoFmt.string(from: d)
    }

    static func desdeISO(_ texto: String) -> Date? {
        if let d = isoFmt.date(from: texto) { return d }
        // Postgres devuelve microsegundos y un desplazamiento de zona; y una
        // fila vieja puede traer solo el día.
        if let d = isoFlexible.date(from: texto) { return d }
        return desdeTexto(texto)
    }

    private static let isoFmt: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss'Z'"
        return f
    }()

    private static let isoFlexible: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    static func claveMes(_ d: Date = Date()) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM"
        return f.string(from: d)
    }

    /// La vuelta de `claveMes`: el primer día de ese mes en el calendario del
    /// aparato. Sirve para llevar la agenda al mes de una actividad sin
    /// convertir su fecha guardada en un `Date` de UTC.
    static func inicioDeMesDeClave(_ clave: String) -> Date? {
        let partes = clave.split(separator: "-")
        guard partes.count >= 2, let a = Int(partes[0]), let m = Int(partes[1]) else { return nil }
        return Calendar.current.date(from: DateComponents(year: a, month: m, day: 1))
    }

    static func claveDia(_ d: Date = Date()) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: d)
    }

    /// La vuelta de `claveDia`: la medianoche de ese día en el calendario del
    /// aparato, como `inicioDeMesDeClave` para el mes.
    static func inicioDeDiaDeClave(_ clave: String) -> Date? {
        let partes = clave.prefix(10).split(separator: "-")
        guard partes.count == 3, let a = Int(partes[0]), let m = Int(partes[1]),
              let d = Int(partes[2]) else { return nil }
        return Calendar.current.date(from: DateComponents(year: a, month: m, day: d))
    }

    /// Una fecha guardada, escrita para leer. Acepta la clave ISO y, para lo
    /// que quedó de antes, el texto de la semilla; si no reconoce nada
    /// devuelve lo que le dieron.
    /// **Se formatea en UTC a propósito.** Una fecha de DÍA se guarda como
    /// "2026-08-17" y se lee como medianoche UTC; formatearla en la zona del
    /// aparato la corría al día anterior en cualquier huso al oeste de
    /// Greenwich — que es donde está la iglesia. Un depósito del 17 salía
    /// impreso como 16.
    static func diaLegible(_ texto: String) -> String {
        guard let d = desdeTexto(texto) ?? desdeSemilla(texto) else { return texto }
        let f = L.formateador(L.t("d MMM yyyy", "MMM d, yyyy"))
        f.timeZone = TimeZone(identifier: "UTC")
        return f.string(from: d)
    }

    /// Un día sin año, para las listas: "23 sep" · "Sep 23". En UTC por lo
    /// mismo que `diaLegible`: la fecha de día se lee como medianoche UTC.
    static func diaLegibleCorto(_ texto: String) -> String {
        guard let d = desdeTexto(texto) ?? desdeSemilla(texto) else { return texto }
        let f = L.formateador(L.t("d MMM", "MMM d"))
        f.timeZone = TimeZone(identifier: "UTC")
        return f.string(from: d)
    }

    /// La fecha de un DOCUMENTO, escrita entera: "7 de septiembre de 2026" ·
    /// "September 7, 2026". Es la que encabeza una carta.
    ///
    /// Toma una `Date` y no un texto porque el formulario de la carta guarda
    /// `fechaEmision` como `Date`. **Sin fijar UTC**, al contrario que
    /// `diaLegible`: aquí no hay una fecha de día parseada a medianoche UTC
    /// que corregir, hay un instante elegido en el aparato, y forzarle UTC lo
    /// correría un día en el sentido contrario.
    static func diaLegibleLargo(_ fecha: Date) -> String {
        L.formateador(L.t("d 'de' MMMM 'de' yyyy", "MMMM d, yyyy")).string(from: fecha)
    }

    /// `"DOM"` · `"SUN"`. **En UTC, como `diaLegible`**, y por la misma razón
    /// que su comentario: las fechas de la app se PARSEAN en UTC, así que
    /// leerlas con el calendario del aparato las corre un día hacia atrás en
    /// cualquier zona al oeste de Greenwich — que es donde está la iglesia.
    ///
    /// Lo enseñaba `Servicio`: la pastilla decía "SÁB 5" al lado de un
    /// subtítulo que decía "6 sep 2026", que es domingo. La pastilla usaba el
    /// calendario local y el subtítulo `diaLegible`, que sí fija UTC.
    static func diaSemanaCorto(_ texto: String) -> String {
        guard let d = desdeTextoFlexible(texto) else { return "" }
        let f = L.formateador("EEE")
        f.timeZone = TimeZone(identifier: "UTC")
        return f.string(from: d).uppercased()
    }

    /// `"6"`. En UTC por lo mismo: ver `diaSemanaCorto`.
    static func numeroDeDia(_ texto: String) -> String {
        guard let d = desdeTextoFlexible(texto) else { return "" }
        return String(calendarioUTC.component(.day, from: d))
    }

    /// El calendario con el que se leen las fechas GUARDADAS. `Calendar.current`
    /// es el correcto para "hoy" —la secretaria vive en su zona— pero no para
    /// una fecha que se guardó como texto y se parseó en UTC.
    static let calendarioUTC: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        return c
    }()

    /// **La zona de la iglesia: Eastern (`America/New_York`), para todas**
    /// (decidido por Iván el 15-oct). Los movimientos se guardan como INSTANTE
    /// en UTC —«2026-10-08T02:17:51Z»— y su día, su mes y su año dependen de
    /// dónde se lean: en UTC eso es el 8 de octubre y en Eastern, el 7 a las
    /// 22:17. Los aportes se leían el año en UTC y el mes en la zona del
    /// aparato, así que un mismo aporte podía caer en dos meses distintos.
    /// Por ahora rige solo para los aportes (ficha, lista, constancia y su PDF).
    static let zonaIglesia: TimeZone = TimeZone(identifier: "America/New_York") ?? .current

    static let calendarioIglesia: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = zonaIglesia
        return c
    }()

    /// Un `DateFormatter` en el idioma de la app y en la zona de la iglesia.
    static func formateadorIglesia(_ formato: String) -> DateFormatter {
        let f = L.formateador(formato)
        f.timeZone = zonaIglesia
        return f
    }

    /// **El año de un aporte, en la zona de la iglesia.** Era UTC: una ofrenda
    /// del 31 de diciembre a las 21:00 en Eastern ya es 1 de enero en UTC, y
    /// se iba a la constancia del año siguiente —un documento que se firma—.
    ///
    /// Existe para que la respuesta esté en UN sitio: la misma cuenta estaba
    /// escrita cuatro veces —dos en el modelo y dos en la pantalla que imprime
    /// la constancia— y podían separarse sin que nadie lo decidiera.
    static func anio(de fecha: Date) -> Int {
        calendarioIglesia.component(.year, from: fecha)
    }

    /// El mes (1…12) de un aporte, en la zona de la iglesia.
    static func mes(de fecha: Date) -> Int {
        calendarioIglesia.component(.month, from: fecha)
    }

    /// El 1 de enero de ese año a medianoche, en la zona de la iglesia.
    static func inicioDeAnio(_ anio: Int) -> Date {
        calendarioIglesia.date(from: DateComponents(year: anio, month: 1, day: 1)) ?? Date()
    }

    /// `"2026"`. Se saca de la clave del periodo y no con un formateador
    /// aparte, para que un movimiento no pueda caer en un mes de un año y en
    /// otro año distinto.
    static func claveAnio(_ d: Date = Date()) -> String {
        String(clavePeriodo(d).prefix(4))
    }
}
