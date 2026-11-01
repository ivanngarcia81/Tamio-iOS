-- Qué deja hacer y qué no la migración de QuickBooks, medido.
--
-- Acompaña a `supabase/migrations/20261101_exportar_a_quickbooks.sql`. Se corre
-- ENTERO y de una vez: acaba en `rollback`, así que no deja nada escrito. En el
-- editor del panel o por MCP, cambiar el `select` final por
-- `raise exception 'RESULTADOS: %'` para ver el resultado y garantizar el rollback.
--
-- LO QUE TIENE QUE DAR (columna `ok` en `si` en todas):
--
--   | caso                                                        | esperado         |
--   |-------------------------------------------------------------|------------------|
--   | 01 el tesorero mapea una categoría                          | 1                |
--   | 02 mapear otra vez la misma es la misma fila, gana la última| 1 · Offerings    |
--   | 03 un uid que no es la cosa                                 | 23514            |
--   | 04 un tipo que no existe                                    | 23514            |
--   | 05 el autor de la exportación lo pone el servidor           | tesorero         |
--   | 06 el autor y la hora de la exportación no cambian          | sin cambio       |
--   | 07 una forma que no existe                                  | 23514            |
--   | 08 la secretaria no ve el mapeo (decisión 2.c)              | 0                |
--   | 09 la secretaria no ve las exportaciones                    | 0                |
--   | 10 la secretaria no mapea                                   | 42501            |
--   | 11 una exportación viva no se borra de verdad               | 42501            |
--   | 12 «Separar fondos con Class» nace encendido                | true             |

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
  cat text := 'probe-categoria-' || gen_random_uuid();
  ex  text := 'probe-exportacion-' || gen_random_uuid();
  v text;
  antes text;
begin
  if adm is null or tes is null or sec is null then
    raise exception 'Faltan el administrador, el tesorero o la secretaria de la Iglesia de prueba.';
  end if;
  set local role authenticated;

  perform set_config('request.jwt.claims', json_build_object('sub', tes, 'role', 'authenticated')::text, true);

  -- 01
  insert into public.quickbooks_mapeo (uid, church_id, tipo, origen, cuenta_qb)
  values (ch::text || ':categoria:' || cat, ch, 'categoria', cat, 'Tithes');
  select count(*)::text into v from public.quickbooks_mapeo where origen = cat;
  insert into _res values ('01 tesorero mapea', v, '1');

  -- 02
  insert into public.quickbooks_mapeo (uid, church_id, tipo, origen, cuenta_qb, sugerida)
  values (ch::text || ':categoria:' || cat, ch, 'categoria', cat, 'Offerings', false)
  on conflict (uid) do update set cuenta_qb = excluded.cuenta_qb, sugerida = excluded.sugerida;
  select count(*) || ' · ' || max(cuenta_qb) into v from public.quickbooks_mapeo where origen = cat;
  insert into _res values ('02 la misma fila', v, '1 · Offerings');

  -- 03
  begin
    insert into public.quickbooks_mapeo (uid, church_id, tipo, origen) values ('probe-otro', ch, 'categoria', cat || '-x');
    insert into _res values ('03 uid ajeno', 'entró', '23514');
  exception when others then insert into _res values ('03 uid ajeno', sqlstate, '23514');
  end;

  -- 04
  begin
    insert into public.quickbooks_mapeo (uid, church_id, tipo, origen)
    values (ch::text || ':banco:' || cat, ch, 'banco', cat);
    insert into _res values ('04 tipo inventado', 'entró', '23514');
  exception when others then insert into _res values ('04 tipo inventado', sqlstate, '23514');
  end;

  -- 05
  insert into public.exportaciones_contables (uid, church_id, desde, hasta, forma, movimientos, asientos, creada_por_id)
  values (ex, ch, '2026-10-01', '2026-10-31', 'resumen', 3, 1, adm);
  select case when creada_por_id = tes then 'tesorero' else coalesce(creada_por_id::text, 'null') end
    into v from public.exportaciones_contables where uid = ex;
  insert into _res values ('05 autor de la exportación', v, 'tesorero');

  -- 06
  select creada_por_id::text || '|' || created_at::text into antes from public.exportaciones_contables where uid = ex;
  update public.exportaciones_contables set creada_por_id = adm, created_at = now() - interval '5 days',
         cambios_vistos_en = now() where uid = ex;
  select case when creada_por_id::text || '|' || created_at::text = antes then 'sin cambio' else 'cambió' end
    into v from public.exportaciones_contables where uid = ex;
  insert into _res values ('06 autor y hora fijos', v, 'sin cambio');

  -- 07
  begin
    insert into public.exportaciones_contables (uid, church_id, desde, hasta, forma)
    values ('probe-exp-mal-' || gen_random_uuid(), ch, '2026-10-01', '2026-10-31', 'iif');
    insert into _res values ('07 forma inventada', 'entró', '23514');
  exception when others then insert into _res values ('07 forma inventada', sqlstate, '23514');
  end;

  -- 08, 09 y 10, como la secretaria.
  perform set_config('request.jwt.claims', json_build_object('sub', sec, 'role', 'authenticated')::text, true);
  select count(*)::text into v from public.quickbooks_mapeo where origen = cat;
  insert into _res values ('08 secretaria no ve el mapeo', v, '0');
  select count(*)::text into v from public.exportaciones_contables where uid = ex;
  insert into _res values ('09 secretaria no ve exportaciones', v, '0');
  begin
    insert into public.quickbooks_mapeo (uid, church_id, tipo, origen)
    values (ch::text || ':metodo:probe-' || cat, ch, 'metodo', 'probe-' || cat);
    insert into _res values ('10 secretaria mapea', 'entró', '42501');
  exception when others then insert into _res values ('10 secretaria mapea', sqlstate, '42501');
  end;

  -- 11, como el administrador.
  perform set_config('request.jwt.claims', json_build_object('sub', adm, 'role', 'authenticated')::text, true);
  begin
    delete from public.exportaciones_contables where uid = ex;
    insert into _res values ('11 borrar viva', 'borrada', '42501');
  exception when others then insert into _res values ('11 borrar viva', sqlstate, '42501');
  end;

  -- 12
  select qb_separar_fondos::text into v from public.iglesias where id = ch;
  insert into _res values ('12 separar fondos', v, 'true');
end $$;

reset role;
select caso, obtenido, esperado, case when obtenido = esperado then 'si' else 'NO' end as ok
  from _res order by caso::text collate "C";

rollback;
