import XCTest
@testable import Tamio

/// **La base local no puede quedarse con los datos de otra iglesia.**
///
/// Se llegaba a la pantalla de entrar sin cerrar sesión (sesión caducada, el
/// llavero que no contesta) y quien entraba con otra cuenta bajaba su iglesia
/// encima de la anterior. Visto el 30-sep en el iPhone de Iván: «Mi Iglesia»
/// con los aportantes, las actas y las plantillas en inglés de la Iglesia de
/// prueba. Se prueba la decisión y no el vaciado: vaciar de verdad aquí
/// borraría la base del aparato donde corre la suite.
final class BaseDeOtraIglesiaTests: XCTestCase {

    private let mia = "97bb045b-616f-4f85-b63a-42da336d4aa6"
    private let otra = "84c92ad0-5362-49f8-8962-0c7b8c34b858"

    func testLaMismaIglesiaNoSeVacia() {
        XCTAssertFalse(BaseLocal.esDeOtra(mia, filasDeOtras: 0, apuntada: mia))
    }

    func testUnAparatoNuevoNoSeVacia() {
        XCTAssertFalse(BaseLocal.esDeOtra(mia, filasDeOtras: 0, apuntada: nil))
    }

    /// El iPhone de Iván: la tabla `iglesia` con las dos, y nada apuntado
    /// porque la versión que lo mezcló no apuntaba nada.
    func testUnAparatoYaMezcladoSeVacia() {
        XCTAssertTrue(BaseLocal.esDeOtra(mia, filasDeOtras: 1, apuntada: nil))
    }

    /// Otra cuenta, y la ficha de la iglesia anterior aún sin bajar.
    func testOtraIglesiaApuntadaSeVacia() {
        XCTAssertTrue(BaseLocal.esDeOtra(mia, filasDeOtras: 0, apuntada: otra))
    }
}
