# El manual de uso

Los PDF publicados viven en **Tamio-app**, rama `pages`, `docs/manual/`, y se sirven en
`tamio.church/manual/` (`Tamio-Manual-de-uso.pdf` y `Tamio-User-Guide.pdf`, 35 páginas
cada uno). La app los abre desde `ManualDeUso.url` (`Tamio/Support/VersionApp.swift`).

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

## Reglas del manual

- **No dice dónde se paga** (3.1.3(f), `docs/APP-STORE.md`): la app lo abre, y cuenta como
  dicho por ella. Usa las frases de la ficha: «Tamio se contrata por iglesia, y la cuenta se
  crea desde tamio.church» y «Aquí el plan solo se consulta».
- Ni el nombre ni el correo de Iván en ninguna captura: el perfil de ejemplo es «Abel
  Ramos» (`capturar.sh` lo parcha en la copia).
- En inglés la iglesia es «New Life Church», la maqueta en inglés.
- Los rótulos se copian de los `L.t` del código: el manual dice lo que dice la pantalla.
