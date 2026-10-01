-- El interruptor del banco, medido. Acompaña a `20261001_el_banco_tiene_interruptor.sql`.
-- Se corre entero y acaba en error a propósito con el resultado: no deja nada.
--
-- LO QUE TIENE QUE DAR:
--   encendido en las iglesias con banco, apagado en las demás     ok
--   el administrador lo enciende desde la API                       NO (sigue igual)
--   el administrador lo apaga desde la API                          NO (sigue igual)
--   el administrador cambia el nombre (lo normal sigue pasando)     SI
--   el servidor (postgres) lo mueve                                 SI

begin;

create temp table _r(orden int, caso text, resultado text, esperado text) on commit drop;
grant insert, select on _r to authenticated;

insert into _r
select 1, 'encendido solo donde hay banco',
       case when bool_and(banco_habilitado = (id in (select church_id from public.banco_conexiones)))
            then 'ok' else 'NO' end, 'ok'
from public.iglesias;

create temp table _a(uid uuid, ch uuid, apagada uuid) on commit drop;
insert into _a
select p.id, p.church_id,
       (select i.id from public.iglesias i where not i.banco_habilitado limit 1)
from public.perfiles p join public.iglesias i on i.id = p.church_id
where p.rol = 'administrador' and i.banco_habilitado
limit 1;

-- Un administrador de una iglesia CON banco intenta apagarlo, y uno de una
-- iglesia SIN banco intenta encenderlo (el suyo, con su propia sesión).
create temp table _b(uid uuid, ch uuid) on commit drop;
insert into _b
select p.id, p.church_id from public.perfiles p join public.iglesias i on i.id = p.church_id
where p.rol = 'administrador' and not i.banco_habilitado limit 1;

do $$
declare u record; antes bool; despues bool; nom text;
begin
  for u in select uid, ch from _a loop
    perform set_config('request.jwt.claims', json_build_object('sub', u.uid, 'role', 'authenticated')::text, true);
    set local role authenticated;
    update public.iglesias set banco_habilitado = false, nombre = nombre || ' ·' where id = u.ch;
    reset role;
    select banco_habilitado, nombre into despues, nom from public.iglesias where id = u.ch;
    insert into _r values (2, 'admin lo apaga desde la API',
      case when despues then 'NO (sigue igual)' else 'SI' end, 'NO (sigue igual)');
    insert into _r values (3, 'admin cambia el nombre',
      case when nom like '% ·' then 'SI' else 'NO' end, 'SI');
  end loop;
  for u in select uid, ch from _b loop
    perform set_config('request.jwt.claims', json_build_object('sub', u.uid, 'role', 'authenticated')::text, true);
    set local role authenticated;
    update public.iglesias set banco_habilitado = true where id = u.ch;
    reset role;
    select banco_habilitado into despues from public.iglesias where id = u.ch;
    insert into _r values (4, 'admin lo enciende desde la API',
      case when despues then 'SI' else 'NO (sigue igual)' end, 'NO (sigue igual)');
    update public.iglesias set banco_habilitado = true where id = u.ch;
    select banco_habilitado into despues from public.iglesias where id = u.ch;
    insert into _r values (5, 'el servidor lo mueve',
      case when despues then 'SI' else 'NO' end, 'SI');
  end loop;
end $$;

do $$ begin raise exception 'RESULTADO: %', (select string_agg(orden||' | '||caso||' | '||resultado||' | '||
  case when resultado = esperado then 'ok' else '### REVISAR esperaba '||esperado end, E'\n' order by orden) from _r); end $$;
