-- Практична робота №8. Повна структура навчальної бази college (PostgreSQL 16).
-- Дишлюк Анастасія, ІПЗ-41
--   library — реляційна схема «Бібліотека коледжу» з практичної №4;
--   college — таблиці з практичної №7 (на них виконується alter.sql).
-- Створює все з нуля:  psql -h localhost -U anastasiia -d college -v ON_ERROR_STOP=1 -f schema.sql
BEGIN;

DROP SCHEMA IF EXISTS library CASCADE;
DROP SCHEMA IF EXISTS college CASCADE;
CREATE SCHEMA library;
CREATE SCHEMA college;

-- ============================== library ==============================

CREATE TABLE library.category (
    code        VARCHAR(10)  NOT NULL,
    name        VARCHAR(100) NOT NULL,
    parent_code VARCHAR(10),
    CONSTRAINT pk_category PRIMARY KEY (code),
    CONSTRAINT uq_category_name UNIQUE (name),
    CONSTRAINT fk_category_parent FOREIGN KEY (parent_code)
        REFERENCES library.category (code) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT chk_category_not_self CHECK (parent_code <> code)
);

CREATE TABLE library.book (
    isbn          CHAR(13)     NOT NULL,
    title         VARCHAR(200) NOT NULL,
    pub_year      SMALLINT     NOT NULL,
    publisher     VARCHAR(100) NOT NULL,
    pages         INTEGER,
    language      CHAR(2)      NOT NULL DEFAULT 'uk',
    category_code VARCHAR(10)  NOT NULL,
    CONSTRAINT pk_book PRIMARY KEY (isbn),
    CONSTRAINT fk_book_category FOREIGN KEY (category_code)
        REFERENCES library.category (code) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT chk_book_isbn CHECK (isbn ~ '^[0-9]{13}$'),
    CONSTRAINT chk_book_year CHECK (pub_year BETWEEN 1450 AND 2100),
    CONSTRAINT chk_book_pages CHECK (pages > 0),
    CONSTRAINT chk_book_language CHECK (language ~ '^[a-z]{2}$')
);

CREATE TABLE library.author (
    author_id  INTEGER GENERATED ALWAYS AS IDENTITY,
    full_name  VARCHAR(150) NOT NULL,
    birth_year SMALLINT,
    CONSTRAINT pk_author PRIMARY KEY (author_id),
    CONSTRAINT chk_author_birth_year CHECK (birth_year BETWEEN 1000 AND 2100)
);

-- M:N Автор — Видання
CREATE TABLE library.book_author (
    isbn         CHAR(13) NOT NULL,
    author_id    INTEGER  NOT NULL,
    author_order SMALLINT NOT NULL,
    CONSTRAINT pk_book_author PRIMARY KEY (isbn, author_id),
    CONSTRAINT uq_book_author_order UNIQUE (isbn, author_order),
    CONSTRAINT fk_book_author_book FOREIGN KEY (isbn)
        REFERENCES library.book (isbn) ON UPDATE CASCADE ON DELETE CASCADE,
    CONSTRAINT fk_book_author_author FOREIGN KEY (author_id)
        REFERENCES library.author (author_id) ON DELETE RESTRICT,
    CONSTRAINT chk_book_author_order CHECK (author_order >= 1)
);

CREATE TABLE library.copy (
    inv_no      VARCHAR(12) NOT NULL,
    isbn        CHAR(13)    NOT NULL,
    received_on DATE        NOT NULL DEFAULT CURRENT_DATE,
    shelf       VARCHAR(20) NOT NULL,
    state       VARCHAR(12) NOT NULL DEFAULT 'на полиці',
    CONSTRAINT pk_copy PRIMARY KEY (inv_no),
    CONSTRAINT fk_copy_book FOREIGN KEY (isbn)
        REFERENCES library.book (isbn) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT chk_copy_inv_no CHECK (inv_no ~ '^INV-[0-9]{6}$'),
    CONSTRAINT chk_copy_state CHECK (state IN ('на полиці', 'видано', 'заброньовано', 'списано'))
);

CREATE TABLE library.reader (
    card_no       VARCHAR(10)  NOT NULL,
    full_name     VARCHAR(150) NOT NULL,
    category      VARCHAR(10)  NOT NULL,
    group_or_dept VARCHAR(50)  NOT NULL,
    phone         VARCHAR(13),
    email         VARCHAR(100) NOT NULL,
    registered_on DATE         NOT NULL DEFAULT CURRENT_DATE,
    status        VARCHAR(12)  NOT NULL DEFAULT 'активний',
    CONSTRAINT pk_reader PRIMARY KEY (card_no),
    CONSTRAINT uq_reader_email UNIQUE (email),
    CONSTRAINT chk_reader_card_no CHECK (card_no ~ '^R-[0-9]{6}$'),
    CONSTRAINT chk_reader_category CHECK (category IN ('студент', 'викладач')),
    CONSTRAINT chk_reader_phone CHECK (phone ~ '^\+380[0-9]{9}$'),
    CONSTRAINT chk_reader_email CHECK (email LIKE '_%@_%._%'),
    CONSTRAINT chk_reader_status CHECK (status IN ('активний', 'заблокований'))
);

-- M:N Читач — Примірник
CREATE TABLE library.loan (
    loan_id      INTEGER GENERATED ALWAYS AS IDENTITY,
    inv_no       VARCHAR(12)  NOT NULL,
    card_no      VARCHAR(10)  NOT NULL,
    issued_on    DATE         NOT NULL DEFAULT CURRENT_DATE,
    due_on       DATE         NOT NULL,
    returned_on  DATE,
    fine_amount  NUMERIC(8,2),
    fine_paid_on DATE,
    CONSTRAINT pk_loan PRIMARY KEY (loan_id),
    CONSTRAINT uq_loan_copy_day UNIQUE (inv_no, issued_on),
    CONSTRAINT fk_loan_copy FOREIGN KEY (inv_no)
        REFERENCES library.copy (inv_no) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_loan_reader FOREIGN KEY (card_no)
        REFERENCES library.reader (card_no) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT chk_loan_due CHECK (due_on >= issued_on),
    CONSTRAINT chk_loan_returned CHECK (returned_on >= issued_on),
    CONSTRAINT chk_loan_fine CHECK (fine_amount >= 0),
    CONSTRAINT chk_loan_fine_paid CHECK (fine_paid_on IS NULL OR fine_amount IS NOT NULL)
);
-- примірник може бути на руках лише в одного читача
CREATE UNIQUE INDEX uq_loan_one_open_per_copy ON library.loan (inv_no) WHERE returned_on IS NULL;

-- M:N Читач — Видання (+ 1:N Примірник — Бронювання «відкладає»)
CREATE TABLE library.reservation (
    res_id      INTEGER GENERATED ALWAYS AS IDENTITY,
    isbn        CHAR(13)    NOT NULL,
    card_no     VARCHAR(10) NOT NULL,
    created_at  TIMESTAMP   NOT NULL DEFAULT CURRENT_TIMESTAMP,
    status      VARCHAR(10) NOT NULL DEFAULT 'очікує',
    held_inv_no VARCHAR(12),
    CONSTRAINT pk_reservation PRIMARY KEY (res_id),
    CONSTRAINT fk_reservation_book FOREIGN KEY (isbn)
        REFERENCES library.book (isbn) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_reservation_reader FOREIGN KEY (card_no)
        REFERENCES library.reader (card_no) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_reservation_copy FOREIGN KEY (held_inv_no)
        REFERENCES library.copy (inv_no) ON UPDATE CASCADE ON DELETE SET NULL,
    CONSTRAINT chk_reservation_status CHECK (status IN ('очікує', 'готове', 'виконане', 'скасоване')),
    CONSTRAINT chk_reservation_ready CHECK (status <> 'готове' OR held_inv_no IS NOT NULL)
);
-- одне активне бронювання читача на видання
CREATE UNIQUE INDEX uq_reservation_one_active ON library.reservation (isbn, card_no)
    WHERE status IN ('очікує', 'готове');

-- ============================== college ==============================

CREATE DOMAIN college.grade_100 AS SMALLINT
    CONSTRAINT chk_grade_100 CHECK (VALUE BETWEEN 0 AND 100);

CREATE TABLE college.departments (
    department_id INTEGER GENERATED ALWAYS AS IDENTITY,
    code VARCHAR(10) NOT NULL,
    name TEXT NOT NULL,
    CONSTRAINT pk_departments PRIMARY KEY (department_id),
    CONSTRAINT uq_departments_code UNIQUE (code)
);

CREATE TABLE college.students (
    student_id INTEGER GENERATED ALWAYS AS IDENTITY,
    last_name  VARCHAR(50)  NOT NULL,
    first_name VARCHAR(50)  NOT NULL,
    group_code VARCHAR(10)  NOT NULL,
    email      VARCHAR(254) NOT NULL,
    birth_date DATE,
    CONSTRAINT pk_students PRIMARY KEY (student_id),
    CONSTRAINT uq_students_email UNIQUE (email),
    CONSTRAINT chk_students_birth_date CHECK (birth_date > DATE '1900-01-01')
);

CREATE TABLE college.courses (
    course_id     INTEGER GENERATED ALWAYS AS IDENTITY,
    department_id INTEGER       NOT NULL,
    code          VARCHAR(10)   NOT NULL,
    title         TEXT          NOT NULL,
    credits       SMALLINT      NOT NULL,
    tuition_fee   NUMERIC(10,2) NOT NULL DEFAULT 0,
    CONSTRAINT pk_courses PRIMARY KEY (course_id),
    CONSTRAINT uq_courses_code UNIQUE (code),
    CONSTRAINT fk_courses_department FOREIGN KEY (department_id)
        REFERENCES college.departments (department_id) ON DELETE RESTRICT,
    CONSTRAINT chk_courses_credits CHECK (credits BETWEEN 1 AND 30),
    CONSTRAINT chk_courses_fee CHECK (tuition_fee >= 0)
);

CREATE TABLE college.enrollments (
    student_id  INTEGER NOT NULL,
    course_id   INTEGER NOT NULL,
    enrolled_on DATE    NOT NULL DEFAULT CURRENT_DATE,
    grade       college.grade_100,
    CONSTRAINT pk_enrollments PRIMARY KEY (student_id, course_id),
    CONSTRAINT fk_enrollments_student FOREIGN KEY (student_id)
        REFERENCES college.students (student_id) ON DELETE CASCADE,
    CONSTRAINT fk_enrollments_course FOREIGN KEY (course_id)
        REFERENCES college.courses (course_id) ON DELETE RESTRICT
);

COMMIT;
