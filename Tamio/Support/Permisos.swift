import Foundation
import Observation
import os
import Supabase

/// **Quién puede qué, en un solo sitio.**
///
/// Los permisos son una cuenta a dos: el ROL de quien entró (`perfiles.rol`) y
/// los interruptores de la IGLESIA (`iglesias.tesorero_*`). Ninguno de los dos
/// basta solo, y por eso no se puede preguntar "¿está encendido el permiso?"
/// desde una pantalla: apagar "eliminar movimientos" no le quita el botón al
/// administrador, y encender "ver el padrón" no se lo da a nadie que ya lo
/// tenía. Repartir esa cuenta por las vistas es cómo se acaba con dos pantallas
/// que responden distinto a la misma pregunta.
///
/// **Esto no es la barrera.** La barrera está en Supabase: el disparador
/// `frenar_borrado_tesorero` deshace la baja que hiciera un tesorero sin
/// permiso, y el RPC `fijar_permisos_tesoreria` rechaza a quien no sea
/// administrador. Lo de aquí evita enseñar botones que el servidor va a
/// rechazar, que es una cortesía, no un control.
struct Permisos {
    let rol: SesionSupabase.Perfil.Rol
    let iglesia: ConfiguracionIglesia

    /// Puede borrar movimientos. Solo se le retira al TESORERO, y solo si la
    /// iglesia lo apagó: es literalmente la condición del disparador.
    var puedeEliminarMovimientos: Bool {
        escribe && !(rol == .tesorero && !iglesia.tesoreroPuedeEliminar)
    }

    /// **Puede anotar, cambiar o borrar algo.** `false` solo en solo lectura,
    /// cuando la suscripción venció y pasó la gracia (`SoloLectura`). Lo
    /// preguntan los botones de alta de cada pantalla; la barrera de verdad
    /// está en la cola de salida.
    var escribe: Bool {
        ModoRevision.sinLogin || iglesia.vigencia() != .soloLectura
    }

    /// Entra a Membresía, el padrón de Secretaría. Al tesorero solo si la
    /// iglesia se lo abrió; a los demás siempre.
    ///
    /// Ojo con lo que esto NO hace: los miembros se sincronizan igual a todos
    /// los aparatos, porque Aportantes los necesita. Abre una pantalla.
    var vePadron: Bool { ve(.padron) }

    /// Cambia los permisos de la iglesia. Solo el administrador, igual que el
    /// RPC: enseñarle los interruptores encendidos a un tesorero que no puede
    /// moverlos es prometerle algo que el servidor le va a negar.
    var administraPermisos: Bool { rol == .administrador }

    /// **Da de alta y de baja a personas del padrón.** Es trabajo de
    /// Secretaría; el administrador también, el tesorero no — ni con
    /// `tesoreroVePadron`, que abre la pantalla y no el acta. Decidido el
    /// 2026-09-05, para las dos apps.
    ///
    /// **Salvo en el plan "solo Tesorería"**: ahí no HAY Secretaría, y el
    /// tesorero mantiene su propio padrón. Es el matiz que el app web ya tenía
    /// en `puedeCrearMiembros` y que aquí faltaba: con la regla absoluta, una
    /// iglesia en ese plan no podría dar de alta a nadie desde el teléfono.
    /// Un plan vacío —todavía no bajó— se trata como completo: mejor esconder
    /// un botón de más que enseñar uno que el servidor va a rechazar.
    ///
    /// El tesorero no lo necesita: un diezmo de alguien sin ficha se registra
    /// con `aportante_nombre`, sin dar de alta a nadie. Y la baja de membresía
    /// —con fecha, motivo e historial— nunca fue suya: es la que deja
    /// constancia de qué pasó con esa persona.
    ///
    /// Como todo lo de aquí, esto esconde botones; no es la barrera. La
    /// barrera es `frenar_baja_tesorero`, en `supabase/sync-p2-padron.sql`
    /// del repo del web, escrito y sin aplicar.
    var administraPadron: Bool {
        escribe && (rol != .tesorero || iglesia.plan.trimmingCharacters(in: .whitespaces) == "tesoreria")
    }

    // MARK: - Qué áreas ve cada rol

    /// **El reparto de la app por rol** (decidido el 2026-09-04):
    ///
    /// - **Administrador**: todo.
    /// - **Tesorero**: solo Tesorería. Nada de Secretaría —salvo Membresía, si
    ///   la iglesia se la abre con `tesoreroVePadron`, que es la excepción que
    ///   Supabase modela a propósito—.
    /// - **Secretaria**: solo Secretaría, más **Reportes de solo lectura**,
    ///   porque necesita las cifras del mes para las actas y para la junta sin
    ///   poder tocar un movimiento.
    ///
    /// Inicio va con Tesorería y no es una pantalla neutra: enseña el saldo en
    /// caja, los ingresos y los gastos. Por eso la secretaria no lo ve y su app
    /// arranca en Secretaría.
    ///
    /// Ajustes lo ve todo el mundo: hay que poder cerrar sesión, poner el
    /// candado y cambiar el idioma. Pero no todas sus secciones —eso lo
    /// reparte `veAjuste(_:)`, aquí abajo.
    enum Area: CaseIterable {
        case inicio, tesoreria, reportes, secretaria, padron, registro, ajustes
    }

    func ve(_ area: Area) -> Bool {
        switch rol {
        case .administrador:
            return true
        case .tesorero:
            switch area {
            case .inicio, .tesoreria, .reportes, .registro, .ajustes: return true
            // La excepción de la iglesia, no del rol.
            case .padron: return iglesia.tesoreroVePadron
            case .secretaria: return false
            }
        case .secretaria:
            switch area {
            case .secretaria, .padron, .reportes, .registro, .ajustes: return true
            case .inicio, .tesoreria: return false
            }
        }
    }

    /// **Qué secciones de Ajustes ve cada rol.** Son las dos reglas que el app
    /// web ya tenía en `ZONAS` (`visible: verTesoreria` y `visible: esAdmin`) y
    /// que aquí faltaban: las ocho filas se pintaban para todo el mundo.
    ///
    /// No es cosmética. La Zona de riesgo no borra nada —esos dos botones están
    /// apagados hasta que exista la restauración—, pero **exporta**: de ahí
    /// salen los CSV de movimientos y de aportantes, con la tesorería y el
    /// padrón enteros. Una secretaria, a quien la navegación le cierra
    /// Tesorería, se los llevaba desde Ajustes; y un tesorero sin
    /// `tesoreroVePadron` se llevaba el padrón que no puede ni abrir. Es el
    /// mismo agujero que ya cierra `areasDelRegistro`: **lo que la navegación
    /// cierra por delante no puede quedar abierto por detrás.**
    ///
    /// Categorías va con `ve(.tesoreria)` y no con el rol suelto porque son las
    /// categorías de ingresos y gastos: contenido de Tesorería viviendo en una
    /// pantalla que ve todo el mundo.
    ///
    /// Cuenta y Preferencias no se tocan a propósito: cerrar sesión, el candado
    /// y el idioma tienen que estar para cualquiera.
    func veAjuste(_ seccion: SeccionAjustes) -> Bool {
        switch seccion {
        case .categorias: return ve(.tesoreria)
        // Los fondos son dinero de Tesorería: solo administrador y tesorero
        // (diseño, F1 · F2 nota 1). La secretaria los ve en Reportes.
        case .fondos:     return ve(.tesoreria)
        // QuickBooks es Tesorería (decisión 2.c): la secretaria no lo ve, y el
        // servidor tampoco le da el mapeo ni las exportaciones.
        case .quickbooks: return ve(.tesoreria)
        case .zona:       return rol == .administrador
        // La casa fija de «Trae tus datos», en los tres aparatos: importar
        // crea fichas en masa, así que es de quien puede darlas de alta.
        case .datos:      return administraPadron
        case .banco:      return veBanco
        case .cuenta, .iglesia, .institucion, .tesorero, .acceso, .preferencias:
            return true
        }
    }

    /// **El banco (Plaid): la fila, la bandeja, Ajustes › Banco, la columna y
    /// «Banco y libros».** Solo iglesias en dólares: Plaid solo cubre Estados
    /// Unidos aquí (`docs/PLAID.md`), y la moneda es lo que dice dónde está la
    /// iglesia (`iglesias.pais` suele estar vacío).
    ///
    /// **La secretaria no lo ve** (Iván, 30-sep): el handoff se lo enseñaba
    /// en solo lectura (6a, M11), pero el banco no le sirve para el padrón, las
    /// actas ni las cartas. El tesorero lo ve y empareja; conectar, asignar y
    /// desconectar, solo el administrador.
    ///
    /// **Y solo con el interruptor encendido** (`bancoHabilitado`, 1-oct): la
    /// app puede ir a la tienda con el banco dentro y apagado hasta que Plaid
    /// apruebe producción.
    var veBanco: Bool {
        #if DEBUG
        // Los datos de ejemplo llevan el banco apagado: `-modoRevision.banco YES` lo enseña.
        if ModoRevision.sinLogin, UserDefaults.standard.bool(forKey: "modoRevision.banco") { return rol != .secretaria }
        #endif
        return rol != .secretaria
            && iglesia.bancoHabilitado
            && iglesia.moneda.trimmingCharacters(in: .whitespaces).uppercased() == "USD"
    }

    /// Reportes en solo lectura. Hoy la pantalla no edita nada de todos modos
    /// —lee y comparte un PDF—, así que esto no quita ningún botón: existe para
    /// que cualquier acción que se le añada mañana tenga dónde preguntar antes
    /// de aparecer.
    var reportesSoloLectura: Bool { rol == .secretaria }

    /// Dónde arranca la app. Un rol al que se le cierra Inicio no puede
    /// aterrizar en él.
    var seccionInicial: String { ve(.inicio) ? "inicio" : "membresia" }

    /// Los apuntes del Registro que le tocan. La bitácora no puede dejar leer
    /// por la puerta de atrás lo que la navegación cierra por delante.
    var areasDelRegistro: [ApunteArea] {
        switch rol {
        case .administrador: return [.tesoreria, .secretaria]
        case .tesorero:      return [.tesoreria]
        case .secretaria:    return [.secretaria]
        }
    }

    /// Los permisos vigentes, de la sesión y de la configuración compartidas.
    @MainActor
    static func vigentes(_ sesion: SesionSupabase?) -> Permisos {
        Permisos(rol: sesion?.perfil.rol ?? .administrador,
                 iglesia: ConfiguracionIglesiaViewModel.compartido.config)
    }
}


/// **Invitar a alguien a la iglesia.**
///
/// El trabajo lo hace la Edge Function `invitar-usuario`, que ya estaba
/// desplegada y la app de iPhone no llamaba: el botón "Enviar invitación"
/// estaba apagado y los tres campos de encima no iban a ninguna parte.
///
/// Las reglas viven allí y no aquí, a propósito: **la iglesia no viaja en la
/// petición** —se lee del perfil de quien invita—, solo un administrador puede
/// invitar, y un correo que ya pertenece a otra congregación se rechaza en vez
/// de mudarlo en silencio. Repetir esas comprobaciones en el cliente daría dos
/// versiones de la misma regla y solo una mandaría.
enum Invitaciones {

    /// Lo que puede contestar la función, traducido. Se traduce **por código**
    /// y no por el texto del mensaje: el servidor responde en español y la app
    /// puede estar en inglés, y comparar contra un mensaje traducido es el
    /// error que ya documenta `Catalogos` para las categorías.
    enum Resultado {
        case invitado
        case unido
        case rolActualizado

        var mensaje: String {
            switch self {
            case .invitado:
                return L.t("Invitación enviada. Le llegará un correo para poner su contraseña.",
                           "Invitation sent. They'll get an email to set their password.")
            case .unido:
                return L.t("Ya tenía cuenta en Tamio y se ha unido a esta iglesia.",
                           "They already had a Tamio account and joined this church.")
            case .rolActualizado:
                return L.t("Ya estaba en esta iglesia; se le cambió el rol.",
                           "They were already in this church; their role was updated.")
            }
        }
    }

    private struct Peticion: Encodable {
        let email: String
        let nombre: String
        let rol: String
    }

    private struct Respuesta: Decodable {
        let ok: Bool?
        let resultado: String?
        let error: String?
        let codigo: String?
    }

    struct Fallo: LocalizedError {
        let texto: String
        var errorDescription: String? { texto }
    }

    static func invitar(correo: String, nombre: String,
                        rol: SesionSupabase.Perfil.Rol) async throws -> Resultado {
        // Solo lectura: ver `SoloLectura`. Esto no pasa por la cola de salida.
        try SoloLectura.comprobar()
        let limpio = correo.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard limpio.contains("@"), limpio.contains(".") else {
            throw Fallo(texto: L.t("Ese correo no parece válido.", "That email doesn't look valid."))
        }
        let r: Respuesta = try await supabase.functions.invoke(
            "invitar-usuario",
            options: FunctionInvokeOptions(
                body: Peticion(email: limpio,
                               nombre: nombre.trimmingCharacters(in: .whitespacesAndNewlines),
                               rol: rol.rawValue)))

        if let codigo = r.codigo { throw Fallo(texto: explicacion(codigo)) }
        switch r.resultado {
        case "invitado":        return .invitado
        case "unido":           return .unido
        case "rol-actualizado": return .rolActualizado
        default:
            throw Fallo(texto: r.error ?? L.t("No se pudo enviar la invitación.",
                                              "The invitation couldn't be sent."))
        }
    }

    private static func explicacion(_ codigo: String) -> String {
        switch codigo {
        case "solo-admin":
            return L.t("Solo el administrador de la iglesia puede invitar.",
                       "Only the church administrator can invite people.")
        case "otra-iglesia":
            return L.t("Ese correo ya pertenece a otra iglesia. Quien lo tenga debe salir de ella primero.",
                       "That email already belongs to another church. They must leave it first.")
        case "eres-tu":
            return L.t("Ese es tu propio correo.", "That's your own email.")
        case "sin-iglesia":
            return L.t("Tu cuenta no tiene ninguna iglesia asignada.",
                       "Your account isn't assigned to a church.")
        case "correo":
            return L.t("Ese correo no parece válido.", "That email doesn't look valid.")
        case "sin-sesion":
            return L.t("Tu sesión ha caducado. Vuelve a entrar.",
                       "Your session expired. Please sign in again.")
        case "solo-lectura":
            // La app ya se frena antes (`SoloLectura.comprobar()`); esto es
            // para cuando el servidor sabe del vencimiento antes que ella.
            return SoloLectura.Rechazo().errorDescription ?? ""
        default:
            return L.t("No se pudo enviar la invitación.", "The invitation couldn't be sent.")
        }
    }
}

// MARK: - El equipo de la iglesia

/// **Quién más tiene acceso a esta iglesia.**
///
/// La pantalla de Acceso enseñaba solo tu propia cuenta, y no por descuido: la
/// única política de lectura de `perfiles` era `auth.uid() = id`. Un
/// administrador podía invitar pero no comprobar a quién había invitado. La
/// política `leer_perfiles_de_mi_iglesia`
/// (`supabase/migrations/20260908_ver_el_equipo_de_mi_iglesia.sql`) lo abre.
///
/// **Degrada bien si esa migración todavía no se aplicó**: la consulta es la
/// misma y el servidor devuelve solo tu fila. La pantalla enseña una lista de
/// uno en vez de fallar, y empieza a enseñar al resto el día que se aplique,
/// sin tocar la app.
///
/// `perfiles` no guarda correos —viven en `auth.users`, que el cliente no
/// toca—, así que aquí no hay más que nombre, rol y foto.
enum EquipoIglesia {

    struct Persona: Identifiable, Hashable {
        let id: String
        let nombre: String
        let rol: SesionSupabase.Perfil.Rol

        /// Para el círculo de iniciales, con la misma regla que el perfil
        /// propio: si no hay nombre, no se inventa nada.
        var iniciales: String {
            let partes = nombre.split(separator: " ").prefix(2)
            let letras = partes.compactMap { $0.first }.map(String.init).joined()
            return letras.isEmpty ? "?" : letras.uppercased()
        }
    }

    private struct Fila: Decodable {
        let id: String
        let nombre: String?
        let rol: String?
    }

    /// Devuelve el equipo ordenado: primero los administradores, y dentro de
    /// cada rol por nombre. Quien no tenga nombre puesto va al final, que es
    /// donde estorba menos.
    static func cargar() async throws -> [Persona] {
        let filas: [Fila] = try await supabase
            .from("perfiles")
            .select("id, nombre, rol")
            .eq("church_id", value: churchIdActivo)
            .execute()
            .value

        return filas
            .map { f in
                Persona(id: f.id,
                        nombre: (f.nombre ?? "").trimmingCharacters(in: .whitespaces),
                        rol: SesionSupabase.Perfil.Rol(rawValue: f.rol ?? "") ?? .tesorero)
            }
            .sorted { a, b in
                if a.rol != b.rol { return orden(a.rol) < orden(b.rol) }
                if a.nombre.isEmpty != b.nombre.isEmpty { return !a.nombre.isEmpty }
                return a.nombre.localizedCaseInsensitiveCompare(b.nombre) == .orderedAscending
            }
    }

    private static func orden(_ r: SesionSupabase.Perfil.Rol) -> Int {
        switch r {
        case .administrador: return 0
        case .tesorero:      return 1
        case .secretaria:    return 2
        }
    }
}


// MARK: - Solo lectura

/// **El candado de escritura de la suscripción** (26-sep-2026).
///
/// Cuando la suscripción de la iglesia venció y se acabaron los días de gracia
/// (`ConfiguracionIglesia.vigencia`), la app se queda en solo lectura: se ve y
/// se exporta todo, no se anota ni se cambia nada.
///
/// **La barrera está en la cola de salida** (`OperacionPendiente`, su
/// `willInsert`): todo lo que la app va a subir pasa por ahí, en la misma
/// transacción que la fila local, así que negarla deshace la escritura entera.
/// La bajada del servidor no encola nada y sigue libre. Lo que no encola
/// —restaurar un respaldo, borrar todos los registros, permisos, logo,
/// invitar— llama a `comprobar()` antes de empezar.
///
/// El estado vive en un candado y no en el `@Observable` porque lo lee la cola
/// de GRDB, fuera del hilo principal. Lo fija `ConfiguracionIglesiaViewModel`
/// cada vez que cambia la configuración.
///
/// **No es la barrera del servidor**: las reglas de Supabase no miran la
/// suscripción. Esto frena a la app, no a quien la modifique.
enum SoloLectura {
    private static let estado = OSAllocatedUnfairLock(initialState: (activo: false, nueva: false))

    static var activo: Bool { estado.withLock { $0.activo } }

    /// **Los datos de la iglesia sí se guardan mientras nunca se haya
    /// suscrito** (23-dic). Sin esto, «Configura tu iglesia» —que sale antes de
    /// la suscripción— no podría guardar el nombre, la ciudad ni la moneda. El
    /// servidor hace la misma excepción (migración `20261223`).
    static var dejaGuardarLaIglesia: Bool { estado.withLock { !$0.activo || $0.nueva } }

    static func fijar(_ config: ConfiguracionIglesia) {
        let bloquear = !ModoRevision.sinLogin && config.vigencia() == .soloLectura
        let nueva = config.nuncaSuscrita
        estado.withLock { $0 = (bloquear, nueva) }
    }

    struct Rechazo: LocalizedError {
        var errorDescription: String? {
            L.t("Tamio está en solo lectura: el plan de esta iglesia no está activo.",
                "Tamio is read-only: this church’s plan isn’t active.")
        }
    }

    /// Lanza `Rechazo`, y avisa, si está en solo lectura.
    static func comprobar() throws {
        guard activo else { return }
        avisar()
        throw Rechazo()
    }

    /// Enseña el aviso aunque quien llamó se trague el error con `try?`, que
    /// es lo que hacen casi todos los guardados de la app.
    static func avisar() {
        Task { @MainActor in AvisoSoloLectura.compartido.rechazado() }
    }
}

/// El aviso de «no se guardó», uno para toda la app. Lo pintan la raíz del
/// iPhone y del iPad y la ventana del Mac.
@MainActor
@Observable
final class AvisoSoloLectura {
    static let compartido = AvisoSoloLectura()
    var mostrando = false
    /// Un intento de guardar puede tocar la cola varias veces seguidas —el
    /// apunte del registro, la ficha—; un solo aviso por intento.
    private var ultimo = Date.distantPast

    private init() {}

    /// **Si `mostrando` ya está en `true`, el aviso NO está en pantalla**: con
    /// una alerta encima no se puede pulsar nada que guarde. Es que SwiftUI no
    /// lo pudo presentar —había otra alerta, o una hoja cerrándose— y dejó el
    /// valor en `true`. Antes eso lo callaba para toda la sesión: visto en el
    /// iPhone el 27-sep, tras el «No se pudo guardar» de Inicio un alta de la
    /// Agenda no se guardó y nada lo dijo. Se baja y se vuelve a subir en la
    /// vuelta siguiente, que es lo que SwiftUI ve como un aviso nuevo.
    func rechazado() {
        let ahora = Date()
        guard ahora.timeIntervalSince(ultimo) > 3 else { return }
        ultimo = ahora
        guard mostrando else { mostrando = true; return }
        mostrando = false
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(150))
            mostrando = true
        }
    }
}
