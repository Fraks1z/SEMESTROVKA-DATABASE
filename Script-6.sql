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

--Func#1

DROP FUNCTION IF EXISTS fn_create_client_membership(INTEGER, INTEGER, INTEGER, INTEGER, DATE, NUMERIC, NUMERIC, VARCHAR, VARCHAR);

CREATE OR REPLACE FUNCTION fn_create_client_membership(
    p_client_id          INTEGER,
    p_club_id            INTEGER,
    p_membership_type_id INTEGER,
    p_sold_by_employee_id INTEGER,
    p_start_date         DATE,
    p_actual_price       NUMERIC,
    p_discount_amount    NUMERIC,
    p_payment_method     VARCHAR,
    p_contract_number    VARCHAR DEFAULT NULL
)
RETURNS TABLE (
    op_status         VARCHAR,   
    out_membership_id INTEGER,   
    out_payment_id    INTEGER,   
    message           TEXT
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_membership_id   INTEGER;
    v_payment_id      INTEGER;
    v_contract_number VARCHAR(40);
    v_receipt_number  VARCHAR(40);
    v_duration_days   SMALLINT;
    v_end_date        DATE;
    v_net_price       NUMERIC(10,2);
BEGIN
    IF p_client_id IS NULL OR p_club_id IS NULL OR p_membership_type_id IS NULL THEN
        RETURN QUERY SELECT 'error'::VARCHAR, NULL::INTEGER, NULL::INTEGER,
                            'client_id, club_id и membership_type_id обязательны'::TEXT;
        RETURN;
    END IF;

    IF p_start_date IS NULL THEN
        RETURN QUERY SELECT 'error'::VARCHAR, NULL::INTEGER, NULL::INTEGER,
                            'start_date обязательна'::TEXT;
        RETURN;
    END IF;

    IF p_actual_price IS NULL OR p_actual_price < 0 THEN
        RETURN QUERY SELECT 'error'::VARCHAR, NULL::INTEGER, NULL::INTEGER,
                            'actual_price должна быть >= 0'::TEXT;
        RETURN;
    END IF;

    IF p_discount_amount IS NULL OR p_discount_amount < 0 OR p_discount_amount > p_actual_price THEN
        RETURN QUERY SELECT 'error'::VARCHAR, NULL::INTEGER, NULL::INTEGER,
                            'discount_amount должна быть в [0, actual_price]'::TEXT;
        RETURN;
    END IF;

    IF p_payment_method NOT IN ('card','cash','sbp','transfer') THEN
        RETURN QUERY SELECT 'error'::VARCHAR, NULL::INTEGER, NULL::INTEGER,
                            'payment_method должен быть: card, cash, sbp, transfer'::TEXT;
        RETURN;
    END IF;

   
    IF NOT EXISTS (SELECT 1 FROM clients WHERE client_id = p_client_id AND is_deleted = FALSE) THEN
        RETURN QUERY SELECT 'error'::VARCHAR, NULL::INTEGER, NULL::INTEGER,
                            format('Клиент #%s не найден или удалён', p_client_id)::TEXT;
        RETURN;
    END IF;

    IF NOT EXISTS (SELECT 1 FROM clubs WHERE club_id = p_club_id AND is_deleted = FALSE AND is_active = TRUE) THEN
        RETURN QUERY SELECT 'error'::VARCHAR, NULL::INTEGER, NULL::INTEGER,
                            format('Клуб #%s не найден, удалён или неактивен', p_club_id)::TEXT;
        RETURN;
    END IF;

    SELECT mt.duration_days INTO v_duration_days
    FROM membership_types mt
    WHERE mt.membership_type_id = p_membership_type_id
      AND mt.is_deleted = FALSE AND mt.is_active = TRUE;

    IF NOT FOUND THEN
        RETURN QUERY SELECT 'error'::VARCHAR, NULL::INTEGER, NULL::INTEGER,
                            format('Тип абонемента #%s не найден или неактивен', p_membership_type_id)::TEXT;
        RETURN;
    END IF;

    IF p_sold_by_employee_id IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM employees e WHERE e.employee_id = p_sold_by_employee_id AND e.is_deleted = FALSE
    ) THEN
        RETURN QUERY SELECT 'error'::VARCHAR, NULL::INTEGER, NULL::INTEGER,
                            format('Сотрудник #%s не найден или удалён', p_sold_by_employee_id)::TEXT;
        RETURN;
    END IF;

    v_end_date        := p_start_date + (v_duration_days || ' days')::INTERVAL;
    v_net_price       := p_actual_price - p_discount_amount;
    v_contract_number := COALESCE(
        p_contract_number,
        'CNT-' || TO_CHAR(NOW(), 'YYYY') || '-' ||
        LPAD((SELECT COUNT(*) + 1 FROM client_memberships cm
              WHERE EXTRACT(YEAR FROM cm.purchased_at) = EXTRACT(YEAR FROM NOW()))::TEXT, 3, '0')
    );

    INSERT INTO client_memberships (
        contract_number, client_id, club_id, membership_type_id,
        sold_by_employee_id, start_date, end_date,
        actual_price, discount_amount, status, purchased_at
    ) VALUES (
        v_contract_number, p_client_id, p_club_id, p_membership_type_id,
        p_sold_by_employee_id, p_start_date, v_end_date,
        p_actual_price, p_discount_amount, 'active', NOW()
    )
    RETURNING cm.membership_id INTO v_membership_id;   

    v_receipt_number := 'RCP-' || TO_CHAR(NOW(), 'YYYY') || '-' ||
                        LPAD((SELECT COUNT(*) + 1 FROM payments p
                              WHERE EXTRACT(YEAR FROM p.paid_at) = EXTRACT(YEAR FROM NOW()))::TEXT, 4, '0');

    INSERT INTO payments (
        receipt_number, client_id, club_id, membership_id,   
        amount, payment_method, status, paid_at
    ) VALUES (
        v_receipt_number, p_client_id, p_club_id, v_membership_id,
        v_net_price, p_payment_method, 'completed', NOW()
    )
    RETURNING payments.payment_id INTO v_payment_id;      

    INSERT INTO audit_log (table_name, record_id, action_type, changed_by, details, changed_at)
    VALUES (
        'client_memberships', v_membership_id::TEXT, 'INSERT',
        CURRENT_USER,
        format('Оформлен абонемент %s для клиента #%s (клуб #%s), цена %s, скидка %s',
               v_contract_number, p_client_id, p_club_id, p_actual_price, p_discount_amount),
        NOW()
    );

    RETURN QUERY SELECT 'success'::VARCHAR, v_membership_id::INTEGER, v_payment_id::INTEGER,
                        format('Абонемент %s оформлен, платёж %s на сумму %s',
                               v_contract_number, v_receipt_number, v_net_price)::TEXT;

EXCEPTION
    WHEN unique_violation THEN
        RETURN QUERY SELECT 'error'::VARCHAR, NULL::INTEGER, NULL::INTEGER,
                            ('Нарушение уникальности: ' || SQLERRM)::TEXT;
    WHEN foreign_key_violation THEN
        RETURN QUERY SELECT 'error'::VARCHAR, NULL::INTEGER, NULL::INTEGER,
                            ('Нарушение внешнего ключа: ' || SQLERRM)::TEXT;
    WHEN check_violation THEN
        RETURN QUERY SELECT 'error'::VARCHAR, NULL::INTEGER, NULL::INTEGER,
                            ('Нарушение CHECK-ограничения: ' || SQLERRM)::TEXT;
    WHEN OTHERS THEN
        RETURN QUERY SELECT 'error'::VARCHAR, NULL::INTEGER, NULL::INTEGER,
                            ('Непредвиденная ошибка: ' || SQLERRM)::TEXT;
END;
$$;

--Func#2

DROP FUNCTION IF EXISTS fn_update_membership_status(INTEGER, VARCHAR, VARCHAR);
CREATE OR REPLACE FUNCTION fn_update_membership_status(
    p_membership_id INTEGER,
    p_new_status    VARCHAR,
    p_reason        VARCHAR DEFAULT NULL
)
RETURNS TABLE (
    status          VARCHAR,
    membership_id   INTEGER,
    contract_number VARCHAR,
    old_status      VARCHAR,
    new_status      VARCHAR,
    updated_at      TIMESTAMPTZ,
    message         TEXT
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_old_status    VARCHAR(20);
    v_contract_num  VARCHAR(40);
    v_now           TIMESTAMPTZ := NOW();
BEGIN
    -- 1. ВАЛИДАЦИЯ АРГУМЕНТОВ
    IF p_membership_id IS NULL THEN
        RETURN QUERY SELECT 'error'::VARCHAR, NULL::INTEGER, NULL::VARCHAR,
                            NULL::VARCHAR, NULL::VARCHAR, NULL::TIMESTAMPTZ,
                            'membership_id обязателен'::TEXT;
        RETURN;
    END IF;

    IF p_new_status NOT IN ('draft','active','frozen','expired','cancelled') THEN
        RETURN QUERY SELECT 'error'::VARCHAR, NULL::INTEGER, NULL::VARCHAR,
                            NULL::VARCHAR, NULL::VARCHAR, NULL::TIMESTAMPTZ,
                            ('Недопустимый статус: ' || COALESCE(p_new_status, 'NULL'))::TEXT;
        RETURN;
    END IF;

    -- 2. ПРОВЕРКА СУЩЕСТВОВАНИЯ
    SELECT cm.status, cm.contract_number
    INTO v_old_status, v_contract_num
    FROM client_memberships cm
    WHERE cm.membership_id = p_membership_id;

    IF NOT FOUND THEN
        RETURN QUERY SELECT 'error'::VARCHAR, NULL::INTEGER, NULL::VARCHAR,
                            NULL::VARCHAR, NULL::VARCHAR, NULL::TIMESTAMPTZ,
                            format('Абонемент #%s не найден', p_membership_id)::TEXT;
        RETURN;
    END IF;

    -- 3. ПРОВЕРКА БИЗНЕС-ПРАВИЛ
    IF v_old_status = p_new_status THEN
        RETURN QUERY SELECT 'no_change'::VARCHAR, p_membership_id::INTEGER, v_contract_num::VARCHAR,
                            v_old_status::VARCHAR, p_new_status::VARCHAR, v_now::TIMESTAMPTZ,
                            'Статус уже такой, изменения не требуются'::TEXT;
        RETURN;
    END IF;

    IF v_old_status IN ('cancelled', 'expired')
       AND p_new_status IN ('active', 'frozen', 'draft') THEN
        RETURN QUERY SELECT 'error'::VARCHAR, p_membership_id::INTEGER, v_contract_num::VARCHAR,
                            v_old_status::VARCHAR, p_new_status::VARCHAR, NULL::TIMESTAMPTZ,
                            ('Нельзя перевести абонемент из ' || v_old_status || ' в ' || p_new_status)::TEXT;
        RETURN;
    END IF;

    -- 4. ОБНОВЛЕНИЕ И ЛОГИРОВАНИЕ
    UPDATE client_memberships cm
    SET status = p_new_status
    WHERE cm.membership_id = p_membership_id;

    INSERT INTO audit_log (table_name, record_id, action_type, changed_by, details, changed_at)
    VALUES (
        'client_memberships', p_membership_id::TEXT, 'UPDATE', CURRENT_USER,
        format('Статус абонемента %s изменён: %s -> %s%s',
               v_contract_num, v_old_status, p_new_status,
               CASE WHEN p_reason IS NOT NULL THEN '. Причина: ' || p_reason ELSE '' END),
        v_now
    );

    -- 5. УСПЕХ
    RETURN QUERY
    SELECT 'success'::VARCHAR,
           cm.membership_id::INTEGER,
           cm.contract_number::VARCHAR,
           v_old_status::VARCHAR,
           cm.status::VARCHAR,
           v_now::TIMESTAMPTZ,
           format('Статус абонемента %s обновлён: %s -> %s',
                  cm.contract_number, v_old_status, cm.status)::TEXT
    FROM client_memberships cm
    WHERE cm.membership_id = p_membership_id;

EXCEPTION
    WHEN OTHERS THEN
        RETURN QUERY SELECT 'error'::VARCHAR, NULL::INTEGER, NULL::VARCHAR,
                            NULL::VARCHAR, NULL::VARCHAR, NULL::TIMESTAMPTZ,
                            ('Ошибка обновления: ' || SQLERRM)::TEXT;
END;
$$;

--Func#3

DROP FUNCTION IF EXISTS fn_cancel_membership(INTEGER, VARCHAR, BOOLEAN);

CREATE OR REPLACE FUNCTION fn_cancel_membership(
    p_membership_id INTEGER,
    p_reason        VARCHAR DEFAULT NULL,
    p_refund        BOOLEAN DEFAULT TRUE
)
RETURNS TABLE (
    op_status         VARCHAR,
    out_membership_id INTEGER,
    out_refund_id     INTEGER,
    refund_amount     NUMERIC,
    message           TEXT
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_old_status      VARCHAR(20);
    v_contract_num    VARCHAR(40);
    v_client_id       INTEGER;
    v_club_id         INTEGER;
    v_net_price       NUMERIC(10,2);
    v_paid_amount     NUMERIC(10,2);
    v_refund_amount   NUMERIC(10,2);
    v_refund_id       INTEGER;
    v_receipt_number  VARCHAR(40);
    v_now             TIMESTAMPTZ := NOW();
BEGIN
    -- 1. ВАЛИДАЦИЯ АРГУМЕНТОВ
    IF p_membership_id IS NULL THEN
        RETURN QUERY SELECT 'error'::VARCHAR, NULL::INTEGER, NULL::INTEGER,
                            NULL::NUMERIC, 'membership_id обязателен'::TEXT;
        RETURN;
    END IF;

    -- 2. ПРОВЕРКА СУЩЕСТВОВАНИЯ
    SELECT cm.status, cm.contract_number, cm.client_id, cm.club_id,
           (cm.actual_price - cm.discount_amount)
    INTO v_old_status, v_contract_num, v_client_id, v_club_id, v_net_price
    FROM client_memberships cm
    WHERE cm.membership_id = p_membership_id;

    IF NOT FOUND THEN
        RETURN QUERY SELECT 'error'::VARCHAR, NULL::INTEGER, NULL::INTEGER,
                            NULL::NUMERIC,
                            format('Абонемент #%s не найден', p_membership_id)::TEXT;
        RETURN;
    END IF;

    -- 3. БИЗНЕС-ПРАВИЛА
    IF v_old_status = 'cancelled' THEN
        RETURN QUERY SELECT 'no_change'::VARCHAR, p_membership_id::INTEGER,
                            NULL::INTEGER, 0::NUMERIC,
                            'Абонемент уже отменён'::TEXT;
        RETURN;
    END IF;

    IF v_old_status = 'expired' THEN
        RETURN QUERY SELECT 'error'::VARCHAR, p_membership_id::INTEGER,
                            NULL::INTEGER, NULL::NUMERIC,
                            'Нельзя отменить истёкший абонемент'::TEXT;
        RETURN;
    END IF;

    -- 4. СУММА ФАКТИЧЕСКИ ОПЛАЧЕННОГО
    SELECT COALESCE(SUM(p.amount), 0)
    INTO v_paid_amount
    FROM payments p
    WHERE p.membership_id = p_membership_id
      AND p.status = 'completed';

    v_refund_amount := CASE WHEN p_refund THEN LEAST(v_paid_amount, v_net_price) ELSE 0 END;

    -- 5. ОТМЕНА АБОНЕМЕНТА
    UPDATE client_memberships cm
    SET status = 'cancelled'
    WHERE cm.membership_id = p_membership_id;

    -- 6. ВОЗВРАТ ПЛАТЕЖА (если требуется)
    IF p_refund AND v_refund_amount > 0 THEN
        v_receipt_number := 'RFD-' || TO_CHAR(NOW(), 'YYYY') || '-' ||
            LPAD((SELECT COUNT(*) + 1 FROM payments p
                  WHERE p.receipt_number LIKE 'RFD-%'
                    AND EXTRACT(YEAR FROM p.paid_at) = EXTRACT(YEAR FROM NOW()))::TEXT, 4, '0');

        INSERT INTO payments (
            receipt_number, client_id, club_id, membership_id,
            amount, payment_method, status, paid_at
        ) VALUES (
            v_receipt_number, v_client_id, v_club_id, p_membership_id,
            v_refund_amount, 'transfer', 'refunded', v_now
        )
        RETURNING payments.payment_id INTO v_refund_id;
    END IF;

    -- 7. АУДИТ
    INSERT INTO audit_log (table_name, record_id, action_type, changed_by, details, changed_at)
    VALUES (
        'client_memberships', p_membership_id::TEXT, 'CANCEL', CURRENT_USER,
        format('Абонемент %s отменён (был %s). Возврат: %s%s',
               v_contract_num, v_old_status,
               CASE WHEN p_refund THEN v_refund_amount::TEXT ELSE '0' END,
               CASE WHEN p_reason IS NOT NULL THEN '. Причина: ' || p_reason ELSE '' END),
        v_now
    );

    -- 8. УСПЕХ
    RETURN QUERY SELECT 'success'::VARCHAR, p_membership_id::INTEGER,
                        v_refund_id::INTEGER, v_refund_amount::NUMERIC,
                        format('Абонемент %s отменён. Возврат: %s',
                               v_contract_num, v_refund_amount)::TEXT;

EXCEPTION
    WHEN unique_violation THEN
        RETURN QUERY SELECT 'error'::VARCHAR, NULL::INTEGER, NULL::INTEGER,
                            NULL::NUMERIC,
                            ('Нарушение уникальности: ' || SQLERRM)::TEXT;
    WHEN OTHERS THEN
        RETURN QUERY SELECT 'error'::VARCHAR, NULL::INTEGER, NULL::INTEGER,
                            NULL::NUMERIC,
                            ('Непредвиденная ошибка: ' || SQLERRM)::TEXT;
END;
$$;

--Func#4

DROP FUNCTION IF EXISTS fn_register_visit(INTEGER, INTEGER, INTEGER);

CREATE OR REPLACE FUNCTION fn_register_visit(
    p_client_id     INTEGER,
    p_club_id       INTEGER,
    p_membership_id INTEGER DEFAULT NULL
)
RETURNS TABLE (
    op_status   VARCHAR,
    out_visit_id INTEGER,
    membership_id INTEGER,
    message     TEXT
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_membership_id INTEGER;
    v_visit_id      INTEGER;
    v_end_date      DATE;
    v_status        VARCHAR(20);
    v_open_visit    INTEGER;
BEGIN
    -- 1. ВАЛИДАЦИЯ
    IF p_client_id IS NULL OR p_club_id IS NULL THEN
        RETURN QUERY SELECT 'error'::VARCHAR, NULL::INTEGER, NULL::INTEGER,
                            'client_id и club_id обязательны'::TEXT;
        RETURN;
    END IF;

    -- 2. ПРОВЕРКА КЛИЕНТА И КЛУБА
    IF NOT EXISTS (SELECT 1 FROM clients WHERE client_id = p_client_id AND is_deleted = FALSE) THEN
        RETURN QUERY SELECT 'error'::VARCHAR, NULL::INTEGER, NULL::INTEGER,
                            format('Клиент #%s не найден или удалён', p_client_id)::TEXT;
        RETURN;
    END IF;

    IF NOT EXISTS (SELECT 1 FROM clubs WHERE club_id = p_club_id AND is_deleted = FALSE AND is_active = TRUE) THEN
        RETURN QUERY SELECT 'error'::VARCHAR, NULL::INTEGER, NULL::INTEGER,
                            format('Клуб #%s не найден, удалён или неактивен', p_club_id)::TEXT;
        RETURN;
    END IF;

    -- 3. ЗАПРЕТ ПОВТОРНОГО ВХОДА (незакрытый визит)
    SELECT v.visit_id INTO v_open_visit
    FROM visits v
    WHERE v.client_id = p_client_id
      AND v.exit_time IS NULL
    LIMIT 1;

    IF FOUND THEN
        RETURN QUERY SELECT 'error'::VARCHAR, v_open_visit::INTEGER, NULL::INTEGER,
                            format('У клиента #%s уже есть открытый визит #%s',
                                   p_client_id, v_open_visit)::TEXT;
        RETURN;
    END IF;

    -- 4. ПОИСК АКТИВНОГО АБОНЕМЕНТА (если membership_id не задан)
    IF p_membership_id IS NULL THEN
        SELECT cm.membership_id, cm.end_date, cm.status
        INTO v_membership_id, v_end_date, v_status
        FROM client_memberships cm
        WHERE cm.client_id = p_client_id
          AND cm.status = 'active'
          AND cm.end_date >= CURRENT_DATE
        ORDER BY cm.end_date DESC
        LIMIT 1;

        IF NOT FOUND THEN
            RETURN QUERY SELECT 'error'::VARCHAR, NULL::INTEGER, NULL::INTEGER,
                                format('У клиента #%s нет активного абонемента', p_client_id)::TEXT;
            RETURN;
        END IF;
    ELSE
        SELECT cm.membership_id, cm.end_date, cm.status
        INTO v_membership_id, v_end_date, v_status
        FROM client_memberships cm
        WHERE cm.membership_id = p_membership_id
          AND cm.client_id = p_client_id;

        IF NOT FOUND THEN
            RETURN QUERY SELECT 'error'::VARCHAR, NULL::INTEGER, NULL::INTEGER,
                                format('Абонемент #%s не найден у клиента #%s',
                                       p_membership_id, p_client_id)::TEXT;
            RETURN;
        END IF;

        IF v_status <> 'active' THEN
            RETURN QUERY SELECT 'error'::VARCHAR, NULL::INTEGER, v_membership_id::INTEGER,
                                format('Абонемент #%s не активен (статус: %s)',
                                       v_membership_id, v_status)::TEXT;
            RETURN;
        END IF;

        IF v_end_date < CURRENT_DATE THEN
            RETURN QUERY SELECT 'error'::VARCHAR, NULL::INTEGER, v_membership_id::INTEGER,
                                format('Срок абонемента #%s истёк %s',
                                       v_membership_id, v_end_date)::TEXT;
            RETURN;
        END IF;
    END IF;

    -- 5. РЕГИСТРАЦИЯ ПРОХОДА
    INSERT INTO visits (client_id, club_id, membership_id, entry_time)
    VALUES (p_client_id, p_club_id, v_membership_id, NOW())
    RETURNING visits.visit_id INTO v_visit_id;

    -- 6. АУДИТ
    INSERT INTO audit_log (table_name, record_id, action_type, changed_by, details, changed_at)
    VALUES (
        'visits', v_visit_id::TEXT, 'INSERT', CURRENT_USER,
        format('Проход клиента #%s в клуб #%s по абонементу #%s',
               p_client_id, p_club_id, v_membership_id),
        NOW()
    );

    RETURN QUERY SELECT 'success'::VARCHAR, v_visit_id::INTEGER,
                        v_membership_id::INTEGER,
                        format('Проход #%s зарегистрирован (абонемент #%s)',
                               v_visit_id, v_membership_id)::TEXT;

EXCEPTION
    WHEN unique_violation THEN
        RETURN QUERY SELECT 'error'::VARCHAR, NULL::INTEGER, NULL::INTEGER,
                            ('Нарушение уникальности: ' || SQLERRM)::TEXT;
    WHEN foreign_key_violation THEN
        RETURN QUERY SELECT 'error'::VARCHAR, NULL::INTEGER, NULL::INTEGER,
                            ('Нарушение внешнего ключа: ' || SQLERRM)::TEXT;
    WHEN OTHERS THEN
        RETURN QUERY SELECT 'error'::VARCHAR, NULL::INTEGER, NULL::INTEGER,
                            ('Непредвиденная ошибка: ' || SQLERRM)::TEXT;
END;
$$;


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
