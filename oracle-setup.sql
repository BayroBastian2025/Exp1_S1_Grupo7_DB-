-- ==========================================================
-- Script de preparacion del esquema en Oracle (Oracle SQL Developer)
-- Ejecutar conectado como SYSDBA / SYSTEM antes de correr la app.
-- Ajusta el nombre de usuario/clave si cambiaste algo en
-- application.properties.
-- ==========================================================

-- Si usas Oracle XE con PDB (XEPDB1), primero conectate a la PDB:
-- ALTER SESSION SET CONTAINER = XEPDB1;

CREATE USER banco_batch IDENTIFIED BY banco_batch;

GRANT CONNECT, RESOURCE, DBA TO banco_batch;
ALTER USER banco_batch QUOTA UNLIMITED ON USERS;

-- Spring Batch + Hibernate crean las tablas automaticamente
-- (spring.batch.jdbc.initialize-schema=always / spring.jpa.hibernate.ddl-auto=update)
-- por lo que no es necesario crear tablas manualmente aqui.
