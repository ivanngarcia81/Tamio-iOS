# El manual de uso

Los PDF publicados viven en **Tamio-app**, rama `pages`, `docs/manual/`, y se sirven en
`tamio.church/manual/` (`Tamio-Manual-de-uso.pdf` y `Tamio-User-Guide.pdf`; 41 páginas
cada uno los publicados, 44 con el capítulo de la 1.4). La app los abre desde `ManualDeUso.url` (`Tamio/Support/VersionApp.swift`).

## Las fuentes originales se perdieron

El manual se hizo el 25-oct (CONTEXTO §0.-54) con HTML y CSS impresos con Chrome sin
interfaz, y las capturas con una prueba de XCUITest. Todo eso quedó en la carpeta
temporal de aquella sesión y ya no existe. **Para cambiar texto o maquetación hay que
volver a montar el HTML**: lo más rápido es partir del texto del PDF (PyMuPDF lo saca
página a página) y de las imágenes que lleva dentro.

## Lo que sí se puede hacer sin ellas: cambiar una captura

Así se cambiaron el 26-oct las dos del capítulo 11 en inglés («Hechos» → «Acts»):

1. Escribir la prueba que llega a la pantalla en `PruebasDelManual.swift`.
2. Sacar la captura en el simulador, con la maqueta:
   `docs/manual/capturar.sh ipad testManualIPad en`
3. Cambiarla en el PDF (mismo tamaño en píxeles que la vieja):
   `cambiar_imagen.py Tamio-User-Guide.pdf nuevo.pdf 23 1 $TMPDIR/tamio-manual/ipad/ipad-servicio.png`
4. Mirar la página renderizada, copiar el PDF a Tamio-app `docs/manual/` y publicar
   (`git -C ~/Desktop/Tamio-app push origin pages`).

## Cambiar o añadir texto sin las fuentes

Así se añadió el 27-oct «Traer meses anteriores desde Excel» (`parche_importar_movimientos.py`):
el texto se escribe sobre el PDF publicado con PyMuPDF, con Helvetica Neue sacada de
`/System/Library/Fonts/HelveticaNeue.ttc` (fontTools), los tamaños y colores que dice
`get_text("dict")` y las líneas base de lo que ya hay. Dos trampas:

- **`page.wrap_contents()` antes de escribir.** El PDF de Chrome deja una matriz puesta al
  final de su contenido: sin encerrarlo, lo nuevo sale diminuto y boca abajo en una esquina.
- **Solo cabe donde la página tiene sitio.** Insertar páginas descuadra la numeración y el
  índice; un apartado nuevo va al pie de una página con hueco, y si no cabe, hay que rehacer
  el HTML.

Después: comparar el texto de todas las páginas con el publicado (solo deben cambiar las
tocadas), mirar las páginas renderizadas y publicar como arriba.

## Capítulos nuevos, con fuentes de verdad (3-nov)

Fondos (18), Presupuesto (19) y Exportar a QuickBooks (20) no cabían en los huecos, así que
se escribieron **en HTML dentro de `capitulos_nuevos.py`**, que es su fuente: Chrome sin
interfaz los imprime con la maqueta medida sobre el PDF publicado y el guion los pega antes de
Preguntas frecuentes (que pasa a ser la 21), rehace el índice a 21 filas, pone «Lo que la
iglesia dona» al pie de la página 12 y cambia el número de la última. Ninguna página vieja se
mueve. Pasos:

1. Capturas: `docs/manual/capturar.sh telefono testManualCapitulosNuevos es` (y `en`); pasarlas
   a JPEG de 644×1400 (`sips -s format jpeg -z 1400 644`), como las del resto del manual.
2. `python capitulos_nuevos.py <fuentes HN> <capturas> <PDF publicado> <salida> es|en`, con
   PyMuPDF y fontTools en un entorno aparte (HN.ttf y HN-Bold.ttf de la colección del sistema).
   **Siempre sobre el de 35 páginas** (Tamio-app `pages` en `9cf7ad7`: `git -C ~/Desktop/Tamio-app show
   9cf7ad7:docs/manual/Tamio-Manual-de-uso.pdf > viejo.pdf`), no sobre uno ya parchado: el guion
   lo comprueba (busca «CAPÍTULO 18» en la última).
3. Comparar el texto de las páginas 1–34 con el publicado (solo cambian la 2 y la 12), mirar
   las páginas renderizadas y publicar como arriba.

Para un capítulo nuevo más, lo mismo: una página HTML más en `paginas_es`/`paginas_en` y su
fila en `indice`. El número de Preguntas frecuentes sale solo.

### Cierre de mes (21), para la 1.4 (1-ene-2027)

- Capturas: `capturar.sh telefono testManualCierre es` (y `en`). Las de los capítulos 18–20 no
  hace falta repetirlas: `capitulos_nuevos.py --sacar <PDF publicado> <capturas> es|en` las saca
  tal cual del publicado.
- Preguntas frecuentes pasa a ser la 22 y el índice va a 22 filas.
- `CORRECCIONES`, en el mismo guion, cambia lo que dejó de ser verdad en las páginas 3, 31 y la
  última: ya hay «Crear cuenta» en la app (1.3.0) y el administrador se suscribe en ella (1.2.0).
- Comprobado contra el de 41 páginas: de la 1 a la 40 solo cambian la 2, la 3 y la 31.
- **Se publica cuando la 1.4 esté en la tienda**, no antes: el manual es uno para todas las
  versiones, y quien tenga la 1.3 buscaría una pantalla que no está.

## Reglas del manual

- **No dice dónde se paga** (3.1.3(f), `docs/APP-STORE.md`): la app lo abre, y cuenta como
  dicho por ella. Sí puede decir lo que se hace dentro de ella: «Crear cuenta»,
  «Suscribirse…» y «Gestionar suscripción».
- Ni el nombre ni el correo de Iván en ninguna captura: el perfil de ejemplo es «Abel
  Ramos» (`capturar.sh` lo parcha en la copia).
- En inglés la iglesia es «New Life Church», la maqueta en inglés.
- Los rótulos se copian de los `L.t` del código: el manual dice lo que dice la pantalla.
