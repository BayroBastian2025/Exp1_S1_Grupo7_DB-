# Banco Batch — Migración de Procesos Legacy (PBY2203, Semana 1)

## Objetivo del proyecto

Modernizar tres procesos batch legacy del **Banco XYZ** (originalmente
implementados como scripts sobre archivos CSV, ver
[`bank_legacy_data`](https://github.com/KariVillagran/bank_legacy_data))
utilizando **Spring Batch**, garantizando integridad y consistencia de los
datos mediante validaciones, detección de anomalías y manejo de errores
en cada `ItemProcessor`.

Se implementan **tres Jobs independientes**, cada uno con su propio
`Step` de lectura (CSV) → procesamiento (validación/transformación) →
escritura (Oracle):

| # | Job | Origen (CSV) | Destino (tabla Oracle) |
|---|-----|---------------|--------------------------|
| 1 | `jobReporteTransaccionesDiarias` | `transacciones.csv` | `TRANSACCION_DIARIA` |
| 2 | `jobCalculoInteresesMensuales` | `intereses.csv` | `CUENTA_INTERES` |
| 3 | `jobEstadosCuentaAnuales` | `cuentas_anuales.csv` | `MOVIMIENTO_ANUAL` |

## Estructura del código

```
banco-batch/
├── pom.xml
├── oracle-setup.sql                 # script para crear el usuario/esquema en Oracle
├── src/main/java/cl/duoc/bancobatch/
│   ├── BancoBatchApplication.java   # arranca la app y ejecuta los 3 Jobs en orden
│   ├── config/
│   │   ├── TransaccionJobConfig.java    # Job 1: reader/writer/step/job
│   │   ├── CuentaJobConfig.java         # Job 2: reader/writer/step/job
│   │   └── CuentaAnualJobConfig.java    # Job 3: reader/writer/step/job
│   ├── model/
│   │   ├── TransaccionCsv.java / Transaccion.java      # DTO crudo / entidad JPA
│   │   ├── CuentaCsv.java / Cuenta.java
│   │   └── CuentaAnualCsv.java / CuentaAnual.java
│   ├── processor/
│   │   ├── TransaccionItemProcessor.java   # detecta anomalías en transacciones
│   │   ├── CuentaItemProcessor.java        # aplica tasa de interés según tipo
│   │   └── CuentaAnualItemProcessor.java   # valida movimientos anuales
│   └── repository/
│       ├── TransaccionRepository.java
│       ├── CuentaRepository.java
│       └── CuentaAnualRepository.java
└── src/main/resources/
    ├── application.properties       # datasource Oracle + config Spring Batch
    └── data/
        ├── transacciones.csv
        ├── intereses.csv
        └── cuentas_anuales.csv
```

### ¿Por qué esta separación?

- **DTO crudo (`*Csv`) vs. Entidad JPA (`Transaccion`, `Cuenta`, `CuentaAnual`)**:
  el `FlatFileItemReader` mapea el CSV a un objeto simple sin reglas de
  negocio. El `ItemProcessor` es quien transforma ese DTO en la entidad
  final, aplicando validaciones y cálculos. Esto separa claramente
  **lectura** de **transformación**, como pide la actividad.
- **Un `*JobConfig` por proceso**: cada archivo de configuración define
  su propio `Reader`, `Writer`, `Step` y `Job`, evitando una única clase
  gigante y facilitando ubicar rápidamente cada componente.

## Reglas de negocio y manejo de errores

Cada `ItemProcessor` implementa reglas específicas según el proceso:

**`TransaccionItemProcessor` (Job 1)**
- Descarta (vía `skip`) registros sin `id`, `fecha` o `tipo`, o con `tipo`
  distinto de `debito`/`credito`.
- Marca como **anomalía** las transacciones con `monto = 0`.
- Marca como **anomalía** un `debito` con monto negativo y lo normaliza
  a valor absoluto (dato legacy mal cargado).

**`CuentaItemProcessor` (Job 2)**
- Descarta cuentas con `tipo` desconocido (distinto de
  `ahorro`/`prestamo`/`hipoteca`).
- Aplica tasa mensual: `ahorro 0.5%`, `prestamo 1.2%`, `hipoteca 0.8%`
  (ajustables en el processor) y calcula `saldoFinal`.
- Marca como **anomalía** cuentas con `saldo = 0` (no se les aplica
  interés) o con `edad` fuera de un rango plausible (0–120).

**`CuentaAnualItemProcessor` (Job 3)**
- Descarta registros sin `cuenta_id` o `transaccion`, o con un tipo de
  transacción no reconocido (`deposito`, `retiro`, `compra`).
- Marca como **anomalía** movimientos con `monto = 0` para revisión
  posterior en auditoría.

Adicionalmente, cada `Step` está configurado con `.faultTolerant()` +
`.skip(Exception.class)` + `.skipLimit(20)`, de modo que si una fila
individual falla la validación, el `Job` **no se detiene por completo**:
se registra el error (logs) y se continúa con el resto del archivo.

## Requisitos previos

- JDK 17+
- Maven 3.9+
- Oracle Database (probado con Oracle XE 21c / Oracle SQL Developer)

## Configuración de la base de datos

1. Abrí `oracle-setup.sql` en Oracle SQL Developer y ejecutalo conectado
   como usuario administrador (crea el usuario `banco_batch`).
2. Revisá `src/main/resources/application.properties` y ajustá si es
   necesario:
   - `spring.datasource.url` (host, puerto y `SERVICE_NAME`/SID reales)
   - `spring.datasource.username` / `password`

Spring Batch y Hibernate crean automáticamente todas las tablas
necesarias (metadata de Batch + `TRANSACCION_DIARIA`,
`CUENTA_INTERES`, `MOVIMIENTO_ANUAL`) la primera vez que se ejecuta la
aplicación, gracias a:
```properties
spring.batch.jdbc.initialize-schema=always
spring.jpa.hibernate.ddl-auto=update
```

## Cómo ejecutar el proyecto

```bash
mvn clean install
mvn spring-boot:run
```

Al levantar la aplicación, `BancoBatchApplication` dispara **en orden**
los tres Jobs (transacciones → intereses → estados de cuenta anuales) y
en la consola vas a ver el estado de cada uno:

```
>>> Ejecutando Job: jobReporteTransaccionesDiarias (Reporte de Transacciones Diarias)
>>> Job jobReporteTransaccionesDiarias finalizado con estado: COMPLETED
>>> Ejecutando Job: jobCalculoInteresesMensuales (Calculo de Intereses Mensuales)
>>> Job jobCalculoInteresesMensuales finalizado con estado: COMPLETED
>>> Ejecutando Job: jobEstadosCuentaAnuales (Generacion de Estados de Cuenta Anuales)
>>> Job jobEstadosCuentaAnuales finalizado con estado: COMPLETED
```

Las anomalías detectadas se ven como `WARN` en el log, por ejemplo:
```
WARN ... Anomalia detectada en transaccion id=3 -> Debito con monto negativo, normalizado a valor absoluto;
WARN ... Anomalia detectada en cuenta_id=104 -> Saldo en cero, no se aplica interes;
```

## Verificar los resultados en Oracle SQL Developer

```sql
SELECT * FROM TRANSACCION_DIARIA;
SELECT * FROM CUENTA_INTERES;
SELECT * FROM MOVIMIENTO_ANUAL;

-- Ver solo las anomalías detectadas por cada Job
SELECT * FROM TRANSACCION_DIARIA WHERE ANOMALIA = 1;
SELECT * FROM CUENTA_INTERES WHERE ANOMALIA = 1;
SELECT * FROM MOVIMIENTO_ANUAL WHERE ANOMALIA = 1;
```

## Evidencia de ejecución

> Agregar en esta sección (o en una carpeta `evidencia/`) las capturas
> de pantalla de:
> 1. La consola mostrando los 3 Jobs en estado `COMPLETED`.
> 2. Las tablas `TRANSACCION_DIARIA`, `CUENTA_INTERES` y
>    `MOVIMIENTO_ANUAL` con datos en Oracle SQL Developer.
> 3. Las tablas de metadata de Spring Batch (`BATCH_JOB_EXECUTION`,
>    `BATCH_STEP_EXECUTION`) mostrando el historial de ejecuciones.

## Autores

Grupo — Desarrollo Backend III (PBY2203) — Duoc UC
