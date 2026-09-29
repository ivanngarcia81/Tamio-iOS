-- Lo que pide el handoff de la Mac (29-sep) al servidor, y dos decisiones de
-- Iván del mismo día.
--
-- Va después de `20260930_el_banco_se_empareja_solo.sql`. Cuatro cosas:
--
-- ── 1 · Cuándo se emparejó (`emparejado_en`) ───────────────────────────────
--
-- M7 (Emparejados) enseña «Iván · 12 sep 18:40» y filtra lo hecho a mano: es
-- lo que pide el auditor. `emparejado_por` ya dice quién; faltaba cuándo.
-- `updated_at` no sirve: se mueve cada vez que Plaid cambia la línea.
-- **Lo pone el disparador, no la app**: al emparejar, al marcar «no es de los
-- libros» y al deshacer (vuelve a null). La app no tiene permiso sobre esta
-- columna, así que no puede inventar una fecha.
--
-- ── 2 · La comisión de una pareja (`comision_uid`) ─────────────────────────
--
-- M1: un depósito de $500 llega como $497. «Comisión del banco · crea gasto
-- $3.00» empareja con diferencia y crea un gasto de $3. Ese gasto no tiene
-- línea propia en el banco (va dentro de la del depósito), así que sin más se
-- quedaría en «Sin llegar» para siempre. `comision_uid` lo liga a la pareja:
--
--   * no sale en «Sin llegar» ni se empareja solo con otra línea;
--   * el «Según Tamio» lo descuenta de la diferencia de la pareja
--     (500 − 497 − 3 = 0), en vez de contarlo como gasto sin llegar.
--
-- Lo escribe la app junto con la pareja. El disparador comprueba que es un
-- gasto vivo, de la misma iglesia y no rechazado, y un índice que un gasto
-- sea comisión de una sola pareja.
--
-- ── 3 · La tarjeta, por el método asignado (decidido por Iván el 29-sep) ───
--
-- M10: una tarjeta de crédito se asigna a un MÉTODO DE PAGO («Tarjeta de la
-- iglesia»), no a una cuenta de depósitos; va en el mismo `cuenta_banco_tamio`.
-- M12 propone «Tarjeta de débito» para lo que sale de cheques. La regla:
--
--   | método del gasto                           | con qué líneas                 |
--   |--------------------------------------------|--------------------------------|
--   | el asignado a una tarjeta de crédito       | solo las de ESA tarjeta        |
--   | otra «tarjeta» (débito, «Card» a secas…)   | cualquier cuenta               |
--   | transferencia, cheque, domiciliado         | cheques o ahorro               |
--   | sin método                                 | cualquier cuenta               |
--
-- Antes «tarjeta» iba solo con la tarjeta de crédito, y una compra con
-- débito no se emparejaba nunca. Para el «Según Tamio», lo asignado a una
-- tarjeta cuenta en esa tarjeta y lo demás en la cuenta principal de cheques.
--
-- ── 4 · Desde cuándo trae el banco (`historia_desde`) ──────────────────────
--
-- Decidido por Iván el 29-sep: **desde el día 1 del mes en que se conecta**,
-- como dibuja M9 («Desde 1 sep»). La función `banco` lo guarda al conectar y
-- no guarda líneas anteriores. Y arregla el límite que salió en la prueba de
-- punta a punta: el «Sin llegar» se medía desde la primera línea del banco, y
-- un depósito del día anterior a esa línea no contaba. Ahora se mide desde
-- `historia_desde` (o, en las conexiones de antes, desde la primera línea).

-- ===========================================================================
-- Las columnas
-- ===========================================================================

alter table public.banco_conexiones add column historia_desde date;
comment on column public.banco_conexiones.historia_desde is
  'Desde qué día trae el banco (el 1 del mes en que se conectó). Lo anterior ya está en el saldo. Null en las conexiones anteriores al 30-sep: se usa la primera línea.';

alter table public.banco_movimientos add column emparejado_en timestamptz;
alter table public.banco_movimientos add column comision_uid text;

comment on column public.banco_movimientos.emparejado_en is
  'Cuándo se emparejó o se marcó «no es de los libros». Lo pone el disparador; null al deshacer.';
comment on column public.banco_movimientos.comision_uid is
  'El gasto (transactions) que explica la diferencia de esta pareja: la comisión que el banco quitó. No tiene línea propia.';

alter table public.banco_movimientos add constraint banco_movimientos_comision_con_pareja
  -- `coalesce`: sin él, con `emparejado_tipo` null el `in` da null y el `check`
  -- lo deja pasar (lo cazó la prueba, caso 68).
  check (comision_uid is null or coalesce(emparejado_tipo, '') in ('deposito', 'movimiento'));

create unique index banco_movimientos_una_comision
  on public.banco_movimientos (church_id, comision_uid)
  where comision_uid is not null and not deleted;

-- La app escribe la comisión junto con la pareja. `emparejado_en`, no.
grant update (comision_uid) on public.banco_movimientos to authenticated;

-- Las parejas que ya existen: su fecha es la mejor que hay.
update public.banco_movimientos set emparejado_en = updated_at
where emparejado_uid is not null or ignorado;

-- ===========================================================================
-- El disparador de la pareja, con el sello y la comisión
-- ===========================================================================

create or replace function public.banco_pareja_valida()
returns trigger
language plpgsql
security definer   -- tiene que ver el apunte aunque RLS se lo esconda a quien escribe
set search_path = ''
as $fn$
declare
  v_ok boolean;
  v_cambia_pareja boolean := tg_op = 'INSERT'
    or new.emparejado_tipo is distinct from old.emparejado_tipo
    or new.emparejado_uid  is distinct from old.emparejado_uid;
begin
  -- El sello: cuándo se decidió. Solo si cambió la pareja o «no es de los
  -- libros». Que la app no lo escriba a mano lo impide el permiso por columna
  -- (no tiene `update` sobre `emparejado_en`), no este disparador.
  if v_cambia_pareja or (tg_op = 'UPDATE' and new.ignorado is distinct from old.ignorado) then
    new.emparejado_en := case when new.emparejado_uid is not null or new.ignorado then now() end;
  end if;

  -- Deshacer la pareja suelta también su comisión. Una comisión en una línea
  -- que NO tenía pareja no se suelta: la rechaza el `check` (23514), para que
  -- la app se entere en vez de perderla en silencio.
  if tg_op = 'UPDATE' and new.emparejado_uid is null and old.emparejado_uid is not null then
    new.comision_uid := null;
  end if;

  -- La comisión: un gasto vivo, de esta iglesia, no rechazado.
  if new.comision_uid is not null
     and (tg_op = 'INSERT' or new.comision_uid is distinct from old.comision_uid) then
    select t.tipo = 'gasto' and coalesce(t.estado, '') <> 'rechazado' into v_ok
    from public.transactions t
    where t.uid = new.comision_uid and t.church_id = new.church_id and not t.deleted;
    if v_ok is null then
      raise exception 'La comisión % no existe en esta iglesia o tiene lápida · Fee record not found', new.comision_uid
        using errcode = '23503';
    end if;
    if not v_ok then
      raise exception 'La comisión tiene que ser un gasto que no fue devuelto · The fee must be an expense'
        using errcode = '23514';
    end if;
  end if;

  if new.emparejado_uid is null or not v_cambia_pareja then
    return new;
  end if;

  if new.pendiente or new.deleted then
    raise exception 'Una línea del banco pendiente o quitada no se empareja · A pending or removed bank line can''t be matched'
      using errcode = '23514';
  end if;

  v_ok := null;
  if new.emparejado_tipo = 'deposito' then
    select new.monto > 0 into v_ok
    from public.depositos_bancarios d
    where d.uid = new.emparejado_uid and d.church_id = new.church_id and not d.deleted;
  elsif new.emparejado_tipo = 'linea' then
    select l.uid <> new.uid and not l.pendiente and sign(l.monto) = -sign(new.monto)
      into v_ok
    from public.banco_movimientos l
    where l.uid = new.emparejado_uid and l.church_id = new.church_id and not l.deleted;
  else
    select coalesce(t.estado, '') <> 'rechazado'
           and ((t.tipo = 'ingreso' and new.monto > 0) or (t.tipo = 'gasto' and new.monto < 0))
      into v_ok
    from public.transactions t
    where t.uid = new.emparejado_uid and t.church_id = new.church_id and not t.deleted;
  end if;

  if v_ok is null then
    raise exception 'El apunte % no existe en esta iglesia o tiene lápida · Record not found', new.emparejado_uid
      using errcode = '23503';
  end if;
  if not v_ok then
    raise exception 'La pareja no tiene sentido: el dinero va en otra dirección, o el movimiento fue devuelto · Mismatched direction or returned record'
      using errcode = '23514';
  end if;

  return new;
end
$fn$;

-- ===========================================================================
-- El emparejamiento, con la regla nueva de la tarjeta
-- ===========================================================================
--
-- Igual que en `20260930` salvo el paso 2: `tarjetas` son los métodos
-- asignados a una tarjeta de crédito, y la comisión de una pareja no se
-- empareja con ninguna línea.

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

-- ===========================================================================
-- El «Según Tamio», con la tarjeta, la comisión y `historia_desde`
-- ===========================================================================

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
