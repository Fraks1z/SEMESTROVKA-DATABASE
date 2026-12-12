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

SELECT * FROM fn_update_membership_status(
    p_membership_id => 11,
    p_new_status    => 'active',
    p_reason        => 'Клиент разморозил абонемент'
);