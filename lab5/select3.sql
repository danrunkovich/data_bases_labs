WITH CargoPlaceHistory AS (
    SELECT 
        cp.cargo_place_id,
        cp.description,
        d.departure_id,
        p.org_name AS partner_name,
        COALESCE(pl.point_id, ct.receiver_point_id) AS point_id,
        
        -- Дата начала хранения
        COALESCE(n.sent_at::date, ro.start_time::date, CURRENT_DATE) AS start_storage_date,
        
        -- Первоначальный срок окончания хранения:
        d.storage_end_date AS initial_end_date,
        
        -- Количество продлений:
        COUNT(DISTINCT se.extension_id) AS extensions_count,
        
        -- Окончательный срок выдачи с учетом истории продлений:
        COALESCE(MAX(se.new_end_date), d.storage_end_date) AS final_deadline_date,
        
        -- Фактическая дата завершения хранения (выдача, возврат или текущий момент):
        COALESCE(iss.issued_at::date, ret.returned_at::date, CURRENT_DATE) AS actual_end_date,
        
        -- Признак наличия возврата:
        CASE WHEN ret.cargo_place_id IS NOT NULL THEN 1 ELSE 0 END AS is_returned,
        ret.returned_at::date AS return_date

    FROM cargo_place cp
    JOIN departure d ON cp.partner_id = d.partner_id AND cp.departure_id = d.departure_id
    JOIN partner p ON d.partner_id = p.partner_id
    JOIN transfer_registry tr ON d.registry_id = tr.registry_id
    LEFT JOIN courier_trip ct ON tr.registry_id = ct.registry_id
    LEFT JOIN receiving_operation ro ON tr.registry_id = ro.registry_id
    LEFT JOIN placement pl ON ro.receiving_op_id = pl.receiving_op_id
    LEFT JOIN notification n ON ro.receiving_op_id = n.receiving_op_id
    LEFT JOIN storage_extension se ON d.partner_id = se.partner_id AND d.departure_id = se.departure_id
    LEFT JOIN issuance iss ON cp.cargo_place_id = iss.cargo_place_id
    LEFT JOIN return_item ret ON cp.cargo_place_id = ret.cargo_place_id
    GROUP BY 
        cp.cargo_place_id, cp.description, d.departure_id, p.org_name, 
        pl.point_id, ct.receiver_point_id, n.sent_at, ro.start_time, 
        d.storage_end_date, iss.issued_at, ret.cargo_place_id, ret.returned_at
)
SELECT 
    cargo_place_id,
    description,
    partner_name,
    point_id,
    start_storage_date,
    initial_end_date,
    extensions_count,
    final_deadline_date,
    
    -- Фактическая продолжительность хранения (в днях):
    (actual_end_date - start_storage_date) AS actual_storage_duration_days,
    
    -- Количество дней просрочки:
    GREATEST(0, actual_end_date - final_deadline_date) AS overdue_days,
    
    -- Статус возврата:
    CASE 
        WHEN is_returned = 1 AND return_date > final_deadline_date THEN 'Возврат по истечении срока'
        WHEN is_returned = 1 THEN 'Возврат в срок'
        ELSE 'Нет'
    END AS return_status
FROM CargoPlaceHistory
ORDER BY overdue_days DESC, cargo_place_id ASC;






WITH CargoPlaceMetrics AS (
    SELECT 
        cp.cargo_place_id,
        COALESCE(pl.point_id, ct.receiver_point_id) AS point_id,
        DATE_TRUNC('month', COALESCE(n.sent_at, ro.start_time, CURRENT_TIMESTAMP))::date AS report_month,
        
        -- Срок окончания с учетом всех продлений:
        COALESCE(MAX(se.new_end_date), d.storage_end_date) AS final_deadline_date,
        
        -- Фактическое завершение:
        COALESCE(iss.issued_at::date, ret.returned_at::date, CURRENT_DATE) AS actual_end_date,
        
        -- Дни просрочки:
        GREATEST(0, COALESCE(iss.issued_at::date, ret.returned_at::date, CURRENT_DATE) 
                  - COALESCE(MAX(se.new_end_date), d.storage_end_date)) AS overdue_days,
                  
        -- Флаг: был ли возврат после истечения срока:
        CASE 
            WHEN ret.cargo_place_id IS NOT NULL 
             AND ret.returned_at::date > COALESCE(MAX(se.new_end_date), d.storage_end_date)
            THEN 1 
            ELSE 0 
        END AS is_expired_return

    FROM cargo_place cp
    JOIN departure d ON cp.partner_id = d.partner_id AND cp.departure_id = d.departure_id
    JOIN transfer_registry tr ON d.registry_id = tr.registry_id
    LEFT JOIN courier_trip ct ON tr.registry_id = ct.registry_id
    LEFT JOIN receiving_operation ro ON tr.registry_id = ro.registry_id
    LEFT JOIN placement pl ON ro.receiving_op_id = pl.receiving_op_id
    LEFT JOIN notification n ON ro.receiving_op_id = n.receiving_op_id
    LEFT JOIN storage_extension se ON d.partner_id = se.partner_id AND d.departure_id = se.departure_id
    LEFT JOIN issuance iss ON cp.cargo_place_id = iss.cargo_place_id
    LEFT JOIN return_item ret ON cp.cargo_place_id = ret.cargo_place_id
    GROUP BY 
        cp.cargo_place_id, pl.point_id, ct.receiver_point_id, 
        n.sent_at, ro.start_time, d.storage_end_date, iss.issued_at, 
        ret.cargo_place_id, ret.returned_at
),

PointMonthlyAggregated AS (
    SELECT 
        cpm.point_id,
        pp.address AS point_address,
        cpm.report_month,
        
        -- Всего мест на хранении в этом месяце:
        COUNT(cpm.cargo_place_id) AS total_places_count,
        
        -- Количество просроченных мест:
        COUNT(cpm.cargo_place_id) FILTER (WHERE cpm.overdue_days > 0) AS overdue_places_count,
        
        -- Доля просроченных мест (%):
        ROUND((COUNT(cpm.cargo_place_id) FILTER (WHERE cpm.overdue_days > 0)::numeric 
               / COUNT(cpm.cargo_place_id) * 100), 2) AS overdue_share_pct,
               
        -- Средняя продолжительность просрочки (только среди просроченных):
        COALESCE(ROUND(AVG(cpm.overdue_days) FILTER (WHERE cpm.overdue_days > 0)::numeric, 1), 0) AS avg_overdue_days,
        
        -- Количество возвратов по истечении срока хранения:
        SUM(cpm.is_expired_return) AS expired_returns_qty
        
    FROM CargoPlaceMetrics cpm
    JOIN pickup_point pp ON cpm.point_id = pp.point_id
    GROUP BY cpm.point_id, pp.address, cpm.report_month
)



SELECT 
    point_id,
    point_address,
    TO_CHAR(report_month, 'YYYY-MM') AS month,
    total_places_count,
    overdue_places_count,
    overdue_share_pct,
    avg_overdue_days,
    expired_returns_qty,
    
    -- Динамика доли просрочек (текущий месяц минус предыдущий месяц):
    ROUND((overdue_share_pct - LAG(overdue_share_pct) OVER (
        PARTITION BY point_id 
        ORDER BY report_month
    ))::numeric, 2) AS overdue_share_change_vs_prev_month

FROM PointMonthlyAggregated
ORDER BY report_month DESC, overdue_share_pct DESC;
