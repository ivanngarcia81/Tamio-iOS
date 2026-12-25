import Foundation
#if canImport(UIKit)
import UIKit
#endif

/// Área de la iglesia a la que pertenece un apunte del registro.
enum ApunteArea: String {
    case tesoreria, secretaria
    /// Lo que ve todo el mundo. Existe en el web desde el principio —el `area`
    /// decide quién lo ve— y aquí faltaba, así que una nota no tenía dónde
    /// caer y se guardaba como si fuera de secretaría.
    case general

    var etiqueta: String {
        switch self {
        case .tesoreria:  return L.t("Tesorería", "Treasury")
        case .secretaria: return L.t("Secretaría", "Secretary")
        case .general:    return L.t("General", "General")
        }
    }

    init(clave: String) { self = ApunteArea(rawValue: clave) ?? .general }
}

/// **Qué se registra.** Las claves son las del web (`SUCESOS` en `src/db.ts`):
/// lo que viaja a la base es la clave, y el TEXTO se compone al leer.
///
/// Esa es la razón de ser de esta tabla. El web la escribió para sustituir a
/// `mensajes`, que guardaba la frase ya armada y "por eso se quedaba congelada
/// en un idioma"; el iOS estaba repitiendo el mismo error, con el `texto` ya
/// escrito dentro del apunte. Un registro anotado en español ahora se lee en
/// inglés si quien mira tiene la app en inglés.
enum TipoSuceso: String, CaseIterable {
    // Tesorería
    case movEliminado, corteEntregado, corteDepositado, segundaFirma, descuadre
    /// Un traspaso entre fondos que se borró (F5 nota 8). No es un movimiento
    /// y no deja historial propio: este apunte es su rastro.
    case traspasoEliminado
    /// El administrador reabrió un presupuesto aprobado (P4 nota 5): vuelve a
    /// borrador hasta que se apruebe otra vez.
    case presupuestoReabierto
    /// El cierre de mes (C19). Los escribe el servidor al cerrar, firmar,
    /// devolver o reabrir: la app solo los lee.
    case mesCerrado, mesFirmado, mesDevuelto, mesReabierto, mesVueltoACerrar, mesUnaFirma
    /// Alguien dijo «No registrarla en octubre» de un recurrente cuyo mes se
    /// cerró antes (C13c). Lo escribe la app.
    case recurrenteSaltado
    /// Se descartó un depósito, un traspaso o un cambio que llegó con el mes ya
    /// cerrado (C14).
    case noEntroDescartado
    // Secretaría
    case estadoMiembro, bajaMiembro, cartaEmitida, actaCerrada
    // De la casa: el único que escribe una persona, y el único que usa `cuerpo`.
    case nota

    /// El área decide quién lo ve, y va aquí —no en cada sitio que registra—
    /// para que la respuesta a "¿quién ve esto?" esté en un solo lugar.
    var area: ApunteArea {
        switch self {
        case .movEliminado, .corteEntregado, .corteDepositado, .segundaFirma, .descuadre, .traspasoEliminado,
             .presupuestoReabierto, .mesCerrado, .mesFirmado, .mesDevuelto, .mesReabierto, .mesVueltoACerrar, .mesUnaFirma,
             .recurrenteSaltado, .noEntroDescartado:
            return .tesoreria
        case .estadoMiembro, .bajaMiembro, .cartaEmitida, .actaCerrada:
            return .secretaria
        case .nota:
            return .general
        }
    }

    /// **Lo que no cuadró.** Los dos que piden que alguien mire: un descuadre
    /// y una baja de movimiento, que es "el único que hace desaparecer dinero
    /// de las cuentas", como lo dice el web.
    var esAlerta: Bool { self == .descuadre || self == .movEliminado }

    var esDelCierre: Bool {
        [.mesCerrado, .mesFirmado, .mesDevuelto, .mesReabierto, .mesVueltoACerrar, .mesUnaFirma].contains(self)
    }

    /// Qué dice la pastilla roja de una alerta. Los dos avisan, pero no de lo
    /// mismo: la del descuadre decía "No cuadró" para los dos, y un movimiento
    /// dado de baja no es un conteo que no cuadró.
    var etiquetaAlerta: String? {
        switch self {
        case .descuadre:    return L.t("No cuadró", "Didn't match")
        case .movEliminado: return L.t("Dinero dado de baja", "Money removed")
        default:            return nil
        }
    }

    init(clave: String) { self = TipoSuceso(rawValue: clave) ?? .nota }
}

/// Filtros de la barra superior del Registro.
enum FiltroRegistro: String, CaseIterable, Identifiable {
    case todo, tesoreria, secretaria, notas
    var id: String { rawValue }
    var etiqueta: String {
        switch self {
        case .todo: return L.t("Todo", "All")
        case .tesoreria: return L.t("Tesorería", "Treasury")
        case .secretaria: return L.t("Secretaría", "Secretary")
        case .notas: return L.t("Notas", "Notes")
        }
    }
}

/// Un apunte del registro: una línea de lo que pasó en la iglesia.
///
/// **Guarda las piezas, no la frase.** Tenía `texto`, `hora`, `grupo` y
/// `fecha` escritos: cuatro cadenas ya redactadas, en el idioma de quien las
/// escribió y con "HOY" congelado en el día que se guardaron —al día siguiente
/// el apunte seguía diciendo HOY—. Ahora lleva el `tipo`, los `datos` que lo
/// rellenan y el instante, y las cuatro se componen al leer.
///
/// El registro sigue guardando copias y no referencias: el `folio` y el nombre
/// de quien hizo la cosa van dentro de `datos` como instantánea, porque si esa
/// persona se da de baja el registro tiene que seguir diciendo quién fue.
struct Apunte: Identifiable, Hashable {
    let id: String
    let tipo: TipoSuceso
    /// Las piezas del texto: `["nombre": "María", "de": "activo"]`. Vacío en
    /// las notas, que traen su `cuerpo`.
    let datos: [String: String]
    /// Solo las notas. Lo automático lo compone `tipo` + `datos`.
    let cuerpo: String
    /// Quién lo hizo, como instantánea del nombre.
    let autor: String
    /// El instante, ISO 8601. Antes eran `hora` y `grupo` ya escritos.
    let creadoEn: Date

    /// **Quién lo ve.** Lo automático lo decide su `tipo` —la respuesta a
    /// "¿quién ve esto?" en un solo sitio, como en el web—, pero en las notas
    /// lo elige quien escribe: la hoja de nota ofrece Tesorería o Secretaría y
    /// esa decisión es suya, no del tipo. Por eso se guarda y solo se deriva
    /// cuando no se dice.
    let area: ApunteArea

    var esNota: Bool { tipo == .nota }
    var esAlerta: Bool { tipo.esAlerta }

    /// El folio congelado, si el suceso lo tiene.
    var folio: String? { datos["folio"] }

    /// **El aparato que lo anotó**, como clave: `iphone`, `ipad` o `mac`. Lo
    /// pone `anotarSuceso`; el web no lo escribe.
    @MainActor static var dispositivoActual: String {
        #if os(macOS)
        return "mac"
        #else
        return UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone"
        #endif
    }

    /// «iPad», «iPhone», «Mac»; `nil` si el apunte no lo guardó.
    var dispositivo: String? {
        switch datos["dispositivo"] {
        case "iphone": return "iPhone"
        case "ipad":   return "iPad"
        case "mac":    return "Mac"
        case let otro?: return otro.isEmpty ? nil : otro
        case nil:      return nil
        }
    }

    /// **La frase, compuesta al leer.** Un registro anotado en español se lee
    /// en inglés si quien mira tiene la app en inglés, que es justo lo que el
    /// web arregló al retirar `mensajes`.
    var texto: String {
        if tipo == .nota { return cuerpo }
        // La primera clave que traiga algo. **Las claves son las del web** —es
        // quien escribió la tabla—, pero iOS llegó a escribir otras en dos
        // sucesos (`nombre` por `destinatario`, `quien` por `firmante`), y esos
        // apuntes ya están en la base de la iglesia: si solo se leyera la buena
        // se quedarían en guiones para siempre.
        func d(_ claves: String...) -> String {
            for k in claves where !(datos[k] ?? "").isEmpty { return datos[k]! }
            return "—"
        }
        switch tipo {
        case .movEliminado:
            return L.t("Se eliminó el movimiento «\(d("concepto"))» de \(d("monto")) (folio \(d("folio")))",
                       "Transaction «\(d("concepto"))» for \(d("monto")) was deleted (folio \(d("folio")))")
        case .traspasoEliminado:
            return L.t("Se eliminó el traspaso de \(d("monto")) de \(d("de")) a \(d("a")); el dinero volvió a \(d("de"))",
                       "The \(d("monto")) transfer from \(d("de")) to \(d("a")) was deleted; the money went back to \(d("de"))")
        case .presupuestoReabierto:
            return L.t("Se reabrió el presupuesto \(d("anio")) aprobado; vuelve a borrador",
                       "The approved \(d("anio")) budget was reopened; it’s a draft again")
        case .mesCerrado:
            return L.t("Se cerró \(mesDelCierre) con \(totalDelCierre)", "\(mesDelCierre) was closed at \(totalDelCierre)")
        case .mesVueltoACerrar:
            return L.t("Se volvió a cerrar \(mesDelCierre) con \(totalDelCierre)", "\(mesDelCierre) was closed again at \(totalDelCierre)")
        case .mesUnaFirma:
            return L.t("Se cerró \(mesDelCierre) con una sola firma y \(totalDelCierre)",
                       "\(mesDelCierre) was closed with one signature at \(totalDelCierre)")
        case .mesFirmado:
            return L.t("\(autor) firmó \(mesDelCierre) (versión \(d("version")))", "\(autor) signed \(mesDelCierre) (version \(d("version")))")
        case .mesDevuelto:
            return L.t("\(autor) devolvió \(mesDelCierre): «\(d("nota"))»", "\(autor) sent \(mesDelCierre) back: “\(d("nota"))”")
        case .mesReabierto:
            return L.t("Se reabrió \(mesDelCierre): «\(d("nota"))»", "\(mesDelCierre) was reopened: “\(d("nota"))”")
        case .noEntroDescartado:
            let q = d("concepto"), m = d("monto")
            switch d("que") {
            case "deposito": return L.t("Se descartó el depósito «\(q)» de \(m): \(mesDelCierre) ya estaba cerrado",
                                        "The deposit “\(q)” for \(m) was discarded: \(mesDelCierre) was already closed")
            case "traspasoFondo": return L.t("Se descartó el traspaso «\(q)» de \(m): \(mesDelCierre) ya estaba cerrado",
                                             "The transfer “\(q)” for \(m) was discarded: \(mesDelCierre) was already closed")
            default: return L.t("Se descartó un cambio en «\(q)» de \(m): \(mesDelCierre) ya estaba cerrado",
                                "A change to “\(q)” for \(m) was discarded: \(mesDelCierre) was already closed")
            }
        case .recurrenteSaltado:
            return L.t("«\(d("concepto"))» no se registró en \(mesDelCierre)", "“\(d("concepto"))” wasn’t recorded in \(mesDelCierre)")
        case .corteEntregado:
            // Con su plural: «con 1 movimiento», «con 18 movimientos» (QA,
            // 3-oct; antes «movimiento(s)»).
            let n = d("movimientos")
            return n == "1"
                ? L.t("Salió de la caja el corte «\(d("corte"))», con 1 movimiento",
                      "The «\(d("corte"))» batch left the cash box, with 1 transaction")
                : L.t("Salió de la caja el corte «\(d("corte"))», con \(n) movimientos",
                      "The «\(d("corte"))» batch left the cash box, with \(n) transactions")
        case .corteDepositado:
            return L.t("El corte «\(d("corte"))» llegó al banco",
                       "The «\(d("corte"))» batch reached the bank")
        case .segundaFirma:
            return L.t("\(d("firmante", "quien")) dio la segunda firma del corte «\(d("corte"))»\(modoEntreParentesis)",
                       "\(d("firmante", "quien")) gave the second signature of the «\(d("corte"))» batch\(modoEntreParentesis)")
        case .descuadre:
            return L.t("El corte «\(d("corte"))» NO cuadró: se contaron \(d("contado")) y no coincide con lo registrado",
                       "The «\(d("corte"))» batch did NOT match: \(d("contado")) counted, which differs from what was recorded")
        case .estadoMiembro:
            let de = Self.estadoLeido(d("de")), a = Self.estadoLeido(d("a"))
            return L.t("\(d("nombre")) pasó de \(de) a \(a)",
                       "\(d("nombre")) went from \(de) to \(a)")
        case .bajaMiembro:
            let motivo = Self.motivoLeido(datos["motivo"] ?? "")
            return L.t("\(d("nombre")) se dio de baja del padrón: \(motivo)",
                       "\(d("nombre")) was removed from the roster: \(motivo)")
        case .cartaEmitida:
            return L.t("Se emitió la carta \(d("folio")) a \(d("destinatario", "nombre"))",
                       "Letter \(d("folio")) issued to \(d("destinatario", "nombre"))")
        case .actaCerrada:
            // El acta del web lleva título; las que anotó iOS hasta hoy, solo
            // folio. Sin título la frase es la de antes y no dice «—».
            guard let titulo = datos["titulo"], !titulo.isEmpty else {
                return L.t("Se cerró el acta \(d("folio"))", "Minutes \(d("folio")) were closed")
            }
            return L.t("Se cerró el acta «\(titulo)» (\(d("folio")))",
                       "Minutes «\(titulo)» (\(d("folio"))) were closed")
        case .nota:
            return cuerpo
        }
    }

    /// Cómo se pinta cada suceso del cierre: verde lo que cierra o firma,
    /// naranja lo que devuelve o reabre.
    var estiloDelCierre: (capsula: String, simbolo: String, pide: Bool) {
        switch tipo {
        case .mesFirmado:       (L.t("Mes firmado", "Month signed"), "signature", false)
        case .mesDevuelto:      (L.t("Mes devuelto", "Month sent back"), "arrow.uturn.backward", true)
        case .mesReabierto:     (L.t("Mes reabierto", "Month reopened"), "lock.open", true)
        case .mesVueltoACerrar: (L.t("Mes vuelto a cerrar", "Month closed again"), "lock", false)
        case .mesUnaFirma:      (L.t("Una sola firma", "One signature"), "lock", false)
        default:                (L.t("Mes cerrado", "Month closed"), "lock", false)
        }
    }
    /// «octubre de 2026» · «October 2026».
    var mesDelCierre: String {
        guard let p = datos["periodo"], p.count == 7 else { return "—" }
        return L.t("\(FechasCierre.mes(p)) de \(p.prefix(4))", "\(FechasCierre.Mes(p)) \(p.prefix(4))")
    }
    /// El servidor lo guarda en centavos: la frase se compone aquí.
    var totalDelCierre: String { datos["total"].flatMap { Int($0) }.map { Money.saldo($0) } ?? "—" }

    /// `" (contó el dinero)"` · `" (revisó el registro)"` · `""`. El web lo
    /// guarda crudo —`conteo` o `revision`— y lo enseña así; aquí se lee, que
    /// es la razón de ser de esta tabla: la clave viaja, la frase se compone.
    private var modoEntreParentesis: String {
        switch datos["modo"] {
        case "conteo":   return L.t(" (contó el dinero)", " (counted the money)")
        case "revision": return L.t(" (revisó lo registrado)", " (reviewed the record)")
        default:         return ""
        }
    }

    /// **Cada estado en el idioma de quien mira** (QA, 12-oct). El web guarda
    /// la clave cruda —`enProceso`, `trasladado`— y iOS guardaba la etiqueta
    /// ya traducida, así que en inglés salía «went from enProceso to active» y
    /// en español «pasó de visitor a active». Se lee cualquiera de las tres
    /// formas: la clave, la etiqueta en español y la etiqueta en inglés.
    static func estadoLeido(_ v: String) -> String {
        let crudo = v.trimmingCharacters(in: .whitespaces)
        let clave: String
        switch crudo.lowercased() {
        case "active":                   clave = "activo"
        case "inactive":                 clave = "inactivo"
        case "visitor":                  clave = "visitante"
        case "enproceso", "en proceso", "in process": clave = "enProceso"
        case "transferred":              clave = "trasladado"
        case "deceased":                 clave = "fallecido"
        case "withdrawn":                clave = "retirado"
        case "removed":                  clave = "baja"
        default:                         clave = crudo
        }
        // Las tres de baja son el `estadoDeBaja` del web, con la etiqueta que
        // ya da `Baja` para cada motivo.
        let etiqueta: String
        switch clave {
        case "trasladado": etiqueta = Baja(fecha: "", motivo: "traslado").etiqueta
        case "fallecido":  etiqueta = Baja(fecha: "", motivo: "fallecimiento").etiqueta
        case "retirado":   etiqueta = Baja(fecha: "", motivo: "retiro").etiqueta
        default:           etiqueta = EstadoMiembro.etiqueta(clave: clave)
        }
        return etiqueta.lowercased()
    }

    /// El motivo de una baja como se lee en la ficha, no la clave del catálogo
    /// («traslado» → «traslado a otra iglesia»). Vacío dice que no lo hubo, en
    /// el idioma de quien mira: iOS guardaba «sin motivo» ya escrito.
    static func motivoLeido(_ m: String) -> String {
        let limpio = m.trimmingCharacters(in: .whitespaces)
        if limpio.isEmpty || limpio == "—" || limpio == "sin motivo" || limpio == "no reason given" {
            return L.t("sin motivo", "no reason given")
        }
        guard Baja.motivos.contains(limpio) else { return limpio }
        return Baja.etiquetaMotivo(limpio).lowercased()
    }

    /// **«Lo que se guardó», leído.** Cada clave de `datos` con su nombre y su
    /// valor en el idioma de quien mira: el inspector del Mac enseñaba
    /// `tipoMovimiento · gasto` y `dispositivo · ipad` tal cual. Sigue saliendo
    /// TODO lo guardado —es para auditar—, solo que legible; una clave que no
    /// se conoce va cruda antes que esconderse. `corteId` no: es un UUID que
    /// a quien audita no le dice nada, y el corte ya va por su nombre.
    var guardadoLegible: [(etiqueta: String, valor: String)] {
        let orden = ["concepto", "monto", "folio", "tipoMovimiento", "corte", "movimientos",
                     "primeraFirma", "firmante", "quien", "modo", "contado", "nombre",
                     "destinatario", "titulo", "de", "a", "motivo", "periodo", "total", "version", "nota", "sin_acceso", "dispositivo"]
        let claves = datos.keys.filter { $0 != "corteId" && $0 != "recurrente" && $0 != "que" && !(tipo.esDelCierre && (datos[$0] ?? "").isEmpty) }.sorted { x, y in
            let ix = orden.firstIndex(of: x) ?? orden.count
            let iy = orden.firstIndex(of: y) ?? orden.count
            return ix != iy ? ix < iy : x < y
        }
        // Las frases las quieren en minúscula («pasó de activo a…»); en una fila sola, no.
        func mayuscula(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }
        return claves.map { k in
            let v = datos[k] ?? ""
            let etiqueta: String
            var valor = v.isEmpty ? "—" : v
            switch k {
            case "concepto":     etiqueta = L.t("Concepto", "Description")
            case "monto":        etiqueta = L.t("Monto", "Amount")
            case "folio":        etiqueta = "Folio"
            case "tipoMovimiento":
                etiqueta = L.t("Era un", "It was")
                if v == "ingreso" { valor = L.t("Ingreso", "Income") }
                if v == "gasto"   { valor = L.t("Gasto", "Expense") }
            case "corte":        etiqueta = L.t("Corte", "Batch")
            case "movimientos":  etiqueta = L.t("Entradas", "Entries")
            case "primeraFirma": etiqueta = L.t("Primera firma", "First signature")
            case "firmante", "quien": etiqueta = L.t("Segunda firma", "Second signature")
            case "modo":
                etiqueta = L.t("Cómo firmó", "How it was signed")
                if v == "conteo"   { valor = L.t("Contó el dinero", "Counted the money") }
                if v == "revision" { valor = L.t("Revisó el registro", "Reviewed the record") }
            case "contado":      etiqueta = L.t("Se contaron", "Counted")
            case "nombre":       etiqueta = L.t("Nombre", "Name")
            case "destinatario": etiqueta = L.t("Para", "To")
            case "titulo":       etiqueta = L.t("Título", "Title")
            case "de":           etiqueta = L.t("Antes", "Before"); valor = mayuscula(Self.estadoLeido(valor))
            case "a":            etiqueta = L.t("Después", "After"); valor = mayuscula(Self.estadoLeido(valor))
            case "motivo":       etiqueta = L.t("Motivo", "Reason"); valor = mayuscula(Self.motivoLeido(v))
            case "dispositivo":  etiqueta = L.t("Dispositivo", "Device"); valor = dispositivo ?? "—"
            case "periodo":      etiqueta = L.t("Mes", "Month"); valor = mayuscula(mesDelCierre)
            case "total":        etiqueta = L.t("Saldo", "Balance"); valor = totalDelCierre
            case "version":      etiqueta = L.t("Versión", "Version")
            case "nota":         etiqueta = tipo == .mesReabierto ? L.t("Motivo", "Reason") : L.t("Nota", "Note")
            case "sin_acceso":   etiqueta = L.t("Perdió el acceso", "Lost access")
            default:             etiqueta = k
            }
            return (etiqueta, valor)
        }
    }

    /// `19:14` en español, `7:14 PM` en inglés: era `HH:mm` fijo, y en inglés
    /// el Mac ya enseñaba `7:14 PM` del mismo apunte.
    var hora: String {
        let f = L.formateador(L.t("HH:mm", "h:mm a"))
        return f.string(from: creadoEn)
    }

    /// `"HOY"` · `"AYER"` · `"22 AGO 2026"`. **Se calcula contra hoy**: iba
    /// escrito, así que un apunte guardado ayer seguía diciendo HOY para
    /// siempre.
    var grupo: String {
        let cal = Calendar.current
        if cal.isDateInToday(creadoEn)     { return L.t("HOY", "TODAY") }
        if cal.isDateInYesterday(creadoEn) { return L.t("AYER", "YESTERDAY") }
        return L.formateador(L.t("d MMM yyyy", "MMM d, yyyy"))
            .string(from: creadoEn).uppercased()
    }

    /// `"Hoy · 30 de agosto"`, para el detalle. Con el año cuando no es el de
    /// ahora: la lista lo pone en la cabecera del día y la ficha lo callaba.
    var fecha: String {
        let cal = Calendar.current
        let esteAnio = cal.component(.year, from: creadoEn) == cal.component(.year, from: Date())
        let dia = L.formateador(esteAnio ? L.t("d 'de' MMMM", "MMMM d")
                                         : L.t("d 'de' MMMM 'de' yyyy", "MMMM d, yyyy"))
            .string(from: creadoEn)
        if cal.isDateInToday(creadoEn)     { return L.t("Hoy · \(dia)", "Today · \(dia)") }
        if cal.isDateInYesterday(creadoEn) { return L.t("Ayer · \(dia)", "Yesterday · \(dia)") }
        return dia
    }

    init(id: String, tipo: TipoSuceso, datos: [String: String] = [:],
         cuerpo: String = "", autor: String, creadoEn: Date,
         area: ApunteArea? = nil) {
        self.id = id; self.tipo = tipo; self.datos = datos; self.cuerpo = cuerpo
        self.autor = autor; self.creadoEn = creadoEn
        self.area = area ?? tipo.area
    }

    // **La igualdad es el CONTENIDO, no el id.** Swift la sintetiza a partir de
    // todos los campos; aquí había `l.id == r.id`, y con eso SwiftUI da por
    // buena la vista que ya tiene: dos fichas con el mismo id y distinto
    // contenido son "iguales", así que se cambiaba un dato y la pantalla seguía
    // enseñando el viejo. Visto por Iván en su iPhone el 10-sep: la ficha de un
    // donativo decía "Folio P-9" —sin subir— mientras la lista y el servidor ya
    // decían "Folio 9".
    //
    // **El `hash` sigue siendo el id a propósito:** dos valores iguales tienen
    // el mismo id, así que se cumple que lo igual comparta hash, y nada de lo
    // que ya lo usara cambia de comportamiento.
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}
