# Datos

Los archivos del desafío **no se versionan**: son datos del cliente (confidenciales) y `db_transac.csv`
(207 MB) supera el límite de 100 MB de GitHub.

Para reproducir, copie los archivos recibidos en esta carpeta:

```
data/raw/db_transac.csv
data/raw/mcg_list.xlsx
data/raw/diccionario.xlsx
```

`make check-data` verifica que sean exactamente los mismos (SHA-256 en `checksums.sha256`).

El maestro de MCG (25 categorías genéricas, no sensible) se versiona como seed en `seeds/mcg_list.csv`,
porque dbt lo necesita para construir `dim_mcg`.
