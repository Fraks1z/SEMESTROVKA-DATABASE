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

SELECT routine_name FROM information_schema.routines
WHERE routine_name = 'fn_update_membership_status';

SELECT * FROM fn_update_membership_status(11, 'active', 'Разморозка');

SELECT * FROM fn_update_membership_status(12, 'active');

SELECT * FROM fn_update_membership_status(1, 'active');

SELECT * FROM audit_log WHERE table_name = 'client_memberships'
ORDER BY changed_at DESC LIMIT 5;