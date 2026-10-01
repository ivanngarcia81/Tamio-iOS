-- Quién lee y quién escribe en las tablas del banco, medido. No leído.
--
-- Acompaña a `20260928b_el_banco_de_la_iglesia.sql` y `20260930e_la_secretaria_no_ve_el_banco.sql`. Se corre entero y acaba
-- en `rollback`: no queda ninguna fila `probe-bn-%` ni aunque falle a mitad.
--
-- **No se puede correr en el editor SQL del panel**: pierde las tablas
-- temporales entre sentencias. `psql` o MCP.
--
-- Mide sobre la iglesia que tiene los tres roles (la de prueba), igual que
-- `solo_lectura.sql`: siembra como `postgres` y escribe con la sesión de cada
-- rol, como PostgREST (`role authenticated` y el JWT en `request.jwt.claims`).
--
-- LO QUE TIENE QUE DAR:
--
--   leer líneas, cuentas y conexiones (admin, tesorero)    SI
--   leer líneas, cuentas y conexiones (secretaria)         NO (0 filas)
--   leer las llaves (los tres roles)                       NO 42501
--   crear una línea del banco                              NO 42501
--   cambiar el monto de una línea                          NO 42501
--   emparejar una entrada con un depósito (admin)          SI
--   emparejar una salida con un gasto (tesorero)           SI
--   emparejar (secretaria)                                 NO (0 filas)
--   con un depósito de OTRA iglesia                        NO 23503
--   un ingreso con dinero que sale                         NO 23514
--   un movimiento devuelto al tesorero                     NO 23514
--   el mismo depósito con una segunda línea                NO 23505
--   una línea pendiente                                    NO 23514
--   marcar una línea como «no es de los libros»            SI
--   deshacer una pareja                                    SI
--   borrar una línea con lápida                            NO 42501
--   asignar la cuenta de Tamio (tesorero)                  SI
--   cambiar el saldo de una cuenta                         NO 42501
--   cambiar el estado de la conexión                       NO 42501
--   con el plan vencido: emparejar (admin)                 NO 42501
--   con el plan vencido: el webhook crea una línea         SI
--   el servidor lee las llaves                             SI
--   y la COBERTURA en 0.

begin;

create temp table _quien(rol text, uid uuid, ch uuid) on commit drop;

insert into _quien
select p.rol, min(p.id::text)::uuid, p.church_id
from public.perfiles p
where p.church_id = (
  select church_id from public.perfiles
  group by church_id
  having count(distinct rol) = 3
  limit 1)
group by p.rol, p.church_id;

do $$
begin
  if (select count(*) from _quien) <> 3 then
    raise exception 'No hay ninguna iglesia con los tres roles: el guion no puede medir.';
  end if;
end $$;

create temp table _res(orden int, rol text, caso text, resultado text, esperado text,
                       detalle text) on commit drop;
grant insert, select on _res to authenticated, service_role;

-- La siembra, como `postgres`. `:ch` la de prueba, `:otra` cualquier otra.
create temp table _ch(ch uuid, otra uuid) on commit drop;
insert into _ch
select (select ch from _quien limit 1),
       (select id from public.iglesias where id <> (select ch from _quien limit 1) limit 1);

-- Que la iglesia de prueba no esté en solo lectura mientras se mide lo normal.
update public.iglesias set sub_estado = 'cortesia', sub_vence = null
where id = (select ch from _ch);

insert into public.depositos_bancarios (uid, church_id, fecha, monto, moneda, cuenta_banco, deleted)
select 'probe-bn-dep',      ch,   '2026-09-01', 50000, 'USD', 'Banco', false from _ch union all
select 'probe-bn-dep-otra', otra, '2026-09-01', 50000, 'USD', 'Banco', false from _ch;

insert into public.transactions (uid, church_id, tipo, estado, monto, deleted)
select 'probe-bn-gasto',   ch, 'gasto',   'aprobado',  12000, false from _ch union all
select 'probe-bn-ingreso', ch, 'ingreso', 'aprobado',   3000, false from _ch union all
select 'probe-bn-rech',    ch, 'ingreso', 'rechazado',  7000, false from _ch;

insert into public.banco_conexiones (uid, church_id, plaid_item_id, institucion)
select 'probe-bn-con', ch, 'probe-bn-item', 'Banco de prueba' from _ch;
insert into public.banco_llaves (conexion_uid, church_id, access_token)
select 'probe-bn-con', ch, 'access-sandbox-probe' from _ch;
insert into public.banco_cuentas (uid, church_id, conexion_uid, plaid_account_id, nombre, saldo_actual)
select 'probe-bn-cta', ch, 'probe-bn-con', 'probe-bn-acc', 'Checking', 100000 from _ch;

insert into public.banco_movimientos (uid, church_id, cuenta_uid, plaid_transaction_id,
                                      fecha, monto, pendiente, deleted)
select v.uid, (select ch from _ch), 'probe-bn-cta', 'plaid-'||v.uid, '2026-09-02', v.monto, v.pend, v.lapida
from (values
  ('probe-bn-l1',  50000, false, false),   -- entra: el depósito
  ('probe-bn-l2',  50000, false, false),   -- entra: el mismo depósito, otra vez
  ('probe-bn-l3', -12000, false, false),   -- sale: el gasto
  ('probe-bn-l4',  -3000, false, false),   -- sale: contra un ingreso, no cuadra
  ('probe-bn-l5',   2000, true,  false),   -- pendiente
  ('probe-bn-l6',   7000, false, false),   -- entra: contra el rechazado
  ('probe-bn-l7',    100, false, true),    -- con lápida
  ('probe-bn-l8',    900, false, false)    -- para la secretaria y el plan vencido
) as v(uid, monto, pend, lapida);

-- Los casos, en orden: los que tienen éxito se quedan dentro de la
-- transacción, y el 13 depende del 7.
create temp table _casos(orden int, rol text, caso text, sql text, esperado text) on commit drop;
insert into _casos values
  (1,  'administrador', 'leer lineas del banco',
       $q$select 1 from public.banco_movimientos where uid = 'probe-bn-l1'$q$, 'SI'),
  (1,  'tesorero', 'leer lineas del banco',
       $q$select 1 from public.banco_movimientos where uid = 'probe-bn-l1'$q$, 'SI'),
  (1,  'secretaria', 'leer lineas del banco',
       $q$select 1 from public.banco_movimientos where uid = 'probe-bn-l1'$q$, 'NO (0 filas)'),
  (2,  'administrador', 'leer cuentas',
       $q$select 1 from public.banco_cuentas where uid = 'probe-bn-cta'$q$, 'SI'),
  (2,  'tesorero', 'leer cuentas',
       $q$select 1 from public.banco_cuentas where uid = 'probe-bn-cta'$q$, 'SI'),
  (2,  'secretaria', 'leer cuentas',
       $q$select 1 from public.banco_cuentas where uid = 'probe-bn-cta'$q$, 'NO (0 filas)'),
  (3,  'administrador', 'leer conexiones',
       $q$select 1 from public.banco_conexiones where uid = 'probe-bn-con'$q$, 'SI'),
  (3,  'tesorero', 'leer conexiones',
       $q$select 1 from public.banco_conexiones where uid = 'probe-bn-con'$q$, 'SI'),
  (3,  'secretaria', 'leer conexiones',
       $q$select 1 from public.banco_conexiones where uid = 'probe-bn-con'$q$, 'NO (0 filas)'),
  (4,  'todos', 'leer las llaves',
       $q$select 1 from public.banco_llaves$q$, 'NO (42501)'),
  (5,  'administrador', 'crear una linea del banco',
       $q$insert into public.banco_movimientos (church_id, cuenta_uid, plaid_transaction_id, fecha, monto)
          values (':ch', 'probe-bn-cta', 'probe-bn-inventada', '2026-09-03', 100)$q$, 'NO (42501)'),
  (6,  'administrador', 'cambiar el monto de una linea',
       $q$update public.banco_movimientos set monto = 1 where uid = 'probe-bn-l1'$q$, 'NO (42501)'),
  (7,  'administrador', 'emparejar una entrada con un deposito',
       $q$update public.banco_movimientos set emparejado_tipo = 'deposito', emparejado_uid = 'probe-bn-dep',
          emparejado_por = 'prueba' where uid = 'probe-bn-l1'$q$, 'SI'),
  (8,  'tesorero', 'emparejar una salida con un gasto',
       $q$update public.banco_movimientos set emparejado_tipo = 'movimiento', emparejado_uid = 'probe-bn-gasto',
          emparejado_por = 'prueba' where uid = 'probe-bn-l3'$q$, 'SI'),
  (9,  'secretaria', 'emparejar',
       $q$update public.banco_movimientos set emparejado_tipo = 'movimiento', emparejado_uid = 'probe-bn-ingreso'
          where uid = 'probe-bn-l8'$q$, 'NO (0 filas)'),
  (10, 'administrador', 'con un deposito de OTRA iglesia',
       $q$update public.banco_movimientos set emparejado_tipo = 'deposito', emparejado_uid = 'probe-bn-dep-otra'
          where uid = 'probe-bn-l2'$q$, 'NO (23503)'),
  (11, 'administrador', 'un ingreso con dinero que sale',
       $q$update public.banco_movimientos set emparejado_tipo = 'movimiento', emparejado_uid = 'probe-bn-ingreso'
          where uid = 'probe-bn-l4'$q$, 'NO (23514)'),
  (12, 'administrador', 'un movimiento devuelto al tesorero',
       $q$update public.banco_movimientos set emparejado_tipo = 'movimiento', emparejado_uid = 'probe-bn-rech'
          where uid = 'probe-bn-l6'$q$, 'NO (23514)'),
  (13, 'administrador', 'el mismo deposito con una segunda linea',
       $q$update public.banco_movimientos set emparejado_tipo = 'deposito', emparejado_uid = 'probe-bn-dep'
          where uid = 'probe-bn-l2'$q$, 'NO (23505)'),
  (14, 'administrador', 'una linea pendiente',
       $q$update public.banco_movimientos set emparejado_tipo = 'movimiento', emparejado_uid = 'probe-bn-ingreso'
          where uid = 'probe-bn-l5'$q$, 'NO (23514)'),
  (15, 'tesorero', 'marcar una linea como no es de los libros',
       $q$update public.banco_movimientos set ignorado = true, emparejado_por = 'prueba'
          where uid = 'probe-bn-l6'$q$, 'SI'),
  (16, 'tesorero', 'deshacer una pareja',
       $q$update public.banco_movimientos set emparejado_tipo = null, emparejado_uid = null, emparejado_por = null
          where uid = 'probe-bn-l3'$q$, 'SI'),
  (17, 'administrador', 'borrar una linea con lapida',
       $q$delete from public.banco_movimientos where uid = 'probe-bn-l7'$q$, 'NO (42501)'),
  (18, 'tesorero', 'asignar la cuenta de Tamio',
       $q$update public.banco_cuentas set cuenta_banco_tamio = 'Banco' where uid = 'probe-bn-cta'$q$, 'SI'),
  (19, 'tesorero', 'cambiar el saldo de una cuenta',
       $q$update public.banco_cuentas set saldo_actual = 1 where uid = 'probe-bn-cta'$q$, 'NO (42501)'),
  (20, 'administrador', 'cambiar el estado de la conexion',
       $q$update public.banco_conexiones set estado = 'desconectada' where uid = 'probe-bn-con'$q$, 'NO (42501)');

do $$
declare
  u  record;
  c  record;
  s  text;
  n  int;
  ch uuid := (select ch from _ch);
begin
  for c in select * from _casos order by orden loop
    for u in select * from _quien where c.rol in (rol, 'todos') loop
      s := replace(c.sql, ':ch', ch::text);
      perform set_config('request.jwt.claims',
                         json_build_object('sub', u.uid, 'role', 'authenticated')::text, true);
      set local role authenticated;
      begin
        execute s;
        get diagnostics n = row_count;
        insert into _res values (c.orden, u.rol, c.caso,
          case when n > 0 then 'SI' else 'NO (0 filas)' end, c.esperado, '');
      exception when others then
        insert into _res values (c.orden, u.rol, c.caso,
          'NO ('||SQLSTATE||')', c.esperado, left(SQLERRM, 80));
      end;
      reset role;
      perform set_config('request.jwt.claims', null, true);
    end loop;
  end loop;

  -- ── Con el plan vencido (pausa: vencida sin fecha) ──
  update public.iglesias set sub_estado = 'vencida', sub_vence = null where id = ch;

  perform set_config('request.jwt.claims', json_build_object('sub',
    (select uid from _quien where rol = 'administrador'), 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    update public.banco_movimientos set emparejado_tipo = 'movimiento', emparejado_uid = 'probe-bn-ingreso'
    where uid = 'probe-bn-l8';
    get diagnostics n = row_count;
    insert into _res values (30, 'administrador', 'plan vencido: emparejar',
      case when n > 0 then 'SI' else 'NO (0 filas)' end, 'NO (42501)', '');
  exception when others then
    insert into _res values (30, 'administrador', 'plan vencido: emparejar',
      'NO ('||SQLSTATE||')', 'NO (42501)', left(SQLERRM, 80));
  end;
  reset role;

  -- El webhook: `service_role`, con su JWT.
  perform set_config('request.jwt.claims', json_build_object('role', 'service_role')::text, true);
  set local role service_role;
  begin
    insert into public.banco_movimientos (church_id, cuenta_uid, plaid_transaction_id, fecha, monto)
    values (ch, 'probe-bn-cta', 'probe-bn-del-webhook', '2026-09-04', 500);
    insert into _res values (31, 'service_role', 'plan vencido: el webhook crea una linea', 'SI', 'SI', '');
  exception when others then
    insert into _res values (31, 'service_role', 'plan vencido: el webhook crea una linea',
      'NO ('||SQLSTATE||')', 'SI', left(SQLERRM, 80));
  end;
  begin
    perform 1 from public.banco_llaves where conexion_uid = 'probe-bn-con';
    insert into _res values (32, 'service_role', 'el servidor lee las llaves',
      case when found then 'SI' else 'NO (0 filas)' end, 'SI', '');
  exception when others then
    insert into _res values (32, 'service_role', 'el servidor lee las llaves',
      'NO ('||SQLSTATE||')', 'SI', left(SQLERRM, 80));
  end;
  reset role;
  perform set_config('request.jwt.claims', null, true);
end $$;

-- ── COBERTURA ──

insert into _res
select 90, '—', 'tablas banco_ sin alguno de sus guardas',
       coalesce(string_agg(c.relname || ' (' || g.nombre || ')', ', '), '0'), '0', ''
from pg_class c
join pg_namespace ns on ns.oid = c.relnamespace
cross join (values ('a0_marcar_updated_at'), ('a0_solo_lectura_por_suscripcion'),
                   ('a1_solo_se_borra_lo_enterrado')) as g(nombre)
where ns.nspname = 'public' and c.relkind = 'r' and c.relname like 'banco\_%'
  and (g.nombre <> 'a1_solo_se_borra_lo_enterrado'
       or exists (select 1 from information_schema.columns k
                  where k.table_schema = 'public' and k.table_name = c.relname
                    and k.column_name = 'deleted'))
  and not exists (select 1 from pg_trigger t where t.tgrelid = c.oid and t.tgname = g.nombre);

insert into _res
select 91, '—', 'tablas banco_ sin RLS',
       coalesce(string_agg(c.relname, ', '), '0'), '0', ''
from pg_class c
join pg_namespace ns on ns.oid = c.relnamespace
where ns.nspname = 'public' and c.relkind = 'r' and c.relname like 'banco\_%'
  and not c.relrowsecurity;

insert into _res
select 92, '—', 'permisos de la API sobre banco_llaves',
       coalesce(string_agg(grantee || ':' || privilege_type, ', '), '0'), '0',
       'ni leer: solo service_role'
from information_schema.role_table_grants
where table_schema = 'public' and table_name = 'banco_llaves'
  and grantee in ('anon', 'authenticated');

insert into _res
select 93, '—', 'escritura de tabla entera para la API en banco_',
       coalesce(string_agg(table_name || ' ' || grantee || ':' || privilege_type, ', '), '0'), '0',
       'la app escribe por columna, nunca la fila entera'
from information_schema.role_table_grants
where table_schema = 'public' and table_name like 'banco\_%'
  and grantee in ('anon', 'authenticated')
  and privilege_type in ('INSERT', 'UPDATE', 'DELETE', 'TRUNCATE');

insert into _res
select 94, '—', 'anon lee algo de banco_',
       coalesce(string_agg(table_name, ', '), '0'), '0', ''
from information_schema.role_table_grants
where table_schema = 'public' and table_name like 'banco\_%'
  and grantee = 'anon';

select rol, caso, resultado, esperado,
       case when resultado like esperado||'%' then 'ok' else '### REVISAR' end as veredicto,
       detalle
from _res
order by orden, rol;

rollback;
