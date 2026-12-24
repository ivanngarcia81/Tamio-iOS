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

// MARK: - C18 · El cierre de mes

/// **El PDF del cierre, el que va a la junta** (C18): la primera hoja con lo
/// que se firma, una por cuenta con su conciliación, la iglesia entera y, al
/// final, las notas y las firmas.
///
/// **Sale solo de la foto que se guardó al cerrar** (`cierres.resumen`), no de
/// los libros de hoy: un comprobante añadido después no puede cambiar un papel
/// ya firmado, y el de la versión 1 sigue diciendo lo que decía aunque el mes
/// se haya reabierto.
///
/// Lleva su propia página y no `PaginaHoja`: cabecera corrida con la sección,
/// pie con la fecha y «Provisional» de marca de agua. El reparto sí es el de
/// `ArmadoHoja`.
@MainActor
struct HojaCierrePDF: DocumentoPaginado {
    let cierre: CierreFila
    let resumen: ResumenCierre
    let iglesia: ConfiguracionIglesia
    let hoy: String
    private let firmas: [FirmaCierrePDF]
    private let historia: [CierreViewModel.Suceso]
    /// Cada página con su sección; la primera no lleva: tiene el membrete.
    private var hojas: [(seccion: String?, bloques: [BloqueHoja])] = []

    /// Nada mientras el mes se prepara: todavía no hay qué imprimir.
    init?(_ c: CierreFila, vm: CierreViewModel = .compartido,
          iglesia: ConfiguracionIglesia = ConfiguracionIglesiaViewModel.compartido.config) {
        guard let r = c.resumen else { return nil }
        cierre = c; resumen = r; self.iglesia = iglesia; hoy = vm.hoyClave
        var f = [FirmaCierrePDF(nombre: c.cerradoPor ?? "", cargo: vm.persona(c.cerradoPorId)?.cargo ?? "",
                                clase: c.unaFirma ? L.t("Única firma", "Only signature") : L.t("Primera firma", "First signature"),
                                iso: c.cerradoEn)]
        if let q = c.firmadoPor {
            f.append(.init(nombre: q, cargo: vm.persona(c.firmadoPorId)?.cargo ?? "", clase: L.t("Segunda firma", "Second signature"), iso: c.firmadoEn))
        } else if c.estado == .porFirmar {
            let q = vm.otra(que: c.cerradoPorId)
            f.append(.init(nombre: q?.nombre ?? "", cargo: q?.cargo ?? "", clase: L.t("Segunda firma", "Second signature"), iso: nil))
        }
        firmas = f
        // De lo primero a lo último, y solo hasta la versión que se imprime.
        historia = vm.historial(c.periodo).filter { $0.version <= c.version }.reversed()

        poner(nil, primera())
        for x in r.cuentas { poner(x.rotulo, cuenta(x)) }
        poner(L.t("La iglesia entera", "The whole church"), iglesiaEntera())
        poner(L.t("Notas y firmas", "Notes and signatures"), notas())
    }

    /// «Cierre-2026-10-v1»: no cambia con el idioma y ordena bien en una carpeta.
    var nombreArchivo: String { "Cierre-\(cierre.periodo)-" + (provisional ? "provisional" : "v\(cierre.version)") }
    /// El número se pone cuando el mes tiene todas sus firmas.
    private var provisional: Bool { cierre.estado == .porFirmar }

    var numeroDePaginas: Int { hojas.count }
    func pagina(_ i: Int) -> PaginaCierrePDF {
        let mes = L.t("Cierre de \(FechasCierre.mes(cierre.periodo)) de \(cierre.periodo.prefix(4))",
                      "\(FechasCierre.Mes(cierre.periodo)) \(cierre.periodo.prefix(4)) close")
        let nombre = iglesia.nombre.trimmingCharacters(in: .whitespaces)
        return PaginaCierrePDF(encabezado: [nombre, mes].filter { !$0.isEmpty }.joined(separator: " · "),
                               seccion: hojas[i].seccion, bloques: hojas[i].bloques,
                               pie: L.t("Generado por Tamio el \(FechasCierre.largoAnio(hoy))", "Generated by Tamio on \(FechasCierre.largoAnio(hoy))"),
                               numero: i + 1, de: hojas.count, provisional: provisional)
    }

    var body: some View {
        VStack(spacing: 0) { ForEach(0..<numeroDePaginas, id: \.self) { pagina($0) } }.frame(width: PDFExport.anchoCarta)
    }

    // MARK: Armar

    private mutating func poner(_ seccion: String?, _ h: ArmadoHoja) {
        for p in h.paginas(de: PaginaCierrePDF.alto(primera: seccion == nil && hojas.isEmpty)) {
            // Lo que no cupo en la primera hoja sigue en otra con cabecera corrida.
            hojas.append((seccion ?? (hojas.isEmpty ? nil : L.t("Resumen", "Summary")), p))
        }
    }

    private var fin: String { FechasCierre.finDeMes(cierre.periodo) }
    private var mes: String { FechasCierre.mes(cierre.periodo) }

    private func armado() -> ArmadoHoja { ArmadoHoja(margen: PaginaCierrePDF.arriba, lateral: PaginaCierrePDF.lado) }

    private func titulo(_ t: String) -> some View {
        Text(t).font(.system(size: 15, weight: .semibold, design: .serif)).fixedSize(horizontal: false, vertical: true)
    }
    private func chico(_ t: String) -> some View {
        Text(t).font(.system(size: 9.75)).foregroundStyle(TintaCierre.gris).fixedSize(horizontal: false, vertical: true)
    }
    private static func parrafo(_ t: Text) -> AnyView {
        AnyView(t.font(.system(size: 10.5)).lineSpacing(2).fixedSize(horizontal: false, vertical: true))
    }

    private func tabla(_ h: inout ArmadoHoja, _ id: String, _ columnas: [FilaCierrePDF.Celda], _ filas: [[String]], total: [String]? = nil, margen: CGFloat = 5) {
        func fila(_ t: [String], _ clase: FilaCierrePDF.Clase) -> FilaCierrePDF {
            .init(celdas: columnas.indices.map { var c = columnas[$0]; c.t = t[$0]; return c }, clase: clase)
        }
        h.cabecera(fila(columnas.map(\.t), .cabecera), de: id, margen: margen)
        for f in filas { h.poner(fila(f, .normal), margen: 0, tabla: id) }
        if let total { h.poner(fila(total, .total), margen: 0, tabla: id) }
    }

    /// Un renglón de dos columnas. Con muchas líneas debajo se parte entre ellas.
    private func renglon(_ h: inout ArmadoHoja, _ t: String, _ valor: String, _ color: Color = TintaCierre.negro, fuerte: Bool = false,
                         debajo: [String] = [], margen: CGFloat = 0) {
        guard debajo.count > 4 else {
            return h.poner(RenglonCierrePDF(t: t, valor: valor, color: color, fuerte: fuerte, debajo: debajo), margen: margen)
        }
        h.poner(RenglonCierrePDF(t: t, valor: valor, color: color, fuerte: fuerte, raya: false), margen: margen, arrastra: true)
        for (i, d) in debajo.enumerated() {
            h.poner(VStack(alignment: .leading, spacing: 4) {
                Text(d).font(.system(size: 9)).foregroundStyle(TintaCierre.gris)
                if i == debajo.count - 1 { RayaCierre(TintaCierre.suave) }
            }, margen: 0)
        }
    }

    /// Verde lo que suma y rojo lo que resta, sin «+»: así va en el papel.
    private func color(_ c: Centavos) -> Color { c == 0 ? TintaCierre.negro : Money.color(ingreso: c > 0) }

    // MARK: La primera hoja

    private func primera() -> ArmadoHoja {
        let r = resumen, l = r.libros
        var h = armado()
        h.poner(membrete, margen: 0)
        h.poner(RayaCierre(TintaCierre.linea), margen: 10)
        if r.sinBanco {
            h.poner(avisoSinBanco(L.t("El saldo de cada cuenta se escribió a mano. Tamio no lo comparó con las líneas del banco.",
                                      "Each account’s balance was typed in by hand. Tamio didn’t compare it with the bank lines.")), margen: 18)
        }
        h.poner(HStack(spacing: 0) {
            cifra(L.t("Saldo al empezar", "Starting balance"), Money.saldo(l.inicio), FechasCierre.cortoAnio(cierre.periodo + "-01"))
            cifra(L.t("Ingresos", "Income"), Money.fmt(abs(l.ingresos)), L.t(mes, FechasCierre.Mes(cierre.periodo)), Paleta.brand, raya: true)
            cifra(L.t("Gastos", "Expenses"), Money.saldo(-abs(l.gastos)), L.t(mes, FechasCierre.Mes(cierre.periodo)), Paleta.negativo, raya: true)
            cifra(L.t("Saldo al terminar", "Ending balance"), Money.saldo(l.fin), FechasCierre.cortoAnio(fin), raya: true)
        }
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(TintaCierre.linea, lineWidth: 0.75)), margen: 18)

        h.poner(titulo(L.t("Las cuentas", "The accounts")), margen: 19, arrastra: true)
        var filas = r.cuentas.map { c in
            [c.rotulo, c.sinConciliar ? L.t("Sin conciliar con el banco", "Not reconciled with the bank")
                : L.t("Conciliada al \(FechasCierre.corto(c.hasta))", "Reconciled as of \(FechasCierre.corto(c.hasta))"), Money.saldo(c.saldoLibros ?? 0)]
        }
        let aMano = L.t("Escrito a mano", "Entered by hand")
        filas += cierre.aMano.map { [$0.nombre, aMano, Money.saldo($0.saldo)] }
        filas.append([L.t("Efectivo en caja", "Cash on hand"),
                      r.caja.contadoDia.map { L.t("Contado el \(FechasCierre.corto($0))", "Counted \(FechasCierre.corto($0))") } ?? "",
                      Money.saldo(r.caja.alTerminar ?? 0)])
        if otras != 0 { filas.append([L.t("Cuentas que no están conectadas", "Accounts that aren’t connected"), aMano, Money.saldo(otras)]) }
        tabla(&h, "cuentas", [.init(t: L.t("Cuenta", "Account"), ancho: 232), .init(t: L.t("Estado", "Status")),
                              .init(t: L.t("Saldo en libros", "Book balance"), ancho: 110, derecha: true)],
              filas, total: ["Total", "", Money.saldo(r.total)])

        h.poner(titulo(L.t("Las firmas", "The signatures")), margen: 19, arrastra: true)
        tabla(&h, "firmas", [.init(t: L.t("Nombre", "Name"), ancho: 138), .init(t: L.t("Cargo", "Role"), ancho: 117), .init(t: L.t("Firma", "Signature")),
                             .init(t: L.t("Fecha", "Date"), ancho: 145, derecha: true)],
              firmas.map { [$0.nombre, $0.cargo, $0.clase, $0.iso == nil ? L.t("Falta", "Missing") : FechasCierre.selloAnio($0.iso)] })
        if cierre.unaFirma {
            h.poner(Text(L.t("Una sola persona tiene acceso a Tesorería en esta iglesia. El cierre lleva una firma.",
                             "Only one person has access to Treasury in this church. The close has one signature."))
                .font(.system(size: 9.75, weight: .medium)).fixedSize(horizontal: false, vertical: true), margen: 18)
        }

        let avisos = avisosAlCerrar
        if !avisos.isEmpty {
            h.poner(titulo(L.t("Avisos al cerrar", "Notices at closing")), margen: 19, arrastra: true)
            for a in avisos { renglon(&h, a.0, a.1.map(Money.fmt) ?? "") }
        }
        return h
    }

    private var membrete: some View {
        HStack(alignment: .top, spacing: 14) {
            LogoMembrete(alto: 45)
            VStack(alignment: .leading, spacing: 3) {
                Text(L.t("Cierre de mes", "Month-end close")).font(.system(size: 22.5, weight: .semibold, design: .serif))
                Text(FechasCierre.mesAnio(cierre.periodo)).font(.system(size: 12.75, weight: .semibold))
                if !iglesia.membrete.isEmpty { chico(iglesia.membrete) }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 3) {
                if provisional {
                    Text(L.t("Provisional: falta la segunda firma", "Provisional: second signature missing")).foregroundStyle(Paleta.aviso)
                } else {
                    let dia = FechasCierre.largoAnio(FechasCierre.dia(cierre.completoEn ?? ""))
                    Text(L.t("Cerrado el \(dia)", "Closed on \(dia)")).foregroundStyle(Paleta.brand)
                    Text(L.t("Versión \(cierre.version)", "Version \(cierre.version)")).fontWeight(.regular).foregroundStyle(TintaCierre.gris)
                    // El papel de una versión que ya no vale tiene que decirlo.
                    if cierre.estado == .reabierto, let en = cierre.reabiertoEn {
                        let dia = FechasCierre.largoAnio(FechasCierre.dia(en))
                        Text(L.t("Reabierto el \(dia)", "Reopened on \(dia)")).foregroundStyle(Paleta.aviso)
                    }
                }
            }
            .font(.system(size: 9.75, weight: .semibold)).padding(.top, 2).fixedSize()
        }
    }

    private func cifra(_ t: String, _ valor: String, _ debajo: String, _ color: Color = TintaCierre.negro, raya: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(t).font(.system(size: 9)).foregroundStyle(TintaCierre.gris)
            Text(valor).font(.system(size: 15, weight: .bold)).monospacedDigit().foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.5)
            Text(debajo).font(.system(size: 9)).foregroundStyle(TintaCierre.gris)
        }
        .padding(.horizontal, 10.5).padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .leading) { if raya { Rectangle().fill(TintaCierre.suave).frame(width: 0.75) } }
    }

    private func avisoSinBanco(_ detalle: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L.t("Sin conciliar con el banco", "Not reconciled with the bank")).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(Paleta.aviso)
            Text(detalle).font(.system(size: 9.75)).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 10.5).padding(.vertical, 9).frame(maxWidth: .infinity, alignment: .leading)
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Paleta.aviso, lineWidth: 0.75))
    }

    /// Lo que no es de ninguna cuenta con nombre.
    private var otras: Centavos { resumen.cuentasFuera - cierre.aMano.reduce(0) { $0 + $1.saldo } }

    private var avisosAlCerrar: [(String, Centavos?)] {
        resumen.avisos.filter { $0.cuantos > 0 }.flatMap { a -> [(String, Centavos?)] in
            switch a.aviso {
            case "sin_comprobante":
                guard let g = a.renglones, !g.isEmpty else { return [(TextosCierre.sinComprobante(a.cuantos), nil)] }
                return g.map { g in
                    let nombre = g.nombre == g.nombre.lowercased() ? Catalogos.etiquetaDeCategoria(g.nombre) : g.nombre
                    return (L.t("Gasto sin comprobante: \(nombre), \(FechasCierre.corto(g.dia))",
                                "Expense without receipt: \(nombre), \(FechasCierre.corto(g.dia))"), g.monto)
                }
            case "partida_vieja":
                let v = resumen.cuentas.flatMap(\.partidas).filter { $0.dias > 90 }
                guard v.count <= 15 else { return [(TextosCierre.viejas(v.count, resumen, hace: true), v.reduce(0) { $0 + abs($1.monto) })] }
                return v.map { p in
                    let t = TextosCierre.esCheque(p) ? TextosCierre.medio(p) : TextosCierre.titulo(p)
                    return (L.t("\(t), de hace más de 90 días", "\(t), over 90 days old"), abs(p.monto))
                }
            default: return [(TextosCierre.cortes(a), nil)]
            }
        }
    }

    // MARK: Una hoja por cuenta

    private func cuenta(_ c: ResumenCierre.Cuenta) -> ArmadoHoja {
        var h = armado()
        let s = c.signo
        // «Conciliación de la cuenta de cheques ••4821»; con el nombre que traiga
        // el banco («Business Checking»), sin artículo.
        let conArticulo = ["Cuenta", "Tarjeta"].contains { c.nombre.hasPrefix($0) }
        let nombre = conArticulo ? "la " + c.rotulo.prefix(1).lowercased() + c.rotulo.dropFirst() : c.rotulo
        h.poner(titulo(c.sinConciliar ? c.rotulo : L.t("Conciliación de \(nombre)", "\(c.rotulo) reconciliation")), margen: 0)
        h.poner(chico([c.institucion ?? "", L.t("estado de cuenta al \(FechasCierre.largoAnio(c.hasta))", "statement as of \(FechasCierre.largoAnio(c.hasta))")]
            .filter { !$0.isEmpty }.joined(separator: " · ")), margen: 4)
        if c.sinConciliar {
            h.poner(avisoSinBanco(L.t("El saldo de esta cuenta se escribió a mano. Tamio no lo comparó con las líneas del banco.",
                                      "This account’s balance was typed in by hand. Tamio didn’t compare it with the bank lines.")), margen: 18)
            renglon(&h, L.t("Saldo en libros", "Book balance"), Money.saldo((c.saldoLibros ?? 0) * s), fuerte: true, margen: 12)
            return h
        }

        let corte = FechasCierre.corto(c.hasta)
        if c.esTarjeta {
            let antes = FechasCierre.largo(FechasCierre.texto(FechasCierre.fecha(c.desde).addingTimeInterval(-86_400)))
            renglon(&h, L.t("Se debía al \(antes)", "Owed on \(antes)"), Money.saldo((c.saldoInicial ?? 0) * s), margen: 16)
            renglon(&h, L.t("Compras", "Purchases"), Money.saldo(-c.salidas))
            renglon(&h, L.t("Pagos", "Payments"), Money.saldo(-c.entradas))
            renglon(&h, L.t("Se debe al corte (\(corte))", "Owed at statement date (\(corte))"), Money.saldo((c.saldoFinal ?? 0) * s), fuerte: true)
        } else {
            renglon(&h, L.t("Saldo inicial del estado de cuenta", "Statement starting balance"), Money.saldo(c.saldoInicial ?? 0), margen: 16)
            renglon(&h, L.t("Entradas", "Money in"), Money.saldo(c.entradas), color(c.entradas))
            renglon(&h, L.t("Salidas", "Money out"), Money.saldo(c.salidas), color(c.salidas))
            renglon(&h, L.t("Saldo final del estado de cuenta (\(corte))", "Statement ending balance (\(corte))"), Money.saldo(c.saldoFinal ?? 0), fuerte: true)
        }

        // Del banco a los libros. En la tarjeta todo va como lo que se debe, y
        // sin color: ahí más no es mejor.
        func ajuste(_ t: String, _ monto: Centavos, _ debajo: [String] = []) {
            renglon(&h, t, Money.saldo(monto * s), c.esTarjeta ? TintaCierre.negro : color(monto), debajo: debajo)
        }
        let p = c.hastaFinDeMes
        if !p.isEmpty {
            let de = FechasCierre.diaSiguiente(c.hasta), suma = p.reduce(0) { $0 + $1.monto }
            let rango = L.t("\(Int(de.suffix(2)) ?? 0) al \(FechasCierre.largo(fin))", "\(FechasCierre.largo(de)) to \(Int(fin.suffix(2)) ?? 0)")
            ajuste(c.esTarjeta && p.allSatisfy { $0.monto < 0 } ? L.t("Compras del \(rango)", "Purchases from \(rango)")
                   : L.t("Movimientos del \(rango)", "Activity from \(rango)"), suma,
                   p.map { x in
                       let q = x.quien.isEmpty ? TextosCierre.titulo(x) : x.quien
                       return "\(q), \(FechasCierre.corto(x.dia))" + (p.count > 1 ? " · " + Money.saldo(x.monto * s) : "")
                   })
        }
        for g in GrupoPartidas.de(c.pendientes) { ajuste(g.titulo, g.suma) }
        if c.anotadasTotal != 0 {
            ajuste(L.t("Diferencias anotadas", "Noted differences"), c.anotadasTotal, c.anotadas.map { a in
                let t = Money.fmt(abs(a.enTamio)), b = Money.fmt(abs(a.enBanco))
                let cual = [a.quien ?? "", a.dia.map(FechasCierre.corto) ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")
                return (cual.isEmpty ? "" : cual + ": ") + L.t("\(t) en Tamio, \(b) en el banco", "\(t) in Tamio, \(b) at the bank")
            })
        }
        renglon(&h, c.esTarjeta ? L.t("Se debe al \(FechasCierre.largo(fin))", "Owed as of \(FechasCierre.largo(fin))") : L.t("Saldo en libros", "Book balance"),
                Money.saldo((c.saldoLibros ?? 0) * s), fuerte: true)

        h.poner(titulo(L.t("Partidas pendientes al \(FechasCierre.largo(fin))", "Outstanding items as of \(FechasCierre.largo(fin))")), margen: 20, arrastra: true)
        if c.pendientes.isEmpty {
            h.poner(Text(L.t("Ninguna.", "None.")).font(.system(size: 9.75)), margen: 6)
        } else {
            tabla(&h, "partidas", [.init(t: L.t("Fecha", "Date"), ancho: 75), .init(t: L.t("Partida", "Item")), .init(t: L.t("Folio", "Folio"), ancho: 55),
                                   .init(t: L.t("Días", "Days"), ancho: 30), .init(t: L.t("Monto", "Amount"), ancho: 95, derecha: true)],
                  GrupoPartidas.de(c.pendientes).flatMap { g in
                      g.partidas.sorted { ($0.dia, $0.uid) < ($1.dia, $1.uid) }.map { x in
                          let t = TextosCierre.titulo(x)
                          return [FechasCierre.cortoAnio(x.dia),
                                  x.clase == "deposito" ? L.t("Depósito en tránsito: \(t.prefix(1).lowercased() + t.dropFirst())", "Deposit in transit: \(t)") : t,
                                  // El depósito no lleva folio: lleva la referencia que dio el banco.
                                  x.clase == "deposito" ? x.quien : x.folio, "\(x.dias)", Money.saldo(x.monto * s)]
                      }
                  })
        }
        if !c.esTarjeta && c.conciliada && c.anotadas.isEmpty {
            h.poner(Text(L.t("Ninguna línea del banco de este periodo quedó sin apuntar o sin explicar.",
                             "No bank line in this period was left unrecorded or unexplained.")).font(.system(size: 9.75)), margen: 18)
        }
        return h
    }

    // MARK: La iglesia entera

    private func iglesiaEntera() -> ArmadoHoja {
        let r = resumen, l = r.libros
        var h = armado()
        h.poner(titulo(L.t("La iglesia entera", "The whole church")), margen: 0)
        h.poner(chico(L.t("Al \(FechasCierre.largoAnio(fin))", "As of \(FechasCierre.largoAnio(fin))")), margen: 4)

        let hay = r.cuentas.map { ($0.rotulo + ($0.esTarjeta ? L.t(", lo que se debe", ", what’s owed") : ""), $0.saldoLibros ?? 0) }
            + cierre.aMano.map { ($0.nombre, $0.saldo) }
            + [(L.t("Efectivo en caja", "Cash on hand"), r.caja.alTerminar ?? 0),
               (L.t("Cuentas que no están conectadas", "Accounts that aren’t connected"), otras)]
        h.poner(HStack(alignment: .top, spacing: 24) {
            VStack(alignment: .leading, spacing: 0) {
                Text(L.t("Lo que hay", "What there is")).font(.system(size: 9.75, weight: .semibold)).foregroundStyle(TintaCierre.gris)
                ForEach(hay.indices, id: \.self) { RenglonCierrePDF(t: hay[$0].0, valor: Money.saldo(hay[$0].1)) }
                RenglonCierrePDF(t: "Total", valor: Money.saldo(r.total), fuerte: true)
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(L.t("Lo que dicen los libros", "What the books say")).font(.system(size: 9.75, weight: .semibold)).foregroundStyle(TintaCierre.gris)
                RenglonCierrePDF(t: L.t("Saldo al empezar \(mes)", "Balance at the start of \(mes)"), valor: Money.saldo(l.inicio))
                RenglonCierrePDF(t: L.t("Ingresos", "Income"), valor: Money.fmt(abs(l.ingresos)), color: Paleta.brand)
                RenglonCierrePDF(t: L.t("Gastos", "Expenses"), valor: Money.saldo(-abs(l.gastos)), color: Paleta.negativo)
                RenglonCierrePDF(t: L.t("Saldo al \(FechasCierre.largo(fin))", "Balance as of \(FechasCierre.largo(fin))"), valor: Money.saldo(l.fin), fuerte: true)
            }
        }, margen: 18)
        renglon(&h, L.t("Sin explicar", "Unexplained"), Money.saldo(r.sinExplicar), r.sinExplicar == 0 ? Paleta.brand : Paleta.aviso, fuerte: true, margen: 18)

        h.poner(titulo(L.t("Efectivo en caja", "Cash on hand")), margen: 20, arrastra: true)
        if let e = r.caja.esperado {
            renglon(&h, L.t("Lo que dice Tamio al \(FechasCierre.largo(fin))", "What Tamio says as of \(FechasCierre.largo(fin))"), Money.saldo(e))
        }
        renglon(&h, L.t("Lo que se contó", "What was counted"), Money.saldo(r.caja.alTerminar ?? 0), debajo: r.caja.contadoDia.map { [FechasCierre.largoAnio($0)] } ?? [])
        if let d = r.caja.diferencia { renglon(&h, L.t("Diferencia", "Difference"), Money.saldo(d), d == 0 ? TintaCierre.negro : Paleta.aviso, fuerte: true) }

        if let f = r.fondos, f.count > 1 {
            h.poner(titulo(L.t("Saldos por fondo", "Fund balances")), margen: 20, arrastra: true)
            tabla(&h, "fondos", [.init(t: L.t("Fondo", "Fund"), ancho: 232), .init(t: L.t("Tipo", "Type")),
                                 .init(t: L.t("Saldo", "Balance"), ancho: 110, derecha: true)],
                  f.map { [$0.nombre.isEmpty ? FondosViewModel.compartido.general : $0.nombre,
                           $0.restringido ? L.t("Restringido", "Restricted") : L.t("Libre", "Unrestricted"), Money.saldo($0.saldo)] },
                  total: [L.t("Total de los fondos", "Fund total"), "", Money.saldo(f.reduce(0) { $0 + $1.saldo })])
        }
        return h
    }

    // MARK: Notas y firmas

    private func notas() -> ArmadoHoja {
        let r = resumen
        var h = armado()
        if !cierre.nota.isEmpty {
            h.poner(titulo(L.t("Notas", "Notes")), margen: 0, arrastra: true)
            h.texto(cierre.nota, margen: 6, interlineado: 3, estilo: Self.parrafo)
            h.poner(chico(L.t("\(cierre.cerradoPor ?? ""), al cerrar", "\(cierre.cerradoPor ?? ""), at closing")), margen: 5)
        }

        h.poner(titulo(L.t("Motivos", "Reasons")), margen: 20, arrastra: true)
        let caja = r.caja.diferencia ?? 0
        if r.sinExplicar == 0 && caja == 0 {
            h.poner(Self.parrafo(Text(L.t("Ninguno: la iglesia entera cuadra y el efectivo también.",
                                          "None: the whole church balances, and so does the cash."))), margen: 6)
        }
        if r.sinExplicar != 0 {
            h.texto(cierre.sinExplicarMotivo.isEmpty ? L.t("Viene de un cierre anterior.", "Carried over from an earlier close.") : cierre.sinExplicarMotivo,
                    margen: 6, interlineado: 3, estilo: Self.parrafo)
            h.poner(chico(L.t("Sin explicar: \(Money.saldo(r.sinExplicar))", "Unexplained: \(Money.saldo(r.sinExplicar))")), margen: 5)
        }
        if caja != 0 {
            h.texto(cierre.efectivoNota, margen: r.sinExplicar == 0 ? 6 : 12, interlineado: 3, estilo: Self.parrafo)
            h.poner(chico(caja < 0 ? L.t("Efectivo en caja: faltan \(Money.fmt(-caja))", "Cash on hand: \(Money.fmt(-caja)) short")
                          : L.t("Efectivo en caja: sobran \(Money.fmt(caja))", "Cash on hand: \(Money.fmt(caja)) over")), margen: 5)
        }

        h.poner(titulo(L.t("Firmas", "Signatures")), margen: 20, arrastra: true)
        let dia = FechasCierre.largoAnio(FechasCierre.dia(cierre.cerradoEn ?? "")), Mes = FechasCierre.Mes(cierre.periodo)
        h.poner(Self.parrafo(Text(L.t("Quien firma revisó este resumen. \(Mes) quedó bloqueado el \(dia).",
                                      "Those who sign reviewed this summary. \(Mes) was locked on \(dia)."))), margen: 6, arrastra: true)
        let f = firmas
        h.poner(HStack(alignment: .top, spacing: 36) {
            ForEach(f.indices, id: \.self) { i in
                VStack(alignment: .leading, spacing: 4) {
                    RayaCierre(TintaCierre.negro)
                    Text(f[i].nombre).font(.system(size: 10.5, weight: .semibold))
                    if !f[i].cargo.isEmpty { chico(f[i].cargo) }
                    Text(f[i].clase).font(.system(size: 9.75, weight: .medium))
                    chico(f[i].iso == nil ? L.t("Falta", "Missing") : FechasCierre.selloAnio(f[i].iso, largo: true))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if f.count == 1 { Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
        }.padding(.top, 58), margen: 0)

        if !historia.isEmpty {
            h.poner(titulo(L.t("Historial", "History")), margen: 20, arrastra: true)
            for x in historia { renglon(&h, x.titulo, FechasCierre.selloAnio(x.iso), debajo: x.texto.map { [$0] } ?? []) }
        }
        if !r.sinBanco {
            h.poner(chico(L.t("Anexo: «Conciliación bancaria», con cada línea del banco y su pareja en Tamio.",
                              "Attachment: “Bank reconciliation”, with each bank line and its match in Tamio.")), margen: 18)
        }
        return h
    }
}

struct FirmaCierrePDF {
    var nombre: String
    var cargo: String
    var clase: String
    /// Vacía: falta.
    var iso: String?
}

/// La tinta del papel, fija: la hoja es blanca también en un aparato en oscuro.
enum TintaCierre {
    static let negro = Color(red: 0x1C / 255, green: 0x1C / 255, blue: 0x1F / 255)
    static let gris = Color(red: 0x5F / 255, green: 0x60 / 255, blue: 0x62 / 255)
    static let linea = Color(red: 0xC9 / 255, green: 0xCA / 255, blue: 0xCC / 255)
    static let suave = Color(red: 0xE2 / 255, green: 0xE2 / 255, blue: 0xE5 / 255)
}

private struct RayaCierre: View {
    let color: Color
    init(_ c: Color) { color = c }
    var body: some View { Rectangle().fill(color).frame(height: 0.75) }
}

private struct RenglonCierrePDF: View {
    let t: String
    let valor: String
    var color: Color = TintaCierre.negro
    var fuerte = false
    var debajo: [String] = []
    var raya = true

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(t).fontWeight(fuerte ? .semibold : .regular)
                    ForEach(debajo.indices, id: \.self) { Text(debajo[$0]).font(.system(size: 9)).foregroundStyle(TintaCierre.gris) }
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Text(valor).fontWeight(fuerte ? .semibold : .medium).monospacedDigit().foregroundStyle(color).fixedSize()
            }
            .font(.system(size: 10.5)).foregroundStyle(TintaCierre.negro)
            .padding(.vertical, 6.5)
            if raya { RayaCierre(fuerte ? TintaCierre.linea : TintaCierre.suave) }
        }
    }
}

struct FilaCierrePDF: View {
    struct Celda { var t: String; var ancho: CGFloat? = nil; var derecha = false }
    enum Clase { case cabecera, normal, total }
    let celdas: [Celda]
    var clase = Clase.normal

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                ForEach(celdas.indices, id: \.self) { i in
                    let c = celdas[i], lado: Alignment = c.derecha ? .trailing : .leading
                    Text(c.t).monospacedDigit().multilineTextAlignment(c.derecha ? .trailing : .leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(width: c.ancho, alignment: lado)
                        .frame(maxWidth: c.ancho == nil ? .infinity : nil, alignment: lado)
                }
            }
            .font(.system(size: clase == .cabecera ? 9 : 9.75, weight: clase == .normal ? .regular : .semibold))
            .foregroundStyle(clase == .cabecera ? TintaCierre.gris : TintaCierre.negro)
            .padding(.vertical, clase == .cabecera ? 5 : 6)
            RayaCierre(clase == .cabecera ? TintaCierre.linea : TintaCierre.suave)
        }
    }
}

/// Una página del cierre, a tamaño carta exacto (ver `PaginaHoja`).
struct PaginaCierrePDF: View {
    static let arriba: CGFloat = 42
    static let lado: CGFloat = 45
    /// Donde empieza el contenido cuando hay cabecera corrida, y la raya del pie.
    static let conCabecera: CGFloat = 84
    static let pieEn: CGFloat = 739.5
    static func alto(primera: Bool) -> CGFloat { pieEn - ArmadoHoja.aireAntesDelPie - (primera ? arriba : conCabecera) }

    let encabezado: String
    let seccion: String?
    let bloques: [BloqueHoja]
    let pie: String
    let numero: Int
    let de: Int
    let provisional: Bool

    var body: some View {
        let util = PDFExport.anchoCarta - 2 * Self.lado
        ZStack(alignment: .topLeading) {
            Color.white
            if let seccion {
                VStack(spacing: 8) {
                    HStack(spacing: 12) {
                        Text(encabezado).fontWeight(.semibold)
                        Spacer(minLength: 0)
                        Text(seccion).foregroundStyle(TintaCierre.gris)
                    }
                    .lineLimit(1)
                    RayaCierre(TintaCierre.linea)
                }
                .frame(width: util).offset(x: Self.lado, y: Self.arriba)
            }
            VStack(alignment: .leading, spacing: 0) {
                ForEach(bloques.indices, id: \.self) { j in
                    bloques[j].vista.frame(width: util, alignment: .leading).padding(.top, j == 0 ? 0 : bloques[j].margen)
                }
            }
            .offset(x: Self.lado, y: seccion == nil ? Self.arriba : Self.conCabecera)
            VStack(spacing: 9) {
                RayaCierre(TintaCierre.linea)
                HStack {
                    Text(pie)
                    Spacer(minLength: 0)
                    Text(L.t("Página \(numero) de \(de)", "Page \(numero) of \(de)"))
                }
                .font(.system(size: 9)).foregroundStyle(TintaCierre.gris)
            }
            .frame(width: util).offset(x: Self.lado, y: Self.pieEn)
            if provisional {
                Text(L.t("Provisional", "Provisional"))
                    .font(.system(size: 99, weight: .bold, design: .serif)).foregroundStyle(Paleta.aviso.opacity(0.13))
                    .fixedSize().rotationEffect(.degrees(-32))
                    .frame(width: PDFExport.anchoCarta, height: PDFExport.altoCarta)
                    .accessibilityHidden(true)
            }
        }
        .font(.system(size: 9.75)).foregroundStyle(TintaCierre.negro)
        .frame(width: PDFExport.anchoCarta, height: PDFExport.altoCarta, alignment: .topLeading)
        .clipped()
        .environment(\.colorScheme, .light)
        .dynamicTypeSize(.large)
    }
}
