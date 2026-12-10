# fe_intrames.R -- copia textual del codigo publicado por el Grupo A de FE intrames
# (Pablo Garcia-Parisi y Tomas Roel) en las notas de su diapositiva de Experimentos Colaborativos 2026.
# Solo se le saco el escape de Markdown que agrega Google Slides. No se cambio ninguna formula.

# FE intrames · fe_seleccionadas (78 FE) · Grupo A (Pablo García-Parisi y Tomás Roel)
# Listo para producción: requiere data.table. Aplicar ANTES de los lags/deltas, sobre el dataset crudo.
# library(data.table)
# source("fe_seleccionadas_produccion.R")
# calcular_fe_intrames(dataset) # modifica dataset por referencia
# Reglas: suma() da NA solo si todos los términos son NA; dividir() da NA si el denominador es 0 o NA.
# Percentiles _pct_pares: dentro de foto_mes × cohorte (edad [30,40,50,65) × antigüedad [12,36,120,240) meses).

library(data.table)

suma <- function(...) {
 m <- cbind(...)
 s <- rowSums(m, na.rm= TRUE)
 s[rowSums(!is.na(m)) == 0L] <- NA_real_
 s
}
dividir <- function(a, b) {
 a <- as.numeric(a); b <- as.numeric(b)
 fifelse(is.na(b) | b == 0, NA_real_, a / b)
}
flag <- function(condicion) as.integer(condicion)
tiene <- function(x) as.integer(!is.na(x) & x > 0)

FE_SELECCIONADAS <- c(
 "fe_b1_flag_cobra_sueldo",
 "fe_b1_ing_share_sueldo",
 "fe_b1_ing_sueldo",
 "fe_b1_ing_total",
 "fe_b1_ing_total_pct_pares",
 "fe_b1_n_fuentes_ingreso",
 "fe_b1_transf_rec_sobre_sueldo",
 "fe_b2_comisiones_sobre_saldo",
 "fe_b2_egr_integral",
 "fe_b2_egr_sin_tc",
 "fe_b2_egr_sin_transferencias",
 "fe_b2_egr_sobre_saldo",
 "fe_b2_egr_total",
 "fe_b2_egr_total_pct_pares",
 "fe_b2_share_efectivo",
 "fe_b2_share_transferencias",
 "fe_b3_ctrx_quarter_norm",
 "fe_b3_ctrx_quarter_pct_pares",
 "fe_b3_n_canales_activos",
 "fe_b3_trx_total",
 "fe_b3_trx_total_pct_pares",
 "fe_b4_consumo_no_recurrente",
 "fe_b4_consumo_recurrente",
 "fe_b4_consumo_total",
 "fe_b4_consumo_total_pct_pares",
 "fe_b4_share_recurrente",
 "fe_b4_share_tc",
 "fe_b4_tc_cconsumos",
 "fe_b5_deuda_sobre_activos",
 "fe_b5_deuda_sobre_saldo",
 "fe_b5_deuda_total",
 "fe_b5_deuda_total_pct_pares",
 "fe_b5_prest_personal_prom",
 "fe_b5_prest_prom",
 "fe_b5_prest_sobre_sueldo",
 "fe_b6_forex_buy_sobre_ingreso",
 "fe_b6_patrimonio_banco",
 "fe_b6_patrimonio_pct_pares",
 "fe_b7_cproductos_pct_pares",
 "fe_b7_deuda_tc_por_tarjeta",
 "fe_b7_n_familias_producto",
 "fe_b7_saldo_ahorro_por_cuenta",
 "fe_b7_saldo_cuentas_pct_pares",
 "fe_b7_saldo_cuentas_sobre_deuda",
 "fe_b7_saldo_prom_por_cuenta",
 "fe_b7_share_ahorro",
 "fe_b7_tc_cant",
 "fe_b7_tc_vencimiento_min",
 "fe_b8_activos_sobre_deuda",
 "fe_b8_ahorro_neto",
 "fe_b8_ahorro_sobre_ing",
 "fe_b8_ahorro_sobre_saldo",
 "fe_b8_comisiones_sobre_ing",
 "fe_b8_compromisos_fijos_sobre_ing",
 "fe_b8_consumo_sobre_ing",
 "fe_b8_deuda_sobre_ing",
 "fe_b8_ing_sobre_egr",
 "fe_b8_saldo_meses_sueldo",
 "fe_b8_saldo_sobre_egr",
 "fe_b8_saldo_sobre_fijos",
 "fe_b8_tc_deuda_sobre_sueldo",
 "fe_b9_dias_mora_max",
 "fe_b9_tc_pago_pesos_sobre_saldo",
 "fe_b9_tc_pagos_pesos_total",
 "fe_b9_tc_saldo_max",
 "fe_b9_tc_saldo_pesos_total",
 "fe_b9_tc_saldo_total",
 "fe_b9_tc_status_max",
 "fe_b10_comision_mant_por_producto",
 "fe_b10_margen_total",
 "fe_b10_rent_annual_pct_pares",
 "fe_b10_rent_mes_vs_anual",
 "fe_b10_rent_pct_pares",
 "fe_b10_rent_por_producto",
 "fe_b10_rent_sobre_patrimonio",
 "fe_b10_share_comisiones",
 "fe_b10_share_margen_pasivo",
 "fe_b11_share_digital"
)

calcular_fe_intrames <- function(dataset) {
 # ---- Bloque 1: ingresos
 dataset[, fe_b1_ing_sueldo := suma(mpayroll, mpayroll2)]
 dataset[, fe_b1_ing_total := suma(fe_b1_ing_sueldo, mtransferencias_recibidas, mcheques_depositados)]
 dataset[, fe_b1_ing_no_sueldo := fe_b1_ing_total - fe_b1_ing_sueldo]
 dataset[, fe_b1_ing_share_sueldo := dividir(fe_b1_ing_sueldo, fe_b1_ing_total)]
 dataset[, fe_b1_transf_rec_sobre_sueldo := dividir(mtransferencias_recibidas, fe_b1_ing_sueldo)]
 dataset[, fe_b1_transf_rec_prom := dividir(mtransferencias_recibidas, ctransferencias_recibidas)]
 dataset[, fe_b1_flag_cobra_sueldo := flag(suma(cpayroll_trx, cpayroll2_trx) > 0)]
 dataset[, fe_b1_cheq_dep_rech_ratio := dividir(mcheques_depositados_rechazados, mcheques_depositados)]
 dataset[, fe_b1_n_fuentes_ingreso := tiene(mpayroll) + tiene(mpayroll2) + tiene(mtransferencias_recibidas) + tiene(mcheques_depositados)]

 # ---- Bloque 4: consumos (va antes del 2 porque egresos lo usa)
 dataset[, fe_b4_tc_consumo_total := suma(Visa_mconsumototal, Master_mconsumototal)]
 dataset[, fe_b4_tc_cconsumos := suma(Visa_cconsumos, Master_cconsumos)]
 dataset[, fe_b4_tc_ticket_prom := dividir(fe_b4_tc_consumo_total, fe_b4_tc_cconsumos)]
 dataset[, fe_b4_share_consumo_usd := dividir(suma(Visa_mconsumosdolares, Master_mconsumosdolares), fe_b4_tc_consumo_total)]
 dataset[, fe_b4_debaut_monto := suma(mcuenta_debitos_automaticos, mttarjeta_visa_debitos_automaticos, mttarjeta_master_debitos_automaticos)]
 dataset[, fe_b4_debaut_cant := suma(ccuenta_debitos_automaticos, ctarjeta_visa_debitos_automaticos, ctarjeta_master_debitos_automaticos)]
 dataset[, fe_b4_servicios_monto := suma(mpagodeservicios, mpagomiscuentas)]
 dataset[, fe_b4_consumo_total := suma(fe_b4_tc_consumo_total, mautoservicio, fe_b4_debaut_monto, fe_b4_servicios_monto)]
 dataset[, fe_b4_descuentos_sobre_consumo := dividir(suma(mcajeros_propios_descuentos, mtarjeta_visa_descuentos, mtarjeta_master_descuentos), fe_b4_consumo_total)]

 # ---- Bloque 2: egresos
 dataset[, fe_b2_egr_total := suma(mtransferencias_emitidas, mextraccion_autoservicio, mcheques_emitidos,
 fe_b4_tc_consumo_total, fe_b4_servicios_monto, fe_b4_debaut_monto)]
 dataset[, fe_b2_egr_efectivo := suma(mextraccion_autoservicio, Visa_madelantopesos, Master_madelantopesos)]
 dataset[, fe_b2_share_efectivo := dividir(fe_b2_egr_efectivo, fe_b2_egr_total)]
 dataset[, fe_b2_transf_emit_prom := dividir(mtransferencias_emitidas, ctransferencias_emitidas)]
 dataset[, fe_b2_transf_neta := mtransferencias_recibidas - mtransferencias_emitidas]
 dataset[, fe_b2_transf_emit_sobre_saldo := dividir(mtransferencias_emitidas, mcuentas_saldo)]
 dataset[, fe_b2_comisiones_total := suma(mcomisiones_mantenimiento, mcomisiones_otras)]
 dataset[, fe_b2_comisiones_sobre_saldo := dividir(fe_b2_comisiones_total, mcuentas_saldo)]
 dataset[, fe_b2_cheq_emit_rech_ratio := dividir(mcheques_emitidos_rechazados, mcheques_emitidos)]

 # ---- Bloque 3: transacciones / movimientos
 dataset[, fe_b3_trx_total := suma(ctarjeta_debito_transacciones, ctarjeta_visa_transacciones, ctarjeta_master_transacciones,
 chomebanking_transacciones, cmobile_app_trx, ccallcenter_transacciones,
 ccajas_transacciones, catm_trx, catm_trx_other)]
 dataset[, fe_b3_trx_presencial := suma(ccajas_transacciones, ccajas_consultas, ccajas_depositos, ccajas_extracciones, ccajas_otras)]
 dataset[, fe_b3_share_presencial := dividir(fe_b3_trx_presencial, fe_b3_trx_total)]
 dataset[, fe_b3_ctrx_quarter_norm := dividir(ctrx_quarter * 3, pmin(cliente_antiguedad, 3))]
 dataset[, fe_b3_flag_sin_trx := flag(fe_b3_trx_total == 0)]
 dataset[, fe_b3_atm_monto_prom := dividir(suma(matm, matm_other), suma(catm_trx, catm_trx_other))]
 dataset[, fe_b3_share_atm_otros := dividir(catm_trx_other, suma(catm_trx, catm_trx_other))]
 dataset[, fe_b3_n_canales_activos := tiene(ctarjeta_debito_transacciones) +
 tiene(suma(ctarjeta_visa_transacciones, ctarjeta_master_transacciones)) +
 tiene(chomebanking_transacciones) + tiene(cmobile_app_trx) + tiene(ccallcenter_transacciones) +
 tiene(ccajas_transacciones) + tiene(suma(catm_trx, catm_trx_other))]

 # ---- Bloque 9: tarjetas de credito (va antes del 5 porque deuda lo usa)
 dataset[, fe_b9_tc_saldo_total := suma(Visa_msaldototal, Master_msaldototal)]
 dataset[, fe_b9_tc_limite_total := suma(Visa_mlimitecompra, Master_mlimitecompra)]
 dataset[, fe_b9_tc_saldo_sobre_limite := dividir(fe_b9_tc_saldo_total, fe_b9_tc_limite_total)]
 dataset[, fe_b9_tc_consumo_sobre_limite := dividir(fe_b4_tc_consumo_total, fe_b9_tc_limite_total)]
 dataset[, fe_b9_tc_pago_sobre_saldo := dividir(suma(Visa_mpagado, Master_mpagado), fe_b9_tc_saldo_total)]
 dataset[, fe_b9_tc_pago_sobre_minimo := dividir(suma(Visa_mpagado, Master_mpagado), suma(Visa_mpagominimo, Master_mpagominimo))]
 dataset[, fe_b9_tc_status_max := pmax(Visa_status, Master_status, na.rm= TRUE)]
 dataset[, fe_b9_flag_mora_tc := flag(Visa_delinquency %in% 1 | Master_delinquency %in% 1)]
 dataset[, fe_b9_dias_mora_max := pmax(Visa_Finiciomora, Master_Finiciomora, na.rm= TRUE)]

 # ---- Bloque 6: inversiones (va antes del 5 porque deuda sobre activos lo usa)
 dataset[, fe_b6_pf_total := suma(mplazo_fijo_pesos, mplazo_fijo_dolares)]
 dataset[, fe_b6_inv_total := suma(fe_b6_pf_total, minversion1_pesos, minversion1_dolares, minversion2)]
 dataset[, fe_b6_flag_invierte := flag(suma(cplazo_fijo, cinversion1, cinversion2) > 0)]
 dataset[, fe_b6_activos_usd := suma(mcaja_ahorro_dolares, mplazo_fijo_dolares, minversion1_dolares)]
 dataset[, fe_b6_patrimonio_banco := suma(mcuentas_saldo, fe_b6_inv_total)]
 dataset[, fe_b6_share_usd := dividir(fe_b6_activos_usd, fe_b6_patrimonio_banco)]
 dataset[, fe_b6_inv_sobre_saldo := dividir(fe_b6_inv_total, mcuentas_saldo)]
 dataset[, fe_b6_forex_neto := mforex_buy - mforex_sell]
 dataset[, fe_b6_forex_buy_sobre_ingreso := dividir(mforex_buy, fe_b1_ing_total)]

 # ---- Bloque 5: prestamos
 dataset[, fe_b5_prest_cant := suma(cprestamos_personales, cprestamos_prendarios, cprestamos_hipotecarios)]
 dataset[, fe_b5_prest_monto := suma(mprestamos_personales, mprestamos_prendarios, mprestamos_hipotecarios)]
 dataset[, fe_b5_flag_prestamo := flag(fe_b5_prest_cant > 0)]
 dataset[, fe_b5_n_tipos_prestamo := tiene(mprestamos_personales) + tiene(mprestamos_prendarios) + tiene(mprestamos_hipotecarios)]
 dataset[, fe_b5_prest_prom := dividir(fe_b5_prest_monto, fe_b5_prest_cant)]
 dataset[, fe_b5_share_hipotecario := dividir(mprestamos_hipotecarios, fe_b5_prest_monto)]
 dataset[, fe_b5_prest_sobre_sueldo := dividir(fe_b5_prest_monto, fe_b1_ing_sueldo)]
 dataset[, fe_b5_deuda_total := suma(fe_b5_prest_monto, fe_b9_tc_saldo_total)]
 dataset[, fe_b5_deuda_sobre_activos := dividir(fe_b5_deuda_total, fe_b6_patrimonio_banco)]

 # ---- Bloque 7: productos / cuentas
 dataset[, fe_b7_cuentas_total := suma(ccuenta_corriente, ccaja_ahorro)]
 dataset[, fe_b7_saldo_prom_por_cuenta := dividir(mcuentas_saldo, fe_b7_cuentas_total)]
 dataset[, fe_b7_share_saldo_fuera_paquete := dividir(suma(mcuenta_corriente_adicional, mcaja_ahorro_adicional), mcuentas_saldo)]
 dataset[, fe_b7_tc_cant := suma(ctarjeta_visa, ctarjeta_master)]
 dataset[, fe_b7_seguros_cant := suma(cseguro_vida, cseguro_auto, cseguro_vivienda, cseguro_accidentes_personales)]
 dataset[, fe_b7_n_familias_producto := tiene(fe_b7_cuentas_total) + tiene(fe_b7_tc_cant) + tiene(fe_b5_prest_cant) +
 tiene(suma(cplazo_fijo, cinversion1, cinversion2)) + tiene(fe_b7_seguros_cant) + tiene(ccaja_seguridad)]
 dataset[, fe_b7_productos_por_antig := dividir(cproductos, cliente_antiguedad)]
 dataset[, fe_b7_tc_vencimiento_min := pmin(Visa_Fvencimiento, Master_Fvencimiento, na.rm= TRUE)]

 # ---- Bloque 8: ratios cruzados y relaciones
 dataset[, fe_b8_ing_sobre_egr := dividir(fe_b1_ing_total, fe_b2_egr_total)]
 dataset[, fe_b8_ahorro_neto := fe_b1_ing_total - fe_b2_egr_total]
 dataset[, fe_b8_ahorro_sobre_ing := dividir(fe_b8_ahorro_neto, fe_b1_ing_total)]
 dataset[, fe_b8_activos_sobre_deuda := dividir(fe_b6_patrimonio_banco, fe_b5_deuda_total)]
 dataset[, fe_b8_deuda_sobre_ing := dividir(fe_b5_deuda_total, fe_b1_ing_total)]
 dataset[, fe_b8_saldo_meses_sueldo := dividir(mcuentas_saldo, fe_b1_ing_sueldo)]
 dataset[, fe_b8_consumo_sobre_ing := dividir(fe_b4_consumo_total, fe_b1_ing_total)]
 dataset[, fe_b8_compromisos_fijos_sobre_ing := dividir(suma(fe_b4_debaut_monto, fe_b4_servicios_monto), fe_b1_ing_total)]
 dataset[, fe_b8_comisiones_sobre_ing := dividir(fe_b2_comisiones_total, fe_b1_ing_total)]

 # ---- Bloque 10: rentabilidad
 dataset[, fe_b10_rent_por_producto := dividir(mrentabilidad, cproductos)]
 dataset[, fe_b10_rent_mes_vs_anual := dividir(mrentabilidad, mrentabilidad_annual / 12)]
 dataset[, fe_b10_margen_total := suma(mactivos_margen, mpasivos_margen)]
 dataset[, fe_b10_share_margen_pasivo := dividir(mpasivos_margen, fe_b10_margen_total)]
 dataset[, fe_b10_share_comisiones := dividir(mcomisiones, mrentabilidad)]
 dataset[, fe_b10_flag_rent_negativa := flag(mrentabilidad < 0)]
 dataset[, fe_b10_rent_sobre_patrimonio := dividir(mrentabilidad, fe_b6_patrimonio_banco)]
 dataset[, fe_b10_comision_mant_por_producto := dividir(mcomisiones_mantenimiento, cproductos)]

 # ---- Bloque 11: engagement digital
 dataset[, fe_b11_canales_adheridos := suma(thomebanking, tmobile_app, tcallcenter)]
 dataset[, fe_b11_trx_digital := suma(chomebanking_transacciones, cmobile_app_trx)]
 dataset[, fe_b11_share_digital := dividir(fe_b11_trx_digital, fe_b3_trx_total)]
 dataset[, fe_b11_share_app_en_digital := dividir(cmobile_app_trx, fe_b11_trx_digital)]
 dataset[, fe_b11_flag_app_sin_uso := flag(tmobile_app == 1 & cmobile_app_trx == 0)]
 dataset[, fe_b11_flag_hb_sin_uso := flag(thomebanking == 1 & chomebanking_transacciones == 0)]
 dataset[, fe_b11_flag_solo_presencial := flag(fe_b3_trx_presencial > 0 & fe_b11_trx_digital == 0)]
 dataset[, fe_b11_callcenter_sobre_trx := dividir(ccallcenter_transacciones, fe_b3_trx_total)]
 dataset[, fe_b11_trx_digital_por_canal := dividir(fe_b11_trx_digital, suma(thomebanking, tmobile_app))]

 # ==== Ampliacion de bloques (Anexo B del documento; paso 3): b2, b4, b9 x 10 y b5, b7, b8 x 5 ====
 # Se calculan siempre; entran al modelo solo con fe_intrames.ampliacion = 1 (junto con su bloque)
 # o nombradas en features_extra. Los nombres tienen que coincidir con FE_AMPLIACION.

 # ---- b4 (primero: b8 usa fe_b4_consumo_recurrente)
 dataset[, fe_b4_consumo_recurrente := suma(fe_b4_debaut_monto, fe_b4_servicios_monto)]
 dataset[, fe_b4_consumo_no_recurrente := suma(fe_b4_tc_consumo_total, mautoservicio)]
 dataset[, fe_b4_tc_consumo_pesos_total := suma(Visa_mconsumospesos, Master_mconsumospesos)]
 dataset[, fe_b4_tc_consumo_max := pmax(Visa_mconsumototal, Master_mconsumototal, na.rm= TRUE)]
 dataset[, fe_b4_tc_ticket_visa := dividir(Visa_mconsumototal, Visa_cconsumos)]
 dataset[, fe_b4_tc_ticket_master := dividir(Master_mconsumototal, Master_cconsumos)]
 dataset[, fe_b4_share_recurrente := dividir(fe_b4_consumo_recurrente, fe_b4_consumo_total)]
 dataset[, fe_b4_share_tc := dividir(fe_b4_tc_consumo_total, fe_b4_consumo_total)]
 # fe_b4_recurrente_pct_pares: en la seccion de pares
 dataset[, fe_b4_flag_recurrente_dominante := flag(fe_b4_consumo_recurrente > fe_b4_consumo_no_recurrente)]

 # ---- b2
 dataset[, fe_b2_egr_integral := suma(fe_b2_egr_total, mautoservicio)]
 dataset[, fe_b2_egr_sin_tc := fe_b2_egr_total - fe_b4_tc_consumo_total]
 dataset[, fe_b2_egr_salidas_directas := suma(mtransferencias_emitidas, mextraccion_autoservicio, mcheques_emitidos)]
 dataset[, fe_b2_egr_sin_transferencias := fe_b2_egr_total - mtransferencias_emitidas]
 dataset[, fe_b2_share_transferencias := dividir(mtransferencias_emitidas, fe_b2_egr_total)]
 dataset[, fe_b2_share_retiros := dividir(mextraccion_autoservicio, fe_b2_egr_total)]
 dataset[, fe_b2_egr_sobre_saldo := dividir(fe_b2_egr_total, mcuentas_saldo)]
 # fe_b2_salidas_directas_pct_pares: en la seccion de pares
 dataset[, fe_b2_transf_sobre_efectivo := dividir(mtransferencias_emitidas, fe_b2_egr_efectivo)]
 dataset[, fe_b2_flag_salidas_dominantes := flag(fe_b2_egr_salidas_directas > fe_b4_tc_consumo_total &
 fe_b2_egr_total > mcuentas_saldo)]

 # ---- b9
 dataset[, fe_b9_tc_saldo_max := pmax(Visa_msaldototal, Master_msaldototal, na.rm= TRUE)]
 dataset[, fe_b9_tc_utilizacion_max := pmax(dividir(Visa_msaldototal, Visa_mlimitecompra),
 dividir(Master_msaldototal, Master_mlimitecompra), na.rm= TRUE)]
 dataset[, fe_b9_tc_cobertura_min_peor := pmin(dividir(Visa_mpagado, Visa_mpagominimo),
 dividir(Master_mpagado, Master_mpagominimo), na.rm= TRUE)]
 # Finiciomora en este dataset ya viene en dias (hasta foto_mes), no como fecha: no hay conversion que hacer
 dataset[, fe_b9_tc_antiguedad_mora_max := pmax(Visa_Finiciomora, Master_Finiciomora, na.rm= TRUE)]
 dataset[, fe_b9_tc_saldo_pesos_total := suma(Visa_msaldopesos, Master_msaldopesos)]
 dataset[, fe_b9_tc_pagos_pesos_total := suma(Visa_mpagospesos, Master_mpagospesos)]
 dataset[, fe_b9_tc_pago_pesos_sobre_saldo := dividir(fe_b9_tc_pagos_pesos_total, fe_b9_tc_saldo_pesos_total)]
 dataset[, fe_b9_tc_limite_fin_total := suma(Visa_mfinanciacion_limite, Master_mfinanciacion_limite)]
 # fe_b9_tc_utilizacion_max_pct_pares: en la seccion de pares
 # por tarjeta: mora en esa tarjeta Y pago < minimo en esa misma tarjeta (sin tarjeta o con NA cuenta como 0)
 dataset[, fe_b9_flag_mora_y_pago_bajo := flag(
 (Visa_delinquency %in% 1 & (Visa_mpagado < Visa_mpagominimo) %in% TRUE) |
 (Master_delinquency %in% 1 & (Master_mpagado < Master_mpagominimo) %in% TRUE))]

 # ---- b7
 dataset[, fe_b7_share_ahorro := dividir(mcaja_ahorro, suma(mcaja_ahorro, mcuenta_corriente))]
 dataset[, fe_b7_saldo_ahorro_por_cuenta := dividir(mcaja_ahorro, ccaja_ahorro)]
 dataset[, fe_b7_deuda_tc_por_tarjeta := dividir(fe_b9_tc_saldo_total, fe_b7_tc_cant)]
 dataset[, fe_b7_saldo_cuentas_sobre_deuda := dividir(mcuentas_saldo, fe_b5_deuda_total)]
 dataset[, fe_b7_flag_descubierto_saldo_negativo := flag(cdescubierto_preacordado > 0 & mcuenta_corriente < 0)]

 # ---- b5
 dataset[, fe_b5_share_personales := dividir(mprestamos_personales, fe_b5_prest_monto)]
 dataset[, fe_b5_prest_personal_prom := dividir(mprestamos_personales, cprestamos_personales)]
 dataset[, fe_b5_share_deuda_tc := dividir(fe_b9_tc_saldo_total, fe_b5_deuda_total)]
 dataset[, fe_b5_deuda_sobre_saldo := dividir(fe_b5_deuda_total, mcuentas_saldo)]
 dataset[, fe_b5_flag_deuda_multiple_alta := flag(fe_b5_prest_monto > 0 & fe_b9_tc_saldo_total > 0 &
 fe_b5_deuda_total > fe_b6_patrimonio_banco)]

 # ---- b8
 dataset[, fe_b8_saldo_sobre_egr := dividir(mcuentas_saldo, fe_b2_egr_total)]
 dataset[, fe_b8_saldo_sobre_fijos := dividir(mcuentas_saldo, fe_b4_consumo_recurrente)]
 dataset[, fe_b8_tc_deuda_sobre_sueldo := dividir(fe_b9_tc_saldo_total, fe_b1_ing_sueldo)]
 dataset[, fe_b8_ahorro_sobre_saldo := dividir(fe_b8_ahorro_neto, mcuentas_saldo)]
 # "alguna tarjeta con mora" = fe_b9_flag_mora_tc (sin tarjeta cuenta como 0)
 dataset[, fe_b8_flag_presion_multiple := flag(fe_b2_egr_total > fe_b1_ing_total &
 mcuentas_saldo < fe_b2_egr_total & fe_b9_flag_mora_tc == 1)]

 # ---- Comparacion con pares: percentil dentro de foto_mes x cohorte (edad x antiguedad)
 pct_pares <- c(
 fe_b1_ing_total_pct_pares = "fe_b1_ing_total",
 fe_b2_egr_total_pct_pares = "fe_b2_egr_total",
 fe_b3_trx_total_pct_pares = "fe_b3_trx_total",
 fe_b3_ctrx_quarter_pct_pares = "ctrx_quarter",
 fe_b4_consumo_total_pct_pares = "fe_b4_consumo_total",
 fe_b5_deuda_total_pct_pares = "fe_b5_deuda_total",
 fe_b6_patrimonio_pct_pares = "fe_b6_patrimonio_banco",
 fe_b7_cproductos_pct_pares = "cproductos",
 fe_b7_saldo_cuentas_pct_pares = "mcuentas_saldo",
 fe_b8_ahorro_neto_pct_pares = "fe_b8_ahorro_neto",
 fe_b9_tc_saldo_sobre_limite_pct_pares = "fe_b9_tc_saldo_sobre_limite",
 fe_b10_rent_pct_pares = "mrentabilidad",
 fe_b10_rent_annual_pct_pares = "mrentabilidad_annual",
 fe_b11_trx_digital_pct_pares = "fe_b11_trx_digital",
 # ampliacion (Anexo B)
 fe_b2_salidas_directas_pct_pares = "fe_b2_egr_salidas_directas",
 fe_b4_recurrente_pct_pares = "fe_b4_consumo_recurrente",
 fe_b9_tc_utilizacion_max_pct_pares = "fe_b9_tc_utilizacion_max"
 )
 cortes_edad <- c(-Inf, c(30, 40, 50, 65), Inf)
 cortes_antig <- c(-Inf, c(12, 36, 120, 240), Inf)
 dataset[, cohorte_pares_tmp := paste(cut(cliente_edad, cortes_edad, right= FALSE),
 cut(cliente_antiguedad, cortes_antig, right= FALSE))]
 percentil <- function(x) frank(x, ties.method= "average", na.last= "keep") / sum(!is.na(x))
 for (nueva in names(pct_pares)) {
 origen <- pct_pares[[nueva]]
 dataset[, (nueva) := percentil(get(origen)), by= list(foto_mes, cohorte_pares_tmp)]
 }
 dataset[, cohorte_pares_tmp := NULL]
 # ---- Se quedan solo las 78 FE seleccionadas (el resto son auxiliares)
 sobran <- setdiff(grep("^fe_b[0-9]+_", names(dataset), value= TRUE), FE_SELECCIONADAS)
 if (length(sobran)) dataset[, (sobran) := NULL]
 invisible(dataset)
}
