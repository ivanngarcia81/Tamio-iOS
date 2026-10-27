-- **El historial de cada movimiento: quién lo creó, lo cambió, lo aprobó o lo
-- dio de baja, y qué cambió** · 26-oct-2026.
--
-- La ficha de un movimiento tenía una tarjeta «Rastro de auditoría» que salía
-- vacía SIEMPRE (foto de Iván, 26-oct): `Movimiento.auditoria` se armaba en
-- memoria al crear el movimiento y no tenía dónde guardarse. Desde `41e150b`
-- la ficha enseña lo que sí se guarda (quién lo registró, el corte, el
-- depósito, el banco), pero las EDICIONES no quedaban en ningún sitio: quién
-- cambió el importe de 450 a 500 no lo podía decir nadie.
--
-- **Lo apunta la base, no las apps.** `transactions` la escriben el iPhone, el
-- iPad, el Mac, el web y las versiones ya publicadas de todos, y ninguna de
-- las viejas sabría apuntar. Un disparador ve TODAS las escrituras, sea quien
-- sea el que escribe, y la tabla no tiene políticas de escritura: nadie puede
-- añadir, cambiar ni borrar una línea a mano. Es un rastro que no se falsea.
--
-- **Tabla nueva, no `registro`.** El Registro también es una bitácora, pero
-- las apps publicadas convierten un `tipo` que no conocen en una nota
-- (`TipoSuceso(clave:)`), así que un `movEditado` nuevo les saldría como una
-- nota vacía. Esta tabla no la conoce ninguna versión vieja: no les cambia
-- nada.
--
-- **Nunca frena la escritura.** Si apuntar falla, el movimiento se guarda igual
-- y queda un aviso en el log de Postgres: el movimiento es lo importante y el
-- apunte es su sombra (lo mismo que dice el web de `registrar`).

create table if not exists public.transaction_historial (
  uid        uuid primary key default gen_random_uuid(),
  church_id  uuid not null references public.iglesias(id) on delete cascade,
  tx_uid     text not null,
  -- creado · editado · aprobado · devuelto · pendiente · comprobante ·
  -- eliminado · restaurado
  accion     text not null,
  -- Solo en `editado` y `comprobante`: {"campo": [antes, después]}. Los
  -- valores van como se guardan (importe en céntimos, categoría por su
  -- clave): los traduce quien los enseña, en su idioma.
  cambios    jsonb not null default '{}'::jsonb,
  -- El nombre de `perfiles` de quien escribió. Null si escribió el servidor
  -- (el banco, el panel de administración).
  quien      text,
  quien_id   uuid,
  -- Cuándo pasó. Se llama así porque es el cursor de la bajada, como en las
  -- demás tablas que sincronizan.
  updated_at timestamptz not null default clock_timestamp()
);

create index if not exists idx_tx_historial_church on public.transaction_historial (church_id, updated_at);
create index if not exists idx_tx_historial_tx on public.transaction_historial (tx_uid);

alter table public.transaction_historial enable row level security;
-- Solo se lee, y lo lee la misma gente que lee los movimientos (`tx_select`).
revoke all on public.transaction_historial from anon, authenticated;
grant select on public.transaction_historial to authenticated;
drop policy if exists "tx_historial_select" on public.transaction_historial;
create policy "tx_historial_select" on public.transaction_historial for select
  using (church_id = (select perfiles.church_id from public.perfiles where perfiles.id = auth.uid()));

-- **Qué cuenta como cambio.** Las apps suben la fila ENTERA en cada guardado,
-- así que comparar a pelo apuntaría como «editado» lo que solo cambió de
-- forma: '' por null, «Cash» por «Efectivo» (el método se guarda en el idioma
-- de quien lo capturó), o la fecha de un movimiento del web («2026-10-25») que
-- el iPhone vuelve a subir con hora.
create or replace function public._historial_texto(v text)
returns text language sql immutable set search_path = '' as $$
  select nullif(btrim(v), '')
$$;

create or replace function public._historial_metodo(v text)
returns text language sql immutable set search_path = '' as $$
  select regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(
           lower(nullif(btrim(v), '')),
           '^cash', 'efectivo'), '^transfer(encia)?', 'transferencia'),
           '^(check|cheque)', 'cheque'), '^(card|tarjeta)', 'tarjeta'),
           '^direct debit', 'domiciliado')
$$;

create or replace function public._historial_misma_fecha(a text, b text)
returns boolean language plpgsql immutable set search_path = '' as $$
begin
  if a is not distinct from b then return true; end if;
  if a is null or b is null then return false; end if;
  -- Solo día en alguno de los dos: se compara el día.
  if length(btrim(a)) <= 10 or length(btrim(b)) <= 10 then
    return left(btrim(a), 10) = left(btrim(b), 10);
  end if;
  return abs(extract(epoch from (a::timestamptz - b::timestamptz))) < 60;
exception when others then
  return a = b;
end;
$$;

-- La persona de un ingreso como se enseña: el nombre de la ficha o, sin
-- ficha, el que se escribió suelto.
create or replace function public._historial_persona(p_church uuid, p_member text, p_suelto text)
returns text language sql stable set search_path = '' as $$
  select coalesce(
    (select nullif(btrim(m.nombre), '') from public.members m
      where m.church_id = p_church and m.uid = p_member limit 1),
    nullif(btrim(p_suelto), ''),
    nullif(btrim(p_member), ''))
$$;

create or replace function public.tx_apuntar_historial()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_quien_id uuid := auth.uid();
  v_quien    text;
  c          jsonb := '{}'::jsonb;
  pa         text;
  pn         text;
begin
  begin
    if v_quien_id is not null then
      select nullif(btrim(p.nombre), '') into v_quien from public.perfiles p where p.id = v_quien_id;
    end if;

    if tg_op = 'INSERT' then
      insert into public.transaction_historial (church_id, tx_uid, accion, quien, quien_id)
      values (new.church_id, new.uid, 'creado',
              coalesce(v_quien, nullif(btrim(new.registrado_por), '')), v_quien_id);
      return null;
    end if;

    -- Lo que no es una edición de los datos va en su propia línea.
    if new.deleted is distinct from old.deleted then
      insert into public.transaction_historial (church_id, tx_uid, accion, quien, quien_id)
      values (new.church_id, new.uid,
              case when new.deleted then 'eliminado' else 'restaurado' end, v_quien, v_quien_id);
    end if;

    if new.estado is distinct from old.estado and new.estado in ('aprobado', 'rechazado', 'pendiente') then
      insert into public.transaction_historial (church_id, tx_uid, accion, quien, quien_id)
      values (new.church_id, new.uid,
              case new.estado when 'aprobado' then 'aprobado'
                              when 'rechazado' then 'devuelto'
                              else 'pendiente' end, v_quien, v_quien_id);
    end if;

    if public._historial_texto(new.comprobante_path) is distinct from public._historial_texto(old.comprobante_path) then
      insert into public.transaction_historial (church_id, tx_uid, accion, cambios, quien, quien_id)
      values (new.church_id, new.uid, 'comprobante',
              jsonb_build_object('comprobante', jsonb_build_array(
                regexp_replace(public._historial_texto(old.comprobante_path), '^.*/', ''),
                regexp_replace(public._historial_texto(new.comprobante_path), '^.*/', ''))),
              v_quien, v_quien_id);
    end if;

    -- Los datos del movimiento.
    if round(coalesce(new.monto, 0)::numeric) is distinct from round(coalesce(old.monto, 0)::numeric) then
      c := c || jsonb_build_object('monto', jsonb_build_array(round(old.monto::numeric), round(new.monto::numeric)));
    end if;
    if new.tipo is distinct from old.tipo then
      c := c || jsonb_build_object('tipo', jsonb_build_array(old.tipo, new.tipo));
    end if;
    if public._historial_texto(new.categoria) is distinct from public._historial_texto(old.categoria) then
      c := c || jsonb_build_object('categoria', jsonb_build_array(public._historial_texto(old.categoria), public._historial_texto(new.categoria)));
    end if;
    if public._historial_texto(new.subcategoria) is distinct from public._historial_texto(old.subcategoria) then
      c := c || jsonb_build_object('subcategoria', jsonb_build_array(public._historial_texto(old.subcategoria), public._historial_texto(new.subcategoria)));
    end if;
    if not public._historial_misma_fecha(new.fecha, old.fecha) then
      c := c || jsonb_build_object('fecha', jsonb_build_array(old.fecha, new.fecha));
    end if;
    if public._historial_metodo(new.metodo_pago) is distinct from public._historial_metodo(old.metodo_pago) then
      c := c || jsonb_build_object('metodo', jsonb_build_array(public._historial_texto(old.metodo_pago), public._historial_texto(new.metodo_pago)));
    end if;
    if new.member_uid is distinct from old.member_uid
       or public._historial_texto(new.aportante_nombre) is distinct from public._historial_texto(old.aportante_nombre) then
      pa := public._historial_persona(old.church_id, old.member_uid, old.aportante_nombre);
      pn := public._historial_persona(new.church_id, new.member_uid, new.aportante_nombre);
      if pa is distinct from pn then
        c := c || jsonb_build_object('persona', jsonb_build_array(pa, pn));
      end if;
    end if;
    if public._historial_texto(new.beneficiario) is distinct from public._historial_texto(old.beneficiario) then
      c := c || jsonb_build_object('beneficiario', jsonb_build_array(public._historial_texto(old.beneficiario), public._historial_texto(new.beneficiario)));
    end if;
    if public._historial_texto(new.beneficiario_rfc) is distinct from public._historial_texto(old.beneficiario_rfc) then
      c := c || jsonb_build_object('rfc', jsonb_build_array(public._historial_texto(old.beneficiario_rfc), public._historial_texto(new.beneficiario_rfc)));
    end if;
    if public._historial_texto(new.concepto) is distinct from public._historial_texto(old.concepto) then
      c := c || jsonb_build_object('concepto', jsonb_build_array(public._historial_texto(old.concepto), public._historial_texto(new.concepto)));
    end if;
    if public._historial_texto(new.detalle) is distinct from public._historial_texto(old.detalle) then
      c := c || jsonb_build_object('detalle', jsonb_build_array(public._historial_texto(old.detalle), public._historial_texto(new.detalle)));
    end if;
    if public._historial_texto(new.notas) is distinct from public._historial_texto(old.notas) then
      c := c || jsonb_build_object('notas', jsonb_build_array(public._historial_texto(old.notas), public._historial_texto(new.notas)));
    end if;

    if c <> '{}'::jsonb then
      insert into public.transaction_historial (church_id, tx_uid, accion, cambios, quien, quien_id)
      values (new.church_id, new.uid, 'editado', c, v_quien, v_quien_id);
    end if;
  exception when others then
    raise warning 'tx_apuntar_historial: % (%), movimiento %', sqlerrm, sqlstate, new.uid;
  end;
  return null;
end;
$$;

revoke execute on function public.tx_apuntar_historial() from public, anon, authenticated;

drop trigger if exists z_historial on public.transactions;
create trigger z_historial
  after insert or update on public.transactions
  for each row execute function public.tx_apuntar_historial();
