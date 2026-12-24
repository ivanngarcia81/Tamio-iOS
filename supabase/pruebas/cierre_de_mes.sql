-- El cierre de mes, medido. No leído.
--
-- Acompaña a `20261223b_el_cierre_de_mes.sql`. Se corre entero y acaba en
-- `rollback`: no queda ninguna fila `probe-ci-%` ni aunque falle a mitad.
--
-- **No se puede correr en el editor SQL del panel**: pierde las tablas
-- temporales entre sentencias. `psql`, MCP, o en local con PGlite.
--
-- Siembra una iglesia nueva y le presta, dentro de la transacción, un usuario de
-- cada rol: así los saldos son los de la prueba y no se mezclan con nada.
--
-- **Las cifras son las del ejemplo de `docs/ENCARGO-CIERRE-DE-MES.md`** (octubre
-- de 2026): cheques $13,854.60 en el banco y $14,619.60 en libros, la tarjeta
-- debe $620.35, $180.00 en la mano y $14,179.25 en total. Si un día no dan eso,
-- o se rompió la cuenta o el encargo miente.
--
-- Lleva dentro lo que más fácil se rompe:
--   - la ofrenda del 31 de octubre a las 21:00, que en UTC ya es noviembre;
--   - un cheque de septiembre sin cobrar y otro de octubre que se cobra en
--     noviembre;
--   - un depósito en tránsito;
--   - un ingreso en CHEQUE que va dentro de un depósito: no se cuenta dos veces;
--   - el pago de la tarjeta, que son dos líneas y no es de los libros.
--
-- Lo que tiene que dar va en la columna `esperado`; todo en «ok».

begin;

create temp table _quien(rol text, uid uuid) on commit drop;
insert into _quien
select p.rol, min(p.id::text)::uuid from public.perfiles p
where p.church_id = (select church_id from public.perfiles group by church_id having count(distinct rol) = 3 limit 1)
group by p.rol;
do $$ begin
  if (select count(*) from _quien) <> 3 then
    raise exception 'No hay ninguna iglesia con los tres roles: el guion no puede medir.';
  end if;
end $$;

create temp table _res(orden serial, caso text, resultado text, esperado text) on commit drop;
create temp table _ch(id uuid) on commit drop;
with i as (insert into public.iglesias (id, nombre, moneda, saldo_inicial)
           values (gen_random_uuid(), 'probe-ci', 'USD', 1311590) returning id)
insert into _ch select id from i;
update public.perfiles set church_id = (select id from _ch) where id in (select uid from _quien);
update auth.users set last_sign_in_at = now() where id in (select uid from _quien);

-- Corre una sentencia como lo haría PostgREST con la sesión de ese rol. Devuelve
-- el SQLSTATE si falla, y si no, el valor de la consulta u «ok».
create function pg_temp.como(p_rol text, p_sql text) returns text language plpgsql as $$
declare v text; n bigint;
begin
  perform set_config('request.jwt.claims', json_build_object('role', 'authenticated',
    'sub', (select uid from _quien where rol = p_rol))::text, true);
  set local role authenticated;
  if p_sql ~* '^\s*select' then
    execute p_sql into v;
  else
    execute p_sql; get diagnostics n = row_count; v := case when n = 0 then 'cero filas' else 'ok' end;
  end if;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  return coalesce(v, 'null');
exception when others then
  reset role;
  perform set_config('request.jwt.claims', '', true);
  return sqlstate;
end $$;
create function pg_temp.mide(p_caso text, p_rol text, p_sql text, p_esperado text) returns void language sql as $$
  insert into _res(caso, resultado, esperado) values (p_caso, pg_temp.como(p_rol, p_sql), p_esperado)
$$;
create function pg_temp.anota(p_caso text, p_valor text, p_esperado text) returns void language sql as $$
  insert into _res(caso, resultado, esperado) values (p_caso, coalesce(p_valor, 'null'), p_esperado)
$$;
create function pg_temp.k(p_mes text, p_v int default 1) returns text language sql as $$
  select id::text || ':' || p_mes || ':' || p_v from _ch $$;
create function pg_temp.calc(p_mes text, p_v int default 1) returns jsonb language sql as $$
  select public.cierre_calculo(pg_temp.k(p_mes, p_v)) $$;
create function pg_temp.faltan(p_mes text, p_v int default 1) returns text language sql as $$
  select coalesce(string_agg(x ->> 'falta', ',' order by x ->> 'falta'), 'nada')
  from jsonb_array_elements(pg_temp.calc(p_mes, p_v) -> 'faltan') x $$;

-- Prepara algo, mide y lo DESHACE, conservando el resultado. No vale un
-- `rollback to savepoint`: se llevaría también lo anotado en `_res`, y los casos
-- de dentro desaparecerían sin decir nada (pasó en la primera corrida).
create function pg_temp.deshaz(p_caso text, p_prepara text, p_consulta text, p_esperado text) returns void language plpgsql as $$
declare v text;
begin
  begin
    execute p_prepara;
    execute p_consulta into v;
    raise exception using errcode = 'PT001', message = coalesce(v, 'null');
  exception when sqlstate 'PT001' then v := sqlerrm;
            when others then v := sqlstate || ' ' || sqlerrm;
  end;
  insert into _res(caso, resultado, esperado) values (p_caso, v, p_esperado);
end $$;

-- ─── La siembra ─────────────────────────────────────────────────────────────
insert into public.banco_conexiones (uid, church_id, plaid_item_id, institucion, estado, historial, historia_desde)
select 'probe-ci-con', id, 'probe-ci-item', 'Banco', 'activa', 'completo', '2026-09-01' from _ch;
insert into public.banco_cuentas (uid, church_id, conexion_uid, plaid_account_id, nombre, mascara, tipo, subtipo, cuenta_banco_tamio)
select v.uid, id, 'probe-ci-con', v.uid, v.nombre, v.mascara, v.tipo, v.sub, v.tamio from _ch, (values
  ('probe-ci-chk', 'Checking', '4821', 'depository', 'checking', 'Cuenta general'),
  ('probe-ci-visa', 'Visa', '0044', 'credit', 'credit card', 'Tarjeta')) v(uid, nombre, mascara, tipo, sub, tamio);

insert into public.transactions (uid, church_id, tipo, categoria, fecha, monto, moneda, metodo_pago, estado, comprobante_path)
select 'probe-ci-' || v.uid, id, v.tipo, 'varios', v.fecha, v.monto, 'USD', v.metodo, 'aprobado', 'x' from _ch, (values
  ('g1042', 'gasto',   '2026-09-28T16:00:00Z',  35000, 'Cheque 1042'),
  ('i-tr',  'ingreso', '2026-10-05T16:00:00Z', 100000, 'Transfer'),
  ('i-ef',  'ingreso', '2026-10-04T16:00:00Z', 400000, 'Efectivo'),
  ('i-ch',  'ingreso', '2026-10-11T16:00:00Z', 221500, 'Check'),
  ('i-31',  'ingreso', '2026-11-01T01:00:00Z', 100000, 'Cash'),
  ('g-ren', 'gasto',   '2026-10-06T16:00:00Z', 500000, 'Transfer'),
  ('g-luz', 'gasto',   '2026-10-20T16:00:00Z', 105630, 'Transfer'),
  ('g1047', 'gasto',   '2026-10-28T16:00:00Z',  12500, 'Cheque 1047'),
  ('g-tar', 'gasto',   '2026-10-15T16:00:00Z',  62035, 'Tarjeta')) v(uid, tipo, fecha, monto, metodo);

insert into public.depositos_bancarios (uid, church_id, fecha, periodo, monto, moneda, cuenta_banco)
select 'probe-ci-' || v.uid, id, v.fecha, left(v.fecha, 7), v.monto, 'USD', 'Cuenta general' from _ch, (values
  ('d1', '2026-10-05', 500000), ('d2', '2026-10-19', 232000), ('d3', '2026-10-31', 124000)) v(uid, fecha, monto);
insert into public.cortes (uid, church_id, fecha, nombre, cuenta_banco, estado)
select 'probe-ci-corte', id, '2026-10-19', 'Corte', 'Cuenta general', 'depositado' from _ch;
insert into public.corte_movimientos (uid, church_id, corte_uid, tx_uid)
select 'probe-ci-cm', id, 'probe-ci-corte', 'probe-ci-i-ch' from _ch;

insert into public.banco_movimientos (uid, church_id, cuenta_uid, plaid_transaction_id, fecha, monto, nombre,
                                      emparejado_tipo, emparejado_uid, emparejado_por)
select 'probe-ci-' || v.uid, id, 'probe-ci-' || v.cuenta, 'probe-ci-' || v.uid, v.fecha::date, v.monto, v.uid,
       v.tipo, 'probe-ci-' || v.con, 'auto' from _ch, (values
  ('l-d1',  'chk',  '2026-10-06',  500000, 'deposito',   'd1'),
  ('l-d2',  'chk',  '2026-10-20',  232000, 'deposito',   'd2'),
  ('l-tr',  'chk',  '2026-10-05',  100000, 'movimiento', 'i-tr'),
  ('l-ren', 'chk',  '2026-10-07', -500000, 'movimiento', 'g-ren'),
  ('l-luz', 'chk',  '2026-10-21', -105630, 'movimiento', 'g-luz'),
  ('l-tar', 'visa', '2026-10-16',  -62035, 'movimiento', 'g-tar')) v(uid, cuenta, fecha, monto, tipo, con);
insert into public.banco_movimientos (uid, church_id, cuenta_uid, plaid_transaction_id, fecha, monto, nombre)
select v.uid, id, v.cuenta, v.uid, '2026-10-22', v.monto, 'Pago tarjeta' from _ch, (values
  ('probe-ci-p1', 'probe-ci-chk', -85910), ('probe-ci-p2', 'probe-ci-visa', 85910)) v(uid, cuenta, monto);
update public.banco_movimientos set emparejado_tipo = 'linea', emparejado_uid = 'probe-ci-p2', emparejado_por = 'auto' where uid = 'probe-ci-p1';
update public.banco_movimientos set emparejado_tipo = 'linea', emparejado_uid = 'probe-ci-p1', emparejado_por = 'auto' where uid = 'probe-ci-p2';

-- ─── A · Preparar octubre ───────────────────────────────────────────────────
select pg_temp.mide('A01 sin cierres no hay candado: cambiar un gasto', 'tesorero',
  $$update public.transactions set monto = 105630 where uid = 'probe-ci-g-luz'$$, 'ok');
select pg_temp.mide('A02 la secretaria no prepara', 'secretaria',
  format($$insert into public.cierres (uid, church_id, periodo) values (%L, %L, '2026-10')$$, pg_temp.k('2026-10'), (select id from _ch)), '42501');
select pg_temp.mide('A03 el tesorero sí', 'tesorero',
  format($$insert into public.cierres (uid, church_id, periodo) values (%L, %L, '2026-10')$$, pg_temp.k('2026-10'), (select id from _ch)), 'ok');
select pg_temp.mide('A04 la app no escribe el estado', 'administrador',
  $$update public.cierres set estado = 'cerrado'$$, '42501');
select pg_temp.mide('A05 ni se inventa la versión 2', 'tesorero',
  format($$insert into public.cierres (uid, church_id, periodo, version) values (%L, %L, '2026-10', 2)$$, pg_temp.k('2026-10', 2), (select id from _ch)), '42501');
select pg_temp.anota('A06 qué falta al empezar', pg_temp.faltan('2026-10'), 'efectivo,motivo,saldo_final,saldo_final');

select pg_temp.mide('A07 el estado de cuenta de cheques', 'tesorero', format(
  $$insert into public.cierre_cuentas (uid, church_id, cierre_uid, cuenta_uid, desde, saldo_inicial, saldo_final, previas)
    values (%L, %L, %L, 'probe-ci-chk', '2026-10-01', 1245000, 1380960, '["movimiento:probe-ci-g1042"]')$$,
  pg_temp.k('2026-10') || ':probe-ci-chk', (select id from _ch), pg_temp.k('2026-10')), 'ok');
select pg_temp.mide('A08 y el de la tarjeta, en negativo', 'tesorero', format(
  $$insert into public.cierre_cuentas (uid, church_id, cierre_uid, cuenta_uid, desde, saldo_inicial, saldo_final)
    values (%L, %L, %L, 'probe-ci-visa', '2026-10-01', -85910, -62035)$$,
  pg_temp.k('2026-10') || ':probe-ci-visa', (select id from _ch), pg_temp.k('2026-10')), 'ok');
select pg_temp.mide('A09 el efectivo contado', 'tesorero', $$update public.cierres set efectivo_contado = 18000$$, 'ok');
select pg_temp.anota('A10 mal escrito: la diferencia', pg_temp.calc('2026-10') -> 'cuentas' -> 0 ->> 'diferencia', '-4500');
select pg_temp.mide('A11 así no se cierra', 'tesorero',
  format($$select public.cerrar_mes(%L, %L)$$, pg_temp.k('2026-10'), pg_temp.calc('2026-10') ->> 'huella'), '23514');
select pg_temp.mide('A12 bien escrito', 'tesorero',
  $$update public.cierre_cuentas set saldo_final = 1385460 where cuenta_uid = 'probe-ci-chk'$$, 'ok');

-- Las cifras del encargo, una por una.
select pg_temp.anota('B01 entradas', c ->> 'entradas', '832000'),
       pg_temp.anota('B02 salidas', c ->> 'salidas', '-691540'),
       pg_temp.anota('B03 diferencia', c ->> 'diferencia', '0'),
       pg_temp.anota('B04 cheques en libros', c ->> 'saldo_libros', '1461960'),
       pg_temp.anota('B05 las tres partidas pendientes',
         (select string_agg(p ->> 'monto', ',' order by p ->> 'dia') from jsonb_array_elements(c -> 'partidas') p), '-35000,-12500,124000')
from (select pg_temp.calc('2026-10') -> 'cuentas' -> 0 as c) x;
select pg_temp.anota('B06 la tarjeta en libros', r -> 'cuentas' -> 1 ->> 'saldo_libros', '-62035'),
       pg_temp.anota('B07 libros al empezar', r -> 'libros' ->> 'inicio', '1276590'),
       pg_temp.anota('B08 ingresos, con la ofrenda del 31 por la noche', r -> 'libros' ->> 'ingresos', '821500'),
       pg_temp.anota('B09 gastos', r -> 'libros' ->> 'gastos', '680165'),
       pg_temp.anota('B10 libros al terminar', r -> 'libros' ->> 'fin', '1417925'),
       pg_temp.anota('B11 la iglesia entera', r ->> 'total', '1417925'),
       pg_temp.anota('B12 sin explicar', r ->> 'sin_explicar', '0'),
       pg_temp.anota('B13 la primera vez no se espera ningún efectivo', r -> 'caja' ->> 'esperado', 'null'),
       pg_temp.anota('B14 no falta nada', pg_temp.faltan('2026-10'), 'nada')
from (select pg_temp.calc('2026-10') as r) x;

-- Cada cosa que impide cerrar, puesta y quitada.
select pg_temp.deshaz('B20 algo por revisar, aunque sea de agosto',
  $$insert into public.transactions (uid, church_id, tipo, categoria, fecha, monto, metodo_pago, estado)
    select 'probe-ci-pend', id, 'gasto', 'varios', '2026-08-02', 100, 'Transfer', 'pendiente' from _ch$$,
  $$select pg_temp.faltan('2026-10')$$, 'por_revisar');
select pg_temp.deshaz('B21 rechazado, no estorba',
  $$insert into public.transactions (uid, church_id, tipo, categoria, fecha, monto, metodo_pago, estado)
    select 'probe-ci-pend', id, 'gasto', 'varios', '2026-08-02', 100, 'Transfer', 'rechazado' from _ch$$,
  $$select pg_temp.faltan('2026-10')$$, 'nada');
select pg_temp.deshaz('B22 un cargo del banco sin apuntar',
  $$insert into public.banco_movimientos (uid, church_id, cuenta_uid, plaid_transaction_id, fecha, monto, nombre)
    select 'probe-ci-fee', id, 'probe-ci-chk', 'probe-ci-fee', '2026-10-30', -4500, 'SERVICE FEE' from _ch$$,
  $$select pg_temp.faltan('2026-10')$$, 'diferencia,sin_apuntar');
select pg_temp.deshaz('B23 una pareja que no suma lo mismo',
  $$update public.transactions set monto = 105600 where uid = 'probe-ci-g-luz'$$,
  $$select pg_temp.faltan('2026-10')$$, 'motivo,pareja');
select pg_temp.deshaz('B24 una apertura mal puesta en $100',
  $$update public.iglesias set saldo_inicial = 1321590 where nombre = 'probe-ci'$$,
  $$select pg_temp.faltan('2026-10') || ' ' || (pg_temp.calc('2026-10') ->> 'sin_explicar')$$, 'motivo -10000');
select pg_temp.deshaz('B25 con el motivo escrito se puede',
  $$update public.iglesias set saldo_inicial = 1321590 where nombre = 'probe-ci';
    update public.cierres set sin_explicar_motivo = 'Se revisará'$$,
  $$select pg_temp.faltan('2026-10')$$, 'nada');
select pg_temp.deshaz('B26 la tarjeta corta el 15: su compra y su pago quedan fuera, y todo sigue cuadrando',
  $$update public.cierre_cuentas set corte = '2026-10-15', saldo_final = -85910 where cuenta_uid = 'probe-ci-visa'$$,
  $$select pg_temp.faltan('2026-10') || ' ' || (pg_temp.calc('2026-10') ->> 'total')$$, 'nada 1417925');
select pg_temp.deshaz('B27 un depósito con su comisión',
  $$insert into public.transactions (uid, church_id, tipo, categoria, fecha, monto, metodo_pago, estado)
    select 'probe-ci-com', id, 'gasto', 'varios', '2026-10-20', 300, 'Transfer', 'aprobado' from _ch;
    update public.banco_movimientos set monto = 231700, comision_uid = 'probe-ci-com' where uid = 'probe-ci-l-d2';
    update public.cierre_cuentas set saldo_final = 1385160 where cuenta_uid = 'probe-ci-chk'$$,
  $$select pg_temp.faltan('2026-10') || ' ' || (pg_temp.calc('2026-10') ->> 'total')$$, 'nada 1417625');
select pg_temp.deshaz('B28 el historial del banco empieza a mitad de mes',
  $$update public.banco_conexiones set historia_desde = '2026-10-12' where uid = 'probe-ci-con'$$,
  $$select pg_temp.faltan('2026-10')$$, 'historial,historial');
select pg_temp.deshaz('B29 y se puede cerrar con esas cuentas sin conciliar',
  $$update public.banco_conexiones set historia_desde = '2026-10-12' where uid = 'probe-ci-con';
    update public.cierre_cuentas set sin_conciliar = true, saldo_final = case cuenta_uid when 'probe-ci-chk' then 1461960 else -62035 end$$,
  $$select pg_temp.faltan('2026-10') || ' ' || (pg_temp.calc('2026-10') ->> 'sin_explicar')$$, 'nada 0');
select pg_temp.deshaz('B30 el banco lo cobró el 31 y en Tamio es del 1 de noviembre',
  $$insert into public.transactions (uid, church_id, tipo, categoria, fecha, monto, metodo_pago, estado)
    select 'probe-ci-ade', id, 'gasto', 'varios', '2026-11-01T16:00:00Z', 1000, 'Transfer', 'aprobado' from _ch;
    insert into public.banco_movimientos (uid, church_id, cuenta_uid, plaid_transaction_id, fecha, monto, nombre, emparejado_tipo, emparejado_uid, emparejado_por)
    select 'probe-ci-ade', id, 'probe-ci-chk', 'probe-ci-ade', '2026-10-31', -1000, 'x', 'movimiento', 'probe-ci-ade', 'auto' from _ch;
    update public.cierre_cuentas set saldo_final = 1384460 where cuenta_uid = 'probe-ci-chk'$$,
  $$select pg_temp.faltan('2026-10') || ' ' || (pg_temp.calc('2026-10') ->> 'total')$$, 'nada 1417925');
select pg_temp.deshaz('B32 una transferencia metida en el corte tampoco se cuenta dos veces',
  $$insert into public.transactions (uid, church_id, tipo, categoria, fecha, monto, metodo_pago, estado)
    select 'probe-ci-tc', id, 'ingreso', 'varios', '2026-10-18T16:00:00Z', 7000, 'Transfer', 'aprobado' from _ch;
    insert into public.corte_movimientos (uid, church_id, corte_uid, tx_uid) select 'probe-ci-cm2', id, 'probe-ci-corte', 'probe-ci-tc' from _ch;
    update public.depositos_bancarios set monto = 239000 where uid = 'probe-ci-d2';
    update public.banco_movimientos set monto = 239000 where uid = 'probe-ci-l-d2';
    update public.cierre_cuentas set saldo_final = 1392460 where cuenta_uid = 'probe-ci-chk'$$,
  $$select pg_temp.faltan('2026-10') || ' ' || (pg_temp.calc('2026-10') ->> 'sin_explicar')$$, 'nada 0');
select pg_temp.deshaz('B31 los fondos suman los libros',
  $$insert into public.fondos (uid, church_id, nombre, saldo_inicial) select 'probe-ci-fo', id, 'Misiones', 50000 from _ch;
    update public.transactions set fondo = 'probe-ci-fo' where uid = 'probe-ci-i-tr';
    insert into public.traspasos_fondo (uid, church_id, fecha, de_fondo, monto) select 'probe-ci-tf', id, '2026-10-09', 'probe-ci-fo', 20000 from _ch$$,
  $$select string_agg(f ->> 'saldo', ',') from jsonb_array_elements(pg_temp.calc('2026-10') -> 'fondos') f$$, '1287925,130000');

-- ─── C · Cerrar ─────────────────────────────────────────────────────────────
select pg_temp.mide('C01 la secretaria no lo ve', 'secretaria', format($$select public.cierre_ver(%L)$$, pg_temp.k('2026-10')), '42501');
select pg_temp.mide('C02 ni lee la tabla', 'secretaria', $$select count(*) from public.cierres$$, '0');
select pg_temp.mide('C03 cerrar con cifras viejas', 'tesorero', format($$select public.cerrar_mes(%L, 'otra')$$, pg_temp.k('2026-10')), '40001');
select pg_temp.mide('C04 noviembre no antes que octubre… se crea', 'tesorero',
  format($$insert into public.cierres (uid, church_id, periodo) values (%L, %L, '2026-11')$$, pg_temp.k('2026-11'), (select id from _ch)), 'ok');
select pg_temp.mide('C05 el tesorero cierra y espera la segunda firma', 'tesorero',
  format($$select public.cerrar_mes(%L, %L) ->> 'estado'$$, pg_temp.k('2026-10'), pg_temp.calc('2026-10') ->> 'huella'), 'por_firmar');
select pg_temp.mide('C06 cerrarlo otra vez', 'administrador',
  format($$select public.cerrar_mes(%L, 'x')$$, pg_temp.k('2026-10')), '55000');
select pg_temp.mide('C07 quien cerró no firma', 'tesorero', format($$select public.firmar_cierre(%L)$$, pg_temp.k('2026-10')), '42501');

-- ─── D · El candado, ya desde la primera firma ──────────────────────────────
select pg_temp.mide('D01 cambiar el monto', 'administrador', $$update public.transactions set monto = 1 where uid = 'probe-ci-g-luz'$$, '42501');
select pg_temp.mide('D02 cambiar la categoría', 'administrador', $$update public.transactions set categoria = 'otra' where uid = 'probe-ci-g-luz'$$, '42501');
select pg_temp.mide('D03 borrarlo', 'administrador', $$update public.transactions set deleted = true where uid = 'probe-ci-g-luz'$$, '42501');
select pg_temp.mide('D04 llevarlo a noviembre', 'administrador', $$update public.transactions set fecha = '2026-11-05' where uid = 'probe-ci-g-luz'$$, '42501');
select pg_temp.mide('D05 la ofrenda del 31 por la noche es de octubre', 'administrador', $$update public.transactions set monto = 1 where uid = 'probe-ci-i-31'$$, '42501');
select pg_temp.mide('D06 uno de agosto, anterior al primer cierre', 'tesorero', format(
  $$insert into public.transactions (uid, church_id, tipo, fecha, monto, estado) values ('probe-ci-n1', %L, 'gasto', '2026-08-01', 5, 'aprobado')$$, (select id from _ch)), '42501');
select pg_temp.mide('D07 uno nuevo de octubre, aunque sea pendiente', 'tesorero', format(
  $$insert into public.transactions (uid, church_id, tipo, fecha, monto, estado) values ('probe-ci-n2', %L, 'gasto', '2026-10-30', 5, 'pendiente')$$, (select id from _ch)), '42501');
select pg_temp.mide('D08 uno de noviembre', 'tesorero', format(
  $$insert into public.transactions (uid, church_id, tipo, categoria, fecha, monto, metodo_pago, estado, comprobante_path) values ('probe-ci-n3', %L, 'gasto', 'varios', '2026-11-03T15:00:00Z', 500, 'Transfer', 'aprobado', 'x')$$, (select id from _ch)), 'ok');
select pg_temp.mide('D09 meterlo en octubre', 'tesorero', $$update public.transactions set fecha = '2026-10-30' where uid = 'probe-ci-n3'$$, '42501');
select pg_temp.mide('D10 el comprobante sí', 'tesorero', $$update public.transactions set comprobante_path = 'y', notas = 'z' where uid = 'probe-ci-g-luz'$$, 'ok');
select pg_temp.mide('D11 ligar el aporte a su persona, también', 'tesorero', $$update public.transactions set member_uid = 'm', aportante_nombre = 'Ana' where uid = 'probe-ci-i-ef'$$, 'ok');
select pg_temp.mide('D12 el upsert de la app con el mismo contenido', 'tesorero', format(
  $$insert into public.transactions (uid, church_id, tipo, categoria, subcategoria, fecha, monto, metodo_pago, estado, comprobante_path)
    values ('probe-ci-g-luz', %L, 'gasto', 'varios', '', '2026-10-20T16:00:00Z', 105630, 'Transfer', 'aprobado', 'w')
    on conflict (uid) do update set tipo = excluded.tipo, categoria = excluded.categoria, subcategoria = excluded.subcategoria,
      fecha = excluded.fecha, monto = excluded.monto, comprobante_path = excluded.comprobante_path$$, (select id from _ch)), 'ok');
select pg_temp.mide('D13 un depósito de octubre', 'tesorero', $$update public.depositos_bancarios set monto = 1 where uid = 'probe-ci-d1'$$, '42501');
select pg_temp.mide('D14 su recibo sí', 'tesorero', $$update public.depositos_bancarios set comprobante_path = 'r', referencia = 'R1' where uid = 'probe-ci-d1'$$, 'ok');
select pg_temp.mide('D15 un corte depositado', 'tesorero', $$update public.cortes set deleted = true where uid = 'probe-ci-corte'$$, '42501');
select pg_temp.mide('D16 firmar el corte después, sí', 'administrador', $$update public.cortes set segunda_firma = 'Ana' where uid = 'probe-ci-corte'$$, 'ok');
select pg_temp.mide('D17 sacar un aporte de ese corte', 'tesorero', $$update public.corte_movimientos set deleted = true where uid = 'probe-ci-cm'$$, '42501');
select pg_temp.mide('D18 deshacer una pareja del banco', 'tesorero', $$update public.banco_movimientos set emparejado_tipo = null, emparejado_uid = null, emparejado_por = null where uid = 'probe-ci-l-luz'$$, '42501');
select pg_temp.mide('D19 el saldo de apertura', 'administrador', $$update public.iglesias set saldo_inicial = 0 where nombre = 'probe-ci'$$, '42501');
select pg_temp.mide('D20 el teléfono de la iglesia sí', 'administrador', $$update public.iglesias set telefono = '1' where nombre = 'probe-ci'$$, 'ok');
select pg_temp.mide('D21 un traspaso de octubre', 'tesorero', format(
  $$insert into public.traspasos_fondo (uid, church_id, fecha, a_fondo, monto) values ('probe-ci-t', %L, '2026-10-10', 'f', 5)$$, (select id from _ch)), '42501');
select pg_temp.mide('D22 un fondo con apertura', 'tesorero', format(
  $$insert into public.fondos (uid, church_id, nombre, saldo_inicial) values ('probe-ci-f1', %L, 'F', 5)$$, (select id from _ch)), '42501');
select pg_temp.mide('D23 un fondo sin apertura sí', 'tesorero', format(
  $$insert into public.fondos (uid, church_id, nombre) values ('probe-ci-f2', %L, 'F')$$, (select id from _ch)), 'ok');
select pg_temp.mide('D24 el saldo del estado de cuenta ya cerrado', 'tesorero', $$update public.cierre_cuentas set saldo_final = 1$$, '42501');
select pg_temp.mide('D25 colar una cuenta en el cierre', 'tesorero', format(
  $$insert into public.cierre_cuentas (uid, church_id, cierre_uid, cuenta_uid) values (%L, %L, %L, 'z')$$, pg_temp.k('2026-10') || ':z', (select id from _ch), pg_temp.k('2026-10')), '42501');
-- Plaid no lleva sesión de persona: sí puede.
update public.banco_movimientos set nombre = 'corregido' where uid = 'probe-ci-l-luz';
select pg_temp.anota('D26 Plaid corrige una línea', (select nombre from public.banco_movimientos where uid = 'probe-ci-l-luz'), 'corregido');

-- ─── E · Firmar, devolver, reabrir ──────────────────────────────────────────
select pg_temp.mide('E01 devolver sin nota', 'administrador', format($$select public.devolver_cierre(%L, ' ')$$, pg_temp.k('2026-10')), '23514');
select pg_temp.deshaz('E02 devolver con nota lo desbloquea', $$select 1$$,
  $$select pg_temp.como('administrador', format('select public.devolver_cierre(%L, ''Falta un recibo'') ->> ''estado''', pg_temp.k('2026-10')))
        || ' ' || pg_temp.como('tesorero', 'update public.transactions set categoria = ''otra'' where uid = ''probe-ci-g-luz''')$$, 'preparando ok');
select pg_temp.mide('E04 firma el administrador', 'administrador', format($$select public.firmar_cierre(%L) ->> 'estado'$$, pg_temp.k('2026-10')), 'cerrado');
select pg_temp.mide('E05 la secretaria ve que está cerrado', 'secretaria', $$select periodo || ' ' || estado from public.meses_cerrados()$$, '2026-10 cerrado');
select pg_temp.mide('E06 el tesorero no reabre', 'tesorero', format($$select public.reabrir_cierre(%L, 'x')$$, pg_temp.k('2026-10')), '42501');
select pg_temp.anota('E07 el Registro lo cuenta', (select string_agg(tipo, ',' order by tipo) from public.registro where church_id = (select id from _ch)), 'mesCerrado,mesFirmado');

-- ─── F · Noviembre se encadena ──────────────────────────────────────────────
-- Se cobran el depósito en tránsito y el cheque 1047; el 1042 sigue sin cobrar.
insert into public.banco_movimientos (uid, church_id, cuenta_uid, plaid_transaction_id, fecha, monto, nombre)
select v.uid, id, 'probe-ci-chk', v.uid, v.fecha::date, v.monto, v.uid from _ch, (values
  ('probe-ci-n-d3', '2026-11-02', 124000), ('probe-ci-n-47', '2026-11-04', -12500), ('probe-ci-n-g', '2026-11-04', -500)) v(uid, fecha, monto);
select pg_temp.mide('F01 el cheque de octubre se empareja en noviembre', 'tesorero',
  $$update public.banco_movimientos set emparejado_tipo = 'movimiento', emparejado_uid = 'probe-ci-g1047', emparejado_por = 'T' where uid = 'probe-ci-n-47'$$, 'ok');
select pg_temp.mide('F02 y el depósito en tránsito', 'tesorero',
  $$update public.banco_movimientos set emparejado_tipo = 'deposito', emparejado_uid = 'probe-ci-d3', emparejado_por = 'T' where uid = 'probe-ci-n-d3'$$, 'ok');
select pg_temp.mide('F03 y el gasto de noviembre', 'tesorero',
  $$update public.banco_movimientos set emparejado_tipo = 'movimiento', emparejado_uid = 'probe-ci-n3', emparejado_por = 'T' where uid = 'probe-ci-n-g'$$, 'ok');
select pg_temp.mide('F04 el estado de cuenta de noviembre', 'tesorero', format(
  $$insert into public.cierre_cuentas (uid, church_id, cierre_uid, cuenta_uid, saldo_final) values
    (%1$L || ':probe-ci-chk', %2$L, %1$L, 'probe-ci-chk', 1496460), (%1$L || ':probe-ci-visa', %2$L, %1$L, 'probe-ci-visa', -62035)$$,
  pg_temp.k('2026-11'), (select id from _ch)), 'ok');
select pg_temp.mide('F05 el efectivo', 'tesorero', format($$update public.cierres set efectivo_contado = 18000 where uid = %L$$, pg_temp.k('2026-11')), 'ok');
select pg_temp.anota('F06 el saldo inicial sale de octubre', r -> 'cuentas' -> 0 ->> 'saldo_inicial', '1385460'),
       pg_temp.anota('F07 solo queda el 1042', (select string_agg(p ->> 'uid', ',') from jsonb_array_elements(r -> 'cuentas' -> 0 -> 'partidas') p), 'probe-ci-g1042'),
       pg_temp.anota('F08 el efectivo esperado sale de lo contado', r -> 'caja' ->> 'esperado', '18000'),
       pg_temp.anota('F09 cuadra', pg_temp.faltan('2026-11') || ' ' || (r ->> 'sin_explicar'), 'nada 0')
from (select pg_temp.calc('2026-11') as r) x;
-- Octubre, mirado hoy, sigue diciendo lo mismo: el 1047 aún no se había cobrado.
select pg_temp.anota('F10 octubre no cambia por lo de noviembre', pg_temp.calc('2026-10') -> 'cuentas' -> 0 ->> 'saldo_libros', '1461960');

select pg_temp.mide('F11 cierra el administrador', 'administrador',
  format($$select public.cerrar_mes(%L, %L) ->> 'estado'$$, pg_temp.k('2026-11'), pg_temp.calc('2026-11') ->> 'huella'), 'por_firmar');
select pg_temp.mide('F12 reabrir octubre con noviembre cerrado', 'administrador', format($$select public.reabrir_cierre(%L, 'x')$$, pg_temp.k('2026-10')), '55000');
select pg_temp.mide('F13 reabrir sin motivo', 'administrador', format($$select public.reabrir_cierre(%L, '')$$, pg_temp.k('2026-11')), '23514');
select pg_temp.mide('F14 reabrir noviembre', 'administrador', format($$select public.reabrir_cierre(%L, 'Faltó un gasto') ->> 'version'$$, pg_temp.k('2026-11')), '2');
select pg_temp.anota('F15 la versión 1 se guarda con su foto', (select estado || ' ' || (resumen ->> 'total') from public.cierres where uid = pg_temp.k('2026-11')), 'reabierto 1417425');
select pg_temp.anota('F16 y la 2 trae lo ya escrito', pg_temp.faltan('2026-11', 2), 'nada');
select pg_temp.mide('F17 octubre sigue cerrado', 'administrador', $$update public.transactions set monto = 1 where uid = 'probe-ci-g-luz'$$, '42501');
select pg_temp.mide('F18 noviembre no', 'tesorero', $$update public.transactions set categoria = 'otra' where uid = 'probe-ci-n3'$$, 'ok');

-- ─── G · Casos raros ────────────────────────────────────────────────────────
select pg_temp.deshaz('G01 una sola persona con Tesorería: se cierra con una firma',
  $$update public.perfiles set rol = 'secretaria' where id = (select uid from _quien where rol = 'tesorero')$$,
  $$select pg_temp.como('administrador', format('select (r ->> ''estado'') || '' '' || (r ->> ''una_firma'') from public.cerrar_mes(%L, %L) r',
      pg_temp.k('2026-11', 2), pg_temp.calc('2026-11', 2) ->> 'huella'))$$, 'cerrado true');
select pg_temp.deshaz('G02 sin banco se puede cerrar igual',
  $$update public.banco_conexiones set estado = 'desconectada' where uid = 'probe-ci-con';
    update public.cierres set cuentas_fuera = 1399425 where estado = 'preparando'$$,
  $$select pg_temp.faltan('2026-11', 2) || ' ' || (pg_temp.calc('2026-11', 2) ->> 'sin_banco')$$, 'nada true');
select pg_temp.deshaz('G03 un mes que no ha terminado no se cierra',
  $$insert into public.cierres (uid, church_id, periodo, efectivo_contado) select id::text || ':2999-01:1', id, '2999-01', 0 from _ch$$,
  $$select (pg_temp.faltan('2999-01') like '%mes_sin_terminar%')::text$$, 'true');
select pg_temp.deshaz('G05 dos meses de golpe tampoco: falta el de en medio',
  $$update public.cierres set periodo = '2026-12', uid = replace(uid, '2026-11', '2026-12') where estado = 'preparando'$$,
  $$select (pg_temp.faltan('2026-12', 2) like '%orden%')::text$$, 'true');
select pg_temp.mide('G04 la app no llama a la cuenta por dentro', 'administrador', format($$select public.cierre_calculo(%L)$$, pg_temp.k('2026-10')), '42501');

select orden, caso, resultado, esperado,
       case when resultado = esperado then 'ok' else '### REVISAR' end as veredicto
from _res order by orden;

rollback;
