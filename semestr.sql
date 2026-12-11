-- 1. Справочник филиалов сети фитнес-клубов
CREATE TABLE clubs (
    club_id INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    code VARCHAR(20) NOT NULL UNIQUE,
    name VARCHAR(120) NOT NULL,
    city VARCHAR(80) NOT NULL,
    address VARCHAR(255) NOT NULL,
    opened_at DATE NOT NULL,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT chk_clubs_opened_at CHECK (opened_at >= DATE '2000-01-01')
);

-- 2. Справочник видов абонементов (тарифы)
CREATE TABLE membership_types (
    membership_type_id INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    code VARCHAR(30) NOT NULL UNIQUE,
    title VARCHAR(100) NOT NULL,
    duration_days SMALLINT NOT NULL,
    base_price NUMERIC(10, 2) NOT NULL,
    max_visits_per_week SMALLINT NULL,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
    CONSTRAINT chk_membership_types_duration CHECK (duration_days > 0 AND duration_days <= 3650),
    CONSTRAINT chk_membership_types_price CHECK (base_price >= 0),
    CONSTRAINT chk_membership_types_weekly_limit CHECK (max_visits_per_week IS NULL OR max_visits_per_week > 0)
);

-- 3. Справочник типов тренажеров и инвентаря
CREATE TABLE equipment_types (
    equipment_type_id INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    code VARCHAR(30) NOT NULL UNIQUE,
    category_name VARCHAR(80) NOT NULL,
    maintenance_interval_days SMALLINT NOT NULL DEFAULT 90,
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
    CONSTRAINT chk_equipment_types_interval CHECK (maintenance_interval_days > 0)
);

-- 4. Справочник должностей персонала
CREATE TABLE positions (
    position_id INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    code VARCHAR(30) NOT NULL UNIQUE,
    title VARCHAR(100) NOT NULL,
    base_salary NUMERIC(10, 2) NOT NULL,
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
    CONSTRAINT chk_positions_salary CHECK (base_salary >= 0)
);

-- 5. Справочник залов и помещений внутри клубов
CREATE TABLE rooms (
    room_id INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    club_id INTEGER NOT NULL,
    code VARCHAR(30) NOT NULL,
    name VARCHAR(100) NOT NULL,
    capacity SMALLINT NOT NULL,
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
    CONSTRAINT uq_rooms_club_code UNIQUE (club_id, code),
    CONSTRAINT chk_rooms_capacity CHECK (capacity > 0),
    CONSTRAINT fk_rooms_club FOREIGN KEY (club_id)
        REFERENCES clubs (club_id) ON UPDATE CASCADE ON DELETE RESTRICT
);

-- 6. Клиенты фитнес-клуба
CREATE TABLE clients (
    client_id INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    card_number VARCHAR(32) NOT NULL UNIQUE,
    first_name VARCHAR(150) NOT NULL,
	last_name VARCHAR(150) NOT NULL,
    birth_date DATE NOT NULL,
    phone VARCHAR(25) NOT NULL UNIQUE,
    email VARCHAR(120) NULL,
    registered_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
    deleted_at TIMESTAMPTZ NULL,
    CONSTRAINT chk_clients_birth_date CHECK (birth_date >= DATE '1920-01-01' AND birth_date <= CURRENT_DATE),
    CONSTRAINT chk_clients_soft_delete CHECK (
        (is_deleted = FALSE AND deleted_at IS NULL) OR
        (is_deleted = TRUE AND deleted_at IS NOT NULL)
    )
);

-- 7. Сотрудники клубов (тренеры, администраторы, менеджеры)
CREATE TABLE employees (
    employee_id INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    employee_code VARCHAR(30) NOT NULL UNIQUE,
    club_id INTEGER NOT NULL,
    position_id INTEGER NOT NULL,
    first_name VARCHAR(150) NOT NULL,
	last_name VARCHAR(150) NOT NULL,
    hired_at DATE NOT NULL,
    fired_at DATE NULL,
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
    deleted_at TIMESTAMPTZ NULL,
    CONSTRAINT chk_employees_dates CHECK (fired_at IS NULL OR fired_at >= hired_at),
    CONSTRAINT chk_employees_soft_delete CHECK (
        (is_deleted = FALSE AND deleted_at IS NULL) OR
        (is_deleted = TRUE AND deleted_at IS NOT NULL)
    ),
    CONSTRAINT fk_employees_club FOREIGN KEY (club_id)
        REFERENCES clubs (club_id) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_employees_position FOREIGN KEY (position_id)
        REFERENCES positions (position_id) ON UPDATE CASCADE ON DELETE RESTRICT
);

-- 8. Единицы тренажеров и оборудования
CREATE TABLE equipment (
    equipment_id INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    inventory_number VARCHAR(40) NOT NULL UNIQUE,
    club_id INTEGER NOT NULL,
    room_id INTEGER NOT NULL,
    equipment_type_id INTEGER NOT NULL,
    brand_model VARCHAR(120) NOT NULL,
    purchased_at DATE NOT NULL,
    status VARCHAR(20) NOT NULL DEFAULT 'active',
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
    CONSTRAINT chk_equipment_status CHECK (status IN ('active', 'maintenance', 'written_off')),
    CONSTRAINT chk_equipment_purchase_date CHECK (purchased_at <= CURRENT_DATE),
    CONSTRAINT fk_equipment_club FOREIGN KEY (club_id)
        REFERENCES clubs (club_id) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_equipment_room FOREIGN KEY (room_id)
        REFERENCES rooms (room_id) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_equipment_type FOREIGN KEY (equipment_type_id)
        REFERENCES equipment_types (equipment_type_id) ON UPDATE CASCADE ON DELETE RESTRICT
);

-- 9. Оформленные абонементы клиентов (Snapshot Pattern: фиксация цены и срока на момент продажи)
CREATE TABLE client_memberships (
    membership_id INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    contract_number VARCHAR(40) NOT NULL UNIQUE,
    client_id INTEGER NOT NULL,
    club_id INTEGER NOT NULL,
    membership_type_id INTEGER NOT NULL,
    sold_by_employee_id INTEGER NULL,
    start_date DATE NOT NULL,
    end_date DATE NOT NULL,
    actual_price NUMERIC(10, 2) NOT NULL,
    discount_amount NUMERIC(10, 2) NOT NULL DEFAULT 0.00,
    status VARCHAR(20) NOT NULL DEFAULT 'active',
    purchased_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT chk_memberships_period CHECK (end_date >= start_date),
    CONSTRAINT chk_memberships_actual_price CHECK (actual_price >= 0),
    CONSTRAINT chk_memberships_discount CHECK (discount_amount >= 0 AND discount_amount <= actual_price),
    CONSTRAINT chk_memberships_status CHECK (status IN ('draft', 'active', 'frozen', 'expired', 'cancelled')),
    CONSTRAINT fk_memberships_client FOREIGN KEY (client_id)
        REFERENCES clients (client_id) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_memberships_club FOREIGN KEY (club_id)
        REFERENCES clubs (club_id) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_memberships_type FOREIGN KEY (membership_type_id)
        REFERENCES membership_types (membership_type_id) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_memberships_employee FOREIGN KEY (sold_by_employee_id)
        REFERENCES employees (employee_id) ON UPDATE CASCADE ON DELETE NO ACTION
);

-- 10. Финансовые платежи и транзакции
CREATE TABLE payments (
    payment_id INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    receipt_number VARCHAR(40) NOT NULL UNIQUE,
    client_id INTEGER NOT NULL,
    club_id INTEGER NOT NULL,
    membership_id INTEGER NULL,
    amount NUMERIC(10, 2) NOT NULL,
    payment_method VARCHAR(20) NOT NULL,
    status VARCHAR(20) NOT NULL DEFAULT 'completed',
    paid_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT chk_payments_amount CHECK (amount > 0),
    CONSTRAINT chk_payments_method CHECK (payment_method IN ('card', 'cash', 'sbp', 'transfer')),
    CONSTRAINT chk_payments_status CHECK (status IN ('pending', 'completed', 'refunded', 'failed')),
    CONSTRAINT fk_payments_client FOREIGN KEY (client_id)
        REFERENCES clients (client_id) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_payments_club FOREIGN KEY (club_id)
        REFERENCES clubs (club_id) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_payments_membership FOREIGN KEY (membership_id)
        REFERENCES client_memberships (membership_id) ON UPDATE CASCADE ON DELETE NO ACTION
);

-- 11. Факты проходов клиентов через турникеты (посещения)
CREATE TABLE visits (
    visit_id INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    client_id INTEGER NOT NULL,
    club_id INTEGER NOT NULL,
    membership_id INTEGER NULL,
    entry_time TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    exit_time TIMESTAMPTZ NULL,
    CONSTRAINT chk_visits_exit_after_entry CHECK (exit_time IS NULL OR exit_time >= entry_time),
    CONSTRAINT fk_visits_client FOREIGN KEY (client_id)
        REFERENCES clients (client_id) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_visits_club FOREIGN KEY (club_id)
        REFERENCES clubs (club_id) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_visits_membership FOREIGN KEY (membership_id)
        REFERENCES client_memberships (membership_id) ON UPDATE CASCADE ON DELETE NO ACTION
);

-- 12. Расписание групповых тренировок
CREATE TABLE group_schedules (
    schedule_id INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    club_id INTEGER NOT NULL,
    room_id INTEGER NOT NULL,
    trainer_id INTEGER NOT NULL,
    class_title VARCHAR(120) NOT NULL,
    starts_at TIMESTAMPTZ NOT NULL,
    ends_at TIMESTAMPTZ NOT NULL,
    max_participants SMALLINT NOT NULL,
    status VARCHAR(20) NOT NULL DEFAULT 'scheduled',
    CONSTRAINT chk_group_schedules_time CHECK (ends_at > starts_at),
    CONSTRAINT chk_group_schedules_participants CHECK (max_participants > 0),
    CONSTRAINT chk_group_schedules_status CHECK (status IN ('scheduled', 'completed', 'cancelled')),
    CONSTRAINT fk_group_schedules_club FOREIGN KEY (club_id)
        REFERENCES clubs (club_id) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_group_schedules_room FOREIGN KEY (room_id)
        REFERENCES rooms (room_id) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_group_schedules_trainer FOREIGN KEY (trainer_id)
        REFERENCES employees (employee_id) ON UPDATE CASCADE ON DELETE RESTRICT
);

-- 13. Связующая таблица M:M: запись клиентов на групповые занятия
CREATE TABLE group_bookings (
    schedule_id INTEGER NOT NULL,
    client_id INTEGER NOT NULL,
    booked_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    attendance_status VARCHAR(20) NOT NULL DEFAULT 'booked',
    CONSTRAINT pk_group_bookings PRIMARY KEY (schedule_id, client_id),
    CONSTRAINT chk_group_bookings_status CHECK (attendance_status IN ('booked', 'attended', 'missed', 'cancelled')),
    CONSTRAINT fk_group_bookings_schedule FOREIGN KEY (schedule_id)
        REFERENCES group_schedules (schedule_id) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_group_bookings_client FOREIGN KEY (client_id)
        REFERENCES clients (client_id) ON UPDATE CASCADE ON DELETE RESTRICT
);

-- 14. Персональные тренировки
CREATE TABLE personal_trainings (
    training_id INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    client_id INTEGER NOT NULL,
    trainer_id INTEGER NOT NULL,
    club_id INTEGER NOT NULL,
    scheduled_start TIMESTAMPTZ NOT NULL,
    scheduled_end TIMESTAMPTZ NOT NULL,
    session_price NUMERIC(10, 2) NOT NULL,
    status VARCHAR(20) NOT NULL DEFAULT 'planned',
    cancellation_reason VARCHAR(255) NULL,
    CONSTRAINT chk_personal_trainings_time CHECK (scheduled_end > scheduled_start),
    CONSTRAINT chk_personal_trainings_price CHECK (session_price >= 0),
    CONSTRAINT chk_personal_trainings_status CHECK (status IN ('planned', 'completed', 'cancelled', 'no_show')),
    CONSTRAINT fk_personal_trainings_client FOREIGN KEY (client_id)
        REFERENCES clients (client_id) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_personal_trainings_trainer FOREIGN KEY (trainer_id)
        REFERENCES employees (employee_id) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_personal_trainings_club FOREIGN KEY (club_id)
        REFERENCES clubs (club_id) ON UPDATE CASCADE ON DELETE RESTRICT
);

-- 15. Аренда шкафчиков в раздевалках
CREATE TABLE locker_rentals (
    rental_id INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    client_id INTEGER NOT NULL,
    club_id INTEGER NOT NULL,
    locker_number VARCHAR(20) NOT NULL,
    start_date DATE NOT NULL,
    end_date DATE NOT NULL,
    monthly_fee NUMERIC(10, 2) NOT NULL,
    status VARCHAR(20) NOT NULL DEFAULT 'active',
    CONSTRAINT chk_locker_rentals_period CHECK (end_date >= start_date),
    CONSTRAINT chk_locker_rentals_fee CHECK (monthly_fee >= 0),
    CONSTRAINT chk_locker_rentals_status CHECK (status IN ('active', 'completed', 'cancelled')),
    CONSTRAINT fk_locker_rentals_client FOREIGN KEY (client_id)
        REFERENCES clients (client_id) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT fk_locker_rentals_club FOREIGN KEY (club_id)
        REFERENCES clubs (club_id) ON UPDATE CASCADE ON DELETE RESTRICT
);

-- 16. Журнал аудита изменений бизнес-сущностей
CREATE TABLE audit_log (
    audit_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    table_name VARCHAR(64) NOT NULL,
    record_id VARCHAR(64) NOT NULL,
    action_type VARCHAR(20) NOT NULL,
    changed_by VARCHAR(100) NOT NULL DEFAULT CURRENT_USER,
    details VARCHAR(500) NULL,
    changed_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT chk_audit_log_action CHECK (action_type IN ('INSERT', 'UPDATE', 'DELETE', 'CANCEL'))
);

-- Индексы для внешних ключей и аналитических выборок
CREATE INDEX idx_rooms_club_id ON rooms (club_id);
CREATE INDEX idx_employees_club_id ON employees (club_id);
CREATE INDEX idx_employees_position_id ON employees (position_id);
CREATE INDEX idx_equipment_club_id ON equipment (club_id);
CREATE INDEX idx_equipment_type_id ON equipment (equipment_type_id);
CREATE INDEX idx_memberships_client_id ON client_memberships (client_id);
CREATE INDEX idx_memberships_club_dates ON client_memberships (club_id, start_date, end_date);
CREATE INDEX idx_payments_client_paid_at ON payments (client_id, paid_at);
CREATE INDEX idx_payments_club_paid_at ON payments (club_id, paid_at);
CREATE INDEX idx_visits_client_entry ON visits (client_id, entry_time);
CREATE INDEX idx_visits_club_entry ON visits (club_id, entry_time);
CREATE INDEX idx_group_schedules_club_start ON group_schedules (club_id, starts_at);
CREATE INDEX idx_personal_trainings_trainer_start ON personal_trainings (trainer_id, scheduled_start);
CREATE INDEX idx_locker_rentals_club_dates ON locker_rentals (club_id, start_date, end_date);
CREATE INDEX idx_audit_log_table_record ON audit_log (table_name, record_id);

INSERT INTO clubs (code, name, city, address, opened_at, is_active, is_deleted) VALUES
('KZN-01', 'DDX Fitness Арт-центр ', 'Казань', 'ул. Николая Ершова, д. 62', DATE '2019-03-15', TRUE, FALSE),
('KZN-02', 'DDX Fitness Золотое Яблоко', 'Казань', 'ул. Пушкина, д. 2', DATE '2021-09-01', TRUE, FALSE),
('KZN-03', 'DDX Fitness УНО', 'Казань', 'ул. Сибгата Хакима, д. 62', DATE '2023-05-10', TRUE, FALSE),
('KZN-04', 'DDX Fitness МЕГА', 'Казань', 'пр. Победы, д. 141', DATE '2017-02-01', FALSE, TRUE),
('KZN-05', 'DDX Fitness МОКИ', 'Казань', 'ул. Кулахметова, д. 28', DATE '2020-07-12', TRUE, FALSE),
('KZN-06', 'DDX Fitness Горки', 'Казань', 'ул. Родины, д. 66', DATE '2021-02-18', TRUE, FALSE),
('KZN-07', 'DDX Fitness КазанМолл', 'Казань', 'ул. Декабристов, д. 131', DATE '2022-04-05', TRUE, FALSE),
('KZN-08', 'DDX Fitness ГУМ', 'Казань', 'ул. Баумана, д. 51', DATE '2022-11-11', TRUE, FALSE),
('KZN-09', 'DDX Fitness Тандем', 'Казань', 'пр. Ибрагимова, д. 56', DATE '2023-01-20', TRUE, FALSE),
('KZN-10', 'DDX Fitness Кольцо', 'Казань', 'ул. Петербургская, д. 1', DATE '2023-08-14', TRUE, FALSE),
('KZN-11', 'DDX Fitness Парк Хаус', 'Казань', 'пр.Ямашева, д. 46', DATE '2024-01-15', TRUE, FALSE),
('KZN-12', 'DDX Fitness XL', 'Казань', 'пр. Ямашева, д. 97', DATE '2024-06-01', TRUE, FALSE),
('KZN-13', 'DDX Fitness Южный', 'Казань', 'пр. Победы, д. 91', DATE '2024-09-10', TRUE, FALSE),
('KZN-14', 'DDX Fitness Республика', 'Казань', 'ул. Петербургская, д. 9', DATE '2025-02-01', TRUE, FALSE),
('KZN-15', 'DDX Fitness Олимп', 'Казань', 'ул. Зорге, д. 66', DATE '2025-09-01', TRUE, FALSE);

-- 2. Справочник видов абонементов (15 записей)
INSERT INTO membership_types (code, title, duration_days, base_price, max_visits_per_week, is_active, is_deleted) VALUES
('START-30', 'Старт 30 дней', 30, 3200.00, 3, TRUE, FALSE),
('UNLIM-30', 'Безлимит Месяц', 30, 4900.00, NULL, TRUE, FALSE),
('UNLIM-90', 'Безлимит Квартал', 90, 12600.00, NULL, TRUE, FALSE),
('UNLIM-365', 'Безлимит Год', 365, 38900.00, NULL, TRUE, FALSE),
('MORNING-180', 'Утренний 6 месяцев', 180, 14500.00, 5, TRUE, FALSE),
('OLD-PROMO', 'Промо-тариф (архив)', 30, 1990.00, 2, FALSE, TRUE),
('DAY-30', 'Дневной Месяц', 30, 3600.00, 5, TRUE, FALSE),
('DAY-90', 'Дневной Квартал', 90, 9500.00, 5, TRUE, FALSE),
('STUDENT-30', 'Студенческий Месяц', 30, 2900.00, 4, TRUE, FALSE),
('STUDENT-180', 'Студенческий Семестр', 180, 13900.00, 4, TRUE, FALSE),
('WEEKEND-90', 'Выходного дня Квартал', 90, 6900.00, 2, TRUE, FALSE),
('UNLIM-180', 'Безлимит Полгода', 180, 21900.00, NULL, TRUE, FALSE),
('VIP-365', 'VIP Годовой + Шкафчик', 365, 52000.00, NULL, TRUE, FALSE),
('TRIAL-7', 'Тест-драйв 7 дней', 7, 1200.00, 3, TRUE, FALSE),
('CORP-365', 'Корпоративный Год', 365, 33500.00, NULL, TRUE, FALSE);

-- 3. Справочник типов тренажеров и инвентаря (15 записей)
INSERT INTO equipment_types (code, category_name, maintenance_interval_days, is_deleted) VALUES
('CARDIO', 'Кардиооборудование', 6, FALSE),
('FREE_WEIGHT', 'Свободные веса', 12, FALSE),
('BLOCK_GYM', 'Блочные тренажеры', 9, FALSE),
('CROSSF_ZONE', 'Зона кроссфита', 9, FALSE),
('RECOVERY', 'Зона растяжки и восстановления', 7, FALSE),
('ROWING', 'Гребные тренажеры', 6, FALSE),
('CYCLING', 'Сайкл-тренажеры и спин-байки', 10, FALSE),
('PLATE_LOADED', 'Тренажеры на свободных весах ', 12, FALSE),
('CABLE_CROSS', 'Кроссоверы и многофункциональные станции', 9, FALSE),
('DUMBBELLS', 'Гантельные ряды и стойки', 5, FALSE),
('BARBELLS', 'Олимпийские грифы и диски', 5, FALSE),
('BOXING', 'Боксерские мешки и груши', 3, FALSE),
('YOGA_PROPS', 'Инвентарь для йоги и пилатеса', 4, FALSE),
('MOBILITY', 'Массажные роллы и перкуссионные зоны', 7, FALSE),
('OLD_GEAR', 'Устаревшее оборудование (архив)', 365, TRUE);

-- 4. Справочник должностей персонала (15 записей)
INSERT INTO positions (code, title, base_salary, is_deleted) VALUES
('TRAINER_G', 'Тренер групповых программ', 55000.00, FALSE),
('TRAINER_P', 'Персональный тренер', 60000.00, FALSE),
('ADMIN', 'Администратор', 42000.00, FALSE),
('MANAGER', 'Управляющий филиалом', 85000.00, FALSE),
('TECH_SPEC', 'Сервисный специалист по оборудованию', 48000.00, FALSE),
('SENIOR_TRN', 'Старший тренер тренажерного зала', 72000.00, FALSE),
('YOGA_INST', 'Инструктор йоги и пилатеса', 54000.00, FALSE),
('BOX_COACH', 'Тренер по единоборствам', 58000.00, FALSE),
('SALES_MGR', 'Менеджер отдела продаж абонементов', 50000.00, FALSE),
('SENIOR_ADM', 'Старший администратор смены', 47000.00, FALSE),
('NUTRITION', 'Спортивный нутрициолог', 56000.00, FALSE),
('REHAB_SPEC', 'Специалист по ЛФК и реабилитации', 64000.00, FALSE),
('CLEAN_SUP', 'Супервайзер клининговой службы', 38000.00, FALSE),
('METHODIST', 'Методист фитнес-программ', 68000.00, FALSE),
('OLD_POS', 'Стажер-консультант (архив)', 25000.00, TRUE);

-- 5. Справочник залов и помещений внутри клубов (15 записей)
INSERT INTO rooms (club_id, code, name, capacity, is_deleted) VALUES
(1, 'GYM-MAIN', 'Главный тренажерный зал', 60, FALSE),
(1, 'GRP-1', 'Зал групповых программ №1', 25, FALSE),
(1, 'CARDIO-1', 'Кардиозона', 20, FALSE),
(2, 'GYM-MAIN', 'Основной зал', 55, FALSE),
(2, 'GRP-1', 'Студия йоги и пилатеса', 18, FALSE),
(2, 'CROSSF-1', 'Зона кроссфита ', 24, FALSE),
(3, 'GYM-MAIN', 'Тренажерный зал', 50, FALSE),
(3, 'GRP-1', 'Зал для единоборств ', 22, FALSE),
(4, 'GYM-MAIN', 'Архивный зал МЕГА', 30, TRUE),
(5, 'GYM-MAIN', 'Тренажерный зал МОККИ', 48, FALSE),
(5, 'CYCLE-1', 'Сайкл-студия', 16, FALSE),
(6, 'GYM-MAIN', 'Силовой зал Горки', 52, FALSE),
(7, 'GYM-MAIN', 'Тренажерный зал Казанмолл', 45, FALSE),
(8, 'GRP-1', 'Панорамная студия растяжки', 20, FALSE),
(9, 'GYM-MAIN', 'Тренажерный зал Тандем', 58, FALSE);

-- 6. Клиенты фитнес-клуба (15 записей)
INSERT INTO clients (card_number, first_name, last_name, birth_date, phone, email, is_deleted, deleted_at) VALUES
('FC-100001', 'Алексей', 'Соколов', DATE '2001-04-12', '+79053110001', 'a.sokolov@example.com', FALSE, NULL),
('FC-100002', 'Мария', 'Волкова', DATE '1998-11-23', '+79053110002', 'm.volkova@example.com', FALSE, NULL),
('FC-100003', 'Дмитрий', 'Морозов', DATE '1995-07-08', '+79053110003', 'd.morozov@example.com', FALSE, NULL),
('FC-100004', 'Екатерина', 'Новикова', DATE '2003-01-19', '+79053110004', 'e.novikova@example.com', FALSE, NULL),
('FC-100005', 'Илья', 'Лебедев', DATE '1992-09-30', '+79053110005', 'i.lebedev@example.com', FALSE, NULL),
('FC-100006', 'Анна', 'Козлова', DATE '1999-06-14', '+79053110006', 'a.kozlova@example.com', FALSE, NULL),
('FC-100007', 'Максим', 'Попов', DATE '1996-12-05', '+79053110007', NULL, FALSE, NULL),
('FC-100008', 'Дарья', 'Зайцева', DATE '2000-03-27', '+79053110008', 'd.zaitseva@example.com', FALSE, NULL),
('FC-100009', 'Никита', 'Павлов', DATE '1994-08-17', '+79053110009', 'n.pavlov@example.com', FALSE, NULL),
('FC-100010', 'Ольга', 'Семенова', DATE '2002-05-02', '+79053110010', 'o.semenova@example.com', FALSE, NULL),
('FC-100011', 'Артем', 'Голубев', DATE '1997-10-11', '+79053110011', 'a.golubev@example.com', FALSE, NULL),
('FC-100012', 'Виктория', 'Орлова', DATE '1993-02-28', '+79053110012', NULL, TRUE, TIMESTAMPTZ '2026-10-15 14:20:00+03'),
('FC-100013', 'Тимур', 'Хакимов', DATE '2001-09-09', '+79053110013', 't.khakimov@example.com', FALSE, NULL),
('FC-100014', 'Алина', 'Сафина', DATE '1999-12-18', '+79053110014', 'a.safina@example.com', FALSE, NULL),
('FC-100015', 'Руслан', 'Галимов', DATE '1995-03-04', '+79053110015', 'r.galimov@example.com', FALSE, NULL);

-- 7. Сотрудники клубов (15 записей)
INSERT INTO employees (employee_code, club_id, position_id, first_name, last_name, hired_at, fired_at, is_deleted, deleted_at) VALUES
('EMP-001', 1, 2, 'Сергей', 'Белов', DATE '2021-04-01', NULL, FALSE, NULL),
('EMP-002', 1, 1, 'Алина', 'Громова', DATE '2022-02-15', NULL, FALSE, NULL),
('EMP-003', 1, 3, 'Ксения', 'Тарасова', DATE '2023-01-10', NULL, FALSE, NULL),
('EMP-004', 1, 4, 'Павел', 'Кузнецов', DATE '2020-06-01', NULL, FALSE, NULL),
('EMP-005', 2, 2, 'Роман', 'Власов', DATE '2022-05-20', NULL, FALSE, NULL),
('EMP-006', 2, 1, 'Юлия', 'Медведева', DATE '2023-03-01', NULL, FALSE, NULL),
('EMP-007', 2, 3, 'Елена', 'Степанова', DATE '2023-08-14', NULL, FALSE, NULL),
('EMP-008', 3, 2, 'Кирилл', 'Макаров', DATE '2023-06-01', NULL, FALSE, NULL),
('EMP-009', 3, 1, 'София', 'Андреева', DATE '2024-01-15', NULL, FALSE, NULL),
('EMP-010', 2, 5, 'Олег', 'Федоров', DATE '2022-11-01', DATE '2026-08-31', TRUE, TIMESTAMPTZ '2026-09-01 10:00:00+03'),
('EMP-011', 3, 3, 'Диана', 'Зарипова', DATE '2024-02-10', NULL, FALSE, NULL),
('EMP-012', 5, 2, 'Марат', 'Гилязов', DATE '2021-09-12', NULL, FALSE, NULL),
('EMP-013', 6, 6, 'Денис', 'Крылов', DATE '2022-07-04', NULL, FALSE, NULL),
('EMP-014', 7, 7, 'Камилла', 'Нуриева', DATE '2023-10-01', NULL, FALSE, NULL),
('EMP-015', 8, 8, 'Артур', 'Валиуллин', DATE '2024-04-15', NULL, FALSE, NULL);

-- 8. Единицы тренажеров и оборудования (15 записей)
INSERT INTO equipment (inventory_number, club_id, room_id, equipment_type_id, brand_model, purchased_at, status, is_deleted) VALUES
('INV-1001', 1, 3, 1, 'Life Fitness Integrity Treadmill', DATE '2022-01-15', 'active', FALSE),
('INV-1002', 1, 3, 6, 'Concept2 RowErg Model D', DATE '2022-03-10', 'active', FALSE),
('INV-1003', 1, 1, 2, 'Eleiko Competition Power Rack', DATE '2021-08-20', 'active', FALSE),
('INV-1004', 1, 1, 3, 'Hammer Strength Lat Pulldown', DATE '2022-05-05', 'maintenance', FALSE),
('INV-1005', 2, 4, 11, 'Rogue Olympic Barbell Set 20kg', DATE '2022-10-12', 'active', FALSE),
('INV-1006', 2, 4, 8, 'Technogym Selection Chest Press', DATE '2023-01-25', 'active', FALSE),
('INV-1007', 2, 6, 4, 'Assault AirBike Pro', DATE '2023-04-18', 'active', FALSE),
('INV-1008', 2, 4, 1, 'Precor EFX 835 Elliptical', DATE '2021-11-30', 'written_off', FALSE),
('INV-1009', 3, 7, 1, 'Matrix T7xi Treadmill', DATE '2023-06-01', 'active', FALSE),
('INV-1010', 3, 7, 2, 'Gym80 Pure Kraft Squat Rack', DATE '2023-07-14', 'active', FALSE),
('INV-1011', 3, 7, 3, 'Life Fitness Seated Leg Curl', DATE '2023-09-22', 'active', FALSE),
('INV-1012', 1, 2, 5, 'Airex Balance & Mat Set', DATE '2023-02-11', 'active', FALSE),
('INV-1013', 5, 11, 7, 'Stages SC3 Indoor Cycle Bike', DATE '2023-05-19', 'active', FALSE),
('INV-1014', 6, 12, 9, 'Life Fitness Dual Adjustable Pulley', DATE '2023-11-08', 'active', FALSE),
('INV-1015', 7, 13, 10, 'Eleiko Vulcano Dumbbell Set 2-40kg', DATE '2024-03-14', 'active', FALSE);

-- 9. Оформленные абонементы клиентов (Snapshot Pattern, 15 записей)
INSERT INTO client_memberships (
    contract_number, client_id, club_id, membership_type_id, sold_by_employee_id,
    start_date, end_date, actual_price, discount_amount, status, purchased_at
) VALUES
('CNT-2026-001', 1, 1, 2, 3, DATE '2026-11-15', DATE '2026-12-15', 4900.00, 0.00, 'active', TIMESTAMPTZ '2026-11-15 11:20:00+03'),
('CNT-2026-002', 2, 1, 3, 3, DATE '2026-10-01', DATE '2026-12-30', 12600.00, 600.00, 'active', TIMESTAMPTZ '2026-10-01 16:40:00+03'),
('CNT-2026-003', 3, 2, 4, 7, DATE '2026-05-01', DATE '2027-05-01', 38900.00, 2900.00, 'active', TIMESTAMPTZ '2026-05-01 12:05:00+03'),
('CNT-2026-004', 4, 2, 1, 7, DATE '2026-11-20', DATE '2026-12-20', 3200.00, 0.00, 'active', TIMESTAMPTZ '2026-11-20 18:10:00+03'),
('CNT-2026-005', 5, 3, 2, 11, DATE '2026-09-01', DATE '2026-10-01', 4900.00, 0.00, 'expired', TIMESTAMPTZ '2026-09-01 09:50:00+03'),
('CNT-2026-006', 6, 1, 5, 3, DATE '2026-08-01', DATE '2027-01-28', 14500.00, 500.00, 'active', TIMESTAMPTZ '2026-08-01 08:30:00+03'),
('CNT-2026-007', 7, 2, 2, 7, DATE '2026-11-01', DATE '2026-12-01', 4900.00, 0.00, 'expired', TIMESTAMPTZ '2026-11-01 19:15:00+03'),
('CNT-2026-008', 8, 3, 3, 11, DATE '2026-10-15', DATE '2027-01-13', 12600.00, 0.00, 'active', TIMESTAMPTZ '2026-10-15 15:00:00+03'),
('CNT-2026-009', 9, 1, 2, 3, DATE '2026-07-10', DATE '2026-08-09', 4500.00, 0.00, 'expired', TIMESTAMPTZ '2026-07-10 17:45:00+03'),
('CNT-2026-010', 10, 2, 1, 7, DATE '2026-11-25', DATE '2026-12-25', 3200.00, 200.00, 'active', TIMESTAMPTZ '2026-11-25 13:12:00+03'),
('CNT-2026-011', 11, 3, 2, 11, DATE '2026-11-10', DATE '2026-12-10', 4900.00, 0.00, 'frozen', TIMESTAMPTZ '2026-11-10 20:05:00+03'),
('CNT-2026-012', 2, 1, 2, 3, DATE '2026-09-01', DATE '2026-10-01', 4900.00, 0.00, 'cancelled', TIMESTAMPTZ '2026-09-01 11:00:00+03'),
('CNT-2026-013', 13, 1, 9, 3, DATE '2026-11-18', DATE '2026-12-18', 2900.00, 0.00, 'active', TIMESTAMPTZ '2026-11-18 14:15:00+03'),
('CNT-2026-014', 14, 2, 12, 7, DATE '2026-10-10', DATE '2027-04-08', 21900.00, 1900.00, 'active', TIMESTAMPTZ '2026-10-10 17:30:00+03'),
('CNT-2026-015', 15, 3, 2, 11, DATE '2026-11-28', DATE '2026-12-28', 4900.00, 0.00, 'active', TIMESTAMPTZ '2026-11-28 19:40:00+03');

-- 10. Финансовые платежи и транзакции (15 записей)
INSERT INTO payments (receipt_number, client_id, club_id, membership_id, amount, payment_method, status, paid_at) VALUES
('RCP-2026-1001', 1, 1, 1, 4900.00, 'sbp', 'completed', TIMESTAMPTZ '2026-11-15 11:21:00+03'),
('RCP-2026-1002', 2, 1, 2, 12000.00, 'card', 'completed', TIMESTAMPTZ '2026-10-01 16:41:00+03'),
('RCP-2026-1003', 3, 2, 3, 36000.00, 'transfer', 'completed', TIMESTAMPTZ '2026-05-01 12:07:00+03'),
('RCP-2026-1004', 4, 2, 4, 3200.00, 'sbp', 'completed', TIMESTAMPTZ '2026-11-20 18:11:00+03'),
('RCP-2026-1005', 5, 3, 5, 4900.00, 'cash', 'completed', TIMESTAMPTZ '2026-09-01 09:52:00+03'),
('RCP-2026-1006', 6, 1, 6, 14000.00, 'card', 'completed', TIMESTAMPTZ '2026-08-01 08:32:00+03'),
('RCP-2026-1007', 7, 2, 7, 4900.00, 'sbp', 'completed', TIMESTAMPTZ '2026-11-01 19:16:00+03'),
('RCP-2026-1008', 8, 3, 8, 12600.00, 'card', 'completed', TIMESTAMPTZ '2026-10-15 15:02:00+03'),
('RCP-2026-1009', 9, 1, 9, 4500.00, 'cash', 'completed', TIMESTAMPTZ '2026-07-10 17:46:00+03'),
('RCP-2026-1010', 10, 2, 10, 3000.00, 'sbp', 'completed', TIMESTAMPTZ '2026-11-25 13:13:00+03'),
('RCP-2026-1011', 11, 3, 11, 4900.00, 'card', 'completed', TIMESTAMPTZ '2026-11-10 20:06:00+03'),
('RCP-2026-1012', 1, 1, 1, 1800.00, 'sbp', 'completed', TIMESTAMPTZ '2026-11-28 18:00:00+03'),
('RCP-2026-1013', 13, 1, 13, 2900.00, 'sbp', 'completed', TIMESTAMPTZ '2026-11-18 14:16:00+03'),
('RCP-2026-1014', 14, 2, 14, 20000.00, 'card', 'completed', TIMESTAMPTZ '2026-10-10 17:31:00+03'),
('RCP-2026-1015', 15, 3, 15, 4900.00, 'card', 'completed', TIMESTAMPTZ '2026-11-28 19:41:00+03');

-- 11. Факты проходов клиентов через турникеты (15 записей)
INSERT INTO visits (client_id, club_id, membership_id, entry_time, exit_time) VALUES
(1, 1, 1, TIMESTAMPTZ '2026-11-16 18:10:00+03', TIMESTAMPTZ '2026-11-16 19:55:00+03'),
(1, 1, 1, TIMESTAMPTZ '2026-11-18 18:20:00+03', TIMESTAMPTZ '2026-11-18 20:05:00+03'),
(1, 1, 1, TIMESTAMPTZ '2026-12-01 17:45:00+03', TIMESTAMPTZ '2026-12-01 19:30:00+03'),
(2, 1, 2, TIMESTAMPTZ '2026-11-25 10:00:00+03', TIMESTAMPTZ '2026-11-25 11:20:00+03'),
(2, 1, 2, TIMESTAMPTZ '2026-12-02 11:15:00+03', TIMESTAMPTZ '2026-12-02 12:40:00+03'),
(3, 2, 3, TIMESTAMPTZ '2026-11-29 08:30:00+03', TIMESTAMPTZ '2026-11-29 10:15:00+03'),
(4, 2, 4, TIMESTAMPTZ '2026-11-22 17:00:00+03', TIMESTAMPTZ '2026-11-22 18:35:00+03'),
(4, 2, 4, TIMESTAMPTZ '2026-12-03 16:30:00+03', NULL),
(5, 3, 5, TIMESTAMPTZ '2026-09-10 19:00:00+03', TIMESTAMPTZ '2026-09-10 20:40:00+03'),
(6, 1, 6, TIMESTAMPTZ '2026-11-27 07:45:00+03', TIMESTAMPTZ '2026-11-27 09:00:00+03'),
(7, 2, 7, TIMESTAMPTZ '2026-11-12 20:00:00+03', TIMESTAMPTZ '2026-11-12 21:25:00+03'),
(8, 3, 8, TIMESTAMPTZ '2026-11-30 14:10:00+03', TIMESTAMPTZ '2026-11-30 15:50:00+03'),
(13, 1, 13, TIMESTAMPTZ '2026-11-24 19:00:00+03', TIMESTAMPTZ '2026-11-24 20:30:00+03'),
(14, 2, 14, TIMESTAMPTZ '2026-11-28 12:10:00+03', TIMESTAMPTZ '2026-11-28 13:45:00+03'),
(15, 3, 15, TIMESTAMPTZ '2026-12-02 18:30:00+03', TIMESTAMPTZ '2026-12-02 20:10:00+03');

-- 12. Расписание групповых тренировок (15 записей)
INSERT INTO group_schedules (club_id, room_id, trainer_id, class_title, starts_at, ends_at, max_participants, status) VALUES
(1, 2, 2, 'Functional Strength', TIMESTAMPTZ '2026-12-04 18:30:00+03', TIMESTAMPTZ '2026-12-04 19:30:00+03', 20, 'scheduled'),
(1, 2, 2, 'Core & Mobility', TIMESTAMPTZ '2026-12-06 11:00:00+03', TIMESTAMPTZ '2026-12-06 12:00:00+03', 20, 'scheduled'),
(1, 2, 2, 'Total Body', TIMESTAMPTZ '2026-11-28 18:30:00+03', TIMESTAMPTZ '2026-11-28 19:30:00+03', 20, 'completed'),
(2, 5, 6, 'Hatha Yoga', TIMESTAMPTZ '2026-12-04 09:00:00+03', TIMESTAMPTZ '2026-12-04 10:15:00+03', 16, 'scheduled'),
(2, 6, 6, 'Cross Conditioning', TIMESTAMPTZ '2026-12-05 12:00:00+03', TIMESTAMPTZ '2026-12-05 13:00:00+03', 18, 'scheduled'),
(2, 5, 6, 'Pilates Mat', TIMESTAMPTZ '2026-11-26 19:00:00+03', TIMESTAMPTZ '2026-11-26 20:00:00+03', 16, 'completed'),
(3, 8, 9, 'Boxing Conditioning', TIMESTAMPTZ '2026-12-04 19:00:00+03', TIMESTAMPTZ '2026-12-04 20:00:00+03', 15, 'scheduled'),
(3, 8, 9, 'Stretching', TIMESTAMPTZ '2026-12-07 10:00:00+03', TIMESTAMPTZ '2026-12-07 11:00:00+03', 18, 'scheduled'),
(1, 2, 2, 'Evening HIIT', TIMESTAMPTZ '2026-11-20 20:00:00+03', TIMESTAMPTZ '2026-11-20 20:50:00+03', 20, 'cancelled'),
(2, 6, 6, 'Tabata Express', TIMESTAMPTZ '2026-12-08 17:30:00+03', TIMESTAMPTZ '2026-12-08 18:15:00+03', 20, 'scheduled'),
(5, 11, 2, 'Indoor Cycling Pro', TIMESTAMPTZ '2026-12-05 18:00:00+03', TIMESTAMPTZ '2026-12-05 18:50:00+03', 16, 'scheduled'),
(7, 13, 14, 'Vinyasa Flow Yoga', TIMESTAMPTZ '2026-12-06 10:00:00+03', TIMESTAMPTZ '2026-12-06 11:15:00+03', 15, 'scheduled'),
(8, 14, 15, 'Kickboxing Cardio', TIMESTAMPTZ '2026-12-07 19:00:00+03', TIMESTAMPTZ '2026-12-07 20:00:00+03', 18, 'scheduled'),
(1, 2, 2, 'Upper Body Pump', TIMESTAMPTZ '2026-12-09 19:00:00+03', TIMESTAMPTZ '2026-12-09 20:00:00+03', 22, 'scheduled'),
(3, 8, 9, 'Healthy Back', TIMESTAMPTZ '2026-12-10 18:00:00+03', TIMESTAMPTZ '2026-12-10 19:00:00+03', 18, 'scheduled');

-- 13. Связующая таблица M:M: запись клиентов на групповые занятия (15 записей)
INSERT INTO group_bookings (schedule_id, client_id, booked_at, attendance_status) VALUES
(1, 1, TIMESTAMPTZ '2026-12-02 14:00:00+03', 'booked'),
(1, 2, TIMESTAMPTZ '2026-12-02 15:10:00+03', 'booked'),
(1, 6, TIMESTAMPTZ '2026-12-03 09:20:00+03', 'booked'),
(3, 1, TIMESTAMPTZ '2026-11-27 12:00:00+03', 'attended'),
(3, 2, TIMESTAMPTZ '2026-11-27 13:30:00+03', 'attended'),
(3, 9, TIMESTAMPTZ '2026-11-27 16:40:00+03', 'missed'),
(4, 3, TIMESTAMPTZ '2026-12-02 11:05:00+03', 'booked'),
(4, 4, TIMESTAMPTZ '2026-12-02 12:15:00+03', 'booked'),
(6, 4, TIMESTAMPTZ '2026-11-25 17:00:00+03', 'attended'),
(6, 10, TIMESTAMPTZ '2026-11-25 18:20:00+03', 'attended'),
(7, 8, TIMESTAMPTZ '2026-12-02 19:00:00+03', 'booked'),
(9, 1, TIMESTAMPTZ '2026-11-19 10:00:00+03', 'cancelled'),
(1, 13, TIMESTAMPTZ '2026-12-03 10:30:00+03', 'booked'),
(4, 14, TIMESTAMPTZ '2026-12-03 11:45:00+03', 'booked'),
(7, 15, TIMESTAMPTZ '2026-12-03 12:15:00+03', 'booked');

-- 14. Персональные тренировки (15 записей)
INSERT INTO personal_trainings (
    client_id, trainer_id, club_id, scheduled_start, scheduled_end,
    session_price, status, cancellation_reason
) VALUES
(1, 1, 1, TIMESTAMPTZ '2026-12-05 11:00:00+03', TIMESTAMPTZ '2026-12-05 12:00:00+03', 1800.00, 'planned', NULL),
(1, 1, 1, TIMESTAMPTZ '2026-11-28 11:00:00+03', TIMESTAMPTZ '2026-11-28 12:00:00+03', 1800.00, 'completed', NULL),
(2, 1, 1, TIMESTAMPTZ '2026-12-06 14:00:00+03', TIMESTAMPTZ '2026-12-06 15:00:00+03', 1800.00, 'planned', NULL),
(3, 5, 2, TIMESTAMPTZ '2026-12-05 10:00:00+03', TIMESTAMPTZ '2026-12-05 11:00:00+03', 2000.00, 'planned', NULL),
(3, 5, 2, TIMESTAMPTZ '2026-11-29 10:00:00+03', TIMESTAMPTZ '2026-11-29 11:00:00+03', 2000.00, 'completed', NULL),
(4, 5, 2, TIMESTAMPTZ '2026-12-04 17:00:00+03', TIMESTAMPTZ '2026-12-04 18:00:00+03', 2000.00, 'planned', NULL),
(6, 1, 1, TIMESTAMPTZ '2026-11-24 08:30:00+03', TIMESTAMPTZ '2026-11-24 09:30:00+03', 1800.00, 'completed', NULL),
(7, 5, 2, TIMESTAMPTZ '2026-11-18 19:00:00+03', TIMESTAMPTZ '2026-11-18 20:00:00+03', 2000.00, 'cancelled', 'Перенос по просьбе клиента'),
(8, 8, 3, TIMESTAMPTZ '2026-12-06 15:30:00+03', TIMESTAMPTZ '2026-12-06 16:30:00+03', 1700.00, 'planned', NULL),
(10, 5, 2, TIMESTAMPTZ '2026-11-30 18:00:00+03', TIMESTAMPTZ '2026-11-30 19:00:00+03', 2000.00, 'no_show', NULL),
(13, 1, 1, TIMESTAMPTZ '2026-12-07 16:00:00+03', TIMESTAMPTZ '2026-12-07 17:00:00+03', 1800.00, 'planned', NULL),
(14, 5, 2, TIMESTAMPTZ '2026-12-08 12:00:00+03', TIMESTAMPTZ '2026-12-08 13:00:00+03', 2000.00, 'planned', NULL),
(15, 8, 3, TIMESTAMPTZ '2026-12-09 19:30:00+03', TIMESTAMPTZ '2026-12-09 20:30:00+03', 1700.00, 'planned', NULL),
(2, 1, 1, TIMESTAMPTZ '2026-11-21 14:00:00+03', TIMESTAMPTZ '2026-11-21 15:00:00+03', 1800.00, 'completed', NULL),
(8, 8, 3, TIMESTAMPTZ '2026-11-25 15:30:00+03', TIMESTAMPTZ '2026-11-25 16:30:00+03', 1700.00, 'completed', NULL);

-- 15. Аренда шкафчиков в раздевалках (15 записей)
INSERT INTO locker_rentals (client_id, club_id, locker_number, start_date, end_date, monthly_fee, status) VALUES
(1, 1, 'L-104', DATE '2026-11-15', DATE '2026-12-15', 700.00, 'active'),
(2, 1, 'L-118', DATE '2026-10-01', DATE '2026-12-30', 700.00, 'active'),
(3, 2, 'L-205', DATE '2026-11-01', DATE '2027-01-31', 750.00, 'active'),
(4, 2, 'L-212', DATE '2026-11-20', DATE '2026-12-20', 750.00, 'active'),
(5, 3, 'L-302', DATE '2026-09-01', DATE '2026-10-01', 650.00, 'completed'),
(6, 1, 'L-129', DATE '2026-08-01', DATE '2027-01-28', 700.00, 'active'),
(7, 2, 'L-240', DATE '2026-11-01', DATE '2026-12-01', 750.00, 'completed'),
(8, 3, 'L-315', DATE '2026-10-15', DATE '2027-01-13', 650.00, 'active'),
(9, 1, 'L-109', DATE '2026-07-10', DATE '2026-08-09', 700.00, 'cancelled'),
(10, 2, 'L-219', DATE '2026-11-25', DATE '2026-12-25', 750.00, 'active'),
(11, 3, 'L-308', DATE '2026-11-10', DATE '2026-12-10', 650.00, 'active'),
(13, 1, 'L-135', DATE '2026-11-18', DATE '2026-12-18', 700.00, 'active'),
(14, 2, 'L-228', DATE '2026-10-10', DATE '2027-04-08', 750.00, 'active'),
(15, 3, 'L-321', DATE '2026-11-28', DATE '2026-12-28', 650.00, 'active'),
(3, 2, 'L-201', DATE '2026-05-01', DATE '2026-10-31', 700.00, 'completed');

-- 16. Журнал аудита изменений бизнес-сущностей (15 записей)
INSERT INTO audit_log (table_name, record_id, action_type, changed_by, details, changed_at) VALUES
('client_memberships', '1', 'INSERT', 'postgres', 'Оформлен абонемент CNT-2026-001 для клиента #1 на 30 дней', TIMESTAMPTZ '2026-11-15 11:20:00+03'),
('client_memberships', '2', 'INSERT', 'postgres', 'Оформлен абонемент CNT-2026-002 со скидкой 600.00', TIMESTAMPTZ '2026-10-01 16:40:00+03'),
('client_memberships', '12', 'UPDATE', 'postgres', 'Абонемент CNT-2026-012 переведен в статус cancelled', TIMESTAMPTZ '2026-09-05 12:15:00+03'),
('personal_trainings', '8', 'CANCEL', 'postgres', 'Отменена персональная тренировка #8: Перенос по просьбе клиента', TIMESTAMPTZ '2026-11-18 14:10:00+03'),
('equipment', '4', 'UPDATE', 'postgres', 'Тренажер INV-1004 переведен в статус maintenance', TIMESTAMPTZ '2026-11-21 09:30:00+03'),
('equipment', '8', 'UPDATE', 'postgres', 'Тренажер INV-1008 списан (written_off)', TIMESTAMPTZ '2026-06-10 15:45:00+03'),
('clients', '12', 'DELETE', 'postgres', 'Выполнено мягкое удаление клиента #12 (is_deleted = TRUE)', TIMESTAMPTZ '2026-10-15 14:20:00+03'),
('employees', '10', 'DELETE', 'postgres', 'Выполнено мягкое удаление сотрудника #10 (уволен 2026-08-31)', TIMESTAMPTZ '2026-09-01 10:00:00+03'),
('group_schedules', '9', 'UPDATE', 'postgres', 'Групповое занятие #9 отменено', TIMESTAMPTZ '2026-11-20 15:00:00+03'),
('locker_rentals', '9', 'UPDATE', 'postgres', 'Аренда шкафчика #9 досрочно отменена', TIMESTAMPTZ '2026-07-25 11:05:00+03'),
('client_memberships', '13', 'INSERT', 'postgres', 'Оформлен студенческий абонемент CNT-2026-013 для клиента #13', TIMESTAMPTZ '2026-11-18 14:15:00+03'),
('client_memberships', '14', 'INSERT', 'postgres', 'Оформлен полугодовой абонемент CNT-2026-014 со скидкой 1900.00', TIMESTAMPTZ '2026-10-10 17:30:00+03'),
('client_memberships', '15', 'INSERT', 'postgres', 'Оформлен абонемент CNT-2026-015 для клиента #15', TIMESTAMPTZ '2026-11-28 19:40:00+03'),
('locker_rentals', '13', 'INSERT', 'postgres', 'Выдан шкафчик L-228 в филиале KZN-02 клиенту #14', TIMESTAMPTZ '2026-10-10 17:35:00+03'),
('personal_trainings', '11', 'INSERT', 'postgres', 'Запланирована персональная тренировка #11 с тренером EMP-001', TIMESTAMPTZ '2026-12-01 12:00:00+03');
