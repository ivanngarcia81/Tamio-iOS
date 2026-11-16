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

    static let terminos = URL(string: "https://tamio.church/terminos.html")!
    static let privacidad = URL(string: "https://tamio.church/privacidad.html")!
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

    private var escucha: Task<Void, Never>?

    /// **Se llama al arrancar, con sesión.** Atiende lo que StoreKit trae fuera
    /// de la hoja: renovaciones, compras aprobadas después («Ask to Buy») y las
    /// que se quedaron sin avisar al servidor (sin conexión, la app cerrada a
    /// media compra). Una transacción solo se da por terminada cuando el
    /// servidor la aceptó: si no, StoreKit la vuelve a traer al siguiente arranque.
    func empezar() {
        guard escucha == nil else { return }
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

/// **La hoja de compra**, igual en los tres aparatos. La abre quien administra
/// la iglesia; las demás pantallas solo enseñan el plan.
struct HojaSuscripcion: View {
    let config: ConfiguracionIglesia
    @Environment(\.dismiss) private var dismiss
    @State private var tienda = SuscripcionApple.compartido

    private var token: UUID? { UUID(uuidString: churchIdActivo) }

    var body: some View {
        SubscriptionStoreView(productIDs: ProductosTamio.todos) {
            cabecera
        }
        .subscriptionStoreButtonLabel(.multiline)
        .subscriptionStorePickerItemBackground(.thinMaterial)
        .storeButton(.visible, for: .restorePurchases)
        .storeButton(.visible, for: .cancellation)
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
            if tienda.conectando {
                ProgressView(L.t("Confirmando con Tamio…", "Confirming with Tamio…"))
            } else if let aviso = tienda.aviso {
                Text(aviso)
                    .font(.footnote)
                    .foregroundStyle(Paleta.negativo)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 24)
    }
}
