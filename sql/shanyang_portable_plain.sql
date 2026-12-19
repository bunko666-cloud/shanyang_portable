-- shanyang_portable 0.1.0 plain psql installer (no extension directory access needed; no superuser needed if you may CREATE in the database)
-- Usage: psql -X -d YOURDB -f sql/shanyang_portable_plain.sql
-- Creates schema "shanyang_portable" and creates the functions there directly (not registered as an extension).
-- To use another schema name, replace the identifier shanyang_portable below (schema name only) before running.
\set ON_ERROR_STOP on
BEGIN;
CREATE SCHEMA IF NOT EXISTS shanyang_portable;
SET LOCAL search_path = shanyang_portable, pg_catalog;

-- shanyang_portable 0.1.0: pure SQL/PL/pgSQL portable edition of shanyang 0.1.0 (台灣長鬃山羊)
-- Same function names, signatures, defaults, volatility, strictness, and semantics as the Rust/pgrx shanyang extension.
-- Runs on stock PostgreSQL 14-19 (LANGUAGE sql / plpgsql only), installable via plain SQL, CREATE EXTENSION, or pg_tle.
-- No PostGIS, no pgcrypto, no compiled code.

-- =========================================================================
-- Internal helpers
-- =========================================================================

-- Unicode White_Space test (same set as Rust char::is_whitespace).
CREATE FUNCTION shanyang_portable._shanyang_is_ws(c text) RETURNS boolean
LANGUAGE sql IMMUTABLE STRICT PARALLEL SAFE
SET search_path = pg_catalog, pg_temp
AS $f$
  SELECT c IN (chr(9), chr(10), chr(11), chr(12), chr(13), ' ', chr(133), chr(160), chr(5760),
    chr(8192), chr(8193), chr(8194), chr(8195), chr(8196), chr(8197), chr(8198), chr(8199),
    chr(8200), chr(8201), chr(8202), chr(8232), chr(8233), chr(8239), chr(8287), chr(12288))
$f$;

-- Fullwidth ASCII (FF01-FF5E) -> halfwidth; U+3000 -> space.
CREATE FUNCTION shanyang_portable._shanyang_halfwidth(s text) RETURNS text
LANGUAGE plpgsql IMMUTABLE STRICT PARALLEL SAFE
SET search_path = pg_catalog, pg_temp
AS $f$
DECLARE
  r text := '';
  i integer;
  c text;
  u integer;
BEGIN
  FOR i IN 1..pg_catalog.length(s) LOOP
    c := pg_catalog.substr(s, i, 1);
    u := pg_catalog.ascii(c);
    IF u BETWEEN 65281 AND 65374 THEN
      r := r || pg_catalog.chr(u - 65248);
    ELSIF u = 12288 THEN
      r := r || ' ';
    ELSE
      r := r || c;
    END IF;
  END LOOP;
  RETURN r;
END;
$f$;

-- Split text into characters (1-based array).
CREATE FUNCTION shanyang_portable._shanyang_chars(s text) RETURNS text[]
LANGUAGE sql IMMUTABLE STRICT PARALLEL SAFE
SET search_path = pg_catalog, pg_temp
AS $f$
  SELECT CASE WHEN s = '' THEN ARRAY[]::text[]
         ELSE ARRAY(SELECT pg_catalog.substr(s, g, 1) FROM pg_catalog.generate_series(1, pg_catalog.length(s)) g) END
$f$;

CREATE FUNCTION shanyang_portable._shanyang_join(cs text[], a integer, b integer) RETURNS text
LANGUAGE plpgsql IMMUTABLE STRICT PARALLEL SAFE
SET search_path = pg_catalog, pg_temp
AS $f$
DECLARE
  r text := '';
  i integer;
BEGIN
  FOR i IN a..b LOOP
    r := r || cs[i];
  END LOOP;
  RETURN r;
END;
$f$;

-- Digit value of a numeral character, NULL if not a digit character.
CREATE FUNCTION shanyang_portable._shanyang_digit_val(c text) RETURNS integer
LANGUAGE sql IMMUTABLE STRICT PARALLEL SAFE
SET search_path = pg_catalog, pg_temp
AS $f$
  SELECT CASE
    WHEN c IN ('0','1','2','3','4','5','6','7','8','9') THEN pg_catalog.ascii(c) - 48
    WHEN pg_catalog.ascii(c) BETWEEN 65296 AND 65305 THEN pg_catalog.ascii(c) - 65296
    WHEN c IN ('零','〇','○','Ｏ','o','O') THEN 0
    WHEN c IN ('一','壹') THEN 1
    WHEN c IN ('二','貳','兩','两') THEN 2
    WHEN c IN ('三','參') THEN 3
    WHEN c IN ('四','肆') THEN 4
    WHEN c IN ('五','伍') THEN 5
    WHEN c IN ('六','陸') THEN 6
    WHEN c IN ('七','柒') THEN 7
    WHEN c IN ('八','捌') THEN 8
    WHEN c IN ('九','玖') THEN 9
    ELSE NULL END
$f$;

CREATE FUNCTION shanyang_portable._shanyang_is_numeral_char(c text) RETURNS boolean
LANGUAGE sql IMMUTABLE STRICT PARALLEL SAFE
SET search_path = pg_catalog, pg_temp
AS $f$
  SELECT shanyang_portable._shanyang_digit_val(c) IS NOT NULL
      OR c IN ('十','拾','百','佰','千','仟','萬','万','廿','卅')
$f$;

-- is_num_char: ASCII digit or numeral char
CREATE FUNCTION shanyang_portable._shanyang_is_num_char(c text) RETURNS boolean
LANGUAGE sql IMMUTABLE STRICT PARALLEL SAFE
SET search_path = pg_catalog, pg_temp
AS $f$
  SELECT c IN ('0','1','2','3','4','5','6','7','8','9') OR shanyang_portable._shanyang_is_numeral_char(c)
$f$;

CREATE FUNCTION shanyang_portable._shanyang_is_ascii_digit(c text) RETURNS boolean
LANGUAGE sql IMMUTABLE STRICT PARALLEL SAFE
SET search_path = pg_catalog, pg_temp
AS $f$
  SELECT c IN ('0','1','2','3','4','5','6','7','8','9')
$f$;

-- parse_nonneg. Returns value, or raises with message (caller appends input).
CREATE FUNCTION shanyang_portable._shanyang_parse_nonneg(s text) RETURNS bigint
LANGUAGE plpgsql IMMUTABLE STRICT PARALLEL SAFE
SET search_path = pg_catalog, pg_temp
AS $f$
DECLARE
  cs text[];
  n integer;
  i integer;
  c text;
  d integer;
  all_arabic boolean := true;
  any_arabic boolean := false;
  v bigint := 0;
  total bigint := 0;
  section bigint := 0;
  num bigint := NULL;
  last_unit bigint := 9223372036854775807;
  zero_seen boolean := false;
BEGIN
  IF s = '' THEN
    RAISE EXCEPTION 'shanyang: empty numeral' USING ERRCODE = '22023';
  END IF;
  cs := shanyang_portable._shanyang_chars(s);
  n := pg_catalog.cardinality(cs);
  FOR i IN 1..n LOOP
    c := cs[i];
    IF NOT (shanyang_portable._shanyang_is_ascii_digit(c) OR pg_catalog.ascii(c) BETWEEN 65296 AND 65305) THEN
      all_arabic := false;
    ELSE
      any_arabic := true;
    END IF;
  END LOOP;
  IF all_arabic THEN
    FOR i IN 1..n LOOP
      d := shanyang_portable._shanyang_digit_val(cs[i]);
      v := v * 10 + d;
      IF v > 1000000000 THEN
        RAISE EXCEPTION 'shanyang: numeral overflow' USING ERRCODE = '22023';
      END IF;
    END LOOP;
    RETURN v;
  END IF;
  FOR i IN 1..n LOOP
    IF NOT shanyang_portable._shanyang_is_numeral_char(cs[i]) THEN
      RAISE EXCEPTION 'shanyang: invalid numeral: %', s USING ERRCODE = '22023';
    END IF;
  END LOOP;
  IF any_arabic THEN
    RAISE EXCEPTION 'shanyang: mixed Arabic and Chinese numerals are not supported: %', s USING ERRCODE = '22023';
  END IF;
  FOR i IN 1..n LOOP
    c := cs[i];
    d := shanyang_portable._shanyang_digit_val(c);
    IF d IS NOT NULL THEN
      IF d = 0 THEN
        zero_seen := true;
        num := 0;
        CONTINUE;
      END IF;
      IF num IS NOT NULL AND num <> 0 THEN
        RAISE EXCEPTION 'shanyang: invalid Chinese numeral: %', s USING ERRCODE = '22023';
      END IF;
      num := d;
    ELSE
      IF c IN ('廿','卅') THEN
        IF num IS NOT NULL THEN
          RAISE EXCEPTION 'shanyang: invalid Chinese numeral: %', s USING ERRCODE = '22023';
        END IF;
        section := section + CASE WHEN c = '廿' THEN 20 ELSE 30 END;
        last_unit := 10;
        num := NULL;
      ELSIF c IN ('十','拾') THEN
        section := section + coalesce(num, 1) * 10;
        num := NULL;
        last_unit := 10;
      ELSIF c IN ('百','佰') THEN
        IF num IS NULL OR num = 0 THEN
          RAISE EXCEPTION 'shanyang: invalid Chinese numeral: %', s USING ERRCODE = '22023';
        END IF;
        section := section + num * 100;
        num := NULL;
        last_unit := 100;
      ELSIF c IN ('千','仟') THEN
        IF num IS NULL OR num = 0 THEN
          RAISE EXCEPTION 'shanyang: invalid Chinese numeral: %', s USING ERRCODE = '22023';
        END IF;
        section := section + num * 1000;
        num := NULL;
        last_unit := 1000;
      ELSIF c IN ('萬','万') THEN
        IF section + coalesce(num, 0) = 0 THEN
          RAISE EXCEPTION 'shanyang: invalid Chinese numeral: %', s USING ERRCODE = '22023';
        END IF;
        total := total + (section + coalesce(num, 0)) * 10000;
        section := 0;
        num := NULL;
        last_unit := 9223372036854775807;
      END IF;
    END IF;
  END LOOP;
  IF num IS NOT NULL AND num <> 0 THEN
    IF NOT zero_seen AND last_unit >= 100 AND last_unit <> 9223372036854775807 THEN
      section := section + num * (last_unit / 10);
    ELSE
      section := section + num;
    END IF;
  END IF;
  RETURN total + section;
END;
$f$;

-- num_of: parse_nonneg or NULL
CREATE FUNCTION shanyang_portable._shanyang_num_of(s text) RETURNS bigint
LANGUAGE plpgsql IMMUTABLE STRICT PARALLEL SAFE
SET search_path = pg_catalog, pg_temp
AS $f$
BEGIN
  RETURN shanyang_portable._shanyang_parse_nonneg(s);
EXCEPTION WHEN OTHERS THEN
  RETURN NULL;
END;
$f$;

-- =========================================================================
-- Layer 1
-- =========================================================================

CREATE FUNCTION shanyang_portable.shanyang_tw_cn_to_int(val text) RETURNS integer
LANGUAGE plpgsql IMMUTABLE STRICT PARALLEL SAFE
SET search_path = pg_catalog, pg_temp
AS $f$
DECLARE
  h text;
  s text := '';
  i integer;
  c text;
  neg boolean := false;
  v bigint;
BEGIN
  h := shanyang_portable._shanyang_halfwidth(val);
  FOR i IN 1..pg_catalog.length(h) LOOP
    c := pg_catalog.substr(h, i, 1);
    IF NOT shanyang_portable._shanyang_is_ws(c) THEN
      s := s || c;
    END IF;
  END LOOP;
  IF pg_catalog.right(s, 1) IN ('樓', '楼', 'F', 'f') AND s <> '' THEN
    s := pg_catalog.left(s, pg_catalog.length(s) - 1);
  END IF;
  IF pg_catalog.left(s, 2) = '地下' THEN
    neg := true;
    s := pg_catalog.substr(s, 3);
  ELSIF pg_catalog.left(s, 1) IN ('B', 'b') AND s <> '' THEN
    neg := true;
    s := pg_catalog.substr(s, 2);
  ELSIF pg_catalog.left(s, 1) = '-' AND s <> '' THEN
    neg := true;
    s := pg_catalog.substr(s, 2);
  END IF;
  IF s = '' THEN
    RAISE EXCEPTION 'shanyang: invalid numeral: %', val USING ERRCODE = '22023';
  END IF;
  BEGIN
    v := shanyang_portable._shanyang_parse_nonneg(s);
  EXCEPTION WHEN SQLSTATE '22023' THEN
    RAISE EXCEPTION 'shanyang: % (input: %)', pg_catalog.substr(SQLERRM, 11), val USING ERRCODE = '22023';
  END;
  IF v > 2147483647 THEN
    RAISE EXCEPTION 'shanyang: numeral overflow' USING ERRCODE = '22023';
  END IF;
  IF neg THEN
    IF v = 0 THEN
      RAISE EXCEPTION 'shanyang: invalid basement numeral: %', val USING ERRCODE = '22023';
    END IF;
    RETURN (-v)::integer;
  END IF;
  RETURN v::integer;
END;
$f$;

CREATE FUNCTION shanyang_portable._shanyang_below_10000(n bigint, suppress boolean) RETURNS text
LANGUAGE plpgsql IMMUTABLE STRICT PARALLEL SAFE
SET search_path = pg_catalog, pg_temp
AS $f$
DECLARE
  cn text[] := ARRAY['零','一','二','三','四','五','六','七','八','九'];
  units bigint[] := ARRAY[1000, 100, 10];
  names text[] := ARRAY['千','百','十'];
  out text := '';
  rem bigint := n;
  pending_zero boolean := false;
  started boolean := false;
  q bigint;
  k integer;
BEGIN
  FOR k IN 1..3 LOOP
    q := rem / units[k];
    rem := rem % units[k];
    IF q > 0 THEN
      IF pending_zero AND started THEN
        out := out || '零';
      END IF;
      IF NOT (units[k] = 10 AND q = 1 AND NOT started AND suppress) THEN
        out := out || cn[q + 1];
      END IF;
      out := out || names[k];
      started := true;
      pending_zero := false;
    ELSIF started THEN
      pending_zero := true;
    END IF;
  END LOOP;
  IF rem > 0 THEN
    IF pending_zero AND started THEN
      out := out || '零';
    END IF;
    out := out || cn[rem + 1];
  END IF;
  RETURN out;
END;
$f$;

CREATE FUNCTION shanyang_portable._shanyang_nonneg_to_cn(n bigint) RETURNS text
LANGUAGE plpgsql IMMUTABLE STRICT PARALLEL SAFE
SET search_path = pg_catalog, pg_temp
AS $f$
DECLARE
  wan bigint;
  rest bigint;
  out text := '';
BEGIN
  IF n = 0 THEN
    RETURN '零';
  END IF;
  wan := n / 10000;
  rest := n % 10000;
  IF wan > 0 THEN
    out := out || shanyang_portable._shanyang_below_10000(wan, true) || '萬';
    IF rest > 0 AND rest < 1000 THEN
      out := out || '零';
    END IF;
  END IF;
  IF rest > 0 THEN
    out := out || shanyang_portable._shanyang_below_10000(rest, wan = 0);
  END IF;
  RETURN out;
END;
$f$;

CREATE FUNCTION shanyang_portable.shanyang_tw_int_to_cn(val integer) RETURNS text
LANGUAGE plpgsql IMMUTABLE STRICT PARALLEL SAFE
SET search_path = pg_catalog, pg_temp
AS $f$
BEGIN
  IF val < -99 OR val > 99999 THEN
    RAISE EXCEPTION 'shanyang: value out of range -99..=99999: %', val USING ERRCODE = '22023';
  END IF;
  IF val < 0 THEN
    RETURN '地下' || shanyang_portable._shanyang_nonneg_to_cn(-(val::bigint));
  END IF;
  RETURN shanyang_portable._shanyang_nonneg_to_cn(val::bigint);
END;
$f$;

-- (alias, canonical, declaration order)
CREATE FUNCTION shanyang_portable._shanyang_city_aliases()
RETURNS TABLE(alias text, canon text, ord integer)
LANGUAGE sql IMMUTABLE STRICT PARALLEL SAFE
SET search_path = pg_catalog, pg_temp
AS $f$
  VALUES
  ('臺北市','臺北市',1),
  ('台北市','臺北市',2),
  ('新北市','新北市',3),
  ('臺北縣','新北市',4),
  ('台北縣','新北市',5),
  ('桃園市','桃園市',6),
  ('桃園縣','桃園市',7),
  ('臺中市','臺中市',8),
  ('台中市','臺中市',9),
  ('臺中縣','臺中市',10),
  ('台中縣','臺中市',11),
  ('臺南市','臺南市',12),
  ('台南市','臺南市',13),
  ('臺南縣','臺南市',14),
  ('台南縣','臺南市',15),
  ('高雄市','高雄市',16),
  ('高雄縣','高雄市',17),
  ('基隆市','基隆市',18),
  ('新竹市','新竹市',19),
  ('新竹縣','新竹縣',20),
  ('苗栗縣','苗栗縣',21),
  ('彰化縣','彰化縣',22),
  ('南投縣','南投縣',23),
  ('雲林縣','雲林縣',24),
  ('嘉義市','嘉義市',25),
  ('嘉義縣','嘉義縣',26),
  ('屏東縣','屏東縣',27),
  ('宜蘭縣','宜蘭縣',28),
  ('花蓮縣','花蓮縣',29),
  ('臺東縣','臺東縣',30),
  ('台東縣','臺東縣',31),
  ('澎湖縣','澎湖縣',32),
  ('金門縣','金門縣',33),
  ('連江縣','連江縣',34),
  ('臺北','臺北市',35),
  ('台北','臺北市',36),
  ('新北','新北市',37),
  ('桃園','桃園市',38),
  ('臺中','臺中市',39),
  ('台中','臺中市',40),
  ('臺南','臺南市',41),
  ('台南','臺南市',42),
  ('高雄','高雄市',43),
  ('基隆','基隆市',44),
  ('苗栗','苗栗縣',45),
  ('彰化','彰化縣',46),
  ('南投','南投縣',47),
  ('雲林','雲林縣',48),
  ('屏東','屏東縣',49),
  ('宜蘭','宜蘭縣',50),
  ('花蓮','花蓮縣',51),
  ('臺東','臺東縣',52),
  ('台東','臺東縣',53),
  ('澎湖','澎湖縣',54),
  ('金門','金門縣',55),
  ('連江','連江縣',56)
$f$;

CREATE FUNCTION shanyang_portable._shanyang_old_towns()
RETURNS TABLE(city text, old_name text, new_name text, ord integer)
LANGUAGE sql IMMUTABLE STRICT PARALLEL SAFE
SET search_path = pg_catalog, pg_temp
AS $f$
  VALUES
  ('新北市','板橋市','板橋區',1),
  ('新北市','三重市','三重區',2),
  ('新北市','中和市','中和區',3),
  ('新北市','永和市','永和區',4),
  ('新北市','新莊市','新莊區',5),
  ('新北市','新店市','新店區',6),
  ('新北市','樹林市','樹林區',7),
  ('新北市','鶯歌鎮','鶯歌區',8),
  ('新北市','三峽鎮','三峽區',9),
  ('新北市','淡水鎮','淡水區',10),
  ('新北市','汐止市','汐止區',11),
  ('新北市','瑞芳鎮','瑞芳區',12),
  ('新北市','土城市','土城區',13),
  ('新北市','蘆洲市','蘆洲區',14),
  ('新北市','五股鄉','五股區',15),
  ('新北市','泰山鄉','泰山區',16),
  ('新北市','林口鄉','林口區',17),
  ('新北市','深坑鄉','深坑區',18),
  ('新北市','石碇鄉','石碇區',19),
  ('新北市','坪林鄉','坪林區',20),
  ('新北市','三芝鄉','三芝區',21),
  ('新北市','石門鄉','石門區',22),
  ('新北市','八里鄉','八里區',23),
  ('新北市','平溪鄉','平溪區',24),
  ('新北市','雙溪鄉','雙溪區',25),
  ('新北市','貢寮鄉','貢寮區',26),
  ('新北市','金山鄉','金山區',27),
  ('新北市','萬里鄉','萬里區',28),
  ('新北市','烏來鄉','烏來區',29),
  ('桃園市','桃園市','桃園區',30),
  ('桃園市','中壢市','中壢區',31),
  ('桃園市','平鎮市','平鎮區',32),
  ('桃園市','八德市','八德區',33),
  ('桃園市','楊梅市','楊梅區',34),
  ('桃園市','大溪鎮','大溪區',35),
  ('桃園市','蘆竹鄉','蘆竹區',36),
  ('桃園市','大園鄉','大園區',37),
  ('桃園市','龜山鄉','龜山區',38),
  ('桃園市','龍潭鄉','龍潭區',39),
  ('桃園市','新屋鄉','新屋區',40),
  ('桃園市','觀音鄉','觀音區',41),
  ('桃園市','復興鄉','復興區',42),
  ('臺中市','豐原市','豐原區',43),
  ('臺中市','大里市','大里區',44),
  ('臺中市','太平市','太平區',45),
  ('臺中市','東勢鎮','東勢區',46),
  ('臺中市','大甲鎮','大甲區',47),
  ('臺中市','清水鎮','清水區',48),
  ('臺中市','沙鹿鎮','沙鹿區',49),
  ('臺中市','梧棲鎮','梧棲區',50),
  ('臺中市','后里鄉','后里區',51),
  ('臺中市','神岡鄉','神岡區',52),
  ('臺中市','潭子鄉','潭子區',53),
  ('臺中市','大雅鄉','大雅區',54),
  ('臺中市','新社鄉','新社區',55),
  ('臺中市','石岡鄉','石岡區',56),
  ('臺中市','外埔鄉','外埔區',57),
  ('臺中市','大安鄉','大安區',58),
  ('臺中市','烏日鄉','烏日區',59),
  ('臺中市','大肚鄉','大肚區',60),
  ('臺中市','龍井鄉','龍井區',61),
  ('臺中市','霧峰鄉','霧峰區',62),
  ('臺中市','和平鄉','和平區',63),
  ('臺南市','新營市','新營區',64),
  ('臺南市','永康市','永康區',65),
  ('臺南市','鹽水鎮','鹽水區',66),
  ('臺南市','白河鎮','白河區',67),
  ('臺南市','麻豆鎮','麻豆區',68),
  ('臺南市','佳里鎮','佳里區',69),
  ('臺南市','新化鎮','新化區',70),
  ('臺南市','善化鎮','善化區',71),
  ('臺南市','學甲鎮','學甲區',72),
  ('臺南市','柳營鄉','柳營區',73),
  ('臺南市','後壁鄉','後壁區',74),
  ('臺南市','東山鄉','東山區',75),
  ('臺南市','下營鄉','下營區',76),
  ('臺南市','六甲鄉','六甲區',77),
  ('臺南市','官田鄉','官田區',78),
  ('臺南市','大內鄉','大內區',79),
  ('臺南市','西港鄉','西港區',80),
  ('臺南市','七股鄉','七股區',81),
  ('臺南市','將軍鄉','將軍區',82),
  ('臺南市','北門鄉','北門區',83),
  ('臺南市','新市鄉','新市區',84),
  ('臺南市','安定鄉','安定區',85),
  ('臺南市','山上鄉','山上區',86),
  ('臺南市','玉井鄉','玉井區',87),
  ('臺南市','楠西鄉','楠西區',88),
  ('臺南市','南化鄉','南化區',89),
  ('臺南市','左鎮鄉','左鎮區',90),
  ('臺南市','仁德鄉','仁德區',91),
  ('臺南市','歸仁鄉','歸仁區',92),
  ('臺南市','關廟鄉','關廟區',93),
  ('臺南市','龍崎鄉','龍崎區',94),
  ('高雄市','鳳山市','鳳山區',95),
  ('高雄市','岡山鎮','岡山區',96),
  ('高雄市','旗山鎮','旗山區',97),
  ('高雄市','美濃鎮','美濃區',98),
  ('高雄市','林園鄉','林園區',99),
  ('高雄市','大寮鄉','大寮區',100),
  ('高雄市','大樹鄉','大樹區',101),
  ('高雄市','大社鄉','大社區',102),
  ('高雄市','仁武鄉','仁武區',103),
  ('高雄市','鳥松鄉','鳥松區',104),
  ('高雄市','橋頭鄉','橋頭區',105),
  ('高雄市','燕巢鄉','燕巢區',106),
  ('高雄市','田寮鄉','田寮區',107),
  ('高雄市','阿蓮鄉','阿蓮區',108),
  ('高雄市','路竹鄉','路竹區',109),
  ('高雄市','湖內鄉','湖內區',110),
  ('高雄市','茄萣鄉','茄萣區',111),
  ('高雄市','永安鄉','永安區',112),
  ('高雄市','彌陀鄉','彌陀區',113),
  ('高雄市','梓官鄉','梓官區',114),
  ('高雄市','六龜鄉','六龜區',115),
  ('高雄市','甲仙鄉','甲仙區',116),
  ('高雄市','杉林鄉','杉林區',117),
  ('高雄市','內門鄉','內門區',118),
  ('高雄市','茂林鄉','茂林區',119),
  ('高雄市','桃源鄉','桃源區',120),
  ('高雄市','那瑪夏鄉','那瑪夏區',121)
$f$;

-- longest alias that is a prefix of s (returns alias|canon via two columns)
CREATE FUNCTION shanyang_portable._shanyang_match_city_prefix(s text, OUT plen integer, OUT canon text)
LANGUAGE sql IMMUTABLE STRICT PARALLEL SAFE
SET search_path = pg_catalog, pg_temp
AS $f$
  SELECT pg_catalog.length(a.alias), a.canon
  FROM shanyang_portable._shanyang_city_aliases() a
  WHERE pg_catalog.left(s, pg_catalog.length(a.alias)) = a.alias
  ORDER BY pg_catalog.length(a.alias) DESC, a.ord
  LIMIT 1
$f$;

CREATE FUNCTION shanyang_portable._shanyang_norm_district(city text, rest text) RETURNS text
LANGUAGE plpgsql IMMUTABLE PARALLEL SAFE
SET search_path = pg_catalog, pg_temp
AS $f$
DECLARE
  r record;
BEGIN
  IF city IS NULL OR city NOT IN ('新北市', '桃園市', '臺中市', '臺南市', '高雄市') THEN
    RETURN rest;
  END IF;
  FOR r IN SELECT * FROM shanyang_portable._shanyang_old_towns() t WHERE t.city = _shanyang_norm_district.city ORDER BY t.ord LOOP
    IF pg_catalog.left(rest, pg_catalog.length(r.old_name)) = r.old_name THEN
      RETURN r.new_name || pg_catalog.substr(rest, pg_catalog.length(r.old_name) + 1);
    END IF;
  END LOOP;
  RETURN rest;
END;
$f$;

CREATE FUNCTION shanyang_portable.shanyang_tw_city_normalize(val text) RETURNS text
LANGUAGE plpgsql IMMUTABLE STRICT PARALLEL SAFE
SET search_path = pg_catalog, pg_temp
AS $f$
DECLARE
  h text;
  s text := '';
  i integer;
  c text;
  ex text;
  pl integer;
  cn text;
BEGIN
  h := shanyang_portable._shanyang_halfwidth(val);
  FOR i IN 1..pg_catalog.length(h) LOOP
    c := pg_catalog.substr(h, i, 1);
    IF NOT shanyang_portable._shanyang_is_ws(c) THEN
      s := s || c;
    END IF;
  END LOOP;
  SELECT a.canon INTO ex FROM shanyang_portable._shanyang_city_aliases() a WHERE a.alias = s ORDER BY a.ord LIMIT 1;
  IF FOUND THEN
    RETURN ex;
  END IF;
  SELECT m.plen, m.canon INTO pl, cn FROM shanyang_portable._shanyang_match_city_prefix(s) m;
  IF pl IS NOT NULL THEN
    RETURN cn || shanyang_portable._shanyang_norm_district(cn, pg_catalog.substr(s, pl + 1));
  END IF;
  RETURN s;
END;
$f$;

-- ---------------------------------------------------------------- parse
-- Returns the parsed address as a jsonb object with the 16 schema keys.
CREATE FUNCTION shanyang_portable._shanyang_parse(addr text) RETURNS jsonb
LANGUAGE plpgsql IMMUTABLE STRICT PARALLEL SAFE
SET search_path = pg_catalog, pg_temp
AS $f$
DECLARE
  h text;
  cs text[];
  n integer;
  i integer;
  j integer;
  k integer;
  e integer;
  c text;
  d text;
  d2 text;
  zip text;
  v_zip text; v_city text; v_district text; v_village text; v_neigh bigint;
  v_road text; v_section bigint; v_lane text; v_alley text; v_sub_alley text;
  v_number text; v_sub_number text; v_floor bigint; v_sub_floor bigint; v_room text; v_rest text;
  pl integer;
  cn text;
  tail_start integer;
  head text[];
  hn integer;
  hpos integer := 1;  -- 1-based position in head
  k_qu integer; k_other integer; k_d integer;
  road_before boolean;
  t text;
  m text;
  sub text;
  u text;
  j2 integer;
  rest_chars text := '';
  prev text;
  found boolean;
BEGIN
  h := shanyang_portable._shanyang_halfwidth(addr);
  h := pg_catalog.translate(h, '—–−─', '----');
  -- trim_matches('|')
  h := pg_catalog.btrim(h, '|');
  cs := shanyang_portable._shanyang_chars(h);
  n := pg_catalog.cardinality(cs);
  FOR i IN 1..n LOOP
    IF cs[i] IN (',', '，') OR shanyang_portable._shanyang_is_ws(cs[i]) THEN
      cs[i] := '|';
    END IF;
  END LOOP;
  IF n >= 2 AND cs[1] IN ('臺', '台') AND cs[2] = '灣' THEN
    cs := cs[3:n];
    n := pg_catalog.cardinality(cs);
  END IF;
  i := 1;

  -- zip
  j := 1;
  WHILE j <= n AND shanyang_portable._shanyang_is_num_char(cs[j]) LOOP j := j + 1; END LOOP;
  d := shanyang_portable._shanyang_join(cs, 1, j - 1);
  IF d <> '' AND d = pg_catalog.regexp_replace(d, '[^0123456789]', '', 'g') THEN
    e := j;
    zip := d;
    IF j <= n AND cs[j] = '-' THEN
      k := j + 1;
      WHILE k <= n AND shanyang_portable._shanyang_is_num_char(cs[k]) LOOP k := k + 1; END LOOP;
      d2 := shanyang_portable._shanyang_join(cs, j + 1, k - 1);
      IF pg_catalog.length(d) = 3 AND pg_catalog.length(d2) IN (2, 3) AND d2 = pg_catalog.regexp_replace(d2, '[^0123456789]', '', 'g') THEN
        zip := zip || d2;
        e := k;
      END IF;
    END IF;
    found := e <= n AND shanyang_portable._shanyang_is_ascii_digit(cs[e]);  -- next_is_digit
    IF NOT found AND pg_catalog.length(zip) IN (3, 5, 6) AND e <= n THEN
      v_zip := zip;
      i := e;
    ELSIF NOT found AND pg_catalog.length(d) = 3 AND e <= n AND NOT shanyang_portable._shanyang_is_ascii_digit(cs[e]) AND j <= n AND cs[j] <> '號' THEN
      IF cs[e] NOT IN ('巷', '弄', '樓', '段', '號', 'F', 'f', '之') THEN
        v_zip := d;
        i := e;
      END IF;
    END IF;
  END IF;

  -- city
  SELECT mm.plen, mm.canon INTO pl, cn FROM shanyang_portable._shanyang_match_city_prefix(shanyang_portable._shanyang_join(cs, i, n)) mm;
  IF pl IS NOT NULL THEN
    v_city := cn;
    i := i + pl;
  END IF;

  -- tail start (find_tail_start), 1-based; NULL if none
  tail_start := NULL;
  k := i;
  WHILE k <= n AND tail_start IS NULL LOOP
    c := cs[k];
    IF c = '地' AND k + 1 <= n AND cs[k + 1] = '下' THEN
      j := k + 2;
      WHILE j <= n AND shanyang_portable._shanyang_is_num_char(cs[j]) LOOP j := j + 1; END LOOP;
      IF j > k + 2 THEN
        tail_start := k;
        EXIT;
      END IF;
    END IF;
    IF c IN ('B', 'b') AND k > i THEN
      j := k + 1;
      WHILE j <= n AND shanyang_portable._shanyang_is_num_char(cs[j]) LOOP j := j + 1; END LOOP;
      t := shanyang_portable._shanyang_join(cs, k + 1, j - 1);
      IF t <> '' AND t = pg_catalog.regexp_replace(t, '[^0123456789]', '', 'g')
         AND (j > n OR cs[j] IN ('F', 'f', '樓', '-', '之')) THEN
        tail_start := k;
        EXIT;
      END IF;
    END IF;
    IF shanyang_portable._shanyang_is_num_char(c) AND NOT (k > i AND shanyang_portable._shanyang_is_num_char(cs[k - 1])) THEN
      -- read_num_pair
      j := k;
      WHILE j <= n AND shanyang_portable._shanyang_is_num_char(cs[j]) LOOP j := j + 1; END LOOP;
      IF j <= n AND cs[j] IN ('之', '-', '~', '～') THEN
        e := j + 1;
        WHILE e <= n AND shanyang_portable._shanyang_is_num_char(cs[e]) LOOP e := e + 1; END LOOP;
        IF e > j + 1 THEN
          j := e;
        END IF;
      END IF;
      IF j <= n AND cs[j] IN ('巷', '弄', '衖', '號', '樓', '楼', 'F', 'f') THEN
        tail_start := k;
        EXIT;
      END IF;
      IF j > n AND k > i THEN
        prev := cs[k - 1];
        IF prev IN ('路', '街', '道', '段', '里', '村') THEN
          tail_start := k;
          EXIT;
        END IF;
      END IF;
    END IF;
    k := k + 1;
  END LOOP;

  -- head region [i, head_end)
  IF tail_start IS NULL THEN
    head := cs[i:n];
  ELSE
    head := cs[i:tail_start - 1];
  END IF;
  hn := pg_catalog.cardinality(head);

  k_qu := NULL; k_other := NULL;
  FOR k IN 1..hn LOOP
    IF k_qu IS NULL AND head[k] = '區' THEN k_qu := k; END IF;
    IF k_other IS NULL AND head[k] IN ('鄉', '鎮', '市', '巿') THEN k_other := k; END IF;
  END LOOP;
  IF k_qu IS NOT NULL AND k_other IS NOT NULL THEN
    IF k_qu > k_other AND k_qu - k_other <= 3 THEN k_d := k_qu;
    ELSIF k_qu < k_other THEN k_d := k_qu;
    ELSE k_d := k_other;
    END IF;
  ELSIF k_qu IS NOT NULL THEN
    k_d := k_qu;
  ELSE
    k_d := k_other;
  END IF;
  IF k_d IS NOT NULL AND k_d >= 2 THEN
    d := pg_catalog.replace(shanyang_portable._shanyang_join(head, 1, k_d), '巿', '市');
    IF v_city IS NOT NULL THEN
      d := shanyang_portable._shanyang_norm_district(v_city, d);
    END IF;
    v_district := d;
    hpos := k_d + 1;
  END IF;
  -- village
  k_d := NULL;
  FOR k IN hpos..hn LOOP
    IF head[k] IN ('村', '里') THEN k_d := k; EXIT; END IF;
  END LOOP;
  IF k_d IS NOT NULL THEN
    road_before := false;
    FOR k IN hpos..k_d - 1 LOOP
      IF head[k] IN ('路', '街', '道') THEN road_before := true; EXIT; END IF;
    END LOOP;
    IF k_d > hpos AND NOT road_before THEN
      v_village := shanyang_portable._shanyang_join(head, hpos, k_d);
      hpos := k_d + 1;
    END IF;
  END IF;
  -- neighborhood
  k_d := NULL;
  FOR k IN hpos..hn LOOP
    IF head[k] = '鄰' THEN k_d := k; EXIT; END IF;
  END LOOP;
  IF k_d IS NOT NULL THEN
    t := shanyang_portable._shanyang_join(head, hpos, k_d - 1);
    found := t <> '';
    FOR k IN hpos..k_d - 1 LOOP
      IF NOT shanyang_portable._shanyang_is_num_char(head[k]) THEN found := false; END IF;
    END LOOP;
    IF found THEN
      v_neigh := shanyang_portable._shanyang_num_of(t);
      hpos := k_d + 1;
    END IF;
  END IF;
  -- road + section
  IF hpos <= hn THEN
    k := hn;  -- road_part end (inclusive), default whole remainder
    IF head[hn] = '段' THEN
      k := hn - 1;
      WHILE k > 1 AND shanyang_portable._shanyang_is_num_char(head[k - 1 + 0]) LOOP
        -- Rust: while k > 0 && is_num_char(rem[k-1]) { k -= 1 } with k starting at len-1 (0-based)
        k := k - 1;
      END LOOP;
      -- here k is 1-based index of first numeral? Let's recompute explicitly below
    END IF;
    IF head[hn] = '段' THEN
      -- 0-based: k0 = len-1; while k0 > 0 && num(rem[k0-1]) k0--. numeral run is rem[k0 .. len-2]
      k := hn - 1;  -- 1-based position of 段 is hn; 0-based len-1 = hn-1... use 0-based variable
      e := hn - 1;  -- k0
      WHILE e > 0 AND shanyang_portable._shanyang_is_num_char(head[e]) LOOP  -- rem[k0-1] is head 1-based index k0 = e
        e := e - 1;
      END LOOP;
      -- numerals occupy 0-based [e, len-2] i.e. 1-based [e+1, hn-1]; nonempty if e < len-1 = hn-1
      IF e < hn - 1 THEN
        t := shanyang_portable._shanyang_join(head, e + 1, hn - 1);
        v_section := shanyang_portable._shanyang_num_of(t);
        k := e;  -- road_part = rem[..k0] = 1-based [1, e]
      ELSE
        k := hn;
      END IF;
    ELSE
      k := hn;
    END IF;
    IF k >= hpos THEN
      v_road := shanyang_portable._shanyang_join(head, hpos, k);
    END IF;
  END IF;

  -- tail
  IF tail_start IS NOT NULL THEN
    i := tail_start;
  ELSE
    i := n + 1;
  END IF;
  WHILE i <= n LOOP
    c := cs[i];
    found := false;  -- 'continue' flag
    IF c = '地' AND i + 1 <= n AND cs[i + 1] = '下' THEN
      j := i + 2;
      WHILE j <= n AND shanyang_portable._shanyang_is_num_char(cs[j]) LOOP j := j + 1; END LOOP;
      t := shanyang_portable._shanyang_join(cs, i + 2, j - 1);
      IF t <> '' THEN
        j2 := j;
        IF j2 <= n AND cs[j2] IN ('樓', '楼') THEN j2 := j2 + 1; END IF;
        v_floor := -shanyang_portable._shanyang_num_of(t);
        i := j2;
        -- read_sub_floor
        IF v_sub_floor IS NULL AND i <= n AND cs[i] IN ('之', '-', '~', '～') THEN
          k := i + 1;
          WHILE k <= n AND shanyang_portable._shanyang_is_num_char(cs[k]) LOOP k := k + 1; END LOOP;
          IF k > i + 1 THEN
            v_sub_floor := shanyang_portable._shanyang_num_of(shanyang_portable._shanyang_join(cs, i + 1, k - 1));
            i := k;
          END IF;
        END IF;
        found := true;
      END IF;
    END IF;
    IF NOT found AND c IN ('B', 'b') AND v_number IS NOT NULL THEN
      j := i + 1;
      WHILE j <= n AND shanyang_portable._shanyang_is_num_char(cs[j]) LOOP j := j + 1; END LOOP;
      t := shanyang_portable._shanyang_join(cs, i + 1, j - 1);
      IF t <> '' AND t = pg_catalog.regexp_replace(t, '[^0123456789]', '', 'g') THEN
        j2 := j;
        IF j2 <= n AND cs[j2] IN ('F', 'f', '樓') THEN j2 := j2 + 1; END IF;
        v_floor := -shanyang_portable._shanyang_num_of(t);
        i := j2;
        IF v_sub_floor IS NULL AND i <= n AND cs[i] IN ('之', '-', '~', '～') THEN
          k := i + 1;
          WHILE k <= n AND shanyang_portable._shanyang_is_num_char(cs[k]) LOOP k := k + 1; END LOOP;
          IF k > i + 1 THEN
            v_sub_floor := shanyang_portable._shanyang_num_of(shanyang_portable._shanyang_join(cs, i + 1, k - 1));
            i := k;
          END IF;
        END IF;
        found := true;
      END IF;
    END IF;
    IF NOT found AND shanyang_portable._shanyang_is_num_char(c) THEN
      -- read_num_pair at i -> m, sub, j (j = position after pair)
      j := i;
      WHILE j <= n AND shanyang_portable._shanyang_is_num_char(cs[j]) LOOP j := j + 1; END LOOP;
      m := shanyang_portable._shanyang_join(cs, i, j - 1);
      sub := NULL;
      IF j <= n AND cs[j] IN ('之', '-', '~', '～') THEN
        e := j + 1;
        WHILE e <= n AND shanyang_portable._shanyang_is_num_char(cs[e]) LOOP e := e + 1; END LOOP;
        IF e > j + 1 THEN
          sub := shanyang_portable._shanyang_join(cs, j + 1, e - 1);
          j := e;
        END IF;
      END IF;
      IF j <= n THEN
        u := cs[j];
        IF u = '巷' AND v_lane IS NULL AND v_number IS NULL THEN
          v_lane := coalesce(shanyang_portable._shanyang_num_of(m)::text, m);
          i := j + 1; found := true;
        ELSIF u = '弄' AND v_alley IS NULL AND v_number IS NULL THEN
          v_alley := coalesce(shanyang_portable._shanyang_num_of(m)::text, m);
          i := j + 1; found := true;
        ELSIF u = '衖' AND v_sub_alley IS NULL AND v_number IS NULL THEN
          v_sub_alley := coalesce(shanyang_portable._shanyang_num_of(m)::text, m);
          i := j + 1; found := true;
        ELSIF u = '號' AND v_number IS NULL THEN
          v_number := coalesce(shanyang_portable._shanyang_num_of(m)::text, m);
          IF sub IS NOT NULL THEN
            v_sub_number := coalesce(shanyang_portable._shanyang_num_of(sub)::text, sub);
          END IF;
          i := j + 1;
          IF v_sub_number IS NULL AND i <= n AND cs[i] IN ('之', '-') THEN
            k := i + 1;
            WHILE k <= n AND shanyang_portable._shanyang_is_num_char(cs[k]) LOOP k := k + 1; END LOOP;
            IF k > i + 1 AND NOT (k <= n AND cs[k] IN ('樓', '楼', 'F', 'f')) THEN
              t := shanyang_portable._shanyang_join(cs, i + 1, k - 1);
              v_sub_number := coalesce(shanyang_portable._shanyang_num_of(t)::text, t);
              i := k;
            END IF;
          END IF;
          found := true;
        ELSIF u IN ('樓', '楼', 'F', 'f') AND v_floor IS NULL THEN
          v_floor := shanyang_portable._shanyang_num_of(m);
          IF sub IS NOT NULL THEN
            v_sub_floor := shanyang_portable._shanyang_num_of(sub);
          END IF;
          i := j + 1;
          IF v_sub_floor IS NULL THEN
            IF v_sub_floor IS NULL AND i <= n AND cs[i] IN ('之', '-', '~', '～') THEN
              k := i + 1;
              WHILE k <= n AND shanyang_portable._shanyang_is_num_char(cs[k]) LOOP k := k + 1; END LOOP;
              IF k > i + 1 THEN
                v_sub_floor := shanyang_portable._shanyang_num_of(shanyang_portable._shanyang_join(cs, i + 1, k - 1));
                i := k;
              END IF;
            END IF;
          END IF;
          found := true;
        ELSIF u IN ('室', '戶') AND v_room IS NULL THEN
          v_room := coalesce(shanyang_portable._shanyang_num_of(m)::text, m);
          i := j + 1; found := true;
        ELSIF u = '段' AND v_section IS NULL AND v_road IS NULL THEN
          v_section := shanyang_portable._shanyang_num_of(m);
          i := j + 1; found := true;
        END IF;
      END IF;
    END IF;
    IF found THEN
      CONTINUE;
    END IF;
    IF c <> '|' THEN
      rest_chars := rest_chars || c;
    END IF;
    i := i + 1;
  END LOOP;
  IF rest_chars <> '' THEN
    v_rest := rest_chars;
  END IF;

  RETURN pg_catalog.jsonb_build_object(
    'zip', v_zip, 'city', v_city, 'district', v_district, 'village', v_village,
    'neighborhood', v_neigh, 'road', v_road, 'section', v_section, 'lane', v_lane,
    'alley', v_alley, 'sub_alley', v_sub_alley, 'number', v_number, 'sub_number', v_sub_number,
    'floor', v_floor, 'sub_floor', v_sub_floor, 'room', v_room, 'rest', v_rest);
END;
$f$;

CREATE FUNCTION shanyang_portable.shanyang_parse_tw_address(addr text) RETURNS jsonb
LANGUAGE sql IMMUTABLE STRICT PARALLEL SAFE
SET search_path = pg_catalog, pg_temp
AS $f$
  SELECT shanyang_portable._shanyang_parse(addr)
$f$;

CREATE FUNCTION shanyang_portable.shanyang_normalize_tw_address(addr text) RETURNS text
LANGUAGE plpgsql IMMUTABLE STRICT PARALLEL SAFE
SET search_path = pg_catalog, pg_temp
AS $f$
DECLARE
  a jsonb := shanyang_portable._shanyang_parse(addr);
  s text := '';
  x bigint;
  t_sec text;
BEGIN
  s := coalesce(a->>'city', '') || coalesce(a->>'district', '') || coalesce(a->>'road', '');
  IF jsonb_typeof(a->'section') = 'number' THEN
    x := (a->>'section')::bigint;
    BEGIN
      t_sec := shanyang_portable.shanyang_tw_int_to_cn(x::integer);
    EXCEPTION WHEN OTHERS THEN
      t_sec := x::text;
    END;
    s := s || t_sec || '段';
  END IF;
  IF a->>'lane' IS NOT NULL THEN s := s || (a->>'lane') || '巷'; END IF;
  IF a->>'alley' IS NOT NULL THEN s := s || (a->>'alley') || '弄'; END IF;
  IF a->>'sub_alley' IS NOT NULL THEN s := s || (a->>'sub_alley') || '衖'; END IF;
  IF a->>'number' IS NOT NULL THEN
    s := s || (a->>'number') || '號';
    IF a->>'sub_number' IS NOT NULL THEN
      s := s || '之' || (a->>'sub_number');
      IF jsonb_typeof(a->'floor') = 'number' OR a->>'room' IS NOT NULL THEN
        s := s || ',';
      END IF;
    END IF;
  END IF;
  IF jsonb_typeof(a->'floor') = 'number' THEN
    x := (a->>'floor')::bigint;
    IF x < 0 THEN
      s := s || '地下' || (-x)::text || '樓';
    ELSE
      s := s || x::text || '樓';
    END IF;
    IF jsonb_typeof(a->'sub_floor') = 'number' THEN
      s := s || '之' || (a->>'sub_floor');
    END IF;
  END IF;
  IF a->>'room' IS NOT NULL THEN
    IF jsonb_typeof(a->'sub_floor') = 'number' THEN
      s := s || ',';
    END IF;
    s := s || (a->>'room') || '室';
  END IF;
  IF a->>'rest' IS NOT NULL THEN
    s := s || (a->>'rest');
  END IF;
  RETURN s;
END;
$f$;

CREATE FUNCTION shanyang_portable.shanyang_tw_address_key(addr text) RETURNS text
LANGUAGE sql IMMUTABLE STRICT PARALLEL SAFE
SET search_path = pg_catalog, pg_temp
AS $f$
  SELECT pg_catalog.concat_ws('|',
    coalesce(a->>'city', ''), coalesce(a->>'district', ''), coalesce(a->>'road', ''),
    coalesce(a->>'section', ''), coalesce(a->>'lane', ''), coalesce(a->>'alley', ''),
    coalesce(a->>'sub_alley', ''), coalesce(a->>'number', ''), coalesce(a->>'sub_number', ''),
    coalesce(a->>'floor', ''), coalesce(a->>'sub_floor', ''), coalesce(a->>'room', ''))
  FROM (SELECT shanyang_portable._shanyang_parse(addr) AS a) q
$f$;

-- =========================================================================
-- Layer 2 & 3 helpers
-- =========================================================================

-- Round half away from zero (Rust f64::round), then map -0 to +0.
CREATE FUNCTION shanyang_portable._shanyang_round_to(v double precision, digits integer) RETURNS double precision
LANGUAGE plpgsql IMMUTABLE STRICT PARALLEL SAFE
SET search_path = pg_catalog, pg_temp
AS $f$
DECLARE
  f double precision := pg_catalog.power(10::double precision, digits);
  x double precision := v * f;
  t double precision;
  fr double precision;
  r double precision;
BEGIN
  IF x::text IN ('NaN', 'Infinity', '-Infinity') THEN
    RETURN v;
  END IF;
  t := pg_catalog.trunc(x);
  fr := pg_catalog.abs(x - t);
  IF fr >= 0.5 THEN
    t := t + pg_catalog.sign(x);
  END IF;
  r := t / f;
  IF r = 0 THEN
    RETURN 0;
  END IF;
  RETURN r;
END;
$f$;

CREATE FUNCTION shanyang_portable._shanyang_finite(v double precision) RETURNS boolean
LANGUAGE sql IMMUTABLE STRICT PARALLEL SAFE
SET search_path = pg_catalog, pg_temp
AS $f$
  -- PostgreSQL considers NaN = NaN, so test the textual form
  SELECT v::text NOT IN ('NaN', 'Infinity', '-Infinity')
$f$;

CREATE FUNCTION shanyang_portable._shanyang_check_latlon(lat double precision, lon double precision) RETURNS void
LANGUAGE plpgsql IMMUTABLE STRICT PARALLEL SAFE
SET search_path = pg_catalog, pg_temp
AS $f$
BEGIN
  IF NOT shanyang_portable._shanyang_finite(lat) OR NOT shanyang_portable._shanyang_finite(lon) THEN
    RAISE EXCEPTION 'shanyang: latitude/longitude must be finite numbers' USING ERRCODE = '22023';
  END IF;
  IF NOT (lat >= -90 AND lat <= 90) THEN
    RAISE EXCEPTION 'shanyang: latitude out of range [-90, 90]: %', lat USING ERRCODE = '22023';
  END IF;
  IF NOT (lon >= -180 AND lon <= 180) THEN
    RAISE EXCEPTION 'shanyang: longitude out of range [-180, 180]: %', lon USING ERRCODE = '22023';
  END IF;
END;
$f$;

CREATE FUNCTION shanyang_portable._shanyang_check_zone(zone integer) RETURNS double precision
LANGUAGE plpgsql IMMUTABLE STRICT PARALLEL SAFE
SET search_path = pg_catalog, pg_temp
AS $f$
BEGIN
  IF zone IN (121, 119) THEN
    RETURN pg_catalog.radians(zone::double precision);
  END IF;
  RAISE EXCEPTION 'shanyang: zone must be 121 (Taiwan main island) or 119 (Penghu/Kinmen/Matsu), got %', zone USING ERRCODE = '22023';
END;
$f$;

-- Forward TM. Returns float8[2] = {x, y}.
CREATE FUNCTION shanyang_portable._shanyang_fwd(lat double precision, lon double precision, zone integer) RETURNS double precision[]
LANGUAGE plpgsql IMMUTABLE STRICT PARALLEL SAFE
SET search_path = pg_catalog, pg_temp
AS $f$
DECLARE
  a constant double precision := 6378137.0;
  b constant double precision := 6356752.314245;
  k0 constant double precision := 0.9999;
  lon0 double precision;
  e2 double precision;
  ep2 double precision;
  phi double precision;
  lam double precision;
  nn double precision;
  t double precision;
  c double precision;
  aa double precision;
  m double precision;
  x double precision;
  y double precision;
BEGIN
  lon0 := shanyang_portable._shanyang_check_zone(zone);
  PERFORM shanyang_portable._shanyang_check_latlon(lat, lon);
  e2 := (a * a - b * b) / (a * a);
  ep2 := (a * a - b * b) / (b * b);
  phi := pg_catalog.radians(lat);
  lam := pg_catalog.radians(lon);
  nn := a / pg_catalog.sqrt(1.0 - e2 * pg_catalog.power(pg_catalog.sin(phi), 2));
  t := pg_catalog.power(pg_catalog.tan(phi), 2);
  c := ep2 * pg_catalog.power(pg_catalog.cos(phi), 2);
  aa := (lam - lon0) * pg_catalog.cos(phi);
  m := a * ((1.0 - e2 / 4.0 - 3.0 * e2 * e2 / 64.0 - 5.0 * e2 * e2 * e2 / 256.0) * phi
      - (3.0 * e2 / 8.0 + 3.0 * e2 * e2 / 32.0 + 45.0 * e2 * e2 * e2 / 1024.0) * pg_catalog.sin(2.0 * phi)
      + (15.0 * e2 * e2 / 256.0 + 45.0 * e2 * e2 * e2 / 1024.0) * pg_catalog.sin(4.0 * phi)
      - (35.0 * e2 * e2 * e2 / 3072.0) * pg_catalog.sin(6.0 * phi));
  x := 250000.0 + k0 * nn * (aa + (1.0 - t + c) * pg_catalog.power(aa, 3) / 6.0
      + (5.0 - 18.0 * t + t * t + 72.0 * c - 58.0 * ep2) * pg_catalog.power(aa, 5) / 120.0);
  y := 0.0 + k0 * (m + nn * pg_catalog.tan(phi) * (aa * aa / 2.0
      + (5.0 - t + 9.0 * c + 4.0 * c * c) * pg_catalog.power(aa, 4) / 24.0
      + (61.0 - 58.0 * t + t * t + 600.0 * c - 330.0 * ep2) * pg_catalog.power(aa, 6) / 720.0));
  RETURN ARRAY[x, y];
END;
$f$;

-- Inverse TM with up to 3 Newton refinement steps. Returns {lat, lon}.
CREATE FUNCTION shanyang_portable._shanyang_inv(x double precision, y double precision, zone integer) RETURNS double precision[]
LANGUAGE plpgsql IMMUTABLE STRICT PARALLEL SAFE
SET search_path = pg_catalog, pg_temp
AS $f$
DECLARE
  a constant double precision := 6378137.0;
  b constant double precision := 6356752.314245;
  k0 constant double precision := 0.9999;
  lon0 double precision;
  e2 double precision;
  ep2 double precision;
  e1 double precision;
  m double precision;
  mu double precision;
  p1 double precision;
  c1 double precision;
  t1 double precision;
  s2 double precision;
  n1 double precision;
  r1 double precision;
  d double precision;
  phi double precision;
  lam double precision;
  lat double precision;
  lon double precision;
  f double precision[];
  fl double precision[];
  fo double precision[];
  ex double precision;
  ey double precision;
  h constant double precision := 1e-6;
  a11 double precision; a21 double precision; a12 double precision; a22 double precision;
  det double precision;
  step integer;
BEGIN
  lon0 := shanyang_portable._shanyang_check_zone(zone);
  IF NOT shanyang_portable._shanyang_finite(x) OR NOT shanyang_portable._shanyang_finite(y) THEN
    RAISE EXCEPTION 'shanyang: x/y must be finite numbers' USING ERRCODE = '22023';
  END IF;
  e2 := (a * a - b * b) / (a * a);
  ep2 := (a * a - b * b) / (b * b);
  e1 := (1.0 - pg_catalog.sqrt(1.0 - e2)) / (1.0 + pg_catalog.sqrt(1.0 - e2));
  m := (y - 0.0) / k0;
  mu := m / (a * (1.0 - e2 / 4.0 - 3.0 * e2 * e2 / 64.0 - 5.0 * e2 * e2 * e2 / 256.0));
  p1 := mu
      + (3.0 * e1 / 2.0 - 27.0 * pg_catalog.power(e1, 3) / 32.0) * pg_catalog.sin(2.0 * mu)
      + (21.0 * e1 * e1 / 16.0 - 55.0 * pg_catalog.power(e1, 4) / 32.0) * pg_catalog.sin(4.0 * mu)
      + (151.0 * pg_catalog.power(e1, 3) / 96.0) * pg_catalog.sin(6.0 * mu)
      + (1097.0 * pg_catalog.power(e1, 4) / 512.0) * pg_catalog.sin(8.0 * mu);
  c1 := ep2 * pg_catalog.power(pg_catalog.cos(p1), 2);
  t1 := pg_catalog.power(pg_catalog.tan(p1), 2);
  s2 := pg_catalog.power(pg_catalog.sin(p1), 2);
  n1 := a / pg_catalog.sqrt(1.0 - e2 * s2);
  r1 := a * (1.0 - e2) / pg_catalog.power(1.0 - e2 * s2, 1.5);
  d := (x - 250000.0) / (n1 * k0);
  phi := p1 - (n1 * pg_catalog.tan(p1) / r1)
      * (d * d / 2.0 - (5.0 + 3.0 * t1 + 10.0 * c1 - 4.0 * c1 * c1 - 9.0 * ep2) * pg_catalog.power(d, 4) / 24.0
         + (61.0 + 90.0 * t1 + 298.0 * c1 + 45.0 * t1 * t1 - 252.0 * ep2 - 3.0 * c1 * c1) * pg_catalog.power(d, 6) / 720.0);
  lam := lon0
      + (d - (1.0 + 2.0 * t1 + c1) * pg_catalog.power(d, 3) / 6.0
         + (5.0 - 2.0 * c1 + 28.0 * t1 - 3.0 * c1 * c1 + 8.0 * ep2 + 24.0 * t1 * t1) * pg_catalog.power(d, 5) / 120.0)
         / pg_catalog.cos(p1);
  lat := pg_catalog.degrees(phi);
  lon := pg_catalog.degrees(lam);
  FOR step IN 1..3 LOOP
    f := shanyang_portable._shanyang_fwd(lat, lon, zone);
    ex := x - f[1];
    ey := y - f[2];
    EXIT WHEN pg_catalog.abs(ex) < 1e-9 AND pg_catalog.abs(ey) < 1e-9;
    fl := shanyang_portable._shanyang_fwd(lat + h, lon, zone);
    fo := shanyang_portable._shanyang_fwd(lat, lon + h, zone);
    a11 := (fl[1] - f[1]) / h;
    a21 := (fl[2] - f[2]) / h;
    a12 := (fo[1] - f[1]) / h;
    a22 := (fo[2] - f[2]) / h;
    det := a11 * a22 - a12 * a21;
    EXIT WHEN det = 0.0;
    lat := lat + (ex * a22 - a12 * ey) / det;
    lon := lon + (a11 * ey - ex * a21) / det;
  END LOOP;
  RETURN ARRAY[lat, lon];
END;
$f$;

CREATE FUNCTION shanyang_portable.shanyang_twd97_to_wgs84(x double precision, y double precision, zone integer DEFAULT 121) RETURNS jsonb
LANGUAGE plpgsql IMMUTABLE STRICT PARALLEL SAFE
SET search_path = pg_catalog, pg_temp
AS $f$
DECLARE
  r double precision[];
BEGIN
  r := shanyang_portable._shanyang_inv(x, y, zone);
  RETURN ('{"lat": ' || shanyang_portable._shanyang_ftext(shanyang_portable._shanyang_round_to(r[1], 9))::text || ', "lon": ' || shanyang_portable._shanyang_ftext(shanyang_portable._shanyang_round_to(r[2], 9))::text || '}')::jsonb;
END;
$f$;

CREATE FUNCTION shanyang_portable.shanyang_wgs84_to_twd97(lat double precision, lon double precision, zone integer DEFAULT 121) RETURNS jsonb
LANGUAGE plpgsql IMMUTABLE STRICT PARALLEL SAFE
SET search_path = pg_catalog, pg_temp
AS $f$
DECLARE
  r double precision[];
BEGIN
  r := shanyang_portable._shanyang_fwd(lat, lon, zone);
  RETURN ('{"x": ' || shanyang_portable._shanyang_ftext(shanyang_portable._shanyang_round_to(r[1], 4))::text || ', "y": ' || shanyang_portable._shanyang_ftext(shanyang_portable._shanyang_round_to(r[2], 4))::text || '}')::jsonb;
END;
$f$;

CREATE FUNCTION shanyang_portable.shanyang_tw_in_bounds(lat double precision, lon double precision) RETURNS boolean
LANGUAGE sql IMMUTABLE STRICT PARALLEL SAFE
SET search_path = pg_catalog, pg_temp
AS $f$
  SELECT shanyang_portable._shanyang_finite(lat) AND shanyang_portable._shanyang_finite(lon) AND (
       (lat >= 21.80 AND lat <= 25.40 AND lon >= 119.90 AND lon <= 122.10)
    OR (lat >= 23.10 AND lat <= 23.85 AND lon >= 119.30 AND lon <= 119.75)
    OR (lat >= 24.35 AND lat <= 24.55 AND lon >= 118.20 AND lon <= 118.55)
    OR (lat >= 25.90 AND lat <= 26.40 AND lon >= 119.85 AND lon <= 120.55)
    OR (lat >= 20.60 AND lat <= 20.80 AND lon >= 116.65 AND lon <= 116.80)
    OR (lat >= 10.30 AND lat <= 10.45 AND lon >= 114.30 AND lon <= 114.45))
$f$;

-- Rust str::trim(): strip Unicode White_Space from both ends.
CREATE FUNCTION shanyang_portable._shanyang_trim(s text) RETURNS text
LANGUAGE sql IMMUTABLE STRICT PARALLEL SAFE
SET search_path = pg_catalog, pg_temp
AS $f$
  SELECT pg_catalog.btrim(s, E' \t\n\x0B\f\r' || chr(133) || chr(160) || chr(5760) ||
    chr(8192) || chr(8193) || chr(8194) || chr(8195) || chr(8196) || chr(8197) || chr(8198) ||
    chr(8199) || chr(8200) || chr(8201) || chr(8202) || chr(8232) || chr(8233) || chr(8239) ||
    chr(8287) || chr(12288))
$f$;

CREATE FUNCTION shanyang_portable.shanyang_dms_to_dd(dms text) RETURNS double precision
LANGUAGE plpgsql IMMUTABLE STRICT PARALLEL SAFE
SET search_path = pg_catalog, pg_temp
AS $f$
DECLARE
  cs text[];
  n integer;
  i integer := 1;
  s0 integer;
  dot boolean;
  t text;
  sign double precision := 1.0;
  hemi text := NULL;
  deg double precision;
  deg_is_int boolean;
  minutes double precision := 0.0;
  seconds double precision := 0.0;
  have_min boolean := false;
  v double precision;
  lim double precision;
  rest text;
BEGIN
  cs := shanyang_portable._shanyang_chars(shanyang_portable._shanyang_trim(shanyang_portable._shanyang_halfwidth(dms)));
  n := pg_catalog.cardinality(cs);
  WHILE i <= n AND shanyang_portable._shanyang_is_ws(cs[i]) LOOP i := i + 1; END LOOP;
  IF i <= n AND cs[i] IN ('-', '+') THEN
    IF cs[i] = '-' THEN sign := -1.0; END IF;
    i := i + 1;
  END IF;
  WHILE i <= n AND shanyang_portable._shanyang_is_ws(cs[i]) LOOP i := i + 1; END LOOP;
  IF i <= n AND pg_catalog.upper(cs[i]) IN ('N', 'S', 'E', 'W') AND pg_catalog.ascii(cs[i]) < 128 THEN
    hemi := pg_catalog.upper(cs[i]);
    i := i + 1;
  END IF;
  WHILE i <= n AND shanyang_portable._shanyang_is_ws(cs[i]) LOOP i := i + 1; END LOOP;
  -- read_number
  s0 := i; dot := false;
  WHILE i <= n AND (shanyang_portable._shanyang_is_ascii_digit(cs[i]) OR (cs[i] = '.' AND NOT dot)) LOOP
    IF cs[i] = '.' THEN dot := true; END IF;
    i := i + 1;
  END LOOP;
  IF i = s0 THEN
    RAISE EXCEPTION 'shanyang: invalid DMS: no degrees in %', pg_catalog.quote_nullable(dms) USING ERRCODE = '22023';
  END IF;
  t := shanyang_portable._shanyang_join(cs, s0, i - 1);
  BEGIN
    deg := t::double precision;
  EXCEPTION WHEN OTHERS THEN
    RAISE EXCEPTION 'shanyang: invalid DMS: no degrees in %', pg_catalog.quote_nullable(dms) USING ERRCODE = '22023';
  END;
  deg_is_int := NOT ('.' = ANY (cs[1:i - 1]));
  WHILE i <= n AND shanyang_portable._shanyang_is_ws(cs[i]) LOOP i := i + 1; END LOOP;
  IF i <= n AND cs[i] IN ('°', 'd', 'D', '度') THEN i := i + 1; END IF;
  WHILE i <= n AND shanyang_portable._shanyang_is_ws(cs[i]) LOOP i := i + 1; END LOOP;
  IF i <= n AND shanyang_portable._shanyang_is_ascii_digit(cs[i]) THEN
    IF NOT deg_is_int THEN
      RAISE EXCEPTION 'shanyang: invalid DMS: fractional degrees followed by more numbers in %', pg_catalog.quote_nullable(dms) USING ERRCODE = '22023';
    END IF;
    s0 := i; dot := false;
    WHILE i <= n AND (shanyang_portable._shanyang_is_ascii_digit(cs[i]) OR (cs[i] = '.' AND NOT dot)) LOOP
      IF cs[i] = '.' THEN dot := true; END IF;
      i := i + 1;
    END LOOP;
    minutes := shanyang_portable._shanyang_join(cs, s0, i - 1)::double precision;
    have_min := true;
    WHILE i <= n AND shanyang_portable._shanyang_is_ws(cs[i]) LOOP i := i + 1; END LOOP;
    IF i <= n AND cs[i] IN ('''', '′', 'm', 'M', '分') THEN i := i + 1; END IF;
    WHILE i <= n AND shanyang_portable._shanyang_is_ws(cs[i]) LOOP i := i + 1; END LOOP;
    IF i <= n AND shanyang_portable._shanyang_is_ascii_digit(cs[i]) THEN
      s0 := i; dot := false;
      WHILE i <= n AND (shanyang_portable._shanyang_is_ascii_digit(cs[i]) OR (cs[i] = '.' AND NOT dot)) LOOP
        IF cs[i] = '.' THEN dot := true; END IF;
        i := i + 1;
      END LOOP;
      seconds := shanyang_portable._shanyang_join(cs, s0, i - 1)::double precision;
      WHILE i <= n AND shanyang_portable._shanyang_is_ws(cs[i]) LOOP i := i + 1; END LOOP;
      -- 'S' is never consumed as a seconds mark (it is the south hemisphere letter), as in Rust
      IF i <= n AND cs[i] IN ('"', '″', '”', 's', '秒') THEN
        i := i + 1;
      END IF;
    END IF;
  END IF;
  WHILE i <= n AND shanyang_portable._shanyang_is_ws(cs[i]) LOOP i := i + 1; END LOOP;
  IF i <= n AND pg_catalog.upper(cs[i]) IN ('N', 'S', 'E', 'W') AND pg_catalog.ascii(cs[i]) < 128 THEN
    IF hemi IS NOT NULL THEN
      RAISE EXCEPTION 'shanyang: invalid DMS: duplicate hemisphere in %', pg_catalog.quote_nullable(dms) USING ERRCODE = '22023';
    END IF;
    hemi := pg_catalog.upper(cs[i]);
    i := i + 1;
  END IF;
  WHILE i <= n AND shanyang_portable._shanyang_is_ws(cs[i]) LOOP i := i + 1; END LOOP;
  IF i <= n THEN
    rest := shanyang_portable._shanyang_join(cs, i, n);
    RAISE EXCEPTION 'shanyang: invalid DMS: unexpected % in %', pg_catalog.quote_nullable(rest), pg_catalog.quote_nullable(dms) USING ERRCODE = '22023';
  END IF;
  IF have_min AND minutes >= 60.0 THEN
    RAISE EXCEPTION 'shanyang: invalid DMS: minutes must be < 60 in %', pg_catalog.quote_nullable(dms) USING ERRCODE = '22023';
  END IF;
  IF seconds >= 60.0 THEN
    RAISE EXCEPTION 'shanyang: invalid DMS: seconds must be < 60 in %', pg_catalog.quote_nullable(dms) USING ERRCODE = '22023';
  END IF;
  IF deg < 0.0 THEN
    RAISE EXCEPTION 'shanyang: invalid DMS' USING ERRCODE = '22023';
  END IF;
  v := deg + minutes / 60.0 + seconds / 3600.0;
  IF hemi IS NOT NULL THEN
    IF hemi IN ('S', 'W') THEN
      IF sign < 0.0 THEN
        RAISE EXCEPTION 'shanyang: invalid DMS: both ''-'' and % in %', hemi, pg_catalog.quote_nullable(dms) USING ERRCODE = '22023';
      END IF;
      v := -v;
    END IF;
    lim := CASE WHEN hemi IN ('N', 'S') THEN 90.0 ELSE 180.0 END;
    IF pg_catalog.abs(v) > lim THEN
      RAISE EXCEPTION 'shanyang: DMS value out of range for %: %', hemi, pg_catalog.quote_nullable(dms) USING ERRCODE = '22023';
    END IF;
  END IF;
  v := v * sign;
  IF pg_catalog.abs(v) > 180.0 THEN
    RAISE EXCEPTION 'shanyang: DMS value out of range: %', pg_catalog.quote_nullable(dms) USING ERRCODE = '22023';
  END IF;
  RETURN shanyang_portable._shanyang_round_to(v, 10);
END;
$f$;

-- =========================================================================
-- Layer 3
-- =========================================================================

CREATE FUNCTION shanyang_portable.shanyang_haversine_m(lat1 double precision, lon1 double precision, lat2 double precision, lon2 double precision) RETURNS double precision
LANGUAGE plpgsql IMMUTABLE STRICT PARALLEL SAFE
SET search_path = pg_catalog, pg_temp
AS $f$
DECLARE
  r constant double precision := 6371008.8;
  p1 double precision;
  p2 double precision;
  dp double precision;
  dl double precision;
  hh double precision;
BEGIN
  PERFORM shanyang_portable._shanyang_check_latlon(lat1, lon1);
  PERFORM shanyang_portable._shanyang_check_latlon(lat2, lon2);
  p1 := pg_catalog.radians(lat1);
  p2 := pg_catalog.radians(lat2);
  dp := pg_catalog.radians(lat2 - lat1);
  dl := pg_catalog.radians(lon2 - lon1);
  hh := pg_catalog.power(pg_catalog.sin(dp / 2.0), 2) + pg_catalog.cos(p1) * pg_catalog.cos(p2) * pg_catalog.power(pg_catalog.sin(dl / 2.0), 2);
  hh := LEAST(hh, 1.0);
  RETURN 2.0 * r * pg_catalog.asin(pg_catalog.sqrt(hh));
END;
$f$;

CREATE FUNCTION shanyang_portable.shanyang_bearing_deg(lat1 double precision, lon1 double precision, lat2 double precision, lon2 double precision) RETURNS double precision
LANGUAGE plpgsql IMMUTABLE STRICT PARALLEL SAFE
SET search_path = pg_catalog, pg_temp
AS $f$
DECLARE
  p1 double precision;
  p2 double precision;
  dl double precision;
  yy double precision;
  xx double precision;
  b double precision;
BEGIN
  PERFORM shanyang_portable._shanyang_check_latlon(lat1, lon1);
  PERFORM shanyang_portable._shanyang_check_latlon(lat2, lon2);
  p1 := pg_catalog.radians(lat1);
  p2 := pg_catalog.radians(lat2);
  dl := pg_catalog.radians(lon2 - lon1);
  yy := pg_catalog.sin(dl) * pg_catalog.cos(p2);
  xx := pg_catalog.cos(p1) * pg_catalog.sin(p2) - pg_catalog.sin(p1) * pg_catalog.cos(p2) * pg_catalog.cos(dl);
  b := pg_catalog.degrees(pg_catalog.atan2(yy, xx));
  b := b + 360.0;
  b := b - pg_catalog.trunc(b / 360.0) * 360.0;  -- fmod, as Rust float %
  IF b >= 360.0 THEN
    b := b - 360.0;
  END IF;
  RETURN b;
END;
$f$;

CREATE FUNCTION shanyang_portable.shanyang_bbox_deg(lat double precision, lon double precision, radius_m double precision) RETURNS jsonb
LANGUAGE plpgsql IMMUTABLE STRICT PARALLEL SAFE
SET search_path = pg_catalog, pg_temp
AS $f$
DECLARE
  r constant double precision := 6371008.8;
  dlat double precision;
  min_lat double precision;
  max_lat double precision;
  min_lon double precision;
  max_lon double precision;
  max_abs double precision;
  coslat double precision;
  dlon double precision;
BEGIN
  PERFORM shanyang_portable._shanyang_check_latlon(lat, lon);
  IF NOT shanyang_portable._shanyang_finite(radius_m) OR radius_m < 0.0 THEN
    RAISE EXCEPTION 'shanyang: radius_m must be >= 0, got %', radius_m USING ERRCODE = '22023';
  END IF;
  dlat := pg_catalog.degrees(radius_m / r);
  min_lat := GREATEST(lat - dlat, -90.0);
  max_lat := LEAST(lat + dlat, 90.0);
  IF min_lat <= -90.0 OR max_lat >= 90.0 THEN
    min_lon := -180.0; max_lon := 180.0;
  ELSE
    max_abs := GREATEST(pg_catalog.abs(lat), pg_catalog.abs(min_lat), pg_catalog.abs(max_lat));
    coslat := pg_catalog.cos(pg_catalog.radians(max_abs));
    dlon := pg_catalog.degrees(radius_m / (r * coslat));
    IF dlon >= 180.0 THEN
      min_lon := -180.0; max_lon := 180.0;
    ELSE
      min_lon := lon - dlon; max_lon := lon + dlon;
    END IF;
  END IF;
  RETURN ('{' || '"min_lat": ' || shanyang_portable._shanyang_ftext(shanyang_portable._shanyang_round_to(min_lat, 9))::text || ', ' || '"max_lat": ' || shanyang_portable._shanyang_ftext(shanyang_portable._shanyang_round_to(max_lat, 9))::text || ', ' || '"min_lon": ' || shanyang_portable._shanyang_ftext(shanyang_portable._shanyang_round_to(min_lon, 9))::text || ', ' || '"max_lon": ' || shanyang_portable._shanyang_ftext(shanyang_portable._shanyang_round_to(max_lon, 9))::text || '}')::jsonb;
END;
$f$;

CREATE FUNCTION shanyang_portable.shanyang_point_in_polygon(lat double precision, lon double precision, polygon jsonb) RETURNS boolean
LANGUAGE plpgsql IMMUTABLE STRICT PARALLEL SAFE
SET search_path = pg_catalog, pg_temp
AS $f$
DECLARE
  eps constant double precision := 1e-12;
  nv integer;
  k integer;
  vtx jsonb;
  ta text;
  tb text;
  la double precision;
  lo double precision;
  plat double precision[];
  plon double precision[];
  np integer;
  px double precision;
  py double precision;
  ax double precision; ay double precision; bx double precision; byy double precision;
  cross_ double precision;
  len double precision;
  dot double precision;
  l2 double precision;
  inside boolean := false;
  xint double precision;
BEGIN
  -- pgrx converts the jsonb argument to serde_json::Value before the body runs, so a number
  -- outside the f64 range fails with XX000 before any argument validation.
  IF pg_catalog.strpos(polygon::text, 'e') > 0 OR pg_catalog.length(polygon::text) > 300 THEN
    FOR vtx IN SELECT q.v FROM pg_catalog.jsonb_path_query(polygon, 'strict $.**') AS q(v) LOOP
      IF jsonb_typeof(vtx) = 'number' AND pg_catalog.abs((vtx #>> '{}')::numeric) > 1.7976931348623157e308 THEN
        RAISE EXCEPTION 'error converting JSON to f64: number out of range' USING ERRCODE = 'XX000';
      END IF;
    END LOOP;
  END IF;
  PERFORM shanyang_portable._shanyang_check_latlon(lat, lon);
  IF jsonb_typeof(polygon) <> 'array' THEN
    RAISE EXCEPTION 'shanyang: polygon must be a JSON array of [lat, lon] pairs' USING ERRCODE = '22023';
  END IF;
  nv := jsonb_array_length(polygon);
  plat := ARRAY[]::double precision[];
  plon := ARRAY[]::double precision[];
  FOR k IN 0..nv - 1 LOOP
    vtx := polygon -> k;
    IF jsonb_typeof(vtx) <> 'array' THEN
      RAISE EXCEPTION 'shanyang: polygon vertex % must be a [lat, lon] array', k USING ERRCODE = '22023';
    END IF;
    IF jsonb_array_length(vtx) <> 2 THEN
      RAISE EXCEPTION 'shanyang: polygon vertex % must have exactly 2 numbers', k USING ERRCODE = '22023';
    END IF;
    IF jsonb_typeof(vtx -> 0) <> 'number' THEN
      RAISE EXCEPTION 'shanyang: polygon vertex % latitude must be a number', k USING ERRCODE = '22023';
    END IF;
    IF jsonb_typeof(vtx -> 1) <> 'number' THEN
      RAISE EXCEPTION 'shanyang: polygon vertex % longitude must be a number', k USING ERRCODE = '22023';
    END IF;
    ta := vtx ->> 0;
    tb := vtx ->> 1;
    BEGIN
      la := ta::double precision;
    EXCEPTION WHEN OTHERS THEN
      IF pg_catalog.abs(ta::numeric) > 1.7976931348623157e308 THEN
        RAISE EXCEPTION 'error converting JSON to f64: number out of range' USING ERRCODE = 'XX000';
      END IF;
      RAISE EXCEPTION 'shanyang: polygon vertex % latitude must be a number', k USING ERRCODE = '22023';
    END;
    BEGIN
      lo := tb::double precision;
    EXCEPTION WHEN OTHERS THEN
      IF pg_catalog.abs(tb::numeric) > 1.7976931348623157e308 THEN
        RAISE EXCEPTION 'error converting JSON to f64: number out of range' USING ERRCODE = 'XX000';
      END IF;
      RAISE EXCEPTION 'shanyang: polygon vertex % longitude must be a number', k USING ERRCODE = '22023';
    END;
    BEGIN
      PERFORM shanyang_portable._shanyang_check_latlon(la, lo);
    EXCEPTION WHEN SQLSTATE '22023' THEN
      RAISE EXCEPTION 'shanyang: polygon vertex %: %', k, pg_catalog.substr(SQLERRM, 11) USING ERRCODE = '22023';
    END;
    plat := plat || la;
    plon := plon || lo;
  END LOOP;
  np := pg_catalog.cardinality(plat);
  IF np >= 2 AND plat[1] = plat[np] AND plon[1] = plon[np] THEN
    np := np - 1;
  END IF;
  IF np < 3 THEN
    RAISE EXCEPTION 'shanyang: polygon must have at least 3 distinct vertices, got %', np USING ERRCODE = '22023';
  END IF;
  px := lon;
  py := lat;
  FOR k IN 1..np LOOP
    ay := plat[k]; ax := plon[k];
    IF k < np THEN byy := plat[k + 1]; bx := plon[k + 1]; ELSE byy := plat[1]; bx := plon[1]; END IF;
    -- on_segment
    cross_ := (bx - ax) * (py - ay) - (byy - ay) * (px - ax);
    len := GREATEST(pg_catalog.sqrt(pg_catalog.power(bx - ax, 2) + pg_catalog.power(byy - ay, 2)), 1e-300);
    IF pg_catalog.abs(cross_ / len) <= eps THEN
      dot := (px - ax) * (bx - ax) + (py - ay) * (byy - ay);
      l2 := pg_catalog.power(bx - ax, 2) + pg_catalog.power(byy - ay, 2);
      IF dot >= -eps AND dot <= l2 + eps THEN
        RETURN true;
      END IF;
    END IF;
    IF (ay > py) <> (byy > py) THEN
      xint := ax + (py - ay) * (bx - ax) / (byy - ay);
      IF px < xint THEN
        inside := NOT inside;
      END IF;
    END IF;
  END LOOP;
  RETURN inside;
END;
$f$;

CREATE FUNCTION shanyang_portable.shanyang_geohash_encode(lat double precision, lon double precision, "precision" integer DEFAULT 7) RETURNS text
LANGUAGE plpgsql IMMUTABLE STRICT PARALLEL SAFE
SET search_path = pg_catalog, pg_temp
AS $f$
DECLARE
  b32 constant text := '0123456789bcdefghjkmnpqrstuvwxyz';
  lat_min double precision := -90.0; lat_max double precision := 90.0;
  lon_min double precision := -180.0; lon_max double precision := 180.0;
  out text := '';
  bit integer := 0;
  ch integer := 0;
  even boolean := true;
  mid double precision;
BEGIN
  PERFORM shanyang_portable._shanyang_check_latlon(lat, lon);
  IF "precision" < 1 OR "precision" > 12 THEN
    RAISE EXCEPTION 'shanyang: precision must be between 1 and 12, got %', "precision" USING ERRCODE = '22023';
  END IF;
  WHILE pg_catalog.length(out) < "precision" LOOP
    IF even THEN
      mid := (lon_min + lon_max) / 2.0;
      IF lon >= mid THEN ch := ch * 2 + 1; lon_min := mid; ELSE ch := ch * 2; lon_max := mid; END IF;
    ELSE
      mid := (lat_min + lat_max) / 2.0;
      IF lat >= mid THEN ch := ch * 2 + 1; lat_min := mid; ELSE ch := ch * 2; lat_max := mid; END IF;
    END IF;
    even := NOT even;
    bit := bit + 1;
    IF bit = 5 THEN
      out := out || pg_catalog.substr(b32, ch + 1, 1);
      bit := 0;
      ch := 0;
    END IF;
  END LOOP;
  RETURN out;
END;
$f$;

CREATE FUNCTION shanyang_portable.shanyang_geohash_decode(hash text) RETURNS jsonb
LANGUAGE plpgsql IMMUTABLE STRICT PARALLEL SAFE
SET search_path = pg_catalog, pg_temp
AS $f$
DECLARE
  b32 constant text := '0123456789bcdefghjkmnpqrstuvwxyz';
  h text;
  hb bytea;
  len integer;
  lat_min double precision := -90.0; lat_max double precision := 90.0;
  lon_min double precision := -180.0; lon_max double precision := 180.0;
  even boolean := true;
  k integer;
  bb integer;
  idx integer;
  bit integer;
  mid double precision;
BEGIN
  h := pg_catalog.translate(shanyang_portable._shanyang_trim(hash), 'ABCDEFGHIJKLMNOPQRSTUVWXYZ', 'abcdefghijklmnopqrstuvwxyz');
  len := pg_catalog.length(h);
  IF len = 0 OR len > 12 THEN
    RAISE EXCEPTION 'shanyang: geohash length must be between 1 and 12, got %', len USING ERRCODE = '22023';
  END IF;
  hb := pg_catalog.convert_to(h, 'UTF8');
  FOR k IN 0..pg_catalog.octet_length(hb) - 1 LOOP
    bb := pg_catalog.get_byte(hb, k);
    idx := CASE WHEN bb < 128 THEN pg_catalog.strpos(b32, pg_catalog.chr(bb)) ELSE 0 END;
    IF idx = 0 THEN
      RAISE EXCEPTION 'shanyang: invalid geohash character' USING ERRCODE = '22023';
    END IF;
    idx := idx - 1;
    FOR bit IN REVERSE 4..0 LOOP
      IF even THEN
        mid := (lon_min + lon_max) / 2.0;
        IF ((idx >> bit) & 1) = 1 THEN lon_min := mid; ELSE lon_max := mid; END IF;
      ELSE
        mid := (lat_min + lat_max) / 2.0;
        IF ((idx >> bit) & 1) = 1 THEN lat_min := mid; ELSE lat_max := mid; END IF;
      END IF;
      even := NOT even;
    END LOOP;
  END LOOP;
  RETURN ('{' || '"lat": ' || shanyang_portable._shanyang_ftext(shanyang_portable._shanyang_round_to((lat_min + lat_max) / 2.0, 9))::text || ', ' || '"lon": ' || shanyang_portable._shanyang_ftext(shanyang_portable._shanyang_round_to((lon_min + lon_max) / 2.0, 9))::text || ', ' || '"min_lat": ' || shanyang_portable._shanyang_ftext(shanyang_portable._shanyang_round_to(lat_min, 9))::text || ', ' || '"max_lat": ' || shanyang_portable._shanyang_ftext(shanyang_portable._shanyang_round_to(lat_max, 9))::text || ', ' || '"min_lon": ' || shanyang_portable._shanyang_ftext(shanyang_portable._shanyang_round_to(lon_min, 9))::text || ', ' || '"max_lon": ' || shanyang_portable._shanyang_ftext(shanyang_portable._shanyang_round_to(lon_max, 9))::text || '}')::jsonb;
END;
$f$;

-- Text of a float8 as serde_json writes it into JSON: PostgreSQL's shortest output, with
-- ".0" appended when the value is integral, and exponent notation without '+' (1e16, 1e-7).
CREATE FUNCTION shanyang_portable._shanyang_ftext(v double precision) RETURNS text
LANGUAGE plpgsql IMMUTABLE STRICT PARALLEL SAFE
SET search_path = pg_catalog, pg_temp
AS $f$
DECLARE
  t text := v::text;
BEGIN
  IF t IN ('NaN', 'Infinity', '-Infinity') THEN
    RETURN 'null';
  END IF;
  t := pg_catalog.replace(t, 'e+', 'e');
  IF pg_catalog.strpos(t, '.') = 0 AND pg_catalog.strpos(t, 'e') = 0 THEN
    t := t || '.0';
  END IF;
  RETURN t;
END;
$f$;


COMMIT;
