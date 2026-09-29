-- El banco se empareja solo, y cada cuenta dice cuánto tendría según Tamio.
--
-- Fase 4 de `docs/PLAID.md`. Va después de `20260928b` y `20260929`.
--
-- ── Qué trae ───────────────────────────────────────────────────────────────
--
--   1. `banco_metodo_clave`: el método de pago normalizado, igual que
--      `Catalogos.clave(deMetodo:)` de la app. En la base conviven «Cash»,
--      «Efectivo», «Cheque 8823», «Transfer»… y vacío. **No se reescribe
--      ningún dato**: se lee a través de esta función.
--   2. Un TERCER tipo de pareja, `linea`: una línea del banco con OTRA línea
--      del banco. Es el pago de la tarjeta (sale de cheques, entra en la
--      Visa): las dos se anulan y no son de los libros.
--   3. `banco_emparejar(iglesia)`: el emparejamiento automático. Lo llama la
--      función `banco` después de cada sincronización. Solo el servidor.
--   4. `banco_conciliacion()`: el «Según Tamio» de cada cuenta, para
--      Reportes. La lee la app con la sesión de quien mira.
--
-- ── El emparejamiento: solo lo seguro ──────────────────────────────────────
--
-- Una pareja mal hecha no falla: se queda ahí diciendo que el dinero llegó.
-- Por eso el automático solo empareja cuando no hay duda EN LOS DOS SENTIDOS:
-- la línea tiene un solo candidato, y ese candidato no tiene otra línea igual
-- de buena. Lo demás va a la bandeja, para el tesorero.
--
--   | paso | la línea del banco            | con                          | cuándo |
--   |------|-------------------------------|------------------------------|--------|
--   | 1    | entra, en cheques o ahorro    | un depósito                  | monto exacto; el banco lo asienta entre el día del depósito y 5 días después; la cuenta es la asignada |
--   | 2    | entra o sale                  | un ingreso o un gasto que no es efectivo | monto exacto y mismo sentido; ±7 días (cheque ±30); la tarjeta con la tarjeta, lo demás con cheques o ahorro; si hay varios, desempata el nombre |
--   | 3    | sale de cheques o ahorro      | la línea que entra en la tarjeta | monto exacto y ±3 días |
--
-- **La cuenta del depósito.** `depositos_bancarios.cuenta_banco` es texto
-- libre («Chase ··4821»). Empareja con la cuenta de Plaid cuyo
-- `cuenta_banco_tamio` sea ese texto (sin mayúsculas ni acentos). Si nadie
-- asignó cuentas y la iglesia tiene UNA sola cuenta de cheques o ahorro,
-- vale esa: es el caso de casi todas, y no se le pide al tesorero un paso que
-- no cambia nada.
--
-- **El efectivo no se empareja uno por uno** (ni ingresos ni gastos): llega
-- al banco dentro del depósito de su corte, o no llega nunca (caja chica).
--
-- **El paso 3 solo con la tarjeta.** Un traspaso entre cheques y ahorro
-- también son dos líneas que se anulan, pero emparejarlo solo es peligroso:
-- un depósito y un gasto sin apuntar del mismo monto, en dos cuentas, se
-- esconderían como «no es de los libros». Ese va a la bandeja.
--
-- **El orden importa.** Primero lo que está en los libros (pasos 1 y 2),
-- después las líneas entre sí. Si el tesorero apuntó el pago de la tarjeta
-- como un gasto, gana el gasto.
--
-- ── El «Según Tamio» de cada cuenta ────────────────────────────────────────
--
-- **Decidido por Iván el 28-sep: la conciliación clásica.** Se parte del
-- saldo del banco y se explica la diferencia con la bandeja:
--
--     según Tamio = saldo del banco
--                 + lo apuntado que aún no llega   (depósitos, ingresos y gastos sin pareja)
--                 − lo del banco sin apuntar        (líneas sin pareja, ni ignoradas ni pendientes)
--                 + lo que difiere en las parejas   (un depósito de $500 que llegó como $499.65)
--
-- No hace falta el saldo inicial de cada cuenta, ni saber de qué cuenta salió
-- cada gasto (`transactions` no lo dice):
--
--   * **Un depósito** cuenta en la cuenta asignada, con la misma regla que al
--     emparejar.
--   * **Un gasto o ingreso** que no es efectivo cuenta en la cuenta PRINCIPAL:
--     la tarjeta si se pagó con tarjeta; si no, la de cheques. Principal es la
--     de cheques antes que la de ahorro y, entre varias, la que más parejas
--     tiene.
--   * **Solo desde que el banco tiene historia**: lo apuntado antes de la
--     primera línea de esa cuenta ya está dentro del saldo del banco.
--
-- En la tarjeta, el saldo va en negativo: es lo que la iglesia DEBE.

-- ===========================================================================
-- 1 · El método de pago, normalizado
-- ===========================================================================
--
-- Las mismas raíces y el mismo orden que `raicesMetodo` en
-- `Tamio/Support/Catalogos.swift`. Si una cambia, cambia la otra.

create or replace function public.banco_normal(p text)
returns text
language sql
immutable
set search_path = ''
as $fn$
  select lower(translate(btrim(coalesce(p, '')),
                         'ÁÉÍÓÚÜÑáéíóúüñ', 'AEIOUUNaeiouun'))
$fn$;

comment on function public.banco_normal(text) is
  'Texto sin mayúsculas, sin acentos y sin espacios a los lados, como Catalogos.normalizar de la app.';

create or replace function public.banco_metodo_clave(p text)
returns text
language sql
immutable
set search_path = ''
as $fn$
  select case
    when n = ''                                         then null
    when n ~ '(efectivo|cash)'                          then 'efectivo'
    when n ~ '(cheque|check)'                           then 'cheque'
    when n ~ '(transferencia|transfer|spei|wire|ach)'   then 'transferencia'
    when n ~ '(tarjeta|card)'                           then 'tarjeta'
    when n ~ '(domicilia|direct debit|debit)'           then 'domiciliado'
  end
  from (select public.banco_normal(p) as n) x
$fn$;

comment on function public.banco_metodo_clave(text) is
  'efectivo, cheque, transferencia, tarjeta, domiciliado o null (no se sabe). Igual que Catalogos.clave(deMetodo:).';

-- ¿El nombre apuntado en Tamio aparece en lo que dice el banco? Con que UNA
-- palabra de 4 letras o más coincida basta: «Comcast» en «COMCAST CABLE
-- 800-555». Solo sirve para desempatar, nunca para emparejar por sí solo.
create or replace function public.banco_se_parece(p_tamio text, p_banco text)
returns boolean
language sql
immutable
set search_path = ''
as $fn$
  select coalesce(bool_or(position(w in b) > 0), false)
  from (select regexp_replace(public.banco_normal(p_banco), '[^a-z0-9]+', ' ', 'g') as b) x,
       regexp_split_to_table(regexp_replace(public.banco_normal(p_tamio), '[^a-z0-9]+', ' ', 'g'), ' ') as w
  where length(w) >= 4
$fn$;

grant execute on function public.banco_normal(text), public.banco_metodo_clave(text),
                          public.banco_se_parece(text, text)
  to authenticated, service_role;

-- ===========================================================================
-- 2 · La pareja entre dos líneas del banco
-- ===========================================================================

alter table public.banco_movimientos drop constraint banco_movimientos_emparejado_tipo_check;
alter table public.banco_movimientos add constraint banco_movimientos_emparejado_tipo_check
  check (emparejado_tipo in ('deposito', 'movimiento', 'linea'));

comment on column public.banco_movimientos.emparejado_tipo is
  'deposito (depositos_bancarios), movimiento (transactions) o linea (otra línea del banco: el pago de la tarjeta, un traspaso). Las dos líneas de un par se apuntan una a la otra.';

-- La misma función de `20260928b`, con el caso `linea`. Lo demás, igual.
--
-- Para `linea`: la otra línea existe, está viva y asentada, es de la misma
-- iglesia, no es ella misma y va en el sentido CONTRARIO (una sale, la otra
-- entra). Como en las otras parejas, el monto no se exige igual a mano.
-- No se exige que la otra apunte de vuelta: eso lo hacen juntos el automático
-- y la app, y un disparador por fila no puede ver las dos a la vez.

create or replace function public.banco_pareja_valida()
returns trigger
language plpgsql
security definer   -- tiene que ver el apunte aunque RLS se lo esconda a quien escribe
set search_path = ''
as $fn$
declare
  v_ok boolean;
begin
  if new.emparejado_uid is null
     or (tg_op = 'UPDATE'
         and new.emparejado_tipo is not distinct from old.emparejado_tipo
         and new.emparejado_uid  is not distinct from old.emparejado_uid) then
    return new;
  end if;

  if new.pendiente or new.deleted then
    raise exception 'Una línea del banco pendiente o quitada no se empareja · A pending or removed bank line can''t be matched'
      using errcode = '23514';
  end if;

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
-- 3 · El emparejamiento automático
-- ===========================================================================

-- Las líneas que se pueden emparejar: vivas, asentadas, sin pareja y sin
-- «no es de los libros». Con el tipo de su cuenta y su asignación.
create or replace function public.banco_lineas_libres(p_church uuid)
returns table (uid text, cuenta_uid text, fecha date, monto bigint, texto text,
               tipo text, cuenta_tamio text)
language sql
stable
set search_path = ''
as $fn$
  select m.uid, m.cuenta_uid, m.fecha, m.monto, m.nombre || ' ' || m.comercio,
         c.tipo, public.banco_normal(c.cuenta_banco_tamio)
  from public.banco_movimientos m
  join public.banco_cuentas c on c.uid = m.cuenta_uid and c.church_id = m.church_id and not c.deleted
  where m.church_id = p_church
    and not m.deleted and not m.pendiente and not m.ignorado
    and m.emparejado_uid is null
$fn$;

-- La fecha de Tamio como día. Los movimientos la guardan con hora en UTC
-- («2026-09-06T14:55:00Z») y los depósitos sin ella; un texto que no empieza
-- por una fecha no se empareja (null).
create or replace function public.banco_dia(p text)
returns date
language sql
immutable
set search_path = ''
as $fn$
  select case when p ~ '^\d{4}-\d{2}-\d{2}' then left(p, 10)::date end
$fn$;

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
  -- ¿Una sola cuenta de cheques o ahorro? Entonces un depósito sin cuenta
  -- asignada va a ella (ver la cabecera).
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
  movs as (
    select t.uid, t.tipo, round(t.monto)::bigint as monto, public.banco_dia(t.fecha) as fecha,
           public.banco_metodo_clave(t.metodo_pago) as clave,
           coalesce(nullif(btrim(t.beneficiario), ''), t.aportante_nombre, '') as quien
    from public.transactions t
    where t.church_id = p_church and not t.deleted
      and coalesce(t.estado, '') <> 'rechazado'
      and t.tipo in ('ingreso', 'gasto')
      and public.banco_metodo_clave(t.metodo_pago) is distinct from 'efectivo'
      and not exists (select 1 from public.banco_movimientos m
                      where m.church_id = p_church and not m.deleted
                        and m.emparejado_tipo = 'movimiento' and m.emparejado_uid = t.uid)
  ),
  cand as (
    select l.uid as linea, t.uid as mov, public.banco_se_parece(t.quien, l.texto) as parecido
    from libres l
    join movs t
      on t.monto = abs(l.monto)
     and ((t.tipo = 'ingreso' and l.monto > 0) or (t.tipo = 'gasto' and l.monto < 0))
     and abs(l.fecha - t.fecha) <= case when t.clave = 'cheque' then 30 else 7 end
     -- La tarjeta con la tarjeta; lo demás, con cheques o ahorro. Sin método
     -- («no se sabe»), con cualquiera.
     and (t.clave is null or (t.clave = 'tarjeta') = (l.tipo = 'credit'))
  ),
  -- Cada lado elige: su único candidato, o el único que se parece en nombre.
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
  -- Y solo vale si se eligen el uno al otro.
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

revoke all on function public.banco_emparejar(uuid) from public, anon, authenticated;
revoke all on function public.banco_lineas_libres(uuid) from public, anon, authenticated;
grant execute on function public.banco_emparejar(uuid), public.banco_lineas_libres(uuid) to service_role;
grant execute on function public.banco_dia(text) to authenticated, service_role;

comment on function public.banco_emparejar(uuid) is
  'Empareja solo lo seguro: depósitos, movimientos no efectivo y el pago de la tarjeta. Lo llama la función banco después de sincronizar. Devuelve cuántas parejas hizo de cada tipo.';

-- ===========================================================================
-- 4 · El «Según Tamio» de cada cuenta
-- ===========================================================================
--
-- `security invoker`: lee con los permisos de quien pregunta, así que solo ve
-- su iglesia y no puede pedir la de otra. Los tres roles leen Tesorería.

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
  diferencia_parejas   bigint,   -- Tamio − banco en lo emparejado
  segun_tamio          bigint,
  desde                date      -- primera línea del banco en esa cuenta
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
           (select min(m.fecha) from public.banco_movimientos m
             where m.cuenta_uid = c.uid and not m.deleted) as desde,
           (select count(*) from public.banco_movimientos m
             where m.cuenta_uid = c.uid and not m.deleted and m.emparejado_tipo = 'movimiento') as parejas
    from public.banco_cuentas c
    join public.banco_conexiones k on k.uid = c.conexion_uid and k.estado <> 'desconectada'
    where c.church_id = (select id from ch) and not c.deleted and c.tipo in ('depository', 'credit')
  ),
  -- La principal de cada tipo: cheques antes que ahorro, y la que más parejas tiene.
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
  movs_sin as (
    select p.uid as cuenta,
           (sum(round(t.monto)) filter (where t.tipo = 'ingreso'))::bigint as ingresos,
           (-sum(round(t.monto)) filter (where t.tipo = 'gasto'))::bigint as gastos
    from public.transactions t
    join principal p on p.tipo = case when public.banco_metodo_clave(t.metodo_pago) = 'tarjeta'
                                      then 'credit' else 'depository' end
    join cuentas c on c.uid = p.uid
    where t.church_id = (select id from ch) and not t.deleted
      and coalesce(t.estado, '') <> 'rechazado'
      and t.tipo in ('ingreso', 'gasto')
      and public.banco_metodo_clave(t.metodo_pago) is distinct from 'efectivo'
      and public.banco_dia(t.fecha) >= c.desde
      and not exists (select 1 from emparejados e where e.t = 'movimiento' and e.u = t.uid)
    group by p.uid
  ),
  lineas as (
    select m.cuenta_uid as cuenta,
           (sum(m.monto) filter (where m.emparejado_uid is null and not m.ignorado and not m.pendiente))::bigint
             as sin_apuntar,
           (sum(coalesce(round(d.monto), case when t.tipo = 'gasto' then -round(t.monto) else round(t.monto) end)
                - m.monto)
             filter (where m.emparejado_tipo in ('deposito', 'movimiento')))::bigint as diferencia
    from public.banco_movimientos m
    left join public.depositos_bancarios d
      on m.emparejado_tipo = 'deposito' and d.uid = m.emparejado_uid
    left join public.transactions t
      on m.emparejado_tipo = 'movimiento' and t.uid = m.emparejado_uid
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

revoke all on function public.banco_conciliacion() from public, anon;
grant execute on function public.banco_conciliacion() to authenticated, service_role;

comment on function public.banco_conciliacion() is
  'El «Según Tamio» de cada cuenta del banco de mi iglesia: saldo del banco + lo apuntado que no llega − lo del banco sin apuntar + la diferencia de las parejas. En céntimos.';
