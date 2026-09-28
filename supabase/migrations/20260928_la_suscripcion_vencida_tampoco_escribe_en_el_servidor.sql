-- La suscripción vencida tampoco escribe en el servidor.
--
-- Desde el 26-sep la app se queda en SOLO LECTURA cuando la suscripción de la
-- iglesia venció y pasaron los diez días de gracia (`ConfiguracionIglesia
-- .vigencia` y `SoloLectura` en iOS). Pero eso frena a la app, no a quien le
-- hable a la API con su sesión y la clave publicable, que viaja en el binario.
-- Esto es la misma regla, dicha en el servidor.
--
-- ── La regla, igual que en la app ──────────────────────────────────────────
--
--   | sub_estado            | sub_vence        | qué puede hacer            |
--   |-----------------------|------------------|----------------------------|
--   | '' o 'cortesia'       | —                | todo                       |
--   | 'vencida'             | vacía            | solo leer (es una pausa)   |
--   | cualquier otro        | vacía            | todo                       |
--   | cualquiera            | hoy <= vence+10  | todo (normal o gracia)     |
--   | cualquiera            | hoy >  vence+10  | solo leer                  |
--
-- «Vencida» con fecha futura cuenta como normal hasta esa fecha: es la
-- cancelación, que `pago-webhook` marca en el acto aunque el mes esté pagado.
--
-- **«Hoy» es la fecha más temprana del planeta** (`Etc/GMT+12`, UTC−12). La
-- app cuenta los días con el calendario del aparato; el servidor no sabe dónde
-- está la iglesia. Así el servidor nunca cierra antes que el aparato: a lo
-- sumo, unas horas después. Ser más estricto que la app dejaría cambios
-- locales atascados en la cola sin que la app hubiera avisado de nada.
--
-- ── Qué se frena, y a quién ────────────────────────────────────────────────
--
-- INSERT, UPDATE y DELETE en las 22 tablas con `church_id` salvo `perfiles`,
-- más `iglesias`. Las tablas se BUSCAN, como en el §5, y la migración se
-- planta si no salen 23.
--
-- Solo a una persona con sesión: el guarda mira el rol del JWT
-- (`request.jwt.claims`), no `current_user`. Es a propósito. `siguiente_folio`
-- y `fijar_permisos_tesoreria` son `security definer` y corren como `postgres`,
-- así que con `current_user` se saltarían la barrera. Con el JWT, un usuario
-- queda frenado también cuando escribe a través de una función. Quedan fuera,
-- como tiene que ser, `service_role` (`pago-webhook`, `borrar-cuenta`,
-- `invitar-usuario`), el disparador `al_crear_usuario` (GoTrue no manda JWT)
-- y el editor SQL.
--
-- ── Lo que NO se frena ─────────────────────────────────────────────────────
--
-- - **Leer.** Son los libros de la iglesia; se ven y se exportan aunque nadie
--   pague.
-- - **`perfiles`.** Lo único que un usuario puede cambiar ahí es su propio
--   perfil (`perfil_update_propio`), que es suyo y no de los libros. El rol lo
--   mueve `invitar-usuario`, que comprueba la vigencia por su cuenta.
-- - **El recibo de un depósito anotado ANTES de vencer.** Es la excepción que
--   ya hace la app (`permitidaEnSoloLectura`): el depósito se anota en el
--   banco sin señal y el recibo sube cuando hay cobertura. Negarlo dejaba el
--   archivo en el bucket y la fila sin marcar. Se permite exactamente eso:
--   `comprobante_path` pasa de vacío a lleno y nada de lo que cuenta en los
--   libros cambia. Como la app lo sube con `upsert`, el BEFORE INSERT deja
--   pasar la fila que ya existe y la juzga el BEFORE UPDATE.
-- - **Storage.** Ni los recibos (que tienen que poder subir, por lo de arriba)
--   ni el logo. El logo lo frena la app, y un logo no toca los libros.
--
-- ── Por qué un disparador y no las políticas ───────────────────────────────
--
-- Por lo mismo que en el §5: una política que descarta la fila **no avisa**.
-- Un UPDATE contesta cero filas y un 204. El disparador contesta `42501` con
-- un mensaje, y la app lo enseña en «N cambios no pudieron subir: …». Es el
-- único caso en que eso se ve: un cambio hecho sin señal ANTES de vencer, que
-- sube después de la gracia.

create or replace function public.iglesia_en_solo_lectura(p_church uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $fn$
  select coalesce((
    select case
      when coalesce(lower(btrim(i.sub_estado)), '') in ('', 'cortesia') then false
      when i.sub_vence is null then lower(btrim(i.sub_estado)) = 'vencida'
      else (now() at time zone 'Etc/GMT+12')::date > i.sub_vence + 10
    end
    from public.iglesias i
    where i.id = p_church
  ), false)
$fn$;

comment on function public.iglesia_en_solo_lectura(uuid) is
  'La vigencia de ConfiguracionIglesia.vigencia (iOS), en el servidor: true cuando la suscripción venció y pasaron 10 días de gracia, o está vencida sin fecha. Con la fecha de UTC−12, para no cerrar nunca antes que el aparato.';

-- No se expone por la API. La usan el disparador, que es `security definer`,
-- e `invitar-usuario` con `service_role`.
revoke all on function public.iglesia_en_solo_lectura(uuid) from public, anon, authenticated;
grant execute on function public.iglesia_en_solo_lectura(uuid) to service_role;

create or replace function public.frenar_escritura_en_solo_lectura()
returns trigger
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  v_rol  text := nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'role';
  v_old  jsonb;
  v_new  jsonb;
  v_col  text := case when tg_table_name = 'iglesias' then 'id' else 'church_id' end;
begin
  if tg_op <> 'INSERT' then v_old := to_jsonb(old); end if;
  if tg_op <> 'DELETE' then v_new := to_jsonb(new); end if;

  -- Solo una persona con sesión. Ver la cabecera.
  if v_rol is distinct from 'authenticated' then
    return case when tg_op = 'DELETE' then old else new end;
  end if;

  if not coalesce(public.iglesia_en_solo_lectura((v_new ->> v_col)::uuid), false)
     and not coalesce(public.iglesia_en_solo_lectura((v_old ->> v_col)::uuid), false) then
    return case when tg_op = 'DELETE' then old else new end;
  end if;

  -- La excepción del recibo. Ver la cabecera.
  if tg_table_name = 'depositos_bancarios' then
    if tg_op = 'INSERT' and exists (select 1 from public.depositos_bancarios d
                                    where d.uid = v_new ->> 'uid') then
      return new;   -- es un upsert: lo juzga el BEFORE UPDATE
    end if;
    if tg_op = 'UPDATE'
       and nullif(v_old ->> 'comprobante_path', '') is null
       and nullif(v_new ->> 'comprobante_path', '') is not null
       and v_new ->> 'church_id' = v_old ->> 'church_id'
       and (v_new ->> 'deleted')::boolean = (v_old ->> 'deleted')::boolean
       and (v_new ->> 'monto')::float8 is not distinct from (v_old ->> 'monto')::float8
       and nullif(v_new ->> 'fecha', '')        is not distinct from nullif(v_old ->> 'fecha', '')
       and nullif(v_new ->> 'periodo', '')      is not distinct from nullif(v_old ->> 'periodo', '')
       and nullif(v_new ->> 'moneda', '')       is not distinct from nullif(v_old ->> 'moneda', '')
       and nullif(v_new ->> 'cuenta_banco', '') is not distinct from nullif(v_old ->> 'cuenta_banco', '')
       and nullif(v_new ->> 'referencia', '')   is not distinct from nullif(v_old ->> 'referencia', '')
       and nullif(v_new ->> 'notas', '')        is not distinct from nullif(v_old ->> 'notas', '')
    then
      return new;
    end if;
  end if;

  raise exception 'Solo lectura: el plan de esta iglesia no está activo · Read-only: this church''s plan isn''t active'
    using errcode = '42501',
          hint = 'La suscripción venció y pasaron los días de gracia. Se puede leer y exportar; para escribir hay que renovar en tamio.church.';
end
$fn$;

comment on function public.frenar_escritura_en_solo_lectura() is
  'Barrera de solo lectura (28-sep-2026): con la suscripción vencida y la gracia pasada, un usuario con sesión no inserta, cambia ni borra en los datos de su iglesia. Exentos service_role y lo que no trae JWT. Excepción: el recibo de un depósito anotado antes.';

-- Nadie la llama a mano: solo el disparador.
revoke all on function public.frenar_escritura_en_solo_lectura() from public, anon, authenticated;

-- **Las tablas se BUSCAN.** Toda tabla de `public` con `church_id`, salvo
-- `perfiles`, más `iglesias`. Si sale otro número, se para: una tabla nueva
-- tiene que entrar a propósito, no por accidente, y una que falta es un hueco.
do $$
declare
  t text;
  n int := 0;
begin
  for t in
    select c.relname
    from pg_class c
    join pg_namespace ns on ns.oid = c.relnamespace
    where ns.nspname = 'public' and c.relkind = 'r'
      and (c.relname = 'iglesias'
           or (c.relname <> 'perfiles'
               and exists (select 1 from information_schema.columns k
                           where k.table_schema = 'public' and k.table_name = c.relname
                             and k.column_name = 'church_id')))
    order by c.relname
  loop
    execute format('drop trigger if exists a0_solo_lectura_por_suscripcion on public.%I', t);
    execute format('create trigger a0_solo_lectura_por_suscripcion '
                   'before insert or update or delete on public.%I '
                   'for each row execute function public.frenar_escritura_en_solo_lectura()', t);
    n := n + 1;
  end loop;

  if n <> 23 then
    raise exception 'Se esperaban 23 tablas (22 con church_id sin perfiles, más iglesias) y salieron %. Míralo antes de aplicar.', n;
  end if;
end $$;

-- El nombre empieza por `a0_s…` para correr DESPUÉS de `a0_marcar_updated_at`
-- (van por orden alfabético) y ANTES de los `a1_` del §4 y el §5: con la
-- iglesia en solo lectura, el motivo que se lee es este.
--
-- ── Cómo se comprueba ──────────────────────────────────────────────────────
--
-- `supabase/pruebas/solo_lectura.sql`: pone la iglesia de prueba en cada
-- estado dentro de una transacción que se deshace y mide qué escribe cada
-- rol. Además comprueba la cobertura: toda tabla con `church_id` (menos
-- `perfiles`) lleva el guarda.
