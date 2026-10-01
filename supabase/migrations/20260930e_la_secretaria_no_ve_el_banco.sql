-- La secretaria no ve el banco (Iván, 30-sep).
--
-- La app ya se lo escondía (`Permisos.veBanco`), pero el servidor le seguía
-- dejando leer las tres tablas: lo que la navegación cierra por delante no
-- puede quedar abierto por detrás. Leer queda para administrador y tesorero;
-- emparejar y asignar ya eran solo suyos (`20260928b`).
--
-- Al aparato de una secretaria ya no le baja nada nuevo del banco; lo que
-- tuviera de antes se queda en su base local, sin pantalla que lo enseñe.
-- Prueba: `supabase/pruebas/banco.sql` (la secretaria lee 0 filas).

drop policy banco_conexiones_select on public.banco_conexiones;
drop policy banco_cuentas_select on public.banco_cuentas;
drop policy banco_movimientos_select on public.banco_movimientos;

create policy banco_conexiones_select on public.banco_conexiones for select
  using (church_id = (select public.mi_iglesia())
         and (select public.mi_rol()) in ('administrador', 'tesorero'));
create policy banco_cuentas_select on public.banco_cuentas for select
  using (church_id = (select public.mi_iglesia())
         and (select public.mi_rol()) in ('administrador', 'tesorero'));
create policy banco_movimientos_select on public.banco_movimientos for select
  using (church_id = (select public.mi_iglesia())
         and (select public.mi_rol()) in ('administrador', 'tesorero'));
