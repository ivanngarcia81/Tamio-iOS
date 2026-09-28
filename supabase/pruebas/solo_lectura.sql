-- Qué puede escribir una iglesia con la suscripción vencida, medido. No leído.
--
-- Acompaña a `20260928_la_suscripcion_vencida_tampoco_escribe_en_el_servidor.sql`.
-- Se corre entero y acaba en `rollback`: la iglesia de prueba vuelve a su
-- estado y no queda ninguna fila `probe-%` ni aunque falle a mitad.
--
-- **El orden: este guion ANTES, la migración, y este guion OTRA VEZ.** Antes
-- de aplicar, todo lo que dice NO en la iglesia vencida sale en SI (el
-- agujero), y la cobertura dice que faltan las 23 tablas.
--
-- **No se puede correr en el editor SQL del panel**: pierde las tablas
-- temporales entre sentencias. `psql` o MCP.
--
-- Mide sobre la iglesia que tiene los tres roles (la de prueba). La pone en
-- cada estado como `postgres`, que está exento, y después escribe con la
-- sesión de cada rol, como lo haría PostgREST: `role authenticated` y el JWT
-- en `request.jwt.claims`.
--
-- LO QUE TIENE QUE DAR:
--
--   A · vencida hace 20 días (pasada la gracia) → solo lectura
--     leer movimientos                          SI
--     crear un movimiento (admin y tesorero)    NO 42501
--     cambiar un movimiento vivo                NO 42501
--     ponerle la lápida                         NO 42501
--     borrar una lápida (compactación)          NO 42501
--     apuntar en el registro                    NO 42501
--     pedir un folio (security definer)         NO 42501
--     cambiar el nombre de la iglesia           NO 42501
--     crear un acta (secretaria)                NO 42501
--     subir el recibo de un depósito anterior   SI   ← la excepción
--     ese mismo upsert cambiando el monto       NO 42501
--     un depósito nuevo por upsert              NO 42501
--     cambiar su propio perfil                  SI   ← no es de los libros
--     crear un movimiento con service_role      SI   ← el webhook, borrar-cuenta
--   B · activa, venció hace 3 días (gracia)     crear un movimiento SI
--   C · vencida con fecha dentro de 20 días     crear un movimiento SI (cancelada, pagada)
--   D · vencida sin fecha (pausa)               crear un movimiento NO 42501
--   E · activa, venció hace 10 días (último de gracia)  SI
--   F · activa, venció hace 12 días             NO 42501
--   G · cortesía                                crear un movimiento SI
--
-- Sobre E y F: el servidor cuenta «hoy» en UTC−12, así que puede ir un día
-- por detrás del aparato, nunca por delante. Por eso E da SI siempre (el
-- último día de gracia) y F se mide con 12 días y no con 11: a 11 días, según
-- la hora UTC en que se corra, el servidor todavía puede contarlo como gracia.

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

create temp table _res(orden int, estado text, rol text, caso text, resultado text,
                       esperado text, detalle text) on commit drop;
grant insert, select on _res to authenticated, service_role;

-- Las filas sobre las que se escribe, sembradas como `postgres`.
insert into public.transactions (uid, church_id, deleted)
select 'probe-sl-'||v.nombre, (select ch from _quien limit 1), v.lapida
from (values ('vivo', false), ('lapida', true)) as v(nombre, lapida);

insert into public.depositos_bancarios (uid, church_id, fecha, periodo, monto, moneda,
                                        cuenta_banco, referencia, comprobante_path, deleted)
values ('probe-sl-dep',  (select ch from _quien limit 1), '2026-09-01', '2026-09', 1000, 'USD', 'Banco', null, null, false),
       ('probe-sl-dep2', (select ch from _quien limit 1), '2026-09-01', '2026-09', 1000, 'USD', 'Banco', null, null, false);

-- Los casos. `tesoreria` en el rol son el administrador y el tesorero. `:ch`
-- es la iglesia, `:yo` quien escribe, `:rol` su rol y `:e` el estado, para que ningún uid choque con el de otro caso.
create temp table _casos(orden int, rol text, caso text, sql text, esperado text) on commit drop;
insert into _casos values
  (1,  'administrador', 'leer movimientos',
       $q$select 1 from public.transactions where church_id = ':ch'$q$, 'SI'),
  (2,  'tesoreria', 'crear un movimiento',
       $q$insert into public.transactions (uid, church_id) values ('probe-sl-nuevo-:e-:rol', ':ch')$q$, 'NO (42501)'),
  (3,  'administrador', 'cambiar un movimiento vivo',
       $q$update public.transactions set concepto = 'x' where uid = 'probe-sl-vivo'$q$, 'NO (42501)'),
  (4,  'administrador', 'ponerle la lapida',
       $q$update public.transactions set deleted = true where uid = 'probe-sl-vivo'$q$, 'NO (42501)'),
  (5,  'administrador', 'borrar una lapida (compactacion)',
       $q$delete from public.transactions where uid = 'probe-sl-lapida'$q$, 'NO (42501)'),
  (6,  'administrador', 'apuntar en el registro',
       $q$insert into public.registro (uid, church_id) values ('probe-sl-reg-:e', ':ch')$q$, 'NO (42501)'),
  (7,  'administrador', 'pedir un folio (security definer)',
       $q$select public.siguiente_folio(':ch', 'ingreso')$q$, 'NO (42501)'),
  (8,  'administrador', 'cambiar el nombre de la iglesia',
       $q$update public.iglesias set nombre = nombre || ' ' where id = ':ch'$q$, 'NO (42501)'),
  (9,  'secretaria', 'crear un acta',
       $q$insert into public.actas (uid, church_id) values ('probe-sl-acta-:e', ':ch')$q$, 'NO (42501)'),
  (10, 'tesorero', 'subir el recibo de un deposito anterior',
       $q$insert into public.depositos_bancarios (uid, church_id, fecha, periodo, monto, moneda, cuenta_banco, referencia, comprobante_path, deleted)
          values ('probe-sl-dep', ':ch', '2026-09-01', '2026-09', 1000.0, 'USD', 'Banco', '', ':ch/recibo.jpg', false)
          on conflict (uid) do update set church_id = excluded.church_id, fecha = excluded.fecha, periodo = excluded.periodo,
            monto = excluded.monto, moneda = excluded.moneda, cuenta_banco = excluded.cuenta_banco,
            referencia = excluded.referencia, comprobante_path = excluded.comprobante_path, deleted = excluded.deleted$q$, 'SI'),
  (11, 'tesorero', 'ese upsert cambiando el monto',
       $q$insert into public.depositos_bancarios (uid, church_id, fecha, periodo, monto, moneda, cuenta_banco, referencia, comprobante_path, deleted)
          values ('probe-sl-dep2', ':ch', '2026-09-01', '2026-09', 999999, 'USD', 'Banco', '', ':ch/recibo.jpg', false)
          on conflict (uid) do update set monto = excluded.monto, comprobante_path = excluded.comprobante_path$q$, 'NO (42501)'),
  (12, 'tesorero', 'un deposito nuevo por upsert',
       $q$insert into public.depositos_bancarios (uid, church_id, monto) values ('probe-sl-dep-nuevo-:e', ':ch', 5)
          on conflict (uid) do update set monto = excluded.monto$q$, 'NO (42501)'),
  (13, 'tesorero', 'cambiar su propio perfil',
       $q$update public.perfiles set nombre = nombre where id = ':yo'$q$, 'SI');

do $$
declare
  est record;
  u   record;
  c   record;
  s   text;
  n   int;
  ch  uuid := (select ch from _quien limit 1);
begin
  for est in
    select * from (values
      (1, 'A vencida hace 20 dias',        'activa',   current_date - 20, true),
      (2, 'B gracia, vencio hace 3 dias',  'activa',   current_date - 3,  false),
      (3, 'C cancelada, pagada 20 dias',   'vencida',  current_date + 20, false),
      (4, 'D vencida sin fecha (pausa)',   'vencida',  null::date,        false),
      (5, 'E ultimo dia de gracia (10)',   'activa',   current_date - 10, false),
      (6, 'F vencio hace 12 dias',         'activa',   current_date - 12, false),
      (7, 'G cortesia',                    'cortesia', null::date,        false)
    ) as t(orden, nombre, sub_estado, sub_vence, completo)
  loop
    -- El estado, como `postgres`: exento de todo.
    update public.iglesias set sub_estado = est.sub_estado, sub_vence = est.sub_vence where id = ch;

    for c in select * from _casos where est.completo or orden = 2 order by orden loop
      -- `tesoreria`: quien escribe en Tesorería (la secretaria no, por su rol;
      -- lo suyo se mide con el acta).
      for u in select * from _quien
               where c.rol = rol or (c.rol = 'tesoreria' and rol <> 'secretaria') loop
        s := replace(replace(replace(replace(c.sql, ':ch', ch::text), ':yo', u.uid::text),
                             ':rol', u.rol), ':e', est.orden::text);
        perform set_config('request.jwt.claims',
                           json_build_object('sub', u.uid, 'role', 'authenticated')::text, true);
        set local role authenticated;
        begin
          execute s;
          get diagnostics n = row_count;
          insert into _res values (est.orden*100 + c.orden, est.nombre, u.rol, c.caso,
            case when n > 0 then 'SI' else 'NO (0 filas)' end,
            case when c.orden = 2 and est.orden in (1, 4, 6) then 'NO (42501)'
                 when c.orden = 2 then 'SI' else c.esperado end, '');
        exception when others then
          insert into _res values (est.orden*100 + c.orden, est.nombre, u.rol, c.caso,
            'NO ('||SQLSTATE||')',
            case when c.orden = 2 and est.orden in (1, 4, 6) then 'NO (42501)'
                 when c.orden = 2 then 'SI' else c.esperado end, left(SQLERRM, 80));
        end;
        reset role;
        perform set_config('request.jwt.claims', null, true);
      end loop;
    end loop;

    -- El webhook y `borrar-cuenta`: `service_role`, con su JWT.
    if est.completo then
      perform set_config('request.jwt.claims', json_build_object('role', 'service_role')::text, true);
      set local role service_role;
      begin
        insert into public.transactions (uid, church_id) values ('probe-sl-servicio', ch);
        insert into _res values (est.orden*100 + 99, est.nombre, 'service_role',
                                 'crear un movimiento', 'SI', 'SI', '');
      exception when others then
        insert into _res values (est.orden*100 + 99, est.nombre, 'service_role',
                                 'crear un movimiento', 'NO ('||SQLSTATE||')', 'SI', left(SQLERRM, 80));
      end;
      reset role;
      perform set_config('request.jwt.claims', null, true);
    end if;
  end loop;
end $$;

-- COBERTURA: toda tabla con `church_id` menos `perfiles`, más `iglesias`,
-- lleva el guarda. Es lo que caza la tabla nueva que nadie acordó proteger.
insert into _res
select 900, '—', '—', 'tablas SIN el guarda',
       coalesce(string_agg(c.relname, ', ' order by c.relname), '0'), '0',
       'toda tabla con church_id (menos perfiles) y iglesias'
from pg_class c
join pg_namespace ns on ns.oid = c.relnamespace
where ns.nspname = 'public' and c.relkind = 'r'
  and (c.relname = 'iglesias'
       or (c.relname <> 'perfiles'
           and exists (select 1 from information_schema.columns k
                       where k.table_schema='public' and k.table_name=c.relname
                         and k.column_name='church_id')))
  and not exists (select 1 from pg_trigger t
                  where t.tgrelid = c.oid and t.tgname = 'a0_solo_lectura_por_suscripcion');

insert into _res
select 901, '—', '—', 'la regla NO se llama desde la API',
       case when has_function_privilege('authenticated',
                   'public.iglesia_en_solo_lectura(uuid)', 'execute')
            then 'SE PUEDE' else '0' end, '0',
       'solo el disparador y service_role';

select estado, rol, caso, resultado, esperado,
       case when resultado like esperado||'%' then 'ok' else '### REVISAR' end as veredicto,
       detalle
from _res
order by orden, rol;

rollback;
