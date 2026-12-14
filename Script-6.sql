-- ============================================================================
-- 1. АГРЕГИРУЮЩЕЕ ПРЕДСТАВЛЕНИЕ: выручка по филиалам и способам оплаты
-- ============================================================================
CREATE OR REPLACE VIEW v_club_revenue_by_method AS
SELECT
    cl.club_id,
    cl.code AS club_code,
    cl.name AS club_name,
    p.payment_method,
    COUNT(*) AS payments_count,
    SUM(p.amount) AS total_amount,
    ROUND(AVG(p.amount), 2) AS avg_payment_amount,
    MIN(p.amount) AS min_payment_amount,
    MAX(p.amount) AS max_payment_amount
FROM payments p
JOIN clubs cl ON cl.club_id = p.club_id
WHERE p.status = 'completed'
GROUP BY
    cl.club_id,
    cl.code,
    cl.name,
    p.payment_method;

-- ============================================================================
-- 2. АНАЛИТИЧЕСКИЙ ОТЧЕТ (JOIN 3+ таблиц без размножения строк из M:M)
-- ============================================================================
CREATE OR REPLACE VIEW v_group_schedule_analytics AS
WITH booking_stats AS (
    SELECT
        schedule_id,
        COUNT(*) FILTER (WHERE attendance_status IN ('booked', 'attended')) AS active_or_attended_count,
        COUNT(*) FILTER (WHERE attendance_status = 'attended') AS attended_count,
        COUNT(*) FILTER (WHERE attendance_status = 'missed') AS missed_count
    FROM group_bookings
    GROUP BY schedule_id
)
SELECT
    gs.schedule_id,
    cl.name AS club_name,
    r.name AS room_name,
    gs.class_title,
    e.first_name || ' ' || e.last_name AS trainer_name,
    gs.starts_at,
    gs.ends_at,
    gs.max_participants,
    COALESCE(bs.active_or_attended_count, 0) AS occupied_slots,
    gs.max_participants - COALESCE(bs.active_or_attended_count, 0) AS free_slots,
    COALESCE(bs.attended_count, 0) AS attended_count,
    COALESCE(bs.missed_count, 0) AS missed_count,
    gs.status
FROM group_schedules gs
JOIN clubs cl ON cl.club_id = gs.club_id
JOIN rooms r ON r.room_id = gs.room_id
JOIN employees e ON e.employee_id = gs.trainer_id
LEFT JOIN booking_stats bs ON bs.schedule_id = gs.schedule_id;

-- ============================================================================
-- 3. ПРЕДСТАВЛЕНИЕ С ВЫЧИСЛЯЕМЫМИ ПОЛЯМИ: абонементы и скидки
-- ============================================================================
CREATE OR REPLACE VIEW v_memberships_calculated AS
SELECT
    cm.membership_id,
    cm.contract_number,
    c.first_name || ' ' || c.last_name AS client_name,
    cl.name AS club_name,
    mt.title AS tariff_title,
    cm.start_date,
    cm.end_date,
    (cm.end_date - cm.start_date) AS duration_days_total,
    (cm.end_date - CURRENT_DATE) AS days_remaining,
    cm.actual_price,
    cm.discount_amount,
    (cm.actual_price - cm.discount_amount) AS final_price,
    CASE
        WHEN cm.actual_price > 0
        THEN ROUND((cm.discount_amount / cm.actual_price) * 100, 1)
        ELSE 0.0
    END AS discount_percent,
    cm.status
FROM client_memberships cm
JOIN clients c ON c.client_id = cm.client_id
JOIN clubs cl ON cl.club_id = cm.club_id
JOIN membership_types mt ON mt.membership_type_id = cm.membership_type_id;

-- ============================================================================
-- 4. ПРЕДСТАВЛЕНИЕ С КОМПЛЕКСНОЙ ФИЛЬТРАЦИЕЙ (AND, OR, IN, BETWEEN)
-- ============================================================================
CREATE OR REPLACE VIEW v_attention_memberships_and_trainings AS
SELECT
    cm.membership_id,
    cm.contract_number,
    c.first_name || ' ' || c.last_name AS client_name,
    cl.name AS club_name,
    cm.start_date,
    cm.end_date,
    cm.actual_price,
    cm.discount_amount,
    cm.status
FROM client_memberships cm
JOIN clients c ON c.client_id = cm.client_id
JOIN clubs cl ON cl.club_id = cm.club_id
WHERE c.is_deleted = FALSE
  AND (
      (cm.status IN ('active', 'frozen') AND cm.actual_price BETWEEN 3000.00 AND 25000.00)
      OR (cm.status = 'active' AND cm.discount_amount > 0 AND cm.end_date BETWEEN DATE '2026-11-01' AND DATE '2027-02-01')
  );

-- ============================================================================
-- 5. ПРЕДСТАВЛЕНИЕ ДЛЯ БЕЗОПАСНОЙ ОТДАЧИ ДАННЫХ (без лишних/чувствительных полей)
-- ============================================================================
CREATE OR REPLACE VIEW v_public_clients_directory AS
SELECT
    client_id,
    first_name,
    last_name,
    EXTRACT(YEAR FROM AGE(CURRENT_DATE, birth_date))::INT AS age_years
FROM clients
WHERE is_deleted = FALSE;

-- ============================================================================
-- 6. СОСТОЯНИЕ ОБОРУДОВАНИЯ И ЗАЛОВ ПО ФИЛИАЛАМ (JOIN справочников и сущностей)
-- ============================================================================
CREATE OR REPLACE VIEW v_equipment_fleet_status AS
SELECT
    eq.equipment_id,
    eq.inventory_number,
    eq.brand_model,
    et.category_name,
    et.maintenance_interval_days,
    cl.code AS club_code,
    cl.name AS club_name,
    r.name AS room_name,
    eq.purchased_at,
    eq.status,
    eq.is_deleted
FROM equipment eq
JOIN clubs cl ON cl.club_id = eq.club_id
JOIN rooms r ON r.room_id = eq.room_id
JOIN equipment_types et ON et.equipment_type_id = eq.equipment_type_id;

-- ============================================================================
-- 7. АГРЕГАЦИЯ ПО ПЕРСОНАЛЬНЫМ ТРЕНИРОВКАМ И ТРЕНЕРАМ
-- ============================================================================
CREATE OR REPLACE VIEW v_trainer_personal_trainings_summary AS
SELECT
    e.employee_id AS trainer_id,
    e.employee_code,
    e.first_name || ' ' || e.last_name AS trainer_name,
    cl.name AS club_name,
    COUNT(pt.training_id) AS total_trainings,
    COUNT(pt.training_id) FILTER (WHERE pt.status = 'completed') AS completed_count,
    COUNT(pt.training_id) FILTER (WHERE pt.status = 'planned') AS planned_count,
    COUNT(pt.training_id) FILTER (WHERE pt.status IN ('cancelled', 'no_show')) AS cancelled_or_noshow_count,
    COALESCE(SUM(pt.session_price) FILTER (WHERE pt.status = 'completed'), 0.00) AS earned_amount
FROM employees e
JOIN clubs cl ON cl.club_id = e.club_id
LEFT JOIN personal_trainings pt ON pt.trainer_id = e.employee_id
WHERE e.is_deleted = FALSE
GROUP BY
    e.employee_id,
    e.employee_code,
    e.first_name,
    e.last_name,
    cl.name;

-- ============================================================================
-- 8. ВЫЧИСЛЯЕМЫЕ ПОЛЯ ПО ВИЗИТАМ: длительность тренировки в минутах
-- ============================================================================
CREATE OR REPLACE VIEW v_visits_duration_report AS
SELECT
    v.visit_id,
    c.first_name || ' ' || c.last_name AS client_name,
    cl.name AS club_name,
    v.membership_id,
    v.entry_time,
    v.exit_time,
    CASE
        WHEN v.exit_time IS NOT NULL
        THEN ROUND(EXTRACT(EPOCH FROM (v.exit_time - v.entry_time)) / 60.0, 1)
        ELSE NULL
    END AS duration_minutes,
    CASE
        WHEN v.exit_time IS NULL THEN 'in_club'
        ELSE 'completed'
    END AS visit_state
FROM visits v
JOIN clients c ON c.client_id = v.client_id
JOIN clubs cl ON cl.club_id = v.club_id;

-- ============================================================================
-- 9. КОМПЛЕКСНАЯ ФИЛЬТРАЦИЯ ПО АРЕНДЕ ШКАФЧИКОВ И ТРЕНИРОВКАМ
-- ============================================================================
CREATE OR REPLACE VIEW v_active_locker_rentals_filtered AS
SELECT
    lr.rental_id,
    lr.locker_number,
    c.first_name || ' ' || c.last_name AS client_name,
    cl.name AS club_name,
    lr.start_date,
    lr.end_date,
    lr.monthly_fee,
    lr.status
FROM locker_rentals lr
JOIN clients c ON c.client_id = lr.client_id
JOIN clubs cl ON cl.club_id = lr.club_id
WHERE c.is_deleted = FALSE
  AND (
      (lr.status = 'active' AND lr.monthly_fee BETWEEN 650.00 AND 750.00)
      OR (lr.status IN ('completed', 'cancelled') AND lr.end_date BETWEEN DATE '2026-08-01' AND DATE '2026-12-31')
  );

-- ============================================================================
-- 10. БЕЗОПАСНАЯ ВИТРИНА РАСПИСАНИЯ ДЛЯ КЛИЕНТОВ (без лишних служебных полей)
-- ============================================================================
CREATE OR REPLACE VIEW v_public_group_classes AS
SELECT
    gs.schedule_id,
    cl.name AS club_name,
    r.name AS room_name,
    gs.class_title,
    e.first_name || ' ' || e.last_name AS trainer_name,
    gs.starts_at,
    gs.ends_at,
    gs.max_participants,
    gs.status
FROM group_schedules gs
JOIN clubs cl ON cl.club_id = gs.club_id
JOIN rooms r ON r.room_id = gs.room_id
JOIN employees e ON e.employee_id = gs.trainer_id
WHERE gs.status IN ('scheduled', 'completed')
  AND r.is_deleted = FALSE
  AND e.is_deleted = FALSE;


-- ============================================================================
-- ПРОВЕРКА ВСЕХ 10 ПРЕДСТАВЛЕНИЙ
-- ============================================================================
SELECT * FROM v_club_revenue_by_method;
SELECT * FROM v_group_schedule_analytics;
SELECT * FROM v_memberships_calculated;
SELECT * FROM v_attention_memberships_and_trainings;
SELECT * FROM v_public_clients_directory;
SELECT * FROM v_equipment_fleet_status;
SELECT * FROM v_trainer_personal_trainings_summary;
SELECT * FROM v_visits_duration_report;
SELECT * FROM v_active_locker_rentals_filtered;
SELECT * FROM v_public_group_classes;



CREATE OR REPLACE FUNCTION trg_fn_visits_guard()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_mem_client_id INTEGER;
    v_mem_status VARCHAR(20);
    v_start_date DATE;
    v_end_date DATE;
    v_client_deleted BOOLEAN;
BEGIN
    IF NEW.entry_time IS NULL THEN
        NEW.entry_time := NOW();
    END IF;

    IF TG_OP = 'UPDATE' THEN
        IF NEW.exit_time IS NOT NULL AND NEW.exit_time < NEW.entry_time THEN
            RAISE EXCEPTION 'Время выхода (%) не может быть раньше времени входа (%)',
                NEW.exit_time, NEW.entry_time;
        END IF;

        IF OLD.exit_time IS NOT NULL AND NEW.entry_time <> OLD.entry_time THEN
            RAISE EXCEPTION 'Нельзя изменять время входа (%) для уже завершенного визита #%',
                OLD.entry_time, OLD.visit_id;
        END IF;
    END IF;

    SELECT is_deleted
    INTO v_client_deleted
    FROM clients
    WHERE client_id = NEW.client_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Клиент с ID % не найден', NEW.client_id;
    END IF;

    IF v_client_deleted THEN
        RAISE EXCEPTION 'Проход запрещен: клиент #% удален из системы', NEW.client_id;
    END IF;

    IF NEW.membership_id IS NOT NULL THEN
        SELECT client_id, status, start_date, end_date
        INTO v_mem_client_id, v_mem_status, v_start_date, v_end_date
        FROM client_memberships
        WHERE membership_id = NEW.membership_id;

        IF NOT FOUND THEN
            RAISE EXCEPTION 'Абонемент #% не найден', NEW.membership_id;
        END IF;

        IF v_mem_client_id <> NEW.client_id THEN
            RAISE EXCEPTION 'Абонемент #% принадлежит клиенту #%, проход клиента #% запрещен',
                NEW.membership_id, v_mem_client_id, NEW.client_id;
        END IF;

        IF v_mem_status <> 'active' THEN
            RAISE EXCEPTION 'Проход запрещен: абонемент #% имеет статус "%"',
                NEW.membership_id, v_mem_status;
        END IF;

        IF NEW.entry_time::DATE < v_start_date OR NEW.entry_time::DATE > v_end_date THEN
            RAISE EXCEPTION 'Проход запрещен: дата входа (%) вне срока действия абонемента (% — %)',
                NEW.entry_time::DATE, v_start_date, v_end_date;
        END IF;
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_visits_before_ins_upd ON visits;

CREATE TRIGGER trg_visits_before_ins_upd
BEFORE INSERT OR UPDATE ON visits
FOR EACH ROW
EXECUTE FUNCTION trg_fn_visits_guard();

--Успешный проход (клиент #1, активный абонемент #1):
INSERT INTO visits (client_id, club_id, membership_id, entry_time, exit_time)
VALUES (1, 1, 1, TIMESTAMPTZ '2026-12-05 18:00:00+03', NULL);

--Проверка блокировки (RAISE EXCEPTION) — попытка пройти по чужому абонементу (клиент #1 пробует абонемент #3 клиента #3):
INSERT INTO visits (client_id, club_id, membership_id, entry_time, exit_time)
VALUES (1, 1, 3, TIMESTAMPTZ '2026-12-05 18:05:00+03', NULL);


CREATE OR REPLACE FUNCTION trg_fn_memberships_prepare()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_duration_days SMALLINT;
    v_is_deleted BOOLEAN;
BEGIN
    IF NEW.discount_amount IS NULL THEN
        NEW.discount_amount := 0.00;
    END IF;

    IF NEW.discount_amount < 0 OR NEW.discount_amount > NEW.actual_price THEN
        RAISE EXCEPTION 'Некорректная скидка (%): должна быть от 0 до суммы договора (%)',
            NEW.discount_amount, NEW.actual_price;
    END IF;

    SELECT duration_days, is_deleted
    INTO v_duration_days, v_is_deleted
    FROM membership_types
    WHERE membership_type_id = NEW.membership_type_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Тариф абонемента #% не найден', NEW.membership_type_id;
    END IF;

    IF v_is_deleted THEN
        RAISE EXCEPTION 'Нельзя оформить абонемент по удаленному тарифу #%', NEW.membership_type_id;
    END IF;

    IF NEW.end_date IS NULL THEN
        NEW.end_date := NEW.start_date + v_duration_days;
    END IF;

    IF NEW.end_date < NEW.start_date THEN
        RAISE EXCEPTION 'Дата окончания (%) не может быть раньше даты начала (%)',
            NEW.end_date, NEW.start_date;
    END IF;

    RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION trg_fn_memberships_audit()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        INSERT INTO audit_log (table_name, record_id, action_type, changed_by, details)
        VALUES (
            'client_memberships',
            NEW.membership_id::TEXT,
            'INSERT',
            CURRENT_USER,
            format(
                'Оформлен договор %s (клиент #%s, статус %s, цена %s, скидка %s)',
                NEW.contract_number, NEW.client_id, NEW.status, NEW.actual_price, NEW.discount_amount
            )
        );
    ELSIF TG_OP = 'UPDATE' THEN
        IF NEW.status IS DISTINCT FROM OLD.status
           OR NEW.actual_price IS DISTINCT FROM OLD.actual_price
           OR NEW.discount_amount IS DISTINCT FROM OLD.discount_amount
           OR NEW.end_date IS DISTINCT FROM OLD.end_date THEN
            INSERT INTO audit_log (table_name, record_id, action_type, changed_by, details)
            VALUES (
                'client_memberships',
                NEW.membership_id::TEXT,
                CASE WHEN NEW.status = 'cancelled' THEN 'CANCEL' ELSE 'UPDATE' END,
                CURRENT_USER,
                format(
                    'Изменен договор %s: статус %s -> %s, цена %s -> %s, окончание %s -> %s',
                    NEW.contract_number, OLD.status, NEW.status,
                    OLD.actual_price, NEW.actual_price, OLD.end_date, NEW.end_date
                )
            );
        END IF;
    END IF;

    RETURN NULL;
END;
$$;

DROP TRIGGER IF EXISTS trg_memberships_before_ins_upd ON client_memberships;
CREATE TRIGGER trg_memberships_before_ins_upd
BEFORE INSERT OR UPDATE ON client_memberships
FOR EACH ROW
EXECUTE FUNCTION trg_fn_memberships_prepare();

DROP TRIGGER IF EXISTS trg_memberships_after_ins_upd ON client_memberships;
CREATE TRIGGER trg_memberships_after_ins_upd
AFTER INSERT OR UPDATE ON client_memberships
FOR EACH ROW
EXECUTE FUNCTION trg_fn_memberships_audit();

--Проверка ошибки при некорректной скидке:--

INSERT INTO client_memberships (
    contract_number, client_id, club_id, membership_type_id, sold_by_employee_id,
    start_date, end_date, actual_price, discount_amount, status
) VALUES (
    'CNT-TEST-ERR', 1, 1, 2, 3,
    DATE '2026-12-14', DATE '2027-01-13', 4900.00, 6000.00, 'active'
);

--Проверка записи в audit_log после обновления договора #1:

UPDATE client_memberships
SET discount_amount = 500.00
WHERE membership_id = 1;

SELECT *
FROM audit_log
WHERE table_name = 'client_memberships' AND record_id = '1'
ORDER BY audit_id DESC;
