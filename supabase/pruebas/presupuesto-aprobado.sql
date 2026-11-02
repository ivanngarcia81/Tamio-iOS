-- Qué deja hacer y qué no la barrera de lo aprobado, medido.
--
-- Acompaña a `supabase/migrations/20261102_lo_aprobado_no_se_edita.sql`. Se
-- corre ENTERO y de una vez: acaba en `rollback`. En el editor del panel o por
-- MCP, cambiar el `select` final por `raise exception 'RESULTADOS: %'`.
--
-- LO QUE TIENE QUE DAR (columna `ok` en `si` en todas):
--
--   | caso                                                         | esperado |
--   |--------------------------------------------------------------|----------|
--   | 01 la línea que llega tarde con lo mismo que la copia pasa    | 1500     |
--   | 02 otra cifra en una línea aprobada                           | 42501    |
--   | 03 una línea viva nueva en lo aprobado                        | 42501    |
--   | 04 dar de baja una línea que está en la copia                 | 42501    |
--   | 05 dar de baja una línea que no está en la copia pasa         | true     |
--   | 06 otros meses en una línea aprobada                          | 42501    |
--   | 07 solo otro `orden` pasa                                     | 9        |
--   | 08 otro fondo en una línea aprobada                           | 42501    |
--   | 09 reabierto, la cifra se cambia                              | 2000     |

begin;

create temp table _res(caso text, obtenido text, esperado text) on commit drop;
grant insert, select on _res to authenticated;

create temp table _gente(rol text, uid uuid, church uuid) on commit drop;
grant select on _gente to authenticated;
insert into _gente
select distinct on (p.rol) p.rol, p.id, p.church_id from public.perfiles p
join public.iglesias i on i.id = p.church_id
where i.nombre = 'Iglesia de prueba' and p.rol = 'administrador'
order by p.rol, p.id;

do $$
declare
  adm uuid := (select uid from _gente where rol = 'administrador');
  ch  uuid := (select church from _gente limit 1);
  pr  text;
  l1  text := 'probe-l1-' || gen_random_uuid();
  l2  text := 'probe-l2-' || gen_random_uuid();
  l3  text := 'probe-l3-' || gen_random_uuid();
  v   text;
begin
  if adm is null then
    raise exception 'Falta el administrador de la Iglesia de prueba.';
  end if;
  pr := ch::text || ':2999';
  set local role authenticated;
  perform set_config('request.jwt.claims', json_build_object('sub', adm, 'role', 'authenticated')::text, true);

  -- El borrador: l1 (gasto igual cada mes), l2 (ingreso con sus doce meses)
  -- y l3, que se quitó en el aparato antes de aprobar y aún no ha subido.
  insert into public.presupuestos (uid, church_id, anio) values (pr, ch, 2999);
  insert into public.presupuesto_lineas (uid, church_id, presupuesto_uid, tipo, categoria, monto_anual, orden)
  values (l1, ch, pr, 'gasto', 'mantenimiento', 1200, 0);
  insert into public.presupuesto_lineas (uid, church_id, presupuesto_uid, tipo, categoria, monto_anual, meses, orden)
  values (l2, ch, pr, 'ingreso', 'diezmo', 1200, array[100,100,100,100,100,100,100,100,100,100,100,100], 1);
  insert into public.presupuesto_lineas (uid, church_id, presupuesto_uid, tipo, categoria, monto_anual, orden)
  values (l3, ch, pr, 'gasto', 'suministros', 300, 2);

  -- Se aprueba con la copia del aparato: l1 ya con 1500 (tecleado justo antes
  -- de aprobar, todavía en la cola), l2 igual, l3 fuera. Como la manda la app:
  -- camelCase, sin `fondo` ni `meses` cuando son nulos.
  update public.presupuestos set estado = 'aprobado', aprobado_en = '2999-01-01',
    aprobado_lineas = jsonb_build_array(
      jsonb_build_object('id', l1, 'tipo', 'gasto', 'categoria', 'mantenimiento', 'montoAnual', 1500, 'orden', 0),
      jsonb_build_object('id', l2, 'tipo', 'ingreso', 'categoria', 'diezmo', 'montoAnual', 1200,
                         'meses', jsonb_build_array(100,100,100,100,100,100,100,100,100,100,100,100), 'orden', 1))
  where uid = pr;

  -- 01: llega tarde la línea con lo mismo que la copia.
  update public.presupuesto_lineas set monto_anual = 1500 where uid = l1;
  select monto_anual::text into v from public.presupuesto_lineas where uid = l1;
  insert into _res values ('01 llega tarde igual', v, '1500');

  -- 02
  begin
    update public.presupuesto_lineas set monto_anual = 9999 where uid = l1;
    insert into _res values ('02 otra cifra', 'cambió', '42501');
  exception when others then insert into _res values ('02 otra cifra', sqlstate, '42501');
  end;

  -- 03
  begin
    insert into public.presupuesto_lineas (uid, church_id, presupuesto_uid, tipo, categoria, monto_anual)
    values ('probe-nueva-' || gen_random_uuid(), ch, pr, 'gasto', 'misiones', 100);
    insert into _res values ('03 línea nueva', 'entró', '42501');
  exception when others then insert into _res values ('03 línea nueva', sqlstate, '42501');
  end;

  -- 04
  begin
    update public.presupuesto_lineas set deleted = true where uid = l2;
    insert into _res values ('04 baja de la copia', 'se dio de baja', '42501');
  exception when others then insert into _res values ('04 baja de la copia', sqlstate, '42501');
  end;

  -- 05
  update public.presupuesto_lineas set deleted = true where uid = l3;
  select deleted::text into v from public.presupuesto_lineas where uid = l3;
  insert into _res values ('05 baja fuera de la copia', v, 'true');

  -- 06
  begin
    update public.presupuesto_lineas set meses = array[200,0,100,100,100,100,100,100,100,100,100,100] where uid = l2;
    insert into _res values ('06 otros meses', 'cambió', '42501');
  exception when others then insert into _res values ('06 otros meses', sqlstate, '42501');
  end;

  -- 07
  update public.presupuesto_lineas set orden = 9 where uid = l2;
  select orden::text into v from public.presupuesto_lineas where uid = l2;
  insert into _res values ('07 solo el orden', v, '9');

  -- 08
  begin
    update public.presupuesto_lineas set fondo = 'otro-fondo' where uid = l1;
    insert into _res values ('08 otro fondo', 'cambió', '42501');
  exception when others then insert into _res values ('08 otro fondo', sqlstate, '42501');
  end;

  -- 09: reabierto vuelve a borrador y se edita.
  update public.presupuestos set estado = 'borrador' where uid = pr;
  update public.presupuesto_lineas set monto_anual = 2000 where uid = l1;
  select monto_anual::text into v from public.presupuesto_lineas where uid = l1;
  insert into _res values ('09 reabierto se edita', v, '2000');
end $$;

reset role;
select caso, obtenido, esperado, case when obtenido = esperado then 'si' else 'NO' end as ok
  from _res order by caso::text collate "C";

rollback;
