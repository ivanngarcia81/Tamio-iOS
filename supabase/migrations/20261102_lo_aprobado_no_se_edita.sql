-- **Lo aprobado ya no se edita, tampoco en el servidor** · 2-nov-2026.
--
-- Las apps ya no dejan cambiar las líneas de un presupuesto aprobado (§0.-64:
-- el editor del iPad seguía abierto tras aprobar). Esto es la barrera de
-- abajo: `presupuesto_lineas` aceptaba cualquier cambio aunque su presupuesto
-- estuviera aprobado.
--
-- **Por qué no basta con «si está aprobado, rechazar»**: la cola de los
-- aparatos sube por orden de creación, y la operación del presupuesto
-- conserva la hora de cuando se empezó el año. Aprobado sin conexión, el
-- presupuesto ya aprobado sube ANTES que las últimas líneas tecleadas, y un
-- rechazo a secas las dejaría atascadas en la cola. Por eso pasa la línea que
-- coincide con la copia aprobada (`aprobado_lineas`, la que se guardó al
-- aprobar): llega tarde, pero dice lo mismo que lo aprobado. Y una línea dada
-- de baja que no está en la copia también pasa: se borró antes de aprobar.
--
-- Se rechaza (42501) lo que cambiaría lo aprobado: una línea viva nueva, una
-- cifra, unos meses, un fondo o una categoría distintos, o dar de baja una
-- línea que está en la copia. `orden` no cuenta: no cambia ninguna cifra.
-- Sin copia (`aprobado_lineas` null) no hay con qué comparar y pasa.
--
-- La copia la escriben las apps en camelCase (`montoAnual`), con `fondo` y
-- `meses` ausentes cuando son nulos (`LineaPresupuesto`, Codable).
--
-- **Las apps publicadas no se enteran**: no leen estas tablas.

create or replace function public.presupuesto_linea_no_toca_lo_aprobado()
returns trigger language plpgsql set search_path = '' as $$
declare
  fila   public.presupuesto_lineas := case when tg_op = 'DELETE' then old else new end;
  copia  jsonb;
  estado text;
  e      jsonb;
begin
  select p.estado, p.aprobado_lineas into estado, copia
    from public.presupuestos p
   where p.uid = fila.presupuesto_uid and p.church_id = fila.church_id;

  if estado is distinct from 'aprobado' or copia is null or jsonb_typeof(copia) <> 'array' then
    return case when tg_op = 'DELETE' then old else new end;
  end if;

  select x into e from jsonb_array_elements(copia) x where x->>'id' = fila.uid limit 1;

  if tg_op = 'DELETE' or new.deleted then
    -- Quitar una línea que no está en lo aprobado no cambia lo aprobado.
    if e is null then
      return case when tg_op = 'DELETE' then old else new end;
    end if;
  elsif e is not null
        and e->>'tipo' = new.tipo
        and e->>'categoria' = new.categoria
        and (e->>'fondo') is not distinct from new.fondo
        and (e->>'montoAnual')::bigint = new.monto_anual
        and coalesce(e->'meses', 'null'::jsonb) = coalesce(to_jsonb(new.meses), 'null'::jsonb) then
    return new;
  end if;

  raise exception 'El presupuesto está aprobado: hay que reabrirlo para cambiar sus líneas'
    using errcode = '42501';
end $$;

drop trigger if exists a3_presupuesto_linea_no_toca_lo_aprobado on public.presupuesto_lineas;
create trigger a3_presupuesto_linea_no_toca_lo_aprobado
  before insert or update or delete on public.presupuesto_lineas
  for each row execute function public.presupuesto_linea_no_toca_lo_aprobado();
