-- **El cierre de mes: conciliar, firmar y bloquear** · 23-dic-2026.
-- Diseño pedido en `docs/ENCARGO-CIERRE-DE-MES.md` (C1–C23). Las cinco
-- decisiones de Iván del 23-dic: dos firmas (una si no hay nadie más), reabre
-- solo el administrador, se puede cerrar sin banco, no con una cuenta que no
-- cuadra, y nadie está obligado a cerrar.
--
-- ── Qué trae ───────────────────────────────────────────────────────────────
--
--   1. `cierres` y `cierre_cuentas`: lo que se escribe a mano al preparar el
--      mes (el saldo del estado de cuenta, el efectivo contado, los motivos) y
--      la foto que queda al cerrarlo.
--   2. `cierre_calculo()`: la cuenta entera, hecha por el servidor.
--   3. `cerrar_mes`, `firmar_cierre`, `devolver_cierre` y `reabrir_cierre`: lo
--      único que mueve el estado. La app no lo puede escribir.
--   4. El candado: un disparador en cada tabla que cambia las cifras.
--   5. Las líneas del banco escritas a mano, «Del papel» (C5, C22).
--   6. Qué cambió el banco en un mes ya cerrado (C15).
--
-- ── Las ocho decisiones del diseño (24-dic) ────────────────────────────────
--
-- El artifact «Tamio Church 2.0 · Rediseño», páginas 9 a 15, cerró lo que el
-- encargo dejaba abierto. Lo que cambió aquí por él:
--
--   * **Una diferencia anotada al emparejar no impide cerrar.** Sale en su
--     renglón, suma al saldo en libros y se arrastra de mes en mes hasta que se
--     corrige o se apunta como gasto.
--   * **La caja se cuenta el día del cierre**, no el último del mes.
--   * **Un cargo del papel** crea su gasto y una línea del banco a mano. Si el
--     banco la manda después, se juntan.
--   * **Si quien iba a firmar pierde el acceso** y no queda nadie más, el mes se
--     cierra solo con la firma que tiene.
--
-- ── Cada línea del banco se cuenta UNA vez ─────────────────────────────────
--
-- El banco corrige: manda en noviembre una línea fechada en octubre, o le
-- cambia la fecha a una de octubre. Por la fecha, la primera no entraría en
-- ningún estado de cuenta y la segunda entraría en dos. Por eso manda la FOTO:
-- lo que está en la de un mes cerrado ya se contó, con el monto que tenía; lo que
-- no está en ninguna entra en el mes que se prepara, aunque su fecha sea de
-- antes.
--
-- ── Una sola marca: «cerrado hasta» ────────────────────────────────────────
--
-- Los meses se cierran en orden y solo se reabre el último, así que basta con
-- una fecha: el último día del último mes cerrado. **Todo lo de ese día para
-- atrás está bloqueado, también lo anterior al primer cierre**: cambiar un
-- gasto de agosto movería el saldo con el que empezó octubre.
--
-- ── El día es el de la IGLESIA, no el de UTC ───────────────────────────────
--
-- `transactions.fecha` sube como instante en UTC: una ofrenda del 31 de octubre
-- a las 21:00 en Nueva York es «2026-11-01T01:00:00Z». Con los diez primeros
-- caracteres (`banco_dia`) caería en noviembre, fuera del mes que la iglesia
-- cierra. `cierre_dia` la lee en Eastern, la zona que Iván fijó para todas el
-- 15-oct (`Fechas.zonaIglesia`). Si una cambia, cambia la otra.
--
-- ── El candado compara lo que CUENTA, no la fila ───────────────────────────
--
-- Las apps suben la fila entera aunque solo cambie el comprobante. Por eso cada
-- disparador saca la «huella» de la fila —las columnas que mueven cifras o que
-- un auditor mira, o nada si la fila no cuenta en un mes cerrado— y solo se
-- planta si la huella cambió. Sigue pasando poner un comprobante, una nota, el
-- folio que asigna el servidor o ligar un aporte a su persona.
--
-- Solo frena a una persona con sesión, por el JWT, como
-- `frenar_escritura_en_solo_lectura`. Plaid (`service_role`) sí puede corregir
-- una línea de un mes cerrado: el banco manda en lo suyo, y la app lo avisa
-- comparando con la foto (C15).
--
-- ── Las apps publicadas ────────────────────────────────────────────────────
--
-- Mientras una iglesia no cierre un mes, nada cambia para nadie. Después, un
-- cambio que llegue tarde contesta 42501 con el mensaje en los dos idiomas; la
-- cola de la app lo aparta a los cinco intentos y lo enseña en «N cambios no
-- pudieron subir», sin frenar lo demás. La de Tauri sube los movimientos en un
-- solo lote y se le pararía la sincronización entera, pero la versión con
-- cuentas se abandonó el 29-sep.
--
-- ── Cómo se comprueba ──────────────────────────────────────────────────────
--
-- `supabase/pruebas/cierre_de_mes.sql`, que acaba en `rollback`. Y otra vez
-- `solo_lectura.sql` y `borrado_de_verdad.sql`: su cobertura busca las tablas
-- con `church_id` y tiene que seguir en 0.
--
-- **Va después de `20261223c`**, que ya está aplicada: las dos escriben
-- `banco_emparejar` y tiene que quedar la de aquí.

-- ===========================================================================
-- 1 · Las tablas
-- ===========================================================================

create table if not exists public.cierres (
  -- «<church_id>:2026-10:1». El uid ES el mes y la versión: dos aparatos sin
  -- conexión que empiezan el mismo mes escriben la misma fila.
  uid                 text primary key,
  church_id           uuid not null references public.iglesias(id) on delete cascade,
  periodo             text not null,
  version             integer not null default 1,

  -- Lo que se escribe a mano. En centavos.
  --
  -- **El efectivo se cuenta HOY, no el día 31.** `efectivo_contado` es lo que
  -- hay en la mano en `efectivo_contado_en`; lo que había al terminar el mes es
  -- eso menos `efectivo_desde`. Sin `efectivo_contado_en`, se contó el último
  -- día del mes.
  efectivo_contado    bigint,
  efectivo_contado_en timestamptz,
  efectivo_nota       text not null default '',
  -- El saldo de las cuentas que no están conectadas al banco (C7, C21).
  cuentas_fuera       bigint not null default 0,
  cuentas_fuera_nota  text not null default '',
  sin_explicar_motivo text not null default '',
  nota                text not null default '',

  -- De aquí para abajo, solo el servidor.
  estado              text not null default 'preparando',
  -- Lo que entró (o salió, en negativo) de la caja entre el fin de mes y el
  -- conteo. Lo pone el disparador AL CONTAR y ahí se queda: calculado después,
  -- una ofrenda apuntada esa misma tarde descuadraría un conteo que cuadraba.
  efectivo_desde      bigint not null default 0,
  -- La foto: lo que dio `cierre_calculo` al cerrar.
  resumen             jsonb,
  una_firma           boolean not null default false,
  cerrado_por         text,
  cerrado_por_id      uuid,
  cerrado_en          timestamptz,
  firmado_por         text,
  firmado_por_id      uuid,
  firmado_en          timestamptz,
  devuelto_por        text,
  devuelto_en         timestamptz,
  devuelto_nota       text,
  reabierto_por       text,
  reabierto_por_id    uuid,
  reabierto_en        timestamptz,
  reabierto_motivo    text,
  -- «Dejar anotado» (C15): lo que el banco cambió después de cerrar y alguien
  -- ya vio. `[{en, por, cambios: [{linea, antes, ahora, …}]}]`.
  cambios_anotados    jsonb not null default '[]'::jsonb,

  created_at          timestamptz not null default now(),
  updated_at          timestamptz not null default now(),
  deleted             boolean not null default false,

  constraint cierres_periodo check (periodo ~ '^\d{4}-(0[1-9]|1[0-2])$'),
  constraint cierres_version check (version >= 1),
  constraint cierres_estado check (estado in ('preparando', 'por_firmar', 'cerrado', 'reabierto')),
  constraint cierres_uid_es_el_mes check (uid = church_id::text || ':' || periodo || ':' || version::text)
);

create index if not exists idx_cierres_church on public.cierres (church_id, updated_at);
create index if not exists idx_cierres_cerrados on public.cierres (church_id, periodo)
  where estado in ('por_firmar', 'cerrado') and not deleted;

comment on table public.cierres is
  'El cierre de un mes, una fila por versión. La app escribe lo que se cuenta y se anota; el estado, la foto y las firmas, solo las funciones cerrar_mes, firmar_cierre, devolver_cierre y reabrir_cierre.';

create table if not exists public.cierre_cuentas (
  uid             text primary key,   -- «<cierre>:<cuenta>»
  church_id       uuid not null references public.iglesias(id) on delete cascade,
  cierre_uid      text not null,
  cuenta_uid      text not null,
  -- El primer día del estado de cuenta y su saldo inicial. **Solo valen en el
  -- primer cierre de la cuenta**: después salen del cierre anterior.
  desde           text,
  saldo_inicial   bigint,
  -- El último día del estado de cuenta. Vacío = el último del mes. Una tarjeta
  -- suele cortar otro día.
  corte           text,
  -- Con el signo de Tamio: en una tarjeta, lo que se debe va en negativo.
  saldo_final     bigint,
  -- Sin estado de cuenta que comparar (el historial del banco empieza a mitad
  -- de mes, por ejemplo): `saldo_final` es el saldo escrito a mano y la cuenta
  -- sale en el PDF como «Sin conciliar con el banco».
  sin_conciliar   boolean not null default false,
  -- Los cheques y depósitos anteriores que el banco aún no había visto cuando
  -- se empezó (C20): `["movimiento:<uid>", "deposito:<uid>"]`.
  previas         jsonb not null default '[]'::jsonb,
  updated_at      timestamptz not null default now(),
  deleted         boolean not null default false,
  constraint cierre_cuentas_uid check (uid = cierre_uid || ':' || cuenta_uid),
  constraint cierre_cuentas_previas check (jsonb_typeof(previas) = 'array')
);

create index if not exists idx_cierre_cuentas_church on public.cierre_cuentas (church_id, updated_at);
create index if not exists idx_cierre_cuentas_cuenta on public.cierre_cuentas (cuenta_uid);

comment on table public.cierre_cuentas is
  'Lo que dice el estado de cuenta de cada cuenta en un cierre: hasta qué día y con qué saldo.';

-- ===========================================================================
-- 2 · Permisos y los disparadores de siempre
-- ===========================================================================
--
-- **Por columna**, como en `banco_movimientos`: si la app intenta escribir el
-- estado o una firma, Postgres contesta 42501 en vez de callarse.

alter table public.cierres        enable row level security;
alter table public.cierre_cuentas enable row level security;
revoke all on public.cierres, public.cierre_cuentas from anon, authenticated;
grant all on public.cierres, public.cierre_cuentas to service_role;
grant select on public.cierres, public.cierre_cuentas to authenticated;

grant insert (uid, church_id, periodo, version, efectivo_contado, efectivo_contado_en, efectivo_nota,
              cuentas_fuera, cuentas_fuera_nota, sin_explicar_motivo, nota),
      update (uid, church_id, periodo, version, efectivo_contado, efectivo_contado_en, efectivo_nota,
              cuentas_fuera, cuentas_fuera_nota, sin_explicar_motivo, nota)
  on public.cierres to authenticated;
grant insert (uid, church_id, cierre_uid, cuenta_uid, desde, saldo_inicial, corte, saldo_final,
              sin_conciliar, previas, deleted),
      update (uid, church_id, cierre_uid, cuenta_uid, desde, saldo_inicial, corte, saldo_final,
              sin_conciliar, previas, deleted)
  on public.cierre_cuentas to authenticated;

do $$
declare
  t text;
begin
  foreach t in array array['cierres', 'cierre_cuentas'] loop
    execute format('drop policy if exists %I on public.%I', t || '_select', t);
    execute format($p$create policy %I on public.%I for select
      using (church_id = (select public.mi_iglesia()) and (select public.mi_rol()) in ('administrador', 'tesorero'))$p$,
      t || '_select', t);
    execute format('drop policy if exists %I on public.%I', t || '_insert', t);
    execute format($p$create policy %I on public.%I for insert
      with check (church_id = (select public.mi_iglesia()) and (select public.mi_rol()) in ('administrador', 'tesorero'))$p$,
      t || '_insert', t);
    execute format('drop policy if exists %I on public.%I', t || '_update', t);
    execute format($p$create policy %I on public.%I for update
      using (church_id = (select public.mi_iglesia()) and (select public.mi_rol()) in ('administrador', 'tesorero'))
      with check (church_id = (select public.mi_iglesia()) and (select public.mi_rol()) in ('administrador', 'tesorero'))$p$,
      t || '_update', t);

    execute format('drop trigger if exists a0_marcar_updated_at on public.%I', t);
    execute format('create trigger a0_marcar_updated_at before update on public.%I
      for each row execute function public.marcar_updated_at()', t);
    execute format('drop trigger if exists a0_solo_lectura_por_suscripcion on public.%I', t);
    execute format('create trigger a0_solo_lectura_por_suscripcion before insert or delete or update on public.%I
      for each row execute function public.frenar_escritura_en_solo_lectura()', t);
    execute format('drop trigger if exists a1_solo_se_borra_lo_enterrado on public.%I', t);
    execute format('create trigger a1_solo_se_borra_lo_enterrado before delete on public.%I
      for each row execute function public.solo_se_borra_lo_enterrado()', t);
  end loop;
end $$;

-- ===========================================================================
-- 3 · El día, y hasta cuándo está cerrado
-- ===========================================================================

-- Un día suelto («2026-10-31») es ese día. Un instante con zona es el día que
-- era en la iglesia. Un instante sin zona se toma como está escrito.
create or replace function public.cierre_dia(p text)
returns date language sql stable set search_path = '' as $fn$
  select case
    when p ~ '^\d{4}-\d{2}-\d{2}[T ]\d{2}:\d{2}.*(Z|[+-]\d{2}(:?\d{2})?)$'
      then (p::timestamptz at time zone 'America/New_York')::date
    when p ~ '^\d{4}-\d{2}-\d{2}' then left(p, 10)::date
  end
$fn$;

comment on function public.cierre_dia(text) is
  'El día de una fecha guardada, en la zona de la iglesia (Eastern, como Fechas.zonaIglesia de la app).';

create or replace function public.cierre_fin_de_mes(p_periodo text)
returns date language sql immutable set search_path = '' as $fn$
  select (to_date(p_periodo || '-01', 'YYYY-MM-DD') + interval '1 month' - interval '1 day')::date
$fn$;

-- El último día bloqueado de una iglesia; null si nunca cerró un mes.
create or replace function public.cerrado_hasta(p_church uuid)
returns date language sql stable security definer set search_path = '' as $fn$
  select public.cierre_fin_de_mes(max(c.periodo))
  from public.cierres c
  where c.church_id = p_church and c.estado in ('por_firmar', 'cerrado') and not c.deleted
$fn$;

-- La línea del banco, ¿se contó ya en un mes cerrado? Por la foto y no por la
-- fecha (ver la cabecera): una de octubre que llegó después de cerrar se tiene
-- que poder emparejar, o noviembre no se podría cerrar nunca.
create or replace function public.linea_en_cierre(p_church uuid, p_linea text)
returns boolean language sql stable security definer set search_path = '' as $fn$
  select exists (
    select 1 from public.cierres c, jsonb_array_elements(c.resumen -> 'cuentas') q
    where c.church_id = p_church and c.estado in ('por_firmar', 'cerrado') and not c.deleted
      and not (q ->> 'sin_conciliar')::boolean and (q -> 'lineas') ? p_linea)
$fn$;

-- Lo que va en un corte llega al banco dentro de su depósito, sea cual sea el
-- método: es de la mano hasta entonces. La misma regla que `20261223c`.
create or replace function public.va_en_un_corte(p_church uuid, p_tx text)
returns boolean language sql stable security definer set search_path = '' as $fn$
  select exists (
    select 1 from public.corte_movimientos cm
    join public.cortes k on k.uid = cm.corte_uid and not k.deleted
    where cm.tx_uid = p_tx and cm.church_id = p_church and not cm.deleted)
$fn$;

-- Un apunte de Tamio, ¿es la pareja de una línea ya cerrada? Un gasto del 1 de
-- noviembre que el banco cobró el 31 de octubre explica octubre aunque su fecha
-- sea de noviembre. La comisión no cuenta: la que se apunta en noviembre para
-- explicar una diferencia de octubre es de noviembre, y ahí se corrige.
create or replace function public.apunte_en_cierre(p_church uuid, p_tipo text, p_uid text)
returns boolean language sql stable security definer set search_path = '' as $fn$
  select exists (
    select 1 from public.banco_movimientos m
    where m.church_id = p_church and not m.deleted
      and m.emparejado_tipo = p_tipo and m.emparejado_uid = p_uid
      and public.linea_en_cierre(m.church_id, m.uid))
$fn$;

-- Lo que entró menos lo que salió de la mano después de un día y hasta otro: el
-- efectivo y los cheques por depositar. Lo que el banco vio suelto no pasó por
-- la caja, y un depósito la vacía.
create or replace function public.cierre_caja_neta(p_church uuid, p_despues date, p_hasta date)
returns bigint language sql stable security definer set search_path = '' as $fn$
  with mano as (
    select public.cierre_dia(t.fecha) as dia,
           (case when t.tipo = 'gasto' then -1 else 1 end) * round(t.monto)::bigint as monto,
           (select min(m.fecha) from public.banco_movimientos m
             where m.church_id = p_church and not m.deleted
               and ((m.emparejado_tipo = 'movimiento' and m.emparejado_uid = t.uid) or m.comision_uid = t.uid)) as visto
    from public.transactions t
    where t.church_id = p_church and not t.deleted and t.tipo in ('ingreso', 'gasto')
      and coalesce(nullif(t.estado, ''), 'aprobado') = 'aprobado'
      and (public.banco_metodo_clave(t.metodo_pago) = 'efectivo'
           or (t.tipo = 'ingreso' and public.banco_metodo_clave(t.metodo_pago) = 'cheque')
           or public.va_en_un_corte(t.church_id, t.uid))
  )
  select (coalesce(sum(monto) filter (where dia > p_despues and dia <= p_hasta
                                        and (visto is null or visto > p_hasta)), 0)
          -- Lo que ya estaba en la mano y el banco vio suelto en estos días.
          - coalesce(sum(monto) filter (where dia <= p_despues and visto > p_despues and visto <= p_hasta), 0)
          - (select coalesce(sum(round(d.monto)), 0) from public.depositos_bancarios d
              where d.church_id = p_church and not d.deleted
                and public.cierre_dia(d.fecha) > p_despues and public.cierre_dia(d.fecha) <= p_hasta))::bigint
  from mano
$fn$;

-- ===========================================================================
-- 4 · El candado
-- ===========================================================================

create or replace function public.frenar_mes_cerrado()
returns trigger language plpgsql security definer set search_path = '' as $fn$
declare
  v_rol    text := nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'role';
  v_old    jsonb;
  v_new    jsonb;
  v_church uuid;
  v_hasta  date;
  h_old    jsonb;
  h_new    jsonb;
  v_mes    text;
begin
  if v_rol is distinct from 'authenticated' then
    return case when tg_op = 'DELETE' then old else new end;
  end if;

  if tg_op <> 'INSERT' then v_old := to_jsonb(old); end if;
  if tg_op <> 'DELETE' then v_new := to_jsonb(new); end if;
  v_church := coalesce(v_old, v_new) ->> case when tg_table_name = 'iglesias' then 'id' else 'church_id' end;

  -- Compartido entre quien escribe y exclusivo para quien cierra
  -- (`cerrar_mes`): sin esto, un gasto que se guarda en el mismo segundo no ve
  -- el cierre que aún no se confirmó, y se cuela en el mes ya cerrado.
  perform pg_advisory_xact_lock_shared(hashtextextended('cierre:' || v_church::text, 0));

  v_hasta := public.cerrado_hasta(v_church);
  if v_hasta is null then
    return case when tg_op = 'DELETE' then old else new end;
  end if;

  -- Es un upsert de una fila que ya existe: lo juzga el BEFORE UPDATE.
  if tg_op = 'INSERT' and tg_table_name <> 'iglesias' then
    execute format('select to_jsonb(t) from public.%I t where t.uid = $1 and t.church_id = $2', tg_table_name)
      into v_old using v_new ->> 'uid', v_church;
    if v_old is not null then return new; end if;
  end if;

  h_old := public.huella_en_cierre(tg_table_name, v_old, v_hasta);
  h_new := public.huella_en_cierre(tg_table_name, v_new, v_hasta);

  if h_old is not distinct from h_new then
    return case when tg_op = 'DELETE' then old else new end;
  end if;

  v_mes := to_char(v_hasta, 'YYYY-MM');
  raise exception 'Mes cerrado: los libros están cerrados hasta el % · Month closed: the books are closed through %',
      to_char(v_hasta, 'YYYY-MM-DD'), to_char(v_hasta, 'YYYY-MM-DD')
    using errcode = '42501',
          -- Lo que lee la app para saber que es esto y no un permiso.
          detail = 'mes_cerrado:' || v_mes,
          hint = 'Usa una fecha de un mes abierto, o que un administrador reabra el mes · Use a date in an open month, or have an administrator reopen it.';
end
$fn$;

-- Lo que una fila aporta a los meses cerrados, o null si no aporta nada. Los
-- textos vacíos y los nulos son lo mismo: las apps mandan unos u otros.
create or replace function public.huella_en_cierre(p_tabla text, f jsonb, p_hasta date)
returns jsonb language plpgsql stable security definer set search_path = '' as $fn$
declare
  v_church uuid;
  t        jsonb := '{}'::jsonb;
  col      text;
  cols     text[];
begin
  if f is null or coalesce((f ->> 'deleted')::boolean, false) then return null; end if;
  if p_tabla <> 'iglesias' then v_church := (f ->> 'church_id')::uuid; end if;

  case p_tabla
    when 'transactions' then
      if coalesce(f ->> 'estado', '') = 'rechazado' then return null; end if;
      if coalesce(public.cierre_dia(f ->> 'fecha') > p_hasta, false)
         and not public.apunte_en_cierre(v_church, 'movimiento', f ->> 'uid') then return null; end if;
      cols := array['tipo', 'categoria', 'subcategoria', 'concepto', 'metodo_pago', 'beneficiario',
                    'beneficiario_rfc', 'moneda', 'fondo'];
      t := jsonb_build_object('dia', public.cierre_dia(f ->> 'fecha'), 'monto', round((f ->> 'monto')::numeric),
                              'estado', coalesce(nullif(f ->> 'estado', ''), 'aprobado'));

    when 'depositos_bancarios' then
      if coalesce(public.cierre_dia(f ->> 'fecha') > p_hasta, false)
         and not public.apunte_en_cierre(v_church, 'deposito', f ->> 'uid') then return null; end if;
      cols := array['cuenta_banco', 'moneda'];
      t := jsonb_build_object('dia', public.cierre_dia(f ->> 'fecha'), 'monto', round((f ->> 'monto')::numeric));

    -- Un corte abierto no mueve ninguna cifra: se puede depositar después. Uno
    -- ya depositado lleva la fecha de su depósito. La segunda firma se puede
    -- dar más tarde: revisa lo apuntado, no lo cambia.
    when 'cortes' then
      if coalesce(f ->> 'estado', '') <> 'depositado'
         or coalesce(public.cierre_dia(f ->> 'fecha') > p_hasta, false) then return null; end if;
      cols := array['cuenta_banco', 'estado'];
      t := jsonb_build_object('dia', public.cierre_dia(f ->> 'fecha'));

    when 'corte_movimientos' then
      if not exists (select 1 from public.cortes c
                     where c.uid = f ->> 'corte_uid' and c.church_id = v_church and not c.deleted
                       and c.estado = 'depositado' and public.cierre_dia(c.fecha) <= p_hasta) then
        return null;
      end if;
      cols := array['corte_uid', 'tx_uid'];

    when 'traspasos_fondo' then
      if coalesce(public.cierre_dia(f ->> 'fecha') > p_hasta, false) then return null; end if;
      cols := array['de_fondo', 'a_fondo', 'monto'];
      t := jsonb_build_object('dia', public.cierre_dia(f ->> 'fecha'));

    -- Solo la pareja: es lo único que la app escribe aquí. La comisión, si es
    -- un gasto de los meses cerrados: así una diferencia que octubre dejó
    -- anotada se puede apuntar como gasto en noviembre sin reabrir octubre.
    when 'banco_movimientos' then
      if not public.linea_en_cierre(v_church, f ->> 'uid') then return null; end if;
      cols := array['emparejado_tipo', 'emparejado_uid', 'ignorado'];
      select jsonb_build_object('comision_uid', x.uid) into t from public.transactions x
       where x.uid = f ->> 'comision_uid' and x.church_id = v_church
         and coalesce(public.cierre_dia(x.fecha) <= p_hasta, true);
      t := coalesce(t, '{}'::jsonb);

    -- La apertura de la iglesia y la de cada fondo mueven TODOS los meses.
    when 'iglesias' then
      t := jsonb_build_object('saldo_inicial', coalesce((f ->> 'saldo_inicial')::numeric, 0));
      cols := array['moneda'];
    when 'fondos' then
      if coalesce((f ->> 'saldo_inicial')::bigint, 0) = 0 then return null; end if;
      cols := array['saldo_inicial'];
    else
      raise exception 'huella_en_cierre no conoce la tabla %', p_tabla;
  end case;

  foreach col in array cols loop
    t := t || jsonb_build_object(col, nullif(btrim(coalesce(f ->> col, '')), ''));
  end loop;
  return t;
end
$fn$;

do $$
declare
  t text;
begin
  foreach t in array array['transactions', 'depositos_bancarios', 'cortes', 'corte_movimientos',
                           'traspasos_fondo', 'banco_movimientos', 'fondos'] loop
    execute format('drop trigger if exists a4_mes_cerrado on public.%I', t);
    execute format('create trigger a4_mes_cerrado before insert or update or delete on public.%I
      for each row execute function public.frenar_mes_cerrado()', t);
  end loop;
end $$;

drop trigger if exists a4_mes_cerrado on public.iglesias;
create trigger a4_mes_cerrado before update on public.iglesias
  for each row execute function public.frenar_mes_cerrado();

-- Un fondo con dinero no se da de baja con meses cerrados: `fondos` solo frena
-- la apertura, y sus movimientos ya están frenados uno a uno.

-- **Lo que se prepara solo se cambia mientras se prepara.** El estado no lo
-- puede escribir la app, pero el saldo del estado de cuenta sí.
create or replace function public.cierre_solo_se_prepara_abierto()
returns trigger language plpgsql security definer set search_path = '' as $fn$
declare
  v_rol    text := nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'role';
  v_cierre text := case when tg_table_name = 'cierres' then new.uid else to_jsonb(new) ->> 'cierre_uid' end;
  v_estado text;
begin
  -- Las funciones de este archivo corren como su dueño y se anuncian con esto.
  if coalesce(current_setting('tamio.cierre_por_rpc', true), '') = 'on' then return new; end if;

  -- Contar otra vez, aunque dé lo mismo, cambia `efectivo_contado_en`.
  if tg_table_name = 'cierres' then
    if tg_op = 'INSERT' or (new.efectivo_contado, new.efectivo_contado_en)
                             is distinct from (old.efectivo_contado, old.efectivo_contado_en) then
      new.efectivo_desde := case
        when new.efectivo_contado is null or new.efectivo_contado_en is null then 0
        else public.cierre_caja_neta(new.church_id, public.cierre_fin_de_mes(new.periodo),
               greatest((new.efectivo_contado_en at time zone 'America/New_York')::date,
                        public.cierre_fin_de_mes(new.periodo))) end;
    end if;
  end if;

  if v_rol is distinct from 'authenticated' then return new; end if;

  if tg_op = 'UPDATE' then
    if new.church_id <> old.church_id or new.uid <> old.uid then
      raise exception 'Un cierre no cambia de mes ni de iglesia' using errcode = '42501';
    end if;
  end if;

  perform pg_advisory_xact_lock_shared(hashtextextended('cierre:' || new.church_id::text, 0));
  select c.estado into v_estado from public.cierres c
   where c.uid = v_cierre and c.church_id = new.church_id;

  if v_estado is null and tg_table_name = 'cierre_cuentas' then
    raise exception 'Falta el cierre de esa cuenta' using errcode = '23503';
  end if;
  if v_estado is null then
    -- Una versión nueva la crea `reabrir_cierre`; la app solo empieza la 1, o la
    -- que sigue a una reabierta que se dejó por otro mes (C20d).
    if new.version <> 1 and not exists (
         select 1 from public.cierres k where k.church_id = new.church_id and to_jsonb(new) ->> 'periodo' = k.periodo
           and k.version = new.version - 1 and k.estado = 'reabierto' and not k.deleted) then
      raise exception 'Una versión nueva nace al reabrir el mes' using errcode = '42501';
    end if;
    return new;
  end if;
  if v_estado <> 'preparando' then
    -- Un upsert de una fila que ya está lo juzga el BEFORE UPDATE. Una cuenta
    -- nueva en un mes cerrado, no pasa.
    if tg_op = 'INSERT' and (tg_table_name = 'cierres'
         or exists (select 1 from public.cierre_cuentas cc where cc.uid = new.uid)) then
      return new;
    end if;
    -- La misma fila otra vez no es un cambio: es la cola que repite.
    if tg_op = 'UPDATE' and (to_jsonb(new) - 'updated_at') = (to_jsonb(old) - 'updated_at') then return new; end if;
    raise exception 'Mes cerrado: hay que reabrirlo para cambiarlo · Month closed: reopen it to make changes'
      using errcode = '42501', detail = 'mes_cerrado:' || split_part(v_cierre, ':', 2);
  end if;
  return new;
end
$fn$;

drop trigger if exists a2_cierre_solo_se_prepara_abierto on public.cierres;
create trigger a2_cierre_solo_se_prepara_abierto before insert or update on public.cierres
  for each row execute function public.cierre_solo_se_prepara_abierto();
drop trigger if exists a2_cierre_solo_se_prepara_abierto on public.cierre_cuentas;
create trigger a2_cierre_solo_se_prepara_abierto before insert or update on public.cierre_cuentas
  for each row execute function public.cierre_solo_se_prepara_abierto();

-- ===========================================================================
-- 5 · La cuenta entera
-- ===========================================================================
--
-- **Cada cuenta:**
--
--     saldo inicial + entradas − salidas = saldo final del estado de cuenta
--     saldo final + lo apuntado que el banco no había visto
--                 + las diferencias anotadas = saldo en libros
--
-- **Una diferencia anotada** es una pareja que no suma lo mismo y no lleva
-- comisión: $500.00 en Tamio que llegaron como $497.00. Los libros dicen $3.00
-- más que el banco, y lo seguirán diciendo cada mes hasta que se corrija.
--
-- **La iglesia:** cuentas + efectivo + cuentas no conectadas = libros. Lo que
-- sobre es «sin explicar».
--
-- **Quién es de quién.** Lo emparejado, de la cuenta de su línea. Lo que no
-- tiene pareja:
--   - un depósito, de la cuenta que lo nombra (o la única de cheques/ahorro);
--   - un ingreso en efectivo O EN CHEQUE, o que va en un corte, de la mano: está en la caja hasta que
--     un depósito lo lleva al banco. El cheque va con el efectivo porque en
--     Tamio se deposita en el corte; contarlo también como «ingreso sin llegar»
--     sería contarlo dos veces;
--   - un gasto en efectivo, de la mano;
--   - lo demás, de la tarjeta de ese método o de la cuenta principal. Es la
--     regla de `BancoRepository.conciliaciones()`.
--
-- **Todo se mira como estaba el último día del mes**, no como está hoy: un
-- cheque de octubre que se cobró el 9 de noviembre sigue pendiente en octubre
-- aunque se cierre el 20.

create or replace function public.cierre_calculo(p_uid text)
returns jsonb language plpgsql stable security definer set search_path = '' as $fn$
declare
  c          public.cierres;
  previo     public.cierres;
  v_ini      date;
  v_fin      date;
  v_apertura bigint;
  v_cuentas  jsonb;
  v_caja     jsonb;
  v_libros   jsonb;
  v_fondos   jsonb;
  v_avisos   jsonb;
  v_faltan   jsonb := '[]'::jsonb;
  v_esperado bigint;
  v_contado  bigint;   -- lo que había en la mano al terminar el mes
  v_total    bigint;
  v_sin      bigint;
  v_sin_prev bigint;
  x          jsonb;
  n          bigint;
  r          jsonb;
begin
  select * into c from public.cierres where uid = p_uid and not deleted;
  if not found then return null; end if;
  v_ini := to_date(c.periodo || '-01', 'YYYY-MM-DD');
  v_fin := public.cierre_fin_de_mes(c.periodo);

  select * into previo from public.cierres k
   where k.church_id = c.church_id and k.estado in ('por_firmar', 'cerrado') and not k.deleted
     and k.periodo < c.periodo
   order by k.periodo desc limit 1;

  -- ── Las cuentas ──────────────────────────────────────────────────────────
  with
  vivas as (
    select b.uid, b.nombre, b.mascara, b.tipo, b.subtipo, k.institucion, k.historia_desde, k.estado as conexion,
           k.historial, public.banco_normal(b.cuenta_banco_tamio) as asignada,
           (select count(*) from public.banco_movimientos m
             where m.cuenta_uid = b.uid and not m.deleted and m.emparejado_tipo = 'movimiento') as parejas
    from public.banco_cuentas b
    join public.banco_conexiones k on k.uid = b.conexion_uid and k.estado <> 'desconectada'
    where b.church_id = c.church_id and not b.deleted and b.tipo in ('depository', 'credit')
  ),
  una as (select count(*) = 1 as sola from vivas where tipo = 'depository'),
  principal as (
    select uid from vivas where tipo = 'depository'
    order by (subtipo = 'checking') desc, parejas desc, nombre, uid limit 1
  ),
  comparadas as (
    select v.* from vivas v
    where v.asignada <> '' or (v.tipo = 'depository' and (select sola from una))
  ),
  -- Lo escrito, con el cierre anterior mandando en dónde empieza.
  escrito as (
    select q.*, coalesce(cc.sin_conciliar, false) as sin_conciliar, cc.saldo_final,
           coalesce(p.hasta + 1, public.cierre_dia(cc.desde), v_ini) as desde,
           coalesce(p.saldo_final, cc.saldo_inicial) as saldo_inicial,
           p.saldo_final is not null as encadenada,
           coalesce(public.cierre_dia(cc.corte), v_fin) as hasta,
           coalesce(o.inicio, public.cierre_dia(cc.desde), v_ini) as inicio,
           coalesce(o.previas, cc.previas, '[]'::jsonb) as previas
    from comparadas q
    left join public.cierre_cuentas cc
      on cc.cierre_uid = c.uid and cc.cuenta_uid = q.uid and not cc.deleted
    left join lateral (
      select z.saldo_final, coalesce(public.cierre_dia(z.corte), public.cierre_fin_de_mes(k.periodo)) as hasta
      from public.cierre_cuentas z join public.cierres k on k.uid = z.cierre_uid
      where z.cuenta_uid = q.uid and not z.deleted and not z.sin_conciliar
        and k.estado in ('por_firmar', 'cerrado') and not k.deleted and k.periodo < c.periodo
      order by k.periodo desc limit 1) p on true
    left join lateral (
      select coalesce(public.cierre_dia(z.desde), to_date(k.periodo || '-01', 'YYYY-MM-DD')) as inicio, z.previas
      from public.cierre_cuentas z join public.cierres k on k.uid = z.cierre_uid
      where z.cuenta_uid = q.uid and not z.deleted and not z.sin_conciliar
        and k.estado in ('por_firmar', 'cerrado') and not k.deleted and k.periodo < c.periodo
      order by k.periodo limit 1) o on true
  ),
  -- Las líneas que ya se contaron en un mes cerrado, con el monto de entonces.
  fotos as (
    select distinct on (z.key) z.key as uid, z.value::bigint as monto
    from public.cierres k, jsonb_array_elements(k.resumen -> 'cuentas') q, jsonb_each_text(q -> 'lineas') z
    where k.church_id = c.church_id and k.estado in ('por_firmar', 'cerrado') and not k.deleted
      and k.periodo < c.periodo and not (q ->> 'sin_conciliar')::boolean
    order by z.key, k.periodo
  ),
  lineas as (
    select m.uid, m.cuenta_uid, m.fecha, m.nombre, m.emparejado_tipo, m.emparejado_uid, m.comision_uid,
           m.ignorado, coalesce(f.monto, m.monto) as monto, e.hasta,
           f.uid is null and m.fecha <= e.hasta
             and m.fecha >= case when e.encadenada then least(e.inicio, e.desde) else e.desde end as dentro,
           f.uid is not null or m.fecha <= e.hasta as contada
    from public.banco_movimientos m join escrito e on e.uid = m.cuenta_uid
    left join fotos f on f.uid = m.uid
    where m.church_id = c.church_id and not m.deleted and not m.pendiente
  ),
  parejas as (
    select m.emparejado_tipo as tipo, m.emparejado_uid as uid, m.cuenta_uid, m.fecha
    from public.banco_movimientos m
    where m.church_id = c.church_id and not m.deleted and m.emparejado_tipo in ('deposito', 'movimiento')
    union all
    select 'movimiento', m.comision_uid, m.cuenta_uid, m.fecha
    from public.banco_movimientos m
    where m.church_id = c.church_id and not m.deleted and m.comision_uid is not null
  ),
  apuntes as (
    select 'deposito' as tipo, d.uid, public.cierre_dia(d.fecha) as dia, round(d.monto)::bigint as monto,
           coalesce(d.referencia, '') as quien, '' as folio, '' as metodo, 'deposito' as clave,
           public.banco_normal(d.cuenta_banco) as destino
    from public.depositos_bancarios d
    where d.church_id = c.church_id and not d.deleted
    union all
    select 'movimiento', t.uid, public.cierre_dia(t.fecha),
           (case when t.tipo = 'gasto' then -1 else 1 end) * round(t.monto)::bigint,
           coalesce(nullif(btrim(t.beneficiario), ''), t.aportante_nombre, ''), coalesce(t.folio, ''),
           coalesce(t.metodo_pago, ''),
           case when public.banco_metodo_clave(t.metodo_pago) = 'efectivo'
                  or (t.tipo = 'ingreso' and public.banco_metodo_clave(t.metodo_pago) = 'cheque')
                  or public.va_en_un_corte(t.church_id, t.uid)
                then 'mano' else 'banco' end,
           public.banco_normal(t.metodo_pago)
    from public.transactions t
    where t.church_id = c.church_id and not t.deleted and t.tipo in ('ingreso', 'gasto')
      and coalesce(nullif(t.estado, ''), 'aprobado') = 'aprobado'
  ),
  -- A qué cuenta va cada apunte, y qué día lo vio el banco (null: nunca).
  repartidos as (
    select a.*, p.fecha as visto, p.uid is not null as con_pareja,
           case
             when p.uid is not null then p.cuenta_uid
             when a.clave = 'deposito' then
               coalesce((select q.uid from comparadas q where q.tipo = 'depository' and q.asignada <> ''
                           and q.asignada = a.destino order by q.uid limit 1),
                        (select q.uid from comparadas q, una where una.sola and q.tipo = 'depository'
                           and q.asignada = ''))
             when a.clave = 'banco' then
               coalesce((select q.uid from comparadas q where q.tipo = 'credit' and q.asignada <> ''
                           and q.asignada = a.destino order by q.uid limit 1),
                        (select uid from principal))
           end as cuenta
    from apuntes a
    left join lateral (select * from parejas p where p.tipo = a.tipo and p.uid = a.uid
                       order by p.fecha limit 1) p on true
  ),
  partidas as (
    -- Apuntado en el mes o antes, y el banco no lo había visto.
    select e.uid as cuenta, r.tipo, r.uid, r.dia, r.monto, r.quien, r.folio, r.metodo, r.visto,
           case when r.tipo = 'deposito' then 'deposito' when r.monto < 0 then 'gasto' else 'ingreso' end as clase
    from repartidos r join escrito e on e.uid = r.cuenta
    where r.dia <= v_fin and (r.visto is null or r.visto > e.hasta)
      and (r.dia >= e.inicio or r.con_pareja or e.previas ? (r.tipo || ':' || r.uid))
      -- Lo cobrado en mano y todavía sin depositar ese día es de la caja.
      and not (r.clave = 'mano' and r.visto > v_fin)
    union all
    -- El banco lo vio en el mes y en Tamio lleva fecha posterior.
    select e.uid, r.tipo, r.uid, r.dia, -r.monto, r.quien, r.folio, r.metodo, r.visto, 'adelantado'
    from repartidos r join escrito e on e.uid = r.cuenta
    where r.dia > v_fin and r.visto <= e.hasta
    union all
    -- El pago de la tarjeta que salió de cheques y aún no entró en la tarjeta.
    select l2.cuenta_uid, 'linea', l2.uid, l2.fecha, l2.monto, l2.nombre, '', '', l2.fecha, 'entre_cuentas'
    from lineas l2 join lineas l1 on l2.emparejado_tipo = 'linea' and l1.uid = l2.emparejado_uid
    where l1.fecha <= l1.hasta and l2.fecha > l2.hasta
  ),
  -- Las diferencias anotadas, también las de meses anteriores. Una comisión sin
  -- aprobar todavía no está en los libros: no explica nada.
  anotadas as (
    select l.cuenta_uid, l.uid as linea, l.fecha, a.tipo, a.uid, a.quien, a.monto as en_tamio, l.monto as en_banco,
           a.monto - l.monto - coalesce(round(f.monto), 0)::bigint as diferencia
    from lineas l
    join apuntes a on a.tipo = l.emparejado_tipo and a.uid = l.emparejado_uid
    left join public.transactions f on f.uid = l.comision_uid and f.church_id = c.church_id and not f.deleted
      and coalesce(nullif(f.estado, ''), 'aprobado') = 'aprobado'
    where l.contada
  )
  select jsonb_agg(jsonb_build_object(
           'cuenta', e.uid, 'nombre', e.nombre, 'mascara', e.mascara, 'institucion', e.institucion,
           'tipo', e.tipo, 'sin_conciliar', e.sin_conciliar, 'encadenada', e.encadenada,
           'desde', e.desde, 'hasta', e.hasta,
           'saldo_inicial', e.saldo_inicial, 'entradas', l.entradas, 'salidas', l.salidas,
           'saldo_final', e.saldo_final,
           -- Positivo: el estado de cuenta dice más que las líneas.
           'diferencia', e.saldo_final - e.saldo_inicial - l.entradas - l.salidas,
           'sin_apuntar', l.sueltas, 'sin_apuntar_total', l.sueltas_total,
           'anotadas', case when e.sin_conciliar then '[]'::jsonb else k.lista end,
           'anotadas_total', case when e.sin_conciliar then 0 else k.total end,
           'sin_historia', coalesce(e.historia_desde > e.desde, false),
           'trayendo', e.historial = 'trayendo', 'pide_login', e.conexion = 'pide_login',
           'partidas', case when e.sin_conciliar then '[]'::jsonb else p.lista end,
           'saldo_libros', e.saldo_final + case when e.sin_conciliar then 0 else p.total + k.total end,
           -- Lo que el banco decía al cerrar, para avisar si lo cambia (C15).
           'lineas', l.lista) order by (e.tipo = 'depository') desc, e.nombre, e.uid)
    into v_cuentas
  from escrito e
  cross join lateral (
    select coalesce(sum(m.monto) filter (where m.monto > 0), 0)::bigint as entradas,
           coalesce(sum(m.monto) filter (where m.monto < 0), 0)::bigint as salidas,
           count(*) filter (where m.emparejado_uid is null and not m.ignorado) as sueltas,
           coalesce(sum(m.monto) filter (where m.emparejado_uid is null and not m.ignorado), 0)::bigint as sueltas_total,
           coalesce(jsonb_object_agg(m.uid, m.monto) filter (where m.uid is not null), '{}'::jsonb) as lista
    from lineas m where m.cuenta_uid = e.uid and m.dentro) l
  cross join lateral (
    select coalesce(sum(q.monto), 0)::bigint as total,
           coalesce(jsonb_agg(jsonb_build_object('tipo', q.tipo, 'uid', q.uid, 'clase', q.clase, 'dia', q.dia,
             'monto', q.monto, 'quien', q.quien, 'folio', q.folio, 'metodo', q.metodo,
             -- Con fecha hasta fin de mes: pasó entre el corte y el día 31 («Hasta
             -- fin de mes», C3). Si no, sigue pendiente. Lo que se cobró después
             -- va en null: un mes cerrado no cambia por lo que pase luego.
             'visto', case when q.visto <= v_fin then q.visto end,
             'dias', greatest(e.hasta - q.dia, 0)) order by q.dia, q.uid), '[]'::jsonb) as lista
    from partidas q where q.cuenta = e.uid) p
  cross join lateral (
    select coalesce(sum(z.diferencia), 0)::bigint as total,
           coalesce(jsonb_agg(jsonb_build_object('linea', z.linea, 'dia', z.fecha, 'tipo', z.tipo, 'uid', z.uid,
             'quien', z.quien, 'en_tamio', z.en_tamio, 'en_banco', z.en_banco, 'diferencia', z.diferencia)
             order by z.fecha, z.linea), '[]'::jsonb) as lista
    from anotadas z where z.cuenta_uid = e.uid and z.diferencia <> 0) k;
  v_cuentas := coalesce(v_cuentas, '[]'::jsonb);

  -- ── El efectivo y los cheques por depositar ──────────────────────────────
  --
  -- Se encadena con lo CONTADO en el cierre anterior. El primer cierre no tiene
  -- con qué compararse: vale lo que se cuente.
  if previo.uid is not null then
    v_esperado := previo.efectivo_contado - previo.efectivo_desde
      + public.cierre_caja_neta(c.church_id, public.cierre_fin_de_mes(previo.periodo), v_fin);
  end if;
  v_contado := c.efectivo_contado - c.efectivo_desde;
  v_caja := jsonb_build_object(
    'esperado', v_esperado,
    -- Antes de contar, lo que ha pasado hasta hoy: es lo que enseña C6.
    'desde_entonces', case when c.efectivo_contado is null
      then public.cierre_caja_neta(c.church_id, v_fin, greatest((now() at time zone 'America/New_York')::date, v_fin))
      else c.efectivo_desde end,
    'contado', c.efectivo_contado,
    'contado_dia', (c.efectivo_contado_en at time zone 'America/New_York')::date,
    'al_terminar', v_contado,
    'diferencia', v_contado - v_esperado);

  -- ── Los libros ───────────────────────────────────────────────────────────
  select coalesce(i.saldo_inicial, 0) into v_apertura from public.iglesias i where i.id = c.church_id;
  with m as (
    select public.cierre_dia(t.fecha) as dia, t.tipo, round(t.monto)::bigint as monto, nullif(t.fondo, '') as fondo
    from public.transactions t
    where t.church_id = c.church_id and not t.deleted and t.tipo in ('ingreso', 'gasto')
      and coalesce(nullif(t.estado, ''), 'aprobado') = 'aprobado' and public.cierre_dia(t.fecha) <= v_fin
  ),
  s as (
    select coalesce(sum(case when tipo = 'gasto' then -monto else monto end) filter (where dia < v_ini), 0)::bigint as antes,
           coalesce(sum(monto) filter (where tipo = 'ingreso' and dia >= v_ini), 0)::bigint as ingresos,
           coalesce(sum(monto) filter (where tipo = 'gasto' and dia >= v_ini), 0)::bigint as gastos
    from m
  )
  select jsonb_build_object('inicio', v_apertura + antes, 'ingresos', ingresos, 'gastos', gastos,
                            'fin', v_apertura + antes + ingresos - gastos)
    into v_libros from s;

  -- Los fondos, si los hay. El General es lo que no es de los demás. Un
  -- movimiento cuyo fondo ya no existe es del General, como en la app.
  if exists (select 1 from public.fondos f where f.church_id = c.church_id and not f.deleted) then
    with cada as (
      select f.uid, f.nombre, f.restringido, f.orden,
             f.saldo_inicial
             + coalesce((select sum(case when t.tipo = 'gasto' then -round(t.monto) else round(t.monto) end)::bigint
                         from public.transactions t
                         where t.church_id = c.church_id and not t.deleted and t.fondo = f.uid
                           and t.tipo in ('ingreso', 'gasto')
                           and coalesce(nullif(t.estado, ''), 'aprobado') = 'aprobado'
                           and public.cierre_dia(t.fecha) <= v_fin), 0)
             + coalesce((select sum(case when p.a_fondo = f.uid then p.monto else -p.monto end)::bigint
                         from public.traspasos_fondo p
                         where p.church_id = c.church_id and not p.deleted
                           and f.uid in (p.de_fondo, p.a_fondo)
                           and public.cierre_dia(p.fecha) <= v_fin), 0) as saldo
      from public.fondos f where f.church_id = c.church_id and not f.deleted
    )
    select jsonb_build_array(jsonb_build_object('fondo', null, 'nombre', '', 'restringido', false,
                                                'saldo', (v_libros ->> 'fin')::bigint - coalesce(sum(saldo), 0)))
           || coalesce(jsonb_agg(jsonb_build_object('fondo', uid, 'nombre', nombre, 'restringido', restringido,
                                                    'saldo', saldo) order by orden, nombre, uid), '[]'::jsonb)
      into v_fondos from cada;
  end if;

  -- ── La iglesia entera ────────────────────────────────────────────────────
  select coalesce(sum((q ->> 'saldo_libros')::bigint), 0) into v_total from jsonb_array_elements(v_cuentas) q;
  v_total := v_total + coalesce(v_contado, 0) + c.cuentas_fuera;
  v_sin := v_total - (v_libros ->> 'fin')::bigint;
  -- Lo que ya venía sin explicar no se vuelve a preguntar cada mes.
  v_sin_prev := coalesce((previo.resumen ->> 'sin_explicar')::bigint, 0);

  -- ── Lo que impide cerrar ─────────────────────────────────────────────────
  if v_fin >= (now() at time zone 'America/New_York')::date then
    v_faltan := v_faltan || jsonb_build_object('falta', 'mes_sin_terminar');
  end if;
  if exists (select 1 from public.cierres k where k.church_id = c.church_id and not k.deleted
               and k.estado in ('por_firmar', 'cerrado')
               and (k.periodo >= c.periodo or (k.estado = 'por_firmar' and k.periodo < c.periodo))) 
     or (previo.uid is not null and public.cierre_fin_de_mes(previo.periodo) + 1 <> v_ini) then
    v_faltan := v_faltan || jsonb_build_object('falta', 'orden');
  end if;
  -- También los de antes del mes: al cerrar ya no se podrían aprobar.
  select count(*) into n from public.transactions t
   where t.church_id = c.church_id and not t.deleted and t.estado = 'pendiente' and public.cierre_dia(t.fecha) <= v_fin;
  if n > 0 then v_faltan := v_faltan || jsonb_build_object('falta', 'por_revisar', 'cuantos', n); end if;

  for x in select * from jsonb_array_elements(v_cuentas) loop
    if (x ->> 'saldo_final') is null then
      v_faltan := v_faltan || jsonb_build_object('falta', 'saldo_final', 'cuenta', x -> 'cuenta');
    elsif (x ->> 'sin_conciliar')::boolean then
      continue;
    elsif (x ->> 'saldo_inicial') is null then
      v_faltan := v_faltan || jsonb_build_object('falta', 'saldo_inicial', 'cuenta', x -> 'cuenta');
    elsif (x ->> 'hasta')::date < (x ->> 'desde')::date then
      v_faltan := v_faltan || jsonb_build_object('falta', 'corte', 'cuenta', x -> 'cuenta');
    else
      -- Mientras faltan líneas la diferencia es falsa, y no se enseña (C22). Un
      -- historial que empieza a mitad de mes deja de faltar cuando cuadra: se
      -- completó con las líneas del papel.
      if (x ->> 'trayendo')::boolean
         or ((x ->> 'sin_historia')::boolean and (x ->> 'diferencia')::bigint <> 0) then
        v_faltan := v_faltan || jsonb_build_object('falta', 'historial', 'cuenta', x -> 'cuenta');
      elsif (x ->> 'diferencia')::bigint <> 0 then
        v_faltan := v_faltan || jsonb_build_object('falta', 'diferencia', 'cuenta', x -> 'cuenta', 'monto', x -> 'diferencia');
      end if;
      if (x ->> 'sin_apuntar')::int > 0 then
        v_faltan := v_faltan || jsonb_build_object('falta', 'sin_apuntar', 'cuenta', x -> 'cuenta', 'cuantos', x -> 'sin_apuntar');
      end if;
    end if;
  end loop;

  if c.efectivo_contado is null then
    v_faltan := v_faltan || jsonb_build_object('falta', 'efectivo');
  elsif v_contado is distinct from coalesce(v_esperado, v_contado) and btrim(c.efectivo_nota) = '' then
    v_faltan := v_faltan || jsonb_build_object('falta', 'efectivo_nota', 'monto', v_contado - v_esperado);
  end if;
  if v_sin <> v_sin_prev and btrim(c.sin_explicar_motivo) = '' then
    v_faltan := v_faltan || jsonb_build_object('falta', 'motivo', 'monto', v_sin - v_sin_prev);
  end if;

  -- ── Lo que solo avisa ────────────────────────────────────────────────────
  --
  -- Los gastos sin comprobante van también por su nombre: el PDF sale de esta
  -- foto, y añadir un comprobante después no puede cambiar uno ya firmado. Con
  -- más de quince va solo la cuenta.
  select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object('aviso', q.aviso, 'cuantos', q.cuantos, 'renglones', q.renglones))),
                  '[]'::jsonb) into v_avisos
  from (
    select 'sin_comprobante' as aviso, count(*) as cuantos,
           case when count(*) <= 15 then jsonb_agg(jsonb_build_object(
             'nombre', coalesce(nullif(btrim(t.beneficiario), ''), nullif(btrim(t.categoria), ''), ''),
             'dia', public.cierre_dia(t.fecha), 'monto', round(t.monto)::bigint)
             order by public.cierre_dia(t.fecha), t.uid) end as renglones
    from public.transactions t
     where t.church_id = c.church_id and not t.deleted and t.tipo = 'gasto' and coalesce(t.comprobante_path, '') = ''
       and coalesce(nullif(t.estado, ''), 'aprobado') = 'aprobado' and public.cierre_dia(t.fecha) between v_ini and v_fin
    union all
    select 'corte_sin_depositar', count(*), null from public.cortes k
     where k.church_id = c.church_id and not k.deleted and coalesce(k.estado, '') <> 'depositado'
       and public.cierre_dia(k.fecha) <= v_fin
    union all
    select 'corte_sin_firma', count(*), null from public.cortes k
     where k.church_id = c.church_id and not k.deleted and k.doble_firma_pedida and coalesce(btrim(k.segunda_firma), '') = ''
       and public.cierre_dia(k.fecha) between v_ini and v_fin
    union all
    select 'partida_vieja', count(*), null from jsonb_array_elements(v_cuentas) q, jsonb_array_elements(q -> 'partidas') p
     where (p ->> 'dias')::int > 90
  ) q where q.cuantos > 0;

  r := jsonb_build_object(
    'periodo', c.periodo, 'version', c.version, 'cuentas', v_cuentas, 'caja', v_caja, 'libros', v_libros,
    'fondos', v_fondos, 'cuentas_fuera', c.cuentas_fuera, 'total', v_total,
    'sin_explicar', v_sin, 'sin_explicar_anterior', v_sin_prev,
    'sin_banco', jsonb_array_length(v_cuentas) = 0,
    'faltan', v_faltan, 'avisos', v_avisos);
  -- Lo que se cierra tiene que ser lo que se vio: `cerrar_mes` pide esta huella.
  return r || jsonb_build_object('huella',
    md5(r::text || c.efectivo_nota || '|' || c.cuentas_fuera_nota || '|' || c.sin_explicar_motivo || '|' || c.nota));
end
$fn$;

-- ===========================================================================
-- 6 · Ver, cerrar, firmar, devolver y reabrir
-- ===========================================================================

-- El cierre pedido, de MI iglesia y con un rol que puede; si no, error.
create or replace function public.cierre_mio(p_uid text, p_solo_admin boolean default false)
returns public.cierres language plpgsql security definer set search_path = '' as $fn$
declare
  c public.cierres;
  v_rol text := public.mi_rol();
begin
  if v_rol is null or v_rol not in ('administrador', 'tesorero') or (p_solo_admin and v_rol <> 'administrador') then
    raise exception 'Sin permiso para el cierre de mes · Not allowed' using errcode = '42501', detail = 'cierre_rol';
  end if;
  select * into c from public.cierres where uid = p_uid and church_id = public.mi_iglesia() and not deleted;
  if not found then
    raise exception 'No existe ese cierre · No such close' using errcode = 'P0002', detail = 'cierre_no_existe';
  end if;
  return c;
end
$fn$;

create or replace function public.cierre_ver(p_uid text)
returns jsonb language plpgsql security definer set search_path = '' as $fn$
begin
  perform public.cierre_mio(p_uid);
  return public.cierre_calculo(p_uid);
end
$fn$;

-- ¿Hay otra persona que pueda firmar? Quien tiene Tesorería y ya entró alguna
-- vez: una invitación sin aceptar no firma nada.
create or replace function public.cierre_hay_otra_firma(p_church uuid, p_quien uuid)
returns boolean language sql stable security definer set search_path = '' as $fn$
  select exists (
    select 1 from public.perfiles p join auth.users u on u.id = p.id
    where p.church_id = p_church and p.id is distinct from p_quien
      and p.rol in ('administrador', 'tesorero') and u.last_sign_in_at is not null)
$fn$;

-- El apunte del Registro lo escribe el servidor, no la app: un mes reabierto no
-- puede quedar sin rastro. `cuerpo` es para las versiones publicadas, que no
-- conocen estos tipos y los enseñan como una nota.
--
-- Seis tipos (C19): `mesCerrado`, `mesFirmado`, `mesDevuelto`, `mesReabierto`,
-- `mesVueltoACerrar` y `mesUnaFirma`.
create or replace function public.cierre_apuntar(c public.cierres, p_tipo text, p_es text, p_en text, p_nota text,
                                                 p_mas jsonb default '{}'::jsonb)
returns void language sql security definer set search_path = '' as $fn$
  insert into public.registro (uid, church_id, tipo, area, datos, cuerpo, quien, creado_en)
  values (gen_random_uuid()::text, c.church_id, p_tipo, 'tesoreria',
          (jsonb_build_object('periodo', c.periodo, 'version', c.version::text, 'nota', coalesce(p_nota, ''),
                              'total', coalesce(c.resumen ->> 'total', '')) || p_mas)::text,
          p_es || ' ' || c.periodo || ' · ' || p_en || ' ' || c.periodo || coalesce(': ' || nullif(btrim(p_nota), ''), ''),
          coalesce((select nombre from public.perfiles where id = auth.uid()), ''),
          to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'))
$fn$;

create or replace function public.cerrar_mes(p_uid text, p_huella text)
returns jsonb language plpgsql security definer set search_path = '' as $fn$
declare
  c public.cierres := public.cierre_mio(p_uid);
  r jsonb;
  v_otra boolean;
begin
  perform pg_advisory_xact_lock(hashtextextended('cierre:' || c.church_id::text, 0));
  c := public.cierre_mio(p_uid);
  if c.estado <> 'preparando' then
    raise exception 'Alguien ya cerró este mes · Someone already closed this month'
      using errcode = '55000', detail = 'cierre_ya_cerrado';
  end if;

  r := public.cierre_calculo(p_uid);
  if r ->> 'huella' is distinct from p_huella then
    raise exception 'Las cifras cambiaron mientras lo revisabas · The figures changed while you were reviewing'
      using errcode = '40001', detail = 'cierre_cambio';
  end if;
  if jsonb_array_length(r -> 'faltan') > 0 then
    raise exception 'Falta algo antes de cerrar · Something is still missing'
      using errcode = '23514', detail = 'cierre_falta:' || (r -> 'faltan')::text;
  end if;

  v_otra := public.cierre_hay_otra_firma(c.church_id, auth.uid());
  perform set_config('tamio.cierre_por_rpc', 'on', true);
  update public.cierres set
    estado = case when v_otra then 'por_firmar' else 'cerrado' end,
    una_firma = not v_otra, resumen = r,
    cerrado_por = coalesce((select nombre from public.perfiles where id = auth.uid()), ''),
    cerrado_por_id = auth.uid(), cerrado_en = now(),
    firmado_por = null, firmado_por_id = null, firmado_en = null,
    devuelto_por = null, devuelto_en = null, devuelto_nota = null
  where uid = p_uid returning * into c;
  perform set_config('tamio.cierre_por_rpc', '', true);
  if c.una_firma then
    perform public.cierre_apuntar(c, 'mesUnaFirma', 'Mes cerrado con una sola firma:', 'Month closed with one signature:', null);
  elsif c.version > 1 then
    perform public.cierre_apuntar(c, 'mesVueltoACerrar', 'Mes vuelto a cerrar:', 'Month closed again:', null);
  else
    perform public.cierre_apuntar(c, 'mesCerrado', 'Mes cerrado:', 'Month closed:', null);
  end if;
  return to_jsonb(c);
end
$fn$;

create or replace function public.firmar_cierre(p_uid text)
returns jsonb language plpgsql security definer set search_path = '' as $fn$
declare
  c public.cierres := public.cierre_mio(p_uid);
begin
  perform pg_advisory_xact_lock(hashtextextended('cierre:' || c.church_id::text, 0));
  c := public.cierre_mio(p_uid);
  if c.estado <> 'por_firmar' then
    raise exception 'Este mes no espera firma · This month isn''t waiting for a signature'
      using errcode = '55000', detail = 'cierre_no_espera_firma';
  end if;
  perform set_config('tamio.cierre_por_rpc', 'on', true);
  if c.cerrado_por_id = auth.uid() then
    -- Se quedó sola y `cierre_sin_quien_firme` no lo vio: queda con una firma.
    if public.cierre_hay_otra_firma(c.church_id, auth.uid()) then
      raise exception 'Quien cerró no puede dar también la segunda firma · Whoever closed can''t also give the second signature'
        using errcode = '42501', detail = 'cierre_misma_persona';
    end if;
    update public.cierres set estado = 'cerrado', una_firma = true where uid = p_uid returning * into c;
  else
    update public.cierres set estado = 'cerrado', una_firma = false,
      firmado_por = coalesce((select nombre from public.perfiles where id = auth.uid()), ''),
      firmado_por_id = auth.uid(), firmado_en = now()
    where uid = p_uid returning * into c;
  end if;
  perform set_config('tamio.cierre_por_rpc', '', true);
  if c.una_firma then
    perform public.cierre_apuntar(c, 'mesUnaFirma', 'Mes cerrado con una sola firma:', 'Month closed with one signature:', null);
  else
    perform public.cierre_apuntar(c, 'mesFirmado', 'Segunda firma del cierre:', 'Second signature on the close:', null);
  end if;
  return to_jsonb(c);
end
$fn$;

-- Quien tenía que firmar lo devuelve con una nota: el mes se desbloquea y sigue
-- en la misma versión, porque nunca llegó a estar cerrado del todo. También lo
-- puede retirar quien lo cerró.
create or replace function public.devolver_cierre(p_uid text, p_nota text)
returns jsonb language plpgsql security definer set search_path = '' as $fn$
declare
  c public.cierres := public.cierre_mio(p_uid);
begin
  perform pg_advisory_xact_lock(hashtextextended('cierre:' || c.church_id::text, 0));
  c := public.cierre_mio(p_uid);
  if c.estado <> 'por_firmar' then
    raise exception 'Este mes no espera firma · This month isn''t waiting for a signature'
      using errcode = '55000', detail = 'cierre_no_espera_firma';
  end if;
  if coalesce(btrim(p_nota), '') = '' then
    raise exception 'Falta la nota · A note is required' using errcode = '23514', detail = 'cierre_falta_nota';
  end if;
  perform set_config('tamio.cierre_por_rpc', 'on', true);
  update public.cierres set estado = 'preparando', resumen = null, una_firma = false,
    cerrado_por = null, cerrado_por_id = null, cerrado_en = null,
    devuelto_por = coalesce((select nombre from public.perfiles where id = auth.uid()), ''),
    devuelto_en = now(), devuelto_nota = btrim(p_nota)
  where uid = p_uid returning * into c;
  perform set_config('tamio.cierre_por_rpc', '', true);
  perform public.cierre_apuntar(c, 'mesDevuelto', 'Cierre devuelto:', 'Close sent back:', p_nota);
  return to_jsonb(c);
end
$fn$;

-- La versión cerrada se queda entera, con su foto y sus firmas, y nace otra con
-- lo mismo escrito para no volver a teclearlo.
create or replace function public.reabrir_cierre(p_uid text, p_motivo text)
returns jsonb language plpgsql security definer set search_path = '' as $fn$
declare
  c public.cierres := public.cierre_mio(p_uid, true);
  nuevo public.cierres;
begin
  perform pg_advisory_xact_lock(hashtextextended('cierre:' || c.church_id::text, 0));
  c := public.cierre_mio(p_uid, true);
  if c.estado not in ('por_firmar', 'cerrado') then
    raise exception 'Este mes no está cerrado · This month isn''t closed'
      using errcode = '55000', detail = 'cierre_no_cerrado';
  end if;
  if coalesce(btrim(p_motivo), '') = '' then
    raise exception 'Falta el motivo · A reason is required' using errcode = '23514', detail = 'cierre_falta_motivo';
  end if;
  if exists (select 1 from public.cierres k where k.church_id = c.church_id and not k.deleted
               and k.estado in ('por_firmar', 'cerrado') and k.periodo > c.periodo) then
    raise exception 'Primero hay que reabrir los meses siguientes · Reopen the later months first'
      using errcode = '55000', detail = 'cierre_orden';
  end if;

  perform set_config('tamio.cierre_por_rpc', 'on', true);
  update public.cierres set estado = 'reabierto', reabierto_por_id = auth.uid(), reabierto_en = now(),
    reabierto_por = coalesce((select nombre from public.perfiles where id = auth.uid()), ''),
    reabierto_motivo = btrim(p_motivo)
  where uid = p_uid returning * into c;

  insert into public.cierres (uid, church_id, periodo, version, efectivo_contado, efectivo_contado_en, efectivo_desde,
                              efectivo_nota, cuentas_fuera, cuentas_fuera_nota, sin_explicar_motivo, nota)
  select c.church_id::text || ':' || c.periodo || ':' || (c.version + 1), c.church_id, c.periodo, c.version + 1,
         c.efectivo_contado, c.efectivo_contado_en, c.efectivo_desde, c.efectivo_nota, c.cuentas_fuera,
         c.cuentas_fuera_nota, c.sin_explicar_motivo, c.nota
  returning * into nuevo;
  insert into public.cierre_cuentas (uid, church_id, cierre_uid, cuenta_uid, desde, saldo_inicial, corte,
                                     saldo_final, sin_conciliar, previas)
  select nuevo.uid || ':' || cc.cuenta_uid, cc.church_id, nuevo.uid, cc.cuenta_uid, cc.desde, cc.saldo_inicial,
         cc.corte, cc.saldo_final, cc.sin_conciliar, cc.previas
  from public.cierre_cuentas cc where cc.cierre_uid = c.uid and not cc.deleted;
  perform set_config('tamio.cierre_por_rpc', '', true);
  perform public.cierre_apuntar(c, 'mesReabierto', 'Mes reabierto:', 'Month reopened:', p_motivo);
  return to_jsonb(nuevo);
end
$fn$;

-- **Empezar por otro mes** (C20d). Mientras no haya ninguno cerrado, el que se
-- eligió primero se puede cambiar. Se va lo escrito —los saldos, las fechas de
-- corte, el efectivo contado y las líneas «Del papel»— y se quedan todos los
-- movimientos, también los que se apuntaron con esas líneas.
create or replace function public.empezar_por_otro_mes(p_uid text)
returns void language plpgsql security definer set search_path = '' as $fn$
declare
  c public.cierres := public.cierre_mio(p_uid, true);
begin
  perform pg_advisory_xact_lock(hashtextextended('cierre:' || c.church_id::text, 0));
  c := public.cierre_mio(p_uid, true);
  if c.estado <> 'preparando' then
    raise exception 'Mes cerrado: hay que reabrirlo para cambiarlo · Month closed: reopen it to make changes'
      using errcode = '42501', detail = 'mes_cerrado:' || c.periodo;
  end if;
  if public.cerrado_hasta(c.church_id) is not null then
    raise exception 'Ya hay un mes cerrado antes: el siguiente es este · An earlier month is already closed: this one is next'
      using errcode = '55000', detail = 'cierre_orden';
  end if;
  update public.banco_movimientos
     set deleted = true, emparejado_tipo = null, emparejado_uid = null, emparejado_por = null
   where church_id = c.church_id and origen = 'papel' and not deleted;
  -- De verdad y no con lápida: el mismo mes puede volver a empezarse, con el
  -- mismo uid y en blanco. Las dos tablas no se guardan en ningún aparato.
  delete from public.cierre_cuentas where cierre_uid = c.uid;
  delete from public.cierres where uid = c.uid;
end
$fn$;

-- Para la secretaria, que no lee `cierres`: en Reportes solo ve si el mes está
-- cerrado, sin saldos ni notas.
create or replace function public.meses_cerrados()
returns table (periodo text, estado text, cerrado_en timestamptz)
language sql stable security definer set search_path = '' as $fn$
  select c.periodo, c.estado, coalesce(c.firmado_en, c.cerrado_en)
  from public.cierres c
  where c.church_id = public.mi_iglesia() and c.estado in ('por_firmar', 'cerrado') and not c.deleted
  order by c.periodo
$fn$;

-- **Quien iba a firmar pierde el acceso.** Si queda otra persona, le toca a
-- ella y aquí no pasa nada. Si no queda nadie, el mes no se puede quedar
-- esperando: se cierra con la firma que tiene, y el Registro lo cuenta.
--
-- El rol lo cambian las funciones del servidor (`invitar-usuario`,
-- `borrar-cuenta`), que no traen la sesión de quien lo pidió: `quien` sale vacío
-- y `sin_acceso` dice quién dejó de poder firmar.
create or replace function public.cierre_sin_quien_firme()
returns trigger language plpgsql security definer set search_path = '' as $fn$
declare
  c public.cierres;
begin
  if old.church_id is null or old.rol not in ('administrador', 'tesorero') then return null; end if;
  if tg_op = 'UPDATE' and new.church_id is not distinct from old.church_id
     and new.rol in ('administrador', 'tesorero') then return null; end if;
  -- Al borrar la iglesia entera se van también sus perfiles: no hay qué cerrar.
  if not exists (select 1 from public.iglesias i where i.id = old.church_id) then return null; end if;

  perform pg_advisory_xact_lock(hashtextextended('cierre:' || old.church_id::text, 0));
  for c in select * from public.cierres k
            where k.church_id = old.church_id and k.estado = 'por_firmar' and not k.deleted loop
    continue when public.cierre_hay_otra_firma(c.church_id, c.cerrado_por_id);
    perform set_config('tamio.cierre_por_rpc', 'on', true);
    update public.cierres set estado = 'cerrado', una_firma = true where uid = c.uid returning * into c;
    perform set_config('tamio.cierre_por_rpc', '', true);
    perform public.cierre_apuntar(c, 'mesUnaFirma', 'Mes cerrado con una sola firma:', 'Month closed with one signature:',
                                  null, jsonb_build_object('sin_acceso', coalesce(old.nombre, '')));
  end loop;
  return null;
end
$fn$;

drop trigger if exists z_cierre_sin_quien_firme on public.perfiles;
create trigger z_cierre_sin_quien_firme after update of rol, church_id or delete on public.perfiles
  for each row execute function public.cierre_sin_quien_firme();

-- ===========================================================================
-- 7 · Las líneas «Del papel»
-- ===========================================================================
--
-- El estado de cuenta trae a veces algo que el banco no manda a Tamio: casi
-- siempre una comisión. Sin poder escribirlo, la cuenta no cuadraría nunca.
--
-- La app crea el gasto como siempre y después llama a `apuntar_del_papel`, que
-- pone la línea ya emparejada con él. **Si el banco la manda después, las junta
-- `banco_emparejar`**, que la función `banco` ya llama al terminar de
-- sincronizar: no hay que volver a desplegarla.

alter table public.banco_movimientos alter column plaid_transaction_id drop not null;
alter table public.banco_movimientos add column if not exists origen text not null default 'banco';
-- El día que dice el papel. Manda sobre el del banco también después de
-- juntarlas: es el estado de cuenta en el que se contó.
alter table public.banco_movimientos add column if not exists fecha_papel date;

alter table public.banco_movimientos drop constraint if exists banco_movimientos_origen;
alter table public.banco_movimientos add constraint banco_movimientos_origen
  check (origen in ('banco', 'papel') and (origen = 'papel' or plaid_transaction_id is not null or deleted));

comment on column public.banco_movimientos.origen is
  'banco (la mandó Plaid) o papel (la escribió una persona con el estado de cuenta delante, por apuntar_del_papel).';

create or replace function public.banco_la_fecha_del_papel()
returns trigger language plpgsql set search_path = '' as $fn$
begin
  if new.fecha_papel is not null then new.fecha := new.fecha_papel; end if;
  return new;
end
$fn$;
drop trigger if exists a1_la_fecha_del_papel on public.banco_movimientos;
create trigger a1_la_fecha_del_papel before update on public.banco_movimientos
  for each row execute function public.banco_la_fecha_del_papel();

-- Quien concilia, o un error. Devuelve la iglesia.
create or replace function public.papel_mio()
returns uuid language plpgsql stable security definer set search_path = '' as $fn$
begin
  if coalesce(public.mi_rol(), '') not in ('administrador', 'tesorero') then
    raise exception 'Sin permiso para el banco · Not allowed' using errcode = '42501', detail = 'cierre_rol';
  end if;
  return public.mi_iglesia();
end
$fn$;

-- `p_uid` lo pone la app: repetir la llamada no crea otra línea. `p_monto` lleva
-- el signo de Tamio: un cargo, en negativo. `p_movimiento` es el apunte que lo
-- explica: uno recién creado, o uno que ya estaba y al banco le falta la línea
-- (C22c), que también puede ser un depósito (`p_tipo`).
create or replace function public.apuntar_del_papel(p_uid text, p_cuenta text, p_fecha date, p_monto bigint,
                                                    p_movimiento text, p_nombre text default '',
                                                    p_tipo text default 'movimiento')
returns jsonb language plpgsql security definer set search_path = '' as $fn$
declare
  v_church uuid := public.papel_mio();
  v_hasta  date;
  v_ya     text;
  m        public.banco_movimientos;
begin
  perform pg_advisory_xact_lock_shared(hashtextextended('cierre:' || v_church::text, 0));

  select * into m from public.banco_movimientos where uid = p_uid;
  if found then
    if m.church_id <> v_church or m.deleted then
      raise exception 'Esa línea ya no vale · That line is no longer valid' using errcode = '23505', detail = 'papel_uid';
    end if;
    return to_jsonb(m);
  end if;

  if not exists (select 1 from public.banco_cuentas b join public.banco_conexiones k on k.uid = b.conexion_uid
                 where b.uid = p_cuenta and b.church_id = v_church and not b.deleted and k.estado <> 'desconectada') then
    raise exception 'No existe esa cuenta del banco · No such bank account' using errcode = 'P0002', detail = 'papel_cuenta';
  end if;
  if coalesce(p_monto, 0) = 0 or p_fecha is null then
    raise exception 'Falta el importe o la fecha · Amount or date missing' using errcode = '23514', detail = 'papel_datos';
  end if;

  -- Un estado de cuenta que ya cuadró no admite otra línea.
  select max(coalesce(public.cierre_dia(z.corte), public.cierre_fin_de_mes(k.periodo))) into v_hasta
  from public.cierre_cuentas z join public.cierres k on k.uid = z.cierre_uid
  where z.cuenta_uid = p_cuenta and z.church_id = v_church and not z.deleted and not z.sin_conciliar
    and k.estado in ('por_firmar', 'cerrado') and not k.deleted;
  if p_fecha <= v_hasta then
    raise exception 'Esa cuenta está cerrada hasta el % · That account is closed through %', v_hasta, v_hasta
      using errcode = '42501', detail = 'mes_cerrado:' || to_char(v_hasta, 'YYYY-MM');
  end if;

  -- El banco sí la mandó y está sin apuntar: se empareja esa, no se escribe otra.
  select b.uid into v_ya from public.banco_movimientos b
   where b.church_id = v_church and b.cuenta_uid = p_cuenta and b.origen = 'banco' and b.monto = p_monto
     and not b.deleted and not b.pendiente and not b.ignorado and b.emparejado_uid is null
     and abs(b.fecha - p_fecha) <= 5
   order by abs(b.fecha - p_fecha), b.uid limit 1;
  if v_ya is not null then
    raise exception 'El banco ya mandó esa línea: está sin apuntar · The bank already sent that line: it''s unrecorded'
      using errcode = '23505', detail = 'linea_del_banco:' || v_ya;
  end if;

  if p_tipo not in ('movimiento', 'deposito') then
    raise exception 'Falta el importe o la fecha · Amount or date missing' using errcode = '23514', detail = 'papel_datos';
  end if;
  if not exists (select 1 from public.transactions t where p_tipo = 'movimiento' and t.uid = p_movimiento and t.church_id = v_church
                   and not t.deleted and round(t.monto)::bigint = abs(p_monto)
                 union all
                 select 1 from public.depositos_bancarios d where p_tipo = 'deposito' and d.uid = p_movimiento and d.church_id = v_church
                   and not d.deleted and round(d.monto)::bigint = p_monto) then
    raise exception 'El movimiento no existe o no es de ese importe · No such record for that amount'
      using errcode = '23503', detail = 'papel_movimiento';
  end if;

  -- Que el sentido sea el mismo lo mira `banco_pareja_valida`.
  insert into public.banco_movimientos (uid, church_id, cuenta_uid, plaid_transaction_id, origen, fecha, fecha_papel,
                                        monto, moneda, nombre, emparejado_tipo, emparejado_uid, emparejado_por)
  select p_uid, v_church, p_cuenta, null, 'papel', p_fecha, p_fecha, p_monto, coalesce(nullif(i.moneda, ''), 'USD'),
         coalesce(btrim(p_nombre), ''), p_tipo, p_movimiento,
         coalesce((select nombre from public.perfiles where id = auth.uid()), '')
  from public.iglesias i where i.id = v_church
  returning * into m;
  return to_jsonb(m);
end
$fn$;

-- Se escribió mal. Quita la línea y suelta el gasto, que se borra como otro
-- cualquiera. Una que el banco ya confirmó no se quita.
create or replace function public.quitar_del_papel(p_uid text)
returns void language plpgsql security definer set search_path = '' as $fn$
declare
  v_church uuid := public.papel_mio();
begin
  update public.banco_movimientos
     set deleted = true, emparejado_tipo = null, emparejado_uid = null, emparejado_por = null
   where uid = p_uid and church_id = v_church and origen = 'papel';
  if not found then
    raise exception 'Esa línea no es del papel · That line isn''t from paper' using errcode = 'P0002', detail = 'papel_no_es';
  end if;
end
$fn$;

-- **Se queda la fila del papel** y toma el id de Plaid: su uid ya puede estar en
-- la foto de un mes cerrado, y su pareja ya está hecha. La del banco queda con
-- lápida y sin id, así que lo próximo que mande Plaid cae en la del papel.
--
-- Solo una línea que llegó DESPUÉS de escribir el papel. Una que ya estaba y se
-- quedó suelta es otra cosa que cobró lo mismo.
create or replace function public.banco_juntar_papel(p_church uuid)
returns integer language plpgsql security definer set search_path = '' as $fn$
declare
  p public.banco_movimientos;
  b public.banco_movimientos;
  n integer := 0;
begin
  for p in select * from public.banco_movimientos
            where church_id = p_church and origen = 'papel' and not deleted
            order by fecha, created_at, uid loop
    select * into b from public.banco_movimientos m
     where m.church_id = p_church and m.cuenta_uid = p.cuenta_uid and m.origen = 'banco' and m.monto = p.monto
       and not m.deleted and not m.pendiente and not m.ignorado and m.emparejado_uid is null
       and abs(m.fecha - p.fecha) <= 5 and m.created_at >= p.created_at
     order by abs(m.fecha - p.fecha), m.fecha, m.uid limit 1;
    continue when not found;

    update public.banco_movimientos set deleted = true, plaid_transaction_id = null where uid = b.uid;
    update public.banco_movimientos
       set plaid_transaction_id = b.plaid_transaction_id, origen = 'banco', nombre = b.nombre, comercio = b.comercio,
           categoria = b.categoria, categoria_detalle = b.categoria_detalle, logo_url = b.logo_url
     where uid = p.uid;
    n := n + 1;
  end loop;
  return n;
end
$fn$;

-- La de `20261223c`, con el paso 0.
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
  -- ── Paso 0 · lo que ya se había escrito del papel ──
  -- Antes que nada: la línea del banco es la misma, no una por apuntar.
  perform public.banco_juntar_papel(p_church);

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

-- ===========================================================================
-- 8 · El banco cambió algo en un mes cerrado (C15)
-- ===========================================================================
--
-- Las cifras del cierre no se tocan. Se compara lo que hay hoy con la foto, y
-- con lo último que alguien dejó anotado: si el banco vuelve a cambiar la misma
-- línea, vuelve a avisar.

create or replace function public.cierre_cambios(c public.cierres)
returns jsonb language sql stable security definer set search_path = '' as $fn$
  with cuentas as (
    select q ->> 'cuenta' as uid, (q ->> 'desde')::date as desde, (q ->> 'hasta')::date as hasta, q -> 'lineas' as lineas
    from jsonb_array_elements(c.resumen -> 'cuentas') q where not (q ->> 'sin_conciliar')::boolean
  ),
  vistas as (   -- la última vez que se anotó cada línea
    select distinct on (x ->> 'linea') x ->> 'linea' as uid, x ->> 'cuenta' as cuenta, (x ->> 'ahora')::bigint as monto
    from jsonb_array_elements(c.cambios_anotados) with ordinality a(v, n), jsonb_array_elements(a.v -> 'cambios') x
    order by x ->> 'linea', a.n desc
  ),
  antes as (
    select q.uid as cuenta, z.key as uid, z.value::bigint as monto
    from cuentas q, jsonb_each_text(q.lineas) z
    where not exists (select 1 from vistas v where v.uid = z.key)
    union all
    select v.cuenta, v.uid, v.monto from vistas v join cuentas q on q.uid = v.cuenta
    where v.monto is not null and (q.lineas ? v.uid or not public.linea_en_cierre(c.church_id, v.uid))
  ),
  -- Una línea de la foto a la que el banco le movió la fecha sigue siendo suya. Una que llegó
  -- después y se contó en un mes siguiente ya cerrado es de ese mes, no un cambio en este.
  ahora as (
    select m.cuenta_uid as cuenta, m.uid, m.monto
    from public.banco_movimientos m join cuentas q on q.uid = m.cuenta_uid
    where m.church_id = c.church_id and not m.deleted and not m.pendiente
      and (q.lineas ? m.uid
           or (m.fecha between q.desde and q.hasta and not public.linea_en_cierre(c.church_id, m.uid)))
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'linea', coalesce(a.uid, h.uid), 'cuenta', coalesce(a.cuenta, h.cuenta), 'antes', a.monto, 'ahora', h.monto,
           'nombre', coalesce(nullif(m.comercio, ''), m.nombre, ''), 'dia', m.fecha)
           order by m.fecha, coalesce(a.uid, h.uid)), '[]'::jsonb)
  from antes a full join ahora h on h.uid = a.uid
  left join public.banco_movimientos m on m.uid = coalesce(a.uid, h.uid)
  where a.monto is distinct from h.monto
$fn$;

-- Los meses cerrados de MI iglesia con algo sin anotar. Vacío casi siempre.
create or replace function public.cierres_con_cambios()
returns table (uid text, periodo text, cambios jsonb, huella text)
language sql stable security definer set search_path = '' as $fn$
  select k.uid, k.periodo, x.cambios, md5(x.cambios::text)
  from public.cierres k cross join lateral (select public.cierre_cambios(k) as cambios) x
  where k.church_id = public.mi_iglesia() and public.mi_rol() in ('administrador', 'tesorero')
    and k.estado in ('por_firmar', 'cerrado') and not k.deleted and x.cambios <> '[]'::jsonb
  order by k.periodo
$fn$;

-- «Dejar anotado». Con la huella, como `cerrar_mes`: se anota lo que se vio.
create or replace function public.anotar_cambios(p_uid text, p_huella text)
returns jsonb language plpgsql security definer set search_path = '' as $fn$
declare
  c public.cierres := public.cierre_mio(p_uid);
  v jsonb;
begin
  perform pg_advisory_xact_lock(hashtextextended('cierre:' || c.church_id::text, 0));
  c := public.cierre_mio(p_uid);
  if c.estado not in ('por_firmar', 'cerrado') then
    raise exception 'Este mes no está cerrado · This month isn''t closed'
      using errcode = '55000', detail = 'cierre_no_cerrado';
  end if;
  v := public.cierre_cambios(c);
  if v = '[]'::jsonb then return to_jsonb(c); end if;
  if md5(v::text) is distinct from p_huella then
    raise exception 'El banco cambió algo más mientras lo mirabas · The bank changed something else meanwhile'
      using errcode = '40001', detail = 'cierre_cambio';
  end if;
  perform set_config('tamio.cierre_por_rpc', 'on', true);
  update public.cierres set cambios_anotados = cambios_anotados || jsonb_build_object(
      'en', now(), 'por', coalesce((select nombre from public.perfiles where id = auth.uid()), ''), 'cambios', v)
  where uid = p_uid returning * into c;
  perform set_config('tamio.cierre_por_rpc', '', true);
  return to_jsonb(c);
end
$fn$;

-- ===========================================================================
-- 9 · Quién puede llamar a qué
-- ===========================================================================
--
-- **De PUBLIC también**: una función nace con `EXECUTE` para todos, y quitarlo
-- solo a `anon` y `authenticated` no hace nada (8-sep).

revoke all on function
  public.cerrado_hasta(uuid), public.va_en_un_corte(uuid, text), public.linea_en_cierre(uuid, text), public.apunte_en_cierre(uuid, text, text),
  public.huella_en_cierre(text, jsonb, date), public.frenar_mes_cerrado(), public.cierre_solo_se_prepara_abierto(),
  public.cierre_calculo(text), public.cierre_mio(text, boolean), public.cierre_hay_otra_firma(uuid, uuid),
  public.cierre_apuntar(public.cierres, text, text, text, text, jsonb), public.cierre_caja_neta(uuid, date, date),
  public.cierre_sin_quien_firme(), public.banco_la_fecha_del_papel(), public.papel_mio(),
  public.apuntar_del_papel(text, text, date, bigint, text, text, text), public.quitar_del_papel(text),
  public.banco_juntar_papel(uuid), public.banco_emparejar(uuid),
  public.cierre_cambios(public.cierres), public.cierres_con_cambios(), public.anotar_cambios(text, text),
  public.cierre_ver(text), public.cerrar_mes(text, text), public.firmar_cierre(text),
  public.devolver_cierre(text, text), public.reabrir_cierre(text, text), public.meses_cerrados(),
  public.empezar_por_otro_mes(text)
from public, anon, authenticated;

grant execute on function
  public.cierre_ver(text), public.cerrar_mes(text, text), public.firmar_cierre(text),
  public.devolver_cierre(text, text), public.reabrir_cierre(text, text), public.meses_cerrados(), public.empezar_por_otro_mes(text),
  public.apuntar_del_papel(text, text, date, bigint, text, text, text), public.quitar_del_papel(text),
  public.cierres_con_cambios(), public.anotar_cambios(text, text)
to authenticated;

-- La función `banco`, al terminar de sincronizar.
grant execute on function public.banco_emparejar(uuid) to service_role;
