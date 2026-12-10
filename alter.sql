-- Практична робота №8. Демонстрація ALTER, TRUNCATE, DROP і помилки зовнішнього ключа.
-- Запуск після schema.sql:  psql -h localhost -U anastasiia -d college -f alter.sql
-- DDL у PostgreSQL транзакційний: усе виконується в одній транзакції й наприкінці
-- відкочується, тож структура з schema.sql лишається незмінною.
\set ON_ERROR_STOP off
\pset footer off
BEGIN;

-- Тестові дані
INSERT INTO college.departments (code, name) VALUES ('IPZ', 'Кафедра інженерії програмного забезпечення');
INSERT INTO college.courses (department_id, code, title, credits, tuition_fee)
SELECT department_id, v.code, v.title, v.credits, v.fee
FROM college.departments,
     (VALUES ('DB', 'Бази даних', 5, 1250.50), ('OS', 'Операційні системи', 4, 999.99)) v(code, title, credits, fee);

\echo '===== 1. ALTER: додавання, значення за замовчуванням і видалення стовпця'
ALTER TABLE college.courses ADD COLUMN description TEXT;
\echo '-- після ADD COLUMN: наявні рядки отримали NULL'
SELECT code, description FROM college.courses ORDER BY code;

ALTER TABLE college.courses ALTER COLUMN description SET DEFAULT 'опис відсутній';
INSERT INTO college.courses (department_id, code, title, credits)
SELECT department_id, 'NET', 'Комп''ютерні мережі', 3 FROM college.departments;
UPDATE college.courses SET description = 'Проєктування реляційних БД' WHERE code = 'DB';
\echo '-- після SET DEFAULT: DEFAULT діє лише на нові рядки (NET), старі (OS) лишаються NULL'
SELECT code, description FROM college.courses ORDER BY code;

ALTER TABLE college.courses DROP COLUMN description;
\echo '-- після DROP COLUMN: стовпця немає, введений опис курсу DB втрачено'
SELECT column_name FROM information_schema.columns
WHERE table_schema = 'college' AND table_name = 'courses' ORDER BY ordinal_position;

\echo '===== 2. TRUNCATE і DROP на тимчасовій таблиці'
CREATE TEMP TABLE test_log (
    id  INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    msg TEXT NOT NULL
);
INSERT INTO test_log (msg) VALUES ('перший'), ('другий'), ('третій');
SELECT count(*) AS "рядків до TRUNCATE" FROM test_log;

TRUNCATE test_log RESTART IDENTITY;
SELECT count(*) AS "рядків після TRUNCATE" FROM test_log;
\echo '-- структура збереглася: таблиця існує, і в неї можна вставляти (id знову з 1)'
SELECT column_name, data_type FROM information_schema.columns
WHERE table_name = 'test_log' ORDER BY ordinal_position;
INSERT INTO test_log (msg) VALUES ('після TRUNCATE') RETURNING id, msg;

DROP TABLE test_log;
\echo '-- після DROP: таблиці немає разом зі структурою'
SELECT to_regclass('pg_temp.test_log') AS "test_log після DROP";
SAVEPOINT s; SELECT * FROM test_log; ROLLBACK TO s;

\echo '===== 3. DROP / TRUNCATE таблиці, на яку посилається зовнішній ключ'
SAVEPOINT s; DROP TABLE college.departments; ROLLBACK TO s;
SAVEPOINT s; DROP TABLE library.book;        ROLLBACK TO s;
SAVEPOINT s; TRUNCATE college.departments;   ROLLBACK TO s;

\echo '-- DROP ... CASCADE видаляє не courses, а лише обмеження fk_courses_department'
SAVEPOINT s;
DROP TABLE college.departments CASCADE;
SELECT to_regclass('college.departments') AS departments, to_regclass('college.courses') AS courses,
       (SELECT count(*) FROM college.courses) AS "рядків у courses",
       (SELECT count(*) FROM information_schema.table_constraints
         WHERE constraint_name = 'fk_courses_department') AS "FK лишилось";
ROLLBACK TO s;

\echo '===== 4. Небезпечні зміни структури'
\echo '-- звуження типу: дані, що не вміщуються, не дають виконати ALTER'
SAVEPOINT s; ALTER TABLE college.courses ALTER COLUMN title TYPE VARCHAR(5); ROLLBACK TO s;
\echo '-- зміна типу з USING: ALTER проходить, але копійки мовчки округлено'
SAVEPOINT s;
ALTER TABLE college.courses ALTER COLUMN tuition_fee TYPE INTEGER USING tuition_fee::INTEGER;
SELECT code, tuition_fee FROM college.courses ORDER BY code;
ROLLBACK TO s;
\echo '-- SET NOT NULL на стовпці, де вже є NULL (дата народження невідома)'
INSERT INTO college.students (last_name, first_name, group_code, email)
    VALUES ('Дишлюк', 'Анастасія', 'ІПЗ-41', 'student@example.com');
SAVEPOINT s; ALTER TABLE college.students ALTER COLUMN birth_date SET NOT NULL; ROLLBACK TO s;

ROLLBACK;
\echo '===== Транзакцію відкочено: структура відповідає schema.sql'
SELECT count(*) AS "таблиць у college і library" FROM information_schema.tables
WHERE table_schema IN ('college', 'library');
