-- **El banco tiene interruptor** (Iván, 1-oct).
--
-- La app lleva el banco dentro, pero Plaid todavía no aprobó producción: con
-- las llaves de sandbox, una iglesia de verdad solo podría conectar bancos de
-- prueba. Para poder subir la Mac (y lo que venga) sin esperar a Plaid, el
-- banco se esconde por iglesia y se enciende desde aquí, sin sacar versión.
--
-- `banco_habilitado` apagado por omisión. Encendido solo en las iglesias que
-- ya tienen un banco conectado, que hoy son las dos de prueba (la Iglesia de
-- prueba y «Mi Iglesia»). El día que Plaid apruebe:
--
--   update public.iglesias set banco_habilitado = true where moneda = 'USD';
--   alter table public.iglesias alter column banco_habilitado set default true;
--
-- Como el plan, **lo mueve solo el servidor**: el disparador lo congela si
-- llega del cliente (un administrador no se lo enciende desde su teléfono), y
-- la función `banco` no deja conectar con él apagado.
-- Prueba: `supabase/pruebas/interruptor_del_banco.sql`.

alter table public.iglesias
  add column banco_habilitado boolean not null default false;

update public.iglesias set banco_habilitado = true
where id in (select distinct church_id from public.banco_conexiones);

create or replace function public.iglesias_congelar_administradas()
returns trigger
language plpgsql
set search_path to 'public'
as $$
begin
  new.id := old.id;

  -- El plan, la suscripción y el interruptor del banco los mueve SOLO el
  -- servidor: el webhook de pagos y lo que se da a mano. Desde el cliente, nunca.
  if current_user not in ('service_role', 'postgres') then
    new.plan             := old.plan;
    new.sub_estado       := old.sub_estado;
    new.sub_vence        := old.sub_vence;
    new.banco_habilitado := old.banco_habilitado;
  end if;

  -- Los dos permisos siguen igual: solo se mueven por
  -- `fijar_permisos_tesoreria`, que se anuncia con esta marca local.
  if coalesce(current_setting('tamio.permisos_por_rpc', true), '') <> 'on' then
    new.tesorero_ve_padron      := old.tesorero_ve_padron;
    new.tesorero_puede_eliminar := old.tesorero_puede_eliminar;
  end if;

  new.updated_at := now();
  return new;
end;
$$;
