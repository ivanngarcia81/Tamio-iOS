import SwiftUI

/// Hub de Secretaría para iPhone, fiel al handoff del 27-sep (opción 1a, al
/// estilo de Salud): la tarjeta del padrón activo, la de los próximos
/// compromisos y los seis mosaicos, con el Registro a lo ancho.
struct IPhoneSecretariaView: View {
    /// **Las dos cifras del hub se CARGAN, ya no se copian de la maqueta.**
    ///
    /// Iban como `MockMembresiaRepository.resumenPadron` y
    /// `MockAgendaRepository.pendientesCount`, leídos directamente y saltándose
    /// las fábricas. Con eso la primera pantalla de Secretaría seguía diciendo
    /// 236 de alta de 248 aunque entraras con la cuenta real y el padrón
    /// tuviera otras cifras: la maqueta no era el modo revisión, estaba
    /// clavada en el código.
    ///
    /// Ahora salen de `repositorioMembresia()` y `repositorioAgenda()`, que en
    /// modo revisión devuelven la maqueta y con sesión devuelven la base. Y
    /// `nil` mientras cargan: un guion se entiende, un cero inventado no.
    @State private var padron: MembresiaResumen?
    @State private var agenda: ResumenAgenda?
    /// **Las actas, contadas de verdad.** El hub enseñaba "Acta 2026-08 en
    /// borrador" con un badge de 1, escrito a mano en la maqueta y nunca
    /// enchufado. Lo cazó Iván: el badge decía 1 y la pantalla de Actas estaba
    /// vacía. Las cartas ya no se cuentan: su mosaico no lleva subtítulo.
    @State private var actas: [Acta] = []

    @Environment(SesionSupabase.self) private var sesion: SesionSupabase?
    @State private var cfg = ConfiguracionIglesiaViewModel.compartido
    private var permisos: Permisos {
        Permisos(rol: sesion?.perfil.rol ?? .administrador, iglesia: cfg.config)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                TarjetaHub { kpiPadron }

                // **Lo que hay que hacer va antes que lo que hay dónde mirar.**
                // Estaba al final, debajo de las siete filas de navegación, así
                // que había que bajar hasta el fondo para ver si algo vencía hoy
                // —y en el teléfono ni siquiera cabía sin desplazar—. Lo pidió
                // Iván señalando la pantalla.
                //
                // Va debajo del KPI y no encima: el número del padrón es el que
                // encabeza la sección y da el contexto; los compromisos son la
                // primera acción.
                if agenda != nil {
                    TarjetaHub { proximosCompromisos }
                }

                Text(L.t("Categorías de Secretaría", "Secretary Categories"))
                    .font(.system(size: 22, weight: .bold))
                    .tracking(-0.3)
                    .padding(.horizontal, 4)
                    .padding(.top, 8)
                    .accessibilityAddTraits(.isHeader)

                // **Las seis tienen su botón de volver.** Todas colgaban del hub
                // con `sinBotonVolver()`, cuya razón escrita era que el chevron
                // gasta una cápsula y que la pestaña de Secretaría lleva al mismo
                // sitio. Las dos salidas existen y funcionan —comprobado en las
                // seis: tocar la pestaña vuelve, y el gesto de borde también— pero
                // ninguna se VE. Una secretaria que entra a Actas no tiene por qué
                // deducir cómo se sale.
                //
                // Y el argumento de la cápsula solo valía para UNA. Contadas en el
                // teléfono con la app corriendo: Informes, Agenda, Servicios,
                // Actas y Cartas usan **una** cápsula cada una, con el lado
                // izquierdo vacío, y recuperaron el chevron el 5 de septiembre.
                // Membresía usaba cinco —lupa, selector de vista, filtros y `+`— y
                // el sistema **tiraba el `+` sin avisar**: se quedaba sin dar de
                // alta. Se resolvió bajando el alta a la lista, no acortando el
                // conteo del selector, que es lo único que dice cuántas personas
                // se ven y que la lista está filtrada. Ver `MembresiaView.barra`.
                // **Aquí estaba Mensajes, y la sección EQUIPO con ella.** La fila
                // no llevaba a ninguna parte —no había pantalla— y anunciaba dos
                // sin leer con un badge escrito a mano.
                //
                // No estaba pendiente: estaba retirada. El web la sustituyó por
                // `registro` y cerró el reemplazo el 26 de agosto de 2026
                // (`supabase/retiro-msg1-mensajes.sql`, "cerrar el reemplazo de
                // Mensajes y borrar"). Comprobado contra la base, no contra el
                // archivo: `public.mensajes` tiene siete filas y las siete están
                // marcadas como borradas. La tabla remota sigue existiendo vacía
                // a propósito, para que un iPad con la 1.2.11 no rompa su
                // sincronización, y se suelta cuando todos actualicen.
                //
                // Lo dijo Iván: "Mensaje no es necesario lo puedes eliminar".
                //
                // En su sitio va el Registro, que es lo que hace su trabajo. Y
                // hacía falta una puerta: la pantalla existe desde hace tiempo,
                // con su permiso propio, pero al único sitio desde el que se
                // llegaba era la barra lateral del iPad. En el teléfono no había
                // forma de abrirla.
                CuadriculaMosaicos(entradas: mosaicos, ancha: permisos.ve(.registro)
                    ? EntradaMosaico(MosaicoHub(icono: "list.bullet.rectangle",
                                                titulo: L.t("Registro", "Log"),
                                                degradado: .pizarra, ancho: true)) {
                          RegistroView()
                      }
                    : nil)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .background(Color(.systemGroupedBackground))
        .encabezadoNav(L.t("Secretaría", "Secretary"),
                       L.t("Padrón, servicios y documentos", "Roster, services & documents"))
        .navigationBarTitleDisplayMode(.inline)
        .task { await cfg.cargar() }
        .task { await cargarCifras() }
        // El hub enseña dos resúmenes que dependen de lo que baje: el padrón
        // activo y los próximos compromisos.
        .sincronizable { await cargarCifras() }
    }

    /// Los seis mosaicos, en el orden del handoff. Membresía solo si esta
    /// persona ve el padrón (ver `Permisos`); los demás, siempre.
    private var mosaicos: [EntradaMosaico] {
        var lista: [EntradaMosaico] = []
        if permisos.vePadron {
            lista.append(EntradaMosaico(MosaicoHub(icono: "person.text.rectangle",
                                                   titulo: L.t("Membresía", "Membership"),
                                                   degradado: .verde)) {
                MembresiaView()
            })
        }
        lista += [
            EntradaMosaico(MosaicoHub(icono: "chart.pie",
                                      titulo: L.t("Informes de membresía", "Membership reports"),
                                      degradado: .azul)) {
                InformesMembresiaView()
            },
            EntradaMosaico(MosaicoHub(icono: "calendar",
                                      titulo: L.t("Agenda", "Calendar"),
                                      degradado: .teal)) {
                AgendaView()
            },
            EntradaMosaico(MosaicoHub(icono: "checklist",
                                      titulo: L.t("Registro de servicios", "Service log"),
                                      degradado: .naranja)) {
                ServiciosView()
            },
            // La insignia solo cuando hay borradores: un "0" ocupa lo mismo
            // que un aviso y este mosaico avisa o calla.
            EntradaMosaico(MosaicoHub(icono: "doc.text",
                                      titulo: L.t("Actas", "Minutes"),
                                      degradado: .morado,
                                      badge: borradores > 0 ? borradores : nil)) {
                ActasView()
            },
            EntradaMosaico(MosaicoHub(icono: "envelope",
                                      titulo: L.t("Cartas y traslados", "Letters & transfers"),
                                      degradado: .cian)) {
                CartasView()
            },
        ]
        return lista
    }

    private func cargarCifras() async {
        padron = await repositorioMembresia().resumen()
        agenda = await repositorioAgenda().resumen()
        actas  = (try? await repositorioActas().lista()) ?? []
    }

    /// Lo que de verdad hay en Actas. **Un borrador es trabajo a medias**, así
    /// que se cuenta aparte: es lo que justifica el badge.
    private var borradores: Int { actas.filter { $0.estado == .borrador }.count }

    // MARK: - KPI Padrón

    private var kpiPadron: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L.t("PADRÓN ACTIVO", "ACTIVE ROSTER"))
                .font(.system(size: 13, weight: .semibold))
                .tracking(0.3)
                .foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(padron.map { "\($0.activos)" } ?? "—")
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Paleta.brand)
                Text(L.t("de alta", "enrolled"))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            // Las tres cifras salen del mismo resumen y cuadran entre sí: antes
            // este KPI decía 12 de alta y 14 en el directorio mientras
            // Membresía encabezaba 248 / 236.
            if let padron {
                Text(L.t("\(padron.total) en el directorio · \(padron.total - padron.activos) de baja o inactivos",
                         "\(padron.total) in directory · \(padron.total - padron.activos) removed or inactive"))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Próximos compromisos

    /// **Nada de aquí está escrito: todo sale de `ResumenAgenda`.**
    ///
    /// Estaba clavado en el handoff de agosto —el titular decía "MAÑANA ·
    /// 19:00" y debajo listaba "VIE 21" y "SÁB 22" con las abreviaturas en
    /// español aunque la app estuviera en inglés—, así que en septiembre
    /// anunciaba como "mañana" un viernes 21 que caía dentro de dos semanas, y
    /// contaba "En agosto" dos filas debajo de una Agenda que ya encabezaba
    /// septiembre. La "Escuela bíblica" del sábado 22 ni siquiera existía en la
    /// agenda: solo vivía aquí.
    ///
    /// El titular es el primero del resumen, no una selección propia: si la
    /// Agenda y el hub eligieran por su cuenta cuál es el próximo compromiso,
    /// tarde o temprano dirían cosas distintas. La 1a del handoff ya no lista
    /// los dos siguientes debajo: para eso está el mosaico de Agenda.
    @ViewBuilder
    private var proximosCompromisos: some View {
        if let agenda {
            if let proximo = agenda.proximo {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(proximo.titularCorto)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Paleta.aviso)
                        Text(proximo.evento.titulo)
                            .font(.headline)
                        if !proximo.evento.descripcion.isEmpty {
                            Text(proximo.evento.descripcion)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }

                    HStack(spacing: 0) {
                        statCell(L.t("Esta semana", "This week"), "\(agenda.estaSemana)")
                        Divider().frame(height: 30)
                        // El mes en curso por su nombre, no "agosto" a mano.
                        statCell(L.t("En \(L.mesSueltoEnCurso)", "In \(L.mesSueltoEnCurso)"),
                                 "\(agenda.pendientes)")
                        Divider().frame(height: 30)
                        statCell(L.t("Días al próximo", "Days to next"), "\(proximo.enDias)")
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(Color(.tertiarySystemFill),
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            } else {
                // Un mes sin nada pendiente es una respuesta, no un hueco.
                Text(L.t("Sin compromisos próximos este mes",
                         "Nothing scheduled for the rest of the month"))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func statCell(_ label: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .monospacedDigit()
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
    }
}
