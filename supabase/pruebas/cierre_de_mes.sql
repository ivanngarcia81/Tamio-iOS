-- El cierre de mes, medido. No leído.
--
-- Acompaña a `20261224_el_cierre_de_mes.sql`. Se corre entero y acaba en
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
select pg_temp.deshaz('B23 una diferencia anotada no impide cerrar, y cuadra',
  $$update public.transactions set monto = 105600 where uid = 'probe-ci-g-luz'$$,
  $$select pg_temp.faltan('2026-10') || ' ' || (r ->> 'sin_explicar') || ' ' || (r -> 'cuentas' -> 0 ->> 'anotadas_total')
         || ' ' || (r -> 'cuentas' -> 0 -> 'anotadas' -> 0 ->> 'linea') from (select pg_temp.calc('2026-10') as r) x$$,
  'nada 0 30 probe-ci-l-luz');
select pg_temp.deshaz('B33 el ejemplo de C3: $500 en Tamio, $497 en el banco',
  $$update public.banco_movimientos set monto = 499700 where uid = 'probe-ci-l-d1';
    update public.cierre_cuentas set saldo_final = 1385160 where cuenta_uid = 'probe-ci-chk'$$,
  $$select pg_temp.faltan('2026-10') || ' ' || (r -> 'cuentas' -> 0 ->> 'saldo_libros') || ' ' || (r ->> 'sin_explicar')
    from (select pg_temp.calc('2026-10') as r) x$$, 'nada 1461960 0');
select pg_temp.deshaz('B34 una comisión sin aprobar no explica la diferencia',
  $$insert into public.transactions (uid, church_id, tipo, categoria, fecha, monto, metodo_pago, estado)
    select 'probe-ci-com', id, 'gasto', 'varios', '2026-11-02T15:00:00Z', 300, 'Transfer', 'pendiente' from _ch;
    update public.banco_movimientos set monto = 499700, comision_uid = 'probe-ci-com' where uid = 'probe-ci-l-d1';
    update public.cierre_cuentas set saldo_final = 1385160 where cuenta_uid = 'probe-ci-chk'$$,
  $$select pg_temp.faltan('2026-10') || ' ' || (pg_temp.calc('2026-10') -> 'cuentas' -> 0 ->> 'anotadas_total')$$, 'nada 300');
select pg_temp.deshaz('B35 la tarjeta corta el 15: lo de después lleva el día en que el banco lo vio',
  $$update public.cierre_cuentas set corte = '2026-10-15', saldo_final = -85910 where cuenta_uid = 'probe-ci-visa'$$,
  $$select string_agg((p ->> 'uid') || '=' || (p ->> 'visto'), ',' order by p ->> 'uid')
    from jsonb_array_elements(pg_temp.calc('2026-10') -> 'cuentas' -> 1 -> 'partidas') p$$,
  'probe-ci-g-tar=2026-10-16,probe-ci-p2=2026-10-22');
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
  $$update public.banco_conexiones set historia_desde = '2026-10-12' where uid = 'probe-ci-con';
    update public.banco_movimientos set deleted = true where fecha < '2026-10-12' and church_id = (select id from _ch)$$,
  $$select pg_temp.faltan('2026-10')$$, 'historial,motivo');
select pg_temp.deshaz('B36 y deja de faltar si las líneas de antes se completaron',
  $$update public.banco_conexiones set historia_desde = '2026-10-12' where uid = 'probe-ci-con'$$,
  $$select pg_temp.faltan('2026-10')$$, 'nada');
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

-- ─── H · Del papel (C5) ─────────────────────────────────────────────────────
-- Un cargo de $45.00 del 3 de noviembre que el banco no manda. Corre con octubre
-- cerrado y noviembre preparándose en su versión 2.
insert into public.transactions (uid, church_id, tipo, categoria, fecha, monto, metodo_pago, estado, comprobante_path)
select 'probe-ci-fee' || n, id, 'gasto', 'varios', '2026-11-05T15:00:00Z', 4500, 'Transfer', 'aprobado', 'x' from _ch, generate_series(1, 3) n;
create function pg_temp.papel(p_uid text, p_fecha text, p_monto bigint, p_mov text) returns text language sql as $$
  select format('select public.apuntar_del_papel(%L, ''probe-ci-chk'', %L, %s, %L, ''Service fee'') ->> ''origen''', p_uid, p_fecha, p_monto, p_mov) $$;
select pg_temp.mide('H01 la secretaria no', 'secretaria', pg_temp.papel('probe-ci-pa', '2026-11-05', -4500, 'probe-ci-fee1'), '42501');
select pg_temp.mide('H02 de un importe distinto al gasto, no', 'tesorero', pg_temp.papel('probe-ci-pa', '2026-11-05', -4400, 'probe-ci-fee1'), '23503');
select pg_temp.mide('H03 un gasto como si entrara, no', 'tesorero', pg_temp.papel('probe-ci-pa', '2026-11-05', 4500, 'probe-ci-fee1'), '23514');
select pg_temp.mide('H04 en un estado de cuenta cerrado, no', 'tesorero', pg_temp.papel('probe-ci-pa', '2026-10-30', -4500, 'probe-ci-fee1'), '42501');
select pg_temp.mide('H05 bien, sí', 'tesorero', pg_temp.papel('probe-ci-pa', '2026-11-05', -4500, 'probe-ci-fee1'), 'papel');
select pg_temp.mide('H06 repetirla devuelve la misma', 'tesorero', pg_temp.papel('probe-ci-pa', '2026-11-05', -4500, 'probe-ci-fee1'), 'papel');
select pg_temp.anota('H07 y hay una sola, con su pareja', (select count(*) || ' ' || min(emparejado_uid) from public.banco_movimientos
  where origen = 'papel' and church_id = (select id from _ch)), '1 probe-ci-fee1');
select pg_temp.deshaz('H08 cuenta en las salidas y explica el papel',
  $$update public.transactions set deleted = true where uid in ('probe-ci-fee2', 'probe-ci-fee3');
    update public.cierre_cuentas set saldo_final = 1491960 where cierre_uid = pg_temp.k('2026-11', 2) and cuenta_uid = 'probe-ci-chk'$$,
  $$select pg_temp.faltan('2026-11', 2) || ' ' || (pg_temp.calc('2026-11', 2) ->> 'sin_explicar')$$, 'nada 0');
select pg_temp.mide('H09 la app sigue sin poder insertar líneas', 'administrador', format(
  $$insert into public.banco_movimientos (uid, church_id, cuenta_uid, fecha, monto, origen) values ('probe-ci-x', %L, 'probe-ci-chk', '2026-11-05', 1, 'papel')$$, (select id from _ch)), '42501');

-- Plaid la manda dos días después, y con otra fecha.
create function pg_temp.plaid(p_id text, p_fecha date, p_monto bigint, p_nombre text) returns void language sql as $$
  insert into public.banco_movimientos (church_id, cuenta_uid, plaid_transaction_id, fecha, monto, nombre, deleted)
  select id, 'probe-ci-chk', p_id, p_fecha, p_monto, p_nombre, false from _ch
  on conflict (plaid_transaction_id) do update set fecha = excluded.fecha, monto = excluded.monto, nombre = excluded.nombre, deleted = false $$;
select pg_temp.plaid('pl-fee', '2026-11-07', -4500, 'SERVICE CHARGE');
select pg_temp.anota('H10 si el banco la manda, se junta', (select (public.banco_emparejar(id) is not null)::text from _ch), 'true');
select pg_temp.anota('H11 queda la del papel, con su fecha y su pareja', (select string_agg(uid || ' ' || origen || ' ' || fecha || ' ' || nombre || ' ' || emparejado_uid, ',')
  from public.banco_movimientos where monto = -4500 and not deleted and church_id = (select id from _ch)),
  'probe-ci-pa banco 2026-11-05 SERVICE CHARGE probe-ci-fee1');
select pg_temp.plaid('pl-fee', '2026-11-08', -4500, 'SERVICE CHARGE 2');
select pg_temp.anota('H12 y lo siguiente que mande Plaid cae en ella', (select string_agg(uid || ' ' || fecha || ' ' || nombre, ',')
  from public.banco_movimientos where monto = -4500 and not deleted and church_id = (select id from _ch)), 'probe-ci-pa 2026-11-05 SERVICE CHARGE 2');
select pg_temp.mide('H13 ya confirmada, no se quita', 'tesorero', $$select public.quitar_del_papel('probe-ci-pa')$$, 'P0002');

-- Una igual que el banco sí mandó y está suelta: esa es la que se empareja.
select pg_temp.plaid('pl-fee2', '2026-11-20', -4500, 'SERVICE CHARGE');
select pg_temp.mide('H14 el banco ya la mandó: no se escribe otra', 'tesorero', pg_temp.papel('probe-ci-pb', '2026-11-18', -4500, 'probe-ci-fee2'), '23505');
select pg_temp.mide('H15 a más de cinco días es otra', 'tesorero', pg_temp.papel('probe-ci-pb', '2026-11-26', -4500, 'probe-ci-fee2'), 'papel');
select pg_temp.anota('H16 y no se juntan', (select public.banco_juntar_papel(id)::text from _ch), '0');
select pg_temp.mide('H17 se quita, y el gasto queda suelto', 'tesorero', $$select public.quitar_del_papel('probe-ci-pb')$$, '');
select pg_temp.anota('H18 quitada', (select deleted::text || coalesce(emparejado_uid, ' sin pareja') from public.banco_movimientos where uid = 'probe-ci-pb'), 'true sin pareja');
select pg_temp.deshaz('H19 una igual que ya estaba antes del papel es otro cargo',
  $$insert into public.banco_movimientos (uid, church_id, cuenta_uid, origen, fecha, fecha_papel, monto, emparejado_tipo, emparejado_uid, emparejado_por)
    select 'probe-ci-pc', id, 'probe-ci-chk', 'papel', '2026-11-21', '2026-11-21', -4500, 'movimiento', 'probe-ci-fee3', 'T' from _ch;
    update public.banco_movimientos set created_at = created_at - interval '1 day' where plaid_transaction_id = 'pl-fee2'$$,
  $$select public.banco_juntar_papel(id)::text from _ch$$, '0');

-- Lo que ya estaba apuntado y al banco le falta la línea (C22c), con un depósito.
insert into public.depositos_bancarios (uid, church_id, fecha, periodo, monto, moneda, cuenta_banco)
select 'probe-ci-dp', id, '2026-11-10', '2026-11', 30000, 'USD', 'Cuenta general' from _ch;
create function pg_temp.papel_de(p_monto bigint, p_apunte text, p_tipo text) returns text language sql as $$
  select format('select public.apuntar_del_papel(''probe-ci-pd'', ''probe-ci-chk'', ''2026-11-12'', %s, %L, ''Deposit'', %L) ->> ''emparejado_uid''',
                p_monto, p_apunte, p_tipo) $$;
create function pg_temp.pendiente(p_uid text) returns text language sql as $$
  select count(*)::text from jsonb_array_elements(pg_temp.calc('2026-11', 2) -> 'cuentas') c,
                             jsonb_array_elements(c -> 'partidas') p where p ->> 'uid' = p_uid $$;
select pg_temp.mide('H20 un depósito de otro importe, no', 'tesorero', pg_temp.papel_de(29900, 'probe-ci-dp', 'deposito'), '23503');
select pg_temp.mide('H21 un depósito como si saliera, no', 'tesorero', pg_temp.papel_de(-30000, 'probe-ci-dp', 'deposito'), '23503');
select pg_temp.mide('H22 un depósito dicho movimiento, no', 'tesorero', pg_temp.papel_de(30000, 'probe-ci-dp', 'movimiento'), '23503');
select pg_temp.mide('H23 una línea no se empareja con otra desde aquí', 'tesorero', pg_temp.papel_de(30000, 'probe-ci-dp', 'linea'), '23514');
select pg_temp.anota('H24 estaba en tránsito', pg_temp.pendiente('probe-ci-dp'), '1');
select pg_temp.deshaz('H25 el depósito, sí, y deja de estarlo',
  $$select set_config('probe.papel', pg_temp.como('tesorero', pg_temp.papel_de(30000, 'probe-ci-dp', 'deposito')), true)$$,
  $$select current_setting('probe.papel') || ' ' || pg_temp.pendiente('probe-ci-dp')$$, 'probe-ci-dp 0');
update public.depositos_bancarios set deleted = true where uid = 'probe-ci-dp';

-- ─── I · La caja se cuenta hoy (C6) ─────────────────────────────────────────
-- El ejemplo del diseño: $180.00 al 31 de octubre, entran $310.00 y hoy hay $490.00.
-- Se reabre octubre dentro de cada caso para que haya algo que contar.
create function pg_temp.contar(p_centavos bigint, p_cuando timestamptz) returns void language sql as $$
  update public.cierres set estado = 'reabierto' where uid = pg_temp.k('2026-10');
  delete from public.cierres where periodo = '2026-11';
  insert into public.transactions (uid, church_id, tipo, categoria, fecha, monto, metodo_pago, estado)
  select 'probe-ci-e1', id, 'ingreso', 'varios', '2026-11-04T16:00:00Z', 40000, 'Efectivo', 'aprobado' from _ch
  union all select 'probe-ci-e2', id, 'gasto', 'varios', '2026-11-05T16:00:00Z', 9000, 'Efectivo', 'aprobado' from _ch
  union all select 'probe-ci-e3', id, 'ingreso', 'varios', '2026-11-09T16:00:00Z', 7700, 'Efectivo', 'aprobado' from _ch;
  insert into public.cierres (uid, church_id, periodo, version, efectivo_contado, efectivo_contado_en)
  select pg_temp.k('2026-10', 2), id, '2026-10', 2, p_centavos, p_cuando from _ch;
$$;
select pg_temp.deshaz('I01 hoy hay $490, y al 31 de octubre había $180', $$select pg_temp.contar(49000, '2026-11-05T20:00:00Z')$$,
  $$select (c ->> 'desde_entonces') || ' ' || (c ->> 'al_terminar') || ' ' || (c ->> 'contado_dia') from (select pg_temp.calc('2026-10', 2) -> 'caja' as c) x$$, '31000 18000 2026-11-05');
select pg_temp.deshaz('I02 lo apuntado después de contar no mueve el conteo', $$select pg_temp.contar(49000, '2026-11-05T20:00:00Z');
    insert into public.transactions (uid, church_id, tipo, categoria, fecha, monto, metodo_pago, estado)
    select 'probe-ci-e4', id, 'ingreso', 'varios', '2026-11-05T22:00:00Z', 10000, 'Efectivo', 'aprobado' from _ch;
    update public.cierres set nota = 'x' where uid = pg_temp.k('2026-10', 2)$$,
  $$select pg_temp.calc('2026-10', 2) -> 'caja' ->> 'al_terminar'$$, '18000');
select pg_temp.deshaz('I03 contar otra vez sí lo cuenta', $$select pg_temp.contar(49000, '2026-11-05T20:00:00Z');
    insert into public.transactions (uid, church_id, tipo, categoria, fecha, monto, metodo_pago, estado)
    select 'probe-ci-e4', id, 'ingreso', 'varios', '2026-11-05T22:00:00Z', 10000, 'Efectivo', 'aprobado' from _ch;
    update public.cierres set efectivo_contado = 59000, efectivo_contado_en = '2026-11-05T23:00:00Z' where uid = pg_temp.k('2026-10', 2)$$,
  $$select pg_temp.calc('2026-10', 2) -> 'caja' ->> 'al_terminar'$$, '18000');
select pg_temp.deshaz('I04 sin día, se contó el último del mes', $$select pg_temp.contar(18000, null)$$,
  $$select (c ->> 'desde_entonces') || ' ' || (c ->> 'al_terminar') from (select pg_temp.calc('2026-10', 2) -> 'caja' as c) x$$, '0 18000');
select pg_temp.deshaz('I05 el mes siguiente se encadena con lo que había al terminar',
  -- Contar pone `efectivo_desde` a lo suyo: aquí se escribe después.
  $$update public.cierres set efectivo_contado = 49000 where uid = pg_temp.k('2026-10');
    update public.cierres set efectivo_desde = 31000 where uid = pg_temp.k('2026-10')$$,
  $$select pg_temp.calc('2026-11', 2) -> 'caja' ->> 'esperado'$$, '18000');
select pg_temp.mide('I06 la app no escribe lo que entró desde entonces', 'tesorero', $$update public.cierres set efectivo_desde = 1$$, '42501');

-- ─── J · El banco cambia un mes cerrado (C15) ───────────────────────────────
select pg_temp.anota('J01 nada ha cambiado', (select pg_temp.como('tesorero', 'select count(*) from public.cierres_con_cambios()')), '0');
update public.banco_movimientos set monto = -105810 where uid = 'probe-ci-l-luz';
create function pg_temp.cambios() returns text language sql as $$
  select pg_temp.como('tesorero', 'select periodo || '' '' || (select string_agg((x ->> ''linea'') || '' '' || coalesce(x ->> ''antes'', ''-'') || '' '' || coalesce(x ->> ''ahora'', ''-''), '','') from jsonb_array_elements(cambios) x) from public.cierres_con_cambios()') $$;
select pg_temp.anota('J02 corrige una línea de octubre', pg_temp.cambios(), '2026-10 probe-ci-l-luz -105630 -105810');
select pg_temp.anota('J03 la secretaria no lo ve', pg_temp.como('secretaria', 'select count(*) from public.cierres_con_cambios()'), '0');
select pg_temp.anota('J04 noviembre sigue contando octubre con lo de entonces', pg_temp.calc('2026-11', 2) -> 'cuentas' -> 0 ->> 'anotadas_total', '0');
select pg_temp.mide('J05 anotar lo que no se vio', 'tesorero', format('select public.anotar_cambios(%L, ''otra'')', pg_temp.k('2026-10')), '40001');
select pg_temp.mide('J06 dejarlo anotado', 'tesorero', format(
  'select jsonb_array_length(public.anotar_cambios(%L, (select huella from public.cierres_con_cambios())) -> ''cambios_anotados'')', pg_temp.k('2026-10')), '1');
select pg_temp.anota('J07 ya no avisa', pg_temp.cambios(), 'null');
select pg_temp.anota('J08 y las cifras del cierre no se movieron', (select resumen ->> 'total' from public.cierres where uid = pg_temp.k('2026-10')), '1417925');
update public.banco_movimientos set monto = -105900 where uid = 'probe-ci-l-luz';
select pg_temp.anota('J09 si vuelve a cambiar, avisa desde lo anotado', pg_temp.cambios(), '2026-10 probe-ci-l-luz -105810 -105900');
select pg_temp.deshaz('J10 una línea quitada', $$update public.banco_movimientos set monto = -105810 where uid = 'probe-ci-l-luz'; update public.banco_movimientos set deleted = true where uid = 'probe-ci-l-tar'$$,
  'select pg_temp.cambios()', '2026-10 probe-ci-l-tar -62035 -');
update public.banco_movimientos set monto = -105630 where uid = 'probe-ci-l-luz';
select pg_temp.deshaz('J11 el banco le cambia la fecha a noviembre: no se cuenta dos veces',
  $$update public.banco_movimientos set fecha = '2026-11-02' where uid = 'probe-ci-l-luz'$$,
  $$select (pg_temp.calc('2026-11', 2) -> 'cuentas' -> 0 -> 'lineas' ? 'probe-ci-l-luz')::text$$, 'false');
select pg_temp.plaid('pl-tarde', '2026-10-31', -1100, 'LLEGA TARDE');
select pg_temp.anota('J12 una de octubre que llega tarde entra en noviembre',
  (select (pg_temp.calc('2026-11', 2) -> 'cuentas' -> 0 -> 'lineas' ? uid)::text from public.banco_movimientos where plaid_transaction_id = 'pl-tarde'), 'true');
select pg_temp.mide('J13 y se puede apuntar', 'tesorero', $$update public.banco_movimientos set ignorado = true where plaid_transaction_id = 'pl-tarde'$$, 'ok');
select pg_temp.mide('J14 la de la foto, no', 'tesorero', $$update public.banco_movimientos set emparejado_tipo = null, emparejado_uid = null where uid = 'probe-ci-l-luz'$$, '42501');

-- ─── K · Una diferencia anotada se arrastra y se corrige ────────────────────
-- $500 en Tamio, $497 en el banco, en octubre y ya cerrado.
create function pg_temp.con_tres_dolares() returns void language sql as $$
  update public.banco_movimientos set monto = 499700 where uid = 'probe-ci-l-d1';
  update public.cierres set resumen = jsonb_set(resumen, '{cuentas,0,lineas,probe-ci-l-d1}', '499700') where uid = pg_temp.k('2026-10') $$;
select pg_temp.deshaz('K01 noviembre la trae de octubre', 'select pg_temp.con_tres_dolares()',
  $$select pg_temp.calc('2026-11', 2) -> 'cuentas' -> 0 ->> 'anotadas_total'$$, '300');
select pg_temp.deshaz('K02 y se apunta como gasto en noviembre sin reabrir octubre', $$select pg_temp.con_tres_dolares();
    insert into public.transactions (uid, church_id, tipo, categoria, fecha, monto, metodo_pago, estado, comprobante_path)
    select 'probe-ci-com3', id, 'gasto', 'varios', '2026-11-10T16:00:00Z', 300, 'Transfer', 'aprobado', 'x' from _ch;
    select pg_temp.como('tesorero', 'update public.banco_movimientos set comision_uid = ''probe-ci-com3'' where uid = ''probe-ci-l-d1''')$$,
  $$select (select comision_uid from public.banco_movimientos where uid = 'probe-ci-l-d1')
    || ' ' || (pg_temp.calc('2026-11', 2) -> 'cuentas' -> 0 ->> 'anotadas_total')$$, 'probe-ci-com3 0');
select pg_temp.deshaz('K03 con un gasto de octubre, no', 'select pg_temp.con_tres_dolares()',
  $$select pg_temp.como('tesorero', 'update public.banco_movimientos set comision_uid = ''probe-ci-g1047'' where uid = ''probe-ci-l-d1''')$$, '42501');

-- ─── M · Los gastos sin comprobante van por su nombre, para el PDF (C18) ────
create function pg_temp.sin_comprobante(p_n int) returns void language sql as $$
  insert into public.transactions (uid, church_id, tipo, categoria, beneficiario, fecha, monto, metodo_pago, estado)
  select 'probe-ci-sc' || i, id, 'gasto', 'varios', case when i = 1 then 'Ferretería El Clavo' end, '2026-11-12T16:00:00Z', 8420, 'Efectivo', 'aprobado'
  from _ch, generate_series(1, p_n) i $$;
create function pg_temp.los_sin() returns jsonb language sql as $$
  select a from jsonb_array_elements(pg_temp.calc('2026-11', 2) -> 'avisos') a where a ->> 'aviso' = 'sin_comprobante' $$;
select pg_temp.deshaz('M01 con nombre, día y monto', 'select pg_temp.sin_comprobante(1)',
  $$select x ->> 'nombre' || ' ' || (x ->> 'dia') || ' ' || (x ->> 'monto') from jsonb_array_elements(pg_temp.los_sin() -> 'renglones') x
    where x ->> 'nombre' like 'Ferre%'$$, 'Ferretería El Clavo 2026-11-12 8420');
select pg_temp.deshaz('M02 sin beneficiario, su categoría', 'select pg_temp.sin_comprobante(2)',
  $$select count(*)::text from jsonb_array_elements(pg_temp.los_sin() -> 'renglones') x where x ->> 'nombre' = 'varios' and x ->> 'monto' = '8420'$$, '1');
select pg_temp.deshaz('M03 con más de quince, solo la cuenta', 'select pg_temp.sin_comprobante(16)',
  $$select ((pg_temp.los_sin() ->> 'cuantos')::int >= 16) || ' ' || (pg_temp.los_sin() ? 'renglones')$$, 'true false');

-- ─── L · Quien iba a firmar pierde el acceso (C9) ───────────────────────────
create function pg_temp.espera_firma() returns void language sql as $$
  update public.cierres set estado = 'por_firmar', firmado_por = null, firmado_por_id = null, firmado_en = null where uid = pg_temp.k('2026-10') $$;
create function pg_temp.asi() returns text language sql as $$
  select c.estado || ' ' || c.una_firma || ' ' || (select count(*) from public.registro r where r.church_id = c.church_id and r.tipo = 'mesUnaFirma')
  from public.cierres c where c.uid = pg_temp.k('2026-10') $$;
select pg_temp.deshaz('L01 pasa a secretaria y no queda nadie: se cierra solo',
  $$select pg_temp.espera_firma(); update public.perfiles set rol = 'secretaria' where id = (select uid from _quien where rol = 'administrador')$$,
  'select pg_temp.asi()', 'cerrado true 1');
select pg_temp.deshaz('L02 borra su cuenta',
  $$select pg_temp.espera_firma(); delete from public.perfiles where id = (select uid from _quien where rol = 'administrador')$$,
  'select pg_temp.asi()', 'cerrado true 1');
select pg_temp.deshaz('L03 se va, pero queda otra persona: le toca a ella',
  $$select pg_temp.espera_firma(); update public.perfiles set rol = 'administrador' where id = (select uid from _quien where rol = 'secretaria');
    update public.perfiles set church_id = null where id = (select uid from _quien where rol = 'administrador')$$,
  'select pg_temp.asi()', 'por_firmar false 0');
select pg_temp.deshaz('L04 se va la secretaria: no cambia nada',
  $$select pg_temp.espera_firma(); delete from public.perfiles where id = (select uid from _quien where rol = 'secretaria')$$,
  'select pg_temp.asi()', 'por_firmar false 0');
select pg_temp.deshaz('L05 cambia de administrador a tesorero: sigue pudiendo firmar',
  $$select pg_temp.espera_firma(); update public.perfiles set rol = 'tesorero' where id = (select uid from _quien where rol = 'administrador')$$,
  'select pg_temp.asi()', 'por_firmar false 0');
select pg_temp.deshaz('L06 borrar la iglesia entera sigue funcionando',
  $$select pg_temp.espera_firma(); delete from public.perfiles where church_id = (select id from _ch);
    delete from public.iglesias where id = (select id from _ch)$$,
  $$select count(*)::text from public.cierres where uid = pg_temp.k('2026-10')$$, '0');
-- Los tipos del Registro (C19).
select pg_temp.deshaz('L07 cerrar otra vez después de reabrir es otro suceso',
  $$update public.transactions set deleted = true where uid like 'probe-ci-fee%';
    update public.banco_movimientos set deleted = true, emparejado_tipo = null, emparejado_uid = null where monto = -4500 or plaid_transaction_id = 'pl-tarde';
    select pg_temp.como('tesorero', format('select public.cerrar_mes(%L, %L)', pg_temp.k('2026-11', 2), pg_temp.calc('2026-11', 2) ->> 'huella'))$$,
  $$select r.tipo || ' ' || (r.datos::jsonb ->> 'total') from public.registro r where r.church_id = (select id from _ch)
     and r.datos::jsonb ->> 'periodo' = '2026-11' and r.datos::jsonb ->> 'version' = '2'$$, 'mesVueltoACerrar 1417425');
-- El Registro dice el saldo en libros, como la ficha, y no la suma de las cuentas:
-- con $5.00 de más en la apertura, los libros van $5.00 por encima de las cuentas.
select pg_temp.deshaz('L08 con algo sin explicar, el Registro dice el saldo en libros',
  $$update public.transactions set deleted = true where uid like 'probe-ci-fee%';
    update public.banco_movimientos set deleted = true, emparejado_tipo = null, emparejado_uid = null where monto = -4500 or plaid_transaction_id = 'pl-tarde';
    update public.iglesias set saldo_inicial = saldo_inicial + 500 where id = (select id from _ch);
    update public.cierres set sin_explicar_motivo = 'De antes de usar Tamio.' where uid = pg_temp.k('2026-11', 2);
    select pg_temp.como('tesorero', format('select public.cerrar_mes(%L, %L)', pg_temp.k('2026-11', 2), pg_temp.calc('2026-11', 2) ->> 'huella'))$$,
  $$select (r.datos::jsonb ->> 'total') || ' ' || (c.resumen ->> 'total') || ' ' || (c.resumen -> 'libros' ->> 'fin')
      from public.registro r join public.cierres c on c.uid = pg_temp.k('2026-11', 2) where r.church_id = (select id from _ch)
     and r.datos::jsonb ->> 'periodo' = '2026-11' and r.datos::jsonb ->> 'version' = '2'$$, '1417925 1417425 1417925');

-- ─── N · Empezar por otro mes (C20c y d) ────────────────────────────────────
-- Todavía no hay nada cerrado: octubre se está preparando, con su efectivo, una
-- cuenta escrita y una línea «Del papel» con su gasto.
create function pg_temp.primera_vez() returns void language sql as $$
  delete from public.cierre_cuentas where church_id = (select id from _ch);
  delete from public.cierres where church_id = (select id from _ch);
  insert into public.cierres (uid, church_id, periodo, version, efectivo_contado, efectivo_contado_en)
  select pg_temp.k('2026-10'), id, '2026-10', 1, 18000, now() from _ch;
  insert into public.cierre_cuentas (uid, church_id, cierre_uid, cuenta_uid, saldo_inicial, saldo_final)
  select pg_temp.k('2026-10') || ':probe-ci-chk', id, pg_temp.k('2026-10'), 'probe-ci-chk', 1000, 2000 from _ch;
  update public.banco_movimientos set deleted = true, emparejado_tipo = null, emparejado_uid = null
   where church_id = (select id from _ch) and origen = 'papel';
  insert into public.transactions (uid, church_id, tipo, categoria, fecha, monto, metodo_pago, estado, comprobante_path)
  select 'probe-ci-n-luz', id, 'gasto', 'varios', '2026-10-20T16:00:00Z', 105630, 'Transfer', 'aprobado', 'x' from _ch;
  insert into public.banco_movimientos (uid, church_id, cuenta_uid, fecha, monto, nombre, origen, emparejado_tipo, emparejado_uid, emparejado_por)
  select 'probe-ci-otro', id, 'probe-ci-chk', '2026-10-20', -105630, 'x', 'papel', 'movimiento', 'probe-ci-n-luz', 'T' from _ch $$;
create function pg_temp.por_otro(p_rol text, p_uid text) returns text language sql as $$
  select pg_temp.como(p_rol, format('select coalesce(public.empezar_por_otro_mes(%L)::text, '''') || ''ok''', p_uid)) $$;
create function pg_temp.nuevo(p_mes text, p_v int) returns text language sql as $$
  select pg_temp.como('tesorero', format('insert into public.cierres (uid, church_id, periodo, version) values (%L, %L, %L, %s)',
    pg_temp.k(p_mes, p_v), (select id from _ch), p_mes, p_v)) $$;
create function pg_temp.queda() returns text language sql as $$
  select (select count(*) from public.cierres where church_id = (select id from _ch)) || ' '
      || (select count(*) from public.cierre_cuentas where church_id = (select id from _ch)) || ' '
      || (select deleted::text || coalesce(emparejado_uid, '') from public.banco_movimientos where uid = 'probe-ci-otro') || ' '
      || (select deleted::text from public.transactions where uid = 'probe-ci-n-luz') $$;
select pg_temp.deshaz('N01 el tesorero no', 'select pg_temp.primera_vez()',
  $$select pg_temp.por_otro('tesorero', pg_temp.k('2026-10')) || ' ' || pg_temp.queda()$$, '42501 1 1 falseprobe-ci-n-luz false');
select pg_temp.deshaz('N02 el administrador sí: se va lo escrito y el gasto se queda', 'select pg_temp.primera_vez()',
  $$select pg_temp.por_otro('administrador', pg_temp.k('2026-10')) || ' ' || pg_temp.queda()$$, 'ok 0 0 true false');
select pg_temp.deshaz('N03 se puede empezar por septiembre, o por octubre otra vez y en blanco',
  $$select pg_temp.primera_vez(); select pg_temp.por_otro('administrador', pg_temp.k('2026-10'));
    select set_config('probe.nuevos', pg_temp.nuevo('2026-09', 1) || ' ' || pg_temp.nuevo('2026-10', 1), true)$$,
  $$select current_setting('probe.nuevos') || ' '
        || (select (efectivo_contado is null)::text from public.cierres where uid = pg_temp.k('2026-10'))$$, 'ok ok true');
select pg_temp.deshaz('N04 con un mes cerrado, no',
  $$select pg_temp.primera_vez(); insert into public.cierres (uid, church_id, periodo, version, estado) select pg_temp.k('2026-09'), id, '2026-09', 1, 'cerrado' from _ch$$,
  $$select pg_temp.por_otro('administrador', pg_temp.k('2026-10'))$$, '55000');
select pg_temp.deshaz('N05 a la espera de la segunda firma, tampoco',
  $$select pg_temp.primera_vez(); update public.cierres set estado = 'por_firmar' where uid = pg_temp.k('2026-10')$$,
  $$select pg_temp.por_otro('administrador', pg_temp.k('2026-10'))$$, '42501');
-- Octubre se cerró, se reabrió y se deja por otro: la versión 1 se guarda, y si
-- luego se vuelve a octubre toca la 2.
select pg_temp.deshaz('N06 si se había reabierto, la versión guardada no se toca y se vuelve por la 2',
  $$select pg_temp.primera_vez(); update public.cierres set estado = 'reabierto' where uid = pg_temp.k('2026-10');
    insert into public.cierres (uid, church_id, periodo, version) select pg_temp.k('2026-10', 2), id, '2026-10', 2 from _ch;
    select pg_temp.por_otro('administrador', pg_temp.k('2026-10', 2))$$,
  $$select (select string_agg(version || estado, ',') from public.cierres where church_id = (select id from _ch))
        || ' ' || pg_temp.nuevo('2026-10', 3) || ' ' || pg_temp.nuevo('2026-10', 2)$$, '1reabierto 42501 ok');
select pg_temp.deshaz('N07 y una versión 2 sin una 1 reabierta sigue sin pasar', 'select pg_temp.primera_vez()',
  $$select pg_temp.nuevo('2026-10', 2) || ' ' || pg_temp.nuevo('2026-09', 2)$$, '42501 42501');

select orden, caso, resultado, esperado,
       case when resultado = esperado then 'ok' else '### REVISAR' end as veredicto
from _res order by orden;

rollback;
