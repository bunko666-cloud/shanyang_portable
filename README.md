# 台灣長鬃山羊可攜版（shanyang_portable）

<p align="center">
  <img src="assets/shanyang-logo.png" alt="台灣長鬃山羊 shanyang_portable Logo" width="220" />
</p>

<p align="center">
  <img src="assets/shanyang-hero.png" alt="台灣長鬃山羊 shanyang_portable — 純 SQL / PL/pgSQL 台灣門牌正規化、TWD97 座標轉換與輕量空間運算" width="760" />
</p>

**台灣野生動物 × PostgreSQL 擴充家族第 9 號成員（純 SQL / PL/pgSQL 可攜版）**

Rust / `pgrx` 擴充 **[shanyang（台灣長鬃山羊）](https://github.com/bunko666-cloud/shanyang) 0.1.0** 的純 SQL / PL/pgSQL 可攜版：台灣門牌拆解與正規化、TWD97 TM2 二度分帶與 WGS84 座標互轉、免 PostGIS 的輕量空間運算（距離、方位角、外接矩形、點在多邊形內、Geohash）。

適用於無法上傳 C / Rust `.so`、也無法安裝 PostGIS 的託管 PostgreSQL（Amazon RDS、Aurora、Google Cloud SQL、Azure Database for PostgreSQL、Supabase、Neon）。只使用 PostgreSQL 內建的 SQL / PL/pgSQL，**不需要 PostGIS、不需要 pgcrypto、不需要編譯器**，支援 PostgreSQL 14–19。

## 公開函式（16 支，與 Rust shanyang 0.1.0 同名、同簽章、同預設值、同屬性）

| # | 層 | 函式 | 屬性 |
|---|---|---|---|
| 1 | 1 門牌 | `shanyang_tw_cn_to_int(val text) -> integer` | IMMUTABLE STRICT PARALLEL SAFE |
| 2 | 1 門牌 | `shanyang_tw_int_to_cn(val integer) -> text` | IMMUTABLE STRICT PARALLEL SAFE |
| 3 | 1 門牌 | `shanyang_tw_city_normalize(val text) -> text` | IMMUTABLE STRICT PARALLEL SAFE |
| 4 | 1 門牌 | `shanyang_parse_tw_address(addr text) -> jsonb` | IMMUTABLE STRICT PARALLEL SAFE |
| 5 | 1 門牌 | `shanyang_normalize_tw_address(addr text) -> text` | IMMUTABLE STRICT PARALLEL SAFE |
| 6 | 1 門牌 | `shanyang_tw_address_key(addr text) -> text` | IMMUTABLE STRICT PARALLEL SAFE |
| 7 | 2 座標 | `shanyang_twd97_to_wgs84(x double precision, y double precision, zone integer DEFAULT 121) -> jsonb` | IMMUTABLE STRICT PARALLEL SAFE |
| 8 | 2 座標 | `shanyang_wgs84_to_twd97(lat double precision, lon double precision, zone integer DEFAULT 121) -> jsonb` | IMMUTABLE STRICT PARALLEL SAFE |
| 9 | 2 座標 | `shanyang_tw_in_bounds(lat double precision, lon double precision) -> boolean` | IMMUTABLE STRICT PARALLEL SAFE |
| 10 | 2 座標 | `shanyang_dms_to_dd(dms text) -> double precision` | IMMUTABLE STRICT PARALLEL SAFE |
| 11 | 3 空間 | `shanyang_haversine_m(lat1 double precision, lon1 double precision, lat2 double precision, lon2 double precision) -> double precision` | IMMUTABLE STRICT PARALLEL SAFE |
| 12 | 3 空間 | `shanyang_bearing_deg(lat1 double precision, lon1 double precision, lat2 double precision, lon2 double precision) -> double precision` | IMMUTABLE STRICT PARALLEL SAFE |
| 13 | 3 空間 | `shanyang_bbox_deg(lat double precision, lon double precision, radius_m double precision) -> jsonb` | IMMUTABLE STRICT PARALLEL SAFE |
| 14 | 3 空間 | `shanyang_point_in_polygon(lat double precision, lon double precision, polygon jsonb) -> boolean` | IMMUTABLE STRICT PARALLEL SAFE |
| 15 | 3 空間 | `shanyang_geohash_encode(lat double precision, lon double precision, "precision" integer DEFAULT 7) -> text` | IMMUTABLE STRICT PARALLEL SAFE |
| 16 | 3 空間 | `shanyang_geohash_decode(hash text) -> jsonb` | IMMUTABLE STRICT PARALLEL SAFE |

參數錯誤一律回 SQLSTATE `22023`（訊息前綴 `shanyang: `），與 Rust 版相同。內部輔助函式以 `_shanyang_` 開頭。

注意：`shanyang` 與 `shanyang_portable` 的公開函式同名，同一個 schema 不能同時安裝兩者；要比對時請裝在不同 schema 或不同資料庫。

## 三種安裝方式

```bash
# 1) 純 SQL（不需 superuser，只要能在資料庫建立 schema）；建立 schema shanyang_portable
psql -X -d YOURDB -f sql/shanyang_portable_plain.sql
psql -X -d YOURDB -f sql/uninstall_plain.sql

# 2) 檔案系統擴充
sudo make install        # 複製 shanyang_portable.control 與 sql/shanyang_portable--0.1.0.sql 到擴充目錄
psql -X -d YOURDB -c "CREATE SCHEMA shanyang_portable; CREATE EXTENSION shanyang_portable SCHEMA shanyang_portable;"

# 3) pg_tle
psql -X -d YOURDB -c "CREATE EXTENSION pg_tle;" -f sql/shanyang_portable_pgtle.sql
psql -X -d YOURDB -c "CREATE SCHEMA shanyang_portable; CREATE EXTENSION shanyang_portable SCHEMA shanyang_portable;"
psql -X -d YOURDB -f sql/uninstall_extension.sql
```

三個部署檔都由單一原始檔 `src/core.sql` 以 `python3 tools/generate.py`（或 `make generate`）產生。

## 與 Rust 版一致的細節

- 門牌規則（內政部寫法 `臺北市`／`臺中市`／`臺南市`／`臺東縣`、改制前縣市與鄉鎮市改為區、`前鎮區`／`新市區`、`三百零五`、`號之2,5樓` 逗號分隔、固定 16 鍵 JSONB）逐條移植自 `rust/src/address.rs`。
- TWD97 反算同樣在 Snyder 級數後以正算做最多 3 次牛頓修正；輸出經緯度 9 位小數、x/y 4 位小數。
- 四捨五入採 Rust `f64::round`（.5 遠離零），PostgreSQL `round(float8)` 是銀行家捨入，因此自行實作。
- JSONB 內的浮點數依 serde_json 格式輸出：整數值保留 `.0`（例如 `{"x": 250000.0, ...}`）。
- PostgreSQL 認為 `NaN = NaN`，因此有限數檢查改以文字判斷 `NaN`／`Infinity`。
- `point_in_polygon` 的多邊形若含超出 float8 範圍的數字（如 `1e400`），與 Rust（pgrx 以 serde_json 解析參數）一樣在參數檢查前以 SQLSTATE `XX000` 失敗。

## 已知差異

- `shanyang_bearing_deg`：PostgreSQL 與 Rust 使用的 `atan2` 實作可能相差最後幾位元，37,212 個對照案例中有 4 個不完全相同，最大絕對差約 5.7e-14 度（遠小於 1e-9）。其餘函式的浮點結果皆逐位元相同。

## 驗證

```bash
psql -X -d DB -v schema=shanyang_portable -f tests/verify_portable.sql      # 不需 Rust 版，179 項
psql -X -d DB -v schemas=public,sp_plain,sp_fs -f tests/catalog_check.sql  # catalog 比對
psql -X -d DB -v targets=sp_plain,sp_fs -f tests/oracle_3way.sql           # 與 Rust 版逐案例比對
```

見 `驗證紀錄.md`、`測試清單.md` 與 `results/oracle_pg19.log`。

## License

PostgreSQL License（見 `LICENSE`）。
