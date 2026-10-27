import XCTest
@testable import Tamio

/// **El historial de un movimiento: lo que apunta el servidor y lo que se
/// deduce, juntos y en orden.**
///
/// La tarjeta del iPhone decía «todavía no se guarda» en todos los movimientos
/// (foto de Iván, 26-oct). Ahora el servidor apunta altas, ediciones,
/// aprobaciones y bajas (`public.transaction_historial`), y la ficha lo junta
/// con el corte, el depósito y el banco. Esto comprueba la parte de la app:
/// cómo se leen las líneas que bajan, qué dice cada una y en qué orden salen.
final class HistorialDeMovimientoTests: XCTestCase {

    private let utc: (Int, Int, Int, Int) -> Date = { y, mo, d, h in
        var c = DateComponents(); c.year = y; c.month = mo; c.day = d; c.hour = h
        c.timeZone = TimeZone(identifier: "UTC")
        return Calendar(identifier: .gregorian).date(from: c)!
    }

    private func movimiento() -> Movimiento {
        Movimiento(id: "mov-1", tipo: .ingreso, categoria: "diezmo", persona: "María",
                   folio: "28", metodo: "Efectivo", monto: 50_000, hora: "19:31",
                   fecha: Fechas.diaDeCalendario("2026-10-25")!, registradoPor: "Tesorero",
                   miembro: "María", categoriaCompleta: "diezmo", nota: nil,
                   sinDepositar: true, comprobante: nil, auditoria: [])
    }

    /// Lo que baja de Postgres: la hora con microsegundos y `+00:00`, y el
    /// importe como número. Si no se leyera la hora, la línea saldría sin ella
    /// y fuera de orden.
    func testLaFilaQueBajaSeLeeEntera() throws {
        let fila = MovimientoHistorialFila(
            id: "h1", movimientoId: "mov-1", accion: "editado",
            cambios: #"{"monto":["45000","50000"],"notas":[null,"Sobre 3"]}"#,
            quien: "Ana", cuando: "2026-10-26T18:01:02.123456+00:00")
        let e = fila.evento
        let cuando = try XCTUnwrap(e.cuando, "### la hora de Postgres no se leyó")
        XCTAssertEqual(cuando.timeIntervalSince1970,
                       utc(2026, 10, 26, 18).addingTimeInterval(62.123).timeIntervalSince1970, accuracy: 0.01)
        XCTAssertEqual(e.cambios["monto"], ["45000", "50000"])
        XCTAssertEqual(e.cambios["notas"], [nil, "Sobre 3"])
    }

    /// Una edición dice quién y QUÉ cambió, con el importe como dinero y la
    /// categoría en el idioma de quien mira, no como se guardan.
    func testUnaEdicionDiceQuienYQueCambio() throws {
        let e = EventoMovimiento(accion: "editado",
                                 cambios: ["categoria": ["diezmo", "ofrenda"], "monto": ["45000", "50000"]],
                                 quien: "Ana", cuando: Date())
        XCTAssertEqual(e.texto, L.t("Editado por Ana", "Edited by Ana"))
        let detalle = try XCTUnwrap(e.detalle)
        let renglones = detalle.components(separatedBy: "\n")
        XCTAssertEqual(renglones.count, 2)
        // El importe primero, como en la ficha, aunque el JSON lo traiga detrás.
        XCTAssertEqual(renglones[0], "\(L.t("Importe", "Amount")): \(Money.fmt(45_000)) → \(Money.fmt(50_000))")
        XCTAssertEqual(renglones[1], "\(L.t("Categoría", "Category")): "
                       + "\(Catalogos.etiquetaDeCategoria("diezmo")) → \(Catalogos.etiquetaDeCategoria("ofrenda"))")
    }

    /// Lo que no es edición no lleva detalle, y lo que escribió el servidor
    /// (sin nadie detrás) no dice «por».
    func testLasDemasAcciones() {
        XCTAssertNil(EventoMovimiento(accion: "aprobado", cambios: [:], quien: "Ana", cuando: nil).detalle)
        XCTAssertEqual(EventoMovimiento(accion: "eliminado", cambios: [:], quien: nil, cuando: nil).texto,
                       L.t("Dado de baja", "Deleted"))
        XCTAssertEqual(EventoMovimiento(accion: "comprobante", cambios: ["comprobante": [nil, "r.pdf"]],
                                        quien: "Ana", cuando: nil).texto,
                       L.t("Comprobante adjuntado por Ana", "Receipt attached by Ana"))
        XCTAssertEqual(EventoMovimiento(accion: "comprobante", cambios: ["comprobante": ["r.pdf", nil]],
                                        quien: "Ana", cuando: nil).texto,
                       L.t("Comprobante quitado por Ana", "Receipt removed by Ana"))
    }

    /// Sin nada del servidor (los movimientos de antes del 26-oct), la
    /// primera línea sale de quien lo registró, como hasta ahora.
    func testSinEventosSeDeduceElRegistro() {
        let h = movimiento().historial(corte: nil, linea: nil)
        XCTAssertEqual(h.map(\.texto), [L.t("Registrado por Tesorero", "Recorded by Tesorero")])
    }

    /// Con el alta apuntada por el servidor, la deducida sobra: saldría dos
    /// veces. Y todo en orden: el corte (solo con día) va después del alta de
    /// ese mismo día, y la edición del día siguiente al final.
    func testConEventosSeOrdenaTodoJunto() {
        let corte = OfflineDepositosRepository.CorteDeMovimiento(
            id: "c1", titulo: "Domingo", fecha: "2026-10-25", depositado: false,
            fechaDeposito: nil, depositoId: nil, entradas: 3)
        let eventos = [
            EventoMovimiento(accion: "editado", cambios: ["monto": ["45000", "50000"]], quien: "Ana",
                             cuando: utc(2026, 10, 26, 15)),
            EventoMovimiento(accion: "creado", cambios: [:], quien: "Ana", cuando: utc(2026, 10, 25, 15)),
        ]
        let h = movimiento().historial(corte: corte, linea: nil, eventos: eventos)
        XCTAssertEqual(h.map(\.texto), [
            L.t("Registrado por Ana", "Recorded by Ana"),
            L.t("En el corte «Domingo»", "In the batch “Domingo”"),
            L.t("Editado por Ana", "Edited by Ana"),
        ])
        XCTAssertNotNil(h[2].detalle)
    }
}
