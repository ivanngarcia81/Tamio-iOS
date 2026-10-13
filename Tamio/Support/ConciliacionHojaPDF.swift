import SwiftUI

/// **La conciliación bancaria impresa: lo que se emparejó del banco con
/// Tamio** (pedido por Iván el 13-oct).
///
/// Cada línea del banco al lado del apunte de Tamio con que se emparejó, en
/// tres partes: las entradas (ingresos y depósitos), las salidas (gastos) y lo
/// que se marcó fuera de los libros (el pago de la tarjeta, «no es de los
/// libros»). Arriba las cuatro cifras; al pie, las firmas, como en los demás
/// reportes que van a la junta.
///
/// **Imprime lo que la bandeja enseña, con sus filtros**: la cuenta y el mes
/// de arriba de «Emparejados». Ni más ni menos, para que el papel y la
/// pantalla no se contradigan. Lo que aún no tiene pareja —Sin apuntar, Sin
/// llegar, lo pendiente en el banco— no entra, y la nota del final lo dice.
///
/// Vive en `Support` porque la imprimen el iPhone, el iPad y el Mac. Solo LEE.
struct ConciliacionHojaPDF: HojaPaginadaPDF {
    let filtro: BancoRepository.Filtro
    let filas: [BancoRepository.Emparejada]
    let iglesia: ConfiguracionIglesia
    private(set) var repartida = HojaRepartida.vacia

    init(filtro: BancoRepository.Filtro,
         filas: [BancoRepository.Emparejada]? = nil,
         iglesia: ConfiguracionIglesia = ConfiguracionIglesiaViewModel.compartido.config) {
        self.filtro = filtro
        // En papel se lee de arriba abajo como un estado de cuenta: del día 1
        // en adelante. La bandeja va al revés, lo último primero.
        self.filas = (filas ?? BancoRepository.emparejadasParaImprimir(filtro))
            .sorted { ($0.linea.fecha, $0.linea.id) < ($1.linea.fecha, $1.linea.id) }
        self.iglesia = iglesia
        repartida = armar().repartir()
    }

    /// «Conciliacion-2026-09-1234»: el mes y la cuenta, que no cambian con el
    /// idioma y ordenan bien en una carpeta.
    static func nombreArchivo(_ f: BancoRepository.Filtro) -> String {
        let cuenta = f.cuentaId.flatMap(BancoRepository.cuenta).map { $0.mascara.isEmpty ? "" : "-\($0.mascara)" } ?? ""
        return "Conciliacion-\(f.mes ?? L.t("todo", "all"))\(cuenta)"
    }

    var body: some View { juntas }

    // MARK: - Las partes

    private var entradas: [BancoRepository.Emparejada] { filas.filter { !$0.fueraDeLosLibros && $0.linea.monto > 0 } }
    private var salidas: [BancoRepository.Emparejada] { filas.filter { !$0.fueraDeLosLibros && $0.linea.monto <= 0 } }
    private var fuera: [BancoRepository.Emparejada] { filas.filter(\.fueraDeLosLibros) }
    /// Las que no cuadran al centavo y ninguna comisión lo explica.
    private var sinCuadrar: [BancoRepository.Emparejada] {
        filas.filter { $0.diferencia != 0 && $0.comision == nil }
    }

    /// Con varias cuentas en la hoja, cada línea dice de cuál es.
    private var variasCuentas: Bool { Set(filas.map(\.linea.cuentaId)).count > 1 }

    private func suma(_ f: [BancoRepository.Emparejada]) -> Centavos { f.reduce(0) { $0 + $1.linea.monto } }

    // MARK: - Estilo

    /// Opacidades del negro y no `.secondary`: la hoja es papel blanco también
    /// en un aparato en oscuro (lo mismo que `CorteHojaPDF`).
    private let tinta2 = Color.black.opacity(0.6)
    private let filete = Color.black.opacity(0.29)
    private let fileteSuave = Color.black.opacity(0.14)
    private static let anchoFecha: CGFloat = 46
    private static let anchoImporte: CGFloat = 78

    private func armar() -> ArmadoHoja {
        var h = ArmadoHoja()
        func tinta(_ v: some View) -> some View { v.foregroundStyle(.black) }
        h.poner(tinta(membrete), margen: 0)
        h.poner(Rectangle().fill(filete).frame(height: 0.75), margen: 14)
        h.poner(tinta(cifras), margen: 14)

        tabla(&h, id: "entradas",
              titulo: L.t("Entradas · ingresos y depósitos", "Money in · income and deposits"),
              filas: entradas, color: Paleta.brand,
              total: L.t("Total de entradas", "Total money in"))
        tabla(&h, id: "salidas",
              titulo: L.t("Salidas · gastos", "Money out · expenses"),
              filas: salidas, color: Paleta.negativo,
              total: L.t("Total de salidas", "Total money out"))
        tabla(&h, id: "fuera",
              titulo: L.t("Fuera de los libros", "Not in the books"),
              filas: fuera, color: tinta2,
              total: L.t("Total fuera de los libros", "Total not in the books"))

        h.poner(Text(nota).font(.system(size: 9.5)).foregroundStyle(tinta2)
            .lineSpacing(2).fixedSize(horizontal: false, vertical: true))
        h.poner(FirmasPDF(iglesia: iglesia))
        h.poner(PieInstitucionalPDF(iglesia: iglesia))
        return h
    }

    // MARK: - Membrete

    private var membrete: some View {
        HStack(alignment: .top, spacing: 14) {
            LogoMembrete()
            VStack(alignment: .leading, spacing: 4) {
                Text(L.t("Conciliación bancaria", "Bank reconciliation"))
                    .font(.system(.title, design: .serif).weight(.bold))
                Text(periodo).font(.headline).foregroundStyle(tinta2)
                Text(cuentaLegible).font(.subheadline).foregroundStyle(tinta2)
                if !iglesia.membrete.isEmpty {
                    Text(iglesia.membrete).font(.subheadline).foregroundStyle(tinta2)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }

    /// «Septiembre 2026»; con «Todos los meses», del primer día al último que
    /// trae la hoja.
    private var periodo: String {
        if let mes = filtro.mes { return Fechas.periodoLegible(mes) }
        guard let primero = filas.first?.linea.fecha, let ultimo = filas.last?.linea.fecha else {
            return L.t("Todos los meses", "All months")
        }
        return L.t("Del \(Fechas.diaLegible(primero)) al \(Fechas.diaLegible(ultimo))",
                   "\(Fechas.diaLegible(primero)) to \(Fechas.diaLegible(ultimo))")
    }

    /// «KeyBank · Checking ••1234», o «Todas las cuentas».
    private var cuentaLegible: String {
        guard let id = filtro.cuentaId, let c = BancoRepository.cuenta(id) else {
            return L.t("Todas las cuentas", "All accounts")
        }
        let banco = BancoRepository.estado().conexion(de: c)?.institucion ?? ""
        return [banco, BancoTextos.nombre(c)].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    // MARK: - Las cuatro cifras

    private var cifras: some View {
        HStack(spacing: 0) {
            celda(L.t("ENTRADAS", "MONEY IN"), Money.fmt(suma(entradas)),
                  L.plural(entradas.count, es: "línea", en: "line"), color: Paleta.brand)
            celda(L.t("SALIDAS", "MONEY OUT"), Money.fmt(abs(suma(salidas))),
                  L.plural(salidas.count, es: "línea", en: "line"), color: Paleta.negativo)
            // Lo que no cuadra al centavo sin una comisión que lo explique: es
            // lo primero que pregunta quien revisa.
            celda(L.t("SIN CUADRAR", "NOT BALANCED"),
                  sinCuadrar.isEmpty ? L.t("Ninguna", "None") : "\(sinCuadrar.count)",
                  sinCuadrar.isEmpty ? L.t("todo al centavo", "all to the cent")
                                     : L.t("por \(Money.fmt(sinCuadrar.reduce(0) { $0 + abs($1.diferencia) }))",
                                           "by \(Money.fmt(sinCuadrar.reduce(0) { $0 + abs($1.diferencia) }))"),
                  color: sinCuadrar.isEmpty ? .black : Paleta.aviso)
            // «FUERA DE LOS LIBROS» no cabía en la cuarta parte de la hoja y se
            // cortaba en «LIBR…».
            celda(L.t("FUERA DE LIBROS", "NOT IN THE BOOKS"), "\(fuera.count)",
                  Money.fmt(fuera.reduce(0) { $0 + abs($1.linea.monto) }), color: .black, ultima: true)
        }
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.black.opacity(0.3), lineWidth: 0.75))
    }

    private func celda(_ rotulo: String, _ valor: String, _ pie: String,
                       color: Color, ultima: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(rotulo).font(.system(size: 9, weight: .bold)).tracking(0.4)
                .foregroundStyle(tinta2).lineLimit(1)
            Text(valor).font(.system(size: 15, weight: .semibold)).monospacedDigit()
                .foregroundStyle(color).lineLimit(1)
            Text(pie).font(.system(size: 9.5)).foregroundStyle(tinta2).lineLimit(1)
        }
        .padding(.horizontal, 11).padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .trailing) {
            if !ultima { Rectangle().fill(Color.black.opacity(0.2)).frame(width: 0.5) }
        }
    }

    // MARK: - Las tablas

    /// Una parte de la hoja: título, cabecera (que se repite si la tabla sigue
    /// en otra página), una fila por pareja y su total. Vacía, no se pone.
    private func tabla(_ h: inout ArmadoHoja, id: String, titulo: String,
                       filas: [BancoRepository.Emparejada], color: Color, total: String) {
        guard !filas.isEmpty else { return }
        h.poner(Text(titulo).font(.system(size: 13, weight: .semibold)).foregroundStyle(.black),
                arrastra: true)
        h.cabecera(VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(L.t("FECHA", "DATE")).frame(width: Self.anchoFecha, alignment: .leading)
                Text(L.t("EN EL BANCO", "AT THE BANK")).frame(maxWidth: .infinity, alignment: .leading)
                Text(id == "fuera" ? L.t("POR QUÉ", "WHY") : L.t("EN TAMIO", "IN TAMIO"))
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(L.t("IMPORTE", "AMOUNT")).frame(width: Self.anchoImporte, alignment: .trailing)
            }
            .font(.system(size: 9, weight: .semibold)).foregroundStyle(tinta2)
            .padding(.vertical, 5)
            Rectangle().fill(filete).frame(height: 0.75)
        }, de: id, margen: 8)
        for f in filas {
            h.poner(fila(f, color: color)
                .overlay(alignment: .bottom) { Rectangle().fill(fileteSuave).frame(height: 0.5) },
                    margen: 0, tabla: id)
        }
        h.poner(HStack {
            Text(total)
            Spacer()
            // Lo de cada línea, sin signo: en «Fuera de los libros» el pago de
            // la tarjeta entra en una cuenta y sale de otra, y con signo se
            // anulaban (decía $25.99 debajo de $725.99 de líneas).
            Text(Money.fmt(filas.reduce(0) { $0 + abs($1.linea.monto) }))
                .monospacedDigit().lineLimit(1).foregroundStyle(color)
        }
        .font(.system(size: 11, weight: .semibold)).foregroundStyle(.black)
        .padding(.vertical, 6), margen: 0, tabla: id)
    }

    private func fila(_ f: BancoRepository.Emparejada, color: Color) -> some View {
        let l = f.linea
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(Fechas.diaLegibleCorto(l.fecha)).foregroundStyle(tinta2).lineLimit(1)
                .frame(width: Self.anchoFecha, alignment: .leading)

            VStack(alignment: .leading, spacing: 1) {
                Text(BancoTextos.titulo(l)).foregroundStyle(.black)
                if !BancoTextos.repiteTitulo(l) {
                    Text(l.nombre).font(.system(size: 8.5)).foregroundStyle(tinta2)
                }
                if variasCuentas, let c = f.cuenta {
                    Text(BancoTextos.etiquetaCorta(c)).font(.system(size: 8.5)).foregroundStyle(tinta2)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)

            ladoTamio(f)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)

            Text(Money.fmt(abs(l.monto))).monospacedDigit().lineLimit(1)
                .foregroundStyle(color)
                .frame(width: Self.anchoImporte, alignment: .trailing)
        }
        .font(.system(size: 10.5))
        .padding(.vertical, 5)
    }

    /// El apunte de Tamio, su diferencia si la hay y quién emparejó. En lo
    /// que está fuera de los libros, por qué.
    @ViewBuilder
    private func ladoTamio(_ f: BancoRepository.Emparejada) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            if f.linea.emparejadoTipo == "linea" {
                Text(L.t("Pago a la tarjeta: es dinero que pasa de una cuenta a otra.",
                         "Card payment: money moving from one account to another."))
                    .foregroundStyle(.black)
            } else if f.linea.ignorado {
                Text(L.t("Marcada «No es de los libros».", "Marked “Not in the books”."))
                    .foregroundStyle(.black)
            } else if let p = f.pareja {
                Text(p.titulo).foregroundStyle(.black)
                if !p.detalle.isEmpty {
                    Text(p.detalle).font(.system(size: 8.5)).foregroundStyle(tinta2)
                }
                if f.diferencia != 0 {
                    diferencia(f, p)
                }
            } else {
                Text(L.t("El apunte de Tamio ya no está en este aparato.",
                         "The Tamio record isn’t on this device anymore."))
                    .foregroundStyle(tinta2)
            }
            Text(quien(f.linea)).font(.system(size: 8.5)).foregroundStyle(tinta2)
        }
    }

    /// «En Tamio $500.00 · los $3.00 son una comisión (G-0231)», o la
    /// diferencia en naranja si nada la explica.
    @ViewBuilder
    private func diferencia(_ f: BancoRepository.Emparejada, _ p: BancoRepository.Apunte) -> some View {
        let dif = Money.fmt(abs(f.diferencia))
        let enTamio = L.t("En Tamio \(Money.fmt(abs(p.monto)))", "In Tamio \(Money.fmt(abs(p.monto)))")
        if let c = f.comision {
            let folio = c.folio.isEmpty ? "" : " (\(c.folio))"
            Text(L.t("\(enTamio) · los \(dif) son una comisión\(folio)",
                     "\(enTamio) · the \(dif) is a bank fee\(folio)"))
                .font(.system(size: 8.5)).foregroundStyle(tinta2)
        } else {
            Text(L.t("\(enTamio) · diferencia de \(dif)", "\(enTamio) · difference of \(dif)"))
                .font(.system(size: 8.5, weight: .semibold)).foregroundStyle(Paleta.aviso)
        }
    }

    /// «Emparejó Tamio» o «Emparejó Iván García, 12 sep 18:40».
    private func quien(_ l: BancoLineaFila) -> String {
        l.emparejadoPor == "auto" || l.emparejadoPor == nil
            ? L.t("Emparejó Tamio", "Matched by Tamio")
            : L.t("Emparejó \(BancoTextos.quien(l))", "Matched by \(BancoTextos.quien(l))")
    }

    // MARK: - La nota

    private var nota: String {
        L.t("Cada línea del banco va al lado del apunte de Tamio con que se emparejó. No entran lo pendiente en el banco ni lo que todavía no tiene pareja (Sin apuntar y Sin llegar): eso se ve en la bandeja del banco.",
            "Each bank line sits next to the Tamio record it was matched with. Pending bank lines and anything not matched yet (Not in Tamio, Not in bank) are not included: those are in the bank inbox.")
    }
}

/// Para abrir la previa con `.sheet(item:)`. La hoja se arma —y se mide— una
/// vez, al pulsar: lo que se ve en la previa es lo que sale en el PDF.
struct ConciliacionEnPDF: Identifiable {
    let id = UUID()
    let hoja: ConciliacionHojaPDF
}
