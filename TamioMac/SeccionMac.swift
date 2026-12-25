import SwiftUI

/// **Las secciones de la app de Mac, en el orden de la maqueta.**
///
/// Los identificadores son LOS MISMOS que usa `Navegacion` en iOS —`"inicio"`,
/// `"porRevisar"`, `"config"`…— y eso no es casualidad: así la selección de
/// esta barra lateral se guarda tal cual en el estado compartido, y lo que ya
/// mueve la navegación desde dentro de una pantalla —el "Ver todos" del
/// Inicio— sigue funcionando sin traducir nada entre plataformas.
///
/// **Están las quince, incluidas las cuatro que la maqueta no dibuja**:
/// Registro de servicios, Cartas y traslados, Informes de membresía y el
/// Registro. Se decidió el 19-sep REDISEÑARLAS para el Mac en vez de traer las
/// del iPad tal cual: el Mac, el iPad y el iPhone son apps distintas, no copias
/// la una de la otra.
///
/// Rediseñar no es inventar de cero. La maqueta ya define los patrones y cada
/// una cae en uno: Registro y Servicios en la TABLA ordenable de Ingresos;
/// Cartas e Informes en el patrón de Reportes —lista a la izquierda, documento
/// a la derecha—. Lo que cambia es el contenido, no el lenguaje.
enum SeccionMac: String, CaseIterable, Identifiable {
    case inicio
    // Fondos después de Gastos (F4 nota 1); solo sale si la iglesia separa
    // fondos, y eso lo decide la barra, que es quien lee los fondos.
    // Presupuesto, después de Fondos (diseño P1 iPad y Mac).
    case ingresos, gastos, fondos, presupuesto, miembros, reportes, depositos, banco, cierre, porRevisar
    // El orden de SECRETARÍA sigue al handoff donde éste manda —Membresía,
    // Actas, Informes de membresía, Agenda—; Servicios y Cartas, que el
    // handoff no dibuja, se colocan detrás de Informes.
    // El orden de SECRETARÍA sigue al handoff: Membresía, Actas, Registro de
    // servicios, Informes de membresía, Agenda. Cartas, que el handoff no
    // dibuja, va detrás de Informes.
    case membresia, actas, servicios, informes, cartas, agenda
    case registro, config

    var id: String { rawValue }

    /// Dónde va cada una dentro de la barra lateral.
    enum Grupo: Int, CaseIterable, Identifiable {
        case portada, tesoreria, secretaria, pie
        var id: Int { rawValue }

        /// Los grupos sin título no dibujan cabecera **ni triángulo de
        /// plegado**: plegar un grupo de un solo elemento no ahorra nada y deja
        /// un control que no hace nada visible.
        var titulo: String? {
            switch self {
            case .portada, .pie: return nil
            case .tesoreria:     return L.t("TESORERÍA", "TREASURY")
            case .secretaria:    return L.t("SECRETARÍA", "SECRETARY")
            }
        }
    }

    var grupo: Grupo {
        switch self {
        case .inicio: return .portada
        case .ingresos, .gastos, .fondos, .presupuesto, .miembros, .reportes, .depositos, .banco, .cierre, .porRevisar:
            return .tesoreria
        case .membresia, .actas, .servicios, .cartas, .informes, .agenda:
            return .secretaria
        case .registro, .config: return .pie
        }
    }

    /// El rótulo. **Sale de `Sidebar.swift` palabra por palabra**, para que la
    /// misma iglesia con un iPad y un Mac no lea dos nombres para lo mismo.
    var titulo: String {
        switch self {
        case .inicio:     return L.t("Inicio", "Home")
        case .ingresos:   return L.t("Ingresos", "Income")
        case .gastos:     return L.t("Gastos", "Expenses")
        case .fondos:     return L.t("Fondos", "Funds")
        case .presupuesto: return L.t("Presupuesto", "Budget")
        case .miembros:   return L.t("Aportantes", "Contributors")
        case .reportes:   return L.t("Reportes", "Reports")
        case .depositos:  return L.t("Depósitos", "Deposits")
        case .banco:      return L.t("Banco", "Bank")
        case .cierre:     return L.t("Cierre de mes", "Month-end close")
        case .porRevisar: return L.t("Por revisar", "To review")
        case .membresia:  return L.t("Membresía", "Membership")
        case .actas:      return L.t("Actas", "Minutes")
        case .servicios:  return L.t("Registro de servicios", "Service log")
        case .cartas:     return L.t("Cartas y traslados", "Letters & transfers")
        case .informes:   return L.t("Informes de membresía", "Membership reports")
        case .agenda:     return L.t("Agenda", "Calendar")
        case .registro:   return L.t("Registro", "Log")
        case .config:     return L.t("Configuración", "Settings")
        }
    }

    /// **El rótulo del ⌘N de esta sección, y `nil` cuando no hay alta.**
    ///
    /// La barra de menús tiene UNA sola orden de alta y su nombre cambia con la
    /// sección: "Nueva actividad…" en Agenda, "Nuevo miembro…" en Membresía.
    /// **No son trece órdenes con el mismo ⌘N**, que es a donde llevaba el
    /// primer intento: dos elementos de menú con el mismo atajo dejan a macOS
    /// eligiendo cuál dispara, y con trece pantallas por escribir eso se vuelve
    /// una lotería. Una orden contextual también es lo que hace un Mac: ⌘N crea
    /// "lo nuevo de donde estás".
    ///
    /// `nil` apaga la orden, y apagada es lo que corresponde mientras la
    /// pantalla sea de solo lectura: un atajo que no hace nada se aprende igual
    /// y falla el día que hay prisa. **Aquí entra cada hoja que se escriba.**
    ///
    /// El ⌥⌘N del movimiento no pasa por aquí: es global y funciona en
    /// cualquier sección, porque la captura rápida es una ventana suya.
    var altaTitulo: String? {
        switch self {
        case .membresia: return L.t("Nuevo miembro…", "New member…")
        case .actas:     return L.t("Nueva acta…", "New minutes entry…")
        case .agenda:    return L.t("Nueva actividad…", "New event…")
        case .cartas:    return L.t("Nueva carta…", "New letter…")
        case .servicios: return L.t("Nuevo culto…", "New service…")
        case .registro:  return L.t("Anotar…", "Add note…")
        case .banco:     return L.t("Crear movimiento…", "Create entry…")
        // El + de Fondos es el «Traspaso…» del diseño (F4 · F5).
        case .fondos:    return L.t("Traspaso…", "Transfer…")
        default:         return nil
        }
    }

    /// **El rótulo del ⌥⌘N, que nunca está apagado.**
    ///
    /// Donde la sección tiene alta propia, es la suya; donde no, es un
    /// movimiento nuevo —la captura rápida—, que es lo que hace el handoff:
    /// `newForScreen()` cae en `quick` cuando la pantalla no tiene hoja. Así el
    /// atajo significa siempre lo mismo, "lo nuevo de donde estoy", y no hay
    /// una tecla que unas veces responde y otras no.
    var altaTituloOMovimiento: String {
        altaTitulo ?? L.t("Nuevo movimiento…", "New movement…")
    }

    /// **La captura rápida, solo desde Inicio y Tesorería.** En Informes de
    /// membresía y en Configuración el + abría ingresos y gastos (Iván,
    /// 7-oct): en Secretaría no es «lo nuevo de donde estoy», y a la
    /// secretaria le abría un formulario que el servidor no le deja guardar.
    var abreCapturaRapida: Bool {
        altaTitulo == nil && (grupo == .portada || grupo == .tesoreria)
    }

    /// Si el + y el ⌥⌘N hacen algo aquí: su alta propia o la captura rápida.
    var tieneAlta: Bool { altaTitulo != nil || abreCapturaRapida }

    /// **Y si a quien ha entrado le toca dar de alta aquí.**
    ///
    /// El rótulo de arriba dice qué se crea; esto, quién puede. Van separados
    /// porque el rótulo es de la sección y el permiso es de la persona, y la
    /// orden del menú necesita los dos. Membresía es la única con puerta hoy:
    /// `administraPadron`, el mismo que esconde el `+` en iOS —un tesorero solo
    /// entra si la iglesia le abre el padrón—.
    ///
    /// **Esto esconde la orden; no es la barrera.** La barrera está en Supabase,
    /// como dice `Permisos`.
    func altaPermitida(_ p: Permisos) -> Bool {
        guard tieneAlta else { return false }
        // La captura rápida es de ingresos y gastos: no de la secretaria.
        if abreCapturaRapida && p.rol == .secretaria { return false }
        switch self {
        case .membresia: return p.administraPadron
        // M11: la secretaria ve el banco pero no empareja ni crea desde él.
        case .banco:     return p.rol != .secretaria
        default:         return true
        }
    }

    /// **Si a quien ha entrado le toca esta sección**, con las mismas reglas
    /// que la barra del iPad (`Sidebar.swift`): a la secretaria, de Tesorería
    /// solo le queda Reportes, y no tiene Inicio; al tesorero, de Secretaría
    /// solo Membresía y solo si la iglesia le abre el padrón. La barra del Mac
    /// no preguntaba más que por el banco, y la secretaria veía Ingresos,
    /// Gastos y Aportantes (1-oct).
    ///
    /// Banco pregunta solo por el rol y el interruptor: si hay un banco
    /// conectado lo mira la barra, que es quien lo lee.
    func visible(_ p: Permisos) -> Bool {
        switch self {
        case .inicio:    return p.ve(.inicio)
        case .reportes:  return p.ve(.reportes)
        case .banco:     return p.veBanco
        case .ingresos, .gastos, .fondos, .presupuesto, .miembros, .depositos, .cierre, .porRevisar:
            return p.ve(.tesoreria)
        case .membresia: return p.vePadron
        case .actas, .servicios, .cartas, .informes, .agenda:
            return p.ve(.secretaria)
        case .registro:  return p.ve(.registro)
        case .config:    return true
        }
    }

    /// Adónde se va cuando la sección elegida deja de tocarle.
    static func inicial(_ p: Permisos) -> SeccionMac {
        SeccionMac(rawValue: p.seccionInicial) ?? .config
    }

    /// Los símbolos son los de `Sidebar.swift`, por el mismo motivo que los
    /// rótulos. Todos existen en macOS 26.
    var icono: String {
        switch self {
        case .inicio:     return "house"
        case .ingresos:   return "arrow.down"
        case .gastos:     return "arrow.up"
        case .fondos:     return "chart.pie"
        case .presupuesto: return "gauge.with.dots.needle.33percent"
        case .miembros:   return "person.2"
        case .reportes:   return "chart.bar"
        case .depositos:  return "building.columns"
        case .banco:      return "banknote"
        case .cierre:     return "calendar.badge.checkmark"
        case .porRevisar: return "tray"
        case .membresia:  return "person.text.rectangle"
        case .actas:      return "doc.text"
        case .servicios:  return "book"
        case .cartas:     return "envelope"
        case .informes:   return "doc.plaintext"
        case .agenda:     return "calendar"
        case .registro:   return "list.bullet.rectangle"
        case .config:     return "gearshape"
        }
    }

    /// El número de ⌘1…⌘9, cuando lo tiene.
    ///
    /// **Solo nueve, y en el orden de la maqueta.** Agenda se queda sin atajo
    /// —no cabe en un dígito— y Configuración usa ⌘, que es el de todo el
    /// sistema y no se toca.
    var atajo: Character? {
        switch self {
        case .inicio:     return "1"
        case .ingresos:   return "2"
        case .gastos:     return "3"
        case .miembros:   return "4"
        case .reportes:   return "5"
        case .depositos:  return "6"
        case .porRevisar: return "7"
        case .registro:   return "0"
        case .membresia:  return "8"
        case .actas:      return "9"
        case .servicios, .cartas, .informes, .agenda, .config, .banco, .cierre, .fondos, .presupuesto:
            return nil
        }
    }

    /// Las de un grupo, en orden de declaración.
    static func del(_ grupo: Grupo) -> [SeccionMac] {
        allCases.filter { $0.grupo == grupo }
    }

    /// **Qué secciones tienen algo que enseñar en el inspector.**
    ///
    /// Reportes no aparece siquiera en el `switch` que lo construye —cae al
    /// `default`, que devuelve `.nada`— y Configuración devuelve un resumen sin
    /// campos cuyo texto es un cartel señalando a la izquierda. Ver el
    /// comentario del `.inspector`.
    ///
    /// **Actas, igual desde el 23-sep**: con un acta elegida decía «Esta
    /// pantalla todavía no alimenta el inspector», y abierto le quitaba 310 pt
    /// a una cabecera que ya trunca sus botones («Colle…», «PDF…»).
    var alimentaInspector: Bool {
        switch self {
        // Actas sí desde el 8h: la ficha del acta con sus firmas y botones.
        // Informes tampoco: el 8j no le da inspector.
        case .reportes, .config, .banco, .cierre, .informes: return false
        default: return true
        }
    }

}
