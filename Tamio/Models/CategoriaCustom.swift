import Foundation
import SwiftUI

/// **Una categoría que se inventó la iglesia.**
///
/// El catálogo de `Catalogos` es fijo y viene con la app: sirve para que dos
/// iglesias distintas no llamen "Servicios" y "Utilidades" a lo mismo. Pero
/// ninguna congregación cabe entera en una lista escrita por otro, y por eso
/// existe esta tabla —`categorias_custom` en Supabase, con datos desde antes
/// de que la app de iPhone existiera— y la pantalla de Ajustes → Categorías.
///
/// Es un tipo aparte y no una `Catalogos.Categoria` porque le falta lo que
/// define a aquellas: **una clave independiente del idioma**. Las del catálogo
/// existen en español y en inglés y se reconocen en los dos; esta tiene el
/// nombre que alguien escribió, y ese nombre es su identidad. Por eso el color
/// se guarda —no se puede derivar de una clave que no hay— y por eso una
/// personalizada nunca hereda el ícono de una integrada.
struct CategoriaCustom: Identifiable, Equatable {
    let id: String
    var tipo: TipoMovimiento
    var nombre: String
    /// Hex de seis dígitos sin almohadilla, como se guarda en la app web.
    var color: String

    init(id: String = UUID().uuidString,
         tipo: TipoMovimiento,
         nombre: String,
         color: String) {
        self.id = id
        self.tipo = tipo
        self.nombre = nombre
        self.color = color
    }

    var colorSwiftUI: Color { Color(hexTexto: color) ?? Paleta.brand }

    /// Los colores que se ofrecen al crear una. Son los mismos que usa la app
    /// web, para que una categoría creada allí y otra creada aquí no se vean
    /// de dos familias distintas en la misma lista.
    static let paleta: [String] = [
        "1A7F37", "7C3AED", "0E6BA8", "A3123A", "1D4ED8",
        "0F766E", "A44A00", "5B21EC", "A03412", "0369A1",
        "4B5563", "B45309",
    ]
}

// MARK: - Fondos

/// **Un fondo: dinero apartado con su propio saldo** (31-oct-2026, plan en
/// `docs/PLAN-FONDOS-PRESUPUESTO-QUICKBOOKS.md` §1, diseño en
/// `docs/diseno-fondos/`).
///
/// Unos los aparta la junta y puede cambiar de idea (**libres**); otros los
/// aparta el donante, que dijo para qué (**restringidos**), y por esos pregunta
/// el auditor. **El Fondo general no es un `Fondo`**: no tiene fila, y un
/// movimiento sin fondo es suyo. Así lo de antes de existir los fondos, lo que
/// captura el web y lo que suben las versiones publicadas cae en el General
/// sin tocar nada.
///
/// Va junto a las categorías propias porque nace igual —lo crea la iglesia— y
/// porque una categoría puede llevarle dinero sin preguntar (`FondoCategoria`).
struct Fondo: Identifiable, Equatable, Hashable {
    let id: String
    var nombre: String
    var restringido: Bool
    /// Para qué es, en una línea: «Templo nuevo · fase 2».
    var proposito: String?
    /// Lo que el fondo ya tenía antes de usar Tamio. Se descuenta del General,
    /// que no tiene apertura propia: es la de la iglesia menos estas.
    var saldoInicial: Centavos
    var orden: Int
    /// Archivado = false. No sale al capturar, pero sí en los reportes de los
    /// periodos en que tuvo movimientos.
    var activo: Bool

    init(id: String = UUID().uuidString, nombre: String, restringido: Bool = false,
         proposito: String? = nil, saldoInicial: Centavos = 0, orden: Int = 0,
         activo: Bool = true) {
        self.id = id
        self.nombre = nombre
        self.restringido = restringido
        self.proposito = proposito
        self.saldoInicial = saldoInicial
        self.orden = orden
        self.activo = activo
    }
}

/// **Qué categoría lleva dinero a qué fondo**, sin preguntar, en ingresos y en
/// gastos (decisión 1.g). **Una categoría, un solo fondo:** el `id` ES la
/// categoría (`FondoCategoria.id(categoria:iglesia:)`), así que ligarla a otro
/// fondo reescribe la misma fila. Con un índice único, dos aparatos sin
/// conexión que la ligaran a fondos distintos atascarían la cola con un 23505.
struct FondoCategoria: Equatable {
    /// Codificada como `transactions.categoria`: la clave del catálogo o el
    /// nombre de una categoría propia (`Catalogos.categoriaGuardable`).
    let categoria: String
    var fondo: String

    static func id(categoria: String, iglesia: String) -> String { "\(iglesia):\(categoria)" }
}

/// **Un traspaso entre fondos.** No es un movimiento: mueve saldo de un fondo a
/// otro sin cambiar el total, y no sale en ingresos y gastos, ni en el Estado
/// financiero, ni en el presupuesto. Null en `de` o `a` es el Fondo general.
struct TraspasoFondo: Identifiable, Equatable {
    let id: String
    var fecha: Date
    var de: String?
    var a: String?
    var monto: Centavos
    var motivo: String?
    /// El acta que lo aprobó, si la hay (decisión 1.d).
    var acta: String?
    var registradoPor: String?
    /// Quién y cuándo, para el inspector del traspaso. Lo pone el servidor; un
    /// traspaso no pasa por `transaction_historial`.
    var registradoPorId: String?
    var creadoEn: String?

    init(id: String = UUID().uuidString, fecha: Date, de: String?, a: String?,
         monto: Centavos, motivo: String? = nil, acta: String? = nil,
         registradoPor: String? = nil, registradoPorId: String? = nil, creadoEn: String? = nil) {
        self.id = id; self.fecha = fecha; self.de = de; self.a = a; self.monto = monto
        self.motivo = motivo; self.acta = acta; self.registradoPor = registradoPor
        self.registradoPorId = registradoPorId; self.creadoEn = creadoEn
    }
}
