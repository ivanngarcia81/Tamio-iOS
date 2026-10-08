-- El banco suelta lo que se rechaza o se borra (7-oct-2026).
--
-- Con el primer banco real, Iván emparejó un Zelle de $1,000 con el gasto
-- G-80 y 9 minutos después rechazó ese gasto en «Por revisar». La línea del
-- banco se quedó en «Emparejados» apuntando a un movimiento que ya no cuenta:
-- el banco dice que salieron $1,000, los libros no lo tienen, y la bandeja lo
-- daba por cuadrado (con «—» en «En Tamio»).
--
-- `banco_pareja_valida` (20260930) solo mira la pareja al ponerla. Esto la
-- suelta después: cuando un movimiento pasa a `rechazado` o se borra, o se
-- borra un depósito, las líneas emparejadas con él vuelven a «Sin apuntar»
-- (y si era la comisión de una pareja, la comisión se quita). Si el
-- movimiento vuelve a aprobarse, la pareja no vuelve sola: se empareja otra vez.
--
-- SECURITY DEFINER porque quien rechaza puede no tener permiso de columna
-- sobre `banco_movimientos` (la secretaria no ve el banco). Los demás
-- disparadores de `banco_movimientos` siguen corriendo: `updated_at` marca la
-- fila para que la sincronización la baje, y `banco_pareja_valida` limpia
-- `emparejado_en` al quedar sin pareja.

create or replace function public.banco_suelta_pareja()
returns trigger
language plpgsql
security definer
set search_path to ''
as $$
begin
  if tg_table_name = 'transactions' then
    if (new.deleted and not coalesce(old.deleted, false))
       or (coalesce(new.estado, '') = 'rechazado' and coalesce(old.estado, '') <> 'rechazado') then
      update public.banco_movimientos
         set emparejado_tipo = null, emparejado_uid = null, emparejado_por = null
       where church_id = new.church_id
         and emparejado_tipo = 'movimiento'
         and emparejado_uid = new.uid;
      update public.banco_movimientos
         set comision_uid = null
       where church_id = new.church_id
         and comision_uid = new.uid;
    end if;
  elsif tg_table_name = 'depositos_bancarios' then
    if new.deleted and not coalesce(old.deleted, false) then
      update public.banco_movimientos
         set emparejado_tipo = null, emparejado_uid = null, emparejado_por = null
       where church_id = new.church_id
         and emparejado_tipo = 'deposito'
         and emparejado_uid = new.uid;
    end if;
  end if;
  return null;
end
$$;

-- Es de disparador: nadie la llama por la API.
revoke execute on function public.banco_suelta_pareja() from public, anon, authenticated;

drop trigger if exists z_banco_suelta_pareja on public.transactions;
create trigger z_banco_suelta_pareja
  after update of estado, deleted on public.transactions
  for each row execute function public.banco_suelta_pareja();

drop trigger if exists z_banco_suelta_pareja on public.depositos_bancarios;
create trigger z_banco_suelta_pareja
  after update of deleted on public.depositos_bancarios
  for each row execute function public.banco_suelta_pareja();

-- Lo que ya quedó así antes de esta migración.
update public.banco_movimientos m
   set emparejado_tipo = null, emparejado_uid = null, emparejado_por = null
 where m.emparejado_tipo = 'movimiento'
   and exists (select 1 from public.transactions t
                where t.uid = m.emparejado_uid and t.church_id = m.church_id
                  and (t.deleted or coalesce(t.estado, '') = 'rechazado'));

update public.banco_movimientos m
   set emparejado_tipo = null, emparejado_uid = null, emparejado_por = null
 where m.emparejado_tipo = 'deposito'
   and exists (select 1 from public.depositos_bancarios d
                where d.uid = m.emparejado_uid and d.church_id = m.church_id and d.deleted);

update public.banco_movimientos m
   set comision_uid = null
 where m.comision_uid is not null
   and exists (select 1 from public.transactions t
                where t.uid = m.comision_uid and t.church_id = m.church_id
                  and (t.deleted or coalesce(t.estado, '') = 'rechazado'));
