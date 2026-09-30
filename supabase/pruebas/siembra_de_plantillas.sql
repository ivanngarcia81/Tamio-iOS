-- Las plantillas que siembra el servidor, medidas. No leídas.
--
-- Acompaña a `20260930_las_plantillas_las_siembra_el_servidor.sql`. Se corre
-- entero y acaba en `rollback`: la iglesia nueva de la prueba no queda.
--
-- **Antes de aplicar** se ensaya pegando la migración entera justo después
-- del `begin` de abajo: así se mide lo que va a hacer y no queda nada. **Después
-- de aplicar**, tal cual.
--
-- **No se puede correr en el editor SQL del panel**: pierde las tablas
-- temporales entre sentencias. `psql` o MCP.
--
-- LO QUE TIENE QUE DAR (todo «ok»):
--
--   cada iglesia tiene sus 11 vivas, en su idioma (la Pentecostal, 22: las dos)
--   y en la de dos idiomas, una sola predeterminada por tipo
--   la iglesia de prueba sigue con sus 44 filas (11 vivas), sin tocar
--   una iglesia nueva nace con las 11, en español
--   sembrar otra vez no añade nada
--   los once tipos son los de TIPOS_INICIALES y la app los reconoce
--   ninguna llave rota ({{ sin }})
--   la API no puede llamar a sembrar_plantillas

begin;

create temp table _res(orden int, caso text, resultado text, esperado text) on commit drop;

-- 1 · Cada iglesia, sus 11 vivas y el idioma por el nombre de la traslado.
insert into _res
select 100 + row_number() over (order by i.creado_en)::int,
       'vivas en ' || i.nombre,
       count(p.uid) filter (where not p.deleted)::text || ' · ' ||
       coalesce(string_agg(p.nombre, ' + ' order by p.nombre)
                  filter (where p.tipo = 'traslado' and not p.deleted), '—'),
       case when i.id = '809d3b50-810f-433b-a0d2-f3413ca49637' then '11 · Transfer letter'
            when i.id = '84c92ad0-5362-49f8-8962-0c7b8c34b858' then '11 · Transfer letter'
            when i.id = 'bc682973-8ef8-449a-92f1-7b254fc79838' then '22 · Carta de traslado + Transfer letter'
            else '11 · Carta de traslado' end
from public.iglesias i
left join public.plantillas p on p.church_id = i.id
group by i.id, i.nombre, i.creado_en;

-- 1b · Con dos idiomas, una predeterminada por tipo (la española).
insert into _res
select 150, 'predeterminadas en la Pentecostal',
       count(*) filter (where predeterminada = 1)::text || ' · ' ||
       count(*) filter (where predeterminada = 1 and saludo = 'A quien corresponda:')::text,
       '11 · 11'
from public.plantillas where church_id = 'bc682973-8ef8-449a-92f1-7b254fc79838' and not deleted;

-- 2 · La de prueba, intacta: ni una fila más.
insert into _res
select 200, 'filas de la iglesia de prueba', count(*)::text, '44'
from public.plantillas where church_id = '84c92ad0-5362-49f8-8962-0c7b8c34b858';

-- 3 · Una iglesia nueva, como la crea el alta (sin JWT).
insert into public.iglesias (nombre) values ('probe-siembra');
insert into _res
select 300, 'una iglesia nueva nace con',
       count(*)::text || ' · ' || max(case when p.tipo = 'traslado' then p.nombre end), '11 · Carta de traslado'
from public.plantillas p join public.iglesias i on i.id = p.church_id
where i.nombre = 'probe-siembra';

insert into _res
select 301, 'y con todo lo que la app lee',
       count(*) filter (where p.activa = 1 and p.predeterminada = 1 and p.es_inicial = 1
                          and not p.deleted and p.saludo = 'A quien corresponda:'
                          and length(p.uid) = 32 and p.creado_en ~ '^\d{4}-\d\d-\d\d \d\d:\d\d:\d\d$'
                          and p.updated_at > now() - interval '1 minute')::text,
       '11'
from public.plantillas p join public.iglesias i on i.id = p.church_id
where i.nombre = 'probe-siembra';

-- 4 · Sembrar otra vez no añade.
insert into _res
select 400, 'sembrar otra vez',
       public.sembrar_plantillas(i.id, 'en')::text, '0'
from public.iglesias i where i.nombre = 'probe-siembra';

-- 5 · Los tipos: los once de TIPOS_INICIALES, que la app sabe leer
-- (`TipoPlantilla(clave:)`; lo que no conoce lo lee como «personalizada»).
insert into _res
select 500, 'tipos sembrados',
       string_agg(distinct p.tipo, ',' order by p.tipo),
       'agradecimiento,buenaConducta,certificacion,constanciaActivo,constanciaServicio,invitacion,nombramiento,personalizada,presentacion,recomendacion,traslado'
from public.plantillas p join public.iglesias i on i.id = p.church_id
where i.nombre = 'probe-siembra';

-- 6 · Ninguna llave rota en ninguna iglesia sembrada por el servidor.
insert into _res
select 600, 'llaves rotas',
       count(*)::text, '0'
from public.plantillas
where church_id <> '84c92ad0-5362-49f8-8962-0c7b8c34b858'
  and (length(cuerpo_html) - length(replace(cuerpo_html, '{{', '')))
      <> (length(cuerpo_html) - length(replace(cuerpo_html, '}}', '')));

-- 7 · La API no la llama.
insert into _res
select 700, 'authenticated puede llamar sembrar_plantillas',
       case when has_function_privilege('authenticated', 'public.sembrar_plantillas(uuid, text)', 'execute')
            then 'SI' else 'NO' end, 'NO';

select caso, resultado, esperado,
       case when resultado = esperado then 'ok' else '### REVISAR' end as veredicto
from _res
order by orden;

rollback;
