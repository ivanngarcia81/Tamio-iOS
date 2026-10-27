-- Qué apunta el disparador del historial de movimientos, medido. No leído.
--
-- Acompaña a `supabase/migrations/20261026_el_historial_de_cada_movimiento.sql`.
-- Se corre ENTERO y de una vez, DESPUÉS de la migración (o pegándola entre el
-- `begin` y la siembra, para medirla antes de aplicarla): acaba en `rollback`,
-- así que no deja nada escrito. Como el de `registro_solo_crece`, no va en el
-- editor SQL del panel: hace falta `psql` o las herramientas MCP.
--
-- Escribe como un administrador de verdad (`authenticated` con su `sub`), que
-- es como escriben las apps: como `postgres` el `quien` saldría vacío.
--
-- LO QUE TIENE QUE DAR (columna `ok` en `si` en todas):
--
--   | caso                                        | líneas nuevas            |
--   |---------------------------------------------|--------------------------|
--   | 1 alta                                      | creado, con quien        |
--   | 2 la misma fila otra vez (upsert idéntico)  | ninguna                  |
--   | 3 '' donde había null, «Efectivo» por «Cash»| ninguna                  |
--   | 4 la fecha del web con hora del iPhone      | ninguna                  |
--   | 5 importe y categoría                       | editado {monto,categoria}|
--   | 6 aprobar                                   | aprobado                 |
--   | 7 adjuntar comprobante                      | comprobante              |
--   | 8 dar de baja                               | eliminado                |
--   | 9 escribir en el historial a mano           | 42501                    |

begin;

create temp table _res(caso text, lineas text, esperado text) on commit drop;
grant insert, select on _res to authenticated;

-- Un administrador de la Iglesia de prueba, que es toda de pruebas: aunque
-- todo acaba en `rollback`, no se escribe ni un instante en una iglesia que
-- paga. Se busca por nombre: son cuentas reales y este archivo va a un repo.
create temp table _yo(uid uuid, church uuid) on commit drop;
grant select on _yo to authenticated;
insert into _yo
select p.id, p.church_id from public.perfiles p
join public.iglesias i on i.id = p.church_id
where p.rol = 'administrador' and i.nombre = 'Iglesia de prueba'
limit 1;

do $$
declare
  yo uuid := (select uid from _yo);
  ch uuid := (select church from _yo);
  id text := 'probe-historial-' || gen_random_uuid();
  antes int;
begin
  if yo is null then raise exception 'No está la Iglesia de prueba con su administrador: no se puede medir.'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', yo, 'role', 'authenticated')::text, true);
  set local role authenticated;

  -- 1
  insert into public.transactions (uid, church_id, tipo, categoria, fecha, monto, metodo_pago, estado, registrado_por, notas, deleted)
  values (id, ch, 'ingreso', 'diezmo', '2026-10-25', 45000, 'Cash', 'pendiente', 'Prueba', null, false);
  insert into _res select '1 alta', string_agg(accion || coalesce(' por ' || quien, ' SIN QUIEN'), ', '), 'creado por …'
    from public.transaction_historial where tx_uid = id;

  -- 2
  antes := (select count(*) from public.transaction_historial where tx_uid = id);
  update public.transactions set monto = 45000, categoria = 'diezmo' where uid = id;
  insert into _res select '2 upsert idéntico', ((select count(*) from public.transaction_historial where tx_uid = id) - antes)::text, '0';

  -- 3
  antes := (select count(*) from public.transaction_historial where tx_uid = id);
  update public.transactions set notas = '', metodo_pago = 'Efectivo' where uid = id;
  insert into _res select '3 forma, no fondo', ((select count(*) from public.transaction_historial where tx_uid = id) - antes)::text, '0';

  -- 4
  antes := (select count(*) from public.transaction_historial where tx_uid = id);
  update public.transactions set fecha = '2026-10-25T05:00:00Z' where uid = id;
  insert into _res select '4 fecha con hora', ((select count(*) from public.transaction_historial where tx_uid = id) - antes)::text, '0';

  -- 5
  update public.transactions set monto = 50000, categoria = 'ofrenda' where uid = id;
  insert into _res select '5 importe y categoría', cambios::text, '{"monto": [45000, 50000], "categoria": ["diezmo", "ofrenda"]}'
    from public.transaction_historial where tx_uid = id and accion = 'editado';

  -- 6, 7, 8
  update public.transactions set estado = 'aprobado' where uid = id;
  update public.transactions set comprobante_path = ch::text || '/recibo.pdf' where uid = id;
  update public.transactions set deleted = true where uid = id;
  insert into _res select '6-8 aprobar, comprobante, baja',
    string_agg(accion, ', ' order by updated_at), 'creado, editado, aprobado, comprobante, eliminado'
    from public.transaction_historial where tx_uid = id;

  -- 9
  begin
    insert into public.transaction_historial (church_id, tx_uid, accion) values (ch, id, 'creado');
    insert into _res values ('9 escribir a mano', 'SE PUDO', '42501');
  exception when others then
    insert into _res values ('9 escribir a mano', sqlstate, '42501');
  end;

  reset role;
end $$;

select caso, lineas, esperado,
       case when lineas = esperado or (caso = '1 alta' and lineas like 'creado por %' and lineas not like '%SIN QUIEN%')
            then 'si' else '### REVISAR' end as ok
from _res order by caso;

rollback;
