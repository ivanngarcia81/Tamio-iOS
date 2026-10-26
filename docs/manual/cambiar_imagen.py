"""Cambia una captura dentro del PDF del manual sin rehacerlo.

Uso (con PyMuPDF: `python3 -m venv v && v/bin/pip install pymupdf`):

    v/bin/python -I docs/manual/cambiar_imagen.py ENTRADA.pdf SALIDA.pdf PAGINA N CAPTURA.png

PAGINA empieza en 1; N es la imagen dentro de la página (1 si solo hay una;
`--listar` las enseña con su tamaño). La captura se reduce al MISMO tamaño en
píxeles que la que sustituye y se guarda como JPEG, como las de origen, para
que la página quede igual. Al final compara todas las páginas con las de la
entrada y dice cuáles cambiaron: tienen que ser solo las que se tocaron.
"""
import subprocess, sys, tempfile, pathlib
import pymupdf

if len(sys.argv) == 3 and sys.argv[2] == "--listar":
    d = pymupdf.open(sys.argv[1])
    for i, p in enumerate(d):
        for n, img in enumerate(p.get_images(full=True), 1):
            info = d.extract_image(img[0])
            print(f"página {i+1} · imagen {n} · {info['width']}×{info['height']} · {p.get_image_rects(img[0])}")
    sys.exit()

entrada, salida, pagina, n, captura = sys.argv[1:6]
d = pymupdf.open(entrada)
meta = d.metadata
p = d[int(pagina) - 1]
xref = p.get_images(full=True)[int(n) - 1][0]
info = d.extract_image(xref)
jpg = pathlib.Path(tempfile.mkdtemp()) / "captura.jpg"
subprocess.run(["sips", "-s", "format", "jpeg", "-s", "formatOptions", "85",
                "-z", str(info["height"]), str(info["width"]), captura, "--out", str(jpg)],
               check=True, capture_output=True)
p.replace_image(xref, filename=str(jpg))
d.set_metadata(meta)  # título y autor («Tamio»), no los de PyMuPDF
d.save(salida, garbage=3, deflate=True)

o, s = pymupdf.open(entrada), pymupdf.open(salida)
distintas = [i + 1 for i in range(o.page_count)
             if o[i].get_pixmap(dpi=40).samples != s[i].get_pixmap(dpi=40).samples]
print("páginas que cambiaron:", distintas)
