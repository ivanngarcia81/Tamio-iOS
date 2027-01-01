import Foundation
import GRDB
import Supabase

/// Frontera de datos de la configuración institucional.
protocol ConfiguracionIglesiaRepository {
    /// `nil` si la ficha todavía no ha bajado a este aparato. **No es una
    /// ficha vacía**: confundirlas vació la Iglesia de prueba el 1-ene-2027.
    func cargar() async throws -> ConfiguracionIglesia?
    /// `leida` es la ficha de la que se partió: se guarda solo lo que cambió
    /// respecto a ella, sobre lo que haya ahora en la base.
    func guardar(_ c: ConfiguracionIglesia, leida: ConfiguracionIglesia) async throws
    /// Los dos permisos del rol Tesorería. **No pasa por la cola de subida.**
    ///
    /// Es la excepción al "escribe local y ya sale cuando haya señal", y a
    /// propósito: quien decide si un permiso cambia es el servidor —el RPC
    /// rechaza a quien no sea administrador— y un permiso que se pinta
    /// encendido en el teléfono y luego se cae solo es peor que uno lento,
    /// porque quien lo tocó se va creyendo que lo dejó puesto. Primero el
    /// servidor, y solo si acepta se escribe el espejo local.
    func fijarPermisos(vePadron: Bool, puedeEliminar: Bool) async throws
}

/// Guarda en el teléfono y encola para subir, igual que los movimientos: se
/// puede corregir el domicilio de la iglesia sin señal y sale cuando la haya.
struct OfflineConfiguracionIglesiaRepository: ConfiguracionIglesiaRepository {

    private var cola: DatabaseQueue { BaseLocal.compartida.cola }

    func cargar() async throws -> ConfiguracionIglesia? {
        let fila = try await cola.read { db in
            try IglesiaFila.fetchOne(db, key: churchIdActivo)
        }
        return fila?.configuracion
    }

    func fijarPermisos(vePadron: Bool, puedeEliminar: Bool) async throws {
        // Solo lectura: ver `SoloLectura`. Esto no pasa por la cola de salida.
        try SoloLectura.comprobar()
        struct Args: Encodable {
            let pVePadron: Bool
            let pPuedeEliminar: Bool
            enum CodingKeys: String, CodingKey {
                case pVePadron      = "p_ve_padron"
                case pPuedeEliminar = "p_puede_eliminar"
            }
        }
        try await supabase
            .rpc("fijar_permisos_tesoreria",
                 params: Args(pVePadron: vePadron, pPuedeEliminar: puedeEliminar))
            .execute()

        // El espejo local, solo ahora. Se escribe a mano y sin encolar nada:
        // estas dos columnas no viajan en el `update` general de la iglesia.
        try await cola.write { db in
            try db.execute(sql: """
                update iglesia set tesoreroVePadron = ?, tesoreroPuedeEliminar = ?
                where id = ?
                """, arguments: [vePadron, puedeEliminar, churchIdActivo])
        }
    }

    func guardar(_ c: ConfiguracionIglesia, leida: ConfiguracionIglesia) async throws {
        try await cola.write { db in
            // Sin fila no hay ficha que corregir: aún no ha bajado, y escribir
            // una aquí la subiría entera encima de la del servidor.
            guard let fila = try IglesiaFila.fetchOne(db, key: churchIdActivo) else { return }
            // Lo cambiado aquí, sobre lo que hay AHORA: entre la lectura y este
            // guardado pudo bajar una ficha más nueva que la de la memoria.
            let final = CamposIglesia.mezclar(c, leida: leida, sobre: fila.configuracion)
            guard final != fila.configuracion else { return }
            // La base se conserva: es lo que se sabe del servidor, y editar
            // la ficha no lo cambia. Sin ella, la subida no sabría qué campos
            // se tocaron aquí y los mandaría todos.
            try IglesiaFila(id: churchIdActivo, final, base: fila.base).save(db)
            // Una sola operación pendiente por iglesia: al servidor solo le
            // importa cómo quedó, no por cuántas ediciones pasó.
            let previa = try OperacionPendiente
                .filter(Column("entidad") == "iglesia")
                .fetchOne(db)
            try OperacionPendiente
                .filter(Column("entidad") == "iglesia")
                .deleteAll(db)
            var op = OperacionPendiente(id: nil, entidad: "iglesia",
                                        registroId: churchIdActivo,
                                        operacion: OperacionPendiente.Operacion.actualizar.rawValue,
                                        creadoEn: previa?.creadoEn ?? Date().timeIntervalSince1970,
                                        intentos: 0, ultimoError: nil)
            try op.insert(db)
        }
    }
}

/// En modo revisión no hay sesión ni base que sincronizar: se recuerda en
/// memoria para poder recorrer la pantalla y ver los documentos con datos.
struct MockConfiguracionIglesiaRepository: ConfiguracionIglesiaRepository {
    /// **En inglés es la iglesia del revisor de Apple**: «New Life Church», en
    /// Houston, como la que ve al entrar con su cuenta (`docs/demo-revision.sql`,
    /// pasada al inglés el 24-sep). Las capturas en inglés de la ficha salen de
    /// aquí, y el revisor tiene que reconocer en ellas la iglesia que abre.
    /// `L.t` se resuelve una vez, al nacer el almacén: el idioma es el del
    /// arranque.
    private static var almacen = ConfiguracionIglesia(
        nombre: L.t("Iglesia Nueva Vida", "New Life Church"),
        direccion: L.t("Av. Constitución 1234", "1842 Main St"),
        ciudad: L.t("Monterrey", "Houston"), estado: L.t("Nuevo León", "Texas"),
        pais: L.t("México", "United States"),
        codigoPostal: L.t("64000", "77002"), idFiscal: L.t("INV010203AB4", "12-3456789"),
        telefono: L.t("81 1234 5678", "(713) 555-0100"),
        correo: L.t("contacto@nuevavida.mx", "contact@example.com"),
        pieInstitucional: L.t("Asociación Religiosa registrada", "New Life Church · Houston, TX"),
        // **"Pastor Abel Ramos", que es quien la maqueta dice que es.** Aquí
        // ponía "Samuel Ruvalcaba", el apellido de la familia ficticia que Iván
        // mandó borrar el 6 de septiembre —"la familia Rubalcaba es ficticio lo
        // puedes borrar"— y que el §6 de `docs/CONTEXTO.md` da por "borrada del
        // todo": sobrevivió este.
        //
        // Y no era solo un resto: contradecía al resto de la maqueta, que
        // nombra al pastor "Pastor Abel Ramos" en cinco sitios —las cuatro
        // actas y quien predica en el culto—. Con dos nombres distintos, las
        // tres comparaciones de `SecretariaPDF` y `ReportePDF` que buscan la
        // firma del pastor (`acta.preside == iglesia.pastorNombre`,
        // `carta.firma == iglesia.pastorNombre`) no casaban NUNCA en modo
        // revisión, así que la rúbrica no se probaba con la maqueta.
        pastorNombre: "Pastor Abel Ramos",
        tesoreroNombre: "Iván García",
        secretarioNombre: "Lucía Márquez"
    )

    func cargar() async throws -> ConfiguracionIglesia? { Self.almacen }
    func guardar(_ c: ConfiguracionIglesia, leida: ConfiguracionIglesia) async throws { Self.almacen = c }

    func fijarPermisos(vePadron: Bool, puedeEliminar: Bool) async throws {
        Self.almacen.tesoreroVePadron = vePadron
        Self.almacen.tesoreroPuedeEliminar = puedeEliminar
    }
}

func repositorioConfiguracionIglesia() -> ConfiguracionIglesiaRepository {
    ModoRevision.sinLogin
        ? MockConfiguracionIglesiaRepository()
        : OfflineConfiguracionIglesiaRepository()
}
