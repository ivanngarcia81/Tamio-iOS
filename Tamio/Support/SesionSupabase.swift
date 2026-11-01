import Foundation
import Observation
import Supabase
import SwiftUI
import CoreImage.CIFilterBuiltins

/// Sesión de Supabase de la app. Las políticas RLS de `transactions` y
/// `members` exigen `auth.uid()` resuelto contra la tabla `perfiles`, así que
/// sin sesión iniciada el backend no devuelve ninguna fila ni acepta escrituras.
/// De ahí que la sesión sea un requisito para que los repositorios reales
/// funcionen, no un extra.
@Observable
final class SesionSupabase {

    enum Estado: Equatable {
        /// Comprobando si hay sesión guardada del arranque anterior.
        case comprobando
        case sinSesion
        /// La contraseña ya pasó, pero la cuenta tiene **verificación en dos
        /// pasos** y falta el código de la app de autenticación. Hasta que
        /// llegue no se lee el perfil ni se baja nada: la sesión es `aal1`, y
        /// el servidor no deja abrir la ventana del banco con ella.
        case pideCodigo
        case autenticada(churchId: String)
    }

    /// El factor con el que se pide el código en `.pideCodigo`.
    @ObservationIgnored private var factorPendiente: String?

    private(set) var estado: Estado = .comprobando
    /// Último fallo de autenticación, para mostrarlo en la pantalla de acceso.
    private(set) var error: String?
    private(set) var ocupada = false
    /// La sesión se restauró desde la caché porque no se pudo consultar el
    /// perfil. Se sigue dentro, pero los repositorios que hablan con la red
    /// fallarán hasta que vuelva la conexión.
    private(set) var modoSinConexion = false
    /// Correo y código de recuperación ya canjeados, para no volver a
    /// mandarlos si falla lo de después (ver `cambiarContrasena`).
    @ObservationIgnored private var codigoCanjeado: String?

    /// El rol y el nombre de quien ha entrado.
    ///
    /// El rol no es decorativo: los permisos de la iglesia se aplican SOBRE él
    /// —el disparador `frenar_borrado_tesorero` de Supabase solo frena al
    /// `tesorero`, y solo el `administrador` puede cambiar los permisos—, así
    /// que sin saberlo la app no podía respetarlos aunque quisiera. Hasta hoy
    /// no se leía: se pedía únicamente `church_id`.
    private(set) var perfil = Perfil()

    struct Perfil: Equatable {
        /// **El `auth.uid()` de esta persona.** Se añadió para poder marcar
        /// cuál de las filas del equipo eres tú en Acceso y áreas: la lista
        /// viene del servidor y no trae esa marca. No se guarda en la caché
        /// —la caché se busca POR uid, así que ya lo tienes en la mano al
        /// leerla— y en modo revisión se queda vacío, que allí no hay equipo.
        var id = ""
        var nombre = ""
        /// El correo no está en `perfiles`: sale del usuario de Auth, que es
        /// quien lo tiene. Iba escrito a mano en tres pantallas.
        var correo = ""
        var rol: Rol = .administrador

        /// Cómo se firma lo que esta persona captura: el autor de un
        /// movimiento, de un apunte del registro. Si el perfil no trae nombre
        /// se usa el correo antes que dejarlo en blanco; una auditoría sin
        /// autor no sirve para nada.
        var firma: String {
            let n = nombre.trimmingCharacters(in: .whitespaces)
            return n.isEmpty ? correo : n
        }

        /// Los tres valores de `perfiles.rol`. Se cae a `administrador` cuando
        /// no se reconoce el texto: es el rol sin restricciones, y quitarle
        /// permisos a alguien por no entender su rol lo dejaría fuera de su
        /// propia app. Los controles de verdad están en el servidor.
        enum Rol: String {
            case tesorero, secretaria, administrador
        }

        /// Iniciales para el cuadrito del perfil. Iba escrito "IG" a mano en
        /// cuatro sitios, junto a un nombre y un correo también escritos a mano.
        var iniciales: String {
            let palabras = nombre.split(separator: " ").filter { $0.count > 1 }
            let letras = palabras.prefix(2).compactMap { $0.first }
            return letras.isEmpty ? "—" : String(letras).uppercased()
        }
    }

    /// La iglesia del perfil autenticado. `perfiles.church_id` es la fuente de
    /// verdad; la constante de `Supabase.swift` solo sirve de arranque.
    private struct PerfilDTO: Decodable {
        let churchId: String?
        let nombre: String?
        let rol: String?
        enum CodingKeys: String, CodingKey { case churchId = "church_id", nombre, rol }
    }

    /// Restaura la sesión persistida, si la hay. La SDK la guarda en el
    /// llavero, así que sobrevive a cerrar la app.
    @MainActor
    func restaurar() async {
        // Modo revisión: se entra sin credenciales. Sin sesión real, RLS
        // devolvería cero filas, así que los repositorios sirven datos de
        // ejemplo (ver `repositorioMovimientos`).
        if ModoRevision.sinLogin {
            // Un perfil de ejemplo, como el resto de los datos del modo: sin
            // él la cabecera de Ajustes saldría sin nombre y no se podría
            // recorrer la pantalla.
            // `-modoRevision.rol tesorero` (o `secretaria`) entra con ese rol,
            // para ver lo que cada uno ve sin tener otra cuenta.
            let rol = UserDefaults.standard.string(forKey: "modoRevision.rol")
                .flatMap(Perfil.Rol.init(rawValue:)) ?? .administrador
            perfil = Perfil(nombre: "Iván García", correo: "ig07644@gmail.com",
                            rol: rol)
            estado = .autenticada(churchId: churchIdActivo)
            return
        }
        do {
            // **Con plazo, y no es paranoia: se midió colgado.**
            //
            // `auth.session` lee el llavero, y esa lectura se puede quedar
            // ESPERANDO en vez de fallar —en el Mac, con `SecItemCopyMatching`
            // bloqueado tras un diálogo de permiso que la app no ve—. Cuando
            // se bloquea no hay `catch` que valga: el `estado` se queda en
            // `.comprobando` y `TamioMacApp` enseña un `ProgressView()` para
            // siempre, sin aviso, sin botón y sin pantalla de acceso. Le pasa
            // igual a quien tenga el llavero bloqueado o venga de restaurar
            // una copia de seguridad.
            //
            // Con el plazo, lo peor que ocurre es que se pida entrar otra vez,
            // que es una molestia con salida.
            let sesion = try await Self.conPlazo(segundos: 12) {
                try await supabase.auth.session
            }
            // Una sesión guardada a medias —se cerró la app en la pantalla del
            // código— no vale: vuelve a pedirlo.
            if let factor = Self.factorPorVerificar(sesion) {
                factorPendiente = factor
                estado = .pideCodigo
                return
            }
            await adoptar(uid: sesion.user.id.uuidString,
                          correo: sesion.user.email ?? "", permitirCache: true)
        } catch is PlazoAgotado {
            // No es "no has entrado" ni es la red: es que no se pudo leer la
            // sesión guardada. Decirlo con esas palabras, porque la salida
            // —volver a entrar— no se le ocurre a nadie mirando un reloj.
            self.error = L.t("No se pudo leer la sesión guardada. Entra otra vez.",
                             "Couldn't read the saved session. Please sign in again.")
            estado = .sinSesion
        } catch {
            // Sin sesión guardada, o el refresco del token no llegó al
            // servidor. En ninguno de los dos casos hay nada que restaurar,
            // pero el mensaje distingue el fallo de red del "no has entrado".
            if Self.esFalloDeRed(error) {
                self.error = Self.mensajeSinConexion
            }
            estado = .sinSesion
        }
    }

    /// Se agotó el plazo de `conPlazo`. Tipo propio y no un `CancellationError`
    /// para poder distinguirlo del cierre normal de una tarea.
    struct PlazoAgotado: Error {}

    /// **Corre `cuerpo` con un tope de tiempo, ABANDONÁNDOLO si se pasa.**
    ///
    /// La primera versión de esto era un `withThrowingTaskGroup` que corría el
    /// cuerpo contra un `Task.sleep` y se quedaba con el que llegara antes. No
    /// sirve, y el fallo es fino: **un grupo espera a TODOS sus hijos antes de
    /// propagar el error**. Los cancela, sí, pero una llamada que no atiende la
    /// cancelación —`SecItemCopyMatching` bloqueado dentro del llavero es
    /// exactamente eso— no se entera, y el grupo se queda esperándola. O sea
    /// que el plazo se cumplía y la función se colgaba igual. Medido: la prueba
    /// se quedó parada sin imprimir nada hasta que se la mató.
    ///
    /// Con una continuación y una caja que solo deja entregar una vez, el que
    /// llega segundo no hace nada y **a la tarea perdida no la espera nadie**.
    /// Seguirá ahí hasta que el sistema la suelte, y da igual: lo que importa
    /// es que quien está delante reciba una pantalla con la que pueda hacer
    /// algo.
    private static func conPlazo<T: Sendable>(
        segundos: Double,
        _ cuerpo: @escaping @Sendable () async throws -> T
    ) async throws -> T {
        let caja = Entrega<T>()
        return try await withCheckedThrowingContinuation { cont in
            Task.detached {
                do { await caja.entregar(cont, .success(try await cuerpo())) }
                catch { await caja.entregar(cont, .failure(error)) }
            }
            Task.detached {
                try? await Task.sleep(nanoseconds: UInt64(segundos * 1_000_000_000))
                await caja.entregar(cont, .failure(PlazoAgotado()))
            }
        }
    }

    /// Reanudar una continuación dos veces es un fallo fatal, y aquí hay dos
    /// tareas compitiendo por reanudarla. El actor serializa y la bandera deja
    /// pasar solo a la primera.
    private actor Entrega<T: Sendable> {
        private var entregado = false
        func entregar(_ cont: CheckedContinuation<T, Error>, _ r: Result<T, Error>) {
            guard !entregado else { return }
            entregado = true
            cont.resume(with: r)
        }
    }

    /// Quita el aviso del último intento en cuanto se corrige un campo: si se
    /// queda, parece que lo recién escrito también está mal.
    @MainActor
    func limpiarError() { if error != nil { error = nil } }

    @MainActor
    func iniciarSesion(correo: String, contrasena: String) async {
        guard !ocupada else { return }
        ocupada = true
        error = nil
        do {
            let sesion = try await supabase.auth.signIn(email: correo, password: contrasena)
            if let factor = Self.factorPorVerificar(sesion) {
                factorPendiente = factor
                estado = .pideCodigo
                ocupada = false
                return
            }
            // En un inicio de sesión manual no se acepta la caché: el usuario
            // puede ser otro y hay que confirmar su iglesia contra el servidor.
            await adoptar(uid: sesion.user.id.uuidString,
                          correo: sesion.user.email ?? "", permitirCache: false)
        } catch {
            self.error = mensaje(error)
            estado = .sinSesion
        }
        ocupada = false
    }

    // MARK: - Verificación en dos pasos

    /// **El factor que falta por verificar en esta sesión**, o `nil` si no
    /// hace falta ninguno. Se decide con la sesión que ya está en la mano —sus
    /// factores y el `aal` de su token—, sin ir a la red: en `restaurar` puede
    /// no haberla, y entonces da igual, porque sin red no se baja nada.
    ///
    /// Es lo mismo que `mfa.getAuthenticatorAssuranceLevel()` de la librería
    /// (`nextLevel == aal2` y `currentLevel != aal2`), pero sin volver a leer
    /// el llavero, que en el Mac se ha visto colgarse (ver `conPlazo`).
    static func factorPorVerificar(_ sesion: Session) -> String? {
        guard let factor = sesion.user.factors?.first(where: {
            $0.status == .verified && $0.factorType == "totp"
        }) else { return nil }
        return nivel(sesion.accessToken) == "aal2" ? nil : factor.id
    }

    /// El `aal` del token (`aal1`, `aal2`). El token es un JWT: tres trozos en
    /// base64url y el del medio es el contenido.
    static func nivel(_ token: String) -> String? {
        let partes = token.split(separator: ".")
        guard partes.count == 3 else { return nil }
        var b64 = String(partes[1]).replacingOccurrences(of: "-", with: "+")
                                   .replacingOccurrences(of: "_", with: "/")
        while b64.count % 4 != 0 { b64 += "=" }
        guard let datos = Data(base64Encoded: b64),
              let json = try? JSONSerialization.jsonObject(with: datos) as? [String: Any]
        else { return nil }
        return json["aal"] as? String
    }

    /// Canjea el código de la pantalla `.pideCodigo` y entra. Devuelve el
    /// mensaje de error, o `nil` si entró.
    @MainActor
    func verificarSegundoFactor(codigo: String) async -> String? {
        guard !ocupada, let factor = factorPendiente else { return nil }
        ocupada = true
        defer { ocupada = false }
        do {
            try await supabase.auth.mfa.challengeAndVerify(
                params: MFAChallengeAndVerifyParams(factorId: factor, code: codigo))
            let sesion = try await supabase.auth.session
            factorPendiente = nil
            await adoptar(uid: sesion.user.id.uuidString,
                          correo: sesion.user.email ?? "", permitirCache: true)
            return nil
        } catch {
            return Self.mensajeCodigo(error)
        }
    }

    /// «Usar otra cuenta» desde la pantalla del código: la contraseña ya
    /// abrió una sesión `aal1`, y se cierra en este aparato.
    @MainActor
    func cancelarSegundoFactor() async {
        try? await supabase.auth.signOut(scope: .local)
        factorPendiente = nil
        estado = .sinSesion
    }

    /// Lo que hace falta para dar de alta la app de autenticación: el enlace
    /// `otpauth://` (el que lleva el código QR) y el secreto, por si se teclea.
    struct AltaSegundoFactor: Equatable {
        let factorId: String
        let enlace: String
        let secreto: String
    }

    /// Si esta cuenta ya tiene la verificación en dos pasos. Se pregunta al
    /// servidor (`auth.user()`) y no a la sesión: después de quitarla, la
    /// sesión la sigue listando hasta que se renueva el token.
    static func tieneSegundoFactor() async throws -> Bool {
        let usuario = try await supabase.auth.user()
        return usuario.factors?.contains { $0.status == .verified && $0.factorType == "totp" } ?? false
    }

    /// **Paso 1 del alta.** Antes borra cualquier alta que se quedara a medias
    /// —se cerró la hoja sin poner el código—: un factor sin verificar con el
    /// mismo nombre hace fallar el alta nueva, y la persona no sabría por qué.
    static func empezarAltaSegundoFactor() async throws -> AltaSegundoFactor {
        let usuario = try await supabase.auth.user()
        for f in usuario.factors ?? [] where f.status == .unverified {
            _ = try? await supabase.auth.mfa.unenroll(params: MFAUnenrollParams(factorId: f.id))
        }
        let r = try await supabase.auth.mfa.enroll(
            params: MFATotpEnrollParams(issuer: "Tamio", friendlyName: "Tamio"))
        guard let totp = r.totp else {
            throw NSError(domain: "Tamio.SegundoFactor", code: 1, userInfo: [
                NSLocalizedDescriptionKey: L.t("El servidor no devolvió el código para la app.",
                                               "The server didn't return the code for the app.")])
        }
        return AltaSegundoFactor(factorId: r.id, enlace: totp.uri, secreto: totp.secret)
    }

    /// **Paso 2 del alta**: el primer código de la app confirma que quedó bien
    /// puesta. Hasta entonces el factor no cuenta y no se pide al entrar.
    /// Devuelve el mensaje de error, o `nil`.
    static func confirmarAltaSegundoFactor(_ alta: AltaSegundoFactor, codigo: String) async -> String? {
        do {
            try await supabase.auth.mfa.challengeAndVerify(
                params: MFAChallengeAndVerifyParams(factorId: alta.factorId, code: codigo))
            return nil
        } catch {
            return mensajeCodigo(error)
        }
    }

    /// Quita la verificación en dos pasos de esta cuenta. El servidor solo lo
    /// deja con una sesión `aal2`, que es la que se tiene al haber entrado con
    /// el código. Devuelve el mensaje de error, o `nil`.
    static func quitarSegundoFactor() async -> String? {
        do {
            let usuario = try await supabase.auth.user()
            for f in usuario.factors ?? [] where f.factorType == "totp" {
                _ = try await supabase.auth.mfa.unenroll(params: MFAUnenrollParams(factorId: f.id))
            }
            return nil
        } catch {
            if esFalloDeRed(error) { return mensajeSinConexion }
            return L.t("No se pudo quitar. Sal y vuelve a entrar con el código, y prueba otra vez.",
                       "Couldn't turn it off. Sign out, sign back in with the code, and try again.")
        }
    }

    private static func mensajeCodigo(_ error: Error) -> String {
        if esFalloDeRed(error) { return mensajeSinConexion }
        return L.t("Código incorrecto o vencido. Escribe el que se ve ahora en la app.",
                   "Wrong or expired code. Enter the one the app shows now.")
    }

    // MARK: - Recuperar la contraseña

    /// **Paso 1: que Supabase mande un código al correo** (8 cifras hoy: lo fija
    /// Auth → Email OTP Length, no la app).
    ///
    /// Es el mismo `resetPasswordForEmail` del web (`Login.tsx`), y **sin URL
    /// de redirección a propósito**: aquí no se abre ningún enlace, se teclea
    /// el código en el paso 2. Un enlace de recuperación abriría el navegador
    /// y dejaría la sesión iniciada FUERA de la app, que es justo lo contrario
    /// de lo que quiere alguien que está mirando la pantalla de acceso.
    ///
    /// Devuelve el mensaje de error, o `nil` si salió.
    @MainActor
    func enviarCodigoDeRecuperacion(correo: String) async -> String? {
        do {
            try await supabase.auth.resetPasswordForEmail(correo)
            return nil
        } catch {
            if Self.esFalloDeRed(error) { return Self.mensajeSinConexion }
            return L.t("No se pudo enviar el correo. Intenta de nuevo.",
                       "Couldn't send the email. Please try again.")
        }
    }

    /// **Paso 2: canjear el código y poner la contraseña nueva.**
    ///
    /// `verifyOTP` con `.recovery` **deja la sesión iniciada**, así que al
    /// terminar se entra directo y no se le pide la contraseña recién puesta a
    /// quien acaba de escribirla. Es el mismo camino que el web.
    ///
    /// Los dos errores se distinguen —código malo y contraseña rechazada—
    /// porque el remedio no es el mismo: uno se arregla pidiendo otro código y
    /// el otro escribiendo otra contraseña.
    ///
    /// **El código se canjea una sola vez** (24-sep, con la cuenta del
    /// revisor). Si `verifyOTP` pasa y Supabase rechaza la contraseña, el
    /// código ya está gastado: reintentar con él daba «Código inválido o
    /// vencido» y la persona creía que el fallo era el código. Ahora se
    /// recuerda que ya se canjeó y el reintento va directo a la contraseña
    /// —la sesión que abrió el código sigue viva—.
    @MainActor
    func cambiarContrasena(correo: String, codigo: String, nueva: String) async -> String? {
        guard !ocupada else { return nil }
        ocupada = true
        defer { ocupada = false }
        let canje = correo.lowercased() + "|" + codigo
        if codigoCanjeado != canje {
            do {
                _ = try await supabase.auth.verifyOTP(email: correo, token: codigo, type: .recovery)
                codigoCanjeado = canje
            } catch {
                if Self.esFalloDeRed(error) { return Self.mensajeSinConexion }
                return L.t("Código inválido o vencido.", "Invalid or expired code.")
            }
        }
        do {
            let usuario = try await supabase.auth.update(user: UserAttributes(password: nueva))
            codigoCanjeado = nil
            await adoptar(uid: usuario.id.uuidString,
                          correo: usuario.email ?? correo, permitirCache: false)
            return nil
        } catch {
            if Self.esFalloDeRed(error) { return Self.mensajeSinConexion }
            // La misma que ya tenía: el código abrió la sesión, así que se
            // entra en vez de pedirle que escriba otra.
            if let e = error as? AuthError, e.errorCode == .samePassword,
               let usuario = try? await supabase.auth.user() {
                codigoCanjeado = nil
                await adoptar(uid: usuario.id.uuidString,
                              correo: usuario.email ?? correo, permitirCache: false)
                return nil
            }
            // La política del proyecto la rechazó. Con `ReglasContrasena` la
            // pantalla ya no deja mandarla, pero si Supabase endurece la regla
            // el motivo tiene que llegar a la persona.
            if let e = error as? AuthError,
               e.errorCode == .weakPassword || e.message.localizedCaseInsensitiveContains("password should") {
                return ReglasContrasena.textoRechazo
            }
            return L.t("No se pudo cambiar la contraseña.", "Couldn't change the password.")
        }
    }

    /// **Borra la cuenta en el servidor.** Requisito 5.1.1(v) de Apple.
    ///
    /// La hace la Edge Function `borrar-cuenta`, que YA existe y es la misma
    /// que invoca el app web: no se duplica la regla en dos sitios, que es
    /// justo donde se separan. Ella identifica al usuario por su JWT, borra su
    /// perfil, borra la iglesia si se queda sin ningún perfil —el
    /// `ON DELETE CASCADE` arrastra miembros, movimientos, cartas y el resto—
    /// y elimina por último la cuenta de acceso.
    ///
    /// **Nunca desde el cliente.** Borrar una cuenta de Auth pide la clave de
    /// servicio, y esa no puede vivir en una app que se descarga: la función
    /// la tiene en el servidor y por eso el trabajo se hace allí.
    ///
    /// Lanza si el servidor no lo confirmó, para que quien llama NO limpie el
    /// aparato: dejar a alguien sin sus datos locales y con la cuenta viva es
    /// el peor de los dos fallos posibles.
    static func borrarCuentaEnElServidor() async throws {
        struct Respuesta: Decodable {
            let ok: Bool?
            let error: String?
        }
        let r: Respuesta = try await supabase.functions
            .invoke("borrar-cuenta", options: FunctionInvokeOptions(body: [String: String]()))
        if let mensaje = r.error, !mensaje.isEmpty {
            throw NSError(domain: "Tamio.BorrarCuenta", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: mensaje])
        }
        guard r.ok == true else {
            throw NSError(domain: "Tamio.BorrarCuenta", code: 2,
                          userInfo: [NSLocalizedDescriptionKey:
                            L.t("El servidor no confirmó el borrado. No se ha tocado nada en este aparato.",
                                "The server didn't confirm the deletion. Nothing on this device was touched.")])
        }
    }

    /// **Lo que se dice al cerrar sesión.** Decía «no borra nada del aparato:
    /// al volver a entrar, todo sigue donde estaba», y no era verdad del todo:
    /// `cerrarSesion` vacía la base local ENTERA, cola de salida incluida. Lo
    /// que ya subió vuelve al entrar; lo que no, se pierde sin aviso. Visto el
    /// 28-sep en el Mac con un cambio atascado en la cola: desapareció. Ahora
    /// la nota lo dice, y el diálogo cuenta lo que falta por subir.
    enum Aviso {
        static var nota: String {
            #if os(macOS)
            L.t("Cerrar sesión quita de este Mac la copia de la iglesia. Lo que ya subió vuelve al entrar otra vez; lo que no haya subido se pierde.",
                "Signing out removes the church’s copy from this Mac. What’s already synced comes back when you sign in again; anything not yet uploaded is lost.")
            #else
            L.t("Cerrar sesión quita del aparato la copia de la iglesia. Lo que ya subió vuelve al entrar otra vez; lo que no haya subido se pierde.",
                "Signing out removes the church’s copy from this device. What’s already synced comes back when you sign in again; anything not yet uploaded is lost.")
            #endif
        }

        /// El mensaje del diálogo, con `MotorSincronizacion.pendientes` recién
        /// contado. Ver `pedirCierre` en las tres pantallas de Ajustes.
        static func mensaje(pendientes: Int) -> String {
            switch pendientes {
            case 0:
                return L.t("Todo lo de aquí ya subió: al volver a entrar, estará donde lo dejaste.",
                           "Everything here is synced: when you sign back in, it’ll all be there.")
            case 1:
                return L.t("1 cambio todavía no ha subido. Si cierras sesión ahora, se pierde. Espera a tener conexión y a que suba.",
                           "1 change hasn’t been uploaded yet. If you sign out now, it’ll be lost. Wait until you’re online and it has synced.")
            default:
                return L.t("\(pendientes) cambios todavía no han subido. Si cierras sesión ahora, se pierden. Espera a tener conexión y a que suban.",
                           "\(pendientes) changes haven’t been uploaded yet. If you sign out now, they’ll be lost. Wait until you’re online and they’ve synced.")
            }
        }
    }

    /// **Solo este aparato** (`.local`). El alcance por defecto de la librería
    /// es `.global`, y visto el 28-sep: cerrar sesión en el Mac borró en el
    /// servidor TODAS las sesiones de la cuenta, así que el iPhone y el iPad
    /// se quedaban fuera en cuanto caducara su token, sin haber tocado nada.
    @MainActor
    func cerrarSesion() async {
        try? await supabase.auth.signOut(scope: .local)
        // Los datos de una iglesia no pueden quedarse en el aparato para el
        // siguiente que entre.
        try? BaseLocal.compartida.limpiar()
        Self.olvidarCache()
        // La ficha de la iglesia en memoria, también: si no, quien entre
        // después con otra cuenta la heredaría y la subiría a su iglesia.
        ConfiguracionIglesiaViewModel.compartido.olvidar()
        perfil = Perfil()
        modoSinConexion = false
        estado = .sinSesion
    }

    /// Lee el perfil para saber a qué iglesia pertenece el usuario y deja el
    /// `churchIdActivo` listo para los repositorios.
    ///
    /// La distinción que importa: que el servidor conteste "este usuario no
    /// tiene perfil" es motivo para cerrar la sesión, pero que no se pueda
    /// preguntar no lo es. Antes ambos casos caían en la misma rama, así que
    /// un fallo de red pasajero echaba al usuario de la app diciéndole que no
    /// tenía perfil asignado.
    @MainActor
    private func adoptar(uid: String, correo: String, permitirCache: Bool) async {
        let leido: (churchId: String, perfil: Perfil)?
        do {
            leido = try await leerPerfil(uid: uid)
        } catch {
            // No se pudo preguntar. La sesión sigue siendo válida.
            if permitirCache, var guardado = Self.cache(uid: uid) {
                // El correo lo tenemos aunque no se pueda preguntar al
                // servidor: viene con la sesión.
                guardado.perfil.correo = correo
                guardado.perfil.id = uid
                // La base, antes que nada: ver `BaseLocal.vaciarSiEsDeOtra`.
                try? BaseLocal.compartida.vaciarSiEsDeOtra(guardado.churchId)
                if guardado.churchId != churchIdActivo { ConfiguracionIglesiaViewModel.compartido.olvidar() }
                churchIdActivo = guardado.churchId
                FirmasLocales.compartidas.alCambiarDeIglesia()
                perfil = guardado.perfil
                autorActual = guardado.perfil.firma
                modoSinConexion = true
                self.error = nil
                estado = .autenticada(churchId: guardado.churchId)
            } else {
                self.error = Self.mensajeSinConexion
                estado = .sinSesion
            }
            return
        }

        guard let leido else {
            // El servidor respondió y de verdad no hay perfil: RLS le negaría
            // todo, así que es más honesto tratarlo como sesión fallida que
            // dejar pantallas vacías.
            error = L.t("Tu usuario no tiene perfil asignado a ninguna iglesia.",
                        "Your user has no profile assigned to a church.")
            try? await supabase.auth.signOut(scope: .local)   // ver `cerrarSesion`
            Self.olvidarCache()
            estado = .sinSesion
            return
        }
        // **La base local, antes que nada**: si trae datos de otra iglesia
        // —se llegó aquí sin cerrar sesión, con otra cuenta—, se vacía antes
        // de que la sincronización baje la nueva encima. Ver
        // `BaseLocal.vaciarSiEsDeOtra`.
        try? BaseLocal.compartida.vaciarSiEsDeOtra(leido.churchId)
        // Otra iglesia que la de la ficha en memoria: se olvida antes de nada.
        if leido.churchId != churchIdActivo { ConfiguracionIglesiaViewModel.compartido.olvidar() }
        churchIdActivo = leido.churchId
        FirmasLocales.compartidas.alCambiarDeIglesia()
        perfil = leido.perfil
        perfil.correo = correo
        perfil.id = uid
        #if DEBUG
        // `-rolForzado tesorero|secretaria`: para ver lo que enseña cada rol
        // con una sesión de verdad, como `-vigenciaForzada`. Solo cambia lo
        // que se enseña: el servidor sigue viendo el rol real, y la caché
        // guarda el leído.
        if let rol = UserDefaults.standard.string(forKey: "rolForzado").flatMap(Perfil.Rol.init(rawValue:)) {
            perfil.rol = rol
        }
        #endif
        // El autor de lo que se anote en el registro, ya con el correo puesto
        // por si el perfil no trae nombre: `firma` cae al correo antes que
        // dejar un apunte sin autor.
        autorActual = perfil.firma
        Self.guardarCache(uid: uid, churchId: leido.churchId, perfil: leido.perfil)
        modoSinConexion = false
        error = nil
        estado = .autenticada(churchId: leido.churchId)
    }

    /// `nil` significa "el servidor contestó y este usuario no tiene perfil".
    /// Se usa `limit(1)` en vez de `single()` a propósito: `single()` convierte
    /// las cero filas en un error, que es justo lo que hay que poder separar
    /// de un fallo de conexión.
    private func leerPerfil(uid: String) async throws -> (churchId: String, perfil: Perfil)? {
        let filas: [PerfilDTO] = try await supabase
            .from("perfiles")
            .select("church_id, nombre, rol")
            .eq("id", value: uid)
            .limit(1)
            .execute()
            .value
        guard let fila = filas.first, let id = fila.churchId, !id.isEmpty else { return nil }
        return (id, Perfil(nombre: fila.nombre ?? "",
                           rol: Perfil.Rol(rawValue: fila.rol ?? "") ?? .administrador))
    }

    // MARK: - Caché del perfil

    // El `church_id` se guarda junto al uid del dueño para no reutilizar la
    // iglesia de un usuario con la sesión de otro.
    private static let claveUid = "sesion.perfil.uid"
    private static let claveChurch = "sesion.perfil.churchId"
    private static let claveNombre = "sesion.perfil.nombre"
    private static let claveRol = "sesion.perfil.rol"

    private static func guardarCache(uid: String, churchId: String, perfil: Perfil) {
        let d = UserDefaults.standard
        d.set(uid, forKey: claveUid)
        d.set(churchId, forKey: claveChurch)
        d.set(perfil.nombre, forKey: claveNombre)
        d.set(perfil.rol.rawValue, forKey: claveRol)
    }

    private static func cache(uid: String) -> (churchId: String, perfil: Perfil)? {
        let d = UserDefaults.standard
        guard d.string(forKey: claveUid) == uid,
              let id = d.string(forKey: claveChurch), !id.isEmpty else { return nil }
        return (id, Perfil(nombre: d.string(forKey: claveNombre) ?? "",
                           rol: Rol(d.string(forKey: claveRol)) ))
    }

    private static func Rol(_ texto: String?) -> Perfil.Rol {
        Perfil.Rol(rawValue: texto ?? "") ?? .administrador
    }

    private static func olvidarCache() {
        let d = UserDefaults.standard
        for clave in [claveUid, claveChurch, claveNombre, claveRol] {
            d.removeObject(forKey: clave)
        }
    }

    // MARK: - Mensajes

    private static var mensajeSinConexion: String {
        L.t("No se pudo conectar con el servidor. Revisa tu conexión e inténtalo de nuevo.",
            "Couldn't reach the server. Check your connection and try again.")
    }

    private static func esFalloDeRed(_ e: Error) -> Bool {
        if e is URLError { return true }
        let ns = e as NSError
        return ns.domain == NSURLErrorDomain
    }

    private func mensaje(_ e: Error) -> String {
        if Self.esFalloDeRed(e) { return Self.mensajeSinConexion }
        let texto = e.localizedDescription
        if texto.localizedCaseInsensitiveContains("invalid login") {
            // Dice qué hacer, no solo qué pasó (25-sep): el caso de siempre es
            // una letra mal tecleada, y quien lo lee no sabe si el fallo es suyo
            // o de la cuenta.
            return L.t("El correo o la contraseña no son correctos. Revisa que estén bien escritos, o usa «¿Olvidaste tu contraseña?».",
                       "The email or password is incorrect. Check that they're typed correctly, or use \u{201C}Forgot your password?\u{201D}.")
        }
        return texto
    }
}

// MARK: - Las reglas de la contraseña

/// **Lo que Supabase exige a una contraseña nueva, escrito una sola vez.**
///
/// El proyecto pide al menos 8 caracteres con una minúscula, una mayúscula,
/// un número y un símbolo (Auth → Password requirements). Hasta el 25-sep la
/// app solo decía «al menos 6 caracteres»: la persona escribía `Iglesia2026`,
/// Supabase la rechazaba y la pantalla no explicaba por qué, así que creía
/// haberla cambiado y luego no podía entrar. Es la misma regla que ya pide
/// `tamio.church/invitacion.html`, con los mismos símbolos.
///
/// Vive en `Support` porque la usan el iPhone, el iPad y el Mac.
enum ReglasContrasena {
    static let minimo = 8
    static let simbolos = "!@#$%^&*()_+-=[]{};'\\:\"|<>?,./`~"

    static func cumple(_ s: String) -> Bool {
        s.count >= minimo
            && s.contains(where: \.isLowercase)
            && s.contains(where: \.isUppercase)
            && s.contains(where: \.isNumber)
            && s.contains(where: { simbolos.contains($0) })
    }

    /// La regla, para ponerla debajo del campo ANTES de escribir.
    static var texto: String {
        L.t("Al menos 8 caracteres, con una minúscula, una mayúscula, un número y un símbolo (como ! # $ o %).",
            "At least 8 characters, with a lowercase letter, an uppercase letter, a number and a symbol (like ! # $ or %).")
    }

    /// Lo que se dice si, aun así, el servidor la rechaza.
    static var textoRechazo: String {
        L.t("Esa contraseña no cumple las reglas: al menos 8 caracteres, con una minúscula, una mayúscula, un número y un símbolo.",
            "That password doesn't meet the rules: at least 8 characters, with a lowercase letter, an uppercase letter, a number and a symbol.")
    }

    static var textoNoCoinciden: String {
        L.t("Las dos contraseñas no son iguales.", "The two passwords don't match.")
    }
}

// MARK: - Borrar la cuenta

/// **Lo que «Borrar mi cuenta» dice y hace, escrito una sola vez.**
///
/// La regla 5.1.1(v) de Apple pide que la cuenta se pueda borrar desde dentro
/// de la app, y «dentro de la app» son DOS pantallas: `IPhoneAjustesView` en el
/// teléfono y `ConfiguracionView` en el iPad. Escrito dos veces, el día que
/// cambie el aviso —o el orden de los tres pasos— se corrige uno y el otro se
/// queda mintiendo sobre una operación que no tiene vuelta atrás.
///
/// Vive aquí y no en una de las dos vistas porque la operación es de la sesión:
/// la parte de servidor ya está arriba, en `borrarCuentaEnElServidor`.
enum BorradoDeCuenta {

    /// **El aviso dice la REGLA, no un caso.** El servidor borra la iglesia
    /// entera solo si al irte no queda ningún otro perfil en ella; con más
    /// gente dentro, la iglesia sigue y tú te vas. Y el aparato no puede saber
    /// en cuál de los dos casos está: las políticas RLS de `perfiles` no dejan
    /// a un aparato leer los perfiles de los demás, así que no hay forma de
    /// contarlos. Por eso se enuncia la condición en vez de adivinarla.
    ///
    /// El web avisa siempre con el caso fuerte —"todos los datos de tu iglesia
    /// en la nube"— sin la condición, así que exagera cuando quedan otros
    /// miembros. Apuntado para el otro repo.
    static var aviso: String {
        L.t("Tu cuenta se elimina para siempre. Si eres la única persona con acceso a tu iglesia, se borran TAMBIÉN todos sus datos en la nube: movimientos, miembros, actas y cartas. Si hay más personas, la iglesia sigue y solo se va tu acceso.\n\nPuedes volver a registrarte con el mismo correo, pero eso crea una iglesia NUEVA y vacía: no recuperas nada. Para volver a esta tendría que invitarte un administrador.",
            "Your account is permanently deleted. If you are the only person with access to your church, ALL of its cloud data goes too: transactions, members, minutes and letters. If there are other people, the church stays and only your access is removed.\n\nYou can sign up again with the same email, but that creates a NEW, empty church: nothing comes back. To return to this one, an administrator would have to invite you.")
    }

    /// **El diálogo dice menos que el pie, a propósito.** El pie está siempre a
    /// la vista y puede explicarse; el diálogo es la última pregunta antes de
    /// una acción sin vuelta, y cuatro frases ahí se leen en diagonal. Aquí van
    /// solo las dos que cambian la decisión.
    static var avisoCorto: String {
        L.t("Se elimina para siempre y no se puede deshacer. Si eres la única persona con acceso, se van también todos los datos de tu iglesia.",
            "This is permanent and cannot be undone. If you are the only person with access, all of your church's data goes too.")
    }

    /// Los tres pasos, y **el orden no es intercambiable**: el aparato se
    /// limpia solo si el servidor dijo que sí. Al revés —borrar primero aquí—
    /// dejaría a alguien sin sus datos locales y con la cuenta viva si la
    /// llamada falla, que es el peor de los dos fallos posibles.
    ///
    /// Lanza lo que venga del servidor para que la pantalla lo enseñe: quien
    /// acaba de pedir esto merece saber por qué no ocurrió.
    @MainActor
    static func ejecutar(_ sesion: SesionSupabase?) async throws {
        try await SesionSupabase.borrarCuentaEnElServidor()
        try await BorradoMasivo.reinicioDeFabrica()
        await sesion?.cerrarSesion()
    }
}

// MARK: - Verificación en dos pasos · las pantallas (iPhone, iPad y Mac)
//
// Viven aquí, junto a la lógica, porque la Mac no compila `Tamio/Views`. Cada
// Ajustes las pone en su sitio con su propio marco: `ControlSegundoFactor` es
// la fila con su botón, y las dos hojas cuelgan de ella.
//
// Por qué existe (6-oct-2026): Plaid aprobó producción contra la promesa de
// MFA en la app donde se abre su ventana. La ventana del banco solo la abre un
// administrador, así que es a él a quien se le pide; pero la puede activar
// cualquiera, porque una contraseña robada es igual de mala en cualquier rol.

/// El campo de 6 cifras. En el teléfono, teclado numérico y la sugerencia del
/// código (`oneTimeCode`), que iOS rellena desde Contraseñas si el código vive
/// ahí.
struct CampoCodigo: View {
    @Binding var codigo: String
    /// Al entrar, sí: lo único que hay que hacer es escribir. En la hoja del
    /// alta, no: primero se escanea el QR, y el teclado abierto empujaba la
    /// hoja hacia arriba y tapaba el motivo y el código (6-oct, simulador).
    var enfocarAlAparecer = true
    var alEnviar: () -> Void
    /// El teclado, abierto al llegar y otra vez tras un código malo (que
    /// vacía el campo): sin esto había que volver a tocar el campo.
    @FocusState private var enfocado: Bool

    var body: some View {
        TextField("123456", text: $codigo)
            .font(.system(size: 28, weight: .semibold, design: .monospaced))
            .multilineTextAlignment(.center)
            #if os(iOS)
            .keyboardType(.numberPad)
            .textContentType(.oneTimeCode)
            #endif
            .textFieldStyle(.roundedBorder)
            .frame(maxWidth: 220)
            .focused($enfocado)
            .onAppear { if enfocarAlAparecer { enfocado = true } }
            .onChange(of: codigo) { _, nuevo in
                let solo = String(nuevo.filter(\.isNumber).prefix(6))
                if solo != nuevo { codigo = solo }
                if solo.count == 6 { alEnviar() }
                if solo.isEmpty { enfocado = true }
            }
            .onSubmit(alEnviar)
            .accessibilityLabel(L.t("Código de 6 cifras", "6-digit code"))
    }
}

/// **La pantalla del código al entrar** (`SesionSupabase.Estado.pideCodigo`).
struct PantallaSegundoFactor: View {
    let sesion: SesionSupabase
    @State private var codigo = ""
    @State private var error: String?

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "lock.shield")
                .font(.system(size: 44, weight: .regular))
                .foregroundStyle(Paleta.brand)
            Text(L.t("Verificación en dos pasos", "Two-step verification"))
                .font(.title2.weight(.semibold))
            Text(L.t("Escribe el código de 6 cifras que muestra tu app de autenticación.",
                     "Enter the 6-digit code shown in your authenticator app."))
                .font(.callout).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            CampoCodigo(codigo: $codigo) { enviar() }
            if let error {
                Text(error).font(.footnote).foregroundStyle(Paleta.negativo)
                    .multilineTextAlignment(.center)
            }
            Button { enviar() } label: {
                if sesion.ocupada { ProgressView() }
                else { Text(L.t("Verificar", "Verify")).frame(minWidth: 160) }
            }
            .buttonStyle(.borderedProminent).tint(Paleta.brand)
            .controlSize(.large)
            .disabled(codigo.count != 6 || sesion.ocupada)
            Button(L.t("Usar otra cuenta", "Use another account")) {
                Task { await sesion.cancelarSegundoFactor() }
            }
            .buttonStyle(.borderless)
            .font(.callout)
        }
        .padding(32)
        .frame(maxWidth: 420)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func enviar() {
        guard codigo.count == 6, !sesion.ocupada else { return }
        Task {
            error = await sesion.verificarSegundoFactor(codigo: codigo)
            if error != nil { codigo = "" }
        }
    }
}

/// El código QR del enlace `otpauth://`, pintado aquí mismo: el que trae el
/// servidor es un SVG, y SwiftUI no pinta SVG.
enum CodigoQR {
    static func imagen(_ texto: String) -> CGImage? {
        let filtro = CIFilter.qrCodeGenerator()
        filtro.message = Data(texto.utf8)
        filtro.correctionLevel = "M"
        guard let salida = filtro.outputImage?.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
        else { return nil }
        return CIContext().createCGImage(salida, from: salida.extent)
    }
}

/// **La hoja para activarla**: el QR (o el secreto, o el enlace a una app de
/// este mismo aparato) y el primer código, que confirma que quedó bien puesta.
struct HojaAltaSegundoFactor: View {
    /// Por qué se pide aquí, si no es desde Ajustes: «Para conectar el banco…».
    var motivo: String? = nil
    /// Se llama al terminar bien, para que la fila se ponga en «Activada».
    var alTerminar: () -> Void
    @Environment(\.dismiss) private var cerrar
    @State private var alta: SesionSupabase.AltaSegundoFactor?
    @State private var codigo = ""
    @State private var error: String?
    @State private var ocupada = false

    /// **En iPhone y iPad, «Cancelar» arriba**, donde lo tienen las demás
    /// hojas. Abajo del todo solo se encontraba deslizando hasta el final, y en
    /// el iPhone parecía que no había forma de salir sin activarla (visto en el
    /// simulador el 12-oct). En el Mac la hoja cabe entera y se queda abajo.
    var body: some View {
        #if os(iOS)
        NavigationStack {
            contenido
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(L.t("Cancelar", "Cancel"), role: .cancel) { cerrar() }
                    }
                }
        }
        #else
        contenido
        #endif
    }

    private var contenido: some View {
        ScrollView {
            VStack(spacing: 16) {
                Text(L.t("Activar la verificación en dos pasos", "Turn on two-step verification"))
                    .font(.title3.weight(.semibold))
                    .multilineTextAlignment(.center)
                if let motivo {
                    Text(motivo)
                        .font(.callout).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let alta {
                    Text(L.t("1. Escanea este código con tu app de autenticación (1Password, Google Authenticator, Contraseñas…).",
                             "1. Scan this code with your authenticator app (1Password, Google Authenticator, Passwords…)."))
                        .font(.callout).fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let qr = CodigoQR.imagen(alta.enlace) {
                        Image(decorative: qr, scale: 1)
                            .interpolation(.none).resizable().scaledToFit()
                            .frame(width: 200, height: 200)
                            .padding(12)
                            .background(Color.white, in: RoundedRectangle(cornerRadius: 12))
                            .accessibilityLabel(L.t("Código QR para la app de autenticación",
                                                    "QR code for the authenticator app"))
                    }
                    #if os(iOS)
                    // En el mismo teléfono no se puede escanear la pantalla:
                    // el enlace abre la app que lo sepa guardar.
                    if let url = URL(string: alta.enlace) {
                        Link(L.t("O añádelo a una app de este iPhone", "Or add it to an app on this device"),
                             destination: url)
                            .font(.callout)
                    }
                    #endif
                    VStack(spacing: 4) {
                        Text(L.t("O escribe esta clave a mano:", "Or type this key by hand:"))
                            .font(.footnote).foregroundStyle(.secondary)
                        Text(Self.agrupada(alta.secreto))
                            .font(.system(.callout, design: .monospaced))
                            .textSelection(.enabled)
                            .multilineTextAlignment(.center)
                    }
                    Text(L.t("2. Escribe el código de 6 cifras que muestra la app.",
                             "2. Enter the 6-digit code the app shows."))
                        .font(.callout).fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    CampoCodigo(codigo: $codigo, enfocarAlAparecer: false) { confirmar() }
                    Button { confirmar() } label: {
                        if ocupada { ProgressView() }
                        else { Text(L.t("Activar", "Turn on")).frame(minWidth: 140) }
                    }
                    .buttonStyle(.borderedProminent).tint(Paleta.brand)
                    .disabled(codigo.count != 6 || ocupada)
                } else if error == nil {
                    ProgressView().padding(40)
                }
                if let error {
                    Text(error).font(.footnote).foregroundStyle(Paleta.negativo)
                        .multilineTextAlignment(.center)
                }
                Text(L.t("Desde ahora, al entrar en Tamio en un aparato nuevo, te pedirá la contraseña y este código. Guarda la app de autenticación con cuidado: si la pierdes, escríbenos para recuperar el acceso.",
                         "From now on, signing in to Tamio on a new device will ask for your password and this code. Keep the authenticator app safe: if you lose it, write to us to recover access."))
                    .font(.footnote).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                #if os(macOS)
                Button(L.t("Cancelar", "Cancel"), role: .cancel) { cerrar() }
                    .buttonStyle(.borderless)
                #endif
            }
            .padding(24)
            .frame(maxWidth: 440)
            .frame(maxWidth: .infinity)
        }
        #if os(macOS)
        .frame(width: 480, height: 640)
        #endif
        .task { await empezar() }
    }

    /// «JBSW Y3DP EHPK 3PXP»: de cuatro en cuatro se copia sin perderse.
    static func agrupada(_ s: String) -> String {
        stride(from: 0, to: s.count, by: 4).map { i -> String in
            let a = s.index(s.startIndex, offsetBy: i)
            let b = s.index(a, offsetBy: 4, limitedBy: s.endIndex) ?? s.endIndex
            return String(s[a..<b])
        }.joined(separator: " ")
    }

    private func empezar() async {
        guard alta == nil else { return }
        do { alta = try await SesionSupabase.empezarAltaSegundoFactor() }
        catch {
            self.error = L.t("No se pudo empezar: \(error.localizedDescription)",
                             "Couldn't start: \(error.localizedDescription)")
        }
    }

    private func confirmar() {
        guard let alta, codigo.count == 6, !ocupada else { return }
        ocupada = true
        Task {
            error = await SesionSupabase.confirmarAltaSegundoFactor(alta, codigo: codigo)
            ocupada = false
            if error == nil { alTerminar(); cerrar() } else { codigo = "" }
        }
    }
}

/// **La fila de Ajustes › Seguridad**, con su estado y su botón. Cada pantalla
/// le pone su marco (lista del iPhone, grupo del iPad, grupo del Mac).
struct ControlSegundoFactor: View {
    /// `nil` mientras se pregunta al servidor.
    @State private var activa: Bool?
    @State private var dandoDeAlta = false
    @State private var confirmarBaja = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L.t("Verificación en dos pasos", "Two-step verification"))
                    Text(subtitulo).font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                switch activa {
                case .none:
                    ProgressView().controlSize(.small)
                case .some(false):
                    Button(L.t("Activar…", "Turn on…")) { dandoDeAlta = true }
                        .buttonStyle(.bordered).tint(Paleta.brand)
                case .some(true):
                    Button(L.t("Quitar", "Turn off"), role: .destructive) { confirmarBaja = true }
                        .buttonStyle(.bordered).tint(Paleta.negativo)
                }
            }
            if let error {
                Text(error).font(.caption).foregroundStyle(Paleta.negativo)
            }
        }
        .task { await leer() }
        .sheet(isPresented: $dandoDeAlta) {
            HojaAltaSegundoFactor { activa = true }
        }
        .confirmationDialog(L.t("¿Quitar la verificación en dos pasos?", "Turn off two-step verification?"),
                            isPresented: $confirmarBaja, titleVisibility: .visible) {
            Button(L.t("Quitar", "Turn off"), role: .destructive) { quitar() }
            Button(L.t("Cancelar", "Cancel"), role: .cancel) { }
        } message: {
            Text(L.t("Para entrar bastará la contraseña. Si conectas el banco de la iglesia, es mejor dejarla puesta.",
                     "Signing in will only need the password. If you connect the church's bank, it's better to keep it on."))
        }
    }

    private var subtitulo: String {
        switch activa {
        case .some(true):
            return L.t("Activada: al entrar se pide también el código de tu app de autenticación.",
                       "On: signing in also asks for the code from your authenticator app.")
        default:
            return L.t("Pide un código de tu app de autenticación además de la contraseña. Recomendada para quien administra el banco de la iglesia.",
                       "Asks for a code from your authenticator app as well as the password. Recommended for whoever manages the church's bank.")
        }
    }

    private func leer() async {
        do { activa = try await SesionSupabase.tieneSegundoFactor(); error = nil }
        catch {
            activa = false
            self.error = L.t("No se pudo consultar ahora; prueba con conexión.",
                             "Couldn't check right now; try again when online.")
        }
    }

    private func quitar() {
        Task {
            error = await SesionSupabase.quitarSegundoFactor()
            if error == nil { activa = false }
        }
    }
}
