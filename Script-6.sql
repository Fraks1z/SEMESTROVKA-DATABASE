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
-- ПРОВЕРКА ВСЕХ 5 ПРЕДСТАВЛЕНИЙ
-- ============================================================================
SELECT * FROM v_club_revenue_by_method;
SELECT * FROM v_group_schedule_analytics;
SELECT * FROM v_memberships_calculated;
SELECT * FROM v_attention_memberships_and_trainings;
SELECT * FROM v_public_clients_directory;
```[cite: 4]