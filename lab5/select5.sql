WITH 
FirstNotification AS (
    SELECT 
        receiving_op_id,
        MIN(sent_at) AS first_notification_time
    FROM notification
    GROUP BY receiving_op_id
),

CargoPlaceMovement AS (
    SELECT 
        d.partner_id,
        p.org_name,
        COALESCE(pl.point_id, ct.receiver_point_id) AS point_id,
        pp.address AS point_address,
        DATE_TRUNC('month', tr.created_at)::date AS report_month,
        cp.cargo_place_id,
        CASE WHEN iss.cargo_place_id IS NOT NULL AND iss.status = 'проведена' THEN 1 ELSE 0 END AS is_issued,
        CASE WHEN ret.cargo_place_id IS NOT NULL AND ret.status = 'проведен' THEN 1 ELSE 0 END AS is_returned,
        CASE 
            WHEN iss.issued_at IS NOT NULL AND fn.first_notification_time IS NOT NULL 
                 AND iss.issued_at >= fn.first_notification_time
            THEN EXTRACT(EPOCH FROM (iss.issued_at - fn.first_notification_time)) / 3600
            ELSE NULL 
        END AS hours_from_notif_to_issue

    FROM cargo_place cp
    JOIN departure d ON cp.partner_id = d.partner_id AND cp.departure_id = d.departure_id
    JOIN partner p ON d.partner_id = p.partner_id
    JOIN transfer_registry tr ON d.registry_id = tr.registry_id
    LEFT JOIN courier_trip ct ON tr.registry_id = ct.registry_id
    LEFT JOIN receiving_operation ro ON tr.registry_id = ro.registry_id
    LEFT JOIN placement pl ON ro.receiving_op_id = pl.receiving_op_id
    LEFT JOIN pickup_point pp ON COALESCE(pl.point_id, ct.receiver_point_id) = pp.point_id
    LEFT JOIN FirstNotification fn ON ro.receiving_op_id = fn.receiving_op_id
    LEFT JOIN issuance iss ON cp.cargo_place_id = iss.cargo_place_id
    LEFT JOIN return_item ret ON cp.cargo_place_id = ret.cargo_place_id
),

PartnerPointMonthlySummary AS (
    SELECT 
        cpm.partner_id,
        cpm.org_name,
        cpm.point_id,
        cpm.point_address,
        cpm.report_month,
        COUNT(DISTINCT cpm.cargo_place_id) AS received_places_qty,

        SUM(cpm.is_issued) AS issued_places_qty,
        SUM(cpm.is_returned) AS returned_places_qty,
        ROUND(AVG(cpm.hours_from_notif_to_issue)::numeric, 1) AS avg_hours_to_pickup,
        ROUND((SUM(cpm.is_returned)::numeric / NULLIF(COUNT(DISTINCT cpm.cargo_place_id), 0) * 100), 2) AS return_rate_pct
    FROM CargoPlaceMovement cpm
    WHERE cpm.point_id IS NOT NULL
    GROUP BY cpm.partner_id, cpm.org_name, cpm.point_id, cpm.point_address, cpm.report_month
),

NetworkCalculations AS (
    SELECT 
        *,
        ROUND((return_rate_pct - LAG(return_rate_pct) OVER (
            PARTITION BY partner_id, point_id 
            ORDER BY report_month
        ))::numeric, 2) AS return_rate_change_vs_prev_month,
        ROUND(AVG(return_rate_pct) OVER (
            PARTITION BY report_month
        )::numeric, 2) AS network_avg_return_rate
    FROM PartnerPointMonthlySummary
)

SELECT 
    org_name AS partner_name,
    point_address,
    TO_CHAR(report_month, 'YYYY-MM') AS month,
    received_places_qty,
    issued_places_qty,
    returned_places_qty,
    COALESCE(avg_hours_to_pickup, 0) AS avg_hours_to_pickup,
    return_rate_pct,
    return_rate_change_vs_prev_month,
    network_avg_return_rate,
    ROUND((return_rate_pct - network_avg_return_rate)::numeric, 2) AS deviation_from_network_avg,
    DENSE_RANK() OVER (
        PARTITION BY report_month 
        ORDER BY (return_rate_pct - network_avg_return_rate) DESC
    ) AS rank_by_deviation

FROM NetworkCalculations
ORDER BY report_month DESC, rank_by_deviation ASC;
