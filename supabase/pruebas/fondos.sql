-- Qué deja hacer y qué no la migración de los fondos, medido.
--
-- Acompaña a `supabase/migrations/20261031b_los_fondos.sql`. Se corre ENTERO y
-- de una vez: acaba en `rollback`, así que no deja nada escrito. Hace falta
-- `psql` o las herramientas MCP; no va en el editor del panel (allí, cambiar el
-- `select` final por `raise exception 'RESULTADOS: %'` para ver el resultado y
-- garantizar el rollback).
--
-- Escribe como un administrador, un tesorero y una secretaria de verdad de la
-- Iglesia de prueba (`authenticated` con su `sub`).
--
-- LO QUE TIENE QUE DAR (columna `ok` en `si` en todas):
--
--   | caso                                                         | esperado        |
--   |--------------------------------------------------------------|-----------------|
--   | 01 el tesorero crea un fondo                                 | 1               |
--   | 02 la secretaria no crea fondos                              | 42501           |
--   | 03 la secretaria sí los ve (Reportes)                        | 1               |
--   | 04 un fondo vivo no se borra de verdad                       | 42501           |
--   | 05 la categoría ligada con un uid que no es el suyo          | 23514           |
--   | 06 ligarla a otro fondo es la misma fila, gana el último     | 1 · el segundo  |
--   | 07 el autor del traspaso lo pone el servidor, no el cuerpo   | el del tesorero |
--   | 08 el autor y la hora del traspaso no cambian después        | sin cambio      |
--   | 09 un traspaso de $0.00                                      | 23514           |
--   | 10 un traspaso de un fondo a sí mismo                        | 23514           |
--   | 11 un movimiento nace con su fondo                           | el fondo        |
--   | 12 el fondo de un movimiento se puede cambiar                | el segundo      |
--   | 13 un update sin la columna (versión vieja) no borra el fondo| el segundo      |
--   | 14 un recurrente guarda su fondo                             | el fondo        |

begin;

create temp table _res(caso text, obtenido text, esperado text) on commit drop;
grant insert, select on _res to authenticated;

create temp table _gente(rol text, uid uuid, church uuid) on commit drop;
grant select on _gente to authenticated;
insert into _gente
select distinct on (p.rol) p.rol, p.id, p.church_id from public.perfiles p
join public.iglesias i on i.id = p.church_id
where i.nombre = 'Iglesia de prueba' and p.rol in ('administrador', 'tesorero', 'secretaria')
order by p.rol, p.id;

do $$
declare
  adm uuid := (select uid from _gente where rol = 'administrador');
  tes uuid := (select uid from _gente where rol = 'tesorero');
  sec uuid := (select uid from _gente where rol = 'secretaria');
  ch  uuid := (select church from _gente limit 1);
  f1 text := 'probe-fondo-1-' || gen_random_uuid();
  f2 text := 'probe-fondo-2-' || gen_random_uuid();
  tr text := 'probe-trasp-' || gen_random_uuid();
  tx text := 'probe-fondo-tx-' || gen_random_uuid();
  rc text := 'probe-fondo-rec-' || gen_random_uuid();
  cat text := 'probe-categoria-' || gen_random_uuid();
  v text;
  antes text;
begin
  if adm is null or tes is null or sec is null then
    raise exception 'Faltan el administrador, el tesorero o la secretaria de la Iglesia de prueba.';
  end if;
  set local role authenticated;

  -- Como el tesorero.
  perform set_config('request.jwt.claims', json_build_object('sub', tes, 'role', 'authenticated')::text, true);

  -- 01
  insert into public.fondos (uid, church_id, nombre, restringido, saldo_inicial)
  values (f1, ch, 'PRUEBA Misiones', true, 125000),
         (f2, ch, 'PRUEBA Construcción', false, 0);
  select count(*)::text into v from public.fondos where uid = f1;
  insert into _res values ('01 tesorero crea', v, '1');

  -- 05
  begin
    insert into public.fondo_categorias (uid, church_id, categoria, fondo)
    values ('probe-otro-uid', ch, cat, f1);
    insert into _res values ('05 uid ajeno', 'entró', '23514');
  exception when others then
    insert into _res values ('05 uid ajeno', sqlstate, '23514');
  end;

  -- 06
  insert into public.fondo_categorias (uid, church_id, categoria, fondo)
  values (ch::text || ':' || cat, ch, cat, f1)
  on conflict (uid) do update set fondo = excluded.fondo;
  insert into public.fondo_categorias (uid, church_id, categoria, fondo)
  values (ch::text || ':' || cat, ch, cat, f2)
  on conflict (uid) do update set fondo = excluded.fondo;
  select count(*) || ' · ' || case max(fondo) when f2 then 'el segundo' else max(fondo) end into v
    from public.fondo_categorias where church_id = ch and categoria = cat;
  insert into _res values ('06 ligar a otro', v, '1 · el segundo');

  -- 07
  insert into public.traspasos_fondo (uid, church_id, fecha, de_fondo, a_fondo, monto, motivo, registrado_por_id)
  values (tr, ch, '2026-10-31', null, f1, 12000, 'PRUEBA', adm);
  select registrado_por_id::text into v from public.traspasos_fondo where uid = tr;
  insert into _res values ('07 autor del traspaso', case when v = tes::text then 'tesorero' else coalesce(v, 'null') end, 'tesorero');

  -- 08
  select registrado_por_id::text || '|' || created_at::text into antes from public.traspasos_fondo where uid = tr;
  update public.traspasos_fondo set registrado_por_id = adm, created_at = now() - interval '9 days', motivo = 'PRUEBA 2'
   where uid = tr;
  select case when registrado_por_id::text || '|' || created_at::text = antes then 'sin cambio' else 'cambió' end
    into v from public.traspasos_fondo where uid = tr;
  insert into _res values ('08 autor y hora fijos', v, 'sin cambio');

  -- 09
  begin
    insert into public.traspasos_fondo (uid, church_id, fecha, de_fondo, a_fondo, monto)
    values ('probe-trasp-0-' || gen_random_uuid(), ch, '2026-10-31', f1, f2, 0);
    insert into _res values ('09 traspaso de cero', 'entró', '23514');
  exception when others then
    insert into _res values ('09 traspaso de cero', sqlstate, '23514');
  end;

  -- 10
  begin
    insert into public.traspasos_fondo (uid, church_id, fecha, de_fondo, a_fondo, monto)
    values ('probe-trasp-m-' || gen_random_uuid(), ch, '2026-10-31', f1, f1, 100);
    insert into _res values ('10 a sí mismo', 'entró', '23514');
  exception when others then
    insert into _res values ('10 a sí mismo', sqlstate, '23514');
  end;

  -- 11
  insert into public.transactions (uid, church_id, tipo, categoria, fecha, monto, estado, fondo, deleted)
  values (tx, ch, 'gasto', 'otro', '2026-10-31', 5000, 'aprobado', f1, false);
  select case fondo when f1 then 'el fondo' else coalesce(fondo, 'null') end into v from public.transactions where uid = tx;
  insert into _res values ('11 nace con fondo', v, 'el fondo');

  -- 12
  update public.transactions set fondo = f2 where uid = tx;
  select case fondo when f2 then 'el segundo' else coalesce(fondo, 'null') end into v from public.transactions where uid = tx;
  insert into _res values ('12 cambiar el fondo', v, 'el segundo');

  -- 13: lo que manda una versión publicada no trae la columna.
  update public.transactions set concepto = 'PRUEBA desde una versión vieja' where uid = tx;
  select case fondo when f2 then 'el segundo' else coalesce(fondo, 'null') end into v from public.transactions where uid = tx;
  insert into _res values ('13 versión vieja', v, 'el segundo');

  -- 14
  insert into public.movimientos_recurrentes (uid, church_id, tipo, categoria, monto, dia, activo, fondo, deleted)
  values (rc, ch, 'gasto', 'renta', 100000, 1, true, f1, false);
  select case fondo when f1 then 'el fondo' else coalesce(fondo, 'null') end into v from public.movimientos_recurrentes where uid = rc;
  insert into _res values ('14 recurrente', v, 'el fondo');

  -- 02 y 03, como la secretaria.
  perform set_config('request.jwt.claims', json_build_object('sub', sec, 'role', 'authenticated')::text, true);
  begin
    insert into public.fondos (uid, church_id, nombre) values ('probe-fondo-s-' || gen_random_uuid(), ch, 'x');
    insert into _res values ('02 secretaria crea', 'entró', '42501');
  exception when others then
    insert into _res values ('02 secretaria crea', sqlstate, '42501');
  end;
  select count(*)::text into v from public.fondos where uid = f1;
  insert into _res values ('03 secretaria ve', v, '1');

  -- 04, como el administrador.
  perform set_config('request.jwt.claims', json_build_object('sub', adm, 'role', 'authenticated')::text, true);
  begin
    delete from public.fondos where uid = f2;
    insert into _res values ('04 borrar vivo', 'borrado', '42501');
  exception when others then
    insert into _res values ('04 borrar vivo', sqlstate, '42501');
  end;
end $$;

reset role;
select caso, obtenido, esperado, case when obtenido = esperado then 'si' else 'NO' end as ok
  from _res order by caso::text collate "C";

rollback;
