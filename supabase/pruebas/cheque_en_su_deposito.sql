-- El cheque de un corte llega con su depósito, medido. No leído.
--
-- Acompaña a `20261223c_el_cheque_va_en_su_deposito.sql`. Se corre entero y
-- acaba en `rollback`: no queda ninguna fila `probe-ch-%`.
--
-- **No se puede correr en el editor SQL del panel**: pierde las tablas
-- temporales entre sentencias. `psql`, MCP, o en local con PGlite.
--
-- Siembra una iglesia nueva y le presta, dentro de la transacción, un
-- administrador. Sin la migración, 01, 02, 03, 05, 06 y 07 salen mal.

begin;

create temp table _res(orden serial, caso text, resultado text, esperado text) on commit drop;
create temp table _ch(id uuid) on commit drop;
create temp table _yo(id uuid) on commit drop;
insert into _yo select id from public.perfiles where rol = 'administrador' order by id limit 1;
with i as (insert into public.iglesias (id, nombre, moneda) values (gen_random_uuid(), 'probe-ch', 'USD') returning id)
insert into _ch select id from i;
update public.perfiles set church_id = (select id from _ch) where id = (select id from _yo);

insert into public.banco_conexiones (uid, church_id, plaid_item_id, institucion, estado, historia_desde)
select 'probe-ch-con', id, 'probe-ch-item', 'Banco', 'activa', '2031-01-01' from _ch;
insert into public.banco_cuentas (uid, church_id, conexion_uid, plaid_account_id, nombre, tipo, subtipo, saldo_actual)
select 'probe-ch-chk', id, 'probe-ch-con', 'probe-ch-chk', 'Checking', 'depository', 'checking', 100000 from _ch;

-- $500 en efectivo y $500 en cheque, juntos en un corte ya depositado.
insert into public.transactions (uid, church_id, tipo, categoria, fecha, monto, metodo_pago, estado)
select v.uid, id, 'ingreso', 'varios', v.fecha, v.monto, v.metodo, 'aprobado' from _ch, (values
  ('probe-ch-ef',  '2031-01-04T16:00:00Z', 50000, 'Cash'),
  ('probe-ch-chq', '2031-01-04T16:00:00Z', 50000, 'Check 881')) v(uid, fecha, monto, metodo);
insert into public.depositos_bancarios (uid, church_id, fecha, monto)
select 'probe-ch-d1', id, '2031-01-05', 100000 from _ch;
insert into public.cortes (uid, church_id, fecha, estado, deposito_uid)
select 'probe-ch-c1', id, '2031-01-05', 'depositado', 'probe-ch-d1' from _ch;
insert into public.corte_movimientos (uid, church_id, corte_uid, tx_uid)
select v.tx || '-cm', id, 'probe-ch-c1', v.tx from _ch, (values ('probe-ch-ef'), ('probe-ch-chq')) v(tx);
insert into public.banco_movimientos (uid, church_id, cuenta_uid, plaid_transaction_id, fecha, monto, nombre,
                                      emparejado_tipo, emparejado_uid, emparejado_por)
select 'probe-ch-l1', id, 'probe-ch-chk', 'probe-ch-l1', '2031-01-06', 100000, 'DEPOSIT', 'deposito', 'probe-ch-d1', 'auto' from _ch;

create function pg_temp.segun() returns text language plpgsql as $$
declare v text;
begin
  perform set_config('request.jwt.claims', json_build_object('role', 'authenticated', 'sub', (select id from _yo))::text, true);
  set local role authenticated;
  select ingresos_sin_llegar || ' ' || segun_tamio into v from public.banco_conciliacion();
  reset role;
  perform set_config('request.jwt.claims', '', true);
  return v;
end $$;
create function pg_temp.anota(p_caso text, p_valor text, p_esperado text) returns void language sql as $$
  insert into _res(caso, resultado, esperado) values (p_caso, coalesce(p_valor, 'null'), p_esperado)
$$;

select pg_temp.anota('01 depositados juntos, el cheque no se cuenta otra vez', pg_temp.segun(), '0 100000');

-- Otro cheque en un corte que todavía no fue al banco: está en la mano.
insert into public.transactions (uid, church_id, tipo, categoria, fecha, monto, metodo_pago, estado)
select 'probe-ch-abi', id, 'ingreso', 'varios', '2031-01-11T16:00:00Z', 30000, 'Check', 'aprobado' from _ch;
insert into public.cortes (uid, church_id, fecha, estado) select 'probe-ch-c2', id, '2031-01-11', 'abierto' from _ch;
insert into public.corte_movimientos (uid, church_id, corte_uid, tx_uid)
select 'probe-ch-abi-cm', id, 'probe-ch-c2', 'probe-ch-abi' from _ch;
select pg_temp.anota('02 en un corte sin depositar, tampoco', pg_temp.segun(), '0 100000');

-- La línea de ese corte llega antes de que nadie registre el depósito: el
-- cheque no se la queda.
insert into public.banco_movimientos (uid, church_id, cuenta_uid, plaid_transaction_id, fecha, monto, nombre)
select 'probe-ch-l2', id, 'probe-ch-chk', 'probe-ch-l2', '2031-01-12', 30000, 'DEPOSIT' from _ch;
select public.banco_emparejar((select id from _ch));
select pg_temp.anota('03 el cheque no se empareja con la línea de su depósito',
  (select emparejado_uid from public.banco_movimientos where uid = 'probe-ch-l2'), 'null');
insert into public.depositos_bancarios (uid, church_id, fecha, monto) select 'probe-ch-d2', id, '2031-01-11', 30000 from _ch;
update public.cortes set estado = 'depositado', deposito_uid = 'probe-ch-d2' where uid = 'probe-ch-c2';
update public.banco_movimientos set emparejado_tipo = null, emparejado_uid = null, emparejado_por = null where uid = 'probe-ch-l2';
select public.banco_emparejar((select id from _ch));
select pg_temp.anota('04 y al registrar el depósito, casa con él',
  (select emparejado_uid from public.banco_movimientos where uid = 'probe-ch-l2'), 'probe-ch-d2');
select pg_temp.anota('05 y la cuenta sigue bien', pg_temp.segun(), '0 100000');

-- El cheque que no va en ningún corte sigue como siempre.
insert into public.transactions (uid, church_id, tipo, categoria, fecha, monto, metodo_pago, estado)
select 'probe-ch-tel', id, 'ingreso', 'varios', '2031-01-20T16:00:00Z', 12345, 'Check', 'aprobado' from _ch;
select pg_temp.anota('06 un cheque suelto sí espera al banco', pg_temp.segun(), '12345 112345');
-- Y al sacarlo de un corte vuelve a esperar.
update public.corte_movimientos set deleted = true where uid = 'probe-ch-chq-cm';
select pg_temp.anota('07 uno que se sacó del corte, también', pg_temp.segun(), '62345 162345');
insert into public.banco_movimientos (uid, church_id, cuenta_uid, plaid_transaction_id, fecha, monto, nombre)
select 'probe-ch-l3', id, 'probe-ch-chk', 'probe-ch-l3', '2031-01-22', 12345, 'MOBILE DEPOSIT' from _ch;
select public.banco_emparejar((select id from _ch));
select pg_temp.anota('08 el cheque suelto se empareja solo',
  (select emparejado_uid from public.banco_movimientos where uid = 'probe-ch-l3'), 'probe-ch-tel');

select orden, caso, resultado, esperado, case when resultado = esperado then 'ok' else '### REVISAR' end as veredicto
from _res order by orden;
rollback;
