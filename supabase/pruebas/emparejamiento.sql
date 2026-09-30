-- El emparejamiento automático y el «Según Tamio», medidos. No leídos.
--
-- Acompaña a `20260930_el_banco_se_empareja_solo.sql` y a `20260930b_lo_que_pide_la_mac.sql`
-- (la tarjeta por método asignado, la comisión y `emparejado_en`). Se corre entero y acaba
-- en `rollback`: no queda ninguna fila `probe-em-%` ni aunque falle a mitad.
--
-- **No se puede correr en el editor SQL del panel**: pierde las tablas
-- temporales entre sentencias. `psql` o MCP.
--
-- Siembra en la iglesia de prueba (la que tiene los tres roles) con fechas de
-- **2031** y montos raros, para que nada de lo que ya tiene la iglesia caiga
-- dentro de las ventanas de fechas. Sus cuentas de Plaid de verdad se
-- apartan (lápida) dentro de la transacción: la principal tiene que ser la de
-- la prueba.
--
-- LO QUE TIENE QUE DAR:
--
--   depósitos
--     d1   monto exacto, 2 días después, cuenta asignada          EMPAREJA
--     d2   dos depósitos iguales para una línea                   BANDEJA
--     d3   el banco lo asienta 7 días después                     BANDEJA
--     d4   otra cuenta                                            BANDEJA
--     d5   emparejado a mano con diferencia: se respeta           A MANO
--     d6   emparejado a mano con su comisión (m14)                A MANO
--   movimientos
--     m1   transferencia, 2 días                                  EMPAREJA
--     m2   cheque, 24 días                                        EMPAREJA
--     m3   transferencia, 24 días                                 BANDEJA
--     m4   dos gastos iguales, el nombre desempata (Comcast)      EMPAREJA
--     m5   dos gastos iguales con el mismo nombre                 BANDEJA
--     m6   «Tarjeta» (sin asignar): la línea de la Visa           EMPAREJA
--     m7   «Card» (débito) con una línea de cheques               EMPAREJA
--     m13  «Tarjeta de la iglesia» (asignada a la Visa): hay la
--          misma línea en cheques y en la Visa; solo vale la Visa  EMPAREJA (Visa)
--     m14  la comisión de d6 no se empareja con otra línea         BANDEJA
--     m8   ingreso en efectivo                                    BANDEJA
--     m9   ingreso rechazado                                      BANDEJA
--     m10  sin método: se intenta                                 EMPAREJA
--     m11  la línea del banco está pendiente                      BANDEJA
--     m12  ingreso «por revisar»                                  EMPAREJA
--   líneas entre sí
--     l1   sale de cheques, entra en la tarjeta                   EMPAREJA (las dos)
--     l2   sale de cheques, entra en ahorro                       BANDEJA
--   la segunda corrida no hace nada                               0 0 0
--   el administrador no puede llamar a banco_emparejar             NO 42501
--   el «Según Tamio» de las tres cuentas                          cifras a mano, abajo
--   pareja a mano de dos líneas en sentido contrario (tesorero)   SI
--   pareja a mano de dos líneas que salen las dos                 NO 23514
--   emparejado_en: lo pone el servidor al emparejar, a mano y en auto
--   deshacer lo vuelve null y suelta la comisión
--   «no es de los libros» también lleva fecha
--   la app no puede escribir emparejado_en                         NO 42501
--   una comisión que es un ingreso                                  NO 23514
--   una comisión en una línea sin pareja                            NO 23514
--   `banco_metodo_clave` con lo que hay escrito en la base        como la app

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

create temp table _res(orden int, caso text, resultado text, esperado text) on commit drop;
grant insert, select on _res to authenticated, service_role;

create temp table _ch(ch uuid) on commit drop;
insert into _ch select (select ch from _quien limit 1);
grant select on _ch to authenticated, service_role;

update public.iglesias set sub_estado = 'cortesia', sub_vence = null
where id = (select ch from _ch);

-- Las cuentas de Plaid que ya tiene la iglesia, fuera (se deshace al final).
update public.banco_cuentas set deleted = true where church_id = (select ch from _ch);

-- ── La siembra ──

insert into public.banco_conexiones (uid, church_id, plaid_item_id, institucion)
select 'probe-em-con', ch, 'probe-em-item', 'Banco de prueba' from _ch;

insert into public.banco_cuentas (uid, church_id, conexion_uid, plaid_account_id, nombre,
                                  tipo, subtipo, saldo_actual, cuenta_banco_tamio)
select v.uid, (select ch from _ch), 'probe-em-con', 'acc-'||v.uid, v.nombre, v.tipo, v.subtipo, v.saldo, v.asig
from (values
  ('probe-em-chk', 'Checking', 'depository', 'checking',    1000000, 'Chase ··4821'),
  ('probe-em-sav', 'Saving',   'depository', 'savings',       20000, null),
  ('probe-em-tdc', 'Visa',     'credit',     'credit card',   50000, 'Tarjeta de la iglesia')
) as v(uid, nombre, tipo, subtipo, saldo, asig);

insert into public.depositos_bancarios (uid, church_id, fecha, monto, moneda, cuenta_banco, deleted)
select v.uid, (select ch from _ch), v.fecha, v.monto, 'USD', v.cuenta, false
from (values
  ('probe-em-d1',  '2031-03-02', 123457, 'Chase ··4821'),
  ('probe-em-d2a', '2031-03-03',  77700, 'chase ··4821'),   -- en minúsculas: se normaliza
  ('probe-em-d2b', '2031-03-03',  77700, 'Chase ··4821'),
  ('probe-em-d3',  '2031-03-06',  55500, 'Chase ··4821'),
  ('probe-em-d4',  '2031-03-07',  66600, 'Otra cuenta'),
  ('probe-em-d5',  '2031-03-05', 100000, 'Chase ··4821'),
  ('probe-em-d6',  '2031-03-08',  60000, 'Chase ··4821')
) as v(uid, fecha, monto, cuenta);

insert into public.transactions (uid, church_id, tipo, estado, monto, fecha, metodo_pago,
                                 beneficiario, aportante_nombre, deleted)
select v.uid, (select ch from _ch), v.tipo, v.estado, v.monto, v.fecha||'T15:00:00Z', v.metodo,
       v.benef, v.aport, false
from (values
  ('probe-em-m1',  'gasto',   'aprobado',  45000, '2031-03-10', 'Transfer',      'Luz',        null),
  ('probe-em-m2',  'gasto',   'aprobado',  88800, '2031-03-01', 'Cheque 8823',   'Imprenta',   null),
  ('probe-em-m3',  'gasto',   'aprobado',  88801, '2031-03-01', 'Transferencia', 'Imprenta',   null),
  ('probe-em-m4a', 'gasto',   'aprobado',  31400, '2031-03-15', 'Transfer',      'Comcast',    null),
  ('probe-em-m4b', 'gasto',   'aprobado',  31400, '2031-03-15', 'Transfer',      'Home Depot', null),
  ('probe-em-m5a', 'gasto',   'aprobado',  27100, '2031-03-15', 'Transfer',      'Walmart',    null),
  ('probe-em-m5b', 'gasto',   'aprobado',  27100, '2031-03-15', 'Transfer',      'Walmart',    null),
  ('probe-em-m6',  'gasto',   'aprobado',  19900, '2031-03-05', 'Tarjeta',       'Amazon',     null),
  ('probe-em-m7',  'gasto',   'aprobado',  19901, '2031-03-15', 'Card',          'Amazon',     null),
  ('probe-em-m8',  'ingreso', 'aprobado',  50500, '2031-03-10', 'Efectivo',      null,         'Ana'),
  ('probe-em-m9',  'ingreso', 'rechazado', 60600, '2031-03-10', 'Transfer',      null,         'Luis'),
  ('probe-em-m10', 'gasto',   'aprobado',  70700, '2031-03-10', '',              'Agua',       null),
  ('probe-em-m11', 'gasto',   'aprobado',  12300, '2031-03-10', 'Transfer',      'Gas',        null),
  ('probe-em-m12', 'ingreso', 'pendiente', 40400, '2031-03-10', 'Transfer',      null,         'Juan'),
  ('probe-em-m13', 'gasto',   'aprobado',  23300, '2031-03-12', 'Tarjeta de la iglesia', 'Office Depot', null),
  ('probe-em-m14', 'gasto',   'aprobado',    300, '2031-03-09', 'Transfer',      'Chase',      null)
) as v(uid, tipo, estado, monto, fecha, metodo, benef, aport);

insert into public.banco_movimientos (uid, church_id, cuenta_uid, plaid_transaction_id,
                                      fecha, monto, nombre, pendiente, ignorado)
select v.uid, (select ch from _ch), v.cuenta, 'plaid-'||v.uid, v.fecha::date, v.monto, v.nombre,
       v.pend, v.ign
from (values
  ('probe-em-c-old', 'probe-em-chk', '2031-02-20',   1000, 'OLD',                false, true),
  ('probe-em-c-d1',  'probe-em-chk', '2031-03-04', 123457, 'DEPOSIT',            false, false),
  ('probe-em-c-d2',  'probe-em-chk', '2031-03-04',  77700, 'DEPOSIT',            false, false),
  ('probe-em-c-d3',  'probe-em-chk', '2031-03-13',  55500, 'DEPOSIT',            false, false),
  ('probe-em-c-d4',  'probe-em-chk', '2031-03-08',  66600, 'DEPOSIT',            false, false),
  ('probe-em-c-d5',  'probe-em-chk', '2031-03-06',  99965, 'DEPOSIT',            false, false),
  ('probe-em-c-m1',  'probe-em-chk', '2031-03-12', -45000, 'ACH ELECTRIC',       false, false),
  ('probe-em-c-m2',  'probe-em-chk', '2031-03-25', -88800, 'CHECK 8823',         false, false),
  ('probe-em-c-m3',  'probe-em-chk', '2031-03-25', -88801, 'ACH PRINT',          false, false),
  ('probe-em-c-m4',  'probe-em-chk', '2031-03-16', -31400, 'COMCAST CABLE 800',  false, false),
  ('probe-em-c-m5',  'probe-em-chk', '2031-03-16', -27100, 'WALMART #123',       false, false),
  ('probe-em-t-m6',  'probe-em-tdc', '2031-03-06', -19900, 'AMAZON MKTP',        false, false),
  ('probe-em-c-m7',  'probe-em-chk', '2031-03-16', -19901, 'AMAZON MKTP',        false, false),
  ('probe-em-c-m8',  'probe-em-chk', '2031-03-10',  50500, 'DEPOSIT',            false, false),
  ('probe-em-c-m9',  'probe-em-chk', '2031-03-10',  60600, 'ZELLE FROM LUIS',    false, false),
  ('probe-em-c-m10', 'probe-em-chk', '2031-03-11', -70700, 'CITY WATER',         false, false),
  ('probe-em-c-m11', 'probe-em-chk', '2031-03-11', -12300, 'GAS CO',             true,  false),
  ('probe-em-c-m12', 'probe-em-chk', '2031-03-11',  40400, 'ZELLE FROM JUAN',    false, false),
  ('probe-em-c-l1',  'probe-em-chk', '2031-03-20',-250000, 'PAYMENT TO CARD',    false, false),
  ('probe-em-t-l1',  'probe-em-tdc', '2031-03-21', 250000, 'PAYMENT THANK YOU',  false, false),
  ('probe-em-c-l2',  'probe-em-chk', '2031-03-22',  -3300, 'TRANSFER TO SAV',    false, false),
  ('probe-em-s-l2',  'probe-em-sav', '2031-03-22',   3300, 'TRANSFER FROM CHK',  false, false),
  ('probe-em-c-d6',  'probe-em-chk', '2031-03-09',  59700, 'DEPOSIT',            false, false),
  ('probe-em-c-x',   'probe-em-chk', '2031-03-09',   -300, 'SERVICE FEE',        false, false),
  ('probe-em-t-m13', 'probe-em-tdc', '2031-03-13', -23300, 'OFFICE DEPOT #22',   false, false),
  ('probe-em-c-m13', 'probe-em-chk', '2031-03-13', -23300, 'OFFICE DEPOT #22',   false, false)
) as v(uid, cuenta, fecha, monto, nombre, pend, ign);

-- d5: el tesorero lo emparejó a mano antes, aunque el banco quitó 35 céntimos.
update public.banco_movimientos
   set emparejado_tipo = 'deposito', emparejado_uid = 'probe-em-d5', emparejado_por = 'Ana'
 where uid = 'probe-em-c-d5';
-- d6: igual, pero con la comisión de $3 apuntada como gasto (m14).
update public.banco_movimientos
   set emparejado_tipo = 'deposito', emparejado_uid = 'probe-em-d6', emparejado_por = 'Ana',
       comision_uid = 'probe-em-m14'
 where uid = 'probe-em-c-d6';

-- ── Las dos corridas, como el servidor ──

do $$
declare
  r1 jsonb;
  r2 jsonb;
begin
  perform set_config('request.jwt.claims', json_build_object('role', 'service_role')::text, true);
  set local role service_role;
  r1 := public.banco_emparejar((select ch from _ch));
  r2 := public.banco_emparejar((select ch from _ch));
  reset role;
  perform set_config('request.jwt.claims', null, true);

  insert into _res values
    (1, 'primera corrida', r1::text, '{"lineas": 1, "depositos": 1, "movimientos": 8}'),
    (2, 'segunda corrida', r2::text, '{"lineas": 0, "depositos": 0, "movimientos": 0}');
end $$;

-- ── Qué quedó emparejado con qué ──

insert into _res
select 10 + row_number() over (order by e.linea), 'pareja de '||e.linea,
       coalesce(m.emparejado_tipo||':'||m.emparejado_uid||' '||m.emparejado_por, 'bandeja'), e.esperado
from (values
  ('probe-em-c-d1',  'deposito:probe-em-d1 auto'),
  ('probe-em-c-d2',  'bandeja'),
  ('probe-em-c-d3',  'bandeja'),
  ('probe-em-c-d4',  'bandeja'),
  ('probe-em-c-d5',  'deposito:probe-em-d5 Ana'),
  ('probe-em-c-m1',  'movimiento:probe-em-m1 auto'),
  ('probe-em-c-m2',  'movimiento:probe-em-m2 auto'),
  ('probe-em-c-m3',  'bandeja'),
  ('probe-em-c-m4',  'movimiento:probe-em-m4a auto'),
  ('probe-em-c-m5',  'bandeja'),
  ('probe-em-t-m6',  'movimiento:probe-em-m6 auto'),
  ('probe-em-c-m7',  'movimiento:probe-em-m7 auto'),
  ('probe-em-c-m8',  'bandeja'),
  ('probe-em-c-m9',  'bandeja'),
  ('probe-em-c-m10', 'movimiento:probe-em-m10 auto'),
  ('probe-em-c-m11', 'bandeja'),
  ('probe-em-c-m12', 'movimiento:probe-em-m12 auto'),
  ('probe-em-c-l1',  'linea:probe-em-t-l1 auto'),
  ('probe-em-t-l1',  'linea:probe-em-c-l1 auto'),
  ('probe-em-c-l2',  'bandeja'),
  ('probe-em-s-l2',  'bandeja'),
  ('probe-em-c-d6',  'deposito:probe-em-d6 Ana'),
  ('probe-em-c-x',   'bandeja'),
  ('probe-em-t-m13', 'movimiento:probe-em-m13 auto'),
  ('probe-em-c-m13', 'bandeja')
) as e(linea, esperado)
left join public.banco_movimientos m on m.uid = e.linea;

-- ── Nadie más llama al emparejamiento ──

do $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub',
    (select uid from _quien where rol = 'administrador'), 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.banco_emparejar((select ch from _ch));
    insert into _res values (40, 'administrador llama a banco_emparejar', 'SI', 'NO (42501)');
  exception when others then
    insert into _res values (40, 'administrador llama a banco_emparejar', 'NO ('||SQLSTATE||')', 'NO (42501)');
  end;
  reset role;
  perform set_config('request.jwt.claims', null, true);
end $$;

-- ── El «Según Tamio» ──
--
-- Cheques (asignada a «Chase ··4821», principal de cheques):
--   saldo del banco                                        1,000,000
--   + depósitos sin llegar   d2a + d2b + d3 = 77,700·2 + 55,500   210,900
--     (d4 es de otra cuenta; d1, d5 y d6 están emparejados)
--   + ingresos sin llegar    m8 efectivo, m9 rechazado, m12 emparejado      0
--   + gastos sin llegar      m3 + m4b + m5a + m5b + m11
--                            = 88,801 + 31,400 + 27,100·2 + 12,300  −186,701
--     (m7 y m13 están emparejados; m14 es la comisión de d6)
--   − sin apuntar            c-d2 77,700 + c-d3 55,500 + c-d4 66,600
--                            − c-m3 88,801 − c-m5 27,100 + c-m8 50,500
--                            + c-m9 60,600 − c-l2 3,300 − c-m13 23,300
--                            − c-x 300
--                            = 168,099  (c-old ignorada, c-m11 pendiente)
--   + diferencia parejas     d5: 100,000 − 99,965 = 35
--                            d6: 60,000 − 59,700 − 300 (comisión) = 0
--   = 1,000,000 + 210,900 − 186,701 − 168,099 + 35         = 856,135
--
-- Visa: −50,000 (lo que se debe); m6 y m13 emparejados: −50,000.
-- Ahorro: sin asignar y no es la única cuenta: 20,000 − s-l2 3,300 = 16,700.

do $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub',
    (select uid from _quien where rol = 'secretaria'), 'role', 'authenticated')::text, true);
  set local role authenticated;

  insert into _res
  select 50 + row_number() over (order by c.nombre), 'segun Tamio: '||c.nombre,
         concat_ws(' ', c.saldo_banco, c.depositos_sin_llegar, c.ingresos_sin_llegar,
                   c.gastos_sin_llegar, c.sin_apuntar, c.diferencia_parejas, '=', c.segun_tamio),
         e.esperado
  from public.banco_conciliacion() c
  join (values
    ('Checking', '1000000 210900 0 -186701 168099 35 = 856135'),
    ('Saving',   '20000 0 0 0 3300 0 = 16700'),
    ('Visa',     '-50000 0 0 0 0 0 = -50000')
  ) as e(nombre, esperado) on e.nombre = c.nombre;

  -- La secretaria no ve otra iglesia: solo las tres de la prueba.
  insert into _res
  select 59, 'la secretaria ve solo su iglesia (cuentas)', count(*)::text, '3'
  from public.banco_conciliacion();

  reset role;
  perform set_config('request.jwt.claims', null, true);
end $$;

-- ── A mano: dos líneas entre sí (tesorero) ──

do $$
declare
  n int;
begin
  perform set_config('request.jwt.claims', json_build_object('sub',
    (select uid from _quien where rol = 'tesorero'), 'role', 'authenticated')::text, true);
  set local role authenticated;

  begin
    update public.banco_movimientos
       set emparejado_tipo = 'linea', emparejado_uid = 'probe-em-s-l2', emparejado_por = 'Tesorero'
     where uid = 'probe-em-c-l2';
    get diagnostics n = row_count;
    insert into _res values (60, 'tesorero: sale de cheques con entra en ahorro',
                             case when n > 0 then 'SI' else 'NO (0 filas)' end, 'SI');
  exception when others then
    insert into _res values (60, 'tesorero: sale de cheques con entra en ahorro', 'NO ('||SQLSTATE||')', 'SI');
  end;

  begin
    update public.banco_movimientos
       set emparejado_tipo = 'linea', emparejado_uid = 'probe-em-c-m5', emparejado_por = 'Tesorero'
     where uid = 'probe-em-c-m3';
    insert into _res values (61, 'tesorero: dos líneas que salen', 'SI', 'NO (23514)');
  exception when others then
    insert into _res values (61, 'tesorero: dos líneas que salen', 'NO ('||SQLSTATE||')', 'NO (23514)');
  end;

  reset role;
  perform set_config('request.jwt.claims', null, true);
end $$;

-- ── Cuándo, y la comisión (20260930b) ──

insert into _res
select 62, 'emparejado_en puesto (auto, a mano y con comisión)',
       count(*) filter (where emparejado_en is not null)::text, count(*)::text
from public.banco_movimientos
where uid in ('probe-em-c-d1', 'probe-em-c-m4', 'probe-em-c-d5', 'probe-em-c-d6', 'probe-em-c-l1');

do $$
declare
  r record;
begin
  perform set_config('request.jwt.claims', json_build_object('sub',
    (select uid from _quien where rol = 'tesorero'), 'role', 'authenticated')::text, true);
  set local role authenticated;

  -- Deshacer d6: la fecha vuelve a null y la comisión se suelta.
  update public.banco_movimientos set emparejado_tipo = null, emparejado_uid = null, emparejado_por = null
   where uid = 'probe-em-c-d6';
  -- «No es de los libros»: lleva fecha.
  update public.banco_movimientos set ignorado = true, emparejado_por = 'Tesorero'
   where uid = 'probe-em-c-x';

  begin
    update public.banco_movimientos set emparejado_en = now() - interval '1 year' where uid = 'probe-em-c-d1';
    insert into _res values (66, 'la app escribe emparejado_en', 'SI', 'NO (42501)');
  exception when others then
    insert into _res values (66, 'la app escribe emparejado_en', 'NO ('||SQLSTATE||')', 'NO (42501)');
  end;
  begin
    update public.banco_movimientos set comision_uid = 'probe-em-m12' where uid = 'probe-em-c-d1';
    insert into _res values (67, 'comisión que es un ingreso', 'SI', 'NO (23514)');
  exception when others then
    insert into _res values (67, 'comisión que es un ingreso', 'NO ('||SQLSTATE||')', 'NO (23514)');
  end;
  begin
    update public.banco_movimientos set comision_uid = 'probe-em-m14' where uid = 'probe-em-c-d2';
    insert into _res values (68, 'comisión en una línea sin pareja', 'SI', 'NO (23514)');
  exception when others then
    insert into _res values (68, 'comisión en una línea sin pareja', 'NO ('||SQLSTATE||')', 'NO (23514)');
  end;

  reset role;
  perform set_config('request.jwt.claims', null, true);

  select * into r from public.banco_movimientos where uid = 'probe-em-c-d6';
  insert into _res values (63, 'deshacer: fecha y comisión',
    coalesce(r.emparejado_en::text, 'null')||' '||coalesce(r.comision_uid, 'null'), 'null null');
  select * into r from public.banco_movimientos where uid = 'probe-em-c-x';
  insert into _res values (64, '«no es de los libros» lleva fecha',
    case when r.emparejado_en is not null then 'SI' else 'NO' end, 'SI');
end $$;

-- ── El método, como la app ──

insert into _res
select 70 + row_number() over (), 'metodo «'||coalesce(v.m, 'NULL')||'»', coalesce(public.banco_metodo_clave(v.m), 'null'), v.e
from (values
  ('Cash', 'efectivo'), ('Efectivo', 'efectivo'), ('efectivo', 'efectivo'),
  ('Check', 'cheque'), ('Cheque 8823', 'cheque'),
  ('Transfer', 'transferencia'), ('Transferencia SPEI', 'transferencia'), ('ACH', 'transferencia'),
  ('Card', 'tarjeta'), ('Tarjeta de débito', 'tarjeta'),
  ('Direct debit', 'domiciliado'), ('Domiciliado', 'domiciliado'),
  ('', 'null'), (null, 'null'), ('Zelle', 'null')
) as v(m, e);

select orden, caso, resultado, esperado,
       case when resultado = esperado then 'ok' else '### REVISAR' end as veredicto
from _res
order by orden;

rollback;
