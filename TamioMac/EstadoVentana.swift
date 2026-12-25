import AppKit
import Observation
import SwiftUI

/// **Lo que sabe la ventana y no sabe el modelo de datos.**
///
/// Vive aparte de `Navegacion` —que es de las dos plataformas— porque nada de
/// esto existe en el teléfono: un inspector que se abre y se cierra, un campo
/// de filtro en la barra de herramientas, la fila seleccionada de una tabla.
/// Meterlo en `Navegacion` obligaría al iPhone a cargar con estado que nunca
/// va a usar.
@Observable
final class EstadoVentana {

    /// **La sección elegida, y vive aquí y no en la vista.**
    ///
    /// Empezó siendo un `@State` dentro de `VentanaPrincipal`, que es donde
    /// parece que debe estar. No sirve: la barra de menús es una escena
    /// hermana de la ventana, no una vista dentro de ella, así que un menú
    /// —o el ⌘, de Configuración— no puede tocar el estado privado de la
    /// vista. Subiéndolo aquí lo alcanzan los dos.
    var seccion: SeccionMac = {
        #if DEBUG
        // `-modoRevision.seccion presupuesto` abre ahí: para sacar capturas con
        // la ventana oculta, sin pulsar la barra lateral (ni quitarle el
        // teclado a quien esté usando el Mac).
        if let s = UserDefaults.standard.string(forKey: "modoRevision.seccion"),
           let elegida = SeccionMac(rawValue: s) { return elegida }
        #endif
        return .inicio
    }()

    /// **La página de Configuración, aquí y no en la ventana.** Cambiar el
    /// tamaño de letra (o el idioma) reconstruye la ventana con `.id`, y con un
    /// `@State` de la ventana se volvía a «Cuenta»: elegías «Muy grande» en
    /// Preferencias y Preferencias desaparecía.
    var seccionAjustes: SeccionAjustes = .cuenta

    /// **La bienvenida a la vista.** Aquí y no en la raíz porque la vuelve a
    /// abrir un menú —Ayuda › Bienvenida a Tamio, como en el handoff—, y la
    /// barra de menús no alcanza el estado privado de una vista. Arranca de la
    /// bandera del aparato, que es la misma del iPhone.
    var viendoBienvenida = !PreferenciasApp.bienvenidaVista

    /// **El menú Tamio › Cerrar sesión…** El diálogo vive en Configuración ›
    /// Cuenta, que es quien sabe contar lo que falta por subir; el menú solo
    /// levanta esto y Configuración lo recoge y lo baja.
    var pidiendoCierreSesion = false

    /// **El testigo del ⌘N: "la pantalla de delante, abre tu alta".**
    ///
    /// Vive aquí por el mismo motivo que `seccion`, y esta vez el motivo es un
    /// fallo medido: el ⌘N estaba declarado en el botón de la cabecera de
    /// Agenda, así que **solo respondía con el foco en el contenido**. Con el
    /// foco en la barra lateral la "n" se la come la selección por teclas de la
    /// lista, y el atajo no hacía nada —que es peor que no tenerlo, porque se
    /// aprende y se usa a ciegas—. Un menú es una escena hermana de la ventana
    /// y no depende de dónde esté el foco; para alcanzarlo desde ahí, el
    /// disparador tiene que estar fuera de la vista.
    ///
    /// **Uno solo para las catorce secciones, y no uno por pantalla.** Solo
    /// existe la pantalla que se está viendo, así que no hay dos que puedan
    /// responder a la vez; quién abre qué lo dice `SeccionMac.altaTitulo`. La
    /// pantalla lo apaga al cerrar su hoja.
    var pidiendoAlta = false
    /// **El traspaso que pide abrirse o borrarse desde el inspector** (F5 nota
    /// 8): el inspector es otra vista y no alcanza la hoja de Fondos, igual que
    /// con `pidiendoAlta`.
    var traspasoPedido: PedidoTraspaso?
    var traspasoABorrar: TraspasoFondo?
    /// «Cambiar el fondo del gasto» (F10): la ventana lleva a Gastos con ese
    /// gasto elegido y su menú Fondo en el inspector.
    var abrirGasto: Movimiento?

    /// **Lo que pide un botón del inspector a la pantalla que se ve** (handoff
    /// 9, 8g–8m: «Pedir firmas…», «Asignar equipo», «Vista previa PDF»). Por
    /// lo mismo que `pidiendoAlta`: el inspector es otra vista y no alcanza las
    /// hojas privadas de la pantalla. La pantalla lo atiende y lo vuelve a `nil`.
    var pedido: PedidoInspector?

    enum PedidoInspector: Equatable {
        case firmasActa, pdfActa
        case equipoServicio, asistenciaServicio
        case pdfCarta, emitirCarta, completarCarta
        case editarMiembro, seguimientoMiembro
        case editarActividad
    }

    /// El subtítulo de la ventana en Banco («Chase · actualizado hace 2 h»).
    /// Lo escribe la bandeja, que es quien sabe cuándo cambia la conexión.
    var subtituloBanco = ""

    /// **Si «Crear movimiento…» (+ y ⌥⌘N) puede hacer algo en Banco**: solo en
    /// «Sin apuntar», con alguna línea asentada elegida. Fuera de ahí el botón
    /// seguía encendido y no hacía nada (Iván, 7-oct). Lo escribe la bandeja.
    var bancoPuedeCrear = false

    /// La lista con la que abrir la bandeja del banco cuando se llega desde
    /// otra pantalla (Reportes, el inspector). La bandeja la consume y la vacía.
    var bancoLista: String?
    /// Y de qué cuenta: el cierre manda a las líneas de la que se concilia.
    var bancoCuenta: String?

    /// Cierre de mes: el mes elegido y lo que hay abierto dentro.
    let cierre = RutaCierreMac()
    /// El corte que pide verse desde el cierre, como `abrirGasto`.
    var abrirCorte: Corte?
    /// Lo que pide el cierre no ha bajado a este Mac.
    var noEstaAqui = false

    /// **Lo que "Duplicar ⌘D" copia de un movimiento para la captura rápida.**
    ///
    /// La captura es otra escena (`Window`), así que la tabla no puede
    /// rellenarle los campos directamente: lo deja aquí, que lo comparten las
    /// dos, y la captura lo consume al leerlo. **Solo rellena, no guarda**:
    /// guardar sigue siendo ⌘S, con quien captura mirando.
    struct PlantillaCaptura: Equatable {
        let tipo: TipoMovimiento
        let categoria: String
        let metodo: String
        let monto: Centavos
    }
    var plantillaCaptura: PlantillaCaptura?

    /// **El movimiento que se está editando** (Mac 1). Lo piden la ficha, el
    /// menú del botón derecho y ⌘E; la hoja la presenta la tabla.
    var editando: Movimiento?
    /// El recurrente elegido (Mac 2). Excluye a la fila elegida abajo: la ficha
    /// de la derecha es una sola.
    var serieElegida: MovimientoRecurrente.ID?
    var editandoSerie: MovimientoRecurrente?
    var parandoSerie: MovimientoRecurrente?

    /// El testigo de "Importar personas…", por el mismo motivo que
    /// `pidiendoAlta`: el menú es una escena hermana y no alcanza el estado de
    /// una vista. Lo encienden el menú, la invitación, el estado vacío de
    /// Membresía y Configuración › Datos; lo apaga `ImportarPersonasMac` al
    /// abrir el selector.
    var pidiendoImportarAportantes = false
    /// Lo mismo para «Importar aportes…».
    var pidiendoImportarAportes = false
    /// «Constancias anuales…» (decisión 1.e): la piden la barra de Aportantes
    /// y el menú Archivo; la hoja cuelga de Aportantes.
    var pidiendoConstancias = false
    /// «Exportar para QuickBooks…» (Q1): lo piden Reportes y Archivo; la hoja
    /// cuelga de la ventana.
    var pidiendoExportarQB = false
    /// **Presupuesto (P1–P8)**: la vista elegida en la barra, si la pantalla
    /// está en el editor (P3) y las hojas que pide la barra.
    var vistaPresupuesto: VistaPresupuesto = .anio
    var editandoPresupuesto = false
    var pidiendoAprobarPresupuesto = false
    var pidiendoReabrirPresupuesto = false
    var pidiendoPDFPresupuesto = false
    var pidiendoCopiarPresupuesto = false
    var verDoceMesesPresupuesto = false
    /// La categoría que pide «Ver el presupuesto» de un aviso P8.
    var presupuestoCategoria: String?
    /// «Ver movimientos» del presupuesto (nota 6): a qué tabla y qué
    /// categoría buscar.
    var categoriaPedida: (seccion: SeccionMac, categoria: String)?
    /// Abrir Configuración en una sección concreta (el «Mapeo…» de Q1).
    var ajustePedido: SeccionAjustes?
    /// Y para «Importar movimientos…» (docs/PLAN-IMPORTAR-MOVIMIENTOS.md).
    var pidiendoImportarMovimientos = false

    /// **«Trae tus datos», la invitación que sigue a la bienvenida.**
    ///
    /// Dos tiempos, y el primero es solo una promesa: `ofrecerTraerDatos` se
    /// enciende al cerrar la bienvenida, pero la invitación no sale hasta que
    /// la primera sincronización termina. Decidirlo antes sería mirar un
    /// padrón vacío porque aún no ha bajado, y ofrecerle importar a una
    /// secretaria cuya iglesia ya está montada —el caso que el handoff pide
    /// expresamente evitar—.
    var ofrecerTraerDatos = false
    /// La suscripción al terminar el registro (R4). Antes que «Trae tus
    /// datos», que en solo lectura no podría importar nada.
    var ofrecerSuscripcion = false
    /// En DEBUG, `-mostrarTraerDatos YES` la abre al arrancar: la iglesia de
    /// prueba ya tiene padrón y sin esto la invitación no se puede mirar.
    #if DEBUG
    var viendoTraerDatos = UserDefaults.standard.bool(forKey: "mostrarTraerDatos")
    #else
    var viendoTraerDatos = false
    #endif

    /// El panel de la derecha. **Empieza abierto**, como en la maqueta: es
    /// donde se lee el detalle de lo seleccionado, y una ventana que arranca
    /// sin él parece que le falta algo.
    var inspectorAbierto = true

    /// **El inspector flotando encima del contenido**, que es como lo dibuja el
    /// handoff 8 a media pantalla (decisión de Iván, 24-sep): a 900 pt no cabe
    /// como columna sin empujar el contenido, así que se abre por encima.
    var inspectorFlotando = false

    /// Si hay inspector a la vista, de cualquiera de las dos maneras.
    var inspectorVisible: Bool { inspectorAbierto || inspectorFlotando }

    /// Por debajo de este ancho de ventana el inspector abre flotando. Con él
    /// como columna, la ventana más estrecha que cabe es de unos 1090
    /// (Inicio, medido el 24-sep).
    static let anchoParaInspectorFijo: CGFloat = 1100

    /// **⌘I y el botón de la barra.** La forma se decide AL PULSAR, mirando el
    /// ancho de la ventana en ese momento, y no midiendo la ventana todo el
    /// rato: un estado que cambiaba con el ancho a mitad del layout de AppKit
    /// fue lo que tumbó la app al plegar paneles (`PantallaReportes`, 24-sep).
    func alternarInspector() {
        if inspectorVisible {
            inspectorAbierto = false
            inspectorFlotando = false
            return
        }
        let ancho = NSApp.keyWindow?.frame.width ?? .infinity
        if ancho < Self.anchoParaInspectorFijo {
            inspectorFlotando = true
        } else {
            inspectorAbierto = true
        }
    }

    /// El periodo del que se habla: lo que en la maqueta es el selector de tres
    /// posiciones de la barra de herramientas. Encuadra Ingresos y Gastos
    /// (`MovimientosViewModel.intervalo`); hasta el 18-oct no lo leía nadie.
    var periodo: Periodo = .mes
    /// Un día dentro del periodo que se ve. Las flechas ‹ › lo mueven una
    /// semana, un mes o un año; cambiar de Semana a Año lo conserva, así que
    /// septiembre pasa a 2026 y no al año en curso.
    var ancla: Date = {
        #if DEBUG
        // `-modoRevision.mes 2026-10`: para las capturas de un mes cerrado.
        if ModoRevision.sinLogin, let m = UserDefaults.standard.string(forKey: "modoRevision.mes"),
           let d = Fechas.desdeISO(m + "-15T17:00:00Z") { return d }
        #endif
        return Date()
    }()

    /// La semana, el mes o el año de `ancla`, con el mismo calendario con que
    /// el ViewModel cuenta los meses (`Fechas.inicioDeMes`).
    var intervalo: DateInterval {
        let cal = Calendar.current
        let unidad: Calendar.Component = periodo == .semana ? .weekOfYear : periodo == .mes ? .month : .year
        return cal.dateInterval(of: unidad, for: ancla) ?? DateInterval(start: ancla, duration: 0)
    }

    /// ¿Es el periodo de hoy? Si no, el título lo dice y «Hoy» vuelve.
    var esPeriodoActual: Bool { intervalo.contains(Date()) }

    /// «Octubre 2026», «2026» o «12 – 18 oct 2026».
    var tituloPeriodo: String {
        let i = intervalo
        switch periodo {
        case .mes:
            return Fechas.periodoLegible(Fechas.clavePeriodo(i.start))
        case .ano:
            return L.formateador("yyyy").string(from: i.start)
        case .semana:
            let fin = i.end.addingTimeInterval(-1)
            let mismoMes = Calendar.current.isDate(i.start, equalTo: fin, toGranularity: .month)
            let desde = L.formateador(mismoMes ? "d" : L.t("d MMM", "MMM d")).string(from: i.start)
            let hasta = L.formateador(L.t("d MMM yyyy", "MMM d, yyyy")).string(from: fin)
            return "\(desde) – \(hasta)".replacingOccurrences(of: ".", with: "")
        }
    }

    /// Una semana, un mes o un año hacia atrás (−1) o hacia delante (+1).
    func moverPeriodo(_ paso: Int) {
        let unidad: Calendar.Component = periodo == .semana ? .weekOfYear : periodo == .mes ? .month : .year
        ancla = Calendar.current.date(byAdding: unidad, value: paso, to: ancla) ?? ancla
    }

    /// El texto del campo "Filtrar" de la barra de herramientas. Es por sección
    /// a propósito: filtrar Ingresos y saltar a Aportantes no debe arrastrar el
    /// filtro anterior, que es lo que hace que una lista parezca vacía.
    var filtros: [String: String] = [:]

    /// La fila elegida en cada tabla, también por sección y por lo mismo.
    var seleccion: [String: String] = [:]

    /// La densidad de las filas, del menú Ver. Los tres valores y sus alturas
    /// salen de la maqueta.
    /// **Cómoda por omisión**, que es la densidad con la que está dibujado el
    /// handoff. Arrancaba en media y las filas salían más apretadas que el
    /// diseño.
    var densidad: Densidad = .comoda

    enum Periodo: String, CaseIterable, Identifiable {
        case semana, mes, ano
        var id: String { rawValue }
        var titulo: String {
            switch self {
            case .semana: return L.t("Semana", "Week")
            case .mes:    return L.t("Mes", "Month")
            case .ano:    return L.t("Año", "Year")
            }
        }
    }

    enum Densidad: String, CaseIterable, Identifiable {
        case comoda, media, compacta
        var id: String { rawValue }
        var titulo: String {
            switch self {
            case .comoda:   return L.t("Cómoda", "Comfortable")
            case .media:    return L.t("Media", "Medium")
            case .compacta: return L.t("Compacta", "Compact")
            }
        }
        /// Alto de fila en puntos. 28 / 34 / 42, como la maqueta.
        var altoFila: CGFloat {
            switch self {
            case .compacta: return 28
            case .media:    return 34
            case .comoda:   return 42
            }
        }
    }

    /// **El testigo de "vuelve a leer de la base".**
    ///
    /// La sincronización escribe por debajo, sin pasar por ningún ViewModel.
    /// Las pantallas que ya habían cargado no se enteran, así que en un Mac
    /// recién estrenado la tabla se quedaba vacía aunque los datos acabaran de
    /// bajar. Subiendo este número se les pide que relean.
    private(set) var recarga = 0
    func recargar() { recarga += 1 }

    func filtro(_ s: SeccionMac) -> String { filtros[s.rawValue] ?? "" }

    /// El alto de fila que toca ahora mismo.
    /// Con el tamaño de letra de Tamio: con «Muy grande» la letra no cabía en
    /// la fila de la densidad elegida.
    var altoDeFila: CGFloat { Letra.pt(densidad.altoFila) }
    func ponerFiltro(_ texto: String, en s: SeccionMac) { filtros[s.rawValue] = texto }
}
