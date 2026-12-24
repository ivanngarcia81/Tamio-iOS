import SwiftUI
import PhotosUI
import UIKit

/// **Registrar el depósito: el momento en que el dinero llega al banco.**
///
/// Antes esto era un `confirmationDialog` de dos botones que solo cambiaba un
/// estado. No había dónde guardar el recibo, ni la fecha real en que se fue al
/// banco, ni la referencia de la ventanilla — y la tarjeta "Ficha del banco"
/// apuntaba el NOMBRE del archivo elegido y tiraba el archivo.
///
/// Depositar y tener el recibo son el mismo momento en la vida real, así que
/// son el mismo paso aquí: esta hoja crea la fila de `depositos_bancarios` con
/// su comprobante dentro.
struct RegistrarDepositoView: View {
    @Environment(\.dismiss) private var dismiss

    let corte: Corte
    let onRegistrar: (DepositoBancario) -> Void

    @State private var fecha = Date()
    @State private var periodo: String
    @State private var referencia = ""
    /// El nombre del archivo YA COPIADO dentro de la app. Se escribe en cuanto
    /// se elige la foto, no al pulsar Registrar: si la hoja se cierra sola o la
    /// app se cae, el recibo ya está a salvo.
    @State private var archivo: String?
    @State private var vistaPrevia: UIImage?
    @State private var error: String?

    @State private var mostrarArchivos = false
    @State private var mostrarCamara = false
    @State private var fotoElegida: PhotosPickerItem?

    init(corte: Corte, onRegistrar: @escaping (DepositoBancario) -> Void) {
        self.corte = corte
        self.onRegistrar = onRegistrar
        _periodo = State(initialValue: corte.registro.periodo)
    }

    /// Solo hay cámara donde hay cámara: en el simulador y en un Mac no la hay,
    /// y ofrecer un botón que no abre nada es peor que no ofrecerlo.
    private var hayCamara: Bool {
        UIImagePickerController.isSourceTypeAvailable(.camera)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    filaResumen(L.t("Cuenta", "Account"), corte.registro.cuenta)
                    DatePicker(L.t("Fecha del depósito", "Deposit date"),
                               selection: $fecha, displayedComponents: .date)
                    Picker(L.t("Periodo", "Period"), selection: $periodo) {
                        ForEach(DepositosViewModel.periodosCercanos, id: \.self) {
                            Text(Fechas.periodoLegible($0)).tag($0)
                        }
                    }
                    filaResumen(L.t("Importe", "Amount"), Money.fmt(corte.montoTotal), fuerte: true)
                } header: {
                    Text(L.t("SE REGISTRA ASÍ", "RECORDED AS"))
                } footer: {
                    Text(L.t("El monto es la suma de los movimientos del corte; no se teclea.",
                             "The amount is the sum of the batch's entries; it isn't typed."))
                }
                if CandadoDeMeses.compartido.bloqueado(periodo: CandadoDeMeses.periodo(delDia: fecha)) {
                    Section { AvisoFechaCerrada(fecha: $fecha, que: L.t("Un depósito", "A deposit"), soloDia: true).filaSuelta() }
                }

                Section {
                    TextField(L.t("Número de operación o folio", "Operation or slip number"),
                              text: $referencia)
                } header: {
                    Text(L.t("REFERENCIA DEL BANCO", "BANK REFERENCE"))
                } footer: {
                    Text(L.t("Opcional. Es lo que permite encontrar el movimiento en el estado de cuenta.",
                             "Optional. It's what lets you find the entry on the bank statement."))
                }

                seccionRecibo
            }
            .navigationTitle(L.t("Registrar depósito", "Record deposit"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L.t("Cancelar", "Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L.t("Registrar", "Record")) { registrar() }
                        .fontWeight(.semibold).tint(Paleta.brand)
                        .disabled(CandadoDeMeses.compartido.bloqueado(periodo: CandadoDeMeses.periodo(delDia: fecha)))
                }
            }
            .fileImporter(isPresented: $mostrarArchivos,
                          allowedContentTypes: [.image, .pdf],
                          allowsMultipleSelection: false) { resultado in
                switch resultado {
                case .success(let urls):
                    if let url = urls.first { guardarArchivo(url) }
                case .failure(let e):
                    error = e.localizedDescription
                }
            }
            .fullScreenCover(isPresented: $mostrarCamara) {
                CamaraRecibo { imagen in guardarImagen(imagen) }
                    .ignoresSafeArea()
            }
            .onChange(of: fotoElegida) { _, nuevo in
                guard let nuevo else { return }
                Task {
                    if let datos = try? await nuevo.loadTransferable(type: Data.self),
                       let imagen = UIImage(data: datos) {
                        guardarImagen(imagen)
                    }
                    fotoElegida = nil
                }
            }
        }
        .hojaFormulario()
    }

    // MARK: - Recibo

    private var seccionRecibo: some View {
        Section {
            if archivo != nil {
                HStack(spacing: 10) {
                    if let vistaPrevia {
                        Image(uiImage: vistaPrevia)
                            .resizable().scaledToFill()
                            .frame(width: 44, height: 44)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    } else {
                        Image(systemName: "doc.fill").foregroundStyle(Paleta.brand)
                    }
                    Text(L.t("Recibo guardado", "Receipt saved"))
                        .font(.subheadline)
                    Spacer()
                    Button(L.t("Quitar", "Remove"), role: .destructive) {
                        if let archivo { RecibosLocales.borrar(archivo) }
                        archivo = nil
                        vistaPrevia = nil
                    }
                    .font(.caption)
                }
            } else {
                if hayCamara {
                    Button { mostrarCamara = true } label: {
                        Label(L.t("Tomar foto del recibo", "Take a photo of the receipt"),
                              systemImage: "camera.fill")
                    }
                }
                PhotosPicker(selection: $fotoElegida, matching: .images) {
                    Label(L.t("Elegir del carrete", "Choose from the library"),
                          systemImage: "photo.on.rectangle")
                }
                Button { mostrarArchivos = true } label: {
                    Label(L.t("Buscar en Archivos", "Browse Files"), systemImage: "folder")
                }
            }
            if let error {
                Text(error).font(.caption).foregroundStyle(Paleta.negativo)
            }
        } header: {
            Text(L.t("RECIBO DEL BANCO", "BANK RECEIPT"))
        } footer: {
            Text(L.t("Se guarda en el teléfono al instante y sube cuando haya señal. La foto se hace en el banco, que es donde peor cobertura hay, y el papel no se puede volver a pedir.",
                     "It's saved on the phone right away and uploads when there's signal. The photo is taken at the bank, where coverage is worst, and the paper can't be asked for twice."))
        }
    }

    private func filaResumen(_ etiqueta: String, _ valor: String,
                             fuerte: Bool = false) -> some View {
        HStack {
            Text(etiqueta).foregroundStyle(.secondary)
            Spacer()
            Text(valor).fontWeight(fuerte ? .bold : .regular).monospacedDigit()
        }
    }

    // MARK: - Guardar

    private func guardarArchivo(_ url: URL) {
        do {
            let nombre = try RecibosLocales.guardar(desde: url)
            archivo = nombre
            if let datos = try? Data(contentsOf: RecibosLocales.url(nombre) ?? url) {
                vistaPrevia = UIImage(data: datos)
            }
            error = nil
        } catch { self.error = error.localizedDescription }
    }

    private func guardarImagen(_ imagen: UIImage) {
        do {
            archivo = try RecibosLocales.guardar(imagen: imagen)
            vistaPrevia = imagen
            error = nil
        } catch { self.error = error.localizedDescription }
    }

    private func registrar() {
        onRegistrar(DepositoBancario(
            id: UUID().uuidString,
            fecha: DepositosViewModel.textoFecha(fecha),
            periodo: periodo,
            monto: corte.montoTotal,
            cuenta: corte.registro.cuenta,
            referencia: referencia.trimmingCharacters(in: .whitespacesAndNewlines),
            archivoLocal: archivo))
        dismiss()
    }
}

/// La cámara, envuelta para SwiftUI. `UIImagePickerController` y no
/// `.camera` de PhotosPicker porque PhotosPicker solo lee del carrete: para
/// fotografiar el recibo en la ventanilla hace falta abrir la cámara.
struct CamaraRecibo: UIViewControllerRepresentable {
    @Environment(\.dismiss) private var dismiss
    let onFoto: (UIImage) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let c = UIImagePickerController()
        c.sourceType = .camera
        c.delegate = context.coordinator
        return c
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinador { Coordinador(self) }

    final class Coordinador: NSObject, UIImagePickerControllerDelegate,
                             UINavigationControllerDelegate {
        private let padre: CamaraRecibo
        init(_ padre: CamaraRecibo) { self.padre = padre }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info:
                                   [UIImagePickerController.InfoKey: Any]) {
            if let imagen = info[.originalImage] as? UIImage { padre.onFoto(imagen) }
            padre.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            padre.dismiss()
        }
    }
}

// MARK: - El comprobante de un movimiento

extension View {
    /// El comprobante de un movimiento, de donde la persona lo tenga: la
    /// cámara, el carrete o Archivos. Solo se abría Archivos, y mucha gente
    /// guarda el recibo como foto y no como archivo (Iván, 27-oct). Lo usan la
    /// hoja de alta, la ficha, el ⋯ de la tarjeta y Por revisar.
    ///
    /// Va por `item` porque el carrete y Archivos se abren DESPUÉS de cerrarse
    /// el diálogo: quien llama suelta su estado al instante y es el
    /// modificador el que recuerda a qué movimiento iba el comprobante hasta
    /// que llega. Con un Bool atado al diálogo, el ⋯ de la tarjeta olvidaba el
    /// movimiento antes de que se eligiera nada.
    func elegirComprobante<Item>(item: Binding<Item?>,
                                 alElegir: @escaping (Item, Result<URL, Error>) -> Void) -> some View {
        modifier(ElegirComprobante(item: item, alElegir: alElegir))
    }

    func elegirComprobante(isPresented: Binding<Bool>,
                           alElegir: @escaping (Result<URL, Error>) -> Void) -> some View {
        elegirComprobante(item: Binding<Bool?>(get: { isPresented.wrappedValue ? true : nil },
                                               set: { isPresented.wrappedValue = $0 != nil })) { _, resultado in
            alElegir(resultado)
        }
    }
}

private struct ElegirComprobante<Item>: ViewModifier {
    @Binding var item: Item?
    let alElegir: (Item, Result<URL, Error>) -> Void

    @State private var pendiente: Item?
    @State private var dialogo = false
    @State private var camara = false
    @State private var carrete = false
    @State private var archivos = false
    @State private var foto: PhotosPickerItem?

    func body(content: Content) -> some View {
        content
            .onChange(of: item != nil) { _, hay in
                guard hay, let elegido = item else { return }
                pendiente = elegido
                item = nil
                dialogo = true
            }
            .confirmationDialog(L.t("Adjuntar comprobante", "Attach receipt"),
                                isPresented: $dialogo, titleVisibility: .visible) {
                // Solo hay cámara donde hay cámara: en el simulador no la hay,
                // y un botón que no abre nada es peor que no tenerlo.
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button(L.t("Tomar foto", "Take photo")) { camara = true }
                }
                Button(L.t("Elegir de Fotos", "Choose from Photos")) { carrete = true }
                Button(L.t("Buscar en Archivos", "Browse Files")) { archivos = true }
                Button(L.t("Cancelar", "Cancel"), role: .cancel) {}
            }
            .fullScreenCover(isPresented: $camara) {
                CamaraRecibo { entregar(Self.archivo(de: $0)) }
                    .ignoresSafeArea()
            }
            .photosPicker(isPresented: $carrete, selection: $foto, matching: .images)
            .onChange(of: foto) { _, nuevo in
                guard let nuevo else { return }
                foto = nil
                Task { @MainActor in
                    // Una foto del carrete puede estar solo en iCloud: la
                    // espera es la de bajarla, no la de subirla.
                    do {
                        guard let datos = try await nuevo.loadTransferable(type: Data.self),
                              let imagen = UIImage(data: datos) else {
                            throw Self.error(L.t("No se pudo leer la foto.", "The photo could not be read."))
                        }
                        entregar(Self.archivo(de: imagen))
                    } catch {
                        entregar(.failure(error))
                    }
                }
            }
            .fileImporter(isPresented: $archivos,
                          allowedContentTypes: [.image, .pdf],
                          allowsMultipleSelection: false) { resultado in
                switch resultado {
                case .success(let urls):
                    if let url = urls.first { entregar(.success(url)) }
                case .failure(let error):
                    entregar(.failure(error))
                }
            }
    }

    private func entregar(_ resultado: Result<URL, Error>) {
        guard let pendiente else { return }
        self.pendiente = nil
        alElegir(pendiente, resultado)
    }

    /// La foto pasa a JPEG en un archivo temporal, que es lo que sube el
    /// almacén de comprobantes, con un nombre legible porque la hoja de alta lo
    /// enseña. **Se achica a 2400 px por el lado largo:** el bucket corta en
    /// 10 MB y una foto de 48 MP en JPEG los pasa; un recibo se lee igual, y
    /// subir menos es lo que importa con poca señal.
    private static func archivo(de imagen: UIImage) -> Result<URL, Error> {
        Result {
            let lado = max(imagen.size.width, imagen.size.height)
            let factor = min(1, 2400 / max(lado, 1))
            let tamano = CGSize(width: (imagen.size.width * factor).rounded(),
                                height: (imagen.size.height * factor).rounded())
            let formato = UIGraphicsImageRendererFormat()
            formato.scale = 1
            let chica = UIGraphicsImageRenderer(size: tamano, format: formato).image { _ in
                imagen.draw(in: CGRect(origin: .zero, size: tamano))
            }
            guard let datos = chica.jpegData(compressionQuality: 0.85) else {
                throw error(L.t("No se pudo preparar la imagen.", "The image could not be prepared."))
            }
            let carpeta = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: carpeta, withIntermediateDirectories: true)
            let url = carpeta.appendingPathComponent(L.t("Foto del recibo", "Receipt photo") + ".jpg")
            try datos.write(to: url, options: .atomic)
            return url
        }
    }

    private static func error(_ texto: String) -> NSError {
        NSError(domain: "Comprobante", code: 1, userInfo: [NSLocalizedDescriptionKey: texto])
    }
}
