# Resumen del chat · 22 al 25 de octubre de 2026

**Para entrar en el chat siguiente:**
«revisa el repo de Tamio-iOS, rama mac-target, lee docs/SIGUIENTE-CHAT.md y sigamos»

El detalle está en `docs/CONTEXTO.md` §0.-51, §0.-52 y §0.-53.

## Estado al cerrar

- Las cinco ramas de Tamio-iOS (mac-target, main, liquid-glass, plaid, tarjetas-iphone) están en `6c84b4c`, empujadas a GitHub.
- iPhone y iPad de Iván: versión Debug de `e4908e3` instalada.
- iOS 1.0.6: aprobada por Apple.
- iOS 1.0.7 (2026102301): PUBLICADA. La siguiente build de iOS tiene que ser mayor que 2026102301.
- Mac 1.0.7 (2026102401): el paquete está en `~/Desktop/Tamio-mac/Tamio.pkg` y **falta subirlo** a App Store Connect. La siguiente build de Mac tiene que ser mayor que 2026102401.
- DMG de la Mac 1.0.7: notarizado y PUBLICADO en tamio.church (release `v1.0.0` de Tamio-app). El archivo bajado desde la web es el mismo (hash comprobado).
- Panel de administración: PUBLICADO en https://tamio.church/admin

## Lo que se hizo

1. **Depósitos, segunda firma** (`f60673a`): tras depositar, la ficha del iPhone ya enseña la firma. La firma sube al momento y «Quitar la firma» llega al servidor.
2. **Campos vaciados** (`9c08e49`): borrar un campo (concepto, teléfono, quién dirige, la persona de un puesto…) ya se guarda vacío también en el servidor. Se hace con `@NuloExplicito` en `MotorSincronizacion.swift`.
3. **Agenda del iPhone** (`89a8877`): cada actividad tiene un círculo al final para marcarla hecha o desmarcarla.
4. **Letra grande de accesibilidad** (`1b63a05`): los controles de arriba (pestañas, filtros, periodo, Banco) ya no se desbordan.
5. **Actividad sin hora y barra del iPad** (`36bb8db`): una actividad sin hora se queda sin hora al guardarla, y la barra lateral del iPad tiene tope de letra.
6. **Segunda firma a pantalla entera** (`e4908e3`):
   - En el iPad, la hoja dejaba ver detrás el total del corte, que es justo lo que no debe ver quien vuelve a contar. Ahora tapa la pantalla entera.
   - Prueba nueva: `SegundaFirmaTapaElTotalUITests`, verde en iPad e iPhone.
   - La Mac no tiene segunda firma.
7. **Panel de cortesías** en tamio.church/admin:
   - Entras con tu cuenta de Tamio desde el teléfono. Ves las iglesias, quién paga, sus personas y cuánto usan la app.
   - Puedes dar, cambiar o terminar cortesías, o invitar a un pastor nuevo con la cortesía ya puesta.
   - La página está en la rama `pages` de Tamio-app (`231fa3a`).
   - La función `admin-tamio` está desplegada en Supabase y su código está en `main` de Tamio-app (`c7f52e3`). Solo obedece al correo ig07644@gmail.com.
   - La tabla `cortesias` y `admin_uso_por_iglesia()` están en la migración de `supabase/migrations/` de Tamio-iOS.
   - Cortesía **para siempre** = `sub_estado 'cortesia'`.
   - Cortesía **hasta una fecha** = `'activa'` con `sub_vence` más una fila en `cortesias`.
   - **Terminar** = `'vencida'` desde hoy: 10 días de gracia y luego solo lectura.
8. **Versiones:** IPA iOS 1.0.7, paquete Mac 1.0.7 y DMG 1.0.7, todos hechos en una copia limpia del repo y revisados por dentro.

## Pendiente

- Subir `~/Desktop/Tamio-mac/Tamio.pkg` (Mac 1.0.7). «Novedades» de la Mac:
  - es: «Completar datos…» en las cartas · quien predica en un solo lugar · vaciar un campo se guarda en todos los aparatos · mejoras de estabilidad.
  - en: «Complete details…» in letters · who preaches recorded in one place · clearing a field syncs to all devices · stability improvements.
- Queda la iglesia de prueba «PRUEBA Iglesia cortesía» (`495fe090…`), con la invitación sin aceptar. Se puede terminar desde el panel.

## Permisos

- Dos cosas solo las puede hacer Iván, escribiendo el comando con «!»:
  - publicar la web (empujar la rama `pages`):
    `git -C ~/Desktop/Tamio-app push origin pages`
  - subir el DMG a la release:
    `gh release upload v1.0.0 ~/Desktop/Tamio-mac/subir/Tamio_universal.dmg --clobber -R ivanngarcia81/Tamio-app`
- Empujar las cinco ramas de Tamio-iOS y la rama `main` de Tamio-app sí se puede desde el chat.
