# Resumen del chat · 2 y 3 de noviembre de 2026

**Para entrar en el chat siguiente:**
«revisa el repo de Tamio-iOS, rama mac-target, lee docs/SIGUIENTE-CHAT.md y sigamos»

El detalle está en `docs/CONTEXTO.md` §0.-65 y §0.-66.

## Estado al cerrar

- `mac-target` EMPUJADA en `4ad5d87`. main, liquid-glass, plaid y tarjetas-iphone siguen en `725811c`.
- iPhone, iPad y Mac de Iván: versión Debug de `4ad5d87` instalada (el Mac en `/Applications`, con icono). Las tres arrancan.
- iOS 1.1.0 y Mac 1.1.0 (2026110201): SUBIDAS por Iván a App Store Connect el 3-nov. La siguiente build tiene que ser mayor que 2026110201.
- DMG de la Mac 1.1.0: notarizado y PUBLICADO en tamio.church (release `v1.0.0` de Tamio-app). El archivo bajado desde la web es el mismo (hash comprobado).
- Manual de 41 páginas: PUBLICADO en tamio.church/manual (Tamio-app `pages` en `42a9cf6`, hash comprobado).

## Lo que se hizo

1. **Versiones 1.1.0** (de `507c450`): fondos, presupuesto, QuickBooks y los papeles de los donativos no estaban en ninguna versión publicada.
   - iOS en `~/Desktop/Tamio-ipa/Tamio.ipa`; Mac en `~/Desktop/Tamio-mac/Tamio.pkg` (universal, con icono). Las 1.0.10 y 1.0.9, en `anterior-2026102701`.
   - El DMG para el web, en `~/Desktop/Tamio-mac/subir/Tamio_universal.dmg`.
   - What's New en español e inglés, distinto para iOS y Mac (§0.-65).
2. **El manual** (Tamio-app `42a9cf6`):
   - Capítulos nuevos 18 Fondos, 19 Presupuesto y 20 Exportar a QuickBooks, con capturas del iPhone. Preguntas frecuentes pasa a ser la 21.
   - El índice, rehecho a 21 filas. En la página 12, «Lo que la iglesia dona»: el comprobante de donativo entregado y la frase del IRS.
   - Ninguna página vieja se movió: el texto de las demás es igual al publicado.
   - **Esta vez hay fuentes**: `docs/manual/capitulos_nuevos.py`, con el método en `docs/manual/LEEME.md`.
   - Las capturas nuevas no llevan el nombre de Iván: el tesorero de ejemplo firma «Samuel Ortiz».
3. **Reportes del iPhone** (`8bc7f19`): con fondos, las tarjetas no cabían; tapaban el título y dejaban «Exportar para QuickBooks…» debajo de la barra de pestañas, sin forma de llegar. Ahora se desplazan. Visto en el simulador. **La 1.1.0 subida no lo lleva.**

4. **Reportes del iPhone, rehecho** (`6bb4575`, 3-nov, noche): el estante de hojas del diseño «C · Paper shelf». Banda del mes arriba y una hoja por reporte con miniaturas de datos reales. Visto en el simulador en todos los estados; instalado en el iPhone. El iPad y el Mac no cambian. Detalle en CONTEXTO §0.-67. Tampoco va en la 1.1.0.

Después de esto, `mac-target` quedó EMPUJADA en `6bb4575`.

## Pendiente

- Decidir sobre la 1.1.0: retirarla de revisión y mandar una 1.1.1 con el arreglo de Reportes y el estante (lo recomendado), o dejarla salir y meter el arreglo en la siguiente.
- Opcional: limpiar en la Iglesia de prueba las lápidas y las filas de `registro` que dejan las pruebas.
