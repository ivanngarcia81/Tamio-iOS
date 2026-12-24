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
  efectivo_contado    bigint,
  efectivo_nota       text not null default '',
  -- El saldo de las cuentas que no están conectadas al banco (C7, C21).
  cuentas_fuera       bigint not null default 0,
  cuentas_fuera_nota  text not null default '',
  sin_explicar_motivo text not null default '',
  nota                text not null default '',

  -- De aquí para abajo, solo el servidor.
  estado              text not null default 'preparando',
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

grant insert (uid, church_id, periodo, version, efectivo_contado, efectivo_nota, cuentas_fuera,
              cuentas_fuera_nota, sin_explicar_motivo, nota),
      update (uid, church_id, periodo, version, efectivo_contado, efectivo_nota, cuentas_fuera,
              cuentas_fuera_nota, sin_explicar_motivo, nota)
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

-- La línea del banco, ¿entra en un estado de cuenta ya cerrado?
create or replace function public.linea_en_cierre(p_cuenta text, p_fecha date)
returns boolean language sql stable security definer set search_path = '' as $fn$
  select exists (
    select 1 from public.cierre_cuentas cc
    join public.cierres c on c.uid = cc.cierre_uid
    where cc.cuenta_uid = p_cuenta and not cc.deleted and not cc.sin_conciliar
      and c.estado in ('por_firmar', 'cerrado') and not c.deleted
      and p_fecha <= coalesce(public.cierre_dia(cc.corte), public.cierre_fin_de_mes(c.periodo)))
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

-- Un apunte de Tamio, ¿es la pareja o la comisión de una línea ya cerrada? Un
-- gasto del 1 de noviembre que el banco cobró el 31 de octubre explica octubre
-- aunque su fecha sea de noviembre.
create or replace function public.apunte_en_cierre(p_church uuid, p_tipo text, p_uid text)
returns boolean language sql stable security definer set search_path = '' as $fn$
  select exists (
    select 1 from public.banco_movimientos m
    where m.church_id = p_church and not m.deleted
      and ((m.emparejado_tipo = p_tipo and m.emparejado_uid = p_uid)
           or (p_tipo = 'movimiento' and m.comision_uid = p_uid))
      and public.linea_en_cierre(m.cuenta_uid, m.fecha))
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

    -- Solo la pareja: es lo único que la app escribe aquí.
    when 'banco_movimientos' then
      if not public.linea_en_cierre(f ->> 'cuenta_uid', (f ->> 'fecha')::date) then return null; end if;
      cols := array['emparejado_tipo', 'emparejado_uid', 'comision_uid', 'ignorado'];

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
  if v_rol is distinct from 'authenticated'
     or coalesce(current_setting('tamio.cierre_por_rpc', true), '') = 'on' then
    return new;
  end if;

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
    -- Una versión nueva la crea `reabrir_cierre`; la app solo empieza la 1.
    if new.version <> 1 then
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
--     saldo final + lo apuntado que el banco no había visto = saldo en libros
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
  lineas as (
    select m.*, e.hasta, m.fecha between e.desde and e.hasta as dentro
    from public.banco_movimientos m join escrito e on e.uid = m.cuenta_uid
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
    select e.uid as cuenta, r.tipo, r.uid, r.dia, r.monto, r.quien, r.folio, r.metodo,
           case when r.tipo = 'deposito' then 'deposito' when r.monto < 0 then 'gasto' else 'ingreso' end as clase
    from repartidos r join escrito e on e.uid = r.cuenta
    where r.dia <= v_fin and (r.visto is null or r.visto > e.hasta)
      and (r.dia >= e.inicio or r.con_pareja or e.previas ? (r.tipo || ':' || r.uid))
      -- Lo cobrado en mano y todavía sin depositar ese día es de la caja.
      and not (r.clave = 'mano' and r.visto > v_fin)
    union all
    -- El banco lo vio en el mes y en Tamio lleva fecha posterior.
    select e.uid, r.tipo, r.uid, r.dia, -r.monto, r.quien, r.folio, r.metodo, 'adelantado'
    from repartidos r join escrito e on e.uid = r.cuenta
    where r.dia > v_fin and r.visto <= e.hasta
    union all
    -- El pago de la tarjeta que salió de cheques y aún no entró en la tarjeta.
    select l2.cuenta_uid, 'linea', l2.uid, l2.fecha, l2.monto, l2.nombre, '', '', 'entre_cuentas'
    from lineas l2 join lineas l1 on l2.emparejado_tipo = 'linea' and l1.uid = l2.emparejado_uid
    where l1.fecha <= l1.hasta and l2.fecha > l2.hasta
  ),
  -- Una pareja que no suma lo mismo y no lo explica una comisión.
  cojas as (
    select l.cuenta_uid, l.uid, a.monto - l.monto - coalesce(round(f.monto), 0)::bigint as resto
    from lineas l
    join apuntes a on a.tipo = l.emparejado_tipo and a.uid = l.emparejado_uid
    left join public.transactions f on f.uid = l.comision_uid and not f.deleted
    where l.dentro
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
           'sin_explicar', k.cuantas, 'sin_explicar_total', k.total,
           'sin_historia', coalesce(e.historia_desde > e.desde, false),
           'trayendo', e.historial = 'trayendo', 'pide_login', e.conexion = 'pide_login',
           'partidas', case when e.sin_conciliar then '[]'::jsonb else p.lista end,
           'saldo_libros', e.saldo_final + case when e.sin_conciliar then 0 else p.total end,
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
             'dias', v_fin - q.dia) order by q.dia, q.uid), '[]'::jsonb) as lista
    from partidas q where q.cuenta = e.uid) p
  cross join lateral (
    select count(*) as cuantas, coalesce(sum(z.resto), 0)::bigint as total
    from cojas z where z.cuenta_uid = e.uid and z.resto <> 0) k;
  v_cuentas := coalesce(v_cuentas, '[]'::jsonb);

  -- ── El efectivo y los cheques por depositar ──────────────────────────────
  --
  -- Se encadena con lo CONTADO en el cierre anterior. El primer cierre no tiene
  -- con qué compararse: vale lo que se cuente.
  if previo.uid is not null then
    with mano as (
      select public.cierre_dia(t.fecha) as dia,
             (case when t.tipo = 'gasto' then -1 else 1 end) * round(t.monto)::bigint as monto,
             (select min(m.fecha) from public.banco_movimientos m
               where m.church_id = c.church_id and not m.deleted
                 and ((m.emparejado_tipo = 'movimiento' and m.emparejado_uid = t.uid) or m.comision_uid = t.uid)) as visto
      from public.transactions t
      where t.church_id = c.church_id and not t.deleted and t.tipo in ('ingreso', 'gasto')
        and coalesce(nullif(t.estado, ''), 'aprobado') = 'aprobado'
        and (public.banco_metodo_clave(t.metodo_pago) = 'efectivo'
             or (t.tipo = 'ingreso' and public.banco_metodo_clave(t.metodo_pago) = 'cheque')
             or public.va_en_un_corte(t.church_id, t.uid))
    )
    select previo.efectivo_contado
         -- Lo que entró o salió de la mano en el mes y no pasó suelto por el banco.
         + coalesce(sum(monto) filter (where dia > public.cierre_fin_de_mes(previo.periodo) and dia <= v_fin
                                         and (visto is null or visto > v_fin)), 0)
         -- Lo que estaba en la mano y el banco lo vio suelto este mes.
         - coalesce(sum(monto) filter (where dia <= public.cierre_fin_de_mes(previo.periodo)
                                         and visto > public.cierre_fin_de_mes(previo.periodo) and visto <= v_fin), 0)
         - (select coalesce(sum(round(d.monto)), 0)::bigint from public.depositos_bancarios d
             where d.church_id = c.church_id and not d.deleted
               and public.cierre_dia(d.fecha) > public.cierre_fin_de_mes(previo.periodo)
               and public.cierre_dia(d.fecha) <= v_fin)
      into v_esperado
    from mano;
  end if;
  v_caja := jsonb_build_object('esperado', v_esperado, 'contado', c.efectivo_contado,
                               'diferencia', c.efectivo_contado - v_esperado);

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
  v_total := v_total + coalesce(c.efectivo_contado, 0) + c.cuentas_fuera;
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
      if (x ->> 'trayendo')::boolean or (x ->> 'sin_historia')::boolean then
        v_faltan := v_faltan || jsonb_build_object('falta', 'historial', 'cuenta', x -> 'cuenta');
      end if;
      if (x ->> 'diferencia')::bigint <> 0 then
        v_faltan := v_faltan || jsonb_build_object('falta', 'diferencia', 'cuenta', x -> 'cuenta', 'monto', x -> 'diferencia');
      end if;
      if (x ->> 'sin_apuntar')::int > 0 then
        v_faltan := v_faltan || jsonb_build_object('falta', 'sin_apuntar', 'cuenta', x -> 'cuenta', 'cuantos', x -> 'sin_apuntar');
      end if;
      if (x ->> 'sin_explicar')::int > 0 then
        v_faltan := v_faltan || jsonb_build_object('falta', 'pareja', 'cuenta', x -> 'cuenta', 'cuantos', x -> 'sin_explicar');
      end if;
    end if;
  end loop;

  if c.efectivo_contado is null then
    v_faltan := v_faltan || jsonb_build_object('falta', 'efectivo');
  elsif c.efectivo_contado is distinct from coalesce(v_esperado, c.efectivo_contado) and btrim(c.efectivo_nota) = '' then
    v_faltan := v_faltan || jsonb_build_object('falta', 'efectivo_nota', 'monto', c.efectivo_contado - v_esperado);
  end if;
  if v_sin <> v_sin_prev and btrim(c.sin_explicar_motivo) = '' then
    v_faltan := v_faltan || jsonb_build_object('falta', 'motivo', 'monto', v_sin - v_sin_prev);
  end if;

  -- ── Lo que solo avisa ────────────────────────────────────────────────────
  select coalesce(jsonb_agg(jsonb_build_object('aviso', q.aviso, 'cuantos', q.cuantos)), '[]'::jsonb) into v_avisos
  from (
    select 'sin_comprobante' as aviso, count(*) as cuantos from public.transactions t
     where t.church_id = c.church_id and not t.deleted and t.tipo = 'gasto' and coalesce(t.comprobante_path, '') = ''
       and coalesce(nullif(t.estado, ''), 'aprobado') = 'aprobado' and public.cierre_dia(t.fecha) between v_ini and v_fin
    union all
    select 'corte_sin_depositar', count(*) from public.cortes k
     where k.church_id = c.church_id and not k.deleted and coalesce(k.estado, '') <> 'depositado'
       and public.cierre_dia(k.fecha) <= v_fin
    union all
    select 'corte_sin_firma', count(*) from public.cortes k
     where k.church_id = c.church_id and not k.deleted and k.doble_firma_pedida and coalesce(btrim(k.segunda_firma), '') = ''
       and public.cierre_dia(k.fecha) between v_ini and v_fin
    union all
    select 'partida_vieja', count(*) from jsonb_array_elements(v_cuentas) q, jsonb_array_elements(q -> 'partidas') p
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
create or replace function public.cierre_apuntar(c public.cierres, p_tipo text, p_es text, p_en text, p_nota text)
returns void language sql security definer set search_path = '' as $fn$
  insert into public.registro (uid, church_id, tipo, area, datos, cuerpo, quien, creado_en)
  values (gen_random_uuid()::text, c.church_id, p_tipo, 'tesoreria',
          jsonb_build_object('periodo', c.periodo, 'version', c.version::text, 'nota', coalesce(p_nota, ''))::text,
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
  perform public.cierre_apuntar(c, 'mesCerrado', 'Mes cerrado:', 'Month closed:', null);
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
    -- Se quedó sola: la otra persona ya no está. Queda con una firma y lo dice.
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
  perform public.cierre_apuntar(c, 'mesFirmado', 'Segunda firma del cierre:', 'Second signature on the close:', null);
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

  insert into public.cierres (uid, church_id, periodo, version, efectivo_contado, efectivo_nota, cuentas_fuera,
                              cuentas_fuera_nota, sin_explicar_motivo, nota)
  select c.church_id::text || ':' || c.periodo || ':' || (c.version + 1), c.church_id, c.periodo, c.version + 1,
         c.efectivo_contado, c.efectivo_nota, c.cuentas_fuera, c.cuentas_fuera_nota, c.sin_explicar_motivo, c.nota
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

-- ===========================================================================
-- 7 · Quién puede llamar a qué
-- ===========================================================================
--
-- **De PUBLIC también**: una función nace con `EXECUTE` para todos, y quitarlo
-- solo a `anon` y `authenticated` no hace nada (8-sep).

revoke all on function
  public.cerrado_hasta(uuid), public.va_en_un_corte(uuid, text), public.linea_en_cierre(text, date), public.apunte_en_cierre(uuid, text, text),
  public.huella_en_cierre(text, jsonb, date), public.frenar_mes_cerrado(), public.cierre_solo_se_prepara_abierto(),
  public.cierre_calculo(text), public.cierre_mio(text, boolean), public.cierre_hay_otra_firma(uuid, uuid),
  public.cierre_apuntar(public.cierres, text, text, text, text),
  public.cierre_ver(text), public.cerrar_mes(text, text), public.firmar_cierre(text),
  public.devolver_cierre(text, text), public.reabrir_cierre(text, text), public.meses_cerrados()
from public, anon, authenticated;

grant execute on function
  public.cierre_ver(text), public.cerrar_mes(text, text), public.firmar_cierre(text),
  public.devolver_cierre(text, text), public.reabrir_cierre(text, text), public.meses_cerrados()
to authenticated;
