-- La iglesia creada en la app nace sin suscribir y se deja configurar, medido.
-- Acompaña a `20261223_la_iglesia_creada_en_la_app_nace_sin_suscribir.sql`.
--
-- **No deja nada y se puede correr en el editor SQL del panel.** Es un solo
-- bloque que SIEMPRE termina en error a propósito: el error deshace todo lo
-- que hizo (tres usuarios y tres iglesias de mentira) y su mensaje es el
-- resultado. Lo que tiene que decir:
--
--   TODO BIEN (11 de 11). No quedó nada guardado: …
--
-- Si dice «REVISAR», las líneas con «MAL» son las que fallan.
do $$
declare
  app  uuid := gen_random_uuid();   -- se registra en la app
  web  uuid := gen_random_uuid();   -- se registra en el web
  otra uuid := gen_random_uuid();   -- pagó por Apple y venció sin fecha
  ig_app uuid; ig_web uuid; ig_otra uuid;
  r record; n int; bien int := 0; total int := 0; txt text := '';
  yo uuid; q text; caso text; espera boolean; pasa boolean;
begin
  insert into auth.users (id, email, raw_user_meta_data) values
    (app,  'probe-app@tamio.invalid',  '{"nombre":"Ana Morales","iglesia":"Iglesia Nueva Vida","origen":"app"}'),
    (web,  'probe-web@tamio.invalid',  '{"nombre":"Web"}'),
    (otra, 'probe-otra@tamio.invalid', '{"nombre":"Otra","iglesia":"Otra","origen":"app"}');
  select church_id into ig_app  from public.perfiles where id = app;
  select church_id into ig_web  from public.perfiles where id = web;
  select church_id into ig_otra from public.perfiles where id = otra;
  update public.iglesias set sub_origen = 'apple' where id = ig_otra;

  -- Cómo nacen.
  select * into r from public.iglesias where id = ig_app;
  total := total + 1; pasa := r.nombre = 'Iglesia Nueva Vida' and r.sub_estado = 'vencida' and r.sub_vence is null and r.sub_origen is null;
  bien := bien + coalesce(pasa, false)::int; txt := txt || format(E'\n%s · la de la app nace vencida, sin fecha y sin origen', case when pasa then 'ok ' else 'MAL' end);
  total := total + 1; pasa := exists (select 1 from public.perfiles where id = app and rol = 'administrador' and nombre = 'Ana Morales');
  bien := bien + coalesce(pasa, false)::int; txt := txt || format(E'\n%s · quien la crea es administrador, con su nombre', case when pasa then 'ok ' else 'MAL' end);
  select * into r from public.iglesias where id = ig_web;
  total := total + 1; pasa := r.nombre = 'Mi Iglesia' and r.sub_estado = 'activa';
  bien := bien + coalesce(pasa, false)::int; txt := txt || format(E'\n%s · la del web nace como siempre', case when pasa then 'ok ' else 'MAL' end);

  -- Qué puede escribir cada una, con la sesión de su dueño.
  for yo, caso, q, espera in values
    (app,  'app: nombre, ciudad y moneda',        format('update public.iglesias set nombre = ''Nueva'', ciudad = ''Reno'', moneda = ''MXN'' where id = %L', ig_app), true),
    (app,  'app: un movimiento',                  format('insert into public.transactions (uid, church_id) values (''probe-alta-1'', %L)', ig_app), false),
    (app,  'app: borrar la iglesia',              format('delete from public.iglesias where id = %L', ig_app), false),
    (app,  'app: los datos de OTRA iglesia',      format('update public.iglesias set nombre = ''X'' where id = %L', ig_web), false),
    (otra, 'vencida de Apple: cambiar el nombre', format('update public.iglesias set nombre = ''X'' where id = %L', ig_otra), false),
    (web,  'web: un movimiento',                  format('insert into public.transactions (uid, church_id) values (''probe-alta-2'', %L)', ig_web), true)
  loop
    perform set_config('request.jwt.claims', json_build_object('sub', yo, 'role', 'authenticated')::text, true);
    perform set_config('role', 'authenticated', true);
    begin
      execute q; get diagnostics n = row_count; pasa := (n > 0) = espera;
    exception when insufficient_privilege then pasa := not espera;
    end;
    perform set_config('role', 'none', true);
    perform set_config('request.jwt.claims', '', true);
    total := total + 1; bien := bien + coalesce(pasa, false)::int;
    txt := txt || format(E'\n%s · %s → %s', case when pasa then 'ok ' else 'MAL' end, caso, case when espera then 'SI' else 'NO' end);
  end loop;

  -- Que no se pueda regalar el plan a sí misma.
  perform set_config('request.jwt.claims', json_build_object('sub', app, 'role', 'authenticated')::text, true);
  perform set_config('role', 'authenticated', true);
  begin
    update public.iglesias set sub_estado = 'activa', sub_vence = '2099-01-01', sub_origen = 'web', plan = 'x' where id = ig_app;
  exception when others then null;
  end;
  perform set_config('role', 'none', true);
  perform set_config('request.jwt.claims', '', true);
  select * into r from public.iglesias where id = ig_app;
  total := total + 1; pasa := r.sub_estado = 'vencida' and r.sub_vence is null and r.sub_origen is null;
  bien := bien + coalesce(pasa, false)::int; txt := txt || format(E'\n%s · app: no puede activarse el plan sola', case when pasa then 'ok ' else 'MAL' end);
  total := total + 1; pasa := r.ciudad = 'Reno' and r.moneda = 'MXN';
  bien := bien + coalesce(pasa, false)::int; txt := txt || format(E'\n%s · y lo que configuró quedó guardado', case when pasa then 'ok ' else 'MAL' end);

  raise exception E'% (% de %). No quedó nada guardado: este error es a propósito.%',
    case when bien = total then 'TODO BIEN' else 'REVISAR' end, bien, total, txt;
end $$;
