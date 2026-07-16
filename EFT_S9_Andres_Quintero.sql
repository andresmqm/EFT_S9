--CASO FINAL:

--USER:

SHOW USER;


SET SERVEROUTPUT ON;


--CREACION DE FUNCION PORCENTAJE EXPERIENCIA

CREATE OR REPLACE FUNCTION fn_obtener_ptje_experiencia(

p_numrun IN NUMBER)

RETURN NUMBER IS

v_fecha_antigua DATE;
v_annos NUMBER;
v_puntaje NUMBER := 0;
v_err_rutina VARCHAR2(100) := 'fn_obtener_ptje_experiencia';
v_err_mensaje VARCHAR2(250);

BEGIN

SELECT 
MIN(fecha_contrato)
INTO v_fecha_antigua
FROM ANTECEDENTES_LABORALES
WHERE numrun = p_numrun;


IF v_fecha_antigua IS NULL THEN

RETURN 0;

END IF;

v_annos := TRUNC(MONTHS_BETWEEN(SYSDATE, v_fecha_antigua)/12);


SELECT 
ptje_experiencia
INTO v_puntaje
FROM PTJE_ANNOS_EXPERIENCIA
WHERE v_annos BETWEEN rango_annos_ini AND rango_annos_ter;

RETURN ROUND(v_puntaje);


EXCEPTION

WHEN NO_DATA_FOUND THEN

v_err_mensaje := 'ORA-01403: No se ha encontrado ningún dato';


INSERT INTO ERROR_PROCESO (ID_ERROR, RUTINA_ERROR, MENSAJE_ERROR)
VALUES(SEQ_ERROR.NEXTVAL, v_err_rutina, v_err_mensaje);

RETURN 0;


WHEN OTHERS THEN

v_err_mensaje := SUBSTR(SQLERRM,1,250);


INSERT INTO ERROR_PROCESO (ID_ERROR, RUTINA_ERROR, MENSAJE_ERROR)
VALUES (SEQ_ERROR.NEXTVAL, v_err_rutina, v_err_mensaje);

COMMIT;

RETURN 0;

END;
/


--CREACION DE FUNCION PORCENTAJE PAIS

CREATE OR REPLACE FUNCTION fn_obtener_ptje_pais(

p_numrun IN NUMBER)

RETURN NUMBER IS

v_cod_pais NUMBER;
v_puntaje NUMBER := 0;
v_err_rutina VARCHAR2(100) := 'fn_obtener_ptje_pais';
v_err_mensaje VARCHAR2(250);

BEGIN


SELECT i.cod_pais
INTO v_cod_pais
FROM POSTULACION_PASANTIA_PERFEC p
JOIN PASANTIA_PERFECCIONAMIENTO g ON (p.cod_programa = g.cod_programa)
JOIN INSTITUCION i ON (g.cod_inst = i.cod_inst)
WHERE p.numrun = p_numrun;


SELECT ptje_pais
INTO v_puntaje
FROM PTJE_PAIS_POSTULA
WHERE cod_pais = v_cod_pais;


RETURN ROUND(v_puntaje);


EXCEPTION

WHEN NO_DATA_FOUND THEN

v_err_mensaje := 'ORA-01403: No se ha encontrado ningún dato';


INSERT INTO ERROR_PROCESO (ID_ERROR, RUTINA_ERROR, MENSAJE_ERROR)
VALUES (SEQ_ERROR.NEXTVAL, v_err_rutina, v_err_mensaje);


RETURN 0;


WHEN OTHERS THEN

v_err_mensaje := SUBSTR(SQLERRM,1,250);


INSERT INTO ERROR_PROCESO (ID_ERROR, RUTINA_ERROR, MENSAJE_ERROR)
VALUES(SEQ_ERROR.NEXTVAL, v_err_rutina, v_err_mensaje);

COMMIT;

RETURN 0;

END;
/

--CREAMOS EL PACKAGE

CREATE OR REPLACE PACKAGE pkg_becas IS

v_ptje_extra_calculado NUMBER := 0;


FUNCTION fn_calcular_ptje_extra(

p_numrun NUMBER,
p_porcentaje_param NUMBER,
p_ptje_exp NUMBER,
p_ptje_pais NUMBER)

RETURN NUMBER;


END pkg_becas;
/


--CREAMOS EL PACKAGE BODY

CREATE OR REPLACE PACKAGE BODY pkg_becas IS


FUNCTION fn_calcular_ptje_extra(

p_numrun NUMBER,
p_porcentaje_param NUMBER,
p_ptje_exp NUMBER,
p_ptje_pais NUMBER)

RETURN NUMBER IS


v_cant_establecimientos NUMBER;
v_suma_horas NUMBER;
v_resultado NUMBER :=0;


BEGIN


SELECT 
COUNT(DISTINCT establecimiento),
NVL(SUM(horas_semanales),0)
INTO v_cant_establecimientos, v_suma_horas
FROM ANTECEDENTES_LABORALES
WHERE numrun=p_numrun;



IF 
v_cant_establecimientos > 1 AND v_suma_horas > 30 THEN


v_resultado := ROUND((p_ptje_exp + p_ptje_pais) * (p_porcentaje_param/100));

ELSE v_resultado:=0;

END IF;


v_ptje_extra_calculado:=v_resultado;


RETURN v_ptje_extra_calculado;



EXCEPTION

WHEN OTHERS THEN

v_ptje_extra_calculado:=0;

RETURN 0;


END fn_calcular_ptje_extra;


END pkg_becas;
/


--CREAMOS EL PROCEDIMIENTO

CREATE OR REPLACE PROCEDURE prc_procesar_postulantes(

p_porcentaje NUMBER)

IS

BEGIN


EXECUTE IMMEDIATE 
'TRUNCATE TABLE DETALLE_PUNTAJE_POSTULACION';

EXECUTE IMMEDIATE 
'TRUNCATE TABLE RESULTADO_POSTULACION';

EXECUTE IMMEDIATE 
'TRUNCATE TABLE ERROR_PROCESO';


FOR r IN

(SELECT 
a.numrun,
TO_CHAR(a.numrun, 'FM99G999G999') ||'-'|| a.dvrun AS run_formateado,
TRIM(a.pnombre||' '|| NVL(a.snombre,'')||' '||a.apaterno||' '||a.amaterno) AS nombre_completo
FROM ANTECEDENTES_PERSONALES a
JOIN POSTULACION_PASANTIA_PERFEC p ON (a.numrun=p.numrun)
ORDER BY a.numrun
)

LOOP

DECLARE

v_ptje_exp NUMBER;
v_ptje_pais NUMBER;
v_ptje_extra NUMBER;


BEGIN


v_ptje_exp := fn_obtener_ptje_experiencia(r.numrun);
v_ptje_pais := fn_obtener_ptje_pais(r.numrun);
v_ptje_extra := pkg_becas.fn_calcular_ptje_extra

(
r.numrun,
p_porcentaje,
v_ptje_exp,
v_ptje_pais
);

INSERT INTO DETALLE_PUNTAJE_POSTULACION( RUN_POSTULANTE, NOMBRE_POSTULANTE, PTJE_ANNOS_EXP, PTJE_PAIS_POSTULA, PTJE_EXTRA)
VALUES(TRIM(r.run_formateado), r.nombre_completo, v_ptje_exp, v_ptje_pais, v_ptje_extra);

END;


END LOOP;


COMMIT;


END;
/

--CREAMOS EL TRIGGER

CREATE OR REPLACE TRIGGER trg_resultado_postulacion

AFTER INSERT 
ON DETALLE_PUNTAJE_POSTULACION

FOR EACH ROW


DECLARE

v_puntaje_final NUMBER;
v_resultado VARCHAR2(20);


BEGIN


v_puntaje_final := ROUND(NVL(:NEW.ptje_annos_exp,0) + NVL(:NEW.ptje_pais_postula,0) + NVL(:NEW.ptje_extra,0));

IF 
v_puntaje_final >=2500 THEN

v_resultado:='SELECCIONADO';

ELSE

v_resultado:='NO SELECCIONADO';

END IF;



INSERT INTO RESULTADO_POSTULACION (RUN_POSTULANTE, PTJE_FINAL_POST, RESULTADO_POST)
VALUES (:NEW.RUN_POSTULANTE, v_puntaje_final, v_resultado);


END;
/


--EJECUCION DEL PROCESO CON EL 35$
EXEC prc_procesar_postulantes(35);



SELECT *
FROM DETALLE_PUNTAJE_POSTULACION

SELECT *
FROM RESULTADO_POSTULACION

SELECT *
FROM ERROR_PROCESO;
















