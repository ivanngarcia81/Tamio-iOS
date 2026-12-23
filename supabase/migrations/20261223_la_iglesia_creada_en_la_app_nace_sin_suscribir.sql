-- **La iglesia que se crea desde la app nace sin suscribir** (Iván, 23-dic).
-- Ver `docs/DISEÑO-REGISTRO.md`.
--
-- Desde esta versión una persona nueva crea su cuenta y su iglesia dentro de
-- la app. El disparador `al_crear_usuario` ya le hacía la iglesia, pero nacía
-- con los valores por defecto de `sub-1-plan.sql`: `sub_estado = 'activa'` y
-- sin fecha, que la app y `iglesia_en_solo_lectura` leen como un plan vigente
-- para siempre. O sea, Tamio gratis sin pasar por la suscripción.
--
-- ── 1. Cómo nace ───────────────────────────────────────────────────────────
--
-- `vencida`, sin fecha y sin `sub_origen`. Los tres juntos quieren decir
-- «nunca se ha suscrito», y no hace falta una columna nueva: quien pagó y
-- venció tiene origen (`web` o `apple`), y a quien se le terminó una cortesía
-- el panel le pone la fecha del día.
--
-- **Solo si el registro lo dice** (`origen = 'app'` en los datos del alta). El
-- mismo disparador hace la iglesia de los que se registran en el web, de los
-- que compran en tamio.church (`pago-webhook`, que escribe el plan un momento
-- después) y la de los invitados (`invitar-usuario`, que los mueve a la suya y
-- borra la sobrante). Para todos ellos no cambia nada.
--
-- **Lo que esto NO cierra:** los datos del alta los escribe quien se registra.
-- Quien llame a la API sin `origen` sigue naciendo `activa`, igual que hoy el
-- registro del web. Ese hueco ya existía y es una decisión aparte.
--
-- ── 2. Poder ponerle nombre, ciudad y moneda ───────────────────────────────
--
-- Naciendo en solo lectura, la pantalla «Configura tu iglesia» no podría
-- guardar: `frenar_escritura_en_solo_lectura` también frena los cambios en
-- `iglesias`. Se deja pasar el UPDATE de la propia iglesia mientras nunca se
-- haya suscrito. El plan no se puede tocar por ahí: lo congela
-- `iglesias_congelar_administradas`. Los libros (movimientos, miembros,
-- actas…) siguen cerrados.
--
-- La función es la de `20260928_…`, letra por letra, con ese caso añadido.
--
-- Prueba: `supabase/pruebas/alta_desde_la_app.sql`.

begin;

-- **Antes de reemplazar, se mira qué hay.** `crear_perfil_al_registrarse` no
-- vive en las migraciones de este repo sino en `sync-e1.sql` de Tamio-app, y
-- alguien pudo cambiarla a mano en el panel. Si lo que hay no es lo que se
-- esperaba, se para sin tocar nada, en vez de pisar ese cambio. Se compara sin
-- espacios. Aplicarla dos veces también vale: reconoce su propia versión.
do $$
declare
  v_alta  text;
  v_freno text;
begin
  select regexp_replace(prosrc, '\s+', '', 'g') into v_alta
  from pg_proc where oid = to_regprocedure('public.crear_perfil_al_registrarse()');
  select regexp_replace(prosrc, '\s+', '', 'g') into v_freno
  from pg_proc where oid = to_regprocedure('public.frenar_escritura_en_solo_lectura()');

  if v_alta is null or v_freno is null then
    raise exception 'Falta una de las dos funciones que esta migración reemplaza. Míralo antes de aplicar.';
  end if;

  if md5(v_alta) <> 'e6aad07a9bdee2ec73c006f2cacdcaed' and position('v_desde_la_app' in v_alta) = 0 then
    raise exception 'crear_perfil_al_registrarse no es la de sync-e1.sql: alguien la cambió. No se ha tocado nada. Lo que hay es: %',
      (select prosrc from pg_proc where oid = to_regprocedure('public.crear_perfil_al_registrarse()'));
  end if;
  -- Dos huellas: la del archivo de 20260928 y la que está puesta en el servidor,
  -- que es la misma función con dos comentarios más cortos (medido el 23-dic).
  if md5(v_freno) not in ('7bbf79f768daadaa742f386b43b722d6', '9f61545a06c25270a921c07c22404412')
     and position('nuncasehasuscrito' in v_freno) = 0 then
    raise exception 'frenar_escritura_en_solo_lectura no es la de 20260928: alguien la cambió. No se ha tocado nada.';
  end if;
end $$;

create or replace function public.crear_perfil_al_registrarse()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  nueva_iglesia uuid;
  -- El registro de la app, y no el del web ni una invitación. Ver la cabecera.
  v_desde_la_app boolean := coalesce(new.raw_user_meta_data->>'origen', '') = 'app';
begin
  insert into public.iglesias (nombre)
  values (coalesce(nullif(new.raw_user_meta_data->>'iglesia', ''), 'Mi Iglesia'))
  returning id into nueva_iglesia;

  if v_desde_la_app then
    update public.iglesias
    set sub_estado = 'vencida', sub_vence = null, sub_origen = null
    where id = nueva_iglesia;
  end if;

  insert into public.perfiles (id, nombre, rol, church_id)
  values (new.id, coalesce(new.raw_user_meta_data->>'nombre', ''), 'administrador', nueva_iglesia)
  on conflict (id) do update set church_id = excluded.church_id;
  return new;
end;
$$;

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

  -- Los datos de la propia iglesia mientras nunca se ha suscrito. Ver la cabecera.
  if tg_table_name = 'iglesias' and tg_op = 'UPDATE'
     and lower(btrim(v_old ->> 'sub_estado')) = 'vencida'
     and v_old ->> 'sub_vence' is null
     and v_old ->> 'sub_origen' is null then
    return new;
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
  'Barrera de solo lectura (28-sep-2026): con la suscripción vencida y la gracia pasada, un usuario con sesión no inserta, cambia ni borra en los datos de su iglesia. Exentos service_role y lo que no trae JWT. Excepciones: el recibo de un depósito anotado antes, y los datos de la propia iglesia mientras nunca se haya suscrito (23-dic-2026).';

commit;
