-- shanyang_portable 0.1.0 — differential oracle: Rust shanyang 0.1.0 (public) vs portable installs
-- Usage: psql -X -d DB -v targets=sp_plain,sp_fs -f tests/oracle_3way.sql
-- Results compared as text; float8 results additionally as IEEE-754 bits (float8send hex); errors as SQLSTATE.
-- Float deltas (absolute) are reported for float8 results and for numeric fields inside jsonb results.
\set ON_ERROR_STOP on
\pset pager off
BEGIN;
SET LOCAL statement_timeout = '30s';
SET LOCAL temp_file_limit = '64MB';

CREATE TEMP TABLE ora_cases(id serial, fn text, args text, kind text);
CREATE TEMP TABLE ora_targets(name text, schema text);
INSERT INTO ora_targets VALUES ('rust', 'public');
INSERT INTO ora_targets SELECT 'portable_' || s, s FROM unnest(string_to_array(:'targets', ',')) s;

CREATE FUNCTION pg_temp.add(fn text, args text, kind text DEFAULT 'text') RETURNS void LANGUAGE sql AS
$$ INSERT INTO ora_cases(fn, args, kind) VALUES (fn, args, kind) $$;
CREATE FUNCTION pg_temp.q(v text) RETURNS text LANGUAGE sql AS $$ SELECT quote_nullable(v) $$;
CREATE FUNCTION pg_temp.f(v text) RETURNS text LANGUAGE sql AS $$ SELECT CASE WHEN v IS NULL THEN 'NULL::float8' ELSE quote_literal(v) || '::float8' END $$;

-- ---------- addresses corpus
CREATE TEMP TABLE ora_addr(v text);
INSERT INTO ora_addr SELECT unnest(ARRAY[
'台北市大安區忠孝東路四段100號5樓','臺中市西屯區臺灣大道三段99號','彰化縣員林市中山路一段1號','新竹縣竹北市光明六路10號','106台北市大安區復興南路一段1號',
'花蓮縣吉安鄉中山路三段1號','台北市','某地不知名','','106 台北市大安區','１０６台北市','高雄市前鎮區','台南市東區大學路1號','台北市信義區市府路1號','屏東縣琉球鄉',
'新北市板橋區縣民大道','台北市大安區和平東路二段１２３號','臺北市中山區南京東路二段','台北市大安區信義路','新竹市東區',
'台北縣板橋市文化路一段100號之2，5樓','桃園縣中壢市中央西路二段30號','高雄縣鳳山市光遠路１巷２弄３號','台中縣豐原市中正路100號','台南縣新營市民治路１號',
'臺北縣板橋市民權路','台灣台北市中山區南京東路二段1號','臺灣臺北市中正區','100台北','106','100號','3樓','12巷3號','中山路12',
'台北市中山區南京東路二段100號B1','台北市中山區南京東路二段100號地下一樓','台北市大安區復興南路一段390號3樓之2','台北市大安區復興南路一段390號3樓之2室5',
'台北市大安區復興南路一段390號之2 5樓','台北市大安區復興南路一段390號之2，5樓','台北市大安區復興南路一段三百零五號','台北市大安區復興南路一段三〇五號',
'台北市大安區復興南路一段305號十二樓','新北市板橋區文化路一段１８８巷７弄１６號','台東縣台東市中山路1號','台東','台北縣板橋','桃園縣桃園市','台中縣新社鄉',
'高雄縣那瑪夏鄉','新竹','嘉義','　台北市　','（台北市）','台北巿大安區','台北市大安區仁愛里5鄰仁愛路四段1號','台北市文山區木柵路一段','基隆市','連江縣',
'金門縣金城鎮','澎湖縣馬公市','100-01台北市','100-001台北市','台北市信義區市府路1號3F','台北市信義區市府路1號3F-2','台北市信義區市府路1號３樓之二',
'台北市信義區市府路1號三樓之2','台北市大安區忠孝東路4段1號2樓之1','號','之','1','台北市大安區忠孝東路四段1','台北市松山區八德路三段12巷52弄5衖2號',
'台北市大安區忠孝東路四段1號2樓2室','台北市大安區忠孝東路四段1號之3','台北市大安區忠孝東路四段1-3號','台北市大安區忠孝東路四段1~3號',
'台北市大安區忠孝東路四段1號之','台北市—大安區','台北市–大安區','台北市−大安區','|台北市|','台北市大安區,,忠孝東路','  ',
'台北市大安區忠孝東路四段100號之2、5樓','台北市大安區忠孝東路四段100號5樓之2 3室','台北市大安區忠孝東路四段100號B2F','台北市大安區忠孝東路四段100號b1',
'台北市大安區忠孝東路四段100號地下二樓之一','高雄市苓雅區四維三路2號地下1樓','台南市新市區中山路1號','台南縣新市鄉中山路1號','台中市西區','台中縣大里市',
'新北市新店區北新路三段','台北縣新店市北新路三段','桃園市中壢區','桃園縣觀音鄉','台北市北投區','台北市信義區松仁路100號B1-2','台北市信義區松仁路100號之','100',
'10601','106012','1001台北市','12號','3巷','台北市中正區','中正區','成功二路','高雄市前鎮區成功二路1號','台北市大安區忠孝東路四段1號2樓之3室',
'台北市大安區忠孝東路四段1號2樓之3,4室','台北市大安區忠孝東路四段1號2樓之3 4室','台北市大安區忠孝東路四段1號Ｂ１','台北市大安區忠孝東路四段1號 5F',
'台北市大安區忠孝東路四段十段?','台北市大安區忠孝東路廿段1號','台北市大安區忠孝東路二十一段1號','嘉義縣太保市','嘉義市西區','苗栗縣頭份市','彰化縣員林市',
'台北市大安區忠孝東路四段100號5樓A室','台北市大安區忠孝東路四段100號之五','台北市大安區忠孝東路四段一〇〇號','台北市大安區忠孝東路四段100號5樓之',
'台北市大安區忠孝東路四段100號5樓之2之3',('台北市'||chr(9)||'大安區'),('台北市'||chr(12288)||'大安區'),'100-1台北市','106-123台北市','1061','10612','106台北',
'台灣省台北市','臺灣','台灣','台北市大安區忠孝東路四段100號5樓之2室','台北市大安區忠孝東路四段100號5樓2室','新北市板橋區縣民大道二段7號B3',
'台北市信義區松高路11號','11號','台北市大安區','大安區忠孝東路','東路','台北市大安區忠孝東路四段100','台北市大安區忠孝東路四段100號100',
'台北市大安區忠孝東路四段100號之2之3','台北市大安區忠孝東路四段100號,5樓','台北市大安區忠孝東路四段100號之2,5樓','台北市大安區忠孝東路四段100號之2-5樓',
'台北市大安區忠孝東路四段100號5樓~2','台北市大安區忠孝東路四段100號5樓～2','台北市大安區忠孝東路四段100-2號','台北市大安區忠孝東路四段100～2號']);
INSERT INTO ora_addr VALUES (NULL);
-- cross with old-county prefixes
INSERT INTO ora_addr SELECT c || t || '中山路1號' FROM unnest(ARRAY['台北縣','臺北縣','桃園縣','台中縣','台南縣','高雄縣']) c,
  unnest(ARRAY['板橋市','中壢市','豐原市','新營市','鳳山市','淡水鎮','鶯歌鎮','蘆洲市','烏來鄉','八德市','龍潭鄉','梧棲鎮','和平鄉','麻豆鎮','新市鄉','前鎮區','岡山鎮','林園鄉','新店市','']) t;

-- ---------- 1 cn_to_int
SELECT pg_temp.add('shanyang_tw_cn_to_int', pg_temp.q(v)) FROM unnest(ARRAY['四','十二','廿一','卅五','三百零五','１２３','十','一百零五','一千零五','地下一','B1','b2','地下二樓','Ｂ３','abc','','1二','0','零','○','O','二十','廿','卅','卅一','一百二','一千二','一千零二','一萬','一萬零一','一萬一千','一萬零五百','九萬九千九百九十九','十萬','拾貳','貳佰','兩','两','万','３００','地下零','B0','-5','-0','負五',' 十 二 ','十二樓','12F','12f','B1F','地下一楼','十一','廿十','百','零百','一十','十十','一萬一','三萬零二十','三千零五','三千五','九千九百','一百零','一千零','二萬零三','999999999999','1000000001','1000000000','九十九萬','廿廿','一廿','零零','一千','００１','o','Ｏ','三佰零伍','伍拾','兩千','〇','地下','B','-','樓','地下樓','１２３４５６７８９０','九千九百九十九萬九千九百九十九','一萬零零一','一千零零五',NULL,(chr(9)||'五'||chr(10)),'一 二','一一','十二百','0一']) v;
-- ---------- 2 int_to_cn
SELECT pg_temp.add('shanyang_tw_int_to_cn', coalesce(v::text, 'NULL') || '::integer') FROM (
  SELECT generate_series(-101, 1300) v UNION ALL SELECT generate_series(9980, 100020, 3) UNION ALL
  SELECT unnest(ARRAY[-2147483648, 2147483647, 100000, -100, -99, 99999, 10000, 10001, 10010, 10100, 11000, 20010, 20000, 1000000, NULL])) s;
-- ---------- 3 city_normalize
SELECT pg_temp.add('shanyang_tw_city_normalize', pg_temp.q(v)) FROM unnest(ARRAY['台北市','臺北市','台北','臺北','台北縣板橋市','臺北縣板橋市中山路','新北市板橋區','桃園縣中壢市','桃園縣桃園市','桃園市桃園區','台中縣豐原市','臺中縣新社鄉','台中市','台南縣新營市','台南縣新市鄉','臺南市','高雄縣鳳山市','高雄縣那瑪夏鄉','高雄市','新竹','嘉義','新竹市','新竹縣','嘉義市','嘉義縣','台東','台東縣','臺東縣','基隆','苗栗','彰化','南投','雲林','屏東','宜蘭','花蓮','澎湖','金門','連江','  台北市  ','Taipei','','台北縣','台北縣板橋','桃園','桃園縣','台北縣鶯歌鎮','新北市板橋','台北市信義區','台灣','高雄縣茄萣鄉','臺北縣','台','北','新北','新北市','abc',NULL,'　高雄　','台北縣板橋區','桃園縣中壢','臺中縣太平市']) v;
SELECT pg_temp.add('shanyang_tw_city_normalize', pg_temp.q(v)) FROM ora_addr;
-- ---------- 4-6 parse / normalize / key
SELECT pg_temp.add('shanyang_parse_tw_address', pg_temp.q(v), 'jsonb') FROM ora_addr;
SELECT pg_temp.add('shanyang_normalize_tw_address', pg_temp.q(v)) FROM ora_addr;
SELECT pg_temp.add('shanyang_tw_address_key', pg_temp.q(v)) FROM ora_addr;

-- ---------- coordinate grids
CREATE TEMP TABLE ora_pts(lat float8, lon float8);
INSERT INTO ora_pts
SELECT round((21.5 + 4.2 * a / 6)::numeric, 6)::float8, round((119.2 + 3.2 * b / 6)::numeric, 6)::float8
FROM generate_series(0, 6) a, generate_series(0, 6) b;
INSERT INTO ora_pts VALUES (25.033964, 121.564468), (24.4367, 118.3186), (23.5711, 119.5793), (22.6273, 120.3014),
  (26.1605, 119.9499), (24.0, 121.0), (0, 0), (90, 180), (-90, -180), (90, 0), (-45.5, 10.25), (25, 119), (25, 123),
  (51.5074, -0.1278), (-33.8688, 151.2093), (89.999, 179.999), (-89.999, -179.999), (10.3769, 114.3653),
  ('NaN', 121), (25, 'NaN'), ('Infinity', 121), (25, '-Infinity'), (91, 121), (25, 181), (-90.0001, 0), (NULL, NULL);

-- ---------- 7 twd97_to_wgs84
SELECT pg_temp.add('shanyang_wgs84_to_twd97', pg_temp.f(lat::text) || ', ' || pg_temp.f(lon::text) || CASE WHEN z IS NULL THEN '' ELSE ', ' || z::text END, 'jsonb')
FROM ora_pts, unnest(ARRAY[121, 119, 120, NULL]) z;
SELECT pg_temp.add('shanyang_wgs84_to_twd97', pg_temp.f(lat::text) || ', ' || pg_temp.f(lon::text), 'jsonb') FROM ora_pts;
-- ---------- 8 wgs84_to_twd97 done above; inverse grid
CREATE TEMP TABLE ora_xy(x float8, y float8);
INSERT INTO ora_xy SELECT round((150000 + 250000 * a / 5)::numeric, 3)::float8, round((2400000 + 400000 * b / 5)::numeric, 3)::float8
FROM generate_series(0, 5) a, generate_series(0, 5) b;
INSERT INTO ora_xy VALUES (306962.3199, 2769658.2227), (180908.1443, 2703557.7519), (250000, 0), (0, 0), (500000, 5000000),
  (-100000, 3000000), (1000000, -500000), ('NaN', 2700000), (250000, 'Infinity'), (NULL, NULL), (250000.00005, 2650000.00005);
SELECT pg_temp.add('shanyang_twd97_to_wgs84', pg_temp.f(x::text) || ', ' || pg_temp.f(y::text) || CASE WHEN z IS NULL THEN '' ELSE ', ' || z::text END, 'jsonb')
FROM ora_xy, unnest(ARRAY[121, 119, 118, NULL]) z;
SELECT pg_temp.add('shanyang_twd97_to_wgs84', pg_temp.f(x::text) || ', ' || pg_temp.f(y::text), 'jsonb') FROM ora_xy;
-- ---------- 9 tw_in_bounds
SELECT pg_temp.add('shanyang_tw_in_bounds', pg_temp.f(lat::text) || ', ' || pg_temp.f(lon::text)) FROM ora_pts;
SELECT pg_temp.add('shanyang_tw_in_bounds', pg_temp.f(a::text) || ', ' || pg_temp.f(b::text))
FROM unnest(ARRAY[21.8, 21.79999, 25.4, 25.40001, 23.1, 23.85, 24.35, 24.55, 25.9, 26.4, 20.6, 20.8, 10.3, 10.45, 23.5, 121.5]) a,
     unnest(ARRAY[119.9, 122.1, 119.3, 119.75, 118.2, 118.55, 119.85, 120.55, 116.65, 116.8, 114.3, 114.45, 121.564468, 0]) b;
-- ---------- 10 dms_to_dd
SELECT pg_temp.add('shanyang_dms_to_dd', pg_temp.q(v), 'float') FROM unnest(ARRAY[
'25.5','-25 30','W 121 30 0','25度02分02.3秒N','25 30 N E','95 0 0 N','','25','25°30''','25°30''15"','25 30 15','N25 30 15',
'25d30m15s','25:30:15','121.564468','121°33′52.08″E','121°33′52.08″W','S 25 30','25 30 S','-25 30 S','+25.5','２５．５',
'25 60','25 30 60','25 59 59.999','25.5 30','25..5','25.','  25 30  ','25 30 15 X','E','N 0','180','180.0000001','181',
'-180','90 N','90.5 N','91','-91','25 30 E','25 30 W','e 121','n 25','25 30 n','121 30 0.5 w','25度30分','25度','30分',
'25 30 15 20','abc','25 30.5 10','25 30 15.25','-0','0','-0.0',('25'||chr(12288)||'30'),('25'||chr(9)||'30'),'３５°１０′２０″','25°30′15″S',
'--25','+-25','+ 25','-.5','.5','25 .5','1e2','25,5',('25 30'||chr(39)||' 15"'),NULL,' ','25°','25 30m',('25° 30'||chr(39)||' 15" N'),'S25',
'121 30 0 E','121 30 0 e','121W','W121','25 02 02.3 S','25 02 02.3 s','25 02 02 S',('25°02'||chr(39)||'02.3" S'),'25 02 02.3 S ','-121 W','90 S','-90 S','90.0000000001 N','179.99999999999 W']) v;

-- ---------- 11 haversine / 12 bearing
CREATE TEMP TABLE ora_pairs(a float8, b float8, c float8, d float8);
INSERT INTO ora_pairs SELECT p1.lat, p1.lon, p2.lat, p2.lon FROM (SELECT * FROM ora_pts LIMIT 12) p1, (SELECT * FROM ora_pts OFFSET 3 LIMIT 12) p2;
INSERT INTO ora_pairs VALUES (25.033964, 121.564468, 25.033964, 121.564468), (0, 0, 0, 0), (90, 0, -90, 0), (0, 180, 0, -180),
  (0, 0, 0, 179.999), (10, 10, 10, 10.0000001), ('NaN', 0, 0, 0), (0, 0, 0, 'Infinity'), (NULL, NULL, NULL, NULL), (45, 45, -45, -135);
SELECT pg_temp.add('shanyang_haversine_m', pg_temp.f(a::text) || ', ' || pg_temp.f(b::text) || ', ' || pg_temp.f(c::text) || ', ' || pg_temp.f(d::text), 'float') FROM ora_pairs;
SELECT pg_temp.add('shanyang_bearing_deg', pg_temp.f(a::text) || ', ' || pg_temp.f(b::text) || ', ' || pg_temp.f(c::text) || ', ' || pg_temp.f(d::text), 'float') FROM ora_pairs;
-- ---------- 13 bbox
SELECT pg_temp.add('shanyang_bbox_deg', pg_temp.f(lat::text) || ', ' || pg_temp.f(lon::text) || ', ' || pg_temp.f(r), 'jsonb')
FROM ora_pts, unnest(ARRAY['0', '1', '500', '5000', '100000', '1000000', '5000000', '-1', 'NaN', 'Infinity', '20000000']) r;
-- ---------- 14 point_in_polygon
SELECT pg_temp.add('shanyang_point_in_polygon', pg_temp.f(la) || ', ' || pg_temp.f(lo) || ', ' || CASE WHEN p IS NULL THEN 'NULL::jsonb' ELSE quote_literal(p) || '::jsonb' END)
FROM unnest(ARRAY['1','3','2','0','4','2.5','1','25.03','NaN',NULL]) la,
     unnest(ARRAY['1','3','3','0','4','2.5','2','121.56']) lo,
     unnest(ARRAY['[[0,0],[0,4],[4,4],[4,0]]','[[0,0],[0,4],[4,4],[4,0],[0,0]]','[[0, 0], [0, 4], [2, 4], [2, 2], [4, 2], [4, 0]]',
       '[[25,121],[25,122],[25.5,122],[25.5,121]]','[]','[[0,0],[1,1]]','{}','"x"','[[0,0],[0,"4"],[4,4]]','[[0,0,1],[0,4],[4,4]]',
       '[[0,0],[0,4],[4]]','[0,0]','[[0,0],[null,4],[4,4]]','[[0,0],[0,4],[4,4],[0,0],[0,0]]','[[0,0],[0,0],[0,0]]',
       '[[0,0],[0,4],[4,4],[4,0],[0,0],[0,0]]','[[0,0],[95,4],[4,4]]','[[0,0],[0,4],[true,4]]','[[0,0],[0,4],[4,4],[4,null]]',
       '[[1e400,0],[0,4],[4,4]]', NULL]) p;
-- ---------- 15 geohash_encode
SELECT pg_temp.add('shanyang_geohash_encode', pg_temp.f(lat::text) || ', ' || pg_temp.f(lon::text) || CASE WHEN p IS NULL THEN '' ELSE ', ' || p::text END)
FROM ora_pts, unnest(ARRAY[1, 5, 7, 9, 12, 0, 13, NULL]) p;
SELECT pg_temp.add('shanyang_geohash_encode', pg_temp.f(lat::text) || ', ' || pg_temp.f(lon::text)) FROM ora_pts;
-- ---------- 16 geohash_decode
SELECT pg_temp.add('shanyang_geohash_decode', pg_temp.q(v), 'jsonb') FROM unnest(ARRAY[
'ezs42','u4pruydqqvj','wsqqqm2','wsqqqm293','EZS42',' ezs42 ','0','z','b','wsqqqm293abcd','0123456789bcd','0123456789bc',
'','ezs4a','a','i','l','o','ezs4!',' ','ezs42 ','EZS4B','zzzzzzzzzzzz','000000000000','s','t','ezs4é',NULL,(chr(9)||'ez42'),'WsqqQm2']) v;

-- ---------- execute every case on every target
CREATE TEMP TABLE ora_results(case_id integer, target text, result text, num text);
DO $do$
DECLARE
  c record;
  t record;
  stmt text;
  res text;
  raw text;
BEGIN
  FOR c IN SELECT * FROM ora_cases ORDER BY id LOOP
    FOR t IN SELECT * FROM ora_targets LOOP
      stmt := format('SELECT %s, r::text FROM %I.%I(%s) AS r',
                     CASE c.kind WHEN 'float' THEN 'encode(float8send(r), ''hex'')' ELSE 'r::text' END,
                     t.schema, c.fn, c.args);
      BEGIN
        EXECUTE stmt INTO res, raw;
        res := coalesce(res, '<NULL>');
        raw := coalesce(raw, '<NULL>');
      EXCEPTION WHEN OTHERS THEN
        res := 'ERROR ' || SQLSTATE;
        raw := res;
      END;
      -- result column: comparison key (bits for float), num column: textual value for deltas
      INSERT INTO ora_results VALUES (c.id, t.name, res || CASE WHEN c.kind = 'float' THEN ' ' || raw ELSE '' END, raw);
    END LOOP;
  END LOOP;
END
$do$;

\echo === cases per function
SELECT fn, count(*) AS cases FROM ora_cases GROUP BY fn ORDER BY fn;
SELECT count(*) AS total_cases, (SELECT string_agg(name, ', ' ORDER BY name) FROM ora_targets) AS targets FROM ora_cases;

\echo === mismatches vs Rust shanyang 0.1.0
SELECT c.id, c.fn, left(c.fn || '(' || c.args || ')', 160) AS call, r.result AS rust, p.target, p.result AS portable
FROM ora_cases c
JOIN ora_results r ON r.case_id = c.id AND r.target = 'rust'
JOIN ora_results p ON p.case_id = c.id AND p.target <> 'rust'
WHERE p.result IS DISTINCT FROM r.result
ORDER BY c.id, p.target;

\echo === summary per function and target
SELECT c.fn, p.target, count(*) AS cases,
       count(*) FILTER (WHERE p.result IS NOT DISTINCT FROM r.result) AS pass,
       count(*) FILTER (WHERE p.result IS DISTINCT FROM r.result) AS fail,
       count(*) FILTER (WHERE r.result LIKE 'ERROR %') AS rust_errors,
       count(*) FILTER (WHERE r.result LIKE '<NULL>%') AS rust_nulls
FROM ora_cases c
JOIN ora_results r ON r.case_id = c.id AND r.target = 'rust'
JOIN ora_results p ON p.case_id = c.id AND p.target <> 'rust'
GROUP BY c.fn, p.target ORDER BY p.target, c.fn;
SELECT p.target, count(*) AS cases,
       count(*) FILTER (WHERE p.result IS NOT DISTINCT FROM r.result) AS pass,
       count(*) FILTER (WHERE p.result IS DISTINCT FROM r.result) AS fail
FROM ora_results r JOIN ora_results p ON p.case_id = r.case_id AND p.target <> 'rust'
WHERE r.target = 'rust' GROUP BY p.target ORDER BY p.target;

\echo === max absolute floating-point delta vs Rust (float8 results and numeric leaves of jsonb results)
WITH pairs AS (
  SELECT c.fn, c.kind, p.target, r.num AS rn, p.num AS pn
  FROM ora_cases c
  JOIN ora_results r ON r.case_id = c.id AND r.target = 'rust'
  JOIN ora_results p ON p.case_id = c.id AND p.target <> 'rust'
  WHERE c.kind IN ('float', 'jsonb') AND r.num NOT LIKE 'ERROR%' AND p.num NOT LIKE 'ERROR%' AND r.num <> '<NULL>'
), leaves AS (
  SELECT fn, target, rn::float8 AS rv, pn::float8 AS pv FROM pairs WHERE kind = 'float'
  UNION ALL
  SELECT fn, target, (j1.value #>> '{}')::float8, (j2.value #>> '{}')::float8
  FROM pairs,
  LATERAL (SELECT row_number() OVER () AS k, value FROM jsonb_each(rn::jsonb) WHERE jsonb_typeof(value) = 'number') j1,
  LATERAL (SELECT row_number() OVER () AS k, value FROM jsonb_each(pn::jsonb) WHERE jsonb_typeof(value) = 'number') j2
  WHERE kind = 'jsonb' AND j1.k = j2.k
)
SELECT fn, target, count(*) AS values_compared, max(abs(rv - pv)) AS max_abs_delta,
       count(*) FILTER (WHERE rv IS DISTINCT FROM pv) AS not_bit_identical
FROM leaves GROUP BY fn, target ORDER BY target, fn;

\echo === tolerance summary: float8 results pass when bit-identical OR absolute delta < 1e-9; all other results must be identical (text / SQLSTATE)
WITH j AS (
  SELECT c.fn, c.kind, p.target, r.result AS rr, p.result AS pr, r.num AS rn, p.num AS pn
  FROM ora_cases c
  JOIN ora_results r ON r.case_id = c.id AND r.target = 'rust'
  JOIN ora_results p ON p.case_id = c.id AND p.target <> 'rust'
), k AS (
  SELECT *, CASE
    WHEN pr IS NOT DISTINCT FROM rr THEN true
    WHEN kind = 'float' AND rn NOT LIKE 'ERROR%' AND pn NOT LIKE 'ERROR%' AND rn <> '<NULL>'
         AND abs(rn::float8 - pn::float8) < 1e-9 THEN true
    ELSE false END AS ok_tol
  FROM j
)
SELECT target, count(*) AS cases,
       count(*) FILTER (WHERE pr IS NOT DISTINCT FROM rr) AS bit_or_text_identical,
       count(*) FILTER (WHERE ok_tol) AS pass_within_1e9,
       count(*) FILTER (WHERE NOT ok_tol) AS fail_within_1e9
FROM k GROUP BY target ORDER BY target;
ROLLBACK;
