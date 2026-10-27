"""El manual con «Importar movimientos (CSV)» (27-oct-2026), sin las fuentes.

Las fuentes HTML del manual se perdieron (LEEME.md), así que el texto nuevo se
escribe directamente en el PDF publicado, con la misma letra (Helvetica Neue,
sacada de /System/Library/Fonts/HelveticaNeue.ttc), los mismos tamaños y
colores, y alineado con las líneas base de lo que ya hay:

  · página 2 (índice): el capítulo 4 añade «importar»;
  · página 10 (capítulo 4): apartado nuevo «Traer meses anteriores desde
    Excel», debajo de «Recurrentes», donde la página tenía sitio;
  · página 30 (Ajustes › General): la línea de Datos nombra los movimientos.

Uso (PyMuPDF y fontTools en un entorno aparte):
    python parche_importar_movimientos.py <dir fuentes> <entrada.pdf> <salida.pdf> es|en
donde <dir fuentes> tiene HN.ttf y HN-Bold.ttf extraídas de la colección.
"""
import sys
import pymupdf

TEAL = (0x0F / 255, 0x5F / 255, 0x63 / 255)
TINTA = (0x1D / 255, 0x23 / 255, 0x26 / 255)
GRIS = (0x5B / 255, 0x64 / 255, 0x68 / 255)

TEXTOS = {
    "es": {
        "indice_viejo": "Registrar, corregir, comprobantes, recurrentes",
        "indice_nuevo": "Registrar, corregir, comprobantes, recurrentes, importar",
        "ancla": "Recurrentes",
        "titulo": "Traer meses anteriores desde Excel",
        "cuerpo": [
            ("Si llevabas la tesorería en Excel u otro programa, ve a ", 0),
            ("Ajustes › Datos", 1), (" (en la Mac, el menú ", 0), ("Archivo", 1),
            (") y elige ", 0), ("Importar movimientos", 1),
            (". Basta con la fecha y el importe: en una sola columna, con los gastos en negativo, o en ", 0),
            ("Entradas", 1), (" y ", 0), ("Salidas", 1),
            (". Antes de guardar, Tamio te enseña lo que entra y lo que sale; las categorías que no "
             "conoce las creas o las emparejas con una tuya. Los ingresos entran como ya depositados, "
             "Por revisar no pide su recibo y, si algo sale mal, ", 0),
            ("Deshacer", 1), (" lo da de baja entero.", 0),
        ],
        "datos_viejo": ": importar personas y aportes desde CSV (capítulo 5).",
        "datos_nuevo": ": importar personas, aportes, ingresos y gastos desde CSV (capítulos 4 y 5).",
        "datos_rotulo": "Datos",
    },
    "en": {
        "indice_viejo": "Record, correct, receipts, recurring",
        "indice_nuevo": "Record, correct, receipts, recurring, import",
        "ancla": "Recurring",
        "titulo": "Bring in past months from Excel",
        "cuerpo": [
            ("If you kept the books in Excel or another program, go to ", 0),
            ("Settings › Data", 1), (" (on the Mac, the ", 0), ("File", 1),
            (" menu) and choose ", 0), ("Import transactions", 1),
            (". Date and amount are enough: in one column, with expenses negative, or in ", 0),
            ("Money in", 1), (" and ", 0), ("Money out", 1),
            (". Before saving, Tamio shows you what comes in and what goes out; categories it "
             "doesn’t know you create or match to one of yours. Income comes in as already "
             "deposited, To review doesn’t ask for its receipt and, if something goes wrong, ", 0),
            ("Undo", 1), (" removes the whole import.", 0),
        ],
        "datos_viejo": ": import people and gifts from CSV (chapter 5).",
        "datos_nuevo": ": import people, gifts, income and expenses from CSV (chapters 4 and 5).",
        "datos_rotulo": "Data",
    },
}


def lineas(pagina):
    for b in pagina.get_text("dict")["blocks"]:
        for l in b.get("lines", []):
            yield l


def borrar(pagina, rect):
    # Sin relleno: el fondo se queda como estaba; solo se va el texto.
    pagina.add_redact_annot(rect, fill=False)
    pagina.apply_redactions(images=pymupdf.PDF_REDACT_IMAGE_NONE,
                            graphics=pymupdf.PDF_REDACT_LINE_ART_NONE)


def escribir(pagina, trozos, x, y, normal, negrita, tam, colores):
    """Trozos (texto, estilo) en una línea desde (x, línea base y)."""
    # El PDF de Chrome deja una matriz puesta al final de su contenido (y
    # invertida, a escala): sin encerrarlo antes, lo nuevo salía diminuto y
    # boca abajo en una esquina.
    if not pagina.is_wrapped:
        pagina.wrap_contents()
    for texto, estilo in trozos:
        f = negrita if estilo else normal
        tw = pymupdf.TextWriter(pagina.rect)
        tw.append((x, y), texto, font=f, fontsize=tam)
        tw.write_text(pagina, color=colores[estilo])
        x += f.text_length(texto, fontsize=tam)


def partir(trozos, ancho, normal, negrita, tam):
    """Corta en renglones de `ancho` puntos, palabra a palabra."""
    palabras = []
    for texto, estilo in trozos:
        for i, p in enumerate(texto.split(" ")):
            if i > 0:
                palabras.append((" ", estilo))
            if p:
                palabras.append((p, estilo))
    renglones, actual, usado = [], [], 0.0
    for p, estilo in palabras:
        f = negrita if estilo else normal
        w = f.text_length(p, fontsize=tam)
        if p != " " and usado + w > ancho and actual:
            while actual and actual[-1][0] == " ":
                actual.pop()
            renglones.append(actual)
            actual, usado = [], 0.0
        if p == " " and not actual:
            continue
        actual.append((p, estilo))
        usado += w
    if actual:
        renglones.append(actual)
    return renglones


def main():
    fuentes, entrada, salida, idioma = sys.argv[1:5]
    t = TEXTOS[idioma]
    normal = pymupdf.Font(fontfile=f"{fuentes}/HN.ttf")
    negrita = pymupdf.Font(fontfile=f"{fuentes}/HN-Bold.ttf")
    doc = pymupdf.open(entrada)

    # 1. Índice: la descripción del capítulo 4, alineada a la derecha como estaba.
    p = doc[1]
    l = next(l for l in lineas(p) if "".join(s["text"] for s in l["spans"]) == t["indice_viejo"])
    s = l["spans"][0]
    derecha, base, tam = s["bbox"][2], s["origin"][1], s["size"]
    borrar(p, pymupdf.Rect(s["bbox"]))
    ancho = normal.text_length(t["indice_nuevo"], fontsize=tam)
    escribir(p, [(t["indice_nuevo"], 0)], derecha - ancho, base, normal, negrita, tam, {0: GRIS})

    # 2. Capítulo 4: el apartado nuevo, con el mismo ritmo que «Recurrentes».
    p = doc[9]
    todas = list(lineas(p))
    i = next(k for k, l in enumerate(todas) if "".join(s["text"] for s in l["spans"]) == t["ancla"])
    titulo, previa, primera = todas[i], todas[i - 1], todas[i + 1]
    ultima = max((l for l in todas if l["bbox"][3] < 740), key=lambda l: l["bbox"][3])
    salto_titulo = titulo["spans"][0]["origin"][1] - previa["spans"][0]["origin"][1]
    salto_cuerpo = primera["spans"][0]["origin"][1] - titulo["spans"][0]["origin"][1]
    paso = 16.5
    x0 = titulo["spans"][0]["origin"][0]
    tam_titulo, tam_cuerpo = titulo["spans"][0]["size"], primera["spans"][0]["size"]
    y = ultima["spans"][0]["origin"][1] + salto_titulo
    escribir(p, [(t["titulo"], 1)], x0, y, normal, negrita, tam_titulo, {1: TEAL})
    y += salto_cuerpo
    renglones = partir(t["cuerpo"], 558 - x0, normal, negrita, tam_cuerpo)
    for r in renglones:
        escribir(p, r, x0, y, normal, negrita, tam_cuerpo, {0: TINTA, 1: TEAL})
        y += paso
    assert y - paso < 750, f"el apartado no cabe: termina en {y - paso}"

    # 3. Ajustes › General: la línea de Datos.
    p = doc[29]
    l = next(l for l in lineas(p) if "".join(s["text"] for s in l["spans"]).startswith(t["datos_rotulo"] + ":"))
    rotulo, resto = l["spans"][0], l["spans"][1]
    assert resto["text"] == t["datos_viejo"], resto["text"]
    borrar(p, pymupdf.Rect(resto["bbox"]))
    escribir(p, [(t["datos_nuevo"], 0)], resto["origin"][0], resto["origin"][1],
             normal, negrita, resto["size"], {0: TINTA})

    doc.subset_fonts()
    doc.save(salida, garbage=4, deflate=True)
    print(f"{salida}: apartado de {len(renglones)} renglones, termina en y={y - paso:.0f}")


if __name__ == "__main__":
    main()
