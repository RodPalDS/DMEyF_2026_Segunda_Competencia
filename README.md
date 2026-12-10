# DMEyF 2026 · Segunda Competencia · Rodrigo Palpa

Maestría en Explotación de Datos y Descubrimiento del Conocimiento (UBA) · Data Mining en Economía y Finanzas · comisión de los jueves.

## La entrega

`entrega/palpa.csv`: los **10.250 clientes** de 202108 a contactar (un `numero_de_cliente` por línea, sin encabezado).

- **Modelo:** ensamble de **Epic** y **Epic sin lag 12**, promedio de probabilidades con el mismo peso. Cada uno es el promedio de 5 corridas de producción (una por semilla primigenia) y cada corrida promedia 128 LightGBM.
- **Datos:** sin `internet`, `tmobile_app` ni `cmobile_app_trx`, tres variables que cambian de significado desde 202010.
- **Corte:** 10.250, el que menos pierde en promedio entre junio (202106, ensamble final) y abril (202104, Epic).

## Qué hay en el repositorio

| Carpeta / archivo | Qué es |
|---|---|
| `competencia2_palpa.ipynb` | Notebook que explica todo el proceso, con gráficos. Corre sin el dataset (lee `datos/` y `resultados_produccion/`) |
| `rare/` | Código y configs de todas las corridas: `WF_RARE.R` y los scripts para lanzar, juntar, comparar y elegir. Instrucciones operativas en `rare/LEEME.md` |
| `vm/` | Alistado de cada VM, el mismo de los Experimentos Colaborativos: `alistar_vm.sh`, `preparar_vm.sh` y los 3 archivos de `BF_NUEVO` que `preparar_vm.sh` copia |
| `resultados_produccion/` | Las 10 corridas de producción usadas en la entrega: probabilidades de 202108 y `resumen.csv` con los hiperparámetros |
| `herramientas/armar_palpa.R` | Rehace `palpa.csv` desde `resultados_produccion/` |
| `herramientas/armar_datos_notebook.R` | Arma las tablas de `datos/` desde los resultados de las corridas |
| `datos/` | Tablas chicas que usa el notebook (ganancias por semilla, curvas, ensambles, cortes) |
| `figuras/` | Los gráficos del notebook en PNG |
| `entrega/palpa.csv` | El archivo entregado |

## Resultados en 202106 (media de 5 semillas primigenias)

Los modelos entrenan hasta 202104 y se miden en 202106. Ganancia = máximo de la ganancia acumulada suavizada (media móvil de 1.001 envíos), con +1.072.500 por BAJA+2 contactado y −27.500 por cualquier otro contacto.

| Modelo | Workflow | Ganancia (M) |
|---|---|---|
| baseline | rare | 486,04 |
| fe (FE intra-mes) | rare | 487,19 |
| lag12 | rare | 489,84 |
| sin3b2 (sin3, aprende solo BAJA+2) | rare | 490,77 |
| Tradicional (`BF_NUEVO`, columnas de sin3) | tradicional | 491,90 |
| sin3 (sin las 3 variables rotas) | rare | 497,14 |
| Epic sin lag 12 | Epic | 503,22 |
| Epic (con sin3) | Epic | 505,25 |
| **Epic sin lag 12 + Epic (entrega)** | Epic | **506,65** |

## Cómo se decidió

Todas las comparaciones son **pareadas por semilla** (571369, 849571, 355049, 655531, 700103) y cada regla se fijó **antes** de ver los resultados que decide (están escritas, con fecha, en `rare/LEEME.md` y en los scripts).

1. **Variantes de rare (R1):** una variante entra si le gana al baseline en las 5 semillas. Solo sin3 pasó (+11,1 M). Control con 202104: alarma si gana en 2 o menos de 5.
2. **Epic:** reemplaza a lo elegido si gana en al menos 4 de 5 con mayor media. Le ganó a sin3 en 5 de 5 (+8,1 M).
3. **Epic sin lag 12** (recomendación del profesor del 7/12, medida con una semilla): con 5 semillas no mejoró a Epic (−2,0 M, gana 2 de 5).
4. **Criterio final (8/12):** seguir al profesor y entregar un ensamble. Candidatos: combinaciones de Epic sin lag 12 con Epic, sin3b2 y sin3; gana la de mayor media en 202106. Epic + sin3b2 se confirmó en otro mes (202104) y salió peor que Epic solo (−0,8 M, gana 2 de 5), así que se descartaron los ensambles con sin3b2. Quedó **Epic sin lag 12 + Epic** (506,65 M).
5. **Tradicional (9/12):** entra si suma en al menos 4 de 5. Sumarlo bajó el ensamble (−0,65 M, gana 2 de 5): no entra.
6. **Corte:** en junio el máximo está cerca de 10.700 y en abril cerca de 8.500; 10.250 es el que menos pierde en promedio entre los dos meses.

## Cómo reproducir

### Rehacer el archivo entregado (sin correr modelos)

```bash
Rscript herramientas/armar_palpa.R resultados_produccion --corte 10250
md5sum palpa.csv entrega/palpa.csv    # tienen que coincidir: c59d5e44c080ba5b99538ebb138a2305
```

### Correr los modelos de la entrega desde cero

Se necesita una VM de Google Cloud con 128 GB de RAM (usamos 2 vCPU, Spot), el usuario `ds` y el bucket montado en `/home/ds/buckets/b1`, como en la cátedra. El dataset de la Segunda Competencia (`competencia_02_crudo.csv.gz`) va en `datasets/` del bucket; `WF_RARE.R` arma la clase ternaria la primera vez.

1. Subir los 5 archivos de `vm/` a la raíz del bucket y la carpeta `rare/` a `gs://<bucket>/rare/`. `alistar_vm.sh` apaga las actualizaciones automáticas de Ubuntu y el escritorio remoto (cortaban o frenaban las corridas) y corre `preparar_vm.sh`, que copia el dataset e instala los paquetes de R. `preparar_vm.sh` exige que `BF_NUEVO.R`, `config_nuevo.yaml` y `correr_bfn.sh` estén en la raíz del bucket.
2. En cada VM (botón SSH de la consola), una corrida por VM:

```bash
sudo -u ds cat /home/ds/buckets/b1/alistar_vm.sh | sudo bash        # instala lo necesario (una vez por VM)
sudo -u ds -H bash /home/ds/buckets/b1/rare/preparar_rare.sh       # copia los scripts y controla paquetes, configs y dataset
tmux new -s rare "sudo -u ds -H bash -c 'bash ~/expcolab/rare/correr_rare.sh prod_epic 571369 2>&1 | tee -a ~/expcolab/logs/vm.log'"
```

Son 10 corridas: `prod_epic` y `prod_epicsin12` con las 5 semillas (571369, 849571, 355049, 655531, 700103). Cada una tarda entre 15 y 18 horas en 2 vCPU (medido en las corridas de experimento de Epic). Si la VM se corta, se relanza el mismo comando y sigue desde donde quedó. Los resultados quedan en `exp/competencia2/PRE_<semilla>` y `PRN_<semilla>`.

3. En Cloud Shell de cada cuenta, juntar los resultados livianos y descargarlos:

```bash
gsutil cat gs://<bucket>/rare/juntar_resultados.sh | bash -s gs://<bucket>
```

4. Armar la entrega con `herramientas/armar_palpa.R <carpetas_de_resultados> --corte 10250`.

LightGBM corre con `deterministic: TRUE` y `force_row_wise: TRUE`: con las mismas semillas sale el mismo resultado (lo comprobamos relanzando corridas cortadas).

### Rehacer la elección completa

Además de las producciones, hacen falta las corridas de experimento (`correr_rare.sh <brazo> <semilla>` para `baseline`, `sin3`, `fe`, `lag12`, `sin3b2`, `epic`, `epicsin12` y `trad`) y la prueba en 202104 (`m04_epic`, `m04_sin3b2`). Después:

```bash
Rscript rare/comparar_rare.R <resultados_cuenta1> <resultados_cuenta2>      # reglas R1, control 202104, Epic, R3
Rscript rare/elegir_ensamble.R <resultados de competencia2 y competencia2_m04 de las dos cuentas> --corte dosmeses
```

`elegir_ensamble.R` aplica el criterio final y escribe `palpa.csv`, `candidatos_202106.csv`, `regla_trad.csv` y `corte_dos_meses.csv`.

### El notebook

```bash
pip install -r requirements.txt
jupyter notebook competencia2_palpa.ipynb
```

## Créditos

- Workflows **rare** y **Epic** y el LightGBM tradicional de `BF_NUEVO`: cátedra (Gustavo Denicolay).
- Las tres variables rotas desde 202010 aparecieron en los Experimentos Colaborativos, con Nicolás Baranek.
- FE intra-mes: Grupo A de FE (García-Parisi y Roel). Lag 12: Grupo A de FE histórico (Bustos y Pasquini). Idea de ensamblar un modelo de BAJA+2: Bruno Micali (comisión de los lunes).
