import SwiftUI

/// El dinero se guarda y se opera en **centavos** (enteros), igual que en la
/// app actual (migración 36, `src/dinero.ts`). Nunca en coma flotante: sumar
/// $0.10 diez veces en `Double` no da $1.00, y en una tesorería eso no se
/// perdona. El formateo a texto es el único lugar donde se divide entre 100.
typealias Centavos = Int

enum Money {
    /// **La moneda de la iglesia**, la que se eligió en Ajustes. Dólar por
    /// defecto. Un solo sitio del que leerla: antes "MXN" y el "$" iban
    /// escritos a mano en cada pantalla, así que cambiar de moneda en Ajustes
    /// no cambiaba nada en ninguna.
    static var moneda: Catalogos.Moneda {
        Catalogos.moneda(ConfiguracionIglesiaViewModel.compartido.config.moneda)
    }

    /// El código, para ponerlo junto a una cifra ("$1,234.56 USD").
    static var codigo: String { moneda.codigo }

    /// "$1,234.56" — importe con separador de miles y dos decimales, con el
    /// símbolo de la moneda configurada. El CÓDIGO se muestra aparte, como en
    /// el Dashboard, porque va en un color/tamaño distinto al de la cifra.
    static func fmt(_ cents: Centavos) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.minimumFractionDigits = 2
        f.maximumFractionDigits = 2
        let value = Double(cents) / 100.0
        let cuerpo = f.string(from: NSNumber(value: value)) ?? "0.00"
        return moneda.simbolo + cuerpo
    }

    /// **Un saldo que puede ser negativo**, con el signo delante del símbolo:
    /// «−$750.00» y no el «$-750.00» de `fmt` (diseño de fondos, F1 y F3). Se
    /// usa donde se lee un saldo; los campos que se editan siguen con `fmt`,
    /// que es lo que `desdeTexto` vuelve a leer.
    static func saldo(_ cents: Centavos) -> String {
        cents < 0 ? "−" + fmt(-cents) : fmt(cents)
    }

    /// Importe con la dirección del dinero al frente: "+$1,200.00" para un
    /// ingreso, "−$3,410.50" para un gasto. En una tesorería la dirección es lo
    /// primero que se escanea, así que va en TODAS las listas y detalles, no
    /// solo en el Dashboard: la lista de Gastos mostraba "$3,410.50" en negro
    /// mientras Inicio y Por revisar mostraban ese mismo dato en rojo y con
    /// signo. Menos tipográfico (U+2212), como ya usaba la semilla.
    static func firmado(_ cents: Centavos, ingreso: Bool) -> String {
        (ingreso ? "+" : "\u{2212}") + fmt(cents)
    }

    /// El color que acompaña a `firmado`. Verde entra, rojo sale.
    static func color(ingreso: Bool) -> Color {
        ingreso ? Paleta.brand : Paleta.negativo
    }

    /// "13k" · "1.4M" — etiqueta corta para los ejes de las gráficas, donde no
    /// cabe el importe entero. Espeja `tickCompacto` de `DashboardCharts.tsx`.
    static func compact(_ cents: Centavos) -> String {
        let n = Double(cents) / 100.0
        let abs = Swift.abs(n)
        if abs >= 1_000_000 {
            return String(format: abs >= 10_000_000 ? "%.0fM" : "%.1fM", n / 1_000_000)
        }
        if abs >= 1_000 {
            return String(format: abs >= 10_000 ? "%.0fk" : "%.1fk", n / 1_000)
        }
        return String(Int(n.rounded()))
    }
}

extension Money {
    /// **El reparto de un total en porcentajes que suman 100.**
    ///
    /// Redondear cada parte por su cuenta no cierra: 62.5 y 37.5 salen 63 y
    /// 38, y la leyenda de la dona decía "Donation 63 % · Tithe 38 %". Aquí se
    /// reparten los puntos que faltan entre las partes con el resto decimal
    /// más grande, que es el método que menos mueve cada cifra respecto de su
    /// valor exacto.
    ///
    /// **Solo vale cuando las partes SON el total.** En la app hay
    /// porcentajes que a propósito no suman 100 —los gastos del mes se miden
    /// contra el ingreso del mes, no contra el gasto— y ahí forzar el 100
    /// sería romper el dato, no arreglarlo. Por eso la comprobación no es una
    /// condición del que llama sino de la propia función: si las partes no
    /// suman el total, cada una se redondea por su cuenta y no se reparte
    /// nada.
    ///
    /// - Returns: un porcentaje entero por parte, en el mismo orden.
    static func reparto(_ partes: [Centavos], total: Centavos) -> [Int] {
        guard total > 0 else { return Array(repeating: 0, count: partes.count) }
        let exactos = partes.map { Double($0) / Double(total) * 100 }
        guard partes.reduce(0, +) == total else { return exactos.map { Int($0.rounded()) } }

        var enteros = exactos.map { Int($0.rounded(.down)) }
        var faltan = 100 - enteros.reduce(0, +)
        guard faltan > 0, !enteros.isEmpty else { return enteros }

        // Los puntos sueltos van a quien más cerca estaba de subir. A igualdad
        // de resto manda el orden de la lista, para que la misma dona no
        // reparta distinto entre dos aperturas.
        let porResto = exactos.indices.sorted {
            let a = exactos[$0] - Double(enteros[$0])
            let b = exactos[$1] - Double(enteros[$1])
            return a == b ? $0 < $1 : a > b
        }
        var i = 0
        while faltan > 0 {
            enteros[porResto[i % porResto.count]] += 1
            faltan -= 1
            i += 1
        }
        return enteros
    }

    /// Lee un importe escrito por una persona o exportado por otro programa.
    ///
    /// Hay que aguantar los dos mundos: "1.960,00" (español) y "1,960.00"
    /// (inglés), con o sin separador de miles, con símbolo de moneda o sin él.
    /// La regla es simple: **manda el último separador que aparezca**, porque
    /// el decimal siempre va al final.
    static func desdeTexto(_ texto: String) -> Centavos? {
        // **Lo que sobra solo puede estar en los EXTREMOS.**
        //
        // Antes esto era `removeAll { !"0123456789.,-".contains($0) }`, o sea
        // borrar todo lo que no fuera dígito o separador venga de donde venga.
        // Eso permite el símbolo de moneda, que es lo que se buscaba, pero
        // también convierte en dinero cosas que no lo son y **sin avisar**:
        // "1e9" salía $19.00 y "12 pesos 34" salía $1,234.00. En un importador
        // que ya rechaza lo que no entiende —y enseña "Monto no válido" en la
        // previa— eso es peor que rechazarlo: entra una cifra plausible y falsa
        // que nadie va a mirar dos veces.
        //
        // Un símbolo o un código de moneda va delante o detrás ("$1,960.00",
        // "1.960,00 MXN"), nunca entre los dígitos. Así que se recorta por los
        // extremos y lo que queda tiene que ser un número: si dentro aparece
        // cualquier otra cosa, no se adivina.
        let nucleo = texto.trimmingCharacters(in: CharacterSet(charactersIn: "0123456789").inverted
                                                  .subtracting(CharacterSet(charactersIn: "-")))
        // Los espacios de miles sí se aceptan DENTRO ("1 960,00" es como se
        // escribe en español y en francés), incluidos el duro y el fino, que es
        // lo que pega una hoja de cálculo.
        let separadoresDeMiles = CharacterSet.whitespaces.union(CharacterSet(charactersIn: "\u{00A0}\u{202F}"))
        let permitidos = CharacterSet(charactersIn: "0123456789.,-").union(separadoresDeMiles)
        guard !nucleo.isEmpty, nucleo.unicodeScalars.allSatisfy(permitidos.contains) else { return nil }

        var limpio = nucleo
        limpio.removeAll { !"0123456789.,-".contains($0) }
        guard !limpio.isEmpty else { return nil }

        let ultimaComa = limpio.lastIndex(of: ",")
        let ultimoPunto = limpio.lastIndex(of: ".")

        var normalizado = limpio
        switch (ultimaComa, ultimoPunto) {
        case let (coma?, punto?):
            // Están los dos: el que va después es el decimal, el otro es miles.
            if coma > punto {
                normalizado = limpio.replacingOccurrences(of: ".", with: "")
                normalizado = normalizado.replacingOccurrences(of: ",", with: ".")
            } else {
                normalizado = limpio.replacingOccurrences(of: ",", with: "")
            }
        case (let coma?, nil):
            // Solo coma: es decimal si deja dos dígitos detrás ("19600,00"),
            // y separador de miles si deja tres ("19,600").
            let detras = limpio.distance(from: limpio.index(after: coma), to: limpio.endIndex)
            normalizado = detras == 3
                ? limpio.replacingOccurrences(of: ",", with: "")
                : limpio.replacingOccurrences(of: ",", with: ".")
        case (nil, let punto?):
            let detras = limpio.distance(from: limpio.index(after: punto), to: limpio.endIndex)
            if detras == 3 { normalizado = limpio.replacingOccurrences(of: ".", with: "") }
        case (nil, nil):
            break
        }

        guard let valor = Double(normalizado) else { return nil }
        return Int((valor * 100).rounded())
    }
}
