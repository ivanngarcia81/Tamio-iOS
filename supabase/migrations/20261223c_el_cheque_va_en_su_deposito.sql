-- **El cheque va en su depósito, y el corte sabe cuál es** · 23-dic-2026.
--
-- Dos fallos que ya estaban publicados, encontrados al preparar el cierre de
-- mes. No depende de `20261223b_el_cierre_de_mes.sql`: se puede aplicar sola,
-- antes o después.
--
-- ── 1 · El cheque contado dos veces ────────────────────────────────────────
--
-- `banco_conciliacion()` y `banco_emparejar()` solo apartaban el EFECTIVO,
-- «porque llega dentro del depósito de su corte». Un cheque llega igual, y sin
-- apartarlo contaba dos veces: $500 en efectivo y $500 en cheque depositados
-- juntos daban un «Según Tamio» de $1,500 con $1,000 en el banco.
--
-- La regla ya no mira el método sino el corte: **un ingreso que está en un
-- corte vivo llega con su depósito**, sea cheque, efectivo o lo que sea. El
-- cheque que no va en ningún corte (el que se deposita con el teléfono) sigue
-- buscando su propia línea, como hasta ahora.
--
-- También en el emparejamiento automático: si no, el cheque de un corte de un
-- solo cheque se quedaba con la línea de su depósito, y el depósito salía como
-- «Sin llegar» para siempre.
--
-- La misma regla está en `BancoRepository.enCorte` de la app. Si una cambia,
-- la otra también.
--
-- ── 2 · El corte que perdía su depósito ────────────────────────────────────
--
-- La app de iPhone, iPad y Mac subía el corte sin `deposito_uid`, y al bajarlo
-- otra vez ponía el nulo del servidor encima del enlace bueno. El arreglo es de
-- la app; aquí se reponen los que ya se perdieron, **solo si no hay duda**: el
-- mismo día (registrar el depósito le pone su fecha al corte), el mismo monto
-- que suma el corte, y un único depósito para un único corte. Los demás se
-- quedan como están.
--
-- Para ver cuáles repondría antes de aplicarla: el `with` del final, cambiando
-- el `update` por `select * from seguros`. Así no escribe nada.
--
-- Se comprueba con `supabase/pruebas/cheque_en_su_deposito.sql`.

-- ===========================================================================
-- 1 · El emparejamiento y el «Según Tamio»
-- ===========================================================================
--
-- Iguales que en `20260930b` salvo la condición del corte.

create or replace function public.banco_emparejar(p_church uuid)
returns jsonb
language plpgsql
security definer   -- escribe la pareja como el servidor, no como quien sincroniza
set search_path = ''
as $fn$
declare
  v_una_cuenta boolean;
  n_dep  int;
  n_mov  int;
  n_lin  int;
begin
  select count(*) = 1 into v_una_cuenta
  from public.banco_cuentas
  where church_id = p_church and not deleted and tipo = 'depository';

  -- ── Paso 1 · depósitos ──
  with libres as (
    select * from public.banco_lineas_libres(p_church) where monto > 0 and tipo = 'depository'
  ),
  deps as (
    select d.uid, round(d.monto)::bigint as monto, public.banco_dia(d.fecha) as fecha,
           public.banco_normal(d.cuenta_banco) as cuenta
    from public.depositos_bancarios d
    where d.church_id = p_church and not d.deleted
      and not exists (select 1 from public.banco_movimientos m
                      where m.church_id = p_church and not m.deleted
                        and m.emparejado_tipo = 'deposito' and m.emparejado_uid = d.uid)
  ),
  cand as (
    select l.uid as linea, d.uid as dep
    from libres l
    join deps d on d.monto = l.monto and l.fecha between d.fecha and d.fecha + 5
    where (l.cuenta_tamio <> '' and l.cuenta_tamio = d.cuenta)
       or (l.cuenta_tamio = '' and v_una_cuenta)
  ),
  seguras as (
    select c.* from cand c
    where (select count(*) from cand x where x.linea = c.linea) = 1
      and (select count(*) from cand x where x.dep = c.dep) = 1
  )
  update public.banco_movimientos m
     set emparejado_tipo = 'deposito', emparejado_uid = s.dep, emparejado_por = 'auto'
  from seguras s
  where m.uid = s.linea;
  get diagnostics n_dep = row_count;

  -- ── Paso 2 · ingresos y gastos que no son efectivo ──
  with libres as (
    select * from public.banco_lineas_libres(p_church) where tipo in ('depository', 'credit')
  ),
  tarjetas as (
    select distinct public.banco_normal(c.cuenta_banco_tamio) as metodo
    from public.banco_cuentas c
    where c.church_id = p_church and not c.deleted and c.tipo = 'credit'
      and public.banco_normal(c.cuenta_banco_tamio) <> ''
  ),
  movs as (
    select t.uid, t.tipo, round(t.monto)::bigint as monto, public.banco_dia(t.fecha) as fecha,
           public.banco_metodo_clave(t.metodo_pago) as clave,
           (select k.metodo from tarjetas k where k.metodo = public.banco_normal(t.metodo_pago)) as tarjeta,
           coalesce(nullif(btrim(t.beneficiario), ''), t.aportante_nombre, '') as quien
    from public.transactions t
    where t.church_id = p_church and not t.deleted
      and coalesce(t.estado, '') <> 'rechazado'
      and t.tipo in ('ingreso', 'gasto')
      and public.banco_metodo_clave(t.metodo_pago) is distinct from 'efectivo'
      -- Lo que va en un corte llega al banco dentro de su depósito, no solo.
      and not exists (select 1 from public.corte_movimientos cm
                      join public.cortes k on k.uid = cm.corte_uid and not k.deleted
                      where cm.tx_uid = t.uid and cm.church_id = t.church_id and not cm.deleted)
      and not exists (select 1 from public.banco_movimientos m
                      where m.church_id = p_church and not m.deleted
                        and ((m.emparejado_tipo = 'movimiento' and m.emparejado_uid = t.uid)
                             or m.comision_uid = t.uid))
  ),
  cand as (
    select l.uid as linea, t.uid as mov, public.banco_se_parece(t.quien, l.texto) as parecido
    from libres l
    join movs t
      on t.monto = abs(l.monto)
     and ((t.tipo = 'ingreso' and l.monto > 0) or (t.tipo = 'gasto' and l.monto < 0))
     and abs(l.fecha - t.fecha) <= case when t.clave = 'cheque' then 30 else 7 end
     and case
           when t.tarjeta is not null then l.tipo = 'credit' and l.cuenta_tamio = t.tarjeta
           when t.clave is null or t.clave = 'tarjeta' then true
           else l.tipo = 'depository'
         end
  ),
  elige_linea as (
    select c.* from cand c
    where (select count(*) from cand x where x.linea = c.linea) = 1
       or (c.parecido and (select count(*) from cand x where x.linea = c.linea and x.parecido) = 1)
  ),
  elige_mov as (
    select c.* from cand c
    where (select count(*) from cand x where x.mov = c.mov) = 1
       or (c.parecido and (select count(*) from cand x where x.mov = c.mov and x.parecido) = 1)
  ),
  seguras as (
    select a.linea, a.mov from elige_linea a join elige_mov b on b.linea = a.linea and b.mov = a.mov
  )
  update public.banco_movimientos m
     set emparejado_tipo = 'movimiento', emparejado_uid = s.mov, emparejado_por = 'auto'
  from seguras s
  where m.uid = s.linea;
  get diagnostics n_mov = row_count;

  -- ── Paso 3 · el pago de la tarjeta ──
  with libres as (select * from public.banco_lineas_libres(p_church)),
  cand as (
    select a.uid as sale, b.uid as entra
    from libres a
    join libres b
      on a.monto < 0 and b.monto = -a.monto
     and a.cuenta_uid <> b.cuenta_uid
     and abs(a.fecha - b.fecha) <= 3
     and a.tipo = 'depository' and b.tipo = 'credit'
  ),
  seguras as (
    select c.* from cand c
    where (select count(*) from cand x where x.sale = c.sale) = 1
      and (select count(*) from cand x where x.entra = c.entra) = 1
  )
  update public.banco_movimientos m
     set emparejado_tipo = 'linea',
         emparejado_uid  = case when m.uid = s.sale then s.entra else s.sale end,
         emparejado_por  = 'auto'
  from seguras s
  where m.uid in (s.sale, s.entra);
  get diagnostics n_lin = row_count;

  return jsonb_build_object('depositos', n_dep, 'movimientos', n_mov, 'lineas', n_lin / 2);
end
$fn$;

create or replace function public.banco_conciliacion()
returns table (
  cuenta_uid           text,
  nombre               text,
  tipo                 text,
  saldo_banco          bigint,   -- en la tarjeta, negativo: lo que se debe
  depositos_sin_llegar bigint,
  ingresos_sin_llegar  bigint,
  gastos_sin_llegar    bigint,   -- negativo
  sin_apuntar          bigint,   -- con su signo: una comisión resta
  diferencia_parejas   bigint,   -- Tamio − banco − comisión, en lo emparejado
  segun_tamio          bigint,
  desde                date      -- historia_desde, o la primera línea
)
language sql
stable
security invoker
set search_path = ''
as $fn$
  with ch as (select public.mi_iglesia() as id),
  cuentas as (
    select c.uid, c.nombre, c.tipo, c.subtipo, c.saldo_actual,
           public.banco_normal(c.cuenta_banco_tamio) as cuenta_tamio,
           coalesce(k.historia_desde,
                    (select min(m.fecha) from public.banco_movimientos m
                      where m.cuenta_uid = c.uid and not m.deleted)) as desde,
           (select count(*) from public.banco_movimientos m
             where m.cuenta_uid = c.uid and not m.deleted and m.emparejado_tipo = 'movimiento') as parejas
    from public.banco_cuentas c
    join public.banco_conexiones k on k.uid = c.conexion_uid and k.estado <> 'desconectada'
    where c.church_id = (select id from ch) and not c.deleted and c.tipo in ('depository', 'credit')
  ),
  principal as (
    select distinct on (tipo) tipo, uid
    from cuentas
    order by tipo, (subtipo = 'checking') desc, parejas desc, nombre, uid
  ),
  una_cuenta as (select count(*) = 1 as si from cuentas where tipo = 'depository'),
  emparejados as (
    select m.emparejado_tipo as t, m.emparejado_uid as u
    from public.banco_movimientos m
    where m.church_id = (select id from ch) and not m.deleted and m.emparejado_uid is not null
    union all
    select 'comision', m.comision_uid
    from public.banco_movimientos m
    where m.church_id = (select id from ch) and not m.deleted and m.comision_uid is not null
  ),
  deps_sin as (
    select c.uid as cuenta, sum(round(d.monto))::bigint as total
    from public.depositos_bancarios d
    join cuentas c on c.tipo = 'depository'
                  and ((c.cuenta_tamio <> '' and c.cuenta_tamio = public.banco_normal(d.cuenta_banco))
                       or (c.cuenta_tamio = '' and (select si from una_cuenta)))
    where d.church_id = (select id from ch) and not d.deleted
      and public.banco_dia(d.fecha) >= c.desde
      and not exists (select 1 from emparejados e where e.t = 'deposito' and e.u = d.uid)
    group by c.uid
  ),
  -- A qué cuenta va cada movimiento: la tarjeta cuyo método asignado es el
  -- suyo; si no, la principal de cheques.
  movs as (
    select t.*,
           coalesce((select c.uid from cuentas c
                      where c.tipo = 'credit' and c.cuenta_tamio <> ''
                        and c.cuenta_tamio = public.banco_normal(t.metodo_pago)
                      order by c.uid limit 1),
                    (select p.uid from principal p where p.tipo = 'depository')) as cuenta
    from public.transactions t
    where t.church_id = (select id from ch) and not t.deleted
      and coalesce(t.estado, '') <> 'rechazado'
      and t.tipo in ('ingreso', 'gasto')
      and public.banco_metodo_clave(t.metodo_pago) is distinct from 'efectivo'
      -- Lo que va en un corte llega al banco dentro de su depósito, no solo.
      and not exists (select 1 from public.corte_movimientos cm
                      join public.cortes k on k.uid = cm.corte_uid and not k.deleted
                      where cm.tx_uid = t.uid and cm.church_id = t.church_id and not cm.deleted)
      and not exists (select 1 from emparejados e
                      where e.t in ('movimiento', 'comision') and e.u = t.uid)
  ),
  movs_sin as (
    select c.uid as cuenta,
           (sum(round(t.monto)) filter (where t.tipo = 'ingreso'))::bigint as ingresos,
           (-sum(round(t.monto)) filter (where t.tipo = 'gasto'))::bigint as gastos
    from movs t
    join cuentas c on c.uid = t.cuenta
    where public.banco_dia(t.fecha) >= c.desde
    group by c.uid
  ),
  lineas as (
    select m.cuenta_uid as cuenta,
           (sum(m.monto) filter (where m.emparejado_uid is null and not m.ignorado and not m.pendiente))::bigint
             as sin_apuntar,
           (sum(coalesce(round(d.monto), case when t.tipo = 'gasto' then -round(t.monto) else round(t.monto) end)
                - m.monto - coalesce(round(f.monto), 0))
             filter (where m.emparejado_tipo in ('deposito', 'movimiento')))::bigint as diferencia
    from public.banco_movimientos m
    left join public.depositos_bancarios d
      on m.emparejado_tipo = 'deposito' and d.uid = m.emparejado_uid
    left join public.transactions t
      on m.emparejado_tipo = 'movimiento' and t.uid = m.emparejado_uid
    left join public.transactions f
      on f.uid = m.comision_uid and not f.deleted
    where m.church_id = (select id from ch) and not m.deleted
    group by m.cuenta_uid
  )
  select c.uid, c.nombre, c.tipo,
         b.saldo,
         coalesce(ds.total, 0),
         coalesce(ms.ingresos, 0),
         coalesce(ms.gastos, 0),
         coalesce(l.sin_apuntar, 0),
         coalesce(l.diferencia, 0),
         b.saldo + coalesce(ds.total, 0) + coalesce(ms.ingresos, 0) + coalesce(ms.gastos, 0)
           - coalesce(l.sin_apuntar, 0) + coalesce(l.diferencia, 0),
         c.desde
  from cuentas c
  cross join lateral (select case when c.tipo = 'credit' then -coalesce(c.saldo_actual, 0)
                                  else coalesce(c.saldo_actual, 0) end as saldo) b
  left join deps_sin ds on ds.cuenta = c.uid
  left join movs_sin ms on ms.cuenta = c.uid
  left join lineas l on l.cuenta = c.uid
  order by c.tipo desc, c.nombre, c.uid
$fn$;

-- ===========================================================================
-- 2 · Reponer los enlaces perdidos
-- ===========================================================================

with sueltos as (
  select c.uid, c.church_id, public.banco_dia(c.fecha) as dia,
         (select sum(round(t.monto)) from public.corte_movimientos cm
           join public.transactions t on t.uid = cm.tx_uid and t.church_id = c.church_id and not t.deleted
          where cm.corte_uid = c.uid and cm.church_id = c.church_id and not cm.deleted) as total
  from public.cortes c
  where not c.deleted and c.estado = 'depositado' and coalesce(c.deposito_uid, '') = ''
),
libres as (
  select d.uid, d.church_id, public.banco_dia(d.fecha) as dia, round(d.monto) as monto
  from public.depositos_bancarios d
  where not d.deleted
    and not exists (select 1 from public.cortes c
                    where c.church_id = d.church_id and c.deposito_uid = d.uid and not c.deleted)
),
cand as (
  select s.uid as corte, l.uid as deposito
  from sueltos s join libres l on l.church_id = s.church_id and l.dia = s.dia and l.monto = s.total
),
seguros as (
  select c.* from cand c
  where (select count(*) from cand x where x.corte = c.corte) = 1
    and (select count(*) from cand x where x.deposito = c.deposito) = 1
)
update public.cortes c set deposito_uid = s.deposito
from seguros s where c.uid = s.corte;
