import Foundation
import Observation
import StoreKit
import SwiftUI
import Supabase

// **La suscripción comprada dentro de la app** (12-nov-2026, decidido por
// Iván). Plan entero en `docs/COMPRA-EN-LA-APP.md`.
//
// La compra es de la IGLESIA, no de quien paga: se compra con
// `appAccountToken` = id de la iglesia, y la función `apple-suscripcion` solo
// la acepta si ese token es la iglesia de quien llama y quien llama es
// administrador. El plan lo escribe el servidor, como siempre; aquí solo se
// compra, se avisa y se vuelve a bajar.
//
// Compartido por iPhone, iPad y Mac (`Tamio/Support`). La hoja de compra es la
// de StoreKit (`SubscriptionStoreView`): trae precio, prueba, «Restaurar
// compras» y los enlaces de Términos y Privacidad que pide la 3.1.2, en el
// idioma del aparato. Lo que cambia por aparato es DÓNDE se abre.

/// Los dos productos del grupo «Tamio» en App Store Connect. El mismo plan
/// («completo»); cambia el periodo. Los dos con 14 días gratis.
enum ProductosTamio {
    static let mensual = "church.tamio.native.completo.mensual"
    static let anual = "church.tamio.native.completo.anual"
    static let todos = [anual, mensual]

    /// En el idioma de la app, y con `app=1`: la página quita su «← Tamio»,
    /// que lleva a la portada con los precios del web. La app no puede mandar a
    /// pagar fuera.
    static var terminos: URL { legal("terminos") }
    static var privacidad: URL { legal("privacidad") }

    private static func legal(_ pagina: String) -> URL {
        URL(string: "https://tamio.church/\(pagina).html?app=1#\(L.esEspanol ? "es" : "en")")!
    }
}

extension ConfiguracionIglesia {
    /// **Qué ofrece la app para pagar**, según de dónde viene el plan.
    enum CompraEnLaApp: Equatable {
        /// Sin plan vigente, vencido o en gracia, o una cortesía por un tiempo:
        /// se ofrece suscribirse.
        case ofrecer
        /// El plan vigente se compró en la App Store: «Gestionar suscripción».
        case gestionar
        /// Paga en tamio.church y está al día: no se ofrece comprar, que pagaría
        /// dos veces. Solo se dice el hecho.
        case pagaEnElWeb
        /// Cortesía para siempre: no necesita pagar. La hoja se puede abrir igual
        /// (el revisor de Apple entra con una iglesia así y tiene que ver la compra).
        case cortesia
    }

    /// El botón de la sección del plan en Ajustes, o `nil` si no lleva (quien no
    /// administra, o quien paga en el web). Igual en los tres aparatos.
    func botonDelPlan(esAdmin: Bool) -> String? {
        guard esAdmin else { return nil }
        switch compraEnLaApp() {
        case .ofrecer:     return L.t("Suscribirse…", "Subscribe…")
        case .gestionar:   return L.t("Gestionar suscripción", "Manage subscription")
        case .cortesia:    return L.t("Ver la suscripción", "View subscription")
        case .pagaEnElWeb: return nil
        }
    }

    /// La nota bajo el plan. **A quien paga en el web no se le dice dónde**:
    /// fuera de EE. UU. la app no puede mandar a pagar fuera (3.1.1).
    func notaDelPlan(esAdmin: Bool) -> String {
        switch compraEnLaApp() {
        case .pagaEnElWeb:
            return L.t("La suscripción de esta iglesia se gestiona fuera de la app.",
                       "This church’s subscription is managed outside the app.")
        case .cortesia:
            return L.t("Tu iglesia tiene una cortesía: no necesita suscribirse.",
                       "Your church has a courtesy plan: no subscription needed.")
        case .gestionar:
            return esAdmin
                ? L.t("Comprada en la App Store. Se cambia o se cancela desde «Gestionar suscripción».",
                      "Purchased on the App Store. Change or cancel it from “Manage subscription.”")
                : L.t("Comprada en la App Store por el administrador de la iglesia.",
                      "Purchased on the App Store by the church administrator.")
        case .ofrecer:
            return esAdmin
                ? L.t("Una suscripción por iglesia, con 14 días gratis. Vale en iPhone, iPad y Mac.",
                      "One subscription per church, with a 14-day free trial. Works on iPhone, iPad and Mac.")
                : L.t("Solo el administrador de la iglesia puede suscribirla.",
                      "Only the church administrator can subscribe the church.")
        }
    }

    func compraEnLaApp(hoy: Date = Date()) -> CompraEnLaApp {
        let estado = subEstado.trimmingCharacters(in: .whitespaces).lowercased()
        let origen = subOrigen.trimmingCharacters(in: .whitespaces).lowercased()
        if estado == "cortesia" { return .cortesia }
        let alDia = (estado == "activa" || estado == "prueba") && vigencia(hoy: hoy) == .normal
        if alDia && origen == "apple" { return .gestionar }
        if alDia && origen == "web" { return .pagaEnElWeb }
        return .ofrecer
    }
}

/// La compra y su viaje al servidor.
@MainActor
@Observable
final class SuscripcionApple {
    static let compartido = SuscripcionApple()

    /// Mientras se le avisa al servidor de una compra recién hecha.
    private(set) var conectando = false
    /// Lo último que salió mal, para enseñarlo en la hoja.
    var aviso: String?

    /// **Si a este Apple ID le queda la prueba de 14 días.** `nil` mientras no
    /// se sabe. Apple la da una vez por persona: a quien ya la usó no se le
    /// puede prometer, así que mientras no se sepa tampoco se promete.
    private(set) var pruebaDisponible: Bool?

    func mirarPrueba() async {
        guard let productos = try? await Product.products(for: ProductosTamio.todos),
              let suscripcion = productos.first?.subscription else { return }
        pruebaDisponible = await suscripcion.isEligibleForIntroOffer
    }

    /// Lo que se le dice a la iglesia que nunca se ha suscrito, en la hoja y en
    /// la franja: la prueba si le queda, y si no, solo la invitación.
    var tituloDeInvitacion: String {
        pruebaDisponible == true
            ? L.t("Empieza tus 14 días gratis", "Start your 14-day free trial")
            : L.t("Suscribe a tu iglesia", "Subscribe your church")
    }

    private var escucha: Task<Void, Never>?

    /// **Se llama al arrancar, con sesión.** Atiende lo que StoreKit trae fuera
    /// de la hoja: renovaciones, compras aprobadas después («Ask to Buy») y las
    /// que se quedaron sin avisar al servidor (sin conexión, la app cerrada a
    /// media compra). Una transacción solo se da por terminada cuando el
    /// servidor la aceptó: si no, StoreKit la vuelve a traer al siguiente arranque.
    func empezar() {
        guard escucha == nil else { return }
        Task { await mirarPrueba() }
        escucha = Task { [weak self] in
            for await r in StoreKit.Transaction.unfinished { _ = await self?.atender(r) }
            for await r in StoreKit.Transaction.updates { _ = await self?.atender(r) }
        }
    }

    /// Avisa al servidor de una transacción de Tamio y, si la acepta, la termina
    /// y vuelve a bajar el plan. Devuelve si quedó conectada.
    @discardableResult
    func atender(_ resultado: VerificationResult<StoreKit.Transaction>) async -> Bool {
        // `.unverified`: StoreKit no pudo comprobar la firma de Apple. No se
        // termina ni se manda: el servidor le preguntaría a Apple igual, pero
        // no hay nada que ganar mandando algo que el propio aparato no cree.
        guard case .verified(let t) = resultado, ProductosTamio.todos.contains(t.productID) else {
            return false
        }
        conectando = true
        defer { conectando = false }
        do {
            try await conectar(t)
            await t.finish()
            aviso = nil
            return true
        } catch {
            aviso = error.localizedDescription
            return false
        }
    }

    struct Fallo: LocalizedError {
        let texto: String
        var errorDescription: String? { texto }
    }

    private struct Peticion: Encodable { let transactionId: String }
    private struct Respuesta: Decodable {
        let ok: Bool?
        let error: String?
        let codigo: String?
    }

    private func conectar(_ t: StoreKit.Transaction) async throws {
        // Las compras de prueba de Xcode (`Tamio.storekit`) no existen para Apple:
        // el servidor no las puede consultar. Se terminan sin avisarle; sirven
        // para ver la hoja y el flujo, no el plan.
        if t.environment == .xcode { return }

        do {
            let r: Respuesta = try await supabase.functions.invoke(
                "apple-suscripcion",
                options: FunctionInvokeOptions(body: Peticion(transactionId: String(t.id))))
            if r.ok != true { throw Fallo(texto: Self.explicacion(r.codigo, r.error)) }
        } catch let FunctionsError.httpError(_, data) {
            let r = try? JSONDecoder().decode(Respuesta.self, from: data)
            throw Fallo(texto: Self.explicacion(r?.codigo, r?.error))
        }

        // El plan nuevo baja con la sincronización de siempre. Si ya había una
        // en marcha, se espera a que acabe: esa empezó antes de la compra.
        let motor = MotorSincronizacion.compartido
        for _ in 0..<60 where motor.estado == .sincronizando {
            try? await Task.sleep(for: .milliseconds(500))
        }
        await motor.sincronizar()
        // La sincronización escribe en la base; la pantalla lee del modelo.
        await ConfiguracionIglesiaViewModel.compartido.recargar()
    }

    private static func explicacion(_ codigo: String?, _ error: String?) -> String {
        switch codigo {
        case "rol":
            return L.t("Solo el administrador de la iglesia puede suscribirla.",
                       "Only the church administrator can subscribe it.")
        case "otra-iglesia":
            return L.t("Esa compra pertenece a otra iglesia.",
                       "That purchase belongs to another church.")
        case "sesion":
            return L.t("Tu sesión ha caducado. Vuelve a entrar y se completará sola.",
                       "Your session expired. Sign in again and it will finish by itself.")
        default:
            return L.t("La compra se hizo, pero Tamio no pudo confirmarla todavía. Se reintentará sola.",
                       "The purchase went through, but Tamio couldn't confirm it yet. It will retry by itself.")
                + (error.map { " (\($0))" } ?? "")
        }
    }
}

/// Apple pone «Términos y Política de privacidad» al pie de la cabecera, y
/// sobre el verde salían en verde: no se leían (medido el 23-dic).
private struct EnlacesSobreVerde: ViewModifier {
    let activo: Bool
    func body(content: Content) -> some View {
        if activo { content.subscriptionStorePolicyForegroundStyle(.white, .white.opacity(0.85)) } else { content }
    }
}

/// **La hoja de compra**, igual en los tres aparatos. La abre quien administra
/// la iglesia; las demás pantallas solo enseñan el plan.
struct HojaSuscripcion: View {
    let config: ConfiguracionIglesia
    /// La de la iglesia que nunca se ha suscrito (R4 del registro): cabecera
    /// verde y «Ahora no». Las demás, las de Ajustes, siguen como estaban.
    private var esInvitacion: Bool { config.nuncaSuscrita }
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var letra
    @State private var tienda = SuscripcionApple.compartido

    private var token: UUID? { UUID(uuidString: churchIdActivo) }

    var body: some View {
        SubscriptionStoreView(productIDs: ProductosTamio.todos) {
            if esInvitacion { invitacion } else { cabecera }
        }
        .subscriptionStoreButtonLabel(.multiline)
        .subscriptionStorePickerItemBackground(.thinMaterial)
        .storeButton(.visible, for: .restorePurchases)
        // «Ahora no» hace lo mismo que la ✕ de Apple, con palabras: con las dos
        // habría dos botones de cerrar uno al lado del otro.
        .storeButton(esInvitacion ? .hidden : .visible, for: .cancellation)
        .task { if tienda.pruebaDisponible == nil { await tienda.mirarPrueba() } }
        .modifier(EnlacesSobreVerde(activo: esInvitacion))
        .subscriptionStorePolicyDestination(url: ProductosTamio.terminos, for: .termsOfService)
        .subscriptionStorePolicyDestination(url: ProductosTamio.privacidad, for: .privacyPolicy)
        .inAppPurchaseOptions { _ in
            token.map { [.appAccountToken($0)] } ?? []
        }
        .onInAppPurchaseCompletion { _, resultado in
            if case .success(.success(let verificada)) = resultado,
               await tienda.atender(verificada) {
                dismiss()
            }
        }
        .tint(Paleta.brand)
        // **Más alta** (15-nov): con la hoja de formulario del iPad y los 680 pt
        // del Mac, el botón de compra tapaba a medias la segunda tarjeta (la
        // mensual). En el iPhone `.page` es la hoja de siempre.
        #if os(macOS)
        .frame(minWidth: 480, idealWidth: 540, minHeight: 780, idealHeight: 840)
        #else
        .presentationSizing(.page)
        #endif
    }

    private var cabecera: some View {
        VStack(spacing: 10) {
            Image(systemName: "building.columns.fill")
                .font(.system(size: 40))
                .foregroundStyle(Paleta.brand)
            Text(L.t("Tamio Completo", "Tamio Complete"))
                .font(.title2.bold())
            Text(L.t("Tesorería, Secretaría, reportes y respaldos para toda la iglesia, en iPhone, iPad y Mac. Una suscripción por iglesia: quien la paga es la iglesia, no la persona.",
                     "Treasury, Secretariat, reports and backups for the whole church, on iPhone, iPad and Mac. One subscription per church: it belongs to the church, not to whoever pays."))
                .font(.callout)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            if config.compraEnLaApp() == .cortesia {
                Text(L.t("Tu iglesia tiene una cortesía: no necesitas suscribirte.",
                         "Your church has a courtesy plan: you don't need to subscribe."))
                    .font(.callout.weight(.semibold))
                    .multilineTextAlignment(.center)
            }
            confirmacion
        }
        .padding(.horizontal, 24)
        .padding(.top, 24)
    }

    /// Lo que pasa después de pagar, en las dos cabeceras: sin esto, la compra
    /// hecha y la confirmación que tarda parecen una app colgada.
    @ViewBuilder
    private var confirmacion: some View {
        if tienda.conectando {
            ProgressView(L.t("Confirmando con Tamio…", "Confirming with Tamio…"))
        } else if let aviso = tienda.aviso {
            Text(aviso)
                .font(.footnote)
                .foregroundStyle(esInvitacion ? AnyShapeStyle(.white) : AnyShapeStyle(Paleta.negativo))
                .multilineTextAlignment(.center)
        }
    }

    /// En el Mac `subheadline` son 11 puntos: demasiado poco para lo que dice.
    private static var letraDeCabecera: Font {
        #if os(macOS)
        .title3
        #else
        .subheadline
        #endif
    }

    /// **La cabecera verde de R4.** El verde de la puerta, fijo en claro y en
    /// oscuro, con letra blanca: es la continuación de la misma alta.
    private var invitacion: some View {
        VStack(spacing: 10) {
            Button(L.t("Ahora no", "Not now")) { dismiss() }
                .buttonStyle(.plain)
                .font(.callout.weight(.medium))
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
                .background(Color(hex: 0x06321F).opacity(0.42), in: .capsule)
                .contentShape(.capsule)
                .keyboardShortcut(.cancelAction)
                .frame(maxWidth: .infinity, alignment: .trailing)
            Image("LogoTamio")
                .resizable()
                .scaledToFill()
                .frame(width: 64, height: 64)
                .clipShape(.rect(cornerRadius: 17, style: .continuous))
                .shadow(color: .black.opacity(0.25), radius: 10, y: 6)
                .accessibilityHidden(true)
            Text(tienda.tituloDeInvitacion)
                .font(.title.bold())
                // «Empieza tus 14 días gratis», en un renglón; con letra de
                // accesibilidad, en los que haga falta.
                .lineLimit(letra.isAccessibilitySize ? nil : 1)
                .minimumScaleFactor(0.8)
                .padding(.top, 4)
                .accessibilityAddTraits(.isHeader)
            Text(L.t("Tesorería, Secretaría, reportes y respaldos para toda la iglesia, en iPhone, iPad y Mac.",
                     "Treasury, Secretariat, reports and backups for the whole church, on iPhone, iPad and Mac."))
                .font(Self.letraDeCabecera)
                .frame(maxWidth: 420)
            Text(L.t("Con «Ahora no» entras igual, en solo lectura.",
                     "With “Not now” you still get in, read-only."))
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.92))
            confirmacion
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .foregroundStyle(.white)
        .tint(.white)
        .padding(.init(top: 14, leading: 20, bottom: 22, trailing: 20))
        .frame(maxWidth: .infinity)
        .containerBackground(for: .subscriptionStoreHeader) {
            LinearGradient(stops: [.init(color: Color(hex: 0x1E9560), location: 0),
                                   .init(color: Color(hex: 0x157A4B), location: 0.48),
                                   .init(color: Color(hex: 0x0E5B3A), location: 1)],
                           startPoint: UnitPoint(x: 0.42, y: 0), endPoint: UnitPoint(x: 0.58, y: 1))
        }
    }
}
