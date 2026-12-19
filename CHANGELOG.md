# Changelog

## 0.1.0 — 2026-12-19

- 首次完成：Rust `shanyang` 0.1.0 的純 SQL / PL/pgSQL 可攜版，16 支公開函式同名、同簽章、同預設值、同屬性（全部 `IMMUTABLE STRICT PARALLEL SAFE`）。
- 免 PostGIS、免 pgcrypto、免編譯器。
- 提供 plain SQL、檔案系統擴充、pg_tle 三種安裝方式，皆由 `src/core.sql` 產生。
