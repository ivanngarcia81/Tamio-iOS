import Foundation

/// Los datos institucionales de la iglesia: el membrete de los documentos y
/// quiénes los firman.
///
/// **Es el único origen de esta información.** Antes había tres copias sueltas
/// —los `@State` de Ajustes en iPhone, otros distintos en iPad, y el nombre
/// escrito a mano dentro de los PDF— y ninguna mandaba sobre las demás.
struct ConfiguracionIglesia: Equatable {
    var nombre: String = ""
    var direccion: String = ""
    var ciudad: String = ""
    var estado: String = ""
    var pais: String = ""
    var codigoPostal: String = ""
    /// EIN en Estados Unidos, RFC en México.
    var idFiscal: String = ""
    var telefono: String = ""
    var correo: String = ""
    /// Código ISO de la moneda. Dólar por defecto: la iglesia está en Estados
    /// Unidos. Se cambia en Ajustes · Iglesia.
    var moneda: String = "USD"
    var pieInstitucional: String = ""
    /// **La RUTA del logo dentro del bucket, no la imagen.** El archivo lo
    /// gestiona `LogoIglesia`; aquí solo viaja el `<church_id>/logo/<uuid>.png`
    /// que dice cuál es el vigente.
    ///
    /// Que sea una ruta y no los bytes es lo que permite que el logo se
    /// sincronice sin engordar cada bajada de la iglesia, y lo que deja saber a
    /// un aparato que el logo CAMBIÓ: la ruta lleva un UUID nuevo cada vez, así
    /// que basta comparar con lo que hay en disco.
    ///
    /// Es la diferencia con las firmas, que no se sincronizan a propósito (ver
    /// `FirmasLocales`): una firma que viaja a todos los aparatos es un sello
    /// que cualquiera puede estampar. Un logo no firma nada — es el membrete, y
    /// un membrete que cambia según el aparato desde el que se imprime no es un
    /// membrete.
    var logoPath: String = ""
    /// **El saldo de apertura, en centavos.** El dinero que la tesorería ya
    /// tenía antes del primer movimiento registrado.
    ///
    /// Era un `@State` de la pantalla de Ajustes: se tecleaba, se veía escrito,
    /// y al salir se perdía. Ahora se guarda y se sincroniza
    /// (`iglesias.saldo_inicial`, migración del 2026-09-04).
    ///
    /// **Todavía no entra en ninguna cifra, y es a propósito.** Lo que Tamio
    /// llama "saldo en caja" es el EFECTIVO SIN DEPOSITAR —lo contado se
    /// deposita íntegro, así que es lo recibido en efectivo que ningún corte
    /// depositado reclama— y un saldo de apertura no es efectivo de ofrenda
    /// esperando ir al banco: sumárselo falsearía justo la cifra que le dice al
    /// tesorero cuánto dinero tiene delante. Su sitio es el saldo acumulado del
    /// estado financiero, que hoy no existe: Reportes enseña balance por mes y
    /// sigue con cifras escritas a mano.
    var saldoInicial: Centavos = 0

    var pastorNombre: String = ""
    /// **Vacío por omisión, como en el web.** Aquí decía "Pastor",
    /// "Tesorero" y "Secretario", y esos tres literales subían tal cual a
    /// `iglesias.pastor_cargo` y compañía. El porqué de la regla y cómo se
    /// enseña un cargo vacío: `Catalogos.Cargos.omision`.
    var pastorCargo: String = ""
    var tesoreroNombre: String = ""
    var tesoreroCargo: String = ""

    /// **El contacto de la PERSONA**, no el de la iglesia.
    ///
    /// `correo` y `telefono` de arriba son los institucionales, los que van en
    /// el membrete; estos son los del tesorero y del pastor. En el iPad esas
    /// cuatro filas existían desde el principio pero eran texto FIJO —parecían
    /// campos y no lo eran— y en el teléfono no estaban. Los nombres de las
    /// columnas son los de la app web, que es donde ya vivía este dato.
    var tesoreroCorreo: String = ""
    var tesoreroTelefono: String = ""
    var pastorCorreo: String = ""
    var pastorTelefono: String = ""
    var secretarioNombre: String = ""
    var secretarioCargo: String = ""
    var imprimirFirmas: Bool = true

    // MARK: - Permisos del rol Tesorería

    /// **Son de la iglesia, no de la persona**: valen para quien ocupe el
    /// puesto. Los valores por omisión son los de Supabase.
    ///
    /// Los dos tiran para lados distintos y por eso no se leen igual:
    /// `tesoreroVePadron` **da** —hoy el tesorero no entra a Membresía y esto
    /// le abre esa pantalla, para la iglesia chica donde la misma persona
    /// lleva la tesorería y el padrón—, mientras que `tesoreroPuedeEliminar`
    /// **quita**: hoy sí puede, y apagarlo se lo retira.
    ///
    /// Hasta dónde llega cada uno, sin adornos: el del borrado es un control de
    /// verdad, pero **el que manda es el servidor** —el disparador
    /// `frenar_borrado_tesorero` deshace la baja—, y lo que hace la app es no
    /// enseñar un botón que no va a funcionar. El del padrón NO es una barrera
    /// de datos y no puede serlo: el padrón se sincroniza entero a todos los
    /// aparatos porque Aportantes lo necesita. Abre una PANTALLA.
    ///
    /// **No se suben con el resto.** Los escribe el RPC
    /// `fijar_permisos_tesoreria`, que solo acepta al administrador; meterlos
    /// en el `update` general de la iglesia dejaría que cualquiera se los
    /// cambiara a sí mismo desde su propio teléfono.
    var tesoreroVePadron: Bool = false
    var tesoreroPuedeEliminar: Bool = true

    // MARK: - Plan y suscripción

    /// `iglesias.plan`, `sub_estado` y `sub_vence`. **Solo se leen**: el plan
    /// lo administra el servidor y aquí no hay forma de cambiarlo, que es lo
    /// que el pie de Ajustes lleva diciendo desde siempre. Lo que no decía es
    /// que las dos filas —"Completo" y "Cortesía"— iban escritas a mano, así
    /// que decían eso mismo con el plan que fuera.
    var plan: String = ""
    var subEstado: String = ""
    /// Fecha ISO (`yyyy-MM-dd`), tal y como la guarda Postgres.
    var subVence: String = ""
    /// `iglesias.sub_origen`: de dónde viene el plan vigente —`web`
    /// (tamio.church), `apple` (comprado en la app) o `cortesia`—, o vacío.
    /// Solo baja, como el plan (12-nov).
    var subOrigen: String = ""

    /// `iglesias.banco_habilitado`: **el interruptor del banco** (1-oct).
    /// Apagado en todas mientras Plaid no apruebe producción, salvo en las
    /// iglesias de prueba; se enciende desde el servidor, sin sacar versión.
    /// Como el plan, solo baja: el disparador lo congela si sube del cliente.
    var bancoHabilitado: Bool = false
    /// **«Separar fondos con Class»** al exportar para QuickBooks (Q2). Las
    /// clases solo existen en QuickBooks Online Plus y Advanced: apagado, el
    /// archivo va sin Class. Sube y baja como la ficha (`iglesias.qb_separar_fondos`).
    var qbSepararFondos: Bool = true

    /// El plan, listo para enseñar. Vacío se lee "—" y no "Completo": no saber
    /// qué plan tiene una iglesia no es lo mismo que darle el mejor.
    /// **El rótulo del web, no la clave guardada.** Se guarda `completo`, y
    /// aquí salía `.capitalized` —«Completo» con la app en inglés—. Las claves
    /// y los rótulos son los del web (`i18n`, `plan.nombre`); una clave que no
    /// se conoce sale como se guardó, capitalizada, para no esconderla.
    var planLegible: String {
        let clave = plan.trimmingCharacters(in: .whitespaces).lowercased()
        switch clave {
        case "":           return "—"
        case "completo":   return L.t("Completo", "Complete")
        case "tesoreria":  return L.t("Solo Tesorería", "Treasury only")
        case "secretaria": return L.t("Solo Secretaría", "Secretariat only")
        default:           return plan.capitalized
        }
    }

    /// El estado de la suscripción, con los rótulos del web
    /// (`plan.estadoNombre`): se guardaba `cortesia` y salía «Cortesia», sin
    /// tilde y en español con la app en inglés.
    var estadoSuscripcionLegible: String {
        let clave = subEstado.trimmingCharacters(in: .whitespaces).lowercased()
        switch clave {
        case "":         return "—"
        case "activa":   return L.t("Activa", "Active")
        case "cortesia": return L.t("Cortesía", "Courtesy")
        case "prueba":   return L.t("Prueba", "Trial")
        case "vencida":  return L.t("Vencida", "Expired")
        default:         return subEstado.capitalized
        }
    }

    /// La suscripción con su vencimiento, si lo hay: "Activa · vence el 12 mar
    /// 2027". La fecha es lo único accionable de esta fila.
    var suscripcionLegible: String {
        let base = estadoSuscripcionLegible
        guard let vence = venceLegible else { return base }
        return base + " · " + L.t("vence el \(vence)", "expires \(vence)")
    }

    /// La fecha de vencimiento en la lengua de la app ("12 mar 2027"), o
    /// `nil` si no vence. La base la guarda como `yyyy-MM-dd`.
    var venceLegible: String? {
        guard !subVence.isEmpty else { return nil }
        let iso = DateFormatter()
        iso.dateFormat = "yyyy-MM-dd"
        iso.locale = Locale(identifier: "en_US_POSIX")
        guard let fecha = iso.date(from: String(subVence.prefix(10))) else { return nil }
        let salida = DateFormatter()
        salida.locale = L.locale
        salida.dateStyle = .medium
        return salida.string(from: fecha)
    }

    // MARK: - Vigencia

    /// **Qué puede hacer la iglesia con su suscripción de hoy** (26-sep-2026,
    /// decidido por Iván). Es la regla del web viejo (`evaluarVigencia`, con
    /// sus 10 días de gracia), con una diferencia a propósito: al acabarse la
    /// gracia la app no se cierra, se queda en **solo lectura**. Son los libros
    /// de la iglesia; tienen que poder verse y exportarse aunque nadie pague.
    ///
    /// - **Normal**: cortesía, sin estado todavía («» — no ha bajado, y no
    ///   saber no puede cerrar nada), sin fecha, o antes de la fecha.
    /// - **Gracia**: pasada la fecha, durante `diasDeGracia` días. Todo sigue
    ///   funcionando, con un aviso.
    /// - **Solo lectura**: después. O «vencida» sin fecha (una pausa).
    ///
    /// «Vencida» con una fecha FUTURA cuenta como normal hasta esa fecha: es la
    /// cancelación del webhook viejo, que marcaba vencida en el acto aunque el
    /// mes estuviera pagado. Así la app es justa con el webhook que haya.
    enum Vigencia: Equatable {
        case normal
        case gracia(fin: Date, dias: Int)
        case soloLectura
    }

    static let diasDeGracia = 10

    func vigencia(hoy: Date = Date()) -> Vigencia {
        #if DEBUG
        // `-vigenciaForzada soloLectura|gracia`: para ver las dos franjas con
        // una sesión de verdad sin tocar la suscripción en el servidor.
        // Con `nueva`, la de la iglesia recién creada (`nuncaSuscrita`).
        switch UserDefaults.standard.string(forKey: "vigenciaForzada") {
        case "soloLectura", "nueva": return .soloLectura
        case "gracia":      return .gracia(fin: hoy.addingTimeInterval(3 * 86_400), dias: 3)
        default:            break
        }
        #endif
        let estado = subEstado.trimmingCharacters(in: .whitespaces).lowercased()
        if estado.isEmpty || estado == "cortesia" { return .normal }

        let iso = DateFormatter()
        iso.dateFormat = "yyyy-MM-dd"
        iso.locale = Locale(identifier: "en_US_POSIX")
        guard let vence = iso.date(from: String(subVence.prefix(10))) else {
            return estado == "vencida" ? .soloLectura : .normal
        }

        let cal = Calendar.current
        let hoyDia = cal.startOfDay(for: hoy)
        // El día del vencimiento todavía es suyo.
        guard hoyDia > cal.startOfDay(for: vence) else { return .normal }
        guard let fin = cal.date(byAdding: .day, value: Self.diasDeGracia, to: cal.startOfDay(for: vence)),
              hoyDia <= fin else { return .soloLectura }
        let dias = cal.dateComponents([.day], from: hoyDia, to: fin).day ?? 0
        return .gracia(fin: fin, dias: max(dias, 0))
    }

    /// **La iglesia nació en la app y todavía no se ha suscrito** (23-dic).
    ///
    /// Nace `vencida`, sin fecha y sin origen (migración `20261223`), y los
    /// tres juntos no se dan de otra manera: quien pagó y venció tiene origen,
    /// y a quien se le acabó una cortesía el servidor le pone fecha. No debe
    /// nada, así que su franja invita en verde en vez de avisar en rojo, y
    /// puede corregir los datos de su iglesia aunque esté en solo lectura.
    var nuncaSuscrita: Bool {
        #if DEBUG
        if UserDefaults.standard.string(forKey: "vigenciaForzada") == "nueva" { return true }
        #endif
        return subEstado.trimmingCharacters(in: .whitespaces).lowercased() == "vencida"
            && subVence.trimmingCharacters(in: .whitespaces).isEmpty
            && subOrigen.trimmingCharacters(in: .whitespaces).isEmpty
    }

    // MARK: - Derivados para los documentos

    /// Segunda línea del membrete: "Monterrey, Nuevo León, México".
    var ubicacionLegible: String {
        [ciudad, estado, pais]
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: ", ")
    }

    /// Dos letras para el cuadrito de la sidebar. Iba escrito "IG" a mano,
    /// junto a un nombre también escrito a mano.
    var iniciales: String {
        let palabras = nombre.split(separator: " ").filter { $0.count > 2 }
        let letras = palabras.prefix(2).compactMap { $0.first }
        return letras.isEmpty ? "—" : String(letras).uppercased()
    }

    /// Membrete completo. Si no hay nada configurado devuelve cadena vacía en
    /// vez de un nombre inventado: un documento sin membrete es un descuido,
    /// pero uno con el nombre de otra iglesia es un error.
    var membrete: String {
        let partes = [nombre.trimmingCharacters(in: .whitespaces), ubicacionLegible]
            .filter { !$0.isEmpty }
        return partes.joined(separator: " · ")
    }

    /// Las personas con cargo en la iglesia, tengan o no activada la impresión
    /// de firmas. `firmantes` no sirve para esto: está condicionado a
    /// `imprimirFirmas`, que es una preferencia de los PDF, y la segunda firma
    /// de un corte es un control interno que no depende de cómo se imprima.
    var personas: [(nombre: String, cargo: String)] {
        [(pastorNombre, Catalogos.Cargos.cargo(pastorCargo, o: .pastor)),
         (tesoreroNombre, Catalogos.Cargos.cargo(tesoreroCargo, o: .tesorero)),
         (secretarioNombre, Catalogos.Cargos.cargo(secretarioCargo, o: .secretaria))]
            .filter { !$0.0.trimmingCharacters(in: .whitespaces).isEmpty }
    }

    /// Quiénes firman, en el orden en que se imprimen. Solo los que tienen
    /// nombre: una línea de firma en blanco no vale para nada.
    var firmantes: [(nombre: String, cargo: String)] {
        guard imprimirFirmas else { return [] }
        return [(pastorNombre, Catalogos.Cargos.cargo(pastorCargo, o: .pastor)),
                (tesoreroNombre, Catalogos.Cargos.cargo(tesoreroCargo, o: .tesorero)),
                (secretarioNombre, Catalogos.Cargos.cargo(secretarioCargo, o: .secretaria))]
            .filter { !$0.0.trimmingCharacters(in: .whitespaces).isEmpty }
    }

    /// Si falta algo para que una constancia anual sirva como comprobante
    /// fiscal. La pantalla lo avisa antes de generar el documento, no después.
    var faltaParaConstancia: [String] {
        var faltan: [String] = []
        if nombre.trimmingCharacters(in: .whitespaces).isEmpty {
            faltan.append(L.t("nombre de la iglesia", "church name"))
        }
        if idFiscal.trimmingCharacters(in: .whitespaces).isEmpty {
            faltan.append(L.t("identificación fiscal", "tax ID"))
        }
        if direccion.trimmingCharacters(in: .whitespaces).isEmpty {
            faltan.append(L.t("dirección", "address"))
        }
        return faltan
    }

    var listaParaConstancia: Bool { faltaParaConstancia.isEmpty }
}
