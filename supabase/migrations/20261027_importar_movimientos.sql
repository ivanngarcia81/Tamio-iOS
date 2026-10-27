-- **Importar movimientos desde un CSV: la marca de cada importación y cómo se
-- deshace** · 27-oct-2026. Plan en `docs/PLAN-IMPORTAR-MOVIMIENTOS.md`.
--
-- Una iglesia que llevaba la tesorería en Excel solo podía traer personas y
-- aportes; los gastos y los ingresos sueltos, a mano. Iván decidió (27-oct)
-- que lo importado:
--   · lleve la marca de su importación, para que Por revisar no le pida un
--     recibo a cada gasto de hace seis meses de $1,000 o más;
--   · se pueda deshacer entero, si se eligió el archivo equivocado.
--
-- **Una tabla `importaciones`, no solo la columna.** Para deshacer hay que
-- poder enseñar «Gastos 2025.csv · 312 movimientos · 27 oct, Iván» aunque el
-- archivo traiga solo gastos (que no van a ningún corte), y saber quién la
-- hizo: eso último es lo que deja deshacer a un tesorero (abajo).
--
-- **Las apps publicadas no se enteran.** La columna nueva es nula en todo lo
-- que ya existe y las versiones viejas ni la leen ni la mandan: su upsert de
-- una fila importada no la toca (PostgREST solo escribe las columnas que
-- vienen en el cuerpo).

create table if not exists public.importaciones (
  uid            text primary key,
  church_id      uuid not null references public.iglesias(id) on delete cascade,
  -- El nombre del archivo, como se eligió: es lo que reconoce quien deshace.
  archivo        text not null,
  -- Cuántos movimientos entraron (ingresos + gastos), para la fila de
  -- Ajustes › Datos. Lo escribe la app al terminar.
  movimientos    integer not null default 0,
  creada_por     text,
  -- Quién la hizo, por su id: lo pone el servidor, no la app (abajo).
  creada_por_id  uuid,
  created_at     text,
  -- Cuándo se deshizo. Null mientras está viva.
  deshecha_en    text,
  updated_at     timestamptz not null default now(),
  deleted        boolean not null default false
);

create index if not exists idx_importaciones_church on public.importaciones (church_id, updated_at);

alter table public.importaciones enable row level security;
revoke all on public.importaciones from anon;
grant select, insert, update, delete on public.importaciones to authenticated;

-- Las mismas reglas que `transactions`: la ve toda la iglesia, la escriben el
-- administrador y el tesorero.
drop policy if exists "importaciones_select" on public.importaciones;
create policy "importaciones_select" on public.importaciones for select
  using (church_id = (select perfiles.church_id from public.perfiles where perfiles.id = auth.uid()));
drop policy if exists "importaciones_insert" on public.importaciones;
create policy "importaciones_insert" on public.importaciones for insert
  with check (church_id = (select public.mi_iglesia()) and (select public.mi_rol()) in ('administrador', 'tesorero'));
drop policy if exists "importaciones_update" on public.importaciones;
create policy "importaciones_update" on public.importaciones for update
  using (church_id = (select public.mi_iglesia()) and (select public.mi_rol()) in ('administrador', 'tesorero'))
  with check (church_id = (select public.mi_iglesia()) and (select public.mi_rol()) in ('administrador', 'tesorero'));
drop policy if exists "importaciones_delete" on public.importaciones;
create policy "importaciones_delete" on public.importaciones for delete
  using (church_id = (select public.mi_iglesia()) and (select public.mi_rol()) in ('administrador', 'tesorero'));

-- Los mismos tres disparadores que las demás tablas que sincronizan.
drop trigger if exists a0_marcar_updated_at on public.importaciones;
create trigger a0_marcar_updated_at before update on public.importaciones
  for each row execute function public.marcar_updated_at();
drop trigger if exists a0_solo_lectura_por_suscripcion on public.importaciones;
create trigger a0_solo_lectura_por_suscripcion before insert or delete or update on public.importaciones
  for each row execute function public.frenar_escritura_en_solo_lectura();
drop trigger if exists a1_solo_se_borra_lo_enterrado on public.importaciones;
create trigger a1_solo_se_borra_lo_enterrado before delete on public.importaciones
  for each row execute function public.solo_se_borra_lo_enterrado();

-- **Quién la hizo lo pone el servidor.** Al crearla, `creada_por_id` es quien
-- tiene la sesión, diga lo que diga el cuerpo; y no cambia después. Si lo
-- pusiera la app, un tesorero podría firmar como otro y deshacer lo ajeno.
create or replace function public.importacion_fijar_autor()
returns trigger language plpgsql set search_path = '' as $$
begin
  if tg_op = 'INSERT' then
    if auth.uid() is not null then new.creada_por_id := auth.uid(); end if;
  else
    new.creada_por_id := old.creada_por_id;
  end if;
  return new;
end $$;

drop trigger if exists a2_importacion_fijar_autor on public.importaciones;
create trigger a2_importacion_fijar_autor before insert or update on public.importaciones
  for each row execute function public.importacion_fijar_autor();

-- **La marca en cada movimiento.** El `uid` de su importación; null en todo lo
-- capturado a mano, que es todo lo de antes.
alter table public.transactions add column if not exists importacion text;
create index if not exists idx_transactions_importacion
  on public.transactions (church_id, importacion) where importacion is not null;

-- **La marca no se pone ni se quita después de nacer.** Por revisar se fía de
-- ella para no pedir el recibo: si se pudiera poner luego, marcar un gasto
-- cualquiera como «importado» le callaría el aviso.
create or replace function public.tx_importacion_fija()
returns trigger language plpgsql set search_path = '' as $$
begin
  new.importacion := old.importacion;
  return new;
end $$;

drop trigger if exists a2_tx_importacion_fija on public.transactions;
create trigger a2_tx_importacion_fija before update of importacion on public.transactions
  for each row execute function public.tx_importacion_fija();

-- **Deshacer, también para un tesorero sin permiso de borrar.** Con
-- `tesorero_puede_eliminar` apagado, el tesorero no da de baja movimientos
-- (el disparador le devuelve la lápida en silencio). Pero si importó el
-- archivo equivocado tiene que poder deshacerlo, o la iglesia queda con 300
-- movimientos falsos hasta que el administrador los borre uno a uno. Se le
-- deja dar de baja SOLO lo de una importación que él mismo hizo y que ya
-- marcó como deshecha: nada que no haya metido él.
create or replace function public.frenar_borrado_tesorero()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  mi_rol text;
  permitido boolean;
begin
  if coalesce(old.deleted, false) or not coalesce(new.deleted, false) then
    return new;
  end if;

  select p.rol, i.tesorero_puede_eliminar
    into mi_rol, permitido
    from public.perfiles p
    join public.iglesias i on i.id = p.church_id
   where p.id = auth.uid();

  if mi_rol = 'tesorero' and permitido is false then
    if old.importacion is not null and exists (
         select 1 from public.importaciones im
          where im.uid = old.importacion
            and im.church_id = old.church_id
            and im.creada_por_id = auth.uid()
            and im.deshecha_en is not null) then
      return new;
    end if;
    new.deleted := old.deleted;
    new.updated_at := greatest(now(), coalesce(new.updated_at, now()) + interval '1 second');
  end if;
  return new;
end;
$function$;
