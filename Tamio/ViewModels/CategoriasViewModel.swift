import Foundation
import Observation

/// Estado de Ajustes → Categorías, compartido por iPhone e iPad.
///
/// Es un singleton por la misma razón que el de la iglesia: las categorías que
/// se crean aquí las tienen que ver los formularios de alta, los filtros y los
/// reportes. Si cada pantalla cargara las suyas, crear una categoría en Ajustes
/// no aparecería en "Nuevo gasto" hasta relanzar la app.
///
/// Además es quien alimenta `Catalogos.personalizadas`, que es de donde salen
/// las opciones de los `Picker`. Ese empujón se hace en un solo sitio, aquí, y
/// no en cada pantalla: un catálogo que cada vista rellena a su manera es
/// exactamente el problema que `Catalogos` nació para resolver.
@Observable
final class CategoriasViewModel {

    static let compartido = CategoriasViewModel()

    private(set) var personalizadas: [CategoriaCustom] = []
    /// Cuántos movimientos usan cada categoría, por *cubo*: `clave:diezmo`
    /// para las de fábrica, `custom:<id>` para las de la iglesia.
    ///
    /// **Se cuenta, no se escribe.** Ajustes enseñaba números a mano —"Diezmo:
    /// 9 movimientos", "Ofrenda: 4"— que no salían de ningún sitio y que además
    /// no coincidían entre el iPhone y el iPad. Un número inventado en una
    /// pantalla de contabilidad se lo cree quien lo lee.
    private(set) var conteos: [String: Int] = [:]
    /// Categorías que aparecen en movimientos ya capturados y no están ni en
    /// el catálogo ni entre las de la iglesia: la semilla trae "Fondo de
    /// construcción", y una iglesia que venga de la app web puede traer las
    /// suyas. Se enseñan aparte para que la suma de la pantalla cuadre con los
    /// movimientos que hay; si no, esos quedan contados en ninguna fila.
    private(set) var sueltas: [String: [String: Int]] = [:]
    private(set) var cargadas = false

    private let repo = repositorioCategorias()

    private init() {}

    // MARK: - Lectura

    @MainActor
    func cargar() async {
        personalizadas = (try? await repo.lista()) ?? []
        Catalogos.personalizadas = personalizadas
        await recontar()
        cargadas = true
    }

    /// Las de una pestaña, de fábrica primero y las de la iglesia después, cada
    /// una con su color y su cuenta. Es lo único que necesita la pantalla.
    struct FilaCategoria: Identifiable {
        let id: String
        let nombre: String
        let clave: CategoriaClave?
        let colorHex: String?
        let movimientos: Int
        /// Las integradas no se pueden borrar ni renombrar: son el vocabulario
        /// común, y cambiarlo aquí dejaría los reportes de dos iglesias sin
        /// comparar.
        let deFabrica: Bool
        /// La categoría de la iglesia, cuando la fila es suya.
        let custom: CategoriaCustom?
        /// Está en movimientos pero en ningún catálogo. No se puede borrar
        /// —borrar qué— ni renombrar, pero tiene que verse.
        var huerfana = false
    }

    func filas(_ tipo: TipoMovimiento) -> [FilaCategoria] {
        let fabrica = Catalogos.catalogo(tipo).map { c in
            FilaCategoria(id: "fabrica-\(c.clave.rawValue)",
                          nombre: c.etiqueta,
                          clave: c.clave,
                          colorHex: nil,
                          movimientos: conteos["\(clave(tipo)):clave:\(c.clave.rawValue)"] ?? 0,
                          deFabrica: true,
                          custom: nil)
        }
        let propias = personalizadas
            .filter { $0.tipo == tipo }
            .sorted { $0.nombre.localizedCaseInsensitiveCompare($1.nombre) == .orderedAscending }
            .map { c in
                FilaCategoria(id: c.id,
                              nombre: c.nombre,
                              clave: nil,
                              colorHex: c.color,
                              movimientos: conteos["\(clave(tipo)):custom:\(c.id)"] ?? 0,
                              deFabrica: false,
                              custom: c)
            }
        let huerfanas = (sueltas[clave(tipo)] ?? [:])
            .sorted { $0.key < $1.key }
            .map { etiqueta, n in
                FilaCategoria(id: "huerfana-\(etiqueta)",
                              nombre: etiqueta,
                              clave: nil,
                              colorHex: nil,
                              movimientos: n,
                              deFabrica: false,
                              custom: nil,
                              huerfana: true)
            }
        return fabrica + propias + huerfanas
    }

    private func clave(_ tipo: TipoMovimiento) -> String {
        tipo == .ingreso ? "ingreso" : "gasto"
    }

    // MARK: - Escritura

    @MainActor
    func crear(nombre: String, tipo: TipoMovimiento) async {
        let limpio = nombre.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !limpio.isEmpty, !existe(limpio, tipo: tipo) else { return }
        // El color se reparte en orden por la paleta en vez de sortearse: dos
        // categorías creadas seguidas con el mismo color se distinguen peor que
        // dos con colores contiguos, y un color al azar puede repetir el de la
        // de al lado.
        let color = CategoriaCustom.paleta[personalizadas.count % CategoriaCustom.paleta.count]
        let nueva = CategoriaCustom(tipo: tipo, nombre: limpio, color: color)
        try? await repo.crear(nueva)
        await cargar()
    }

    @MainActor
    func renombrar(_ c: CategoriaCustom, a nombre: String) async {
        let limpio = nombre.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !limpio.isEmpty, limpio != c.nombre, !existe(limpio, tipo: c.tipo) else { return }
        var copia = c
        copia.nombre = limpio
        try? await repo.actualizar(copia)
        await cargar()
    }

    @MainActor
    func eliminar(_ c: CategoriaCustom) async {
        try? await repo.eliminar(id: c.id)
        await cargar()
    }

    /// Ya existe con ese nombre, sea de fábrica o de la iglesia. Se compara
    /// normalizado: "cafeteria" y "Cafetería" serían dos filas y un mismo gasto
    /// repartido entre las dos.
    func existe(_ nombre: String, tipo: TipoMovimiento) -> Bool {
        let n = Catalogos.normalizar(nombre)
        return Catalogos.categorias(tipo).contains { Catalogos.normalizar($0) == n }
    }

    // MARK: - Conteo

    @MainActor
    private func recontar() async {
        let repoMov = repositorioMovimientos()
        var tabla: [String: Int] = [:]
        var perdidas: [String: [String: Int]] = [:]
        for tipo in [TipoMovimiento.ingreso, .gasto] {
            let movs = (try? await repoMov.lista(tipo: tipo)) ?? []
            for m in movs {
                let c = cubo(de: m.categoria)
                tabla["\(clave(tipo)):\(c)", default: 0] += 1
                if c.hasPrefix("suelta:") {
                    perdidas[clave(tipo), default: [:]][m.categoria, default: 0] += 1
                }
            }
        }
        conteos = tabla
        sueltas = perdidas
    }

    /// A qué fila de la pantalla pertenece una categoría guardada.
    ///
    /// No basta con comparar el texto. `Movimiento.categoria` guarda la
    /// etiqueta ya resuelta por `L.t`, así que un gasto capturado con la app en
    /// inglés dice "Tithe" y en español no coincidiría con "Diezmo": la fila
    /// saldría en cero y el movimiento no se contaría en ninguna parte. Para
    /// eso está `Catalogos.clave`, que reconoce las dos formas.
    ///
    /// **Las de la iglesia se miran primero.** Una llamada "Ofrenda de cumpleaños"
    /// se parece bastante a "Ofrenda" como para que la búsqueda por raíces la
    /// reclamara, y entonces sus movimientos se contarían en la integrada y su
    /// propia fila diría cero.
    private func cubo(de etiqueta: String) -> String {
        let n = Catalogos.normalizar(etiqueta)
        if let propia = personalizadas.first(where: { Catalogos.normalizar($0.nombre) == n }) {
            return "custom:\(propia.id)"
        }
        if let clave = Catalogos.clave(deEtiqueta: etiqueta) {
            return "clave:\(clave.rawValue)"
        }
        return "suelta:\(n)"
    }
}

// MARK: - Fondos

/// **Lo que hizo un fondo en un periodo.** `fondo` nil es el Fondo general.
/// Las cuatro cifras cuadran siempre: anterior + entradas − salidas ±
/// traspasos = final (diseño, F5 nota 2).
struct SaldoFondo: Identifiable, Equatable {
    let fondo: Fondo?
    var id: String { fondo?.id ?? "" }
    /// Al empezar el periodo: su apertura más todo lo aprobado antes.
    var anterior: Centavos = 0
    var entradas: Centavos = 0
    var salidas: Centavos = 0
    /// El neto de los traspasos, con su signo: + si entró, − si salió.
    var traspasos: Centavos = 0
    var final: Centavos { anterior + entradas - salidas + traspasos }
    var restringidoEnNegativo: Bool { (fondo?.restringido ?? false) && final < 0 }
}

/// **El reporte «Saldos por fondo»** (F8): por fondo, lo que tenía al empezar
/// el periodo, lo que entró, salió y se traspasó, y el saldo final. La suma de
/// los finales es el «Saldo de tesorería» del Estado financiero del periodo.
struct ReporteFondos {
    /// «Octubre 2026» · «2026».
    let periodo: String
    let anual: Bool
    let desde: Date
    /// El General primero. Un archivado sale solo si tuvo saldo o movimiento.
    let saldos: [SaldoFondo]
    let traspasos: [TraspasoFondo]
    /// Movimientos del periodo que esperan visto bueno y no cuentan.
    let pendientes: Int

    var anterior: Centavos { saldos.reduce(0) { $0 + $1.anterior } }
    var entradas: Centavos { saldos.reduce(0) { $0 + $1.entradas } }
    var salidas: Centavos { saldos.reduce(0) { $0 + $1.salidas } }
    var final: Centavos { saldos.reduce(0) { $0 + $1.final } }
    var restringidos: [SaldoFondo] { saldos.filter { $0.fondo?.restringido ?? false } }
    var traspasado: Centavos { traspasos.reduce(0) { $0 + $1.monto } }
}

/// Una fila de la lista de un fondo (F5): un movimiento, o un traspaso que
/// entra o sale. El traspaso tiene su propia forma porque no es ingreso ni gasto.
enum RenglonFondo: Identifiable {
    case movimiento(Movimiento)
    case traspaso(TraspasoFondo, entra: Bool)

    var id: String {
        switch self {
        case .movimiento(let m): return "m:" + m.id
        case .traspaso(let t, _): return "t:" + t.id
        }
    }
    var fecha: Date {
        switch self {
        case .movimiento(let m): return m.fecha
        case .traspaso(let t, _): return t.fecha
        }
    }
    /// Con su signo, como en las cuatro cifras: + entra al fondo, − sale.
    var monto: Centavos {
        switch self {
        case .movimiento(let m): return m.tipo == .ingreso ? m.monto : -m.monto
        case .traspaso(let t, let entra): return entra ? t.monto : -t.monto
        }
    }
}

/// **Los saldos de los fondos.** Puro: lo prueban las unitarias sin base.
enum CalculadoraFondos {

    /// Un saldo por fondo, el General primero.
    ///
    /// - **Solo cuenta lo aprobado**, como Reportes: así la suma de los finales
    ///   es siempre el «Saldo de tesorería» del Estado financiero.
    /// - **La apertura del General no se guarda**: es la de la iglesia menos
    ///   las de los demás fondos, archivados incluidos.
    /// - **Un movimiento o un traspaso que apunta a un fondo que este aparato no
    ///   conoce cuenta en el General**, para que el total cuadre igual (pasa un
    ///   momento, mientras el fondo nuevo baja).
    /// - El periodo es `[desde, hasta)`. Sin `desde`, todo lo anterior a `hasta`.
    static func saldos(fondos: [Fondo], movimientos: [Movimiento], traspasos: [TraspasoFondo],
                       aperturaIglesia: Centavos, desde: Date? = nil, hasta: Date) -> [SaldoFondo] {
        let conocidos = Set(fondos.map(\.id))
        func llave(_ id: String?) -> String {
            guard let id, conocidos.contains(id) else { return "" }
            return id
        }

        var porFondo: [String: SaldoFondo] = ["": SaldoFondo(fondo: nil)]
        for f in fondos { porFondo[f.id] = SaldoFondo(fondo: f, anterior: f.saldoInicial) }
        porFondo[""]?.anterior = aperturaIglesia - fondos.reduce(0) { $0 + $1.saldoInicial }

        func antes(_ fecha: Date) -> Bool { desde.map { fecha < $0 } ?? false }

        for m in movimientos where m.estadoRevision == .aprobado && m.fecha < hasta {
            let k = llave(m.fondo)
            let signo: Centavos = m.tipo == .ingreso ? 1 : -1
            if antes(m.fecha) {
                porFondo[k]?.anterior += signo * m.monto
            } else if m.tipo == .ingreso {
                porFondo[k]?.entradas += m.monto
            } else {
                porFondo[k]?.salidas += m.monto
            }
        }
        for t in traspasos where t.fecha < hasta {
            let de = llave(t.de), a = llave(t.a)
            guard de != a else { continue }
            if antes(t.fecha) {
                porFondo[de]?.anterior -= t.monto
                porFondo[a]?.anterior += t.monto
            } else {
                porFondo[de]?.traspasos -= t.monto
                porFondo[a]?.traspasos += t.monto
            }
        }

        let orden = fondos.sorted { ($0.orden, $0.nombre) < ($1.orden, $1.nombre) }.map(\.id)
        return ([""] + orden).compactMap { porFondo[$0] }
    }

    /// **El saldo al cierre de cada mes del año** (F5 nota 3), enero primero.
    /// Los meses que aún no empiezan van en nil: la gráfica los deja vacíos.
    static func cierresMensuales(fondo: String?, anio: Int, fondos: [Fondo], movimientos: [Movimiento],
                                 traspasos: [TraspasoFondo], aperturaIglesia: Centavos,
                                 hoy: Date = Date(), cal: Calendar = .current) -> [Centavos?] {
        (1...12).map { mes in
            guard let inicio = cal.date(from: DateComponents(year: anio, month: mes)), inicio <= hoy,
                  let fin = cal.date(byAdding: .month, value: 1, to: inicio) else { return nil }
            return saldos(fondos: fondos, movimientos: movimientos, traspasos: traspasos,
                          aperturaIglesia: aperturaIglesia, hasta: fin)
                .first { $0.id == (fondo ?? "") }?.final
        }
    }

    /// **Lo que movió un fondo en el periodo** (F5): sus movimientos aprobados
    /// y sus traspasos, lo más reciente primero. Un fondo que el aparato no
    /// conoce cuenta como el General, igual que en `saldos`.
    static func renglones(fondo: String?, fondos: [Fondo], movimientos: [Movimiento],
                          traspasos: [TraspasoFondo], desde: Date, hasta: Date) -> [RenglonFondo] {
        let conocidos = Set(fondos.map(\.id))
        func llave(_ id: String?) -> String { id.flatMap { conocidos.contains($0) ? $0 : nil } ?? "" }
        let k = fondo ?? ""
        let movs = movimientos.filter {
            $0.estadoRevision == .aprobado && $0.fecha >= desde && $0.fecha < hasta && llave($0.fondo) == k
        }.map(RenglonFondo.movimiento)
        let tras = traspasos.filter { $0.fecha >= desde && $0.fecha < hasta && llave($0.de) != llave($0.a) }
            .compactMap { t -> RenglonFondo? in
                if llave(t.a) == k { return .traspaso(t, entra: true) }
                if llave(t.de) == k { return .traspaso(t, entra: false) }
                return nil
            }
        return (movs + tras).sorted { $0.fecha > $1.fecha }
    }

    /// **Los avisos de Por revisar** (F10): uno por cada restringido que hoy
    /// está por debajo de $0.00, con el último gasto aprobado que lo tocó. Se
    /// calcula, no se guarda: cuando el fondo vuelve a $0.00, por un traspaso,
    /// un ingreso o un gasto cambiado de fondo, el aviso deja de salir.
    static func avisos(fondos: [Fondo], movimientos: [Movimiento], traspasos: [TraspasoFondo],
                       aperturaIglesia: Centavos) -> [Revision] {
        saldos(fondos: fondos, movimientos: movimientos, traspasos: traspasos,
               aperturaIglesia: aperturaIglesia, hasta: .distantFuture)
            .filter(\.restringidoEnNegativo)
            .compactMap { s -> Revision? in
                guard let f = s.fondo else { return nil }
                let ultimo = movimientos
                    .filter { $0.fondo == f.id && $0.tipo == .gasto && $0.estadoRevision == .aprobado }
                    .max { $0.fecha < $1.fecha }
                let dia = L.formateador(L.t("d MMM", "MMM d")).string(from: ultimo?.fecha ?? Date())
                    .replacingOccurrences(of: ".", with: "")
                let quien = ultimo.map { $0.nota.flatMap { $0.isEmpty ? nil : $0 } ?? $0.titular }
                let porque = ultimo.map { m in
                    L.t("Lo dejó así «\(quien ?? "")», \(Money.fmt(m.monto)), el \(dia). ",
                        "It got here with «\(quien ?? "")», \(Money.fmt(m.monto)), on \(dia). ")
                } ?? ""
                return Revision(
                    id: "f-\(f.id)-negativo", tipo: .fondoNegativo,
                    concepto: L.t("\(f.nombre) está en \(Money.saldo(s.final))", "\(f.nombre) is at \(Money.saldo(s.final))"),
                    detalleLista: f.nombre,
                    descripcion: porque + L.t("Es restringido: lo que falta no debería salir de otro fondo sin acuerdo.",
                                              "It’s restricted: what’s missing shouldn’t come from another fund without agreement."),
                    seccionTitulo: L.t("FONDO", "FUND"),
                    campos: [CampoRevision(label: L.t("Fondo", "Fund"), valor: f.nombre),
                             CampoRevision(label: L.t("Saldo hoy", "Balance today"), valor: Money.saldo(s.final), resalte: .rojo),
                             CampoRevision(label: L.t("Falta", "Short by"), valor: Money.fmt(-s.final))]
                        + (ultimo.map { [CampoRevision(label: L.t("Último gasto", "Last expense"),
                                                       valor: "\(quien ?? "") · \(Money.fmt($0.monto))")] } ?? []),
                    acciones: [AccionRevision(label: L.t("Hacer traspaso", "Make a transfer"), kind: .traspaso, prominente: true)]
                        + (ultimo == nil ? [] : [AccionRevision(label: L.t("Cambiar el fondo del gasto", "Change the expense’s fund"),
                                                                kind: .cambiarFondo)]),
                    fondoId: f.id, faltante: -s.final, movimientoId: ultimo?.id)
            }
    }

    /// **De qué fondo es un movimiento nuevo de esta categoría** (decisión
    /// 1.g): el de su categoría si está ligada a un fondo activo, ingreso o
    /// gasto; si no, el General (nil).
    static func fondoPorOmision(categoria: String, ligaduras: [FondoCategoria],
                                fondos: [Fondo]) -> String? {
        let clave = Catalogos.categoriaGuardable(categoria)
        guard let lig = ligaduras.first(where: { Catalogos.categoriaGuardable($0.categoria) == clave }),
              fondos.contains(where: { $0.id == lig.fondo && $0.activo }) else { return nil }
        return lig.fondo
    }
}

/// **Los fondos de la iglesia**, compartidos por los tres aparatos como las
/// categorías: el fondo que se crea en Ajustes lo tienen que ver la hoja de
/// alta, los filtros y los reportes sin relanzar la app.
@MainActor
@Observable
final class FondosViewModel {

    static let compartido = FondosViewModel()

    /// Los vivos, archivados incluidos.
    private(set) var fondos: [Fondo] = []
    private(set) var ligaduras: [FondoCategoria] = []
    private(set) var traspasos: [TraspasoFondo] = []
    /// El saldo de hoy de cada fondo, el General primero (`cargarSaldos`).
    private(set) var saldos: [SaldoFondo] = []
    /// Cuántos movimientos y traspasos usan cada fondo: con alguno, el fondo
    /// no se borra, se archiva (diseño, F2).
    private(set) var usos: [String: Int] = [:]
    /// Lo de este año de cada fondo («Este año» de la ficha del Mac).
    private(set) var delAnio: [SaldoFondo] = []
    /// Ingresos y gastos, de todos los estados: con ellos se calculan los
    /// periodos de Tesorería › Fondos sin volver a leer la base.
    private(set) var movimientos: [Movimiento] = []
    /// Las actas que pueden autorizar un traspaso (F6 nota 7), más recientes
    /// primero. Se cargan al abrir la hoja (`cargarActas`).
    private(set) var actas: [Acta] = []

    private let repo = repositorioFondos()

    private init() {}

    /// **¿La iglesia separa fondos?** Sin ninguno activo además del General, la
    /// app se queda como antes: ni selector, ni tarjeta, ni columna (diseño).
    var hayFondos: Bool { fondos.contains(where: \.activo) }
    var activos: [Fondo] { fondos.filter(\.activo) }

    func cargar() async {
        fondos = (try? await repo.fondos()) ?? []
        ligaduras = (try? await repo.ligaduras()) ?? []
        traspasos = (try? await repo.traspasos()) ?? []
    }

    /// Recarga y recalcula los saldos de hoy con todos los movimientos. La
    /// suma es el «Saldo de tesorería» del Estado financiero.
    func cargarSaldos() async {
        await cargar()
        let movs = repositorioMovimientos()
        let todos = ((try? await movs.lista(tipo: .ingreso)) ?? []) + ((try? await movs.lista(tipo: .gasto)) ?? [])
        movimientos = todos
        saldos = CalculadoraFondos.saldos(fondos: fondos, movimientos: todos, traspasos: traspasos,
                                          aperturaIglesia: ConfiguracionIglesiaViewModel.compartido.config.saldoInicial,
                                          hasta: .distantFuture)
        let enero = Calendar.current.date(from: Calendar.current.dateComponents([.year], from: Date())) ?? Date()
        delAnio = CalculadoraFondos.saldos(fondos: fondos, movimientos: todos, traspasos: traspasos,
                                           aperturaIglesia: ConfiguracionIglesiaViewModel.compartido.config.saldoInicial,
                                           desde: enero, hasta: .distantFuture)
        var cuenta: [String: Int] = [:]
        for id in todos.compactMap(\.fondo) { cuenta[id, default: 0] += 1 }
        for t in traspasos { for id in [t.de, t.a].compactMap({ $0 }) { cuenta[id, default: 0] += 1 } }
        usos = cuenta
    }

    func saldo(_ id: String?) -> SaldoFondo? { saldos.first { $0.id == (id ?? "") } }
    var saldoTesoreria: Centavos { saldos.reduce(0) { $0 + $1.final } }

    /// **El aviso de restringido en negativo al capturar** (F3 nota 2), o nil
    /// si no toca: solo gastos, solo restringidos, solo si quedaría por debajo
    /// de $0.00. Al editar, el importe de antes ya cuenta en el saldo y no se
    /// resta dos veces. Avisa, no bloquea.
    func avisoRestringido(fondo: String?, tipo: TipoMovimiento, monto: Centavos,
                          original: Movimiento? = nil) -> String? {
        guard tipo == .gasto, monto > 0, let id = fondo, let f = self.fondo(id), f.restringido,
              let s = saldo(id) else { return nil }
        var base = s.final
        if let o = original, o.fondo == id, o.tipo == .gasto, o.estadoRevision == .aprobado { base += o.monto }
        let queda = base - monto
        guard queda < 0 else { return nil }
        return L.t("Con este gasto, \(f.nombre) queda en \(Money.saldo(queda)). Es un fondo restringido. Puedes guardarlo igual.",
                   "This expense leaves \(f.nombre) at \(Money.saldo(queda)). It’s a restricted fund. You can still save it.")
    }

    /// El fondo al que hoy va esta categoría, si va a alguno.
    func fondoDe(categoria: String) -> String? {
        let clave = Catalogos.categoriaGuardable(categoria)
        return ligaduras.first { Catalogos.categoriaGuardable($0.categoria) == clave }?.fondo
    }

    /// **Lo que cambia un fondo cambia la bandeja.** El aviso F10 se calcula de
    /// los saldos, y Por revisar no se enteraba: en el Mac, crear un fondo
    /// restringido en negativo no sacaba el aviso ni movía el número de la
    /// barra hasta la siguiente sincronización (visto el 31-oct).
    private func cambio() async {
        await cargarSaldos()
        await RevisarViewModel.compartido.cargar()
    }

    /// **Guarda la ficha de un fondo y sus categorías.** Las que marca y eran de
    /// otro fondo se pasan a este; las que desmarca se desligan.
    func guardar(_ f: Fondo, categorias: Set<String>) async throws {
        try SoloLectura.comprobar()
        try await repo.guardar(f)
        let antes = Set(ligaduras.filter { $0.fondo == f.id }.map { Catalogos.categoriaGuardable($0.categoria) })
        let ahora = Set(categorias.map(Catalogos.categoriaGuardable))
        for c in ahora.subtracting(antes) { try await repo.ligar(categoria: c, a: f.id) }
        for c in antes.subtracting(ahora) { try await repo.ligar(categoria: c, a: nil) }
        await cambio()
    }

    func fondo(_ id: String?) -> Fondo? { id.flatMap { i in fondos.first { $0.id == i } } }

    func fondoPorOmision(categoria: String) -> String? {
        CalculadoraFondos.fondoPorOmision(categoria: categoria, ligaduras: ligaduras, fondos: fondos)
    }

    func guardar(_ f: Fondo) async throws {
        try SoloLectura.comprobar()
        try await repo.guardar(f)
        await cambio()
    }

    /// Solo un fondo sin movimientos ni traspasos se borra; con ellos se
    /// archiva, y solo en $0.00 (diseño, F2). Esa regla la aplica quien llama,
    /// que es quien tiene los movimientos.
    func eliminar(_ f: Fondo) async throws {
        try SoloLectura.comprobar()
        try await repo.eliminar(fondo: f.id)
        for l in ligaduras where l.fondo == f.id { try await repo.ligar(categoria: l.categoria, a: nil) }
        await cambio()
    }

    /// Liga la categoría a este fondo; si ya era de otro, la cambia (una
    /// categoría, un solo fondo). Con `nil`, la desliga.
    func ligar(categoria: String, a fondo: String?) async throws {
        try SoloLectura.comprobar()
        try await repo.ligar(categoria: Catalogos.categoriaGuardable(categoria), a: fondo)
        await cambio()
    }

    func guardar(_ t: TraspasoFondo) async throws {
        try SoloLectura.comprobar()
        try await repo.guardar(t)
        await cambio()
    }

    /// Eliminar un traspaso devuelve el dinero al fondo de donde salió, y lo
    /// apunta en el Registro (F5 nota 8): un traspaso no pasa por
    /// `transaction_historial`, así que el Registro es su único rastro.
    func eliminar(_ t: TraspasoFondo) async throws {
        try SoloLectura.comprobar()
        try await repo.eliminar(traspaso: t.id)
        await anotarSuceso(.traspasoEliminado, [
            "de": nombre(t.de), "a": nombre(t.a), "monto": Money.fmt(t.monto),
            "fecha": Fechas.claveDia(t.fecha), "motivo": t.motivo ?? "",
        ])
        await cambio()
    }

    // MARK: - Tesorería › Fondos (F4 · F5 · F6 · F7)

    var general: String { L.t("Fondo general", "General fund") }
    func nombre(_ id: String?) -> String { fondo(id)?.nombre ?? general }

    /// Los restringidos que hoy están por debajo de $0.00: el número naranja de
    /// la barra y del mosaico (F4 nota 6), que se va solo al volver a $0.00.
    var enNegativo: [SaldoFondo] { saldos.filter(\.restringidoEnNegativo) }

    /// Los saldos de un periodo `[desde, hasta)`: lo anterior, entradas,
    /// salidas, traspasos y el final de cada fondo.
    func periodo(desde: Date, hasta: Date) -> [SaldoFondo] {
        CalculadoraFondos.saldos(fondos: fondos, movimientos: movimientos, traspasos: traspasos,
                                 aperturaIglesia: ConfiguracionIglesiaViewModel.compartido.config.saldoInicial,
                                 desde: desde, hasta: hasta)
    }

    func cierres(fondo: String?, anio: Int) -> [Centavos?] {
        CalculadoraFondos.cierresMensuales(fondo: fondo, anio: anio, fondos: fondos, movimientos: movimientos,
                                           traspasos: traspasos,
                                           aperturaIglesia: ConfiguracionIglesiaViewModel.compartido.config.saldoInicial)
    }

    /// El saldo al cierre de los últimos `n` meses, el actual al final (el
    /// inspector del Mac, F4 nota 7).
    func ultimosMeses(fondo: String?, _ n: Int = 6) -> [(mes: Date, saldo: Centavos)] {
        let cal = Calendar.current
        let este = cal.date(from: cal.dateComponents([.year, .month], from: Date())) ?? Date()
        return (0..<n).reversed().compactMap { atras in
            guard let inicio = cal.date(byAdding: .month, value: -atras, to: este),
                  let fin = cal.date(byAdding: .month, value: 1, to: inicio) else { return nil }
            let s = CalculadoraFondos.saldos(fondos: fondos, movimientos: movimientos, traspasos: traspasos,
                                             aperturaIglesia: ConfiguracionIglesiaViewModel.compartido.config.saldoInicial,
                                             hasta: fin).first { $0.id == (fondo ?? "") }?.final ?? 0
            return (inicio, s)
        }
    }

    func renglones(fondo: String?, desde: Date, hasta: Date) -> [RenglonFondo] {
        CalculadoraFondos.renglones(fondo: fondo, fondos: fondos, movimientos: movimientos,
                                    traspasos: traspasos, desde: desde, hasta: hasta)
    }

    /// El reporte de un periodo `[desde, hasta)` (F8). Un fondo archivado que
    /// no tuvo saldo ni movimiento en él no sale (F8 nota 8).
    func reporte(desde: Date, hasta: Date, etiqueta: String, anual: Bool) -> ReporteFondos {
        let saldos = periodo(desde: desde, hasta: hasta).filter { s in
            guard let f = s.fondo, !f.activo else { return true }
            return s.anterior != 0 || s.entradas != 0 || s.salidas != 0 || s.traspasos != 0
        }
        let pendientes = movimientos.filter {
            $0.estadoRevision == .pendiente && $0.fecha >= desde && $0.fecha < hasta
        }.count
        return ReporteFondos(periodo: etiqueta, anual: anual, desde: desde, saldos: saldos,
                             traspasos: traspasos.filter { $0.fecha >= desde && $0.fecha < hasta }
                                .sorted { $0.fecha < $1.fecha },
                             pendientes: pendientes)
    }

    /// El reporte del mes de `clave` («2026-10») o del año («2026»).
    func reporte(clave: String, anual: Bool) -> ReporteFondos? {
        let cal = Calendar.current
        let desde: Date?
        if anual { desde = Int(clave).flatMap { cal.date(from: DateComponents(year: $0)) } }
        else { desde = Fechas.inicioDeMesDeClave(clave) }
        guard let desde, let hasta = cal.date(byAdding: anual ? .year : .month, value: 1, to: desde) else { return nil }
        return reporte(desde: desde, hasta: hasta,
                       etiqueta: anual ? clave : Fechas.periodoLegible(clave), anual: anual)
    }

    func cargarActas() async {
        let validas: Set<EstadoActa> = [.aprobada, .enmendada, .firmada, .cerrada]
        actas = ((try? await repositorioActas().lista()) ?? [])
            .filter { validas.contains($0.estado) }
            .sorted { $0.fecha > $1.fecha }
    }

    /// El folio del acta ligada, para la fila del traspaso. Si el acta aún no
    /// se ha cargado o ya no existe, nil: la fila no dice nada antes que un uid.
    func folioActa(_ id: String?) -> String? {
        id.flatMap { i in actas.first { $0.id == i }?.folio }
    }

    /// **Los avisos de la hoja de traspaso** (F6 nota 6): sacar de un
    /// restringido y dejar «De» en negativo. Avisan, no impiden. Al editar, lo
    /// que el traspaso ya movía se devuelve antes de contar.
    func avisosTraspaso(de: String?, monto: Centavos, original: TraspasoFondo? = nil) -> [String] {
        var avisos: [String] = []
        if let f = fondo(de), f.restringido {
            avisos.append(L.t("\(f.nombre) es restringido: muévelo solo si el donante lo permite.",
                              "\(f.nombre) is restricted: move it only if the donor allows it."))
        }
        var base = saldo(de)?.final ?? 0
        if let o = original {
            if o.de == de { base += o.monto }
            if o.a == de { base -= o.monto }
        }
        if monto > 0, base - monto < 0 {
            avisos.append(L.t("Con este traspaso, \(nombre(de)) queda en \(Money.saldo(base - monto)).",
                              "This transfer leaves \(nombre(de)) at \(Money.saldo(base - monto))."))
        }
        return avisos
    }
}
