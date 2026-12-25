import Foundation
import GRDB

/// Frontera de datos de los movimientos recurrentes. Igual que el resto: la
/// pantalla solo habla con esto y no sabe si detrás hay SQLite o una lista en
/// memoria.
protocol RecurrentesRepository {
    /// Todas las definiciones vivas, activas y paradas. La pantalla separa.
    func lista() async throws -> [MovimientoRecurrente]
    func crear(_ r: MovimientoRecurrente) async throws
    func actualizar(_ r: MovimientoRecurrente) async throws
    /// Borrado lógico de la definición. **No toca los movimientos ya
    /// generados**: están registrados y contados, y hacerlos desaparecer
    /// descuadraría meses ya cerrados. Para dejar de generar sin borrar nada
    /// está `activo`.
    func eliminar(id: String) async throws
    /// Marca hasta qué mes está ya registrada una serie. Se escribe en la
    /// MISMA transacción que los movimientos que genera, o un cierre a
    /// destiempo dejaría rentas registradas sin marca y se duplicarían.
    func marcarGenerado(id: String, hasta mes: String) async throws
}

/// En modo revisión no hay base: se recuerda en memoria, como los demás mocks,
/// para poder recorrer la pantalla y ver aparecer lo que se crea.
func repositorioRecurrentes() -> RecurrentesRepository {
    ModoRevision.sinLogin ? MockRecurrentesRepository() : OfflineRecurrentesRepository()
}

// MARK: - Contra la base del teléfono

struct OfflineRecurrentesRepository: RecurrentesRepository {

    private var cola: DatabaseQueue { BaseLocal.compartida.cola }

    func lista() async throws -> [MovimientoRecurrente] {
        try await cola.read { db in
            try MovimientoRecurrenteFila
                .filter(Column("borrado") == false)
                .fetchAll(db)
                .map(\.recurrente)
        }
    }

    func crear(_ r: MovimientoRecurrente) async throws { try await guardar(r, operacion: .crear) }

    func actualizar(_ r: MovimientoRecurrente) async throws { try await guardar(r, operacion: .actualizar) }

    func eliminar(id: String) async throws {
        try await cola.write { db in
            try db.execute(sql: "update movimientoRecurrente set borrado = 1 where id = ?",
                           arguments: [id])
            try Self.encolar(db, id: id, operacion: .eliminar)
        }
    }

    func marcarGenerado(id: String, hasta mes: String) async throws {
        try await cola.write { db in
            try Self.marcar(db, id: id, hasta: mes)
        }
    }

    /// Dentro de una transacción ya abierta, para poder marcar en el mismo
    /// `write` que inserta los movimientos.
    static func marcar(_ db: Database, id: String, hasta mes: String) throws {
        try db.execute(sql: "update movimientoRecurrente set ultimoMesGenerado = ? where id = ?",
                       arguments: [mes, id])
        try encolar(db, id: id, operacion: .actualizar)
    }

    private func guardar(_ r: MovimientoRecurrente,
                         operacion: OperacionPendiente.Operacion) async throws {
        let fila = MovimientoRecurrenteFila(r)
        try await cola.write { db in
            try fila.save(db)
            try Self.encolar(db, id: r.id, operacion: operacion)
        }
    }

    /// Una sola operación pendiente por definición: al servidor le importa cómo
    /// quedó, no por cuántos cambios de importe pasó.
    private static func encolar(_ db: Database, id: String,
                                operacion: OperacionPendiente.Operacion) throws {
        let previa = try OperacionPendiente
            .filter(Column("entidad") == "movimientoRecurrente" && Column("registroId") == id)
            .fetchOne(db)
        try OperacionPendiente
            .filter(Column("entidad") == "movimientoRecurrente" && Column("registroId") == id)
            .deleteAll(db)
        var op = OperacionPendiente(id: nil, entidad: "movimientoRecurrente",
                                    registroId: id, operacion: operacion.rawValue,
                                    creadoEn: previa?.creadoEn ?? Date().timeIntervalSince1970,
                                    intentos: 0, ultimoError: nil)
        try op.insert(db)
    }
}

// MARK: - Modo revisión

struct MockRecurrentesRepository: RecurrentesRepository {
    /// Estático y compartido, como el resto de mocks: crear un recurrente en la
    /// hoja de captura tiene que verse en la pantalla que los lista.
    private static var almacen: [MovimientoRecurrente] = [
        MovimientoRecurrente(id: "mock-renta", tipo: .gasto,
                             categoria: L.t("Servicios", "Utilities"),
                             subcategoria: nil,
                             nota: L.t("Renta del local", "Venue rent"),
                             monto: 850_00, metodo: L.t("Efectivo", "Cash"),
                             pagadoA: nil, rfc: nil, dia: 5,
                             mesInicio: ModoRevision.casoDeCierre == nil ? Fechas.clavePeriodo() : "2026-01",
                             ultimoMesGenerado: ModoRevision.casoDeCierre == nil ? Fechas.clavePeriodo() : "2026-09"),
    ]

    func lista() async throws -> [MovimientoRecurrente] { Self.almacen }

    func crear(_ r: MovimientoRecurrente) async throws {
        var nuevo = r
        if nuevo.id.isEmpty { nuevo.id = UUID().uuidString }
        Self.almacen.append(nuevo)
    }

    func actualizar(_ r: MovimientoRecurrente) async throws {
        guard let i = Self.almacen.firstIndex(where: { $0.id == r.id }) else { return }
        Self.almacen[i] = r
    }

    func eliminar(id: String) async throws { Self.almacen.removeAll { $0.id == id } }

    func marcarGenerado(id: String, hasta mes: String) async throws {
        guard let i = Self.almacen.firstIndex(where: { $0.id == id }) else { return }
        Self.almacen[i].ultimoMesGenerado = mes
    }
}

// MARK: - La materialización

/// **Convierte las definiciones en movimientos de verdad.**
///
/// Corre al arrancar la app y al volver del fondo, que es cuando puede haber
/// cambiado el mes. No hay tarea programada ni notificación de por medio: si la
/// app no se abre en tres meses, al abrirla se ponen los tres al día de una vez.
///
/// Tres reglas, y las tres tienen su porqué:
///
/// - **Solo meses concluidos.** El mes en curso no se registra hasta que
///   termina: hasta entonces la renta todavía se puede cambiar o no pagarse, y
///   un movimiento anticipado descuadra el corte del mes.
/// - **Nunca meses futuros**, por lo mismo, pero peor: sería dinero inventado.
/// - **Idempotente por `ultimoMesGenerado`.** Abrir la app dos veces, o dos
///   aparatos el mismo día, no genera dos rentas. La marca se escribe en la
///   misma transacción que los movimientos.
enum MaterializadorRecurrentes {

    /// Lo hecho en una pasada, para poder enseñarlo y para la sonda.
    struct Resultado {
        var generados: Int = 0
        var series: Int = 0
    }

    /// Los dos repositorios entran por parámetro —con la fábrica por defecto,
    /// que es lo que usa la app— para poder ejercitar la materialización contra
    /// la base de verdad desde una sonda, sin depender de si el aparato está en
    /// modo revisión. Es lo más delicado de todo esto: aquí es donde se
    /// duplican las rentas, y no hay target de tests donde atraparlo.
    @discardableResult
    static func alDia(hoy: Date = ModoRevision.hoy,
                      autor: String? = nil,
                      repo: RecurrentesRepository = repositorioRecurrentes(),
                      movimientos: MovimientosRepository = repositorioMovimientos()) async -> Resultado {
        var resultado = Resultado()
        // En solo lectura la cola negaría cada renta, y el aviso saltaría en
        // cada arranque. Los meses que se salten se generan al renovar: la
        // marca no se movió.
        if SoloLectura.activo { return resultado }
        let mesHoy = MesesRecurrentes.mes(de: hoy)

        guard let definiciones = try? await repo.lista() else { return resultado }
        let candado = await CandadoDeMeses.compartido
        let cerradoHasta = await candado.ultimo ?? ""

        let descartados = MesSaltado.descartados()
        for def in definiciones where def.activo {
            // Un mes que se quedó sin apuntar y ya no está cerrado: ahora sí.
            for s in MesSaltado.vigentes() where s.recurrenteId == def.id && s.periodo > cerradoHasta {
                if s.periodo <= def.ultimoMesGenerado ?? "", let fecha = MesesRecurrentes.fecha(en: s.periodo, dia: def.dia) {
                    guard (try? await movimientos.crear(movimiento(de: def, en: fecha, mes: s.periodo, autor: autor))) != nil else { continue }
                    resultado.generados += 1
                }
                MesSaltado.quitar(s)
            }

            let (todos, marca) = MesesRecurrentes.pendientes(
                mesInicio: def.mesInicio,
                ultimoMesGenerado: def.ultimoMesGenerado,
                hoy: mesHoy
            )
            // Lo que alguien dijo que no se registrara no vuelve, ni al reabrir.
            let pendientes = todos.filter { !descartados.contains(idDelGenerado(recurrenteId: def.id, mes: $0)) }
            // **En un mes cerrado no se registra solo** (C13c): el servidor lo
            // rechazaría. Se apunta que falta y se sigue con los abiertos; la
            // marca puede pasar por encima porque queda dicho aquí.
            for mes in pendientes where mes <= cerradoHasta { MesSaltado.apuntar(MesSaltado(recurrenteId: def.id, periodo: mes)) }
            let meses = pendientes.filter { $0 > cerradoHasta }
            guard !meses.isEmpty else { continue }

            var generadosDeEsta = 0
            for mes in meses {
                guard let fecha = MesesRecurrentes.fecha(en: mes, dia: def.dia) else { continue }
                do {
                    try await movimientos.crear(
                        movimiento(de: def, en: fecha, mes: mes, autor: autor))
                    generadosDeEsta += 1
                } catch {
                    // Si uno falla se para ESTA serie y no se marca: lo que
                    // quedó a medias se reintenta al abrir otra vez. Marcar
                    // hasta el final saltaría para siempre los meses que no
                    // llegaron a escribirse.
                    break
                }
            }

            // La marca solo llega hasta donde de verdad se escribió. Dentro del
            // `if`, y no antes: con el PRIMER mes fallido se leía
            // `meses[-1]` y la app se caía al arrancar (visto en el código el
            // 26-sep, al poner la barrera de solo lectura).
            if generadosDeEsta > 0 {
                let hasta = generadosDeEsta == meses.count ? marca : meses[generadosDeEsta - 1]
                try? await repo.marcarGenerado(id: def.id, hasta: hasta)
                resultado.generados += generadosDeEsta
                resultado.series += 1
            }
        }
        await candado.recordarLoQueQuedoFuera()
        return resultado
    }

    /// **La renta de octubre, con fecha del 1 de noviembre** (C13c). Lleva el id
    /// de octubre: en otro aparato no se vuelve a pedir, y noviembre tendrá la
    /// suya.
    static func registrar(_ s: MesSaltado, de def: MovimientoRecurrente, el fecha: Date, autor: String?) async throws {
        try SoloLectura.comprobar()
        try await repositorioMovimientos().crear(movimiento(de: def, en: fecha, mes: s.periodo, autor: autor))
        try await darPorResuelto(s, de: def)
    }

    /// **«No registrarla en octubre»** (C13c): salta solo ese mes; en noviembre
    /// la serie sigue. El salto queda en el Registro, que es además lo que lo
    /// lleva a los otros aparatos: `MesSaltado` vive solo en el que lo vio, y
    /// sin eso el iPad seguiría pidiendo la renta que aquí ya se decidió.
    static func noRegistrar(_ s: MesSaltado, de def: MovimientoRecurrente) async throws {
        try SoloLectura.comprobar()
        await anotarSuceso(.recurrenteSaltado, [
            "concepto": def.titular, "monto": "\(Money.fmt(def.monto)) \(Money.codigo)",
            "periodo": s.periodo, "recurrente": s.id])
        MesSaltado.descartarEnMaqueta(s)
        try await darPorResuelto(s, de: def)
    }

    /// La marca solo pasa por encima de este mes si no queda otro anterior por
    /// decidir: subiría con él dentro y nadie volvería a preguntarlo.
    private static func darPorResuelto(_ s: MesSaltado, de def: MovimientoRecurrente) async throws {
        let quedaOtro = MesSaltado.vigentes().contains { $0.recurrenteId == def.id && $0.periodo < s.periodo }
        if !quedaOtro, def.ultimoMesGenerado ?? "" < s.periodo {
            try await repositorioRecurrentes().marcarGenerado(id: def.id, hasta: s.periodo)
        }
        MesSaltado.quitar(s)
        await CandadoDeMeses.compartido.recordarLoQueQuedoFuera()
    }

    /// **La definición que nace al marcar el interruptor** sobre un movimiento
    /// que se acaba de capturar.
    ///
    /// `ultimoMesGenerado` arranca en el mes de ese movimiento, no en `nil`:
    /// el que la persona acaba de escribir ES la renta de ese mes y ya está
    /// registrada. Sin esto, la definición volvería a generarla en cuanto el
    /// mes concluyera y la renta saldría dos veces —es el mismo caso que la app
    /// web resuelve con `skipMes`—.
    ///
    /// Y `mesInicio` es el mes del movimiento y no enero: un recurrente arranca
    /// donde se crea y nunca retrocede por su cuenta.
    static func definicion(desde m: Movimiento) -> MovimientoRecurrente {
        let mes = MesesRecurrentes.mes(de: m.fecha)
        let dia = Calendar(identifier: .gregorian).component(.day, from: m.fecha)
        return MovimientoRecurrente(
            id: UUID().uuidString,
            tipo: m.tipo,
            categoria: m.categoria,
            subcategoria: m.subcategoria,
            nota: m.nota,
            monto: m.monto,
            metodo: m.metodo,
            pagadoA: m.pagadoA,
            rfc: m.rfc,
            dia: dia,
            mesInicio: mes,
            ultimoMesGenerado: mes,
            activo: true,
            fondo: m.fondo)
    }

    /// **El id de un movimiento generado, derivado y no sorteado.**
    ///
    /// La renta de septiembre de una definición es UNA, la genere el iPhone o
    /// el iPad. Antes nacía con `id: ""` y `crear` le ponía un `UUID()` nuevo,
    /// así que dos aparatos que abrieran la app antes de que
    /// `ultimoMesGenerado` sincronizara generaban la misma renta dos veces, con
    /// uids distintos, y `transactions` aceptaba las dos: su única restricción
    /// es la clave primaria sobre `uid` y no hay nada único sobre
    /// recurrente + mes. Dos apuntes del mismo gasto y dos folios gastados.
    ///
    /// Con el id derivado, el `upsert onConflict: "uid"` que ya usa todo el
    /// motor las reconoce como el mismo apunte y la segunda actualiza a la
    /// primera en vez de duplicarla.
    ///
    /// **No es un UUID a propósito.** `transactions.uid` es `text` —no `uuid`—
    /// y un id legible dice de dónde salió la fila cuando alguien mira la base.
    /// El `recurrenteId` es el uid compartido de la definición, que es lo que
    /// viaja: por eso los dos aparatos llegan a la misma cadena.
    ///
    /// El web no entra aquí: **no sincroniza `movimientos_recurrentes`**
    /// —sincroniza 22 tablas y esa no está—, así que sus series son suyas y no
    /// se cruzan con estas.
    static func idDelGenerado(recurrenteId: String, mes: String) -> String {
        "rec-\(recurrenteId)-\(mes)"
    }

    /// El movimiento que le toca a una definición en un mes. `crear` le pone el
    /// folio; el id viene ya hecho y derivado (ver `idDelGenerado`).
    static func movimiento(de def: MovimientoRecurrente,
                           en fecha: Date,
                           mes: String,
                           autor: String? = nil) -> Movimiento {
        let hf = DateFormatter()
        hf.locale = Locale(identifier: "en_US_POSIX")
        hf.dateFormat = "HH:mm"
        let firma = autor ?? L.t("Automático", "Automatic")

        return Movimiento(
            id: idDelGenerado(recurrenteId: def.id, mes: mes),
            tipo: def.tipo,
            categoria: def.categoria,
            persona: def.tipo == .gasto ? def.pagadoA : nil,
            folio: "",
            metodo: def.metodo,
            monto: def.monto,
            hora: hf.string(from: fecha),
            fecha: fecha,
            // **Firmado como automático, no con el nombre de quien abrió la
            // app.** Quien abre la app el día 1 no registró esa renta: la
            // registró la regla. Poner su nombre en el rastro de auditoría
            // sería atribuirle un movimiento que no capturó.
            registradoPor: firma,
            miembro: nil,
            categoriaCompleta: def.categoriaCompleta,
            nota: def.nota,
            // Un ingreso recurrente nace sin depositar, como cualquier otro;
            // el corte decide después.
            sinDepositar: def.tipo == .ingreso,
            comprobante: nil,
            auditoria: [
                AuditEntry(id: "1",
                           titulo: L.t("Generado por un movimiento recurrente",
                                       "Created by a recurring entry"),
                           detalle: L.t("\(def.titular) · cada mes el día \(def.dia)",
                                        "\(def.titular) · monthly on day \(def.dia)"))
            ],
            pagadoA: def.tipo == .gasto ? def.pagadoA : nil,
            rfc: def.rfc,
            notasAuditoria: nil,
            // **Nace aprobado, no pendiente.** La cifra la fijó la persona al
            // crear la regla; mandar a la bandeja doce rentas idénticas al año
            // convertiría "Por revisar" en ruido y nadie miraría las que sí
            // importan.
            estadoRevision: .aprobado,
            incluidoEnCorte: false,
            darConstanciaAnual: false,
            repiteMensual: true,
            recurrenteId: def.id,
            memberUid: nil,
            subcategoria: def.subcategoria,
            aportanteNombre: nil,
            fondo: def.fondo
        )
    }
}
