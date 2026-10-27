-- Qué deja hacer y qué no la migración de importar movimientos, medido.
--
-- Acompaña a `supabase/migrations/20261027_importar_movimientos.sql`. Se corre
-- ENTERO y de una vez (o con la migración pegada tras el `begin`, para medirla
-- antes de aplicarla): acaba en `rollback`, así que no deja nada escrito. Hace
-- falta `psql` o las herramientas MCP; no va en el editor del panel.
--
-- Escribe como un administrador, un tesorero y una secretaria de verdad de la
-- Iglesia de prueba (`authenticated` con su `sub`). Al tesorero se le apaga
-- `tesorero_puede_eliminar` dentro de la transacción, que es el caso que
-- importa.
--
-- LO QUE TIENE QUE DAR (columna `ok` en `si` en todas):
--
--   | caso                                                        | esperado        |
--   |-------------------------------------------------------------|-----------------|
--   | 0 el permiso de borrar quedó apagado                        | true            |
--   | 1 el autor lo pone el servidor, no el cuerpo                | el del tesorero |
--   | 2 el autor no cambia después                                | el del tesorero |
--   | 3 un movimiento nace con su marca                           | la marca        |
--   | 4 quitarle la marca a uno importado                         | la marca        |
--   | 5 ponerle marca a uno capturado a mano                      | null            |
--   | 6 tesorero sin permiso, importación viva                    | no se borra     |
--   | 7 tesorero sin permiso, su importación deshecha             | se borra        |
--   | 8 tesorero sin permiso, uno capturado a mano                | no se borra     |
--   | 9 tesorero sin permiso, importación del administrador       | no se borra     |
--   | 10 la secretaria no crea importaciones                      | 42501           |
--   | 11 una importación viva no se borra de verdad               | 42501           |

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

-- El caso que importa: una iglesia que no deja borrar al tesorero. El permiso
-- solo lo mueve `fijar_permisos_tesoreria`, que enciende esta marca: sin ella
-- `iglesias_congelar_administradas` deja el valor como estaba, y la primera
-- corrida (27-oct) midió con el permiso ENCENDIDO sin decirlo. El caso 0 lo
-- vigila.
select set_config('tamio.permisos_por_rpc', 'on', true);
update public.iglesias set tesorero_puede_eliminar = false
 where id = (select church from _gente limit 1);
insert into _res select '0 tesorero sin permiso', (not tesorero_puede_eliminar)::text, 'true'
  from public.iglesias where id = (select church from _gente limit 1);

do $$
declare
  adm uuid := (select uid from _gente where rol = 'administrador');
  tes uuid := (select uid from _gente where rol = 'tesorero');
  sec uuid := (select uid from _gente where rol = 'secretaria');
  ch  uuid := (select church from _gente limit 1);
  imp_t text := 'probe-imp-t-' || gen_random_uuid();
  imp_a text := 'probe-imp-a-' || gen_random_uuid();
  tx1 text := 'probe-imp-tx1-' || gen_random_uuid();
  tx2 text := 'probe-imp-tx2-' || gen_random_uuid();
  tx3 text := 'probe-imp-tx3-' || gen_random_uuid();
  tx4 text := 'probe-imp-tx4-' || gen_random_uuid();
  v text;
begin
  if adm is null or tes is null or sec is null then
    raise exception 'Faltan el administrador, el tesorero o la secretaria de la Iglesia de prueba.';
  end if;
  set local role authenticated;

  -- Como el tesorero.
  perform set_config('request.jwt.claims', json_build_object('sub', tes, 'role', 'authenticated')::text, true);

  -- 1
  insert into public.importaciones (uid, church_id, archivo, creada_por, creada_por_id)
  values (imp_t, ch, 'PRUEBA gastos.csv', 'Prueba', adm);
  select creada_por_id::text into v from public.importaciones where uid = imp_t;
  insert into _res values ('1 autor al crear', case when v = tes::text then 'tesorero' else coalesce(v, 'null') end, 'tesorero');

  -- 2
  update public.importaciones set creada_por_id = adm where uid = imp_t;
  select creada_por_id::text into v from public.importaciones where uid = imp_t;
  insert into _res values ('2 autor después', case when v = tes::text then 'tesorero' else coalesce(v, 'null') end, 'tesorero');

  -- 3
  insert into public.transactions (uid, church_id, tipo, categoria, fecha, monto, estado, importacion, deleted)
  values (tx1, ch, 'gasto', 'otro', '2025-03-03', 150000, 'aprobado', imp_t, false),
         (tx2, ch, 'gasto', 'otro', '2025-03-04', 20000, 'aprobado', null, false);
  select importacion into v from public.transactions where uid = tx1;
  insert into _res values ('3 nace con marca', coalesce(v, 'null'), imp_t);

  -- 4
  update public.transactions set importacion = null where uid = tx1;
  select importacion into v from public.transactions where uid = tx1;
  insert into _res values ('4 quitar la marca', coalesce(v, 'null'), imp_t);

  -- 5
  update public.transactions set importacion = imp_t where uid = tx2;
  select importacion into v from public.transactions where uid = tx2;
  insert into _res values ('5 poner la marca', coalesce(v, 'null'), 'null');

  -- 6
  update public.transactions set deleted = true where uid = tx1;
  select deleted::text into v from public.transactions where uid = tx1;
  insert into _res values ('6 importación viva', v, 'false');

  -- 7
  update public.importaciones set deshecha_en = '2026-10-27T12:00:00Z' where uid = imp_t;
  update public.transactions set deleted = true where uid = tx1;
  select deleted::text into v from public.transactions where uid = tx1;
  insert into _res values ('7 la suya deshecha', v, 'true');

  -- 8
  update public.transactions set deleted = true where uid = tx2;
  select deleted::text into v from public.transactions where uid = tx2;
  insert into _res values ('8 capturado a mano', v, 'false');

  -- 9: la importación la hace el administrador y la deshace; el tesorero no
  -- puede dar de baja lo que metió otro.
  perform set_config('request.jwt.claims', json_build_object('sub', adm, 'role', 'authenticated')::text, true);
  insert into public.importaciones (uid, church_id, archivo, deshecha_en)
  values (imp_a, ch, 'PRUEBA admin.csv', '2026-10-27T12:00:00Z');
  insert into public.transactions (uid, church_id, tipo, categoria, fecha, monto, estado, importacion, deleted)
  values (tx3, ch, 'gasto', 'otro', '2025-03-05', 30000, 'aprobado', imp_a, false);
  perform set_config('request.jwt.claims', json_build_object('sub', tes, 'role', 'authenticated')::text, true);
  update public.transactions set deleted = true where uid = tx3;
  select deleted::text into v from public.transactions where uid = tx3;
  insert into _res values ('9 la del administrador', v, 'false');

  -- 10
  perform set_config('request.jwt.claims', json_build_object('sub', sec, 'role', 'authenticated')::text, true);
  begin
    insert into public.importaciones (uid, church_id, archivo) values ('probe-imp-s-' || gen_random_uuid(), ch, 'x.csv');
    insert into _res values ('10 secretaria', 'entró', '42501');
  exception when others then
    insert into _res values ('10 secretaria', sqlstate, '42501');
  end;

  -- 11
  perform set_config('request.jwt.claims', json_build_object('sub', adm, 'role', 'authenticated')::text, true);
  begin
    delete from public.importaciones where uid = imp_a;
    insert into _res values ('11 borrar viva', 'borrada', '42501');
  exception when others then
    insert into _res values ('11 borrar viva', sqlstate, '42501');
  end;
end $$;

reset role;
select caso, obtenido, esperado, case when obtenido = esperado then 'si' else 'NO' end as ok
  from _res order by caso::text collate "C";

rollback;
