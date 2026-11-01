-- Qué deja hacer y qué no la migración del presupuesto, medido.
--
-- Acompaña a `supabase/migrations/20261101b_el_presupuesto.sql`. Se corre
-- ENTERO y de una vez: acaba en `rollback`. En el editor del panel o por MCP,
-- cambiar el `select` final por `raise exception 'RESULTADOS: %'`.
--
-- LO QUE TIENE QUE DAR (columna `ok` en `si` en todas):
--
--   | caso                                                    | esperado  |
--   |---------------------------------------------------------|-----------|
--   | 01 el tesorero empieza un presupuesto en borrador       | 1         |
--   | 02 el tesorero no lo aprueba (decisión 3.b)             | 42501     |
--   | 03 el administrador lo aprueba                          | aprobado  |
--   | 04 el tesorero no lo reabre                             | 42501     |
--   | 05 un uid que no es el año                              | 23514     |
--   | 06 una línea con once meses                             | 23514     |
--   | 07 una línea con monto negativo                         | 23514     |
--   | 08 una línea guarda sus doce meses y su fondo           | 12 · si   |
--   | 09 la secretaria ve el presupuesto (Reportes)           | 1         |
--   | 10 la secretaria no escribe líneas                      | 42501     |
--   | 11 un aviso con un uid que no es el suyo                | 23514     |
--   | 12 «Enterado» guarda el aviso                           | 1         |
--   | 13 un presupuesto vivo no se borra de verdad            | 42501     |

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
  pr  text;
  li  text := 'probe-linea-' || gen_random_uuid();
  v text;
begin
  if adm is null or tes is null or sec is null then
    raise exception 'Faltan el administrador, el tesorero o la secretaria de la Iglesia de prueba.';
  end if;
  pr := ch::text || ':2999';
  set local role authenticated;

  perform set_config('request.jwt.claims', json_build_object('sub', tes, 'role', 'authenticated')::text, true);

  -- 01
  insert into public.presupuestos (uid, church_id, anio) values (pr, ch, 2999);
  select count(*)::text into v from public.presupuestos where uid = pr and estado = 'borrador';
  insert into _res values ('01 tesorero empieza', v, '1');

  -- 02
  begin
    update public.presupuestos set estado = 'aprobado' where uid = pr;
    insert into _res values ('02 tesorero aprueba', 'aprobó', '42501');
  exception when others then insert into _res values ('02 tesorero aprueba', sqlstate, '42501');
  end;

  -- 05
  begin
    insert into public.presupuestos (uid, church_id, anio) values (ch::text || ':2998', ch, 2997);
    insert into _res values ('05 uid que no es el año', 'entró', '23514');
  exception when others then insert into _res values ('05 uid que no es el año', sqlstate, '23514');
  end;

  -- 06
  begin
    insert into public.presupuesto_lineas (uid, church_id, presupuesto_uid, tipo, categoria, monto_anual, meses)
    values ('probe-once-' || gen_random_uuid(), ch, pr, 'gasto', 'renta', 1100, array[100,100,100,100,100,100,100,100,100,100,100]);
    insert into _res values ('06 once meses', 'entró', '23514');
  exception when others then insert into _res values ('06 once meses', sqlstate, '23514');
  end;

  -- 07
  begin
    insert into public.presupuesto_lineas (uid, church_id, presupuesto_uid, tipo, categoria, monto_anual)
    values ('probe-neg-' || gen_random_uuid(), ch, pr, 'gasto', 'renta', -5);
    insert into _res values ('07 monto negativo', 'entró', '23514');
  exception when others then insert into _res values ('07 monto negativo', sqlstate, '23514');
  end;

  -- 08
  insert into public.presupuesto_lineas (uid, church_id, presupuesto_uid, tipo, categoria, fondo, monto_anual, meses)
  values (li, ch, pr, 'gasto', 'renta', 'probe-fondo', 1200,
          array[100,100,100,100,100,100,100,100,100,100,100,100]);
  select array_length(meses, 1)::text || ' · ' || case when fondo = 'probe-fondo' then 'si' else 'no' end
    into v from public.presupuesto_lineas where uid = li;
  insert into _res values ('08 doce meses y fondo', v, '12 · si');

  -- 11
  begin
    insert into public.presupuesto_avisos (uid, church_id, mes, categoria) values ('probe-aviso', ch, '2999-01', 'renta');
    insert into _res values ('11 aviso ajeno', 'entró', '23514');
  exception when others then insert into _res values ('11 aviso ajeno', sqlstate, '23514');
  end;

  -- 12
  insert into public.presupuesto_avisos (uid, church_id, mes, categoria)
  values (ch::text || ':2999-01:renta', ch, '2999-01', 'renta');
  select count(*)::text into v from public.presupuesto_avisos where uid = ch::text || ':2999-01:renta';
  insert into _res values ('12 enterado', v, '1');

  -- 03, como el administrador.
  perform set_config('request.jwt.claims', json_build_object('sub', adm, 'role', 'authenticated')::text, true);
  update public.presupuestos set estado = 'aprobado', aprobado_en = '2999-01-15' where uid = pr;
  select estado into v from public.presupuestos where uid = pr;
  insert into _res values ('03 administrador aprueba', v, 'aprobado');

  -- 13
  begin
    delete from public.presupuestos where uid = pr;
    insert into _res values ('13 borrar vivo', 'borrado', '42501');
  exception when others then insert into _res values ('13 borrar vivo', sqlstate, '42501');
  end;

  -- 04, como el tesorero.
  perform set_config('request.jwt.claims', json_build_object('sub', tes, 'role', 'authenticated')::text, true);
  begin
    update public.presupuestos set estado = 'borrador' where uid = pr;
    insert into _res values ('04 tesorero reabre', 'reabrió', '42501');
  exception when others then insert into _res values ('04 tesorero reabre', sqlstate, '42501');
  end;

  -- 09 y 10, como la secretaria.
  perform set_config('request.jwt.claims', json_build_object('sub', sec, 'role', 'authenticated')::text, true);
  select count(*)::text into v from public.presupuestos where uid = pr;
  insert into _res values ('09 secretaria ve', v, '1');
  begin
    insert into public.presupuesto_lineas (uid, church_id, presupuesto_uid, tipo, categoria, monto_anual)
    values ('probe-sec-' || gen_random_uuid(), ch, pr, 'ingreso', 'diezmo', 100);
    insert into _res values ('10 secretaria escribe', 'entró', '42501');
  exception when others then insert into _res values ('10 secretaria escribe', sqlstate, '42501');
  end;
end $$;

reset role;
select caso, obtenido, esperado, case when obtenido = esperado then 'si' else 'NO' end as ok
  from _res order by caso::text collate "C";

rollback;
