# Segunda Competencia: workflow "rare" con sus brazos (bitácora operativa, actualizada al 9/12/2026)

## Qué hay en esta carpeta

| Archivo | Para qué |
|---|---|
| `WF_RARE.R` | El workflow rare del profesor como script, con los brazos y los arreglos de siempre |
| `fe_intrames.R` | Código de FE intrames del Grupo A (García-Parisi y Roel), copiado de su diapositiva sin cambios |
| `config_<brazo>.yaml` | Modo experimento: busca hasta 202102, valida en 202104, entrena hasta 202104 y mide en 202106 |
| `config_prod_<brazo>.yaml` | Modo producción: busca hasta 202104, valida en 202106, entrena hasta 202106 y predice 202108 |
| `preparar_rare.sh` | Deja lista la VM: copia los archivos y controla paquetes, sintaxis, configs y dataset |
| `correr_rare.sh` | Lanza un brazo para una o varias semillas, en serie, y saltea las ya terminadas |
| `juntar_resultados.sh` | Se corre en Cloud Shell de cada cuenta y junta los resultados livianos en un `.tar.gz` |
| `comparar_rare.R` | Aplica las reglas de decisión (R1, R2, control de 202104, regla epic y R3) y prueba los ensambles de brazos |
| `config_m04_epic.yaml`, `config_m04_sin3b2.yaml`, `confirmar_m04.R` | Prueba de confirmación del ensamble epic + sin3b2 en 202104 (7/12) |
| `elegir_ensamble.R` | Elección final de la entrega con el criterio del 8/12 (paso 4d): ensamble, corte y `palpa.csv` |
| `../vm/alistar_vm.sh` | Alista una VM nueva (una vez por VM, antes de `preparar_rare.sh`): apaga actualizaciones automáticas y escritorio remoto y corre `preparar_vm.sh` (dataset y paquetes de R) |

## Los brazos

Los brazos `baseline` a `sin3b2` tienen el mismo config salvo el campo `brazo`. Dentro de cada semilla usan las mismas filas, la misma partición, el mismo undersampling y las mismas semillas (verificado). Solo cambian las columnas. `epic` cambia además la búsqueda (ver abajo).

| Brazo | Carpeta (producción) | Qué cambia |
|---|---|---|
| `baseline` | `RB_<semilla>` (`PRB_`) | Nada: rare tal cual |
| `sin3` | `RS_<semilla>` (`PRS_`) | Se borran `internet`, `tmobile_app` y `cmobile_app_trx` antes de los lags |
| `fe` | `RF_<semilla>` (`PRF_`) | Se agregan las 78 variables de FE intrames antes de los lags (con sus lags y deltas son 390 columnas más) |
| `combinado` | `RC_<semilla>` (`PRC_`) | `fe` + `sin3`. Solo se corre si `sin3` y `fe` le ganan al baseline por R1 |
| `lag12` | `RL_<semilla>` (`PRL_`) | Baseline + `<campo>_lag12` y `<campo>_delta12` para las mismas variables que reciben lag 1 y 2 (unas 300 columnas más). Mismo `shift` por posición que lag 1 y 2 |
| `sin3b2` | `RT_<semilla>` (`PRT_`) | sin3, pero el modelo aprende **solo BAJA+2** como positivo (BAJA+1 pasa a 0). Mismas filas y mismo undersampling que sin3: solo cambia la etiqueta. Sirve para ensamblarlo con sin3, que aprende BAJA+1 + BAJA+2. Agregado el 6/12 |
| `epic` | `RE_<semilla>` (`PRE_`) | Workflow **Epic** del profesor (publicado el 6/12) + sin3. Ver abajo. Agregado el 6/12 |
| `epicsin12` | `RN_<semilla>` (`PRN_`) | epic **sin** lag/delta 12. Agregado el 8/12 (paso 4c) |
| `trad` | `RD_<semilla>` (`PRD_`) | LightGBM tradicional de BF_NUEVO, columnas de sin3, sin búsqueda. Agregado el 9/12 (paso 4e) |

**Por qué `lag12`:** el grupo de FE histórico A (Bustos y Pasquini) le agregó al baseline el lag 12 y el delta 12 de todas las variables. Ganó +5,96 M en 202106, en 6 de 6 semillas, y también en los 4 meses del walk-forward (202103 a 202106). Es el éxito más robusto de los grupos colaborativos. En el experimento, las filas de 2019 quedan con `lag12` y `delta12` en NA, porque el dataset empieza en 201901 (lo mismo que en el trabajo del grupo).

**Por qué `epic`:** el 6/12 el profesor publicó Epic (`wf-epic` en el repo de la cátedra) y escribió en Zulip que Epic **sin `internet`** da 509,44 M en 202106; nuestro sin3 da 497,14 M de media. Epic no saca las variables rotas, así que nuestro brazo le saca las tres de sin3. Todo lo demás sale de `config-epic.yaml`:

| | rare (los otros brazos) | epic |
|---|---|---|
| Lags y deltas | 1 y 2 | 1, 2 y 12 |
| Filas de la búsqueda | 70% de los meses de train (`training_pct: 70`) | todas (`training_pct: 100`) |
| `feature_fraction_bynode` | 1,0 | 0,2 |
| Hessiano que busca | `min_sum_hessian_in_leaf` entre 1 y 100 | `min_sum_hessian_in_leaf_log` entre log2(0,01) y log2(100); LightGBM recibe 2^x |
| Pruebas de la búsqueda | 8 + 4 | 8 + 10 |
| Semillas del modelo final | 64 | 128 |

Igual que rare: data quality, semillerío de 32, maldición del ganador con 3, árboles de 32 × 32, `learning_rate` entre 0,1 y 1,5, undersampling 10% y la ganancia suavizada. Se mide en el mismo 202106 con las mismas semillas primigenias, así que se compara pareado con los otros brazos.

## Qué cambia respecto de `wf-rare.ipynb` del repo

1. **Corrección:** en la notebook publicada, `train_final` se lee pero nunca se usa. El modelo final se entrenaba solo con los meses de la búsqueda (hasta 202102) y dejaba afuera los dos más recientes. Acá el final usa `train_final`.
2. `num_threads: 2`, porque las VMs tienen 2 vCPU. El resultado no cambia (`deterministic` + `force_row_wise`).
3. Los arreglos de `BF_NUEVO.R`: importancia tolerante a modelos grandes y reutilización de la búsqueda si la VM se corta.
4. El modelo de cada prueba de la búsqueda se graba en el disco local de la VM, no en el bucket. Son cientos de escrituras.
5. Se guardan las probabilidades de 202106 con `numero_de_cliente`, para ensamblar brazos sin reentrenar.
6. (6/12) El modelo final deja un punto de control cada 32 semillas (`final_checkpoint.rds`, se borra al terminar): si la VM se corta en el final, al relanzar sigue desde ahí. En la búsqueda, cada repetición de la maldición del ganador deja una línea en la bitácora, para ver que avanza.

Undersampling: 10% en la búsqueda y 10% en el final, como dice el config del profesor. El README de rare dice 2%; queda como variante para después, si sobra tiempo.

## Paso 1: subir la carpeta a los dos buckets

Usamos dos cuentas de Google Cloud, cada una con su bucket (`<bucket_cuenta1>` y `<bucket_cuenta2>`). El bucket de una cuenta nunca se monta en una VM de la otra.

**Primera vez:** en la consola de Google Cloud de **cada cuenta**: Cloud Storage → tu bucket → **Upload → Upload folder** → elegí la carpeta `rare`. Tiene que quedar en `gs://<bucket>/rare/`.

**Actualizar archivos sueltos (segunda tanda):** en Cloud Shell de cada cuenta, subí los archivos con el menú ⋮ → Upload a una carpeta `~/rare_nuevo/` y después:
```bash
gsutil cp ~/rare_nuevo/* gs://<bucket>/rare/
gsutil ls -l gs://<bucket>/rare/
```
Reemplazar los archivos en el bucket no afecta a las corridas que ya están andando: cada VM trabaja con la copia que hizo `preparar_rare.sh` al arrancar.

Si por error se sube una carpeta de más (por ejemplo `7010_rare/rare`), se arregla desde cualquier VM de esa cuenta:
```bash
sudo -u ds cp -r /home/ds/buckets/b1/7010_rare/rare /home/ds/buckets/b1/rare
```

## Paso 2: la VM de prueba (cuenta 2, `vmsegundapc1`, 12 vCPU) — primera tanda, ya hecho

Desde **Cloud Shell** de la cuenta 2 (no desde adentro de una VM):
```bash
gcloud compute instances start vmsegundapc1 --zone northamerica-northeast2-b
gcloud compute ssh vmsegundapc1 --zone northamerica-northeast2-b
```
Adentro de la VM:
```bash
nproc                                   # tiene que decir 12
sudo -u ds bash -c 'mountpoint -q /home/ds/buckets/b1 || gcsfuse --implicit-dirs <bucket_cuenta2> /home/ds/buckets/b1'
sudo -u ds cat /home/ds/buckets/b1/alistar_vm.sh | sudo bash
sudo -u ds -H bash /home/ds/buckets/b1/rare/preparar_rare.sh
tmux new -s rare
sudo -u ds -H bash -c 'RARE_THREADS=12 bash ~/expcolab/rare/correr_rare.sh baseline 571369 2>&1 | tee -a ~/expcolab/logs/vm.log'; sudo shutdown -h now
```
En la cuenta 2 el bucket a veces no se monta solo: por eso va la línea del `gcsfuse` antes de alistar. `RARE_THREADS=12` usa los 12 núcleos, y el resultado sale idéntico al de 2.

Avance (salí de tmux con `Ctrl+b` y después `d`):
```bash
sudo -u ds tail -8 /home/ds/buckets/b1/exp/competencia2/RB_571369/bitacora.txt
```

`vmsegundapc1` es `n2-custom-12-98304` (96 GB; Linux muestra 92). Alcanza para el baseline (pico de unos 56 GB), pero **no conviene para `fe` ni para `lag12`** (picos de unos 85 GB y, estimado, unos 75–80 GB), que van en VMs de 2 vCPU y 128 GB.

## Paso 3: reparto de corridas

| Cuándo | Cuenta | Corridas (`correr_rare.sh ...`) |
|---|---|---|
| Primera tanda | 2 (`vmsegundapc1`, 12 vCPU) | `baseline 571369` |
| Primera tanda | 1 (6 VMs de 2 vCPU) | `baseline 849571` · `baseline 355049` · `baseline 655531` · `baseline 700103` · `fe 571369` · `fe 849571` |
| Primera tanda | 2 (6 VMs de 2 vCPU) | `sin3` con las 5 semillas · `fe 355049` |
| **Segunda tanda** | las 7 primeras VMs que se liberen, en cualquier cuenta | `fe 655531` · `fe 700103` · `lag12` con las 5 semillas (una por VM) |
| Tercera tanda | cualquiera | `combinado` con las 5, solo si `sin3` y `fe` pasan R1 (no se corre: fe no pasó) |
| Cuarta tanda (6/12) | las 12 VMs | `sin3b2` con las 5 semillas · `prod_sin3` 655531 y 700103 · `prod_sin3b2` con las 5 (anticipada: se usa solo si las reglas eligen sin3b2 o el ensamble sin3 + sin3b2) |
| Quinta tanda (6/12) | 10 VMs | `epic` con las 5 semillas · `prod_epic` con las 5 (anticipada: se usa solo si epic entra por su regla o en un ensamble) |
| **Sexta tanda (7/12)** | 10 VMs | `m04_epic` y `m04_sin3b2` con las 5 semillas: confirmación en 202104 del ensamble epic + sin3b2 |

En cada VM de 2 vCPU: montar el bucket de **esa** cuenta, alistar, preparar y lanzar dentro de tmux, **sin** `RARE_THREADS`:
```bash
sudo -u ds bash -c 'mountpoint -q /home/ds/buckets/b1 || gcsfuse --implicit-dirs <bucket> /home/ds/buckets/b1'
sudo -u ds cat /home/ds/buckets/b1/alistar_vm.sh | sudo bash
sudo -u ds -H bash /home/ds/buckets/b1/rare/preparar_rare.sh && tmux new -s rare "sudo -u ds -H bash -c 'bash ~/expcolab/rare/correr_rare.sh lag12 571369 2>&1 | tee -a ~/expcolab/logs/vm.log'; sudo shutdown -h now"
```
Que el baseline de una semilla esté en una cuenta y sus experimentos en otra no importa: `comparar_rare.R` lee las dos carpetas juntas.

Para `lag12`, mirá en el log la línea `[lag12] agregadas ... columnas` y la de `Listo en ... | N columnas`, y en `bitacora.txt` la memoria libre: confirma que entra en 128 GB.

## Si una VM se corta

Volvé a lanzar exactamente el mismo comando. Si la búsqueda había terminado, no se repite; si se cortó a la mitad, reutiliza las pruebas ya hechas; si se cortó en el modelo final, sigue desde el último punto de control (cada 32 semillas). El resultado es idéntico (verificado).

## Paso 4: juntar y comparar

En **Cloud Shell** de cada cuenta (el ícono `>_` arriba a la derecha de la consola):

```bash
gsutil cat gs://<tu_bucket>/rare/juntar_resultados.sh | bash -s gs://<tu_bucket>
```

Descargá el `.tar.gz` que indica al final (menú ⋮ de Cloud Shell → Descargar), descomprimilo y corré:

```bash
Rscript comparar_rare.R resultados_<bucket1> resultados_<bucket2>
```

### Reglas de decisión

Fijadas antes de ver resultados (4/12). R1 se corrigió el mismo 4/12, **antes de mirar la comparación**: con 5 semillas y corrección de Holm entre dos o más brazos, el p ajustado mínimo es 0,0625, así que ningún brazo podía pasar nunca; el baseline quedaba elegido siempre y el combinado no se lanzaba nunca.

- **R1.** Cada variante sola (`sin3`, `fe`, `lag12`, `sin3b2`) contra el baseline, pareada por semilla: **pasa si le gana en las 5 de 5 semillas**. Es lo mismo que un Wilcoxon pareado a una cola sin ajustar, p = 0,031, el criterio de la cátedra. El p de Wilcoxon y el p con Holm se muestran como informativos, pero no deciden. Holm se saca de la decisión porque los brazos no salen de probar ideas a ciegas: cada uno ya le ganó al baseline en el trabajo de otro grupo.
- **R2.** El combinado (`sin3` + `fe`) entra como candidato solo si le gana a la mejor de esas dos en al menos 4 de 5 semillas.
- **Control de 202104** (agregado el 5/12, antes de ver lag12 y antes de mirar 202104 en ningún brazo). Las 5 semillas comparten el mes de prueba, así que no protegen de un resultado propio de junio. Como segundo mes se usa la validación de la búsqueda: `ganancia_validacion_BO_M` de `resumen.csv`, la ganancia en 202104 de la mejor prueba de la búsqueda (modelo entrenado hasta 202102). Es optimista, pero igual para todos los brazos, así que la comparación pareada es justa. Una candidata tiene **alarma** si le gana al baseline en 202104 en menos de la mitad de las semillas (2 o menos de 5).
- **Elección.** Entre las candidatas sin alarma, la de **mayor ganancia media** en 202106. Si todas tienen alarma, igual se elige la de mayor ganancia media, con un aviso. Si no hay candidatas, queda el baseline.
- **R3.** Un ensamble de brazos (promedio de probabilidades de 202106) entra solo si le gana a lo elegido en **las 5 de 5 semillas** (antes 4 de 5, cambiado el 5/12). Motivo: en FE histórico A, promediar lag 3 con lag 12 ganaba +3,0 M en 202106 y perdía −1,8 M de media en el walk-forward de 4 meses; los ensambles dan ganancias chicas y no tienen control de 202104.

- **Regla epic** (fijada el 6/12, antes de correrlo). `epic` no compite en R1: junta piezas ya probadas (sin3, lag 12 y los ajustes del profesor), como el combinado de R2. Después de la elección, epic **reemplaza a lo elegido si le gana en al menos 4 de 5 semillas en 202106 y su ganancia media es mayor**. El control de 202104 no se le aplica: su búsqueda usa todas las filas y 18 pruebas, así que su `ganancia_validacion_BO_M` sale más optimista que la de los otros brazos (se muestra igual). Los ensambles con epic entran por R3, contra lo que quede elegido.

**sin3b2** (fijado el 6/12, antes de correrlo): compite en R1 y en el control de 202104 como cualquier variante, y su ensamble con sin3 entra por R3 (5 de 5 contra lo elegido). Idea tomada del pipeline de la Competencia 2 de la comisión de los lunes de BrunoMicali (github.com/BrunoMicali/dmeyf-2026-churn-c02): ensamblar un modelo de BAJA+2 con uno de BAJA+1 + BAJA+2 les sumó entre 10 y 15 M por mes en 4 de 4 meses de 2019.

`comparar_rare.R` escribe además `comparacion_202104_por_semilla.csv`, `control_202104_vs_baseline.csv`, `candidatas.csv` y `regla_epic.csv`.

## Paso 4e: brazo trad, LightGBM tradicional (agregado el 9/12, antes de correrlo)

El 8/12 el profesor escribió que el LightGBM tradicional de `bf-nuevo` (miles de árboles, learning rate chico) "también es una excelente opción" y que los ensambles "combinando ambos mundos" (Epic y tradicional) dan más ganancia; el 9/12 aclaró que para el ensamble final se pueden usar los hiperparámetros encontrados para 202106. `trad` es ese modelo con las columnas de sin3 (lags 1 y 2, sin las 3 variables) y **sin búsqueda**: cada semilla usa los hiperparámetros que eligió la búsqueda de `BF_NUEVO` en los Experimentos Colaborativos (`config_trad.yaml`, `lgbm$finales_por_semilla`; learning rate 0,005, entre 2.236 y 3.622 árboles y entre 1.454 y 2.001 hojas). Un modelo por corrida (unos 75 min). Prefijos `RD_` y `PRD_`.

**Regla (fijada antes de correrlo):** `elegir_ensamble.R` suma trad al ensamble elegido si *elegido + trad* le gana a *elegido* en al menos 4 de 5 semillas en 202106 y con mayor media. El corte se calcula con `--corte dosmeses`: el que menos pierde en promedio entre junio (ensamble final) y abril (epic de la prueba m04). Así salió 10.250 para epicsin12 + epic.

## Paso 4d: criterio final de la entrega (acordado con Rodrigo el 8/12, antes de ver epicsin12)

Desde el 8/12 la entrega sigue las recomendaciones del profesor ("Lo que realmente funciona", 7/12): sacar `internet` (sacar también `tmobile_app` y `cmobile_app_trx` da lo mismo), lags 1 y 2 sin 12 (= `epicsin12`) y entregar un **ensamble de distintos LightGBM**. Este criterio reemplaza a las reglas estrictas de `comparar_rare.R` para la elección final (que se siguen mostrando como referencia). Lo aplica `elegir_ensamble.R`:

1. **Candidatos:** ensambles (promedio de probabilidades, mismo peso por modelo) de 2 o más modelos entre epicsin12, epic, sin3b2 y sin3 que incluyan el modelo base. Base = epicsin12 si llegó a tiempo (5 corridas de experimento y al menos 3 producciones); si no, epic. Con epicsin12 son 7 candidatos.
2. **Elección:** el de mayor ganancia media en 202106 (5 semillas).
3. **Control con 202104:** si en la prueba m04 epic + sin3b2 sale peor que epic solo en promedio, se descartan los candidatos con sin3b2 (se aplica con al menos 3 semillas).
4. **Corte:** el medio de la zona a menos de 1 M del máximo de la curva promedio del ensamble elegido en 202106, redondeado a 100.
5. **Entrega:** promedio de las producciones de cada modelo del ensamble, mismo peso por modelo, top N en `palpa.csv`.

```bash
Rscript elegir_ensamble.R <resultados_c1> <resultados_c2> <resultados_c1_m04> <resultados_c2_m04>
```

## Paso 4c: brazo epicsin12 (agregado el 8/12, antes de correrlo)

El 7/12 el profesor publicó en Zulip ("Lo que realmente funciona") que sobre Epic **no** conviene agregar lag/delta de orden 12, a partir de corridas de una semilla en 202106. `epicsin12` lo prueba con nuestro diseño: es **epic sin lag/delta 12** (un solo cambio; mismo config que epic). Prefijos `RN_` y `PRN_`.

**Reglas (fijadas antes de correrlo), en este orden:**
1. `comparar_rare.R` aplica la regla de epic y después la de epicsin12: epicsin12 **reemplaza a lo elegido (epic) si le gana en al menos 4 de 5 semillas en 202106 y su media es mayor**. Sin control de 202104 (búsqueda no comparable). Los ensambles que lo incluyan (por ejemplo epic + epicsin12) entran por R3 (5 de 5).
2. Si queda elegido **epic**: el ensamble epic + sin3b2 se decide con la prueba de 202104 (paso 4b).
3. Si queda elegido **epicsin12**: el ensamble epicsin12 + sin3b2 entra solo si la prueba de 202104 confirmó epic + sin3b2 **y** epicsin12 + sin3b2 le gana a epicsin12 en al menos 4 de 5 semillas en 202106 con mayor media. Los demás ensambles, por R3.

## Paso 4b: prueba de confirmación en 202104 (fijada el 7/12, antes de correrla)

Con los resultados de 202106 quedó elegido **epic** (le ganó a sin3 en 5 de 5, +8,11 M). Ningún ensamble pasó R3, pero **epic + sin3b2** quedó muy cerca: 4 de 5 (la que perdió, por 0,03 M), +3,50 M de media. Como salió del mejor de 57 ensambles en un solo mes, se confirma en un segundo mes antes de usarlo:

- `config_m04_epic.yaml` y `config_m04_sin3b2.yaml`: los mismos brazos corridos 2 meses antes (buscan hasta 202012, validan en 202102, entrenan el final hasta 202102 y miden en 202104). Sus carpetas van a `exp/competencia2_m04/` (`RE_<semilla>`, `RT_<semilla>`), separadas de las de 202106.
- Se lanzan con `correr_rare.sh m04_epic <semilla>` y `correr_rare.sh m04_sin3b2 <semilla>`.
- Se juntan con `juntar_resultados.sh gs://<bucket> competencia2_m04`.
- **Regla:** `confirmar_m04.R` compara solo ese ensamble contra epic solo en 202104. **Entra si gana en al menos 4 de 5 semillas y su ganancia media es mayor.** Si entra, la entrega es el promedio de las producciones de epic (`PRE_`) y de sin3b2 (`PRT_`), con el mismo peso por brazo; si no, queda epic solo.

```bash
Rscript confirmar_m04.R resultados_<bucket1>_competencia2_m04 resultados_<bucket2>_competencia2_m04
```

## Paso 5: producción

Con lo elegido, se corre el config `prod_<brazo>` con `correr_rare.sh prod_<brazo> <semilla>`: busca hasta 202104, valida en 202106, entrena hasta 202106 y predice 202108. Por ejemplo, para `lag12`:

```bash
sudo -u ds -H bash -c 'bash ~/expcolab/rare/correr_rare.sh prod_lag12 571369 2>&1 | tee -a ~/expcolab/logs/vm.log'; sudo shutdown -h now
```

Las listas de envío (de 9.000 a 15.000, de a 500) quedan en `exp/competencia2/PRL_571369/entregas/` (o `PRB_`, `PRF_`, etc.). Tienen un `numero_de_cliente` por línea y no llevan encabezado, como en la primera competencia. **Confirmar el formato del bot de la segunda competencia antes de subir.**

## Tiempo estimado

Medido en las corridas terminadas (`tiempos_ejecucion.csv`), en VMs de 2 vCPU:

- **sin3 y sin3b2:** entre 3 y 4,5 h por corrida.
- **lag12:** entre 6 y 8,5 h (unas 1.060 columnas). Cada prueba de la búsqueda tarda unos 16 min, o unos 48 min si se repite por la maldición del ganador.
- **epic (estimado):** entre 15 y 17 h. Tiene casi las mismas columnas que lag12, pero la búsqueda usa 43% más filas y hace 18 pruebas en vez de 12 (cada una, unos 22 min, o unos 67 min si se repite), y el final usa 128 semillas (unas 2 h).
- **12 vCPU:** entre 1 y 1,5 horas por corrida de baseline (primera tanda).

La competencia cierra el **9/12 a las 23:59**.
